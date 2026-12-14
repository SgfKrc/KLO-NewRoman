extends SceneTree
## 日循环接线（DayLoopSystem.advance(days, ctx) 统一入口）headless 测试：
##   godot --headless --path <project> --script res://tests/test_day_loop_wire.gd
##
## 覆盖：推进 1 天 / 28 天边界（月长 28）/ 4 周结构 / TP 月刷新 / 联赛倒计时 /
##       训练 XP 与 TP / 围城天数就绪 / 任务 RequiredDays / 招募天数 / 存档持久化 /
##       设施 MAX TP 与训练效果倍率。
## 说明：统一入口只操作传入的 save Dictionary（= SaveSystem.data 的引用），本测试用替身存档。

const DLS := preload("res://scripts/systems/day_loop_system.gd")
const RS := preload("res://scripts/systems/recruitment_system.gd")

const LEAGUE_SAVE := {
	"league_id": "village", "league_index": 0, "current_match": 0, "total_match": 3,
	"win": 0, "loss": 0, "unknown": 0, "ranking_points": 0, "total_league_passed": 0,
	"complete_one_league": false, "league_repeat": 0, "season_day": 0, "days_left": 28,
	"last_rank": 0, "finished": false,
}


func _initialize() -> void:
	_test_advance_one_day()
	_test_month_boundary_28()
	_test_economy_months()
	_test_tp_monthly_refresh()
	_test_training_xp_and_tp()
	_test_league_countdown()
	_test_quest_required_days()
	_test_recruitment_days()
	_test_siege_days()
	_test_persist_roundtrip()
	_test_facility_effects()
	print("[TEST] day_loop_wire ALL PASS")
	quit()


func _new_save() -> Dictionary:
	return {
		"gold": 100, "kurestal": 50, "tp": 10, "day": 1,
		"player_unit": {"unit_id": "archer", "tier": 1, "level": 1, "xp": 0, "days_trained": 0},
		"units": {},
		"quests": {},
		"recruitment": {},
		"league": {},
		"siege_points": {},
	}


func _check(cond: bool, msg: String = "") -> void:
	assert(cond, "[day_loop_wire] " + msg)


# ── 1. 推进 1 天：日历 + 存档 day + 训练 + 联赛倒计时 ────────────
func _test_advance_one_day() -> void:
	var save := _new_save()
	var r := DLS.advance(1, {"save": save})
	_check(bool(r["ok"]), "advance(1) 应成功")
	_check(int(r["save_day"]) == 2 and int(save["day"]) == 2, "save.day 应写回 2")
	_check(String(r["date"]) == "1/01/1/2", "日期应为 1/01/1/2，实际 %s" % String(r["date"]))
	_check(int(r["calendar"]["week"]) == 1 and int(r["calendar"]["day"]) == 2)
	_check(String(save["calendar"]["current_date"]) == "1/1/1/2/27/False",
		"CurrentDate 6 段串，实际 %s" % String(save["calendar"]["current_date"]))
	_check(int(r["tp"]["after"]) == 9, "训练 1 天应扣 1 TP")
	_check(int(r["training"]["days"]) == 1 and int(r["training"]["xp_gained"]) == 50)
	_check(int(save["player_unit"]["xp"]) == 50, "XP 应写回存档")
	_check(int(save["player_unit"]["days_trained"]) == 1)
	_check(int(r["league"]["days_b4_match"]) == 27, "第 2 天剩余 27 天")
	_check(int(r["days_b4_match"]) == 27)
	_check(not bool(r["league"]["declare_match"]))
	_check(int(r["resources"]["gold"]["before"]) == 100
		and int(r["resources"]["gold"]["after"]) == 100, "资源快照前后一致（本入口不改钱）")
	_check(int(r["resources"]["tp"]["before"]) == 10 and int(r["resources"]["tp"]["after"]) == 9)
	# 无单位/无 TP 时日历仍推进（不阻塞时间）
	var empty := {"day": 1, "tp": 0}
	var r2 := DLS.advance(1, {"save": empty})
	_check(bool(r2["ok"]) and int(r2["save_day"]) == 2, "空存档也应推进日历")
	_check(int(r2["training"]["skipped"]) == 1, "无训练单位应记 skipped")
	# 推进 0 天：不改变状态
	var r0 := DLS.advance(0, {"save": save})
	_check(not bool(r0["ok"]) and String(r0["reason"]) == "no_days")
	print("[TEST] wire advance_one_day ok (day2, -1TP, +50XP, 联赛 27 天)")


# ── 2. 月长 28 天：1 月 = 4 周 × 7 天（AddDay/AddWeek/AddMonth 反汇编结构）──
func _test_month_boundary_28() -> void:
	_check(DLS.DAYS_IN_WEEK == 7, "一周 7 天")
	_check(DLS.WEEKS_IN_MONTH == 4, "一月 4 周")
	_check(DLS.DAYS_IN_MONTH == 28, "月长 28 天")
	var save := _new_save()
	var r := DLS.advance(28, {"save": save})
	_check(int(r["save_day"]) == 29)
	_check(bool(r["month_passed"]) and int(r["months_passed"]) == 1)
	_check(String(r["date"]) == "1/02/1/1",
		"28 天应到第 2 月第 1 周第 1 天，实际 %s" % String(r["date"]))
	_check(int(save["calendar"]["month"]) == 2 and int(save["calendar"]["week"]) == 1)
	_check(int(save["calendar"]["days_b4_match"]) == 0, "第 29 天联赛倒计时归 0")
	# 27 天不跨月
	var s27 := _new_save()
	var r27 := DLS.advance(27, {"save": s27})
	_check(String(r27["date"]) == "1/01/4/7",
		"27 天 = 第 1 月第 4 周第 7 天，实际 %s" % String(r27["date"]))
	_check(not bool(r27["month_passed"]) and int(r27["weeks_passed"]) == 3)
	# 56 天 = 2 个月
	var s56 := _new_save()
	var r56 := DLS.advance(56, {"save": s56})
	_check(int(r56["months_passed"]) == 2 and String(r56["date"]) == "1/03/1/1",
		"56 天后应到第 3 月第 1 天，实际 %s" % String(r56["date"]))
	# 336 天 = 1 年（12 月）
	var s336 := _new_save()
	var r336 := DLS.advance(336, {"save": s336})
	_check(int(r336["calendar"]["year"]) == 2 and int(r336["calendar"]["month"]) == 1,
		"336 天 = 1 年后回到 1 月")
	_check(int(r336["calendar"]["current_day"]) == 337)
	print("[TEST] wire month_boundary ok (28 天 = 4 周 × 7 天; 56/336 边界)")


func _test_economy_months() -> void:
	var save := {"day": 1, "gold": 100, "kurestal": 50, "tp": 0,
		"locations": {"village_02": {"liberated": true}, "city_01": {"liberated": true},
			"unknown": {"liberated": true}},
		"siege_points": {"village_02": {"captured": true}, "town_01": {"captured": true}},
		"upgrade_facility": {"admin": 3, "training": 3, "battle": 3},
		"achievements_state": {}, "battlethon": {"streak": 2, "matches": 2, "banked_gold": 600,
			"banked_kurestal": 2, "last_month": 0}}
	for code in ["B1", "B2", "B3", "B4", "C1", "C2", "C3", "M1"]:
		save.achievements_state[code] = {"is_achieved": true}
	DLS.tick_days(27, {"save": save})
	_check(save.gold == 100 and save.kurestal == 50 and save.battlethon.streak == 2, "首月不提前发钱或重置")
	var first := DLS.tick_day({"save": save})
	_check(save.day == 29 and save.last_settled_month == 2, "第 29 天第一次结算")
	_check(save.gold == 100 + 2040 + 140 and save.kurestal == 50 + 22 + 1, "领地去重，设施只加成领地，关闭 DLC 排除 M1")
	_check(save.tp == 28 and first.tp.full == 28, "设施 24 加领地 4 点，月初补满")
	_check(save.battlethon.last_month == 2 and save.battlethon.streak == 0 and save.battlethon.matches == 0)
	_check(save.battlethon.best == 2 and save.battlethon.banked_gold == 600 and save.battlethon.banked_kurestal == 2)
	var restored: Dictionary = JSON.parse_string(JSON.stringify(save))
	DLS.advance(1, {"save": restored})
	_check(restored.gold == save.gold and restored.kurestal == save.kurestal, "同月读回不重复发放")
	var replay := DLS.new_calendar(1, 1, 4, 7)
	DLS.advance_days(1, {"save": restored, "calendar": replay})
	_check(restored.gold == save.gold and restored.kurestal == save.kurestal, "重复跨入已结算月份不发放")
	save.dlc_enabled = "magna_germania"
	var fast := DLS.advance_days(28 * 12, {"save": save})
	_check(fast.year_passed and fast.months_passed == 12 and save.last_settled_month == 14)
	_check(save.gold == 2280 + 12 * 2200 and save.kurestal == 73 + 12 * 24, "跨年逐月到账，开启 DLC 计入 M1")
	_check(save.tp == 28 and save.battlethon.last_month == 14, "多月快进不叠加训练点，竞技场月份跨年递增")
	var old := {"day": 336, "gold": 25, "kurestal": 4, "achievements": {"B1": true},
		"siege_points": {"village_02": {"captured": true}}}
	DLS.advance(1, {"save": old})
	_check(old.last_settled_month == 13 and old.gold == 445 and old.kurestal == 6, "旧档仅结算实际跨过的一月")
	_check(not old.has("battlethon"), "旧档未进入竞技场，不创建已结束的首场")
	print("[TEST] monthly economy PASS")


# ── 3. TP 按月刷新（不是按日恢复）────────────────────────────
func _test_tp_monthly_refresh() -> void:
	var save := _new_save()
	save["tp"] = 3
	var r := DLS.advance(28, {"save": save})
	_check(int(r["tp"]["full"]) == 15, "基础上限 15（GoldManager..ctor iBasedFullTP=0xf / PlayerPrefs FullTP0=15）")
	_check(int(r["tp"]["spent"]) == 3, "TP 3 只能训练 3 天")
	_check(int(r["training"]["days"]) == 3)
	_check(int(r["training"]["skipped"]) == 25, "余下 25 天训练跳过")
	_check(int(r["training"]["xp_gained"]) == 150, "3 天 × 50 XP")
	_check(int(r["tp"]["restored"]) == 15 and int(r["tp"]["month_refreshes"]) == 1)
	_check(int(r["tp"]["after"]) == 15 and int(save["tp"]) == 15, "跨月补满到上限 15")
	# 未跨月不刷新
	var s2 := _new_save()
	s2["tp"] = 3
	var r2 := DLS.advance(27, {"save": s2})
	_check(int(r2["tp"]["month_refreshes"]) == 0 and int(s2["tp"]) == 0,
		"27 天不跨月 → 不刷新（TP 耗尽为 0）")
	print("[TEST] wire tp_monthly ok (3→0, 跨月补满 15, 25 天跳过)")


# ── 4. 训练 XP 增长 / 升级 ─────────────────────────────────
func _test_training_xp_and_tp() -> void:
	var save := _new_save()
	DLS.advance(1, {"save": save})
	_check(int(save["player_unit"]["xp"]) == 50)
	var r2 := DLS.advance(1, {"save": save})
	_check(int(r2["training"]["level_ups"]) == 1, "第 2 天 100 XP 应升到 2 级")
	_check(int(save["player_unit"]["level"]) == 2 and int(save["player_unit"]["xp"]) == 0)
	_check(int(save["player_unit"]["days_trained"]) == 2)
	_check(int(save["tp"]) == 8)
	# 结业模式：training_days_total > 0 且不在训 → 不再自动训练
	var done := _new_save()
	done["player_unit"] = {"unit_id": "archer", "tier": 1, "level": 1, "xp": 0,
		"days_trained": 6, "is_in_training": false, "training_days_total": 6}
	var r3 := DLS.advance(1, {"save": done})
	_check(int(r3["training"]["days"]) == 0, "已结业单位不应继续自动训练")
	_check(int(done["tp"]) == 10, "结业后不扣 TP")
	print("[TEST] wire training ok (50 XP/天, 第 2 天升级, 结业不自动训练)")


# ── 5. 联赛 daysB4Match 倒计时 ─────────────────────────────
func _test_league_countdown() -> void:
	var save := _new_save()
	save["league"] = LEAGUE_SAVE.duplicate(true)
	var r1 := DLS.advance(1, {"save": save})
	_check(int(r1["league"]["days_b4_match"]) == 27)
	_check(int(save["league"]["days_left"]) == 27, "days_left 写回联赛存档")
	_check(int(save["league"]["season_day"]) == 1)
	var r27 := DLS.advance(27, {"save": save})
	_check(int(r27["league"]["days_b4_match"]) == 0, "第 29 天剩余 0")
	_check(bool(r27["league"]["declare_match"]), "倒计时归 0 → 宣战")
	_check(int(save["league"]["season_day"]) == 28)
	_check(int(save["league"]["days_b4_match"]) == 0)
	# 继续推进不回负数（原版 AdjustDaysBeforeMatch 纯减法，本实现夹到 0）
	var r40 := DLS.advance(12, {"save": save})
	_check(int(r40["league"]["days_b4_match"]) == 0)
	print("[TEST] wire league countdown ok (28→0, day29 宣战, 不回负)")


# ── 6. 任务 RequiredDays 推进 ──────────────────────────────
func _test_quest_required_days() -> void:
	var save := _new_save()
	save["quests"] = {
		"completed_quests": [],
		"active_quests": {"quest_royal_1": 3},
		"reputation": {"royal": {"tier": 0, "points": 0}},
		"total_story": {"royal": 0, "golden": 0, "blade": 0, "shadow": 0},
	}
	var r1 := DLS.advance(1, {"save": save})
	_check(int(save["quests"]["active_quests"]["quest_royal_1"]) == 2)
	_check(int(r1["quest"]["advanced"]) == 1)
	_check((r1["quest"]["ready"] as Array).is_empty())
	var r2 := DLS.advance(1, {"save": save})
	_check(int(save["quests"]["active_quests"]["quest_royal_1"]) == 1)
	var r3 := DLS.advance(1, {"save": save})
	_check(int(save["quests"]["active_quests"]["quest_royal_1"]) == 0)
	_check((r3["quest"]["ready"] as Array).has("quest_royal_1"),
		"RequiredDays 归 0 应报 ready")
	_check((r3["quest"]["ready"] as Array) == ["quest_royal_1"])
	print("[TEST] wire quest ok (RequiredDays 3→0, ready 上报)")


# ── 7. 招募搜索天数 → 候选窗口 ────────────────────────────
func _test_recruitment_days() -> void:
	var save := _new_save()
	var started := RS.start_search(RS.new_state(), RS.place_ids()[0], 99999, {})
	_check(bool(started["ok"]), "urban 可开始搜索")
	var days := int(started["state"]["days_left"])
	_check(days > 0, "搜索天数应 > 0")
	save["recruitment"] = RS.to_save_dict(started["state"])
	var r := DLS.advance(days, {"save": save})
	_check(int(r["recruitment"]["advanced"]) == days, "招募天数逐日推进")
	_check(int(r["recruitment"]["completed"]) == 1, "搜索完成应报 completed")
	_check(int(r["recruitment"]["candidates"]) > 0, "完成后应有候选")
	var back := RS.from_save_dict(save["recruitment"])
	_check(not bool(back["searching"]), "完成后不再 searching")
	_check(int(back["window_days"]) == RS.search_window_days(), "候选窗口 7 天")
	_check((back["candidates"] as Array).size() > 0)
	# 窗口再推进 7 天 → 候选离开
	var r2 := DLS.advance(RS.search_window_days(), {"save": save})
	_check(int(r2["recruitment"]["window_closed"]) == 1, "窗口结束后应报 window_closed")
	var back2 := RS.from_save_dict(save["recruitment"])
	_check((back2["candidates"] as Array).is_empty(), "窗口过后候选清空")
	print("[TEST] wire recruitment ok (%d 天搜索 → 7 天窗口 → 清空)" % days)


# ── 8. 围城天数（siege_end_day 绝对天数）───────────────────
func _test_siege_days() -> void:
	var save := _new_save()
	save["siege_points"] = {
		"town_1": {"state": "SIEGE", "siege_started_day": 1, "siege_end_day": 3, "captured": false},
		"town_2": {"state": "SIEGE", "siege_started_day": 1, "siege_end_day": 9, "captured": false},
	}
	var r1 := DLS.advance(1, {"save": save})
	_check((r1["siege"]["ready"] as Array).is_empty(), "Day2 未到结算日")
	_check((r1["siege"]["sieging"] as Array) == ["town_1", "town_2"])
	var r2 := DLS.advance(1, {"save": save})
	_check((r2["siege"]["ready"] as Array) == ["town_1"], "Day3 到 town_1 结算日")
	_check((r2["siege"]["sieging"] as Array) == ["town_2"])
	print("[TEST] wire siege ok (绝对天数 → 就绪上报)")


# ── 9. 存档持久化（JSON 往返后继续推进不漂移）───────────────
func _test_persist_roundtrip() -> void:
	var save := _new_save()
	save["league"] = LEAGUE_SAVE.duplicate(true)
	DLS.advance(28, {"save": save})
	_check(int(save["day"]) == 29)
	_check(int(save["league"]["season_day"]) == 28)
	var parsed = JSON.parse_string(JSON.stringify(save))
	_check(parsed is Dictionary, "存档应可 JSON 往返")
	var restore: Dictionary = parsed
	_check(int(restore["day"]) == 29)
	_check(int(restore["calendar"]["current_day"]) == 29)
	_check(int(restore["calendar"]["month"]) == 2)
	_check(String(restore["calendar"]["current_date"]) == "1/2/1/1/0/False",
		"CurrentDate 串：%s" % String(restore["calendar"]["current_date"]))
	_check(int(restore["tp"]) == 15, "TP 月刷新结果落盘到基础上限 15")
	_check(int(restore["league"]["days_left"]) == 0)
	# 从存档恢复后继续推进：日历/倒计时接续，不回到 day1
	var r := DLS.advance(1, {"save": restore})
	_check(int(r["save_day"]) == 30)
	_check(String(r["date"]) == "1/02/1/2", "恢复后应是第 2 月第 1 周第 2 天")
	_check(int(r["league"]["days_b4_match"]) == 0)
	# 无 calendar 键时由 save.day 反推日历（老存档兼容）
	var legacy := {"day": 15, "tp": 10}
	var rl := DLS.advance(1, {"save": legacy})
	_check(String(rl["date"]) == "1/01/3/2", "day=15 → 第 3 周第 2 天，推进后第 2 天")
	print("[TEST] wire persist ok (JSON 往返 + day 反推日历)")


# ── 10. 设施效果：MAX TP 加成与训练效果 ×2 ──────────────────
func _test_facility_effects() -> void:
	# training 1 级：MAX TP +3 → 上限 15+3 = 18（原版 GetMaxTP 一次 IncreaseMaxTP(3)）
	var save := _new_save()
	save["upgrade_facility"] = {"admin": -1, "training": 0, "battle": -1, "quest": -1}
	save["tp"] = 1
	var r := DLS.advance(28, {"save": save})
	_check(int(r["tp"]["full"]) == 18, "训练 1 级上限应为 18，实际 %d" % int(r["tp"]["full"]))
	_check(int(r["tp"]["after"]) == 18, "跨月应补满到 18")
	# training 2 级：+3 与 +6 **累加**（两次独立 IncreaseMaxTP）→ 15+3+6 = 24
	var s2 := _new_save()
	s2["upgrade_facility"] = {"admin": -1, "training": 1, "battle": -1, "quest": -1}
	var r2 := DLS.advance(1, {"save": s2})
	_check(int(r2["tp"]["full"]) == 24, "训练 2 级上限应为 24（+3 与 +6 累加）")
	# 联赛层推进：iTPIncrement = [1,1,2,3] 累加（Village→King's = 1/2/4/7）
	var s_lg := _new_save()
	s_lg["league"] = {"league_index": 3}
	_check(DLS.league_tp_bonus(s_lg) == 4, "第 4 层（King's）累计 +4，实际 %d" % DLS.league_tp_bonus(s_lg))
	s_lg["league"] = {"league_index": 1}
	_check(DLS.league_tp_bonus(s_lg) == 1, "第 2 层（City）累计 +1")
	var r_lg := DLS.advance(1, {"save": s_lg})
	_check(int(r_lg["tp"]["full"]) == 16, "15 + 联赛 1 层 +1 = 16，实际 %d" % int(r_lg["tp"]["full"]))
	# 设施 + 联赛叠加：15 + 9（T1+T2）+ 4（King's）= 28
	var s_both := _new_save()
	s_both["upgrade_facility"] = {"admin": -1, "training": 1, "battle": -1, "quest": -1}
	s_both["league"] = {"league_index": 3}
	_check(DLS.full_tp_max(s_both) == 28, "15+9+4 = 28，实际 %d" % DLS.full_tp_max(s_both))
	# training 4 级：训练效果 ×2 → 每日 100 XP
	var s3 := _new_save()
	s3["upgrade_facility"] = {"admin": -1, "training": 3, "battle": -1, "quest": -1}
	var r3 := DLS.advance(1, {"save": s3})
	_check(int(r3["training"]["xp_gained"]) == 100,
		"训练 4 级每日 XP 应 ×2，实际 %d" % int(r3["training"]["xp_gained"]))
	_check(int(s3["player_unit"]["level"]) == 2 and int(s3["player_unit"]["xp"]) == 0,
		"100 XP 恰好升到 2 级")
	# 外部 hooks 覆盖：默认钩子被替换且顺序仍按 HOOK_ORDER
	var calls: Array = []
	var s4 := _new_save()
	var r4 := DLS.advance(1, {"save": s4, "hooks": {
		"quest": func(_c: Dictionary) -> Dictionary:
			calls.append("quest")
			return {"ok": true},
		"training": func(_c: Dictionary) -> Dictionary:
			calls.append("training")
			return {"ok": true},
	}})
	_check((calls as Array) == ["quest", "training"], "覆盖钩子顺序，实际 %s" % str(calls))
	_check(int(r4["training"]["days"]) == 0, "覆盖后内置训练不再执行")
	print("[TEST] wire facility effects ok (TP 15+3+6 累加, 联赛层 +1/+1/+2/+3, 训练 ×2, hooks 覆盖)")
