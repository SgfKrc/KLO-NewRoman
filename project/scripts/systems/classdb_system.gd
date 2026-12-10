class_name ClassDBSystem
extends RefCounted
## 职业图鉴（ClassDB）—— 纯逻辑层。
##
## 数据来源：
##  - data/classdb.json：47 个可解锁职业（顺序 = ClassDBSave 存档顺序）、图集切片、图标映射
##  - data/class_stats.json：11 项面板加成 + 权威 advClasses/tier/分类（ClassAdvHelper.InsertData 还原）
##  - data/units.json：中文名
##
## 原版结构（ClassDatabaseManager @ dump.cs 194810）：SortedDictionary<CustomUnitEnum,bool> 解锁表、
##   PopulateClassDBGrid 填 UIGrid、OnPopulateGrid(float unlockPercent) 驱动完成度条、ClassDBCardPanel
##   有 Enable/Disable 两态（未解锁卡显示遮蔽）。本系统按同一心智模型实现。

const DATA_PATH := "res://data/classdb.json"
const STATS_PATH := "res://data/class_stats.json"
const UNITS_PATH := "res://data/units.json"

const STAT_FIELDS := [
	"physicalAtk", "physicalDef", "magicAtk", "magicDef", "maxHp",
	"knockbackPower", "knockBackResistance", "movement", "attackSpeed",
	"criticalDamage", "criticalRate",
]

static var _data: Dictionary = {}
static var _stats: Dictionary = {}
static var _units: Dictionary = {}
static var _loaded := false


# ────────────────────────────── 装载 ──────────────────────────────

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	_data = _read_json(DATA_PATH)
	_stats = _read_json(STATS_PATH)
	_units = _read_json(UNITS_PATH)


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("[ClassDBSystem] 缺少 %s" % path)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	push_warning("[ClassDBSystem] %s 不是合法 JSON 对象" % path)
	return {}


static func data() -> Dictionary:
	_load()
	return _data


static func is_ready() -> bool:
	_load()
	return not _data.is_empty() and not _stats.is_empty()


static func clear_cache() -> void:
	_loaded = false
	_data = {}
	_stats = {}
	_units = {}


# ────────────────────────────── 列表 ──────────────────────────────

static func classes() -> Array:
	_load()
	var out: Array = []
	for c in _data.get("classes", []):
		if c is Dictionary:
			out.append(c)
	return out


static func class_ids() -> Array:
	var out: Array = []
	for c: Dictionary in classes():
		out.append(String(c.get("id", "")))
	return out


static func class_info(class_id: String) -> Dictionary:
	for c: Dictionary in classes():
		if String(c.get("id", "")) == class_id:
			return c
	return {}


static func categories() -> Array:
	_load()
	return _data.get("categories", [])


static func category_name(category_id: int, zh: bool = true) -> String:
	for c: Dictionary in categories():
		if int(c.get("id", -1)) == category_id:
			return String(c.get("name_zh", c.get("name_en", ""))) if zh else String(c.get("name_en", ""))
	return "?"


static func tier_label(tier: int) -> String:
	_load()
	return String(_data.get("tiers", {}).get(str(tier), "T%d" % tier))


static func adv_of(class_id: String) -> Array:
	var c := class_info(class_id)
	if c.is_empty():
		return []
	return c.get("advClasses", [])


## units.json 里 U 系/传说职业的中文名是 "TODO" 占位 → 回退到 class_stats 的权威英文名，不编中文
static func display_name(class_id: String, zh: bool = true) -> String:
	var c := class_info(class_id)
	if c.is_empty():
		return class_id
	if zh:
		var zh_name: Variant = _exported_text(c.get("name_zh"))
		if zh_name != null:
			return String(zh_name)
	return String(c.get("name_en", class_id))


# ────────────────────────────── 加成 / 详情 ──────────────────────────────

static func bonuses_of(class_id: String) -> Dictionary:
	_load()
	var row = _stats.get(class_id, {})
	if row is Dictionary:
		return row
	return {}


## 详情：面板 11 项（含图标参数名），缺数据时值为 null（不补 0）
static func stat_rows(class_id: String) -> Array:
	_load()
	var b := bonuses_of(class_id)
	var params: Array = _data.get("stat_params", [])
	var out: Array = []
	for p: Dictionary in params:
		var key := String(p.get("key", p.get("field", "")))
		var v = b.get(key, null) if not b.is_empty() else null
		out.append({
			"key": key,
			"param": String(p.get("param", "")),
			"name_zh": String(p.get("name_zh", key)),
			"value": v,
		})
	return out


static func detail(class_id: String) -> Dictionary:
	var c := class_info(class_id)
	if c.is_empty():
		return {}
	var u: Dictionary = _units.get(class_id, {})
	var adv: Array = c.get("advClasses", [])
	var adv_view: Array = []
	for a: String in adv:
		adv_view.append({"id": a, "name_zh": display_name(a)})
	return {
		"id": class_id,
		"name_en": String(c.get("name_en", class_id)),
		"name_zh": display_name(class_id),
		"enum": String(c.get("enum", "")),
		"tier": int(c.get("tier", 0)),
		"tier_label": tier_label(int(c.get("tier", 0))),
		"category": int(c.get("category", -1)),
		"category_name": category_name(int(c.get("category", -1))),
		"icon": c.get("icon", null),
		"stats": stat_rows(class_id),
		"adv": adv_view,
		"description": _exported_text(u.get("description")),
		"quote": _exported_text(u.get("quote")),
		"description_zh": _exported_text(u.get("desc")),
		"has_stats": not bonuses_of(class_id).is_empty(),
	}


## "TODO" / 空串是数据里的占位符，不是文案 → 统一当「未导出」返回 null
static func _exported_text(v: Variant) -> Variant:
	if v == null:
		return null
	var t := String(v).strip_edges()
	if t.is_empty() or t == "TODO" or t.to_lower() == "todo":
		return null
	return t


# ────────────────────────────── 解锁表 ──────────────────────────────

## 新档默认：只解锁 Knight（ClassDBSave0 实存样本 Knight=True，其余 False → medium）
static func default_unlocked() -> Dictionary:
	var out := {}
	for c: Dictionary in classes():
		out[String(c.get("id", ""))] = false
	out["knight"] = true
	return out


static func sample_unlocked() -> Dictionary:
	var out := default_unlocked()
	out["dragoon"] = true   # 实存样本 ClassDBSave0 里 Knight/Dragoon 为 True
	return out


static func is_unlocked(map: Dictionary, class_id: String) -> bool:
	return bool(map.get(class_id, false))


static func unlock(map: Dictionary, class_id: String) -> Dictionary:
	var m := map.duplicate(true)
	m[class_id] = true
	return m


static func unlocked_count(map: Dictionary) -> int:
	var n := 0
	for c: Dictionary in classes():
		if is_unlocked(map, String(c.get("id", ""))):
			n += 1
	return n


## 完成度（对应原版 OnPopulateGrid(unlockPercent)）
static func completion(map: Dictionary) -> Dictionary:
	var total := classes().size()
	var n := unlocked_count(map)
	return {
		"unlocked": n,
		"total": total,
		"percent": 0.0 if total == 0 else float(n) / float(total),
	}


# ────────────────────────────── 存档字符串 ──────────────────────────────

## ClassDBSave0："{EnumName},{True|False};..."，顺序 = save_order（UnitEnum 顺序）
static func save_string(map: Dictionary) -> String:
	_load()
	var parts: PackedStringArray = []
	for c: Dictionary in classes():
		var cid := String(c.get("id", ""))
		parts.append("%s,%s" % [String(c.get("enum", cid)), "True" if is_unlocked(map, cid) else "False"])
	return ";".join(parts)


static func parse_save_string(raw: String) -> Dictionary:
	var map := default_unlocked()
	if raw.is_empty():
		return map
	var enum2id := {}
	for c: Dictionary in classes():
		enum2id[String(c.get("enum", ""))] = String(c.get("id", ""))
	for seg: String in raw.split(";", false):
		var bits := seg.split(",", false)
		if bits.size() < 2:
			continue
		var cid := String(enum2id.get(bits[0], ""))
		if cid.is_empty():
			continue
		map[cid] = bits[1].strip_edges().to_lower() == "true"
	return map


# ────────────────────────────── 过滤 / 卡片 ──────────────────────────────

## filter: {category: int(-1=全部), tier: int(0=全部), only_unlocked: bool, query: String}
static func filter_classes(map: Dictionary, filter: Dictionary = {}) -> Array:
	var cat := int(filter.get("category", -1))
	var tier := int(filter.get("tier", 0))
	var only := bool(filter.get("only_unlocked", false))
	var q := String(filter.get("query", "")).to_lower()
	var out: Array = []
	for c: Dictionary in classes():
		var cid := String(c.get("id", ""))
		if cat >= 0 and int(c.get("category", -1)) != cat:
			continue
		if tier > 0 and int(c.get("tier", 0)) != tier:
			continue
		if only and not is_unlocked(map, cid):
			continue
		if not q.is_empty():
			var hay := (String(c.get("name_zh", "")) + String(c.get("name_en", "")) + cid).to_lower()
			if not hay.contains(q):
				continue
		out.append(_card_of(c, map))
	return out


static func _card_of(c: Dictionary, map: Dictionary) -> Dictionary:
	var cid := String(c.get("id", ""))
	return {
		"id": cid,
		"name_zh": display_name(cid),
		"name_en": String(c.get("name_en", cid)),
		"tier": int(c.get("tier", 0)),
		"tier_label": tier_label(int(c.get("tier", 0))),
		"category": int(c.get("category", -1)),
		"category_name": category_name(int(c.get("category", -1))),
		"icon": c.get("icon", null),
		"unlocked": is_unlocked(map, cid),
	}


# ────────────────────────────── 图集 rect ──────────────────────────────

static func sprite(key: String) -> Array:
	_load()
	var sp: Dictionary = _data.get("sprites", {})
	if sp.has(key):
		var r = sp[key]
		if r is Array and r.size() == 4:
			return r
	var icons: Dictionary = sp.get("class_icons", {})
	if icons.has(key):
		return icons[key]
	var params: Dictionary = sp.get("param_icons", {})
	if params.has(key):
		return params[key]
	return []


static func class_icon_rect(icon_key: String) -> Array:
	_load()
	var icons: Dictionary = _data.get("sprites", {}).get("class_icons", {})
	if icons.has(icon_key):
		return icons[icon_key]
	return []


static func param_icon_rect(param: String) -> Array:
	_load()
	var params: Dictionary = _data.get("sprites", {}).get("param_icons", {})
	if params.has(param):
		return params[param]
	return []


## 单位帧目录 slug（assets/units/<slug>/<slug>_frames.tres），与原版枚举名不同
static func frame_slug(class_id: String) -> String:
	_load()
	var m: Dictionary = _data.get("frame_slugs", {})
	return String(m.get(class_id, ""))


static func frames_path(class_id: String) -> String:
	var slug := frame_slug(class_id)
	if slug.is_empty():
		return ""
	return "res://assets/units/%s/%s_frames.tres" % [slug, slug]


static func atlas_path() -> String:
	_load()
	return String(_data.get("sprites", {}).get("atlas", "res://assets/ui/ClassDBAtlas.png"))


static func icon_atlas_path() -> String:
	_load()
	return String(_data.get("sprites", {}).get("icon_atlas", "res://assets/ui/GenericWindowAtlas.png"))
