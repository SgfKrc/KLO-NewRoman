extends Control
## 招募界面（Recruitment）—— 还原原版「选择招募地点 → 等待天数 → 7 天内从候选里挑人」。
##
## 视觉：assets/ui/RecruitmentAtlas.png 的原版精灵（rect 从 Unity UIAtlas 直读，见 data/recruitment.json.sprites）
##   place 卡（idle/selected/locked）、RECRUIT UNIT 按钮（idle/unav）、职业小图标（GenericWindowAtlas 的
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
const CLASS_NAME_ZH := {"knight": "骑士", "archer": "弓箭手", "warrior": "勇士", "magi": "魔法师", "thief": "盗贼"}
const STAT_ICON := {"str": "stats_str", "vit": "stats_vit", "int": "stats_int", "agi": "stats_agi"}
const STAT_NAME := {"str": "力", "vit": "体", "int": "智", "agi": "敏"}

var _state: Dictionary = {}
var _place_id := ""
var _selected := -1
var _candidate_stats: Dictionary = {}
var _labels: Dictionary = {}
var _cards: Dictionary = {}
var _slots: Array = []
var _btn_recruit: TextureButton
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
	var saved: Dictionary = SaveSystem.data.get("recruitment", {})
	if saved.is_empty():
		_state = RecruitmentSystem.new_state()
	else:
		_state = RecruitmentSystem.from_save_dict(saved)
		# 候选窗口剩余天数不在 Rec* 存档字段里（from_save_dict 会重置为 7），
		# 日循环统一入口把它写在扩展键 _window_days 上，这里读回以保持连续。
		if saved.has("_window_days"):
			_state["window_days"] = maxi(0, int(saved["_window_days"]))
	_load_unique_state()
	_place_id = RecruitmentSystem.place_of_state(_state)


# ── unique 独特角色：激活/拥有/天数（原版 EventUniqueCharManager 的 iXxxDayCount 与 isUni*Enable）──
# 存档键 recruitment_unique 是**重制扩展键**（原版没有独立键，开关是 static bool + PlayerPrefs Uni*Days/Completed）。
const UNIQUE_KEY := "recruitment_unique"


func _load_unique_state() -> void:
	var u: Dictionary = SaveSystem.data.get(UNIQUE_KEY, {})
	if u is Dictionary and not u.is_empty():
		_state["unique_enabled"] = Array(u.get("enabled", []))
		_state["unique_owned"] = Array(u.get("owned", []))
		var counts = u.get("day_counts", {})
		_state["unique_day_counts"] = counts if counts is Dictionary else {}


func _save_unique_state() -> void:
	SaveSystem.data[UNIQUE_KEY] = {
		"enabled": Array(_state.get("unique_enabled", [])),
		"owned": Array(_state.get("unique_owned", [])),
		"day_counts": _state.get("unique_day_counts", {}),
		"_note": "重制扩展键：原版把 isUni*Enable 放 static bool、Uni*Days/Completed 放 PlayerPrefs；机制见 data/recruitment.json.unique_units.mechanism",
	}


func _save_state() -> void:
	var d := RecruitmentSystem.to_save_dict(_state)
	# 原版 Rec* 存档键里没有"候选窗口剩余天数"；日循环统一入口用扩展键 _window_days 延续窗口。
	if int(_state.get("window_days", 0)) > 0:
		d["_window_days"] = int(_state["window_days"])
	SaveSystem.data["recruitment"] = d
	_save_unique_state()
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
	var title := UI.label(self, "招募 · RECRUITMENT", Vector2(28, 18), 700.0, 32, UI.GOLD, HORIZONTAL_ALIGNMENT_LEFT, 4)
	title.name = "Title"
	UI.label(self, "RECRUITMENT OFFICE", Vector2(30, 56), 400.0, 12,
		Color(0.86, 0.80, 0.94, 0.60), HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["resource"] = UI.label(self, "", Vector2(760, 26), 500.0, 20,
		UI.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 3)
	UI.divider(self, Vector2(24, 86), 1232.0, UI.GOLD, 0.35)


# ────────────────────────────── 地点卡 ──────────────────────────────

func _build_places() -> void:
	var ids := RecruitmentSystem.place_ids()
	for i in ids.size():
		var pid := String(ids[i])
		var btn := TextureButton.new()
		btn.name = "Place_%s" % pid
		btn.texture_normal = _tex(ATLAS, _place_rect(pid, "idle"))
		btn.texture_hover = _tex(ATLAS, _place_rect(pid, "selected"))
		btn.texture_pressed = _tex(ATLAS, _place_rect(pid, "selected"))
		btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		btn.ignore_texture_size = true
		btn.custom_minimum_size = Vector2.ZERO
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.pressed.connect(func() -> void: _on_place(pid))
		add_child(btn)
		btn.position = Vector2(CARD_X, float(CARD_YS[i]))
		btn.size = Vector2(CARD_W, CARD_H)
		_cards[pid] = btn
		var p := RecruitmentSystem.get_place(pid)
		var nm := UI.label(self, String(p.get("name_zh", pid)), Vector2(CARD_X + 8, float(CARD_YS[i]) + 4),
			200.0, 20, UI.TEXT, HORIZONTAL_ALIGNMENT_LEFT, 4)
		nm.name = "PlaceName_%s" % pid
		var sub := UI.label(self, "%d 天 / %d 金" % [int(p.get("days", 0)), int(p.get("gold", 0))],
			Vector2(CARD_X + 8, float(CARD_YS[i]) + 26), 200.0, 13,
			Color(1, 0.86, 0.55, 0.9), HORIZONTAL_ALIGNMENT_LEFT, 3)
		sub.name = "PlaceSub_%s" % pid


func _place_rect(place_id: String, state: String) -> Array:
	var sel: Dictionary = RecruitmentSystem.data().get("sprites", {}).get("selection", {})
	var entry: Dictionary = sel.get(place_id, {})
	if state == "locked":
		var locked = entry.get("locked", null)
		if locked is Array:
			return locked
		state = "idle"
	var r = entry.get(state, null)
	if r is Array:
		return r
	return []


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
	_set_status("已选择%s，花费 %d 金币，耗时 %d 天。" % [RecruitmentSystem.place_name(place_id), RecruitmentSystem.gold_of(place_id), RecruitmentSystem.days_of(place_id)])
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
	# unique 状态行（原版 isUni*Enable 开关；eventDurationDay 未导出 → 明示）
	_labels["unique"] = UI.label(self, "", Vector2(GRID_X, 566), 600.0, 13,
		UI.GOLD_HI, HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["unique"].name = "UniqueStatus"
	var empty := UI.panel(self, Rect2(GRID_X, 162, 584, 330))
	empty.name = "EmptyList"
	empty.add_theme_stylebox_override("panel", UI.surface(Color("#241b32dc"), Color("#5d486d"), 14))
	for index in 3:
		UI.avatar(empty, ["knight", "archer", "magician"][index], Rect2(142 + index * 100, 46, 88, 102))
	_labels["empty_title"] = UI.label(empty, "", Vector2(12, 168), 560, 23, UI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	_labels["empty_body"] = UI.label(empty, "", Vector2(12, 222), 560, 16, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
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
			txt = "★ %s\nLv.%d" % [String((c["unique"] as Dictionary).get("display", "独特角色")), int(c.get("level", 0))]
		else:
			txt = "%s\nLv.%d" % [String(CLASS_NAME_ZH.get(String(c.get("class_key", "")), "?")), int(c.get("level", 0))]
		var l := Label.new()
		l.text = txt
		l.position = Vector2(48, 8)
		l.size = Vector2(SLOT_W - 52, SLOT_H - 16)
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.tooltip_text = txt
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
			var tag := UI.label(b, "UNIQUE", Vector2(6, SLOT_H - 20), 62.0, 11, UI.GOLD_HI,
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
	_labels["salary"] = UI.label(self, "工资 —", Vector2(PANEL_RECT.position.x + 24, y0 + 132),
		310.0, 14, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	# RECRUIT UNIT 原版按钮（idle / unav）
	_btn_recruit = TextureButton.new()
	_btn_recruit.name = "RecruitBtn"
	var btn_sprites: Dictionary = RecruitmentSystem.data().get("sprites", {}).get("recruit_btn", {})
	_btn_recruit.texture_normal = _tex(ATLAS, btn_sprites.get("idle", []))
	_btn_recruit.texture_hover = _tex(ATLAS, btn_sprites.get("rover", []))
	_btn_recruit.texture_disabled = _tex(ATLAS, btn_sprites.get("unav", []))
	_btn_recruit.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	_btn_recruit.ignore_texture_size = true
	_btn_recruit.custom_minimum_size = Vector2.ZERO
	_btn_recruit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_btn_recruit.pressed.connect(_on_recruit)
	add_child(_btn_recruit)
	_btn_recruit.position = Vector2(PANEL_RECT.position.x + 96, PANEL_RECT.position.y + 364)
	_btn_recruit.size = Vector2(163, 100)
	_labels["hint"] = UI.label(self, "", Vector2(PANEL_RECT.position.x + 20, PANEL_RECT.position.y + 472),
		318.0, 12, UI.MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)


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
			UI.confirm(self, "派出招募队", "前往%s招募，花费 %d 金币。" % [RecruitmentSystem.place_name(_place_id), cost], "开始招募", _on_start)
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


func _on_recruit() -> void:
	if _selected < 0:
		_set_status("先点一个候选")
		return
	var roster: Array = SaveSystem.data.get("recruitment_roster", [])
	var r := RecruitmentSystem.recruit(_state, _selected, roster.size(), GameState.party_capacity(), _rng)
	if not bool(r["ok"]):
		match String(r["reason"]):
			"empty_slot":
				_set_status("空槽不能招募")
			"roster_full":
				_set_status("编队已满，请先在王座厅扩充编队。" if roster.size() < 5 else "编队已满，最多上阵 5 位伙伴。")
			_:
				_set_status("招募失败")
		return
	_state = r["state"]
	roster.append(r["unit"])
	SaveSystem.data["recruitment_roster"] = roster
	_selected = -1
	_candidate_stats = {}
	_save_state()
	var u: Dictionary = r["unit"]
	var uid := String(u["unit_id"])
	var zh := String(CLASS_NAME_ZH.get(uid, uid))
	var lv := int(u["level"])
	var ach_note := _fire_recruit_achievements(u)
	if u.get("unique") != null:
		var ud := u["unique"] as Dictionary
		_set_status("已招募独特角色：★ %s（%s Lv.%d）—— 一次性，之后不再投放%s" % [
			String(ud.get("display", "")), zh, lv, ach_note])
	else:
		_set_status("已招募：%s Lv.%d%s" % [zh, lv, ach_note])
	AudioBus.play_sfx(load("res://assets/audio/ClassAdvanced.wav"))
	_refresh()


## 成就事件钩子：招募成功 → unit_recruited；带 unique → 再发 unique_recruited（含 unit_id/field）。
## 原版 AddAchievementCount 调用点未导出，这里按成就描述（R1-R17）接线。
func _fire_recruit_achievements(unit: Dictionary) -> String:
	var ach_data := _json("res://data/achievements.json")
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
	return "　成就解锁：%s" % ", ".join(unlocked)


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
		var btn: TextureButton = _cards.get(pid, null)
		if btn == null:
			continue
		var unlocked := RecruitmentSystem.unlock_ok(pid, _facilities())
		var is_sel := pid == _place_id and unlocked
		btn.texture_normal = _tex(ATLAS, _place_rect(pid, "idle" if unlocked else "locked"))
		btn.texture_hover = _tex(ATLAS, _place_rect(pid, "selected" if unlocked else "locked"))
		btn.texture_pressed = btn.texture_hover
		btn.modulate = Color(1, 1, 1, 1) if unlocked else Color(0.82, 0.82, 0.9, 0.85)
		if is_sel:
			btn.texture_normal = _tex(ATLAS, _place_rect(pid, "selected"))
	_rebuild_slots()
	_refresh_detail()
	# unique 状态（原版 EventUniqueCharManager 的 isUni*Enable 开关；eventDurationDay 未导出 → 明示）
	if _labels.has("unique"):
		if _place_id.is_empty():
			_labels["unique"].text = "每个地点都可能遇见不同的独特伙伴。"
		else:
			var ustat := RecruitmentSystem.unique_status(_place_id, _state)
			var ad = ustat.get("activation_days")
			var ad_txt := "等待事件" if ad == null else "%d 天" % int(ad)
			_labels["unique"].text = "独特角色 %s：激活 %d · 待投放 %d · 已招募 %d ／ 共 %d（激活门槛 %s）" % [
				RecruitmentSystem.place_name(_place_id),
				Array(ustat.get("active", [])).size(),
				Array(ustat.get("pending", [])).size(),
				Array(ustat.get("owned", [])).size(),
				int(ustat.get("total", 0)), ad_txt]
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
		UI.guide(self, "recruit_list", "招募名单已到", "选择头像查看候选人的能力，确认后加入编队。请留意名单保留时间。", Rect2(284, 114, 112, 86))
	else:
		UI.guide(self, "recruit", "派出招募队", "选择左侧地点，再点击下方的开始招募。乡镇招募需要 500 金币，资金不足可先做任务。", Rect2(20, 104, 240, 122))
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
		_labels["salary"].text = "工资 —"
		_btn_recruit.disabled = true
		_labels["hint"].text = "选择候选人查看属性和每日工资。"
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
		_labels["name"].text = "候选 #%d" % (int(c.get("slot", 0)) + 1)
		_labels["name"].add_theme_color_override("font_color", UI.GOLD_HI)
	_labels["class"].text = "%s · Lv.%d" % [String(CLASS_NAME_ZH.get(ck, ck)), int(c.get("level", 0))]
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
	var rar_id := 0 if c.get("rarity") == null else int(c.get("rarity"))
	var enum_id := RecruitmentSystem.unit_enum_id_by_key(ck)
	var rng := RecruitmentSystem.salary_range_for(enum_id, int(c.get("level", 1)), rar_id)
	_labels["salary"].text = "工资 %d~%d 金/天" % [int(rng[0]), int(rng[1])]
	_btn_recruit.disabled = false
	_labels["hint"].text = "招募后将自动加入出战编队。"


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
			_set_status("调试：行政办公室 → LV%d" % (c + 1))
			_refresh()
		KEY_F2:
			SaveSystem.data["gold"] = _gold() + 1000
			SaveSystem.save_game()
			_set_status("调试：金币 +1000")
			_refresh()
		KEY_F3:
			_on_day()
		KEY_F4:
			# 演示：模拟 EventUniqueCharManager.ActivateXxx()（原版 eventDurationDay 到点自动调用，
			# 该数值未导出 → 演示里用按键手动激活，避免伪造天数阈值）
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
			_state = RecruitmentSystem.activate_unique(_state, String(picked["unit_id"]), {}, ContentDB.get_dlc())["state"]
			_save_state()
			_set_status("调试：已激活独特角色 %s（模拟 ActivateXxx，原版由 eventDurationDay 触发）"
				% String(picked.get("display", "")))
			_refresh()
