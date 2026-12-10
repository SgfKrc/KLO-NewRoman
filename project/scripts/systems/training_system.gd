class_name TrainingSystem
extends RefCounted
## 训练/进阶 —— 纯逻辑层，不依赖场景与数据源，可单测。
##
## 数值来源（docs/il2cpp-spec.md、docs/restore-upgrade-endgame.md §3、APK Lobby pid=6381
## `TrainingManager` 序列化实值）：
##   - 进阶门槛：GetLevelRequiredFor → 等级 ≥ 5
##   - 进阶费用：GetKurestalCost → T1→T2 = 20 Kurestal，T2→T3 = 50 Kurestal
##   - 原版训练 = **花 TP 买训练天数**：`TrainingManager.trainingDays[12] / trainingTP[12]`
##     = `[0,6,6,6,6,9,12,12,12,12,12,15]` / `[0,3,3,3,3,4,5,5,5,5,5,8]`（0 号档无效）。
##     曲线**单一事实源**在 `DayLoopSystem.TRAINING_DAYS/TRAINING_TP`；本系统运行时读取
##     （不复制常量、不硬编码），并用 `DayLoopSystem.training_plan/start_training/advance_training`
##     保证训练场与日循环的买天数/推进语义完全一致。
##   - 等级 XP 曲线（XP_BASE=100 / ×1.5）是重制切片占位：原版等级经验表未导出（标 TODO）。
##     买天数期间每天仍按 `xp_per_day × 设施训练效果倍率` 记 XP，作为重制层等级成长桥接。
##
## 单位状态：{ unit_id, tier, level, xp, days_trained, is_in_training, training_days_total,
##             training_type, stats{}, stat_exp{} }
##
## 训练项（第三轮新增，数据 `data/training.json`）：原版 12 个训练项 = `TraningEnum`
## Rest/Gym/Read/Dance/Swim/Travel/Swordplay/Equestrian/Debate/Chess/Wrestle/Hunting，
## **索引即 trainingDays/trainingTP 下标**（截图默认选「休息」进度 0/0 ⇔ 0 号档 0 天 0 TP）。
## 每项按「训练到第 N 天」给某条四维加属性经验（反汇编 LobbyUnitManager.UpdateTrainingDays
## 跳转表 @0x1046810），经验满 `requiredExp = 3 + tri(floor(stat/3))` 时该属性 +1。

const PROMOTE_LEVEL := 5
const PROMOTE_COST := {1: 20, 2: 50}   # 当前 tier -> 进阶消耗 Kurestal（T3 无下一阶）
const XP_BASE := 100
const XP_GROWTH := 1.5
const MAX_LEVEL := 30

## 日循环脚本路径（运行时 load：day_loop 已 preload 本文件，编译期不能再反向 preload 形成环）。
const DAY_LOOP_PATH := "res://scripts/systems/day_loop_system.gd"
const DEFAULT_XP_PER_DAY := 50


static func _day_loop() -> Script:
	var script = load(DAY_LOOP_PATH)
	return script if script != null else null


# ── 真实训练曲线（来自 DayLoopSystem，不硬编码）─────────────────
## 返回 {days:[12], tp:[12]}；脚本缺失时返回 {}（调用方降级，不发明数值）。
static func training_curve() -> Dictionary:
	var dls := _day_loop()
	if dls == null:
		return {}
	var consts: Dictionary = dls.get_script_constant_map()
	var days: Array = consts.get("TRAINING_DAYS", [])
	var tp: Array = consts.get("TRAINING_TP", [])
	if days.is_empty() or days.size() != tp.size():
		return {}
	return {"days": days.duplicate(), "tp": tp.duplicate()}


## 曲线档位数（12）。
static func curve_size() -> int:
	return (training_curve().get("days", []) as Array).size()


## 某档训练的计划：{type, days, tp_cost, effectiveness_multiplier, advanced_unlocked}。
## 直接委托 DayLoopSystem.training_plan（含设施训练效果倍率与进阶训练解锁）。
static func training_plan(type_index: int, state: Dictionary = {},
		facility_data: Dictionary = {}) -> Dictionary:
	var dls := _day_loop()
	if dls == null:
		return {"type": type_index, "days": 0, "tp_cost": 0,
			"effectiveness_multiplier": 1.0, "advanced_unlocked": false,
			"reason": "day_loop_missing"}
	return dls.training_plan(type_index, state, facility_data)


## 开始训练：扣 TP，标记 is_in_training + training_days_total（委托 DayLoopSystem）。
static func start_training(unit: Dictionary, type_index: int, tp: int,
		state: Dictionary = {}, facility_data: Dictionary = {}) -> Dictionary:
	var dls := _day_loop()
	if dls == null:
		return {"ok": false, "reason": "day_loop_missing", "unit": unit.duplicate(true), "tp": tp}
	return dls.start_training(unit, type_index, tp, state, facility_data)


## 每日训练推进（DaysTrained +N，满 total 结业；委托 DayLoopSystem，保证与日循环一致）。
static func advance_training(units: Array, days: int = 1) -> Dictionary:
	var dls := _day_loop()
	if dls == null:
		return {"units": units.duplicate(true), "completed": [], "progressed": 0,
			"reason": "day_loop_missing"}
	return dls.advance_training(units, days)


# ── 等级 XP（重制占位曲线，原版未导出）─────────────────────────
static func xp_needed(level: int) -> int:
	return int(round(XP_BASE * pow(XP_GROWTH, maxi(1, level) - 1)))


## 增加经验并结算升级（返回新状态，不修改入参）
static func gain_xp(state: Dictionary, xp: int) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	s["xp"] = int(s.get("xp", 0)) + maxi(0, xp)
	s["level"] = int(s.get("level", 1))
	while int(s.level) < MAX_LEVEL and int(s.xp) >= xp_needed(s.level):
		s["xp"] = int(s["xp"]) - xp_needed(s.level)
		s["level"] = int(s["level"]) + 1
	return s


## 每日训练 XP = 基准 × 设施训练效果倍率（training4 的 ×2；只放大效果，不减消耗）。
static func daily_xp(base_xp: int = DEFAULT_XP_PER_DAY,
		effectiveness_multiplier: float = 1.0) -> int:
	return maxi(0, int(round(float(base_xp) * maxf(0.0, effectiveness_multiplier))))


## 切片模式训练一天：消耗每日 TP，给经验（TP 不足返回原状态 + ok=false）。
## 兼容旧调用：train_one_day(state, tp)；第 3/4 参数为基准 XP 与设施训练效果倍率。
static func train_one_day(state: Dictionary, tp: int, base_xp: int = DEFAULT_XP_PER_DAY,
		effectiveness_multiplier: float = 1.0) -> Dictionary:
	if tp <= 0:
		return {"ok": false, "state": state.duplicate(true), "tp": tp, "reason": "no_tp"}
	var gain := daily_xp(base_xp, effectiveness_multiplier)
	var s := gain_xp(state, gain)
	s["days_trained"] = int(s.get("days_trained", 0)) + 1
	return {"ok": true, "state": s, "tp": tp - 1, "xp_gained": gain}


static func promote_cost(current_tier: int) -> int:
	return int(PROMOTE_COST.get(current_tier, 0))


static func can_promote(state: Dictionary) -> bool:
	return int(state.get("tier", 1)) < 3 and int(state.get("level", 1)) >= PROMOTE_LEVEL


## 进阶：只改 tier（保留等级；原版 UpgradeTo 只改 Unit.Id/Name，等级语义待对照原版确认——TODO）
static func promote(state: Dictionary, next_tier: int) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	s["tier"] = next_tier
	return s


# ── 训练项（TraningEnum，12 项）───────────────────────────────
## 数据文件：`data/training.json`（effect 表来源与置信度写在 _meta 里）。
## **时长/TP 不复制**：一律由 training_plan(index) 读 DayLoopSystem 的真实曲线。
const ITEM_DATA_PATH := "res://data/training.json"
## LobbyUnitManager.statType 顺序：0=Stamina 1=Strength 2=Intelligence 3=Agility
const STAT_ORDER := ["stamina", "strength", "intelligence", "agility"]
const EXP_REQ_BASE := 3
const EXP_REQ_DIVISOR := 3

static var _item_data_cache: Dictionary = {}


## 读训练项数据（缺文件返回 {}，调用方降级，不发明数值）。
static func load_item_data(path: String = ITEM_DATA_PATH) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}


static func item_data() -> Dictionary:
	if _item_data_cache.is_empty():
		_item_data_cache = load_item_data()
	return _item_data_cache


## 训练项列表（按曲线索引升序）；group = "basic" / "adv" / ""（全部）。
static func items(group: String = "") -> Array:
	var out: Array = []
	for raw in (item_data().get("items", []) as Array):
		var item: Dictionary = raw
		if group == "" or String(item.get("group", "")) == group:
			out.append(item)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("curve_index", 0)) < int(b.get("curve_index", 0)))
	return out


static func item_at(type_index: int) -> Dictionary:
	for item: Dictionary in items():
		if int(item.get("curve_index", -1)) == type_index:
			return item
	return {}


static func item_group(type_index: int) -> String:
	return String(item_at(type_index).get("group", ""))


static func item_name_zh(type_index: int) -> String:
	var item := item_at(type_index)
	return String(item.get("name_zh", item.get("name_en", "训练 %d" % type_index)))


## 训练项在视图里的行动作名（TrainingAvatar 的 MovieClip 名，36 个外观类共用）。
static func item_action(type_index: int) -> String:
	return String(item_at(type_index).get("avatar_action", "IDLE"))


## 该训练项的里程碑 [{day, stat, exp}]；休息等无效果项返回 []。
static func item_milestones(type_index: int) -> Array:
	var ms: Array = item_at(type_index).get("milestones", [])
	return ms.duplicate(true)


## 训练项在某天的里程碑（day 精确匹配；无则 {}）。休息(0 号)永远没有。
static func milestone_on_day(type_index: int, day: int) -> Dictionary:
	for raw in item_milestones(type_index):
		var m: Dictionary = raw
		if int(m.get("day", -1)) == day:
			return m
	return {}


static func stat_label_zh(stat_key: String) -> String:
	var labels: Dictionary = item_data().get("stat_labels_zh", {})
	return String(labels.get(stat_key, stat_key))


## 四维图标 [atlas, x, y, w, h]（GenericWindowAtlas 的 ui_trpr_profile_stats_*）。
static func stat_icon(stat_key: String) -> Array:
	var icons: Dictionary = item_data().get("stat_icons", {})
	var raw = icons.get(stat_key, [])
	return raw if raw is Array else []


## 属性升级所需经验：3 + tri(floor(stat/3))（反汇编 CalculateExpRequirement）。
static func exp_requirement(stat_value: int) -> int:
	var q := int(maxf(0.0, float(stat_value))) / EXP_REQ_DIVISOR
	return EXP_REQ_BASE + (q * (q + 1)) / 2


## 给某属性加经验；满 requiredExp 就 +1 点（可连升）。返回
## {stats, exps, gained, exp}，不改入参。
static func add_stat_exp(stats: Dictionary, exps: Dictionary, stat_key: String,
		exp: int) -> Dictionary:
	var s: Dictionary = stats.duplicate(true)
	var e: Dictionary = exps.duplicate(true)
	var gain := maxi(0, exp)
	if not STAT_ORDER.has(stat_key):
		return {"stats": s, "exps": e, "gained": 0, "exp": gain}
	e[stat_key] = int(e.get(stat_key, 0)) + gain
	var gained := 0
	while gained < 99 and int(e[stat_key]) >= exp_requirement(int(s.get(stat_key, 0))):
		e[stat_key] = int(e[stat_key]) - exp_requirement(int(s.get(stat_key, 0)))
		s[stat_key] = int(s.get(stat_key, 0)) + 1
		gained += 1
	return {"stats": s, "exps": e, "gained": gained, "exp": gain}


## 结算「训练项在训练第 day 天」的四维经验（原版 UpdateTrainingDays 的 UpdateStatPoint）。
## effectiveness_multiplier 来自训练设施（全升级 ×2，作用在经验上而不是消耗上）。
## 返回 {unit, events:[{stat, exp, gained}], item}；单位没变时 events 为空。
static func settle_day(unit: Dictionary, type_index: int, day: int,
		effectiveness_multiplier: float = 1.0,
		rng: RandomNumberGenerator = null) -> Dictionary:
	var item := item_at(type_index)
	var u: Dictionary = unit.duplicate(true)
	var stats: Dictionary = u.get("stats", {})
	var exps: Dictionary = u.get("stat_exp", {})
	for key: String in STAT_ORDER:
		stats[key] = int(stats.get(key, 0))
		exps[key] = int(exps.get(key, 0))
	var events: Array = []
	var mult := maxf(0.0, effectiveness_multiplier)
	for raw in (item.get("milestones", []) as Array):
		var m: Dictionary = raw
		if int(m.get("day", -1)) != day:
			continue
		var stat_key := String(m.get("stat", ""))
		if stat_key == "random":
			stat_key = STAT_ORDER[_random_stat_index(rng)]
		var exp := int(m.get("exp", 0))
		if mult > 1.0:
			exp = int(round(float(exp) * mult))
		var r := add_stat_exp(stats, exps, stat_key, exp)
		stats = r["stats"]
		exps = r["exps"]
		events.append({"stat": stat_key, "exp": exp, "gained": int(r["gained"])})
	u["stats"] = stats
	u["stat_exp"] = exps
	return {"unit": u, "events": events, "item": item}


static func _random_stat_index(rng: RandomNumberGenerator) -> int:
	if rng != null:
		return rng.randi_range(0, STAT_ORDER.size() - 1)
	return randi() % STAT_ORDER.size()


## units.json 的四维起点：命名实例顶层 str/sta/int/agi；职业条目 swf_evidence.swf_stats。
## 都读不到就返回全 0（调用方不要把 0 当真实值展示，见场景里「数据缺失」提示）。
static func base_stats_of(info: Dictionary) -> Dictionary:
	var out := {"strength": 0, "stamina": 0, "intelligence": 0, "agility": 0}
	if info.is_empty():
		return out
	if info.has("str") or info.has("sta") or info.has("agi"):
		out["strength"] = int(info.get("str", info.get("strength", 0)))
		out["stamina"] = int(info.get("sta", info.get("stamina", 0)))
		out["intelligence"] = int(info.get("int", info.get("intelligence", 0)))
		out["agility"] = int(info.get("agi", info.get("agility", 0)))
		return out
	var evidence: Dictionary = info.get("swf_evidence", {})
	var swf: Dictionary = evidence.get("swf_stats", {})
	if not swf.is_empty():
		out["strength"] = int(swf.get("str", 0))
		out["stamina"] = int(swf.get("sta", 0))
		out["intelligence"] = int(swf.get("int", 0))
		out["agility"] = int(swf.get("agi", 0))
		return out
	var direct: Dictionary = info.get("stats", {})
	if direct is Dictionary and not direct.is_empty():
		for key: String in STAT_ORDER:
			out[key] = int(direct.get(key, 0))
	return out


## 把存档里的单位补上 stats/stat_exp（缺字段按 units.json 起点补，不改已存在的值）。
static func normalize_unit_state(state: Dictionary, info: Dictionary = {}) -> Dictionary:
	var u: Dictionary = state.duplicate(true)
	var base := base_stats_of(info)
	var stats: Dictionary = u.get("stats", {})
	if not (stats is Dictionary):
		stats = {}
	for key: String in STAT_ORDER:
		stats[key] = int(stats.get(key, base.get(key, 0)))
	u["stats"] = stats
	var exps: Dictionary = u.get("stat_exp", {})
	if not (exps is Dictionary):
		exps = {}
	for key: String in STAT_ORDER:
		exps[key] = int(exps.get(key, 0))
	u["stat_exp"] = exps
	return u
