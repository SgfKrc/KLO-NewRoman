extends SceneTree
## Hub / Lobby 结构测试（docs/hub-lobby.md）。
##
## 语义变化说明：
##   旧版 game_hub.gd 是「14 个文字按钮 2 列动态生成」，本测试断言的是按钮数与文案。
##   重做后主界面按原版 Lobby 组织：世界地图背景 + 顶栏 + 7 图标导航 + 底部编队条，
##   其余系统入口收进底栏「更多系统」面板 —— 所以断言改成按**节点/元数据**检查结构：
##     · 顶栏：日期文案（年/月/周/日）、金币/水晶/TP 数值来自注入的存档、周内日进度条 7 段
##     · 导航：7 个 Nav_<id> 按钮齐全、每格有图标 sprite 或退回文字、徽章有 N DAYS、任务红点
##     · 编队：5 个槽、单位槽读存档、第 4/5 槽 LOCKED 显示 -3000
##     · 接线：导航按钮都连了回调（不真点击，避免 change_scene 把测试场景拆掉）

const NAV_EXPECT := ["recruit", "training", "units", "nextmatch", "quest", "league", "settings"]
const GOLD := Color("#F2C14E")
const LOCKED_PRICE := "-3000"
const SAVE_GOLD := 2850
const SAVE_DAY := 4

var _fails: Array = []


func _initialize() -> void:
	_run()


func _run() -> void:
	var content_db = root.get_node_or_null("ContentDB")
	var save_sys = root.get_node_or_null("SaveSystem")
	if content_db:
		content_db.load_all()
	if save_sys:
		save_sys.data = save_sys._default_data()
		# 注入接近原版截图的存档（顶栏 2850 金 / 0 水晶 / 4 日 / 1 个骑士 / 1 个进行中任务）
		save_sys.data["gold"] = SAVE_GOLD
		save_sys.data["kurestal"] = 0
		save_sys.data["tp"] = 10
		save_sys.data["day"] = SAVE_DAY
		save_sys.data["units"] = {
			"knight": {"unit_id": "knight", "level": 1, "tier": 1},
		}
		save_sys.data["quests"] = {"active_quests": {"q_bandit_camp": 3}}
	else:
		_fail("SaveSystem autoload 缺失")

	var scene := load("res://scenes/game_hub.tscn")
	if scene == null:
		_fail("无法加载 res://scenes/game_hub.tscn")
		_finish()
		return
	var inst = scene.instantiate()
	root.add_child(inst)
	await create_timer(0.6).timeout

	_check_topbar(inst)
	_check_navbar(inst)
	_check_party(inst)
	_check_footer(inst)

	inst.queue_free()
	await create_timer(0.2).timeout
	_finish()


# ── 顶栏 ──────────────────────────────────────────────────

func _check_topbar(inst: Node) -> void:
	var bar := inst.find_child("TopBar", true, false)
	if bar == null:
		_fail("缺少 TopBar 节点")
		return

	var date: Label = bar.find_child("DateLabel", true, false) as Label
	if date == null:
		_fail("顶栏缺少 DateLabel")
	else:
		for word in ["年", "月", "周", "日"]:
			if not date.text.contains(word):
				_fail("DateLabel 文案缺少「%s」：%s" % [word, date.text])
		if not date.text.contains(str(SAVE_DAY)):
			_fail("DateLabel 未反映存档 day=%d：%s" % [SAVE_DAY, date.text])

	var gold: Label = bar.find_child("GoldLabel", true, false) as Label
	if gold == null:
		_fail("顶栏缺少 GoldLabel")
	elif gold.text != str(SAVE_GOLD):
		_fail("GoldLabel 应为 %d，实际 %s" % [SAVE_GOLD, gold.text])

	var crystal: Label = bar.find_child("CrystalLabel", true, false) as Label
	if crystal == null:
		_fail("顶栏缺少 CrystalLabel")
	elif crystal.text != "0":
		_fail("CrystalLabel 应为 0，实际 %s" % crystal.text)

	var tp: Label = bar.find_child("TpLabel", true, false) as Label
	if tp == null:
		_fail("顶栏缺少 TpLabel")
	elif not tp.text.begins_with("10/"):
		_fail("TpLabel 应为 当前/上限（10/N），实际 %s" % tp.text)

	# 周内日进度：7 段，前 day 段为金色
	var prog := bar.find_child("DayProgress", true, false)
	if prog == null:
		_fail("顶栏缺少 DayProgress 进度条")
		return
	var segs := 0
	var golden := 0
	for child in prog.get_children():
		var seg := child as ColorRect
		if seg == null:
			continue
		segs += 1
		if seg.color.is_equal_approx(GOLD):
			golden += 1
	if segs != 7:
		_fail("DayProgress 应有 7 段，实际 %d" % segs)
	if golden != SAVE_DAY:
		_fail("DayProgress 金色段应等于 day=%d，实际 %d" % [SAVE_DAY, golden])


# ── 7 图标导航 ─────────────────────────────────────────────

func _check_navbar(inst: Node) -> void:
	var bar := inst.find_child("NavBar", true, false)
	if bar == null:
		_fail("缺少 NavBar 节点")
		return

	var found: Array = []
	for child in bar.get_children():
		var b := child as Button
		if b == null or not b.name.begins_with("Nav_"):
			continue
		var id := String(b.name).substr(4)
		found.append(id)
		# 文案
		if String(b.get_meta("nav_label", "")).is_empty():
			_fail("Nav_%s 缺少 nav_label 元数据" % id)
		# 图标：要么有 sprite，要么退回文字按钮（text 非空）
		var icon := String(b.get_meta("nav_icon", ""))
		var has_text := not b.text.is_empty()
		if icon.is_empty() and not has_text:
			_fail("Nav_%s 既没有图标也没有文字（会成为空按钮）" % id)
		# 目标：存在场景或有 goto 兜底
		var scene := String(b.get_meta("nav_scene", ""))
		var goto := String(b.get_meta("nav_goto", ""))
		if scene.is_empty() and goto.is_empty():
			_fail("Nav_%s 没有目标场景也没有 goto 兜底" % id)
		if not scene.is_empty() and not ResourceLoader.exists(scene):
			_fail("Nav_%s 目标场景不存在：%s" % [id, scene])
		# 接线：pressed 必须有连接（只查连接，不真点击）
		if b.pressed.get_connections().is_empty():
			_fail("Nav_%s 的 pressed 没有连接" % id)

	for id in NAV_EXPECT:
		if not found.has(id):
			_fail("导航缺少 Nav_%s（实际：%s）" % [id, ", ".join(found)])

	# 「下一场比赛 N DAYS」金徽章
	var nm := bar.find_child("Nav_nextmatch", true, false) as Button
	if nm != null:
		var days: Label = nm.find_child("BadgeDays", true, false) as Label
		if days == null:
			_fail("下一场比赛徽章缺少 BadgeDays 文案")
		elif not days.text.contains("DAYS"):
			_fail("下一场比赛徽章文案应含 DAYS，实际 %s" % days.text)
		var caption: Label = nm.find_child("BadgeCaption", true, false) as Label
		if caption == null or caption.text != "下一场比赛":
			_fail("下一场比赛徽章标题应为「下一场比赛」")

	# 任务红点（存档里 1 个进行中任务 → 红点数字 1）
	var quest := bar.find_child("Nav_quest", true, false) as Button
	if quest != null:
		var dot: Label = quest.find_child("QuestDotNum", true, false) as Label
		if dot == null:
			_fail("有进行中任务但 Nav_quest 没有红点数字")
		elif dot.text != "1":
			_fail("任务红点应为 1，实际 %s" % dot.text)


# ── 底部编队条 ─────────────────────────────────────────────

func _check_party(inst: Node) -> void:
	var bar := inst.find_child("PartyBar", true, false)
	if bar == null:
		_fail("缺少 PartyBar 节点")
		return
	var slots := bar.find_child("PartySlots", true, false)
	if slots == null:
		_fail("缺少 PartySlots 节点")
		return
	if slots.get_child_count() != 5:
		_fail("编队条应有 5 孔，实际 %d" % slots.get_child_count())
		return

	var s1 := slots.get_child(0)
	var name_label: Label = s1.find_child("UnitName", true, false) as Label
	if String(s1.get_meta("slot_unit", "")).is_empty():
		_fail("第 1 孔应读存档单位 knight，slot_unit 为空")
	elif name_label == null:
		_fail("第 1 孔缺少 UnitName 文案")
	elif not name_label.text.to_lower().contains("knight"):
		_fail("第 1 孔名字应来自 units.json（Knight），实际 %s" % name_label.text)
	if s1.find_child("HpFill", true, false) == null:
		_fail("单位孔缺少 HP 条")
	if s1.find_child("Level", true, false) == null:
		_fail("单位孔缺少 LV 标签")

	# 第 4/5 孔 LOCKED：显示 -3000
	for idx in [3, 4]:
		var slot := slots.get_child(idx)
		if not bool(slot.get_meta("slot_locked", false)):
			_fail("第 %d 孔应为 LOCKED" % (idx + 1))
			continue
		var price: Label = slot.find_child("LockedPrice", true, false) as Label
		if price == null:
			_fail("第 %d 孔缺少 LockedPrice 文案" % (idx + 1))
		elif price.text != LOCKED_PRICE:
			_fail("第 %d 孔解锁价应为 %s，实际 %s" % [idx + 1, LOCKED_PRICE, price.text])
		if slot.find_child("LockedLabel", true, false) == null:
			_fail("第 %d 孔缺少 LOCKED 字样" % (idx + 1))


# ── 底栏 / 更多系统 ────────────────────────────────────────

func _check_footer(inst: Node) -> void:
	var footer := inst.find_child("Footer", true, false)
	if footer == null:
		_fail("缺少 Footer 节点")
		return
	var more := footer.find_child("MoreSystemsButton", true, false) as Button
	if more == null:
		_fail("底栏缺少「更多系统」按钮")
	else:
		var panel := inst.find_child("MorePanel", true, false)
		if panel == null:
			_fail("缺少 MorePanel 面板")
		else:
			if panel.visible:
				_fail("MorePanel 初始应隐藏")
			more.pressed.emit()
			if not panel.visible:
				_fail("点击「更多系统」后 MorePanel 未展开")
			if panel.find_child("MoreGrid", true, false) == null:
				_fail("MorePanel 缺少入口网格")
			panel.visible = false

	for btn_name in ["CreditsButton", "BgmButton", "SfxButton", "MenuButton"]:
		if footer.find_child(btn_name, true, false) == null:
			_fail("底栏缺少 %s" % btn_name)


# ── 结果 ──────────────────────────────────────────────────

func _fail(msg: String) -> void:
	_fails.append(msg)


func _finish() -> void:
	if _fails.is_empty():
		print("[TEST] hub PASS (topbar 5 fields / 7 nav icons / 5 party slots / footer)")
		quit(0)
		return
	for m in _fails:
		print("[TEST] hub FAIL: %s" % m)
	print("[TEST] hub FAIL (%d 项)" % _fails.size())
	quit(1)
