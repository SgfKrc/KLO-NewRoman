extends Control
## Battlethon 竞技场界面 —— 按原版 Ruffle 实拍重做的**居中弹窗**。
##
## 原版对照：tmp/shots/orig/ingame_battlethon.png（700×480）
##   · 居中弹窗：紫标题带「BATTLETHON」+ 右上 X；深灰内容面板；背景压暗
##   · 左栏正文（原版 CN SWF 缺字，只剩 ! ? , . ? —— 中文是重制自写）
##   · 右栏大徽章：黄盾（BattlethonAtlas ui_battlethon_shield_bg）+ 齿轮 logo
##     （ui_battlethon_shield_btt_logo）+ 紫丝带上「START BATTLETHON」戳
##   · 左下「下一场比赛奖励：200 金 + 1 水晶」；右下「你的最佳纪录 0」
##   · 底整条紫色「进行战斗」按钮带
##
## 数据：res://data/battlethon.json
##   - reward / streak / monthly / achievements / panel_strings：规则与英文原文（反汇编 + dump.cs）
##   - ui：重做用的图集 sprite 名、资源图标、中文文案、关键矩形（见文件内 layout_zh）
##   - res://data/ui_sprites.json：图集 sprite rect（UIAtlas 序列化直读，非手填坐标）
## 规则：res://scripts/systems/battlethon_system.gd（纯逻辑，已单测）
## 文档：docs/battlethon-ui.md
##
## 奖励（反汇编真值）：gold = 100 + 100·Σi，kurestal = 1 + 0.2·Σi（i=1..n，n=连胜），截断取整。
## 输一场连胜清零；中途离开同样清零（面板原文 + ApplyCloseBattletthonPanel）。
## 「下一场奖励」= reward_for(next_match_number(state))；连胜 0 时是 200 金 + 1 水晶，与原版实拍一致。

const BattlethonSystem := preload("res://scripts/systems/battlethon_system.gd")
const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")
const DATA_PATH := "res://data/battlethon.json"
const ACH_PATH := "res://data/achievements.json"
const SAVE_KEY := "battlethon"

# ── 原版截图取样色（tmp/shots/orig/ingame_battlethon.png）──────────
const C_BG := Color("#160F1C")            # 场景底（弹窗外的暗紫黑）
const C_WIN_EDGE := Color("#3B2A50")      # 窗口外深边
const C_WIN := Color("#5F4587")           # 窗口紫框 (95,69,135)
const C_TITLE := Color("#8868AD")         # 标题带亮紫 (136,105,173)
const C_TITLE_HI := Color("#A087C0")      # 标题带顶亮线 (160,135,192)
const C_TITLE_LO := Color("#694F82")      # 标题带下暗紫 (105,83,130)
const C_PANEL := Color("#2C2C2C")         # 内容面板深灰 (44,44,44)
const C_PANEL_EDGE := Color("#181818")    # 面板外沿
const C_TEXT := Color("#F2EEE8")          # 白字
const C_MUTED := Color("#D2CDC4")         # 正文浅灰
const C_DIM := Color("#9B958C")           # 次要灰
const C_GOLD := Color("#FFCB00")          # 金 (255,203,0)
const C_BEST := Color("#535353")          # 最佳纪录条 (83,83,83)
const C_PURPLE_NUM := Color("#8E68BC")    # 水晶数字紫 (142,104,188)
const C_CLOSE := Color("#4A2E66")         # 关闭钮底紫
const C_CLOSE_X := Color("#2A1A40")       # 关闭钮 X 深紫

# ── 弹窗几何（1280×720；原版 700×480 的相对位置换算，见 json ui.layout_zh）──
const WIN := Rect2(82, 51, 1116, 564)       # 窗口 y 51..615
const WIN_TITLE := Rect2(82, 51, 1116, 86)  # 标题带 y 51..137
const PANEL := Rect2(102, 144, 1076, 406)   # 内容面板 y 144..550
const WIN_BTN := Rect2(82, 550, 1116, 60)   # 底紫带 y 550..610
const BADGE := Rect2(846, 146, 324, 310)    # 黄盾（sprite 350×335 → 324×310）
const LOGO := Rect2(872, 168, 225, 204)     # 齿轮 logo（sprite 169×153，叠在盾中央）
const BEST := Rect2(818, 481, 332, 48)      # 最佳纪录条
const REWARD_Y := 480.0                     # 奖励行顶
const DEBUG_Y := 626.0                      # 角落调试行（窗口外）

var _data: Dictionary = {}
var _state: Dictionary = {}
var _strings: Dictionary = {}
var _labels: Dictionary = {}
var _status: Label
var _primary: Button
var _table_layer: Control
var _debug_row: HBoxContainer
var _ribbon: Ribbon
var _win_ribbon: TextureRect


## 盾下紫丝带（原版「START BATTLETHON」戳章的底衬）：上边微弧 + 两端下垂飘带尾 + 缝线虚线。
## shield sprite 自带的紫丝带只在盾两侧露出，原版丝带是盖在盾前面的整条 —— 这里自绘。
class Ribbon extends Control:
	var fill := Color("#6F5192")
	var hi := Color("#9C7DBA")
	var lo := Color("#4B2676")
	var stitch := Color(0.88, 0.82, 0.95, 0.45)

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var pts := PackedVector2Array()
		# 上边：中央高、两端低（16 段弧）；下边平直
		for i in range(17):
			var t := float(i) / 16.0
			pts.append(Vector2(t * w, 14.0 * pow(2.0 * t - 1.0, 2.0)))
		pts.append(Vector2(w, h))
		pts.append(Vector2(0, h))
		draw_colored_polygon(pts, fill)
		# 上边亮线 + 下沿暗线（原版丝带有立体边）
		var top := PackedVector2Array()
		for i in range(17):
			var t := float(i) / 16.0
			top.append(Vector2(t * w, 14.0 * pow(2.0 * t - 1.0, 2.0) + 2.0))
		draw_polyline(top, hi, 2.0, true)
		draw_line(Vector2(2, h - 2), Vector2(w - 2, h - 2), lo, 3.0, true)
		# 缝线虚线（沿上边内侧一圈，模仿原版丝带的车线）
		var n := 36
		for i in range(n):
			if i % 2 != 0:
				continue
			var t0 := float(i) / float(n)
			var t1 := float(i + 1) / float(n)
			var y0 := 15.0 * pow(2.0 * t0 - 1.0, 2.0) + 9.0
			var y1 := 15.0 * pow(2.0 * t1 - 1.0, 2.0) + 9.0
			draw_line(Vector2(t0 * w, y0), Vector2(t1 * w, y1), stitch, 1.0, true)


func _ready() -> void:
	_data = _load_json(DATA_PATH)
	if _data.is_empty():
		_show_fatal("缺少 res://data/battlethon.json")
		return
	_strings = (_data.get("ui", {}) as Dictionary).get("strings_zh", {}) as Dictionary
	_state = _load_state()
	_build_ui()
	_refresh()
	# 真实战斗由 GameState.apply_battle_result 结算后回到本场景（重新 _ready），
	# 那时连胜已写进存档 —— 在这里补发成就事件，覆盖「非调试」的正式战斗路径。
	_fire_achievements()


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _load_state() -> Dictionary:
	var st := BattlethonSystem.from_save(SaveSystem.data.get(SAVE_KEY, null), _data)
	# BattlethonSystem.to_save 不落 finished（只存 streak/banked/back_from）：输一场会写
	# back_from=true，重进面板时据此还原「本次会话已结束」，否则会绕过重新入场直接再打。
	if not bool(st["finished"]) and bool(st["back_from"]) and int(st["streak"]) == 0:
		st["finished"] = true
	return st


func _save() -> void:
	SaveSystem.data[SAVE_KEY] = BattlethonSystem.to_save(_state)
	SaveSystem.save_game()


# ══════════════════════════════════════════════════════════════
# 视觉构件
# ══════════════════════════════════════════════════════════════

func _rect(parent: Node, r: Rect2, color: Color, z: int, node_name: String = "") -> ColorRect:
	var c := ColorRect.new()
	if node_name != "":
		c.name = node_name
	c.color = color
	c.position = r.position
	c.size = r.size
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.z_index = z
	parent.add_child(c)
	return c


func _text(parent: Node, txt: String, r: Rect2, font_size: int, color: Color, z: int = 6,
		align: int = HORIZONTAL_ALIGNMENT_LEFT, wrap: bool = false, outline: int = 0,
		halign_v: int = VERTICAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = txt
	l.position = r.position
	l.size = r.size
	l.horizontal_alignment = align
	l.vertical_alignment = halign_v
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if outline > 0:
		l.add_theme_color_override("font_outline_color", Color(0.10, 0.05, 0.16, 0.9))
		l.add_theme_constant_override("outline_size", outline)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.42))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.z_index = z
	parent.add_child(l)
	return l


## 内容面板的细颗粒底纹（原版面板是 42..47 的灰噪声，不是纯色）
func _noise_texture(base: int, spread: int, seed_value: int) -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for y in 64:
		for x in 64:
			var v := clampi(base + rng.randi_range(-spread, spread), 0, 255)
			img.set_pixel(x, y, Color8(v, v, v))
	return ImageTexture.create_from_image(img)


func _build_ui() -> void:
	# 背景：压暗的大厅地图（原版弹窗覆盖在大厅上，弹窗外整体变暗）
	var bg := ColorRect.new()
	bg.name = "Bg"
	bg.color = C_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.z_index = -30
	add_child(bg)
	UI.scene_bg(self, "MapAtlas", {"rect": UI.MAP_RECT, "tint": Color(0.55, 0.47, 0.66), "z": -29})
	UI.dim(self, 0.62, -25)
	UI.vgradient(self, Color(0.06, 0.03, 0.10, 0.80), Color(0.06, 0.03, 0.10, 0.0),
		Rect2(0, 0, UI.VW, 220), -24)
	UI.vgradient(self, Color(0.06, 0.03, 0.10, 0.0), Color(0.04, 0.02, 0.07, 0.90),
		Rect2(0, UI.VH - 200, UI.VW, 200), -24)

	_build_window()
	_build_left_column()
	_build_badge()
	_build_reward_row()
	_build_best_record()
	_build_primary_band()
	_build_debug_row()
	_build_reward_table()

	_status = _text(self, "", Rect2(84, 662, 1112, 26), 13, C_MUTED, 12,
		HORIZONTAL_ALIGNMENT_LEFT)
	_status.name = "Status"


func _build_window() -> void:
	# 外沿 + 窗体
	_rect(self, Rect2(WIN.position - Vector2(5, 5), WIN.size + Vector2(10, 10)), C_WIN_EDGE, 1, "WindowEdge")
	_rect(self, WIN, C_WIN, 2, "Window")
	# 标题带：亮紫上段 + 暗紫下段 + 顶亮线（原版 y36..54 亮、55..85 暗、85..95 渐变）
	_rect(self, Rect2(WIN_TITLE.position, Vector2(WIN_TITLE.size.x, 28)), C_TITLE, 3, "TitleBandHi")
	_rect(self, Rect2(WIN_TITLE.position + Vector2(0, 28), Vector2(WIN_TITLE.size.x, 53)), C_TITLE_LO, 3, "TitleBandLo")
	_rect(self, Rect2(WIN_TITLE.position, Vector2(WIN_TITLE.size.x, 2)), C_TITLE_HI, 4, "TitleBandLine")
	_rect(self, Rect2(WIN_TITLE.end - Vector2(0, 5), Vector2(WIN_TITLE.size.x, 5)), Color("#4A3663"), 4, "TitleBandShade")

	var title_text := String(_strings.get("window_title", "BATTLETHON"))
	var title := _text(self, title_text, Rect2(113, 76, 700, 40), 28, C_TEXT, 6,
		HORIZONTAL_ALIGNMENT_LEFT, false, 2)
	title.name = "WindowTitle"

	# 右上 X（原版是标题带上的深紫小方块）
	var close := Button.new()
	close.name = "CloseButton"
	close.text = "✕"
	close.position = Vector2(WIN.end.x - 62, 75)
	close.size = Vector2(46, 42)
	close.add_theme_stylebox_override("normal", UI.solid_box(C_CLOSE, 6, 4))
	close.add_theme_stylebox_override("hover", UI.solid_box(Color("#5B3B7D"), 6, 4))
	close.add_theme_stylebox_override("pressed", UI.solid_box(Color("#3A2452"), 6, 4))
	close.add_theme_stylebox_override("focus", UI.focus_box())
	close.add_theme_color_override("font_color", C_CLOSE_X)
	close.add_theme_color_override("font_hover_color", Color("#1D102E"))
	close.add_theme_font_size_override("font_size", 22)
	close.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close.z_index = 7
	close.pressed.connect(_on_close)
	add_child(close)

	# 内容面板：深灰噪声底 + 外沿
	_rect(self, Rect2(PANEL.position - Vector2(3, 3), PANEL.size + Vector2(6, 6)), C_PANEL_EDGE, 2, "PanelEdge")
	_rect(self, PANEL, C_PANEL, 3, "Panel")
	var noise := TextureRect.new()
	noise.name = "PanelNoise"
	noise.texture = _noise_texture(44, 3, 7)
	noise.position = PANEL.position
	noise.size = PANEL.size
	noise.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	noise.stretch_mode = TextureRect.STRETCH_TILE
	noise.mouse_filter = Control.MOUSE_FILTER_IGNORE
	noise.z_index = 4
	add_child(noise)


func _build_left_column() -> void:
	_labels["shout"] = _text(self, "", Rect2(130, 154, 660, 32), 21, C_GOLD, 6, HORIZONTAL_ALIGNMENT_LEFT, true)
	_labels["shout"].name = "Shout"
	_labels["taunt"] = _text(self, "", Rect2(130, 188, 660, 30), 19, C_GOLD, 6, HORIZONTAL_ALIGNMENT_LEFT, true)
	_labels["taunt"].name = "Taunt"
	_labels["body"] = _text(self, "", Rect2(130, 236, 640, 186), 15, C_MUTED, 6,
		HORIZONTAL_ALIGNMENT_LEFT, true, 0, VERTICAL_ALIGNMENT_TOP)
	_labels["body"].name = "Body"
	_labels["streak"] = _text(self, "", Rect2(130, 442, 660, 24), 13, C_DIM, 6)
	_labels["streak"].name = "StreakLine"


func _build_badge() -> void:
	var atlas := String((_data.get("ui", {}) as Dictionary).get("atlas", "BattlethonAtlas"))
	var sprites: Dictionary = (_data.get("ui", {}) as Dictionary).get("sprites", {}) as Dictionary
	# 黄盾（含底部紫丝带底衬）
	UI.pic(self, atlas, String(sprites.get("shield", "ui_battlethon_shield_bg")), BADGE, Color.WHITE, 5)
	# 中央齿轮 logo（原版盾内的黄轮 + 长矛）
	UI.pic(self, atlas, String(sprites.get("logo", "ui_battlethon_shield_btt_logo")), LOGO, Color.WHITE, 6)
	# 戳章丝带：中央一段盖在盾下部，与 shield sprite 自带的两侧翘角丝带接成一条。
	_ribbon = Ribbon.new()
	_ribbon.name = "StampRibbon"
	_ribbon.position = Vector2(886, 326)
	_ribbon.size = Vector2(243, 84)
	_ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ribbon.z_index = 7
	add_child(_ribbon)
	# 丝带戳章：两行白字（原版 START y220..242 / BATTLETHON 248..265 → 目标 334..404）
	var stamp := String(_strings.get("stamp", "START BATTLETHON"))
	var stamp_parts := stamp.split(" ", false)
	_labels["stamp1"] = _text(self, String(stamp_parts[0]) if stamp_parts.size() > 0 else "START",
		Rect2(BADGE.position.x, 332, BADGE.size.x, 34), 28,
		C_TEXT, 8, HORIZONTAL_ALIGNMENT_CENTER, false, 2)
	_labels["stamp1"].name = "StampStart"
	_labels["stamp2"] = _text(self, String(stamp_parts[1]) if stamp_parts.size() > 1 else "BATTLETHON",
		Rect2(BADGE.position.x, 374, BADGE.size.x, 28), 20,
		C_TEXT, 8, HORIZONTAL_ALIGNMENT_CENTER, false, 2)
	_labels["stamp2"].name = "StampName"
	# 连胜态：原版换成 WINNING STREAK 丝带（data panel_strings.win_ribbon 的 sprite）
	_win_ribbon = UI.pic(self, atlas, String(sprites.get("win_ribbon", "ui_battlethon_banner_winning_streak")),
		Rect2(846, 320, 324, 137), Color.WHITE, 8)
	if _win_ribbon != null:
		_win_ribbon.name = "WinRibbon"
		_win_ribbon.visible = false


func _build_reward_row() -> void:
	var ui: Dictionary = _data.get("ui", {}) as Dictionary
	var icons: Dictionary = ui.get("icons", {}) as Dictionary
	# 左「下一场比赛 / 奖励」两行（原版黄 + 白）
	var next_lines: PackedStringArray = String(_strings.get("next_reward", "下一场比赛\n奖励")).split("\n")
	_labels["next_label"] = _text(self, String(next_lines[0]) if next_lines.size() > 0 else "下一场比赛",
		Rect2(130, REWARD_Y + 4, 170, 26), 17, C_GOLD, 6)
	_labels["next_label"].name = "NextRewardLabel"
	var sub := _text(self, String(next_lines[1]) if next_lines.size() > 1 else "奖励",
		Rect2(130, REWARD_Y + 28, 170, 26), 17, C_TEXT, 6)
	sub.name = "NextRewardSub"
	_text(self, "：", Rect2(272, REWARD_Y, 24, 58), 22, C_TEXT, 6)

	var gold_icon: Dictionary = icons.get("gold", {}) as Dictionary
	UI.pic(self, String(gold_icon.get("atlas", "GenericWindowAtlas")),
		String(gold_icon.get("sprite", "ui_league_resource_money_big")),
		Rect2(344, REWARD_Y + 6, 48, 48), Color.WHITE, 6)
	_labels["next_gold"] = _text(self, "200", Rect2(398, REWARD_Y, 116, 58), 34, C_GOLD, 7)
	_labels["next_gold"].name = "NextRewardGold"

	var k_icon: Dictionary = icons.get("kurestal", {}) as Dictionary
	UI.pic(self, String(k_icon.get("atlas", "GenericWindowAtlas")),
		String(k_icon.get("sprite", "ui_league_resource_crystal_big")),
		Rect2(548, REWARD_Y + 6, 48, 48), Color.WHITE, 6)
	_labels["next_kurestal"] = _text(self, "1", Rect2(610, REWARD_Y, 60, 58), 34, C_PURPLE_NUM, 7)
	_labels["next_kurestal"].name = "NextRewardKurestal"


func _build_best_record() -> void:
	_rect(self, BEST, C_BEST, 5, "BestRecordBox")
	_labels["best_label"] = _text(self, String(_strings.get("best_record", "你的最佳纪录")),
		Rect2(BEST.position.x + 20, BEST.position.y, 220, BEST.size.y), 16, C_TEXT, 6)
	_labels["best_label"].name = "BestRecordLabel"
	_labels["best"] = _text(self, "0", Rect2(BEST.end.x - 66, BEST.position.y, 46, BEST.size.y), 22,
		C_GOLD, 6, HORIZONTAL_ALIGNMENT_RIGHT)
	_labels["best"].name = "BestRecordValue"


func _build_primary_band() -> void:
	_rect(self, WIN_BTN, C_TITLE, 3, "PrimaryBand")
	_rect(self, Rect2(WIN_BTN.position, Vector2(WIN_BTN.size.x, 2)), C_TITLE_HI, 4, "PrimaryBandLine")
	_primary = Button.new()
	_primary.name = "BattleButton"
	_primary.text = String(_strings.get("fight", "进行战斗"))
	_primary.position = WIN_BTN.position
	_primary.size = WIN_BTN.size
	_primary.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_primary.add_theme_stylebox_override("hover", UI.solid_box(Color(1, 1, 1, 0.10), 9, 12))
	_primary.add_theme_stylebox_override("pressed", UI.solid_box(Color(0, 0, 0, 0.12), 9, 12))
	_primary.add_theme_stylebox_override("focus", UI.focus_box())
	_primary.add_theme_color_override("font_color", C_TEXT)
	_primary.add_theme_color_override("font_hover_color", Color.WHITE)
	_primary.add_theme_color_override("font_pressed_color", Color(0.92, 0.90, 0.96))
	_primary.add_theme_color_override("font_outline_color", Color(0.26, 0.17, 0.36, 0.85))
	_primary.add_theme_constant_override("outline_size", 2)
	_primary.add_theme_font_size_override("font_size", 30)
	_primary.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_primary.z_index = 7
	_primary.pressed.connect(_on_primary)
	add_child(_primary)


## 调试入口收进窗口外角落（原版没有这些按钮；保留既有调试能力）。
func _build_debug_row() -> void:
	_debug_row = HBoxContainer.new()
	_debug_row.name = "DebugRow"
	_debug_row.position = Vector2(84, DEBUG_Y)
	_debug_row.size = Vector2(1112, 28)
	_debug_row.add_theme_constant_override("separation", 8)
	_debug_row.z_index = 12
	add_child(_debug_row)
	_debug_button("重新入场", _on_engage)
	_debug_button("领取奖励", _on_claim)
	_debug_button("离开（清连胜）", _request_leave)
	if UI.debug_enabled():
		_debug_button("下个月（重置）", _on_next_month)
	_debug_button("逐场奖励表", _toggle_table)
	_debug_button("返回王座厅", _on_back)


func _debug_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(168, 32) if not UI.debug_enabled() else Vector2(0, 26)
	b.size = Vector2(128, 26)
	b.add_theme_stylebox_override("normal", UI.solid_box(Color(0.24, 0.18, 0.33, 0.90), 9, 8))
	b.add_theme_stylebox_override("hover", UI.solid_box(Color(0.35, 0.27, 0.47, 0.96), 9, 8))
	b.add_theme_stylebox_override("pressed", UI.solid_box(Color(0.17, 0.12, 0.24, 1.0), 9, 8))
	b.add_theme_stylebox_override("focus", UI.focus_box())
	b.add_theme_color_override("font_color", Color(0.91, 0.87, 0.96))
	b.add_theme_color_override("font_outline_color", Color(0.08, 0.04, 0.13, 0.8))
	b.add_theme_constant_override("outline_size", 1)
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(cb)
	_debug_row.add_child(b)
	return b


## 逐场奖励表（原本的三栏调试面板核心资料）：默认隐藏，点角落按钮切换。
func _build_reward_table() -> void:
	_table_layer = Control.new()
	_table_layer.name = "RewardTable"
	_table_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_table_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_table_layer.z_index = 40
	_table_layer.visible = false
	add_child(_table_layer)

	_rect(_table_layer, Rect2(0, 0, UI.VW, UI.VH), Color(0.04, 0.02, 0.07, 0.78), 40)
	var box := Rect2(340, 130, 600, 330)
	_rect(_table_layer, Rect2(box.position - Vector2(4, 4), box.size + Vector2(8, 8)), C_WIN_EDGE, 41)
	_rect(_table_layer, box, C_PANEL, 42)
	_rect(_table_layer, Rect2(box.position, Vector2(box.size.x, 44)), C_TITLE, 43)
	_text(_table_layer, "逐场奖励  ·  连胜越多，奖励越高",
		Rect2(box.position + Vector2(18, 6), Vector2(520, 32)), 14, C_TEXT, 44)
	var close := Button.new()
	close.text = "关闭"
	close.position = Vector2(box.end.x - 84, box.position.y + 8)
	close.size = Vector2(66, 30)
	close.add_theme_stylebox_override("normal", UI.solid_box(Color("#5B3B7D"), 6, 8))
	close.add_theme_stylebox_override("hover", UI.solid_box(Color("#70499A"), 6, 8))
	close.add_theme_stylebox_override("focus", UI.focus_box())
	close.add_theme_color_override("font_color", C_TEXT)
	close.add_theme_font_size_override("font_size", 14)
	close.z_index = 44
	close.pressed.connect(_toggle_table)
	_table_layer.add_child(close)

	var grid := GridContainer.new()
	grid.name = "RewardGrid"
	grid.columns = 6
	grid.position = box.position + Vector2(28, 62)
	grid.add_theme_constant_override("h_separation", 22)
	grid.add_theme_constant_override("v_separation", 7)
	grid.z_index = 44
	_table_layer.add_child(grid)
	for h in ["连胜", "金币", "水晶", "连胜", "金币", "水晶"]:
		_text(grid, h, Rect2(0, 0, 64, 24), 13, C_GOLD, 45)
	# 1..5 在左半，6..10 在右半（原调试面板的 5×2 表）
	for i in range(1, 6):
		for n in [i, i + 5]:
			var r := BattlethonSystem.reward_for(n, _data)
			for cell in [str(n), str(int(r["gold"])), str(int(r["kurestal"]))]:
				_text(grid, cell, Rect2(0, 0, 64, 24), 14, C_TEXT, 45)


func _show_fatal(msg: String) -> void:
	var l := Label.new()
	l.text = msg
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color("#FF9B6A"))
	add_child(l)


# ══════════════════════════════════════════════════════════════
# 刷新
# ══════════════════════════════════════════════════════════════

func _text_state(key: String, fallback: String) -> String:
	var v := String(_strings.get(key, fallback))
	return v if v != "" else fallback


func _refresh() -> void:
	if _labels.is_empty():
		return
	var streak := int(_state.get("streak", 0))
	var next_no := BattlethonSystem.next_match_number(_state)
	var next_reward := BattlethonSystem.reward_for(next_no, _data)
	_labels["next_gold"].text = str(int(next_reward["gold"]))
	_labels["next_kurestal"].text = str(int(next_reward["kurestal"]))
	_labels["best"].text = str(int(_state.get("best", 0)))
	_labels["streak"].text = "当前连胜 %d 场 · 本次第 %d 场 · 已赢 %d 金 / %d 水晶" % [
		streak, int(_state.get("matches", 0)), int(_state.get("banked_gold", 0)),
		int(_state.get("banked_kurestal", 0))]

	var state_id := BattlethonSystem.panel_state_id(_state)
	match state_id:
		1:
			_labels["shout"].text = _text_state("win_shout", "打得好！")
			_labels["taunt"].text = _text_state("win_taunt", "下一场在等着你。")
			_labels["body"].text = _text_state("win_body", "")
		2:
			_labels["shout"].text = _text_state("lost_shout", "能走到这里已经不容易了！")
			_labels["taunt"].text = _text_state("lost_taunt", "别忘了去柜台领走奖励。")
			_labels["body"].text = _text_state("lost_body", "")
		_:
			_labels["shout"].text = _text_state("init_shout", "勇敢的战士，站出来吧！")
			_labels["taunt"].text = _text_state("init_taunt", "还是说，你怯场了？")
			_labels["body"].text = _text_state("init_body", "")
	# 戳章：Init/Lost 自绘丝带 + START BATTLETHON；Win 换成 WINNING STREAK 丝带 sprite
	var win := state_id == 1
	if _ribbon != null:
		_ribbon.visible = not win
	_labels["stamp1"].visible = not win
	_labels["stamp2"].visible = not win
	if _win_ribbon != null:
		_win_ribbon.visible = win

	var finished := bool(_state.get("finished", false))
	if _primary != null:
		_primary.text = _text_state("reenter", "重新入场") if finished else _text_state("fight", "进行战斗")


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


# ══════════════════════════════════════════════════════════════
# 行为（语义与原调试面板一致）
# ══════════════════════════════════════════════════════════════

func _on_primary() -> void:
	if bool(_state.get("finished", false)):
		_on_engage()
	else:
		_on_battle()


func _on_close() -> void:
	# 原版 X = 关面板（ApplyCloseBattletthonPanel 会把 count 清 0）；这里语义定为
	# 「关闭面板回主菜单」，清连胜留给明确的「离开（清连胜）」调试入口。
	GameState.goto_hub()


func _on_engage() -> void:
	if bool(_state.get("finished", false)):
		_state = BattlethonSystem.new_state()
		_state["last_month"] = int(SaveSystem.data.get("battlethon_month", 0))
		_set_status("已重新入场，开启新一轮挑战。")
	else:
		_set_status("已入场：当前第 %d 场（连胜 %d）" % [
			BattlethonSystem.next_match_number(_state), int(_state["streak"])])
	_save()
	_refresh()


## 进入真实战斗（A1）：对手强度按当前连胜累进（数据缺口见 docs/battle-wire.md），
## 战斗结束由 GameState.apply_battle_result 回调 BattlethonSystem.resolve_battle 并写存档。
func _on_battle() -> void:
	if bool(_state.get("finished", false)):
		_set_status("本次竞技场已结束：先点「%s」重新入场" % _text_state("reenter", "重新入场"))
		return
	var ctx := GameState.build_battle_context("battlethon", {
		"match_no": BattlethonSystem.next_match_number(_state),
		"return_scene": "res://scenes/battlethon.tscn"})
	if (ctx.get("enemies", []) as Array).is_empty():
		_set_status("无法进入战斗：对手编成缺失")
		return
	GameState.goto_battle_with(ctx)


## 调试用快速结算（F1 胜 / F2 负）：直接走系统 resolve，供截图与手测。
func _resolve(won: bool) -> void:
	var r := BattlethonSystem.resolve_battle(_state, won, _data)
	if not bool(r["ok"]):
		_set_status("无法开打：%s（先点「重新入场」）" % String(r.get("reason", "")))
		return
	_state = r["state"]
	_save()
	_refresh()
	var unlocked := _fire_achievements()
	if won:
		var msg := "第 %d 场胜利：+%d 金 / +%d 水晶（累计 %d 金）" % [
			int(_state["matches"]), int(r["reward"]["gold"]), int(r["reward"]["kurestal"]),
			int(_state["banked_gold"])]
		if not (r["achievements"] as Array).is_empty():
			msg += "  成就达成：%s" % ", ".join(r["achievements"])
		if not unlocked.is_empty():
			msg += "  成就解锁：%s" % ", ".join(unlocked)
		_set_status(msg)
	else:
		var lost := "失败：连胜清零（原连胜 %d 场）—— 已赢到的 %d 金仍可领取" % [
			int(r["lost_streak"]), int(_state["banked_gold"])]
		if not unlocked.is_empty():
			lost += "  成就解锁：%s" % ", ".join(unlocked)
		_set_status(lost)


## 成就事件钩子（AddAchievementCount 语义）：当前连胜 → battlethon_win_streak{streak}。
## B1-B4 是 threshold 型（连胜 10/15/20/30）+ One_time，on_event 对已解锁的成就直接跳过，
## 所以 _ready 与 F1/F2 调试结算各发一次是幂等的，不会重复加分。
func _fire_achievements() -> Array:
	var ach_data := _load_json(ACH_PATH)
	if ach_data.is_empty():
		return []
	var ast := AchievementSystem.load_state(ach_data, SaveSystem.data)
	var r := AchievementSystem.on_event(ast, ach_data, "battlethon_win_streak",
		{"streak": int(_state.get("streak", 0))})
	if not (r["advanced"] as Array).is_empty():
		AchievementSystem.save_state(r["state"], SaveSystem.data)
		SaveSystem.save_game()
	return r["unlocked"]


func _on_claim() -> void:
	var r := BattlethonSystem.claim(_state)
	_state = r["state"]
	SaveSystem.data["gold"] = int(SaveSystem.data.get("gold", 0)) + int(r["reward"]["gold"])
	SaveSystem.data["kurestal"] = int(SaveSystem.data.get("kurestal", 0)) + int(r["reward"]["kurestal"])
	_save()
	_refresh()
	_set_status("领取：+%d 金 / +%d 水晶" % [int(r["reward"]["gold"]), int(r["reward"]["kurestal"])])


func _request_leave() -> void:
	if int(_state.get("streak", 0)) > 0:
		UI.confirm(self, "离开竞技场", "离开将清空当前连胜记录，已赢得的奖励仍可领取。", "确认离开", _on_leave)
	else:
		_on_leave()


func _on_leave() -> void:
	var r := BattlethonSystem.leave(_state)
	_state = r["state"]
	_save()
	_refresh()
	_set_status("离开竞技场：连胜清零（放弃 %d 场），本次奖励需点「领取奖励」" % int(r["discarded_streak"]))


func _on_next_month() -> void:
	var month := int(SaveSystem.data.get("battlethon_month", int(_state["last_month"]))) + 1
	SaveSystem.data["battlethon_month"] = month
	var r := BattlethonSystem.check_month(_state, month, _data)
	_state = r["state"]
	_save()
	_refresh()
	_set_status("进入下个月（%d）：%s" % [month, "连胜与场次已重置" if bool(r["reset"]) else "未变化"])


func _on_back() -> void:
	GameState.goto_hub()


func _toggle_table() -> void:
	if _table_layer == null:
		return
	_table_layer.visible = not _table_layer.visible


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _table_layer != null and _table_layer.visible:
			_table_layer.visible = false
			return
		GameState.goto_hub()
	elif UI.debug_enabled() and event is InputEventKey and event.pressed and not event.echo:
		# 调试快捷：F1 快速胜 / F2 快速负（不走战斗场景）
		if event.keycode == KEY_F1:
			_resolve(true)
		elif event.keycode == KEY_F2:
			_resolve(false)
