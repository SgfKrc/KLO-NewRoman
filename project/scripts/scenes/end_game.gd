extends Control
## 终局界面（EndGame）：通关判定 + 结算评级（SSS/SS/S/A/B/C/D）。
## 规则：scripts/systems/end_game_system.gd（阈值来自 EndGameControl.CalculateRating 反汇编）
## 数据：res://data/end_game.json
## 存档：SaveSystem.data（league / upgrade_facility / locations / quests / end_game）
## 视觉：king_chamber 背景 + KloUi 九宫格；EndGameAtlas 的 rank/helmet rect 未导出（TODO）。

const EGS := preload("res://scripts/systems/end_game_system.gd")
const DlcSystem := preload("res://scripts/systems/dlc_system.gd")
const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")

const SAVE_KEY := "end_game"
const ACH_PATH := "res://data/achievements.json"
## DLC 成就事件：终局评级（M10，achievements_override.events.endgame_a_rank）
const DLC_ACH_RANK := "endgame_a_rank"
## §5.4 定格插画：本 DLC 原创素材（1280×720，tmp/gen_dlc_freeze.py 生成）。
## 文件缺失 / 未导入时返回 null，界面回落为纯文字占位（不崩）。
const FREEZE_IMAGE := "res://assets/intro/dlc_freeze_eve.png"
const FREEZE_STRIP_H := 132.0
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
## DLC-1 覆盖层（未启用为空字典 → 界面与触发条件逐字保持原版）
var _dlc: Dictionary = {}
## 帝国分裂态势总结（DLC 开启时由 DlcSystem.climax_summary 生成；关闭时为空）
var _summary: Dictionary = {}


func _ready() -> void:
	# 直接运行本场景（不经 boot）时兜底加载存档，保证统计项可读
	if SaveSystem.data.is_empty():
		SaveSystem.load_game()
	_data = EGS.load_data()
	if _data.is_empty():
		UI.label(self, "缺少 res://data/end_game.json", Vector2(48, 48), 1000.0, 22, Color("#FF8A6B"))
		return
	_dlc = _dlc_overlay()
	_summary = DlcSystem.climax_summary(SaveSystem.data, _dlc)
	_state = _load_state()
	_build_background()
	_build_ui()
	_evaluate()


## DLC-1 覆盖层：ContentDB 按存档 dlc_enabled 判定；关闭 / 取不到 → {}（原版面板）。
func _dlc_overlay() -> Dictionary:
	var cdb := get_node_or_null("/root/ContentDB")
	if cdb == null or not cdb.has_method("get_dlc"):
		return {}
	var dlc = cdb.get_dlc()
	return dlc if dlc is Dictionary else {}


## DLC-1 是否生效（终局面板加「帝国分裂态势总结 + 定格插画占位 + 7 按钮」）。
func _dlc_on() -> bool:
	return DlcSystem.enabled(_dlc)


func _load_state() -> Dictionary:
	var saved = SaveSystem.data.get(SAVE_KEY, null)
	var s := EGS.new_state()
	if saved is Dictionary:
		s["shown"] = bool(saved.get("shown", false))
		s["endless_mode"] = bool(saved.get("endless_mode", false))
	return s


## 只写 EndGameResultShown / 无尽模式两个字段：**保留存档里已有键**（civil_war_lock 等），
## 否则「继续」一次就会把 DLC 写的内战前夜锁标记抹掉。
func _save() -> void:
	var prev = SaveSystem.data.get(SAVE_KEY, null)
	var merged: Dictionary = (prev as Dictionary).duplicate(true) if prev is Dictionary else {}
	for k in _state.keys():
		merged[k] = _state[k]
	SaveSystem.data[SAVE_KEY] = merged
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
	if _dlc_on():
		_build_ui_dlc()
	else:
		_build_ui_plain()


## 原版终局面板（DLC 关闭时逐字保持：评级卡 + 统计明细 + 2 个按钮）。
func _build_ui_plain() -> void:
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


# ══════════════════════════════════════════════════════════════
# DLC-1 §5.4 终局面板：8 档评级（原版 ratings 不动）+ 帝国分裂态势总结
#                    + 定格插画占位（暗化 + 两封最后通牒）+ 7 个按钮
# ══════════════════════════════════════════════════════════════

func _build_ui_dlc() -> void:
	# 左列：评级卡（压缩到 240 高）
	UI.panel(self, Rect2(48, 108, 380, 240), {"tint": Color(0.12, 0.085, 0.18, 0.93)})
	UI.label(self, "FINAL RATING · 8 档（SSS–E）", Vector2(72, 116), 330.0, 13, COLOR_MUTED,
		HORIZONTAL_ALIGNMENT_LEFT, 2)
	_labels["rank"] = UI.label(self, "", Vector2(72, 134), 330.0, 74, COLOR_GOLD_HI,
		HORIZONTAL_ALIGNMENT_CENTER, 6)
	_labels["score"] = UI.label(self, "", Vector2(72, 214), 330.0, 22, COLOR_TEXT,
		HORIZONTAL_ALIGNMENT_CENTER)
	_labels["difficulty"] = UI.label(self, "", Vector2(72, 244), 330.0, 14, COLOR_MUTED,
		HORIZONTAL_ALIGNMENT_CENTER)
	_labels["duration"] = UI.label(self, "", Vector2(72, 264), 330.0, 14, COLOR_MUTED,
		HORIZONTAL_ALIGNMENT_CENTER)
	_labels["state"] = UI.label(self, "", Vector2(72, 286), 330.0, 13, COLOR_GOLD,
		HORIZONTAL_ALIGNMENT_CENTER)
	_labels["state"].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels["state"].size = Vector2(330, 56)

	# 左列下：帝国分裂态势总结（§5.4 新增展示项）
	UI.panel(self, Rect2(48, 360, 380, 268), {"tint": Color(0.10, 0.075, 0.16, 0.95)})
	var sit_title := UI.label(self, "帝国分裂态势 · IMPERIAL SCHISM", Vector2(72, 368), 336.0, 14,
		COLOR_GOLD_HI, HORIZONTAL_ALIGNMENT_LEFT, 2)
	sit_title.name = "DlcSituationTitle"
	UI.divider(self, Vector2(72, 392), 332.0, COLOR_GOLD, 0.22)
	var sit := UI.label(self, "", Vector2(72, 398), 336.0, 12, COLOR_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 1)
	sit.name = "DlcSituationText"
	sit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sit.size = Vector2(336, 222)
	_labels["situation"] = sit

	# 右上：定格插画（§5.4 真素材 dlc_freeze_eve.png；缺失 → 退回纯文字占位）
	_build_freeze_block(Rect2(452, 108, 780, 240))

	# 右下：统计明细（压缩）
	UI.panel(self, Rect2(452, 356, 780, 272), {"tint": Color(0.12, 0.085, 0.18, 0.93)})
	UI.label(self, "统计明细 · SCORE BREAKDOWN", Vector2(474, 364), 740.0, 15, COLOR_GOLD_HI,
		HORIZONTAL_ALIGNMENT_LEFT)
	UI.divider(self, Vector2(474, 388), 736.0, COLOR_GOLD, 0.25)
	_labels["terms"] = UI.label(self, "", Vector2(474, 396), 736.0, 11, COLOR_TEXT,
		HORIZONTAL_ALIGNMENT_LEFT)
	_labels["terms"].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels["terms"].size = Vector2(736, 158)
	_labels["note"] = UI.label(self, "", Vector2(474, 558), 736.0, 10, COLOR_DIM,
		HORIZONTAL_ALIGNMENT_LEFT)
	_labels["note"].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels["note"].size = Vector2(736, 64)

	_status = UI.label(self, "", Vector2(48, 630), 1184.0, 13, COLOR_MUTED)
	_build_dlc_buttons()


## §5.4 定格插画区块：真插画横幅（780×132，取景到地平线 / 两军一带）+ 两封火漆最后通牒。
## 素材缺失（未产出 / 未导入 / 加载失败）→ 不画图，只留标题 / 画面说明 / TODO 行，界面不崩。
func _build_freeze_block(rect: Rect2) -> void:
	UI.panel(self, rect, {"tint": Color(0.05, 0.04, 0.09, 0.95)})
	var tex := _freeze_texture()
	if tex != null:
		var clip := Control.new()
		clip.name = "DlcFreezeClip"
		clip.position = rect.position
		clip.size = Vector2(rect.size.x, FREEZE_STRIP_H)
		clip.clip_contents = true
		clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(clip)
		var img := TextureRect.new()
		img.name = "DlcFreezeImage"
		img.texture = tex
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode = TextureRect.STRETCH_SCALE
		var img_scale := rect.size.x / float(tex.get_width())
		var img_h := float(tex.get_height()) * img_scale
		img.size = Vector2(rect.size.x, img_h)
		# 取景：水平满幅；竖直把 60% 高度（地平线 / 两军 / 火炮一带）放进横幅
		img.position = Vector2(0.0, FREEZE_STRIP_H * 0.5 - img_h * 0.60)
		img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip.add_child(img)
		UI.vgradient(clip, Color(0.03, 0.02, 0.06, 0.92), Color(0.03, 0.02, 0.06, 0.0),
			Rect2(0, 0, rect.size.x, 64), 1)
		UI.vgradient(clip, Color(0.03, 0.02, 0.06, 0.0), Color(0.03, 0.02, 0.06, 0.55),
			Rect2(0, FREEZE_STRIP_H - 34, rect.size.x, 34), 1)

	var title := UI.label(self, "定格插画（§5.4）· 白山原野对峙 · 引信燃尽未炸响",
		rect.position + Vector2(22, 5), 396.0, 15, COLOR_GOLD_HI, HORIZONTAL_ALIGNMENT_LEFT, 2)
	title.name = "DlcFreezeTitle"
	# 素材来源行（有素材 → 标明资产；无素材 → DlcSystem 的 TODO 文案，由 _fill_dlc_panels 填）
	var prov := UI.label(self, "", rect.position + Vector2(430, 6), 328.0, 10, COLOR_DIM,
		HORIZONTAL_ALIGNMENT_RIGHT, 1)
	prov.name = "DlcFreezeTodo"
	prov.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prov.size = Vector2(328, 14)
	_labels["freeze_todo"] = prov
	var scene := UI.label(self, "", rect.position + Vector2(22, 25), 736.0, 11,
		Color(0.90, 0.87, 0.97, 0.90), HORIZONTAL_ALIGNMENT_LEFT, 1)
	scene.name = "DlcFreezeScene"
	scene.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scene.size = Vector2(736, 22)
	_labels["freeze_scene"] = scene

	# 两封最后通牒：羊皮纸卡 + 火漆印（南白蓝 / 北红鹰）
	_labels["notice_south"] = _notice_card(Rect2(462, 246, 372, 96),
		Color("#5C8FD6"), Color("#BFD9F2"), "DlcFreezeSouthNote")
	_labels["notice_north"] = _notice_card(Rect2(838, 246, 378, 96),
		Color("#7C1B12"), Color("#C0392B"), "DlcFreezeNorthNote")


## 一封「最后通牒」：羊皮纸底 + 边线 + 火漆印；返回正文 Label（由 _fill_dlc_panels 填词）。
func _notice_card(rect: Rect2, seal: Color, seal_hi: Color, node_name: String) -> Label:
	var card := Panel.new()
	card.name = node_name.replace("Note", "Card")
	card.position = rect.position
	card.size = rect.size
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#E6D9BC")
	sb.border_color = Color("#6B5334")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 4
	card.add_theme_stylebox_override("panel", sb)
	add_child(card)
	var wax := Panel.new()
	wax.position = Vector2(-7, 28)
	wax.size = Vector2(24, 24)
	wax.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wsb := StyleBoxFlat.new()
	wsb.bg_color = seal_hi
	wsb.border_color = seal
	wsb.set_border_width_all(2)
	wsb.set_corner_radius_all(12)
	wax.add_theme_stylebox_override("panel", wsb)
	card.add_child(wax)
	var body := UI.label(card, "", Vector2(26, 5), rect.size.x - 34.0, 10,
		Color("#33241A"), HORIZONTAL_ALIGNMENT_LEFT, 0)
	body.name = node_name
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size = Vector2(rect.size.x - 34.0, rect.size.y - 10.0)
	body.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0))
	body.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	return body


## 定格插画贴图：文件不存在 / 未导入 / 载入失败 → null（界面回落为文字占位）。
func _freeze_texture() -> Texture2D:
	if not ResourceLoader.exists(FREEZE_IMAGE):
		return null
	var res = load(FREEZE_IMAGE)
	return res as Texture2D if res is Texture2D else null


## 7 个按钮（§5.4 用户拍板：继续 / 再玩 / 玩第一代 / 更多 / 付费 / 制作组 / submitScore）。
## 继续 / 再玩 / 制作组 有真实去向；其余 4 个原版走 IAP + KONGREGATE + GameCenter，本重制无对应服务：
## **不置灰**（避免"点了没反应"的假死感），点一下在状态行说明「需要 KONGREGATE/商店/IAP 服务，本版未接入」。
const DLC_BUTTONS := [
	{"id": "continue", "label": "继续", "note": "结束终局，落 EndGameResultShown 并回主菜单"},
	{"id": "again", "label": "再玩", "note": "回主菜单重开新档"},
	{"id": "gen1", "label": "玩第一代", "note": "原版跳《The King's League》第一代（KONGREGATE 游戏页）",
		"gated": "KONGREGATE 游戏页"},
	{"id": "more", "label": "更多", "note": "原版跳商店 / 更多游戏页（外链）", "gated": "商店 / 外链"},
	{"id": "premium", "label": "付费", "note": "原版 IAP（Premium Pack 解锁）", "gated": "IAP 内购"},
	{"id": "credits", "label": "制作组", "note": "打开制作组 / 版权页"},
	{"id": "submit", "label": "提交分数", "note": "原版 GameCenter / Google Play 排行榜",
		"gated": "KONGREGATE / 排行榜"},
]

const DLC_BTN_Y := 656.0
const DLC_BTN_W := 158.0
const DLC_BTN_H := 40.0
const DLC_BTN_GAP := 8.0


func _build_dlc_buttons() -> void:
	var row := HBoxContainer.new()
	row.name = "DlcButtons"
	row.position = Vector2(48, DLC_BTN_Y)
	row.size = Vector2(1184, DLC_BTN_H)
	row.add_theme_constant_override("separation", int(DLC_BTN_GAP))
	add_child(row)
	for spec: Dictionary in DLC_BUTTONS:
		var id := String(spec["id"])
		var gated := spec.has("gated")
		var b := UI.button(row, String(spec["label"]), Rect2(0, 0, DLC_BTN_W, DLC_BTN_H),
			"plain" if gated else "primary", 16)
		b.name = "DlcBtn_%s" % id
		b.custom_minimum_size = Vector2(DLC_BTN_W, DLC_BTN_H)
		b.tooltip_text = String(spec.get("note", ""))
		b.pressed.connect(_on_dlc_button.bind(id))
	_set_status("平台入口说明：玩第一代 / 更多 / 付费 / 提交分数 需要 KONGREGATE · 商店 · IAP 服务，本版未接入（点击查看）")


## 7 按钮回调：3 个真实去向 + 4 个平台入口给状态行说明（不再禁用，点击必有反馈）。
func _on_dlc_button(id: String) -> void:
	AudioBus.play_sfx(load(SFX_CLICK))
	match id:
		"continue":
			_on_finish()
		"again":
			GameState.goto_menu()
		"credits":
			GameState.goto_credits()
		_:
			var label := id
			var need := "KONGREGATE / 商店 / IAP 服务"
			for spec: Dictionary in DLC_BUTTONS:
				if String(spec["id"]) == id:
					label = String(spec["label"])
					need = String(spec.get("gated", need))
					break
			_set_status("「%s」需要 %s，本版未接入（原版走 IAP / 商城 / 平台排行榜；§5.4 遗留，非故障）"
				% [label, need])


func _evaluate(preview: bool = false) -> void:
	_preview = preview or _preview
	var snapshot := _build_snapshot()
	var dlc_on := _dlc_on()
	# DLC-1：触发条件追加「加冕决战胜利」（climax_won）；关闭时 extra 为空 → 原版判定
	var trig := EGS.should_trigger(snapshot, _data, EGS.dlc_requirements(dlc_on))
	if dlc_on:
		_labels["subtitle"].text = "通关条件：第 4 层「七选帝侯角逐」第 1 名 + 加冕决战胜利（§6 终局接驳）· 存档键 climax_won / EndGameResultShown"
	else:
		_labels["subtitle"].text = "通关条件：国王联赛打满且名次达标（LeagueComplete）· 存档键 TotalLeaguePassed / EndGameResultShown"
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
	if dlc_on:
		_fill_dlc_panels(rank, trig)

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


## 终局面板 DLC 区块：帝国分裂态势总结 / 定格插画占位（通牒 + TODO）/ 统计说明。
## 数据全部来自 DlcSystem.climax_summary（纯逻辑可单测）；本函数只做渲染与文案拼接。
func _fill_dlc_panels(rank: String, trig: Dictionary) -> void:
	var sm := _summary if not _summary.is_empty() else DlcSystem.climax_summary(SaveSystem.data, _dlc)
	_labels["situation"].text = _situation_text(sm)
	if _labels.has("freeze_scene"):
		var freeze: Dictionary = sm.get("freeze", {})
		_labels["freeze_scene"].text = String(freeze.get("scene_zh", ""))
		# 有插画 → 标素材来源；缺素材 → 用 DlcSystem 的 TODO 占位说明（不假装有图）
		_labels["freeze_todo"].text = "插画素材：dlc_freeze_eve.png · 1280×720 · 本 DLC 原创" \
			if _freeze_texture() != null else String(freeze.get("todo_zh", ""))
		var south: Dictionary = sm.get("south", {})
		var north: Dictionary = sm.get("north", {})
		_labels["notice_south"].text = "【南方 · %s】南方天主教同盟 · 最后通牒\n%s\n—— %s" % [
			String(south.get("seal_zh", "")), String(south.get("notice_zh", "")),
			String(south.get("name_zh", ""))]
		_labels["notice_north"].text = "【北方 · %s】北方新教同盟 · 最后通牒\n%s\n—— %s" % [
			String(north.get("seal_zh", "")), String(north.get("notice_zh", "")),
			String(north.get("name_zh", ""))]
	_labels["note"].text = "阈值（CalculateRating 反汇编）：SSS≥9900 / SS≥9600 / S≥9300 / A≥9000 / B≥8000 / C≥7000 / 其余 D；" \
		+ "E 档保留不可达（8 档清单 = end_game.json ratings）。§5.4 终局面板：8 档评级 + 帝国分裂态势总结；" \
		+ "南北战备度按 §2 选举票数折算（设计稿未给兵力数值）。存档锁定于内战前夜（civil_war_lock）。"
	# 评级落库即发 M10「三十年风暴前夜」（endgame_a_rank 只认 A 级；预览不发）
	if not _preview and bool(trig.get("ok", false)):
		_fire_endgame_rank(rank)


## 「帝国分裂态势总结」多行文本（南北战备度 / 张力 / 加冕结果 / 存档锁定）。
func _situation_text(sm: Dictionary) -> String:
	if not bool(sm.get("ok", false)):
		return "（DLC 数据缺失：无法生成帝国分裂态势总结）"
	var votes: Dictionary = sm.get("votes", {})
	var south: Dictionary = sm.get("south", {})
	var north: Dictionary = sm.get("north", {})
	var climax: Dictionary = sm.get("climax", {})
	var lock: Dictionary = sm.get("lock", {})
	var lines: Array[String] = []
	lines.append("帝国张力　%+d / ±%d　→ %s" % [
		int(sm.get("tension", 0)), int((sm.get("range", {}) as Dictionary).get("max", 100)),
		String(sm.get("side_zh", ""))])
	lines.append("南方天主教同盟　%d 票（%d%%）" % [
		int(votes.get("south", 0)), int(votes.get("south_pct", 0))])
	lines.append("　· %s" % String(south.get("muster_zh", "")))
	lines.append("北方新教同盟　%d 票（%d%%）%s" % [
		int(votes.get("north", 0)), int(votes.get("north_pct", 0)),
		" + 自由市同盟" if String(votes.get("free_cities_ally", "")) == "north" else ""])
	lines.append("　· %s" % String(north.get("muster_zh", "")))
	lines.append("加冕决战　%s（%s）" % [
		"已胜" if bool(climax.get("won", false)) else "未决",
		String(climax.get("name_zh", ""))])
	lines.append(String(sm.get("verdict_zh", "")))
	lines.append("存档锁定于%s，将在《%s》篇章继承。" % [
		String(lock.get("chapter_zh", "内战前夜")), String(lock.get("next_chapter_zh", "三十年魔幻战争"))])
	return "\n".join(lines)


## DLC-1 M10（§5.3「三十年风暴前夜」/ §5.4 终局面板）：评级落库 → endgame_a_rank{rank}。
## §5.3 要求「以 A 档以上评级通关」：8 档中 SSS/SS/S/A 均按 A 发（M10 trigger 只认 A）。
## 用合并后的成就数据判定（M 组不在原版 54 条里）；DLC 关闭不会走到这里。
func _fire_endgame_rank(rank: String) -> void:
	if not _dlc_on() or rank.is_empty():
		return
	if not (rank in ["SSS", "SS", "S", "A"]):
		return
	var ach_data := AchievementSystem.apply_dlc_achievements(_load_json(ACH_PATH), _dlc)
	if ach_data.is_empty():
		return
	var ast := AchievementSystem.load_state(ach_data, SaveSystem.data)
	var r := AchievementSystem.on_event(ast, ach_data, DLC_ACH_RANK, {"rank": "A"})
	if not (r["advanced"] as Array).is_empty():
		AchievementSystem.save_state(r["state"], SaveSystem.data)
		SaveSystem.save_game()
		# 存档锁定标记（§5.4：提示存档锁定于内战前夜）
		var eg: Dictionary = SaveSystem.data.get(SAVE_KEY, {})
		eg["civil_war_lock"] = true
		eg["civil_war_chapter"] = String((_summary.get("lock", {}) as Dictionary).get("chapter", "eve_of_civil_war"))
		SaveSystem.data[SAVE_KEY] = eg
		SaveSystem.save_game()


func _extra_requirements() -> Array:
	return EGS.dlc_requirements(_dlc_on())


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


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
		if _dlc_on():
			return "通关条件已满足（第 4 层第 1 名 + 加冕决战胜利 · 正式结算）"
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
				names.append("第 4 层「七选帝侯角逐」尚未夺冠" if _dlc_on() else "国王联赛尚未通关")
			"total_league_passed":
				names.append("联赛通关次数不足")
			"climax_won":
				names.append("加冕决战尚未获胜")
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
	# DLC-1：判定口径与 _evaluate 一致（原版 2 条需求 + climax_won）
	var trig := EGS.should_trigger(_build_snapshot(), _data, _extra_requirements())
	if bool(trig.get("ok", false)):
		_state = EGS.mark_shown(_state)
		_save()
	GameState.goto_menu()
