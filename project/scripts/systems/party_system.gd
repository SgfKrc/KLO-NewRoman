extends RefCounted

const Classes := preload("res://scripts/systems/classdb_system.gd")
const Training := preload("res://scripts/systems/training_system.gd")
const Generator := preload("res://scripts/systems/unit_generator.gd")
const ATTRIBUTES := {"str": "strength", "sta": "stamina", "int": "intelligence", "agi": "agility"}


static func members(save: Dictionary) -> Dictionary:
	var result := {}
	var roster: Array = save.get("recruitment_roster", [])
	for index in roster.size():
		var member = roster[index]
		if member is Dictionary and not String(member.get("unit_id", "")).is_empty():
			result["hire:%d" % index] = member
	var legacy: Dictionary = save.get("units", {})
	for key in legacy:
		var member = legacy[key]
		if member is Dictionary:
			var copy: Dictionary = member.duplicate()
			copy["unit_id"] = member.get("unit_id", key)
			result["legacy:" + key] = copy
	var captain: Dictionary = save.get("player_unit", {})
	if not captain.is_empty():
		result["captain"] = captain
	return result


static func order(save: Dictionary, available: Dictionary) -> Array:
	var keys: Array = []
	for key in save.get("party_order", []):
		if available.has(key) and not keys.has(key):
			keys.append(key)
	for key in available:
		if not keys.has(key):
			keys.append(key)
	return keys


static func capacity(save: Dictionary) -> int:
	var previous := maxi(save.get("recruitment_roster", []).size(), save.get("units", {}).size())
	return clampi(int(save.get("party_slots", previous)), 3, 5)


static func selected(save: Dictionary) -> String:
	var available := members(save)
	var key := String(save.get("selected_member", ""))
	if available.has(key):
		return key
	var keys := order(save, available)
	return "captain" if keys.is_empty() else String(keys[0])


static func swap(save: Dictionary, first: String, second: String) -> bool:
	var keys := order(save, members(save))
	var source := keys.find(first)
	var target := keys.find(second)
	if source < 0 or target < 0 or source == target:
		return false
	keys[source] = second
	keys[target] = first
	save.party_order = keys
	return true


static func store(save: Dictionary, key: String, unit: Dictionary) -> void:
	var stats: Dictionary = unit.get("stats", {})
	for short_key in ATTRIBUTES:
		var full_key: String = ATTRIBUTES[short_key]
		if stats.has(short_key) and stats.has(full_key):
			stats[short_key] = stats[full_key]
		if unit.has(short_key) and stats.has(full_key):
			unit[short_key] = stats[full_key]
	if key == "captain":
		save.player_unit = unit
	elif key.begins_with("legacy:"):
		save.units[key.trim_prefix("legacy:")] = unit
	elif key.begins_with("hire:"):
		save.recruitment_roster[int(key.trim_prefix("hire:"))] = unit


static func discover(save: Dictionary, id: String) -> void:
	if not Classes.class_ids().has(id):
		return
	var known: Dictionary = save.get("classdb", {})
	if known.has("classdb_save"):
		known = Classes.parse_save_string(String(known.classdb_save))
	if known.is_empty():
		known = Classes.default_unlocked()
	save.classdb = Classes.unlock(known, id)


static func promote(save: Dictionary, unit: Dictionary, id: String, tier: int) -> void:
	discover(save, String(unit.unit_id))
	unit.unit_id = id
	unit.tier = tier
	unit.erase("class_id")
	unit.erase("unit_enum")
	discover(save, id)


static func normalized(unit: Dictionary, info: Dictionary) -> Dictionary:
	var copy := unit.duplicate(true)
	var stats: Dictionary = copy.get("stats", {})
	for short_key in ATTRIBUTES:
		var full_key: String = ATTRIBUTES[short_key]
		if not stats.has(full_key):
			if stats.has(short_key):
				stats[full_key] = stats[short_key]
			elif copy.has(short_key):
				stats[full_key] = copy[short_key]
	copy.stats = stats
	for key in ["level", "tier"]:
		copy[key] = int(copy.get(key, 1))
	for key in ["xp", "training_type", "days_trained", "training_days_total"]:
		copy[key] = int(copy.get(key, 0))
	copy.is_in_training = bool(copy.get("is_in_training", false))
	return Training.normalize_unit_state(copy, info)


static func grow(unit: Dictionary, previous: int) -> void:
	if int(unit.level) <= previous or not unit.has("stats"):
		return
	var source := String(unit.get("base_class", unit.get("unit_id", "")))
	var class_id := int(unit.get("class_id", -1))
	if class_id < 0:
		var names: Array = Generator.data().unit_enum.names
		for index in names.size():
			if String(names[index]).to_lower().replace("_", "") == source.to_lower().replace("_", ""):
				class_id = index
				break
	if class_id < 0:
		return
	var rarity := int(unit.rarity) if unit.get("rarity") != null else 0
	var random := RandomNumberGenerator.new()
	random.seed = class_id + 1
	var generated := Generator.get_stats_by_level(class_id, unit.level, rarity, random)
	for step in generated.steps.slice(previous):
		for short_key in ATTRIBUTES:
			var key: String = ATTRIBUTES[short_key]
			unit.stats[key] = int(unit.stats.get(key, 0)) + int(step[short_key])
