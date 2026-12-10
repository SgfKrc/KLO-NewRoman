extends SceneTree
## 战斗闭环测试：实例化 battle.tscn，轮询等待结算完成，验证奖励发放与存档写入。
## 半实时战斗时长不固定（射程/移速/攻速决定），因此按"金币是否到账"轮询，上限 40s。


func _initialize() -> void:
	_run()


func _run() -> void:
	var save_sys = root.get_node_or_null("SaveSystem")
	if save_sys == null:
		push_error("[TEST] SaveSystem 未就绪")
		quit(1)
		return
	save_sys.data = save_sys._default_data()
	var gold_before := int(save_sys.data["gold"])

	var inst = load("res://scenes/battle.tscn").instantiate()
	root.add_child(inst)

	var waited := 0.0
	while waited < 40.0:
		await create_timer(0.5).timeout
		waited += 0.5
		if int(save_sys.data["gold"]) > gold_before:
			break
	var gold_after := int(save_sys.data["gold"])
	if gold_after <= gold_before:
		push_error("[TEST] 战斗结算未发放奖励 (gold %d -> %d, waited %.1fs)" % [
			gold_before, gold_after, waited])
		quit(1)
		return
	print("[TEST] battle settle ok (gold %d -> %d, waited %.1fs)" % [gold_before, gold_after, waited])
	print("[TEST] BATTLE FLOW PASS")
	quit()
