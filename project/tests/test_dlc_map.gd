extends SceneTree
## DLC-1《魔幻神罗》14 领地名称与产出覆写测试（docs/dlc-magna-germania.md §5.1）
##   godot --headless --path <project> --script res://tests/test_dlc_map.gd
##
## 覆盖：
##   1) JSON 结构：locations_override 恰 14 条，键与 locations.json 的 14 个领地 id 一一对应，
##      每条 {name_zh, name_en, display_name_zh}；中文短名 / 全名逐条照 §5.1（14 条全比对，不抽样）
##   2) 不编造数值：14 条都不带 yield（§5.1「产出与原版一致」），locations.json 的 yield 原值未变
##   3) 交叉引用：覆写槽位与 world_state.player_start_location_id / electors[*].capital_location_id 一致
##   4) 加载开关：DLC 关闭 → get_locations_override() 为空；DLC 开启 → 14 条生效
##   5) 场景显示：world_map 卡片 / siege 列表卡 + 弹窗大标题 / game_hub 顶栏封地标签
##   6) 数值零影响：围城开销 / 难度 / 天数 / 月收益在 DLC 开启前后逐字相同
##   7) 关闭不生效：原版 locations.json / siege.json 内容不被就地修改，场景逐字回落原版名

const SiegeSystem := preload("res://scripts/systems/siege_system.gd")

const DLC_PATH := "res://data/dlc_magna_germania.json"
const LOCATIONS_PATH := "res://data/locations.json"
const SIEGE_PATH := "res://data/siege.json"
const DLC_ID := "magna_germania"

## §5.1 14 领地重塑（键顺序 = locations.json 的 index 顺序）
##   [中文短名 name_zh, 中文全名 display_name_zh, 西文名 name_en]
const ORDER := [
	"village_01", "village_02", "village_03", "village_04", "village_05", "village_06",
	"town_01", "town_02", "town_03", "town_04",
	"city_01", "city_02", "city_03",
	"capital_01",
]
const EXPECT := {
	"village_01": ["海尔布隆", "海尔布隆骑士领", "Heilbronn"],
	"village_02": ["瓦尔特堡", "瓦尔特堡林村", "Wartburg"],
	"village_03": ["帕绍", "帕绍河谷", "Passau"],
	"village_04": ["沃尔姆斯", "沃尔姆斯教区", "Worms"],
	"village_05": ["库尔姆", "库尔姆边境村", "Kulm"],
	"village_06": ["康斯坦茨", "康斯坦茨湖镇", "Konstanz"],
	"town_01": ["纽伦堡", "纽伦堡自由市", "Nürnberg"],
	"town_02": ["奥格斯堡", "奥格斯堡自由市", "Augsburg"],
	"town_03": ["吕贝克", "吕贝克汉萨城", "Lübeck"],
	"town_04": ["海德堡", "海德堡选帝城", "Heidelberg"],
	"city_01": ["马尔堡", "马尔堡修会要塞", "Marburg"],
	"city_02": ["美因茨-医院棱堡", "美因茨-医院棱堡", "Mainz-Hospitaler-Bastion"],
	"city_03": ["柏林-科恩", "柏林-科恩要塞", "Berlin-Cölln"],
	"capital_01": ["慕尼黑-雷根斯堡", "慕尼黑-雷根斯堡双城", "München-Regensburg"],
}
## §5.1 括号里的定位（表单校验用：村 = 骑士领 / 林村 / 河谷 …）
const TYPES := {
	"village_01": "VILLAGE", "village_02": "VILLAGE", "village_03": "VILLAGE",
	"village_04": "VILLAGE", "village_05": "VILLAGE", "village_06": "VILLAGE",
	"town_01": "TOWN", "town_02": "TOWN", "town_03": "TOWN", "town_04": "TOWN",
	"city_01": "CITY", "city_02": "CITY", "city_03": "CITY",
	"capital_01": "CAPITAL",
}

var dlc: Dictionary = {}
var locations: Dictionary = {}
var siege: Dictionary = {}

var _fails: Array = []


func _initialize() -> void:
	dlc = _load(DLC_PATH)
	locations = _load(LOCATIONS_PATH)
	siege = _load(SIEGE_PATH)
	assert(not dlc.is_empty(), "DLC 数据文件缺失：%s" % DLC_PATH)
	assert(not locations.is_empty(), "locations.json 缺失")
	assert(not siege.is_empty(), "siege.json 缺失")
	_test_json_shape()
	_test_no_yield_override()
	_test_cross_refs()
	_run_async()


func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


# ══════════════════════════════════════════════════════════════
# 1) JSON 结构（14 条逐条比对 §5.1）
# ══════════════════════════════════════════════════════════════

func _test_json_shape() -> void:
	var lo = dlc.get("locations_override", null)
	assert(lo is Dictionary, "dlc.locations_override 段缺失")
	var ov: Dictionary = lo

	# 键：恰 14 个非说明键，顺序 = locations.json 的 index 顺序
	var ids: Array = []
	for key in ov.keys():
		if not String(key).begins_with("_"):
			ids.append(String(key))
	_eq(str(ids.size()), "14", "locations_override 应有 14 条领地覆写")
	_eq(str(ids), str(ORDER), "14 条键的顺序应与 locations.json 的 index 顺序一致")

	# 与 locations.json 的 14 个领地定义一一对应（不多不少）
	var loc_ids: Array = []
	for lib_key in locations.keys():
		if String(lib_key).begins_with("_"):
			continue
		var entry = locations[lib_key]
		if not (entry is Dictionary):
			continue
		if TYPES.has(String(lib_key)):
			loc_ids.append(String(lib_key))
	_eq(str(loc_ids.size()), "14", "locations.json 应有 14 个领地定义")
	for lid in ORDER:
		assert(loc_ids.has(lid), "locations.json 缺少领地 %s" % lid)

	for lid in ORDER:
		var e: Dictionary = ov[lid]
		var want: Array = EXPECT[lid]
		var tag := "locations_override.%s" % lid
		_eq(String(e.get("name_zh", "")), String(want[0]), "%s.name_zh" % lid)
		_eq(String(e.get("display_name_zh", "")), String(want[1]), "%s.display_name_zh" % lid)
		_eq(String(e.get("name_en", "")), String(want[2]), "%s.name_en" % lid)
		# 全名必须包含短名（复合领地 city_02 两者相同）
		assert(String(want[1]).contains(String(want[0])),
			"%s：全名应包含短名（%s vs %s）" % [tag, want[1], want[0]])
		# 西文名：拉丁字母 / 连字符，不得混入中日韩字符
		var en := String(want[2])
		assert(not _has_cjk(en), "%s.name_en 不应含中日韩字符：%s" % [tag, en])
		assert(not en.contains(" "), "%s.name_en 不应含空格：%s" % [tag, en])
		for i in en.length():
			var code := en.unicode_at(i)
			var ok := (code >= 65 and code <= 90) or (code >= 97 and code <= 122) \
				or code == 45 or code >= 0xC0  # A-Z / a-z / '-' / 拉丁变音字母
			assert(ok, "%s.name_en 出现意外字符 %s" % [tag, en[i]])
		# 类型必须与 locations.json 一致（覆写不改类型配额 6/4/3/1）
		_eq(String((locations[lid] as Dictionary).get("type", "")), String(TYPES[lid]),
			"%s 原版 type" % lid)
	print("[TEST] dlc_map json_shape ok (14 条覆写逐条照 §5.1)")


## §5.1 明示「产出与原版一致」→ 覆写段不得带 yield，原版 locations.json 也不得被改。
func _test_no_yield_override() -> void:
	var ov: Dictionary = dlc.get("locations_override", {})
	for lid in ORDER:
		assert(not (ov[lid] as Dictionary).has("yield"),
			"locations_override.%s 不应带 yield（§5.1 产出与原版一致 → 由 locations.json 提供）" % lid)
		assert(not (ov[lid] as Dictionary).has("base_price"),
			"locations_override.%s 不应带 base_price（围城费用公式不改）" % lid)
	# 原版 yield 真值未变：village_01 仍是实拍 400/2/1，village_02 仍是 "TODO"
	var hill: Dictionary = locations["village_01"]["yield"]
	_eq(str(int(hill["gold"])), "400", "village_01 月金（原版实拍）")
	_eq(str(int(hill["kurestal"])), "2", "village_01 月晶（原版实拍）")
	_eq(str(int(hill["training_point"])), "1", "village_01 月训练点（原版实拍）")
	_eq(str(locations["village_02"]["yield"]), "TODO", "village_02 yield 应仍是 TODO（未被覆写）")
	# 原版领地名未被就地修改
	_eq(String(locations["village_01"]["name"]), "Hilltown 乡", "原版 village_01.name 不应被改")
	_eq(String(locations["capital_01"]["name"]), "Caldemount", "原版 capital_01.name 不应被改")
	_eq(String((siege["siege_points"]["village_01"] as Dictionary)["name"]), "Hilltown 乡",
		"原版 siege.json 的领地名不应被改")
	print("[TEST] dlc_map no_yield_override ok (覆写无 yield；原版产出/名称未动)")


## 覆写槽位与 Overlay 其它段（玩家起点 / 七选帝侯首府）引用一致 —— 防止「名字对但挂错槽」。
func _test_cross_refs() -> void:
	var ws: Dictionary = dlc.get("world_state", {})
	_eq(String(ws.get("player_start_location_id", "")), "village_01", "world_state.player_start_location_id")
	var electors: Dictionary = dlc.get("electors", {})
	var expect_capital := {
		"bavaria": "capital_01",     # 慕尼黑-雷根斯堡双城
		"brandenburg": "city_03",    # 柏林-科恩要塞
		"mainz": "city_02",          # 美因茨-医院棱堡
		"palatinate": "town_04",     # 海德堡选帝城
	}
	for eid: String in expect_capital.keys():
		_eq(String((electors[eid] as Dictionary).get("capital_location_id", "")),
			String(expect_capital[eid]), "electors.%s.capital_location_id" % eid)
	print("[TEST] dlc_map cross_refs ok (起点 / 四席首府槽位与覆写一致)")


# ══════════════════════════════════════════════════════════════
# 2) 加载开关 + 3) 场景显示（异步，需 autoload）
# ══════════════════════════════════════════════════════════════

func _run_async() -> void:
	await process_frame
	await process_frame
	var ss = root.get_node_or_null("SaveSystem")
	var cdb = root.get_node_or_null("ContentDB")
	assert(ss != null, "SaveSystem autoload 缺失")
	assert(cdb != null, "ContentDB autoload 缺失")
	assert(cdb.has_method("get_locations_override"), "ContentDB 应有 get_locations_override()")
	# 场景读 ContentDB.locations（世界地图的名字/类型/价格），先装载原版数据
	cdb.load_all()

	_test_accessor_switch(ss, cdb)
	await _test_world_map(ss, cdb)
	await _test_siege(ss, cdb)
	await _test_hub(ss, cdb)

	if not _fails.is_empty():
		print("[TEST] dlc_map ui FAILED (%d)：%s" % [_fails.size(), str(_fails)])
		quit(1)
		return
	print("[TEST] dlc_map ALL PASS")
	quit()


func _test_accessor_switch(ss: Node, cdb: Node) -> void:
	ss.data = ss._default_data()

	# 关闭：缺键 / 空串 → 覆写表为空（调用方回落原版）
	ss.data.erase("dlc_enabled")
	assert(not cdb.load_dlc(), "缺 dlc_enabled 时不应启用")
	assert((cdb.get_locations_override() as Dictionary).is_empty(), "关闭时 get_locations_override() 应为空")
	ss.data["dlc_enabled"] = ""
	assert(not cdb.load_dlc(), "dlc_enabled 为空串时不应启用")
	assert((cdb.get_locations_override() as Dictionary).is_empty(), "空串时 get_locations_override() 应为空")

	# 开启：14 条生效，键与 §5.1 一致
	ss.data["dlc_enabled"] = DLC_ID
	assert(cdb.load_dlc(), "dlc_enabled=magna_germania 时应启用")
	var ov: Dictionary = cdb.get_locations_override()
	var ids: Array = []
	for key in ov.keys():
		if not String(key).begins_with("_"):
			ids.append(String(key))
	_eq(str(ids), str(ORDER), "生效视图的 14 条键与顺序")
	_eq(String((ov["village_01"] as Dictionary).get("display_name_zh", "")), "海尔布隆骑士领",
		"生效视图 village_01 全名")
	assert(not ov.has("_yield_override"), "覆写表不应派生 yield 段")
	print("[TEST] dlc_map accessor_switch ok (关→空 / 开→14 条)")


func _world_map_data(ss: Node) -> void:
	ss.data = ss._default_data()
	ss.data["gold"] = 5000


func _test_world_map(ss: Node, cdb: Node) -> void:
	_world_map_data(ss)

	# A. DLC 开启 → 卡片显示 §5.1 全名，tooltip 带短名 + 西文名
	ss.data["dlc_enabled"] = DLC_ID
	assert(cdb.load_dlc())
	var inst = await _spawn("res://scenes/world_map.tscn")
	var card = inst.find_child("Card_village_01", true, false)
	_uc(card is Button, "世界地图应有 Card_village_01 卡片")
	if card is Button:
		_has((card as Button).text, "海尔布隆骑士领", "DLC 开启时世界地图卡片应显示全名")
		_has((card as Button).tooltip_text, "海尔布隆", "tooltip 应含短名")
		_has((card as Button).tooltip_text, "Heilbronn", "tooltip 应含西文名")
		_has((card as Button).text, "100 Gold", "价格仍取原版 base_price")
	var cap = inst.find_child("Card_capital_01", true, false)
	if cap is Button:
		_has((cap as Button).text, "慕尼黑-雷根斯堡双城", "首都卡片应显示 §5.1 全名")
		_has((cap as Button).text, "1500 Gold", "首都价格仍是 1500")
	inst.queue_free()
	await create_timer(0.15).timeout

	# B. DLC 关闭 → 逐字回落原版
	ss.data["dlc_enabled"] = ""
	assert(not cdb.load_dlc())
	inst = await _spawn("res://scenes/world_map.tscn")
	card = inst.find_child("Card_village_01", true, false)
	if card is Button:
		_has((card as Button).text, "Hilltown 乡", "DLC 关闭时卡片应显示原版名")
		_eq((card as Button).tooltip_text, "", "DLC 关闭时 tooltip 应与旧版一致（空）")
	cap = inst.find_child("Card_capital_01", true, false)
	if cap is Button:
		_has((cap as Button).text, "Caldemount", "DLC 关闭时首都卡片应显示原版名")
	inst.queue_free()
	await create_timer(0.15).timeout
	print("[TEST] dlc_map world_map ok (开→海尔布隆骑士领/慕尼黑双城, 关→Hilltown/Caldemount)")


func _siege_data(ss: Node) -> void:
	var pts := {}
	for pid: String in (siege["siege_points"] as Dictionary).keys():
		pts[pid] = {"state": "UNAVAILABLE", "siege_started_day": -1, "siege_end_day": -1,
			"captured": false, "last_result": ""}
	pts["village_01"]["state"] = "AVAILABLE"
	ss.data = {"gold": 2800, "kurestal": 131, "day": 3, "_slot": 0,
		"units": {"knight": {"tier": 1, "level": 1}}, "siege_points": pts}


func _test_siege(ss: Node, cdb: Node) -> void:
	_siege_data(ss)

	# A. DLC 开启：列表卡 = 全名；弹窗大标题 = 西文名大写（沿用原版纯西文大写形态）
	ss.data["dlc_enabled"] = DLC_ID
	assert(cdb.load_dlc())
	var inst = await _spawn("res://scenes/siege.tscn")
	_uc(_card_child_text(inst, "Card_village_01", "NameLabel") == "海尔布隆骑士领",
		"围城列表卡应显示 §5.1 全名，实际 %s" % _card_child_text(inst, "Card_village_01", "NameLabel"))
	_uc(_card_child_text(inst, "Card_capital_01", "NameLabel") == "慕尼黑-雷根斯堡双城",
		"首都列表卡应显示双城全名，实际 %s" % _card_child_text(inst, "Card_capital_01", "NameLabel"))
	# 自动弹出的就是 village_01（唯一 AVAILABLE）
	_eq(_text_of(inst, "DlgName"), "HEILBRONN", "DLC 开启时弹窗大标题应为西文名大写")
	# 数值零影响：开销 / 天数 / 月收益与 DLC 关闭时逐字相同
	var cost_dlc := _text_of(inst, "DlgCost")
	var days_dlc := _text_of(inst, "DlgDays")
	var ygold_dlc := _text_of(inst, "DlgYieldGold")
	_uc(cost_dlc == "-210", "围城开销应仍为 -210（150+... 原值），实际 %s" % cost_dlc)
	inst.queue_free()
	await create_timer(0.15).timeout

	# B. DLC 关闭：卡片 / 弹窗逐字回落原版
	ss.data["dlc_enabled"] = ""
	assert(not cdb.load_dlc())
	inst = await _spawn("res://scenes/siege.tscn")
	_uc(_card_child_text(inst, "Card_village_01", "NameLabel") == "Hilltown 乡",
		"关闭时列表卡应为原版名，实际 %s" % _card_child_text(inst, "Card_village_01", "NameLabel"))
	_eq(_text_of(inst, "DlgName"), "HILLTOWN", "关闭时弹窗大标题应为原版 HILLTOWN")
	_eq(_text_of(inst, "DlgCost"), cost_dlc, "DLC 开关不应影响围城开销")
	_eq(_text_of(inst, "DlgDays"), days_dlc, "DLC 开关不应影响需要时间")
	_eq(_text_of(inst, "DlgYieldGold"), ygold_dlc, "DLC 开关不应影响月收益")
	inst.queue_free()
	await create_timer(0.15).timeout
	print("[TEST] dlc_map siege ok (开→海尔布隆骑士领/HEILBRONN, 关→Hilltown 乡/HILLTOWN, 数值不变)")


func _test_hub(ss: Node, cdb: Node) -> void:
	ss.data = ss._default_data()
	ss.data["gold"] = 2850
	ss.data["day"] = 4
	ss.data["units"] = {"knight": {"unit_id": "knight", "level": 1, "tier": 1}}

	# A. DLC 开启 → 顶栏出现「封地 海尔布隆骑士领」
	ss.data["dlc_enabled"] = DLC_ID
	assert(cdb.load_dlc())
	var inst = await _spawn_hub()
	var home = inst.find_child("HomeTerritory", true, false)
	_uc(home is Label, "DLC 开启时顶栏应有封地标签 HomeTerritory")
	if home is Label:
		_has((home as Label).text, "海尔布隆骑士领", "封地标签应显示 §5.1 全名")
		_has((home as Label).text, "封地", "封地标签应有「封地」前缀")
	inst.queue_free()
	await create_timer(0.15).timeout

	# B. DLC 关闭 → 不建任何节点（原版顶栏结构与文案逐字不变）
	ss.data["dlc_enabled"] = ""
	assert(not cdb.load_dlc())
	inst = await _spawn_hub()
	_uc(inst.find_child("HomeTerritory", true, false) == null,
		"DLC 关闭时不应有封地标签（原版顶栏不变）")
	var date: Label = inst.find_child("DateLabel", true, false)
	_uc(date != null and date.text.contains("年"), "关闭时原版日期标签应仍在")
	inst.queue_free()
	await create_timer(0.15).timeout
	print("[TEST] dlc_map hub ok (开→封地 海尔布隆骑士领, 关→无标签)")


# ══════════════════════════════════════════════════════════════
# 工具
# ══════════════════════════════════════════════════════════════

func _spawn(path: String) -> Node:
	var packed = load(path)
	assert(packed != null, "%s 加载失败" % path)
	var inst = packed.instantiate()
	root.add_child(inst)
	await create_timer(0.3).timeout
	return inst


## Lobby 会连 BGM 与更多系统面板，等久一点（与 test_hub 一致）
func _spawn_hub() -> Node:
	var inst = await _spawn("res://scenes/game_hub.tscn")
	await create_timer(0.3).timeout
	return inst


func _text_of(inst: Node, node_name: String) -> String:
	var n = inst.find_child(node_name, true, false)
	return (n as Label).text if n is Label else "<missing %s>" % node_name


func _card_child_text(inst: Node, card_name: String, child_name: String) -> String:
	var card = inst.find_child(card_name, true, false)
	if card == null:
		return "<missing %s>" % card_name
	var n = card.find_child(child_name, true, false)
	return (n as Label).text if n is Label else "<missing %s>" % child_name


func _eq(got: String, want: String, what: String) -> void:
	_uc(got == want, "%s：期望 %s，实际 %s" % [what, want, got])


func _has(got: String, want: String, what: String) -> void:
	_uc(got.contains(want), "%s：期望含 %s，实际 %s" % [what, want, got])


func _uc(cond: bool, msg: String) -> void:
	if cond:
		return
	_fails.append(msg)
	push_error("[TEST][FAIL] %s" % msg)


func _has_cjk(s: String) -> bool:
	for i in s.length():
		var code := s.unicode_at(i)
		if code >= 0x2E80 and code <= 0x9FFF:
			return true
	return false
