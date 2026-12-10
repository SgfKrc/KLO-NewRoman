extends SceneTree
## 每日循环纯逻辑 headless 测试：
##   godot --headless --path <project> --script res://tests/test_day_loop.gd

const DLS := preload("res://scripts/systems/day_loop_system.gd")
const UFS := preload("res://scripts/systems/upgrade_facility_system.gd")

var facility_data: Dictionary = {}


func _initialize() -> void:
	facility_data = _load("res://data/upgrade_facility.json")
	assert(not facility_data.is_empty(), "upgrade_facility.json 缺失")
	_test_calendar_basics()
	_test_advance_month()
	_test_days_before_match()
	_test_tp_monthly()
	_test_training_curve()
	_test_training_flow()
	_test_quests_and_events()
	_test_dispatch()
	_test_roundtrip()
	print("[TEST] day_loop ALL PASS")
	quit()


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _test_calendar_basics() -> void:
	var cal := DLS.new_calendar()
	assert(int(cal["year"]) == 1 and int(cal["month"]) == 1 and int(cal["week"]) == 1 and int(cal["day"]) == 1)
	assert(int(cal["current_day"]) == 1, "currentDay 从第 1 天开始（CalendarManager.currentDay）")
	assert(int(cal["days"]) == 28, "days 初值 28（LeagueManager.daysB4Match）")
	assert(int(cal["days_b4_match"]) == 28)
	assert(int(cal["days_in_month"]) == 28, "月长 28 天（4 周 × 7 天）")
	assert(DLS.date_string(cal) == "1/01/1/1")
	assert(DLS.game_speed(0) == 1.5, "gameSpeed 实值 [1.5,1.2,0.9,0.5]")
	assert(DLS.game_speed(3) == 0.5)
	assert(DLS.day_seconds(0, 2.0) == 2.0 / 1.5)
	# 推进 0 天不改变状态
	var zero := DLS.advance(cal, 0)
	assert(not bool(zero["ok"]) and String(zero["reason"]) == "no_days")
	print("[TEST] day_loop calendar ok (28 天/月, gameSpeed 1.5/1.2/0.9/0.5)")


func _test_advance_month() -> void:
	var cal := DLS.new_calendar()
	var r := DLS.advance(cal, 28)
	var c: Dictionary = r["calendar"]
	assert(int(c["current_day"]) == 29, "28 天后 currentDay 应为 29")
	assert(int(c["day"]) == 1 and int(c["week"]) == 1 and int(c["month"]) == 2,
		"28 天应正好推进到第 2 月第 1 周第 1 天，实际 %s" % DLS.date_string(c))
	assert(bool(r["month_passed"]), "跨月事件应出现")
	var months := 0
	for e in r["events"]:
		if String(e["type"]) == "month_passed":
			months += 1
	assert(months == 1, "28 天恰好跨 1 个月")
	# 天数事件数 = 28
	var day_events := 0
	for e in r["events"]:
		if String(e["type"]) == "day_passed":
			day_events += 1
	assert(day_events == 28)
	# 一周
	var w := DLS.advance(cal, 7)
	assert(int(w["calendar"]["week"]) == 2, "7 天后应到第 2 周")
	assert(bool(w["week_passed"]))
	# 跨年：12 个月后
	var y := DLS.advance(cal, 28 * 12)
	assert(int(y["calendar"]["year"]) == 2, "336 天后应进入第 2 年")
	print("[TEST] day_loop advance ok (28 天 = 1 月; 7 天 = 1 周; 336 天 = 1 年)")


func _test_days_before_match() -> void:
	var cal := DLS.new_calendar()
	assert(DLS.days_before_match(cal) == 28, "第 1 天剩余 28 天")
	assert(DLS.days_before_match(DLS.advance(cal, 1)["calendar"]) == 27)
	var lg := DLS.tick_league(DLS.advance(cal, 27)["calendar"])
	assert(int(lg["days_b4_match"]) == 1)
	assert(not bool(lg["declare_match"]), "剩 1 天不应宣战")
	var lg2 := DLS.tick_league(DLS.advance(cal, 28)["calendar"])
	assert(int(lg2["days_b4_match"]) == 0)
	assert(bool(lg2["declare_match"]), "第 29 天应到宣战点")
	var lg3 := DLS.tick_league(DLS.advance(cal, 40)["calendar"])
	assert(int(lg3["days_b4_match"]) == 0, "超出后夹到 0，不出现负数")
	# days 倒计时也递减
	var c: Dictionary = DLS.advance(cal, 10)["calendar"]
	assert(int(c["days"]) == 18, "days 应从 28 递减到 18，实际 %d" % int(c["days"]))
	print("[TEST] day_loop league_days ok (28 → 0 夹取, day29 宣战)")


func _test_tp_monthly() -> void:
	# 非跨月不恢复
	var same := DLS.refresh_tp_monthly(5, 15, false)
	assert(not bool(same["changed"]))
	assert(int(same["tp"]) == 5)
	# 跨月补满（原版 "refreshed monthly"）
	var m := DLS.refresh_tp_monthly(5, 15, true)
	assert(bool(m["changed"]))
	assert(int(m["tp"]) == 15)
	assert(int(m["restored"]) == 10)
	# 已满不产生变化
	var full := DLS.refresh_tp_monthly(15, 15, true)
	assert(not bool(full["changed"]))
	# tick() 里带 TP 的整合
	var cal := DLS.new_calendar()
	var t := DLS.tick(cal, 28, 3, 18)
	assert(bool(t["month_passed"]))
	assert(int(t["tp"]["tp"]) == 18)
	assert(String(t["date"]) == "1/02/1/1")
	# TP 上限模型：基础 15（GoldManager..ctor iBasedFullTP=0xf / PlayerPrefs FullTP=15），
	# 设施 +3/+6 累加，联赛层按 iTPIncrement=[1,1,2,3] 累加。
	assert(DLS.TP_BASE_FULL == 15, "TP 基础上限应为 15，实际 %d" % DLS.TP_BASE_FULL)
	assert(DLS.TP_INC_PER_LEAGUE == [1, 1, 2, 3], "联赛层 TP 增量应为 [1,1,2,3]")
	assert(DLS.full_tp_max({}) == 15, "空存档上限 = 基础 15")
	assert(DLS.full_tp_max({"upgrade_facility": {"training": 0}}) == 18, "TRAINING_1 → 15+3")
	assert(DLS.full_tp_max({"upgrade_facility": {"training": 1}}) == 24, "TRAINING_1+2 → 15+3+6（累加）")
	assert(DLS.full_tp_max({"league": {"league_index": 3}}) == 19, "King's 层 → 15+4")
	print("[TEST] day_loop tp_monthly ok (跨月补满 3→18)")


func _test_training_curve() -> void:
	assert(DLS.TRAINING_DAYS.size() == 12, "trainingDays 应有 12 档，实际 %d" % DLS.TRAINING_DAYS.size())
	assert(DLS.TRAINING_TP.size() == 12)
	assert(DLS.TRAINING_DAYS == [0, 6, 6, 6, 6, 9, 12, 12, 12, 12, 12, 15],
		"trainingDays 应与 APK 序列化值一致")
	assert(DLS.TRAINING_TP == [0, 3, 3, 3, 3, 4, 5, 5, 5, 5, 5, 8],
		"trainingTP 应与 APK 序列化值一致")
	var p0 := DLS.training_plan(0, {}, {})
	assert(int(p0["days"]) == 0, "0 号档位无效（days=0）")
	var p1 := DLS.training_plan(1, {}, {})
	assert(int(p1["days"]) == 6 and int(p1["tp_cost"]) == 3)
	var p6 := DLS.training_plan(6, {}, {})
	assert(int(p6["days"]) == 12 and int(p6["tp_cost"]) == 5)
	var p11 := DLS.training_plan(11, {}, {})
	assert(int(p11["days"]) == 15 and int(p11["tp_cost"]) == 8)
	assert(DLS.training_plan(99, {}, {})["type"] == 11, "越界档位应夹到 11")
	print("[TEST] day_loop training_curve ok (12 档, 1 档=6天/3TP, 11 档=15天/8TP)")


func _test_training_flow() -> void:
	var unit := {"unit_id": "archer", "is_in_training": false, "days_trained": 0}
	# TP 不足
	var bad := DLS.start_training(unit, 1, 1)
	assert(not bool(bad["ok"]) and String(bad["reason"]) == "not_enough_tp")
	# 0 号档无效
	var bad2 := DLS.start_training(unit, 0, 10)
	assert(not bool(bad2["ok"]) and String(bad2["reason"]) == "invalid_training_type")
	# 正常开始：6 天 / 3 TP
	var st := DLS.start_training(unit, 1, 10)
	assert(bool(st["ok"]))
	assert(int(st["tp"]) == 7)
	assert(bool(st["unit"]["is_in_training"]))
	assert(int(st["unit"]["training_days_total"]) == 6)
	# 已在训练中不能再开
	var again := DLS.start_training(st["unit"], 1, 10)
	assert(not bool(again["ok"]) and String(again["reason"]) == "already_training")
	# 推进 5 天未结业
	var adv1 := DLS.advance_training([st["unit"]], 5)
	assert(int(adv1["units"][0]["days_trained"]) == 5)
	assert(bool(adv1["units"][0]["is_in_training"]), "5 天未满 6 天仍应在训")
	assert((adv1["completed"] as Array).is_empty())
	# 推进第 6 天结业
	var adv2 := DLS.advance_training(adv1["units"], 1)
	assert(not bool(adv2["units"][0]["is_in_training"]), "6 天应结业")
	assert((adv2["completed"] as Array).size() == 1)
	# 设施 ×2 效果只作用效果倍率，不减少消耗
	var fstate: Dictionary = UFS.new_state()
	for i in 4:
		fstate = UFS.upgrade(fstate, facility_data, "training", 999999)["state"]
	var p := DLS.training_plan(1, fstate, facility_data)
	assert(float(p["effectiveness_multiplier"]) == 2.0, "训练 4 级应给 ×2 效果")
	assert(int(p["tp_cost"]) == 3, "消耗仍为 3 TP，不因设施打折")
	assert(bool(p["advanced_unlocked"]))
	print("[TEST] day_loop training_flow ok (6 天结业; 设施 ×2 只加成效果)")


func _test_quests_and_events() -> void:
	var quests := {
		"q1": {"state": "accepted", "days_left": 3},
		"q2": {"state": "completed", "days_left": 0},
		"q3": {"state": "accepted", "days_left": 1},
	}
	var qt := DLS.tick_quests(quests, 1)
	assert(int(qt["quests"]["q1"]["days_left"]) == 2)
	assert(int(qt["quests"]["q2"]["days_left"]) == 0, "已完成任务不动")
	assert((qt["ready"] as Array) == ["q3"], "只剩 1 天的任务应 ready")
	var qt2 := DLS.tick_quests(quests, 9)
	assert(int(qt2["quests"]["q1"]["days_left"]) == 0, "RequiredDays 递减夹到 0")
	assert((qt2["ready"] as Array).size() == 2)
	var events := {"e1": {"days_left": 2}, "e2": {"days_left": 5}}
	var et := DLS.tick_events(events, 2)
	assert(int(et["events"]["e1"]["days_left"]) == 0)
	assert((et["expired"] as Array) == ["e1"])
	assert(int(et["events"]["e2"]["days_left"]) == 3)
	print("[TEST] day_loop quests_events ok (RequiredDays 递减 / 事件到期)")


func _test_dispatch() -> void:
	var cal := DLS.new_calendar()
	var calls: Array = []
	var hooks := {
		"quest": func(ctx: Dictionary) -> Dictionary:
			calls.append("quest")
			return {"ok": true, "ticked": int(ctx["days"])},
		"training": func(ctx: Dictionary) -> Dictionary:
			calls.append("training")
			return {"ok": true},
		"league": func(ctx: Dictionary) -> Dictionary:
			calls.append("league")
			return {"ok": true, "days_b4_match": DLS.days_before_match(ctx["calendar"])},
	}
	var r := DLS.dispatch(cal, 7, hooks)
	assert(bool(r["results"].has("quest")))
	assert((calls as Array) == ["quest", "training", "league"], "应按 HOOK_ORDER 顺序调用，实际 %s" % str(calls))
	assert(int(r["results"]["quest"]["ticked"]) == 7)
	assert(int(r["results"]["league"]["days_b4_match"]) == 21, "7 天后联赛剩余 21 天")
	assert(int(r["calendar"]["current_day"]) == 8)
	# 非法 Callable 只报错不中断
	var r2 := DLS.dispatch(cal, 1, {"quest": Callable()})
	assert((r2["errors"] as Array).size() == 1)
	assert(String(r2["errors"][0]).begins_with("quest:"))
	print("[TEST] day_loop dispatch ok (顺序 %s)" % str(calls))


func _test_roundtrip() -> void:
	var cal := DLS.new_calendar()
	cal = DLS.advance(cal, 31)["calendar"]
	var text := DLS.serialize_calendar(cal)
	assert(text == "1,2,1,4,32", "CurrentDate 序列化应为 5 段（y,m,w,d,currentDay），实际 %s" % text)
	var back := DLS.parse_calendar(text)
	assert(int(back["month"]) == 2)
	assert(int(back["current_day"]) == 32)
	assert(int(back["day"]) == 4)
	assert(DLS.serialize_calendar(back) == text, "序列化应可往返")
	assert(int(back["days_b4_match"]) == 0, "第 32 天联赛倒计时应为 0")
	print("[TEST] day_loop roundtrip ok (%s)" % text)
