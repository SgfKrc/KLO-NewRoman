extends SceneTree
## 任务纯逻辑 headless 测试：
##   godot --headless --path <project> --script res://tests/test_quest.gd

const QuestSystem := preload("res://scripts/systems/quest_system.gd")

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
	print("[TEST] quest ALL PASS")
	quit()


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
	assert(all.size() == 87, "初始 87 条都应可接，实际 %d" % all.size())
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
	st = QuestSystem.accept_quest(r["state"], "golden_02", data, 5)["state"]
	st = QuestSystem.advance_day(st, int(qs["golden_02"]["required_days"]))
	var lost := QuestSystem.resolve_quest(st, "golden_02", data, false, [])
	assert(bool(lost["ok"]))
	assert(not bool(lost["success"]))
	assert(int(lost["reward"]["gold"]) == 0, "失败不应发金币")
	assert(String(QuestSystem.quest_state(lost["state"], "golden_02")) == "failed" or
		String(QuestSystem.quest_state(lost["state"], "golden_02")) == "available",
		"失败任务不应标记完成")
	print("[TEST] quest resolve ok (gold=%d kurestal=%d)" % [int(r["reward"]["gold"]), int(r["reward"]["kurestal"])])


func _test_reputation() -> void:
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
	st = QuestSystem.accept_quest(st, "blade_01", data, 0)["state"]
	var saved: Dictionary = QuestSystem.to_save(st)
	assert((saved["active_quests"] as Dictionary).has("blade_01"), "存档应记录进行中任务")
	assert((saved["completed_quests"] as Array).is_empty())
	assert((saved["reputation"] as Dictionary).has("blade"))
	print("[TEST] quest save_shape ok")


## 任务文本（P1 B8）：标题/描述来自 stringliteral 映射；缺失显示「文本未导出」而不是 qid。
func _test_text() -> void:
	var qs: Dictionary = data["quests"]
	var with_title := 0
	var missing: Array = []
	for qid: String in qs.keys():
		var q: Dictionary = qs[qid]
		var t := QuestSystem.quest_title(q)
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
	assert((data.get("quest_text_map", {}) as Dictionary).has("_confidence"),
		"应记录文本映射置信度")
	print("[TEST] quest text ok (%d/87 有标题, 缺失 %s)" % [with_title, str(missing)])
