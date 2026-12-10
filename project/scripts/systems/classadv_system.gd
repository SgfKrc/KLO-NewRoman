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
## DLC-1 §5.7：十杰覆写 / 独有职业 / 进化轨全部由 Overlay 提供（units_override + signature_classes
## + hero_evolutions），本系统只做「读取 + 追加分支」，原版 47 节点链一个字节都不改。
const RecruitmentSystem := preload("res://scripts/systems/recruitment_system.gd")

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

## 原版 47 节点表（**不合并** sig_*；`nodes()` 的 size 恒为 47，既有测试口径不变）。
static func nodes() -> Dictionary:
	_load()
	return _data.get("nodes", {})


## 生效视图 = 原版 47 节点 + DLC 十杰独有职业（sig_*，仅 DLC 开启时）。
## DLC 关闭 → 返回原版表本身（引用相等）。
static func nodes_view(dlc: Dictionary = {}) -> Dictionary:
	var base := nodes()
	var sig := RecruitmentSystem.signature_classes(_dlc_of(dlc))
	if sig.is_empty():
		return base
	var out: Dictionary = base.duplicate(true)
	for key: String in sig.keys():
		var e = sig[key]
		if e is Dictionary:
			out[key] = _sig_node(key, e as Dictionary)
	return out


## signature_classes 条目 → classadv 节点结构（供 nodes_view / 界面统一读取）
static func _sig_node(class_id: String, e: Dictionary) -> Dictionary:
	return {
		"id": class_id,
		"enum": "Signature",
		"tier": int(e.get("tier", 3)),
		"category": int(e.get("category", 0)),
		"name_en": String(e.get("name_en", class_id)),
		"name_zh": String(e.get("name_zh", class_id)),
		"advClasses": [],
		"kind": "signature",
		"tier_label_zh": String(e.get("tier_label_zh", "T%d" % int(e.get("tier", 3)))),
		"star": bool(e.get("star", false)),
		"hero_id": String(e.get("hero_id", "")),
		"from_class": String(e.get("from_class", "")),
		"classStatBonuses": e.get("classStatBonuses", {}),
		"passive": e.get("passive", {}),
	}


## 节点查询：原版优先（47 条零开销），未命中再看 DLC 独有职业；DLC 关闭 → 与原实现完全一致。
static func get_node(class_id: String, dlc: Dictionary = {}) -> Dictionary:
	var n = nodes().get(class_id, null)
	if n is Dictionary:
		return n
	var sig := RecruitmentSystem.signature_class(class_id, _dlc_of(dlc))
	if not sig.is_empty():
		return _sig_node(class_id, sig)
	return {}


static func has_node(class_id: String, dlc: Dictionary = {}) -> bool:
	return not get_node(class_id, dlc).is_empty()


static func adv_of(class_id: String, dlc: Dictionary = {}) -> Array:
	return get_node(class_id, dlc).get("advClasses", [])


static func tier_of(class_id: String, dlc: Dictionary = {}) -> int:
	return int(get_node(class_id, dlc).get("tier", 0))


static func next_tier(class_id: String, dlc: Dictionary = {}) -> int:
	var t := tier_of(class_id, dlc)
	return t + 1 if not adv_of(class_id, dlc).is_empty() else 0


## 阶位显示名：DLC 独有职业带 tier_label_zh（T3★），原版走 T%d。
static func tier_label(class_id: String, dlc: Dictionary = {}) -> String:
	var n := get_node(class_id, dlc)
	var lbl := String(n.get("tier_label_zh", ""))
	return lbl if not lbl.is_empty() else "T%d" % int(n.get("tier", 0))


static func node_name(class_id: String, zh: bool = true, dlc: Dictionary = {}) -> String:
	var n := get_node(class_id, dlc)
	if n.is_empty():
		return class_id
	return String(n.get("name_zh", n.get("name_en", class_id))) if zh else String(n.get("name_en", class_id))


## 当前单位 → 可选进阶目标（含是否满足条件）。unit: {unit_id, level, tier, kurestal}
## DLC-1 §5.7：单位是十杰实例、且当前职业 = 该英雄 hero_evolutions.from_class 时，
## 在原有分支之后**追加**一条 sig_* 专属分支（金色，50/80 圣晶 + Lv6/Lv8 + 技能 ≥3 + gate）。
## DLC 关闭 / 非十杰 → 返回结构与顺序与原实现逐字一致。
static func advance_options(unit: Dictionary, dlc: Dictionary = {}) -> Array:
	var d := _dlc_of(dlc)
	var uid := String(unit.get("unit_id", ""))
	var out: Array = []
	for target: String in adv_of(uid, d):
		out.append(_base_option(unit, uid, target, d))
	var sig_opt := signature_option(unit, d)
	if not sig_opt.is_empty():
		out.append(sig_opt)
	return out


## 原版单条分支（逐字保留原 advance_options 的字段与判定顺序）
static func _base_option(unit: Dictionary, uid: String, target: String, d: Dictionary) -> Dictionary:
	var cost := advance_cost(int(unit.get("tier", tier_of(uid, d))))
	var ok_level := int(unit.get("level", 1)) >= level_requirement()
	var ok_kur := int(unit.get("kurestal", 0)) >= cost
	var reason := ""
	if not ok_level:
		reason = "level"
	elif not ok_kur:
		reason = "kurestal"
	return {
		"id": target,
		"name_zh": node_name(target, true, d),
		"name_en": node_name(target, false, d),
		"tier": tier_of(target, d),
		"cost": cost,
		"ok": reason.is_empty(),
		"reason": reason,
	}


## 十杰专属分支（不满足条件时也返回条目，带 reason 供界面置灰）。
## 单位不是十杰 / 当前职业不是该英雄的 from_class / DLC 关闭 → {}（不追加）。
static func signature_option(unit: Dictionary, d: Dictionary) -> Dictionary:
	var inst := RecruitmentSystem.hero_instance_of_unit(unit, d)
	if inst.is_empty():
		return {}
	var ev := RecruitmentSystem.hero_evolution(d, inst)
	if ev.is_empty():
		return {}
	var uid := String(unit.get("unit_id", ""))
	if uid != String(ev.get("from_class", "")):
		return {}
	var to_id := String(ev.get("to_class", ""))
	var sig := RecruitmentSystem.signature_class(to_id, d)
	var cost := int(ev.get("kurestal", 50))
	var need_level := int(ev.get("required_level", 6))
	var need_skill := int(ev.get("required_skill_level", 3))
	var reason := ""
	if int(unit.get("level", 1)) < need_level:
		reason = "level"
	elif int(unit.get("kurestal", 0)) < cost:
		reason = "kurestal"
	else:
		var sk := _unit_skill_level(unit)
		if sk >= 0 and sk < need_skill:
			reason = "skill"
		elif _gate_state(unit, ev) == false:
			reason = "gate"
	return {
		"id": to_id,
		"name_zh": String(sig.get("name_zh", to_id)),
		"name_en": String(sig.get("name_en", to_id)),
		"tier": int(ev.get("tier_to", 3)),
		"tier_label_zh": String(sig.get("tier_label_zh", "T3")),
		"cost": cost,
		"currency": "kurestal",
		"ok": reason.is_empty(),
		"reason": reason,
		"signature": true,
		"hero_id": String(ev.get("hero_id", "")),
		"instance": inst,
		"track": String(ev.get("track", "")),
		"required_level": need_level,
		"required_skill_level": need_skill,
		"gift": ev.get("gift_stats", {}),
		"gate": ev.get("gate", {}),
		"gate_ok": _gate_state(unit, ev),
		"passive": sig.get("passive", {}),
		"classStatBonuses": sig.get("classStatBonuses", {}),
		"text_zh": String(ev.get("text_zh", "")),
	}


## 单位技能级：unit.skill_level / unit.invested 任一给出时用，均未给出返回 -1（未知 = 不阻塞）。
static func _unit_skill_level(unit: Dictionary) -> int:
	for key: String in ["skill_level", "invested", "class_skill_level"]:
		if unit.has(key) and unit.get(key) != null:
			return int(unit[key])
	return -1


## gate 校验：unit.ctx（或 gate_ctx）提供条件上下文时才判定；未提供 → null（不阻塞）。
## 返回 true=满足 / false=不满足 / null=未校验。
static func _gate_state(unit: Dictionary, ev: Dictionary) -> Variant:
	var ctx = unit.get("ctx", null)
	if ctx == null:
		ctx = unit.get("gate_ctx", null)
	if not (ctx is Dictionary) or (ctx as Dictionary).is_empty():
		return null
	var req = ev.get("gate", null)
	if not (req is Dictionary) or (req as Dictionary).is_empty():
		return true
	var chk := RecruitmentSystem.check_requirements(req as Dictionary, ctx)
	return bool(chk["ok"])


## 进阶：只改 unit_id/tier（等级与四维保留，对齐 UpgradeTo），Kurestal 由调用方扣。
## DLC-1 §5.7：target 命中十杰独有职业时走签名分支——扣 50/80 圣晶 + 觉醒礼赠（+12/+8/+5）。
## ctx（可选）提供 gate 上下文时才校验势力 / 遗迹 / 联赛条件；不提供则只校验等级/圣晶/技能。
static func advance(unit: Dictionary, target_id: String, dlc: Dictionary = {},
		ctx: Dictionary = {}) -> Dictionary:
	var d := _dlc_of(dlc)
	var sig_hit := _signature_advance(unit, target_id, d, ctx)
	if not sig_hit.is_empty():
		return sig_hit
	var uid := String(unit.get("unit_id", ""))
	var allowed := adv_of(uid, d)
	if not allowed.has(target_id):
		return {"ok": false, "reason": "not_allowed", "unit": unit.duplicate(true), "cost": 0}
	var cost := advance_cost(int(unit.get("tier", tier_of(uid, d))))
	var need_level := level_requirement()
	if int(unit.get("level", 1)) < need_level:
		return {"ok": false, "reason": "level", "unit": unit.duplicate(true), "cost": cost}
	if int(unit.get("kurestal", 0)) < cost:
		return {"ok": false, "reason": "kurestal", "unit": unit.duplicate(true), "cost": cost}
	var u := unit.duplicate(true)
	u["unit_id"] = target_id
	u["tier"] = tier_of(target_id, d)
	u["kurestal"] = int(unit.get("kurestal", 0)) - cost
	return {"ok": true, "reason": "", "unit": u, "cost": cost}


## 十杰专属进阶（A 轨 T2→T3 / B 轨 T3→T3★）。不匹配 → {}（回落原版路径）。
## 校验顺序（与原版一致：等级 → 货币 → 追加条件）：level → kurestal → skill → gate。
static func _signature_advance(unit: Dictionary, target_id: String, d: Dictionary,
		ctx: Dictionary) -> Dictionary:
	var inst := RecruitmentSystem.hero_instance_of_unit(unit, d)
	if inst.is_empty():
		return {}
	var ev := RecruitmentSystem.hero_evolution(d, inst)
	if ev.is_empty():
		return {}
	if String(ev.get("to_class", "")) != target_id:
		return {}
	if String(unit.get("unit_id", "")) != String(ev.get("from_class", "")):
		return {}
	var cost := int(ev.get("kurestal", 50))
	var need_level := int(ev.get("required_level", 6))
	var need_skill := int(ev.get("required_skill_level", 3))
	var base := {
		"ok": false,
		"unit": unit.duplicate(true),
		"cost": cost,
		"signature": true,
		"hero_id": String(ev.get("hero_id", "")),
		"instance": inst,
		"track": String(ev.get("track", "")),
		"target": target_id,
		"currency": "kurestal",
	}
	if int(unit.get("level", 1)) < need_level:
		base["reason"] = "level"
		return base
	if int(unit.get("kurestal", 0)) < cost:
		base["reason"] = "kurestal"
		return base
	var sk := _unit_skill_level(unit)
	if sk >= 0 and sk < need_skill:
		base["reason"] = "skill"
		return base
	# gate：显式 ctx 才校验（调用方没给上下文 = 由界面/上层保证）
	var gate_req = ev.get("gate", null)
	if not ctx.is_empty() and gate_req is Dictionary and not (gate_req as Dictionary).is_empty():
		var chk := RecruitmentSystem.check_requirements(gate_req as Dictionary, ctx)
		if not bool(chk["ok"]):
			base["reason"] = "gate"
			base["missing"] = chk["missing"]
			return base
	var gift = ev.get("gift_stats", {})
	var u := unit.duplicate(true)
	if gift is Dictionary:
		for k: String in ["str", "agi", "int", "sta"]:
			if u.has(k):
				u[k] = int(u[k]) + int((gift as Dictionary).get(k, 0))
	u["unit_id"] = target_id
	u["tier"] = int(ev.get("tier_to", 3))
	u["kurestal"] = int(unit.get("kurestal", 0)) - cost
	u["hero_id"] = String(ev.get("hero_id", ""))
	u["signature_class"] = target_id
	u["awakened"] = true
	return {
		"ok": true,
		"reason": "",
		"unit": u,
		"cost": cost,
		"gift": gift if gift is Dictionary else {},
		"signature": true,
		"hero_id": String(ev.get("hero_id", "")),
		"instance": inst,
		"track": String(ev.get("track", "")),
		"target": target_id,
		"currency": "kurestal",
	}


# ────────────────────────────── DLC 十杰面板 ──────────────────────────────

## ContentDB 生效视图：显式 dlc 优先；省略时尝试 /root/ContentDB（DLC 关闭 → {}）。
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


## 十杰面板行（图鉴「帝国十杰」页）：每行一个英雄，含独有职业 / 11 项加成 / 被动 / 进化轨。
## 顺序 = units_override 顺序；DLC 关闭 → []（界面据此不建十杰页）。
static func hero_panel(dlc: Dictionary = {}) -> Array:
	var d := _dlc_of(dlc)
	if not RecruitmentSystem.has_dlc_heroes(d):
		return []
	var out: Array = []
	for inst: String in RecruitmentSystem.hero_instance_ids(d):
		var ov := RecruitmentSystem.hero_override(inst, d)
		var ev := RecruitmentSystem.hero_evolution(d, inst)
		var sig := RecruitmentSystem.signature_class(String(ov.get("signature_class", "")), d)
		out.append({
			"instance": inst,
			"hero_id": String(ov.get("hero_id", "")),
			"name_zh": String(ov.get("name_zh", inst)),
			"title_zh": String(ov.get("title_zh", "")),
			"signature_class": String(ov.get("signature_class", "")),
			"signature_name_zh": String(sig.get("name_zh", sig.get("name_en", ""))),
			"tier": int(sig.get("tier", 0)),
			"tier_label_zh": String(sig.get("tier_label_zh", "")),
			"line": String(sig.get("line", "")),
			"category": int(sig.get("category", -1)),
			"stats": ov.get("fixed_stats", {}),
			"passive": sig.get("passive", ov.get("passive", {})),
			"classStatBonuses": sig.get("classStatBonuses", {}),
			"track": String(ev.get("track", "")),
			"required_level": int(ev.get("required_level", 0)),
			"cost": int(ev.get("kurestal", 0)),
			"gift": ev.get("gift_stats", {}),
			"gate_text_zh": String(ev.get("text_zh", "")),
			"faction_zh": String(ov.get("faction_zh", "")),
			"from_class": String(ov.get("of_class", "")),
		})
	return out


## 十杰计数（面板标题 / 完成度用）：{total, recruited, awakened}。DLC 关闭 → 全 0。
static func hero_panel_summary(dlc: Dictionary = {}, saved: Dictionary = {}) -> Dictionary:
	var rows := hero_panel(dlc)
	var recruited := 0
	var awakened := 0
	for r: Dictionary in rows:
		var st = saved.get(String(r["hero_id"]), null)
		if not (st is Dictionary):
			continue
		if bool((st as Dictionary).get("recruited", false)):
			recruited += 1
		if bool((st as Dictionary).get("awakened", false)):
			awakened += 1
	return {"total": rows.size(), "recruited": recruited, "awakened": awakened}


## 一次进阶/招募后把十杰状态写进存档字典（缺键补齐，不覆盖其它英雄）。
## 返回写入后的字典（深拷贝），调用方 SaveSystem.data["dlc_heroes"] = 结果。
static func record_hero_state(saved: Dictionary, hero_id: String, patch: Dictionary) -> Dictionary:
	var out: Dictionary = saved.duplicate(true)
	if hero_id.is_empty():
		return out
	var cur: Dictionary = {}
	var prev = out.get(hero_id, null)
	if prev is Dictionary:
		cur = (prev as Dictionary).duplicate(true)
	for k: String in patch.keys():
		cur[k] = patch[k]
	out[hero_id] = cur
	return out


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
