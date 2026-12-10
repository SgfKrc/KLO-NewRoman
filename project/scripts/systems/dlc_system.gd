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


# ══════════════════════════════════════════════════════════════
# 加冕决战结果 + 内战前夜态势总结（§4.1 Final / §5.4 终幕）
# ══════════════════════════════════════════════════════════════

## 存档键：加冕决战是否已获胜（§6「终局：第 4 层第 1 + 加冕决战胜利」的第二个条件）。
const CLIMAX_WON_KEY := "climax_won"

## 加冕决战是否已获胜（存档缺键 → false；DLC 关闭时调用方不读即可）。
static func climax_won(save: Dictionary) -> bool:
	return bool(save.get(CLIMAX_WON_KEY, false))

## 加冕决战入口是否可用（`league.gd` 渲染用；纯判定，不写盘）：
##   DLC 开启 + 赛季已结算 + 第 1 名 + 最终层（king / 七选帝侯角逐）+ 尚未获胜。
static func climax_available(dlc: Dictionary, save: Dictionary, finished: bool,
		last_rank: int, is_final_league: bool) -> bool:
	if not enabled(dlc):
		return false
	if not finished or int(last_rank) != 1 or not is_final_league:
		return false
	return not climax_won(save)


## 记录加冕决战结果（§5.4 终幕第 1 步：美因茨大主教授大选帝侯金玺）。
##   won = true  → save[climax_won] = true，并把结局写进 save[climax]（won / won_tension）
##   won = false → 不置居 climax_won（保留 false，可重打），只把失败写进 save[climax].last_result
## DLC 关闭 / boss 为空 → ok = false 且存档不被修改（原版不产生这两个键）。
static func record_climax_result(save: Dictionary, dlc: Dictionary, won: bool,
		boss_id: String = "") -> Dictionary:
	var tension := tension_of(save, dlc)
	var out := {
		"ok": false, "won": won, "boss": boss_id, "name": "", "tension": tension,
		"side": tension_side(tension), "climax_won": climax_won(save), "reason": "",
	}
	if not enabled(dlc):
		out["reason"] = "dlc_disabled"
		return out
	var boss := boss_id
	if boss.is_empty():
		boss = climax_boss(dlc, tension)
	if boss.is_empty():
		out["reason"] = "no_boss"
		return out
	var saved = save.get(CLIMAX_KEY, {})
	var rec: Dictionary = (saved as Dictionary).duplicate(true) if saved is Dictionary else {}
	rec["boss"] = boss
	rec["name"] = String(rec.get("name", climax_boss_name(dlc, boss)))
	if rec["name"] == "":
		rec["name"] = climax_boss_name(dlc, boss)
	rec["tension"] = int(rec.get("tension", tension))
	rec["side"] = String(rec.get("side", tension_side(int(rec["tension"]))))
	rec["resolved"] = true
	rec["won"] = won
	rec["last_result"] = "win" if won else "loss"
	if won:
		rec["won_tension"] = tension
		save[CLIMAX_WON_KEY] = true
	elif not save.has(CLIMAX_WON_KEY):
		save[CLIMAX_WON_KEY] = false
	save[CLIMAX_KEY] = rec
	out["ok"] = true
	out["boss"] = boss
	out["name"] = String(rec["name"])
	out["climax_won"] = climax_won(save)
	out["reason"] = ""
	return out


# ── 帝国分裂态势总结（§5.4 终局面板新增展示项）──────────────
## 南方最后通牒（巴伐利亚白蓝火漆）。
const NOTICE_SOUTH_ZH := "致大选帝侯：你以教廷傀儡之名窃据金玺。奥格斯堡和约已死——巴伐利亚、美因茨、科隆、特里尔与医院骑士团即日封锁法兰克福；白蓝战旗已举，多瑙河对岸列阵待命。"
## 北方最后通牒（勃兰登堡红鹰火漆）。
const NOTICE_NORTH_ZH := "致大选帝侯：你以圣言之名亵渎金玺。奥格斯堡和约已死——勃兰登堡、普法尔茨、萨克森与条顿黑十字即日点燃红鹰烽火；易北河畔列阵待命。"
const NOTICE_VERDICT_ZH := "和约已死，帝国一分为二。"
## 定格插画（§5.4 用户拍板：白山原野对峙 / 第一发火炮引信燃至尽头未炸响的瞬间）。
const FREEZE_SCENE_ZH := "白山原野，南北两军遥遥对峙。第一发火炮的引信燃至尽头，尚未炸响——画面定格于此。"
const FREEZE_TODO_ZH := "TODO（美术）：§5.4 定格插画素材未产出；当前为「暗化背景 + 两封最后通牒文本」占位。"


## 按 electors[*].bloc 数票（南 / 北），跨 DLC 数据驱动，不硬编码 4:3。
static func elector_votes(dlc: Dictionary) -> Dictionary:
	var out := {"south": 0, "north": 0, "other": 0, "total": 0}
	var el = dlc.get("electors", {})
	if not (el is Dictionary):
		return out
	for key in (el as Dictionary).keys():
		if String(key).begins_with("_"):
			continue
		var e = (el as Dictionary)[key]
		if not (e is Dictionary):
			continue
		var bloc := String((e as Dictionary).get("bloc", ""))
		out["total"] = int(out["total"]) + 1
		if bloc == SIDE_SOUTH:
			out["south"] = int(out["south"]) + 1
		elif bloc == SIDE_NORTH:
			out["north"] = int(out["north"]) + 1
		else:
			out["other"] = int(out["other"]) + 1
	return out


## 「帝国分裂态势总结」（终局面板展示；纯数据，不写盘）。
## DLC 关闭 → {ok:false, reason:"dlc_disabled", ...}，场景据此整块隐藏。
## 结构：
##   tension / side / side_zh / range
##   votes {south, north, total, south_pct, north_pct}
##   south {leader, name_zh, title_zh, electors[], orders[], muster_zh, notice_zh, seal_zh}
##   north {同上，free_cities_ally}
##   climax {boss, name_zh, resolved, won, tension}
##   event {id, name_zh} / verdict_zh / freeze {scene_zh, notices[], todo_zh}
##   lock {locked, chapter, chapter_zh, next_chapter_zh}
##   todo []（设计稿未给口径的项，逐条标注）
static func climax_summary(save: Dictionary, dlc: Dictionary) -> Dictionary:
	var out := {
		"ok": false, "reason": "dlc_disabled", "tension": 0,
		"side": SIDE_NEUTRAL, "side_zh": "", "range": {"min": 0, "max": 0},
		"votes": {}, "south": {}, "north": {}, "climax": {},
		"event": {}, "verdict_zh": "", "freeze": {}, "lock": {}, "todo": [],
	}
	if not enabled(dlc):
		return out
	var tension := tension_of(save, dlc)
	var rng := tension_range(dlc)
	var ws := world_state(dlc)
	var ec = dlc.get("endgame_climax", {})
	var ec_d: Dictionary = ec if ec is Dictionary else {}
	var split = ws.get("elector_vote_split", {})
	var split_d: Dictionary = split if split is Dictionary else {}
	var free_ally := String(split_d.get("free_cities_ally", "north"))
	var votes := elector_votes(dlc)
	var total := maxi(1, int(votes["total"]))
	var south_boss := String(ec_d.get("south_boss", "bavaria"))
	var north_boss := String(ec_d.get("north_boss", "brandenburg"))

	# 加冕决战记录：优先读已判定（save.climax），否则按当前张力现算（不写盘）
	var saved = save.get(CLIMAX_KEY, {})
	var rec: Dictionary = saved if saved is Dictionary else {}
	var boss := String(rec.get("boss", ""))
	var boss_tension := int(rec.get("tension", tension))
	if boss.is_empty():
		boss = climax_boss(dlc, tension)
		boss_tension = tension
	var resolved := not rec.is_empty()
	var won := climax_won(save)

	out["ok"] = true
	out["reason"] = ""
	out["tension"] = tension
	out["side"] = tension_side(tension)
	out["side_zh"] = _side_zh(tension)
	out["range"] = {"min": rng.x, "max": rng.y}
	out["votes"] = {
		"south": int(votes["south"]),
		"north": int(votes["north"]),
		"total": int(votes["total"]),
		"south_pct": int(float(votes["south"]) / float(total) * 100.0),
		"north_pct": int(float(votes["north"]) / float(total) * 100.0),
		"free_cities_ally": free_ally,
	}
	out["south"] = {
		"leader": south_boss,
		"name_zh": climax_boss_name(dlc, south_boss),
		"title_zh": _elector_title(dlc, south_boss),
		"electors": _electors_of_bloc(dlc, SIDE_SOUTH),
		"orders": ["医院骑士团"],
		"muster_zh": "白蓝战旗 · 美因茨 / 科隆 / 特里尔钟声齐鸣 · 医院骑士团越过多瑙河",
		"notice_zh": NOTICE_SOUTH_ZH,
		"seal_zh": "白蓝火漆",
	}
	out["north"] = {
		"leader": north_boss,
		"name_zh": climax_boss_name(dlc, north_boss),
		"title_zh": _elector_title(dlc, north_boss),
		"electors": _electors_of_bloc(dlc, SIDE_NORTH),
		"orders": ["条顿骑士团"],
		"muster_zh": "红鹰烽火 · 普法尔茨狮鹫骑兵 · 萨克森佣仆 · 条顿黑十字列阵易北河",
		"notice_zh": NOTICE_NORTH_ZH,
		"seal_zh": "红鹰火漆",
		"free_cities_ally": free_ally,
	}
	out["climax"] = {
		"boss": boss,
		"name_zh": climax_boss_name(dlc, boss),
		"resolved": resolved,
		"won": won,
		"tension": boss_tension,
		"title_zh": String(ec_d.get("title_zh", ec_d.get("title", ""))),
	}
	out["event"] = {
		"id": String(ec_d.get("event", "")),
		"name_zh": String(ec_d.get("event_name_zh", "")),
		"final_dungeon_id": String(ec_d.get("final_dungeon_id", "")),
		"final_dungeon_name_zh": String(ec_d.get("final_dungeon_name_zh", "")),
	}
	out["verdict_zh"] = NOTICE_VERDICT_ZH
	out["freeze"] = {
		"scene_zh": FREEZE_SCENE_ZH,
		"notices": [NOTICE_SOUTH_ZH, NOTICE_NORTH_ZH],
		"todo_zh": FREEZE_TODO_ZH,
		"image": "",
	}
	out["lock"] = {
		"locked": true,
		"chapter": String(ws.get("climax", "eve_of_civil_war")),
		"chapter_zh": String(ws.get("climax_zh", "内战前夜")),
		"next_chapter_zh": "三十年魔幻战争",
	}
	out["todo"] = [
		"南北战备度：设计稿只给选举票数（南 4 : 北 3），没有兵力 / 战备度数值 → 此处按票数折算百分比",
		"定格插画（§5.4 白山原野 / 火炮引信定格）美术素材未产出 → image 为空，界面走占位",
		"终局面板 7 个按钮中的「玩第一代 / 更多 / 付费 / submitScore」无对应服务（原版是 IAP + GameCenter）→ 标不可用",
	]
	return out


static func _side_zh(tension: int) -> String:
	if tension < 0:
		return "极南 · 帝国国教 / 巴伐利亚"
	if tension > 0:
		return "极北 · 新教 / 勃兰登堡"
	return "中立 · 南北 4:3 僵局"


static func _elector_title(dlc: Dictionary, elector_id: String) -> String:
	var el = dlc.get("electors", {})
	if el is Dictionary and (el as Dictionary).has(elector_id):
		var e = (el as Dictionary)[elector_id]
		if e is Dictionary:
			return String((e as Dictionary).get("title", ""))
	return ""


## 某阵营的选帝侯 id 列表（按 seat 升序），供态势总结列出票源。
static func _electors_of_bloc(dlc: Dictionary, bloc: String) -> Array:
	var el = dlc.get("electors", {})
	var out: Array = []
	if not (el is Dictionary):
		return out
	for key in (el as Dictionary).keys():
		if String(key).begins_with("_"):
			continue
		var e = (el as Dictionary)[key]
		if not (e is Dictionary):
			continue
		if String((e as Dictionary).get("bloc", "")) != bloc:
			continue
		out.append({
			"id": String(key),
			"seat": int((e as Dictionary).get("seat", 0)),
			"name_zh": String((e as Dictionary).get("name_zh", "")),
			"title": String((e as Dictionary).get("title", "")),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["seat"]) < int(b["seat"]))
	return out
