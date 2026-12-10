# 战斗技能 / 弹道 / 多单位阵型（反汇编 → 实现）

> 依据：`raw/apk/lib/arm64-v8a/libil2cpp.so`（capstone 5.0.7）+ `tmp/il2cpp/out/dump.cs`。
> 本文所有数值都可在 `scripts/systems/battle_system.gd` 的常量注释里逐条追溯；未解出的项如实标注。

## 0 一句话

原版 `UnitBattleManager` 里没有"范围伤害技能"：**Blast 是对目标列表全体攻防 × `blastPerc` 的属性缩放**，**Heal 是给"血量比例最低"的单位回复 `heelingPower`**，**Dragoon/RoyalGuard 是定时自回血**；远程有真实飞行弹道（`ArrowManager`）；阵型是每单位错开 `unitDisX=20` 的一维队列，无避让。

## 1 反汇编结论

### 1.1 技能相关字段（UnitBattleManager）

| 字段 | 偏移 | 初值 / 来源 |
|---|---|---|
| `heelingPower` | 0xD0 | `.ctor 0x756844` = **10.0**；Start `0x759088` 对治疗分支改 `M_Atk × 2` |
| `iHealCountCap` | 0x104 | `.ctor 0x756854` = **10** |
| `iTotalHealCount` | 0x108 | 每次 Heal(GameObject) +1 |
| `iHealCount` | 0x10C | 每次 Heal(GameObject) +1，Release 时清 0 |
| `unitToBeHeal` | 0x110 | Update 选中的治疗目标 |
| `isBlast` | 0x118 | Start `0x757614`：**ClassType==Magician(4)** 置 1；Update `0x75A65C` 消费后清 0 |
| `blastPerc` | 0x11C | `.ctor 0x75684C` = **1.2**（全工程唯一写入） |
| `isBeingBlast` | 0x120 | Blast 后被波及单位置 1，防重复 |
| `isRegenEnable` | 0x14C | Dragoon 初始化置 1 |
| `fRegenHpValue` | 0x150 | 见 1.4 |
| `iRegenCount/iRegenFrameRate` | 0x154/0x158 | 帧计数 / `.ctor` = **60 帧** |

dump.cs 中**不存在** `BlastType` / `HealType` / `UnitSkill` 类；技能全部内联在 `UnitBattleManager` 的 `Update` / `Release` / `OnTriggerEnter` 与两个定时协程里。

### 1.2 Blast（`0x75D3E4`）

- 调用点：`Update` 的 state 7（loopHold）分支 `0x75A658`，条件 `isBlast`。
- 遍历 `goList`（Update 开头按 tag 缓存的**对手**列表）：跳过 `isBeingBlast` 已标记者；对每个目标执行
  `P_Atk *= blastPerc`、`P_Def *= blastPerc`，置 `isBeingBlast=1`，再播爆炸特效/位移/旋转。
- **无 HP 伤害、无距离判定、无范围半径**；"溅射范围"= 整个目标列表。
- 恢复：目标回到 moving 时 `P_Atk = basePhyAtk`（`0x759D2C`）；`P_Def` 不恢复。`isBeingBlast` 永久保持，同一目标只会被炸一次。
- 因此 `blastPerc=1.2` 的语义是"被爆炸波及的单位攻防 ×1.2"，不是伤害系数。

### 1.3 Heal

- `Heal(GameObject unit, float maxHP, float curHP)` `0x75CFD4`：
  `iTotalHealCount++`；`curHP + heelingPower > maxHP` 时 HP 直接置 `maxHP`，否则 `currentHP += heelingPower`；播治疗特效；`iHealCount++`。
- 目标选择（`Update 0x75A3DC`）：遍历 `goList`，跳过 `isDead`；按 `hp/max_hp` 取**比例最低且未满血**的单位；条件 `iHealCount ≤ 1` 且 `iTotalHealCount ≤ iHealCountCap`，否则调用 `Release()` 并清 `iHealCount`。即**连续最多 2 次、全场最多 10 次**，次数用尽转为攻击。
- `Heal(float fHealValue)` `0x75D940`：`currentHP + 参数 > Max_Hp` 时封顶，否则 `currentHP += fRegenHpValue`。

### 1.4 自回血

- **Dragoon = 单位 Id 43（0x2B）**：`OnOpeningAnimationDone 0x75DBCC` 里判 Id==0x2B → `GetRegenHpValueForDragoon 0x75DC1C`：`isRegenEnable=1`，`fRegenHpValue = Max_Hp × 0.08`。`Update 0x75A83C`：Id==0x2B 且未死，`iRegenCount` 每帧 +1，达到 `iRegenFrameRate=60`（约 1 秒）时 `Heal(fRegenHpValue)` 并把计数清 0。
- **RoyalGuard = 单位 Id 41（0x29）**：`OnTriggerEnter 0x75F124` → `GetRegenHpValueForObsKnight 0x75F16C`：`fRegenHpValue = max(0, (P_Atk − 对手 P_Def) × 0.3)`，启动 `RegenHealthObsKnight` 协程：每 **0.5 秒** 回一次血。

### 1.5 King loopHold（state 7，`0x759C60`）

- 入口先按 Id 位图筛选：只有 **Id ∈ {38, 62, 63}** 进入特殊 loopHold，其余走普通分支（播动作→距离 ≤ `iAtkStateRange` 转 attack）。
- 特殊分支的距离阈值：`iAtkStateRange=150`；常量 `0x1048C0C=75`、`0x1048C10=70`；`changeToAttack=160`。
  - 距离 ≥ 150 → 回 moving 并恢复 `P_Atk`；
  - 距离在 (160, 150) 区间且职业 ∈ {Archer, Magician}（或 Id==36）→ 转 hold；
  - 距离 ≤ 160 → attack 流程，≤150 时置 state=1；
  - 距离 < 70 → 触发一次接触协程（`isResetTriggerEnter` 门控）。
- 距离 ≤ AtkRange 时按 Id 查表（动作 70/71/73）执行治疗/Release；每 0.1 秒 `Invoke` 自身（表现层循环动作）。

### 1.6 远程弹道（ArrowManager，TypeDefIndex 3944）

- `Release` 的箭分支（`0x75CB78`–`0x75CFD4`）：Instantiate 单位 `prefabGlobalObject` → `AddComponent<ArrowManager>()`（`0x75CD20`）→ 设置 `direction`、`id`；Magician 用 `M_Atk = GetCriticalRate(M_Atk)` 且 `isMagicalAtk=1`，其他职业用 `P_Atk = GetCriticalRate(P_Atk)`；`KnockBackPower` 沿用单位值；`SetParent(单位)` 后启动 `WaitFinishShootAnim` / `WaitFinishShootAnimMage`。
- `ArrowManager.Update 0x5D89FC`：每帧 `x += direction × MovingSpeed × dt`；`|x| > 500` 或已碰撞则销毁；`MovingSpeed` 来自 prefab 序列化（静态无具体值）。
- `ArrowManager.OnTriggerEnter 0x5D8C90`：命中 `enemyTag` 的 `UnitBattleManager`（非死亡）→ `isCollded=1`、播命中特效，调用 `target.KnockBackPosition(箭头攻击力, KnockBackPower, battleId, isMagicalAtk, isRangeAtk=true, id)` 结算。
- **结论：原版有飞行时间，不是即时结算。**

### 1.7 多单位阵型（BattleManager.ArrangeUnits `0x4B044C`）

- `.ctor 0x5E8034`：`direction=1`、`x=105`、**`unitDisX=20`**、`y=-110`、`z=-5`、`maxKnockBackLeft=-400`、`maxKnockBackRight=400`、`lastUnitId=-1`。
- `GeneratePlayerUnits` 把 `direction=-1`；`ArrangeUnits` 第 0 个单位 `unitPostX = x`，之后 `unitPostX = direction × (|上一位| + unitDisX)`，Id 4/6 有 ±5 微调，`z` 每单位递减 0.1。
- 每方最多 5 个单位（`GenerateUnitsQuest` 的 formation 行固定 5 元素；`data/unit_generation.json` 的 `formations`）。
- **无单位间碰撞/避让/占位**；"站位"只是这条一维队列，击退时 clamp 到 `±400`。

## 2 实现（scripts/systems/battle_system.gd）

新增单位字段（全部可选，缺省不改变旧行为）：
`is_magic`、`m_atk`、`has_blast`（Magician 默认 true）、`blast_perc`（1.2）、`heal_power`、`heal_interval`、`heal_targets`（ally/enemy）、`heal_total_cap`（10）、`regen_hp_pct`、`regen_flat`、`regen_atk_pct`、`regen_interval`。

- **Blast**：首次出手时对敌方全体 `atk/def × perc`、置 `is_being_blast`，发 `blast` 事件；单位恢复移动时还原 `atk=base_atk`（对应 0x759D2C）。
- **Heal**：治疗者出手机会优先给治疗；选血量比例最低的目标，回复 `heal_power` 并封顶；连续 2 次、总上限 10，出手后 `heal_chain=0`。默认 `heal_targets="ally"`（原版 goList 为对手列表，语义可疑，见 §4），可设 `"enemy"` 复刻原版。
- **Regen**：`regen_hp_pct` / `regen_flat` / `regen_atk_pct` 按 `regen_interval` 定时回血并封顶，发 `regen` 事件。Dragoon 配 `0.08/1s`，RoyalGuard 配 `(atk−def)×0.3/0.5s`（场景未装配后者）。
- **弹道**：`Battle.projectile_speed > 0` 时远程攻击改为发射飞行物（`shoot` 事件 + `Battle.projectiles`），按 `x` 越过目标位置结算，命中时 roll 闪避、按 `atk−def` 结算、击退/死亡/双击照常；飞过 ±500 或 5 秒销毁。**默认 0 = 即时结算**（保持既有 23 个测试语义），场景层设 900 px/s 启用。
- **阵型**：`Battle.formation_spacing`（默认 20）—— 同侧多单位且初始 `x` 相同时按间距摊开（我方向左、敌方向右）；显式不同的 `x` 原样保留。`target_mode` 支持 `nearest`（默认，原版最近敌人）/ `lowest_hp`。
- **事件**（`battle_event.gd`）：新增 `shoot`、`heal`、`blast`、`regen`，`ALL_TYPES` 同步。

表现层 `scripts/scenes/battle.gd`：5v5 阵容（Warrior/Archer×2/Magician/Cleric vs Bandit×3/Archer/Mage，90px 视觉间距）；箭/火球飞行物逐帧同步；治疗与回血绿色飘字 + 绿闪 + 扩散圈；Blast 冲击环。

## 3 测试

`tests/test_battle_skills.gd` 新增 10 项（headless，纯逻辑 + 场景冒烟/闭环）：

| 用例 | 验证 |
|---|---|
| blast | 触发一次、作用于全部敌方、`atk/def ×1.2`、`is_being_blast` |
| blast_once_restore | 不重复触发；移动后 `atk` 回 base、`def` 保持缩放 |
| heal | 治疗最低血友军、封顶 Max_Hp |
| heal_chain_cap | 连续 2 次/总上限生效 |
| heal_enemy_targets | `heal_targets="enemy"` 可复刻原版 goList 语义 |
| regen | Dragoon 8/Max_Hp 每秒、封顶 |
| projectile_flight | `shoot` → `hit` 延迟 ≈ 距离/速度（0.317s @300px/900） |
| projectile_magic_kill | 魔法用 `M_Atk`、一击致死、死亡后不再结算 |
| formation | 同 x 摊开（我方 -20/-40，敌方 +20）、不同 x 保留 |
| target_selection | 默认最近 / `lowest_hp` 选最低血量比例 |

既有 `tests/test_battle.gd`（8 项）、`test_battle_scene.gd`、`test_battle_flow.gd` 全部保持通过（5v5 场景 12s 结算、金币到账）。

## 4 未实现 / 与原版的差异

- **Blast 无伤害**：原版就是攻防 ×1.2（增强被炸者），不是范围伤害；本实现照搬。若要"伤害型溅射"需另立规格，不属反汇编结论。
- **Heal 目标**：原版 `goList` 是**对手**列表（`Update 0x7590FC` 按 tag 取对方），给敌人回血语义可疑，疑似原版缺陷；重制默认治疗友军并保留 `heal_targets="enemy"` 开关。
- **弹道速度**：`MovingSpeed` 是 prefab 序列化字段，静态取不到；900 px/s 为工程近似。
- **阵型间距**：逻辑层默认 20（原版 `unitDisX`），场景用 90 避免名牌重叠；无避让（原版本就没有）。
- **loopHold 细节**：0.1s `Invoke` 循环动作、接触协程、Id 特表（70/71/73）只还原了距离分支与技能触发，动画/演出未移植。
- **RoyalGuard 回血**：引擎支持 `regen_atk_pct`，场景未装配（需 Id 41 单位）。
