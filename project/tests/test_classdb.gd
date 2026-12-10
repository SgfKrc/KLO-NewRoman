extends SceneTree
## 职业图鉴（ClassDB）headless 测试：
##   godot --headless --path <project> --script res://tests/test_classdb.gd

const ClassDBSystem := preload("res://scripts/systems/classdb_system.gd")

var _fails := 0


func _check(cond: bool, msg: String = "") -> void:
	if cond:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _initialize() -> void:
	_check(ClassDBSystem.is_ready(), "classdb.json / class_stats.json 缺失")
	_test_data_shape()
	_test_stats()
	_test_chain()
	_test_unlock_and_save()
	_test_filter()
	_test_sprites()
	if _fails > 0:
		print("[TEST] classdb FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] classdb ALL PASS")
	quit()


func _test_data_shape() -> void:
	var ids := ClassDBSystem.class_ids()
	_check(ids.size() == 47, "ClassDB 应有 47 个职业（ClassDBSave0 实存 47 项），实际 %d" % ids.size())
	_check(ids[0] == "knight", "存档顺序首项应是 Knight，实际 %s" % ids[0])
	var seen := {}
	for cid: String in ids:
		_check(not seen.has(cid), "职业 id 重复: %s" % cid)
		seen[cid] = true
	var save_order: Array = ClassDBSystem.data().get("save_order", [])
	_check(save_order.size() == 47, "save_order 应 47 项")
	for cid: String in save_order:
		_check(ids.has(cid), "save_order 里的 %s 不在职业表" % cid)
	_check(String(ClassDBSystem.data()["_meta"]["confidence"]["class_list"]) == "high")
	# 阶位/分类分布（class_stats._audit 权威值）
	var tiers := {}
	var cats := {}
	for c: Dictionary in ClassDBSystem.classes():
		tiers[int(c["tier"])] = int(tiers.get(int(c["tier"]), 0)) + 1
		cats[int(c["category"])] = int(cats.get(int(c["category"]), 0)) + 1
		_check(String(c.get("name_zh", "")) != "", "%s 缺中文名" % c["id"])
	_check(int(tiers.get(1, 0)) == 4, "T1 4 个，实际 %s" % str(tiers))
	_check(int(tiers.get(2, 0)) == 16, "T2 16 个")
	_check(int(tiers.get(3, 0)) == 27, "T3 27 个")
	_check(int(cats.get(0, 0)) == 8 and int(cats.get(1, 0)) == 11 and int(cats.get(2, 0)) == 6)
	_check(int(cats.get(3, 0)) == 11 and int(cats.get(4, 0)) == 11)
	print("[TEST] classdb data_shape ok (47 职业, tier %s, category %s)" % [str(tiers), str(cats)])


func _test_stats() -> void:
	# ClassStatBonuses 11 项（ClassAdvHelper.InsertData 的 Init(string) 还原）
	var rows := ClassDBSystem.stat_rows("knight")
	_check(rows.size() == 11, "面板加成应 11 项，实际 %d" % rows.size())
	var got := {}
	for r: Dictionary in rows:
		got[String(r["key"])] = r["value"]
		_check(String(r["name_zh"]) != "", "属性 %s 缺中文名" % r["key"])
		_check(String(r["param"]) != "", "属性 %s 缺图标参数名" % r["key"])
	_check(int(got["physicalDef"]) == 10 and int(got["magicDef"]) == 10 and int(got["maxHp"]) == 10,
		"Knight 防御/魔防/生命 = 10（反汇编值），实际 %s" % str(got))
	_check(int(got["knockBackResistance"]) == 30, "Knight 抗击退 = 30")
	_check(int(got["physicalAtk"]) == 0)
	var w := ClassDBSystem.bonuses_of("warrior")
	_check(int(w.get("physicalAtk", -1)) == 10 and int(w.get("movement", -1)) == 10,
		"Warrior 物攻 10 / 移动 10，实际 %s" % str(w))
	# 47 个职业全部有 11 项数值（没有 null）
	var missing := 0
	for c: Dictionary in ClassDBSystem.classes():
		var b := ClassDBSystem.bonuses_of(String(c["id"]))
		if b.is_empty():
			missing += 1
			continue
		for f: String in ClassDBSystem.STAT_FIELDS:
			if not b.has(f):
				missing += 1
	_check(missing == 0, "47 职业 × 11 项应齐全，缺 %d" % missing)
	print("[TEST] classdb stats ok (11 项 / 47 职业)")


func _test_chain() -> void:
	# 权威链（class_stats._audit）——注意与旧 units.json 的 warrior 线相反：lancer→gladiator、spearman→berserker
	var w := ClassDBSystem.adv_of("warrior")
	_check(w == ["lancer", "spearman"], "Warrior 的 advClasses 应为 [lancer, spearman]，实际 %s" % str(w))
	_check(ClassDBSystem.adv_of("lancer") == ["gladiator"], "Lancer → Gladiator")
	_check(ClassDBSystem.adv_of("spearman") == ["berserker"], "Spearman → Berserker")
	_check(ClassDBSystem.adv_of("knight") == ["royal_knight"])
	_check(ClassDBSystem.adv_of("royal_knight") == ["kurestal_knight"])
	_check(ClassDBSystem.adv_of("thief") == ["assassin"])
	_check(ClassDBSystem.adv_of("magician") == ["wizard", "cleric"])
	# 链闭合：所有 advClasses 目标都必须是已收录职业
	var ids := ClassDBSystem.class_ids()
	var bad: Array = []
	for c: Dictionary in ClassDBSystem.classes():
		for a: String in c.get("advClasses", []):
			if not ids.has(a):
				bad.append("%s→%s" % [c["id"], a])
	_check(bad.is_empty(), "进阶目标未收录: %s" % str(bad))
	# 每个非 T3 节点都必须有下游（T3 无下游）
	for c: Dictionary in ClassDBSystem.classes():
		var adv: Array = c.get("advClasses", [])
		if int(c["tier"]) < 3:
			_check(not adv.is_empty(), "%s 是 T%d 却没有进阶目标" % [c["id"], int(c["tier"])])
		else:
			_check(adv.is_empty(), "%s 是 T3 却有进阶目标" % c["id"])
	var d := ClassDBSystem.detail("kurestal_knight")
	_check(String(d["name_en"]) == "Paladin", "Kurestal_Knight 的权威英文名是 Paladin，实际 %s" % d["name_en"])
	_check(String(d["tier_label"]) == "T3")
	_check(String(d["category_name"]) == "骑士")
	_check(d["description"] == null and d["quote"] == null, "描述/台词未导出 → 必须 null（不编）")
	print("[TEST] classdb chain ok (47 节点闭合，warrior 线 lancer/spearman→gladiator/berserker)")


func _test_unlock_and_save() -> void:
	var m := ClassDBSystem.default_unlocked()
	_check(ClassDBSystem.unlocked_count(m) == 1, "新档默认只解锁 Knight，实际 %d" % ClassDBSystem.unlocked_count(m))
	_check(ClassDBSystem.is_unlocked(m, "knight"))
	_check(not ClassDBSystem.is_unlocked(m, "dragoon"))
	var c := ClassDBSystem.completion(m)
	_check(int(c["unlocked"]) == 1 and int(c["total"]) == 47)
	_check(is_equal_approx(float(c["percent"]), 1.0 / 47.0))
	m = ClassDBSystem.unlock(m, "dragoon")
	_check(ClassDBSystem.unlocked_count(m) == 2)
	# ClassDBSave0 格式："Knight,True;Warrior,False;..."
	var s := ClassDBSystem.save_string(m)
	_check(s.split(";").size() == 47, "存档串应 47 段，实际 %d" % s.split(";").size())
	_check(s.begins_with("Knight,True;Warrior,False"), "首段应为 Knight,True;Warrior,False，实际 %s" % s.substr(0, 40))
	_check(s.contains("Dragoon,True"))
	var back := ClassDBSystem.parse_save_string(s)
	_check(ClassDBSystem.unlocked_count(back) == 2, "存档串往返应还原 2 个解锁")
	_check(ClassDBSystem.is_unlocked(back, "dragoon"))
	# 样本存档（Knight / Dragoon 两个 True）
	var sample := ClassDBSystem.sample_unlocked()
	_check(ClassDBSystem.unlocked_count(sample) == 2)
	# 未知职业名不炸
	_check(ClassDBSystem.parse_save_string("NoSuchClass,True").size() == 47)
	print("[TEST] classdb unlock/save ok (ClassDBSave 47 段往返)")


func _test_filter() -> void:
	var m := ClassDBSystem.default_unlocked()
	var all := ClassDBSystem.filter_classes(m, {})
	_check(all.size() == 47, "无筛选应 47 条")
	var knight_line := ClassDBSystem.filter_classes(m, {"category": 0})
	_check(knight_line.size() == 8, "骑士分类 8 个（含 U/传说），实际 %d" % knight_line.size())
	var t3 := ClassDBSystem.filter_classes(m, {"tier": 3})
	_check(t3.size() == 27, "T3 27 条，实际 %d" % t3.size())
	var only := ClassDBSystem.filter_classes(m, {"only_unlocked": true})
	_check(only.size() == 1 and String(only[0]["id"]) == "knight")
	var q := ClassDBSystem.filter_classes(m, {"query": "骑士"})
	_check(q.size() >= 1, "中文名搜索应能命中")
	var qn := ClassDBSystem.filter_classes(m, {"query": "Templar"})
	_check(qn.size() == 1 and String(qn[0]["id"]) == "royal_knight",
		"英文名搜索命中 royal_knight（权威名 Templar），实际 %s" % str(qn))
	# id 也参与匹配：Royal 命中 royal_knight（id）+ royal_guard（英文名）
	var qr := ClassDBSystem.filter_classes(m, {"query": "Royal"})
	_check(qr.size() == 2, "Royal 命中 2 条（id royal_knight + 名 Royal Guard），实际 %s" % str(qr.size()))
	# 卡片字段完整
	for card: Dictionary in all:
		for k: String in ["id", "name_zh", "tier", "tier_label", "category", "unlocked", "icon"]:
			_check(card.has(k), "卡片缺字段 %s" % k)
	print("[TEST] classdb filter ok (category/tier/only_unlocked/query)")


func _test_sprites() -> void:
	var front := ClassDBSystem.sprite("card_front")
	_check(front.size() == 4, "card_front rect 应 4 个分量")
	_check(int(front[2]) == 184 and int(front[3]) == 440, "card_front = 184×440（原版图集）")
	var back := ClassDBSystem.sprite("card_back")
	_check(int(back[2]) == 165 and int(back[3]) == 229, "card_back = 165×229")
	var icon := ClassDBSystem.class_icon_rect("t1_k_knight")
	_check(icon.size() == 4, "小图标 rect 缺失")
	_check(int(icon[2]) == 27 and int(icon[3]) == 30, "t1_k_knight = 27×30")
	var param := ClassDBSystem.param_icon_rect("crit_chance")
	_check(param.size() == 4 and int(param[2]) == 46, "crit_chance 图标 46×46")
	_check(ClassDBSystem.atlas_path().ends_with("ClassDBAtlas.png"))
	_check(ClassDBSystem.icon_atlas_path().ends_with("GenericWindowAtlas.png"))
	# 有图标的职业（T1-T3 主线 + 传说）至少覆盖 26 个
	var with_icon := 0
	for c: Dictionary in ClassDBSystem.classes():
		if c.get("icon") != null:
			with_icon += 1
	_check(with_icon == 26, "26 个职业有原版小图标（U 系图标在图集外），实际 %d" % with_icon)
	print("[TEST] classdb sprites ok (card 184×440, icons 26/47)")
