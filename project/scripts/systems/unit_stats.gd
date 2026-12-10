class_name UnitStats
extends RefCounted
## 战斗数值计算（公式规格：docs/stat-formula.md，证据：docs/stat-formula-branches.tsv）
##
## base = sum(coef * 四维) + const（按 UnitEnum 分支，32 个）
## 最终 = base × _Bonus（玩家进阶加点，默认 1.0；攻速项语义相反）
## 敌人 = base 按难度缩放，且不吃 _Bonus
## 注意：classStatBonuses 是职业面板展示数据，不参与战斗计算（stat-formula §5）
## Level 不直接参与（只通过训练改变四维间接生效）
##
## 数据：data/stat_branches.json（由 TSV 转换，空表达式视为 0；
## RoyalGuard/Kuregon 个别项未解出——标 TODO）

const BRANCHES_PATH := "res://data/stat_branches.json"

const COLUMNS := [
	"max_hp", "p_atk", "p_def", "m_atk", "m_def", "range",
	"move_speed", "knockback_power", "knockback_reduction",
	"crit_rate", "crit_dmg", "atk_speed",
]

static var _branches: Dictionary = {}
static var _loaded := false


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var f := FileAccess.open(BRANCHES_PATH, FileAccess.READ)
	if f == null:
		push_warning("[UnitStats] 无法加载 %s" % BRANCHES_PATH)
		return
	var data = JSON.parse_string(f.get_as_text())
	if data is Dictionary:
		_branches = data.get("branches", {})


static func find_branch(unit_id: String) -> Dictionary:
	_load()
	var want := _norm(unit_id)
	for key in _branches:
		var branch: Dictionary = _branches[key]
		for u in branch.get("units", []):
			if _norm(String(u)) == want:
				return branch
	return {}


## 归一化兵种名：TSV 侧是 CamelCase（BanditWarrior），units.json 侧是 snake_case（bandit_warrior）
static func _norm(s: String) -> String:
	return s.to_lower().replace("_", "").replace(" ", "")


## 从四维计算 base 战斗属性
static func compute(unit_id: String, strv: float, sta: float, intv: float, agi: float) -> Dictionary:
	var branch := find_branch(unit_id)
	if branch.is_empty():
		return {}
	var exprs: Dictionary = branch.get("exprs", {})
	var out := {}
	for col in COLUMNS:
		var e: Dictionary = exprs.get(col, {})
		out[col] = _eval(e, strv, sta, intv, agi)
	return out


static func _eval(e: Dictionary, strv: float, sta: float, intv: float, agi: float) -> float:
	return (float(e.get("str", 0.0)) * strv
		+ float(e.get("sta", 0.0)) * sta
		+ float(e.get("int", 0.0)) * intv
		+ float(e.get("agi", 0.0)) * agi
		+ float(e.get("const", 0.0)))


## 玩家进阶加成：upgrades = [{target: "p_atk", amount: 0.1}, ...]
## 攻速项原版语义相反：holdTime × (1 - pct)
static func apply_bonuses(stats: Dictionary, upgrades: Array) -> Dictionary:
	var bonus := {}
	for col in stats:
		bonus[col] = 1.0
	for up in upgrades:
		var target := String(up.get("target", ""))
		if bonus.has(target):
			bonus[target] = float(bonus[target]) + float(up.get("amount", 0.0))
	var out := {}
	for col in stats:
		if col == "atk_speed":
			out[col] = float(stats[col]) * (1.0 - (float(bonus[col]) - 1.0))
		else:
			out[col] = float(stats[col]) * float(bonus[col])
	return out


## 敌人难度缩放（stat-formula §4）
static func apply_difficulty(stats: Dictionary, difficulty: int) -> Dictionary:
	var out := stats.duplicate(true)
	match difficulty:
		1:  # Hard
			out["max_hp"] = float(out["max_hp"]) * 1.2 + 15.0
			out["p_atk"] = float(out["p_atk"]) * 1.1
			out["p_def"] = float(out["p_def"]) * 1.2 + 2.0
			out["m_def"] = float(out.get("m_def", 0.0)) + 2.0
		2:  # Insane
			out["max_hp"] = float(out["max_hp"]) * 1.3 + 30.0
			out["p_atk"] = float(out["p_atk"]) * 1.2
			out["p_def"] = float(out["p_def"]) * 1.2 + 6.0
			out["m_def"] = float(out.get("m_def", 0.0)) + 6.0
	return out
