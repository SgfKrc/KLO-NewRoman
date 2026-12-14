extends Control
## 成就界面（奖励向重做，对照原版实拍 tmp/shots/orig/ingame_achievement.png）
##
## 原版实拍的弹窗结构 → 本界面（1280×720 整页，弹窗形态）：
##   标题栏  y  34..74   紫渐变条 + 左侧两点装饰 + 标题 + 右上 ✕
##   内容区  y  74..546  总结页 / 细节页（同一块区域切换）
##   页签    y 546..586  「总结」「细节列表」（激活页签浅紫，实拍同款）
##   底栏    y 594..706  状态行 + 8 个事件模拟按钮（调试）+ 返回 + 页脚
##
## 总结页（实拍主体）：
##   大徽章（原版 SWF 六档 rank 徽章 A0..A5，按**成就点 rank** 换图；rank 阈值来自原版
##   `RankingReqAry`，见 achievement_system.gd 的 RANK_REQ_ORIGINAL / rank_for_points）
##   + 奖章等级 Lv.N / 50
##   + 收入行「（ 收入： [金]N 金 + [晶]N 晶 / 每月 ）」
##   + 进度条（已得点 / 640）+ 右侧「N / 50」+ 下一级所需点数
##   + 「最近的成就」5 格（最近解锁，未解锁 N/A）+ 概览 4 格 + 收入公式说明
## 细节页：54 条成就表头 + 滚动列表（每行 +1 调试按钮，保留原调试链路）
## DLC-1《魔幻神罗》（§5.3）：dlc_enabled == "magna_germania" 时，_data 先与 ContentDB.get_dlc() 的
##   achievements_override 合并（原版 54 条 → 64 条 / 800 点），页签追加「魔幻神罗 M」页（M1–M10），
##   总结页追加 M 组徽章与进度行；DLC 关闭时 _data 原样（54 条 / 640 点），页签与总结页与覆写前逐字一致。
##
## 数据：res://data/achievements.json（54 条 / 640 点）+ SaveSystem.data["achievements_state"]
##       （DLC 开启时再合并 res://data/dlc_magna_germania.json 的 achievements_override）
## 推导：AchievementSystem.medal_summary / monthly_income / recent_achievements / dlc_group_summary
##       徽章档位 = 原版 RankingReqAry 阈值（50/200/500/900/满点）按当前总量等比换算（640 → 30/119/297/534，
##       DLC 800 → 38/149/371/667）；
##       等级按 max_points/50 均分（640 点 = 12.8 点/级，800 点 = 16 点/级）、收入每点 +2 金 + 每 40 点 +1 晶
##       —— 原版等级/收入表未导出，属重制推断
## 事件钩子：游戏事件 → AchievementSystem.on_event → add_count（规则在 achievements.json.trigger，
##           DLC 开启时 M 组 trigger 一并生效）。AddAchievementCount 的正式调用点在 quest/recruitment/siege/…
##           各场景；本界面只放调试按钮。

const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")
const DATA_PATH := "res://data/achievements.json"
const Quests := preload("res://scripts/systems/quest_system.gd")
const Recruitment := preload("res://scripts/systems/recruitment_system.gd")
const TYPE_LABELS := {"One_time": "一次性", "Accumulative": "累计", "Session": "单次游玩"}
const LEAGUE_NAMES := {"village": "乡村联赛", "city": "城市联赛", "capital": "首都联赛", "king": "王者联赛"}
const CLASS_NAMES := {"knight": "骑士", "warrior": "勇士", "magician": "魔法师", "archer": "弓箭手", "thief": "盗贼", "all": "所有职业"}

# ── 调色板（Ruffle 实拍取样：标题栏紫 #6B5382~#7D61A0 / 弹窗深灰 #2C2C2C /
#    进度槽 #48395D / 金色 #FFBB00 / 灰字 #999999 / 激活页签浅紫）────────────
const COLOR_BG := Color("#331457")
const COLOR_WIN := Color(0.17, 0.17, 0.17, 0.97)
const COLOR_WIN_LINE := Color(0.42, 0.32, 0.56, 0.85)
const COLOR_TITLE := Color(0.45, 0.34, 0.57)
const COLOR_TRACK := Color(0.28, 0.22, 0.36)
const COLOR_GOLD := Color("#FFBB00")
const COLOR_GOLD_HI := Color("#FFD24A")
const COLOR_TEXT := Color("#F2EFF5")
const COLOR_MUTED := Color("#999999")
const COLOR_MUTED_WARM := Color("#C9C2D6")
const COLOR_TAB_ON := Color(0.73, 0.65, 0.82)
const COLOR_TAB_OFF := Color(0.55, 0.42, 0.69)
const COLOR_DONE := Color("#7FD3A0")
const COLOR_SLOT_EMPTY := Color(0.16, 0.16, 0.16)
const COLOR_SLOT_EDGE := Color(0.30, 0.30, 0.30)

# ── 布局（全部绝对坐标，1280×720）──────────────────────────────
const PANEL_RECT := Rect2(100, 34, 1080, 552)
const TITLE_RECT := Rect2(100, 34, 1080, 40)
const TABS_Y := 546.0
const TAB_W := 540.0
const TAB_H := 40.0
const MEDAL_RECT := Rect2(150, 100, 176, 176)
const LEVEL_X := 370.0
const BAR_RECT := Rect2(370, 196, 770, 24)
const RECENT_Y := 354.0            # 5 格的圆心 y
const RECENT_STEP := 200.0
const RECENT_R := 52.0
## 大徽章取图偏移：图集前 4 个是 Battlethon 连胜数字章（10/15/20/30），
## 从 conquest 城堡章开始取更像「等级徽章」。
const MEDAL_INDEX_OFFSET := 4
## 原版大徽章：SWF sprite 56534/56466/56396/56324/56246/56166（A0..A5，六档 rank 徽章，
## 金辐条 + 紫盘 + 橙色骑士，随 rank 换头盔/披风）。原版成就窗脚本 §_-KH§:502 用
## `"A" + CurrRankLevel` 按 rank(0..5) 切子；rank 由成就点与 RankingReqAry 阈值判定
## （AchievementSystem.rank_for_points），不再按 50 级均分（旧均分推断已废弃）。
## 素材来源见 docs/asset-remaining.md（FFDec 26.6 导出 sprite:svg → 4× 光栅化）。
const MEDAL_SWF := [
	"res://assets/ui/ach_medal_lv0.png",
	"res://assets/ui/ach_medal_lv1.png",
	"res://assets/ui/ach_medal_lv2.png",
	"res://assets/ui/ach_medal_lv3.png",
	"res://assets/ui/ach_medal_lv4.png",
	"res://assets/ui/ach_medal_lv5.png",
]
const DETAIL_HEAD_RECT := Rect2(140, 106, 1000, 26)
const DETAIL_RECT := Rect2(140, 136, 1000, 402)
const STATUS_RECT := Rect2(100, 594, 1080, 34)
const DEBUG_Y := 634.0
const ROW_W := 984.0

## 8 个事件模拟按钮（调试）：正式触发点在对应场景（quest/recruitment/siege/
## battlethon/dungeon/league/upgrade_facility/classadv）。
const EVENTS := [
	{"label": "招募单位", "event": "unit_recruited", "ctx": {}},
	{"label": "招募独特角色", "event": "unique_recruited",
		"ctx": {"unit_id": "unique_irvine", "field": "uniqueRangerCity"}},
	{"label": "完成任务", "event": "quest_completed", "ctx": {"quest_type": "royal"}},
	{"label": "阵营崇敬", "event": "faction_honoured", "ctx": {"faction": "blade"}},
	{"label": "占领领地", "event": "city_captured", "ctx": {"total": 3, "all": false}},
	{"label": "竞技场十连胜", "event": "battlethon_win_streak", "ctx": {"streak": 10}},
	{"label": "通关首座地下城", "event": "dungeon_completed", "ctx": {"dungeon": "dungeon1"}},
	{"label": "首级联赛夺冠", "event": "league_won", "ctx": {"league": "village", "no_loss": false}},
]

var _data: Dictionary = {}
var _state: Dictionary = {}
var _dungeon_names: Dictionary = {}
var _facility_names: Dictionary = {}
var _tab := 0
## DLC-1 生效视图（ContentDB.get_dlc()；关闭时为 {}）
var _dlc: Dictionary = {}
## 细节列表的组筛选（"" = 全部；DLC 开启时 M 组页为 "M"）
var _detail_group := ""
## 最近一次 _refresh 的派生结果（切页签时复用，避免整页重建）
var _all: Array = []
var _ms: Dictionary = {}

var _page_summary: Control
var _page_detail: Control
var _tab_buttons: Array[Button] = []
var _detail_list: VBoxContainer
var _detail_scroll: ScrollContainer
var _detail_stats: Label
var _status: Label

# 总结页动态控件（_refresh 里改文本/尺寸/贴图）
var _medal: TextureRect
var _level_label: Label
var _points_label: Label
var _formula_label: Label
var _income_gold: Label
var _income_crystal: Label
var _progress_fill: Panel
var _progress_text: Label
var _next_label: Label
var _recent_box: Control
var _chips: Dictionary = {}
## 总结页 DLC-1 M 组行（徽章 + 进度文本；DLC 关闭时隐藏，不占显示位）
var _dlc_medal: TextureRect
var _dlc_line: Label


func _ready() -> void:
	_dlc = _dlc_overlay()
	_data = AchievementSystem.apply_dlc_achievements(_load_json(DATA_PATH), _dlc)
	if _data.is_empty():
		_show_fatal("成就数据加载失败，请检查游戏文件。")
		return
	var dungeons: Dictionary = _load_json("res://data/dungeon.json").get("dungeons", {})
	for dungeon_id: String in dungeons:
		_dungeon_names[dungeon_id] = dungeons[dungeon_id].get("title_zh", "地下城")
	for relic: Dictionary in _dlc.get("relics", []):
		if relic.has("name_zh"):
			_dungeon_names[relic.id] = relic.name_zh
	_facility_names = _load_json("res://data/upgrade_facility.json").get("ui", {}).get("panel_titles", {})
	_facility_names["all"] = "所有设施"
	_state = AchievementSystem.load_state(_data, SaveSystem.data)
	_build_ui()
	_refresh()
	_show_tab(0)
	if int(_ms.get("achieved", 0)) > 0:
		UI.guide(self, "achievement", "新的成就", "细节列表中可以查看解锁条件。积累成就点可以提升奖章等级和月收入。", Rect2(642, 548, 530, 36))


## DLC-1 覆盖层：ContentDB 按存档 SaveSystem.data.dlc_enabled 判定是否生效。
## 未启用 / ContentDB 未就绪 → 空字典（界面全部走原版）。
func _dlc_overlay() -> Dictionary:
	var cdb := get_node_or_null("/root/ContentDB")
	if cdb == null or not cdb.has_method("get_dlc"):
		return {}
	var dlc = cdb.get_dlc()
	return dlc if dlc is Dictionary else {}


## DLC 是否生效（决定 M 组页签 / 总结页 M 组行 / 64 条列表）
func _dlc_on() -> bool:
	return not _dlc.is_empty() and AchievementSystem.has_dlc_achievements(_dlc)


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _save() -> void:
	AchievementSystem.save_state(_state, SaveSystem.data)
	SaveSystem.save_game()


# ════════════════════════════════════════════════════════════════════════
# 构建
# ════════════════════════════════════════════════════════════════════════

func _build_ui() -> void:
	_build_background()
	_build_window()
	_page_summary = Control.new()
	_page_summary.name = "PageSummary"
	_page_summary.size = Vector2(UI.VW, UI.VH)
	_page_summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_page_summary)
	_page_detail = Control.new()
	_page_detail.name = "PageDetail"
	_page_detail.size = Vector2(UI.VW, UI.VH)
	_page_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_page_detail)

	_build_summary_page()
	_build_detail_page()
	_build_tabs()
	_build_bottom()


func _build_background() -> void:
	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.z_index = -20
	add_child(bg)
	UI.vgradient(self, Color(0.36, 0.17, 0.56, 0.75), Color(0.08, 0.03, 0.14, 0.0),
		Rect2(0, 0, UI.VW, 320), -18)
	UI.medal(self, Rect2(940, -90, 430, 430), 3, Color(1, 1, 1, 0.10), -16)
	UI.medal(self, Rect2(-110, 450, 360, 360), 7, Color(1, 1, 1, 0.08), -16)
	# 弹窗背后压暗（实拍是盖在游戏画面上的模态窗；用 dim 而非 modal_mask，
	# 后者 z=40 且拦截鼠标，会把上面的页签/按钮全挡住）
	UI.dim(self, 0.42, -15)


func _build_window() -> void:
	# 1px 亮紫描边（实拍弹窗边缘有细亮线）
	var edge := Panel.new()
	edge.position = PANEL_RECT.position - Vector2(1, 1)
	edge.size = PANEL_RECT.size + Vector2(2, 2)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edge.z_index = -1
	var esb := StyleBoxFlat.new()
	esb.bg_color = Color(0, 0, 0, 0)
	esb.border_color = COLOR_WIN_LINE
	esb.set_border_width_all(2)
	esb.set_corner_radius_all(7)
	edge.add_theme_stylebox_override("panel", esb)
	add_child(edge)

	var plate := UI.panel(self, PANEL_RECT, {"tint": COLOR_WIN, "margin": 10})
	plate.name = "Panel"

	# 标题栏（实拍：紫渐变横条，左端两点装饰，右端 ✕）
	var title := Panel.new()
	title.name = "TitleBar"
	title.position = TITLE_RECT.position
	title.size = TITLE_RECT.size
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.z_index = 2
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = COLOR_TITLE
	tsb.corner_radius_top_left = 7
	tsb.corner_radius_top_right = 7
	title.add_theme_stylebox_override("panel", tsb)
	add_child(title)
	# 实拍标题栏上深下浅：用两条窄色块压出渐变（GradientTexture2D 会被 sRGB 提亮成灰白）
	var shade_top := ColorRect.new()
	shade_top.color = Color(0.0, 0.0, 0.0, 0.18)
	shade_top.position = Vector2(0, 0)
	shade_top.size = Vector2(TITLE_RECT.size.x, 12)
	shade_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_child(shade_top)
	var shade_bot := ColorRect.new()
	shade_bot.color = Color(1.0, 0.92, 1.0, 0.10)
	shade_bot.position = Vector2(0, TITLE_RECT.size.y - 14)
	shade_bot.size = Vector2(TITLE_RECT.size.x, 14)
	shade_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_child(shade_bot)
	for i in 2:
		var dot := ColorRect.new()
		dot.color = Color(1, 1, 1, 0.85)
		dot.position = Vector2(12, 12 + i * 12)
		dot.size = Vector2(3, 3)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title.add_child(dot)
	var tl := UI.label(title, "成就 · 荣耀大厅", Vector2(26, 0), 700.0, 19,
		Color("#FFFFFF"), HORIZONTAL_ALIGNMENT_LEFT, 3)
	tl.size = Vector2(700, TITLE_RECT.size.y)

	var close := UI.royal_button(self, "✕", Rect2(1130, 38, 40, 32), "ghost", 17)
	close.name = "Close"
	close.z_index = 6
	close.tooltip_text = "关闭（返回王座厅）"
	close.pressed.connect(GameState.goto_hub)

	# 帮助（原版内容区右上角有 ? 按钮）：等级/收入公式的说明入口
	var help := UI.royal_button(self, "?", Rect2(1084, 38, 38, 32), "ghost", 17)
	help.name = "Help"
	help.z_index = 6
	# 帮助文案按当前总量生成（DLC 关闭 = 640 点制原值；开启 = 800 点制，阈值与每级点数同步换）
	var mp := AchievementSystem.max_points(_data)
	var th_parts: PackedStringArray = []
	for v in AchievementSystem.rank_thresholds(mp):
		th_parts.append(str(int(v)))
	var dlc_note := "（已计入魔幻神罗成就）" if _dlc_on() else ""
	help.tooltip_text = "收集成就点可提升奖章等级和每月收入。\n徽章升级所需点数为 %s%s。" % [" / ".join(th_parts), dlc_note]
	help.pressed.connect(_on_help)


func _on_help() -> void:
	_status.text = "完成成就即可积累点数。" + AchievementSystem.income_formula()


# ── 总结页（实拍主体）──────────────────────────────────────────

func _build_summary_page() -> void:
	# 大徽章（原版 SWF 六档 rank 徽章，按成就点 rank 换图）
	_medal = _mk_medal(_page_summary, MEDAL_RECT, MEDAL_INDEX_OFFSET, false, 3)
	_medal.name = "MedalBig"
	_medal.texture = _medal_tex(0)

	# 奖章等级
	UI.label(_page_summary, "奖章等级", Vector2(LEVEL_X, 92), 200.0, 13, COLOR_GOLD)
	_level_label = UI.label(_page_summary, "1 / 50 级", Vector2(LEVEL_X - 2, 108), 320.0, 30,
		COLOR_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 4)
	_level_label.name = "MedalLevel"
	_points_label = UI.label(_page_summary, "成就点 0 / 640", Vector2(680, 118), 460.0, 14,
		COLOR_MUTED_WARM, HORIZONTAL_ALIGNMENT_RIGHT, 2)
	_points_label.name = "MedalPoints"

	# 收入行「（ 收入： [金]0 金 + [晶]0 晶 / 每月 ）」
	var income := HBoxContainer.new()
	income.name = "Income"
	income.position = Vector2(LEVEL_X, 158)
	income.size = Vector2(750, 26)
	income.add_theme_constant_override("separation", 7)
	_page_summary.add_child(income)
	income.add_child(_mk_text("（ 收入：", 17, COLOR_MUTED_WARM))
	income.add_child(_mk_icon("ui_league_resource_money_big", 22, 24))
	_income_gold = _mk_text("0 金", 17, COLOR_GOLD)
	income.add_child(_income_gold)
	income.add_child(_mk_text("  +  ", 17, COLOR_MUTED_WARM))
	income.add_child(_mk_icon("ui_league_resource_crystal_big", 24, 24))
	_income_crystal = _mk_text("0 晶", 17, COLOR_GOLD)
	income.add_child(_income_crystal)
	income.add_child(_mk_text("  / 每月 ）", 17, COLOR_MUTED_WARM))

	# 进度条（实拍：紫槽 + 金色圆角填充）
	var track := Panel.new()
	track.name = "MedalProgress"
	track.position = BAR_RECT.position
	track.size = BAR_RECT.size
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = COLOR_TRACK
	tsb.set_corner_radius_all(12)
	tsb.border_color = Color(0.10, 0.08, 0.14, 0.9)
	tsb.set_border_width_all(2)
	track.add_theme_stylebox_override("panel", tsb)
	_page_summary.add_child(track)

	_progress_fill = Panel.new()
	_progress_fill.name = "MedalProgressFill"
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = COLOR_GOLD
	fsb.set_corner_radius_all(9)
	_progress_fill.add_theme_stylebox_override("panel", fsb)
	_progress_fill.position = Vector2(3, 3)
	_progress_fill.size = Vector2(0, BAR_RECT.size.y - 6)
	_progress_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(_progress_fill)

	_next_label = UI.label(_page_summary, "", Vector2(LEVEL_X, 224), 500.0, 13,
		COLOR_MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	_next_label.name = "NextLevel"
	_progress_text = UI.label(_page_summary, "1 / 50", Vector2(1000, 224), 140.0, 14,
		COLOR_MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 2)
	_progress_text.name = "ProgressText"

	UI.divider(_page_summary, Vector2(140, 262), 1000.0, Color(0.28, 0.28, 0.28), 1.0)
	UI.label(_page_summary, "最近的成就", Vector2(140, 270), 1000.0, 15, COLOR_MUTED,
		HORIZONTAL_ALIGNMENT_CENTER, 2)

	_recent_box = Control.new()
	_recent_box.name = "Recent5"
	_recent_box.size = Vector2(UI.VW, UI.VH)
	_recent_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page_summary.add_child(_recent_box)

	# 概览 4 格（总结页的「概览/奖励」信息层）
	_chips["unlocked"] = UI.stat_chip(_page_summary, Rect2(140, 448, 250, 44),
		"已解锁 0 / 0", COLOR_GOLD_HI, 16)
	_chips["points"] = UI.stat_chip(_page_summary, Rect2(400, 448, 250, 44),
		"成就点 0 / 0", COLOR_DONE, 16)
	_chips["level"] = UI.stat_chip(_page_summary, Rect2(660, 448, 250, 44),
		"奖章等级 1 / 50 级", COLOR_GOLD, 15)
	_chips["income"] = UI.stat_chip(_page_summary, Rect2(920, 448, 240, 44),
		"月收入 0 金 + 0 晶", Color("#6EC1E4"), 15)
	for k: String in _chips.keys():
		(_chips[k] as Label).name = "Chip_" + k

	_formula_label = UI.label(_page_summary,
		"%s（%d 点 / 50 级）"
			% [AchievementSystem.income_formula(), AchievementSystem.max_points(_data)],
		Vector2(140, 500), 1000.0, 13, Color(0.72, 0.68, 0.80, 0.85),
		HORIZONTAL_ALIGNMENT_LEFT, 2)
	_formula_label.name = "Formula"

	# DLC-1《魔幻神罗》M 组行（§5.3）：M 组徽章 + 「已解锁 N/10 · 成就点 X/160」
	# DLC 关闭时两个控件都隐藏（可见性在 _refresh_dlc_line 里按 _dlc_on() 设）
	_dlc_medal = _mk_medal(_page_summary, Rect2(140, 518, 26, 26), MEDAL_INDEX_OFFSET, true, 3)
	_dlc_medal.name = "DlcMedal"
	_dlc_line = UI.label(_page_summary, "", Vector2(174, 522), 966.0, 13, COLOR_GOLD_HI,
		HORIZONTAL_ALIGNMENT_LEFT, 2)
	_dlc_line.name = "DlcGroupLine"
	_dlc_line.clip_text = true


func _mk_text(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.06, 0.03, 0.10, 0.9))
	l.add_theme_constant_override("outline_size", 2)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _mk_icon(sprite: String, w: float, h: float) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = UI.sprite_from("GenericWindowAtlas", sprite)
	tr.custom_minimum_size = Vector2(w, h)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


## 奖章图集：未解锁/最近成就格用 NotificationAtlas 的同系列金章 + AchievementsAtlas 灰图。
## 序号是「成就列表序号」，按图集 key 的稳定字典序取模（key 来自 data/ui_sprites.json）。
## 大徽章（MedalBig）已换成原版 SWF 徽章，见 _medal_tex / MEDAL_SWF。
var _medal_keys: PackedStringArray = []


func _badge_keys() -> PackedStringArray:
	if not _medal_keys.is_empty():
		return _medal_keys
	var atlas: Dictionary = UI.sprite_db().get("NotificationAtlas", {})
	var sp: Dictionary = (atlas.get("sprites", {}) as Dictionary)
	var keys: PackedStringArray = []
	for k: String in sp.keys():
		if k.begins_with("ui_achievements_medals_") and not k.ends_with("_bg"):
			keys.append(k)
	keys.sort()
	_medal_keys = keys
	return _medal_keys


func _badge_tex(index: int, unlocked: bool) -> Texture2D:
	var keys := _badge_keys()
	if keys.is_empty():
		return UI.ach_badge(index)
	var key := String(keys[posmod(index, keys.size())])
	if unlocked:
		return UI.sprite_from("NotificationAtlas", key)
	var grey := key + "_grey"
	if UI.has_sprite("AchievementsAtlas", grey):
		return UI.sprite_from("AchievementsAtlas", grey)
	return UI.sprite_from("NotificationAtlas", key)


## 大徽章：按原版六档 rank（AchievementSystem.rank_for_points，阈值来自 SWF `RankingReqAry`）
## 取 A0..A5 图（MEDAL_SWF 顺序即原版 A0..A5）。素材缺失时回退到 NotificationAtlas
## 同系列金章，保证界面不空。
func _medal_tex(rank: int) -> Texture2D:
	var idx := clampi(rank, 0, MEDAL_SWF.size() - 1)
	var tex := UI.tex(String(MEDAL_SWF[idx]))
	if tex == null:
		return _badge_tex(idx + MEDAL_INDEX_OFFSET, idx > 0)
	return tex


func _mk_medal(parent: Node, rect: Rect2, index: int, unlocked: bool, z: int = 3) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = _badge_tex(index, unlocked)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.position = rect.position
	tr.size = rect.size
	tr.z_index = z
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(tr)
	return tr


# ── 细节页（54 条列表）─────────────────────────────────────────

func _build_detail_page() -> void:
	_detail_stats = UI.label(_page_detail, "", Vector2(140, 82), 1000.0, 14,
		COLOR_MUTED_WARM, HORIZONTAL_ALIGNMENT_LEFT, 2)
	_detail_stats.name = "DetailStats"

	UI.table_head(_page_detail, DETAIL_HEAD_RECT, [
		{"text": "成就", "x": 44, "w": 330},
		{"text": "类型", "x": 380, "w": 120},
		{"text": "点数", "x": 500, "w": 70},
		{"text": "进度", "x": 570, "w": 300},
		{"text": "操作" if UI.debug_enabled() else "状态", "x": 900, "w": 60, "align": HORIZONTAL_ALIGNMENT_RIGHT},
	])

	var plate := UI.panel(_page_detail, DETAIL_RECT,
		{"tint": Color(0.13, 0.10, 0.18, 0.92), "margin": 8})
	plate.name = "DetailPlate"

	_detail_scroll = ScrollContainer.new()
	_detail_scroll.name = "DetailScroll"
	_detail_scroll.position = DETAIL_RECT.position + Vector2(8, 8)
	_detail_scroll.size = DETAIL_RECT.size - Vector2(16, 16)
	_detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page_detail.add_child(_detail_scroll)

	_detail_list = VBoxContainer.new()
	_detail_list.name = "DetailList"
	_detail_list.add_theme_constant_override("separation", 3)
	_detail_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_scroll.add_child(_detail_list)


# ── 页签（实拍：总结 / 细节列表，激活页签浅紫）──────────────────

func _build_tabs() -> void:
	# 原版两个页签（总结 / 细节列表）；DLC-1 开启时追加「魔幻神罗 M」（M1–M10，等分 tab 宽）
	var names := ["总结", "细节列表"]
	var ids := ["TabSummary", "TabDetail"]
	if _dlc_on():
		names.append("魔幻神罗 M")
		ids.append("TabDlc")
	var n := names.size()
	var tw := PANEL_RECT.size.x / float(n)
	for i in n:
		var b := Button.new()
		b.name = String(ids[i])
		b.text = String(names[i])
		b.position = Vector2(PANEL_RECT.position.x + float(i) * tw, TABS_Y)
		b.size = Vector2(tw, TAB_H)
		b.z_index = 6
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.tooltip_text = ("《魔幻神罗》扩展成就：10 项，共 160 点"
			if i == 2 else "")
		add_child(b)
		_tab_buttons.append(b)
		b.pressed.connect(_show_tab.bind(i))
	_style_tabs()


func _tab_box(color: Color, left: bool, right: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.corner_radius_bottom_left = 8 if left else 0
	sb.corner_radius_bottom_right = 8 if right else 0
	sb.corner_radius_top_left = 0
	sb.corner_radius_top_right = 0
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	return sb


func _style_tabs() -> void:
	var n := _tab_buttons.size()
	for i in n:
		var b: Button = _tab_buttons[i]
		var on := i == _tab
		var base := COLOR_TAB_ON if on else COLOR_TAB_OFF
		b.add_theme_stylebox_override("normal", _tab_box(base, i == 0, i == n - 1))
		b.add_theme_stylebox_override("hover", _tab_box(base.lightened(0.10), i == 0, i == n - 1))
		b.add_theme_stylebox_override("pressed", _tab_box(base.darkened(0.10), i == 0, i == n - 1))
		b.add_theme_stylebox_override("focus", UI.focus_box())
		b.add_theme_font_size_override("font_size", 20)
		b.add_theme_color_override("font_color", Color("#FFFFFF"))
		b.add_theme_color_override("font_hover_color", Color("#FFFFFF"))
		b.add_theme_color_override("font_pressed_color", Color("#F8F0FF"))
		b.add_theme_color_override("font_outline_color", Color(0.20, 0.08, 0.32, 0.9))
		b.add_theme_constant_override("outline_size", 3)


func _show_tab(idx: int) -> void:
	_tab = clampi(idx, 0, maxi(0, _tab_buttons.size() - 1))
	# 第 3 页（DLC M 组）复用细节列表的滚动区，只是把行筛到 M 组
	_detail_group = AchievementSystem.DLC_GROUP if _tab == 2 else ""
	if _page_summary != null:
		_page_summary.visible = _tab == 0
	if _page_detail != null:
		_page_detail.visible = _tab != 0
	_style_tabs()
	if _page_detail != null and _page_detail.visible and _detail_list != null:
		_refresh_detail(_all, _ms, _detail_scroll.scroll_vertical if _detail_scroll != null else 0)


# ── 底栏（状态行 + 调试事件栏 + 返回 + 页脚）────────────────────

func _build_bottom() -> void:
	var st := Panel.new()
	st.name = "StatusBar"
	st.position = STATUS_RECT.position
	st.size = STATUS_RECT.size
	st.z_index = 4
	st.add_theme_stylebox_override("panel", UI.window_box(Color(0.13, 0.07, 0.21, 0.90), 7, 14))
	add_child(st)
	_status = UI.label(st, "在「细节列表」中查看每项成就的条件和当前进度。",
		Vector2(18, 0), STATUS_RECT.size.x - 36, 14, Color(0.96, 0.93, 0.99),
		HORIZONTAL_ALIGNMENT_LEFT, 2)
	_status.size = Vector2(STATUS_RECT.size.x - 36, STATUS_RECT.size.y)
	_status.clip_text = true
	_status.name = "Status"

	var bar := HBoxContainer.new()
	bar.name = "EventBar"
	bar.visible = UI.debug_enabled()
	bar.position = Vector2(PANEL_RECT.position.x, DEBUG_Y)
	bar.size = Vector2(908, 36)
	bar.add_theme_constant_override("separation", 4)
	add_child(bar)
	# DLC-1 开启时追加一个 M 组事件按钮（§5.3 M8 大选帝侯），用于在界面里验证 M 组事件链路
	var events: Array = EVENTS.duplicate()
	if _dlc_on():
		events.append({"label": "加冕大选帝侯", "event": "grosskurfurst",
			"ctx": {"title": "grosskurfurst"}})
	for e: Dictionary in events:
		var b := UI.royal_button(bar, String(e["label"]), Rect2(0, 0, 110, 32), "royal", 12)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = "模拟事件 %s（正式触发点在对应玩法场景）" % String(e["event"])
		b.pressed.connect(_on_event.bind(String(e["event"]), e["ctx"]))

	var back := UI.royal_button(self, "返回王座厅", Rect2(1020, DEBUG_Y, 160, 36), "ghost", 15)
	back.name = "Back"
	back.z_index = 6
	back.pressed.connect(GameState.goto_hub)



# ════════════════════════════════════════════════════════════════════════
# 刷新
# ════════════════════════════════════════════════════════════════════════

func _refresh() -> void:
	var keep_scroll := _detail_scroll.scroll_vertical if _detail_scroll != null else 0
	var all := AchievementSystem.list_achievements(_data, _state)
	var ms := AchievementSystem.medal_summary(_data, _state)
	var inc := AchievementSystem.monthly_income(_state)
	_all = all
	_ms = ms

	# 奖章等级区（大徽章按**原版六档 rank**取图；Lv.N/50 是重制的等级推断值）
	_medal.texture = _medal_tex(int(ms["rank"]))
	_level_label.text = "%d / %d 级" % [ms.level, ms.levels]
	_points_label.text = "成就点 %d / %d" % [ms.points, ms.max_points]

	# 月收入
	_income_gold.text = "%d 金" % inc.gold
	_income_crystal.text = "%d 晶" % inc.crystal

	# 进度条 + 「N / 50」
	var usable := BAR_RECT.size.x - 6.0
	_progress_fill.size = Vector2(maxf(0.0, usable * ms.ratio), BAR_RECT.size.y - 6.0)
	_progress_text.text = "%d / %d" % [ms.level, ms.levels]
	_next_label.text = "已达满级" if ms.is_max else "距离下一级还需 %d 点" % maxi(1, ms.next_points)

	# 概览 4 格
	(_chips["unlocked"] as Label).text = "已解锁  %d / %d" % [ms.achieved, ms.total]
	(_chips["points"] as Label).text = "成就点  %d / %d" % [ms.points, ms.max_points]
	(_chips["level"] as Label).text = "奖章等级  %d / %d 级" % [ms.level, ms.levels]
	(_chips["income"] as Label).text = "月收入  %d 金 + %d 晶" % [inc.gold, inc.crystal]

	_refresh_recent(all)
	_refresh_dlc_line(ms)
	_refresh_detail(all, ms, keep_scroll)


## 总结页 M 组行（DLC 关闭时整行隐藏；开启时显示 M 组徽章 + 进度/点数/满点构成）
func _refresh_dlc_line(ms: Dictionary) -> void:
	if _dlc_line == null or _dlc_medal == null:
		return
	var on := _dlc_on()
	_dlc_line.visible = on
	_dlc_medal.visible = on
	if not on:
		return
	var g := AchievementSystem.dlc_group_summary(_data, _state)
	var label := String(AchievementSystem.dlc_group_def(_dlc).get("label_zh", ""))
	if label.is_empty():
		label = "魔幻神罗（DLC-1）"
	var total := int(_num_of(ms.get("max_points", 0)))
	_dlc_line.text = "%s M 组：已解锁 %d / %d · 成就点 %d / %d · 总计 %d 点（原版 %d + 扩展 %d）" % [
		label, int(g["achieved"]), int(g["count"]), int(g["points"]), int(g["max_points"]),
		total, total - int(g["max_points"]), int(g["max_points"])]


## 细节列表要显示的行（DLC M 组页按 §5.3 的 order 排序；其余页沿用 list_achievements 顺序）
func _detail_rows(all: Array) -> Array:
	if _detail_group == AchievementSystem.DLC_GROUP:
		return AchievementSystem.dlc_group_achievements(_data, _state)
	var rows: Array = []
	for item: Dictionary in all:
		if _detail_group != "" and String(item["group"]) != _detail_group:
			continue
		rows.append(item)
	return rows


func _detail_stats_text(ms: Dictionary, rows: Array) -> String:
	if _detail_group == AchievementSystem.DLC_GROUP:
		var g := AchievementSystem.dlc_group_summary(_data, _state)
		return "魔幻神罗 M 组 · 已解锁 %d / %d · 成就点 %d / %d" % [
			int(g["achieved"]), int(g["count"]), int(g["points"]), int(g["max_points"])]
	return "已解锁 %d / %d · 成就点 %d / %d · 一次性 %d · 累计 %d · 奖章等级 %d / %d 级" % [
		int(_num_of(ms.get("achieved", 0))), int(_num_of(ms.get("total", rows.size()))),
		int(_num_of(ms.get("points", 0))), int(_num_of(ms.get("max_points", 0))),
		_count_type("One_time"), _count_type("Accumulative"),
		int(_num_of(ms.get("level", 1))), int(_num_of(ms.get("levels", 1)))]


func _refresh_detail(all: Array, ms: Dictionary, keep_scroll: int) -> void:
	var rows := _detail_rows(all)
	_detail_stats.text = _detail_stats_text(ms, rows)
	# 先摘再释放：queue_free 的旧行在帧末才消失，同名的「新 Row_Mx」会被 Godot 自动改名，
	# 所以这里 remove_child + queue_free，保证新行拿到 Row_<code> 这个名字（界面/测试都按行名定位）
	for c in _detail_list.get_children():
		_detail_list.remove_child(c)
		c.queue_free()
	# M 组页的徽章序号沿用全局列表序号（与「细节列表」页同一枚章），不另造映射
	var idx := {}
	var seq := 0
	for item: Dictionary in all:
		idx[String(item["code"])] = seq
		seq += 1
	for item: Dictionary in rows:
		_detail_list.add_child(_make_row(item, int(idx.get(String(item["code"]), 0))))
	if keep_scroll > 0:
		_detail_scroll.set_deferred("scroll_vertical", keep_scroll)


func _refresh_recent(all: Array) -> void:
	for child in _recent_box.get_children():
		_recent_box.remove_child(child)
		child.queue_free()
	var recent := AchievementSystem.recent_achievements(_data, _state, 5)
	for i in 5:
		var cx := 240.0 + float(i) * RECENT_STEP
		var slot := Panel.new()
		slot.name = "RecentSlot%d" % i
		slot.position = Vector2(cx - RECENT_R, RECENT_Y - RECENT_R)
		slot.size = Vector2(RECENT_R * 2.0, RECENT_R * 2.0)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = COLOR_SLOT_EMPTY
		sb.set_corner_radius_all(int(RECENT_R))
		sb.border_color = COLOR_SLOT_EDGE
		sb.set_border_width_all(2)
		slot.add_theme_stylebox_override("panel", sb)
		_recent_box.add_child(slot)
		# 原版的空位是深灰空奖章圆（AchievementsAtlas 的 bg_empty 图）
		var empty := UI.sprite_from("AchievementsAtlas", "ui_achievements_medals_bg_empty")
		if empty != null:
			var et := TextureRect.new()
			et.texture = empty
			et.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			et.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			et.position = Vector2.ZERO
			et.size = slot.size
			et.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.add_child(et)
		if i < recent.size():
			var it: Dictionary = recent[i]
			_mk_medal(_recent_box, Rect2(cx - RECENT_R + 4, RECENT_Y - RECENT_R + 4,
				RECENT_R * 2.0 - 8, RECENT_R * 2.0 - 8), int(it["index"]), true, 2)
			var nm := UI.label(_recent_box, _display_name(it),
				Vector2(cx - 96, RECENT_Y + RECENT_R + 6), 192.0, 13,
				Color(1, 0.93, 0.76), HORIZONTAL_ALIGNMENT_CENTER, 2)
			nm.name = "RecentName%d" % i
			nm.mouse_filter = Control.MOUSE_FILTER_STOP
			nm.tooltip_text = "%s\n%s\n解锁时间：%s" % [nm.text, _description(it), String(it["achieved_time"]).replace("T", " ")]
			nm.clip_text = true
		else:
			var na := UI.label(_recent_box, "尚未解锁",
				Vector2(cx - 96, RECENT_Y + RECENT_R + 6), 192.0, 13,
				COLOR_MUTED, HORIZONTAL_ALIGNMENT_CENTER, 2)
			na.name = "RecentName%d" % i


func _count_type(t: String) -> int:
	var n := 0
	for code: String in (_data["achievements"] as Dictionary).keys():
		if String((_data["achievements"][code] as Dictionary)["type"]) == t:
			n += 1
	return n


## JSON 数值的容错取值（null / 非数值 → 0；GDScript 的 `or` 返回 bool，不能兜底）
func _num_of(v) -> float:
	if v == null:
		return 0.0
	if v is float or v is int:
		return float(v)
	return 0.0


func _display_name(item: Dictionary) -> String:
	return AchievementSystem.display_name(_data.achievements.get(item.code, item))


func _description(item: Dictionary) -> String:
	var entry: Dictionary = _data.achievements[item.code]
	var translated = entry.get("description_zh")
	if translated is String and not translated.strip_edges().is_empty():
		return translated
	var trigger: Dictionary = entry.get("trigger", {})
	var target := String(trigger.get("value", ""))
	var goal := int(entry.get("goal_count", 1))
	match trigger.get("event", ""):
		"battlethon_win_streak":
			return "在竞技场连胜 %d 场。" % int(trigger.threshold)
		"city_captured":
			return "占领全部城市。" if trigger.threshold < 0 else "占领 %d 座城市。" % int(trigger.threshold)
		"city_defended":
			return "累计成功守城 %d 次。" % goal
		"dungeon_completed":
			return "通关地下城「%s」。" % _dungeon_names.get(target, item.code)
		"league_won":
			var league: Dictionary = _dlc.get("league_overrides", {}).get(target, {})
			var title: String = league.get("display_name_zh", LEAGUE_NAMES.get(target, "联赛"))
			return "在「%s」中%s夺冠。" % [title, "以不败战绩" if trigger.get("require", {}).get("no_loss", false) else ""]
		"quest_completed":
			return "累计完成 %d 个任务。" % goal
		"faction_honoured":
			return "在全部四个阵营中达到崇敬。" if target == "all" else "在「%s」中的声望达到崇敬。" % Quests.faction_name(target, _dlc)
		"unit_recruited":
			return "累计招募 %d 名队员。" % goal
		"unique_recruited":
			if target.is_empty():
				return "累计招募 %d 名独特角色。" % goal
			if target == "uniqueJavelineer":
				return "招募独特角色「%s」。" % Recruitment.hero_override("unique_katrine", _dlc).get("name_zh", "卡特琳")
			return "招募独特角色「%s」。" % Recruitment.unique_name(target, _dlc)
		"facility_maxed":
			return "将%s升至满级。" % _facility_names.get(target, "设施")
		"class_maxed":
			return "将%s的职业技能升至满级。" % ContentDB.get_text("ui.class." + target, CLASS_NAMES.get(target, "该职业"))
	return String(entry.get("description", ""))


## 细节页一行：徽章 + 编号/名称 + 类型 + 点数 + 进度条 + 计数 + 「+1」调试。
func _make_row(item: Dictionary, index: int) -> Control:
	var done := bool(item["is_achieved"])
	var panel := PanelContainer.new()
	panel.name = "Row_%s" % String(item["code"])
	panel.custom_minimum_size = Vector2(ROW_W, 54)
	panel.add_theme_stylebox_override("panel",
		UI.nine_box(UI.UI_PLATE, 5,
			Color(0.19, 0.13, 0.29, 0.90) if not done else Color(0.16, 0.26, 0.20, 0.92),
			6))

	var box := Control.new()
	box.custom_minimum_size = Vector2(ROW_W, 30)
	panel.add_child(box)

	# 圆形徽章（按列表序号取图；已解锁彩色金章，未解锁灰色浮雕）
	_mk_medal(box, Rect2(6, 1, 30, 28), index, done, 1)

	var code_l := UI.label(box, "%s" % String(item["code"]), Vector2(42, 3), 96.0, 15,
		COLOR_GOLD_HI if done else Color(0.80, 0.76, 0.90),
		HORIZONTAL_ALIGNMENT_LEFT, 2)
	code_l.size = Vector2(96, 24)
	code_l.z_index = 3

	var name_l := UI.label(box, _display_name(item), Vector2(138, 3), 226.0, 15,
		Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 3)
	name_l.size = Vector2(226, 24)
	name_l.z_index = 3
	name_l.clip_text = true
	name_l.name = "Title"
	name_l.mouse_filter = Control.MOUSE_FILTER_STOP
	var description := UI.label(box, _description(item), Vector2(42, 28), 914, 13, COLOR_MUTED_WARM)
	description.name = "Condition"
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.custom_minimum_size.y = 32 + description.get_combined_minimum_size().y
	name_l.tooltip_text = "%s\n%s" % [name_l.text, description.text]

	var type_l := UI.label(box, TYPE_LABELS.get(item.type, "其他"), Vector2(374, 6), 110.0, 12,
		COLOR_MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	type_l.size = Vector2(110, 20)
	type_l.z_index = 3

	var pt_l := UI.label(box, "%d 点" % int(item["points"]), Vector2(494, 6), 70.0, 13,
		COLOR_GOLD if done else Color(0.86, 0.82, 0.93),
		HORIZONTAL_ALIGNMENT_LEFT, 2)
	pt_l.size = Vector2(70, 20)
	pt_l.z_index = 3

	# 进度条（数值来自 item["progress"]）
	var ratio := clampf(float(item["progress"]), 0.0, 1.0)
	UI.progress(box, Rect2(568, 11, 246, 12), ratio,
		COLOR_DONE if done else Color("#F0B93A"), Color(0.09, 0.05, 0.15, 0.9), 2)
	var cnt_l := UI.label(box, "%d / %d" % [int(float(item["count"])), int(float(item["goal"]))],
		Vector2(818, 6), 90.0, 12, Color(0.90, 0.87, 0.96),
		HORIZONTAL_ALIGNMENT_LEFT, 2)
	cnt_l.size = Vector2(90, 20)
	cnt_l.z_index = 3

	if not UI.debug_enabled():
		UI.label(box, "已解锁" if done else "未解锁", Vector2(900, 6), 64, 13,
			COLOR_DONE if done else COLOR_MUTED_WARM, HORIZONTAL_ALIGNMENT_CENTER)
		return panel
	var b := UI.royal_button(box, "+1", Rect2(912, 3, 52, 24),
		"primary" if not done else "royal", 13)
	b.tooltip_text = "调试：手动增加一次进度"
	b.pressed.connect(_on_add.bind(String(item["code"])))
	return panel


# ════════════════════════════════════════════════════════════════════════
# 交互（事件钩子 / 调试）
# ════════════════════════════════════════════════════════════════════════

## 事件钩子：模拟一次玩法事件（正式接线在 quest/recruitment/siege 等场景里完成）
func _on_event(event_name: String, ctx: Dictionary) -> void:
	var r := AchievementSystem.on_event(_state, _data, event_name, ctx)
	_state = r["state"]
	_save()
	_refresh()
	var unlocked: Array = r.get("unlocked", [])
	if not unlocked.is_empty():
		var names: PackedStringArray = []
		for code: String in unlocked:
			names.append(_display_name(_data.achievements[code]))
		_status.text = "解锁成就：" + "、".join(names)
		_play_unlock_sfx()
		return
	var advanced: Array = r.get("advanced", [])
	if not advanced.is_empty():
		var parts: PackedStringArray = []
		for a: Dictionary in advanced:
			parts.append("%s %d/%d" % [_display_name(_data.achievements[a.code]), int(a.count), int(a.goal)])
		_status.text = "成就进度：" + "、".join(parts)
	else:
		_status.text = "本次没有新的成就进度。"


func _on_add(code: String) -> void:
	var r := AchievementSystem.add_count(_state, code, 1.0)
	if not bool(r["ok"]):
		_status.text = "未知成就：" + code
		return
	_state = r["state"]
	_save()
	_refresh()
	if bool(r["unlocked"]):
		_status.text = "解锁成就 %s（%s）：+%d 点" % [code,
			_display_name(_data["achievements"][code] as Dictionary), int(r["points"])]
		_play_unlock_sfx()
	else:
		_status.text = "%s 进度 %d/%d" % [code, int(r["count"]), int(r["goal"])]


func _play_unlock_sfx() -> void:
	var path := "res://assets/audio/ClassAdvanced.wav"
	if ResourceLoader.exists(path):
		AudioBus.play_sfx(load(path))


func _show_fatal(msg: String) -> void:
	var l := Label.new()
	l.text = msg
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", Color("#FF8080"))
	add_child(l)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameState.goto_hub()
