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

	inst.queue_free()
	await create_timer(0.2).timeout
	print("[TEST] WORLD MAP PASS")
	quit()
