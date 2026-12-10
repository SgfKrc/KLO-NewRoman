extends Control
## 黑市界面（Black Market）：金 ↔ 库雷斯塔双向兑换 / 阵营 / 声望加成 / 5 档选项 / 限时状态。
##
## 数据：res://data/market.json
## 规则：res://scripts/systems/market_system.gd（纯逻辑，已单测）
## 素材：res://assets/ui/BlackMarketAtlas.png（金币袋、水晶、双箭头、橙/紫阵营色、声望字样）
##
## 原版机制（反汇编/存档有据）：黑市是**货币兑换**，不是物品商店；汇率表与
## iBasePercentage 已从 C# 字段初始化器解出（global-metadata FieldDefaultValues，high，
## 见 docs/market-frida.md）→ 界面显示移动版真值；Flash 参照表可切换对照。

const MarketSystem := preload("res://scripts/systems/market_system.gd")
const DATA_PATH := "res://data/market.json"
const SAVE_KEY := "market"

const COLOR_BG := Color("#1B1620")
const COLOR_PANEL := Color("#2A2233")
const COLOR_TEXT := Color("#F3EEF7")
const COLOR_MUTED := Color("#A99BB8")
const COLOR_GOLD := Color("#E8B04B")
const COLOR_CRYSTAL := Color("#7FD3E8")
const COLOR_WARN := Color("#FF9B6A")

var _data: Dictionary = {}
var _state: Dictionary = {}
var _labels: Dictionary = {}
var _status: Label
var _atlas_rect: TextureRect
var _faction_buttons: Array = []
var _option_buttons: Array = []
var _rep_buttons: Array = []
var _base_input: LineEdit
var _pct_input: LineEdit


func _ready() -> void:
	_data = _load_json(DATA_PATH)
	if _data.is_empty():
		_show_fatal("缺少 res://data/market.json")
		return
	_state = _load_state()
	_build_ui()
	_refresh()


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _load_state() -> Dictionary:
	var saved = SaveSystem.data.get(SAVE_KEY, null)
	var st: Dictionary = MarketSystem.from_save(saved, _data)
	_data["use_reference"] = bool((saved as Dictionary).get("use_reference", false)) if saved is Dictionary else false
	return st


func _save() -> void:
	var blk: Dictionary = MarketSystem.to_save(_state)
	blk["use_reference"] = bool(_data.get("use_reference", false))
	SaveSystem.data[SAVE_KEY] = blk
	SaveSystem.save_game()


func _wallet() -> Dictionary:
	return {"gold": int(SaveSystem.data.get("gold", 0)),
		"kurestal": int(SaveSystem.data.get("kurestal", 0))}


func _write_wallet(w: Dictionary) -> void:
	SaveSystem.data["gold"] = int(w.get("gold", 0))
	SaveSystem.data["kurestal"] = int(w.get("kurestal", 0))


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = COLOR_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	root.add_child(head)
	var title := Label.new()
	title.text = "黑市 · BLACK MARKET"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", COLOR_GOLD)
	head.add_child(title)
	var wallet_label := Label.new()
	wallet_label.name = "WalletLabel"
	wallet_label.add_theme_font_size_override("font_size", 18)
	wallet_label.add_theme_color_override("font_color", COLOR_CRYSTAL)
	head.add_child(wallet_label)
	_labels["wallet"] = wallet_label

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	# ---- 左：素材 ----
	var left := _panel(body)
	left.custom_minimum_size = Vector2(360, 0)
	_atlas_rect = TextureRect.new()
	_atlas_rect.custom_minimum_size = Vector2(340, 340)
	_atlas_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_atlas_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var atlas_path: String = String(_data.get("atlas", ""))
	if atlas_path != "" and ResourceLoader.exists(atlas_path):
		_atlas_rect.texture = load(atlas_path)
	left.add_child(_atlas_rect)
	left.add_child(_caption("素材：%s（金币袋 / 水晶 / 双向箭头 / 橙=金鳞 紫=暗影 / 声望字样）" % atlas_path.get_file()))

	# ---- 中：控制 ----
	var mid := _panel(body)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(_caption("阵营（BlackMarketFaction）"))
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 8)
	mid.add_child(frow)
	for f: Dictionary in _data.get("factions", []):
		var b := Button.new()
		b.text = "%s %s" % [String(f.get("name", "")), String(f.get("name_zh", ""))]
		var col := Color.html(String(f.get("theme_color", "#FFFFFF")))
		b.add_theme_color_override("font_color", col)
		var fid: int = int(f.get("id", 0))
		b.pressed.connect(func() -> void: _on_faction(fid))
		frow.add_child(b)
		_faction_buttons.append({"button": b, "id": fid})

	mid.add_child(_caption("声望档（Reputation：-1 Null / 0 Neutral / 1 Friendly / 2 Respected / 3 Honoured）"))
	var rrow := HBoxContainer.new()
	rrow.add_theme_constant_override("separation", 6)
	mid.add_child(rrow)
	for rep: int in [-1, 0, 1, 2, 3]:
		var b2 := Button.new()
		var rv: int = rep
		b2.text = _rep_name(rv)
		b2.pressed.connect(func() -> void: _on_reputation(rv))
		rrow.add_child(b2)
		_rep_buttons.append({"button": b2, "value": rv})

	mid.add_child(_caption("交易方向（BlackMarketManager.TradeState）"))
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 8)
	mid.add_child(drow)
	for d: Dictionary in _data.get("directions", []):
		var b3 := Button.new()
		b3.text = String(d.get("label", ""))
		var did: int = int(d.get("id", 0))
		b3.pressed.connect(func() -> void: _on_direction(did))
		drow.add_child(b3)
		_option_buttons.append({"button": b3, "kind": "direction", "id": did})

	mid.add_child(_caption("数量档（trade_option 0..4，原版 5 档）"))
	var orow := HBoxContainer.new()
	orow.add_theme_constant_override("separation", 6)
	mid.add_child(orow)
	for i in MarketSystem.option_count(_data):
		var b4 := Button.new()
		b4.text = "%d 档" % (i + 1)
		var oi: int = i
		b4.pressed.connect(func() -> void: _on_option(oi))
		orow.add_child(b4)
		_option_buttons.append({"button": b4, "kind": "option", "id": i})

	# ---- 右：报价 ----
	var right := _panel(body)
	right.custom_minimum_size = Vector2(360, 0)
	for key in ["direction", "faction", "reputation", "bonus", "quote", "missing", "timing", "rule"]:
		var l := _line(right)
		_labels[key] = l

	# ---- 底部：公式自检 ----
	var calc_row := HBoxContainer.new()
	calc_row.add_theme_constant_override("separation", 8)
	root.add_child(calc_row)
	var calc_cap := Label.new()
	calc_cap.text = "公式自检（真值表已解出，可验 bonus 公式）：base"
	calc_cap.add_theme_font_size_override("font_size", 13)
	calc_cap.add_theme_color_override("font_color", COLOR_MUTED)
	calc_row.add_child(calc_cap)
	_base_input = LineEdit.new()
	_base_input.placeholder_text = "base"
	_base_input.custom_minimum_size = Vector2(110, 0)
	calc_row.add_child(_base_input)
	var pct_cap := Label.new()
	pct_cap.text = "pct"
	pct_cap.add_theme_font_size_override("font_size", 13)
	pct_cap.add_theme_color_override("font_color", COLOR_MUTED)
	calc_row.add_child(pct_cap)
	_pct_input = LineEdit.new()
	_pct_input.placeholder_text = "%"
	_pct_input.custom_minimum_size = Vector2(80, 0)
	calc_row.add_child(_pct_input)
	var calc_btn := Button.new()
	calc_btn.text = "算 bonus"
	calc_btn.pressed.connect(_on_formula_check)
	calc_row.add_child(calc_btn)

	# ---- 底部 ----
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	root.add_child(row)
	_add_button(row, "成交", _on_trade)
	_add_button(row, "切换参照表（Flash 版）", _on_toggle_reference)
	_add_button(row, "切换开放状态", _on_toggle_open)
	_add_button(row, "推进 7 天", _on_advance_week)
	_add_button(row, "返回主菜单", _on_back)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 15)
	_status.add_theme_color_override("font_color", COLOR_MUTED)
	root.add_child(_status)
	_status.text = "提示：汇率表 / iBasePercentage / 开放间隔 已解出（C# 字段初始化器 + 场景序列化，见 docs/market-frida.md）。"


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
		pad.add_theme_constant_override("margin_" + side, 14)
	panel.add_child(pad)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	pad.add_child(col)
	return col


func _caption(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", COLOR_MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _line(parent: Node) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", 16)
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


func _rep_name(rep: int) -> String:
	match rep:
		-1:
			return "Null"
		0:
			return "Neutral"
		1:
			return "Friendly"
		2:
			return "Respected"
		3:
			return "Honoured"
	return "?"


func _refresh() -> void:
	var w := _wallet()
	_labels["wallet"].text = "金币 %d   |   库雷斯塔 %d" % [int(w["gold"]), int(w["kurestal"])]

	for f in _faction_buttons:
		var b: Button = f["button"]
		var on: bool = int(f["id"]) == int(_state["faction"])
		b.modulate = Color.WHITE if on else Color(1, 1, 1, 0.55)
	for r in _rep_buttons:
		var b2: Button = r["button"]
		b2.modulate = Color.WHITE if int(r["value"]) == int(_state["reputation"]) else Color(1, 1, 1, 0.55)
	for o in _option_buttons:
		var b3: Button = o["button"]
		if String(o["kind"]) == "direction":
			b3.modulate = Color.WHITE if int(o["id"]) == int(_state["direction"]) else Color(1, 1, 1, 0.55)
		else:
			b3.modulate = Color.WHITE if int(o["id"]) == int(_state["selection"]) else Color(1, 1, 1, 0.55)

	var dir := MarketSystem.direction_of(_data, int(_state["direction"]))
	var fac := MarketSystem.faction_of(_data, int(_state["faction"]))
	_labels["direction"].text = "方向：%s（%s）" % [String(dir.get("label", "")), String(dir.get("trade_state", ""))]
	_labels["faction"].text = "阵营：%s %s" % [String(fac.get("name", "")), String(fac.get("name_zh", ""))]
	_labels["reputation"].text = "声望：%s（%d）" % [_rep_name(int(_state["reputation"])), int(_state["reputation"])]

	var side: String = "crystal" if int(_state["direction"]) == MarketSystem.DIR_MONEY_FOR_CRYSTAL else "gold"
	var bonus := MarketSystem.reputation_bonus(_data, int(_state["faction"]), int(_state["reputation"]), side)
	_labels["bonus"].text = "该方向 bonus（%s 侧）：%s" % [side, str(bonus.get("value", 0)) if bool(bonus["ok"]) else "缺表"]

	var q := MarketSystem.quote(_state, _data)
	if bool(q["ok"]):
		var src := "Flash 参照表" if String(q.get("source", "")) == "flash_reference" else "移动版真值表"
		_labels["quote"].text = "报价（%s）：付 %d %s → 得 %d %s%s" % [
			src, int(q["pay_amount"]), String(q["pay_currency"]),
			int(q["get_amount"]), String(q["get_currency"]),
			("（含 bonus +%d）" % int(q["extra"])) if int(q["extra"]) > 0 else ""]
		_labels["missing"].text = String(q.get("version_note", ""))
	else:
		_labels["quote"].text = "报价：不可用（缺少汇率表数据）"
		_labels["missing"].text = "缺失：%s —— %s" % [", ".join(q["missing"]),
			"真值表已解出（docs/market-frida.md）；此分支仅在数据缺失时出现"]

	var av := MarketSystem.availability(_data, int(SaveSystem.data.get("day", 1)), int(_state["last_open_day"]))
	_labels["timing"].text = "开放状态：%s（%s）" % [String(av["state"]), String(av["reason"])]
	_labels["rule"].text = "规则：bonus = floor(base × (iBasePercentage × bonusType) / 100)（反汇编 CalculateBonus）\n%s" % _reference_table_text()


func _set_status(text: String) -> void:
	_status.text = text


func _on_faction(id: int) -> void:
	_state["faction"] = id
	_save()
	_refresh()
	_set_status("切换到阵营 %s" % String(MarketSystem.faction_of(_data, id).get("name", "")))


func _on_reputation(value: int) -> void:
	_state["reputation"] = value
	_save()
	_refresh()
	_set_status("声望档设为 %s" % _rep_name(value))


func _on_direction(id: int) -> void:
	_state["direction"] = id
	_save()
	_refresh()
	_set_status("方向 → %s" % String(MarketSystem.direction_of(_data, id).get("label", "")))


func _on_option(index: int) -> void:
	_state["selection"] = index
	_save()
	_refresh()
	_set_status("选中第 %d 档（存档 bMSelection=%d）" % [index + 1, index])


func _on_trade() -> void:
	var w := _wallet()
	var r := MarketSystem.apply_trade(_state, _data, w)
	if not bool(r["ok"]):
		_set_status("无法成交：%s%s" % [String(r.get("reason", "")),
			("（缺 %s）" % str(r.get("missing", []))) if r.has("missing") else ""])
		return
	_state = r["state"]
	_write_wallet(r["wallet"])
	_save()
	_refresh()
	_set_status("成交：付 %d %s → 得 %d %s" % [int(r["paid"]), String(r["pay_currency"]),
		int(r["received"]), String(r["get_currency"])])


func _on_toggle_reference() -> void:
	_data["use_reference"] = not bool(_data.get("use_reference", false))
	_save()
	_refresh()
	_set_status("报价来源切换为：%s" % ("Flash 版参照表（2013，真值）" if bool(_data["use_reference"]) else "移动版真值表（C# 初始化器解出）"))


func _reference_table_text() -> String:
	var refs: Dictionary = _data.get("reference_tables", {}) as Dictionary
	var mfc: Dictionary = refs.get("money_for_crystal", {})
	var cfm: Dictionary = refs.get("crystal_for_money", {})
	if mfc.is_empty() or cfm.is_empty():
		return ""
	var lines: PackedStringArray = []
	lines.append("Flash 版参照（2013，§_-3A§/§_-Sj§.as + §_-Dk§.as）：")
	var pays: Array = mfc.get("pay", [])
	var gets: Array = mfc.get("get", [])
	var parts: PackedStringArray = []
	for i in mini(pays.size(), gets.size()):
		parts.append("%d金→%d水晶" % [int(pays[i]), int(gets[i])])
	lines.append("　金→水晶：" + "/".join(parts))
	var p2: Array = cfm.get("pay", [])
	var g2: Array = cfm.get("get", [])
	var parts2: PackedStringArray = []
	for i in mini(p2.size(), g2.size()):
		parts2.append("%d水晶→%d金" % [int(p2[i]), int(g2[i])])
	lines.append("　水晶→金：" + "/".join(parts2))
	return "\n".join(lines)


func _on_toggle_open() -> void:
	_state["open"] = not bool(_state.get("open", false))
	if bool(_state["open"]):
		_state["last_open_day"] = int(SaveSystem.data.get("day", 1))
	_save()
	_refresh()
	_set_status("黑市标记为 %s（原版开放由 TklEvent 驱动，这里是手工切换）" % ("开放" if bool(_state["open"]) else "关闭"))


func _on_advance_week() -> void:
	SaveSystem.data["day"] = int(SaveSystem.data.get("day", 1)) + 7
	SaveSystem.save_game()
	_refresh()
	_set_status("游戏内天数 → %d" % int(SaveSystem.data.get("day", 1)))


func _on_formula_check() -> void:
	var base_v := float(_base_input.text) if _base_input.text.is_valid_float() else 0.0
	var pct_v := float(_pct_input.text) if _pct_input.text.is_valid_float() else 0.0
	var side: String = "crystal" if int(_state["direction"]) == MarketSystem.DIR_MONEY_FOR_CRYSTAL else "gold"
	var bonus := MarketSystem.reputation_bonus(_data, int(_state["faction"]), int(_state["reputation"]), side)
	var r := MarketSystem.calculate_bonus(base_v, float(bonus.get("value", 0)), pct_v)
	_set_status("公式自检：floor(%.1f × (%.1f × %d) / 100) = %d —— 仅为公式演示，不是原版数值" % [
		base_v, pct_v, int(bonus.get("value", 0)), int(r["value"])])


func _on_back() -> void:
	GameState.goto_menu()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameState.goto_menu()
