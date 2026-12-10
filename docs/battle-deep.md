# 战斗深度改造：瞬时结算 → 半实时演出

> 结论基于 ARM64 反汇编（`raw/apk/lib/arm64-v8a/libil2cpp.so`，capstone 5.0.7）+ `tmp/il2cpp/out/dump.cs` 交叉核对。
> 全部为静态分析；数值与语义均可在 `scripts/systems/battle_system.gd` 的常量注释里逐条追溯。

## 0 一句话

原版 `UnitBattleManager` 没有"回合"，只有**每帧状态机**：单位按 `MovingSpeed` 走向最近敌人、进入 `AtkRange` 后进入 hold 状态等 `holdTime`、开火/碰撞结算伤害与击退，死亡即停。本次把 Godot 侧从"`resolve()` 一次性算完 + 播快照"改成"逐帧引擎 + 事件流"，语义按反汇编对齐。

## 1 反汇编结论（UnitBattleManager）

**状态机**：`state` 是 int（0 idle / 1 attack / 2 moving / 3 hold / 4 knockBack / 5 dead / 6 shoot / 7 loopHold），`Update`（`0x7590A0`）入口处用跳转表 `0x1048DB0` 分发：

| state | Update 内地址 | 行为 |
|---|---|---|
| 0 idle | `0x7595C4` | 播 idle 动画 |
| 1 attack | `0x7595F4` | 攻击动画 + 进入时 roll 暴击；距离 ≥ `iAtkStateRange` 回 moving 并恢复 `P_Atk` |
| 2 moving | `0x75972C` | 算距离；> `AtkRange` 则位移；≤ `AtkRange` 且 > `changeToAttack` → state=3（仅 Archer/Magician 类） |
| 3 hold | `0x759850` | 距离 > `AtkRange` 回 moving；否则起 `WaitFinishHold` 协程 |
| 4 knockBack | `0x7598A4` | 停攻击协程、播受击动画、按 `knockBackPost` 位移 |
| 5 dead | `0x759934` | 死亡动画、淡出、销毁 |
| 6 shoot | `0x759BDC` | 射击动画 → `Release()` 发射 |
| 7 loopHold | `0x759C60` | 特殊循环动作（King 等） |

**移动**：`localPosition -= Euler(0, direction × MovingSpeed, 0) × Time.deltaTime`（`0x759D74` / `0x75A1EC`），`direction` 为 ±1；即每帧水平位移 = `MovingSpeed × dt`。

**射程**：`Distance(self, nearest)`（3D 欧氏距离）与 `AtkRange` 比较（`0x759D44`）：大于则移动，小于等于则进入 hold/攻击流程。`AtkRange == 0` 是近战（`0x759810` 分支），伤害由 `BoxCollider` 的 `OnTriggerEnter`（`0x75EF18`）触发，一次碰撞**双方各执行一次** `KnockBackPosition`（互击 + 双向击退）；`OnTriggerEnter` 只在"进入接触"时触发一次，引擎用 `melee_ready` 门控复刻该语义（必须拉开 >150 才能再次互击）。`iAtkStateRange` 默认 **150**（`.ctor` `0x7569A8`），是 attack↔moving 的切换阈值；`changeToAttack` 默认 **160**（`.ctor`）。

**攻速**：`holdTime = AttackSpeed × 0.0167`（`Start` `0x757C3C`，常量 `0x1048C08 = 0.0167`，即帧→秒）。`WaitFinishHold` 协程（`0x75F914`）`yield WaitForSeconds(currentHoldTime)` 后切 state=6 射击。因此**攻击间隔 = AttackSpeed × 0.0167 秒**（Archer 90 → 1.503s，Magician 110 → 1.837s）；近战分支 `AttackSpeed` 为空 = 0，节奏由碰撞与击退距离自然形成。

**伤害**：`CalculateHP(opptP_Atk)`：`dmg = opptP_Atk − P_Def`，`>0` 才生效否则固定 **1**；`currentHP ≤ 0` → `state=5`、`isDead=true`。

**暴击**：进入 attack 状态时 `GetCriticalRate(P_Atk)`（`0x759630`）：`Random.Range(1,100) < CriticalRate` → `P_Atk ×= CriticalDmg`；该值在整个攻击动作期间保持，离开 attack 恢复 `basePhyAtk`。

**击退**（`KnockBackPosition` `0x75E228`）：`kb = opptKnockback_Power − KnockBackReduction + Random.Range(-40,40)`，下限 0；落点 `knockBackPost = position.x ± kb`，clamp 到 `[maxKnockBackLeft, maxKnockBackRight]`（默认 −184 / 400）；位移时长 `KB_Speed = kb×0.0045 + (180−kb)×0.002` 秒。

**闪避**：只有 `ClassType == Thief(2)` 走闪避分支（`0x75E388`）：`Random(1,100) < iDodgeProbablity`（默认 **40**，`Init` 末尾 `isSpecialAbilityEna` 时改 **60**）→ 免伤免击退；闪避后概率 **−10**（下限 1），未闪避 **+5**（不超过 `iDodgeProbablityBase`）。

**双击**：`Release()`（`0x75B048`）：`isSpecialAbilityEna && ClassType ∈ {3 Archer, 4 Magician}` 且 `Random(1,100) < iDoubleShotProbablity`（`.ctor` 默认 **20**）→ `isDoubleShot=1`、`currentHoldTime = 0.15`，第二发在 0.15 秒后释放。

**字段初值**（`.ctor` `0x7567D4`）：`direction=1`、`changeToAttack=160`、`holdTime=3.0`、`iAtkStateRange=150`、`iDoubleShotProbablity=20`、`iDodgeProbablity=40`（base 同值）。

## 2 新架构

```
UnitStats.compute/apply_bonuses  →  单位字典（hp/atk/def/range/move_speed/atk_speed/kb…）
                                        │
                    BattleSystem.Battle（逐帧引擎，纯逻辑）
                    step(dt) → 事件流[Dictionary] + 权威单位状态
                                        │
              battle.gd（表现层）—— 每帧同步 x/HP/血条，事件驱动动画与音效
```

- `scripts/systems/battle_system.gd`：`Battle` 内部类（`step(dt)` / `result()` / `run_to_end()`），`static create()` 工厂；`resolve()` 保留为一次性跑完的兼容包装（输出 `winner/rounds/survivors/length/events/time`）。
- `scripts/systems/battle_event.gd`：事件类型常量与 `make()` 工厂，纯数据。
- 引擎内部按 1/60 秒子步推进，避免大 delta 跳帧；`bounds` 限制击退落点（原版 `maxKnockBackLeft/Right` 的等价物）。

## 3 事件流

| 事件 | 字段 | 表现层消费 |
|---|---|---|
| `move` | unit, side, from_x, to_x, dir | 进入移动态（原版无 walk 动画，用 idle + 逐帧位移） |
| `attack` | unit, target, ranged, double_shot | `play("attack")`，播完回 idle |
| `hit` | unit, target, damage, crit, dodged, hp, max_hp, x | 闪红、飘伤害字、血条/HP 文本、Clash SFX |
| `dodge` | unit, attacker | 飘"闪避" |
| `knockback` | unit, from_x, to_x, amount, duration | 位移由权威状态逐帧同步（原版 knockBack 即补间） |
| `die` | unit, side, x | `play("die")` + 淡出 + "KO" |
| `end` | winner, time（timeout 标记） | 结算背板、奖励、BGM/SFX |

## 4 测试

`tests/test_battle.gd`（headless 纯逻辑）8 项：射程外不攻击（但有 move）、攻速间隔（首发 1.52s、间隔 ≥1.5s）、击退位移（kb∈[70,150] 与 x 位移一致）、死亡停止（die 后无事件、x 不变）、双击 0.15s、闪避免伤、近战互击双向击退、`resolve()` 兼容。

`tests/test_battle_scene.gd` 冒烟；`tests/test_battle_flow.gd` 轮询结算（新战斗时长不固定，上限 40s），验证金币 +50 与存档写入。旧测试语义已同步更新：`rounds` 由"回合"改为"每次 hit 一条"，因此不再断言 `length ≤ MAX_ROUNDS`。

## 5 缺口（未实现 / 未验证）

- **技能系统**：溅射 `Blast`（`0x75D3E4`）、治疗 `Heal`（`0x75CFD4`）、Dragoon 回血（`0x75DC1C`）、King loopHold 特例均未移植。
- **远程弹道**：原版命中由碰撞体决定；当前远程攻击在射程内即时结算（无飞行时间/遮挡）。
- **近战节奏**：近战 `atk_speed=0` 时无 `holdTime`，完全依赖碰撞与击退距离；原版还受 Collider 尺寸与地形限制，当前是 1D 距离近似。
- **胜负判定**：原版 `BattleManager` 的 `WaitVictory*` 演出协程与奖励规则未反汇编；超时按剩余 HP 比例判定（工程近似，已标注）。
- **多单位**：当前每帧对每个单位独立找最近敌人，无阵型/占位/避让；`iDoubleShotProbablity` 的"双发投射物"只有逻辑二连，无独立视觉。
- **帧率**：原版固定 60fps 逻辑，当前用 `delta` 子步近似；极端低帧率下与 1/60 有细微差异（测试中已用 1.52s vs 1.503s 的容差覆盖）。
