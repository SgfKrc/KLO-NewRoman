extends Control
## 开场漫画（原版 o10_c：逐页插画 + 底部旁白 + SKIP/翻页，见 tmp/shots/orig/o10_c.png）。
##
## 素材：原版开场动画 APK `assets/TKL2Intro.mp4`（1280×720，80s）按 6~7s 抽帧到
## `assets/intro/comic_01..12.jpg` —— 这就是原版开场的真实画面（英文旁白是原版烧录字幕），
## 本场景只负责分页播放与中文界面（跳过/翻页/页码），**不另写剧情文本**。
##
## 找不到抽帧素材时退回「场景图 + 说明」的简版（不编造剧情）：见 _fallback_pages()。
##
## 流程：主菜单选槽 → 难度 → comic → Hub。可随时跳过（Esc / 跳过按钮）。

const UI := preload("res://scripts/ui/klo_ui.gd")

const FRAME_DIR := "res://assets/intro/"
const PAGE_SECONDS := 7.0
const FRAME_EXTS := ["jpg", "jpeg", "png", "webp"]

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


func _ready() -> void:
	_build()
	pages = _load_pages()
	if pages.is_empty():
		pages = _fallback_pages()
	_show_page(0)
	_start_auto()


# ══════════════════════════════════════════════════════════
# 素材
# ══════════════════════════════════════════════════════════

## 按文件名排序读 assets/intro/ 下的抽帧。
func _load_pages() -> Array:
	var out: Array = []
	var dir := DirAccess.open(FRAME_DIR)
	if dir == null:
		return out
	var files: Array[String] = []
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not dir.current_is_dir() and FRAME_EXTS.has(name.get_extension().to_lower()):
			files.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	files.sort()
	for f: String in files:
		var t := load(FRAME_DIR + f) as Texture2D
		if t != null:
			out.append({"tex": t, "caption": ""})
	return out


## 简版：场景图条带 + 明确标注「素材缺失」，不编造剧情。
func _fallback_pages() -> Array:
	var out: Array = []
	for s: String in FALLBACK_SCENES:
		var t := UI.region("res://assets/scenes/%s.png" % s, UI.SCENE_RECT)
		if t != null:
			out.append({"tex": t, "caption": "开场漫画帧未导出（原版 TKL2Intro.mp4）· 场景图 %s" % s})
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
	UI.vgradient(self, Color(0.01, 0.0, 0.03, 0.0), Color(0.01, 0.0, 0.03, 0.88),
		Rect2(0, UI.VH - 170, UI.VW, 170), 2)

	_caption = UI.label(self, "", Vector2(90, UI.VH - 118), UI.VW - 180, 24,
		Color(1, 1, 1, 0.96), HORIZONTAL_ALIGNMENT_CENTER, 4)
	_caption.name = "Caption"
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.size = Vector2(UI.VW - 180, 70)
	_caption.z_index = 3

	_counter = UI.label(self, "", Vector2(40, UI.VH - 44), 200.0, 15,
		Color(0.88, 0.84, 0.95, 0.75), HORIZONTAL_ALIGNMENT_LEFT, 2)
	_counter.name = "Counter"

	# 跳过（原版 o10_c 右上角 SKIP ▶▶）
	var skip := UI.button(self, "跳过 ▶▶", Rect2(UI.VW - 190, 26, 160, 52), "plain", 22)
	skip.name = "SkipButton"
	skip.pressed.connect(skip_comic)

	# 翻页（原版 o10_c 左下 ◀ / 右下 ▶）
	var prev := UI.button(self, "◀", Rect2(34, UI.VH - 96, 74, 62), "plain", 24)
	prev.name = "PrevButton"
	prev.pressed.connect(prev_page)
	var next := UI.button(self, "▶", Rect2(UI.VW - 108, UI.VH - 96, 74, 62), "plain", 24)
	next.name = "NextButton"
	next.pressed.connect(next_page)

	var hint := UI.label(self, "空格 / → 下一页 · Esc 跳过", Vector2(0, UI.VH - 30), UI.VW - 130, 13,
		Color(0.86, 0.82, 0.94, 0.62), HORIZONTAL_ALIGNMENT_RIGHT, 2)
	hint.name = "Hint"
	hint.size = Vector2(UI.VW - 130, 18)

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
