extends Control
## 制作组 / 赞助 / 版权页（原版主菜单底栏「制作组」按钮打开的 CREDITS 页）。
##
## 素材：CreditAtlas（KING'S LEAGUE 标识 / 社交图标 / 紫色分隔条）、
##       CreditPointAtlas.ui_credits_bg_withNoise（原版 credits 页底板）、
##       MainMenuPointAtlas 紫色噪点底纹、
##       assets/intro/kurechii_logo_light.png（原版 Kurechii 白字标识，抠掉深紫底；
##         来源 tmp/shots/orig/o1_menu.png 底栏，见 docs/asset-fill.md）。
## 文案：版权行逐字照抄原版截图（o1_menu / o4_town 底栏）；
##       赞助商 077.com 来自原版启动页/主菜单的「赞助」区（贴图未在 APK 图集导出，用文字呈现）。
##
## 流程：主菜单「制作组」→ credits → 返回主菜单。

const UI := preload("res://scripts/ui/klo_ui.gd")

## 抠色后的 Kurechii 标识（白字 + 彩色三角，透明底，适合深色底）
const TEX_KURECHII_LIGHT := "res://assets/intro/kurechii_logo_light.png"

## 面板几何（1280×720）
const PANEL := Rect2(380, 50, 520, 612)

## 测试钩子：false 时返回按钮不切场景（headless 测试用）
var navigate := true


## 独立 PNG 素材：缺失时不崩，返回 null 由调用方退回占位。
static func _asset_pic(parent: Node, path: String, dest: Rect2,
		tint: Color = Color.WHITE, z: int = 1) -> TextureRect:
	if not ResourceLoader.exists(path):
		push_warning("[credits] 素材缺失，退回占位: %s" % path)
		return null
	var tex := load(path) as Texture2D
	if tex == null:
		return null
	var tr := TextureRect.new()
	tr.name = path.get_file().get_basename()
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


func _ready() -> void:
	_build_background()
	_build_panel()
	_build_footer()


func _build_background() -> void:
	var base := ColorRect.new()
	base.color = UI.ROYAL_DEEP
	base.position = Vector2.ZERO
	base.size = Vector2(UI.VW, UI.VH)
	base.z_index = -40
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)
	UI.tiled(self, UI.ATLAS_MM_POINT, UI.SPR_NOISE_PURPLE, Rect2(0, 0, UI.VW, UI.VH),
		Color(1, 1, 1, 0.5), -39)
	UI.dim(self, 0.35, -38)

	var title := UI.label(self, "制 作 组", Vector2(0, 10), UI.VW, 30,
		UI.ROYAL_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 4)
	title.name = "Title"
	title.z_index = 5


func _build_panel() -> void:
	# 原版 credits 底板（CreditPointAtlas 300×483，等比放大）
	UI.pic(self, UI.ATLAS_CREDIT_POINT, UI.SPR_CREDITS_BG, PANEL,
		Color(1, 1, 1, 0.97), 1)

	# KING'S LEAGUE 标识（CreditAtlas 231×219）
	UI.pic(self, UI.ATLAS_CREDIT, UI.SPR_CREDITS_LOGO,
		Rect2(PANEL.position.x + 160, PANEL.position.y + 14, 200, 190), Color.WHITE, 2)
	UI.divider(self, Vector2(PANEL.position.x + 60, PANEL.position.y + 212), 400.0,
		UI.ROYAL_GOLD, 0.45).z_index = 2

	# 开发商：Kurechii 标识 —— 原版白底图集已抠成透明底（白字 + 彩色三角），
	# 直接落在深紫底板上；不再需要白色卡片承载（旧做法见 docs/menu-save.md 遗留 3）。
	var klogo := _asset_pic(self, TEX_KURECHII_LIGHT,
		Rect2(PANEL.position.x + 80, PANEL.position.y + 236, 360, 56),
		Color(1, 1, 1, 0.98), 2)
	if klogo != null:
		klogo.name = "KurechiiLogo"
	else:
		# 兜底：仍用 InitAtlas 白底连通域 + 白卡（素材缺失时不空白）
		var card := Panel.new()
		card.name = "StudioCard"
		card.position = Vector2(PANEL.position.x + 140, PANEL.position.y + 228)
		card.size = Vector2(240, 140)
		card.z_index = 2
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_theme_stylebox_override("panel", UI.plate_box(Color(1, 1, 1, 0.98), 5, 10))
		add_child(card)
		var fallback := TextureRect.new()
		fallback.name = "KurechiiLogo"
		fallback.texture = UI.region("res://assets/ui/InitAtlas.png", UI.RECT_KURECHII)
		fallback.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		fallback.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		fallback.position = Vector2(8, 8)
		fallback.size = Vector2(224, 124)
		fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(fallback)

	var lines := [
		["开 发", "Kurechii Studio"],
		["原 作", "The King's League: Odyssey（2013）"],
		["安 卓 包", "com.gamenauts.kingsleagueodyssey"],
		["赞 助", "077.com"],
	]
	var y := PANEL.position.y + 386
	for row: Array in lines:
		var k := UI.label(self, String(row[0]), Vector2(PANEL.position.x + 34, y), 92.0, 15,
			Color(0.88, 0.80, 1.0, 0.85), HORIZONTAL_ALIGNMENT_RIGHT, 2)
		k.name = "CreditKey_" + String(row[0])
		k.z_index = 3
		k.size = Vector2(92, 22)
		var v := UI.label(self, String(row[1]), Vector2(PANEL.position.x + 138, y),
			340.0, 15, Color(1, 0.97, 0.90), HORIZONTAL_ALIGNMENT_LEFT, 2)
		v.name = "CreditValue_" + String(row[0])
		v.z_index = 3
		v.size = Vector2(340, 22)
		y += 28

	UI.divider(self, Vector2(PANEL.position.x + 60, y + 6), 400.0, UI.ROYAL_GOLD, 0.35).z_index = 3

	# 版权行（原版原文）
	var copyright := UI.label(self, UI.COPYRIGHT_LINE, Vector2(PANEL.position.x + 30, y + 16),
		460.0, 12, Color(0.92, 0.88, 1.0, 0.9), HORIZONTAL_ALIGNMENT_CENTER, 2)
	copyright.name = "Copyright"
	copyright.z_index = 3
	copyright.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copyright.size = Vector2(460, 34)

	var note := UI.label(self, "本作为 Godot 4 个人重制（非官方、非商业），素材取自原版 APK",
		Vector2(PANEL.position.x + 30, y + 50), 460.0, 12,
		Color(0.82, 0.78, 0.92, 0.75), HORIZONTAL_ALIGNMENT_CENTER, 2)
	note.name = "RemakeNote"
	note.z_index = 3
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.size = Vector2(460, 20)

	# 社交图标（原版链接未导出 → 只作原版素材展示）
	var social_y := PANEL.position.y + PANEL.size.y - 42
	UI.pic(self, UI.ATLAS_CREDIT, UI.SPR_CREDITS_WEB,
		Rect2(PANEL.position.x + 204, social_y, 34, 30), Color.WHITE, 3)
	UI.pic(self, UI.ATLAS_CREDIT, UI.SPR_CREDITS_TW,
		Rect2(PANEL.position.x + 254, social_y + 2, 30, 26), Color.WHITE, 3)
	UI.pic(self, UI.ATLAS_CREDIT, UI.SPR_CREDITS_FB,
		Rect2(PANEL.position.x + 300, social_y, 22, 32), Color.WHITE, 3)


func _build_footer() -> void:
	var back := UI.button(self, "返回主菜单", Rect2((UI.VW - 260) * 0.5, UI.VH - 52, 260, 44),
		"royal", 19)
	back.name = "BackButton"
	back.z_index = 5
	back.pressed.connect(_on_back)


func _on_back() -> void:
	if not navigate:
		return
	GameState.goto_menu()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			_on_back()
