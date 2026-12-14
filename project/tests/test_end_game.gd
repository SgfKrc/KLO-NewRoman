extends SceneTree
## 终局纯逻辑 headless 测试：
##   godot --headless --path <project> --script res://tests/test_end_game.gd
##
## 本轮（经济细节补齐）后：CalculateRating 的 7 项权重全部解出，
##   名人堂 = 成就完成率×1000、资源 = min(500,(gold+680*kurestal)*0.002)、难度 = 0/1000/2000，
##   时长项 = ((max(0,月-36)*-2+100)/100)*1500（36 月内 +1500，之后每月 -30）。

const EGS := preload("res://scripts/systems/end_game_system.gd")

var data: Dictionary = {}
var _fails := 0


func _initialize() -> void:
	data = _load("res://data/end_game.json")
	_check(not data.is_empty(), "end_game.json 缺失")
	_test_data_shape()
	_test_rating_table()
	_test_percentage()
	_test_new_weights()
	_test_build_snapshot()
	_test_roster_formats()
	_test_champion()
	_test_compute_basic()
	_test_duration_term()
	_test_trigger()
	_test_cap_and_show()
	if _fails > 0:
		print("[TEST] end_game FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] end_game ALL PASS")
	quit()


func _check(cond: bool, msg: String = "") -> void:
	if cond:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _test_data_shape() -> void:
	var ratings: Array = data.get("ratings", [])
	_check(ratings.size() == 8, "应有 8 个评级（含保留的 E），实际 %d" % ratings.size())
	var expect := {"SSS": 9900, "SS": 9600, "S": 9300, "A": 9000, "B": 8000, "C": 7000, "D": 0}
	for r in ratings:
		var rank := String(r["rank"])
		if rank == "E":
			_check(bool(r.get("unused", false)), "E 档应标 unused（CalculateRating 不产出）")
			continue
		_check(int(r["min_score"]) == int(expect[rank]),
			"%s 阈值应为 %d，实际 %s" % [rank, expect[rank], str(r["min_score"])])
		_check(r.get("duration_label") != null, "%s 缺少 duration_label" % rank)
		_check(String(r["rank_sprite"]).begins_with("ui_endgame_rating_rank_"), "%s sprite 名不对" % rank)
	var terms: Array = data["score"]["terms"]
	_check(terms.size() == 7, "应有 7 个统计项，实际 %d" % terms.size())
	var known := 0
	for t in terms:
		if bool(t["weight_known"]):
			known += 1
	_check(known == 7, "本轮已解出全部 7 项权重，实际 %d" % known)
	# 满分基数（反汇编解出，不再是 null）
	var by_key := {}
	for t in terms:
		by_key[String(t["key"])] = t
	_check(by_key["upgrades"]["full"] == 41, "升级 full = 41（16 设施 + 25 职业升级）")
	_check(by_key["quest_rep"]["full"] == 12, "声望 full = 12")
	_check((by_key["territories"]["full"] as Dictionary)["0"] == 16, "领地 full(Normal) = 16")
	_check((by_key["unique_characters"]["full"] as Dictionary)["2"] == 13, "独特角色 full(Insane) = 13")
	_check(int(data["score"]["duration_penalty"]["baseline_months"]) == 36, "时长基准 36 个月")
	_check(float(data["score"]["duration_penalty"]["per_month"]) == -2.0)
	_check(float(data["score"]["duration_penalty"]["scale"]) == 1500.0, "时长项满分 1500")
	_check(int(data["score"]["rating_cap"]) == 9999)
	_check(int(data["score"]["cap_threshold"]) == 10000)
	_check(int(data["score"]["max_theoretical"]) == 12000, "理论上限 12000（所以必须封顶）")
	_check((data["trigger"]["requirements"] as Array).size() == 2)
	print("[TEST] end_game data_shape ok (8 档 / 7 项全解 / 基准 36 月)")


func _test_rating_table() -> void:
	var cases := {9900: "SSS", 10200: "SSS", 9899: "SS", 9600: "SS", 9599: "S", 9300: "S",
		9299: "A", 9000: "A", 8999: "B", 8000: "B", 7999: "C", 7000: "C", 6999: "D", 0: "D"}
	for score: int in cases.keys():
		var r := EGS.rating_of(score, data)
		_check(String(r.get("rank", "")) == String(cases[score]),
			"%d 分应判 %s，实际 %s" % [score, cases[score], String(r.get("rank", ""))])
	var ss := EGS.rating_of(9900, data)
	_check(int(ss["enum"]) == 0)
	_check(float(ss["duration_label"]) == 2.5)
	var d := EGS.rating_of(100, data)
	_check(int(d["enum"]) == 6, "D 档 enum 应为 6")
	print("[TEST] end_game rating_table ok (9900/9600/9300/9000/8000/7000 六档)")


func _test_percentage() -> void:
	_check(EGS.pct(7, 14) == 50, "7/14 应得 50%")
	_check(EGS.pct(1, 3) == 33, "应向下取整（GetPercentage 为 int 截断）")
	_check(EGS.pct(5, 0) == 0, "full<=0 应返回 0，不除零")
	_check(EGS.pct(0, 10) == 0)
	print("[TEST] end_game percentage ok (含除零保护)")


## 三项新解出的权重：名人堂 / 资源 / 难度
func _test_new_weights() -> void:
	# 名人堂 = 成就完成率 ×1000（不用百分比取整）
	var s1 := {
		"achieved_achievements": 30, "total_achievements": 60,
		"start_year": 1, "start_month": 1, "finish_year": 2, "finish_month": 1,
	}
	var r1 := EGS.compute(s1, data)
	var hof := _term(r1, "hall_of_fame")
	_check(int(hof["score"]) == 500, "30/60 成就应得 500 分，实际 %d" % int(hof["score"]))
	_check(int(hof["pct"]) == 50)
	# 资源 = min(500, (int)((gold + 680*kurestal) * 0.002))
	var s2 := {
		"gold": 100000, "kurestal": 0,
		"start_year": 1, "start_month": 1, "finish_year": 2, "finish_month": 1,
	}
	var r2 := EGS.compute(s2, data)
	var res := _term(r2, "resources")
	_check(int(res["score"]) == 200, "100000 金 ×0.002 = 200，实际 %d" % int(res["score"]))
	var s3 := s2.duplicate(true)
	s3["gold"] = 1000000
	var r3 := EGS.compute(s3, data)
	_check(int(_term(r3, "resources")["score"]) == 500, "资源项封顶 500")
	var s4 := {"gold": 0, "kurestal": 100,
		"start_year": 1, "start_month": 1, "finish_year": 2, "finish_month": 1}
	var r4 := EGS.compute(s4, data)
	_check(int(_term(r4, "resources")["score"]) == 136, "680*100*0.002 = 136，实际 %d" % int(_term(r4, "resources")["score"]))
	# 难度 = 0 / 1000 / 2000，原样加
	for pair: Array in [[0, 0], [1, 1000], [2, 2000]]:
		var sn := {"difficulty_index": int(pair[0]),
			"start_year": 1, "start_month": 1, "finish_year": 2, "finish_month": 1}
		var rr := EGS.compute(sn, data)
		_check(int(_term(rr, "difficulty")["score"]) == int(pair[1]),
			"难度 %d 应得 %d 分" % [int(pair[0]), int(pair[1])])
	# 字符串难度也认
	var sn_s := {"difficulty": "Insane", "start_year": 1, "start_month": 1,
		"finish_year": 2, "finish_month": 1}
	_check(int(_term(EGS.compute(sn_s, data), "difficulty")["score"]) == 2000, "难度串 Insane → 2000")
	print("[TEST] end_game new_weights ok (名人堂 500 / 资源 200·136·封顶 / 难度 0·1000·2000)")


## A5：从存档组装快照 —— 7 项输入必须全部到位（不再是 3 项恒 0）。
func _test_build_snapshot() -> void:
	var save := {
		"gold": 25000, "kurestal": 100, "day": 30, "difficulty": 1,   # Hard
		"locations": {"village_01": {"liberated": true}, "town_01": {"liberated": true}},
		# 围城攻占只写战绩（旧档/未合入 patch 时）：也必须计入领地
		"siege_points": {"city_01": {"captured": true, "state": "SIEGED"}},
		"upgrade_facility": {"admin": 3, "training": 3, "battle": 3, "quest": 3},   # 16 设施
		"classadv": {"knight": [1, 2, 1, 2, 1], "warrior": "1/1/0/0/0"},            # 5+2 = 7 职业
		"quests": {"reputation": {"royal": {"tier": 3}, "golden": {"tier": 2},
			"blade": {"tier": 1}, "shadow": {"tier": 0}}},                          # 6 声望
		"achievements_state": {"a1": {"is_achieved": true}, "a2": {"is_achieved": false},
			"a3": {"is_achieved": true}},                                           # 2 成就
		"recruitment_roster": [
			{"unit_id": "android_guy", "rarity": 3, "unique": true},
			{"unit_id": "android_guy", "rarity": 3, "unique": true},                # 去重
			{"unit_id": "warrior", "rarity": 0, "unique": false},
		],
	}
	var known := []
	for p in ["village_01", "village_02", "town_01", "city_01"]:
		known.append(p)
	var snap := EGS.build_snapshot(save, data, {
		"total_locations": 4, "known_location_ids": known,
		"total_achievements": 54, "start_year": 1, "start_month": 1,
	})
	# 难度
	_check(int(snap["difficulty_index"]) == 1, "difficulty=1 应读成 Hard")
	_check(String(snap["difficulty_mode"]) == "Hard")
	# 领地：2 个 locations + 1 个围城战绩 = 3/4 = 75%
	_check(int(snap["territories_liberated"]) == 3, "围城攻占应计入领地，实际 %d" % int(snap["territories_liberated"]))
	_check(int(snap["territories_pct"]) == 75, "3/4 应为 75%%, 实际 %d" % int(snap["territories_pct"]))
	# 升级：16 设施 + 7 职业 = 23 / 41 = 56%
	_check(int(snap["upgrades_value"]) == 23, "升级计数应为 23，实际 %d" % int(snap["upgrades_value"]))
	_check(int(snap["upgrades_pct"]) == 56, "23/41 应为 56%（分母 41，不是 16）")
	# 声望：6 / 12 = 50%
	_check(int(snap["quest_rep_points"]) == 6)
	_check(int(snap["quest_rep_pct"]) == 50, "6/12 应为 50%（分母 12，不是 87）")
	# 独特角色：去重后 1 个，满分随难度 Hard=12
	_check(int(snap["uni_char"]) == 1, "unique 单位应去重为 1，实际 %d" % int(snap["uni_char"]))
	_check(int(snap["ava_uni_char"]) == 12, "Hard 难度满分应为 12，实际 %d" % int(snap["ava_uni_char"]))
	# 名人堂 / 资源 / 难度三项输入不再为空
	_check(int(snap["achieved_achievements"]) == 2)
	_check(int(snap["total_achievements"]) == 54)
	var subset := EGS.build_snapshot(save, data, {"achievement_codes": ["a1", "a2", "missing"]})
	_check(subset.achieved_achievements == 1 and subset.total_achievements == 3, "仅按当前内容表计分，忽略未启用的扩展成就")
	var over := EGS.compute({"uni_char": 18, "ava_uni_char": 10}, data)
	_check(_term(over, "unique_characters").score == 1000, "扩展角色不可突破独特角色满分")
	_check(int(snap["gold"]) == 25000 and int(snap["kurestal"]) == 100)
	# 日期：day 30 → 1 年 2 月（28 天/月）
	_check(int(snap["finish_month"]) == 2, "day 30 应换算到 2 月，实际 %d" % int(snap["finish_month"]))
	# 结算：名人堂 2/54×1000=37、资源 186、难度 1000、时长 1500，全部非 0
	var r := EGS.compute(snap, data)
	_check(int(_term(r, "hall_of_fame")["score"]) == 37, "名人堂 2/54 应为 37")
	_check(int(_term(r, "resources")["score"]) == 186, "资源 (25000+680×100)×0.002 应为 186")
	_check(int(_term(r, "difficulty")["score"]) == 1000, "Hard 难度项应为 1000")
	_check(int(_term(r, "territories")["value"]) == 3, "领地明细应显示原始计数 3")
	_check(int(_term(r, "territories")["full"]) == 4, "领地分母应显示领地总数 4（不是难度基数 19）")
	_check(int(_term(r, "upgrades")["full"]) == 41)
	_check(int(_term(r, "quest_rep")["full"]) == 12)
	# 1500（领地 75%）+ 1120（升级 56%）+ 1000（声望 50%）+ 83（独特 1/12）
	# + 37（名人堂 2/54）+ 186（资源）+ 1000（Hard）+ 1500（时长）= 6426
	_check(int(r["score"]) == 6426, "总分应为 6426，实际 %d" % int(r["score"]))
	_check((r["missing_inputs"] as Array).is_empty(), "输入应齐全：%s" % str(r["missing_inputs"]))
	# 难度换 Insane → 独特角色满分 13、难度项 2000
	var ins := save.duplicate(true)
	ins["difficulty"] = "Insane"
	var snap2 := EGS.build_snapshot(ins, data, {"total_locations": 4, "known_location_ids": known,
		"total_achievements": 54})
	_check(int(snap2["ava_uni_char"]) == 13, "Insane 满分应为 13")
	_check(int(EGS.compute(snap2, data).get("difficulty_index", -1)) == 2)
	print("[TEST] end_game build_snapshot ok (领地含围城 3/4, 升级 23/41, 声望 6/12, 名人堂/资源/难度非 0)")


func _test_compute_basic() -> void:
	# 三项 100% + 独特角色 10/10 = 2000*3 + 1000 = 7000；再加时长项 1500 = 8500 → B
	var snap := {
		"territories_pct": 100,
		"upgrades_pct": 100,
		"quest_rep_pct": 100,
		"uni_char": 10,
		"ava_uni_char": 10,
		"start_year": 1, "start_month": 1,
		"finish_year": 4, "finish_month": 1,   # (4-1)*12+1 = 37 → 超 1 月
	}
	var r := EGS.compute(snap, data)
	_check(bool(r["ok"]))
	# 7000 + (1500 - 30) = 8470
	_check(int(r["score"]) == 8470, "应 7000 + 1470 = 8470，实际 %d" % int(r["score"]))
	_check(String(r["rating"]["rank"]) == "B", "8470 应评 B")
	_check(bool(r["complete"]), "7 项权重全部解出 → 输入齐全时 complete=true")
	_check((r["unknown_terms"] as Array).is_empty(), "不该再有未知权重项")
	# 36 月内：7000 + 1500 = 8500
	var top := snap.duplicate(true)
	top["finish_year"] = 1
	top["finish_month"] = 1
	var r2 := EGS.compute(top, data)
	_check(int(r2["score"]) == 8500, "36 月内应为 8500，实际 %d" % int(r2["score"]))
	# 半量（只验权重）
	var half := snap.duplicate(true)
	half["territories_pct"] = 50
	half["upgrades_pct"] = 0
	half["quest_rep_pct"] = 0
	half["uni_char"] = 0
	half["ava_uni_char"] = 10
	half["finish_year"] = 1
	half["finish_month"] = 1
	var r3 := EGS.compute(half, data)
	_check(int(r3["score"]) == 2500, "50%% 领地 1000 + 时长 1500 = 2500，实际 %d" % int(r3["score"]))
	# 原始计数路径（不给 *_pct 时按 full 计算百分比）
	var raw := {
		"completed_dungeons": 8, "idle_buildings": 0,        # 领地 8/16 = 50%
		"upgraded_facilities": 16, "upgraded_classes": 25,   # 41/41 = 100%
		"quest_rep_points": 6,                               # 6/12 = 50%
		"start_year": 1, "start_month": 1, "finish_year": 1, "finish_month": 1,
	}
	var r4 := EGS.compute(raw, data)
	_check(int(_term(r4, "territories")["pct"]) == 50, "8/16 应为 50%%")
	_check(int(_term(r4, "upgrades")["pct"]) == 100, "41/41 应为 100%%")
	_check(int(_term(r4, "quest_rep")["pct"]) == 50, "6/12 应为 50%%")
	# 1000 + 2000 + 1000 + 1500 = 5500
	_check(int(r4["score"]) == 5500, "原始计数路径应为 5500，实际 %d" % int(r4["score"]))
	print("[TEST] end_game compute ok (7000+1470=8470 → B; 半量 2500; 原始计数 5500)")


func _test_duration_term() -> void:
	# 36 月内满分 1500；每超 1 月 -30
	var base := {"territories_pct": 0, "upgrades_pct": 0, "quest_rep_pct": 0,
		"uni_char": 0, "ava_uni_char": 10}
	for case: Array in [[1, 1, 1, 1, 0, 1500], [1, 1, 4, 2, 2, 1440], [1, 1, 4, 3, 3, 1410]]:
		var sn := base.duplicate(true)
		sn["start_year"] = int(case[0])
		sn["start_month"] = int(case[1])
		sn["finish_year"] = int(case[2])
		sn["finish_month"] = int(case[3])
		var r := EGS.compute(sn, data)
		var dur: Dictionary = r["duration"]
		_check(int(dur["months_over_baseline"]) == int(case[4]),
			"超基准月数应为 %d，实际 %d" % [int(case[4]), int(dur["months_over_baseline"])])
		_check(int(dur["score"]) == int(case[5]), "时长项应为 %d，实际 %d" % [int(case[5]), int(dur["score"])])
		_check(int(dur["penalty"]) == int(case[5]) - 1500, "penalty = 时长项 - 1500")
	# 提前完成不返还（months 截 0）
	var early := base.duplicate(true)
	early["start_year"] = 1
	early["start_month"] = 1
	early["finish_year"] = 1
	early["finish_month"] = 2
	var re := EGS.compute(early, data)
	_check(int(re["duration"]["months_over_baseline"]) == 0, "提前完成超出应为 0，不是负数")
	_check(int(re["duration"]["score"]) == 1500)
	# 拖很久：term 会变负（原版不截断）
	var late := base.duplicate(true)
	late["start_year"] = 1
	late["start_month"] = 1
	late["finish_year"] = 10
	late["finish_month"] = 1
	var rl := EGS.compute(late, data)
	_check(int(rl["duration"]["score"]) < 0, "超基准太多时时长项为负（原版 fcvtzs 不截断）")
	print("[TEST] end_game duration ok (1500 基准 -30/月, 提前不返还, 超太久转负)")


func _test_roster_formats() -> void:
	var roster := [{"unit_id": "archer", "unique": null, "rarity": null}]
	_check(EGS.unique_character_count({"recruitment_roster": roster}) == 0, "普通雇员不计为独特角色")
	roster.append_array([
		{"unit_id": "archer", "unique": {"unit_id": "hero_1"}, "rarity": null},
		{"unit_id": "archer", "unique": {"unit_id": "hero_2"}, "rarity": 3},
		{"unit_id": "hero_1", "unique": true},
		{"unit_id": "hero_3", "rarity": 3.0},
		{"unit_id": "hero_4", "unique": 1.0},
		{"unit_id": "villager", "unique": {}, "rarity": null}, null,
	])
	var save := {"recruitment_roster": roster}
	_check(EGS.build_snapshot(save, data).uni_char == 4, "混编队按独特角色 ID 去重，兼容旧格式")
	save.unique_characters = 6
	_check(EGS.unique_character_count(save) == 6, "显式旧档计数优先")


func _test_champion() -> void:
	var league := {"league_id": "king", "league_index": 3, "total_match": 7, "current_match": 0,
		"complete_one_league": true, "total_league_passed": 3, "finished": false, "last_rank": 0}
	var save := {"league": league}
	_check(not EGS.should_trigger(EGS.build_snapshot(save, data), data).ok, "刚晋级不可通关")
	league.current_match = 7
	league.last_rank = 1
	_check(not EGS.should_trigger(EGS.trigger_snapshot(save), data).ok, "未结算不可通关")
	league.finished = true
	league.last_rank = 2
	_check(not EGS.should_trigger(EGS.trigger_snapshot(save), data).ok, "亚军不可通关")
	league.last_rank = 1
	league.total_league_passed = 4
	_check(EGS.should_trigger(EGS.trigger_snapshot(save), data).ok, "原版冠军通关")
	save.dlc_enabled = "magna_germania"
	_check(not EGS.should_trigger(EGS.trigger_snapshot(save), data).ok, "DLC 还缺加冕胜利")
	save.climax_won = true
	_check(EGS.should_trigger(EGS.trigger_snapshot(save), data).ok, "加冕胜利通关")
	save.end_game = {"shown": true}
	_check(not EGS.should_trigger(EGS.trigger_snapshot(save), data).ok, "不重复触发")


func _test_trigger() -> void:
	var ok_snap := {"league_complete": true, "total_league_passed": 1, "end_game_shown": false}
	var t := EGS.should_trigger(ok_snap, data)
	_check(bool(t["ok"]), "联赛全通 + TotalLeaguePassed=1 应触发")
	_check((t["requirements"] as Array).size() == 2)
	var not_complete := EGS.should_trigger({"league_complete": false, "total_league_passed": 1, "end_game_shown": false}, data)
	_check(not bool(not_complete["ok"]))
	_check(String(not_complete["reason"]) == "requirements_unmet")
	_check((not_complete["unmet"] as Array).has("league_complete"))
	var low_passed := EGS.should_trigger({"league_complete": true, "total_league_passed": 0, "end_game_shown": false}, data)
	_check(not bool(low_passed["ok"]))
	_check((low_passed["unmet"] as Array).has("total_league_passed"))
	var shown := EGS.should_trigger({"league_complete": true, "total_league_passed": 1, "end_game_shown": true}, data)
	_check(not bool(shown["ok"]))
	_check(String(shown["reason"]) == "already_shown")
	_check(bool(shown["endless_hint"]), "已展示后应提示无尽模式")
	print("[TEST] end_game trigger ok (LeagueComplete + TotalLeaguePassed>=1, 只展示一次)")


func _test_cap_and_show() -> void:
	# 理论上限 12000：Insane + 全满 → >= 10000 先封 9999 再判 SSS
	var top := {
		"territories_pct": 100, "upgrades_pct": 100, "quest_rep_pct": 100,
		"uni_char": 13, "ava_uni_char": 13,
		"achieved_achievements": 60, "total_achievements": 60,
		"gold": 1000000, "kurestal": 0,
		"difficulty_index": 2,
		"start_year": 1, "start_month": 1, "finish_year": 1, "finish_month": 1,
	}
	var r := EGS.compute(top, data)
	_check(bool(r["capped"]), "理论上限 12000 → 必须封顶")
	_check(int(r["score"]) == 9999, "封顶值应为 9999，实际 %d" % int(r["score"]))
	_check(String(r["rating"]["rank"]) == "SSS", "封顶直接 SSS")
	_check(String(EGS.rating_of(10050, data)["rank"]) == "SSS")
	var st := EGS.new_state()
	_check(not bool(st["shown"]))
	var st2 := EGS.mark_shown(st)
	_check(bool(st2["shown"]))
	_check(bool(st2["endless_mode"]), "展示后应进入无尽模式标记")
	_check(not bool(st["shown"]), "原状态不应被就地修改")
	var label := EGS.difficulty_label("Hard", data)
	_check(label.contains("困难"), "Hard 应有中文标签，实际 %s" % label)
	print("[TEST] end_game cap_and_show ok (cap=%d, 理论 12000 → 9999 SSS)" % int(data["score"]["rating_cap"]))


func _term(result: Dictionary, key: String) -> Dictionary:
	for t in result.get("terms", []):
		if String(t.get("key", "")) == key:
			return t
	return {}
