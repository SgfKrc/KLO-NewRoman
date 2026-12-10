extends SceneTree
## 世界地图视觉 demo（配合截图脚本）：
##   godot --path project --script res://tests/demo_map.gd


func _initialize() -> void:
	_run()


func _run() -> void:
	var content_db = root.get_node_or_null("ContentDB")
	var save_sys = root.get_node_or_null("SaveSystem")
	if content_db:
		content_db.load_all()
	if save_sys:
		save_sys.data = save_sys._default_data()
	await create_timer(1.5).timeout
	var inst = load("res://scenes/world_map.tscn").instantiate()
	root.add_child(inst)
	print("[DEMO] world map shown")
	await create_timer(10.0).timeout
	quit()
