class_name ClassAdvSystem
extends RefCounted
## 职业进阶（ClassAdv）—— 纯逻辑层。
##
## 两条独立的机制，原版也是两个界面：
##  1) 进阶（ClassAdvHelper）：tier1→2 花 20 Kurestal、tier2→3 花 50，等级门槛 5（编译成常量）。
##     UpgradeTo(unit,to) 只改 Unit.Id/SortingId/Name 并解锁 ClassDB —— 等级与四维保留。
##  2) 技能升级（UpgradeClassManager）：5 条线 × 5 级 × A/B 二选一，价格 [10,20,40,80,100]（金币）。
##
## 数据来源：data/classadv.json（47 个节点的权威链、规则、图集 rect、存档格式）
##           data/tiers.json（5 条线的 upgrade_tree 中文标题/描述，SWF 反编译）
## 未解一律不编：UpgradeXxx 五段语义（本实现 0/1/2 编码，标 todo）、技能→属性映射、进阶后四维。

const DATA_PATH := "res://data/classadv.json"
const TIERS_PATH := "res://data/tiers.json"

const LINE_KEYS := ["knight", "warrior", "thief", "archer", "magician"]
const PICK_NONE := 0
const PICK_A := 1
const PICK_B := 2

static var _data: Dictionary = {}
static var _tiers: Dictionary = {}
static var _loaded := false


# ────────────────────────────── 装载 ──────────────────────────────

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	_data = _read(DATA_PATH)
	_tiers = _read(TIERS_PATH)


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("[ClassAdvSystem] 缺少 %s" % path)
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	return {}


static func data() -> Dictionary:
	_load()
	return _data


static func is_ready() -> bool:
	_load()
	return not _data.is_empty() and _data.get("nodes", {}).size() > 0


static func clear_cache() -> void:
	_loaded = false
	_data = {}
	_tiers = {}


# ────────────────────────────── 规则 ──────────────────────────────

static func rules() -> Dictionary:
	_load()
	return _data.get("rules", {})


static func level_requirement() -> int:
	return int(rules().get("level_requirement", 5))


static func advance_cost(tier: int) -> int:
	var t: Dictionary = rules().get("kurestal_cost", {})
	return int(t.get(str(tier), 0))


static func skill_costs() -> Array:
	return rules().get("skill_cost_by_level", [10, 20, 40, 80, 100])


static func skill_cost(level_index: int) -> int:
	var c := skill_costs()
	if level_index < 0 or level_index >= c.size():
		return 0
	return int(c[level_index])


static func max_skill_level() -> int:
	return int(rules().get("skill_max_level", 5))


# ────────────────────────────── 进阶链 ──────────────────────────────

static func nodes() -> Dictionary:
	_load()
	return _data.get("nodes", {})


static func get_node(class_id: String) -> Dictionary:
	return nodes().get(class_id, {})


static func has_node(class_id: String) -> bool:
	return nodes().has(class_id)


static func adv_of(class_id: String) -> Array:
	return get_node(class_id).get("advClasses", [])


static func tier_of(class_id: String) -> int:
	return int(get_node(class_id).get("tier", 0))


static func next_tier(class_id: String) -> int:
	var t := tier_of(class_id)
	return t + 1 if not adv_of(class_id).is_empty() else 0


static func node_name(class_id: String, zh: bool = true) -> String:
	var n := get_node(class_id)
	if n.is_empty():
		return class_id
	return String(n.get("name_zh", n.get("name_en", class_id))) if zh else String(n.get("name_en", class_id))


## 当前单位 → 可选进阶目标（含是否满足条件）。unit: {unit_id, level, tier, kurestal}
static func advance_options(unit: Dictionary) -> Array:
	var uid := String(unit.get("unit_id", ""))
	var out: Array = []
	for target: String in adv_of(uid):
		var cost := advance_cost(int(unit.get("tier", tier_of(uid))))
		var ok_level := int(unit.get("level", 1)) >= level_requirement()
		var ok_kur := int(unit.get("kurestal", 0)) >= cost
		var reason := ""
		if not ok_level:
			reason = "level"
		elif not ok_kur:
			reason = "kurestal"
		out.append({
			"id": target,
			"name_zh": node_name(target),
			"name_en": node_name(target, false),
			"tier": tier_of(target),
			"cost": cost,
			"ok": reason.is_empty(),
			"reason": reason,
		})
	return out


## 进阶：只改 unit_id/tier（等级与四维保留，对齐 UpgradeTo），Kurestal 由调用方扣
static func advance(unit: Dictionary, target_id: String) -> Dictionary:
	var uid := String(unit.get("unit_id", ""))
	var allowed := adv_of(uid)
	if not allowed.has(target_id):
		return {"ok": false, "reason": "not_allowed", "unit": unit.duplicate(true), "cost": 0}
	var cost := advance_cost(int(unit.get("tier", tier_of(uid))))
	var need_level := level_requirement()
	if int(unit.get("level", 1)) < need_level:
		return {"ok": false, "reason": "level", "unit": unit.duplicate(true), "cost": cost}
	if int(unit.get("kurestal", 0)) < cost:
		return {"ok": false, "reason": "kurestal", "unit": unit.duplicate(true), "cost": cost}
	var u := unit.duplicate(true)
	u["unit_id"] = target_id
	u["tier"] = tier_of(target_id)
	u["kurestal"] = int(unit.get("kurestal", 0)) - cost
	return {"ok": true, "reason": "", "unit": u, "cost": cost}


# ────────────────────────────── 线 / 技能树 ──────────────────────────────

static func lines() -> Array:
	_load()
	return _data.get("lines", [])


static func line_keys() -> Array:
	var out: Array = []
	for l: Dictionary in lines():
		out.append(String(l.get("key", "")))
	return out


static func get_line(line_key: String) -> Dictionary:
	for l: Dictionary in lines():
		if String(l.get("key", "")) == line_key:
			return l
	return {}


static func line_name(line_key: String) -> String:
	var l := get_line(line_key)
	return String(l.get("name_zh", l.get("name_en", line_key)))


static func line_save_key(line_key: String) -> String:
	return String(get_line(line_key).get("save_key", ""))


## 新版/旧版存档里技能表用的职业名（Thief → ROGUE）
static func line_save_class_name(line_key: String) -> String:
	return String(get_line(line_key).get("save_class_name", line_key.to_upper()))


## 该线的职业树节点（按 tier 排序），供进阶树 UI
static func tree_nodes(line_key: String) -> Array:
	var l := get_line(line_key)
	var tree: Dictionary = l.get("nodes", {})
	var out: Array = []
	for id: String in tree.keys():
		var node: Dictionary = tree[id]
		var out_node := {
			"id": id,
			"tier": int(node.get("tier", 0)),
			"branch": String(node.get("branch", "")),
			"advClasses": node.get("advClasses", []),
			"name_zh": node_name(id),
			"name_en": node_name(id, false),
		}
		var core := get_node(id)
		if not core.is_empty():
			out_node["tier"] = int(core.get("tier", out_node["tier"]))
			out_node["advClasses"] = core.get("advClasses", out_node["advClasses"])
		out.append(out_node)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["tier"]) != int(b["tier"]):
			return int(a["tier"]) < int(b["tier"])
		return String(a["id"]) < String(b["id"]))
	return out


## 该线的根节点 id（roots[0]；缺 roots 时取 tier 最小的节点）
static func line_root(line_key: String) -> String:
	var roots: Array = get_line(line_key).get("roots", [])
	if not roots.is_empty():
		return String(roots[0])
	var tree := tree_nodes(line_key)
	return String((tree[0] as Dictionary).get("id", "")) if not tree.is_empty() else ""


## 从起点沿单线走到底（每步取 advClasses[0]，遇环即停）
static func _walk_chain(start_id: String) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	var cur := start_id
	while cur != "" and not seen.has(cur):
		seen[cur] = true
		var adv := adv_of(cur)
		out.append({"node": cur, "next": String(adv[0]) if not adv.is_empty() else ""})
		cur = String(adv[0]) if not adv.is_empty() else ""
	return out


## target 是否在权威进阶链上（沿 advClasses 任意分支可达）
static func on_chain(line_key: String, target: String) -> bool:
	var stack: Array = [line_root(line_key)]
	var seen: Dictionary = {}
	while not stack.is_empty():
		var cur := String(stack.pop_back())
		if cur.is_empty() or seen.has(cur):
			continue
		seen[cur] = true
		if cur == target:
			return true
		for a: String in adv_of(cur):
			stack.append(a)
	return false


## 右栏整条进阶链（顺序 = 阶位）。
## 优先 data.display_chain（原版实拍的中文文案，如 knight 线 6 级）；没有实拍数据的线
## 回退到 advClasses 单线推导（不编造文案，名字取 nodes.name_zh）。
## 返回 [{node, name_zh, tier, live}]，live = 该节点在 advClasses 权威链上（可进阶路径）。
static func display_chain(line_key: String) -> Array:
	_load()
	var block: Dictionary = _data.get("display_chain", {}).get("lines", {})
	var stages: Array = (block.get(line_key, {}) as Dictionary).get("stages", [])
	var out: Array = []
	if not stages.is_empty():
		for st: Dictionary in stages:
			var nid := String(st.get("node", ""))
			out.append({
				"node": nid,
				"name_zh": String(st.get("name_zh", node_name(nid))),
				"tier": tier_of(nid),
				"live": on_chain(line_key, nid),
			})
		return out
	for step: Dictionary in _walk_chain(line_root(line_key)):
		var nid := String(step["node"])
		out.append({"node": nid, "name_zh": node_name(nid), "tier": tier_of(nid), "live": true})
	return out


## 链尾标注（实拍的「(付费)」）；该线没有实拍数据时返回空串。
static func chain_paid_note(line_key: String) -> String:
	_load()
	var block: Dictionary = _data.get("display_chain", {}).get("lines", {})
	return String((block.get(line_key, {}) as Dictionary).get("paid_note", ""))


## 5 级 A/B 技能（标题/描述/价格），数据来自 tiers.json[line].upgrade_tree.nodes
static func skill_levels(line_key: String) -> Array:
	_load()
	var t: Dictionary = _tiers.get(line_key, {})
	var tree: Dictionary = t.get("upgrade_tree", {})
	var rows: Array = tree.get("nodes", [])
	var out: Array = []
	for i in rows.size():
		var row: Dictionary = rows[i]
		var a: Dictionary = row.get("A", {})
		var b: Dictionary = row.get("B", {})
		out.append({
			"level": i,
			"cost": skill_cost(i),
			"ack": {"title": String(a.get("title", "")), "desc": String(a.get("desc", ""))},
			"b": {"title": String(b.get("title", "")), "desc": String(b.get("desc", ""))},
		})
	return out


## 存档串 "0/0/0/0/0" → [0,0,0,0,0]（0=未选 / 1=A / 2=B，编码属本实现，todo）
static func parse_line_progress(raw: String) -> Array:
	var out: Array = []
	for seg: String in raw.split("/", false):
		out.append(int(seg))
	while out.size() < max_skill_level():
		out.append(PICK_NONE)
	if out.size() > max_skill_level():
		out.resize(max_skill_level())
	return out


static func line_progress_string(progress: Array) -> String:
	var parts: PackedStringArray = []
	for i: int in range(max_skill_level()):
		var v := int(progress[i]) if i < progress.size() else PICK_NONE
		parts.append(str(v))
	return "/".join(parts)


static func new_line_progress() -> Array:
	var out: Array = []
	for i: int in range(max_skill_level()):
		out.append(PICK_NONE)
	return out


## 该级是否可选：前一级必须已选（顺序解锁，原版 5 级逐级开）
static func can_choose(progress: Array, level_index: int) -> bool:
	if level_index < 0 or level_index >= max_skill_level():
		return false
	for i in range(level_index):
		if i >= progress.size() or int(progress[i]) == PICK_NONE:
			return false
	return true


## 选技能：返回 {ok, progress, cost, reason}。不改入参。
static func choose_skill(progress: Array, line_key: String, level_index: int,
		branch: String, gold: int) -> Dictionary:
	var p: Array = []
	for v in progress:
		p.append(int(v))
	while p.size() < max_skill_level():
		p.append(PICK_NONE)
	if not can_choose(p, level_index):
		return {"ok": false, "reason": "locked", "progress": p, "cost": 0}
	if int(p[level_index]) != PICK_NONE:
		return {"ok": false, "reason": "already_chosen", "progress": p, "cost": 0}
	var br := branch.to_upper()
	if br != "A" and br != "B":
		return {"ok": false, "reason": "bad_branch", "progress": p, "cost": 0}
	var rows := skill_levels(line_key)
	if rows.is_empty() or level_index >= rows.size():
		return {"ok": false, "reason": "no_data", "progress": p, "cost": 0}
	var cost := skill_cost(level_index)
	if gold < cost:
		return {"ok": false, "reason": "no_gold", "progress": p, "cost": cost}
	p[level_index] = PICK_A if br == "A" else PICK_B
	return {"ok": true, "reason": "", "progress": p, "cost": cost}


## 已投入等级数（原版 UpgradeClassManager.GetUpgradeCount / totalUpgradeCount）
static func invested(progress: Array) -> int:
	var n := 0
	for v in progress:
		if int(v) != PICK_NONE:
			n += 1
	return n


# ────────────────────────────── UpgradeClassSave ──────────────────────────────

## 25 组 "{LINE}_SKILL_{n}_{A|B},False,..." → {line: {level: picked}}
static func parse_skill_table(raw: String) -> Array:
	var out: Array = []
	if raw.is_empty():
		return out
	for seg: String in raw.split("|", false):
		var bits := seg.split(",", false)
		if bits.is_empty():
			continue
		var token := String(bits[0])
		var picked := ""
		if token.ends_with("_A") or token.ends_with("_B"):
			picked = token.substr(token.length() - 1, 1)
		var line := ""
		var level := 0
		var skill_idx := token.find("_SKILL_")
		if skill_idx > 0:
			line = token.substr(0, skill_idx)
			var rest := token.substr(skill_idx + 7)
			var cut := rest.find("_")
			level = int(rest.substr(0, cut)) if cut > 0 else int(rest)
		out.append({
			"line": line,
			"level": level,
			"picked": picked,
			"unlocked": bits.size() > 1 and String(bits[1]).strip_edges().to_lower() == "true",
			"raw": token,
		})
	return out


## 由 {line: progress[]} 生成 25 组存档串（顺序固定：线顺序 × 1..5 级）
static func build_skill_table(progress_map: Dictionary, line_order: Array = LINE_KEYS) -> String:
	var segs: PackedStringArray = []
	for line_key: String in line_order:
		var cls := line_save_class_name(line_key)
		var prog: Array = progress_map.get(line_key, new_line_progress())
		for i: int in range(max_skill_level()):
			var pick := int(prog[i]) if i < prog.size() else PICK_NONE
			var a_unlocked := "True" if pick == PICK_A else "False"
			var b_unlocked := "True" if pick == PICK_B else "False"
			segs.append("%s_SKILL_%d_B,%s,%s_SKILL_%d_A,%s,%s" % [
				cls, i + 1, b_unlocked, cls, i + 1, a_unlocked,
				"True" if pick == PICK_B else "False",
			])
	return "|".join(segs)


## 五条线的 UpgradeXxx 存档串（"0/0/0/0/0"）
static func line_save_dict(progress_map: Dictionary) -> Dictionary:
	var d := {}
	for line_key: String in line_keys():
		var prog: Array = progress_map.get(line_key, new_line_progress())
		d[line_save_key(line_key)] = line_progress_string(prog)
	return d


static func progress_from_line_save_dict(raw: Dictionary) -> Dictionary:
	var out := {}
	for line_key: String in line_keys():
		var key := line_save_key(line_key)
		out[line_key] = parse_line_progress(String(raw.get(key, "0/0/0/0/0")))
	return out


# ────────────────────────────── 图集 ──────────────────────────────

static func sprite(group: String, key: String) -> Array:
	_load()
	var sp: Dictionary = _data.get("sprites", {})
	var g: Dictionary = sp.get(group, {})
	if g.has(key):
		return g[key]
	return []


static func atlas_path() -> String:
	_load()
	return String(_data.get("sprites", {}).get("atlas", "res://assets/ui/ClassAdvAtlas.png"))
