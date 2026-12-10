extends SceneTree
## 升级设施纯逻辑 headless 测试：
##   godot --headless --path <project> --script res://tests/test_upgrade_facility.gd
##
## A3 修复后新增：存档键单一事实源（upgrade_facility）+ 旧键只读兼容 + 行政厅 Lv1/Lv2 → 招募解锁链。

const UFS := preload("res://scripts/systems/upgrade_facility_system.gd")
const RecruitmentSystem := preload("res://scripts/systems/recruitment_system.gd")

var data: Dictionary = {}


func _initialize() -> void:
	data = _load("res://data/upgrade_facility.json")
	assert(not data.is_empty(), "upgrade_facility.json 缺失")
	_test_data_shape()
	_test_initial_state()
	_test_upgrade_flow()
	_test_insufficient_gold()
	_test_effects()
	_test_roundtrip()
	_test_save_key()
	_test_recruit_unlock_chain()
	_test_ui_semantics()
	print("[TEST] upgrade_facility ALL PASS")
	quit()


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _test_data_shape() -> void:
	var cats: Array = UFS.categories_of(data)
	assert(cats.size() == 4, "应有 4 条设施线，实际 %d" % cats.size())
	var expect_ids := ["admin", "training", "battle", "quest"]
	for i in cats.size():
		var c: Dictionary = cats[i]
		assert(String(c["id"]) == String(expect_ids[i]), "第 %d 条应是 %s" % [i, expect_ids[i]])
		assert(int(c["type"]) == i, "%s type 应等于序位 %d" % [c["id"], i])
		assert((c["items"] as Array).size() == 4, "%s 应有 4 级" % c["id"])
		var costs: Array = c["costs"]
		var cost_ints: Array = []
		for v in costs:
			cost_ints.append(int(v))
		assert(cost_ints == [1500, 3000, 20000, 50000],
			"%s 费用应为 APK 实值 [1500,3000,20000,50000]，实际 %s" % [c["id"], str(cost_ints)])
	# 16 个 UpgradeItem 全唯一
	var seen := {}
	for c in cats:
		for it in c["items"]:
			var nm := String(it["item"])
			assert(not seen.has(nm), "重复 UpgradeItem: %s" % nm)
			seen[nm] = true
			assert(not String(it["title_en"]).is_empty(), "%s 缺少 title_en" % nm)
			assert(not String(it["icon_sprite"]).is_empty(), "%s 缺少 icon_sprite" % nm)
	assert(seen.size() == 16, "应有 16 个 UpgradeItem，实际 %d" % seen.size())
	print("[TEST] upgrade_facility data_shape ok (4 线 × 4 级, 费用 1500/3000/20000/50000)")


func _test_initial_state() -> void:
	var st := UFS.new_state()
	assert(st.keys().size() == 4)
	for c in UFS.CATEGORIES:
		assert(int(st[c]) == -1, "%s 初值应为 -1（PlayerPrefs 实值）" % c)
		assert(UFS.level_of(st, c) == 0, "%s 初始显示等级应为 0" % c)
		assert(UFS.next_cost(st, data, c) == 1500, "%s 首级费用应为 1500" % c)
	assert(UFS.serialize(st) == "-1,-1,-1,-1", "初始存档串应为 -1,-1,-1,-1")
	assert(UFS.upgraded_count(st) == 0)
	assert(UFS.fully_upgraded_categories(st, data) == 0)
	print("[TEST] upgrade_facility initial ok (-1,-1,-1,-1 / 首级 1500)")


func _test_upgrade_flow() -> void:
	var st := UFS.new_state()
	var gold := 200000
	var spent := 0
	for lv in 4:
		var r := UFS.upgrade(st, data, "admin", gold)
		assert(bool(r["ok"]), "第 %d 次升级应成功（gold=%d）" % [lv + 1, gold])
		st = r["state"]
		gold = int(r["gold"])
		spent += int(r["cost"])
		assert(int(st["admin"]) == lv, "count 应从 -1 递增到 3")
		assert(int(r["level"]) == lv + 1, "显示等级应为 %d" % (lv + 1))
	assert(spent == 1500 + 3000 + 20000 + 50000, "满级总花费应为 53500，实际 %d" % spent)
	assert(UFS.level_of(st, "admin") == 4)
	assert(UFS.is_max(st, data, "admin"))
	assert(UFS.next_cost(st, data, "admin") == -1, "满级 next_cost 应为 -1")
	assert(UFS.raw_next_cost(st, data, "admin") == 999999999, "满级哨兵应为 999999999（反汇编常量）")
	var over := UFS.upgrade(st, data, "admin", 999999)
	assert(not bool(over["ok"]))
	assert(String(over["reason"]) == "max_level")
	# 其它线不受影响
	assert(int(st["training"]) == -1)
	# 全满
	var all := st
	for c in ["training", "battle", "quest"]:
		for lv in 4:
			all = UFS.upgrade(all, data, c, 999999)["state"]
	assert(UFS.upgraded_count(all) == 16, "全满应为 16 级")
	assert(UFS.fully_upgraded_categories(all, data) == 4)
	print("[TEST] upgrade_facility flow ok (admin 满级花费 %d, 哨兵 999999999)" % spent)


func _test_insufficient_gold() -> void:
	var st := UFS.new_state()
	var chk := UFS.can_upgrade(st, data, "quest", 100)
	assert(not bool(chk["ok"]))
	assert(String(chk["reason"]) == "not_enough_gold")
	assert(int(chk["cost"]) == 1500)
	var r := UFS.upgrade(st, data, "quest", 100)
	assert(not bool(r["ok"]))
	assert(int(r["gold"]) == 100, "失败不应扣钱")
	var bad := UFS.can_upgrade(st, data, "no_such", 999999)
	assert(String(bad["reason"]) == "unknown_category")
	print("[TEST] upgrade_facility gold_gate ok (缺 %d)" % int(chk["short"]))


func _test_effects() -> void:
	var st := UFS.new_state()
	var e0 := UFS.effects(st, data)
	assert(int(e0["max_tp_bonus"]) == 0)
	assert(float(e0["siege_loot_multiplier"]) == 1.0)
	assert(not bool(e0["unlock_class_upgrades"]))
	assert((e0["recruit_places"] as Array).is_empty())

	# 行政 4 级：森林/山地 → 城市 → 收入 +20% → 水晶双倍
	for lv in 4:
		st = UFS.upgrade(st, data, "admin", 999999)["state"]
	var e1 := UFS.effects(st, data)
	assert((e1["recruit_places"] as Array) == ["forest", "mountain", "city"], "行政前两级应解锁 three 地点")
	assert(int(e1["territory_income_bonus_pct"]) == 20)
	assert(float(e1["territory_crystal_multiplier"]) == 2.0)

	# 训练 1 级 +3、2 级再 +6 → 累加 9（GetMaxTP 两次 IncreaseMaxTP，gap-fill 反汇编确认）
	st = UFS.upgrade(st, data, "training", 999999)["state"]
	assert(int(UFS.effects(st, data)["max_tp_bonus"]) == 3)
	st = UFS.upgrade(st, data, "training", 999999)["state"]
	assert(int(UFS.effects(st, data)["max_tp_bonus"]) == 9, "第二级应是累加到 9（3+6），非覆盖 6")
	# 训练 3 级解锁进阶训练，4 级效果 ×2
	st = UFS.upgrade(st, data, "training", 999999)["state"]
	assert(bool(UFS.effects(st, data)["unlock_advanced_training"]))
	st = UFS.upgrade(st, data, "training", 999999)["state"]
	assert(float(UFS.training_multiplier(st, data)) == 2.0)

	# 战斗：loot×1.2 / 解锁职业升级 / cost×0.8 / 最终进阶
	st = UFS.upgrade(st, data, "battle", 999999)["state"]
	assert(UFS.apply_siege_loot(1000, st, data) == 1200)
	st = UFS.upgrade(st, data, "battle", 999999)["state"]
	assert(bool(UFS.has_effect(st, data, "unlock_class_upgrades")))
	st = UFS.upgrade(st, data, "battle", 999999)["state"]
	assert(UFS.apply_siege_cost(1000, st, data) == 800)
	var e3 := UFS.effects(st, data)
	assert(not bool(e3["siege_days_multiplier_known"]), "battle3 的天数缩减比例未导出，应标 known=false")
	st = UFS.upgrade(st, data, "battle", 999999)["state"]
	assert(bool(UFS.has_effect(st, data, "unlock_final_class_advancements")))

	# 任务：blade / shadow / 奖励倍率 unknown / 声望 ×2
	st = UFS.upgrade(st, data, "quest", 999999)["state"]
	assert((UFS.effects(st, data)["quest_factions"] as Array) == ["blade"])
	st = UFS.upgrade(st, data, "quest", 999999)["state"]
	st = UFS.upgrade(st, data, "quest", 999999)["state"]
	var qr := UFS.apply_quest_reward(100, st, data)
	assert(not bool(qr["multiplier_known"]), "quest3 的奖励倍率未导出 → 应标未导出")
	assert(int(qr["amount"]) == 100, "未导出倍率时按 1.0 处理，不臆造")
	st = UFS.upgrade(st, data, "quest", 999999)["state"]
	assert(UFS.apply_quest_reputation(10, st, data) == 20)
	assert(float(UFS.effects(st, data)["quest_reputation_multiplier"]) == 2.0)
	print("[TEST] upgrade_facility effects ok (TP+6 / loot×1.2 / cost×0.8 / 声望×2)")


func _test_roundtrip() -> void:
	var st := UFS.new_state()
	st["admin"] = 3
	st["training"] = 0
	st = UFS.parse(UFS.serialize(st))
	assert(int(st["admin"]) == 3)
	assert(int(st["training"]) == 0)
	assert(int(st["battle"]) == -1)
	assert(UFS.serialize(st) == "3,0,-1,-1", "序列化应保持 4 段逗号格式")
	# 脏数据夹取
	var dirty := UFS.parse("9,-5,abc,2")
	assert(int(dirty["admin"]) == 3, ">3 应夹到 3")
	assert(int(dirty["training"]) == -1, "<-1 应夹到 -1")
	assert(int(dirty["battle"]) == -1, "非数字保持初值 -1")
	assert(int(dirty["quest"]) == 2)
	var s := UFS.summary(st, data)
	assert(s.contains("行政厅"), "摘要应含中文类别名")
	print("[TEST] upgrade_facility roundtrip ok (%s)" % UFS.serialize(st))


## A3：存档键单一事实源 = "upgrade_facility"；旧键 facilities / upgrade_facility_raw 只读兼容，
## 写一次就迁移并清掉旧键（不双写）。
func _test_save_key() -> void:
	assert(UFS.SAVE_KEY == "upgrade_facility", "事实源键应是 upgrade_facility（与写入方一致）")
	var save := {}
	UFS.write_to_save(save, {"admin": 1, "training": -1, "battle": -1, "quest": 2})
	assert(save.has("upgrade_facility"), "写入应落 upgrade_facility")
	assert(not save.has("facilities"), "不得同时写旧键 facilities（双写）")
	assert((save["upgrade_facility"] as Dictionary)["admin"] == 1)
	# 读取：字典
	var st := UFS.state_from_save(save)
	assert(int(st["admin"]) == 1 and int(st["quest"]) == 2)
	# 读取：逗号串（旧存档 upgrade_facility_raw）
	var from_raw := UFS.state_from_save({"upgrade_facility_raw": "0,-1,-1,3"})
	assert(int(from_raw["admin"]) == 0 and int(from_raw["quest"]) == 3, "逗号串应能解析")
	# 读取：旧键 facilities（招募界面 F1 曾写这里）
	var legacy := {"facilities": {"admin": 1}}
	assert(int(UFS.state_from_save(legacy)["admin"]) == 1, "旧键 facilities 应能读回")
	# 迁移：读旧键 → 写新键 → 旧键消失
	UFS.write_to_save(legacy, UFS.state_from_save(legacy))
	assert(not legacy.has("facilities"), "迁移后旧键应被删除")
	assert(int((legacy["upgrade_facility"] as Dictionary)["admin"]) == 1)
	# 脏值夹取
	var dirty := UFS.state_from_save({"upgrade_facility": {"admin": 9, "training": -5}})
	assert(int(dirty["admin"]) == 3 and int(dirty["training"]) == -1)
	# 空存档 = 全未升级
	var empty := UFS.state_from_save({})
	assert(UFS.upgraded_count(empty) == 0)
	print("[TEST] upgrade_facility save_key ok (事实源 upgrade_facility, 旧键迁移清零)")


## A3：升级行政厅 Lv1/Lv2 → 森林/山地/城市招募解锁生效（写档后由招募系统读回）。
func _test_recruit_unlock_chain() -> void:
	var save := {}
	var st := UFS.state_from_save(save)
	assert(not RecruitmentSystem.unlock_ok("forest", UFS.state_from_save(save)), "未升级时森林应锁")
	assert(not RecruitmentSystem.unlock_ok("city", UFS.state_from_save(save)), "未升级时城市应锁")
	# Lv1：admin count 0
	var r1 := UFS.upgrade(st, data, "admin", 5000)
	assert(bool(r1["ok"]))
	UFS.write_to_save(save, r1["state"])
	var fac1 := UFS.state_from_save(save)
	assert(RecruitmentSystem.unlock_ok("forest", fac1), "行政厅 Lv1 应解锁森林")
	assert(RecruitmentSystem.unlock_ok("mountain", fac1), "行政厅 Lv1 应解锁山地")
	assert(not RecruitmentSystem.unlock_ok("city", fac1), "城市需要 Lv2")
	assert(RecruitmentSystem.facility_level(fac1) == 1)
	# Lv2：admin count 1
	var r2 := UFS.upgrade(UFS.state_from_save(save), data, "admin", int(r1["gold"]))
	assert(bool(r2["ok"]))
	UFS.write_to_save(save, r2["state"])
	var fac2 := UFS.state_from_save(save)
	assert(RecruitmentSystem.unlock_ok("city", fac2), "行政厅 Lv2 应解锁城市")
	assert(RecruitmentSystem.facility_level(fac2) == 2)
	assert(not save.has("facilities"), "整条链只写 upgrade_facility")
	print("[TEST] upgrade_facility recruit_unlock ok (Lv1→森林/山地, Lv2→城市)")


## UI 语义（Ruffle 实拍重做后新增）：格位三态 / 右栏四元组 / 可升级条数 / 原版名称表。
## 依据：SWF `§_-3-§.returnUpgradeDetails`（i<FacLevel → 0、i>FacLevel → 1、i==FacLevel → 价）
##       与 `§_-0u§.§_-Xb§`（j<FacLevel → upgraded、j==FacLevel → idle、j>FacLevel → locked）。
func _test_ui_semantics() -> void:
	# 1) 三态：0 级 = 第 1 格可买、2..4 锁定
	var st := UFS.new_state()
	assert(UFS.tier_state(st, "admin", 1) == UFS.TIER_IDLE, "0 级时第 1 格是 idle")
	for t in [2, 3, 4]:
		assert(UFS.tier_state(st, "admin", t) == UFS.TIER_LOCKED, "0 级时第 %d 格应 locked" % t)
	# 2) 升 2 级：1、2 已达成，3 可买，4 锁定
	st = UFS.upgrade(st, data, "admin", 999999)["state"]
	st = UFS.upgrade(st, data, "admin", 999999)["state"]
	assert(UFS.level_of(st, "admin") == 2, "两次升级后显示等级 2")
	for t in [1, 2]:
		assert(UFS.tier_state(st, "admin", t) == UFS.TIER_UPGRADED, "已购的第 %d 格应 upgraded" % t)
	assert(UFS.tier_state(st, "admin", 3) == UFS.TIER_IDLE, "当前可买的第 3 格应 idle")
	assert(UFS.tier_state(st, "admin", 4) == UFS.TIER_LOCKED, "第 4 格仍 locked")
	# 3) 满级：4 格全达成，无 idle
	var full := st
	for i in 2:
		full = UFS.upgrade(full, data, "admin", 999999)["state"]
	assert(UFS.is_max(full, data, "admin"))
	for t in [1, 2, 3, 4]:
		assert(UFS.tier_state(full, "admin", t) == UFS.TIER_UPGRADED,
			"满级时第 %d 格应 upgraded（原版无 idle）" % t)

	# 4) 右栏详情四元组：设施名 / 等级名 / 描述 / 费用
	var fresh := UFS.new_state()
	var d1 := UFS.tier_details(fresh, data, "battle", 1)
	assert(String(d1["state"]) == UFS.TIER_IDLE)
	assert(bool(d1["purchasable"]), "第 1 格应可购买")
	assert(int(d1["cost"]) == 1500, "第 1 格费用应为 1500（实拍按钮 −1500 一致）")
	assert(String(d1["title_zh"]) == "丰厚战利", "battle1 中文名应为数据里的丰厚战利")
	assert(not String(d1["desc_zh"]).is_empty(), "描述不能为空")
	assert(UFS.panel_title(data, "battle") == "战斗总部", "右栏标题应是原版设施名")
	assert(int(d1["cost"]) == UFS.next_cost(fresh, data, "battle"), "idle 格费用 = next_cost")
	var dl := UFS.tier_details(fresh, data, "battle", 2)
	assert(String(dl["state"]) == UFS.TIER_LOCKED and not bool(dl["purchasable"]))
	assert(int(dl["cost"]) == -1, "未解锁格 cost 应为 -1（原版哨兵 1 的等价表示）")
	var up := UFS.tier_details(st, data, "admin", 1)
	assert(String(up["state"]) == UFS.TIER_UPGRADED)
	assert(int(up["cost"]) == -1 and not bool(up["purchasable"]), "已达成格不可购买")

	# 5) 「可进行升级」条数（原版 calcAvailableFacUpgrade）：金币门槛逐线判断
	assert(UFS.available_upgrade_count(fresh, data, 0) == 0, "0 金时没有可升级设施")
	assert(UFS.available_upgrade_count(fresh, data, 1500) == 4, "1500 金时 4 条线都可升")
	var one: Dictionary = UFS.upgrade(fresh, data, "admin", 1500)["state"]
	# admin 已到 Lv1（下一级 3000），其它三条首级 1500
	assert(UFS.available_upgrade_count(one, data, 3000) == 4, "3000 金时 4 条线（含 admin）都应可升")
	assert(UFS.available_upgrade_count(one, data, 2999) == 3, "2999 金时只有 3 条首级线可升")
	assert(UFS.available_upgrade_count(one, data, 1499) == 0, "1499 金时一条都升不了")

	# 6) 原版名称表（data.ui）：行标签 / 面板名 / 行标签图 / 提示语
	var cats: Array = UFS.categories_of(data)
	for c in cats:
		var cid := String(c["id"])
		assert(not UFS.row_label(data, cid).is_empty(), "%s 缺行标签" % cid)
		assert(UFS.row_label(data, cid) != String(c["name_zh"]), "%s 行标签应是原版短名" % cid)
		assert(not UFS.panel_title(data, cid).is_empty(), "%s 缺面板名" % cid)
		var sp := UFS.row_sprite(data, cid)
		assert(sp.begins_with("ui_upgfac_upgpanel_"), "%s 行标签图名应对齐图集" % cid)
	assert(UFS.row_label(data, "admin") == "主管", "行标签 admin 应为「主管」")
	assert(UFS.row_label(data, "quest") == "任务", "行标签 quest 应为「任务」")
	assert(UFS.panel_title(data, "admin") == "行政办公室", "面板名 admin 应为「行政办公室」")
	assert(UFS.panel_title(data, "quest") == "任务总汇", "面板名 quest 应为「任务总汇」")
	var ui: Dictionary = data["ui"]
	assert(String(ui["hint_select"]).contains("明智"), "选择页提示语应来自实拍")
	assert(String(ui["hint_facility"]).contains("联赛荣耀"), "设施页提示语应来自实拍")
	assert((ui["unit_card_locked"] as Array).size() == 3, "部队卡锁定态应为三行")
	assert(String((ui["unit_card_locked"] as Array)[1]) == "作战总部")
	# 7) SWF 与 APK 的数值对照留档（界面按 SWF 重做、数值仍用 APK）
	var cmp: Dictionary = data["swf_compare"]
	var swf_costs: Array = []
	for v in cmp["costs_swf"]:
		swf_costs.append(int(v))
	var apk_costs: Array = []
	for v in cmp["costs_apk"]:
		apk_costs.append(int(v))
	assert(swf_costs == [1500, 3000, 12000, 30000], "SWF 费用应留档 [1500,3000,12000,30000]")
	assert(apk_costs == [1500, 3000, 20000, 50000], "APK 费用应留档 [1500,3000,20000,50000]")
	print("[TEST] upgrade_facility ui_semantics ok (三态 / 右栏四元组 / 可升级条数 / 原版名称)")
