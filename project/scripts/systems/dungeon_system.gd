class_name DungeonSystem
extends RefCounted
## 地下城 Dungeon 1-7 —— 纯逻辑层，不依赖场景，可单测。
##
## 数据来源（data/dungeon.json 的 _meta 有完整出处）：
##   - dump.cs DungeonHelper(4073) / DungeonInfo(4074) / DungeonManager(4081) /
##     DungeonMap.MapType(4084) / DungeonInit.DungeonState(4077)
##   - 反汇编 DungeonHelper.InsertData(0x55768C)：7 个 DungeonInfo 的字段全部内联写入
##     （difficulty/roomNumber/currentProgress/mapType/battleSceneBackground/qRequirement
##      与 bossDesc/bossIcon/dungeonTitle/dungeonDesc/matchDescs/bossDefeatSpeech）
##   - 反汇编 DungeonManager.IsDungeonCompleted(0x555274)：progress == roomNumber
##   - 反汇编 DungeonManager.IsDungeonAvailable(0x55B5A8)：progress < roomNumber 且 progress >= 0
##   - 反汇编 DungeonManager.IncreDungeonProgressCount(0x55B228)：进度 +1（字典写回）
##   - save_schema：DungeonManagerSave0 = "Dungeon1;-1|Dungeon2;-1|…|Dungeon7;-1"
##
## 进度语义（反汇编确认）：
##   -1        未解锁（IsDungeonAvailable 对负值返回 false；存档样本全新档全是 -1）
##    0        已解锁、还没打
##   1..N      打完第 N 个房间（N = room_number）
##   == N      通关（IsDungeonCompleted 是 cmp progress, roomNumber; cset eq）
##
## 奖励：**原版地下城没有独立奖励**（本轮反汇编确认，见 data/dungeon.json.battle_result）：
##   - DungeonManager 字段只有 material / dungeonProgress / OnDungeonProgressChanged / loadingDone；
##     DungeonInfo 只有 难度/房间/文案/声望门槛/背景；DungeonPanel/DungeonExploringPanel 也没有奖励字段。
##   - BattleManager 的结算族只有 Siege/League/Quest/Battlethon/EventLancerSpearman，**没有**
##     GenerateBattleResultDungeon；`ActivateReport(BattleType)`（0x5EAA70）里 BattleType.Dungeon(6)
##     走跳表 idx 4 → 0x5EAB20，直接 ret（一个面板都不激活）。
##   - 地下城战斗结束时只调 `BattleManager.SetPlayerExploreDungeon(bool)`（0x5EC0EC），
##     内容是 `PlayerPrefs.SetInt("PlayerExploreDungeon", isVictory ? 1 : 0)` —— 纯标志位，不发金/库雷斯塔。
## 因此 resolve_room 仍返回 reward_missing=true，并附带 result_flag 以便上层如实回写原版标志位。

const SAVE_KEY := "dungeon"
const IDS := ["dungeon1", "dungeon2", "dungeon3", "dungeon4", "dungeon5", "dungeon6", "dungeon7"]
const LOCKED := -1
## 反汇编 SetPlayerExploreDungeon(0x5EC0EC) 写入的 PlayerPrefs 键（原版唯一的战斗结果落账）
const RESULT_FLAG_KEY := "PlayerExploreDungeon"


static func new_state() -> Dictionary:
	var progress := {}
	for id: String in IDS:
		progress[id] = LOCKED
	return {"progress": progress}


static func dungeon_ids(data: Dictionary) -> Array:
	var ids: Array = data.get("dungeon_ids", [])
	return ids if not ids.is_empty() else IDS.duplicate()


static func info_of(data: Dictionary, id: String) -> Dictionary:
	return (data.get("dungeons", {}) as Dictionary).get(id, {})


static func text(info: Dictionary, field: String) -> String:
	if not info.get("dlc_applied", false):
		var translated = info.get(field + "_zh")
		if translated != null and not String(translated).strip_edges().is_empty():
			return String(translated)
	return String(info.get(field, ""))


static func room_number(data: Dictionary, id: String) -> int:
	return int(info_of(data, id).get("room_number", 0))


static func difficulty(data: Dictionary, id: String) -> int:
	return int(info_of(data, id).get("difficulty", 0))


static func progress_of(state: Dictionary, id: String) -> int:
	return int((state.get("progress", {}) as Dictionary).get(id, LOCKED))


static func is_unlocked(state: Dictionary, id: String) -> bool:
	return progress_of(state, id) >= 0


## 反汇编 IsDungeonAvailable：progress < roomNumber && progress >= 0
static func is_available(state: Dictionary, id: String, data: Dictionary, reputation: Dictionary = {}) -> bool:
	var p: int = progress_of(state, id)
	return p >= 0 and p < room_number(data, id) and reputation_ok(data, id, reputation).ok


## 反汇编 IsDungeonCompleted：progress == roomNumber
static func is_completed(state: Dictionary, id: String, data: Dictionary) -> bool:
	return progress_of(state, id) == room_number(data, id)


## 反汇编 GetCompletedDungeonCount：统计 progress == roomNumber 的层数
static func completed_count(state: Dictionary, data: Dictionary) -> int:
	var n := 0
	for id: String in dungeon_ids(data):
		if is_completed(state, id, data):
			n += 1
	return n


## 解锁（DungeonInit.UnlockDungeon → CurrentState = Available(2)）
## 反汇编里 Dungeon7 打通后还会点亮 completeKingNotification（通关通知）。
static func unlock(state: Dictionary, id: String, data: Dictionary, reputation: Dictionary = {}) -> Dictionary:
	if not (data.get("dungeons", {}) as Dictionary).has(id):
		return {"ok": false, "state": state, "reason": "unknown_dungeon"}
	var gate := reputation_ok(data, id, reputation)
	if not gate.ok:
		return {"ok": false, "state": state, "reason": "reputation_locked", "blocked": gate.blocked}
	if is_unlocked(state, id):
		return {"ok": true, "state": state, "changed": false, "id": id}
	var s: Dictionary = state.duplicate(true)
	s.progress[id] = 0
	return {"ok": true, "state": s, "changed": true, "id": id}


## 声望门槛：DungeonInfo.qRequirement 是 QuestReputations（4 条任务线各自一档），
## 值为 Reputation 枚举（Null=-1 .. Honoured=3）。要求「玩家声望 >= 门槛」。
## reputation = {"golden":int,"blade":int,"royal":int,"shadow":int}
static func reputation_ok(data: Dictionary, id: String, reputation: Dictionary) -> Dictionary:
	var req: Dictionary = info_of(data, id).get("quest_requirement", {})
	var bad: Array = []
	for line: String in ["golden", "blade", "royal", "shadow"]:
		var need: int = int(req.get(line, -1))
		if need < 0:
			continue  # -1 = Null，无要求
		if int(reputation.get(line, -1)) < need:
			bad.append({"line": line, "need": need, "have": int(reputation.get(line, -1))})
	return {"ok": bad.is_empty(), "blocked": bad}


## 打一场房间战。
## won=true → 进度 +1（IncreDungeonProgressCount）；won=false → 进度不变、连胜/进度都保留（原版无惩罚证据）。
## 返回 {ok, state, progress, completed, just_completed, reward, reward_missing, result_flag}
## reward 恒为空、reward_missing 恒为 true（原版无地下城奖励，见文件头证据）；
## result_flag = 原版 SetPlayerExploreDungeon 会写的 PlayerPrefs 键与值。
static func resolve_room(state: Dictionary, id: String, won: bool, data: Dictionary) -> Dictionary:
	var flag := {"key": RESULT_FLAG_KEY, "value": 1 if won else 0,
		"source": "BattleManager.SetPlayerExploreDungeon @0x5EC0EC（PlayerPrefs.SetInt）"}
	if not (data.get("dungeons", {}) as Dictionary).has(id):
		return {"ok": false, "state": state, "reason": "unknown_dungeon",
			"reward_missing": true, "result_flag": flag}
	var s: Dictionary = state.duplicate(true)
	var prog: Dictionary = s["progress"]
	var cur: int = int(prog.get(id, LOCKED))
	if cur < 0:
		return {"ok": false, "state": s, "reason": "dungeon_locked",
			"reward_missing": true, "result_flag": flag}
	var rooms: int = room_number(data, id)
	if cur >= rooms:
		return {"ok": false, "state": s, "reason": "already_completed",
			"reward_missing": true, "result_flag": flag}
	var completed_before: bool = cur == rooms
	if won:
		prog[id] = mini(cur + 1, rooms)
	var after: int = int(prog.get(id, LOCKED))
	var completed_now: bool = after == rooms
	return {
		"ok": true,
		"state": s,
		"id": id,
		"won": won,
		"progress": after,
		"room_number": rooms,
		"completed": completed_now,
		"just_completed": completed_now and not completed_before,
		"reward": {},
		"reward_missing": true,
		"result_flag": flag,
		"reward_note": "原版地下城无独立奖励（无 GenerateBattleResultDungeon、ActivateReport 对 Dungeon 直接 return，只写 PlayerExploreDungeon 标志）—— data/dungeon.json.battle_result",
	}


## 逐场文案：进第 room 个房间时显示 matchDescs[room-1]（DungeonExploringPanel 用）
static func match_desc(data: Dictionary, id: String, progress: int) -> String:
	var info := info_of(data, id)
	var descs: Array = info.get("match_descs", [])
	if descs.is_empty():
		return ""
	var idx: int = clampi(progress - 1, 0, descs.size() - 1)
	var localized = info.get("match_descs_zh")
	if not info.get("dlc_applied", false) and localized is Array and idx < localized.size():
		if localized[idx] != null and not String(localized[idx]).strip_edges().is_empty():
			return String(localized[idx])
	return String(descs[idx])


## 存档串（对齐 save_schema 样本 "Dungeon1;-1|Dungeon2;-1|…"）
static func save_string(state: Dictionary, data: Dictionary = {}) -> String:
	var parts: PackedStringArray = []
	var ids: Array = dungeon_ids(data)
	for i in ids.size():
		var id: String = String(ids[i])
		parts.append("Dungeon%d;%d" % [i + 1, progress_of(state, id)])
	return "|".join(parts)


static func parse_save_string(text: String, data: Dictionary = {}) -> Dictionary:
	var s: Dictionary = new_state()
	if text.strip_edges().is_empty():
		return s
	var ids: Array = dungeon_ids(data)
	for seg: String in text.split("|", false):
		var kv: PackedStringArray = seg.split(";", false)
		if kv.size() < 2:
			continue
		var key: String = kv[0].strip_edges()   # "Dungeon3"
		var num: int = 0
		var digits: String = key.replace("Dungeon", "")
		if digits.is_valid_int():
			num = int(digits)
		if num < 1 or num > ids.size():
			continue
		s["progress"][String(ids[num - 1])] = int(kv[1].strip_edges())
	return s


static func to_save(state: Dictionary, data: Dictionary = {}) -> Dictionary:
	return {"progress": (state.get("progress", {}) as Dictionary).duplicate(true),
		"raw": save_string(state, data)}


static func from_save(saved, data: Dictionary = {}) -> Dictionary:
	if saved is Dictionary and (saved as Dictionary).has("progress"):
		var s: Dictionary = new_state()
		var prog: Dictionary = (saved as Dictionary)["progress"]
		for id: String in dungeon_ids(data):
			s["progress"][id] = int(prog.get(id, LOCKED))
		return s
	if saved is String:
		return parse_save_string(String(saved), data)
	return new_state()
