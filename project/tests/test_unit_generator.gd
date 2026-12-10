extends SceneTree
## UnitGenerator 四维生成公式测试
## 用法：godot --headless --path project --script res://tests/test_unit_generator.gd
##
## 断言全部对照 docs/unit-generation.md 里从 libil2cpp.so 解出的常量。

const UnitGenerator := preload("res://scripts/systems/unit_generator.gd")
const UnitStats := preload("res://scripts/systems/unit_stats.gd")

var _rng: RandomNumberGenerator
var _checks := 0
var _failed := 0


func _initialize() -> void:
	_rng = RandomNumberGenerator.new()
	_rng.seed = 20261207

	_test_data_loaded()
	_test_weight_sums()
	_test_weight_raw_bytes()
	_test_class_type_map()
	_test_floor_semantics()
	_test_f32_semantics()
	_test_generate_data_exact()
	_test_sum_invariant()
	_test_get_class_id_pools()
	_test_get_class_id_advance()
	_test_formations()
	_test_level_path()
	_test_quest_helper()
	_test_named_units_not_reproducible()
	_test_downstream_unit_stats()

	print("[TEST] UNITGENERATOR %s (%d checks, %d failed)" % [
		"ALL PASS" if _failed == 0 else "HAS FAILURES", _checks, _failed])
	quit(0 if _failed == 0 else 1)


func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failed += 1
		printerr("[FAIL] %s" % msg)
	assert(cond, msg)


# ── 数据完整性 ──

func _test_data_loaded() -> void:
	_ok(UnitGenerator.is_ready(), "unit_generation.json 未加载")
	var d := UnitGenerator.data()
	for key in ["constants", "weights", "unit_enum", "pools", "formations", "tier_tables", "fixed_stats"]:
		_ok(d.has(key), "缺数据段 %s" % key)
	print("[TEST] data loaded (%d 顶层键)" % d.size())


func _test_weight_sums() -> void:
	var order: Array = UnitGenerator.data().get("class_type_order", [])
	_ok(order.size() == 5, "class_type_order 应为 5 项")
	for ctype in order:
		var rows := UnitGenerator.weights_of(String(ctype))
		_ok(rows.size() == 3, "%s 应有 3 个 iStatType 档" % ctype)
		for i in range(rows.size()):
			var w: Array = rows[i]
			_ok(w.size() == 4, "%s[%d] 应有 4 个权重" % [ctype, i])
			var s := 0.0
			for x in w:
				s += float(x)
			if String(ctype) == "thief" and i == 1:
				# 原版常量池里 thiefType[1] = 0.4/0.3/0.1/0.3，和为 1.1。
				# 已核对字节（0x2EFABE，9a99993e cdcccc3e...）与字段绑定，
				# 其余 4 组都恰好 1.0 —— 这是原版数据本身的不一致，不是提取错误，不得"修正"。
				_ok(absf(s - 1.1) < 1e-6, "thief[1] 原版权重和应为 1.1，实得 %s" % s)
			else:
				_ok(absf(s - 1.0) < 1e-6, "%s[%d] 权重和 = %s，应为 1.0" % [ctype, i, s])
	print("[TEST] 权重和：14 组为 1.0，thief[1] 原版即 1.1（已核实）")


## 与反汇编常量池逐值比对（0.2/0.4/0.1/0.3 …）
func _test_weight_raw_bytes() -> void:
	var knight := UnitGenerator.weights_of("knight")
	_ok(_eq_arr(knight[0], [0.2, 0.4, 0.1, 0.3]), "knight[0]=%s" % [knight[0]])
	_ok(_eq_arr(knight[1], [0.2, 0.3, 0.2, 0.3]), "knight[1]=%s" % [knight[1]])
	_ok(_eq_arr(knight[2], [0.3, 0.2, 0.2, 0.3]), "knight[2]=%s" % [knight[2]])

	var archer := UnitGenerator.weights_of("archer")
	_ok(_eq_arr(archer[0], [0.4, 0.1, 0.1, 0.4]), "archer[0]=%s" % [archer[0]])
	_ok(_eq_arr(archer[1], [0.3, 0.16, 0.14, 0.4]), "archer[1]=%s" % [archer[1]])
	_ok(_eq_arr(archer[2], [0.4, 0.15, 0.15, 0.3]), "archer[2]=%s" % [archer[2]])

	var warrior := UnitGenerator.weights_of("warrior")
	_ok(_eq_arr(warrior[0], [0.4, 0.3, 0.1, 0.2]), "warrior[0]=%s" % [warrior[0]])
	_ok(_eq_arr(warrior[1], [0.3, 0.3, 0.1, 0.3]), "warrior[1]=%s" % [warrior[1]])
	_ok(_eq_arr(warrior[2], [0.4, 0.2, 0.1, 0.3]), "warrior[2]=%s" % [warrior[2]])

	var mage := UnitGenerator.weights_of("mage")
	_ok(_eq_arr(mage[0], [0.1, 0.2, 0.4, 0.3]), "mage[0]=%s" % [mage[0]])
	_ok(_eq_arr(mage[1], [0.1, 0.2, 0.5, 0.2]), "mage[1]=%s" % [mage[1]])
	_ok(_eq_arr(mage[2], [0.1, 0.3, 0.3, 0.3]), "mage[2]=%s" % [mage[2]])

	var thief := UnitGenerator.weights_of("thief")
	_ok(_eq_arr(thief[0], [0.3, 0.3, 0.1, 0.3]), "thief[0]=%s" % [thief[0]])
	_ok(_eq_arr(thief[1], [0.4, 0.3, 0.1, 0.3]), "thief[1]=%s" % [thief[1]])
	_ok(_eq_arr(thief[2], [0.3, 0.2, 0.1, 0.4]), "thief[2]=%s" % [thief[2]])
	print("[TEST] 权重与常量池逐值一致")


func _eq_arr(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in range(a.size()):
		if absf(float(a[i]) - float(b[i])) > 1e-6:
			return false
	return true


# ── classType 映射 ──

func _test_class_type_map() -> void:
	# 全 64 个 UnitEnum 都必须映射成功
	for cid in range(64):
		var t := UnitGenerator.class_type_of(cid)
		_ok(t != "", "UnitEnum %d 无 classType" % cid)
		_ok(UnitGenerator.weights_of(t).size() == 3, "UnitEnum %d → %s 无权重" % [cid, t])
	# 抽样核对（表 @0x1049630 减 3）
	var cases := {
		0: "knight", 3: "warrior", 8: "thief", 10: "archer", 12: "archer",
		15: "mage", 29: "archer", 36: "knight", 39: "thief", 45: "archer",
		46: "knight", 47: "knight", 53: "archer", 57: "knight", 58: "mage",
		62: "warrior", 63: "mage",
	}
	for cid in cases:
		_ok(UnitGenerator.class_type_of(cid) == cases[cid],
			"UnitEnum %d(%s) 期望 %s 实得 %s" % [cid, UnitGenerator.unit_enum_name(cid),
				cases[cid], UnitGenerator.class_type_of(cid)])
	print("[TEST] 64 个 UnitEnum → classType 全部有效")


# ── 取整语义 ──

func _test_floor_semantics() -> void:
	# Mathf.FloorToInt：向下取整，与四舍五入不同
	_ok(UnitGenerator.floor_to_int(2.9) == 2, "floor(2.9)")
	_ok(UnitGenerator.floor_to_int(3.0) == 3, "floor(3.0)")
	_ok(UnitGenerator.floor_to_int(-0.5) == -1, "floor(-0.5)")
	print("[TEST] floor_to_int 语义正确（非四舍五入）")


func _test_f32_semantics() -> void:
	# double 下 0.3*10 = 2.9999999999999996 会 floor 成 2；单精度复刻后必须是 3
	_ok(UnitGenerator.floor_to_int(UnitGenerator._f32(0.3) * 10.0) == 3,
		"f32(0.3)*10 应 floor 为 3")
	# 原版同理：0.2f*15 = 3.0000001
	_ok(UnitGenerator.floor_to_int(UnitGenerator._f32(0.2) * 15.0) == 3,
		"f32(0.2)*15 应 floor 为 3")
	# 0.16f*100 = 16.0000…
	_ok(UnitGenerator.floor_to_int(UnitGenerator._f32(0.16) * 100.0) == 16,
		"f32(0.16)*100 应 floor 为 16")
	print("[TEST] float32 复刻正确（避免 double floor 少 1）")


# ── 公式精确值 ──

func _test_generate_data_exact() -> void:
	# knight(iStatType=0) @ iStats=100 → (20,40,10,30)
	var d := UnitGenerator.generate_data(0, 100, 0)
	_ok(int(d["str"]) == 20 and int(d["sta"]) == 40 and int(d["int"]) == 10 and int(d["agi"]) == 30,
		"knight t0 @100 = %s" % [d])
	_ok(d["class_type"] == "knight", "class_type 应为 knight，实得 %s" % d["class_type"])

	# knight t2 @ iStats=90 → (27,18,18,27)
	d = UnitGenerator.generate_data(0, 90, 2)
	_ok(int(d["str"]) == 27 and int(d["sta"]) == 18 and int(d["int"]) == 18 and int(d["agi"]) == 27,
		"knight t2 @90 = %s" % [d])

	# archer t1 @ iStats=100 (0.3/0.16/0.14/0.4) → (30,16,14,40)
	d = UnitGenerator.generate_data(10, 100, 1)
	_ok(int(d["str"]) == 30 and int(d["sta"]) == 16 and int(d["int"]) == 14 and int(d["agi"]) == 40,
		"archer t1 @100 = %s" % [d])

	# mage t1 @ iStats=100 (0.1/0.2/0.5/0.2) → (10,20,50,20)
	d = UnitGenerator.generate_data(15, 100, 1)
	_ok(int(d["str"]) == 10 and int(d["sta"]) == 20 and int(d["int"]) == 50 and int(d["agi"]) == 20,
		"mage t1 @100 = %s" % [d])

	# thief t2 @ iStats=100 (0.3/0.2/0.1/0.4) → (30,20,10,40)
	d = UnitGenerator.generate_data(8, 100, 2)
	_ok(int(d["str"]) == 30 and int(d["sta"]) == 20 and int(d["int"]) == 10 and int(d["agi"]) == 40,
		"thief t2 @100 = %s" % [d])

	# 非法 classId → 全 0，不崩
	d = UnitGenerator.generate_data(999, 100, 0)
	_ok(int(d["str"]) == 0 and int(d["sta"]) == 0, "越界 classId 应返回 0")
	print("[TEST] generate_data 精确值全部匹配")


func _test_sum_invariant() -> void:
	# 逐项 floor → 四维和 ∈ [iStats*Σw - 4, iStats*Σw]；Σw 通常 1.0，thief[1] 为 1.1
	for i_stats in [7, 20, 60, 61, 90, 130, 300]:
		for cid in [0, 3, 8, 10, 15, 29, 47, 63]:
			var ctype := UnitGenerator.class_type_of(cid)
			var rows := UnitGenerator.weights_of(ctype)
			for st in range(3):
				var wsum := 0.0
				for x in rows[st]:
					wsum += float(x)
				var d := UnitGenerator.generate_data(cid, i_stats, st)
				var total: int = int(d["str"]) + int(d["sta"]) + int(d["int"]) + int(d["agi"])
				var expect := float(i_stats) * wsum
				_ok(total <= int(ceil(expect)) and total >= int(floor(expect)) - 4,
					"%s t%d @%d 四维和=%d 应为 ≈%.1f" % [ctype, st, i_stats, total, expect])
	print("[TEST] 四维和恒在 [iStats*Σw-4, ceil(iStats*Σw)]")


# ── GetClassId ──

func _test_get_class_id_pools() -> void:
	# iStats < 61 且 formationType 0 → 只能抽到 unitAttackerLowSP = [3]
	for _i in range(40):
		_ok(UnitGenerator.get_class_id(30, 0, _rng) == 3, "低战力 attacker 应为 3")
	# iStats >= 61 且 formationType 0 → unitAttacker = [3,8]，进阶后应只有 4/6/9
	var seen := {}
	for _i in range(200):
		seen[UnitGenerator.get_class_id(100, 0, _rng)] = true
	for c in seen:
		_ok(c == 4 or c == 6 or c == 9,
			"高战力 attacker 池只应出进阶职业 4/6/9，实得 %d" % c)
	# 低战力 attacker 池（unitAttackerLowSP=[3]）则是纯 Warrior
	for _i in range(40):
		_ok(UnitGenerator.get_class_id(30, 0, _rng) == 3, "低战力 attacker 应为 3")
	# formationType 1 → unitRanger = [10] → 进阶后可能 11/12
	for _i in range(60):
		var c := UnitGenerator.get_class_id(30, 1, _rng)
		_ok(c == 10, "低战力 ranger 应为 10，实得 %d" % c)
	# formationType 3 → unitTanker = [0] → 低战力 0
	for _i in range(30):
		_ok(UnitGenerator.get_class_id(20, 3, _rng) == 0, "tanker 低战力应为 0")
	# formationType 5 → unitThief = [8] → 低战力 8
	for _i in range(30):
		_ok(UnitGenerator.get_class_id(20, 5, _rng) == 8, "thief 低战力应为 8")
	print("[TEST] 池选择与低战力分支正确")


func _test_get_class_id_advance() -> void:
	# tanker 高战力：0 → 1
	for _i in range(30):
		_ok(UnitGenerator.get_class_id(100, 3, _rng) == 1, "tanker 高战力应升 1")
	# ranger 高战力：10 → 11/12
	var seen := {}
	for _i in range(200):
		seen[UnitGenerator.get_class_id(100, 1, _rng)] = true
	_ok(seen.has(11) and seen.has(12), "ranger 高战力应得 11/12，实得 %s" % [seen.keys()])
	# thief 高战力：8 → 9
	for _i in range(30):
		_ok(UnitGenerator.get_class_id(100, 5, _rng) == 9, "thief 高战力应升 9")
	# magician 池（formationType 2）高战力：15 → 16
	for _i in range(30):
		_ok(UnitGenerator.get_class_id(100, 2, _rng) == 16, "magician 高战力应升 16")
	# attacker 高战力：3 → 4/6
	var seen2 := {}
	for _i in range(300):
		seen2[UnitGenerator.get_class_id(100, 0, _rng)] = true
	for c in seen2:
		_ok(c == 3 or c == 4 or c == 6 or c == 9,
			"attacker 高战力不应出现 %d" % c)
	print("[TEST] 进阶阈值 iStats>=60 分支正确")


func _test_formations() -> void:
	var expect := {
		0: [0, 0, 0, 1, 2],
		1: [0, 0, 0, 1, 1],
		2: [3, 3, 3, 0, 4],
		3: [3, 0, 0, 1, 2],
		4: [3, 0, 0, 2, 4],
		5: [3, 3, 0, 0, 4],
	}
	for f in expect:
		_ok(_eq_arr(UnitGenerator.formations_of(f), expect[f]),
			"formation %d = %s" % [f, UnitGenerator.formations_of(f)])
	# 未知 formation 回落 Atk1
	_ok(_eq_arr(UnitGenerator.formations_of(9), [0, 0, 0, 1, 2]), "未知 formation 应回落 Atk1")
	print("[TEST] 6 个队形表一致")


# ── 等级路径 ──

func _test_level_path() -> void:
	# level 1 = 仅 GenerateStatsOnly(class, 20)
	for _i in range(20):
		var s := UnitGenerator.get_stats_by_level(0, 1, 0, _rng)   # Knight
		var d := UnitGenerator.generate_data(0, 20, int(s["steps"][0]["i_stat_type"]))
		_ok(int(s["str"]) == int(d["str"]) and int(s["sta"]) == int(d["sta"]),
			"level1 应等于 base@20")
		_ok(int(s["steps"][0]["i_stats"]) == 20, "level1 iStats 应为 20")
	# level 5, rarity 3 → iStats 序列 20,16,17,18,19
	var s5 := UnitGenerator.get_stats_by_level(0, 5, 3, _rng)
	var got: Array = []
	for st in s5["steps"]:
		got.append(int(st["i_stats"]))
	_ok(_eq_arr(got, [20, 16, 17, 18, 19]), "level5 rarity3 iStats 序列 = %s" % [got])
	# rarity 0 → 20,11,12,13,14
	var s0 := UnitGenerator.get_stats_by_level(0, 5, 0, _rng)
	var got0: Array = []
	for st in s0["steps"]:
		got0.append(int(st["i_stats"]))
	_ok(_eq_arr(got0, [20, 11, 12, 13, 14]), "level5 rarity0 iStats 序列 = %s" % [got0])
	# 合计 = 各级四维之和
	var sum := 0
	for st in s5["steps"]:
		sum += int(st["str"]) + int(st["sta"]) + int(st["int"]) + int(st["agi"])
	_ok(int(s5["str"]) + int(s5["sta"]) + int(s5["int"]) + int(s5["agi"]) == sum,
		"level 汇总应等于逐级之和")
	# 单调：高等级总四维更大
	var lo := UnitGenerator.get_stats_by_level(0, 1, 3, _rng)
	var hi := UnitGenerator.get_stats_by_level(0, 5, 3, _rng)
	var tlo: int = int(lo["str"]) + int(lo["sta"]) + int(lo["int"]) + int(lo["agi"])
	var thi: int = int(hi["str"]) + int(hi["sta"]) + int(hi["int"]) + int(hi["agi"])
	_ok(thi > tlo, "5 级总四维应高于 1 级（%d vs %d）" % [thi, tlo])
	print("[TEST] 等级路径（base=20，rarityBaseSP=[10,11,13,15]）正确")


# ── Quest 辅助 ──

func _test_quest_helper() -> void:
	var q := {"EnemyStats": 120, "EnemyFormation": 1, "EnemyUnits": 3}
	_ok(UnitGenerator.quest_enemy_stats(q) == 120, "EnemyStats 读取")
	_ok(UnitGenerator.quest_enemy_formation(q) == 1, "EnemyFormation 读取")
	_ok(UnitGenerator.quest_enemy_units(q) == 3, "EnemyUnits 读取")
	# 组队：3 个单位，每个四维和 ≈ iStats × 该档权重和（thief[1] 会到 1.1 倍）
	var units := UnitGenerator.generate_units_quest(1, 3, 120, _rng)
	_ok(units.size() == 3, "应生成 3 个单位，实得 %d" % units.size())
	for u in units:
		var rows := UnitGenerator.weights_of(String(u["class_type"]))
		var wsum := 0.0
		for x in rows[int(u["i_stat_type"])]:
			wsum += float(x)
		var expect := 120.0 * wsum
		var total: int = int(u["str"]) + int(u["sta"]) + int(u["int"]) + int(u["agi"])
		_ok(total <= int(ceil(expect)) and total >= int(floor(expect)) - 4,
			"单位四维和=%d 应≈%.1f（%s t%d）" % [total, expect, u["class_type"], u["i_stat_type"]])
	# iUnits 超过队形行长度时夹取，不崩
	var many := UnitGenerator.generate_units_quest(0, 8, 100, _rng)
	_ok(many.size() == 8, "夹取后仍应输出 8 个")
	# iUnits=0 → 空
	_ok(UnitGenerator.generate_units_quest(0, 0, 100, _rng).is_empty(), "0 单位应为空")
	print("[TEST] GenerateUnitsQuest 组队正确")


# ── 已知命名单位：如实记录无法反推 ──

func _test_named_units_not_reproducible() -> void:
	# units.json 里 12 个命名单位带四维；穷举 5 类 × 3 档 × iStats 1..1000 均无解，
	# 说明它们不走 UnitGenerator（来自 SWF/手工）。此处仅记录该结论，不做编造匹配。
	var irvine := {"str": 33, "sta": 19, "int": 11, "agi": 27}
	var total: int = irvine["str"] + irvine["sta"] + irvine["int"] + irvine["agi"]
	_ok(total == 90, "Irvine 四维和应为 90")
	var matched := 0
	for cid in [0, 3, 8, 10, 15]:
		for st in range(3):
			for i_stats in range(1, 1001):
				var d := UnitGenerator.generate_data(cid, i_stats, st)
				if int(d["str"]) == irvine["str"] and int(d["sta"]) == irvine["sta"] \
						and int(d["int"]) == irvine["int"] and int(d["agi"]) == irvine["agi"]:
					matched += 1
	_ok(matched == 0,
		"Irvine (33/19/11/27) 不应被 UnitGenerator 公式命中，实得 %d 个匹配" % matched)
	print("[TEST] unique_irvine 无法由 UnitGenerator 反推（已穷举验证，符合预期）")


# ── 端到端：四维喂给 UnitStats 能得到合法战斗数值 ──

func _test_downstream_unit_stats() -> void:
	# 取 UnitEnum 名 → units.json 的 snake_case 分支键（UnitStats.find_branch 内部已归一化）
	var cases := [
		[0, "knight", 100], [3, "warrior", 100], [10, "archer", 100],
		[15, "magician", 100], [8, "thief", 100],
	]
	for c in cases:
		var cid: int = c[0]
		var branch_key: String = c[1]
		var i_stats: int = c[2]
		var d := UnitGenerator.generate_data(cid, i_stats, 1)
		var battle := UnitStats.compute(branch_key,
			float(d["str"]), float(d["sta"]), float(d["int"]), float(d["agi"]))
		_ok(not battle.is_empty(), "%s 无战斗分支" % branch_key)
		_ok(float(battle["max_hp"]) > 0.0, "%s HP 应为正，实得 %s" % [branch_key, battle["max_hp"]])
		_ok(float(battle["p_atk"]) > 0.0, "%s P_Atk 应为正，实得 %s" % [branch_key, battle["p_atk"]])
	print("[TEST] 四维 → UnitStats.compute 端到端可用（HP/ATK 均为正）")
