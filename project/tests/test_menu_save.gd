extends SceneTree
## 主菜单 / 存档槽 / 开场漫画 / 启动页 / 制作组页 headless 测试。
##   godot --headless --path <project> --script res://tests/test_menu_save.gd
##
## 覆盖（docs/menu-save.md）：
##   1. 3 存档槽：路径、独立读写、当前槽切换、最近槽（继续游戏）、删槽；
##   2. 迁移：旧单档 user://savegame.json → slot 0（幂等）；v1 档 → v2（补默认字段）；
##   3. 槽位选择逻辑：slot_action（新建/继续）、open_slots、begin_new_game、confirm_new_game 落盘；
##   4. 主菜单结构：开始/继续/退出/制作组/难度三卡/3 张存档卡；
##   5. 开场漫画：抽帧分页（12 页）、翻页/跳过（navigate=false 时不切场景）；
##   6. 启动页：studio → title 两段、开始按钮存在；
##   7. 制作组页：版权行原文、返回按钮。

var save                     # SaveSystem autoload
var gs                       # GameState autoload
var _checks := 0
var _failed := 0


func _initialize() -> void:
	save = root.get_node("SaveSystem")
	gs = root.get_node("GameState")
	_run()


func _run() -> void:
	await process_frame
	_reset_slots()
	_test_slot_paths()
	_test_slot_roundtrip()
	_test_latest_slot()
	_test_legacy_migration()
	_test_version_migration()
	_test_delete_slot()
	await _test_main_menu()
	await _test_comic()
	await _test_splash()
	await _test_credits()
	# 收尾：留一个可用的 slot 0，避免影响后续测试
	save.new_game(0)
	save.save_game(0)
	if _failed > 0:
		print("[TEST] menu_save FAIL (%d/%d)" % [_failed, _checks])
		quit(1)
		return
	print("[TEST] menu_save PASS (%d checks)" % _checks)
	quit()


# ── 工具 ──────────────────────────────────────────────────

func _ok(cond: bool, msg: String = "") -> void:
	_checks += 1
	if not cond:
		_failed += 1
		push_error("[TEST] FAIL: " + msg)
		print("[TEST] FAIL: " + msg)


func _reset_slots() -> void:
	for i in save.SLOT_COUNT:
		save.delete_slot(i)
	if FileAccess.file_exists(save.LEGACY_PATH):
		DirAccess.remove_absolute(save.LEGACY_PATH)
	save.current_slot = 0
	save.data = save._default_data()


func _write(path: String, d: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	_ok(f != null, "应能写测试存档 %s" % path)
	if f == null:
		return
	f.store_string(JSON.stringify(d))
	f.close()


# ── 1. 槽位路径 ───────────────────────────────────────────

func _test_slot_paths() -> void:
	_ok(save.SLOT_COUNT == 3, "应有 3 个存档槽")
	_ok(save.slot_path(0) == "user://savegame_0.json", "槽 0 路径")
	_ok(save.slot_path(2) == "user://savegame_2.json", "槽 2 路径")
	_ok(save.slot_path(99) == save.slot_path(2), "越界槽号应夹到 2")
	_ok(save.slot_path(-5) == save.slot_path(0), "负数槽号应夹到 0")
	_ok(save.LEGACY_PATH == "user://savegame.json", "旧单档路径保持不变")
	_ok(not save.has_save(), "清空后 has_save() 应为 false")
	_ok(save.latest_slot() == -1, "无档时 latest_slot() 应为 -1")


# ── 2. 独立读写 ───────────────────────────────────────────

func _test_slot_roundtrip() -> void:
	# 槽 1：新建 + 改金 + 落盘
	save.new_game(1)
	_ok(save.current_slot == 1, "new_game(1) 应切到槽 1")
	_ok(int(save.data.get("gold", 0)) == 100, "新档初始金 100（占位值）")
	save.data["gold"] = 777
	save.save_game(1)
	_ok(save.has_slot(1), "槽 1 应已落盘")
	_ok(not save.has_slot(0), "槽 0 不应被槽 1 的写入影响")

	# 槽 0：另写一份
	save.new_game(0)
	save.data["gold"] = 111
	save.save_game(0)
	_ok(save.has_slot(0) and save.has_slot(1), "两个槽应同时存在")

	# 读回：互相独立
	_ok(save.load_game(1), "应能读槽 1")
	_ok(int(save.data.get("gold", 0)) == 777, "槽 1 的金应为 777")
	_ok(save.current_slot == 1, "读槽 1 后当前槽应为 1")
	_ok(int(save.data.get("_version", 0)) == save.SAVE_VERSION, "落盘应带当前版本号")
	_ok(int(save.data.get("_slot", -1)) == 1, "落盘应带槽号")

	_ok(save.load_game(0), "应能读槽 0")
	_ok(int(save.data.get("gold", 0)) == 111, "槽 0 的金应为 111（不被槽 1 覆盖）")

	# 摘要（不改动当前 data）
	var s1: Dictionary = save.slot_summary(1)
	_ok(bool(s1.get("exists", false)), "槽 1 摘要应存在")
	_ok(int(s1.get("gold", 0)) == 777, "摘要里的金应为 777")
	var s2: Dictionary = save.slot_summary(2)
	_ok(not bool(s2.get("exists", true)), "空槽摘要 exists 应为 false")


# ── 3. 最近槽（继续游戏）─────────────────────────────────

func _test_latest_slot() -> void:
	# 槽 2 最后写 → 最近槽应为 2
	save.new_game(2)
	save.data["gold"] = 222
	save.save_game(2)
	_ok(save.latest_slot() == 2, "最后写入的槽 2 应为最近槽")
	# 无参 load_game：当前槽有档时读当前槽（各系统 reload 语义）
	_ok(save.load_game(0), "load_game(0) 应能读槽 0")
	_ok(save.current_slot == 0, "load_game(0) 后当前槽应为 0")
	_ok(save.load_game(), "无参 load_game 应能读档")
	_ok(save.current_slot == 0, "无参 load_game 应优先读当前槽（各系统 reload 语义）")
	# 显式读最近槽（主菜单「继续游戏」走这条路）
	_ok(save.load_game(save.latest_slot()), "应能读最近槽")
	_ok(int(save.data.get("gold", 0)) == 222, "最近槽数据应为 222")
	# has_save() 无参 = 任一槽有档
	_ok(save.has_save(), "任一槽有档时 has_save() 应为 true")
	_ok(save.has_save(1), "has_save(1) 应为 true")
	# 重新写槽 0 让它变成最近槽
	save.new_game(0)
	save.save_game(0)
	_ok(save.latest_slot() == 0, "写槽 0 后最近槽应为 0")


# ── 4. 旧单档迁移 ─────────────────────────────────────────

func _test_legacy_migration() -> void:
	for i in save.SLOT_COUNT:
		save.delete_slot(i)
	_write(save.LEGACY_PATH, {"_version": 1, "gold": 4242, "day": 9})
	_ok(save.has_save(), "只有旧单档时 has_save() 也应为 true")
	_ok(not save.has_slot(0), "迁移前槽 0 不存在")
	_ok(save.migrate_legacy() == 0, "旧单档应迁移到槽 0")
	_ok(save.has_slot(0), "迁移后槽 0 应存在")
	_ok(save.load_game(0), "迁移后应能读槽 0")
	_ok(int(save.data.get("gold", 0)) == 4242, "迁移应保留旧档金")
	_ok(int(save.data.get("day", 0)) == 9, "迁移应保留旧档天数")
	_ok(int(save.data.get("_version", 0)) == save.SAVE_VERSION, "迁移后版本应为当前版本")
	_ok(int(save.data.get("_slot", -1)) == 0, "迁移后应写入槽号 0")
	_ok(FileAccess.file_exists(save.LEGACY_PATH), "旧单档文件应保留作备份")
	# 幂等：再迁移不应覆盖已有槽 0
	_write(save.LEGACY_PATH, {"_version": 1, "gold": 1})
	_ok(save.migrate_legacy() == -1, "槽 0 已存在时不应再迁移")
	save.load_game(0)
	_ok(int(save.data.get("gold", 0)) == 4242, "已存在的槽 0 不应被旧档覆盖")
	DirAccess.remove_absolute(save.LEGACY_PATH)


# ── 5. 版本迁移（v1 → v2 补字段）──────────────────────────

func _test_version_migration() -> void:
	_write(save.slot_path(1), {"_version": 1, "gold": 5})
	_ok(save.load_game(1), "v1 档应能读")
	_ok(int(save.data.get("gold", 0)) == 5, "v1 档已有字段保留")
	_ok(int(save.data.get("_version", 0)) == save.SAVE_VERSION, "v1 档应升级到当前版本")
	_ok(save.data.has("units") and save.data.has("day"), "v1 档应补齐默认字段")
	_ok(save.data.has("settings"), "v1 档应补 settings 字段")
	# 缺 _version 的 v0 档也走同一条迁移
	_write(save.slot_path(2), {"gold": 6})
	_ok(save.load_game(2), "无版本号的旧档应能读")
	_ok(int(save.data.get("_version", 0)) == save.SAVE_VERSION, "无版本号档应升级")
	_ok(int(save.data.get("gold", 0)) == 6, "无版本号档已有字段保留")


# ── 6. 删槽 ───────────────────────────────────────────────

func _test_delete_slot() -> void:
	_ok(save.has_slot(1), "删槽前槽 1 应存在")
	_ok(save.delete_slot(1), "delete_slot 应返回 true")
	_ok(not save.has_slot(1), "删槽后槽 1 应不存在")
	_ok(not save.delete_slot(1), "重复删同一槽应返回 false")


# ── 7. 主菜单 / 槽位选择 ──────────────────────────────────

func _test_main_menu() -> void:
	_reset_slots()
	var mm := _instantiate("res://scenes/main_menu.tscn")
	mm.navigate = false
	_ok(mm != null, "主菜单应可实例化")
	if mm == null:
		return

	# 结构
	_ok(_find_named(mm, "StartButton") is Button, "主菜单应有「开始游戏」")
	_ok(_find_named(mm, "ContinueButton") is Button, "主菜单应有「继续游戏」")
	_ok(_find_named(mm, "QuitButton") is Button, "主菜单应有「退出」")
	_ok(_find_named(mm, "CreditsButton") is Button, "主菜单应有「制作组」按钮")
	_ok(_find_named(mm, "Copyright") is Label, "主菜单应有版权行")
	_ok(_find_named(mm, "BgmButton") is TextureButton, "主菜单应有 BGM 音量按钮")
	_ok(_find_named(mm, "SfxButton") is TextureButton, "主菜单应有 SFX 音量按钮")
	for i in 3:
		_ok(_find_named(mm, "Difficulty%d" % i) is Button, "主菜单应有难度按钮 %d" % i)
	for i in 3:
		_ok(_find_named(mm, "Slot%d" % i) is Button, "主菜单应有存档卡 %d" % i)

	# 难度按钮点击 → 立即写 data（A2 行为保持）
	var d2 := _find_named(mm, "Difficulty2")
	if d2 is Button:
		(d2 as Button).pressed.emit()
	_ok(int(save.data.get("difficulty", 0)) == 2, "点难度按钮应写入 SaveSystem.data.difficulty")

	# 槽位逻辑：空槽 → new（先就地删一次，避免并发跑测试时别的用例写档造成误判）
	save.delete_slot(2)
	_ok(mm.slot_action(2) == "new", "空槽 slot_action 应为 new")
	mm.open_slots()
	_ok(mm._step == "slots", "open_slots 后应进入 slots 步")
	_ok(mm._slot_layer.visible, "open_slots 后槽位层应可见")

	# 新建：重置数据 + 进难度步，此时不落盘
	mm.begin_new_game(1)
	_ok(mm._selected_slot == 1, "begin_new_game 应记住选中槽")
	_ok(mm._step == "difficulty", "begin_new_game 后应进入难度步")
	_ok(mm._difficulty_step.visible, "难度步应可见")
	_ok(int(save.data.get("gold", 0)) == 100, "新建游戏应重置为默认数据")
	_ok(not save.has_slot(1), "确认前不应落盘")

	# 选难度 + 确认 → 落盘到槽 1
	if d2 is Button:
		(d2 as Button).pressed.emit()
	mm.confirm_new_game()
	_ok(save.has_slot(1), "confirm_new_game 应落盘到槽 1")
	_ok(int(save.slot_summary(1).get("difficulty", -1)) == 2, "落盘难度应为 2")
	_ok(mm._step == "closed", "确认后应关闭槽位面板")

	# 有档槽 → continue
	_ok(mm.slot_action(1) == "continue", "已有档的槽 slot_action 应为 continue")

	# 继续最近槽（不切场景）
	save.current_slot = 0
	mm.continue_latest()
	_ok(save.current_slot == 1, "continue_latest 应读最近槽 1")
	_ok(int(save.data.get("difficulty", -1)) == 2, "继续游戏应带回难度")

	# 覆盖：有档槽也能走新建流程
	save.data["day"] = 27
	save.save_game()
	mm.open_slots()
	mm._on_dlc_toggled(true)
	mm.begin_new_game(1)
	mm._on_difficulty(0)
	_ok(mm._step == "difficulty", "覆盖已有槽应进入难度步")
	_ok(save.data.day == 27 and save.data.difficulty == 2, "开局预览不应改变旧档")
	mm.confirm_new_game()
	var cancel := _find_named(mm, "Cancel") as Button
	_ok(cancel != null, "覆盖已有进度必须二次确认")
	if cancel != null:
		cancel.pressed.emit()
	await process_frame
	mm._back_to_slots()
	mm._on_toggle_sfx()
	_ok(save.slot_summary(1).day == 27, "取消覆盖再修改音量应保留旧进度")
	_ok(save.data.dlc_enabled == "", "选择开局扩展不应影响已有槽")
	mm.begin_new_game(2)
	mm.confirm_new_game()
	_ok(save.current_slot == 2 and save.data.dlc_enabled == "magna_germania", "新建存档保留开局扩展")
	mm.close_slots()
	_ok(mm._step == "closed", "close_slots 应关闭面板")

	mm.queue_free()
	await process_frame


# ── 8. 开场漫画 ───────────────────────────────────────────

func _test_comic() -> void:
	var c := _instantiate("res://scenes/comic.tscn")
	c.navigate = false
	_ok(c != null, "开场漫画应可实例化")
	if c == null:
		return
	_ok(c.pages.size() == 12, "开场漫画应只加载 12 页抽帧（实得 %d）" % c.pages.size())
	_ok(_find_named(c, "SkipButton") is Button, "漫画应有跳过按钮")
	_ok(_find_named(c, "NextButton") is Button and _find_named(c, "PrevButton") is Button,
		"漫画应有翻页按钮")
	for page in c.pages:
		_ok(not page.caption.is_empty(), "每页应有中文旁白")
		_ok(page.tex.resource_path.get_file().begins_with("comic_"), "不应混入立绘、商标或其他图片")
	_ok(c.index == 0, "漫画应从第 0 页开始")
	c.next_page()
	_ok(c.index == 1, "next_page 应前进一页")
	c.prev_page()
	_ok(c.index == 0, "prev_page 应后退一页")
	c.prev_page()
	_ok(c.index == 0, "第一页再往前应停在第 0 页")
	# 跳到最后一页再翻 → finish（navigate=false 不切场景）
	while c.index < c.pages.size() - 1:
		c.next_page()
	c.next_page()
	_ok(c.index == c.pages.size() - 1, "最后一页 next 应停留在最后一页")
	c.skip_comic()
	_ok(true, "skip_comic 在 navigate=false 下应安全返回")
	c.queue_free()
	await process_frame


# ── 9. 启动页 ─────────────────────────────────────────────

func _test_splash() -> void:
	var s := _instantiate("res://scenes/splash.tscn")
	s.navigate = false
	_ok(s != null, "启动页应可实例化")
	if s == null:
		return
	_ok(_find_named(s, "StudioSplash") != null, "启动页应有 studio 段")
	_ok(_find_named(s, "TitleSplash") != null, "启动页应有标题段")
	_ok(_find_named(s, "SplashStart") is Button, "启动页应有「开始奥德赛」")
	_ok(_find_named(s, "Copyright") is Label, "启动页应有版权行")
	_ok(_find_named(s, "SponsorLabel") is Label, "启动页应有赞助行")
	_ok(s._phase == "studio", "启动页初始应在 studio 段")
	s.show_title()
	_ok(s._phase == "title", "show_title 后应进入标题段")
	_ok(_find_named(s, "TitleSplash").visible, "标题段应可见")
	_ok(not _find_named(s, "StudioSplash").visible, "studio 段应隐藏")
	s.show_title()
	_ok(s._phase == "title", "重复 show_title 应安全")
	s.queue_free()
	await process_frame


# ── 10. 制作组 / 版权页 ───────────────────────────────────

func _test_credits() -> void:
	var c := _instantiate("res://scenes/credits.tscn")
	c.navigate = false
	_ok(c != null, "制作组页应可实例化")
	if c == null:
		return
	_ok(_find_named(c, "BackButton") is Button, "制作组页应有返回按钮")
	var cp := _find_named(c, "Copyright") as Label
	_ok(cp != null and cp.text.contains("KURECHII STUDIO"), "制作组页应含原版版权行原文")
	_ok(cp != null and cp.text.contains("ALL RIGHTS RESERVED"), "版权行应含 ALL RIGHTS RESERVED")
	var sponsor := _find_named(c, "CreditValue_赞 助") as Label
	_ok(sponsor != null and sponsor.text.contains("077.com"), "制作组页应含赞助商 077.com")
	_ok(_find_named(c, "KurechiiLogo") != null, "制作组页应含 Kurechii 标识")
	c.queue_free()
	await process_frame


# ── 场景加载 ─────────────────────────────────────────────

func _instantiate(path: String) -> Node:
	var packed = load(path)
	_ok(packed != null, "场景应可加载：%s" % path)
	if packed == null:
		return null
	var inst = packed.instantiate()
	_ok(inst != null, "场景应可实例化：%s" % path)
	if inst != null:
		root.add_child(inst)
	return inst


func _find_named(node: Node, target: String) -> Node:
	if node == null:
		return null
	if String(node.name) == target:
		return node
	for c in node.get_children():
		var hit := _find_named(c, target)
		if hit != null:
			return hit
	return null
