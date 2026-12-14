extends Control
## 训练场（第三轮还原，对齐 tmp/shots/orig/ingame_training.png）。
##
## 原版结构（截图直读 + 反汇编）：
##   顶部：训练点数 15/15 + ? 帮助；左侧 LV 盾徽 / 单位名 / 立绘 / 四维（力体智敏 + ↑）/
##   训练进度条 N/N；右侧「基础训练 / 强化训练」页签 × 6 训练项网格 + 「进行训练」。
##
## 左侧立绘（第四轮）：原版是 TRISTAN 在选中训练项下的动作 sprite —— APK 已拆成
## `ui_trpr_training_sprites_<basic|advance>_<enum>_<variant>.png`（256² RGBA，12 项 × 47 变体）。
## 全量复制到 res://assets/ui/training/，由 data/training.json 每项的 `sprite_pattern` +
## 顶层 `sprite_map`（单位→变体）驱动；立绘随选中训练项切换（基础页签 basic / 强化 advance）。
##
## 数据语义（第三轮澄清，见 data/training.json 的 _meta）：
##   12 个训练项 = `TraningEnum`（Rest/Gym/Read/Dance/Swim/Travel/Swordplay/Equestrian/
##   Debate/Chess/Wrestle/Hunting），**索引即 trainingDays/trainingTP 下标**：
##   「休息」= 0 号 = 0 天 / 0 TP（截图默认选中且进度 0/0 正是它），基础 5 项 6~9 天，
##   强化 6 项 12~15 天。故旧版「12 档等级曲线」实为 12 个训练项的时长/消耗。
##
## 流程（保留 B1/B5/B6 接线）：
##   选训练项 → 「进行训练」= TrainingSystem.start_training（扣 TP、置 is_in_training）
##   → 「推进 1 天」= DayLoopSystem.tick_day（日历 + DaysTrained + 每日 XP）
##   → 训练第 N 天命中该项里程碑 → TrainingSystem.settle_day 加四维经验（满 req 属性 +1）
##   → 满 N 天结业。进阶 / 进入战斗 / 保存返回全部保留。
##
## 字段兼容：`_labels`、`_plan_label`、`_btn_train`、`_promote_box`、`_on_train`、
## `_on_day`、`_on_promote`、`_on_back` 保持旧名（测试与旧调用依赖）。

const TrainingSystem := preload("res://scripts/systems/training_system.gd")
const DayLoopSystem := preload("res://scripts/systems/day_loop_system.gd")
const UpgradeFacilitySystem := preload("res://scripts/systems/upgrade_facility_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")

const UNIT_ID := "archer"
const XP_PER_DAY := 50            # 等级 XP 基准（占位；× 训练设施效果倍率）
const BGM := "res://assets/audio/TKL2 - The Village.wav"
const SFX_TRAIN := "res://assets/audio/Clicked.wav"
const SFX_PROMOTE := "res://assets/audio/ClassAdvanced.wav"

const COLOR_BG := Color("#33204A")
const COLOR_TEXT := Color("#F5F3F5")
const COLOR_STATUS := Color("#FFD27F")
const ROW_ALT := Color(0.0, 0.0, 0.0, 0.16)
const CARD_FILL := Color(0.55, 0.47, 0.70, 0.85)      # 未选卡片（原版浅紫）
const CARD_FILL_HOVER := Color(0.66, 0.57, 0.82, 0.95)
const CARD_SELECTED := Color("#FEBD00")                 # 选中橙（原版 #FEBD00）
const CARD_TEXT := Color("#FFFFFF")
## 卡面图标（原版 SWF 矢量）的染色：未选中浅紫（原版卡面同色），选中纯白（原版橙底白图标）。
const ICON_IDLE := Color(0.72, 0.62, 0.87, 0.95)
const ICON_ON := Color(1.0, 1.0, 1.0, 0.97)
## 四维在 UI 上的排列顺序（原版截图：力 / 体 / 智 / 敏）；
## 逻辑顺序（statType 枚举）仍是 STAT_ORDER：0=体 1=力 2=智 3=敏。
const STAT_UI_ORDER := ["strength", "stamina", "intelligence", "agility"]

## ── 几何 ──
const HEADER_H := 66.0
const TP_BAR := Rect2(36, 70, 1208, 30)
const LEFT_RECT := Rect2(36, 104, 452, 502)
const RIGHT_RECT := Rect2(496, 104, 748, 502)
const FOOTER_Y := 636.0

const LV_POS := Vector2(52, 116)
const NAME_POS := Vector2(52, 186)
const PORTRAIT_RECT := Rect2(56, 250, 262, 236)
## 训练立绘原尺寸（原版 Atlas/TrainingSprites 的 sprite 是 256²，内容 bbox ≈126×157；
## 1:1 显示与原版截图同尺度，见 tmp/shots/orig/ingame_training.png）
const PORTRAIT_TEX_SIZE := 256.0
const STATS_X := 336.0
const STATS_Y := 190.0
const STAT_ROW_H := 62.0
const PROGRESS_RECT := Rect2(56, 498, 404, 18)

const TAB_RECT := Rect2(508, 116, 362, 44)
const GRID_ORIGIN := Vector2(508, 168)
const CARD_SIZE := Vector2(360, 118)
const CARD_GAP := Vector2(20, 6)
const APPLY_RECT := Rect2(508, 540, 732, 44)

const Party := preload("res://scripts/systems/party_system.gd")
const Picker := preload("res://scripts/ui/party_picker.gd")
var _member := ""
var _unit_state: Dictionary = {}
var _info: Dictionary = {}
var _labels: Dictionary = {}
var _chips: Dictionary = {}
var _promote_box: HBoxContainer
var _facility_state: Dictionary = {}
var _facility_data: Dictionary = {}

var _group: String = "basic"
var _selected_type: int = 0          # 原版默认选中「休息」（0 号 = 0 天 / 0 TP）
var _tab_buttons: Dictionary = {}
var _card_panels: Dictionary = {}
var _card_buttons: Dictionary = {}
var _card_icons: Dictionary = {}
var _card_nodes: Dictionary = {}
var _progress_fill: ColorRect
var _portrait_tex: TextureRect
var _portrait_fallback: Node
var _plan_label: Label
var _btn_train: Button
var _help_open := false


func _ready() -> void:
	AudioBus.play_bgm(load(BGM))
	# 从存档槽读进度（直接从本场景启动时 boot 没跑过，这里兜底）
	if SaveSystem.data.is_empty():
		SaveSystem.load_game()
	_facility_data = UpgradeFacilitySystem.load_data()
	_load_state()
	_build_ui()
	_refresh()
	UI.guide(self, "training", "安排训练", "可切换队员，给多人分别安排训练，再回王座厅一起推进。训练点每月恢复，结业会暂停日程。", Rect2(980, 67, 164, 38))


func _load_state() -> void:
	# 直接从本场景启动（不经 boot）时 ContentDB 尚未 load_all，兜底加载一次
	if not ContentDB.loaded:
		ContentDB.load_all()
	_facility_state = UpgradeFacilitySystem.state_from_save(SaveSystem.data)
	_member = Party.selected(SaveSystem.data)
	var saved: Dictionary = Party.members(SaveSystem.data).get(_member, {"unit_id": UNIT_ID})
	_info = ContentDB.get_unit(String(saved.get("base_class", saved.unit_id)))
	_unit_state = Party.normalized(saved, _info)
	_selected_type = clampi(int(_unit_state.get("training_type", 0)), 0, 11)
	_group = "adv" if TrainingSystem.item_group(_selected_type) == "adv" else "basic"


## ── 骨架 ──────────────────────────────────────────────────
func _build_ui() -> void:
	_build_background()
	# 标题条只留标题（原版这一带是「训练点数」行；说明信息放到 TP 行与状态行）
	var head := UI.header_bar(self, "训练场", "", Color("#6B4A8C"), HEADER_H)
	head.name = "Header"
	var title := head.get_node_or_null("Title") as Label
	if title != null:
		title.add_theme_font_size_override("font_size", 26)

	# 训练点数行（原版：训练点数 15/15 + ? 帮助）
	var tp_panel := UI.panel(self, TP_BAR, {"tint": Color(0.20, 0.12, 0.31, 0.92), "margin": 6})
	tp_panel.name = "TPBar"
	var l := UI.label(self, "", Vector2(TP_BAR.position.x + 46, TP_BAR.position.y),
		TP_BAR.size.x - 120, 18, UI.ROYAL_GOLD, HORIZONTAL_ALIGNMENT_LEFT, 3)
	l.size = TP_BAR.size
	_labels["tp"] = l
	var icon := UI.sprite(self, "GenericWindowAtlas", Rect2(342, 409, 34, 31),
		Rect2(TP_BAR.position.x + 10, TP_BAR.position.y + 3, 30, 26), Color(1, 1, 1, 0.95), 4)
	icon.name = "TPIcon"

	var selector := UI.royal_button(self, "切换队员", Rect2(980, TP_BAR.position.y, 164, 32), "royal", 16)
	selector.name = "ChangeMember"
	selector.pressed.connect(Picker.show_members.bind(self))
	var help := UI.royal_button(self, "?", Rect2(1208, TP_BAR.position.y + 1, 30, 28), "royal", 16)
	help.name = "HelpButton"
	help.pressed.connect(_on_help)

	_build_left()
	_build_right()
	_build_footer()


func _build_background() -> void:
	var base := ColorRect.new()
	base.color = COLOR_BG
	base.set_anchors_preset(Control.PRESET_FULL_RECT)
	base.z_index = -30
	add_child(base)
	UI.scene_bg(self, "king_chamber", {"tint": Color(0.62, 0.56, 0.74), "z": -20})
	UI.dim(self, 0.34, -18)
	UI.stage_lighting(self)


## ── 左侧：单位卡 ──────────────────────────────────────────
func _build_left() -> void:
	var frame := UI.panel(self, LEFT_RECT, {"tint": Color(0.36, 0.27, 0.50, 0.90), "margin": 8})
	frame.name = "LeftPanel"
	var inner := UI.panel(self, Rect2(LEFT_RECT.position + Vector2(8, 8),
		LEFT_RECT.size - Vector2(16, 16)), {"tint": Color(0.26, 0.17, 0.38, 0.95), "margin": 6})
	inner.name = "LeftInner"

	# LV 盾徽（原版 ui_trpr_profile_stats_level）+ LV 数字
	var lv_icon := UI.sprite(self, "GenericWindowAtlas", Rect2(1382, 354, 75, 76),
		Rect2(LV_POS.x, LV_POS.y, 58, 60), Color.WHITE, 4)
	lv_icon.name = "LevelIcon"
	_labels["level"] = UI.label(self, "", Vector2(LV_POS.x + 62, LV_POS.y + 2), 200.0, 26,
		COLOR_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 4)
	_labels["level"].name = "LevelLabel"

	UI.label(self, "选择训练项目", Vector2(LV_POS.x + 62, LV_POS.y + 36), 220.0, 15,
		Color(0.93, 0.89, 0.98, 0.92), HORIZONTAL_ALIGNMENT_LEFT, 3).name = "PickHint"

	_labels["name"] = UI.label(self, "", NAME_POS, LEFT_RECT.size.x - 40, 26, COLOR_TEXT,
		HORIZONTAL_ALIGNMENT_LEFT, 4)
	_labels["name"].name = "UnitName"
	_labels["class"] = UI.label(self, "", NAME_POS + Vector2(0, 32), LEFT_RECT.size.x - 40, 14,
		Color(0.90, 0.85, 0.97, 0.88), HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["class"].name = "UnitClass"

	_build_portrait()

	# 四维：图标 / 数值 / ↑（原版顺序：力 / 体 / 智 / 敏）
	for i in STAT_UI_ORDER.size():
		var key := String(STAT_UI_ORDER[i])
		var y := STATS_Y + i * STAT_ROW_H
		var icon_raw := TrainingSystem.stat_icon(key)
		if (icon_raw as Array).size() == 5:
			UI.sprite(self, String(icon_raw[0]),
				Rect2(float(icon_raw[1]), float(icon_raw[2]), float(icon_raw[3]), float(icon_raw[4])),
				Rect2(STATS_X, y + 6, 42, 42), Color.WHITE, 4).name = "StatIcon_%s" % key
		_labels["stat_%s" % key] = UI.label(self, "", Vector2(STATS_X + 50, y),
			60.0, 26, COLOR_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 4)
		_labels["stat_%s" % key].name = "StatValue_%s" % key
		# ↑：原版四维右侧都有浅色上升箭头（assets/ui/ui_arrow_down.png 是 64² 暗色残图，
		# 直接调色几乎不可见 → 用字形的 ▲，橙/淡紫两态由 _refresh 调 modulate）
		var up := UI.label(self, "▲", Vector2(STATS_X + 100, y + 4), 34.0, 18,
			Color(1, 1, 1, 0.90), HORIZONTAL_ALIGNMENT_CENTER, 2)
		up.name = "StatArrow_%s" % key
		_labels["stat_up_%s" % key] = up

	# 训练进度：标签 + 条 + 底部 zZ 徽章（原版「0/0」压在条上）
	_labels["progress"] = UI.label(self, "", Vector2(PROGRESS_RECT.position.x,
		PROGRESS_RECT.position.y - 26), PROGRESS_RECT.size.x, 20, COLOR_TEXT,
		HORIZONTAL_ALIGNMENT_CENTER, 3)
	_labels["progress"].name = "ProgressLabel"
	_progress_fill = UI.progress(self, PROGRESS_RECT, 0.0, UI.ACCENT_ORANGE,
		Color(0.10, 0.06, 0.16, 0.9), 3)
	_progress_fill.name = "ProgressFill"

	var rest_badge := UI.panel(self, Rect2(PROGRESS_RECT.position.x + 4,
		PROGRESS_RECT.position.y + 28, 40, 40),
		{"tint": Color(0.93, 0.92, 0.96, 0.95), "margin": 4})
	rest_badge.name = "RestBadge"
	UI.label(self, "zZ", Vector2(PROGRESS_RECT.position.x + 4,
		PROGRESS_RECT.position.y + 28), 40.0, 18, Color(0.18, 0.12, 0.24),
		HORIZONTAL_ALIGNMENT_CENTER, 0).name = "RestBadgeText"


## 立绘：有 SpriteFrames 放 idle 循环，否则单帧贴图。
## 命名实例（starter_tristan 等）自己没有素材目录 → 回退到 of_class 的职业素材；
## units.json 的 apk_frames_dir 末段（"raw/apk/frames/Kni/ (121 帧)" → "kni"）才是
## assets/units/ 下的真实目录名（Knight T1 = kni，SWF 符号名截断）。
func _sprite_unit_id() -> String:
	var candidates: Array = [String(_unit_state.unit_id)]
	var of_class := String(_info.get("of_class", ""))
	if of_class != "":
		candidates.append(of_class)
	for raw in candidates:
		var cid := String(raw)
		var anim: Dictionary = ContentDB.get_unit(cid).get("animation", {})
		var hint := String(anim.get("apk_frames_dir", ""))
		var cut := hint.find(" ")
		if cut > 0:
			hint = hint.substr(0, cut)
		hint = hint.strip_edges().trim_suffix("/")
		var slash := hint.rfind("/")
		if slash >= 0:
			hint = hint.substr(slash + 1)
		hint = hint.to_lower()
		if hint != "" and _unit_assets_exist(hint):
			return hint
	for raw in candidates:
		var cid := String(raw)
		if _unit_assets_exist(cid):
			return cid
	return String(_unit_state.unit_id)


func _unit_assets_exist(unit_id: String) -> bool:
	if unit_id == "":
		return false
	if ResourceLoader.exists("res://assets/units/%s/%s_frames.tres" % [unit_id, unit_id]):
		return true
	return DirAccess.open("res://assets/units/%s/frames" % unit_id) != null


## 立绘区（原版：TRISTAN 在选中训练项下的立绘）。
## 主显示 = 训练立绘 `ui_trpr_training_sprites_<basic|advance>_<enum>_<variant>.png`
## （256² 原尺寸 1:1 居中；原版 sprite 内容 bbox ≈126×157，1:1 与原版截图同尺度）。
## 变体缺失时回退到单位帧动画 / 首帧贴图（_build_portrait_fallback）。
func _build_portrait() -> void:
	var side := PORTRAIT_TEX_SIZE
	var rect := Rect2(PORTRAIT_RECT.get_center() - Vector2(side, side) * 0.5, Vector2(side, side))
	_portrait_tex = TextureRect.new()
	_portrait_tex.name = "Portrait"
	_portrait_tex.position = rect.position
	_portrait_tex.size = rect.size
	_portrait_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# 项目默认 Nearest（矢量位图），立绘是 256² 位图 1:1 显示 → 用 linear 免像素抖动
	_portrait_tex.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_portrait_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_portrait_tex)

	_portrait_fallback = _build_portrait_fallback()
	if _portrait_fallback != null:
		_portrait_fallback.visible = false

	UI.ground_shadow(self, PORTRAIT_RECT.get_center().x,
		PORTRAIT_RECT.position.y + PORTRAIT_RECT.size.y - 10, 120.0, 20.0)


## 立绘回退（训练立绘缺失时才显示）：有 SpriteFrames 放 idle 循环，否则单帧贴图。
## 命名实例（starter_tristan 等）自己没有素材目录 → 回退到 of_class 的职业素材；
## units.json 的 apk_frames_dir 末段（"raw/apk/frames/Kni/ (121 帧)" → "kni"）才是
## assets/units/ 下的真实目录名（Knight T1 = kni，SWF 符号名截断）。
func _build_portrait_fallback() -> Node:
	var unit_id := _sprite_unit_id()
	var frames_path := "res://assets/units/%s/%s_frames.tres" % [unit_id, unit_id]
	var sf: SpriteFrames = null
	if ResourceLoader.exists(frames_path):
		sf = load(frames_path) as SpriteFrames
	if sf != null and sf.has_animation("idle") and sf.get_frame_count("idle") > 0:
		var spr := AnimatedSprite2D.new()
		spr.name = "PortraitFallback"
		spr.sprite_frames = sf
		spr.animation = "idle"
		spr.scale = Vector2(1.95, 1.95)
		spr.position = PORTRAIT_RECT.get_center() + Vector2(0, 6)
		spr.play()
		add_child(spr)
		return spr
	var portrait := UI.unit_portrait(self, unit_id, PORTRAIT_RECT.size, PORTRAIT_RECT.position)
	if portrait != null:
		portrait.name = "PortraitFallback"
	return portrait


## ── 训练立绘（原版 TrainingSprites）────────────────────────────
## 当前单位在某个训练项下的立绘路径：模板是 data/training.json 每项的 `sprite_pattern`，
## `{variant}` 换成单位变体键（t1_k_knight / u_t2_a_hunter / unq_android）。
## 基础页签用 basic 组、强化页签用 advance 组（模板里已写死组名）。
func training_sprite_path(unit_id: String, type_index: int) -> String:
	var pattern := String(TrainingSystem.item_at(type_index).get("sprite_pattern", ""))
	if pattern == "":
		return ""
	return pattern.replace("{variant}", training_sprite_variant(unit_id))


## 单位 → 立绘变体键。解析顺序同 data/training.json 的 sprite_map.resolve_order：
## unit_variant[unit_id] → class_variant[当前职业] → class_variant[of_class] → 默认 t1_k_knight。
func training_sprite_variant(unit_id: String) -> String:
	var sprite_map: Dictionary = TrainingSystem.item_data().get("sprite_map", {})
	var unit_map: Dictionary = sprite_map.get("unit_variant", {})
	if unit_map.has(unit_id):
		return String(unit_map[unit_id])
	var class_map: Dictionary = sprite_map.get("class_variant", {})
	var info := _info if String(_unit_state.get("unit_id", "")) == unit_id else ContentDB.get_unit(unit_id)
	var cls := _norm_class_name(String(info.get("currentClass", "")))
	if cls != "" and class_map.has(cls):
		return String(class_map[cls])
	var of_class := String(info.get("of_class", ""))
	if of_class != "":
		var of_norm := _norm_class_name(of_class)
		if class_map.has(of_norm):
			return String(class_map[of_norm])
		var of_info := ContentDB.get_unit(of_class)
		var of_cls := _norm_class_name(String(of_info.get("currentClass", "")))
		if of_cls != "" and class_map.has(of_cls):
			return String(class_map[of_cls])
	var id_norm := _norm_class_name(unit_id)
	if class_map.has(id_norm):
		return String(class_map[id_norm])
	return String(sprite_map.get("default_variant", "t1_k_knight"))


static func _norm_class_name(raw: String) -> String:
	return raw.to_lower().replace("_", "").replace(" ", "")


## 按当前单位 + 当前选中训练项刷新立绘（立绘随训练项切换；变体缺失回退单位帧图）。
func _refresh_portrait() -> void:
	if _portrait_tex == null:
		return
	var path := training_sprite_path(String(_unit_state.get("unit_id", "")), _selected_type)
	var tex: Texture2D = null
	if path != "" and ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_portrait_tex.texture = tex
	_portrait_tex.visible = tex != null
	if _portrait_fallback != null:
		_portrait_fallback.visible = tex == null


## ── 右侧：页签 + 训练项网格 + 进行训练 ─────────────────────
func _build_right() -> void:
	var panel := UI.panel(self, RIGHT_RECT, {"tint": Color(0.40, 0.31, 0.55, 0.90), "margin": 8})
	panel.name = "RightPanel"
	var inner := UI.panel(self, Rect2(RIGHT_RECT.position + Vector2(8, 8),
		RIGHT_RECT.size - Vector2(16, 16)), {"tint": Color(0.30, 0.21, 0.43, 0.95), "margin": 6})
	inner.name = "RightInner"

	# 页签两半
	for i in 2:
		var gkey: String = ["basic", "adv"][i]
		var gname: String = ["基础训练", "强化训练"][i]
		var r := Rect2(TAB_RECT.position.x + i * (TAB_RECT.size.x + 4), TAB_RECT.position.y,
			TAB_RECT.size.x, TAB_RECT.size.y)
		var b := UI.royal_button(self, gname, r, "royal", 19)
		b.name = "Tab_%s" % gkey
		b.pressed.connect(func() -> void: _on_tab(gkey))
		_tab_buttons[gkey] = b

	# 12 张卡（按 group 显隐）
	for item: Dictionary in TrainingSystem.items():
		var idx := int(item["curve_index"])
		var col := idx % 2
		var row := (idx - (0 if idx < 6 else 6)) / 2
		if idx == 0:
			col = 0
			row = 0
		var x := GRID_ORIGIN.x + col * (CARD_SIZE.x + CARD_GAP.x)
		var y := GRID_ORIGIN.y + row * (CARD_SIZE.y + CARD_GAP.y)
		_build_card(item, Rect2(x, y, CARD_SIZE.x, CARD_SIZE.y))

	_btn_train = UI.royal_button(self, "进行训练", APPLY_RECT, "primary", 22)
	_btn_train.name = "TrainButton"
	_btn_train.pressed.connect(_on_train)

	_plan_label = UI.label(self, "", Vector2(36, RIGHT_RECT.position.y + RIGHT_RECT.size.y + 4),
		1208.0, 14, Color(0.93, 0.90, 0.98, 0.9), HORIZONTAL_ALIGNMENT_LEFT, 2)
	_plan_label.name = "PlanHint"


func _build_card(item: Dictionary, rect: Rect2) -> void:
	var idx := int(item.get("curve_index", 0))
	var panel := Panel.new()
	panel.name = "Card_%d" % idx
	panel.position = rect.position
	panel.size = rect.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.z_index = 3
	add_child(panel)
	_card_panels[idx] = panel

	# 卡片的文字/图标都挂在 panel 下：panel.visible 一关，整张卡（含文字）一起消失
	var nm := UI.label(panel, String(item.get("name_zh", "")), Vector2(14, 6),
		236.0, 21, CARD_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 3)
	nm.name = "CardName"
	_labels["card_name_%d" % idx] = nm

	var ms_line := UI.label(panel, "", Vector2(14, 34), 236.0, 12,
		Color(1, 0.97, 0.90, 0.92), HORIZONTAL_ALIGNMENT_LEFT, 2)
	ms_line.name = "CardMilestones"
	ms_line.clip_text = true
	_labels["card_ms_%d" % idx] = ms_line

	# 原版卡面图标约占卡片右侧 1/3（84 太小）：SWF 图标本身带透明边距，放大到 104 更接近实拍
	var icon := _make_card_icon(item, panel, Rect2(Vector2(244, 6), Vector2(104, 106)))
	_card_icons[idx] = icon

	var sub := UI.label(panel, "", Vector2(14, rect.size.y - 28),
		236.0, 13, Color(1, 0.97, 0.90, 0.92), HORIZONTAL_ALIGNMENT_LEFT, 2)
	sub.name = "CardCost"
	_labels["card_sub_%d" % idx] = sub

	var btn := Button.new()
	btn.name = "CardButton"
	btn.position = Vector2.ZERO
	btn.size = rect.size
	btn.custom_minimum_size = rect.size
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		btn.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(func() -> void: _on_select_type(idx))
	btn.z_index = 1
	btn.add_theme_stylebox_override("focus", UI.focus_box())
	panel.add_child(btn)
	_card_buttons[idx] = btn
	_card_nodes[idx] = [nm, ms_line, icon, sub]


## 卡片图标：原版卡面图标（SWF 矢量：assets/ui/train_icon_<enum>.png）；没有则
## 用四维图标，再没有就用大字。原版卡面的浅紫/白色由 _refresh 按选中状态调 modulate。
func _make_card_icon(item: Dictionary, parent: Control, rect: Rect2) -> Control:
	var swf := String(item.get("icon_swf", ""))
	if swf != "":
		var tex := UI.tex(swf)
		if tex != null:
			var pic := TextureRect.new()
			pic.name = "CardIcon"
			pic.texture = tex
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pic.position = rect.position
			pic.size = rect.size
			pic.modulate = ICON_IDLE
			pic.z_index = 2
			pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pic.set_meta("swf_icon", true)
			parent.add_child(pic)
			return pic
	var icon := String(item.get("icon", ""))
	if icon.begins_with("stat:"):
		var key := icon.substr(5)
		var raw := TrainingSystem.stat_icon(key)
		if (raw as Array).size() == 5:
			return UI.sprite(parent, String(raw[0]),
				Rect2(float(raw[1]), float(raw[2]), float(raw[3]), float(raw[4])),
				rect, Color(1, 1, 1, 0.92), 2)
	var text := "?"
	if icon.begins_with("text:"):
		text = icon.substr(5)
	return UI.label(parent, text, rect.position, rect.size.x, 34,
		Color(1, 1, 1, 0.92), HORIZONTAL_ALIGNMENT_CENTER, 3)


## ── 底部功能条 ────────────────────────────────────────────
func _build_footer() -> void:
	var btn_day := UI.royal_button(self, "推进 1 天", Rect2(36, FOOTER_Y, 150, 40), "royal", 16)
	btn_day.name = "DayButton"
	btn_day.pressed.connect(_on_day)

	var btn_battle := UI.royal_button(self, "编队切磋", Rect2(194, FOOTER_Y, 130, 40), "royal", 16)
	btn_battle.name = "BattleButton"
	btn_battle.pressed.connect(GameState.goto_battle)

	var btn_back := UI.royal_button(self, "返回王座厅", Rect2(1080, FOOTER_Y, 164, 40), "ghost", 16)
	btn_back.name = "Back"
	btn_back.pressed.connect(_on_back)

	_promote_box = HBoxContainer.new()
	_promote_box.name = "PromoteBox"
	_promote_box.position = Vector2(336, FOOTER_Y)
	_promote_box.size = Vector2(730, 40)
	_promote_box.add_theme_constant_override("separation", 8)
	add_child(_promote_box)

	_labels["status"] = UI.label(self, "Q / E 切换训练类别，数字键 1–6 选择项目。完成训练需要推进日期。",
		Vector2(36, FOOTER_Y + 44), 1208.0, 13, COLOR_STATUS, HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["status"].name = "Status"


# ── 交互 ──────────────────────────────────────────────────
func _on_tab(group: String) -> void:
	_group = "adv" if group == "adv" else "basic"
	AudioBus.play_sfx(load(SFX_TRAIN))
	_refresh()


## 选中训练项（0..11）。公共方法：测试与快捷键都用它。
func _on_select_type(index: int) -> void:
	var next := clampi(index, 0, 11)
	var active_type := int(_unit_state.get("training_type", next))
	if bool(_unit_state.get("is_in_training", false)) and next != active_type:
		_set_status("当前正在训练「%s」（%d / %d 天），只能推进或等它结业；换项目请先结业。" % [
			TrainingSystem.item_name_zh(active_type),
			int(_unit_state.get("days_trained", 0)), int(_unit_state.get("training_days_total", 0))])
		return
	_selected_type = next
	_group = "adv" if TrainingSystem.item_group(_selected_type) == "adv" else "basic"
	AudioBus.play_sfx(load(SFX_TRAIN))
	_refresh()


func _on_help() -> void:
	_help_open = not _help_open
	if _help_open:
		_set_status("多人可同时训练。基础训练需 6 至 9 天，强化训练需 12 至 15 天。训练点每月恢复，切磋每天首次有奖励。")
	else:
		_set_status("Q / E 切换训练类别，数字键 1–6 选择项目。完成训练需要推进日期。")


## 主操作：选中项 → 买训练天数（休息 = 0 天，不安排）；训练中点它 = 推进一天。
func _on_train() -> void:
	if SaveSystem.data.is_empty():
		SaveSystem.load_game()
	_facility_state = UpgradeFacilitySystem.state_from_save(SaveSystem.data)
	var plan := _current_plan()
	if int(plan.get("days", 0)) <= 0:
		_set_status("「休息」= 0 天 / 0 TP，不安排训练。请选基础训练里的健身 / 阅读 / 跳舞 / 游泳 / 旅行，"
			+ "或强化训练的 6 项。")
		return
	if bool(_unit_state.get("is_in_training", false)):
		_on_day()
		return
	var tp := int(SaveSystem.data.get("tp", 0))
	var r := TrainingSystem.start_training(_unit_state, _selected_type, tp,
		_facility_state, _facility_data)
	if not bool(r.get("ok", false)):
		match String(r.get("reason", "")):
			"advanced_locked":
				_set_status("强化训练需要 3 级训练设施。请先在王国事务中升级设施。")
			"not_enough_tp":
				_set_status("TP 不足：%s 需要 %d TP，当前 %d" % [
					TrainingSystem.item_name_zh(_selected_type), int(r.get("need", 0)), tp])
			"already_training":
				_set_status("单位已在训练中，先「推进 1 天」完成本次训练")
			"invalid_training_type":
				_set_status("该训练项无效（0 号「休息」为 0 天）")
			_:
				_set_status("无法开始训练：%s" % String(r.get("reason", "")))
		return
	_unit_state = r["unit"]
	SaveSystem.data["tp"] = int(r["tp"])
	Party.store(SaveSystem.data, _member, _unit_state)
	_save()
	_refresh()
	_set_status("已开始训练：%s（%d 天 / %d TP）。推进 %d 天逐日训练，命中里程碑涨四维。" % [
		TrainingSystem.item_name_zh(_selected_type), int(plan.get("days", 0)),
		int(plan.get("tp_cost", 0)), int(plan.get("days", 0))])
	AudioBus.play_sfx(load(SFX_TRAIN))


## 推进一天：日历 + 训练天数（DayLoopSystem.tick_day）→ 结算当天的训练项里程碑。
func _on_day() -> void:
	if SaveSystem.data.is_empty():
		SaveSystem.load_game()
	Party.store(SaveSystem.data, _member, _unit_state)
	var day := DayLoopSystem.tick_day({"save": SaveSystem.data, "xp_per_day": XP_PER_DAY})
	if not bool(day.get("ok", false)):
		_set_status("推进失败：" + String(day.get("reason", "")))
		return
	_load_state()
	var events: Array = day.training.get("milestones", []).filter(func(event): return event.get("member", _member) == _member)
	_save()
	_refresh()
	if int(_unit_state.level) >= TrainingSystem.PROMOTE_LEVEL:
		UI.guide(self, "promotion", "可以进阶了", "选择进阶职业并支付水晶。灰色按钮表示暂时不满足要求。", Rect2(336, 636, 490, 40))
	elif int(SaveSystem.data.get("tp", 0)) < 3:
		UI.guide(self, "low_tp", "训练点数不足", "训练点数每月恢复。升级训练设施可以提高上限。", Rect2(52, 68, 286, 32))
	var tr: Dictionary = day.get("training", {})
	var msg := "推进 1 天 → %s" % String(day.get("date", ""))
	if String(tr.get("mode", "")) == "bought_days" and int(_unit_state.training_days_total) > 0:
		if (tr.get("completed", []) as Array).size() > 0:
			msg += "，本次训练结业"
		else:
			msg += "，训练进度 %d / %d 天" % [
				int(_unit_state.get("days_trained", 0)),
				int(_unit_state.get("training_days_total", 0))]
	elif int(tr.get("days", 0)) > 0:
		msg += "，全队获得 %d 经验" % int(tr.get("xp_gained", 0))
	if not events.is_empty():
		var parts: Array = []
		for raw in events:
			var e: Dictionary = raw
			var label := TrainingSystem.stat_label_zh(String(e.get("stat", "")))
			parts.append("%s +%d 经验%s" % [label, int(e.get("exp", 0)),
				"（+1 点）" if int(e.get("gained", 0)) > 0 else ""])
		msg += "；训练项结算：" + "、".join(parts)
	var tp_info: Dictionary = day.get("tp", {})
	if int(tp_info.get("month_refreshes", 0)) > 0:
		msg += "（跨月 TP 刷新至 %d）" % int(tp_info.get("full", 0))
	_set_status(msg)
	AudioBus.play_sfx(load(SFX_TRAIN))


func _on_promote(branch_id: String) -> void:
	if not _info.get("advClasses", []).has(branch_id) or _unit_state.get("awakened", false) or _has_signature():
		return
	if not _can_promote_tier():
		_set_status("最终进阶需要 4 级战斗设施。")
		return
	if not TrainingSystem.can_promote(_unit_state):
		_set_status("需要等级 %d 才能进阶" % TrainingSystem.PROMOTE_LEVEL)
		return
	var cost := TrainingSystem.promote_cost(int(_unit_state.tier))
	if int(SaveSystem.data.get("kurestal", 0)) < cost:
		_set_status("水晶不足（需要 %d）" % cost)
		return
	var branch_info := ContentDB.get_unit(branch_id)
	if branch_info.is_empty():
		_set_status("数据缺失：%s" % branch_id)
		return
	SaveSystem.data["kurestal"] = int(SaveSystem.data["kurestal"]) - cost
	Party.promote(SaveSystem.data, _unit_state, branch_id, int(branch_info.get("tier", int(_unit_state.tier) + 1)))
	_info = branch_info
	_save()
	_refresh()
	_set_status("进阶成功：%s（- %d 水晶）" % [_display_name(), cost])
	AudioBus.play_sfx(load(SFX_PROMOTE))


func _on_back() -> void:
	_save()
	GameState.goto_hub()


# ── 刷新 ──────────────────────────────────────────────────
func _current_plan() -> Dictionary:
	return TrainingSystem.training_plan(_selected_type, _facility_state, _facility_data)


func _refresh() -> void:
	_facility_state = UpgradeFacilitySystem.state_from_save(SaveSystem.data)
	_refresh_portrait()
	var plan := _current_plan()
	var item := TrainingSystem.item_at(_selected_type)
	var in_training := bool(_unit_state.get("is_in_training", false))
	var trained := int(_unit_state.get("days_trained", 0))
	var total := int(_unit_state.get("training_days_total", 0))
	if not in_training:
		total = int(plan.get("days", 0))
		trained = 0

	# 顶部
	_labels["tp"].text = "训练点数　%s　　金币 %d　·　水晶 %d" % [
		_tp_text(), int(SaveSystem.data.get("gold", 0)), int(SaveSystem.data.get("kurestal", 0))]
	# 左：等级 / 名字 / 四维 / 进度
	_labels["level"].text = "%d 级" % int(_unit_state.get("level", 1))
	_labels["name"].text = _display_name()
	var class_id := String(_info.get("currentClass", _info.get("of_class", "")))
	var class_disp := _display_name_of(class_id) if class_id != "" else String(_unit_state.unit_id)
	_labels["class"].text = "%s · %d 阶 · 经验 %d" % [
		class_disp, int(_unit_state.get("tier", 1)), int(_unit_state.get("xp", 0))]
	var stats: Dictionary = _unit_state.get("stats", {})
	var up_stats := _upcoming_stats()
	for key: String in STAT_UI_ORDER:
		_labels["stat_%s" % key].text = "%d" % int(stats.get(key, 0))
		var arrow: Control = _labels.get("stat_up_%s" % key)
		if arrow != null:
			# 选中训练项会涨的属性亮橙（原版四项都有浅色箭头）
			arrow.modulate = UI.ACCENT_ORANGE if up_stats.has(key) else Color(0.90, 0.88, 0.96, 0.55)
	_labels["progress"].text = "%d / %d 天" % [trained, total] if total > 0 else "未安排训练"
	if _progress_fill != null:
		var ratio := 0.0 if total <= 0 else float(trained) / float(total)
		_progress_fill.size = Vector2(maxf(0.0, PROGRESS_RECT.size.x * clampf(ratio, 0.0, 1.0) - 2),
			PROGRESS_RECT.size.y - 2)
		_progress_fill.position = PROGRESS_RECT.position + Vector2(1, 1)

	# 右：页签高亮 + 卡片显隐/样式 + 天数行
	var curve := TrainingSystem.training_curve()
	var curve_days: Array = curve.get("days", [])
	var curve_tp: Array = curve.get("tp", [])
	for gkey: String in _tab_buttons.keys():
		UI.style_button(_tab_buttons[gkey], "royal" if gkey == _group else "ghost", 19)
	for idx: int in _card_panels.keys():
		var card_group := TrainingSystem.item_group(idx)
		var visible_now := card_group == _group
		(_card_panels[idx] as Panel).visible = visible_now
		if not visible_now:
			continue
		var selected := idx == _selected_type
		(_card_panels[idx] as Panel).add_theme_stylebox_override("panel",
			UI.solid_box(CARD_SELECTED if selected else CARD_FILL, 6, 10))
		var nm: Label = _labels["card_name_%d" % idx]
		nm.add_theme_color_override("font_color", Color("#3B2A08") if selected else CARD_TEXT)
		var ms_line: Label = _labels["card_ms_%d" % idx]
		ms_line.add_theme_color_override("font_color",
			Color(0.30, 0.19, 0.03) if selected else Color(1, 0.97, 0.90, 0.86))
		var icon_node: Control = _card_icons.get(idx)
		if icon_node != null:
			if icon_node.has_meta("swf_icon"):
				icon_node.modulate = ICON_ON if selected else ICON_IDLE
			else:
				icon_node.modulate = Color(1, 1, 1, 0.95) if selected else Color(1, 1, 1, 0.62)
		var ms: Array = TrainingSystem.item_milestones(idx)
		ms_line.text = _milestone_text(ms) if not ms.is_empty() else ""
		var sub: Label = _labels["card_sub_%d" % idx]
		var cdays := int(curve_days[idx]) if idx < curve_days.size() else 0
		var ccost := int(curve_tp[idx]) if idx < curve_tp.size() else 0
		sub.text = "%d 天 / %d TP" % [cdays, ccost]
		sub.add_theme_color_override("font_color",
			Color(0.24, 0.15, 0.02) if selected else Color(1, 0.97, 0.90, 0.92))

	# 进行训练按钮 + 说明行
	if _btn_train != null:
		_btn_train.disabled = not in_training and int(plan.get("days", 0)) <= 0
		if in_training:
			_btn_train.text = "进行训练（%s 训练中 %d / %d 天 → 推进一天）" % [
				TrainingSystem.item_name_zh(int(_unit_state.get("training_type", _selected_type))),
				trained, total]
		elif int(plan.get("days", 0)) <= 0:
			_btn_train.text = "请选择一项训练"
		else:
			_btn_train.text = "进行训练（%s %d 天 / %d TP）" % [
				TrainingSystem.item_name_zh(_selected_type), int(plan.get("days", 0)),
				int(plan.get("tp_cost", 0))]
	if _plan_label != null:
		_plan_label.text = "选中训练：%s　%d 天 / %d TP　　训练效果 ×%s　%s" % [
			TrainingSystem.item_name_zh(_selected_type), int(plan.get("days", 0)),
			int(plan.get("tp_cost", 0)),
			("2.0" if float(plan.get("effectiveness_multiplier", 1.0)) >= 2.0 else "1.0"),
			("进度 %d / %d 天" % [trained, total]) if in_training else "未开始"]
	if not in_training and _selected_type >= 6 and not plan.advanced_unlocked:
		_btn_train.disabled = true
		_btn_train.text = "需要训练设施 3 级"
	_rebuild_promote_buttons()


## 顶部「训练点数」：当前 TP / 上限（原版 15/15；上限 = DayLoopSystem.full_tp_max = 15 + 设施累加 + 联赛层）。
func _tp_text() -> String:
	var tp := int(SaveSystem.data.get("tp", 0))
	var full := DayLoopSystem.full_tp_max(SaveSystem.data)
	return "%d/%d" % [tp, full]


## 当前选中训练项会涨哪些四维（用于 ↑ 箭头高亮）。
func _upcoming_stats() -> Dictionary:
	var out := {}
	for raw in TrainingSystem.item_milestones(_selected_type):
		var m: Dictionary = raw
		var stat := String(m.get("stat", ""))
		if stat == "random":
			for key: String in TrainingSystem.STAT_ORDER:
				out[key] = true
		elif stat != "":
			out[stat] = true
	return out


func _milestone_text(ms: Array) -> String:
	var parts: Array = []
	for raw in ms:
		var m: Dictionary = raw
		var stat := String(m.get("stat", ""))
		var label := "随机" if stat == "random" else TrainingSystem.stat_label_zh(stat)
		parts.append("第 %d 天 %s" % [int(m.get("day", 0)), label])
	return "、".join(parts)


func _can_promote_tier() -> bool:
	return int(_unit_state.tier) < 2 or UpgradeFacilitySystem.has_effect(_facility_state, _facility_data, "unlock_final_class_advancements")


func _has_signature() -> bool:
	const Advancement := preload("res://scripts/systems/classadv_system.gd")
	return not Advancement.signature_option(_unit_state, ContentDB.get_dlc()).is_empty()


func _rebuild_promote_buttons() -> void:
	if _promote_box == null:
		return
	for child in _promote_box.get_children():
		_promote_box.remove_child(child)
		child.queue_free()
	if _has_signature():
		var awaken := UI.royal_button(_promote_box, "查看专属觉醒", Rect2(0, 0, 240, 40), "primary", 16)
		awaken.name = "Awaken"
		awaken.pressed.connect(GameState.goto_scene.bind("res://scenes/classadv.tscn"))
		return
	var adv: Array = _info.get("advClasses", [])
	if adv.is_empty() or _unit_state.get("awakened", false):
		return
	var cost := TrainingSystem.promote_cost(int(_unit_state.tier))
	for branch_id: String in adv:
		var btn := Button.new()
		btn.name = "Promote_%s" % branch_id
		btn.text = "进阶 %s（%d 级 / %d 水晶）" % [
			_display_name_of(branch_id), TrainingSystem.PROMOTE_LEVEL, cost]
		btn.custom_minimum_size = Vector2(240, 40)
		btn.size = Vector2(240, 40)
		btn.add_theme_stylebox_override("normal", UI.solid_box(UI.ROYAL_PLATE, 9, 14))
		btn.add_theme_stylebox_override("hover", UI.solid_box(UI.ROYAL_PLATE_HI, 9, 14))
		btn.add_theme_stylebox_override("pressed", UI.solid_box(UI.ROYAL_PLATE_LO, 9, 14))
		btn.add_theme_stylebox_override("focus", UI.focus_box())
		btn.add_theme_font_size_override("font_size", 15)
		btn.add_theme_color_override("font_color", UI.ROYAL_TEXT)
		btn.add_theme_color_override("font_outline_color", Color(0.09, 0.04, 0.14, 0.85))
		btn.add_theme_constant_override("outline_size", 2)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.disabled = not _can_promote_tier() or not TrainingSystem.can_promote(_unit_state) or int(SaveSystem.data.get("kurestal", 0)) < cost
		btn.tooltip_text = "达到 %d 级并持有 %d 水晶后可进阶" % [TrainingSystem.PROMOTE_LEVEL, cost]
		if not _can_promote_tier():
			btn.tooltip_text = "最终进阶需要 4 级战斗设施"
			btn.text = "%s（需战斗设施 4 级）" % _display_name_of(branch_id)
		btn.add_theme_stylebox_override("disabled", UI.surface(Color("#30263b"), Color("#54445f")))
		btn.pressed.connect(func() -> void: _on_promote(branch_id))
		_promote_box.add_child(btn)


# ── 存档 / 文案 ────────────────────────────────────────────
func _save() -> void:
	Party.store(SaveSystem.data, _member, _unit_state)
	SaveSystem.save_game()


func _display_name() -> String:
	return GameState.member_name(_unit_state)


func _display_name_of(unit_id: String) -> String:
	return GameState.member_name({"unit_id": unit_id})


func _set_status(text: String) -> void:
	if _labels.has("status"):
		(_labels["status"] as Label).text = text


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _help_open:
			_on_help()
		else:
			_on_back()
		return
	# 数字 1..6 = 选当前页签第 N 项，Q/E 切页签
	if not (event is InputEventKey and event.pressed):
		return
	var key := (event as InputEventKey).keycode
	if key == KEY_Q:
		_on_tab("basic")
	elif key == KEY_E:
		_on_tab("adv")
	elif key >= KEY_1 and key <= KEY_6:
		var slot := key - KEY_1
		var base := 6 if _group == "adv" else 0
		_on_select_type(base + slot)
