class_name DayLoopSystem
extends RefCounted
## 每日循环（DayLoop / OnDayPassed）—— 纯逻辑层，不依赖场景，可 headless 单测。
##
## 原版语义（`CalendarManager` TDI 4244 + 各 OnDayPassed 订阅者，反汇编/dump.cs）：
##   - 日历是 年 / 月 / 周 / 日 四段，`currentDay` 是浮点累计（`AddDay` 0x4C2294 里
##     `currentDay += iDay`），`days` 是倒计时整数（`days -= iDay`）。
##   - `OnDayPassed(iDay)` 是 MulticastDelegate：CalendarManager 广播，订阅者按顺序收到
##     TklEventsManager / QuestManager / SiegeManager / BlackMarketController /
##     LancerSpearmanController / TklEvent / EndGameControl（dump.cs 里各自有 OnDayPassed 实现）。
##   - 联赛倒计时：`Leaderboard` 侧 `daysB4Match = 28`（`LeagueManager..cctor`），
##     `CalendarManager.CheckDaysB4MatchUpdate`（0x4C4410）把 `(int)currentDay - 1` 交给
##     `LeagueManager.AdjustDaysBeforeMatch`（0x71F88C，纯减法 `daysB4Match -= iDays`）。
##   - TP **按月刷新**（stringliteral 0x1614800：`You are low on TP. It will be refreshed monthly,
##     and maximum TP can be increased by capturing territories or by upgrading training facilities.`），
##     不是按日恢复。**基础上限 = 15**（硬证据见 `TP_BASE_FULL` 注释），上限加成来自：
##     ① 升级设施 TRAINING_1 / TRAINING_2 的 **+3 / +6（累加，各加一次）**
##        —— `GoldManager.GetMaxTP` @0x5B1A98：`IsUpgradeActivated(4) → IncreaseMaxTP(3)`、
##        `IsUpgradeActivated(5) → IncreaseMaxTP(6)`；
##     ② 联赛层推进 **+1/+1/+2/+3**（`GoldManager..ctor` 的 `iTPIncrement` 常量池
##        metadata blob @0x2EFDE6 = `[1,1,2,3]`，`GetMaxTP` 按 `LeagueManager.league` 层数求和）
##        —— 即 stringliteral 里的 "capturing territories"。
##   - 训练是"花 TP 买训练天数"（`TrainingManager.trainingDays[] / trainingTP[]`，APK 场景序列化实值见
##     `TRAINING_DAYS / TRAINING_TP` 常量），按天推进 `Unit.DaysTrained`。
##   - 每个月的天数：原版未导出；`daysB4Match=28` 与 月/周/日 结构同时成立，
##     本实现取 **28 天/月（4 周 × 7 天）**，置信度 medium，标 TODO。
##
## 设计：本系统只做"时间推进 + 事件广播 + 子系统适配函数"，不持有全局状态、不写存档。
## 接入（KLO 各系统统一入口）：`advance(天数, ctx)` → 逐日广播 hooks 并写回 `ctx.save`
## （即 `SaveSystem.data` 的引用），返回摘要；详细拓扑见 `docs/day-loop-wire.md`。
## 纯日历推进（旧接口）保留为 `advance(calendar, days)`，由 `advance()` 分派。

const FACILITY_SYSTEM := preload("res://scripts/systems/upgrade_facility_system.gd")
const TRAINING_SYSTEM := preload("res://scripts/systems/training_system.gd")
const Party := preload("res://scripts/systems/party_system.gd")
const QUEST_SYSTEM := preload("res://scripts/systems/quest_system.gd")
const LEAGUE_SYSTEM := preload("res://scripts/systems/league_system.gd")
const RECRUIT_SYSTEM := preload("res://scripts/systems/recruitment_system.gd")

const DAYS_IN_WEEK := 7
const WEEKS_IN_MONTH := 4
const DAYS_IN_MONTH := DAYS_IN_WEEK * WEEKS_IN_MONTH   # 28（与 daysB4Match 一致）
const DEFAULT_DAYS_BEFORE_MATCH := 28
const GAME_SPEED := [1.5, 1.2, 0.9, 0.5]              # CalendarManager.gameSpeed（APK 场景序列化实值）

## TrainingManager 的 12 档训练曲线（APK Lobby 场景 pid=6381 序列化实值）：
##   trainingDays[0..11] / trainingTP[0..11]
const TRAINING_DAYS := [0, 6, 6, 6, 6, 9, 12, 12, 12, 12, 12, 15]
const TRAINING_TP := [0, 3, 3, 3, 3, 4, 5, 5, 5, 5, 5, 8]

## 广播顺序（对齐 CalendarManager.AddDay 里各经理的调用次序；medium）
const HOOK_ORDER := ["event", "siege", "quest", "training", "league", "endgame"]

## BattleType（dump.cs / il2cpp-spec §3.2）
const BATTLE_TYPE := {
	"league": 0, "quest": 1, "siege": 2, "lancer": 3, "dragon": 4, "king": 5, "dungeon": 6, "battlethon": 7,
}


# ── 日历状态 ─────────────────────────────────────────────
## 对齐存档键：CurrentDate（年/月/周/日）、DaysB4Match、BattleDate、BattleType、BattleDays
static func new_calendar(year: int = 1, month: int = 1, week: int = 1, day: int = 1) -> Dictionary:
	return {
		"year": year,
		"month": month,
		"week": week,
		"day": day,
		"current_day": 1,       # CalendarManager.currentDay（从第 1 天开始，累计）
		"days": DEFAULT_DAYS_BEFORE_MATCH,  # CalendarManager.days（距下一场的倒计时）
		"days_b4_match": DEFAULT_DAYS_BEFORE_MATCH,
		"battle_days": 0,
		"battle_type": BATTLE_TYPE["league"],
		"is_match_declared": false,
		"days_in_month": DAYS_IN_MONTH,
	}


## 兼容分派入口（GDScript 没有重载）：
##   `advance(calendar: Dictionary, days: int)` → `advance_calendar`（旧签名；test_day_loop 与
##       `scenes/end_game.gd` 依赖，语义不变）
##   `advance(days: int, ctx: Dictionary)`     → `advance_days`（统一推进 N 天，KLO 接线入口）
static func advance(a: Variant = 1, b: Variant = 1) -> Dictionary:
	if a is Dictionary:
		var cal_days := 1
		if b is int or b is float:
			cal_days = int(b)
		return advance_calendar(a, cal_days)
	var ctx: Dictionary = {}
	if b is Dictionary:
		ctx = b
	return advance_days(int(a), ctx)


## 推进 days 天：更新 年/月/周/日、currentDay、days、daysB4Match，产出跨周/跨月/跨年事件。
## 返回新状态，不修改入参（原版原地推进；纯函数便于回放与单测）。
##
## 原版对照（0x4C2294 AddDay / 0x4C3FD0 AddWeek / 0x4C4624 AddMonth）：
##   `currentDay > 7 → currentDay -= 7, AddWeek(1)`、`currentWeek >= 5 → 1, AddMonth(1)`、
##   `currentMonth >= 13 → 1, AddYear(1)` → 7 天/周 × 4 周/月 × 12 月/年 = **28 天/月**（high）。
##   本实现的 `cal.day`（1..7）对应原版 `currentDay`（周内日）；`cal.current_day` 是累计序号（扩展）。
static func advance_calendar(cal: Dictionary, days: int = 1) -> Dictionary:
	var s: Dictionary = cal.duplicate(true)
	var n := maxi(0, days)
	var events: Array = []
	if n == 0:
		return {"ok": false, "calendar": s, "events": events, "reason": "no_days"}
	var dim := int(s.get("days_in_month", DAYS_IN_MONTH))
	for i in n:
		s["current_day"] = int(s.get("current_day", 1)) + 1
		s["day"] = int(s.get("day", 1)) + 1
		if int(s["day"]) > DAYS_IN_WEEK:
			s["day"] = 1
			s["week"] = int(s.get("week", 1)) + 1
			events.append({"type": "week_passed", "week": int(s["week"]), "year": int(s["year"]), "month": int(s["month"])})
		if int(s["week"]) > WEEKS_IN_MONTH:
			s["week"] = 1
			s["month"] = int(s.get("month", 1)) + 1
			events.append({"type": "month_passed", "month": int(s["month"]), "year": int(s["year"])})
		if int(s["month"]) > 12:
			s["month"] = 1
			s["year"] = int(s.get("year", 1)) + 1
			events.append({"type": "year_passed", "year": int(s["year"])})
		events.append({"type": "day_passed", "day": int(s["current_day"])})
	s["days"] = maxi(0, int(s.get("days", DEFAULT_DAYS_BEFORE_MATCH)) - n)
	s["days_b4_match"] = days_before_match(s, DEFAULT_DAYS_BEFORE_MATCH)
	# 月内天数 = 28；这里 dim 只用于文档一致性校验（当前模型下恒等于 28）
	if dim != DAYS_IN_MONTH:
		events.append({"type": "warn", "reason": "days_in_month_mismatch", "value": dim})
	return {"ok": true, "calendar": s, "events": events, "days_passed": n,
		"month_passed": _has_event(events, "month_passed"),
		"week_passed": _has_event(events, "week_passed"),
		"year_passed": _has_event(events, "year_passed")}


static func _has_event(events: Array, kind: String) -> bool:
	for e in events:
		if String(e.get("type", "")) == kind:
			return true
	return false


## 联赛倒计时：`daysB4Match = base - (currentDay - 1)`，夹到 0。
## 对齐 CheckDaysB4MatchUpdate → AdjustDaysBeforeMatch 的差值语义（不是每次减 (currentDay-1)，
## 而是"剩余天数 = 基准 - 已过天数"，避免重复扣减）。置信度 medium。
static func days_before_match(cal: Dictionary, base: int = DEFAULT_DAYS_BEFORE_MATCH) -> int:
	return maxi(0, base - (int(cal.get("current_day", 1)) - 1))


## 日期串（GetDate 未解出格式，这里用 y/m/w/d 四段，对存档友好）。
static func date_string(cal: Dictionary) -> String:
	return "%d/%02d/%d/%d" % [int(cal.get("year", 1)), int(cal.get("month", 1)),
		int(cal.get("week", 1)), int(cal.get("day", 1))]


## CurrentDate 存档串对齐（4 段 int，逗号分隔）。
static func serialize_calendar(cal: Dictionary) -> String:
	return "%d,%d,%d,%d,%d" % [int(cal.get("year", 1)), int(cal.get("month", 1)),
		int(cal.get("week", 1)), int(cal.get("day", 1)), int(cal.get("current_day", 1))]


static func parse_calendar(text: String) -> Dictionary:
	var cal := new_calendar()
	var parts := text.split(",")
	var nums: Array[int] = []
	for p in parts:
		var v := p.strip_edges()
		nums.append(v.to_int() if v.is_valid_int() else 0)
	if nums.size() >= 1 and nums[0] > 0:
		cal["year"] = nums[0]
	if nums.size() >= 2 and nums[1] > 0:
		cal["month"] = nums[1]
	if nums.size() >= 3 and nums[2] > 0:
		cal["week"] = nums[2]
	if nums.size() >= 4 and nums[3] > 0:
		cal["day"] = nums[3]
	if nums.size() >= 5 and nums[4] > 0:
		cal["current_day"] = nums[4]
	cal["days_b4_match"] = days_before_match(cal)
	return cal


# ── TP / 训练 ────────────────────────────────────────────
## TP 每月刷新：跨月时补满到 full_tp（原版"refreshed monthly"）。
## full_tp 由外部按 基础上限 + 领地/设施加成算好后传入；这里不发明基数。
static func refresh_tp_monthly(tp: int, full_tp: int, month_passed: bool) -> Dictionary:
	if not month_passed:
		return {"changed": false, "tp": tp, "full_tp": full_tp, "restored": 0}
	var restored := maxi(0, full_tp - tp)
	return {"changed": restored > 0, "tp": full_tp, "full_tp": full_tp, "restored": restored}


## 某档训练的消耗与天数（training 设施 ×2 效果作用在"效果"上，不作用在消耗上）。
static func training_plan(type_index: int, state: Dictionary, facility_data: Dictionary) -> Dictionary:
	var idx := clampi(type_index, 0, TRAINING_DAYS.size() - 1)
	var days := int(TRAINING_DAYS[idx])
	var tp_cost := int(TRAINING_TP[idx])
	var mult := 1.0
	if not facility_data.is_empty():
		mult = float(effects_of(state, facility_data).get("training_effectiveness_multiplier", 1.0))
	return {
		"type": idx,
		"days": days,
		"tp_cost": tp_cost,
		"effectiveness_multiplier": mult,
		"advanced_unlocked": bool(effects_of(state, facility_data).get("unlock_advanced_training", false)),
	}


## 内部：引用 UpgradeFacilitySystem（preload，避免 headless 下 class_name 未注册的坑）。
static func effects_of(state: Dictionary, facility_data: Dictionary) -> Dictionary:
	if facility_data.is_empty():
		return {}
	return FACILITY_SYSTEM.effects(state, facility_data)


## 开始训练：扣 TP，把单位标记为在训（耗时 days 天）。
## 原版 Unit 有 IsInTraining / DaysTrained / TrainingType 字段。
static func start_training(unit: Dictionary, type_index: int, tp: int,
		state: Dictionary = {}, facility_data: Dictionary = {}) -> Dictionary:
	var plan := training_plan(type_index, state, facility_data)
	if type_index >= 6 and not facility_data.is_empty() and not plan.advanced_unlocked:
		return {"ok": false, "reason": "advanced_locked", "unit": unit.duplicate(true), "tp": tp, "plan": plan}
	if int(plan["days"]) <= 0:
		return {"ok": false, "reason": "invalid_training_type", "unit": unit.duplicate(true), "tp": tp, "plan": plan}
	if bool(unit.get("is_in_training", false)):
		return {"ok": false, "reason": "already_training", "unit": unit.duplicate(true), "tp": tp, "plan": plan}
	if tp < int(plan["tp_cost"]):
		return {"ok": false, "reason": "not_enough_tp", "unit": unit.duplicate(true), "tp": tp,
			"need": int(plan["tp_cost"]), "plan": plan}
	var u: Dictionary = unit.duplicate(true)
	u["is_in_training"] = true
	u["days_trained"] = 0
	u["training_type"] = int(plan["type"])
	u["training_days_total"] = int(plan["days"])
	return {"ok": true, "unit": u, "tp": tp - int(plan["tp_cost"]), "plan": plan}


## 每日训练推进：在训单位 DaysTrained + days，达到 total 后结业（IsInTraining=false）。
## 返回 {units, completed:[unit], progressed:int}
static func advance_training(units: Array, days: int = 1) -> Dictionary:
	var out: Array = []
	var completed: Array = []
	for raw in units:
		var u: Dictionary = (raw as Dictionary).duplicate(true)
		if not bool(u.get("is_in_training", false)):
			out.append(u)
			continue
		var total := int(u.get("training_days_total", 0))
		u["days_trained"] = int(u.get("days_trained", 0)) + maxi(0, days)
		if total > 0 and int(u["days_trained"]) >= total:
			u["is_in_training"] = false
			u["days_trained"] = total
			completed.append(u)
		out.append(u)
	return {"units": out, "completed": completed, "progressed": completed.size()}


# ── 任务 / 事件 / 联赛 ───────────────────────────────────
## 任务 RequiredDays 推进（Quest.RequiredDays → 剩余天数 -days，到 0 可领）。
static func tick_quests(quests: Dictionary, days: int = 1) -> Dictionary:
	var out := {}
	var ready: Array = []
	for qid in quests.keys():
		var q: Dictionary = (quests[qid] as Dictionary).duplicate(true)
		if String(q.get("state", "")) == "accepted" and q.has("days_left"):
			q["days_left"] = maxi(0, int(q["days_left"]) - maxi(0, days))
			if int(q["days_left"]) == 0:
				ready.append(String(qid))
		out[qid] = q
	return {"quests": out, "ready": ready}


## 围城/事件时长推进（TklEvent.siegeDuration / EventDays）。
static func tick_events(events: Dictionary, days: int = 1) -> Dictionary:
	var out := {}
	var expired: Array = []
	for eid in events.keys():
		var e: Dictionary = (events[eid] as Dictionary).duplicate(true)
		if e.has("days_left"):
			e["days_left"] = maxi(0, int(e["days_left"]) - maxi(0, days))
			if int(e["days_left"]) == 0:
				expired.append(String(eid))
		out[eid] = e
	return {"events": out, "expired": expired}


## 联赛日推进（daysB4Match 同步 + 是否该宣战）。
static func tick_league(cal: Dictionary, base_days: int = DEFAULT_DAYS_BEFORE_MATCH) -> Dictionary:
	var left := days_before_match(cal, base_days)
	return {
		"days_b4_match": left,
		"declare_match": left == 0,
		"calendar_days": int(cal.get("days", 0)),
	}


# ── 统一分发（lead 接入点）────────────────────────────────
## 推进一天/多天，按 HOOK_ORDER 调用外部钩子。
## hooks: { "event": Callable, "siege": Callable, "quest": Callable,
##          "training": Callable, "league": Callable, "endgame": Callable }
## 每个钩子签名 fn(ctx: Dictionary) -> Dictionary；ctx 含 calendar / days / events。
## 返回 {calendar, events, results:{hook:返回值}, errors:[]}
static func dispatch(cal: Dictionary, days: int, hooks: Dictionary = {}) -> Dictionary:
	var adv := advance_calendar(cal, days)
	if not bool(adv.get("ok", false)):
		return {"ok": false, "calendar": adv.get("calendar", cal), "events": [], "results": {},
			"errors": ["no_days"]}
	var s: Dictionary = adv["calendar"]
	var results := {}
	var errors: Array = []
	var ctx := {
		"calendar": s,
		"days": int(days),
		"events": adv["events"],
		"month_passed": bool(adv["month_passed"]),
		"week_passed": bool(adv["week_passed"]),
		"year_passed": bool(adv["year_passed"]),
	}
	for name in HOOK_ORDER:
		if not hooks.has(name):
			continue
		var fn: Callable = hooks[name]
		if not fn.is_valid():
			errors.append("%s:invalid_callable" % name)
			continue
		var r = fn.call(ctx)
		results[name] = r if r is Dictionary else {"ok": true, "value": r}
	return {"ok": true, "calendar": s, "events": adv["events"], "results": results, "errors": errors,
		"month_passed": bool(adv["month_passed"]), "week_passed": bool(adv["week_passed"]),
		"year_passed": bool(adv["year_passed"])}


## 便捷：只推进日历并返回"本回合汇总"（月/周/日、联赛倒计时、TP 刷新建议）。
static func tick(cal: Dictionary, days: int, tp: int = -1, full_tp: int = -1,
		base_days: int = DEFAULT_DAYS_BEFORE_MATCH) -> Dictionary:
	var adv := advance_calendar(cal, days)
	if not bool(adv.get("ok", false)):
		return adv
	var s: Dictionary = adv["calendar"]
	var lg := tick_league(s, base_days)
	var tp_res := {"changed": false, "tp": tp, "full_tp": full_tp, "restored": 0}
	if tp >= 0 and full_tp >= 0:
		tp_res = refresh_tp_monthly(tp, full_tp, bool(adv["month_passed"]))
	return {
		"ok": true,
		"calendar": s,
		"events": adv["events"],
		"month_passed": adv["month_passed"],
		"week_passed": adv["week_passed"],
		"year_passed": adv["year_passed"],
		"league": lg,
		"tp": tp_res,
		"date": date_string(s),
	}


## 场景推进按钮的统一 tick 入口（任务 3）：推进 1 天 = 日历 + 各系统钩子 + TP 月刷新 +
## 训练/联赛倒计时递减。等价于 `advance(1, ctx)`，语义化命名便于场景表达"tick 一天"。
## 旧 `tick(cal, days, tp, full_tp, base_days)` 保留（纯日历 + TP 建议，test_day_loop 依赖）。
static func tick_day(ctx: Dictionary = {}) -> Dictionary:
	return advance_days(1, ctx)


static func tick_days(days: int, ctx: Dictionary = {}) -> Dictionary:
	return advance_days(maxi(0, days), ctx)


## 游戏速度（1.5/1.2/0.9/0.5 倍，CalendarManager.gameSpeed 实值）。
static func game_speed(index: int) -> float:
	return float(GAME_SPEED[clampi(index, 0, GAME_SPEED.size() - 1)])


## 一天对应的真实秒数（基准秒数未导出 → 调用方传 base_seconds，这里只做倍率换算）。
static func day_seconds(index: int, base_seconds: float) -> float:
	var sp := game_speed(index)
	if sp <= 0.0:
		return base_seconds
	return base_seconds / sp


# ── 统一"推进 N 天"入口（KLO 各系统接线点）──────────────────
## 用法（场景侧一行）：
##   var r := DayLoopSystem.advance(1, {"save": SaveSystem.data})
##   r.date / r.tp / r.training / r.league / r.siege / r.quest / r.recruitment
##
## ctx 可选键（缺省都有安全默认值）：
##   save                  存档 Dictionary（通常传 SaveSystem.data；Dictionary 引用语义 → 原地写回）
##   calendar              起始日历（默认从 save["calendar"] 或 save["day"] 还原）
##   facility_state        设施等级 {admin:count,…}（默认 save["upgrade_facility"] → save["facilities"]）
##   facility_data         设施数据（默认 data/upgrade_facility.json）
##   league_data           联赛数据（默认 data/league.json）
##   base_full_tp          TP 上限基数（默认 15；+ 训练设施累加 + 联赛层累加，见 full_tp_max）
##   xp_per_day            每日训练 XP（默认 50，与 scenes/training.gd 一致；乘设施训练效果倍率）
##   base_days_before_match 联赛倒计时基准（默认 28）
##   rng                   招募候选生成用 RandomNumberGenerator（默认 null = 每次新建）
##   hooks                 额外/覆盖钩子（同名覆盖内置钩子；调用顺序仍按 HOOK_ORDER）
##
## 逐日循环：每天 `dispatch(cal, 1, hooks)`，所以跨周/跨月在一日内精确发生，
## 不是"推 N 天再补算"。TP 月刷新在跨月那天的钩子之后执行（顺序置信度 medium）。
## TP 基础上限 = 15（不是推断值，两条独立硬证据）：
##   ① `GoldManager..ctor` @0x5B0610 编译期常量：`mov w8, #0xf` → `str w8, [x19, #0x5c]`
##      （`iBasedFullTP` = 15，`AddDefaulValue` @0x5B1814 把它写进静态 `iFullTP`）；
##   ② APK `PlayerPrefs.decoded.txt` 实值：`FullTP0=15 / FullTP1=15`（新档与旧档都 15），
##      与 Ruffle 原版实拍 `tmp/shots/orig/ingame_main_lobby.png` 顶栏 **15/15** 吻合。
## 旧值 10 是上一轮推断，已废止。
const TP_BASE_FULL := 15
## 训练设施 TRAINING_1 / TRAINING_2 的 MAX TP 加成（GetMaxTP 里各 IncreaseMaxTP 一次 → 累加）。
## 例：15 / 18（T1）/ 24（T1+T2）。
const TP_TRAINING_BONUS := {1: 3, 2: 6}
## 联赛层推进的 TP 上限增量（`GoldManager..ctor` 的 `iTPIncrement` = [1,1,2,3]）。
## 下标 = LeagueManager.league（0=Village … 3=King's）；累计 1/2/4/7。
const TP_INC_PER_LEAGUE := [1, 1, 2, 3]
const DEFAULT_XP_PER_DAY := 50
const SAVE_DAY_KEY := "day"
const SAVE_CALENDAR_KEY := "calendar"
const SAVE_FACILITY_KEY := "facilities"
const SAVE_FACILITY_ALT_KEY := "upgrade_facility"
const SAVE_LEAGUE_KEY := "league"
const SAVE_QUEST_KEY := "quests"
const SAVE_RECRUIT_KEY := "recruitment"
const SAVE_SIEGE_KEY := "siege_points"
const SAVE_EVENT_KEY := "events"

static var _facility_data_cache: Dictionary = {}
static var _league_data_cache: Dictionary = {}
static var _quest_data_cache: Dictionary = {}


# ── 设施效果统一消费入口（B5）────────────────────────────────
## 读存档设施等级 + data/upgrade_facility.json，返回 UpgradeFacilitySystem.effects 聚合：
## {max_tp_bonus, training_effectiveness_multiplier, siege_loot_multiplier, siege_cost_multiplier,
##  quest_reputation_multiplier, quest_reward_multiplier(+known), territory_*, unlock_*, ...}
## 空存档/空数据时返回中性值（1.0 / 0 / []），不发明基数。
static func facility_effects(save: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	return FACILITY_SYSTEM.effects(_facility_state(save, ctx), _facility_data())


## 训练 XP 应用训练效果倍率（training4 的 ×2）。
static func apply_training_xp(amount: int, save: Dictionary, ctx: Dictionary = {}) -> int:
	var mult := float(facility_effects(save, ctx).get("training_effectiveness_multiplier", 1.0))
	return maxi(0, int(round(float(amount) * maxf(0.0, mult))))


## 围城战利应用 BATTLE_1 的 ×1.2。
static func apply_siege_loot(amount: int, save: Dictionary, ctx: Dictionary = {}) -> int:
	return FACILITY_SYSTEM.apply_siege_loot(amount, _facility_state(save, ctx), _facility_data())


## 围城费用应用 BATTLE_3 的 ×0.8。
static func apply_siege_cost(amount: int, save: Dictionary, ctx: Dictionary = {}) -> int:
	return FACILITY_SYSTEM.apply_siege_cost(amount, _facility_state(save, ctx), _facility_data())


## 任务声望应用 QUEST_4 的 ×2。
static func apply_quest_reputation(amount: int, save: Dictionary, ctx: Dictionary = {}) -> int:
	return FACILITY_SYSTEM.apply_quest_reputation(amount, _facility_state(save, ctx), _facility_data())


## 任务奖励应用 QUEST_3 的倍率（原版只给定性描述 → multiplier_known=false 时保持原值）。
static func apply_quest_reward(amount: int, save: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	return FACILITY_SYSTEM.apply_quest_reward(amount, _facility_state(save, ctx), _facility_data())


## 任务结算点计算（QUEST_4 声望 ×2）：读 data/quests.json 的 rep_points 再乘设施倍率。
## 返回 {base, multiplier, award}；quest_id 未知时 base/award = 0（不猜）。
static func quest_reputation_award(quest_id: String, save: Dictionary,
		ctx: Dictionary = {}) -> Dictionary:
	var q := _quest_of(quest_id)
	var base := int(q.get("rep_points", 0))
	var mult := float(facility_effects(save, ctx).get("quest_reputation_multiplier", 1.0))
	return {"base": base, "multiplier": mult,
		"award": int(round(float(base) * maxf(0.0, mult)))}


## 任务结算点计算（QUEST_3 奖励倍率；未导出时 multiplier_known=false 且保持原值）。
static func quest_reward_award(quest_id: String, save: Dictionary,
		ctx: Dictionary = {}) -> Dictionary:
	var q := _quest_of(quest_id)
	var out := apply_quest_reward(int(q.get("gold", 0)), save, ctx)
	var kur := apply_quest_reward(int(q.get("kurestal", 0)), save, ctx)
	return {"gold": int(out.get("amount", 0)), "kurestal": int(kur.get("amount", 0)),
		"multiplier": float(out.get("multiplier", 1.0)),
		"multiplier_known": bool(out.get("multiplier_known", false))}


static func _settle_new_month(save: Dictionary, cal: Dictionary, ctx: Dictionary, acc: Dictionary) -> Dictionary:
	const Arena := preload("res://scripts/systems/battlethon_system.gd")
	const Siege := preload("res://scripts/systems/siege_system.gd")
	const Achievements := preload("res://scripts/systems/achievement_system.gd")
	var month := Arena.month_number(cal)
	if month <= int(save.get("last_settled_month", 1)):
		return {}
	var territory := Siege.monthly_report(save.get(SAVE_SIEGE_KEY, {}), save.get("locations", {}),
		facility_effects(save, ctx))
	var achievements := Achievements.monthly_income(Siege.achievement_state(save, Siege.achievement_table(save)))
	var gold := int(territory.gold) + int(achievements.gold)
	var crystals := int(territory.kurestal) + int(achievements.crystal)
	save["gold"] = int(save.get("gold", 0)) + gold
	save["kurestal"] = int(save.get("kurestal", 0)) + crystals
	var full := _full_tp(save, ctx)
	var fresh := refresh_tp_monthly(int(save.get("tp", 0)), full, true)
	if fresh.changed:
		save["tp"] = int(fresh.tp)
		acc.tp_restored += int(fresh.restored)
	acc.full_tp = full
	acc.month_refreshes += 1
	if save.get(Arena.SAVE_KEY) is Dictionary:
		var session := Arena.from_save(save[Arena.SAVE_KEY])
		save[Arena.SAVE_KEY] = Arena.to_save(Arena.check_month(session, month).state)
	save["last_settled_month"] = month
	return {"type": "monthly_income", "year": cal.year, "month": cal.month,
		"gold": gold, "kurestal": crystals, "territory": territory, "achievements": achievements}


## 统一入口主体。返回摘要：事件 / 资源变化 / 各系统触发。
static func advance_days(days: int, ctx: Dictionary = {}) -> Dictionary:
	var n := maxi(0, int(days))
	var save := _save_of(ctx)
	if n == 0:
		return {
			"ok": false, "days": 0, "reason": "no_days",
			"calendar": _calendar_from(save, ctx),
			"save_day": int(save.get(SAVE_DAY_KEY, 1)),
		}
	var cal := _calendar_from(save, ctx)
	var before := _resource_snapshot(save)
	var acc := {
		"training": {"days": 0, "skipped": 0, "xp_gained": 0, "tp_spent": 0,
			"level_ups": 0, "completed": [], "mode": "", "milestones": []},
		"quest": {"advanced": 0},
		"quest_ready": [],
		"recruitment": {"advanced": 0, "completed": 0, "window_closed": 0, "candidates": 0},
		"siege_ready": [],
		"months": 0, "weeks": 0, "years": 0,
		"tp_restored": 0, "month_refreshes": 0, "full_tp": 0,
	}
	var events: Array = []
	var hooks := _daily_hooks(save, ctx, acc)
	# 招募不在原版 OnDayPassed 广播序列（HOOK_ORDER 是 medium 推断）里，逐日单独推进，
	# 顺序放在广播之后，避免改动既有 dispatch 顺序语义。
	var recruit_hook := func(_day_ctx: Dictionary) -> Dictionary:
		return _hook_recruitment(save, ctx, acc)
	var hook_last := {}
	var i := 0
	while i < n:
		var r := dispatch(cal, 1, hooks)
		if not bool(r.get("ok", false)):
			break
		cal = r["calendar"]
		hook_last = r["results"]
		var rr: Dictionary = recruit_hook.call({"calendar": cal, "days": 1})
		if not rr.is_empty():
			hook_last["recruitment"] = rr
		var crossed_month := false
		for e in (r["events"] as Array):
			var kind := String((e as Dictionary).get("type", ""))
			if kind == "day_passed":
				continue
			events.append(e)
			match kind:
				"week_passed":
					acc["weeks"] = int(acc["weeks"]) + 1
				"month_passed":
					acc["months"] = int(acc["months"]) + 1
					crossed_month = true
				"year_passed":
					acc["years"] = int(acc["years"]) + 1
		if crossed_month:
			var income := _settle_new_month(save, cal, ctx, acc)
			if not income.is_empty():
				events.append(income)
		i += 1

	# ── 写回存档（Dictionary 引用语义 == 写回 SaveSystem.data）──
	if not save.is_empty():
		save[SAVE_DAY_KEY] = int(cal.get("current_day", int(save.get(SAVE_DAY_KEY, 1))))
		save[SAVE_CALENDAR_KEY] = _calendar_to_save(cal)
	var after := _resource_snapshot(save)

	var league_left := days_before_match(cal,
		int(ctx.get("base_days_before_match", DEFAULT_DAYS_BEFORE_MATCH)))
	var league_state: Dictionary = {}
	var raw_lg = save.get(SAVE_LEAGUE_KEY, null)
	if raw_lg is Dictionary:
		league_state = raw_lg
	var siege_last: Dictionary = {}
	if hook_last.get("siege") is Dictionary:
		siege_last = hook_last["siege"]
	var recruit_last: Dictionary = {}
	if hook_last.get("recruitment") is Dictionary:
		recruit_last = hook_last["recruitment"]
	var quest_last: Dictionary = {}
	if hook_last.get("quest") is Dictionary:
		quest_last = hook_last["quest"]
	var effects := facility_effects(save, ctx)
	var full_tp := int(acc["full_tp"])
	if full_tp <= 0:
		full_tp = _full_tp(save, ctx)
	return {
		"ok": true,
		"days": n,
		"calendar": cal,
		"date": date_string(cal),
		"save_day": int(cal.get("current_day", 1)),
		"events": events,
		"month_passed": int(acc["months"]) > 0,
		"months_passed": int(acc["months"]),
		"week_passed": int(acc["weeks"]) > 0,
		"weeks_passed": int(acc["weeks"]),
		"year_passed": int(acc["years"]) > 0,
		"days_b4_match": league_left,
		"tp": {
			"before": int(before.get("tp", 0)),
			"after": int(after.get("tp", 0)),
			"full": full_tp,
			"restored": int(acc["tp_restored"]),
			"spent": int(acc["training"]["tp_spent"]),
			"month_refreshes": int(acc["month_refreshes"]),
		},
		"resources": {
			"gold": {"before": int(before.get("gold", 0)), "after": int(after.get("gold", 0))},
			"kurestal": {"before": int(before.get("kurestal", 0)),
				"after": int(after.get("kurestal", 0))},
			"tp": {"before": int(before.get("tp", 0)), "after": int(after.get("tp", 0))},
		},
		"training": acc["training"],
		"league": {
			"days_b4_match": league_left,
			"declare_match": league_left <= 0,
			"season_day": int(league_state.get("season_day", 0)),
			"advanced": not league_state.is_empty(),
		},
		"siege": {
			"ready": acc["siege_ready"],
			"sieging": siege_last.get("sieging", []),
		},
		"quest": {
			"advanced": int(acc["quest"]["advanced"]),
			"ready": acc["quest_ready"],
			"reputation_multiplier": float(quest_last.get("reputation_multiplier", 1.0)),
			"reward_multiplier": float(quest_last.get("reward_multiplier", 1.0)),
			"reward_multiplier_known": bool(quest_last.get("reward_multiplier_known", false)),
		},
		"recruitment": {
			"advanced": int(acc["recruitment"]["advanced"]),
			"completed": int(acc["recruitment"]["completed"]),
			"window_closed": int(acc["recruitment"]["window_closed"]),
			"candidates": int(recruit_last.get("candidates", 0)),
		},
		"effects": effects,
		"hook_results": hook_last,
	}


## 每日钩子表：内置 6 个（HOOK_ORDER），ctx.hooks 可逐个覆盖。
static func _daily_hooks(save: Dictionary, ctx: Dictionary, acc: Dictionary) -> Dictionary:
	var hooks := {
		"event": func(day_ctx: Dictionary) -> Dictionary:
			return _hook_event(save, day_ctx),
		"siege": func(day_ctx: Dictionary) -> Dictionary:
			return _hook_siege(save, ctx, day_ctx, acc),
		"quest": func(day_ctx: Dictionary) -> Dictionary:
			return _hook_quest(save, ctx, acc),
		"training": func(_day_ctx: Dictionary) -> Dictionary:
			return _hook_training(save, ctx, acc),
		"league": func(day_ctx: Dictionary) -> Dictionary:
			return _hook_league(save, ctx, day_ctx),
		"endgame": func(_day_ctx: Dictionary) -> Dictionary:
			return _hook_endgame(save),
	}
	var extra = ctx.get("hooks", null)
	if extra is Dictionary:
		for k in (extra as Dictionary).keys():
			if (extra[k] as Variant) is Callable:
				hooks[String(k)] = extra[k]
	return hooks


# ── 内置钩子 ─────────────────────────────────────────────
## TklEvent / 围城时长：save["events"] 里带 days_left 的条目按天递减。
static func _hook_event(save: Dictionary, day_ctx: Dictionary) -> Dictionary:
	var raw = save.get(SAVE_EVENT_KEY, null)
	if not (raw is Dictionary):
		return {"ok": false, "reason": "no_event_state"}
	var r := tick_events(raw, int(day_ctx.get("days", 1)))
	save[SAVE_EVENT_KEY] = r["events"]
	return {"ok": true, "expired": r["expired"]}


## 围城天数：siege_end_day 是绝对天数（SiegeSystem.start_siege 用当前 day），
## 这里只读扫描并报告"可结算"，结算仍由 scenes/siege.gd 调 SiegeSystem.resolve_siege。
## 同时给出设施围城效果倍率（战利 ×1.2 / 费用 ×0.8），供结算点一行消费（B5）。
static func _hook_siege(save: Dictionary, ctx: Dictionary, day_ctx: Dictionary,
		acc: Dictionary) -> Dictionary:
	var raw = save.get(SAVE_SIEGE_KEY, null)
	if not (raw is Dictionary):
		return {"ok": false, "reason": "no_siege_state"}
	var eff := facility_effects(save, ctx)
	var day := int((day_ctx["calendar"] as Dictionary).get("current_day", 1))
	var ready: Array = []
	var sieging: Array = []
	for pid in (raw as Dictionary).keys():
		var st = (raw as Dictionary)[pid]
		if not (st is Dictionary):
			continue
		if String((st as Dictionary).get("state", "")) != "SIEGE":
			continue
		var end_day := int((st as Dictionary).get("siege_end_day", day + 1))
		if day >= end_day:
			ready.append(String(pid))
			if not (acc["siege_ready"] as Array).has(String(pid)):
				acc["siege_ready"].append(String(pid))
		else:
			sieging.append(String(pid))
	return {"ok": true, "ready": ready, "sieging": sieging,
		"loot_multiplier": float(eff.get("siege_loot_multiplier", 1.0)),
		"cost_multiplier": float(eff.get("siege_cost_multiplier", 1.0))}


## 任务 RequiredDays：存档形态（QuestSystem.to_save）→ QuestSystem.advance_day → 写回。
## 同时给出设施任务效果倍率（声望 ×2 / 奖励倍率未导出），供任务结算点消费（B5）。
static func _hook_quest(save: Dictionary, ctx: Dictionary, acc: Dictionary) -> Dictionary:
	var raw = save.get(SAVE_QUEST_KEY, null)
	if not (raw is Dictionary):
		return {"ok": false, "reason": "no_quest_state"}
	var st := _quest_state_from_save(raw)
	var active := (st["active"] as Dictionary).size()
	st = QUEST_SYSTEM.advance_day(st, 1)
	var ready: Array = []
	for qid in (st["active"] as Dictionary).keys():
		if QUEST_SYSTEM.is_due(st, String(qid)):
			ready.append(String(qid))
			if not (acc["quest_ready"] as Array).has(String(qid)):
				acc["quest_ready"].append(String(qid))
	save[SAVE_QUEST_KEY] = QUEST_SYSTEM.to_save(st)
	acc["quest"]["advanced"] = int(acc["quest"]["advanced"]) + active
	var eff := facility_effects(save, ctx)
	return {"ok": true, "active": active, "ready": ready,
		"reputation_multiplier": float(eff.get("quest_reputation_multiplier", 1.0)),
		"reward_multiplier": float(eff.get("quest_reward_multiplier", 1.0)),
		"reward_multiplier_known": bool(eff.get("quest_reward_multiplier_known", false))}


## 训练 XP / TP：
##   ① 已用 TP 买过训练天数（TrainingManager.trainingDays[] → is_in_training + training_days_total）
##      → 按天推进 DaysTrained，结业置 is_in_training=false（费率在 start_training 时已扣）。
##      期间每天仍记 `xp_per_day × 设施训练效果倍率`：原版 DaysTrained 的属性/经验效果未导出，
##      重制层用它桥接等级成长（与切片模式同一 XP 基准，标 TODO）。
##   ② 切片模式（无 training_days_total）→ 每天 -1 TP、+xp_per_day×设施效果。
static func _hook_training(save: Dictionary, ctx: Dictionary, acc: Dictionary) -> Dictionary:
	var available := Party.members(save)
	var result := {"ok": false, "reason": "no_unit"}
	if available.is_empty():
		acc["training"]["skipped"] = int(acc["training"]["skipped"]) + 1
	for key in available:
		var unit: Dictionary = available[key]
		if key != "captain" and not unit.get("is_in_training", false):
			continue
		var outcome := _train_member(save, ctx, acc, key, unit)
		if outcome.ok or not result.ok:
			result = outcome
	return result


static func _train_member(save: Dictionary, ctx: Dictionary, acc: Dictionary, key: String, unit: Dictionary) -> Dictionary:
	var tp := int(save.get("tp", 0))
	var total := int(unit.get("training_days_total", 0))
	if total == 0 and unit.has("training_type") and not unit.get("is_in_training", false):
		acc.training.skipped += 1
		return {"ok": false, "reason": "rest", "tp": tp}
	if total > 0:
		if not bool(unit.get("is_in_training", false)):
			acc["training"]["skipped"] = int(acc["training"]["skipped"]) + 1
			return {"ok": false, "reason": "training_completed", "tp": tp}
		var gain := _xp_per_day(save, ctx)
		var level_before := int(unit.get("level", 1))
		var r := advance_training([unit], 1)
		var u: Dictionary = r["units"][0]
		u = TRAINING_SYSTEM.gain_xp(u, gain)
		if u.has("training_type"):
			var multiplier := float(facility_effects(save, ctx).get("training_effectiveness_multiplier", 1.0))
			var outcome := TRAINING_SYSTEM.settle_day(u, int(u.training_type), int(u.days_trained), multiplier)
			u = outcome.unit
			for event in outcome.events:
				event.member = key
				acc.training.milestones.append(event)
		Party.grow(u, level_before)
		Party.store(save, key, u)
		acc["training"]["days"] = int(acc["training"]["days"]) + 1
		acc["training"]["mode"] = "bought_days"
		acc["training"]["xp_gained"] = int(acc["training"]["xp_gained"]) + gain
		var level_after := int(u.get("level", 1))
		if level_after > level_before:
			acc["training"]["level_ups"] = int(acc["training"]["level_ups"]) + (level_after - level_before)
		if not (r["completed"] as Array).is_empty():
			acc["training"]["completed"].append(String(u.get("unit_id", "")))
		return {"ok": true, "mode": "bought_days", "tp": tp, "xp": gain,
			"days_trained": int(u.get("days_trained", 0)),
			"completed": not bool(u.get("is_in_training", true))}
	var gain := _xp_per_day(save, ctx)
	if tp <= 0:
		acc["training"]["skipped"] = int(acc["training"]["skipped"]) + 1
		return {"ok": false, "reason": "no_tp", "tp": tp}
	var level_before := int(unit.get("level", 1))
	var tr := TRAINING_SYSTEM.train_one_day(unit, tp, gain)
	if not bool(tr.get("ok", false)):
		acc["training"]["skipped"] = int(acc["training"]["skipped"]) + 1
		return {"ok": false, "reason": String(tr.get("reason", "train_failed")), "tp": tp}
	var next: Dictionary = tr["state"]
	Party.store(save, key, next)
	save["tp"] = int(tr["tp"])
	acc["training"]["days"] = int(acc["training"]["days"]) + 1
	acc["training"]["mode"] = "daily_xp"
	acc["training"]["xp_gained"] = int(acc["training"]["xp_gained"]) + gain
	acc["training"]["tp_spent"] = int(acc["training"]["tp_spent"]) + 1
	var level_after := int(next.get("level", 1))
	if level_after > level_before:
		acc["training"]["level_ups"] = int(acc["training"]["level_ups"]) + (level_after - level_before)
	return {"ok": true, "mode": "daily_xp", "tp": int(tr["tp"]), "xp": gain,
		"level": level_after, "level_up": level_after > level_before}


## 联赛倒计时：原版 CalendarManager.CheckDaysB4MatchUpdate（0x4C4410）把剩余天数交给
## LeagueManager.AdjustDaysBeforeMatch（0x71F88C，纯减法）；本实现取"剩余 = base - 已过天数"
## 的语义（不再逐日扣，避免重复扣减），并把该值写回联赛存档的 days_b4_match。
##
## 联赛自己的 days_left（B11）：首场间隔 = 层内 `days_to_first_match`（village 14 / 其余 42，
## data/league.json），之后每场结束重置为 28（constants.days_before_match）。这里逐日递减它，
## 再与日历倒计时取近者写回 —— 既保留原版两层倒计时，又不让日历把首场间隔冲掉。
static func _hook_league(save: Dictionary, ctx: Dictionary, day_ctx: Dictionary) -> Dictionary:
	var cal: Dictionary = day_ctx["calendar"]
	var base := int(ctx.get("base_days_before_match", DEFAULT_DAYS_BEFORE_MATCH))
	var left := days_before_match(cal, base)
	var raw = save.get(SAVE_LEAGUE_KEY, null)
	var season_day := 0
	if raw == null and save.has("_slot"):
		raw = LEAGUE_SYSTEM.new_season(0, _league_data(ctx))
	var own_left := left
	var first_days := base
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		var st: Dictionary = raw
		var ldata := _league_data(ctx)
		var step := int(day_ctx.get("days", 1))
		if not ldata.is_empty():
			first_days = LEAGUE_SYSTEM.first_match_days(int(st.get("league_index", 0)), ldata)
			if not st.has("days_left"):
				st["days_left"] = first_days
			st = LEAGUE_SYSTEM.advance_day(st, ldata, step)
		else:
			if not st.has("days_left"):
				st["days_left"] = left
			st["season_day"] = int(st.get("season_day", 0)) + step
			st["days_left"] = maxi(0, int(st["days_left"]) - step)
		own_left = int(st.get("days_left", left))
		# 层内倒计时独立于日历 daysB4Match（原版是两个倒计时：层内首场间隔 / daysB4Match）
		st["days_left"] = own_left
		st["days_b4_match"] = left
		save[SAVE_LEAGUE_KEY] = st
		season_day = int(st.get("season_day", 0))
	return {"ok": true, "days_b4_match": left, "declare_match": left <= 0,
		"season_day": season_day, "days_left": own_left,
		"first_match_days": first_days,
		"subsequent_days": LEAGUE_SYSTEM.subsequent_days(_league_data(ctx))}


## 招募：RecruitmentSystem.advance_days（搜索倒计时 → 候选窗口），存档走 to_save_dict/from_save_dict。
## 注意：原版存档键（Rec*）里没有"候选窗口剩余天数"，`from_save_dict` 每次恢复都会把窗口
## 重置成 7 天 → 这里用扩展键 `_window_days` 让窗口天数能逐日延续（场景 _save_state 也会带）。
static func _hook_recruitment(save: Dictionary, ctx: Dictionary, acc: Dictionary) -> Dictionary:
	if save.is_empty():
		return {"ok": false, "reason": "no_recruit_state"}
	var dlc: Dictionary = ctx.dlc if ctx.has("dlc") else RECRUIT_SYSTEM.dlc_for_save(save)
	var options := {"dlc": dlc}
	if RECRUIT_SYSTEM.has_dlc_heroes(dlc):
		options.ctx = RECRUIT_SYSTEM.requirements_from_save(save, dlc)
		if not options.ctx.leagues.is_empty():
			var special: Dictionary = save.get("recruitment_unique", {})
			special.leagues = options.ctx.leagues
			save["recruitment_unique"] = special
	var raw = save.get(SAVE_RECRUIT_KEY, null)
	if not raw is Dictionary or raw.is_empty():
		var waiting := RECRUIT_SYSTEM.new_state()
		RECRUIT_SYSTEM.load_unique_state(waiting, save, dlc)
		var progress := RECRUIT_SYSTEM.advance_unique_days(waiting, 1, options)
		RECRUIT_SYSTEM.save_unique_state(progress.state, save)
		return {"ok": false, "reason": "no_recruit_state"}
	if not acc.has("recruit_calendar"):
		acc.recruit_calendar = _calendar_from(save, ctx)
	var calendar: Dictionary = advance_calendar(acc.recruit_calendar, 1).calendar
	acc.recruit_calendar = calendar
	var year := RECRUIT_SYSTEM.year_for_calendar(int(calendar.year))
	var month := int(calendar.month)
	var st := RECRUIT_SYSTEM.from_save_dict(raw, year, month)
	RECRUIT_SYSTEM.load_unique_state(st, save, dlc)
	var before_window := int(st.get("window_days", 0))
	var rng = ctx.get("rng", null)
	var rng_arg: RandomNumberGenerator = null
	if rng is RandomNumberGenerator:
		rng_arg = rng
	var result := RECRUIT_SYSTEM.advance_days(st, 1, rng_arg, year, month, options)
	var next: Dictionary = result.state
	RECRUIT_SYSTEM.save_unique_state(next, save)
	var candidates := (next.get("candidates", []) as Array).size()
	save[SAVE_RECRUIT_KEY] = RECRUIT_SYSTEM.to_save_dict(next, RECRUIT_SYSTEM.pool_year_for(year))
	acc["recruitment"]["advanced"] = int(acc["recruitment"]["advanced"]) + 1
	if bool(result.get("completed", false)):
		acc["recruitment"]["completed"] = int(acc["recruitment"]["completed"]) + 1
		acc["recruitment"]["candidates"] = candidates
	elif candidates == 0 and int(next.get("days_total", 0)) > 0 \
			and int(next.get("window_days", 0)) == 0 and before_window > 0:
		acc["recruitment"]["window_closed"] = int(acc["recruitment"]["window_closed"]) + 1
	return {"ok": true, "completed": bool(result.get("completed", false)),
		"candidates": candidates, "window_days": int(next.get("window_days", 0))}


## 终局：只读（LeagueComplete / TotalLeaguePassed → EndGameControl 条件），不写存档。
static func _hook_endgame(save: Dictionary) -> Dictionary:
	var complete := false
	var passed := 0
	var raw = save.get(SAVE_LEAGUE_KEY, null)
	if raw is Dictionary:
		complete = LEAGUE_SYSTEM.is_final_champion(raw)
		passed = int((raw as Dictionary).get("total_league_passed", 0))
	var extra: bool = save.get("dlc_enabled", "") != "magna_germania" or bool(save.get("climax_won", false))
	var shown := bool(save.get("end_game", {}).get("shown", false))
	return {"ok": true, "league_complete": complete, "total_league_passed": passed,
		"endgame_ready": complete and passed >= 1 and extra and not shown}


# ── 内部工具 ─────────────────────────────────────────────
static func _save_of(ctx: Dictionary) -> Dictionary:
	var raw = ctx.get("save", null)
	if raw is Dictionary:
		return raw
	return {}


static func _resource_snapshot(save: Dictionary) -> Dictionary:
	return {
		"gold": int(save.get("gold", 0)),
		"kurestal": int(save.get("kurestal", 0)),
		"tp": int(save.get("tp", 0)),
	}


## 起始日历：ctx.calendar → save["calendar"] → 由 save["day"] 反推（day 是累计天数）。
static func _calendar_from(save: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw = ctx.get("calendar", null)
	if not (raw is Dictionary):
		raw = save.get(SAVE_CALENDAR_KEY, null)
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		return _calendar_from_dict(raw)
	var cal := new_calendar()
	var day := int(save.get(SAVE_DAY_KEY, 1))
	if day > 1:
		var adv := advance_calendar(cal, day - 1)
		if bool(adv.get("ok", false)):
			return adv["calendar"]
	return cal


static func _calendar_from_dict(d: Dictionary) -> Dictionary:
	var cal := new_calendar()
	for k in ["year", "month", "week", "day", "current_day", "days", "battle_days",
			"battle_type", "is_match_declared"]:
		if d.has(k):
			cal[k] = d[k]
	cal["year"] = maxi(1, int(cal.get("year", 1)))
	cal["month"] = clampi(int(cal.get("month", 1)), 1, 12)
	cal["week"] = clampi(int(cal.get("week", 1)), 1, WEEKS_IN_MONTH)
	cal["day"] = clampi(int(cal.get("day", 1)), 1, DAYS_IN_WEEK)
	cal["current_day"] = maxi(1, int(cal.get("current_day", 1)))
	cal["days_in_month"] = DAYS_IN_MONTH
	cal["days_b4_match"] = days_before_match(cal)
	if not d.has("days"):
		cal["days"] = cal["days_b4_match"]
	return cal


## 存档形态：结构化字段 + 对齐 PlayerPrefs CurrentDate 的 6 段串（"年/月/周/日/剩余天数/布尔"）。
static func _calendar_to_save(cal: Dictionary) -> Dictionary:
	var y := int(cal.get("year", 1))
	var m := int(cal.get("month", 1))
	var w := int(cal.get("week", 1))
	var d := int(cal.get("day", 1))
	var days_left := int(cal.get("days", 0))
	var declared := bool(cal.get("is_match_declared", false))
	return {
		"year": y, "month": m, "week": w, "day": d,
		"current_day": int(cal.get("current_day", 1)),
		"days": days_left,
		"days_b4_match": days_before_match(cal),
		"days_in_month": DAYS_IN_MONTH,
		"battle_days": int(cal.get("battle_days", 0)),
		"battle_type": int(cal.get("battle_type", BATTLE_TYPE["league"])),
		"is_match_declared": declared,
		"date": date_string(cal),
		"current_date": "%d/%d/%d/%d/%d/%s" % [y, m, w, d, days_left,
			"True" if declared else "False"],
	}


static func _facility_data() -> Dictionary:
	if _facility_data_cache.is_empty():
		_facility_data_cache = FACILITY_SYSTEM.load_data()
	return _facility_data_cache


static func _league_data(ctx: Dictionary) -> Dictionary:
	var raw = ctx.get("league_data", null)
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		return raw
	if _league_data_cache.is_empty():
		var path := "res://data/league.json"
		if FileAccess.file_exists(path):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
			if parsed is Dictionary:
				_league_data_cache = parsed
	return _league_data_cache


static func _facility_state(save: Dictionary, ctx: Dictionary) -> Dictionary:
	var raw = ctx.get("facility_state", null)
	if raw is Dictionary:
		return raw
	for key in [SAVE_FACILITY_ALT_KEY, SAVE_FACILITY_KEY]:
		var v = save.get(key, null)
		if v is Dictionary and not (v as Dictionary).is_empty():
			return v
	return {}


## TP 上限 = TP 基础上限（默认 15）+ 训练设施累加加成 + 联赛层累加加成。
## 设施/联赛两项都取自原版反汇编（见 `TP_BASE_FULL` / `TP_INC_PER_LEAGUE` 注释）；**不再**
## 使用 `UpgradeFacilitySystem.effects().max_tp_bonus`（那是"后级覆盖前级"的 3→6 语义，
## 与原版 GetMaxTP 里两次独立 `IncreaseMaxTP(3)/(6)` 的**累加**语义不同）。
static func _full_tp(save: Dictionary, ctx: Dictionary) -> int:
	const Siege := preload("res://scripts/systems/siege_system.gd")
	var full := maxi(0, int(ctx.get("base_full_tp", TP_BASE_FULL)))
	full += training_tp_bonus(save, ctx)
	full += league_tp_bonus(save, ctx)
	full += int(Siege.monthly_report(save.get(SAVE_SIEGE_KEY, {}), save.get("locations", {})).training_point)
	return full


## 训练设施给 TP 上限的加成：TRAINING_1 → +3，TRAINING_2 → +6（**累加**，满级 9）。
## 等级口径与 `UpgradeFacilitySystem.level_of` 一致（count 从 -1 起，等级 = count+1）。
static func training_tp_bonus(save: Dictionary, ctx: Dictionary = {}) -> int:
	var st := _facility_state(save, ctx)
	if st.is_empty():
		return 0
	var lvl := FACILITY_SYSTEM.level_of(st, "training")
	var bonus := 0
	for need in TP_TRAINING_BONUS.keys():
		if lvl >= int(need):
			bonus += int(TP_TRAINING_BONUS[need])
	return bonus


## 联赛层推进给 TP 上限的加成：累计 `TP_INC_PER_LEAGUE`（[1,1,2,3] → 1/2/4/7）。
## 层号取存档 `league.league_index`（0 = Village），也接受原版字段名 `league` / ctx 覆盖。
static func league_tp_bonus(save: Dictionary, ctx: Dictionary = {}) -> int:
	var idx := 0
	var override = ctx.get("league_index", null)
	if override is int or override is float:
		idx = int(override)
	else:
		var raw = save.get(SAVE_LEAGUE_KEY, null)
		if raw is Dictionary:
			var st: Dictionary = raw
			idx = int(st.get("league_index", st.get("league", 0)))
	idx = clampi(idx, 0, TP_INC_PER_LEAGUE.size())
	var bonus := 0
	for i in idx:
		bonus += int(TP_INC_PER_LEAGUE[i])
	return bonus


## 公开别名：当前存档的 TP 上限（场景侧显示 `tp / full_tp` 直接用这个，不复制公式）。
static func full_tp_max(save: Dictionary, ctx: Dictionary = {}) -> int:
	return _full_tp(save, ctx)


## 每日训练 XP = 基准 × 训练设施效果倍率（×2 只放大效果，不减消耗）。
static func _xp_per_day(save: Dictionary, ctx: Dictionary) -> int:
	var base := int(ctx.get("xp_per_day", DEFAULT_XP_PER_DAY))
	return apply_training_xp(base, save, ctx)


## 任务数据缓存（data/quests.json，任务结算点计算 rep_points/gold 用）。
static func _quest_data() -> Dictionary:
	if _quest_data_cache.is_empty():
		var path := "res://data/quests.json"
		if FileAccess.file_exists(path):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
			if parsed is Dictionary:
				_quest_data_cache = parsed
	return _quest_data_cache


static func _quest_of(quest_id: String) -> Dictionary:
	return (_quest_data().get("quests", {}) as Dictionary).get(quest_id, {})


## 存档形态 → QuestSystem state（to_save 只保留 active 的 days_left）。
static func _quest_state_from_save(d: Dictionary) -> Dictionary:
	var st := QUEST_SYSTEM.new_state()
	var completed = d.get("completed_quests", [])
	if completed is Array:
		for qid in (completed as Array):
			st["completed"][String(qid)] = true
	var active = d.get("active_quests", {})
	if active is Dictionary:
		for qid in (active as Dictionary).keys():
			var v = (active as Dictionary)[qid]
			var days_left := 0
			if v is Dictionary:
				days_left = int((v as Dictionary).get("days_left", 0))
			elif v is int or v is float:
				days_left = int(v)
			st["active"][String(qid)] = {"days_left": maxi(0, days_left), "accepted_day": 0}
	var rep = d.get("reputation", {})
	if rep is Dictionary:
		for t in (st["reputation"] as Dictionary).keys():
			if (rep as Dictionary).has(t) and (rep as Dictionary)[t] is Dictionary:
				st["reputation"][t] = {
					"tier": int(((rep as Dictionary)[t] as Dictionary).get("tier", 0)),
					"points": int(((rep as Dictionary)[t] as Dictionary).get("points", 0)),
				}
	var ts = d.get("total_story", {})
	if ts is Dictionary:
		for t in (st["total_story"] as Dictionary).keys():
			if (ts as Dictionary).has(t):
				st["total_story"][t] = int((ts as Dictionary)[t])
	return st
