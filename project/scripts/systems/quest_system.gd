class_name QuestSystem
extends RefCounted
## 任务系统 —— 纯逻辑层，不依赖场景与数据源，可单测。
##
## 数据来源：
##   - data/quests.json（4 类 × 故事任务 87 条；数值由 Quest*.InitializeData 反汇编重建）
##   - dump.cs Quest(4039)：PkId/Id/Title/Description/Difficulty/Gold/Kurestal/RepPoints/
##     Requirement/Location/Unique/EnemyUnits/EnemyFormation/EnemyStats/EnemyType/RequiredDays
##   - dump.cs BaseQuest：questTotalList / questStoryList / quest{Neutral,Friendly,Respected,Honoured}List
##     + reputationRequiredPoints（阈值）
##   - dump.cs QuestType(Royal/Golden/Blade/Shadow) 与 Reputation(Null/Neutral/Friendly/Respected/Honoured)
##   - save_schema.json：CompletedQuest / QuestReputation{档} / QuestReputationPoint{档} / QuestTotalStory
##
## 任务状态机：available → accepted（计时 required_days）→ completed / failed
##
## 缺口（不编造）：
##   - 声望阈值 reputationRequiredPoints：材料未导出 → reputation_tier() 要求显式传入 thresholds，
##     缺省时返回 null tier 并标记 threshold_missing=true
##   - 自由任务（非故事）的生成规则、Title/Description 文本
##
## DLC-1《魔幻神罗》（§5.3）：apply_dlc_quests() 把 dlc_magna_germania.json 的 quests_override
## 叙事文案合并进内存副本（只覆写 title/description/faction_label），原版 quests.json 与其数值不动。
## dlc 为空（DLC 关闭）时原样返回入参，行为与本文件引入 DLC 之前完全一致。

const STATE_AVAILABLE := "available"
const STATE_ACCEPTED := "accepted"
const STATE_COMPLETED := "completed"
const STATE_FAILED := "failed"

const REPUTATION_NULL := -1
const REPUTATION_NEUTRAL := 0
const REPUTATION_FRIENDLY := 1
const REPUTATION_RESPECTED := 2
const REPUTATION_HONOURED := 3


static func new_state() -> Dictionary:
	return {
		"active": {},        # quest_id -> {days_left, accepted_day}
		"completed": {},     # quest_id -> true
		"reputation": {      # 每类任务各自的声望档与点数（save_schema QuestReputation00-03 等）
			"royal": {"tier": REPUTATION_NEUTRAL, "points": 0},
			"golden": {"tier": REPUTATION_NEUTRAL, "points": 0},
			"blade": {"tier": REPUTATION_NEUTRAL, "points": 0},
			"shadow": {"tier": REPUTATION_NEUTRAL, "points": 0},
		},
		"total_story": {"royal": 0, "golden": 0, "blade": 0, "shadow": 0},
	}


static func quests_of_type(data: Dictionary, quest_type: String) -> Array:
	var out: Array = []
	for qid: String in (data.get("quests", {}) as Dictionary).keys():
		var q: Dictionary = data["quests"][qid]
		if String(q.get("quest_type", "")) == quest_type:
			out.append(q)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("index_in_type", 0)) < int(b.get("index_in_type", 0)))
	return out


static func get_quest(data: Dictionary, quest_id: String) -> Dictionary:
	return (data.get("quests", {}) as Dictionary).get(quest_id, {})


# ────────────────────────────── 文本（标题 / 描述） ──────────────────────────────
##
## 来源：data/quests.json 的 title/description，由 tmp/il2cpp/out/stringliteral.json 的
## 三段任务文案区（0x16113a8 blade 27 / 0x16115e0 golden 24 / 0x16117b8 royal 6 + shadow 29）
## 按 title,description 交替配对后写回；映射证据见 quests.json.quest_text_map。
## 未导出/缺失的任务**不显示 qid 占位**，统一返回 TEXT_MISSING，界面照实标注。

const TEXT_MISSING := "（文本未导出）"


## 任务标题：缺失返回 TEXT_MISSING（不返回 id）
static func quest_title(q: Dictionary) -> String:
	var t = q.get("title")
	if t == null:
		return TEXT_MISSING
	var s := String(t).strip_edges()
	return s if not s.is_empty() else TEXT_MISSING


static func quest_description(q: Dictionary) -> String:
	var d = q.get("description")
	if d == null:
		return TEXT_MISSING
	var s := String(d).strip_edges()
	return s if not s.is_empty() else TEXT_MISSING


## 该任务是否有原版文本（false → 界面显示「文本未导出」，数据里仍是 null）
static func has_text(q: Dictionary) -> bool:
	return q.get("title") != null and not String(q.get("title", "")).strip_edges().is_empty()


## 标题按字符数截断（列表列宽有限，不截断会压到后面的列）
static func short_title(q: Dictionary, max_chars: int = 22) -> String:
	var t := quest_title(q)
	if max_chars > 0 and t.length() > max_chars:
		return t.substr(0, max_chars - 1) + "…"
	return t


# ────────────────────────────── DLC-1 叙事覆写（§5.3） ──────────────────────────────
##
## docs/dlc-magna-germania.md §5.3：四大势力 87 条任务叙事重构（原有数值不变）。
## 数据：data/dlc_magna_germania.json 的 quests_override 段，经 ContentDB.get_dlc() 取生效视图
##   （SaveSystem.data.dlc_enabled == "magna_germania" 时才非空）。
## 约束：只覆写 title / description / faction_label（另补 title_en / arc_zh 供显示与校验）；
##   难度、金币、圣晶、声望点、所需天数、敌军编成与 story_totals 全部沿用原版——
##   本段代码没有任何改写这些字段的路径。
## DLC 关闭（dlc 为空 / 无 quests_override）时**原样返回入参本身**（引用相等），行为与覆写前一致。

## 是否有可合并的任务覆写段（dlc 为空或结构缺失时 false）
static func has_dlc_quests(dlc: Dictionary) -> bool:
	var ov = dlc.get("quests_override", {})
	if not (ov is Dictionary):
		return false
	var texts = (ov as Dictionary).get("quests", {})
	return texts is Dictionary and not (texts as Dictionary).is_empty()


## 深拷贝 + 覆写文案；返回的字典带 _dlc_quests_applied / _dlc_quests_count 标记。
## 只有同时存在于 quests.json 与覆写段的 qid 会被覆写（不缺任务、不多任务）。
static func apply_dlc_quests(quests_data: Dictionary, dlc: Dictionary) -> Dictionary:
	if quests_data.is_empty() or not has_dlc_quests(dlc):
		return quests_data
	var ov: Dictionary = dlc["quests_override"]
	var texts: Dictionary = ov.get("quests", {})
	var factions: Dictionary = ov.get("factions", {})
	var out: Dictionary = quests_data.duplicate(true)
	var quests: Dictionary = out.get("quests", {})
	var applied := 0
	for qid: String in texts.keys():
		if qid.begins_with("_") or not quests.has(qid):
			continue
		var src = texts[qid]
		if not (src is Dictionary):
			continue
		var q: Dictionary = quests[qid]
		var title := String((src as Dictionary).get("title_zh", "")).strip_edges()
		if not title.is_empty():
			q["title"] = title
			applied += 1
		var desc := String((src as Dictionary).get("description_zh", "")).strip_edges()
		if not desc.is_empty():
			q["description"] = desc
		q["title_en"] = String((src as Dictionary).get("title_en", ""))
		q["faction_label"] = String((src as Dictionary).get("faction_label", ""))
		q["arc_zh"] = String((src as Dictionary).get("arc_zh", ""))
		if bool((src as Dictionary).get("inferred", false)):
			q["dlc_inferred"] = true
	out["quests"] = quests
	# types：派系标签（皇家→帝国国教 / 黄金→新教教会 / 荣耀之刃→条顿骑士团 / 暗影→医院骑士团）
	var types: Dictionary = out.get("types", {})
	for tid: String in factions.keys():
		if tid.begins_with("_") or not types.has(tid):
			continue
		var f = factions[tid]
		if not (f is Dictionary):
			continue
		var label := String((f as Dictionary).get("label", "")).strip_edges()
		if label.is_empty():
			continue
		var ty: Dictionary = types[tid]
		ty["faction_label"] = label
		ty["faction_label_zh"] = String((f as Dictionary).get("label_zh", label))
		ty["faction_label_en"] = String((f as Dictionary).get("label_en", ""))
		ty["faction_label_short"] = String((f as Dictionary).get("tab_en", ""))
	out["types"] = types
	out["_dlc_quests_applied"] = true
	out["_dlc_quests_count"] = applied
	return out


## 派系标签：DLC 生效时用覆写标签（帝国国教 / 新教教会 / 条顿骑士团 / 医院骑士团），
## 否则回落原版 types[*].label_zh（皇家 / 黄金 / 利刃 / 暗影）。
static func faction_label(data: Dictionary, quest_type: String) -> String:
	var t: Dictionary = (data.get("types", {}) as Dictionary).get(quest_type, {})
	var label := String(t.get("faction_label", "")).strip_edges()
	if not label.is_empty():
		return label
	return String(t.get("label_zh", quest_type))


## 任务界面页签文本：DLC 生效时「帝国国教 CURIA」，否则原版页签（调用方给 fallback）。
static func tab_label(data: Dictionary, quest_type: String, fallback: String) -> String:
	var t: Dictionary = (data.get("types", {}) as Dictionary).get(quest_type, {})
	var label := String(t.get("faction_label", "")).strip_edges()
	if label.is_empty():
		return fallback
	var short := String(t.get("faction_label_short", "")).strip_edges()
	return "%s %s" % [label, short] if not short.is_empty() else label


## 单条任务的派系标签（DLC 未覆写该条 → 空串，界面自行回落）
static func quest_faction_label(q: Dictionary) -> String:
	return String(q.get("faction_label", "")).strip_edges()


static func quest_state(state: Dictionary, quest_id: String) -> String:
	if bool((state.get("completed", {}) as Dictionary).get(quest_id, false)):
		return STATE_COMPLETED
	if (state.get("active", {}) as Dictionary).has(quest_id):
		return STATE_ACCEPTED
	return STATE_AVAILABLE


## 声望档：thresholds 是「升到下一档所需的累计点数」数组（Neutral→Friendly→Respected→Honoured）。
## 材料未导出该数组 → 调用方必须显式给出；缺失时返回 tier=null 并标记。
static func reputation_tier(points: int, thresholds: Array) -> Dictionary:
	if thresholds.is_empty():
		return {"tier": null, "next_at": null, "threshold_missing": true}
	var tier: int = REPUTATION_NEUTRAL
	var next_at = null
	for i in thresholds.size():
		var need: int = int(thresholds[i])
		if points >= need:
			tier = i + 1
		else:
			next_at = need
			break
	return {
		"tier": tier,
		"name": _tier_name(tier),
		"next_at": next_at,
		"progress": points,
		"threshold_missing": false,
	}


static func _tier_name(tier: int) -> String:
	match tier:
		REPUTATION_FRIENDLY:
			return "Friendly"
		REPUTATION_RESPECTED:
			return "Respected"
		REPUTATION_HONOURED:
			return "Honoured"
		REPUTATION_NEUTRAL:
			return "Neutral"
		_:
			return "Null"


## 可接受的任务：未完成、不在进行中；可选按声望档过滤（tier 为 null 时不过滤）
static func available_quests(state: Dictionary, data: Dictionary, quest_type: String = "",
		tier_filter = null) -> Array:
	var out: Array = []
	var completed: Dictionary = state.get("completed", {})
	var active: Dictionary = state.get("active", {})
	for qid: String in (data.get("quests", {}) as Dictionary).keys():
		var q: Dictionary = data["quests"][qid]
		if not quest_type.is_empty() and String(q.get("quest_type", "")) != quest_type:
			continue
		if bool(completed.get(qid, false)) or active.has(qid):
			continue
		if tier_filter != null and q.get("reputation_tier") != null:
			if int(q["reputation_tier"]) > int(tier_filter):
				continue
		out.append(q)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if String(a.get("quest_type", "")) != String(b.get("quest_type", "")):
			return String(a.get("quest_type", "")) < String(b.get("quest_type", ""))
		return int(a.get("index_in_type", 0)) < int(b.get("index_in_type", 0)))
	return out


## 接受任务：需要天数来自 quest.required_days
static func accept_quest(state: Dictionary, quest_id: String, data: Dictionary, day: int) -> Dictionary:
	var q: Dictionary = get_quest(data, quest_id)
	if q.is_empty():
		return {"ok": false, "state": state.duplicate(true), "reason": "unknown_quest"}
	var st := quest_state(state, quest_id)
	if st != STATE_AVAILABLE:
		return {"ok": false, "state": state.duplicate(true), "reason": "not_available"}
	var s: Dictionary = state.duplicate(true)
	var days: int = maxi(0, int(q.get("required_days", 0)))
	s["active"][quest_id] = {"days_left": days, "accepted_day": day}
	return {"ok": true, "state": s, "days": days, "end_day": day + days}


## 推进天数：进行中的任务倒计时；到 0 表示可以结算
static func advance_day(state: Dictionary, days: int = 1) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	for qid: String in (s.get("active", {}) as Dictionary).keys():
		var a: Dictionary = s["active"][qid]
		a["days_left"] = maxi(0, int(a.get("days_left", 0)) - maxi(0, days))
	return s


static func is_due(state: Dictionary, quest_id: String) -> bool:
	var active: Dictionary = state.get("active", {})
	if not active.has(quest_id):
		return false
	return int(active[quest_id].get("days_left", 0)) <= 0


## 结算任务：won 决定成功/失败。
## 成功：发 gold/kurestal，评论声望点数累加并尝试升档（需要 thresholds）
## 返回 {ok, state, reward:{gold,kurestal,rep_points}, tier_up, reputation}
static func resolve_quest(state: Dictionary, quest_id: String, data: Dictionary, won: bool,
		thresholds: Array = []) -> Dictionary:
	var q: Dictionary = get_quest(data, quest_id)
	if q.is_empty():
		return {"ok": false, "state": state.duplicate(true), "reason": "unknown_quest"}
	if not is_due(state, quest_id):
		return {"ok": false, "state": state.duplicate(true), "reason": "not_due"}
	var s: Dictionary = state.duplicate(true)
	s["active"].erase(quest_id)
	var qtype: String = String(q.get("quest_type", ""))
	var reward := {"gold": 0, "kurestal": 0, "rep_points": 0}
	if not won:
		s["completed"][quest_id] = false
		return {"ok": true, "state": s, "reward": reward, "success": false, "reason": "lost",
			"reputation": s["reputation"].get(qtype, {})}

	reward["gold"] = int(q.get("gold", 0))
	reward["kurestal"] = int(q.get("kurestal", 0))
	reward["rep_points"] = int(q.get("rep_points", 0))
	s["completed"][quest_id] = true
	if (s.get("total_story", {}) as Dictionary).has(qtype):
		s["total_story"][qtype] = int(s["total_story"][qtype]) + 1

	var rep: Dictionary = s["reputation"].get(qtype, {"tier": REPUTATION_NEUTRAL, "points": 0})
	var before_tier: int = int(rep.get("tier", REPUTATION_NEUTRAL))
	rep["points"] = int(rep.get("points", 0)) + int(reward["rep_points"])
	var info := reputation_tier(int(rep["points"]), thresholds)
	if info.get("tier") != null:
		rep["tier"] = int(info["tier"])
	s["reputation"][qtype] = rep
	return {
		"ok": true,
		"state": s,
		"reward": reward,
		"success": true,
		"tier_up": int(rep.get("tier", 0)) > before_tier,
		"reputation": rep,
		"threshold_missing": bool(info.get("threshold_missing", false)),
	}


## 存档串（对齐 CompletedQuest / QuestReputation 的扁平键风格）
static func to_save(state: Dictionary) -> Dictionary:
	var completed: Array = []
	for qid: String in (state.get("completed", {}) as Dictionary).keys():
		if bool(state["completed"][qid]):
			completed.append(qid)
	var active := {}
	for qid: String in (state.get("active", {}) as Dictionary).keys():
		active[qid] = int(state["active"][qid].get("days_left", 0))
	return {
		"completed_quests": completed,
		"active_quests": active,
		"reputation": state.get("reputation", {}),
		"total_story": state.get("total_story", {}),
	}
