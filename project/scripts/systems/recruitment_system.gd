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
const DungeonSystem := preload("res://scripts/systems/dungeon_system.gd")
const REMAKE_UNIQUE_DAYS := 28
const UNIQUE_NAMES := {
	"unique_corthello": "科特洛", "unique_quinsforth": "奎恩斯福斯", "unique_tybolt": "泰博尔特",
	"unique_greg": "格雷格", "premium_veizer": "维泽尔", "unique_adela": "阿黛拉",
	"premium_malzahra": "玛尔扎拉", "unique_irvine": "艾尔文", "unique_christabel": "克里斯塔贝尔",
	"premium_jeanne": "让娜", "android_guy": "机械骑士",
}

const STAT_KEYS := ["str", "sta", "int", "agi"]

static var _data: Dictionary = {}
static var _loaded := false
static var _tables: Dictionary = {}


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
	_tables.clear()


static func _table(path: String) -> Dictionary:
	if not _tables.has(path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		_tables[path] = parsed if parsed is Dictionary else {}
	return _tables[path]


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


static func year_for_calendar(year: int) -> int:
	return year if year >= 1810 else 1810 + maxi(0, year - 1)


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
## DLC 时（dlc 生效）先用 heroes_impl.recruitment_conditions[*].slot_field 把两个未映射槽位
## （uniqueJavelineerMountain → unique_katrine / uniqueRoyalGuard → unique_gustav）接上新实例，
## 再按 unit_id 过滤；DLC 关闭走原逻辑、原样返回条目本身（不复制，行为逐字不变）。
static func unique_pool_of(place_id: String, only_mapped: bool = true,
		dlc: Dictionary = {}) -> Array:
	var d := _dlc_of(dlc)
	var heroes := has_dlc_heroes(d)
	var out: Array = []
	for u: Dictionary in unique_list():
		if _s(u.get("place")) != place_id:
			continue
		var entry: Dictionary = u
		if heroes:
			var uid := slot_unit_id(_s(u.get("field")), d)
			if not uid.is_empty():
				entry = u.duplicate(true)
				entry["unit_id"] = uid
		if only_mapped and entry.get("unit_id") == null:
			continue
		out.append(entry)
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


static func unique_activation_days() -> int:
	var duration = unique_mechanism().get("event_duration_day")
	return int(duration) if duration != null else REMAKE_UNIQUE_DAYS


static func unique_name(instance: String, dlc: Dictionary = {}) -> String:
	return _s(hero_override(instance, dlc).get("name_zh"), UNIQUE_NAMES.get(instance, instance))


static func dlc_for_save(save: Dictionary) -> Dictionary:
	var active := _dlc_of({})
	if not save.has("dlc_enabled") or save.dlc_enabled == active.get("_meta", {}).get("dlc_id", ""):
		return active
	if save.dlc_enabled == "magna_germania":
		return _table("res://data/dlc_magna_germania.json")
	return {"heroes_impl": {}}


static func _league_wins(save: Dictionary, dlc: Dictionary) -> Dictionary:
	var wins: Dictionary = save.get("recruitment_unique", {}).get("leagues", {}).duplicate(true)
	var league: Dictionary = save.get("league", {})
	var league_id := _s(league.get("league_id"))
	var opponents: Array = dlc.get("league_overrides", {}).get(league_id, {}).get("opponents", [])
	var results: Array = league.get("match_results", [])
	var defeated: Array = wins.get(league_id, [])
	var played := mini(results.size(), int(league.get("current_match", results.size())))
	for index in mini(played, opponents.size()):
		if results[index] != "win":
			continue
		for hero: Dictionary in hero_instances(dlc).values():
			if String(opponents[index]).begins_with(hero.name_zh) and not defeated.has(hero.hero_id):
				defeated.append(hero.hero_id)
	if not defeated.is_empty():
		wins[league_id] = defeated
	return wins


static func record_league_wins(save: Dictionary, dlc: Dictionary = {}) -> void:
	var wins := _league_wins(save, dlc if not dlc.is_empty() else dlc_for_save(save))
	if not wins.is_empty():
		var special: Dictionary = save.get("recruitment_unique", {})
		special.leagues = wins
		save["recruitment_unique"] = special


static func requirements_from_save(save: Dictionary, dlc: Dictionary = {}) -> Dictionary:
	var cleared: Array = []
	if save.has("dungeon"):
		var table := _table("res://data/dungeon.json")
		var dungeon := DungeonSystem.from_save(save.dungeon, table)
		for dungeon_id: String in DungeonSystem.dungeon_ids(table):
			if DungeonSystem.is_completed(dungeon, dungeon_id, table):
				cleared.append(dungeon_id)
	var territories: Array = []
	if save.get("locations", {}).get("city_03", {}).get("liberated", false) \
			or save.get("siege_points", {}).get("city_03", {}).get("captured", false):
		territories.append("berlin")
	return {
		"gold": int(save.get("gold", 0)), "kurestal": int(save.get("kurestal", 0)),
		"market_trades": int(save.get("market", {}).get("trades", 0)),
		"reputation": save.get("quests", {}).get("reputation", {}),
		"leagues": _league_wins(save, dlc if not dlc.is_empty() else dlc_for_save(save)),
		"dungeons": cleared, "territories": territories,
	}


static func load_unique_state(state: Dictionary, save: Dictionary, dlc: Dictionary) -> void:
	var special: Dictionary = save.get("recruitment_unique", {})
	state.unique_enabled = special.get("enabled", []).duplicate()
	state.unique_day_counts = special.get("day_counts", {}).duplicate()
	if state.unique_day_counts.is_empty():
		var elapsed := maxi(0, int(save.get("day", 1)) - 1)
		for entry: Dictionary in unique_list():
			if entry.unit_id != null:
				state.unique_day_counts[entry.unit_id] = elapsed
	var owned: Array = special.get("owned", []).duplicate()
	for unit in save.get("recruitment_roster", []):
		if not unit is Dictionary:
			continue
		var instance := ""
		if unit.get("unique") is Dictionary:
			instance = _s(unit.unique.get("unit_id"))
		elif unit.has("hero_id"):
			instance = instance_of_hero(dlc, _s(unit.hero_id))
		if not instance.is_empty() and not owned.has(instance):
			owned.append(instance)
	for hero: Dictionary in hero_instances(dlc).values():
		var entry: Dictionary = save.get("dlc_heroes", {}).get(hero.hero_id, {})
		if (entry.get("recruited", false) or entry.get("awakened", false)) and not owned.has(hero.id):
			owned.append(hero.id)
	state.unique_owned = owned


static func save_unique_state(state: Dictionary, save: Dictionary) -> void:
	var special: Dictionary = save.get("recruitment_unique", {})
	special.enabled = state.unique_enabled.duplicate()
	special.owned = state.unique_owned.duplicate()
	special.day_counts = state.unique_day_counts.duplicate()
	save["recruitment_unique"] = special


static func unique_max_per_search() -> int:
	return int(unique_mechanism().get("max_per_search", 1))


## 当前激活中的 unique（isUni*Enable == true 的那些）
static func unique_enabled_of(state: Dictionary) -> Array:
	return state.get("unique_enabled", [])


static func unique_owned_of(state: Dictionary) -> Array:
	return state.get("unique_owned", [])


## 模拟 ActivateXxx()：把某个 unique 的开关置 true（OnDayPassed 到达 eventDurationDay 时原版会这么做）。
##
## DLC-1《魔幻神罗》§5.7（Overlay）：unit_id 命中 heroes_impl 的十杰时先判定招募条件
## （联赛 / 遗迹 / 声望 / 黑市 / 占领 / 圣晶 / 金币），不满足 → {ok=false, reason="condition",
## missing=[…], price=…} 且 state 不被改动；满足 → 走原版激活并附带 hero_id / track / price。
## DLC 关闭（dlc 为空且 ContentDB 未启用）或非十杰 → **原版行为逐字不变**：{ok, state, unit_id}。
## ctx 形状见 check_requirements()（leagues / dungeons / reputation / gold / kurestal / market_trades / territories）。
static func activate_unique(state: Dictionary, unit_id: String,
		ctx: Dictionary = {}, dlc: Dictionary = {}) -> Dictionary:
	var d := _dlc_of(dlc)
	var inst := _hero_instance_for(d, unit_id)
	if not inst.is_empty():
		var chk := hero_requirements_ok(d, inst, ctx)
		if not bool(chk["ok"]):
			return {
				"ok": false,
				"reason": "condition",
				"state": state.duplicate(true),
				"unit_id": inst,
				"hero_id": hero_id_of_instance(d, inst),
				"missing": chk["missing"],
				"price": hero_recruit_price(d, inst),
			}
		var hit := _activate_plain(state, inst)
		hit["hero_id"] = hero_id_of_instance(d, inst)
		hit["price"] = hero_recruit_price(d, inst)
		hit["track"] = String(hero_evolution(d, inst).get("track", ""))
		return hit
	return _activate_plain(state, unit_id)


## 原版 ActivateXxx 语义（DLC 关闭 / 非十杰走这一条，逐字保留）：
static func _activate_plain(state: Dictionary, unit_id: String) -> Dictionary:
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


static func advance_unique_days(state: Dictionary, days: int = 1, opts: Dictionary = {}) -> Dictionary:
	var s := state.duplicate(true)
	var counts: Dictionary = s.get("unique_day_counts", {})
	var enabled: Array = s.get("unique_enabled", [])
	var need := unique_activation_days()
	var activated: Array = []
	var dlc := _dlc_of(opts.get("dlc", {}))
	var heroes := hero_instances(dlc)
	var owned := unique_owned_of(s)
	for instance: String in heroes:
		if owned.has(instance) or not hero_requirements_ok(dlc, instance, opts.get("ctx", {})).ok:
			enabled.erase(instance)
		elif not enabled.has(instance):
			enabled.append(instance)
			activated.append(instance)
	for u: Dictionary in unique_list():
		var uid := _s(u.get("unit_id"))
		if uid.is_empty() or heroes.has(uid) or enabled.has(uid) or owned.has(uid):
			continue
		var cur := int(counts.get(uid, 0)) + maxi(0, days)
		counts[uid] = cur
		if cur >= need:
			enabled.append(uid)
			counts[uid] = 0
			activated.append(uid)
	s["unique_day_counts"] = counts
	s["unique_enabled"] = enabled
	return {"state": s, "activated": activated, "activation_days_missing": unique_mechanism().get("event_duration_day") == null}


## 该地点本次可投放的 unique（激活中 + 未拥有）；按原版字段顺序，取第一个。
static func pending_unique(place_id: String, state: Dictionary, dlc: Dictionary = {}) -> Array:
	var out: Array = []
	var enabled: Array = unique_enabled_of(state)
	var owned: Array = unique_owned_of(state)
	for u: Dictionary in unique_pool_of(place_id, true, dlc):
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
static func unique_status(place_id: String, state: Dictionary, dlc: Dictionary = {}) -> Dictionary:
	var active: Array = []
	for u: Dictionary in unique_pool_of(place_id, true, dlc):
		var uid := _s(u.get("unit_id"))
		if unique_enabled_of(state).has(uid):
			active.append(uid)
	var owned: Array = []
	for u: Dictionary in unique_pool_of(place_id, true, dlc):
		var uid := _s(u.get("unit_id"))
		if unique_owned_of(state).has(uid):
			owned.append(uid)
	var pend: Array = []
	for u: Dictionary in pending_unique(place_id, state, dlc):
		pend.append(_s(u.get("unit_id")))
	return {
		"place": place_id,
		"active": active,
		"pending": pend,
		"owned": owned,
		"activation_days": unique_activation_days(),
		"total": unique_pool_of(place_id, true, dlc).size(),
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
	return "需行政办公室 %d 级" % (int(req.get("count_min", 0)) + 1)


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
	var current := state.duplicate()
	for key: String in ["unique_enabled", "unique_owned"]:
		if opts.has(key):
			current[key] = opts[key]
	var completed := false
	var uniq_adv := advance_unique_days(current, days, opts)
	var s: Dictionary = uniq_adv.state
	if bool(s.get("searching", false)):
		s["days_left"] = maxi(0, int(s.get("days_left", 0)) - maxi(0, days))
		if int(s.days_left) == 0:
			s["searching"] = false
			s["window_days"] = search_window_days()
			var options := opts.duplicate()
			options.unique_enabled = s.unique_enabled
			options.unique_owned = s.unique_owned
			s["candidates"] = generate_candidates(place_of_state(s), rng, year, month, -1, options)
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
	var dlc := _dlc_of(opts.get("dlc", {}))
	var pool := unique_pool_of(place_id, true, dlc)
	var heroes := hero_instances(dlc)
	if not heroes.is_empty():
		var priority := pool.filter(func(entry): return heroes.has(entry.unit_id))
		pool = priority + pool.filter(func(entry): return not heroes.has(entry.unit_id))
	for u: Dictionary in pool:
		var uid := _s(u.get("unit_id"))
		if not enabled.has(uid) or owned.has(uid):
			continue
		if heroes.has(uid) and not hero_requirements_ok(dlc, uid, opts.get("ctx", {})).ok:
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
		var info := effective_unit_override(uid, dlc)
		if info.is_empty():
			info = _table("res://data/units.json").get(uid, {})
		var profession := _s(info.get("of_class"), _s(u.get("of_class")))
		var ue := unit_enum_id_by_key(profession)
		if ue < 0:
			continue
		var lv := int(info.get("level", level_for(ue, year, month)))
		var cand := _make_candidate(0, ue, lv, rng)
		cand["unique"] = {
			"unit_id": uid,
			"display": _s(info.get("name_zh")) if heroes.has(uid) else _s(u.get("display")),
			"display_zh": unique_name(uid, dlc),
			"field": _s(u.get("field")),
			"of_class": profession,
			"rarity": int(u.get("rarity", 3)),
			"gold_marked": true,
		}
		cand["rarity"] = int(u.get("rarity", 3))
		cand["rarity_assumed"] = false
		if heroes.has(uid):
			cand.hero_id = info.hero_id
			cand.track = info.evolution_track
			cand.tier = int(info.tier)
			cand.salary = hero_recruit_price(dlc, uid)
			cand.salary_range = [cand.salary, cand.salary]
		else:
			cand.salary = salary_for(ue, lv, cand.rarity, rng)
			cand.salary_range = salary_range_for(ue, lv, cand.rarity)
		var fixed: Dictionary = info.get("fixed_stats", info)
		if fixed.has_all(STAT_KEYS):
			cand.preview_stats = {}
			for key: String in STAT_KEYS:
				cand.preview_stats[key] = int(fixed[key])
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
	if candidate.has("preview_stats") and not candidate.preview_stats.is_empty():
		return candidate.preview_stats.duplicate(true)
	var cid := int(candidate.get("class_id", candidate.get("unit_enum", -1)))
	if cid < 0:
		return {}
	var rarity := int(candidate.get("rarity", 0)) if candidate.get("rarity") != null else 0
	var st := UnitGen.get_stats_by_level(cid, int(candidate.get("level", 1)), rarity, rng)
	st["rarity_assumed"] = candidate.get("rarity") == null
	st["rarity_value_used"] = rarity
	return st


static func signing_check(state: Dictionary, candidate: Dictionary, gold: int,
		ctx: Dictionary = {}, dlc: Dictionary = {}) -> Dictionary:
	var cost := int(candidate.get("salary", 0))
	var unique = candidate.get("unique")
	if unique is Dictionary:
		var instance := _s(unique.get("unit_id"))
		if unique_owned_of(state).has(instance):
			return {"ok": false, "reason": "owned", "cost": cost, "text": "这位伙伴已签约。"}
		var hero := hero_id_of_instance(dlc, instance)
		if hero != candidate.get("hero_id", ""):
			return {"ok": false, "reason": "changed", "cost": cost, "text": "资料片已切换，请重新搜索。"}
		if not hero.is_empty():
			cost = hero_recruit_price(dlc, instance)
			var current := ctx.duplicate()
			current.gold = gold
			var check := hero_requirements_ok(dlc, instance, current)
			if gold >= cost and not check.ok:
				return {"ok": false, "reason": "condition", "cost": cost, "text": _missing_text(check.missing)}
	if cost <= 0:
		return {"ok": false, "reason": "price", "cost": cost, "text": "签约价无效，请重新搜索。"}
	if gold < cost:
		return {"ok": false, "reason": "no_gold", "cost": cost, "text": "签约还差 %d 金。" % (cost - gold)}
	return {"ok": true, "reason": "", "cost": cost}


static func recruit(state: Dictionary, candidate_index: int, roster_size: int = 0,
		capacity: int = 0, rng: RandomNumberGenerator = null, gold: int = -1,
		ctx: Dictionary = {}, dlc: Dictionary = {}) -> Dictionary:
	var s := state.duplicate(true)
	var cands: Array = s.get("candidates", [])
	if candidate_index < 0 or candidate_index >= cands.size():
		return {"ok": false, "reason": "no_index", "state": s, "unit": {}, "cost": 0, "gold": gold}
	var c: Dictionary = cands[candidate_index]
	if bool(c.get("empty", false)):
		return {"ok": false, "reason": "empty_slot", "state": s, "unit": {}, "cost": 0, "gold": gold}
	if capacity > 0 and roster_size >= capacity:
		return {"ok": false, "reason": "roster_full", "state": s, "unit": {}, "cost": 0, "gold": gold}
	var check := signing_check(s, c, gold, ctx, dlc)
	if not check.ok:
		check.merge({"state": s, "unit": {}, "gold": gold})
		return check
	var cost := int(check.cost)
	var stats: Dictionary = c.get("preview_stats", {})
	if stats.is_empty():
		stats = candidate_stats(c, rng)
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
	if c.has("hero_id"):
		unit.hero_id = c.hero_id
		unit.track = c.track
		unit.salary_formula = "recruit_price"
	cands.remove_at(candidate_index)
	s["candidates"] = cands
	if cands.is_empty():
		s.window_days = 0
	s["total_recruited"] = int(s.get("total_recruited", 0)) + 1
	# unique 是"一次性"：招募后从激活列表移除并记入 owned（原版 DisableRecruitedUniCha(id)）
	if c.get("unique") != null:
		unit.unique.display = unit.unique.get("display_zh", unit.unique.get("display", ""))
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
	return {"ok": true, "reason": "", "state": s, "unit": unit, "cost": cost, "gold": gold - cost}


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
		"_candidates": state.get("candidates", []).duplicate(true),
		"_window_days": int(state.get("window_days", 0)),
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
	s["total_recruited"] = int(d.get("TotalRecruitedUnits", 0))
	var snapshots = d.get("_candidates")
	if snapshots is Array and not snapshots.is_empty():
		s["candidates"] = snapshots.duplicate(true)
		s["window_days"] = maxi(0, int(d.get("_window_days", search_window_days())))
		if s.window_days == 0:
			s.candidates.clear()
		s.unique_found = _has_unique_candidate(s.candidates)
		return s
	var raw := String(d.get("RecUnitsFound", ""))
	if not raw.is_empty():
		var cands: Array = []
		for seg: String in raw.split("/", false):
			if not seg.is_valid_int():
				continue
			var ue := int(seg)
			var lv := level_for(ue, year, month)
			cands.append(_make_candidate(cands.size(), ue, lv))
		s["window_days"] = maxi(0, int(d.get("_window_days", search_window_days()))) if not cands.is_empty() else 0
		if s.window_days > 0:
			s["candidates"] = cands
	return s


# ══════════════════════════════════════════════════════════════
# DLC-1《魔幻神罗》§5.7 帝国十杰（Overlay：data/dlc_magna_germania.json → heroes_impl）
#
# 口径与守卫：
#   · 原版 13 个 unique 槽位、候选池算法、工资公式**一个字节都不改**；本段只在 dlc 非空
#     （ContentDB.get_dlc() 生效视图，即 SaveSystem.data.dlc_enabled == "magna_germania"）时生效。
#   · DLC 关闭 → has_dlc_heroes()=false → activate_unique 走 _activate_plain（原版逐字），
#     effective_unit_override 返回 units.json 原条目本身，unique_pool_of 不复制/不改条目。
#   · units_override 是「覆写」而非新表：effective_unit_override 把覆写字段叠在原版实例上。
#   · 新增实例 unique_katrine / unique_gustav 接原版两个未映射槽位
#     （uniqueJavelineerMountain / uniqueRoyalGuard），由 recruitment_conditions[*].slot_field 接上。
#   · 圣晶 = 原版 Kurestal 存档键；A 轨 50 / B 轨 80 的扣减在 ClassAdvSystem.advance。
# ══════════════════════════════════════════════════════════════

## ContentDB 生效视图：显式 dlc 优先；省略时尝试 /root/ContentDB（DLC 关闭 / 未就绪 → {}）。
static func _dlc_of(dlc: Dictionary) -> Dictionary:
	if not dlc.is_empty():
		return dlc
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return {}
	var root := (ml as SceneTree).root
	if root == null or not root.is_inside_tree():
		return {}
	var cdb := root.get_node_or_null("ContentDB")
	if cdb == null or not cdb.has_method("get_dlc"):
		return {}
	var view = cdb.get_dlc()
	return view if view is Dictionary else {}


## activate_unique 的入参解析：实例 id（unique_quinsforth）/ hero_id（gotz）/
## 原版槽位 field（uniqueLancerForest）都能对上十杰实例。非十杰 / DLC 关闭 → ""。
static func _hero_instance_for(dlc: Dictionary, unit_id: String) -> String:
	if not has_dlc_heroes(dlc):
		return ""
	if hero_instances(dlc).has(unit_id):
		return unit_id
	var by_hero := instance_of_hero(dlc, unit_id)
	if not by_hero.is_empty():
		return by_hero
	var by_slot := slot_unit_id(unit_id, dlc)
	if not by_slot.is_empty() and hero_instances(dlc).has(by_slot):
		return by_slot
	return ""


## heroes_impl 段（DLC 关闭返回 {}）
static func heroes_impl(dlc: Dictionary = {}) -> Dictionary:
	var impl = _dlc_of(dlc).get("heroes_impl", {})
	return impl if impl is Dictionary else {}


## 是否有可用的十杰覆写（DLC 关闭 / 结构缺失 → false）
static func has_dlc_heroes(dlc: Dictionary = {}) -> bool:
	var impl := heroes_impl(dlc)
	if impl.is_empty():
		return false
	var uo = impl.get("units_override", {})
	if not (uo is Dictionary) or (uo as Dictionary).is_empty():
		return false
	var sc = impl.get("signature_classes", {})
	return sc is Dictionary and not (sc as Dictionary).is_empty()


## units_override 表（实例 id → 覆写条目，顺序 = 数据文件顺序）
static func hero_instances(dlc: Dictionary = {}) -> Dictionary:
	var uo = heroes_impl(dlc).get("units_override", {})
	return uo if uo is Dictionary else {}


static func hero_instance_ids(dlc: Dictionary = {}) -> Array:
	return hero_instances(dlc).keys()


static func hero_override(instance_id: String, dlc: Dictionary = {}) -> Dictionary:
	var e = hero_instances(dlc).get(instance_id, null)
	return e if e is Dictionary else {}


static func hero_id_of_instance(dlc: Dictionary, instance_id: String) -> String:
	return _s(hero_override(instance_id, dlc).get("hero_id"))


static func instance_of_hero(dlc: Dictionary, hero_id: String) -> String:
	var table := hero_instances(dlc)
	for key: String in table.keys():
		var e = table[key]
		if e is Dictionary and _s((e as Dictionary).get("hero_id")) == hero_id:
			return key
	return ""


## units.json 原条目（ContentDB 未就绪 → {}）
static func origin_unit(instance_id: String) -> Dictionary:
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return {}
	var root := (ml as SceneTree).root
	if root == null or not root.is_inside_tree():
		return {}
	var cdb := root.get_node_or_null("ContentDB")
	if cdb == null or not cdb.has_method("get_unit"):
		return {}
	var u = cdb.get_unit(instance_id)
	return u if u is Dictionary else {}


## 覆写生效后的实例 = units.json 原条目 + heroes_impl.units_override 逐字段覆盖（深拷贝）。
## DLC 关闭 / 无覆写 → 原条目本身（引用相等，零改动）。
static func effective_unit_override(instance_id: String, dlc: Dictionary = {}) -> Dictionary:
	var base := origin_unit(instance_id)
	var ov := hero_override(instance_id, dlc)
	if ov.is_empty():
		return base
	var out: Dictionary = base.duplicate(true)
	for k: String in ov.keys():
		out[k] = ov[k]
	return out


static func hero_condition(dlc: Dictionary, instance_id: String) -> Dictionary:
	var conds = heroes_impl(dlc).get("recruitment_conditions", {})
	if not (conds is Dictionary):
		return {}
	var e = (conds as Dictionary).get(instance_id, null)
	return e if e is Dictionary else {}


static func hero_evolution(dlc: Dictionary, instance_id: String) -> Dictionary:
	var evs = heroes_impl(dlc).get("hero_evolutions", {})
	if not (evs is Dictionary):
		return {}
	var e = (evs as Dictionary).get(instance_id, null)
	return e if e is Dictionary else {}


static func signature_classes(dlc: Dictionary = {}) -> Dictionary:
	var sc = heroes_impl(dlc).get("signature_classes", {})
	return sc if sc is Dictionary else {}


static func signature_class(class_id: String, dlc: Dictionary = {}) -> Dictionary:
	var e = signature_classes(dlc).get(class_id, null)
	return e if e is Dictionary else {}


static func signature_class_of_hero(dlc: Dictionary, hero_id: String) -> Dictionary:
	var table := signature_classes(dlc)
	for key: String in table.keys():
		var e = table[key]
		if e is Dictionary and _s((e as Dictionary).get("hero_id")) == hero_id:
			return e
	return {}


## 原版 unique 槽位 field → 十杰实例 id（DLC 关闭 / 未登记 → ""）。
## 用途：uniqueJavelineerMountain / uniqueRoyalGuard 两个原版未映射槽位在 DLC 下接上新实例。
static func slot_unit_id(field: String, dlc: Dictionary = {}) -> String:
	var conds = heroes_impl(dlc).get("recruitment_conditions", {})
	if not (conds is Dictionary):
		return ""
	for key: String in (conds as Dictionary).keys():
		var e = (conds as Dictionary)[key]
		if e is Dictionary and _s((e as Dictionary).get("slot_field")) == field:
			return key
	return ""


## 单位字典 → 十杰实例 id。三种来源（按优先级）：unique.unit_id（招募候选带的实例）/
## hero_id（场景写入）/ unit_id（直接把实例 id 当职业 id）。非十杰 / DLC 关闭 → ""。
static func hero_instance_of_unit(unit: Dictionary, dlc: Dictionary = {}) -> String:
	var table := hero_instances(dlc)
	if table.is_empty():
		return ""
	var u = unit.get("unique", null)
	if u is Dictionary:
		var uid := _s((u as Dictionary).get("unit_id"))
		if table.has(uid):
			return uid
	var hid := _s(unit.get("hero_id"))
	if not hid.is_empty():
		for key: String in table.keys():
			var e = table[key]
			if e is Dictionary and _s((e as Dictionary).get("hero_id")) == hid:
				return key
	var mid := _s(unit.get("unit_id"))
	if table.has(mid):
		return mid
	return ""


## 招募价（圣晶无关：金）：units_override.recruit_price → recruitment_conditions.gold → 0
static func hero_recruit_price(dlc: Dictionary, instance_id: String) -> int:
	var ov := hero_override(instance_id, dlc)
	if ov.has("recruit_price") and ov.get("recruit_price") != null:
		return int(ov["recruit_price"])
	var cond := hero_condition(dlc, instance_id)
	if cond.has("gold") and cond.get("gold") != null:
		return int(cond["gold"])
	return 0


## 招募条件是否满足（state 无关的纯判定）：{ok, missing}
static func hero_requirements_ok(dlc: Dictionary, instance_id: String, ctx: Dictionary) -> Dictionary:
	var cond := hero_condition(dlc, instance_id)
	if cond.is_empty():
		return {"ok": true, "missing": []}
	var req = cond.get("requires", null)
	if not (req is Dictionary):
		return {"ok": true, "missing": []}
	return check_requirements(req as Dictionary, ctx)


## 条件判定（招募条件与进化 gate 共用）。req 支持字段（全部可选，逐项 AND）：
##   league          {league_id, defeated:[hero_id]} → ctx.leagues[league_id] = Array 或 {defeated:[…]}
##   reputation_any  [{faction, min, level_zh?}]     → ctx.reputation[faction] >= min（任一满足）
##   reputation_all  [{faction, min}]                → 全部满足
##   dungeon         "dungeonN"                      → ctx.dungeons 包含
##   kurestal        n                               → ctx.kurestal >= n
##   market_trades   n                               → ctx.market_trades >= n
##   territory_any   ["berlin", …]                   → 与 ctx.territories 有交集
##   gold            n                               → ctx.gold >= n
##   any_of          [req, …]                        → 组间 OR（组内仍逐项 AND）
## ctx 缺键按「不满足」处理（严格）。返回 {ok, missing:[{key, text_zh, children?}]}。
## 声望档位：1=Friendly / 2=Respected / 3=Honoured（量化口径由调用方给数值）。
static func check_requirements(req: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	var missing: Array = []
	if req.is_empty():
		return {"ok": true, "missing": missing}
	var any_of = req.get("any_of", null)
	if any_of is Array and not (any_of as Array).is_empty():
		var ok_any := false
		var sub_missing: Array = []
		for sub in any_of:
			if not (sub is Dictionary):
				continue
			var r := check_requirements(sub as Dictionary, ctx)
			if bool(r["ok"]):
				ok_any = true
				break
			sub_missing.append_array(r["missing"])
		if not ok_any:
			missing.append({
				"key": "any_of",
				"text_zh": "满足任一：%s" % _missing_text(sub_missing),
				"children": sub_missing,
			})
	_check_league(req, ctx, missing)
	_check_reputation(req, ctx, missing)
	_check_dungeon(req, ctx, missing)
	_check_min(req, ctx, missing, "kurestal", "圣晶")
	_check_min(req, ctx, missing, "market_trades", "次黑市交易")
	_check_min(req, ctx, missing, "gold", "金")
	_check_territory(req, ctx, missing)
	return {"ok": missing.is_empty(), "missing": missing}


static func _check_league(req: Dictionary, ctx: Dictionary, missing: Array) -> void:
	var lg = req.get("league", null)
	if not (lg is Dictionary):
		return
	var lid := _s((lg as Dictionary).get("league_id"))
	var need: Array = (lg as Dictionary).get("defeated", [])
	var got: Array = []
	var leagues = ctx.get("leagues", null)
	if leagues is Dictionary:
		var v = (leagues as Dictionary).get(lid, null)
		if v is Array:
			got = v
		elif v is Dictionary:
			got = (v as Dictionary).get("defeated", [])
	var missing_ids: Array = []
	for h in need:
		if not got.has(h):
			missing_ids.append(_s(h))
	if missing_ids.is_empty():
		return
	var txt := _s((lg as Dictionary).get("text_zh"))
	for prefix: String in ["T0 ", "T1 ", "T2 "]:
		txt = txt.trim_prefix(prefix)
	if txt.is_empty():
		txt = "需在「%s」联赛击败 %s" % [lid, "/".join(PackedStringArray(missing_ids))]
	missing.append({"key": "league", "text_zh": txt})


static func _check_reputation(req: Dictionary, ctx: Dictionary, missing: Array) -> void:
	var reps = ctx.get("reputation", {})
	var all = req.get("reputation_all", [])
	if all is Array and not (all as Array).is_empty():
		var failed: Array = []
		for e in all:
			if not (e is Dictionary):
				continue
			var f := _s((e as Dictionary).get("faction"))
			var need := int((e as Dictionary).get("min", 0))
			if _rep_of(reps, f) < need:
				failed.append(_rep_text(e))
		if not failed.is_empty():
			missing.append({"key": "reputation_all",
				"text_zh": "需声望 %s" % "、".join(PackedStringArray(failed))})
	var any = req.get("reputation_any", [])
	if any is Array and not (any as Array).is_empty():
		var hit := false
		var texts: Array = []
		for e in any:
			if not (e is Dictionary):
				continue
			var f := _s((e as Dictionary).get("faction"))
			var need := int((e as Dictionary).get("min", 0))
			texts.append(_rep_text(e))
			if _rep_of(reps, f) >= need:
				hit = true
		if not hit:
			missing.append({"key": "reputation_any",
				"text_zh": "需 %s 之一达标" % "/".join(PackedStringArray(texts))})


static func _rep_text(e: Dictionary) -> String:
	var f := _s(e.get("faction"))
	var names := {"royal": "国教", "shadow": "医院", "golden": "新教", "blade": "条顿"}
	var tiers := {1: "友好", 2: "尊敬", 3: "崇敬"}
	var tier := int(e.get("min", 0))
	return "%s%s" % [names.get(f, f), tiers.get(tier, "≥%d" % tier)]


## ctx.reputation[faction] 支持 int 或 {tier: int}
static func _rep_of(reps: Variant, faction: String) -> int:
	if not (reps is Dictionary):
		return -1
	var v = (reps as Dictionary).get(faction, null)
	if v is Dictionary:
		return int((v as Dictionary).get("tier", -1))
	if v == null:
		return -1
	return int(v)


static func _check_dungeon(req: Dictionary, ctx: Dictionary, missing: Array) -> void:
	var dg = req.get("dungeon", null)
	if dg == null:
		return
	var did := _s(dg)
	if did.is_empty():
		return
	var cleared := _ctx_array(ctx, "dungeons")
	if cleared.has(did):
		return
	missing.append({"key": "dungeon", "text_zh": "需通关遗迹第%s层" % did.trim_prefix("dungeon")})


static func _check_min(req: Dictionary, ctx: Dictionary, missing: Array,
		key: String, label: String) -> void:
	var need = req.get(key, null)
	if need == null:
		return
	var n := int(need)
	if n <= 0:
		return
	if _ctx_int(ctx, key) >= n:
		return
	missing.append({"key": key, "text_zh": "需 ≥%d %s" % [n, label]})


static func _check_territory(req: Dictionary, ctx: Dictionary, missing: Array) -> void:
	var terr = req.get("territory_any", [])
	if not (terr is Array) or (terr as Array).is_empty():
		return
	var owned := _ctx_array(ctx, "territories")
	var texts: Array = []
	var hit := false
	for t in terr:
		var tid := _s(t)
		texts.append("柏林" if tid == "berlin" else tid)
		if owned.has(tid):
			hit = true
	if hit:
		return
	missing.append({"key": "territory_any",
		"text_zh": "需占领 %s 之一" % "/".join(PackedStringArray(texts))})


static func _ctx_int(ctx: Dictionary, key: String) -> int:
	var v = ctx.get(key, null)
	if v == null:
		return 0
	return int(v)


static func _ctx_array(ctx: Dictionary, key: String) -> Array:
	var v = ctx.get(key, null)
	return v if v is Array else []


static func _missing_text(missing: Array) -> String:
	var parts: Array = []
	for m in missing:
		if m is Dictionary:
			parts.append(_s((m as Dictionary).get("text_zh")))
	return " / ".join(PackedStringArray(parts))


## 十杰状态（界面用，顺序 = units_override 顺序）：
## [{instance, hero_id, name_zh, track, signature_class, price, recruited}]
static func hero_status(dlc: Dictionary = {}, state: Dictionary = {}) -> Array:
	var owned := unique_owned_of(state)
	var table := hero_instances(dlc)
	var out: Array = []
	for inst: String in table.keys():
		var ov = table[inst]
		if not (ov is Dictionary):
			continue
		out.append({
			"instance": inst,
			"hero_id": _s((ov as Dictionary).get("hero_id")),
			"name_zh": _s((ov as Dictionary).get("name_zh")),
			"track": _s((ov as Dictionary).get("evolution_track")),
			"signature_class": _s((ov as Dictionary).get("signature_class")),
			"price": hero_recruit_price(dlc, inst),
			"recruited": owned.has(inst),
		})
	return out
