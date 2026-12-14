class_name BattlethonSystem
extends RefCounted
## Battlethon 竞技场 —— 纯逻辑层，不依赖场景，可单测。
##
## 数据来源（data/battlethon.json 的 _meta 有完整出处）：
##   - dump.cs BattlethonManager(3982) / BattlethonPanel(3983) / BattlethonPanel.State(3984)
##   - 反汇编 BattleManager.GenerateBattleResultBattlethon(0x5EC1B8)：
##       金   = (int)(100.0 + 100.0 * Σ_{i=1..n} i)
##       水晶 = (int)(1.0   + 0.2   * Σ_{i=1..n} i)
##     常量在 .rodata：0x103D624 = 100.0、0x104631C = 0.2（读出值）
##   - 反汇编 BattlethonPanel.GetResource(0x4B6BA0) / BattleManager.GetResource(0x5EC180)：
##     同一个 init + incre*Σi 循环（两处实现一致，互为佐证）
##   - 反汇编 BattlethonPanel.OnClickButton(0x4B7B28)：场次显示 = count + 1
##   - 反汇编 BattlethonPanel.ApplyCloseBattletthonPanel(0x4B793C)：关面板把 count 清 0
##   - save_schema：LastBattlethonMonth / 『BattlethonMatchNumber 』（原版键名含空格）/ BackFromBattlethon
##   - achievements.json B1-B4：Decathon(10)/On A Rollathon(15)/Thontastic(20)/Best-o-thon(30)
##
## 边界（反汇编确认）：
##   n == 0  → gold 0 / kurestal 0（0x5EC2B4 cbz → 0x5ECAC4）
##   n <  0  → gold 100 / kurestal 1（0x5EC2BC b.le → 0x5ECAD0）
##
## 缺什么：每场对手强度曲线（UnitGenerator.GenerateUnitsBattlethon 的表）、
## 月度重置的精确时机、bestBattlethonMatchRecord 的写回点。见 json 的 _todo。

const SAVE_KEY := "battlethon"
const DEFAULT_GOLD_INIT := 100.0
const DEFAULT_GOLD_INCRE := 100.0
const DEFAULT_KURESTAL_INIT := 1.0
const DEFAULT_KURESTAL_INCRE := 0.2
const DEFAULT_ACHIEVEMENTS := [10, 15, 20, 30]


static func new_state() -> Dictionary:
	return {
		"streak": 0,             # 当前连胜（BattlethonPanel._battlethonBattleCount）
		"best": 0,               # 最佳连胜（BattlethonManager.bestBattlethonMatchRecord）
		"matches": 0,            # 本次竞技场累计场次（BattlethonMatchNumber）
		"banked_gold": 0,        # 已赢到手、尚未领取的金币（面板 CONFIRMATION TO EXIT 会清空进度）
		"banked_kurestal": 0,
		"last_month": 0,         # LastBattlethonMonth
		"back_from": false,      # BackFromBattlethon（样本 -1，语义 TODO；这里只做 bool）
		"finished": false,       # 本次是否已结束（输掉或主动离开）
	}


static func _formula(data: Dictionary, side: String) -> Dictionary:
	var r: Dictionary = (data.get("reward", {}) as Dictionary).get(side, {}) as Dictionary
	if side == "gold":
		return {"init": float(r.get("init", DEFAULT_GOLD_INIT)),
			"incre": float(r.get("increment", DEFAULT_GOLD_INCRE))}
	return {"init": float(r.get("init", DEFAULT_KURESTAL_INIT)),
		"incre": float(r.get("increment", DEFAULT_KURESTAL_INCRE))}


## Σ_{i=1..n} i
static func triangular(n: int) -> int:
	if n <= 0:
		return 0
	return n * (n + 1) / 2


## 第 n 场胜利的奖励（n = 这一场打完后达到的连胜数）。
## 严格按反汇编：n==0 → 0/0；n<0 → 100/1；否则 init + incre*Σi 后截断取整。
static func reward_for(streak: int, data: Dictionary = {}) -> Dictionary:
	if streak == 0:
		return {"gold": 0, "kurestal": 0, "streak": 0, "source": "edge_zero"}
	if streak < 0:
		return {"gold": 100, "kurestal": 1, "streak": streak, "source": "edge_negative"}
	var g := _formula(data, "gold")
	var k := _formula(data, "kurestal")
	var sum: int = triangular(streak)
	var gold: float = g["init"] + g["incre"] * float(sum)
	var kurestal: float = k["init"] + k["incre"] * float(sum)
	return {
		"gold": int(gold),
		"kurestal": int(kurestal),
		"streak": streak,
		"triangular": sum,
		"raw_gold": gold,
		"raw_kurestal": kurestal,
		"source": "formula",
	}


## 打一场。
## won=true  → 连胜 +1、场次 +1，按新连胜发奖并记账
## won=false → 连胜清零、场次 +1、本次结束（banked 保留，等玩家领取）
## 返回 {ok, state, streak, reward, achievements}
static func resolve_battle(state: Dictionary, won: bool, data: Dictionary = {}) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	if bool(s.get("finished", false)):
		return {"ok": false, "state": s, "reason": "session_finished", "reward": {}, "achievements": []}
	s["matches"] = int(s.get("matches", 0)) + 1
	var reached: Array = []
	if won:
		s["streak"] = int(s.get("streak", 0)) + 1
		var reward := reward_for(int(s["streak"]), data)
		s["banked_gold"] = int(s.get("banked_gold", 0)) + int(reward["gold"])
		s["banked_kurestal"] = int(s.get("banked_kurestal", 0)) + int(reward["kurestal"])
		s["best"] = maxi(int(s.get("best", 0)), int(s["streak"]))
		reached = achievements_reached(int(s["streak"]), data)
		return {"ok": true, "state": s, "won": true, "streak": int(s["streak"]),
			"reward": reward, "achievements": reached}
	# 输：连胜清零（面板原文 your winning streak is lost once you lose）
	var lost_streak: int = int(s.get("streak", 0))
	s["streak"] = 0
	s["finished"] = true
	s["back_from"] = true
	return {"ok": true, "state": s, "won": false, "streak": 0,
		"lost_streak": lost_streak, "reward": {}, "achievements": []}


## 主动离开：进度作废（ApplyCloseBattletthonPanel → count = 0；确认弹窗文案亦如此）。
## 已 banked 的奖励仍可领取（面板原文：collect the rewards at the counter）。
static func leave(state: Dictionary) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	var had: int = int(s.get("streak", 0))
	s["streak"] = 0
	s["finished"] = true
	return {"ok": true, "state": s, "discarded_streak": had}


static func reenter(state: Dictionary) -> Dictionary:
	var session := state.duplicate(true)
	if session.get("finished", false):
		session["streak"] = 0
		session["matches"] = 0
		session["finished"] = false
		session["back_from"] = false
	return session


## 领取累积奖励（ReceivedRewards）：返回 reward 并把 banked 清零。
static func claim(state: Dictionary) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	var out := {"gold": int(s.get("banked_gold", 0)), "kurestal": int(s.get("banked_kurestal", 0))}
	s["banked_gold"] = 0
	s["banked_kurestal"] = 0
	return {"ok": true, "state": s, "reward": out}


## 达到了哪些连胜成就（B1-B4）。连胜是「当前」值 —— 原版成就在连胜达成瞬间触发。
static func achievements_reached(streak: int, data: Dictionary = {}) -> Array:
	var out: Array = []
	for a in data.get("achievements", []):
		var d: Dictionary = a
		if streak >= int(d.get("streak", 0)):
			out.append(String(d.get("code", "")))
	return out


## 成就进度：给成就系统用的「最高连胜」值（B1-B4 是 One_time + goal 1，靠达成事件，
## 所以这里返回是否新达成，避免重复加分）。
static func newly_reached(prev_streak: int, streak: int, data: Dictionary = {}) -> Array:
	var before := achievements_reached(prev_streak, data)
	var after := achievements_reached(streak, data)
	var out: Array = []
	for code in after:
		if not before.has(code):
			out.append(code)
	return out


## 面板文案态：Init(0) / Win(1) / Lost(2)（dump.cs BattlethonPanel.State）
static func panel_state(state: Dictionary) -> String:
	if bool(state.get("finished", false)):
		return "Lost" if int(state.get("matches", 0)) > 0 else "Init"
	return "Win" if int(state.get("streak", 0)) > 0 else "Init"


static func panel_state_id(state: Dictionary) -> int:
	match panel_state(state):
		"Win":
			return 1
		"Lost":
			return 2
		_:
			return 0


## 场次显示：OnClickButton 里是 count + 1
static func next_match_number(state: Dictionary) -> int:
	return int(state.get("streak", 0)) + 1


static func month_number(calendar: Dictionary, day: int = 1) -> int:
	if calendar.has("month"):
		return (maxi(1, int(calendar.get("year", 1))) - 1) * 12 + clampi(int(calendar.month), 1, 12)
	return 1 + floori(maxi(day - 1, 0) / 28.0)


static func current_session(save: Dictionary) -> Dictionary:
	var session := from_save(save.get(SAVE_KEY))
	var calendar = save.get("calendar")
	var month := month_number(calendar if calendar is Dictionary else {}, int(save.get("day", 1)))
	if int(session.last_month) <= 0:
		session.last_month = month
		return session
	return check_month(session, month).state


## 月度重开：LastBattlethonMonth 与当前月不同 → 连胜/场次归零（规则见 json.monthly）。
static func check_month(state: Dictionary, month: int, data: Dictionary = {}) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	var last: int = int(s.get("last_month", 0))
	if month == last:
		return {"ok": true, "reset": false, "state": s}
	var had_streak: int = int(s.get("streak", 0))
	s["streak"] = 0
	s["matches"] = 0
	s["last_month"] = month
	s["back_from"] = false
	s["finished"] = bool(state.get("finished", false)) or had_streak > 0 or int(state.get("matches", 0)) > 0
	return {"ok": true, "reset": true, "discarded_streak": had_streak, "state": s}


## 存档：键名对齐 save_schema（BattlethonMatchNumber 原版含空格，见 legacy_match_number_key）
static func to_save(state: Dictionary) -> Dictionary:
	return {
		"streak": int(state.get("streak", 0)),
		"best": int(state.get("best", 0)),
		"matches": int(state.get("matches", 0)),
		"banked_gold": int(state.get("banked_gold", 0)),
		"banked_kurestal": int(state.get("banked_kurestal", 0)),
		"last_month": int(state.get("last_month", 0)),
		"back_from": bool(state.get("back_from", false)),
		"finished": bool(state.get("finished", false)),
	}


static func from_save(saved, data: Dictionary = {}) -> Dictionary:
	var s: Dictionary = new_state()
	if not (saved is Dictionary):
		return s
	var d: Dictionary = saved
	s["streak"] = int(d.get("streak", 0))
	s["best"] = maxi(int(s.streak), int(d.get("best", d.get("best_battlethon_match_record", 0))))
	s["matches"] = int(d.get("matches", d.get("match_number", 0)))
	s["banked_gold"] = int(d.get("banked_gold", 0))
	s["banked_kurestal"] = int(d.get("banked_kurestal", 0))
	s["last_month"] = int(d.get("last_month", 0))
	s["back_from"] = bool(d.get("back_from", false))
	s["finished"] = bool(d.get("finished", int(s.streak) == 0 and (s.back_from or int(s.matches) > 0)))
	return s


## 原版真实键名（含空格，是拼写错误；迁移映射用）
static func legacy_match_number_key(slot: int = 0) -> String:
	return "BattlethonMatchNumber %d" % slot
