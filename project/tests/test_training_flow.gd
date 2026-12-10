extends SceneTree
## 训练闭环流程测试（B1 接线后，第三轮补训练项）：
##   选训练项（原版默认「休息」= 0 天不训练，这里点选「健身」）→ 买训练天数
##   （真实曲线：1 号 = 6 天 / 3 TP）→ 逐日 tick 推进 DaysTrained → 训练项里程碑涨四维
##   → 结业（is_in_training=false）→ 等级成长 → Lv.5 后进阶扣 20 Kurestal → 存档字段变化。
## 注意：--script 模式下 autoload 名称在编译期不可见，需通过 root 动态获取。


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
	save_sys.data["player_unit"] = {"unit_id": "archer", "tier": 1, "level": 1, "xp": 0, "days_trained": 0}

	var inst = load("res://scenes/training.tscn").instantiate()
	root.add_child(inst)
	await create_timer(0.5).timeout

	# 1) 选训练项：原版默认选中「休息」（0 号 = 0 天 / 0 TP，不安排训练），这里点选
	#    「健身」（1 号 = 6 天 / 3 TP，真实 trainingDays/trainingTP），再买天数
	inst._on_select_type(1)
	var str_before := int(inst._unit_state["stats"]["strength"])
	var tp_before := int(save_sys.data["tp"])
	inst._on_train()
	var tp_after := int(save_sys.data["tp"])
	if tp_after != tp_before - 3:
		push_error("[TEST] 买 6 天训练应扣 3 TP，实际 %d -> %d" % [tp_before, tp_after])
		quit(1)
		return
	if not bool(inst._unit_state.get("is_in_training", false)):
		push_error("[TEST] 买训练后 is_in_training 应为 true")
		quit(1)
		return
	if int(inst._unit_state.get("training_days_total", 0)) != 6:
		push_error("[TEST] training_days_total 应为 6，实际 %d" % int(inst._unit_state.get("training_days_total", 0)))
		quit(1)
		return
	print("[TEST] buy training days ok (tp %d -> %d, 6 天/3 TP)" % [tp_before, tp_after])

	# 2) 训练中再点「开始训练」= 推进一天（不再扣 TP）
	var tp_mid := int(save_sys.data["tp"])
	inst._on_train()
	if int(save_sys.data["tp"]) != tp_mid:
		push_error("[TEST] 训练中推进一天不应再扣 TP")
		quit(1)
		return
	print("[TEST] in-training advance ok (tp 不变)")

	# 3) 未到 5 级时进阶应失败
	var kur_before := int(save_sys.data["kurestal"])
	inst._on_promote("hunter")
	if int(save_sys.data["kurestal"]) != kur_before:
		push_error("[TEST] 低等级进阶不应扣 Kurestal")
		quit(1)
		return
	print("[TEST] low-level promote blocked ok")

	# 4) 推进剩余天数（含已推进的 1 天）→ 结业 + 等级成长
	for i in 5:
		inst._on_day()
	if bool(inst._unit_state.get("is_in_training", true)):
		push_error("[TEST] 6 天后应结业，实际仍在训")
		quit(1)
		return
	if int(inst._unit_state.get("days_trained", 0)) != 6:
		push_error("[TEST] 结业后 DaysTrained 应为 6，实际 %d" % int(inst._unit_state.get("days_trained", 0)))
		quit(1)
		return
	if int(inst._unit_state.get("level", 1)) < 2:
		push_error("[TEST] 6 天训练应产生等级成长，实际 Lv.%d" % int(inst._unit_state.get("level", 1)))
		quit(1)
		return
	print("[TEST] training completed ok (days=6, Lv.%d, xp=%d)" % [
		int(inst._unit_state.get("level", 1)), int(inst._unit_state.get("xp", 0))])

	# 4b) 训练项四维结算：健身在第 2 / 4 天各 +3 力经验；archer 力 6 → requiredExp 6
	#     → 第 4 天满值 +1，力 6 → 7（反汇编 UpdateTrainingDays / UpdateStatPoint）
	var str_after := int(inst._unit_state["stats"]["strength"])
	if str_after != str_before + 1:
		push_error("[TEST] 健身 6 天应让力 +1（%d → %d），实际 %d" % [str_before, str_before + 1, str_after])
		quit(1)
		return
	print("[TEST] training item stats ok (力 %d -> %d, 健身第 2/4 天 +3 经验)" % [str_before, str_after])

	# 5) 升到 5 级后进阶到 hunter：Kurestal -20，tier=2
	inst._unit_state["level"] = 5
	inst._refresh()
	inst._on_promote("hunter")
	if int(save_sys.data["kurestal"]) != kur_before - 20:
		push_error("[TEST] 进阶未正确扣 Kurestal")
		quit(1)
		return
	if String(inst._unit_state["unit_id"]) != "hunter" or int(inst._unit_state["tier"]) != 2:
		push_error("[TEST] 进阶状态错误: %s T%d" % [inst._unit_state["unit_id"], int(inst._unit_state["tier"])])
		quit(1)
		return
	print("[TEST] promote ok (kurestal %d -> %d, unit=hunter T2)" % [kur_before, int(save_sys.data["kurestal"])])

	# 6) 存档已落盘
	inst._on_back()
	if not save_sys.has_save():
		push_error("[TEST] 存档未生成")
		quit(1)
		return
	print("[TEST] save persisted ok")
	print("[TEST] TRAINING FLOW ALL PASS")
	quit()
