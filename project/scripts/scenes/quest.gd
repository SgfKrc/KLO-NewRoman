extends Control
## 任务界面（列表 / 进度 / 操作）。
## 数据：res://data/quests.json（4 类 87 条）+ SaveSystem.data["quests"]
## 规则：scripts/systems/quest_system.gd（纯逻辑，已单测）
##
## DLC-1《魔幻神罗》（§5.3）：dlc_enabled == "magna_germania" 时，_data 先与 ContentDB.get_dlc()
## 的 quests_override 文案合并（只换 title/description/faction_label），页签与派系行改显示
## 帝国国教 / 新教教会 / 条顿骑士团 / 医院骑士团；DLC 关闭时所有显示与原版逐字一致。
##
## 视觉（第二轮还原）：森林副本场景做背景 → 顶部标题条 + 四个派系徽章页签（QuestAtlas 徽章）
## → 派系进度/声望行 → 原版表头条带 → 任务卡片（难度/奖励/天数/敌军/状态）→ 底部状态条。
## 布局对照见 docs/ui-restore.md；回调、数据读取与上一版完全一致。

const QuestSystem := preload("res://scripts/systems/quest_system.gd")
const DayLoopSystem := preload("res://scripts/systems/day_loop_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")
const DATA_PATH := "res://data/quests.json"
const SAVE_KEY := "quests"

const COLOR_BG := Color("#1E1230")
const COLOR_TEXT := Color("#F2EFF5")
const COLOR_MUTED := Color("#B3A9C6")
const COLOR_GOLD := Color("#FFD24A")

const TAB_TINT := {
	"royal": Color("#E8C34A"),
	"golden": Color("#F0B93A"),
	"blade": Color("#C8CDD6"),
	"shadow": Color("#B07CE8"),
}
const LIST_RECT := Rect2(40, 216, 1200, 388)

var _data: Dictionary = {}
var _state: Dictionary = {}
var _effects: Dictionary = {}
var _type: String = "royal"
var _list_box: VBoxContainer
var _tab_buttons: Dictionary = {}
var _header: Label
var _status: Label


func _ready() -> void:
	_data = _load_json(DATA_PATH)
	if _data.is_empty():
		_show_fatal("缺少 res://data/quests.json")
		return
	# DLC-1 Overlay：四大势力叙事覆写（§5.3）。DLC 关闭时 apply_dlc_quests 原样返回，行为不变。
	_data = QuestSystem.apply_dlc_quests(_data, _dlc_overlay())
	_state = _load_state()
	_effects = DayLoopSystem.facility_effects(SaveSystem.data)
	var result := GameState.last_battle_result
	if result.get("source") == "quest":
		var quest := QuestSystem.get_quest(_data, String(result.get("meta", {}).get("qid", "")))
		_type = String(quest.get("quest_type", _type))
		GameState.last_battle_result = {}
	_build_ui()
	_refresh()
	if result.get("source") == "quest":
		_status.text = String(result.get("note", ""))
	UI.guide(self, "quest", "第一份委托", "先试试难度 1 的委托。可同时接受多份，推进全队日程后逐一出战。若战力不足，可去黑市换金币招募队友。", Rect2(302, 268, 78, 42))


## DLC-1 覆盖层：ContentDB 按存档 SaveSystem.data.dlc_enabled 判定是否生效。
## 未启用 / ContentDB 未就绪 → 空字典（界面全部走原版）。
func _dlc_overlay() -> Dictionary:
	var cdb := get_node_or_null("/root/ContentDB")
	if cdb == null or not cdb.has_method("get_dlc"):
		return {}
	var dlc = cdb.get_dlc()
	return dlc if dlc is Dictionary else {}


func _tab_text(faction: String) -> String:
	return QuestSystem.faction_name(faction, _dlc_overlay())


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _load_state() -> Dictionary:
	return GameState._quest_state()


func _save() -> void:
	SaveSystem.data[SAVE_KEY] = QuestSystem.to_save(_state)
	SaveSystem.save_game()


func _build_ui() -> void:
	# 底：森林副本（quest_forest）+ 压暗
	UI.scene_bg(self, "quest_forest", {"tint": Color(0.52, 0.46, 0.66), "z": -22})
	UI.dim(self, 0.55, -20)
	UI.stage_lighting(self)

	var head := UI.header_bar(self, "任务公会",
		"可同时接受多份委托。点击任务查看详情，获胜可获得金币、水晶和派系声望。",
		Color("#4C3B78"), 68.0)
	head.name = "Header"

	# 四个派系页签：徽章图标 + 名称（选中态橙色描边）
	var tabs := HBoxContainer.new()
	tabs.position = Vector2(40, 78)
	tabs.size = Vector2(1200, 52)
	tabs.add_theme_constant_override("separation", 12)
	add_child(tabs)
	for t: String in QuestSystem.FACTIONS.keys():
		var b := Button.new()
		b.text = _tab_text(t)
		b.name = "Tab_%s" % t
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(291, 52)
		b.size = Vector2(291, 52)
		b.icon = UI.atlas_sprite(UI.ATLAS_QUEST, UI.FACTION_RECT[t])
		b.add_theme_constant_override("icon_max_width", 40)
		b.add_theme_constant_override("h_separation", 8)
		b.add_theme_font_size_override("font_size", 18)
		b.add_theme_color_override("font_outline_color", Color(0.07, 0.03, 0.11, 0.9))
		b.add_theme_constant_override("outline_size", 3)
		b.add_theme_color_override("font_color", Color(0.94, 0.90, 0.99))
		b.add_theme_color_override("font_pressed_color", COLOR_GOLD)
		b.add_theme_stylebox_override("normal",
			UI.plate_box(Color(0.26, 0.17, 0.39, 0.92), 5, 12))
		b.add_theme_stylebox_override("hover",
			UI.plate_box(Color(0.34, 0.23, 0.50, 0.96), 5, 12))
		b.add_theme_stylebox_override("pressed",
			UI.plate_box(Color(0.52, 0.34, 0.16, 0.98), 5, 12))
		b.add_theme_stylebox_override("focus", UI.focus_box())
		b.pressed.connect(_on_tab.bind(t))
		tabs.add_child(b)
		_tab_buttons[t] = b

	# 派系进度 / 声望行（数据文本由 _refresh 填）
	_header = UI.stat_chip(self, Rect2(40, 140, 1200, 40), "", Color("#E8C34A"), 17)
	_header.name = "FactionHeader"

	# 表头
	UI.table_head(self, Rect2(LIST_RECT.position.x, 186, LIST_RECT.size.x, 26), [
		{"text": "任务（悬停看描述）", "x": 50, "w": 210},
		{"text": "难度", "x": 270, "w": 70},
		{"text": "奖励（金币 / 水晶 / 声望）", "x": 352, "w": 330},
		{"text": "耗时 / 敌军", "x": 694, "w": 300},
		{"text": "状态", "x": 982, "w": 120},
	])

	# 列表底板
	var plate := UI.panel(self, LIST_RECT,
		{"tint": Color(0.10, 0.06, 0.16, 0.82), "margin": 8})
	plate.name = "ListPlate"

	var scroll := ScrollContainer.new()
	scroll.position = LIST_RECT.position + Vector2(8, 8)
	scroll.size = LIST_RECT.size - Vector2(16, 16)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list_box = VBoxContainer.new()
	_list_box.add_theme_constant_override("separation", 3)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list_box)

	_status = UI.status_bar(self, "接受任务后推进日程，到期后点击出战。获胜才能领取报酬。",
		Rect2(40, 612, 1200, 40))
	_status.name = "Status"

	var back := UI.royal_button(self, "返回王座厅", Rect2(1030, 660, 210, 36), "ghost", 16)
	back.name = "Back"
	back.pressed.connect(GameState.goto_hub)


func _on_tab(t: String) -> void:
	_type = t
	_refresh()


func _refresh() -> void:
	for t: String in _tab_buttons.keys():
		(_tab_buttons[t] as Button).button_pressed = (t == _type)
	var rep: Dictionary = _state["reputation"][_type]
	var total: int = int(_data["story_totals"][_type])
	var done: int = int(_state["total_story"][_type])
	var tier := int(rep.tier)
	var next := "已达最高档"
	if tier < QuestSystem.REPUTATION_HONOURED:
		next = "%d 点升至%s" % [QuestSystem.REMAKE_THRESHOLDS[tier], QuestSystem.TIER_NAMES[tier + 1]]
	if QuestSystem.GUILD_LEVELS.has(_type) and not _effects.quest_factions.has(_type):
		next = "新委托需任务公会 %d 级" % QuestSystem.GUILD_LEVELS[_type]
	_header.text = "%s　故事任务 %d / %d　声望 %s · %d 点　%s" % [
		_tab_text(_type), done, total, QuestSystem.TIER_NAMES[tier], int(rep.points), next,
	]
	_header.add_theme_color_override("font_color", TAB_TINT.get(_type, COLOR_GOLD))

	for c in _list_box.get_children():
		_list_box.remove_child(c)
		c.queue_free()

	var quests: Array = QuestSystem.quests_of_type(_data, _type)
	var i := 0
	for q: Dictionary in quests:
		var view := q if _data.get("_dlc_quests_applied", false) else QuestSystem.localized_quest(q)
		_list_box.add_child(_make_row(view, i))
		i += 1


func _blocked_text(quest: Dictionary, reason: String) -> String:
	match reason:
		"facility_locked":
			return "需任务公会 %d 级" % QuestSystem.GUILD_LEVELS[quest.quest_type]
		"reputation_locked":
			return "需声望%s" % QuestSystem.TIER_NAMES[QuestSystem.required_tier(quest)]
		_:
			return "委托不可用"


## 任务卡片：编号/难度/奖励/耗时敌军/状态 + 操作按钮。
func _make_row(q: Dictionary, index: int) -> Control:
	var qid := String(q["id"])
	var st := QuestSystem.quest_state(_state, qid)
	var block := QuestSystem.acceptance_block(_state, q, _effects) if st == "available" else ""
	var tint: Color = TAB_TINT.get(_type, COLOR_GOLD)

	var panel := Panel.new()
	panel.name = "QuestRow%d" % index
	panel.custom_minimum_size = Vector2(0, 42)
	panel.add_theme_stylebox_override("panel",
		UI.nine_box(UI.UI_PLATE, 5,
			Color(0.17, 0.10, 0.26, 0.90) if st != "completed" else Color(0.19, 0.24, 0.17, 0.90),
			2))
	var box := panel

	# 派系徽章（按任务序号从图集取，视觉锚点）
	UI.faction_badge(box, _type, Rect2(4, 8, 30, 26), Color(1, 1, 1, 0.92), 1)

	# 标题：有原版文本就显示标题，没有就显示「文本未导出」——不拿 qid 占位
	var title := QuestSystem.short_title(q, 22)
	var has_text := QuestSystem.has_text(q)
	if not has_text:
		title = "%s委托 · %02d" % [_tab_text(_type).get_slice(" ", 0), index + 1]
	var name_l := UI.label(box, title, Vector2(42, 9), 200.0, 16,
		Color(1, 0.97, 0.9) if has_text else Color(0.72, 0.68, 0.82), HORIZONTAL_ALIGNMENT_LEFT, 3)
	name_l.name = "Title"
	name_l.size = Vector2(208, 24)
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.z_index = 3
	# 完整标题 / 描述 / qid 放 tooltip（悬停可读，不占列表宽度）
	# DLC 生效时补一行「派系标签 · 叙事线」，关闭时该行为空、tooltip 与覆写前一致
	var dlc_tag := ""
	var flabel := QuestSystem.quest_faction_label(q)
	if not flabel.is_empty():
		var arc := String(q.get("arc_zh", "")).strip_edges()
		dlc_tag = "\n\n%s（%s）" % [flabel, arc] if not arc.is_empty() else "\n\n%s" % flabel
	var description := QuestSystem.quest_description(q) if has_text else "协助所属派系完成委托，准备 %d 天后出战。" % int(q.required_days)
	var full_title := QuestSystem.quest_title(q) if has_text else title
	panel.tooltip_text = full_title + "\n" + description + dlc_tag
	name_l.tooltip_text = panel.tooltip_text
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_show_detail(full_title, description + dlc_tag))

	var diff := UI.label(box, "难度 %d" % int(q["difficulty"]), Vector2(262, 10), 70.0, 14,
		tint, HORIZONTAL_ALIGNMENT_LEFT, 2)
	diff.size = Vector2(76, 22)
	diff.z_index = 3

	var award := QuestSystem.reward_for(q, _effects)
	var reward := UI.label(box, "%d 金  /  %d 水晶  /  %d 声望" % [
		award.gold, award.kurestal, award.rep_points],
		Vector2(344, 10), 330.0, 14, Color(0.93, 0.90, 0.98),
		HORIZONTAL_ALIGNMENT_LEFT, 2)
	reward.size = Vector2(330, 22)
	reward.z_index = 3

	var plan := QuestSystem.enemy_plan(q)
	var meta := UI.label(box, "%d 天　敌军 %d 人 · 阵型 %d" % [
		int(q.required_days), plan.units, plan.formation,
	], Vector2(686, 10), 330.0, 14, Color(0.86, 0.82, 0.93),
		HORIZONTAL_ALIGNMENT_LEFT, 2)
	meta.name = "EnemyPlan"
	meta.size = Vector2(280, 22)
	meta.z_index = 3

	var st_color := Color("#7FD3A0") if st == "available" else (
		COLOR_GOLD if st == "accepted" else COLOR_MUTED)
	var status := _state_zh(st) if block.is_empty() else "未解锁"
	if st == "accepted":
		var left := int(_state.active[qid].days_left)
		status = "可出战" if left == 0 else "剩 %d 天" % left
	var st_l := UI.label(box, status, Vector2(974, 10), 74.0, 14,
		st_color if block.is_empty() else COLOR_MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	st_l.size = Vector2(74, 22)
	st_l.z_index = 3

	if st == "available":
		var b := UI.royal_button(box, "接受", Rect2(1044, 5, 118, 32), "primary", 14)
		b.name = "AcceptButton"
		b.disabled = not block.is_empty()
		if b.disabled:
			b.text = _blocked_text(q, block)
			b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(_on_accept.bind(qid))
	elif st == "accepted":
		if QuestSystem.is_due(_state, qid):
			# 到期：进入真实战斗，胜负由战斗决定（结果经 GameState 回写存档）
			var b3 := UI.royal_button(box, "出战", Rect2(1044, 5, 118, 32), "primary", 13)
			b3.name = "BattleButton"
			b3.pressed.connect(_on_battle.bind(qid))
		else:
			var b2 := UI.royal_button(box, "全队推进 1 天", Rect2(1044, 5, 118, 32), "royal", 13)
			b2.pressed.connect(_on_advance.bind(qid))
	return panel


func _show_detail(title: String, description: String) -> void:
	var frame := UI.dialog(self, title, Rect2(282, 154, 716, 412))
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(28, 82)
	scroll.size = Vector2(660, 234)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(scroll)
	var body := UI.label(scroll, description, Vector2.ZERO, 630, 19, UI.TEXT)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_constant_override("line_spacing", 6)
	var close := UI.royal_button(frame, "关闭", Rect2(264, 344, 188, 44), "royal", 17)
	close.pressed.connect((frame.get_parent() as UI.Overlay).close)
	close.grab_focus()


func _state_zh(st: String) -> String:
	match st:
		"available":
			return "可接受"
		"accepted":
			return "进行中"
		"completed":
			return "已完成"
		_:
			return st


func _on_accept(qid: String) -> void:
	_effects = DayLoopSystem.facility_effects(SaveSystem.data)
	var r := QuestSystem.accept_quest(_state, qid, _data, int(SaveSystem.data.get("day", 1)), _effects)
	if not bool(r["ok"]):
		_status.text = "无法接受：" + _blocked_text(QuestSystem.get_quest(_data, qid), r.reason)
		return
	_state = r["state"]
	_save()
	_refresh()
	_status.text = "已接受委托，%d 天后可出战。" % int(r["days"])


func _on_advance(qid: String) -> void:
	# 统一日循环入口：日历 +1 天，进行中任务的 RequiredDays 由 DayLoopSystem 递减并写回存档。
	# 到期后不再直接 resolve（A1）：行内按钮变「出战」，胜负由真实战斗决定。
	_save()
	var day := DayLoopSystem.advance(1, {"save": SaveSystem.data})
	if not bool(day.get("ok", false)):
		_status.text = "推进失败：" + String(day.get("reason", ""))
		return
	_state = _load_state()
	_save()
	_refresh()
	if QuestSystem.is_due(_state, qid):
		_status.text = "委托已到期，点击「出战」争取奖励。"
	else:
		_status.text = "全队已推进 1 天，距离出战还有 %d 天。" % int(_state.active[qid].days_left)


## 进入真实战斗（A1）：敌方编成取自 quests.json 的 enemy_units/enemy_formation，
## 战斗结束由 GameState.apply_battle_result 回调 QuestSystem.resolve_quest 并写存档。
func _on_battle(qid: String) -> void:
	if not QuestSystem.is_due(_state, qid) or QuestSystem.get_quest(_data, qid).is_empty():
		_status.text = "请先接受委托，等准备完成再出战。"
		return
	_save()
	var ctx := GameState.build_battle_context("quest", {"qid": qid, "return_scene": "res://scenes/quest.tscn"})
	if (ctx.get("enemies", []) as Array).is_empty():
		_status.text = "无法进入战斗：敌方编成缺失（%s）" % qid
		return
	GameState.goto_battle_with(ctx)


func _quick_resolve(won: bool) -> void:
	for qid: String in _state.active:
		if not QuestSystem.is_due(_state, qid):
			continue
		GameState.battle_context = GameState.build_battle_context("quest", {"qid": qid})
		var result := GameState.apply_battle_result(won)
		GameState.last_battle_result = {}
		_state = _load_state()
		_refresh()
		_status.text = result.note
		return
	_status.text = "调试结算：没有到期的进行中任务"


func _show_fatal(msg: String) -> void:
	var l := Label.new()
	l.text = msg
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color("#FF8080"))
	add_child(l)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameState.goto_hub()
	elif UI.debug_enabled() and event is InputEventKey and event.pressed and not event.echo:
		# 调试快捷：F1 快速胜利 / F2 快速失败（不走战斗场景）
		if event.keycode == KEY_F1:
			_quick_resolve(true)
		elif event.keycode == KEY_F2:
			_quick_resolve(false)
