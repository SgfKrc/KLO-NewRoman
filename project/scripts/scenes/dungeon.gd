extends Control
## 地下城界面（Dungeon 1-7）：层列表 / 难度 / 房间进度 / 逐场文案 / boss / 进入与结算。
##
## 定位：**DLC-0（移动版独占内容）**——Flash 原版无此系统（SWF 全量字符串无 Dungeon/地牢，
## AS3 无对应类），数据来自移动版 APK（DungeonHelper.InsertData 反汇编真值）。
## 用户拍板：保留为移动版独占内容，UI 画风尽量往 Flash 靠，不强求还原度，不进还原度评分。
##
## 数据：res://data/dungeon.json（7 层，字段全部来自反汇编 DungeonHelper.InsertData）
## 规则：res://scripts/systems/dungeon_system.gd（纯逻辑，已单测）
## 素材：assets/ui/DungeonAtlas.png、assets/ui/Dungeon{1..7}Atlas.png、
##       assets/scenes/quest_cavern|quest_forest|citysiege_city|catacombs.png（按 battleSceneBackground 选）
##
## 进度语义（反汇编确认）：-1 未解锁 / 0 已解锁 / 1..N 打到第 N 房间 / == roomNumber 通关。
## 缺口：每层通关奖励未导出 → 结算显式提示「奖励未导出，未发放」，不编造数值。
##
## DLC-1 §5.6：DLC 开启时 D7 覆写为「布拉格皇城炼金地宫」（6 室 = 五位金玺御林铁卫 +
## 暗影摄政克雷格），并挂 §5.6 的剧情锁（加冕大选帝侯后开启）。**不改 data/dungeon.json**：
## 覆写在内存副本上做（Overlay 原则），DLC 关闭时 D7 逐字保持原版 Truth And Dare。
## 文案优先级：data/dlc_magna_germania.json 的 relics[6] 可选中文键 > 本文件常量（设计稿原文）。

const DungeonSystem := preload("res://scripts/systems/dungeon_system.gd")
const DlcSystem := preload("res://scripts/systems/dlc_system.gd")
const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")
const DATA_PATH := "res://data/dungeon.json"
const ACH_PATH := "res://data/achievements.json"
const SAVE_KEY := "dungeon"
## DLC-1 终幕层（§5.6 D7）
const DLC7_ID := "dungeon7"
## DLC 成就事件：布拉格掷出窗外（M9，achievements_override.events.gutenberg_dungeon）
const DLC7_ACH_EVENT := "gutenberg_dungeon"

## D7 六室逐场文案（§5.6：前 5 室 = 五位金玺御林铁卫；第 6 室 = 暗影摄政克雷格）
const DLC7_MATCH_DESCS := [
	"金玺铁卫加里安立于地宫拱门前。他的盾牌上刻着历代皇帝的誓词，一步不退——「陛下就在最深处，你过不去。」",
	"杰沃特自称只是来取乐的。他嬉笑着拔剑，把御林铁卫的誓约当成一场游戏，剑路却一点也不像玩笑。",
	"米迦勒把机关炼金阵支在廊柱之后：齿轮、圣晶、火绳枪。他是铁卫里力气最小的一个，也是心眼最多的一个。",
	"圣枪谢罗姆是最近才受封的铁卫。他要证明自己配得上这身白金甲——用一个最干净利落的冲锋。",
	"奎雷斯从不留活口讲述他的战法。灯影里只剩下一条经验：别让他的刀锋碰到你第二次。",
	"克雷格在地牢尽头等你，遗诏平摊在案上。他说皇帝「自愿」禅位——可印章的铅字毛刺还是新的。",
]
const DLC7_BOSS_DESC := "暗影摄政克雷格"
const DLC7_BOSS_DEFEAT_SPEECH := "克雷格被击溃时撞开彩窗，从布拉格皇城的塔楼破窗坠落——「掷出窗外」在魔幻神罗重演。御林铁卫这才醒悟：他们被告知你是来刺杀皇帝的刺客，而真正伪造遗诏的人一直坐在御座后面。\n护送老皇帝离开地宫的路上，街市已传遍谣言：「大选帝侯篡位，皇帝已死，遗诏被烧」——那是克雷格坠落前就撒出去的。等你走出地宫，南北两道以太光柱已撕裂天空。"
const DLC7_DESC := "皇帝遗诏在布拉格地宫现世。国教与新教代表在地宫门口对峙，而你受诏突入六层：前五层是五位金玺御林铁卫，他们守着最深处那道门。\n可披着皇帝披风坐在御座后面的，是暗影摄政克雷格：他囚禁了老皇帝、伪造了遗诏，并把「大选帝侯弑君」的谣言撒向整个帝国。§5.6 布拉格掷出窗外 → §5.4 内战前夜终幕。"
const DLC7_STORY_LOCK := "加冕大选帝侯后开启（§5.6 / endgame_climax）"
const DLC7_ACH_DISPLAY := "D7（Truth And Dare）· DLC M9「布拉格掷出窗外」"

const COLOR_BG := Color("#141018")
const COLOR_PANEL := Color("#241D2E")
const COLOR_TEXT := Color("#F1ECF6")
const COLOR_MUTED := Color("#A598B5")
const COLOR_GOLD := Color("#E3AE55")
const COLOR_ACCENT := Color("#8B7BD8")
const COLOR_WARN := Color("#FF9B6A")

## battleSceneBackground 名 → 场景图（名字对照，medium 置信度）
const BACKGROUND_IMAGE := {
	"QuestCave": "res://assets/scenes/quest_cavern.png",
	"QuestJungle": "res://assets/scenes/quest_forest.png",
	"QuestTown": "res://assets/scenes/quest_town.png",
	"ServeTown": "res://assets/scenes/quest_town.png",
	"SiegeTown": "res://assets/scenes/citysiege_town.png",
	"SiegeCity": "res://assets/scenes/citysiege_city.png",
	"Catacombs": "res://assets/scenes/catacombs.png",
	"VillageLeague": "res://assets/scenes/village.png",
	"CityLeague": "res://assets/scenes/city.png",
	"CapitalLeague": "res://assets/scenes/capital.png",
	"KingLeague": "res://assets/scenes/king_chamber.png",
}

var _data: Dictionary = {}
var _state: Dictionary = {}
## DLC-1 覆盖层（未启用为空字典 → 所有显示保持原版）
var _dlc: Dictionary = {}
var _current: String = "dungeon1"
var _labels: Dictionary = {}
var _status: Label
var _list_buttons: Dictionary = {}
var _atlas_rect: TextureRect
var _layer_rect: TextureRect
var _scene_rect: TextureRect


func _ready() -> void:
	_data = _load_json(DATA_PATH)
	if _data.is_empty():
		_show_fatal("缺少 res://data/dungeon.json")
		return
	# DLC-1 Overlay：只读合并 D7（关闭时 apply 原样返回同一份数据，行为不变）
	_dlc = _dlc_overlay()
	_data = _apply_dlc_overlay(_data, _dlc)
	_state = _load_state()
	_build_ui()
	_refresh()
	# 真实战斗由 GameState.apply_battle_result 结算后回到本场景（重新 _ready），
	# 进度已写进存档 —— 在这里按「已通关层」补发成就事件，覆盖正式战斗路径。
	_fire_achievements()


## DLC-1 覆盖层：ContentDB 按存档 SaveSystem.data.dlc_enabled 判定是否生效。
## 关闭 / 取不到（单场景启动、测试环境）→ 返回空字典，界面保持原版。
func _dlc_overlay() -> Dictionary:
	var cdb := get_node_or_null("/root/ContentDB")
	if cdb == null or not cdb.has_method("get_dlc"):
		return {}
	var dlc = cdb.get_dlc()
	return dlc if dlc is Dictionary else {}


# ══════════════════════════════════════════════════════════════
# DLC-1 §5.6：D7 布拉格皇城炼金地宫覆写（只在内存副本上改，dungeon.json 一个字节不动）
# ══════════════════════════════════════════════════════════════

## 覆写 D7：标题 / 6 室文案 / Boss / 战败台词 / 剧情锁。
## DLC 关闭、数据缺失、dungeon7 不在数据里 → 原样返回入参（引用相等）。
func _apply_dlc_overlay(data: Dictionary, dlc: Dictionary) -> Dictionary:
	if not DlcSystem.enabled(dlc):
		return data
	var dungeons = data.get("dungeons", {})
	if not (dungeons is Dictionary) or not (dungeons as Dictionary).has(DLC7_ID):
		return data
	var relic := _dlc_relic(dlc)
	if relic.is_empty():
		return data
	var out: Dictionary = data.duplicate(true)
	var d7: Dictionary = (out["dungeons"] as Dictionary)[DLC7_ID]

	d7["title"] = String(relic.get("name_zh", d7.get("title", "")))
	d7["title_de"] = String(relic.get("name_de", ""))
	d7["title_en_plain"] = String(d7.get("title", ""))
	d7["era_zh"] = String(relic.get("era_zh", ""))
	d7["hook_zh"] = String(relic.get("hook_zh", ""))
	# 难度 / 房数 / 背景：以 relics[6] 为准（与设计稿 §5.6 表一致：6 室 / ★5 / Catacombs）
	if relic.get("difficulty") != null:
		d7["difficulty"] = int(relic["difficulty"])
	if relic.get("rooms") != null:
		d7["room_number"] = int(relic["rooms"])
	if not String(relic.get("map_background", "")).is_empty():
		d7["battle_scene_background_name"] = String(relic["map_background"])
	if not String(relic.get("guardian_zh", "")).is_empty():
		d7["boss_desc"] = String(relic["guardian_zh"])

	var descs = relic.get("match_descs_zh", null)
	if descs is Array and (descs as Array).size() > 0:
		var picked: Array = []
		for line in (descs as Array):
			picked.append(String(line))
		d7["match_descs"] = picked
	else:
		d7["match_descs"] = DLC7_MATCH_DESCS.duplicate()

	d7["dungeon_desc"] = String(relic.get("desc_zh", DLC7_DESC))
	d7["boss_defeat_speech"] = String(relic.get("boss_defeat_speech_zh", DLC7_BOSS_DEFEAT_SPEECH))
	d7["dlc_story_lock_zh"] = String(relic.get("gate_story_lock_zh", DLC7_STORY_LOCK))
	d7["achievement_display_zh"] = DLC7_ACH_DISPLAY
	d7["dlc_applied"] = true
	return out


## relics[] 里 D7 的那一条；缺 relics 段 / 缺 id → {}（调用方回落到常量）。
func _dlc_relic(dlc: Dictionary) -> Dictionary:
	var relics = dlc.get("relics", [])
	if not (relics is Array):
		return {}
	for entry in (relics as Array):
		if entry is Dictionary and String((entry as Dictionary).get("id", "")) == DLC7_ID:
			return entry
	return {}


## D7 剧情锁是否仍未达成（§5.6 门槛 = 剧情锁，加冕后开启）。
## 有 dlc_story_lock_zh 的层才受锁（目前只有 DLC 开启时的 D7）；DLC 关闭时恒为 false。
func _story_locked(info: Dictionary) -> bool:
	if String(info.get("dlc_story_lock_zh", "")).is_empty():
		return false
	return not DlcSystem.climax_won(SaveSystem.data)



func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _load_state() -> Dictionary:
	return DungeonSystem.from_save(SaveSystem.data.get(SAVE_KEY, null), _data)


func _save() -> void:
	SaveSystem.data[SAVE_KEY] = DungeonSystem.to_save(_state, _data)
	SaveSystem.save_game()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	var title := Label.new()
	title.text = "地下城 · 帝国七大遗迹 D1-D7（DLC-1 魔幻神罗）" if not _dlc.is_empty() \
		else "地下城 · DUNGEONS 1-7（移动版独占 · DLC-0）"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", COLOR_GOLD)
	root.add_child(title)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	# ---- 左：7 层列表 ----
	var left := _panel(body)
	left.custom_minimum_size = Vector2(300, 0)
	left.add_child(_caption("层列表（DungeonMap.MapType 0-6）"))
	for id: String in DungeonSystem.dungeon_ids(_data):
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 40)
		var did: String = id
		b.pressed.connect(func() -> void: _select(did))
		left.add_child(b)
		_list_buttons[id] = b

	# ---- 中：详情（ScrollContainer：DLC 长文案可滚动，不撑破布局）----
	var mid_scroll := ScrollContainer.new()
	mid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_scroll.custom_minimum_size = Vector2(540, 0)
	body.add_child(mid_scroll)
	var mid := _panel(mid_scroll)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for key in ["title", "boss", "difficulty", "progress", "match", "speech", "gate", "achievement", "desc", "rule"]:
		var l := _line(mid)
		_labels[key] = l

	# ---- 右：素材 ----
	var right := _panel(body)
	right.custom_minimum_size = Vector2(300, 0)
	_atlas_rect = TextureRect.new()
	_atlas_rect.custom_minimum_size = Vector2(280, 120)
	_atlas_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_atlas_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists("res://assets/ui/DungeonAtlas.png"):
		_atlas_rect.texture = load("res://assets/ui/DungeonAtlas.png")
	right.add_child(_atlas_rect)
	_layer_rect = TextureRect.new()
	_layer_rect.custom_minimum_size = Vector2(280, 240)
	_layer_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_layer_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	right.add_child(_layer_rect)
	_scene_rect = TextureRect.new()
	_scene_rect.custom_minimum_size = Vector2(280, 130)
	_scene_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_scene_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	right.add_child(_scene_rect)
	right.add_child(_caption("DungeonAtlas（面板） / Dungeon{N}Atlas（本层） / 场景图（按 battleSceneBackground 选）"))

	# ---- 底部 ----
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	root.add_child(row)
	_add_button(row, "解锁本层（进度 0）", _on_unlock)
	_add_button(row, "进入战斗", _on_battle).name = "BattleButton"
	_add_button(row, "解锁全部 7 层", _on_unlock_all)
	_add_button(row, "回到初始档", _on_reset)
	_add_button(row, "返回主菜单", _on_back)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 15)
	_status.add_theme_color_override("font_color", COLOR_MUTED)
	root.add_child(_status)
	_status.text = "进度：-1 未解锁 / 0 已解锁 / 1..N 房间进度 / == roomNumber 通关；「进入战斗」胜负由战斗决定（F1/F2 调试快速结算）"


func _panel(parent: Node) -> VBoxContainer:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COLOR_PANEL
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	panel.add_theme_stylebox_override("panel", sb)
	parent.add_child(panel)
	var pad := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(pad)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	pad.add_child(col)
	return col


func _caption(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", COLOR_MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _line(parent: Node) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", COLOR_TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func _add_button(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _show_fatal(msg: String) -> void:
	var l := Label.new()
	l.text = msg
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", COLOR_WARN)
	add_child(l)


func _select(id: String) -> void:
	_current = id
	_refresh()


func _refresh() -> void:
	var info := DungeonSystem.info_of(_data, _current)
	if info.is_empty():
		return
	var prog := DungeonSystem.progress_of(_state, _current)
	var rooms := DungeonSystem.room_number(_data, _current)

	# 列表按钮文字：序号 + 标题 + 进度
	var idx := 0
	for id: String in DungeonSystem.dungeon_ids(_data):
		idx += 1
		var d := DungeonSystem.info_of(_data, id)
		var p := DungeonSystem.progress_of(_state, id)
		var st := ""
		if p < 0:
			st = "未解锁"
		elif p == DungeonSystem.room_number(_data, id):
			st = "已通关"
		else:
			st = "房间 %d/%d" % [p, DungeonSystem.room_number(_data, id)]
		var b: Button = _list_buttons[id]
		b.text = "%d. %s  [%s]" % [idx, String(d.get("title", "")), st]
		b.modulate = Color.WHITE if id == _current else Color(1, 1, 1, 0.6)

	_labels["title"].text = "%s   （map_type %d）" % [String(info.get("title", "")), int(info.get("map_type", 0))]
	_labels["boss"].text = "BOSS：%s  图标 %s" % [String(info.get("boss_desc", "")), String(info.get("boss_icon_sprite", ""))]
	var dif := int(info.get("difficulty", 0))
	_labels["difficulty"].text = "难度：%s（%d）" % ["★".repeat(dif) + "☆".repeat(maxi(0, 5 - dif)), dif]
	_labels["progress"].text = "房间进度：%d / %d%s" % [maxi(0, prog), rooms,
		"（已通关）" if DungeonSystem.is_completed(_state, _current, _data) else ""]
	_labels["match"].text = "本场文案：%s" % DungeonSystem.match_desc(_data, _current, maxi(1, prog + 1))
	_labels["speech"].text = "BOSS 战败台词：%s" % String(info.get("boss_defeat_speech", ""))
	var req: Dictionary = info.get("quest_requirement", {})
	var req_names: Dictionary = info.get("quest_requirement_names", {})
	var gate_parts: PackedStringArray = []
	for line: String in ["golden", "blade", "royal", "shadow"]:
		var need := int(req.get(line, -1))
		if need >= 0:
			gate_parts.append("%s ≥ %s" % [line, String(req_names.get(line, str(need)))])
	var story_lock := String(info.get("dlc_story_lock_zh", ""))
	if story_lock.is_empty():
		_labels["gate"].text = "声望门槛：%s" % ("无（全 Null）" if gate_parts.is_empty() else " · ".join(gate_parts))
	else:
		_labels["gate"].text = "声望门槛：剧情锁 —— %s（%s）· 声望 %s" % [
			story_lock, "未达成：需先赢下加冕决战" if _story_locked(info) else "已达成：加冕大选帝侯",
			"无" if gate_parts.is_empty() else " · ".join(gate_parts)]
	var ach = info.get("achievement_code", null)
	var ach_display := String(info.get("achievement_display_zh", ""))
	if ach_display.is_empty():
		ach_display = String(ach) if ach != null else "无（原版该层无成就）"
	_labels["achievement"].text = "关联成就：%s" % ach_display
	_labels["desc"].text = String(info.get("dungeon_desc", ""))
	var reward_note := "奖励：原版地下城无独立奖励（只写 PlayerExploreDungeon 标志）→ 结算不发数值"
	var era := String(info.get("era_zh", ""))
	var era_note := "" if era.is_empty() else "　时代：%s" % era
	_labels["rule"].text = "战斗背景：%s；%s%s" % [
		String(info.get("battle_scene_background_name", "")), reward_note, era_note]

	# 素材
	var layer_path := "res://assets/ui/Dungeon%dAtlas.png" % (int(info.get("map_type", 0)) + 1)
	if ResourceLoader.exists(layer_path):
		_layer_rect.texture = load(layer_path)
	var bg_name := String(info.get("battle_scene_background_name", ""))
	var scene_path := String(BACKGROUND_IMAGE.get(bg_name, ""))
	if scene_path != "" and ResourceLoader.exists(scene_path):
		_scene_rect.texture = load(scene_path)


func _set_status(text: String) -> void:
	_status.text = text


func _on_unlock() -> void:
	var info := DungeonSystem.info_of(_data, _current)
	if _story_locked(info):
		_set_status("无法解锁：%s 为剧情锁 —— %s（需先赢下加冕决战）" % [
			String(info.get("title", _current)), String(info.get("dlc_story_lock_zh", ""))])
		return
	var r := DungeonSystem.unlock(_state, _current, _data)
	if not bool(r["ok"]):
		_set_status("解锁失败：%s" % String(r.get("reason", "")))
		return
	_state = r["state"]
	_save()
	_refresh()
	_set_status("%s 已解锁（进度 0）" % String(info.get("title", "")))


## 进入真实战斗（A1）：敌方编成按层难度 + 房间序生成（BOSS 房 5 体），
## 战斗结束由 GameState.apply_battle_result 回调 DungeonSystem.resolve_room 并写存档。
func _on_battle() -> void:
	var info := DungeonSystem.info_of(_data, _current)
	if _story_locked(info):
		_set_status("无法出战：%s 为剧情锁 —— %s（需先赢下加冕决战）" % [
			String(info.get("title", _current)), String(info.get("dlc_story_lock_zh", ""))])
		return
	if not DungeonSystem.is_available(_state, _current, _data):
		_set_status("无法出战：%s 未解锁或已通关（先「解锁本层」）" % _current)
		return
	var prog := DungeonSystem.progress_of(_state, _current)
	var ctx := GameState.build_battle_context("dungeon", {
		"dungeon_id": _current,
		"room": maxi(1, prog + 1),
		"return_scene": "res://scenes/dungeon.tscn"})
	if (ctx.get("enemies", []) as Array).is_empty():
		_set_status("无法进入战斗：敌军编成缺失（%s）" % _current)
		return
	GameState.goto_battle_with(ctx)


## 调试用快速结算（F1 胜 / F2 负）：直接走系统 resolve，供截图与手测。
func _resolve(won: bool) -> void:
	var r := DungeonSystem.resolve_room(_state, _current, won, _data)
	if not bool(r["ok"]):
		_set_status("无法开打：%s" % String(r.get("reason", "")))
		return
	_state = r["state"]
	_save()
	_refresh()
	var unlocked := _fire_achievements()
	var ach_note := "" if unlocked.is_empty() else "　成就解锁：%s" % ", ".join(unlocked)
	if won:
		if bool(r["just_completed"]):
			_set_status("通关 %s！原版无独立奖励（只写 PlayerExploreDungeon 标志）%s" % [String(
				DungeonSystem.info_of(_data, _current).get("title", "")), ach_note])
		else:
			_set_status("胜利：房间 %d / %d%s" % [int(r["progress"]), int(r["room_number"]), ach_note])
	else:
		_set_status("失败：进度不变（IncreDungeonProgressCount 只在胜利时调用）%s" % ach_note)


## 成就事件钩子（AddAchievementCount 语义）：每个已通关层 → dungeon_completed{dungeon}。
## D1/D3/D6/D7 是 match 型（field=dungeon，value=dungeon1/3/6/7）+ One_time，
## 已解锁的会跳过，所以每次进场景遍历「已通关层」是幂等的。
##
## DLC-1（§5.6 / M9）：D7 通关额外发 gutenberg_dungeon{dungeon:"dungeon7"}「布拉格掷出窗外」，
## 并用 ContentDB 的合并成就数据（含 M 组 10 条）判定，否则 M9 不在原版 54 条里、永远不触发。
## DLC 关闭时 ach_data 原样等于原版 54 条，且不发 gutenberg_dungeon。
func _fire_achievements() -> Array:
	var ach_data := _load_json(ACH_PATH)
	if ach_data.is_empty():
		return []
	ach_data = AchievementSystem.apply_dlc_achievements(ach_data, _dlc)
	var dlc_on := not _dlc.is_empty()
	var events: Array = []
	for id: String in DungeonSystem.dungeon_ids(_data):
		if DungeonSystem.is_completed(_state, id, _data):
			events.append({"event": "dungeon_completed", "ctx": {"dungeon": id}})
			if dlc_on and id == DLC7_ID:
				events.append({"event": DLC7_ACH_EVENT, "ctx": {"dungeon": id}})
	if events.is_empty():
		return []
	var ast := AchievementSystem.load_state(ach_data, SaveSystem.data)
	var r := AchievementSystem.on_events(ast, ach_data, events)
	if not (r["advanced"] as Array).is_empty():
		AchievementSystem.save_state(r["state"], SaveSystem.data)
		SaveSystem.save_game()
	return r["unlocked"]


func _on_unlock_all() -> void:
	for id: String in DungeonSystem.dungeon_ids(_data):
		_state = DungeonSystem.unlock(_state, id, _data)["state"]
	_save()
	_refresh()
	_set_status("7 层全部解锁（调试用）")


func _on_reset() -> void:
	_state = DungeonSystem.new_state()
	_save()
	_refresh()
	_set_status("已恢复到全新档（全 -1，与存档样本一致）")


func _on_back() -> void:
	GameState.goto_menu()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameState.goto_menu()
	elif event is InputEventKey and event.pressed:
		# 调试快捷：F1 快速胜 / F2 快速负（不走战斗场景）
		if event.keycode == KEY_F1:
			_resolve(true)
		elif event.keycode == KEY_F2:
			_resolve(false)
