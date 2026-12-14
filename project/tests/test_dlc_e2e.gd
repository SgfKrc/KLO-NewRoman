extends SceneTree
## DLC-1《魔幻神罗》全流程端到端测试（E2E）
##   godot --headless --path <project> --script res://tests/test_dlc_e2e.gd
##
## 与 7 个 DLC 单点测试的分工：单点测试各守一段（Overlay 结构 / 任务叙事 / 入口开关 /
## 地图显示名 / 成就 / 十杰 / 终幕），本文件只跑「一条龙」——从新档勾上 DLC 开始，
## 依次走通 联赛 → 加冕决战 → 终局触发 → D7 → 终局面板，每一步都用**真实入口**：
##
##   E1 boot        新档 + dlc_enabled="magna_germania" → ContentDB.load_dlc() 生效 + 主菜单开关态
##   E2 league      LeagueSystem 打满 T3（king）7 场 → 第 1 名 → 场景 _finish → resolve_climax_boss
##   E3 climax      真实战斗上下文 → GameState.apply_battle_result(source=climax) → 回场结算 → M8
##   E4 endgame     EndGameSystem.should_trigger(+climax_won) / build_snapshot / 评级 / climax_summary / 终局面板
##   E5 d7          剧情锁（未加冕拒绝 → 加冕后解锁）→ 6 房真实结算通关 → M9
##   E6 tension     任务胜利 / 领地占领两条真实回写链路 → imperial_tension（含 ±100 钳制）
##   E7 dlc_off     DLC 关闭：同一套流程逐段回到原版（层名 / 无 climax 键 / 无按钮 / 无剧情锁 / 钩子 no-op）
##
## 设计依据：docs/dlc-magna-germania.md §4.1 Final / §4.3 / §5.4 / §5.6 / §6 / §6.2

const LEAGUE_PATH := "res://data/league.json"
const END_GAME_PATH := "res://data/end_game.json"
const DUNGEON_PATH := "res://data/dungeon.json"
const ACH_PATH := "res://data/achievements.json"
const LOCATIONS_PATH := "res://data/locations.json"

const DLC_ID := "magna_germania"
const DLC7 := "dungeon7"

const LeagueSystem := preload("res://scripts/systems/league_system.gd")
const DungeonSystem := preload("res://scripts/systems/dungeon_system.gd")
const DlcSystem := preload("res://scripts/systems/dlc_system.gd")
const EGS := preload("res://scripts/systems/end_game_system.gd")

var lg_data: Dictionary = {}
var eg_data: Dictionary = {}
var dg_data: Dictionary = {}
var ach_data: Dictionary = {}
var loc_data: Dictionary = {}

var save: Node
var cdb: Node
var gs: Node

var _fails := 0
## 跨段落传递的场景实例（E2 → E3 用同一个联赛场景）
var _lg: Node = null


func _initialize() -> void:
	lg_data = _load(LEAGUE_PATH)
	eg_data = _load(END_GAME_PATH)
	dg_data = _load(DUNGEON_PATH)
	ach_data = _load(ACH_PATH)
	loc_data = _load(LOCATIONS_PATH)
	for pair: Array in [[LEAGUE_PATH, lg_data], [END_GAME_PATH, eg_data], [DUNGEON_PATH, dg_data]]:
		if (pair[1] as Dictionary).is_empty():
			push_error("[TEST] 基础数据缺失：%s" % String(pair[0]))
			quit(1)
			return
	_run_async()


func _run_async() -> void:
	await process_frame
	save = root.get_node_or_null("SaveSystem")
	cdb = root.get_node_or_null("ContentDB")
	gs = root.get_node_or_null("GameState")
	if save == null or cdb == null or gs == null:
		push_error("[TEST] autoload 缺失（SaveSystem / ContentDB / GameState）")
		quit(1)
		return
	await _e1_boot()
	await _e2_league_to_champion()
	await _e3_climax_battle()
	await _e4_endgame()
	await _e5_d7()
	await _e6_tension()
	await _e7_dlc_off()
	_teardown()
	root.get_node("AudioBus").stop_bgm()
	await create_timer(0.25).timeout
	if _fails > 0:
		print("[TEST] dlc_e2e FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] dlc_e2e ALL PASS")
	quit()


# ══════════════════════════════════════════════════════════════
# E1 新档 + DLC 开关：ContentDB.load_dlc() 生效
# ══════════════════════════════════════════════════════════════

func _e1_boot() -> void:
	save.new_game(0)
	_eq(String(save.data.get("dlc_enabled", "")), "", "新档 dlc_enabled 默认为空（原版）")
	assert(not cdb.load_dlc(), "新档 load_dlc() 应为 false")
	assert((cdb.get_dlc() as Dictionary).is_empty(), "未启用时 get_dlc() 为空字典")
	_eq(cdb.climax_boss(), "", "未启用时无加冕决战 Boss")

	# ── 打开：dlc_enabled 命中 _meta.dlc_id ──
	save.data["dlc_enabled"] = DLC_ID
	assert(cdb.load_dlc(), "dlc_enabled 命中 → load_dlc() 生效")
	var view: Dictionary = cdb.get_dlc()
	if view.is_empty():
		_fails += 1
		push_error("[TEST][FAIL] 生效后 get_dlc() 不应为空")
	var meta: Dictionary = view.get("_meta", {})
	_eq(String(meta.get("dlc_id", "")), DLC_ID, "生效视图 _meta.dlc_id")
	_eq(String(meta.get("title", "")), "魔幻神罗：大选帝侯", "生效视图标题")
	_eqi(cdb.elector_ids().size(), 7, "七选帝侯 7 席")
	_eq(String(", ".join(cdb.elector_ids())), "bavaria, brandenburg, mainz, cologne, trier, palatinate, saxony",
		"选帝侯按 seat 升序")
	_eq(String(cdb.get_elector("bavaria").get("name_zh", "")), "马克西米利安一世",
		"巴伐利亚选帝侯显示名")
	_eq(String((view.get("endgame_climax", {}) as Dictionary).get("final_dungeon_id", "")), DLC7,
		"终幕遗迹 = dungeon7")
	_eqi(int((view.get("world_state", {}) as Dictionary).get("starting_year", 0)), 1617,
		"DLC 起始年 1617")
	assert(cdb.is_dlc_enabled(), "is_dlc_enabled() = true")

	# ── 未知 id / 显式传参不生效 ──
	assert(not cdb.load_dlc("unknown_dlc"), "未知 dlc id → 不生效")
	assert((cdb.get_dlc() as Dictionary).is_empty(), "未知 id → 视图为空")
	assert(cdb.load_dlc(), "重新按存档判定 → 恢复生效")

	# ── 主菜单开关态（DlcToggle / DlcHint）──
	var mm: Node = await _spawn("res://scenes/main_menu.tscn")
	var tog = mm.find_child("DlcToggle", true, false)
	if tog is Button:
		_eq(String((tog as Button).text), "魔幻神罗 DLC：开启", "主菜单开关文案 = 开启")
		assert(bool((tog as Button).button_pressed), "主菜单开关应处于勾选态")
	else:
		_fail("缺主菜单节点 DlcToggle")
	var hint = mm.find_child("DlcHint", true, false)
	if hint is Label:
		_has(String((hint as Label).text), "七选帝侯角逐", "扩展提示应说明新游戏将开启的内容")
	else:
		_fail("缺主菜单节点 DlcHint")
	mm.call("set_dlc_enabled", false)
	assert(not cdb.is_dlc_enabled(), "取消勾选 → 覆盖层关闭")
	if tog is Button:
		_eq(String((tog as Button).text), "魔幻神罗 DLC：未启用", "取消后开关文案")
	if hint is Label:
		_has(String((hint as Label).text), "原版内容", "取消后提示行 = 原版内容")
	mm.call("set_dlc_enabled", true)
	assert(cdb.is_dlc_enabled(), "重新勾选 → 覆盖层恢复生效")
	mm.queue_free()
	await create_timer(0.12).timeout
	print("[TEST] dlc_e2e boot ok (新档原版 → 勾选生效 → 7 选帝侯 / 主菜单开关态)")


# ══════════════════════════════════════════════════════════════
# E2 联赛推进：T3（king）7 场第 1 名 → 加冕决战 Boss 判定
# ══════════════════════════════════════════════════════════════

func _e2_league_to_champion() -> void:
	save.new_game(0)
	_set_dlc(true)

	var ids: Array = lg_data.get("league_ids", [])
	_eqi(ids.size(), 4, "联赛 4 层")
	_eq(String(ids[3]), "king", "最终层 = king（T3 七选帝侯角逐）")

	# ── 系统层：直接结算到第 4 层第 1 名 ──
	var st: Dictionary = LeagueSystem.new_season(3, lg_data)
	_eq(String(st.get("league_id", "")), "king", "第 4 层 league_id")
	_eqi(int(st.get("total_match", 0)), 7, "T3 共 7 场")
	for i in 7:
		st = LeagueSystem.advance_day(st, lg_data, st.days_left)
		var r: Dictionary = LeagueSystem.resolve_match(st, true, lg_data)
		if not bool(r.get("ok", false)):
			_fail("第 %d 场结算失败：%s" % [i + 1, String(r.get("reason", ""))])
			break
		st = r["state"]
	assert(LeagueSystem.is_season_complete(st, lg_data), "7 场全胜 → 赛季打满")
	_eqi(int(st.get("win", 0)), 7, "7 胜 0 负")
	var fin: Dictionary = LeagueSystem.finish_season(st, 1, lg_data)
	if not bool(fin.get("ok", false)):
		_fail("第 1 名赛季结算失败：%s" % String(fin.get("reason", "")))
		return
	_eqi(int(fin.get("rank", 0)), 1, "最终名次 = 1")
	assert(bool(fin.get("promoted", false)), "第 1 名晋级（king min_ranking = 1）")
	var fin_state: Dictionary = fin["state"]
	_eqi(int(fin_state.get("total_league_passed", 0)), 1, "TotalLeaguePassed = 1")
	assert(bool(fin_state.get("complete_one_league", false)), "CompleteOneLeague = true")
	_eqi(int(fin_state.get("league_repeat", 0)), 1, "最终层通关 → league_repeat +1")

	# ── 写进存档（未结算态），交给联赛场景做真实结算 ──
	save.data["imperial_tension"] = -25
	save.data["league"] = {
		"league_id": "king", "league_index": 3, "current_match": 7, "total_match": 7,
		"win": 7, "loss": 0, "unknown": 0, "ranking_points": 700,
		"total_league_passed": 0, "complete_one_league": false, "league_repeat": 0,
		"season_day": 0, "days_left": 28, "last_rank": 0, "finished": false,
		"match_results": ["win", "win", "win", "win", "win", "win", "win"],
	}
	var lg: Node = await _spawn("res://scenes/league.tscn")

	# 层名 / 对手名走 Overlay（§4.2）
	var view: Dictionary = LeagueSystem.apply_dlc_overrides(lg_data, cdb.get_dlc())
	var king: Dictionary = (view.get("leagues", {}) as Dictionary).get("king", {})
	_eq(String(king.get("display_name", "")), "七选帝侯角逐", "DLC 开：T3 层名 = 七选帝侯角逐")
	_has(String(lg.call("_league_zh", "king", "")), "七选帝侯", "场景层名显示七选帝侯角逐")
	var gens: Array = king.get("generals", [])
	_eqi(gens.size(), 7, "T3 七场 = 七支选帝侯代表军团")
	_eq(String((gens[0] as Dictionary).get("name", "")), "Kronberg", "第 1 场代表 Kronberg")
	_eq(String((gens[6] as Dictionary).get("name", "")), "蒂利伯爵", "第 7 场代表 蒂利伯爵")

	# 结算第 1 名 → 场景内 resolve_climax_boss 判定 Boss（张力 -25 偏南 → 北方勃兰登堡）
	lg.call("_finish", 1)
	var saved_league: Dictionary = save.data.get("league", {})
	assert(bool(saved_league.get("finished", false)), "场景结算后存档 finished = true")
	_eqi(int(saved_league.get("last_rank", 0)), 1, "存档 last_rank = 1")
	var rec: Dictionary = save.data.get(DlcSystem.CLIMAX_KEY, {})
	if rec.is_empty():
		_fail("T3 第 1 名后应写入 save[climax] 判定")
	else:
		_eq(String(rec.get("boss", "")), "brandenburg", "张力 -25（偏南）→ 北方勃兰登堡为 Boss")
		_eq(String(rec.get("name", "")), "格奥尔格·威廉·冯·霍亨索伦", "Boss 显示名")
		assert(bool(rec.get("resolved", false)), "climax.resolved = true")
		_has(String(rec.get("rule", "")), "偏南", "判定规则说明偏南")

	# 加冕入口
	lg.call("_render_page")
	assert(bool(lg.call("_climax_available")), "T3 第 1 名 → 加冕决战入口可用")
	var btn = lg.find_child("ClimaxButton", true, false)
	if btn is Button:
		_eq(String((btn as Button).text), "加冕决战", "主按钮 = 加冕决战")
	else:
		_fail("DLC 开：应建 ClimaxButton")
	_eq(String(lg.call("climax_boss")), "brandenburg", "climax_boss() = 已判定 Boss")
	_has(lg.find_child("OpponentNameLabel", true, false).text, "格奥尔格·威廉", "加冕对阵卡显示实际对手")
	_has(lg.find_child("OpponentRankLabel", true, false).text, "北方双远程", "北方编成战前可见")
	_lg = lg
	print("[TEST] dlc_e2e league ok (T3 7 场第 1 名 → 张力 -25 判定勃兰登堡 / ClimaxButton)")


# ══════════════════════════════════════════════════════════════
# E3 加冕决战：真实战斗上下文 → GameState 回写 → 回场结算 → M8
# ══════════════════════════════════════════════════════════════

func _e3_climax_battle() -> void:
	var lg: Node = _lg
	if lg == null or not is_instance_valid(lg):
		_fail("E2 的联赛场景不可用（无法继续加冕决战）")
		return
	var boss := String(lg.call("climax_boss"))
	_eq(String(boss), "brandenburg", "加冕决战 Boss = 勃兰登堡")

	# ── 战斗上下文（Final 场编成）──
	var ctx: Dictionary = lg.call("_build_climax_context", boss)
	_eq(String(ctx.get("source", "")), "climax", "战斗来源 = climax")
	_eqi((ctx.get("enemies", []) as Array).size(), 5, "加冕决战敌军 5 体")
	var meta: Dictionary = ctx.get("meta", {})
	_eq(String(meta.get("climax_boss", "")), boss, "meta.climax_boss")
	_eq(String(ctx.get("return_scene", "")), "res://scenes/league.tscn", "回场场景 = league")
	_has(String(ctx.get("label", "")), "格奥尔格·威廉", "战斗标题含 Boss 显示名")
	_has(String(ctx.get("detail", "")), "加冕决战", "战斗说明标明加冕决战")

	# ── 真实结算：GameState.apply_battle_result（source=climax → _writeback_climax）──
	gs.set("battle_context", ctx)
	var res: Dictionary = gs.apply_battle_result(true)
	_eq(String(res.get("source", "")), "climax", "apply_battle_result 来源 = climax")
	assert(bool(res.get("win", false)), "结算摘要 win = true")
	_has(String(res.get("note", "")), "加冕决战胜利", "结算备注 = 加冕决战胜利")
	assert(DlcSystem.climax_won(save.data), "胜利 → save.climax_won = true")
	var saved: Dictionary = save.data.get(DlcSystem.CLIMAX_KEY, {})
	_eq(String(saved.get("boss", "")), boss, "climax.boss 保持")
	assert(bool(saved.get("won", false)), "climax.won = true")

	# ── 回场：重建场景 → _consume_battle_result → _on_climax_settled（补记录 + M8）──
	lg.queue_free()
	await create_timer(0.2).timeout
	var lg2: Node = await _spawn("res://scenes/league.tscn")
	var lastr: Dictionary = gs.get("last_battle_result")
	assert(lastr.is_empty(), "回场消费后 last_battle_result 应清空（不重复结算）")
	var rec: Dictionary = save.data.get(DlcSystem.CLIMAX_KEY, {})
	assert(bool(rec.get("resolved", true)), "回场后 climax.resolved = true")
	assert(bool(rec.get("won", false)), "回场后 climax.won = true")
	_eq(String(rec.get("last_result", "")), "win", "climax.last_result = win")
	_has(String(rec.get("name", "")), "霍亨索伦", "climax.name 补全 Boss 显示名")
	_eqi(int(rec.get("tension", 999)), -25, "climax.tension 记录 -25")
	_eq(String(rec.get("side", "")), "south", "climax.side = south")

	# M8「大选帝侯」
	var ast: Dictionary = save.data.get("achievements_state", {})
	if ast.has("M8"):
		assert(bool((ast["M8"] as Dictionary).get("is_achieved", false)), "加冕胜利解锁 M8「大选帝侯」")
	else:
		_fail("加冕胜利后 achievements_state 应含 M8")

	# 已胜 → 入口关闭 + 主按钮变「前往终局面板」
	assert(not bool(lg2.call("_climax_available")), "已胜 → 加冕入口关闭")
	lg2.call("_render_page")
	var ebtn = lg2.find_child("EndGameButton", true, false)
	if ebtn is Button:
		_eq(String((ebtn as Button).text), "前往终局面板", "加冕后主按钮 = 前往终局面板")
	else:
		_fail("已加冕：应建 EndGameButton")
	assert(lg2.find_child("ClimaxButton", true, false) == null, "已加冕：不再显示 ClimaxButton")
	_lg = lg2
	print("[TEST] dlc_e2e climax ok (Final 编成 → apply_battle_result → 回场 resolved → M8)")


# ══════════════════════════════════════════════════════════════
# E4 终局：should_trigger(+climax_won) / 评级 / 态势总结 / 终局面板
# ══════════════════════════════════════════════════════════════

func _set_a_rank_save() -> void:
	save.new_game(0)
	var lib := {}
	for k in loc_data.keys():
		var key := String(k)
		if key.begins_with("village_") or key.begins_with("town_") \
				or key.begins_with("city_") or key.begins_with("capital_"):
			lib[key] = {"liberated": true, "source": "map"}
	save.data["locations"] = lib
	save.data["upgrade_facility"] = {"admin": 3, "training": 3, "battle": 3, "quest": 3}
	save.data["upgraded_classes"] = 25
	save.data["quest_rep_points"] = 12
	save.data["unique_characters"] = 2
	save.data["gold"] = 250000
	save.data["kurestal"] = 0
	save.data["difficulty"] = 0
	save.data["day"] = 1
	var st := {}
	for code: String in ((ach_data.get("achievements", {}) as Dictionary).keys()):
		st[code] = {"count": 1.0, "is_achieved": true, "achieved_time": "1/1/1"}
	save.data["achievements_state"] = st
	save.data["league"] = {
		"league_id": "king", "league_index": 3, "current_match": 7, "total_match": 7,
		"win": 7, "loss": 0, "unknown": 0, "ranking_points": 700,
		"total_league_passed": 1, "complete_one_league": true, "league_repeat": 1,
		"season_day": 0, "days_left": 28, "last_rank": 1, "finished": true,
		"match_results": ["win", "win", "win", "win", "win", "win", "win"],
	}
	save.data[DlcSystem.TENSION_KEY] = -25
	save.data[DlcSystem.CLIMAX_WON_KEY] = true
	save.data[DlcSystem.CLIMAX_KEY] = {
		"boss": "brandenburg", "name": "格奥尔格·威廉·冯·霍亨索伦",
		"tension": -25, "side": "south", "resolved": true, "won": true, "last_result": "win"}


func _known_location_ids() -> Array:
	var out: Array = []
	for k in loc_data.keys():
		var key := String(k)
		if key.begins_with("village_") or key.begins_with("town_") \
				or key.begins_with("city_") or key.begins_with("capital_"):
			out.append(key)
	return out


func _snapshot_ctx() -> Dictionary:
	return {
		"total_locations": _known_location_ids().size(),
		"known_location_ids": _known_location_ids(),
		"achievement_codes": AchievementSystem.apply_dlc_achievements(ach_data, cdb.get_dlc()).achievements.keys(),
	}


func _e4_endgame() -> void:
	_set_a_rank_save()
	_set_dlc(true)
	var snap: Dictionary = EGS.build_snapshot(save.data, eg_data, _snapshot_ctx())
	assert(bool(snap.get("climax_won", false)), "快照带 climax_won = true")
	_eq(String(snap.get("dlc_enabled", "")), DLC_ID, "快照带 dlc_enabled")
	assert(bool(snap.get("league_complete", false)), "快照 league_complete = true")
	_eqi(int(snap.get("total_league_passed", 0)), 1, "快照 TotalLeaguePassed = 1")

	# ── 触发：DLC 追加 climax_won ──
	var trig: Dictionary = EGS.should_trigger(snap, eg_data, EGS.dlc_requirements(true))
	assert(bool(trig.get("ok", false)), "T3 第 1 + 加冕决战胜利 → 终局触发")
	var no_win: Dictionary = snap.duplicate(true)
	no_win["climax_won"] = false
	var trig2: Dictionary = EGS.should_trigger(no_win, eg_data, EGS.dlc_requirements(true))
	assert(not bool(trig2.get("ok", true)), "缺 climax_won → 终局不触发")
	if (trig2.get("unmet", []) as Array).has("climax_won"):
		_eqi((trig2.get("unmet", []) as Array).size(), 1, "只差 climax_won（原版两条已满足）")
	else:
		_fail("unmet 应含 climax_won")

	var comp: Dictionary = EGS.compute(snap, eg_data)
	assert(bool(comp.get("ok", false)), "评级结算 ok")
	_eq(String((comp.get("rating", {}) as Dictionary).get("rank", "")), "A", "构造档 = A 级")
	_eqi(int(comp.get("score", 0)), 9043, "独特角色 2/10，名人堂 54/64")
	assert(bool(comp.get("complete", false)), "7 项权重全部解出（complete）")

	# ── 帝国分裂态势总结（§5.4）──
	var sm: Dictionary = DlcSystem.climax_summary(save.data, cdb.get_dlc())
	assert(bool(sm.get("ok", false)), "态势总结 ok")
	_eqi(int(sm.get("tension", 0)), -25, "态势总结张力 -25")
	_eq(String(sm.get("side", "")), "south", "张力 < 0 → south")
	_has(String(sm.get("side_zh", "")), "极南", "倾向文案 = 极南")
	var votes: Dictionary = sm.get("votes", {})
	_eqi(int(votes.get("south", 0)), 4, "南方 4 票")
	_eqi(int(votes.get("north", 0)), 3, "北方 3 票")
	var clim: Dictionary = sm.get("climax", {})
	assert(bool(clim.get("won", false)), "态势总结带加冕结果（已胜）")
	_eq(String(clim.get("boss", "")), "brandenburg", "加冕对手 = 勃兰登堡")
	_has(String(sm.get("verdict_zh", "")), "帝国一分为二", "判词 = 和约已死，帝国一分为二")

	# ── 终局面板场景 ──
	var eg: Node = await _spawn("res://scenes/end_game.tscn")
	var result: Dictionary = eg.get("_result")
	_eqi(result.score, comp.score, "场景与独立计算的终局总分一致")
	_eq(String((result.get("rating", {}) as Dictionary).get("rank", "")), "A",
		"终局面板评级 = A（与系统层一致）")
	var row = eg.find_child("DlcButtons", true, false)
	if row == null:
		_fail("DLC 开：应建 DlcButtons 容器")
	else:
		_eqi(row.get_child_count(), 7, "终局面板 7 按钮（§5.4）")
	var sit = eg.find_child("DlcSituationText", true, false)
	if sit is Label:
		_has(String((sit as Label).text), "帝国张力", "态势总结含帝国张力")
		_has(String((sit as Label).text), "已胜", "态势总结含加冕已胜")
	else:
		_fail("缺 DlcSituationText")
	var todo = eg.find_child("DlcFreezeTodo", true, false)
	if todo is Label:
		var tt := String((todo as Label).text)
		# dlc-freeze-art 已产出插画：显示「插画：<path>」；素材未接入时仍标 TODO —— 两种状态都接受
		if not (tt.contains("插画") or tt.contains("TODO")):
			_fail("定格插画记录既无插画也无 TODO")
	else:
		_fail("缺 DlcFreezeTodo")

	# M10「三十年风暴前夜」（rank=A）+ 存档锁于内战前夜
	var ast: Dictionary = save.data.get("achievements_state", {})
	if ast.has("M10"):
		assert(bool((ast["M10"] as Dictionary).get("is_achieved", false)), "A 级结算解锁 M10")
	else:
		_fail("A 级终局结算后应含 M10")
	var egs_save: Dictionary = save.data.get("end_game", {})
	assert(bool(egs_save.get("civil_war_lock", false)), "结算后 civil_war_lock = true")
	_eq(String(egs_save.get("civil_war_chapter", "")), "eve_of_civil_war", "锁定章节")
	eg.queue_free()
	await create_timer(0.12).timeout
	print("[TEST] dlc_e2e endgame ok (+climax_won 触发 / A 级 / 态势总结 / 7 按钮 / M10)")


# ══════════════════════════════════════════════════════════════
# E5 D7 布拉格皇城炼金地宫：剧情锁 → 解锁 → 6 房通关 → M9
# ══════════════════════════════════════════════════════════════

func _e5_d7() -> void:
	save.new_game(0)
	_set_dlc(true)
	save.data.erase(DlcSystem.CLIMAX_WON_KEY)

	# ── A. 未加冕：剧情锁未达成，进战斗 / 解锁都被拦 ──
	var dg: Node = await _spawn("res://scenes/dungeon.tscn")
	dg.call("_select", DLC7)
	var d: Dictionary = dg.get("_data")
	var info: Dictionary = DungeonSystem.info_of(d, DLC7)
	_eq(String(info.get("title", "")), "布拉格皇城炼金地宫", "DLC 开：D7 = 布拉格皇城炼金地宫")
	_eqi(int(info.get("room_number", 0)), 6, "D7 = 6 室")
	_eqi(int(info.get("difficulty", 0)), 5, "D7 难度 ★5")
	_has(String(info.get("dlc_story_lock_zh", "")), "加冕", "D7 剧情锁 = 加冕后开启")
	assert(bool(dg.call("_story_locked", info)), "未加冕 → D7 剧情锁未达成")
	dg.call("_on_battle")
	_has(String((dg.get("_status") as Label).text), "剧情锁", "未加冕进入战斗被剧情锁拦下")
	dg.call("_on_unlock")
	_has(String((dg.get("_status") as Label).text), "剧情锁", "未加冕解锁也被剧情锁拦下")
	dg.queue_free()
	await create_timer(0.12).timeout

	# ── B. 加冕后：解锁可点，6 房走真实结算 ──
	save.data[DlcSystem.CLIMAX_WON_KEY] = true
	dg = await _spawn("res://scenes/dungeon.tscn")
	dg.call("_select", DLC7)
	assert(not bool(dg.call("_story_locked", DungeonSystem.info_of(dg.get("_data"), DLC7))),
		"加冕后 → D7 剧情锁达成")
	dg.call("_on_unlock")
	_has(String((dg.get("_status") as Label).text), "已解锁", "加冕后 D7 可解锁")
	dg.queue_free()
	await create_timer(0.12).timeout

	var dst: Dictionary = DungeonSystem.from_save(save.data.get("dungeon", null), dg_data)
	_eqi(DungeonSystem.progress_of(dst, DLC7), 0, "解锁后进度 = 0")
	for i in 6:
		gs.set("battle_context", gs.build_battle_context("dungeon", {
			"dungeon_id": DLC7, "room": i + 1, "return_scene": "res://scenes/dungeon.tscn"}))
		var r: Dictionary = gs.apply_battle_result(true)
		_eq(String(r.get("source", "")), "dungeon", "第 %d 房来源 = dungeon" % (i + 1))
	dst = DungeonSystem.from_save(save.data.get("dungeon", null), dg_data)
	_eqi(DungeonSystem.progress_of(dst, DLC7), 6, "6 房全胜 → 进度 6/6")
	assert(DungeonSystem.is_completed(dst, DLC7, dg_data), "D7 通关（progress == room_number）")

	# ── C. 重新进场景 → 成就事件 gutenberg_dungeon → M9 ──
	dg = await _spawn("res://scenes/dungeon.tscn")
	var ast: Dictionary = save.data.get("achievements_state", {})
	if ast.has("M9"):
		assert(bool((ast["M9"] as Dictionary).get("is_achieved", false)),
			"D7 通关 → M9「布拉格掷出窗外」")
	else:
		_fail("D7 通关后 achievements_state 应含 M9")
	dg.queue_free()
	await create_timer(0.12).timeout
	print("[TEST] dlc_e2e d7 ok (未加冕剧情锁 → 加冕后解锁 → 6 房真实结算 → M9)")


# ══════════════════════════════════════════════════════════════
# E6 南北张力：任务胜利 / 领地占领两条真实回写链路 + ±100 钳制
# ══════════════════════════════════════════════════════════════

## 造一条「到期可结算」的任务（active_quests 的 days_left <= 0 即 due）。
func _set_due_quest(qid: String) -> void:
	save.data["quests"] = {
		"active_quests": {qid: 0},
		"completed_quests": [],
		"reputation": {},
		"total_story": {},
	}


func _e6_tension() -> void:
	save.new_game(0)
	_set_dlc(true)
	save.data[DlcSystem.TENSION_KEY] = 0

	# ── A. 任务胜利（真实链路：GameState._writeback_quest → ContentDB.record_quest_tension）──
	_set_due_quest("royal_01")
	var qctx: Dictionary = gs.build_battle_context("quest", {"qid": "royal_01",
		"return_scene": "res://scenes/quest.tscn"})
	assert(not (qctx.get("enemies", []) as Array).is_empty(), "任务战斗编成非空")
	gs.set("battle_context", qctx)
	var qres: Dictionary = gs.apply_battle_result(true)
	_eq(String(qres.get("source", "")), "quest", "任务战斗来源 = quest")
	_eqi(int(save.data.get(DlcSystem.TENSION_KEY, 0)), -2,
		"帝国国教（royal，南）任务胜利 → 张力 -2（§4.3 每任务 ±2~3）")

	# 新教（golden，北）任务胜利 → 回到 0
	_set_due_quest("golden_01")
	gs.set("battle_context", gs.build_battle_context("quest", {"qid": "golden_01",
		"return_scene": "res://scenes/quest.tscn"}))
	gs.apply_battle_result(true)
	_eqi(int(save.data.get(DlcSystem.TENSION_KEY, 9)), 0, "新教任务胜利 → 张力 +2 → 回到 0")

	# 任务失败不计张力
	_set_due_quest("royal_01")
	gs.set("battle_context", gs.build_battle_context("quest", {"qid": "royal_01",
		"return_scene": "res://scenes/quest.tscn"}))
	gs.apply_battle_result(false)
	_eqi(int(save.data.get(DlcSystem.TENSION_KEY, 9)), 0, "任务失败不计张力（§4.3 只算胜利）")

	# ── B. 领地占领（真实链路：GameState._writeback_siege → ContentDB.record_territory_tension）──
	save.data["day"] = 5
	save.data["siege_points"] = {"city_03": {"state": "SIEGE", "siege_started_day": 1, "siege_end_day": 1}}
	gs.set("battle_context", gs.build_battle_context("siege", {"pid": "city_03",
		"return_scene": "res://scenes/siege.tscn"}))
	var sres: Dictionary = gs.apply_battle_result(true)
	_eq(String(sres.get("source", "")), "siege", "围城战斗来源 = siege")
	_eqi(int(save.data.get(DlcSystem.TENSION_KEY, 0)), 2,
		"攻占北方领地（city_03 bloc=north）→ 张力 +2")
	assert(bool((save.data.get("locations", {}) as Dictionary).has("city_03")),
		"围城攻占写入领地事实源 locations")

	# 中立（free）领地攻占不推张力（village_01 bloc=free）
	save.data["siege_points"] = {"village_01": {"state": "SIEGE", "siege_started_day": 1, "siege_end_day": 1}}
	gs.set("battle_context", gs.build_battle_context("siege", {"pid": "village_01",
		"return_scene": "res://scenes/siege.tscn"}))
	gs.apply_battle_result(true)
	_eqi(int(save.data.get(DlcSystem.TENSION_KEY, 9)), 2, "中立领地（bloc=free）→ 张力不变")

	# ── C. 边界钳制（钩子层，直接给 save 字典，避免反复跑战斗）──
	var top := {DlcSystem.TENSION_KEY: 99}
	var r1: Dictionary = cdb.record_quest_tension(top, "golden", true)
	if bool(r1.get("ok", false)):
		_eqi(int(top[DlcSystem.TENSION_KEY]), 100, "99 + 2 → 钳制到 +100")
		assert(bool(r1.get("clamped", false)), "钳制标记 clamped = true")
		_eqi(int(r1.get("applied", -1)), 1, "实际生效 +1")
	else:
		_fail("钩子应成功：%s" % String(r1.get("reason", "")))
	var r2: Dictionary = cdb.record_quest_tension(top, "golden", true)
	_eqi(int(top[DlcSystem.TENSION_KEY]), 100, "已在 +100 → 保持上限")
	if bool(r2.get("ok", false)):
		_eqi(int(r2.get("applied", -1)), 0, "上限处 applied = 0")
		_eq(String(r2.get("reason", "")), "at_limit", "上限处 reason = at_limit")
	else:
		_fail("上限处钩子仍应 ok（只是 applied=0）")

	var bot := {DlcSystem.TENSION_KEY: -99}
	var r3: Dictionary = cdb.record_bloc_tension(bot, "south", 2)
	if bool(r3.get("ok", false)):
		_eqi(int(bot[DlcSystem.TENSION_KEY]), -100, "-99 - 2 → 钳制到 -100")
		_eqi(int(r3.get("applied", 1)), -1, "实际生效 -1")
	else:
		_fail("bloc 钩子应成功：%s" % String(r3.get("reason", "")))

	# ── D. 张力 → 加冕决战 Boss 联动（§4.3）──
	_eq(String(cdb.climax_boss({DlcSystem.TENSION_KEY: 100})), "bavaria", "张力 +100（极北）→ 巴伐利亚")
	_eq(String(cdb.climax_boss({DlcSystem.TENSION_KEY: -100})), "brandenburg",
		"张力 -100（极南）→ 勃兰登堡")
	var neutral: Dictionary = cdb.climax_decision({DlcSystem.TENSION_KEY: 0})
	_eq(String(neutral.get("boss", "")), "bavaria", "张力 0 → 默认回落巴伐利亚")
	_has(String(neutral.get("todo", "")), "TODO", "张力 0 的裁决规则标 TODO（设计稿未给）")
	print("[TEST] dlc_e2e tension ok (任务 ±2 / 领地 ±2 / free 不变 / ±100 钳制 / Boss 联动)")


# ══════════════════════════════════════════════════════════════
# E7 DLC 关闭：同一套流程逐段回到原版
# ══════════════════════════════════════════════════════════════

func _e7_dlc_off() -> void:
	save.new_game(0)
	_set_dlc(false)
	assert(not cdb.is_dlc_enabled(), "关闭 → 覆盖层不生效")
	assert((cdb.get_dlc() as Dictionary).is_empty(), "关闭 → get_dlc() 为空")
	assert((EGS.dlc_requirements(false) as Array).is_empty(), "关闭 → 无 DLC 追加需求")

	# ── 联赛：T3 第 1 名 → 原版结算（无加冕按钮 / 无新存档键 / 原版层名）──
	assert(not save.data.has(DlcSystem.TENSION_KEY), "关闭：原版新档不带 imperial_tension 键")
	save.data["league"] = {
		"league_id": "king", "league_index": 3, "current_match": 7, "total_match": 7,
		"win": 7, "loss": 0, "unknown": 0, "ranking_points": 700,
		"total_league_passed": 0, "complete_one_league": false, "league_repeat": 0,
		"season_day": 0, "days_left": 28, "last_rank": 0, "finished": false,
		"match_results": ["win", "win", "win", "win", "win", "win", "win"],
	}
	var lg: Node = await _spawn("res://scenes/league.tscn")
	var plain: Dictionary = LeagueSystem.apply_dlc_overrides(lg_data, {})
	_eq(String((plain.get("leagues", {}) as Dictionary).get("king", {}).get("display_name", "")),
		"King's League", "关闭：T3 层名仍是原版 King's League")
	lg.call("_finish", 1)
	assert(lg.find_child("ClimaxButton", true, false) == null, "关闭：不建 ClimaxButton")
	assert(lg.find_child("EndGameButton", true, false) is Button, "关闭：冠军可以进入终局")
	assert(not bool(lg.call("_climax_available")), "关闭：加冕入口不可用")
	assert(not save.data.has(DlcSystem.CLIMAX_KEY), "关闭：不产生 climax 键")
	assert(not save.data.has(DlcSystem.CLIMAX_WON_KEY), "关闭：不产生 climax_won 键")
	assert(not DlcSystem.climax_won(save.data), "关闭：climax_won() = false")
	_eqi(int((save.data.get("league", {}) as Dictionary).get("last_rank", 0)), 1,
		"关闭：原版结算仍写 last_rank = 1")
	_eqi(int((save.data.get("league", {}) as Dictionary).get("total_league_passed", 0)), 1,
		"关闭：原版结算仍递增 TotalLeaguePassed")
	lg.queue_free()
	await create_timer(0.12).timeout

	# ── D7：原版 Truth And Dare，无剧情锁 ──
	var dg: Node = await _spawn("res://scenes/dungeon.tscn")
	dg.call("_select", DLC7)
	var info: Dictionary = DungeonSystem.info_of(dg.get("_data"), DLC7)
	_eq(String(info.get("title", "")), "Truth And Dare", "关闭：D7 仍是 Truth And Dare")
	assert(not info.has("dlc_story_lock_zh"), "关闭：D7 不带剧情锁字段")
	assert(not bool(dg.call("_story_locked", info)), "关闭：D7 不被剧情锁拦住")
	dg.queue_free()
	await create_timer(0.12).timeout

	# ── 终局：原版两条条件满足即触发（不看 climax_won）──
	var snap := {"league_complete": true, "total_league_passed": 1,
		"end_game_shown": false, "climax_won": false}
	assert(bool(EGS.should_trigger(snap, eg_data).get("ok", false)),
		"关闭：原版 2 条件满足 → 触发终局")
	var snap_win: Dictionary = {"league_complete": false, "total_league_passed": 0,
		"end_game_shown": false, "climax_won": true}
	assert(not bool(EGS.should_trigger(snap_win, eg_data).get("ok", true)),
		"关闭：原版条件不满足时 climax_won 也不能触发（原版口径）")

	# ── 张力钩子 no-op，且真实任务链路不产生 imperial_tension 键 ──
	var t := {DlcSystem.TENSION_KEY: 0}
	var r: Dictionary = cdb.record_quest_tension(t, "royal", true)
	assert(not bool(r.get("ok", true)), "关闭：任务张力钩子 no-op")
	_eq(String(r.get("reason", "")), "dlc_disabled", "关闭：reason = dlc_disabled")
	_eqi(int(t.get(DlcSystem.TENSION_KEY, -999)), 0, "关闭：save 未被改写")

	_set_due_quest("royal_01")
	gs.set("battle_context", gs.build_battle_context("quest", {"qid": "royal_01",
		"return_scene": "res://scenes/quest.tscn"}))
	var gold0 := int(save.data.get("gold", 0))
	var res: Dictionary = gs.apply_battle_result(true)
	assert(int(save.data.get("gold", 0)) > gold0, "关闭：任务胜利仍按原版发金")
	assert(not save.data.has(DlcSystem.TENSION_KEY), "关闭：任务胜利不写 imperial_tension")
	assert(not save.data.has(DlcSystem.CLIMAX_KEY), "关闭：任务胜利不写 climax")
	print("[TEST] dlc_e2e dlc_off ok (原版层名/无加冕入口/无新键/D7 不锁/原版终局条件/钩子 no-op)")


# ══════════════════════════════════════════════════════════════
# 工具
# ══════════════════════════════════════════════════════════════

func _teardown() -> void:
	save.data["dlc_enabled"] = ""
	save.data.erase(DlcSystem.CLIMAX_WON_KEY)
	save.data.erase(DlcSystem.CLIMAX_KEY)
	save.data.erase(DlcSystem.TENSION_KEY)
	cdb.load_dlc()
	save.new_game(0)
	save.save_game(0)
	if _lg != null and is_instance_valid(_lg):
		_lg.queue_free()


## 开 / 关 DLC（写存档键 + ContentDB 立即重判）。
func _set_dlc(on: bool) -> void:
	save.data["dlc_enabled"] = DLC_ID if on else ""
	cdb.load_dlc()


func _spawn(path: String) -> Node:
	var packed = load(path)
	if packed == null:
		_fail("场景加载失败：%s" % path)
		return null
	var inst = packed.instantiate()
	if inst == null:
		_fail("场景实例化失败：%s" % path)
		return null
	root.add_child(inst)
	await create_timer(0.25).timeout
	return inst


func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _fail(msg: String) -> void:
	_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _eq(got: String, want: String, what: String) -> void:
	if got == want:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s：期望 %s，实际 %s" % [what, want, got])


func _eqi(got: int, want: int, what: String) -> void:
	if got == want:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s：期望 %d，实际 %d" % [what, want, got])


func _has(got: String, want: String, what: String) -> void:
	if got.contains(want):
		return
	_fails += 1
	push_error("[TEST][FAIL] %s：期望含 %s，实际 %s" % [what, want, got])
