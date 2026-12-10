extends SceneTree
## 训练场场景 headless 冒烟测试：实例化 training.tscn，验证 UI 构建与数据读取不崩溃。
##
## 第四轮补立绘断言（原版左侧 TRISTAN 训练立绘）：场景构建后左侧立绘区
## `Portrait` 是一张 TextureRect，读 `ui_trpr_training_sprites_<basic|advance>_<enum>_<variant>.png`，
## 且随「训练项选择 / 页签 / 单位」切换（基础页签 = basic 组，强化页签 = advance 组）。


func _initialize() -> void:
	_run()


func _run() -> void:
	var save_sys = root.get_node_or_null("SaveSystem")
	if save_sys == null:
		push_error("[TEST] SaveSystem 未就绪")
		quit(1)
		return
	save_sys.data = save_sys._default_data()
	save_sys.data["player_unit"] = {"unit_id": "starter_tristan", "tier": 1, "level": 1, "xp": 0}

	var packed = load("res://scenes/training.tscn")
	if packed == null:
		push_error("[TEST] training.tscn 加载失败")
		quit(1)
		return
	var inst = packed.instantiate()
	root.add_child(inst)
	await create_timer(1.0).timeout

	if _fail(not _check_portrait(inst, "starter_tristan", 0, "basic_rest_t1_k_knight"), "默认休息态立绘"):
		return
	# 基础页签：随训练项切换（1 健身 / 3 跳舞 / 5 旅行）
	inst._on_select_type(1)
	await create_timer(0.05).timeout
	if _fail(not _check_portrait(inst, "starter_tristan", 1, "basic_gym_t1_k_knight"), "健身立绘"):
		return
	inst._on_select_type(3)
	await create_timer(0.05).timeout
	if _fail(not _check_portrait(inst, "starter_tristan", 3, "basic_dance_t1_k_knight"), "跳舞立绘"):
		return
	# 强化页签：advance 组（6 剑术 / 11 狩猎）
	inst._on_select_type(6)
	await create_timer(0.05).timeout
	if _fail(not _check_portrait(inst, "starter_tristan", 6, "advance_swordplay_t1_k_knight"), "剑术立绘（advance）"):
		return
	inst._on_select_type(11)
	await create_timer(0.05).timeout
	if _fail(not _check_portrait(inst, "starter_tristan", 11, "advance_hunting_t1_k_knight"), "狩猎立绘（advance）"):
		return
	# 切页签本身不改变选中项：基础/强化两个页签都能显示各自的项
	inst._on_tab("basic")
	await create_timer(0.05).timeout
	if _fail(not _check_portrait(inst, "starter_tristan", 11, "advance_hunting_t1_k_knight"),
			"页签切换不覆盖选中项的立绘"):
		return
	# 换单位：archer 用 t1_a_archer 变体
	inst._unit_state["unit_id"] = "archer"
	inst._info = root.get_node("ContentDB").get_unit("archer")
	inst._on_select_type(2)
	await create_timer(0.05).timeout
	if _fail(not _check_portrait(inst, "archer", 2, "basic_read_t1_a_archer"), "archer 阅读立绘"):
		return
	# 立绘节点是 256² 1:1（原版 sprite 尺寸）
	var tex: Texture2D = inst._portrait_tex.texture if inst._portrait_tex != null else null
	if _fail(tex == null, "立绘贴图为空"):
		return
	if _fail(tex.get_width() != 256 or tex.get_height() != 256,
			"立绘应为 256²，实际 %dx%d" % [tex.get_width(), tex.get_height()]):
		return

	inst.queue_free()
	await create_timer(0.2).timeout
	print("[TEST] training scene PASS (UI 构建 + 左侧立绘随训练项/页签/单位切换)")
	quit()


func _check_portrait(inst, unit_id: String, type_index: int, want_suffix: String) -> bool:
	if inst._portrait_tex == null:
		push_error("[TEST] 左侧立绘节点 Portrait 缺失")
		return false
	if inst._selected_type != type_index:
		push_error("[TEST] 选中训练项应为 %d，实际 %d" % [type_index, inst._selected_type])
		return false
	var want := "res://assets/ui/training/ui_trpr_training_sprites_%s.png" % want_suffix
	if inst.training_sprite_path(unit_id, type_index) != want:
		push_error("[TEST] 立绘路径应为 %s，实际 %s" % [want, inst.training_sprite_path(unit_id, type_index)])
		return false
	var tex: Texture2D = inst._portrait_tex.texture
	if tex == null:
		push_error("[TEST] 立绘贴图为空（%s）" % want)
		return false
	if tex.resource_path != want:
		push_error("[TEST] 立绘实际贴图应为 %s，实际 %s" % [want, tex.resource_path])
		return false
	if not inst._portrait_tex.visible:
		push_error("[TEST] 立绘应可见（%s）" % want)
		return false
	return true


func _fail(bad: bool, msg: String) -> bool:
	if bad:
		push_error("[TEST] " + msg)
		quit(1)
		return true
	return false
