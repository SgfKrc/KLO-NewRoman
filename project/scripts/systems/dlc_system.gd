class_name DlcSystem
extends RefCounted
## DLC-1《魔幻神罗》运行时规则 —— 南北张力（ImperialTension）+ 加冕决战 Boss 判定。
##
## 设计依据：docs/dlc-magna-germania.md
##   · §4.3 南北分裂触发：张力 -100（极南）↔ +100（极北）；偏北 → 巴伐利亚为最终 Boss，
##           偏南 → 勃兰登堡为最终 Boss
##   · §8.4 lead 裁决：范围 -100..+100、每任务 ±2~3、Boss 按玩家倾向动态选
##   · §6.2 Overlay：数据来自 data/dlc_magna_germania.json 的
##           world_state / factions_override / endgame_climax / electors
##
## 纯静态函数（不依赖 autoload、不写盘），可 headless 单测：
##   张力写入 = 调用方把 SaveSystem.data 传进来（引用），本类只改这一个键。
##   **DLC 关闭（dlc == {}）时所有函数返回「未生效」且一个字节都不改存档** ——
##   原版行为与 DLC 引入前完全一致。
##
## 张力语义（写入口径）：
##   · 存档键 `imperial_tension`（int，clamp 到 world_state.imperial_tension_range）
##   · 递增方向由派系阵营决定：factions_override[faction].tension_direction（南 -1 / 北 +1）；
##     缺字段时按 bloc 推（south → -1、north → +1）
##   · `delta` 的**绝对值是幅度**，符号由阵营方向决定（例如"完成任务 royal" 总是把张力推向南方）

const DLC_ID := "magna_germania"
## 存档键：南北张力值
const TENSION_KEY := "imperial_tension"
## 存档键：加冕决战判定结果 {boss, name, tension, side, rule, resolved}
const CLIMAX_KEY := "climax"

const DEFAULT_TENSION_MIN := -100
const DEFAULT_TENSION_MAX := 100
const DEFAULT_TENSION_INIT := 0
## world_state.imperial_tension_per_quest 缺失时的兜底幅度（§8.4「每任务 ±2~3」取区间下限）
const DEFAULT_PER_QUEST_MAGNITUDE := 2

const SIDE_SOUTH := "south"
const SIDE_NORTH := "north"
const SIDE_NEUTRAL := "neutral"


# ══════════════════════════════════════════════════════════════
# 生效判定与 world_state
# ══════════════════════════════════════════════════════════════

## 覆盖层是否生效：只看 _meta.dlc_id 是否非空（ContentDB.load_dlc 已按存档判定过）。
static func enabled(dlc: Dictionary) -> bool:
	if dlc.is_empty():
		return false
	var meta = dlc.get("_meta", {})
	if not (meta is Dictionary):
		return false
	return not String((meta as Dictionary).get("dlc_id", "")).is_empty()


static func world_state(dlc: Dictionary) -> Dictionary:
	var ws = dlc.get("world_state", {})
	return ws if ws is Dictionary else {}


## 张力取值范围 [min, max]（world_state.imperial_tension_range，缺省 -100..100）。
static func tension_range(dlc: Dictionary) -> Vector2i:
	var rng = world_state(dlc).get("imperial_tension_range", null)
	if rng is Array and (rng as Array).size() >= 2:
		var lo := int(rng[0])
		var hi := int(rng[1])
		if lo > hi:
			var t := lo
			lo = hi
			hi = t
		return Vector2i(lo, hi)
	return Vector2i(DEFAULT_TENSION_MIN, DEFAULT_TENSION_MAX)


## 张力初值（world_state.imperial_tension_init，clamp 到范围）。
static func tension_init(dlc: Dictionary) -> int:
	var rng := tension_range(dlc)
	var raw := int(world_state(dlc).get("imperial_tension_init", DEFAULT_TENSION_INIT))
	return clampi(raw, rng.x, rng.y)


## 每任务张力幅度（world_state.imperial_tension_per_quest.min_abs，缺省 2）。
## 设计稿只给区间 ±2~3，逐任务数值未定 → 默认取区间下限，调用方可显式传更大的幅度。
static func per_quest_magnitude(dlc: Dictionary) -> int:
	var per = world_state(dlc).get("imperial_tension_per_quest", {})
	if per is Dictionary:
		var m = (per as Dictionary).get("min_abs", null)
		if m != null and int(m) > 0:
			return int(m)
	return DEFAULT_PER_QUEST_MAGNITUDE


# ══════════════════════════════════════════════════════════════
# 派系 / 阵营方向
# ══════════════════════════════════════════════════════════════

## 派系条目：优先生效视图的派生段 factions（带 id），回落 factions_override 原样条目。
static func faction_entry(dlc: Dictionary, faction_id: String) -> Dictionary:
	if dlc.is_empty():
		return {}
	var merged = dlc.get("factions", {})
	if merged is Dictionary and (merged as Dictionary).has(faction_id):
		var e = (merged as Dictionary)[faction_id]
		if e is Dictionary:
			return e
	var fo = dlc.get("factions_override", {})
	if fo is Dictionary and (fo as Dictionary).has(faction_id):
		var e2 = (fo as Dictionary)[faction_id]
		if e2 is Dictionary:
			return e2
	return {}


## 阵营（south / north；未知返回 ""）。
static func bloc_of(dlc: Dictionary, faction_id: String) -> String:
	return String(faction_entry(dlc, faction_id).get("bloc", ""))


## 阵营 → 张力方向：south = -1（偏南）、north = +1（偏北）；未知 0。
static func bloc_direction(bloc: String) -> int:
	match bloc:
		SIDE_SOUTH:
			return -1
		SIDE_NORTH:
			return 1
		_:
			return 0


## 派系 → 张力方向（factions_override.tension_direction；缺字段按 bloc 推）。
## 未知派系返回 0（调用方据此拒绝写入）。
static func tension_direction(dlc: Dictionary, faction_id: String) -> int:
	var entry := faction_entry(dlc, faction_id)
	if entry.is_empty():
		return 0
	var d = entry.get("tension_direction", null)
	if d != null:
		var v := int(d)
		if v > 0:
			return 1
		if v < 0:
			return -1
	return bloc_direction(String(entry.get("bloc", "")))


# ══════════════════════════════════════════════════════════════
# 张力读写
# ══════════════════════════════════════════════════════════════

## 当前张力：存档里有就用（clamp 到覆盖层范围），否则用 world_state 初值。
static func tension_of(save: Dictionary, dlc: Dictionary) -> int:
	var rng := tension_range(dlc)
	if save.has(TENSION_KEY):
		return clampi(int(save[TENSION_KEY]), rng.x, rng.y)
	return tension_init(dlc)


## 张力 → 倾向（south / north / neutral），供 UI 与 Boss 判定共用。
static func tension_side(tension: int) -> String:
	if tension < 0:
		return SIDE_SOUTH
	if tension > 0:
		return SIDE_NORTH
	return SIDE_NEUTRAL


## 张力变化的统一写入（内部）：给方向与幅度，clamp 到范围并写 save[TENSION_KEY]。
static func _apply(save: Dictionary, direction: int, magnitude: int, dlc: Dictionary,
		tag: Dictionary = {}) -> Dictionary:
	var before := tension_of(save, dlc)
	var rng := tension_range(dlc)
	var wanted := magnitude * direction
	var target := clampi(before + wanted, rng.x, rng.y)
	var applied := target - before
	save[TENSION_KEY] = target
	var out: Dictionary = tag.duplicate(true)
	out["ok"] = true
	out["before"] = before
	out["tension"] = target
	out["applied"] = applied
	out["wanted"] = wanted
	out["direction"] = direction
	out["side"] = tension_side(target)
	out["min"] = rng.x
	out["max"] = rng.y
	out["clamped"] = applied != wanted
	out["reason"] = "at_limit" if (applied == 0 and wanted != 0) else ""
	return out


## 记录一次南北张力变化（§4.3）。
##   delta 的绝对值是幅度，方向由 faction 的阵营决定（南 -1 / 北 +1）。
## 返回 {ok, before, tension, applied, direction, side, clamped, reason, ...}。
## DLC 关闭 / 未知派系 / 无方向 → ok = false 且 save **不被修改**。
static func record_tension(save: Dictionary, faction_id: String, delta: int,
		dlc: Dictionary = {}) -> Dictionary:
	var before := tension_of(save, dlc)
	var out := {
		"ok": false, "faction": faction_id, "delta": int(delta),
		"before": before, "tension": before, "applied": 0, "direction": 0,
		"side": tension_side(before), "reason": "",
	}
	if not enabled(dlc):
		out["reason"] = "dlc_disabled"
		return out
	var direction := tension_direction(dlc, faction_id)
	if direction == 0:
		out["reason"] = "unknown_faction" if faction_entry(dlc, faction_id).is_empty() else "no_direction"
		return out
	if int(delta) == 0:
		out["ok"] = true
		out["magnitude"] = 0
		return out
	var r := _apply(save, direction, absi(int(delta)), dlc, {
		"faction": faction_id,
		"bloc": bloc_of(dlc, faction_id),
		"delta": int(delta),
		"magnitude": absi(int(delta)),
	})
	return r


## 按阵营（south / north）记录张力：占领领地等没有派系只有 bloc 标签（§6 locations.bloc）的场景用。
static func record_bloc_tension(save: Dictionary, bloc: String, delta: int,
		dlc: Dictionary = {}) -> Dictionary:
	var before := tension_of(save, dlc)
	var out := {
		"ok": false, "bloc": bloc, "delta": int(delta),
		"before": before, "tension": before, "applied": 0, "direction": 0,
		"side": tension_side(before), "reason": "",
	}
	if not enabled(dlc):
		out["reason"] = "dlc_disabled"
		return out
	var direction := bloc_direction(bloc)
	if direction == 0:
		out["reason"] = "unknown_bloc"
		return out
	if int(delta) == 0:
		out["ok"] = true
		out["magnitude"] = 0
		return out
	return _apply(save, direction, absi(int(delta)), dlc, {
		"bloc": bloc,
		"delta": int(delta),
		"magnitude": absi(int(delta)),
	})


## 任务结算钩子：胜利才计张力（失败不计，设计稿未给失败反向）。
## magnitude <= 0 → 取 world_state.per_quest 区间下限（§4.3 / §8.4「每任务 ±2~3」）。
## 返回结构同 record_tension，另带 magnitude / magnitude_source / event。
static func record_quest_completed(save: Dictionary, faction_id: String, won: bool,
		dlc: Dictionary = {}, magnitude: int = 0) -> Dictionary:
	if not enabled(dlc):
		return {"ok": false, "reason": "dlc_disabled", "event": "quest_completed",
			"tension": tension_of(save, dlc)}
	if not won:
		return {"ok": false, "reason": "quest_not_completed", "event": "quest_completed",
			"tension": tension_of(save, dlc)}
	var mag := int(magnitude)
	var source := "explicit"
	if mag <= 0:
		mag = per_quest_magnitude(dlc)
		source = "world_state.per_quest"
	var r := record_tension(save, faction_id, mag, dlc)
	r["magnitude"] = mag
	r["magnitude_source"] = source
	r["event"] = "quest_completed"
	return r


## 占领领地钩子：按领地 bloc 标签推进张力（§6 locations.bloc: south / north / free）。
## magnitude <= 0 → 沿用 per_quest 区间下限（**设计稿未给占领领地的张力数值，这里 TODO**）。
static func record_territory_captured(save: Dictionary, bloc: String, dlc: Dictionary = {},
		magnitude: int = 0) -> Dictionary:
	var mag := int(magnitude)
	var source := "explicit"
	if mag <= 0:
		mag = per_quest_magnitude(dlc)
		source = "TODO:per_quest（§4.3 未给占领领地数值，暂沿用任务区间下限）"
	var r := record_bloc_tension(save, bloc, mag, dlc)
	r["magnitude"] = mag
	r["magnitude_source"] = source
	r["event"] = "territory_captured"
	r["todo"] = "TODO：占领领地的张力增幅设计稿未给，当前沿用每任务区间下限"
	return r


# ══════════════════════════════════════════════════════════════
# 加冕决战 Boss 判定（§4.3 / §4.1 Final）
# ══════════════════════════════════════════════════════════════

## 加冕决战裁决：返回 {boss, side, rule, todo, south_boss, north_boss}。
## 张力 < 0（偏南）→ north_boss（勃兰登堡）；> 0（偏北）→ south_boss（巴伐利亚）；
## == 0（完全中立）→ 设计稿未定：若数据给了 endgame_climax.neutral_boss 用它，
## 否则回落到 south_boss，并在 todo 里标注（不随机，保证可复现可测）。
static func climax_decision(dlc: Dictionary, tension: int) -> Dictionary:
	var ec = dlc.get("endgame_climax", {})
	if not (ec is Dictionary):
		ec = {}
	var south := String((ec as Dictionary).get("south_boss", ""))
	var north := String((ec as Dictionary).get("north_boss", ""))
	var out := {
		"boss": "", "side": tension_side(tension), "tension": int(tension),
		"rule": "", "todo": "", "south_boss": south, "north_boss": north,
	}
	if not enabled(dlc):
		out["rule"] = "DLC 未启用 → 无加冕决战（原版行为）"
		return out
	if tension < 0:
		out["boss"] = north
		out["rule"] = "偏南（张力 %d < 0）→ 北方勃兰登堡率新教 / 普法尔茨 / 条顿成为最终 Boss（§4.3）" % tension
	elif tension > 0:
		out["boss"] = south
		out["rule"] = "偏北（张力 %d > 0）→ 南方巴伐利亚率南方同盟封锁法兰克福成为最终 Boss（§4.3）" % tension
	else:
		var neutral := String((ec as Dictionary).get("neutral_boss", ""))
		out["boss"] = neutral if not neutral.is_empty() else south
		out["rule"] = "张力 = 0（完全中立）→ 设计稿未给裁决规则，回落 south_boss（§4.3 / endgame_climax.boss_rule_todo）"
		out["todo"] = "TODO：张力恰好为 0 时的裁决规则未定（lead 待拍）；当前默认巴伐利亚"
	out["name"] = climax_boss_name(dlc, String(out["boss"]))
	return out


## 按张力给出加冕决战 Boss 的选帝侯 id（DLC 关闭 → ""）。
static func climax_boss(dlc: Dictionary, tension: int) -> String:
	return String(climax_decision(dlc, tension).get("boss", ""))


## Boss（选帝侯 id）的中文显示名：electors[id].name_zh；查不到返回 id 本身。
static func climax_boss_name(dlc: Dictionary, boss_id: String) -> String:
	if boss_id.is_empty():
		return ""
	var el = dlc.get("electors", {})
	if el is Dictionary and (el as Dictionary).has(boss_id):
		var e = (el as Dictionary)[boss_id]
		if e is Dictionary:
			return String((e as Dictionary).get("name_zh", boss_id))
	return boss_id
