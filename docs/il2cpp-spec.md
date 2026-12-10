# KLO（The King's League: Odyssey）IL2CPP 静态分析报告

> 目标：为 Godot 重写提供可读的 C# 结构与玩法字段，不含动态执行、不含外部下载代码执行。
> 环境：Windows；.NET runtime 6.0.11 / 8.0.28 已预装（无 SDK，Il2CppDumper net6 版直接可用，未额外安装任何运行时）。
> 工具：Il2CppDumper **v6.7.46**（`Il2CppDumper-net6-win`，GitHub release，经系统代理 127.0.0.1:7897 通过 Python urllib 下载），capstone 5.0.7（pip）用于 ARM64 反汇编。

## 1. dump 结果

命令：`Il2CppDumper.exe libil2cpp.so global-metadata.dat out`

```
Metadata Version: 24   Il2Cpp Version: 24
CodeRegistration : 0x1532160   MetadataRegistration : 0x15321D0
Done! Generate struct... Done! Generate dummy dll... Done!
```

| 项 | 数值 |
|---|---|
| 程序集（image） | 44 个 |
| 总类型 | 4,647（class 3,493 / enum 623 / interface 313 / struct 218） |
| 主程序集类型 Assembly-CSharp.dll | 1,095（TypeDefIndex 3610–4704） |
| 插件程序集 Assembly-CSharp-firstpass.dll | 442（3164–3609） |
| 方法（带 RVA 行，含 getter/setter） | 38,903 |
| 字段 | 15,876 |
| 字符串常量（stringliteral.json） | 10,435 |
| `RVA: -1`（无 native 实现，抽象/泛型共享） | 仅出现在抽象接口与泛型方法，游戏类全部有 RVA |

产物（`tmp/il2cpp/out/`）：`dump.cs` 7.7 MB / 221k 行、`il2cpp.h` 14.9 MB、`script.json` 20.4 MB、`stringliteral.json` 0.9 MB、`DummyDll/`（45 个 DLL，可 dnSpy 直接看）。

**结论：dump 完全成功，无加密、无混淆、无 metadata 截断。**

## 2. 关键类清单（Assembly-CSharp）

| 类 | TDI | 作用 |
|---|---|---|
| `ClassAdvHelper` | 4005 | 职业数据库：`static Dictionary<UnitEnum,UnitInfo> classAdvData`、`UnitInfo[] infos`（Inspector 序列化）、`GetUnitInfo`、`GetAdvUnitsUnitEnum`、`UpgradeTo`、`GetKurestalCost` |
| `UnitInfo` | 4006 | 职业条目：displayName、unitCategory、currentClass、**tier**、**advClasses[]**、iconSpriteName、characterSpriteNames、classStatBonuses、description、quote |
| `ClassStatBonuses` | 4007 | 11 项战斗属性（见下） |
| `UnitEnum` | 4048 | 64 个单位/职业枚举（T1 基础 5 类 → T2 → T3 → 传说/敌方/特殊） |
| `Unit` | 4045 | 单位实例：PkId、Id、SortingId、Name、Level、Salary、Rarity、Upgraded、IsInTraining、DaysTrained、TrainingType、IdleDays、STR/STA/INT/AGI |
| `UnitGenerator` | 3974 | 敌/友单位程序化生成（职业池、阵型、属性分配表） |
| `BattleManager` | 3945 | 战场装配、结算报告、奖励发放 |
| `UnitBattleManager` | 3961 | 单个战斗单位的实时战斗（HP/攻防/暴击/击退/治疗/溅射） |
| `UnitBattleBase` | 4046 | 战斗基础常量（唯一集中给出数值的地方） |
| `SaveLoadManager` | 4350 | 存档编排（Temp/Actual、多槽位） |
| `PrefsName` | 4037 | **全部 PlayerPrefs key（约 130 个）** |
| `QuestManager`/`BaseQuest`/`QuestRoyal` | 4322/4316/4326 | 任务（Royal/Golden/Blade/Shadow 四类） |
| `Quest` | 4039 | 任务行数据 |
| `AchievementManager`/`AchievementModel` | 3920/3925 | 成就 |
| `LeagueManager` | 4238 | 联赛（奖励表、排名、天数） |
| `TklEventsManager`/`TklEventData` | 4412/4407 | 月度事件/围城 |
| `SiegeManager`/`SiegeData` | 4372/4380 | 围城 |
| `DungeonManager`/`DungeonInfo` | 4081/4074 | 地下城 |
| `TrainingManager` | 4418 | 训练（trainingDays[]、trainingTP[]） |
| `BattlethonManager` | 3982 | 竞技场（battlethon） |

## 3. 玩法数据摘要

### 3.1 职业 / 单位

- `UnitCategory`：Knight/Archer/Thief/Warrior/Magician（0–4）；`ClassType` 同值顺序不同（Knight/Warrior/Thief/Archer/Magician）。
- `UnitEnum`（64）：Knight、Royal_Knight、Kurestal_Knight、Warrior、Lancer、Gladiator、Spearman、Berserker、Thief、Assassin、Archer、Hunter、Ranger、Sniper、Sentinel、Magician、Wizard、Cleric、Kurestal_Maiden、Bishop、UCrusader、UHero、ULancer、UGladiator、USpearman、UBerserker、UThief、UAssassin、UHunter、URanger、USniper、USentinel、UEnchantress、UPriest、UKurestal_Maiden、UBishop、BattleMage、Champion、Javelineer、Phantom、RoyalGuard、AbyssKnight、Archmage、Dragoon、Nightshade、Windwalker、AndroidGuy、King、First…FifthGoldKnight、BlackArcher、BanditArcher、BanditMage、BanditWarrior、DrakeBlue、DrakeRed、BlackKnight、BlackMage、BlackTemplar、BlackWarrior、Kuregon。
- **进阶链**由 `UnitInfo.tier` + `UnitInfo.advClasses[]`（`GetAdvUnitsUnitEnum` 直接返回该数组）+ `UnitGenerator.warriorTier2/Tier3/archerTier2/Tier3` 描述；`UpgradeTo(unit, to)` 只改 `Unit.Id/SortingId/Name` 并解锁 ClassDB 条目。
- `ClassStatBonuses`（`Init(string rawData)` 用 `%` 与 `:` 分隔解析）：physicalDefense、physicalAttack、magicDefense、magicAttack、maxHp、knockBackResistance、knockbackPower、movement、attackSpeed、criticalDamage、criticalRate。
- `Unit` 的属性 4 维：Strength / Stamina / Intelligence / Agility（`GetTotalStats()` 求和）；`PremiumUnit` 是 IAP 单位（ProductId、Price、SpecialAbility）。

### 3.2 战斗

`UnitBattleBase` 常量（dump.cs 原文）：
```
ratio=1  BaseHp=20  BaseMovementSpd=138  BaseCriticalRate=10  BaseCriticalDmg=1.5
BaseKnockBackPower=180  BaseKnockBackPower_Range=90
BaseArcherRange=380  BaseMageRange=300  BaseHealerRange=420
BaseArcherAttSpeed=90  BaseMageAttSpeed=110
```

状态机 `UnitBattleState`：idle=0、attack=1、moving=2、hold=3、knockBack=4、dead=5、shoot=6、loopHold=7（`UnitBattleManager.state` 为 int）。

`UnitBattleManager` 字段（偏移已核对）：Max_Hp(0x88)、P_Atk(0x8C)、P_Def(0x90)、M_Atk(0x94)、M_Def(0x98)、AtkRange(0x9C)、MovingSpeed(0xA0)、KnockBackPower(0xA4)、KnockBackReduction(0xA8)、KB_Speed(0xAC)、CriticalRate(0xB0)、CriticalDmg(0xB4)、AttackSpeed(0xB8)、holdTime(0xC0)、currentHP(0xCC)、heelingPower(0xD0)、STR/STA/INT/AGI(0xD8–0xE4)、iDodgeProbablity(0x144)、iDoubleShotProbablity(0x140)、iHealCountCap、iRegenFrameRate、isBeingBlast/blastPerc/isDoubleShot。

**反汇编确认的公式**（ARM64，capstone）：
- `CalculateHP(float opptP_Atk, int battleId)`：`dmg = opptP_Atk - P_Def`；`dmg > 0` 时 `currentHP -= dmg`，否则 `currentHP -= 1`（最低 1 点）；HP≤0 → `currentHP=0`、`state=5(dead)`、`isDead=true`。
- `CalculateHPMagic` 同构（M_Atk vs M_Def）。
- `GetCriticalRate`：`UnityEngine.Random.Range(1,100)` 与 `CriticalRate` 比较，命中则乘 `CriticalDmg`。
- `KnockBackPosition(opptP_Atk, opptKnockback_Power, battleId, isMagicalAtk, isRangeAtk, opptId)`：击退位移由攻击力与击退力共同决定，按 battleId 有职业特例分支。
- 战斗类型 `BattleType`：League0 / Quest1 / Siege2 / Lancer3 / Dragon4 / King5 / Dungeon6 / Battlethon7；`BattleManager` 为每种类型提供 `GenerateBattleResult*` 结算（金币/Kurestal/TP、排名、任务声望）。
- 单位生成 `UnitGenerator.GenerateUnitsQuest(iFormation, iUnits, iStats)` / `GenerateUnitsEvent` / `GenerateUnitsKing`：按阵型池（formationAtk1/2、Def1/2、Bal1/2）+ 职业池（unitAttacker/Ranger/Magician/Tanker/Healer/Thief、unitAttackerLowSP）+ 目标总战力 `iStats` 分配属性。

### 3.3 存档（重要更正）

- `PlayerPrefsX` 只有 `SetEnum<T>/GetEnum<T>` 两个泛型包装，**不是完整存档系统**。
- `SaveGameCollector`（TDI 3684）是 **EasyFeedback 的反馈表单收集器**，与存档无关（名字有误导性）。
- 真正存档：Unity `PlayerPrefs`（Android XML），key 全集在 `PrefsName`，按 `GameSlot` 分槽（slot 前缀拼接）。
- 关键 key：GameSlot / SlotOccupied / CurrentDate / League / PrevLeague / LeagueStatus / DaysLeftToBattle / BattleDate / CurrentMatch / TotalMatch / BattleType / BattleDays / TotalUnits / TotalRecruitedUnits / Unit / BattleUnit / TempDataExist / Gold / Kurestal / TP / FullTP / DaysB4Match / LeagueRepeat / UpgradeKnight|Warrior|Thief|Archer|Magician（进阶选择）/ ExpStamina|ExpStrength|ExpIntelligence|ExpAgility / UnitTraining / RecUnitsVillage|Forest|Mountain|City / RecRecruitmentDays|RecBaseRecruitmentDays|RecRecruitmentPlace / RecNumKnight|Archer|Warrior|Mage|Thief × Vill|Forr|Moun|City / QuestEventEnable|QuestEventDays|QuestEventQuestId / CompletedQuest / QuestDetails / QuestReputation / QuestReputationPoint / QuestMonth / QuestTotalStory / EventLancer* / Uni*Completed（Lancer/Spearman/Sage/Cleric/Ranger/Hunter/Thief/Boss×5）/ TutorialShown*（11 个）/ MapLocation / BackgroundId / IsMenuMusicOff / TotalLeaguePassed / RateUsShown。
- 存档流程：`SaveLoadManager.SaveTempData → SaveActualData → SaveToSlot(slot)`，各系统实现 `ISaveLoadAble { SaveData(bool isTemp); LoadData(bool isNewGame, bool isTemp); }`。
- `assets/PlayerPrefs.txt`（128 KB）是打包的存档样本，字节经 UTF-8 双重编码（Latin-1 回填后为 0x93/0xB7…，非简单 XOR，未解出）。

### 3.4 任务 / 事件 / 成就

- `Quest`（4039）：PkId、Id、Title、Description、Difficulty、Gold、Kurestal、RepPoints、Rewards、Requirement、Location、Unique、EnemyUnits、EnemyFormation、EnemyStats、EnemyType、RequiredDays、IsCompleted。
- `QuestType`：Royal0 / Golden1 / Blade2 / Shadow3；`Reputation`：Null-1 / Neutral0 / Friendly1 / Respected2 / Honoured3。
- `BaseQuest`：`int[] reputationRequiredPoints`、按声望分档的 6 个任务列表（total/story/event/neutral/friendly/respected/honoured）、`GetRandomQuest`、`GetEventQuest(pkid)`。
- `QuestRoyal.InitializeData()`（0x5F3678）硬编码构建任务表（常量池读值，含 +10 天、+3 等算式）→ 任务数值在代码中，不在数据文件。
- `TklEventData`（4407）：eventName、state、siegeDuration、enemySiegeAverageStats、defendBuildingCount；`TklEventsManager` 按 `OnDayPassed(days)` 推进，事件组 `TklEventGroup[] initEventGroups`。
- `AchievementModel`：achievementName/DisplayName/Description、achievementCount、achievementGoalCount、isAchieved、achievementPoint、type（One_time/Session/Accumulative）、achievedTime；`AchievementManager` 按 `DifficultySetting`（Normal/Hard/Insane）生成与持久化。

## 4. 数值表线索

**能直接读到的**：
- `UnitBattleBase` 12 个战斗常量（见 3.2）。
- 进阶费用（`ClassAdvHelper.GetKurestalCost` 反汇编，csel）：tier1→2 = **20 Kurestal**，tier2→3 = **50 Kurestal**，其余 0。
- `GetLevelRequiredFor(int tier)` 被编译为 `return 5`（进阶等级门槛 5，参数被优化掉）。
- `LeagueManager..cctor`：`daysB4Match=28`、`playerRanking=1`、`prevLeagueId=0`、其余静态置 0，`unitList=new List<Unit>()`。
- `ClassStatBonuses.Init(string)` 的分隔符为 `%` 与 `:`；`UpgradeClassData(string)`、`TklEventData(string)` 均从 raw string 解析（存档/表格序列化格式统一为分隔符文本）。

**dump.cs 看不到、需要动态/更深反汇编的**：
- `UnitGenerator` 的 1D/2D 表（unitAttacker、formation*、warriorTier2/3、statsLancer/statsSpearman/statsKing、knightType…thiefType）在 `UnitGenerator..ctor`（0x761290）用 `RuntimeHelpers.InitializeArray` + 常量池填充；`dump.cs` 只给字段名与偏移，值在 .rodata/元数据默认值中，dump.cs 不展开。
- `LeagueManager` 的 `leagueAward[,]`、`matchAward[,]`、`rankingList[,]`、`enemyRankingPoints[,]` 在 `Initialization()` 中运行时生成。
- `ClassAdvHelper.infos[]`、`classDesc[]`、`classQuote[]`：Infos 为 Inspector 序列化数组（在场景/prefab），desc/quote 为 string[] 字面量。
- 任务文案/单位文案：`stringliteral.json`（10,435 条）中含全部硬编码字符串。

## 5. 后续提取建议

1. **数值表**：用 IDA/Ghidra 载入 `il2cpp.h` + `script.json`，反汇编 `UnitGenerator..ctor`、`LeagueManager.Initialization`、`QuestRoyal.InitializeData`；在 .rodata（vaddr 0x1046000+）按 adrp 常量池取 int/float 序列。或 Frida hook 后运行时 dump 这些字段（最省力）。
2. **职业表**：从 Unity 场景/prefab 提取 `ClassAdvHelper` 的 `infos[]`（UnitInfo 全字段），配合 `classDesc/classQuote` 字符串；进阶链直接读 `advClasses`。
3. **存档**：以 `PrefsName` 的 key 全集为准设计 Godot 存档结构；槽位前缀 + Temp/Actual 双份是原版语义。
4. **战斗**：以 `UnitBattleBase` 常量为基线，把 `CalculateHP/CalculateHPMagic/GetCriticalRate/KnockBackPosition` 的反汇编作为公式规格；`BattleType` 8 类结算分别建模。
5. **挖掘顺序**：stringliteral.json（文案）→ 场景 prefab（Inspector 数组）→ .rodata 常量池 → 运行时 dump（兜底）。
