extends Control
## 职业进阶（Class Advance）—— 按 Ruffle 实拍重做的独立界面，两套原版机制同屏：
##   1) 5 职业页签 + 3×5 节点网格（每列一个技能等级：上行 A / 中行代价 / 下行 B）
##   2) 右栏整条进阶链（骑士→圣堂武士→圣骑士→十字军→英雄→冠军 +「(付费)」）
##
## 实拍依据（tmp/shots/orig/ingame_class_advance.png，颜色/结构逐块取样）：
##   标题条 #8869AD + 右上紫色 X · 页签选中 #FFC300 / 未选 #785F99（白色职业剪影 + 中文名）
##   网格橙色外框 #FF9900、内底 #232323、卡片深灰 #3A3A3A · 右栏面板 #523B6F
##
## 数据：data/classadv.json（47 节点权威链 + 规则 + display_chain 实拍链 + 图集 rect）、
##       data/tiers.json（5 线 × 5 级 A/B 中文标题/描述与价格 10/20/40/80/100）
## 存档：SaveSystem.data.player_unit（与训练场同一个单位）、SaveSystem.data["classadv"]（技能进度）
## 调试键：F1 水晶 +100 · F2 金币 +1000（仅演示场景）

const ClassAdvSystem := preload("res://scripts/systems/classadv_system.gd")
const Party := preload("res://scripts/systems/party_system.gd")
const Picker := preload("res://scripts/ui/party_picker.gd")
const Skills := preload("res://scripts/systems/skill_effects.gd")
const Facilities := preload("res://scripts/systems/upgrade_facility_system.gd")
const Recruitment := preload("res://scripts/systems/recruitment_system.gd")
const ClassDBSystem := preload("res://scripts/systems/classdb_system.gd")
const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")

const ACH_PATH := "res://data/achievements.json"
## APK 图集名（ui_sprites.json 的键）：27 职业剪影 / 11 属性图标 / 顶栏资源图标都在这里
const ICON_ATLAS := "GenericWindowAtlas"
const CRYSTAL_SPRITE := "lobby_top_bar_resources_kurestal"
const GOLD_SPRITE := "lobby_top_bar_resources_gold"

# ── 布局（实拍 700×480 → 1280×720 按块比例放大；数值见 docs/classadv-ui.md）──
const WIN := Rect2(40.0, 28.0, 1200.0, 664.0)
const TITLE_H := 44.0
const LEFT_X := 52.0
const LEFT_W := 768.0
const TAB_Y := 84.0
const TAB_H := 84.0
const GRID_Y := 168.0
const GRID_H := 460.0
const FRAME := 8.0
const CHAIN_RECT := Rect2(848.0, 84.0, 380.0, 544.0)
const BOTTOM_Y := 640.0

## 实拍页签顺序：骑士 / 勇士 / 魔法师 / 弓箭手 / 盗贼（与数据 lines 顺序不同，UI 用实拍顺序）
const TAB_ORDER := ["knight", "warrior", "magician", "archer", "thief"]
const CATEGORY_LINE := {0: "knight", 1: "archer", 2: "thief", 3: "warrior", 4: "magician"}
var _member := ""
var _effects: Dictionary = {}

# ── 实拍取样色 ────────────────────────────────────────────────
const C_WIN := Color("#1E1E1E")
const C_TITLE := Color("#8869AD")
const C_TITLE_DARK := Color("#4A3663")
const C_TAB_IDLE := Color("#785F99")
const C_TAB_ON := Color("#FFC300")
const C_FRAME := Color("#FF9900")
const C_GRID := Color("#232323")
const C_CARD := Color("#3A3A3A")
const C_CARD_HI := Color("#575757")
const C_COST_ON := Color("#5B3F7A")
const C_COST_LOCK := Color("#2C2C2C")
const C_CHAIN := Color("#523B6F")

## 卡片/链行文字色
const C_DIM := Color(0.62, 0.58, 0.70, 0.85)

var _unit: Dictionary = {}
var _demo_unit := false
## DLC-1 §5.7 生效视图：非空时右栏追加「专属觉醒」行，进阶走 50/80 圣晶 + 觉醒礼赠
var _dlc: Dictionary = {}
var _line := "knight"
var _progress: Array = []
var _selected_node := "knight"
var _labels: Dictionary = {}
var _tab_buttons: Dictionary = {}
var _grid_root: Control
var _chain_root: Control
var _adv_targets: Array = []
# 网格几何（_update_metrics 计算，见下方注释）
var _inner := Rect2()
var _col_w := 0.0
var _card_w := 0.0
var _card_h := 164.0
var _cost_h := 100.0
var _row_a := 0.0
var _row_cost := 0.0
var _row_b := 0.0


func _ready() -> void:
	if SaveSystem.data.is_empty():
		SaveSystem.load_game()
	_dlc = _dlc_overlay()
	_load_state()
	_build_background()
	_build_window()
	_build_tabs()
	_build_grid()
	_build_chain()
	_build_bottom()
	_refresh()
	_set_status("技能对同系全员生效。右侧进阶需要 %d 级和水晶。" % ClassAdvSystem.level_requirement())
	if not _effects.unlock_class_upgrades:
		_set_status("战斗设施升至 2 级可购买职业技能，4 级解锁最终进阶。")
	# 已满级的职业线补发成就事件（幂等：已解锁的会被 on_event 跳过）
	_fire_achievements()
	if _demo_unit:
		_set_status("当前仅预览职业。请先到训练场培养一名队员。")
	else:
		UI.guide(self, "advancement", "选择技能与职业", "同一级技能只能选择一个分支，购买后不能更改。右侧职业链会显示进阶条件。", Rect2(62, 184, 144, 150))


# ────────────────────────────── 状态 ──────────────────────────────

## DLC-1 生效视图（ContentDB.get_dlc()；关闭时为 {}）
func _dlc_overlay() -> Dictionary:
	var cdb := get_node_or_null("/root/ContentDB")
	if cdb == null or not cdb.has_method("get_dlc"):
		return {}
	var d = cdb.get_dlc()
	return d if d is Dictionary else {}


func _load_state() -> void:
	_member = Party.selected(SaveSystem.data)
	_effects = Facilities.effects(Facilities.state_from_save(SaveSystem.data), Facilities.load_data())
	var saved = Party.members(SaveSystem.data).get(_member, {})
	if saved is Dictionary and not saved.is_empty():
		_unit = (saved as Dictionary).duplicate(true)
	else:
		# 演示占位：存档里还没有单位时给一个 Knight Lv5（界面上会明确标注「演示占位」）
		_unit = {"unit_id": "knight", "tier": 1, "level": 5, "xp": 0, "days_trained": 0}
		_demo_unit = true
	var lines = SaveSystem.data.get("classadv", {})
	var uid := String(_unit.get("unit_id", "knight"))
	_line = _member_line()
	_progress = ClassAdvSystem.new_line_progress()
	if lines is Dictionary:
		_progress = ClassAdvSystem.parse_line_progress(
			ClassAdvSystem.line_progress_string((lines as Dictionary).get(_line,
				ClassAdvSystem.new_line_progress())))
	_selected_node = uid


func _save_state() -> void:
	if _demo_unit:
		return
	var lines: Dictionary = SaveSystem.data.get("classadv", {})
	if not (lines is Dictionary):
		lines = {}
	(lines as Dictionary)[_line] = _progress
	(lines as Dictionary)["_line_save"] = ClassAdvSystem.line_save_dict(lines)
	SaveSystem.data["classadv"] = lines
	Party.store(SaveSystem.data, _member, _unit)
	SaveSystem.save_game()


func _kurestal() -> int:
	return int(SaveSystem.data.get("kurestal", 0))


func _gold() -> int:
	return int(SaveSystem.data.get("gold", 0))


# ────────────────────────────── 背景 / 窗口 ──────────────────────────────

func _build_background() -> void:
	var base := ColorRect.new()
	base.color = UI.INK
	base.set_anchors_preset(Control.PRESET_FULL_RECT)
	base.z_index = -40
	add_child(base)
	UI.scene_bg(self, "king_chamber", {"tint": Color(0.60, 0.55, 0.74), "z": -30})
	UI.dim(self, 0.58, -22)
	UI.stage_lighting(self)


## 原版弹窗外框：深色窗体 + 浅紫标题条（右端紫色 X）
func _build_window() -> void:
	var body := ColorRect.new()
	body.name = "WindowBody"
	body.color = Color(C_WIN.r, C_WIN.g, C_WIN.b, 0.97)
	body.position = WIN.position
	body.size = WIN.size
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(body)
	var edge := ColorRect.new()
	edge.color = Color(0.09, 0.09, 0.10, 0.95)
	edge.position = WIN.position
	edge.size = Vector2(WIN.size.x, 3)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(edge)
	var bar := ColorRect.new()
	bar.name = "TitleBar"
	bar.color = C_TITLE
	bar.position = WIN.position
	bar.size = Vector2(WIN.size.x, TITLE_H)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar)
	var bar_top := ColorRect.new()
	bar_top.color = Color(0.28, 0.20, 0.40, 0.9)
	bar_top.position = WIN.position
	bar_top.size = Vector2(WIN.size.x, 4)
	bar_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_top)
	var title := UI.label(self, "职业进阶", Vector2(WIN.position.x + 22, WIN.position.y + 6),
		320.0, 24, Color("#F4F0FA"), HORIZONTAL_ALIGNMENT_LEFT, 3)
	title.name = "Title"
	title.size = Vector2(320, 34)
	var picker := UI.royal_button(self, "切换队员", Rect2(226, 34, 144, 32), "royal", 16)
	picker.name = "ChangeMember"
	picker.pressed.connect(Picker.show_members.bind(self))
	# 资源条（原版顶栏：Kurestal 水晶 + 金币两个图标，sprite 来自 GenericWindowAtlas）
	var res_y := WIN.position.y + 9.0
	_make_res_icon(Vector2(WIN.position.x + 758.0, res_y + 3.0), CRYSTAL_SPRITE)
	_labels["res_kur"] = UI.label(self, "", Vector2(WIN.position.x + 786.0, res_y),
		150.0, 16, Color("#F4F0FA"), HORIZONTAL_ALIGNMENT_LEFT, 3)
	_labels["res_kur"].size = Vector2(150, 24)
	_make_res_icon(Vector2(WIN.position.x + 940.0, res_y + 3.0), GOLD_SPRITE)
	_labels["res_gold"] = UI.label(self, "", Vector2(WIN.position.x + 968.0, res_y),
		168.0, 16, Color("#F4F0FA"), HORIZONTAL_ALIGNMENT_LEFT, 3)
	_labels["res_gold"].size = Vector2(168, 24)
	# 右上关闭 X（实拍：深紫方块 + 亮紫 X）
	var close_rect := Rect2(WIN.position.x + WIN.size.x - TITLE_H - 6, WIN.position.y + 6, TITLE_H - 6, TITLE_H - 12)
	var close_bg := ColorRect.new()
	close_bg.color = C_TITLE_DARK
	close_bg.position = close_rect.position
	close_bg.size = close_rect.size
	close_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(close_bg)
	var close := Button.new()
	close.name = "Close"
	close.text = "✕"
	close.position = close_rect.position
	close.size = close_rect.size
	close.custom_minimum_size = close_rect.size
	close.focus_mode = Control.FOCUS_ALL
	close.add_theme_font_size_override("font_size", 22)
	close.add_theme_color_override("font_color", Color("#B49BD6"))
	close.add_theme_color_override("font_hover_color", Color("#FFFFFF"))
	close.add_theme_color_override("font_pressed_color", UI.GOLD_HI)
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		close.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	close.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close.pressed.connect(_on_back)
	add_child(close)


# ────────────────────────────── 左：5 职业页签 ──────────────────────────────

func _build_tabs() -> void:
	var tab_w := LEFT_W / float(TAB_ORDER.size())
	for i in TAB_ORDER.size():
		var key := String(TAB_ORDER[i])
		var rect := Rect2(LEFT_X + i * tab_w, TAB_Y, tab_w, TAB_H)
		var bg := ColorRect.new()
		bg.name = "TabBg_%s" % key
		bg.color = C_TAB_IDLE
		bg.position = rect.position
		bg.size = rect.size
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)
		var b := Button.new()
		b.name = "Tab_%s" % key
		b.position = rect.position
		b.size = rect.size
		b.custom_minimum_size = rect.size
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
			b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		b.pressed.connect(func() -> void: _on_tab(key))
		add_child(b)
		# 白色职业剪影（GenericWindowAtlas 的 27 个 uui_classicons_small_*）
		var icon := TextureRect.new()
		icon.name = "TabIcon_%s" % key
		icon.texture = UI.class_icon_tex(ClassAdvSystem.line_root(key))
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.position = Vector2(rect.position.x + tab_w * 0.5 - 24, rect.position.y + 8)
		icon.size = Vector2(48, 46)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(icon)
		var nm := UI.label(self, ClassAdvSystem.line_name(key),
			Vector2(rect.position.x + 4, rect.position.y + 56), tab_w - 8, 15,
			Color("#FFFFFF"), HORIZONTAL_ALIGNMENT_CENTER, 3)
		nm.name = "TabLabel_%s" % key
		nm.size = Vector2(tab_w - 8, 22)
		_tab_buttons[key] = {"bg": bg, "btn": b, "icon": icon, "label": nm}


func _on_tab(line_key: String) -> void:
	if line_key == _line:
		return
	# 切页签前先把当前线的内存进度写回，避免未保存的选择丢失
	var lines: Dictionary = SaveSystem.data.get("classadv", {})
	if lines is Dictionary:
		(lines as Dictionary)[_line] = _progress
	_line = line_key
	var store: Dictionary = SaveSystem.data.get("classadv", {})
	_progress = ClassAdvSystem.new_line_progress()
	if store is Dictionary:
		_progress = ClassAdvSystem.parse_line_progress(
			ClassAdvSystem.line_progress_string((store as Dictionary).get(line_key,
				ClassAdvSystem.new_line_progress())))
	AudioBus.play_sfx(load("res://assets/audio/Clicked.wav"))
	_set_status("已选择%s技能。每级只能选择一个分支。" % ClassAdvSystem.line_name(_line))
	_refresh()


# ────────────────────────────── 中：3×5 节点网格 ──────────────────────────────

## 网格几何：外框 8px 橙边 + 内底；5 列 = 5 个技能等级，3 行 = A / 代价 / B
func _update_metrics() -> void:
	_inner = Rect2(LEFT_X + FRAME, GRID_Y + FRAME, LEFT_W - FRAME * 2, GRID_H - FRAME * 2)
	_col_w = _inner.size.x / float(ClassAdvSystem.max_skill_level())
	_card_w = _col_w - 10.0
	_row_a = _inner.position.y
	_row_cost = _inner.position.y + _card_h + 4.0
	_row_b = _inner.position.y + _card_h + _cost_h + 8.0


func _build_grid() -> void:
	var frame := ColorRect.new()
	frame.name = "GridFrame"
	frame.color = C_FRAME
	frame.position = Vector2(LEFT_X, GRID_Y)
	frame.size = Vector2(LEFT_W, GRID_H)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame)
	var bg := ColorRect.new()
	bg.name = "GridBg"
	bg.color = C_GRID
	bg.position = Vector2(LEFT_X + FRAME, GRID_Y + FRAME)
	bg.size = Vector2(LEFT_W - FRAME * 2, GRID_H - FRAME * 2)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	_grid_root = Control.new()
	_grid_root.name = "GridCells"
	_grid_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_grid_root)


## 一列 = 一个技能等级：上 A / 中代价 / 下 B（实拍列内结构）。
## 卡片图标位原版是 SWF 矢量技能剪影（未导出）→ 这里用「标题首字 + A/B + 等级」徽记，
## 语义与数据一致、不假装还原矢量图（见 docs/classadv-ui.md §差异）。
func _refresh_grid() -> void:
	if _grid_root == null:
		return
	for ch in _grid_root.get_children():
		ch.queue_free()
	_update_metrics()
	var levels := ClassAdvSystem.skill_levels(_line)
	for lv in int(ClassAdvSystem.max_skill_level()):
		var x: float = _inner.position.x + lv * _col_w
		var row: Dictionary = levels[lv] if lv < levels.size() else {}
		var cost := int(row.get("cost", ClassAdvSystem.skill_cost(lv)))
		var pick := int(_progress[lv]) if lv < _progress.size() else ClassAdvSystem.PICK_NONE
		var open := ClassAdvSystem.can_choose(_progress, lv)
		_make_skill_card(lv, "A", row.get("ack", {}), x, _row_a, pick, open)
		_make_cost_badge(lv, x, _row_cost, pick, open, cost)
		_make_skill_card(lv, "B", row.get("b", {}), x, _row_b, pick, open)


func _make_skill_card(lv: int, branch: String, side: Dictionary, x: float, y: float,
		pick: int, open: bool) -> void:
	var rect := Rect2(x + (_col_w - _card_w) * 0.5, y, _card_w, _card_h)
	var picked := (branch == "A" and pick == ClassAdvSystem.PICK_A) \
		or (branch == "B" and pick == ClassAdvSystem.PICK_B)
	var title := String(side.get("title", "—"))
	var b := Button.new()
	b.name = "Node_%d_%s" % [lv, branch]
	b.position = rect.position
	b.size = rect.size
	b.custom_minimum_size = rect.size
	b.text = ""
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var accent := C_CARD
	if picked:
		accent = Color("#6B4A9E")
	elif open:
		accent = C_CARD_HI
	var cost := ClassAdvSystem.skill_cost(lv)
	b.disabled = _demo_unit or not _effects.unlock_class_upgrades or not open or cost > _gold()
	var effect := Skills.description(_line, lv, branch)
	b.tooltip_text = title + " · " + effect
	if _demo_unit:
		b.tooltip_text += " · 请先到训练场安排训练"
	elif not _effects.unlock_class_upgrades:
		b.tooltip_text += " · 需要战斗设施 2 级"
	elif not open:
		b.tooltip_text += " · 已选择" if picked else " · 需按顺序选择，每级限一个分支"
	elif b.disabled:
		b.tooltip_text += " · " + UI.insufficient(cost, _gold())
	b.pressed.connect(func() -> void: _on_skill(lv, branch))
	UI.style_button(b, "plain", 12, accent)
	if not open and not picked:
		b.modulate = Color(0.72, 0.70, 0.78, 0.9)
	_grid_root.add_child(b)
	# 左上角：Lv + 分支
	var tag := UI.label(b, "%d 级 · %s" % [lv + 1, branch], Vector2(9, 6), _card_w - 18, 12,
		UI.GOLD_HI if picked else C_DIM, HORIZONTAL_ALIGNMENT_LEFT, 2)
	tag.size = Vector2(_card_w - 16, 16)
	# 中央徽记：标题首字（原版技能矢量图未导出，用首字代表该技能位）
	var glyph := UI.label(b, title.substr(0, 1) if title != "" else "?", Vector2(0, _card_h * 0.5 - 38),
		_card_w, 44, Color("#F2ECFA") if open or picked else Color(0.62, 0.60, 0.68),
		HORIZONTAL_ALIGNMENT_CENTER, 4)
	glyph.size = Vector2(_card_w, 56)
	# 底部：技能标题（原版是图标 + 悬浮提示，这里常显便于核对数据）
	var nm := UI.label(b, title, Vector2(4, _card_h - 56), _card_w - 8, 15,
		Color("#EDE7F6") if open or picked else C_DIM, HORIZONTAL_ALIGNMENT_CENTER, 2)
	nm.size = Vector2(_card_w - 8, 24)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nm.max_lines_visible = 2
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UI.label(b, effect, Vector2(3, _card_h - 26), _card_w - 6, 12, UI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER, 2)
	# 已选角标
	if picked:
		var ok := UI.label(b, "已选", Vector2(0, 6), _card_w - 9, 12,
			UI.GOLD_HI, HORIZONTAL_ALIGNMENT_RIGHT, 2)
		ok.size = Vector2(_card_w - 9, 16)


## 中行代价徽章：实拍第 1 列是紫色圆角 + 水晶图标 +「-10」，其余列锁着只显示暗色六边形位。
func _make_cost_badge(lv: int, x: float, y: float, pick: int, open: bool, cost: int) -> void:
	var size := Vector2(96.0, _cost_h - 8.0)
	var rect := Rect2(x + (_col_w - size.x) * 0.5, y, size.x, size.y)
	var bought := pick != ClassAdvSystem.PICK_NONE
	var accent := C_COST_LOCK
	if bought:
		accent = Color("#7A5A22")
	elif open:
		accent = C_COST_ON
	var b := Button.new()
	b.name = "Cost_%d" % lv
	b.position = rect.position
	b.size = rect.size
	b.custom_minimum_size = rect.size
	b.text = ""
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(func() -> void: _on_cost_hint(lv))
	UI.style_button(b, "plain", 12, accent)
	if not open and not bought:
		b.modulate = Color(0.75, 0.73, 0.80, 0.85)
	_grid_root.add_child(b)
	if open or bought:
		var crystal := TextureRect.new()
		crystal.texture = UI.sprite_from(ICON_ATLAS, GOLD_SPRITE)
		crystal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		crystal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		crystal.position = Vector2(16, size.y * 0.5 - 24)
		crystal.size = Vector2(20, 18)
		crystal.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(crystal)
		var txt := UI.label(b, "-%d" % cost, Vector2(40, size.y * 0.5 - 22), size.x - 46, 20,
			Color("#FFFFFF") if open else UI.GOLD_HI, HORIZONTAL_ALIGNMENT_LEFT, 3)
		txt.size = Vector2(size.x - 46, 26)
		if bought:
			var mark := UI.label(b, "已购", Vector2(0, size.y - 26), size.x, 12,
				UI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER, 2)
			mark.size = Vector2(size.x, 16)
	else:
		var lock := UI.label(b, "◆", Vector2(0, 0), size.x, 20,
			Color(0.55, 0.53, 0.62), HORIZONTAL_ALIGNMENT_CENTER, 2)
		lock.size = Vector2(size.x, size.y)
		lock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


func _on_cost_hint(lv: int) -> void:
	var cost := ClassAdvSystem.skill_cost(lv)
	var pick := int(_progress[lv]) if lv < _progress.size() else ClassAdvSystem.PICK_NONE
	if pick != ClassAdvSystem.PICK_NONE:
		_set_status("第 %d 级已选 %s 分支，花费 %d 金币，无法改选。" % [
			lv + 1, "A" if pick == ClassAdvSystem.PICK_A else "B", cost])
	elif not ClassAdvSystem.can_choose(_progress, lv):
		_set_status("第 %d 级尚未解锁，请先选择第 %d 级的技能。" % [lv + 1, lv])
	else:
		_set_status("第 %d 级需要 %d 金币。点击上方 A 或下方 B 购买，选定后无法更改。" % [lv + 1, cost])


# ────────────────────────────── 右：整条进阶链 ──────────────────────────────

func _build_chain() -> void:
	var panel := ColorRect.new()
	panel.name = "ChainPanel"
	panel.color = C_CHAIN
	panel.position = CHAIN_RECT.position
	panel.size = CHAIN_RECT.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	var head := UI.label(self, "进阶链", Vector2(CHAIN_RECT.position.x + 16, CHAIN_RECT.position.y + 12),
		CHAIN_RECT.size.x - 32, 15, Color(0.86, 0.80, 0.96, 0.85), HORIZONTAL_ALIGNMENT_CENTER, 2)
	head.size = Vector2(CHAIN_RECT.size.x - 32, 20)
	UI.divider(self, Vector2(CHAIN_RECT.position.x + 24, CHAIN_RECT.position.y + 38),
		CHAIN_RECT.size.x - 48, Color(1, 1, 1), 0.22)
	_chain_root = Control.new()
	_chain_root.name = "ChainRows"
	_chain_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_chain_root)


func _refresh_chain() -> void:
	if _chain_root == null:
		return
	for ch in _chain_root.get_children():
		ch.queue_free()
	# 链尾两行是每次刷新重建的，先释放上一次的（否则反复点卡片会累积空 Label）
	for key: String in ["chain_paid", "chain_src"]:
		if _labels.has(key) and is_instance_valid(_labels[key]):
			(_labels[key] as Node).queue_free()
			_labels.erase(key)
	var chain := ClassAdvSystem.display_chain(_line)
	var opts := _options()
	for option in opts:
		if option.get("signature", false):
			continue
		if not chain.any(func(stage): return stage.node == option.id):
			chain.append({"node": option.id, "name_zh": option.name_zh, "live": true})
	_adv_targets = opts
	var row_h := 34.0
	var y0 := CHAIN_RECT.position.y + 56.0
	var w := CHAIN_RECT.size.x - 72.0
	for i in chain.size():
		var stage: Dictionary = chain[i]
		var nid := String(stage["node"])
		var y := y0 + i * row_h
		var is_cur := nid == String(_unit.get("unit_id", ""))
		var target_index := -1
		for k in opts.size():
			if String((opts[k] as Dictionary)["id"]) == nid:
				target_index = k
		# 行底：当前级浅色、可进阶目标加亮
		if is_cur or target_index >= 0:
			var tint := ColorRect.new()
			tint.color = Color(1, 1, 1, 0.10 if is_cur else 0.06)
			tint.position = Vector2(CHAIN_RECT.position.x + 30, y - 2)
			tint.size = Vector2(w + 12, row_h - 4)
			tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_chain_root.add_child(tint)
		var b := Button.new()
		b.name = "ChainRow_%d" % i
		b.position = Vector2(CHAIN_RECT.position.x + 36, y)
		b.size = Vector2(w, row_h - 4)
		b.custom_minimum_size = b.size
		b.text = ""
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
			b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		b.add_theme_stylebox_override("focus", UI.focus_box())
		if target_index >= 0:
			b.disabled = _demo_unit or not opts[target_index].ok
			if b.disabled:
				b.tooltip_text = "需要达到 %d 级并拥有 %d 水晶" % [ClassAdvSystem.level_requirement(), opts[target_index].cost]
				if opts[target_index].reason == "facility":
					b.tooltip_text = "最终进阶需要战斗设施 4 级"
				b.modulate = Color(0.72, 0.68, 0.79)
		var nid_c := nid
		b.pressed.connect(func() -> void: _on_chain_row(nid_c))
		_chain_root.add_child(b)
		# 名字（实拍：竖排居中一行一名）
		var col := Color(0.96, 0.94, 1.0, 0.92)
		if is_cur:
			col = UI.GOLD_HI
		elif target_index >= 0:
			col = Color(1.0, 0.90, 0.66)
		elif not bool(stage.get("live", true)):
			col = Color(0.74, 0.68, 0.84, 0.55)
		var nm := UI.label(b, String(stage["name_zh"]), Vector2(0, 0), w, 17, col,
			HORIZONTAL_ALIGNMENT_CENTER, 3)
		nm.size = Vector2(w, row_h - 4)
		nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		# 右侧注记：当前 / 进阶代价 / 展示节点
		var note := ""
		if is_cur:
			note = "当前"
		elif target_index >= 0:
			var o: Dictionary = opts[target_index]
			note = "%d 水晶" % int(o["cost"]) if bool(o["ok"]) else (
				"需 %d 级" % ClassAdvSystem.level_requirement()
				if String(o["reason"]) == "level" else "水晶不足")
			if o.reason == "facility":
				note = "需战斗设施 4 级"
		elif not bool(stage.get("live", true)):
			note = "未开放"
		if note != "":
			var tag := UI.label(b, note, Vector2(w - 108, 0), 104, 12,
				Color(1, 0.92, 0.70, 0.85) if target_index >= 0 else C_DIM,
				HORIZONTAL_ALIGNMENT_RIGHT, 2)
			tag.size = Vector2(104, row_h - 4)
			tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# DLC 十杰：链尾「专属觉醒」行（金色；点它 = 走 A/B 轨，50/80 圣晶 + 觉醒礼赠）
	var sig_index := -1
	for k in opts.size():
		if bool((opts[k] as Dictionary).get("signature", false)):
			sig_index = k
			break
	var extra := 0
	if sig_index >= 0:
		extra = 1
		_paint_sig_row(opts[sig_index], sig_index, y0 + chain.size() * row_h, row_h, w)
	# 链尾「(付费)」（实拍：链下方单独一行）
	var paid := "金色标记为可进阶职业" if _member_line() == _line else "请切换到当前队员的职业系查看进阶"
	_labels["chain_paid"] = UI.label(self, paid,
		Vector2(CHAIN_RECT.position.x + 16, y0 + (chain.size() + extra) * row_h + 16),
		CHAIN_RECT.size.x - 32, 13, Color(0.82, 0.78, 0.90, 0.55), HORIZONTAL_ALIGNMENT_CENTER, 2)
	_labels["chain_paid"].size = Vector2(CHAIN_RECT.size.x - 32, 18)


func _on_chain_row(node_id: String) -> void:
	for k in _adv_targets.size():
		if String((_adv_targets[k] as Dictionary)["id"]) == node_id:
			_on_advance(k)
			return
	var stage_name := ClassAdvSystem.node_name(node_id)
	_selected_node = node_id
	_set_status("%s · %s（%s）" % [
		stage_name, ClassDBSystem.tier_label(ClassAdvSystem.tier_of(node_id)),
		ClassAdvSystem.line_name(_line)])


## DLC 十杰：链尾「专属觉醒」行（金色 tint + ★ 独有职业名 + 代价 / 缺口注记）
func _paint_sig_row(opt: Dictionary, index: int, y: float, row_h: float, w: float) -> void:
	var tint := ColorRect.new()
	tint.color = Color(1.0, 0.82, 0.30, 0.16)
	tint.position = Vector2(CHAIN_RECT.position.x + 30, y - 2)
	tint.size = Vector2(w + 12, row_h - 4)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chain_root.add_child(tint)
	var b := Button.new()
	b.name = "ChainSig"
	b.position = Vector2(CHAIN_RECT.position.x + 36, y)
	b.size = Vector2(w, row_h - 4)
	b.custom_minimum_size = b.size
	b.text = ""
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	var idx := index
	b.pressed.connect(func() -> void: _on_advance(idx))
	_chain_root.add_child(b)
	var ok := bool(opt.get("ok", false))
	b.disabled = _demo_unit or not ok
	b.add_theme_stylebox_override("focus", UI.focus_box())
	var col := UI.GOLD_HI if ok else Color(1.0, 0.86, 0.55, 0.72)
	var nm := UI.label(b, "★ " + String(opt.get("name_zh", "")), Vector2(0, 0), w, 17, col,
		HORIZONTAL_ALIGNMENT_CENTER, 3)
	nm.size = Vector2(w, row_h - 4)
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var note := ""
	if ok:
		note = "%d 圣晶" % int(opt.get("cost", 0))
	else:
		match String(opt.get("reason", "")):
			"level":
				note = "需 Lv.%d" % int(opt.get("required_level", 6))
			"kurestal":
				note = "圣晶不足"
			"skill":
				note = "技能需 ≥%d 级" % int(opt.get("required_skill_level", 3))
			"gate":
				note = "条件未达"
			_:
				note = "不可用"
	var tag := UI.label(b, note, Vector2(w - 128, 0), 124, 12,
		Color(1, 0.92, 0.70, 0.85) if ok else C_DIM, HORIZONTAL_ALIGNMENT_RIGHT, 2)
	tag.size = Vector2(124, row_h - 4)
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


# ────────────────────────────── 底栏 ──────────────────────────────

func _build_bottom() -> void:
	UI.divider(self, Vector2(LEFT_X, BOTTOM_Y - 6), WIN.size.x - 32, UI.GOLD, 0.22)
	_labels["status"] = UI.label(self, "", Vector2(LEFT_X, BOTTOM_Y), 690.0, 13,
		Color(1, 0.86, 0.55), HORIZONTAL_ALIGNMENT_LEFT, 3)
	_labels["status"].size = Vector2(690, 26)
	_labels["status"].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels["unit"] = UI.label(self, "", Vector2(752, BOTTOM_Y), 320.0, 13,
		UI.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 2)
	_labels["unit"].size = Vector2(320, 46)
	var btn_back := UI.button(self, "返回王座厅", Rect2(WIN.position.x + WIN.size.x - 152, BOTTOM_Y + 2, 132, 40),
		"plain", 15)
	btn_back.name = "BtnBack"
	btn_back.pressed.connect(_on_back)


# ────────────────────────────── 技能购买 ──────────────────────────────

func _on_skill(level_index: int, branch: String) -> void:
	if _demo_unit:
		return
	if not _effects.unlock_class_upgrades:
		_set_status("请先将战斗设施升至 2 级。")
		return
	var r := ClassAdvSystem.choose_skill(_progress, _line, level_index, branch, _gold())
	if not bool(r["ok"]):
		match String(r["reason"]):
			"locked":
				_set_status("请先选择第 %d 级的技能。" % level_index)
			"already_chosen":
				_set_status("第 %d 级已选定，无法改选。" % (level_index + 1))
			"no_gold":
				_set_status(UI.insufficient(int(r["cost"]), _gold()))
			_:
				_set_status("无法选择该技能")
		return
	_progress = r["progress"]
	SaveSystem.data["gold"] = _gold() - int(r["cost"])
	_save_state()
	AudioBus.play_sfx(load("res://assets/audio/Clicked.wav"))
	var unlocked := _fire_achievements()
	_set_status("已选 Lv.%d %s（- %d 金币）%s" % [level_index + 1, branch, int(r["cost"]),
		"" if unlocked.is_empty() else "　成就解锁：%s" % "、".join(unlocked)])
	_refresh()


# ────────────────────────────── 进阶 ──────────────────────────────

func _member_line() -> String:
	var id := String(_unit.get("base_class", _unit.unit_id))
	return String(CATEGORY_LINE.get(int(ClassAdvSystem.get_node(id, _dlc).get("category", 0)), "knight"))


func _options() -> Array:
	if _member_line() != _line:
		return []
	var options := ClassAdvSystem.advance_options(_advance_unit_dict(), _dlc)
	var signature := options.filter(func(option): return option.get("signature", false))
	if not signature.is_empty():
		return signature
	for option in options:
		if int(_unit.tier) >= 2 and not option.get("signature", false) and not _effects.unlock_final_class_advancements:
			option.ok = false
			option.reason = "facility"
	return options


func _advance_unit_dict() -> Dictionary:
	var unit := {
		"unit_id": String(_unit.get("unit_id", "")),
		"tier": int(_unit.get("tier", 1)),
		"level": int(_unit.get("level", 1)),
		"kurestal": _kurestal(),
		# DLC 十杰觉醒要「技能 ≥3 级」：当前线的已投等级就是进度（无数据时 -1 = 不阻塞）
		"skill_level": ClassAdvSystem.invested(_progress),
	}
	# 十杰实例标识（招募写入 / 上次觉醒记录）；三者任一能让 ClassAdvSystem 认出英雄
	if _unit.has("hero_id"):
		unit["hero_id"] = String(_unit["hero_id"])
	if _unit.has("unique"):
		unit["unique"] = _unit["unique"]
	if _unit.has("hero_id") or _unit.get("unique") is Dictionary:
		unit.ctx = Recruitment.requirements_from_save(SaveSystem.data, _dlc)
		var current := Party.normalized(_unit, ContentDB.get_unit(_unit.unit_id))
		for short_key in Party.ATTRIBUTES:
			unit[short_key] = int(current.stats[Party.ATTRIBUTES[short_key]])
	return unit


func _on_advance(index: int) -> void:
	if _demo_unit:
		return
	var opts := _options()
	if index < 0 or index >= opts.size():
		return
	if opts[index].get("reason", "") == "facility":
		_set_status("最终进阶需要战斗设施 4 级。")
		return
	var target := String((opts[index] as Dictionary)["id"])
	var current := _advance_unit_dict()
	var r := ClassAdvSystem.advance(current, target, _dlc, current.get("ctx", {}))
	if not bool(r["ok"]):
		match String(r["reason"]):
			"level":
				_set_status("需要等级 %d 才能进阶" % ClassAdvSystem.level_requirement())
			"kurestal":
				_set_status(UI.insufficient(int(r["cost"]), _kurestal(), "水晶"))
			"skill":
				_set_status("专属觉醒需要该线技能 ≥%d 级" % int((opts[index] as Dictionary).get("required_skill_level", 3)))
			"gate":
				_set_status("专属觉醒条件未达成：%s" % String((opts[index] as Dictionary).get("text_zh", "")))
			_:
				_set_status("无法进阶到该职业")
		return
	var u: Dictionary = r["unit"]
	var previous_id := String(_unit.unit_id)
	Party.promote(SaveSystem.data, _unit, String(u.unit_id), int(u.tier))
	SaveSystem.data["kurestal"] = int(u["kurestal"])
	var is_sig := bool(r.get("signature", false))
	if is_sig:
		# 十杰觉醒：记 hero_id / 四维礼赠 / 存档状态（图鉴十杰页读 dlc_heroes）
		_unit["hero_id"] = String(r.get("hero_id", ""))
		_unit["signature_class"] = String(u["unit_id"])
		_unit["awakened"] = true
		_unit.base_class = previous_id
		var stats: Dictionary = _unit.get("stats", {})
		for k: String in ["str", "agi", "int", "sta"]:
			if u.has(k):
				_unit[k] = int(u[k])
				stats[Party.ATTRIBUTES[k]] = int(u[k])
		_unit.stats = stats
		var hs = SaveSystem.data.get("dlc_heroes", {})
		var store := (hs as Dictionary).duplicate(true) if hs is Dictionary else {}
		SaveSystem.data["dlc_heroes"] = ClassAdvSystem.record_hero_state(store, String(r.get("hero_id", "")), {
			"recruited": true,
			"awakened": true,
			"track": String(r.get("track", "")),
			"level": int(_unit.get("level", 1)),
			"signature_class": String(u["unit_id"]),
		})
	_selected_node = String(u["unit_id"])
	_line = _member_line()
	_save_state()
	AudioBus.play_sfx(load("res://assets/audio/ClassAdvanced.wav"))
	var unlocked := _fire_achievements()
	if is_sig:
		var gift: Dictionary = r.get("gift", {})
		_set_status("★ 觉醒为%s（花费 %d 水晶，力量 +%d、敏捷 +%d、智力 +%d、体力 +%d）%s" % [
			ClassAdvSystem.node_name(String(u["unit_id"]), true, _dlc), int(r["cost"]),
			int(gift.get("str", 0)), int(gift.get("agi", 0)), int(gift.get("int", 0)),
			int(gift.get("sta", 0)),
			"" if unlocked.is_empty() else "　成就解锁：%s" % "、".join(unlocked)])
	else:
		_set_status("进阶成功：%s（- %d 水晶，等级保留）%s" % [
			ClassAdvSystem.node_name(String(u["unit_id"])), int(r["cost"]),
			"" if unlocked.is_empty() else "　成就解锁：%s" % "、".join(unlocked)])
	_refresh()


## 成就事件钩子（AddAchievementCount 语义）：某条职业线技能 5 级全选 → class_maxed{class}；
## 五条线全满 → class_maxed{class:"all"}（U11 Ready And Roll）。
## 依据：U6-U10 描述 "Fully upgrade your Knights/Warriors/…"，而 UpgradeXxx 存档键就是
## 「该线技能树进度」（classadv.json lines 的 5 条线 = 成就的 5 个 value），故满级 = 该线 5/5。
## 进阶（tier T1→T3）在 achievements.json 里没有独立事件，这里不额外发（不编造事件名）。
func _fire_achievements() -> Array:
	var ach_data := _load_json(ACH_PATH)
	if ach_data.is_empty():
		return []
	var maxed := _maxed_lines()
	var events: Array = []
	for key: String in maxed:
		events.append({"event": "class_maxed", "ctx": {"class": key}})
	if maxed.size() >= ClassAdvSystem.line_keys().size():
		events.append({"event": "class_maxed", "ctx": {"class": "all"}})
	if events.is_empty():
		return []
	var ast := AchievementSystem.load_state(ach_data, SaveSystem.data)
	var r := AchievementSystem.on_events(ast, ach_data, events)
	if not (r["advanced"] as Array).is_empty():
		AchievementSystem.save_state(r["state"], SaveSystem.data)
		SaveSystem.save_game()
	return AchievementSystem.display_names(ach_data, r.unlocked)


## 已满级（技能 5/5 全选）的职业线 key 列表。以存档为准（_save_state 先于本函数调用），
## 当前页签若存档里还落后于内存进度则用内存 _progress 兜底。
func _maxed_lines() -> Array:
	var max_level := ClassAdvSystem.max_skill_level()
	var prog_map: Dictionary = _saved_line_progress()
	var out: Array = []
	for key: String in ClassAdvSystem.line_keys():
		var prog = prog_map.get(key, [])
		if key == _line and ClassAdvSystem.invested(prog) < max_level:
			prog = _progress
		if ClassAdvSystem.invested(prog) >= max_level:
			out.append(key)
	return out


## 存档里的五条线进度：优先聚合键 _line_save，旧档退回各线 Array。
func _saved_line_progress() -> Dictionary:
	var lines = SaveSystem.data.get("classadv", {})
	if not (lines is Dictionary):
		return {}
	var raw = (lines as Dictionary).get("_line_save", {})
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		return ClassAdvSystem.progress_from_line_save_dict(raw)
	var out: Dictionary = {}
	for key: String in ClassAdvSystem.line_keys():
		var v = (lines as Dictionary).get(key, null)
		out[key] = ClassAdvSystem.parse_line_progress(
			ClassAdvSystem.line_progress_string(v if v is Array else ClassAdvSystem.new_line_progress()))
	return out


# ────────────────────────────── 刷新 ──────────────────────────────

func _refresh() -> void:
	if _labels.has("res_kur"):
		_labels["res_kur"].text = "%d 水晶" % _kurestal()
	if _labels.has("res_gold"):
		_labels["res_gold"].text = "%d 金币" % _gold()
	# 页签高亮（实拍：选中橙底 #FFC300）
	for key: String in _tab_buttons.keys():
		var t: Dictionary = _tab_buttons[key]
		var on := key == _line
		(t["bg"] as ColorRect).color = C_TAB_ON if on else C_TAB_IDLE
		(t["label"] as Label).add_theme_color_override("font_color",
			Color("#FFFFFF") if on else Color(0.90, 0.88, 0.96))
		(t["icon"] as TextureRect).modulate = Color(1, 1, 1, 1) if on else Color(0.90, 0.88, 0.95, 0.92)
	# 当前单位行
	if _labels.has("unit"):
		_labels["unit"].text = "当前队员　%s　%d 级%s" % [
			GameState.member_name(_unit),
			int(_unit.get("level", 1)), "　·　示例角色" if _demo_unit else ""]
	_refresh_grid()
	_refresh_chain()


func _set_status(text: String) -> void:
	if _labels.has("status"):
		_labels["status"].text = text


# ────────────────────────────── 退出 / 调试 ──────────────────────────────

## 顶栏资源图标（24×22，缺失时自动隐藏）
func _make_res_icon(pos: Vector2, sprite: String) -> void:
	var tr := TextureRect.new()
	tr.texture = UI.sprite_from(ICON_ATLAS, sprite)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.position = pos
	tr.size = Vector2(24, 22)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.visible = tr.texture != null
	add_child(tr)


func _on_back() -> void:
	_save_state()
	GameState.leave_advancement()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_back()
		return
	if not UI.debug_enabled():
		return
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	match k.keycode:
		KEY_F1:
			SaveSystem.data["kurestal"] = _kurestal() + 100
			SaveSystem.save_game()
			_refresh()
		KEY_F2:
			SaveSystem.data["gold"] = _gold() + 1000
			SaveSystem.save_game()
			_refresh()


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}
