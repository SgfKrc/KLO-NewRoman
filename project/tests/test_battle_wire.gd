extends SceneTree
## 战斗接线 headless 测试（A1 战斗接结算 / A2 难度系统）：
##   godot --headless --path <project> --script res://tests/test_battle_wire.gd
##
## 覆盖：
##   1. 难度存取（0/1/2、越界夹取、缺字段按 Normal）；
##   2. 六个来源的战斗上下文结构（来源/返回场景/敌方编成/玩家编成/meta 回写字段）；
##   3. 难度缩放生效（同一 seed 下 Hard/Insane 严格符合 UnitStats.apply_difficulty，玩家侧不变）；
##   4. 各来源结算回写：任务 / 围城 / 联赛 / 地下城 / Battlethon（胜与负两条分支 + 存档字段）；
##   5. 真实战斗场景：battle.tscn 读上下文装配 1v1，战斗结束后经 GameState 回写存档。
##
## 说明：与 test_battle_flow 一样，本测试会写 user://savegame.json（结算路径本身要求落盘）。

const QuestSystem := preload("res://scripts/systems/quest_system.gd")
const SiegeSystem := preload("res://scripts/systems/siege_system.gd")
const LeagueSystem := preload("res://scripts/systems/league_system.gd")
const DungeonSystem := preload("res://scripts/systems/dungeon_system.gd")
const BattlethonSystem := preload("res://scripts/systems/battlethon_system.gd")
const UnitStats := preload("res://scripts/systems/unit_stats.gd")
const EndGameSystem := preload("res://scripts/systems/end_game_system.gd")

var gs                       # GameState autoload
var save                     # SaveSystem autoload
var _checks := 0
var _failed := 0


func _initialize() -> void:
	gs = root.get_node("GameState")
	save = root.get_node("SaveSystem")
	_run()


func _run() -> void:
	# autoload 在 --script 模式下要等第一帧后才真正进入场景树
	await process_frame
	_test_difficulty()
	_test_contexts()
	_test_difficulty_scaling()
	_test_quest_writeback()
	_test_siege_writeback()
	_test_league_writeback()
	_test_dungeon_writeback()
	await _test_battlethon_writeback()
	_test_scene_wiring()
	await _test_real_battle_scene()
	if _failed > 0:
		print("[TEST] battle_wire FAIL (%d/%d)" % [_failed, _checks])
		quit(1)
		return
	print("[TEST] battle_wire ALL PASS (%d checks)" % _checks)
	quit()


# ── 工具 ──────────────────────────────────────────────────

func _ok(cond: bool, msg: String = "") -> void:
	_checks += 1
	if not cond:
		_failed += 1
		push_error("[battle_wire] FAIL: " + msg)


func _json(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _reset_save() -> void:
	save.data = save._default_data()
	save.data["difficulty"] = 0
	gs.battle_context = {}
	gs.last_battle_result = {}


# ── 1. 难度（A2）──────────────────────────────────────────

func _test_difficulty() -> void:
	_reset_save()
	_ok(gs.difficulty_index() == 0, "默认难度应为 Normal(0)")
	_ok(gs.difficulty_name() == "Normal", "难度名应为 Normal")
	gs.set_difficulty(2)
	_ok(gs.difficulty_index() == 2 and gs.difficulty_name() == "Insane", "应写入 Insane(2)")
	_ok(gs.difficulty_zh() == "疯狂", "中文名应为 疯狂")
	gs.set_difficulty(-5)
	_ok(gs.difficulty_index() == 0, "负数应夹到 0")
	gs.set_difficulty(99)
	_ok(gs.difficulty_index() == 2, "越界应夹到 2")
	save.data.erase("difficulty")
	_ok(gs.difficulty_index() == 0, "存档缺 difficulty 字段时应按 Normal")
	# 终局评分侧读取（写档即生效，无需改 end_game.gd）
	save.data["difficulty"] = 2
	_ok(EndGameSystem.difficulty_index_from_save(save.data, _json("res://data/end_game.json")) == 2,
		"终局评分应读到存档难度 2")
	print("[TEST] difficulty ok")


# ── 2. 上下文结构（A1）────────────────────────────────────

func _test_contexts() -> void:
	_reset_save()
	save.data["day"] = 10
	save.data["player_unit"] = {"unit_id": "archer", "level": 2, "tier": 1}
	# 任务：敌方编成来自 quests.json（royal_01 = 5 体 / 阵型 1）
	var cq: Dictionary = gs.build_battle_context("quest", {"qid": "royal_01", "seed": 7})
	_ok(String(cq["source"]) == "quest", "source 应为 quest")
	_ok(String(cq["return_scene"]) == "res://scenes/quest.tscn", "任务应回任务界面")
	_ok(int(cq["difficulty"]) == 0 and String(cq["difficulty_name"]) == "Normal", "上下文应带难度")
	_ok((cq["enemies"] as Array).size() == 5, "royal_01 应有 5 体敌军，实际 %d" % (cq["enemies"] as Array).size())
	_ok(String((cq["meta"] as Dictionary).get("qid", "")) == "royal_01", "meta 应保留 qid 供回写")
	_ok((cq["allies"] as Array).size() == 1, "存档 player_unit 应产生 1 体我方，实际 %d" % (cq["allies"] as Array).size())
	var first: Array = gs.ally_units()[0].four
	for repeat in 5:
		_ok(gs.ally_units()[0].four == first, "重复刷新编队不应随机改变属性")
	save.data.player_unit.stats = {"strength": 12, "stamina": 8, "intelligence": 4, "agility": 7}
	_ok(gs.ally_units()[0].four == [12.0, 8.0, 4.0, 7.0], "编队应沿用训练场的四维")
	save.data["recruitment_roster"] = [
		{"unit_id": "warrior", "class_id": 3, "tier": 1, "level": 2,
			"stats": {"str": 6.0, "sta": 7.0, "int": 2.0, "agi": 5.0}},
		{"unit_id": "archer", "class_id": 10, "tier": 1, "level": 1,
			"stats": {"str": 4.0, "sta": 5.0, "int": 6.0, "agi": 5.0}},
	]
	var cr: Dictionary = gs.build_battle_context("quest", {"qid": "royal_01", "seed": 7})
	_ok((cr["allies"] as Array).size() == 3, "招募的两位伙伴和原有角色应一起上阵")
	_ok(cr.allies[2].four == [12.0, 8.0, 4.0, 7.0], "原有角色应保留训练进度")
	var w: Dictionary = (cr["allies"] as Array)[0]
	_ok(String(w["unit_id"]) == "warrior" and int(w["class_type"]) == 1, "编队条目应保留 unit_id/class_type")
	var expected := UnitStats.compute("warrior", 6.0, 7.0, 2.0, 5.0)
	_ok(is_equal_approx(float(w["stats"]["max_hp"]), float(expected["max_hp"])), "编队 stats 应走四维公式")
	save.data.erase("recruitment_roster")
	for e: Dictionary in cq["enemies"]:
		_ok(float((e["stats"] as Dictionary).get("max_hp", 0.0)) > 0.0, "敌军应有 max_hp")
		_ok(int(e.get("class_type", -1)) >= 0, "敌军应映射到 ClassType")
	# 其余来源：都应有编成、返回场景与 meta 键
	var cases := [
		["siege", {"pid": "village_01"}, "res://scenes/siege.tscn", "pid", "village_01"],
		["league", {"league_id": "village", "match_no": 1}, "res://scenes/league.tscn", "match_no", 1],
		["dungeon", {"dungeon_id": "dungeon1", "room": 1}, "res://scenes/dungeon.tscn", "dungeon_id", "dungeon1"],
		["battlethon", {"match_no": 1}, "res://scenes/battlethon.tscn", "match_no", 1],
	]
	for c: Array in cases:
		var src := String(c[0])
		var ctx: Dictionary = gs.build_battle_context(src, (c[1] as Dictionary).duplicate(true))
		_ok(not (ctx["enemies"] as Array).is_empty(), "%s 上下文应有敌军" % src)
		_ok(not (ctx["allies"] as Array).is_empty(), "%s 上下文应我方编成" % src)
		_ok(String(ctx["return_scene"]) == String(c[2]), "%s 返回场景错误" % src)
		_ok((ctx["meta"] as Dictionary).has(String(c[3])), "%s meta 缺 %s" % [src, c[3]])
	# 训练场：固定 5v5 示范编成（旧行为）
	var ct: Dictionary = gs.build_battle_context("training", {})
	_ok((ct["allies"] as Array).size() == 5 and (ct["enemies"] as Array).size() == 5, "训练场应为 5v5 示范编成")
	print("[TEST] contexts ok")


# ── 3. 难度缩放生效（A2）──────────────────────────────────

func _test_difficulty_scaling() -> void:
	_reset_save()
	# 固定我方（避免 UnitGenerator 的随机四维干扰对比），只观察敌方缩放
	var fixed_allies := [{
		"unit_id": "archer", "name": "Archer", "class_type": 3,
		"stats": UnitStats.compute("archer", 20.0, 20.0, 10.0, 15.0),
		"four": [20.0, 20.0, 10.0, 15.0], "level": 1,
	}]
	var easy: Dictionary = gs.build_battle_context("quest",
		{"qid": "royal_01", "difficulty": 0, "seed": 123, "allies": fixed_allies})
	var hard: Dictionary = gs.build_battle_context("quest",
		{"qid": "royal_01", "difficulty": 1, "seed": 123, "allies": fixed_allies})
	var insane: Dictionary = gs.build_battle_context("quest",
		{"qid": "royal_01", "difficulty": 2, "seed": 123, "allies": fixed_allies})
	var n := (easy["enemies"] as Array).size()
	_ok(n == 5 and (hard["enemies"] as Array).size() == 5, "同 seed 编成数量应一致")
	for i in n:
		var a: Dictionary = easy["enemies"][i]["stats"]
		var b: Dictionary = hard["enemies"][i]["stats"]
		var c: Dictionary = insane["enemies"][i]["stats"]
		# Hard：HP×1.2+15 / P_Atk×1.1 / P_Def×1.2+2（docs/stat-formula §4）
		_ok(is_equal_approx(float(b["max_hp"]), float(a["max_hp"]) * 1.2 + 15.0), "Hard max_hp 缩放")
		_ok(is_equal_approx(float(b["p_atk"]), float(a["p_atk"]) * 1.1), "Hard p_atk 缩放")
		_ok(is_equal_approx(float(b["p_def"]), float(a["p_def"]) * 1.2 + 2.0), "Hard p_def 缩放")
		# Insane：HP×1.3+30 / P_Atk×1.2 / P_Def×1.2+6
		_ok(is_equal_approx(float(c["max_hp"]), float(a["max_hp"]) * 1.3 + 30.0), "Insane max_hp 缩放")
		_ok(is_equal_approx(float(c["p_atk"]), float(a["p_atk"]) * 1.2), "Insane p_atk 缩放")
		_ok(is_equal_approx(float(c["p_def"]), float(a["p_def"]) * 1.2 + 6.0), "Insane p_def 缩放")
	# 玩家侧不吃难度缩放；存档难度作为缺省值
	var ally_hp := float(easy["allies"][0]["stats"]["max_hp"])
	_ok(is_equal_approx(float(insane["allies"][0]["stats"]["max_hp"]), ally_hp), "玩家侧不应受难度缩放")
	save.data["difficulty"] = 2
	var from_save: Dictionary = gs.build_battle_context("quest",
		{"qid": "royal_01", "seed": 123, "allies": fixed_allies})
	_ok(int(from_save["difficulty"]) == 2, "上下文应读存档难度")
	_ok(is_equal_approx(float(from_save["enemies"][0]["stats"]["max_hp"]),
		float(insane["enemies"][0]["stats"]["max_hp"])), "存档 Insane 应与显式 Insane 一致")
	print("[TEST] difficulty scaling ok")


# ── 4. 各来源结算回写（A1）────────────────────────────────

func _test_quest_writeback() -> void:
	_reset_save()
	var data := _json("res://data/quests.json")
	var st := QuestSystem.new_state()
	st = QuestSystem.accept_quest(st, "royal_01", data, 1)["state"]
	st["active"]["royal_01"]["days_left"] = 0
	save.data["quests"] = QuestSystem.to_save(st)
	var before := int(save.data["gold"])
	gs.battle_context = gs.build_battle_context("quest", {"qid": "royal_01", "seed": 5})
	var r: Dictionary = gs.apply_battle_result(true)
	var q: Dictionary = data["quests"]["royal_01"]
	_ok(String(r["source"]) == "quest" and bool(r["win"]), "任务结算来源/胜负")
	_ok(int(r["rewards"]["gold"]) == int(q["gold"]), "任务奖励应为数据里的 gold")
	_ok(int(save.data["gold"]) == before + int(q["gold"]), "任务胜利应加金币")
	var saved: Dictionary = save.data["quests"]
	_ok((saved["completed_quests"] as Array).has("royal_01"), "胜利后应记完成")
	_ok(not (saved["active_quests"] as Dictionary).has("royal_01"), "结算后应从进行中移除")
	_ok(int(saved["total_story"]["royal"]) == 1, "故事任务计数应 +1")
	_ok(gs.last_battle_result.has("note"), "应记录结算摘要")
	_ok((gs.battle_context as Dictionary).is_empty(), "结算后应清空战斗上下文")

	# 失败分支：不记完成、不发奖励
	var st2 := QuestSystem.new_state()
	st2 = QuestSystem.accept_quest(st2, "royal_02", data, 1)["state"]
	st2["active"]["royal_02"]["days_left"] = 0
	save.data["quests"] = QuestSystem.to_save(st2)
	var gold2 := int(save.data["gold"])
	gs.battle_context = gs.build_battle_context("quest", {"qid": "royal_02", "seed": 5})
	var r2: Dictionary = gs.apply_battle_result(false)
	_ok(not bool(r2["win"]) and int(r2["rewards"]["gold"]) == 0, "任务失败不应发奖励")
	_ok(int(save.data["gold"]) == gold2, "任务失败金币不变")
	_ok(not (save.data["quests"]["completed_quests"] as Array).has("royal_02"), "失败不应记完成")
	print("[TEST] quest writeback ok")


func _test_siege_writeback() -> void:
	_reset_save()
	save.data["day"] = 10
	var st := SiegeSystem.new_point_state()
	st["state"] = "SIEGE"
	st["siege_started_day"] = 2
	st["siege_end_day"] = 5
	save.data["siege_points"] = {"village_01": st}
	gs.battle_context = gs.build_battle_context("siege", {"pid": "village_01"})
	var r: Dictionary = gs.apply_battle_result(true)
	var pts: Dictionary = save.data["siege_points"]
	_ok(String(r["source"]) == "siege" and bool(r["win"]), "围城结算来源/胜负")
	_ok(bool(pts["village_01"]["captured"]), "胜利应攻占")
	_ok(String(pts["village_01"]["state"]) == "SIEGED", "胜利后状态应为 SIEGED")
	_ok(int(r.rewards.gold) == 500, "乡镇战利品应计入战报")
	var after_win := int(save.data.gold)
	save.data.siege_points["village_01"] = st
	gs.battle_context = gs.build_battle_context("siege", {"pid": "village_01"})
	gs.apply_battle_result(true)
	_ok(int(save.data.gold) == after_win, "旧战绩不能为已解放领地重复发放战利品")
	# 失败：回到 AVAILABLE
	_reset_save()
	save.data["day"] = 10
	var before_loss := int(save.data.gold)
	var st2 := SiegeSystem.new_point_state()
	st2["state"] = "SIEGE"
	st2["siege_end_day"] = 5
	save.data["siege_points"] = {"village_01": st2}
	gs.battle_context = gs.build_battle_context("siege", {"pid": "village_01"})
	gs.apply_battle_result(false)
	var pts2: Dictionary = save.data["siege_points"]
	_ok(not bool(pts2["village_01"]["captured"]), "失败不应攻占")
	_ok(String(pts2["village_01"]["state"]) == "AVAILABLE", "失败后应回到 AVAILABLE")
	_ok(int(save.data.gold) == before_loss and save.data.locations.is_empty(), "失败不发战利品、不解放领地")
	print("[TEST] siege writeback ok")


func _test_league_writeback() -> void:
	_reset_save()
	var data := _json("res://data/league.json")
	save.data["league"] = LeagueSystem.new_season(0, data)
	var before := int(save.data["gold"])
	var bonus := int((data["leagues"]["village"] as Dictionary)["bonus_for_win_gold"])
	gs.battle_context = gs.build_battle_context("league", {"league_id": "village", "match_no": 1})
	var early: Dictionary = gs.apply_battle_result(true)
	_ok(early.note.contains("赛日未到") and save.data.gold == before and save.data.league.current_match == 0, "未到期不能结算或发奖")
	save.data.league = LeagueSystem.advance_day(save.data.league, data, 14)
	gs.battle_context = gs.build_battle_context("league", {"league_id": "village", "match_no": 1})
	var r: Dictionary = gs.apply_battle_result(true)
	var sv: Dictionary = save.data["league"]
	_ok(String(r["source"]) == "league" and bool(r["win"]), "联赛结算来源/胜负")
	_ok(int(sv["current_match"]) == 1 and int(sv["win"]) == 1, "胜利应 +1 场 +1 胜")
	_ok(int(save.data["gold"]) == before + bonus, "联赛胜利应发 %d 金" % bonus)
	# 失败：场次 +1、负场 +1、金币不变
	save.data.league = LeagueSystem.advance_day(save.data.league, data, 28)
	gs.battle_context = gs.build_battle_context("league", {"league_id": "village", "match_no": 2})
	gs.apply_battle_result(false)
	var sv2: Dictionary = save.data["league"]
	_ok(sv2.match_results == ["win", "loss"], "正式写回保留逐场胜负")
	_ok(int(sv2["current_match"]) == 2 and int(sv2["loss"]) == 1, "失败应 +1 场 +1 负")
	_ok(int(save.data["gold"]) == before + bonus, "联赛失败不加金币")
	print("[TEST] league writeback ok")


func _test_dungeon_writeback() -> void:
	_reset_save()
	var data := _json("res://data/dungeon.json")
	var st := DungeonSystem.new_state()
	st["progress"]["dungeon1"] = 0
	save.data["dungeon"] = DungeonSystem.to_save(st, data)
	gs.battle_context = gs.build_battle_context("dungeon", {"dungeon_id": "dungeon1", "room": 1})
	var r: Dictionary = gs.apply_battle_result(true)
	var sv := DungeonSystem.from_save(save.data["dungeon"], data)
	_ok(String(r["source"]) == "dungeon" and bool(r["win"]), "地下城结算来源/胜负")
	_ok(DungeonSystem.progress_of(sv, "dungeon1") == 1, "胜利后房间进度应为 1")
	_ok(int(save.data.get("PlayerExploreDungeon", -1)) == 1, "应写 PlayerExploreDungeon=1（原版唯一落账）")
	# 失败：进度不变；标志写 0
	var st2 := DungeonSystem.new_state()
	st2["progress"]["dungeon1"] = 1
	save.data["dungeon"] = DungeonSystem.to_save(st2, data)
	gs.battle_context = gs.build_battle_context("dungeon", {"dungeon_id": "dungeon1", "room": 2})
	gs.apply_battle_result(false)
	var sv2 := DungeonSystem.from_save(save.data["dungeon"], data)
	_ok(DungeonSystem.progress_of(sv2, "dungeon1") == 1, "失败进度不变")
	_ok(int(save.data.get("PlayerExploreDungeon", -1)) == 0, "失败应写 PlayerExploreDungeon=0")
	for room in [2, 3]:
		gs.battle_context = gs.build_battle_context("dungeon", {"dungeon_id": "dungeon1", "room": room})
		r = gs.apply_battle_result(true)
	_ok(r.note.contains("混沌洞窟") and not r.note.contains("PlayerExploreDungeon"), "通关战报使用本层中文名")
	print("[TEST] dungeon writeback ok")


func _test_battlethon_writeback() -> void:
	_reset_save()
	var data := _json("res://data/battlethon.json")
	save.data["battlethon"] = BattlethonSystem.new_state()
	var before := int(save.data["gold"])
	gs.battle_context = gs.build_battle_context("battlethon", {"match_no": 1})
	gs.apply_battle_result(true)
	var sv := BattlethonSystem.from_save(save.data["battlethon"], data)
	_ok(int(sv["streak"]) == 1, "胜利后连胜应为 1")
	_ok(int(sv["banked_gold"]) == int(BattlethonSystem.reward_for(1, data)["gold"]), "应按连胜记账")
	_ok(int(save.data["gold"]) == before, "竞技场胜利只记账，不直接发金（回面板领取）")
	# 失败：连胜清零、会话结束（to_save 不含 finished → 面板需从 back_from 还原，见 battlethon.gd）
	gs.battle_context = gs.build_battle_context("battlethon", {"match_no": 2})
	gs.apply_battle_result(false)
	var sv2 := BattlethonSystem.from_save(save.data["battlethon"], data)
	_ok(int(sv2["streak"]) == 0 and bool(sv2["back_from"]), "失败应清连胜并记 back_from")
	var packed = load("res://scenes/battlethon.tscn")
	_ok(packed != null, "battlethon.tscn 应可加载")
	if packed != null:
		var inst = packed.instantiate()
		root.add_child(inst)
		await process_frame
		_ok(bool(inst._state.get("finished", false)), "重进面板应视为本次会话已结束（需重新入场）")
		inst.queue_free()
		await process_frame
	print("[TEST] battlethon writeback ok")


# ── 5. 场景接线（按钮 → 上下文 / 主菜单难度卡）────────────────

func _test_scene_wiring() -> void:
	# 任务：到期任务行出现「出战」按钮（不再直接 resolve），回调绑定 qid
	_reset_save()
	var qdata := _json("res://data/quests.json")
	var st := QuestSystem.new_state()
	st = QuestSystem.accept_quest(st, "royal_01", qdata, 1)["state"]
	st["active"]["royal_01"]["days_left"] = 0
	save.data["quests"] = QuestSystem.to_save(st)
	var q := _instantiate("res://scenes/quest.tscn")
	var qb := _find_named(q, "BattleButton")
	_ok(qb is Button, "任务界面应有「出战」按钮（A1：不再直接结算）")
	if qb is Button:
		var conns: Array = (qb as Button).pressed.get_connections()
		_ok(conns.size() >= 1, "任务「出战」应连接回调")
		if not conns.is_empty():
			var bound: Array = (conns[0]["callable"] as Callable).get_bound_arguments()
			_ok(bound.size() == 1 and String(bound[0]) == "royal_01", "任务「出战」应绑定 qid")
	q.queue_free()

	# 围城：SIEGE 中行的「出战」绑定 pid
	_reset_save()
	save.data["day"] = 10
	var sst := SiegeSystem.new_point_state()
	sst["state"] = "SIEGE"
	sst["siege_end_day"] = 5
	save.data["siege_points"] = {"village_01": sst}
	var s := _instantiate("res://scenes/siege.tscn")
	var sb := _find_named(s, "BattleButton")
	_ok(sb is Button, "围城界面应有「出战」按钮")
	if sb is Button:
		var sconn: Array = (sb as Button).pressed.get_connections()
		_ok(sconn.size() >= 1, "围城「出战」应连接回调")
		if not sconn.is_empty():
			var bound2: Array = (sconn[0]["callable"] as Callable).get_bound_arguments()
			_ok(bound2.size() == 1 and String(bound2[0]) == "village_01", "围城「出战」应绑定 pid")
	s.queue_free()

	# 联赛 / 地下城 / Battlethon：面板都有「进入战斗」
	_reset_save()
	save.data["league"] = LeagueSystem.new_season(0, _json("res://data/league.json"))
	var lg := _instantiate("res://scenes/league.tscn")
	_ok(_find_named(lg, "BattleButton") is Button, "联赛界面应有「进入战斗」")
	lg.queue_free()

	var dst := DungeonSystem.new_state()
	dst["progress"]["dungeon1"] = 0
	save.data["dungeon"] = DungeonSystem.to_save(dst, _json("res://data/dungeon.json"))
	var dg := _instantiate("res://scenes/dungeon.tscn")
	_ok(_find_named(dg, "BattleButton") is Button, "地下城界面应有「进入战斗」")
	dg.queue_free()

	var bt := _instantiate("res://scenes/battlethon.tscn")
	_ok(_find_named(bt, "BattleButton") is Button, "Battlethon 界面应有「进入战斗」")
	bt.queue_free()

	# 主菜单难度三卡（A2）：点 Insane 写入 SaveSystem.data.difficulty
	_reset_save()
	var mm := _instantiate("res://scenes/main_menu.tscn")
	var sel := _find_named(mm, "Difficulty2")
	_ok(sel is Button, "主菜单应有 Insane 难度按钮")
	if sel is Button:
		(sel as Button).pressed.emit()
		_ok(int(save.data["difficulty"]) == 2, "点难度按钮应写入 SaveSystem.data.difficulty")
	_ok(_find_named(mm, "StartButton") is Button, "主菜单应有开始/继续按钮")
	mm.queue_free()

	# Hub 显示当前难度
	var hub := _instantiate("res://scenes/game_hub.tscn")
	var dl := _find_named(hub, "Difficulty")
	_ok(dl is Label and String((dl as Label).text).contains("疯狂"), "Hub 应显示当前难度")
	hub.queue_free()
	print("[TEST] scene wiring ok")


func _instantiate(path: String) -> Node:
	var packed = load(path)
	_ok(packed != null, "场景应可加载：%s" % path)
	if packed == null:
		return Node.new()
	var inst = packed.instantiate()
	_ok(inst != null, "场景应可实例化：%s" % path)
	if inst != null:
		root.add_child(inst)
	return inst


func _find_named(node: Node, target: String) -> Node:
	if node == null:
		return null
	if String(node.name) == target:
		return node
	for c in node.get_children():
		var hit := _find_named(c, target)
		if hit != null:
			return hit
	return null


# ── 6. 真实战斗场景回写 ───────────────────────────────────

func _test_real_battle_scene() -> void:
	_reset_save()
	save.data["day"] = 3
	var data := _json("res://data/dungeon.json")
	var st := DungeonSystem.new_state()
	st["progress"]["dungeon1"] = 0
	save.data["dungeon"] = DungeonSystem.to_save(st, data)
	# 真实存档里的单位（招募/训练会写 units；这里用 player_unit 走同一条装配路径）
	save.data["player_unit"] = {"unit_id": "archer", "level": 3, "tier": 1}
	var ctx: Dictionary = gs.build_battle_context("dungeon", {
		"dungeon_id": "dungeon1", "room": 1, "seed": 42, "max_time": 12.0})
	# 1v1：只留一个敌人，缩短真实战斗时长（仍走 battle.tscn 全流程）
	ctx["enemies"] = [(ctx["enemies"] as Array)[0]]
	ctx["allies"] = gs.ally_units()
	gs.goto_battle_with(ctx)

	var waited := 0.0
	while waited < 35.0 and (gs.last_battle_result as Dictionary).is_empty():
		await create_timer(0.25).timeout
		waited += 0.25
	var summary: Dictionary = gs.last_battle_result
	_ok(not summary.is_empty(), "battle.tscn 应在 %.0fs 内结束并回写结算" % 35.0)
	if summary.is_empty():
		return
	_ok(String(summary.get("source", "")) == "dungeon", "真实战斗应回写 dungeon 来源")
	_ok(String((summary.get("meta", {}) as Dictionary).get("dungeon_id", "")) == "dungeon1", "回写应带 dungeon_id")
	var win := bool(summary.get("win", false))
	var sv := DungeonSystem.from_save(save.data.get("dungeon", null), data)
	var expect := 1 if win else 0
	_ok(DungeonSystem.progress_of(sv, "dungeon1") == expect,
		"真实战斗结果（win=%s）应与存档进度一致" % str(win))
	var board := _find_named(root, "ResultBoard")
	var report := _find_named(board, "Report") as Label
	var next := _find_named(board, "Continue") as Button
	_ok(report != null and not report.text.is_empty(), "战报应包含可阅读的结算说明")
	_ok(next != null, "战报应允许主动返回来源场景")
	if next != null:
		next.pressed.emit()
	var back := 0.0
	while back < 10.0 and root.get_node_or_null("Dungeon") == null:
		await create_timer(0.25).timeout
		back += 0.25
	_ok(root.get_node_or_null("Dungeon") != null, "战斗结束应回到来源场景（dungeon.tscn）")
	print("[TEST] real battle scene ok (win=%s, waited %.1fs)" % [str(win), waited])
