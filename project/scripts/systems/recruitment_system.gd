class_name RecruitmentSystem
extends RefCounted
## 招募（Recruitment）—— 纯逻辑层，不依赖场景，可 headless 单测。
##
## 规则来源（逐条见 data/recruitment.json._meta.sources）：
##  - 地点天数/费用：RecruitmentAtlas 卡面烘焙文字（乡镇 5天/-500、森林 8天/-800、山地 9天/-1200、城市 10天/-1500）
##  - 解锁：森林/山地需「行政办公室 LV1」，城市需 LV2（锁定卡面文案）
##  - 候选池：`RecruitmentControl.unitsIn{Village,Forest,Mountain,City}` 的 int[] 常量（ctor 0x5FD1D8 的
##    InitializeArray 块）→ 每格是 UnitEnum id。存档 `RecUnits{Place}` 存的就是这串池（与常量逐位相同）。
##  - 抽取：`UnitRandomrizer`(0x5FFDA0) 从池里按「随机下标、无放回」抽 n 个，
##    n = min(numOfUnitIn{Place}, 池长)；池内重复值 = 权重。
##  - 等级：`GetLevel`(0x6091D4) 由游戏年月推（1810→1/2、1811→3/4、1812→5/6，其它年份 6），
##    且 tier∈{2,3} 的职业至少 5 级。
##  - 工资：`GetSalary`(0x60941C)：`(rarity*level + level^2 + Random.Range(1,4))*100 + tier*1000`；
##    `Recruit`(0x60F070) 用 `Gold >= unit.Salary` 判定并扣款 → 招募付款 = 该单位工资。
##  - 稀有度：RarityEnum{Common=0..Unique=3} 是**逐单位字段**（Unit.Rarity 0x38），没有「等级→稀有度」公式；
##    名称/颜色是 Inspector 数组（rarityName 0x2B0 / rarityColour 0x3C8），未导出 → 返回 null，不编。

const DATA_PATH := "res://data/recruitment.json"
const UnitGen := preload("res://scripts/systems/unit_generator.gd")

const STAT_KEYS := ["str", "sta", "int", "agi"]

static var _data: Dictionary = {}
static var _loaded := false


# ────────────────────────────── 数据装载 ──────────────────────────────

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_warning("[RecruitmentSystem] 无法加载 %s" % DATA_PATH)
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		_data = parsed
	else:
		push_warning("[RecruitmentSystem] %s 不是合法 JSON 对象" % DATA_PATH)


static func data() -> Dictionary:
	_load()
	return _data


static func is_ready() -> bool:
	_load()
	return not _data.is_empty()


static func clear_cache() -> void:
	_loaded = false
	_data = {}


## JSON 里的值可能是 null（如 unique 的 unit_id）→ 统一走这个兜底，避免 String(null) 报错。
static func _s(v, fallback: String = "") -> String:
	if v == null:
		return fallback
	if v is String:
		return v
	if v is StringName:
		return String(v)
	return str(v)


# ────────────────────────────── 地点 ──────────────────────────────

static func places() -> Array:
	_load()
	var out: Array = []
	for p in _data.get("places", []):
		if p is Dictionary:
			out.append(p)
	return out


static func place_ids() -> Array:
	var out: Array = []
	for p: Dictionary in places():
		out.append(_s(p.get("id")))
	return out


static func get_place(place_id: String) -> Dictionary:
	for p: Dictionary in places():
		if _s(p.get("id")) == place_id:
			return p
	return {}


static func place_name(place_id: String, zh: bool = true) -> String:
	var p := get_place(place_id)
	if p.is_empty():
		return place_id
	return String(p.get("name_zh", p.get("name_en", place_id))) if zh else String(p.get("name_en", place_id))


static func days_of(place_id: String) -> int:
	return int(get_place(place_id).get("days", 0))


static func gold_of(place_id: String) -> int:
	return int(get_place(place_id).get("gold", 0))


static func search_window_days() -> int:
	return int(_data_rules().get("search_window_days", 7))


static func _data_rules() -> Dictionary:
	_load()
	return _data.get("rules", {})


static func _data_rarity() -> Dictionary:
	_load()
	return _data.get("rarity", {})


# ────────────────────────────── 池 / 职业 ──────────────────────────────

## 地点物种池（UnitEnum id）。year>=2 时追加 pool_add_year2，year>=3 再追加 pool_add_year3
## （原版 AddYear2Units/AddYear3Units 是逐项 append，无判重 → 重复值成为权重）。
static func pool_of(place_id: String, year: int = 1) -> Array:
	var p := get_place(place_id)
	var out: Array = []
	for v in p.get("pool", []):
		out.append(int(v))
	if year >= 2:
		for v in p.get("pool_add_year2", []):
			out.append(int(v))
	if year >= 3:
		for v in p.get("pool_add_year3", []):
			out.append(int(v))
	return out


static func pool_string(place_id: String, year: int = 1) -> String:
	var parts: PackedStringArray = []
	for v: int in pool_of(place_id, year):
		parts.append(str(v))
	return "/".join(parts)


## 本次搜索的候选数量：n = min(numOfUnitIn{Place}, 池长)；unique 占位会再减（本函数不扣 unique）。
static func candidate_count_of(place_id: String, year: int = 1) -> int:
	var p := get_place(place_id)
	var call := int(p.get("call_count", 0))
	return mini(call, pool_of(place_id, year).size())


## 游戏年份 → 池的"年度档"（1780/1810 都算第 1 年，1811 第 2 年，1812 起第 3 年）。
## 原版用 AddYear2Units/AddYear3Units 往地点池里追加当年新职业。
static func pool_year_for(game_year: int) -> int:
	if game_year <= 1810:
		return 1
	if game_year == 1811:
		return 2
	return 3


## 旧接口保留：把 UnitEnum id 翻译成 class key（不再有 slot%5 映射）。
static func class_key_of(unit_enum_id: int) -> String:
	_load()
	return String((_data.get("unit_enum", {}) as Dictionary).get(str(unit_enum_id), ""))


static func class_key_for_slot(slot: int, place_id: String = "urban", year: int = 1) -> String:
	var pool := pool_of(place_id, year)
	if pool.is_empty():
		return ""
	return class_key_of(int(pool[posmod(slot, pool.size())]))


static func class_tier(unit_enum_id: int) -> int:
	_load()
	return int((_data.get("class_tier", {}) as Dictionary).get(str(unit_enum_id), 0))


static func unit_enum_id_of(class_key: String) -> int:
	_load()
	return int(_data.get("unit_enum_id", {}).get(class_key, -1))


## 反向：class key → UnitEnum id（按 unit_enum 表精确匹配）
static func unit_enum_id_by_key(class_key: String) -> int:
	_load()
	var table: Dictionary = _data.get("unit_enum", {})
	for k: String in table.keys():
		if String(table[k]) == class_key:
			return int(k)
	return -1


# ────────────────────────────── unique 独特角色 ──────────────────────────────
##
## 机制（反汇编，high）：
##  1. `EventUniqueCharManager.OnDayPassed(iDay)` 把 iDay 累加到每个 unique 的独立 DayCount，
##     累计 ≥ `eventDurationDay`(0xDC) 时调用 `ActivateXxx()` 把 `RecruitmentControl.isUni*Enable` 置 true。
##  2. `RecruitmentControl.AddUniqueCharacter()`(0x5FFF80) 按 recruitmentPlace 做 4 路跳转，逐条检查该地点
##     unique 的开关，**第一个为真者**加入候选并把该开关置 false → 每次搜索结果最多 1 个 unique。
##  3. 普通候选数量 = `min(numOfUnitIn{Place}, 池长) - u`（u = 本次投放的 unique 数）。
##  4. 招募后 `EventUniqueCharManager.DisableRecruitedUniCha(id)` 关闭该开关并推进到下一个。
##  5. Lancer/Spearman 另有 `EventLancerSpearmanChecking()`：`Random.Range(0,100) <= 5`（5%）才投放。
##
## 缺口（不编造）：`eventDurationDay`/`eventInterval` 是 Inspector 序列化 int，未导出 → null；
## 各 unique 的 int 常量语义未定 → 只登记。**cctor 里 13 个开关全部初始化为 false**，
## 所以不显式传 `unique_enabled` 时本系统不投放任何 unique（与原版开局一致）。

static func unique_list() -> Array:
	_load()
	var out: Array = []
	for u in ((_data.get("unique_units", {}) as Dictionary).get("list", [])):
		if u is Dictionary:
			out.append(u)
	return out


static func unique_mechanism() -> Dictionary:
	_load()
	return (_data.get("unique_units", {}) as Dictionary).get("mechanism", {})


static func unique_fields_of(place_id: String) -> Array:
	var out: Array = []
	for u: Dictionary in unique_list():
		if _s(u.get("place")) == place_id:
			out.append(_s(u.get("field")))
	return out


## 该地点的 unique（原版顺序 = 字段顺序 = AddUniqueCharacter 的检查顺序）。
## 只保留能落到 units.json 命名实例的条目（unit_id 为 null 的 2 个仍登记，但不投放）。
static func unique_pool_of(place_id: String, only_mapped: bool = true) -> Array:
	var out: Array = []
	for u: Dictionary in unique_list():
		if _s(u.get("place")) != place_id:
			continue
		if only_mapped and u.get("unit_id") == null:
			continue
		out.append(u)
	return out


static func unique_by_unit_id(unit_id: String) -> Dictionary:
	for u: Dictionary in unique_list():
		if _s(u.get("unit_id")) == unit_id:
			return u
	return {}


static func unique_by_field(field: String) -> Dictionary:
	for u: Dictionary in unique_list():
		if _s(u.get("field")) == field:
			return u
	return {}


## eventDurationDay：未导出 → null（调用方显示「等待原版事件」）
static func unique_activation_days() -> Variant:
	return unique_mechanism().get("event_duration_day", null)


static func unique_max_per_search() -> int:
	return int(unique_mechanism().get("max_per_search", 1))


## 当前激活中的 unique（isUni*Enable == true 的那些）
static func unique_enabled_of(state: Dictionary) -> Array:
	return state.get("unique_enabled", [])


static func unique_owned_of(state: Dictionary) -> Array:
	return state.get("unique_owned", [])


## 模拟 ActivateXxx()：把某个 unique 的开关置 true（OnDayPassed 到达 eventDurationDay 时原版会这么做）
static func activate_unique(state: Dictionary, unit_id: String) -> Dictionary:
	var s := state.duplicate(true)
	var en: Array = s.get("unique_enabled", [])
	if not en.has(unit_id):
		en.append(unit_id)
	s["unique_enabled"] = en
	var counts: Dictionary = s.get("unique_day_counts", {})
	counts[unit_id] = 0
	s["unique_day_counts"] = counts
	return {"ok": true, "state": s, "unit_id": unit_id}


## 模拟 DisableRecruitedUniCha(id)：关闭该开关（原版招募/过期后调用）
static func disable_unique(state: Dictionary, unit_id: String) -> Dictionary:
	var s := state.duplicate(true)
	var en: Array = s.get("unique_enabled", [])
	en.erase(unit_id)
	s["unique_enabled"] = en
	return {"ok": true, "state": s, "unit_id": unit_id}


## OnDayPassed 的纯逻辑等价物：累加天数；若 activation_days 已知（原版导出后）则到点自动激活。
## 返回 {state, activated:[unit_id]}
static func advance_unique_days(state: Dictionary, days: int = 1) -> Dictionary:
	var s := state.duplicate(true)
	var counts: Dictionary = s.get("unique_day_counts", {})
	var enabled: Array = s.get("unique_enabled", [])
	var need = unique_activation_days()
	var activated: Array = []
	for u: Dictionary in unique_list():
		var uid := _s(u.get("unit_id"))
		if uid.is_empty() or enabled.has(uid) or unique_owned_of(s).has(uid):
			continue
		var cur := int(counts.get(uid, 0)) + maxi(0, days)
		counts[uid] = cur
		if need != null and cur >= int(need):
			enabled.append(uid)
			counts[uid] = 0
			activated.append(uid)
	s["unique_day_counts"] = counts
	s["unique_enabled"] = enabled
	return {"state": s, "activated": activated, "activation_days_missing": need == null}


## 该地点本次可投放的 unique（激活中 + 未拥有）；按原版字段顺序，取第一个。
static func pending_unique(place_id: String, state: Dictionary) -> Array:
	var out: Array = []
	var enabled: Array = unique_enabled_of(state)
	var owned: Array = unique_owned_of(state)
	for u: Dictionary in unique_pool_of(place_id):
		var uid := _s(u.get("unit_id"))
		if enabled.has(uid) and not owned.has(uid):
			out.append(u)
	return out


## 把已激活的 unique 插进**已有**候选列表首位（不重复）。
## 用途：日循环钩子 `DayLoopSystem._hook_recruitment` 调 advance_days 时不带 opts，
## 场景在结果到达后补这一步，等价于原版 LateUpdate 里 AddUniqueCharacter → UnitRandomrizer 的顺序。
static func attach_unique_to_candidates(state: Dictionary, place_id: String,
		rng: RandomNumberGenerator = null, year: int = -1, month: int = -1,
		opts: Dictionary = {}) -> Dictionary:
	var s := state.duplicate(true)
	var cands: Array = s.get("candidates", [])
	if cands.is_empty():
		return {"state": s, "attached": false, "reason": "no_candidates"}
	for c: Dictionary in cands:
		if c.get("unique") != null:
			return {"state": s, "attached": false, "reason": "already_present"}
	var u := _roll_unique(place_id, year, month, rng, opts)
	if u.is_empty():
		return {"state": s, "attached": false, "reason": "none_enabled"}
	cands.insert(0, u)
	for i in cands.size():
		cands[i]["slot"] = i
	s["candidates"] = cands
	s["unique_found"] = true
	return {"state": s, "attached": true, "unique": u.get("unique", {})}


## 该地点的 unique 状态摘要（界面用）：{place, active:[uid], pending:[uid], owned:[uid], activation_days}
static func unique_status(place_id: String, state: Dictionary) -> Dictionary:
	var active: Array = []
	for u: Dictionary in unique_pool_of(place_id):
		var uid := _s(u.get("unit_id"))
		if unique_enabled_of(state).has(uid):
			active.append(uid)
	var owned: Array = []
	for u: Dictionary in unique_pool_of(place_id):
		var uid := _s(u.get("unit_id"))
		if unique_owned_of(state).has(uid):
			owned.append(uid)
	var pend: Array = []
	for u: Dictionary in pending_unique(place_id, state):
		pend.append(_s(u.get("unit_id")))
	return {
		"place": place_id,
		"active": active,
		"pending": pend,
		"owned": owned,
		"activation_days": unique_activation_days(),
		"total": unique_pool_of(place_id, false).size(),
	}


# ────────────────────────────── 稀有度 ──────────────────────────────

static func rarity_count() -> int:
	return int(_data_rarity().get("count", 4))


static func rarity_base_sp() -> Array:
	return _data_rarity().get("base_sp", [10, 11, 13, 15])


## 稀有度名称：Inspector 数组未导出 → 返回 null（调用方显示「—」，不要编名字）
static func rarity_label(index: int) -> Variant:
	var names: Array = _data_rarity().get("names", [])
	if index < 0 or index >= names.size():
		return null
	return names[index]


## RarityEnum 名称（Common/Uncommon/Rare/Unique 是**枚举名**，不是显示名）
static func rarity_enum_name(index: int) -> String:
	var keys: Array = (_data_rarity().get("enum", {}) as Dictionary).keys()
	for k: String in keys:
		if int(_data_rarity()["enum"][k]) == index:
			return k
	return ""


## ColorManager 的调色板条目名（RarityCommon=20 … RarityUnique=23）；具体 RGB 仍未导出
static func rarity_color_name(index: int) -> String:
	var tbl: Dictionary = _data_rarity().get("color_name_enum", {})
	var names := ["RarityCommon", "RarityUncommon", "RarityRare", "RarityUnique"]
	if index < 0 or index >= names.size():
		return ""
	return String(names[index]) if tbl.has(names[index]) else ""


# ────────────────────────────── 解锁 ──────────────────────────────

## facilities 与 UpgradeFacilitySystem.new_state() 同构：{admin:-1..3, training:…, battle:…, quest:…}
## count = -1 表示未升级，count = 0 即 LV1（LV = count + 1）。招募门槛写作 count_min（LV1→0、LV2→1）。
static func unlock_ok(place_id: String, facilities: Dictionary = {}) -> bool:
	var p := get_place(place_id)
	if p.is_empty():
		return false
	var req = p.get("unlock", null)
	if req == null:
		return true
	if not (req is Dictionary):
		return true
	var facility := _s(req.get("facility"))
	var count_min := int(req.get("count_min", 0))
	return int(facilities.get(facility, -1)) >= count_min


## 设施当前显示等级（count+1；未升级返回 0）
static func facility_level(facilities: Dictionary, facility: String = "admin") -> int:
	return int(facilities.get(facility, -1)) + 1


static func unlock_text(place_id: String) -> String:
	var p := get_place(place_id)
	var req = p.get("unlock", null)
	if req == null or not (req is Dictionary):
		return ""
	return "需 行政办公室 %s" % _s(req.get("label"))


# ────────────────────────────── 等级 / 工资 ──────────────────────────────

## GetLevel(0x6091D4)：年份决定基底（1810/1811/1812 → 1/3/5），月份 > 6 再 +1，其它年份 6；
## tier∈{2,3} 的职业下限 5。year/month 缺省取 rules.level_rule.default_year/default_month。
static func level_for(unit_enum_id: int, year: int = -1, month: int = -1) -> int:
	var lr: Dictionary = _data_rules().get("level_rule", {})
	var y := year if year > 0 else int(lr.get("default_year", 1810))
	var m := month if month > 0 else int(lr.get("default_month", 1))
	var base_by_year: Dictionary = lr.get("base_by_year", {"1810": 1, "1811": 3, "1812": 5})
	var base := int(lr.get("fallback_base", 6))
	if base_by_year.has(str(y)):
		base = int(base_by_year[str(y)])
		if m > int(lr.get("month_threshold", 6)):
			base += int(lr.get("month_bonus", 1))
	var tier := class_tier(unit_enum_id)
	var floors: Dictionary = lr.get("tier_floor", {"2": 5, "3": 5})
	if floors.has(str(tier)):
		base = maxi(base, int(floors[str(tier)]))
	return base


## GetSalary(0x60941C)：`(rarity*level + level^2 + Random.Range(1,4))*100 + tier*1000`。
## 原版 GetSalary 实际读 `this.iRarity/this.iTier`（调用方先设好），语义等价于按该单位的稀有度/阶位算。
## rng 为 null 时用全局随机（原版行为：每次重建列表都重掷 rand 部分）。
static func salary_for(unit_enum_id: int, level: int, rarity: int = 0,
		rng: RandomNumberGenerator = null) -> int:
	var roll := 1
	if rng == null:
		roll = randi_range(1, 3)
	else:
		roll = rng.randi_range(1, 3)
	var tier := class_tier(unit_enum_id)
	return (rarity * level + level * level + roll) * 100 + tier * 1000


## 工资区间（rand 部分的最小/最大值），便于界面显示「XXXX~XXXX」
static func salary_range_for(unit_enum_id: int, level: int, rarity: int = 0) -> Array:
	var tier := class_tier(unit_enum_id)
	var base := (rarity * level + level * level) * 100 + tier * 1000
	return [base + 100, base + 300]


# ────────────────────────────── 状态 ──────────────────────────────

## 招募状态（可整份存档）。字段名对齐原版 Rec* 键，见 data/recruitment.json.save_keys。
static func new_state() -> Dictionary:
	return {
		"place": -1,            # RecRecruitmentPlace，-1 = 未选择
		"searching": false,     # RecIsSearching
		"days_left": 0,         # RecRecruitmentDays
		"days_total": 0,        # RecBaseRecruitmentDays
		"window_days": 0,       # 结果保留窗口（原版 7 天）
		"candidates": [],       # RecUnitsFound / 当前结果列表
		"unique_found": false,  # RecUniCharacterFound
		"total_recruited": 0,   # TotalRecruitedUnits（本界面增量）
		"unique_enabled": [],   # isUni*Enable 为真的角色（ActivateXxx 打开）
		"unique_owned": [],     # 已投放/已招募（一次性，不再投放）
		"unique_day_counts": {},# iXxxDayCount（OnDayPassed 累加）
	}


static func place_index(place_id: String) -> int:
	var ids := place_ids()
	return ids.find(place_id)


static func place_of_state(state: Dictionary) -> String:
	var ids := place_ids()
	var idx := int(state.get("place", -1))
	if idx < 0 or idx >= ids.size():
		return ""
	return String(ids[idx])


## 能不能开始搜索：返回 {ok, reason, cost, days}
static func can_start(state: Dictionary, place_id: String, gold: int,
		facilities: Dictionary = {}) -> Dictionary:
	var p := get_place(place_id)
	if p.is_empty():
		return {"ok": false, "reason": "no_place", "cost": 0, "days": 0}
	if bool(state.get("searching", false)):
		return {"ok": false, "reason": "already_searching", "cost": 0, "days": 0}
	if not unlock_ok(place_id, facilities):
		return {"ok": false, "reason": "locked", "cost": 0, "days": 0}
	var cost := int(p.get("gold", 0))
	if gold < cost:
		return {"ok": false, "reason": "no_gold", "cost": cost, "days": int(p.get("days", 0))}
	return {"ok": true, "reason": "", "cost": cost, "days": int(p.get("days", 0))}


## 开始搜索：扣金币、设置剩余天数（返回新状态与新金币，不改入参）
static func start_search(state: Dictionary, place_id: String, gold: int,
		facilities: Dictionary = {}) -> Dictionary:
	var chk := can_start(state, place_id, gold, facilities)
	if not bool(chk["ok"]):
		return {"ok": false, "reason": String(chk["reason"]), "state": state.duplicate(true), "gold": gold}
	var s := state.duplicate(true)
	s["place"] = place_index(place_id)
	s["searching"] = true
	s["days_left"] = int(chk["days"])
	s["days_total"] = int(chk["days"])
	s["window_days"] = 0
	s["candidates"] = []
	s["unique_found"] = false
	return {"ok": true, "reason": "", "state": s, "gold": gold - int(chk["cost"])}


## 推进 days 天：搜索完成时生成候选（rng 可注入以复现）。
## year/month 用于 GetLevel 的等级推导（原版按当时的日历算），缺省用 rules.level_rule 的默认年月。
## opts 见 generate_candidates（unique 投放上下文）；同时按 OnDayPassed 语义累加 unique 天数。
static func advance_days(state: Dictionary, days: int = 1, rng: RandomNumberGenerator = null,
		year: int = -1, month: int = -1, opts: Dictionary = {}) -> Dictionary:
	var s := state.duplicate(true)
	var completed := false
	var uniq_adv := advance_unique_days(s, days)
	s = uniq_adv["state"]
	if bool(s.get("searching", false)):
		s["days_left"] = maxi(0, int(s.get("days_left", 0)) - maxi(0, days))
		if int(s.days_left) == 0:
			s["searching"] = false
			s["window_days"] = search_window_days()
			s["candidates"] = generate_candidates(place_of_state(s), rng, year, month, -1, opts)
			s["unique_found"] = _has_unique_candidate(s["candidates"])
			completed = true
	elif int(s.get("window_days", 0)) > 0:
		s["window_days"] = maxi(0, int(s.window_days) - maxi(0, days))
		if int(s.window_days) == 0:
			s["candidates"] = []
			s["unique_found"] = false
	return {"state": s, "completed": completed, "candidates": s.get("candidates", []),
		"unique_activated": uniq_adv["activated"]}


static func _has_unique_candidate(cands: Array) -> bool:
	for c: Dictionary in cands:
		if c.get("unique") != null:
			return true
	return false


# ────────────────────────────── 候选生成 ──────────────────────────────

## 生成一整池候选 = 原版 AddUniqueCharacter + UnitRandomrizer：
##   ① 先按地点投放已激活的 unique（最多 1 个，放 slot 0）；
##   ② 普通候选再从地点池按随机下标无放回抽 n-u 个。
## opts（全部可选，缺省=不投放 unique，与原版 cctor 全部开关为 false 一致）：
##   unique_enabled : Array[String]  isUni*Enable 为真的 unit_id（ActivateXxx 打开的那些）
##   unique_owned   : Array[String]  已拥有/已投放过的 unit_id（一次性，不再投放）
##   unique_chance  : float          额外随机门（Lancer/Spearman 的 5% → 0.05），默认 1.0
##   unique_first   : bool           是否允许投放（默认 true，仅在 unique_enabled 非空时生效）
## 返回 [{slot, unit_enum, class_key, class_id, tier, level, rarity, salary, salary_range, empty, unique}]
## 普通候选 rarity 恒为 null（原版逐单位字段，这里没有记录 → 不猜）；unique 候选 rarity=3。
static func generate_candidates(place_id: String, rng: RandomNumberGenerator = null,
		year: int = -1, month: int = -1, count: int = -1, opts: Dictionary = {}) -> Array:
	var lr: Dictionary = _data_rules().get("level_rule", {})
	var gy := year if year > 0 else int(lr.get("default_year", 1810))
	var pool_year := pool_year_for(gy)
	var pool := pool_of(place_id, pool_year)
	var out: Array = []
	# ① unique 投放（AddUniqueCharacter）
	var u := _roll_unique(place_id, gy, month, rng, opts)
	if not u.is_empty():
		out.append(u)
	# ② 普通候选：n - u 个
	if not pool.is_empty():
		var n: int = candidate_count_of(place_id, pool_year) if count < 0 else mini(count, pool.size())
		n = maxi(0, mini(n, pool.size()) - out.size())
		var used := {}
		var guard := 0
		while out.size() < n + (1 if not u.is_empty() else 0) and guard < pool.size() * 64:
			guard += 1
			var idx := 0
			if rng == null:
				idx = randi_range(0, pool.size() - 1)
			else:
				idx = rng.randi_range(0, pool.size() - 1)
			if used.has(idx):
				continue
			used[idx] = true
			var ue := int(pool[idx])
			var lv := level_for(ue, year, month)
			out.append(_make_candidate(out.size(), ue, lv, rng))
	# 重排 slot（unique 恒为 0）
	for i in out.size():
		out[i]["slot"] = i
	return out


## 原版 AddUniqueCharacter：按地点顺序检查已激活的 unique，第一个命中的投放。
## Lancer/Spearman 额外有 EventLancerSpearmanChecking 的 5% 随机门（unique_chance）。
static func _roll_unique(place_id: String, year: int, month: int,
		rng: RandomNumberGenerator = null, opts: Dictionary = {}) -> Dictionary:
	if not bool(opts.get("unique_first", true)):
		return {}
	var enabled: Array = opts.get("unique_enabled", [])
	if enabled.is_empty():
		return {}
	var owned: Array = opts.get("unique_owned", [])
	var chance := float(opts.get("unique_chance", 1.0))
	for u: Dictionary in unique_pool_of(place_id):
		var uid := _s(u.get("unit_id"))
		if not enabled.has(uid) or owned.has(uid):
			continue
		if chance < 1.0:
			var roll := 0
			if rng == null:
				roll = randi_range(0, 99)
			else:
				roll = rng.randi_range(0, 99)
			# EventLancerSpearmanChecking: Random.Range(0,100) <= 5
			if roll > int(round(chance * 100.0)):
				continue
		var lv := level_for(unit_enum_id_by_key(_s(u.get("of_class"))), year, month)
		if lv <= 0:
			lv = 1
		var ue := unit_enum_id_by_key(_s(u.get("of_class")))
		var cand := _make_candidate(0, ue, lv, rng)
		cand["unique"] = {
			"unit_id": uid,
			"display": _s(u.get("display")),
			"field": _s(u.get("field")),
			"of_class": _s(u.get("of_class")),
			"rarity": int(u.get("rarity", 3)),
			"gold_marked": true,
		}
		cand["rarity"] = int(u.get("rarity", 3))
		cand["rarity_assumed"] = false
		cand["salary"] = salary_for(ue, lv, int(u.get("rarity", 3)), rng)
		cand["salary_range"] = salary_range_for(ue, lv, int(u.get("rarity", 3)))
		cand["salary_rarity_assumed"] = false
		return cand
	return {}


static func _make_candidate(slot: int, unit_enum: int, level: int,
		rng: RandomNumberGenerator = null) -> Dictionary:
	var tier := class_tier(unit_enum)
	var sal := salary_for(unit_enum, level, 0, rng)
	return {
		"slot": slot,
		"empty": false,
		"unit_enum": unit_enum,
		"class_key": class_key_of(unit_enum),
		"class_id": unit_enum,
		"tier": tier,
		"level": level,
		"rarity": null,
		"rarity_assumed": true,
		"salary": sal,
		"salary_range": salary_range_for(unit_enum, level, 0),
		"salary_rarity_assumed": true,
		"unique": null,
	}


## 候选四维（UnitGenerator.get_stats_by_level 的 GetStats 路径；稀有度未知 → 以 0 计算并标记）
static func candidate_stats(candidate: Dictionary, rng: RandomNumberGenerator = null) -> Dictionary:
	if bool(candidate.get("empty", false)) or int(candidate.get("level", 0)) <= 0:
		return {}
	var cid := int(candidate.get("class_id", candidate.get("unit_enum", -1)))
	if cid < 0:
		return {}
	var rarity := int(candidate.get("rarity", 0)) if candidate.get("rarity") != null else 0
	var st := UnitGen.get_stats_by_level(cid, int(candidate.get("level", 1)), rarity, rng)
	st["rarity_assumed"] = candidate.get("rarity") == null
	st["rarity_value_used"] = rarity
	return st


## 从结果列表里招募一个（不改入参）。gold >= 0 时按原版 `Gold >= Salary` 判定并扣工资。
## 返回 {ok, reason, state, unit, cost, gold}
static func recruit(state: Dictionary, candidate_index: int, roster_size: int = 0,
		capacity: int = 0, rng: RandomNumberGenerator = null, gold: int = -1) -> Dictionary:
	var s := state.duplicate(true)
	var cands: Array = s.get("candidates", [])
	if candidate_index < 0 or candidate_index >= cands.size():
		return {"ok": false, "reason": "no_index", "state": s, "unit": {}, "cost": 0, "gold": gold}
	var c: Dictionary = cands[candidate_index]
	if bool(c.get("empty", false)):
		return {"ok": false, "reason": "empty_slot", "state": s, "unit": {}, "cost": 0, "gold": gold}
	if capacity > 0 and roster_size >= capacity:
		return {"ok": false, "reason": "roster_full", "state": s, "unit": {}, "cost": 0, "gold": gold}
	var cost := int(c.get("salary", 0))
	if gold >= 0 and gold < cost:
		return {"ok": false, "reason": "no_gold", "state": s, "unit": {}, "cost": cost, "gold": gold}
	var stats := candidate_stats(c, rng)
	var unit := {
		"unit_id": _s(c.get("class_key")),
		"unit_enum": int(c.get("unit_enum", c.get("class_id", -1))),
		"class_id": int(c.get("class_id", -1)),
		"tier": int(c.get("tier", class_tier(int(c.get("class_id", -1))))),
		"level": int(c.get("level", 1)),
		"rarity": c.get("rarity"),
		"rarity_assumed": c.get("rarity") == null,
		"stats": stats,
		"salary": cost,
		"salary_formula": "(rarity*level + level^2 + rand(1..3))*100 + tier*1000",
		"unique": c.get("unique"),
	}
	cands.remove_at(candidate_index)
	s["candidates"] = cands
	s["total_recruited"] = int(s.get("total_recruited", 0)) + 1
	# unique 是"一次性"：招募后从激活列表移除并记入 owned（原版 DisableRecruitedUniCha(id)）
	if c.get("unique") != null:
		var uid := String((c["unique"] as Dictionary).get("unit_id", ""))
		if not uid.is_empty():
			var owned: Array = s.get("unique_owned", [])
			if not owned.has(uid):
				owned.append(uid)
			s["unique_owned"] = owned
			var en: Array = s.get("unique_enabled", [])
			en.erase(uid)
			s["unique_enabled"] = en
	s["unique_found"] = _has_unique_candidate(cands)
	var new_gold := gold
	if gold >= 0:
		new_gold = gold - cost
	return {"ok": true, "reason": "", "state": s, "unit": unit, "cost": cost, "gold": new_gold}


# ────────────────────────────── 存档 ──────────────────────────────

## 序列化成原版键名同构字典（槽位 0/1 由 SaveSystem 拼接）。
## RecUnits{Place} 写**地点池**（原版存的就是池），RecUnitsFound 写本次候选。
static func to_save_dict(state: Dictionary, year: int = 1) -> Dictionary:
	var place_id := place_of_state(state)
	var found := ""
	var parts: PackedStringArray = []
	for c: Dictionary in state.get("candidates", []):
		parts.append(str(int(c.get("unit_enum", c.get("class_id", -1)))))
	if not parts.is_empty():
		found = "/".join(parts)
	var d := {
		"RecRecruitmentPlace": int(state.get("place", -1)),
		"RecRecruitmentDays": float(state.get("days_left", 0)),
		"RecBaseRecruitmentDays": float(state.get("days_total", 0)),
		"RecIsSearching": 1 if bool(state.get("searching", false)) else 0,
		"RecUniCharacterFound": 1 if bool(state.get("unique_found", false)) else 0,
		"RecUnitsFound": found,
		"TotalRecruitedUnits": int(state.get("total_recruited", 0)),
	}
	for pid: String in place_ids():
		var key := "RecUnits%s" % ("Village" if pid == "urban" else pid.capitalize())
		d[key] = pool_string(pid, year)
	return d


## 从原版存档字段恢复（候选按 RecUnitsFound 反推；等级按 GetLevel 规则重算）。
static func from_save_dict(d: Dictionary, year: int = -1, month: int = -1) -> Dictionary:
	var s := new_state()
	var idx := int(d.get("RecRecruitmentPlace", -1))
	s["place"] = idx
	s["searching"] = int(d.get("RecIsSearching", 0)) != 0
	s["days_left"] = int(float(d.get("RecRecruitmentDays", 0.0)))
	s["days_total"] = int(float(d.get("RecBaseRecruitmentDays", 0.0)))
	s["unique_found"] = int(d.get("RecUniCharacterFound", 0)) != 0
	s["total_recruited"] = int(d.get("TotalRecruitedUnits", 0))
	var raw := String(d.get("RecUnitsFound", ""))
	if not raw.is_empty():
		var cands: Array = []
		for seg: String in raw.split("/", false):
			if not seg.is_valid_int():
				continue
			var ue := int(seg)
			var lv := level_for(ue, year, month)
			cands.append(_make_candidate(cands.size(), ue, lv))
		s["candidates"] = cands
		s["window_days"] = search_window_days() if not cands.is_empty() else 0
	return s
