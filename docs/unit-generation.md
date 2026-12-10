# 单位四维生成（UnitGenerator）

> ARM64 静态反汇编（`libil2cpp.so` + capstone）与 `dump.cs` 交叉核对，无推测数值。
> 实现 `project/scripts/systems/unit_generator.gd`｜数据 `project/data/unit_generation.json`｜
> 测试 `project/tests/test_unit_generator.gd`（759 断言 headless 全绿）。

## 0 公式

四维不按等级算，而是把「目标总战力 `iStats`」按权重切开再 floor：

```
四维[k] = Mathf.FloorToInt( iStats × weight[classType][iStatType][k] )
k = 0:STR 1:STA 2:INT 3:AGI
```

- `GenerateData` @`0x762A1C`，`GenerateStatsOnly` @`0x763CE0`（同式）。
- `iStatType = Random.Range(0,3)`（`0x7626CC`）——**每单位随机三档**。
- `classType`：`UnitEnum`(0..63) → 表`@0x1049630`（值=`ClassType+3`）→ 表`@0x1049730`（→0..4）→ 5 张表。
- 取整是 **FloorToInt**（`0xCAE85C`），非四舍五入。
- C# 用单精度：double 下 `0.3*10=2.999…` 会 floor 成 2，故实现把中间值截断到 float32。

## 1 权重（常量池直读）

`UnitGenerator..ctor` @`0x761290` 有 12 次 `InitializeArray`(`0x83EBD4`)：GOT 槽 → `ScriptMetadata`
名(`$field-<hash>`) → `dump.cs` 的 `$ArrayType=N /*Metadata offset*/` → `global-metadata.dat` 字节。
5 张表均 `float[3,4]`（dims 取自 `0x10495F0=(3,4)`）。

| type | t | STR | STA | INT | AGI |
|---|---|---|---|---|---|
| knight |0/1/2|0.2/0.2/0.3|0.4/0.3/0.2|0.1/0.2/0.2|0.3/0.3/0.3|
| archer |0/1/2|0.4/0.3/0.4|0.1/0.16/0.15|0.1/0.14/0.15|0.4/0.4/0.3|
| warrior|0/1/2|0.4/0.3/0.4|0.3/0.3/0.2|0.1/0.1/0.1|0.2/0.3/0.3|
| mage   |0/1/2|0.1/0.1/0.1|0.2/0.2/0.3|0.4/0.5/0.3|0.3/0.2/0.3|
| thief  |0/1/2|0.3/0.4/0.3|0.3/0.3/0.2|0.1/0.1/0.1|0.3/0.3/0.4|

元数据偏移：`0x2EF9FE/0x2EFA2E/0x2EFA5E/0x2EFA8E/0x2EFABE`（各 48 B）。

⚠ `thiefType[1]` 权重和为 **1.1**（原版如此，字节与字段绑定均已复核；其余 14 组恰为 1.0）。
这是原版数据的不一致，不要"修正"成 1.0。

## 2 组队 / 进阶

`GenerateUnitsQuest(iFormation,iUnits,iStats)` @`0x76258C`：

```
for i in 0..iUnits-1:
  formationType = formations[iFormation][i]   # 表 @0x10493E8
  classId       = GetClassId(iStats, formationType)  # @0x762788
  iStatType     = Random.Range(0,3);  GenerateData(classId, iStats)
```

队形 `0:[0,0,0,1,2] 1:[0,0,0,1,1] 2:[3,3,3,0,4] 3:[3,0,0,1,2] 4:[3,0,0,2,4] 5:[3,3,0,0,4]`；
元素→池：`0`→(iStats<61?`[3]`:`[3,8]`) `1`→`[10]` `2`→`[15]` `3`→`[0]` `4`→`[10]` `5`→`[8]`。
`iStats≥60` 进阶：`3`→`[4,6]`随机 `10`→`[11,12]`随机 `8`→`9` `0`→`1` `15`→`16/17`。

`iStats` 来自 `Quest.EnemyStats`（`0x54`，`QuestManager.LoadQuestDetails` 写入 `iTotalStats`），
即**关卡配置写死的目标战力**。

## 3 等级路径

`RecruitmentListControl.GetStats` @`0x60E640`：

```
base = GenerateStatsOnly(classId, 20)              # 0x14
for i in 1..level-1: base += GenerateStatsOnly(classId, i + rarityBaseSP[rarity])
```

`rarityBaseSP=[10,11,13,15]`（`0x2A8`）。每级重新随机 iStatType，故同等级多次调用会不同（原版行为）。

## 4 验证与卡点

已验证：权重逐值一致、64 个 `UnitEnum` 全映射、floor 语义、float32 复刻、
精确值（knight t0@100=(20,40,10,30) 等）、四维和∈`[iStats·Σw−4, ceil(iStats·Σw)]`、
池/进阶分支、6 队形、等级序列 `20,16,17,18,19`。

**`unique_irvine` 反推失败（已穷举）**：目标 33/19/11/27（和 90）。穷举 5 类×3 档×iStats 1..1000，
及等级路径（delta 0..30）**全无解**。结论：`unique_*/premium_*/starter_*` 共 12 个命名单位来自
SWF/手工数据，**不走 UnitGenerator**，不能反推、也不编造；应作固定值直接进 `units.json`。

未解：
1. `unitLancer/unitSpearman/unitKing`（`string[9]`）字面量未定位（需 `ScriptString` 交叉）；
   配套 `statsLancer/statsSpearman/statsKing`（`int[5,4]`）已解出。
2. `GenerateUnitsEvent/King` 只还原到"从 `stats*` 取四维"，完整流程未逐条展开。
3. `warriorTier3/archerTier3` 已解出但未见于 `GetClassId` 使用（疑供阶级提升 UI）。

坑：新版 Il2CppDumper 的数组常量字段名是 `$ArrayType=N` 而非 `__StaticArrayInitTypeSize=N`，
只按后者 grep 会漏掉全部 5 张权重表；GOT 槽内容直接就是 `ScriptMetadata.Address`（在 bss，不可再解引用）。
