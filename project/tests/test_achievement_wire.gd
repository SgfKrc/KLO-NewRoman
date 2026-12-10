extends SceneTree
## 成就接线（5 类剩余事件）headless 测试：
##   godot --headless --path <project> --script res://tests/test_achievement_wire.gd
##
## 覆盖：
##   1. 事件目录：11 个事件里 10 个 wired=true（city_defended 因 EnemySiege 未实现仍 false），
##      5 类新接线事件的 where 指向真实存在的场景文件
##   2. battlethon_win_streak（threshold 10/15/20/30）→ B1-B4
##   3. dungeon_completed（match dungeon1/3/6/7）→ D1/D3/D6/D7
##   4. league_won（match village/city/capital/king + require no_loss）→ L1-L7
##   5. facility_maxed（match admin/training/battle/quest/all）→ U1-U5
##   6. class_maxed（match knight/warrior/magician/archer/thief/all）→ U6-U11
##   7. 场景接线静态校验（场景源码里确有 on_event 调用与事件名）+ 5 场景实例化冒烟
##
## 事件名/阈值/匹配值全部来自 data/achievements.json（原版成就描述），本测试不新增语义。

const AchievementSystem := preload("res://scripts/systems/achievement_system.gd")

var _fails := 0


func _check(cond: bool, msg: String = "") -> void:
	if cond:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _initialize() -> void:
	_test_event_catalog()
	_test_battlethon()
	_test_dungeon()
	_test_league()
	_test_facility()
	_test_class()
	_test_scene_sources()
	_test_reward_dashboard()
	if _fails > 0:
		print("[TEST] achievement_wire FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] achievement_wire ALL PASS")
	_run_scene_checks()


# ────────────────────────────── 1. 事件目录 ──────────────────────────────

func _test_event_catalog() -> void:
	var d := _load("res://data/achievements.json")
	_check(d.size() > 0, "achievements.json 应可解析")
	var ev: Dictionary = (d.get("event_hooks", {}) as Dictionary).get("_events", {})
	_check(ev.size() == 11, "事件目录应有 11 个事件，实际 %d" % ev.size())
	# 5 类新接线：wired=true 且 where 指向真实场景文件
	var new_events := {
		"battlethon_win_streak": "res://scripts/scenes/battlethon.gd",
		"dungeon_completed": "res://scripts/scenes/dungeon.gd",
		"league_won": "res://scripts/scenes/league.gd",
		"facility_maxed": "res://scripts/scenes/upgrade_facility.gd",
		"class_maxed": "res://scripts/scenes/classadv.gd",
	}
	for name: String in new_events.keys():
		_check(ev.has(name), "事件目录缺 %s" % name)
		_check(bool((ev[name] as Dictionary).get("wired", false)), "%s 应标已接线" % name)
		var where := String((ev[name] as Dictionary).get("where", ""))
		_check(where.contains(String(new_events[name]).replace("res://", "")),
			"%s 的 where 应指向 %s，实际「%s」" % [name, new_events[name], where])
		_check(FileAccess.file_exists(String(new_events[name])), "%s 不存在" % new_events[name])
		_check(not (ev[name] as Dictionary).has("why"), "%s 已接线，不应再留 why" % name)
	# 既有事件仍 wired；city_defended 仍 false（EnemySiege 未实现）
	for name: String in ["quest_completed", "faction_honoured", "unit_recruited",
			"unique_recruited", "city_captured"]:
		_check(bool((ev[name] as Dictionary).get("wired", false)), "%s 应保持已接线" % name)
	_check(not bool((ev["city_defended"] as Dictionary).get("wired", true)),
		"city_defended 仍需 false（EnemySiege 分支未实现）")
	# 5 类事件覆盖的成就条数：B4 + D4 + L7 + U11(B->facility U1-U5) + U6-U11(class 6) = 4+4+7+5+6
	var covered := {"battlethon_win_streak": 0, "dungeon_completed": 0, "league_won": 0,
		"facility_maxed": 0, "class_maxed": 0}
	for code: String in (d.get("achievements", {}) as Dictionary).keys():
		var e := String(((d["achievements"][code] as Dictionary).get("trigger", {}) as Dictionary).get("event", ""))
		if covered.has(e):
			covered[e] = int(covered[e]) + 1
	_check(int(covered["battlethon_win_streak"]) == 4, "B1-B4 4 条，实际 %d" % int(covered["battlethon_win_streak"]))
	_check(int(covered["dungeon_completed"]) == 4, "D1/D3/D6/D7 4 条，实际 %d" % int(covered["dungeon_completed"]))
	_check(int(covered["league_won"]) == 7, "L1-L7 7 条，实际 %d" % int(covered["league_won"]))
	_check(int(covered["facility_maxed"]) == 5, "U1-U5 5 条，实际 %d" % int(covered["facility_maxed"]))
	_check(int(covered["class_maxed"]) == 6, "U6-U11 6 条，实际 %d" % int(covered["class_maxed"]))
	print("[TEST] achievement_wire catalog ok (11 事件 / 5 类已接线 / 26 条成就)")


# ────────────────────────────── 2. Battlethon 连胜 ──────────────────────────────

func _test_battlethon() -> void:
	var d := _load("res://data/achievements.json")
	var st := AchievementSystem.new_state(d)
	# 连胜 9 → 无；10 → B1；14 → 仍只有 B1；15 → +B2；20 → +B3；30 → +B4
	var raw := [[9, []], [10, ["B1"]], [14, ["B1"]], [15, ["B1", "B2"]],
		[20, ["B1", "B2", "B3"]], [30, ["B1", "B2", "B3", "B4"]]]
	for row: Array in raw:
		var r := AchievementSystem.on_event(st, d, "battlethon_win_streak", {"streak": int(row[0])})
		st = r["state"]
		var want: Array = row[1]
		for code: String in ["B1", "B2", "B3", "B4"]:
			var should: bool = want.has(code)
			_check(bool(st[code]["is_achieved"]) == should,
				"连胜 %d 时 %s 应%s" % [int(row[0]), code, "解锁" if should else "未解锁"])
	# count 在 goal=1 处停（One_time 已解锁不再累加）
	_check(float(st["B1"]["count"]) == 1.0, "B1 count 应为 1（goal=1），实际 %s" % str(st["B1"]["count"]))
	# 失败归零：streak=0 不解锁任何东西、也不回退已解锁
	var lost := AchievementSystem.on_event(st, d, "battlethon_win_streak", {"streak": 0})
	_check((lost["advanced"] as Array).is_empty(), "连胜归零不应触发成就")
	_check(bool(lost["state"]["B4"]["is_achieved"]), "归零不回退已解锁成就")
	# 幂等：同值重复发不会给已解锁成就加分
	var twice := AchievementSystem.on_event(lost["state"], d, "battlethon_win_streak", {"streak": 30})
	_check(twice["unlocked"].is_empty(), "重复发同一连胜不应重复解锁")
	_check(float(twice["state"]["B4"]["count"]) == 1.0, "重复发不加分（count 仍 1）")
	print("[TEST] achievement_wire battlethon ok (10/15/20/30 → B1-B4)")


# ────────────────────────────── 3. 地下城 ──────────────────────────────

func _test_dungeon() -> void:
	var d := _load("res://data/achievements.json")
	var st := AchievementSystem.new_state(d)
	var map := {"dungeon1": "D1", "dungeon3": "D3", "dungeon6": "D6", "dungeon7": "D7"}
	# 非成就层先打，不该解锁任何 D 成就
	for id: String in ["dungeon2", "dungeon4", "dungeon5"]:
		var r := AchievementSystem.on_event(st, d, "dungeon_completed", {"dungeon": id})
		st = r["state"]
		_check(r["advanced"].is_empty(), "%s 不对应成就，不应触发" % id)
	# 成就层逐个通关
	var unlocked_all: Array = []
	for id: String in map.keys():
		var r := AchievementSystem.on_event(st, d, "dungeon_completed", {"dungeon": id})
		st = r["state"]
		var code := String(map[id])
		_check(bool(st[code]["is_achieved"]), "%s 解锁 %s" % [id, code])
		_check((r["unlocked"] as Array).has(code), "%s 的 unlocked 应含 %s" % [id, code])
		unlocked_all.append(code)
	_check(unlocked_all.size() == 4, "D 系成就应 4 条")
	# 幂等
	var again := AchievementSystem.on_event(st, d, "dungeon_completed", {"dungeon": "dungeon7"})
	again["state"]
	_check(again["unlocked"].is_empty(), "重复通关同一层不应重复解锁 D7")
	# ready 派生用 on_events 批量（与 dungeon.gd 同形）：一次发全部已通关层
	var st2 := AchievementSystem.new_state(d)
	var batch: Array = []
	for id: String in map.keys():
		batch.append({"event": "dungeon_completed", "ctx": {"dungeon": id}})
	var multi := AchievementSystem.on_events(st2, d, batch)
	var codes: Array = (multi["unlocked"] as Array).duplicate()
	codes.sort()
	_check(codes == ["D1", "D3", "D6", "D7"], "批量发应解锁 D1/D3/D6/D7，实际 %s" % str(codes))
	print("[TEST] achievement_wire dungeon ok (D1/D3/D6/D7；dungeon2/4/5 不触发)")


# ────────────────────────────── 4. 联赛夺冠 ──────────────────────────────

func _test_league() -> void:
	var d := _load("res://data/achievements.json")
	var st := AchievementSystem.new_state(d)
	# 描述是「Win the X League」= 夺冠；L3/L5/L7 追加「without losing any battles」→ require no_loss。
	# 逐步发事件，每步只应新增该层的那 1 条（L1 village / L2 city / L3 city无败 / L4 capital /
	# L5 capital无败 / L6 king / L7 king无败）。
	var steps := [
		{"league": "village", "no_loss": false, "new": "L1"},
		{"league": "city", "no_loss": false, "new": "L2"},
		{"league": "city", "no_loss": true, "new": "L3"},
		{"league": "capital", "no_loss": false, "new": "L4"},
		{"league": "capital", "no_loss": true, "new": "L5"},
		{"league": "king", "no_loss": false, "new": "L6"},
		{"league": "king", "no_loss": true, "new": "L7"},
	]
	var done: Array = []
	for s: Dictionary in steps:
		var r := AchievementSystem.on_event(st, d, "league_won",
			{"league": String(s["league"]), "no_loss": bool(s["no_loss"])})
		st = r["state"]
		var unlocked: Array = (r["unlocked"] as Array).duplicate()
		unlocked.sort()
		_check(unlocked == [String(s["new"])],
			"%s(no_loss=%s) 应只解锁 %s，实际 %s" % [String(s["league"]),
				str(s["no_loss"]), String(s["new"]), str(unlocked)])
		done.append(String(s["new"]))
		_check(bool(st[String(s["new"])]["is_achieved"]), "%s 应已解锁" % String(s["new"]))
	# 未触发过的成就不应解锁：village 无败夺冠（L1 已解锁）不该顺带解锁别层
	var n_ach := 0
	for code: String in ["L1", "L2", "L3", "L4", "L5", "L6", "L7"]:
		if bool(st[code]["is_achieved"]):
			n_ach += 1
	_check(n_ach == 7, "四层联赛全部夺冠（含三层无败）应解锁 L1-L7，实际 %d" % n_ach)
	# 有败的夺冠不解锁「无败」那一条：单层独立验证
	var clean := AchievementSystem.new_state(d)
	var with_loss := AchievementSystem.on_event(clean, d, "league_won",
		{"league": "city", "no_loss": false})
	_check(bool(with_loss["state"]["L2"]["is_achieved"]), "有败夺冠仍解锁 L2（City Calls）")
	_check(not bool(with_loss["state"]["L3"]["is_achieved"]), "有败夺冠不解锁 L3（要 no_loss）")
	# 已解锁不回退
	var again := AchievementSystem.on_event(st, d, "league_won", {"league": "village", "no_loss": false})
	_check(bool(again["state"]["L1"]["is_achieved"]), "已解锁的 L1 不回退")
	_check(again["unlocked"].is_empty(), "重复结算不应重复解锁")
	print("[TEST] achievement_wire league ok (L1-L7 逐层；no_loss → L3/L5/L7)")


# ────────────────────────────── 5. 设施满级 ──────────────────────────────

func _test_facility() -> void:
	var d := _load("res://data/achievements.json")
	var st := AchievementSystem.new_state(d)
	# U1-U4 各线满级；U5 需 all（四线全满）
	var per_line := {"admin": "U1", "training": "U2", "battle": "U3", "quest": "U4"}
	for fid: String in per_line.keys():
		var r := AchievementSystem.on_event(st, d, "facility_maxed", {"facility": fid})
		st = r["state"]
		_check(bool(st[String(per_line[fid])]["is_achieved"]), "%s 满级解锁 %s" % [fid, per_line[fid]])
		# 未四线全满时 U5 不应解锁
		_check(not bool(st["U5"]["is_achieved"]), "只有 %s 满级时 U5 不应解锁" % fid)
	var all := AchievementSystem.on_event(st, d, "facility_maxed", {"facility": "all"})
	_check(bool(all["state"]["U5"]["is_achieved"]), "四线全满（facility=all）解锁 U5")
	# 幂等
	var again := AchievementSystem.on_event(all["state"], d, "facility_maxed", {"facility": "admin"})
	_check(again["unlocked"].is_empty(), "重复满级事件不应重复解锁")
	print("[TEST] achievement_wire facility ok (U1-U4 各线 / U5 全满)")


# ────────────────────────────── 6. 职业线满级 ──────────────────────────────

func _test_class() -> void:
	var d := _load("res://data/achievements.json")
	var st := AchievementSystem.new_state(d)
	var per_line := {"knight": "U6", "warrior": "U7", "magician": "U8", "archer": "U9", "thief": "U10"}
	for line: String in per_line.keys():
		var r := AchievementSystem.on_event(st, d, "class_maxed", {"class": line})
		st = r["state"]
		_check(bool(st[String(per_line[line])]["is_achieved"]), "%s 满级解锁 %s" % [line, per_line[line]])
		_check(not bool(st["U11"]["is_achieved"]), "只有 %s 满级时 U11 不应解锁" % line)
	var all := AchievementSystem.on_event(st, d, "class_maxed", {"class": "all"})
	_check(bool(all["state"]["U11"]["is_achieved"]), "五线全满（class=all）解锁 U11")
	# 五条线 key 与成就 value 一一对应（数据一致性）
	var lines: Array = []
	for code: String in per_line.keys():
		lines.append(String((d["achievements"][String(per_line[code])]["trigger"] as Dictionary)["value"]))
	_check(lines.size() == 5, "五条职业线")
	for k: String in per_line.keys():
		_check(lines.has(k), "成就 value 应含线 key %s" % k)
	print("[TEST] achievement_wire class ok (U6-U10 各线 / U11 全满)")


# ────────────────────────────── 7. 场景源码接线 ──────────────────────────────

## 静态校验：事件点所在场景确有 on_event/on_events 调用与事件名。
## （战斗类事件的正式结算在 autoload/game_state.gd，场景负责「结算后回场补发」，故两侧都要看。）
func _test_scene_sources() -> void:
	var expect := {
		"res://scripts/scenes/battlethon.gd": ["battlethon_win_streak", "AchievementSystem.on_event"],
		"res://scripts/scenes/dungeon.gd": ["dungeon_completed", "AchievementSystem.on_events"],
		"res://scripts/scenes/league.gd": ["league_won", "AchievementSystem.on_event"],
		"res://scripts/scenes/upgrade_facility.gd": ["facility_maxed", "AchievementSystem.on_events"],
		"res://scripts/scenes/classadv.gd": ["class_maxed", "AchievementSystem.on_events"],
	}
	for path: String in expect.keys():
		if not FileAccess.file_exists(path):
			_check(false, "%s 不存在" % path)
			continue
		var src := FileAccess.get_file_as_string(path)
		for needle: String in expect[path]:
			_check(src.contains(needle), "%s 应包含「%s」" % [path, needle])
		_check(src.contains("func _fire_achievements"), "%s 应有 _fire_achievements 接线函数" % path)
		_check(src.contains("AchievementSystem.load_state"), "%s 应读成就存档状态" % path)
		_check(src.contains("AchievementSystem.save_state"), "%s 应写回成就存档状态" % path)
	# 已接线的 5 个事件在成就系统注释里也有登记（防止文档与代码脱节）
	var sys_src := FileAccess.get_file_as_string("res://scripts/systems/achievement_system.gd")
	for name: String in ["battlethon_win_streak", "dungeon_completed", "league_won",
			"facility_maxed", "class_maxed"]:
		_check(sys_src.contains(name), "achievement_system.gd 注释应登记 %s" % name)
	print("[TEST] achievement_wire scene_sources ok (5 场景 on_event/on_events + 读写状态)")


# ────────────────────────────── 奖励向界面（总结页）的数据接线 ──────────────────────────────
## 总结页的奖章等级 / 月收入 / 最近 5 格全部由 AchievementSystem 推导（场景只读结果，
## 不自己算第二套公式）。原版等级表与收入表未导出 → 这里锁住「推导约定」与界面接线：
##   640 点 / 50 级 = 12.8 点每级；每 1 点每月 +2 金、每 40 点每月 +1 晶。
## 大徽章档位不是推断：rank 来自 SWF `RankingReqAry`（50/200/500/900/满点 → A0..A5），
## 重制 640 点按占比换算成 30/119/297/534。
func _test_reward_dashboard() -> void:
	var d := _load("res://data/achievements.json")
	var sys_src := FileAccess.get_file_as_string("res://scripts/systems/achievement_system.gd")
	for fn: String in ["medal_summary", "monthly_income", "recent_achievements", "income_formula",
			"rank_for_points", "rank_thresholds"]:
		if not sys_src.contains("static func " + fn):
			_check(false, "achievement_system.gd 应有 %s（总结页数据源）" % fn)
	var ui_src := FileAccess.get_file_as_string("res://scripts/scenes/achievement.gd")
	for needle: String in ["AchievementSystem.medal_summary", "AchievementSystem.monthly_income",
			"AchievementSystem.recent_achievements", "AchievementSystem.on_event"]:
		_check(ui_src.contains(needle), "achievement.gd 应调用 %s" % needle)
	# 双页签 + 5 格 + 细节列表的节点名（headless 冒烟在 test_achievement.gd 里实例化校验）
	for node: String in ["PageSummary", "PageDetail", "TabSummary", "TabDetail", "Recent5",
			"DetailList", "MedalLevel", "Income"]:
		_check(ui_src.contains(node), "achievement.gd 应有节点 %s" % node)
	_check(int(d["_meta"]["total_points"]) == 640, "成就总点数应 640")
	var st := AchievementSystem.new_state(d)
	var ms := AchievementSystem.medal_summary(d, st)
	_check(int(ms["levels"]) == 50, "奖章等级应为 50 级")
	_check(int(ms["level"]) == 1, "空档应为 Lv.1")
	_check(int(ms["rank"]) == 0, "空档大徽章应为原版 A0，实际 %d" % int(ms["rank"]))
	_check(String(ms["rank_title"]) == "乡镇英雄", "A0 称号应为乡镇英雄")
	_check(ms["rank_thresholds"] == [30, 119, 297, 534], "640 点制徽章阈值应 [30,119,297,534]")
	_check(is_equal_approx(float(ms["points_per_level"]), 12.8), "640 / 50 = 12.8 点每级")
	var inc := AchievementSystem.monthly_income(st)
	_check(int(inc["gold"]) == 0 and int(inc["crystal"]) == 0, "空档应为 0 金 + 0 晶（原版实拍同屏）")
	_check(AchievementSystem.recent_achievements(d, st, 5).is_empty(), "空档不应有最近成就")

	# 事件解锁 → 等级/收入/最近 5 格 同步变化（B1-B4 = 40 点）
	var r := AchievementSystem.on_event(st, d, "battlethon_win_streak", {"streak": 30})
	st = r["state"]
	_check(int(AchievementSystem.achieved_count(st)) == 4, "30 连胜应解锁 B1-B4")
	ms = AchievementSystem.medal_summary(d, st)
	inc = AchievementSystem.monthly_income(st)
	var recent := AchievementSystem.recent_achievements(d, st, 5)
	_check(int(ms["points"]) == 40, "B1-B4 应 40 点，实际 %d" % int(ms["points"]))
	_check(int(ms["points"]) == int(inc["points"]), "等级区与收入必须同源（都是已得点数）")
	_check(int(ms["level"]) == 4, "40 点应为 Lv.4（floor(40/12.8)+1），实际 %d" % int(ms["level"]))
	_check(int(ms["rank"]) == 1, "40 点应为 A1（阈值 30），实际 A%d" % int(ms["rank"]))
	_check(String(ms["rank_title"]) == "城市之主", "A1 称号应为城市之主")
	_check(int(ms["next_rank_points"]) == 79, "40 点距离 A2(119) 还需 79 点")
	_check(int(inc["gold"]) == 80, "40 点应为 80 金/月")
	_check(int(inc["crystal"]) == 1, "40 点应为 1 晶/月")
	_check(recent.size() == 4, "最近成就应有 4 条，实际 %d" % recent.size())
	_check(String(recent[0]["code"]) == "B1", "同秒解锁按列表序号，B1 在前")
	print("[TEST] achievement_wire reward_dashboard ok (50 级/640 点 → 等级 + 收入 + 最近 5 格)")


# ────────────────────────────── 场景端到端（触发 + 冒烟） ──────────────────────────────
##
## 注意：--script 模式下 autoload 名称编译期不可见，用 root.get_node 动态获取（与 test_menu_save 同法）。
## 场景 _ready 里的接线在「条件已满足」时会 save_game 落盘，所以这里先备份当前槽的存档文件，
## 跑完原样还原（不污染开发档）。

func _run_scene_checks() -> void:
	var save_sys = root.get_node_or_null("SaveSystem")
	if save_sys == null:
		_check(false, "缺少 SaveSystem autoload")
		quit(1)
		return
	var backup: Dictionary = save_sys.data
	var backup_slot: int = int(save_sys.current_slot)
	var slot_path := "user://savegame_%d.json" % backup_slot
	var bak_path := slot_path + ".bak"
	var had_file := FileAccess.file_exists(slot_path)
	var file_bak := FileAccess.get_file_as_string(slot_path) if had_file else ""
	var had_bak := FileAccess.file_exists(bak_path)
	var bak_bak := FileAccess.get_file_as_string(bak_path) if had_bak else ""

	await _test_scene_fire(save_sys)
	await _test_scene_events(save_sys)
	await _smoke_scenes(save_sys)

	save_sys.data = backup
	save_sys.current_slot = backup_slot
	_restore_file(slot_path, had_file, file_bak)
	_restore_file(bak_path, had_bak, bak_bak)
	if _fails > 0:
		print("[TEST] achievement_wire scene_checks FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] achievement_wire scene_checks ok (5 场景触发 + 实例化冒烟)")
	quit()


## 端到端：给场景喂「条件已满足」的假存档 → 实例化（触发 _ready 里的 _fire_achievements）
## → 检查 achievements_state 真的写进了 SaveSystem.data（即场景接线确实落库）。
func _test_scene_fire(save_sys) -> void:
	# scene / 假存档片段 / 期望解锁的成就 / 描述
	var cases := [
		{"scene": "res://scenes/battlethon.tscn",
			"save": {"battlethon": {"streak": 10}}, "code": "B1", "why": "连胜 10"},
		{"scene": "res://scenes/dungeon.tscn",
			"save": {"dungeon": {"progress": {"dungeon1": 3}}}, "code": "D1", "why": "D1 通关（3/3）"},
		{"scene": "res://scenes/league.tscn",
			"save": {"league": {"league_id": "village", "league_index": 0,
				"current_match": 3, "total_match": 3, "win": 3, "loss": 0,
				"last_rank": 1, "finished": true}},
			"code": "L1", "why": "village 夺冠"},
		{"scene": "res://scenes/upgrade_facility.tscn",
			"save": {"upgrade_facility": {"admin": 3}}, "code": "U1", "why": "admin 满级 4/4"},
		{"scene": "res://scenes/classadv.tscn",
			"save": {"classadv": {"_line_save": {"UpgradeKnight": "1/1/1/1/1"}}},
			"code": "U6", "why": "knight 线技能 5/5"},
	]
	for c: Dictionary in cases:
		var data: Dictionary = {
			"gold": 100, "kurestal": 100, "difficulty": 0, "day": 1,
			"battlethon_month": 0, "_slot": 0,
		}
		for key: String in (c["save"] as Dictionary).keys():
			data[key] = (c["save"] as Dictionary)[key]
		save_sys.data = data
		var packed = load(String(c["scene"]))
		if packed == null:
			_check(false, "%s 加载失败" % String(c["scene"]))
			continue
		var inst = packed.instantiate()
		root.add_child(inst)
		await process_frame
		var state: Dictionary = save_sys.data.get("achievements_state", {})
		var code := String(c["code"])
		_check(state.has(code), "%s（%s）后应写入 achievements_state[%s]" % [
			String(c["why"]), String(c["scene"]), code])
		if state.has(code):
			_check(bool((state[code] as Dictionary).get("is_achieved", false)),
				"%s 实例化后 %s 应解锁（%s）" % [String(c["scene"]), code, String(c["why"])])
		inst.queue_free()
		await process_frame
	print("[TEST] achievement_wire scene_fire ok (battlethon/dungeon/league/facility/class 各触发 1 条)")


## 事件点（真正的交互函数）验证：喂「差一步」的假存档 → 调场景的结算/升级函数 → 应解锁。
## 覆盖 _ready 之外的代码路径（_resolve / _finish / _on_upgrade / _on_skill）。
func _test_scene_events(save_sys) -> void:
	# battlethon：streak 9 → _resolve(true) → streak 10 → B1
	save_sys.data = {"gold": 100, "kurestal": 0, "difficulty": 0, "day": 1,
		"battlethon_month": 0, "_slot": 0, "battlethon": {"streak": 9}}
	var bt = load("res://scenes/battlethon.tscn").instantiate()
	root.add_child(bt)
	await process_frame
	bt._resolve(true)
	await process_frame
	_check(_ach_done(save_sys, "B1"), "battlethon._resolve(true) 后连胜 10 应解锁 B1")
	bt.queue_free()
	await process_frame

	# dungeon：dungeon1 进度 2/3 → _resolve(true) → 3/3 通关 → D1
	save_sys.data = {"gold": 100, "kurestal": 0, "difficulty": 0, "day": 1,
		"_slot": 0, "dungeon": {"progress": {"dungeon1": 2}}}
	var dg = load("res://scenes/dungeon.tscn").instantiate()
	root.add_child(dg)
	await process_frame
	dg._resolve(true)
	await process_frame
	_check(_ach_done(save_sys, "D1"), "dungeon._resolve(true) 通关后应解锁 D1")
	dg.queue_free()
	await process_frame

	# league：village 3/3 场、全胜 → _finish(1)（夺冠）→ L1
	save_sys.data = {"gold": 0, "kurestal": 0, "difficulty": 0, "day": 1, "_slot": 0,
		"league": {"league_id": "village", "league_index": 0, "current_match": 3,
			"total_match": 3, "win": 3, "loss": 0, "last_rank": 0, "finished": false}}
	var lg = load("res://scenes/league.tscn").instantiate()
	root.add_child(lg)
	await process_frame
	lg._finish(1)
	await process_frame
	_check(_ach_done(save_sys, "L1"), "league._finish(1)（village 夺冠）后应解锁 L1")
	lg.queue_free()
	await process_frame

	# upgrade_facility：admin 3/4 级 + 足够金币 → _on_upgrade 升到满级 → U1
	save_sys.data = {"gold": 100000, "kurestal": 0, "difficulty": 0, "day": 1, "_slot": 0,
		"upgrade_facility": {"admin": 2}}
	var uf = load("res://scenes/upgrade_facility.tscn").instantiate()
	root.add_child(uf)
	await process_frame
	uf._on_upgrade("admin")
	await process_frame
	_check(_ach_done(save_sys, "U1"), "upgrade_facility._on_upgrade 升满 admin 后应解锁 U1")
	uf.queue_free()
	await process_frame

	# classadv：knight 线 4/5 技能 → _on_skill 选最后一级 → 5/5 → U6
	save_sys.data = {"gold": 1000, "kurestal": 0, "difficulty": 0, "day": 1, "_slot": 0,
		"player_unit": {"unit_id": "knight", "tier": 1, "level": 5},
		"classadv": {"knight": [1, 1, 1, 1, 0]}}
	var ca = load("res://scenes/classadv.tscn").instantiate()
	root.add_child(ca)
	await process_frame
	ca._on_skill(4, "A")
	await process_frame
	_check(_ach_done(save_sys, "U6"), "classadv._on_skill 补满 knight 线后应解锁 U6")
	ca.queue_free()
	await process_frame
	print("[TEST] achievement_wire scene_events ok (_resolve/_finish/_on_upgrade/_on_skill 事件点)")


func _ach_done(save_sys, code: String) -> bool:
	var state: Dictionary = save_sys.data.get("achievements_state", {})
	if not state.has(code):
		return false
	return bool((state[code] as Dictionary).get("is_achieved", false))


## 5 个接线场景实例化冒烟（最小假档：无任何可触发条件 → 不落盘）。
func _smoke_scenes(save_sys) -> void:
	save_sys.data = {
		"gold": 100, "kurestal": 0, "difficulty": 0, "day": 1,
		"battlethon_month": 0, "_slot": 0,
	}
	var scenes := [
		"res://scenes/battlethon.tscn",
		"res://scenes/dungeon.tscn",
		"res://scenes/league.tscn",
		"res://scenes/upgrade_facility.tscn",
		"res://scenes/classadv.tscn",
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
	print("[TEST] achievement_wire scene_smoke ok (5 场景实例化通过)")


## 还原存档文件：原本没有就删掉（含 .tmp/.bak 残留），原本有就写回原内容。
func _restore_file(slot_path: String, had_file: bool, content: String) -> void:
	var global := ProjectSettings.globalize_path(slot_path)
	if had_file:
		var f := FileAccess.open(slot_path, FileAccess.WRITE)
		if f != null:
			f.store_string(content)
			f.close()
		return
	for suffix in ["", ".tmp", ".bak"]:
		var p: String = global + String(suffix)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
