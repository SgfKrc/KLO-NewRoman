extends Node2D
## 半实时战斗场景：逻辑层 BattleSystem.Battle 逐帧推进，表现层按事件流回放。
##
## 数据来源：UnitStats.compute（四维 → base）× 进阶加成 / 难度缩放；
## 战斗语义对齐原版 UnitBattleManager（射程 / 移动 / 攻速 / 击退 / 闪避 / 双击），
## 反汇编依据见 docs/battle-deep.md。
##
## 表现层职责：每帧把权威位置同步到 AnimatedSprite2D（移动/击退即"idle 位移动画"），
## 事件流负责 attack / hit（受击闪烁 + 飘字 + 血条）/ die（死亡动画与淡出）。

const BattleSystem := preload("res://scripts/systems/battle_system.gd")
const BattleEvent := preload("res://scripts/systems/battle_event.gd")
const UI := preload("res://scripts/ui/klo_ui.gd")
const ALLY_FRAMES_PATH := "res://assets/units/archer/archer_frames.tres"
const ENEMY_FRAMES_PATH := "res://assets/units/banditwarrior/banditwarrior_frames.tres"
const BGM := "res://assets/audio/TKL2 - At War!.wav"
const SFX_HIT := "res://assets/audio/Clash1.wav"
const SFX_WIN := "res://assets/audio/BattleWin.wav"
const SFX_LOSE := "res://assets/audio/BattleLose.wav"

# ClassType：Knight0 / Warrior1 / Thief2 / Archer3 / Magician4（il2cpp-spec §3.1）
const CLASS_MAGE := 4
# 原版 ArrowManager 的飞行速度来自 prefab 序列化（静态无法取值）；这里取 900px/s 近似。
const PROJECTILE_SPEED := 900.0
# 原版 arrange：unitDisX = 20；我方 direction=-1、敌方 +1（BattleManager .ctor 0x1046DA0）。
# 场景 5v5 用更大的 90px 间距，避免头顶名牌/血条互相重叠。
const FORMATION_SPACING := 90.0
const ALLY_FORMATION_X := 480.0
const ENEMY_FORMATION_X := 800.0

# 自回血装配（docs/battle-skills.md §1.4；引擎侧公式见 battle_system.gd）
const ROYALGUARD_REGEN_ATK_PCT := 0.3   # GetRegenHpValueForObsKnight 0x75F16C
const ROYALGUARD_REGEN_INTERVAL := 0.5  # RegenHealthObsKnight：WaitForSeconds(0.5)
const DRAGOON_REGEN_PCT := 0.08         # GetRegenHpValueForDragoon 0x75DC1C
const DRAGOON_REGEN_INTERVAL := 1.0     # iRegenFrameRate = 60 帧 @60fps
# loopHold（state 7）可用的循环动画名（原版 anim 名表里没有 loopHold，见 §1.5）；
# 单位 SpriteFrames 里没有这些动画时退回 idle 循环 + 特效。
const LOOP_HOLD_ANIMS := ["loopHold", "loop_hold", "ChargeLoop"]

const BG_COLOR := Color("#291E3B")
const GROUND_COLOR := Color("#1B1428")
const GROUND_Y := 560.0
const END_DELAY := 1.2
const REPORTS := {
	"league": ["看台响起欢呼，这场胜利记入联赛战绩。", "对手赢下这一场。回到联赛，查看下一轮的对阵。"],
	"quest": ["委托顺利完成，雇主送来了报酬。", "队伍未能完成委托，回到任务列表重新部署吧。"],
	"siege": ["城门大开，这片领地已归入你的版图。", "守军挡住了这次进攻。整顿队伍后再来挑战。"],
	"defense": ["队伍守住了领地，防守胜场已记录。", "守军撤回城内，领地和收益仍保留。"],
	"dungeon": ["守卫已败，探险进度已更新。", "队伍撤回了入口。准备妥当后再来挑战。"],
	"battlethon": ["挑战成功！继续连胜能赢得更丰厚的奖励。", "本轮挑战结束，回到竞技场查看成绩。"],
	"climax": ["加冕的钟声响起，七位选帝侯见证了胜利。", "加冕之战尚未结束。回到联赛，重整旗鼓。"],
	"training": ["切磋获胜，回训练场安排下一次练习吧。", "这次切磋落败了。试试调整训练项目。"],
}
const BAR_W := 100.0
const PLATE_W := 112.0
const PLATE_HALF := 56.0
const LABEL_W := 108.0

var _ally_frames: SpriteFrames
var _enemy_frames: SpriteFrames
var _engine
var _sprites: Dictionary = {}      # unit_id -> AnimatedSprite2D
var _shadows: Dictionary = {}      # unit_id -> TextureRect
var _plates: Dictionary = {}       # unit_id -> Panel
var _hp_labels: Dictionary = {}    # unit_id -> Label
var _hp_bars: Dictionary = {}      # unit_id -> {bg: ColorRect, fg: ColorRect, w: float}
var _unit_names: Dictionary = {}   # unit_id -> display name
var _dead: Dictionary = {}         # unit_id -> true
var _projectiles: Dictionary = {}  # projectile_id -> Node2D（飞行中的箭/火球）
var _frames_cache: Dictionary = {} # unit kind -> SpriteFrames（按单位取帧，缺资源回退阵营默认）
var _settled := false
var _ctx: Dictionary = {}          # 战斗上下文（来源/编成/难度/回写字段）

## UnitEnum 数字 Id 表（懒加载）：data/unit_generation.json 的 unit_enum.names 顺序
## 与 dump.cs UnitEnum 完全一致（Knight=0 … King=47、DrakeRed=58、Kuregon=63）。
static var _enum_ids: Dictionary = {}


func _ready() -> void:
	GameState.last_battle_result = {}
	# A1：来源系统经 GameState.goto_battle_with(ctx) 传上下文；为空 = 训练场演示（旧行为）
	_ctx = (GameState.battle_context as Dictionary).duplicate(true)
	if _ctx.is_empty():
		_ctx = GameState.build_battle_context("training", {})
	AudioBus.play_bgm(load(BGM))
	_build_background()
	_build_hud()
	_ally_frames = load(ALLY_FRAMES_PATH)
	_enemy_frames = load(ENEMY_FRAMES_PATH)
	if _ally_frames == null or _enemy_frames == null:
		push_error("[Battle] 无法加载 SpriteFrames（ally/enemy）")
		GameState.goto_menu()
		return
	_start_battle(_ctx)


func _process(delta: float) -> void:
	if _engine == null or _settled:
		return
	var speed := clampi(int(SaveSystem.data.get("settings", {}).get("speed", 1)), 1, 3)
	var events: Array = []
	for step in speed:
		events.append_array(_engine.step(delta))
		if _engine.finished:
			break
	_sync_units()
	for ev in events:
		_handle_event(ev)
	if bool(_engine.finished) and not _settled:
		_settled = true
		_on_battle_end()


# ── 战斗装配 ──────────────────────────────────────────────

## 从「战斗上下文」装配真实战斗：编成/数量/难度全部来自 GameState.build_battle_context，
## 不再固定 5v5。allies/enemies 条目已由 GameState 算好 stats（含难度缩放）。
func _start_battle(ctx: Dictionary) -> void:
	var ally_entries: Array = ctx.get("allies", [])
	var enemy_entries: Array = ctx.get("enemies", [])
	var allies: Array = []
	var enemies: Array = []
	# 我方（左）：起点 480、向左每单位错开 FORMATION_SPACING；敌方（右）：起点 800、向右展开
	for i in ally_entries.size():
		var a: Dictionary = ally_entries[i]
		allies.append(_make_unit(a, 0, ALLY_FORMATION_X - FORMATION_SPACING * float(i),
			"ally_%s_%d" % [String(a.get("unit_id", "u")), i]))
	for i in enemy_entries.size():
		var e: Dictionary = enemy_entries[i]
		enemies.append(_make_unit(e, 1, ENEMY_FORMATION_X + FORMATION_SPACING * float(i),
			"enemy_%s_%d" % [String(e.get("unit_id", "u")), i]))
	for u: Dictionary in allies + enemies:
		_spawn_unit(u)
	_engine = BattleSystem.create(allies, enemies, int(ctx.get("seed", 0)))
	_engine.bounds = Vector2(60.0, 1220.0)  # 战场左右边界（原版由 maxKnockBackLeft/Right 限制）
	# 原版远程有飞行弹道（ArrowManager）；显式启用飞行速度
	_engine.projectile_speed = PROJECTILE_SPEED
	_engine.max_time = float(ctx.get("max_time", 30.0))  # 上下文可覆盖（演示/测试）
	_sync_units()


## 单位字典：上下文条目 → UnitBattleManager 字段（射程/移速/攻速/击退/暴击）+ 技能字段。
func _make_unit(entry: Dictionary, side: int, x: float, unit_id: String) -> Dictionary:
	var stats: Dictionary = entry.get("stats", {})
	var max_hp := float(stats.get("max_hp", 20.0))
	var class_type := int(entry.get("class_type", -1))
	var is_magic := class_type == CLASS_MAGE
	var kind := String(entry.get("base_class", entry.get("unit_id", "")))
	var enum_id := int(entry.get("class_id", -1))
	if enum_id < 0:
		enum_id = enum_id_of(kind)
	var u := {
		"id": unit_id,
		"kind": kind,
		"enum_id": enum_id,
		"name": String(entry.get("name", unit_id)),
		"side": side,
		"hp": max_hp,
		"max_hp": max_hp,
		"atk": float(stats.get("p_atk", 0.0)),
		"def": float(stats.get("p_def", 0.0)),
		"m_def": float(stats.get("m_def", stats.get("p_def", 0.0))),
		"m_atk": float(stats.get("m_atk", 0.0)),
		"is_magic": is_magic,
		"crit_rate": float(stats.get("crit_rate", 10.0)),
		"crit_dmg": float(stats.get("crit_dmg", 1.5)),
		"move_speed": float(stats.get("move_speed", 138.0)),
		"atk_range": float(stats.get("range", 0.0)),
		"atk_speed": float(stats.get("atk_speed", 0.0)),
		"knockback_power": float(stats.get("knockback_power", 180.0)),
		"knockback_reduction": float(stats.get("knockback_reduction", 0.0)),
		"class_type": class_type,
		"x": x,
	}
	for key in ["physical_guard", "magic_guard", "guard", "steady", "pierce", "push", "block"]:
		if stats.has(key):
			u[key] = stats[key]
	if stats.has("dodge"):
		u.dodge_probability = BattleSystem.DEFAULT_DODGE + stats.dodge
	if stats.has("double"):
		u.special_ability = true
		u.double_shot_probability = stats.double
	# 治疗者：Cleric 是唯一治疗职业（原版 Start 0x759088 heelingPower = M_Atk + M_Atk）
	if kind.to_lower() == "cleric":
		u["heal_power"] = maxf(10.0, float(u["m_atk"]) * 2.0)
		u["has_blast"] = false
	# 自回血装配：RoyalGuard（Id 40）反伤回血 / Dragoon（Id 43）Max_Hp×0.08
	match kind.to_lower():
		"royal_guard", "royalguard":
			u["regen_atk_pct"] = ROYALGUARD_REGEN_ATK_PCT
			u["regen_interval"] = ROYALGUARD_REGEN_INTERVAL
		"dragoon":
			u["regen_hp_pct"] = DRAGOON_REGEN_PCT
			u["regen_interval"] = DRAGOON_REGEN_INTERVAL
		"king":
			# King 走 loopHold 循环动作（state 7）。King 的 Id 47 不在反汇编位图 {38,58,63} 内，
			# 这里按"King = loopHold 主角"的文档语义显式打开；无 loopHold 动画时 idle + 特效。
			u["loop_hold"] = true
	return u


## UnitEnum 数字 Id（-1 = 未知）。数据源：data/unit_generation.json → unit_enum.names。
static func enum_id_of(unit_id: String) -> int:
	if _enum_ids.is_empty():
		_load_enum_ids()
	return int(_enum_ids.get(_norm_unit_id(unit_id), -1))


static func _norm_unit_id(unit_id: String) -> String:
	return unit_id.to_lower().replace("_", "").replace(" ", "")


static func _load_enum_ids() -> void:
	var path := "res://data/unit_generation.json"
	if not FileAccess.file_exists(path):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return
	var enum_block = (parsed as Dictionary).get("unit_enum", {})
	if not (enum_block is Dictionary):
		return
	var names: Array = (enum_block as Dictionary).get("names", [])
	for i in names.size():
		_enum_ids[_norm_unit_id(String(names[i]))] = i


func _spawn_unit(u: Dictionary) -> void:
	var uid := String(u["id"])
	_unit_names[uid] = String(u["name"])
	var s := AnimatedSprite2D.new()
	s.sprite_frames = _frames_for(String(u.get("kind", "")), int(u["side"]))
	s.animation = "idle"
	s.play()
	s.position = Vector2(float(u["x"]), GROUND_Y)
	s.flip_h = int(u["side"]) == 1
	add_child(s)
	_sprites[uid] = s
	s.animation_finished.connect(_on_anim_finished.bind(uid))

	# 落地投影（纯视觉，不参与逻辑；放在精灵之前绘制）
	var shadow := UI.ground_shadow(self, float(u["x"]), GROUND_Y + 2.0, 84.0, 18.0)
	shadow.z_index = -2
	_shadows[uid] = shadow

	# 名牌背板 + HP 文本 + 血条
	var plate_top := GROUND_Y - 224.0
	var plate := UI.panel(self, Rect2(float(u["x"]) - PLATE_HALF, plate_top, PLATE_W, 40),
		{"tint": Color(0.12, 0.08, 0.18, 0.72), "margin": 10, "z": 3})
	plate.name = "Plate_%s" % uid
	_plates[uid] = plate

	var l := Label.new()
	l.text = "%s  %d" % [uid_to_name(uid), int(u["hp"])]
	l.position = Vector2(float(u["x"]) - LABEL_W * 0.5, plate_top + 2.0)
	l.size = Vector2(LABEL_W, 22)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Color("#F5F3F5"))
	l.add_theme_color_override("font_outline_color", UI.INK)
	l.add_theme_constant_override("outline_size", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.z_index = 4
	add_child(l)
	_hp_labels[uid] = l

	var bar_bg := ColorRect.new()
	bar_bg.color = Color(0.05, 0.03, 0.08, 0.85)
	bar_bg.position = Vector2(float(u["x"]) - BAR_W * 0.5, plate_top + 25.0)
	bar_bg.size = Vector2(BAR_W, 7)
	bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_bg.z_index = 4
	add_child(bar_bg)
	var bar_fg := ColorRect.new()
	var ally := int(u["side"]) == 0
	bar_fg.color = Color("#63C08A") if ally else Color("#D5615A")
	bar_fg.position = bar_bg.position
	bar_fg.size = Vector2(BAR_W, 7)
	bar_fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_fg.z_index = 5
	add_child(bar_fg)
	_hp_bars[uid] = {"bg": bar_bg, "fg": bar_fg, "w": BAR_W}


func uid_to_name(unit_id: String) -> String:
	return String(_unit_names.get(unit_id, unit_id))


## 按单位取 SpriteFrames：assets/units/<kind>/<kind>_frames.tres（目录名无下划线，
## 如 royal_guard → royalguard）；资源缺失或加载失败时回退阵营默认帧。
func _frames_for(kind: String, side: int) -> SpriteFrames:
	var key := "%s|%d" % [kind.to_lower(), side]
	if _frames_cache.has(key):
		return _frames_cache[key]
	var found: SpriteFrames = null
	var uid := kind.to_lower()
	if not uid.is_empty():
		for variant in [uid, uid.replace("_", "")]:
			var path := "res://assets/units/%s/%s_frames.tres" % [variant, variant]
			if not ResourceLoader.exists(path):
				continue
			found = load(path) as SpriteFrames
			if found != null:
				break
	if found == null:
		found = _ally_frames if side == 0 else _enemy_frames
	_frames_cache[key] = found
	return found


## loopHold 用哪条循环动画：优先 loopHold / ChargeLoop，缺则 idle（表现层再用特效补节奏）。
static func pick_loop_hold_anim(frames: SpriteFrames) -> String:
	if frames == null:
		return "idle"
	for anim in LOOP_HOLD_ANIMS:
		if frames.has_animation(anim):
			return anim
	return "idle"


# ── 事件回放 ──────────────────────────────────────────────

func _handle_event(ev: Dictionary) -> void:
	var type := String(ev.get("type", ""))
	if type == BattleEvent.ATTACK:
		var s := _sprites.get(ev["unit"]) as AnimatedSprite2D
		if s and not _dead.has(ev["unit"]):
			s.play("attack")
	elif type == BattleEvent.SHOOT:
		_on_shoot(ev)
	elif type == BattleEvent.HIT:
		_on_hit(ev)
	elif type == BattleEvent.DODGE:
		_float_text(String(ev["unit"]), "闪避", Color("#7FD8E8"))
	elif type == BattleEvent.KNOCKBACK:
		pass  # 位移由 _sync_units 逐帧同步（原版 knockBack 状态即位移补间）
	elif type == BattleEvent.HEAL:
		_on_heal(ev)
	elif type == BattleEvent.BLAST:
		_on_blast(ev)
	elif type == BattleEvent.REGEN:
		_on_regen(ev)
	elif type == BattleEvent.LOOP_HOLD:
		_on_loop_hold(ev)
	elif type == BattleEvent.DIE:
		_on_die(ev)
	elif type == BattleEvent.END:
		pass


## 弹道发射：箭（物理）或火球（魔法）从射手飞向目标；位置在 _sync_projectiles 逐帧同步。
func _on_shoot(ev: Dictionary) -> void:
	var pid := String(ev.get("projectile", ""))
	var from_x := float(ev.get("from_x", 0.0))
	var node := Node2D.new()
	node.position = Vector2(from_x, GROUND_Y - 150.0)
	node.z_index = 8
	add_child(node)
	var magic := bool(ev.get("magic", false))
	if magic:
		# 火球：橙红核心 + 外圈光晕
		var glow := _circle_poly(22.0, Color(1.0, 0.45, 0.2, 0.22))
		glow.position = Vector2.ZERO
		node.add_child(glow)
		var core := _circle_poly(9.0, Color("#FFC46B"))
		node.add_child(core)
	else:
		# 箭：细长亮线
		var line := Line2D.new()
		var dir := 1.0 if float(ev.get("to_x", from_x)) >= from_x else -1.0
		line.points = PackedVector2Array([Vector2(-14.0 * dir, 0.0), Vector2(6.0 * dir, 0.0)])
		line.width = 3.0
		line.default_color = Color("#F4E3B0")
		node.add_child(line)
	_projectiles[pid] = node


## 每帧把飞行中的弹道位置同步到表现层；引擎里已消失的弹道立即销毁。
func _sync_projectiles() -> void:
	if _engine == null:
		return
	var live: Dictionary = {}
	for p: Dictionary in _engine.projectiles:
		var pid := String(p.get("id", ""))
		live[pid] = true
		var node := _projectiles.get(pid) as Node2D
		if node == null:
			continue
		node.position.x = float(p.get("x", node.position.x))
	for pid in _projectiles.keys():
		if live.has(pid):
			continue
		var node := _projectiles.get(pid) as Node2D
		if node:
			node.queue_free()
		_projectiles.erase(pid)


func _circle_poly(radius: float, color: Color, segments: int = 20) -> Polygon2D:
	var pts := PackedVector2Array()
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a), sin(a)) * radius)
	var poly := Polygon2D.new()
	poly.polygon = pts
	poly.color = color
	return poly


## 治疗：目标绿闪 + 绿色 "+N" 飘字 + 治疗圈 + 绿光柱 + 上升微粒（原版 HealCleric 动作的表现近似）。
func _on_heal(ev: Dictionary) -> void:
	var target := String(ev.get("target", ""))
	var amount := int(round(float(ev.get("amount", 0.0))))
	_float_text(target, "+%d" % amount, Color("#8BE38F"))
	var s := _sprites.get(target) as AnimatedSprite2D
	if s:
		s.modulate = Color(0.7, 1.0, 0.75)
		var tw := create_tween()
		tw.tween_property(s, "modulate", Color(1, 1, 1), 0.35)
	var x := float(ev.get("x", 0.0))
	_spawn_ring(x, Color(0.55, 1.0, 0.6, 0.85), 26.0, 78.0, 0.55)
	_spawn_beam(x, Color(0.5, 1.0, 0.62, 0.34), 64.0, 0.6)
	_spawn_sparks(x, 6, Color(0.62, 1.0, 0.68, 0.9), 54.0, 0.6, Vector2.UP)


## 溅射：Magician 的 Blast 对目标列表全体生效（原版无距离判定）；三层冲击环 + 放射火花。
func _on_blast(ev: Dictionary) -> void:
	var x := float(ev.get("x", 0.0))
	_spawn_ring(x, Color(1.0, 0.62, 0.25, 0.9), 30.0, 300.0, 0.7)
	_spawn_ring(x, Color(1.0, 0.86, 0.46, 0.8), 18.0, 190.0, 0.5)
	_spawn_ring(x, Color(1.0, 0.45, 0.2, 0.45), 60.0, 420.0, 0.9)
	_spawn_sparks(x, 10, Color(1.0, 0.72, 0.3, 0.9), 96.0, 0.5)
	for tid in ev.get("targets", []):
		var s := _sprites.get(String(tid)) as AnimatedSprite2D
		if s:
			s.modulate = Color(1.0, 0.75, 0.5)
			var tw := create_tween()
			tw.tween_property(s, "modulate", Color(1, 1, 1), 0.4)


## 自回血（Dragoon / RoyalGuard）：绿色 "+N" 飘字 + 治疗圈；RoyalGuard 用护盾环（金白）区分。
func _on_regen(ev: Dictionary) -> void:
	var uid := String(ev.get("unit", ""))
	var amount := int(round(float(ev.get("amount", 0.0))))
	_float_text(uid, "+%d" % amount, Color("#9BE8A0"))
	var x := float(ev.get("x", 0.0))
	var kind := _unit_kind(uid)
	if kind in ["royal_guard", "royalguard"]:
		_spawn_ring(x, Color(0.92, 0.88, 1.0, 0.9), 22.0, 78.0, 0.55)
		_spawn_ring(x, Color(1.0, 0.84, 0.5, 0.7), 12.0, 46.0, 0.4)
		_spawn_sparks(x, 4, Color(1.0, 0.9, 0.6, 0.9), 40.0, 0.45)
	else:
		_spawn_ring(x, Color(0.5, 0.95, 0.6, 0.8), 20.0, 60.0, 0.5)
		_spawn_sparks(x, 4, Color(0.6, 1.0, 0.65, 0.8), 44.0, 0.5, Vector2.UP)


## loopHold（state 7）：每 0.1s 一次循环节拍——脚下脉冲环 + 精灵呼吸缩放；
## contact=true（<70 接触协程）时改为更大的冲击环 + "震击"飘字。
func _on_loop_hold(ev: Dictionary) -> void:
	var uid := String(ev.get("unit", ""))
	var x := float(ev.get("x", 0.0))
	if bool(ev.get("contact", false)):
		_spawn_ring(x, Color(1.0, 0.86, 0.42, 0.95), 24.0, 150.0, 0.45)
		_spawn_sparks(x, 6, Color(1.0, 0.8, 0.36, 0.9), 70.0, 0.4)
		_float_text(uid, "震击", Color("#FFD37A"))
		return
	var s := _sprites.get(uid) as AnimatedSprite2D
	if s and not _dead.has(uid):
		var tw := create_tween()
		tw.tween_property(s, "scale", Vector2(1.06, 0.95), 0.05)
		tw.tween_property(s, "scale", Vector2(1, 1), 0.13)
	_spawn_ring(x, Color(1.0, 0.82, 0.35, 0.45), 18.0, 42.0, 0.28)


## 光柱：贴地的竖直渐变面片（Polygon2D 顶点色），淡出后自毁。
func _spawn_beam(x: float, color: Color, half_w: float, dur: float) -> void:
	var beam := Polygon2D.new()
	var top := Color(color.r, color.g, color.b, 0.0)
	beam.polygon = PackedVector2Array([
		Vector2(-half_w, -300.0), Vector2(half_w, -300.0),
		Vector2(half_w, 0.0), Vector2(-half_w, 0.0),
	])
	beam.vertex_colors = PackedColorArray([top, top, color, color])
	beam.position = Vector2(x, GROUND_Y - 150.0)
	beam.z_index = 7
	add_child(beam)
	var tw := create_tween()
	tw.tween_property(beam, "modulate:a", 0.0, dur)
	tw.tween_callback(beam.queue_free)


## 放射火花：从中心向外的短线（Line2D），随机角度，扩散 + 淡出后自毁。
func _spawn_sparks(x: float, count: int, color: Color, radius: float, dur: float,
		bias: Vector2 = Vector2.ZERO) -> void:
	for i in range(count):
		var angle := TAU * float(i) / float(maxi(1, count)) + randf() * 0.5
		var dir := Vector2(cos(angle), sin(angle))
		if bias != Vector2.ZERO:
			dir = (dir + bias * 1.4).normalized()
		var spark := Line2D.new()
		spark.width = 3.0
		spark.default_color = color
		spark.points = PackedVector2Array([Vector2.ZERO, dir * 10.0])
		spark.position = Vector2(x, GROUND_Y - 150.0)
		spark.z_index = 10
		add_child(spark)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(spark, "position", spark.position + dir * radius, dur)
		tw.tween_property(spark, "modulate:a", 0.0, dur)
		tw.chain().tween_callback(spark.queue_free)


## 单位类型（unit_id 原文，如 royal_guard / dragoon）；引擎单位被释放后返回空串。
func _unit_kind(uid: String) -> String:
	if _engine == null:
		return ""
	var u: Dictionary = _engine.find_unit(uid)
	return String(u.get("kind", "")).to_lower() if not u.is_empty() else ""


## 扩散圆环（Line2D 闭合圆），tween 放大并淡出后自毁。
func _spawn_ring(x: float, color: Color, from_r: float, to_r: float, dur: float) -> void:
	var ring := Line2D.new()
	ring.width = 4.0
	ring.default_color = color
	ring.closed = true
	ring.position = Vector2(x, GROUND_Y - 150.0)
	ring.z_index = 9
	var pts := PackedVector2Array()
	for i in range(32):
		var a := TAU * float(i) / 32.0
		pts.append(Vector2(cos(a), sin(a)) * from_r)
	ring.points = pts
	add_child(ring)
	var tw := create_tween()
	tw.set_parallel(true)
	var scale_to := to_r / maxf(1.0, from_r)
	tw.tween_property(ring, "scale", Vector2(scale_to, scale_to * 0.5), dur)
	tw.tween_property(ring, "modulate:a", 0.0, dur)
	tw.chain().tween_callback(ring.queue_free)


func _on_hit(ev: Dictionary) -> void:
	var target := String(ev["target"])
	var s := _sprites.get(target) as AnimatedSprite2D
	AudioBus.play_sfx(load(SFX_HIT), -6.0)
	if bool(ev.get("dodged", false)):
		return
	var dmg := int(round(float(ev["damage"])))
	var txt := "-%d" % dmg
	var color := Color("#FFD37A")
	if bool(ev.get("crit", false)):
		txt = "暴击 -%d" % dmg
		color = Color("#FFB24A")
	_float_text(target, txt, color)
	if s:
		s.modulate = Color(1.0, 0.55, 0.55)
		var tw := create_tween()
		tw.tween_property(s, "modulate", Color(1, 1, 1), 0.18)


func _on_die(ev: Dictionary) -> void:
	var uid := String(ev["unit"])
	_dead[uid] = true
	if _plates.has(uid):
		_plates[uid].hide()
		_hp_labels[uid].hide()
		_hp_bars[uid].bg.hide()
		_hp_bars[uid].fg.hide()
	var s := _sprites.get(uid) as AnimatedSprite2D
	if s:
		s.play("die")
		var tw := create_tween()
		tw.tween_interval(0.9)
		tw.tween_property(s, "modulate:a", 0.0, 0.5)
	_float_text(uid, "KO", Color("#E86A5C"))


func _on_anim_finished(unit_id: String) -> void:
	if _dead.has(unit_id):
		return
	var s := _sprites.get(unit_id) as AnimatedSprite2D
	if s and s.animation == "attack":
		s.play("idle")


func _float_text(unit_id: String, text: String, color: Color) -> void:
	var s := _sprites.get(unit_id) as AnimatedSprite2D
	if s == null:
		return
	var l := Label.new()
	l.text = text
	l.position = s.position + Vector2(-60, -118)
	l.size = Vector2(120, 30)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", UI.INK)
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.z_index = 20
	add_child(l)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 48.0, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.85).set_delay(0.2)
	tw.chain().tween_callback(l.queue_free)


# ── 每帧同步（权威位置 → 表现） ────────────────────────────

func _sync_units() -> void:
	var occupied: Array[Rect2] = []
	if _engine == null:
		return
	for u: Dictionary in _engine.units:
		var uid := String(u["id"])
		var x := float(u["x"])
		var s := _sprites.get(uid) as AnimatedSprite2D
		if s:
			s.position = Vector2(x, GROUND_Y)
			s.flip_h = int(u["side"]) == 1
			_sync_unit_anim(s, u)
		var sh := _shadows.get(uid) as TextureRect
		if sh:
			sh.position.x = x - sh.size.x * 0.5
		if _dead.has(uid):
			continue
		var plate := _plates.get(uid) as Panel
		var position_x := clampf(x, PLATE_HALF + 4, UI.VW - PLATE_HALF - 4)
		var position_y := GROUND_Y - 224.0
		for lane in 6:
			var space := Rect2(position_x - PLATE_HALF, position_y, PLATE_W, 40)
			var free := true
			for taken in occupied:
				if taken.intersects(space.grow(2)):
					free = false
					break
			if free or lane == 5:
				occupied.append(space)
				break
			position_y -= 44.0
		if plate:
			plate.position = Vector2(position_x - PLATE_HALF, position_y)
		var l := _hp_labels.get(uid) as Label
		if l:
			l.position = Vector2(position_x - LABEL_W * 0.5, position_y + 2)
			l.text = "%s  %d" % [uid_to_name(uid), int(ceil(maxf(0.0, float(u["hp"]))))]
		var bar: Dictionary = _hp_bars.get(uid, {})
		if not bar.is_empty():
			var bg := bar["bg"] as ColorRect
			var fg := bar["fg"] as ColorRect
			var w := float(bar["w"])
			bg.position = Vector2(position_x - w * 0.5, position_y + 25)
			fg.position = bg.position
			var ratio := clampf(float(u["hp"]) / maxf(1.0, float(u["max_hp"])), 0.0, 1.0)
			fg.size = Vector2(w * ratio, 7)
	_sync_projectiles()


## 动画状态同步：loopHold 用循环动画（缺则 idle）；离开循环后回到 idle。
func _sync_unit_anim(s: AnimatedSprite2D, u: Dictionary) -> void:
	var uid := String(u["id"])
	if _dead.has(uid):
		return
	var st := String(u["state"])
	if st == "loop_hold":
		var want := pick_loop_hold_anim(s.sprite_frames)
		if s.animation != want:
			s.play(want)
	elif s.animation not in ["idle", "attack"]:
		s.play("idle")


# ── 结算 ──────────────────────────────────────────────────

func _on_battle_end() -> void:
	var result: Dictionary = _engine.result()
	var win := int(result.get("winner", -1)) == 0
	await get_tree().create_timer(END_DELAY).timeout
	# A1：按上下文来源回写（任务/围城/联赛/地下城/Battlethon 各自的 resolve + 存档）
	var summary: Dictionary = GameState.apply_battle_result(win)
	_show_result(win, summary)


func _leave_result() -> void:
	var destination := String(_ctx.get("return_scene", ""))
	if destination.is_empty():
		GameState.goto_hub()
	else:
		GameState.goto_scene(destination)


func _unhandled_input(event: InputEvent) -> void:
	if has_node("ResultBoard") and event.is_action_pressed("ui_cancel"):
		_leave_result()


func _show_result(win: bool, summary: Dictionary) -> void:
	var rewards: Dictionary = summary.get("rewards", {})
	var parts: PackedStringArray = []
	if int(rewards.get("gold", 0)) != 0:
		parts.append("+%d 金" % int(rewards["gold"]))
	if int(rewards.get("kurestal", 0)) != 0:
		parts.append("+%d 水晶" % int(rewards["kurestal"]))
	if int(rewards.get("rep_points", 0)) != 0:
		parts.append("+%d 声望" % int(rewards["rep_points"]))
	if parts.is_empty():
		parts.append("奖励已计入竞技场，可回场领取" if win and summary.get("source") == "battlethon" else "本场无直接奖励")
		if summary.get("source") == "training":
			parts[0] = String(summary.get("note", "今日切磋奖励已领取"))
	var title := "胜利" if win else "失败"
	var color := Color("#E1A557") if win else Color("#D5531C")
	var board := UI.panel(self, Rect2(306, 156, 668, 354), {"z": 30})
	board.name = "ResultBoard"
	board.add_theme_stylebox_override("panel", UI.surface(Color("#211832f7"), color, 18))
	UI.label(board, title, Vector2(24, 24), 620, 45, color, HORIZONTAL_ALIGNMENT_CENTER, 3)
	var source := String(summary.get("source", "training"))
	var lines: Array = REPORTS.get(source, REPORTS.training)
	var report := UI.label(board, lines[0 if win else 1], Vector2(32, 96), 604, 18, UI.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	report.name = "Report"
	report.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UI.divider(board, Vector2(56, 158), 556, color, 0.48)
	var context := UI.label(board, "%s  ·  %s难度" % [summary.get("label", "战斗"), GameState.difficulty_zh(int(summary.get("difficulty", 0)))], Vector2(32, 176), 604, 16, UI.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	context.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UI.label(board, "   ·   ".join(parts), Vector2(32, 214), 604, 21, UI.GOLD_HI, HORIZONTAL_ALIGNMENT_CENTER)
	var done := UI.royal_button(board, "继续", Rect2(204, 274, 260, 52), "primary", 21)
	done.name = "Continue"
	done.pressed.connect(_leave_result)
	done.grab_focus()

	AudioBus.play_sfx(load(SFX_WIN if win else SFX_LOSE))


# ── 场景 ──────────────────────────────────────────────────

## 背景：攻城场景图 → 压暗 → 地面层 → 地平线。
func _build_background() -> void:
	var base := ColorRect.new()
	base.color = BG_COLOR
	base.size = Vector2(1280, 720)
	base.z_index = -30
	add_child(base)

	UI.scene_bg(self, "citysiege_city", {"tint": Color(0.66, 0.58, 0.78), "z": -20})
	UI.dim(self, 0.22, -18)
	UI.stage_lighting(self)

	# 地面层：精灵站立平面，压暗 + 顶部亮线让人物"站得住"
	var ground := ColorRect.new()
	ground.color = Color(GROUND_COLOR.r, GROUND_COLOR.g, GROUND_COLOR.b, 0.82)
	ground.position = Vector2(0, GROUND_Y)
	ground.size = Vector2(1280, 720 - GROUND_Y)
	ground.z_index = -16
	ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ground)

	UI.vgradient(self, Color(0.05, 0.03, 0.09, 0.0), Color(0.05, 0.03, 0.09, 0.75),
		Rect2(0, GROUND_Y - 120, 1280, 120), -15)
	var horizon := ColorRect.new()
	horizon.color = Color(UI.GOLD.r, UI.GOLD.g, UI.GOLD.b, 0.22)
	horizon.position = Vector2(0, GROUND_Y - 2)
	horizon.size = Vector2(1280, 3)
	horizon.z_index = -14
	horizon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(horizon)


## 顶部 HUD 条：双方阵营标注（纯装饰，不参与逻辑）。
func _build_hud() -> void:
	var bar := UI.panel(self, Rect2(0, 0, 1280, 76),
		{"tint": Color(0.10, 0.07, 0.15, 0.86), "margin": 10, "z": 20})
	bar.name = "HudBar"
	var title := UI.label(self, "战斗  ·  BATTLE", Vector2(40, 6), 400.0, 34, UI.GOLD,
		HORIZONTAL_ALIGNMENT_LEFT, 4)
	title.name = "HudTitle"
	title.z_index = 21
	var sub := UI.label(self, "%s · %s难度 · 敌方 %d 人" % [
		String(_ctx.get("label", "战斗")), GameState.difficulty_zh(int(_ctx.get("difficulty", 0))),
		(_ctx.get("enemies", []) as Array).size()],
		Vector2(42, 50), 640.0, 14, Color(0.86, 0.80, 0.94, 0.66), HORIZONTAL_ALIGNMENT_LEFT, 2)
	sub.z_index = 21
	var ally_tag := UI.label(self, "◀ 我方（左）", Vector2(700, 26), 240.0, 18,
		Color(0.62, 0.86, 0.70), HORIZONTAL_ALIGNMENT_RIGHT, 3)
	ally_tag.z_index = 21
	var enemy_tag := UI.label(self, "敌方（右） ▶", Vector2(1000, 26), 240.0, 18,
		Color(0.92, 0.62, 0.56), HORIZONTAL_ALIGNMENT_RIGHT, 3)
	enemy_tag.z_index = 21
