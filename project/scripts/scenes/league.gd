extends Control
## 联赛界面 —— 按原版实拍重做的四段流程（对阵 → 进行战斗 → 结算 → 排名表）。
##
## 原版对照（tmp/shots/orig/）：
##   · ingame_league_match.png  对阵页：左「你」蓝旗 + 排位/评分，右「OSMON」红旗 +
##     排位/评分；中「联赛记录」+ 1ST BATTLE 紫带 + 三格记录；底「进行战斗」紫带。
##   · ingame_league_match2.png 第 2 场：2ND BATTLE，第 1 格变金冠（胜格），对手 MACK。
##   · ingame_league_result.png 结算：评分 1000→1100（+100）、联赛排名 1、「好」。
##   · ingame_league_ranking.png 排名表：4 行（排位/名字/胜利数/失败数/评分）+「下一个」。
##
## 数据：res://data/league.json（4 层 × 4 档奖励 / 20 将军 / 评分公式 / 每层 standings）
##       + SaveSystem.data["league"]（场次、胜负、逐场记录 match_results）
##       + DLC-1 Overlay（data/dlc_magna_germania.json 的 league_overrides；仅 dlc_enabled 命中时生效）
## 规则：scripts/systems/league_system.gd（纯逻辑，已单测）；评分/名次由胜负派生，不另存。
##
## 保留：_on_battle（真实战斗 → GameState.goto_battle_with，回场由 GameState 结算写存档）、
##       调试键 F1 快胜 / F2 快负、推进天数 / 赛季结算 / 下一季（窗口外调试行）。
## 文档：docs/league-ui.md。

const LeagueSystem := preload("res://scripts/systems/league_system.gd")
const RecruitmentSystem := preload("res://scripts/systems/recruitment_system.gd")
const EGS := preload("res://scripts/systems/end_game_system.gd")
const DlcSystem := preload("res://scripts/systems/dlc_system.gd")
const DayLoopSystem := preload("res://scripts/systems/day_loop_system.gd")
const UpgradeFacilitySystem := preload("res://scripts/systems/upgrade_facility_system.gd")
const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")
const DATA_PATH := "res://data/league.json"
const ACH_PATH := "res://data/achievements.json"
const SAVE_KEY := "league"
## 加冕决战编成（§4.1 Final）：Final 场敌军编成未导出 → 以最终层最强对手为基线 + Boss 加成
const CLIMAX_STATS_BONUS := 15
const CLIMAX_UNITS := 5
const CLIMAX_FORMATION := 3
const NORTH_FORMATION := 1
## DLC 成就事件：加冕大选帝侯（M8，achievements_override.events.grosskurfurst）
const DLC_ACH_CLIMAX := "grosskurfurst"

const COLOR_BG := Color("#37165A")
const COLOR_TEXT := Color("#F2EFF5")

# 原版联赛窗配色（截图取样）：紫窗框 / 深灰内面板 / 紫按钮带
const C_WIN := Color(0.455, 0.353, 0.616)
const C_WIN_HI := Color(0.549, 0.435, 0.722)
const C_WIN_EDGE := Color(0.243, 0.180, 0.353)
const C_PANEL := Color(0.286, 0.275, 0.259)
const C_PANEL_EDGE := Color(0.180, 0.173, 0.161)
const C_TEXT := Color(0.972, 0.953, 0.925)
const C_MUTED := Color(0.741, 0.718, 0.678)
const C_RULE := Color(0.541, 0.525, 0.494)
const C_GOLD := Color("#FFD24A")

## 窗口几何（1280×720）：顶部紫标题带 / 深灰内面板 / 底部紫色主按钮带
const WIN := Rect2(96, 74, 1088, 536)
const WIN_TITLE := Rect2(96, 74, 1088, 34)
const PANEL := Rect2(120, 116, 1040, 404)
const WIN_BTN := Rect2(96, 520, 1088, 90)

const LEAGUE_ZH := {
	"village": "乡村联赛",
	"city": "城市联赛",
	"capital": "首都联赛",
	"king": "王者联赛",
}
const OPPONENT_ZH := {
	"Osmon": "奥斯蒙", "Mack": "麦克", "Charles": "查尔斯",
	"William": "威廉", "Drake": "德雷克", "Corbiel": "科比尔", "Athalos": "阿塔洛斯", "Norbert": "诺伯特",
	"Lancelot": "兰斯洛特", "Orkenspock": "奥肯斯波克", "Rouget": "鲁热", "Tafford": "塔福德", "Lottum": "洛图姆",
	"Hadrian": "哈德良", "Cyon": "赛昂", "Theomestor": "忒俄墨斯托尔", "Nicholas": "尼古拉斯",
	"Ocke": "奥克", "Hawkin": "霍金", "Barthol": "巴托尔",
	"Kronberg": "克龙贝格", "Metternich": "梅特涅", "Fürstenberg": "菲尔斯滕贝格",
}

var _data: Dictionary = {}
var _state: Dictionary = {}
var _end_data: Dictionary = {}
## DLC-1 覆盖层（未启用为空字典 → 所有显示保持原版）
var _dlc: Dictionary = {}
var _status: Label
var _head: Panel
var _page_root: Control
var _page: String = "match"
var _match: Dictionary = {}
## 渲染完成后要覆盖到状态栏的一次性说明（加冕决战回场用）
var _pending_status: String = ""


func _ready() -> void:
	_data = _load_json(DATA_PATH)
	if _data.is_empty():
		_show_fatal("缺少 res://data/league.json")
		return
	# DLC-1 Overlay：只读合并层显示名与对手名（DLC 关闭时 apply 原样返回，行为不变）
	_end_data = EGS.load_data()
	_dlc = _dlc_overlay()
	_data = LeagueSystem.apply_dlc_overrides(_data, _dlc)
	_state = _load_state()
	_build_shell()
	_consume_battle_result()
	_render_page()
	# 赛季已结算且名次第 1（夺冠）时补发成就事件（幂等：已解锁的会被 on_event 跳过）
	_fire_achievements()
	if _is_final_league() and not _dlc.is_empty():
		if not LeagueSystem.record_elector_wins(_state, SaveSystem.data, _dlc, _load_json(ACH_PATH)).is_empty():
			SaveSystem.save_game()


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## DLC-1 覆盖层：ContentDB 按存档 SaveSystem.data.dlc_enabled 判定是否生效。
## 关闭 / 取不到（如单场景启动、测试环境）→ 返回空字典，界面保持原版。
func _dlc_overlay() -> Dictionary:
	var cdb := get_node_or_null("/root/ContentDB")
	if cdb == null or not cdb.has_method("get_dlc"):
		return {}
	var dlc = cdb.get_dlc()
	return dlc if dlc is Dictionary else {}


## 层中文名：DLC 开启时优先用 Overlay（§4.2 帝国骑士圈 / 自由市与修会 / 帝国议会诸侯 / 七选帝侯角逐）。
func _league_zh(lid: String, fallback: String = "") -> String:
	if not _dlc.is_empty():
		var lo = _dlc.get("league_overrides", {})
		if lo is Dictionary and (lo as Dictionary).has(lid):
			var ov = (lo as Dictionary)[lid]
			if ov is Dictionary and (ov as Dictionary).get("display_name_zh", null) != null:
				return String((ov as Dictionary)["display_name_zh"])
	return String(LEAGUE_ZH.get(lid, fallback))


func _opponent_name(raw: String) -> String:
	return OPPONENT_ZH.get(raw, raw)


func _load_state() -> Dictionary:
	return LeagueSystem.from_save(SaveSystem.data.get(SAVE_KEY), _data)


func _save() -> void:
	SaveSystem.data[SAVE_KEY] = _state
	SaveSystem.save_game()


# ══════════════════════════════════════════════════════════════
# 骨架：背景 / 顶部标题栏 / 页面容器 / 窗口外调试行 / 状态条
# ══════════════════════════════════════════════════════════════

func _build_shell() -> void:
	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.z_index = -20
	add_child(bg)
	UI.vgradient(self, Color(0.34, 0.16, 0.50, 0.55), Color(0.09, 0.03, 0.15, 0.0),
		Rect2(0, 0, UI.VW, 260), -18)
	UI.vgradient(self, Color(0.09, 0.03, 0.15, 0.0), Color(0.07, 0.02, 0.12, 0.85),
		Rect2(0, UI.VH - 220, UI.VW, 220), -18)

	_head = UI.header_bar(self, "联赛", "", Color("#4E3277"), 62.0)
	_head.name = "Header"

	_page_root = Control.new()
	_page_root.name = "PageRoot"
	_page_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_page_root)

	_build_debug_bar()

	_status = UI.status_bar(self, "完成全部场次后，按赛季名次结算。",
		Rect2(24, 652, 1232, 46))
	_status.name = "Status"


## 窗口外的调试行（原版对局页没有这些入口；为保留既有调试能力而放在窗口下方）。
func _build_debug_bar() -> void:
	var row := HBoxContainer.new()
	row.name = "DebugRow"
	row.position = Vector2(24, 616)
	row.size = Vector2(1232, 30)
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	UI.royal_button(row, "推进 1 天", Rect2(0, 0, 134, 30), "royal", 15).pressed.connect(_on_day)
	if _endgame_shown():
		var replay := UI.royal_button(row, "回看终局", Rect2(0, 0, 134, 30), "royal", 15)
		replay.name = "ReplayEndGameButton"
		replay.pressed.connect(_on_open_end_game)
	if not UI.debug_enabled():
		return
	_debug_button(row, "赛季结算（第 1 名）", _on_finish_first)
	_debug_button(row, "赛季结算（第 3 名）", _on_finish_third)
	_debug_button(row, "下一季", _on_next_season)
	var tip := UI.label(self, "调试：F1 快胜 / F2 快负（不走战斗场景）· Esc 返回",
		Vector2(720, 620), 520.0, 12, Color(0.82, 0.76, 0.92, 0.75),
		HORIZONTAL_ALIGNMENT_RIGHT, 1)
	tip.name = "DebugTip"


func _debug_button(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 28)
	b.size = Vector2(150, 28)
	b.add_theme_stylebox_override("normal", UI.solid_box(Color(0.30, 0.24, 0.42, 0.92), 9, 10))
	b.add_theme_stylebox_override("hover", UI.solid_box(Color(0.42, 0.34, 0.58, 0.96), 9, 10))
	b.add_theme_stylebox_override("pressed", UI.solid_box(Color(0.22, 0.17, 0.31, 1.0), 9, 10))
	b.add_theme_stylebox_override("focus", UI.focus_box())
	b.add_theme_color_override("font_color", Color(0.92, 0.88, 0.98))
	b.add_theme_color_override("font_outline_color", Color(0.09, 0.04, 0.14, 0.8))
	b.add_theme_constant_override("outline_size", 1)
	b.add_theme_font_size_override("font_size", 12)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _clear_page() -> void:
	# 先脱离树再 queue_free：页内按钮的 pressed 回调会触发换页（重渲染），
	# 直接 free 正在发信号的按钮不安全；queue_free 在帧末释放，名字冲突也不会发生
	# （旧节点已不在树上）。
	for c in _page_root.get_children():
		_page_root.remove_child(c)
		c.queue_free()


func _render_page() -> void:
	if _page_root == null:
		return
	_clear_page()
	_build_window()
	match _page:
		"result":
			_build_result_page()
		"ranking":
			_build_ranking_page()
		_:
			_page = "match"
			_build_match_page()
	_update_header()
	# 战后回场（加冕决战结算等）的说明串要在页面渲染之后再落到状态栏，
	# 否则会被 _build_*_page 末尾的默认提示覆盖。
	if not _pending_status.is_empty():
		_set_status(_pending_status)
		_pending_status = ""


func _update_header() -> void:
	if _head == null:
		return
	var sub := _head.get_node_or_null("Subtitle") as Label
	if sub == null:
		return
	var total := int(_state.get("total_match", 0))
	var current := int(_state.get("current_match", 0))
	var number := mini(total, current + 1) if _page == "match" else current
	sub.text = "%s · 第 %d / %d 场" % [_league_title(), number, total]


func _league_title() -> String:
	var league := _league()
	var zh := _league_zh(String(_state["league_id"]), String(league.get("display_name_zh", "联赛")))
	return zh


## 紫色窗口框 + 顶部标题带 + 深灰内面板（各页共用；按钮带由各页自建）。
func _build_window() -> void:
	var edge := ColorRect.new()
	edge.color = C_WIN_EDGE
	edge.position = WIN.position + Vector2(-5, -5)
	edge.size = WIN.size + Vector2(10, 10)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edge.z_index = 1
	_page_root.add_child(edge)

	var frame := ColorRect.new()
	frame.name = "WindowFrame"
	frame.color = C_WIN
	frame.position = WIN.position
	frame.size = WIN.size
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.z_index = 2
	_page_root.add_child(frame)

	var title := ColorRect.new()
	title.color = C_WIN_HI
	title.position = WIN_TITLE.position
	title.size = WIN_TITLE.size
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.z_index = 3
	_page_root.add_child(title)

	var win_label := UI.label(_page_root, _league_title(),
		Vector2(WIN_TITLE.position.x + 18, WIN_TITLE.position.y + 2),
		600.0, 17, C_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 2)
	win_label.name = "WindowTitle"
	win_label.z_index = 4

	var close := Button.new()
	close.name = "CloseButton"
	close.text = "✕"
	close.position = Vector2(WIN.end.x - 42, WIN_TITLE.position.y + 3)
	close.size = Vector2(30, 28)
	close.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	close.add_theme_stylebox_override("hover", UI.solid_box(Color(0.35, 0.20, 0.42, 0.9), 6, 6))
	close.add_theme_stylebox_override("pressed", UI.solid_box(Color(0.28, 0.16, 0.34, 1.0), 6, 6))
	close.add_theme_stylebox_override("focus", UI.focus_box())
	close.add_theme_color_override("font_color", Color(0.95, 0.92, 1.0))
	close.add_theme_color_override("font_hover_color", Color.WHITE)
	close.add_theme_font_size_override("font_size", 16)
	close.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close.z_index = 4
	close.pressed.connect(_close)
	_page_root.add_child(close)

	var body_edge := ColorRect.new()
	body_edge.color = C_PANEL_EDGE
	body_edge.position = PANEL.position + Vector2(-3, -3)
	body_edge.size = PANEL.size + Vector2(6, 6)
	body_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_edge.z_index = 2
	_page_root.add_child(body_edge)

	var body := ColorRect.new()
	body.name = "BodyPanel"
	body.color = C_PANEL
	body.position = PANEL.position
	body.size = PANEL.size
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.z_index = 3
	_page_root.add_child(body)


## 底部紫色主按钮带（原版整条可点）。返回按钮，文字由各页给。
func _build_primary_band(text: String, cb: Callable, name: String = "PrimaryButton") -> Button:
	var band := ColorRect.new()
	band.color = C_WIN_HI
	band.position = WIN_BTN.position
	band.size = WIN_BTN.size
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.z_index = 2
	_page_root.add_child(band)

	var line := ColorRect.new()
	line.color = C_WIN_EDGE
	line.position = WIN_BTN.position
	line.size = Vector2(WIN_BTN.size.x, 2)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.z_index = 3
	_page_root.add_child(line)

	var b := Button.new()
	b.name = name
	b.text = text
	b.position = WIN_BTN.position
	b.size = WIN_BTN.size
	# 直角整条紫带（原版）：常态透明、悬停/按下只压一层极淡白光，不引入圆角底图
	b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("hover", UI.solid_box(Color(1, 1, 1, 0.10), 9, 12))
	b.add_theme_stylebox_override("pressed", UI.solid_box(Color(0, 0, 0, 0.10), 9, 12))
	b.add_theme_stylebox_override("focus", UI.focus_box())
	b.add_theme_color_override("font_color", Color(0.99, 0.98, 1.0))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color(0.92, 0.90, 0.96))
	b.add_theme_color_override("font_outline_color", Color(0.20, 0.14, 0.30, 0.85))
	b.add_theme_constant_override("outline_size", 2)
	b.add_theme_font_size_override("font_size", 30)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.z_index = 4
	b.pressed.connect(cb)
	_page_root.add_child(b)
	return b


# ══════════════════════════════════════════════════════════════
# 页 1：对阵卡 + 联赛记录三格 + 进行战斗
# ══════════════════════════════════════════════════════════════

func _build_match_page() -> void:
	var league := _league()
	var opp := _current_opponent()
	var opp_name := _opponent_name(opp.get("name", ""))
	var player_rank := LeagueSystem.rank_display(_state, _data, "")
	var player_rating := LeagueSystem.player_rating(_state, _data)
	var opp_row := _rival_row(String(opp.get("name", "")))
	var opp_rank := LeagueSystem.rank_display(_state, _data, String(opp.get("name", "")))
	var opp_rating := int(opp_row.get("rating", LeagueSystem.rating_for(0, 0, _data)))
	var rank_text := "排位　%d" % opp_rank if opp_rank > 0 else "暂无排名"
	var rating_text := "评分　%d" % opp_rating
	if _climax_available():
		var boss := climax_boss()
		opp_name = DlcSystem.climax_boss_name(_dlc, boss)
		rank_text = _climax_enemy_plan(boss).detail
		rating_text = "加冕决战 · %d 人" % CLIMAX_UNITS
	if String(opp_name).is_empty():
		opp_name = "——"

	# ── 左：玩家（蓝旗 + 白狮） ──
	_player_flag(Vector2(160, 150))
	var pname := UI.label(_page_root, "你", Vector2(272, 156), 260.0, 30, C_TEXT,
		HORIZONTAL_ALIGNMENT_LEFT, 3)
	pname.name = "PlayerNameLabel"
	pname.z_index = 5
	var player_rank_text := "排位　%d" % player_rank if player_rank != 99 else "暂无排名"
	var prank := UI.label(_page_root, player_rank_text, Vector2(272, 208), 260.0, 17,
		C_MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	prank.name = "PlayerRankLabel"
	prank.z_index = 5
	var prating := UI.label(_page_root, "评分　%d" % player_rating, Vector2(272, 236), 260.0, 17,
		C_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 2)
	prating.name = "PlayerRatingLabel"
	prating.z_index = 5

	# ── 右：对手（红旗 + 骷髅） ──
	var oflag := UI.sprite(_page_root, UI.ATLAS_GENERIC, _flag_rect("ui_flag_common_enemy"),
		Rect2(1028, 150, 92, 123), Color.WHITE, 4)
	oflag.name = "OpponentFlag"
	var oname := UI.label(_page_root, opp_name, Vector2(550, 156), 462.0, 26 if opp_name.length() > 12 else 30, C_TEXT,
		HORIZONTAL_ALIGNMENT_RIGHT, 3)
	oname.name = "OpponentNameLabel"
	oname.z_index = 5
	var orank := UI.label(_page_root, rank_text, Vector2(620, 208), 392.0, 17,
		C_MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 2)
	orank.name = "OpponentRankLabel"
	orank.z_index = 5
	var orating := UI.label(_page_root, rating_text, Vector2(620, 236), 392.0, 17,
		C_TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 2)
	orating.name = "OpponentRatingLabel"
	orating.z_index = 5

	# 对阵分隔线（原版横贯面板的细线）
	var rule := ColorRect.new()
	rule.color = C_RULE
	rule.position = Vector2(160, 330)
	rule.size = Vector2(960, 2)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.z_index = 4
	_page_root.add_child(rule)

	# ── 中：联赛记录 ──
	_record_title(Vector2(640, 344))
	_battle_tag()
	_record_cells()

	# ── 底：主按钮（进行战斗 / 进行结算 / 加冕决战 / 终局面板 / 下一季） ──
	var label := "进行战斗"
	var action := Callable(self, "_on_primary")
	# 节点名保留 BattleButton：其它系统的接线测试按这个名字找联赛的战斗入口。
	var band_name := "BattleButton"
	if _climax_available():
		label = "加冕决战"
		band_name = "ClimaxButton"
	elif _show_endgame_entry():
		label = "前往终局面板"
		band_name = "EndGameButton"
	elif bool(_state.get("finished", false)):
		label = "下一季"
	elif int(_state.get("current_match", 0)) >= int(league.get("total_match", 0)):
		label = "进行结算"
	elif _state.days_left > 0:
		label = "推进至赛日（%d 天）" % _state.days_left
	_build_primary_band(label, action, band_name)

	_set_status(_match_status_text(opp))


func _match_status_text(opp: Dictionary) -> String:
	var name := _opponent_name(opp.get("name", ""))
	var strength := int(opp.get("strength", 0))
	if _climax_available():
		var dec := _climax_record()
		var boss := climax_boss()
		return "加冕决战对手：%s · %s（帝国张力 %+d）" % [DlcSystem.climax_boss_name(_dlc, boss),
			_climax_enemy_plan(boss).detail, int(dec.get("tension", DlcSystem.tension_of(SaveSystem.data, _dlc)))]
	if _show_endgame_entry():
		return "王者联赛已夺冠，点击查看通关评级" if _dlc.is_empty() else "加冕成功，点击查看通关评级与帝国分裂态势"
	if bool(_state.get("finished", false)):
		return "本赛季已结算：%s 第 %d 名 → 点「下一季」开新赛季" % [
			_league_zh(String(_state.get("league_id", "")), "联赛"),
			int(_state.get("last_rank", 0))]
	if int(_state.get("current_match", 0)) >= int(_state.get("total_match", 0)):
		return "本赛季 %d 场已打满 → 点「进行结算」按当前名次发奖" % int(_state.get("total_match", 0))
	var schedule := "距赛日还有 %d 天，确认推进后再出战" % _state.days_left if _state.days_left > 0 else "赛日已到，可以出战"
	if _state.league_id == "village" and _state.current_match == 0:
		return "首战对阵%s（强度 %d）· %s。建议三人同时训练至 3 级。" % [name, strength, schedule]
	return "第 %d 场对阵 %s（强度 %d）· %s" % [_state.current_match + 1, name, strength, schedule]


## 玩家蓝旗 + 白狮徽记（原版：蓝底 + 白色狮鹫/狮）。ui_flag_ally_bg 是纯蓝旗底，
## icon01 是白狮剪影，叠成一面旗（贴图来自 GenericWindowAtlas，见 data/ui_sprites.json）。
func _player_flag(pos: Vector2) -> void:
	var flag := UI.sprite(_page_root, UI.ATLAS_GENERIC, _flag_rect("ui_flag_ally_bg"),
		Rect2(pos, Vector2(92, 123)), Color.WHITE, 4)
	flag.name = "PlayerFlag"
	var lion := UI.sprite(_page_root, UI.ATLAS_GENERIC, _flag_rect("ui_flag_ally_icon_01"),
		Rect2(pos + Vector2(22, 40), Vector2(48, 48)), Color.WHITE, 5)
	lion.name = "PlayerFlagIcon"


func _flag_rect(sprite_name: String) -> Rect2:
	var atlas: Dictionary = UI.sprite_db().get(UI.ATLAS_GENERIC, {})
	var sprites: Dictionary = atlas.get("sprites", {})
	var r: Variant = sprites.get(sprite_name, [])
	if r is Array and (r as Array).size() == 4:
		var arr: Array = r
		return Rect2(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]))
	return Rect2(0, 0, 80, 107)


## 「联赛记录」标题：两侧桂冠 + 居中文字（原版 LEAGUE RECORD 中文化）。
## 桂冠取 laurel 贴图的左半 / 右半（整图是左右两枝），各自朝向正确。
func _record_title(center: Vector2) -> void:
	var left := UI.sprite(_page_root, UI.ATLAS_GENERIC, _laurel_half(true),
		Rect2(center + Vector2(-176, -19), Vector2(24, 24)), Color.WHITE, 4)
	left.name = "RecordLaurelLeft"
	var right := UI.sprite(_page_root, UI.ATLAS_GENERIC, _laurel_half(false),
		Rect2(center + Vector2(152, -19), Vector2(24, 24)), Color.WHITE, 4)
	right.name = "RecordLaurelRight"
	var t := UI.label(_page_root, "联赛记录", Vector2(center.x - 150, center.y - 20), 300.0, 19,
		C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 3)
	t.name = "RecordTitle"
	t.z_index = 5


func _laurel_half(left_side: bool) -> Rect2:
	var full := _flag_rect("ui_league_announcement_laurel")
	var half_w := full.size.x * 0.5
	if left_side:
		return Rect2(full.position.x, full.position.y, half_w, full.size.y)
	return Rect2(full.position.x + half_w, full.position.y, half_w, full.size.y)


## 「1ST BATTLE」紫带：底图 ui_league_nextopponent_record_matchinfo（紫带 + 下尖角）。
func _battle_tag() -> void:
	var text := "第 %d 场" % (_state.current_match + 1)
	if _state.finished:
		text = "赛季结束 · 第 %d 名" % _state.last_rank
	elif LeagueSystem.is_season_complete(_state, _data):
		text = "等待结算"
	var tag := UI.sprite(_page_root, UI.ATLAS_GENERIC, _flag_rect("ui_league_nextopponent_record_matchinfo"),
		Rect2(530, 378, 220, 59), Color.WHITE, 4)
	tag.name = "BattleTagBand"
	var l := UI.label(_page_root, text, Vector2(530, 384), 220.0, 15, C_TEXT,
		HORIZONTAL_ALIGNMENT_CENTER, 2)
	l.name = "BattleTag"
	l.z_index = 5


## 三格联赛记录：空 / 胜（金冠 wintab）/ 负（losetab）/ 未知，格间用连接条。
func _record_cells() -> void:
	var cells := LeagueSystem.record_cells(_state, _data)
	var n := cells.size()
	var cell_w := 62.0
	var cell_h := 55.0
	var gap := 46.0
	var total_w := n * cell_w + maxf(0.0, n - 1.0) * gap
	var x0 := 640.0 - total_w * 0.5
	var y0 := 452.0
	var conn_rect := _flag_rect("ui_league_nextopponent_record_connectors")
	for i in n:
		var cell: Dictionary = cells[i]
		var cx := x0 + i * (cell_w + gap)
		if i > 0:
			var conn := UI.sprite(_page_root, UI.ATLAS_GENERIC, conn_rect,
				Rect2(x0 + i * (cell_w + gap) - gap + 2, y0 + 19, gap - 4, 18), Color.WHITE, 3)
			conn.name = "RecordConnector%d" % i
		var mark := String(cell.get("mark", ""))
		var tex := _cell_sprite(mark, int(cell.get("no", i + 1)))
		var icon := UI.sprite(_page_root, UI.ATLAS_GENERIC, tex,
			Rect2(cx, y0, cell_w, cell_h), Color.WHITE, 4)
		icon.name = "RecordCell%d" % i
		icon.set_meta("mark", mark if mark != "" else "empty")
		if mark == "unknown":
			var missing := UI.label(_page_root, "？", Vector2(cx, y0 + 8), cell_w, 24, C_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
			missing.z_index = 5


func _cell_sprite(mark: String, no: int) -> Rect2:
	match mark:
		"win":
			return _flag_rect("ui_league_nextopponent_record_wintab")
		"loss":
			return _flag_rect("ui_league_nextopponent_record_losetab")
		_:
			var key := "ui_league_nextopponent_record_match%02d" % clampi(no, 1, 10)
			var r := _flag_rect(key)
			if r.size.x <= 0.0:
				return _flag_rect("ui_league_nextopponent_record_match01")
			return r


# ══════════════════════════════════════════════════════════════
# 页 2：单场结算（评分变化 + 联赛排名）
# ══════════════════════════════════════════════════════════════

func _build_result_page() -> void:
	var won := bool(_match.get("win", false))
	var before := int(_match.get("before", 0))
	var after := int(_match.get("after", 0))
	var delta := int(_match.get("delta", 0))
	var rank := int(_match.get("rank", 0))
	var no := int(_match.get("no", 0))
	var opponent := _opponent_name(_match.get("opponent", ""))

	# 左上：结果旗 + 标题
	_player_flag(Vector2(160, 150))
	var head := UI.label(_page_root, "胜利！" if won else "败北…", Vector2(272, 152), 420.0, 30,
		C_TEXT if won else Color(0.90, 0.62, 0.55), HORIZONTAL_ALIGNMENT_LEFT, 3)
	head.name = "ResultHeadline"
	head.z_index = 5
	var sub := UI.label(_page_root, "第 %d 场 · 对阵 %s" % [no, opponent], Vector2(272, 204), 560.0, 18,
		C_MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	sub.name = "ResultSubline"
	sub.z_index = 5

	# 左下卡：评分变化（原版这里是结果内容区；我们把评分增减写清楚）
	_result_card(Rect2(180, 300, 540, 160), "评分")
	var flow := UI.label(_page_root, "%d → %d" % [before, after], Vector2(210, 342), 480.0, 26,
		C_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 2)
	flow.name = "ResultRating"
	flow.z_index = 6
	var dl := UI.label(_page_root, "%s%d" % ["+" if delta >= 0 else "", delta],
		Vector2(210, 384), 480.0, 34, C_GOLD, HORIZONTAL_ALIGNMENT_LEFT, 3)
	dl.name = "ResultDelta"
	dl.z_index = 6
	var note := UI.label(_page_root, "胜 +%d ／ 负 −%d" % [
		int(LeagueSystem.ranking_config(_data).get("win_rating", 100)),
		int(LeagueSystem.ranking_config(_data).get("loss_rating", 50))],
		Vector2(210, 428), 480.0, 14, C_MUTED, HORIZONTAL_ALIGNMENT_LEFT, 1)
	note.z_index = 6

	# 右下卡：联赛排名（评分 / 排名）
	_result_card(Rect2(760, 300, 380, 160), "联赛排名")
	var rl := UI.label(_page_root, "评分　%d" % after, Vector2(790, 348), 320.0, 20,
		C_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 2)
	rl.name = "ResultRatingRow"
	rl.z_index = 6
	var rr := UI.label(_page_root, "排名　%d" % maxi(rank, 0), Vector2(790, 390), 320.0, 22,
		C_GOLD, HORIZONTAL_ALIGNMENT_LEFT, 2)
	rr.name = "ResultRank"
	rr.z_index = 6
	var up := UI.label(_page_root, "评分降序 · 同分玩家优先",
		Vector2(790, 430), 320.0, 12, C_MUTED, HORIZONTAL_ALIGNMENT_LEFT, 1)
	up.z_index = 6

	_build_primary_band("好", Callable(self, "_goto_ranking"))
	_set_status("第 %d 场%s：评分 %d → %d（%s%d），联赛排名第 %d" % [
		no, "胜利" if won else "失败", before, after, "+" if delta >= 0 else "", delta, maxi(rank, 0)])


## 结算页两张紫卡（原版同款紫底 + 标题 + 细线）。
func _result_card(rect: Rect2, title: String) -> void:
	UI.panel(_page_root, rect, {"tint": Color(0.365, 0.259, 0.510, 0.96), "margin": 12, "z": 4})
	var t := UI.label(_page_root, title, Vector2(rect.position.x + 30, rect.position.y + 16),
		rect.size.x - 60, 17, C_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 2)
	t.z_index = 6
	UI.divider(_page_root, Vector2(rect.position.x + 30, rect.position.y + 44),
		rect.size.x - 60, C_RULE, 0.55)


# ══════════════════════════════════════════════════════════════
# 页 3：4 行联赛排名表（排位 / 名字 / 胜利数 / 失败数 / 评分）
# ══════════════════════════════════════════════════════════════

const RANK_COLS := [
	{"key": "rank", "text": "排位", "x": 24.0, "w": 80.0},
	{"key": "name", "text": "名字", "x": 116.0, "w": 300.0},
	{"key": "win", "text": "胜利数", "x": 420.0, "w": 150.0},
	{"key": "loss", "text": "失败数", "x": 580.0, "w": 150.0},
	{"key": "rating", "text": "评分", "x": 740.0, "w": 196.0},
]

const RANK_TABLE := Rect2(160, 140, 960, 350)


func _build_ranking_page() -> void:
	var rows := LeagueSystem.standings(_state, _data)

	# 表头：紫色条（原版 ingame_league_ranking.png）+ 中文列名
	var head := ColorRect.new()
	head.color = C_WIN_HI
	head.position = RANK_TABLE.position
	head.size = Vector2(RANK_TABLE.size.x, 44)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.z_index = 4
	_page_root.add_child(head)
	var header := Control.new()
	header.name = "RankingTable"
	header.position = RANK_TABLE.position
	header.size = RANK_TABLE.size
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page_root.add_child(header)
	for col: Dictionary in RANK_COLS:
		var l := UI.label(header, String(col["text"]), Vector2(float(col["x"]), 8),
			float(col["w"]), 16, C_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 2)
		l.size = Vector2(float(col["w"]), 28)
		l.z_index = 6

	# 4 行：玩家行紫底（roster_ally_tier）、对手行深灰底（roster_ai_tier）
	var ally_row := _flag_rect("ui_league_ranking_roster_ally_tier")
	var ai_row := _flag_rect("ui_league_ranking_roster_ai_tier")
	var y := RANK_TABLE.position.y + 56
	for i in rows.size():
		var row: Dictionary = rows[i]
		var is_player := bool(row["is_player"])
		var bg := UI.sprite(header, UI.ATLAS_GENERIC, ally_row if is_player else ai_row,
			Rect2(0, y - RANK_TABLE.position.y - 12, 960, 68), Color.WHITE, 3)
		bg.name = "RankRowBg%d" % (i + 1)
		bg.set_meta("player", is_player)
		var name_txt := "你" if is_player else _opponent_name(row.name)
		_rank_cell(header, "RankRow%d" % (i + 1), "rank", str(int(row["rank"])), C_GOLD, 22,
			y - RANK_TABLE.position.y - 8, true)
		_rank_cell(header, "RankRow%d" % (i + 1), "name", name_txt,
			C_TEXT if is_player else Color(0.90, 0.88, 0.85), 20, y - RANK_TABLE.position.y - 8, false)
		_rank_cell(header, "RankRow%d" % (i + 1), "win", str(int(row["win"])), C_TEXT, 19,
			y - RANK_TABLE.position.y - 8, true)
		_rank_cell(header, "RankRow%d" % (i + 1), "loss", str(int(row["loss"])), C_TEXT, 19,
			y - RANK_TABLE.position.y - 8, true)
		_rank_cell(header, "RankRow%d" % (i + 1), "rating", str(int(row["rating"])), C_GOLD, 20,
			y - RANK_TABLE.position.y - 8, true)
		y += 72

	_build_primary_band("下一个", Callable(self, "_goto_match"))
	var me := LeagueSystem.player_rank(_state, _data)
	_set_status("联赛排名（第 %d 场后）：你第 %d 名 · 评分 %d · 评分降序、同分玩家优先" % [
		int(_state.get("current_match", 0)), maxi(me, 0), LeagueSystem.player_rating(_state, _data)])


## 排名表单元：同一列组内标签共享 name 前缀（测试按 RankRow1_rank 这类名字定位）。
func _rank_cell(parent: Node, row_name: String, col_key: String, text: String,
		color: Color, font_size: int, y: float, centered: bool) -> void:
	var col := {}
	for c: Dictionary in RANK_COLS:
		if String(c["key"]) == col_key:
			col = c
			break
	if col.is_empty():
		return
	var l := UI.label(parent, text, Vector2(float(col["x"]), y), float(col["w"]), font_size, color,
		HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT, 2)
	l.name = "%s_%s" % [row_name, col_key]
	l.size = Vector2(float(col["w"]), 40)
	l.z_index = 6


# ══════════════════════════════════════════════════════════════
# 流程与回调
# ══════════════════════════════════════════════════════════════

func _close() -> void:
	GameState.goto_hub()


## 底部主按钮：按当前页/赛季状态分流（进行战斗 / 进行结算 / 下一季 / 好 / 下一个）。
func _on_primary() -> void:
	match _page:
		"result":
			_goto_ranking()
		"ranking":
			_goto_match()
		_:
			_primary_on_match_page()


func _primary_on_match_page() -> void:
	if _climax_available():
		_on_climax_battle()
		return
	if _show_endgame_entry():
		_on_open_end_game()
		return
	if bool(_state.get("finished", false)):
		_on_next_season()
		return
	if int(_state.get("current_match", 0)) >= int(_state.get("total_match", 0)):
		_finish(maxi(1, LeagueSystem.player_rank(_state, _data)))
		return
	_on_battle()


func _goto_match() -> void:
	_page = "match"
	_render_page()


func _goto_ranking() -> void:
	_page = "ranking"
	_render_page()


func _goto_result(won: bool) -> void:
	_match = _build_match_summary(won)
	_page = "result"
	_render_page()


## 由存档（已写回）推导刚打完这一场的结算数据：评分前后、名次、对手。
func _build_match_summary(won: bool) -> Dictionary:
	var no := int(_state.get("current_match", 0))
	var win := int(_state.get("win", 0))
	var loss := int(_state.get("loss", 0))
	var before_win := win - (1 if won else 0)
	var before_loss := loss - (0 if won else 1)
	var before := LeagueSystem.rating_for(maxi(0, before_win), maxi(0, before_loss), _data)
	var after := LeagueSystem.rating_for(win, loss, _data)
	var gens: Array = _league().get("generals", [])
	var opp := ""
	if no >= 1 and no <= gens.size():
		opp = String((gens[no - 1] as Dictionary).get("name", ""))
	return {
		"win": won,
		"no": no,
		"opponent": opp,
		"before": before,
		"after": after,
		"delta": after - before,
		"rank": LeagueSystem.player_rank(_state, _data),
	}


## 战斗结束由 GameState.apply_battle_result 回写存档后回到本场景（重新 _ready）：
## 读 last_battle_result 判断是不是联赛打完，是则直接进结算页（原版「对阵→战斗→结算」）。
## DLC-1：source == "climax" 是加冕决战 → 只记结果（climax_won），不碰联赛场次；
## 结算后停在封面对阵页，主按钮变「前往终局面板」（胜利）或「加冕决战」（失利可重打）。
func _consume_battle_result() -> void:
	var res: Dictionary = GameState.last_battle_result
	if res.is_empty():
		return
	var src := String(res.get("source", ""))
	if src == "climax":
		GameState.last_battle_result = {}
		_state = _load_state()
		var meta_raw = res.get("meta", {})
		var meta: Dictionary = meta_raw if meta_raw is Dictionary else {}
		_on_climax_settled(bool(res.get("win", false)), String(meta.get("climax_boss", "")))
		_page = "match"
		return
	if src != "league":
		GameState.last_battle_result = {}
		return
	GameState.last_battle_result = {}
	_state = _load_state()
	if String(res.get("note", "")).begins_with("联赛结算失败"):
		_pending_status = res.note
		return
	_match = _build_match_summary(bool(res.get("win", false)))
	_page = "result"


func _on_battle() -> void:
	if bool(_state.get("finished", false)):
		_set_status("本赛季已结算，先「下一季」再开打")
		return
	var league := _league()
	if int(_state.get("current_match", 0)) >= int(league.get("total_match", 0)):
		_set_status("本赛季场次已打满，先做「赛季结算」")
		return
	if _state.days_left > 0:
		_confirm_advance(_state.days_left)
		return
	var ctx := GameState.build_battle_context("league", {
		"label": _league_title(),
		"detail": "第 %d 场 · 对阵 %s" % [_state.current_match + 1, _opponent_name(_current_opponent().get("name", ""))],
		"league_id": String(_state["league_id"]),
		"match_no": int(_state["current_match"]) + 1,
		"return_scene": "res://scenes/league.tscn"})
	if (ctx.get("enemies", []) as Array).is_empty():
		_set_status("无法进入战斗：对手编成缺失")
		return
	GameState.goto_battle_with(ctx)


## 调试用快速结算（F1 胜 / F2 负）：直接走系统 resolve，然后进单场结算页。
## DLC-1：处于加冕决战态时 F1/F2 直接结算加冕决战（不碰联赛场次），便于手测终幕链路。
func _resolve(won: bool) -> void:
	if _climax_available():
		_on_climax_settled(won, climax_boss())
		_render_page()
		return
	var r := LeagueSystem.resolve_match(_state, won, _data)
	if not bool(r["ok"]):
		_set_status("赛日未到，请先推进日程" if r.reason == "match_not_due" else "本季已结束")
		return
	_state = r["state"]
	_grant(int(r["reward"]["gold"]), int(r["reward"]["kurestal"]))
	if won and not _dlc.is_empty():
		SaveSystem.data[SAVE_KEY] = _state
		RecruitmentSystem.record_league_wins(SaveSystem.data, _dlc)
		if _is_final_league():
			LeagueSystem.record_elector_wins(_state, SaveSystem.data, _dlc, _load_json(ACH_PATH))
	_save()
	_goto_result(won)


func _on_day() -> void:
	if _window_days() == 1:
		_confirm_advance(1)
	else:
		_advance_days(1)


func _window_days() -> int:
	var recruitment: Dictionary = SaveSystem.data.get("recruitment", {})
	return int(recruitment.get("_window_days", 0))


func _confirm_advance(days: int) -> void:
	var message := "最多推进 %d 天至第 %d 天，期间训练、任务和招募同步推进。新事项到期会暂停，到赛日后需手动出战。" % [
		days, int(SaveSystem.data.get("day", 1)) + days]
	var action := "确认推进"
	if _window_days() == 1:
		message = "现有招募名单明天过期，继续会失去候选人。最多推进 %d 天，新事项到期会暂停，不会自动出战。" % days
		action = "放弃名单并推进"
	UI.confirm(self, "确认推进日程", message, action, _advance_days.bind(days))


func _advance_days(days: int) -> void:
	SaveSystem.data[SAVE_KEY] = _state
	var elapsed := 0
	var notices: Array[String] = []
	var refreshed := false
	for step in days:
		var quests: Dictionary = SaveSystem.data.get("quests", {}).get("active_quests", {})
		var events: Dictionary = SaveSystem.data.get("events", {})
		var day := DayLoopSystem.tick_day({"save": SaveSystem.data, "league_data": _data})
		if not day.ok:
			notices.append("日程推进失败，请返回王座厅检查")
			break
		elapsed += 1
		refreshed = refreshed or day.month_passed
		if day.recruitment.completed > 0:
			notices.append("招募名单已到，请前往招募查看")
		elif _window_days() == 1:
			notices.append("招募名单明天过期")
		if not day.training.completed.is_empty():
			notices.append("训练完成")
		for quest in day.quest.ready:
			var previous = quests.get(quest, 0)
			if int(previous.get("days_left", 0) if previous is Dictionary else previous) > 0:
				notices.append("任务已到期")
				break
		for point in day.siege.ready:
			if int(SaveSystem.data.siege_points[point].get("siege_end_day", 0)) == int(day.save_day):
				notices.append("围城可结算")
				break
		for event_id in day.hook_results.get("event", {}).get("expired", []):
			if int(events[event_id].get("days_left", 0)) > 0:
				notices.append("限时事件到期")
				break
		if not notices.is_empty() or SaveSystem.data.league.days_left <= 0:
			break
	_state = _load_state()
	_save()
	_render_page()
	if refreshed:
		notices.append("训练点已按月刷新")
	if not _state.finished and not LeagueSystem.is_season_complete(_state, _data):
		notices.append("赛日已到，可以出战" if _state.days_left <= 0 else "距赛日还有 %d 天" % _state.days_left)
	notices.push_front("已推进 %d 天，当前第 %d 天" % [elapsed, int(SaveSystem.data.get("day", 1))])
	_set_status(" · ".join(notices))


func _on_finish_first() -> void:
	_finish(1)


func _on_finish_third() -> void:
	_finish(3)


func _finish(rank: int) -> void:
	var r := LeagueSystem.finish_season(_state, rank, _data)
	if not bool(r["ok"]):
		_set_status("本赛季已经结算" if r.reason == "season_finished" else "还不能结算：赛季未打满")
		return
	_state = r["state"]
	_grant(int(r["reward"]["gold"]), int(r["reward"]["kurestal"]))
	# DLC-1 §4.3：T3（king）第 1 名 = 最终胜利 → 按 imperial_tension 判定加冕决战 Boss。
	# DLC 关闭时 _dlc 为空 → 这里什么都不做，原版结算行为完全不变。
	var climax_note := _resolve_climax_if_champion(int(r["rank"]))
	_save()
	_page = "match"
	_render_page()
	var unlocked := _fire_achievements()
	var ach_note := "" if unlocked.is_empty() else "　成就解锁：%s" % "、".join(unlocked)
	var outcome := "留在本层重打"
	if r.promoted:
		outcome = "本层夺冠" if _is_final_league() else "晋级" + _league_zh(r.next_league_id)
	_set_status("赛季结算：第 %d 名 → %s，奖励 %d 金 / %d 水晶%s%s" % [
		int(r["rank"]), outcome,
		int(r["reward"]["gold"]), int(r["reward"]["kurestal"]), ach_note, climax_note])


# ══════════════════════════════════════════════════════════════
# DLC-1 加冕决战 Boss 判定（docs/dlc-magna-germania.md §4.3 / §4.1 Final）
#
# 触发：第 4 层「七选帝侯角逐」（league_ids 最后一层，原版 king）第 1 名 —— 即原版「击败国王」
#       那一步。判定结果写进 SaveSystem.data["climax"]（由 end_game / 终幕读）。
# 规则：张力 < 0（偏南）→ 北方勃兰登堡为 Boss；> 0（偏北）→ 南方巴伐利亚为 Boss；
#       == 0 → 设计稿未定，默认回落 south_boss（巴伐利亚）并标 TODO（不随机，保证可测）。
# DLC 关闭：_dlc 为空 → resolve_climax_boss 返回 ""、climax_boss() 返回 ""，存档不新增键。
# ══════════════════════════════════════════════════════════════

## 是否处于最终层（league_ids 的最后一层，原版 king）。
func _is_final_league() -> bool:
	var ids: Array = _data.get("league_ids", [])
	if ids.is_empty():
		return false
	return String(_state.get("league_id", "")) == String(ids[ids.size() - 1])


## 裁决加冕决战 Boss 并写进存档（只写内存，落盘由调用方 _save() 负责）。
## tension 省略（null）→ 用当前存档 imperial_tension；显式给值时用该值（测试 / 调试用）。
## 返回 Boss 的选帝侯 id（bavaria / brandenburg）；DLC 关闭或数据缺失 → ""。
func resolve_climax_boss(tension: Variant = null) -> String:
	if _dlc.is_empty():
		return ""
	var t := int(tension) if tension != null else DlcSystem.tension_of(SaveSystem.data, _dlc)
	var decision := DlcSystem.climax_decision(_dlc, t)
	var boss := String(decision.get("boss", ""))
	if boss.is_empty():
		return ""
	SaveSystem.data[DlcSystem.CLIMAX_KEY] = {
		"boss": boss,
		"name": String(decision.get("name", "")),
		"tension": t,
		"side": String(decision.get("side", "")),
		"rule": String(decision.get("rule", "")),
		"todo": String(decision.get("todo", "")),
		"resolved": true,
	}
	return boss


## 已判定的加冕决战 Boss（供 end_game / 终幕读取）；未判定时按当前张力现算（不写盘）。
## DLC 关闭 → ""（原版无加冕决战）。
func climax_boss() -> String:
	var saved = SaveSystem.data.get(DlcSystem.CLIMAX_KEY, null)
	if saved is Dictionary:
		var boss := String((saved as Dictionary).get("boss", ""))
		if not boss.is_empty():
			return boss
	if _dlc.is_empty():
		return ""
	return DlcSystem.climax_boss(_dlc, DlcSystem.tension_of(SaveSystem.data, _dlc))


## 最终胜利（T3 第 1 名）时做一次 Boss 判定，返回给状态栏的说明串；其它结果返回 ""。
func _resolve_climax_if_champion(rank: int) -> String:
	if rank != 1 or not _climax_available():
		return ""
	var boss := resolve_climax_boss()
	if boss.is_empty():
		return ""
	return "　加冕决战对手：%s · %s" % [DlcSystem.climax_boss_name(_dlc, boss), _climax_enemy_plan(boss).detail]


# ══════════════════════════════════════════════════════════════
# DLC-1 加冕决战入口与结算（docs/dlc-magna-germania.md §4.1 Final / §5.4 终幕第 1 步）
#
# 流程：T3（七选帝侯角逐）第 1 名 → 结算时判定 Boss（resolve_climax_boss）→ 主按钮变
#       「加冕决战」→ 真实战斗（source = "climax"）→ 胜利写 save["climax_won"] = true +
#       发 M8「大选帝侯」→ 主按钮变「前往终局面板」→ end_game.tscn。
# 终局触发条件（DLC 时）= T3 第 1 + climax_won：见 EndGameSystem.dlc_requirements()。

func _endgame_shown() -> bool:
	return bool(SaveSystem.data.get("end_game", {}).get("shown", false))


func _climax_available() -> bool:
	return not _endgame_shown() and DlcSystem.enabled(_dlc) and LeagueSystem.is_final_champion(_state) \
		and not DlcSystem.climax_won(SaveSystem.data)


func _show_endgame_entry() -> bool:
	if not LeagueSystem.is_final_champion(_state) or _endgame_shown():
		return false
	var snapshot := EGS.trigger_snapshot(SaveSystem.data)
	return EGS.should_trigger(snapshot, _end_data, EGS.dlc_requirements(not _dlc.is_empty())).ok


## 已判定的加冕决战记录（存档键 climax；没有则返回 {}）。
func _climax_record() -> Dictionary:
	var raw = SaveSystem.data.get(DlcSystem.CLIMAX_KEY, null)
	return raw if raw is Dictionary else {}


## Final 场敌军编成。数据缺口：加冕决战（Final）的敌军编成未导出 → 以最终层最强对手的
## strength 为基线（与 league 场次同公式 20 + strength×5 + league_index×10）再上浮
## CLIMAX_STATS_BONUS（Boss 战场），seed 固定可复现。TODO 见 docs/dlc-implement.md。
func _climax_enemy_plan(boss: String = "") -> Dictionary:
	var north: bool = (climax_boss() if boss.is_empty() else boss) == _dlc.get("endgame_climax", {}).get("north_boss", "brandenburg")
	var max_strength := 0
	for g in (_league().get("generals", []) as Array):
		if g is Dictionary:
			max_strength = maxi(max_strength, int((g as Dictionary).get("strength", 0)))
	var idx := int(_state.get("league_index", 0))
	var stats := 20 + max_strength * 5 + idx * 10 + CLIMAX_STATS_BONUS
	return {
		"units": CLIMAX_UNITS,
		"formation": NORTH_FORMATION if north else CLIMAX_FORMATION,
		"stats": stats,
		"label": "加冕决战",
		"detail": "北方双远程进攻阵" if north else "南方均衡阵",
		"seed": 9032 if north else 9031,
		"stats_note": "TODO：Final 场编成未导出，按最终层最强对手 + %d 上浮" % CLIMAX_STATS_BONUS,
	}


## 装配加冕决战战斗上下文：Boss = climax_boss()（南北双雄之一，由帝国张力判定）。
## 用显式 enemies 覆盖 GameState 的默认编成（GameState._enemy_plan 尚无 "climax" 分支，
## 走默认会得到训练场 40 点强度的编成 —— 这是待接项，见 docs/dlc-implement.md）。
func _build_climax_context(boss: String) -> Dictionary:
	var tension := int(_climax_record().get("tension", DlcSystem.tension_of(SaveSystem.data, _dlc)))
	var boss_name := DlcSystem.climax_boss_name(_dlc, boss)
	var ec = _dlc.get("endgame_climax", {})
	var ec_d: Dictionary = ec if ec is Dictionary else {}
	var title_zh := String(ec_d.get("title_zh", "大选帝侯加冕裁决战"))
	var plan := _climax_enemy_plan(boss)
	var diff := clampi(int(SaveSystem.data.get("difficulty", 0)), 0, 2)
	var enemies: Array = GameState.generate_enemy_units(plan, diff)
	var context := GameState.build_battle_context("climax", {
		"label": "%s · %s" % [title_zh, boss_name],
		"detail": "加冕决战 · %s · %s · 帝国张力 %+d" % [boss_name, plan.detail, tension],
		"enemies": enemies,
		"return_scene": "res://scenes/league.tscn",
		"climax_boss": boss,
		"climax_title": title_zh,
	})
	context.enemy_plan = plan
	return context


## 进入加冕决战（真实战斗；胜负由 battle.tscn 决定，回场由 _consume_battle_result 结算）。
func _on_climax_battle() -> void:
	if not _climax_available():
		_set_status("请先在七选帝侯角逐中夺冠，加冕胜利后无需再战")
		return
	var boss := climax_boss()
	if boss.is_empty():
		_set_status("无法进入加冕决战：对手未确定，请先结算赛季")
		return
	_save()
	var ctx := _build_climax_context(boss)
	if (ctx.get("enemies", []) as Array).is_empty():
		_set_status("无法进入战斗：加冕决战敌军编成缺失")
		return
	GameState.goto_battle_with(ctx)


## 加冕决战结算（战斗结束回到本场景时由 _consume_battle_result 调用）。
## 胜利 → save["climax_won"] = true + 发 M8；失败 → 不置胜、可重打（Boss 与张力记录保留）。
func _on_climax_settled(won: bool, boss: String) -> void:
	if _endgame_shown() or not LeagueSystem.is_final_champion(_state):
		return
	var r := DlcSystem.record_climax_result(SaveSystem.data, _dlc, won, boss)
	_save()
	if not bool(r.get("ok", false)):
		_set_status("加冕决战结算失败：%s" % String(r.get("reason", "")))
		return
	var boss_name := String(r.get("name", boss))
	if won:
		var unlocked := _fire_grosskurfurst()
		var ach_note := "" if unlocked.is_empty() else "　成就解锁：%s" % "、".join(unlocked)
		_pending_status = "加冕决战胜利：%s 收旗臣服 → 美因茨大主教授大选帝侯金玺%s" % [
			boss_name, ach_note]
	else:
		_pending_status = "加冕决战失利。可立即再战，也可回王座厅训练、升级职业技能，挑战资格保留。"
	_set_status(_pending_status)


## 前往终局面板（8 档评级 + 帝国分裂态势总结 + 定格插画占位）。
func _on_open_end_game() -> void:
	if not _show_endgame_entry() and not _endgame_shown():
		return
	GameState.goto_scene("res://scenes/end_game.tscn")


## 成就事件钩子（AddAchievementCount 语义）：夺冠（最终名次第 1）→ league_won{league, no_loss}。
## L1-L7 的成就描述是「Win the X League」（夺冠）而不是「赢一场」，所以接在赛季结算上；
## no_loss = 整季 0 败（描述 "without losing any battles"），不是"单场无败"。
## DLC 开启时 ach_data 换成含 M 组 10 条的合并视图（M1 复用 league_won 事件，自动搭车）。
func _fire_achievements() -> Array:
	if not bool(_state.get("finished", false)):
		return []
	if int(_state.get("last_rank", 0)) != 1:
		return []
	var lid := String(_state.get("league_id", ""))
	if lid.is_empty():
		return []
	var ach_data := AchievementSystem.apply_dlc_achievements(_load_json(ACH_PATH), _dlc)
	if ach_data.is_empty():
		return []
	var ast := AchievementSystem.load_state(ach_data, SaveSystem.data)
	var r := AchievementSystem.on_event(ast, ach_data, "league_won", {
		"league": lid,
		"no_loss": int(_state.get("loss", 0)) == 0,
	})
	if not (r["advanced"] as Array).is_empty():
		AchievementSystem.save_state(r["state"], SaveSystem.data)
		SaveSystem.save_game()
	return AchievementSystem.display_names(ach_data, r.unlocked)


## DLC-1 M8「大选帝侯」（§5.3 / §5.4 终幕第 1 步）：加冕决战胜利时发 grosskurfurst{title}。
## 用合并后的成就数据判定，否则 M8 不在原版 54 条里、永远不触发；DLC 关闭不会走到这里。
func _fire_grosskurfurst() -> Array:
	if _dlc.is_empty():
		return []
	var ach_data := AchievementSystem.apply_dlc_achievements(_load_json(ACH_PATH), _dlc)
	if ach_data.is_empty():
		return []
	var ast := AchievementSystem.load_state(ach_data, SaveSystem.data)
	var r := AchievementSystem.on_event(ast, ach_data, DLC_ACH_CLIMAX, {"title": DLC_ACH_CLIMAX})
	if not (r["advanced"] as Array).is_empty():
		AchievementSystem.save_state(r["state"], SaveSystem.data)
		SaveSystem.save_game()
	return AchievementSystem.display_names(ach_data, r.unlocked)


func _on_next_season() -> void:
	if not bool(_state.get("finished", false)):
		_set_status("先结算当前赛季")
		return
	if _climax_available() or _show_endgame_entry():
		_set_status("请先完成加冕决战" if _climax_available() else "请先查看终局")
		return
	_state = LeagueSystem.next_season(_state, _data)
	_save()
	_page = "match"
	_render_page()
	_set_status("进入新赛季：%s，距首场还有 %d 天" % [_league_title(), _state.days_left])


func _grant(gold: int, kurestal: int) -> void:
	if gold != 0:
		SaveSystem.data["gold"] = int(SaveSystem.data.get("gold", 0)) + gold
	if kurestal != 0:
		SaveSystem.data["kurestal"] = int(SaveSystem.data.get("kurestal", 0)) + kurestal


# ══════════════════════════════════════════════════════════════
# 数据小工具
# ══════════════════════════════════════════════════════════════

func _league() -> Dictionary:
	return (_data.get("leagues", {}) as Dictionary).get(String(_state.get("league_id", "village")), {})


func _current_opponent() -> Dictionary:
	var gens: Array = _league().get("generals", [])
	if gens.is_empty():
		return {}
	var idx := clampi(int(_state.get("current_match", 0)), 0, gens.size() - 1)
	return gens[idx]


## 本层 standings 里某名对手的行；不在名单（第 4 场及以后的追加对手）→ 0-0 的 1000 分。
func _rival_row(name: String) -> Dictionary:
	for row: Dictionary in LeagueSystem.standings(_state, _data):
		if not bool(row["is_player"]) and String(row["name"]) == name:
			return row
	return {"name": name, "is_player": false, "win": 0, "loss": 0,
		"rating": LeagueSystem.rating_for(0, 0, _data), "rank": 0}


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


func _show_fatal(msg: String) -> void:
	var l := Label.new()
	l.text = msg
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color("#FF8080"))
	add_child(l)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameState.goto_hub()
	elif UI.debug_enabled() and event is InputEventKey and event.pressed and not event.echo:
		# 调试快捷：F1 快速胜 / F2 快速负（不走战斗场景）
		if event.keycode == KEY_F1:
			_resolve(true)
		elif event.keycode == KEY_F2:
			_resolve(false)
