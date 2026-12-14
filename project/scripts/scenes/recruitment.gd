extends Control
## 招募界面（Recruitment）—— 还原原版「选择招募地点 → 等待天数 → 7 天内从候选里挑人」。
##
## 视觉：assets/ui/RecruitmentAtlas.png 的原版精灵（rect 从 Unity UIAtlas 直读，见 data/recruitment.json.sprites）
##   职业小图标（GenericWindowAtlas 的
##   ui_classicons_small_*）、四项属性图标（stats_str/vit/int/agi）。
## 背景：assets/scenes/recruitment_{place}.png；工程里没有这些文件时回退到已有场景图（data 里的 scene_fallback）。
## 逻辑：scripts/systems/recruitment_system.gd（纯逻辑，测试 tests/test_recruitment.gd）。
## 存档：SaveSystem.data["recruitment"]（字段名对齐 Rec* 键）。
##       设施门槛读 SaveSystem.data["upgrade_facility"]（经 UpgradeFacilitySystem.state_from_save，
##       与升级设施界面同一个键；旧键 facilities 只作只读兼容）——A3 断键修复。
## 调试键（仅本演示场景）：F1 行政办公室等级 0→1→2、F2 金币 +1000、F3 推进一天。

const RecruitmentSystem := preload("res://scripts/systems/recruitment_system.gd")
const UFS := preload("res://scripts/systems/upgrade_facility_system.gd")
const DayLoopSystem := preload("res://scripts/systems/day_loop_system.gd")
const ClsDB := preload("res://scripts/systems/classdb_system.gd")
const Party := preload("res://scripts/systems/party_system.gd")
const ClassAdv := preload("res://scripts/systems/classadv_system.gd")
const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")

const ATLAS := "res://assets/ui/RecruitmentAtlas.png"
const ICON_ATLAS := "res://assets/ui/GenericWindowAtlas.png"

const CARD_W := 240.0
const CARD_H := 121.5
const CARD_X := 20.0
const CARD_YS := [104.0, 250.0, 396.0, 542.0]

const GRID_X := 286.0
const GRID_Y := 116.0
const SLOT_W := 112.0
const SLOT_H := 86.0
const SLOT_GAP := 6.0

const PANEL_RECT := Rect2(900.0, 104.0, 356.0, 512.0)

const CLASS_ICON := {
	"knight": "t1_k_knight", "archer": "t1_a_archer", "warrior": "t1_w_warr",
	"magi": "t1_m_mage", "thief": "t2_t_thief",
}
const STAT_ICON := {"str": "stats_str", "vit": "stats_vit", "int": "stats_int", "agi": "stats_agi"}
const STAT_NAME := {"str": "力", "vit": "体", "int": "智", "agi": "敏"}

var _state: Dictionary = {}
var _place_id := ""
var _selected := -1
var _candidate_stats: Dictionary = {}
var _labels: Dictionary = {}
var _cards: Dictionary = {}
var _slots: Array = []
var _btn_recruit: Button
var _detail_avatar: TextureRect
var _bg: TextureRect
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	if SaveSystem.data.is_empty():
		SaveSystem.load_game()
	_rng.randomize()
	_load_state()
	_build_background()
	_build_top()
	_build_places()
	_build_grid()
	_build_detail()
	_build_bottom()
	if not _place_id.is_empty():
		_set_place_background(_place_id)
	_refresh()


# ────────────────────────────── 状态 ──────────────────────────────

func _load_state() -> void:
	var calendar := DayLoopSystem._calendar_from(SaveSystem.data, {})
	var year := RecruitmentSystem.year_for_calendar(int(calendar.year))
	_state = RecruitmentSystem.from_save_dict(SaveSystem.data.get("recruitment", {}), year, int(calendar.month))
	var dlc := ContentDB.get_dlc()
	RecruitmentSystem.load_unique_state(_state, SaveSystem.data, dlc)
	_state = RecruitmentSystem.advance_unique_days(_state, 0, {"dlc": dlc, "ctx": _requirements()}).state
	for candidate: Dictionary in _state.candidates:
		if candidate.get("unique") is Dictionary:
			var instance := String(candidate.unique.get("unit_id", ""))
			candidate.unique.display = candidate.unique.get("display_zh", RecruitmentSystem.unique_name(instance, dlc))
	_place_id = RecruitmentSystem.place_of_state(_state)
	_selected = -1
	_candidate_stats = {}


func _requirements() -> Dictionary:
	return RecruitmentSystem.requirements_from_save(SaveSystem.data, ContentDB.get_dlc())


func _save_state() -> void:
	var calendar := DayLoopSystem._calendar_from(SaveSystem.data, {})
	var year := RecruitmentSystem.year_for_calendar(int(calendar.year))
	SaveSystem.data["recruitment"] = RecruitmentSystem.to_save_dict(_state, RecruitmentSystem.pool_year_for(year))
	RecruitmentSystem.save_unique_state(_state, SaveSystem.data)
	RecruitmentSystem.record_league_wins(SaveSystem.data, ContentDB.get_dlc())
	SaveSystem.save_game()


func _facilities() -> Dictionary:
	# 与升级设施界面共用 "upgrade_facility" 键（单一事实源）；旧键 facilities 只读兼容
	return UFS.state_from_save(SaveSystem.data)


func _gold() -> int:
	return int(SaveSystem.data.get("gold", 0))


# ────────────────────────────── 背景 / 顶栏 ──────────────────────────────

func _build_background() -> void:
	var base := ColorRect.new()
	base.color = UI.INK
	base.set_anchors_preset(Control.PRESET_FULL_RECT)
	base.z_index = -40
	add_child(base)
	_bg = TextureRect.new()
	_bg.name = "Bg"
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_bg.position = Vector2.ZERO
	_bg.size = Vector2(UI.VW, UI.VH)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg.z_index = -30
	add_child(_bg)
	UI.dim(self, 0.42, -28)
	UI.stage_lighting(self)


func _set_place_background(place_id: String) -> void:
	var p := RecruitmentSystem.get_place(place_id)
	var path := ""
	for key in ["scene_texture", "scene_fallback"]:
		var cand := String(p.get(key, ""))
		if cand != "" and ResourceLoader.exists(cand):
			path = cand
			break
	if path.is_empty():
		_bg.texture = null
		return
	_bg.texture = UI.region(path, UI.SCENE_RECT)


func _build_top() -> void:
	var title := UI.label(self, "招募所", Vector2(28, 18), 700.0, 32, UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, 4)
	title.name = "Title"
	UI.label(self, "派出招募队，寻找新伙伴", Vector2(30, 56), 400.0, 12,
		Color(0.86, 0.80, 0.94, 0.60), HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["resource"] = UI.label(self, "", Vector2(760, 26), 500.0, 20,
		UI.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 3)
	UI.divider(self, Vector2(24, 86), 1232.0, UI.GOLD, 0.35)


# ────────────────────────────── 地点卡 ──────────────────────────────

func _build_places() -> void:
	var places := RecruitmentSystem.places()
	var selection: Dictionary = RecruitmentSystem.data().sprites.selection
	for index in places.size():
		var place: Dictionary = places[index]
		var location := String(place.id)
		var card := UI.button(self, "", Rect2(CARD_X, CARD_YS[index], CARD_W, CARD_H), "plain")
		card.name = "Place_%s" % location
		card.pressed.connect(_on_place.bind(location))
		_cards[location] = card
		var region: Array = selection[location].idle
		var illustration := TextureRect.new()
		illustration.name = "Landscape"
		illustration.texture = UI.region(ATLAS, Rect2(region[0] + 4, region[1] + 6, 160, 204))
		illustration.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		illustration.position = Vector2(10, 10)
		illustration.size = Vector2(80, 102)
		illustration.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(illustration)
		UI.label(card, place.name_zh, Vector2(102, 10), 130, 22, UI.GOLD_HI).name = "PlaceName"
		UI.label(card, "搜索费 %d 金" % place.gold, Vector2(102, 46), 130, 15, UI.TEXT)
		UI.label(card, "耗时 %d 天" % place.days, Vector2(102, 68), 130, 14, UI.TEXT)
		UI.label(card, "", Vector2(101, 91), 136, 13, UI.GOLD_HI).name = "PlaceStatus"


func _on_place(place_id: String) -> void:
	if not RecruitmentSystem.unlock_ok(place_id, _facilities()):
		_set_status("%s 未解锁：%s" % [RecruitmentSystem.place_name(place_id), RecruitmentSystem.unlock_text(place_id)])
		return
	if bool(_state.get("searching", false)):
		_set_status("正在招募中，先等结果（当前地点：%s）" % RecruitmentSystem.place_name(_place_id))
		return
	if int(_state.get("window_days", 0)) > 0:
		_set_status("请先处理当前名单，或等待保留期结束。")
		return
	_place_id = place_id
	_set_status("已选%s，搜索费 %d 金，耗时 %d 天。签约另付，请预留金币。" % [RecruitmentSystem.place_name(place_id), RecruitmentSystem.gold_of(place_id), RecruitmentSystem.days_of(place_id)])
	_state["place"] = RecruitmentSystem.place_index(place_id)
	_selected = -1
	_candidate_stats = {}
	_set_place_background(place_id)
	AudioBus.play_sfx(load("res://assets/audio/Clicked.wav"))
	_refresh()


# ────────────────────────────── 候选网格 ──────────────────────────────

func _build_grid() -> void:
	var head := UI.label(self, "候选名单", Vector2(GRID_X, 92), 300.0, 17, UI.GOLD_HI, HORIZONTAL_ALIGNMENT_LEFT, 3)
	head.name = "GridHead"
	_labels["window"] = UI.label(self, "", Vector2(GRID_X + 120, 92), 380.0, 14,
		UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	var guide := UI.panel(self, Rect2(GRID_X, 404, 584, 190))
	guide.name = "UniqueGuide"
	_labels["unique"] = UI.label(self, "", Vector2(GRID_X + 14, 412), 556.0, 14,
		UI.GOLD_HI, HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["unique"].name = "UniqueStatus"
	_labels.unique.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels.unique.size.y = 174
	var empty := UI.panel(self, Rect2(GRID_X, 136, 584, 250))
	empty.name = "EmptyList"
	empty.add_theme_stylebox_override("panel", UI.surface(Color("#241b32dc"), Color("#5d486d"), 14))
	for index in 3:
		UI.avatar(empty, ["knight", "archer", "magician"][index], Rect2(142 + index * 100, 16, 88, 102))
	_labels["empty_title"] = UI.label(empty, "", Vector2(12, 130), 560, 23, UI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	_labels["empty_body"] = UI.label(empty, "", Vector2(12, 166), 560, 16, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_labels.empty_body.size.y = 64


func _rebuild_slots() -> void:
	for s: Control in _slots:
		s.queue_free()
	_slots.clear()
	var cands: Array = _state.get("candidates", [])
	for i in cands.size():
		var c: Dictionary = cands[i]
		var col := i % 5
		var row := i / 5
		var b := Button.new()
		b.name = "Slot_%d" % i
		b.position = Vector2(GRID_X + col * (SLOT_W + SLOT_GAP), GRID_Y + row * (SLOT_H + SLOT_GAP))
		b.size = Vector2(SLOT_W, SLOT_H)
		b.custom_minimum_size = b.size
		b.focus_mode = Control.FOCUS_ALL
		UI.style_button(b, "plain", 12)
		b.disabled = bool(c.get("empty", false))
		b.pressed.connect(func() -> void: _on_slot(i))
		add_child(b)
		_slots.append(b)
		var icon_key := String(CLASS_ICON.get(String(c.get("class_key", "")), ""))
		var rect := _icon_rect(icon_key)
		var avatar_drawn := false
		if not bool(c.get("empty", false)):
			# 候选头像：SmallAvatarsAtlas 的 ui_classadv_char_*（按 class_key → 职业 id 映射，
			# 见 klo_ui.gd 的 AVATAR_BY_UNIT）。查不到时回退下面的原版职业剪影。
			var av := UI.avatar(b, String(c.get("class_key", "")), Rect2(3, 4, 43, 52))
			if av != null:
				avatar_drawn = true
				var chip_tex := UI.class_icon_tex(String(c.get("class_key", "")))
				if chip_tex != null:
					var chip := TextureRect.new()
					chip.name = "SlotClassChip"
					chip.texture = chip_tex
					chip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
					chip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
					chip.position = Vector2(SLOT_W - 18, SLOT_H - 18)
					chip.size = Vector2(15, 15)
					chip.modulate = Color(0.92, 0.88, 0.78, 0.70)
					chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
					b.add_child(chip)
		if not avatar_drawn and rect.size() == 4 and not bool(c.get("empty", false)):
			var icon := _tex(ICON_ATLAS, rect)
			if icon != null:
				var ir := TextureRect.new()
				ir.texture = icon
				ir.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				ir.stretch_mode = TextureRect.STRETCH_SCALE
				ir.size = Vector2(float(rect[2]), float(rect[3]))
				ir.position = Vector2(6, 10)
				ir.scale = Vector2(34.0 / float(rect[2]), 36.0 / float(rect[3]))
				ir.mouse_filter = Control.MOUSE_FILTER_IGNORE
				b.add_child(ir)
		var txt := ""
		var is_uniq := c.get("unique") != null
		if bool(c.get("empty", false)):
			txt = "空槽"
		elif is_uniq:
			txt = "★ %s\n%d 级" % [String((c["unique"] as Dictionary).get("display", "独特角色")), int(c.get("level", 0))]
		else:
			txt = "%s\n%d 级" % [_class_name_zh(c.class_key), int(c.level)]
		var l := Label.new()
		l.text = txt
		l.position = Vector2(48, 8)
		l.size = Vector2(SLOT_W - 52, SLOT_H - 16)
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.tooltip_text = "%s\n签约费 %d 金" % [txt, int(c.get("salary", 0))]
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", UI.MUTED if bool(c.get("empty", false)) else (UI.GOLD_HI if is_uniq else UI.TEXT))
		l.add_theme_color_override("font_outline_color", UI.INK)
		l.add_theme_constant_override("outline_size", 2)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(l)
		# unique 候选：金色标记（原版独一无二角色在列表里以稀有度 Unique 呈现，名称/颜色表未导出 → 用金色兜底）
		if is_uniq:
			b.add_theme_stylebox_override("normal", UI.plate_box(Color(0.42, 0.32, 0.08, 0.96), 5, 12))
			b.add_theme_stylebox_override("hover", UI.plate_box(Color(0.55, 0.42, 0.12, 0.98), 5, 12))
			var tag := UI.label(b, "十杰" if c.has("hero_id") else "独特", Vector2(6, SLOT_H - 20), 62.0, 11, UI.GOLD_HI,
				HORIZONTAL_ALIGNMENT_LEFT, 2)
			tag.name = "UniqueTag"
			tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if i == _selected:
			_highlight_slot(b)


func _highlight_slot(b: Button) -> void:
	UI.style_button(b, "primary", 12)


func _preview_stats(candidate: Dictionary) -> Dictionary:
	if not candidate.has("preview_stats"):
		candidate.preview_stats = RecruitmentSystem.candidate_stats(candidate, _rng)
	return candidate.preview_stats


func _on_slot(index: int) -> void:
	var cands: Array = _state.get("candidates", [])
	if index < 0 or index >= cands.size():
		return
	_selected = index
	_candidate_stats = {}
	var c: Dictionary = cands[index]
	if not bool(c.get("empty", false)):
		_candidate_stats = _preview_stats(c)
	AudioBus.play_sfx(load("res://assets/audio/Clicked.wav"))
	_refresh()


# ────────────────────────────── 详情面板 ──────────────────────────────

func _build_detail() -> void:
	var panel := UI.panel(self, PANEL_RECT, {"tint": Color(0.12, 0.08, 0.18, 0.92)})
	panel.name = "DetailPanel"
	_sprite(ATLAS, RecruitmentSystem.data().get("sprites", {}).get("name_bar", []),
		Vector2(274, 97), Vector2(PANEL_RECT.position.x + 20, PANEL_RECT.position.y + 14))
	_labels["name"] = UI.label(self, "—", Vector2(PANEL_RECT.position.x + 44, PANEL_RECT.position.y + 50),
		172.0, 22, UI.GOLD_HI, HORIZONTAL_ALIGNMENT_LEFT, 4)
	# 候选头像（SmallAvatarsAtlas，名字条右侧；无对应头像时隐藏，保留原布局）
	_detail_avatar = UI.avatar(self, "knight",
		Rect2(PANEL_RECT.position.x + 226, PANEL_RECT.position.y + 42, 70, 80), {"z": 2})
	if _detail_avatar != null:
		_detail_avatar.name = "DetailAvatar"
		_detail_avatar.visible = false
	_labels["class"] = UI.label(self, "", Vector2(PANEL_RECT.position.x + 24, PANEL_RECT.position.y + 126),
		300.0, 16, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT, 3)
	_labels["rarity"] = UI.label(self, "", Vector2(PANEL_RECT.position.x + 24, PANEL_RECT.position.y + 152),
		300.0, 14, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	# 四维（原版 stats_str/vit/int/agi 图标）
	var y0 := PANEL_RECT.position.y + 178.0
	for key: String in ["str", "vit", "int", "agi"]:
		var idx := ["str", "vit", "int", "agi"].find(key)
		_sprite(ATLAS, RecruitmentSystem.data().get("sprites", {}).get("stats_icon", {}).get(key, []),
			Vector2(26, 26), Vector2(PANEL_RECT.position.x + 24, y0 + idx * 32))
		_labels["stat_" + key] = UI.label(self, "%s —" % STAT_NAME[key],
			Vector2(PANEL_RECT.position.x + 60, y0 + idx * 32 - 2), 250.0, 15,
			UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["salary"] = UI.label(self, "签约费 —", Vector2(PANEL_RECT.position.x + 24, y0 + 132),
		310.0, 14, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	_btn_recruit = UI.royal_button(self, "签约录用", Rect2(PANEL_RECT.position.x + 24,
		PANEL_RECT.position.y + 366, 308, 62), "primary", 21)
	_btn_recruit.name = "RecruitBtn"
	_btn_recruit.pressed.connect(_request_recruit)
	_labels["hint"] = UI.label(self, "", Vector2(PANEL_RECT.position.x + 20, PANEL_RECT.position.y + 458),
		318.0, 13, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels.hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels.hint.size.y = 50


# ────────────────────────────── 底栏 ──────────────────────────────

func _build_bottom() -> void:
	_labels["status"] = UI.label(self, "", Vector2(272, 634), 620.0, 15,
		Color(1, 0.86, 0.55), HORIZONTAL_ALIGNMENT_LEFT, 3)
	var btn_start := UI.button(self, "开始招募", Rect2(GRID_X, 664, 150, 40), "action", 16)
	btn_start.name = "BtnStart"
	btn_start.pressed.connect(_request_search)
	var btn_day := UI.button(self, "推进一天", Rect2(GRID_X + 162, 664, 120, 40), "plain", 16)
	btn_day.name = "BtnDay"
	btn_day.pressed.connect(_on_day)
	var btn_back := UI.button(self, "返回王座厅", Rect2(1120, 664, 140, 40), "plain", 16)
	btn_back.name = "BtnBack"
	btn_back.pressed.connect(_on_back)
	_labels.status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels.status.position.y = 608
	_labels.status.size = Vector2(620, 50)


func _request_search() -> void:
	if not _place_id.is_empty():
		var cost := RecruitmentSystem.gold_of(_place_id)
		if cost >= 1000 and cost <= _gold():
			UI.confirm(self, "派出招募队", "前往%s搜索，支付 %d 金，余额 %d 金。候选人签约费另付。" % [RecruitmentSystem.place_name(_place_id), cost, _gold() - cost], "开始招募", _on_start)
			return
	_on_start()


func _on_start() -> void:
	if _place_id.is_empty():
		_set_status("先选一个招募地点")
		return
	if int(_state.get("window_days", 0)) > 0:
		_set_status("当前结果还没处理完（剩 %d 天），先挑选或等窗口结束" % int(_state.get("window_days", 0)))
		return
	var r := RecruitmentSystem.start_search(_state, _place_id, _gold(), _facilities())
	if not bool(r["ok"]):
		match String(r["reason"]):
			"locked":
				_set_status("%s 未解锁：%s" % [RecruitmentSystem.place_name(_place_id), RecruitmentSystem.unlock_text(_place_id)])
			"no_gold":
				_set_status(UI.insufficient(RecruitmentSystem.gold_of(_place_id), _gold()))
			"already_searching":
				_set_status("已经在招募中")
			_:
				_set_status("无法开始招募")
		return
	_state = r["state"]
	SaveSystem.data["gold"] = int(r["gold"])
	_selected = -1
	_candidate_stats = {}
	_save_state()
	_set_status("已派出招募队前往 %s，%d 天后回来（- %d 金）" % [
		RecruitmentSystem.place_name(_place_id), RecruitmentSystem.days_of(_place_id), RecruitmentSystem.gold_of(_place_id)])
	AudioBus.play_sfx(load("res://assets/audio/Clicked.wav"))
	_refresh()


func _on_day() -> void:
	# 统一日循环入口：日历 +1 天，招募搜索/候选窗口天数由 DayLoopSystem 逐日推进并写回存档。
	# 本场景只负责把当前招募状态落盘、读回结果并更新 UI（回调结构不变）。
	_save_state()
	var day := DayLoopSystem.advance(1, {"save": SaveSystem.data, "rng": _rng})
	if not bool(day.get("ok", false)):
		_set_status("推进失败：" + String(day.get("reason", "")))
		return
	var rc: Dictionary = day.get("recruitment", {})
	_load_state()
	if bool(rc.get("completed", false)):
		var uniq_note := ""
		if _state.get("unique_found", false) and not _state.candidates.is_empty():
			uniq_note = "　★ 出现独特角色：%s" % _state.candidates[0].unique.display
		_set_status("招募结果已到：%d 个候选，%d 天内挑选%s" % [
			Array(_state.get("candidates", [])).size(), RecruitmentSystem.search_window_days(), uniq_note])
		AudioBus.play_sfx(load("res://assets/audio/ClassAdvanced.wav"))
	elif int(rc.get("window_closed", 0)) > 0:
		_set_status("结果窗口已过，候选已离开")
	else:
		_set_status("时间推进了一天（%s）" % String(day.get("date", "")))
	_save_state()
	_refresh()


func _class_name_zh(profession: String) -> String:
	return "机械骑士" if profession == "android_guy" else ClsDB.display_name(profession)


func _deployment() -> String:
	return "加入出战队伍" if GameState.ally_units().size() < GameState.party_capacity() else "进入替补，可在王座厅换人"


func _request_recruit() -> void:
	if _selected < 0 or _selected >= _state.candidates.size():
		return
	var candidate: Dictionary = _state.candidates[_selected]
	var check := RecruitmentSystem.signing_check(_state, candidate, _gold(), _requirements(), ContentDB.get_dlc())
	if not check.ok:
		_set_status(check.text)
		_refresh_detail()
		return
	var title := _class_name_zh(candidate.class_key)
	if candidate.unique is Dictionary:
		title = candidate.unique.display
	var message := "%s %d 级 将%s。\n一次性支付 %d 金，签约后剩余 %d 金。" % [
		title, int(candidate.level), _deployment(), check.cost, _gold() - int(check.cost)]
	UI.confirm(self, "确认签约", message, "支付 %d 金" % check.cost, _on_recruit.bind(candidate))


func _on_recruit(expected: Dictionary = {}) -> void:
	if _selected < 0 or _selected >= _state.candidates.size():
		_set_status("先点一个候选")
		return
	if not expected.is_empty() and not is_same(expected, _state.candidates[_selected]):
		_set_status("名单已变化，请重新确认。")
		return
	var roster: Array = SaveSystem.data.get("recruitment_roster", [])
	var dlc := ContentDB.get_dlc()
	var result := RecruitmentSystem.recruit(_state, _selected, roster.size(), 0, _rng, _gold(), _requirements(), dlc)
	if not result.ok:
		_set_status(result.get("text", "招募失败"))
		_refresh_detail()
		return
	var destination := _deployment()
	var unit: Dictionary = result.unit
	_state = result.state
	SaveSystem.data.gold = result.gold
	roster.append(unit)
	SaveSystem.data["recruitment_roster"] = roster
	Party.discover(SaveSystem.data, unit.unit_id)
	if unit.has("hero_id"):
		var heroes: Dictionary = SaveSystem.data.get("dlc_heroes", {})
		SaveSystem.data["dlc_heroes"] = ClassAdv.record_hero_state(heroes, unit.hero_id, {
			"recruited": true, "awakened": false, "track": unit.track, "level": unit.level,
		})
	var ach_note := _fire_recruit_achievements(unit)
	_selected = -1
	_candidate_stats = {}
	_save_state()
	var title := _class_name_zh(unit.unit_id)
	if unit.unique is Dictionary:
		title = "★ " + String(unit.unique.display)
	_set_status("已签约 %s %d 级，支付 %d 金，%s。%s" % [title, unit.level, result.cost, destination, ach_note])
	AudioBus.play_sfx(load("res://assets/audio/ClassAdvanced.wav"))
	_refresh()


## 成就事件钩子：招募成功 → unit_recruited；带 unique → 再发 unique_recruited（含 unit_id/field）。
## 原版 AddAchievementCount 调用点未导出，这里按成就描述（R1-R17）接线。
func _fire_recruit_achievements(unit: Dictionary) -> String:
	var ach_data := AchievementSystem.apply_dlc_achievements(_json("res://data/achievements.json"), ContentDB.get_dlc())
	if ach_data.is_empty():
		return ""
	var ast := AchievementSystem.load_state(ach_data, SaveSystem.data)
	var events: Array = [{"event": "unit_recruited", "ctx": {"unique": unit.get("unique") != null}}]
	if unit.get("unique") != null:
		var ud := unit["unique"] as Dictionary
		events.append({"event": "unique_recruited", "ctx": {
			"unit_id": String(ud.get("unit_id", "")),
			"field": String(ud.get("field", "")),
		}})
	var r := AchievementSystem.on_events(ast, ach_data, events)
	AchievementSystem.save_state(r["state"], SaveSystem.data)
	var unlocked: Array = r.get("unlocked", [])
	if unlocked.is_empty():
		return ""
	var names := AchievementSystem.display_names(ach_data, unlocked)
	return "　成就解锁：%s" % "、".join(names)


func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _on_back() -> void:
	_save_state()
	GameState.goto_hub()


# ────────────────────────────── 刷新 ──────────────────────────────

func _refresh() -> void:
	# 默认选中第一个非空候选（原版也是进入结果页就显示第一个单位）
	var cands_now: Array = _state.get("candidates", [])
	if _selected < 0 and not cands_now.is_empty():
		for i in cands_now.size():
			if not bool(cands_now[i].get("empty", false)):
				_selected = i
				_candidate_stats = _preview_stats(cands_now[i])
				break
	_labels["resource"].text = "金币 %d   ·   水晶 %d   ·   设施 %d" % [
		_gold(), int(SaveSystem.data.get("kurestal", 0)), RecruitmentSystem.facility_level(_facilities())]
	# 地点卡状态
	for pid: String in RecruitmentSystem.place_ids():
		var card: Button = _cards[pid]
		var unlocked := RecruitmentSystem.unlock_ok(pid, _facilities())
		var selected := pid == _place_id and unlocked
		UI.style_button(card, "primary" if selected else "plain", 16)
		card.modulate = Color.WHITE if unlocked else Color(0.76, 0.74, 0.83)
		var status: Label = card.get_node("PlaceStatus")
		status.text = "已选中" if selected else "可搜索"
		if not unlocked:
			status.text = RecruitmentSystem.unlock_text(pid)
		card.tooltip_text = "%s · %s" % [RecruitmentSystem.place_name(pid), status.text]
	_rebuild_slots()
	_refresh_detail()
	_refresh_unique_guide()
	# 窗口/搜索进度
	var searching := bool(_state.get("searching", false))
	var window := int(_state.get("window_days", 0))
	if searching:
		_labels["window"].text = "招募中 · 还剩 %d / %d 天" % [int(_state.get("days_left", 0)), int(_state.get("days_total", 0))]
	elif window > 0:
		_labels["window"].text = "结果保留 %d 天" % window
	else:
		_labels["window"].text = ""
	$EmptyList.visible = cands_now.is_empty()
	_labels.empty_title.text = "招募队正在寻找伙伴" if searching else "从哪里招募伙伴？"
	_labels.empty_body.text = "还需等待 %d 天。可以先安排训练。" % int(_state.days_left) if searching else "选择左侧地点，再派出招募队。\n结果送达后，候选名单会保留 7 天。"
	$BtnStart.disabled = searching or window > 0 or _place_id.is_empty()
	if searching:
		UI.guide(self, "recruit_wait", "等待招募队", "可以先回王座厅安排训练，或在这里推进日期。名单送达后请及时挑选。", Rect2(442, 662, 128, 42))
	elif window > 0:
		UI.guide(self, "recruit_list", "招募名单已到", "选择头像查看能力和签约费，确认后一次性付款。出战位置满时，新伙伴进入替补。", Rect2(284, 114, 112, 86))
	else:
		UI.guide(self, "recruit", "派出招募队", "选择地点后点击开始招募。乡镇搜索费 500 金，签约另付。开局每名普通伙伴需预留 1200～1400 金。", Rect2(20, 104, 240, 122))
	if _labels["status"].text.is_empty():
		if searching:
			_set_status("招募队前往 %s，还剩 %d 天" % [RecruitmentSystem.place_name(_place_id), int(_state.get("days_left", 0))])
		elif window > 0:
			_set_status("招募结果已到（%d 个候选）：%d 天内挑选，过期离开" % [Array(_state.get("candidates", [])).size(), window])
		elif _place_id.is_empty():
			_set_status("选择一个招募地点开始（乡镇 5 天 / 500 金）")
		else:
			_set_status("已选 %s：%d 天 / %d 金，点「开始招募」" % [
				RecruitmentSystem.place_name(_place_id), RecruitmentSystem.days_of(_place_id),
				RecruitmentSystem.gold_of(_place_id)])


func _refresh_unique_guide() -> void:
	if _place_id.is_empty():
		_labels.unique.text = "独特伙伴 · 选择地点查看招募条件。每次搜索最多遇见一位。\n签约只付一次，出战位置已满的伙伴将进入替补。"
		return
	var dlc := ContentDB.get_dlc()
	var context := _requirements()
	var searching := bool(_state.searching)
	var window := int(_state.window_days) > 0
	if not searching and not window:
		context.gold = maxi(0, _gold() - RecruitmentSystem.gold_of(_place_id))
	var lines := PackedStringArray(["独特伙伴 · 每次至多一位，已签约的伙伴不会再次出现。"])
	if not dlc.is_empty():
		lines[0] = "独特伙伴 · 每次至多一位，优先十杰。请在搜索费之外预留签约费。"
	for entry: Dictionary in RecruitmentSystem.unique_pool_of(_place_id, true, dlc):
		var instance := String(entry.unit_id)
		var title := RecruitmentSystem.unique_name(instance, dlc)
		var status := "可遇见"
		if _state.unique_owned.has(instance):
			status = "已签约"
		elif window and _state.unique_found and _state.candidates[0].unique.unit_id == instance:
			status = "已在本次名单中"
		elif not RecruitmentSystem.hero_override(instance, dlc).is_empty():
			var price := RecruitmentSystem.hero_recruit_price(dlc, instance)
			title += "（%d 金）" % price
			var check := RecruitmentSystem.hero_requirements_ok(dlc, instance, context)
			var missing := PackedStringArray()
			for condition: Dictionary in check.missing:
				if condition.key == "gold":
					missing.append("还差 %d 金" % (price - int(context.gold)))
				else:
					missing.append(condition.text_zh)
			if not missing.is_empty():
				status = "、".join(missing)
		elif not _state.unique_enabled.has(instance):
			var remaining := RecruitmentSystem.unique_activation_days() - int(_state.unique_day_counts.get(instance, 0))
			status = "再过 %d 天可遇见" % remaining
		lines.append("%s · %s" % [title, status])
	_labels.unique.text = "\n".join(lines)


func _refresh_detail() -> void:
	var cands: Array = _state.get("candidates", [])
	var has := _selected >= 0 and _selected < cands.size()
	var c: Dictionary = cands[_selected] if has else {}
	var empty := has and bool(c.get("empty", false))
	if not has or empty:
		_labels["name"].text = "—"
		_labels["class"].text = "" if not has else "空槽"
		_labels["rarity"].text = ""
		for key: String in ["str", "vit", "int", "agi"]:
			_labels["stat_" + key].text = "%s —" % STAT_NAME[key]
		_labels["salary"].text = "签约费 —"
		_btn_recruit.disabled = true
		_labels["hint"].text = "选择候选人查看属性与一次性签约费。"
		_btn_recruit.tooltip_text = ""
		if _detail_avatar != null:
			_detail_avatar.visible = false
		return
	var ck := String(c.get("class_key", ""))
	if _detail_avatar != null:
		var av := UI.avatar_tex(ck)
		_detail_avatar.texture = av
		_detail_avatar.visible = av != null
	var uq = c.get("unique")
	if uq != null:
		_labels["name"].text = "★ %s" % String((uq as Dictionary).get("display", "独特角色"))
		_labels["name"].add_theme_color_override("font_color", UI.GOLD_HI)
	else:
		_labels["name"].text = "候选人 %d" % (int(c.get("slot", 0)) + 1)
		_labels["name"].add_theme_color_override("font_color", UI.GOLD_HI)
	_labels["class"].text = "%s · %d 级" % [_class_name_zh(ck), int(c.get("level", 0))]
	var rar = c.get("rarity")
	if uq != null:
		_labels["rarity"].text = "唯一  ·  招募后不再出现"
		_labels["rarity"].add_theme_color_override("font_color", UI.GOLD_HI)
	else:
		var rank := clampi(int(rar), 0, 3) if rar != null else 0
		_labels.rarity.text = ["常见", "罕见", "稀有", "唯一"][rank] if rar != null else ""
		_labels.rarity.add_theme_color_override("font_color", [UI.TEXT, UI.OK_GREEN, Color("#9ecfff"), UI.GOLD_HI][rank])
	var st := _candidate_stats
	var vals := {
		"str": st.get("str", "—"), "vit": st.get("sta", "—"),
		"int": st.get("int", "—"), "agi": st.get("agi", "—"),
	}
	for key: String in ["str", "vit", "int", "agi"]:
		_labels["stat_" + key].text = "%s %s" % [STAT_NAME[key], str(vals[key])]
	var check := RecruitmentSystem.signing_check(_state, c, _gold(), _requirements(), ContentDB.get_dlc())
	_labels["salary"].text = "一次性签约费 %d 金" % check.cost
	_btn_recruit.disabled = not check.ok
	_labels["hint"].text = "签约后将%s。" % _deployment() if check.ok else check.text
	_btn_recruit.tooltip_text = _labels.hint.text


func _set_status(text: String) -> void:
	_labels["status"].text = text


# ────────────────────────────── 素材 ──────────────────────────────

## 按目标尺寸画原版精灵：TextureRect 的最小尺寸会被贴图尺寸顶住，所以用 scale 缩，
## 保证与原版图集比例一致（不做拉伸变形，宽高各自按 rect 缩放）。
func _sprite(atlas: String, rect: Array, target: Vector2, pos: Vector2) -> TextureRect:
	if not (rect is Array and rect.size() == 4):
		return null
	var t := _tex(atlas, rect)
	if t == null:
		return null
	var tr := TextureRect.new()
	tr.texture = t
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.size = Vector2(float(rect[2]), float(rect[3]))
	tr.position = pos
	tr.scale = Vector2(target.x / maxf(1.0, float(rect[2])), target.y / maxf(1.0, float(rect[3])))
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tr)
	return tr


func _tex(atlas: String, rect: Array) -> Texture2D:
	if rect is Array and rect.size() == 4:
		var r := Rect2(float(rect[0]), float(rect[1]), float(rect[2]), float(rect[3]))
		return UI.region(atlas, r)
	return null


func _icon_rect(key: String) -> Array:
	if key.is_empty():
		return []
	return ClsDB.class_icon_rect(key)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_back()
		return
	if not UI.debug_enabled():
		return
	var k := event as InputEventKey
	if k == null or not k.pressed:
		return
	match k.keycode:
		KEY_F1:
			# 设施状态与 UpgradeFacilitySystem 同构：count -1(未升级) → 0(LV1) → 1(LV2) → 2(LV3) → 3(LV4)
			# 写入统一走 UFS.write_to_save（写 "upgrade_facility"，并清掉旧键 facilities）
			var f := _facilities()
			var c := int(f.get("admin", -1)) + 1
			if c > 3:
				c = -1
			f["admin"] = c
			UFS.write_to_save(SaveSystem.data, f)
			SaveSystem.save_game()
			_set_status("调试：行政办公室 → %d 级" % (c + 1))
			_refresh()
		KEY_F2:
			SaveSystem.data["gold"] = _gold() + 1000
			SaveSystem.save_game()
			_set_status("调试：金币 +1000")
			_refresh()
		KEY_F3:
			_on_day()
		KEY_F4:
			if _place_id.is_empty():
				_set_status("调试：先选一个招募地点")
				return
			var pool := RecruitmentSystem.unique_pool_of(_place_id, true, ContentDB.get_dlc())
			var picked := {}
			for u: Dictionary in pool:
				var uid := String(u.get("unit_id", ""))
				if uid.is_empty():
					continue
				if Array(_state.get("unique_enabled", [])).has(uid):
					continue
				if Array(_state.get("unique_owned", [])).has(uid):
					continue
				picked = u
				break
			if picked.is_empty():
				_set_status("调试：该地点没有可激活的独特角色（已激活或已招募）")
				return
			var activation := RecruitmentSystem.activate_unique(_state, picked.unit_id, _requirements(), ContentDB.get_dlc())
			if not activation.ok:
				_set_status("尚未满足招募条件，请查看独特伙伴提示。")
				return
			_state = activation.state
			_save_state()
			_set_status("调试：已激活独特角色 %s" % RecruitmentSystem.unique_name(picked.unit_id, ContentDB.get_dlc()))
			_refresh()
