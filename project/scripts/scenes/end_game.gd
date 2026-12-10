extends Control
## 终局界面（EndGame）：通关判定 + 结算评级（SSS/SS/S/A/B/C/D）。
## 规则：scripts/systems/end_game_system.gd（阈值来自 EndGameControl.CalculateRating 反汇编）
## 数据：res://data/end_game.json
## 存档：SaveSystem.data（league / upgrade_facility / locations / quests / end_game）
## 视觉：king_chamber 背景 + KloUi 九宫格；EndGameAtlas 的 rank/helmet rect 未导出（TODO）。

const EGS := preload("res://scripts/systems/end_game_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")

const SAVE_KEY := "end_game"
const BGM := "res://assets/audio/TKL2 - The Village.wav"
const SFX_CLICK := "res://assets/audio/Clicked.wav"
const SFX_END := "res://assets/audio/BattleWin.wav"

const COLOR_INK := Color("#150E20")
const COLOR_GOLD := Color("#E1A557")
const COLOR_GOLD_HI := Color("#FFD27F")
const COLOR_TEXT := Color("#F5F3F5")
const COLOR_MUTED := Color("#B6A9C9")
const COLOR_DIM := Color("#8C7FA6")
const RANK_COLOR := {
	"SSS": Color("#FFD27F"), "SS": Color("#F5D9A0"), "S": Color("#E1A557"),
	"A": Color("#9FD4F5"), "B": Color("#7FD3A0"), "C": Color("#C6B8E0"), "D": Color("#B6A9C9"),
}

var _data: Dictionary = {}
var _state: Dictionary = {}
var _result: Dictionary = {}
var _labels: Dictionary = {}
var _status: Label
var _preview := false


func _ready() -> void:
	# 直接运行本场景（不经 boot）时兜底加载存档，保证统计项可读
	if SaveSystem.data.is_empty():
		SaveSystem.load_game()
	_data = EGS.load_data()
	if _data.is_empty():
		UI.label(self, "缺少 res://data/end_game.json", Vector2(48, 48), 1000.0, 22, Color("#FF8A6B"))
		return
	_state = _load_state()
	_build_background()
	_build_ui()
	_evaluate()


func _load_state() -> Dictionary:
	var saved = SaveSystem.data.get(SAVE_KEY, null)
	var s := EGS.new_state()
	if saved is Dictionary:
		s["shown"] = bool(saved.get("shown", false))
		s["endless_mode"] = bool(saved.get("endless_mode", false))
	return s


func _save() -> void:
	SaveSystem.data[SAVE_KEY] = _state
	SaveSystem.save_game()


func _build_background() -> void:
	var base := ColorRect.new()
	base.color = COLOR_INK
	base.set_anchors_preset(Control.PRESET_FULL_RECT)
	base.z_index = -30
	add_child(base)
	UI.scene_bg(self, "king_chamber", {"tint": Color(0.50, 0.46, 0.66), "z": -20})
	UI.dim(self, 0.50, -18)
	UI.stage_lighting(self)


func _build_ui() -> void:
	var title := UI.label(self, "终局 · END OF THE LEAGUE", Vector2(48, 20), 900.0, 34,
		COLOR_GOLD, HORIZONTAL_ALIGNMENT_LEFT, 4)
	title.name = "Title"
	_labels["subtitle"] = UI.label(self, "", Vector2(48, 62), 1100.0, 15,
		Color(0.86, 0.80, 0.94, 0.62), HORIZONTAL_ALIGNMENT_LEFT, 2)
	UI.divider(self, Vector2(48, 88), 1184.0, COLOR_GOLD, 0.32)

	# 左：评级 + 分数
	UI.panel(self, Rect2(48, 108, 380, 300), {"tint": Color(0.12, 0.085, 0.18, 0.93)})
	UI.label(self, "FINAL RATING", Vector2(72, 122), 330.0, 14, COLOR_MUTED, HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["rank"] = UI.label(self, "", Vector2(72, 146), 330.0, 92, COLOR_GOLD_HI,
		HORIZONTAL_ALIGNMENT_CENTER, 6)
	_labels["score"] = UI.label(self, "", Vector2(72, 250), 330.0, 26, COLOR_TEXT,
		HORIZONTAL_ALIGNMENT_CENTER)
	_labels["difficulty"] = UI.label(self, "", Vector2(72, 286), 330.0, 16, COLOR_MUTED,
		HORIZONTAL_ALIGNMENT_CENTER)
	_labels["duration"] = UI.label(self, "", Vector2(72, 314), 330.0, 16, COLOR_MUTED,
		HORIZONTAL_ALIGNMENT_CENTER)
	_labels["state"] = UI.label(self, "", Vector2(72, 344), 330.0, 15, COLOR_GOLD,
		HORIZONTAL_ALIGNMENT_CENTER)
	_labels["state"].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels["state"].size = Vector2(330, 46)

	# 右：统计明细
	UI.panel(self, Rect2(452, 108, 780, 460), {"tint": Color(0.12, 0.085, 0.18, 0.93)})
	UI.label(self, "统计明细 · SCORE BREAKDOWN", Vector2(474, 120), 740.0, 18, COLOR_GOLD_HI,
		HORIZONTAL_ALIGNMENT_LEFT)
	UI.divider(self, Vector2(474, 148), 736.0, COLOR_GOLD, 0.25)
	_labels["terms"] = UI.label(self, "", Vector2(474, 158), 736.0, 15, COLOR_TEXT,
		HORIZONTAL_ALIGNMENT_LEFT)
	_labels["terms"].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels["terms"].size = Vector2(736, 300)

	_labels["note"] = UI.label(self, "", Vector2(474, 480), 736.0, 13, COLOR_DIM,
		HORIZONTAL_ALIGNMENT_LEFT)
	_labels["note"].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels["note"].size = Vector2(736, 78)

	_status = UI.label(self, "", Vector2(48, 588), 1184.0, 15, COLOR_MUTED)

	UI.button(self, "重新结算", Rect2(724, 632, 150, 44), "plain", 18).pressed.connect(_on_recompute)
	UI.button(self, "完成并返回主菜单", Rect2(1000, 632, 232, 44), "primary", 18).pressed.connect(_on_finish)


func _evaluate(preview: bool = false) -> void:
	_preview = preview or _preview
	var snapshot := _build_snapshot()
	var trig := EGS.should_trigger(snapshot, _data)
	_labels["subtitle"].text = "通关条件：国王联赛打满且名次达标（LeagueComplete）· 存档键 TotalLeaguePassed / EndGameResultShown"
	if bool(trig.get("ok", false)) or _preview:
		_result = EGS.compute(snapshot, _data)
	else:
		_result = EGS.compute(snapshot, _data)
	var rank := String(_result.get("rating", {}).get("rank", ""))
	_labels["rank"].text = rank
	_labels["rank"].add_theme_color_override("font_color", RANK_COLOR.get(rank, COLOR_GOLD_HI))
	_labels["score"].text = "SCORE %d%s" % [int(_result.get("score", 0)),
		"（已封顶 9999）" if bool(_result.get("capped", false)) else ""]
	_labels["difficulty"].text = EGS.difficulty_label(
		String(_result.get("difficulty_mode", "Normal")), _data)
	var d: Dictionary = _result.get("duration", {})
	_labels["duration"].text = "联赛时长 %d 月（超出基准 %d 月）" % [
		int(d.get("total_months", 0)), int(d.get("months_over_baseline", 0))]
	_labels["state"].text = _state_text(trig)

	# 明细
	var lines: Array[String] = []
	for t in _result.get("terms", []):
		var label := String(t.get("label_zh", ""))
		if t.get("score") == null:
			lines.append("%-10s  权重未知（本版不计分）" % label)
		else:
			lines.append("%-10s  %+5d   %s" % [label, int(t["score"]), _term_detail(t)])
	lines.append("%-10s  %d   时长得分（36 月内满分 1500，之后 -30/月）" % ["时长", int(d.get("score", 0))])
	lines.append("")
	lines.append("合计 %d  →  %s" % [int(_result.get("score", 0)), rank])
	_labels["terms"].text = "\n".join(lines)
	_labels["note"].text = "阈值（CalculateRating 反汇编）：SSS≥9900 / SS≥9600 / S≥9300 / A≥9000 / B≥8000 / C≥7000 / 其余 D；" \
		+ "E 档保留不可达。7 项权重全部解出；满分基数（GetXxxCount）：升级 41（16 设施 + 25 职业升级）、" \
		+ "声望 12（4 派系 × 3 档）、独特角色 10/12/13（随难度）、名人堂 = 成就总数、领地 = 已解放领地数；" \
		+ "资源 = min(500, (gold + 680×kurestal)×0.002)、难度 = 0/1000/2000；时长项 36 月内 1500、之后 -30/月。"


func _term_detail(t: Dictionary) -> String:
	var key := String(t.get("key", ""))
	if key == "resources":
		return "min(500, (gold + 680×kurestal) × 0.002)"
	if key == "difficulty":
		return "难度 %s" % String(_result.get("difficulty_mode", "Normal"))
	if t.get("value") != null:
		var full = t.get("full")
		if full != null and int(full) > 0:
			return "%d / %d（%d%%）" % [int(t["value"]), int(full), int(t.get("pct", 0))]
		return "%d / %d" % [int(t["value"]), int(t.get("pct", 0))]
	if t.get("pct") != null:
		return "百分比 %d%%" % [int(t["pct"])]
	return ""


func _weight_of(key: String) -> int:
	for t in _data.get("score", {}).get("terms", []):
		if String(t.get("key", "")) == key:
			var w = t.get("base_weight")
			return int(w) if w != null else 0
	return 0


func _state_text(trig: Dictionary) -> String:
	if bool(trig.get("ok", false)):
		return "通关条件已满足（本次为正式结算）"
	if String(trig.get("reason", "")) == "already_shown":
		return "结算已展示过（无尽模式）"
	if _preview:
		return "尚未通关 · 预览结算（不写 EndGameResultShown）"
	var unmet: Array = trig.get("unmet", [])
	var names: Array[String] = []
	for u in unmet:
		match String(u):
			"league_complete":
				names.append("国王联赛尚未通关")
			"total_league_passed":
				names.append("联赛通关次数不足")
			_:
				names.append(String(u))
	return "尚未满足通关条件：\n" + "、".join(names)


## 从 SaveSystem 组装原版 EndGameControl 需要的统计项（A5：7 项输入全部到位）。
## 组装逻辑在系统层 EndGameSystem.build_snapshot（可 headless 单测）；场景只提供数据文件侧的计数。
func _build_snapshot() -> Dictionary:
	var snap := EGS.build_snapshot(SaveSystem.data, _data, {
		"total_locations": _total_locations(),
		"known_location_ids": _location_ids(),
		"total_achievements": _total_achievements(),
		"start_year": 1,
		"start_month": 1,
	})
	# 本场景内存里的 shown 优先（重新结算/刚标记时可能尚未落盘）
	snap["end_game_shown"] = bool(_state.get("shown", false))
	return snap


func _total_locations() -> int:
	var d := _load_json("res://data/locations.json")
	var n := 0
	for k in d.keys():
		var key := String(k)
		if key.begins_with("village_") or key.begins_with("town_") \
				or key.begins_with("city_") or key.begins_with("capital_"):
			n += 1
	return n if n > 0 else 14


## 14 个领地的 id（领地统计按它限定范围，避免存档里的杂项键被算成领地）
func _location_ids() -> Array:
	var d := _load_json("res://data/locations.json")
	var out: Array = []
	for k in d.keys():
		var key := String(k)
		if key.begins_with("village_") or key.begins_with("town_") \
				or key.begins_with("city_") or key.begins_with("capital_"):
			out.append(key)
	return out


## 成就总数（名人堂项分母）：data/achievements.json 的 achievements 条数（54）。
func _total_achievements() -> int:
	var d := _load_json("res://data/achievements.json")
	var ach = d.get("achievements", {})
	if ach is Dictionary:
		return maxi(1, (ach as Dictionary).size())
	if ach is Array:
		return maxi(1, (ach as Array).size())
	return 54


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _on_recompute() -> void:
	AudioBus.play_sfx(load(SFX_CLICK))
	_preview = true
	_evaluate(true)


func _on_finish() -> void:
	AudioBus.play_sfx(load(SFX_END))
	# 只在真正满足条件时落 EndGameResultShown；预览不写档
	var trig := EGS.should_trigger(_build_snapshot(), _data)
	if bool(trig.get("ok", false)):
		_state = EGS.mark_shown(_state)
		_save()
	GameState.goto_menu()
