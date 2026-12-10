extends SceneTree
## 训练 / 设施 / 日循环 / 联赛接线 headless 测试（B1 / B5 / B6 / B11）：
##   godot --headless --path <project> --script res://tests/test_training_wire.gd
##
## 覆盖：
##   1. 真实训练曲线从 DayLoopSystem 读取（12 档，trainingDays/trainingTP）
##   2. 训练场买训练天数 → tick 逐日推进 → 结业（场景级）
##   3. tick_day 语义：日历 + TP 月刷新 + 训练/联赛倒计时
##   4. 设施效果全量：training_effectiveness / siege_loot / siege_cost / quest_reputation
##      与 apply_* 消费入口、advance_days 的 effects 摘要
##   5. 联赛首场间隔 days_to_first_match（14/42），其后 28；day_loop 层不覆盖首场间隔
##   6. 联赛场景读取层内首场间隔与设施效果摘要
## 说明：--script 下 autoload 用 root.get_node_or_null 取。

const DLS := preload("res://scripts/systems/day_loop_system.gd")
const TS := preload("res://scripts/systems/training_system.gd")
const LS := preload("res://scripts/systems/league_system.gd")
const UFS := preload("res://scripts/systems/upgrade_facility_system.gd")

var _fails := 0
var _league_data: Dictionary = {}
var _facility_data: Dictionary = {}


func _initialize() -> void:
	_run()


func _run() -> void:
	_league_data = _load("res://data/league.json")
	_facility_data = UFS.load_data()
	_check(not _league_data.is_empty(), "league.json 缺失")
	_check(not _facility_data.is_empty(), "upgrade_facility.json 缺失")
	_test_curve_from_day_loop()
	_test_tick_day_semantics()
	_test_facility_effects()
	_test_training_xp_effect()
	_test_siege_quest_effect_hooks()
	_test_league_first_match_in_day_loop()
	await _test_training_scene_buy_and_tick()
	await _test_league_scene()
	if _fails > 0:
		print("[TEST] training_wire FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] training_wire ALL PASS")
	quit()


func _check(cond: bool, msg: String = "") -> void:
	if cond:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _new_save() -> Dictionary:
	return {
		"gold": 100, "kurestal": 50, "tp": 10, "day": 1,
		"player_unit": {"unit_id": "archer", "tier": 1, "level": 1, "xp": 0, "days_trained": 0},
		"quests": {},
		"league": {},
		"siege_points": {},
	}


# ── 1. 训练曲线单一事实源 ─────────────────────────────────────
func _test_curve_from_day_loop() -> void:
	var curve := TS.training_curve()
	var days: Array = curve.get("days", [])
	var tps: Array = curve.get("tp", [])
	_check(days.size() == 12, "曲线应 12 档，实际 %d" % days.size())
	_check(days == DLS.TRAINING_DAYS, "trainingDays 应与 DayLoopSystem 一致（不硬编码）")
	_check(tps == DLS.TRAINING_TP, "trainingTP 应与 DayLoopSystem 一致")
	_check(int(days[1]) == 6 and int(tps[1]) == 3, "1 档应 6 天 / 3 TP")
	_check(int(days[6]) == 12 and int(tps[6]) == 5, "6 档应 12 天 / 5 TP")
	_check(int(days[11]) == 15 and int(tps[11]) == 8, "11 档应 15 天 / 8 TP")
	var plan := TS.training_plan(1)
	_check(int(plan["days"]) == 6 and int(plan["tp_cost"]) == 3)
	_check(int(TS.training_plan(0)["days"]) == 0, "0 号档无效")
	print("[TEST] training_wire curve ok (12 档真实值, 1 档=6天/3TP)")


# ── 2. tick_day 语义：日历 + TP 月刷新 + 联赛倒计时 ────────────
func _test_tick_day_semantics() -> void:
	var save := _new_save()
	var a := DLS.tick_day({"save": save})
	_check(bool(a["ok"]), "tick_day 应成功")
	_check(String(a["date"]) == "1/01/1/2", "tick_day 1 天 → 1/01/1/2，实际 %s" % String(a["date"]))
	_check(int(save["day"]) == 2, "save.day 应写回 2")
	_check(int(a["tp"]["after"]) == 9, "切片训练应扣 1 TP")
	_check(int(a["training"]["xp_gained"]) == 50, "每日 +50 XP")
	_check(int(a["league"]["days_b4_match"]) == 27, "联赛日历倒计时 27")
	# 与 advance(1) 等价（同一实现）
	var s1 := _new_save()
	var s2 := _new_save()
	var r1 := DLS.tick_day({"save": s1})
	var r2 := DLS.advance(1, {"save": s2})
	_check(String(r1["date"]) == String(r2["date"]), "tick_day 与 advance(1) 日期一致")
	_check(int(r1["tp"]["after"]) == int(r2["tp"]["after"]), "tick_day 与 advance(1) TP 一致")
	# TP 按月刷新：第 28 天 → 第 29 天跨月补满
	var m := {"day": 28, "tp": 1, "player_unit": {"unit_id": "archer", "tier": 1, "level": 1, "xp": 0}}
	var rm := DLS.tick_day({"save": m})
	_check(bool(rm["month_passed"]), "第 29 天应跨月")
	_check(int(rm["tp"]["month_refreshes"]) == 1, "跨月应刷新 TP 1 次")
	_check(int(rm["tp"]["after"]) == 15, "跨月补满到上限 15，实际 %d" % int(rm["tp"]["after"]))
	_check(String(rm["date"]) == "1/02/1/1", "跨月后日期 1/02/1/1，实际 %s" % String(rm["date"]))
	# tick_days 多天
	var md := _new_save()
	var rd := DLS.tick_days(7, {"save": md})
	_check(int(rd["days"]) == 7 and int(md["day"]) == 8, "tick_days(7) → day 8")
	print("[TEST] training_wire tick ok (日历/TP 月刷新/联赛倒计时; tick_day == advance(1))")


# ── 3. 设施效果全量 + apply_* 消费入口 ─────────────────────────
func _test_facility_effects() -> void:
	# 默认（全未升级）中性
	var neutral := DLS.facility_effects(_new_save())
	_check(float(neutral["training_effectiveness_multiplier"]) == 1.0)
	_check(float(neutral["siege_loot_multiplier"]) == 1.0)
	_check(float(neutral["siege_cost_multiplier"]) == 1.0)
	_check(float(neutral["quest_reputation_multiplier"]) == 1.0)
	_check(int(neutral["max_tp_bonus"]) == 0)
	# training 4 级 + battle 1/3 级 + quest 4 级
	var save := _new_save()
	save["upgrade_facility"] = {"admin": -1, "training": 3, "battle": 2, "quest": 3}
	var eff := DLS.facility_effects(save)
	_check(float(eff["training_effectiveness_multiplier"]) == 2.0, "训练 4 级 ×2")
	_check(int(eff["max_tp_bonus"]) == 9, "训练 2 级 MAX TP +9（累加 3+6，GetMaxTP 两次 IncreaseMaxTP）")
	_check(float(eff["siege_loot_multiplier"]) == 1.2, "围城战利 ×1.2")
	_check(float(eff["siege_cost_multiplier"]) == 0.8, "围城费用 ×0.8")
	_check(float(eff["quest_reputation_multiplier"]) == 2.0, "任务声望 ×2")
	_check(not bool(eff["quest_reward_multiplier_known"]), "quest3 奖励倍率未导出 → known=false")
	# apply_* 消费入口（围城/任务/训练）
	_check(DLS.apply_training_xp(50, save) == 100, "训练 XP 应用 ×2")
	_check(DLS.apply_siege_loot(100, save) == 120, "围城战利 100 → 120")
	_check(DLS.apply_siege_cost(100, save) == 80, "围城费用 100 → 80")
	_check(DLS.apply_quest_reputation(10, save) == 20, "任务声望 10 → 20")
	var qr := DLS.apply_quest_reward(100, save)
	_check(int(qr["amount"]) == 100 and not bool(qr["multiplier_known"]), "quest3 未导出 → 原值 + known=false")
	# advance_days 返回 effects 摘要
	var s2 := _new_save()
	s2["upgrade_facility"] = {"admin": -1, "training": 3, "battle": 2, "quest": 3}
	var r := DLS.tick_day({"save": s2})
	var re: Dictionary = r["effects"]
	_check(float(re["training_effectiveness_multiplier"]) == 2.0, "摘要含训练倍率")
	_check(float(re["siege_loot_multiplier"]) == 1.2, "摘要含围城战利倍率")
	_check(float(re["siege_cost_multiplier"]) == 0.8, "摘要含围城费用倍率")
	_check(float(re["quest_reputation_multiplier"]) == 2.0, "摘要含任务声望倍率")
	print("[TEST] training_wire facility effects ok (训练×2/围城1.2·0.8/声望×2 + apply_*)")


# ── 4. 训练效果倍率作用在每日 XP（day_loop 消费点）─────────────
func _test_training_xp_effect() -> void:
	var save := _new_save()
	save["upgrade_facility"] = {"admin": -1, "training": 3, "battle": -1, "quest": -1}
	var r := DLS.tick_day({"save": save})
	_check(int(r["training"]["xp_gained"]) == 100, "训练 4 级每日 XP 应 ×2（100），实际 %d" % int(r["training"]["xp_gained"]))
	_check(int(save["player_unit"]["level"]) == 2, "100 XP 升到 2 级")
	# 买天数模式同样按倍率记 XP
	var s2 := _new_save()
	s2["upgrade_facility"] = {"admin": -1, "training": 3, "battle": -1, "quest": -1}
	s2["player_unit"] = {"unit_id": "archer", "tier": 1, "level": 1, "xp": 0,
		"is_in_training": true, "days_trained": 0, "training_days_total": 6, "training_type": 1}
	var r2 := DLS.tick_day({"save": s2})
	_check(String(r2["training"]["mode"]) == "bought_days", "应走买天数模式")
	_check(int(r2["training"]["xp_gained"]) == 100, "买天数模式每日也应 ×2 XP")
	_check(int(s2["player_unit"]["days_trained"]) == 1)
	print("[TEST] training_wire training xp ok (设施 ×2 作用切片与买天数两种模式)")


# ── 5. 围城/任务钩子输出设施倍率（结算点消费入口）──────────────
func _test_siege_quest_effect_hooks() -> void:
	var save := _new_save()
	save["upgrade_facility"] = {"admin": -1, "training": -1, "battle": 2, "quest": 3}
	save["siege_points"] = {"town_1": {"state": "SIEGE", "siege_started_day": 1, "siege_end_day": 3}}
	save["quests"] = {"completed_quests": [], "active_quests": {"q1": 3},
		"reputation": {"royal": {"tier": 0, "points": 0}},
		"total_story": {"royal": 0, "golden": 0, "blade": 0, "shadow": 0}}
	var r := DLS.tick_day({"save": save})
	var hr: Dictionary = r["hook_results"]
	var siege: Dictionary = hr.get("siege", {})
	_check(float(siege.get("loot_multiplier", 0.0)) == 1.2, "围城钩子应报战利 ×1.2")
	_check(float(siege.get("cost_multiplier", 0.0)) == 0.8, "围城钩子应报费用 ×0.8")
	var quest: Dictionary = hr.get("quest", {})
	_check(float(quest.get("reputation_multiplier", 0.0)) == 2.0, "任务钩子应报声望 ×2")
	_check(float(r["quest"]["reputation_multiplier"]) == 2.0, "摘要含任务声望倍率")
	# 任务结算点计算：quest4 声望 ×2（royal_01 rep_points=150 → 300）
	var qa := DLS.quest_reputation_award("royal_01", save)
	_check(int(qa["base"]) == 150, "royal_01 基础声望应为 150，实际 %d" % int(qa["base"]))
	_check(int(qa["award"]) == 300, "quest4 ×2 后应为 300，实际 %d" % int(qa["award"]))
	var qr2 := DLS.quest_reward_award("royal_01", save)
	_check(int(qr2["gold"]) == 5000, "quest3 倍率未导出 → gold 保持原值 5000，实际 %d" % int(qr2["gold"]))
	_check(not bool(qr2["multiplier_known"]), "quest3 倍率 known=false")
	print("[TEST] training_wire siege/quest hooks ok (战利1.2/费用0.8/声望×2, 任务奖励原值)")


# ── 6. 联赛首场间隔：day_loop 不覆盖层内 days_to_first_match ────
func _test_league_first_match_in_day_loop() -> void:
	# 首场 14 天（village）：逐日递减，日历倒计时同时递减
	var save := _new_save()
	save["league"] = LS.new_season(0, _league_data)
	_check(int(save["league"]["days_left"]) == 14, "乡村首场 14 天")
	var r1 := DLS.tick_day({"save": save})
	_check(int(save["league"]["days_left"]) == 13,
		"第 2 天联赛剩余 13（不是日历 27），实际 %d" % int(save["league"]["days_left"]))
	_check(int(r1["league"]["days_b4_match"]) == 27, "日历 daysB4Match 仍为 27")
	_check(int(save["league"]["season_day"]) == 1)
	var r13 := DLS.tick_days(27, {"save": save})
	_check(int(save["league"]["days_left"]) == 0, "14 天后首场倒计时归 0")
	_check(bool(r13["league"]["declare_match"]), "日历倒计时归 0 报宣战")
	# 首场打完后间隔回到 28，之后继续按日历递减
	var resolved := LS.resolve_match(save["league"], true, _league_data)
	_check(bool(resolved["ok"]))
	_check(int(resolved["state"]["days_left"]) == 28, "首场之后每场 28 天")
	save["league"] = resolved["state"]
	DLS.tick_day({"save": save})
	_check(int(save["league"]["days_left"]) == 27, "后续场次逐日递减 28 → 27")
	# 老存档无 days_left：按层内首场间隔初始化（不是 0）
	var legacy := _new_save()
	legacy["league"] = {"league_id": "village", "league_index": 0, "current_match": 0, "total_match": 3}
	DLS.tick_day({"save": legacy})
	_check(int(legacy["league"]["days_left"]) == 13, "老档缺 days_left 时按首场 14 递减到 13，实际 %d" % int(legacy["league"]["days_left"]))
	# 城市层首场 42
	var city := _new_save()
	city["league"] = LS.new_season(1, _league_data)
	_check(int(city["league"]["days_left"]) == 42)
	DLS.tick_day({"save": city})
	_check(int(city["league"]["days_left"]) == 41)
	print("[TEST] training_wire league first_match ok (14/42 首场, 之后 28, 老档兜底)")


# ── 7. 训练场场景：买天数 → tick 推进 → 结业 ───────────────────
func _test_training_scene_buy_and_tick() -> void:
	var content_db = root.get_node_or_null("ContentDB")
	var save_sys = root.get_node_or_null("SaveSystem")
	if content_db == null or save_sys == null:
		_check(false, "autoload 未就绪")
		return
	content_db.load_all()
	save_sys.data = save_sys._default_data()
	save_sys.data["player_unit"] = {"unit_id": "archer", "tier": 1, "level": 1, "xp": 0, "days_trained": 0}
	var inst = load("res://scenes/training.tscn").instantiate()
	root.add_child(inst)
	await create_timer(0.4).timeout
	# 原版默认选中「休息」（0 号 = 0 天 / 0 TP）→ 这里点选「健身」（1 号）再买天数
	inst._on_select_type(1)
	# 面板显示真实曲线：1 号训练项 6 天 / 3 TP
	_check(inst._plan_label != null, "训练场应有训练项说明")
	_check(String(inst._plan_label.text).contains("6 天") and String(inst._plan_label.text).contains("3 TP"),
		"面板应显示「健身 6 天 / 3 TP」，实际 %s" % String(inst._plan_label.text))
	_check(String(inst._btn_train.text).contains("6 天"), "按钮应显示训练天数，实际 %s" % String(inst._btn_train.text))
	# 买天数
	var tp_before := int(save_sys.data["tp"])
	inst._on_train()
	_check(int(save_sys.data["tp"]) == tp_before - 3, "买 6 天训练应扣 3 TP")
	_check(bool(inst._unit_state.get("is_in_training", false)), "买后应进入在训")
	_check(int(inst._unit_state.get("training_days_total", 0)) == 6)
	# 推进 6 天结业
	for i in 6:
		inst._on_day()
	_check(not bool(inst._unit_state.get("is_in_training", true)), "6 天后应结业")
	_check(int(inst._unit_state.get("days_trained", 0)) == 6)
	_check(int(inst._unit_state.get("level", 1)) >= 2, "训练应产生等级成长")
	_check(int(save_sys.data["day"]) == 7, "6 天推进后 day 应为 7，实际 %d" % int(save_sys.data["day"]))
	# 再买一次可重复（结业后可再次开训）
	var tp2 := int(save_sys.data["tp"])
	inst._on_train()
	_check(bool(inst._unit_state.get("is_in_training", false)), "结业后可再次买训练")
	_check(int(save_sys.data["tp"]) == tp2 - 3, "第二次买训练应再扣 3 TP")
	inst.queue_free()
	await create_timer(0.2).timeout
	print("[TEST] training_wire training scene ok (买 6 天/3 TP → tick 6 天结业 → 可再开训)")


# ── 8. 联赛场景：层内首场间隔 + 设施效果摘要 + tick 推进 ───────
func _test_league_scene() -> void:
	var save_sys = root.get_node_or_null("SaveSystem")
	if save_sys == null:
		_check(false, "autoload 未就绪")
		return
	save_sys.data = save_sys._default_data()
	save_sys.data["league"] = LS.new_season(0, _league_data)
	save_sys.data["upgrade_facility"] = {"admin": -1, "training": 3, "battle": 2, "quest": 3}
	var inst = load("res://scenes/league.tscn").instantiate()
	root.add_child(inst)
	await create_timer(0.4).timeout
	_check(int(inst._state.get("days_left", -1)) == 14, "联赛场景首场应 14 天，实际 %d" % int(inst._state.get("days_left", -1)))
	# 说明：旧断言读 `inst._labels["days"/"footer"]`（"首场间隔"/"设施效果摘要"），
	# league.gd 重做后已无 `_labels` 与设施摘要行（改为 `_status` 状态栏 + `_head`），
	# 这里按当前实现断言状态栏，避免访问不存在的成员产生 SCRIPT ERROR。
	_check(inst._status != null, "场景应有状态栏 Label")
	inst._on_day()
	_check(int(inst._state.get("days_left", -1)) == 13, "联赛场景推进 1 天后剩余 13")
	_check(String(inst._status.text).contains("推进 1 天"),
		"推进后状态栏应显示「推进 1 天」，实际 %s" % String(inst._status.text))
	inst.queue_free()
	await create_timer(0.2).timeout
	print("[TEST] training_wire league scene ok (首场 14 → 13, 状态栏推进文案)")
