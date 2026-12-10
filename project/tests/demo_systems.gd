extends SceneTree
## 四大系统场景视觉 demo（配合截图脚本按时间抓窗口）：
##   godot --path project --script res://tests/demo_systems.gd

const SCENES := [
	"res://scenes/league.tscn",
	"res://scenes/siege.tscn",
	"res://scenes/quest.tscn",
	"res://scenes/achievement.tscn",
]
const FIRST_AT := 2.0
const HOLD := 4.0


func _initialize() -> void:
	_run()


func _run() -> void:
	var content_db = root.get_node_or_null("ContentDB")
	var save_sys = root.get_node_or_null("SaveSystem")
	if content_db:
		content_db.load_all()
	if save_sys:
		save_sys.data = save_sys._default_data()

	await create_timer(FIRST_AT).timeout
	for path: String in SCENES:
		var inst = load(path).instantiate()
		root.add_child(inst)
		print("[DEMO] shown ", path)
		await create_timer(HOLD).timeout
		inst.queue_free()
		await create_timer(0.3).timeout
	quit()
