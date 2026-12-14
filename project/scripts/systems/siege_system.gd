class_name SiegeSystem
extends RefCounted
## 围城系统
##
## 数据来源：
##   - data/siege.json（14 领地：enemy[数量/阵型/总战力]、difficulty、required_days、base_price）
##   - data/siege.json cost_formula：siege_cost = Σ(tier*10 + level^2*100) + price_table[siege_type]
##     （SWF §_-6R§.siegeCost 反编译，locations.json siege_cost_formula 记录，high）
##   - dump.cs：SiegeManager(siegeInterval/normal+enemy 列表)、SiegeDataPrototype(difficulty/
##     siegeCost/timeRequired/reward/isSieged)、TklEvent.EventState(UNAVAILABLE/AVAILABLE/IDLE/SIEGE/SIEGED)
##   - save_schema：TKLEventsManagerSave = 「领地英文名,STATE,int,int,int;」13 条
##
## 状态机（对齐 TklEvent.EventState）：
##   UNAVAILABLE → AVAILABLE →（start_siege）→ SIEGE →（resolve）→ SIEGED（攻下）/ AVAILABLE（失败）
##   IDLE = 本月无事件的空闲态

const Achievements := preload("res://scripts/systems/achievement_system.gd")
const Dlc := preload("res://scripts/systems/dlc_system.gd")

const STATE_UNAVAILABLE := "UNAVAILABLE"
const STATE_AVAILABLE := "AVAILABLE"
const STATE_IDLE := "IDLE"
const STATE_SIEGE := "SIEGE"
const STATE_SIEGED := "SIEGED"

const PER_UNIT_BASE := 10      # tier * 10
const PER_LEVEL_SQUARE := 100  # level^2 * 100

const BASE_YIELDS := {
	"VILLAGE": {"gold": 400, "kurestal": 2, "training_point": 1},
	"TOWN": {"gold": 500, "kurestal": 3, "training_point": 1},
	"CITY": {"gold": 800, "kurestal": 6, "training_point": 2},
	"CAPITAL": {"gold": 1000, "kurestal": 10, "training_point": 3},
}
static var _locations: Dictionary = {}
static var _achievement_tables: Dictionary = {}


static func locations_data() -> Dictionary:
	if _locations.is_empty():
		_locations = _read_table("res://data/locations.json")
	return _locations


static func _read_table(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


static func achievement_table(save: Dictionary) -> Dictionary:
	if not _achievement_tables.has("base"):
		_achievement_tables["base"] = _read_table("res://data/achievements.json")
	if save.get("dlc_enabled", "") != Dlc.DLC_ID:
		return _achievement_tables.base
	if not _achievement_tables.has("dlc"):
		_achievement_tables["dlc"] = Achievements.apply_dlc_achievements(_achievement_tables.base,
			_read_table("res://data/dlc_magna_germania.json"))
	return _achievement_tables.dlc


static func achievement_state(save: Dictionary, data: Dictionary) -> Dictionary:
	var state := Achievements.load_state(data, save)
	var legacy = save.get("achievements")
	if legacy is Dictionary and not save.has(Achievements.SAVE_KEY):
		for code in legacy:
			if state.has(code) and legacy[code] is bool and legacy[code]:
				state[code].is_achieved = true
				state[code].count = state[code].goal
	return state


static func capture_achievements(save: Dictionary, territory: Dictionary) -> String:
	var data := achievement_table(save)
	var state := achievement_state(save, data)
	var result := Achievements.on_event(state, data, "city_captured", {
		"total": territory.liberated, "all": territory.liberated == territory.total})
	if result.advanced.is_empty():
		return ""
	Achievements.save_state(result.state, save)
	var names := PackedStringArray()
	for code in result.unlocked:
		names.append(Achievements.display_name(data.achievements[code]))
	return "　成就解锁：%s" % "、".join(names) if not names.is_empty() else ""


static func defense_target(save: Dictionary, data: Dictionary) -> String:
	var month := floori((int(save.get("day", 1)) - 1) / 28.0)
	if int(save.get("defense_month", -1)) >= month:
		return ""
	var owned := []
	for id in data.get("siege_points", {}):
		if save.get("locations", {}).get(id, {}).get("liberated", false) or save.get("siege_points", {}).get(id, {}).get("captured", false):
			owned.append(id)
	return "" if owned.is_empty() else String(owned[month % owned.size()])


static func resolve_defense(save: Dictionary, data: Dictionary, id: String, won: bool) -> Dictionary:
	if id.is_empty() or id != defense_target(save, data):
		return {"note": "本次防守已结束。"}
	save.defense_month = floori((int(save.get("day", 1)) - 1) / 28.0)
	if not won:
		return {"note": "本次防守失败，领地仍然保留，下月可以再战。"}
	var definitions := achievement_table(save)
	var result := Achievements.on_event(achievement_state(save, definitions), definitions, "city_defended")
	Achievements.save_state(result.state, save)
	var names := PackedStringArray()
	for code in result.unlocked:
		names.append(Achievements.display_name(definitions.achievements[code]))
	return {"note": "防守成功！" + ("下月可再次应战。" if names.is_empty() else "解锁成就「%s」" % "、".join(names))}


static func tension_hint(location: Dictionary, save: Dictionary, dlc: Dictionary) -> String:
	if dlc.is_empty():
		return ""
	var preview := Dlc.record_territory_captured(save.duplicate(), String(location.get("bloc", "")), dlc)
	return "　解放后张力 %+d" % int(preview.applied) if preview.ok else "　张力不变"


## 单个围城点的运行时状态
static func new_point_state() -> Dictionary:
	return {
		"state": STATE_UNAVAILABLE,
		"siege_started_day": -1,
		"siege_end_day": -1,
		"captured": false,
		"last_result": "",
	}


## 攻城费用：Σ(tier*10 + level^2*100) + price_table[siege_type]
## units: [{tier:int, level:int}, ...]；siege_type_id: 0..3
static func siege_cost(units: Array, siege_type_id: int, data: Dictionary, multiplier: float = 1.0) -> int:
	var formula: Dictionary = data.get("cost_formula", {})
	var price_table: Array = formula.get("price_table", [])
	var base: int = 0
	if siege_type_id >= 0 and siege_type_id < price_table.size():
		base = int(price_table[siege_type_id])
	var total: int = base
	for u: Dictionary in units:
		var tier: int = maxi(0, int(u.get("tier", 0)))
		var level: int = maxi(0, int(u.get("level", 0)))
		total += tier * PER_UNIT_BASE + level * level * PER_LEVEL_SQUARE
	return roundi(total * multiplier)


static func point_of(point_id: String, data: Dictionary) -> Dictionary:
	return (data.get("siege_points", {}) as Dictionary).get(point_id, {})


## 领地可否开始围城 —— 门槛全部来自原版，不再有自造启发式。
##
## 原版证据（high）：
##  - `TklEvent.EventState`：`UNAVAILABLE(未开放) / AVAILABLE(可围城) / IDLE(本月无事件) / SIEGE(围攻中) / SIEGED(已占领)`。
##    只有 **AVAILABLE** 能开工（`TklEventData.state` 是唯一开关，见 dump.cs TklEvent/TklEventData）。
##  - `SiegeDataPrototype.siegeCost`：费用门槛（gold >= siege_cost）；费用公式见 data/siege.json.cost_formula。
##  - **原版没有「玩家战力 ≥ 敌方战力 × k」这种解锁门槛**：`TklEventData.enemySiegeAverageStats` 与
##    `SiegeDataPrototype.difficulty` 是战斗/展示用的敌军强度，不参与解锁判定。
##    旧实现里的 `total_stats * 0.8` 是自造启发式，本轮删除。
##  - 领地何时变 AVAILABLE 由 `TklEventsManager.OnMonthPassed` 的月度事件决定（开放数量/概率未导出 → null）。
##
## gold < 0 表示调用方不检查费用（只做状态判定）。
static func can_siege(point_id: String, state: Dictionary, data: Dictionary, gold: int = -1,
		units: Array = [], cost_multiplier: float = 1.0) -> Dictionary:
	var p: Dictionary = point_of(point_id, data)
	if p.is_empty():
		return {"ok": false, "reason": "unknown_point", "gate_source": "TklEvent.EventState"}
	var st := String(state.get("state", STATE_UNAVAILABLE))
	if st == STATE_SIEGED or bool(state.get("captured", false)):
		return {"ok": false, "reason": "already_captured", "gate_source": "TklEvent.EventState"}
	if st == STATE_SIEGE:
		return {"ok": false, "reason": "siege_in_progress", "gate_source": "TklEvent.EventState"}
	if st != STATE_AVAILABLE:
		# UNAVAILABLE / IDLE 都要等月度事件把它置为 AVAILABLE
		return {
			"ok": false, "reason": "not_available",
			"state": st,
			"gate_source": "TklEvent.EventState",
			"gate_note": "等待 TklEventsManager 月度事件开放（UNAVAILABLE=未开放 / IDLE=本月无事件）",
			"open_count_missing": true,
		}
	var cost := siege_cost(units, int(p.get("siege_type_id", 0)), data, cost_multiplier)
	if gold >= 0 and gold < cost:
		return {"ok": false, "reason": "no_gold", "cost": cost,
			"required_gold": cost, "gate_source": "SiegeDataPrototype.siegeCost"}
	var enemy: Dictionary = p.get("enemy", {})
	return {
		"ok": true,
		"reason": "",
		"cost": cost,
		"gate_source": "TklEvent.EventState",
		# 原版没有战力解锁门槛 → 显式 null，不编造数值
		"required_stats": null,
		"required_stats_missing": true,
		"enemy_stats": int(enemy.get("total_stats", 0)),
		"enemy_stats_role": "战斗强度（TklEventData.enemySiegeAverageStats），不是解锁门槛",
	}


## 月度事件：把一部分领地的 TklEvent 置为 AVAILABLE（原版 TklEventsManager.OnMonthPassed）。
## 开放数量/概率材料未导出 → count 必须由调用方给出；rng 决定具体哪几处。
## 返回 {state_points, opened:[point_id], count}
static func open_monthly_events(points: Dictionary, data: Dictionary, count: int,
		rng: RandomNumberGenerator = null) -> Dictionary:
	var out := points.duplicate(true)
	var candidates: Array = []
	for pid: String in out.keys():
		var st := String((out[pid] as Dictionary).get("state", STATE_UNAVAILABLE))
		if st == STATE_UNAVAILABLE or st == STATE_IDLE:
			candidates.append(pid)
	var opened: Array = []
	var guard := 0
	while opened.size() < count and not candidates.is_empty() and guard < 4096:
		guard += 1
		var idx := 0
		if rng == null:
			idx = randi_range(0, candidates.size() - 1)
		else:
			idx = rng.randi_range(0, candidates.size() - 1)
		var pid: String = candidates[idx]
		candidates.remove_at(idx)
		out[pid]["state"] = STATE_AVAILABLE
		opened.append(pid)
	return {"points": out, "opened": opened, "count": opened.size(),
		"open_count_missing": true}


## 开始围城：进入 SIEGE，返回 {ok, state, cost, end_day}
##
## `strict` 决定门槛口径（默认 false，保持旧的脚本化调用契约）：
##   - strict=true  → 走 can_siege 全门槛：TklEvent 必须 AVAILABLE + 金币够（**界面用这个**）
##   - strict=false → 只拒绝「已占领 / 围攻中」；UNAVAILABLE/IDLE 也允许开工，
##                    供脚本化/测试直接验证结算契约（开放时机由调用方负责）
## gold < 0 表示不检查金币。
static func start_siege(point_id: String, state: Dictionary, data: Dictionary, day: int,
		units: Array, gold: int = -1, strict: bool = false, cost_multiplier: float = 1.0) -> Dictionary:
	var p: Dictionary = point_of(point_id, data)
	if p.is_empty():
		return {"ok": false, "state": state.duplicate(true), "reason": "unknown_point"}
	var st := String(state.get("state", STATE_UNAVAILABLE))
	if st == STATE_SIEGED or bool(state.get("captured", false)):
		return {"ok": false, "state": state.duplicate(true), "reason": "already_captured"}
	if st == STATE_SIEGE:
		return {"ok": false, "state": state.duplicate(true), "reason": "siege_in_progress"}
	var cost: int
	if strict:
		var check := can_siege(point_id, state, data, gold, units, cost_multiplier)
		if not bool(check.get("ok", false)):
			return {"ok": false, "state": state.duplicate(true), "reason": check.get("reason", ""),
				"required_gold": check.get("required_gold", null)}
		cost = int(check["cost"])
	else:
		cost = siege_cost(units, int(p.get("siege_type_id", 0)), data, cost_multiplier)
	var s: Dictionary = state.duplicate(true)
	s["state"] = STATE_SIEGE
	s["siege_started_day"] = day
	s["siege_end_day"] = day + int(p.get("required_days", 0))
	s["cost"] = cost
	return {"ok": true, "state": s, "cost": cost, "end_day": int(s["siege_end_day"]),
		"required_days": int(p.get("required_days", 0))}


static func victory_loot(point_id: String, data: Dictionary, multiplier: float = 1.0) -> Dictionary:
	var point := point_of(point_id, data)
	var reward = point.get("reward")
	if not reward is Dictionary:
		var tables: Dictionary = locations_data().get("siege_aux_arrays", {})
		var gold: Array = tables.get("§_-6J§", {}).get("values", [])
		var crystals: Array = tables.get("§_-ZA§", {}).get("values", [])
		var tier := int(point.get("siege_type_id", -1))
		if tier < 0 or tier >= mini(gold.size(), crystals.size()):
			return {}
		reward = {"gold": gold[tier], "kurestal": crystals[tier]}
	return {"gold": roundi(int(reward.get("gold", 0)) * multiplier),
		"kurestal": roundi(int(reward.get("kurestal", 0)) * multiplier)}


## 结算围城：won 决定攻下/失败。
## 返回 {ok, state, captured, reward, next_state, reason}
static func resolve_siege(point_id: String, state: Dictionary, data: Dictionary, won: bool, day: int,
		loot_multiplier: float = 1.0) -> Dictionary:
	if point_of(point_id, data).is_empty() or state.get("captured", false) or String(state.get("state", "")) != STATE_SIEGE:
		return {"ok": false, "state": state.duplicate(true), "reason": "not_sieging", "reward": {}}
	if day < int(state.get("siege_end_day", day)):
		return {"ok": false, "state": state.duplicate(true), "reason": "siege_not_finished", "reward": {}}
	var s: Dictionary = state.duplicate(true)
	var p: Dictionary = point_of(point_id, data)
	var reward := victory_loot(point_id, data, loot_multiplier) if won else {}
	if won:
		s["state"] = STATE_SIEGED
		s["captured"] = true
		s["last_result"] = "win"
	else:
		s["state"] = STATE_AVAILABLE
		s["last_result"] = "lose"
	s["siege_started_day"] = -1
	s["siege_end_day"] = -1
	return {
		"ok": true,
		"state": s,
		"captured": won,
		"reward": reward,
		"reward_missing": won and reward.is_empty(),
		"next_state": String(s["state"]),
		"difficulty": p.get("difficulty"),
		"required_days": p.get("required_days"),
	}


static func state_of_closed(point_id: String, captured: bool) -> String:
	return STATE_SIEGED if captured else STATE_AVAILABLE


## 存档串序列化：对齐 TKLEventsManagerSave 的「领地英文名,STATE,int,int,int;」
static func serialize_points(points: Dictionary, data: Dictionary) -> String:
	var parts: PackedStringArray = []
	for point_id: String in points.keys():
		var st: Dictionary = points[point_id]
		var p: Dictionary = point_of(point_id, data)
		var name_clean: String = String(p.get("name_clean", point_id))
		parts.append("%s,%s,%d,%d,%d" % [
			name_clean,
			String(st.get("state", STATE_UNAVAILABLE)),
			int(st.get("siege_started_day", -1)),
			int(st.get("siege_end_day", -1)),
			int(st.get("captured", false)),
		])
	return ";".join(parts)


static func parse_points(text: String) -> Dictionary:
	var out := {}
	for chunk: String in text.split(";", false):
		var f: PackedStringArray = chunk.split(",")
		if f.size() < 5:
			continue
		out[f[0]] = {
			"state": f[1],
			"siege_started_day": int(f[2]),
			"siege_end_day": int(f[3]),
			"captured": int(f[4]) != 0,
		}
	return out


static func monthly_report(points: Variant, owned: Variant = {}, effects: Dictionary = {}) -> Dictionary:
	var report := {"captured_count": 0, "gold": 0, "kurestal": 0, "training_point": 0}
	var locations := locations_data()
	for pid: String in locations:
		var location = locations[pid]
		if not location is Dictionary or not BASE_YIELDS.has(location.get("type", "")):
			continue
		var entry = owned.get(pid) if owned is Dictionary else null
		var point = points.get(pid) if points is Dictionary else null
		if not ((entry is Dictionary and entry.get("liberated", false))
				or (point is Dictionary and point.get("captured", false))):
			continue
		var income := monthly_yield(pid, {}, locations, effects)
		report.captured_count += 1
		for resource in ["gold", "kurestal", "training_point"]:
			report[resource] += income[resource]
	return report


static func monthly_yield(point_id: String, siege_data: Dictionary, locations: Dictionary,
		effects: Dictionary = {}) -> Dictionary:
	var location = locations.get(point_id)
	var kind := String(point_of(point_id, siege_data).get("siege_type", "village")).to_upper()
	var values = null
	if location is Dictionary:
		kind = String(location.get("type", kind))
		values = location.get("yield")
	var fallback := not values is Dictionary
	if fallback:
		values = BASE_YIELDS.get(kind, BASE_YIELDS.VILLAGE)
	var gold_factor := 1.0 + float(effects.get("territory_income_bonus_pct", 0)) / 100.0
	return {
		"gold": roundi(int(values.get("gold", 0)) * gold_factor),
		"kurestal": roundi(int(values.get("kurestal", 0)) * float(effects.get("territory_crystal_multiplier", 1.0))),
		"training_point": int(values.get("training_point", 0)),
		"inferred": fallback or bool(values.get("_inferred", false)),
		"source": "原版 §_-Df§.as、§_-Qh§.as 领地基础档" if fallback else String(values.get("_source", "locations.json yield")),
	}
