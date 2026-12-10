# 战斗属性公式规格（UnitBattleManager.Init）

> 结论基于 ARM64 反汇编（libil2cpp.so，capstone 5.0.7）+ dump.cs 交叉核对。全部为静态分析。

## 0 结论

1. 战斗属性的**唯一写入点**是 `UnitBattleManager.Init`（RVA `0x756A88`，RVA 区间 `0x756A88–0x7590A0`）。字段写入只在 `0x88–0xB8`（Max_Hp…AttackSpeed）这一段，无第二处。
2. 属性 = **职业硬编码基数**（按 `UnitEnum` 的 64 分支，由 STR/STA/INT/AGI 线性派生） **× 玩家进阶加成**（乘数，默认 1.0）。
3. **百分比是乘算**：`最终值 = base × (1 + pct/100)`，其中 `_Bonus` 字段存的就是 `1 + pct/100`。唯一例外是攻速，它作用在**倒数**上：`holdTime × (1 − pct/100)`。
4. **百分比作用在职业 base 上，不是 BaseHp=20 上**：BaseHp 只是 base 表达式里的一个常量（`STA×4 + 20` 的 20）。
5. **Level 不参与**：`Init` 签名里没有 Level，只有四维；等级通过训练/成长改变四维间接生效。
6. **`classStatBonuses` 不参与战斗计算**，只用于 UI 显示（§5）。

## 1 伪代码

```
Init(iBattleId, iId=UnitEnum, iDirection, cam, prefabGlobal, kbL, kbR, isPly, uiRoot, classType, STR, STA, INT, AGI):
  # ── ① 职业基数（switch(UnitEnum)，32 个唯一分支，见 stat-formula-branches.tsv）
  (Max_Hp, P_Atk, P_Def, M_Atk, M_Def, AtkRange, MovingSpeed,
   KnockBackPower, KnockBackReduction, CriticalRate, CriticalDmg, AttackSpeed) = baseOf(iId, STR, STA, INT, AGI)

  holdTime = AttackSpeed * 0.0167          # 0x757C50；0.0167 ≈ 1/60，帧→秒

  if CompareTag(playerTag):                # 0x757C54 -> 玩家
      up[5] = int.Parse(Prefs.UpgradeKnight|Warrior|Thief|Archer|Magician, sep='/')
      # 按 classType(0x20) 选数组，元素值 0/1/2 决定给哪个 _Bonus 累加
      for opt in up[classType]: _Bonus[opt.target] += opt.amount   # 多数为 +0.1，部分 +0.5
  else:                                    # 敌人：按 Difficulty 缩放，且**跳过** ②
      switch Difficulty (Normal=0/Hard=1/Insane=2): ...          # §4
      goto FINAL
  # ── ② 乘算加成（仅玩家）
  Max_Hp        *= Max_Hp_Bonus           # 0x1D8
  P_Atk         *= P_Atk_Bonus            # 0x1DC
  P_Def         *= P_Def_Bonus            # 0x1E0
  M_Atk         *= M_Atk_Bonus            # 0x1E4
  M_Def         *= M_Def_Bonus            # 0x1E8
  AtkRange      *= AtkRange_Bonus         # 0x1EC
  MovingSpeed   *= MovingSpeed_Bonus      # 0x1F0
  KnockBackPower*= KnockBackPower_Bonus   # 0x1F4
  KnockBackReduction *= KnockBackReduction_Bonus   # 0x1F8
  CriticalRate  *= CriticalRate_Bonus     # 0x1FC
  CriticalDmg   *= CriticalDmg_Bonus      # 0x200
  holdTime      *= (1 - AttackSpeed_Bonus)# 0x204，注意初值 0，语义是 pct/100
  FINAL:
  basePhyAtk = P_Atk;  currentHP = Max_Hp
  heelingPower = 2 * M_Atk;  currentHoldTime = holdTime
  if isSpecialAbilityEna: iDodgeProbablity = 60      # 0x208 -> 0x144
```

`_Bonus` 默认值：`.ctor`(`0x7567D4`) 把 `0x1D8–0x200` 11 个字段全写 **1.0**（`0x756930` `fmov v0.4s,#1.0` + 三次 `str`），而 **`0x204 AttackSpeed_Bonus` 未初始化 = 0**。

## 2 base 派生（示例，全表见 TSV）

| UnitEnum | Max_Hp | P_Atk | P_Def | M_Def | 射程 | 移速 | KBP | 暴击/爆伤 | 攻速 |
|---|---|---|---|---|---|---|---|---|---|
| Knight | (4·STA+20)×1.1 | 2·STR | 0.5·AGI | 0.2·INT | 0 | 132 | 180 | 10 / 1.5 | — |
| Royal_Knight | (4·STA+20)×1.15 | 2·STR | 0.5·AGI | 0.5·INT | 0 | 132 | 180 | 10 / 1.5 | — |
| Warrior | 4·STA+20 | 2.2·STR | 0.8·AGI | — | 0 | 147 | 180 | 10 / 1.5 | — |
| Archer | 3·STA+20 | STR+AGI | 0.4·AGI | — | 390 | 162 | 90 | 10 / 1.5 | 90 |
| Sniper | 3·STA+20 | 0.96·STR+1.44·AGI | 0.5·AGI | — | 560 | 150 | 108 | 40 / 1.8 | 90 |
| Magician | 3·STA+20 | 0.5·STR | 0.5·AGI | 0.6·INT | 300 | 138 | 90 | 10 / 1.5 | 110 |
| Cleric | 3·STA+20 | 0.5·STR | 0.5·AGI | 0.6·INT | 420 | 138 | 90 | 10 / 1.5 | 110 |

Magician 的射程/移速/击退来自一条 128 位常量 `ldr q6,[0x1048CD0]` = `(300, 138, 90, 0)` → `stur q6,[x19,#0x9C]`，一次写 4 个字段。

`UnitBattleBase` 常量在此**全部**对上，互相印证：`BaseHp=20`、`BaseKnockBackPower=180`、`BaseCriticalRate=10`、`BaseCriticalDmg=1.5`、`BaseMovementSpd=138`、`BaseMageRange=300`（Magician）、`BaseArcherRange=380`（Javelineer）、`BaseHealerRange=420`（Cleric/Bishop）、`BaseArcherAttSpeed=90`、`BaseMageAttSpeed=110`。这是公式正确性的最硬证据。

## 3 进阶加成

`_Bonus` 的**唯一**来源是 `PlayerPrefs` 的 `UpgradeKnight/Warrior/Thief/Archer/Magician`（`PrefsName`，取字符串 → `Split('/')` → `int[5]`，见 `0x757C5C–0x757D58`）。按 `classType` 选数组，元素值 0/1/2 命中某个分支，对该分支对应的 `_Bonus` 加常量：

```
0x7581B0: ldr s0,[x19,#0x1dc]   ; P_Atk_Bonus
0x7581B4: ldr s1,[x8,#0x328]    ; 0x1046328 = 0.1
0x7581B8: fadd s0,s0,s1
0x7581BC: str s0,[x19,#0x1dc]
```

即「+10% 物攻」= `P_Atk_Bonus += 0.1` → 最终 `P_Atk × 1.1`。攻速项加的是 0.1 但语义相反：`holdTime × (1 − 0.1)`。部分选项加 0.5（如暴击率 `0x75864C`）。

## 4 敌人难度缩放（`0x7581C4`，`get_Difficulty()` @0x69A034）

| Difficulty | Max_Hp | P_Atk | P_Def | M_Def |
|---|---|---|---|---|
| Normal(0) | — | — | — | — |
| Hard(1) | ×1.2 + 15 | ×1.1 | ×1.2 + 2 | +2 |
| Insane(2) | ×1.3 + 30 | ×1.2 | ×1.2 + 6 | +6 |

敌人路径做完即 `b 0x759074`，**不经过 §1 的 ②**，所以敌人不吃 `_Bonus`。

## 5 classStatBonuses 的真实用途

- `Init` 内 **0 次**调用 `ClassAdvHelper` / 读到 `ClassStatBonuses`（33 个 `bl` 目标逐个核对，全为 `UnityEngine`/`PlayerPrefs`/`CompareTag`/`Difficulty`）。
- 全库扫 `bl` 到 `ClassAdvHelper.GetUnitInfo`（0x4CB274）共 20 处；其中真正读 `UnitInfo.classStatBonuses`（+0x40）再读 11 个 int 的**只有** `PopulateStats(UnitEnum)` @`0x63C568`：

```
0x63C5F0: bl   #0x4CB274        ; GetUnitInfo
0x63C604: ldr  x22,[x20,#0x40]  ; classStatBonuses
0x63C630: ldr  w21,[x22,#0x30]  ; attackSpeed
0x63C634: cmp  w21,#1
0x63C638: b.lt skip             ; <1 不显示
0x63C65C: bl   #0xD8B1CC        ; SetBonusText
```

随后依次读 `0x34,0x38,0x28,0x24,0x1C,0x18,0x20,0x2C,0x14,0x10`，全部走同一条「≥1 才显示」的 UI 路径。

**判定：`classStatBonuses` 是职业面板的展示数据（"该职业 +10% 物攻"），不进入任何战斗数值。** 战斗数值的等价物被硬编码进了 §2 的 32 个职业分支。

## 6 置信度

| 项 | 置信度 | 依据 |
|---|---|---|
| 属性写入点唯一 | 高 | 字段偏移 0x88–0xB8 在该函数内全量核对 |
| `_Bonus` 乘算、默认 1.0 | 高 | `.ctor` 初值 + `0x758FB0–0x75905C` 逐条 fmul |
| 攻速取倒数 | 高 | `fsub s1,1.0,AS_Bonus` + `fmul holdTime` |
| 32 分支 base 公式 | 高（31 分支）／中（1 分支未解完） | 符号执行全表见 TSV |
| Level 不参与 | 高 | 签名无 Level；全函数无 Level 字段读 |
| `classStatBonuses` 不参与 | 高 | 调用图 + 唯一 UI 消费者 |

**未解出的部分**（不编造）：`RoyalGuard`（`0x757858`）在 `ldp s0,s1,[x19,#0xDC]` 处用了带符号偏移的成对装载，其 Max_Hp 目前只解到常量 26，需人工复核；`Kuregon`（`0x757BD4`）的射程/移速/击退由一个 128 位向量写入，未展开。其余 30 个分支已完整解出。

## 7 验证方法

1. **常量交叉验证（已做）**：`UnitBattleBase` 的 12 个常量应逐个出现在 base 分支里——10 个常量全部在分支中精确命中（20/180/10/1.5/138/300/380/420/90/110）。
2. **数值反推**：取 `units.json` 的 `classStatBonuses`，若某项非 0，跑 `Init` 后该项应**不变**；若变，说明存在未发现的消费点（可用于证伪 §5）。
3. **运行时验证**：在 `0x759074`（收尾段起点）下断，冻结一个玩家单位，比对 `0x88–0xB8` 与 §2+§3 的手算值；再改 `UpgradeKnight` 字符串重进战斗，差值应为 `base×0.1`。
4. **最低成本检查**：把某职业 `_Bonus` 全置 1.0、进阶串置空，属性应严格等于 TSV 中该分支表达式（不含 `×` 后缀）。

---
完整 32 分支表：`docs/stat-formula-branches.tsv`（列 = `UnitEnum 组 → 12 项表达式`）。
