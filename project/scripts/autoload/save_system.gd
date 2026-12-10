extends Node
## JSON 存档 + 版本迁移 + 3 存档槽（原版主菜单 3 槽，见 docs/menu-save.md）。
##
## 字段命名与语义对齐原版 PlayerPrefs（Gold0/1、QuestStoryPkid*、AchManagerSave* 等），
## 但以干净 JSON 结构落盘；旧版本存档走 _migrate() 逐级升级。
##
## 槽位约定：
##   · slot 0/1/2 → user://savegame_0.json / _1.json / _2.json
##   · 旧单档 user://savegame.json（v1）在首次 load_game() 时迁移到 slot 0（文件保留作备份）
##   · load_game()/save_game() 不传参时：load 读「当前槽（有档则用，否则最近修改的槽）」，
##     save 写当前槽 —— 这样各系统里既有的 SaveSystem.save_game() 调用不用改签名。
##
## 显式槽位 API（主菜单槽位选择用）：
##   new_game(slot) / load_game(slot) / save_game(slot) / delete_slot(slot)
##   has_slot(slot) / slot_summary(slot) / latest_slot()

const SLOT_COUNT := 3
const SAVE_VERSION := 2
## 旧版单档路径（v1）。保留常量与文件：迁移后仍作为备份存在。
const LEGACY_PATH := "user://savegame.json"
## 兼容旧引用（此前 SAVE_PATH 即单档路径）
const SAVE_PATH := LEGACY_PATH
const SLOT_FMT := "user://savegame_%d.json"

## 当前槽数据（各系统直接读写这个 Dictionary）
var data: Dictionary = {}
## 当前槽号 0..SLOT_COUNT-1
var current_slot: int = 0


# 初始化由 boot.gd 统一调用 load_game()，不在 _ready 里隐式加载，
# 保证启动顺序（ContentDB → SaveSystem）明确可控。


# ══════════════════════════════════════════════════════════
# 路径 / 槽位查询
# ══════════════════════════════════════════════════════════

func slot_path(slot: int) -> String:
	return SLOT_FMT % clampi(slot, 0, SLOT_COUNT - 1)


func has_slot(slot: int) -> bool:
	return FileAccess.file_exists(slot_path(slot))


## 任一槽（或尚未迁移的旧单档）有存档。
## 不传 slot 时等价于旧语义「有没有存档」——主菜单「继续游戏」按钮用它。
func has_save(slot: int = -1) -> bool:
	if slot >= 0:
		return has_slot(slot)
	if FileAccess.file_exists(LEGACY_PATH):
		return true
	for i in SLOT_COUNT:
		if has_slot(i):
			return true
	return false


## 最近修改的槽号；无档返回 -1。
## 排序键：_saved_at（浮点秒，亚秒精度）> 文件 mtime（秒）> 槽号（大的优先），
## 同一秒内连续写多个槽时也能稳定分辨先后。
func latest_slot() -> int:
	var best := -1
	var best_saved := -1.0
	var best_time := -1
	for i in SLOT_COUNT:
		var p := slot_path(i)
		if not FileAccess.file_exists(p):
			continue
		var d := _read_dict(p)
		var saved := float(d.get("_saved_at", 0.0))
		var mtime := int(FileAccess.get_modified_time(p))
		if saved > best_saved \
				or (saved == best_saved and mtime > best_time) \
				or (saved == best_saved and mtime == best_time and i > best):
			best = i
			best_saved = saved
			best_time = mtime
	return best


## 槽摘要（不改动当前 data）：{slot, exists, day, gold, kurestal, difficulty, saved_at, version}
func slot_summary(slot: int) -> Dictionary:
	var i := clampi(slot, 0, SLOT_COUNT - 1)
	var out := {
		"slot": i, "exists": false, "day": 0, "gold": 0, "kurestal": 0,
		"difficulty": 0, "saved_at": 0, "version": 0,
	}
	if not has_slot(i):
		return out
	var d := _read_dict(slot_path(i))
	if d.is_empty():
		return out
	out["exists"] = true
	out["day"] = int(d.get("day", 1))
	out["gold"] = int(d.get("gold", 0))
	out["kurestal"] = int(d.get("kurestal", 0))
	out["difficulty"] = clampi(int(d.get("difficulty", 0)), 0, 2)
	out["saved_at"] = float(d.get("_saved_at", 0.0))
	out["version"] = int(d.get("_version", 0))
	return out


# ══════════════════════════════════════════════════════════
# 读写
# ══════════════════════════════════════════════════════════

## 读档。slot < 0：当前槽有档则读当前槽，否则读最近修改的槽（「继续游戏」）。
## 返回是否读到了存档；没有存档时 data 为默认数据（不落盘）。
func load_game(slot: int = -1) -> bool:
	migrate_legacy()
	var target := slot
	if target < 0:
		target = current_slot if has_slot(current_slot) else latest_slot()
	if target < 0 or not has_slot(target):
		current_slot = clampi(target if target >= 0 else current_slot, 0, SLOT_COUNT - 1)
		data = _default_data()
		data["_slot"] = current_slot
		return false
	var parsed := _read_dict(slot_path(target))
	if parsed.is_empty():
		push_error("[SaveSystem] 存档损坏或为空：%s" % slot_path(target))
		current_slot = target
		data = _default_data()
		data["_slot"] = target
		return false
	current_slot = target
	data = _migrate(parsed)
	data["_slot"] = target
	return true


## 落盘到当前槽（或指定槽）。
func save_game(slot: int = -1) -> void:
	var target := clampi(slot if slot >= 0 else current_slot, 0, SLOT_COUNT - 1)
	current_slot = target
	data["_version"] = SAVE_VERSION
	data["_slot"] = target
	# 浮点秒：同一秒内写多个槽时 latest_slot() 仍能分辨先后
	data["_saved_at"] = Time.get_unix_time_from_system()
	_write_atomic(slot_path(target), JSON.stringify(data, "\t"))


## 新建游戏：把 data 重置为默认数据并切到 slot（不落盘，调用方在选完难度后 save_game）。
func new_game(slot: int) -> Dictionary:
	current_slot = clampi(slot, 0, SLOT_COUNT - 1)
	data = _default_data()
	data["_slot"] = current_slot
	return data


## 删槽（含 .bak）。返回是否删到了文件。
func delete_slot(slot: int) -> bool:
	var p := slot_path(slot)
	var removed := false
	for path in [p, p + ".bak", p + ".tmp"]:
		if FileAccess.file_exists(path):
			var err := DirAccess.remove_absolute(path)
			if err == OK:
				removed = true
	return removed


# ══════════════════════════════════════════════════════════
# 迁移
# ══════════════════════════════════════════════════════════

## 旧单档 → slot 0。幂等：slot 0 已有档时不覆盖，旧文件原样保留作备份。
## 返回迁移到的槽号；无迁移返回 -1。
func migrate_legacy() -> int:
	if not FileAccess.file_exists(LEGACY_PATH) or has_slot(0):
		return -1
	var text := FileAccess.get_file_as_string(LEGACY_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_warning("[SaveSystem] 旧单档无法解析，跳过迁移：%s" % LEGACY_PATH)
		return -1
	var d := _migrate(parsed)
	d["_slot"] = 0
	d["_version"] = SAVE_VERSION
	_write_atomic(slot_path(0), JSON.stringify(d, "\t"))
	print("[SaveSystem] 旧单档已迁移到槽 1（slot 0）")
	return 0


func _default_data() -> Dictionary:
	# 初始资源为占位值（TODO：待对照原版新手初始资源校准）
	return {
		"_version": SAVE_VERSION,
		"_slot": 0,
		"_saved_at": 0,
		"gold": 100,
		"kurestal": 50,
		"tp": 15,
		"day": 1,
		"player_unit": {},    # 垂直切片：当前训练中的单位 {unit_id, tier, level, xp, days_trained}
		"units": {},          # unit_id -> {tier, level, xp}
		"locations": {},      # location_id -> {liberated, siege_type}
		"quests": {},         # quest_id -> {state, progress}
		"achievements": {},   # achievement_id -> bool
		"settings": {},       # {"bgm": bool, "sfx": bool}
		# DLC-1 Overlay 开关（docs/dlc-magna-germania.md §6.2）：
		#   ""               = 原版（默认，行为与 DLC 引入前完全一致）
		#   "magna_germania" = 《魔幻神罗》覆盖层生效（ContentDB.load_dlc 按此键装载）
		# 主菜单 / 设置里的切换入口由后续 agent 接；旧档缺此键时按 "" 处理（读侧兜底）。
		"dlc_enabled": "",
	}


func _migrate(d: Dictionary) -> Dictionary:
	var v: int = int(d.get("_version", 0))
	# v0 → v1：补齐缺失字段（旧档没有版本号时按 v0 处理）
	# v1 → v2：多槽化，补 _slot/_saved_at；文件路径由调用方决定，数据结构本身兼容
	if v < SAVE_VERSION:
		var defaults := _default_data()
		for key in defaults.keys():
			d[key] = d.get(key, defaults[key])
	d["_version"] = SAVE_VERSION
	return d


# ══════════════════════════════════════════════════════════
# 底层 IO
# ══════════════════════════════════════════════════════════

func _read_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	return {}


## 原子写：先写 .tmp，成功后再 rename 覆盖（原档保留为 .bak，崩溃最多丢最后一档）。
func _write_atomic(path: String, text: String) -> void:
	var tmp_path := path + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_error("[SaveSystem] 无法写入临时存档: %s" % tmp_path)
		return
	f.store_string(text)
	f.close()

	var bak_path := path + ".bak"
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(bak_path):
			DirAccess.remove_absolute(bak_path)
		DirAccess.rename_absolute(path, bak_path)

	var err := DirAccess.rename_absolute(tmp_path, path)
	if err != OK:
		push_error("[SaveSystem] 原子写失败: %s" % error_string(err))
		# 兜底：直接写（保证不丢档）
		var fallback := FileAccess.open(path, FileAccess.WRITE)
		if fallback:
			fallback.store_string(text)
			fallback.close()
