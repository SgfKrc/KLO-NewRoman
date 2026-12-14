extends SceneTree

const League := preload("res://scripts/systems/league_system.gd")
const Ending := preload("res://scripts/systems/end_game_system.gd")
const Days := preload("res://scripts/systems/day_loop_system.gd")

var saves: Node
var game: Node
var data: Dictionary
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _run() -> void:
	saves = root.get_node("SaveSystem")
	game = root.get_node("GameState")
	root.get_node("ContentDB").load_all()
	if saves.has_save():
		push_error("联赛流程测试需要独立空存档目录")
		quit(1)
		return
	data = JSON.parse_string(FileAccess.get_file_as_string("res://data/league.json"))
	await _test_calendar()
	await _test_battle()
	await _test_route(false)
	await _test_route(true)
	await _test_legacy()
	current_scene.queue_free()
	root.get_node("AudioBus").stop_bgm()
	for player in root.get_node("AudioBus").get_children():
		if player is AudioStreamPlayer:
			player.stop()
			player.stream = null
	await create_timer(0.25).timeout
	print("[TEST] league_flow ", "ALL PASS" if failures == 0 else "FAILED")
	quit(0 if failures == 0 else 1)


func _open_league() -> void:
	game.goto_league()
	await scene_changed


func _press(button_name: String) -> void:
	var button := current_scene.find_child(button_name, true, false) as Button
	_check(button != null, "缺少按钮 " + button_name)
	if button != null:
		button.pressed.emit()


func _click(button_name: String) -> void:
	await process_frame
	var button := current_scene.find_child(button_name, true, false) as Button
	var event := InputEventMouseButton.new()
	event.position = button.get_global_rect().get_center()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)
	await process_frame


func _confirm(days: int) -> void:
	var before := int(saves.data.day)
	_press("BattleButton")
	_check(saves.data.day == before and current_scene.has_node("DialogLayer"), "必须先确认赛程")
	_press("Accept")
	await process_frame
	_check(saves.data.day == before + days, "实际推进天数错误，预期 %d，实际 %d" % [days, saves.data.day - before])
	_check(game.battle_context.is_empty(), "到赛日后不自动出战")


func _test_calendar() -> void:
	saves.new_game(2)
	saves.data.player_unit.is_in_training = true
	saves.data.player_unit.training_days_total = 1
	saves.data.quests = {"active_quests": {"royal_02": 2}}
	saves.data.siege_points = {"village_01": {"state": "SIEGE", "siege_end_day": 4}}
	saves.data.events = {"timed": {"days_left": 4}}
	saves.data.recruitment = {"RecIsSearching": 1, "RecRecruitmentPlace": 0, "RecRecruitmentDays": 5, "RecBaseRecruitmentDays": 5}
	await _open_league()
	await _click("BattleButton")
	await _click("Cancel")
	_check(saves.data.day == 1 and not saves.data.has("league"), "取消不得改变进度")
	await _click("BattleButton")
	await _click("Accept")
	_check(saves.data.day == 2, "鼠标确认后推进一天即遇训练结业")
	_check(current_scene._status.text.contains("训练完成"), "训练结业暂停")
	await _confirm(1)
	_check(current_scene._status.text.contains("任务"), "任务到期暂停")
	await _confirm(1)
	_check(current_scene._status.text.contains("围城"), "围城到期暂停")
	await _confirm(1)
	_check(current_scene._status.text.contains("限时"), "限时事件到期暂停")
	await _confirm(1)
	_check(current_scene._status.text.contains("招募"), "招募完成暂停")
	await _confirm(6)
	_check(saves.data.recruitment._window_days == 1, "保留最后一天招募机会")
	_press("BattleButton")
	_check(current_scene.find_child("Accept", true, false).text.contains("放弃名单"), "确认时警告名单过期")
	_press("Cancel")
	await process_frame
	_check(saves.load_game(2) and saves.data.league.days_left == 3, "临界事件暂停时落盘")
	await _open_league()
	await _confirm(3)
	_check(saves.data.day == 15 and saves.data.league.days_left == 0, "已提醒的待办不阻塞推进")
	for match_no in 3:
		if match_no > 0:
			await _confirm(28)
		current_scene._resolve(false)
		current_scene._goto_match()
	var before := int(saves.data.gold)
	_press("BattleButton")
	_check(saves.data.day == 71 and saves.data.gold == before + 500, "全败须走完整个赛程，保留救济")
	current_scene._finish(4)
	_check(saves.data.gold == before + 500, "不能重复领取赛季奖励")
	_press("BattleButton")
	_check(saves.data.league.days_left == 14 and saves.data.league.current_match == 0, "重打需重新等待首场")
	print("[TEST] league_flow calendar ok")


func _test_battle() -> void:
	saves.new_game(2)
	saves.data.settings.speed = 3
	await _open_league()
	await _confirm(14)
	_press("BattleButton")
	await scene_changed
	_check(game.battle_context.get("source") == "league", "赛日主操作进入联赛真实战斗")
	var timeout := create_timer(16.0)
	while not current_scene.has_node("ResultBoard") and timeout.time_left > 0:
		await process_frame
	if not current_scene.has_node("ResultBoard"):
		_check(false, "联赛实战未能结算")
		return
	var mark := "win" if game.last_battle_result.win else "loss"
	current_scene._leave_result()
	await scene_changed
	_check(current_scene._page == "result" and current_scene._match.no == 1, "实战回到联赛结算页")
	_check(saves.load_game(2) and saves.data.league.match_results == [mark], "实战结果写入存档")
	_check(saves.data.day == 15 and saves.data.league.days_left == 28, "实战只重置下一场间隔")
	print("[TEST] league_flow real battle ok ", mark)


func _test_route(dlc: bool) -> void:
	var slot := int(dlc)
	saves.new_game(slot)
	saves.data.dlc_enabled = "magna_germania" if dlc else ""
	saves.data.settings.guides = false
	await _open_league()
	for index in data.league_ids.size():
		var season := League.new_season(index, data)
		_check(current_scene._state.league_id == season.league_id, "晋级目标错误")
		_check(not current_scene._show_endgame_entry(), "刚晋级不能通关")
		for round_index in season.total_match:
			await _confirm(season.days_left if round_index == 0 else 28)
			_check(current_scene.find_child("BattleButton", true, false).text == "进行战斗", "已到赛日")
			game.battle_context = game.build_battle_context("league", {"league_id": season.league_id, "match_no": round_index + 1})
			game.apply_battle_result(true)
			_check(saves.load_game(slot), "逐场读盘失败")
			_check(saves.data.league.match_results.count("win") == round_index + 1, "逐场战绩读盘丢失")
			if index == 2 and round_index == 4:
				_check(_defeated("capital", "wallenstein") == dlc, "首都末场胜利当场记录华伦斯坦")
			if index == 3:
				_check(_unlocked("M7") == (dlc and round_index >= 5), "M7 对手或场次错误")
				_check(_unlocked("M6") == (dlc and round_index == 6), "M6 对手或场次错误")
			await _open_league()
			_check(current_scene._page == "result", "战斗后展示单场结果")
			_press("PrimaryButton")
			_press("PrimaryButton")
		_press("BattleButton")
		var awarded := int(saves.data.gold)
		_check(saves.data.league.finished and saves.data.league.total_league_passed == index + 1, "初次结算记录")
		current_scene._close()
		await scene_changed
		_check(saves.load_game(slot), "离开联赛后读档失败")
		if index == 0:
			Days.tick_day({"save": saves.data})
			saves.save_game()
		await _open_league()
		_check(saves.data.gold == awarded, "重进联赛不能重复发奖")
		if index < 3:
			_press("BattleButton")
		if index == 2:
			_check(saves.load_game(slot) and _defeated("capital", "wallenstein") == dlc, "不推进日期直接晋级保留十杰条件")
	if dlc:
		_check(current_scene._climax_available() and not current_scene._show_endgame_entry(), "加冕前不可结局")
		for won in [false, true]:
			game.battle_context = current_scene._build_climax_context(current_scene.climax_boss())
			game.apply_battle_result(won)
			await _open_league()
			_check(current_scene._climax_available() == (not won), "加冕失败可重试")
		_check(saves.load_game(slot) and _unlocked("M8"), "加冕胜利存盘")
		await _open_league()
	_check(current_scene._show_endgame_entry(), "冠军读盘可进入终局")
	_press("EndGameButton")
	await scene_changed
	var points := int(current_scene._result.score)
	var rank: String = current_scene._result.rating.rank
	var details: String = current_scene._labels.terms.text
	_check(saves.data.end_game.shown and saves.data.end_game.endless_mode, "首次展示即保存无尽模式")
	_check(saves.data.end_game.league_complete and saves.data.end_game.total_league_passed == 4, "结局保存四层冠军")
	_check(saves.data.end_game.score == points and saves.data.end_game.rating == rank, "画面与存档一致")
	current_scene._on_finish()
	await scene_changed
	_check(saves.load_game(slot), "终局读盘失败")
	var climax: Dictionary = saves.data.get("climax", {}).duplicate(true)
	await _open_league()
	_check(not current_scene._show_endgame_entry() and not current_scene._climax_available(), "通关后不再强制结局")
	_press("BattleButton")
	_check(saves.data.league.days_left == 42 and saves.data.league.league_id == "king", "无尽模式主操作进入下一季")
	saves.data.gold = 250000
	saves.data.day += 1500
	saves.data.erase("calendar")
	saves.data.imperial_tension = -90
	saves.data.dlc_enabled = "" if dlc else "magna_germania"
	saves.save_game()
	_press("ReplayEndGameButton")
	await scene_changed
	_check(current_scene._dlc_on() == dlc, "回看使用首通时的模式")
	_check(current_scene._labels.terms.text == details and current_scene._result.score == points, "回看保留首次明细与评分")
	if dlc:
		_check(current_scene._summary.tension == 0, "回看保留首次帝国态势")
	else:
		_press("PreviewButton")
		_check(current_scene._result.score != points and saves.data.end_game.score == points, "当前评分预览不覆盖旧分")
		_press("PreviewButton")
		_check(current_scene._result.score == points, "可返回首次结算")
	await _open_league()
	_check(saves.data.get("climax", {}) == climax, "回看不修改加冕记录")
	_check(saves.data.gold == 250000 and saves.data.league.current_match == 0, "回看不发奖也不改赛程")
	saves.data.dlc_enabled = "magna_germania" if dlc else ""
	await _open_league()
	for round_index in 7:
		await _confirm(42 if round_index == 0 else 28)
		current_scene._resolve(true)
		current_scene._goto_match()
	_press("BattleButton")
	_check(saves.data.league.finished and saves.data.league.last_rank == 1, "无尽模式可再次夺冠")
	_check(saves.data.get("climax", {}) == climax and saves.data.end_game.score == points, "再次夺冠不重复加冕、覆盖首通")
	_check(current_scene.find_child("BattleButton", true, false).text == "下一季", "无尽模式连续开赛")
	print("[TEST] league_flow route ok dlc=", dlc)


func _defeated(league_id: String, hero_id: String) -> bool:
	return saves.data.get("recruitment_unique", {}).get("leagues", {}).get(league_id, []).has(hero_id)


func _unlocked(code: String) -> bool:
	return bool(saves.data.get("achievements_state", {}).get(code, {}).get("is_achieved", false))


func _test_legacy() -> void:
	var season := League.new_season(3, data)
	season.current_match = 7
	season.win = 6
	season.loss = 1
	season.match_results = ["unknown", "unknown", "unknown", "unknown", "win", "loss", "unknown"]
	saves.new_game(2)
	saves.data.dlc_enabled = "magna_germania"
	saves.data.league = League.finish_season(season, 1, data).state
	saves.data.end_game = Ending.mark_shown(Ending.new_state())
	saves.data.climax_won = true
	await _open_league()
	_check(not _unlocked("M6") and not _unlocked("M7"), "未知或败场不可补发选帝侯成就")
	_press("ReplayEndGameButton")
	await scene_changed
	_check(saves.data.end_game.reconstructed and saves.data.end_game.rating != "", "旧档缺快照时明确补算")
	_check(saves.load_game(2) and saves.data.end_game.score == current_scene._result.score, "旧档补算结果可读盘")
	saves.data.end_game = {"shown": true, "score": 8023, "rating": "B"}
	await _open_league()
	_press("ReplayEndGameButton")
	await scene_changed
	_check(current_scene._result.score == 8023 and current_scene._result.rating.rank == "B", "旧档保留已有评分")
	_check(not saves.data.end_game.has("result"), "旧档未记录的明细不得伪造")
	print("[TEST] league_flow legacy ok")
