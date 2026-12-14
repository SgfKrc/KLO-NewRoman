extends Control
## 启动页（原版 o1_menu「开始奥德赛」，证据 tmp/shots/orig/o1_menu.png）：
##   Kurechii 标识淡入 → 淡出 → 游戏 logo + 橙色主行动按钮 + 赞助/版权底栏。
##
## 素材全部来自 APK 图集（只读裁切）：
##   · 紫色噪点底纹   MainMenuPointAtlas.purple_noise_tile（原版启动页底纹）
##   · 游戏 logo      MainMenuAtlas.ui_mainmenu_logo
##   · Kurechii 标识  assets/intro/kurechii_logo_light.png
##                    （原版白字标识，从 tmp/shots/orig/o1_menu.png 底栏裁剪 + 抠深紫底；
##                      图集 InitAtlas 的白色底版本不再直接用，见 docs/asset-fill.md）
##   · 骑士小像       SmallAvatarsAtlas（KloUi.avatar）
## 主行动按钮取原版橙 #FEBD00 —— 取样自 o1_menu 的「开始奥德赛」按钮 rgb(254,189,0)。
##
## 流程：boot → splash → main_menu。任意键/点击可跳过 studio 段。

const UI := preload("res://scripts/ui/klo_ui.gd")

## 抠色后的 Kurechii 标识（白字 + 彩色三角，透明底）
const TEX_KURECHII_LIGHT := "res://assets/intro/kurechii_logo_light.png"

const BGM := "res://assets/audio/King's League - Main Theme Loop.wav"
const STUDIO_FADE_IN := 0.55
const STUDIO_HOLD := 1.05
const STUDIO_FADE_OUT := 0.45
const TITLE_FADE := 0.4

## 测试钩子：false 时按钮不触发场景切换（headless 测试用）
var navigate := true

var _studio: Control
var _title: Control
var _studio_tween: Tween
var _phase := "studio"


## 独立 PNG 素材：缺失时不崩，返回 null 由调用方退回占位。
static func _asset_pic(parent: Node, path: String, dest: Rect2,
		tint: Color = Color.WHITE, z: int = 1) -> TextureRect:
	if not ResourceLoader.exists(path):
		push_warning("[splash] 素材缺失，退回占位: %s" % path)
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
	AudioBus.play_bgm(load(BGM))
	_build_background()
	_studio = _build_studio()
	_title = _build_title()
	_title.visible = false
	_play_studio_intro()


# ── 背景：紫色噪点瓦片 + 上下压暗（原版启动页是纯紫底 + 细噪点）──────────
func _build_background() -> void:
	var base := ColorRect.new()
	base.color = UI.ROYAL_BG
	base.position = Vector2.ZERO
	base.size = Vector2(UI.VW, UI.VH)
	base.z_index = -40
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)

	UI.tiled(self, UI.ATLAS_MM_POINT, UI.SPR_NOISE_PURPLE, Rect2(0, 0, UI.VW, UI.VH),
		Color(1, 1, 1, 0.55), -39)
	UI.vgradient(self, Color(0.03, 0.01, 0.06, 0.55), Color(0.03, 0.01, 0.06, 0.0),
		Rect2(0, 0, UI.VW, 180), -38)
	UI.vgradient(self, Color(0.03, 0.01, 0.06, 0.0), Color(0.03, 0.01, 0.06, 0.75),
		Rect2(0, UI.VH - 170, UI.VW, 170), -38)


# ── studio 段：Kurechii 标识淡入淡出 ─────────────────────────────────
func _build_studio() -> Control:
	var box := Control.new()
	box.name = "StudioSplash"
	box.position = Vector2.ZERO
	box.size = Vector2(UI.VW, UI.VH)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)

	# Kurechii 标识：原版白字版已抠掉深紫底 → 直接落在深紫底纹上，不再用白卡承载
	var logo := _asset_pic(box, TEX_KURECHII_LIGHT,
		Rect2((UI.VW - 320) * 0.5, (UI.VH - 50) * 0.5, 320, 50), Color.WHITE, 1)
	if logo != null:
		logo.name = "KurechiiLogo"
	else:
		# 兜底：素材缺失时退回图集白底 + 白卡
		var card := UI.panel(box, Rect2((UI.VW - 360) * 0.5, (UI.VH - 210) * 0.5, 360, 210),
			{"tint": Color(1, 1, 1, 0.97)})
		card.name = "StudioCard"
		var fallback := TextureRect.new()
		fallback.name = "KurechiiLogo"
		fallback.texture = UI.region("res://assets/ui/InitAtlas.png", UI.RECT_KURECHII)
		fallback.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		fallback.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		fallback.position = Vector2(12, 12)
		fallback.size = Vector2(336, 186)
		fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(fallback)
	return box


func _play_studio_intro() -> void:
	_phase = "studio"
	_studio.visible = true
	_title.visible = false
	_studio.modulate = Color(1, 1, 1, 0)
	_studio_tween = create_tween()
	_studio_tween.tween_property(_studio, "modulate:a", 1.0, STUDIO_FADE_IN)
	_studio_tween.tween_interval(STUDIO_HOLD)
	_studio_tween.tween_property(_studio, "modulate:a", 0.0, STUDIO_FADE_OUT)
	_studio_tween.finished.connect(show_title, CONNECT_ONE_SHOT)


## 切到标题段（可被输入提前触发；重复调用安全）。
func show_title() -> void:
	if _phase == "title":
		return
	_phase = "title"
	if _studio_tween != null and _studio_tween.is_valid():
		_studio_tween.kill()
	_studio.visible = false
	_title.visible = true
	_title.modulate = Color(1, 1, 1, 0)
	create_tween().tween_property(_title, "modulate:a", 1.0, TITLE_FADE)


# ── 标题段：logo + 开始奥德赛（橙）+ 赞助/版权底栏 ───────────────────
func _build_title() -> Control:
	var box := Control.new()
	box.name = "TitleSplash"
	box.position = Vector2.ZERO
	box.size = Vector2(UI.VW, UI.VH)
	add_child(box)

	# 游戏 logo：原版 MainMenuAtlas.ui_mainmenu_logo（467×388）
	UI.pic(box, UI.ATLAS_MM, UI.SPR_MM_LOGO, Rect2(806, 58, 360, 299), Color.WHITE, 2)

	# 骑士小像（原版标题页按钮上方站着一名骑士）
	UI.avatar(box, "knight", Rect2(900, 360, 76, 76), {"z": 3})

	# 主行动：开始奥德赛（原版橙 #FEBD00）
	var start := UI.button(box, "开始奥德赛", Rect2(838, 442, 288, 84), "action", 32)
	start.name = "SplashStart"
	start.pressed.connect(_on_start)

	# 赞助行：KURECHII 标识（抠色版，深紫底直接用）+ 077.com（原版启动页底部并排）
	var klogo := _asset_pic(box, TEX_KURECHII_LIGHT, Rect2(300, 600, 180, 28),
		Color.WHITE, 2)
	if klogo != null:
		klogo.name = "KurechiiLogo"
	else:
		var studio_card := UI.panel(box, Rect2(300, 586, 170, 88),
			{"tint": Color(1, 1, 1, 0.97), "z": 2})
		studio_card.name = "SponsorStudio"
		var fallback := TextureRect.new()
		fallback.name = "KurechiiLogo"
		fallback.texture = UI.region("res://assets/ui/InitAtlas.png", UI.RECT_KURECHII)
		fallback.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		fallback.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		fallback.position = Vector2(6, 6)
		fallback.size = Vector2(158, 76)
		fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
		studio_card.add_child(fallback)

	var sponsor := UI.label(box, "赞助  077.com", Vector2(620, 606), 240.0, 22,
		Color(1, 0.86, 0.62), HORIZONTAL_ALIGNMENT_LEFT, 3)
	sponsor.name = "SponsorLabel"

	UI.divider(box, Vector2(300, 572), 660.0, UI.ROYAL_GOLD, 0.35)

	# 版权行（原版原文逐字照抄）
	var copyright := UI.label(box, UI.COPYRIGHT_LINE, Vector2(0, 690), UI.VW, 14,
		Color(0.86, 0.80, 0.94, 0.80), HORIZONTAL_ALIGNMENT_CENTER, 2)
	copyright.name = "Copyright"

	var ver := UI.label(box, UI.ORIGINAL_VERSION, Vector2(UI.VW - 90, 690), 80.0, 13,
		Color(0.80, 0.74, 0.90, 0.65), HORIZONTAL_ALIGNMENT_RIGHT, 2)
	ver.name = "Version"

	return box


func _on_start() -> void:
	if not navigate:
		return
	GameState.goto_menu()


# ── 输入：跳过 studio 段 / 进主菜单 ─────────────────────────────────
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = (event as InputEventKey).keycode
		if k == KEY_ESCAPE or k == KEY_ENTER or k == KEY_SPACE:
			if _phase == "studio":
				show_title()
			elif k != KEY_ESCAPE:
				_on_start()
	elif event is InputEventMouseButton and event.pressed:
		if _phase == "studio":
			show_title()
