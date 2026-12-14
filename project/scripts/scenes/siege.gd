extends Control
## 围城界面 —— 原版单领地弹窗形态（第三轮）。数据仍是资料，不改规则。
##
## 数据：res://data/siege.json（14 领地 + 费用公式）+ res://data/locations.json（yield 月产出）
##       + SaveSystem.data["siege_points"]（运行时状态）
## 规则：scripts/systems/siege_system.gd（纯逻辑，已单测）——门槛仍是「TklEvent=AVAILABLE
##       + gold ≥ siege_cost」两道；进入战斗仍走 GameState.build_battle_context("siege", …)。
##
## 形态（对照 tmp/shots/orig/ingame_siege.png）：
##   列表视图（14 张领地卡，2 列 × 7 行，状态色 + 城堡插图）→ 点击某领地 → 单领地弹窗：
##     · 左：领地缩略图（SiegeAtlas 按【类型 × 状态】三态插图 village/town/city/castle_{idle,av,us}
##           + 暗城墙底纹 + 右下城堡徽记）+ 守军情报
##     · 右：「!」→ 分隔线 → 难度★ / 角色 ATTACKER / 攻城开销 -cost / 需要时间 N DAYS
##           → 分隔线 → 领地大写名 → 月收益 +金/+晶/+训练点 / 每月
##     · 底：「后退」/「遭遇 -cost」（遭遇=开始围攻；围攻到期后同一按钮变为「出战」，进真实战斗）
##   弹窗从列表打开，关闭回列表；进入界面时若有可围城领地则自动弹出第一处（贴近原版从地图进入即为弹窗）。
##
## 未导出的数据不编造：月收益优先读 locations.json 的 yield；仍是 "TODO" 的领地按原版实拍
## HILLTOWN 行（+400 金 / +2 晶 / +1）回退，并在界面上以「推断」标注（SiegeSystem.monthly_yield）。
##
## DLC-1（§5.1 14 领地重塑）：DLC 开启时领地显示名走 ContentDB.get_locations_override() ——
## 列表卡片用 display_name_zh（全名），弹窗大标题用 name_en 大写（沿用原版「纯西文大写」形态）；
## 关闭时两者逐字回落原版（卡片「Hilltown 乡」/ 弹窗 HILLTOWN）。费用、难度、天数、敌军、
## 月收益一律不受影响（覆写段不含任何数值）。

const SiegeSystem := preload("res://scripts/systems/siege_system.gd")
const DayLoopSystem := preload("res://scripts/systems/day_loop_system.gd")
const EGS := preload("res://scripts/systems/end_game_system.gd")
const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")

const DATA_PATH := "res://data/siege.json"
const LOCATIONS_PATH := "res://data/locations.json"
const SAVE_KEY := "siege_points"

const COLOR_TEXT := Color("#F2EFF5")
const COLOR_MUTED := Color("#B3A9C6")
const COLOR_GOLD := Color("#FFD24A")
const COLOR_PURPLE := Color("#C39BE0")
const COLOR_CRYSTAL := Color("#6EC1E4")
const DLG_TITLE_TINT := Color("#8A6BAE")
const DLG_BG_TINT := Color(0.135, 0.125, 0.155, 1.0)

const ATLAS_SIEGE := "SiegeAtlas"
const ATLAS_GENERIC := "GenericWindowAtlas"

## 领地类型 → 中文标签 + 列表色条
const KIND_ZH := {"village": "乡镇", "town": "城镇", "city": "城市", "capital": "城堡"}
const KIND_TINT := {
	"village": Color(0.72, 0.62, 0.92),
	"town": Color(0.78, 0.66, 0.98),
	"city": Color(1, 0.72, 0.62),
	"capital": Color(1, 0.86, 0.50),
}
## 领地类型 → SiegeAtlas 城堡插图名（capital 用 castle）
const CITY_SPRITE_KIND := {"village": "village", "town": "town", "city": "city", "capital": "castle"}

## 卡片网格：2 列 × 7 行
const CARD_W := 594.0
const CARD_H := 62.0
const CARD_GAP := 6.0
const LIST_ORIGIN := Vector2(40, 146)

## 弹窗（原版比例：窗口 800×500，标题栏 40，底部按钮条 58）
const DLG_RECT := Rect2(240, 104, 800, 500)

var _data: Dictionary = {}
var _locations: Dictionary = {}
var _points: Dictionary = {}
var _cards: Dictionary = {}
var _chips: Dictionary = {}
var _status: Label
var _selected := ""

var _scrim: ColorRect
var _dialog: Panel
var _dlg_body: Control
var _dlg_action: Button
var _dlg_back: Button


func _ready() -> void:
	_data = _load_json(DATA_PATH)
	if _data.is_empty():
		_show_fatal("缺少 res://data/siege.json")
		return
	_locations = _load_json(LOCATIONS_PATH)
	_points = _load_points()
	_build_ui()
	_refresh()
	if not _open_new_month():
		_auto_open()
	if not _dialog_open():
		for pid in _points:
			if _points[pid].state == "AVAILABLE":
				UI.guide(self, "siege", "围城机会", "选择绿色标记的地点查看成本与守军。支付费用后还需等待数天才能出战。", get_node("Card_" + pid).get_global_rect())
				break


func _open_new_month() -> bool:
	var month := floori((_current_day() - 1) / 28.0)
	if int(SaveSystem.data.get("siege_event_month", -1)) == month:
		return false
	SaveSystem.data["siege_event_month"] = month
	for point in _points.values():
		if point.get("state") == "AVAILABLE" and month == 0:
			_save()
			return false
	_on_monthly_event()
	return true


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _load_points() -> Dictionary:
	var saved = SaveSystem.data.get(SAVE_KEY, null)
	var out := {}
	for pid: String in (_data["siege_points"] as Dictionary).keys():
		var st := SiegeSystem.new_point_state()
		if saved is Dictionary and saved.has(pid):
			var s: Dictionary = saved[pid]
			st["state"] = String(s.get("state", "UNAVAILABLE"))
			st["siege_started_day"] = int(s.get("siege_started_day", -1))
			st["siege_end_day"] = int(s.get("siege_end_day", -1))
			st["captured"] = bool(s.get("captured", false))
		out[pid] = st
	return out


func _save() -> void:
	SaveSystem.data[SAVE_KEY] = _points
	SaveSystem.save_game()


func _current_day() -> int:
	return int(SaveSystem.data.get("day", 1))


func _player_units() -> Array:
	# 存档单位（unit_id -> {tier, level}）；空存档时用当前训练单位占位（真实数据优先，不虚构等级）
	var out: Array = []
	var units = SaveSystem.data.get("units", {})
	if units is Dictionary:
		for uid: String in units.keys():
			var u: Dictionary = units[uid]
			out.append({"tier": int(u.get("tier", 1)), "level": int(u.get("level", 1))})
	if out.is_empty():
		var pu = SaveSystem.data.get("player_unit", {})
		if pu is Dictionary and not pu.is_empty():
			out.append({"tier": int(pu.get("tier", 1)), "level": int(pu.get("level", 1))})
	return out


func _player_stats() -> int:
	var total := 0
	for u: Dictionary in _player_units():
		total += int(u["tier"]) * 10 + int(u["level"]) * int(u["level"]) * 100
	return total


# ════════════════════════════════════════════════════════════════
# 页面：背景 / 标题 / 概览 / 领地卡片网格 / 状态条 / 底部操作
# ════════════════════════════════════════════════════════════════
func _build_ui() -> void:
	UI.scene_bg(self, "citysiege_city", {"tint": Color(0.50, 0.42, 0.62), "z": -22})
	UI.dim(self, 0.52, -20)
	UI.stage_lighting(self)

	var head := UI.header_bar(self, "围城 · SIEGE",
		"选择领地查看守军与收益。每月有新的围城机会。",
		Color("#8E3B2E"), 68.0)
	head.name = "Header"
	_chips["stats"] = UI.stat_chip(self, Rect2(40, 78, 380, 50),
		"我方战力  %d" % _player_stats(), Color("#FFD24A"), 17)
	_chips["day"] = UI.stat_chip(self, Rect2(434, 78, 380, 50),
		"第 %d 天" % _current_day(), Color("#6EC1E4"), 19)
	_chips["cap"] = UI.stat_chip(self, Rect2(828, 78, 412, 50),
		"领地 %d 处 · 已攻占 %d 处" % [_points.size(), _captured_count()],
		Color("#7FD3A0"), 17)

	_build_cards()
	_build_dialog()

	_status = UI.status_bar(self, "选择开放的领地，支付费用开始围攻。准备完毕后即可出战。",
		Rect2(40, 636, 1200, 40))
	_status.name = "Status"

	var btn_event := UI.royal_button(self, "刷新围城事件（演示 3 处）", Rect2(560, 678, 236, 36), "royal", 14)
	btn_event.name = "EventButton"
	btn_event.visible = UI.debug_enabled()
	btn_event.tooltip_text = "原版由 TklEventsManager 月度事件开放（开放数量/概率未导出）；本按钮演示开放 3 处"
	btn_event.pressed.connect(_on_monthly_event)
	# 推进一天：走统一日循环入口（日历 +1 天，围城 siege_end_day 按绝对天数判定就绪）
	var btn_day := UI.royal_button(self, "推进一天", Rect2(810, 678, 150, 36), "royal", 16)
	btn_day.name = "DayButton"
	btn_day.pressed.connect(_on_day)
	var back := UI.royal_button(self, "返回王座厅", Rect2(1030, 678, 210, 36), "ghost", 16)
	back.name = "Back"
	back.pressed.connect(GameState.goto_hub)


## 14 张领地卡：状态色条 + 城堡插图（类型×状态）+ 名称/类型 + 费用与状态；点击 → 弹窗。
func _build_cards() -> void:
	var n: int = (_data["siege_points"] as Dictionary).size()
	for i in n:
		var pid: String = (_data["siege_points"] as Dictionary).keys()[i]
		var col := i / 7
		var row := i % 7
		var pos: Vector2 = LIST_ORIGIN + Vector2(
			float(col) * (CARD_W + 12.0), float(row) * (CARD_H + CARD_GAP))

		var card := Button.new()
		card.name = "Card_%s" % pid
		card.position = pos
		card.size = Vector2(CARD_W, CARD_H)
		card.focus_mode = Control.FOCUS_ALL
		card.add_theme_stylebox_override("normal", UI.plate_box(Color(0.155, 0.10, 0.235, 0.94), 5, 8))
		card.add_theme_stylebox_override("hover", UI.plate_box(Color(0.245, 0.17, 0.355, 0.97), 5, 8))
		card.add_theme_stylebox_override("pressed", UI.plate_box(Color(0.30, 0.21, 0.44, 0.99), 5, 8))
		card.add_theme_stylebox_override("focus", UI.focus_box())
		card.pressed.connect(_open_dialog.bind(pid))
		add_child(card)

		var strip := ColorRect.new()
		strip.position = Vector2(0, 6)
		strip.size = Vector2(4, CARD_H - 12.0)
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		strip.z_index = 1
		card.add_child(strip)

		var pict := _icon(card, ATLAS_SIEGE, "ui_siege_cityicon_village_idle",
			Rect2(12, 8, 50, 46), Color.WHITE, 2)

		var name_l := UI.label(card, _loc_title(pid),
			Vector2(70, 6), 300.0, 17, Color(1, 0.98, 0.93), HORIZONTAL_ALIGNMENT_LEFT, 2)
		name_l.name = "NameLabel"
		name_l.size = Vector2(300, 24)
		name_l.z_index = 2

		var sub := UI.label(card, "", Vector2(70, 32), 320.0, 13, Color(0.82, 0.78, 0.9),
			HORIZONTAL_ALIGNMENT_LEFT, 2)
		sub.size = Vector2(320, 20)
		sub.z_index = 2

		var cost_l := UI.label(card, "", Vector2(376, 6), 122.0, 16, COLOR_GOLD,
			HORIZONTAL_ALIGNMENT_RIGHT, 2)
		cost_l.size = Vector2(122, 24)
		cost_l.z_index = 2

		var state_l := UI.label(card, "", Vector2(376, 32), 122.0, 13, COLOR_MUTED,
			HORIZONTAL_ALIGNMENT_RIGHT, 2)
		state_l.size = Vector2(122, 20)
		state_l.z_index = 2

		# 「出战」：围攻中才显示，保留 A1 进入战斗的接线（test_battle_wire 的 BattleButton）
		var fight := UI.royal_button(card, "出战", Rect2(506, 16, 76, 30), "royal", 14)
		fight.name = "BattleButton"
		fight.visible = false
		fight.pressed.connect(_on_battle.bind(pid))

		_cards[pid] = {"card": card, "strip": strip, "pict": pict, "sub": sub,
			"name": name_l, "cost": cost_l, "state": state_l, "fight": fight}


# ════════════════════════════════════════════════════════════════
# 单领地弹窗（对照原版 ingame_siege.png）
# ════════════════════════════════════════════════════════════════
func _build_dialog() -> void:
	_scrim = ColorRect.new()
	_scrim.name = "Scrim"
	_scrim.color = Color(0.04, 0.025, 0.07, 0.68)
	_scrim.position = Vector2.ZERO
	_scrim.size = Vector2(UI.VW, UI.VH)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_scrim.z_index = 20
	_scrim.visible = false
	add_child(_scrim)

	_dialog = Panel.new()
	_dialog.name = "Dialog"
	_dialog.position = DLG_RECT.position
	_dialog.size = DLG_RECT.size
	_dialog.z_index = 21
	_dialog.visible = false
	# 原版窗口底是深灰紫实色；window/panel 贴图带透明，这里用白底 solid_box 得到实色
	_dialog.add_theme_stylebox_override("panel",
		UI.solid_box(DLG_BG_TINT, 4, 8))
	add_child(_dialog)

	# 顶部紫色标题条（原版无文字，仅装饰 + 右侧 ✕）
	var bar := Panel.new()
	bar.name = "DlgTitleBar"
	bar.position = Vector2(0, 0)
	bar.size = Vector2(DLG_RECT.size.x, 40.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.z_index = 1
	bar.add_theme_stylebox_override("panel",
		UI.solid_box(DLG_TITLE_TINT, 4, 8))
	_dialog.add_child(bar)
	var dot_l := ColorRect.new()
	dot_l.color = Color(1, 1, 1, 0.16)
	dot_l.position = Vector2(18, 8)
	dot_l.size = Vector2(46, 3)
	dot_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot_l.z_index = 2
	bar.add_child(dot_l)
	var dot_r := ColorRect.new()
	dot_r.color = Color(1, 1, 1, 0.16)
	dot_r.position = Vector2(74, 8)
	dot_r.size = Vector2(46, 3)
	dot_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot_r.z_index = 2
	bar.add_child(dot_r)

	var close := UI.royal_button(_dialog, "✕", Rect2(760, 4, 34, 32), "royal", 18)
	close.name = "DlgClose"
	close.z_index = 3
	close.pressed.connect(_close_dialog)
	# 点遮罩也可关闭（重制便利；原版只认 ✕/后退）
	_scrim.gui_input.connect(_on_scrim_input)

	# 动态内容区（每次打开/状态变化时整块重建）
	_dlg_body = Control.new()
	_dlg_body.name = "DlgBody"
	_dlg_body.position = Vector2.ZERO
	_dlg_body.size = DLG_RECT.size
	_dlg_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dlg_body.z_index = 1
	_dialog.add_child(_dlg_body)

	# 底部按钮条：「后退」/「遭遇 -cost」（原版贴底、左右对分）
	var sep := ColorRect.new()
	sep.color = Color(0.05, 0.04, 0.07, 0.9)
	sep.position = Vector2(0, 438)
	sep.size = Vector2(DLG_RECT.size.x, 2)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sep.z_index = 2
	_dialog.add_child(sep)

	_dlg_back = UI.royal_button(_dialog, "后退", Rect2(2, 442, 394, 54), "royal", 22)
	_dlg_back.name = "DlgBack"
	_dlg_back.pressed.connect(_close_dialog)
	_dlg_action = UI.royal_button(_dialog, "遭遇", Rect2(400, 442, 398, 54), "royal", 22)
	_dlg_action.name = "DlgChallenge"
	_dlg_action.pressed.connect(_on_dialog_action)


## 进入界面若有可围城领地 → 自动打开第一处（原版从地图点领地即进弹窗）
func _auto_open() -> void:
	for pid: String in _points.keys():
		if String((_points[pid] as Dictionary).get("state", "")) == "AVAILABLE":
			_open_dialog(pid)
			return


func _open_dialog(pid: String) -> void:
	if not (_data.get("siege_points", {}) as Dictionary).has(pid):
		return
	if has_node("Guide"):
		$Guide.queue_free()
	_selected = pid
	_scrim.visible = true
	_dialog.visible = true
	for control in get_children():
		if control is BaseButton:
			control.focus_mode = Control.FOCUS_NONE
	_dlg_back.grab_focus()
	_rebuild_dialog()


func _close_dialog() -> void:
	for control in get_children():
		if control is BaseButton:
			control.focus_mode = Control.FOCUS_ALL
	var origin := get_node_or_null("Card_" + _selected) as Button
	if origin != null:
		origin.grab_focus()
	_selected = ""
	_scrim.visible = false
	_dialog.visible = false


func _dialog_open() -> bool:
	return _dialog != null and _dialog.visible and _selected != ""


func _on_scrim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_close_dialog()


## 缩略图按【类型 × 状态】取 SiegeAtlas 三态插图：idle 紫（未开放）/ av 金（可围城）/ us 红（围攻·已占）
func _city_state_key(state_name: String) -> String:
	match state_name:
		"AVAILABLE":
			return "av"
		"SIEGE", "SIEGED":
			return "us"
		_:
			return "idle"


func _city_sprite(state_name: String, kind: String) -> String:
	var k := String(CITY_SPRITE_KIND.get(kind.to_lower(), "village"))
	return "ui_siege_cityicon_%s_%s" % [k, _city_state_key(state_name)]


func _rebuild_dialog() -> void:
	# 先摘出再 queue_free：留在树上会让同名节点被改名（DlgName2…），测试与脚本定位会失效。
	for c in _dlg_body.get_children():
		_dlg_body.remove_child(c)
		c.queue_free()
	if _selected == "" or not _points.has(_selected):
		return
	var pid := _selected
	var p: Dictionary = _data["siege_points"][pid]
	var st: Dictionary = _points[pid]
	var kind := String(p.get("siege_type", "village")).to_lower()
	var state_name := String(st.get("state", "UNAVAILABLE"))
	var tint: Color = KIND_TINT.get(kind, Color(0.7, 0.65, 0.85))
	var cost: int = SiegeSystem.siege_cost(_player_units(), int(p["siege_type_id"]), _data)
	var yld: Dictionary = SiegeSystem.monthly_yield(pid, _data, _locations)

	# ── 左：领地缩略图（暗城墙底纹 + 类型×状态插图 + 右下徽记 + 状态字）
	var thumb := UI.panel(_dlg_body, Rect2(20, 46, 250, 282),
		{"tint": Color(0.075, 0.066, 0.082, 0.96), "margin": 7, "z": 1})
	thumb.name = "DlgThumb"
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var wall := TextureRect.new()
	wall.texture = UI.sprite_from(ATLAS_SIEGE, "ui_siege_siegeimg_img")
	wall.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wall.stretch_mode = TextureRect.STRETCH_SCALE
	wall.modulate = Color(0.66, 0.66, 0.70, 0.95)
	wall.position = Vector2(3, 3)
	wall.size = Vector2(244, 276)
	wall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wall.z_index = 1
	thumb.add_child(wall)

	_icon(thumb, ATLAS_SIEGE, _city_sprite(state_name, kind),
		Rect2(22, 34, 206, 182), Color.WHITE, 2).name = "DlgCastle"
	_icon(thumb, ATLAS_SIEGE, "ui_siege_siegeimg_siegeicon",
		Rect2(190, 206, 46, 48), Color(0.93, 0.94, 1, 0.95), 3).name = "DlgSigil"

	var st_l := UI.label(thumb, _state_zh(state_name), Vector2(0, 250), 250.0, 14,
		_state_color(state_name), HORIZONTAL_ALIGNMENT_CENTER, 2)
	st_l.size = Vector2(250, 24)
	st_l.z_index = 3
	st_l.name = "DlgStateText"

	# 守军情报（缩略图下方；原版该处留白，这里补可用的敌军信息，属于新增信息层）
	var enemy: Dictionary = p.get("enemy", {})
	UI.label(_dlg_body, "守军 %s 体 · 阵型 %s · 战力 %s" % [
		_fmt(enemy.get("unit_count")), _fmt(enemy.get("formation")),
		_fmt(enemy.get("total_stats"))],
		Vector2(20, 342), 250.0, 13, Color(0.74, 0.70, 0.82), HORIZONTAL_ALIGNMENT_CENTER, 2).name = "DlgEnemy"

	# ── 右：信息栏
	var bang := UI.label(_dlg_body, "!", Vector2(286, 48), 30.0, 24,
		Color("#FEBD00"), HORIZONTAL_ALIGNMENT_LEFT, 2)
	bang.name = "DlgBang"
	UI.divider(_dlg_body, Vector2(286, 88), 486, Color(0.32, 0.29, 0.36), 1.0)

	_info_row_label("难度", 100.0)
	_info_colon(100.0)
	_info_row_label("角色", 138.0)
	_info_colon(138.0)
	_info_row_label("攻城开销", 176.0)
	_info_colon(176.0)
	_info_row_label("需要时间", 214.0)
	_info_colon(214.0)

	# 难度星（1..5 颗亮星，对应 siege.json difficulty）
	var stars := Control.new()
	stars.name = "DlgStars"
	stars.position = Vector2(424, 104)
	stars.size = Vector2(170, 26)
	stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stars.z_index = 2
	_dlg_body.add_child(stars)
	var diff := clampi(int(p.get("difficulty", 1)), 0, 5)
	for i in 5:
		var on := i < diff
		var star := TextureRect.new()
		star.name = "Star%d" % i
		star.texture = UI.sprite_from(ATLAS_GENERIC,
			"ui_quest_questinfo_info_diff_star_on" if on else "ui_quest_questinfo_info_diff_star_off")
		star.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		star.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		star.position = Vector2(float(i) * 30.0, 0)
		star.size = Vector2(26, 24)
		star.mouse_filter = Control.MOUSE_FILTER_IGNORE
		star.z_index = 2
		star.set_meta("on", on)
		stars.add_child(star)

	_icon(_dlg_body, ATLAS_SIEGE, "ui_siege_siegeinfo_role_attacker",
		Rect2(424, 141, 30, 28), Color.WHITE, 2)
	var role := UI.label(_dlg_body, "ATTACKER", Vector2(462, 138), 220.0, 18,
		COLOR_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 2)
	role.size = Vector2(220, 30)
	role.z_index = 2
	role.name = "DlgRole"

	_icon(_dlg_body, ATLAS_GENERIC, "ui_league_resource_money_big",
		Rect2(424, 179, 24, 26), Color.WHITE, 2)
	var cost_l := UI.label(_dlg_body, "-%d" % cost, Vector2(456, 176), 220.0, 20,
		COLOR_GOLD, HORIZONTAL_ALIGNMENT_LEFT, 2)
	cost_l.size = Vector2(220, 30)
	cost_l.z_index = 2
	cost_l.name = "DlgCost"

	_icon(_dlg_body, ATLAS_GENERIC, "ui_quest_questinfo_info_timereq_icon",
		Rect2(426, 216, 18, 24), Color.WHITE, 2)
	var days_l := UI.label(_dlg_body, "%d DAYS" % int(p.get("required_days", 0)),
		Vector2(454, 214), 220.0, 18, COLOR_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 2)
	days_l.size = Vector2(220, 30)
	days_l.z_index = 2
	days_l.name = "DlgDays"

	UI.divider(_dlg_body, Vector2(286, 254), 486, Color(0.32, 0.29, 0.36), 1.0)
	var title := UI.label(_dlg_body, _display_name(p, pid),
		Vector2(286, 262), 486.0, 22, COLOR_PURPLE, HORIZONTAL_ALIGNMENT_LEFT, 2)
	title.size = Vector2(486, 32)
	title.z_index = 2
	title.name = "DlgName"

	# 月收益：+金 / +晶 / +训练点 / 每月（原版 HILLTOWN 行）
	_icon(_dlg_body, ATLAS_GENERIC, "ui_league_resource_money_big",
		Rect2(286, 310, 22, 24), Color.WHITE, 2)
	var g := UI.label(_dlg_body, "+%d" % int(yld.get("gold", 0)),
		Vector2(314, 304), 84.0, 19, COLOR_GOLD, HORIZONTAL_ALIGNMENT_LEFT, 2)
	g.size = Vector2(84, 30)
	g.z_index = 2
	g.name = "DlgYieldGold"

	_icon(_dlg_body, ATLAS_GENERIC, "ui_league_resource_crystal_big",
		Rect2(398, 310, 24, 24), Color.WHITE, 2)
	var c := UI.label(_dlg_body, "+%d" % int(yld.get("kurestal", 0)),
		Vector2(428, 304), 60.0, 19, COLOR_PURPLE, HORIZONTAL_ALIGNMENT_LEFT, 2)
	c.size = Vector2(60, 30)
	c.z_index = 2
	c.name = "DlgYieldCrystal"

	_icon(_dlg_body, ATLAS_GENERIC, "lobby_top_bar_resources_kurestal",
		Rect2(484, 310, 22, 22), Color.WHITE, 2)
	var tp := UI.label(_dlg_body, "+%d" % int(yld.get("training_point", 0)),
		Vector2(512, 304), 60.0, 19, COLOR_CRYSTAL, HORIZONTAL_ALIGNMENT_LEFT, 2)
	tp.size = Vector2(60, 30)
	tp.z_index = 2
	tp.name = "DlgYieldTP"

	var per := UI.label(_dlg_body, "/ 每月", Vector2(566, 304), 90.0, 18,
		Color(0.62, 0.58, 0.70), HORIZONTAL_ALIGNMENT_LEFT, 2)
	per.size = Vector2(90, 30)
	per.z_index = 2
	per.name = "DlgYieldPerMonth"

	# 月产出为推断时显式标注（不把回退值当还原值）
	if bool(yld.get("inferred", false)):
		var note := UI.label(_dlg_body,
			"月产出为估算值，实际收入可能不同。",
			Vector2(286, 340), 486.0, 12, Color(0.56, 0.50, 0.64), HORIZONTAL_ALIGNMENT_LEFT, 2)
		note.size = Vector2(486, 20)
		note.z_index = 2
		note.name = "DlgYieldNote"

	# 底部主按钮：遭遇（开始围攻）/ 围攻到期后的出战
	_dlg_action.text = _action_text(pid)
	_dlg_action.disabled = not _action_enabled(pid)


## 弹窗大标题：原版显示纯英文大写（实拍 HILLTOWN，而非列表里的「Hilltown 乡」）。
## DLC 开启时取 §5.1 的西文名大写（HEILBRONN / NÜRNBERG …）；关闭时逐字保持原版形态：
## 取 name 里的 ASCII 主名（中文后缀去掉）；没有 ASCII 时退回 name_clean。
func _display_name(p: Dictionary, pid: String) -> String:
	var dlc_en := String(_loc_override(pid).get("name_en", ""))
	if not dlc_en.is_empty():
		return dlc_en.to_upper()
	var nm := String(p.get("name", ""))
	var en := ""
	for i in nm.length():
		var code := nm.unicode_at(i)
		if code < 128:
			en += nm[i]
	en = en.strip_edges()
	if en.is_empty():
		en = String(p.get("name_clean", pid))
	return en.to_upper()


## DLC 领地显示名覆写（§5.1）；DLC 关闭 / 未覆写 → {}。
func _loc_override(pid: String) -> Dictionary:
	var ov: Dictionary = ContentDB.get_locations_override()
	var e = ov.get(pid, {})
	return e if e is Dictionary else {}


## 列表卡片主名：DLC 开启取 display_name_zh（§5.1 全名），关闭回落 siege.json 原版 name。
func _loc_title(pid: String) -> String:
	var zh := String(_loc_override(pid).get("display_name_zh", ""))
	if not zh.is_empty():
		return zh
	var pts = _data.get("siege_points", {})
	if pts is Dictionary and (pts as Dictionary).has(pid):
		return String(((pts as Dictionary)[pid] as Dictionary).get("name", pid))
	return pid


func _info_row_label(text: String, y: float) -> Label:
	var l := UI.label(_dlg_body, text, Vector2(286, y), 112.0, 17,
		Color(0.82, 0.78, 0.86), HORIZONTAL_ALIGNMENT_RIGHT, 2)
	l.size = Vector2(112, 30)
	l.z_index = 2
	return l


func _info_colon(y: float) -> void:
	var l := UI.label(_dlg_body, ":", Vector2(404, y), 18.0, 17,
		Color(0.60, 0.56, 0.66), HORIZONTAL_ALIGNMENT_LEFT, 2)
	l.size = Vector2(18, 30)
	l.z_index = 2


## 底部按钮文案：遭遇 -cost（可围城）/ 未开放 / 金币不足 / 围攻中 N 天 / 出战 / 已攻占
func _action_text(pid: String) -> String:
	var st: Dictionary = _points[pid]
	var p: Dictionary = _data["siege_points"][pid]
	var state_name := String(st.get("state", "UNAVAILABLE"))
	var cost: int = SiegeSystem.siege_cost(_player_units(), int(p["siege_type_id"]), _data)
	if bool(st.get("captured", false)) or state_name == "SIEGED":
		return "已攻占"
	if state_name == "SIEGE":
		var end_day := int(st.get("siege_end_day", 0))
		if _current_day() >= end_day:
			return "出战"
		return "围攻中 · 第 %d 天可结算" % end_day
	if state_name != "AVAILABLE":
		return "未开放（等月度事件）"
	var gold := int(SaveSystem.data.get("gold", 0))
	if gold < cost:
		return "金币不足（需 %d）" % cost
	return "遭遇   -%d" % cost


func _action_enabled(pid: String) -> bool:
	var st: Dictionary = _points[pid]
	var p: Dictionary = _data["siege_points"][pid]
	var state_name := String(st.get("state", "UNAVAILABLE"))
	if bool(st.get("captured", false)) or state_name == "SIEGED":
		return false
	if state_name == "SIEGE":
		return _current_day() >= int(st.get("siege_end_day", 0))
	if state_name != "AVAILABLE":
		return false
	var cost: int = SiegeSystem.siege_cost(_player_units(), int(p["siege_type_id"]), _data)
	return int(SaveSystem.data.get("gold", 0)) >= cost


func _on_dialog_action() -> void:
	if _selected == "":
		return
	var pid := _selected
	if String((_points[pid] as Dictionary).get("state", "")) == "SIEGE":
		_on_battle(pid)
	else:
		_on_siege(pid)
	_refresh()


# ════════════════════════════════════════════════════════════════
# 刷新：概览 / 卡片 / 弹窗
# ════════════════════════════════════════════════════════════════
func _refresh() -> void:
	if _chips.has("stats"):
		(_chips["stats"] as Label).text = "我方战力  %d" % _player_stats()
	if _chips.has("day"):
		(_chips["day"] as Label).text = "第 %d 天" % _current_day()
	if _chips.has("cap"):
		(_chips["cap"] as Label).text = "领地 %d 处 · 已攻占 %d 处" % [
			_points.size(), _captured_count()]
	_refresh_cards()
	if _dialog_open():
		_rebuild_dialog()


func _refresh_cards() -> void:
	for pid: String in _cards.keys():
		var p: Dictionary = _data["siege_points"][pid]
		var st: Dictionary = _points[pid]
		var kind := String(p.get("siege_type", "village")).to_lower()
		var state_name := String(st.get("state", "UNAVAILABLE"))
		var row: Dictionary = _cards[pid]
		(row["pict"] as TextureRect).texture = UI.sprite_from(ATLAS_SIEGE,
			_city_sprite(state_name, kind))
		(row["strip"] as ColorRect).color = _state_color(state_name)
		if row.has("name"):
			(row["name"] as Label).text = _loc_title(pid)
		(row["sub"] as Label).text = "%s · 难度 %d · %d 天 · 敌军 %s 体 / 战力 %s" % [
			KIND_ZH.get(kind, kind),
			int(p.get("difficulty", 0)),
			int(p.get("required_days", 0)),
			_fmt((p.get("enemy", {}) as Dictionary).get("unit_count")),
			_fmt((p.get("enemy", {}) as Dictionary).get("total_stats")),
		]
		var cost: int = SiegeSystem.siege_cost(_player_units(), int(p["siege_type_id"]), _data)
		(row["cost"] as Label).text = "%d 金" % cost
		var state_l: Label = row["state"]
		state_l.text = _state_zh(state_name)
		state_l.add_theme_color_override("font_color", _state_color(state_name))
		var fight: Button = row["fight"]
		fight.visible = state_name == "SIEGE"
		fight.disabled = state_name == "SIEGE" and _current_day() < int(st.get("siege_end_day", 0))


func _captured_count() -> int:
	var n := 0
	for pid: String in _points.keys():
		if bool((_points[pid] as Dictionary).get("captured", false)):
			n += 1
	return n


func _state_zh(state_name: String) -> String:
	match state_name:
		"SIEGE":
			return "围攻中"
		"SIEGED":
			return "已攻占"
		"CAPTURED":
			return "已攻占"
		"AVAILABLE":
			return "可围城"
		"IDLE":
			return "本月无事件"
		"UNAVAILABLE":
			return "未开放"
		_:
			return state_name


func _state_color(state_name: String) -> Color:
	match state_name:
		"SIEGE":
			return Color("#FFD24A")
		"AVAILABLE":
			return Color("#7FD3A0")
		"SIEGED", "CAPTURED":
			return Color("#7FD3A0")
		_:
			return COLOR_MUTED


func _fmt(v) -> String:
	if v == null:
		return "?"
	if v is float or v is int:
		return str(int(v))
	return str(v)


## 图集贴图小工具：找不到纹理时节点仍在（便于测试定位），只是不可见。
func _icon(parent: Node, atlas: String, sprite_name: String, dest: Rect2,
		tint: Color = Color.WHITE, z: int = 1) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = UI.sprite_from(atlas, sprite_name)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.position = dest.position
	tr.size = dest.size
	tr.modulate = tint
	tr.z_index = z
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tr)
	return tr


# ════════════════════════════════════════════════════════════════
# 原有逻辑：月度事件 / 推进一天 / 开围 / 出战 / 调试结算（保持不变）
# ════════════════════════════════════════════════════════════════
## 演示：模拟月度事件开放若干领地（原版数量未导出 → 固定 3 处并标注）
func _on_monthly_event() -> void:
	var r := SiegeSystem.open_monthly_events(_points, _data, 3, _rng())
	_points = r["points"]
	_save()
	_refresh()
	var opened: Array = r.get("opened", [])
	if opened.is_empty():
		_status.text = "没有可开放的领地（都已开放/围攻中/已占领）"
		return
	_status.text = "本月开放的领地  ·  %s" % "、".join(opened.map(_loc_title))


func _rng() -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.randomize()
	return r


## 推进一天：统一日循环入口（日历 +1 天）。围城点用绝对天数（siege_end_day）判定，
## 所以推进后只需刷新 UI；可结算的围城由统一入口摘要上报。
func _on_day() -> void:
	var day := DayLoopSystem.advance(1, {"save": SaveSystem.data})
	if not bool(day.get("ok", false)):
		_status.text = "推进失败：" + String(day.get("reason", ""))
		return
	_save()
	_refresh()
	if day.month_passed and _open_new_month():
		return
	var ready: Array = (day.get("siege", {}) as Dictionary).get("ready", [])
	var extra := ""
	if not ready.is_empty():
		extra = "　可以出战：" + "、".join(ready.map(_loc_title))
	_status.text = "推进 1 天 → %s（Day %d）%s" % [
		String(day.get("date", "")), _current_day(), extra]


func _on_siege(pid: String, confirmed := false) -> void:
	var day := _current_day()
	var gold := int(SaveSystem.data.get("gold", 0))
	var r := SiegeSystem.start_siege(pid, _points[pid], _data, day, _player_units(), gold, true)
	if not bool(r["ok"]):
		match String(r.get("reason", "")):
			"not_available":
				_status.text = "这处领地暂未开放，请留意下月的围城机会。"
			"no_gold":
				_status.text = UI.insufficient(int(r.get("required_gold", 0)), gold)
			_:
				_status.text = "无法围城：" + String(r.get("reason", ""))
		return
	var cost: int = int(r["cost"])
	if cost >= 1000 and not confirmed:
		UI.confirm(self, "开始围攻", "围攻%s需要 %d 金币，支付后剩余 %d 金币。" % [_loc_title(pid), cost, gold - cost], "确认围攻", _on_siege.bind(pid, true))
		return
	_points[pid] = r["state"]
	SaveSystem.data["gold"] = gold - cost
	_save()
	_refresh()
	_status.text = "开始围攻 %s，费用 %d 金，第 %d 天可出战" % [_loc_title(pid), cost, int(r["end_day"])]


## 进入真实战斗（A1）：敌方编成取自 siege.json 的 enemy.unit_count/formation/total_stats，
## 战斗结束由 GameState.apply_battle_result 回调 SiegeSystem.resolve_siege 并写存档。
func _on_battle(pid: String) -> void:
	var st: Dictionary = _points[pid]
	if String(st.get("state", "")) != "SIEGE":
		_status.text = "还不能出战：%s 不在围攻中" % pid
		return
	if _current_day() < int(st.get("siege_end_day", _current_day())):
		_status.text = "还不能出战：%s 需到第 %d 天（当前第 %d 天）" % [
			pid, int(st.get("siege_end_day", 0)), _current_day()]
		return
	var ctx := GameState.build_battle_context("siege", {
		"pid": pid, "return_scene": "res://scenes/siege.tscn"})
	if (ctx.get("enemies", []) as Array).is_empty():
		_status.text = "无法进入战斗：敌军编成缺失（%s）" % pid
		return
	GameState.goto_battle_with(ctx)


## 调试用快速结算（F1 胜 / F2 负）：直接走系统 resolve，供截图与手测。
func _quick_resolve(won: bool) -> void:
	for pid: String in _points.keys():
		var st: Dictionary = _points[pid]
		if String(st.get("state", "")) != "SIEGE":
			continue
		var r := SiegeSystem.resolve_siege(pid, st, _data, won, _current_day())
		if not bool(r.get("ok", false)):
			_status.text = "还不能结算：" + String(r.get("reason", ""))
			return
		_points[pid] = r["state"]
		var ach_note := ""
		if bool(r["captured"]):
			# A4：围城攻占写共用领地事实源（世界地图/终局都读这里）
			EGS.mark_location_liberated(SaveSystem.data, pid, "siege")
			ach_note = _fire_siege_achievements()
		_save()
		_refresh()
		_status.text = "调试结算 %s：%s%s" % [pid, "攻占成功" if bool(r["captured"]) else "失败", ach_note]
		return
	_status.text = "调试结算：没有正在围攻的领地"


## 成就事件钩子：攻占领地 → city_captured（ctx.total = 已占领总数；all = 全部 14 处）。
## 成就 C1/C2/C3 的阈值 3/7/全部 逐字来自描述；原版调用点未导出。
func _fire_siege_achievements() -> String:
	var ach_data := _load_json("res://data/achievements.json")
	if ach_data.is_empty():
		return ""
	var ast := AchievementSystem.load_state(ach_data, SaveSystem.data)
	var total := _captured_count()
	var all := total >= (_data.get("siege_points", {}) as Dictionary).size()
	var r := AchievementSystem.on_event(ast, ach_data, "city_captured", {"total": total, "all": all})
	AchievementSystem.save_state(r["state"], SaveSystem.data)
	var unlocked: Array = r.get("unlocked", [])
	if unlocked.is_empty():
		return ""
	return "　成就解锁：%s" % ", ".join(unlocked)


func _show_fatal(msg: String) -> void:
	var l := Label.new()
	l.text = msg
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color("#FF8080"))
	add_child(l)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _dialog_open():
			_close_dialog()
		else:
			GameState.goto_hub()
	elif UI.debug_enabled() and event is InputEventKey and event.pressed and not event.echo:
		# 调试快捷：F1 快速胜 / F2 快速负（不走战斗场景）
		if event.keycode == KEY_F1:
			_quick_resolve(true)
		elif event.keycode == KEY_F2:
			_quick_resolve(false)
