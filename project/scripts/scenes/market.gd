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
const QuestSystem := preload("res://scripts/systems/quest_system.gd")
const Achievements := preload("res://scripts/systems/achievement_system.gd")
const DATA_PATH := "res://data/market.json"
const SAVE_KEY := "market"

const UI := preload("res://scripts/ui/klo_ui.gd")

var _data: Dictionary = {}
var _dlc: Dictionary = {}
var _cities: Array = []
var _state: Dictionary = {}
var _status: Label
var _balance: Label
var _terms: Label
var _trade: Button
var _options: Array[Button] = []
var _directions: Array[Button] = []
var _factions: Array[Button] = []


func _ready() -> void:
	_data = _load_json(DATA_PATH)
	if _data.is_empty():
		UI.label(self, "暂时无法取得报价，按 Esc 返回", Vector2(40, 90), 800, 20)
		return
	_dlc = ContentDB.get_dlc()
	_cities = _dlc.get("hansa", {}).get("city_list", [])
	_state = _load_state()
	_sync_reputation()
	if _award_hansa():
		_save()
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
	UI.scene_bg(self, "quest_town")
	UI.dim(self, 0.55)
	UI.stage_lighting(self)
	var hint := "选择商会和兑换方向，报价已包含声望奖励。"
	if not _cities.is_empty():
		hint = "在五座自由市各成交一次，解锁「汉萨同盟之主」。两个兑换方向均可。"
	UI.header_bar(self, "黑市  ·  商旅兑换" if _cities.is_empty() else "黑市  ·  汉萨同盟", hint, Color("#59375e"))
	var frame := UI.panel(self, Rect2(156, 110, 968, 484))
	frame.add_theme_stylebox_override("panel", UI.surface(Color("#211831f5"), Color("#94714d"), 16))
	_balance = UI.label(frame, "", Vector2(32, 24), 904, 22, UI.GOLD_HI)
	UI.divider(frame, Vector2(32, 72), 904, UI.GOLD_HI, 0.4)
	for index in 2:
		var merchant: Dictionary = _dlc.get("hansa", {}).get("reputation_factions", {}).get(["GoldenScale", "ShadowCorps"][index], {})
		var label := String(merchant.get("name_zh", ["金鳞商会", "暗影军团"][index]))
		var faction := UI.button(frame, label, Rect2(32 + 210 * index, 94, 198, 46), "plain", 17)
		faction.pressed.connect(_on_faction.bind(index))
		_factions.append(faction)
		var direction := UI.button(frame, ["金币  →  水晶", "水晶  →  金币"][index], Rect2(560 + index * 194, 94, 182, 46), "plain", 17)
		direction.pressed.connect(_on_direction.bind(index))
		_directions.append(direction)
	for index in MarketSystem.option_count(_data):
		var option := UI.button(frame, "", Rect2(32 + index * 184, 168, 168, 136), "plain", 18)
		option.name = "Offer%d" % index
		option.pressed.connect(_on_option.bind(index))
		_options.append(option)
	_terms = UI.label(frame, "", Vector2(32, 330), 904, 17, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_trade = UI.royal_button(frame, "确认兑换", Rect2(304, 389, 360, 60), "primary", 21)
	_trade.name = "Trade"
	_trade.pressed.connect(_request_trade)
	_status = UI.status_bar(self, "", Rect2(40, 640, 928, 46))
	UI.royal_button(self, "返回王座厅", Rect2(994, 640, 246, 46), "ghost", 17).pressed.connect(GameState.goto_hub)


func _sync_reputation() -> void:
	var faction := "golden" if int(_state.faction) == 0 else "shadow"
	_state.reputation = GameState._quest_state().reputation[faction].tier


func _award_hansa() -> bool:
	if _cities.is_empty() or _state.hansa_stations.size() < _cities.size():
		return false
	var data := Achievements.apply_dlc_achievements(_load_json("res://data/achievements.json"), _dlc)
	var progress := Achievements.load_state(data, SaveSystem.data)
	var result := Achievements.on_event(progress, data, "hansa_master", {"stations": _state.hansa_stations.size()})
	if result.unlocked.is_empty():
		return false
	Achievements.save_state(result.state, SaveSystem.data)
	return true


func _availability() -> Dictionary:
	var day := int(SaveSystem.data.get("day", 1))
	var interval := maxi(1, int(_data.timing.interval))
	var start := maxi(1, int(_state.get("last_open_day", -1)))
	start += floori(maxi(0, day - start) / float(interval)) * interval
	return MarketSystem.availability(_data, day, start)


func _currency(key: String) -> String:
	return "金币" if key == "gold" else "水晶"


func _refresh() -> void:
	var wallet := _wallet()
	var schedule := _availability()
	_balance.text = "金币  %d      水晶  %d" % [wallet.gold, wallet.kurestal]
	if not _cities.is_empty():
		_balance.text += "　　　已通商  %d / %d" % [_state.hansa_stations.size(), _cities.size()]
	for index in 2:
		UI.style_button(_directions[index], "action" if index == int(_state.direction) else "plain", 17)
		UI.style_button(_factions[index], "action" if index == int(_state.faction) else "plain", 17)
	for index in _options.size():
		var offer := _state.duplicate()
		offer.selection = index
		var quote := MarketSystem.quote(offer, _data)
		var option := _options[index]
		option.disabled = not quote.ok
		option.text = "支付 %d %s\n↓\n获得 %d %s" % [quote.pay_amount, _currency(quote.pay_currency), quote.get_amount, _currency(quote.get_currency)]
		if index < _cities.size():
			var mark := " · 已通商" if _state.hansa_stations.has(index) else ""
			option.text = "%s%s\n%s" % [_cities[index], mark, option.text]
		UI.style_button(option, "action" if index == int(_state.selection) else "plain", 17)
	var selected := MarketSystem.quote(_state, _data)
	var have := int(wallet.get(selected.pay_currency, 0))
	var need := int(selected.pay_amount)
	var faction := "golden" if int(_state.faction) == 0 else "shadow"
	_terms.text = "%s声望  %s     ·     本次额外获得 %d %s" % [QuestSystem.faction_name(faction, _dlc),
		QuestSystem.TIER_NAMES[int(_state.reputation)], selected.extra, _currency(selected.get_currency)]
	_trade.disabled = not schedule.open or not selected.ok or have < need
	if not schedule.open:
		_status.text = "商队已离开，%d 天后重新开市。可在王座厅推进日程。" % schedule.days_left
	elif have < need:
		_status.text = UI.insufficient(need, have, _currency(selected.pay_currency))
	else:
		_status.text = "营业中  ·  兑换后将剩余 %d %s" % [have - need, _currency(selected.pay_currency)]


func _on_faction(id: int) -> void:
	_state.faction = id
	_sync_reputation()
	_refresh()


func _on_direction(id: int) -> void:
	_state.direction = id
	_refresh()


func _on_option(index: int) -> void:
	_state.selection = index
	_refresh()


func _request_trade() -> void:
	var quote := MarketSystem.quote(_state, _data)
	UI.confirm(self, "确认兑换", "支付 %d %s，获得 %d %s。" % [quote.pay_amount, _currency(quote.pay_currency),
		quote.get_amount, _currency(quote.get_currency)], "兑换", _on_trade)


func _on_trade() -> void:
	if not _availability().open:
		_refresh()
		return
	var result := MarketSystem.apply_trade(_state, _data, _wallet(), _dlc)
	if not result.ok:
		_refresh()
		return
	_state = result.state
	_write_wallet(result.wallet)
	var unlocked := _award_hansa()
	_save()
	_refresh()
	_status.text = "兑换成功  ·  已获得 %d %s" % [result.received, _currency(result.get_currency)]
	if unlocked:
		_status.text += "　成就解锁：汉萨同盟之主"


func _on_toggle_reference() -> void:
	_data.use_reference = not _data.use_reference
	_refresh()


func _on_reputation(value: int) -> void:
	_state.reputation = value
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		GameState.goto_hub()
