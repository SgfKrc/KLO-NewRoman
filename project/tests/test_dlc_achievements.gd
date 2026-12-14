extends SceneTree
## DLC-1《魔幻神罗》第五步测试：成就 M 组接入（docs/dlc-magna-germania.md §5.3）
##   godot --headless --path <project> --script res://tests/test_dlc_achievements.gd
##
## 覆盖：
##   1) 数据段：achievements_override 10 条（M1–M10）/ 160 点，group=M，点数落在 §5.3 的 10-25 区间，
##      title_zh / description_zh / trigger 齐全，事件名属于 M 组事件集合；_meta 声明 64 条 / 800 点、
##      六档阈值按 800 点换算为 [38,149,371,667]
##   2) 合并开关：apply_dlc_achievements 只追加（原版 54 条逐字段不变、原版 dict 不被就地修改）、
##      groups 追加 M 组、event_hooks 追加 M 组事件；DLC 关闭 / 空覆写 → 原样返回入参（引用相等）
##   3) 点数 / 等级阈值：DLC 开 max_points=800、rank_thresholds(800)=[38,149,371,667]、满点 A5；
##      原版关闭仍是 640 / [30,119,297,534]（等比逻辑不变，只换总量）
##   4) 事件触发：M 组 10 条各由 on_event 解锁（league_won / faction_honoured 复用轴 + 8 个新事件）；
##      阈值 / 匹配值不满足时不触发；DLC 关闭时同一批事件不会解锁任何 M 成就
##   5) 场景：achievement.tscn 在 DLC 开启时 64 条 + 第 3 页签「魔幻神罗 M」+ M 组 10 行 + 总结页 M 行；
##      关闭时 54 条 + 2 页签 + M 组行隐藏（与覆写前逐字一致）

const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")

const DLC_PATH := "res://data/dlc_magna_germania.json"
const ACH_PATH := "res://data/achievements.json"
const DLC_ID := "magna_germania"

## §5.3 M1–M10（设计稿原文顺序）
const M_CODES := ["M1", "M2", "M3", "M4", "M5", "M6", "M7", "M8", "M9", "M10"]
const M_TITLES := ["帝国自由骑士", "汉萨同盟之主", "条顿剑兄", "医院大十字", "教随国定",
	"巴伐利亚雄狮", "勃兰登堡红鹰", "大选帝侯", "布拉格掷出窗外", "三十年风暴前夜"]
## M 组点数：§5.3 只给「各 10-25 点」，DLC 数据按 10/15/15/15/20/15/15/20/20/15 分配（合计 160）
const M_POINTS := [10, 15, 15, 15, 20, 15, 15, 20, 20, 15]
## M 组事件集合（9 个新事件名 + 2 条复用原版事件轴；§5.3 语义）
const M_EVENTS := [
	"league_won", "faction_honoured", "bavaria_tilly_defeated",
	"brandenburg_schwarzenberg_defeated", "hansa_master", "teutonic_honoured",
	"hospitaller_honoured", "grosskurfurst", "gutenberg_dungeon", "endgame_a_rank",
]
## M 组事件 → (ctx, 期望成就)；与 DLC 数据的 trigger 一一对应
const EVENT_CASES := [
	{"event": "league_won", "ctx": {"league": "village", "no_loss": false}, "code": "M1"},
	{"event": "hansa_master", "ctx": {"stations": 5}, "code": "M2"},
	{"event": "teutonic_honoured", "ctx": {"faction": "blade"}, "code": "M3"},
	{"event": "hospitaller_honoured", "ctx": {"faction": "shadow"}, "code": "M4"},
	{"event": "faction_honoured", "ctx": {"faction": "all", "honoured_count": 4}, "code": "M5"},
	{"event": "bavaria_tilly_defeated", "ctx": {"elector": "bavaria"}, "code": "M6"},
	{"event": "brandenburg_schwarzenberg_defeated", "ctx": {"elector": "brandenburg"}, "code": "M7"},
	{"event": "grosskurfurst", "ctx": {"title": "grosskurfurst"}, "code": "M8"},
	{"event": "gutenberg_dungeon", "ctx": {"dungeon": "dungeon7"}, "code": "M9"},
	{"event": "endgame_a_rank", "ctx": {"rank": "A"}, "code": "M10"},
]
## 800 点制阈值（原版 1080 点制 50/200/500/900 等比换算，严格大于语义保留）
const TH_800 := [38, 149, 371, 667]
const TH_640 := [30, 119, 297, 534]

var _fails := 0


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
	_test_section_shape()
	_test_points_meta()
	_test_apply_merge()
	_test_disabled_noop()
	_test_points_and_rank()
	_test_events()
	_test_events_disabled()
	if _fails > 0:
		print("[TEST] dlc_achievements FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] dlc_achievements ALL PASS")
	_run_async()


# ────────────────────────────── 1. 数据段 ──────────────────────────────

func _dlc_override() -> Dictionary:
	var dlc := _load(DLC_PATH)
	var ov = dlc.get("achievements_override", {})
	return ov if ov is Dictionary else {}


func _test_section_shape() -> void:
	var dlc := _load(DLC_PATH)
	_check(not dlc.is_empty(), "DLC 数据文件缺失：%s" % DLC_PATH)
	var ov := _dlc_override()
	_check(not ov.is_empty(), "dlc_magna_germania.json 缺少 achievements_override 段")
	var ach = ov.get("achievements", {})
	_check(ach is Dictionary, "achievements_override.achievements 应是字典")
	if not (ach is Dictionary):
		return
	var items: Dictionary = ach
	_check(items.size() == 10, "M 组应有 10 条，实际 %d" % items.size())
	# 组定义
	var g = ov.get("group", {})
	_check(g is Dictionary and String((g as Dictionary).get("prefix", "")) == "M",
		"achievements_override.group.prefix 应为 M")
	_check(String((g as Dictionary).get("label_zh", "")).contains("魔幻神罗"),
		"M 组 label_zh 应含「魔幻神罗」")
	# 逐条结构
	var total := 0
	for i in M_CODES.size():
		var code := String(M_CODES[i])
		_check(items.has(code), "缺少成就 %s" % code)
		if not items.has(code):
			continue
		var a: Dictionary = items[code]
		_check(String(a.get("code", "")) == code, "%s.code 应为 %s" % [code, code])
		_check(String(a.get("group", "")) == "M", "%s.group 应为 M" % code)
		_check(int(a.get("order", 0)) == i + 1, "%s.order 应为 %d（界面 M 组页排序用）" % [code, i + 1])
		var title := String(a.get("title_zh", "")).strip_edges()
		_check(title == String(M_TITLES[i]), "%s 标题应为「%s」，实际「%s」" % [code, String(M_TITLES[i]), title])
		_check(String(a.get("title_en", "")).strip_edges() != "", "%s 缺少 title_en" % code)
		_check(String(a.get("description_zh", "")).strip_edges().length() >= 20,
			"%s 描述过短（应写清 §5.3 语义）" % code)
		var pts := int(a.get("points", 0))
		_check(pts == int(M_POINTS[i]), "%s 点数应为 %d，实际 %d" % [code, int(M_POINTS[i]), pts])
		_check(pts >= 10 and pts <= 25, "%s 点数 %d 应落在 §5.3 的 10-25 区间" % [code, pts])
		total += pts
		_check(String(a.get("type", "")) == "One_time", "%s.type 应为 One_time" % code)
		_check(int(a.get("goal_count", 0)) == 1, "%s.goal_count 应为 1" % code)
		# trigger
		var t = a.get("trigger", {})
		_check(t is Dictionary, "%s.trigger 应是字典" % code)
		if not (t is Dictionary):
			continue
		var ev := String((t as Dictionary).get("event", ""))
		var kind := String((t as Dictionary).get("kind", ""))
		_check(not ev.is_empty(), "%s.trigger.event 不应为空" % code)
		_check(M_EVENTS.has(ev), "%s 的事件名 %s 不在 M 组事件集合内" % [code, ev])
		_check(["count", "threshold", "match"].has(kind), "%s.trigger.kind 非法：%s" % [code, kind])
		if kind == "match":
			_check(not String((t as Dictionary).get("field", "")).is_empty(), "%s match 缺 field" % code)
			_check((t as Dictionary).get("value", null) != null, "%s match 缺 value" % code)
		elif kind == "threshold":
			_check(not String((t as Dictionary).get("metric", "")).is_empty(), "%s threshold 缺 metric" % code)
			_check(int((t as Dictionary).get("threshold", 0)) > 0, "%s threshold 应 > 0" % code)
		_check(bool((t as Dictionary).get("inferred", false)),
			"%s 的触发事件属推断（设计稿只给成就语义），应标 inferred=true" % code)
	_check(total == 160, "M 组点数合计应为 160，实际 %d" % total)
	# 事件段：8 个新事件名（league_won / faction_honoured 复用原版事件轴，不在本段）
	var evs = ov.get("events", {})
	_check(evs is Dictionary, "achievements_override.events 应是字典")
	if evs is Dictionary:
		_check((evs as Dictionary).size() == 8,
			"M 组新事件应有 8 个，实际 %d" % (evs as Dictionary).size())
		for en: String in (evs as Dictionary).keys():
			_check(M_EVENTS.has(en), "events 段的事件名 %s 未在 M 组事件集合内" % en)
			_check(not String(((evs as Dictionary)[en] as Dictionary).get("ctx", "")).is_empty(),
				"events.%s 应写清 ctx 形状" % en)
	print("[TEST] dlc_achievements section_shape ok (10 条 / 160 点 / 8 个新事件)")


func _test_points_meta() -> void:
	var ov := _dlc_override()
	var meta: Dictionary = ov.get("_meta", {})
	var plain := _load(ACH_PATH)
	_check(not plain.is_empty(), "achievements.json 缺失")
	_check(int(meta.get("base_count", 0)) == 54, "_meta.base_count 应为 54")
	_check(int(meta.get("base_total_points", 0)) == 640, "_meta.base_total_points 应为 640")
	_check(int(meta.get("dlc_count", 0)) == 10, "_meta.dlc_count 应为 10")
	_check(int(meta.get("dlc_total_points", 0)) == 160, "_meta.dlc_total_points 应为 160")
	_check(int(meta.get("count", 0)) == 64, "_meta.count 应为 64（54 + 10）")
	_check(int(meta.get("total_points", 0)) == 800, "_meta.total_points 应为 800（640 + 160）")
	# 声明值必须与实算一致（防止只有文档没有数据）
	var base_pts := 0
	for code: String in (plain.get("achievements", {}) as Dictionary).keys():
		base_pts += int((plain["achievements"][code] as Dictionary).get("points", 0))
	_check(base_pts == int(meta.get("base_total_points", -1)),
		"原版实算 %d 应与 _meta.base_total_points 一致" % base_pts)
	var th = meta.get("rank_thresholds", [])
	_check(th is Array and (th as Array).size() == 4, "_meta.rank_thresholds 应是 4 个元素")
	if th is Array and (th as Array).size() == 4:
		for i in 4:
			_check(int((th as Array)[i]) == int(TH_800[i]),
				"_meta.rank_thresholds[%d] 应为 %d，实际 %s" % [i, int(TH_800[i]), str((th as Array)[i])])
	print("[TEST] dlc_achievements points_meta ok (54/640 + 10/160 = 64/800)")


# ────────────────────────────── 2. 合并 / 关闭 ──────────────────────────────

func _test_apply_merge() -> void:
	var plain := _load(ACH_PATH)
	var dlc := _load(DLC_PATH)
	var merged := AchievementSystem.apply_dlc_achievements(plain, dlc)
	_check(not is_same(merged, plain), "DLC 开启应返回新字典（深拷贝）")
	var ma: Dictionary = merged.get("achievements", {})
	_check(ma.size() == 64, "合并后应有 64 条，实际 %d" % ma.size())
	# 原版 54 条逐字段不变（JSON 序列化逐条比对，不抽样）
	for code: String in (plain["achievements"] as Dictionary).keys():
		_check(ma.has(code), "合并后缺原版成就 %s" % code)
		if not ma.has(code):
			continue
		_check(JSON.stringify(ma[code]) == JSON.stringify(plain["achievements"][code]),
			"原版成就 %s 被改动（应一字不动）" % code)
	# 原版字典本身未被就地修改
	_check((plain["achievements"] as Dictionary).size() == 54, "原版 achievements 不应被就地追加")
	_check(not (plain.get("groups", {}) as Dictionary).has("M"), "原版 groups 不应被就地追加 M")
	# groups 追加 M
	var groups: Dictionary = merged.get("groups", {})
	_check(groups.has("M"), "合并后 groups 应含 M 组")
	_check(String((groups.get("M", {}) as Dictionary).get("label_zh", "")).contains("魔幻神罗"),
		"M 组 label_zh 应含「魔幻神罗」")
	for g in ["B", "C", "D", "L", "Q", "R", "U"]:
		_check(groups.has(g), "合并后不应丢失原版分组 %s" % g)
	# 事件目录：原版 11 个事件不变 + 8 个 M 组新事件
	var pe: Dictionary = (plain.get("event_hooks", {}) as Dictionary).get("_events", {})
	var me: Dictionary = (merged.get("event_hooks", {}) as Dictionary).get("_events", {})
	_check(pe.size() == 11, "原版事件目录应有 11 个，实际 %d" % pe.size())
	_check(me.size() == 19, "合并后事件目录应有 19 个（11 + 8），实际 %d" % me.size())
	for en: String in pe.keys():
		_check(me.has(en) and JSON.stringify(me[en]) == JSON.stringify(pe[en]),
			"原版事件 %s 被改动" % en)
	for code in M_CODES:
		_check(ma.has(code), "合并后应有 %s" % code)
		if not ma.has(code):
			continue
		var a: Dictionary = ma[code]
		_check(bool(a.get("dlc", false)), "%s 应带 dlc 标记" % code)
		_check(String(a.get("group", "")) == "M", "%s.group 应为 M" % code)
		_check(String(a.get("name_zh", "")) == String(M_TITLES[M_CODES.find(code)]),
			"%s.name_zh 应为设计稿中文名" % code)
		_check(not String(a.get("description", "")).is_empty(), "%s.description 不应为空" % code)
		var t: Dictionary = a.get("trigger", {})
		_check(not t.is_empty() and String(t.get("event", "")) != "", "%s.trigger 丢失" % code)
	# _meta：只追加，原版字段语义保留
	var meta: Dictionary = merged.get("_meta", {})
	_check(int(meta.get("total_points", 0)) == 800, "合并后 _meta.total_points 应为 800")
	_check(int(meta.get("base_total_points", 0)) == 640, "合并后 _meta.base_total_points 应为 640")
	_check(int(meta.get("count", 0)) == 64, "合并后 _meta.count 应为 64")
	_check(int(merged.get("_dlc_achievements_added", 0)) == 10, "应新增 10 条")
	_check(Array(merged.get("_dlc_achievements_skipped", [])).is_empty(),
		"M 组 code 不应与原版冲突（skipped 应为空）")
	# 自洽：max_points 实算 = 声明值
	_check(AchievementSystem.max_points(merged) == 800,
		"合并后 max_points 应为 800，实际 %d" % AchievementSystem.max_points(merged))
	print("[TEST] dlc_achievements apply_merge ok (54 + 10 = 64 / 640 + 160 = 800)")


func _test_disabled_noop() -> void:
	var plain := _load(ACH_PATH)
	var dlc := _load(DLC_PATH)
	# DLC 关闭：空字典 → 原样返回入参本身（引用相等）
	_check(is_same(AchievementSystem.apply_dlc_achievements(plain, {}), plain),
		"DLC 关闭时应原样返回入参（引用相等）")
	_check(is_same(AchievementSystem.apply_dlc_achievements(plain, {"_meta": {}}), plain),
		"无 achievements_override 的 dlc 应原样返回入参")
	_check(is_same(AchievementSystem.apply_dlc_achievements(plain, {"achievements_override": {}}), plain),
		"空 achievements_override 应原样返回入参")
	_check(is_same(AchievementSystem.apply_dlc_achievements(plain,
		{"achievements_override": {"_meta": {"purpose": "说明"}, "achievements": {}}}), plain),
		"只有 _meta 没有 achievements 应原样返回入参")
	# 空数据不炸
	var empty := {}
	_check(is_same(AchievementSystem.apply_dlc_achievements(empty, dlc), empty),
		"空 data 应原样返回入参")
	# has_dlc_achievements 判定
	_check(AchievementSystem.has_dlc_achievements(dlc), "DLC 数据应被识别为有成就覆写")
	_check(not AchievementSystem.has_dlc_achievements({}), "空 dlc 不应被识别为有成就覆写")
	# 关闭时原版行为：54 条 / 640 点 / 事件目录 11 个
	var st := AchievementSystem.new_state(plain)
	_check(st.size() == 54, "关闭时状态应有 54 条")
	_check(AchievementSystem.max_points(plain) == 640, "关闭时上限应为 640")
	var ev := AchievementSystem.event_catalog(plain)
	_check(ev.size() == 11, "关闭时事件目录应仍为 11 个")
	print("[TEST] dlc_achievements disabled_noop ok (关闭时 54 条 / 640 点 / 11 事件不变)")


# ────────────────────────────── 3. 点数 / 等级阈值 ──────────────────────────────

func _test_points_and_rank() -> void:
	var plain := _load(ACH_PATH)
	var merged := AchievementSystem.apply_dlc_achievements(plain, _load(DLC_PATH))
	# 总量
	_check(AchievementSystem.max_points(plain) == 640, "原版上限应仍为 640")
	_check(AchievementSystem.max_points(merged) == 800, "DLC 上限应为 800")
	# 六档阈值：等比换算（只换总量，公式不动）
	_check(AchievementSystem.rank_thresholds(640) == TH_640,
		"640 点制阈值应仍为 %s" % str(TH_640))
	_check(AchievementSystem.rank_thresholds(800) == TH_800,
		"800 点制阈值应为 %s，实际 %s" % [str(TH_800), str(AchievementSystem.rank_thresholds(800))])
	_check(AchievementSystem.rank_thresholds(1080) == [51, 201, 501, 901],
		"原版 1080 点制应回到 51/201/501/901")
	_check(AchievementSystem.rank_thresholds(0).is_empty(), "0 点上限应返回空阈值表")
	# rank 判定（严格 > 保留；满点 >=）：阈值表第 i 项 = 进入 rank i+1 的最小整数点数
	_check(AchievementSystem.rank_for_points(0, 800) == 0, "0 点应 A0")
	_check(AchievementSystem.rank_for_points(37, 800) == 0, "37 点应仍 A0（阈值 38）")
	_check(AchievementSystem.rank_for_points(38, 800) == 1, "38 点应 A1")
	_check(AchievementSystem.rank_for_points(148, 800) == 1, "148 点应 A1（阈值 149）")
	_check(AchievementSystem.rank_for_points(149, 800) == 2, "149 点应 A2")
	_check(AchievementSystem.rank_for_points(370, 800) == 2, "370 点应 A2（阈值 371）")
	_check(AchievementSystem.rank_for_points(371, 800) == 3, "371 点应 A3")
	_check(AchievementSystem.rank_for_points(666, 800) == 3, "666 点应 A3（阈值 667）")
	_check(AchievementSystem.rank_for_points(667, 800) == 4, "667 点应 A4")
	_check(AchievementSystem.rank_for_points(799, 800) == 4, "799 点应仍 A4（满点才 A5）")
	_check(AchievementSystem.rank_for_points(800, 800) == 5, "800 点应 A5（满点 >=）")
	_check(AchievementSystem.rank_for_points(640, 640) == 5, "原版 640 满点仍 A5")
	# 阈值表 ↔ 判定自洽：阈值为「进入该档的最小点数」，减 1 仍在上一档
	for i in TH_800.size():
		var th := int(TH_800[i])
		_check(AchievementSystem.rank_for_points(th, 800) == i + 1,
			"%d 点应正好进入 rank %d" % [th, i + 1])
		_check(AchievementSystem.rank_for_points(th - 1, 800) == i,
			"%d 点应仍在 rank %d（严格大于语义）" % [th - 1, i])
	# medal_summary 吃合并后的 data（界面唯一数据源）
	var st := AchievementSystem.new_state(merged)
	_check(st.size() == 64, "DLC 状态应有 64 条")
	var ms := AchievementSystem.medal_summary(merged, st)
	_check(int(ms["max_points"]) == 800, "medal_summary.max_points 应为 800")
	_check(int(ms["total"]) == 64, "medal_summary.total 应为 64")
	_check(ms["rank_thresholds"] == TH_800, "medal_summary 应带 800 点制阈值")
	_check(int(ms["level"]) == 1 and int(ms["levels"]) == 50, "空档应为 Lv.1 / 50")
	_check(int(ms["next_rank_points"]) == 38, "空档距离 A1 应需 38 点")
	# 满点：800 点 → Lv.50 / A5 / is_max
	var full := AchievementSystem.new_state(merged)
	for code: String in full.keys():
		full[code]["is_achieved"] = true
	var msf := AchievementSystem.medal_summary(merged, full)
	_check(int(msf["points"]) == 800, "满点应为 800，实际 %d" % int(msf["points"]))
	_check(int(msf["achieved"]) == 64, "应 64 条全解锁，实际 %d" % int(msf["achieved"]))
	_check(int(msf["level"]) == 50, "满点应为 Lv.50，实际 %d" % int(msf["level"]))
	_check(int(msf["rank"]) == 5, "满点应为 A5，实际 %d" % int(msf["rank"]))
	_check(bool(msf["is_max"]), "满点 is_max 应为 true")
	_check(int(AchievementSystem.monthly_income(full)["gold"]) == 1600, "800 点应 1600 金/月")
	# M 组统计（界面 M 组行 / M 组页）
	var g0 := AchievementSystem.dlc_group_summary(merged, st)
	_check(int(g0["count"]) == 10 and int(g0["max_points"]) == 160,
		"M 组统计应为 10 条 / 160 点，实际 %d / %d" % [int(g0["count"]), int(g0["max_points"])])
	_check(int(g0["achieved"]) == 0 and int(g0["points"]) == 0, "空档 M 组应 0 解锁 / 0 点")
	var mst := st.duplicate(true)
	for code in M_CODES:
		mst[code]["is_achieved"] = true
	var g1 := AchievementSystem.dlc_group_summary(merged, mst)
	_check(int(g1["achieved"]) == 10 and int(g1["points"]) == 160, "M 组全解锁应为 10/10 · 160/160 点")
	_check(is_equal_approx(float(g1["ratio"]), 1.0), "M 组全解锁 ratio 应为 1.0")
	# 关闭时 M 组统计为空（界面据此隐藏 M 行）
	var gp := AchievementSystem.dlc_group_summary(plain, AchievementSystem.new_state(plain))
	_check(int(gp["count"]) == 0 and int(gp["max_points"]) == 0, "关闭时 M 组统计应为空")
	# M 组条目按 order 排序（M1..M10，修复字符串排序 M10 排在 M2 前）
	var items := AchievementSystem.dlc_group_achievements(merged, st)
	_check(items.size() == 10, "M 组条目应有 10 条")
	if items.size() == 10:
		for i in 10:
			_check(String(items[i]["code"]) == String(M_CODES[i]),
				"第 %d 条应为 %s，实际 %s（order 排序）" % [i + 1, String(M_CODES[i]), String(items[i]["code"])])
	print("[TEST] dlc_achievements points_rank ok (800 点 → 阈值 %s / 满点 A5)" % str(TH_800))


# ────────────────────────────── 4. 事件触发 ──────────────────────────────

## 在给定 data/state 上发一次事件，返回 {state, unlocked}
func _fire(data: Dictionary, state: Dictionary, ev: String, ctx: Dictionary) -> Dictionary:
	return AchievementSystem.on_event(state, data, ev, ctx)


func _test_events() -> void:
	var plain := _load(ACH_PATH)
	var merged := AchievementSystem.apply_dlc_achievements(plain, _load(DLC_PATH))
	var st0 := AchievementSystem.new_state(merged)
	_check(st0.has("M1") and st0.has("M10"), "DLC 状态应含 M1–M10")
	# 每条 M 组事件各解锁对应成就
	for case: Dictionary in EVENT_CASES:
		var code := String(case["code"])
		var r := _fire(merged, st0, String(case["event"]), case["ctx"])
		var unlocked: Array = r["unlocked"]
		_check(unlocked.has(code), "事件 %s（ctx=%s）应解锁 %s，实际 %s" % [
			String(case["event"]), str(case["ctx"]), code, str(unlocked)])
		_check(bool((r["state"] as Dictionary)[code]["is_achieved"]), "%s 解锁后 is_achieved 应为 true" % code)
		# 幂等：再发一次不会重复解锁
		var r2 := _fire(merged, r["state"], String(case["event"]), case["ctx"])
		_check(not (r2["unlocked"] as Array).has(code), "%s 已解锁后不应重复解锁" % code)
	# 阈值 / 匹配值不满足：不触发
	var r_bad := _fire(merged, st0, "hansa_master", {"stations": 4})
	_check(not (r_bad["unlocked"] as Array).has("M2"), "hansa_master stations=4（<5）不应解锁 M2")
	r_bad = _fire(merged, st0, "bavaria_tilly_defeated", {"elector": "brandenburg"})
	_check(not (r_bad["unlocked"] as Array).has("M6"), "bavaria_tilly_defeated elector=brandenburg 不应解锁 M6")
	r_bad = _fire(merged, st0, "endgame_a_rank", {"rank": "B"})
	_check(not (r_bad["unlocked"] as Array).has("M10"), "endgame_a_rank rank=B 不应解锁 M10（要求 A）")
	r_bad = _fire(merged, st0, "gutenberg_dungeon", {"dungeon": "dungeon1"})
	_check(not (r_bad["unlocked"] as Array).has("M9"), "gutenberg_dungeon dungeon1 不应解锁 M9（要求 dungeon7）")
	# 一条事件不误伤其他 M 成就
	var r_one := _fire(merged, st0, "grosskurfurst", {"title": "grosskurfurst"})
	_check((r_one["unlocked"] as Array) == ["M8"],
		"grosskurfurst 只应解锁 M8，实际 %s" % str(r_one["unlocked"]))
	# 批量（on_events）：一次结算多个事件
	var batch := AchievementSystem.on_events(st0, merged, [
		{"event": "teutonic_honoured", "ctx": {"faction": "blade"}},
		{"event": "hospitaller_honoured", "ctx": {"faction": "shadow"}},
		{"event": "grosskurfurst", "ctx": {"title": "grosskurfurst"}},
	])
	for code in ["M3", "M4", "M8"]:
		_check((batch["unlocked"] as Array).has(code), "on_events 批量应解锁 %s" % code)
	# 事件目录带上 M 组事件（event_catalog 供界面/文档展示）
	var ev := AchievementSystem.event_catalog(merged)
	for en in ["bavaria_tilly_defeated", "hansa_master", "grosskurfurst",
			"gutenberg_dungeon", "endgame_a_rank"]:
		_check(ev.has(en), "合并后事件目录应含 M 组事件 %s" % en)
	print("[TEST] dlc_achievements events ok (10 条 M 成就全部可被 on_event 触发)")


func _test_events_disabled() -> void:
	var plain := _load(ACH_PATH)
	var st0 := AchievementSystem.new_state(plain)
	_check(not st0.has("M1"), "关闭时状态不应含 M 组")
	# 关闭时同一批 M 组事件一次都不命中
	for case: Dictionary in EVENT_CASES:
		var r := _fire(plain, st0, String(case["event"]), case["ctx"])
		for code in M_CODES:
			_check(not (r["unlocked"] as Array).has(code),
				"关闭时事件 %s 不应解锁 %s" % [String(case["event"]), code])
		_check(not (r["state"] as Dictionary).has(String(case["code"])),
			"关闭时不应写入 M 组成员 %s" % String(case["code"]))
	# 但原版事件轴仍然正常（M1 复用的 league_won village 应解锁原版 L1，而不是 M1）
	var r_l1 := _fire(plain, st0, "league_won", {"league": "village", "no_loss": false})
	_check((r_l1["unlocked"] as Array).has("L1"), "关闭时 league_won village 仍应解锁原版 L1")
	_check(not (r_l1["unlocked"] as Array).has("M1"), "关闭时不应解锁 M1")
	# 原版 Q9 仍只由 faction=all 触发（M5 的 honoured_count 轴不改变它）
	var r_q9 := _fire(plain, st0, "faction_honoured", {"faction": "all"})
	_check((r_q9["unlocked"] as Array).has("Q9"), "关闭时 faction_honoured all 仍应解锁原版 Q9")
	_check(not (r_q9["unlocked"] as Array).has("M5"), "关闭时不应解锁 M5")
	print("[TEST] dlc_achievements events_disabled ok (关闭时 M 组事件零命中，原版事件轴不变)")


# ────────────────────────────── 5. 场景 ──────────────────────────────
##
## 注意：--script 模式下 autoload 名称编译期不可见，用 root.get_node 动态获取（与 test_achievement_wire 同法）。

func _run_async() -> void:
	var save_sys = root.get_node_or_null("SaveSystem")
	var cdb = root.get_node_or_null("ContentDB")
	if save_sys == null or cdb == null:
		_check(false, "缺少 SaveSystem / ContentDB autoload")
		quit(1)
		return
	# autoload 的绝对路径查找要等场景树进入第一帧（_initialize 阶段 root 还没挂进树）
	await process_frame
	var backup: Dictionary = save_sys.data
	var backup_slot: int = int(save_sys.current_slot)
	var slot_path := "user://savegame_%d.json" % backup_slot
	var had_file := FileAccess.file_exists(slot_path)
	var file_bak := FileAccess.get_file_as_string(slot_path) if had_file else ""

	await _test_scene_plain(save_sys, cdb)
	await _test_scene_dlc(save_sys, cdb)
	await _test_cross_scene_save(save_sys, cdb)
	for player in root.get_node("AudioBus").get_children():
		player.stop()
	await create_timer(0.25).timeout

	save_sys.data = backup
	save_sys.current_slot = backup_slot
	_restore_file(slot_path, had_file, file_bak)
	cdb.load_dlc()
	if _fails > 0:
		print("[TEST] dlc_achievements scene FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] dlc_achievements scene ok (关闭 54 条 / 2 页签；开启 64 条 / 3 页签 + M 组 10 行)")
	quit()


func _fresh_save(dlc_enabled: String) -> Dictionary:
	return {"gold": 0, "kurestal": 0, "difficulty": 0, "day": 1, "_slot": 0,
		"dlc_enabled": dlc_enabled}


## DLC 关闭：54 条、2 个页签、无 M 组页、总结页 M 行隐藏
func _test_scene_plain(save_sys, cdb) -> void:
	save_sys.data = _fresh_save("")
	cdb.load_dlc()
	var packed = load("res://scenes/achievement.tscn")
	_check(packed != null, "achievement.tscn 加载失败")
	if packed == null:
		return
	var inst = packed.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	_check(int((inst._data.get("achievements", {}) as Dictionary).size()) == 54,
		"关闭时界面数据应为 54 条，实际 %d" % int((inst._data.get("achievements", {}) as Dictionary).size()))
	_check(int(AchievementSystem.max_points(inst._data)) == 640, "关闭时上限应为 640")
	_check(inst._tab_buttons.size() == 2, "关闭时应有 2 个页签，实际 %d" % inst._tab_buttons.size())
	_check(String(inst._tab_buttons[0].text) == "总结", "关闭时第 1 页签应为「总结」")
	_check(String(inst._tab_buttons[1].text) == "细节列表", "关闭时第 2 页签应为「细节列表」")
	_check(inst._detail_list.get_child_count() == 54,
		"关闭时细节列表应为 54 行，实际 %d" % inst._detail_list.get_child_count())
	_check(inst._dlc_line != null and not inst._dlc_line.visible, "关闭时 M 组行应隐藏")
	_check(inst._dlc_medal != null and not inst._dlc_medal.visible, "关闭时 M 组徽章应隐藏")
	_check(not inst._data.has("_dlc_achievements_added"), "关闭时数据不应带 DLC 合并标记")
	_check(String(inst._points_label.text) == "成就点 0 / 640",
		"关闭时点数行应为「成就点 0 / 640」，实际「%s」" % String(inst._points_label.text))
	# 关闭时事件调试栏只有原版 8 个按钮（不出现 M 组按钮）
	var bar = inst.get_node_or_null("EventBar")
	_check(bar != null, "缺少 EventBar 调试栏")
	if bar != null:
		_check(bar.get_child_count() == 8,
			"关闭时事件调试栏应为 8 个按钮，实际 %d" % bar.get_child_count())
	_check(_row_name(inst, "Row_B1") == "十战十胜", "关闭时 B1 行应显示中文名")
	_check(_row_name(inst, "Row_L1") == "交易成交", "应复用原版中文成就名")
	_check(inst._data.achievements.B1.name == "Decathon", "显示中文不能改写原始条目")
	_check(_condition(inst, "Q6").contains("荣耀之刃") and _condition(inst, "R4").contains("奎恩斯福斯"),
		"原版条件使用基础阵营和角色译名")
	inst.queue_free()
	await process_frame
	print("[TEST] dlc_achievements scene_plain ok (54 条 / 2 页签 / M 行隐藏 / 原版中文名)")


## DLC 开启：64 条、3 个页签（含「魔幻神罗 M」）、M 组页 10 行、总结页 M 行可见
func _test_scene_dlc(save_sys, cdb) -> void:
	save_sys.data = _fresh_save(DLC_ID)
	cdb.load_dlc()
	_check(bool(cdb.is_dlc_enabled()), "DLC 应判定为开启")
	var packed = load("res://scenes/achievement.tscn")
	var inst = packed.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	var ach: Dictionary = inst._data.get("achievements", {})
	_check(ach.size() == 64, "开启时界面数据应为 64 条，实际 %d" % ach.size())
	_check(int(AchievementSystem.max_points(inst._data)) == 800, "开启时上限应为 800")
	_check(int(inst._data.get("_dlc_achievements_added", 0)) == 10, "开启时应带 10 条追加标记")
	# 页签
	_check(inst._tab_buttons.size() == 3, "开启时应有 3 个页签，实际 %d" % inst._tab_buttons.size())
	_check(String(inst._tab_buttons[2].text).contains("魔幻神罗"),
		"第 3 页签应为「魔幻神罗 M」，实际「%s」" % String(inst._tab_buttons[2].text))
	_check(String(inst._tab_buttons[2].name) == "TabDlc", "第 3 页签节点名应为 TabDlc")
	# 总结页
	_check(String(inst._points_label.text) == "成就点 0 / 800",
		"开启时点数行应为「成就点 0 / 800」，实际「%s」" % String(inst._points_label.text))
	_check(inst._dlc_line.visible, "开启时总结页 M 组行应可见")
	_check(inst._dlc_line.text.contains("M 组"), "M 组行文本应含「M 组」，实际「%s」" % inst._dlc_line.text)
	_check(inst._dlc_line.text.contains("0 / 10"), "M 组行应显示 0 / 10，实际「%s」" % inst._dlc_line.text)
	_check(inst._dlc_line.text.contains("160"), "M 组行应显示 M 组满点 160，实际「%s」" % inst._dlc_line.text)
	_check(inst._dlc_medal.visible, "开启时 M 组徽章应可见")
	# 细节列表（全部）：64 行
	_check(inst._detail_list.get_child_count() == 64,
		"开启时细节列表应为 64 行，实际 %d" % inst._detail_list.get_child_count())
	_check(_row_name(inst, "Row_M1") == "帝国自由骑士",
		"M1 行应显示中文名「帝国自由骑士」，实际「%s」" % _row_name(inst, "Row_M1"))
	_check(_condition(inst, "L1").contains("帝国骑士圈") and _condition(inst, "D7").contains("布拉格皇城炼金地宫"),
		"原版成就条件应采用当前联赛和遗迹译名")
	_check(_condition(inst, "Q6").contains("条顿骑士团") and _condition(inst, "R4").contains("铁手葛兹"),
		"阵营和角色应优先使用扩展译名")
	for code in M_CODES:
		_check(_row_name(inst, "Row_" + code) == ach[code].name_zh and _condition(inst, code) == ach[code].description_zh,
			"%s 保留扩展自带译名与描述" % code)
	# M 组页：切到第 3 页签 → 只显示 10 行（按 order 排序，M1..M10）
	inst._show_tab(2)
	await process_frame
	await process_frame
	_check(inst._detail_list.get_child_count() == 10,
		"M 组页应为 10 行，实际 %d" % inst._detail_list.get_child_count())
	_check(inst._detail_stats.text.contains("M 组"), "M 组页统计行应含「M 组」")
	_check(inst._detail_stats.text.contains("0 / 10"), "M 组页统计应显示 0 / 10")
	_check(inst._detail_stats.text.contains("160"), "M 组页统计应显示 M 组满点 160")
	var names: Array = []
	for c in inst._detail_list.get_children():
		names.append(String(c.name))
		var condition := c.find_child("Condition", true, false) as Label
		_check(condition.get_global_rect().end.y <= c.get_global_rect().end.y,
			"%s 的扩展描述应在当前行内完整显示" % c.name)
	_check(names.size() == 10 and String(names[0]) == "Row_M1",
		"M 组页首行应为 Row_M1，实际 %s" % str(names))
	if names.size() == 10:
		_check(String(names[9]) == "Row_M10", "M 组页末行应为 Row_M10（order 排序），实际 %s" % str(names))
	# 事件调试栏多一个 M 组按钮（§5.3 M8 大选帝侯）
	var bar = inst.get_node_or_null("EventBar")
	_check(bar != null, "缺少 EventBar 调试栏")
	if bar != null:
		_check(bar.get_child_count() == 9,
			"开启时事件调试栏应为 9 个按钮（8 原版 + M8），实际 %d" % bar.get_child_count())
		var last = bar.get_child(8)
		_check(String(last.text) == "加冕大选帝侯",
			"第 9 个调试按钮应为「加冕大选帝侯」，实际「%s」" % String(last.text))
		_check(String(last.tooltip_text).contains("grosskurfurst"),
			"第 9 个调试按钮的 tooltip 应含 grosskurfurst")
	# 走一次界面真实链路：发 grosskurfurst 事件 → M8 解锁 → 总结页 M 组行进到 1 / 10
	inst._on_event("grosskurfurst", {"title": "grosskurfurst"})
	await process_frame
	await process_frame
	_check(inst._dlc_line.text.contains("1 / 10"),
		"触发 M8 后 M 组行应显示 1 / 10，实际「%s」" % inst._dlc_line.text)
	_check(inst._dlc_line.text.contains("20"), "触发 M8 后 M 组点应 +20，实际「%s」" % inst._dlc_line.text)
	_check(bool((inst._state.get("M8", {}) as Dictionary).get("is_achieved", false)),
		"场景 _on_event 后 _state[M8] 应为已解锁")
	var recent := inst.find_child("RecentName0", true, false) as Label
	_check(recent.text == ach.M8.name_zh and recent.tooltip_text.contains(ach.M8.description_zh),
		"最近成就与列表应使用相同的扩展译文")
	_check(String(inst._detail_stats.text).contains("1 / 10"),
		"M 组页统计应显示 1 / 10，实际「%s」" % inst._detail_stats.text)
	inst.queue_free()
	await process_frame
	print("[TEST] dlc_achievements scene_dlc ok (64 条 / 3 页签 / M 组页 10 行 / 总结页 M 行 / M8 事件链路)")


func _condition(inst, code: String) -> String:
	return inst._detail_list.get_node("Row_" + code).find_child("Condition", true, false).text


func _test_cross_scene_save(save_sys, cdb) -> void:
	var base := _load(ACH_PATH)
	var definitions := AchievementSystem.apply_dlc_achievements(base, _load(DLC_PATH))
	var state := AchievementSystem.new_state(definitions)
	state = AchievementSystem.on_events(state, definitions, [
		{"event": "league_won", "ctx": {"league": "village"}},
		{"event": "dungeon_completed", "ctx": {"dungeon": "dungeon7"}},
		{"event": "gutenberg_dungeon", "ctx": {"dungeon": "dungeon7"}},
	]).state
	state.M9.achieved_time = "2026-07-01T13:05:10"
	state.Q4.count = 17
	save_sys.new_game(0)
	save_sys.data.dlc_enabled = DLC_ID
	save_sys.data.gold = 100000
	save_sys.data.settings.guides = false
	save_sys.data.upgrade_facility = {"admin": 2, "quest": 1, "training": 0, "battle": 1}
	AchievementSystem.save_state(state, save_sys.data)
	var saved: Dictionary = save_sys.data.achievements_state
	saved["future"] = {"count": 4, "is_achieved": false, "details": ["keep"]}
	saved.Q4.extra = "keep"
	_check(save_sys.save_game(), "初始 DLC 进度应落盘")
	var original: Dictionary = _load(save_sys.slot_path(0)).achievements_state
	_check(original.size() == 65 and original.future.count == 4 and original.future.details == ["keep"],
		"初始档应包含 64 项成就及未知键的计数和附加数据")
	cdb.load_dlc()
	var recruitment = load("res://scenes/recruitment.tscn").instantiate()
	root.add_child(recruitment)
	recruitment._state.candidates = [{"class_key": "archer", "tier": 1, "level": 1, "salary": 1000,
		"preview_stats": {"str": 6, "sta": 3, "int": 2, "agi": 8}}]
	recruitment._selected = 0
	recruitment._on_recruit()
	recruitment._save_state()
	recruitment.queue_free()
	await process_frame
	_check_progress(save_sys, original, "招募")
	_check(save_sys.data.achievements_state.R1.count == 1, "普通招募应记一次进度")
	var facility = load("res://scenes/upgrade_facility.tscn").instantiate()
	root.add_child(facility)
	_check(facility._status.tooltip_text.contains("条顿骑士团、医院骑士团")
		and facility._status.tooltip_text.contains("训练点上限"), "设施摘要应显示中文与扩展阵营名称")
	facility._open_facility_page()
	facility._on_pick("quest", 1)
	_check(facility._detail.desc.text.contains("条顿骑士团"), "任务设施详情应采用扩展阵营名称")
	facility._on_pick("battle", 2)
	_check(facility._detail.desc.text == "解锁职业升级。", "职业升级说明应为中文")
	facility._on_upgrade("admin")
	_check(facility._status.text.contains("监督") and facility._detail.upgraded.text == "已升级", "满级状态与成就通知应为中文")
	facility.queue_free()
	await process_frame
	_check_progress(save_sys, original, "设施升满")
	_check(save_sys.data.achievements_state.U1.is_achieved, "行政设施满级应解锁 U1")
	save_sys.data.dlc_enabled = ""
	cdb.load_dlc()
	var achievement = load("res://scenes/achievement.tscn").instantiate()
	root.add_child(achievement)
	_check(achievement._state.size() == 54 and achievement._ms.max_points == 640, "关闭扩展后隐藏的成就不能参与统计")
	achievement._on_event("quest_completed", {})
	achievement.queue_free()
	await process_frame
	_check_progress(save_sys, original, "原版成就页", 18)
	var reloaded := AchievementSystem.load_state(definitions, save_sys.data)
	_check(reloaded.M1.is_achieved and reloaded.M9.is_achieved and reloaded.U1.is_achieved,
		"再次启用扩展后应同时读回原版与扩展进度")
	print("[TEST] dlc_achievements cross_scene_save ok")


func _check_progress(save_sys, original: Dictionary, action: String, quests: int = 17) -> void:
	save_sys.data = {}
	_check(save_sys.load_game(0), "%s后应独立读盘" % action)
	var saved: Dictionary = save_sys.data.achievements_state
	_check(saved.size() == original.size(), "%s后保持全部成就" % action)
	for code in ["M1", "M9", "D7", "future"]:
		_check(saved.get(code) == original[code], "%s后保留 %s 的时间、计数与额外字段" % [action, code])
	_check(saved.Q4.count == quests and not saved.Q4.is_achieved and saved.Q4.get("extra") == "keep",
		"%s后未完成进度与扩展字段应准确" % action)


## 某一行 PanelContainer 的名字（取 row 内 name 标签的文本）
func _row_name(inst, node_name: String) -> String:
	var row = inst._detail_list.get_node_or_null(node_name)
	if row == null:
		return ""
	if row.get_child_count() == 0:
		return ""
	var box = row.get_child(0)
	for c in box.get_children():
		if c is Label and float(c.position.x) > 100.0 and float(c.position.x) < 200.0:
			return String(c.text)
	return ""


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
