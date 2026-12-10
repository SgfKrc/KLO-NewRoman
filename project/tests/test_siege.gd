extends SceneTree
## 围城纯逻辑 + 界面结构 headless 测试：
##   godot --headless --path <project> --script res://tests/test_siege.gd
##
## 第三轮（原版单领地弹窗形态）新增：
##   - monthly_yield：locations.json 的 yield 字典取用 / "TODO" 回退实拍值并标 inferred
##   - UI 结构：14 张领地卡 + 单领地弹窗（缩略图 / 难度★ / ATTACKER / 开销 / 需要时间 / 月收益 / 后退·遭遇）

const SiegeSystem := preload("res://scripts/systems/siege_system.gd")

var data: Dictionary = {}
var locations: Dictionary = {}


func _initialize() -> void:
	data = _load("res://data/siege.json")
	locations = _load("res://data/locations.json")
	assert(not data.is_empty(), "siege.json 缺失")
	assert(not locations.is_empty(), "locations.json 缺失")
	_test_data_shape()
	_test_cost_formula()
	_test_state_machine()
	_test_gate()
	_test_serialize_roundtrip()
	_test_monthly_yield()
	print("[TEST] siege logic ALL PASS")
	# 场景结构冒烟是异步的（要等一帧让 _ready 跑完），PASS 后再 quit
	_ui_smoke()


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _test_data_shape() -> void:
	var pts: Dictionary = data.get("siege_points", {})
	assert(pts.size() == 14, "应有 14 个围城点，实际 %d" % pts.size())
	var by_type := {}
	for pid: String in pts.keys():
		var p: Dictionary = pts[pid]
		by_type[String(p["siege_type"])] = int(by_type.get(String(p["siege_type"]), 0)) + 1
		assert(int(p["difficulty"]) >= 1 and int(p["difficulty"]) <= 5, "%s difficulty 应在 1-5" % pid)
		assert(int(p["required_days"]) > 0, "%s required_days 应 > 0" % pid)
		assert((p["enemy"] as Dictionary).get("total_stats") != null, "%s 应有 enemy.total_stats" % pid)
		# locations.json 有同 id 的领地图鉴条目（弹窗左图与月收益都按这个 id 取）
		assert(locations.has(pid), "locations.json 应含 %s（弹窗缩略图/月收益的数据源）" % pid)
	assert(int(by_type["village"]) == 6, "乡镇 6 个")
	assert(int(by_type["town"]) == 4, "城镇 4 个")
	assert(int(by_type["city"]) == 3, "城市 3 个")
	assert(int(by_type["capital"]) == 1, "城堡 1 个")
	var states: Array = data.get("event_states", [])
	assert(states == ["UNAVAILABLE", "AVAILABLE", "IDLE", "SIEGE", "SIEGED"], "状态枚举应与 TklEvent.EventState 一致")
	print("[TEST] siege data_shape ok (14 点: %s)" % str(by_type))


func _test_cost_formula() -> void:
	# locations.json 的例子：1 个 T2 Lv3 打乡镇 = (2*10 + 3^2*100) + 100 = 1020
	var cost := SiegeSystem.siege_cost([{"tier": 2, "level": 3}], 0, data)
	assert(cost == 1020, "乡镇 1 个 T2Lv3 费用应为 1020，实际 %d" % cost)
	# 多单位 + 更高类型
	var cost2 := SiegeSystem.siege_cost([{"tier": 1, "level": 1}, {"tier": 3, "level": 5}], 3, data)
	var expect2 := 1500 + (1 * 10 + 1 * 1 * 100) + (3 * 10 + 25 * 100)
	assert(cost2 == expect2, "组合费用应为 %d，实际 %d" % [expect2, cost2])
	# 空队伍只付基础价
	assert(SiegeSystem.siege_cost([], 1, data) == 300)
	print("[TEST] siege cost_formula ok (T2Lv3@乡镇=%d)" % cost)


func _test_state_machine() -> void:
	var pid := "village_01"
	var st: Dictionary = SiegeSystem.new_point_state()
	assert(String(st["state"]) == "UNAVAILABLE")

	# 原版只有 TklEvent 状态到 AVAILABLE 才能开工 → 先按月度事件开放
	st = SiegeSystem.open_monthly_events({"village_01": st}, data, 1)["points"]["village_01"]
	assert(String(st["state"]) == "AVAILABLE")

	# AVAILABLE + 金币够 → 可开打
	var check := SiegeSystem.can_siege(pid, st, data, 9999)
	assert(bool(check["ok"]), "AVAILABLE + 够钱应可围城")
	var p: Dictionary = SiegeSystem.point_of(pid, data)

	var day := 10
	var started := SiegeSystem.start_siege(pid, st, data, day, [{"tier": 2, "level": 3}], 9999)
	assert(bool(started["ok"]), "开始围城应成功")
	assert(int(started["cost"]) == 1020)
	assert(int(started["end_day"]) == day + int(p["required_days"]))
	st = started["state"]
	assert(String(st["state"]) == "SIEGE")
	assert(not SiegeSystem.can_siege(pid, st, data, 9999)["ok"], "围城中不应重复开打")

	# 未到天数不能结算
	var early := SiegeSystem.resolve_siege(pid, st, data, true, day + 1)
	assert(not bool(early["ok"]))
	assert(String(early["reason"]) == "siege_not_finished")

	# 到期结算胜利 → SIEGED
	var done := SiegeSystem.resolve_siege(pid, st, data, true, int(started["end_day"]))
	assert(bool(done["ok"]))
	assert(bool(done["captured"]))
	assert(String(done["next_state"]) == "SIEGED")
	assert(bool(done["reward_missing"]), "围城奖励材料未导出，应显式标记")
	assert((done["reward"] as Dictionary).is_empty(), "不得编造奖励数值")
	assert(not SiegeSystem.can_siege(pid, done["state"], data, 9999)["ok"], "已占领不应再围城")

	# 失败 → 回到 AVAILABLE，可再打
	var st2: Dictionary = SiegeSystem.new_point_state()
	st2["state"] = "AVAILABLE"
	st2 = SiegeSystem.start_siege(pid, st2, data, 1, [], 9999)["state"]
	var lost := SiegeSystem.resolve_siege(pid, st2, data, false, 99)
	assert(String(lost["next_state"]) == "AVAILABLE")
	assert(not bool(lost["captured"]))
	print("[TEST] siege state_machine ok (required_days=%d)" % int(p["required_days"]))


func _test_gate() -> void:
	var pid := "capital_01"
	# 默认状态 UNAVAILABLE → 不可围城（原版 TklEvent 只有 AVAILABLE 能开工）
	var st: Dictionary = SiegeSystem.new_point_state()
	var closed := SiegeSystem.can_siege(pid, st, data, 99999)
	assert(not bool(closed["ok"]), "UNAVAILABLE 不应可围城")
	assert(String(closed["reason"]) == "not_available", "未开放的理由应是 not_available，实际 %s" % String(closed["reason"]))
	assert(String(closed["gate_source"]) == "TklEvent.EventState")
	# 原版没有战力解锁门槛 → required_stats 必须显式 null（不再是自造 heuristic）
	assert(closed.get("required_stats") == null, "原版没有战力门槛 → required_stats 应为 null")
	assert(not closed.has("gate_is_heuristic"), "自造的 gate_is_heuristic 字段应已删除")

	# 月度事件开放 → AVAILABLE 后可围城；费用门槛独立生效
	var opened := SiegeSystem.open_monthly_events({"capital_01": st}, data, 1)
	assert(Array(opened["opened"]).size() == 1, "月度事件应开放 1 处")
	assert(bool(opened.get("open_count_missing", false)), "月度开放数量未导出，应显式标记")
	var avail: Dictionary = opened["points"]["capital_01"]
	assert(String(avail["state"]) == "AVAILABLE")
	var poor := SiegeSystem.can_siege(pid, avail, data, 0)
	assert(not bool(poor["ok"]) and String(poor["reason"]) == "no_gold", "金币不足应拒绝")
	assert(int(poor["required_gold"]) > 0, "应给出所需金币")
	var rich := SiegeSystem.can_siege(pid, avail, data, 999999)
	assert(bool(rich["ok"]), "AVAILABLE + 够钱应可围城")
	assert(String(rich["gate_source"]) == "TklEvent.EventState")
	assert(rich.get("required_stats") == null, "可围城时也不应有战力门槛")
	assert(int(rich["enemy_stats"]) > 0, "敌军战力只作战斗强度展示")
	assert(not SiegeSystem.can_siege("no_such_point", avail, data, 99999)["ok"])
	print("[TEST] siege gate ok (TklEvent 状态 + 费用；无战力门槛，capital cost=%d)" % int(rich["cost"]))


func _test_serialize_roundtrip() -> void:
	var pts := {}
	for pid: String in data["siege_points"].keys():
		pts[pid] = SiegeSystem.new_point_state()
	pts["village_01"]["state"] = "SIEGED"
	pts["village_01"]["captured"] = true
	var text: String = SiegeSystem.serialize_points(pts, data)
	assert(text.contains(";"), "应分号分隔")
	assert(text.contains("SIEGED"), "应含状态")
	var back: Dictionary = SiegeSystem.parse_points(text)
	assert(back.size() == pts.size(), "反序列化条数应一致（%d vs %d）" % [back.size(), pts.size()])
	var hilltown: Dictionary = {}
	for code: String in back.keys():
		if code.contains("Hilltown"):
			hilltown = back[code]
	assert(bool(hilltown.get("captured", false)), "Hilltown 应反序列化为已占领")
	var report := SiegeSystem.monthly_report(pts)
	assert(int(report["captured_count"]) == 1)
	assert(report["gold"] == null, "月度产出汇总数值未导出，应为 null（单领地 yield 走 monthly_yield）")
	print("[TEST] siege serialize_roundtrip ok (%d 点)" % back.size())


## 月产出：locations.json 的 yield 字典优先；仍是 "TODO" 的领地按实拍回退并标 inferred。
func _test_monthly_yield() -> void:
	# 1) Hilltown 已在 locations.json 落数据（来自原版实拍）：不再推断，数值即实拍值
	var hill: Dictionary = SiegeSystem.monthly_yield("village_01", data, locations)
	assert(int(hill["gold"]) == 400, "Hilltown 月金应 400，实际 %d" % int(hill["gold"]))
	assert(int(hill["kurestal"]) == 2, "Hilltown 月晶应 2")
	assert(int(hill["training_point"]) == 1, "Hilltown 月训练点应 1")
	assert(bool(hill["inferred"]), "实拍单一来源，仍标记 inferred（非官方产出表）")
	assert(String(hill["source"]).contains("ingame_siege.png"), "应记录数据来源（实拍）")

	# 2) 其余 13 处 yield 仍是 "TODO" → 回退实拍值 + inferred，且不写成数据
	var luogh: Dictionary = SiegeSystem.monthly_yield("village_02", data, locations)
	assert(bool(luogh["inferred"]), "yield=TODO 的领地必须标记 inferred")
	assert(int(luogh["gold"]) == 400 and int(luogh["kurestal"]) == 2 and int(luogh["training_point"]) == 1,
		"回退值应为实拍 HILLTOWN 行 +400/+2/+1")
	assert(String(locations["village_02"]["yield"]) == "TODO", "回退不得改写 locations.json 的数据")

	# 3) 未知领地也不崩，仍回退 + 标记
	var unknown: Dictionary = SiegeSystem.monthly_yield("no_such_point", data, locations)
	assert(bool(unknown["inferred"]))
	for pid: String in data["siege_points"].keys():
		var y: Dictionary = SiegeSystem.monthly_yield(pid, data, locations)
		assert(int(y["gold"]) >= 0 and int(y["kurestal"]) >= 0 and int(y["training_point"]) >= 0,
			"%s 月产出不能为负" % pid)
	print("[TEST] siege monthly_yield ok (Hilltown 400/2/1 实拍；其余回退推断)")


# ── 界面结构冒烟：列表 14 卡 + 单领地弹窗（原版形态） ───────────────
var _ui_fails := 0


func _uc(cond: bool, msg: String) -> void:
	if cond:
		return
	_ui_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _ui_smoke() -> void:
	var ss = root.get_node_or_null("SaveSystem")
	if ss == null:
		print("[TEST] siege ui FAILED (SaveSystem 不可用)")
		quit(1)
		return
	# 只读态：Hilltown 可围城；1 个 T1Lv1 单位 → 乡镇费用 100 + (1*10 + 1²*100) = 210（与原版实拍 -210 同值）
	var pts := {}
	for pid: String in data["siege_points"].keys():
		pts[pid] = {"state": "UNAVAILABLE", "siege_started_day": -1, "siege_end_day": -1,
			"captured": false, "last_result": ""}
	pts["village_01"]["state"] = "AVAILABLE"
	pts["town_01"]["state"] = "SIEGE"
	pts["town_01"]["siege_started_day"] = 1
	pts["town_01"]["siege_end_day"] = 4
	ss.data = {"gold": 2800, "kurestal": 131, "day": 3, "_slot": 0,
		"units": {"knight": {"tier": 1, "level": 1}}, "siege_points": pts}

	var packed = load("res://scenes/siege.tscn")
	_uc(packed != null, "siege.tscn 应可加载")
	if packed == null:
		print("[TEST] siege ui FAILED (场景加载失败)")
		quit(1)
		return
	var inst = packed.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame

	# 1) 列表视图：14 张领地卡（不再是 14 行的纯文本列表）
	var cards := 0
	for c in inst.get_children():
		if String(c.name).begins_with("Card_"):
			cards += 1
	_uc(cards == 14, "应有 14 张领地卡，实际 %d" % cards)
	for n: String in ["Status", "DayButton", "EventButton", "Back", "Header"]:
		_uc(inst.find_child(n, true, false) != null, "围城界面缺少节点 %s" % n)

	# 2) 有 AVAILABLE 领地 → 进入即弹出该领地弹窗（原版从地图点领地即弹窗）
	var dlg = inst.find_child("Dialog", true, false)
	_uc(dlg != null, "弹窗节点 Dialog 缺失")
	_uc(dlg != null and dlg.visible, "有可围城领地时应自动打开弹窗")
	# 3) 弹窗内容 = 原版单领地形态
	_uc(_text_of(inst, "DlgName") == "HILLTOWN", "领地名应为 HILLTOWN，实际 %s" % _text_of(inst, "DlgName"))
	_uc(_text_of(inst, "DlgDays") == "3 DAYS", "需要时间应为 3 DAYS，实际 %s" % _text_of(inst, "DlgDays"))
	_uc(_text_of(inst, "DlgCost") == "-210", "攻城开销应为 -210，实际 %s" % _text_of(inst, "DlgCost"))
	_uc(_text_of(inst, "DlgRole") == "ATTACKER", "角色应为 ATTACKER")
	_uc(_text_of(inst, "DlgYieldGold") == "+400", "月金应 +400，实际 %s" % _text_of(inst, "DlgYieldGold"))
	_uc(_text_of(inst, "DlgYieldCrystal") == "+2", "月晶应 +2")
	_uc(_text_of(inst, "DlgYieldTP") == "+1", "月训练点应 +1")
	_uc(inst.find_child("DlgYieldNote", true, false) != null, "月产出为推断时应显示标注")
	_uc(inst.find_child("DlgThumb", true, false) != null, "弹窗缺少左侧领地缩略图")
	_uc(inst.find_child("DlgCastle", true, false) != null, "弹窗缺少城堡插图")
	# 难度星：difficulty=1 → 5 颗里 1 颗亮
	var stars = inst.find_child("DlgStars", true, false)
	var lit := 0
	if stars != null:
		for s in stars.get_children():
			if bool(s.get_meta("on", false)):
				lit += 1
	_uc(stars != null and stars.get_child_count() == 5, "难度应有 5 颗星")
	_uc(lit == 1, "Hilltown 难度 1 → 应 1 颗亮星，实际 %d" % lit)
	# 4) 底部「后退 / 遭遇 -cost」
	var back_btn = inst.find_child("DlgBack", true, false)
	var fight = inst.find_child("DlgChallenge", true, false)
	_uc(back_btn != null and (back_btn as Button).text == "后退", "底部应有「后退」")
	_uc(fight != null and (fight as Button).text.contains("遭遇") and (fight as Button).text.contains("-210"),
		"底部主按钮应为「遭遇 -210」，实际 %s" % ((fight as Button).text if fight else "缺失"))
	_uc(fight != null and not (fight as Button).disabled, "可围城时「遭遇」应可点")

	# 5) 换领地：城堡（未开放 / 难度 5 / 6 天 / 费用 1610）
	inst._open_dialog("capital_01")
	await process_frame
	_uc(_text_of(inst, "DlgName") == "CALDEMOUNT", "切换后应显示 CALDEMOUNT，实际 %s" % _text_of(inst, "DlgName"))
	_uc(_text_of(inst, "DlgDays") == "6 DAYS", "城堡需要时间应为 6 DAYS")
	_uc(_text_of(inst, "DlgCost") == "-1610", "城堡费用应为 -1610（1500+110）")
	lit = 0
	stars = inst.find_child("DlgStars", true, false)
	if stars != null:
		for s in stars.get_children():
			if bool(s.get_meta("on", false)):
				lit += 1
	_uc(lit == 5, "城堡难度 5 → 应 5 颗亮星，实际 %d" % lit)
	fight = inst.find_child("DlgChallenge", true, false)
	_uc(fight != null and (fight as Button).disabled, "未开放领地的「遭遇」应禁用")
	_uc(fight != null and (fight as Button).text.contains("未开放"), "未开放时按钮应说明原因")

	# 6) 围攻中：按钮变「围攻中 · 第 N 天可结算」并禁用
	inst._open_dialog("town_01")
	await process_frame
	_uc(_text_of(inst, "DlgName") == "HOLLORIM", "城镇围城态应显示 HOLLORIM")
	fight = inst.find_child("DlgChallenge", true, false)
	_uc(fight != null and (fight as Button).disabled and (fight as Button).text.contains("围攻中"),
		"围攻中未到期应禁用并提示天数，实际 %s" % ((fight as Button).text if fight else "缺失"))

	# 7) 关闭 → 回列表；点列表卡重新打开（按钮接线）
	inst._close_dialog()
	await process_frame
	dlg = inst.find_child("Dialog", true, false)
	_uc(dlg != null and not dlg.visible, "关闭后弹窗应隐藏")
	var card = inst.find_child("Card_village_02", true, false)
	_uc(card is Button, "列表卡 Card_village_02 应为可点按钮")
	if card is Button:
		(card as Button).pressed.emit()
		await process_frame
		dlg = inst.find_child("Dialog", true, false)
		_uc(dlg != null and dlg.visible, "点列表卡应打开弹窗")
		_uc(_text_of(inst, "DlgName") == "LUOGH", "点第二张卡应显示 LUOGH，实际 %s" % _text_of(inst, "DlgName"))
	# 8) 点遮罩关闭
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	inst._on_scrim_input(click)
	await process_frame
	dlg = inst.find_child("Dialog", true, false)
	_uc(dlg != null and not dlg.visible, "点遮罩应关闭弹窗")

	if _ui_fails > 0:
		print("[TEST] siege ui FAILED (%d)" % _ui_fails)
		inst.queue_free()
		await process_frame
		quit(1)
		return
	print("[TEST] siege ALL PASS")
	inst.queue_free()
	await process_frame
	quit()


func _text_of(inst: Node, node_name: String) -> String:
	var n = inst.find_child(node_name, true, false)
	return (n as Label).text if n is Label else ""
