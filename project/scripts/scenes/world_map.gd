extends Control
## 世界地图（P1 骨架）：展示 24 个领地，解放消耗 金币 并写入存档。
## 数据：ContentDB.locations（村庄×6 / 城镇×4 / 城市×3 / 首都×1 等）
## 原版语义：解放领地消耗 金币（price_table 100/300/600/1500 按类型）；围城/产出待后续系统。
##
## 领地状态（A4）：唯一事实源是 SaveSystem.data["locations"][id].liberated（与围城共用）。
##   读取 = EndGameSystem.location_liberated（locations ∪ 旧版围城战绩 siege_points[id].captured）；
##   花金币解放 = locations.liberated=true + 镜像 siege_points[id]（战绩记录，围城界面据此显示已攻占）。
##
## 视觉（第二轮还原）：MapAtlas 世界地图做底图 → 顶部标题条 + 金币 条 →
## 领地卡片（左侧 SiegeAtlas 城堡插图按类型取图 + 名称/类型/价格）→ 底部状态条。
## 布局对照见 docs/ui-restore.md；回调、数据读取与上一版完全一致。
##
## DLC-1（§5.1 14 领地重塑）：DLC 开启时显示名走 ContentDB.get_locations_override()
## （display_name_zh 上卡片、name_zh/name_en 进 tooltip），类型/价格/插图仍来自 locations.json；
## DLC 关闭 → 覆写表为空 → 逐字回落原版 name（行为与引入覆写前完全一致）。

const EGS := preload("res://scripts/systems/end_game_system.gd")
const Siege := preload("res://scripts/systems/siege_system.gd")
const Days := preload("res://scripts/systems/day_loop_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")

const TYPE_ZH := {
	"VILLAGE": "乡镇",
	"TOWN": "城镇",
	"CITY": "城市",
	"CAPITAL": "城堡",
}
const TYPE_ORDER := ["VILLAGE", "TOWN", "CITY", "CAPITAL"]

## 卡片底色按领地类型区分（压在深色地图上的半透明块）
const TYPE_TINT := {
	"VILLAGE": Color(0.20, 0.34, 0.27, 0.94),
	"TOWN": Color(0.20, 0.26, 0.42, 0.94),
	"CITY": Color(0.38, 0.26, 0.34, 0.94),
	"CAPITAL": Color(0.38, 0.29, 0.19, 0.94),
}
## 卡片插图开关色（城堡图按类型用不同色调）
const TYPE_ICON_TINT := {
	"VILLAGE": Color(0.82, 0.90, 0.86),
	"TOWN": Color(0.80, 0.86, 1.0),
	"CITY": Color(1.0, 0.84, 0.80),
	"CAPITAL": Color(1.0, 0.92, 0.66),
}

const BG_COLOR := Color("#291E3B")
const CARD_COLOR := Color("#3A2A52")
const GOLD_COLOR := Color("#FFD24A")
const TEXT_COLOR := Color("#F5F3F5")

const CARD_SIZE := Vector2(288, 92)

var _grid: GridContainer
var _status: Label
var _gold: Label


func _ready() -> void:
	_build()
	_refresh()


func _build() -> void:
	# 底图：MapAtlas 世界地图（比其它场景图高，铺满后轻微裁上下边）
	UI.scene_bg(self, "MapAtlas", {
		"rect": UI.MAP_RECT,
		"tint": Color(0.74, 0.66, 0.86),
		"z": -20,
		"stretch": TextureRect.STRETCH_KEEP_ASPECT_COVERED,
	})
	UI.dim(self, 0.26, -18)
	UI.stage_lighting(self)

	# 顶部标题栏
	var head := UI.header_bar(self, "世界地图",
		"解放领地需要 金币；领地按类型定价（乡镇 100 / 城镇 300 / 城市 600 / 城堡 1500）。",
		Color("#3C5A48"), 66.0)
	head.name = "Header"

	# 金币条（右侧）
	_gold = UI.stat_chip(self, Rect2(940, 76, 300, 46), "金币 0", GOLD_COLOR, 20,
		HORIZONTAL_ALIGNMENT_RIGHT)
	_gold.name = "Gold"

	# 卡片区（4 列 × 288 + 3 × 16 = 1200）
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(40, 132)
	scroll.size = Vector2(1200, 500)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(_grid)

	# 底部状态条
	var hint := "点击卡片支付金币解放领地，下月起获得收益。付费解放没有围城战利品。"
	if ContentDB.is_dlc_enabled():
		hint = "付费解放与围城同样影响张力。北方增加，南方降低，自由领地不变。下月起获得收益。"
	_status = UI.status_bar(self, hint, Rect2(40, 640, 900, 48))
	_status.name = "Status"

	var back := UI.royal_button(self, "返回王座厅", Rect2(966, 640, 220, 48), "royal", 18)
	back.name = "Back"
	back.pressed.connect(GameState.goto_hub)


func _ordered_location_ids() -> Array:
	var ids: Array = []
	for type_name: String in TYPE_ORDER:
		for id: String in ContentDB.locations.keys():
			if id.begins_with("_"):
				continue
			if String(ContentDB.locations[id].get("type", "")) == type_name:
				ids.append(id)
	return ids


func _refresh() -> void:
	_gold.text = "金币 %d" % int(SaveSystem.data.get("gold", 0))
	for child in _grid.get_children():
		child.queue_free()
	for id: String in _ordered_location_ids():
		var loc: Dictionary = ContentDB.get_location(id)
		var liberated := EGS.location_liberated(SaveSystem.data, id)
		var price := int(loc.get("base_price", 100))
		var loc_type := String(loc.get("type", ""))
		var display_type: String = TYPE_ZH.get(loc_type, loc_type)
		var title := _loc_title(id, loc)
		var b := Button.new()
		b.name = "Card_%s" % id
		b.custom_minimum_size = CARD_SIZE
		b.size = CARD_SIZE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 19)
		b.add_theme_constant_override("outline_size", 3)
		b.add_theme_color_override("font_outline_color", Color(0.06, 0.03, 0.09, 0.9))
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.tooltip_text = _loc_tooltip(id, title, display_type)
		if not liberated:
			b.tooltip_text += Siege.tension_hint(loc, SaveSystem.data, ContentDB.get_dlc())
		if liberated:
			var via := EGS.location_source(SaveSystem.data, id)
			var suffix := "已解放" if via != "siege_points" else "已攻占"
			b.text = "%s\n%s · %s" % [title, display_type, suffix]
			b.disabled = true
			_style_card(b, Color(0.22, 0.25, 0.22, 0.88), Color(0.72, 0.76, 0.72, 0.65))
		else:
			b.text = "%s\n%s · %d 金币" % [title, display_type, price]
			_style_card(b, TYPE_TINT.get(loc_type, CARD_COLOR), TEXT_COLOR)
			b.pressed.connect(func() -> void: _on_liberate(id))
		# 卡片插图（城堡，按领地类型取 SiegeAtlas 图）
		UI.castle_icon(b, loc_type.to_lower(),
			Rect2(6, 14, 62, 64),
			Color(1, 1, 1, 0.55) if liberated else TYPE_ICON_TINT.get(loc_type, Color.WHITE), 1)
		_grid.add_child(b)


## DLC 领地显示名覆写（§5.1）；DLC 关闭 / 未覆写 → {}。
func _loc_override(id: String) -> Dictionary:
	var ov: Dictionary = ContentDB.get_locations_override()
	var e = ov.get(id, {})
	return e if e is Dictionary else {}


## 卡片主名：DLC 开启取 display_name_zh（全名），关闭回落 locations.json 的 name。
func _loc_title(id: String, loc: Dictionary) -> String:
	var zh := String(_loc_override(id).get("display_name_zh", ""))
	return zh if not zh.is_empty() else String(loc.get("name_zh", loc.get("name", id)))


## 卡片 tooltip：DLC 开启补「短名（西文名）」一行；关闭时与旧版一致（空 tooltip）。
func _loc_tooltip(id: String, title: String, display_type: String) -> String:
	var o := _loc_override(id)
	if o.is_empty():
		return ""
	var short := String(o.get("name_zh", ""))
	var en := String(o.get("name_en", ""))
	if short.is_empty() and en.is_empty():
		return ""
	return "%s（%s） · %s" % [short if not short.is_empty() else title, en, display_type]


## 卡片九宫格：文字从 x=76 起，给左侧城堡插图让位。
func _style_card(b: Button, tint: Color, fg: Color) -> void:
	var normal := UI.plate_box(tint, 5, 76)
	normal.content_margin_right = 12
	var hover_c := tint.lightened(0.16)
	hover_c.a = minf(1.0, tint.a + 0.03)
	var hover := UI.plate_box(hover_c, 5, 76)
	hover.content_margin_right = 12
	var pressed_c := tint.darkened(0.14)
	var pressed := UI.plate_box(pressed_c, 5, 76)
	pressed.content_margin_right = 12
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", normal)
	b.add_theme_stylebox_override("focus", UI.focus_box())
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color("#FFF2C8"))
	b.add_theme_color_override("font_disabled_color", Color(0.80, 0.84, 0.80, 0.9))


func _on_liberate(id: String, confirmed := false) -> void:
	var loc := ContentDB.get_location(id)
	if not TYPE_ORDER.has(loc.get("type", "")):
		_status.text = "无法解放未知领地。"
		return
	if EGS.location_liberated(SaveSystem.data, id):
		_status.text = "已解放"
		return
	var price := int(loc.get("base_price", 100))
	var gold := int(SaveSystem.data.get("gold", 0))
	if gold < price:
		_status.text = UI.insufficient(price, gold)
		return
	if price >= 1000 and not confirmed:
		var prompt := "花费 %d 金币解放%s，余额将为 %d 金币。" % [price, _loc_title(id, loc), gold - price]
		UI.confirm(self, "解放领地", prompt + Siege.tension_hint(loc, SaveSystem.data, ContentDB.get_dlc()), "确认解放", _on_liberate.bind(id, true))
		return
	SaveSystem.data["gold"] = gold - price
	# 唯一事实源：locations[id].liberated（围城攻占走同一个键）
	var entry := EGS.mark_location_liberated(SaveSystem.data, id, "map")
	entry["price_paid"] = price
	entry["day"] = int(SaveSystem.data.get("day", 1))
	# 战绩镜像：让围城界面看到同一状态（siege_points 保留为战绩记录，不参与"已解放"判定）
	EGS.mirror_siege_capture(SaveSystem.data, id, "map")
	var tension := ContentDB.record_territory_tension(null, String(loc.get("bloc", "")))
	var ids := _ordered_location_ids()
	var achievements := Siege.capture_achievements(SaveSystem.data, EGS.territory_summary(SaveSystem.data, ids.size(), ids))
	SaveSystem.save_game()
	var income := Siege.monthly_yield(id, {}, ContentDB.locations, Days.facility_effects(SaveSystem.data))
	_status.text = "解放%s（-%d 金）　下月起每月 +%d 金 / +%d 晶 / +%d 训练点" % [
		_loc_title(id, loc), price, income.gold, income.kurestal, income.training_point]
	if tension.ok:
		_status.text += "　张力 %+d" % int(tension.applied)
	_status.text += achievements
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameState.goto_hub()
