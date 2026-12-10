extends SceneTree
## 视觉验证 demo：自动依次展示训练场与战斗场景。
## 用法（非 headless，配合截图脚本按时间抓窗口）：
##   godot --path project --script res://tests/demo.gd
##
## 注意：--script 模式下 autoload 名称编译期不可见，用 root.get_node 动态获取；
## 并手动完成 boot 场景的初始化（ContentDB.load_all + SaveSystem 默认存档）。

const TRAINING_AT := 1.5
const BATTLE_AT := 5.0
const END_AT := 17.0


func _initialize() -> void:
	_run()


func _run() -> void:
	var content_db = root.get_node_or_null("ContentDB")
	var save_sys = root.get_node_or_null("SaveSystem")
	if content_db:
		content_db.load_all()
	if save_sys:
		save_sys.data = save_sys._default_data()

	await create_timer(TRAINING_AT).timeout
	var training = load("res://scenes/training.tscn").instantiate()
	root.add_child(training)
	print("[DEMO] training shown")

	await create_timer(BATTLE_AT - TRAINING_AT).timeout
	training.queue_free()
	var battle = load("res://scenes/battle.tscn").instantiate()
	root.add_child(battle)
	print("[DEMO] battle shown")

	await create_timer(END_AT - BATTLE_AT).timeout
	print("[DEMO] done")
	quit()
