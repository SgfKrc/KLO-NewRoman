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
##   - 自由任务（非故事）的生成规则、Title/Description 文本
##
## DLC-1《魔幻神罗》（§5.3）：apply_dlc_quests() 把 dlc_magna_germania.json 的 quests_override
## 叙事文案合并进内存副本（只覆写 title/description/faction_label），原版 quests.json 与其数值不动。
## dlc 为空（DLC 关闭）时原样返回入参，行为与本文件引入 DLC 之前完全一致。

const Achievements := preload("res://scripts/systems/achievement_system.gd")
const REMAKE_THRESHOLDS := [150, 450, 1000]
const TIER_NAMES := ["中立", "友好", "尊敬", "崇敬"]
const FACTIONS := {"royal": "皇家卫队", "golden": "金鳞商会", "blade": "荣耀之刃", "shadow": "暗影军团"}
const GUILD_LEVELS := {"blade": 1, "shadow": 2}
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


static func enemy_plan(quest: Dictionary) -> Dictionary:
	if quest.is_empty():
		return {}
	var difficulty := clampi(int(quest.get("difficulty", 1)), 1, 5)
	var units = quest.get("enemy_units")
	var formation = quest.get("enemy_formation")
	var stats = quest.get("enemy_stats")
	if units == null or int(units) <= 0:
		units = 1 if difficulty == 1 else difficulty + 1
	return {
		"units": clampi(int(units), 1, 5),
		"formation": clampi(int(formation), 0, 5) if formation != null else 0,
		"stats": int(stats) if stats != null and int(stats) > 0 else 20 + difficulty * 6,
	}


static func localized_quest(quest: Dictionary, dlc: Dictionary = {}) -> Dictionary:
	var view := quest.duplicate()
	var override: Dictionary = dlc.get("quests_override", {}).get("quests", {}).get(quest.get("id", ""), {})
	for field: String in ["title", "description"]:
		var translated = override.get(field + "_zh")
		if translated == null or String(translated).strip_edges().is_empty():
			translated = quest.get(field + "_zh")
		if translated != null and not String(translated).strip_edges().is_empty():
			view[field] = translated
	return view


static func faction_name(faction: String, dlc: Dictionary = {}) -> String:
	var entry: Dictionary = dlc.get("quests_override", {}).get("factions", {}).get(faction, {})
	return String(entry.get("label", entry.get("label_zh", FACTIONS.get(faction, faction))))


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
static func reputation_tier(points: int, thresholds: Array = REMAKE_THRESHOLDS) -> Dictionary:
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


static func effective_tier(rep: Dictionary) -> int:
	var earned := int(reputation_tier(int(rep.get("points", 0))).tier)
	return clampi(int(rep.get("tier", 0)), earned, REPUTATION_HONOURED)


static func required_tier(quest: Dictionary) -> int:
	if quest.get("reputation_tier") != null:
		return clampi(int(quest.reputation_tier), REPUTATION_NEUTRAL, REPUTATION_HONOURED)
	if int(quest.get("index_in_type", 0)) == 1:
		return REPUTATION_NEUTRAL
	return clampi(int(quest.get("difficulty", 1)) - 3, REPUTATION_NEUTRAL, REPUTATION_RESPECTED)


static func acceptance_block(state: Dictionary, quest: Dictionary, effects: Dictionary = {}) -> String:
	if quest.is_empty():
		return "unknown_quest"
	if quest_state(state, String(quest.id)) != STATE_AVAILABLE:
		return "not_available"
	var faction := String(quest.quest_type)
	if GUILD_LEVELS.has(faction) and not effects.get("quest_factions", []).has(faction):
		return "facility_locked"
	if effective_tier(state.reputation.get(faction, {})) < required_tier(quest):
		return "reputation_locked"
	return ""


static func available_quests(state: Dictionary, data: Dictionary, quest_type: String = "",
		tier_filter = null, effects: Dictionary = {}) -> Array:
	var out: Array = []
	for qid: String in (data.get("quests", {}) as Dictionary).keys():
		var q: Dictionary = data["quests"][qid]
		if not quest_type.is_empty() and String(q.get("quest_type", "")) != quest_type:
			continue
		if not acceptance_block(state, q, effects).is_empty():
			continue
		if tier_filter != null and required_tier(q) > int(tier_filter):
			continue
		out.append(q)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if String(a.get("quest_type", "")) != String(b.get("quest_type", "")):
			return String(a.get("quest_type", "")) < String(b.get("quest_type", ""))
		return int(a.get("index_in_type", 0)) < int(b.get("index_in_type", 0)))
	return out


## 接受任务：需要天数来自 quest.required_days
static func accept_quest(state: Dictionary, quest_id: String, data: Dictionary, day: int,
		effects: Dictionary = {}) -> Dictionary:
	var q: Dictionary = get_quest(data, quest_id)
	var reason := acceptance_block(state, q, effects)
	if not reason.is_empty():
		return {"ok": false, "state": state.duplicate(true), "reason": reason}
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


static func reward_for(quest: Dictionary, effects: Dictionary = {}) -> Dictionary:
	var amount := float(effects.get("quest_reward_multiplier", 1.0))
	var reputation := float(effects.get("quest_reputation_multiplier", 1.0))
	return {
		"gold": roundi(float(quest.get("gold", 0)) * amount),
		"kurestal": roundi(float(quest.get("kurestal", 0)) * amount),
		"rep_points": roundi(float(quest.get("rep_points", 0)) * reputation),
	}


## 结算任务：won 决定成功/失败。
## 返回 {ok, state, reward:{gold,kurestal,rep_points}, tier_up, reputation}
static func resolve_quest(state: Dictionary, quest_id: String, data: Dictionary, won: bool,
		thresholds: Array = REMAKE_THRESHOLDS, effects: Dictionary = {}) -> Dictionary:
	var q: Dictionary = get_quest(data, quest_id)
	if q.is_empty():
		return {"ok": false, "state": state.duplicate(true), "reason": "unknown_quest"}
	if quest_state(state, quest_id) != STATE_ACCEPTED or not is_due(state, quest_id):
		return {"ok": false, "state": state.duplicate(true), "reason": "not_due"}
	var s: Dictionary = state.duplicate(true)
	s["active"].erase(quest_id)
	var qtype: String = String(q.get("quest_type", ""))
	var reward := {"gold": 0, "kurestal": 0, "rep_points": 0}
	if not won:
		s["completed"][quest_id] = false
		return {"ok": true, "state": s, "reward": reward, "success": false, "reason": "lost",
			"reputation": s["reputation"].get(qtype, {})}

	reward = reward_for(q, effects)
	s["completed"][quest_id] = true
	if (s.get("total_story", {}) as Dictionary).has(qtype):
		s["total_story"][qtype] = int(s["total_story"][qtype]) + 1

	var rep: Dictionary = s["reputation"].get(qtype, {"tier": REPUTATION_NEUTRAL, "points": 0})
	var before_tier: int = int(rep.get("tier", REPUTATION_NEUTRAL))
	rep["points"] = int(rep.get("points", 0)) + int(reward["rep_points"])
	var info := reputation_tier(int(rep["points"]), REMAKE_THRESHOLDS if thresholds.is_empty() else thresholds)
	rep["tier"] = maxi(before_tier, int(info.tier))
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


static func from_save(saved, data: Dictionary) -> Dictionary:
	var state := new_state()
	if not saved is Dictionary:
		return state
	var completed = saved.get("completed_quests", [])
	for quest_id in completed if completed is Array else []:
		if not quest_id is String or state.completed.has(quest_id):
			continue
		state.completed[quest_id] = true
		var faction := String(get_quest(data, quest_id).get("quest_type", ""))
		if state.total_story.has(faction):
			state.total_story[faction] += 1
	var active = saved.get("active_quests", {})
	if not active is Dictionary:
		active = {}
	for quest_id: String in active:
		if state.completed.has(quest_id):
			continue
		var remaining = active[quest_id]
		if remaining is Dictionary:
			remaining = remaining.get("days_left", 0)
		if remaining is int or remaining is float:
			state.active[quest_id] = {"days_left": maxi(0, int(remaining)), "accepted_day": 0}
	var reputation = saved.get("reputation", {})
	var totals = saved.get("total_story", {})
	for faction: String in FACTIONS:
		if reputation is Dictionary and reputation.get(faction) is Dictionary:
			var rep: Dictionary = reputation[faction]
			state.reputation[faction] = {"tier": effective_tier(rep), "points": int(rep.get("points", 0))}
		if totals is Dictionary and totals.get(faction) != null:
			state.total_story[faction] = maxi(int(state.total_story[faction]), int(totals[faction]))
	return state


static func reputation_tiers(state: Dictionary) -> Dictionary:
	var tiers := {}
	for faction: String in FACTIONS:
		tiers[faction] = effective_tier(state.reputation[faction])
	return tiers


static func sync_achievements(save: Dictionary, state: Dictionary, quests: Dictionary, definitions: Dictionary,
		dlc: Dictionary, won_faction: String = "") -> Dictionary:
	var events := []
	if not won_faction.is_empty():
		events.append({"event": "quest_completed", "ctx": {"quest_type": won_faction}})
	var tiers := reputation_tiers(state)
	var honoured := tiers.values().count(REPUTATION_HONOURED)
	for faction: String in tiers:
		if tiers[faction] != REPUTATION_HONOURED:
			continue
		var context := {"faction": faction, "honoured_count": honoured}
		events.append({"event": "faction_honoured", "ctx": context})
		if not dlc.is_empty() and faction in ["blade", "shadow"]:
			var event := "teutonic_honoured" if faction == "blade" else "hospitaller_honoured"
			events.append({"event": event, "ctx": context})
	if honoured == FACTIONS.size():
		events.append({"event": "faction_honoured", "ctx": {"faction": "all", "honoured_count": honoured}})
	var data := Achievements.apply_dlc_achievements(definitions, dlc)
	var previous := Achievements.load_state(data, save)
	var result := Achievements.on_events(previous, data, events)
	var completed := 0
	for quest_id: String in state.completed:
		if state.completed[quest_id] and quests.has(quest_id):
			completed += 1
	for code: String in result.state:
		if Achievements.trigger_of(data, code).get("event") != "quest_completed":
			continue
		var progress: Dictionary = result.state[code]
		var target := minf(completed, float(progress.goal))
		if progress.is_achieved or target <= 0:
			continue
		if float(progress.count) >= target and target < float(progress.goal):
			continue
		var update := Achievements.add_count(result.state, code, maxf(0, target - float(progress.count)))
		result.state = update.state
		if update.unlocked:
			result.unlocked.append(code)
	var changed: bool = result.state != previous
	if changed:
		Achievements.save_state(result.state, save)
	return {"changed": changed, "unlocked": result.unlocked, "names": Achievements.display_names(data, result.unlocked)}


## 存档串（对齐 CompletedQuest / QuestReputation 的扁平键风格）
static func to_save(state: Dictionary) -> Dictionary:
	var completed: Array = []
	for qid: String in (state.get("completed", {}) as Dictionary).keys():
		if bool(state["completed"][qid]):
			completed.append(qid)
	var active := {}
	for qid: String in (state.get("active", {}) as Dictionary).keys():
		active[qid] = int(state["active"][qid].get("days_left", 0))
	var rep: Dictionary = state.get("reputation", {}).duplicate(true)
	for faction: String in rep:
		rep[faction]["tier"] = effective_tier(rep[faction])
	return {
		"completed_quests": completed,
		"active_quests": active,
		"reputation": rep,
		"total_story": state.get("total_story", {}),
	}
