extends SceneTree

const BattleSystem := preload("res://scripts/systems/battle_system.gd")
const EV := preload("res://scripts/systems/battle_event.gd")
## 纯逻辑层 headless 测试（半实时推进 + 事件流）：
##   godot --headless --path <project> --script res://tests/test_battle.gd
##
## 覆盖反汇编语义：射程外不攻击 / 攻速间隔（AttackSpeed×0.0167）/ 击退位移 /
## 死亡停止 / 双击（0.15s 二连）/ 闪避（Thief 类）/ resolve 兼容。

const DT := 1.0 / 60.0


func _initialize() -> void:
	_test_out_of_range()
	_test_attack_interval()
	_test_knockback()
	_test_death_stops()
	_test_double_shot()
	_test_dodge()
	_test_melee_exchange()
	_test_resolve_compat()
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


func _ranged_attacker(extra: Dictionary = {}) -> Dictionary:
	var u := {
		"id": "a", "hp": 1000.0, "atk": 5.0, "range": 1000.0, "atk_speed": 90.0,
		"x": 0.0, "move_speed": 0.0,
	}
	for k in extra:
		u[k] = extra[k]
	return u


func _dummy(extra: Dictionary = {}) -> Dictionary:
	var u := {"id": "e", "hp": 100000.0, "atk": 0.0, "range": 0.0, "x": 500.0, "move_speed": 0.0}
	for k in extra:
		u[k] = extra[k]
	return u


## 射程外：不攻击，但会朝敌人移动（move 事件 + x 前进）。
func _test_out_of_range() -> void:
	var ally := {"id": "a", "hp": 100.0, "atk": 10.0, "range": 200.0, "atk_speed": 90.0,
		"x": 0.0, "move_speed": 162.0}
	var enemy := {"id": "e", "hp": 100.0, "atk": 10.0, "range": 0.0, "x": 900.0, "move_speed": 0.0}
	var eng = BattleSystem.create([ally], [enemy], 7)
	var x0 := float(eng.units[0]["x"])
	var evs: Array = _collect(eng, 1.0)
	assert(_of(evs, EV.ATTACK).is_empty(), "射程 900 > 200 不应发动攻击")
	assert(_of(evs, EV.HIT).is_empty(), "射程外不应命中")
	assert(float(eng.units[0]["x"]) > x0, "射程外应朝敌人移动")
	assert(_of(evs, EV.MOVE).size() >= 1, "应有 move 事件")
	print("[TEST] out_of_range ok (moved %.1f -> %.1f)" % [x0, float(eng.units[0]["x"])])


## 攻速间隔：holdTime = AttackSpeed × 0.0167 = 90 × 0.0167 = 1.503s（含首发起手蓄力）。
func _test_attack_interval() -> void:
	var ally := _ranged_attacker()
	var enemy := _dummy()
	var eng = BattleSystem.create([ally], [enemy], 11)
	var evs: Array = _collect(eng, 6.0)
	var atks := _of(evs, EV.ATTACK)
	assert(atks.size() >= 3, "6 秒内应至少 3 次攻击，实际 %d" % atks.size())
	var expect := 90.0 * BattleSystem.FRAME_SECONDS
	var first := float(atks[0]["t"])
	assert(first >= expect - 0.05, "首发应等 holdTime≈%.3fs，实际 %.3fs" % [expect, first])
	for i in range(1, atks.size()):
		var gap := float(atks[i]["t"]) - float(atks[i - 1]["t"])
		assert(gap >= expect - 0.05, "两次攻击间隔应≥%.3fs，实际 %.3fs" % [expect, gap])
	print("[TEST] attack_interval ok (n=%d first=%.2fs gap≈%.2fs)" % [
		atks.size(), first, float(atks[1]["t"]) - float(atks[0]["t"])])


## 击退：kb = 120 − 10 + Random(-40,40) ∈ [70,150]，方向远离攻击者。
func _test_knockback() -> void:
	var ally := _ranged_attacker({"atk": 50.0, "knockback_power": 120.0})
	var enemy := _dummy({"knockback_reduction": 10.0})
	var eng = BattleSystem.create([ally], [enemy], 23)
	# 只跑 2.5s：首次攻击约 1.5s，第二次攻击在 3.0s 之后，保证只统计一次击退的位移
	var evs: Array = _collect(eng, 2.5)
	var kbs := _of(evs, EV.KNOCKBACK)
	assert(kbs.size() >= 1, "命中应产生 knockback 事件")
	var kb := float(kbs[0]["amount"])
	assert(kb >= 70.0 - 0.01 and kb <= 150.0 + 0.01, "击退量应在 [70,150]，实际 %.2f" % kb)
	var x_after := float(eng.units[1]["x"])
	var moved := x_after - 500.0
	assert(moved >= 70.0 - 0.01 and moved <= 150.0 + 0.01, "击退位移应在 [70,150]，实际 %.2f" % moved)
	print("[TEST] knockback ok (kb=%.1f moved=%.1f)" % [kb, moved])


## 死亡停止：一击致死 → die 事件后该单位不再移动/攻击，战斗结束。
func _test_death_stops() -> void:
	var ally := _ranged_attacker({"atk": 1000.0})
	var enemy := _dummy({"hp": 10.0})
	var eng = BattleSystem.create([ally], [enemy], 31)
	var evs: Array = _collect(eng, 4.0)
	var dies := _of(evs, EV.DIE)
	assert(dies.size() == 1, "应只有 1 个 die 事件，实际 %d" % dies.size())
	assert(bool(eng.finished), "一方全灭后应结束")
	assert(int(eng.winner) == 0, "友方应获胜")
	assert(not bool(eng.units[1]["alive"]), "敌人应已死亡")
	var die_t := float(dies[0]["t"])
	var x_at_death := float(dies[0]["x"])
	var after: Array = []
	for e in evs:
		if float(e["t"]) > die_t:
			after.append(e)
	for e in after:
		assert(String(e.get("unit", "")) != "e", "死亡单位不应再产生事件")
	assert(absf(float(eng.units[1]["x"]) - x_at_death) < 0.001, "死亡后不应再移动")
	print("[TEST] death_stops ok (die@%.2fs)" % die_t)


## 双击：ClassType=Archer + special ability + 概率 100 → 首击后 0.15s 二连。
func _test_double_shot() -> void:
	var ally := _ranged_attacker({
		"special_ability": true, "class_type": 3, "double_shot_probability": 100,
	})
	var enemy := _dummy()
	var eng = BattleSystem.create([ally], [enemy], 42)
	var evs: Array = _collect(eng, 4.0)
	var atks := _of(evs, EV.ATTACK)
	assert(atks.size() >= 2, "应出现二连攻击，实际 %d 次" % atks.size())
	assert(bool(atks[1]["double_shot"]), "第二发应标记 double_shot")
	var gap := float(atks[1]["t"]) - float(atks[0]["t"])
	assert(gap >= 0.1 and gap <= 0.25, "双击间隔应≈0.15s，实际 %.3fs" % gap)
	print("[TEST] double_shot ok (gap=%.3fs)" % gap)


## 闪避：Thief 类（ClassType=2）概率 100 → 命中被判定为闪避，不扣血不击退。
func _test_dodge() -> void:
	var ally := _ranged_attacker({"atk": 50.0})
	var enemy := _dummy({"hp": 500.0, "class_type": 2, "dodge_probability": 100})
	var eng = BattleSystem.create([ally], [enemy], 53)
	var evs: Array = _collect(eng, 2.0)
	var dodges := _of(evs, EV.DODGE)
	assert(dodges.size() == 1, "首次攻击应被闪避，实际 %d 次" % dodges.size())
	var hp := float(eng.units[1]["hp"])
	assert(is_equal_approx(hp, 500.0), "闪避不应扣血，实际 %.1f" % hp)
	var hits := _of(evs, EV.HIT)
	assert(hits.size() == 1 and bool(hits[0]["dodged"]), "hit 事件应标记 dodged")
	print("[TEST] dodge ok (hp=%.1f)" % hp)


## 近战：进入 150 接触距离后互击（原版 OnTriggerEnter 双方各触发一次）并各自被击退。
func _test_melee_exchange() -> void:
	var a := {"id": "a", "hp": 100.0, "atk": 20.0, "range": 0.0, "x": 0.0, "move_speed": 200.0,
		"knockback_power": 100.0}
	var b := {"id": "e", "hp": 100.0, "atk": 20.0, "range": 0.0, "x": 600.0, "move_speed": 0.0,
		"knockback_power": 100.0}
	var eng = BattleSystem.create([a], [b], 61)
	var evs: Array = _collect(eng, 4.0)
	var hits := _of(evs, EV.HIT)
	assert(hits.size() >= 2, "近战接触应双方各结算一次，实际 %d 次" % hits.size())
	# OnTriggerEnter 语义：同一次接触只在同一帧结算一次（双方各 1 次），不会每帧重复
	assert(absf(float(hits[1]["t"]) - float(hits[0]["t"])) < 0.001, "互击应在同一帧发生")
	var kbs := _of(evs, EV.KNOCKBACK)
	assert(kbs.size() >= 2, "互击应双方都被击退，实际 %d 次" % kbs.size())
	print("[TEST] melee_exchange ok (hits=%d kb=%d)" % [hits.size(), kbs.size()])


## resolve() 保留旧 API：winner / rounds / survivors / length / events。
func _test_resolve_compat() -> void:
	var allies := [{"id": "archer_t1", "hp": 100.0, "atk": 20.0, "range": 390.0, "atk_speed": 90.0,
		"x": 0.0, "move_speed": 162.0}]
	var enemies := [{"id": "bandit", "hp": 60.0, "atk": 8.0, "spd": 147.0, "range": 0.0, "x": 500.0}]
	var r := BattleSystem.resolve(allies, enemies, 42)
	assert(int(r["winner"]) in [0, 1, -1], "winner 应为 0/1/-1")
	assert(r["rounds"] is Array, "rounds 应保留")
	assert(int(r["length"]) > 0, "应有行动记录")
	assert((r["events"] as Array).size() > 0, "应输出事件流")
	assert(float(r["time"]) > 0.0, "应记录战斗时长")
	print("[TEST] resolve_compat ok (winner=%d length=%d t=%.2fs)" % [
		int(r["winner"]), int(r["length"]), float(r["time"])])
