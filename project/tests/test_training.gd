extends SceneTree
## 训练系统 headless 测试（B1/B5 接线后，第三轮补训练项）：
##   - 真实训练曲线 trainingDays/trainingTP 从 DayLoopSystem 读取（不硬编码）
##   - training_plan / start_training / advance_training 与 DayLoopSystem 语义一致
##   - 等级 XP 曲线（占位）与训练效果倍率
##   - **训练项（TraningEnum 12 项）**：索引即曲线下标（休息 0 天、健身 6 天 / 3 TP、
##     狩猎 15 天 / 8 TP）；里程碑表（健身第 2/4 天 +3 力等）与四维经验结算
##     `exp_requirement = 3 + tri(floor(stat/3))`（均来自反汇编，见 data/training.json）

const TrainingSystem := preload("res://scripts/systems/training_system.gd")
const DLS := preload("res://scripts/systems/day_loop_system.gd")
const UFS := preload("res://scripts/systems/upgrade_facility_system.gd")


func _initialize() -> void:
	_test_xp_curve()
	_test_train_one_day()
	_test_promote()
	_test_curve_from_day_loop()
	_test_plan_delegation()
	_test_advance_delegation()
	_test_effectiveness()
	_test_item_data()
	_test_item_icons()
	_test_sprite_assets()
	_test_item_milestones()
	_test_stat_exp()
	print("[TEST] TRAINING ALL PASS")
	quit()


func _test_xp_curve() -> void:
	assert(TrainingSystem.xp_needed(1) == 100)
	assert(TrainingSystem.xp_needed(2) == 150)
	print("[TEST] xp_curve ok")


func _test_train_one_day() -> void:
	var s := {"unit_id": "archer_t1", "tier": 1, "level": 1, "xp": 0}
	var r := TrainingSystem.train_one_day(s, 5)
	assert(r.ok)
	assert(r.tp == 4)
	assert(r.state.days_trained == 1)
	assert(int(r.xp_gained) == 50)
	# 训练到升级
	var r2 := TrainingSystem.train_one_day(s, 0)
	assert(not r2.ok)
	print("[TEST] train_one_day ok")


func _test_promote() -> void:
	var low := {"unit_id": "a", "tier": 1, "level": 3, "xp": 0}
	assert(not TrainingSystem.can_promote(low))
	var ready := {"unit_id": "a", "tier": 1, "level": 5, "xp": 0}
	assert(TrainingSystem.can_promote(ready))
	assert(TrainingSystem.promote_cost(1) == 20)
	assert(TrainingSystem.promote_cost(2) == 50)
	var promoted := TrainingSystem.promote(ready, 2)
	assert(promoted.tier == 2)
	assert(promoted.level == 5)
	print("[TEST] promote ok")


## 曲线单一事实源：TrainingSystem 读到的是 DayLoopSystem 的 12 档真实值。
func _test_curve_from_day_loop() -> void:
	var curve := TrainingSystem.training_curve()
	var days: Array = curve.get("days", [])
	var tps: Array = curve.get("tp", [])
	assert(days.size() == 12, "曲线应 12 档，实际 %d" % days.size())
	assert(days == DLS.TRAINING_DAYS, "trainingDays 应与 DayLoopSystem 一致（不硬编码）")
	assert(tps == DLS.TRAINING_TP, "trainingTP 应与 DayLoopSystem 一致")
	assert(TrainingSystem.curve_size() == 12)
	assert(int(days[1]) == 6 and int(tps[1]) == 3)
	assert(int(days[11]) == 15 and int(tps[11]) == 8)
	print("[TEST] curve_from_day_loop ok (12 档, 1 档=6天/3TP, 11 档=15天/8TP)")


## 训练计划委托 DayLoopSystem.training_plan（含越界夹取与 0 号档无效）。
func _test_plan_delegation() -> void:
	var p0 := TrainingSystem.training_plan(0)
	assert(int(p0["days"]) == 0 and int(p0["tp_cost"]) == 0, "0 号档无效")
	var p1 := TrainingSystem.training_plan(1)
	assert(int(p1["days"]) == 6 and int(p1["tp_cost"]) == 3)
	var p6 := TrainingSystem.training_plan(6)
	assert(int(p6["days"]) == 12 and int(p6["tp_cost"]) == 5)
	var p11 := TrainingSystem.training_plan(11)
	assert(int(p11["days"]) == 15 and int(p11["tp_cost"]) == 8)
	assert(int(TrainingSystem.training_plan(99)["type"]) == 11, "越界档位夹到 11")
	assert(int(DLS.training_plan(1, {}, {})["days"]) == int(p1["days"]), "与 DayLoopSystem 计划一致")
	print("[TEST] plan_delegation ok (1/6/11 档, 越界夹取)")


## 买天数与逐日推进：与 DayLoopSystem.start_training/advance_training 结果一致。
func _test_advance_delegation() -> void:
	var unit := {"unit_id": "archer", "tier": 1, "level": 1, "xp": 0, "is_in_training": false, "days_trained": 0}
	var bad := TrainingSystem.start_training(unit, 1, 1)
	assert(not bool(bad["ok"]) and String(bad["reason"]) == "not_enough_tp")
	var st := TrainingSystem.start_training(unit, 1, 10)
	assert(bool(st["ok"]))
	assert(int(st["tp"]) == 7, "6 天档应扣 3 TP")
	assert(bool(st["unit"]["is_in_training"]))
	assert(int(st["unit"]["training_days_total"]) == 6)
	# 与 DayLoopSystem 同一实现：5 天未结业、第 6 天结业
	var dls_st := DLS.start_training(unit, 1, 10)
	assert(int(dls_st["tp"]) == int(st["tp"]))
	var a1 := TrainingSystem.advance_training([st["unit"]], 5)
	var d1 := DLS.advance_training([dls_st["unit"]], 5)
	assert(int(a1["units"][0]["days_trained"]) == int(d1["units"][0]["days_trained"]))
	assert(int(a1["units"][0]["days_trained"]) == 5)
	assert(bool(a1["units"][0]["is_in_training"]), "5 天未满 6 天仍在训")
	var a2 := TrainingSystem.advance_training(a1["units"], 1)
	assert(not bool(a2["units"][0]["is_in_training"]), "6 天应结业")
	assert((a2["completed"] as Array).size() == 1)
	print("[TEST] advance_delegation ok (6 天结业, 与 DayLoop 一致)")


## 训练效果倍率（设施 training4 ×2）与每日 XP。
func _test_effectiveness() -> void:
	assert(TrainingSystem.daily_xp(50, 1.0) == 50)
	assert(TrainingSystem.daily_xp(50, 2.0) == 100)
	var s := {"unit_id": "a", "tier": 1, "level": 1, "xp": 0}
	var r := TrainingSystem.train_one_day(s, 5, 50, 2.0)
	assert(int(r.xp_gained) == 100)
	assert(int(r.state.level) == 2, "100 XP 恰好升到 2 级")
	assert(int(r.state.xp) == 0, "升级后剩余 XP 应为 0，实际 %d" % int(r.state.xp))
	# 设施数据：training 4 级 → 计划里 effectiveness_multiplier = 2.0，消耗不变
	var data := UFS.load_data()
	assert(not data.is_empty(), "upgrade_facility.json 缺失")
	var fstate := UFS.new_state()
	for i in 4:
		fstate = UFS.upgrade(fstate, data, "training", 999999)["state"]
	var plan := TrainingSystem.training_plan(1, fstate, data)
	assert(float(plan["effectiveness_multiplier"]) == 2.0, "训练 4 级应给 ×2 效果")
	assert(int(plan["tp_cost"]) == 3, "消耗仍为 3 TP，不因设施打折")
	assert(bool(plan["advanced_unlocked"]))
	print("[TEST] effectiveness ok (×2 只放大效果, 消耗不变)")


## 训练项结构：12 项 = TraningEnum，索引即训练曲线下标（原版语义澄清）。
func _test_item_data() -> void:
	var data := TrainingSystem.load_item_data()
	assert(not data.is_empty(), "data/training.json 缺失")
	var items := TrainingSystem.items()
	assert(items.size() == 12, "训练项应 12 项，实际 %d" % items.size())
	assert(TrainingSystem.items("basic").size() == 6, "基础训练 6 项")
	assert(TrainingSystem.items("adv").size() == 6, "强化训练 6 项")
	var enums: Array = []
	for raw in items:
		var it: Dictionary = raw
		enums.append(String(it.get("enum", "")))
	assert(enums == ["Rest", "Gym", "Read", "Dance", "Swim", "Travel",
		"Swordplay", "Equestrian", "Debate", "Chess", "Wrestle", "Hunting"],
		"训练项顺序应为 TraningEnum：%s" % str(enums))
	assert(TrainingSystem.item_name_zh(1) == "健身", "1 号项中文名")
	assert(TrainingSystem.item_name_zh(11) == "狩猎", "11 号项中文名")
	assert(TrainingSystem.item_group(5) == "basic" and TrainingSystem.item_group(6) == "adv")
	# 索引 = trainingDays/trainingTP 下标（截图默认选「休息」进度 0/0）
	assert(int(TrainingSystem.training_plan(0)["days"]) == 0, "休息（0 号）0 天")
	assert(int(TrainingSystem.training_plan(0)["tp_cost"]) == 0, "休息不消耗 TP")
	assert(int(TrainingSystem.training_plan(1)["days"]) == 6 and int(TrainingSystem.training_plan(1)["tp_cost"]) == 3,
		"健身 6 天 / 3 TP")
	assert(int(TrainingSystem.training_plan(11)["days"]) == 15 and int(TrainingSystem.training_plan(11)["tp_cost"]) == 8,
		"狩猎 15 天 / 8 TP")
	print("[TEST] item_data ok (12 项 = TraningEnum, 索引即曲线下标)")


## 训练项素材（TrainingSpriteEnum 数组 → APK 拆出的 256² RGBA 立绘）；
## 第四轮：立绘已全量复制进 res://assets/ui/training/ 并接入训练场左侧立绘区，
## 这里断言「数据 → 路径 → 文件确实存在」，防止数据与素材脱节。
## 卡面图标（握拳/书/舞者/泳者/马车）是 SWF 矢量、APK 无位图 → card_icon 必须保持 null。
func _test_item_icons() -> void:
	var data := TrainingSystem.load_item_data()
	var meta: Dictionary = data.get("_meta", {})
	var assets: Dictionary = meta.get("icon_assets", {})
	assert(String(assets.get("status", "")) == "copied", "_meta.icon_assets.status 应为 copied（已复制进工程）")
	assert(int(assets.get("count", 0)) == 564, "训练立绘 564 张 = 12 项 × 47 变体")
	assert(int(assets.get("copied", 0)) == 565, "目录内 565 个文件（564 + 原包拼写重复的 equstrian_unq_android）")
	assert(String(assets.get("copied_dir", "")) == "res://assets/ui/training/", "复制目标目录")
	assert(String(assets.get("card_icon_status", "")) == "missing", "卡面图标应标 missing（SWF 矢量，未导出）")
	var items: Array = data.get("items", [])
	assert(items.size() == 12)
	var group_of := {"Rest": "basic", "Gym": "basic", "Read": "basic", "Dance": "basic",
		"Swim": "basic", "Travel": "basic", "Swordplay": "advance", "Equestrian": "advance",
		"Debate": "advance", "Chess": "advance", "Wrestle": "advance", "Hunting": "advance"}
	var slug_of := {"Rest": "rest", "Gym": "gym", "Read": "read", "Dance": "dance",
		"Swim": "swim", "Travel": "travel", "Swordplay": "swordplay", "Equestrian": "equestrian",
		"Debate": "debate", "Chess": "chess", "Wrestle": "wrestle", "Hunting": "hunting"}
	for raw in items:
		var it: Dictionary = raw
		var en := String(it.get("enum", ""))
		var a: Dictionary = it.get("icon_assets", {})
		assert(not a.is_empty(), "%s 缺 icon_assets" % en)
		assert(String(a.get("kind", "")) == "training_avatar", "%s kind 应为 training_avatar" % en)
		var want := "ui_trpr_training_sprites_%s_%s_t1_k_knight" % [group_of[en], slug_of[en]]
		assert(String(a.get("sprite", "")) == want, "%s sprite 应为 %s，实际 %s" % [en, want, String(a.get("sprite", ""))])
		assert(int(a.get("variants", 0)) == 47, "%s 应有 47 个职业/阶级变体" % en)
		assert(String(a.get("target_path", "")).begins_with("res://assets/ui/training/"), "%s target_path 前缀" % en)
		assert(a.get("card_icon") == null, "%s card_icon 应保持 null（不编造）" % en)
		# 第四轮新增：每项的立绘模板（完整 res:// 路径，{variant} 由单位解析填入）
		var pattern := String(it.get("sprite_pattern", ""))
		assert(pattern.begins_with("res://assets/ui/training/ui_trpr_training_sprites_%s_%s_"
			% [group_of[en], slug_of[en]]), "%s sprite_pattern 前缀，实际 %s" % [en, pattern])
		assert(pattern.ends_with("_{variant}.png"), "%s sprite_pattern 应是 {variant} 模板" % en)
		assert(ResourceLoader.exists(a.get("target_path", "")), "%s 立绘文件已导入：%s" % [en, a.get("target_path", "")])
	# 休息：原版卡面就是 zZ 字形
	assert(String((items[0] as Dictionary).get("icon", "")) == "text:zZ", "休息卡面应为 text:zZ")
	print("[TEST] item_icons ok (12 项 sprite_pattern + 文件已导入, card_icon 缺料如实标注)")


## 训练立绘完整映射：12 项 × 47 变体 = 564 张全部在工程里；单位 → 变体解析覆盖 units.json。
func _test_sprite_assets() -> void:
	var data := TrainingSystem.load_item_data()
	var sm: Dictionary = data.get("sprite_map", {})
	assert(not sm.is_empty(), "training.json 缺 sprite_map")
	var variants: Array = sm.get("variants", [])
	assert(variants.size() == 47, "变体键应 47 个，实际 %d" % variants.size())
	assert(variants.has("t1_k_knight") and variants.has("u_t2_a_hunter")
		and variants.has("t3_j_javenlineer") and variants.has("unq_android"), "变体键来自原文件名直读")
	assert(variants.has("t3_o_obsknight"), "abyss_knight 的原版变体名是 obsknight（拼写保留）")
	var dir := String(sm.get("target_dir", ""))
	assert(dir == "res://assets/ui/training/")
	# 564 张（12 项 × 47 变体）逐一存在
	var missing := 0
	for raw in data.get("items", []):
		var it: Dictionary = raw
		var pattern := String(it.get("sprite_pattern", ""))
		for v: String in variants:
			var path := pattern.replace("{variant}", v)
			if not ResourceLoader.exists(path):
				missing += 1
				print("[TEST] 缺失立绘：", path)
	assert(missing == 0, "564 张训练立绘应全部导入（缺 %d）" % missing)
	# 单位 → 变体：units.json 的 76 个单位都能解析到 47 个变体之一
	var unit_map: Dictionary = sm.get("unit_variant", {})
	var units_raw := _load_json("res://data/units.json")
	var unit_ids: Array = []
	for key: String in units_raw.keys():
		if not key.begins_with("_"):
			unit_ids.append(key)
	assert(unit_ids.size() == 76, "units.json 应 76 个单位，实际 %d" % unit_ids.size())
	for uid: String in unit_ids:
		assert(unit_map.has(uid), "sprite_map.unit_variant 缺单位 %s" % uid)
		assert(variants.has(String(unit_map[uid])), "%s 的变体 %s 不在 47 个变体里" % [uid, unit_map[uid]])
	# 关键映射（原版 swf_training_class 直证 + TRISTAN 默认骑士）
	assert(String(unit_map["archer"]) == "t1_a_archer")
	assert(String(unit_map["knight"]) == "t1_k_knight")
	assert(String(unit_map["starter_tristan"]) == "t1_k_knight")
	assert(String(unit_map["starter_tezlar"]) == "t1_w_warr")
	assert(String(unit_map["royal_knight"]) == "t2_k_templar", "Royal_Knight = TrainingAvatar_Knight_T2")
	assert(String(unit_map["kurestal_knight"]) == "t3_k_paladin", "Kurestal_Knight = TrainingAvatar_Knight_T3")
	assert(String(unit_map["uhunter"]) == "u_t2_a_hunter", "UHunter = TrainingAvatar_Archer_U_T2A")
	assert(String(unit_map["usniper"]) == "u_t3_a_sniper", "USniper = TrainingAvatar_Archer_U_T3A")
	assert(String(unit_map["android_guy"]) == "unq_android")
	var class_map: Dictionary = sm.get("class_variant", {})
	assert(String(class_map.get("knight", "")) == "t1_k_knight")
	assert(String(class_map.get("battlemage", "")) == "t3_b_battlemage")
	assert(String(sm.get("default_variant", "")) == "t1_k_knight", "兜底 = 原版主角 TRISTAN 的骑士 T1")
	# 立绘尺寸：原版 sprite 是 256² RGBA
	var tex := load("res://assets/ui/training/ui_trpr_training_sprites_basic_rest_t1_k_knight.png") as Texture2D
	assert(tex != null, "立绘资源应可加载（.import 已就绪）")
	assert(tex.get_width() == 256 and tex.get_height() == 256, "立绘应为 256²，实际 %dx%d" % [tex.get_width(), tex.get_height()])
	print("[TEST] sprite_assets ok (564 张全在 + 76 单位映射到 47 变体)")


func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


## 里程碑表：每项只在特定 DaysTrained 结算（反汇编 UpdateTrainingDays 跳转表）。
func _test_item_milestones() -> void:
	assert(TrainingSystem.item_milestones(0).is_empty(), "休息不涨四维")
	var gym := TrainingSystem.item_milestones(1)
	assert(gym.size() == 2, "健身两个里程碑")
	assert(int((gym[0] as Dictionary)["day"]) == 2 and int((gym[1] as Dictionary)["day"]) == 4)
	assert(String((gym[0] as Dictionary)["stat"]) == "strength", "健身涨力")
	assert(TrainingSystem.milestone_on_day(1, 4)["stat"] == "strength")
	assert(TrainingSystem.milestone_on_day(1, 3).is_empty(), "第 3 天不是里程碑")
	assert(String(TrainingSystem.item_milestones(2)[0]["stat"]) == "intelligence", "阅读涨智")
	assert(String(TrainingSystem.item_milestones(3)[0]["stat"]) == "agility", "跳舞涨敏")
	assert(String(TrainingSystem.item_milestones(4)[0]["stat"]) == "stamina", "游泳涨体")
	assert(String(TrainingSystem.item_milestones(5)[0]["stat"]) == "random", "旅行随机属性")
	var hunting := TrainingSystem.item_milestones(11)
	assert(hunting.size() == 4, "狩猎 4 个里程碑（第 2/5/9/13 天）")
	assert(int((hunting[3] as Dictionary)["day"]) == 13)
	print("[TEST] item_milestones ok (健身 2/4 天、狩猎 2/5/9/13 天)")


## 四维经验：requiredExp = 3 + tri(floor(stat/3))；满值 +1；设施 ×2 只放大经验。
func _test_stat_exp() -> void:
	assert(TrainingSystem.exp_requirement(0) == 3)
	assert(TrainingSystem.exp_requirement(6) == 6, "stat 6 → 3+tri(2)=6")
	assert(TrainingSystem.exp_requirement(10) == 9, "stat 10 → 3+tri(3)=9")
	assert(TrainingSystem.exp_requirement(14) == 13, "stat 14 → 3+tri(4)=13")
	var u := {"level": 1,
		"stats": {"strength": 6, "stamina": 4, "intelligence": 2, "agility": 8},
		"stat_exp": {"strength": 0, "stamina": 0, "intelligence": 0, "agility": 0}}
	var r1 := TrainingSystem.settle_day(u, 1, 2)
	assert((r1["events"] as Array).size() == 1, "健身第 2 天有结算")
	assert(int(r1["unit"]["stat_exp"]["strength"]) == 3)
	assert(int(r1["unit"]["stats"]["strength"]) == 6, "3 经验不满 req 6，属性不变")
	var r2 := TrainingSystem.settle_day(r1["unit"], 1, 4)
	assert(int(r2["unit"]["stats"]["strength"]) == 7, "第 4 天满 req → 力 +1")
	assert(int(r2["unit"]["stat_exp"]["strength"]) == 0, "升级后经验清零")
	assert(int((r2["events"] as Array)[0]["gained"]) == 1)
	# 设施 ×2：经验翻倍（作用在经验上，不减免消耗）。3×2=6 恰好等于 req(6)=6 → 立即 +1 力并清零
	var r3 := TrainingSystem.settle_day(u, 1, 2, 2.0)
	assert(int((r3["events"] as Array)[0]["exp"]) == 6, "×2 应作用在经验上（3 → 6）")
	assert(int(r3["unit"]["stats"]["strength"]) == 7, "6 经验满 req(6)=6 → 力 +1")
	assert(int(r3["unit"]["stat_exp"]["strength"]) == 0, "满值后经验清零")
	# 非里程碑日 / 休息 / 已结业都不结算
	assert((TrainingSystem.settle_day(u, 1, 3)["events"] as Array).is_empty())
	assert((TrainingSystem.settle_day(u, 0, 1)["events"] as Array).is_empty())
	var r4 := TrainingSystem.settle_day(u, 11, 2)
	assert((r4["events"] as Array).size() == 1, "狩猎第 2 天有结算")
	assert(TrainingSystem.STAT_ORDER.has(String((r4["events"] as Array)[0]["stat"])),
		"随机属性应落在四维内")
	# units.json 四维起点（命名实例顶层 str/sta/int/agi；职业条目 swf_evidence.swf_stats）
	var named := TrainingSystem.base_stats_of({"str": 10, "sta": 14, "int": 8, "agi": 10})
	assert(int(named["strength"]) == 10 and int(named["stamina"]) == 14)
	assert(int(named["intelligence"]) == 8 and int(named["agility"]) == 10)
	var cls := TrainingSystem.base_stats_of(
		{"swf_evidence": {"swf_stats": {"str": 6, "sta": 4, "int": 2, "agi": 8}}})
	assert(int(cls["strength"]) == 6 and int(cls["agility"]) == 8)
	var norm := TrainingSystem.normalize_unit_state({"unit_id": "archer"}, {})
	assert(int(norm["stats"]["strength"]) == 0, "无数据时不发明数值")
	print("[TEST] stat_exp ok (req 3+tri(stat/3), 满值 +1, ×2 只放大经验)")
