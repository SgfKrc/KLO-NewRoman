extends SceneTree
## DLC-1《魔幻神罗》第三步测试：开关入口 / 南北张力累积 / 加冕决战 Boss 判定
##   godot --headless --path <project> --script res://tests/test_dlc_entry.gd
##
## 覆盖（docs/dlc-magna-germania.md §4.3 / §6.2 / §8.4）：
##   1) 开关入口：主菜单存档区「魔幻神罗 DLC」勾选 → SaveSystem.data.dlc_enabled 写
##      "magna_germania" / 取消写 ""；未启用时按钮显示「未启用」；切换落盘到当前槽 +
##      ContentDB 立即重判；旧档缺键按未启用处理
##   2) 南北张力：record_tension 按 factions_override.tension_direction 定向，
##      clamp 到 -100..100、到边界 applied=0、未知派系不写、delta=0 不变；
##      任务结算 / 占领领地钩子；DLC 关闭一律不写
##   3) 加冕决战 Boss：张力 <0 → 勃兰登堡、>0 → 巴伐利亚、==0 → 默认（标 TODO）；
##      league.gd 的 T3 第 1 名触发 resolve_climax_boss 并写存档；climax_boss() 可读；
##      rank != 1 / DLC 关闭 → 无判定
##   4) 关闭不生效：DLC 关闭时张力写入与 Boss 判定全部 no-op（原版行为完全不变）

const DlcSystem := preload("res://scripts/systems/dlc_system.gd")

const DLC_PATH := "res://data/dlc_magna_germania.json"
const DLC_ID := "magna_germania"

var save  # SaveSystem autoload
var cdb   # ContentDB autoload
var dlc: Dictionary = {}


func _initialize() -> void:
	dlc = _load(DLC_PATH)
	assert(not dlc.is_empty(), "DLC 数据文件缺失：%s" % DLC_PATH)
	_test_tension_logic()
	_test_boss_logic()
	_run_async()


func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


# ══════════════════════════════════════════════════════════════
# 1) 南北张力（纯逻辑，dlc_system.gd）
# ══════════════════════════════════════════════════════════════

func _test_tension_logic() -> void:
	assert(DlcSystem.enabled(dlc), "DLC 数据应判定为启用")
	_eq(str(DlcSystem.tension_init(dlc)), "0", "张力初值 world_state.imperial_tension_init")
	_eq(str(DlcSystem.tension_range(dlc)), str(Vector2i(-100, 100)), "张力范围 -100..100")
	_eq(str(DlcSystem.per_quest_magnitude(dlc)), "2", "每任务幅度取 §8.4 区间下限")

	# ── 方向：factions_override.tension_direction（南 -1 / 北 +1）──
	_eq(str(DlcSystem.tension_direction(dlc, "royal")), "-1", "royal 帝国国教（南）方向 -1")
	_eq(str(DlcSystem.tension_direction(dlc, "shadow")), "-1", "shadow 医院（南）方向 -1")
	_eq(str(DlcSystem.tension_direction(dlc, "golden")), "1", "golden 新教（北）方向 +1")
	_eq(str(DlcSystem.tension_direction(dlc, "blade")), "1", "blade 条顿（北）方向 +1")
	_eq(str(DlcSystem.tension_direction(dlc, "nope")), "0", "未知派系方向 0")
	_eq(DlcSystem.bloc_of(dlc, "golden"), "north", "golden 属北方集团")

	# ── 累积：delta 的绝对值是幅度，方向由阵营决定 ──
	var s := {}
	var r := DlcSystem.record_tension(s, "golden", 3, dlc)
	assert(bool(r["ok"]), "record_tension(golden, 3) 应成功")
	_eq(str(r["tension"]), "3", "偏北派系 +3 → 张力 +3")
	_eq(str(r["applied"]), "3", "applied = +3")
	r = DlcSystem.record_tension(s, "royal", 2, dlc)
	_eq(str(r["tension"]), "1", "偏南派系 -2 → 张力 1")
	r = DlcSystem.record_tension(s, "shadow", 4, dlc)
	_eq(str(r["tension"]), "-3", "医院 -4 → 张力 -3")
	r = DlcSystem.record_tension(s, "blade", 10, dlc)
	_eq(str(r["tension"]), "7", "条顿 +10 → 张力 7")
	_eq(str(DlcSystem.tension_of(s, dlc)), "7", "tension_of 读回同一值")

	# ── 边界：上界 +100 / 下界 -100，到边界后 applied = 0 ──
	var hi := {"imperial_tension": 99}
	r = DlcSystem.record_tension(hi, "golden", 3, dlc)
	_eq(str(r["tension"]), "100", "上界 clamp 到 100")
	_eq(str(r["applied"]), "1", "只加 1 就到顶（applied=1）")
	assert(bool(r["clamped"]), "应标记 clamped")
	r = DlcSystem.record_tension(hi, "golden", 3, dlc)
	_eq(str(r["tension"]), "100", "已在上界再 +3 仍为 100")
	_eq(str(r["applied"]), "0", "上界 applied=0")
	_eq(String(r["reason"]), "at_limit", "上界 reason=at_limit")

	var lo := {"imperial_tension": -99}
	r = DlcSystem.record_tension(lo, "royal", 3, dlc)
	_eq(str(r["tension"]), "-100", "下界 clamp 到 -100")
	_eq(str(r["applied"]), "-1", "只减 1 就到顶")
	r = DlcSystem.record_tension(lo, "royal", 50, dlc)
	_eq(str(r["tension"]), "-100", "已在下界再 -50 仍为 -100")
	_eq(str(r["applied"]), "0", "下界 applied=0")

	# ── 拒绝路径：未知派系 / delta=0 / 无 DLC ──
	var keep := {"imperial_tension": 12}
	r = DlcSystem.record_tension(keep, "nope", 3, dlc)
	assert(not bool(r["ok"]), "未知派系应拒绝")
	_eq(String(r["reason"]), "unknown_faction", "未知派系 reason")
	_eq(str(keep["imperial_tension"]), "12", "拒绝时存档值不变")
	r = DlcSystem.record_tension(keep, "golden", 0, dlc)
	assert(bool(r["ok"]), "delta=0 视为成功但不变")
	_eq(str(keep["imperial_tension"]), "12", "delta=0 不改值")

	# ── 任务钩子：胜利才计，幅度缺省取 world_state（±2~3 下限）──
	var sq := {}
	var rq := DlcSystem.record_quest_completed(sq, "golden", true, dlc)
	assert(bool(rq["ok"]), "任务胜利应写张力")
	_eq(str(rq["tension"]), "2", "任务胜利（北）→ +2")
	_eq(str(rq["magnitude"]), "2", "缺省幅度 = per_quest 下限")
	_eq(String(rq["magnitude_source"]), "world_state.per_quest", "幅度来源标注")
	rq = DlcSystem.record_quest_completed(sq, "golden", false, dlc)
	assert(not bool(rq["ok"]), "任务失败不计张力")
	_eq(str(sq["imperial_tension"]), "2", "任务失败不改张力")
	rq = DlcSystem.record_quest_completed(sq, "royal", true, dlc, 3)
	_eq(str(rq["tension"]), "-1", "显式幅度 3（南）→ -1")

	# ── 占领领地钩子：按 bloc 标签（§6 locations.bloc）──
	var st := {}
	var rt := DlcSystem.record_territory_captured(st, "north", dlc)
	assert(bool(rt["ok"]), "占领北方领地应写张力")
	_eq(str(rt["tension"]), "2", "占领 north 领地 → +2")
	assert(not String(rt.get("todo", "")).is_empty(), "占领领地幅度应标 TODO（设计稿未给数值）")
	rt = DlcSystem.record_territory_captured(st, "free", dlc)
	assert(not bool(rt["ok"]), "free（自由市）不属南北方 → 拒绝")
	_eq(String(rt["reason"]), "unknown_bloc", "free 的 reason=unknown_bloc")
	rt = DlcSystem.record_territory_captured(st, "south", dlc, 4)
	_eq(str(rt["tension"]), "-2", "占领 south 领地（显式幅度 4）→ -2")

	# ── 倾向 ──
	_eq(DlcSystem.tension_side(-1), "south", "负数 = 偏南")
	_eq(DlcSystem.tension_side(1), "north", "正数 = 偏北")
	_eq(DlcSystem.tension_side(0), "neutral", "0 = 中立")
	print("[TEST] dlc_entry tension ok (定向/累积/-100..100 边界/任务·领地钩子/拒绝路径)")


# ══════════════════════════════════════════════════════════════
# 2) 加冕决战 Boss 判定（纯逻辑）
# ══════════════════════════════════════════════════════════════

func _test_boss_logic() -> void:
	# §4.3：偏南 → 北方勃兰登堡；偏北 → 南方巴伐利亚
	_eq(DlcSystem.climax_boss(dlc, -1), "brandenburg", "张力 <0（偏南）→ 勃兰登堡为 Boss")
	_eq(DlcSystem.climax_boss(dlc, -100), "brandenburg", "张力 -100（极南）→ 勃兰登堡")
	_eq(DlcSystem.climax_boss(dlc, 1), "bavaria", "张力 >0（偏北）→ 巴伐利亚为 Boss")
	_eq(DlcSystem.climax_boss(dlc, 100), "bavaria", "张力 +100（极北）→ 巴伐利亚")

	# == 0：设计稿未定 → 默认 south_boss 并标 TODO（确定性，不随机）
	var d0 := DlcSystem.climax_decision(dlc, 0)
	_eq(String(d0["boss"]), "bavaria", "张力 ==0 默认回落到 south_boss（巴伐利亚）")
	_eq(String(d0["side"]), "neutral", "==0 的倾向为 neutral")
	assert(String(d0.get("todo", "")).contains("TODO"), "==0 应带 TODO 标注")
	assert(not String(d0["rule"]).is_empty(), "==0 应给出裁决说明文案")

	# 决策明细：south_boss / north_boss 来自 endgame_climax
	var dn := DlcSystem.climax_decision(dlc, -5)
	_eq(String(dn["boss"]), String(dlc["endgame_climax"]["north_boss"]), "偏南取 endgame_climax.north_boss")
	var dp := DlcSystem.climax_decision(dlc, 5)
	_eq(String(dp["boss"]), String(dlc["endgame_climax"]["south_boss"]), "偏北取 endgame_climax.south_boss")

	# DLC 关闭 → 无 Boss
	_eq(DlcSystem.climax_boss({}, 5), "", "DLC 关闭时无加冕决战 Boss（原版）")
	assert(String(DlcSystem.climax_decision({}, 5)["boss"]).is_empty(), "DLC 关闭时决策 boss 为空")

	# Boss 显示名（七选帝侯条目）
	_eq(DlcSystem.climax_boss_name(dlc, "bavaria"), "马克西米利安一世", "巴伐利亚 Boss 名")
	_eq(DlcSystem.climax_boss_name(dlc, "brandenburg"), "格奥尔格·威廉·冯·霍亨索伦", "勃兰登堡 Boss 名")
	print("[TEST] dlc_entry boss ok (三态判定 + ==0 TODO + DLC 关闭无 Boss)")


# ══════════════════════════════════════════════════════════════
# 3) 开关入口 + League 场景（异步，需 autoload）
# ══════════════════════════════════════════════════════════════

func _run_async() -> void:
	await process_frame
	save = root.get_node_or_null("SaveSystem")
	cdb = root.get_node_or_null("ContentDB")
	assert(save != null, "SaveSystem autoload 缺失")
	assert(cdb != null, "ContentDB autoload 缺失")
	await _test_menu_switch()
	await _test_league_climax()
	_test_disabled_noop()
	# 收尾：恢复原版状态，避免影响其它测试
	save.data["dlc_enabled"] = ""
	save.data.erase(DlcSystem.TENSION_KEY)
	save.data.erase(DlcSystem.CLIMAX_KEY)
	cdb.load_dlc()
	save.new_game(0)
	save.save_game(0)
	print("[TEST] dlc_entry ALL PASS")
	quit()


# ── 主菜单开关 ───────────────────────────────────────────────

func _test_menu_switch() -> void:
	for i in save.SLOT_COUNT:
		save.delete_slot(i)
	save.new_game(0)
	save.save_game(0)
	save.data["dlc_enabled"] = ""
	assert(not cdb.load_dlc(), "新档默认不启用 DLC")

	var mm = await _spawn("res://scenes/main_menu.tscn")
	mm.set("navigate", false)
	assert(not mm.is_dlc_enabled(), "菜单读存档键：默认未启用")
	var btn = mm.get("_dlc_button")
	assert(btn is Button, "存档区应有 DLC 开关按钮（DlcToggle）")
	assert(String((btn as Button).name) == "DlcToggle", "开关节点名应为 DlcToggle")
	assert(String((btn as Button).text).contains("未启用"), "未启用时按钮显示「未启用」")
	assert(not (btn as Button).button_pressed, "未启用时按钮未勾选")
	var hint = mm.get("_dlc_hint")
	assert(hint is Label, "应有 DLC 状态提示行")
	assert(String((hint as Label).text).contains("未启用"), "提示行写明未启用")

	# 勾选 → 写存档键 + 落盘 + ContentDB 立即生效
	assert(mm.set_dlc_enabled(true), "set_dlc_enabled(true) 应返回 true")
	_eq(String(save.data.get("dlc_enabled", "")), DLC_ID, "勾选写入存档键 dlc_enabled")
	assert(cdb.is_dlc_enabled(), "ContentDB 应立即重判为启用")
	assert(mm.is_dlc_enabled(), "菜单读回为已启用")
	assert(String((btn as Button).text).contains("开启"), "开启时按钮显示「开启」")
	assert((btn as Button).button_pressed, "开启时按钮为按下态")
	var on_disk := _load(save.slot_path(save.current_slot))
	_eq(String(on_disk.get("dlc_enabled", "")), DLC_ID, "开关已落盘到当前存档槽")

	# 取消勾选（模拟按钮 toggled(false)）→ 空串 + 原版
	mm._on_dlc_toggled(false)
	_eq(String(save.data.get("dlc_enabled", "")), "", "取消勾选写空串")
	assert(not cdb.is_dlc_enabled(), "ContentDB 回到原版")
	assert(String((btn as Button).text).contains("未启用"), "关闭后按钮显示「未启用」")
	var off_disk := _load(save.slot_path(save.current_slot))
	_eq(String(off_disk.get("dlc_enabled", "")), "", "取消勾选也落盘")

	# 旧档缺键（无 DLC 存档）→ 按未启用处理
	save.data.erase("dlc_enabled")
	mm._refresh_dlc_switch()
	assert(not mm.is_dlc_enabled(), "旧档缺 dlc_enabled 键时按未启用处理")
	assert(String((btn as Button).text).contains("未启用"), "缺键时显示「未启用」")

	mm.queue_free()
	await process_frame
	print("[TEST] dlc_entry menu_switch ok (勾选/取消/落盘/缺键=未启用)")


# ── 联赛：T3 第 1 名 → 加冕决战 Boss ────────────────────────

func _test_league_climax() -> void:
	# ── A. DLC 开启 + 偏南（张力 -40）→ 勃兰登堡 ──
	save.new_game(0)
	save.data["dlc_enabled"] = DLC_ID
	assert(cdb.load_dlc(), "DLC 应启用")
	save.data[DlcSystem.TENSION_KEY] = -40
	save.data.erase(DlcSystem.CLIMAX_KEY)
	_set_king_season()
	var lg = await _spawn("res://scenes/league.tscn")
	_eq(lg.climax_boss(), "brandenburg", "未判定时按当前张力现算（偏南 → 勃兰登堡）")
	lg._finish(1)
	var c = save.data.get(DlcSystem.CLIMAX_KEY, null)
	assert(c is Dictionary, "T3 第 1 名后应写入 climax 判定")
	var clash: Dictionary = c
	_eq(String(clash["boss"]), "brandenburg", "偏南（-40）→ 勃兰登堡为加冕决战 Boss")
	_eq(str(int(clash["tension"])), "-40", "判定记录张力 -40")
	_eq(String(clash["side"]), "south", "判定记录倾向 south")
	_eq(String(clash["name"]), "格奥尔格·威廉·冯·霍亨索伦", "判定记录 Boss 显示名")
	assert(bool(clash.get("resolved", false)), "判定应标 resolved")
	_eq(lg.climax_boss(), "brandenburg", "climax_boss() 读回已判定 Boss")
	var status_label = lg.get("_status")
	assert(status_label is Label, "联赛场景应有状态栏")
	assert(String((status_label as Label).text).contains("加冕决战"), "状态栏应提示加冕决战 Boss")
	lg.queue_free()
	await process_frame

	# ── B. 偏北（张力 +40）→ 巴伐利亚 ──
	save.data[DlcSystem.TENSION_KEY] = 40
	save.data.erase(DlcSystem.CLIMAX_KEY)
	_set_king_season()
	lg = await _spawn("res://scenes/league.tscn")
	lg._finish(1)
	assert(save.data.get(DlcSystem.CLIMAX_KEY) is Dictionary, "偏北也应写入判定")
	_eq(String((save.data[DlcSystem.CLIMAX_KEY] as Dictionary)["boss"]), "bavaria",
		"偏北（+40）→ 巴伐利亚为加冕决战 Boss")
	lg.queue_free()
	await process_frame

	# ── C. 张力 == 0 → 默认巴伐利亚 + TODO ──
	save.data[DlcSystem.TENSION_KEY] = 0
	save.data.erase(DlcSystem.CLIMAX_KEY)
	_set_king_season()
	lg = await _spawn("res://scenes/league.tscn")
	lg._finish(1)
	var c0: Dictionary = save.data[DlcSystem.CLIMAX_KEY]
	_eq(String(c0["boss"]), "bavaria", "张力 ==0 默认巴伐利亚")
	_eq(String(c0["side"]), "neutral", "张力 ==0 倾向 neutral")
	assert(String(c0.get("todo", "")).contains("TODO"), "张力 ==0 判定带 TODO")
	lg.queue_free()
	await process_frame

	# ── D. 非第 1 名不判定 ──
	save.data[DlcSystem.TENSION_KEY] = -20
	save.data.erase(DlcSystem.CLIMAX_KEY)
	_set_king_season()
	lg = await _spawn("res://scenes/league.tscn")
	lg._finish(3)
	assert(not save.data.has(DlcSystem.CLIMAX_KEY), "T3 第 3 名不应判定加冕决战 Boss")
	lg.queue_free()
	await process_frame

	# ── E. 非最终层第 1 名不判定 ──
	save.data.erase(DlcSystem.CLIMAX_KEY)
	save.data["league"] = {
		"league_id": "village", "league_index": 0, "current_match": 3, "total_match": 3,
		"win": 3, "loss": 0, "unknown": 0, "ranking_points": 0,
		"total_league_passed": 0, "complete_one_league": false, "league_repeat": 0,
		"season_day": 0, "days_left": 28, "last_rank": 0, "finished": false,
		"match_results": ["win", "win", "win"],
	}
	lg = await _spawn("res://scenes/league.tscn")
	lg._finish(1)
	assert(not save.data.has(DlcSystem.CLIMAX_KEY), "第 1 层第 1 名不应判定加冕决战 Boss")
	lg.queue_free()
	await process_frame
	print("[TEST] dlc_entry league_climax ok (T3 冠军三态判定 / 非冠军与非最终层不触发)")


# ── DLC 关闭：一切 no-op ────────────────────────────────────

func _test_disabled_noop() -> void:
	save.data["dlc_enabled"] = ""
	save.data.erase(DlcSystem.TENSION_KEY)
	save.data.erase(DlcSystem.CLIMAX_KEY)
	assert(not cdb.load_dlc(), "DLC 关闭")
	# ContentDB 接口：张力不写、Boss 为空
	var s := {"imperial_tension": 5}
	var r: Dictionary = cdb.record_tension(s, "golden", 3)
	assert(not bool(r["ok"]), "DLC 关闭时 record_tension 应拒绝")
	_eq(String(r["reason"]), "dlc_disabled", "关闭时 reason=dlc_disabled")
	_eq(str(int(s["imperial_tension"])), "5", "DLC 关闭时张力值不被修改")
	assert(not bool(cdb.record_quest_tension(s, "golden", true)["ok"]), "关闭时任务钩子不写")
	assert(not bool(cdb.record_territory_tension(s, "south")["ok"]), "关闭时领地钩子不写")
	_eq(cdb.climax_boss(save.data), "", "关闭时 climax_boss 为空")
	assert(String(cdb.climax_decision(save.data)["boss"]).is_empty(), "关闭时决策 boss 为空")
	# 存档里不应出现张力键（原版不产生）
	assert(not save.data.has(DlcSystem.TENSION_KEY), "DLC 关闭时不应产生 imperial_tension 键")
	assert(not save.data.has(DlcSystem.CLIMAX_KEY), "DLC 关闭时不应产生 climax 键")

	# 开启后同一批接口可用（对照）
	save.data["dlc_enabled"] = DLC_ID
	assert(cdb.load_dlc())
	var s2 := {}
	var r2: Dictionary = cdb.record_quest_tension(s2, "golden", true)
	assert(bool(r2["ok"]), "开启后任务钩子写张力")
	_eq(str(int(s2[DlcSystem.TENSION_KEY])), "2", "开启后任务钩子值 +2")
	_eq(cdb.climax_boss(save.data), "bavaria", "开启后按张力判 Boss")
	save.data["dlc_enabled"] = ""
	assert(not cdb.load_dlc())
	print("[TEST] dlc_entry disabled_noop ok (关闭时张力/Boss 全部 no-op)")


# ══════════════════════════════════════════════════════════════
# 工具
# ══════════════════════════════════════════════════════════════

## T3（king 层）打满 7 场、未结算 —— 点「进行结算」第 1 名即为最终胜利。
func _set_king_season() -> void:
	save.data["league"] = {
		"league_id": "king", "league_index": 3, "current_match": 7, "total_match": 7,
		"win": 7, "loss": 0, "unknown": 0, "ranking_points": 0,
		"total_league_passed": 3, "complete_one_league": true, "league_repeat": 0,
		"season_day": 0, "days_left": 28, "last_rank": 0, "finished": false,
		"match_results": ["win", "win", "win", "win", "win", "win", "win"],
	}


func _spawn(path: String) -> Node:
	var packed = load(path)
	assert(packed != null, "场景加载失败：%s" % path)
	var inst = packed.instantiate()
	assert(inst != null, "场景实例化失败：%s" % path)
	root.add_child(inst)
	await create_timer(0.25).timeout
	return inst


func _eq(got: String, want: String, what: String) -> void:
	assert(got == want, "%s：期望 %s，实际 %s" % [what, want, got])
