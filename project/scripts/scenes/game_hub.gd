extends Control
## Lobby（原版「王座厅」主界面）—— 按原版 ingame_main_lobby.png 重做。
##
## 原版结构（截图直读，tmp/shots/orig/ingame_main_lobby.png）：
##   世界地图背景（压暗 + 斜纹遮罩）
##   顶栏：年 / 月 / 周 / 日 + 周内日金色分段进度条 + 金币 / 水晶 / TP
##   7 图标导航：招募 / 训练 / 单位 / **下一场比赛 N DAYS**（金徽章）/ 任务（红点）/ 联赛 / 设置
##   底部编队条 5 孔：单位槽（LV + 头像 + 名字 + HP 条）/ 空槽 / LOCKED（-3000）
##   底栏：制作组 / 音效 / 音量 / 更多游戏
##
## 重制约定（docs/hub-lobby.md）：
##   · 数据全部实时读 SaveSystem.data（day/calendar/gold/kurestal/tp/league/units/player_unit），
##     日历由 DayLoopSystem._calendar_from 还原（与日循环同一份规则），TP 上限取
##     DayLoopSystem._full_tp（基数 + 训练设施加成），赛程倒计时取 LeagueSystem 的规则。
##   · 导航只调 GameState 既有入口（goto_scene / goto_menu / goto_credits），不碰系统逻辑。
##   · 图标一律从 assets/ui 的现成图集 sprite 裁切（AtlasTexture，不改原图）；
##     某个 sprite 取不到时该项退回「文字按钮」并在 meta.nav_icon 记空串（测试会检查）。
##   · 原版有、素材里没有的（设置齿轮、挂锁、日历格、口哨）：用同类图集图形近似或文字，
##     逐项列在文档「差异 / 遗留」里，不伪造。

const UI := preload("res://scripts/ui/klo_ui.gd")
const DayLoopSystem := preload("res://scripts/systems/day_loop_system.gd")
const LeagueSystem := preload("res://scripts/systems/league_system.gd")

const DATA_LEAGUE := "res://data/league.json"
const BGM := "res://assets/audio/TKL2 - The Village.wav"

# ── 原版 Lobby 取样色 ───────────────────────────────────────
const INK := Color("#0B090E")
const BAR_TINT := Color(0.50, 0.48, 0.56, 0.96)     # 顶栏/导航条底（噪点瓦片调色）
const BAR_FALLBACK := Color(0.09, 0.08, 0.11, 0.94) # 瓦片缺失时的纯色底
const SLOT_BG := Color(0.10, 0.09, 0.13, 0.86)
const SLOT_EMPTY := Color(0.07, 0.06, 0.09, 0.72)
const SLOT_LOCKED := Color(0.11, 0.10, 0.13, 0.90)
const GOLD := Color("#F2C14E")
const GOLD_HI := Color("#FFE08A")
const GOLD_DEEP := Color("#C89A32")
const CRYSTAL := Color("#B98CF0")
const TP_CYAN := Color("#7FE3D4")
const TEXT := Color("#F2EFF5")
const MUTED := Color("#9C93A8")
const LOCK_GREY := Color("#8A8494")
const HP_RED := Color("#C9443F")
const PURPLE_LINE := Color("#5B3A86")
const NAV_BADGE_BG := Color(0.16, 0.09, 0.26, 0.98)

# ── 布局（1280×720 固定视口）────────────────────────────────
const VW := 1280.0
const VH := 720.0
const TOPBAR_H := 56.0
const NAVBAR_H := 64.0
const PARTY_H := 150.0
const FOOTER_H := 36.0
const PARTY_TOP := VH - FOOTER_H - PARTY_H   # 556

# ── 7 图标导航（原版顺序）───────────────────────────────────
## atlas/sprite 取自 data/ui_sprites.json（APK 序列化直读的 rect 表）。
## settings 没有 settings.tscn → 指向主菜单（goto=menu，不新增场景）。
const NAV := [
	{"id": "recruit", "label": "招募", "scene": "res://scenes/recruitment.tscn",
		"atlas": "GenericWindowAtlas", "sprite": "ui_spot_icon_character_rumor"},
	{"id": "training", "label": "训练", "scene": "res://scenes/training.tscn",
		"atlas": "AtlasUpgradeFacility", "sprite": "ui_upgfac_upgtier_train2_i"},
	{"id": "units", "label": "单位", "scene": "res://scenes/classdb.tscn",
		"atlas": "GenericWindowAtlas", "sprite": "uui_classicons_small_t1_k_knight"},
	{"id": "nextmatch", "label": "下一场比赛", "scene": "res://scenes/league.tscn",
		"atlas": "GenericWindowAtlas", "sprite": "ui_league_announcement_laurel", "badge": true},
	{"id": "quest", "label": "任务", "scene": "res://scenes/quest.tscn",
		"atlas": "QuestAtlas", "sprite": "ui_quest_questinfo_img_icon_quest_scroll"},
	{"id": "league", "label": "联赛", "scene": "res://scenes/league.tscn",
		"atlas": "GenericWindowAtlas", "sprite": "ui_league_icon_medium_village"},
	{"id": "settings", "label": "设置", "scene": "", "goto": "settings",
		"atlas": "GenericWindowAtlas", "sprite": "uui_classicons_small_t2_k_templar"},
]

## 底栏「更多系统」面板：原版 7 图标之外的系统入口（导航栏只放原版那 7 个）。
## path 不存在时该按钮不生成（与旧版「按场景存在性动态生成」语义一致）。
const EXTRA_ENTRIES := [
	{"label": "职业进阶", "path": "res://scenes/classadv.tscn", "icon": "uui_classicons_small_t1_k_knight"},
	{"label": "黑市", "path": "res://scenes/market.tscn", "icon": "lobby_top_bar_resources_gold"},
	{"label": "地下城", "path": "res://scenes/dungeon.tscn", "icon": "ui_quest_questinfo_img_icon_quest_scroll"},
	{"label": "连胜竞技场", "path": "res://scenes/battlethon.tscn", "icon": "ui_league_icon_medium_village"},
	{"label": "升级设施", "path": "res://scenes/upgrade_facility.tscn", "icon": "ui_upgfac_upgtier_train2_i"},
	{"label": "围城", "path": "res://scenes/siege.tscn", "icon": "uui_classicons_small_t2_k_templar"},
	{"label": "成就", "path": "res://scenes/achievement.tscn", "icon": "lobby_top_bar_resources_kurestal"},
	{"label": "世界地图", "path": "res://scenes/world_map.tscn", "icon": "ui_spot_icon_character_rumor"},
]

## LOCKED 槽的解锁价（原版截图：钱袋 -3000）
const LOCKED_PRICE := 3000

var _labels: Dictionary = {}
var _nav_buttons: Array = []
var _more_panel: UI.Overlay
var _more_panel_inner: Control
var _league_days := LeagueSystem.DEFAULT_DAYS_BEFORE_MATCH


func _ready() -> void:
	if ResourceLoader.exists(BGM):
		AudioBus.play_bgm(load(BGM))
	_build()


# ══════════════════════════════════════════════════════════
# 构建
# ══════════════════════════════════════════════════════════

func _build() -> void:
	var cal := _calendar()
	_league_days = _next_match_days()
	_build_background()
	_build_topbar(cal)
	_build_navbar()
	_build_party()
	_build_footer()
	_build_more_panel()
	_build_calendar()
	_first_visit()


func _build_background() -> void:
	var base := ColorRect.new()
	base.name = "Base"
	base.color = INK
	base.position = Vector2.ZERO
	base.size = Vector2(VW, VH)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base.z_index = -40
	add_child(base)

	# MapAtlas 的世界地图比其它场景图高（MAP_RECT），cover 裁切铺满后整体压暗
	UI.scene_bg(self, "MapAtlas", {
		"rect": UI.MAP_RECT,
		"tint": Color(1.26, 1.18, 1.31),
		"z": -30,
		"stretch": TextureRect.STRETCH_KEEP_ASPECT_COVERED,
	})
	UI.dim(self, 0.12, -28)
	# 顶栏与编队条之间再收一层上下渐变，避免地图细节压过 UI
	UI.vgradient(self, Color(0.03, 0.02, 0.05, 0.80), Color(0.03, 0.02, 0.05, 0.0),
		Rect2(0, TOPBAR_H + NAVBAR_H, VW, 150), -26)
	UI.vgradient(self, Color(0.03, 0.02, 0.05, 0.0), Color(0.03, 0.02, 0.05, 0.90),
		Rect2(0, PARTY_TOP - 150, VW, 200), -26)
	_build_map_deco()


class TradeRoute extends Node2D:
	var points: PackedVector2Array

	func _draw() -> void:
		for index in points.size() - 1:
			var start := points[index]
			var finish := points[index + 1]
			var bend := (start + finish) * 0.5 + Vector2(0, 65 if index == 1 else -46)
			var count := maxi(1, roundi(start.distance_to(finish) / 13.0))
			for marker in range(3, count - 2):
				var weight := float(marker) / count
				var point := start.lerp(bend, weight).lerp(bend.lerp(finish, weight), weight)
				draw_circle(point, 3.3, Color("#261c24c9"))
				draw_circle(point, 1.8, Color("#ffdb8ccc"))
		for point in points:
			draw_circle(point, 46, Color("#130f1a8f"))
			draw_arc(point, 43, 0, TAU, 64, Color("#f6cf82a6"), 1.4, true)
			draw_arc(point, 39, 0, TAU, 64, Color("#f6cf8244"), 1.0, true)


func _build_map_deco() -> void:
	var spots := [
		{"kind": "village", "pos": Vector2(192, 278), "w": 58, "label": "乡镇招募", "target": "recruitment"},
		{"kind": "town", "pos": Vector2(427, 364), "w": 62, "label": "升级设施", "target": "upgrade_facility"},
		{"kind": "capital", "pos": Vector2(700, 276), "w": 74, "label": "世界地图", "target": "world_map"},
		{"kind": "city", "pos": Vector2(1012, 228), "w": 66, "label": "围城", "target": "siege"},
	]
	var route := TradeRoute.new()
	route.z_index = -26
	for entry in spots:
		route.points.append(entry.pos)
	add_child(route)
	for s in spots:
		var w := float(s["w"])
		var h := w * 0.92
		var tr := UI.castle_icon(self, String(s["kind"]),
			Rect2(Vector2(s["pos"]) - Vector2(w * 0.5, h * 0.5), Vector2(w, h)),
			Color(1.0, 0.94, 0.96, 0.94), -25)
		if tr != null:
			tr.name = "MapDeco_" + String(s["kind"])
			var spot := Button.new()
			spot.name = "Map_" + String(s.target)
			spot.position = s.pos - Vector2(65, 48)
			spot.size = Vector2(130, 130)
			spot.tooltip_text = String(s.label)
			spot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			spot.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
			spot.add_theme_stylebox_override("hover", UI.surface(Color("#ffde771a"), GOLD_HI, 14))
			spot.add_theme_stylebox_override("pressed", UI.surface(Color("#4d3a5866"), GOLD, 14))
			spot.add_theme_stylebox_override("focus", UI.focus_box())
			var caption := UI.panel(spot, Rect2(10, 90, 110, 32))
			caption.add_theme_stylebox_override("panel", UI.surface(Color("#25192deb"), Color("#987352"), 12))
			var title := UI.label(caption, s.label, Vector2.ZERO, 110, 16, GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER, 1)
			title.size.y = 32
			spot.pressed.connect(GameState.goto_scene.bind("res://scenes/%s.tscn" % s.target))
			add_child(spot)


# ── 顶栏 ──────────────────────────────────────────────────

func _build_topbar(cal: Dictionary) -> void:
	var bar := Control.new()
	bar.name = "TopBar"
	bar.position = Vector2.ZERO
	bar.size = Vector2(VW, TOPBAR_H)
	bar.z_index = 20
	add_child(bar)
	_bar_bg(bar, Rect2(0, 0, VW, TOPBAR_H))

	# 年 / 月 / 周 / 日（原版「年 1810 月 2 周 4 日」）
	var date_text := "年 %d　　月 %d　　周 %d　　日 %d" % [
		int(cal.get("year", 1)), int(cal.get("month", 1)),
		int(cal.get("week", 1)), int(cal.get("day", 1)),
	]
	var dl := UI.label(bar, date_text, Vector2(18, 12), 344.0, 22, TEXT,
		HORIZONTAL_ALIGNMENT_LEFT, 3)
	dl.name = "DateLabel"
	dl.size = Vector2(344, 32)
	dl.z_index = 22
	_labels["date"] = dl

	# 日历格（原版日期后的日历图标；素材里没有日历，用 QuestAtlas 的「需要时间」沙漏近似）
	UI.pic(bar, "QuestAtlas", "ui_quest_questinfo_info_timereq_icon",
		Rect2(368, 10, 22, 30), Color(0.86, 0.84, 0.90), 22)

	# 周内日进度（7 段，已过为金色）
	_build_day_progress(bar, int(cal.get("day", 1)))

	# DLC-1：封地标签（只在 DLC 开启时创建；关闭时顶栏结构与文案逐字不变）
	_build_home_label(bar)

	# 右侧资源：金币 / 水晶 / TP（图标就是 APK 里 Lobby 顶栏那三张）
	_labels["gold"] = _resource(bar, "GenericWindowAtlas", "lobby_top_bar_resources_gold",
		Rect2(846, 13, 26, 28), str(int(SaveSystem.data.get("gold", 0))),
		Rect2(880, 12, 112, 30), GOLD, "GoldLabel", 21)
	_labels["crystal"] = _resource(bar, "GenericWindowAtlas", "lobby_top_bar_resources_kurestal",
		Rect2(1000, 12, 30, 28), str(int(SaveSystem.data.get("kurestal", 0))),
		Rect2(1036, 12, 100, 30), CRYSTAL, "CrystalLabel", 21)
	var tp := int(SaveSystem.data.get("tp", 0))
	var full := _full_tp()
	_labels["tp"] = _resource(bar, "GenericWindowAtlas", "lobby_top_bar_resources_tp",
		Rect2(1146, 11, 24, 30), "%d/%d" % [tp, full],
		Rect2(1176, 12, 88, 30), TP_CYAN, "TpLabel", 20)
	# 资源块之间的深色分隔（原版三块各自独立）
	for x in [832.0, 988.0, 1134.0]:
		var sep := ColorRect.new()
		sep.color = Color(0.02, 0.02, 0.03, 0.9)
		sep.position = Vector2(x, 8)
		sep.size = Vector2(2, TOPBAR_H - 16)
		sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sep.z_index = 22
		bar.add_child(sep)

	_hline(bar, TOPBAR_H - 2, PURPLE_LINE, 22)
	_hline(bar, 0, PURPLE_LINE, 22)


func _build_day_progress(bar: Control, day: int) -> void:
	var track := Control.new()
	track.name = "DayProgress"
	track.position = Vector2(400, 22)
	track.size = Vector2(200, 12)
	track.z_index = 22
	bar.add_child(track)
	var seg_w := 26.0
	var gap := 3.0
	for i in 7:
		var seg := ColorRect.new()
		seg.name = "DaySeg%d" % (i + 1)
		seg.color = GOLD if i < day else Color(0.17, 0.15, 0.21, 0.92)
		seg.position = Vector2(i * (seg_w + gap), 0)
		seg.size = Vector2(seg_w, 12)
		seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track.add_child(seg)
	_labels["day_progress"] = track


func _resource(bar: Control, atlas: String, sprite: String, icon_rect: Rect2,
		value: String, value_rect: Rect2, color: Color, label_name: String,
		font_size: int) -> Label:
	var tr := UI.pic(bar, atlas, sprite, icon_rect, Color.WHITE, 22)
	if tr != null:
		tr.name = label_name + "Icon"
	var l := UI.label(bar, value, value_rect.position, value_rect.size.x, font_size,
		color, HORIZONTAL_ALIGNMENT_LEFT, 3)
	l.name = label_name
	l.size = Vector2(value_rect.size.x, value_rect.size.y)
	l.z_index = 22
	return l


## DLC-1（§5.1）顶栏「封地」标签：只在 DLC 开启时创建，显示玩家起点领地的覆写全名
## （world_state.player_start_location_id → locations_override[*].display_name_zh）。
## DLC 关闭时立刻返回、一个节点都不建 —— 原版顶栏结构与文案逐字不变。
func _build_home_label(bar: Control) -> void:
	var ovr: Dictionary = ContentDB.get_locations_override()
	if ovr.is_empty():
		return
	var lid := String(ContentDB.world_state().get("player_start_location_id", "village_01"))
	if lid.is_empty():
		lid = "village_01"
	var entry = ovr.get(lid, {})
	if not (entry is Dictionary):
		return
	var zh := String((entry as Dictionary).get("display_name_zh", ""))
	if zh.is_empty():
		return
	var l := UI.label(bar, "封地　%s" % zh, Vector2(602, 16), 228.0, 16, GOLD_HI,
		HORIZONTAL_ALIGNMENT_LEFT, 3)
	l.name = "HomeTerritory"
	l.size = Vector2(228, 26)
	l.z_index = 22
	l.clip_text = true


# ── 7 图标导航 ──────────────────────────────────────────────

func _build_navbar() -> void:
	var bar := Control.new()
	bar.name = "NavBar"
	bar.position = Vector2(0, TOPBAR_H)
	bar.size = Vector2(VW, NAVBAR_H)
	bar.z_index = 20
	add_child(bar)
	_bar_bg(bar, Rect2(0, 0, VW, NAVBAR_H))

	var n := NAV.size()
	var w := VW / float(n)
	_nav_buttons.clear()
	for i in n:
		var item: Dictionary = NAV[i]
		var rect := Rect2(i * w, 0, w, NAVBAR_H)
		if bool(item.get("badge", false)):
			# 原版中间的金色徽章比导航条更高，上下各溢出 10px
			rect = Rect2(i * w + 6.0, -10.0, w - 12.0, NAVBAR_H + 20.0)
		var b := _make_nav(item, rect)
		bar.add_child(b)
		_nav_buttons.append(b)
	# 格间分隔线（原版深色细缝）
	for i in range(1, n):
		var sep := ColorRect.new()
		sep.color = Color(0.02, 0.02, 0.03, 0.85)
		sep.position = Vector2(i * w - 1.0, 4)
		sep.size = Vector2(2, NAVBAR_H - 8)
		sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sep.z_index = 21
		bar.add_child(sep)

	_hline(bar, NAVBAR_H - 2, Color(0.02, 0.02, 0.03, 0.85), 21)


func _make_nav(item: Dictionary, rect: Rect2) -> Button:
	var badge := bool(item.get("badge", false))
	var b := Button.new()
	b.name = "Nav_" + String(item.get("id", ""))
	b.text = ""
	b.position = rect.position
	b.size = rect.size
	b.custom_minimum_size = rect.size
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = String(item.get("label", ""))
	b.set_meta("nav_id", String(item.get("id", "")))
	b.set_meta("nav_label", String(item.get("label", "")))
	b.set_meta("nav_scene", String(item.get("scene", "")))
	b.set_meta("nav_goto", String(item.get("goto", "")))
	_style_nav(b, badge)

	var tex := UI.sprite_from(String(item.get("atlas", "")), String(item.get("sprite", "")))
	b.set_meta("nav_icon", String(item.get("sprite", "")) if tex != null else "")
	var w := rect.size.x
	var h := rect.size.y

	if badge:
		# 金边 + 深紫内芯 + 左右月桂枝（月桂取自联赛公告图集，裁左右半边）
		var inner := UI.panel(b, Rect2(3, 3, w - 6, h - 6),
			{"tint": NAV_BADGE_BG, "margin": 8, "z": 1})
		if inner != null:
			inner.name = "BadgeInner"
		_pic_region(b, "GenericWindowAtlas", Rect2(0, 741, 62, 159),
			Rect2(7, 10, 24, 62), GOLD, 2)
		_pic_region(b, "GenericWindowAtlas", Rect2(259, 741, 62, 159),
			Rect2(w - 31, 10, 24, 62), GOLD, 2)
		var t1 := UI.label(b, "下一场比赛", Vector2(0, 12), w, 14, GOLD_HI,
			HORIZONTAL_ALIGNMENT_CENTER, 3)
		t1.name = "BadgeCaption"
		t1.size = Vector2(w, 20)
		t1.z_index = 3
		var t2 := UI.label(b, ("还有 %d 天" % _league_days) if _league_days > 0 else "比赛日", Vector2(0, 36), w, 19, TEXT,
			HORIZONTAL_ALIGNMENT_CENTER, 3)
		t2.name = "BadgeDays"
		t2.size = Vector2(w, 24)
		t2.z_index = 3
		_labels["next_match"] = t2
	else:
		if tex != null:
			var tr := TextureRect.new()
			tr.name = "Icon"
			tr.texture = tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.position = Vector2((w - 36.0) * 0.5, 5)
			tr.size = Vector2(36, 36)
			tr.modulate = Color(0.96, 0.95, 1.0, 0.94) if String(item["id"]) != "settings" \
				else Color(0.82, 0.80, 0.88, 0.88)
			tr.z_index = 2
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(tr)
		else:
			# 图标不可用 → 退回文字按钮（测试读 meta.nav_icon 为空即判定）
			b.text = String(item.get("label", ""))
			b.add_theme_font_size_override("font_size", 15)
		var cap := UI.label(b, String(item.get("label", "")), Vector2(0, 44), w, 12,
			Color(0.78, 0.75, 0.84), HORIZONTAL_ALIGNMENT_CENTER, 2)
		cap.name = "NavCaption"
		cap.size = Vector2(w, 18)
		cap.z_index = 2

	var dot := _quest_dot_count() if item.id == "quest" else 0
	if String(item.get("id", "")) == "quest" and dot > 0:
		var badge_box := Panel.new()
		badge_box.name = "QuestDot"
		badge_box.position = Vector2(w * 0.5 + 13.0, 4)
		badge_box.size = Vector2(20, 20)
		badge_box.z_index = 4
		badge_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge_box.add_theme_stylebox_override("panel", UI.solid_box(Color("#C4282B"), 9, 0))
		b.add_child(badge_box)
		var num := UI.label(badge_box, str(dot), Vector2(0, 1), 20, 13, TEXT,
			HORIZONTAL_ALIGNMENT_CENTER, 2)
		num.name = "QuestDotNum"
		var active: Dictionary = SaveSystem.data.get("quests", {}).get("active_quests", {})
		b.tooltip_text = ("有 %d 个可接任务" if active.is_empty() else "有 %d 个任务进行中") % dot
		num.size = Vector2(20, 18)
		num.z_index = 5

	b.pressed.connect(func() -> void: _on_nav(item))
	return b


func _style_nav(b: Button, badge: bool) -> void:
	var normal: Color
	var hover: Color
	var pressed: Color
	if badge:
		normal = GOLD
		hover = GOLD_HI
		pressed = GOLD_DEEP
	else:
		normal = Color(0.10, 0.09, 0.13, 0.72)
		hover = Color(0.22, 0.19, 0.28, 0.92)
		pressed = Color(0.06, 0.05, 0.08, 0.96)
	b.add_theme_stylebox_override("normal", UI.solid_box(normal, 9, 2))
	b.add_theme_stylebox_override("hover", UI.solid_box(hover, 9, 2))
	b.add_theme_stylebox_override("pressed", UI.solid_box(pressed, 9, 2))
	b.add_theme_stylebox_override("disabled", UI.solid_box(normal.darkened(0.2), 9, 2))
	b.add_theme_stylebox_override("focus", UI.focus_box())


## 圆形贴图（assets/ui/ui_circle.png 是白色实心圆）：以 center 为圆心、直径 d，
## 深色内圆叠一层就是原版编队条空槽那种空心圆环。
func _circle(parent: Node, center: Vector2, d: float, tint: Color, z: int) -> TextureRect:
	var t := UI.tex("res://assets/ui/ui_circle.png")
	if t == null:
		return null
	var tr := TextureRect.new()
	tr.texture = t
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.position = center - Vector2(d * 0.5, d * 0.5)
	tr.size = Vector2(d, d)
	tr.modulate = tint
	tr.z_index = z
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tr)
	return tr


## 裁一块图集（region 用原图像素坐标），等比居中贴到 dest。
func _pic_region(parent: Node, atlas: String, region: Rect2, dest: Rect2,
		tint: Color, z: int) -> TextureRect:
	var tex := UI.atlas_sprite(atlas, region)
	if tex == null:
		return null
	var tr := TextureRect.new()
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


# ── 底部编队条 ───────────────────────────────────────────────

func _build_party() -> void:
	var bar := Control.new()
	bar.name = "PartyBar"
	bar.position = Vector2(0, PARTY_TOP)
	bar.size = Vector2(VW, PARTY_H)
	bar.z_index = 20
	add_child(bar)
	_bar_bg(bar, Rect2(0, 0, VW, PARTY_H))

	var slots := Control.new()
	slots.name = "PartySlots"
	slots.position = Vector2.ZERO
	slots.size = Vector2(VW, PARTY_H)
	slots.z_index = 21
	bar.add_child(slots)

	var units := _party_units()
	var w := 244.0
	var gap := 8.0
	var x0 := 14.0
	for i in 5:
		var rect := Rect2(x0 + i * (w + gap), 8, w, PARTY_H - 16)
		var slot := _make_slot(i, rect, units)
		slots.add_child(slot)
	_hline(bar, 0, Color(0.30, 0.20, 0.44, 0.85), 21)


func _make_slot(index: int, rect: Rect2, units: Array) -> Control:
	var slot := Control.new()
	slot.name = "Slot%d" % (index + 1)
	slot.position = rect.position
	slot.size = rect.size
	var unit: Dictionary = units[index] if index < units.size() else {}
	# 原版：前 3 孔可放单位，后 2 孔 LOCKED（解锁价 3000）
	var locked := index >= GameState.party_capacity() and unit.is_empty()
	slot.set_meta("slot_unit", String(unit.get("unit_id", "")))
	slot.set_meta("slot_locked", locked)

	var bg := UI.panel(slot, Rect2(0, 0, rect.size.x, rect.size.y), {
		"tint": SLOT_LOCKED if locked else (SLOT_BG if not unit.is_empty() else SLOT_EMPTY),
		"margin": 10, "z": 0,
	})
	if bg != null:
		bg.name = "Bg"

	if not unit.is_empty():
		_fill_unit_slot(slot, rect, unit)
	elif locked:
		_fill_locked_slot(slot, rect)
	else:
		_fill_empty_slot(slot, rect)
	var hit := Button.new()
	hit.flat = true
	hit.name = "SlotAction"
	hit.size = rect.size
	hit.add_theme_stylebox_override("focus", UI.focus_box())
	hit.add_theme_stylebox_override("hover", UI.surface(Color(1, 0.8, 0.4, 0.08), GOLD))
	hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if locked:
		hit.tooltip_text = "花费 %d 金币解锁下一个编队位置" % LOCKED_PRICE
		hit.pressed.connect(_ask_unlock)
	elif unit.is_empty():
		hit.pressed.connect(GameState.goto_scene.bind("res://scenes/recruitment.tscn"))
	else:
		hit.tooltip_text = "查看职业图鉴"
		hit.pressed.connect(GameState.goto_scene.bind("res://scenes/classdb.tscn"))
	slot.add_child(hit)
	return slot


func _fill_unit_slot(slot: Control, rect: Rect2, unit: Dictionary) -> void:
	var unit_id := String(unit.get("unit_id", ""))
	var level := maxi(1, int(unit.get("level", 1)))
	var nm := UI.unit_name(ContentDB.get_unit(unit_id), String(unit.get("name", unit_id)))

	var lv := UI.label(slot, "LV %d" % level, Vector2(10, 6), 90, 15, MUTED,
		HORIZONTAL_ALIGNMENT_LEFT, 2)
	lv.name = "Level"
	lv.size = Vector2(90, 20)
	lv.z_index = 2

	UI.avatar(slot, unit_id, Rect2(10, 30, 74, 74), {"z": 2})
	if UI.avatar_tex(unit_id) == null:
		# 没有 SmallAvatars 头像时用职业剪影兜底，再没有就留空
		var ci := UI.class_icon_tex(unit_id)
		if ci != null:
			var tr := TextureRect.new()
			tr.name = "ClassIcon"
			tr.texture = ci
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.position = Vector2(16, 38)
			tr.size = Vector2(62, 62)
			tr.modulate = Color(0.92, 0.90, 0.98, 0.9)
			tr.z_index = 2
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.add_child(tr)

	var name_label := UI.label(slot, nm.to_upper(), Vector2(96, 26), rect.size.x - 108,
		20, TEXT, HORIZONTAL_ALIGNMENT_LEFT, 3)
	name_label.name = "UnitName"
	name_label.size = Vector2(rect.size.x - 108, 26)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.z_index = 2

	var max_hp := float(unit.get("max_hp", 0.0))
	var hp := maxf(1.0, max_hp)
	var ratio := clampf(hp / maxf(1.0, max_hp), 0.0, 1.0) if max_hp > 0.0 else 1.0
	var bar := UI.progress(slot, Rect2(96, 62, rect.size.x - 108, 14), ratio, HP_RED,
		Color(0.07, 0.05, 0.09, 0.9), 2)
	if bar != null:
		bar.name = "HpFill"
	var hp_text := UI.label(slot, "HP %d/%d" % [int(hp), int(maxf(hp, max_hp))],
		Vector2(96, 80), rect.size.x - 108, 12, MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	hp_text.name = "HpLabel"
	hp_text.size = Vector2(rect.size.x - 108, 16)
	hp_text.z_index = 2


func _fill_empty_slot(slot: Control, rect: Rect2) -> void:
	# 原版空槽：一个圆环 + 空血条（圆环用 assets/ui/ui_circle.png 白圆叠出空心）
	var cx := rect.size.x * 0.5
	var ring := _circle(slot, Vector2(cx, 60), 74.0, Color(0.34, 0.29, 0.44, 0.92), 2)
	if ring != null:
		ring.name = "EmptyRing"
		_circle(ring, Vector2(37, 37), 50.0, Color(0.07, 0.06, 0.09, 0.96), 3)

	var track := UI.progress(slot, Rect2(12, 104, rect.size.x - 24, 14), 1.0,
		Color(0.40, 0.28, 0.56, 0.92), Color(0.07, 0.06, 0.09, 0.9), 2)
	if track != null:
		track.name = "EmptyTrack"

	var empty_text := UI.label(slot, "招募伙伴", Vector2(0, 118), rect.size.x, 12, MUTED,
		HORIZONTAL_ALIGNMENT_CENTER, 2)
	empty_text.name = "EmptyLabel"
	empty_text.size = Vector2(rect.size.x, 16)
	empty_text.z_index = 2


func _fill_locked_slot(slot: Control, rect: Rect2) -> void:
	var na := UI.label(slot, "未解锁", Vector2(10, 8), 70, 14, LOCK_GREY,
		HORIZONTAL_ALIGNMENT_LEFT, 2)
	na.name = "LockedTag"
	na.size = Vector2(70, 18)
	na.z_index = 2

	var locked := UI.label(slot, "扩充编队", Vector2(0, 44), rect.size.x, 20, LOCK_GREY,
		HORIZONTAL_ALIGNMENT_CENTER, 3)
	locked.name = "LockedLabel"
	locked.size = Vector2(rect.size.x, 26)
	locked.z_index = 2

	# 价格：钱袋图标（顶栏同一张）+ -3000
	var icon := UI.pic(slot, "GenericWindowAtlas", "lobby_top_bar_resources_gold",
		Rect2(rect.size.x * 0.5 - 56.0, 98, 24, 26), Color(0.78, 0.76, 0.82), 2)
	if icon != null:
		icon.name = "LockedPriceIcon"
	var price := UI.label(slot, "-%d" % LOCKED_PRICE, Vector2(rect.size.x * 0.5 - 28.0, 98),
		96, 17, Color(0.90, 0.88, 0.94), HORIZONTAL_ALIGNMENT_LEFT, 2)
	price.name = "LockedPrice"
	price.size = Vector2(96, 26)
	price.z_index = 2


# ── 底栏 ──────────────────────────────────────────────────

func _build_footer() -> void:
	var bar := Control.new()
	bar.name = "Footer"
	bar.position = Vector2(0, VH - FOOTER_H)
	bar.size = Vector2(VW, FOOTER_H)
	bar.z_index = 20
	add_child(bar)
	_bar_bg(bar, Rect2(0, 0, VW, FOOTER_H))

	# 原版底栏「制作组 / 音效 / 音量 / 更多游戏」；重制：更多系统 / 制作组 / 音乐 / 音效 / 主菜单
	var more := UI.royal_button(bar, "王国事务  ›", Rect2(14, 4, 128, 28), "ghost", 15)
	more.name = "MoreSystemsButton"
	more.pressed.connect(_toggle_more_panel)

	var credits := UI.royal_button(bar, "制作组", Rect2(150, 4, 92, 28), "ghost", 15)
	credits.name = "CreditsButton"
	credits.pressed.connect(func() -> void: GameState.goto_credits())

	var settings: Dictionary = SaveSystem.data.get("settings", {})
	var bgm_on := bool((settings as Dictionary).get("bgm", true)) if settings is Dictionary else true
	var sfx_on := bool((settings as Dictionary).get("sfx", true)) if settings is Dictionary else true

	var bgm := UI.royal_button(bar, "音乐 开" if bgm_on else "音乐 关",
		Rect2(950, 4, 92, 28), "ghost", 15)
	bgm.name = "BgmButton"
	bgm.set_meta("audio_on", bgm_on)
	bgm.pressed.connect(func() -> void: _toggle_audio("bgm", bgm))
	_labels["bgm"] = bgm

	var sfx := UI.royal_button(bar, "音效 开" if sfx_on else "音效 关",
		Rect2(1050, 4, 92, 28), "ghost", 15)
	sfx.name = "SfxButton"
	sfx.set_meta("audio_on", sfx_on)
	sfx.pressed.connect(func() -> void: _toggle_audio("sfx", sfx))
	_labels["sfx"] = sfx

	var menu := UI.royal_button(bar, "主菜单", Rect2(1166, 4, 100, 28), "royal", 15)
	menu.name = "MenuButton"
	menu.pressed.connect(func() -> void: GameState.goto_menu())

	var diff := UI.label(bar, "难度：%s" % GameState.difficulty_zh(), Vector2(582, 4), 116,
		13, MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 2)
	# 名字沿用旧版的 "Difficulty"（test_battle_wire 按名取它断言难度文案）
	diff.name = "Difficulty"
	diff.size = Vector2(106, 28)
	diff.z_index = 2

	_hline(bar, 0, Color(0.02, 0.02, 0.03, 0.9), 21)


func _toggle_audio(key: String, btn: Button) -> void:
	var settings: Dictionary = SaveSystem.data.get("settings", {})
	if not (settings is Dictionary):
		settings = {}
	var on := not bool((settings as Dictionary).get(key, true))
	settings[key] = on
	SaveSystem.data["settings"] = settings
	# 与 main_menu 一致：运行时补开 Music / SFX 总线并静音切换（不改 AudioBus 自身）
	if on and float(settings.get(key + "_volume", 1.0)) <= 0.0:
		settings[key + "_volume"] = 1.0
	AudioBus.apply_settings(settings)
	SaveSystem.save_game()
	btn.text = ("音乐 " if key == "bgm" else "音效 ") + ("开" if on else "关")
	btn.set_meta("audio_on", on)


func _settings() -> void:
	if has_node("DialogLayer"):
		return
	var frame := UI.dialog(self, "旅程设置", Rect2(350, 120, 580, 480))
	var overlay := frame.get_parent() as UI.Overlay
	var settings: Dictionary = SaveSystem.data.get_or_add("settings", {})
	for index in 2:
		var key := "bgm" if index == 0 else "sfx"
		var caption := "背景音乐" if index == 0 else "游戏音效"
		var top := 86 + index * 56
		UI.label(frame, caption, Vector2(32, top), 130, 17)
		var slider := HSlider.new()
		slider.name = key + "_volume"
		slider.position = Vector2(184, top)
		slider.size = Vector2(282, 24)
		slider.value = float(settings.get(key + "_volume", 1.0)) * 100 if settings.get(key, true) else 0.0
		frame.add_child(slider)
		var amount := UI.label(frame, "%d%%" % slider.value, Vector2(474, top), 72, 16, GOLD_HI, HORIZONTAL_ALIGNMENT_RIGHT)
		slider.value_changed.connect(func(value: float) -> void:
			settings[key] = value > 0
			settings[key + "_volume"] = value / 100.0
			amount.text = "%d%%" % value
			AudioBus.apply_settings(settings)
			_labels[key].text = ("音乐 " if key == "bgm" else "音效 ") + ("开" if value > 0 else "关"))
	UI.label(frame, "战斗速度", Vector2(32, 205), 130, 17)
	var speeds := ButtonGroup.new()
	for rate in range(1, 4):
		var choice := UI.royal_button(frame, "%d ×" % rate, Rect2(184 + (rate - 1) * 124, 194, 114, 44), "royal", 18)
		choice.name = "Speed%d" % rate
		choice.toggle_mode = true
		choice.button_group = speeds
		choice.add_theme_stylebox_override("pressed", UI.surface(Color("#835526"), GOLD_HI))
		choice.button_pressed = int(settings.get("speed", 1)) == rate
		choice.pressed.connect(func() -> void: settings.speed = rate)
	var guides := CheckButton.new()
	guides.text = "显示新手引导"
	guides.position = Vector2(32, 258)
	guides.size = Vector2(220, 42)
	guides.button_pressed = settings.get("guides", true)
	guides.toggled.connect(func(enabled: bool) -> void:
		settings.guides = enabled
		if not enabled and has_node("Guide"):
			$Guide.queue_free())
	frame.add_child(guides)
	var replay := UI.royal_button(frame, "重看引导", Rect2(350, 258, 194, 42), "ghost", 16)
	replay.pressed.connect(func() -> void:
		SaveSystem.data["tutorial_shown"] = {}
		settings.guides = true
		overlay.close()
		await get_tree().process_frame
		_first_visit())
	UI.divider(frame, Vector2(32, 322), 512, UI.GOLD_HI, 0.3)
	var library := UI.royal_button(frame, "职业图鉴", Rect2(32, 346, 244, 42), "royal", 17)
	library.pressed.connect(func() -> void:
		overlay.close()
		GameState.goto_scene("res://scenes/classdb.tscn"))
	var menu := UI.royal_button(frame, "保存并回主菜单", Rect2(300, 346, 244, 42), "ghost", 17)
	menu.pressed.connect(func() -> void:
		overlay.close()
		GameState.goto_menu())
	var done := UI.royal_button(frame, "完成", Rect2(32, 408, 512, 46), "primary", 19)
	done.pressed.connect(overlay.close)
	done.grab_focus()
	overlay.dismissed = func() -> void: SaveSystem.save_game()


func _build_more_panel() -> void:
	_more_panel = UI.Overlay.new()
	_more_panel.name = "MorePanel"
	_more_panel.persistent = true
	_more_panel.position = Vector2.ZERO
	_more_panel.size = Vector2(VW, VH)
	_more_panel.z_index = 60
	_more_panel.visible = false
	add_child(_more_panel)

	var mask := UI.modal_mask(_more_panel, 0.66)
	if mask != null:
		mask.name = "Mask"
		mask.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
				_close_more())

	var box := UI.panel(_more_panel, Rect2(220, 132, 840, 448),
		{"tint": Color(0.13, 0.10, 0.19, 0.98), "margin": 16, "z": 61})
	if box != null:
		box.name = "MoreBox"

	_more_panel_inner = Control.new()
	_more_panel_inner.name = "MoreInner"
	_more_panel_inner.position = Vector2(220, 132)
	_more_panel_inner.size = Vector2(840, 448)
	_more_panel_inner.z_index = 62
	_more_panel.add_child(_more_panel_inner)

	var title := UI.label(_more_panel_inner, "王国事务", Vector2(28, 16), 700, 24, GOLD,
		HORIZONTAL_ALIGNMENT_LEFT, 4)
	title.name = "MoreTitle"
	title.size = Vector2(700, 32)

	var close := UI.royal_button(_more_panel_inner, "关闭", Rect2(740, 14, 76, 34),
		"ghost", 15)
	close.name = "MoreClose"
	close.pressed.connect(func() -> void: _close_more())

	var grid := GridContainer.new()
	grid.name = "MoreGrid"
	grid.columns = 2
	grid.position = Vector2(28, 66)
	grid.size = Vector2(784, 356)
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 14)
	_more_panel_inner.add_child(grid)

	for entry in EXTRA_ENTRIES:
		var path := String(entry["path"])
		if not ResourceLoader.exists(path):
			continue
		var b := Button.new()
		b.text = String(entry["label"])
		b.icon = UI.sprite_named(entry.icon)
		b.add_theme_constant_override("icon_max_width", 34)
		b.add_theme_constant_override("h_separation", 16)
		b.custom_minimum_size = Vector2(384, 66)
		b.size = Vector2(384, 66)
		UI.style_button(b, "royal", 19)
		b.pressed.connect(func() -> void:
			_close_more()
			GameState.goto_scene(path))
		grid.add_child(b)


func _toggle_more_panel() -> void:
	if _more_panel == null:
		return
	if _more_panel.visible:
		_close_more()
		return
	if has_node("Guide"):
		$Guide.hide()
		$Guide.queue_free()
	_more_panel.visible = true
	_more_panel.isolate(self)
	_more_panel_inner.get_node("MoreClose").grab_focus()


func _close_more() -> void:
	_more_panel.close()


# ── 数据读取 ────────────────────────────────────────────────

## 日循环的日历（save["calendar"] → 由 save["day"] 反推），与 DayLoopSystem 同一套规则。
func _calendar() -> Dictionary:
	return DayLoopSystem._calendar_from(SaveSystem.data, {})


## TP 上限 = 基数 + 训练设施 MAX TP 加成（DayLoopSystem 同一份计算）。
func _full_tp() -> int:
	return DayLoopSystem._full_tp(SaveSystem.data, {})


## 「下一场比赛 N DAYS」：
##   1) save["league"].days_left（已开赛的赛季，LeagueSystem.resolve_match 每次改写）
##   2) 无联赛存档 → league.json 该层 days_to_first_match（village 14 / 其余 42）
##   3) league.json 缺失 → LeagueSystem.DEFAULT_DAYS_BEFORE_MATCH（28）
func _next_match_days() -> int:
	var saved = SaveSystem.data.get("league", null)
	if saved is Dictionary and not (saved as Dictionary).is_empty():
		if (saved as Dictionary).has("days_left"):
			return maxi(0, int((saved as Dictionary)["days_left"]))
	var data := _load_json(DATA_LEAGUE)
	if not data.is_empty():
		var ids: Array = data.get("league_ids", [])
		var lid := "village"
		if not ids.is_empty():
			lid = String(ids[0])
		var idx := 0
		var leagues: Dictionary = data.get("leagues", {})
		if leagues.has(lid):
			idx = clampi(int((leagues[lid] as Dictionary).get("league_id", 0)), 0, 3)
		return LeagueSystem.first_match_days(idx, data)
	return LeagueSystem.DEFAULT_DAYS_BEFORE_MATCH


## 编队条单位：走 GameState.ally_units()（它本身就是「招募编队 → 存档 units → player_unit」的
## 既有优先级链），取前 5，HP 用 UnitStats 算出的 max_hp（存档里没有现成血量）。
## 存档里一个单位都没有时返回空数组 —— 不借用 ally_units 的占位 Archer，
## 空编队就该显示空槽。
func _party_units() -> Array:
	if not _has_party_units():
		return []
	var out: Array = []
	for u in GameState.ally_units():
		var stats = u.get("stats", {})
		var max_hp := 0.0
		if stats is Dictionary:
			max_hp = float((stats as Dictionary).get("max_hp", 0.0))
		out.append({
			"unit_id": String(u.get("unit_id", "")),
			"level": maxi(1, int(u.get("level", 1))),
			"name": String(u.get("name", "")),
			"max_hp": max_hp,
		})
		if out.size() >= 5:
			break
	return out


## 存档里有没有编队数据（三处任一非空即可）。
func _has_party_units() -> bool:
	for key in ["recruitment_roster", "units", "player_unit"]:
		var v = SaveSystem.data.get(key, null)
		if v is Dictionary and not (v as Dictionary).is_empty():
			return true
		if v is Array and not (v as Array).is_empty():
			return true
	return false


## 任务红点：存档里进行中的任务数（原版红点数字 = 可处理任务数）。
func _quest_dot_count() -> int:
	var q = SaveSystem.data.get("quests", {})
	if not (q is Dictionary):
		return 0
	var active = (q as Dictionary).get("active_quests", {})
	if active is Dictionary and not active.is_empty():
		return active.size()
	var quests := _load_json("res://data/quests.json")
	var available := 0
	for quest in quests.get("quests", {}).values():
		if not q.get("completed_quests", []).has(quest.id):
			available += 1
	return available


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


# ── 导航回调（只调 GameState 既有入口）──────────────────────

func _on_nav(item: Dictionary) -> void:
	var scene := String(item.get("scene", ""))
	if scene.is_empty():
		if item.get("id") == "settings":
			_settings()
		return
	if not ResourceLoader.exists(scene):
		push_warning("[Hub] 场景缺失：%s" % scene)
		return
	GameState.goto_scene(scene)


# ── 底纹 / 分隔线小工具 ──────────────────────────────────────

## 条带底：MainMenuPointAtlas 的黑色噪点瓦片平铺（原版顶栏/导航条就是这个质感），
## 瓦片缺失时退回纯色 ColorRect，保证不会出现空洞。
func _bar_bg(parent: Node, rect: Rect2) -> void:
	var tile := UI.tiled(parent, UI.ATLAS_MM_POINT, "ui_noise_black_bg", rect, BAR_TINT, 0)
	if tile != null:
		tile.name = "BarBg"
		return
	var c := ColorRect.new()
	c.name = "BarBg"
	c.color = BAR_FALLBACK
	c.position = rect.position
	c.size = rect.size
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)


func _hline(parent: Node, y: float, color: Color, z: int) -> void:
	var line := ColorRect.new()
	line.name = "HLine"
	line.color = color
	line.position = Vector2(0, y)
	line.size = Vector2(VW, 2)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.z_index = z
	parent.add_child(line)


func _build_calendar() -> void:
	var panel := UI.panel(self, Rect2(730, 448, 524, 88))
	panel.name = "CalendarActions"
	panel.add_theme_stylebox_override("panel", UI.surface(Color("#21182ff2"), Color("#987451"), 12))
	var hint := UI.label(panel, "第 %d 天  ·  推进全队日程" % int(SaveSystem.data.get("day", 1)), Vector2(18, 9), 490, 15, GOLD_HI)
	_labels["calendar_note"] = hint
	for index in 3:
		var days := int([1, 7, 28][index])
		var advance := UI.royal_button(panel, "推进 %d 天" % days, Rect2(16 + index * 166, 36, 158, 38), "primary" if index == 0 else "royal", 16)
		advance.name = "Days%d" % days
		advance.tooltip_text = "同步推进训练、招募、任务和联赛。招募结果到达时会暂停。"
		advance.pressed.connect(_request_days.bind(days))


func _request_days(days: int) -> void:
	if days == 1:
		_advance(days)
	else:
		UI.confirm(self, "推进全队日程", "最多推进 %d 天，训练、任务和赛程同步变化。现有招募名单可能过期。" % days, "推进日程", _advance.bind(days))


func _advance(days: int) -> void:
	var elapsed := 0
	var reason := ""
	for step in days:
		var day := DayLoopSystem.advance(1, {"save": SaveSystem.data})
		if not day.ok:
			break
		elapsed += 1
		if int(day.recruitment.completed) > 0:
			reason = "招募名单已到，请前往招募查看"
		elif not day.training.completed.is_empty():
			reason = "训练完成"
		elif _league_days > 0 and _next_match_days() == 0:
			reason = "联赛日到了"
		if not reason.is_empty():
			break
	SaveSystem.save_game()
	_refresh_dashboard()
	_labels.calendar_note.text = "第 %d 天  ·  已推进 %d 天   %s" % [SaveSystem.data.day, elapsed, reason]


func _refresh_dashboard() -> void:
	for key in ["TopBar", "NavBar", "PartyBar"]:
		var old := get_node(key)
		remove_child(old)
		old.queue_free()
	_league_days = _next_match_days()
	_build_topbar(_calendar())
	_build_navbar()
	_build_party()
	if has_node("Guide"):
		$Guide.move_to_front()


func _ask_unlock() -> void:
	var gold := int(SaveSystem.data.get("gold", 0))
	if gold < LOCKED_PRICE:
		_labels.calendar_note.text = UI.insufficient(LOCKED_PRICE, gold)
		return
	UI.confirm(self, "扩充编队", "花费 %d 金币，解锁第 %d 个编队位置？" % [LOCKED_PRICE, GameState.party_capacity() + 1], "解锁位置", _unlock)


func _unlock() -> void:
	var capacity := GameState.party_capacity()
	if capacity < 5 and SaveSystem.data.gold >= LOCKED_PRICE:
		SaveSystem.data.gold -= LOCKED_PRICE
		SaveSystem.data["party_slots"] = capacity + 1
		SaveSystem.save_game()
		_refresh_dashboard()


func _first_visit() -> void:
	var funded := int(SaveSystem.data.get("gold", 0)) >= 500
	var target := "Nav_recruit" if funded else "Nav_quest"
	var seen: Dictionary = SaveSystem.data.get("tutorial_shown", {})
	if seen.get("objective", false):
		var search: Dictionary = SaveSystem.data.get("recruitment", {})
		if int(search.get("RecIsSearching", 0)) != 0:
			UI.guide(self, "awaiting", "招募队已出发", "等待期间可以安排训练。右下角能一次推进多天，名单送达时会自动暂停。", $NavBar/Nav_training.get_global_rect())
		elif _league_days == 0:
			UI.guide(self, "league_day", "联赛日到了", "选择金色徽章查看对阵，准备就绪后参加比赛。", $NavBar/Nav_nextmatch.get_global_rect())
		return
	var hint := "去乡镇招募伙伴，再安排训练。" if funded else "先接低难度任务赚取金币。攒够 500 金币，就能去乡镇招募伙伴。"
	UI.guide(self, "objective", "欢迎来到王座厅", "距下一场联赛还有 %d 天。%s" % [_league_days, hint], find_child(target, true, false).get_global_rect())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _more_panel.visible:
			_close_more()
		elif has_node("Guide"):
			$Guide.queue_free()
		else:
			_settings()
