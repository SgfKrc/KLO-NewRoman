class_name LeagueSystem
extends RefCounted
## 联赛系统 —— 纯逻辑层，不依赖场景与数据源，可单测。
##
## 数据来源：
##   - data/league.json（四层：Village/City/Capital/King's League；数值取自同游戏 SWF 版
##     §_-9e§.as 的构造参数与 leagueAward 数组，见该文件 _meta）
##     · 每层首场间隔 `days_to_first_match`：village 14 / city 42 / capital 42 / king 42
##       （SWF 构造 §_-W2§(3,14,2)/§_-DP§(5,42,2)/§_-GQ§(5,42,2)/§_-Y2§(7,42,1)）——B11 已消费
##     · 首场之后每场间隔 = `constants.days_before_match` = 28（dump.cs LeagueManager.daysB4Match）
##   - docs/il2cpp-spec.md：LeagueManager 静态常量 daysB4Match=28、playerRanking=1、prevLeagueId=0
##   - data/save_schema.json：LeagueStatus{slot}{层} 三段「胜/负/?」、TotalLeaguePassed、LeagueRepeat
##
## 一季 = 一层联赛：打满 total_match 场 → 按最终名次拿 league_award 奖励 → 名次 <= min_ranking 则晋级。
## 状态 Dictionary（对齐存档键，snake_case）：
##   { league_id, league_index, current_match, total_match, win, loss, unknown,
##     ranking_points, total_league_passed, complete_one_league, league_repeat,
##     season_day, days_left, last_rank, finished }
##
## 未定项（材料未给出，不在代码里瞎补）：
##   - 赛季总天数（league.json constants.season_days = null）
##   - 每场联赛的 matchAward 金额（C# 侧运行时生成）；本实现用各层 bonus_for_win_*
##   - rating 增减公式（Ranking.Rating 初始 1000）

const DEFAULT_DAYS_BEFORE_MATCH := 28
const REWARD_RANK_MIN := 1
const REWARD_RANK_MAX := 4
const Achievements := preload("res://scripts/systems/achievement_system.gd")


## 某层首场间隔：层内 `days_to_first_match`（14/42/42/42）；缺字段时退回 28。
static func first_match_days(league_index: int, data: Dictionary) -> int:
	var ids: Array = data.get("league_ids", [])
	var idx: int = clampi(league_index, 0, maxi(0, ids.size() - 1))
	var lid: String = String(ids[idx]) if not ids.is_empty() else ""
	var league: Dictionary = (data.get("leagues", {}) as Dictionary).get(lid, {})
	var raw = league.get("days_to_first_match", null)
	if raw != null:
		return maxi(0, int(raw))
	return subsequent_days(data)


## 首场之后每场间隔：constants.days_before_match（原版 daysB4Match=28）。
static func subsequent_days(data: Dictionary) -> int:
	var c = data.get("constants", {})
	if c is Dictionary and (c as Dictionary).get("days_before_match", null) != null:
		return maxi(0, int((c as Dictionary)["days_before_match"]))
	return DEFAULT_DAYS_BEFORE_MATCH


## 倒计时来源说明（UI 展示用，不参与计算）。
static func interval_info(state: Dictionary, data: Dictionary) -> Dictionary:
	var idx := int(state.get("league_index", 0))
	return {
		"first_match_days": first_match_days(idx, data),
		"subsequent_days": subsequent_days(data),
		"days_left": int(state.get("days_left", 0)),
		"is_first_match": int(state.get("current_match", 0)) == 0,
	}


## 新赛季初始状态（data = league.json）
static func new_season(league_index: int, data: Dictionary) -> Dictionary:
	var ids: Array = data.get("league_ids", [])
	var idx: int = clampi(league_index, 0, maxi(0, ids.size() - 1))
	var lid: String = String(ids[idx]) if not ids.is_empty() else "village"
	var league: Dictionary = (data.get("leagues", {}) as Dictionary).get(lid, {})
	return {
		"league_id": lid,
		"league_index": idx,
		"current_match": 0,
		"total_match": int(league.get("total_match", 0)),
		"win": 0,
		"loss": 0,
		"unknown": 0,
		"ranking_points": 0,
		"total_league_passed": 0,
		"complete_one_league": false,
		"league_repeat": 0,
		"season_day": 0,
		# B11：首场用层内 days_to_first_match（village 14 / 其余 42），不再统一 28
		"days_left": first_match_days(idx, data),
		"last_rank": 0,
		"finished": false,
		# 逐场结果（"win"/"loss"）：联赛记录三格（1ST/2ND/3RD BATTLE）逐格点亮用。
		# 存档里没有这个键（save_schema 的 LeagueStatus 只有胜/负总数），局内新档写入。
		"match_results": [],
	}


static func from_save(saved: Variant, data: Dictionary) -> Dictionary:
	if not (saved is Dictionary) or not saved.has("league_id"):
		return new_season(0, data)
	var ids: Array = data.get("league_ids", [])
	var index := ids.find(saved.league_id)
	if index < 0:
		return new_season(0, data)
	var state := new_season(index, data)
	for key in state:
		if saved.get(key) == null or key in ["league_index", "total_match", "match_results"]:
			continue
		state[key] = int(saved[key]) if state[key] is int else saved[key]
	state.current_match = clampi(state.current_match, 0, state.total_match)
	if saved.get("days_left") == null and state.current_match > 0:
		state.days_left = subsequent_days(data)
	var results = saved.get("match_results")
	for index_played in state.current_match:
		var mark = results[index_played] if results is Array and index_played < results.size() else null
		state.match_results.append(mark if mark in ["win", "loss"] else "unknown")
	if state.finished:
		state.next_league_id = _next_id(saved, data)
	return state


static func is_final_champion(state: Dictionary) -> bool:
	var total := int(state.get("total_match", 7))
	return state.get("league_id", "") == "king" and bool(state.get("finished", false)) \
		and int(state.get("last_rank", 0)) == 1 and total > 0 and int(state.get("current_match", 0)) >= total


static func record_elector_wins(state: Dictionary, save: Dictionary, dlc: Dictionary, achievements: Dictionary) -> Array:
	if state.get("league_id") != "king" or dlc.is_empty():
		return []
	var slots: Dictionary = dlc.get("league_overrides", {}).get("king", {}).get("opponent_elector_slots", {})
	var events := []
	for slot in slots:
		if player_match_mark(state, int(slot)) != "win":
			continue
		match slots[slot]:
			"bavaria":
				events.append({"event": "bavaria_tilly_defeated", "ctx": {"elector": "bavaria"}})
			"brandenburg":
				events.append({"event": "brandenburg_schwarzenberg_defeated", "ctx": {"elector": "brandenburg"}})
	if events.is_empty():
		return []
	var merged := Achievements.apply_dlc_achievements(achievements, dlc)
	var result := Achievements.on_events(Achievements.load_state(merged, save), merged, events)
	if not result.advanced.is_empty():
		Achievements.save_state(result.state, save)
	return result.unlocked


static func league_of(state: Dictionary, data: Dictionary) -> Dictionary:
	return (data.get("leagues", {}) as Dictionary).get(String(state.get("league_id", "")), {})


## 赛前准备：推进天数，归零剩余天数
static func advance_day(state: Dictionary, data: Dictionary, days: int = 1) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	s["season_day"] = int(s.get("season_day", 0)) + maxi(0, days)
	s["days_left"] = maxi(0, int(s.get("days_left", 0)) - maxi(0, days))
	return s


## 打一场联赛。won = 是否胜利；返回 {ok, state, reward:{gold,kurestal}, match_no}
static func resolve_match(state: Dictionary, won: bool, data: Dictionary) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	if bool(s.get("finished", false)):
		return {"ok": false, "state": s, "reason": "season_finished", "reward": {}}
	var league: Dictionary = league_of(s, data)
	var total: int = int(league.get("total_match", s.get("total_match", 0)))
	if int(s.get("current_match", 0)) >= total:
		return {"ok": false, "state": s, "reason": "no_match_left", "reward": {}}
	if int(s.get("days_left", first_match_days(int(s.get("league_index", 0)), data))) > 0:
		return {"ok": false, "state": s, "reason": "match_not_due", "reward": {}}

	s["current_match"] = int(s.get("current_match", 0)) + 1
	var reward := {"gold": 0, "kurestal": 0}
	if won:
		s["win"] = int(s.get("win", 0)) + 1
		reward["gold"] = int(league.get("bonus_for_win_gold", 0))
		reward["kurestal"] = int(league.get("bonus_for_win_kurestal", 0))
		s["ranking_points"] = int(s.get("ranking_points", 0)) + int(data.get("ranking", {}).get("win_points", 0))
	else:
		s["loss"] = int(s.get("loss", 0)) + 1
		# 失败不扣奖励；rating 公式材料未给出 → 记 0 并留 TODO
		s["ranking_points"] = int(s.get("ranking_points", 0))
	# 逐场结果：联赛记录三格按「第几场」取用于界面，不覆盖存档既有总数。
	# 旧档（没有 match_results）前序场次补 "unknown"，保证第 i 格 = 第 i 场（不猜具体胜负）。
	var results: Array = s.get("match_results", [])
	var fresh: Array = []
	for v in results:
		fresh.append(String(v))
	while fresh.size() < int(s["current_match"]) - 1:
		fresh.append("unknown")
	fresh.append("win" if won else "loss")
	s["match_results"] = fresh
	# 首场之后的场次间隔 = daysB4Match 28（B11：首场已由 new_season 用 days_to_first_match 设置）
	s["days_left"] = subsequent_days(data)
	return {"ok": true, "state": s, "reward": reward, "match_no": int(s["current_match"])}


static func is_season_complete(state: Dictionary, data: Dictionary) -> bool:
	var league: Dictionary = league_of(state, data)
	var total: int = int(league.get("total_match", state.get("total_match", 0)))
	return total > 0 and int(state.get("current_match", 0)) >= total


## 赛季结算：rank = 最终名次（1..4）。
## 返回 {ok, state, reward:{gold,kurestal}, promoted, next_league_id, finished}
static func finish_season(state: Dictionary, rank: int, data: Dictionary) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	if bool(s.get("finished", false)):
		return {"ok": false, "state": s, "reason": "season_finished", "reward": {}, "promoted": false}
	if not is_season_complete(s, data):
		return {"ok": false, "state": s, "reason": "season_not_complete", "reward": {}, "promoted": false}
	var league: Dictionary = league_of(s, data)
	var clamped: int = clampi(rank, REWARD_RANK_MIN, REWARD_RANK_MAX)
	var award: Array = league.get("league_award", [])
	var reward := {"gold": 0, "kurestal": 0}
	if not award.is_empty():
		var entry: Dictionary = award[clampi(clamped, 1, award.size()) - 1]
		reward["gold"] = int(entry.get("gold", 0))
		reward["kurestal"] = int(entry.get("kurestal", 0))

	var min_rank: int = int(league.get("min_ranking", 0))
	var promoted: bool = min_rank > 0 and clamped <= min_rank
	s["last_rank"] = clamped
	s["finished"] = true

	s["next_league_id"] = _next_id(s, data)
	if promoted:
		s["total_league_passed"] = int(s.get("total_league_passed", 0)) + 1
		s["complete_one_league"] = true
		if s.next_league_id == s.league_id:
			s["league_repeat"] = int(s.get("league_repeat", 0)) + 1
	return {"ok": true, "state": s, "reward": reward, "promoted": promoted,
		"next_league_id": s["next_league_id"], "rank": clamped}


static func _next_id(state: Dictionary, data: Dictionary) -> String:
	var ids: Array = data.get("league_ids", [])
	if state.get("next_league_id") in ids:
		return state.next_league_id
	var current := String(state.get("league_id", ""))
	var index := ids.find(current)
	var rank := int(state.get("last_rank", 0))
	if state.get("finished", false) and rank > 0 and rank <= int(league_of(state, data).get("min_ranking", 0)) \
			and index >= 0 and index + 1 < ids.size():
		return ids[index + 1]
	return current


## 进入下一季（晋级或重打）：返回新状态
static func next_season(state: Dictionary, data: Dictionary) -> Dictionary:
	var ids: Array = data.get("league_ids", [])
	var next_idx := ids.find(_next_id(state, data))
	var fresh: Dictionary = new_season(next_idx, data)
	fresh["total_league_passed"] = int(state.get("total_league_passed", 0))
	fresh["complete_one_league"] = bool(state.get("complete_one_league", false))
	fresh["league_repeat"] = int(state.get("league_repeat", 0))
	return fresh


## 对齐 save_schema 的 LeagueStatus 三段字符串「胜/负/?」
static func status_string(state: Dictionary) -> String:
	return "%d/%d/%d" % [int(state.get("win", 0)), int(state.get("loss", 0)), int(state.get("unknown", 0))]


static func parse_status_string(text: String) -> Dictionary:
	var parts: PackedStringArray = text.split("/")
	var out := {"win": 0, "loss": 0, "unknown": 0}
	if parts.size() > 0:
		out["win"] = int(parts[0])
	if parts.size() > 1:
		out["loss"] = int(parts[1])
	if parts.size() > 2:
		out["unknown"] = int(parts[2])
	return out


## 联赛显示名（含下一层），供 UI 用。
## dlc 非空（DLC 开启时由 ContentDB.get_dlc() 给）→ 层名取 Overlay（§4.2）；为空则与原版完全一致。
static func league_names(state: Dictionary, data: Dictionary, dlc: Dictionary = {}) -> Dictionary:
	var view: Dictionary = apply_dlc_overrides(data, dlc)
	var league: Dictionary = league_of(state, view)
	var ids: Array = view.get("league_ids", [])
	var idx: int = int(state.get("league_index", 0))
	var next_name := ""
	if idx + 1 < ids.size():
		next_name = String((view.get("leagues", {}) as Dictionary).get(ids[idx + 1], {}).get("display_name", ""))
	return {
		"name": String(league.get("display_name", "")),
		"name_zh": String(league.get("display_name_zh", "")),
		"next_name": next_name,
	}


# ══════════════════════════════════════════════════════════════
# 联赛排名（LeagueRanking）—— 对阵页 / 结算页 / 排名表共用的派生数据
#
# 数据来源（写在 data/league.json 里，代码不硬编码名字与轮次）：
#   · 顶层 ranking.start_rating / win_rating / loss_rating —— 原版实拍逐值：
#     胜 1000→1100（+100）、负 1000→950（−50），初值 1000（§_-A7§.GRating）
#   · leagues[id].standings —— 本层 4 名参赛者（玩家 + 3 名对手）与对手互战剧本
#
# 玩家评分不进存档：由存档里的 win/loss 按公式派生 —— 对阵卡、结算页、排名表同源一份数据。
# ══════════════════════════════════════════════════════════════

static func ranking_config(data: Dictionary) -> Dictionary:
	var r = data.get("ranking", {})
	return r if r is Dictionary else {}


static func standings_config(state: Dictionary, data: Dictionary) -> Dictionary:
	var s = league_of(state, data).get("standings", {})
	return s if s is Dictionary else {}


## 评分 = 初值 + 胜×win_rating − 负×loss_rating（实拍：1000 / 1100 / 950）
static func rating_for(win: int, loss: int, data: Dictionary) -> int:
	var cfg := ranking_config(data)
	return (int(cfg.get("start_rating", 1000))
		+ win * int(cfg.get("win_rating", 100))
		- loss * int(cfg.get("loss_rating", 50)))


static func player_rating(state: Dictionary, data: Dictionary) -> int:
	return rating_for(int(state.get("win", 0)), int(state.get("loss", 0)), data)


## 单场评分变化：胜 +win_rating、负 −loss_rating（实拍 +100 / −50）
static func match_delta(won: bool, data: Dictionary) -> int:
	var cfg := ranking_config(data)
	return int(cfg.get("win_rating", 100)) if won else -int(cfg.get("loss_rating", 50))


## 对手在打过 rounds 轮之后的胜负。
## result_by_round[i] 语义："W"=该轮胜 / "L"=该轮负 / "-"=该轮与本玩家对战（对手战绩取玩家该场结果的反面）。
## 玩家的逐场结果读 match_results；旧档没有逐场记录时该轮只能不计（"unknown"）。
static func rival_record(state: Dictionary, rival: Dictionary, rounds: int) -> Dictionary:
	var win := 0
	var loss := 0
	var arr: Array = rival.get("result_by_round", [])
	for i in mini(rounds, arr.size()):
		var rec := String(arr[i]).to_upper()
		if rec == "W":
			win += 1
		elif rec == "L":
			loss += 1
		elif rec == "-":
			match player_match_mark(state, i):
				"win":
					loss += 1
				"loss":
					win += 1
	return {"win": win, "loss": loss}


## 玩家第 index 场（0 起）的结果："win" / "loss" / "unknown"（旧档）/ ""（还没打）。
static func player_match_mark(state: Dictionary, index: int) -> String:
	if index >= int(state.get("current_match", 0)):
		return ""
	var results: Array = state.get("match_results", [])
	if index < results.size():
		var v := String(results[index])
		return v if v in ["win", "loss"] else "unknown"
	return "unknown"


## 排名表 4 行：玩家 + 本层 standings.rivals（3 名对手）。
## 行 = {rank, name, is_player, win, loss, rating, rounds}；按评分降序、同分玩家优先、再按名字。
static func standings(state: Dictionary, data: Dictionary) -> Array:
	var rounds := int(state.get("current_match", 0))
	var cfg := standings_config(state, data)
	var rows: Array = []
	rows.append({
		"name": "",
		"is_player": true,
		"win": int(state.get("win", 0)),
		"loss": int(state.get("loss", 0)),
		"rating": player_rating(state, data),
		"rounds": rounds,
	})
	for rv in cfg.get("rivals", []):
		if not (rv is Dictionary):
			continue
		var rec := rival_record(state, rv, rounds)
		rows.append({
			"name": String(rv.get("name", "")),
			"is_player": false,
			"win": int(rec["win"]),
			"loss": int(rec["loss"]),
			"rating": rating_for(int(rec["win"]), int(rec["loss"]), data),
			"rounds": rounds,
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["rating"]) != int(b["rating"]):
			return int(a["rating"]) > int(b["rating"])
		if bool(a["is_player"]) != bool(b["is_player"]):
			return bool(a["is_player"])
		return String(a["name"]) < String(b["name"]))
	for i in rows.size():
		(rows[i] as Dictionary)["rank"] = i + 1
	return rows


## 玩家名次（1..4）；0 = 还没打过（对阵卡用占位，见 rank_display）。
static func player_rank(state: Dictionary, data: Dictionary) -> int:
	if int(state.get("current_match", 0)) <= 0:
		return 0
	for row: Dictionary in standings(state, data):
		if bool(row["is_player"]):
			return int(row["rank"])
	return 0


## 某名对手的名次（1..4）。不在 standings 名单里的将军（第 4 场及之后的追加对手）→ 0。
static func rival_rank(state: Dictionary, data: Dictionary, rival_name: String) -> int:
	if int(state.get("current_match", 0)) <= 0:
		return 0
	for row: Dictionary in standings(state, data):
		if not bool(row["is_player"]) and String(row["name"]) == rival_name:
			return int(row["rank"])
	return 0


## 对阵卡上显示的名次：未开打（0 场）用原版占位 —— 玩家 99（榜外）、对手 0（未定）。
static func rank_display(state: Dictionary, data: Dictionary, rival_name: String) -> int:
	var cfg := standings_config(state, data)
	if int(state.get("current_match", 0)) <= 0:
		if rival_name == "":
			return int(cfg.get("player_start_rank", 99))
		return int(cfg.get("rival_start_rank", 0))
	if rival_name == "":
		return player_rank(state, data)
	return rival_rank(state, data, rival_name)


## 联赛记录逐格状态（原版 1/2/3 三格，按层 total_match 取格数）。
## mark："win" / "loss" / "unknown"（旧档没有逐场记录）/ ""（还没打）
static func record_cells(state: Dictionary, data: Dictionary) -> Array:
	var total := int(league_of(state, data).get("total_match", state.get("total_match", 0)))
	var played := int(state.get("current_match", 0))
	var results: Array = state.get("match_results", [])
	var cells: Array = []
	for i in total:
		var mark := ""
		if i < played:
			mark = String(results[i]) if i < results.size() else "unknown"
		cells.append({"index": i, "no": i + 1, "mark": mark})
	return cells


# ══════════════════════════════════════════════════════════════
# DLC Overlay（docs/dlc-magna-germania.md §4.2 / §6.2）
#
# 原版 league.json 一个字节都不改：DLC 开启时由 ContentDB.get_dlc() 取覆盖层，
# 这里把「层显示名 + 对手/将军名」合并进**内存副本**，原 JSON 与入参字典都不被就地修改。
# dlc 为空（DLC 关闭）→ 原样返回入参，行为与 DLC 引入前完全一致（32 个既有测试不感知）。
#
# 只覆写显示名与名字，不碰数值：场次 3/5/5/7、晋级档位、league_award、评分公式
# 全部沿用原版（§4.1 明确保留）。
# ══════════════════════════════════════════════════════════════

## 把 DLC overlay.league_overrides 合并到联赛数据，返回新字典（纯函数，不写盘）。
## 合并范围：leagues[id].display_name / display_name_zh、
##           leagues[id].generals[i].name（strength 等原字段保留，不编造数值）、
##           leagues[id].standings.rivals[j].name（保证排名表与对阵卡同源）。
static func apply_dlc_overrides(league_data: Dictionary, dlc: Dictionary) -> Dictionary:
	if dlc.is_empty():
		return league_data
	var overrides = dlc.get("league_overrides", {})
	if not (overrides is Dictionary) or (overrides as Dictionary).is_empty():
		return league_data
	var out: Dictionary = league_data.duplicate(true)
	var leagues = out.get("leagues", {})
	if not (leagues is Dictionary):
		return out
	for lid in (overrides as Dictionary).keys():
		if String(lid).begins_with("_"):
			continue  # 覆盖层里的 _note_zh / _confidence 说明字段
		if not (leagues as Dictionary).has(lid):
			continue
		var ov = (overrides as Dictionary)[lid]
		if not (ov is Dictionary):
			continue
		var league: Dictionary = (leagues as Dictionary)[lid]
		if (ov as Dictionary).get("display_name", null) != null:
			league["display_name"] = String((ov as Dictionary)["display_name"])
		if (ov as Dictionary).get("display_name_zh", null) != null:
			league["display_name_zh"] = String((ov as Dictionary)["display_name_zh"])
		var opps: Array = (ov as Dictionary).get("opponents", [])
		if opps.is_empty():
			continue
		# generals：按序覆写名字（对手数 = 本层场次，§4.2）
		var gens: Array = league.get("generals", [])
		for i in mini(opps.size(), gens.size()):
			if gens[i] is Dictionary:
				(gens[i] as Dictionary)["name"] = opponent_name_of(opps[i])
		# standings.rivals：名字取 generals 前 3（否则排名表显示旧名、对阵卡显示 DLC 名）
		var standings = league.get("standings", {})
		if standings is Dictionary:
			var rivals: Array = (standings as Dictionary).get("rivals", [])
			for j in mini(3, mini(rivals.size(), opps.size())):
				if rivals[j] is Dictionary:
					(rivals[j] as Dictionary)["name"] = opponent_name_of(opps[j])
	out["_dlc_overlay_applied"] = true
	return out


## 覆盖层对手条目 → 显示名。支持字符串与 {name / name_zh} 两种写法。
static func opponent_name_of(entry: Variant) -> String:
	if entry is Dictionary:
		var d: Dictionary = entry as Dictionary
		return String(d.get("name", d.get("name_zh", "")))
	return String(entry)


## 第 index 场（0 起）的将军/对手名；DLC 开启时取 Overlay（§4.2 七选帝侯代表等）。
static func general_name(league_id: String, index: int, data: Dictionary, dlc: Dictionary = {}) -> String:
	var view: Dictionary = apply_dlc_overrides(data, dlc)
	var league: Dictionary = (view.get("leagues", {}) as Dictionary).get(league_id, {})
	var gens: Array = league.get("generals", [])
	if index < 0 or index >= gens.size() or not (gens[index] is Dictionary):
		return ""
	return String((gens[index] as Dictionary).get("name", ""))


## 本层全部对手名（按场次顺序）；DLC 开启时是 Overlay 的代表名单。
static func opponent_names(league_id: String, data: Dictionary, dlc: Dictionary = {}) -> Array:
	var view: Dictionary = apply_dlc_overrides(data, dlc)
	var league: Dictionary = (view.get("leagues", {}) as Dictionary).get(league_id, {})
	var out: Array = []
	for g in league.get("generals", []):
		if g is Dictionary:
			out.append(String((g as Dictionary).get("name", "")))
	return out

