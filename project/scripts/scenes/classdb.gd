extends Control
## 职业图鉴（Class Database）—— 47 个可解锁职业的网格 + 详情（11 项面板加成）+ 完成度。
##
## 视觉（原版图集切片，rect 见 data/classdb.json.sprites）：
##   ClassDBAtlas.png 的 card_front(184×440 详情大卡) / card_back(165×229 网格卡) / descbar / completionbar
##   GenericWindowAtlas.png 的 ui_classicons_small_*（职业小图标）与 ui_classadv_params_*（11 项属性图标）
## 数据：47 个职业来自 class_stats.json（ClassAdvHelper.InsertData 还原，high）；中文名来自 units.json。
## 存档：SaveSystem.data["classdb"] = {解锁表 id->bool}，序列化格式对齐 ClassDBSave0。
## 调试键：F1 全部解锁 / F2 恢复默认（仅演示场景）。

const ClassDBSystem := preload("res://scripts/systems/classdb_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")

const GRID_X := 292.0
const GRID_Y := 176.0
const CARD_W := 64.0
const CARD_H := 82.0
const CARD_GAP_X := 7.0
const CARD_GAP_Y := 5.0
const COLS := 8

const DETAIL_RECT := Rect2(16.0, 100.0, 244.0, 532.0)
const CATEGORY_COLOR := {0: "#E1A557", 1: "#7FD3A0", 2: "#B18CE0", 3: "#E0736B", 4: "#77B7E8"}
## 分类 id → units.json 职业 id（只用于取原版剪影/头像，不参与筛选逻辑）
const CATEGORY_UNIT := {0: "knight", 1: "archer", 2: "thief", 3: "warrior", 4: "magician"}

var _unlocked: Dictionary = {}
var _cards: Array = []
var _selected := "knight"
var _filter: Dictionary = {}
var _labels: Dictionary = {}
var _filter_buttons: Dictionary = {}
var _only_unlocked := false
var _card_nodes: Array = []


func _ready() -> void:
	if SaveSystem.data.is_empty():
		SaveSystem.load_game()
	_load_state()
	_build_background()
	_build_top()
	_build_filters()
	_build_grid()
	_build_detail()
	_on_filter(-1)


# ────────────────────────────── 状态 ──────────────────────────────

func _load_state() -> void:
	var saved = SaveSystem.data.get("classdb", {})
	if saved is Dictionary and not saved.is_empty():
		_unlocked = ClassDBSystem.parse_save_string(String(saved.get("classdb_save", ""))) if saved.has("classdb_save") else saved.duplicate(true)
	else:
		_unlocked = ClassDBSystem.default_unlocked()


func _save_state() -> void:
	SaveSystem.data["classdb"] = _unlocked.duplicate(true)
	SaveSystem.save_game()


# ────────────────────────────── 背景 / 顶栏 ──────────────────────────────

func _build_background() -> void:
	var base := ColorRect.new()
	base.color = UI.INK
	base.set_anchors_preset(Control.PRESET_FULL_RECT)
	base.z_index = -40
	add_child(base)
	UI.scene_bg(self, "capital", {"tint": Color(0.58, 0.54, 0.72), "z": -30})
	UI.dim(self, 0.52, -22)
	UI.stage_lighting(self)


func _build_top() -> void:
	var title := UI.label(self, "职业图鉴 · CLASS DATABASE", Vector2(28, 18), 760.0, 30,
		UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, 4)
	title.name = "Title"
	UI.label(self, "已收录的兵种与面板加成", Vector2(30, 54), 420.0, 12,
		Color(0.86, 0.80, 0.94, 0.60), HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["progress"] = UI.label(self, "", Vector2(860, 24), 392.0, 17,
		UI.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 3)
	# 完成度条（原版 descbar_outer/inner + completionbar_fill）
	var outer := _tex(ClassDBSystem.atlas_path(), ClassDBSystem.sprite("descbar_outer"))
	if outer != null:
		var tr := TextureRect.new()
		tr.texture = outer
		tr.position = Vector2(880, 56)
		tr.size = Vector2(285, 10)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tr)
	var fill := _tex(ClassDBSystem.atlas_path(), ClassDBSystem.sprite("completionbar_fill"))
	if fill != null:
		var f := TextureRect.new()
		f.name = "CompletionFill"
		f.texture = fill
		f.position = Vector2(882, 58)
		f.size = Vector2(0, 6)
		f.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		f.stretch_mode = TextureRect.STRETCH_SCALE
		f.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(f)
	UI.divider(self, Vector2(24, 86), 1232.0, UI.GOLD, 0.35)


# ────────────────────────────── 筛选 ──────────────────────────────

func _build_filters() -> void:
	_labels["filter_head"] = UI.label(self, "筛选", Vector2(GRID_X, 100), 60.0, 15, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	var x := GRID_X + 48.0
	var cats: Array = ClassDBSystem.categories()
	var specs: Array = [{"key": "all", "text": "全部", "cat": -1}]
	for c: Dictionary in cats:
		specs.append({"key": "cat%d" % int(c["id"]), "text": String(c["name_zh"]), "cat": int(c["id"])})
	for spec: Dictionary in specs:
		var b := UI.button(self, String(spec["text"]), Rect2(x, 96, 76, 34), "plain", 14)
		b.name = "Filter_%s" % String(spec["key"])
		var cat := int(spec["cat"])
		b.pressed.connect(func() -> void: _on_filter(cat))
		# 分类页签的白色职业剪影（GenericWindowAtlas.uui_classicons_small_*）
		var ico := UI.class_icon_tex(String(CATEGORY_UNIT.get(cat, "")))
		if ico != null:
			b.icon = ico
			b.expand_icon = false
			b.add_theme_constant_override("h_separation", 3)
		_filter_buttons[int(spec["cat"])] = b
		x += 82.0
	var ob := UI.button(self, "只看已解锁", Rect2(x + 4, 96, 120, 34), "plain", 14)
	ob.name = "Filter_Unlocked"
	ob.pressed.connect(_on_toggle_unlocked)
	_filter_buttons["only"] = ob


func _on_filter(category: int) -> void:
	_filter = {"category": category, "only_unlocked": _only_unlocked}
	for key in _filter_buttons.keys():
		if key is int:
			UI.style_button(_filter_buttons[key], "primary" if key == category else "plain", 14)
	_refresh()


func _on_toggle_unlocked() -> void:
	_only_unlocked = not _only_unlocked
	UI.style_button(_filter_buttons["only"], "primary" if _only_unlocked else "plain", 14)
	_filter = {"category": int(_filter.get("category", -1)), "only_unlocked": _only_unlocked}
	_refresh()


# ────────────────────────────── 网格 ──────────────────────────────

func _build_grid() -> void:
	for i in 48:
		var b := Button.new()
		b.name = "Card_%d" % i
		var col := i % COLS
		var row := i / COLS
		b.position = Vector2(GRID_X + col * (CARD_W + CARD_GAP_X), GRID_Y + row * (CARD_H + CARD_GAP_Y))
		b.size = Vector2(CARD_W, CARD_H)
		b.custom_minimum_size = b.size
		b.focus_mode = Control.FOCUS_NONE
		b.visible = false
		UI.style_button(b, "plain", 10)
		add_child(b)
		_card_nodes.append(b)


func _refresh_grid() -> void:
	_cards = ClassDBSystem.filter_classes(_unlocked, _filter)
	for i in _card_nodes.size():
		var b: Button = _card_nodes[i]
		for ch in b.get_children():
			if String(ch.name).begins_with("card_"):
				ch.queue_free()
		if i >= _cards.size():
			b.visible = false
			continue
		b.visible = true
		var card: Dictionary = _cards[i]
		var cid := str(card["id"])
		var unlocked := bool(card["unlocked"])
		b.tooltip_text = "%s · %s · %s" % [str(card["name_zh"]), str(card["tier_label"]), str(card["category_name"])]
		b.pressed.connect(func() -> void: _on_select(cid))
		var accent := Color(String(CATEGORY_COLOR.get(int(card["category"]), "#E1A557")))
		UI.style_button(b, "primary" if cid == _selected else "plain", 10)
		# 未解锁：原版卡背（ClassDBAtlas.card_back）＋ 遮罩；已解锁：干净卡片
		if not unlocked:
			var back := _tex(ClassDBSystem.atlas_path(), ClassDBSystem.sprite("card_back"))
			if back != null:
				var bg := TextureRect.new()
				bg.name = "card_back"
				bg.texture = back
				bg.set_anchors_preset(Control.PRESET_FULL_RECT)
				bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				bg.stretch_mode = TextureRect.STRETCH_SCALE
				bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
				b.add_child(bg)
			var veil := ColorRect.new()
			veil.name = "card_veil"
			veil.color = Color(0.05, 0.03, 0.08, 0.45)
			veil.set_anchors_preset(Control.PRESET_FULL_RECT)
			veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(veil)
		else:
			var dot := ColorRect.new()
			dot.name = "card_accent"
			dot.color = Color(accent.r, accent.g, accent.b, 0.85)
			dot.position = Vector2(4, 4)
			dot.size = Vector2(CARD_W - 8, 3)
			dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(dot)
		var icon_rect := ClassDBSystem.class_icon_rect(str(card.get("icon", "")))
		# 卡片主视觉：SmallAvatarsAtlas 的职业头像（原版图鉴是彩色角色卡）；
		# 查不到该职业头像时回退到原版白色职业剪影。
		var av_tint := Color(1, 1, 1, 1) if unlocked else Color(0.55, 0.53, 0.6, 0.9)
		var av := UI.avatar(b, cid, Rect2(16, 22, 32, 36), {"tint": av_tint, "z": 1})
		if av == null and icon_rect.size() == 4:
			var t := _tex(ClassDBSystem.icon_atlas_path(), icon_rect)
			if t != null:
				var icon := TextureRect.new()
				icon.name = "card_icon"
				icon.texture = t
				icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				icon.stretch_mode = TextureRect.STRETCH_SCALE
				icon.size = Vector2(float(icon_rect[2]), float(icon_rect[3]))
				icon.scale = Vector2(26.0 / float(icon_rect[2]), 29.0 / float(icon_rect[3]))
				icon.position = Vector2((CARD_W - 26) * 0.5, 12)
				icon.modulate = av_tint
				icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
				b.add_child(icon)
		elif av != null:
			av.name = "card_avatar"
		var nm := Label.new()
		nm.name = "card_name"
		nm.text = str(card["name_zh"])
		nm.position = Vector2(1, CARD_H - 24)
		nm.size = Vector2(CARD_W - 2, 16)
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nm.add_theme_font_size_override("font_size", 10)
		nm.add_theme_color_override("font_color", UI.TEXT if unlocked else Color(0.60, 0.57, 0.66))
		nm.add_theme_color_override("font_outline_color", UI.INK)
		nm.add_theme_constant_override("outline_size", 3)
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(nm)
		var tl := Label.new()
		tl.name = "card_tier"
		tl.text = str(card["tier_label"])
		tl.position = Vector2(5, 8)
		tl.size = Vector2(30, 14)
		tl.add_theme_font_size_override("font_size", 10)
		tl.add_theme_color_override("font_color", accent if unlocked else UI.MUTED)
		tl.add_theme_color_override("font_outline_color", UI.INK)
		tl.add_theme_constant_override("outline_size", 2)
		tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(tl)


# ────────────────────────────── 详情 ──────────────────────────────

func _build_detail() -> void:
	# 原版详情大卡边框（ClassDBAtlas.card_front 184×440，放大 1.2 倍铺满左栏）
	var front := _tex(ClassDBSystem.atlas_path(), ClassDBSystem.sprite("card_front"))
	if front != null:
		var tr := TextureRect.new()
		tr.name = "CardFront"
		tr.texture = front
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.size = Vector2(184, 440)
		tr.position = Vector2(DETAIL_RECT.position.x + 6, DETAIL_RECT.position.y + 2)
		tr.scale = Vector2(1.2, 1.2)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tr)
	_labels["d_name"] = UI.label(self, "—", Vector2(DETAIL_RECT.position.x + 26, DETAIL_RECT.position.y + 40),
		196.0, 20, UI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER, 4)
	_labels["d_meta"] = UI.label(self, "", Vector2(DETAIL_RECT.position.x + 26, DETAIL_RECT.position.y + 64),
		196.0, 11, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 2)
	var y0 := DETAIL_RECT.position.y + 88.0
	var keys := ["atk_phys", "def_phys", "atk_magic", "def_magic", "health", "kb_pow", "kb_resist",
		"speed_move", "speed_attack", "crit_dmg", "crit_chance"]
	for i in keys.size():
		var rect := ClassDBSystem.param_icon_rect(str(keys[i]))
		var ic := _tex(ClassDBSystem.icon_atlas_path(), rect)
		if ic != null:
			var tr := TextureRect.new()
			tr.texture = ic
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_SCALE
			tr.size = Vector2(float(rect[2]), float(rect[3]))
			tr.scale = Vector2(18.0 / float(rect[2]), 18.0 / float(rect[3]))
			tr.position = Vector2(DETAIL_RECT.position.x + 34, y0 + i * 26 - 2)
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(tr)
		_labels["row_%d" % i] = UI.label(self, "", Vector2(DETAIL_RECT.position.x + 56, y0 + i * 26 - 4),
			96.0, 11, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT, 2)
		_labels["val_%d" % i] = UI.label(self, "", Vector2(DETAIL_RECT.position.x + 152, y0 + i * 26 - 4),
			68.0, 11, UI.GOLD_HI, HORIZONTAL_ALIGNMENT_RIGHT, 2)
	_labels["d_desc"] = UI.label(self, "", Vector2(DETAIL_RECT.position.x + 8, DETAIL_RECT.position.y + 378),
		228.0, 11, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["d_desc"].size = Vector2(228, 44)
	_labels["d_adv"] = UI.label(self, "", Vector2(DETAIL_RECT.position.x + 8, DETAIL_RECT.position.y + 426),
		228.0, 11, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["d_adv"].size = Vector2(228, 44)
	UI.label(self, "F1 全部解锁 · F2 恢复默认（演示）", Vector2(GRID_X, 704),
		560.0, 12, Color(0.80, 0.74, 0.90, 0.45), HORIZONTAL_ALIGNMENT_LEFT, 2)
	var btn_back := UI.button(self, "保存并返回", Rect2(1120, 676, 140, 36), "plain", 15)
	btn_back.name = "BtnBack"
	btn_back.pressed.connect(_on_back)


func _on_select(class_id: String) -> void:
	_selected = class_id
	AudioBus.play_sfx(load("res://assets/audio/Clicked.wav"))
	_refresh()


func _refresh_detail() -> void:
	var d := ClassDBSystem.detail(_selected)
	if d.is_empty():
		_labels["d_name"].text = "—"
		return
	var unlocked := ClassDBSystem.is_unlocked(_unlocked, _selected)
	_labels["d_name"].text = str(d["name_zh"])
	_labels["d_meta"].text = "%s · %s · %s" % [
		str(d["tier_label"]), str(d["category_name"]), "已解锁" if unlocked else "未解锁"]
	_labels["d_meta"].add_theme_color_override("font_color", UI.TEXT if unlocked else UI.MUTED)
	var rows: Array = d["stats"]
	var i := 0
	for r: Dictionary in rows:
		var v = r["value"]
		_labels["row_%d" % i].text = str(r["name_zh"])
		_labels["val_%d" % i].text = "—" if v == null else "%+d%%" % int(v)
		i += 1
	if d["description"] != null:
		_labels["d_desc"].text = str(d["description"])
	elif d["description_zh"] != null:
		_labels["d_desc"].text = str(d["description_zh"])
	else:
		_labels["d_desc"].text = "描述未导出（classDesc[] 未导出）"
	var adv: Array = d["adv"]
	if adv.is_empty():
		_labels["d_adv"].text = "无进阶目标（T3 / 传说）"
	else:
		var names: PackedStringArray = []
		for a: Dictionary in adv:
			names.append(str(a["name_zh"]))
		_labels["d_adv"].text = "进阶 → " + ", ".join(names)


# ────────────────────────────── 刷新 / 输入 ──────────────────────────────

func _refresh() -> void:
	var c := ClassDBSystem.completion(_unlocked)
	_labels["progress"].text = "已解锁 %d / %d（%.0f%%）" % [
		int(c["unlocked"]), int(c["total"]), float(c["percent"]) * 100.0]
	var fill := get_node_or_null("CompletionFill") as TextureRect
	if fill != null:
		fill.size = Vector2(maxf(4.0, 281.0 * float(c["percent"])), 6)
	_refresh_grid()
	_refresh_detail()


func _on_back() -> void:
	_save_state()
	GameState.goto_menu()


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	match k.keycode:
		KEY_F1:
			for id: String in ClassDBSystem.class_ids():
				_unlocked = ClassDBSystem.unlock(_unlocked, id)
			_save_state()
			_refresh()
		KEY_F2:
			_unlocked = ClassDBSystem.default_unlocked()
			_save_state()
			_refresh()


func _tex(atlas: String, rect: Array) -> Texture2D:
	if rect is Array and rect.size() == 4:
		return UI.region(atlas, Rect2(float(rect[0]), float(rect[1]), float(rect[2]), float(rect[3])))
	return null
