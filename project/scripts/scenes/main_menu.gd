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
const BTN_START := Rect2(215, 370, 330, 84)
const BTN_CONTINUE := Rect2(215, 472, 190, 56)
const BTN_QUIT := Rect2(421, 472, 124, 56)

## 槽位面板几何（原版 slottab 602×266 等比放大）
const PANEL_RECT := Rect2(260, 146, 760, 428)
const CARD_SIZE := Vector2(176, 176)
const CARD_X := [340.0, 552.0, 764.0]
const CARD_Y := 264.0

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
var _restore_buttons: Array[Button] = []
var _slots_step: Control
var _difficulty_step: Control
var _begin_button: Button
var _bgm_button: TextureButton
var _sfx_button: TextureButton
## DLC 开关（存档区的「魔幻神罗 DLC」勾选按钮 + 一行状态提示）
var _dlc_button: Button
var _dlc_hint: Label
var _new_dlc := false
var _slot_note: Label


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
	UI.label(self, "国王联赛 · 奥德赛", Vector2(250, 323), 372, 20, UI.GOLD_HI,
		HORIZONTAL_ALIGNMENT_CENTER).name = "TitleZh"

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
		var ribbon := UI.panel(badge_pic, Rect2(64, 125, 170, 60))
		ribbon.add_theme_stylebox_override("panel", UI.surface(Color("#e86812"), UI.GOLD_HI, 14))
		var caption := UI.label(ribbon, "高级内容", Vector2.ZERO, 170, 24,
			Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		caption.size.y = 60
		caption.name = "PremiumText"
		return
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
	var bt := UI.label(badge, "高级内容", Vector2(0, 40), 208.0, 24,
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
	cont.disabled = SaveSystem.latest_slot() < 0
	if cont.disabled:
		for slot in SaveSystem.SLOT_COUNT:
			if SaveSystem.backup_summary(slot).exists:
				cont.text = "恢复存档"
				cont.disabled = false
				break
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
	bar.z_index = 0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar)

	# 制作组（原版底栏左侧 CREDITS 位置）
	var credits := UI.button(self, "制作组", Rect2(16, UI.VH - 52, 130, 40), "plain", 17)
	credits.name = "CreditsButton"
	credits.pressed.connect(_on_credits)

	var copyright := UI.label(self, "© 2013 KURECHII STUDIO 版权所有", Vector2(260, UI.VH - 58),
		760.0, 13, Color(0.94, 0.91, 1.0, 0.95), HORIZONTAL_ALIGNMENT_CENTER, 2)
	copyright.name = "Copyright"
	copyright.size = Vector2(760, 18)

	var ver := UI.label(self, "非官方重制版", Vector2(260, UI.VH - 38),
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

	var frame := UI.panel(_slot_layer, PANEL_RECT, {"z": 41})
	frame.add_theme_stylebox_override("panel", UI.surface(Color("#2b1c40"), UI.GOLD_HI, 16))
	UI.divider(_slot_layer, Vector2(300, 244), 680, UI.GOLD_HI, 0.4).z_index = 42

	# 第一步：3 张存档卡（与难度步互斥显示）
	_slots_step = Control.new()
	_slots_step.name = "SlotsStep"
	_slots_step.position = Vector2.ZERO
	_slots_step.size = Vector2(UI.VW, UI.VH)
	_slot_layer.add_child(_slots_step)

	var title := UI.label(_slots_step, "选择存档", Vector2(PANEL_RECT.position.x + 40, 170),
		300.0, 24, Color(1, 0.96, 0.88), HORIZONTAL_ALIGNMENT_LEFT, 3)
	title.name = "SlotTitle"
	title.z_index = 42

	var close := UI.button(_slot_layer, "关闭",
		Rect2(PANEL_RECT.position.x + PANEL_RECT.size.x - 140, 166, 100, 40), "plain", 15)
	close.name = "SlotClose"
	close.z_index = 43
	close.pressed.connect(close_slots)

	for i in SaveSystem.SLOT_COUNT:
		var x: float = CARD_X[i]
		var hit := UI.button(_slots_step, "", Rect2(x, CARD_Y, CARD_SIZE.x, CARD_SIZE.y), "royal", 18)
		var emblem := UI.pic(hit, UI.ATLAS_GENERIC, "ui_league_icon_medium_village", Rect2(59, 16, 58, 58))
		emblem.name = "Emblem"
		var summary := UI.label(hit, "", Vector2(8, 82), 160, 16, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER, 1)
		summary.name = "Summary"
		summary.size.y = 76
		hit.name = "Slot%d" % i
		hit.z_index = 42
		hit.pressed.connect(choose_slot.bind(i))
		_slot_cards.append(hit)

		var lbl := UI.label(_slots_step, "", Vector2(x - 20, CARD_Y + CARD_SIZE.y + 6),
			CARD_SIZE.x + 40, 18, Color(1, 0.97, 0.9), HORIZONTAL_ALIGNMENT_CENTER, 2)
		lbl.name = "SlotLabel%d" % i
		lbl.z_index = 43
		_slot_labels.append(lbl)

		var ow := UI.button(_slots_step, "重新开始", Rect2(x + 38, CARD_Y + CARD_SIZE.y + 46, 100, 38),
			"danger", 15)
		ow.name = "Overwrite%d" % i
		ow.z_index = 43
		ow.visible = false
		ow.pressed.connect(begin_new_game.bind(i))
		_overwrite_buttons.append(ow)

		var restore := UI.button(_slots_step, "恢复备份", Rect2(x - 8, CARD_Y + CARD_SIZE.y + 46, 92, 38),
			"action", 15)
		restore.name = "Restore%d" % i
		restore.z_index = 43
		restore.visible = false
		restore.pressed.connect(_confirm_restore.bind(i))
		_restore_buttons.append(restore)

	# 难度步（选空槽 / 覆盖后显示）
	_difficulty_step = Control.new()
	_difficulty_step.name = "DifficultyStep"
	_difficulty_step.position = Vector2.ZERO
	_difficulty_step.size = Vector2(UI.VW, UI.VH)
	_difficulty_step.visible = false
	_difficulty_step.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slot_layer.add_child(_difficulty_step)

	var dtitle := UI.label(_difficulty_step, "开局难度", Vector2(PANEL_RECT.position.x + 40, 170),
		300.0, 24, Color(1, 0.96, 0.88), HORIZONTAL_ALIGNMENT_LEFT, 3)
	dtitle.name = "DifficultyTitle"
	dtitle.z_index = 42
	_slot_note = UI.label(_difficulty_step, "", Vector2(300, 212), 680, 15, UI.GOLD_HI)
	_slot_note.z_index = 42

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
	_dlc_button = UI.button(_slots_step, "", Rect2(PANEL_RECT.position.x + 348, 166, 244, 40),
		"plain", 15)
	_dlc_button.name = "DlcToggle"
	_dlc_button.toggle_mode = true
	_dlc_button.z_index = 43
	_dlc_button.tooltip_text = "选择新游戏的世界设定。已有存档按各自的设置继续。"
	_dlc_button.toggled.connect(_on_dlc_toggled)

	_dlc_hint = UI.label(_slots_step, "", Vector2(PANEL_RECT.position.x + 40, 213), 680.0, 14,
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
	SaveSystem.save_menu_option("dlc_enabled")
	_refresh_dlc_switch()
	return on


## 按钮/提示行跟随存档键刷新（未启用时显示「未启用」）。
func _refresh_dlc_switch() -> void:
	if _dlc_button == null:
		return
	var on := _new_dlc if _step != "closed" else is_dlc_enabled()
	_dlc_button.set_pressed_no_signal(on)
	_dlc_button.text = "魔幻神罗 DLC：%s" % ("开启" if on else "未启用")
	UI.style_button(_dlc_button, "action" if on else "plain", 15)
	if _dlc_hint != null:
		_dlc_hint.text = ("新游戏将开启七选帝侯角逐与加冕决战。已有存档保持原设定。"
			if on else "新游戏使用原版内容，未启用扩展。选择已有存档可继续上次的旅程。")


func _on_dlc_toggled(on: bool) -> void:
	if _step == "closed":
		set_dlc_enabled(on)
	else:
		_new_dlc = on
		_refresh_dlc_switch()


func slot_action(slot: int) -> String:
	if SaveSystem.slot_summary(slot).exists:
		return "continue"
	if SaveSystem.backup_summary(slot).exists:
		return "restore"
	return "damaged" if SaveSystem.has_slot(slot) or SaveSystem.has_backup(slot) else "new"


func open_slots() -> void:
	_new_dlc = is_dlc_enabled()
	for child in get_children():
		if child is BaseButton:
			child.focus_mode = Control.FOCUS_NONE
	_step = "slots"
	_selected_slot = -1
	_slot_layer.visible = true
	_slots_step.visible = true
	_difficulty_step.visible = false
	_refresh_slots()
	_refresh_dlc_switch()
	if _slot_cards[0].disabled:
		_dlc_button.grab_focus()
	else:
		_slot_cards[0].grab_focus()


func close_slots() -> void:
	for child in get_children():
		if child is BaseButton:
			child.focus_mode = Control.FOCUS_ALL
	_step = "closed"
	_selected_slot = -1
	if _slot_layer != null:
		_slot_layer.visible = false


## 卡片点击：有档 → 继续该档；空槽 → 新建流程（重置数据 + 显示难度）。
func choose_slot(slot: int) -> void:
	match slot_action(slot):
		"continue":
			continue_slot(slot)
		"restore":
			_confirm_restore(slot)
		"new":
			begin_new_game(slot)


func _confirm_restore(slot: int) -> void:
	var backup := SaveSystem.backup_summary(slot)
	if not backup.exists or SaveSystem.slot_summary(slot).exists:
		_refresh_slots()
		_dlc_hint.text = "存档状态已变化，请重新选择。"
		return
	var preview := "%s · %s难度 · 第 %d 天\n金币 %d · 水晶 %d\n将从备份恢复并继续游戏，原备份会保留。" % [
		_world_name(backup), GameState.difficulty_zh(backup.difficulty), backup.day, backup.gold, backup.kurestal]
	UI.confirm(self, "恢复存档 %d 的备份？" % (slot + 1), preview, "恢复并继续", _restore_slot.bind(slot, backup))


func _restore_slot(slot: int, preview: Dictionary) -> void:
	if SaveSystem.backup_summary(slot) != preview or not SaveSystem.restore_backup(slot):
		_refresh_slots()
		_dlc_hint.text = "恢复失败，请检查备份和可用磁盘空间后重试。"
		return
	continue_slot(slot)


## 新建/覆盖：重置内存数据到默认值并切到该槽，进入难度步（此时**不落盘**）。
func begin_new_game(slot: int) -> void:
	_selected_slot = clampi(slot, 0, SaveSystem.SLOT_COUNT - 1)
	_difficulty = 0
	var existing := slot_action(_selected_slot) != "new"
	_slot_note.text = "存档 %d  ·  %s%s" % [_selected_slot + 1,
		"魔幻神罗" if _new_dlc else "原版", "  ·  开始后将替换已有进度" if existing else ""]
	_begin_button.text = "确认覆盖…" if existing else "开始奥德赛"
	_step = "difficulty"
	_slot_layer.visible = true
	_slots_step.visible = false
	_difficulty_step.visible = true
	_refresh_difficulty()
	_diff_buttons[_difficulty].grab_focus()


## 确认新游戏：难度 + 数据落盘到选中槽，然后进开场漫画。
func confirm_new_game() -> void:
	if _selected_slot < 0:
		return
	if slot_action(_selected_slot) != "new":
		var summary := SaveSystem.slot_summary(_selected_slot)
		UI.confirm(self, "重新开始存档 %d？" % (_selected_slot + 1),
			"将替换第 %d 天的进度。此操作无法撤销。" % int(summary.day) if summary.exists else "该存档无法读取，仍要替换吗？",
			"覆盖并开始", _start_new_game)
	else:
		_start_new_game()


func _start_new_game() -> void:
	var previous := SaveSystem.data
	var previous_slot := SaveSystem.current_slot
	var settings: Dictionary = SaveSystem.data.get("settings", {})
	SaveSystem.new_game(_selected_slot)
	SaveSystem.data["settings"] = settings
	SaveSystem.data["dlc_enabled"] = DLC_ID if _new_dlc else ""
	GameState.set_difficulty(_difficulty)
	if not SaveSystem.save_game(_selected_slot):
		SaveSystem.data = previous
		SaveSystem.current_slot = previous_slot
		_slot_note.text = "无法写入存档，请检查可用磁盘空间后重试。"
		return
	ContentDB.load_dlc()
	close_slots()
	if navigate:
		GameState.goto_comic()


## 继续某个槽：读该槽 → Hub。
func continue_slot(slot: int) -> void:
	if not SaveSystem.slot_summary(slot).exists or not SaveSystem.load_game(slot):
		if _step == "closed":
			open_slots()
		_dlc_hint.text = "存档无法读取，请选择其他存档或检查备份。"
		return
	ContentDB.load_dlc()
	_apply_audio_settings()
	_difficulty = GameState.difficulty_index()
	close_slots()
	if navigate:
		GameState.goto_hub()


## 继续游戏：读最近修改的槽。
func continue_latest() -> void:
	var slot := SaveSystem.latest_slot()
	if slot < 0:
		open_slots()
		return
	continue_slot(slot)


func _back_to_slots() -> void:
	_selected_slot = -1
	_slots_step.visible = true
	_difficulty_step.visible = false
	_step = "slots"
	_refresh_slots()


func _world_name(info: Dictionary) -> String:
	return "魔幻神罗" if info.dlc_enabled == DLC_ID else "原版"


func _refresh_slots() -> void:
	for i in SaveSystem.SLOT_COUNT:
		var has := SaveSystem.has_slot(i) or SaveSystem.has_backup(i)
		var hit: Button = _slot_cards[i]
		var info := SaveSystem.slot_summary(i)
		var backup := SaveSystem.backup_summary(i) if not info.exists else {}
		var recoverable := bool(backup.get("exists", false))
		var summary := hit.get_node("Summary") as Label
		var caption: Label = _slot_labels[i]
		if info.exists:
			caption.text = "存档 %d · 第 %d 天" % [i + 1, info.day]
			summary.text = "%s · %s难度\n金币  %d\n水晶  %d" % [_world_name(info), GameState.difficulty_zh(info.difficulty), info.gold, info.kurestal]
		elif recoverable:
			caption.text = "存档 %d · 可恢复" % (i + 1)
			summary.text = "主档无法读取\n备份 · 第 %d 天\n%s · 金币 %d" % [backup.day, _world_name(backup), backup.gold]
		else:
			caption.text = "存档 %d" % (i + 1)
			summary.text = "读取失败\n无可用备份" if has else "新游戏"
		hit.disabled = has and not info.exists
		hit.get_node("Emblem").modulate = Color.WHITE if info.exists else Color(1, 1, 1, 0.38)
		UI.style_button(hit, "royal" if info.exists else "plain", 17)
		_overwrite_buttons[i].visible = has
		_overwrite_buttons[i].position.x = CARD_X[i] + (90 if recoverable else 38)
		_restore_buttons[i].visible = recoverable


func _refresh_difficulty() -> void:
	for i in _diff_buttons.size():
		var b: Button = _diff_buttons[i]
		var on := i == _difficulty
		b.text = ("▶ " if on else "") + String(GameState.DIFFICULTY_ZH[i])
		# 选中 = 原版主行动橙；未选 = 原版紫（次级）
		UI.style_button(b, "action" if on else "royal", 17)


func _on_difficulty(idx: int) -> void:
	_difficulty = clampi(idx, 0, 2) if _step == "difficulty" else GameState.set_difficulty(idx)
	_refresh_difficulty()
	# 已有存档时立即落盘；新建流程里等 confirm_new_game 统一写
	if _step != "difficulty":
		SaveSystem.save_menu_option("difficulty")


# ══════════════════════════════════════════════════════════
# 音量（原版底栏两只喇叭）
# ══════════════════════════════════════════════════════════

func _apply_audio_settings() -> void:
	AudioBus.apply_settings(SaveSystem.data.get("settings", {}))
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
	if s[key] and float(s.get(key + "_volume", 1.0)) <= 0.0:
		s[key + "_volume"] = 1.0
	_apply_audio_settings()
	SaveSystem.save_menu_option("settings")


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
	if UI.debug_enabled() and k == KEY_F2:
		GameState.goto_training()
