extends Node
## 全局游戏状态机：BOOT / MENU / MAP / BATTLE / RESULT
## 对齐原版结构：主菜单 → inGameState → 结算（主类字段 ui_mainMenu / inGameState / ui_transition）
## 所有场景切换唯一入口，禁止场景脚本直接 change_scene。
##
## 战斗接线（A1/A2，见 docs/battle-wire.md）：
##   · 各系统进入 battle.tscn 前用 build_battle_context(source, params) 装配“战斗上下文”
##     （敌方编成/难度/来源/回写字段），经 goto_battle_with(ctx) 交给战斗场景；
##   · battle.tscn 读 battle_context 装配真实战斗（不再固定 5v5），结束后调
##     apply_battle_result(win)，按来源回调对应系统的 resolve/结算并写存档；
##   · 难度（Normal=0 / Hard=1 / Insane=2）存 SaveSystem.data["difficulty"]，
##     装配敌人时经 UnitStats.apply_difficulty 缩放。

signal state_changed(old_state: int, new_state: int)

enum State { BOOT, MENU, HUB, MAP, TRAINING, LEAGUE, SIEGE, QUEST, ACHIEVEMENT, BATTLE, RESULT,
	SPLASH, COMIC, CREDITS, RECRUITMENT, CLASSDB, CLASSADV, MARKET, DUNGEON, BATTLETHON, FACILITY, END_GAME }

const SCENES := {
	State.MENU: "res://scenes/main_menu.tscn",
	State.HUB: "res://scenes/game_hub.tscn",
	State.MAP: "res://scenes/world_map.tscn",
	State.TRAINING: "res://scenes/training.tscn",
	State.LEAGUE: "res://scenes/league.tscn",
	State.SIEGE: "res://scenes/siege.tscn",
	State.QUEST: "res://scenes/quest.tscn",
	State.ACHIEVEMENT: "res://scenes/achievement.tscn",
	State.BATTLE: "res://scenes/battle.tscn",
	# B3 启动流程（docs/menu-save.md）：启动页 → 主菜单 → 槽位/难度 → 开场漫画 → Hub
	State.SPLASH: "res://scenes/splash.tscn",
	State.COMIC: "res://scenes/comic.tscn",
	State.CREDITS: "res://scenes/credits.tscn",
	State.RECRUITMENT: "res://scenes/recruitment.tscn",
	State.CLASSDB: "res://scenes/classdb.tscn",
	State.CLASSADV: "res://scenes/classadv.tscn",
	State.MARKET: "res://scenes/market.tscn",
	State.DUNGEON: "res://scenes/dungeon.tscn",
	State.BATTLETHON: "res://scenes/battlethon.tscn",
	State.FACILITY: "res://scenes/upgrade_facility.tscn",
	State.END_GAME: "res://scenes/end_game.tscn",
}

# ── 战斗接线常量 ──────────────────────────────────────────
const UnitStats := preload("res://scripts/systems/unit_stats.gd")
const UnitGenerator := preload("res://scripts/systems/unit_generator.gd")
const Party := preload("res://scripts/systems/party_system.gd")
const ClassAdv := preload("res://scripts/systems/classadv_system.gd")
const Skills := preload("res://scripts/systems/skill_effects.gd")
const QuestSystem := preload("res://scripts/systems/quest_system.gd")
const SiegeSystem := preload("res://scripts/systems/siege_system.gd")
const LeagueSystem := preload("res://scripts/systems/league_system.gd")
const DungeonSystem := preload("res://scripts/systems/dungeon_system.gd")
const BattlethonSystem := preload("res://scripts/systems/battlethon_system.gd")
const EGS := preload("res://scripts/systems/end_game_system.gd")

const DATA_UNITS := "res://data/units.json"
const DATA_QUESTS := "res://data/quests.json"
const DATA_SIEGE := "res://data/siege.json"
const DATA_LOCATIONS := "res://data/locations.json"
const DATA_LEAGUE := "res://data/league.json"
const DATA_DUNGEON := "res://data/dungeon.json"
const DATA_BATTLETHON := "res://data/battlethon.json"

## 难度枚举与 EndGameSystem.difficulty_index 一致：Normal=0 / Hard=1 / Insane=2
const DIFFICULTY_NAMES := ["Normal", "Hard", "Insane"]
const DIFFICULTY_ZH := ["普通", "困难", "疯狂"]
## 单场战斗上限（秒）；上下文可覆盖
const DEFAULT_BATTLE_MAX_TIME := 30.0
## 阵型行长度上限（原版 formations 每行 5 个 formationType）
const MAX_FORMATION := 5
## ClassType：Knight0 / Warrior1 / Thief2 / Archer3 / Magician4（与 unit_generation.class_type_order 同序）
const CLASS_TYPE_KEYS := ["knight", "warrior", "thief", "archer", "mage"]

## 来源 → 战斗结束后的返回场景
const SOURCE_RETURN := {
	"quest": "res://scenes/quest.tscn",
	"siege": "res://scenes/siege.tscn",
	"defense": "res://scenes/siege.tscn",
	"league": "res://scenes/league.tscn",
	"dungeon": "res://scenes/dungeon.tscn",
	"battlethon": "res://scenes/battlethon.tscn",
	"climax": "res://scenes/league.tscn",
	"training": "res://scenes/training.tscn",
}

## build_battle_context 的保留参数键（其余进 meta，供结算回写使用）
const RESERVED_PARAM_KEYS := [
	"return_scene", "difficulty", "seed", "max_time", "label", "detail", "allies", "enemies",
]

var current: State = State.BOOT
var credits_origin := State.MENU
var advancement_origin := State.HUB

## 进入战斗时交给 battle.tscn 的上下文；为空 = 训练场演示（旧行为）
var battle_context: Dictionary = {}
## 最近一次战斗结算摘要（供测试/日志读取）
var last_battle_result: Dictionary = {}

static var _json_cache: Dictionary = {}


func goto_menu() -> void:
	_transition(State.MENU)


## 启动页（boot 之后第一个界面，原版 o1_menu「开始奥德赛」）。
func goto_splash() -> void:
	_transition(State.SPLASH)


## 开场漫画（新游戏选完难度后播放，可跳过 → goto_hub）。
func goto_comic() -> void:
	_transition(State.COMIC)


## 制作组/赞助/版权页。
func goto_credits() -> void:
	credits_origin = current if current in [State.HUB, State.END_GAME] else State.MENU
	_transition(State.CREDITS)


func leave_credits() -> void:
	_transition(credits_origin)


func leave_advancement() -> void:
	_transition(advancement_origin)


func goto_hub() -> void:
	_transition(State.HUB)


func goto_map() -> void:
	_transition(State.MAP)


func goto_training() -> void:
	_transition(State.TRAINING)


func goto_league() -> void:
	_transition(State.LEAGUE)


func goto_siege() -> void:
	_transition(State.SIEGE)


func goto_quest() -> void:
	_transition(State.QUEST)


func goto_achievement() -> void:
	_transition(State.ACHIEVEMENT)


func goto_battle() -> void:
	goto_battle_with(build_battle_context("training", {"allies": ally_units(),
		"label": "训练场切磋", "detail": "友谊赛，不消耗资源"}))


## 带上下文进入真实战斗（A1 唯一入口）。
func goto_battle_with(ctx: Dictionary) -> void:
	battle_context = ctx.duplicate(true)
	_transition(State.BATTLE)


func _transition(new_state: State) -> void:
	var path: String = SCENES.get(new_state, "")
	if path.is_empty() or not ResourceLoader.exists(path):
		push_error("[GameState] 场景缺失: %s" % path)
		return
	if new_state == State.CLASSADV:
		advancement_origin = State.FACILITY if current == State.FACILITY else State.HUB
	var old := current
	current = new_state
	state_changed.emit(old, new_state)
	# 用 call_deferred：避免在 _ready / 节点增删过程中直接 change_scene 触发 remove_child 冲突
	get_tree().call_deferred("change_scene_to_file", path)


func goto_scene(path: String) -> void:
	var target = SCENES.find_key(path)
	if target == null:
		push_error("[GameState] 未登记场景 %s" % path)
		return
	_transition(target)


# ══════════════════════════════════════════════════════════
# 难度（A2）
# ══════════════════════════════════════════════════════════

## 当前难度索引 0/1/2；存档缺失时按 Normal。
func difficulty_index() -> int:
	return clampi(int(SaveSystem.data.get("difficulty", 0)), 0, 2)


func difficulty_name(idx: int = -1) -> String:
	var i: int = difficulty_index() if idx < 0 else clampi(idx, 0, 2)
	return String(DIFFICULTY_NAMES[i])


func difficulty_zh(idx: int = -1) -> String:
	var i: int = difficulty_index() if idx < 0 else clampi(idx, 0, 2)
	return String(DIFFICULTY_ZH[i])


## 写难度（内存；落盘由调用方 save_game 或战斗结束时统一写）。
func set_difficulty(idx: int) -> int:
	var i: int = clampi(idx, 0, 2)
	SaveSystem.data["difficulty"] = i
	return i


# ══════════════════════════════════════════════════════════
# 战斗上下文装配（A1）
# ══════════════════════════════════════════════════════════

## 装配战斗上下文。params 里除保留键外全部进 meta（供结算回写）。
## 返回 {source, return_scene, difficulty, difficulty_name, label, detail, seed,
##       max_time, enemy_plan, allies[], enemies[], meta{}}
func build_battle_context(source: String, params: Dictionary = {}) -> Dictionary:
	var diff: int = clampi(int(params.get("difficulty", difficulty_index())), 0, 2)
	var seed_value: int = int(params.get("seed", randi()))
	var plan := _enemy_plan(source, params)
	plan["seed"] = seed_value
	var allies: Array
	if params.has("allies"):
		allies = params["allies"]
	elif source == "training":
		allies = _training_roster()
	else:
		allies = ally_units()
	var enemies: Array
	if params.has("enemies"):
		enemies = params["enemies"]
	else:
		enemies = generate_enemy_units(plan, diff)
	var meta := {}
	for key in params.keys():
		if not RESERVED_PARAM_KEYS.has(String(key)):
			meta[String(key)] = params[key]
	return {
		"source": source,
		"return_scene": String(params.get("return_scene", SOURCE_RETURN.get(source, ""))),
		"difficulty": diff,
		"difficulty_name": String(DIFFICULTY_NAMES[diff]),
		"difficulty_zh": String(DIFFICULTY_ZH[diff]),
		"label": String(params.get("label", plan.get("label", source))),
		"detail": String(params.get("detail", plan.get("detail", ""))),
		"seed": seed_value,
		"max_time": float(params.get("max_time", DEFAULT_BATTLE_MAX_TIME)),
		"enemy_plan": plan.duplicate(true),
		"allies": allies,
		"enemies": enemies,
		"meta": meta,
	}


## 敌方编成计划 {units, formation, stats, label, detail, seed}。
## 数据缺口：quests.json 的 enemy_stats / league 的对手曲线未导出 → 明确 heuristic（docs/battle-wire.md）。
func _enemy_plan(source: String, params: Dictionary) -> Dictionary:
	match source:
		"quest":
			var qid := String(params.get("qid", ""))
			var q: Dictionary = (_json(DATA_QUESTS).get("quests", {}) as Dictionary).get(qid, {})
			if q.is_empty():
				return {}
			var plan := QuestSystem.enemy_plan(q)
			var view := QuestSystem.localized_quest(q, ContentDB.get_dlc())
			plan["label"] = "任务 · %s" % QuestSystem.quest_title(view)
			plan["detail"] = "难度 %d　敌军 %d 人　阵型 %d" % [int(q.difficulty), plan.units, plan.formation]
			return plan
		"siege", "defense":
			var pid := String(params.get("pid", ""))
			var p: Dictionary = (_json(DATA_SIEGE).get("siege_points", {}) as Dictionary).get(pid, {})
			if p.is_empty():
				return {}
			var enemy: Dictionary = p.get("enemy", {})
			var total_stats := 0
			if enemy.get("total_stats") != null:
				total_stats = int(enemy["total_stats"])
			else:
				total_stats = 20 + int(p.get("difficulty", 1)) * 5
			return {
				"units": clampi(int(enemy.get("unit_count", 5)), 1, MAX_FORMATION),
				"formation": clampi(int(enemy.get("formation", 0)), 0, 5),
				"stats": total_stats,
				"label": "围城 · %s" % String(_json(DATA_LOCATIONS).get(pid, {}).get("name_zh", p.get("name", pid))),
				"detail": "围攻目标 %s" % pid,
			}
		"league":
			var data := _json(DATA_LEAGUE)
			var lid := String(params.get("league_id", String(_league_state(data).get("league_id", "village"))))
			var league: Dictionary = (data.get("leagues", {}) as Dictionary).get(lid, {})
			if league.is_empty():
				return {}
			var match_no := maxi(0, int(params.get("match_no", 0)) - 1)
			var gens: Array = league.get("generals", [])
			var strength := 2
			if not gens.is_empty():
				strength = int((gens[clampi(match_no, 0, gens.size() - 1)] as Dictionary).get("strength", 2))
			# TODO(数据缺口)：联赛对手强度曲线未导出 → 层级 + 将军 strength 折算
			var idx := int(league.get("league_id", 0))
			return {
				"units": int(params.get("enemy_units", 5)),
				"formation": 3,
				"stats": 20 + strength * 5 + idx * 10,
				"label": "联赛 · %s" % String(league.get("display_name", lid)),
				"detail": "第 %d 场对手（强度 %d）" % [match_no + 1, strength],
			}
		"dungeon":
			var did := String(params.get("dungeon_id", ""))
			var data := _json(DATA_DUNGEON)
			var info: Dictionary = (data.get("dungeons", {}) as Dictionary).get(did, {})
			if info.is_empty():
				return {}
			var rooms := maxi(1, int(info.get("room_number", 1)))
			var room := clampi(int(params.get("room", 1)), 1, rooms)
			var boss := room >= rooms
			var dif := int(info.get("difficulty", 1))
			# TODO(数据缺口)：地下城每房间敌军组成未导出 → 难度 × 房间序累进折算
			return {
				"units": 5 if boss else 3,
				"formation": 4 if boss else 1,
				"stats": 18 + dif * 6 + (room - 1) * 4,
				"label": "地下城 · %s 第 %d 室" % [_dungeon_title(did, data), room],
				"detail": "首领房" if boss else "普通房",
			}
		"battlethon":
			var st := BattlethonSystem.from_save(SaveSystem.data.get("battlethon", null), _json(DATA_BATTLETHON))
			var streak := maxi(0, int(st.get("streak", 0)))
			# TODO(数据缺口)：每场对手强度曲线（GenerateUnitsBattlethon）未导出 → 连胜累进折算
			return {
				"units": 3,
				"formation": 0,
				"stats": 20 + 6 * streak,
				"label": "竞技场 · 第 %d 场" % (streak + 1),
				"detail": "当前连胜 %d" % streak,
			}
		_:
			# 训练场演示：固定 5 体敌军（旧 demo 行为）
			return {
				"units": 5, "formation": 0, "stats": 40,
				"label": "训练场演示战", "detail": "固定示范编成",
			}


## 用阵型池 + UnitGenerator 生成敌方单位（四维 → UnitStats → 难度缩放）。
## 每个条目：{unit_id, name, class_type(int), four[4], stats{}}
func generate_enemy_units(plan: Dictionary, difficulty: int) -> Array:
	var out: Array = []
	if plan.is_empty():
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = int(plan.get("seed", 0))
	var formation: int = clampi(int(plan.get("formation", 0)), 0, 5)
	var units: int = clampi(int(plan.get("units", 5)), 1, MAX_FORMATION)
	var i_stats: int = maxi(1, int(plan.get("stats", 20)))
	var gens := UnitGenerator.generate_units_quest(formation, units, i_stats, rng)
	for g: Dictionary in gens:
		var enum_name := String(g.get("unit_enum", ""))
		var four := [float(g.get("str", 0.0)), float(g.get("sta", 0.0)),
			float(g.get("int", 0.0)), float(g.get("agi", 0.0))]
		var stats := UnitStats.compute(enum_name, four[0], four[1], four[2], four[3])
		if stats.is_empty():
			stats = _fallback_stats()
		stats = UnitStats.apply_difficulty(stats, difficulty)
		out.append({
			"unit_id": enum_name,
			"name": _unit_name(enum_name),
			"class_type": _class_type_int(String(g.get("class_type", ""))),
			"four": four,
			"stats": stats,
			"level": 1,
		})
	return out


func party_capacity() -> int:
	return Party.capacity(SaveSystem.data)


func ally_units() -> Array:
	var available := Party.members(SaveSystem.data)
	var specs: Array = []
	for key in Party.order(SaveSystem.data, available).slice(0, party_capacity()):
		specs.append(available[key])
	if specs.is_empty():
		specs.append({"unit_id": "archer", "level": 1, "tier": 1})
	return _materialize_roster(specs)


## 训练场演示队（保留旧 demo 编成：战士 + 双弓 + 法 + 牧，玩家侧 +50% 物攻 / +30% 生命）。
func _training_roster() -> Array:
	var four := [20.0, 20.0, 10.0, 15.0]
	var atk_hp := [{"target": "p_atk", "amount": 0.5}, {"target": "max_hp", "amount": 0.3}]
	var mage_hp := [{"target": "m_atk", "amount": 0.5}, {"target": "max_hp", "amount": 0.3}]
	var hp := [{"target": "max_hp", "amount": 0.3}]
	var out: Array = []
	for spec in [
		{"unit_id": "warrior", "class_type": 1, "bonus": atk_hp},
		{"unit_id": "archer", "class_type": 3, "bonus": atk_hp},
		{"unit_id": "archer", "class_type": 3, "bonus": atk_hp},
		{"unit_id": "magician", "class_type": 4, "bonus": mage_hp},
		{"unit_id": "cleric", "class_type": 4, "bonus": hp},
	]:
		var uid := String(spec["unit_id"])
		var stats := UnitStats.compute(uid, four[0], four[1], four[2], four[3])
		if stats.is_empty():
			stats = _fallback_stats()
		stats = UnitStats.apply_bonuses(stats, spec["bonus"])
		out.append({
			"unit_id": uid,
			"name": _unit_name(uid),
			"class_type": int(spec["class_type"]),
			"four": four,
			"stats": stats,
			"level": 1,
		})
	return out


func _ally_attributes(unit: Dictionary, class_id: int, level: int) -> Array:
	var saved = unit.get("stats")
	if saved is Dictionary:
		if saved.has_all(["strength", "stamina", "intelligence", "agility"]):
			return [float(saved.strength), float(saved.stamina), float(saved.intelligence), float(saved.agility)]
		if saved.has_all(["str", "sta", "int", "agi"]):
			return [float(saved.str), float(saved.sta), float(saved.int), float(saved.agi)]
	if class_id < 0:
		return [20.0, 20.0, 10.0, 15.0]
	var random := RandomNumberGenerator.new()
	random.seed = class_id + 1
	var generated := UnitGenerator.get_stats_by_level(class_id, level, 0, random)
	return [float(generated.str), float(generated.sta), float(generated.int), float(generated.agi)]


## 招募编队（recruitment_roster）：条目由 RecruitmentSystem.recruit 写入，带 class_id/tier/level 与
## four-dim stats（get_stats_by_level 的结果）→ 直接拼进战斗，不再退回演示占位。
func _materialize_roster(roster: Array) -> Array:
	var out: Array = []
	for item in roster:
		if not (item is Dictionary):
			continue
		var u: Dictionary = item
		var uid := String(u.get("unit_id", ""))
		if uid.is_empty():
			continue
		var level: int = maxi(1, int(u.get("level", 1)))
		var cid := int(u.get("class_id", -1))
		if cid < 0:
			cid = _class_id_of(String(u.get("base_class", uid)))
		var four := _ally_attributes(u, cid, level)
		var hero_id := ""
		var uniq = u.get("unique")
		if uniq is Dictionary:
			hero_id = String((uniq as Dictionary).get("unit_id", ""))
		var entry := _ally_entry(String(u.get("base_class", uid)), cid, four, level, int(u.get("tier", 1)), hero_id)
		entry.unit_id = uid
		entry.base_class = String(u.get("base_class", uid))
		entry.name = member_name(u)
		entry.stats = Skills.apply(entry.stats, entry.class_type, SaveSystem.data.get("classadv", {}))
		out.append(entry)
		if out.size() >= MAX_FORMATION:
			break
	return out


func _ally_entry(unit_id: String, class_id: int, four: Array, level: int, tier: int, hero_id: String = "") -> Dictionary:
	var stats := UnitStats.compute(unit_id, four[0], four[1], four[2], four[3])
	if stats.is_empty():
		stats = _fallback_stats()
	var class_type := 1
	if class_id >= 0:
		class_type = _class_type_int(String(UnitGenerator.class_type_of(class_id)))
		if class_type < 0:
			class_type = 1
	return {
		"unit_id": unit_id,
		"name": _unit_name(unit_id),
		"class_id": class_id,
		"class_type": class_type,
		"four": four,
		"stats": stats,
		"hero_id": hero_id,
		"level": maxi(1, level),
		"tier": maxi(1, tier),
	}


func _class_id_of(unit_id: String) -> int:
	var unit: Dictionary = (_json(DATA_UNITS) as Dictionary).get(unit_id, {})
	var enum_name := String(unit.get("enum", ""))
	if enum_name.is_empty():
		enum_name = unit_id.capitalize()
	var names: Array = UnitGenerator.data().get("unit_enum", {}).get("names", [])
	return names.find(enum_name)


func _class_type_int(class_type: String) -> int:
	return CLASS_TYPE_KEYS.find(class_type)


func _unit_name(unit_id: String) -> String:
	var key := unit_id.to_lower()
	var unit: Dictionary = _json(DATA_UNITS).get(key, {})
	var translated := String(unit.get("displayName_zh", unit.get("name_zh", "")))
	if not translated.is_empty() and translated != "TODO":
		return translated
	var name_zh := ClassAdv.node_name(key, true, ContentDB.get_dlc())
	return name_zh if not name_zh.is_empty() and name_zh != key and name_zh != "TODO" else _spaced_pascal(unit_id)


func member_name(member: Dictionary) -> String:
	var unique = member.get("unique")
	if unique is Dictionary:
		var title := String(unique.get("display_zh", unique.get("display", "")))
		if not title.is_empty():
			return title
	return _unit_name(String(member.get("unit_id", "archer")))


## CamelCase/PascalCase → 带空格显示名（AdminGuy → Admin Guy，用于无 units.json 条目的敌军）
func _spaced_pascal(text: String) -> String:
	var out := ""
	for i in text.length():
		var c := text[i]
		if i > 0 and c >= "A" and c <= "Z" and text[i - 1] != " ":
			out += " "
		out += c
	return out


static func _fallback_stats() -> Dictionary:
	return {
		"max_hp": 20.0, "p_atk": 10.0, "p_def": 4.0, "m_atk": 0.0, "m_def": 2.0,
		"range": 0.0, "move_speed": 138.0, "knockback_power": 180.0,
		"knockback_reduction": 0.0, "crit_rate": 10.0, "crit_dmg": 1.5, "atk_speed": 5.0,
	}


# ══════════════════════════════════════════════════════════
# 战斗结果回写（A1）
# ══════════════════════════════════════════════════════════

## 战斗结束唯一入口：按上下文来源结算 + 写存档。
## 返回摘要 {source, win, label, difficulty, difficulty_name, rewards{gold,kurestal,rep_points},
##           note, detail, meta}，并保存在 last_battle_result。
func apply_battle_result(win: bool) -> Dictionary:
	var ctx: Dictionary = battle_context.duplicate(true)
	if ctx.is_empty():
		ctx = build_battle_context("training", {})
	var src := String(ctx.get("source", "training"))
	var summary := {
		"source": src,
		"win": win,
		"label": String(ctx.get("label", "")),
		"detail": String(ctx.get("detail", "")),
		"difficulty": int(ctx.get("difficulty", difficulty_index())),
		"difficulty_name": difficulty_name(int(ctx.get("difficulty", difficulty_index()))),
		"rewards": {"gold": 0, "kurestal": 0, "rep_points": 0},
		"note": "",
		"meta": (ctx.get("meta", {}) as Dictionary).duplicate(true),
		"enemy_plan": (ctx.get("enemy_plan", {}) as Dictionary).duplicate(true),
	}
	var patch: Dictionary
	match src:
		"quest":
			patch = _writeback_quest(win)
		"siege":
			patch = _writeback_siege(win)
		"defense":
			patch = SiegeSystem.resolve_defense(SaveSystem.data, _json(DATA_SIEGE), String(summary.meta.get("pid", "")), win)
		"league":
			patch = _writeback_league(win)
		"dungeon":
			patch = _writeback_dungeon(win)
		"battlethon":
			patch = _writeback_battlethon(win)
		"climax":
			patch = _writeback_climax(win)
		_:
			patch = _writeback_training(win)
	for key in ["gold", "kurestal", "rep_points"]:
		if patch.has(key):
			summary["rewards"][key] = int(patch[key])
	if patch.has("note"):
		summary["note"] = String(patch["note"])
	# 难度随存档落盘（A2「结束时写入」）
	SaveSystem.data["difficulty"] = int(summary["difficulty"])
	SaveSystem.save_game()
	last_battle_result = summary
	battle_context = {}
	return summary


func _writeback_quest(win: bool) -> Dictionary:
	var meta: Dictionary = battle_context.get("meta", {})
	var qid := String(meta.get("qid", ""))
	var data := _json(DATA_QUESTS)
	if qid.is_empty() or data.is_empty():
		return {"note": "未找到委托资料，无法结算。"}
	var effects := preload("res://scripts/systems/day_loop_system.gd").facility_effects(SaveSystem.data)
	var result := QuestSystem.resolve_quest(_quest_state(false), qid, data, win, QuestSystem.REMAKE_THRESHOLDS, effects)
	if not result.ok:
		return {"note": "任务结算失败，委托不存在、未到期或已结算。"}
	SaveSystem.data["quests"] = QuestSystem.to_save(result.state)
	if not win:
		return {"note": "委托失败，未获得奖励。"}
	var reward: Dictionary = result.reward
	_grant(int(reward.gold), int(reward.kurestal))
	var faction := String(QuestSystem.get_quest(data, qid).quest_type)
	ContentDB.record_quest_tension(null, faction, true)
	var progress := QuestSystem.sync_achievements(SaveSystem.data, result.state, data.quests,
		_json("res://data/achievements.json"), ContentDB.get_dlc(), faction)
	var note := "委托完成"
	if result.tier_up:
		note += "　声望提升至%s" % QuestSystem.TIER_NAMES[int(result.reputation.tier)]
	if not progress.unlocked.is_empty():
		note += "　成就解锁：%s" % "、".join(progress.names)
	reward["note"] = note
	return reward


func _writeback_siege(win: bool) -> Dictionary:
	var meta: Dictionary = battle_context.get("meta", {})
	var pid := String(meta.get("pid", ""))
	var data := _json(DATA_SIEGE)
	if pid.is_empty() or data.is_empty():
		return {"note": "未找到领地资料，无法结算。"}
	if EGS.location_liberated(SaveSystem.data, pid):
		return {"note": "领地已解放，无需重复结算。"}
	var points: Dictionary = SaveSystem.data.get("siege_points", {})
	var st: Dictionary = points.get(pid, SiegeSystem.new_point_state())
	var day := int(SaveSystem.data.get("day", 1))
	var effects := preload("res://scripts/systems/day_loop_system.gd").facility_effects(SaveSystem.data)
	var r := SiegeSystem.resolve_siege(pid, st, data, win, day, effects.siege_loot_multiplier)
	if not bool(r.get("ok", false)):
		return {"note": "围城尚未到期或已结算。"}
	points[pid] = r["state"]
	SaveSystem.data["siege_points"] = points
	if not r.captured:
		return {"note": "围攻失败，未获得战利品，可重新围攻。"}
	EGS.mark_location_liberated(SaveSystem.data, pid, "siege")
	var location: Dictionary = _json(DATA_LOCATIONS).get(pid, {})
	var tension := ContentDB.record_territory_tension(null, String(location.get("bloc", "")))
	var gold := int(r.reward.get("gold", 0))
	var crystals := int(r.reward.get("kurestal", 0))
	_grant(gold, crystals)
	var title := String(ContentDB.get_locations_override().get(pid, {}).get("display_name_zh", location.get("name_zh", location.get("name", pid))))
	var note := "攻占%s，战利品 +%d 金 / +%d 晶，下月起收取领地收益。" % [title, gold, crystals]
	if tension.ok:
		note += "　张力 %+d" % int(tension.applied)
	var territory := EGS.territory_summary(SaveSystem.data, data.siege_points.size(), data.siege_points.keys())
	note += SiegeSystem.capture_achievements(SaveSystem.data, territory)
	return {"gold": gold, "kurestal": crystals, "note": note}


func _writeback_league(win: bool) -> Dictionary:
	const RecruitmentSystem := preload("res://scripts/systems/recruitment_system.gd")
	var data := _json(DATA_LEAGUE)
	if data.is_empty():
		return {"note": "未找到联赛资料，无法结算。"}
	var st := _league_state(data)
	var meta: Dictionary = battle_context.get("meta", {})
	if meta.get("league_id", st.league_id) != st.league_id or int(meta.get("match_no", st.current_match + 1)) != st.current_match + 1:
		return {"note": "联赛结算失败：场次不符"}
	var r := LeagueSystem.resolve_match(st, win, data)
	if not bool(r.get("ok", false)):
		return {"note": "联赛结算失败：赛日未到" if r.reason == "match_not_due" else "联赛结算失败：本季已结束"}
	SaveSystem.data["league"] = r["state"]
	if win and ContentDB.is_dlc_enabled():
		RecruitmentSystem.record_league_wins(SaveSystem.data, ContentDB.get_dlc())
		if st.league_id == "king":
			LeagueSystem.record_elector_wins(r.state, SaveSystem.data, ContentDB.get_dlc(), _json("res://data/achievements.json"))
	var reward: Dictionary = r.get("reward", {})
	var gold := int(reward.get("gold", 0))
	var kure := int(reward.get("kurestal", 0))
	_grant(gold, kure)
	return {
		"gold": gold, "kurestal": kure,
		"note": "联赛第 %d 场%s" % [int(r.get("match_no", 0)), "胜利" if win else "失败"],
	}


func _dungeon_title(dungeon_id: String, data: Dictionary) -> String:
	var title := DungeonSystem.text(DungeonSystem.info_of(data, dungeon_id), "title")
	var climax: Dictionary = ContentDB.get_dlc().get("endgame_climax", {})
	if dungeon_id == climax.get("final_dungeon_id"):
		return climax.get("final_dungeon_name_zh", title)
	return title


func _writeback_dungeon(win: bool) -> Dictionary:
	var meta: Dictionary = battle_context.get("meta", {})
	var did := String(meta.get("dungeon_id", ""))
	var data := _json(DATA_DUNGEON)
	if did.is_empty() or data.is_empty():
		return {"note": "未找到地下城资料，无法结算。"}
	var st := DungeonSystem.from_save(SaveSystem.data.get("dungeon", null), data)
	var r := DungeonSystem.resolve_room(st, did, win, data)
	if not bool(r.get("ok", false)):
		return {"note": "本层尚未解锁或已通关，进度未改变。"}
	SaveSystem.data["dungeon"] = DungeonSystem.to_save(r["state"], data)
	# 原版唯一落账：BattleManager.SetPlayerExploreDungeon → PlayerPrefs.SetInt
	SaveSystem.data["PlayerExploreDungeon"] = 1 if win else 0
	var note := "房间进度 %d / %d" % [int(r.get("progress", 0)), int(r.get("room_number", 0))]
	if bool(r.get("just_completed", false)):
		note = "已通关「%s」，全部 %d 间房间已探索。" % [_dungeon_title(did, data), int(r.room_number)]
	return {"note": note}


## 加冕决战结算（DLC）：胜利写 climax_won（league.gd 回场消费并触发 M8/终局）；败北不改状态可重打。
func _writeback_climax(win: bool) -> Dictionary:
	var meta: Dictionary = battle_context.get("meta", {})
	if not win:
		return {"note": "加冕决战失利——可再次挑战"}
	SaveSystem.data["climax_won"] = true
	var climax: Dictionary = (SaveSystem.data.get("climax", {}) as Dictionary).duplicate(true)
	climax["won"] = true
	climax["boss"] = String(meta.get("climax_boss", climax.get("boss", "")))
	SaveSystem.data["climax"] = climax
	return {
		"gold": 0,
		"kurestal": 0,
		"rep_points": 0,
		"note": "加冕决战胜利——大选帝侯已加冕",
	}


func _writeback_battlethon(win: bool) -> Dictionary:
	var data := _json(DATA_BATTLETHON)
	if data.is_empty():
		return {"note": "未找到竞技场资料，无法结算。"}
	var st := BattlethonSystem.from_save(SaveSystem.data.get("battlethon", null), data)
	var r := BattlethonSystem.resolve_battle(st, win, data)
	if not bool(r.get("ok", false)):
		return {"note": "本轮挑战已结束，请重新入场。"}
	SaveSystem.data["battlethon"] = BattlethonSystem.to_save(r["state"])
	if win:
		return {"note": "第 %d 场胜利，获得 %d 金和 %d 水晶，请回竞技场领取。" % [
			int(r.get("streak", 0)), int((r.get("reward", {}) as Dictionary).get("gold", 0)),
			int((r.get("reward", {}) as Dictionary).get("kurestal", 0))]}
	return {"note": "失败：连胜清零（已赢取的奖励仍可领取）"}


func _writeback_training(win: bool) -> Dictionary:
	var today := int(SaveSystem.data.get("day", 1))
	if int(SaveSystem.data.get("sparring_day", -1)) == today:
		return {"gold": 0, "note": "今日切磋奖励已领取"}
	SaveSystem.data.sparring_day = today
	var gold := 50 if win else 10
	_grant(gold, 0)
	return {"gold": gold, "note": "今日首次切磋"}


func _grant(gold: int, kure: int) -> void:
	if gold != 0:
		SaveSystem.data["gold"] = int(SaveSystem.data.get("gold", 0)) + gold
	if kure != 0:
		SaveSystem.data["kurestal"] = int(SaveSystem.data.get("kurestal", 0)) + kure


# ── 各系统存档状态重建（与对应场景的 _load_state 同源同规则）──────────

func _quest_state(migrate: bool = true) -> Dictionary:
	var saved = SaveSystem.data.get("quests", {})
	var data := _json(DATA_QUESTS)
	var state := QuestSystem.from_save(saved, data)
	if migrate and saved is Dictionary and not saved.is_empty():
		var progress := QuestSystem.sync_achievements(SaveSystem.data, state, data.get("quests", {}),
			_json("res://data/achievements.json"), ContentDB.get_dlc())
		var reputation = saved.get("reputation", {})
		var changed := false
		for faction: String in state.reputation:
			if reputation is Dictionary and reputation.get(faction) is Dictionary:
				var tier := int(state.reputation[faction].tier)
				if int(reputation[faction].get("tier", -1)) != tier:
					reputation[faction]["tier"] = tier
					changed = true
		if changed or progress.changed:
			SaveSystem.save_game()
	return state


func _siege_points(data: Dictionary) -> Dictionary:
	var saved = SaveSystem.data.get("siege_points", null)
	var out := {}
	for pid: String in (data.get("siege_points", {}) as Dictionary).keys():
		var st := SiegeSystem.new_point_state()
		if saved is Dictionary and (saved as Dictionary).has(pid):
			var s: Dictionary = saved[pid]
			st["state"] = String(s.get("state", "UNAVAILABLE"))
			st["siege_started_day"] = int(s.get("siege_started_day", -1))
			st["siege_end_day"] = int(s.get("siege_end_day", -1))
			st["captured"] = bool(s.get("captured", false))
		out[pid] = st
	return out


func _league_state(data: Dictionary) -> Dictionary:
	return LeagueSystem.from_save(SaveSystem.data.get("league"), data)


# ── 数据装载 ──────────────────────────────────────────────

func _json(path: String) -> Dictionary:
	if _json_cache.has(path):
		return _json_cache[path]
	var d := {}
	if FileAccess.file_exists(path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			d = parsed
	else:
		push_warning("[GameState] 数据文件缺失: %s" % path)
	_json_cache[path] = d
	return d
