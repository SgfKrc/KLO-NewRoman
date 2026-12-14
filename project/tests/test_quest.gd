extends SceneTree
## 任务纯逻辑 headless 测试：
##   godot --headless --path <project> --script res://tests/test_quest.gd

const QuestSystem := preload("res://scripts/systems/quest_system.gd")
const Days := preload("res://scripts/systems/day_loop_system.gd")
const EndGame := preload("res://scripts/systems/end_game_system.gd")

var data: Dictionary = {}


func _initialize() -> void:
	data = _load("res://data/quests.json")
	assert(not data.is_empty(), "quests.json 缺失")
	_test_data_shape()
	_test_available_and_accept()
	_test_resolve_rewards()
	_test_reputation()
	_test_save_shape()
	_test_text()
	_run_writeback.call_deferred()


func _run_writeback() -> void:
	var save = root.get_node("SaveSystem")
	var game = root.get_node("GameState")
	save.new_game(0)
	_test_plans(game)
	_test_awards(save, game)
	_test_legacy_progress(save, game)
	_test_full_story(save, game)
	print("[TEST] quest ALL PASS")
	quit()


func _test_plans(game: Node) -> void:
	var missing := 0
	for quest: Dictionary in data.quests.values():
		var context: Dictionary = game.build_battle_context("quest", {"qid": quest.id, "seed": 71})
		var plan: Dictionary = context.enemy_plan
		var expected := QuestSystem.enemy_plan(quest)
		assert(plan.has_all(["units", "formation", "stats", "seed", "label", "detail"]), quest.id)
		assert(plan.units == expected.units and plan.units == context.enemies.size(), quest.id)
		assert(plan.formation == clampi(int(quest.enemy_formation), 0, 5) and plan.formation == expected.formation)
		assert(plan.stats == 20 + int(quest.difficulty) * 6 and plan.seed == 71)
		assert(context.label.contains(quest.title_zh), quest.id)
		if quest.enemy_units == null:
			missing += 1
			assert(plan.units == [0, 1, 3, 4, 5, 5][int(quest.difficulty)])
		else:
			assert(plan.units == int(quest.enemy_units))
	assert(missing == 11)
	print("[TEST] 87 plans, 11 inferred unit counts PASS")


func _test_awards(save: Node, game: Node) -> void:
	save.data.upgrade_facility = {"quest": 3}
	save.data.quests = {"active_quests": {"royal_02": 0, "royal_03": 0}}
	var initial := int(save.data.gold)
	var context: Dictionary = game.build_battle_context("quest", {"qid": "royal_02"})
	game.battle_context = context
	var result: Dictionary = game.apply_battle_result(true)
	assert(result.rewards.rep_points == 320 and save.data.quests.reputation.royal.points == 320)
	assert(save.data.quests.reputation.royal.tier == 1 and save.data.gold == initial + 500)
	assert(save.data.achievements_state.Q1.count == 1 and not save.data.achievements_state.has("M5"))
	game.battle_context = context
	game.apply_battle_result(true)
	game.battle_context = game.build_battle_context("quest", {"qid": "royal_03"})
	game.apply_battle_result(false)
	assert(save.data.gold == initial + 500 and save.data.achievements_state.Q1.count == 1)
	assert(save.data.quests.reputation.royal.points == 320)
	print("[TEST] quest facility, loss and duplicate writeback PASS")


func _test_legacy_progress(save: Node, game: Node) -> void:
	save.new_game(0)
	save.data.quests = {
		"completed_quests": ["golden_03", "golden_03", "unknown"],
		"active_quests": {"golden_03": 0, "blade_03": {"days_left": 0}},
		"reputation": {"royal": {"tier": 0, "points": 1000}},
	}
	save.data.achievements_state = {"M8": {"count": 1, "is_achieved": true, "achieved_time": "saved"}}
	var state: Dictionary = game._quest_state()
	assert(save.data.achievements_state.Q1.count == 1)
	assert(save.data.achievements_state.Q8.is_achieved and save.data.achievements_state.M8.achieved_time == "saved")
	assert(not state.active.has("golden_03") and state.completed.has("unknown"))
	assert(save.load_game(0))
	var timestamp: float = save.data._saved_at
	game._quest_state()
	assert(save.data._saved_at == timestamp, "旧档升级之后再次查看不应触发保存")
	game.battle_context = game.build_battle_context("quest", {"qid": "blade_03"})
	game.apply_battle_result(true)
	assert(save.data.quests.completed_quests.has("unknown") and save.data.achievements_state.Q1.count == 2)
	print("[TEST] legacy duplicates, unknown ids and in-flight quests PASS")


func _test_full_story(save: Node, game: Node) -> void:
	save.new_game(1)
	save.data.dlc_enabled = "magna_germania"
	save.data.upgrade_facility = {"quest": 1}
	var effects := Days.facility_effects(save.data)
	assert(effects.quest_reputation_multiplier == 1.0)
	var victories := 0
	for wave in 4:
		var state: Dictionary = game._quest_state()
		var available := QuestSystem.available_quests(state, data, "", null, effects)
		if available.is_empty():
			break
		for quest: Dictionary in available:
			var accepted := QuestSystem.accept_quest(state, quest.id, data, 1, effects)
			assert(accepted.ok, quest.id)
			state = accepted.state
		save.data.quests = QuestSystem.to_save(QuestSystem.advance_day(state, 3))
		for quest: Dictionary in available:
			game.battle_context = game.build_battle_context("quest", {"qid": quest.id})
			var result: Dictionary = game.apply_battle_result(true)
			victories += 1
			assert(result.rewards.rep_points == quest.rep_points, quest.id)
			assert(save.data.achievements_state.Q4.count == victories)
			assert(save.data.achievements_state.Q1.is_achieved == (victories >= 5))
			assert(save.data.achievements_state.Q4.is_achieved == (victories == 87))
			var tiers := QuestSystem.reputation_tiers(game._quest_state(false))
			assert(save.data.achievements_state.M3.is_achieved == (tiers.blade == 3))
			assert(save.data.achievements_state.M4.is_achieved == (tiers.shadow == 3))
			assert(save.data.achievements_state.M5.is_achieved == (tiers.values().count(3) == 4))
	assert(victories == 87 and save.load_game(1))
	var totals := {"royal": 1450, "golden": 1620, "blade": 1870, "shadow": 2420}
	for faction: String in totals:
		assert(save.data.quests.reputation[faction].points == totals[faction])
		assert(save.data.quests.reputation[faction].tier == 3)
		assert(save.data.quests.total_story[faction] == data.story_totals[faction])
	for index in range(1, 10):
		assert(save.data.achievements_state["Q%d" % index].is_achieved)
	var end_data := _load("res://data/end_game.json")
	var snapshot := EndGame.build_snapshot(save.data, end_data)
	assert(snapshot.quest_rep_raw == "12/12")
	var scores: Array = EndGame.compute(snapshot, end_data).terms
	assert(scores.any(func(term): return term.key == "quest_rep" and term.score == 2000))
	var wallet := int(save.data.gold)
	var tension := int(save.data.imperial_tension)
	var original_time := String(save.data.achievements_state.Q1.achieved_time)
	for faction: String in totals:
		save.data.quests.reputation[faction].tier = 0
	for code: String in ["Q2", "Q4", "Q9", "M3", "M4", "M5"]:
		save.data.achievements_state.erase(code)
	save.data.achievements_state.Q3.count = 2
	save.data.achievements_state.Q3.is_achieved = false
	save.save_game()
	for attempt in 2:
		assert(save.load_game(1))
		game._quest_state()
		assert(EndGame.quest_rep_points(save.data) == 12)
		assert(save.data.gold == wallet and save.data.imperial_tension == tension)
		assert(save.data.achievements_state.Q1.achieved_time == original_time)
		assert(save.data.achievements_state.Q4.count == 87)
		for code: String in ["Q2", "Q3", "Q4", "Q9", "M3", "M4", "M5"]:
			assert(save.data.achievements_state[code].is_achieved)
	print("[TEST] 87 victories, 12/12, 2000 points, Q1-Q9, M3-M5 and migration PASS")


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _test_data_shape() -> void:
	var qs: Dictionary = data.get("quests", {})
	assert(qs.size() == 87, "应有 87 条故事任务（7+24+27+29），实际 %d" % qs.size())
	var totals: Dictionary = data.get("story_totals", {})
	var seen := {"royal": 0, "golden": 0, "blade": 0, "shadow": 0}
	for qid: String in qs.keys():
		var q: Dictionary = qs[qid]
		var t: String = String(q["quest_type"])
		seen[t] = int(seen[t]) + 1
		assert(int(q["difficulty"]) >= 1 and int(q["difficulty"]) <= 5, "%s difficulty 应在 1-5" % qid)
		assert(int(q["gold"]) >= 0, "%s gold 应非负" % qid)
		assert(int(q["required_days"]) > 0, "%s required_days 应 > 0" % qid)
	for t: String in seen.keys():
		assert(int(seen[t]) == int(totals[t]),
			"%s 任务数应与 save_schema QuestTotalStory 一致：%d vs %d" % [t, seen[t], int(totals[t])])
	var rep_tiers: Dictionary = data["reputation"]
	assert((rep_tiers["tiers"] as Array).size() == 5, "声望应有 5 档（Null + 4 级）")
	assert(rep_tiers["required_points"] == null, "声望阈值材料未导出，必须为 null 而非编造")
	print("[TEST] quest data_shape ok (87 = %s)" % str(seen))


func _test_available_and_accept() -> void:
	var st: Dictionary = QuestSystem.new_state()
	var all: Array = QuestSystem.available_quests(st, data)
	assert(all.size() == 17, "初始皇家 4 条、金鳞 13 条，实际 %d" % all.size())
	for quest: Dictionary in data.quests.values():
		var attempt := QuestSystem.accept_quest(st, quest.id, data, 1)
		assert(attempt.ok == all.has(quest), "列表与接取应一致：%s" % quest.id)
	for starter: String in ["royal_02", "golden_03", "golden_15"]:
		assert(all.has(data.quests[starter]), "新档缺少低难度入口：%s" % starter)
	var guild := {"quest_factions": ["blade"]}
	assert(QuestSystem.accept_quest(st, "blade_03", data, 1).reason == "facility_locked")
	assert(QuestSystem.accept_quest(st, "blade_03", data, 1, guild).ok)
	assert(QuestSystem.accept_quest(st, "shadow_03", data, 1, guild).reason == "facility_locked")
	guild.quest_factions.append("shadow")
	assert(QuestSystem.accept_quest(st, "shadow_03", data, 1, guild).ok)
	assert(QuestSystem.accept_quest(st, "golden_02", data, 1, guild).reason == "reputation_locked")
	var royal: Array = QuestSystem.quests_of_type(data, "royal")
	assert(royal.size() == 7, "皇家线 7 条")
	assert(String(royal[0]["quest_type"]) == "royal")

	var qid: String = String(royal[0]["id"])
	assert(String(QuestSystem.quest_state(st, qid)) == "available")
	var r := QuestSystem.accept_quest(st, qid, data, 1)
	assert(bool(r["ok"]), "接受任务应成功")
	st = r["state"]
	assert(String(QuestSystem.quest_state(st, qid)) == "accepted")
	assert(not QuestSystem.is_due(st, qid), "刚接的任务不应到期")
	# 重复接同一任务应失败
	assert(not bool(QuestSystem.accept_quest(st, qid, data, 1)["ok"]))
	# 推进到到期
	st = QuestSystem.advance_day(st, int(r["days"]))
	assert(QuestSystem.is_due(st, qid), "推进 required_days 天后应到期")
	assert(not QuestSystem.available_quests(st, data).any(func(q): return String(q["id"]) == qid))
	print("[TEST] quest accept ok (%s, %d 天)" % [qid, int(r["days"])])


func _test_resolve_rewards() -> void:
	var st: Dictionary = QuestSystem.new_state()
	var qs: Dictionary = data["quests"]
	var qid: String = "golden_01"
	var q: Dictionary = qs[qid]
	st = QuestSystem.accept_quest(st, qid, data, 5)["state"]
	st = QuestSystem.advance_day(st, int(q["required_days"]))
	var r := QuestSystem.resolve_quest(st, qid, data, true, [])
	assert(bool(r["ok"]), "到期任务应可结算")
	assert(bool(r["success"]))
	assert(int(r["reward"]["gold"]) == int(q["gold"]), "金币奖励应等于任务表 gold")
	assert(int(r["reward"]["kurestal"]) == int(q["kurestal"]))
	assert(int(r["state"]["total_story"]["golden"]) == 1, "该类已解锁故事数 +1")
	assert(String(QuestSystem.quest_state(r["state"], qid)) == "completed")
	# 失败：不发奖励
	st = QuestSystem.accept_quest(r["state"], "golden_03", data, 5)["state"]
	st = QuestSystem.advance_day(st, int(qs["golden_03"]["required_days"]))
	var lost := QuestSystem.resolve_quest(st, "golden_03", data, false, [])
	assert(bool(lost["ok"]))
	assert(not bool(lost["success"]))
	assert(int(lost["reward"]["gold"]) == 0, "失败不应发金币")
	assert(QuestSystem.accept_quest(lost.state, "golden_03", data, 6).ok, "失败任务可重新接受")
	print("[TEST] quest resolve ok (gold=%d kurestal=%d)" % [int(r["reward"]["gold"]), int(r["reward"]["kurestal"])])


func _test_reputation() -> void:
	var boundaries := [150, 450, 1000]
	for index in boundaries.size():
		assert(QuestSystem.reputation_tier(boundaries[index] - 1).tier == index)
		assert(QuestSystem.reputation_tier(boundaries[index]).tier == index + 1)
	# 阈值缺失时必须显式标记，而不是编造
	var missing := QuestSystem.reputation_tier(120, [])
	assert(missing["tier"] == null, "无阈值时不应猜档位")
	assert(bool(missing["threshold_missing"]))
	# 注入阈值验证升档逻辑（阈值本身是测试参数，不是游戏数据）
	var thresholds := [100, 300, 600]
	assert(int(QuestSystem.reputation_tier(0, thresholds)["tier"]) == 0)
	assert(int(QuestSystem.reputation_tier(99, thresholds)["tier"]) == 0)
	assert(int(QuestSystem.reputation_tier(100, thresholds)["tier"]) == 1)
	assert(String(QuestSystem.reputation_tier(100, thresholds)["name"]) == "Friendly")
	assert(int(QuestSystem.reputation_tier(650, thresholds)["tier"]) == 3)
	assert(String(QuestSystem.reputation_tier(650, thresholds)["name"]) == "Honoured")

	# 结算累计声望点并升档
	var st: Dictionary = QuestSystem.new_state()
	var q: Dictionary = data["quests"]["royal_01"]
	st = QuestSystem.accept_quest(st, "royal_01", data, 0)["state"]
	st = QuestSystem.advance_day(st, int(q["required_days"]))
	var r := QuestSystem.resolve_quest(st, "royal_01", data, true, [100])
	assert(int(r["reputation"]["points"]) == int(q["rep_points"]))
	assert(int(r["state"]["reputation"]["royal"]["points"]) == int(q["rep_points"]))
	print("[TEST] quest reputation ok (royal points=%d)" % int(r["reputation"]["points"]))


func _test_save_shape() -> void:
	var st: Dictionary = QuestSystem.new_state()
	st = QuestSystem.accept_quest(st, "blade_01", data, 0, {"quest_factions": ["blade"]})["state"]
	var saved: Dictionary = QuestSystem.to_save(st)
	assert((saved["active_quests"] as Dictionary).has("blade_01"), "存档应记录进行中任务")
	assert((saved["completed_quests"] as Array).is_empty())
	assert((saved["reputation"] as Dictionary).has("blade"))
	saved.reputation.royal = {"tier": 0, "points": 1450}
	saved.reputation.shadow = {"tier": 3, "points": 15}
	saved.active_quests.blade_01 = {"days_left": 0}
	var restored := QuestSystem.from_save(saved, data)
	assert(restored.reputation.royal.tier == 3 and restored.reputation.shadow.tier == 3)
	assert(QuestSystem.resolve_quest(restored, "blade_01", data, true).success, "旧档可结算已接受的任务")
	print("[TEST] quest save_shape ok")


## 任务文本（P1 B8）：标题/描述来自 stringliteral 映射；缺失显示「文本未导出」而不是 qid。
func _test_text() -> void:
	var qs: Dictionary = data["quests"]
	var with_title := 0
	var missing: Array = []
	for qid: String in qs.keys():
		var q: Dictionary = qs[qid]
		var t := QuestSystem.quest_title(q)
		var translated := QuestSystem.localized_quest(q)
		assert(QuestSystem.quest_title(translated) == q.title_zh and not q.title_zh.is_empty())
		assert(QuestSystem.quest_description(translated) == q.description_zh and not q.description_zh.is_empty())
		assert(t != qid, "%s 的标题不能是 id" % qid)
		if q.get("title") == null:
			missing.append(qid)
			assert(t == QuestSystem.TEXT_MISSING, "%s 缺文本应显示 %s" % [qid, QuestSystem.TEXT_MISSING])
		else:
			with_title += 1
	assert(with_title >= 85, "至少 85/87 有标题，实际 %d" % with_title)
	assert(missing.size() <= 2, "缺文本任务应 ≤2 个，实际 %s" % str(missing))
	# 代表任务（与 SWF 54141.txt 的四个代表任务名逐字一致）
	assert(QuestSystem.quest_title(qs["blade_01"]) == "Glory Of The Blades")
	assert(QuestSystem.quest_title(qs["golden_13"]) == "The Larcenist")
	assert(QuestSystem.quest_title(qs["royal_06"]) == "One Step Too Late")
	assert(QuestSystem.quest_title(qs["shadow_13"]) == "Burning The Bush")
	# 有标题的任务必须有描述（除 shadow_12 这条 metadata 缺描述的）
	for qid: String in ["blade_01", "golden_01", "royal_01", "shadow_01"]:
		assert(QuestSystem.quest_description(qs[qid]) != QuestSystem.TEXT_MISSING,
			"%s 应有描述" % qid)
	assert(QuestSystem.quest_description(qs["shadow_12"]) == QuestSystem.TEXT_MISSING,
		"shadow_12 的描述在 metadata 中缺失")
	# 截断不越界
	assert(QuestSystem.short_title(qs["blade_27"], 8).length() <= 8)
	assert(QuestSystem.has_text(qs["blade_01"]))
	assert(not QuestSystem.has_text(qs["blade_14"]))
	var fallback := QuestSystem.localized_quest({"title_zh": " ", "title": "Title", "description": "Description"})
	assert(QuestSystem.quest_title(fallback) == "Title" and QuestSystem.quest_description(fallback) == "Description")
	assert((data.get("quest_text_map", {}) as Dictionary).has("_confidence"),
		"应记录文本映射置信度")
	print("[TEST] quest text ok (%d/87 有标题, 缺失 %s)" % [with_title, str(missing)])
