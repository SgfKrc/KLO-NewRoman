extends SceneTree
## Battlethon 竞技场纯逻辑 headless 测试：
##   godot --headless --path <project> --script res://tests/test_battlethon.gd
## 奖励常量（100 / 100 / 1 / 0.2）与边界分支都来自反汇编，见 data/battlethon.json 的 _source。

const BattlethonSystem := preload("res://scripts/systems/battlethon_system.gd")

var data: Dictionary = {}


func _initialize() -> void:
	_run()


func _run() -> void:
	data = _load("res://data/battlethon.json")
	assert(not data.is_empty(), "battlethon.json 缺失")
	_test_data_shape()
	_test_reward_formula()
	_test_reward_edges()
	_test_streak_flow()
	_test_leave_and_claim()
	_test_achievements()
	_test_month_reset()
	_test_save_roundtrip()
	print("[TEST] battlethon ALL PASS")
	await _scene_smoke()
	quit()


## 场景冒烟：实例化 res://scenes/battlethon.tscn，验证 _ready 里的 UI 构建与数据读取不崩溃。
## 重做后按原版实拍断言弹窗要素：标题带 / 内容面板 / 大徽章（盾 + 齿轮 logo）/ 丝带戳章 /
## 下一场奖励（200 金 + 1 水晶）/ 最佳纪录 0 / 进行战斗按钮 / 角落调试行。
func _scene_smoke() -> void:
	# 干净存档：连胜 0 / 最佳 0（对照原版实拍）
	var save_system := root.get_node_or_null("SaveSystem")
	assert(save_system != null, "SaveSystem autoload 缺失")
	save_system.data = save_system._default_data()
	save_system.data["battlethon"] = {
		"streak": 0, "best": 0, "matches": 0,
		"banked_gold": 0, "banked_kurestal": 0,
		"last_month": 0, "back_from": false,
	}
	var packed = load("res://scenes/battlethon.tscn")
	assert(packed != null, "battlethon.tscn 加载失败")
	var inst = packed.instantiate()
	assert(inst != null, "battlethon.tscn 实例化失败")
	root.add_child(inst)
	await create_timer(1.0).timeout
	assert(inst.is_inside_tree(), "场景应立即进入场景树")

	# ── 弹窗要素（原版：居中弹窗 + 深灰面板 + 徽章 + 丝带 + 奖励 + 最佳纪录 + 底部按钮带）──
	for node_name in ["Window", "TitleBandHi", "Panel", "PanelNoise", "WindowTitle",
			"CloseButton", "StampRibbon", "BestRecordBox", "BattleButton"]:
		assert(inst.get_node_or_null(node_name) != null, "弹窗缺少节点 %s" % node_name)
	var labels: Dictionary = inst._labels
	for key in ["shout", "taunt", "body", "streak", "next_gold", "next_kurestal",
			"best", "stamp1", "stamp2"]:
		assert(labels.has(key) and labels[key] is Label, "缺少标签 _labels[%s]" % key)
	assert(String(labels["next_gold"].text) == "200", "初始下一场奖励应为 200 金")
	assert(String(labels["next_kurestal"].text) == "1", "初始下一场奖励应为 1 水晶")
	assert(String(labels["best"].text) == "0", "初始最佳纪录应为 0")
	assert(inst.get_node("WindowTitle").text == "竞技场")
	assert(labels.stamp1.text == "竞技场" and labels.stamp2.text == "开始挑战")
	assert(labels.body.text.contains("竞技场") and not labels.body.text.contains("BATTLETHON"))
	assert(String(labels["shout"].text) != "", "正文应有中文文案（原版 CN 缺字，重制自写）")
	var primary: Button = inst.get_node("BattleButton")
	assert(String(primary.text) == "进行战斗", "主按钮应为「进行战斗」，实际 %s" % primary.text)
	assert(not primary.pressed.get_connections().is_empty(), "「进行战斗」必须接上回调")

	# ── 交互链路：快速胜 → 连胜 1、下一场 400 / 1、最佳 1；连胜 2 → 700 / 2 ──
	inst._resolve(true)
	assert(int(inst._state["streak"]) == 1, "场景内胜利应连胜 +1")
	assert(int(inst._state["banked_gold"]) == 200, "第 1 场应累积 200 金")
	assert(String(labels["next_gold"].text) == "400", "连胜 1 时下一场应为 400 金")
	assert(String(labels["next_kurestal"].text) == "1", "连胜 1 时下一场应为 1 水晶（1+0.2*3 截断）")
	assert(String(labels["best"].text) == "1", "最佳纪录应跟上连胜")
	assert(inst.get_node("StampRibbon").visible and labels.stamp1.visible and labels.stamp2.visible)
	assert(labels.stamp1.text == "连胜 1 场" and labels.stamp2.text == "继续挑战")
	assert(not labels.body.text.contains("BATTLETHON"))
	inst._resolve(true)
	assert(String(labels["next_gold"].text) == "700", "连胜 2 时下一场应为 700 金")
	assert(String(labels["next_kurestal"].text) == "2", "连胜 2 时下一场应为 2 水晶（1+0.2*6 截断）")
	assert(String(labels["best"].text) == "2")

	# ── 失败 → 本次结束：按钮换成「重新入场」、文案换 Lost 段 ──
	inst._resolve(false)
	assert(int(inst._state["streak"]) == 0, "失败后连胜清零")
	assert(String(primary.text) == "重新入场", "结束后主按钮应为「重新入场」，实际 %s" % primary.text)
	assert(labels.stamp2.text == "重新入场" and not labels.body.text.contains("BATTLETHON"))
	assert("梳理" not in String(labels["shout"].text) and String(labels["shout"].text) != "",
		"失败态应有 Lost 文案")
	assert(not String(labels["body"].text).contains("怯场"), "失败态正文不应还是 Init 文案")
	var gold := int(save_system.data.get("gold", 0))
	var crystals := int(save_system.data.get("kurestal", 0))
	assert(save_system.load_game(), "两胜一负后存档可读")
	inst._state = inst._load_state()
	assert(inst._state.finished and inst._state.last_month == 1, "首月读档保留结束状态")
	primary.pressed.emit()
	assert(not inst._state.finished and not inst._state.back_from and inst._state.matches == 0)
	assert(inst._state.banked_gold == 600 and inst._state.banked_kurestal == 2 and inst._state.best == 2)
	assert(save_system.load_game())
	inst._state = inst._load_state()
	assert(not inst._state.finished and inst._state.best == 2, "重新入场后读档不回到失败状态")
	inst._on_claim()
	inst._on_claim()
	assert(save_system.data.gold == gold + 600 and save_system.data.kurestal == crystals + 2, "待领只能领取一次")
	inst._resolve(true)
	inst._on_leave()
	assert(save_system.load_game())
	inst._state = inst._load_state()
	assert(inst._state.finished and inst._state.banked_gold == 200, "主动离开读档仍能领取")
	inst._on_claim()
	primary.pressed.emit()
	assert(inst._state.banked_gold == 0 and inst._state.best == 2, "先领后重开不恢复已领取奖励")
	inst._resolve(true)
	inst._on_next_month()
	assert(save_system.load_game())
	inst._state = inst._load_state()
	assert(inst._state.last_month == 2 and inst._state.streak == 0 and inst._state.matches == 0)
	assert(inst._state.finished and inst._state.banked_gold == 200 and inst._state.best == 2)
	primary.pressed.emit()
	inst._on_claim()
	assert(save_system.data.gold == gold + 1000 and save_system.data.kurestal == crystals + 4)
	assert(save_system.load_game() and save_system.data.battlethon.banked_gold == 0)
	print("[TEST] battlethon reentry, claim and month rollover PASS")

	# ── 逐场奖励表（原调试面板资料）：默认隐藏，切换可见 ──
	var table: Control = inst.get_node_or_null("RewardTable")
	assert(table != null and not table.visible, "奖励表默认应隐藏")
	inst._toggle_table()
	assert(table.visible, "点「逐场奖励表」应打开浮层")
	inst._toggle_table()
	assert(not table.visible, "再点应关闭浮层")

	inst.queue_free()
	await create_timer(0.1).timeout
	print("[TEST] battlethon scene PASS")


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _test_data_shape() -> void:
	assert(float(data["reward"]["gold"]["init"]) == 100.0, "金币 init 常量应为 100.0")
	assert(float(data["reward"]["gold"]["increment"]) == 100.0, "金币 increment 应为 100.0")
	assert(float(data["reward"]["kurestal"]["init"]) == 1.0, "库雷斯塔 init 应为 1.0")
	assert(absf(float(data["reward"]["kurestal"]["increment"]) - 0.2) < 0.0001, "库雷斯塔 increment 应为 0.2")
	assert(int(data["state_enum"]["Init"]) == 0 and int(data["state_enum"]["Win"]) == 1 and int(data["state_enum"]["Lost"]) == 2)
	assert((data["achievements"] as Array).size() == 4, "应有 B1-B4 四条连胜成就")
	var streaks: Array = []
	for a: Dictionary in data["achievements"]:
		streaks.append(int(a["streak"]))
	assert(streaks == [10, 15, 20, 30], "连槛应为 10/15/20/30（Decathon 等），实际 %s" % str(streaks))
	# 重做资料：ui 段（图集 sprite 名 + 中文文案 + 关键矩形）必须存在且与界面一致
	var ui: Dictionary = data.get("ui", {})
	assert(not ui.is_empty(), "缺少 ui 重做资料段（docs/battlethon-ui.md 的映射）")
	assert(String(ui.get("atlas", "")) == "BattlethonAtlas")
	var sprites: Dictionary = ui.get("sprites", {})
	for key in ["shield", "logo", "win_ribbon"]:
		assert(sprites.has(key), "ui.sprites 缺少 %s" % key)
	var strs: Dictionary = ui.get("strings_zh", {})
	assert(String(strs.get("window_title", "")) == "BATTLETHON")
	assert(String(strs.get("stamp", "")) == "START BATTLETHON", "戳章按实拍应为 START BATTLETHON")
	for key in ["init_shout", "init_body", "win_body", "lost_body", "fight", "reenter", "best_record"]:
		assert(strs.has(key) and String(strs[key]) != "", "ui.strings_zh 缺少 %s" % key)
	# 关键矩形与 battlethon.gd 的常量一致（防数据/代码漂移）
	var layout: Dictionary = ui.get("layout_zh", {})
	var win_rect: Array = layout.get("window", [])
	assert(win_rect.size() == 4 and int(win_rect[0]) == 82 and int(win_rect[1]) == 51
		and int(win_rect[2]) == 1116 and int(win_rect[3]) == 564, "窗口矩形应与 gd 常量一致")
	var panel_rect: Array = layout.get("panel", [])
	assert(panel_rect.size() == 4 and int(panel_rect[0]) == 102 and int(panel_rect[1]) == 144
		and int(panel_rect[2]) == 1076 and int(panel_rect[3]) == 406, "面板矩形应与 gd 常量一致")
	# sprite 名必须在 data/ui_sprites.json 的 BattlethonAtlas 里真实存在
	var sprite_db := _load("res://data/ui_sprites.json")
	var atlas_sprites: Dictionary = (sprite_db.get("BattlethonAtlas", {}) as Dictionary).get("sprites", {})
	for key in ["shield", "logo", "win_ribbon"]:
		assert(atlas_sprites.has(String(sprites.get(key))),
			"图集里没有 sprite：%s" % String(sprites.get(key)))
	print("[TEST] battlethon data_shape ok (100/100 金, 1/0.2 水晶, B1-B4)")


func _test_reward_formula() -> void:
	# gold = 100 + 100*Σi ; kurestal = 1 + 0.2*Σi（截断）
	var cases := [
		[1, 200, 1],
		[2, 400, 1],
		[3, 700, 2],
		[4, 1100, 3],
		[5, 1600, 4],
		[10, 5600, 12],
		[15, 12100, 25],
		[20, 21100, 43],
		[30, 46600, 94],
	]
	for c: Array in cases:
		var n: int = int(c[0])
		var r := BattlethonSystem.reward_for(n, data)
		assert(int(r["gold"]) == int(c[1]), "连胜 %d：金币应为 %d，实际 %d" % [n, c[1], int(r["gold"])])
		assert(int(r["kurestal"]) == int(c[2]), "连胜 %d：库雷斯塔应为 %d，实际 %d" % [n, c[2], int(r["kurestal"])])
		assert(int(r["triangular"]) == BattlethonSystem.triangular(n))
	assert(BattlethonSystem.triangular(10) == 55)
	assert(BattlethonSystem.triangular(0) == 0 and BattlethonSystem.triangular(-3) == 0)
	# Flash 版对照（线性 200·n / 1+round(0.2n)），仅记录版本差异，不参与实现
	var fr: Dictionary = data["flash_reference"]
	for row: Dictionary in fr["table"]:
		var n: int = int(row["streak"])
		var g := n * 200
		var k := 1 + int(round(float(n) * 0.2))
		assert(g == int(row["gold"]), "Flash 版 n=%d 金币应为 %d" % [n, g])
		assert(k == int(row["kurestal"]), "Flash 版 n=%d 水晶应为 %d" % [n, k])
	assert(int(BattlethonSystem.reward_for(10, data)["gold"]) == 5600)
	assert(int(fr["table"][2]["gold"]) == 2000, "对照：n=10 时 Flash 2000 vs 移动版 5600")
	# 数据表里记录的档位必须与算出来的一致（防止文档与实现漂移）
	for row: Dictionary in data["reward"]["table"]:
		var r2 := BattlethonSystem.reward_for(int(row["streak"]), data)
		assert(int(r2["gold"]) == int(row["gold"]), "表内 streak=%d 金币不一致" % int(row["streak"]))
		assert(int(r2["kurestal"]) == int(row["kurestal"]), "表内 streak=%d 库雷斯塔不一致" % int(row["streak"]))
	print("[TEST] battlethon reward_formula ok (n(n+1)/2 累进)")


func _test_reward_edges() -> void:
	# 反汇编：n==0 → 0/0（0x5EC2B4 cbz → 0x5ECAC4）
	var z := BattlethonSystem.reward_for(0, data)
	assert(int(z["gold"]) == 0 and int(z["kurestal"]) == 0)
	assert(String(z["source"]) == "edge_zero")
	# 反汇编：n<0 → 100/1（0x5EC2BC b.le → 0x5ECAD0 mov w8,#0x64 / fmov s0,#1.0）
	var n := BattlethonSystem.reward_for(-1, data)
	assert(int(n["gold"]) == 100 and int(n["kurestal"]) == 1)
	assert(String(n["source"]) == "edge_negative")
	print("[TEST] battlethon reward_edges ok (n=0 → 0/0, n<0 → 100/1)")


func _test_streak_flow() -> void:
	var st: Dictionary = BattlethonSystem.new_state()
	assert(int(st["streak"]) == 0 and int(st["matches"]) == 0)
	var r := BattlethonSystem.resolve_battle(st, true, data)
	assert(bool(r["ok"]) and int(r["streak"]) == 1)
	assert(int(r["reward"]["gold"]) == 200, "第 1 场胜利 200 金")
	st = r["state"]
	assert(int(st["banked_gold"]) == 200 and int(st["best"]) == 1)
	assert(int(BattlethonSystem.next_match_number(st)) == 2, "场次显示 = count+1")
	st = BattlethonSystem.resolve_battle(st, true, data)["state"]
	assert(int(st["streak"]) == 2 and int(st["banked_gold"]) == 600)  # 200 + 400
	# 输：连胜清零、本次结束、banked 保留
	var lose := BattlethonSystem.resolve_battle(st, false, data)
	assert(bool(lose["ok"]) and not bool(lose["won"]))
	assert(int(lose["state"]["streak"]) == 0)
	assert(int(lose["lost_streak"]) == 2)
	assert(bool(lose["state"]["finished"]))
	assert(int(lose["state"]["banked_gold"]) == 600, "输掉不清空已赢到的奖励")
	# 结束后不能再打
	var again := BattlethonSystem.resolve_battle(lose["state"], true, data)
	assert(not bool(again["ok"]) and String(again["reason"]) == "session_finished")
	print("[TEST] battlethon streak_flow ok (连胜累加 / 失败清零 / banked 保留)")


func _test_leave_and_claim() -> void:
	var st: Dictionary = BattlethonSystem.new_state()
	for i in 3:
		st = BattlethonSystem.resolve_battle(st, true, data)["state"]
	assert(int(st["streak"]) == 3)
	assert(int(st["banked_gold"]) == 1300)  # 200+400+700
	# 主动离开：连胜作废（面板原文 / ApplyCloseBattletthonPanel → count=0），已赢的仍可领
	var lv := BattlethonSystem.leave(st)
	assert(int(lv["state"]["streak"]) == 0)
	assert(int(lv["discarded_streak"]) == 3)
	assert(int(lv["state"]["banked_gold"]) == 1300)
	var cl := BattlethonSystem.claim(lv["state"])
	assert(int(cl["reward"]["gold"]) == 1300)
	assert(int(cl["state"]["banked_gold"]) == 0)
	print("[TEST] battlethon leave_and_claim ok (离开清连胜 / 奖励照领)")


func _test_achievements() -> void:
	# 连胜 9 无成就；10 → B1 Decathon；15 → B1+B2；20 → +B3；30 → +B4
	assert((BattlethonSystem.achievements_reached(9, data) as Array).is_empty())
	var a10 := BattlethonSystem.achievements_reached(10, data)
	assert(a10 == ["B1"], "连胜 10 应触发 Decathon(B1)，实际 %s" % str(a10))
	var a15 := BattlethonSystem.achievements_reached(15, data)
	assert(a15.has("B1") and a15.has("B2"))
	var a30 := BattlethonSystem.achievements_reached(30, data)
	assert((a30 as Array).size() == 4, "连胜 30 应 B1-B4 全达成")
	# newly_reached：只有跨过门槛的那一条算新增
	var n1 := BattlethonSystem.newly_reached(9, 10, data)
	assert(n1 == ["B1"], "9→10 只新增 B1")
	var n2 := BattlethonSystem.newly_reached(10, 11, data)
	assert((n2 as Array).is_empty(), "10→11 不新增成就")
	# 走一遍连胜到 10，检查 resolve 返回的 achievements
	var st: Dictionary = BattlethonSystem.new_state()
	var hit: Array = []
	for i in 10:
		var r := BattlethonSystem.resolve_battle(st, true, data)
		st = r["state"]
		for code in r["achievements"]:
			hit.append(code)
	assert(hit.has("B1"), "打到 10 连胜应命中 B1")
	assert(int(st["best"]) == 10)
	print("[TEST] battlethon achievements ok (Decathon@10 / B1-B4@30)")


func _test_month_reset() -> void:
	var legacy := {"day": 31, "battlethon": {"streak": 3, "matches": 3, "last_month": 0}}
	var migrated := BattlethonSystem.current_session(legacy)
	assert(migrated.last_month == 2 and migrated.streak == 3 and migrated.best == 3, "旧档没有有效月份时接续当前连胜")
	legacy.battlethon = BattlethonSystem.to_save(migrated)
	legacy.calendar = {"year": 2, "month": 2}
	assert(BattlethonSystem.current_session(legacy).streak == 0, "不同年份的同名月份也要重置")
	assert(BattlethonSystem.from_save({"back_from": true, "streak": 0}).finished)
	assert(not BattlethonSystem.current_session({"day": 400}).finished, "首次入场可直接战斗")
	var st: Dictionary = BattlethonSystem.new_state()
	st["last_month"] = 3
	st = BattlethonSystem.resolve_battle(st, true, data)["state"]
	assert(int(st["streak"]) == 1)
	# 同月：不重置
	var same := BattlethonSystem.check_month(st, 3, data)
	assert(not bool(same["reset"]))
	assert(int(same["state"]["streak"]) == 1)
	# 跨月：连胜与场次归零（LastBattlethonMonth 语义）
	var next := BattlethonSystem.check_month(st, 4, data)
	assert(bool(next["reset"]))
	assert(int(next["state"]["streak"]) == 0)
	assert(int(next["state"]["matches"]) == 0)
	assert(int(next["state"]["last_month"]) == 4)
	print("[TEST] battlethon month_reset ok (跨月清零)")


func _test_save_roundtrip() -> void:
	var st: Dictionary = BattlethonSystem.new_state()
	st = BattlethonSystem.resolve_battle(st, true, data)["state"]
	st["last_month"] = 7
	var saved := BattlethonSystem.to_save(st)
	var back := BattlethonSystem.from_save(saved, data)
	assert(int(back["streak"]) == 1 and int(back["best"]) == 1)
	assert(int(back["last_month"]) == 7)
	# 原版键名（含空格）必须如实保留
	assert(String(BattlethonSystem.legacy_match_number_key(0)) == "BattlethonMatchNumber 0")
	assert(String(BattlethonSystem.legacy_match_number_key(1)) == "BattlethonMatchNumber 1")
	# 也接受原版字段名写法
	var legacy := BattlethonSystem.from_save({"best_battlethon_match_record": 12, "match_number": 4}, data)
	assert(int(legacy["best"]) == 12 and int(legacy["matches"]) == 4)
	print("[TEST] battlethon save_roundtrip ok (BattlethonMatchNumber 含空格兼容键)")
