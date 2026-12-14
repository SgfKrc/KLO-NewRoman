extends SceneTree
## 招募系统 headless 测试：
##   godot --headless --path <project> --script res://tests/test_recruitment.gd
##
## 本轮（经济细节补齐）后的语义：
##   - RecUnits{Place} = 该地点的**可招募物种池**（UnitEnum id），不是"候选等级列表"
##   - 候选 = 从池里按随机下标无放回抽 min(numOfUnitIn{Place}, 池长) 个
##   - 等级 = GetLevel(游戏年/月, 职业 tier)；工资 = (rarity*level + level² + rand(1..3))*100 + tier*1000
##   - 稀有度是逐单位字段，没有"等级→稀有度"规则 → rarity_label 仍是 null

const RecruitmentSystem := preload("res://scripts/systems/recruitment_system.gd")
const UFS := preload("res://scripts/systems/upgrade_facility_system.gd")
const Days := preload("res://scripts/systems/day_loop_system.gd")
const ClassAdv := preload("res://scripts/systems/classadv_system.gd")

var data: Dictionary = {}
var _fails := 0


func _check(cond: bool, msg: String = "") -> void:
	if cond:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _initialize() -> void:
	data = RecruitmentSystem.data()
	_check(not data.is_empty(), "recruitment.json 缺失")
	_test_data_shape()
	_test_pools()
	_test_unlock()
	_test_facility_bridge()
	_test_levels()
	_test_salary()
	_test_candidates()
	_test_start_and_advance()
	_test_stats()
	_test_recruit()
	_test_rarity_and_unique()
	_test_save_roundtrip()
	_test_calendar_search()
	_test_natural_unique()
	_test_heroes()
	_test_full_roster()
	if _fails > 0:
		print("[TEST] recruitment FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] recruitment ALL PASS")
	quit()


func _rng(seed_value: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	return r


func _test_data_shape() -> void:
	var ids := RecruitmentSystem.place_ids()
	_check(ids == ["urban", "forest", "mountain", "city"], "4 个地点按固定顺序，实际 %s" % str(ids))
	_check(RecruitmentSystem.days_of("urban") == 5, "乡镇 5 天（图集卡面 5 D）")
	_check(RecruitmentSystem.days_of("forest") == 8, "森林 8 天")
	_check(RecruitmentSystem.days_of("mountain") == 9, "山地 9 天")
	_check(RecruitmentSystem.days_of("city") == 10, "城市 10 天")
	_check(RecruitmentSystem.gold_of("urban") == 500, "乡镇 -500 金")
	_check(RecruitmentSystem.gold_of("forest") == 800, "森林 -800 金")
	_check(RecruitmentSystem.gold_of("mountain") == 1200, "山地 -1200 金")
	_check(RecruitmentSystem.gold_of("city") == 1500, "城市 -1500 金")
	_check(RecruitmentSystem.search_window_days() == 7, "结果保留 7 天（教程文案 within 7 days）")

	# UnitEnum 表（dump.cs TDI 4048）：47 项
	var enum_table: Dictionary = data.get("unit_enum", {})
	_check(enum_table.size() == 47, "UnitEnum 应有 47 项，实际 %d" % enum_table.size())
	_check(String(enum_table.get("0", "")) == "knight")
	_check(String(enum_table.get("3", "")) == "warrior")
	_check(String(enum_table.get("8", "")) == "thief")
	_check(String(enum_table.get("10", "")) == "archer")
	_check(String(enum_table.get("15", "")) == "magician")
	_check(String(enum_table.get("46", "")) == "android_guy")
	_check(RecruitmentSystem.unit_enum_id_of("knight") == 0)
	_check(RecruitmentSystem.unit_enum_id_of("warrior") == 3)
	_check(RecruitmentSystem.unit_enum_id_of("thief") == 8)
	_check(RecruitmentSystem.unit_enum_id_of("archer") == 10)
	_check(RecruitmentSystem.unit_enum_id_of("magi") == 15)
	_check(RecruitmentSystem.class_key_of(0) == "knight")
	_check(RecruitmentSystem.class_key_of(46) == "android_guy")

	# class→tier：GetLevel 的两张常量表（0x1047380/0x1047440），与 units.json 的 tier 一致
	_check(RecruitmentSystem.class_tier(0) == 1, "Knight = T1")
	_check(RecruitmentSystem.class_tier(3) == 1, "Warrior = T1")
	_check(RecruitmentSystem.class_tier(10) == 1, "Archer = T1")
	_check(RecruitmentSystem.class_tier(15) == 1, "Magician = T1")
	_check(RecruitmentSystem.class_tier(4) == 2, "Lancer = T2")
	_check(RecruitmentSystem.class_tier(8) == 2, "Thief = T2")
	_check(RecruitmentSystem.class_tier(2) == 3, "Kurestal Knight = T3")
	_check(RecruitmentSystem.class_tier(46) == 3, "AndroidGuy = T3")

	# 稀有度：枚举/base_sp 有据；名称/颜色仍是 null
	var sp: Array = RecruitmentSystem.rarity_base_sp()
	_check(sp.size() == 4 and int(sp[0]) == 10 and int(sp[1]) == 11 and int(sp[2]) == 13 and int(sp[3]) == 15,
		"rarityBaseSP = [10,11,13,15]，实际 %s" % str(sp))
	_check(RecruitmentSystem.rarity_count() == 4)
	_check(RecruitmentSystem.rarity_label(0) == null, "稀有度显示名未导出（应为 null）")
	_check(RecruitmentSystem.rarity_enum_name(0) == "common", "RarityEnum.Common=0")
	_check(RecruitmentSystem.rarity_enum_name(3) == "unique", "RarityEnum.Unique=3")
	_check(RecruitmentSystem.rarity_color_name(0) == "RarityCommon")
	_check(RecruitmentSystem.rarity_color_name(3) == "RarityUnique")
	_check(data["rarity"].get("level_rule") == null, "原版没有等级→稀有度规则（必须 null）")

	# 地点场景图（recruitment_*.png 未导入时回退到已有场景图）
	for pid: String in ids:
		var p := RecruitmentSystem.get_place(pid)
		_check(String(p.get("scene_fallback", "")) != "", "%s 需要回退背景" % pid)
		_check(RecruitmentSystem.place_name(pid) == String(p["name_zh"]))
	print("[TEST] recruitment data_shape ok (4 地点 / UnitEnum 47 / tier 47)")


func _test_pools() -> void:
	# 池 = ctor 常量块（0x5FD1D8），与 save_schema 的 RecUnits* 样本逐位一致
	var urban := RecruitmentSystem.pool_of("urban")
	_check(urban.size() == 20, "乡镇池 20 段，实际 %d" % urban.size())
	_check(urban.count(3) == 14 and urban.count(10) == 6, "乡镇池 = Warrior×14 + Archer×6，实际 %s" % str(urban))
	var forest := RecruitmentSystem.pool_of("forest")
	_check(forest.count(3) == 6 and forest.count(10) == 14, "森林池 = Warrior×6 + Archer×14")
	var mountain := RecruitmentSystem.pool_of("mountain")
	_check(mountain.count(3) == 2 and mountain.count(10) == 4 and mountain.count(15) == 14,
		"山地池 = Warrior×2 + Archer×4 + Magician×14")
	var city := RecruitmentSystem.pool_of("city")
	_check(city.size() == 21, "城市池实存 21 段（原版数据不一致，如实收录），实际 %d" % city.size())
	_check(city.count(0) == 5 and city.count(3) == 5 and city.count(8) == 1
		and city.count(10) == 5 and city.count(15) == 5, "城市池构成不符")
	# 池串 == 存档样本
	_check(RecruitmentSystem.pool_string("urban")
		== "3/3/3/3/3/3/3/3/3/3/3/3/3/3/10/10/10/10/10/10", "乡镇池串应等于存档样本")
	_check(RecruitmentSystem.pool_string("city") == String(RecruitmentSystem.get_place("city")["rec_units_raw"]))
	# 年 2 / 年 3 追加（AddYear2Units/AddYear3Units，逐项 append 无判重）
	var y1 := RecruitmentSystem.pool_of("urban", 1)
	var y2 := RecruitmentSystem.pool_of("urban", 2)
	var y3 := RecruitmentSystem.pool_of("urban", 3)
	_check(y2.size() == y1.size() + 5, "年 2 追加 5 项，实际 %d" % (y2.size() - y1.size()))
	_check(y3.size() == y2.size() + 5, "年 3 再追加 5 项")
	_check(RecruitmentSystem.pool_of("city", 3).size() == 21 + 6 + 8, "城市年 3 池 = 21+6+8")
	# 候选数量 = min(numOfUnitIn{Place}, 池长)（ctor 0xD4/0xD8/0xDC/0xE0 = 3/4/4/5）
	_check(RecruitmentSystem.candidate_count_of("urban") == 3, "乡镇 min(3,20)=3")
	_check(RecruitmentSystem.candidate_count_of("forest") == 4, "森林 min(4,20)=4")
	_check(RecruitmentSystem.candidate_count_of("mountain") == 4, "山地 min(4,20)=4")
	_check(RecruitmentSystem.candidate_count_of("city") == 5, "城市 min(5,21)=5")
	_check(int(RecruitmentSystem.get_place("urban")["call_count"]) == 3, "numOfUnitInVillage = 0xD4 段 = 3（0xD0 段是 uniqueAndroidGuy=46）")
	print("[TEST] recruitment pools ok (20/20/20/21 段, 抽 3/4/4/5 个)")


func _test_unlock() -> void:
	_check(RecruitmentSystem.unlock_ok("urban", {}), "乡镇无门槛")
	_check(not RecruitmentSystem.unlock_ok("forest", {}), "森林未解锁")
	_check(RecruitmentSystem.unlock_ok("forest", {"admin": 0}), "行政办公室 LV1 解锁森林")
	_check(RecruitmentSystem.unlock_ok("mountain", {"admin": 0}), "LV1 解锁山地")
	_check(not RecruitmentSystem.unlock_ok("city", {"admin": 0}), "城市需 LV2")
	_check(RecruitmentSystem.unlock_ok("city", {"admin": 1}))
	_check(RecruitmentSystem.unlock_text("city") == "需行政办公室 2 级")
	_check(RecruitmentSystem.facility_level({"admin": 1}) == 2, "count=1 即 LV2")
	_check(RecruitmentSystem.facility_level({}) == 0, "未升级 = LV0")
	_check(RecruitmentSystem.unlock_text("urban") == "", "乡镇无解锁文案")
	_check(not RecruitmentSystem.unlock_ok("nowhere", {}))
	print("[TEST] recruitment unlock ok (forest/mountain LV1, city LV2)")


## A3：招募门槛读的必须是升级设施的同一个存档键（upgrade_facility），旧键 facilities 只读兼容。
func _test_facility_bridge() -> void:
	_check(UFS.SAVE_KEY == "upgrade_facility", "设施事实源键应与升级设施写入方一致")
	# 行政厅 LV1（count 0）→ 森林/山地解锁，城市仍锁
	var save := {"upgrade_facility": {"admin": 0, "training": -1, "battle": -1, "quest": -1}}
	var fac1 := UFS.state_from_save(save)
	_check(int(fac1["admin"]) == 0)
	_check(RecruitmentSystem.unlock_ok("forest", fac1), "upgrade_facility.admin=0 应解锁森林")
	_check(RecruitmentSystem.unlock_ok("mountain", fac1), "upgrade_facility.admin=0 应解锁山地")
	_check(not RecruitmentSystem.unlock_ok("city", fac1), "城市仍需 LV2")
	_check(RecruitmentSystem.facility_level(fac1) == 1, "count=0 显示 LV1")
	# 行政厅 LV2（count 1）→ 城市解锁
	save["upgrade_facility"]["admin"] = 1
	var fac2 := UFS.state_from_save(save)
	_check(RecruitmentSystem.unlock_ok("city", fac2), "upgrade_facility.admin=1 应解锁城市")
	_check(RecruitmentSystem.facility_level(fac2) == 2)
	# 旧键 facilities（历史 F1 调试写入）只读兼容，读回同样生效
	_check(RecruitmentSystem.unlock_ok("forest", UFS.state_from_save({"facilities": {"admin": 0}})),
		"旧键 facilities 应能读回（旧档兼容）")
	# 未写的键 = 全锁（除了无门槛的乡镇）
	_check(not RecruitmentSystem.unlock_ok("forest", UFS.state_from_save({})))
	print("[TEST] recruitment facility_bridge ok (读 upgrade_facility, 旧键只读兼容)")


func _test_levels() -> void:
	# GetLevel：1810 → 1/2、1811 → 3/4、1812 → 5/6，其它年 6；tier 2/3 下限 5
	_check(RecruitmentSystem.level_for(3, 1810, 1) == 1, "1810 上半年 T1 = 1 级，实际 %d" % RecruitmentSystem.level_for(3, 1810, 1))
	_check(RecruitmentSystem.level_for(3, 1810, 7) == 2, "1810 下半年 T1 = 2 级")
	_check(RecruitmentSystem.level_for(0, 1810, 12) == 2, "Knight 1810 下半年 = 2")
	_check(RecruitmentSystem.level_for(10, 1811, 1) == 3, "1811 上半年 = 3")
	_check(RecruitmentSystem.level_for(10, 1811, 9) == 4, "1811 下半年 = 4")
	_check(RecruitmentSystem.level_for(15, 1812, 1) == 5, "1812 上半年 = 5")
	_check(RecruitmentSystem.level_for(15, 1812, 6) == 5, "月份 6 不加成（>6 才 +1）")
	_check(RecruitmentSystem.level_for(15, 1812, 7) == 6, "1812 下半年 = 6")
	_check(RecruitmentSystem.level_for(3, 1820, 3) == 6, "未知年份回退 6")
	# tier 下限
	_check(RecruitmentSystem.level_for(4, 1810, 1) == 5, "Lancer(T2) 起码 5 级，实际 %d" % RecruitmentSystem.level_for(4, 1810, 1))
	_check(RecruitmentSystem.level_for(8, 1810, 1) == 5, "Thief(T2) 起码 5 级")
	_check(RecruitmentSystem.level_for(2, 1810, 1) == 5, "Kurestal Knight(T3) 起码 5 级")
	_check(RecruitmentSystem.level_for(3, 1810, 1) == 1, "Warrior(T1) 不受下限影响")
	print("[TEST] recruitment levels ok (年月推等级 + tier 下限 5)")


func _test_salary() -> void:
	# salary = (rarity*level + level² + rand(1..3))*100 + tier*1000
	# Warrior(tier1) Lv4 rarity0 → (16+1..3)*100 + 1000 = 2700..2900
	var got := RecruitmentSystem.salary_for(3, 4, 0, null)
	_check(got >= 2700 and got <= 2900, "T1 Lv4 rank0 工资应在 2700~2900，实际 %d" % got)
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 12345
	var exact := RecruitmentSystem.salary_for(3, 4, 0, rng2)
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 12345
	var roll := rng3.randi_range(1, 3)
	_check(exact == (0 * 4 + 4 * 4 + roll) * 100 + 1 * 1000,
		"工资公式应逐位成立：%d vs %d" % [exact, (0 * 4 + 16 + roll) * 100 + 1000])
	# 稀有度与 tier 参与计算（每项都用同 seed 的新 rng → 同一个 roll）
	var a := RecruitmentSystem.salary_for(3, 4, 1, _rng(99))
	var b := RecruitmentSystem.salary_for(3, 4, 0, _rng(99))
	_check(a - b == 400, "rarity +1 在 Lv4 上应 +400，实际差 %d" % (a - b))
	var t1 := RecruitmentSystem.salary_for(3, 4, 0, _rng(99))
	var t3 := RecruitmentSystem.salary_for(2, 4, 0, _rng(99))
	_check(t3 - t1 == 2000, "tier 3 比 tier 1 多 2000，实际差 %d" % (t3 - t1))
	var r := RecruitmentSystem.salary_range_for(3, 4, 0)
	_check(int(r[0]) == 2700 and int(r[1]) == 2900, "Lv4 T1 区间应为 2700~2900，实际 %s" % str(r))
	print("[TEST] recruitment salary ok (公式逐位成立, tier/rarity 参与)")


func _test_candidates() -> void:
	# 候选数量与池抽取
	var urban := RecruitmentSystem.generate_candidates("urban")
	_check(urban.size() == 3, "乡镇 3 个候选，实际 %d" % urban.size())
	var seen_slots := {}
	for c: Dictionary in urban:
		_check(not bool(c["empty"]), "候选不该有空槽（原版没有空槽概念）")
		_check(int(c["unit_enum"]) in [3, 10], "乡镇候选只应来自池 {3,10}，实际 %d" % int(c["unit_enum"]))
		_check(not seen_slots.has(int(c["slot"])), "slot 应唯一")
		seen_slots[int(c["slot"])] = true
		_check(String(c["class_key"]) == RecruitmentSystem.class_key_of(int(c["unit_enum"])))
	var forest := RecruitmentSystem.generate_candidates("forest")
	_check(forest.size() == 4, "森林 4 个候选，实际 %d" % forest.size())
	var city := RecruitmentSystem.generate_candidates("city")
	_check(city.size() == 5, "城市 5 个候选，实际 %d" % city.size())
	for c: Dictionary in city:
		_check(int(c["unit_enum"]) in [0, 3, 8, 10, 15], "城市候选应来自池 {0,3,8,10,15}")
	# 候选数固定为 min(call_count, 池长)：池随年份变长，但村只抽 3 个
	var y3u := RecruitmentSystem.generate_candidates("urban", null, 1812, 7)
	_check(y3u.size() == 3, "1812 年乡镇仍抽 3 个（call_count=3），实际 %d" % y3u.size())
	# 等级按年推
	for c: Dictionary in RecruitmentSystem.generate_candidates("urban", null, 1810, 1):
		_check(int(c["level"]) == 1, "1810 上半年乡镇候选都是 1 级，实际 %d" % int(c["level"]))
	for c: Dictionary in RecruitmentSystem.generate_candidates("city", null, 1812, 9):
		if int(c["unit_enum"]) == 8:
			_check(int(c["level"]) == 6, "1812 下半年 Thief = 6")
		elif int(c["unit_enum"]) in [0, 3, 10, 15]:
			_check(int(c["level"]) == 6, "1812 下半年 T1 = 6")
	# 工资区间
	for c: Dictionary in city:
		var rg: Array = c["salary_range"]
		_check(int(c["salary"]) >= int(rg[0]) and int(c["salary"]) <= int(rg[1]), "候选工资应落在区间内")
		_check(c["rarity"] == null and bool(c["salary_rarity_assumed"]), "稀有度未知必须显式标记")
	print("[TEST] recruitment candidates ok (3/4/5 个, 池内取值, 等级与工资有据)")


func _test_start_and_advance() -> void:
	var st := RecruitmentSystem.new_state()
	_check(int(st["place"]) == -1 and not bool(st["searching"]), "初始状态")
	var poor := RecruitmentSystem.can_start(st, "urban", 100, {})
	_check(not bool(poor["ok"]) and String(poor["reason"]) == "no_gold")
	var locked := RecruitmentSystem.can_start(st, "forest", 9999, {})
	_check(not bool(locked["ok"]) and String(locked["reason"]) == "locked")
	var r := RecruitmentSystem.start_search(st, "urban", 1000, {})
	_check(bool(r["ok"]))
	_check(int(r["gold"]) == 500, "扣 500 金，剩 %d" % int(r["gold"]))
	var s: Dictionary = r["state"]
	_check(bool(s["searching"]) and int(s["days_left"]) == 5 and int(s["days_total"]) == 5)
	_check(String(RecruitmentSystem.can_start(s, "forest", 9999, {"admin": 0})["reason"]) == "already_searching")
	var a1 := RecruitmentSystem.advance_days(s, 4)
	_check(not bool(a1["completed"]))
	_check(int(a1["state"]["days_left"]) == 1)
	var a2 := RecruitmentSystem.advance_days(a1["state"], 1)
	_check(bool(a2["completed"]))
	_check(not bool(a2["state"]["searching"]))
	_check(int(a2["state"]["window_days"]) == 7)
	_check(Array(a2["state"]["candidates"]).size() == 3, "乡镇 3 个候选")
	var a3 := RecruitmentSystem.advance_days(a2["state"], 7)
	_check(Array(a3["state"]["candidates"]).is_empty(), "7 天后结果清空")
	_check(int(a3["state"]["window_days"]) == 0)
	print("[TEST] recruitment start/advance ok (5 天搜索 + 7 天窗口)")


func _test_stats() -> void:
	var cands := RecruitmentSystem.generate_candidates("mountain")
	_check(cands.size() == 4)
	var any: Dictionary = cands[0]
	var st := RecruitmentSystem.candidate_stats(any)
	for k: String in ["str", "sta", "int", "agi", "level", "unit_enum", "steps"]:
		_check(st.has(k), "四维结果应含 %s" % k)
	_check(int(st["level"]) == int(any["level"]))
	var sum := int(st["str"]) + int(st["sta"]) + int(st["int"]) + int(st["agi"])
	_check(sum > 0)
	_check(bool(st["rarity_assumed"]), "稀有度未知 → 必须标记 rarity_assumed")
	_check(RecruitmentSystem.candidate_stats({"empty": true, "level": 0}).is_empty())
	print("[TEST] recruitment stats ok (level=%d sum=%d)" % [int(st["level"]), sum])


func _test_recruit() -> void:
	var r := RecruitmentSystem.start_search(RecruitmentSystem.new_state(), "forest", 5000, {"admin": 0})
	var s: Dictionary = r["state"]
	s = RecruitmentSystem.advance_days(s, 8)["state"]
	var cands: Array = s["candidates"]
	_check(cands.size() == 4, "森林结果 4 个")
	var salary := int(cands[0]["salary"])
	_check(not RecruitmentSystem.recruit(s, 0).ok, "未传钱包不能免费签约")
	var rec := RecruitmentSystem.recruit(s, 0, 20, 0, _rng(1), salary)
	_check(rec.gold == 0, "替补签约允许恰好付清")
	_check(bool(rec["ok"]), "招募应成功（reason=%s）" % String(rec["reason"]))
	_check(int(rec["state"]["total_recruited"]) == 1)
	_check(Array(rec["state"]["candidates"]).size() == 3, "候选被取走一个")
	var unit: Dictionary = rec["unit"]
	_check(String(unit["unit_id"]) != "")
	_check(int(unit["salary"]) == salary, "工资写入单位记录")
	_check(int(rec["cost"]) == salary, "招募花费 = 该单位工资（Recruit: Gold >= Salary）")
	# 金币判定与原版一致
	var poor := RecruitmentSystem.recruit(s, 0, 0, 0, null, salary - 1)
	_check(not bool(poor["ok"]) and String(poor["reason"]) == "no_gold", "金币不足该单位工资 → 不能招")
	var rich := RecruitmentSystem.recruit(s, 0, 0, 0, null, salary + 500)
	_check(bool(rich["ok"]) and int(rich["gold"]) == 500, "够钱则扣工资，剩 %d" % int(rich["gold"]))
	# 越界 / 编队上限
	_check(not bool(RecruitmentSystem.recruit(s, 99)["ok"]))
	_check(String(RecruitmentSystem.recruit(s, 0, 20, 20)["reason"]) == "roster_full")
	print("[TEST] recruitment recruit ok (招募付款 = 工资 %d)" % salary)


func _test_rarity_and_unique() -> void:
	var uniq: Dictionary = data.get("unique_units", {})
	var list: Array = uniq.get("list", [])
	_check(list.size() == 13, "13 个 unique*，实际 %d" % list.size())
	var by_place := {}
	for u: Dictionary in list:
		by_place[String(u["place"])] = int(by_place.get(String(u["place"]), 0)) + 1
		_check(u.has("ctor_value"), "%s 缺少 ctor 常量值" % String(u.get("field", "")))
		_check(String(u.get("enable_flag", "")).begins_with("isUni"), "%s 缺少启用开关名" % String(u.get("field", "")))
		_check(int(u.get("rarity", -1)) == 3, "%s 应是 RarityEnum.Unique=3" % String(u.get("field", "")))
		_check(u.get("activation_days") == null, "%s activation_days 未导出应为 null" % String(u.get("field", "")))
	_check(int(by_place.get("urban", 0)) >= 1 and int(by_place.get("city", 0)) >= 1)
	_check(int(by_place.get("urban", 0)) == 1 and int(by_place.get("forest", 0)) == 4
		and int(by_place.get("mountain", 0)) == 3 and int(by_place.get("city", 0)) == 5,
		"按地点 1/4/3/5 登记，实际 %s" % str(by_place))
	# ctor_value 语义未定 → 只登记，不参与规则
	_check(String(uniq.get("_confidence", "")).contains("todo"))
	# 机制：反汇编证据 + 一次性 + 每次最多 1 个
	var mech: Dictionary = uniq.get("mechanism", {})
	_check(not mech.is_empty(), "应登记 unique 投放机制")
	_check(String(mech.get("_confidence", "")).contains("high"), "机制置信度应含 high（反汇编）")
	_check(int(mech.get("max_per_search", 0)) == 1, "每次搜索结果最多 1 个 unique")
	_check(mech.get("event_duration_day") == null, "eventDurationDay 未导出 → null")
	_check(String(mech.get("lancer_spearman_extra", "")).contains("5"), "Lancer/Spearman 应有 5% 概率门记录")
	# 默认不投放（原版 cctor 全部开关为 false）
	for c: Dictionary in RecruitmentSystem.generate_candidates("city", _rng(1)):
		_check(c.get("unique") == null, "未激活时不应投放 unique")
	# 激活后投放且放 slot 0
	var st: Dictionary = RecruitmentSystem.activate_unique(RecruitmentSystem.new_state(), "unique_irvine")["state"]
	var cands := RecruitmentSystem.generate_candidates("city", _rng(1), -1, -1, -1,
		{"unique_enabled": RecruitmentSystem.unique_enabled_of(st)})
	_check(cands.size() == 5, "投放 unique 后总数不变（1 unique + 4 普通）")
	_check(cands[0].get("unique") != null, "unique 应在 slot 0")
	_check(String((cands[0]["unique"] as Dictionary).get("unit_id", "")) == "unique_irvine")
	print("[TEST] recruitment unique ok (13 个 / 1:4:3:5 按地点 / 激活才投放)")


func _test_save_roundtrip() -> void:
	var started: Dictionary = RecruitmentSystem.start_search(
		RecruitmentSystem.new_state(), "urban", 2000, {})["state"]
	var st: Dictionary = RecruitmentSystem.advance_days(started, 5)["state"]
	st.candidates[0]["preview_stats"] = RecruitmentSystem.candidate_stats(st.candidates[0], _rng(12))
	var d := RecruitmentSystem.to_save_dict(st)
	_check(d.has("RecRecruitmentPlace") and d.has("RecRecruitmentDays"))
	_check(d.has("RecBaseRecruitmentDays") and d.has("RecIsSearching"))
	_check(d.has("RecUnitsFound") and d.has("RecUnitsVillage"), "字段名对齐原版键")
	# RecUnits{Place} 写的是**池**（原版存的就是池，与存档样本逐位一致）
	_check(String(d["RecUnitsVillage"]) == RecruitmentSystem.pool_string("urban"),
		"RecUnitsVillage 应是地点池")
	_check(String(d["RecUnitsVillage"])
		== "3/3/3/3/3/3/3/3/3/3/3/3/3/3/10/10/10/10/10/10", "池串应等于存档样本")
	# RecUnitsFound 才是本次候选
	var found_parts: PackedStringArray = String(d["RecUnitsFound"]).split("/", false)
	_check(found_parts.size() == 3, "RecUnitsFound 应含 3 个候选 id，实际 %d" % found_parts.size())
	var back := RecruitmentSystem.from_save_dict(d)
	_check(int(back["place"]) == RecruitmentSystem.place_index("urban"))
	_check(Array(back["candidates"]).size() == 3)
	_check(RecruitmentSystem.place_of_state(back) == "urban")
	_check(int(back["candidates"][0]["level"]) == 1, "回读应保留候选等级")
	var hired := RecruitmentSystem.recruit(back, 0, 0, 0, null, 5000)
	_check(hired.unit.stats == st.candidates[0].preview_stats, "存读档后招募应沿用候选预览属性")
	d.erase("_candidates")
	_check(RecruitmentSystem.from_save_dict(d).candidates.size() == 3, "兼容旧版职业编号存档")
	d.RecUniCharacterFound = 1
	_check(not RecruitmentSystem.from_save_dict(d).unique_found, "旧存档只有职业编号不能伪造独特身份")
	d._window_days = 0
	_check(RecruitmentSystem.from_save_dict(d).candidates.is_empty(), "过期旧名单不能重新签约")
	# 空输入不炸
	var empty := RecruitmentSystem.from_save_dict({})
	_check(empty.has("candidates") and Array(empty["candidates"]).is_empty())
	print("[TEST] recruitment save roundtrip ok (池=RecUnits*, 候选=RecUnitsFound)")


func _search(save: Dictionary, place: String) -> Dictionary:
	var start := RecruitmentSystem.start_search(RecruitmentSystem.new_state(), place, int(save.gold), {"admin": 1})
	_check(start.ok, "搜索应成功 %s" % place)
	save.gold = start.gold
	save.recruitment = RecruitmentSystem.to_save_dict(start.state)
	Days.advance(RecruitmentSystem.days_of(place), {"save": save, "rng": _rng(412)})
	var state := RecruitmentSystem.from_save_dict(save.recruitment)
	RecruitmentSystem.load_unique_state(state, save, RecruitmentSystem.dlc_for_save(save))
	return state


func _test_calendar_search() -> void:
	for test: Array in [[1, 6, 1810, 7], [1, 12, 1811, 1], [2, 12, 1812, 1], [3, 6, 1812, 7]]:
		var save := {"calendar": Days.new_calendar(test[0], test[1], 4, 3), "gold": 3500}
		var start := RecruitmentSystem.start_search(RecruitmentSystem.new_state(), "urban", save.gold)
		save.recruitment = RecruitmentSystem.to_save_dict(start.state)
		Days.advance(2, {"save": save})
		save = JSON.parse_string(JSON.stringify(save))
		Days.advance(4, {"save": save, "rng": _rng(133)})
		var state := RecruitmentSystem.from_save_dict(save.recruitment)
		_check(state.window_days == 6, "读档后批量推进应扣除完成后的等待日")
		var pool_year := RecruitmentSystem.pool_year_for(test[2])
		_check(save.recruitment.RecUnitsVillage == RecruitmentSystem.pool_string("urban", pool_year), "年度池落盘")
		var expected := RecruitmentSystem.generate_candidates("urban", _rng(133), test[2], test[3])
		_check(state.candidates == expected, "用结果送达当天年月生成名单 %s" % str(test))
	var before := {"calendar": Days.new_calendar(1, 6, 4, 2), "gold": 3500}
	var last_day := _search(before, "urban")
	Days.advance(1, {"save": before})
	_check(before.calendar.month == 7 and before.recruitment._candidates == last_day.candidates,
		"结果在六月末生成，七月不重掷")
	print("[TEST] recruitment calendar ok")


func _test_natural_unique() -> void:
	var save := {"day": 1, "gold": 20000}
	Days.advance(22, {"save": save})
	var early := save.duplicate(true)
	_check(not _search(early, "urban").unique_found, "未满 28 天不能提前投放")
	Days.advance(1, {"save": save})
	var state := _search(save, "urban")
	_check(state.unique_found, "首次进招募前的日程和搜索完成当天均计入")
	if not state.unique_found:
		return
	var candidate: Dictionary = state.candidates[0]
	_check(candidate.unique.unit_id == "unique_corthello" and candidate.preview_stats.sta == 25, "原版独特按命名实例入队")
	Days.advance(7, {"save": save})
	state = _search(save, "urban")
	_check(state.unique_found, "未签约过期后可再遇")
	var signed := RecruitmentSystem.recruit(state, 0, 9, 0, null, int(save.gold))
	_check(signed.ok and signed.state.unique_owned.has("unique_corthello"), "正常签约后归档")
	save.recruitment_roster = [signed.unit]
	save.erase("recruitment_unique")
	_check(not _search(save, "urban").unique_found, "兼容仅有雇员档案的旧档，不重复发放")
	_check(RecruitmentSystem.advance_unique_days(RecruitmentSystem.new_state(), 10000).activated.size() == 11,
		"原版十一位有映射的独特伙伴都能自然激活")
	print("[TEST] recruitment natural unique ok")


func _test_heroes() -> void:
	var dlc := RecruitmentSystem.dlc_for_save({"dlc_enabled": "magna_germania"})
	var scenarios := {
		"gotz": {"league": {"league_id": "village", "match_results": ["win"]}},
		"wallenstein": {"league": {"league_id": "capital", "match_results": ["loss", "loss", "loss", "loss", "win"]}, "market": {"trades": 3}},
		"prague_golem": {"dungeon": {"progress": {"dungeon1": 3}}, "kurestal": 30},
		"tilly": {"quests": {"reputation": {"shadow": {"tier": 2}}}},
		"schwarzenberg": {"locations": {"city_03": {"liberated": true}}},
		"plauen": {"league": {"league_id": "city", "match_results": ["loss", "loss", "loss", "win"]}, "quests": {"reputation": {"blade": {"tier": 1}}}},
		"valette": {"league": {"league_id": "city", "match_results": ["loss", "loss", "loss", "loss", "win"]}, "quests": {"reputation": {"shadow": {"tier": 1}}}},
		"jeanne": {"dungeon": {"progress": {"dungeon4": 5}}, "quests": {"reputation": {"blade": {"tier": 3}}}},
		"katrine": {"dungeon": {"progress": {"dungeon3": 4}}, "quests": {"reputation": {"blade": {"tier": 2}}}},
		"gustav": {"dungeon": {"progress": {"dungeon5": 5}}, "quests": {"reputation": {"royal": {"tier": 3}}}},
	}
	_check(RecruitmentSystem.hero_instances(dlc).size() == scenarios.size(), "覆盖全部十杰")
	for hero: Dictionary in RecruitmentSystem.hero_instances(dlc).values():
		var save: Dictionary = scenarios[hero.hero_id].duplicate(true)
		save.dlc_enabled = "magna_germania"
		save.gold = int(hero.recruit_price) + RecruitmentSystem.gold_of(hero.recruit_place)
		var locked := {"gold": save.gold, "dlc_enabled": save.dlc_enabled, "recruitment_unique": {"enabled": [hero.id]}}
		_check(not _search(locked, hero.recruit_place).unique_found, "%s 没有前置战绩，旧开关无效" % hero.hero_id)
		var poor := save.duplicate(true)
		poor.gold -= 1
		_check(not _search(poor, hero.recruit_place).unique_found, "%s 搜索后差一金不能出现" % hero.hero_id)
		var state := _search(save, hero.recruit_place)
		_check(state.unique_found, "%s 满足条件后正常投放" % hero.hero_id)
		if not state.unique_found:
			continue
		var candidate: Dictionary = state.candidates[0]
		_check(candidate.unique.unit_id == hero.id and candidate.unique.display == hero.name_zh, "姓名及实例一致")
		_check(candidate.salary == hero.recruit_price, "十杰签约价应等于表格定价")
		for key: String in RecruitmentSystem.STAT_KEYS:
			_check(candidate.preview_stats[key] == hero.fixed_stats[key], "%s 的 %s 与原表不符" % [hero.hero_id, key])
		_check(candidate.class_key == hero.of_class and candidate.unit_enum >= 0, "职业映射有效")
		var blocked := RecruitmentSystem.recruit(state, 0, 0, 0, null, save.gold, {}, dlc)
		_check(not blocked.ok and blocked.reason == "condition" and blocked.state == state, "复核门槛，失败无副作用")
		save.erase("league")
		var requirements := RecruitmentSystem.requirements_from_save(save, dlc)
		var signed := RecruitmentSystem.recruit(state, 0, 5, 0, null, save.gold, requirements, dlc)
		_check(signed.ok and signed.gold == 0, "%s 跨赛季仍可签约，只付一次" % hero.hero_id)
		if not signed.ok:
			continue
		_check(signed.unit.hero_id == hero.hero_id and signed.unit.stats == candidate.preview_stats, "雇员保留身份和四维")
		_check(ClassAdv.signature_option(signed.unit, dlc).hero_id == hero.hero_id, "进阶识别十杰")
		state.unique_owned = signed.state.unique_owned
		_check(not RecruitmentSystem.recruit(state, 0, 5, 0, null, save.gold, requirements, dlc).ok, "拒绝重复签约")
	print("[TEST] recruitment ten heroes ok")


func _test_full_roster() -> void:
	var save := {
		"dlc_enabled": "magna_germania", "gold": 250000, "kurestal": 30, "day": 42,
		"recruitment_roster": [], "market": {"trades": 3},
		"quests": {"reputation": {"royal": {"tier": 3}, "shadow": {"tier": 3}, "blade": {"tier": 3}}},
		"siege_points": {"city_03": {"captured": true}},
		"dungeon": {"progress": {"dungeon1": 3, "dungeon3": 4, "dungeon4": 5, "dungeon5": 5}},
	}
	var dlc := RecruitmentSystem.dlc_for_save(save)
	save.league = {"league_id": "city", "current_match": 3, "match_results": ["win", "win", "win", "win", "win"]}
	RecruitmentSystem.record_league_wins(save, dlc)
	_check(RecruitmentSystem.requirements_from_save(save, dlc).leagues.is_empty(), "未打场次不可提前计胜")
	for league: String in ["city", "capital", "village"]:
		save.league = {"league_id": league, "match_results": ["win", "win", "win", "win", "win"]}
		RecruitmentSystem.record_league_wins(save, dlc)
	save.erase("league")
	var acquired: Array = []
	for place: String in RecruitmentSystem.place_ids():
		var pool := RecruitmentSystem.unique_pool_of(place, true, dlc)
		for index in pool.size():
			var state := _search(save, place)
			_check(state.unique_found, "%s 第 %d 位独特角色" % [place, index + 1])
			if not state.unique_found:
				return
			_check(state.candidates.size() == RecruitmentSystem.candidate_count_of(place), "独特伙伴占用一个名额")
			var ctx := RecruitmentSystem.requirements_from_save(save, dlc)
			var signed := RecruitmentSystem.recruit(state, 0, acquired.size(), 0, null, save.gold, ctx, dlc)
			_check(signed.ok, "%s 第 %d 位应可签约" % [place, index + 1])
			if not signed.ok:
				return
			var instance: String = signed.unit.unique.unit_id
			_check(not acquired.has(instance), "逐一签约不应重复发放")
			acquired.append(instance)
			save.gold = signed.gold
			save.recruitment_roster.append(signed.unit)
			save.recruitment = RecruitmentSystem.to_save_dict(signed.state)
			RecruitmentSystem.save_unique_state(signed.state, save)
			Days.advance(7, {"save": save})
			save = JSON.parse_string(JSON.stringify(save))
		_check(not _search(save, place).unique_found, "集齐后仅有普通候选")
	_check(acquired.size() == 13, "同一存档可招齐十杰和其余三位独特伙伴")
	print("[TEST] recruitment full roster ok")
