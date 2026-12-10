extends SceneTree
## 战斗场景 headless 冒烟测试：实例化 battle.tscn 跑 8 秒，无崩溃即通过。


func _initialize() -> void:
	_run()


func _run() -> void:
	var packed = load("res://scenes/battle.tscn")
	if packed == null:
		push_error("[TEST] battle.tscn 加载失败")
		quit(1)
		return
	var inst = packed.instantiate()
	root.add_child(inst)
	await create_timer(8.0).timeout
	inst.queue_free()
	await create_timer(0.2).timeout
	print("[TEST] battle scene PASS (ran without crash)")
	quit()
