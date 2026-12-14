extends SceneTree

const Party := preload("res://scripts/systems/party_system.gd")
const Skills := preload("res://scripts/systems/skill_effects.gd")
const Combat := preload("res://scripts/systems/battle_system.gd")
const Days := preload("res://scripts/systems/day_loop_system.gd")
var failures := 0


func _initialize() -> void:
	_run()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _run() -> void:
	await process_frame
	var saves := root.get_node("SaveSystem")
	var game := root.get_node("GameState")
	root.get_node("ContentDB").load_all()
	if saves.has_save():
		push_error("需要空白测试目录")
		quit(1)
		return
	saves.new_game(0)
	saves.data.settings.guides = false
	saves.data.recruitment_roster = []
	for index in 3:
		saves.data.recruitment_roster.append({"unit_id": "warrior", "class_id": 3, "level": 1, "tier": 1,
			"stats": {"str": 8 + index, "sta": 4, "agi": 6, "int": 2}})
	_check(game.ally_units().size() == 3 and game.ally_units()[1].four[0] == 8, "上场人数与顺序")
	game.goto_hub()
	await scene_changed
	current_scene.get_node("PartyBar/PartySlots/Slot2/SlotAction").pressed.emit()
	current_scene.find_child("Swap3", true, false).pressed.emit()
	await process_frame
	await process_frame
	_check(saves.load_game(0) and game.ally_units()[1].four[0] == 10, "替补换位应跨读档保留")
	current_scene.get_node("PartyBar/PartySlots/Slot2/SlotAction").pressed.emit()
	current_scene.find_child("Train1", true, false).pressed.emit()
	await scene_changed
	_check(Party.selected(saves.data) == "hire:2", "点击人物卡选中对应实例")
	current_scene._on_select_type(6)
	current_scene._on_train()
	_check(saves.data.tp == 15 and not current_scene._unit_state.is_in_training, "未解锁强化训练不扣费")
	current_scene._on_select_type(1)
	current_scene._on_train()
	current_scene.get_node("ChangeMember").pressed.emit()
	current_scene.find_child("Select0", true, false).pressed.emit()
	await scene_changed
	current_scene._on_select_type(1)
	current_scene._on_train()
	_check(saves.data.tp == 9 and saves.load_game(0), "两名角色各付一次训练费")
	game.goto_hub()
	await scene_changed
	current_scene._advance(7)
	_check(saves.data.day == 7 and saves.data.tp == 9, "并行结业只过六天")
	var team: Array = game.ally_units()
	_check(team[0].level == 3 and team[1].level == 3 and team[2].level == 1, "同时训练两人，未选中的同职业队员保持不变")
	_check(team[1].four[0] > 10 and saves.data.recruitment_roster[0].level == 1, "训练应影响真实战斗及正确的队员")
	var trained: Dictionary = saves.data.recruitment_roster[2].stats
	for short_key in Party.ATTRIBUTES:
		_check(trained[short_key] == trained[Party.ATTRIBUTES[short_key]], "成长后同步招募和训练属性 " + short_key)
	saves.data.selected_member = "hire:2"
	Days.advance(24, {"save": saves.data})
	game.goto_training()
	await scene_changed
	for course in 2:
		current_scene._on_select_type(1)
		current_scene._on_train()
		for day in 6:
			current_scene._on_day()
	current_scene._on_promote("lancer")
	_check(game.ally_units()[1].unit_id == "lancer" and saves.data.kurestal == 30, "进阶应写回该雇员并保留队长")
	game.goto_scene("res://scenes/classadv.tscn")
	await scene_changed
	var gold: int = saves.data.gold
	current_scene._on_skill(0, "A")
	_check(saves.data.gold == gold and not saves.data.get("classadv", {}).has("warrior"), "未开放技能时不得扣款")
	saves.data.upgrade_facility = {"battle": 1}
	game.goto_scene("res://scenes/classadv.tscn")
	await scene_changed
	var attack: float = game.ally_units()[1].stats.p_atk
	current_scene._on_skill(0, "A")
	_check(saves.load_game(0) and game.ally_units()[1].stats.p_atk > attack, "技能应对已进阶的同系单位生效")
	_check(game.ally_units()[0].unit_id == "archer" and saves.data.player_unit.level == 3, "队长档案独立")
	var combat := Combat.create([], [], 11)
	var attacker := {"is_magic": true, "m_atk": 50}
	var defender := {"def": 7, "m_def": 23}
	_check(combat._hit_damage(attacker, defender, 50) == 27, "法术伤害扣魔防")
	attacker.is_magic = false
	_check(combat._hit_damage(attacker, defender, 50) == 43, "物理伤害扣物防")
	var stats := {"p_atk": 10, "p_def": 10, "max_hp": 30, "m_atk": 15, "range": 60, "atk_speed": 90,
		"move_speed": 120, "crit_rate": 10, "crit_dmg": 1.5, "knockback_power": 120}
	for category in Skills.LINE_KEYS.size():
		var line: String = Skills.LINE_KEYS[category]
		for level in 5:
			for branch in [1, 2]:
				var picks := [0, 0, 0, 0, 0]
				picks[level] = branch
				_check(Skills.apply(stats, category, {line: picks}) != stats, "技能未作用于属性 %s %d %d" % [line, level, branch])
	saves.delete_slot(0)
	print("[TEST] party_flow ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)
