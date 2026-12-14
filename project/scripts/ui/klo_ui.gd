extends RefCounted
## KLO 视觉构建辅助：场景图裁切 / 九宫格 StyleBox / 统一文字样式。
##
## 素材只读使用，不改原图；素材盘点与选择理由见 docs/ui-rework.md。
## 用法：const UI := preload("res://scripts/ui/klo_ui.gd")，然后 UI.xxx()。
##
## 两个尺寸事实（决定了本模块的裁切常量）：
##  1. assets/scenes/*.png 是 2048² 画布，真实画面只占底部一条 1136×768（Unity 图集排版遗留），
##     直接当整图贴会露出大片空白 —— 所以全部走 AtlasTexture 裁条带。
##  2. assets/ui/ 里 Background*.png(32², 214 灰圆角)、InputFieldBackground*.png(32², 255 白圆角)、
##     LabelBackground.png(64² 圆角面板)、DimBackground.png(16²) 是原版九宫格底图，
##     圆角半径约 8px / 14px，StyleBoxTexture 的 margin 必须盖住圆角才不会把角拉变形。

const SCENE_DIR := "res://assets/scenes/"
const UI_DIR := "res://assets/ui/"

const UI_BTN := UI_DIR + "Background.png"              # 32² 灰白圆角 —— 按钮常态
const UI_BTN_HI := UI_DIR + "InputFieldBackground.png" # 32² 纯白圆角 —— 按钮悬停/按下提亮
const UI_PANEL := UI_DIR + "LabelBackground.png"       # 64² 圆角面板（带柔和渐变）
const UI_DIM := UI_DIR + "DimBackground.png"           # 16² 纯黑 —— 压暗遮罩

const VW := 1280.0
const VH := 720.0

## 场景图有效画面（2048² 内的条带，见文件头说明）
const SCENE_RECT := Rect2(0, 1280, 1136, 768)
## MapAtlas 的世界地图画面比其它场景高一点
const MAP_RECT := Rect2(0, 1039, 1420, 1009)
## MainMenuAtlas 里的原版 "KING'S LEAGUE Odyssey" 标志（连通域实测包围盒）
const LOGO_RECT := Rect2(1147, 649, 446, 364)

# ── 调色板（沿用现有场景的紫金配色，避免视觉断层）────────────
const INK := Color("#150E20")
const PANEL := Color("#2A1E3C")
const PANEL_HI := Color("#3A2A52")
const GOLD := Color("#E1A557")
const GOLD_HI := Color("#FFD27F")
const TEXT := Color("#F5F3F5")
const MUTED := Color("#B6A9C9")
const DANGER := Color("#D5531C")
const OK_GREEN := Color("#7FD3A0")

# ── 素材加载 ────────────────────────────────────────────────
## 走 ResourceLoader 自带缓存（不额外 static 持有，避免退出时 "resources still in use"）。
static func tex(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		push_warning("[KloUi] 素材缺失: %s" % path)
		return null
	return load(path) as Texture2D


static func region(path: String, rect: Rect2) -> AtlasTexture:
	var t := tex(path)
	if t == null:
		return null
	var a := AtlasTexture.new()
	a.atlas = t
	a.region = rect
	a.filter_clip = true
	return a


# ── 背景层 ─────────────────────────────────────────────────
## 全屏场景背景：裁有效条带 → 铺满 1280×720，可整体调色压暗。
## opts: rect / tint / z
static func scene_bg(parent: Node, scene_name: String, opts: Dictionary = {}) -> TextureRect:
	var path := scene_name if scene_name.begins_with("res://") else SCENE_DIR + scene_name + ".png"
	var tr := TextureRect.new()
	tr.name = "Bg"
	tr.texture = region(path, opts.get("rect", SCENE_RECT))
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = int(opts.get("stretch", TextureRect.STRETCH_SCALE))
	tr.modulate = opts.get("tint", Color.WHITE)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.z_index = int(opts.get("z", -20))
	# 视口固定 1280×720（canvas_items 拉伸），直接给绝对尺寸最稳：
	# 用 anchors 时 size 会被 layout 覆盖，反而不受控。
	tr.position = Vector2.ZERO
	tr.size = Vector2(VW, VH)
	parent.add_child(tr)
	return tr


## 竖向渐变（顶部/底部压暗、地面过渡）：rect 为绝对坐标。
static func vgradient(parent: Node, color_top: Color, color_bottom: Color,
		rect: Rect2, z: int = -15) -> TextureRect:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 1.0])
	g.colors = PackedColorArray([color_top, color_bottom])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 4
	gt.height = 256
	gt.fill_from = Vector2(0.0, 0.0)
	gt.fill_to = Vector2(0.0, 1.0)
	var tr := TextureRect.new()
	tr.texture = gt
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.position = rect.position
	tr.size = rect.size
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.z_index = z
	parent.add_child(tr)
	return tr


## 整屏压暗（DimBackground 的用途就是这层半透明黑，这里直接用同色 ColorRect 更省一次采样）。
static func dim(parent: Node, alpha: float = 0.45, z: int = -14) -> ColorRect:
	var c := ColorRect.new()
	c.color = Color(INK.r, INK.g, INK.b, alpha)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.z_index = z
	c.position = Vector2.ZERO
	c.size = Vector2(VW, VH)
	parent.add_child(c)
	return c


## 场景背景的"舞台底"：统一给四个场景加同样的上暗下暗收边。
static func stage_lighting(parent: Node) -> void:
	vgradient(parent, Color(0.03, 0.02, 0.06, 0.75), Color(0.03, 0.02, 0.06, 0.0),
		Rect2(0, 0, VW, 200), -13)
	vgradient(parent, Color(0.03, 0.02, 0.06, 0.0), Color(0.03, 0.02, 0.06, 0.85),
		Rect2(0, VH - 220, VW, 220), -13)


# ── 九宫格 StyleBox ───────────────────────────────────────
static func nine_box(path: String, margin: int, tint: Color, pad: int = 16) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	var t := tex(path)
	if t != null:
		sb.texture = t
	sb.texture_margin_left = margin
	sb.texture_margin_top = margin
	sb.texture_margin_right = margin
	sb.texture_margin_bottom = margin
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	sb.modulate_color = tint
	sb.draw_center = true
	sb.content_margin_left = pad
	sb.content_margin_top = 8
	sb.content_margin_right = pad
	sb.content_margin_bottom = 8
	return sb


## 面板底（LabelBackground 64²，圆角半径约 14 → margin 16）
static func panel_box(tint: Color = Color(0.16, 0.11, 0.24, 0.94), margin: int = 16,
		pad: int = 22) -> StyleBoxTexture:
	return nine_box(UI_PANEL, margin, tint, pad)


static func panel(parent: Node, rect: Rect2, opts: Dictionary = {}) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.z_index = int(opts.get("z", 0))
	p.add_theme_stylebox_override("panel",
		panel_box(opts.get("tint", Color(0.16, 0.11, 0.24, 0.94)), int(opts.get("margin", 16))))
	parent.add_child(p)
	return p


# ── 按钮 ───────────────────────────────────────────────────
## kind: "primary"（主行动，金）/ "plain"（次要）/ "danger"（退出）/ "action"（原版橙主行动）
## accent：给定时用它替换常态底色（地图卡片按领地类型上色）
static func style_button(btn: Button, kind: String = "primary", font_size: int = 22,
		accent: Color = Color(0, 0, 0, 0)) -> Button:
	var normal: Color
	var hover: Color
	var pressed: Color
	var disabled: Color
	var label_color: Color
	match kind:
		"plain":
			normal = Color(0.17, 0.12, 0.25, 0.94)
			hover = Color(0.28, 0.20, 0.40, 0.98)
			pressed = Color(0.12, 0.08, 0.18, 1.0)
			disabled = Color(0.14, 0.11, 0.19, 0.72)
			label_color = TEXT
		"danger":
			normal = Color(0.24, 0.11, 0.16, 0.94)
			hover = Color(0.42, 0.17, 0.20, 0.98)
			pressed = Color(0.18, 0.07, 0.11, 1.0)
			disabled = Color(0.16, 0.11, 0.14, 0.72)
			label_color = Color("#F5C9B4")
		"action":
			# 原版主行动橙（o1_menu「开始奥德赛」按钮取样 = rgb(254,189,0) = #FEBD00）
			normal = ACCENT_ORANGE
			hover = ACCENT_ORANGE.lightened(0.18)
			pressed = ACCENT_ORANGE_LO
			disabled = Color(0.42, 0.33, 0.16, 0.72)
			label_color = Color(0.20, 0.10, 0.02)
		_:
			normal = Color(0.29, 0.20, 0.42, 0.96)
			hover = Color(0.42, 0.29, 0.60, 1.0)
			pressed = Color(0.20, 0.13, 0.29, 1.0)
			disabled = Color(0.16, 0.12, 0.22, 0.72)
			label_color = GOLD_HI
	if accent.a > 0.0:
		normal = accent
		hover = accent.lightened(0.16)
		pressed = accent.darkened(0.18)
	button_skin(btn, normal, hover, pressed, disabled)
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", label_color)
	btn.add_theme_color_override("font_hover_color", Color("#FFFFFF"))
	btn.add_theme_color_override("font_pressed_color", GOLD)
	btn.add_theme_color_override("font_disabled_color", MUTED)
	btn.add_theme_color_override("font_outline_color", INK)
	btn.add_theme_constant_override("outline_size", 1)
	btn.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	btn.add_theme_constant_override("shadow_offset_x", 1)
	btn.add_theme_constant_override("shadow_offset_y", 2)
	if kind == "action":
		gold_text(btn)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return btn


## 造一个已配好样式的按钮并挂到父节点上。
static func button(parent: Node, text: String, rect: Rect2, kind: String = "primary",
		font_size: int = 22) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.custom_minimum_size = rect.size
	b.size = rect.size
	style_button(b, kind, font_size)
	parent.add_child(b)
	return b


# ── 文字 ───────────────────────────────────────────────────
## 标题/正文统一走这里：深色描边 + 投影，保证压在场景图上仍然清晰。
static func label(parent: Node, text: String, pos: Vector2, w: float, font_size: int,
		color: Color = TEXT, align: int = HORIZONTAL_ALIGNMENT_LEFT, outline: int = 3) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = Vector2(w, 0.0)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", INK)
	l.add_theme_constant_override("outline_size", mini(outline, 2) if font_size < 24 else outline)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


## 金色细分割线（用九宫格底图压成 2px 高，避免再引入新素材）。
static func divider(parent: Node, pos: Vector2, w: float, color: Color = GOLD,
		alpha: float = 0.55) -> ColorRect:
	var c := ColorRect.new()
	c.color = Color(color.r, color.g, color.b, alpha)
	c.position = pos
	c.size = Vector2(w, 2)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


## 单位立绘：直接取 frames 目录里的首帧贴图（只加载 1 张，不整个 SpriteFrames）。
## 找不到素材返回 null，调用方据此留空。
static func unit_portrait(parent: Node, unit_id: String, max_size: Vector2,
		pos: Vector2) -> TextureRect:
	var dir_path := "res://assets/units/%s/frames" % unit_id
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return null
	var files: Array[String] = []
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.get_extension().to_lower() == "png":
			files.append(file_name)
		file_name = dir.get_next()
	dir.list_dir_end()
	if files.is_empty():
		return null
	files.sort()
	var t := tex(dir_path + "/" + files[0])
	if t == null:
		return null
	var scale_f := minf(
		minf(max_size.x / maxf(1.0, t.get_width()), max_size.y / maxf(1.0, t.get_height())), 1.5)
	var tr := TextureRect.new()
	tr.texture = t
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.size = t.get_size() * scale_f
	tr.position = pos + Vector2((max_size.x - tr.size.x) * 0.5, max_size.y - tr.size.y)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tr)
	return tr


## 椭圆形柔化投影：径向渐变贴图压扁，给站立单位一个落地的落脚点。
static func ground_shadow(parent: Node, center_x: float, y: float, w: float = 76.0,
		h: float = 16.0) -> TextureRect:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	g.colors = PackedColorArray([
		Color(0.02, 0.01, 0.04, 0.55),
		Color(0.02, 0.01, 0.04, 0.32),
		Color(0.02, 0.01, 0.04, 0.0),
	])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 64
	gt.height = 16
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	var tr := TextureRect.new()
	tr.texture = gt
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.position = Vector2(center_x - w * 0.5, y - h * 0.5)
	tr.size = Vector2(w, h)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tr)
	return tr


# ════════════════════════════════════════════════════════════════
# 第二阶段：原版 UI 视觉还原（见 docs/ui-restore.md）
#
# 上一轮只用了 Background/InputFieldBackground/LabelBackground 三张灰白九宫格，
# 界面观感与原版差距大。这一轮补上三类素材：
#   1. raw/apk/unpacked/textures 里 Unity 原生小九宫格（window/button/Headers/box，
#      圆角 3~5px，原版按钮与面板就是它们切出来的）→ 复制为 assets/ui/ui_*.png；
#   2. 功能图集的 sprite（连通域实测 rect）：联赛四层横幅、表格头、派系徽章、
#      攻城城堡插图、成就圆形徽章 —— 全部走 AtlasTexture 裁切，不改原图；
#   3. 原版色板（从 Ruffle 跑原版 SWF 的截图取样）：紫罗兰底 / 橙色主行动。
#
# 全部为**新增** API，不改动上一轮函数的语义（main_menu 仍用旧函数，视觉不变）。
# ════════════════════════════════════════════════════════════════

## ── 原版色板（tmp/shots/orig/o1_menu.png、o4_town.png 取样）──────────
const ROYAL_BG := Color("#37165A")          # 紫罗兰底
const ROYAL_DEEP := Color("#241038")        # 更深一档（底栏/遮罩）
const ROYAL_PANEL := Color(0.215, 0.125, 0.325, 0.93)
const ROYAL_PLATE := Color(0.470, 0.365, 0.635, 0.97)   # 原版按钮紫
const ROYAL_PLATE_HI := Color(0.610, 0.500, 0.780, 1.0)
const ROYAL_PLATE_LO := Color(0.330, 0.240, 0.455, 1.0)
const ACCENT_ORANGE := Color("#FEBD00")     # 原版主行动按钮橙
const ACCENT_ORANGE_LO := Color("#D99200")
const ROYAL_GOLD := Color("#FFD24A")
const ROYAL_TEXT := Color("#FFFFFF")

## ── Unity 原生小九宫格（原版按钮/窗口底）────────────────────────
const UI_WINDOW := UI_DIR + "ui_window.png"        # 17×27 深灰圆角窗
const UI_PLATE := UI_DIR + "ui_button.png"         # 12×12 按钮常态
const UI_PLATE_HOVER := UI_DIR + "ui_button_hover.png"
const UI_PLATE_ON := UI_DIR + "ui_button_on.png"
const UI_HEADER := UI_DIR + "ui_header.png"        # 62×64 渐变标题条
const UI_BOXDARK := UI_DIR + "ui_box.png"          # 12×12 纯黑圆角
const UI_CHECK := UI_DIR + "ui_check.png"

## ── 功能图集文件名 ────────────────────────────────────────────
const ATLAS_GENERIC := "GenericWindowAtlas"
const ATLAS_QUEST := "QuestAtlas"
const ATLAS_SIEGE := "SiegeAtlas"
const ATLAS_ACH := "AchievementsAtlas"
const ATLAS_MENU := "MainMenuAtlas"

## 联赛四层横幅（GenericWindowAtlas）
const BANNER_RECT := {
	"village": Rect2(898, 774, 374, 72),
	"city": Rect2(888, 699, 346, 72),
	"capital": Rect2(520, 827, 374, 72),
	"king": Rect2(1276, 774, 364, 72),
}
## 通用表格条（GenericWindowAtlas）：表头 960×55、数据行 910×60
const RECT_TABLE_HEAD := Rect2(912, 849, 960, 55)
const RECT_TABLE_ROW := Rect2(0, 902, 910, 60)
## 交叉剑盾徽章（联赛 emblem）
const RECT_LEAGUE_CREST := Rect2(323, 692, 194, 208)
## 派系徽章（QuestAtlas，金色一组；y+625 是同款紫色）
const FACTION_RECT := {
	"royal": Rect2(362, 152, 253, 120),
	"golden": Rect2(628, 180, 196, 167),
	"blade": Rect2(655, 477, 107, 115),
	"shadow": Rect2(877, 616, 112, 111),
}
## 攻城城堡插图（SiegeAtlas）：village 紫城墙 / town 紫尖塔 / city 红城墙 / capital 金尖塔
const CASTLE_RECT := {
	"village": Rect2(403, 235, 167, 138),
	"town": Rect2(235, 201, 167, 155),
	"city": Rect2(403, 374, 167, 138),
	"capital": Rect2(235, 357, 167, 155),
	"_rubble_red": Rect2(739, 387, 167, 125),
	"_ram_gold": Rect2(571, 264, 151, 122),
	"_wall_tex": Rect2(0, 278, 234, 234),
}
## 成就圆形徽章 124×124（AchievementsAtlas 连通域实测 61 个）
const ACH_BADGES := [
	Vector2i(252, 17), Vector2i(378, 17), Vector2i(504, 17), Vector2i(630, 17),
	Vector2i(756, 17), Vector2i(882, 17), Vector2i(1008, 17), Vector2i(0, 71),
	Vector2i(126, 71), Vector2i(252, 143), Vector2i(378, 143), Vector2i(504, 143),
	Vector2i(630, 143), Vector2i(756, 143), Vector2i(882, 143), Vector2i(1008, 143),
	Vector2i(136, 269), Vector2i(262, 269), Vector2i(388, 269), Vector2i(514, 269),
	Vector2i(640, 269), Vector2i(766, 269), Vector2i(892, 269), Vector2i(136, 395),
	Vector2i(262, 395), Vector2i(388, 395), Vector2i(514, 395), Vector2i(640, 395),
	Vector2i(766, 395), Vector2i(892, 395), Vector2i(136, 521), Vector2i(262, 521),
	Vector2i(388, 521), Vector2i(514, 521), Vector2i(640, 521), Vector2i(766, 521),
	Vector2i(892, 521), Vector2i(136, 647), Vector2i(262, 647), Vector2i(388, 647),
	Vector2i(514, 647), Vector2i(640, 647), Vector2i(766, 647), Vector2i(892, 647),
	Vector2i(136, 773), Vector2i(262, 773), Vector2i(388, 773), Vector2i(514, 773),
	Vector2i(640, 773), Vector2i(766, 773), Vector2i(892, 773), Vector2i(136, 899),
	Vector2i(262, 899), Vector2i(388, 899), Vector2i(514, 899), Vector2i(640, 899),
	Vector2i(766, 899), Vector2i(892, 899), Vector2i(1018, 651), Vector2i(1018, 773),
	Vector2i(1018, 899),
]


# ── 图集 sprite ───────────────────────────────────────────────
## 取某个功能图集里的一块（AtlasTexture，不改原图）。
static func atlas_sprite(atlas_name: String, rect: Rect2) -> AtlasTexture:
	return region(UI_DIR + atlas_name + ".png", rect)


## 往 parent 上贴一个图集 sprite；dest 为屏幕矩形，等比居中缩放（不拉伸变形）。
static func sprite(parent: Node, atlas_name: String, rect: Rect2, dest: Rect2,
		tint: Color = Color.WHITE, z: int = 0) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = atlas_sprite(atlas_name, rect)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.position = dest.position
	tr.size = dest.size
	tr.modulate = tint
	tr.z_index = z
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tr)
	return tr


## 联赛横幅（village/city/capital/king），保持原图宽高比缩放。
static func league_banner(parent: Node, league_id: String, center: Vector2,
		max_w: float, z: int = 2) -> TextureRect:
	var fallback := "village"
	var key := league_id if BANNER_RECT.has(league_id) else fallback
	var r: Rect2 = BANNER_RECT[key]
	var w := minf(max_w, r.size.x * 1.35)
	var h := w * r.size.y / r.size.x
	return sprite(parent, ATLAS_GENERIC, r,
		Rect2(center - Vector2(w * 0.5, h * 0.5), Vector2(w, h)), Color.WHITE, z)


static func faction_badge(parent: Node, faction: String, dest: Rect2,
		tint: Color = Color.WHITE, z: int = 2) -> TextureRect:
	var key := faction if FACTION_RECT.has(faction) else "royal"
	return sprite(parent, ATLAS_QUEST, FACTION_RECT[key], dest, tint, z)


static func castle_icon(parent: Node, kind: String, dest: Rect2,
		tint: Color = Color.WHITE, z: int = 1) -> TextureRect:
	var key := kind.to_lower() if CASTLE_RECT.has(kind.to_lower()) else "village"
	return sprite(parent, ATLAS_SIEGE, CASTLE_RECT[key], dest, tint, z)


## 成就徽章（按成就序号取图，序号取模不越界）
static func ach_badge(index: int) -> AtlasTexture:
	var i := absi(index) % ACH_BADGES.size()
	var p: Vector2i = ACH_BADGES[i]
	return atlas_sprite(ATLAS_ACH, Rect2(Vector2(p), Vector2(124, 124)))


# ── 九宫格（Unity 原生小图） ─────────────────────────────────
## 深色圆角窗（面板/背板）。圆角 5px → margin 6。
static func window_box(tint: Color = ROYAL_PANEL, margin: int = 7,
		pad: int = 16) -> StyleBoxTexture:
	var sb := nine_box(UI_WINDOW, margin, tint, pad)
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


## 紫色按钮底板（原版按钮形态）。圆角 3px → margin 4。
static func plate_box(tint: Color, margin: int = 5, pad: int = 16) -> StyleBoxTexture:
	var sb := nine_box(UI_PLATE, margin, tint, pad)
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


## 纯白圆角底（InputFieldBackground 255 白）：tint 后得到**明亮**色块，
## 用于主行动按钮/进度条底 —— window/button 贴图是灰底，正片叠底会把橙压暗。
static func solid_box(tint: Color, margin: int = 9, pad: int = 16) -> StyleBoxTexture:
	var sb := nine_box(UI_DIR + "InputFieldBackground.png", margin, tint, pad)
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


## 渐变标题条（Headers 62×64 有纵向渐变，横向拉伸 + margin 12）。
static func header_box(tint: Color, margin: int = 14) -> StyleBoxTexture:
	var sb := nine_box(UI_HEADER, margin, tint, 18)
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


## 纯黑圆角投影底（比 ColorRect 更贴原版，边角柔和）。
static func shadow_box(tint: Color = Color(0, 0, 0, 0.55), margin: int = 5,
		pad: int = 6) -> StyleBoxTexture:
	return nine_box(UI_BOXDARK, margin, tint, pad)


# ── 页面骨架（6 个界面共用的三段式） ─────────────────────────
## 顶部标题栏：渐变条 + 标题 + 副标题 + 左侧强调块。
## 返回 Panel（其下挂 Labels，名称 Title/Subtitle 便于测试与截图脚本定位）。
static func header_bar(parent: Node, title: String, subtitle: String = "",
		accent: Color = Color("#B23A48"), height: float = 64.0) -> Panel:
	var p := Panel.new()
	p.name = "HeaderBar"
	p.position = Vector2(0, 0)
	p.size = Vector2(VW, height)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.z_index = 5
	p.add_theme_stylebox_override("panel", surface(accent.darkened(0.25), accent.lightened(0.14), 0))
	parent.add_child(p)

	var t := label(p, title, Vector2(28, 2), 760.0, 27, ROYAL_TEXT,
		HORIZONTAL_ALIGNMENT_LEFT, 4)
	t.name = "Title"
	t.z_index = 6
	var sub := label(p, subtitle, Vector2(30, height - 24), 1100.0, 14,
		Color("#ffedcf"), HORIZONTAL_ALIGNMENT_LEFT, 1)
	sub.name = "Subtitle"
	sub.z_index = 6
	return p


## 资源/数值块：暗底板 + 左侧色条 + 文本，返回 Label（文本可直接改）。
static func stat_chip(parent: Node, rect: Rect2, text: String, accent: Color,
		font_size: int = 18, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.z_index = 3
	p.add_theme_stylebox_override("panel",
		window_box(Color(0.16, 0.09, 0.25, 0.92), 7, 12))
	parent.add_child(p)

	var strip := ColorRect.new()
	strip.color = accent
	strip.position = Vector2(0, 6)
	strip.size = Vector2(4, rect.size.y - 12)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.z_index = 4
	p.add_child(strip)

	var l := label(p, text, Vector2(14, 0), rect.size.x - 20, font_size,
		Color(1, 0.97, 0.92), align, 3)
	l.size = Vector2(rect.size.x - 20, rect.size.y)
	l.z_index = 4
	return l


## 细进度条：底槽 + 填充（ratio 0..1）。
static func progress(parent: Node, rect: Rect2, ratio: float, fill: Color,
		track: Color = Color(0.10, 0.06, 0.16, 0.85), z: int = 4) -> ColorRect:
	var bg := ColorRect.new()
	bg.color = track
	bg.position = rect.position
	bg.size = rect.size
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.z_index = z
	parent.add_child(bg)
	var f := ColorRect.new()
	f.color = fill
	var w := clampf(ratio, 0.0, 1.0) * rect.size.x
	f.position = rect.position + Vector2(1, 1)
	f.size = Vector2(maxf(0.0, w - 2), rect.size.y - 2)
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	f.z_index = z + 1
	parent.add_child(f)
	return f


## 表格表头：暗底圆角条 + 左侧金色竖条 + 列标题（比拉伸原版 960×55 条带更清晰）。
## cols: [{text, x, w, align}]
static func table_head(parent: Node, rect: Rect2, cols: Array,
		accent: Color = ROYAL_GOLD) -> Panel:
	var p := Panel.new()
	p.name = "TableHead"
	p.position = rect.position
	p.size = rect.size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.z_index = 2
	p.add_theme_stylebox_override("panel",
		nine_box(UI_BOXDARK, 5, Color(0.12, 0.06, 0.19, 0.86), 10))
	parent.add_child(p)
	var strip := ColorRect.new()
	strip.color = Color(accent.r, accent.g, accent.b, 0.75)
	strip.position = Vector2(6, 5)
	strip.size = Vector2(3, rect.size.y - 10)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.z_index = 3
	p.add_child(strip)
	for c in cols:
		var col: Dictionary = c
		var l := label(p, String(col.get("text", "")),
			Vector2(float(col.get("x", 0)), 0),
			float(col.get("w", 100)), 14, Color(0.99, 0.94, 0.80),
			int(col.get("align", HORIZONTAL_ALIGNMENT_LEFT)), 2)
		l.size = Vector2(float(col.get("w", 100)), rect.size.y)
		l.z_index = 4
	return p


## 小节标题：左侧金色菱形 + 文本 + 右侧细线（面板内的信息分组）。
static func section_title(parent: Node, text: String, pos: Vector2, w: float,
		color: Color = ROYAL_GOLD) -> Label:
	var dot := ColorRect.new()
	dot.color = color
	dot.position = pos + Vector2(0, 9)
	dot.size = Vector2(6, 6)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(dot)
	var l := label(parent, text, pos + Vector2(14, 0), w - 14.0, 17, color,
		HORIZONTAL_ALIGNMENT_LEFT, 3)
	l.z_index = 4
	return l


## 圆形勋章（成就图集徽章，可换色）——联赛/成就共用的"段位徽记"。
static func medal(parent: Node, dest: Rect2, index: int = 0,
		tint: Color = Color.WHITE, z: int = 3) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = ach_badge(index)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.position = dest.position
	tr.size = dest.size
	tr.modulate = tint
	tr.z_index = z
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tr)
	return tr


## 一行数据底：原版 910×60 条带横向拉伸，可按状态上色。
static func row_back(parent: Node, rect: Rect2, tint: Color) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.z_index = 1
	p.add_theme_stylebox_override("panel",
		nine_box(UI_PLATE, 5, tint, 8))
	parent.add_child(p)
	return p


## 原版风格按钮：紫底 + 白字；primary 用橙色主行动。
## kind: "royal"（紫，原版常规）/ "primary"（橙，主行动）/ "ghost"（透明小按钮）
static func royal_button(parent: Node, text: String, rect: Rect2,
		kind: String = "royal", font_size: int = 20) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.custom_minimum_size = rect.size
	b.size = rect.size
	var normal: Color
	var hover: Color
	var pressed: Color
	var disabled: Color
	var fg: Color
	match kind:
		"primary":
			normal = ACCENT_ORANGE
			hover = ACCENT_ORANGE.lightened(0.16)
			pressed = ACCENT_ORANGE_LO
			disabled = Color(0.35, 0.28, 0.18, 0.7)
			fg = Color(0.20, 0.10, 0.02)
		"ghost":
			normal = Color(0.20, 0.12, 0.31, 0.55)
			hover = Color(0.32, 0.22, 0.46, 0.75)
			pressed = Color(0.16, 0.10, 0.25, 0.85)
			disabled = Color(0.16, 0.12, 0.22, 0.4)
			fg = Color(0.92, 0.89, 0.96)
		_:
			normal = ROYAL_PLATE
			hover = ROYAL_PLATE_HI
			pressed = ROYAL_PLATE_LO
			disabled = Color(0.24, 0.19, 0.32, 0.62)
			fg = ROYAL_TEXT
	button_skin(b, normal, hover, pressed, disabled)
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", Color("#FFFFFF"))
	b.add_theme_color_override("font_pressed_color", Color("#FFF2C8"))
	b.add_theme_color_override("font_disabled_color", Color(0.72, 0.68, 0.78, 0.75))
	b.add_theme_color_override("font_outline_color", Color(0.09, 0.04, 0.14, 0.85))
	b.add_theme_constant_override("outline_size", 1)
	b.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	b.add_theme_constant_override("shadow_offset_x", 1)
	b.add_theme_constant_override("shadow_offset_y", 1)
	if kind == "primary":
		gold_text(b)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	parent.add_child(b)
	return b


## 底部状态条：深色窗 + 左侧提示文本，返回 Label（文本可直接改）。
static func status_bar(parent: Node, text: String, rect: Rect2 = Rect2(0, VH - 56, VW, 56)) -> Label:
	var p := Panel.new()
	p.name = "StatusBar"
	p.position = rect.position
	p.size = rect.size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.z_index = 4
	p.add_theme_stylebox_override("panel", window_box(Color(0.13, 0.07, 0.21, 0.90), 7, 14))
	parent.add_child(p)
	var l := label(p, text, Vector2(20, 0), rect.size.x - 40, 16,
		Color(0.96, 0.93, 0.99), HORIZONTAL_ALIGNMENT_LEFT, 2)
	l.size = Vector2(rect.size.x - 40, rect.size.y)
	l.z_index = 5
	return l


# ════════════════════════════════════════════════════════════════
# 第三阶段：全图集 sprite 表 + SmallAvatars 头像（docs/ui-atlas-detail.md）
#
# data/ui_sprites.json 是 35 张图集、1166 个 sprite 的 rect 表，由
# tmp/atlas_detail/build_ui_sprites.py 从 APK 的 UIAtlas MonoBehaviour 序列化直读
# （不是连通域估算，也不是手摆）。这里只做查询与贴图，不内置任何 rect。
#
# 两张表的分工：
#   AVATAR_BY_UNIT   —— units.json 的 42 个职业 id → SmallAvatarsAtlas 的
#                       ui_classadv_char_* 头像（命名规则 normal/unique/premium × t{tier} × {k,a,t,w,m} × 短名）
#   CLASS_ICON_BY_UNIT —— 职业 id → GenericWindowAtlas 的 uui_classicons_small_* 白色剪影（27 个）
# 查不到时一律返回 "" / null，界面回退到原有表现（不猜、不编图）。
# ════════════════════════════════════════════════════════════════

const UI_SPRITES_PATH := "res://data/ui_sprites.json"
const ATLAS_AVATAR := "SmallAvatarsAtlas"
const ATLAS_ICON := "GenericWindowAtlas"

## 图集 → {sprite 名: [x, y, w, h]}。JSON 只读一次，之后走内存。
static var _sprite_db: Dictionary = {}
static var _sprite_db_loaded := false


static func sprite_db() -> Dictionary:
	if _sprite_db_loaded:
		return _sprite_db
	_sprite_db_loaded = true
	if not FileAccess.file_exists(UI_SPRITES_PATH):
		push_warning("[KloUi] 缺少 %s（由 tmp/atlas_detail/build_ui_sprites.py 生成）" % UI_SPRITES_PATH)
		return _sprite_db
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(UI_SPRITES_PATH))
	if parsed is Dictionary:
		_sprite_db = parsed
	return _sprite_db


## 图集里有没有这张 sprite（图集名不带路径与 .png）。
static func has_sprite(atlas: String, sprite: String) -> bool:
	var db := sprite_db()
	var entry: Variant = db.get(atlas, null)
	if not (entry is Dictionary):
		return false
	var sp: Variant = (entry as Dictionary).get("sprites", null)
	if not (sp is Dictionary):
		return false
	return (sp as Dictionary).has(sprite)


## sprite rect（[x, y, w, h]，图集左上角原点）；没有则 []。
static func sprite_rect(atlas: String, sprite: String) -> Array:
	var db := sprite_db()
	var entry: Variant = db.get(atlas, null)
	if not (entry is Dictionary):
		return []
	var sp: Variant = (entry as Dictionary).get("sprites", null)
	if not (sp is Dictionary):
		return []
	var r: Variant = (sp as Dictionary).get(sprite, null)
	if r is Array and (r as Array).size() == 4:
		return r
	return []


## 通用查询：图集名 + sprite 名 → AtlasTexture（不改原图）。
## 用法：UI.sprite_from("QuestAtlas", "ui_quest_questinfo_info_timereq_icon")
static func sprite_from(atlas: String, sprite: String) -> AtlasTexture:
	var r := sprite_rect(atlas, sprite)
	if r.size() != 4:
		return null
	return region(UI_DIR + atlas + ".png",
		Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])))


## 不知道在哪张图集时按名全库查（先查 hint 图集，再线性扫 35 张）。
static func sprite_named(sprite: String, atlas_hint: String = "") -> AtlasTexture:
	if atlas_hint != "" and has_sprite(atlas_hint, sprite):
		return sprite_from(atlas_hint, sprite)
	for atlas: String in sprite_db().keys():
		if atlas.begins_with("_"):
			continue
		if has_sprite(atlas, sprite):
			return sprite_from(atlas, sprite)
	return null


## 图集里所有 sprite 名（needle 非空时按子串过滤），已排序。
static func sprite_names(atlas: String, needle: String = "") -> PackedStringArray:
	var out: PackedStringArray = []
	var entry: Variant = sprite_db().get(atlas, null)
	if not (entry is Dictionary):
		return out
	var sp: Variant = (entry as Dictionary).get("sprites", null)
	if not (sp is Dictionary):
		return out
	for n: String in (sp as Dictionary).keys():
		if needle == "" or n.contains(needle):
			out.append(n)
	out.sort()
	return out


# ── 单位 → SmallAvatars 头像 ───────────────────────────────────────
## 42 个职业 id 的精确对应（依据 sprite 命名规则 normal|unique|premium_t{tier}_{k,a,t,w,m}_{短名}
## 与 units.json 的 unitCategory/tier 对齐；短名见 docs/ui-atlas-detail.md §3）。
const AVATAR_BY_UNIT := {
	"knight": "ui_classadv_char_normal_t1_k_knight",
	"royal_knight": "ui_classadv_char_normal_t2_k_templar",
	"kurestal_knight": "ui_classadv_char_normal_t3_k_kknight",
	"warrior": "ui_classadv_char_normal_t1_w_warr",
	"lancer": "ui_classadv_char_normal_t2_w_lancer",
	"spearman": "ui_classadv_char_normal_t2_w_spearman",
	"gladiator": "ui_classadv_char_normal_t3_w_gladiator",
	"berserker": "ui_classadv_char_normal_t3_w_berserker",
	"thief": "ui_classadv_char_normal_t2_t_thief",
	"assassin": "ui_classadv_char_normal_t3_t_assassin",
	"magician": "ui_classadv_char_normal_t1_m_mage",
	"wizard": "ui_classadv_char_normal_t2_m_wiz",
	"cleric": "ui_classadv_char_normal_t2_m_cleric",
	"kurestal_maiden": "ui_classadv_char_normal_t3_m_kmaiden",
	"bishop": "ui_classadv_char_normal_t3_m_bishop",
	"archer": "ui_classadv_char_normal_t1_a_archer",
	"hunter": "ui_classadv_char_normal_t2_a_hunter",
	"ranger": "ui_classadv_char_normal_t2_a_ranger",
	"sniper": "ui_classadv_char_normal_t3_a_sniper",
	"sentinel": "ui_classadv_char_normal_t3_a_sentinel",
	"uhunter": "ui_classadv_char_unique_t2_a_hunter",
	"uranger": "ui_classadv_char_unique_t2_a_ranger",
	"usniper": "ui_classadv_char_unique_t3_a_sniper",
	"usentinel": "ui_classadv_char_unique_t3_a_sentinel",
	"ucrusader": "ui_classadv_char_unique_t2_k_crus",
	"ulancer": "ui_classadv_char_unique_t2_w_lancer",
	"uspearman": "ui_classadv_char_unique_t2_w_spearman",
	"ugladiator": "ui_classadv_char_unique_t3_w_gladiator",
	"uberserker": "ui_classadv_char_unique_t3_w_berserker",
	"uthief": "ui_classadv_char_unique_t2_t_thief",
	"uassassin": "ui_classadv_char_unique_t3_t_assassin",
	"ukurestal_maiden": "ui_classadv_char_unique_t3_m_kmaiden",
	"ubishop": "ui_classadv_char_unique_t3_m_bishop",
	"battle_mage": "ui_classadv_char_premium_t3_m_battleshaman",
	"champion": "ui_classadv_char_premium_t3_k_champion",
	"javelineer": "ui_classadv_char_premium_t3_a_javelineer",
	"royal_guard": "ui_classadv_char_premium_t3_k_royalguard",
	"abyss_knight": "ui_classadv_char_premium_p_obsknight",
	"archmage": "ui_classadv_char_premium_p_archmage",
	"dragoon": "ui_classadv_char_premium_p_dragoon",
	"nightshade": "ui_classadv_char_premium_p_nightshade",
	"windwalker": "ui_classadv_char_premium_p_windwalker",
	"phantom": "ui_classadv_char_premium_t3_t_phantom",
	"android_guy": "ui_classadv_char_unq_android",
	# 原版没有专属头像的 3 个 U 系：回退到同阶同类别（文档里标注为兜底，不当作还原）
	"uenchantress": "ui_classadv_char_unique_t2_m_cleric",
	"upriest": "ui_classadv_char_unique_t2_m_cleric",
	"uhero": "ui_classadv_char_unique_t3_w_berserker",
}

## 招募候选用的 class_key（knight/archer/warrior/magi/thief）→ 头像职业 id
const CLASS_KEY_UNIT := {
	"knight": "knight", "archer": "archer", "warrior": "warrior",
	"magi": "magician", "mage": "magician", "thief": "thief",
}

## 27 个职业剪影（GenericWindowAtlas.uui_classicons_small_*）：职业 id → 后缀
const CLASS_ICON_BY_UNIT := {
	"knight": "t1_k_knight", "royal_knight": "t2_k_templar", "kurestal_knight": "t3_k_paladin",
	"archer": "t1_a_archer", "hunter": "t2_a_hunter", "ranger": "t2_a_ranger",
	"sniper": "t3_a_sniper", "sentinel": "t3_a_sentinel",
	"thief": "t2_t_thief", "assassin": "t3_t_assassin",
	"warrior": "t1_w_warr", "lancer": "t2_w_lancer", "spearman": "t2_w_spearman",
	"gladiator": "t3_w_gladiator", "berserker": "t3_w_berserker",
	"magician": "t1_m_mage", "wizard": "t2_m_wiz", "cleric": "t2_m_cleric",
	"kurestal_maiden": "t3_m_sage", "bishop": "t3_m_bishop",
	"archmage": "p_archmage", "dragoon": "p_dragoon", "nightshade": "p_nightshade",
	"abyss_knight": "p_obsknight", "windwalker": "p_windwalker",
	"android_guy": "s_android",
}


## 单位 id → 头像 sprite 名。
## idle=true 取 icons_idle_* 变体 —— 注意那是**白色剪影图标**（不是站立立绘），
## 只在需要单色小图标的场合用；界面展示一律用默认的彩色大头像。
static func avatar_name(unit_id: String, idle: bool = false) -> String:
	var key := unit_id.strip_edges().to_lower()
	var nm := String(AVATAR_BY_UNIT.get(key, ""))
	if nm.is_empty():
		nm = String(AVATAR_BY_UNIT.get(String(CLASS_KEY_UNIT.get(key, "")), ""))
	if nm.is_empty():
		return ""
	if idle:
		var alt := nm.replace("ui_classadv_char_normal_", "ui_classadv_char_icons_idle_")
		if alt != nm and has_sprite(ATLAS_AVATAR, alt):
			return alt
	return nm


static func avatar_tex(unit_id: String, idle: bool = false) -> Texture2D:
	var nm := avatar_name(unit_id, idle)
	if nm.is_empty():
		return null
	return sprite_from(ATLAS_AVATAR, nm)


## 头像控件：dest 内等比居中（不拉伸），查不到返回 null（调用方保留原表现）。
## opts: tint / z / modulate / keep_aspect
static func avatar(parent: Node, unit_id: String, dest: Rect2,
		opts: Dictionary = {}) -> TextureRect:
	var t := avatar_tex(unit_id, bool(opts.get("idle", false)))
	if t == null:
		return null
	var tr := TextureRect.new()
	tr.name = "Avatar"
	tr.texture = t
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.position = dest.position
	tr.size = dest.size
	tr.modulate = opts.get("tint", Color.WHITE)
	tr.z_index = int(opts.get("z", 1))
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tr)
	return tr


## 职业小图标（27 个白色剪影，GenericWindowAtlas）。
static func class_icon_tex(unit_id: String) -> Texture2D:
	var key := unit_id.strip_edges().to_lower()
	key = String(CLASS_KEY_UNIT.get(key, key))
	var suffix := String(CLASS_ICON_BY_UNIT.get(key, ""))
	if suffix.is_empty():
		return null
	return sprite_from(ATLAS_ICON, "uui_classicons_small_" + suffix)


## 11 项面板加成图标（GenericWindowAtlas.ui_classadv_params_*）。
## key 与 classdb 的字段同名：atk_phys / def_phys / atk_magic / def_magic / health /
## kb_pow / kb_resist / speed_move / speed_attack / crit_dmg / crit_chance
static func param_icon_tex(key: String) -> Texture2D:
	if key.is_empty():
		return null
	return sprite_from(ATLAS_ICON, "ui_classadv_params_" + key)


# ════════════════════════════════════════════════════════════════
# 第四阶段：启动页 / 主菜单 / 制作组页（docs/menu-save.md）
#
# 原版这三个界面几乎全部由 MainMenuAtlas 的贴图拼成，且贴图上**自带英文文案**
# （START GAME / CREDITS / NEW GAME / CLOSE …）。本节的 plate_button 用
# 「原版贴图打底 + 透明按钮压中文文案」的方式，既保留原版美术又保持中文 UI。
#
# 图集与 sprite 名都来自 data/ui_sprites.json（APK 序列化直读），不手填坐标。
# ════════════════════════════════════════════════════════════════

const ATLAS_MM := "MainMenuAtlas"
const ATLAS_MM_POINT := "MainMenuPointAtlas"
const ATLAS_INIT := "InitAtlas"
const ATLAS_CREDIT := "CreditAtlas"
const ATLAS_CREDIT_POINT := "CreditPointAtlas"

## 主菜单/启动页/制作组页用到的 sprite 名（存在性由 ui_sprites.json 保证）
const SPR_MM_BG := "ui_mainmenu_bg"
const SPR_MM_LOGO := "ui_mainmenu_logo"
const SPR_MM_START := "ui_mainmenu_startbtn"
const SPR_MM_CREDITS := "ui_mainmenu_creditsbtn"
const SPR_MM_SLOTTAB := "ui_mainmenu_slottab"
const SPR_MM_SLOT_NEW := "ui_mainmenu_slot_new"
const SPR_MM_SLOT_SAVE := "ui_mainmenu_slot_save"
const SPR_MM_SLOTTAB_CLOSE := "ui_mainmenu_slottab_close"
const SPR_MM_BGM_ON := "ui_mainmenu_sound_bgm_on"
const SPR_MM_BGM_OFF := "ui_mainmenu_sound_bgm_off"
const SPR_MM_SFX_ON := "ui_mainmenu_sound_sfx_on"
const SPR_MM_SFX_OFF := "ui_mainmenu_sound_sfx_off"
const SPR_MM_FB := "ui_mainmenu_socmed_fb"
const SPR_MM_TW := "ui_mainmenu_socmed_tw"
const SPR_NOISE_PURPLE := "purple_noise_tile"
const SPR_NOISE_LIGHT := "light_purple_background_tiled"
const SPR_CREDITS_LOGO := "ui_credits_logo"
const SPR_CREDITS_BG := "ui_credits_bg_withNoise"
const SPR_CREDITS_WEB := "ui_credits_social_button_web"
const SPR_CREDITS_TW := "ui_credits_social_button_twitter"
const SPR_CREDITS_FB := "ui_credits_social_button_facebook"
const SPR_CREDITS_BAR := "ui_credits_purple_bar"
const SPR_CREDITS_DIVIDER := "ui_credits_divider"

## InitAtlas 的 Kurechii 标识（连通域实测：0,94,516,301；图集内自带不透明白底）
const RECT_KURECHII := Rect2(0, 94, 516, 301)
## 版权行（原版启动页/主菜单底栏原文，逐字照抄）
const COPYRIGHT_LINE := "COPYRIGHT© 2013 KURECHII STUDIO. ALL RIGHTS RESERVED."
## 原版版本号（启动页右下角）
const ORIGINAL_VERSION := "V 1.33"


## 图集 sprite 贴图控件（按 ui_sprites.json 的 rect 取，等比居中）。
static func pic(parent: Node, atlas: String, sprite: String, dest: Rect2,
		tint: Color = Color.WHITE, z: int = 0) -> TextureRect:
	var tex := sprite_from(atlas, sprite)
	if tex == null:
		push_warning("[KloUi] sprite 缺失: %s/%s" % [atlas, sprite])
		return null
	var tr := TextureRect.new()
	tr.name = sprite
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.position = dest.position
	tr.size = dest.size
	tr.modulate = tint
	tr.z_index = z
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tr)
	return tr


## 平铺底图（MainMenuPointAtlas 的紫色噪点瓦片，原版启动页底纹）。
static func tiled(parent: Node, atlas: String, sprite: String, rect: Rect2,
		tint: Color = Color.WHITE, z: int = -30) -> TextureRect:
	var tex := sprite_from(atlas, sprite)
	if tex == null:
		return null
	var tr := TextureRect.new()
	tr.name = sprite
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_TILE
	tr.position = rect.position
	tr.size = rect.size
	tr.modulate = tint
	tr.z_index = z
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tr)
	return tr


## 原版贴图按钮：底层是图集里的原版按钮美术（自带英文），中文文案用子 Label 画在贴图**之上**。
## 贴图与文字都是按钮的子节点（贴图先加 → 在下），所以按钮能随父级层级/移动一起走。
## 贴图缺失时退回 KloUi 的九宫格按钮，保证不出现空按钮。
## 注意：原版贴图上通常自带英文（START GAME / CREDITS / NEW GAME），
## 只有 text 为空（纯贴图点击区）或中文不压英文时才用它 —— 主行动按钮改用 style_button("action")。
static func plate_button(parent: Node, text: String, rect: Rect2, atlas: String,
		sprite: String, font_size: int = 24, font_color: Color = ROYAL_TEXT) -> Button:
	var tex := sprite_from(atlas, sprite)
	var b := Button.new()
	b.position = rect.position
	b.size = rect.size
	b.custom_minimum_size = rect.size
	b.text = ""
	if tex != null:
		var plate := TextureRect.new()
		plate.name = "Plate"
		plate.texture = tex
		plate.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		plate.stretch_mode = TextureRect.STRETCH_SCALE
		plate.position = Vector2.ZERO
		plate.size = rect.size
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(plate)
		var empty := StyleBoxEmpty.new()
		for st in ["normal", "hover", "pressed", "disabled"]:
			b.add_theme_stylebox_override(st, empty)
		b.add_theme_stylebox_override("focus", focus_box())
		b.mouse_entered.connect(func() -> void: plate.modulate = Color(1.16, 1.16, 1.16))
		b.mouse_exited.connect(func() -> void: plate.modulate = Color.WHITE)
		b.button_down.connect(func() -> void: plate.modulate = Color(0.84, 0.84, 0.84))
		b.button_up.connect(func() -> void: plate.modulate = Color.WHITE)
	else:
		style_button(b, "primary", font_size)
		b.text = text
	if tex != null and text != "":
		var lbl := Label.new()
		lbl.name = "Text"
		lbl.text = text
		lbl.position = Vector2.ZERO
		lbl.size = rect.size
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.add_theme_font_size_override("font_size", font_size)
		lbl.add_theme_color_override("font_color", font_color)
		lbl.add_theme_color_override("font_outline_color", Color(0.12, 0.05, 0.20, 0.9))
		lbl.add_theme_constant_override("outline_size", 4)
		b.add_child(lbl)
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", font_color)
	b.add_theme_color_override("font_hover_color", Color("#FFFFFF"))
	b.add_theme_color_override("font_pressed_color", Color("#FFF2C8"))
	b.add_theme_color_override("font_disabled_color", Color(0.72, 0.68, 0.78, 0.75))
	b.add_theme_color_override("font_outline_color", Color(0.12, 0.05, 0.20, 0.9))
	b.add_theme_constant_override("outline_size", 4)
	b.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	b.add_theme_constant_override("shadow_offset_x", 1)
	b.add_theme_constant_override("shadow_offset_y", 2)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	parent.add_child(b)
	return b


## 纯贴图按钮（音量/社交/关闭这类原版图标按钮）：贴图即按钮，无文字。
static func icon_button(parent: Node, atlas: String, sprite: String, rect: Rect2,
		tooltip: String = "") -> TextureButton:
	var tex := sprite_from(atlas, sprite)
	if tex == null:
		push_warning("[KloUi] icon sprite 缺失: %s/%s" % [atlas, sprite])
		return null
	var b := TextureButton.new()
	b.name = sprite
	b.texture_normal = tex
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.position = rect.position
	b.size = rect.size
	b.tooltip_text = tooltip
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	parent.add_child(b)
	return b


## 换贴图按钮的贴图（音量开关这类双态图标）。
static func set_icon(btn: TextureButton, atlas: String, sprite: String) -> void:
	if btn == null:
		return
	var tex := sprite_from(atlas, sprite)
	if tex != null:
		btn.texture_normal = tex


## 半透明黑色遮罩层（弹窗背后压暗），带鼠标拦截。
static func modal_mask(parent: Node, alpha: float = 0.62) -> ColorRect:
	var c := ColorRect.new()
	c.name = "ModalMask"
	c.color = Color(0.04, 0.02, 0.07, alpha)
	c.position = Vector2.ZERO
	c.size = Vector2(VW, VH)
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	c.z_index = 40
	parent.add_child(c)
	return c



static func debug_enabled() -> bool:
	return OS.is_debug_build() and OS.get_cmdline_user_args().has("--debug-ui")


static func surface(fill: Color, edge: Color, radius: int = 9) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	return box


static func focus_box() -> StyleBoxFlat:
	var box := surface(Color.TRANSPARENT, Color("#ffdf74"))
	box.set_border_width_all(2)
	box.set_expand_margin_all(3)
	box.draw_center = false
	return box


static func button_skin(button_node: Button, normal: Color, hover: Color, pressed: Color, disabled: Color) -> void:
	var base := surface(normal, normal.lightened(0.28))
	base.border_width_bottom = 3
	base.shadow_color = Color(0, 0, 0, 0.28)
	base.shadow_offset = Vector2(0, 2)
	base.shadow_size = 2
	button_node.add_theme_stylebox_override("normal", base)
	button_node.add_theme_stylebox_override("hover", surface(hover, GOLD_HI))
	button_node.add_theme_stylebox_override("pressed", surface(pressed, pressed.darkened(0.27)))
	button_node.add_theme_stylebox_override("disabled", surface(disabled, Color("#594c67")))
	button_node.add_theme_stylebox_override("focus", focus_box())


static func gold_text(button_node: Button) -> void:
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button_node.add_theme_color_override(state, Color("#361c25"))
	button_node.add_theme_constant_override("outline_size", 0)
	button_node.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)


static func insufficient(need: int, have: int, currency: String = "金币") -> String:
	return "%s不足，还差 %d（现有 %d / 需要 %d）" % [currency, maxi(0, need - have), have, need]


class Overlay extends Control:
	var previous_focus: Control
	var blocked: Dictionary = {}
	var dismissed: Callable
	var persistent := false

	func isolate(parent: Control) -> void:
		move_to_front()
		previous_focus = get_viewport().gui_get_focus_owner()
		for child in parent.find_children("*", "Control", true, false):
			if child == self or is_ancestor_of(child) or child.focus_mode == Control.FOCUS_NONE:
				continue
			blocked[child] = child.focus_mode
			child.focus_mode = Control.FOCUS_NONE

	func close() -> void:
		if not visible:
			return
		hide()
		for child in blocked:
			if is_instance_valid(child):
				child.focus_mode = blocked[child]
		blocked.clear()
		if is_instance_valid(previous_focus) and previous_focus.is_visible_in_tree():
			previous_focus.grab_focus()
		if dismissed.is_valid():
			dismissed.call()
		if not persistent:
			queue_free()

	func _input(event: InputEvent) -> void:
		if not visible:
			return
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			close()

	func _unhandled_input(event: InputEvent) -> void:
		if visible and event is InputEventKey:
			get_viewport().set_input_as_handled()


static func dialog(parent: Control, title: String, rect: Rect2) -> Panel:
	var guide_layer := parent.get_node_or_null("Guide") as Control
	if guide_layer != null:
		guide_layer.hide()
		guide_layer.queue_free()
	var overlay := Overlay.new()
	overlay.name = "DialogLayer"
	overlay.size = Vector2(VW, VH)
	overlay.z_index = 300
	parent.add_child(overlay)
	overlay.isolate(parent)
	var mask := modal_mask(overlay, 0.69)
	mask.z_index = 0
	mask.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			overlay.close())
	var frame := Panel.new()
	frame.name = "Dialog"
	frame.position = rect.position
	frame.size = rect.size
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	var skin := surface(Color("#251935"), Color("#b28b5c"), 16)
	skin.shadow_color = Color(0, 0, 0, 0.55)
	skin.shadow_size = 22
	frame.add_theme_stylebox_override("panel", skin)
	overlay.add_child(frame)
	label(frame, title, Vector2(28, 18), rect.size.x - 56, 24, GOLD_HI)
	divider(frame, Vector2(28, 62), rect.size.x - 56, GOLD_HI, 0.42)
	return frame


static func confirm(parent: Control, title: String, message: String, action: String, accepted: Callable) -> void:
	if parent.has_node("DialogLayer"):
		return
	var frame := dialog(parent, title, Rect2(380, 242, 520, 236))
	var overlay := frame.get_parent() as Overlay
	var body := label(frame, message, Vector2(28, 70), 464, 17, TEXT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size.y = 82
	var cancel := royal_button(frame, "取消", Rect2(28, 166, 152, 44), "ghost", 17)
	cancel.name = "Cancel"
	cancel.pressed.connect(overlay.close)
	cancel.grab_focus()
	var accept := royal_button(frame, action, Rect2(264, 166, 228, 44), "primary", 17)
	accept.name = "Accept"
	accept.pressed.connect(func() -> void:
		if overlay.visible:
			overlay.close()
			accepted.call())


static func unit_name(info: Dictionary, fallback: String) -> String:
	for key in ["displayName_zh", "displayName", "name"]:
		var value = info.get(key)
		if value is String and not value.strip_edges().is_empty() and value.to_upper() != "TODO":
			return value
	return fallback


class Guide extends Control:
	func _input(event: InputEvent) -> void:
		if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			queue_free()


static func guide(parent: Control, key: String, title: String, message: String, target: Rect2) -> void:
	var seen: Dictionary = SaveSystem.data.get("tutorial_shown", {})
	if seen.get(key, false) or not SaveSystem.data.get("settings", {}).get("guides", true):
		return
	if parent.has_node("Guide") or parent.has_node("DialogLayer"):
		return
	var layer := Guide.new()
	layer.name = "Guide"
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.z_index = 200
	layer.size = Vector2(VW, VH)
	parent.add_child(layer)
	var ring := Panel.new()
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.position = target.position
	ring.size = target.size
	ring.add_theme_stylebox_override("panel", focus_box())
	layer.add_child(ring)
	var pointer := pic(layer, "TutorialAtlas", "clickguide04", Rect2(target.end - Vector2(32, 32), Vector2(42, 42)))
	if pointer != null:
		pointer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var origin := Vector2(clampf(target.get_center().x - 205, 20, VW - 430), target.end.y + 14)
	if origin.y > VH - 180:
		origin.y = maxf(12, target.position.y - 178)
	var bubble := panel(layer, Rect2(origin, Vector2(410, 162)))
	bubble.mouse_filter = Control.MOUSE_FILTER_STOP
	bubble.add_theme_stylebox_override("panel", surface(Color("#281a3d"), GOLD_HI, 12))
	label(bubble, title, Vector2(20, 12), 370, 20, GOLD_HI)
	var body := label(bubble, message, Vector2(20, 42), 370, 16, TEXT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size.y = 65
	var done := royal_button(bubble, "知道了", Rect2(284, 112, 106, 36), "primary", 15)
	done.name = "Dismiss"
	done.pressed.connect(layer.queue_free)
	var skip := royal_button(bubble, "关闭引导", Rect2(20, 112, 108, 36), "ghost", 15)
	skip.pressed.connect(func() -> void:
		SaveSystem.data.get_or_add("settings", {})["guides"] = false
		SaveSystem.save_game()
		layer.queue_free())
	seen[key] = true
	SaveSystem.data["tutorial_shown"] = seen
	if SaveSystem.has_slot(SaveSystem.current_slot):
		SaveSystem.save_game()
