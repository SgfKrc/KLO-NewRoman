class_name UnitGenerator
extends RefCounted
## 单位四维生成（原版 UnitGenerator，TypeDefIndex 3974；证据 docs/unit-generation.md）
##
## 公式（GenerateData RVA 0x762A1C / GenerateStatsOnly RVA 0x763CE0）：
##   四维[k] = floor_f32( iStats * weight[classType][iStatType][k] )
##   k = 0:STR 1:STA 2:INT 3:AGI；weight 每组 4 项之和恒为 1.0
##   iStatType = Random.Range(0, 3)  —— 每单位/每级独立随机三档
##   classType = UnitEnum -> ClassType(0..4) -> knight/warrior/thief/archer/mage 权重表
##   取整是 Mathf.FloorToInt（0xCAE85C），不是四舍五入
##   乘算在 float32 上做（C# 单精度），故本实现用 _f32 复刻，避免 double 导致 floor 少 1
##
## 组队（GenerateUnitsQuest RVA 0x76258C）：
##   for i in iUnits: formationType = formations[iFormation][i]
##                    classId = GetClassId(iStats, formationType)
##                    iStatType = Random.Range(0,3); 生成四维
##
## 等级路径（RecruitmentListControl.GetStats RVA 0x60E640）：
##   base = GenerateStatsOnly(classId, 20)
##   for i in 1..level-1: base += GenerateStatsOnly(classId, i + rarityBaseSP[rarity])
##
## 数据：data/unit_generation.json（全部数值来自常量池，非推测）

const DATA_PATH := "res://data/unit_generation.json"

static var _data: Dictionary = {}
static var _loaded := false

## 权重表键名，与 JSON class_type_order 一致
const TYPE_KEYS := ["knight", "warrior", "thief", "archer", "mage"]


# ────────────────────────────── 数据装载 ──────────────────────────────

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_warning("[UnitGenerator] 无法加载 %s" % DATA_PATH)
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		_data = parsed
	else:
		push_warning("[UnitGenerator] %s 不是合法 JSON 对象" % DATA_PATH)


static func data() -> Dictionary:
	_load()
	return _data


static func is_ready() -> bool:
	_load()
	return not _data.is_empty()


# ────────────────────────────── float32 复刻 ──────────────────────────────

## C# 里 (float)iTotalStats * weight 是单精度运算；GDScript 全是 double。
## double 下 0.3*10 = 2.9999999999999996 会被 floor 成 2，而原版单精度得 3。
## 故每个中间结果都截断到 float32，逐位对齐 Mathf.FloorToInt 的输入。
static func _f32(x: float) -> float:
	return float(PackedFloat32Array([x])[0])


## Mathf.FloorToInt 等价实现
static func floor_to_int(x: float) -> int:
	return int(floor(_f32(x)))


# ────────────────────────────── 查表 ──────────────────────────────

static func class_type_of(class_id: int) -> String:
	_load()
	var table: Array = _data.get("unit_enum", {}).get("class_type", [])
	if class_id < 0 or class_id >= table.size():
		return ""
	return String(table[class_id])


static func unit_enum_name(class_id: int) -> String:
	_load()
	var names: Array = _data.get("unit_enum", {}).get("names", [])
	if class_id < 0 or class_id >= names.size():
		return ""
	return String(names[class_id])


static func weights_of(class_type: String) -> Array:
	_load()
	return _data.get("weights", {}).get(class_type, [])


static func formations_of(i_formation: int) -> Array:
	_load()
	var table: Dictionary = _data.get("formations", {})
	var key := str(i_formation)
	if table.has(key):
		return table[key]
	return table.get("default", [])


# ────────────────────────────── 核心：四维分配 ──────────────────────────────

## GenerateData / GenerateStatsOnly 的纯公式部分。
## i_stat_type 传 -1 表示自己随机（等价原版 Random.Range(0,3)）。
static func generate_data(class_id: int, i_total_stats: int, i_stat_type: int = -1,
		rng: RandomNumberGenerator = null) -> Dictionary:
	_load()
	var ctype := class_type_of(class_id)
	var rows := weights_of(ctype)
	if rows.is_empty():
		return {"str": 0, "sta": 0, "int": 0, "agi": 0, "class_type": ctype, "i_stat_type": -1}

	var st := i_stat_type
	if st < 0:
		var hi: int = int(_data.get("constants", {}).get("i_stat_type_max_exclusive", 3))
		st = _rand_int(rng, 0, hi)
	if st < 0 or st >= rows.size():
		st = 0

	var w: Array = rows[st]
	var s := _f32(float(i_total_stats))
	return {
		"str": floor_to_int(s * _f32(float(w[0]))),
		"sta": floor_to_int(s * _f32(float(w[1]))),
		"int": floor_to_int(s * _f32(float(w[2]))),
		"agi": floor_to_int(s * _f32(float(w[3]))),
		"class_type": ctype,
		"i_stat_type": st,
		"unit_enum": unit_enum_name(class_id),
	}


## GenerateStatsOnly(classId, iTotalStats) -> int[4]
static func generate_stats_only(class_id: int, i_total_stats: int,
		rng: RandomNumberGenerator = null) -> Array:
	var d := generate_data(class_id, i_total_stats, -1, rng)
	return [d["str"], d["sta"], d["int"], d["agi"]]


# ────────────────────────────── GetClassId ──────────────────────────────

## GetClassId(iStats, formationType) RVA 0x762788
static func get_class_id(i_stats: int, formation_type: int,
		rng: RandomNumberGenerator = null) -> int:
	_load()
	var pool := _pick_pool(i_stats, formation_type)
	if pool.is_empty():
		return 0
	var class_id: int = int(pool[_rand_int(rng, 0, pool.size())])

	var constants: Dictionary = _data.get("constants", {})
	var advance: int = int(constants.get("advance_threshold", 60))
	var low_sp: int = int(constants.get("low_sp_threshold", 61))
	var tiers: Dictionary = _data.get("tier_tables", {})

	# classId <= 3：走小跳转表 [16,17,17,18]
	if class_id <= 3:
		var code: int = [16, 17, 17, 18][class_id]
		if code == 16:
			# 0x7628DC：Tanker 池抽到 Knight；cmp #0x3b + b.le → iStats <= 59 留骑士，否则升 Royal_Knight
			return 1 if i_stats >= advance else 0
		if code == 18:
			# 0x762984：Attacker 池抽到 Warrior
			if i_stats < advance:
				return 3
			var wt: Array = tiers.get("warriorTier2", [])
			if wt.is_empty():
				return 3
			return int(wt[_rand_int(rng, 0, wt.size())])
		# code == 17 落到下面通用分支

	# 通用分支 0x7628FC：w9 = (classId-8 < 3) ? classId+12 : 0（无符号比较）
	var i9 := 0
	if class_id - 8 >= 0 and class_id - 8 < 3:
		i9 = class_id + 12

	if i9 == 0x14:  # classId == 8（Thief 池 / Attacker 池抽到 Thief）
		return 9 if i_stats >= advance else 8
	if i9 == 0x16:  # classId == 10（Ranger / Healer 池）
		if i_stats < advance:
			return 10
		var at: Array = tiers.get("archerTier2", [])
		if at.is_empty():
			return 10
		return int(at[_rand_int(rng, 0, at.size())])

	# i9 == 0 → 0x762940：只有 classId == 15 有特殊处理
	if class_id == 15:
		if formation_type == 4 and i_stats >= advance:
			return 17
		if formation_type == 2 and i_stats >= advance:
			return 16
		return 15
	return 0


## GetClassId 的选池步骤（switch @0x1049430）
static func _pick_pool(i_stats: int, formation_type: int) -> Array:
	_load()
	var pools: Dictionary = _data.get("pools", {})
	var low_sp: int = int(_data.get("constants", {}).get("low_sp_threshold", 61))
	match formation_type:
		0:
			if i_stats < low_sp:
				return pools.get("unitAttackerLowSP", [])
			return pools.get("unitAttacker", [])
		1:
			return pools.get("unitRanger", [])
		2:
			return pools.get("unitMagician", [])
		3:
			return pools.get("unitTanker", [])
		4:
			return pools.get("unitHealer", [])
		5:
			return pools.get("unitThief", [])
		_:
			return pools.get("unitAttacker", [])


# ────────────────────────────── GenerateUnitsQuest ──────────────────────────────

## GenerateUnitsQuest(iFormation, iUnits, iStats) RVA 0x76258C
## 原版对 iUnits > formations 行长度会抛 IndexOutOfRange；这里夹取到末元素并保留标记。
static func generate_units_quest(i_formation: int, i_units: int, i_stats: int,
		rng: RandomNumberGenerator = null) -> Array:
	var row := formations_of(i_formation)
	if row.is_empty() or i_units <= 0:
		return []
	var out: Array = []
	for i in range(i_units):
		var ft: int
		if i < row.size():
			ft = int(row[i])
		else:
			ft = int(row[row.size() - 1])
		var class_id := get_class_id(i_stats, ft, rng)
		var stats := generate_data(class_id, i_stats, -1, rng)
		stats["formation_type"] = ft
		stats["index"] = i
		out.append(stats)
	return out


# ────────────────────────────── 等级路径 ──────────────────────────────

## RecruitmentListControl.GetStats(iLevel, unitClassId) RVA 0x60E640
## base = GenerateStatsOnly(class, 20)；第 i 级（1..level-1）再加 GenerateStatsOnly(class, i+rarityBaseSP[rarity])
## 注意：每级独立随机 iStatType，所以同一等级多次调用结果会有差异（原版行为）。
static func get_stats_by_level(class_id: int, level: int, rarity: int = 0,
		rng: RandomNumberGenerator = null) -> Dictionary:
	_load()
	var constants: Dictionary = _data.get("constants", {})
	var pool: int = int(constants.get("base_stat_pool", 20))
	var rarity_sp: Array = constants.get("rarity_base_sp", [10, 11, 13, 15])
	var delta := 0
	if rarity >= 0 and rarity < rarity_sp.size():
		delta = int(rarity_sp[rarity])

	var base := generate_data(class_id, pool, -1, rng)
	var total := {
		"str": int(base["str"]), "sta": int(base["sta"]),
		"int": int(base["int"]), "agi": int(base["agi"]),
	}
	var steps: Array = [{
		"level": 1, "i_stats": pool,
		"i_stat_type": base["i_stat_type"],
		"str": base["str"], "sta": base["sta"], "int": base["int"], "agi": base["agi"],
	}]
	for lv in range(1, maxi(level, 1)):
		var i_stats := lv + delta
		var d := generate_data(class_id, i_stats, -1, rng)
		total["str"] += int(d["str"])
		total["sta"] += int(d["sta"])
		total["int"] += int(d["int"])
		total["agi"] += int(d["agi"])
		steps.append({
			"level": lv + 1, "i_stats": i_stats,
			"i_stat_type": d["i_stat_type"],
			"str": d["str"], "sta": d["sta"], "int": d["int"], "agi": d["agi"],
		})
	total["class_type"] = class_type_of(class_id)
	total["unit_enum"] = unit_enum_name(class_id)
	total["level"] = maxi(level, 1)
	total["steps"] = steps
	return total


# ────────────────────────────── 辅助 ──────────────────────────────

## 复刻 UnityEngine.Random.Range(int min, int max) —— 上界不含
static func _rand_int(rng: RandomNumberGenerator, lo: int, hi_exclusive: int) -> int:
	if hi_exclusive <= lo:
		return lo
	if rng != null:
		return rng.randi_range(lo, hi_exclusive - 1)
	return randi_range(lo, hi_exclusive - 1)


## 供 battle/quest 侧直接取目标战力：Quest.EnemyStats（0x54）
static func quest_enemy_stats(quest: Dictionary) -> int:
	for key in ["EnemyStats", "enemy_stats", "enemyStats"]:
		if quest.has(key):
			return int(quest[key])
	return 0


static func quest_enemy_formation(quest: Dictionary) -> int:
	for key in ["EnemyFormation", "enemy_formation", "enemyFormation"]:
		if quest.has(key):
			return int(quest[key])
	return 0


static func quest_enemy_units(quest: Dictionary) -> int:
	for key in ["EnemyUnits", "enemy_units", "enemyUnits"]:
		if quest.has(key):
			return int(quest[key])
	return 0
