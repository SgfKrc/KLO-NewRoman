class_name MarketSystem
extends RefCounted
## 黑市（Black Market）——纯逻辑层，不依赖场景，可单测。
##
## 数据来源（data/market.json 的 _meta 有完整出处）：
##   - dump.cs BlackMarketManager(4387) / BlackMarketController(4384) / BlackMarketFaction(4386)
##   - 反汇编 CalculateReputationBonus(0x4BA12C)：声望档 → 两向 bonus 的硬编码表（本文件不写死，从数据读）
##   - 反汇编 CalculateBonus(0x4BAA2C)：floor(value * (base_percentage * bonus_type) / 100)
##   - 反汇编 Initialization(0x4BA1B4)：5 档交易选项，bonus 表由 base 表派生
##   - save_schema bMSelection（黑市选择）
##
## 原版机制（有据）：**金 ↔ 库雷斯塔(Kurestal) 双向兑换**，不是物品商店。
## 每档交易有「付多少 / 得多少 / 额外 bonus」三个量（BlackMarketManager 的
## iTradeInValue / iReturnValue / iReturnBonus），声望只加 bonus；阵营决定哪一向
## 的 bonus 更肥（金鳞偏水晶、暗影偏金币）。
##
## 已解出的真值（data/market.json 的 _evidence 有完整证据链，confidence high）：
##   - base_money_for_crystal / base_crystal_for_money：C# 字段初始化器 → .ctor 的
##     RuntimeHelpers.InitializeArray → global-metadata.dat 的 FieldDefaultValues 表
##     （fieldIndex 21886/21887）→ fieldAndParameterDefaultValueData 里的 10 个 float。
##   - base_percentage（iBasePercentage）：.ctor 立即数 0x40A00000 = 5.0f。
##   - interval=28 / available_duration=14：BlackMarketController 是 public 字段，
##     场景序列化数据直读（两个实例一致）。
## 表的列语义（反汇编 GetTradeInRatio 确认）：row = 档位，col 0 = 支付量，col 1 = 得到量；
## bonus 加在得到量上（iReturnBonus），不改变支付量。
## 缺值时仍返回 ok=false + missing，界面照实显示「未导出」（不填假数字）。

const DEFAULT_OPTION_COUNT := 5
const SAVE_KEY := "market"

# 方向 id（对齐 dump.cs BlackMarketManager.TradeState）
const DIR_MONEY_FOR_CRYSTAL := 0   # 付金币 → 得库雷斯塔
const DIR_CRYSTAL_FOR_MONEY := 1   # 付库雷斯塔 → 得金币

# 阵营 id（对齐 dump.cs BlackMarketFaction）
const FACTION_GOLDEN_SCALE := 0
const FACTION_SHADOW_CORPS := 1

const REPUTATION_MIN := -1
const REPUTATION_MAX := 3


## 新状态。selection / direction / faction / reputation 都是可持久化的标量。
static func new_state(data: Dictionary = {}) -> Dictionary:
	var start_rep := 0
	var sr = data.get("start_reputation", null)
	if sr is Dictionary:
		start_rep = int((sr as Dictionary).get("value", 0))
	return {
		"selection": 0,                      # 交易选项下标 0..4（存档 bMSelection）
		"direction": DIR_MONEY_FOR_CRYSTAL,  # 当前方向（TradeState）
		"faction": FACTION_GOLDEN_SCALE,     # 当前黑市阵营
		"reputation": start_rep,             # 声望档（Reputation 枚举 -1..3）
		"open": false,                       # 本次是否开放（限时，见 timing）
		"last_open_day": -1,                 # 上次开启的游戏内天数（-1 = 从未）
		"trades": 0,                         # 累计成交次数（仅统计，不参与规则）
		"hansa_stations": [],
	}


static func option_count(data: Dictionary) -> int:
	return maxi(1, int(data.get("trade_option_count", DEFAULT_OPTION_COUNT)))


static func direction_ids(data: Dictionary) -> Array:
	var out: Array = []
	for d: Dictionary in data.get("directions", []):
		out.append(int(d.get("id", 0)))
	return out


static func direction_of(data: Dictionary, direction: int) -> Dictionary:
	for d: Dictionary in data.get("directions", []):
		if int(d.get("id", -1)) == direction:
			return d
	return {}


static func faction_of(data: Dictionary, faction: int) -> Dictionary:
	for f: Dictionary in data.get("factions", []):
		if int(f.get("id", -1)) == faction:
			return f
	return {}


## 声望 → 该阵营的 bonus 值。side = "gold" | "crystal"
## 反汇编 CalculateReputationBonus 的硬编码表在 data/market.json 里，代码只查表。
static func reputation_bonus(data: Dictionary, faction: int, reputation: int, side: String) -> Dictionary:
	var table: Dictionary = data.get("reputation_bonus", {}) as Dictionary
	var key: String = "golden_scale" if faction == FACTION_GOLDEN_SCALE else "shadow_corps"
	var bucket: Dictionary = {}
	if table.has(key):
		bucket = (table[key] as Dictionary).get(side, {})
	var rep: int = clampi(reputation, REPUTATION_MIN, REPUTATION_MAX)
	if not bucket.has(str(rep)):
		return {"ok": false, "value": 0, "reason": "reputation_bonus_missing",
			"detail": "%s.%s.%d" % [key, side, rep]}
	return {"ok": true, "value": int(bucket[str(rep)])}


## 反汇编 CalculateBonus：floor(value * (base_percentage * bonus_type) / 100)；乘积 <= 0 → 0。
static func calculate_bonus(value: float, bonus_type: float, base_percentage: float) -> Dictionary:
	if base_percentage <= 0.0 or bonus_type <= 0.0:
		# 原版 0x4BAA74 `fcmp s0,#0.0; b.le` → 返回 0（不区分 null/0）
		return {"ok": true, "value": 0}
	var raw: float = value * (base_percentage * bonus_type) / 100.0
	return {"ok": true, "value": int(floor(raw)), "raw": raw}


## 纯公式入口：给定 base 值算出「额外 bonus」。
## 界面在汇率表缺失时用用户的输入喂这里，只验证公式、不代表原版数值。
static func quote_with(base_value: float, bonus_type: float, base_percentage: float) -> Dictionary:
	var b := calculate_bonus(base_value, bonus_type, base_percentage)
	return {"ok": bool(b["ok"]), "base": base_value, "bonus": int(b.get("value", 0)),
		"total": base_value + float(b.get("value", 0))}


## 从数据表取某方向某档的 pay / get 两个量。
## 表格式：float[5][2]（row = 档位，col 0 = 支付量，col 1 = 得到量）。
## 表未导出（null）时 ok=false；一维旧表按「pay = get = 该值」兼容（只为旧测试/参照占位）。
static func base_value(data: Dictionary, direction: int, option: int) -> Dictionary:
	var tables: Dictionary = data.get("tables", {}) as Dictionary
	var tname: String = "base_money_for_crystal" if direction == DIR_MONEY_FOR_CRYSTAL else "base_crystal_for_money"
	var table = tables.get(tname, null)
	if table == null:
		return {"ok": false, "pay": 0.0, "get": 0.0, "reason": "table_missing", "table": tname}
	var idx: int = clampi(option, 0, option_count(data) - 1)
	if not (table is Array):
		return {"ok": false, "pay": 0.0, "get": 0.0, "reason": "table_not_array", "table": tname}
	var rows: Array = table
	if idx >= rows.size():
		return {"ok": false, "pay": 0.0, "get": 0.0, "reason": "option_out_of_range", "table": tname}
	var row = rows[idx]
	if row is Array:
		var cells: Array = row
		if cells.size() < 2:
			return {"ok": false, "pay": 0.0, "get": 0.0, "reason": "row_malformed", "table": tname, "row": idx}
		return {"ok": true, "pay": float(cells[0]), "get": float(cells[1]),
			"table": tname, "row": idx}
	# 一维旧表：只有一个量（旧占位语义，pay = get）
	return {"ok": true, "pay": float(row), "get": float(row), "table": tname, "row": idx, "legacy_1d": true}


## 报价：付多少 / 得多少 / 额外 bonus。
##
## 两条数据路径：
##   1) 移动版真值表（data.tables）：表是 float[5][2]，col 0 = 支付量、col 1 = 得到量；
##      bonus 加在得到量上（反汇编 GetTradeInRatio：iReturnValue=表[row,1]、iReturnBonus=bonus[row]）。
##   2) Flash 版参照表（data.reference_tables，真值）：需显式 data.use_reference = true，
##      返回 source = "flash_reference"；它是同游戏另一平台版本，界面必须标出来源。
static func quote(state: Dictionary, data: Dictionary) -> Dictionary:
	var option: int = clampi(int(state.get("selection", 0)), 0, option_count(data) - 1)
	var direction: int = int(state.get("direction", DIR_MONEY_FOR_CRYSTAL))
	var faction: int = int(state.get("faction", FACTION_GOLDEN_SCALE))
	var reputation: int = int(state.get("reputation", 0))
	var dir_info: Dictionary = direction_of(data, direction)

	# ---- Flash 版参照表（显式启用时优先） ----
	if bool(data.get("use_reference", false)):
		var ref := _reference_quote(data, direction, option, dir_info)
		if bool(ref["ok"]):
			ref["faction"] = faction
			ref["reputation"] = reputation
			return ref

	# ---- 移动版真值表 ----
	var missing: Array = []
	var base := base_value(data, direction, option)
	var pct = data.get("base_percentage", null)
	if not bool(base["ok"]):
		missing.append(String(base.get("reason", "table_missing")))
	if pct == null:
		missing.append("base_percentage")

	# 方向决定哪一侧的 bonus 生效（反汇编 Initialization 的交叉派生，见 data._note）
	var side: String = "crystal" if direction == DIR_MONEY_FOR_CRYSTAL else "gold"
	var bonus := reputation_bonus(data, faction, reputation, side)
	if not bool(bonus["ok"]):
		missing.append(String(bonus.get("reason", "reputation_bonus_missing")))

	var pay: float = float(base.get("pay", 0.0))
	var get_base: float = float(base.get("get", 0.0))
	var out := {
		"ok": missing.is_empty(),
		"source": "inspector_tables",
		"missing": missing,
		"direction": direction,
		"trade_state": String(dir_info.get("trade_state", "")),
		"pay_currency": String(dir_info.get("pay", "gold")),
		"get_currency": String(dir_info.get("get", "kurestal")),
		"faction": faction,
		"reputation": reputation,
		"option": option,
		"bonus_side": side,
		"bonus_type": int(bonus.get("value", 0)),
		"base": get_base,          # 得到量的 base（旧字段名保留，语义已按反汇编更正）
		"extra": 0,
		"pay_amount": pay,
		"get_amount": get_base,
		"total": pay,
	}
	if out["ok"]:
		# bonus 只加在得到量上：CalculateBonus(得到量, iBonus*)
		var calc := calculate_bonus(get_base, float(bonus["value"]), float(pct))
		out["extra"] = int(calc["value"])
		out["get_amount"] = get_base + float(out["extra"])
	return out


## Flash 版参照表的报价（真值，来源见 data.reference_tables._source）
static func _reference_quote(data: Dictionary, direction: int, option: int, dir_info: Dictionary) -> Dictionary:
	var refs: Dictionary = data.get("reference_tables", {}) as Dictionary
	var key: String = "money_for_crystal" if direction == DIR_MONEY_FOR_CRYSTAL else "crystal_for_money"
	var t = refs.get(key, null)
	if not (t is Dictionary):
		return {"ok": false, "missing": ["reference_table_missing"], "source": "flash_reference"}
	var t2: Dictionary = t
	var pays: Array = t2.get("pay", [])
	var gets: Array = t2.get("get", [])
	if option >= pays.size() or option >= gets.size():
		return {"ok": false, "missing": ["reference_option_out_of_range"], "source": "flash_reference"}
	return {
		"ok": true,
		"source": "flash_reference",
		"missing": [],
		"direction": direction,
		"trade_state": String(dir_info.get("trade_state", "")),
		"pay_currency": String(t2.get("pay_currency", dir_info.get("pay", "gold"))),
		"get_currency": String(t2.get("get_currency", dir_info.get("get", "kurestal"))),
		"option": option,
		"bonus_side": "",
		"bonus_type": 0,
		"extra": 0,
		"pay_amount": float(pays[option]),
		"get_amount": float(gets[option]),
		"total": float(pays[option]),
		"version_note": String(refs.get("_version_note_zh", "")),
	}


## 限时：原版由 TklEvent 驱动（BlackMarketController.OnStateChange / OnDayPassed）。
## 真值（场景序列化数据直读）：interval = 28（每 28 天一轮）、available_duration = 14（每轮开放 14 天）。
## 反汇编 OnDayPassed(0x4B86D4)：累计天数 >= interval → 取模归零 + SetState(Available)；
## Available 态下 duration 倒计时，<= 0 → SetState(Unavailable)。所以开放期 = last_open_day + [0, duration)，
## 关闭期 = [duration, interval)，再满 interval 天重新开放。缺值时返回 unknown（不假装能算）。
static func availability(data: Dictionary, day: int, last_open_day: int) -> Dictionary:
	var timing: Dictionary = data.get("timing", {}) as Dictionary
	var interval = timing.get("interval", null)
	if interval == null:
		return {"state": "unknown", "open": false, "reason": "interval_missing",
			"detail": "BlackMarketController.interval 未导出"}
	var need: int = maxi(1, int(interval))
	var duration = timing.get("available_duration", null)
	var dur: int = maxi(0, int(duration)) if duration != null else 0
	if last_open_day < 0:
		return {"state": "available", "open": true, "days_left": 0, "reason": "never_opened",
			"interval": need, "duration": dur}
	var passed: int = maxi(0, day - last_open_day)
	# 开放期内（从开启日算 duration 天）
	if dur > 0 and passed < dur:
		return {"state": "available", "open": true, "days_left": 0, "reason": "in_duration",
			"interval": need, "duration": dur}
	# 已满一个周期 → 重新开放
	if passed >= need:
		return {"state": "available", "open": true, "days_left": 0, "reason": "interval_passed",
			"interval": need, "duration": dur}
	return {"state": "unavailable", "open": false, "days_left": need - passed, "reason": "",
		"interval": need, "duration": dur}


## 成交：把 state 的选项应用到玩家钱包。wallet = {"gold": int, "kurestal": int}
## 缺表时拒绝成交（不填假数字）；支付/得到各取各的表（参照表模式）或 base+bonus（Inspector 模式）。
static func apply_trade(state: Dictionary, data: Dictionary, wallet: Dictionary, dlc: Dictionary = {}) -> Dictionary:
	var q := quote(state, data)
	if not bool(q["ok"]):
		return {"ok": false, "state": state, "wallet": wallet, "reason": "quote_incomplete", "missing": q["missing"]}
	var pay_amount: int = int(float(q.get("pay_amount", 0.0)))
	var get_amount: int = int(float(q.get("get_amount", 0.0)))
	if pay_amount <= 0 or get_amount <= 0:
		return {"ok": false, "state": state, "wallet": wallet, "reason": "zero_quote"}
	var s: Dictionary = state.duplicate(true)
	var w: Dictionary = wallet.duplicate(true)
	var pay: String = String(q["pay_currency"])
	var get: String = String(q["get_currency"])
	if int(w.get(pay, 0)) < pay_amount:
		return {"ok": false, "state": s, "wallet": w, "reason": "insufficient_" + pay, "need": pay_amount}
	w[pay] = int(w.get(pay, 0)) - pay_amount
	w[get] = int(w.get(get, 0)) + get_amount
	s["trades"] = int(s.get("trades", 0)) + 1
	var cities: Array = dlc.get("hansa", {}).get("city_list", [])
	var station := int(q.option)
	if station >= 0 and station < cities.size() and not s.get_or_add("hansa_stations", []).has(station):
		s.hansa_stations.append(station)
	return {"ok": true, "state": s, "wallet": w, "paid": pay_amount, "received": get_amount,
		"pay_currency": pay, "get_currency": get, "quote": q}


## 存档（对齐 save_schema：bMSelection 存交易所选档）
static func to_save(state: Dictionary) -> Dictionary:
	return {
		"selection": int(state.get("selection", 0)),
		"direction": int(state.get("direction", 0)),
		"faction": int(state.get("faction", 0)),
		"reputation": int(state.get("reputation", 0)),
		"last_open_day": int(state.get("last_open_day", -1)),
		"trades": int(state.get("trades", 0)),
		"hansa_stations": state.get("hansa_stations", []).duplicate(),
	}


static func from_save(saved, data: Dictionary = {}) -> Dictionary:
	var s: Dictionary = new_state(data)
	if not (saved is Dictionary):
		return s
	var d: Dictionary = saved
	s["selection"] = int(d.get("selection", d.get("bm_selection", 0)))
	s["direction"] = int(d.get("direction", 0))
	s["faction"] = int(d.get("faction", 0))
	s["reputation"] = clampi(int(d.get("reputation", 0)), REPUTATION_MIN, REPUTATION_MAX)
	s["last_open_day"] = int(d.get("last_open_day", -1))
	s["trades"] = int(d.get("trades", 0))
	var stations = d.get("hansa_stations", [])
	if stations is Array:
		for station in stations:
			if not (station is int or station is float) or int(station) != station:
				continue
			var index := int(station)
			if index >= 0 and index < option_count(data) and not s.hansa_stations.has(index):
				s.hansa_stations.append(index)
	return s


## 「原版兼容」键：bMSelection{slot} 是原版真实键名（save_schema misc.family）
static func legacy_selection_key(slot: int = 0) -> String:
	return "bMSelection%d" % slot
