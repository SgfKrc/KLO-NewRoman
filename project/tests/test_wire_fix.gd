extends SceneTree
## 接线修复回归（docs/wire-fix.md 的 A3 / A4 / A5）：
##   godot --headless --path <project> --script res://tests/test_wire_fix.gd
##
##   A3  设施↔招募断键：设施存档唯一事实源 = "upgrade_facility"；
##       升级行政厅 Lv1/Lv2 → 森林/山地/城市解锁（系统链 + 招募场景实际读取链）。
##   A4  世界地图↔围城双轨：已解放 = locations[id].liberated（并集旧围城战绩 siege_points.captured）；
##       地图解放写 locations + 镜像 siege_points；围城胜利（lead 合入的 patch）写 locations。
##   A5  终局输入：build_snapshot 补齐 achievements / gold / kurestal / difficulty，
##       分母升级 41、声望 12、独特角色 10/12/13。

const UFS := preload("res://scripts/systems/upgrade_facility_system.gd")
const RecruitmentSystem := preload("res://scripts/systems/recruitment_system.gd")
const EGS := preload("res://scripts/systems/end_game_system.gd")
const SiegeSystem := preload("res://scripts/systems/siege_system.gd")

var _fails := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_a3_key_and_chain()
	_test_a4_liberation_model()
	_test_a4_siege_capture_contract()
	await _test_a3_recruitment_scene_reads_facility_key()
	await _test_a4_world_map_scene()
	await _test_a3_upgrade_scene_migrates_legacy_key()
	await _test_a5_end_game_scene_snapshot()
	if _fails > 0:
		print("[TEST] wire_fix FAILED (%d)" % _fails)
		quit(1)
		return
	print("[TEST] wire_fix ALL PASS")
	quit()


func _check(cond: bool, msg: String = "") -> void:
	if cond:
		return
	_fails += 1
	push_error("[TEST][FAIL] %s" % msg)


func _load(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


# ────────────────────────────── A3 ──────────────────────────────

## 系统链：单一事实源 "upgrade_facility"，旧键只读兼容，升级行政厅解锁三个招募地点。
func _test_a3_key_and_chain() -> void:
	var data := UFS.load_data()
	_check(not data.is_empty(), "upgrade_facility.json 缺失")
	_check(UFS.SAVE_KEY == "upgrade_facility", "事实源键应为 upgrade_facility")
	var save := {}
	_check(not RecruitmentSystem.unlock_ok("forest", UFS.state_from_save(save)), "未升级时森林锁定")
	var r1 := UFS.upgrade(UFS.state_from_save(save), data, "admin", 5000)
	_check(bool(r1["ok"]), "行政厅 Lv1 应可购买")
	UFS.write_to_save(save, r1["state"])
	var fac1 := UFS.state_from_save(save)
	_check(RecruitmentSystem.unlock_ok("forest", fac1), "行政厅 Lv1 → 森林解锁")
	_check(RecruitmentSystem.unlock_ok("mountain", fac1), "行政厅 Lv1 → 山地解锁")
	_check(not RecruitmentSystem.unlock_ok("city", fac1), "城市仍需 Lv2")
	var r2 := UFS.upgrade(fac1, data, "admin", int(r1["gold"]))
	_check(bool(r2["ok"]), "行政厅 Lv2 应可购买")
	UFS.write_to_save(save, r2["state"])
	var fac2 := UFS.state_from_save(save)
	_check(RecruitmentSystem.unlock_ok("city", fac2), "行政厅 Lv2 → 城市解锁")
	_check(not save.has("facilities"), "不得双写旧键 facilities")
	# 旧键只读兼容（旧档迁移：写一次后旧键消失）
	var legacy := {"facilities": {"admin": 0}}
	_check(RecruitmentSystem.unlock_ok("forest", UFS.state_from_save(legacy)), "旧键应能读回")
	UFS.write_to_save(legacy, UFS.state_from_save(legacy))
	_check(not legacy.has("facilities"), "迁移后旧键应被清掉")
	_check(int((legacy["upgrade_facility"] as Dictionary)["admin"]) == 0)
	print("[TEST] wire_fix A3 系统链 ok (Lv1→森林/山地, Lv2→城市, 单键不双写)")


## 场景链：招募界面 _facilities() 读的就是 upgrade_facility 键。
func _test_a3_recruitment_scene_reads_facility_key() -> void:
	var save_sys = root.get_node_or_null("SaveSystem")
	if save_sys == null:
		_check(false, "SaveSystem autoload 未就绪")
		return
	save_sys.data = save_sys._default_data()
	save_sys.data["gold"] = 5000
	# 只写 upgrade_facility（等同升级设施界面刚升到行政厅 Lv2）
	UFS.write_to_save(save_sys.data, {"admin": 1, "training": -1, "battle": -1, "quest": -1})
	var inst = load("res://scenes/recruitment.tscn").instantiate()
	root.add_child(inst)
	await create_timer(0.4).timeout
	var fac: Dictionary = inst._facilities()
	_check(int(fac.get("admin", -9)) == 1, "招募场景应读到 upgrade_facility.admin=1，实际 %d" % int(fac.get("admin", -9)))
	_check(RecruitmentSystem.unlock_ok("city", fac), "招募场景读取链：行政厅 Lv2 → 城市解锁")
	_check(not save_sys.data.has("facilities"), "招募场景刷新不应写旧键")
	inst.queue_free()
	await create_timer(0.2).timeout
	print("[TEST] wire_fix A3 场景链 ok (recruitment._facilities() → upgrade_facility)")


## 升级设施场景：旧键 facilities 入职读 → 升级 → 写 upgrade_facility 并迁掉旧键。
func _test_a3_upgrade_scene_migrates_legacy_key() -> void:
	var save_sys = root.get_node_or_null("SaveSystem")
	if save_sys == null:
		_check(false, "SaveSystem autoload 未就绪")
		return
	save_sys.data = save_sys._default_data()
	save_sys.data["gold"] = 20000
	save_sys.data["facilities"] = {"admin": 0}   # 旧调试键（历史数据）
	var inst = load("res://scenes/upgrade_facility.tscn").instantiate()
	root.add_child(inst)
	await create_timer(0.4).timeout
	_check(int(inst._state.get("admin", -9)) == 0, "升级设施应兼容读旧键 facilities（admin=0）")
	inst._on_upgrade("admin")
	_check(not save_sys.data.has("facilities"), "写档后旧键 facilities 应被迁移删除")
	var written: Dictionary = save_sys.data.get("upgrade_facility", {})
	_check(int(written.get("admin", -9)) == 1, "新键应写入 admin=1（Lv2），实际 %d" % int(written.get("admin", -9)))
	inst.queue_free()
	await create_timer(0.2).timeout
	print("[TEST] wire_fix A3 迁移 ok (facilities → upgrade_facility, 旧键清零)")


# ────────────────────────────── A4 ──────────────────────────────

## 归属模型：locations.liberated 为准；旧档只有 siege_points.captured 也算已解放（并集去重）。
func _test_a4_liberation_model() -> void:
	var save := {}
	_check(not EGS.location_liberated(save, "village_01"), "空档不该算已解放")
	EGS.mark_location_liberated(save, "village_01", "map")
	_check(EGS.location_liberated(save, "village_01"))
	_check(String(save["locations"]["village_01"]["source"]) == "map")
	_check(EGS.liberated_ids(save) == ["village_01"])
	# 旧档：围城胜利只写了 siege_points
	save["siege_points"] = {"village_02": {"captured": true, "state": "SIEGED"}}
	_check(EGS.location_liberated(save, "village_02"), "旧档围城战绩应算已解放")
	_check(EGS.location_source(save, "village_02") == "siege_points")
	_check(EGS.location_source(save, "village_01") == "locations")
	var ids: Array = EGS.liberated_ids(save)
	_check(ids.size() == 2, "并集应去重计 2 个，实际 %s" % str(ids))
	# 统计：known_ids 限定范围，同一 id 只算一次
	var sum := EGS.territory_summary(save, 14, ["village_01", "village_02", "town_01"])
	_check(int(sum["liberated"]) == 2 and int(sum["total"]) == 3, "领地统计 2/3")
	_check(int(sum["pct"]) == 66, "2/3 应为 66%%，实际 %d" % int(sum["pct"]))
	# 镜像：地图解放同步围城战绩（状态 SIEGED），不覆盖已有战绩字段
	save["siege_points"]["village_01"] = {"state": "UNAVAILABLE", "captured": false, "siege_end_day": 7}
	EGS.mirror_siege_capture(save, "village_01", "map")
	var sp: Dictionary = save["siege_points"]["village_01"]
	_check(bool(sp["captured"]) and String(sp["state"]) == "SIEGED")
	_check(int(sp.get("siege_end_day", -1)) == 7, "镜像不应覆盖围城记录其它字段")
	print("[TEST] wire_fix A4 归属 ok (locations 为准, 旧围城战绩并集去重, 地图镜像战绩)")


## 围城胜 → locations（lead 合入的 6 行 patch 的契约）：终局统计立即可见。
func _test_a4_siege_capture_contract() -> void:
	var data := _load("res://data/siege.json")
	_check(not data.is_empty(), "siege.json 缺失")
	var st := SiegeSystem.new_point_state()
	var start := SiegeSystem.start_siege("village_01", st, data, 1, [], 999999)
	_check(bool(start.get("ok", false)), "应能开始围城：%s" % String(start.get("reason", "")))
	if not bool(start.get("ok", false)):
		return
	var res := SiegeSystem.resolve_siege("village_01", start["state"], data, true, 30)
	_check(bool(res.get("captured", false)), "围城胜利应 captured=true")
	var save := {"siege_points": {"village_01": res["state"]}}
	# patch 行为：围城胜利写 locations（source="siege"）
	EGS.mark_location_liberated(save, "village_01", "siege")
	_check(bool(save["locations"]["village_01"]["liberated"]), "围城胜应写 locations.liberated")
	_check(String(save["locations"]["village_01"]["source"]) == "siege")
	_check(EGS.location_source(save, "village_01") == "locations", "有 locations 条目时来源应为 locations")
	# 终局领地统计立即计入（不再依赖并集兜底）
	var sum := EGS.territory_summary(save, 14)
	_check(int(sum["liberated"]) == 1 and int(sum["pct"]) == 7, "围城攻占应计入领地：%s" % str(sum["raw"]))
	print("[TEST] wire_fix A4 围城写 locations 契约 ok (captured → locations.liberated → 终局计入)")


## 场景链：世界地图花金币解放 → locations + siege_points 镜像，已解放不再扣钱。
func _test_a4_world_map_scene() -> void:
	var content_db = root.get_node_or_null("ContentDB")
	var save_sys = root.get_node_or_null("SaveSystem")
	if content_db == null or save_sys == null:
		_check(false, "autoload 未就绪")
		return
	content_db.load_all()
	save_sys.data = save_sys._default_data()
	save_sys.data["gold"] = 500
	var inst = load("res://scenes/world_map.tscn").instantiate()
	root.add_child(inst)
	await create_timer(0.4).timeout
	inst._on_liberate("village_01")
	var loc: Dictionary = save_sys.data.get("locations", {}).get("village_01", {})
	_check(bool(loc.get("liberated", false)), "地图解放应写 locations.liberated=true")
	_check(String(loc.get("source", "")) == "map")
	_check(int(loc.get("price_paid", -1)) == 100, "应记录实付 100 金币")
	var sp: Dictionary = save_sys.data.get("siege_points", {}).get("village_01", {})
	_check(bool(sp.get("captured", false)), "地图解放应镜像 siege_points")
	_check(String(sp.get("state", "")) == "SIEGED")
	# 已解放（或围城已攻占）的领地不再扣钱
	var gold_after := int(save_sys.data.get("gold", 0))
	save_sys.data["siege_points"]["village_02"] = {"captured": true, "state": "SIEGED"}
	inst._on_liberate("village_02")
	_check(int(save_sys.data.get("gold", 0)) == gold_after, "围城已攻占的领地在世界地图不该再花钱")
	inst.queue_free()
	await create_timer(0.2).timeout
	print("[TEST] wire_fix A4 地图场景 ok (扣费写 locations + 镜像战绩, 已解放不再扣钱)")


# ────────────────────────────── A5 ──────────────────────────────

## 场景链：终局场景快照读到 difficulty / 成就 / 金币 / 设施，分母按规格（41）。
func _test_a5_end_game_scene_snapshot() -> void:
	var save_sys = root.get_node_or_null("SaveSystem")
	if save_sys == null:
		_check(false, "SaveSystem autoload 未就绪")
		return
	save_sys.data = save_sys._default_data()
	save_sys.data["gold"] = 10000
	save_sys.data["kurestal"] = 50
	save_sys.data["difficulty"] = 2   # Insane
	save_sys.data["upgrade_facility"] = {"admin": 0, "training": -1, "battle": -1, "quest": -1}
	save_sys.data["achievements_state"] = {"Q1": {"is_achieved": true}, "Q2": {"is_achieved": false},
		"unknown": {"is_achieved": true}}
	var inst = load("res://scenes/end_game.tscn").instantiate()
	root.add_child(inst)
	await create_timer(0.4).timeout
	var snap: Dictionary = inst._build_snapshot()
	_check(int(snap.get("difficulty_index", -1)) == 2, "终局应读到存档难度 Insane，实际 %d" % int(snap.get("difficulty_index", -1)))
	_check(String(snap.get("difficulty_mode", "")) == "Insane")
	_check(int(snap.get("achieved_achievements", -1)) == 1, "终局只累计已达成的有效成就")
	_check(save_sys.data.achievements_state.unknown.is_achieved, "计算终局分数时保留未知成就")
	_check(int(snap.get("total_achievements", 0)) == 54, "成就总数应为 54，实际 %d" % int(snap.get("total_achievements", 0)))
	_check(int(snap.get("gold", -1)) == 10000 and int(snap.get("kurestal", -1)) == 50, "终局应读到 gold/kurestal")
	_check(int(snap.get("upgrades_pct", -1)) == 2, "设施 1 级 / 41 = 2%%，实际 %d" % int(snap.get("upgrades_pct", -1)))
	_check(int(snap.get("ava_uni_char", -1)) == 13, "Insane 独特角色满分应为 13")
	# 三项权重输入不再是空：compute 里名人堂/资源/难度都有非 0 可能
	var res := EGS.compute(snap, _load("res://data/end_game.json"))
	_check(int(_term(res, "difficulty")["score"]) == 2000, "Insane 难度项 2000")
	_check(int(_term(res, "hall_of_fame")["full"]) == 54)
	_check(int(_term(res, "resources")["score"]) == int((10000 + 680 * 50) * 0.002),
		"资源项应按 gold/kurestal 计算")
	inst.queue_free()
	await create_timer(0.2).timeout
	print("[TEST] wire_fix A5 终局场景 ok (difficulty/成就/资源/分母 41·13 全部到位)")


func _term(result: Dictionary, key: String) -> Dictionary:
	for t in result.get("terms", []):
		if String(t.get("key", "")) == key:
			return t
	return {}
