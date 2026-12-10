class_name BattleEvent
extends RefCounted
## 战斗事件流（数据层）——纯 Dictionary，可序列化、可单测。
##
## 产出方：BattleSystem.Battle（逐帧推进）。
## 消费方：scripts/scenes/battle.gd（表现层按顺序回放动画/音效/飘字）。
##
## 事件形状：
##   move      {t, unit, side, from_x, to_x, dir}          开始向敌人移动（状态切换时发一次）
##   attack    {t, unit, target, ranged, double_shot}      一次攻击动作（先于 hit / shoot）
##   shoot     {t, unit, target, projectile, from_x, to_x, speed, damage, crit, magic}
##                                                         远程弹道发射（原版 ArrowManager）
##   hit       {t, unit(攻击者), target, damage, crit, dodged, hp, max_hp, x}
##   dodge     {t, unit(闪避者), attacker}                  闪避成功（不扣血、不击退）
##   knockback {t, unit(被击退者), from_x, to_x, amount, duration}
##   heal      {t, unit(治疗者), target, amount, hp, max_hp, x, side}
##   blast     {t, unit(施法者), side, targets:[id], perc, x}
##   regen     {t, unit, amount, hp, max_hp, x, side}       自回血（Dragoon / RoyalGuard）
##   loop_hold {t, unit, side, x, cycle, dist, contact?}    loopHold（state 7）循环动作：
##                                                         每 0.1s 一次 Invoke（cycle 递增）；
##                                                         contact=true 表示 <70 的接触协程触发
##   die       {t, unit, side, x}
##   end       {t, winner}                                  战斗结束（-1=超时平局）
##
## 语义对齐 docs/stat-formula.md 与 UnitBattleManager / ArrowManager 反汇编
## （见 docs/battle-deep.md、docs/battle-skills.md）。

const MOVE := "move"
const ATTACK := "attack"
const SHOOT := "shoot"
const HIT := "hit"
const DODGE := "dodge"
const KNOCKBACK := "knockback"
const HEAL := "heal"
const BLAST := "blast"
const REGEN := "regen"
const LOOP_HOLD := "loop_hold"
const DIE := "die"
const END := "end"

const ALL_TYPES: Array[String] = [
	MOVE, ATTACK, SHOOT, HIT, DODGE, KNOCKBACK, HEAL, BLAST, REGEN, LOOP_HOLD, DIE, END,
]


static func make(type: String, fields: Dictionary = {}) -> Dictionary:
	var ev := {"type": type}
	for k in fields:
		ev[k] = fields[k]
	return ev


static func is_type(ev: Dictionary, type: String) -> bool:
	return String(ev.get("type", "")) == type
