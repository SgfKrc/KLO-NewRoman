class_name AchievementSystem
extends RefCounted
## 成就系统 —— 纯逻辑层，不依赖场景与数据源，可单测。
##
## 数据来源：
##   - data/achievements.json（54 条，解包自 PlayerPrefs AchManagerSave{slot}{code}，10 字段）
##   - dump.cs AchievementModel：achievementDisplayName / achievementName / achievementDescription /
##     achievementCount / achievementGoalCount / isAchieved / achievementPoint / type / achievedTime / androidAchId
##   - dump.cs AchievementType：One_time(0) / Session(1) / Accumulative(2)
##   - dump.cs AchievementManager：AddAchievementCount(name, count)、StartSession/EndSession、
##     GetAchievementPoint/GetAchievementMaxPoint
##   - save_schema.json：AchManagerSave{slot}{code} = 10 行文本（count/goal/isAchieved/point/type/time/token）
##
## 三种类型语义（对齐枚举名）：
##   One_time     —— 达到 goal 一次即永久解锁（默认 goal=1）
##   Session      —— 只在本会话内累计，StartSession 时清零重来
##   Accumulative —— 跨会话永久累计，达到 goal 解锁
##
## 缺口：AddAchievementCount 的具体调用点（哪些行为给哪些成就加分）材料未导出 → 本系统只提供
##      计数与解锁逻辑，不内置任何触发规则。

const TYPE_ONE_TIME := "One_time"
const TYPE_SESSION := "Session"
const TYPE_ACCUMULATIVE := "Accumulative"

const ACHIEVED_DATE_UNSET := "1/1/0001 12:00:00 AM"

## 运行时进度存档键（与 achievements.gd 场景同一个键，单一事实源）
const SAVE_KEY := "achievements_state"


const NAMES_ZH := {
	"B1": "十战十胜", "B2": "势如破竹", "B3": "所向披靡", "B4": "三十连胜",
	"C1": "三字真言", "C2": "非凡的征服者", "C3": "主权国家", "C4": "内政有条", "C5": "固若金汤",
	"D1": "平衡之战", "D3": "风暴将至", "D6": "屠龙者", "D7": "真相与勇气",
	"L1": "交易成交", "L2": "城市召唤", "L3": "城市喧嚣", "L4": "主要成就",
	"L5": "主体支配", "L6": "王座的荣耀", "L7": "还不够远",
	"Q1": "学徒冒险者", "Q2": "疯狂掠夺者", "Q3": "搜索练习", "Q4": "百战冒险家",
	"Q5": "打磨天平", "Q6": "锋利的刀刃", "Q7": "潜入夜色", "Q8": "扰乱咒法", "Q9": "关注任务的眼",
	"R1": "五人成群", "R2": "越多越好", "R3": "这是个派对", "R4": "一生的长枪",
	"R5": "冲击者", "R6": "胜利的耳语", "R7": "神圣助手", "R8": "远程战士", "R9": "贪污者",
	"R12": "奥林匹克之掷", "R13": "魔法之威", "R15": "万人迷", "R16": "群英荟萃", "R17": "迅捷如风",
	"U1": "监督", "U2": "抢夺的珍宝", "U3": "先发制人", "U4": "任务达人", "U5": "受尽崇拜",
	"U6": "骑士的力量", "U7": "训练部队", "U8": "梅林之拥", "U9": "阿波罗弓箭手",
	"U10": "超级隐蔽", "U11": "一场精心筹备的战斗",
}


static func display_name(entry: Dictionary) -> String:
	for key in ["name_zh", "title_zh"]:
		var translated = entry.get(key)
		if translated is String and not translated.strip_edges().is_empty():
			return translated.strip_edges()
	return NAMES_ZH.get(entry.get("code", ""), entry.get("name", ""))


static func display_names(data: Dictionary, codes: Array) -> Array[String]:
	var entries: Dictionary = data.get("achievements", {})
	var names: Array[String] = []
	for code: String in codes:
		names.append(display_name(entries.get(code, {"code": code, "name": code})))
	return names


## 从 SaveSystem.data 风格的字典读回运行时进度（缺省用 new_state）
static func load_state(data: Dictionary, save: Dictionary) -> Dictionary:
	var st := new_state(data)
	var saved = save.get(SAVE_KEY, null)
	if not (saved is Dictionary):
		return st
	for code: String in st.keys():
		if not saved.get(code) is Dictionary:
			continue
		var s: Dictionary = saved[code]
		st[code]["count"] = float(s.get("count", 0.0))
		st[code]["is_achieved"] = bool(s.get("is_achieved", false))
		st[code]["achieved_time"] = String(s.get("achieved_time", ACHIEVED_DATE_UNSET))
	return st


## 写回 SaveSystem.data 风格的字典（键名与 achievements.gd 的 _save 一致）
static func save_state(state: Dictionary, save: Dictionary) -> void:
	var saved = save.get(SAVE_KEY)
	var out: Dictionary = saved.duplicate(true) if saved is Dictionary else {}
	for code: String in state.keys():
		var progress_data: Dictionary = out[code] if out.get(code) is Dictionary else {}
		progress_data.merge({
			"count": float(state[code].get("count", 0.0)),
			"is_achieved": bool(state[code].get("is_achieved", false)),
			"achieved_time": String(state[code].get("achieved_time", ACHIEVED_DATE_UNSET)),
		}, true)
		out[code] = progress_data
	save[SAVE_KEY] = out


## 初始化运行时状态：code -> {count, goal, is_achieved, achieved_time, type, points}
static func new_state(data: Dictionary) -> Dictionary:
	var out := {}
	for code: String in (data.get("achievements", {}) as Dictionary).keys():
		var a: Dictionary = data["achievements"][code]
		out[code] = {
			"count": 0.0,
			"goal": float(_num(a.get("goal_count"))),
			"is_achieved": false,
			"achieved_time": ACHIEVED_DATE_UNSET,
			"type": String(a.get("type", TYPE_ONE_TIME)),
			"points": int(_num(a.get("points"))),
		}
	return out


## 会话开始：Session 类成就清零（AchievementManager.StartSession → ResetSessionAchievements）
static func start_session(state: Dictionary) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	for code: String in s.keys():
		if String(s[code].get("type", "")) == TYPE_SESSION:
			s[code]["count"] = 0.0
			# Session 成就是否在会话结束时保留 is_achieved？材料未给出 → 保留已解锁标记（明示假设）
	return s


## 加分：返回 {ok, state, unlocked, code, count, goal, is_achieved}
static func add_count(state: Dictionary, code: String, amount: float = 1.0) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	if not s.has(code):
		return {"ok": false, "state": s, "reason": "unknown_achievement", "code": code}
	var a: Dictionary = s[code]
	var was: bool = bool(a.get("is_achieved", false))
	var atype: String = String(a.get("type", TYPE_ONE_TIME))
	match atype:
		TYPE_ONE_TIME:
			# 一次性：达到 goal 后不再累计
			if not was:
				a["count"] = float(a.get("count", 0.0)) + maxf(0.0, amount)
		_:
			a["count"] = float(a.get("count", 0.0)) + maxf(0.0, amount)
	var goal: float = float(a.get("goal", 1.0))
	if not was and a["count"] >= goal:
		a["is_achieved"] = true
		a["achieved_time"] = Time.get_datetime_string_from_system()
		s[code] = a
		return {"ok": true, "state": s, "unlocked": true, "code": code,
			"count": a["count"], "goal": goal, "is_achieved": true,
			"points": int(a.get("points", 0))}
	s[code] = a
	return {"ok": true, "state": s, "unlocked": false, "code": code,
		"count": a["count"], "goal": goal, "is_achieved": bool(a.get("is_achieved", false)),
		"points": 0}


# ────────────────────────────── DLC-1 成就 M 组（§5.3） ──────────────────────────────
##
## docs/dlc-magna-germania.md §5.3：原版 54 条 / 640 点一字不改，DLC-1 追加 M1–M10（10 条 / 160 点），
## DLC 开启时共 64 条 / 800 点。数据：data/dlc_magna_germania.json 的 achievements_override 段，
## 经 ContentDB.get_dlc() 取生效视图（SaveSystem.data.dlc_enabled == "magna_germania" 时才非空）。
##
## 合并语义（与 QuestSystem.apply_dlc_quests / LeagueSystem.apply_dlc_overrides 同构）：
##   · **只追加**：M1–M10 写进 achievements；同 code 已存在（原版 54 条）一律跳过，绝不覆写；
##   · groups 追加 M 组定义；event_hooks._events 追加 M 组新事件名（已有事件名不覆盖）；
##   · _meta 只追加 base_count / base_total_points / dlc_* 并更新 count / total_points（上限实算，
##     不抄 JSON 声明值），原版 _meta 的其余字段原样保留；
##   · DLC 关闭（dlc 为空 / 无 achievements_override）时**原样返回入参本身**（引用相等、零改动）。
##
## 点数 / 等级阈值：合并后 max_points(data) = 800，六档 rank 阈值由 rank_thresholds(800) 按原版
## 1080 点制等比换算为 [38,149,371,667]（严格大于语义保留），800 点满点判 A5；奖章 50 级与月收入
## 同样按 800 点均分 —— medal_summary / monthly_income / rank_for_points 全部吃 max_points(data)，
## 本段不新增任何阈值常量（原版 640 点制的 30/119/297/534 在 DLC 关闭时逐值不变）。
##
## on_event：M 组事件的 trigger 走与原本相同的一套 kind 语义（count / threshold / match），
## 所以把合并后的 data 交给 on_event 即可识别 bavaria_tilly_defeated / brandenburg_schwarzenberg_defeated /
## hansa_master / teutonic_honoured / hospitaller_honoured / grosskurfurst / gutenberg_dungeon /
## endgame_a_rank 等 M 组事件（ctx 形状见 DLC 数据的 achievements_override.events）；
## DLC 关闭时这些事件名不在 data 里 → 一次都不匹配，原版行为完全不变。

## DLC 成就组前缀（§5.3 M1–M10）
const DLC_GROUP := "M"


## 是否有可合并的成就覆写段（dlc 为空或结构缺失时 false）
static func has_dlc_achievements(dlc: Dictionary) -> bool:
	var ov = dlc.get("achievements_override", {})
	if not (ov is Dictionary):
		return false
	var ach = (ov as Dictionary).get("achievements", {})
	return ach is Dictionary and not (ach as Dictionary).is_empty()


## DLC 成就组的元信息（{prefix, category, label_zh}；缺省空字典）
static func dlc_group_def(dlc: Dictionary) -> Dictionary:
	var ov = dlc.get("achievements_override", {})
	if not (ov is Dictionary):
		return {}
	var g = (ov as Dictionary).get("group", {})
	return (g as Dictionary).duplicate(true) if g is Dictionary else {}


## 深拷贝 + 追加 M 组；返回的 data 带 _dlc_achievements_added / _dlc_achievements_skipped 标记。
## 只有不存在于原版 achievements 的 code 会被追加（原版 54 条一个字段都不改）。
static func apply_dlc_achievements(data: Dictionary, dlc: Dictionary) -> Dictionary:
	if data.is_empty() or not has_dlc_achievements(dlc):
		return data
	var ov: Dictionary = dlc["achievements_override"]
	var src: Dictionary = ov.get("achievements", {})
	var out: Dictionary = data.duplicate(true)
	var ach = out.get("achievements", {})
	if not (ach is Dictionary):
		ach = {}
	var added := 0
	var skipped: Array = []
	for code: String in src.keys():
		if code.begins_with("_"):
			continue  # _note_zh 之类的说明字段
		var raw = src[code]
		if not (raw is Dictionary):
			continue
		if (ach as Dictionary).has(code):
			skipped.append(code)  # 原版条目：跳过，不覆写
			continue
		(ach as Dictionary)[code] = dlc_achievement_entry(code, raw)
		added += 1
	out["achievements"] = ach
	# groups：追加 M 组定义（原版 B/C/D/L/Q/R/U 七组保持原样）
	var groups = out.get("groups", {})
	if groups is Dictionary:
		var gdef := dlc_group_def(dlc)
		var gkey := String(gdef.get("prefix", DLC_GROUP))
		if not gdef.is_empty() and not (groups as Dictionary).has(gkey):
			(groups as Dictionary)[gkey] = gdef
		out["groups"] = groups
	# event_hooks：把 M 组新事件名并进 _events（已存在的事件名不覆盖）
	var hooks = out.get("event_hooks", {})
	if hooks is Dictionary:
		var evs = (hooks as Dictionary).get("_events", {})
		if not (evs is Dictionary):
			evs = {}
		var add_ev := 0
		var src_ev = ov.get("events", {})
		if src_ev is Dictionary:
			for en: String in (src_ev as Dictionary).keys():
				if en.begins_with("_") or (evs as Dictionary).has(en):
					continue
				(evs as Dictionary)[en] = (src_ev as Dictionary)[en]
				add_ev += 1
		(hooks as Dictionary)["_events"] = evs
		(hooks as Dictionary)["_dlc_events_added"] = add_ev
		out["event_hooks"] = hooks
	# _meta：只追加 DLC 元信息并更新条数/上限（原版 total_points 先存成 base_total_points）
	var meta = out.get("_meta", {})
	if meta is Dictionary:
		var m: Dictionary = meta
		if not m.has("base_total_points"):
			m["base_total_points"] = int(_num(m.get("total_points")))
		m["base_count"] = int((data.get("achievements", {}) as Dictionary).size())
		m["dlc_count"] = added
		m["count"] = int((ach as Dictionary).size())
		m["total_points"] = max_points(out)
		m["dlc_enabled_id"] = String((dlc.get("_meta", {}) as Dictionary).get("dlc_id", ""))
		out["_meta"] = m
	out["_dlc_achievements_added"] = added
	out["_dlc_achievements_skipped"] = skipped
	return out


## 单条 M 组成就：把 DLC 数据的 title_zh / description_zh 映射成 achievements 的 name / description
## （结构与原版 54 条一致：code/group/name/description/name_zh/points/type/goal_count/trigger）。
static func dlc_achievement_entry(code: String, raw: Dictionary) -> Dictionary:
	var trig: Dictionary = {}
	if raw.get("trigger", null) is Dictionary:
		trig = (raw["trigger"] as Dictionary).duplicate(true)
	var title_zh := String(raw.get("title_zh", "")).strip_edges()
	var title_en := String(raw.get("title_en", "")).strip_edges()
	var desc_zh := String(raw.get("description_zh", "")).strip_edges()
	var name := title_en if not title_en.is_empty() else title_zh
	var goal := _num(raw.get("goal_count", 1), 1.0)
	return {
		"code": code,
		"group": String(raw.get("group", DLC_GROUP)),
		"order": int(_num(raw.get("order"))),
		"name": name,
		"name_zh": title_zh,
		"description": desc_zh,
		"description_zh": desc_zh,
		"points": int(_num(raw.get("points"))),
		"type": String(raw.get("type", TYPE_ONE_TIME)),
		"goal_count": int(_num(goal, 1.0)),
		"android_ach_id": "",
		"dlc": true,
		"trigger": trig,
		"_confidence": String(raw.get("_confidence", "")),
		"_source": String(raw.get("_source", "")),
	}


## M 组条目（按 order 升序；界面「魔幻神罗 M」页与总结页 M 组徽章用）。
## 返回 list_achievements 的条目 + order，只留 group == DLC_GROUP 的那些。
static func dlc_group_achievements(data: Dictionary, state: Dictionary) -> Array:
	var out: Array = []
	for item: Dictionary in list_achievements(data, state):
		if String(item["group"]) != DLC_GROUP:
			continue
		var a: Dictionary = (data.get("achievements", {}) as Dictionary).get(String(item["code"]), {})
		var it: Dictionary = (item as Dictionary).duplicate()
		it["order"] = int(_num((a as Dictionary).get("order")))
		it["name_zh"] = String((a as Dictionary).get("name_zh", ""))
		out.append(it)
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["order"]) != int(y["order"]):
			return int(x["order"]) < int(y["order"])
		return String(x["code"]) < String(y["code"]))
	return out


## M 组统计：{count, total, achieved, points, max_points, ratio}
## DLC 关闭时 M 组为空 → count/total/points/max_points 全 0（界面据此隐藏 M 组行）。
static func dlc_group_summary(data: Dictionary, state: Dictionary) -> Dictionary:
	var items := dlc_group_achievements(data, state)
	var pts := 0
	var maxp := 0
	var got := 0
	for it: Dictionary in items:
		var p := int(it["points"])
		maxp += p
		if bool(it["is_achieved"]):
			pts += p
			got += 1
	var ratio := 0.0
	if maxp > 0:
		ratio = clampf(float(pts) / float(maxp), 0.0, 1.0)
	return {
		"count": items.size(),
		"total": items.size(),
		"achieved": got,
		"points": pts,
		"max_points": maxp,
		"ratio": ratio,
	}


# ────────────────────────────── 事件钩子（AddAchievementCount 的调用点） ──────────────────────────────
##
## 原版 `AchievementManager.AddAchievementCount(name, count)` 的**调用点**未导出，
## 但每条成就的 description 就是原版文案，事件类型/阈值/匹配值可以逐字读出（high）。
## 本重制用事件钩子实现：玩法事件 → on_event(state, data, event, ctx) → add_count()。
## 规则在 data/achievements.json 的 achievements[code].trigger（kind = count/threshold/match）。
##
## 已接线（场景侧的事件点；战斗类由 GameState.apply_battle_result 结算后回场补发）：
##   quest_completed / faction_honoured（quest.gd）、unit_recruited / unique_recruited（recruitment.gd）、
##   city_captured（siege.gd）、battlethon_win_streak（battlethon.gd）、dungeon_completed（dungeon.gd）、
##   league_won（league.gd）、facility_maxed（upgrade_facility.gd）、class_maxed（classadv.gd）。

## 事件目录（事件名 → ctx 形状 + 调用点 + 是否已接线）
static func event_catalog(data: Dictionary) -> Dictionary:
	return (data.get("event_hooks", {}) as Dictionary).get("_events", {})


## 该成就的触发规则（没有则返回空字典）
static func trigger_of(data: Dictionary, code: String) -> Dictionary:
	var a: Dictionary = (data.get("achievements", {}) as Dictionary).get(code, {})
	return a.get("trigger", {})


## 触发一个游戏事件：把匹配到的成就按 kind 语义加分/解锁。
## ctx 例：{"streak": 12} / {"dungeon": "dungeon1"} / {"league": "city", "no_loss": true} /
##         {"facility": "admin"} / {"class": "knight"} / {"total": 3, "all": false} /
##         {"faction": "blade"} / {"unit_id": "unique_irvine", "unique": true} / {}
## 返回 {ok, state, event, advanced:[{code, count, goal, unlocked}], unlocked:[code]}
static func on_event(state: Dictionary, data: Dictionary, event_name: String,
		ctx: Dictionary = {}) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	var advanced: Array = []
	var unlocked: Array = []
	var ach: Dictionary = data.get("achievements", {})
	for code: String in ach.keys():
		var t: Dictionary = (ach[code] as Dictionary).get("trigger", {})
		if t.is_empty() or String(t.get("event", "")) != event_name:
			continue
		if bool((s.get(code, {}) as Dictionary).get("is_achieved", false)):
			continue
		var kind := String(t.get("kind", "count"))
		var fire := false
		match kind:
			"count":
				fire = true
			"threshold":
				var metric := String(t.get("metric", ""))
				var th := int(t.get("threshold", 1))
				if th < 0:
					fire = bool(ctx.get("all", false))
				else:
					fire = int(ctx.get(metric, 0)) >= th
			"match":
				var field := String(t.get("field", ""))
				var want = t.get("value", null)
				fire = want != null and str(ctx.get(field, "")) == str(want)
				if fire and t.has("require"):
					for rk: String in (t["require"] as Dictionary).keys():
						if not bool(ctx.get(rk, false)):
							fire = false
							break
			_:
				fire = false
		if not fire:
			continue
		var amount := 1.0
		if kind == "count":
			# Accumulative 成就的 goal 就是上限；一次性成就 goal 恒为 1
			amount = 1.0
		var r := add_count(s, code, amount)
		if not bool(r.get("ok", false)):
			continue
		s = r["state"]
		advanced.append({
			"code": code,
			"count": float(r.get("count", 0.0)),
			"goal": float(r.get("goal", 1.0)),
			"unlocked": bool(r.get("unlocked", false)),
		})
		if bool(r.get("unlocked", false)):
			unlocked.append(code)
	return {"ok": true, "state": s, "event": event_name, "advanced": advanced, "unlocked": unlocked}


## 一次触发多个事件（例如任务结算成功同时触发 quest_completed + faction_honoured）
static func on_events(state: Dictionary, data: Dictionary, events: Array) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	var all_unlocked: Array = []
	var all_advanced: Array = []
	for e in events:
		if not (e is Dictionary):
			continue
		var r := on_event(s, data, String(e.get("event", "")), e.get("ctx", {}))
		s = r["state"]
		all_unlocked.append_array(r["unlocked"])
		all_advanced.append_array(r["advanced"])
	return {"ok": true, "state": s, "advanced": all_advanced, "unlocked": all_unlocked}


## 当前成就点（AchievementManager.GetAchievementPoint）
static func total_points(state: Dictionary) -> int:
	var t := 0
	for code: String in state.keys():
		if bool(state[code].get("is_achieved", false)):
			t += int(state[code].get("points", 0))
	return t


## 上限（GetAchievementMaxPoint）
static func max_points(data: Dictionary) -> int:
	var t := 0
	for code: String in (data.get("achievements", {}) as Dictionary).keys():
		t += int(_num((data["achievements"][code] as Dictionary).get("points")))
	return t


static func achieved_count(state: Dictionary) -> int:
	var n := 0
	for code: String in state.keys():
		if bool(state[code].get("is_achieved", false)):
			n += 1
	return n


## 某个成就的进度百分比（0..1），已解锁恒为 1
static func progress(state: Dictionary, code: String) -> float:
	if not state.has(code):
		return 0.0
	var a: Dictionary = state[code]
	if bool(a.get("is_achieved", false)):
		return 1.0
	var goal: float = float(a.get("goal", 1.0))
	if goal <= 0.0:
		return 0.0
	return clampf(float(a.get("count", 0.0)) / goal, 0.0, 1.0)


## 列表（默认按 group 前缀 + 编号排序，与存档 code 顺序一致）
static func list_achievements(data: Dictionary, state: Dictionary, only_achieved: bool = false) -> Array:
	var out: Array = []
	for code: String in (data.get("achievements", {}) as Dictionary).keys():
		var a: Dictionary = data["achievements"][code]
		var st: Dictionary = state.get(code, {})
		if only_achieved and not bool(st.get("is_achieved", false)):
			continue
		out.append({
			"code": code,
			"group": String(a.get("group", "")),
			"name": String(a.get("name", "")),
			"description": String(a.get("description", "")),
			"points": int(_num(a.get("points"))),
			"type": String(a.get("type", TYPE_ONE_TIME)),
			"count": float(st.get("count", 0.0)),
			"goal": float(st.get("goal", 1.0)),
			"is_achieved": bool(st.get("is_achieved", false)),
			"progress": progress(state, code),
			"achieved_time": String(st.get("achieved_time", ACHIEVED_DATE_UNSET)),
		})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if String(x["group"]) != String(y["group"]):
			return String(x["group"]) < String(y["group"])
		return String(x["code"]) < String(y["code"]))
	return out


## 存档：对齐 AchManagerSave 的 10 行文本
static func to_save_line(a: Dictionary, runtime: Dictionary) -> String:
	return "\n".join([
		String(a.get("name", "")),
		String(a.get("code", "")),
		String(a.get("description", "")),
		str(int(float(runtime.get("count", 0.0)))),
		str(int(float(runtime.get("goal", 1.0)))),
		"True" if bool(runtime.get("is_achieved", false)) else "False",
		str(int(runtime.get("points", 0))),
		String(runtime.get("type", TYPE_ONE_TIME)),
		String(runtime.get("achieved_time", ACHIEVED_DATE_UNSET)),
		String(a.get("android_ach_id", "")),
	])


# ────────────────────────────── 原版六档徽章阈值（RankingReqAry，已从 SWF 解出） ──────────────────────────────
##
## 原版成就管理器 `§_-HH§.§_-Tk§` 的 `RankingReqAry` 是**运行时填表**（AVM2 P-code 直读，
## `tmp/pcode/out/scripts/§_-HH§/§_-Tk§.pcode`）：
##   §_-4a§ 末尾（先遍历 AchListAry 把全部成就 AchPoint 累加进私有 §_-1n§）依次写：
##     RankingReqAry[0] = 50
##     RankingReqAry[1] = 200
##     RankingReqAry[2] = 500
##     RankingReqAry[3] = 900
##     RankingReqAry[4] = §_-1n§ = 全部成就点之和（本 SWF 67 条 = 1080）
##   §_-OK§ 判定（P-code 的 ifnge / ifngt 已逐分支模拟确认边界语义）：
##     pts >= ary[4] → rank 5；pts > ary[3] → 4；pts > ary[2] → 3；
##     pts > ary[1] → 2；pts > ary[0] → 1；否则 rank 0。
##   （注意 rank 5 是 `>=`，其余是严格 `>`——原版 50 点仍算 A0，51 点才 A1。）
##   六档称号 `RankingTitlesArray` 与 `§_-KH§:501` 的 `"A"+CurrRankLevel` 切图证明
##   徽章 A0..A5 就是这套 rank（0..5），与重制「奖章等级 Lv.N/50」不是一套表。
##
## 重制数据是 APK 版 54 条 / 640 点（与 SWF 版 67 条 / 1080 点不同源），直接把 900 的绝对
## 阈值套上去会让 A4/A5 永远达不到，所以按**占比等比换算**（严格大于语义一并保留）；
## 总量补到 1080 时换算结果自动回到原版原值。
const RANK_TITLES := ["乡镇英雄", "城市之主", "国都圣骑士", "城堡冠军", "圣骑士宫殿", "联赛传奇"]
const RANK_REQ_ORIGINAL := [50, 200, 500, 900]
const RANK_REQ_ORIGINAL_MAX_POINTS := 1080
const RANK_MAX := 5


# ────────────────────────────── 奖章等级 / 月收入（奖励向界面推导） ──────────────────────────────
##
## 原版实拍 tmp/shots/orig/ingame_achievement.png 的奖励向布局：
##   大徽章 + 收入行「（ 收入： [金]0 + [晶]0 / 每月 ）」+ 进度条 + "10 / 50" + 最近成就 5 格。
## 但 AchievementModel（10 字段）**没有等级/收入字段**，原版等级表与收入表未导出。
## 所以本节是**由已得成就点线性推导**的重制约定（不是还原值），全部集中在下面三个常量里：
##   等级：640 点均分 50 级（12.8 点/级）→ 0 点 = Lv.1、640 点 = Lv.50，进度条 = 已得点/总点
##   收入：每 1 点成就点每月 +2 金；每 40 点每月 +1 晶 → 0 点 = 0 金 + 0 晶（与原版实拍同屏）
## 改这三个常量即可改界面数值，不必动场景代码（见 docs/achievement-ui.md §2）。
## 注意：本节的 50 级与传统「原版六档 rank」是两套表（rank 见上方 RANK_* 常量）。

const MEDAL_LEVELS := 50
const INCOME_GOLD_PER_POINT := 2
const INCOME_CRYSTAL_PER_POINTS := 40
const INCOME_CRYSTAL_PER_UNIT := 1


## 六档阈值换算：返回 [t0, t1, t2, t3] = 进入 rank 1..4 所需的**最少整数点数**。
## 原版判定是严格大于（pts > req），所以「满足 pts > req×max/1080」的最小整数是 floor(...)+1。
static func rank_thresholds(max_points: int) -> Array:
	var out: Array = []
	if max_points <= 0:
		return out
	for req in RANK_REQ_ORIGINAL:
		var scaled := float(req) * float(max_points) / float(RANK_REQ_ORIGINAL_MAX_POINTS)
		out.append(int(floor(scaled)) + 1)
	return out


## 成就点 → 原版六档 rank（0..5）。max_points 传 AchievementSystem.max_points(data)。
static func rank_for_points(points: int, max_points: int) -> int:
	if max_points <= 0:
		return 0
	if points >= max_points:
		return RANK_MAX
	for i in range(RANK_REQ_ORIGINAL.size() - 1, -1, -1):
		var scaled := float(RANK_REQ_ORIGINAL[i]) * float(max_points) \
			/ float(RANK_REQ_ORIGINAL_MAX_POINTS)
		if float(points) > scaled:
			return i + 1
	return 0


## 六档称号（原版 RankingTitlesArray 原样）；越界夹到 0..5。
static func rank_title(rank: int) -> String:
	return String(RANK_TITLES[clampi(rank, 0, RANK_TITLES.size() - 1)])


## 奖章等级汇总（总结页顶部「奖章等级 / 进度」区的唯一数据源）。
## 返回 {level, levels, ratio, points, max_points, points_per_level, in_level,
##       in_level_goal, next_points, achieved, total, is_max,
##       rank, rank_title, rank_thresholds, next_rank_points}
## rank 是**原版六档**（RankingReqAry 换算，见上方常量说明），level 是重制的 50 级推断值；
## 徽章 A0..A5 只认 rank，界面的「Lv.N / 50」只认 level，两者互不推导。
static func medal_summary(data: Dictionary, state: Dictionary) -> Dictionary:
	var pts := total_points(state)
	var maxp := max_points(data)
	var rank := rank_for_points(pts, maxp)
	var rank_th := rank_thresholds(maxp)
	var next_rank := -1
	for i in rank_th.size():
		if pts < int(rank_th[i]):
			next_rank = int(rank_th[i]) - pts
			break
	if rank >= RANK_MAX:
		next_rank = 0
	var levels := maxi(1, MEDAL_LEVELS)
	var per := float(maxp) / float(levels)
	var level := 1
	if per > 0.0:
		level = int(floor(float(pts) / per)) + 1
	level = clampi(level, 1, levels)
	# 满点直接钉在满级（640/12.8 = 50，+1 会越界）
	if maxp > 0 and pts >= maxp:
		level = levels
	var in_level := float(pts) - float(level - 1) * per
	var ratio := 0.0
	if maxp > 0:
		ratio = clampf(float(pts) / float(maxp), 0.0, 1.0)
	return {
		"level": level,
		"levels": levels,
		"ratio": ratio,
		"points": pts,
		"max_points": maxp,
		"points_per_level": per,
		"in_level": maxf(0.0, in_level),
		"in_level_goal": per,
		"next_points": maxi(0, int(ceil(float(level) * per)) - pts),
		"achieved": achieved_count(state),
		"total": (data.get("achievements", {}) as Dictionary).size(),
		"is_max": maxp > 0 and pts >= maxp,
		"rank": rank,
		"rank_title": rank_title(rank),
		"rank_thresholds": rank_th,
		"next_rank_points": next_rank,
	}


## 月收入加成（原版「收入：X 金 + Y 晶 / 每月」）。0 点 = 0/0，与原版实拍一致。
static func monthly_income(state: Dictionary) -> Dictionary:
	var pts := total_points(state)
	var gold := pts * INCOME_GOLD_PER_POINT
	var crystal := 0
	if INCOME_CRYSTAL_PER_POINTS > 0:
		crystal = int(floor(float(pts) / float(INCOME_CRYSTAL_PER_POINTS))) * INCOME_CRYSTAL_PER_UNIT
	return {"gold": gold, "crystal": crystal, "points": pts}


## 收入公式的展示文本（界面与文档共用一句话，避免两处说法漂移）。
static func income_formula() -> String:
	return "每 1 点成就点每月增加 %d 金币，每满 %d 点再增加 %d 水晶。" % [
		INCOME_GOLD_PER_POINT, INCOME_CRYSTAL_PER_POINTS, INCOME_CRYSTAL_PER_UNIT]


## 最近解锁的成就（原版「最近的成就」5 格）：按 achieved_time 倒序。
## 返回 list_achievements 的条目 + index（列表序号，供界面按序号取徽章图）。
static func recent_achievements(data: Dictionary, state: Dictionary, limit: int = 5) -> Array:
	var all := list_achievements(data, state)
	var idx := {}
	for i in all.size():
		idx[String(all[i]["code"])] = i
	var got: Array = []
	for item: Dictionary in all:
		if not bool(item["is_achieved"]):
			continue
		var it: Dictionary = (item as Dictionary).duplicate()
		it["index"] = int(idx.get(String(it["code"]), 0))
		got.append(it)
	# achieved_time 是同格式的 ISO 字符串（Time.get_datetime_string_from_system），可直接字典序
	got.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := String(a["achieved_time"])
		var tb := String(b["achieved_time"])
		if ta != tb:
			return ta > tb
		return int(a["index"]) < int(b["index"]))
	if limit > 0 and got.size() > limit:
		got = got.slice(0, limit)
	return got


## JSON 数值可能是 int/float/null；GDScript 的 `or` 返回 bool，不能用来兜底，这里显式判空。
static func _num(v, fallback: float = 0.0) -> float:
	if v == null:
		return fallback
	if v is float or v is int:
		return float(v)
	return fallback
