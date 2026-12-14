extends RefCounted

const Stats := preload("res://scripts/systems/unit_stats.gd")
const Lines := preload("res://scripts/systems/classadv_system.gd")
const LINE_KEYS := ["knight", "warrior", "thief", "archer", "magician"]
const EFFECTS := {
	"knight": [
		[["p_atk", 8], ["p_def", 10]], [["move_speed", 10], ["max_hp", 10]],
		[["physical_guard", 12], ["magic_guard", 15]], [["steady", 20], ["max_hp", 18]],
		[["knockback_power", 25], ["guard", 15]],
	],
	"warrior": [
		[["p_atk", 8], ["crit_rate", 5]], [["p_def", 10], ["max_hp", 10]],
		[["steady", 20], ["move_speed", 10]], [["crit_rate", 10], ["crit_dmg", 30]],
		[["guard", 15], ["max_hp", 18]],
	],
	"thief": [
		[["p_atk", 8], ["crit_rate", 5]], [["crit_dmg", 30], ["p_atk", 15]],
		[["max_hp", 10], ["dodge", 8]], [["pierce", 18], ["knockback_power", 20]],
		[["block", 25], ["crit_rate", 15]],
	],
	"archer": [
		[["p_atk", 8], ["atk_speed", 6]], [["crit_rate", 5], ["atk_speed", 10]],
		[["crit_dmg", 30], ["p_atk", 15]], [["atk_speed", 15], ["range", 12]],
		[["push", 25], ["double", 20]],
	],
	"magician": [
		[["m_atk", 8], ["atk_speed", 8]], [["crit_rate", 5], ["range", 6]],
		[["crit_rate", 10], ["crit_dmg", 30]], [["atk_speed", 15], ["range", 12]],
		[["m_atk", 18], ["crit_dmg", 20]],
	],
}
const LABELS := {
	"p_atk": "物攻 +", "p_def": "物防 +", "move_speed": "移速 +", "max_hp": "生命 +",
	"physical_guard": "物理伤害 −", "magic_guard": "法术伤害 −", "guard": "受到伤害 −",
	"steady": "免击退几率 +", "knockback_power": "击退力 +", "crit_rate": "暴击率 +",
	"crit_dmg": "暴击伤害 +", "dodge": "闪避率 +", "pierce": "穿透几率 +",
	"block": "减半伤害几率 +", "atk_speed": "攻击间隔 −", "range": "射程 +",
	"push": "强击退几率 +", "double": "连射几率 +", "m_atk": "魔攻 +",
}


static func description(line: String, level: int, branch: String) -> String:
	var effect: Array = EFFECTS[line][level][0 if branch == "A" else 1]
	return "%s%d%%" % [LABELS[effect[0]], effect[1]]


static func apply(stats: Dictionary, class_type: int, lines: Dictionary) -> Dictionary:
	if class_type < 0 or class_type >= LINE_KEYS.size():
		return stats
	var line: String = LINE_KEYS[class_type]
	var picks = lines.get(line, [])
	if picks is String:
		picks = Lines.parse_line_progress(picks)
	if not picks is Array or picks.is_empty():
		return stats
	var boosts := []
	var extra := {}
	for index in mini(picks.size(), EFFECTS[line].size()):
		var choice := int(picks[index])
		if choice not in [1, 2]:
			continue
		var effect: Array = EFFECTS[line][index][choice - 1]
		var target: String = effect[0]
		if target == "crit_rate" or not stats.has(target):
			extra[target] = int(extra.get(target, 0)) + int(effect[1])
		else:
			boosts.append({"target": target, "amount": float(effect[1]) / 100.0})
	var result := Stats.apply_bonuses(stats, boosts)
	for target in extra:
		result[target] = float(result.get(target, 0)) + extra[target]
	return result
