extends SceneTree
## 黑市纯逻辑 headless 测试：
##   godot --headless --path <project> --script res://tests/test_market.gd
##
## 断言分两层：
##   1) 反汇编/存档能证明的规则（声望 bonus、CalculateBonus、存档键）；
##   2) **移动版真值表**（2026-12 解出）：base 汇率表来自 global-metadata.dat 的字段初始化数据，
##      iBasePercentage 来自 .ctor 立即数，interval/availableDuration 来自场景序列化数据。
##      证据链见 data/market.json._evidence 与 docs/market-frida.md。
## 缺表容错路径单独测（把表置 null → 必须拒绝成交，不填假数字）。

const MarketSystem := preload("res://scripts/systems/market_system.gd")

var data: Dictionary = {}


func _initialize() -> void:
	_run()


func _run() -> void:
	data = _load("res://data/market.json")
	assert(not data.is_empty(), "market.json 缺失")
	_test_data_shape()
	_test_reputation_bonus()
	_test_calculate_bonus()
	_test_quote_truth()
	_test_missing_tables()
	_test_trade_truth()
	_test_flash_reference_tables()
	_test_availability()
	_test_save_roundtrip()
	print("[TEST] market ALL PASS")
	await _scene_smoke()
	await _test_hansa()
	quit()


func _test_hansa() -> void:
	var save = root.get_node("SaveSystem")
	save.new_game(1)
	save.data.dlc_enabled = "magna_germania"
	save.data.quests = {"reputation": {"golden": {"tier": 0, "points": 1000}, "shadow": {"points": 450}}}
	save.data.market = {"trades": 50, "selection": 4}
	var packed = load("res://scenes/market.tscn")
	var market = packed.instantiate()
	root.add_child(market)
	await process_frame
	assert(market._state.hansa_stations.is_empty(), "历史成交次数无法推断商站")
	assert(market._options[0].text.contains("吕贝克"))
	assert(market._state.reputation == 3 and save.data.quests.reputation.golden.tier == 3)
	var quote := MarketSystem.quote(market._state, market._data)
	assert(quote.get_amount == 55 and quote.extra == 5)
	market._on_trade()
	assert(market._state.hansa_stations.is_empty(), "余额不足不能打通商站")
	market._on_faction(1)
	assert(market._state.reputation == 2)
	save.data.gold = 120000
	for index in [0, 0, 1, 2, 3]:
		market._on_option(index)
		market._on_trade()
	assert(market._state.hansa_stations.size() == 4)
	assert(not save.data.get("achievements_state", {}).get("M2", {}).get("is_achieved", false))
	market.queue_free()
	await process_frame
	assert(save.load_game(1))
	market = packed.instantiate()
	root.add_child(market)
	await process_frame
	assert(market._state.hansa_stations == [0, 1, 2, 3])
	market._on_direction(1)
	market._on_option(4)
	market._on_trade()
	assert(save.load_game(1))
	assert(save.data.achievements_state.M2.is_achieved and save.data.market.hansa_stations.size() == 5)
	var timestamp := String(save.data.achievements_state.M2.achieved_time)
	market._on_trade()
	assert(save.data.achievements_state.M2.count == 1 and save.data.achievements_state.M2.achieved_time == timestamp)
	market.queue_free()
	await process_frame
	print("[TEST] market migration, bonus and five distinct DLC stations PASS")


## 场景冒烟：实例化 res://scenes/market.tscn，验证 _ready 里的 UI 构建与数据读取不崩溃。
func _scene_smoke() -> void:
	var packed = load("res://scenes/market.tscn")
	assert(packed != null, "market.tscn 加载失败")
	var inst = packed.instantiate()
	assert(inst != null, "market.tscn 实例化失败")
	root.add_child(inst)
	await create_timer(1.0).timeout
	assert(inst.is_inside_tree(), "场景应立即进入场景树")
	# 交互链路：启用 Flash 参照表 → 选第 3 档 → 成交（参照表真值 7500 金 → 10 水晶）
	inst._on_toggle_reference()
	assert(bool(inst._data["use_reference"]), "切换后应启用参照表")
	inst._on_option(2)
	# --script 模式下 autoload 走 root.get_node（全局名在本脚本里不可见）
	var ss = root.get_node_or_null("SaveSystem")
	assert(ss != null, "autoload SaveSystem 应存在")
	ss.data["gold"] = 8000
	ss.data["kurestal"] = 0
	inst._on_trade()
	assert(inst._state.hansa_stations.is_empty() and not ss.data.get("achievements_state", {}).has("M2"))
	assert(int(ss.data["kurestal"]) == 10, "参照表第 3 档应得 10 水晶，实际 %d" % int(ss.data["kurestal"]))
	assert(int(ss.data["gold"]) == 500, "应花 7500 金，剩 500，实际 %d" % int(ss.data["gold"]))
	# 关掉参照表 → 走移动版真值表：金鳞 Honoured 第 3 档 = 付 11600 金得 10 水晶 + floor(10×10/100)=1 bonus
	inst._on_toggle_reference()
	assert(not bool(inst._data["use_reference"]), "再切一次应回到移动版真值表")
	inst._on_faction(MarketSystem.FACTION_GOLDEN_SCALE)
	inst._on_reputation(3)
	inst._on_option(2)
	var q = MarketSystem.quote(inst._state, inst._data)
	assert(bool(q["ok"]) and String(q["source"]) == "inspector_tables", "真值表应可报价")
	assert(int(q["pay_amount"]) == 11600 and int(q["get_amount"]) == 11,
		"移动版第 3 档应为 11600 金 → 11 水晶（10+1 bonus），实际 %s" % str([q["pay_amount"], q["get_amount"]]))
	inst.queue_free()
	await create_timer(0.1).timeout
	print("[TEST] market scene PASS")


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## 缺表容错：把两张表与百分比置 null，链路必须拒绝成交（不填假数字）。
func _strip_tables() -> Dictionary:
	var d: Dictionary = data.duplicate(true)
	d["base_percentage"] = null
	d["tables"]["base_money_for_crystal"] = null
	d["tables"]["base_crystal_for_money"] = null
	return d


func _test_data_shape() -> void:
	assert((data["factions"] as Array).size() == 2, "黑市应有 2 个阵营")
	assert(int(data["factions"][0]["id"]) == 0 and String(data["factions"][0]["name"]) == "GoldenScale")
	assert(int(data["factions"][1]["id"]) == 1 and String(data["factions"][1]["name"]) == "ShadowCorps")
	assert((data["directions"] as Array).size() == 2, "应有双向兑换")
	assert(String(data["directions"][0]["trade_state"]) == "MoneyForCrystal")
	assert(String(data["directions"][1]["trade_state"]) == "CrystalForMoney")
	assert(int(data["trade_option_count"]) == 5, "交易选项应为 5 档（反汇编循环 0..4）")
	# 真值：iBasePercentage（.ctor 立即数 0x40A00000）
	assert(float(data["base_percentage"]) == 5.0, "iBasePercentage 真值应为 5.0")
	# 真值：两张 base 表（metadata 字段初始化数据）
	var mfc: Array = data["tables"]["base_money_for_crystal"]
	var cfm: Array = data["tables"]["base_crystal_for_money"]
	assert(mfc.size() == 5 and cfm.size() == 5, "两张 base 表都应 5 档")
	assert(int(mfc[0][0]) == 1200 and int(mfc[0][1]) == 1, "金→水晶第 1 档 = 1200 金 → 1 水晶")
	assert(int(mfc[4][0]) == 55000 and int(mfc[4][1]) == 50, "金→水晶第 5 档 = 55000 金 → 50 水晶")
	assert(int(cfm[0][0]) == 2 and int(cfm[0][1]) == 1000, "水晶→金第 1 档 = 2 水晶 → 1000 金")
	assert(int(cfm[4][0]) == 30 and int(cfm[4][1]) == 20000, "水晶→金第 5 档 = 30 水晶 → 20000 金")
	# 真值：BlackMarketController 的 public 字段
	assert(int(data["timing"]["interval"]) == 28, "开放间隔真值应为 28 天")
	assert(int(data["timing"]["available_duration"]) == 14, "开放持续真值应为 14 天")
	print("[TEST] market data_shape ok (2 阵营 / 2 方向 / 5 档 / 真值表 1200:1…55000:50 / 28+14)")


func _test_reputation_bonus() -> void:
	# 反汇编 CalculateReputationBonus 的硬编码表
	var g3 := MarketSystem.reputation_bonus(data, MarketSystem.FACTION_GOLDEN_SCALE, 3, "crystal")
	assert(bool(g3["ok"]) and int(g3["value"]) == 2, "金鳞 Honoured 的水晶 bonus 应为 2")
	var g2 := MarketSystem.reputation_bonus(data, MarketSystem.FACTION_GOLDEN_SCALE, 2, "crystal")
	assert(int(g2["value"]) == 1, "金鳞 Respected 的水晶 bonus 应为 1")
	var g1 := MarketSystem.reputation_bonus(data, MarketSystem.FACTION_GOLDEN_SCALE, 1, "crystal")
	assert(int(g1["value"]) == 0, "金鳞 Friendly 的水晶 bonus 应为 0")
	var gm3 := MarketSystem.reputation_bonus(data, MarketSystem.FACTION_GOLDEN_SCALE, 3, "gold")
	assert(int(gm3["value"]) == 4, "金鳞 Honoured 的金币 bonus 应为 reputation+1 = 4")
	var gm0 := MarketSystem.reputation_bonus(data, MarketSystem.FACTION_GOLDEN_SCALE, 0, "gold")
	assert(int(gm0["value"]) == 1, "金鳞 Neutral 的金币 bonus 应为 1")
	var s3 := MarketSystem.reputation_bonus(data, MarketSystem.FACTION_SHADOW_CORPS, 3, "gold")
	assert(int(s3["value"]) == 2, "暗影 Honoured 的金币 bonus 应为 2")
	var sc3 := MarketSystem.reputation_bonus(data, MarketSystem.FACTION_SHADOW_CORPS, 3, "crystal")
	assert(int(sc3["value"]) == 4, "暗影 Honoured 的水晶 bonus 应为 reputation+1 = 4")
	var s2 := MarketSystem.reputation_bonus(data, MarketSystem.FACTION_SHADOW_CORPS, 2, "gold")
	assert(int(s2["value"]) == 1, "暗影 Respected 的金币 bonus 应为 1")
	print("[TEST] market reputation_bonus ok (金鳞偏水晶 / 暗影偏金币)")


func _test_calculate_bonus() -> void:
	# floor(value * (pct * bonus) / 100)
	var r := MarketSystem.calculate_bonus(100.0, 2.0, 20.0)
	assert(int(r["value"]) == 40, "100 * (20*2)/100 应为 40")
	var h := MarketSystem.calculate_bonus(37.0, 3.0, 20.0)
	assert(int(h["value"]) == 22, "37 * 60/100 = 22.2 → floor 22")
	var z := MarketSystem.calculate_bonus(100.0, 0.0, 20.0)
	assert(int(z["value"]) == 0, "bonus=0 时返回 0（原版 b.le 分支）")
	var n := MarketSystem.calculate_bonus(100.0, 2.0, 0.0)
	assert(int(n["value"]) == 0, "pct=0 时返回 0")
	# 真值锚点：iBasePercentage=5.0，金鳞 Honoured（iBonusCrystal=2）→ 得到 50 水晶的额外 5
	var truth := MarketSystem.calculate_bonus(50.0, 2.0, 5.0)
	assert(int(truth["value"]) == 5, "50 水晶 × (5.0×2)/100 = 5")
	var q := MarketSystem.quote_with(100.0, 2.0, 20.0)
	assert(int(q["bonus"]) == 40 and float(q["total"]) == 140.0)
	print("[TEST] market calculate_bonus ok (floor + 0 边界 + iBasePercentage=5.0 锚点)")


func _test_quote_truth() -> void:
	# 金鳞 Honoured 买水晶（付金币得水晶）：bonus 用 crystal 侧 = 2
	var st: Dictionary = MarketSystem.new_state(data)
	st["faction"] = MarketSystem.FACTION_GOLDEN_SCALE
	st["reputation"] = 3
	st["direction"] = MarketSystem.DIR_MONEY_FOR_CRYSTAL
	st["selection"] = 0
	var q := MarketSystem.quote(st, data)
	assert(bool(q["ok"]), "真值表应可报价，missing=%s" % str(q["missing"]))
	assert(String(q["source"]) == "inspector_tables")
	assert(int(q["pay_amount"]) == 1200 and int(q["get_amount"]) == 1, "第 1 档 1200 金 → 1 水晶（bonus floor(1×10/100)=0）")
	assert(int(q["bonus_type"]) == 2, "金鳞 Honoured 买水晶时 bonus_type=2")
	assert(int(q["extra"]) == 0, "第 1 档额外水晶应为 0")
	# 第 5 档：50 水晶 × (5×2)/100 = 5 额外
	st["selection"] = 4
	var q5 := MarketSystem.quote(st, data)
	assert(int(q5["pay_amount"]) == 55000 and int(q5["get_amount"]) == 55, "第 5 档 55000 金 → 55 水晶（含 +5 bonus）")
	assert(int(q5["extra"]) == 5, "第 5 档额外水晶应为 5")
	# 金鳞 Honoured 卖水晶（付水晶得金币）：bonus 用 gold 侧 = 4 → 1000 × 20% = 200
	st["direction"] = MarketSystem.DIR_CRYSTAL_FOR_MONEY
	st["selection"] = 0
	var q2 := MarketSystem.quote(st, data)
	assert(bool(q2["ok"]))
	assert(String(q2["pay_currency"]) == "kurestal" and String(q2["get_currency"]) == "gold")
	assert(int(q2["pay_amount"]) == 2 and int(q2["get_amount"]) == 1200, "第 1 档 2 水晶 → 1200 金（含 +200 bonus）")
	assert(int(q2["bonus_type"]) == 4, "金鳞 Honoured 卖水晶时 gold bonus = 4")
	assert(int(q2["extra"]) == 200, "1000 金 × (5×4)/100 = 200")
	# 暗影 Honoured 买水晶：crystal 侧 bonus = 4 → 50 × 20% = 10
	st["faction"] = MarketSystem.FACTION_SHADOW_CORPS
	st["direction"] = MarketSystem.DIR_MONEY_FOR_CRYSTAL
	st["selection"] = 4
	var q3 := MarketSystem.quote(st, data)
	assert(int(q3["bonus_type"]) == 4, "暗影 Honoured 买水晶时 crystal bonus = 4")
	assert(int(q3["extra"]) == 10 and int(q3["get_amount"]) == 60, "第 5 档应为 50+10=60 水晶")
	print("[TEST] market quote_truth ok (1200:1 / 55000:55 / 2:1200 / 暗影 50+10)")


func _test_missing_tables() -> void:
	# 缺表容错：表/百分比置 null → 必须拒绝，且 missing 指出原因
	var d := _strip_tables()
	var st: Dictionary = MarketSystem.new_state(d)
	var q := MarketSystem.quote(st, d)
	assert(not bool(q["ok"]), "缺表时报价必须不可用")
	assert((q["missing"] as Array).has("table_missing"), "missing 应指出缺表")
	assert((q["missing"] as Array).has("base_percentage"), "missing 应指出缺百分比")
	var trade := MarketSystem.apply_trade(st, d, {"gold": 1000, "kurestal": 0})
	assert(not bool(trade["ok"]), "缺表时不得成交（不填假数字）")
	assert(String(trade["reason"]) == "quote_incomplete")
	print("[TEST] market missing_tables ok (%s)" % str(q["missing"]))


func _test_trade_truth() -> void:
	var st: Dictionary = MarketSystem.new_state(data)
	st["faction"] = MarketSystem.FACTION_GOLDEN_SCALE
	st["reputation"] = 3
	st["direction"] = MarketSystem.DIR_MONEY_FOR_CRYSTAL
	st["selection"] = 0
	# 付 1200 金得 1 水晶
	var r := MarketSystem.apply_trade(st, data, {"gold": 2000, "kurestal": 0})
	assert(bool(r["ok"]), "钱包够时应成交")
	assert(int(r["wallet"]["gold"]) == 800 and int(r["wallet"]["kurestal"]) == 1,
		"付 1200 金得 1 水晶，实际 %s" % str(r["wallet"]))
	assert(int(r["state"]["trades"]) == 1)
	# 第 5 档带 bonus：付 55000 金得 55 水晶
	st["selection"] = 4
	var r2 := MarketSystem.apply_trade(st, data, {"gold": 60000, "kurestal": 0})
	assert(bool(r2["ok"]) and int(r2["wallet"]["gold"]) == 5000 and int(r2["wallet"]["kurestal"]) == 55,
		"付 55000 得 55，实际 %s" % str(r2["wallet"]))
	# 钱包不足
	var poor := MarketSystem.apply_trade(st, data, {"gold": 10, "kurestal": 0})
	assert(not bool(poor["ok"]) and String(poor["reason"]) == "insufficient_gold")
	# 反向：付 2 水晶得 1000+200=1200 金（金鳞 Honoured）
	st["direction"] = MarketSystem.DIR_CRYSTAL_FOR_MONEY
	st["selection"] = 0
	var r3 := MarketSystem.apply_trade(st, data, {"gold": 0, "kurestal": 10})
	assert(bool(r3["ok"]) and int(r3["wallet"]["gold"]) == 1200 and int(r3["wallet"]["kurestal"]) == 8,
		"付 2 水晶得 1200 金，实际 %s" % str(r3["wallet"]))
	print("[TEST] market trade_truth ok (1200:1 / 55000:55 / 2:1200)")


func _assert_ints(arr: Array, expect: Array, what: String) -> void:
	assert(arr.size() == expect.size(), "%s 档位数应为 %d" % [what, expect.size()])
	for i in expect.size():
		assert(int(arr[i]) == int(expect[i]), "%s 第 %d 档应为 %d，实际 %s" % [what, i + 1, expect[i], str(arr[i])])


func _test_flash_reference_tables() -> void:
	# Flash 版真值（raw/swf/scripts/§_-3A§/§_-Sj§.as + §_-Dk§.as）
	var ref: Dictionary = data["reference_tables"]
	_assert_ints(ref["money_for_crystal"]["pay"], [800, 3900, 7500, 14400, 34000], "金币换水晶花费")
	_assert_ints(ref["money_for_crystal"]["get"], [1, 5, 10, 20, 50], "金币换水晶所得")
	_assert_ints(ref["crystal_for_money"]["pay"], [2, 4, 9, 16, 30], "水晶换金币花费")
	_assert_ints(ref["crystal_for_money"]["get"], [1000, 2000, 5000, 10000, 20000], "水晶换金币所得")
	# 默认不启用 → 走移动版真值表（而不是参照表）
	var st: Dictionary = MarketSystem.new_state(data)
	var dq := MarketSystem.quote(st, data)
	assert(String(dq["source"]) == "inspector_tables", "默认应走移动版真值表")
	# 显式启用 → 报价为参照表真值
	var d2: Dictionary = data.duplicate(true)
	d2["use_reference"] = true
	st["selection"] = 2
	st["direction"] = MarketSystem.DIR_MONEY_FOR_CRYSTAL
	var q := MarketSystem.quote(st, d2)
	assert(bool(q["ok"]) and String(q["source"]) == "flash_reference")
	assert(int(q["pay_amount"]) == 7500 and int(q["get_amount"]) == 10, "第 3 档：7500 金 → 10 水晶")
	var r := MarketSystem.apply_trade(st, d2, {"gold": 8000, "kurestal": 0})
	assert(bool(r["ok"]))
	assert(int(r["wallet"]["gold"]) == 500 and int(r["wallet"]["kurestal"]) == 10)
	# 反方向：2 水晶 → 1000 金（第 1 档）
	st["selection"] = 0
	st["direction"] = MarketSystem.DIR_CRYSTAL_FOR_MONEY
	var q2 := MarketSystem.quote(st, d2)
	assert(int(q2["pay_amount"]) == 2 and int(q2["get_amount"]) == 1000)
	assert(String(q2["pay_currency"]) == "kurestal" and String(q2["get_currency"]) == "gold")
	print("[TEST] market flash_reference ok (真值 5 档双向兑换；默认走移动版真值表)")


func _test_availability() -> void:
	# 真值 interval=28 / available_duration=14（BlackMarketController 场景序列化数据）
	var a := MarketSystem.availability(data, 10, -1)
	assert(String(a["state"]) == "available" and String(a["reason"]) == "never_opened")
	assert(int(a["interval"]) == 28 and int(a["duration"]) == 14)
	# 开放期内：第 2 天仍在 14 天窗口
	var b := MarketSystem.availability(data, 12, 10)
	assert(bool(b["open"]) and String(b["reason"]) == "in_duration", "开启后 2 天应仍在开放期")
	# 关闭期：开启后 20 天（14 <= 20 < 28）→ 关闭，还差 8 天
	var c := MarketSystem.availability(data, 30, 10)
	assert(not bool(c["open"]) and int(c["days_left"]) == 8, "开启后 20 天应关闭且还差 8 天")
	# 满一个周期 → 重新开放
	var e := MarketSystem.availability(data, 40, 10)
	assert(bool(e["open"]) and String(e["reason"]) == "interval_passed", "满 28 天应重新开放")
	# 缺 interval → unknown（不假装能算）
	var d := data.duplicate(true)
	d["timing"]["interval"] = null
	var f := MarketSystem.availability(d, 10, -1)
	assert(String(f["state"]) == "unknown" and String(f["reason"]) == "interval_missing")
	print("[TEST] market availability ok (28 天周期 / 开放 14 天 / 缺值 unknown)")


func _test_save_roundtrip() -> void:
	var st: Dictionary = MarketSystem.new_state(data)
	st["selection"] = 3
	st["direction"] = 1
	st["faction"] = 1
	st["reputation"] = 2
	st["last_open_day"] = 42
	var saved := MarketSystem.to_save(st)
	var back := MarketSystem.from_save(saved, data)
	assert(int(back["selection"]) == 3 and int(back["direction"]) == 1)
	assert(int(back["faction"]) == 1 and int(back["reputation"]) == 2)
	assert(int(back["last_open_day"]) == 42)
	assert(String(MarketSystem.legacy_selection_key(0)) == "bMSelection0", "对齐存档键 bMSelection{slot}")
	assert(String(MarketSystem.legacy_selection_key(1)) == "bMSelection1")
	print("[TEST] market save_roundtrip ok (bMSelection 兼容键)")
