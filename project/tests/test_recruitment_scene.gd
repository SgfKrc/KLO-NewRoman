extends SceneTree

const Days := preload("res://scripts/systems/day_loop_system.gd")
const Recruitment := preload("res://scripts/systems/recruitment_system.gd")
const Facilities := preload("res://scripts/systems/upgrade_facility_system.gd")

var saves: Node
var game: Node
var failures := 0


func _initialize() -> void:
	_run()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	await process_frame
	saves = root.get_node("SaveSystem")
	game = root.get_node("GameState")
	if saves.has_save():
		push_error("请使用空的测试存档目录")
		quit(1)
		return
	root.get_node("ContentDB").load_all()
	await _test_contracts()
	await _test_hero()
	for player in root.get_node("AudioBus").get_children():
		player.stop()
	await create_timer(0.25).timeout
	print("[TEST] recruitment scene ALL PASS" if failures == 0 else "[TEST] recruitment scene FAILED")
	quit(0 if failures == 0 else 1)


func _open():
	var office = load("res://scenes/recruitment.tscn").instantiate()
	root.add_child(office)
	await process_frame
	return office


func _test_contracts() -> void:
	saves.new_game(0)
	saves.data.settings.guides = false
	var office = await _open()
	_check(office.get_node("Title").text == "招募所" and office.get_node("RecruitBtn").text == "签约录用", "标题和签约按钮中文化")
	_check(office.get_node("Place_city/PlaceStatus").text == "需行政办公室 2 级", "地点显示中文解锁条件")
	for place: String in Recruitment.place_ids():
		var card = office.get_node("Place_" + place)
		_check(card.get_node("PlaceName").text == Recruitment.place_name(place), "显示中文地点名")
		_check(card.get_node("Landscape").texture.region.size.x <= 160, "仅保留图片左侧无文字风景")
	office.get_node("Place_urban").pressed.emit()
	_check(office.get_node("Place_urban/PlaceStatus").text == "已选中", "中文选中提示")
	office.get_node("BtnStart").pressed.emit()
	_check(saves.data.gold == 3000, "首轮搜索只收搜索费")
	for day in 5:
		office._on_day()
	var first: Dictionary = office._state.candidates[0]
	_check(office._labels["class"].text.contains("1 级") and office._slots[0].tooltip_text.contains("1 级"), "中文等级")
	_check(office._labels.salary.text.contains(str(first.salary)), "展示实际签约价")
	_check(office._labels.hint.text.contains("出战"), "新档带一人，首名雇员可上场")
	office.get_node("RecruitBtn").pressed.emit()
	office.get_node("DialogLayer/Dialog/Cancel").pressed.emit()
	await process_frame
	_check(saves.data.gold == 3000 and office._state.candidates.size() == 3, "取消不收费不移除")
	office.get_node("RecruitBtn").pressed.emit()
	saves.data.gold = 650
	office.get_node("DialogLayer/Dialog/Accept").pressed.emit()
	await process_frame
	_check(saves.data.gold == 650 and office._state.candidates.size() == 3, "确认时余额不足不能成交")
	_check(office._btn_recruit.disabled and office._labels.hint.text.contains("还差"), "余额不足禁用签约并提示差额")
	saves.data.gold = 3000
	office._refresh()
	office.get_node("RecruitBtn").pressed.emit()
	var accept = office.get_node("DialogLayer/Dialog/Accept")
	accept.pressed.emit()
	accept.pressed.emit()
	await process_frame
	_check(saves.data.gold == 3000 - first.salary and saves.data.recruitment_roster.size() == 1, "重复确认仅收一次")
	_check(saves.data.recruitment_roster[0].stats == first.preview_stats, "记录沿用预览属性")
	_check(saves.data.classdb[first.class_key], "录用解锁职业图鉴")
	office._on_recruit()
	_check(game.ally_units().size() == game.party_capacity(), "第二位雇员补齐出战席位")
	var previous: Array = saves.data.recruitment_roster.duplicate(true)
	var order: Array = saves.data.party_order.duplicate()
	saves.data.gold = office._state.candidates[0].salary
	office._refresh()
	_check(office._labels.hint.text.contains("替补"), "满员仍可签至替补")
	office._on_recruit()
	_check(saves.data.gold == 0 and saves.data.recruitment_roster.size() == 3, "替补照价签约")
	_check(saves.data.recruitment_roster.slice(0, 2) == previous and saves.data.party_order == order, "档案只追加且不改编队")
	_check(office._labels.status.text.contains("替补") and game.ally_units().size() == 3, "签约后提示替补")
	office.queue_free()
	await process_frame
	_check(saves.load_game(0) and saves.data.gold == 0 and saves.data.recruitment_roster.size() == 3, "读盘不返还签约费")


func _test_hero() -> void:
	saves.new_game(1)
	saves.data.settings.guides = false
	saves.data.dlc_enabled = "magna_germania"
	saves.data.gold = 4000
	saves.data.achievements_state = {"M9": {"is_achieved": true, "achieved_time": "2026-01-01", "count": 1}}
	Facilities.write_to_save(saves.data, {"admin": 1})
	var office = await _open()
	office._on_place("city")
	await process_frame
	_check(office._labels.unique.text.contains("柏林") and office._labels.unique.text.contains("崇敬"), "城市展示汉化门槛")
	_check(office._labels.unique.get_visible_line_count() == office._labels.unique.get_line_count() and office._labels.unique.size.y <= 182,
		"城市五位十杰的条件应在引导栏内完整显示")
	office._on_place("forest")
	_check(office._labels.unique.text.contains("击败铁手葛兹"), "显示联赛要求")
	_check(not office._labels.unique.text.contains("T0"), "联赛条件不显示英文缩写")
	saves.data.league = {"league_id": "village", "days_left": 0}
	game.battle_context = game.build_battle_context("league", {"league_id": "village", "match_no": 1})
	game.apply_battle_result(true)
	_check(saves.load_game(1) and saves.data.get("recruitment_unique", {}).get("leagues", {}).get("village", []).has("gotz"),
		"联赛胜利应当场保存十杰战绩")
	saves.data.league = {"league_id": "city", "current_match": 0, "match_results": []}
	saves.data.gold = 4000
	office.get_node("BtnStart").pressed.emit()
	office.queue_free()
	await process_frame
	Days.advance(8, {"save": saves.data})
	saves.save_game()
	saves.load_game(1)
	office = await _open()
	_check(office._labels.name.text.contains("铁手葛兹") and office._labels.salary.text.contains("3200"), "读档后展示十杰及真实定价")
	office.get_node("RecruitBtn").pressed.emit()
	office.get_node("DialogLayer/Dialog/Accept").pressed.emit()
	await process_frame
	office.queue_free()
	await process_frame
	saves.load_game(1)
	_check(saves.data.gold == 0 and saves.data.recruitment_roster.size() == 1, "读取实际成交记录")
	var hired: Dictionary = saves.data.recruitment_roster[0]
	_check(hired.hero_id == "gotz" and hired.unit_id == "royal_knight" and hired.stats.str == 38, "十杰职业与四维")
	_check(saves.data.dlc_heroes.gotz.recruited and not saves.data.dlc_heroes.gotz.awakened, "十杰图鉴已招募未觉醒")
	_check(saves.data.recruitment_unique.leagues.village.has("gotz"), "签约后保留跨季觉醒门槛")
	_check(saves.data.achievements_state.R4.is_achieved and saves.data.achievements_state.M9.achieved_time == "2026-01-01", "独特成就立刻落盘且保留资料片历史")
	_check(game.ally_units()[1].hero_id == "unique_quinsforth", "出战识别实例")
	saves.data.gold = 4000
	Days.advance(7, {"save": saves.data})
	office = await _open()
	office._on_place("forest")
	office._on_start()
	Days.advance(8, {"save": saves.data})
	_check(not Recruitment.from_save_dict(saves.data.recruitment).unique_found, "再次搜索不会重复获得葛兹")
	office.queue_free()
	await process_frame
	saves.data.selected_member = "hire:0"
	Facilities.write_to_save(saves.data, {"admin": 1, "battle": 3})
	var training = load("res://scenes/training.tscn").instantiate()
	root.add_child(training)
	_check(training.find_child("Awaken", true, false) != null, "十杰必须显示专属觉醒入口")
	training._on_promote("kurestal_knight")
	_check(saves.data.recruitment_roster[0].unit_id == "royal_knight", "普通进阶不能抹去专属路线")
	for course in 2:
		training._on_select_type(1)
		training._on_train()
		for day in 6:
			training._on_day()
	training.queue_free()
	await process_frame
	var previous: Array = game.ally_units()[1].four.duplicate()
	var advancement = load("res://scenes/classadv.tscn").instantiate()
	root.add_child(advancement)
	for index in 3:
		advancement._on_skill(index, "A")
	advancement._on_advance(0)
	_check(saves.load_game(1) and saves.data.dlc_heroes.gotz.awakened, "十杰训练后应能从职业页觉醒并存档")
	var awakened: Dictionary = game.ally_units()[1]
	_check(awakened.unit_id == "sig_gotz" and awakened.four[0] == previous[0] + 12, "觉醒礼赠应加到实际出战伙伴身上")
	_check(awakened.base_class == "royal_knight" and awakened.stats.max_hp > 30, "专属职业应继承实战模板")
	advancement.queue_free()
	await process_frame
