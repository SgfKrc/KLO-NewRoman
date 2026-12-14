extends SceneTree
## DLC-1《魔幻神罗》第七步测试：内战前夜终幕
##   godot --headless --path <project> --script res://tests/test_dlc_climax.gd
##
## 设计依据：docs/dlc-magna-germania.md
##   §5.4 内战前夜收束（加冕决战 → D7 布拉格地宫 → 克雷格 → 南北光柱 → 定格插画 + 通牒 → 终局面板）
##   §5.6 D7 布拉格皇城炼金地宫（6 室 = 5 御林铁卫 + 克雷格 / 剧情锁 = 加冕后）
##   §6   终局接驳：触发改为「第 4 层第 1 + 加冕决战胜利」
##   §6.1 endgame_climax 段（final_dungeon_id / event / ending_rating_tiers）
##
## 覆盖：
##   1) D7 覆写数据段（relics[6] / endgame_climax / 8 档评级清单）
##   2) end_game_system：DLC 追加需求 climax_won（关闭时不追加）
##   3) DlcSystem：climax_won 记录 / climax_available / 帝国分裂态势总结
##   4) D7 场景：DLC 开 → 中文标题 + 6 室文案 + 剧情锁；关闭 → 原版 Truth And Dare 逐字不变
##   5) 加冕决战入口：T3 第 1 名 → ClimaxButton → 战斗上下文（Boss=climax_boss）→ 胜负结算
##   6) 终局面板：DLC 开 → 帝国分裂态势总结 + 定格插画占位（两封通牒 + TODO）+ 7 按钮 + M10
##   7) 关闭不变：无剧情锁 / 无加冕按钮 / 无 climax_won 键 / 无 DLC 面板节点

const EGS := preload("res://scripts/systems/end_game_system.gd")
const DlcSystem := preload("res://scripts/systems/dlc_system.gd")
const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")

const DLC_PATH := "res://data/dlc_magna_germania.json"
const DUNGEON_PATH := "res://data/dungeon.json"
const END_GAME_PATH := "res://data/end_game.json"
const ACH_PATH := "res://data/achievements.json"
const DLC_ID := "magna_germania"
const DLC7 := "dungeon7"

var dlc: Dictionary = {}
var plain_dungeon: Dictionary = {}
var eg_data: Dictionary = {}
var save: Node
var cdb: Node
var gs: Node
var _fails := 0


func _initialize() -> void:
	dlc = _load(DLC_PATH)
	plain_dungeon = _load(DUNGEON_PATH)
	eg_data = _load(END_GAME_PATH)
	assert(not dlc.is_empty(), "DLC 数据缺失：%s" % DLC_PATH)
	assert(not plain_dungeon.is_empty(), "dungeon.json 缺失")
	assert(not eg_data.is_empty(), "end_game.json 缺失")
	_test_d7_data()
	_test_dlc_requirements()
	_test_climax_record()
	_test_summary()
	_run_async()


func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


# ══════════════════════════════════════════════════════════════
# 1) 数据段：relics[6]（D7）/ endgame_climax / 8 档评级清单
# ══════════════════════════════════════════════════════════════

func _relic7() -> Dictionary:
	for entry in (dlc.get("relics", []) as Array):
		if entry is Dictionary and String((entry as Dictionary).get("id", "")) == DLC7:
			return entry
	return {}


func _test_d7_data() -> void:
	var r := _relic7()
	assert(not r.is_empty(), "relics 里应有 dungeon7（§5.6 D7 布拉格皇城炼金地宫）")
	_eq(String(r.get("name_zh", "")), "布拉格皇城炼金地宫", "D7 中文名（§5.6 表）")
	_eq(str(int(r.get("rooms", 0))), "6", "D7 = 6 室")
	_eq(str(int(r.get("difficulty", 0))), "5", "D7 难度 ★5")
	_eq(String(r.get("map_background", "")), "Catacombs", "D7 战斗背景 Catacombs")
	_eq(String(r.get("guardian_zh", "")), "暗影摄政克雷格", "D7 守护者 = 暗影摄政克雷格")
	var detail := String(r.get("rooms_detail_zh", ""))
	for guard: String in ["加里安", "杰沃特", "米迦勒", "谢罗姆", "奎雷斯", "克雷格"]:
		_has(detail, guard, "D7 六室说明应列出 %s" % guard)
	var hook := String(r.get("hook_zh", ""))
	_has(hook, "掷出窗外", "D7 剧情钩子 = 布拉格掷出窗外")
	_has(hook, "谣言", "D7 钩子含克雷格散布谣言")
	assert(String(r.get("gate_story_lock_zh", "")).contains("加冕"), "D7 门槛 = 剧情锁（加冕后）")

	var ec: Dictionary = dlc.get("endgame_climax", {})
	_eq(String(ec.get("final_dungeon_id", "")), DLC7, "endgame_climax 终幕遗迹 = dungeon7")
	_eq(String(ec.get("event", "")), "prague_defenestration", "终幕事件 = 布拉格掷出窗外")
	_has(String(ec.get("event_name_zh", "")), "双鹰裂变", "终幕事件名 = 布拉格掷出窗外与双鹰裂变")
	_eq(String(ec.get("south_boss", "")), "bavaria", "南 Boss = 巴伐利亚")
	_eq(String(ec.get("north_boss", "")), "brandenburg", "北 Boss = 勃兰登堡")

	# 8 档评级：endgame_climax 声明 == end_game.json ratings（原版 8 档，§5.4）
	var ratings: Array = eg_data.get("ratings", [])
	var tiers: Array = ec.get("ending_rating_tiers", [])
	_eq(str(ratings.size()), "8", "end_game.json 应为 8 档评级")
	_eq(str(tiers.size()), "8", "endgame_climax 应声明 8 档评级")
	for i in 8:
		_eq(String(tiers[i]), String((ratings[i] as Dictionary).get("rank", "")),
			"第 %d 档评级应与 end_game.json 一致" % (i + 1))
	print("[TEST] dlc_climax data ok (relics[6] 6 室 / endgame_climax / 8 档 SSS-E)")


# ══════════════════════════════════════════════════════════════
# 2) end_game_system：DLC 触发条件追加 climax_won
# ══════════════════════════════════════════════════════════════

func _test_dlc_requirements() -> void:
	assert((EGS.dlc_requirements(false) as Array).is_empty(), "DLC 关闭时不追加任何需求")
	var reqs: Array = EGS.dlc_requirements(true)
	_eq(str(reqs.size()), "1", "DLC 开启追加 1 条需求")
	_eq(String((reqs[0] as Dictionary).get("key", "")), "climax_won", "追加需求 = climax_won")

	# 「T3 第 1」已满足（league_complete + total_league_passed），只差加冕决战胜利
	var base := {
		"league_complete": true, "total_league_passed": 4, "league_index": 3,
		"end_game_shown": false, "climax_won": false,
	}
	var deny: Dictionary = EGS.should_trigger(base, eg_data, EGS.dlc_requirements(true))
	assert(not bool(deny.get("ok", false)), "未赢加冕决战时不应触发终局")
	_eq(String(deny.get("reason", "")), "requirements_unmet", "未赢加冕时应为 requirements_unmet")
	assert((deny.get("unmet", []) as Array).has("climax_won"), "unmet 应含 climax_won")
	_eq(str((deny.get("unmet", []) as Array).size()), "1", "原版两条已满足，只差 climax_won")

	var ok := base.duplicate(true)
	ok["climax_won"] = true
	assert(bool(EGS.should_trigger(ok, eg_data, EGS.dlc_requirements(true)).get("ok", false)),
		"T3 第 1 + 加冕决战胜利 → 触发终局")

	# 原版 2 参数调用逐字不变（不追加需求 → 不看 climax_won）
	assert(bool(EGS.should_trigger(ok, eg_data).get("ok", false)), "2 参数调用仍是原版判定")
	assert(bool(EGS.should_trigger(base, eg_data).get("ok", false)),
		"2 参数调用不看 climax_won（base 的 league 条件已满足 → 原版 ok）")

	# build_snapshot 把 climax_won / dlc_enabled 带进快照
	var snap: Dictionary = EGS.build_snapshot({"climax_won": true, "dlc_enabled": DLC_ID}, eg_data, {})
	assert(bool(snap.get("climax_won", false)), "build_snapshot 应带 climax_won")
	_eq(String(snap.get("dlc_enabled", "")), DLC_ID, "build_snapshot 应带 dlc_enabled")
	assert(not bool(EGS.build_snapshot({}, eg_data, {}).get("climax_won", true)),
		"原版存档无 climax_won → false")
	print("[TEST] dlc_climax requirements ok (T3 第 1 + climax_won 才触发终局)")


# ══════════════════════════════════════════════════════════════
# 3) DlcSystem：climax_won / climax_available / 态势总结
# ══════════════════════════════════════════════════════════════

func _test_climax_record() -> void:
	# ── DLC 关闭：拒绝且不写键 ──
	var off := {}
	var r0 := DlcSystem.record_climax_result(off, {}, true, "bavaria")
	assert(not bool(r0.get("ok", false)), "DLC 关闭时加冕结算应拒绝")
	_eq(String(r0.get("reason", "")), "dlc_disabled", "关闭时 reason=dlc_disabled")
	assert(not off.has(DlcSystem.CLIMAX_WON_KEY), "DLC 关闭时不产生 climax_won 键")
	assert(not off.has(DlcSystem.CLIMAX_KEY), "DLC 关闭时不产生 climax 键")
	assert(not DlcSystem.climax_available({}, off, true, 1, true), "DLC 关闭时加冕入口不可用")

	# ── DLC 开启：胜利 → climax_won=true，climax 记录 won ──
	var s := {"imperial_tension": 40}
	var r1 := DlcSystem.record_climax_result(s, dlc, true, "bavaria")
	assert(bool(r1.get("ok", false)), "DLC 开启时加冕结算应成功")
	assert(DlcSystem.climax_won(s), "胜利写 climax_won = true")
	var rec: Dictionary = s[DlcSystem.CLIMAX_KEY]
	assert(bool(rec.get("won", false)), "climax 记录 won = true")
	_eq(String(rec.get("last_result", "")), "win", "climax.last_result = win")
	_eq(String(rec.get("boss", "")), "bavaria", "climax.boss = 巴伐利亚")
	_eq(str(int(rec.get("won_tension", -1))), "40", "climax.won_tension 记录当前张力")

	# ── 失败 → 不置胜，可重打 ──
	var s2 := {"imperial_tension": -40}
	var r2 := DlcSystem.record_climax_result(s2, dlc, false, "brandenburg")
	assert(bool(r2.get("ok", false)), "失败也应记账（可重打）")
	assert(not DlcSystem.climax_won(s2), "失败不置 climax_won")
	_eq(String((s2[DlcSystem.CLIMAX_KEY] as Dictionary).get("last_result", "")), "loss",
		"climax.last_result = loss")

	# ── climax_available 五条件 ──
	assert(DlcSystem.climax_available(dlc, {}, true, 1, true), "已结算 + 第 1 + 最终层 + 未胜 → 可用")
	assert(not DlcSystem.climax_available(dlc, {}, false, 1, true), "赛季未结算 → 不可用")
	assert(not DlcSystem.climax_available(dlc, {}, true, 2, true), "非第 1 名 → 不可用")
	assert(not DlcSystem.climax_available(dlc, {}, true, 1, false), "非最终层 → 不可用")
	assert(not DlcSystem.climax_available(dlc, s, true, 1, true), "已胜 → 不可用（入口变终局面板）")
	print("[TEST] dlc_climax record ok (胜负记录 / 五条件入口判定)")


func _test_summary() -> void:
	var off := DlcSystem.climax_summary({}, {})
	assert(not bool(off.get("ok", false)), "DLC 关闭时态势总结不可用")
	_eq(String(off.get("reason", "")), "dlc_disabled", "关闭时 reason=dlc_disabled")

	var s := {"imperial_tension": 40, "climax_won": true, DlcSystem.CLIMAX_KEY: {"boss": "bavaria", "won": true, "tension": 40, "resolved": true}}
	var sm := DlcSystem.climax_summary(s, dlc)
	assert(bool(sm.get("ok", false)), "DLC 开启时态势总结可用")
	_eq(str(int(sm.get("tension", 0))), "40", "态势总结带张力 +40")
	_eq(String(sm.get("side", "")), "north", "张力 > 0 → north")
	_has(String(sm.get("side_zh", "")), "勃兰登堡", "倾向文案应指北（勃兰登堡）")
	var votes: Dictionary = sm.get("votes", {})
	_eq(str(int(votes.get("south", 0))), "4", "南方 4 票（§2）")
	_eq(str(int(votes.get("north", 0))), "3", "北方 3 票（§2）")
	_eq(str(int(votes.get("south_pct", 0))), "57", "南方票数占比 57%")
	_eq(str(int(votes.get("north_pct", 0))), "42", "北方票数占比 42%")
	_eq(String(votes.get("free_cities_ally", "")), "north", "自由市同盟属北方")

	var south: Dictionary = sm.get("south", {})
	var north: Dictionary = sm.get("north", {})
	_eq(String(south.get("leader", "")), "bavaria", "南方领袖 = 巴伐利亚")
	_eq(String(south.get("seal_zh", "")), "白蓝火漆", "南方通牒火漆 = 白蓝")
	_has(String(south.get("notice_zh", "")), "和约已死", "南方通牒含「和约已死」")
	_eq(String(north.get("leader", "")), "brandenburg", "北方领袖 = 勃兰登堡")
	_eq(String(north.get("seal_zh", "")), "红鹰火漆", "北方通牒火漆 = 红鹰")
	_has(String(north.get("notice_zh", "")), "和约已死", "北方通牒含「和约已死」")
	_has(String(south.get("muster_zh", "")), "多瑙河", "南方集结说明（§5.4 医院骑士团越过多瑙河）")
	_has(String(north.get("muster_zh", "")), "易北河", "北方集结说明（§5.4 条顿黑十字列阵易北河）")
	_has(String(sm.get("verdict_zh", "")), "帝国一分为二", "判词 = 和约已死，帝国一分为二")

	var climax: Dictionary = sm.get("climax", {})
	assert(bool(climax.get("won", false)), "态势总结带加冕结果（已胜）")
	_eq(String(climax.get("boss", "")), "bavaria", "加冕对手 = 巴伐利亚")
	_eq(String(climax.get("name_zh", "")), "马克西米利安一世", "加冕对手显示名")

	var freeze: Dictionary = sm.get("freeze", {})
	assert((freeze.get("notices", []) as Array).size() == 2, "定格插画占位应含两封通牒")
	_has(String(freeze.get("todo_zh", "")), "TODO", "定格插画应标 TODO（无美术素材）")
	_has(String(freeze.get("scene_zh", "")), "引信", "占位说明含 §5.4 火炮引信定格")

	var lock: Dictionary = sm.get("lock", {})
	assert(bool(lock.get("locked", true)), "存档锁定于内战前夜")
	_has(String(lock.get("chapter_zh", "")), "内战前夜", "锁定章节 = 内战前夜")
	_has(String(lock.get("next_chapter_zh", "")), "三十年魔幻战争", "继承篇章 = 三十年魔幻战争")
	var ev: Dictionary = sm.get("event", {})
	_eq(String(ev.get("final_dungeon_id", "")), DLC7, "终幕遗迹 = dungeon7")
	_has(String(ev.get("name_zh", "")), "布拉格掷出窗外", "终幕事件名")
	print("[TEST] dlc_climax summary ok (南北 4:3 / 通牒 / 定格占位 / 存档锁定)")


# ══════════════════════════════════════════════════════════════
# 场景部分（需要 autoload：SaveSystem / ContentDB）
# ══════════════════════════════════════════════════════════════

func _run_async() -> void:
	await process_frame
	save = root.get_node_or_null("SaveSystem")
	cdb = root.get_node_or_null("ContentDB")
	gs = root.get_node_or_null("GameState")
	assert(save != null, "SaveSystem autoload 缺失")
	assert(cdb != null, "ContentDB autoload 缺失")
	assert(gs != null, "GameState autoload 缺失")
	await _test_d7_scene()
	await _test_d7_achievement()
	await _test_league_entry()
	await _test_endgame_panel()
	_teardown()
	if _fails > 0:
		print("[TEST] dlc_climax FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] dlc_climax ALL PASS")
	quit()


func _teardown() -> void:
	save.data["dlc_enabled"] = ""
	save.data.erase(DlcSystem.CLIMAX_WON_KEY)
	save.data.erase(DlcSystem.CLIMAX_KEY)
	save.data.erase(DlcSystem.TENSION_KEY)
	cdb.load_dlc()
	save.new_game(0)
	save.save_game(0)


## 开 / 关 DLC（写存档键 + ContentDB 立即重判）。
func _set_dlc(on: bool) -> void:
	save.data["dlc_enabled"] = DLC_ID if on else ""
	cdb.load_dlc()


# ── D7 场景：覆写只发生在内存副本上 ──────────────────────

func _test_d7_scene() -> void:
	# ── A. DLC 开启：布拉格皇城炼金地宫（6 室中文文案 + 剧情锁）──
	save.new_game(0)
	_set_dlc(true)
	var dg = await _spawn("res://scenes/dungeon.tscn")
	var data: Dictionary = dg.get("_data")
	assert(data is Dictionary, "dungeon 场景应暴露 _data")
	var d7: Dictionary = (data["dungeons"] as Dictionary)[DLC7]
	_eq(String(d7.get("title", "")), "布拉格皇城炼金地宫", "DLC 开：D7 显示布拉格皇城炼金地宫")
	_eq(str(int(d7.get("room_number", 0))), "6", "DLC 开：D7 仍是 6 室")
	_eq(str(int(d7.get("difficulty", 0))), "5", "DLC 开：D7 难度 ★5")
	_eq(String(d7.get("boss_desc", "")), "暗影摄政克雷格", "DLC 开：Boss = 暗影摄政克雷格")
	var descs: Array = d7.get("match_descs", [])
	_eq(str(descs.size()), "6", "DLC 开：6 室逐场文案")
	for guard: String in ["加里安", "杰沃特", "米迦勒", "谢罗姆", "奎雷斯", "克雷格"]:
		var found := false
		for line in descs:
			if String(line).contains(guard):
				found = true
				break
		assert(found, "6 室文案应覆盖御林铁卫 / 克雷格：%s" % guard)
	_has(String(d7.get("boss_defeat_speech", "")), "掷出窗外", "战败台词 = 克雷格破窗（掷出窗外）")
	_has(String(d7.get("boss_defeat_speech", "")), "谣言", "战败台词 = 散布「篡位」谣言")
	_has(String(d7.get("dungeon_desc", "")), "克雷格", "地宫简介含克雷格伪造遗诏")
	assert(String(d7.get("dlc_story_lock_zh", "")).contains("加冕"), "D7 剧情锁 = 加冕后开启")
	assert(bool(d7.get("dlc_applied", false)), "D7 应标记 dlc_applied")

	# 界面：门槛行写明剧情锁；未加冕时进战斗被拒
	_select(dg, DLC7)
	var gate := _label_of(dg, "_labels", "gate")
	_has(gate, "剧情锁", "门槛行应显示剧情锁")
	_has(gate, "未达成", "未加冕时剧情锁为未达成")
	dg._on_battle()
	var status := String((dg.get("_status") as Label).text)
	_has(status, "剧情锁", "未加冕点「进入战斗」应被剧情锁拦下")
	dg.queue_free()
	await create_timer(0.12).timeout

	# ── 原始 dungeon.json 未被改写（Overlay 只改内存副本）──
	var on_disk = JSON.parse_string(FileAccess.get_file_as_string(DUNGEON_PATH))
	var disk_d7: Dictionary = ((on_disk as Dictionary)["dungeons"] as Dictionary)[DLC7]
	_eq(String(disk_d7.get("title", "")), "Truth And Dare", "data/dungeon.json 的 D7 标题逐字未变")
	_eq(str((disk_d7.get("match_descs", []) as Array).size()), "6", "原版 D7 仍是 6 条英文文案")

	# ── B. 加冕胜利后：D7 解锁可用 ──
	save.data[DlcSystem.CLIMAX_WON_KEY] = true
	dg = await _spawn("res://scenes/dungeon.tscn")
	_select(dg, DLC7)
	gate = _label_of(dg, "_labels", "gate")
	_has(gate, "已达成", "加冕后剧情锁显示已达成")
	dg._on_unlock()
	_has(String((dg.get("_status") as Label).text), "已解锁", "加冕后 D7 可解锁")
	dg.queue_free()
	await create_timer(0.12).timeout
	save.data.erase(DlcSystem.CLIMAX_WON_KEY)

	# ── C. DLC 关闭：原版 Truth And Dare 逐字不变 ──
	_set_dlc(false)
	dg = await _spawn("res://scenes/dungeon.tscn")
	var pdata: Dictionary = dg.get("_data")
	var pd7: Dictionary = (pdata["dungeons"] as Dictionary)[DLC7]
	_eq(String(pd7.get("title", "")), "Truth And Dare", "DLC 关：D7 仍是 Truth And Dare")
	_eq(String(pd7.get("boss_desc", "")), "Viceroy Kraig", "DLC 关：Boss 仍是 Viceroy Kraig")
	_has(String((pd7.get("match_descs", []) as Array)[0]), "Garion", "DLC 关：第 1 室文案仍是 Garion")
	assert(not pd7.has("dlc_story_lock_zh"), "DLC 关：不应有剧情锁字段")
	_select(dg, DLC7)
	_has(_label_of(dg, "_labels", "gate"), "声望门槛：无", "DLC 关：门槛行回到原版")
	dg.queue_free()
	await create_timer(0.12).timeout
	print("[TEST] dlc_climax d7_scene ok (开：6 室中文 + 剧情锁 / 关：Truth And Dare 不变)")


## 把地下城场景的当前层切到 id（_select 是私有的，这里直接调）。
func _select(dg: Node, id: String) -> void:
	dg.call("_select", id)


func _label_of(inst: Node, dict_name: String, key: String) -> String:
	var d = inst.get(dict_name)
	if d is Dictionary and (d as Dictionary).has(key):
		return String(((d as Dictionary)[key] as Label).text)
	return "<missing %s>" % key


# ── D7 通关 → M9「布拉格掷出窗外」（gutenberg_dungeon）─────

func _test_d7_achievement() -> void:
	# 全部 7 层通关（进度 = 房数），模拟后期存档
	var progress := {}
	for i in 7:
		var did := "dungeon%d" % (i + 1)
		progress[did] = int(((plain_dungeon["dungeons"] as Dictionary)[did] as Dictionary)["room_number"])
	var dungeon_save := {"progress": progress}

	# ── A. DLC 开启：D7 通关额外发 gutenberg_dungeon → M9 ──
	save.new_game(0)
	_set_dlc(true)
	save.data["dungeon"] = dungeon_save.duplicate(true)
	var dg = await _spawn("res://scenes/dungeon.tscn")
	var st: Dictionary = save.data.get("achievements_state", {})
	assert(st.has("M9"), "DLC 开：成就状态应含 M9（布拉格掷出窗外）")
	assert(bool((st["M9"] as Dictionary).get("is_achieved", false)),
		"DLC 开：D7 通关应解锁 M9「布拉格掷出窗外」")
	dg.queue_free()
	await create_timer(0.12).timeout

	# ── B. DLC 关闭：同一份进度不发 DLC 事件，M 组不进内存 ──
	save.new_game(0)
	_set_dlc(false)
	save.data["dungeon"] = dungeon_save.duplicate(true)
	dg = await _spawn("res://scenes/dungeon.tscn")
	var pst: Dictionary = save.data.get("achievements_state", {})
	assert(not pst.has("M9"), "DLC 关：不应出现 M9 键（原版 54 条不变）")
	dg.queue_free()
	await create_timer(0.12).timeout
	print("[TEST] dlc_climax d7_achievement ok (M9 只在 DLC 开时解锁)")


# ── 加冕决战入口（league.gd）───────────────────────────────

func _set_king_season() -> void:
	save.data["league"] = {
		"league_id": "king", "league_index": 3, "current_match": 7, "total_match": 7,
		"win": 7, "loss": 0, "unknown": 0, "ranking_points": 0,
		"total_league_passed": 3, "complete_one_league": true, "league_repeat": 0,
		"season_day": 0, "days_left": 28, "last_rank": 0, "finished": false,
		"match_results": ["win", "win", "win", "win", "win", "win", "win"],
	}


func _test_league_entry() -> void:
	# ── A. DLC 开：T3 第 1 名 → 加冕决战按钮 ──
	save.new_game(0)
	_set_dlc(true)
	save.data["imperial_tension"] = 40
	save.data.erase(DlcSystem.CLIMAX_KEY)
	save.data.erase(DlcSystem.CLIMAX_WON_KEY)
	_set_king_season()
	var lg = await _spawn("res://scenes/league.tscn")
	assert(not lg.call("_climax_available"), "赛季未结算时加冕入口不可用")
	lg.call("_finish", 1)
	assert(lg.call("_climax_available"), "T3 第 1 名后加冕入口应可用")
	_eq(String(save.data[DlcSystem.CLIMAX_KEY]["boss"]), "bavaria", "张力 +40 → 巴伐利亚（§4.3）")
	var btn = lg.find_child("ClimaxButton", true, false)
	assert(btn is Button, "DLC 开：主按钮应为 ClimaxButton")
	_eq(String((btn as Button).text), "加冕决战", "主按钮文案 = 加冕决战")
	var bb = lg.find_child("BattleButton", true, false)
	assert(bb == null, "加冕态下不再显示原版 BattleButton")

	# 战斗上下文：source=climax / 敌人编成非空 / Boss 记录在 meta
	var ctx: Dictionary = lg.call("_build_climax_context", "bavaria")
	_eq(String(ctx.get("source", "")), "climax", "加冕决战战斗来源 = climax")
	_eq(str((ctx.get("enemies", []) as Array).size()), "5", "加冕决战敌军编成 5 体")
	_eq(String((ctx.get("meta", {}) as Dictionary).get("climax_boss", "")), "bavaria",
		"战斗上下文 meta.climax_boss = 巴伐利亚")
	_has(String(ctx.get("label", "")), "马克西米利安一世", "战斗标题含 Boss 显示名")
	_has(String(ctx.get("detail", "")), "加冕决战", "战斗说明标明加冕决战")
	var north: Dictionary = lg.call("_build_climax_context", "brandenburg")
	assert(ctx.enemy_plan.formation == 3 and ctx.enemy_plan.seed == 9031, "南方保留原编成")
	assert(north.enemy_plan.formation == 1 and north.enemies.size() == 5, "北方采用双远程进攻阵")
	assert(north.enemies != ctx.enemies and north.enemies[4].class_type != ctx.enemies[4].class_type, "南北方职业实际不同")
	assert(north.enemies == lg.call("_build_climax_context", "brandenburg").enemies, "北方重试沿用编成")

	# 失利 → climax_won 仍 false，可再战
	lg.call("_on_climax_settled", false, "bavaria")
	assert(not DlcSystem.climax_won(save.data), "失利不置 climax_won")
	assert(lg.call("_climax_available"), "失利后入口仍可用（可重打）")
	lg.call("_render_page")
	_has(String(lg._status.text), "挑战资格保留", "失利后说明可以回城培养再战")
	btn = lg.find_child("ClimaxButton", true, false)
	assert(btn is Button, "失利后主按钮仍是「加冕决战」")

	# 胜利 → climax_won = true + M8 解锁
	lg.call("_on_climax_settled", true, "bavaria")
	assert(DlcSystem.climax_won(save.data), "胜利写 climax_won = true")
	assert(bool((save.data[DlcSystem.CLIMAX_KEY] as Dictionary).get("won", false)),
		"climax 记录 won = true")
	var ast: Dictionary = save.data.get("achievements_state", {})
	assert(bool((ast.get("M8", {}) as Dictionary).get("is_achieved", false)),
		"加冕胜利应解锁 M8「大选帝侯」")
	assert(not lg.call("_climax_available"), "已胜后加冕入口关闭")
	_has(String((lg.get("_status") as Label).text), "加冕决战胜利", "状态栏提示加冕成功")
	lg.call("_render_page")
	var eg_btn = lg.find_child("EndGameButton", true, false)
	assert(eg_btn is Button, "加冕后主按钮应为 EndGameButton（前往终局面板）")
	_eq(String((eg_btn as Button).text), "前往终局面板", "主按钮文案 = 前往终局面板")
	lg.queue_free()
	await create_timer(0.12).timeout

	# ── B. 战斗回场消费（GameState.last_battle_result source=climax）──
	save.new_game(0)
	_set_dlc(true)
	_set_king_season()
	save.data[DlcSystem.CLIMAX_KEY] = {"boss": "bavaria", "name": "马克西米利安一世",
		"tension": 40, "side": "north", "resolved": true}
	save.data["league"]["finished"] = true
	save.data["league"]["last_rank"] = 1
	gs.set("last_battle_result", {
		"source": "climax", "win": true, "meta": {"climax_boss": "bavaria"},
	})
	lg = await _spawn("res://scenes/league.tscn")
	assert(DlcSystem.climax_won(save.data), "回场消费 climax 结果 → climax_won = true")
	assert((gs.get("last_battle_result") as Dictionary).is_empty(),
		"回场消费后应清空 last_battle_result（不重复结算）")
	lg.queue_free()
	await create_timer(0.12).timeout

	# ── C. DLC 关：无加冕入口、无新键 ──
	save.new_game(0)
	_set_dlc(false)
	save.data.erase(DlcSystem.CLIMAX_KEY)
	save.data.erase(DlcSystem.CLIMAX_WON_KEY)
	_set_king_season()
	lg = await _spawn("res://scenes/league.tscn")
	lg.call("_finish", 1)
	assert(not lg.call("_climax_available"), "DLC 关：加冕入口不可用")
	assert(lg.find_child("ClimaxButton", true, false) == null, "DLC 关：不建 ClimaxButton")
	assert(lg.find_child("EndGameButton", true, false) is Button, "DLC 关：夺冠后直接进入终局")
	assert(not save.data.has(DlcSystem.CLIMAX_WON_KEY), "DLC 关：不产生 climax_won 键")
	assert(not save.data.has(DlcSystem.CLIMAX_KEY), "DLC 关：不产生 climax 键")
	lg.queue_free()
	await create_timer(0.12).timeout
	print("[TEST] dlc_climax league_entry ok (ClimaxButton / 战斗上下文 / 胜负 / 关闭不变)")


# ── 终局面板（8 档 + 态势总结 + 定格占位 + 7 按钮）──────────

func _set_a_rank_save() -> void:
	save.new_game(0)
	var locs := _load("res://data/locations.json")
	var lib := {}
	for k in locs.keys():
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
	var ach := _load(ACH_PATH)
	var st := {}
	for code: String in ((ach.get("achievements", {}) as Dictionary).keys()):
		st[code] = {"count": 1.0, "is_achieved": true, "achieved_time": "1/1/1"}
	save.data["achievements_state"] = st
	save.data["league"] = {
		"league_id": "king", "league_index": 3, "current_match": 7, "total_match": 7,
		"win": 7, "loss": 0, "unknown": 0, "ranking_points": 0,
		"total_league_passed": 4, "complete_one_league": true, "league_repeat": 0,
		"season_day": 0, "days_left": 28, "last_rank": 1, "finished": true,
		"match_results": ["win", "win", "win", "win", "win", "win", "win"],
	}
	save.data[DlcSystem.TENSION_KEY] = 40
	save.data[DlcSystem.CLIMAX_WON_KEY] = true
	save.data[DlcSystem.CLIMAX_KEY] = {"boss": "bavaria", "name": "马克西米利安一世",
		"tension": 40, "side": "north", "resolved": true, "won": true}


func _test_endgame_panel() -> void:
	# ── A. DLC 开：8 档评级 + 态势总结 + 定格占位 + 7 按钮 ──
	_set_a_rank_save()
	_set_dlc(true)
	var eg = await _spawn("res://scenes/end_game.tscn")
	var result: Dictionary = eg.get("_result")
	_eq(String((result.get("rating", {}) as Dictionary).get("rank", "")), "A",
		"构造档应为 A 级（9043 分）")
	assert(result.score == 9043 and save.data.end_game.snapshot.total_achievements == 64, "DLC 以 54/64 计算名人堂")
	var state_text := String((eg.get("_labels") as Dictionary)["state"].text)
	_has(state_text, "加冕决战", "通关状态文案应提到加冕决战（A 级正式结算）")

	# 7 个按钮
	var row = eg.find_child("DlcButtons", true, false)
	assert(row != null, "DLC 开：应建 DlcButtons 容器")
	_eq(str(row.get_child_count()), "7", "DLC 开：应有 7 个按钮（§5.4）")
	var expect_ids := ["continue", "again", "gen1", "more", "premium", "credits", "submit"]
	var expect_labels := ["继续", "再玩", "玩第一代", "更多", "付费", "制作组", "提交分数"]
	for i in 7:
		var b = eg.find_child("DlcBtn_%s" % expect_ids[i], true, false)
		assert(b is Button, "缺按钮 DlcBtn_%s" % expect_ids[i])
		_eq(String((b as Button).text), String(expect_labels[i]), "按钮 %d 文案" % (i + 1))
		assert(not (b as Button).disabled,
			"按钮「%s」应可点（平台入口改为状态行说明，不再置灰）" % expect_labels[i])
	# 平台入口可点且有反馈：「玩第一代」→ 状态行说明 KONGREGATE/商店/IAP 未接入
	var gen1 = eg.find_child("DlcBtn_gen1", true, false)
	gen1.pressed.emit()
	_has(String((eg.get("_status") as Label).text), "KONGREGATE", "点「玩第一代」应提示平台服务未接入")
	_has(String((eg.get("_status") as Label).text), "本版未接入", "状态行应说明本版未接入该服务")

	# 帝国分裂态势总结
	var sit = eg.find_child("DlcSituationText", true, false)
	assert(sit is Label, "缺 DlcSituationText")
	var sit_text := String((sit as Label).text)
	_has(sit_text, "帝国张力", "态势总结含帝国张力")
	_has(sit_text, "南方天主教同盟", "态势总结含南方战备")
	_has(sit_text, "北方新教同盟", "态势总结含北方战备")
	_has(sit_text, "4 票", "南方 4 票")
	_has(sit_text, "3 票", "北方 3 票")
	_has(sit_text, "已胜", "加冕结果已胜")
	_has(sit_text, "和约已死", "判词「和约已死，帝国一分为二」")
	_has(sit_text, "内战前夜", "存档锁定于内战前夜")

	# 定格插画占位：暗化 + 两封通牒 + TODO
	var s_note = eg.find_child("DlcFreezeSouthNote", true, false)
	var n_note = eg.find_child("DlcFreezeNorthNote", true, false)
	assert(s_note is Label and n_note is Label, "缺定格插画的两封通牒标签")
	_has(String((s_note as Label).text), "白蓝火漆", "南方通牒 = 白蓝火漆")
	_has(String((s_note as Label).text), "和约已死", "南方通牒文本")
	_has(String((n_note as Label).text), "红鹰火漆", "北方通牒 = 红鹰火漆")
	_has(String((n_note as Label).text), "和约已死", "北方通牒文本")
	var todo = eg.find_child("DlcFreezeTodo", true, false)
	assert(todo is Label, "缺 DlcFreezeTodo（插画来源标注）")
	_has(String((todo as Label).text), "插画", "DlcFreezeTodo 应标注插画来源（或 TODO 占位）")
	# §5.4 定格插画：真素材已接入 → DlcFreezeImage 带贴图（缺文件时该节点不存在、界面回落为文字）
	var img = eg.find_child("DlcFreezeImage", true, false)
	assert(img is TextureRect, "定格插画应接入真素材（DlcFreezeImage）")
	assert((img as TextureRect).texture != null, "定格插画贴图不应为空")

	# M10「三十年风暴前夜」（endgame_a_rank，rank=A 才触发）+ 存档锁定
	var ast: Dictionary = save.data.get("achievements_state", {})
	assert(bool((ast.get("M10", {}) as Dictionary).get("is_achieved", false)),
		"A 级正式结算应解锁 M10「三十年风暴前夜」")
	var eg_save: Dictionary = save.data.get("end_game", {})
	assert(bool(eg_save.get("civil_war_lock", false)), "结算后应写 civil_war_lock（存档锁于内战前夜）")
	_eq(String(eg_save.get("civil_war_chapter", "")), "eve_of_civil_war", "锁定章节 = eve_of_civil_war")
	eg.queue_free()
	await create_timer(0.12).timeout

	# ── B. DLC 关：原版面板（无 DLC 节点、无 climax_won 要求）──
	_set_a_rank_save()
	save.data.erase(DlcSystem.CLIMAX_WON_KEY)
	save.data.achievements_state.M9 = {"is_achieved": true}
	_set_dlc(false)
	eg = await _spawn("res://scenes/end_game.tscn")
	assert(save.data.end_game.snapshot.achieved_achievements == 54 and save.data.end_game.snapshot.total_achievements == 54, "原版不计入已保存的 DLC 成就")
	assert(eg.find_child("DlcButtons", true, false) == null, "DLC 关：不建 DlcButtons")
	assert(eg.find_child("DlcSituationText", true, false) == null, "DLC 关：不建态势总结")
	assert(eg.find_child("DlcFreezeTodo", true, false) == null, "DLC 关：不建定格占位")
	_eq(String(((eg.get("_result") as Dictionary).get("rating", {}) as Dictionary).get("rank", "")),
		"A", "DLC 关：原版评级口径不变")
	_has(String((eg.get("_labels") as Dictionary)["subtitle"].text), "王者联赛打满并结算为第 1 名",
		"DLC 关：原版通关条件文案")
	eg.queue_free()
	await create_timer(0.12).timeout

	# ── C. DLC 开但尚未加冕：面板照样是 DLC 结构，状态说明列出未达成项 ──
	save.new_game(0)
	_set_dlc(true)
	eg = await _spawn("res://scenes/end_game.tscn")
	assert(eg.find_child("DlcButtons", true, false) != null, "DLC 开：未通关也建 7 按钮")
	var cstate := String((eg.get("_labels") as Dictionary)["state"].text)
	_has(cstate, "尚未满足通关条件", "未通关时状态栏列出未达成项")
	_has(cstate, "加冕决战尚未获胜", "未加冕时明确缺 climax_won")
	eg.queue_free()
	await create_timer(0.12).timeout
	print("[TEST] dlc_climax endgame_panel ok (态势总结 / 定格插画 / 7 按钮可点 / M10 / 关闭不变)")


# ══════════════════════════════════════════════════════════════
# 工具
# ══════════════════════════════════════════════════════════════

func _spawn(path: String) -> Node:
	var packed = load(path)
	assert(packed != null, "场景加载失败：%s" % path)
	var inst = packed.instantiate()
	assert(inst != null, "场景实例化失败：%s" % path)
	root.add_child(inst)
	await create_timer(0.25).timeout
	return inst


## 断言失败只记账不中断（assert 会中止当前函数，后面几百条断言就白跑了）。
func _eq(got: String, want: String, what: String) -> void:
	if got == want:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s：期望 %s，实际 %s" % [what, want, got])


func _has(got: String, want: String, what: String) -> void:
	if got.contains(want):
		return
	_fails += 1
	push_error("[TEST][FAIL] %s：期望含 %s，实际 %s" % [what, want, got])
