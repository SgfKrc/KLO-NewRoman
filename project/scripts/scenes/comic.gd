extends Control
## 开场漫画（原版 o10_c：逐页插画 + 底部旁白 + SKIP/翻页，见 tmp/shots/orig/o10_c.png）。
##
## 流程：主菜单选槽 → 难度 → comic → Hub。可随时跳过（Esc / 跳过按钮）。

const UI := preload("res://scripts/ui/klo_ui.gd")

const FRAME_DIR := "res://assets/intro/"
const PAGE_SECONDS := 7.0
const CAPTIONS := [
	"在王国的边境，骑士们为联赛厉兵秣马。",
	"只有最出色的勇士，才有机会走进王宫。",
	"高墙之内，国王还不知道危险已悄然逼近。",
	"不久，国王便成了一场刺杀的目标。",
	"皇家骑士惠特尼为此献出了生命。",
	"黑骑士克雷格随即被任命为摄政王。",
	"国王宣布再度举办联赛，选拔一名新的近卫骑士。",
	"消息越过山川，传到了偏远的村庄。",
	"夕阳下，一位年轻人决定踏上征途。",
	"月色照亮了通往王都的路。",
	"城门开启，等待他的是来自各地的劲敌。",
	"国王联赛 · 奥德赛",
]

## 无抽帧素材时的简版分页（场景图条带；只是占位，不声称是原版漫画）
const FALLBACK_SCENES := ["capital", "village", "quest_forest", "city", "king_chamber", "catacombs"]

## 测试钩子：false 时结束/跳过不切场景（headless 测试用）
var navigate := true

var pages: Array = []
var index := 0
var auto_advance := true

var _page_rect: TextureRect
var _caption: Label
var _counter: Label
var _timer: Timer
var _progress: ColorRect


func _ready() -> void:
	_build()
	pages = _load_pages()
	if pages.is_empty():
		pages = _fallback_pages()
	_show_page(0)


# ══════════════════════════════════════════════════════════
# 素材
# ══════════════════════════════════════════════════════════

## 按文件名排序读 assets/intro/ 下的抽帧。
func _load_pages() -> Array:
	var out: Array = []
	for page in CAPTIONS.size():
		var path := FRAME_DIR + "comic_%02d.jpg" % (page + 1)
		if ResourceLoader.exists(path):
			out.append({"tex": load(path), "caption": CAPTIONS[page]})
	return out


func _fallback_pages() -> Array:
	var out: Array = []
	for s: String in FALLBACK_SCENES:
		var t := UI.region("res://assets/scenes/%s.png" % s, UI.SCENE_RECT)
		if t != null:
			out.append({"tex": t, "caption": CAPTIONS[out.size()]})
	return out


# ══════════════════════════════════════════════════════════
# 界面
# ══════════════════════════════════════════════════════════

func _build() -> void:
	var base := ColorRect.new()
	base.color = Color(0.02, 0.01, 0.04, 1.0)
	base.position = Vector2.ZERO
	base.size = Vector2(UI.VW, UI.VH)
	base.z_index = -20
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)

	_page_rect = TextureRect.new()
	_page_rect.name = "Page"
	_page_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_page_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_page_rect.position = Vector2.ZERO
	_page_rect.size = Vector2(UI.VW, UI.VH)
	_page_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_page_rect)

	# 底部渐暗 + 旁白
	_caption = UI.label(self, "", Vector2(125, 632), 1030, 23,
		UI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER, 2)
	_caption.name = "Caption"
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.size = Vector2(1030, 66)
	_caption.z_index = 3

	_counter = UI.label(self, "", Vector2(128, 680), 200.0, 15,
		Color(0.88, 0.84, 0.95, 0.75), HORIZONTAL_ALIGNMENT_LEFT, 2)
	_counter.name = "Counter"

	# 跳过（原版 o10_c 右上角 SKIP ▶▶）
	var skip := UI.button(self, "跳过 ▶▶", Rect2(UI.VW - 190, 26, 160, 52), "plain", 22)
	skip.name = "SkipButton"
	skip.pressed.connect(skip_comic)

	# 翻页（原版 o10_c 左下 ◀ / 右下 ▶）
	var prev := UI.button(self, "◀", Rect2(34, 638, 72, 52), "plain", 24)
	prev.name = "PrevButton"
	prev.pressed.connect(prev_page)
	var next := UI.button(self, "▶", Rect2(1174, 638, 72, 52), "plain", 24)
	next.name = "NextButton"
	next.pressed.connect(next_page)

	var hint := UI.label(self, "空格 / → 下一页 · Esc 跳过", Vector2(0, 680), UI.VW - 130, 13,
		Color(0.86, 0.82, 0.94, 0.62), HORIZONTAL_ALIGNMENT_RIGHT, 2)
	hint.name = "Hint"
	hint.size = Vector2(UI.VW - 130, 18)

	_progress = ColorRect.new()
	_progress.color = UI.GOLD_HI
	_progress.position = Vector2(0, 715)
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_progress)
	_timer = Timer.new()
	_timer.name = "PageTimer"
	_timer.wait_time = PAGE_SECONDS
	_timer.one_shot = false
	_timer.timeout.connect(_on_page_timeout)
	add_child(_timer)


func _start_auto() -> void:
	if auto_advance and _timer != null:
		_timer.start()


func _show_page(i: int) -> void:
	if pages.is_empty():
		_counter.text = "0 / 0"
		return
	index = clampi(i, 0, pages.size() - 1)
	_progress.size = Vector2(UI.VW * float(index + 1) / pages.size(), 5)
	$PrevButton.disabled = index == 0
	_start_auto()
	var page: Dictionary = pages[index]
	_page_rect.texture = page.get("tex", null)
	_caption.text = String(page.get("caption", ""))
	_counter.text = "%d / %d" % [index + 1, pages.size()]


# ══════════════════════════════════════════════════════════
# 翻页 / 结束
# ══════════════════════════════════════════════════════════

func next_page() -> void:
	if pages.is_empty():
		finish()
		return
	if index >= pages.size() - 1:
		finish()
		return
	_show_page(index + 1)


func prev_page() -> void:
	if pages.is_empty():
		return
	_show_page(index - 1)


func skip_comic() -> void:
	finish()


## 结束播放：进 Hub（新游戏已在主菜单落盘）。
func finish() -> void:
	if _timer != null:
		_timer.stop()
	if not navigate:
		return
	GameState.goto_hub()


func _on_page_timeout() -> void:
	if auto_advance:
		next_page()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match (event as InputEventKey).keycode:
		KEY_RIGHT, KEY_SPACE, KEY_ENTER:
			next_page()
		KEY_LEFT, KEY_BACKSPACE:
			prev_page()
		KEY_ESCAPE:
			skip_comic()
