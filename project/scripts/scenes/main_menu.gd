extends Control
## 主菜单（原版 o4_town，见 tmp/shots/orig/o4_town.png）。
##
## 布局按原版截图重排（B2/B3）：
##   左上 logo（MainMenuAtlas.ui_mainmenu_logo）
##   右上「赞助」区 + PREMIUM CONTENT 徽章（原版徽章贴图未在 APK 图集导出，用同色面板近似）
##   中部主行动「开始游戏」（橙 #FEBD00，中文）+ 两枚次级按钮（原版紫）
##   底栏：「制作组」按钮（打开 credits 页）+ 版权行 + BGM/SFX 音量 + 版本
##
## 3 存档槽（B3）：「开始游戏」→ 槽位面板（空槽=新建 / 有档=继续，卡片上另有「覆盖」）
##   → 选空槽或覆盖后进难度三卡 → 确认后落盘到该槽 → 开场漫画 → Hub。
##   「继续游戏」直接读最近修改的槽。
##
## 按钮配色（C2）：主行动橙 #FEBD00（原版 o1_menu 主按钮取样 rgb(254,189,0)）；
##   次级按钮保持原版紫。主菜单 START GAME 原版贴图本身是紫底金边（o4_town 实据），
##   这里按审计 B2「主行动用 ACCENT_ORANGE」的结论，把主行动的中文按钮做成橙色。
##
## 缺失素材（docs/asset-fill.md）：国王立绘 / PREMIUM CONTENT 徽章 / 077.com 赞助商 logo
##   在 APK 图集里没有对应 sprite，改为从原版 Ruffle 截图（tmp/shots/orig/）裁剪 + 色键抠背景，
##   落在 res://assets/intro/。属「截图裁剪，置信度 medium」，不是图集导出。

const UI := preload("res://scripts/ui/klo_ui.gd")

const BGM := "res://assets/audio/King's League - Main Theme Loop.wav"

## DLC-1《魔幻神罗》覆盖层开关（docs/dlc-magna-germania.md §6.2）：
## 勾选 → SaveSystem.data.dlc_enabled = "magna_germania"（ContentDB 覆盖层生效）；
## 取消 → ""（原版，行为与 DLC 引入前完全一致）。
const DLC_ID := "magna_germania"

## 截图裁出的素材（来源/rect/抠色方法见 docs/asset-fill.md 与 data/menu_intro_assets.json）
const TEX_KING := "res://assets/intro/king_portrait.png"
const TEX_PREMIUM := "res://assets/intro/premium_badge.png"
const TEX_SPONSOR := "res://assets/intro/sponsor_077.png"

## 原版 o4_town 归一化位置换算到 1280×720 舞台
##   （截图 stage 1010×730 → 舞台：x × 1.2673，y × 0.9863）
const KING_RECT := Rect2(1064, 358, 198, 272)
const PREMIUM_RECT := Rect2(861, 100, 297, 250)
const SPONSOR_RECT := Rect2(922, 40, 176, 44)

## 主行动 / 次级按钮位置（1280×720，按 o4_town 归一化坐标换算）
const BTN_START := Rect2(215, 372, 330, 100)
const BTN_CONTINUE := Rect2(295, 502, 150, 76)
const BTN_QUIT := Rect2(470, 502, 150, 76)

## 槽位面板几何（原版 slottab 602×266 等比放大）
const PANEL_RECT := Rect2(260, 190, 760, 336)
const CARD_SIZE := Vector2(176, 176)
const CARD_X := [340.0, 552.0, 764.0]
const CARD_Y := 258.0

## 测试钩子：false 时按钮不切场景（headless 测试用）
var navigate := true

## 当前选中难度 0/1/2（Normal/Hard/Insane，A2）
var _difficulty := 0
var _diff_buttons: Array = []

## 槽位面板状态："closed" / "slots" / "difficulty"
var _step := "closed"
var _selected_slot := -1
var _slot_layer: Control
var _slot_cards: Array = []
var _slot_labels: Array = []
var _overwrite_buttons: Array = []
var _slots_step: Control
var _difficulty_step: Control
var _begin_button: Button
var _bgm_button: TextureButton
var _sfx_button: TextureButton
## DLC 开关（存档区的「魔幻神罗 DLC」勾选按钮 + 一行状态提示）
var _dlc_button: Button
var _dlc_hint: Label


func _ready() -> void:
	AudioBus.play_bgm(load(BGM))
	_difficulty = GameState.difficulty_index()
	_build_background()
	_build_king()
	_build_brand()
	_build_main_buttons()
	_build_bottom_bar()
	_build_slot_panel()
	_apply_audio_settings()
	_refresh_dlc_switch()


## 独立 PNG 素材（assets/intro/）：文件缺失时不崩，返回 null 由调用方退回占位。
static func _asset_pic(parent: Node, path: String, dest: Rect2,
		tint: Color = Color.WHITE, z: int = 1) -> TextureRect:
	if not ResourceLoader.exists(path):
		push_warning("[main_menu] 素材缺失，退回占位: %s" % path)
		return null
	var tex := load(path) as Texture2D
	if tex == null:
		push_warning("[main_menu] 素材加载失败，退回占位: %s" % path)
		return null
	var tr := TextureRect.new()
	tr.name = path.get_file().get_basename()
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


# ══════════════════════════════════════════════════════════
# 视觉层
# ══════════════════════════════════════════════════════════

## 背景：原版 MainMenuAtlas.ui_mainmenu_bg（王座厅 1136×768）等比铺满 + 轻微压暗。
func _build_background() -> void:
	var base := ColorRect.new()
	base.color = UI.ROYAL_BG
	base.position = Vector2.ZERO
	base.size = Vector2(UI.VW, UI.VH)
	base.z_index = -40
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)

	var bg := TextureRect.new()
	bg.name = "Bg"
	bg.texture = UI.sprite_from(UI.ATLAS_MM, UI.SPR_MM_BG)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.position = Vector2.ZERO
	bg.size = Vector2(UI.VW, UI.VH)
	bg.z_index = -30
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	UI.vgradient(self, Color(0.03, 0.01, 0.06, 0.55), Color(0.03, 0.01, 0.06, 0.0),
		Rect2(0, 0, UI.VW, 150), -29)
	UI.vgradient(self, Color(0.03, 0.01, 0.06, 0.0), Color(0.03, 0.01, 0.06, 0.80),
		Rect2(0, UI.VH - 200, UI.VW, 200), -29)


## 国王立绘：原版 o4_town 右侧王座（APK 图集无对应 sprite，Ruffle 截图裁剪 + 抠色）。
## 放在背景之上、按钮之下（z=1），与右侧骑士群同一地平线。
func _build_king() -> void:
	var king := _asset_pic(self, TEX_KING, KING_RECT, Color.WHITE, 1)
	if king != null:
		king.name = "KingPortrait"


## logo + 右上赞助区（原版：赞助 077.com + PREMIUM CONTENT 徽章）
func _build_brand() -> void:
	UI.pic(self, UI.ATLAS_MM, UI.SPR_MM_LOGO, Rect2(250, 30, 372, 309), Color.WHITE, 2)

	var sp_title := UI.label(self, "赞 助", Vector2(900, 8), 220.0, 16,
		Color(0.88, 0.82, 0.98, 0.85), HORIZONTAL_ALIGNMENT_CENTER, 3)
	sp_title.name = "SponsorTitle"

	# 077.com 赞助商 logo：原版 o1_menu 底栏 / o4_town 右上（Ruffle 截图裁剪 + 抠深紫底）
	var sponsor := _asset_pic(self, TEX_SPONSOR, SPONSOR_RECT, Color.WHITE, 3)
	if sponsor != null:
		sponsor.name = "SponsorLogo"
	else:
		var sp_name := UI.label(self, "077.com", Vector2(900, 34), 220.0, 30,
			Color(1, 0.86, 0.62), HORIZONTAL_ALIGNMENT_CENTER, 3)
		sp_name.name = "SponsorName"

	# PREMIUM CONTENT 徽章：原版 o4_town 右上真图（截图裁剪 + 抠色），替换旧占位面板
	var badge_pic := _asset_pic(self, TEX_PREMIUM, PREMIUM_RECT, Color.WHITE, 2)
	if badge_pic != null:
		badge_pic.name = "PremiumBadge"
		return
	# 兜底：素材缺失时仍用同色面板 + 原文文案（不再声称还原原版徽章）
	var badge := Panel.new()
	badge.name = "PremiumBadge"
	badge.position = Vector2(906, 92)
	badge.size = Vector2(208, 196)
	badge.z_index = 2
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_stylebox_override("panel",
		UI.solid_box(Color(0.95, 0.53, 0.08, 0.96), 9, 14))
	add_child(badge)
	UI.divider(badge, Vector2(24, 18), 160.0, UI.ROYAL_GOLD, 0.85)
	UI.divider(badge, Vector2(24, 174), 160.0, UI.ROYAL_GOLD, 0.85)
	var bt := UI.label(badge, "PREMIUM\nCONTENT", Vector2(0, 40), 208.0, 24,
		Color(1, 1, 1, 0.98), HORIZONTAL_ALIGNMENT_CENTER, 4)
	bt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bt.size = Vector2(208, 110)
	bt.name = "PremiumText"


func _build_main_buttons() -> void:
	# 主行动：原版橙 #FEBD00（o1_menu 主按钮取样 rgb(254,189,0)）
	var start := UI.button(self, "开始游戏", BTN_START, "action", 32)
	start.name = "StartButton"
	start.pressed.connect(open_slots)

	# 次级：继续游戏（读最近槽）/ 退出 —— 保持原版紫
	var cont := UI.button(self, "继续游戏", BTN_CONTINUE, "royal", 20)
	cont.name = "ContinueButton"
	cont.disabled = not SaveSystem.has_save()
	cont.pressed.connect(continue_latest)

	var quit := UI.button(self, "退出", BTN_QUIT, "royal", 20)
	quit.name = "QuitButton"
	quit.pressed.connect(_on_quit)


func _build_bottom_bar() -> void:
	var bar := ColorRect.new()
	bar.name = "BottomBar"
	bar.color = Color(0.10, 0.05, 0.16, 0.86)
	bar.position = Vector2(0, UI.VH - 64)
	bar.size = Vector2(UI.VW, 64)
	bar.z_index = 4
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar)

	# 制作组（原版底栏左侧 CREDITS 位置）
	var credits := UI.button(self, "制作组", Rect2(16, UI.VH - 52, 130, 40), "plain", 17)
	credits.name = "CreditsButton"
	credits.pressed.connect(_on_credits)

	var copyright := UI.label(self, UI.COPYRIGHT_LINE, Vector2(260, UI.VH - 58),
		760.0, 13, Color(0.94, 0.91, 1.0, 0.95), HORIZONTAL_ALIGNMENT_CENTER, 2)
	copyright.name = "Copyright"
	copyright.size = Vector2(760, 18)

	var ver := UI.label(self, "v0.4 · 3 存档槽 / 开场漫画 / 制作组", Vector2(260, UI.VH - 38),
		760.0, 11, Color(0.84, 0.80, 0.94, 0.75), HORIZONTAL_ALIGNMENT_CENTER, 2)
	ver.name = "Version"
	ver.size = Vector2(760, 16)

	# 音量（原版底栏右侧两只喇叭）
	_bgm_button = UI.icon_button(self, UI.ATLAS_MM, UI.SPR_MM_BGM_ON,
		Rect2(UI.VW - 132, UI.VH - 50, 44, 26), "背景音乐开/关")
	_bgm_button.name = "BgmButton"
	_bgm_button.pressed.connect(_on_toggle_bgm)
	_sfx_button = UI.icon_button(self, UI.ATLAS_MM, UI.SPR_MM_SFX_ON,
		Rect2(UI.VW - 76, UI.VH - 52, 40, 30), "音效开/关")
	_sfx_button.name = "SfxButton"
	_sfx_button.pressed.connect(_on_toggle_sfx)


# ══════════════════════════════════════════════════════════
# 槽位面板（3 存档槽）
# ══════════════════════════════════════════════════════════

func _build_slot_panel() -> void:
	_slot_layer = Control.new()
	_slot_layer.name = "SlotLayer"
	_slot_layer.position = Vector2.ZERO
	_slot_layer.size = Vector2(UI.VW, UI.VH)
	_slot_layer.visible = false
	add_child(_slot_layer)

	UI.modal_mask(_slot_layer, 0.62)

	UI.pic(_slot_layer, UI.ATLAS_MM, UI.SPR_MM_SLOTTAB, PANEL_RECT, Color(1, 1, 1, 0.99), 41)

	# 第一步：3 张存档卡（与难度步互斥显示）
	_slots_step = Control.new()
	_slots_step.name = "SlotsStep"
	_slots_step.position = Vector2.ZERO
	_slots_step.size = Vector2(UI.VW, UI.VH)
	_slot_layer.add_child(_slots_step)

	var title := UI.label(_slots_step, "选择存档", Vector2(PANEL_RECT.position.x + 40, 200),
		300.0, 24, Color(1, 0.96, 0.88), HORIZONTAL_ALIGNMENT_LEFT, 3)
	title.name = "SlotTitle"
	title.z_index = 42

	var close := UI.button(_slot_layer, "关闭",
		Rect2(PANEL_RECT.position.x + PANEL_RECT.size.x - 160, 198, 100, 30), "plain", 15)
	close.name = "SlotClose"
	close.z_index = 43
	close.pressed.connect(close_slots)

	# 三张存档卡（原版 NEW GAME / 存档 贴图，中文标签在卡片下方，不与贴图英文重叠）
	for i in SaveSystem.SLOT_COUNT:
		var x: float = CARD_X[i]
		var hit := UI.plate_button(_slots_step, "",
			Rect2(x, CARD_Y, CARD_SIZE.x, CARD_SIZE.y), UI.ATLAS_MM, UI.SPR_MM_SLOT_NEW, 18)
		hit.name = "Slot%d" % i
		hit.z_index = 42
		hit.pressed.connect(choose_slot.bind(i))
		_slot_cards.append(hit)

		var lbl := UI.label(_slots_step, "", Vector2(x - 20, CARD_Y + CARD_SIZE.y + 6),
			CARD_SIZE.x + 40, 18, Color(1, 0.97, 0.9), HORIZONTAL_ALIGNMENT_CENTER, 2)
		lbl.name = "SlotLabel%d" % i
		lbl.z_index = 43
		_slot_labels.append(lbl)

		var ow := UI.button(_slots_step, "覆盖", Rect2(x + 38, CARD_Y + CARD_SIZE.y + 30, 100, 30),
			"plain", 15)
		ow.name = "Overwrite%d" % i
		ow.z_index = 43
		ow.visible = false
		ow.pressed.connect(begin_new_game.bind(i))
		_overwrite_buttons.append(ow)

	# 难度步（选空槽 / 覆盖后显示）
	_difficulty_step = Control.new()
	_difficulty_step.name = "DifficultyStep"
	_difficulty_step.position = Vector2.ZERO
	_difficulty_step.size = Vector2(UI.VW, UI.VH)
	_difficulty_step.visible = false
	_slot_layer.add_child(_difficulty_step)

	var dtitle := UI.label(_difficulty_step, "开局难度", Vector2(PANEL_RECT.position.x + 40, 200),
		300.0, 24, Color(1, 0.96, 0.88), HORIZONTAL_ALIGNMENT_LEFT, 3)
	dtitle.name = "DifficultyTitle"
	dtitle.z_index = 42

	for i in 3:
		var b := Button.new()
		b.name = "Difficulty%d" % i
		b.custom_minimum_size = Vector2(150, 64)
		b.size = Vector2(150, 64)
		b.position = Vector2(408.0 + float(i) * 172.0, 288.0)
		b.z_index = 42
		b.pressed.connect(_on_difficulty.bind(i))
		_difficulty_step.add_child(b)
		_diff_buttons.append(b)

	_begin_button = UI.button(_difficulty_step, "开始奥德赛", Rect2(540, 424, 240, 58), "action", 24)
	_begin_button.name = "BeginButton"
	_begin_button.z_index = 42
	_begin_button.pressed.connect(confirm_new_game)

	var back := UI.button(_difficulty_step, "返回", Rect2(340, 424, 150, 58), "plain", 20)
	back.name = "DifficultyBack"
	back.z_index = 42
	back.pressed.connect(_back_to_slots)

	_refresh_difficulty()
	_build_dlc_switch()


# ══════════════════════════════════════════════════════════
# DLC-1 开关（存档区：槽位面板标题行右侧的勾选按钮）
#
# 语义：勾选 = SaveSystem.data.dlc_enabled 写入 "magna_germania"（覆盖层生效）；
#       取消 = 写 ""（原版）。没有 DLC 存档 / 旧档缺键 → 显示「未启用」。
# 切换后：有当前存档槽就落盘，并让 ContentDB 立即重判（联赛层名等重生界面立刻变；
#       其余系统在重启后完全生效，按钮下方提示行写明）。
# ══════════════════════════════════════════════════════════

func _build_dlc_switch() -> void:
	_dlc_button = UI.button(_slots_step, "", Rect2(PANEL_RECT.position.x + 350, 198, 240, 30),
		"plain", 15)
	_dlc_button.name = "DlcToggle"
	_dlc_button.toggle_mode = true
	_dlc_button.z_index = 43
	_dlc_button.tooltip_text = "《魔幻神罗》DLC-1：七选帝侯 / 南北张力 / 加冕决战 Boss 覆盖层。\n取消勾选 = 原版内容（行为与 DLC 引入前完全一致）。"
	_dlc_button.toggled.connect(_on_dlc_toggled)

	_dlc_hint = UI.label(_slots_step, "", Vector2(PANEL_RECT.position.x + 40, 230), 700.0, 12,
		Color(0.86, 0.80, 0.96, 0.85), HORIZONTAL_ALIGNMENT_LEFT, 2)
	_dlc_hint.name = "DlcHint"
	_dlc_hint.z_index = 43


## 当前存档是否启用 DLC（读存档键 dlc_enabled）。
func is_dlc_enabled() -> bool:
	return String(SaveSystem.data.get("dlc_enabled", "")) == DLC_ID


## 切换 DLC 开关。返回切换后的状态（on）。
## 只写内存 + 当前存档槽（若存在），不新建存档、不动其它槽。
func set_dlc_enabled(on: bool) -> bool:
	SaveSystem.data["dlc_enabled"] = DLC_ID if on else ""
	# 覆盖层立即重判：ContentDB.get_dlc() 据此返回生效视图 / 空字典
	var cdb := get_node_or_null("/root/ContentDB")
	if cdb != null and cdb.has_method("load_dlc"):
		cdb.load_dlc()
	if SaveSystem.has_slot(SaveSystem.current_slot):
		SaveSystem.save_game()
	_refresh_dlc_switch()
	return on


## 按钮/提示行跟随存档键刷新（未启用时显示「未启用」）。
func _refresh_dlc_switch() -> void:
	if _dlc_button == null:
		return
	var on := is_dlc_enabled()
	_dlc_button.set_pressed_no_signal(on)
	_dlc_button.text = "魔幻神罗 DLC：%s" % ("开启" if on else "未启用")
	UI.style_button(_dlc_button, "action" if on else "plain", 15)
	if _dlc_hint != null:
		_dlc_hint.text = ("DLC 覆盖层已启用：七选帝侯 / 南北张力 / 加冕决战 Boss（部分界面重启后完全生效）"
			if on else "DLC 未启用：当前为原版内容（行为与 DLC 引入前完全一致）")


func _on_dlc_toggled(on: bool) -> void:
	set_dlc_enabled(on)


# ══════════════════════════════════════════════════════════
# 槽位逻辑（测试直接调这些方法）
# ══════════════════════════════════════════════════════════

## 该槽点下去是什么动作："continue"（有档→继续）/ "new"（空槽→新建）
func slot_action(slot: int) -> String:
	return "continue" if SaveSystem.has_slot(slot) else "new"


func open_slots() -> void:
	_step = "slots"
	_selected_slot = -1
	_slot_layer.visible = true
	_slots_step.visible = true
	_difficulty_step.visible = false
	_refresh_slots()
	_refresh_dlc_switch()


func close_slots() -> void:
	_step = "closed"
	_selected_slot = -1
	if _slot_layer != null:
		_slot_layer.visible = false


## 卡片点击：有档 → 继续该档；空槽 → 新建流程（重置数据 + 显示难度）。
func choose_slot(slot: int) -> void:
	if slot_action(slot) == "continue":
		continue_slot(slot)
	else:
		begin_new_game(slot)


## 新建/覆盖：重置内存数据到默认值并切到该槽，进入难度步（此时**不落盘**）。
func begin_new_game(slot: int) -> void:
	_selected_slot = clampi(slot, 0, SaveSystem.SLOT_COUNT - 1)
	SaveSystem.new_game(_selected_slot)
	_difficulty = GameState.difficulty_index()
	_step = "difficulty"
	_slot_layer.visible = true
	_slots_step.visible = false
	_difficulty_step.visible = true
	_refresh_difficulty()


## 确认新游戏：难度 + 数据落盘到选中槽，然后进开场漫画。
func confirm_new_game() -> void:
	if _selected_slot < 0:
		return
	GameState.set_difficulty(_difficulty)
	SaveSystem.save_game(_selected_slot)
	_step = "closed"
	if _slot_layer != null:
		_slot_layer.visible = false
	if navigate:
		GameState.goto_comic()


## 继续某个槽：读该槽 → Hub。
func continue_slot(slot: int) -> void:
	if not SaveSystem.load_game(slot):
		return
	_difficulty = GameState.difficulty_index()
	_step = "closed"
	if _slot_layer != null:
		_slot_layer.visible = false
	if navigate:
		GameState.goto_hub()


## 继续游戏：读最近修改的槽。
func continue_latest() -> void:
	var slot := SaveSystem.latest_slot()
	if slot < 0:
		return
	continue_slot(slot)


func _back_to_slots() -> void:
	_selected_slot = -1
	_slots_step.visible = true
	_difficulty_step.visible = false
	_step = "slots"
	_refresh_slots()


func _refresh_slots() -> void:
	for i in SaveSystem.SLOT_COUNT:
		var has := SaveSystem.has_slot(i)
		var hit: Button = _slot_cards[i] if i < _slot_cards.size() else null
		if hit != null:
			var plate: TextureRect = hit.get_node_or_null("Plate")
			if plate != null:
				var t := UI.sprite_from(UI.ATLAS_MM,
					UI.SPR_MM_SLOT_SAVE if has else UI.SPR_MM_SLOT_NEW)
				if t != null:
					plate.texture = t
		var lbl: Label = _slot_labels[i] if i < _slot_labels.size() else null
		if lbl != null:
			if has:
				var s := SaveSystem.slot_summary(i)
				lbl.text = "存档 %d · 第 %d 天" % [i + 1, int(s.get("day", 1))]
			else:
				lbl.text = "新游戏"
		var ow: Button = _overwrite_buttons[i] if i < _overwrite_buttons.size() else null
		if ow != null:
			ow.visible = has


func _refresh_difficulty() -> void:
	for i in _diff_buttons.size():
		var b: Button = _diff_buttons[i]
		var on := i == _difficulty
		b.text = ("▶ " if on else "") + String(GameState.DIFFICULTY_ZH[i])
		# 选中 = 原版主行动橙；未选 = 原版紫（次级）
		UI.style_button(b, "action" if on else "royal", 17)


func _on_difficulty(idx: int) -> void:
	_difficulty = GameState.set_difficulty(idx)
	_refresh_difficulty()
	# 已有存档时立即落盘；新建流程里等 confirm_new_game 统一写
	if _step != "difficulty" and SaveSystem.has_save():
		SaveSystem.save_game()


# ══════════════════════════════════════════════════════════
# 音量（原版底栏两只喇叭）
# ══════════════════════════════════════════════════════════

## AudioBus 只用 Master 一条总线（audio_bus.gd 不在本任务所有权内），
## 这里在运行时补开 Music / SFX 两条总线并把它现有的播放器接过去，
## 从而实现 BGM / SFX 分开静音；补总线失败时退回 Master 静音。
func _ensure_buses() -> void:
	for bus_name in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus_name) < 0:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")
	var bgm = AudioBus.get("_bgm")
	if bgm is AudioStreamPlayer:
		(bgm as AudioStreamPlayer).bus = "Music"
	var pool = AudioBus.get("_sfx_pool")
	if pool is Array:
		for p in pool:
			if p is AudioStreamPlayer:
				(p as AudioStreamPlayer).bus = "SFX"


func _apply_audio_settings() -> void:
	_ensure_buses()
	var s: Dictionary = SaveSystem.data.get("settings", {})
	var bgm_on := bool(s.get("bgm", true))
	var sfx_on := bool(s.get("sfx", true))
	var mi := AudioServer.get_bus_index("Music")
	var si := AudioServer.get_bus_index("SFX")
	if mi >= 0:
		AudioServer.set_bus_mute(mi, not bgm_on)
	elif bgm_on == false:
		AudioServer.set_bus_mute(0, true)
	if si >= 0:
		AudioServer.set_bus_mute(si, not sfx_on)
	_refresh_volume_icons()


func _refresh_volume_icons() -> void:
	var s: Dictionary = SaveSystem.data.get("settings", {})
	UI.set_icon(_bgm_button, UI.ATLAS_MM,
		UI.SPR_MM_BGM_ON if bool(s.get("bgm", true)) else UI.SPR_MM_BGM_OFF)
	UI.set_icon(_sfx_button, UI.ATLAS_MM,
		UI.SPR_MM_SFX_ON if bool(s.get("sfx", true)) else UI.SPR_MM_SFX_OFF)


func _on_toggle_bgm() -> void:
	_toggle_audio("bgm")


func _on_toggle_sfx() -> void:
	_toggle_audio("sfx")


func _toggle_audio(key: String) -> void:
	var s: Dictionary = SaveSystem.data.get("settings", {})
	if not (s is Dictionary):
		s = {}
	s[key] = not bool(s.get(key, true))
	SaveSystem.data["settings"] = s
	var bus := "Music" if key == "bgm" else "SFX"
	var idx := AudioServer.get_bus_index(bus)
	if idx >= 0:
		AudioServer.set_bus_mute(idx, not bool(s[key]))
	elif key == "bgm":
		AudioServer.set_bus_mute(0, not bool(s[key]))
	_refresh_volume_icons()
	if SaveSystem.has_save():
		SaveSystem.save_game()


# ══════════════════════════════════════════════════════════
# 导航
# ══════════════════════════════════════════════════════════

func _on_credits() -> void:
	if not navigate:
		return
	GameState.goto_credits()


func _on_quit() -> void:
	if not navigate:
		return
	get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: int = (event as InputEventKey).keycode
	# 槽位面板打开时 Esc 关面板
	if _step != "closed" and k == KEY_ESCAPE:
		if _step == "difficulty":
			_back_to_slots()
		else:
			close_slots()
		return
	# 调试快捷键：F2 进入训练场（也方便 headless 截图脚本用 PostMessage 触发）
	if k == KEY_F2:
		GameState.goto_training()
