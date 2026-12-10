extends SceneTree

const BattleSystem := preload("res://scripts/systems/battle_system.gd")
const EV := preload("res://scripts/systems/battle_event.gd")
## 技能 / 弹道 / 多单位阵型 headless 测试：
##   godot --headless --path <project> --script res://tests/test_battle_skills.gd
##
## 覆盖反汇编语义（docs/battle-skills.md）：
##   Blast 0x75D3E4（攻防 ×blastPerc、isBeingBlast 防重复、移动恢复 P_Atk）
##   Heal  0x75CFD4（heal_power、封顶 Max_Hp、连续 2 次上限、目标=血量比例最低）
##   Regen 0x75DC1C（Dragoon Max_Hp×0.08/60 帧，封顶）
##   弹道  ArrowManager（飞行时间、穿透到目标 x 才结算、魔法用 M_Atk）
##   阵型  BattleManager.ArrangeUnits（同 x 按 spacing 摊开）
##   目标选择（最近敌人 / lowest_hp）

const DT := 1.0 / 60.0


func _initialize() -> void:
	_test_blast()
	_test_blast_once_and_restore()
	_test_heal()
	_test_heal_chain_and_cap()
	_test_heal_enemy_targets()
	_test_regen()
	_test_projectile_flight()
	_test_projectile_magic_and_kill()
	_test_formation()
	_test_target_selection()
	print("[TEST] ALL PASS")
	quit()


func _collect(eng, seconds: float) -> Array:
	var evs: Array = []
	var t := 0.0
	while t < seconds:
		evs.append_array(eng.step(DT))
		t += DT
	return evs


func _of(evs: Array, type: String) -> Array:
	var out: Array = []
	for e in evs:
		if String(e["type"]) == type:
			out.append(e)
	return out


func _mage(extra: Dictionary = {}) -> Dictionary:
	var u := {
		"id": "m", "hp": 100.0, "atk": 5.0, "m_atk": 30.0, "range": 600.0,
		"atk_speed": 90.0, "x": 0.0, "move_speed": 0.0, "class_type": 4, "is_magic": true,
	}
	for k in extra:
		u[k] = extra[k]
	return u


func _dummy(id: String, extra: Dictionary = {}) -> Dictionary:
	var u := {"id": id, "hp": 1000.0, "atk": 10.0, "def": 5.0, "range": 0.0, "x": 300.0,
		"move_speed": 0.0}
	for k in extra:
		u[k] = extra[k]
	return u


## Blast：Magician 首次出手对敌方全体 atk/def ×1.2（.ctor blastPerc）。
func _test_blast() -> void:
	var eng = BattleSystem.create(
		[_mage()],
		[_dummy("e1", {"x": 300.0}), _dummy("e2", {"x": 400.0})], 3)
	var evs: Array = _collect(eng, 1.8)
	var blasts := _of(evs, EV.BLAST)
	assert(blasts.size() == 1, "Blast 应只触发一次，实际 %d" % blasts.size())
	var targets: Array = blasts[0]["targets"]
	assert(targets.size() == 2, "Blast 应作用于全部敌方单位，实际 %d" % targets.size())
	assert(is_equal_approx(float(blasts[0]["perc"]), 1.2), "blastPerc 应为 1.2")
	var e1 := eng.find_unit("e1")
	assert(is_equal_approx(float(e1["atk"]), 12.0), "被炸单位 atk 应为 10×1.2=12，实际 %.2f" % float(e1["atk"]))
	assert(is_equal_approx(float(e1["def"]), 6.0), "被炸单位 def 应为 5×1.2=6，实际 %.2f" % float(e1["def"]))
	assert(bool(e1["is_being_blast"]), "应标记 isBeingBlast")
	assert(is_equal_approx(float(eng.find_unit("e2")["atk"]), 12.0), "e2 也应被缩放")
	print("[TEST] blast ok (targets=%d atk=%.1f def=%.1f)" % [
		targets.size(), float(e1["atk"]), float(e1["def"])])


## Blast 只触发一次；被炸单位恢复移动时 P_Atk 回 base（Update 0x759D2C），P_Def 保持缩放。
func _test_blast_once_and_restore() -> void:
	var eng = BattleSystem.create(
		[_mage()],
		[_dummy("e1", {"x": 300.0, "move_speed": 100.0})], 5)
	var blasts: Array = []
	var t := 0.0
	while t < 4.0:
		var evs: Array = eng.step(DT)
		blasts.append_array(_of(evs, EV.BLAST))
		t += DT
	assert(blasts.size() == 1, "Blast 不应重复触发，实际 %d" % blasts.size())
	var e1 := eng.find_unit("e1")
	# e1 是近战，blast 后下一帧开始移动 → atk 恢复 base；def 不恢复
	assert(is_equal_approx(float(e1["atk"]), 10.0), "移动后 atk 应恢复 base=10，实际 %.2f" % float(e1["atk"]))
	assert(is_equal_approx(float(e1["def"]), 6.0), "def 应保持 5×1.2=6，实际 %.2f" % float(e1["def"]))
	print("[TEST] blast_once_restore ok (atk=%.1f def=%.1f)" % [float(e1["atk"]), float(e1["def"])])


## Heal：Cleric 治疗最低血量友军，量 = heal_power，封顶 Max_Hp。
func _test_heal() -> void:
	var cleric := {
		"id": "c", "hp": 80.0, "max_hp": 80.0, "atk": 5.0, "range": 600.0,
		"atk_speed": 90.0, "x": 0.0, "move_speed": 0.0, "class_type": 4,
		"heal_power": 20.0, "heal_interval": 1.0,
	}
	var hurt := {"id": "a", "hp": 90.0, "max_hp": 100.0, "atk": 5.0, "range": 0.0,
		"x": 200.0, "move_speed": 0.0}
	var enemy := _dummy("e", {"x": 500.0, "max_hp": 1000.0, "hp": 1000.0})
	var eng = BattleSystem.create([cleric, hurt], [enemy], 11)
	var evs: Array = _collect(eng, 0.2)
	var heals := _of(evs, EV.HEAL)
	assert(heals.size() >= 1, "应产生 heal 事件")
	assert(String(heals[0]["target"]) == "a", "应治疗最低血量友军 a")
	assert(is_equal_approx(float(heals[0]["amount"]), 10.0), "封顶后治疗量应为 10，实际 %.1f" % float(heals[0]["amount"]))
	assert(is_equal_approx(float(eng.find_unit("a")["hp"]), 100.0), "治疗应封顶 Max_Hp")
	print("[TEST] heal ok (amount=%.1f hp=%.1f)" % [
		float(heals[0]["amount"]), float(eng.find_unit("a")["hp"])])


## Heal 连续 2 次后停止（iHealCount ≤ 1）；总上限 iHealCountCap=10。
func _test_heal_chain_and_cap() -> void:
	var cleric := {
		"id": "c", "hp": 80.0, "max_hp": 80.0, "atk": 5.0, "range": 600.0,
		"atk_speed": 90.0, "x": 0.0, "move_speed": 0.0, "class_type": 4,
		"heal_power": 5.0, "heal_interval": 0.5, "heal_total_cap": 2,
	}
	var hurt := {"id": "a", "hp": 10.0, "max_hp": 100.0, "atk": 5.0, "range": 0.0,
		"x": 200.0, "move_speed": 0.0}
	var enemy := _dummy("e", {"x": 500.0, "max_hp": 100000.0, "hp": 100000.0})
	var eng = BattleSystem.create([cleric, hurt], [enemy], 12)
	var evs: Array = _collect(eng, 3.0)
	var heals := _of(evs, EV.HEAL)
	assert(heals.size() == 2, "总上限 2 时最多治疗 2 次，实际 %d" % heals.size())
	print("[TEST] heal_chain_cap ok (heals=%d)" % heals.size())


## 原版 goList 为对手列表：heal_targets="enemy" 时治疗敌方（保留原版语义开关）。
func _test_heal_enemy_targets() -> void:
	var cleric := {
		"id": "c", "hp": 80.0, "max_hp": 80.0, "atk": 5.0, "range": 600.0,
		"atk_speed": 90.0, "x": 0.0, "move_speed": 0.0, "class_type": 4,
		"heal_power": 15.0, "heal_targets": "enemy",
	}
	var enemy := _dummy("e", {"x": 500.0, "hp": 50.0, "max_hp": 100.0})
	var eng = BattleSystem.create([cleric], [enemy], 13)
	var evs: Array = _collect(eng, 0.2)
	var heals := _of(evs, EV.HEAL)
	assert(heals.size() >= 1, "heal_targets=enemy 应治疗敌方")
	assert(String(heals[0]["target"]) == "e", "目标应为敌方 e")
	assert(float(eng.find_unit("e")["hp"]) > 50.0, "敌方应被治疗")
	print("[TEST] heal_enemy_targets ok (hp=%.1f)" % float(eng.find_unit("e")["hp"]))


## Regen：Dragoon Max_Hp×0.08 每 1 秒，封顶 Max_Hp。
func _test_regen() -> void:
	var dragon := {
		"id": "d", "hp": 50.0, "max_hp": 100.0, "atk": 5.0, "range": 0.0,
		"x": 0.0, "move_speed": 0.0, "regen_hp_pct": 0.08,
	}
	var enemy := _dummy("e", {"x": 500.0, "max_hp": 100000.0, "hp": 100000.0})
	var eng = BattleSystem.create([dragon], [enemy], 21)
	var evs: Array = _collect(eng, 1.1)
	var regens := _of(evs, EV.REGEN)
	assert(regens.size() == 1, "1 秒应回血 1 次，实际 %d" % regens.size())
	assert(is_equal_approx(float(regens[0]["amount"]), 8.0), "Dragoon 回血量应为 100×0.08=8，实际 %.2f" % float(regens[0]["amount"]))
	assert(is_equal_approx(float(eng.find_unit("d")["hp"]), 58.0), "回血后 HP 应为 58")
	print("[TEST] regen ok (amount=%.1f hp=%.1f)" % [
		float(regens[0]["amount"]), float(eng.find_unit("d")["hp"])])


## 弹道：原版 ArrowManager 有飞行时间；显式 projectile_speed 后 hit 晚于 shoot。
func _test_projectile_flight() -> void:
	var archer := {
		"id": "a", "hp": 100.0, "atk": 20.0, "range": 600.0, "atk_speed": 90.0,
		"x": 0.0, "move_speed": 0.0, "class_type": 3, "knockback_power": 100.0,
	}
	var enemy := _dummy("e", {"x": 300.0, "hp": 500.0, "max_hp": 500.0})
	var eng = BattleSystem.create([archer], [enemy], 31)
	eng.projectile_speed = 900.0
	var evs: Array = _collect(eng, 2.5)
	var shoots := _of(evs, EV.SHOOT)
	var hits := _of(evs, EV.HIT)
	assert(shoots.size() >= 1, "应产生 shoot 事件")
	assert(hits.size() >= 1, "弹道命中应产生 hit 事件")
	var t_shoot := float(shoots[0]["t"])
	var t_hit := float(hits[0]["t"])
	var flight := t_hit - t_shoot
	var expect := 300.0 / 900.0
	assert(flight >= expect - 0.05, "飞行时间应≥%.3fs，实际 %.3fs" % [expect, flight])
	assert(is_equal_approx(float(eng.find_unit("e")["hp"]), 500.0 - (20.0 - 5.0)), "命中伤害应为 20-5=15")
	print("[TEST] projectile_flight ok (flight=%.3fs)" % flight)


## 弹道魔法伤害用 M_Atk；目标死亡后弹道不再结算。
func _test_projectile_magic_and_kill() -> void:
	var mage := {
		"id": "m", "hp": 100.0, "atk": 5.0, "m_atk": 50.0, "range": 600.0,
		"atk_speed": 90.0, "x": 0.0, "move_speed": 0.0, "class_type": 4,
		"is_magic": true, "has_blast": false,
	}
	var enemy := _dummy("e", {"x": 200.0, "hp": 30.0, "max_hp": 30.0})
	var eng = BattleSystem.create([mage], [enemy], 32)
	eng.projectile_speed = 600.0
	var evs: Array = _collect(eng, 3.0)
	var shoots := _of(evs, EV.SHOOT)
	var dies := _of(evs, EV.DIE)
	assert(shoots.size() >= 1 and bool(shoots[0]["magic"]), "魔法弹道应标记 magic")
	assert(dies.size() == 1, "目标应被一次魔法命中击杀，实际 die=%d" % dies.size())
	var hits := _of(evs, EV.HIT)
	assert(is_equal_approx(float(hits[0]["damage"]), 45.0), "魔法伤害应为 M_Atk 50 - def 5 = 45")
	print("[TEST] projectile_magic_kill ok (damage=%.1f)" % float(hits[0]["damage"]))


## 阵型：同侧多单位且初始 x 相同 → 按 formation_spacing 摊开（原版 ArrangeUnits）。
func _test_formation() -> void:
	var allies := [
		{"id": "a1", "hp": 100.0, "atk": 5.0, "range": 500.0, "x": 0.0, "move_speed": 0.0},
		{"id": "a2", "hp": 100.0, "atk": 5.0, "range": 500.0, "x": 0.0, "move_speed": 0.0},
		{"id": "a3", "hp": 100.0, "atk": 5.0, "range": 500.0, "x": 0.0, "move_speed": 0.0},
	]
	var enemies := [
		{"id": "e1", "hp": 100.0, "atk": 5.0, "range": 500.0, "x": 800.0, "move_speed": 0.0},
		{"id": "e2", "hp": 100.0, "atk": 5.0, "range": 500.0, "x": 800.0, "move_speed": 0.0},
	]
	var eng = BattleSystem.create(allies, enemies, 41)
	assert(eng.find_unit("a1")["x"] == 0.0, "a1 应在原点")
	assert(is_equal_approx(float(eng.find_unit("a2")["x"]), -20.0), "a2 应左移 20")
	assert(is_equal_approx(float(eng.find_unit("a3")["x"]), -40.0), "a3 应左移 40")
	assert(is_equal_approx(float(eng.find_unit("e2")["x"]), 820.0), "e2 应右移 20")
	print("[TEST] formation ok (a=%s e=%s)" % [
		[float(eng.find_unit("a1")["x"]), float(eng.find_unit("a2")["x"]), float(eng.find_unit("a3")["x"])],
		[float(eng.find_unit("e1")["x"]), float(eng.find_unit("e2")["x"])]])


## 目标选择：默认最近敌人；lowest_hp 选血量比例最低。
func _test_target_selection() -> void:
	var ally := {"id": "a", "hp": 100.0, "atk": 1.0, "range": 600.0, "atk_speed": 90.0,
		"x": 0.0, "move_speed": 0.0}
	var near := _dummy("near", {"x": 200.0, "hp": 100.0, "max_hp": 100.0})
	var far := _dummy("far", {"x": 300.0, "hp": 30.0, "max_hp": 100.0})
	var eng = BattleSystem.create([ally], [near, far], 51)
	var evs: Array = _collect(eng, 1.8)
	var hits := _of(evs, EV.HIT)
	assert(String(hits[0]["target"]) == "near", "默认应攻击最近敌人 near")
	var eng2 = BattleSystem.create([ally], [near, far], 52)
	eng2.target_mode = "lowest_hp"
	var evs2: Array = _collect(eng2, 1.8)
	var hits2 := _of(evs2, EV.HIT)
	assert(String(hits2[0]["target"]) == "far", "lowest_hp 应攻击血量比例最低的 far")
	print("[TEST] target_selection ok (nearest=%s lowest=%s)" % [
		String(hits[0]["target"]), String(hits2[0]["target"])])
