extends Node
## 内容数据库：加载 res://data/*.json，供各系统按 id 查询。
## 数据驱动根节点——新兵种/新领地/新事件只加 JSON，不改代码。
##
## DLC Overlay 覆盖层（docs/dlc-magna-germania.md §6.2）：
##   · res://data/dlc_magna_germania.json 是覆盖层文件，**不篡改**任何原版 data/*.json。
##   · 只有 SaveSystem.data.dlc_enabled 命中覆盖层 _meta.dlc_id 时才「生效」；
##     为空 / 未知 id = 原版，get_dlc() 返回 {}，各系统行为与 DLC 引入前完全一致。
##   · 覆盖合并发生在数据边界（LeagueSystem.apply_dlc_overrides / 各系统自己的 Overlay
##     入口），ContentDB 只负责「谁生效 + 生效数据长什么样」，不写盘。
##   · 本节点不依赖 SaveSystem 先于自己初始化：get_dlc() 惰性装载，读不到存档时按关闭处理。

const DLC_PATH := "res://data/dlc_magna_germania.json"
## DLC-1 运行时规则（南北张力 / 加冕决战 Boss 判定）：纯静态逻辑，不依赖本节点初始化顺序
const DlcSystem := preload("res://scripts/systems/dlc_system.gd")

var units: Dictionary = {}
var tiers: Dictionary = {}
var locations: Dictionary = {}
var text_zh: Dictionary = {}
var loaded := false

## DLC 原始文件内容（无论是否启用；结构检查 / TODO 统计用）
var dlc_raw: Dictionary = {}
## DLC 生效视图（启用时为原始文件的深拷贝 + 派生段；关闭时为空）
var dlc_view: Dictionary = {}
## 当前是否启用 DLC
var dlc_active := false

var _dlc_loaded := false
## 上次判定时存档里的 dlc_enabled 值：get_dlc() 用它判断「要不要重新跟随存档」
## （存档切换 / 读档后 ContentDB 能自动重判，不依赖 boot 调用顺序）
var _dlc_saved_id := ""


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


# ══════════════════════════════════════════════════════════════
# DLC Overlay
# ══════════════════════════════════════════════════════════════

## 重新装载覆盖层并判定生效。
## active_id 为空时按 SaveSystem.data.dlc_enabled（读不到存档 → 视为空 = 原版）。
## 返回本次是否启用。可反复调用（切档 / 设置里开关 DLC 后调用它）。
func load_dlc(active_id: String = "") -> bool:
	var raw := _load_json(DLC_PATH)
	if not raw.is_empty():
		dlc_raw = raw
	_dlc_loaded = true
	_dlc_saved_id = saved_dlc_id()
	var wanted := active_id
	if wanted.is_empty():
		wanted = _dlc_saved_id
	var did := String((dlc_raw.get("_meta", {}) as Dictionary).get("dlc_id", ""))
	dlc_active = did != "" and wanted == did
	dlc_view = _build_dlc_view() if dlc_active else {}
	return dlc_active


## 生效的 Overlay 数据（未启用返回空字典）。
## 首次访问自动装载；此后若存档的 dlc_enabled 发生变化（切档 / 读档 / 设置里开关）自动重判。
func get_dlc() -> Dictionary:
	if not _dlc_loaded or saved_dlc_id() != _dlc_saved_id:
		load_dlc()
	return dlc_view


## 覆盖层原始文件内容（未启用也有值）；结构检查 / 调试用。
func get_dlc_raw() -> Dictionary:
	if not _dlc_loaded:
		load_dlc()
	return dlc_raw


func is_dlc_enabled() -> bool:
	if not _dlc_loaded or saved_dlc_id() != _dlc_saved_id:
		load_dlc()
	return dlc_active


## 当前存档要求的 DLC id（""=原版）。SaveSystem 尚未初始化时返回 ""。
func saved_dlc_id() -> String:
	var ss := get_node_or_null("/root/SaveSystem")
	if ss == null:
		return ""
	var d = ss.get("data")
	if not (d is Dictionary):
		return ""
	return String((d as Dictionary).get("dlc_enabled", ""))


## 派系覆写（royal / golden / blade / shadow）；未启用返回 {}。
## 读生效视图的派生段 factions（带 id），回落 factions_override 原样条目。
func get_faction_override(faction_id: String) -> Dictionary:
	var view := get_dlc()
	var merged = view.get("factions", {})
	if merged is Dictionary and (merged as Dictionary).has(faction_id):
		return (merged as Dictionary)[faction_id]
	var fo = view.get("factions_override", {})
	if not (fo is Dictionary):
		return {}
	return (fo as Dictionary).get(faction_id, {})


## 联赛层覆写（village / city / capital / king）；未启用返回 {}。
func get_league_override(league_id: String) -> Dictionary:
	var lo = get_dlc().get("league_overrides", {})
	if not (lo is Dictionary):
		return {}
	return (lo as Dictionary).get(league_id, {})


## 14 领地显示名覆写（docs/dlc-magna-germania.md §5.1）；未启用返回 {}。
## 每条 = {name_zh(短名), name_en(西文名), display_name_zh(全名)}，**不含 yield**：
## §5.1 明示产出与原版一致，月收益仍由 SiegeSystem.monthly_yield 读 locations.json 原值，
## 本接口只负责「显示名」，改不了任何数值。DLC 关闭 → 空字典 → 调用方回落原版 name。
func get_locations_override() -> Dictionary:
	var lo = get_dlc().get("locations_override", {})
	if not (lo is Dictionary):
		return {}
	return lo as Dictionary


## 七选帝侯条目（bavaria / brandenburg / mainz / cologne / trier / palatinate / saxony）。
func get_elector(elector_id: String) -> Dictionary:
	var el = get_dlc().get("electors", {})
	if not (el is Dictionary):
		return {}
	return (el as Dictionary).get(elector_id, {})


## 七选帝侯 id（按 seat 升序）；未启用返回空数组。
func elector_ids() -> Array:
	var el = get_dlc().get("electors", {})
	if not (el is Dictionary):
		return []
	var entries: Array = []
	for key in (el as Dictionary).keys():
		if String(key).begins_with("_"):
			continue  # 跳过 _note_zh / _confidence 等说明字段
		var e = (el as Dictionary)[key]
		if e is Dictionary:
			entries.append({"id": String(key), "seat": int((e as Dictionary).get("seat", 99))})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["seat"]) < int(b["seat"]))
	var out: Array = []
	for e in entries:
		out.append(String(e["id"]))
	return out


# ══════════════════════════════════════════════════════════════
# 南北张力（ImperialTension，docs/dlc-magna-germania.md §4.3 / §8.4）
#
# 口径与守卫：
#   · 存档键 `imperial_tension`，范围取 world_state.imperial_tension_range（-100 南 ↔ +100 北）
#   · 写入方向由 factions_override[*].tension_direction 决定（南 -1 / 北 +1），delta 的绝对值是幅度
#   · **DLC 关闭（dlc_enabled 不匹配）→ 一律 ok=false 且不写存档**：原版行为完全不变
#   · 本节点只改内存里的 save 字典，不落盘；调用方（任务结算 / 围城结算）自行 SaveSystem.save_game()
#   · save 省略/传 null → 用 SaveSystem.data；显式传字典时改的就是那个字典（引用语义）
#
# 接入点（本轮只提供接口，quest.gd / siege.gd 不在本任务文件所有权内，标注待接）：
#   · quest.gd  _quick_resolve / GameState._writeback_quest 的任务胜利结算 →
#       ContentDB.record_quest_tension(null, quest_type, true)
#   · siege.gd _quick_resolve / GameState._writeback_siege 的攻占成功结算 →
#       ContentDB.record_territory_tension(null, bloc)   # bloc 取 locations.json 的 bloc 标签
# ══════════════════════════════════════════════════════════════

## 当前南北张力（save 省略 → SaveSystem.data；DLC 关闭时按存档值容错读取，缺键给 0）。
func tension(save: Variant = null) -> int:
	var s: Variant = _save_dict(save)
	if s == null:
		return 0
	return DlcSystem.tension_of(s, get_dlc())


## 记录一次张力变化（§4.3）：delta 的绝对值是幅度，方向按派系阵营。
## DLC 关闭 / 未知派系 → {ok=false, reason=...}，save 不被修改。
func record_tension(save: Variant, faction_id: String, delta: int) -> Dictionary:
	var s: Variant = _save_dict(save)
	if s == null:
		return {"ok": false, "reason": "no_save", "tension": 0}
	return DlcSystem.record_tension(s, faction_id, delta, get_dlc())


## 按阵营（south / north）记录张力（占领领地用；§6 locations.bloc）。
func record_bloc_tension(save: Variant, bloc: String, delta: int) -> Dictionary:
	var s: Variant = _save_dict(save)
	if s == null:
		return {"ok": false, "reason": "no_save", "tension": 0}
	return DlcSystem.record_bloc_tension(s, bloc, delta, get_dlc())


## 任务结算钩子：胜利才计张力，幅度缺省取 world_state.imperial_tension_per_quest（±2~3 区间下限）。
func record_quest_tension(save: Variant, faction_id: String, won: bool,
		magnitude: int = 0) -> Dictionary:
	var s: Variant = _save_dict(save)
	if s == null:
		return {"ok": false, "reason": "no_save", "tension": 0}
	return DlcSystem.record_quest_completed(s, faction_id, won, get_dlc(), magnitude)


## 占领领地钩子：按领地 bloc 推进张力（§4.3 未给数值 → 沿用每任务区间下限，函数返回值带 todo）。
func record_territory_tension(save: Variant, bloc: String, magnitude: int = 0) -> Dictionary:
	var s: Variant = _save_dict(save)
	if s == null:
		return {"ok": false, "reason": "no_save", "tension": 0}
	return DlcSystem.record_territory_captured(s, bloc, get_dlc(), magnitude)


## 张力倾向：south（偏南 / 帝国国教）/ north（偏北 / 新教）/ neutral（== 0）。
func tension_side(save: Variant = null) -> String:
	return DlcSystem.tension_side(tension(save))


## 加冕决战 Boss 判定（§4.3）：tension 省略 → 用当前存档张力。
## 返回 {boss, name, side, tension, rule, todo, south_boss, north_boss}；DLC 关闭 boss 为空。
func climax_decision(save: Variant = null, tension_value: Variant = null) -> Dictionary:
	var t: int = int(tension_value) if tension_value != null else tension(save)
	return DlcSystem.climax_decision(get_dlc(), t)


## 加冕决战 Boss（选帝侯 id：bavaria / brandenburg）；DLC 关闭返回 ""。
func climax_boss(save: Variant = null, tension_value: Variant = null) -> String:
	var t: int = int(tension_value) if tension_value != null else tension(save)
	return DlcSystem.climax_boss(get_dlc(), t)


## Boss 的中文显示名（巴伐利亚 → 马克西米利安一世 / 勃兰登堡 → 格奥尔格·威廉·冯·霍亨索伦）。
func climax_boss_name(boss_id: String) -> String:
	return DlcSystem.climax_boss_name(get_dlc(), boss_id)


## 覆盖层的 world_state（DLC 关闭返回 {}）。
func world_state() -> Dictionary:
	return DlcSystem.world_state(get_dlc())


## save 参数解析：显式字典 → 用它；null / 缺省 → SaveSystem.data；都取不到 → null。
func _save_dict(save: Variant) -> Variant:
	if save is Dictionary:
		return save
	var ss := get_node_or_null("/root/SaveSystem")
	if ss == null:
		return null
	var d = ss.get("data")
	return d if d is Dictionary else null


## 生效视图 = 原始覆盖层的深拷贝 + 派生段（factions 带 id，便于按 id 遍历）。
## 深拷贝保证调用方改视图不会污染 dlc_raw（原始文件内容）。
func _build_dlc_view() -> Dictionary:
	var view: Dictionary = dlc_raw.duplicate(true)
	var fo = view.get("factions_override", {})
	if fo is Dictionary:
		var merged: Dictionary = {}
		for fid in (fo as Dictionary).keys():
			var entry = (fo as Dictionary)[fid]
			if not (entry is Dictionary):
				continue
			var copy: Dictionary = (entry as Dictionary).duplicate(true)
			copy["id"] = String(fid)
			merged[String(fid)] = copy
		view["factions"] = merged
	return view


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("[ContentDB] 数据文件缺失（占位可接受）: %s" % path)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	push_error("[ContentDB] JSON 无效: %s" % path)
	return {}
