extends SceneTree
## 联赛纯逻辑 + 界面结构 headless 测试：
##   godot --headless --path <project> --script res://tests/test_league.gd
##
## 纯逻辑部分（1-7）不碰存档；界面部分（8-9）用内存里的 SaveSystem.data["league"] 摆存档，
## 实例化 league.tscn 后按节点名断言「对阵卡 / 1ST-2ND BATTLE / 三格记录 / 4 行排名表」，
## 不写盘（场景 _ready 只读存档，_goto_result/_goto_ranking 不落盘）。
##
## 语义变化（本轮重做）：联赛界面从「信息卡 + 奖励表」改为原版实拍的
## 对阵卡 → 进行战斗 → 单场结算（评分 +100/-50）→ 4 行排名表；
## 评分与名次由存档的 win/loss 派生（LeagueSystem.rating_for / standings），不新增存档字段；
## 逐场结果写入 league.match_results（联赛记录三格用，旧档缺失时显示 unknown、不猜）。

const LeagueSystem := preload("res://scripts/systems/league_system.gd")

var data: Dictionary = {}


func _initialize() -> void:
	data = _load("res://data/league.json")
	assert(not data.is_empty(), "league.json 缺失")
	_test_data_shape()
	_test_season_flow_promote()
	_test_season_flow_no_promote()
	_test_king_cap()
	_test_status_string()
	_test_first_match_interval()
	_test_rating_and_standings()
	_test_record_cells()
	# 界面结构（async，结尾打印 ALL PASS 并退出）
	_run_scene_tests()


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _play_due(state: Dictionary, won: bool) -> Dictionary:
	var due := LeagueSystem.advance_day(state, data, state.days_left)
	return LeagueSystem.resolve_match(due, won, data)


func _test_data_shape() -> void:
	var ids: Array = data.get("league_ids", [])
	assert(ids.size() == 4, "应有 4 层联赛，实际 %d" % ids.size())
	var expect := {"village": 3, "city": 5, "capital": 5, "king": 7}
	for lid: String in ids:
		var l: Dictionary = data["leagues"][lid]
		assert(int(l["total_match"]) == int(expect[lid]), "%s total_match 应为 %d" % [lid, expect[lid]])
		assert((l["league_award"] as Array).size() == 4, "%s 应有 4 档名次奖励" % lid)
		assert((l["generals"] as Array).size() > 0, "%s 应有将军名单" % lid)
	# 晋级档位：前 2 名通过（国王层仅第 1 名）
	var v: Dictionary = data["leagues"]["village"]
	assert(int(v["min_ranking"]) == 2)
	assert(bool(v["league_award"][0]["pass"]) and bool(v["league_award"][1]["pass"]))
	assert(not bool(v["league_award"][2]["pass"]))
	var k: Dictionary = data["leagues"]["king"]
	assert(int(k["min_ranking"]) == 1)
	assert(bool(k["league_award"][0]["pass"]) and not bool(k["league_award"][1]["pass"]))
	assert(int(data["constants"]["days_before_match"]) == 28, "daysB4Match 应为 28（dump.cs 常量）")
	print("[TEST] league data_shape ok (4 层, 奖励 4 档)")


func _test_season_flow_promote() -> void:
	var st: Dictionary = LeagueSystem.new_season(0, data)
	assert(String(st["league_id"]) == "village")
	assert(int(st["total_match"]) == 3)
	var total: int = int(st["total_match"])
	var gold_sum := 0
	for i in total:
		var r := _play_due(st, true)
		assert(r["ok"], "第 %d 场应可开打" % (i + 1))
		st = r["state"]
		gold_sum += int(r["reward"]["gold"])
	assert(int(st["current_match"]) == total)
	assert(int(st["win"]) == total)
	assert((st["match_results"] as Array).size() == total, "每打一场应追加一条逐场结果")
	assert(not _play_due(st, true)["ok"], "赛季打满后不应再开打")
	assert(LeagueSystem.is_season_complete(st, data))

	var fin := LeagueSystem.finish_season(st, 1, data)
	assert(fin["ok"], "赛季结算应成功")
	assert(bool(fin["promoted"]), "第 1 名应晋级")
	assert(String(fin["next_league_id"]) == "city")
	var award: Dictionary = data["leagues"]["village"]["league_award"][0]
	assert(int(fin["reward"]["gold"]) == int(award["gold"]))
	assert(int(fin["reward"]["kurestal"]) == int(award["kurestal"]))
	assert(int(fin["state"]["total_league_passed"]) == 1)
	assert(gold_sum == int(data["leagues"]["village"]["bonus_for_win_gold"]) * total,
		"每场胜利应发该层 bonus_for_win_gold")

	var nxt: Dictionary = LeagueSystem.next_season(fin["state"], data)
	assert(String(nxt["league_id"]) == "city")
	assert(int(nxt["current_match"]) == 0)
	assert(int(nxt["total_league_passed"]) == 1, "跨季保留 TotalLeaguePassed")
	assert((nxt["match_results"] as Array).is_empty(), "新赛季逐场记录清零")
	print("[TEST] league promote ok (gold=%d, reward=%d/%d)" % [gold_sum, fin["reward"]["gold"], fin["reward"]["kurestal"]])


func _test_season_flow_no_promote() -> void:
	var st: Dictionary = LeagueSystem.new_season(0, data)
	for i in int(st["total_match"]):
		st = _play_due(st, false)["state"]
	var fin := LeagueSystem.finish_season(st, 3, data)
	assert(fin["ok"])
	assert(not bool(fin["promoted"]), "第 3 名（min_ranking=2）不应晋级")
	assert(String(fin["next_league_id"]) == "village", "未晋级则重打本层")
	var award: Dictionary = data["leagues"]["village"]["league_award"][2]
	assert(int(fin["reward"]["gold"]) == int(award["gold"]))
	assert(int(fin["state"]["league_repeat"]) == 0)
	print("[TEST] league no_promote ok (rank=3, gold=%d)" % int(fin["reward"]["gold"]))


func _test_king_cap() -> void:
	var st: Dictionary = LeagueSystem.new_season(3, data)
	assert(String(st["league_id"]) == "king")
	for i in int(st["total_match"]):
		st = _play_due(st, true)["state"]
	var fin := LeagueSystem.finish_season(st, 1, data)
	assert(bool(fin["promoted"]), "国王层第 1 名应通过")
	assert(int(fin["state"]["league_repeat"]) == 1, "国王层通过后进入重打计数")
	assert(int(fin["state"]["complete_one_league"]) == 1 or bool(fin["state"]["complete_one_league"]))
	var nxt: Dictionary = LeagueSystem.next_season(fin["state"], data)
	assert(String(nxt["league_id"]) == "king", "封顶后仍在本层")
	print("[TEST] league king_cap ok (repeat=%d)" % int(fin["state"]["league_repeat"]))


func _test_status_string() -> void:
	var st: Dictionary = LeagueSystem.new_season(0, data)
	st = _play_due(st, true)["state"]
	st = _play_due(st, false)["state"]
	var s: String = LeagueSystem.status_string(st)
	assert(s == "1/1/0", "LeagueStatus 三段应为 胜/负/?，实际 %s" % s)
	var back: Dictionary = LeagueSystem.parse_status_string("2/1/0")
	assert(int(back["win"]) == 2 and int(back["loss"]) == 1)
	var names := LeagueSystem.league_names(st, data)
	assert(String(names["name"]) == "Village League")
	assert(String(names["next_name"]) == "City League")
	print("[TEST] league status_string ok (%s)" % s)


## B11：首场间隔用层内 days_to_first_match（village 14 / 其余 42），其后每场 28。
func _test_first_match_interval() -> void:
	# 数据字段存在且与 SWF 构造一致
	assert(int(data["leagues"]["village"]["days_to_first_match"]) == 14)
	for lid in ["city", "capital", "king"]:
		assert(int(data["leagues"][lid]["days_to_first_match"]) == 42,
			"%s 首场间隔应为 42" % lid)
	assert(int(LeagueSystem.subsequent_days(data)) == 28, "后续场次间隔应为 daysB4Match 28")
	assert(int(LeagueSystem.first_match_days(0, data)) == 14)
	assert(int(LeagueSystem.first_match_days(1, data)) == 42)
	assert(int(LeagueSystem.first_match_days(3, data)) == 42)
	assert(int(LeagueSystem.first_match_days(99, data)) == 42, "越界层夹到 king")

	# new_season 直接采用层内首场间隔（不再固定 28）
	var v := LeagueSystem.new_season(0, data)
	assert(int(v["days_left"]) == 14, "乡村联赛首场应为 14 天，实际 %d" % int(v["days_left"]))
	var c := LeagueSystem.new_season(1, data)
	assert(int(c["days_left"]) == 42, "城市联赛首场应为 42 天")
	var k := LeagueSystem.new_season(3, data)
	assert(int(k["days_left"]) == 42)

	# 逐日递减到 0，不回负
	var d1 := LeagueSystem.advance_day(v, data, 1)
	assert(int(d1["days_left"]) == 13 and int(d1["season_day"]) == 1)
	var d14 := LeagueSystem.advance_day(v, data, 20)
	assert(int(d14["days_left"]) == 0, "超出后夹到 0")
	var info := LeagueSystem.interval_info(d1, data)
	assert(int(info["first_match_days"]) == 14 and int(info["subsequent_days"]) == 28)
	assert(bool(info["is_first_match"]))

	# 打完一场后间隔回到 28（后续场次）
	var early := LeagueSystem.resolve_match(d1, true, data)
	assert(not early.ok and early.reason == "match_not_due" and early.state == d1 and early.reward.is_empty())
	var r := LeagueSystem.resolve_match(d14, true, data)
	assert(bool(r["ok"]))
	assert(int(r["state"]["days_left"]) == 28, "首场之后每场间隔应为 28，实际 %d" % int(r["state"]["days_left"]))
	assert(not bool(LeagueSystem.interval_info(r["state"], data)["is_first_match"]))

	# 下一季（晋级）重置为下一层的首场间隔
	var fin_state: Dictionary = r["state"]
	fin_state["current_match"] = int(fin_state["total_match"])
	var fin := LeagueSystem.finish_season(fin_state, 1, data)
	assert(bool(fin["promoted"]))
	var nxt := LeagueSystem.next_season(fin["state"], data)
	assert(String(nxt["league_id"]) == "city")
	assert(int(nxt["days_left"]) == 42, "晋级到城市联赛首场应 42 天，实际 %d" % int(nxt["days_left"]))
	print("[TEST] league first_match_interval ok (14/42 首场, 之后 28, 晋级重置)")


## 评分与排名：数值取原版实拍（tmp/shots/orig/ingame_league_ranking.png 第 1 场后）。
func _test_rating_and_standings() -> void:
	# 评分公式：初值 1000、胜 +100、负 −50（实拍 1000→1100 / 1000→950）
	assert(int(LeagueSystem.rating_for(0, 0, data)) == 1000)
	assert(int(LeagueSystem.rating_for(1, 0, data)) == 1100)
	assert(int(LeagueSystem.rating_for(0, 1, data)) == 950)
	assert(int(LeagueSystem.match_delta(true, data)) == 100)
	assert(int(LeagueSystem.match_delta(false, data)) == -50)
	assert(LeagueSystem.ranking_config(data).has("win_rating"), "league.json 应导出评分公式")

	# 每层 4 人名单（玩家 + 3 对手），对手数固定 3
	for lid: String in data["league_ids"]:
		var cfg: Dictionary = data["leagues"][lid]["standings"]
		assert((cfg["rivals"] as Array).size() == 3, "%s standings 应有 3 名对手" % lid)
		for rv in cfg["rivals"]:
			assert((rv["result_by_round"] as Array).size() == int(data["leagues"][lid]["total_match"]),
				"%s.%s 逐轮结果数应等于 total_match" % [lid, String(rv["name"])])

	# 第 1 场前：未入榜占位（玩家 99 / 对手 0），评分均 1000
	var st0 := LeagueSystem.new_season(0, data)
	assert(int(LeagueSystem.rank_display(st0, data, "")) == 99, "未开打时玩家排位应为 99（榜外占位）")
	assert(int(LeagueSystem.rank_display(st0, data, "Osmon")) == 0, "未开打时对手排位应为 0")
	assert(int(LeagueSystem.player_rating(st0, data)) == 1000)

	# 第 1 场胜 OSMON 后：4 行与原版排名表逐行一致
	var st1: Dictionary = _play_due(st0, true)["state"]
	assert(int(LeagueSystem.player_rating(st1, data)) == 1100)
	assert(int(LeagueSystem.player_rank(st1, data)) == 1)
	var rows := LeagueSystem.standings(st1, data)
	assert(rows.size() == 4, "排名表应为 4 行")
	var expect_names := ["", "Charles", "Mack", "Osmon"]
	var expect_ratings := [1100, 1100, 950, 950]
	var expect_wl := [[1, 0], [1, 0], [0, 1], [0, 1]]
	for i in 4:
		var row: Dictionary = rows[i]
		var tag := "%d 行" % (i + 1)
		assert(int(row["rank"]) == i + 1, "%s 排位应为 %d" % [tag, i + 1])
		assert(String(row["name"]) == String(expect_names[i]), "%s 名字应为 %s" % [tag, expect_names[i]])
		assert(int(row["rating"]) == int(expect_ratings[i]), "%s 评分应为 %d" % [tag, expect_ratings[i]])
		assert(int(row["win"]) == int(expect_wl[i][0]), "%s 胜利数" % tag)
		assert(int(row["loss"]) == int(expect_wl[i][1]), "%s 失败数" % tag)
	assert(bool(rows[0]["is_player"]), "第 1 行应为玩家")
	# 第 2 场对阵卡：你 排位 1 / MACK 排位 3（原版 ingame_league_match2.png 逐值）
	assert(int(LeagueSystem.rank_display(st1, data, "")) == 1)
	assert(int(LeagueSystem.rank_display(st1, data, "Mack")) == 3, "MACK 应排第 3")

	# 玩家输一场：评分 950，名次掉到 MACK 之后（同分玩家优先 → 玩家在 OSMON 之前）
	var stl: Dictionary = _play_due(LeagueSystem.new_season(0, data), false)["state"]
	assert(int(LeagueSystem.player_rating(stl, data)) == 950)
	assert(int(LeagueSystem.player_rank(stl, data)) >= 2, "输一场不应仍排第 1")
	print("[TEST] league rating_and_standings ok (1000/1100/950, 4 行与实拍一致)")


## 联赛记录三格：逐场结果 / 未打 / 旧档 unknown。
func _test_record_cells() -> void:
	var st := LeagueSystem.new_season(0, data)
	var cells0 := LeagueSystem.record_cells(st, data)
	assert(cells0.size() == 3, "乡村层三格记录")
	for c in cells0:
		assert(String(c["mark"]) == "", "未打的格不应标记胜负")

	st = _play_due(st, true)["state"]
	var cells1 := LeagueSystem.record_cells(st, data)
	assert(String(cells1[0]["mark"]) == "win", "胜场格应标 win（金冠）")
	assert(String(cells1[1]["mark"]) == "", "第 2 格未打")
	assert(String(cells1[2]["mark"]) == "", "第 3 格未打")
	assert(int(cells1[1]["no"]) == 2, "格号应为 1/2/3")

	# 旧档（无 match_results）→ 已打场次标 unknown（不猜胜负）
	var legacy: Dictionary = st.duplicate(true)
	legacy.erase("match_results")
	var cells_l := LeagueSystem.record_cells(legacy, data)
	assert(String(cells_l[0]["mark"]) == "unknown", "旧档逐场记录缺失应标 unknown")
	var restored := LeagueSystem.from_save(legacy, data)
	assert(_play_due(restored, false).state.match_results == ["unknown", "loss"])

	# 5 场的城市层：格数随 total_match
	var city := LeagueSystem.new_season(1, data)
	assert(LeagueSystem.record_cells(city, data).size() == 5, "城市层应 5 格")
	print("[TEST] league record_cells ok (3 格 / win / unknown 旧档)")


# ══════════════════════════════════════════════════════════════
# 界面结构（实例化 league.tscn）
# ══════════════════════════════════════════════════════════════

func _test_all_records(save: Node, game: Node) -> void:
	var cases := 0
	var original: Dictionary = save.data
	for index in data.league_ids.size():
		var fresh := LeagueSystem.new_season(index, data)
		for sequence in (1 << fresh.total_match):
			var direct := fresh
			save.data = {"league": fresh, "dlc_enabled": ""}
			for round_index in fresh.total_match:
				var won: bool = (sequence & (1 << round_index)) != 0
				direct = _play_due(direct, won).state
				var current: Dictionary = save.data.league
				save.data.league = LeagueSystem.advance_day(current, data, int(current.days_left))
				game._writeback_league(won)
				save.data = JSON.parse_string(JSON.stringify(save.data))
				assert(save.data.league.match_results == direct.match_results)
			var restored: Dictionary = game._league_state(data)
			var rank := LeagueSystem.player_rank(direct, data)
			assert(LeagueSystem.player_rank(restored, data) == rank)
			var expected := LeagueSystem.finish_season(direct, rank, data)
			var actual := LeagueSystem.finish_season(restored, rank, data)
			assert(expected.promoted == actual.promoted and expected.reward == actual.reward)
			var legacy: Dictionary = actual.state.duplicate(true)
			legacy.erase("next_league_id")
			assert(LeagueSystem.next_season(legacy, data).league_id == actual.next_league_id)
			assert(not LeagueSystem.finish_season(actual.state, rank, data).ok)
			cases += 1
	save.data = original
	assert(cases == 200)
	print("[TEST] league 200 sequences ok")


func _run_scene_tests() -> void:
	await process_frame
	await process_frame
	# --script 模式下不能直接引用 autoload 标识符，用场景树里的节点名取。
	var ss = root.get_node_or_null("SaveSystem")
	assert(ss != null, "SaveSystem autoload 缺失，界面测试无法摆存档")
	_test_all_records(ss, root.get_node("GameState"))

	# ── A. 第 1 场对阵页（0 场） ──
	var inst = await _spawn(ss, _state(0, 0, 0, []))
	_assert_match_page(inst, "奥斯蒙", "第 1 场", 99, 0, 1000, 1000, ["empty", "empty", "empty"])
	# 战斗接线（节点名 BattleButton 由 test_battle_wire 复用）：
	# 按钮接了 _on_primary（对阵页 → _on_battle），且联赛战斗上下文能构出敌编成。
	var bb = inst.find_child("BattleButton", true, false)
	assert(bb is Button, "BattleButton 应为 Button")
	var conns: Array = (bb as Button).pressed.get_connections()
	assert(conns.size() >= 1, "进行战斗按钮应连接回调")
	assert(String((conns[0]["callable"] as Callable).get_method()) == "_on_primary",
		"按钮应接 _on_primary（页内分流到 _on_battle）")
	var gs = root.get_node_or_null("GameState")
	assert(gs != null, "GameState autoload 缺失")
	var ctx: Dictionary = gs.build_battle_context("league", {
		"league_id": "village", "match_no": 1, "return_scene": "res://scenes/league.tscn"})
	assert(String(ctx.get("source", "")) == "league", "战斗上下文来源应为 league")
	assert((ctx.get("enemies", []) as Array).size() > 0, "联赛战斗应能构造出敌编成")
	inst.queue_free()
	await create_timer(0.15).timeout

	# ── B. 第 2 场对阵页（第 1 场胜）→ 结算页 → 排名表 ──
	inst = await _spawn(ss, _state(1, 1, 0, ["win"]))
	_assert_match_page(inst, "麦克", "第 2 场", 1, 3, 1100, 950, ["win", "empty", "empty"])

	inst._goto_result(true)
	await create_timer(0.15).timeout
	assert(inst._page == "result", "应切到结算页")
	_eq(_label(inst, "ResultRating"), "1000 → 1100", "结算页评分变化")
	_eq(_label(inst, "ResultDelta"), "+100", "结算页评分增量（胜 +100）")
	_has(_label(inst, "ResultRank"), "1", "结算页名次")
	_eq(_label(inst, "ResultHeadline"), "胜利！", "结算页标题")
	_eq(_button(inst, "PrimaryButton"), "好", "结算页按钮")

	# 走真实点击路径（pressed 信号 → 换页重渲染），验证信号回调里换页不崩
	var next_btn = inst.find_child("PrimaryButton", true, false)
	assert(next_btn is Button, "结算页按钮缺失")
	(next_btn as Button).emit_signal("pressed")
	await create_timer(0.2).timeout
	assert(inst._page == "ranking", "「好」应切到排名表页")
	assert(inst.find_child("RankingTable", true, false) != null, "排名表容器缺失")
	var expect_names := ["你", "查尔斯", "麦克", "奥斯蒙"]
	var expect_wl := [[1, 0], [1, 0], [0, 1], [0, 1]]
	var expect_rating := [1100, 1100, 950, 950]
	for i in 4:
		var n := i + 1
		_eq(_label(inst, "RankRow%d_rank" % n), str(n), "排名表第 %d 行排位" % n)
		_eq(_label(inst, "RankRow%d_name" % n), expect_names[i], "排名表第 %d 行名字" % n)
		_eq(_label(inst, "RankRow%d_win" % n), str(expect_wl[i][0]), "排名表第 %d 行胜利数" % n)
		_eq(_label(inst, "RankRow%d_loss" % n), str(expect_wl[i][1]), "排名表第 %d 行失败数" % n)
		_eq(_label(inst, "RankRow%d_rating" % n), str(expect_rating[i]), "排名表第 %d 行评分" % n)
	assert(inst.find_child("RankRow5_rank", true, false) == null, "排名表应正好 4 行")
	var bg1 = inst.find_child("RankRowBg1", true, false)
	assert(bg1 != null and bool(bg1.get_meta("player", false)), "第 1 行应是玩家（紫底）")
	_eq(_button(inst, "PrimaryButton"), "下一个", "排名表按钮")
	var back_btn = inst.find_child("PrimaryButton", true, false)
	(back_btn as Button).emit_signal("pressed")
	await create_timer(0.2).timeout
	assert(inst._page == "match", "「下一个」应回到对阵页")
	_eq(_button(inst, "BattleButton"), "推进至赛日（14 天）", "回对阵页后主按钮")
	inst.queue_free()
	await create_timer(0.15).timeout

	# ── C. 输一场：结算 −50，三格第 1 格为负 ──
	inst = await _spawn(ss, _state(1, 0, 1, ["loss"]))
	inst._goto_result(false)
	await create_timer(0.15).timeout
	_eq(_label(inst, "ResultDelta"), "-50", "结算页评分增量（负 −50）")
	_eq(_label(inst, "ResultHeadline"), "败北…", "败北标题")
	assert(inst._page == "result")
	inst.queue_free()
	await create_timer(0.15).timeout
	inst = await _spawn(ss, _state(1, 0, 1, ["loss"]))
	var c0 = inst.find_child("RecordCell0", true, false)
	assert(c0 != null and String(c0.get_meta("mark", "")) == "loss", "负场格应标 loss（灰冠）")
	inst.queue_free()
	await create_timer(0.15).timeout

	# ── D. 城市层（5 场）：三格变 5 格 ──
	var city := _state(2, 1, 1, ["win", "loss"])
	city["league_id"] = "city"
	city["league_index"] = 1
	city["total_match"] = 5
	inst = await _spawn(ss, city)
	assert(inst.find_child("RecordCell4", true, false) != null, "城市层应有第 5 格")
	assert(inst.find_child("RecordCell5", true, false) == null, "城市层不应有第 6 格")
	_eq(_label(inst, "BattleTag"), "第 3 场", "城市层第 3 场标签")
	inst.queue_free()
	await create_timer(0.15).timeout

	print("[TEST] league scene_structure ok (对阵卡 / BATTLE 标签 / 三格 / 结算 / 4 行排名表)")
	print("[TEST] league ALL PASS")
	quit()


func _state(match_no: int, win: int, loss: int, results: Array) -> Dictionary:
	return {"league_id": "village", "league_index": 0, "current_match": match_no,
		"total_match": 3, "win": win, "loss": loss, "match_results": results,
		"days_left": 14, "finished": false}


func _spawn(ss: Node, league_state: Dictionary) -> Node:
	ss.data["league"] = league_state
	var packed = load("res://scenes/league.tscn")
	assert(packed != null, "league.tscn 加载失败")
	var inst = packed.instantiate()
	root.add_child(inst)
	await create_timer(0.3).timeout
	return inst


func _label(inst: Node, name: String) -> String:
	var n = inst.find_child(name, true, false)
	return String(n.text) if n != null else "<missing %s>" % name


func _button(inst: Node, name: String) -> String:
	var n = inst.find_child(name, true, false)
	return String(n.text) if n != null else "<missing %s>" % name


func _eq(got: String, want: String, what: String) -> void:
	assert(got == want, "%s：期望 %s，实际 %s" % [what, want, got])


func _has(got: String, want: String, what: String) -> void:
	assert(got.contains(want), "%s：期望含 %s，实际 %s" % [what, want, got])


## 对阵卡断言：对手名 / BATTLE 标签 / 双方排位与评分 / 三格状态 / 主按钮。
func _assert_match_page(inst: Node, opp_name: String, tag: String, p_rank: int, o_rank: int,
		p_rating: int, o_rating: int, cell_marks: Array) -> void:
	_eq(_label(inst, "PlayerNameLabel"), "你", "对阵卡左名字")
	_eq(_label(inst, "OpponentNameLabel"), opp_name, "对阵卡右名字")
	_has(_label(inst, "PlayerRankLabel"), str(p_rank) if p_rank != 99 else "暂无排名", "玩家排位")
	_has(_label(inst, "PlayerRatingLabel"), str(p_rating), "玩家评分")
	_has(_label(inst, "OpponentRankLabel"), str(o_rank) if o_rank > 0 else "暂无排名", "对手排位")
	_has(_label(inst, "OpponentRatingLabel"), str(o_rating), "对手评分")
	_eq(_label(inst, "BattleTag"), tag, "BATTLE 标签")
	assert(inst.find_child("RecordTitle", true, false) != null, "联赛记录标题缺失")
	assert(inst.find_child("PlayerFlag", true, false) != null, "玩家旗缺失")
	assert(inst.find_child("OpponentFlag", true, false) != null, "对手旗缺失")
	for i in cell_marks.size():
		var cell = inst.find_child("RecordCell%d" % i, true, false)
		assert(cell != null, "第 %d 格记录缺失" % (i + 1))
		_eq(String(cell.get_meta("mark", "")), String(cell_marks[i]), "第 %d 格状态" % (i + 1))
	assert(inst.find_child("RecordCell%d" % cell_marks.size(), true, false) == null,
		"不应有第 %d 格" % (cell_marks.size() + 1))
	_eq(_button(inst, "BattleButton"), "推进至赛日（14 天）", "主按钮（保留 BattleButton 接线名）")
	_has(_label(inst, "Status"), opp_name, "状态栏对手")
