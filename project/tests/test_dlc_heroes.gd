extends SceneTree
## DLC-1《魔幻神罗》第六步测试：帝国十杰 + 独有职业接入（docs/dlc-magna-germania.md §5.7）
##   godot --headless --path <project> --script res://tests/test_dlc_heroes.gd
##
## 覆盖：
##   1) 数据段：heroes_impl 四段（units_override / signature_classes / hero_evolutions /
##      recruitment_conditions 各 10 条），逐字段对齐 §5.7 十杰总表（名称 / 四维 / 招募费 / 势力 /
##      独有职业 / 被动 / 轨道 / 50·80 圣晶 / 礼赠 +12+8+5）；`heroes` 段原样保留
##   2) 覆写生效：effective_unit_override = units.json 原条目 + 覆写叠加；原版 units.json 一个字节不改；
##      DLC 关闭 → 返回原条目本身（引用相等）
##   3) 招募条件：activate_unique 条件不足 → ok=false + missing + state 不动；满足 → 激活 + 价格；
##      ctx 逐项判定（联赛 / 遗迹 / 声望 / 黑市 / 占领 / 圣晶 / 金币）；新增两个槽位在 DLC 下才映射
##   4) 独有职业面板：nodes() 仍 47、nodes_view 57、T3★ 阶标注、hero_panel 10 行 / 关闭 0 行；
##      图鉴 classdb.tscn 十杰页（DLC）10 卡 + 明细，关闭时无十杰页（47 职业原样）
##   5) 进化条件：A 轨 Lv6/50、B 轨 Lv8/80；level / kurestal / skill / gate 逐项失败原因；
##      成功 → 独有职业 id + tier + 扣圣晶 + 觉醒礼赠（主 +12 / 副 +8 / 其余 +5）
##   6) 关闭不变：DLC 关闭时 advance_options 不追加 sig、advance(target=sig) = not_allowed、
##      hero_panel 空、classdb 无十杰页、activate_unique 走原版语义

const RecruitmentSystem := preload("res://scripts/systems/recruitment_system.gd")
const ClassAdvSystem := preload("res://scripts/systems/classadv_system.gd")
const ClassDBSystem := preload("res://scripts/systems/classdb_system.gd")

const DLC_PATH := "res://data/dlc_magna_germania.json"
const UNITS_PATH := "res://data/units.json"
const RECRUIT_PATH := "res://data/recruitment.json"
const CLASSADV_PATH := "res://data/classadv.json"
const DLC_ID := "magna_germania"

const STAT_KEYS := [
	"physicalAtk", "physicalDef", "magicAtk", "magicDef", "maxHp",
	"knockbackPower", "knockBackResistance", "movement", "attackSpeed",
	"criticalDamage", "criticalRate",
]

## §5.7 十杰总表（逐字段核对用）：实例 id / hero_id / 中文名 / 独有职业 / 线·阶 / 四维 / 招募
const HEROES := [
	{"inst": "unique_quinsforth", "hero_id": "gotz", "name_zh": "铁手葛兹",
		"sig": "sig_gotz", "sig_zh": "帝国铁腕自由骑士", "track": "A", "tier": 3, "star": false,
		"of_class": "royal_knight", "stats": [38, 22, 12, 36], "price": 3200, "place": "forest"},
	{"inst": "premium_malzahra", "hero_id": "wallenstein", "name_zh": "华伦斯坦",
		"sig": "sig_wallenstein", "sig_zh": "波希米亚星象大元帅", "track": "B", "tier": 4, "star": true,
		"of_class": "battle_mage", "stats": [34, 32, 56, 40], "price": 5800, "place": "mountain"},
	{"inst": "android_guy", "hero_id": "prague_golem", "name_zh": "布拉格魔像",
		"sig": "sig_prague_golem", "sig_zh": "鲁道夫皇家炼金机神", "track": "B", "tier": 4, "star": true,
		"of_class": "android_guy", "stats": [45, 25, 30, 55], "price": 6500, "place": "city"},
	{"inst": "unique_corthello", "hero_id": "tilly", "name_zh": "蒂利伯爵",
		"sig": "sig_tilly", "sig_zh": "白蓝圣母苦修元帅", "track": "A", "tier": 3, "star": false,
		"of_class": "cleric", "stats": [18, 16, 44, 38], "price": 3500, "place": "urban"},
	{"inst": "unique_irvine", "hero_id": "schwarzenberg", "name_zh": "施瓦岑贝格",
		"sig": "sig_schwarzenberg", "sig_zh": "霍亨索伦红鹰火铳督军", "track": "A", "tier": 3,
		"star": false, "of_class": "ranger", "stats": [36, 34, 18, 22], "price": 3800, "place": "city"},
	{"inst": "unique_tybolt", "hero_id": "plauen", "name_zh": "普劳恩",
		"sig": "sig_plauen", "sig_zh": "条顿黑十字大团长", "track": "A", "tier": 3, "star": false,
		"of_class": "spearman", "stats": [42, 26, 14, 34], "price": 3600, "place": "forest"},
	{"inst": "unique_christabel", "hero_id": "valette", "name_zh": "瓦莱特",
		"sig": "sig_valette", "sig_zh": "医院八角十字审判统领", "track": "A", "tier": 3, "star": false,
		"of_class": "thief", "stats": [38, 54, 20, 32], "price": 3900, "place": "city"},
	{"inst": "premium_jeanne", "hero_id": "jeanne", "name_zh": "圣女让娜",
		"sig": "sig_jeanne", "sig_zh": "上日耳曼凯旋圣女冠军", "track": "B", "tier": 4, "star": true,
		"of_class": "champion", "stats": [57, 38, 40, 65], "price": 5500, "place": "city"},
	{"inst": "unique_katrine", "hero_id": "katrine", "name_zh": "卡特琳娜",
		"sig": "sig_katrine", "sig_zh": "古罗马雷霆重标枪统领", "track": "B", "tier": 4, "star": true,
		"of_class": "javelineer", "stats": [48, 42, 15, 35], "price": 4600, "place": "mountain"},
	{"inst": "unique_gustav", "hero_id": "gustav", "name_zh": "古斯塔夫",
		"sig": "sig_gustav", "sig_zh": "帝国金玺长城禁卫统领", "track": "B", "tier": 4, "star": true,
		"of_class": "royal_guard", "stats": [44, 28, 24, 62], "price": 5200, "place": "city"},
]

## 原版 units.json 里这些实例的旧值（覆写必须真的改掉，且文件本身不能被改）
const ORIGINALS := {
	"unique_quinsforth": {"name": "Quinsforth", "str": 27, "of_class": "knight"},
	"premium_malzahra": {"name": "Malzahra", "str": 30, "of_class": "battle_mage"},
	"android_guy": {"opaque": true},
	"unique_corthello": {"name": "Corthello", "str": 7, "of_class": "cleric"},
	"unique_irvine": {"name": "Irvine", "str": 33, "of_class": "ranger"},
	"unique_tybolt": {"name": "Tybolt", "str": 35, "of_class": "knight"},
	"unique_christabel": {"name": "Christabel", "str": 36, "of_class": "thief"},
	"premium_jeanne": {"name": "Jeanne", "str": 57, "of_class": "champion"},
	"unique_katrine": {"missing": true},
	"unique_gustav": {"missing": true},
}

var _fails := 0
var _dlc: Dictionary = {}


func _check(cond: bool, msg: String = "") -> void:
	if cond:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _initialize() -> void:
	_dlc = _load(DLC_PATH)
	_check(not _dlc.is_empty(), "DLC 数据文件缺失：%s" % DLC_PATH)
	_test_section_shape()
	_test_override_data_only()
	_test_recruitment_conditions()
	_test_signature_panel()
	_test_evolution()
	_test_requirements_engine()
	_test_disabled_noop()
	if _fails > 0:
		print("[TEST] dlc_heroes FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] dlc_heroes ALL PASS")
	_run_async()


# ────────────────────────────── 1. 数据段 ──────────────────────────────

func _impl() -> Dictionary:
	var impl = _dlc.get("heroes_impl", {})
	return impl if impl is Dictionary else {}


func _test_section_shape() -> void:
	var impl := _impl()
	_check(not impl.is_empty(), "dlc_magna_germania.json 缺少 heroes_impl 段")
	# 原有 heroes 段必须保留（不删）
	var heroes = _dlc.get("heroes", [])
	_check(heroes is Array and (heroes as Array).size() == 10, "原 heroes 段应保留 10 条")
	if heroes is Array:
		var ids: Array = []
		for h in heroes:
			if h is Dictionary:
				ids.append(String((h as Dictionary).get("id", "")))
		for row: Dictionary in HEROES:
			_check(ids.has(String(row["hero_id"])), "heroes 段应保留 hero_id=%s" % String(row["hero_id"]))
	# 四段各 10 条
	for key: String in ["units_override", "signature_classes", "hero_evolutions", "recruitment_conditions"]:
		var seg = impl.get(key, null)
		_check(seg is Dictionary, "heroes_impl.%s 应是字典" % key)
		if seg is Dictionary:
			_check((seg as Dictionary).size() == 10, "heroes_impl.%s 应 10 条，实际 %d" % [key, (seg as Dictionary).size()])
	# _meta 声明与实际一致
	var meta: Dictionary = impl.get("_meta", {})
	var counts: Dictionary = meta.get("counts", {})
	for key: String in ["units_override", "signature_classes", "hero_evolutions", "recruitment_conditions"]:
		_check(int(counts.get(key, -1)) == 10, "_meta.counts.%s 应为 10" % key)
	var news: Array = counts.get("new_instances", [])
	_check(news.has("unique_katrine") and news.has("unique_gustav"),
		"_meta.counts.new_instances 应声明两个新增实例")
	# 逐杰：覆写 / 独有职业 / 进化 / 招募条件全部对上 §5.7
	var units: Dictionary = impl.get("units_override", {})
	var sigs: Dictionary = impl.get("signature_classes", {})
	var evs: Dictionary = impl.get("hero_evolutions", {})
	var conds: Dictionary = impl.get("recruitment_conditions", {})
	for row: Dictionary in HEROES:
		var inst := String(row["inst"])
		var hero_id := String(row["hero_id"])
		var ov: Dictionary = units.get(inst, {})
		_check(not ov.is_empty(), "%s 缺 units_override 条目" % inst)
		if ov.is_empty():
			continue
		_check(String(ov.get("hero_id", "")) == hero_id, "%s.hero_id 应为 %s" % [inst, hero_id])
		_check(String(ov.get("name_zh", "")) == String(row["name_zh"]),
			"%s.name_zh 应为「%s」，实际「%s」" % [inst, String(row["name_zh"]), String(ov.get("name_zh", ""))])
		_check(String(ov.get("of_class", "")) == String(row["of_class"]),
			"%s.of_class 应为 %s（A 轨 T2 精英 / B 轨 T3）" % [inst, String(row["of_class"])])
		var st: Array = row["stats"]
		for i in 4:
			var k: String = ["str", "agi", "int", "sta"][i]
			_check(int(ov.get(k, -1)) == int(st[i]), "%s.%s 应为 %d（§5.7 固定四维）" % [inst, k, int(st[i])])
			_check(int((ov.get("fixed_stats", {}) as Dictionary).get(k, -1)) == int(st[i]),
				"%s.fixed_stats.%s 应为 %d" % [inst, k, int(st[i])])
		_check(int(ov.get("recruit_price", 0)) == int(row["price"]),
			"%s.recruit_price 应为 %d" % [inst, int(row["price"])])
		_check(String(ov.get("recruit_place", "")) == String(row["place"]),
			"%s.recruit_place 应为 %s" % [inst, String(row["place"])])
		_check(String(ov.get("signature_class", "")) == String(row["sig"]), "%s.signature_class 应为 %s" % [inst, String(row["sig"])])
		_check(int(ov.get("rarity", 0)) == 3, "%s 独特英雄 rarity 应为 3" % inst)
		_check(String(ov.get("quote_zh", "")).strip_edges().length() >= 6, "%s 缺少中文台词" % inst)
		var passive: Dictionary = ov.get("passive", {})
		_check(not String(passive.get("name_zh", "")).is_empty(), "%s 缺少专属被动名" % inst)
		_check(String(passive.get("description_zh", "")).strip_edges().length() >= 8, "%s 被动描述过短" % inst)
		_check((ov.get("classStatBonuses", {}) as Dictionary).size() == 11, "%s 入队职业应带 11 项加成" % inst)
		# 独有职业
		var sig: Dictionary = sigs.get(String(row["sig"]), {})
		_check(not sig.is_empty(), "%s 缺 signature_classes 条目" % String(row["sig"]))
		if not sig.is_empty():
			_check(String(sig.get("name_zh", "")) == String(row["sig_zh"]),
				"%s.name_zh 应为「%s」" % [String(row["sig"]), String(row["sig_zh"])])
			_check(String(sig.get("hero_id", "")) == hero_id, "%s.hero_id 应为 %s" % [String(row["sig"]), hero_id])
			_check(String(sig.get("from_class", "")) == String(row["of_class"]), "%s.from_class 应 = 入队职业" % String(row["sig"]))
			_check(int(sig.get("tier", 0)) == int(row["tier"]), "%s.tier 应为 %d" % [String(row["sig"]), int(row["tier"])])
			_check(bool(sig.get("star", false)) == bool(row["star"]), "%s.star 应 = %s" % [String(row["sig"]), str(bool(row["star"]))])
			_check(String(sig.get("tier_label_zh", "")) == ("T3★" if bool(row["star"]) else "T3"),
				"%s.tier_label_zh 应为 T3★/T3" % String(row["sig"]))
			# 11 项加成齐全（键集合完全一致，且不是全 0）
			var bonus: Dictionary = sig.get("classStatBonuses", {})
			var keys: Array = bonus.keys()
			keys.sort()
			var want := STAT_KEYS.duplicate()
			want.sort()
			_check(keys == want, "%s.classStatBonuses 应恰好 11 项（%s）" % [String(row["sig"]), str(keys)])
			var total := 0
			for k: String in STAT_KEYS:
				total += int(bonus.get(k, 0))
			_check(total > 0, "%s.classStatBonuses 不应全 0" % String(row["sig"]))
			var sp: Dictionary = sig.get("passive", {})
			_check(not String(sp.get("name_zh", "")).is_empty(), "%s 缺专属被动名" % String(row["sig"]))
			_check(float(sig.get("train_xp_bonus", 0.0)) > 0.0, "%s 应有专属训练 +20%% 经验" % String(row["sig"]))
		# 进化
		var ev: Dictionary = evs.get(inst, {})
		_check(not ev.is_empty(), "%s 缺 hero_evolutions 条目" % inst)
		if not ev.is_empty():
			var track := String(row["track"])
			_check(String(ev.get("track", "")) == track, "%s.track 应为 %s" % [inst, track])
			_check(String(ev.get("from_class", "")) == String(row["of_class"]), "%s.from_class 应 = 入队职业" % inst)
			_check(String(ev.get("to_class", "")) == String(row["sig"]), "%s.to_class 应为 %s" % [inst, String(row["sig"])])
			var want_level := 6 if track == "A" else 8
			var want_cost := 50 if track == "A" else 80
			_check(int(ev.get("required_level", 0)) == want_level,
				"%s（%s 轨）required_level 应为 %d" % [inst, track, want_level])
			_check(int(ev.get("required_skill_level", 0)) == 3, "%s 技能门槛应为 3 级" % inst)
			_check(int(ev.get("kurestal", 0)) == want_cost,
				"%s（%s 轨）应扣 %d 圣晶" % [inst, track, want_cost])
			_check(int(ev.get("tier_from", 0)) == (2 if track == "A" else 3), "%s.tier_from 应对" % inst)
			_check(int(ev.get("tier_to", 0)) == int(row["tier"]), "%s.tier_to 应为 %d" % [inst, int(row["tier"])])
			# 礼赠：主 +12 / 副 +8 / 其余 +5（恰好一个 12、一个 8、两个 5）
			var gift: Dictionary = ev.get("gift_stats", {})
			var c12 := 0
			var c8 := 0
			var c5 := 0
			for k: String in ["str", "agi", "int", "sta"]:
				var g := int(gift.get(k, 0))
				if g == 12:
					c12 += 1
				elif g == 8:
					c8 += 1
				elif g == 5:
					c5 += 1
			_check(c12 == 1 and c8 == 1 and c5 == 2,
				"%s 礼赠应为 主+12 / 副+8 / 其余+5，实际 %s" % [inst, str(gift)])
			# 主属性 = 四维最大
			var best := -1
			var best_k := ""
			for k: String in ["str", "agi", "int", "sta"]:
				if int(gift.get(k, 0)) == 12:
					best_k = k
			for k: String in ["str", "agi", "int", "sta"]:
				if int((row["stats"] as Array)[["str", "agi", "int", "sta"].find(k)]) > best:
					best = int((row["stats"] as Array)[["str", "agi", "int", "sta"].find(k)])
			_check(best_k != "" and int((row["stats"] as Array)[["str", "agi", "int", "sta"].find(best_k)]) == best,
				"%s 礼赠主属性应加在四维最高项上（实际 %s）" % [inst, best_k])
			_check((ev.get("gate", {}) as Dictionary).size() > 0, "%s 进化应有 gate（势力 / 遗迹 / 联赛）" % inst)
		# 招募条件
		var cond: Dictionary = conds.get(inst, {})
		_check(not cond.is_empty(), "%s 缺 recruitment_conditions 条目" % inst)
		if not cond.is_empty():
			_check(int(cond.get("gold", 0)) == int(row["price"]), "%s 招募条件 gold 应与 recruit_price 一致" % inst)
			_check(String(cond.get("place", "")) == String(row["place"]), "%s 招募地点应为 %s" % [inst, String(row["place"])])
			_check((cond.get("requires", {}) as Dictionary).size() > 0, "%s 应有 requires 条件" % inst)
	print("[TEST] dlc_heroes section_shape ok (4 段 × 10 条 / 11 项加成 / A·B 轨 / 礼赠)")


# ────────────────────────────── 2. 覆写（纯数据部分） ──────────────────────────────

func _test_override_data_only() -> void:
	var impl := _impl()
	var units: Dictionary = impl.get("units_override", {})
	# 两个新增实例在原版 units.json 里不存在
	var plain := _load(UNITS_PATH)
	for inst: String in ["unique_katrine", "unique_gustav"]:
		_check(not plain.has(inst), "原版 units.json 不应有 %s（覆写表新增）" % inst)
		_check(units.has(inst), "units_override 应有 %s" % inst)
	# 原版 units.json 文件内容一字不改（覆写只在 Overlay 里）
	for inst: String in ["unique_quinsforth", "unique_tybolt", "unique_corthello"]:
		var orig = plain.get(inst, null)
		_check(orig is Dictionary, "原版 units.json 应有 %s" % inst)
		if orig is Dictionary:
			_check(String((orig as Dictionary).get("name", "")) == String((ORIGINALS[inst] as Dictionary).get("name", "")),
				"原版 %s.name 不应被改（Overlay 不写原文件）" % inst)
	var units_bytes := FileAccess.get_file_as_string(UNITS_PATH)
	_check(units_bytes.contains("\"of_class\": \"knight\""), "原版 units.json 仍应保留 of_class=knight（未被 DLC 覆写）")
	# hero_instance_of_unit 三种来源
	var by_unique := RecruitmentSystem.hero_instance_of_unit(
		{"unit_id": "royal_knight", "unique": {"unit_id": "unique_quinsforth"}}, _dlc)
	_check(by_unique == "unique_quinsforth", "unique.unit_id 应识别为实例子 id")
	var by_hero := RecruitmentSystem.hero_instance_of_unit(
		{"unit_id": "sig_gotz", "hero_id": "gotz"}, _dlc)
	_check(by_hero == "unique_quinsforth", "hero_id 应能反查实例 id")
	var by_class := RecruitmentSystem.hero_instance_of_unit({"unit_id": "unique_tybolt"}, _dlc)
	_check(by_class == "unique_tybolt", "unit_id 直接是实例 id 时应识别")
	_check(RecruitmentSystem.hero_instance_of_unit({"unit_id": "knight"}, _dlc) == "",
		"普通职业不应被识别成十杰")
	_check(RecruitmentSystem.hero_instance_of_unit({"unit_id": "unique_tybolt"}, {}) == "",
		"DLC 关闭时不应识别十杰")
	print("[TEST] dlc_heroes override_data ok (新增 2 实例 / 原版 units.json 不动 / 三种识别)")


# ────────────────────────────── 3. 招募条件 ──────────────────────────────

func _test_recruitment_conditions() -> void:
	var st := RecruitmentSystem.new_state()
	# ① 条件不足：state 不动、ok=false、missing/price 齐全
	var bad := RecruitmentSystem.activate_unique(st, "unique_quinsforth", {}, _dlc)
	_check(not bool(bad["ok"]), "无 ctx 时条件不应满足")
	_check(String(bad["reason"]) == "condition", "条件不足 reason 应为 condition")
	_check((bad["missing"] as Array).size() > 0, "条件不足应给 missing 明细")
	_check(int(bad["price"]) == 3200, "条件不足也应带招募价 3200")
	_check((bad["state"] as Dictionary).get("unique_enabled", []).is_empty(),
		"条件不足时 state.unique_enabled 不应被改动")
	# ② 条件满足 → 激活 + hero_id/track/price
	var ctx := {
		"leagues": {"village": {"defeated": ["gotz"]}},
		"gold": 3200,
	}
	var good := RecruitmentSystem.activate_unique(st, "unique_quinsforth", ctx, _dlc)
	_check(bool(good["ok"]), "条件齐备后应激活成功")
	_check((good["state"] as Dictionary).get("unique_enabled", []).has("unique_quinsforth"),
		"激活后 unique_enabled 应含 unique_quinsforth")
	_check(String(good.get("hero_id", "")) == "gotz", "激活结果应带 hero_id=gotz")
	_check(String(good.get("track", "")) == "A", "激活结果应带 track=A")
	_check(int(good.get("price", 0)) == 3200, "激活结果应带 price=3200")
	# ③ 金币不足 → 只缺 gold
	var ctx_poor := {"leagues": {"village": {"defeated": ["gotz"]}}, "gold": 100}
	var poor := RecruitmentSystem.activate_unique(st, "unique_quinsforth", ctx_poor, _dlc)
	_check(not bool(poor["ok"]), "金币不足不应激活")
	var keys: Array = []
	for m in poor["missing"]:
		if m is Dictionary:
			keys.append(String((m as Dictionary).get("key", "")))
	_check(keys.has("gold"), "金币不足的 missing 应含 gold，实际 %s" % str(keys))
	# ④ hero_id / 原版槽位 field 作为入参也能对上实例
	var by_hero := RecruitmentSystem.activate_unique(st, "gotz", ctx, _dlc)
	_check(bool(by_hero["ok"]) and String(by_hero["unit_id"]) == "unique_quinsforth",
		"用 hero_id 激活应归一到实例 id")
	var by_slot := RecruitmentSystem.activate_unique(st, "uniqueLancerForest", ctx, _dlc)
	_check(bool(by_slot["ok"]) and String(by_slot["unit_id"]) == "unique_quinsforth",
		"用原版槽位 field 激活应归一到实例 id")
	# ⑤ 遗迹 / 声望 / 黑市 / 占领 条件
	var ctx_golem := {"dungeons": ["dungeon1"], "kurestal": 30, "gold": 6500}
	_check(bool(RecruitmentSystem.activate_unique(st, "android_guy", ctx_golem, _dlc)["ok"]),
		"D1 通关 + ≥30 圣晶 + 6500 金 应能招募布拉格魔像")
	_check(not bool(RecruitmentSystem.activate_unique(st, "android_guy",
		{"dungeons": ["dungeon1"], "kurestal": 29, "gold": 6500}, _dlc)["ok"]),
		"圣晶 29（<30）不应招募魔像")
	var ctx_tilly := {"reputation": {"shadow": 2}, "gold": 3500}
	_check(bool(RecruitmentSystem.activate_unique(st, "unique_corthello", ctx_tilly, _dlc)["ok"]),
		"医院 Respected 应能招募蒂利伯爵")
	_check(not bool(RecruitmentSystem.activate_unique(st, "unique_corthello",
		{"reputation": {"shadow": 1}, "gold": 3500}, _dlc)["ok"]),
		"医院 Friendly（<Respected）不应招募蒂利")
	var ctx_wallen := {"leagues": {"capital": {"defeated": ["wallenstein"]}},
		"market_trades": 3, "gold": 5800}
	_check(bool(RecruitmentSystem.activate_unique(st, "premium_malzahra", ctx_wallen, _dlc)["ok"]),
		"T2 联赛击败 + 黑市 3 次 应能招募华伦斯坦")
	_check(not bool(RecruitmentSystem.activate_unique(st, "premium_malzahra",
		{"leagues": {"capital": {"defeated": ["wallenstein"]}}, "market_trades": 2, "gold": 5800}, _dlc)["ok"]),
		"黑市 2 次（<3）不应招募华伦斯坦")
	var ctx_schw := {"territories": ["berlin"], "gold": 3800}
	_check(bool(RecruitmentSystem.activate_unique(st, "unique_irvine", ctx_schw, _dlc)["ok"]),
		"占领柏林（或新教 Respected）应能招募施瓦岑贝格")
	# ⑥ 新增两个槽位：DLC 下 unique_pool_of 才映射到新实例
	var mountain_dlc: Array = RecruitmentSystem.unique_pool_of("mountain", true, _dlc)
	var mountain_off: Array = RecruitmentSystem.unique_pool_of("mountain", true, {})
	var has_katrine := false
	for u: Dictionary in mountain_dlc:
		if String(u.get("unit_id", "")) == "unique_katrine":
			has_katrine = true
	_check(has_katrine, "DLC 下山地池应含 unique_katrine（原版 uniqueJavelineerMountain 未映射）")
	for u: Dictionary in mountain_off:
		_check(String(u.get("unit_id", "")) != "unique_katrine", "DLC 关闭时山地池不应含 unique_katrine")
	var city_dlc: Array = RecruitmentSystem.unique_pool_of("city", true, _dlc)
	var has_gustav := false
	for u: Dictionary in city_dlc:
		if String(u.get("unit_id", "")) == "unique_gustav":
			has_gustav = true
	_check(has_gustav, "DLC 下城市池应含 unique_gustav（原版 uniqueRoyalGuard 未映射）")
	# ⑦ 原版槽位总数口径不变：13 个登记、11 个可投放（关闭）
	_check(RecruitmentSystem.unique_list().size() == 13, "原版 13 个 unique 槽位应不变")
	var mapped_off := 0
	for pid: String in RecruitmentSystem.place_ids():
		mapped_off += RecruitmentSystem.unique_pool_of(pid, true, {}).size()
	_check(mapped_off == 11, "DLC 关闭时可投放槽位应仍为 11，实际 %d" % mapped_off)
	var mapped_dlc := 0
	for pid: String in RecruitmentSystem.place_ids():
		mapped_dlc += RecruitmentSystem.unique_pool_of(pid, true, _dlc).size()
	_check(mapped_dlc == 13, "DLC 开启时可投放槽位应补齐到 13，实际 %d" % mapped_dlc)
	# ⑧ hero_status 十杰列表（顺序 = units_override）
	var rows := RecruitmentSystem.hero_status(_dlc, st)
	_check(rows.size() == 10, "hero_status 应 10 条")
	if rows.size() == 10:
		_check(String((rows[0] as Dictionary)["instance"]) == "unique_quinsforth", "hero_status 首条应 unique_quinsforth")
		_check(not bool((rows[0] as Dictionary)["recruited"]), "空档首条应未招募")
	print("[TEST] dlc_heroes recruit_conditions ok (条件/价格/两新槽位/13 槽位口径)")


# ────────────────────────────── 4. 独有职业面板 ──────────────────────────────

func _test_signature_panel() -> void:
	# 原版 47 节点表不变
	_check(ClassAdvSystem.nodes().size() == 47, "classadv nodes() 应仍为 47")
	var view := ClassAdvSystem.nodes_view(_dlc)
	_check(view.size() == 57, "DLC 生效视图应为 47 + 10 = 57，实际 %d" % view.size())
	_check(is_same(ClassAdvSystem.nodes_view({}), ClassAdvSystem.nodes()),
		"DLC 关闭时 nodes_view 应返回原版表本身（引用相等）")
	# 独有职业的节点查询 / 阶标注
	for row: Dictionary in HEROES:
		var sig := String(row["sig"])
		var n := ClassAdvSystem.get_node(sig, _dlc)
		_check(not n.is_empty(), "get_node(%s) 应有 DLC 节点" % sig)
		_check(String(n.get("name_zh", "")) == String(row["sig_zh"]), "%s 中文名应为「%s」" % [sig, String(row["sig_zh"])])
		_check(int(n.get("tier", 0)) == int(row["tier"]), "%s.tier 应为 %d" % [sig, int(row["tier"])])
		_check(ClassAdvSystem.tier_label(sig, _dlc) == ("T3★" if bool(row["star"]) else "T3"),
			"%s 阶标注应为 T3★/T3" % sig)
		_check(ClassAdvSystem.get_node(sig, {}).is_empty(), "DLC 关闭时 get_node(%s) 应为空" % sig)
	# nodes_view 是拷贝：改它不影响原版表
	if view.has("sig_gotz"):
		(view["sig_gotz"] as Dictionary)["name_zh"] = "XXXX"
	_check(String(ClassAdvSystem.get_node("sig_gotz", _dlc).get("name_zh", "")) == "帝国铁腕自由骑士",
		"nodes_view 应是深拷贝（改副本不影响查询）")
	# 十杰面板行
	var panel := ClassAdvSystem.hero_panel(_dlc)
	_check(panel.size() == 10, "hero_panel 应 10 行，实际 %d" % panel.size())
	_check(ClassAdvSystem.hero_panel({}).is_empty(), "DLC 关闭时 hero_panel 应为空")
	var p0: Dictionary = panel[0] if panel.size() > 0 else {}
	_check(String(p0.get("name_zh", "")) == "铁手葛兹", "首行应为铁手葛兹")
	_check(String(p0.get("signature_name_zh", "")) == "帝国铁腕自由骑士", "首行独有职业名应正确")
	_check((p0.get("classStatBonuses", {}) as Dictionary).size() == 11, "面板行应带 11 项加成")
	_check((p0.get("stats", {}) as Dictionary).size() == 4, "面板行应带四维")
	_check(int(p0.get("cost", 0)) == 50 and int(p0.get("required_level", 0)) == 6, "A 轨面板应为 Lv6 / 50 圣晶")
	# 面板计数
	var sum := ClassAdvSystem.hero_panel_summary(_dlc, {"gotz": {"recruited": true, "awakened": true},
		"tilly": {"recruited": true}})
	_check(int(sum["total"]) == 10 and int(sum["recruited"]) == 2 and int(sum["awakened"]) == 1,
		"面板计数应为 10/2/1，实际 %s" % str(sum))
	var sum_off := ClassAdvSystem.hero_panel_summary({}, {"gotz": {"recruited": true}})
	_check(int(sum_off["total"]) == 0, "DLC 关闭时面板计数 total 应为 0")
	# 存档状态写入
	var merged := ClassAdvSystem.record_hero_state({}, "gotz", {"recruited": true, "awakened": false})
	_check(merged.has("gotz") and bool((merged["gotz"] as Dictionary).get("recruited", false)),
		"record_hero_state 应写入 recruited")
	var merged2 := ClassAdvSystem.record_hero_state(merged, "gotz", {"awakened": true})
	_check(bool((merged2["gotz"] as Dictionary).get("recruited", false))
		and bool((merged2["gotz"] as Dictionary).get("awakened", true)),
		"record_hero_state 应合并而不是覆盖（recruited 保留）")
	print("[TEST] dlc_heroes signature_panel ok (47 → 57 / T3★ / 10 行面板 / 状态计数)")


# ────────────────────────────── 5. 进化条件 ──────────────────────────────

## A 轨样例：葛兹（royal_knight → sig_gotz）
func _unit_gotz(level: int, kurestal: int, skill: int) -> Dictionary:
	return {"unit_id": "royal_knight", "tier": 2, "level": level, "kurestal": kurestal,
		"hero_id": "gotz", "skill_level": skill}


## B 轨样例：华伦斯坦（battle_mage → sig_wallenstein）
func _unit_wallenstein(level: int, kurestal: int, skill: int) -> Dictionary:
	return {"unit_id": "battle_mage", "tier": 3, "level": level, "kurestal": kurestal,
		"hero_id": "wallenstein", "skill_level": skill}


func _sig_option(opts: Array) -> Dictionary:
	for o in opts:
		if o is Dictionary and bool((o as Dictionary).get("signature", false)):
			return o
	return {}


func _test_evolution() -> void:
	# ① A 轨选项：原版分支 + 专属分支（追加而非替换）
	var opts := ClassAdvSystem.advance_options(_unit_gotz(5, 100, 3), _dlc)
	_check(opts.size() == 2, "葛兹应有 2 条进阶选项（原版 + 专属），实际 %d" % opts.size())
	var base_first := String((opts[0] as Dictionary).get("id", ""))
	_check(base_first == "kurestal_knight", "第 1 条应仍是原版 royal_knight → kurestal_knight")
	var sig_opt := _sig_option(opts)
	_check(not sig_opt.is_empty(), "应追加 sig_gotz 专属分支")
	_check(String(sig_opt.get("id", "")) == "sig_gotz", "专属分支目标应为 sig_gotz")
	_check(int(sig_opt.get("cost", 0)) == 50, "A 轨代价应为 50 圣晶")
	_check(int(sig_opt.get("required_level", 0)) == 6, "A 轨等级门槛应为 Lv6")
	_check(String(sig_opt.get("reason", "")) == "level", "Lv5 时 reason 应为 level")
	_check(not bool(sig_opt.get("ok", true)), "Lv5 时专属分支不可用")
	# ② B 轨：Lv7 不足 → level；资源不足 → kurestal
	var opts_b := ClassAdvSystem.advance_options(_unit_wallenstein(7, 100, 3), _dlc)
	var sig_b := _sig_option(opts_b)
	_check(String(sig_b.get("reason", "")) == "level", "B 轨 Lv7 应 reason=level")
	_check(int(sig_b.get("cost", 0)) == 80, "B 轨代价应为 80 圣晶")
	_check(int(sig_b.get("required_level", 0)) == 8, "B 轨等级门槛应为 Lv8")
	_check(String((_sig_option(ClassAdvSystem.advance_options(_unit_wallenstein(8, 79, 3), _dlc))
		as Dictionary).get("reason", "")) == "kurestal", "B 轨圣晶 79 应 reason=kurestal")
	# ③ 技能不足 → skill
	_check(String((_sig_option(ClassAdvSystem.advance_options(_unit_gotz(6, 100, 2), _dlc))
		as Dictionary).get("reason", "")) == "skill", "技能 2 级（<3）应 reason=skill")
	# ④ gate：显式 ctx 不满足 → gate；满足 → ok
	var u_gate := _unit_gotz(6, 100, 3)
	u_gate["ctx"] = {"leagues": {"village": {"defeated": []}}}
	_check(String((_sig_option(ClassAdvSystem.advance_options(u_gate, _dlc))
		as Dictionary).get("reason", "")) == "gate", "T0 未击败葛兹时应 reason=gate")
	var u_ok := _unit_gotz(6, 100, 3)
	u_ok["ctx"] = {"leagues": {"village": {"defeated": ["gotz"]}}}
	var opt_gate := _sig_option(ClassAdvSystem.advance_options(u_ok, _dlc))
	_check(bool(opt_gate.get("ok", false)), "等级/圣晶/技能/gate 全满足时专属分支应可用")
	_check(opt_gate.get("gate_ok", null) == true, "gate_ok 应为 true")
	# ⑤ 成功进阶：扣 50 圣晶 + 改 id/tier + 礼赠（主 +12 / 副 +8 / 其余 +5）
	var ready := _unit_gotz(6, 100, 3)
	ready["str"] = 38
	ready["agi"] = 22
	ready["int"] = 12
	ready["sta"] = 36
	var r := ClassAdvSystem.advance(ready, "sig_gotz", _dlc)
	_check(bool(r["ok"]), "葛兹 Lv6 + 50 圣晶 + 技能 3 应觉醒成功")
	_check(int(r["cost"]) == 50, "A 轨应扣 50")
	_check(bool(r.get("signature", false)), "结果应标记 signature=true")
	_check(String(r.get("hero_id", "")) == "gotz", "结果应带 hero_id=gotz")
	_check(String(r.get("track", "")) == "A", "结果应带 track=A")
	var u: Dictionary = r["unit"]
	_check(String(u["unit_id"]) == "sig_gotz", "觉醒后职业应为 sig_gotz")
	_check(int(u["tier"]) == 3, "觉醒后 tier 应为 3")
	_check(int(u["kurestal"]) == 50, "觉醒后剩余圣晶应为 50")
	_check(int(u["level"]) == 6, "觉醒保留等级（UpgradeTo 语义）")
	_check(int(u["str"]) == 50 and int(u["sta"]) == 44 and int(u["agi"]) == 27 and int(u["int"]) == 17,
		"觉醒礼赠应为 STR+12 / STA+8 / AGI+5 / INT+5，实际 %s" % str([u["str"], u["agi"], u["int"], u["sta"]]))
	_check((r.get("gift", {}) as Dictionary).size() == 4, "结果应带 gift 明细")
	# ⑥ B 轨成功：扣 80，T3★（tier=4）
	var rb := ClassAdvSystem.advance(_unit_wallenstein(8, 100, 3), "sig_wallenstein", _dlc)
	_check(bool(rb["ok"]) and int(rb["cost"]) == 80, "华伦斯坦 Lv8 应扣 80 圣晶觉醒")
	_check(int((rb["unit"] as Dictionary)["tier"]) == 4, "B 轨觉醒后 tier 应为 4（T3★）")
	_check(String((rb["unit"] as Dictionary)["unit_id"]) == "sig_wallenstein", "B 轨目标应为 sig_wallenstein")
	# ⑦ 失败分支：等级 / 圣晶 / 目标不对 / 当前职业不对 / gate
	_check(String(ClassAdvSystem.advance(_unit_gotz(5, 100, 3), "sig_gotz", _dlc)["reason"]) == "level",
		"Lv5 觉醒应 reason=level")
	_check(String(ClassAdvSystem.advance(_unit_gotz(6, 49, 3), "sig_gotz", _dlc)["reason"]) == "kurestal",
		"圣晶 49 觉醒应 reason=kurestal")
	_check(String(ClassAdvSystem.advance(_unit_gotz(6, 100, 3), "sig_tilly", _dlc)["reason"]) == "not_allowed",
		"目标不是该英雄的独有职业应 not_allowed")
	_check(String(ClassAdvSystem.advance(
		{"unit_id": "kurestal_knight", "tier": 3, "level": 9, "kurestal": 999, "hero_id": "gotz"},
		"sig_gotz", _dlc)["reason"]) == "not_allowed",
		"当前职业已是 T3（from_class 不匹配）时不应再觉醒")
	var r_gate := ClassAdvSystem.advance(_unit_gotz(6, 100, 3), "sig_gotz", _dlc,
		{"leagues": {"village": {"defeated": []}}})
	_check(String(r_gate["reason"]) == "gate", "显式 ctx 不满足 gate 时应 reason=gate")
	_check((r_gate.get("missing", []) as Array).size() > 0, "gate 失败应带 missing 明细")
	_check(not bool(r_gate["ok"]) and int((r_gate["unit"] as Dictionary).get("kurestal", 0)) == 100,
		"gate 失败不应改单位")
	print("[TEST] dlc_heroes evolution ok (A Lv6/50 · B Lv8/80 · 礼赠 12/8/5 · 四类失败原因)")


# ────────────────────────────── 6. 条件引擎 ──────────────────────────────

func _test_requirements_engine() -> void:
	var req := {
		"league": {"league_id": "village", "defeated": ["gotz"], "text_zh": "需 T0 击败葛兹"},
		"reputation_all": [{"faction": "blade", "min": 3, "level_zh": "Honoured"}],
		"dungeon": "dungeon3",
		"kurestal": 30,
		"market_trades": 3,
		"territory_any": ["berlin"],
		"gold": 1000,
	}
	var empty := RecruitmentSystem.check_requirements(req, {})
	_check(not bool(empty["ok"]), "空 ctx 应不满足")
	_check((empty["missing"] as Array).size() == 7, "空 ctx 应报 7 项缺失，实际 %d" % (empty["missing"] as Array).size())
	var full := {
		"leagues": {"village": ["gotz"]},
		"reputation": {"blade": 3},
		"dungeons": ["dungeon3"],
		"kurestal": 30,
		"market_trades": 3,
		"territories": ["berlin"],
		"gold": 1000,
	}
	var ok := RecruitmentSystem.check_requirements(req, full)
	_check(bool(ok["ok"]), "条件齐备应通过，缺 %s" % str(ok["missing"]))
	# 各单项
	var one := full.duplicate(true)
	one["reputation"] = {"blade": 2}
	_check(not bool(RecruitmentSystem.check_requirements({"reputation_all": [{"faction": "blade", "min": 3}]}, one)["ok"]),
		"声望 2 < 3 应失败")
	# reputation_any：任一满足
	var any_req := {"reputation_any": [{"faction": "royal", "min": 2}, {"faction": "shadow", "min": 2}]}
	_check(bool(RecruitmentSystem.check_requirements(any_req, {"reputation": {"shadow": 2}})["ok"]),
		"reputation_any 应任一满足即可")
	_check(not bool(RecruitmentSystem.check_requirements(any_req, {"reputation": {"shadow": 1, "royal": 1}})["ok"]),
		"reputation_any 全不满足应失败")
	# any_of：组间 OR（组内 AND）
	var or_req := {"any_of": [
		{"reputation_any": [{"faction": "golden", "min": 2}]},
		{"territory_any": ["berlin"]},
	], "gold": 3800}
	_check(bool(RecruitmentSystem.check_requirements(or_req, {"territories": ["berlin"], "gold": 3800})["ok"]),
		"any_of 第二组命中应通过")
	_check(bool(RecruitmentSystem.check_requirements(or_req,
		{"reputation": {"golden": 2}, "gold": 3800})["ok"]),
		"any_of 第一组命中应通过")
	_check(not bool(RecruitmentSystem.check_requirements(or_req, {"gold": 3800})["ok"]),
		"any_of 两组都不满足应失败")
	_check(not bool(RecruitmentSystem.check_requirements(or_req, {"territories": ["berlin"], "gold": 100})["ok"]),
		"any_of 满足但 gold 不足应失败（组外条件仍 AND）")
	# ctx 数值类型容错（int / float / null）
	_check(bool(RecruitmentSystem.check_requirements({"kurestal": 30}, {"kurestal": 30.0})["ok"]),
		"float 型 ctx 数值应可用")
	_check(not bool(RecruitmentSystem.check_requirements({"kurestal": 30}, {"kurestal": null})["ok"]),
		"null 型 ctx 数值应按 0 处理")
	# 空 req 直接通过
	_check(bool(RecruitmentSystem.check_requirements({}, {})["ok"]), "空 req 应直接通过")
	print("[TEST] dlc_heroes requirements_engine ok (7 项 / any / any_of / 类型容错)")


# ────────────────────────────── 7. 关闭不变 ──────────────────────────────

func _test_disabled_noop() -> void:
	# has_dlc_heroes：关闭 / 结构缺失 → false
	_check(not RecruitmentSystem.has_dlc_heroes({}), "空 dlc 不应判定为有十杰")
	_check(not RecruitmentSystem.has_dlc_heroes({"heroes_impl": {}}), "空 heroes_impl 不应判定为有十杰")
	_check(not RecruitmentSystem.has_dlc_heroes({"heroes_impl": {
		"units_override": {"x": {"id": "x"}}, "signature_classes": {}}}), "缺 signature_classes 不应判定为有十杰")
	_check(RecruitmentSystem.has_dlc_heroes(_dlc), "DLC 数据应判定为有十杰")
	# activate_unique 关闭：原版语义（无 ctx 无 dlc → 直接激活，不做条件判定）
	var st := RecruitmentSystem.new_state()
	var plain := RecruitmentSystem.activate_unique(st, "unique_quinsforth")
	_check(bool(plain["ok"]), "DLC 关闭时 activate_unique 应直接激活（原版语义）")
	_check((plain["state"] as Dictionary)["unique_enabled"] == ["unique_quinsforth"],
		"关闭时激活结果应与原版逐字一致")
	_check(plain.size() == 3, "关闭时返回键应仍为 {ok, state, unit_id}，实际 %s" % str(plain.keys()))
	# 关闭时独有职业不存在
	_check(ClassAdvSystem.get_node("sig_gotz", {}).is_empty(), "关闭时 sig_gotz 不应存在")
	_check(ClassAdvSystem.nodes_view({}).size() == 47, "关闭时生效视图应仍 47")
	_check(ClassAdvSystem.hero_panel({}).is_empty(), "关闭时十杰面板应为空")
	# 关闭时 advance_options 不追加专属分支
	var opts := ClassAdvSystem.advance_options(_unit_gotz(9, 999, 5), {})
	_check(opts.size() == 1 and String(opts[0]["id"]) == "kurestal_knight",
		"关闭时葛兹只有原版 1 条分支（即便 DLC 数据里有 sig_gotz）")
	_check(_sig_option(opts).is_empty(), "关闭时不应出现 signature 分支")
	# 关闭时 advance 到 sig 目标 = not_allowed
	_check(String(ClassAdvSystem.advance(_unit_gotz(9, 999, 5), "sig_gotz", {})["reason"]) == "not_allowed",
		"关闭时 advance(sig_gotz) 应 not_allowed")
	# 关闭时 B 轨单位（battle_mage 无原版进阶）没有任何选项
	_check(ClassAdvSystem.advance_options(_unit_wallenstein(9, 999, 5), {}).is_empty(),
		"关闭时 battle_mage 无进阶选项（T3 无路）")
	# 关闭时 hero_status 为空
	_check(RecruitmentSystem.hero_status({}, {}).is_empty(), "关闭时 hero_status 应为空")
	# check_requirements 是纯函数，不依赖 dlc（关闭时也可用于其它判断）
	_check(bool(RecruitmentSystem.check_requirements({}, {})["ok"]), "空 req 恒通过")
	print("[TEST] dlc_heroes disabled_noop ok (原版语义 / 无 sig / 无面板 / not_allowed)")


# ────────────────────────────── 8. 场景 + 覆写（需 autoload） ──────────────────────────────
##
## 注意：--script 模式下 autoload 名称编译期不可见，用 root.get_node 动态获取（同 test_dlc_achievements）。

func _run_async() -> void:
	var save_sys = root.get_node_or_null("SaveSystem")
	var cdb = root.get_node_or_null("ContentDB")
	if save_sys == null or cdb == null:
		_check(false, "缺少 SaveSystem / ContentDB autoload")
		quit(1)
		return
	await process_frame
	# --script 模式下 boot.gd 不跑 → ContentDB.units 为空；覆写测试要读原版实例，先手动装载一次
	if not bool(cdb.get("loaded")) and cdb.has_method("load_all"):
		cdb.load_all()
	var backup: Dictionary = save_sys.data
	var backup_slot: int = int(save_sys.current_slot)
	var slot_path := "user://savegame_%d.json" % backup_slot
	var had_file := FileAccess.file_exists(slot_path)
	var file_bak := FileAccess.get_file_as_string(slot_path) if had_file else ""

	_test_override_effective(save_sys, cdb)
	await _test_scene_classdb(save_sys, cdb)
	await _test_scene_classadv(save_sys, cdb)

	save_sys.data = backup
	save_sys.current_slot = backup_slot
	_restore_file(slot_path, had_file, file_bak)
	cdb.load_dlc()
	if _fails > 0:
		print("[TEST] dlc_heroes scene FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] dlc_heroes scene ok (十杰页 10 卡 / 图鉴明细 / 觉醒链路落库)")
	quit()


func _fresh_save(dlc_enabled: String) -> Dictionary:
	return {"gold": 5000, "kurestal": 200, "difficulty": 0, "day": 1, "_slot": 0,
		"dlc_enabled": dlc_enabled}


## 覆写叠加（需要 ContentDB.units 才有原版条目）
func _test_override_effective(save_sys, cdb) -> void:
	save_sys.data = _fresh_save(DLC_ID)
	cdb.load_dlc()
	var eff := RecruitmentSystem.effective_unit_override("unique_quinsforth", _dlc)
	_check(String(eff.get("name_zh", "")) == "铁手葛兹", "覆写后 name_zh 应为铁手葛兹，实际「%s」" % String(eff.get("name_zh", "")))
	_check(int(eff.get("str", 0)) == 38, "覆写后 str 应为 38")
	_check(int(eff.get("recruit_price", 0)) == 3200, "覆写后 recruit_price 应为 3200")
	_check(String(eff.get("of_class", "")) == "royal_knight", "覆写后 of_class 应为 royal_knight（A 轨 T2）")
	_check(String(eff.get("name", "")) == "Gotz", "覆写后 name 应为 Gotz")
	_check(String(eff.get("quote_zh", "")).length() > 0, "覆写后应带中文台词")
	_check(int(eff.get("rarity", 0)) == 3, "覆写后 rarity 应为 3")
	# 新实例：原版没有，覆写后直接可用
	var kat := RecruitmentSystem.effective_unit_override("unique_katrine", _dlc)
	_check(String(kat.get("name_zh", "")) == "卡特琳娜", "新增实例 unique_katrine 应可用")
	_check(String(kat.get("of_class", "")) == "javelineer", "卡特琳娜 of_class 应为 javelineer")
	# DLC 关闭：返回原版条目本身（引用相等）
	save_sys.data = _fresh_save("")
	cdb.load_dlc()
	var off := RecruitmentSystem.effective_unit_override("unique_quinsforth", {})
	_check(String(off.get("name", "")) == "Quinsforth", "关闭时应回落到原版 name=Quinsforth")
	_check(String(off.get("name_zh", "")) != "铁手葛兹", "关闭时不应带 DLC 覆写名")
	_check(int(off.get("str", 0)) == 27, "关闭时应回落原版 str=27")
	_check(is_same(off, cdb.get_unit("unique_quinsforth")), "关闭时应返回原版条目本身（引用相等）")
	_check(RecruitmentSystem.effective_unit_override("unique_katrine", {}).is_empty(),
		"关闭时新增实例不应存在")
	# 原版 units.json 落盘内容不变
	var units_bytes := FileAccess.get_file_as_string(UNITS_PATH)
	_check(units_bytes.contains("\"Quinsforth\""), "原版 units.json 文件内容不应被 DLC 改写")
	# ContentDB 生效视图带 heroes_impl（关闭时为空）
	save_sys.data = _fresh_save(DLC_ID)
	cdb.load_dlc()
	_check(cdb.get_dlc().has("heroes_impl"), "DLC 开启时生效视图应含 heroes_impl")
	save_sys.data = _fresh_save("")
	cdb.load_dlc()
	_check(not cdb.get_dlc().has("heroes_impl"), "DLC 关闭时生效视图应为空字典")
	print("[TEST] dlc_heroes override_effective ok (覆写叠加 / 关闭回落原引用 / 原文件不动)")


## 图鉴「帝国十杰」页：关闭无页签 / 开启 10 卡 + 明细 + 状态徽章
func _test_scene_classdb(save_sys, cdb) -> void:
	# ① DLC 关闭：47 职业、无十杰页签
	save_sys.data = _fresh_save("")
	cdb.load_dlc()
	var packed = load("res://scenes/classdb.tscn")
	_check(packed != null, "classdb.tscn 加载失败")
	if packed == null:
		return
	var inst = packed.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	_check(inst._hero_panel.is_empty(), "关闭时十杰面板应为空")
	_check(inst.get_node_or_null("Filter_Heroes") == null, "关闭时不应有「帝国十杰」页签")
	_check(inst._cards.size() == 47, "关闭时网格应为 47 职业，实际 %d" % inst._cards.size())
	_check(String(inst._labels["progress"].text).begins_with("已解锁 "), "关闭时完成度文本应为原版格式")
	_check(not String(inst._labels["progress"].text).contains("十杰"), "关闭时完成度文本不应出现十杰")
	inst.queue_free()
	await process_frame
	# ② DLC 开启：十杰页 10 卡 + 明细
	save_sys.data = _fresh_save(DLC_ID)
	save_sys.data["dlc_heroes"] = {
		"gotz": {"recruited": true, "awakened": true, "track": "A"},
		"tilly": {"recruited": true, "awakened": false, "track": "A"},
	}
	cdb.load_dlc()
	_check(bool(cdb.is_dlc_enabled()), "DLC 应判定为开启")
	var inst2 = packed.instantiate()
	root.add_child(inst2)
	await process_frame
	await process_frame
	_check(inst2._hero_panel.size() == 10, "开启时十杰面板应 10 行，实际 %d" % inst2._hero_panel.size())
	var hb = inst2.get_node_or_null("Filter_Heroes")
	_check(hb != null, "开启时应有「帝国十杰」页签")
	if hb != null:
		_check(String(hb.text).contains("帝国十杰"), "页签文本应含「帝国十杰」，实际「%s」" % String(hb.text))
	_check(String(inst2._labels["progress"].text).contains("十杰 2 / 10"),
		"职业页完成度应追加「十杰 2 / 10」，实际「%s」" % String(inst2._labels["progress"].text))
	# 切到十杰页
	inst2._on_hero_page()
	await process_frame
	await process_frame
	_check(inst2._hero_page, "应进入十杰页")
	_check(inst2._cards.size() == 10, "十杰页应 10 张卡，实际 %d" % inst2._cards.size())
	_check(String(inst2._labels["progress"].text).contains("帝国十杰 2 / 10"),
		"十杰页标题应显示「帝国十杰 2 / 10」，实际「%s」" % String(inst2._labels["progress"].text))
	# 首卡 = 铁手葛兹，已觉醒 → ★ 角标
	var card0: Dictionary = inst2._cards[0]
	_check(String(card0["name_zh"]) == "铁手葛兹", "首卡应为铁手葛兹")
	_check(bool(card0["awakened"]), "gotz 状态应为已觉醒")
	var node0: Button = inst2._card_nodes[0]
	_check(node0.get_node_or_null("card_star") != null, "已觉醒卡片应有 ★ 角标")
	# 明细：独有职业 11 项 + 被动 + 四维 + 进化
	inst2._on_select("gotz")
	await process_frame
	_check(String(inst2._labels["d_name"].text) == "铁手葛兹", "明细标题应为铁手葛兹")
	_check(String(inst2._labels["d_meta"].text).contains("38/22/12/36"),
		"明细应显示四维 38/22/12/36，实际「%s」" % String(inst2._labels["d_meta"].text))
	_check(String(inst2._labels["d_meta"].text).contains("已觉醒"), "明细应显示已觉醒")
	_check(String(inst2._labels["d_desc"].text).contains("精钢义肢"), "明细应显示专属被动名")
	_check(String(inst2._labels["d_desc"].text).contains("暂未生效"), "被动图鉴应区分预览与实战效果")
	_check(String(inst2._labels["d_adv"].text).contains("50 圣晶"), "明细应显示觉醒圣晶 50")
	# 11 项加成全部有值（sig_gotz 的 physicalAtk=25 / maxHp=35 …）
	var shown := 0
	for i in 11:
		if String(inst2._labels["val_%d" % i].text).begins_with("+"):
			shown += 1
	_check(shown == 11, "独有职业 11 项加成都应显示，实际 %d 项" % shown)
	_check(String(inst2._labels["val_0"].text) == "+25%", "首项物理攻击应为 +25%%，实际「%s」" % String(inst2._labels["val_0"].text))
	# 未招募的英雄：卡背 + 无 ★
	var node6: Button = inst2._card_nodes[6]
	_check(node6.get_node_or_null("card_back") != null, "未招募卡片应显示卡背")
	_check(node6.get_node_or_null("card_star") == null, "未招募卡片不应有 ★")
	# 关闭十杰页后回到职业网格
	inst2._on_filter(-1)
	await process_frame
	_check(not inst2._hero_page, "点分类应退出十杰页")
	_check(inst2._cards.size() == 47, "退出后应回到 47 职业")
	inst2.queue_free()
	await process_frame
	print("[TEST] dlc_heroes scene_classdb ok (关闭 47 无页签 / 开启 10 卡 + 11 项明细 + ★)")


## 职业进阶界面：右栏「专属觉醒」行 + 点它走 50 圣晶 / 礼赠 / 存档状态
func _test_scene_classadv(save_sys, cdb) -> void:
	# ① DLC 关闭：无 ChainSig 行
	save_sys.data = _fresh_save("")
	save_sys.data["player_unit"] = {"unit_id": "royal_knight", "tier": 2, "level": 6, "hero_id": "gotz"}
	save_sys.data["classadv"] = {"knight": [1, 1, 1, 0, 0]}
	cdb.load_dlc()
	var inst = load("res://scenes/classadv.tscn").instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	_check(inst.find_child("ChainSig", true, false) == null, "关闭时不应出现 ChainSig 专属觉醒行")
	inst.queue_free()
	await process_frame
	# ② DLC 开启：出现 ChainSig 行，点它 → 觉醒落库
	save_sys.data = _fresh_save(DLC_ID)
	save_sys.data["player_unit"] = {"unit_id": "royal_knight", "tier": 2, "level": 6,
		"hero_id": "gotz", "str": 38, "agi": 22, "int": 12, "sta": 36}
	save_sys.data["recruitment_unique"] = {"leagues": {"village": ["gotz"]}}
	save_sys.data["classadv"] = {"knight": [1, 1, 1, 0, 0]}
	cdb.load_dlc()
	_check(bool(cdb.is_dlc_enabled()), "DLC 应判定为开启")
	var ca = load("res://scenes/classadv.tscn").instantiate()
	root.add_child(ca)
	await process_frame
	await process_frame
	var sig_row = ca.find_child("ChainSig", true, false)
	_check(sig_row != null, "开启时应出现 ChainSig 专属觉醒行")
	var sig_index := -1
	for i in ca._adv_targets.size():
		if bool((ca._adv_targets[i] as Dictionary).get("signature", false)):
			sig_index = i
	_check(sig_index >= 0, "advance_options 应含 signature 分支")
	ca._on_advance(sig_index)
	await process_frame
	_check(String(save_sys.data["player_unit"]["unit_id"]) == "sig_gotz",
		"点专属觉醒后职业应为 sig_gotz，实际 %s" % String(save_sys.data["player_unit"]["unit_id"]))
	_check(int(save_sys.data["kurestal"]) == 150, "应扣 50 圣晶（200 → 150），实际 %d" % int(save_sys.data["kurestal"]))
	_check(int(save_sys.data["player_unit"]["str"]) == 50, "觉醒礼赠应把 STR 38 → 50")
	_check(int(save_sys.data["player_unit"]["sta"]) == 44, "觉醒礼赠应把 STA 36 → 44")
	var hs = save_sys.data.get("dlc_heroes", {})
	_check(hs is Dictionary and (hs as Dictionary).has("gotz"),
		"觉醒后应写入存档 dlc_heroes.gotz")
	if hs is Dictionary and (hs as Dictionary).has("gotz"):
		var st: Dictionary = (hs as Dictionary)["gotz"]
		_check(bool(st.get("awakened", false)), "dlc_heroes.gotz.awakened 应为 true")
		_check(String(st.get("signature_class", "")) == "sig_gotz", "dlc_heroes.gotz.signature_class 应为 sig_gotz")
	ca.queue_free()
	await process_frame
	print("[TEST] dlc_heroes scene_classadv ok (关闭无专属行 / 开启觉醒 50 圣晶 + 礼赠 + 落库)")


func _restore_file(slot_path: String, had_file: bool, content: String) -> void:
	if had_file:
		var f := FileAccess.open(slot_path, FileAccess.WRITE)
		if f != null:
			f.store_string(content)
			f.close()
		return
	var global := ProjectSettings.globalize_path(slot_path)
	for suffix in ["", ".tmp", ".bak"]:
		var p: String = global + String(suffix)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
