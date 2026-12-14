extends SceneTree

var saves: Node
var game: Node
var failures := 0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _escape() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	root.push_input(event)
	event.pressed = false
	root.push_input(event)
	await process_frame
	await process_frame
	await process_frame


func _click(position: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.position = position
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)
	await process_frame


func _run() -> void:
	await process_frame
	saves = root.get_node("SaveSystem")
	game = root.get_node("GameState")
	root.get_node("ContentDB").load_all()
	if saves.has_save():
		push_error("请使用空的测试存档目录")
		quit(1)
		return
	saves.new_game(0)
	saves.save_game()
	game.goto_menu()
	await scene_changed
	current_scene.open_slots()
	current_scene.begin_new_game(1)
	await _click(Vector2(925, 186))
	_check(current_scene._step == "closed", "难度页关闭按钮应能收到鼠标点击")
	game.goto_hub()
	await scene_changed
	var hub := current_scene
	_check(hub.has_node("Guide"), "首次进入王座厅应出现引导")
	await _escape()
	_check(not hub.has_node("Guide"), "Esc 应先关闭新手引导")
	hub.find_child("MoreSystemsButton", true, false).pressed.emit()
	_check(hub.get_node("MorePanel").visible, "王国事务应可打开")
	await _escape()
	_check(not hub.has_node("DialogLayer") and not hub.get_node("MorePanel").visible, "Esc 关闭王国事务不能触发设置")
	hub.find_child("Nav_settings", true, false).pressed.emit()
	var settings := hub.get_node("DialogLayer/Dialog")
	settings.get_node("Speed3").pressed.emit()
	settings.get_node("bgm_volume").value = 35
	await _escape()
	_check(current_scene == hub and not hub.has_node("DialogLayer"), "设置应在王座厅内关闭")
	_check(saves.data.settings.speed == 3 and is_equal_approx(saves.data.settings.bgm_volume, 0.35), "音量和速度应写入当前槽")
	hub.find_child("Days7", true, false).pressed.emit()
	await _click(Vector2(820, 505))
	_check(saves.data.day == 1 and not hub.has_node("DialogLayer"), "点击对话框外不应触发背景按钮")
	hub.find_child("Days7", true, false).pressed.emit()
	await _escape()
	_check(saves.data.day == 1, "取消推进不改变日期")
	hub.find_child("Days7", true, false).pressed.emit()
	hub.get_node("DialogLayer/Dialog/Accept").pressed.emit()
	await process_frame
	_check(saves.data.day == 8 and saves.data.league.days_left == 7, "新档首场联赛倒计时应随日程推进")
	hub._toggle_more_panel()
	await _click(Vector2(1152, 501))
	_check(not hub.get_node("MorePanel").visible and not hub.has_node("DialogLayer"), "刷新日程后遮罩仍应拦截底层点击")
	saves.data.gold = 4000
	hub.get_node("PartyBar/PartySlots/Slot4/SlotAction").pressed.emit()
	_check(saves.data.gold == 4000, "确认前不能扣款")
	hub.get_node("DialogLayer/Dialog/Accept").pressed.emit()
	await process_frame
	_check(game.party_capacity() == 4 and saves.data.gold == 1000, "解锁编队花费应只扣除一次")
	game.goto_credits()
	await scene_changed
	await _escape()
	_check(game.current == game.State.HUB and not current_scene.has_node("Guide"), "制作组应返回原处，已读引导不再出现")
	saves.data.settings.guides = false
	game.goto_scene("res://scenes/recruitment.tscn")
	await scene_changed
	current_scene._on_place("urban")
	current_scene.get_node("BtnStart").pressed.emit()
	await _escape()
	_check(game.current == game.State.HUB, "招募页应返回王座厅")
	current_scene._advance(7)
	_check(saves.data.day == 13 and saves.data.recruitment._window_days == 7, "招募完成应停止批量推进")
	game.goto_scene("res://scenes/recruitment.tscn")
	await scene_changed
	var preview: Dictionary = current_scene._candidate_stats.duplicate()
	var price: int = current_scene._state.candidates[0].salary
	current_scene._on_recruit()
	_check(saves.data.get("recruitment_roster", []).is_empty() and saves.data.gold == 500, "余额不足时不应签约或扣款")
	saves.data.gold = price
	current_scene._on_recruit()
	_check(saves.data.gold == 0, "签约恰好扣除报价")
	_check(not preview.is_empty() and saves.data.recruitment_roster[0].stats == preview, "招募属性应与预览一致")
	await _escape()
	game.goto_scene("res://scenes/upgrade_facility.tscn")
	await scene_changed
	current_scene._open_facility_page()
	await _escape()
	_check(current_scene.has_node("StageSelect"), "设施 Esc 应退到升级选项")
	await _escape()
	_check(game.current == game.State.HUB, "升级选项 Esc 应退到王座厅")
	game.goto_scene("res://scenes/classadv.tscn")
	await scene_changed
	await _escape()
	_check(saves.data.player_unit.unit_id == "archer", "预览职业应保留新手弓箭手")
	game.goto_training()
	await scene_changed
	current_scene._on_select_type(1)
	current_scene._on_train()
	await _escape()
	current_scene._advance(2)
	_check(int(saves.data.player_unit.days_trained) == 2, "王座厅应结算训练天数")
	_check(int(saves.data.player_unit.stat_exp.stamina) > 0 or int(saves.data.player_unit.stat_exp.strength) > 0, "跨页训练应结算属性里程碑")
	game.goto_training()
	await scene_changed
	current_scene.get_node("BattleButton").pressed.emit()
	_check(game.battle_context.return_scene == "res://scenes/training.tscn", "切磋应回训练场")
	_check(game.battle_context.allies.size() == 2, "切磋应使用新手弓箭手和已签约的伙伴")
	await scene_changed
	current_scene.queue_free()
	var audio := root.get_node("AudioBus")
	audio.stop_bgm()
	for player in audio.get_children():
		player.stop()
	await create_timer(0.25).timeout
	saves.delete_slot(0)
	print("[TEST] ui_flow ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
