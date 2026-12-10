class_name SiegeSystem
extends RefCounted
## 围城系统 —— 纯逻辑层，不依赖场景与数据源，可单测。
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
##
## 缺口：围城奖励 reward(gold/kurestal/training_point) 与 siegeInterval 材料未导出 → 一律不编造，
##      reward 返回 {} 并置 reward_missing=true。

const STATE_UNAVAILABLE := "UNAVAILABLE"
const STATE_AVAILABLE := "AVAILABLE"
const STATE_IDLE := "IDLE"
const STATE_SIEGE := "SIEGE"
const STATE_SIEGED := "SIEGED"

const PER_UNIT_BASE := 10      # tier * 10
const PER_LEVEL_SQUARE := 100  # level^2 * 100

## 月产出回退值：原版实拍 HILLTOWN 行（+400 金 / +2 晶 / +1 训练点）。
## locations.json 的 yield 仍是 "TODO" 时用它，并由调用方标注「推断」。
const YIELD_FALLBACK := {"gold": 400, "kurestal": 2, "training_point": 1}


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
static func siege_cost(units: Array, siege_type_id: int, data: Dictionary) -> int:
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
	return total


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
static func can_siege(point_id: String, state: Dictionary, data: Dictionary, gold: int = -1) -> Dictionary:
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
	var cost := siege_cost([], int(p.get("siege_type_id", 0)), data)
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
		units: Array, gold: int = -1, strict: bool = false) -> Dictionary:
	var p: Dictionary = point_of(point_id, data)
	if p.is_empty():
		return {"ok": false, "state": state.duplicate(true), "reason": "unknown_point"}
	var st := String(state.get("state", STATE_UNAVAILABLE))
	if st == STATE_SIEGED or bool(state.get("captured", false)):
		return {"ok": false, "state": state.duplicate(true), "reason": "already_captured"}
	if st == STATE_SIEGE:
		return {"ok": false, "state": state.duplicate(true), "reason": "siege_in_progress"}
	if strict:
		var check := can_siege(point_id, state, data, gold)
		if not bool(check.get("ok", false)):
			return {"ok": false, "state": state.duplicate(true), "reason": check.get("reason", ""),
				"required_gold": check.get("required_gold", null)}
	var s: Dictionary = state.duplicate(true)
	var cost: int = siege_cost(units, int(p.get("siege_type_id", 0)), data)
	if strict and gold >= 0 and gold < cost:
		return {"ok": false, "state": state.duplicate(true), "reason": "no_gold", "required_gold": cost}
	s["state"] = STATE_SIEGE
	s["siege_started_day"] = day
	s["siege_end_day"] = day + int(p.get("required_days", 0))
	s["cost"] = cost
	return {"ok": true, "state": s, "cost": cost, "end_day": int(s["siege_end_day"]),
		"required_days": int(p.get("required_days", 0))}


## 结算围城：won 决定攻下/失败。
## 返回 {ok, state, captured, reward, next_state, reason}
static func resolve_siege(point_id: String, state: Dictionary, data: Dictionary, won: bool, day: int) -> Dictionary:
	if String(state.get("state", "")) != STATE_SIEGE:
		return {"ok": false, "state": state.duplicate(true), "reason": "not_sieging", "reward": {}}
	if day < int(state.get("siege_end_day", day)):
		return {"ok": false, "state": state.duplicate(true), "reason": "siege_not_finished", "reward": {}}
	var s: Dictionary = state.duplicate(true)
	var p: Dictionary = point_of(point_id, data)
	# TODO(数据缺口)：SiegeDataPrototype.reward(gold/kurestal/trainingPoint) 运行时生成，材料未导出。
	var reward := {}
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
		"reward_missing": true,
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


## 月度产出：TklEventsManager.GetTotalMonthlyGold/Kurestal/TP。
## 原版按领地产出表累加，材料未导出数值 → 返回 captured 数量与空产出（明示缺口）。
static func monthly_report(points: Dictionary) -> Dictionary:
	var captured := 0
	for st: Dictionary in points.values():
		if bool(st.get("captured", false)):
			captured += 1
	return {
		"captured_count": captured,
		"gold": null,
		"kurestal": null,
		"training_point": null,
		"_note": "TODO：领地产出表材料未导出（locations.json yield=TODO）",
	}


## 单领地月产出（原版 TklEventsManager.GetTotalMonthly* 的单条；界面「+400 金 / +2 / +1 / 每月」）。
##
## 数据源：data/locations.json 的 `yield` 字段（每领地一条）。
##   - yield 是字典 → 视为已导出：inferred=false，source 取条目里的 `_source`
##   - yield 是 "TODO"/null/缺失 → 按**原版实拍** tmp/shots/orig/ingame_siege.png 的 HILLTOWN 行
##     回退 +400 金 / +2 晶 / +1 训练点，并标记 inferred=true（回退值，不是还原值；界面据此标注）
##
## 返回 {gold, kurestal, training_point, inferred, source}
static func monthly_yield(point_id: String, siege_data: Dictionary, locations: Dictionary) -> Dictionary:
	var loc: Variant = locations.get(point_id, null)
	if loc is Dictionary:
		var y: Variant = (loc as Dictionary).get("yield", null)
		if y is Dictionary:
			return {
				"gold": int((y as Dictionary).get("gold", 0)),
				"kurestal": int((y as Dictionary).get("kurestal", 0)),
				"training_point": int((y as Dictionary).get("training_point", 0)),
				"inferred": bool((y as Dictionary).get("_inferred", false)),
				"source": String((y as Dictionary).get("_source", "locations.json yield")),
			}
	var out := YIELD_FALLBACK.duplicate(true)
	out["inferred"] = true
	out["source"] = "原版实拍 tmp/shots/orig/ingame_siege.png HILLTOWN 行（回退推断值）"
	out["point_id"] = point_id
	return out
