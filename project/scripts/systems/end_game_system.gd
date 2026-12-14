class_name EndGameSystem
extends RefCounted
## 终局（EndGame）—— 纯逻辑层，不依赖场景，可 headless 单测。
##
## 规则来源（全部可溯源；未导出的不补）：
##   - 触发：`LeagueManager.ProceedNextLeague`（0x718C18）在联赛层号越过第 4 层时写 `LeagueComplete=1`
##     并 `TotalLeaguePassed++`；`CalendarManager` 持有 `isLeagueComplete` / `isEndGameResultShown`
##     / `isEndlessModeEnable` 与 `EndGame` GameObject。结算界面只展示一次（`EndGameResultShown`）。
##   - 评分：`EndGameControl.CalculateRating`（0x56C748）逐条反汇编（本轮已把 7 项权重全部解出）：
##       score = (int)(领地% /100×2000) + (int)(升级% /100×2000) + (int)(声望% /100×2000)
##             + (int)(uniChar/avaUniChar ×1000)
##             + (int)(achievedAchievements / achievementsCount ×1000)      ← 名人堂项（成就完成率）
##             + min(500, (int)((Gold + 680×iKurestal) × 0.002))            ← 资源项
##             + {Normal:0, Hard:1000, Insane:2000}[difficulty]             ← 难度项
##             + (int)(((max(0, 月数-36) × -2) + 100) / 100 × 1500)         ← 联赛时长项
##       >= 10000 先写 9999（0x56C9B4 `str w8,[x20]`，x20 = &iRating），再按 9900/9600/9300/9000/8000/7000
##       降序判 SSS/SS/S/A/B/C，其余 D。
##       `GetPercentage` @0x56CAA8 = (int)(value / full * 100)，full<=0 未定义（本实现返回 0）。
##   - 各项满分基数（连同难度变化一起解出）：
##       领地 full = {Normal:16, Hard:18, Insane:19}，其它难度 13；value = 通关地下城数 + 空闲建筑数
##       升级 full = 41（16 设施 + 25 职业升级）；value = 已升设施 + 已升职业
##       声望 full = 12；value = QuestRoyal.GetQuestRepForEndGameResult()
##       独特角色 full(ava) = {Normal:10, Hard:12, Insane:13}（0x56C0B4/0x56C0C8/0x56C0D0）
##   常量出处：0x1046334 = 2000.0、0x104632C = 1000.0、0x1046330 = 0.002、0x1045CCC = 1500.0、
##              0x103D624 = 100.0；0x2A8 = 680（Kurestal→金 折算）。
##   - 难度来自 `PlayerInfoManager.get_Difficulty()`（0x69a034）：Normal=0 / Hard=1 / Insane=2。
##
## 未导出（保持 null，不猜）：DifficultySetting 的枚举名（label 只有 Normal/Hard/Insane 三串）。

const DATA_PATH := "res://data/end_game.json"

const RANK_ORDER := ["SSS", "SS", "S", "A", "B", "C", "D", "E"]

## 资源项常量（GetResources @0x56C230）：min(500, (int)((gold + 680*kurestal) * 0.002))
const RESOURCE_KURE_STAL_GOLD := 680
const RESOURCE_RATE := 0.002
const RESOURCE_CAP := 500

## 存档键（与原版 PlayerPrefs 对齐；场景/测试都从这里读，不各自拼字符串）
const SAVE_LOCATIONS := "locations"
const SAVE_SIEGE_POINTS := "siege_points"
const SAVE_CLASSADV := "classadv"
const SAVE_ACHIEVEMENTS := "achievements_state"
const SAVE_ACHIEVEMENTS_LEGACY := "achievements"
const SAVE_LEAGUE := "league"
const SAVE_END_GAME := "end_game"

## 职业进阶：5 条线 × 5 级 = 25（ClassAdvSystem.LINE_KEYS / PICK_NONE 的镜像值，
## 这里写常量避免系统层再引一个数据依赖；清空档不加载 classadv 数据也能算）。
const CLASS_UPGRADE_LINES := ["knight", "warrior", "thief", "archer", "magician"]
const CLASS_UPGRADE_PICK_NONE := 0
const MAX_CLASS_UPGRADES := 25
const UNIQUE_RARITY := 3          # RarityEnum.Unique

const UFS := preload("res://scripts/systems/upgrade_facility_system.gd")
const DLS := preload("res://scripts/systems/day_loop_system.gd")
const League := preload("res://scripts/systems/league_system.gd")
const Dlc := preload("res://scripts/systems/dlc_system.gd")


static func load_data() -> Dictionary:
	if not FileAccess.file_exists(DATA_PATH):
		push_warning("[EndGame] 数据缺失: %s" % DATA_PATH)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	return parsed if parsed is Dictionary else {}


static func new_state() -> Dictionary:
	return {
		"shown": false,          # EndGameResultShown
		"endless_mode": false,   # isEndlessModeEnable
		"league_complete": false,
		"total_league_passed": 0,
		"rating": "",
		"score": 0,
	}


# ── 触发判定 ─────────────────────────────────────────────
## DLC-1（§6「终局：第 4 层第 1 + 加冕决战胜利」）：DLC 开启时在 data 的 trigger 需求之外
## 追加一条 climax_won。**不改 data/end_game.json**（原版 2 条需求保持原样）。
## dlc_on = false 时返回空数组 → should_trigger 的行为与原版逐字一致。
const DLC_CLIMAX_REQUIREMENT := {
	"key": "climax_won",
	"required": true,
	"description_zh": "加冕决战胜利（DLC-1 §5.4 终幕第 1 步：美因茨大主教授大选帝侯金玺）",
}


static func dlc_requirements(dlc_on: bool) -> Array:
	if not dlc_on:
		return []
	return [DLC_CLIMAX_REQUIREMENT.duplicate(true)]


static func trigger_snapshot(save: Dictionary) -> Dictionary:
	var league := _dict_of(save, SAVE_LEAGUE)
	var ending := _dict_of(save, SAVE_END_GAME)
	return {
		"league_complete": League.is_final_champion(league),
		"total_league_passed": int(league.get("total_league_passed", 0)),
		"league_index": int(league.get("league_index", 0)),
		"end_game_shown": bool(ending.get("shown", false)),
		"endless_mode": bool(ending.get("endless_mode", false)),
		"climax_won": Dlc.climax_won(save),
		"dlc_enabled": String(save.get("dlc_enabled", "")),
	}


## snapshot 键：league_complete(bool) / total_league_passed(int) / end_game_shown(bool)
##              / league_index(int, 0..3) / endless_mode(bool)
##              / climax_won(bool，DLC 用)
## extra_requirements：额外需求条目（EndGameSystem.dlc_requirements）；默认空 = 原版行为。
static func should_trigger(snapshot: Dictionary, data: Dictionary,
		extra_requirements: Array = []) -> Dictionary:
	var trig: Dictionary = data.get("trigger", {})
	var league_complete := bool(snapshot.get("league_complete", false))
	var passed := int(snapshot.get("total_league_passed", 0))
	var shown := bool(snapshot.get("end_game_shown", false))
	var reqs: Array = []
	var unmet: Array = []
	var wanted: Array = []
	for r in trig.get("requirements", []):
		wanted.append(r)
	for r in extra_requirements:
		wanted.append(r)
	if snapshot.get("dlc_enabled") == Dlc.DLC_ID and not wanted.any(func(req): return req.get("key") == "climax_won"):
		wanted.append(DLC_CLIMAX_REQUIREMENT)
	for r in wanted:
		var key := String(r.get("key", ""))
		var ok := false
		var actual = null
		match key:
			"league_complete":
				ok = league_complete
				actual = league_complete
			"total_league_passed":
				ok = passed >= int(r.get("min", 1))
				actual = passed
			"climax_won":
				# DLC-1：加冕决战胜利（第 4 层第 1 名后才可能为 true）
				ok = bool(snapshot.get("climax_won", false))
				actual = bool(snapshot.get("climax_won", false))
			_:
				# 未知需求键：不假装满足，记 unmet
				ok = false
				actual = null
		reqs.append({"key": key, "ok": ok, "actual": actual, "min": r.get("min", null),
			"description_zh": String(r.get("description_zh", ""))})
		if not ok:
			unmet.append(key)
	if not unmet.is_empty():
		return {"ok": false, "reason": "requirements_unmet", "unmet": unmet, "requirements": reqs,
			"already_shown": shown}
	if shown:
		return {"ok": false, "reason": "already_shown", "unmet": [], "requirements": reqs,
			"endless_hint": bool(trig.get("post_end_game", {}).get("endless_mode", true))}
	return {"ok": true, "reason": "", "unmet": [], "requirements": reqs, "already_shown": false}


## 标记已展示（对齐 EndGameResultShown 存档键 + 无尽模式）。
static func mark_shown(state: Dictionary) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	s["shown"] = true
	s["endless_mode"] = true
	return s


# ── 领地状态：世界地图 / 围城 / 终局共用一份事实源（A4）────────
## 「已解放」= locations[id].liberated（唯一事实源）。
## 围城战绩 siege_points[id] 保留（state/captured/天数/结果）；旧版本围城胜利只写了 siege_points，
## 所以读取侧做并集兼容（同一 id 只算一次）。siege.gd 补写 locations 后本兼容作为旧档兼容继续保留。
static func location_liberated(save: Dictionary, id: String) -> bool:
	if bool(_entry_of(save, SAVE_LOCATIONS, id).get("liberated", false)):
		return true
	return bool(_entry_of(save, SAVE_SIEGE_POINTS, id).get("captured", false))


## 解放来源："locations"（地图/围城写入了事实源）/"siege_points"（旧档只有围城战绩）/""
static func location_source(save: Dictionary, id: String) -> String:
	if bool(_entry_of(save, SAVE_LOCATIONS, id).get("liberated", false)):
		return "locations"
	if bool(_entry_of(save, SAVE_SIEGE_POINTS, id).get("captured", false)):
		return "siege_points"
	return ""


## 全部已解放 id（locations ∪ 旧围城战绩，去重排序）。
static func liberated_ids(save: Dictionary) -> Array:
	var out: Array = []
	for id: String in _ids_of(save, SAVE_LOCATIONS):
		if bool(_entry_of(save, SAVE_LOCATIONS, id).get("liberated", false)):
			out.append(id)
	for id: String in _ids_of(save, SAVE_SIEGE_POINTS):
		if out.has(id):
			continue
		if bool(_entry_of(save, SAVE_SIEGE_POINTS, id).get("captured", false)):
			out.append(id)
	out.sort()
	return out


## 领地统计：{liberated, total, pct, raw, ids}。known_ids 给出时按它限定范围（缺省用 total）。
static func territory_summary(save: Dictionary, total: int, known_ids: Array = []) -> Dictionary:
	var ids := liberated_ids(save)
	var picked: Array = []
	for id in ids:
		if known_ids.is_empty() or known_ids.has(id):
			picked.append(id)
	var full := total
	if not known_ids.is_empty():
		full = known_ids.size()
	var n := picked.size()
	return {
		"liberated": n,
		"total": full,
		"pct": pct(mini(n, full), full) if full > 0 else 0,
		"raw": "%d/%d" % [n, full],
		"ids": picked,
	}


## 标记领地已解放：写 locations[id] = {liberated:true, source:...}（事实源）。
## source: "map"（世界地图花金币）/"siege"（围城攻占）。返回写入的条目。
static func mark_location_liberated(save: Dictionary, id: String, source: String = "map") -> Dictionary:
	var locs := _dict_of(save, SAVE_LOCATIONS)
	var entry := _entry_of(save, SAVE_LOCATIONS, id)
	entry["liberated"] = true
	entry["source"] = source
	locs[id] = entry
	save[SAVE_LOCATIONS] = locs
	return entry


## 世界地图花金币解放后，把状态镜像进围城战绩：避免围城界面把已解放领地当作可围攻。
## 只补 captured/state/last_result，不覆盖真实围城记录的其它字段。
static func mirror_siege_capture(save: Dictionary, id: String, source: String = "map") -> Dictionary:
	var pts := _dict_of(save, SAVE_SIEGE_POINTS)
	var st := _entry_of(save, SAVE_SIEGE_POINTS, id)
	st["captured"] = true
	st["state"] = "SIEGED"   # SiegeSystem.STATE_SIEGED / TklEvent.EventState.SIEGED
	if String(st.get("last_result", "")).is_empty():
		st["last_result"] = "captured_by_%s" % source
	pts[id] = st
	save[SAVE_SIEGE_POINTS] = pts
	return st


static func _dict_of(save: Dictionary, key: String) -> Dictionary:
	var v = save.get(key, {})
	return v if v is Dictionary else {}


static func _entry_of(save: Dictionary, key: String, id: String) -> Dictionary:
	var e = _dict_of(save, key).get(id, {})
	return e if e is Dictionary else {}


static func _ids_of(save: Dictionary, key: String) -> Array:
	return _dict_of(save, key).keys()


# ── 评级计算 ─────────────────────────────────────────────
## GetPercentage：原版 (int)(value / full * 100)，full <= 0 时返回 0。
static func pct(value: int, full: int) -> int:
	if full <= 0:
		return 0
	return int(float(value) / float(full) * 100.0)


## 评级查表（阈值来自 ratings[]，降序匹配）。
static func rating_of(score: int, data: Dictionary) -> Dictionary:
	var best := {}
	for r in data.get("ratings", []):
		if r.get("min_score") == null or bool(r.get("unused", false)):
			continue
		if score >= int(r["min_score"]):
			if best.is_empty() or int(r["min_score"]) > int(best["min_score"]):
				best = r
	if best.is_empty():
		return {}
	return best


## DifficultySetting（PlayerInfoManager.get_Difficulty）：Normal=0 / Hard=1 / Insane=2。
static func difficulty_index(snapshot: Dictionary, data: Dictionary) -> int:
	var raw = snapshot.get("difficulty_index", null)
	if raw == null:
		raw = snapshot.get("difficulty", null)
	if raw == null:
		return int((data.get("difficulty", {}) as Dictionary).get("default_index", 0))
	if raw is String:
		var modes: Dictionary = (data.get("difficulty", {}) as Dictionary).get("mode_index", {})
		return int(modes.get(String(raw), 0))
	return int(raw)


## 难度下标 → 模式名（Normal/Hard/Insane；越界回退 Normal）。
static func difficulty_mode(index: int, data: Dictionary) -> String:
	var modes: Array = (data.get("difficulty", {}) as Dictionary).get("modes", [])
	if index >= 0 and index < modes.size():
		return String(modes[index])
	return "Normal"


## 从存档读难度下标（A2 尚未写难度选择时回退 Normal）。
## 存档字段：save["difficulty"]（int 0/1/2 或 "Normal"/"Hard"/"Insane"），兼容 save["difficulty_index"]。
static func difficulty_index_from_save(save: Dictionary, data: Dictionary) -> int:
	var snap := {}
	var raw = save.get("difficulty", null)
	if raw == null:
		raw = save.get("difficulty_index", null)
	if raw != null:
		snap["difficulty_index"] = raw
	return clampi(difficulty_index(snap, data), 0, 2)


## 某项的满分基数（公开包装：场景/测试用它保证分母与 data 一致，例如升级 41、声望 12）。
static func full_of(key: String, diff_index: int, data: Dictionary) -> int:
	return _full_for(key, diff_index, data)


static func _full_for(key: String, diff_index: int, data: Dictionary) -> int:
	for t in (data.get("score", {}) as Dictionary).get("terms", []):
		if String(t.get("key", "")) != key:
			continue
		var full = t.get("full")
		if full is Dictionary:
			return int(full.get(str(diff_index), full.get("default", 0)))
		return int(full) if full != null else 0
	return 0


## 联赛时长项（0x56C8C8-0x56C93C）：原版把「超基准月数」换算成百分比再乘 1500。
## months = max(0, (finishYear-startYear)*12 + finishMonth - 36)
## term   = (int)(((months * -2) + 100) / 100 * 1500)   ⇒ 36 月内满分 1500，之后每月 -30
static func duration_term(start_year: int, start_month: int, finish_year: int, finish_month: int,
		data: Dictionary) -> Dictionary:
	var dur: Dictionary = (data.get("score", {}) as Dictionary).get("duration_penalty", {})
	var baseline := int(dur.get("baseline_months", 36))
	var per_month := float(dur.get("per_month", -2.0))
	var scale := float(dur.get("scale", 1500.0))
	var total_months := (finish_year - start_year) * 12 + finish_month
	var over: int = maxi(0, total_months - baseline)
	var score := int(((float(over) * per_month + 100.0) / 100.0) * scale)
	return {
		"total_months": total_months,
		"months_over_baseline": over,
		"score": score,
		"base": int(scale),
		"per_month": per_month,
		"penalty": score - int(scale),
	}


# ── 存档 → 评分输入（A5：把 7 项需要的输入全部组装出来）────────────
## 声望点：原版 value = QuestRoyal.GetQuestRepForEndGameResult()，full = 12。
## 存档（quests.reputation{faction:{tier,points}}）里 tier 0=Neutral…3=Honoured，
## 4 派系 × 3 档 = 12，与 full=12 吻合 → 取各派系 tier 之和（截到 [0,3]）。
## 显式给了 save["quest_rep_points"] 时以它为准（与原版计数对齐的接入点）。
static func quest_rep_points(save: Dictionary) -> int:
	if save.has("quest_rep_points"):
		return maxi(0, int(save["quest_rep_points"]))
	var rep = _dict_of(save, "quests").get("reputation", {})
	if not (rep is Dictionary):
		return 0
	var total := 0
	for faction in (rep as Dictionary).keys():
		var e = (rep as Dictionary)[faction]
		if e is Dictionary:
			total += preload("res://scripts/systems/quest_system.gd").effective_tier(e)
	return maxi(0, total)


## 已升职业数：classadv 存档里 5 条线 × 5 级，已选（!= PICK_NONE）计数，上限 25。
## 显式给了 save["upgraded_classes"] 时以它为准。
static func upgraded_class_count(save: Dictionary) -> int:
	if save.has("upgraded_classes"):
		return clampi(int(save["upgraded_classes"]), 0, MAX_CLASS_UPGRADES)
	var lines = save.get(SAVE_CLASSADV, null)
	if not (lines is Dictionary):
		return 0
	var total := 0
	for key: String in CLASS_UPGRADE_LINES:
		var raw = (lines as Dictionary).get(key, null)
		var picks: Array = []
		if raw is Array:
			picks = raw
		elif raw is String:
			for seg: String in String(raw).split("/", false):
				picks.append(int(seg))
		for v in picks:
			if int(v) != CLASS_UPGRADE_PICK_NONE:
				total += 1
	return clampi(total, 0, MAX_CLASS_UPGRADES)


## 名人堂输入：{achieved, total}。已达成读存档 achievements_state（AchievementSystem 布局），
static func achievement_counts(save: Dictionary, total: int = 0, codes: Array = []) -> Dictionary:
	var achieved := 0
	var st = save.get(SAVE_ACHIEVEMENTS, null)
	if not codes.is_empty():
		total = codes.size()
	if st is Dictionary:
		for code in st.keys() if codes.is_empty() else codes:
			var entry = st.get(code)
			if entry is Dictionary and bool(entry.get("is_achieved", false)):
				achieved += 1
	else:
		var legacy = save.get(SAVE_ACHIEVEMENTS_LEGACY, null)
		if legacy is Dictionary:
			for code in legacy.keys() if codes.is_empty() else codes:
				if bool(legacy.get(code, false)):
					achieved += 1
	return {"achieved": achieved, "total": maxi(0, total)}


## 独特角色数：roster 里 unique=true 或稀有度 Unique(3) 的去重单位数。
## 显式给了 save["unique_characters"] 时以它为准；都没有 → 0（不再用 total_units 占位）。
static func unique_character_count(save: Dictionary) -> int:
	if save.get("unique_characters") != null:
		return maxi(0, int(save["unique_characters"]))
	var roster = save.get("recruitment_roster", null)
	if not (roster is Array):
		return 0
	var seen := {}
	for u in roster:
		if not (u is Dictionary):
			continue
		var unique = u.get("unique")
		var rarity = u.get("rarity")
		if unique is float:
			unique = int(unique)
		if rarity is float:
			rarity = int(rarity)
		var special: bool = unique is Dictionary and not unique.is_empty()
		if not special and unique not in [true, 1, "1", "true"] and rarity not in [UNIQUE_RARITY, "3", "Unique"]:
			continue
		var identity = unique.get("unit_id") if special else null
		if identity == null or str(identity).is_empty():
			identity = u.get("unit_id")
		if identity != null and not str(identity).is_empty():
			seen[str(identity)] = true
	return seen.size()


## 从存档字典组装终局评分快照（场景与测试共用，不依赖 SaveSystem 单例）。
## save: SaveSystem.data 同构字典；data: end_game.json
## ctx 可选键：total_locations（默认 0）/ known_location_ids / total_achievements /
##             start_year / start_month（联赛起始年月，默认 1/1）
## 返回的键与 compute() 对齐，并带 *_raw 文本供界面显示。
static func build_snapshot(save: Dictionary, data: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	var snap := {}
	var diff_index := difficulty_index_from_save(save, data)
	snap["difficulty_index"] = diff_index
	snap["difficulty_mode"] = difficulty_mode(diff_index, data)

	# 日期：day 是总天数（SaveSystem.day），按 28 天/月、12 月/年 换算
	var total_day := maxi(1, int(save.get("day", 1)))
	var cal := DLS.new_calendar(1, 1, 1, 1)
	var advanced := DLS.advance(cal, total_day - 1)
	var now_cal: Dictionary = advanced.get("calendar", cal)
	snap["start_year"] = int(ctx.get("start_year", 1))
	snap["start_month"] = int(ctx.get("start_month", 1))
	snap["finish_year"] = int(now_cal.get("year", 1))
	snap["finish_month"] = int(now_cal.get("month", 1))
	snap["total_day"] = total_day

	# 领地：locations.liberated 为准，并集旧围城战绩（围城攻占计入）
	var known: Array = ctx.get("known_location_ids", [])
	var terr := territory_summary(save, int(ctx.get("total_locations", 0)), known)
	snap["territories_pct"] = int(terr["pct"])
	snap["territories_raw"] = String(terr["raw"])
	snap["territories_liberated"] = int(terr["liberated"])
	snap["territories_full"] = int(terr["total"])
	snap["territories_ids"] = terr["ids"]

	# 升级 = 已升设施（16）+ 已升职业（25），满分 41（GetUpgradesCount @0x56BE94）
	var up_full := full_of("upgrades", diff_index, data)
	var up_value := UFS.upgraded_count(UFS.state_from_save(save)) + upgraded_class_count(save)
	up_value = clampi(up_value, 0, up_full if up_full > 0 else up_value)
	snap["upgrades_value"] = up_value
	snap["upgrades_pct"] = pct(up_value, up_full)
	snap["upgrades_raw"] = "%d/%d" % [up_value, up_full]

	# 任务声望 = 声望点 / 12（不是完成数 / 87）
	var rep_full := full_of("quest_rep", diff_index, data)
	var rep_value := clampi(quest_rep_points(save), 0, rep_full if rep_full > 0 else 0)
	snap["quest_rep_points"] = rep_value
	snap["quest_rep_pct"] = pct(rep_value, rep_full)
	snap["quest_rep_raw"] = "%d/%d" % [rep_value, rep_full]

	# 独特角色：value 去重计入，ava（满分）随难度 10 / 12 / 13
	var uni := unique_character_count(save)
	var ava := full_of("unique_characters", diff_index, data)
	snap["uni_char"] = uni
	snap["ava_uni_char"] = ava
	snap["unique_raw"] = "%d/%d" % [uni, ava]

	# 名人堂：已达成成就 / 成就总数
	var ach := achievement_counts(save, int(ctx.get("total_achievements", 0)), ctx.get("achievement_codes", []))
	snap["achieved_achievements"] = int(ach["achieved"])
	snap["total_achievements"] = int(ach["total"])

	# 资源 + 难度
	snap["gold"] = int(save.get("gold", 0))
	snap["kurestal"] = int(save.get("kurestal", 0))

	# 联赛完成态
	snap.merge(trigger_snapshot(save))
	return snap


## 完整结算。snapshot 键（缺哪个项就用哪项的原始计数，两者都给时以 *_pct 为准）：
##   start_year/start_month/finish_year/finish_month（联赛起止日期，CalendarManager 的年/月）
##   territories_pct | completed_dungeons + idle_buildings
##   upgrades_pct    | upgraded_facilities + upgraded_classes
##   quest_rep_pct   | quest_rep_points
##   uni_char + ava_uni_char（独特角色 / 可用独特角色；ava 缺省按难度取 10/12/13）
##   achieved_achievements + total_achievements（名人堂项 = 成就完成率）
##   gold + kurestal（资源项）
##   difficulty_index / difficulty（0/1/2 或 "Normal"/"Hard"/"Insane"）
static func compute(snapshot: Dictionary, data: Dictionary) -> Dictionary:
	var sc: Dictionary = data.get("score", {})
	var diff_index := difficulty_index(snapshot, data)
	var total := 0
	var terms: Array = []
	var unknown_terms: Array = []
	var missing_inputs: Array = []

	for t in sc.get("terms", []):
		var key := String(t.get("key", ""))
		var item := {
			"key": key,
			"label_zh": String(t.get("label_zh", key)),
			"label_en": String(t.get("label_en", key)),
			"weight_known": bool(t.get("weight_known", true)),
			"formula": t.get("formula"),
			"base_weight": t.get("base_weight"),
			"score": 0,
			"value": null,
			"pct": null,
			"full": null,
		}
		match key:
			"territories", "upgrades", "quest_rep":
				var full := _full_for(key, diff_index, data)
				# 领地的重制映射是「已解放领地数 / 领地总数」（原版 value 是通关地下城+空闲建筑），
				# 快照给了 territories_full 时用它显示，避免出现 57% 配 19 的分母错位。
				if key == "territories" and snapshot.has("territories_full"):
					full = int(snapshot["territories_full"])
				item["full"] = full
				var pct_map := {
					"territories": "territories_pct",
					"upgrades": "upgrades_pct",
					"quest_rep": "quest_rep_pct",
				}
				var pct_key: String = String(pct_map[key])
				if snapshot.has(pct_key):
					item["pct"] = int(snapshot[pct_key])
					# 界面明细用：pct 是计分值，原始计数单独给（不参与计分）
					var value_key := String(_pct_value_key(key))
					if not value_key.is_empty() and snapshot.has(value_key):
						item["value"] = int(snapshot[value_key])
				else:
					var value: int = _raw_for(key, snapshot)
					if value < 0:
						missing_inputs.append(key)
						value = 0
					item["value"] = value
					item["pct"] = pct(mini(value, full), full)
				item["score"] = int(round(float(item["pct"]) / 100.0 * 2000.0))
			"unique_characters":
				var uni := int(snapshot.get("uni_char", 0))
				var ava := int(snapshot.get("ava_uni_char", _full_for("unique_characters", diff_index, data)))
				item["value"] = uni
				item["full"] = ava
				item["pct"] = pct(mini(uni, ava), ava)
				item["score"] = 0 if ava <= 0 else int(float(mini(uni, ava)) / float(ava) * 1000.0)
			"hall_of_fame":
				# 原版项：成就完成率 ×1000（0x56C820-0x56C90C，AchievementManager.GetAchievedAchievementsCount
				# / GetAchievements().Count）。UI 上的「名人堂」数字另取 GetAchievementPoint()，两者不是同一个量。
				var ach := int(snapshot.get("achieved_achievements", 0))
				var ach_full := int(snapshot.get("total_achievements", 0))
				item["value"] = ach
				item["full"] = ach_full
				item["pct"] = pct(ach, ach_full)
				item["score"] = 0 if ach_full <= 0 else int(float(ach) / float(ach_full) * 1000.0)
				if ach_full <= 0:
					missing_inputs.append("hall_of_fame")
			"resources":
				# GetResources @0x56C230：min(500, (int)((Gold + 680*iKurestal) * 0.002))
				var gold := int(snapshot.get("gold", 0))
				var kure := int(snapshot.get("kurestal", 0))
				# value 留 null：这一项不是「计数/满分」结构，界面按 score 显示
				item["score"] = mini(RESOURCE_CAP,
					int(float(gold + RESOURCE_KURE_STAL_GOLD * kure) * RESOURCE_RATE))
				item["formula"] = "min(500, int((gold + 680*kurestal) * 0.002))"
			"difficulty":
				# GetDifficulty @0x56C320：Normal 0 / Hard 1000 / Insane 2000
				var value_map: Dictionary = (data.get("difficulty", {}) as Dictionary).get("value_map", {})
				var v := int(value_map.get(str(diff_index), 0))
				item["score"] = v
			_:
				item["weight_known"] = false
				item["score"] = null
				unknown_terms.append(key)
		if item["score"] == null:
			terms.append(item)
			continue
		total += int(item["score"])
		terms.append(item)

	# 联赛时长项
	var dur := duration_term(
		int(snapshot.get("start_year", 0)), int(snapshot.get("start_month", 0)),
		int(snapshot.get("finish_year", 0)), int(snapshot.get("finish_month", 0)), data)
	if not (snapshot.has("finish_year") and snapshot.has("start_year")):
		missing_inputs.append("duration")
	total += int(dur["score"])

	# 封顶（>=10000 → 9999，且直接 SSS）
	var cap := int(sc.get("rating_cap", 9999))
	var capped := false
	if total >= int(sc.get("cap_threshold", 10000)):
		total = cap
		capped = true

	var rating := rating_of(total, data)
	return {
		"ok": true,
		"score": total,
		"capped": capped,
		"difficulty_index": diff_index,
		"difficulty_mode": difficulty_mode(diff_index, data),
		"rating": {
			"rank": String(rating.get("rank", "")),
			"enum": int(rating.get("enum", -1)),
			"duration_label": rating.get("duration_label"),
			"rank_sprite": String(rating.get("rank_sprite", "")),
			"helmet_sprite": String(rating.get("helmet_sprite", "")),
		},
		"terms": terms,
		"unknown_terms": unknown_terms,
		"unknown_terms_note": "7 项权重均已解出（CalculateRating 全解）；unknown_terms 为空表示没有未知权重项",
		"missing_inputs": missing_inputs,
		"missing_inputs_note": "本次快照缺的输入（按 0 计，不代表权重未知）",
		"duration": {
			"months_over_baseline": int(dur["months_over_baseline"]),
			"total_months": int(dur["total_months"]),
			"score": int(dur["score"]),
			"base": int(dur["base"]),
			"per_month": float(dur["per_month"]),
			"penalty": int(dur["penalty"]),
			"start": "%d-%02d" % [int(snapshot.get("start_year", 0)), int(snapshot.get("start_month", 0))],
			"finish": "%d-%02d" % [int(snapshot.get("finish_year", 0)), int(snapshot.get("finish_month", 0))],
		},
		"complete": unknown_terms.is_empty(),
		"inputs_complete": missing_inputs.is_empty(),
	}


## 百分比项的原始计数键（仅用于界面明细；计分仍走 *_pct）。
static func _pct_value_key(key: String) -> String:
	match key:
		"territories":
			return "territories_liberated"
		"upgrades":
			return "upgrades_value"
		"quest_rep":
			return "quest_rep_points"
	return ""


## 三项百分比项在没给 *_pct 时的原始计数（-1 = 没有输入）。
static func _raw_for(key: String, snapshot: Dictionary) -> int:
	match key:
		"territories":
			if snapshot.has("completed_dungeons") or snapshot.has("idle_buildings"):
				return int(snapshot.get("completed_dungeons", 0)) + int(snapshot.get("idle_buildings", 0))
		"upgrades":
			if snapshot.has("upgraded_facilities") or snapshot.has("upgraded_classes"):
				return int(snapshot.get("upgraded_facilities", 0)) + int(snapshot.get("upgraded_classes", 0))
		"quest_rep":
			if snapshot.has("quest_rep_points"):
				return int(snapshot["quest_rep_points"])
	return -1


## 结算摘要（场景用）。
static func summary(result: Dictionary, data: Dictionary) -> String:
	if not bool(result.get("ok", false)):
		return "结算不可用: %s" % String(result.get("reason", ""))
	var rank := String(result.get("rating", {}).get("rank", "?"))
	var parts: Array[String] = ["最终评级 %s（%d 分）" % [rank, int(result.get("score", 0))]]
	for t in result.get("terms", []):
		if t.get("score") == null:
			parts.append("%s: 权重未导出" % String(t.get("label_zh", "")))
		else:
			parts.append("%s: %d" % [String(t.get("label_zh", "")), int(t["score"])])
	var d: Dictionary = result.get("duration", {})
	parts.append("联赛时长 %d 月（超出基准 %d 月，时长项 %d）" % [
		int(d.get("total_months", 0)), int(d.get("months_over_baseline", 0)), int(d.get("score", 0))])
	return "\n".join(parts)


static func difficulty_label(mode: String, data: Dictionary) -> String:
	var diff: Dictionary = data.get("difficulty", {})
	var zh: Dictionary = diff.get("label_zh", {})
	if zh.has(mode):
		return String(zh[mode])
	var labels: Dictionary = diff.get("label_keys", {})
	return String(labels.get(mode, "Final Rating: %s Mode" % mode))
