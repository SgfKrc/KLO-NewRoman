extends SceneTree
## 内容接线（P1 还原度）headless 测试：
##   godot --headless --path <project> --script res://tests/test_content_wire.gd
##
## 覆盖 4 项 P1 修复：
##   1. 招募 unique 投放（AddUniqueCharacter 语义：按地点、开关驱动、每次最多 1 个、一次性、金色标记）
##   2. 任务标题/描述（stringliteral 映射；缺失显示「文本未导出」而不是 qid）
##   3. 成就自动触发（on_event → AddAchievementCount 语义：count / threshold / match）
##   4. 围城门槛（TklEvent.EventState + 费用；删掉自造的 total_stats×0.8 启发式）
## 末尾对 4 个场景做实例化冒烟（与 test_training_scene 同一手法）。

const RecruitmentSystem := preload("res://scripts/systems/recruitment_system.gd")
const QuestSystem := preload("res://scripts/systems/quest_system.gd")
const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")
const SiegeSystem := preload("res://scripts/systems/siege_system.gd")

var _fails := 0


func _check(cond: bool, msg: String = "") -> void:
	if cond:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _initialize() -> void:
	_test_unique_data()
	_test_unique_placement()
	_test_unique_one_shot()
	_test_unique_chance()
	_test_quest_text()
	_test_achievement_triggers()
	_test_achievement_events()
	_test_siege_gate()
	_test_siege_monthly_open()
	if _fails > 0:
		print("[TEST] content_wire FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] content_wire ALL PASS")
	_smoke_scenes()


# ────────────────────────────── 1. 招募 unique ──────────────────────────────

func _test_unique_data() -> void:
	var d := _load("res://data/recruitment.json")
	var list: Array = (d.get("unique_units", {}) as Dictionary).get("list", [])
	_check(list.size() == 13, "13 个 unique* 字段，实际 %d" % list.size())
	# 按地点分组：urban 1 / forest 4 / mountain 3 / city 5（与原版字段归属一致）
	var by_place := {}
	var mapped := 0
	for u: Dictionary in list:
		var p := String(u.get("place", ""))
		by_place[p] = int(by_place.get(p, 0)) + 1
		if u.get("unit_id") != null:
			mapped += 1
		_check(int(u.get("rarity", -1)) == 3, "%s 应是 RarityEnum.Unique=3" % String(u.get("field", "")))
		_check(u.get("activation_days") == null, "%s activation_days 未导出应为 null" % String(u.get("field", "")))
	_check(int(by_place.get("urban", 0)) == 1, "乡镇 1 个 unique")
	_check(int(by_place.get("forest", 0)) == 4, "森林 4 个 unique")
	_check(int(by_place.get("mountain", 0)) == 3, "山地 3 个 unique")
	_check(int(by_place.get("city", 0)) == 5, "城市 5 个 unique")
	_check(mapped == 11, "11/13 能落到 units.json 命名实例，实际 %d" % mapped)
	# 机制说明必须带反汇编出处与 todo
	var mech: Dictionary = d["unique_units"].get("mechanism", {})
	_check(String(mech.get("_confidence", "")).contains("high"), "机制应标 high（反汇编）")
	_check(String(mech.get("_confidence", "")).contains("todo"), "未导出项应标 todo")
	_check(mech.get("event_duration_day") == null, "eventDurationDay 未导出 → null")
	_check(int(mech.get("max_per_search", 0)) == 1, "每次搜索最多 1 个 unique")
	# 每个地点都登记了 unique_fields（供界面显示）
	for p: Dictionary in d.get("places", []):
		_check((p.get("unique_fields", []) as Array).size() > 0, "%s 应登记 unique 字段" % String(p.get("id", "")))
	print("[TEST] content_wire unique_data ok (13 个 / 11 可映射 / %s)" % str(by_place))


func _test_unique_placement() -> void:
	# 开关全 false（原版 cctor 初始化）→ 不投放
	var plain := RecruitmentSystem.generate_candidates("city", _rng(7))
	_check(plain.size() == 5, "城市默认 5 个候选，实际 %d" % plain.size())
	for c: Dictionary in plain:
		_check(c.get("unique") == null, "未激活时不应投放 unique")
	# 激活 1 个 → 投放，且放在 slot 0，普通候选少 1 个（n-u）
	var st: Dictionary = RecruitmentSystem.activate_unique(RecruitmentSystem.new_state(), "unique_irvine")["state"]
	var with_uniq := RecruitmentSystem.generate_candidates("city", _rng(7), -1, -1, -1,
		{"unique_enabled": RecruitmentSystem.unique_enabled_of(st)})
	_check(with_uniq.size() == 5, "投放 unique 后总数仍为 5（1 unique + 4 普通），实际 %d" % with_uniq.size())
	_check(with_uniq[0].get("unique") != null, "unique 应在 slot 0（原版先 AddUniqueCharacter 再抽普通）")
	var uq: Dictionary = with_uniq[0]["unique"]
	_check(String(uq.get("unit_id", "")) == "unique_irvine", "投放的应是 unique_irvine")
	_check(String(uq.get("display", "")) == "Irvine the Ranger")
	_check(bool(uq.get("gold_marked", false)), "unique 候选应带金色标记")
	_check(int(with_uniq[0].get("rarity", -1)) == 3, "unique 候选 rarity=3")
	_check(not bool(with_uniq[0].get("rarity_assumed", true)), "unique 的稀有度不是假设值")
	# 地点不匹配 → 不投放（forest 的 unique 不会出现在 city）
	var st_f: Dictionary = RecruitmentSystem.activate_unique(RecruitmentSystem.new_state(), "unique_quinsforth")["state"]
	var city_c := RecruitmentSystem.generate_candidates("city", _rng(7), -1, -1, -1,
		{"unique_enabled": RecruitmentSystem.unique_enabled_of(st_f)})
	_check(city_c[0].get("unique") == null, "forest 的 unique 不应出现在 city 的候选里")
	# 同地点多个激活 → 只投第一个（原版顺序检查，命中即止）
	var st2 := RecruitmentSystem.new_state()
	st2 = RecruitmentSystem.activate_unique(st2, "unique_quinsforth")["state"]
	st2 = RecruitmentSystem.activate_unique(st2, "unique_tybolt")["state"]
	var forest := RecruitmentSystem.generate_candidates("forest", _rng(3), -1, -1, -1,
		{"unique_enabled": RecruitmentSystem.unique_enabled_of(st2)})
	var n_uniq := 0
	for c: Dictionary in forest:
		if c.get("unique") != null:
			n_uniq += 1
	_check(n_uniq == 1, "一次搜索最多 1 个 unique，实际 %d" % n_uniq)
	_check(String((forest[0]["unique"] as Dictionary).get("unit_id", "")) == "unique_quinsforth",
		"应投第一个激活的（字段顺序 uniqueLancerForest 在前）")
	print("[TEST] content_wire unique_placement ok (city 5 = 1 unique + 4 普通)")


func _test_unique_one_shot() -> void:
	# 招募后：unique 进 owned、从 enabled 移除、下次不再投放
	var st: Dictionary = RecruitmentSystem.activate_unique(RecruitmentSystem.new_state(), "unique_irvine")["state"]
	var opts := {"unique_enabled": RecruitmentSystem.unique_enabled_of(st)}
	var cands := RecruitmentSystem.generate_candidates("city", _rng(11), -1, -1, -1, opts)
	_check(cands[0].get("unique") != null)
	var s2 := st.duplicate(true)
	s2["candidates"] = cands
	s2["unique_found"] = true
	var rec := RecruitmentSystem.recruit(s2, 0, 0, 0, _rng(5), 999999)
	_check(bool(rec["ok"]), "招募 unique 应成功（reason=%s）" % String(rec.get("reason", "")))
	var after: Dictionary = rec["state"]
	_check(Array(after.get("unique_owned", [])).has("unique_irvine"), "招募后应记入 unique_owned")
	_check(not Array(after.get("unique_enabled", [])).has("unique_irvine"), "招募后应关闭开关（DisableRecruitedUniCha）")
	_check(rec["unit"].get("unique") != null, "招募记录应保留 unique 信息")
	_check(not bool(after.get("unique_found", true)), "取走 unique 后 unique_found 应清零")
	# 再搜索：已拥有的不再投放
	var again := RecruitmentSystem.generate_candidates("city", _rng(11), -1, -1, -1,
		{"unique_enabled": ["unique_irvine"], "unique_owned": Array(after["unique_owned"])})
	for c: Dictionary in again:
		_check(c.get("unique") == null, "已拥有的 unique 不应再投放")
	print("[TEST] content_wire unique_one_shot ok (招募后一次性关闭)")


func _test_unique_chance() -> void:
	# EventLancerSpearmanChecking：Random.Range(0,100) <= 5 → 5%
	var st: Dictionary = RecruitmentSystem.activate_unique(RecruitmentSystem.new_state(), "unique_quinsforth")["state"]
	var hits := 0
	var trials := 400
	for i in trials:
		var c := RecruitmentSystem.generate_candidates("forest", _rng(i), -1, -1, -1,
			{"unique_enabled": RecruitmentSystem.unique_enabled_of(st), "unique_chance": 0.05})
		if c[0].get("unique") != null:
			hits += 1
	# 期望 20/400；给宽区间避免种子偶然
	_check(hits > 4 and hits < 60, "5%% 概率门应落在合理区间，实际 %d/%d" % [hits, trials])
	# chance=1.0 → 必出
	var sure := RecruitmentSystem.generate_candidates("forest", _rng(0), -1, -1, -1,
		{"unique_enabled": RecruitmentSystem.unique_enabled_of(st)})
	_check(sure[0].get("unique") != null, "chance 缺省 1.0 → 必出")
	print("[TEST] content_wire unique_chance ok (5%% 门命中 %d/%d)" % [hits, trials])


# ────────────────────────────── 2. 任务文本 ──────────────────────────────

func _test_quest_text() -> void:
	var d := _load("res://data/quests.json")
	var qs: Dictionary = d.get("quests", {})
	_check(qs.size() == 87, "87 条任务，实际 %d" % qs.size())
	var with_title := 0
	var missing: Array = []
	for qid: String in qs.keys():
		var q: Dictionary = qs[qid]
		if q.get("title") != null:
			with_title += 1
		else:
			missing.append(qid)
		# 关键：界面不能拿 qid 当标题
		var t := QuestSystem.quest_title(q)
		_check(t != qid, "%s 的标题不能是 id 本身" % qid)
		if q.get("title") == null:
			_check(t == QuestSystem.TEXT_MISSING, "%s 缺文本应显示「%s」" % [qid, QuestSystem.TEXT_MISSING])
		else:
			_check(not t.is_empty(), "%s 有标题时不能为空" % qid)
	_check(with_title >= 85, "至少 85/87 有标题，实际 %d" % with_title)
	_check(missing.size() <= 3, "缺失任务应 ≤3 个，实际 %s" % str(missing))
	# 映射方法与证据必须写进数据
	var tm: Dictionary = d.get("quest_text_map", {})
	_check(String(tm.get("_confidence", "")).contains("medium"), "文本映射应标 medium（段→阵营 high / 段内顺序 medium）")
	_check((tm.get("_evidence", []) as Array).size() >= 3, "应记录 ≥3 条映射证据")
	# 代表任务逐字核对（SWF 54141.txt 的 4 个代表任务名）
	_check(QuestSystem.quest_title(qs["blade_01"]) == "Glory Of The Blades", "blade_01 标题")
	_check(QuestSystem.quest_title(qs["golden_13"]) == "The Larcenist", "golden_13 应是 The Larcenist")
	_check(QuestSystem.quest_title(qs["royal_06"]) == "One Step Too Late", "royal_06 应是 One Step Too Late")
	_check(QuestSystem.quest_title(qs["royal_01"]) == "Secure The Perimeter", "royal_01 标题")
	_check(QuestSystem.quest_title(qs["shadow_01"]) == "Alice's Maze", "shadow_01 标题")
	# 缺文本的任务：标题 null 但描述在（blade_14）；或描述缺失（shadow_12）
	_check(qs["blade_14"]["title"] == null and qs["blade_14"]["description"] != null,
		"blade_14 缺标题但有描述（metadata 里标题缺失）")
	_check(qs["shadow_12"]["title"] != null and qs["shadow_12"]["description"] == null,
		"shadow_12 有标题但缺描述")
	# 描述与标题成对（同一任务的描述必须比标题长）
	var q1: Dictionary = qs["blade_01"]
	_check(QuestSystem.quest_description(q1).length() > QuestSystem.quest_title(q1).length(),
		"描述应比标题长（配对正确性抽样）")
	# short_title 截断不越界
	var short := QuestSystem.short_title(qs["blade_27"], 10)
	_check(short.length() <= 10, "short_title 截断后长度应 ≤10，实际 %d" % short.length())
	print("[TEST] content_wire quest_text ok (%d/87 有标题，缺失 %s)" % [with_title, str(missing)])


# ────────────────────────────── 3. 成就事件 ──────────────────────────────

func _test_achievement_triggers() -> void:
	var d := _load("res://data/achievements.json")
	var ach: Dictionary = d.get("achievements", {})
	_check(ach.size() == 54, "54 条成就")
	var no_trigger: Array = []
	for code: String in ach.keys():
		var t: Dictionary = (ach[code] as Dictionary).get("trigger", {})
		if t.is_empty():
			no_trigger.append(code)
			continue
		_check(String(t.get("event", "")) != "", "%s 应有 event" % code)
		_check(String(t.get("kind", "")) in ["count", "threshold", "match"], "%s kind 非法" % code)
		_check(bool(t.get("inferred", false)), "%s 应标 inferred（原版调用点未导出）" % code)
		if String(t.get("kind", "")) == "match":
			_check(t.get("value") != null, "%s match 型必须有 value" % code)
	_check(no_trigger.is_empty(), "54 条都应有触发规则，缺 %s" % str(no_trigger))
	# 事件目录：已接线的事件必须标 wired
	var ev: Dictionary = d.get("event_hooks", {}).get("_events", {})
	_check(ev.size() >= 10, "事件目录应 ≥10 个，实际 %d" % ev.size())
	for name: String in ["unit_recruited", "unique_recruited", "quest_completed",
			"faction_honoured", "city_captured"]:
		_check(ev.has(name), "事件目录缺 %s" % name)
		_check(bool((ev[name] as Dictionary).get("wired", false)), "%s 应标已接线" % name)
	# 阈值抽查（逐字来自成就描述）
	_check(int(ach["B1"]["trigger"]["threshold"]) == 10, "B1 = 连胜 10")
	_check(int(ach["B4"]["trigger"]["threshold"]) == 30, "B4 = 连胜 30")
	_check(int(ach["C1"]["trigger"]["threshold"]) == 3, "C1 = 占领 3 城")
	_check(int(ach["C3"]["trigger"]["threshold"]) == -1, "C3 = 全部（threshold -1）")
	_check(String(ach["Q6"]["trigger"]["value"]) == "blade", "Q6 = 利刃 Honoured")
	_check(String(ach["R8"]["trigger"]["value"]) == "unique_irvine", "R8 = 招募 Irvine")
	print("[TEST] content_wire achievement_triggers ok (54 条 / %d 个事件)" % ev.size())


func _test_achievement_events() -> void:
	var d := _load("res://data/achievements.json")
	var st := AchievementSystem.new_state(d)
	# count 型：Q1 完成 5 个任务解锁
	var st2 := st
	for i in 5:
		st2 = AchievementSystem.on_event(st2, d, "quest_completed", {"quest_type": "royal"})["state"]
	_check(float(st2["Q1"]["count"]) == 5.0, "Q1 count 应累加到 5，实际 %s" % str(st2["Q1"]["count"]))
	_check(bool(st2["Q1"]["is_achieved"]), "Q1 达到 goal=5 应解锁")
	_check(not bool(st2["Q2"]["is_achieved"]), "Q2 goal=20 不应解锁")
	# threshold 型：连胜 10 解锁 B1，15 再解锁 B2
	var st3 := AchievementSystem.on_event(st, d, "battlethon_win_streak", {"streak": 9})
	_check(not bool(st3["state"]["B1"]["is_achieved"]), "连胜 9 不够 B1")
	st3 = AchievementSystem.on_event(st3["state"], d, "battlethon_win_streak", {"streak": 10})
	_check(bool(st3["state"]["B1"]["is_achieved"]), "连胜 10 解锁 B1")
	_check(Array(st3["unlocked"]).has("B1"), "unlocked 应含 B1")
	_check(not bool(st3["state"]["B2"]["is_achieved"]), "连胜 10 不解锁 B2（要 15）")
	# match 型：招募指定 unique
	var st4 := AchievementSystem.on_event(st, d, "unique_recruited",
		{"unit_id": "unique_irvine", "field": "uniqueRangerCity"})
	_check(bool(st4["state"]["R8"]["is_achieved"]), "招募 Irvine 解锁 R8")
	_check(not bool(st4["state"]["R9"]["is_achieved"]), "招募 Irvine 不应解锁 R9")
	# require 型：联赛夺冠且无败
	var st5 := AchievementSystem.on_event(st, d, "league_won", {"league": "city", "no_loss": false})
	_check(bool(st5["state"]["L2"]["is_achieved"]), "City Clash 夺冠解锁 L2")
	_check(not bool(st5["state"]["L3"]["is_achieved"]), "有败不解锁 L3")
	var st6 := AchievementSystem.on_event(st, d, "league_won", {"league": "city", "no_loss": true})
	_check(bool(st6["state"]["L3"]["is_achieved"]), "无败夺冠解锁 L3")
	# 领地：占领 3 处解锁 C1
	var st7 := AchievementSystem.on_event(st, d, "city_captured", {"total": 2, "all": false})
	_check(not bool(st7["state"]["C1"]["is_achieved"]), "占领 2 处不够 C1")
	st7 = AchievementSystem.on_event(st7["state"], d, "city_captured", {"total": 3, "all": false})
	_check(bool(st7["state"]["C1"]["is_achieved"]), "占领 3 处解锁 C1")
	# all 语义：C3 需要 all=true
	st7 = AchievementSystem.on_event(st7["state"], d, "city_captured", {"total": 14, "all": true})
	_check(bool(st7["state"]["C3"]["is_achieved"]), "全部占领解锁 C3")
	# 已解锁的不再重复加分（One_time）
	var before: float = float(st7["state"]["C1"]["count"])
	var again: Dictionary = AchievementSystem.on_event(st7["state"], d, "city_captured", {"total": 5, "all": false})
	_check(float(again["state"]["C1"]["count"]) == before, "已解锁的 One_time 不再累加")
	# on_events 批量
	var multi := AchievementSystem.on_events(st, d, [
		{"event": "unit_recruited", "ctx": {}},
		{"event": "unique_recruited", "ctx": {"unit_id": "unique_corthello"}},
	])
	_check(Array(multi["unlocked"]).has("R7"), "批量事件应解锁 R7（Corthello）")
	# 存档往返
	var save := {}
	AchievementSystem.save_state(multi["state"], save)
	var back := AchievementSystem.load_state(d, save)
	_check(bool(back["R7"]["is_achieved"]), "存档往返后 R7 仍解锁")
	print("[TEST] content_wire achievement_events ok (count/threshold/match/require/all 全通)")


# ────────────────────────────── 4. 围城门槛 ──────────────────────────────

func _test_siege_gate() -> void:
	var d := _load("res://data/siege.json")
	var gate: Dictionary = d.get("gate", {})
	_check(not gate.is_empty(), "siege.json 应记录 gate（门槛来源）")
	_check(gate.get("stats_gate") == null, "原版没有战力门槛 → stats_gate 必须 null")
	_check(String(gate.get("stats_gate_note", "")).contains("启发式"), "应记录删除的启发式来源")
	_check(String((gate.get("state_gate", {}) as Dictionary).get("source", "")).contains("TklEvent"),
		"状态门槛来源应是 TklEvent.EventState")

	var st: Dictionary = SiegeSystem.new_point_state()
	var closed := SiegeSystem.can_siege("village_01", st, d, 999999)
	_check(not bool(closed["ok"]), "UNAVAILABLE 不能围城")
	_check(String(closed["reason"]) == "not_available")
	_check(closed.get("required_stats") == null, "required_stats 应为 null（不再自造）")
	_check(not closed.has("gate_is_heuristic"), "gate_is_heuristic 应已删除")

	var opened: Dictionary = SiegeSystem.open_monthly_events({"village_01": st}, d, 1)["points"]["village_01"]
	_check(String(opened["state"]) == "AVAILABLE")
	var ok := SiegeSystem.can_siege("village_01", opened, d, 999999)
	_check(bool(ok["ok"]), "AVAILABLE + 够钱应可围城")
	_check(ok.get("required_stats") == null, "可围城时也没有战力门槛")
	_check(int(ok.get("enemy_stats", 0)) > 0, "敌军战力只作展示")
	_check(String(ok.get("gate_source", "")) == "TklEvent.EventState")
	var poor := SiegeSystem.can_siege("village_01", opened, d, 0)
	_check(String(poor["reason"]) == "no_gold", "金币不足应拒绝")
	print("[TEST] content_wire siege_gate ok (TklEvent 状态 + 费用；无战力门槛)")


func _test_siege_monthly_open() -> void:
	var d := _load("res://data/siege.json")
	var pts := {}
	for pid: String in (d.get("siege_points", {}) as Dictionary).keys():
		pts[pid] = SiegeSystem.new_point_state()
	var r := SiegeSystem.open_monthly_events(pts, d, 3, _rng(42))
	_check(Array(r["opened"]).size() == 3, "应开放 3 处，实际 %d" % Array(r["opened"]).size())
	_check(bool(r.get("open_count_missing", false)), "开放数量未导出 → 应显式标记")
	var avail := 0
	for pid: String in (r["points"] as Dictionary).keys():
		if String(r["points"][pid]["state"]) == "AVAILABLE":
			avail += 1
	_check(avail == 3, "状态应被写成 AVAILABLE 的正好 3 处")
	# 不重复开放已 AVAILABLE 的
	var r2 := SiegeSystem.open_monthly_events(r["points"], d, 99, _rng(1))
	_check(Array(r2["opened"]).size() == 11, "剩余 11 处可开放，实际 %d" % Array(r2["opened"]).size())
	print("[TEST] content_wire siege_monthly_open ok (3/14 → 再开 11/11)")


# ────────────────────────────── 场景冒烟 ──────────────────────────────

func _smoke_scenes() -> void:
	var scenes := [
		"res://scenes/recruitment.tscn",
		"res://scenes/quest.tscn",
		"res://scenes/achievement.tscn",
		"res://scenes/siege.tscn",
	]
	for path: String in scenes:
		var packed = load(path)
		if packed == null:
			_check(false, "%s 加载失败" % path)
			continue
		var inst = packed.instantiate()
		root.add_child(inst)
		_check(inst != null, "%s 实例化失败" % path)
		inst.queue_free()
	await process_frame
	if _fails > 0:
		print("[TEST] content_wire scene_smoke FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] content_wire scene_smoke ok (4 个场景实例化通过)")
	quit()


func _rng(seed_value: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	return r
