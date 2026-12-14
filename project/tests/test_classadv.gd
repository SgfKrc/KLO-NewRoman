extends SceneTree
## 职业进阶（ClassAdv）headless 测试：
##   godot --headless --path <project> --script res://tests/test_classadv.gd

const ClassAdvSystem := preload("res://scripts/systems/classadv_system.gd")

var _fails := 0


func _check(cond: bool, msg: String = "") -> void:
	if cond:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _initialize() -> void:
	_check(ClassAdvSystem.is_ready(), "classadv.json 缺失")
	_test_rules()
	_test_chain()
	_test_advance()
	_test_skill_tree()
	_test_skill_choose()
	_test_display_chain()
	_test_save()
	_test_sprites()
	if _fails > 0:
		print("[TEST] classadv FAILED (%d)" % _fails)
		quit(1)
		return
	_run_scene_checks()


## 场景级接线（重做后的界面）：实例化 classadv.tscn → 校验 5 页签 / 3×5 节点 / 6 级链都在，
## 再走一遍「点链进阶 + 买技能」，确认真的写进 SaveSystem.data 与存档串。
## --script 模式下 autoload 名称编译期不可见，用 root.get_node 动态获取（同 test_achievement_wire）。
func _run_scene_checks() -> void:
	var save_sys = root.get_node_or_null("SaveSystem")
	if save_sys == null:
		_check(false, "缺少 SaveSystem autoload")
		print("[TEST] classadv FAILED (%d)" % _fails)
		quit(1)
		return
	var slot := int(save_sys.current_slot)
	var path := String(save_sys.slot_path(slot))
	var backup := ""
	if FileAccess.file_exists(path):
		backup = FileAccess.get_file_as_string(path)
	var old_data: Dictionary = (save_sys.data as Dictionary).duplicate(true)
	save_sys.data = {
		"gold": 950, "kurestal": 80, "difficulty": 0, "day": 1, "_slot": slot,
		"upgrade_facility": {"battle": 3},
		"player_unit": {"unit_id": "royal_knight", "tier": 2, "level": 5},
		"classadv": {"knight": [1, 2, 0, 0, 0]},
	}
	var ca = load("res://scenes/classadv.tscn").instantiate()
	root.add_child(ca)
	await process_frame
	# 结构：实拍 5 职业页签（顺序=实拍）+ 3×5 节点（A/B 各 5 + 代价位 5）+ 右栏 6 级链
	var tab_order := ["knight", "warrior", "magician", "archer", "thief"]
	for key: String in tab_order:
		_check(ca.get_node_or_null("Tab_%s" % key) != null, "缺少页签 Tab_%s" % key)
	var cells := 0
	for lv in 5:
		for br: String in ["A", "B"]:
			_check(ca.find_child("Node_%d_%s" % [lv, br], true, false) != null,
				"缺少节点 Node_%d_%s" % [lv, br])
			cells += 1
		_check(ca.find_child("Cost_%d" % lv, true, false) != null, "缺少代价位 Cost_%d" % lv)
	_check(cells == 10, "3×5 网格应为 10 个技能节点（每级 A/B），实际 %d" % cells)
	for i in 6:
		_check(ca.find_child("ChainRow_%d" % i, true, false) != null, "缺少链行 ChainRow_%d" % i)
	_check(ca.find_child("GridFrame", true, false) != null, "缺少橙色网格外框")
	_check(ca.find_child("ChainPanel", true, false) != null, "缺少右栏进阶链面板")
	_check(ca.find_child("Title", true, false) != null and ca.find_child("Close", true, false) != null)
	# 进阶：royal_knight → 圣骑士（advance_options[0]），扣 50 Kurestal
	ca._on_advance(0)
	await process_frame
	var advanced_id := str(save_sys.data["player_unit"]["unit_id"])
	_check(advanced_id == "kurestal_knight",
		"点链进阶应把单位改到 kurestal_knight，实际 %s" % advanced_id)
	_check(int(save_sys.data["kurestal"]) == 30, "T2→T3 扣 50 Kurestal（80→30），实际 %d" % int(save_sys.data["kurestal"]))
	# 买技能：Lv3 可买（存档 Lv1/Lv2 已选），扣 40 金币
	ca._on_skill(2, "A")
	await process_frame
	_check(int(save_sys.data["gold"]) == 910, "买 Lv3 扣 40 金币（950→910），实际 %d" % int(save_sys.data["gold"]))
	var lines: Dictionary = save_sys.data["classadv"]
	_check(str((lines["knight"] as Array)[2]) == "1", "knight 进度第 3 级应记为 A")
	_check(lines.has("_line_save"), "_line_save 聚合键应写入（UpgradeKnight 串）")
	ca.queue_free()
	await process_frame
	# 还原挡位：内存与磁盘都恢复
	save_sys.data = old_data
	if backup != "":
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_string(backup)
			f.close()
	elif FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if _fails > 0:
		print("[TEST] classadv scene FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] classadv scene ok (5 页签 / 3×5 节点 / 6 级链 + 进阶·购买落库)")
	print("[TEST] classadv ALL PASS")
	quit()


func _test_rules() -> void:
	_check(ClassAdvSystem.level_requirement() == 5, "进阶门槛 = 等级 5（GetLevelRequiredFor 编译成常量 5）")
	_check(ClassAdvSystem.advance_cost(1) == 20, "tier1→2 = 20 Kurestal")
	_check(ClassAdvSystem.advance_cost(2) == 50, "tier2→3 = 50 Kurestal")
	_check(ClassAdvSystem.advance_cost(3) == 0, "T3 无进阶费用")
	_check(ClassAdvSystem.max_skill_level() == 5, "每线 5 级技能")
	var costs := ClassAdvSystem.skill_costs()
	_check(costs.size() == 5)
	for i in 5:
		_check(int(costs[i]) == [10, 20, 40, 80, 100][i], "技能价格第 %d 级 = %s" % [i, str([10, 20, 40, 80, 100][i])])
	print("[TEST] classadv rules ok (Lv5 / 20-50 Kurestal / 技能 10-20-40-80-100)")


func _test_chain() -> void:
	var n := ClassAdvSystem.nodes()
	_check(n.size() == 47, "进阶节点 47 个（ClassAdvHelper.InsertData 的 47 条），实际 %d" % n.size())
	# 五条线（权威链）
	_check(ClassAdvSystem.adv_of("knight") == ["royal_knight"])
	_check(ClassAdvSystem.adv_of("royal_knight") == ["kurestal_knight"])
	_check(ClassAdvSystem.adv_of("warrior") == ["lancer", "spearman"])
	_check(ClassAdvSystem.adv_of("lancer") == ["gladiator"])
	_check(ClassAdvSystem.adv_of("spearman") == ["berserker"])
	_check(ClassAdvSystem.adv_of("thief") == ["assassin"])
	_check(ClassAdvSystem.adv_of("archer") == ["ranger", "hunter"])
	_check(ClassAdvSystem.adv_of("ranger") == ["sniper"])
	_check(ClassAdvSystem.adv_of("hunter") == ["sentinel"])
	_check(ClassAdvSystem.adv_of("magician") == ["wizard", "cleric"])
	_check(ClassAdvSystem.tier_of("knight") == 1 and ClassAdvSystem.tier_of("assassin") == 3)
	_check(ClassAdvSystem.next_tier("knight") == 2)
	_check(ClassAdvSystem.next_tier("kurestal_knight") == 0, "T3 无下一阶")
	# 每条线的职业树节点都落在该分类里
	for line_key: String in ClassAdvSystem.line_keys():
		var line := ClassAdvSystem.get_line(line_key)
		var nodes := ClassAdvSystem.tree_nodes(line_key)
		_check(nodes.size() >= 2, "%s 线节点过少" % line_key)
		var cat := int(line.get("category_id", -1))
		for nd: Dictionary in nodes:
			_check(int(ClassAdvSystem.get_node(String(nd["id"])).get("category", -1)) == cat,
				"%s 的 category 应 = %d" % [nd["id"], cat])
	# 中文名
	_check(ClassAdvSystem.node_name("kurestal_knight") != "kurestal_knight")
	print("[TEST] classadv chain ok (5 线 47 节点)")


func _test_advance() -> void:
	var unit := {"unit_id": "knight", "tier": 1, "level": 4, "kurestal": 100}
	var opts := ClassAdvSystem.advance_options(unit)
	_check(opts.size() == 1 and String(opts[0]["id"]) == "royal_knight")
	_check(not bool(opts[0]["ok"]) and String(opts[0]["reason"]) == "level", "Lv4 不能进阶")
	var bad := ClassAdvSystem.advance(unit, "royal_knight")
	_check(not bool(bad["ok"]) and String(bad["reason"]) == "level")
	# 等级够、Kurestal 不够
	var poor := {"unit_id": "knight", "tier": 1, "level": 5, "kurestal": 10}
	_check(String(ClassAdvSystem.advance(poor, "royal_knight")["reason"]) == "kurestal")
	_check(not bool(ClassAdvSystem.advance_options(poor)[0]["ok"]))
	# 目标不在 advClasses
	_check(String(ClassAdvSystem.advance({"unit_id": "knight", "tier": 1, "level": 9, "kurestal": 99},
		"magician")["reason"]) == "not_allowed")
	# 成功：扣 20、保留等级、只改 id/tier
	var ready := {"unit_id": "knight", "tier": 1, "level": 5, "kurestal": 100}
	var r := ClassAdvSystem.advance(ready, "royal_knight")
	_check(bool(r["ok"]))
	_check(int(r["cost"]) == 20)
	var u: Dictionary = r["unit"]
	_check(String(u["unit_id"]) == "royal_knight")
	_check(int(u["tier"]) == 2)
	_check(int(u["level"]) == 5, "进阶保留等级（UpgradeTo 只改 Id/SortingId/Name）")
	_check(int(u["kurestal"]) == 80)
	# T2→T3 花 50
	var r2 := ClassAdvSystem.advance({"unit_id": "royal_knight", "tier": 2, "level": 5, "kurestal": 60},
		"kurestal_knight")
	_check(bool(r2["ok"]) and int(r2["cost"]) == 50 and int(r2["unit"]["kurestal"]) == 10)
	print("[TEST] classadv advance ok (Lv5 + 20/50 Kurestal 校验)")


func _test_skill_tree() -> void:
	var keys := ClassAdvSystem.line_keys()
	_check(keys == ["knight", "warrior", "thief", "archer", "magician"], "5 条线顺序，实际 %s" % str(keys))
	var total := 0
	for line_key: String in keys:
		var rows := ClassAdvSystem.skill_levels(line_key)
		_check(rows.size() == 5, "%s 应有 5 级技能，实际 %d" % [line_key, rows.size()])
		total += rows.size()
		for i in rows.size():
			var row: Dictionary = rows[i]
			_check(int(row["cost"]) == ClassAdvSystem.skill_cost(i))
			_check(String(row["ack"]["title"]) != "", "%s 第 %d 级 A 缺标题" % [line_key, i])
			_check(String(row["b"]["title"]) != "", "%s 第 %d 级 B 缺标题" % [line_key, i])
			_check(String(row["ack"]["desc"]) != "")
	# 抽查中原文案（SWF Upgrade_Unit_3Archer）
	var archer := ClassAdvSystem.skill_levels("archer")
	_check(String(archer[0]["ack"]["title"]) == "精准投射", "Archer Lv1 A = 精准投射，实际 %s" % archer[0]["ack"]["title"])
	_check(String(archer[4]["b"]["title"]) == "双重射击", "Archer Lv5 B = 双重射击")
	var knight := ClassAdvSystem.skill_levels("knight")
	_check(String(knight[0]["ack"]["title"]) == "稳重持剑")
	_check(total == 25, "5 线 × 5 级 = 25 组，实际 %d" % total)
	print("[TEST] classadv skill tree ok (25 组 A/B, 价格表生效)")


func _test_skill_choose() -> void:
	var p := ClassAdvSystem.new_line_progress()
	_check(p.size() == 5 and ClassAdvSystem.invested(p) == 0)
	# 顺序解锁：Lv2 未开
	_check(String(ClassAdvSystem.choose_skill(p, "archer", 1, "A", 999)["reason"]) == "locked")
	# 金币不足
	var poor := ClassAdvSystem.choose_skill(p, "archer", 0, "A", 5)
	_check(String(poor["reason"]) == "no_gold" and int(poor["cost"]) == 10)
	# 选 A
	var r := ClassAdvSystem.choose_skill(p, "archer", 0, "A", 100)
	_check(bool(r["ok"]))
	p = r["progress"]
	_check(int(p[0]) == ClassAdvSystem.PICK_A and ClassAdvSystem.invested(p) == 1)
	# 同一级不能改
	_check(String(ClassAdvSystem.choose_skill(p, "archer", 0, "B", 100)["reason"]) == "already_chosen")
	# 非法分支
	p = ClassAdvSystem.new_line_progress()
	_check(String(ClassAdvSystem.choose_skill(p, "archer", 0, "C", 100)["reason"]) == "bad_branch")
	# 逐级选满 5 级，总花费 10+20+40+80+100
	p = ClassAdvSystem.new_line_progress()
	var spent := 0
	for i in 5:
		var rr := ClassAdvSystem.choose_skill(p, "warrior", i, "B" if i % 2 == 0 else "A", 1000)
		_check(bool(rr["ok"]), "第 %d 级应可选（%s）" % [i, String(rr["reason"])])
		p = rr["progress"]
		spent += int(rr["cost"])
	_check(spent == 250, "5 级总花费 250，实际 %d" % spent)
	_check(ClassAdvSystem.invested(p) == 5)
	# 越界 / 无数据线
	_check(String(ClassAdvSystem.choose_skill(p, "archer", 5, "A", 100)["reason"]) == "locked")
	_check(String(ClassAdvSystem.choose_skill(ClassAdvSystem.new_line_progress(), "nowhere", 0, "A", 100)["reason"]) == "no_data")
	print("[TEST] classadv choose ok (顺序解锁 + 总价 250)")


## 右栏整条进阶链（重做界面）：knight 用 Ruffle 实拍的 6 级文案，其余线由 advClasses 推导。
func _test_display_chain() -> void:
	# 实拍链：骑士 → 圣堂武士 → 圣骑士 → 十字军 → 英雄 → 冠军
	var knight := ClassAdvSystem.display_chain("knight")
	var names: Array = []
	for st: Dictionary in knight:
		names.append(String(st["name_zh"]))
	_check(names == ["骑士", "圣堂武士", "圣骑士", "十字军", "英雄", "冠军"],
		"knight 实拍链 6 级，实际 %s" % str(names))
	_check(ClassAdvSystem.chain_paid_note("knight") == "(付费)", "链尾「(付费)」来自实拍")
	# 节点 id 必须真实存在于 nodes（不编造节点）
	for st: Dictionary in knight:
		_check(ClassAdvSystem.has_node(String(st["node"])),
			"链节点 %s 应在 nodes 里" % String(st["node"]))
	# 前三级在权威 advClasses 链上，后三级只是展示节点
	_check(bool(knight[0]["live"]) and bool(knight[2]["live"]), "骑士/圣骑士在 advClasses 链上")
	_check(not bool(knight[3]["live"]), "十字军不在 advClasses 链上（展示节点）")
	_check(ClassAdvSystem.on_chain("knight", "royal_knight"))
	_check(ClassAdvSystem.on_chain("knight", "kurestal_knight"))
	_check(not ClassAdvSystem.on_chain("knight", "champion"))
	_check(String(ClassAdvSystem.line_root("knight")) == "knight")
	_check(String(ClassAdvSystem.line_root("thief")) == "thief")
	# 没有实拍文案的线：推导链（单线 + 数据中文名），不带 (付费)
	var mage := ClassAdvSystem.display_chain("magician")
	_check(mage.size() == 3, "magician 推导链 3 级（magician→wizard→kurestal_maiden），实际 %d" % mage.size())
	_check(String(mage[0]["node"]) == "magician" and String(mage[1]["node"]) == "wizard")
	_check(ClassAdvSystem.chain_paid_note("magician") == "")
	# 5 条线都要有链，且每条都以自己的根开头
	for line_key: String in ClassAdvSystem.line_keys():
		var chain := ClassAdvSystem.display_chain(line_key)
		_check(chain.size() >= 2, "%s 线链过短" % line_key)
		_check(String((chain[0] as Dictionary)["node"]) == ClassAdvSystem.line_root(line_key),
			"%s 链应从根节点开始" % line_key)
		for st: Dictionary in chain:
			_check(ClassAdvSystem.has_node(String(st["node"])), "%s 链节点缺失" % line_key)
	print("[TEST] classadv display_chain ok (knight 实拍 6 级 + 其余线推导)")


func _test_save() -> void:
	# UpgradeXxx = '0/0/0/0/0'
	var prog := ClassAdvSystem.new_line_progress()
	prog[0] = ClassAdvSystem.PICK_A
	prog[1] = ClassAdvSystem.PICK_B
	var s := ClassAdvSystem.line_progress_string(prog)
	_check(s == "1/2/0/0/0", "五段存档串，实际 %s" % s)
	var back := ClassAdvSystem.parse_line_progress(s)
	_check(back == prog)
	# 原始全 0 串
	var zero := ClassAdvSystem.parse_line_progress("0/0/0/0/0")
	_check(zero.size() == 5 and ClassAdvSystem.invested(zero) == 0)
	# 五条线的键名
	var d := ClassAdvSystem.line_save_dict({"knight": prog})
	_check(d.has("UpgradeKnight") and String(d["UpgradeKnight"]) == "1/2/0/0/0")
	_check(d.has("UpgradeWarrior") and String(d["UpgradeWarrior"]) == "0/0/0/0/0")
	_check(d.size() == 5, "应有 5 个 Upgrade* 键")
	var restored := ClassAdvSystem.progress_from_line_save_dict(d)
	_check(restored["knight"] == prog)
	_check(String(ClassAdvSystem.line_save_key("thief")) == "UpgradeThief")
	_check(String(ClassAdvSystem.line_save_class_name("thief")) == "ROGUE", "UpgradeClassSave 里 Thief 写作 ROGUE")
	# UpgradeClassSave：25 组
	var table := ClassAdvSystem.build_skill_table({"knight": prog})
	_check(table.split("|").size() == 25, "技能表 25 组，实际 %d" % table.split("|").size())
	_check(table.contains("KNIGHT_SKILL_1_A,True"), "选 A 的段应标 True，实际 %s" % table.substr(0, 80))
	_check(table.contains("KNIGHT_SKILL_2_B,True"))
	var parsed := ClassAdvSystem.parse_skill_table(table)
	_check(parsed.size() == 25)
	var lvl1: Dictionary = parsed[0]
	_check(String(lvl1["line"]) == "KNIGHT" and int(lvl1["level"]) == 1 and String(lvl1["picked"]) == "B",
		"首段解析，实际 %s" % str(lvl1))
	_check(bool(lvl1["unlocked"]) == false, "首段（B）未选 → False")
	# 实存样本可解析
	var sample := ClassAdvSystem.parse_skill_table("ROGUE_SKILL_3_B,False,ROGUE_SKILL_3_A,False,False")
	_check(sample.size() == 1 and String(sample[0]["line"]) == "ROGUE" and int(sample[0]["level"]) == 3)
	print("[TEST] classadv save ok (Upgrade* 5 段 + UpgradeClassSave 25 组)")


func _test_sprites() -> void:
	var avail := ClassAdvSystem.sprite("upgrade_btn", "available")
	_check(avail.size() == 4 and int(avail[2]) == 197 and int(avail[3]) == 206,
		"ADVANCE CLASS 按钮 197×206，实际 %s" % str(avail))
	var unav := ClassAdvSystem.sprite("upgrade_btn", "unavailable")
	_check(int(unav[1]) == 99)
	var sel := ClassAdvSystem.sprite("upgrade_btn", "selected")
	_check(int(sel[0]) == 198)
	_check(ClassAdvSystem.atlas_path().ends_with("ClassAdvAtlas.png"))
	var box := ClassAdvSystem.sprite("upgrade_box", "idle")
	_check(box.size() == 4, "技能条 rect 缺失")
	print("[TEST] classadv sprites ok (3 态 ADVANCE CLASS 按钮)")
