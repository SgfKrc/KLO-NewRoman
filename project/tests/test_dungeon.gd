extends SceneTree
## 地下城纯逻辑 headless 测试：
##   godot --headless --path <project> --script res://tests/test_dungeon.gd
## 数值全部来自反汇编 DungeonHelper.InsertData（见 data/dungeon.json 的 _source）。

const DungeonSystem := preload("res://scripts/systems/dungeon_system.gd")

var data: Dictionary = {}


func _initialize() -> void:
	_run()


func _run() -> void:
	data = _load("res://data/dungeon.json")
	assert(not data.is_empty(), "dungeon.json 缺失")
	_test_data_shape()
	_test_progress_semantics()
	_test_room_run()
	_test_locked_and_completed()
	_test_save_string()
	_test_reputation_gate()
	print("[TEST] dungeon ALL PASS")
	await _scene_smoke()
	await _test_scene_gates()
	quit()


func _test_scene_gates() -> void:
	var save = root.get_node("SaveSystem")
	save.new_game(0)
	var packed = load("res://scenes/dungeon.tscn")
	save.data.dungeon = {"progress": {"dungeon6": 2}}
	var dungeon = packed.instantiate()
	root.add_child(dungeon)
	await process_frame
	assert(dungeon._labels.title.text == "混沌洞窟")
	for index in range(2, 7):
		var id := "dungeon%d" % index
		dungeon._select(id)
		assert(dungeon._unlock.disabled and dungeon._battle.disabled)
		dungeon._on_unlock()
		dungeon._on_battle()
		dungeon._resolve(true)
		assert(dungeon._status.text.contains("需达到"))
		assert(dungeon._state.progress[id] == (2 if index == 6 else -1))
	dungeon.queue_free()
	await process_frame
	var reputation := {}
	for faction: String in ["royal", "golden", "blade", "shadow"]:
		reputation[faction] = {"tier": 0, "points": 1000}
	save.data.quests = {"reputation": reputation}
	dungeon = packed.instantiate()
	root.add_child(dungeon)
	await process_frame
	for index in range(2, 7):
		var id := "dungeon%d" % index
		dungeon._select(id)
		assert(dungeon._unlock.disabled == (index == 6))
		dungeon._on_unlock()
		assert(not dungeon._battle.disabled)
		assert(dungeon._state.progress[id] == (2 if index == 6 else 0))
	dungeon.queue_free()
	await process_frame
	print("[TEST] D2-D6 gates, migrated reputation and preserved progress PASS")


## 场景冒烟：实例化 res://scenes/dungeon.tscn，验证 _ready 里的 UI 构建与数据读取不崩溃。
func _scene_smoke() -> void:
	var packed = load("res://scenes/dungeon.tscn")
	assert(packed != null, "dungeon.tscn 加载失败")
	var inst = packed.instantiate()
	assert(inst != null, "dungeon.tscn 实例化失败")
	root.add_child(inst)
	await create_timer(1.0).timeout
	assert(inst.is_inside_tree(), "场景应立即进入场景树")
	# 交互链路：解锁 dungeon1 → 快速胜 → 进度 1（F1/F2 同一入口）
	inst._select("dungeon1")
	inst._on_unlock()
	inst._resolve(true)
	assert(int(inst._state["progress"]["dungeon1"]) == 1, "场景内胜利应把进度推进到 1")
	assert(String(inst._status.text).findn("奖励") != -1 or String(inst._status.text).findn("房间") != -1)
	inst.queue_free()
	await create_timer(0.1).timeout
	print("[TEST] dungeon scene PASS")


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _test_data_shape() -> void:
	var ids: Array = data["dungeon_ids"]
	assert(ids.size() == 7, "应有 7 层地下城，实际 %d" % ids.size())
	# 反汇编 InsertData 的 difficulty / roomNumber / battleSceneBackground
	var expect := {
		"dungeon1": [3, 3, "QuestCave"],
		"dungeon2": [3, 4, "QuestJungle"],
		"dungeon3": [4, 4, "QuestJungle"],
		"dungeon4": [5, 5, "QuestCave"],
		"dungeon5": [5, 5, "SiegeCity"],
		"dungeon6": [5, 5, "QuestCave"],
		"dungeon7": [5, 6, "Catacombs"],
	}
	var titles := {
		"dungeon1": "Chaos Caverns",
		"dungeon3": "Storm Legion",
		"dungeon6": "Dweller's Torment",
		"dungeon7": "Truth And Dare",
	}
	for id: String in ids:
		var d: Dictionary = data["dungeons"][id]
		var e: Array = expect[id]
		assert(int(d["difficulty"]) == int(e[0]), "%s difficulty 应为 %d" % [id, e[0]])
		assert(int(d["room_number"]) == int(e[1]), "%s room_number 应为 %d" % [id, e[1]])
		assert(String(d["battle_scene_background_name"]) == String(e[2]), "%s 背景应为 %s" % [id, e[2]])
		assert((d["match_descs"] as Array).size() == int(e[1]), "%s 逐场文案数应等于房间数" % id)
		assert(not String(d["boss_desc"]).is_empty(), "%s 应有 boss" % id)
		assert(not String(d["boss_defeat_speech"]).is_empty(), "%s 应有 boss 战败台词" % id)
	for id: String in titles.keys():
		assert(String(data["dungeons"][id]["title"]) == String(titles[id]),
			"%s 标题应为 %s（与 achievements.json D1/D3/D6/D7 交叉一致）" % [id, titles[id]])
	# 成就号：achievements.json 里只有 D1/D3/D6/D7 四条；但 stringliteral 里 7 层各有一条
	# “Complete the X dungeon.” 文案 → 文案全部登记，缺失的编码保持 null（不按序号臆造）。
	assert(String(data["dungeons"]["dungeon1"]["achievement_code"]) == "D1")
	assert(data["dungeons"]["dungeon2"]["achievement_code"] == null, "D2 编码未导出 → null")
	assert(String(data["dungeons"]["dungeon7"]["achievement_code"]) == "D7")
	for id: String in ids:
		assert(not String(data["dungeons"][id].get("achievement_text", "")).is_empty(),
			"%s 应有成就文案（stringliteral）" % id)
	assert(String(data["dungeons"]["dungeon2"]["achievement_text"]) == "Complete the Misty Shroud dungeon.")
	# 奖励：本轮反汇编确认原版就没有地下城奖励（无 GenerateBattleResultDungeon、
	# ActivateReport 对 BattleType.Dungeon 直接 return、只写 PlayerExploreDungeon 标志）
	var br: Dictionary = data["battle_result"]
	assert(br["reward"] == null, "奖励必须留 null（原版没有）")
	assert(bool(br["reward_missing"]))
	assert((br["evidence"] as Array).size() >= 3, "奖励结论需三条独立证据支撑")
	assert(String(br["result_flag"]["key"]) == "PlayerExploreDungeon")
	assert(int(br["result_flag"]["values"]["victory"]) == 1 and int(br["result_flag"]["values"]["defeat"]) == 0)
	print("[TEST] dungeon data_shape ok (7 层 / 32 房间 / 7 条成就文案 / 奖励=原版无)")


func _test_progress_semantics() -> void:
	var st: Dictionary = DungeonSystem.new_state()
	for id: String in DungeonSystem.IDS:
		assert(DungeonSystem.progress_of(st, id) == -1, "新档全部 -1（未解锁）")
		assert(not DungeonSystem.is_unlocked(st, id))
		assert(not DungeonSystem.is_available(st, id, data))
	# 解锁 → 0
	var u := DungeonSystem.unlock(st, "dungeon1", data)
	assert(bool(u["ok"]) and bool(u["changed"]))
	st = u["state"]
	assert(DungeonSystem.progress_of(st, "dungeon1") == 0)
	assert(DungeonSystem.is_available(st, "dungeon1", data), "解锁 + 未打完 → 可用")
	assert(not DungeonSystem.is_completed(st, "dungeon1", data))
	print("[TEST] dungeon progress_semantics ok (-1 锁定 / 0 已解锁)")


func _test_room_run() -> void:
	var st: Dictionary = DungeonSystem.unlock(DungeonSystem.new_state(), "dungeon1", data)["state"]
	# dungeon1: 3 个房间
	var r1 := DungeonSystem.resolve_room(st, "dungeon1", true, data)
	assert(bool(r1["ok"]) and int(r1["progress"]) == 1)
	assert(not bool(r1["completed"]))
	assert(bool(r1["reward_missing"]), "原版无地下城奖励 → 必须显式标记")
	assert((r1["reward"] as Dictionary).is_empty(), "奖励不得发放任何数值")
	# 原版唯一的结果落账：PlayerPrefs.SetInt("PlayerExploreDungeon", isVictory)
	var flag: Dictionary = r1["result_flag"]
	assert(String(flag["key"]) == "PlayerExploreDungeon")
	assert(int(flag["value"]) == 1, "胜利应写 1")
	st = r1["state"]
	# 失败不推进（原版无惩罚证据），但结果标志位写 0
	var lose := DungeonSystem.resolve_room(st, "dungeon1", false, data)
	assert(bool(lose["ok"]) and int(lose["progress"]) == 1, "失败不改变进度")
	assert(int(lose["result_flag"]["value"]) == 0, "失败应写 0")
	# 打完第 2、3 房间
	st = DungeonSystem.resolve_room(st, "dungeon1", true, data)["state"]
	var last := DungeonSystem.resolve_room(st, "dungeon1", true, data)
	assert(int(last["progress"]) == 3)
	assert(bool(last["completed"]), "progress == room_number → 通关")
	assert(bool(last["just_completed"]))
	st = last["state"]
	assert(DungeonSystem.is_completed(st, "dungeon1", data))
	assert(not DungeonSystem.is_available(st, "dungeon1", data), "通关后不可再打")
	var again := DungeonSystem.resolve_room(st, "dungeon1", true, data)
	assert(not bool(again["ok"]) and String(again["reason"]) == "already_completed")
	assert(DungeonSystem.completed_count(st, data) == 1)
	# 逐场文案按进度取
	for id: String in data.dungeon_ids:
		var info := DungeonSystem.info_of(data, id)
		for field: String in ["title", "dungeon_desc", "boss_desc", "boss_defeat_speech"]:
			assert(DungeonSystem.text(info, field) == info[field + "_zh"] and not info[field].is_empty())
		for room in int(info.room_number):
			assert(DungeonSystem.match_desc(data, id, room + 1) == info.match_descs_zh[room])
			assert(not info.match_descs_zh[room].is_empty() and not info.match_descs[room].is_empty())
	var fallback := data.duplicate(true)
	fallback.dungeons.dungeon1.match_descs_zh[0] = null
	assert(DungeonSystem.match_desc(fallback, "dungeon1", 1) == data.dungeons.dungeon1.match_descs[0])
	assert(DungeonSystem.text({"title_zh": "  ", "title": "Original"}, "title") == "Original")
	print("[TEST] dungeon room_run ok (dungeon1 3 房间通关)")


func _test_locked_and_completed() -> void:
	var st: Dictionary = DungeonSystem.new_state()
	var r := DungeonSystem.resolve_room(st, "dungeon6", true, data)
	assert(not bool(r["ok"]) and String(r["reason"]) == "dungeon_locked", "未解锁不能打")
	# dungeon7: 6 房间，全部完成
	st = DungeonSystem.unlock(st, "dungeon7", data)["state"]
	for i in 6:
		st = DungeonSystem.resolve_room(st, "dungeon7", true, data)["state"]
	assert(DungeonSystem.progress_of(st, "dungeon7") == 6)
	assert(DungeonSystem.is_completed(st, "dungeon7", data))
	assert(DungeonSystem.completed_count(st, data) == 1)
	print("[TEST] dungeon locked_and_completed ok")


func _test_save_string() -> void:
	var st: Dictionary = DungeonSystem.new_state()
	var s: String = DungeonSystem.save_string(st, data)
	assert(s == "Dungeon1;-1|Dungeon2;-1|Dungeon3;-1|Dungeon4;-1|Dungeon5;-1|Dungeon6;-1|Dungeon7;-1",
		"存档串必须与 save_schema 样本一致，实际 %s" % s)
	# 与真实样本逐字对比
	var sample: String = String(data["progress_semantics"]["save_format"])
	assert(s == sample, "应等于 data 里记录的样本串")
	# 回读 + 往返
	var back: Dictionary = DungeonSystem.parse_save_string("Dungeon1;3|Dungeon2;0|Dungeon7;-1", data)
	assert(DungeonSystem.progress_of(back, "dungeon1") == 3)
	assert(DungeonSystem.progress_of(back, "dungeon2") == 0)
	assert(DungeonSystem.progress_of(back, "dungeon7") == -1)
	assert(DungeonSystem.progress_of(back, "dungeon3") == -1)
	var round: String = DungeonSystem.save_string(back, data)
	assert(round == "Dungeon1;3|Dungeon2;0|Dungeon3;-1|Dungeon4;-1|Dungeon5;-1|Dungeon6;-1|Dungeon7;-1")
	# from_save 接受 Dictionary 与 String 两种形态
	var a: Dictionary = DungeonSystem.from_save(DungeonSystem.to_save(back, data), data)
	assert(DungeonSystem.progress_of(a, "dungeon1") == 3)
	var b: Dictionary = DungeonSystem.from_save("Dungeon2;1", data)
	assert(DungeonSystem.progress_of(b, "dungeon2") == 1)
	print("[TEST] dungeon save_string ok (%s)" % s)


func _test_reputation_gate() -> void:
	var state := DungeonSystem.new_state()
	var tiers := {"royal": 3, "golden": 3, "blade": 3, "shadow": 3}
	for index in range(2, 7):
		var id := "dungeon%d" % index
		assert(not DungeonSystem.unlock(state, id, data).ok)
		assert(DungeonSystem.unlock(state, id, data, tiers).ok)
		state.progress[id] = 2
		assert(not DungeonSystem.is_available(state, id, data))
		assert(DungeonSystem.is_available(state, id, data, tiers))
		assert(DungeonSystem.unlock(state, id, data, tiers).state.progress[id] == 2)
	# dungeon6: golden=3 / blade=3 / royal=-1(Null) / shadow=3（反汇编 QuestReputations.Init 参数）
	var req: Dictionary = data["dungeons"]["dungeon6"]["quest_requirement"]
	assert(int(req["golden"]) == 3 and int(req["blade"]) == 3 and int(req["royal"]) == -1 and int(req["shadow"]) == 3)
	var low := DungeonSystem.reputation_ok(data, "dungeon6", {"golden": 0, "blade": 0, "royal": 0, "shadow": 0})
	assert(not bool(low["ok"]), "声望不够应被拒")
	assert((low["blocked"] as Array).size() == 3, "royal 是 Null 不算门槛，应只有 3 条被拒")
	var high := DungeonSystem.reputation_ok(data, "dungeon6", {"golden": 3, "blade": 3, "royal": -1, "shadow": 3})
	assert(bool(high["ok"]), "全达标应通过")
	# dungeon1 全 Null（-1）→ 无门槛
	var d1 := DungeonSystem.reputation_ok(data, "dungeon1", {"golden": -1, "blade": -1, "royal": -1, "shadow": -1})
	assert(bool(d1["ok"]))
	# dungeon2: 只对 shadow 有 Friendly(1) 要求
	var d2req: Dictionary = data["dungeons"]["dungeon2"]["quest_requirement"]
	assert(int(d2req["shadow"]) == 1 and int(d2req["golden"]) == -1)
	print("[TEST] dungeon reputation_gate ok (dungeon6 需 golden/blade/shadow Honoured)")
