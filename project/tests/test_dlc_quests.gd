extends SceneTree
## DLC-1《魔幻神罗》第二步测试：四大势力任务叙事覆写（docs/dlc-magna-germania.md §3 / §5.3）
##   godot --headless --path <project> --script res://tests/test_dlc_quests.gd
##
## 覆盖：
##   1) 数据段：quests_override 覆盖 87 条（royal 7 / golden 24 / blade 27 / shadow 29），
##      每条 title_zh / title_en / description_zh / faction_label / arc_zh 齐全；
##      派系标签映射（皇家→帝国国教 / 黄金→新教教会 / 荣耀之刃→条顿骑士团 / 暗影→医院骑士团）；
##      每派系 §5.3 三条叙事线都用到；原版文本缺失的条目显式标 inferred + confidence
##   2) 覆写生效：QuestSystem.apply_dlc_quests 深拷贝后逐条换文案；
##      难度 / 奖励 / 声望点 / 天数 / 敌军编成 / story_totals 与原版逐值相等（只覆写文案）
##   3) 关闭不生效：dlc 为空 / 无 quests_override → 原样返回入参；原版 quests.json 不被就地修改
##   4) 派系标签 API：faction_label / tab_label / quest_faction_label
##   5) 场景：quest.tscn 在 DLC 开启时显示四大势力标签与中文标题；关闭时显示原版标签与英文标题

const QuestSystem := preload("res://scripts/systems/quest_system.gd")

const DLC_PATH := "res://data/dlc_magna_germania.json"
const QUESTS_PATH := "res://data/quests.json"
const DLC_ID := "magna_germania"

## §3 任务界面派系标签（任务约定：皇家→帝国国教、黄金→新教教会、荣耀之刃→条顿骑士团、暗影→医院骑士团）
const FACTION_LABELS := {
	"royal": "帝国国教",
	"golden": "新教教会",
	"blade": "条顿骑士团",
	"shadow": "医院骑士团",
}
## 原版 quests.json types[*].faction（DLC 关闭时必须原样显示）
const PLAIN_FACTIONS := {
	"royal": "THE ROYAL CONTINGENT",
	"golden": "GOLDEN SCALES",
	"blade": "BLADE OF GLORY",
	"shadow": "SHADOW CORPS",
}
## §5.3 四派系各三条叙事线
const ARCS := {
	"royal": ["镇压异端", "护送圣物", "整肃印刷所"],
	"golden": ["保护传道", "夺矿脉", "资助火药"],
	"blade": ["边境御敌", "军纪", "重甲突击"],
	"shadow": ["瘟疫救援", "秘密外交", "异端肃清"],
}
## §3 任务条数（条数不变）
const COUNTS := {"royal": 7, "golden": 24, "blade": 27, "shadow": 29}
## 原版文本缺失、需要推断标题/描述的条目（必须显式标注，不编造原版文本）
const INFERRED_IDS := ["royal_07", "blade_14", "shadow_12"]
## 只读数值 / 编成 / 阶梯字段：覆写后必须与原版逐值相等
const VALUE_KEYS := [
	"difficulty", "gold", "kurestal", "rep_points", "requirement", "location", "unique",
	"enemy_units", "enemy_formation", "enemy_stats", "enemy_type", "required_days",
	"reputation_tier", "story_pkid", "index_in_type", "quest_type", "quest_type_id",
]

var dlc: Dictionary = {}
var plain: Dictionary = {}
var ov: Dictionary = {}


func _initialize() -> void:
	dlc = _load(DLC_PATH)
	plain = _load(QUESTS_PATH)
	assert(not dlc.is_empty(), "DLC 数据文件缺失：%s" % DLC_PATH)
	assert(not plain.is_empty(), "quests.json 缺失")
	ov = dlc.get("quests_override", {})
	assert(not ov.is_empty(), "dlc_magna_germania.json 缺少 quests_override 段")
	_test_section_shape()
	_test_faction_mapping()
	_test_arcs()
	_test_inferred()
	_test_apply_overwrites()
	_test_values_unchanged()
	_test_disabled_noop()
	_test_label_api()
	_run_async()


func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


# ══════════════════════════════════════════════════════════════
# 1) 数据段结构：87 条全覆盖
# ══════════════════════════════════════════════════════════════

func _test_section_shape() -> void:
	var meta: Dictionary = ov.get("_meta", {})
	assert(not meta.is_empty(), "quests_override._meta 缺失")
	assert(not String(meta.get("policy_zh", "")).is_empty(), "_meta.policy_zh 应说明只覆写文案")
	var texts: Dictionary = ov.get("quests", {})
	_eq(str(texts.size()), "87", "quests_override.quests 条数")
	var plain_quests: Dictionary = plain.get("quests", {})
	_eq(str(plain_quests.size()), "87", "原版 quests.json 条数（不得改动）")

	# 四派系各自条数与 quest_ids 顺序（与 quests.json 的 index_in_type 一致）
	var factions: Dictionary = ov.get("factions", {})
	_eq(str(_visible_keys(factions).size()), "4", "quests_override.factions 派系数")
	for fid in ["royal", "golden", "blade", "shadow"]:
		assert(factions.has(fid), "缺少派系覆写：%s" % fid)
		var f: Dictionary = factions[fid]
		_eq(str(int(f.get("quest_count", -1))), str(COUNTS[fid]), "%s.quest_count" % fid)
		var ids: Array = f.get("quest_ids", [])
		_eq(str(ids.size()), str(COUNTS[fid]), "%s.quest_ids 条数" % fid)
		var want: Array = []
		for q in QuestSystem.quests_of_type(plain, fid):
			want.append(String(q["id"]))
		_eq(str(ids), str(want), "%s.quest_ids 应按 index_in_type 顺序与 quests.json 一致" % fid)
		assert((f.get("arcs", []) as Array).size() == 3, "%s.arcs 应为三条叙事线" % fid)
		assert(not String(f.get("narrative_zh", "")).is_empty(), "%s.narrative_zh 缺失" % fid)

	# 逐条字段齐全 + quest_type 与派系一致 + 派系计数
	var seen := {"royal": 0, "golden": 0, "blade": 0, "shadow": 0}
	for qid: String in texts.keys():
		assert(plain_quests.has(qid), "覆写里有原版不存在的任务：%s" % qid)
		var e: Dictionary = texts[qid]
		var tag := "quests_override.quests.%s" % qid
		for k in ["quest_type", "faction_label", "arc_zh", "title_zh", "title_en",
				"description_zh", "inferred", "confidence", "confidence_note_zh"]:
			assert(e.has(k), "%s 缺少字段 %s" % [tag, k])
		var ftype := String(e["quest_type"])
		assert(ftype in ["royal", "golden", "blade", "shadow"], "%s.quest_type 非法：%s" % [tag, ftype])
		_eq(String(plain_quests[qid]["quest_type"]), ftype, "%s.quest_type 应与原版一致" % qid)
		seen[ftype] = int(seen[ftype]) + 1
		for k in ["title_zh", "title_en", "description_zh", "faction_label", "arc_zh", "confidence_note_zh"]:
			assert(not String(e[k]).strip_edges().is_empty(), "%s.%s 不应为空" % [tag, k])
		assert(String(e["title_zh"]).length() <= 22,
			"%s.title_zh 应 ≤ 22 字符（列表列宽，short_title 会截断）：%s" % [tag, String(e["title_zh"])])
		assert(String(e["confidence"]) in ["high", "medium", "low"],
			"%s.confidence 应为 high/medium/low，实际 %s" % [tag, String(e["confidence"])])
		assert(e["inferred"] is bool, "%s.inferred 应为 bool" % tag)
	for fid: String in COUNTS.keys():
		_eq(str(seen[fid]), str(COUNTS[fid]), "%s 覆写条数" % fid)
	# 声明的 inferred 计数与逐条标记一致
	var inferred := 0
	for qid: String in texts.keys():
		if bool((texts[qid] as Dictionary)["inferred"]):
			inferred += 1
	_eq(str(int(meta.get("inferred_count", -1))), str(inferred), "_meta.inferred_count 应与逐条 inferred 一致")
	_eq(str(inferred), "3", "推断条目数（royal_07 / blade_14 / shadow_12）")
	print("[TEST] dlc_quests section ok (87 = 7/24/27/29, 字段齐全)")


# ══════════════════════════════════════════════════════════════
# 2) 派系标签映射 / 3) 叙事线 / 4) 推断标注
# ══════════════════════════════════════════════════════════════

func _test_faction_mapping() -> void:
	var texts: Dictionary = ov.get("quests", {})
	var factions: Dictionary = ov.get("factions", {})
	for fid: String in FACTION_LABELS.keys():
		_eq(String((factions[fid] as Dictionary).get("label", "")), String(FACTION_LABELS[fid]),
			"factions.%s.label 派系标签映射" % fid)
		assert(not String((factions[fid] as Dictionary).get("label_en", "")).is_empty(),
			"factions.%s.label_en 不应为空" % fid)
	for qid: String in texts.keys():
		var e: Dictionary = texts[qid]
		_eq(String(e["faction_label"]), String(FACTION_LABELS[String(e["quest_type"])]),
			"%s.faction_label 应等于其派系标签" % qid)
	# 覆写标签与 factions_override 的势力短标签取自同一映射（不冲突）
	var fo: Dictionary = dlc.get("factions_override", {})
	_eq(String((fo["royal"] as Dictionary).get("label", "")), "帝国国教", "factions_override.royal.label")
	_eq(String((fo["shadow"] as Dictionary).get("label", "")), "医院", "factions_override.shadow.label（短标签）")
	print("[TEST] dlc_quests faction_mapping ok (皇家→帝国国教 … 暗影→医院骑士团)")


func _test_arcs() -> void:
	var texts: Dictionary = ov.get("quests", {})
	var dist := {}
	for qid: String in texts.keys():
		var e: Dictionary = texts[qid]
		var fid := String(e["quest_type"])
		var arc := String(e["arc_zh"])
		assert(ARCS[fid].has(arc), "%s.arc_zh「%s」不属于 %s 的 §5.3 叙事线 %s" % [qid, arc, fid, str(ARCS[fid])])
		var key := "%s/%s" % [fid, arc]
		dist[key] = int(dist.get(key, 0)) + 1
	# 每派系三条叙事线都要用到（叙事重构不能只写一条线）
	for fid: String in ARCS.keys():
		for arc in ARCS[fid]:
			assert(dist.has("%s/%s" % [fid, arc]), "%s 未覆盖叙事线「%s」" % [fid, arc])
	print("[TEST] dlc_quests arcs ok (%s)" % str(dist))


func _test_inferred() -> void:
	var texts: Dictionary = ov.get("quests", {})
	var plain_quests: Dictionary = plain.get("quests", {})
	for qid: String in INFERRED_IDS:
		var e: Dictionary = texts[qid]
		assert(bool(e["inferred"]), "%s 原版文本缺失，必须标 inferred: true" % qid)
		assert(String(e["confidence"]) in ["medium", "low"], "%s 推断项置信度不应为 high" % qid)
		var pq: Dictionary = plain_quests[qid]
		var missing_title := pq.get("title") == null
		var missing_desc := pq.get("description") == null
		assert(missing_title or missing_desc, "%s 标了 inferred，但原版 title/description 都存在" % qid)
	# 反向：未标 inferred 的条目，原版必须有标题与描述（不假装推断）
	for qid: String in texts.keys():
		if bool((texts[qid] as Dictionary)["inferred"]):
			continue
		var pq2: Dictionary = plain_quests[qid]
		assert(not (pq2.get("title") == null or pq2.get("description") == null),
			"%s 原版文本缺失却没标 inferred" % qid)
	_eq(String((texts["royal_07"] as Dictionary)["confidence"]), "low", "royal_07（title/desc 全缺）应为 low")
	_eq(String((texts["blade_14"] as Dictionary)["confidence"]), "medium", "blade_14（仅缺 title）应为 medium")
	_eq(String((texts["shadow_12"] as Dictionary)["confidence"]), "medium", "shadow_12（仅缺 description）应为 medium")
	print("[TEST] dlc_quests inferred ok (3 条推断：royal_07 low / blade_14 medium / shadow_12 medium)")


# ══════════════════════════════════════════════════════════════
# 5) 覆写生效：87 条全部换文案
# ══════════════════════════════════════════════════════════════

func _test_apply_overwrites() -> void:
	var merged: Dictionary = QuestSystem.apply_dlc_quests(plain, dlc)
	assert(not merged.is_empty(), "合并结果不应为空")
	assert(bool(merged.get("_dlc_quests_applied", false)), "合并结果应带 _dlc_quests_applied 标记")
	_eq(str(int(merged.get("_dlc_quests_count", -1))), "87", "_dlc_quests_count 应覆盖全部 87 条")
	# 原版入参未被就地修改（只读合并）
	_eq(QuestSystem.quest_title(plain["quests"]["royal_01"]), "Secure The Perimeter",
		"原版 quests.json 的 title 不应被就地修改")
	assert(not plain.has("_dlc_quests_applied"), "原版数据不应被写入标记")
	assert(not (plain["types"]["royal"] as Dictionary).has("faction_label"), "原版 types 不应被就地写入标签")

	var texts: Dictionary = ov["quests"]
	var mq: Dictionary = merged["quests"]
	_eq(str(mq.size()), "87", "合并后任务数不变")
	var changed := 0
	for qid: String in mq.keys():
		var q: Dictionary = mq[qid]
		var e: Dictionary = texts[qid]
		_eq(String(q["title"]), String(e["title_zh"]), "%s 标题应换成 DLC 文案" % qid)
		_eq(String(q["description"]), String(e["description_zh"]), "%s 描述应换成 DLC 文案" % qid)
		_eq(String(q["title_en"]), String(e["title_en"]), "%s 应带 DLC 英文标题" % qid)
		_eq(String(q["faction_label"]), String(e["faction_label"]), "%s 应带派系标签" % qid)
		_eq(String(q["arc_zh"]), String(e["arc_zh"]), "%s 应带叙事线" % qid)
		assert(QuestSystem.has_text(q), "%s 覆写后必须有标题" % qid)
		assert(QuestSystem.quest_title(q) != QuestSystem.TEXT_MISSING,
			"%s DLC 开启时不应再出现「文本未导出」" % qid)
		assert(QuestSystem.quest_description(q) != QuestSystem.TEXT_MISSING,
			"%s DLC 开启时描述不应缺失" % qid)
		if bool(e["inferred"]):
			assert(bool(q.get("dlc_inferred", false)), "%s 推断项应在合并结果上留痕" % qid)
		changed += 1
	_eq(str(changed), "87", "逐条覆写条数")
	# 原有的全文查找（原版 2 条无标题）在 DLC 下已补全
	assert(QuestSystem.has_text(mq["royal_07"]), "royal_07 覆写后应有标题")
	assert(QuestSystem.has_text(mq["blade_14"]), "blade_14 覆写后应有标题")
	# short_title 不因中文标题过长而溢出列表：87 条截断后都 ≤ 22
	for qid: String in mq.keys():
		assert(QuestSystem.short_title(mq[qid], 22).length() <= 22, "%s 短标题超长" % qid)
	print("[TEST] dlc_quests apply ok (87/87 条换成 DLC 文案，原版入参未被就地修改)")


# ══════════════════════════════════════════════════════════════
# 6) 数值不变（只覆写文案）
# ══════════════════════════════════════════════════════════════

func _test_values_unchanged() -> void:
	var merged: Dictionary = QuestSystem.apply_dlc_quests(plain, dlc)
	var pq: Dictionary = plain["quests"]
	var mq: Dictionary = merged["quests"]
	for qid: String in pq.keys():
		var a: Dictionary = pq[qid]
		var b: Dictionary = mq[qid]
		for k: String in VALUE_KEYS:
			_eq(JSON.stringify(a.get(k)), JSON.stringify(b.get(k)), "%s.%s 应沿用原版数值" % [qid, k])
		# 原版除 title/description 之外的所有字段都不得变动（含 _confidence / _source 等元字段）
		for k: String in a.keys():
			if k == "title" or k == "description":
				continue
			_eq(JSON.stringify(a[k]), JSON.stringify(b.get(k)), "%s.%s 覆写不应改动" % [qid, k])
	# 汇总与 type 段数值不变
	_eq(JSON.stringify(merged.get("story_totals")), JSON.stringify(plain.get("story_totals")), "story_totals 不变")
	_eq(JSON.stringify(merged.get("quest_text_map")), JSON.stringify(plain.get("quest_text_map")), "quest_text_map 不变")
	var pt: Dictionary = plain["types"]
	var mt: Dictionary = merged["types"]
	for tid: String in pt.keys():
		for k: String in (pt[tid] as Dictionary).keys():
			_eq(JSON.stringify((pt[tid] as Dictionary)[k]), JSON.stringify((mt[tid] as Dictionary).get(k)),
				"types.%s.%s 覆写不应改动" % [tid, k])
		_eq(String((mt[tid] as Dictionary).get("faction_label", "")), String(FACTION_LABELS[tid]),
			"types.%s.faction_label 应为 DLC 派系标签" % tid)
	# 声望阶梯（reputation.tiers）原样保留——数值不在覆写范围内
	_eq(JSON.stringify(merged.get("reputation")), JSON.stringify(plain.get("reputation")), "声望阶梯不变")
	print("[TEST] dlc_quests values ok (难度/奖励/声望点/天数/敌军/阶梯逐值不变)")


# ══════════════════════════════════════════════════════════════
# 7) DLC 关闭：原样返回、行为与覆写前一致
# ══════════════════════════════════════════════════════════════

func _test_disabled_noop() -> void:
	# dlc 为空 → 原样返回同一份数据（内容相等、无拷贝标记）
	var same: Dictionary = QuestSystem.apply_dlc_quests(plain, {})
	assert(same == plain, "DLC 关闭时 apply_dlc_quests 应原样返回入参数据")
	assert(not same.has("_dlc_quests_applied"), "关闭时不应加覆写标记")
	assert(not QuestSystem.has_dlc_quests({}), "空 dlc 不应视为有覆写")
	# 只有 _meta 没有 quests_override 的 Overlay 也不生效
	var only_meta := {"_meta": {"dlc_id": DLC_ID}}
	assert(QuestSystem.apply_dlc_quests(plain, only_meta) == plain, "无 quests_override 时应原样返回")
	assert(not QuestSystem.has_dlc_quests(only_meta))
	var empty_texts := {"quests_override": {"quests": {}}}
	assert(QuestSystem.apply_dlc_quests(plain, empty_texts) == plain, "quests 为空时应原样返回")
	assert(not QuestSystem.has_dlc_quests(empty_texts))
	# 空 quests.json 入参也不炸
	assert((QuestSystem.apply_dlc_quests({}, dlc) as Dictionary).is_empty(), "空数据应原样返回")

	# 原版显示值仍是原版（含 2 条「文本未导出」）
	var pq: Dictionary = plain["quests"]
	_eq(QuestSystem.quest_title(pq["royal_01"]), "Secure The Perimeter", "关闭时 royal_01 标题为原版")
	_eq(QuestSystem.quest_title(pq["blade_27"]), "Greater Good", "关闭时 blade_27 标题为原版")
	_eq(QuestSystem.quest_title(pq["royal_07"]), QuestSystem.TEXT_MISSING, "关闭时 royal_07 仍是「文本未导出」")
	_eq(QuestSystem.quest_title(pq["blade_14"]), QuestSystem.TEXT_MISSING, "关闭时 blade_14 仍是「文本未导出」")
	_eq(QuestSystem.quest_title(pq["shadow_12"]), "Trimming The Roses", "关闭时 shadow_12 标题为原版")
	assert(not QuestSystem.has_text(pq["royal_07"]), "关闭时 royal_07 has_text 应为 false")
	_eq(String((plain["types"]["royal"] as Dictionary).get("faction", "")), String(PLAIN_FACTIONS["royal"]),
		"关闭时 royal 原版 faction 名")
	print("[TEST] dlc_quests disabled_noop ok (关闭原样返回，原版标题/文本缺失保持不变)")


# ══════════════════════════════════════════════════════════════
# 8) 派系标签 API（DLC 开 / 关）
# ══════════════════════════════════════════════════════════════

func _test_label_api() -> void:
	var merged: Dictionary = QuestSystem.apply_dlc_quests(plain, dlc)
	for fid: String in FACTION_LABELS.keys():
		_eq(QuestSystem.faction_label(merged, fid), String(FACTION_LABELS[fid]), "DLC 开启 faction_label(%s)" % fid)
		var tab := QuestSystem.tab_label(merged, fid, "FALLBACK")
		assert(tab.contains(String(FACTION_LABELS[fid])), "DLC 开启 tab_label(%s) 应含派系标签：%s" % [fid, tab])
		assert(not tab.contains("FALLBACK"), "DLC 开启时不应回落 fallback")
		# 关闭：回落原版 label_zh 与原版页签
		_eq(QuestSystem.faction_label(plain, fid),
			String((plain["types"][fid] as Dictionary).get("label_zh", "")), "关闭 faction_label(%s) 回落 label_zh" % fid)
		_eq(QuestSystem.tab_label(plain, fid, "FALLBACK"), "FALLBACK", "关闭 tab_label(%s) 回落 fallback" % fid)
		_eq(QuestSystem.quest_faction_label(merged["quests"][QuestSystem.quests_of_type(plain, fid)[0]["id"]]),
			String(FACTION_LABELS[fid]), "任务级 quest_faction_label(%s)" % fid)
		_eq(QuestSystem.quest_faction_label(plain["quests"][QuestSystem.quests_of_type(plain, fid)[0]["id"]]),
			"", "关闭时任务级派系标签为空（界面回落原版）")
	# 未知派系不炸
	_eq(QuestSystem.faction_label(merged, "nope"), "nope", "未知派系回落 id")
	_eq(QuestSystem.tab_label(merged, "nope", "X"), "X", "未知派系 tab 回落 fallback")
	print("[TEST] dlc_quests label_api ok (开：四势力标签 / 关：回落原版)")


# ══════════════════════════════════════════════════════════════
# 9) 场景：quest.tscn 的显示切换
# ══════════════════════════════════════════════════════════════

func _run_async() -> void:
	await process_frame
	await process_frame
	var ss = root.get_node_or_null("SaveSystem")
	var cdb = root.get_node_or_null("ContentDB")
	assert(ss != null, "SaveSystem autoload 缺失")
	assert(cdb != null, "ContentDB autoload 缺失")
	assert(cdb.has_method("load_dlc") and cdb.has_method("get_dlc"))
	ss.new_game(0)

	# ── A. DLC 开启：页签 / 派系行 / 任务标题都走 Overlay ──
	ss.data["dlc_enabled"] = DLC_ID
	assert(cdb.load_dlc(), "dlc_enabled=magna_germania 时应启用")
	var inst: Node = await _spawn()
	_has(_label_of(inst, "Tab_royal"), "帝国国教", "DLC 开启时皇家页签应显示帝国国教")
	_has(_label_of(inst, "Tab_golden"), "新教教会", "DLC 开启时黄金页签应显示新教教会")
	_has(_label_of(inst, "FactionHeader"), "帝国国教", "DLC 开启时派系行应显示帝国国教")
	_eq(_title_of(inst, 0), "圣区戒严", "DLC 开启时第 1 条任务标题应为 DLC 文案")
	var game = root.get_node("GameState")
	var context: Dictionary = game.build_battle_context("quest", {"qid": "royal_01"})
	_has(context.label, _title_of(inst, 0), "战斗与列表应展示同一个 DLC 标题")
	_has(_tooltip_of(inst, 0), "帝国国教", "DLC 开启时任务卡 tooltip 应带派系标签")
	var idata = inst.get("_data")
	assert(idata is Dictionary, "任务场景应暴露 _data")
	assert(bool((idata as Dictionary).get("_dlc_quests_applied", false)), "任务场景数据应已合并 Overlay")
	_eq(str(int((idata as Dictionary).get("_dlc_quests_count", -1))), "87", "场景合并条数")
	inst.queue_free()
	await create_timer(0.15).timeout

	# ── B. DLC 关闭：页签 / 派系行 / 标题回到原版 ──
	ss.data["dlc_enabled"] = ""
	assert(not cdb.load_dlc(), "dlc_enabled 为空时不应启用")
	inst = await _spawn()
	_eq(_label_of(inst, "Tab_royal"), "皇家卫队", "关闭后显示基础派系中文名")
	_has(_label_of(inst, "FactionHeader"), "皇家卫队", "关闭后显示基础派系声望")
	_has(_label_of(inst, "FactionHeader"), "150 点升至友好", "中立时显示下一档门槛")
	_eq(_title_of(inst, 0), "巡守边境", "关闭后显示基础任务中文标题")
	_has(_tooltip_of(inst, 0), "巡逻队", "关闭后显示基础任务中文描述")
	assert(not _tooltip_of(inst, 0).contains("帝国国教"), "DLC 关闭时 tooltip 不应出现 DLC 派系标签")
	var idata2 = inst.get("_data")
	assert(idata2 is Dictionary, "任务场景应暴露 _data")
	assert(not (idata2 as Dictionary).has("_dlc_quests_applied"), "DLC 关闭时不应合并 Overlay")
	inst._on_tab("blade")
	await process_frame
	var row = inst._list_box.get_child(2)
	assert(row.find_child("AcceptButton", true, false).disabled)
	inst._on_accept("blade_03")
	assert(not inst._state.active.has("blade_03"))
	inst._on_tab("golden")
	await process_frame
	row = inst._list_box.get_child(2)
	assert(not row.find_child("AcceptButton", true, false).disabled)
	_has(_label_of(row, "EnemyPlan"), "敌军 1 人", "低难度缺编成任务显示校验后人数")
	inst._on_accept("golden_03")
	assert(inst._state.active.has("golden_03"))
	inst._on_battle("golden_03")
	assert(game.battle_context.is_empty(), "未到期不可出战")
	inst.queue_free()
	await create_timer(0.15).timeout

	print("[TEST] dlc_quests ALL PASS")
	quit()


func _spawn() -> Node:
	var packed = load("res://scenes/quest.tscn")
	assert(packed != null, "quest.tscn 加载失败")
	var inst = packed.instantiate()
	root.add_child(inst)
	await create_timer(0.35).timeout
	return inst


func _label_of(inst: Node, node_name: String) -> String:
	var n = inst.find_child(node_name, true, false)
	return String(n.text) if n != null else "<missing %s>" % node_name


## 第 index 条任务卡的标题（_make_row 里标题 Label 名为 Title，卡片名为 QuestRow<index>）
func _title_of(inst: Node, index: int) -> String:
	var row = inst.find_child("QuestRow%d" % index, true, false)
	if row == null:
		return "<missing QuestRow%d>" % index
	var t = (row as Node).find_child("Title", true, false)
	return String((t as Label).text) if t != null else "<missing Title>"


func _tooltip_of(inst: Node, index: int) -> String:
	var row = inst.find_child("QuestRow%d" % index, true, false)
	if row == null:
		return ""
	var t = (row as Node).find_child("Title", true, false)
	return String((t as Label).tooltip_text) if t != null else ""


func _visible_keys(d: Dictionary) -> Array:
	var out: Array = []
	for k in d.keys():
		if not String(k).begins_with("_"):
			out.append(String(k))
	return out


func _eq(got: String, want: String, what: String) -> void:
	assert(got == want, "%s：期望 %s，实际 %s" % [what, want, got])


func _has(got: String, want: String, what: String) -> void:
	assert(got.contains(want), "%s：期望含 %s，实际 %s" % [what, want, got])
