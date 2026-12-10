extends SceneTree
## UnitStats 数值公式测试（对照 docs/stat-formula.md §2 的示例值）

const UnitStats := preload("res://scripts/systems/unit_stats.gd")


func _initialize() -> void:
	_test_archer()
	_test_warrior()
	_test_bonus_and_difficulty()
	print("[TEST] UNITSTATS ALL PASS")
	quit()


func _test_archer() -> void:
	# Archer: HP=3*STA+20, P_Atk=STR+AGI, P_Def=0.4*AGI, range 390, speed 162, KBP 90, crit 10/1.5, atkspeed 90
	var s := UnitStats.compute("archer", 20.0, 20.0, 10.0, 15.0)
	assert(is_equal_approx(s["max_hp"], 80.0), "archer hp=%s" % s["max_hp"])
	assert(is_equal_approx(s["p_atk"], 35.0), "archer atk=%s" % s["p_atk"])
	assert(is_equal_approx(s["p_def"], 6.0), "archer def=%s" % s["p_def"])
	assert(is_equal_approx(s["range"], 390.0))
	assert(is_equal_approx(s["move_speed"], 162.0))
	assert(is_equal_approx(s["crit_rate"], 10.0))
	assert(is_equal_approx(s["atk_speed"], 90.0))
	print("[TEST] archer formula ok (hp=80 atk=35 def=6)")


func _test_warrior() -> void:
	# Warrior: HP=4*STA+20, P_Atk=2.2*STR, P_Def=0.8*AGI, speed 147, KBP 180
	var s := UnitStats.compute("warrior", 18.0, 18.0, 8.0, 12.0)
	assert(is_equal_approx(s["max_hp"], 92.0), "warrior hp=%s" % s["max_hp"])
	assert(is_equal_approx(s["p_atk"], 39.6), "warrior atk=%s" % s["p_atk"])
	assert(is_equal_approx(s["p_def"], 9.6), "warrior def=%s" % s["p_def"])
	assert(is_equal_approx(s["move_speed"], 147.0))
	print("[TEST] warrior formula ok (hp=92 atk=39.6 def=9.6)")


func _test_bonus_and_difficulty() -> void:
	var s := UnitStats.compute("archer", 20.0, 20.0, 10.0, 15.0)
	# 进阶 +10% 物攻 → 38.5
	var boosted := UnitStats.apply_bonuses(s, [{"target": "p_atk", "amount": 0.1}])
	assert(is_equal_approx(boosted["p_atk"], 38.5), "bonus atk=%s" % boosted["p_atk"])
	# Hard 难度：hp = 80*1.2+15 = 111
	var hard := UnitStats.apply_difficulty(s, 1)
	assert(is_equal_approx(hard["max_hp"], 111.0), "hard hp=%s" % hard["max_hp"])
	print("[TEST] bonus/difficulty ok (atk=38.5 hard_hp=111)")
