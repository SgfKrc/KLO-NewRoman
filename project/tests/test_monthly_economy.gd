extends SceneTree

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _run() -> void:
	var save = root.get_node("SaveSystem")
	if save.has_save():
		push_error("请使用隔离的空白测试目录")
		quit(1)
		return
	root.get_node("ContentDB").load_all()
	for scene in ["game_hub", "league", "quest", "training", "recruitment", "siege"]:
		save.new_game(0)
		save.data.day = 28
		save.data.gold = 100
		save.data.kurestal = 50
		save.data.locations = {"village_02": {"liberated": true}}
		save.data.achievements_state = {"D1": {"is_achieved": true}, "D6": {"is_achieved": true}}
		save.data.battlethon = {"streak": 1, "matches": 1, "banked_gold": 200, "banked_kurestal": 1}
		var panel = load("res://scenes/%s.tscn" % scene).instantiate()
		root.add_child(panel)
		await process_frame
		match scene:
			"game_hub":
				panel._advance(1)
			"league":
				panel._advance_days(1)
			"quest":
				panel._on_accept("royal_01")
				panel._on_advance("royal_01")
			_:
				panel._on_day()
		if scene == "siege":
			_check(panel._status.text.contains("月收入 +480 金 / +3 晶"), "围城应显示领地与成就月收入")
		panel.queue_free()
		await process_frame
		_check(save.load_game(0) and save.data.day == 29, scene + " 未正确保存跨月日期")
		_check(save.data.gold == 580 and save.data.kurestal == 53 and save.data.tp == 16, scene + " 月收入不符")
		_check(preload("res://scripts/systems/day_loop_system.gd").full_tp_max(save.data) == 16, "月初领地训练点应计入显示上限")
		var arena: Dictionary = save.data.get("battlethon", {})
		_check(arena.get("streak") == 0 and arena.get("best") == 1 and arena.get("banked_gold") == 200,
			scene + " 跨月应清连胜并保留最佳与待领")
	await _defense(save)
	save.delete_slot(0)
	root.get_node("AudioBus").stop_bgm()
	await create_timer(0.15).timeout
	print("[TEST] monthly economy scenes ", "ALL PASS" if _failures == 0 else "FAILED")
	quit(0 if _failures == 0 else 1)


func _defense(save: Node) -> void:
	var game = root.get_node("GameState")
	save.new_game(0)
	save.data.locations = {"village_02": {"liberated": true}}
	save.data.settings.guides = false
	game.goto_siege()
	await scene_changed
	var button := current_scene.get_node("Defend") as Button
	_check(not button.disabled, "解放领地后本月可以防守")
	button.pressed.emit()
	current_scene.get_node("DialogLayer/Dialog/Accept").pressed.emit()
	_check(game.battle_context.source == "defense" and game.battle_context.enemies.size() == 3, "守城应使用当地编成")
	await scene_changed
	while not current_scene.has_node("ResultBoard"):
		await process_frame
	var wins := 1 if game.last_battle_result.win else 0
	current_scene.get_node("ResultBoard/Continue").pressed.emit()
	await scene_changed
	_check(current_scene.name == "Siege" and current_scene.get_node("Defend").disabled, "防守后回到围城，不能连续挑战")
	for month in 11:
		save.data.day = 29 + month * 28
		var context: Dictionary = game.build_battle_context("defense", {"pid": "village_02"})
		game.battle_context = context
		game.apply_battle_result(month != 0)
		wins += 1 if month != 0 else 0
		game.battle_context = context
		game.apply_battle_result(true)
		_check(save.load_game(0) and save.data.locations.village_02.liberated, "守城不应抹掉领地")
		var records: Dictionary = save.data.get("achievements_state", {})
		_check(records.get("C4", {}).get("is_achieved", false) == (wins >= 5), "五次防守解锁 C4")
		_check(records.get("C5", {}).get("is_achieved", false) == (wins >= 10), "十次防守解锁 C5，重复提交无效")
