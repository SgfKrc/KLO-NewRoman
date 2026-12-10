extends SceneTree

const BattleSystem := preload("res://scripts/systems/battle_system.gd")
const EV := preload("res://scripts/systems/battle_event.gd")
## battle.gd 依赖 GameState autoload；用惰性 load，脚本层编译失败时仍能跑纯逻辑用例。
const BATTLE_SCENE_PATH := "res://scripts/scenes/battle.gd"
## 战斗细化 headless 测试（loopHold / RoyalGuard 装配 / 表现层动画选择）：
##   godot --headless --path <project> --script res://tests/test_battle_polish.gd
##
## 覆盖（依据 docs/battle-skills.md §1.4/§1.5 与 docs/battle-polish.md）：
##   loopHold state 7：Id 自动判定、0.1s Invoke、≥160 循环出手、[150,160) 回 moving、
##                     <150 attack 流程、<70 接触协程（>150 复位）、近战接触互击
##   RoyalGuard 回血：max(0,(P_Atk−对手P_Def)×0.3) / 0.5s（GetRegenHpValueForObsKnight 0x75F16C）
##   场景装配：battle.gd 按 unit_id 装配 RoyalGuard/Dragoon/King，并按单位取 SpriteFrames、
##             选 loopHold 循环动画（缺则 idle）
##
## 失败用 _ok 计数并以 exit=1 退出（不依赖 assert 的调试开关）。

const DT := 1.0 / 60.0

var _checks := 0
var _failed := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	_test_loop_hold_ids()
	_test_loop_hold_invoke()
	_test_loop_hold_attack_cadence()
	_test_loop_hold_approach_band()
	_test_loop_hold_close_attack()
	_test_loop_hold_contact_gate()
	_test_loop_hold_melee()
	_test_royalguard_regen()
	_test_royalguard_regen_zero()
	_test_scene_make_unit()
	_test_scene_loop_hold_anim()
	_test_scene_frames_for()
	await _test_scene_royalguard_battle()
	if _failed > 0:
		print("[TEST] battle_polish FAIL (%d/%d)" % [_failed, _checks])
		quit(1)
		return
	print("[TEST] battle_polish ALL PASS (%d checks)" % _checks)
	quit()


# ── 工具 ──────────────────────────────────────────────────

func _ok(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failed += 1
		print("[TEST] FAIL: %s" % msg)


func _collect(eng, seconds: float) -> Array:
	var evs: Array = []
	var t := 0.0
	while t < seconds:
		evs.append_array(eng.step(DT))
		t += DT
	return evs


func _of(evs: Array, type: String) -> Array:
	var out: Array = []
	for e in evs:
		if String(e["type"]) == type:
			out.append(e)
	return out


func _scene_script():
	var script = load(BATTLE_SCENE_PATH)
	if script == null:
		_ok(false, "battle.gd 加载失败（依赖 GameState autoload 未编译）")
	return script


func _dummy(id: String, x: float, extra: Dictionary = {}) -> Dictionary:
	var u := {"id": id, "hp": 1000.0, "max_hp": 1000.0, "atk": 1.0, "def": 5.0,
		"range": 0.0, "x": x, "move_speed": 0.0}
	for k in extra:
		u[k] = extra[k]
	return u


## 远程 loopHold 单位：射程 600、攻速 90（holdTime 1.503s）、原地不动。
func _holder(extra: Dictionary = {}) -> Dictionary:
	var u := {"id": "k", "hp": 500.0, "max_hp": 500.0, "atk": 20.0, "def": 5.0,
		"range": 600.0, "atk_speed": 90.0, "x": 0.0, "move_speed": 0.0, "loop_hold": true}
	for k in extra:
		u[k] = extra[k]
	return u


# ── loopHold（state 7）─────────────────────────────────────

## Id 自动判定：位图 {38,58,63} ∪ 文档 {38,62,63}；显式 loop_hold 覆盖优先。
func _test_loop_hold_ids() -> void:
	var eng = BattleSystem.create(
		[_dummy("a", 0.0, {"enum_id": 38}), _dummy("b", 0.0, {"enum_id": 58}),
			_dummy("c", 0.0, {"enum_id": 62}), _dummy("d", 0.0, {"enum_id": 63}),
			_dummy("e", 0.0, {"enum_id": 10}), _dummy("f", 0.0, {"loop_hold": true}),
			_dummy("g", 0.0, {"enum_id": 38, "loop_hold": false})],
		[_dummy("z", 500.0)], 1)
	for uid in ["a", "b", "c", "d"]:
		_ok(bool(eng.find_unit(uid)["loop_hold"]), "enum_id %s 应自动启用 loop_hold" % uid)
	_ok(not bool(eng.find_unit("e")["loop_hold"]), "Archer(10) 不应自动启用 loop_hold")
	_ok(bool(eng.find_unit("f")["loop_hold"]), "显式 loop_hold=true 应生效")
	_ok(not bool(eng.find_unit("g")["loop_hold"]), "显式 loop_hold=false 应覆盖 Id 判定")
	print("[TEST] loop_hold_ids ok")


## 每 0.1s 一次 Invoke（循环动作节拍）；dist 400 ≥ 160 时停在 loop_hold。
func _test_loop_hold_invoke() -> void:
	var eng = BattleSystem.create([_holder()], [_dummy("e", 400.0)], 2)
	var evs: Array = _collect(eng, 0.55)
	var loops := _of(evs, EV.LOOP_HOLD)
	_ok(loops.size() >= 4 and loops.size() <= 7,
		"0.55s 内应有 5±1 次 loop_hold Invoke，实际 %d" % loops.size())
	var u := eng.find_unit("k")
	_ok(String(u["state"]) == "loop_hold", "远距应停在 loop_hold，实际 %s" % String(u["state"]))
	_ok(int(u["loop_hold_cycles"]) == loops.size(), "cycle 计数应与事件数一致")
	if loops.size() >= 2:
		var gap := float(loops[1]["t"]) - float(loops[0]["t"])
		_ok(absf(gap - BattleSystem.LOOP_HOLD_INVOKE) < 0.02,
			"Invoke 间隔应≈0.1s，实际 %.3fs" % gap)
	_ok(not bool(loops[0].get("contact", false)), "远距不应产生 contact 事件")
	print("[TEST] loop_hold_invoke ok (n=%d)" % loops.size())


## ≥ changeToAttack(160)：留在循环并按 holdTime 出手（1.503s 首发、间隔≥1.5s）。
func _test_loop_hold_attack_cadence() -> void:
	var eng = BattleSystem.create([_holder()], [_dummy("e", 400.0)], 3)
	var evs: Array = _collect(eng, 4.6)
	var atks := _of(evs, EV.ATTACK)
	_ok(atks.size() >= 2, "loop_hold 远距应持续出手，实际 %d" % atks.size())
	if atks.size() >= 2:
		var first := float(atks[0]["t"])
		var expect := 90.0 * BattleSystem.FRAME_SECONDS
		_ok(first >= expect - 0.05, "首发应等 holdTime≈%.2fs，实际 %.2fs" % [expect, first])
		var gap := float(atks[1]["t"]) - float(atks[0]["t"])
		_ok(gap >= expect - 0.05, "出手间隔应≥%.2fs，实际 %.2fs" % [expect, gap])
	print("[TEST] loop_hold_attack_cadence ok (n=%d)" % atks.size())


## [150,160)：回 moving 逼近，并恢复 P_Atk = basePhyAtk（0x759D2C / 0x75A10C）。
func _test_loop_hold_approach_band() -> void:
	var eng = BattleSystem.create(
		[_holder({"move_speed": 100.0, "knockback_reduction": 1000.0})],
		[_dummy("e", 155.0, {"atk": 0.0, "knockback_power": 0.0})], 4)
	var u := eng.find_unit("k")
	u["atk"] = 99.0  # 模拟被 Blast 缩放过的 P_Atk
	var x0 := float(u["x"])
	_collect(eng, 0.2)
	_ok(float(u["x"]) > x0, "155（[150,160)）应朝敌人移动，x %.1f → %.1f" % [x0, float(u["x"])])
	_ok(is_equal_approx(float(u["atk"]), 20.0), "离开攻击距离应恢复 P_Atk=20，实际 %.1f" % float(u["atk"]))
	print("[TEST] loop_hold_approach_band ok (x=%.1f)" % float(u["x"]))


## < 150：进入 attack 流程（state=attack）；AttackSpeed 为空时用 0.5s 兜底间隔，不逐帧连射。
func _test_loop_hold_close_attack() -> void:
	var eng = BattleSystem.create([_holder({"atk_speed": 0.0})], [_dummy("e", 140.0)], 5)
	var evs: Array = _collect(eng, 1.6)
	var atks := _of(evs, EV.ATTACK)
	_ok(atks.size() >= 2 and atks.size() <= 4,
		"1.6s 内应出手 2–4 次（0.5s 兜底），实际 %d" % atks.size())
	_ok(String(eng.find_unit("k")["state"]) in ["attack", "loop_hold"],
		"近距应进入 attack 流程")
	print("[TEST] loop_hold_close_attack ok (n=%d)" % atks.size())


## < 70：接触协程只触发一次；拉开 >150 后复位，可再次触发。
func _test_loop_hold_contact_gate() -> void:
	var eng = BattleSystem.create([_holder({"atk_speed": 0.0})], [_dummy("e", 60.0)], 6)
	var evs: Array = _collect(eng, 1.0)
	var contacts := 0
	for e in _of(evs, EV.LOOP_HOLD):
		if bool(e.get("contact", false)):
			contacts += 1
	_ok(contacts == 1, "<70 接触协程应只触发一次，实际 %d" % contacts)
	# 拉开到 >150（isResetTriggerEnter 复位）再靠近 → 第二次接触
	eng.find_unit("e")["x"] = 400.0
	_collect(eng, 0.1)
	eng.find_unit("e")["x"] = 60.0
	var evs2: Array = _collect(eng, 0.5)
	var contacts2 := 0
	for e in _of(evs2, EV.LOOP_HOLD):
		if bool(e.get("contact", false)):
			contacts2 += 1
	_ok(contacts2 == 1, "离开 >150 后再次接触应重新触发一次，实际 %d" % contacts2)
	print("[TEST] loop_hold_contact_gate ok")


## 近战 loopHold（King 等）：循环节拍 + 接触互击（melee_ready 门控，双方各一次）。
func _test_loop_hold_melee() -> void:
	var king := {"id": "king", "hp": 800.0, "max_hp": 800.0, "atk": 40.0, "def": 10.0,
		"range": 0.0, "x": 0.0, "move_speed": 0.0, "loop_hold": true,
		"knockback_power": 0.0}
	var foe := _dummy("e", 140.0, {"hp": 1000.0, "max_hp": 1000.0, "atk": 5.0,
		"knockback_power": 0.0, "knockback_reduction": 100.0})
	var eng = BattleSystem.create([king], [foe], 7)
	var evs: Array = _collect(eng, 0.45)
	_ok(_of(evs, EV.LOOP_HOLD).size() >= 3, "近战 loopHold 也应有 0.1s 循环节拍")
	_ok(_of(evs, EV.HIT).size() >= 2, "近战 loopHold 接触应双方各结算一次")
	print("[TEST] loop_hold_melee ok (hits=%d)" % _of(evs, EV.HIT).size())


# ── RoyalGuard 回血（GetRegenHpValueForObsKnight 0x75F16C）──

## max(0,(P_Atk−对手P_Def)×0.3)，每 0.5s 一次，封顶 Max_Hp。
func _test_royalguard_regen() -> void:
	var rg := {"id": "rg", "hp": 50.0, "max_hp": 100.0, "atk": 20.0, "def": 10.0,
		"range": 0.0, "x": 0.0, "move_speed": 0.0,
		"regen_atk_pct": 0.3, "regen_interval": 0.5}
	var foe := _dummy("e", 500.0, {"def": 5.0})
	var eng = BattleSystem.create([rg], [foe], 8)
	var evs: Array = _collect(eng, 1.1)
	var regens := _of(evs, EV.REGEN)
	_ok(regens.size() == 2, "1.1s 内应回血 2 次（0.5s 一次），实际 %d" % regens.size())
	if regens.size() >= 1:
		_ok(is_equal_approx(float(regens[0]["amount"]), 4.5),
			"回血量应为 (20−5)×0.3=4.5，实际 %.2f" % float(regens[0]["amount"]))
	_ok(is_equal_approx(float(eng.find_unit("rg")["hp"]), 59.0),
		"两次回血后 HP 应为 59，实际 %.1f" % float(eng.find_unit("rg")["hp"]))
	print("[TEST] royalguard_regen ok (n=%d hp=%.1f)" % [
		regens.size(), float(eng.find_unit("rg")["hp"])])


## (P_Atk−对手P_Def) ≤ 0 时回血量为 0，不产生事件（fRegenHpValue = max(0, …)）。
func _test_royalguard_regen_zero() -> void:
	var rg := {"id": "rg", "hp": 50.0, "max_hp": 100.0, "atk": 3.0, "def": 10.0,
		"range": 0.0, "x": 0.0, "move_speed": 0.0,
		"regen_atk_pct": 0.3, "regen_interval": 0.5}
	var foe := _dummy("e", 500.0, {"def": 10.0})
	var eng = BattleSystem.create([rg], [foe], 9)
	var evs: Array = _collect(eng, 1.1)
	_ok(_of(evs, EV.REGEN).is_empty(), "攻防差 ≤0 时不应产生回血事件")
	_ok(is_equal_approx(float(eng.find_unit("rg")["hp"]), 50.0), "HP 不应变化")
	print("[TEST] royalguard_regen_zero ok")


# ── 场景装配（battle.gd）──────────────────────────────────

## 按 unit_id 装配：RoyalGuard 反伤回血 / Dragoon 百分比回血 / King loopHold；enum_id 走数据表。
func _test_scene_make_unit() -> void:
	var script = _scene_script()
	if script == null:
		return
	var node = script.new()
	var stats := {"max_hp": 120.0, "p_atk": 30.0, "p_def": 20.0, "m_atk": 0.0,
		"range": 0.0, "move_speed": 138.0, "knockback_power": 180.0,
		"knockback_reduction": 40.0, "crit_rate": 10.0, "crit_dmg": 1.5, "atk_speed": 0.0}
	var rg: Dictionary = node._make_unit(
		{"unit_id": "royal_guard", "name": "Royal Guard", "class_type": 0, "stats": stats},
		0, 500.0, "ally_royal_guard_0")
	_ok(int(rg["enum_id"]) == 40, "royal_guard 的 UnitEnum Id 应为 40，实际 %d" % int(rg["enum_id"]))
	_ok(is_equal_approx(float(rg.get("regen_atk_pct", 0.0)), 0.3),
		"RoyalGuard 应装配 regen_atk_pct=0.3")
	_ok(is_equal_approx(float(rg.get("regen_interval", 0.0)), 0.5),
		"RoyalGuard 回血间隔应为 0.5s")
	var dg: Dictionary = node._make_unit(
		{"unit_id": "dragoon", "name": "Dragoon", "class_type": 0, "stats": stats},
		0, 500.0, "ally_dragoon_0")
	_ok(is_equal_approx(float(dg.get("regen_hp_pct", 0.0)), 0.08), "Dragoon 应装配 Max_Hp×0.08")
	_ok(is_equal_approx(float(dg.get("regen_interval", 0.0)), 1.0), "Dragoon 回血间隔应为 1s")
	var king: Dictionary = node._make_unit(
		{"unit_id": "king", "name": "King", "class_type": 0, "stats": stats},
		1, 800.0, "enemy_king_0")
	_ok(bool(king.get("loop_hold", false)), "King 应启用 loopHold")
	_ok(int(king["enum_id"]) == 47, "king 的 UnitEnum Id 应为 47，实际 %d" % int(king["enum_id"]))
	var archer: Dictionary = node._make_unit(
		{"unit_id": "archer", "name": "Archer", "class_type": 3, "stats": stats},
		0, 500.0, "ally_archer_0")
	_ok(not archer.has("regen_atk_pct") and not archer.has("regen_hp_pct"),
		"普通单位不应装配自回血")
	_ok(not bool(archer.get("loop_hold", false)), "普通单位不应启用 loopHold")
	node.free()
	print("[TEST] scene_make_unit ok")


## loopHold 循环动画选择：有 loopHold/ChargeLoop 用之，否则 idle。
func _test_scene_loop_hold_anim() -> void:
	var script = _scene_script()
	if script == null:
		return
	var idle_only := SpriteFrames.new()
	_ok(script.pick_loop_hold_anim(idle_only) == "idle", "无 loopHold 动画应回退 idle")
	idle_only.add_animation("loopHold")
	_ok(script.pick_loop_hold_anim(idle_only) == "loopHold", "有 loopHold 应优先用它")
	var charge := SpriteFrames.new()
	charge.add_animation("ChargeLoop")
	_ok(script.pick_loop_hold_anim(charge) == "ChargeLoop", "次选 ChargeLoop")
	_ok(script.pick_loop_hold_anim(null) == "idle", "空 SpriteFrames 应回退 idle")
	print("[TEST] scene_loop_hold_anim ok")


## 按单位取帧：特殊单位加载自己的 _frames.tres；未知单位回退阵营默认帧。
func _test_scene_frames_for() -> void:
	var script = _scene_script()
	if script == null:
		return
	var node = script.new()
	var king_frames: SpriteFrames = node._frames_for("king", 0)
	_ok(king_frames != null and king_frames.has_animation("idle"),
		"king 应加载 assets/units/king/king_frames.tres")
	var rg_frames: SpriteFrames = node._frames_for("royal_guard", 1)
	_ok(rg_frames != null and rg_frames.has_animation("idle"),
		"royal_guard 应加载 royalguard_frames.tres（目录无下划线）")
	node._ally_frames = node._frames_for("archer", 0)
	var fallback: SpriteFrames = node._frames_for("no_such_unit", 0)
	_ok(fallback == node._ally_frames, "未知单位应回退我方默认帧")
	node.free()
	print("[TEST] scene_frames_for ok")


## 真实场景装配：上下文带 royal_guard 时，引擎单位带反伤回血并按 0.5s 回血。
func _test_scene_royalguard_battle() -> void:
	var gs = root.get_node_or_null("GameState")
	if gs == null or _scene_script() == null:
		_ok(false, "GameState / battle.gd 未就绪")
		return
	var stats := {"max_hp": 200.0, "p_atk": 30.0, "p_def": 20.0, "m_atk": 0.0,
		"range": 0.0, "move_speed": 138.0, "knockback_power": 180.0,
		"knockback_reduction": 1000.0, "crit_rate": 10.0, "crit_dmg": 1.5, "atk_speed": 0.0}
	# 敌人不击退：让 King 稳定停在 loopHold 区间，避免击退把节奏打散（本用例只验表现层装配）
	var enemy_stats := {"max_hp": 5000.0, "p_atk": 1.0, "p_def": 10.0, "m_atk": 0.0,
		"range": 0.0, "move_speed": 0.0, "knockback_power": 0.0,
		"knockback_reduction": 1000.0, "crit_rate": 10.0, "crit_dmg": 1.5, "atk_speed": 0.0}
	gs.battle_context = {
		"source": "training", "label": "polish 装配测试", "detail": "royal_guard + king",
		"difficulty": 0, "seed": 1234, "max_time": 30.0, "return_scene": "",
		"allies": [
			{"unit_id": "royal_guard", "name": "Royal Guard", "class_type": 0,
				"class_id": 40, "stats": stats},
			{"unit_id": "king", "name": "King", "class_type": 0,
				"class_id": 47, "stats": stats},
		],
		"enemies": [{"unit_id": "bandit_warrior", "name": "Bandit Warrior", "class_type": 1,
			"stats": enemy_stats}],
	}
	var inst = load("res://scenes/battle.tscn").instantiate()
	root.add_child(inst)
	await create_timer(0.2).timeout
	var eng = inst._engine
	var u: Dictionary = eng.find_unit("ally_royal_guard_0") if eng != null else {}
	_ok(not u.is_empty(), "场景应装配出 ally_royal_guard_0")
	if not u.is_empty():
		_ok(is_equal_approx(float(u.get("regen_atk_pct", 0.0)), 0.3),
			"场景装配的 RoyalGuard 应带 regen_atk_pct=0.3")
		u["hp"] = 100.0  # 造成可回血的缺口（装配时是满血）
	# King 与敌人拉近到 loopHold 区间（<150），验证场景循环动作事件与动画回退
	if eng != null:
		var foe: Dictionary = eng.find_unit("enemy_bandit_warrior_0")
		var king: Dictionary = eng.find_unit("ally_king_1")
		_ok(not king.is_empty(), "场景应装配出 ally_king_1")
		if not foe.is_empty() and not king.is_empty():
			foe["x"] = float(king["x"]) + 120.0
	await create_timer(1.3).timeout
	if eng != null:
		var regens := 0
		var loops := 0
		for e in eng.all_events:
			if String(e["type"]) == EV.REGEN and String(e["unit"]) == "ally_royal_guard_0":
				regens += 1
			elif String(e["type"]) == EV.LOOP_HOLD and String(e["unit"]) == "ally_king_1":
				loops += 1
		_ok(regens >= 2, "场景内 RoyalGuard 应按 0.5s 回血，实际 %d 次" % regens)
		_ok(float(eng.find_unit("ally_royal_guard_0")["hp"]) > 100.0, "RoyalGuard 应已回血")
		_ok(loops >= 5, "场景内 King 应产生 0.1s loopHold 循环事件，实际 %d 次" % loops)
		var ks = inst._sprites.get("ally_king_1")
		_ok(ks != null and String(ks.animation) == "idle",
			"King 无 loopHold 动画时应播 idle（实际 %s）" % (String(ks.animation) if ks else "null"))
	inst.queue_free()
	await create_timer(0.2).timeout
	gs.battle_context = {}
	print("[TEST] scene_royalguard_battle ok")
