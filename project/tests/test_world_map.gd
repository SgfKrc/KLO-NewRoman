extends SceneTree
## 世界地图测试：解放领地扣 Gold + 存档落盘。


func _initialize() -> void:
	_run()


func _run() -> void:
	var content_db = root.get_node_or_null("ContentDB")
	var save_sys = root.get_node_or_null("SaveSystem")
	if content_db == null or save_sys == null:
		push_error("[TEST] autoload 未就绪")
		quit(1)
		return
	content_db.load_all()
	save_sys.data = save_sys._default_data()

	var inst = load("res://scenes/world_map.tscn").instantiate()
	root.add_child(inst)
	await create_timer(0.5).timeout

	var gold_before := int(save_sys.data["gold"])
	assert(inst.get_node("Header/Title").text == "世界地图")
	inst._on_liberate("village_01")
	if int(save_sys.data["gold"]) != gold_before - 100:
		push_error("[TEST] 解放未扣 Gold (%d -> %d)" % [gold_before, int(save_sys.data["gold"])])
		quit(1)
		return
	if not bool(save_sys.data["locations"].get("village_01", {}).get("liberated", false)):
		push_error("[TEST] 解放状态未写存档")
		quit(1)
		return
	print("[TEST] world map liberate ok (gold %d -> %d)" % [gold_before, int(save_sys.data["gold"])])
	assert(not save_sys.data.has("imperial_tension"))
	save_sys.data.gold = 400
	save_sys.data.dlc_enabled = "magna_germania"
	save_sys.data.imperial_tension = -2
	inst._refresh()
	assert(save_sys.data.imperial_tension == -2, "地图预览不能改变张力")
	inst._on_liberate("village_02")
	assert(save_sys.data.imperial_tension == 0 and save_sys.data.gold == 300, "北方解放与围城张力一致，付费无战利品")
	inst._on_liberate("village_02")
	assert(save_sys.data.imperial_tension == 0 and save_sys.data.gold == 300, "重复解放不扣钱也不改张力")
	inst._on_liberate("village_03")
	assert(save_sys.data.imperial_tension == -2 and save_sys.data.achievements_state.C1.is_achieved)
	inst._on_liberate("capital_01")
	assert(save_sys.data.imperial_tension == -2 and save_sys.data.gold == 200, "金币不足不改张力")
	assert(save_sys.load_game() and save_sys.data.imperial_tension == -2, "读档保留张力")
	save_sys.data.dlc_enabled = ""
	inst._on_liberate("village_05")
	assert(save_sys.data.imperial_tension == -2, "关闭 DLC 不推进张力")
	save_sys.data.gold = 10000
	save_sys.data.achievements_state.M1 = {"count": 1, "is_achieved": true}
	var ids: Array = inst._ordered_location_ids()
	for id in ids:
		inst._on_liberate(id, true)
		var total: int = save_sys.data.locations.size()
		assert(save_sys.data.achievements_state.C2.is_achieved == (total >= 7))
		assert(save_sys.data.achievements_state.C3.is_achieved == (total == 14))
	assert(save_sys.load_game() and save_sys.data.locations.size() == 14)
	var balance := int(save_sys.data.gold)
	inst._refresh()
	inst._on_liberate("capital_01", true)
	assert(save_sys.data.gold == balance and save_sys.data.achievements_state.C3.count == 1)
	assert(save_sys.data.achievements_state.M1.is_achieved, "原版领地解锁不覆盖已存 DLC 成就")

	inst.queue_free()
	await create_timer(0.2).timeout
	print("[TEST] WORLD MAP PASS")
	quit()
