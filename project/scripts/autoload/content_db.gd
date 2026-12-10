extends Node
## 内容数据库：加载 res://data/*.json，供各系统按 id 查询。
## 数据驱动根节点——新兵种/新领地/新事件只加 JSON，不改代码。

var units: Dictionary = {}
var tiers: Dictionary = {}
var locations: Dictionary = {}
var text_zh: Dictionary = {}
var loaded := false


func load_all() -> void:
	units = _load_json("res://data/units.json")
	tiers = _load_json("res://data/tiers.json")
	locations = _load_json("res://data/locations.json")
	text_zh = _load_json("res://data/text_zh.json")
	loaded = true
	print("[ContentDB] loaded units=%d tiers=%d locations=%d" % [units.size(), tiers.size(), locations.size()])


func get_unit(id: String) -> Dictionary:
	return units.get(id, {})


func get_tier(id: String) -> Dictionary:
	return tiers.get(id, {})


func get_location(id: String) -> Dictionary:
	return locations.get(id, {})


func get_text(key: String, fallback: String = "") -> String:
	return String(text_zh.get(key, fallback))


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("[ContentDB] 数据文件缺失（占位可接受）: %s" % path)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	push_error("[ContentDB] JSON 无效: %s" % path)
	return {}
