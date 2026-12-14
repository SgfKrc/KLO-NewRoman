class_name BattleSystem
extends RefCounted
## 自动战斗 —— 纯逻辑层（不依赖场景），逐帧推进 + 事件流输出，可单测。
##
## 设计目标：接近原版 UnitBattleManager 的"半实时演出"——
## 单位按移动速度接近最近敌人、进入射程后按攻速间隔出手、命中后按击退公式位移、
## 死亡停止，全过程产出事件流（BattleEvent）供表现层回放。
##
## 原版语义依据（ARM64 反汇编 libil2cpp.so，详见 docs/battle-deep.md、docs/battle-skills.md）：
##   · holdTime = AttackSpeed × 0.0167（帧→秒，常量 0x1048C08 = 0.0167）
##   · 移动：localPosition -= Euler(0, direction × MovingSpeed, 0) × deltaTime
##   · 射程判定：Distance(self, nearest) 与 AtkRange 比较；AtkRange=0 = 近战
##   · 近战接触阈值 iAtkStateRange 默认 150（.ctor 0x7569A8 写入 0x96）
##   · 击退：kb = 攻方 KnockBackPower − 守方 KnockBackReduction + Random.Range(-40,40)，下限 0
##           位移 = ±kb，时长 = kb×0.0045 + (180−kb)×0.002 秒
##   · 闪避：仅 Thief 类（ClassType==2），Random(1,100) < iDodgeProbablity（默认 40，特殊能力 60）
##   · 双击：isSpecialAbilityEna && ClassType∈{3,4}，Random(1,100) < iDoubleShotProbablity（默认 20）
##           第二发在 0.15 秒后出手（Release 0x75B088 写 currentHoldTime=0.15）
##   · 伤害：max(1, 攻方 P_Atk − 守方 P_Def)；暴击 = Random(1,100) < CriticalRate → ×CriticalDmg
##   · 技能（本轮新增，见 docs/battle-skills.md）：
##       Blast   0x75D3E4：对目标列表全体 P_Atk/P_Def × blastPerc（默认 1.2，.ctor 0x75684C）
##                         无直接伤害、无距离判定；isBeingBlast 防重复
##       Heal    0x75CFD4：治疗量 heelingPower（默认 10；Start 对治疗单位设 M_Atk×2）
##                         封顶 Max_Hp；连续 2 次（iHealCount≤1）、总上限 10（iHealCountCap）
##       Regen   0x75DC1C：Dragoon（Id 43）Max_Hp×0.08，每 60 帧回一次
##               0x75F16C：RoyalGuard（Id 41，按 dump.cs UnitEnum 实为 40）(P_Atk−对手P_Def)×0.3，
##               每 0.5s 一次（RegenHealthObsKnight 协程）
##   · loopHold（state 7，0x759C60 / hold 入口 0x759850）：Id∈{38,58,63}（位图解码）与
##               文档所记 {38,62,63} 的单位进入循环动作态；每 0.1s Invoke 自身，
##               ≥ changeToAttack(160) 留在循环并照 holdTime 出手；[150,160) 回 moving；
##               < 150 进 attack 流程；< 70 触发一次接触协程（isResetTriggerEnter 门控）。
##   · 弹道：ArrowManager（TypeDefIndex 3944）有真实飞行时间；Release 0x75CD20
##           AddComponent<ArrowManager> 并设置 direction/id/M_Atk|P_Atk/KnockBackPower；
##           每帧 x += direction×MovingSpeed×dt，出 ±500 边界销毁，命中由 BoxCollider 触发
##           KnockBackPosition。当前工程默认 projectile_speed=0 保持即时结算（兼容旧行为），
##           场景层显式启用弹道。
##   · 阵型：BattleManager.ArrangeUnits（0x4B044C）一维队列，x 初值 105、间距 20
##           （unitPostX = direction×(|prev|+unitDisX)），单位 4/6 有 ±5 微调；
##           原版无单位间避让/碰撞占位。重制按"同侧同 x 时按 spacing 摊开"实现。
##
## 单位 Dictionary 输入字段（旧字段保持兼容）：
##   { id, name, side(0=友,1=敌), hp/max_hp, atk, def, m_atk, crit_rate, crit_dmg,
##     spd 或 move_speed, range 或 atk_range, atk_speed, knockback_power, knockback_reduction,
##     class_type, special_ability, dodge_probability, double_shot_probability, x,
##     is_magic, has_blast, blast_perc, heal_power, heal_interval, heal_targets,
##     heal_total_cap, regen_hp_pct, regen_flat, regen_interval,
##     enum_id（UnitEnum 数字 Id）, loop_hold（bool，缺省按 LOOP_HOLD_IDS 自动判定） }
##
## 输出：
##   Battle.step(dt) -> Array[Dictionary]  本次推进产生的事件（消费后清空）
##   Battle.result() -> { winner, rounds, survivors, length, events, time, finished }
##   BattleSystem.resolve(allies, enemies, seed)  一次性跑完（保留旧 API）

const EV := preload("res://scripts/systems/battle_event.gd")

# ── 反汇编常量（UnitBattleManager / ArrowManager / BattleManager，勿随意改动）──
const FRAME_SECONDS := 0.0167          # 0x1048C08；holdTime = AttackSpeed × 该值
const MELEE_CONTACT := 150.0           # iAtkStateRange 默认值（.ctor 写 0x96）
const DEFAULT_CRIT_RATE := 10.0        # BaseCriticalRate
const DEFAULT_CRIT_DMG := 1.5          # BaseCriticalDmg
const DEFAULT_MOVE_SPEED := 138.0      # BaseMovementSpd
const DEFAULT_KNOCKBACK_POWER := 180.0 # BaseKnockBackPower
const DEFAULT_KNOCKBACK_REDUCTION := 0.0
const DEFAULT_DODGE := 40.0            # .ctor iDodgeProbablity / Base
const DEFAULT_DODGE_SPECIAL := 60.0    # Init：isSpecialAbilityEna → 60
const DEFAULT_DOUBLE_SHOT := 20        # .ctor iDoubleShotProbablity = 0x14
const DOUBLE_SHOT_DELAY := 0.15        # Release：currentHoldTime = 0.15
const KB_RANDOM_RANGE := 40            # Random.Range(-40, 40)
const KB_SLOW_BASE := 180.0            # 公式里的 180（BaseKnockBackPower）
const KB_DURATION_A := 0.0045          # 0x1048C24
const KB_DURATION_B := 0.002           # 0x1046330
const THIEF_CLASS := 2                 # ClassType.Thief
const ARCHER_CLASS := 3                # ClassType.Archer（可双击）
const MAGE_CLASS := 4                  # ClassType.Magician（可双击 / Blast / 魔法伤害）
const MAX_TIME := 60.0                 # 单场战斗上限（超时按剩余 HP 比例判，工程近似）
const MAX_ROUNDS := 60                 # 兼容旧 API：rounds 不再按轮次而是按 hit 分条

# ── 技能常量（反汇编逐条对应，见 docs/battle-skills.md）──
const BLAST_PERC_DEFAULT := 1.2        # .ctor 0x75684C：blastPerc = 1.2
const HEALING_POWER_DEFAULT := 10.0    # .ctor 0x756844：heelingPower = 10
const HEAL_MAX_CHAIN := 2              # Update 0x75A81C：iHealCount > 1 停止治疗
const HEAL_TOTAL_CAP := 10             # .ctor 0x756854：iHealCountCap = 10
const DRAGOON_REGEN_PCT := 0.08        # GetRegenHpValueForDragoon 0x75DC1C：Max_Hp × 0.08
const DRAGOON_REGEN_INTERVAL := 1.0    # .ctor iRegenFrameRate=60 帧 @60fps
const ROYALGUARD_REGEN_ATK_PCT := 0.3  # GetRegenHpValueForObsKnight 0x75F16C
const ROYALGUARD_REGEN_INTERVAL := 0.5 # RegenHealthObsKnight 协程 WaitForSeconds(0.5)
const ARROW_BOUND := 500.0             # ArrowManager.Update：|x| > 500 销毁（0x1046C48）
const FORMATION_SPACING := 20.0        # BattleManager.unitDisX（.ctor 0x1046DA0 第 2 项）

# ── loopHold（state 7，Update 0x759C60；hold 入口 0x759850）──
## 特殊 loopHold 的 Id 位图：0x75985C/0x759C6C 的 `mov x9,#-0x7c00000000000000` +
## `movk x9,#0x40,lsl#32` 解出 0x8400004000000000 → 置位 {38, 58, 63}。
## docs/battle-skills.md §1.5 记作 {38, 62, 63}（62 = BlackWarrior）；两处不一致，
## 这里取并集，避免按文档配置的编成漏触发。单位也可用 loop_hold=true/false 显式覆盖。
const LOOP_HOLD_IDS := [38, 58, 62, 63]
const CHANGE_TO_ATTACK := 160.0        # .ctor 0x7567D4：changeToAttack = 160
const LOOP_HOLD_INVOKE := 0.1          # state 7 每 0.1s Invoke 自身（表现层循环动作节拍）
const LOOP_HOLD_CONTACT := 70.0        # 0x1048C10 = 70：< 70 触发一次接触协程
const LOOP_HOLD_MIN_INTERVAL := 0.5    # AttackSpeed 为空（hold_time=0）时的出手兜底，防逐帧连射


class Battle extends RefCounted:
	## 逐帧战斗引擎。所有单位状态都是 Dictionary，可被测试直接读。
	var units: Array = []
	var events: Array = []
	var all_events: Array = []
	var rng: RandomNumberGenerator
	var time := 0.0
	var finished := false
	var winner := -1
	var max_time := BattleSystem.MAX_TIME
	var melee_contact := BattleSystem.MELEE_CONTACT
	## 战场水平边界（表现层可设置；原版由 maxKnockBackLeft/Right 限制击退落点）
	var bounds := Vector2(-1.0e9, 1.0e9)

	## 弹道：0 = 即时结算（旧行为，默认兼容）；>0 = 原版 ArrowManager 式飞行速度（px/s）
	var projectile_speed := 0.0
	## 弹道飞出该范围即销毁（原版 ArrowManager 的 ±500 边界）
	var projectile_bounds := Vector2(-BattleSystem.ARROW_BOUND, BattleSystem.ARROW_BOUND)
	## 阵型间距：同侧多单位且初始 x 相同时按该间距摊开（原版 unitDisX = 20）
	var formation_spacing := BattleSystem.FORMATION_SPACING
	## 目标选择：nearest（默认，最近敌人）/ lowest_hp（血量比例最低）
	var target_mode := "nearest"
	## 飞行中的弹道（表现层可读；单位 id / target / x 等）
	var projectiles: Array = []

	var _melee_done: Dictionary = {}
	var _next_projectile := 0

	func _init(allies: Array, enemies: Array, seed_value: int = 0) -> void:
		rng = RandomNumberGenerator.new()
		rng.seed = seed_value
		units.append_array(_prepare(allies, 0))
		units.append_array(_prepare(enemies, 1))
		_apply_formation()
		_check_end()

	# ── 公共 API ──

	func step(dt: float) -> Array:
		## 推进 dt 秒（内部按 1/60 子步），返回本步产生的事件。
		if finished or dt <= 0.0:
			return []
		var remaining := dt
		var guard := 0
		while remaining > 0.000001 and not finished and guard < 240:
			guard += 1
			var h := minf(remaining, 1.0 / 60.0)
			_tick(h)
			remaining -= h
		var out := events
		events = []
		return out

	func run_to_end() -> Array:
		var guard := 0
		while not finished and guard < 36000:
			guard += 1
			step(1.0 / 60.0)
		return all_events

	func result() -> Dictionary:
		var rounds: Array = []
		for ev in all_events:
			if String(ev.get("type", "")) != EV.HIT:
				continue
			rounds.append([{
				"attacker": ev["unit"],
				"target": ev["target"],
				"damage": int(round(float(ev["damage"]))),
				"crit": bool(ev["crit"]),
				"dodged": bool(ev.get("dodged", false)),
				"target_hp_now": int(ceil(maxf(0.0, float(ev["hp"])))),
				"target_died": float(ev["hp"]) <= 0.0,
			}])
		return {
			"winner": winner,
			"rounds": rounds,
			"survivors": alive_units(),
			"length": rounds.size(),
			"events": all_events.duplicate(),
			"time": time,
			"finished": finished,
		}

	func alive_units() -> Array:
		var out: Array = []
		for u in units:
			if bool(u["alive"]):
				out.append(u)
		return out

	func find_unit(unit_id: String) -> Dictionary:
		for u in units:
			if String(u["id"]) == unit_id:
				return u
		return {}

	# ── 单位准备 ──

	func _prepare(list: Array, side: int) -> Array:
		var out: Array = []
		for raw in list:
			if not (raw is Dictionary):
				continue
			var u: Dictionary = (raw as Dictionary).duplicate()
			u["side"] = side
			u["max_hp"] = float(u.get("max_hp", u.get("hp", 0.0)))
			u["hp"] = float(u.get("hp", u["max_hp"]))
			u["atk"] = float(u.get("atk", 0.0))
			u["base_atk"] = float(u["atk"])
			u["def"] = float(u.get("def", 0.0))
			u["m_atk"] = float(u.get("m_atk", 0.0))
			u["crit_rate"] = float(u.get("crit_rate", BattleSystem.DEFAULT_CRIT_RATE))
			u["crit_dmg"] = float(u.get("crit_dmg", BattleSystem.DEFAULT_CRIT_DMG))
			u["move_speed"] = float(u.get("move_speed", u.get("spd", BattleSystem.DEFAULT_MOVE_SPEED)))
			u["atk_range"] = float(u.get("atk_range", u.get("range", 0.0)))
			u["atk_speed"] = float(u.get("atk_speed", 0.0))
			u["kb_power"] = float(u.get("knockback_power", BattleSystem.DEFAULT_KNOCKBACK_POWER))
			u["kb_reduction"] = float(u.get("knockback_reduction", BattleSystem.DEFAULT_KNOCKBACK_REDUCTION))
			u["class_type"] = int(u.get("class_type", -1))
			u["special_ability"] = bool(u.get("special_ability", false))
			u["x"] = float(u.get("x", 0.0))
			u["alive"] = float(u["hp"]) > 0.0
			u["state"] = "idle"
			# holdTime = AttackSpeed × 0.0167（反汇编）；近战 atk_speed 为 0 → 0（碰撞驱动）
			u["hold_time"] = float(u["atk_speed"]) * BattleSystem.FRAME_SECONDS
			u["cooldown"] = float(u["hold_time"])
			u["is_ranged"] = float(u["atk_range"]) > 0.0
			u["is_magic"] = bool(u.get("is_magic", int(u["class_type"]) == BattleSystem.MAGE_CLASS))
			u["kb_remaining"] = 0.0
			u["kb_vx"] = 0.0
			u["kb_duration"] = 0.0
			u["double_pending"] = false
			u["double_timer"] = 0.0
			u["double_target"] = ""
			u["melee_ready"] = true
			# 闪避：Thief 类判定；特殊能力单位初始 60（Init 0x759064），上限 = iDodgeProbablityBase
			var dodge := float(u.get("dodge_probability", BattleSystem.DEFAULT_DODGE))
			if bool(u["special_ability"]):
				dodge = float(u.get("dodge_probability", BattleSystem.DEFAULT_DODGE_SPECIAL))
			u["dodge"] = dodge
			u["dodge_base"] = dodge
			u["double_shot_prob"] = int(u.get("double_shot_probability", BattleSystem.DEFAULT_DOUBLE_SHOT))
			# ── 技能字段（默认关闭，显式给值或按职业推断）──
			u["heal_power"] = float(u.get("heal_power", 0.0))
			u["heal_interval"] = float(u.get("heal_interval", 0.0))
			u["heal_targets"] = String(u.get("heal_targets", "ally"))
			u["heal_chain"] = 0
			u["heal_total"] = 0
			u["heal_cap"] = int(u.get("heal_total_cap", BattleSystem.HEAL_TOTAL_CAP))
			u["heal_cd"] = 0.0
			# Blast：Magician（且不是治疗者）默认拥有（Start 0x757614 对 ClassType==4 置 isBlast）
			u["has_blast"] = bool(u.get("has_blast",
				int(u["class_type"]) == BattleSystem.MAGE_CLASS and float(u["heal_power"]) <= 0.0))
			u["blast_perc"] = float(u.get("blast_perc", BattleSystem.BLAST_PERC_DEFAULT))
			u["blast_done"] = false
			u["is_being_blast"] = false
			# 自回血：Dragoon = Max_Hp×0.08/s；RoyalGuard = (P_Atk−对手P_Def)×0.3/0.5s
			u["regen_pct"] = float(u.get("regen_hp_pct", 0.0))
			u["regen_flat"] = float(u.get("regen_flat", 0.0))
			u["regen_atk_pct"] = float(u.get("regen_atk_pct", 0.0))
			u["regen_interval"] = float(u.get("regen_interval", 1.0))
			u["regen_timer"] = float(u["regen_interval"])
			# ── loopHold（state 7）──
			u["enum_id"] = int(u.get("enum_id", u.get("unit_enum_id", -1)))
			if u.has("loop_hold"):
				u["loop_hold"] = bool(u["loop_hold"])
			else:
				u["loop_hold"] = int(u["enum_id"]) in BattleSystem.LOOP_HOLD_IDS
			u["loop_hold_timer"] = 0.0
			u["loop_hold_cycles"] = 0
			u["contact_done"] = false
			out.append(u)
		return out

	## 阵型：同侧多单位且初始 x 相同时按 formation_spacing 摊开（原版 ArrangeUnits 一维队列）。
	func _apply_formation() -> void:
		for side in [0, 1]:
			var arr: Array = []
			for u in units:
				if int(u["side"]) == side:
					arr.append(u)
			if arr.size() < 2:
				continue
			var x0 := float(arr[0]["x"])
			var same := true
			for i in range(1, arr.size()):
				if absf(float(arr[i]["x"]) - x0) > 0.001:
					same = false
					break
			if not same:
				continue
			var dir := -1.0 if side == 0 else 1.0
			for i in range(arr.size()):
				arr[i]["x"] = _clamp_x(x0 + dir * float(i) * formation_spacing)

	# ── 每帧 ──

	func _tick(dt: float) -> void:
		time += dt
		_melee_done.clear()
		for u in units:
			if not bool(u["alive"]):
				continue
			if float(u["kb_remaining"]) > 0.0:
				_advance_knockback(u, dt)
			if float(u["heal_power"]) > 0.0:
				u["heal_cd"] = maxf(0.0, float(u["heal_cd"]) - dt)
			if float(u["regen_pct"]) > 0.0 or float(u["regen_flat"]) > 0.0 \
					or float(u["regen_atk_pct"]) > 0.0:
				_update_regen(u, dt)
		for u in units:
			if not bool(u["alive"]):
				continue
			var target := _pick_target(u)
			if target.is_empty():
				continue
			_decide(u, target, dt)
		for u in units:
			if not bool(u["alive"]):
				continue
			if float(u["double_timer"]) > 0.0:
				u["double_timer"] = maxf(0.0, float(u["double_timer"]) - dt)
				if float(u["double_timer"]) <= 0.0 and bool(u["double_pending"]):
					u["double_pending"] = false
					var tgt := find_unit(String(u["double_target"]))
					if not tgt.is_empty() and bool(tgt["alive"]) and _can_reach(u, tgt):
						_attack_once(u, tgt, true)
		_update_projectiles(dt)
		_check_end()

	func _decide(u: Dictionary, target: Dictionary, dt: float) -> void:
		if float(u["kb_remaining"]) > 0.0:
			return  # 击退中不行动（原版 state=knockBack）
		var dist := absf(float(target["x"]) - float(u["x"]))
		if dist > melee_contact:
			u["melee_ready"] = true  # 离开接触范围后才允许下一次 OnTriggerEnter 式互击
			u["contact_done"] = false  # isResetTriggerEnter 复位（> iAtkStateRange 才重置）
		# state 7 loopHold：命中 hold 区间即进循环动作（原版 hold 入口 0x759850 → state=7）
		if bool(u["loop_hold"]) and _in_loop_hold_range(u, dist):
			_update_loop_hold(u, target, dt, dist)
			return
		if bool(u["is_ranged"]):
			if dist <= float(u["atk_range"]):
				_set_state(u, "hold")
				# 治疗者：出手机会优先给治疗（原版 loopHold 里 Heal 优先，2 连后 Release）
				if _try_heal(u):
					return
				u["cooldown"] = maxf(0.0, float(u["cooldown"]) - dt)
				if float(u["cooldown"]) <= 0.0:
					_attack_once(u, target, false)
					u["cooldown"] = float(u["hold_time"])
			else:
				_move_toward(u, target, dt)
			return
		if dist <= melee_contact:
			# 近战碰撞：原版 OnTriggerEnter 只在"进入接触"时触发一次，双方各结算一次；
			# 因此用 melee_ready 门控，必须拉开距离（> melee_contact）后才能再次互击。
			if not bool(u["melee_ready"]) or not bool(target["melee_ready"]):
				return
			var key := _pair_key(u, target)
			if _melee_done.has(key):
				return
			_melee_done[key] = true
			u["melee_ready"] = false
			target["melee_ready"] = false
			_melee_exchange(u, target)
		else:
			_move_toward(u, target, dt)

	# ── loopHold（state 7）──

	## 是否处于 loopHold 区间：远程 = 进入 AtkRange（原版 hold 态）；近战 = 接触距离。
	func _in_loop_hold_range(u: Dictionary, dist: float) -> bool:
		if bool(u["is_ranged"]):
			return dist <= float(u["atk_range"])
		return dist <= melee_contact

	## loopHold（0x759C60）：每 0.1s Invoke 自身（循环动作节拍），并按距离阈值决定：
	##   ≥ changeToAttack(160) → 留在循环，照 holdTime 出手（hold 里已启动的 WaitFinishHold 协程）；
	##   [150,160) → 0x759D2C 恢复 P_Atk 并回 moving（0x75A10C）；
	##   < 150 → attack 流程（doc §1.5「≤150 置 state=1」）；
	##   < 70 → 接触协程一次（isResetTriggerEnter 门控，>150 复位）。
	## 近战 loopHold 单位（King 等）沿用 melee_ready 门控的接触互击，不另开攻速通道。
	func _update_loop_hold(u: Dictionary, target: Dictionary, dt: float, dist: float) -> void:
		_set_state(u, "loop_hold")
		u["loop_hold_timer"] = float(u["loop_hold_timer"]) - dt
		if float(u["loop_hold_timer"]) <= 0.0:
			u["loop_hold_timer"] = float(u["loop_hold_timer"]) + BattleSystem.LOOP_HOLD_INVOKE
			u["loop_hold_cycles"] = int(u["loop_hold_cycles"]) + 1
			_emit(EV.LOOP_HOLD, {
				"unit": u["id"], "side": u["side"], "x": float(u["x"]),
				"cycle": int(u["loop_hold_cycles"]), "dist": dist,
			})
		# 接触协程：< 70 且本次接触尚未触发过（0x759CC0）
		if dist < BattleSystem.LOOP_HOLD_CONTACT and not bool(u["contact_done"]):
			u["contact_done"] = true
			_emit(EV.LOOP_HOLD, {
				"unit": u["id"], "side": u["side"], "x": float(u["x"]),
				"cycle": int(u["loop_hold_cycles"]), "dist": dist, "contact": true,
			})
		if not bool(u["is_ranged"]):
			if dist <= melee_contact and bool(u["melee_ready"]) and bool(target["melee_ready"]):
				var key := _pair_key(u, target)
				if _melee_done.has(key):
					return
				_melee_done[key] = true
				u["melee_ready"] = false
				target["melee_ready"] = false
				_melee_exchange(u, target)
			return
		if dist >= BattleSystem.CHANGE_TO_ATTACK:
			_loop_hold_attack(u, target, dt)
			return
		if dist >= melee_contact:
			# 0x759D2C：离开攻击距离时恢复 P_Atk = basePhyAtk
			u["atk"] = float(u["base_atk"])
			_move_toward(u, target, dt)
			return
		_set_state(u, "attack")
		_loop_hold_attack(u, target, dt)

	## loopHold 态的出手节奏：治疗优先，其次按 holdTime 出手（AttackSpeed 为空时用兜底间隔）。
	func _loop_hold_attack(u: Dictionary, target: Dictionary, dt: float) -> void:
		if _try_heal(u):
			return
		u["cooldown"] = maxf(0.0, float(u["cooldown"]) - dt)
		if float(u["cooldown"]) > 0.0:
			return
		_attack_once(u, target, false)
		u["cooldown"] = maxf(float(u["hold_time"]), BattleSystem.LOOP_HOLD_MIN_INTERVAL)

	# ── 移动 ──

	func _move_toward(u: Dictionary, target: Dictionary, dt: float) -> void:
		var speed := float(u["move_speed"])
		if speed <= 0.0:
			_set_state(u, "idle")
			return
		var target_x := float(target["x"])
		var x := float(u["x"])
		var dir := 1.0 if target_x > x else -1.0
		if String(u["state"]) != "moving":
			_emit(EV.MOVE, {
				"unit": u["id"], "side": u["side"],
				"from_x": x, "to_x": x, "dir": dir,
			})
		# 被 Blast 波及的攻防缩放会在单位恢复移动时还原攻击力（Update 0x759D2C：P_Atk = basePhyAtk）
		if bool(u["is_being_blast"]):
			u["atk"] = float(u["base_atk"])
		u["x"] = _clamp_x(x + dir * speed * dt)
		_set_state(u, "moving")

	func _can_reach(u: Dictionary, target: Dictionary) -> bool:
		var dist := absf(float(target["x"]) - float(u["x"]))
		if bool(u["is_ranged"]):
			return dist <= float(u["atk_range"])
		return dist <= melee_contact

	# ── 击退 ──

	func _apply_knockback(attacker: Dictionary, target: Dictionary) -> void:
		if _chance(target, "steady"):
			return
		var kb := float(attacker["kb_power"]) - float(target["kb_reduction"])
		if _chance(attacker, "push"):
			kb *= 2.0
		kb += float(rng.randi_range(-BattleSystem.KB_RANDOM_RANGE, BattleSystem.KB_RANDOM_RANGE))
		kb = maxf(0.0, kb)
		if kb <= 0.0:
			return
		var from_x := float(target["x"])
		var dir := 1.0 if from_x >= float(attacker["x"]) else -1.0
		var duration := kb * BattleSystem.KB_DURATION_A + (BattleSystem.KB_SLOW_BASE - kb) * BattleSystem.KB_DURATION_B
		duration = clampf(duration, 0.05, 3.0)
		target["kb_remaining"] = kb
		target["kb_duration"] = duration
		target["kb_vx"] = dir * (kb / duration)
		_set_state(target, "knockback")
		_emit(EV.KNOCKBACK, {
			"unit": target["id"], "side": target["side"],
			"from_x": from_x, "to_x": from_x + dir * kb,
			"amount": kb, "duration": duration,
		})

	func _advance_knockback(u: Dictionary, dt: float) -> void:
		var remain := float(u["kb_remaining"])
		var vx := float(u["kb_vx"])
		var step_len := absf(vx) * dt
		if step_len >= remain:
			u["x"] = _clamp_x(float(u["x"]) + remain * signf(vx))
			u["kb_remaining"] = 0.0
			u["kb_vx"] = 0.0
			if String(u["state"]) == "knockback":
				_set_state(u, "idle")
		else:
			u["x"] = _clamp_x(float(u["x"]) + vx * dt)
			u["kb_remaining"] = remain - step_len

	# ── 攻击 ──

	func _melee_exchange(a: Dictionary, b: Dictionary) -> void:
		_attack_once(a, b, false)
		if bool(b["alive"]):
			_attack_once(b, a, false)

	func _attack_once(attacker: Dictionary, target: Dictionary, is_double: bool) -> void:
		if not bool(attacker["alive"]) or not bool(target["alive"]):
			return
		_set_state(attacker, "attack")
		_emit(EV.ATTACK, {
			"unit": attacker["id"], "target": target["id"],
			"ranged": bool(attacker["is_ranged"]), "double_shot": is_double,
		})
		# 治疗计数在出手时清零（原版 Update 0x75A838：Release 后 iHealCount = 0）
		attacker["heal_chain"] = 0
		# Blast：Magician 的首次出手对目标列表全体施加攻防缩放（原版 Update 0x75A658）
		_maybe_blast(attacker)
		# 原版远程有真实弹道（ArrowManager）：显式启用时延后结算
		if float(projectile_speed) > 0.0 and bool(attacker["is_ranged"]):
			var crit := rng.randi_range(1, 100) < int(attacker["crit_rate"])
			var atk_val := _attack_value(attacker)
			if crit:
				atk_val *= float(attacker["crit_dmg"])
			_spawn_projectile(attacker, target, atk_val, crit, is_double)
			if not is_double and bool(target["alive"]):
				_roll_double_shot(attacker, target)
			return
		var dodged := _roll_dodge(target)
		var crit := false
		var atk_val := _attack_value(attacker)
		if not dodged:
			crit = rng.randi_range(1, 100) < int(attacker["crit_rate"])
		_resolve_hit(attacker, target, atk_val, crit, dodged, -1.0)
		if not is_double and bool(target["alive"]):
			_roll_double_shot(attacker, target)

	## 弹出伤害：即时结算与弹道命中共用。damage_override >= 0 时用它（弹道已含暴击）。
	func _resolve_hit(attacker: Dictionary, target: Dictionary, atk_val: float,
			crit: bool, dodged: bool, damage_override: float) -> void:
		if not bool(attacker["alive"]) or not bool(target["alive"]):
			return
		var damage := 0.0
		if not dodged:
			if damage_override >= 0.0:
				damage = damage_override
			else:
				damage = _hit_damage(attacker, target, atk_val)
				if crit:
					damage *= float(attacker["crit_dmg"])
			target["hp"] = maxf(0.0, float(target["hp"]) - damage)
		if dodged:
			# 闪避：仅 Thief 类（反汇编 KnockBackPosition 里 classType==2 分支）；概率 −10
			target["dodge"] = maxi(1, int(target["dodge"]) - 10)
			_emit(EV.DODGE, {"unit": target["id"], "attacker": attacker["id"]})
		elif int(target["class_type"]) == BattleSystem.THIEF_CLASS:
			target["dodge"] = mini(int(target["dodge_base"]), int(target["dodge"]) + 5)
		_emit(EV.HIT, {
			"unit": attacker["id"], "target": target["id"],
			"damage": damage, "crit": crit, "dodged": dodged,
			"hp": float(target["hp"]), "max_hp": float(target["max_hp"]),
			"x": float(target["x"]), "side": target["side"],
		})
		if float(target["hp"]) <= 0.0:
			target["alive"] = false
			target["state"] = "dead"
			target["kb_remaining"] = 0.0
			target["kb_vx"] = 0.0
			_emit(EV.DIE, {"unit": target["id"], "side": target["side"], "x": float(target["x"])})
			return
		if not dodged:
			_apply_knockback(attacker, target)

	func _chance(unit: Dictionary, key: String) -> bool:
		return unit.has(key) and rng.randi_range(1, 100) <= int(unit[key])

	func _hit_damage(attacker: Dictionary, target: Dictionary, power: float) -> float:
		var magic := bool(attacker.is_magic) and float(attacker.m_atk) > 0.0
		var defense := float(target.get("m_def", target.def)) if magic else float(target.def)
		if _chance(attacker, "pierce"):
			defense = 0.0
		var reduction := float(target.get("guard", 0)) + float(target.get("magic_guard" if magic else "physical_guard", 0))
		var amount := (power - defense) * (1.0 - reduction / 100.0)
		return maxf(1.0, amount * 0.5 if _chance(target, "block") else amount)

	func _roll_dodge(target: Dictionary) -> bool:
		if int(target["class_type"]) != BattleSystem.THIEF_CLASS:
			return false
		return int(target["dodge"]) > 0 and rng.randi_range(1, 100) < int(target["dodge"])

	func _roll_double_shot(attacker: Dictionary, target: Dictionary) -> void:
		if bool(attacker["special_ability"]) \
				and int(attacker["class_type"]) in [BattleSystem.ARCHER_CLASS, BattleSystem.MAGE_CLASS]:
			if rng.randi_range(1, 100) < int(attacker["double_shot_prob"]):
				attacker["double_pending"] = true
				attacker["double_timer"] = BattleSystem.DOUBLE_SHOT_DELAY
				attacker["double_target"] = target["id"]

	func _attack_value(u: Dictionary) -> float:
		if bool(u.get("is_magic", false)) and float(u.get("m_atk", 0.0)) > 0.0:
			return float(u["m_atk"])
		return float(u["atk"])

	# ── 技能：Blast / Heal / Regen ──

	## Blast（0x75D3E4）：对目标列表全体 P_Atk/P_Def × blastPerc，标记 isBeingBlast 防重复。
	## 原版无直接伤害、无距离判定（列表 = Update 缓存的对手列表）。
	func _maybe_blast(attacker: Dictionary) -> void:
		if not bool(attacker.get("has_blast", false)) or bool(attacker["blast_done"]):
			return
		attacker["blast_done"] = true
		var perc := float(attacker["blast_perc"])
		var ids: Array = []
		for u in units:
			if int(u["side"]) == int(attacker["side"]) or not bool(u["alive"]):
				continue
			u["atk"] = float(u["atk"]) * perc
			u["def"] = float(u["def"]) * perc
			u["is_being_blast"] = true
			ids.append(u["id"])
		_emit(EV.BLAST, {
			"unit": attacker["id"], "side": attacker["side"],
			"targets": ids, "perc": perc, "x": float(attacker["x"]),
		})

	## Heal（0x75CFD4）：找血量比例最低且未满的目标，回复 heal_power 并封顶 Max_Hp。
	## 连续 2 次（iHealCount ≤ 1）与总上限 10（iHealCountCap）后停止治疗，转为攻击。
	func _try_heal(u: Dictionary) -> bool:
		if float(u["heal_power"]) <= 0.0:
			return false
		if int(u["heal_chain"]) >= BattleSystem.HEAL_MAX_CHAIN:
			return false
		if int(u["heal_total"]) >= int(u["heal_cap"]):
			return false
		if float(u["heal_cd"]) > 0.0:
			return false
		var tgt := _pick_heal_target(u)
		if tgt.is_empty():
			return false
		var amount := minf(float(u["heal_power"]), float(tgt["max_hp"]) - float(tgt["hp"]))
		if amount <= 0.0:
			return false
		tgt["hp"] = minf(float(tgt["max_hp"]), float(tgt["hp"]) + amount)
		u["heal_chain"] = int(u["heal_chain"]) + 1
		u["heal_total"] = int(u["heal_total"]) + 1
		var interval := float(u["heal_interval"])
		if interval <= 0.0:
			interval = maxf(float(u["hold_time"]), 0.8)
		u["heal_cd"] = interval
		_emit(EV.HEAL, {
			"unit": u["id"], "target": tgt["id"], "amount": amount,
			"hp": float(tgt["hp"]), "max_hp": float(tgt["max_hp"]),
			"x": float(tgt["x"]), "side": tgt["side"],
		})
		return true

	func _pick_heal_target(u: Dictionary) -> Dictionary:
		var want_ally := String(u["heal_targets"]) != "enemy"
		var best: Dictionary = {}
		var best_ratio := 1.0
		for other in units:
			if not bool(other["alive"]):
				continue
			var same_side := int(other["side"]) == int(u["side"])
			if want_ally != same_side:
				continue
			if float(other["hp"]) >= float(other["max_hp"]):
				continue
			var ratio := float(other["hp"]) / maxf(1.0, float(other["max_hp"]))
			if ratio < best_ratio:
				best_ratio = ratio
				best = other
		return best

	## Regen：Dragoon（Max_Hp×0.08，每 60 帧）/ RoyalGuard（(P_Atk−对手P_Def)×0.3，每 0.5s）。
	func _update_regen(u: Dictionary, dt: float) -> void:
		u["regen_timer"] = maxf(0.0, float(u["regen_timer"]) - dt)
		if float(u["regen_timer"]) > 0.0:
			return
		var amount := float(u["max_hp"]) * float(u["regen_pct"]) + float(u["regen_flat"])
		if float(u["regen_atk_pct"]) > 0.0:
			var foe := _pick_target(u)
			var foe_def := float(foe["def"]) if not foe.is_empty() else 0.0
			amount += maxf(0.0, float(u["atk"]) - foe_def) * float(u["regen_atk_pct"])
		amount = minf(amount, float(u["max_hp"]) - float(u["hp"]))
		if amount <= 0.0:
			u["regen_timer"] = float(u["regen_interval"])
			return
		u["hp"] = minf(float(u["max_hp"]), float(u["hp"]) + amount)
		u["regen_timer"] = float(u["regen_interval"])
		_emit(EV.REGEN, {
			"unit": u["id"], "amount": amount,
			"hp": float(u["hp"]), "max_hp": float(u["max_hp"]),
			"x": float(u["x"]), "side": u["side"],
		})

	# ── 弹道（ArrowManager）──

	func _spawn_projectile(attacker: Dictionary, target: Dictionary,
			atk_val: float, crit: bool, is_double: bool) -> void:
		_next_projectile += 1
		var from_x := float(attacker["x"])
		var to_x := float(target["x"])
		var dir := 1.0 if to_x >= from_x else -1.0
		var pid := "p%d" % _next_projectile
		projectiles.append({
			"id": pid, "unit": attacker["id"], "side": attacker["side"],
			"target": target["id"], "x": from_x, "from_x": from_x,
			"dir": dir, "speed": float(projectile_speed),
			"atk": atk_val, "crit": crit, "double_shot": is_double,
			"magic": bool(attacker["is_magic"]),
			"target_x": to_x, "life": 0.0,
		})
		_emit(EV.SHOOT, {
			"unit": attacker["id"], "target": target["id"],
			"projectile": pid, "from_x": from_x, "to_x": to_x,
			"speed": float(projectile_speed), "damage": atk_val,
			"crit": crit, "magic": bool(attacker["is_magic"]),
			"double_shot": is_double,
		})

	func _update_projectiles(dt: float) -> void:
		if projectiles.is_empty():
			return
		var keep: Array = []
		for p: Dictionary in projectiles:
			p["life"] = float(p["life"]) + dt
			var tgt := find_unit(String(p["target"]))
			if not tgt.is_empty() and bool(tgt["alive"]):
				p["target_x"] = float(tgt["x"])
			p["x"] = float(p["x"]) + float(p["dir"]) * float(p["speed"]) * dt
			var px := float(p["x"])
			var tx := float(p["target_x"])
			var hit := false
			if not tgt.is_empty() and bool(tgt["alive"]):
				if (float(p["dir"]) > 0.0 and px >= tx) or (float(p["dir"]) < 0.0 and px <= tx):
					hit = true
			if hit:
				var attacker := find_unit(String(p["unit"]))
				if not attacker.is_empty() and bool(attacker["alive"]):
					var dodged := _roll_dodge(tgt)
					var dmg := _hit_damage(attacker, tgt, float(p["atk"]))
					_resolve_hit(attacker, tgt, float(p["atk"]), bool(p["crit"]), dodged, dmg)
				continue
			if float(p["life"]) > 5.0:
				continue
			var passed := (float(p["dir"]) > 0.0 and px > tx + 60.0) \
				or (float(p["dir"]) < 0.0 and px < tx - 60.0)
			if passed:
				continue
			if px < float(projectile_bounds.x) or px > float(projectile_bounds.y):
				continue
			keep.append(p)
		projectiles = keep

	# ── 查询 / 判定 ──

	func _pick_target(u: Dictionary) -> Dictionary:
		if String(target_mode) == "lowest_hp":
			var best: Dictionary = {}
			var best_ratio := INF
			for other in units:
				if int(other["side"]) == int(u["side"]) or not bool(other["alive"]):
					continue
				var ratio := float(other["hp"]) / maxf(1.0, float(other["max_hp"]))
				if ratio < best_ratio:
					best_ratio = ratio
					best = other
			return best
		return _nearest_enemy(u)

	func _nearest_enemy(self_unit: Dictionary) -> Dictionary:
		var best: Dictionary = {}
		var best_dist := INF
		for other in units:
			if int(other["side"]) == int(self_unit["side"]) or not bool(other["alive"]):
				continue
			var dist := absf(float(other["x"]) - float(self_unit["x"]))
			if dist < best_dist:
				best_dist = dist
				best = other
		return best

	func _clamp_x(x: float) -> float:
		return clampf(x, float(bounds.x), float(bounds.y))

	func _pair_key(a: Dictionary, b: Dictionary) -> String:
		var ia := String(a["id"])
		var ib := String(b["id"])
		if ia < ib:
			return ia + "|" + ib
		return ib + "|" + ia

	func _set_state(u: Dictionary, state: String) -> void:
		if String(u["state"]) != state:
			u["state"] = state

	func _emit(type: String, fields: Dictionary) -> void:
		var ev := EV.make(type, fields)
		ev["t"] = time
		events.append(ev)
		all_events.append(ev)

	func _alive_count(side: int) -> int:
		var n := 0
		for u in units:
			if int(u["side"]) == side and bool(u["alive"]):
				n += 1
		return n

	func _hp_ratio(side: int) -> float:
		var cur := 0.0
		var mx := 0.0
		for u in units:
			if int(u["side"]) != side:
				continue
			cur += maxf(0.0, float(u["hp"]))
			mx += maxf(1.0, float(u["max_hp"]))
		return cur / mx if mx > 0.0 else 0.0

	func _check_end() -> void:
		if finished:
			return
		var a := _alive_count(0)
		var e := _alive_count(1)
		if a == 0 or e == 0:
			finished = true
			winner = 0 if (a > 0 and e == 0) else (1 if (e > 0 and a == 0) else -1)
			_emit(EV.END, {"winner": winner, "time": time})
			return
		if time >= max_time:
			finished = true
			var ra := _hp_ratio(0)
			var re := _hp_ratio(1)
			if absf(ra - re) < 0.0001:
				winner = -1
			else:
				winner = 0 if ra > re else 1
			_emit(EV.END, {"winner": winner, "time": time, "timeout": true})


## 创建可增量推进的战斗引擎（供场景 _process 调用）。
static func create(allies: Array, enemies: Array, seed_value: int = 0) -> Battle:
	return Battle.new(allies, enemies, seed_value)


## 兼容旧 API：一次跑完返回结算（winner/rounds/survivors/length），并附事件流。
static func resolve(allies: Array, enemies: Array, seed: int = 0) -> Dictionary:
	var eng := Battle.new(allies, enemies, seed)
	eng.run_to_end()
	return eng.result()
