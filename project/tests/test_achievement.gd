extends SceneTree
## 成就纯逻辑 headless 测试：
##   godot --headless --path <project> --script res://tests/test_achievement.gd

const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")

var data: Dictionary = {}


func _initialize() -> void:
	data = _load("res://data/achievements.json")
	assert(not data.is_empty(), "achievements.json 缺失")
	_test_data_shape()
	_test_one_time()
	_test_accumulative()
	_test_session()
	_test_points_and_view()
	_test_triggers()
	_test_medal_and_income()
	_test_rank_thresholds()
	_test_recent()
	print("[TEST] achievement ALL PASS")
	# 场景结构冒烟是异步的（要等一帧让 _ready 跑完），PASS 后再 quit
	_ui_smoke()


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _test_data_shape() -> void:
	var ach: Dictionary = data.get("achievements", {})
	assert(ach.size() == 54, "应有 54 条成就（108 存档键 = 54×2 槽位），实际 %d" % ach.size())
	var types := {}
	var points := 0
	for code: String in ach.keys():
		var a: Dictionary = ach[code]
		types[String(a["type"])] = int(types.get(String(a["type"]), 0)) + 1
		points += int(a["points"])
		assert(not String(a["name"]).is_empty(), "%s 应有名" % code)
		assert(not String(a["description"]).is_empty(), "%s 应有描述" % code)
		assert(bool(a["text_zh_mirror_matches"]), "%s text_zh 镜像应与存档一致" % code)
		assert(String(a["type"]) in ["One_time", "Session", "Accumulative"], "%s type 非法" % code)
	assert(points == int(data["_meta"]["total_points"]), "总点数应与 _meta 一致")
	assert(int(types.get("One_time", 0)) > 0, "应有 One_time 成就")
	assert(int(types.get("Accumulative", 0)) > 0, "应有 Accumulative 成就")
	print("[TEST] achievement data_shape ok (54 条, %d 点, %s)" % [points, str(types)])


func _test_one_time() -> void:
	var st: Dictionary = AchievementSystem.new_state(data)
	# U1「Fully upgrade Administrations」goal=1、One_time
	var code := "U1"
	assert(int(st[code]["goal"]) == 1)
	var r := AchievementSystem.add_count(st, code, 1.0)
	assert(bool(r["ok"]))
	assert(bool(r["unlocked"]), "达到 goal=1 应解锁")
	st = r["state"]
	assert(bool(st[code]["is_achieved"]))
	assert(int(r["points"]) > 0)
	# 已解锁后不再累加
	var again := AchievementSystem.add_count(st, code, 5.0)
	assert(not bool(again["unlocked"]))
	assert(is_equal_approx(float(again["state"][code]["count"]), 1.0), "One_time 解锁后 count 不应继续涨")
	assert(not bool(AchievementSystem.add_count(st, "NO_SUCH", 1.0)["ok"]))
	print("[TEST] achievement one_time ok (points=%d)" % int(r["points"]))


func _test_accumulative() -> void:
	# 找一条 Accumulative 且 goal>1 的成就
	var code := ""
	for c: String in data["achievements"].keys():
		var a: Dictionary = data["achievements"][c]
		if String(a["type"]) == "Accumulative" and int(a["goal_count"]) > 1:
			code = c
			break
	assert(not code.is_empty(), "应存在 goal>1 的 Accumulative 成就")
	var goal: int = int(data["achievements"][code]["goal_count"])
	var st: Dictionary = AchievementSystem.new_state(data)
	var unlocked_at := -1
	for i in goal + 1:
		var r := AchievementSystem.add_count(st, code, 1.0)
		st = r["state"]
		if bool(r["unlocked"]):
			unlocked_at = i + 1
			break
	assert(unlocked_at == goal, "应在第 %d 次累计时解锁，实际 %d" % [goal, unlocked_at])
	assert(bool(st[code]["is_achieved"]))
	assert(is_equal_approx(float(AchievementSystem.progress(st, code)), 1.0))
	print("[TEST] achievement accumulative ok (%s goal=%d)" % [code, goal])


func _test_session() -> void:
	# 若数据里暂无 Session 类，构造一条验证逻辑（类型语义来自枚举，不涉及数值编造）
	var has_session := false
	for c: String in data["achievements"].keys():
		if String(data["achievements"][c]["type"]) == "Session":
			has_session = true
			break
	var st: Dictionary = AchievementSystem.new_state(data)
	var code := "U1"
	st[code]["type"] = "Session"
	st[code]["goal"] = 3.0
	st = AchievementSystem.add_count(st, code, 2.0)["state"]
	assert(is_equal_approx(float(st[code]["count"]), 2.0))
	st = AchievementSystem.start_session(st)
	assert(is_equal_approx(float(st[code]["count"]), 0.0), "StartSession 应清零 Session 类计数")
	st = AchievementSystem.add_count(st, code, 3.0)["state"]
	assert(bool(st[code]["is_achieved"]))
	print("[TEST] achievement session ok (data_has_session=%s)" % str(has_session))


func _test_points_and_view() -> void:
	var st: Dictionary = AchievementSystem.new_state(data)
	assert(int(AchievementSystem.total_points(st)) == 0)
	assert(int(AchievementSystem.max_points(data)) == int(data["_meta"]["total_points"]))
	assert(int(AchievementSystem.achieved_count(st)) == 0)

	var r := AchievementSystem.add_count(st, "B1", 1.0)
	st = r["state"]
	assert(int(AchievementSystem.total_points(st)) > 0)
	assert(int(AchievementSystem.achieved_count(st)) == 1)

	var list := AchievementSystem.list_achievements(data, st)
	assert(list.size() == 54)
	assert(String(list[0]["group"]) <= String(list[list.size() - 1]["group"]), "列表应按 group 排序")
	var only := AchievementSystem.list_achievements(data, st, true)
	assert(only.size() == 1, "只筛已解锁应剩 1 条")
	var b1: Dictionary = {}
	for item: Dictionary in list:
		if String(item["code"]) == "B1":
			b1 = item
	assert(bool(b1["is_achieved"]) and is_equal_approx(float(b1["progress"]), 1.0))

	# 存档行格式：10 行
	var line: String = AchievementSystem.to_save_line(data["achievements"]["B1"], st["B1"])
	assert(line.split("\n").size() == 10, "AchManagerSave 应为 10 行")
	assert(line.contains("True"))
	print("[TEST] achievement points/views ok (points=%d)" % int(AchievementSystem.total_points(st)))


## 事件钩子（P1 B9）：54 条成就都有 trigger；on_event 的 count/threshold/match 语义与解锁。
func _test_triggers() -> void:
	var ach: Dictionary = data["achievements"]
	for code: String in ach.keys():
		var t: Dictionary = (ach[code] as Dictionary).get("trigger", {})
		assert(not t.is_empty(), "%s 应有 trigger" % code)
		assert(String(t["event"]) != "", "%s trigger 缺 event" % code)
		assert(String(t["kind"]) in ["count", "threshold", "match"], "%s kind 非法" % code)
		assert(bool(t.get("inferred", false)), "%s 应标 inferred" % code)
	# 阈值逐字来自成就描述
	assert(int(ach["B1"]["trigger"]["threshold"]) == 10)
	assert(int(ach["C1"]["trigger"]["threshold"]) == 3)
	assert(int(ach["C3"]["trigger"]["threshold"]) == -1)
	assert(String(ach["Q6"]["trigger"]["value"]) == "blade")
	assert(String(ach["R8"]["trigger"]["value"]) == "unique_irvine")
	var ev: Dictionary = data.get("event_hooks", {}).get("_events", {})
	assert(ev.size() >= 10, "事件目录应 ≥10 个，实际 %d" % ev.size())

	# count：Q1 完成 5 个任务
	var st: Dictionary = AchievementSystem.new_state(data)
	for i in 5:
		st = AchievementSystem.on_event(st, data, "quest_completed", {})["state"]
	assert(bool(st["Q1"]["is_achieved"]), "Q1 完成 5 个任务应解锁")
	assert(not bool(st["Q2"]["is_achieved"]), "Q2 需 20 个")
	# threshold：连胜 10 解锁 B1
	var st2: Dictionary = AchievementSystem.new_state(data)
	var r := AchievementSystem.on_event(st2, data, "battlethon_win_streak", {"streak": 10})
	assert(bool(r["state"]["B1"]["is_achieved"]))
	assert(Array(r["unlocked"]).has("B1"))
	# match：招募指定 unique
	var st3: Dictionary = AchievementSystem.new_state(data)
	var r3 := AchievementSystem.on_event(st3, data, "unique_recruited",
		{"unit_id": "unique_corthello", "field": "uniqueClericVillage"})
	assert(bool(r3["state"]["R7"]["is_achieved"]), "招募 Corthello 应解锁 R7")
	assert(not bool(r3["state"]["R8"]["is_achieved"]))
	# require：无败夺冠
	var st4: Dictionary = AchievementSystem.new_state(data)
	assert(not bool(AchievementSystem.on_event(st4, data, "league_won",
		{"league": "city", "no_loss": false})["state"]["L3"]["is_achieved"]))
	assert(bool(AchievementSystem.on_event(st4, data, "league_won",
		{"league": "city", "no_loss": true})["state"]["L3"]["is_achieved"]))
	# 存档往返（与其他场景共用 achievements_state 键）
	var save := {}
	AchievementSystem.save_state(r3["state"], save)
	assert(save.has(AchievementSystem.SAVE_KEY))
	assert(bool(AchievementSystem.load_state(data, save)["R7"]["is_achieved"]))
	print("[TEST] achievement triggers ok (54 条 trigger / %d 个事件 / 三态语义)" % ev.size())


## 奖励向界面的数据推导（奖章等级 / 月收入）：原版表未导出，本重制按成就点线性推导。
## 640 点均分 50 级（12.8 点/级）；每 1 点每月 +2 金、每 40 点每月 +1 晶 → 0 点 = 0 金 + 0 晶。
func _test_medal_and_income() -> void:
	var st: Dictionary = AchievementSystem.new_state(data)
	var ms := AchievementSystem.medal_summary(data, st)
	assert(int(ms["level"]) == 1, "0 点应为 Lv.1")
	assert(int(ms["levels"]) == 50, "奖章等级上限应为 50")
	assert(int(ms["max_points"]) == 640)
	assert(is_equal_approx(float(ms["points_per_level"]), 12.8), "640 点 / 50 级 = 12.8 点每级")
	assert(is_zero_approx(float(ms["ratio"])), "0 点进度条应为空")
	assert(not bool(ms["is_max"]))
	var inc := AchievementSystem.monthly_income(st)
	assert(int(inc["gold"]) == 0 and int(inc["crystal"]) == 0, "0 点收入应为 0 金 + 0 晶")
	assert(AchievementSystem.income_formula().contains("2 金"))

	# 5 条解锁 = 30+30+30+20+10 = 120 点 → Lv.10 / 50、月收入 240 金 + 3 晶
	# （Accumulative 的 R15/R16 goal>1，用 999 一次推满；One_time 达到 goal 后不再累加）
	for code: String in ["D6", "D7", "R16", "R15", "B1"]:
		st = AchievementSystem.add_count(st, code, 999.0)["state"]
	ms = AchievementSystem.medal_summary(data, st)
	assert(int(ms["points"]) == 120, "5 条成就应共 120 点，实际 %d" % int(ms["points"]))
	assert(int(ms["level"]) == 10, "120 点应为 Lv.10，实际 %d" % int(ms["level"]))
	assert(int(ms["achieved"]) == 5)
	assert(is_equal_approx(float(ms["ratio"]), 120.0 / 640.0))
	inc = AchievementSystem.monthly_income(st)
	assert(int(inc["gold"]) == 240, "120 点应为 240 金/月")
	assert(int(inc["crystal"]) == 3, "120 点应为 3 晶/月")

	# 满点：Lv.50、进度拉满、54 条全解锁
	var full: Dictionary = AchievementSystem.new_state(data)
	for code: String in (data["achievements"] as Dictionary).keys():
		full = AchievementSystem.add_count(full, code, 999.0)["state"]
	ms = AchievementSystem.medal_summary(data, full)
	assert(int(ms["points"]) == 640)
	assert(int(ms["level"]) == 50, "满点应为 Lv.50，实际 %d" % int(ms["level"]))
	assert(is_equal_approx(float(ms["ratio"]), 1.0))
	assert(bool(ms["is_max"]))
	assert(int(ms["achieved"]) == 54)
	inc = AchievementSystem.monthly_income(full)
	assert(int(inc["gold"]) == 1280)
	assert(int(inc["crystal"]) == 16)
	print("[TEST] achievement medal/income ok (0→Lv.1 0金0晶 / 120点→Lv.10 240金3晶)")


## 原版六档徽章阈值（`RankingReqAry`，从 SWF AVM2 P-code 解出）：
##   RankingReqAry[0..3] = 50/200/500/900，[4] = 全部成就点（原版 67 条 = 1080）。
##   判定：pts >= [4] → 5；pts > [3] → 4；pts > [2] → 3；pts > [1] → 2；pts > [0] → 1；否则 0。
## 重制数据 54 条 / 640 点不同源 → 按占比等比换算（1080 时回到原值）。
func _test_rank_thresholds() -> void:
	# 原版 1080 点制：边界逐点核对（含「严格大于」与满点「>=」的差异）
	var orig := {0: 0, 50: 0, 51: 1, 200: 1, 201: 2, 500: 2, 501: 3, 900: 3,
		901: 4, 1079: 4, 1080: 5}
	for pts: int in orig.keys():
		assert(AchievementSystem.rank_for_points(pts, 1080) == int(orig[pts]),
			"原版 %d 点应为 A%d" % [pts, int(orig[pts])])
	# 换算成「进入该档最少点数」：原版严格大于 → 51/201/501/901
	assert(AchievementSystem.rank_thresholds(1080) == [51, 201, 501, 901],
		"1080 点制阈值应为 [51,201,501,901]，实际 %s" % str(AchievementSystem.rank_thresholds(1080)))
	# 总量为 0 / 负数时不炸
	assert(AchievementSystem.rank_for_points(0, 0) == 0)
	assert(AchievementSystem.rank_thresholds(0).is_empty())

	# 重制 640 点制：50/200/500/900 × 640/1080 = 29.63/118.52/296.30/533.33 → 30/119/297/534
	assert(AchievementSystem.rank_thresholds(640) == [30, 119, 297, 534],
		"640 点制阈值应为 [30,119,297,534]，实际 %s" % str(AchievementSystem.rank_thresholds(640)))
	var remap := {0: 0, 29: 0, 30: 1, 118: 1, 119: 2, 296: 2, 297: 3, 533: 3, 534: 4, 639: 4, 640: 5}
	for pts: int in remap.keys():
		assert(AchievementSystem.rank_for_points(pts, 640) == int(remap[pts]),
			"重制 %d 点应为 A%d" % [pts, int(remap[pts])])

	# 六档称号（原版 RankingTitlesArray 原样）
	assert(AchievementSystem.rank_title(0) == "乡镇英雄")
	assert(AchievementSystem.rank_title(5) == "联赛传奇")
	assert(AchievementSystem.rank_title(-3) == "乡镇英雄", "rank 越界应夹到 0")
	assert(AchievementSystem.rank_title(99) == "联赛传奇", "rank 越界应夹到 5")

	# medal_summary 接线：空档 A0、120 点 A2（>118.5）、满点 A5
	var st: Dictionary = AchievementSystem.new_state(data)
	var ms := AchievementSystem.medal_summary(data, st)
	assert(int(ms["rank"]) == 0, "0 点应为 A0")
	assert(String(ms["rank_title"]) == "乡镇英雄")
	assert(ms["rank_thresholds"] == [30, 119, 297, 534], "medal_summary 应带 640 点制阈值")
	assert(int(ms["next_rank_points"]) == 30, "0 点距离 A1 还需 30 点")
	for code: String in ["D6", "D7", "R16", "R15", "B1"]:
		st = AchievementSystem.add_count(st, code, 999.0)["state"]
	ms = AchievementSystem.medal_summary(data, st)
	assert(int(ms["points"]) == 120)
	assert(int(ms["rank"]) == 2, "120 点应为 A2（阈值 119），实际 A%d" % int(ms["rank"]))
	assert(String(ms["rank_title"]) == "国都圣骑士")
	assert(int(ms["next_rank_points"]) == 177, "120 点距离 A3(297) 还需 177 点")
	var full: Dictionary = AchievementSystem.new_state(data)
	for code: String in (data["achievements"] as Dictionary).keys():
		full = AchievementSystem.add_count(full, code, 999.0)["state"]
	ms = AchievementSystem.medal_summary(data, full)
	assert(int(ms["points"]) == 640)
	assert(int(ms["rank"]) == 5, "满点应为 A5")
	assert(int(ms["next_rank_points"]) == 0, "满档不应再有下一档")
	print("[TEST] achievement rank ok (原版 50/200/500/900/1080 → A0-A5；640 制 30/119/297/534)")


## 「最近的成就」5 格：只取已解锁、按 achieved_time 倒序、最多 5 条。
func _test_recent() -> void:
	var st: Dictionary = AchievementSystem.new_state(data)
	assert(AchievementSystem.recent_achievements(data, st, 5).is_empty(), "空档不应有最近成就")
	for code: String in ["B1", "C1", "D1"]:
		st = AchievementSystem.add_count(st, code, 999.0)["state"]
	var recent := AchievementSystem.recent_achievements(data, st, 5)
	assert(recent.size() == 3, "3 条解锁应返回 3 条，实际 %d" % recent.size())
	var codes := {}
	for it: Dictionary in recent:
		codes[String(it["code"])] = true
		assert(it.has("index"), "最近成就条目应带 index（取徽章图用）")
	assert(codes.has("B1") and codes.has("C1") and codes.has("D1"))
	# 同一秒解锁 → 按成就列表序号稳定排序
	assert(String(recent[0]["code"]) == "B1", "同秒解锁应按列表序号，B1 在前")
	assert(AchievementSystem.recent_achievements(data, st, 2).size() == 2, "limit 应截断")
	# 解锁满 6 条后只留 5 条
	for code: String in ["D3", "D6", "D7"]:
		st = AchievementSystem.add_count(st, code, 1.0)["state"]
	assert(AchievementSystem.recent_achievements(data, st, 5).size() == 5)
	print("[TEST] achievement recent ok (只取已解锁 / 最多 5 条 / 带 index)")


## 场景结构冒烟：总结页（奖章等级/收入/进度/最近 5 格）+ 细节页（54 条列表）+ 双页签。
## 数据全部走系统推导，这里只校验界面确实读到了这些推导结果。
## 用 _check 计数而不是 assert：断言失败会中断函数，导致 SceneTree 永远不 quit。
var _ui_fails := 0


func _uc(cond: bool, msg: String) -> void:
	if cond:
		return
	_ui_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _ui_smoke() -> void:
	# 清掉内存里的成就存档，保证界面对应「空档」（不写盘：_ready 只读）
	var ss = root.get_node_or_null("SaveSystem")
	if ss != null and (ss.data as Dictionary).has("achievements_state"):
		(ss.data as Dictionary).erase("achievements_state")
	var packed = load("res://scenes/achievement.tscn")
	_uc(packed != null, "achievement.tscn 应可加载")
	if packed == null:
		quit(1)
		return
	var inst = packed.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	for n: String in ["PageSummary", "PageDetail", "MedalBig", "MedalLevel", "MedalPoints",
			"Income", "MedalProgress", "ProgressText", "Recent5", "TabSummary", "TabDetail",
			"DetailList", "Status", "Back"]:
		_uc(inst.find_child(n, true, false) != null, "成就界面缺少节点 %s" % n)
	# 最近成就固定 5 格（按 RecentSlotN 数，徽章贴图是另一层子节点）
	var recent5 = inst.find_child("Recent5", true, false)
	var slots := 0
	if recent5 != null:
		for c in recent5.get_children():
			if String(c.name).begins_with("RecentSlot"):
				slots += 1
	_uc(slots == 5, "最近成就应为 5 格，实际 %d" % slots)
	var level_l = inst.find_child("MedalLevel", true, false)
	_uc(level_l != null and (level_l as Label).text == "1 / 50 级", "空档应显示中文等级")
	_uc(recent5.get_node("RecentName0").text == "尚未解锁", "空档应显示中文空位说明")
	var income_row = inst.find_child("Income", true, false)
	_uc(income_row != null and income_row.get_child_count() >= 6, "收入行应有图标 + 数值控件")
	# 大徽章：空档（0 点 → 原版 rank A0）贴 A0 图；六档贴图都能取到
	var medal_big = inst.find_child("MedalBig", true, false)
	var a0_tex = inst._medal_tex(0)
	_uc(medal_big != null and a0_tex != null, "大徽章应有 A0 贴图")
	_uc(medal_big != null and (medal_big as TextureRect).texture == a0_tex,
		"空档大徽章应显示 A0（原版 rank 0）")
	for r in 6:
		_uc(inst._medal_tex(r) != null, "A%d 徽章贴图应可加载" % r)
	_uc(inst._medal_tex(0) != inst._medal_tex(5), "A0 与 A5 应是不同贴图")
	# 双页签切换
	inst._show_tab(1)
	_uc(inst.get_node("PageDetail").visible and not inst.get_node("PageSummary").visible,
		"切到细节列表应隐藏总结页")
	inst._show_tab(0)
	_uc(inst.get_node("PageSummary").visible and not inst.get_node("PageDetail").visible,
		"切回总结应隐藏细节页")
	# 细节页 54 行
	inst._show_tab(1)
	await process_frame
	var list = inst.find_child("DetailList", true, false)
	_uc(list != null and (list as VBoxContainer).get_child_count() == 54,
		"细节列表应有 54 行，实际 %s" % str((list as VBoxContainer).get_child_count() if list else -1))
	var chinese := RegEx.create_from_string("[一-龥]")
	for row in list.get_children():
		var title := row.find_child("Title", true, false) as Label
		var condition := row.find_child("Condition", true, false) as Label
		_uc(chinese.search(title.text) != null and chinese.search(condition.text) != null,
			"%s 应有中文名和解锁条件" % row.name)
		_uc(not title.tooltip_text.contains("_"), "%s 不应向玩家显示内部事件名" % row.name)
	_uc(list.get_node("Row_L7").find_child("Condition", true, false).text.contains("不败"), "王者联赛解锁条件应与当前规则一致")
	_uc(list.get_node("Row_R15").find_child("Condition", true, false).text.contains("5 名"), "独特角色数量应按当前目标显示")
	if _ui_fails > 0:
		print("[TEST] achievement ui FAILED (%d)" % _ui_fails)
		inst.queue_free()
		await process_frame
		quit(1)
		return
	print("[TEST] achievement ui ok (总结/细节双页签 · 5 格 · Lv/收入/进度 · 54 行)")
	inst.queue_free()
	await process_frame
	quit()
