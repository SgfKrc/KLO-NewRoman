extends Control
## 升级设施界面（UpgradeFacility）—— 按 Ruffle 实拍重做，两级导航。
##
## 原版（tmp/shots/orig/ingame_upgrade_select.png / ingame_upgrade_facility.png / ..._lv2.png）：
##   ① 升级选项：设施卡 / 部队卡两张大地卡（SWF 类 §_-VN§，标题「升级选项」）
##        - 设施卡：「可进行升级」+ 可升级条数（calcAvailableFacUpgrade）
##        - 部队卡：锁定时「需要升级 / 作战总部 / 高级职业」（returnBattleHQLevel() < 1）
##   ② 升级设施：4 行（主管/训练/战斗/任务）× 4 格 + 右栏详情 + 「升级设施 −1500」（SWF 类 §_-0u§）
##        - 每格三态（§_-Xb§）：upgraded 已达成（紫底）/ idle 当前可买（白框）/ locked 未解锁（暗）
##        - 右栏详情 = returnUpgradeDetails 四元组：设施名 / 等级名 / 描述 / 费用
##
## 数据：res://data/upgrade_facility.json（4 线 × 4 级，费用 / 效果 / 存档键为既有事实源）
## 规则：scripts/systems/upgrade_facility_system.gd（纯逻辑，upgrade() 负责扣款）
## 素材：AtlasUpgradeFacility（rect 来自 data/ui_sprites.json，APK UIAtlas 序列化直读）
## 存档：SaveSystem.data[UFS.SAVE_KEY]（唯一事实源，旧键只在系统层读取时兼容）
##
## 注意：图集是英文美术（FACILITIES / UNITS / UPGRADES AVAILABLE / ADMIN…），
##      中文版在原位置覆写文字；这里用同色色块盖住英文再写中文（见 docs/upgrade-facility-ui.md）。

const UFS := preload("res://scripts/systems/upgrade_facility_system.gd")
const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")
const Quests := preload("res://scripts/systems/quest_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")
const ACH_PATH := "res://data/achievements.json"

const SAVE_KEY := UFS.SAVE_KEY
const BGM := "res://assets/audio/TKL2 - The Village.wav"
const SFX_CLICK := "res://assets/audio/Clicked.wav"

const ATLAS := "AtlasUpgradeFacility"

## 两级导航
const STAGE_SELECT := 0
const STAGE_FACILITY := 1

# ── 版式（1280×720）：按实拍 700×480 等比换算后重排 ──────────────
const WIN_RECT := Rect2(56, 8, 1168, 700)
const HDR_H := 58.0
const HINT_RECT := Rect2(84, 74, 1112, 48)
const ROW_TOP := 134.0
const ROW_STEP := 124.0
const ROW_LABEL_W := 166.0
const ROW_LABEL_H := 117.0
const CELL_X := 292.0
const CELL_STEP := 134.0
const CELL_Y_OFF := 10.0
const CELL_W := 98.0
const CELL_H := 88.0
const PANEL_RECT := Rect2(912, 134, 300, 486)
const CARD_SIZE := Vector2(480, 485)
const CARD_Y := 150.0

# 卡面色（取原图实测：设施/部队 idle 卡标题区 #694D92，locked 卡灰 #555555，状态条 #1C1C1C）
const CARD_PURPLE := Color("#694D92")
const STRIP_DARK := Color("#1C1C1C")
const STRIP_GREY := Color("#252525")
const ROW_BAND := Color(0.16, 0.15, 0.17, 0.92)

const COLOR_INK := Color("#150E20")
const COLOR_GOLD := Color("#E1A557")
const COLOR_GOLD_HI := Color("#FFD27F")
const COLOR_TEXT := Color("#F5F3F5")
const COLOR_MUTED := Color("#B6A9C9")
const COLOR_OK := Color("#7FD3A0")
const COLOR_DIM := Color("#8C7FA6")

var _data: Dictionary = {}
var _state: Dictionary = {}
var _gold: int = 0

var _stage: int = STAGE_SELECT
var _sel_cat: String = "admin"
var _sel_tier: int = 1

var _page: Control
var _status: Label
var _gold_label: Label
var _cells: Dictionary = {}      # "admin:1" -> {panel:Panel, icon:TextureRect, btn:Button}
var _detail: Dictionary = {}     # 右栏节点引用


func _ready() -> void:
	AudioBus.play_bgm(load(BGM))
	# 直接运行本场景（不经 boot）时兜底加载存档，保证资源/进度可见
	if SaveSystem.data.is_empty():
		SaveSystem.load_game()
	_data = UFS.load_data()
	if _data.is_empty():
		_show_fatal("设施数据加载失败，请检查游戏文件。")
		return
	_state = _load_state()
	_gold = int(SaveSystem.data.get("gold", 0))
	_build_background()
	_show_stage(STAGE_SELECT)
	UI.guide(self, "facility", "建设王国", "选择设施查看各级效果和费用。行政设施能够开放更多招募地点。", Rect2(156, 302, 382, 102))
	# 已满级的设施线补发成就事件（幂等：已解锁的会被 on_event 跳过）
	_fire_achievements()


func _load_state() -> Dictionary:
	# 读存档统一走系统层：SAVE_KEY 优先，旧键 facilities / upgrade_facility_raw 兼容读取（A3）
	return UFS.state_from_save(SaveSystem.data)


func _save() -> void:
	# 只写 SAVE_KEY 并清掉旧键（单一事实源，不双写）
	UFS.write_to_save(SaveSystem.data, _state)
	SaveSystem.data["gold"] = _gold
	SaveSystem.save_game()


func _build_background() -> void:
	var base := ColorRect.new()
	base.color = COLOR_INK
	base.set_anchors_preset(Control.PRESET_FULL_RECT)
	base.z_index = -30
	add_child(base)
	UI.scene_bg(self, "king_chamber", {"tint": Color(0.58, 0.52, 0.72), "z": -20})
	UI.dim(self, 0.42, -18)
	UI.stage_lighting(self)


# ════════════════════════════════════════════════════════════════
# 两级导航
# ════════════════════════════════════════════════════════════════
func _show_stage(stage: int) -> void:
	_stage = stage
	if _page != null:
		remove_child(_page)
		_page.queue_free()
	_page = Control.new()
	_page.name = "StageSelect" if stage == STAGE_SELECT else "StageFacility"
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_page)
	_cells.clear()
	_detail.clear()
	_status = null
	_gold_label = null
	if stage == STAGE_SELECT:
		_build_select_page()
	else:
		_build_facility_page()


## 打开设施页（选择页「设施」卡）；同时把选中格对准当前可买的那一档（原版 addMe 默认 admin1）。
func _open_facility_page() -> void:
	AudioBus.play_sfx(load(SFX_CLICK))
	_sel_cat = "admin"
	if _sel_cat not in UFS.CATEGORIES:
		_sel_cat = String(UFS.CATEGORIES[0])
	_sel_tier = clampi(UFS.level_of(_state, _sel_cat) + 1, 1, 4)
	if has_node("Guide"):
		$Guide.queue_free()
	_show_stage(STAGE_FACILITY)


func _on_close_select() -> void:
	AudioBus.play_sfx(load(SFX_CLICK))
	GameState.goto_hub()


## 设施页 X = 回到「升级选项」（原版 removeMe 关闭上一层界面）。
func _on_close_facility() -> void:
	AudioBus.play_sfx(load(SFX_CLICK))
	_show_stage(STAGE_SELECT)


# ════════════════════════════════════════════════════════════════
# ① 升级选项（设施 / 部队）
# ════════════════════════════════════════════════════════════════
func _build_select_page() -> void:
	_build_window("升级选项", _on_close_select)
	_build_hint(_ui_str("hint_select", "明智地选择升级会让你赢得更多的胜利。"))
	_build_gold_chip()

	var x0 := WIN_RECT.position.x + (WIN_RECT.size.x - (CARD_SIZE.x * 2.0 + 40.0)) * 0.5
	_build_facility_card(Rect2(x0, CARD_Y, CARD_SIZE.x, CARD_SIZE.y))
	_build_unit_card(Rect2(x0 + CARD_SIZE.x + 40.0, CARD_Y, CARD_SIZE.x, CARD_SIZE.y))

	# 底部：累计效果摘要 + 返回王座厅（原版只有 X；这里保留一条只读摘要，与旧版信息量不丢）
	_status = UI.label(_page, "", Vector2(84, 654), 860.0, 15, COLOR_MUTED)
	UI.button(_page, "返回王座厅", Rect2(1004, 648, 172, 40), "ghost", 17).pressed.connect(_on_close_select)
	_refresh_select_effects()


func _refresh_select_effects() -> void:
	if _stage != STAGE_SELECT or _page == null:
		return
	if _gold_label != null:
		_gold_label.text = "金币  %d" % _gold
	var e := UFS.effects(_state, _data)
	var bits: Array[String] = []
	if int(e["max_tp_bonus"]) > 0:
		bits.append("训练点上限 +%d" % int(e["max_tp_bonus"]))
	if int(e["territory_income_bonus_pct"]) > 0:
		bits.append("领地收入 +%d%%" % int(e["territory_income_bonus_pct"]))
	if float(e["siege_loot_multiplier"]) > 1.0:
		bits.append("围城战利 ×%.1f" % float(e["siege_loot_multiplier"]))
	if float(e["siege_cost_multiplier"]) < 1.0:
		bits.append("围城费用 ×%.1f" % float(e["siege_cost_multiplier"]))
	if float(e["training_effectiveness_multiplier"]) > 1.0:
		bits.append("训练效果 ×%.1f" % float(e["training_effectiveness_multiplier"]))
	if not (e["recruit_places"] as Array).is_empty():
		bits.append("招募地点：" + _places_zh(e["recruit_places"]))
	if not (e["quest_factions"] as Array).is_empty():
		var factions: PackedStringArray = []
		for faction: String in e.quest_factions:
			factions.append(Quests.faction_name(faction, ContentDB.get_dlc()))
		bits.append("任务线：" + "、".join(factions))
	if bool(e["unlock_class_upgrades"]):
		bits.append("职业升级已解锁")
	if bool(e["unlock_final_class_advancements"]):
		bits.append("最终进阶已解锁")
	var done := UFS.upgraded_count(_state)
	var full := UFS.fully_upgraded_categories(_state, _data)
	_status.text = "已升级 %d / 16 级    ·    满级设施 %d / 4" % [done, full]
	if not bits.is_empty():
		_status.text += "    ·    悬停查看全部效果"
		_status.mouse_filter = Control.MOUSE_FILTER_STOP
		_status.tooltip_text = "\n".join(bits)


## 设施卡（原版 ui_upgsel_fac_idle：「FACILITIES / UPGRADES AVAILABLE」+ 数字）。
func _build_facility_card(rect: Rect2) -> void:
	UI.pic(_page, ATLAS, "ui_upgsel_fac_idle", rect)
	# 标题：盖住英文 FACILITIES 的位置写中文（两段色块逼近卡标题区的竖向渐变）
	_cover_card_title(rect, false)
	var t := UI.label(_page, _ui_str("fac_card_title", "设施"),
		rect.position + Vector2(182, 196), 262.0, 40, COLOR_TEXT,
		HORIZONTAL_ALIGNMENT_CENTER, 3)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 状态条：盖住英文 UPGRADES AVAILABLE，写「可进行升级」+ 条数
	var strip := ColorRect.new()
	strip.color = STRIP_DARK
	strip.position = rect.position + Vector2(26, 330)
	strip.size = Vector2(426, 128)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(strip)
	UI.label(_page, _ui_str("fac_card_state", "可进行升级"),
		rect.position + Vector2(26, 344), 426.0, 20, Color(0.86, 0.84, 0.90),
		HORIZONTAL_ALIGNMENT_CENTER, 2)
	var n := UFS.available_upgrade_count(_state, _data, _gold)
	UI.label(_page, str(n), rect.position + Vector2(26, 374), 426.0, 46,
		COLOR_GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER, 3).name = "FacilityCount"
	# 整卡点击区
	var btn := _overlay_button(rect, "fac")
	btn.pressed.connect(_open_facility_page)


## 卡标题带：卡图标题区是竖向渐变（实测紫卡 y176 (109,80,150) → y262 (100,72,140)，
## 灰卡 90 → 79；横向几乎均匀）。按 4 段纯色逼近，接缝色差 ≤2 不可见。
func _cover_card_title(rect: Rect2, grey: bool) -> void:
	var colors: Array = [
		Color8(90, 90, 90) if grey else Color8(109, 80, 150),
		Color8(87, 87, 87) if grey else Color8(107, 78, 148),
		Color8(84, 84, 84) if grey else Color8(104, 75, 144),
		Color8(80, 80, 80) if grey else Color8(100, 72, 140),
	]
	var seg := 21.5
	for i in 4:
		var band := ColorRect.new()
		band.color = colors[i]
		band.position = rect.position + Vector2(182, 176.0 + float(i) * seg)
		band.size = Vector2(262, ceil(seg))
		band.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_page.add_child(band)


## 部队卡：锁定态（原版 ui_upgsel_unit_locked）或已开放态（battle Lv1 起）。
func _build_unit_card(rect: Rect2) -> void:
	var unlocked := UFS.level_of(_state, "battle") >= 1
	UI.pic(_page, ATLAS, "ui_upgsel_unit_idle" if unlocked else "ui_upgsel_unit_locked", rect)
	_cover_card_title(rect, not unlocked)
	var t := UI.label(_page, _ui_str("unit_card_title", "部队"),
		rect.position + Vector2(182, 196), 262.0, 40, Color(0.80, 0.80, 0.80),
		HORIZONTAL_ALIGNMENT_CENTER, 3)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var strip := ColorRect.new()
	strip.color = STRIP_DARK if unlocked else STRIP_GREY
	strip.position = rect.position + Vector2(26, 330)
	strip.size = Vector2(426, 128)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(strip)
	if unlocked:
		UI.label(_page, _ui_str("fac_card_state", "可进行升级"),
			rect.position + Vector2(26, 344), 426.0, 20, Color(0.86, 0.84, 0.90),
			HORIZONTAL_ALIGNMENT_CENTER, 2)
		UI.label(_page, "职业进阶", rect.position + Vector2(26, 381), 426.0, 32,
			Color(0.80, 0.78, 0.86), HORIZONTAL_ALIGNMENT_CENTER, 3)
	else:
		var lines := ["需要升级", UFS.panel_title(_data, "battle"), "达到 1 级后开放"]
		var ys := [344.0, 372.0, 402.0]
		var colors := [Color(0.74, 0.73, 0.78), COLOR_TEXT, COLOR_GOLD_HI]
		var sizes := [17, 20, 22]
		for i in mini(lines.size(), 3):
			UI.label(_page, String(lines[i]), rect.position + Vector2(26, float(ys[i])),
				426.0, int(sizes[i]), colors[i], HORIZONTAL_ALIGNMENT_CENTER, 2)
	# 点击区：锁定态给提示，不进入（原版 lockedMC 无点击响应）
	var btn := _overlay_button(rect, "unit")
	btn.pressed.connect(_on_unit_card.bind(unlocked))


func _on_unit_card(unlocked: bool) -> void:
	AudioBus.play_sfx(load(SFX_CLICK))
	if unlocked:
		GameState.goto_scene("res://scenes/classadv.tscn")
	else:
		var lv := UFS.level_of(_state, "battle")
		_status.text = "将战斗总部升至 1 级即可进入职业进阶，当前为 %d 级。" % lv


## 整块透明点击区（卡/按钮的命中面）；不挡子节点绘制。
func _overlay_button(rect: Rect2, node_name: String) -> Button:
	var b := Button.new()
	b.name = "Hit_" + node_name
	b.position = rect.position
	b.size = rect.size
	b.custom_minimum_size = rect.size
	b.flat = true
	b.text = ""
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("focus", UI.focus_box())
	_page.add_child(b)
	return b


# ════════════════════════════════════════════════════════════════
# ② 升级设施（4 行 × 4 格 + 右栏）
# ════════════════════════════════════════════════════════════════
func _build_facility_page() -> void:
	_build_window("升级设施", _on_close_facility)
	_build_hint(_ui_str("hint_facility", "拥有更多的设施会带来更多的联赛荣耀。"))
	_build_gold_chip()

	var cats: Array = UFS.categories_of(_data)
	for i in cats.size():
		var cat: Dictionary = cats[i]
		var cid := String(cat.get("id", ""))
		var y := ROW_TOP + float(i) * ROW_STEP
		_build_row_band(y)
		_build_row_label(cid, y)
		for t in range(1, 5):
			_build_cell(cid, t, y)

	_build_detail_panel()
	_status = UI.label(_page, "", Vector2(84, 652), 1112.0, 15, COLOR_MUTED)
	UI.button(_page, "返回王座厅", Rect2(1004, 646, 172, 40), "ghost", 17).pressed.connect(_on_close_select)
	_refresh_facility()


## 行底板：原版每行是一条从行标签贯穿到最后一格的深灰横条（格嵌在条上）。
func _build_row_band(y: float) -> void:
	var band := Panel.new()
	band.name = "RowBand"
	band.position = Vector2(84, y + 3.0)
	band.size = Vector2(722, 110)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", _solid_style(ROW_BAND, 6))
	_page.add_child(band)


## 行标签：图集 ui_upgfac_upgpanel_*（紫底 + 图标 + 英文）只取图标区，
## 紫色底板与中文标签自绘 —— 原版英文（ADMIN/TRAINING/…）不去拼，中文版同位置就是中文。
func _build_row_label(cid: String, y: float) -> void:
	var rect := Rect2(84, y, ROW_LABEL_W, ROW_LABEL_H)
	var plate := Panel.new()
	plate.name = "RowLabel"
	plate.position = rect.position
	plate.size = rect.size
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color8(94, 69, 128)
	sb.set_corner_radius_all(4)
	plate.add_theme_stylebox_override("panel", sb)
	_page.add_child(plate)

	var sprite := UFS.row_sprite(_data, cid)
	if not sprite.is_empty():
		var icon_tex := _sub_sprite(sprite, Rect2(24, 8, 116, 62))
		if icon_tex != null:
			var icon := TextureRect.new()
			icon.name = "RowIcon"
			icon.texture = icon_tex
			icon.position = rect.position + Vector2(0, 8)
			icon.size = Vector2(ROW_LABEL_W, 62)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_page.add_child(icon)

	var sep := ColorRect.new()
	sep.color = Color(0, 0, 0, 0.18)
	sep.position = rect.position + Vector2(12, 76)
	sep.size = Vector2(ROW_LABEL_W - 24.0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(sep)

	UI.label(_page, UFS.row_label(_data, cid), rect.position + Vector2(4, 82),
		ROW_LABEL_W - 8.0, 22, COLOR_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 3)


## 单格：底板（三态配色）+ 图集图标（_i 亮 / _u 暗）+ 点击。
func _build_cell(cid: String, tier: int, row_y: float) -> void:
	var key := "%s:%d" % [cid, tier]
	var pos := Vector2(CELL_X + float(tier - 1) * CELL_STEP, row_y + CELL_Y_OFF)
	var panel := Panel.new()
	panel.name = "Cell_%s_%d" % [cid, tier]
	panel.position = pos
	panel.size = Vector2(CELL_W, CELL_H)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _cell_style(UFS.TIER_LOCKED, false))
	_page.add_child(panel)

	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.position = Vector2(6, 6)
	icon.size = Vector2(CELL_W - 12.0, CELL_H - 12.0)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(icon)

	var btn := Button.new()
	btn.name = "Hit_%s_%d" % [cid, tier]
	btn.position = pos
	btn.size = Vector2(CELL_W, CELL_H)
	btn.flat = true
	btn.text = ""
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		btn.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(_on_pick.bind(cid, tier))
	_page.add_child(btn)

	# 格间箭头（原版格与格之间的橙色 ▶）
	if tier < 4:
		var arrow := UI.label(_page, "▶", Vector2(pos.x + CELL_W + 2.0, pos.y + CELL_H * 0.5 - 13.0),
			30.0, 16, Color("#F2A93B"), HORIZONTAL_ALIGNMENT_CENTER)
		arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_cells[key] = {"panel": panel, "icon": icon, "btn": btn, "cid": cid, "tier": tier}


func _cell_style(state: String, selected: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(7)
	match state:
		UFS.TIER_UPGRADED:
			sb.bg_color = Color("#6B4C9E")
		UFS.TIER_IDLE:
			sb.bg_color = Color("#3A3444")
		_:
			sb.bg_color = Color(0.11, 0.09, 0.15, 0.86)
	sb.border_color = Color("#2A2233")
	sb.set_border_width_all(1)
	if selected:
		sb.border_color = COLOR_GOLD_HI
		sb.set_border_width_all(3)
	return sb


func _build_detail_panel() -> void:
	UI.pic(_page, ATLAS, "ui_upg_upginfo_bg", PANEL_RECT)
	var px := PANEL_RECT.position.x
	var py := PANEL_RECT.position.y

	var icon := TextureRect.new()
	icon.name = "DetailIcon"
	icon.position = Vector2(px + 85.0, py + 30.0)
	icon.size = Vector2(130, 117)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(icon)
	_detail["icon"] = icon

	_detail["name"] = UI.label(_page, "", Vector2(px + 10, py + 158), 280.0, 24,
		COLOR_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 3)
	_detail["tier"] = UI.label(_page, "", Vector2(px + 10, py + 192), 280.0, 17,
		COLOR_GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER, 2)

	var desc := UI.label(_page, "", Vector2(px + 20, py + 222), 260.0, 14, COLOR_TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size = Vector2(260, 96)
	desc.custom_minimum_size = Vector2(260, 96)
	_detail["desc"] = desc

	_detail["tag"] = UI.label(_page, "", Vector2(px + 10, py + 322), 280.0, 14,
		COLOR_MUTED, HORIZONTAL_ALIGNMENT_CENTER, 2)

	# 升级按钮：底图 upgfacbtn_*（on 橙 / idle 紫 / unav 灰），上面写字
	var btn := Button.new()
	btn.name = "ConfirmUpgrade"
	btn.position = Vector2(px + 17.0, py + 352.0)
	btn.size = Vector2(266, 114)
	btn.custom_minimum_size = Vector2(266, 114)
	btn.flat = true
	btn.text = ""
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		btn.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(_on_confirm_pressed)
	_page.add_child(btn)

	var plate := TextureRect.new()
	plate.name = "Plate"
	plate.position = Vector2(8, 8)
	plate.size = Vector2(78, 92)
	plate.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	plate.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 图集按钮自带英文「UPGRADE FACILITY」：只保留左侧图标，右半用纯色底重绘中文
	plate.texture = _sub_sprite("ui_upgfac_upgfacbtn_on", Rect2(8, 10, 78, 92))
	btn.add_child(plate)
	_detail["plate"] = plate

	var panel := Panel.new()
	panel.name = "Bg"
	panel.position = Vector2.ZERO
	panel.size = Vector2(266, 108)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _button_style(true))
	btn.add_child(panel)
	btn.move_child(panel, 0)
	_detail["bg"] = panel

	# 图集按钮自带英文「UPGRADE FACILITY」：只保留左侧图标，右半用纯色底重绘中文
	# （覆盖块会和按钮渐变产生接缝，所以改成自绘底板 + 裁切图标）
	var label := Label.new()
	label.name = "Caption"
	label.position = Vector2(86, 20)
	label.size = Vector2(172, 38)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", Color("#FFF6E2"))
	label.add_theme_color_override("font_outline_color", Color(0.35, 0.16, 0.02, 0.9))
	label.add_theme_constant_override("outline_size", 4)
	btn.add_child(label)
	_detail["caption"] = label

	var price := Label.new()
	price.name = "Price"
	price.position = Vector2(150, 84)
	price.size = Vector2(100, 24)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	price.mouse_filter = Control.MOUSE_FILTER_IGNORE
	price.add_theme_font_size_override("font_size", 16)
	price.add_theme_color_override("font_color", Color("#FFE7B0"))
	price.add_theme_color_override("font_outline_color", Color(0.35, 0.16, 0.02, 0.9))
	price.add_theme_constant_override("outline_size", 3)
	btn.add_child(price)
	_detail["price"] = price

	var up := UI.label(_page, "已升级", Vector2(px + 48, py + 386), 205, 22, COLOR_OK, HORIZONTAL_ALIGNMENT_CENTER)
	up.name = "Upgraded"
	up.size.y = 49
	up.add_theme_stylebox_override("normal", _solid_style(STRIP_DARK, 6))
	up.visible = false
	_detail["upgraded"] = up

	_detail["btn"] = btn


func _refresh_facility() -> void:
	if _stage != STAGE_FACILITY or _page == null:
		return
	if _gold_label != null:
		_gold_label.text = "金币  %d" % _gold

	# 格子三态 + 选中高亮
	for cat: Dictionary in UFS.categories_of(_data):
		var cid := String(cat.get("id", ""))
		for t in range(1, 5):
			var cell: Dictionary = _cells.get("%s:%d" % [cid, t], {})
			if cell.is_empty():
				continue
			var st := UFS.tier_state(_state, cid, t)
			var selected := cid == _sel_cat and t == _sel_tier
			(cell["panel"] as Panel).add_theme_stylebox_override("panel", _cell_style(st, selected))
			var it := UFS.item_at(_data, cid, t)
			var base := String(it.get("icon_sprite", ""))
			if not base.is_empty():
				var tex := UI.sprite_from(ATLAS, base + ("_u" if st == UFS.TIER_LOCKED else "_i"))
				(cell["icon"] as TextureRect).texture = tex
				(cell["icon"] as TextureRect).modulate = Color.WHITE if st != UFS.TIER_LOCKED \
					else Color(1, 1, 1, 0.55)
			(cell["btn"] as Button).disabled = st == UFS.TIER_LOCKED
			(cell["btn"] as Button).mouse_default_cursor_shape = \
				Control.CURSOR_ARROW if st == UFS.TIER_LOCKED else Control.CURSOR_POINTING_HAND

	_refresh_detail()


func _effect_text(item: Dictionary) -> String:
	var effect: Dictionary = item.get("effect", {})
	match effect.get("kind", ""):
		"unlock_quest_faction":
			return "解锁「%s」任务线。" % Quests.faction_name(effect.faction, ContentDB.get_dlc())
		"unlock_class_upgrades":
			return "解锁职业升级。"
	return item.get("description_zh", "")


func _refresh_detail() -> void:
	if _detail.is_empty():
		return
	var d := UFS.tier_details(_state, _data, _sel_cat, _sel_tier)
	var cost := int(d["cost"])
	var st := String(d["state"])
	var it: Dictionary = d["item"]

	# 大图标 + 文字
	var base := String(it.get("icon_sprite", ""))
	if not base.is_empty():
		(_detail["icon"] as TextureRect).texture = UI.sprite_from(ATLAS, base + "_i")
	else:
		(_detail["icon"] as TextureRect).texture = null
	(_detail["name"] as Label).text = UFS.panel_title(_data, _sel_cat)
	(_detail["tier"] as Label).text = "%d 级 · %s" % [_sel_tier, String(it.get("title_zh", ""))]
	(_detail["desc"] as Label).text = _effect_text(it)
	(_detail["desc"] as Label).add_theme_color_override("font_color", COLOR_TEXT)

	var btn: Button = _detail["btn"]
	var plate: TextureRect = _detail["plate"]
	var caption: Label = _detail["caption"]
	var price: Label = _detail["price"]
	var up: Label = _detail["upgraded"]

	if st == UFS.TIER_UPGRADED:
		# 已达成：原版隐藏按钮、显示「已升级」
		btn.visible = false
		up.visible = true
		(_detail["tag"] as Label).text = "本级效果已生效"
		(_detail["tag"] as Label).add_theme_color_override("font_color", COLOR_OK)
		return

	up.visible = false
	if st == UFS.TIER_LOCKED:
		# 未解锁：原版同样隐藏按钮
		btn.visible = false
		(_detail["tag"] as Label).text = "需要先升到 %d 级" % (_sel_tier - 1)
		(_detail["tag"] as Label).add_theme_color_override("font_color", COLOR_DIM)
		return

	# 当前可买（idle）
	btn.visible = true
	var afford := _gold >= cost
	btn.disabled = not afford
	(_detail["bg"] as Panel).add_theme_stylebox_override("panel", _button_style(afford))
	plate.texture = _sub_sprite("ui_upgfac_upgfacbtn_on" if afford else "ui_upgfac_upgfacbtn_unav",
		Rect2(8, 10, 78, 92))
	caption.text = _ui_str("confirm_upgrade", "升级设施")
	caption.add_theme_color_override("font_color",
		Color("#FFF6E2") if afford else Color(0.86, 0.86, 0.86))
	price.text = "−%d" % cost
	price.add_theme_color_override("font_color",
		Color("#FFE7B0") if afford else Color(0.80, 0.80, 0.80))
	if afford:
		(_detail["tag"] as Label).text = "花费 %d 金币可升至 %d 级" % [cost, _sel_tier]
		(_detail["tag"] as Label).add_theme_color_override("font_color", COLOR_GOLD_HI)
	else:
		(_detail["tag"] as Label).text = "金币不足（还差 %d）" % maxi(0, cost - _gold)
		(_detail["tag"] as Label).add_theme_color_override("font_color", COLOR_MUTED)


func _build_gold_chip() -> void:
	UI.pic(_page, ATLAS, "ui_upgfac_resource_bar", Rect2(996, 82, 140, 32))
	UI.pic(_page, "GenericWindowAtlas", "lobby_top_bar_resources_gold",
		Rect2(1002, 84, 24, 26))
	_gold_label = UI.label(_page, "金币  %d" % _gold, Vector2(1032, 84), 110.0, 16,
		COLOR_GOLD_HI, HORIZONTAL_ALIGNMENT_LEFT, 2)


# ════════════════════════════════════════════════════════════════
# 交互
# ════════════════════════════════════════════════════════════════
func _on_pick(cid: String, tier: int) -> void:
	var st := UFS.tier_state(_state, cid, tier)
	if st == UFS.TIER_LOCKED:
		return
	AudioBus.play_sfx(load(SFX_CLICK))
	_sel_cat = cid
	_sel_tier = tier
	_refresh_facility()


func _on_confirm_pressed() -> void:
	var price := UFS.next_cost(_state, _data, _sel_cat)
	if price >= 1000 and price <= _gold:
		UI.confirm(self, "升级设施", "花费 %d 金币升级%s，余额将为 %d 金币。" % [price, UFS.panel_title(_data, _sel_cat), _gold - price], "确认升级", _on_upgrade.bind(_sel_cat, _sel_tier))
	else:
		_on_upgrade(_sel_cat, _sel_tier)


## 升级：cid 缺省用当前选中线（保留无参调用）；tier 仅用于选中态，不改变系统规则。
## 兼容旧测试：_on_upgrade("admin") 直接升 admin 的下一级。
func _on_upgrade(cid: String = "", tier: int = -1) -> void:
	if cid.is_empty():
		cid = _sel_cat
	AudioBus.play_sfx(load(SFX_CLICK))
	var r := UFS.upgrade(_state, _data, cid, _gold)
	if not bool(r.get("ok", false)):
		var reason := String(r.get("reason", ""))
		var msg := "无法升级"
		match reason:
			"max_level":
				msg = "%s 已满级（4/4）" % UFS.panel_title(_data, cid)
			"not_enough_gold":
				msg = UI.insufficient(UFS.next_cost(_state, _data, cid), _gold)
			"unknown_category", "no_category_data":
				msg = "未找到该设施的升级信息。"
		_set_status(msg)
		return
	_state = r["state"]
	_gold = int(r["gold"])
	_sel_cat = cid
	_sel_tier = clampi(UFS.level_of(_state, cid), 1, 4)
	if tier >= 1:
		_sel_tier = clampi(tier, 1, 4)
	var it: Dictionary = r.get("item", {})
	var unlocked := _fire_achievements(false)
	_save()
	_set_status("%s已升至 %d 级「%s」，花费 %d 金币%s" % [
		UFS.panel_title(_data, cid), int(r["level"]), String(it.get("title_zh", "")),
		int(r["cost"]), "" if unlocked.is_empty() else "　成就解锁：%s" % "、".join(unlocked)])
	if _stage == STAGE_FACILITY:
		_refresh_facility()
	else:
		# 选择页（或测试直接调用）：只刷新卡上的可升级条数与摘要
		_refresh_select_effects()


func _set_status(msg: String) -> void:
	if _status != null and is_instance_valid(_status):
		_status.text = msg


# ════════════════════════════════════════════════════════════════
# 通用构建
# ════════════════════════════════════════════════════════════════
## 纯色圆角底板（行条 / 标题条这些没有原版九宫格图的块）。
func _solid_style(color: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	return sb


## 升级按钮底板（原版 upgfacbtn_on 橙 #FFB800 / unav 灰 #4D4D4D，圆角 6）。
func _button_style(afford: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#FFB800") if afford else Color("#4D4D4D")
	sb.set_corner_radius_all(6)
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


## 从图集 sprite 里再裁一块子图（原版按钮/行标签的英文区要去掉，只留图标）。
func _sub_sprite(sprite: String, sub: Rect2) -> AtlasTexture:
	var r := UI.sprite_rect(ATLAS, sprite)
	if r.size() != 4:
		return null
	return UI.region("res://assets/ui/" + ATLAS + ".png",
		Rect2(float(r[0]) + sub.position.x, float(r[1]) + sub.position.y, sub.size.x, sub.size.y))


## 紫色标题条：紫底 + 底部一道亮线（贴原版窗口标题条的渐变感）。
func _title_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#6B4C8F")
	sb.set_corner_radius_all(4)
	sb.border_width_bottom = 2
	sb.border_color = Color(0.94, 0.85, 1.0, 0.5)
	return sb


## 原版大窗口：深色窗 + 紫色标题条 + 右上橙色关闭条（X 回上一层）。
func _build_window(title: String, on_close: Callable) -> void:
	var win := Panel.new()
	win.name = "Window"
	win.position = WIN_RECT.position
	win.size = WIN_RECT.size
	win.mouse_filter = Control.MOUSE_FILTER_IGNORE
	win.add_theme_stylebox_override("panel", UI.window_box(Color(0.16, 0.12, 0.22, 0.97), 7, 16))
	_page.add_child(win)

	var hdr := Panel.new()
	hdr.name = "TitleBar"
	hdr.position = WIN_RECT.position + Vector2(12, 8)
	hdr.size = Vector2(WIN_RECT.size.x - 24.0, HDR_H)
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 原版标题条是紫色渐变；这里用纯紫 + 底边亮线（Headers 贴图是红色渐变，tint 拉不成紫）
	hdr.add_theme_stylebox_override("panel", _title_style())
	_page.add_child(hdr)

	var t := UI.label(_page, title, WIN_RECT.position + Vector2(34, 18), 700.0, 28,
		COLOR_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 4)
	t.name = "Title"

	# 关闭条（GenericWindowAtlas 的橙色 X）
	var close_rect := Rect2(WIN_RECT.position.x + WIN_RECT.size.x - 126.0, WIN_RECT.position.y + 8.0, 100.0, 59.0)
	UI.pic(_page, "GenericWindowAtlas", "uui_top_close_bar", close_rect)
	var close_btn := Button.new()
	close_btn.name = "Close"
	close_btn.position = close_rect.position
	close_btn.size = close_rect.size
	close_btn.flat = true
	close_btn.text = ""
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		close_btn.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.pressed.connect(on_close)
	_page.add_child(close_btn)


## 提示条：原版 uui_top_helpbar（灰条）通栏 + 左侧 ! 标记 + 一行灰字。
func _build_hint(text: String) -> void:
	var bar := UI.pic(_page, ATLAS, "uui_top_helpbar_grey", HINT_RECT)
	if bar != null:
		bar.stretch_mode = TextureRect.STRETCH_SCALE
	var mark := UI.label(_page, "!", HINT_RECT.position + Vector2(10, 6), 24.0, 22,
		Color(0.86, 0.82, 0.90), HORIZONTAL_ALIGNMENT_CENTER, 2)
	mark.name = "HintMark"
	UI.label(_page, text, HINT_RECT.position + Vector2(40, 14), HINT_RECT.size.x - 200.0, 15,
		Color(0.84, 0.80, 0.88, 0.94), HORIZONTAL_ALIGNMENT_LEFT, 1).name = "Hint"


# ════════════════════════════════════════════════════════════════
# 成就钩子（AddAchievementCount 语义）：某条线满级 → facility_maxed{facility}；
## 四条线全满 → facility_maxed{facility:"all"}（U5 Well Adorned）。
## 原版 Upgrade() 末尾调 CheckAchievementUnlock()（见 upgrade_facility_system.gd 的 achievement_check 标记）。
# ════════════════════════════════════════════════════════════════
func _fire_achievements(persist: bool = true) -> Array:
	var ach_data := _load_json(ACH_PATH)
	if ach_data.is_empty():
		return []
	var events: Array = []
	for cid: String in UFS.CATEGORIES:
		if UFS.is_max(_state, _data, cid):
			events.append({"event": "facility_maxed", "ctx": {"facility": cid}})
	if UFS.fully_upgraded_categories(_state, _data) >= UFS.CATEGORIES.size():
		events.append({"event": "facility_maxed", "ctx": {"facility": "all"}})
	if events.is_empty():
		return []
	var ast := AchievementSystem.load_state(ach_data, SaveSystem.data)
	var r := AchievementSystem.on_events(ast, ach_data, events)
	if not (r["advanced"] as Array).is_empty():
		AchievementSystem.save_state(r["state"], SaveSystem.data)
		if persist:
			SaveSystem.save_game()
	return AchievementSystem.display_names(ach_data, r.unlocked)


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _on_back() -> void:
	GameState.goto_hub()


# ── data.ui 取值（缺 JSON 段时的兜底）─────────────────────────
func _ui_str(key: String, fallback: String = "") -> String:
	var ui: Variant = _data.get("ui", {})
	if not (ui is Dictionary):
		return fallback
	return String((ui as Dictionary).get(key, fallback))


## 招募地点英文 id → 中文（RecruitmentPlace 语义，UI 展示用）
func _places_zh(places: Array) -> String:
	const ZH := {"forest": "森林", "mountain": "山地", "city": "城市", "village": "乡镇"}
	var out: Array[String] = []
	for p in places:
		out.append(String(ZH.get(String(p), String(p))))
	return "、".join(out)


func _show_fatal(msg: String) -> void:
	var l := UI.label(self, msg, Vector2(48, 48), 1000.0, 22, Color("#FF8A6B"))
	l.name = "Fatal"


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _stage == STAGE_FACILITY:
			_on_close_facility()
		else:
			_on_close_select()
