# KLO 玩法数据提取报告

> 数据模型以 `docs/il2cpp-spec.md` 为准；本报告只说明"这些值从哪来、置信度多少、还缺什么"。
> 产出：`project/data/{units,tiers,locations,save_schema,text_zh}.json`。
> 原则：**任何未在材料里读到的数值一律 `null` / `_confidence: "todo"`，不做估算补齐。**

## 1. 交付物与规模

| 文件 | 条目 | 大小 | 说明 |
|---|---|---|---|
| `units.json` | 64 职业 + 12 命名实例 + `_meta` | 74 KB | 覆盖 UnitEnum 全 64 项（骨架）；Archer 线 9 项详写 |
| `tiers.json` | 16 个顶层块 | 23 KB | 5 条线职业树 + 进阶规则 + 战斗常量/公式 |
| `locations.json` | 14 领地 + 10 辅助块 | 14 KB | 村庄 6 / 城镇 4 / 城市 3 / 首都 1 |
| `save_schema.json` | 14 个字段族 | 23 KB | 覆盖实解 980 个键 |
| `text_zh.json` | 671 个扁平键 + `_meta` | 36 KB | 108 成就 + 100 技能 + 297 名字/台词 + 地名/UI |

顶层均为 Dictionary（`ContentDB._load_json` 要求）。`units.json` 每条除 UnitInfo 原生字段外，另补 `name` / `desc` / `name_zh` 三个别名，让 `get_unit(id).name` 直接可用（原生字段 `displayName` / `description` / `displayName_zh` 保留为权威值，别名在 `_meta.field_aliases` 里声明）。

## 2. 六类数据的来源与提取方法

### 2.1 PlayerPrefs 存档（`save_schema.json`）

- **方法**：文本按 ` ;; ` 切段，逐段正则 `^(.*?) :: (.*?) :: (System\.(Int32|String|Single))$`，`re.S` 允许值内含换行（成就值是 10 行、Unit 是长斜杠串）。
- **实测 980 条，0 解析失败**；类型分布 Int32 584 / String 382 / Single 14。
- ⚠️ 与 `docs/apk-analysis.md` 记录的 964 条（580/370/14）差 16 条，差异集中在含换行的 String。以本次为准（0 失败）。
- 分槽方式是**键后缀**（`Gold0`/`Gold1`），不是前缀；`PlayerNameSaveGameSlot1/2`、`DifficultyGameSlot1/2` 这 6 个例外用 1-based。
- `Temp*` 是**前缀**（`TempGold0`），不是后缀——照搬做事务回滚时要注意。

### 2.2 领地（`locations.json`）

- 主源 `raw/swf/scripts/§_-RR§/§_-6R§.as`，混淆后的构造函数里 `this.§_-AZ§ = new Array(100,300,600,1500)` 等常量数组可直读。
- 14 个领地对象结构统一：`{LocName, Enemy[start,?,stats,"围城"], DIFF, ReqDay}`，DIFF 1-5、ReqDay 3/5/6（村庄/城镇→城市→首都递增）。
- `Enemy` 第 3 位从 25（Hilltown）线性递增到 150（Caldemount），疑为敌方总战力（对应 `UnitGenerator.GenerateUnits*` 的 `iStats`），**未确证**。
- 类型常量被混淆成 `VILLAGE=0 / 城市=1 / CITY=2 / CAPITAL=3`（`城市` 是 TOWN 的残留中文名），中文显示名取自 `§_-MU§ = ["乡镇","城市","城市","城堡"]`，索引 1、2 原文都写"城市"——已在 `text_zh.json` 里用 `location_type.1 = 城镇` 覆盖并保留 `_original`。

### 2.3 Archer 职业线（`units.json` / `tiers.json`）

**关键修正 1：Archer 类是 9 个，不是 22 个。**
```
TrainingAvatar_Archer_{T1, T2A, T2B, T3A, T3B, U_T2A, U_T2B, U_T3A, U_T3B}
```
全项目 `TrainingAvatar_*` 共 36 个（Knight 5 / Warrior 9 / Magician 9 / Archer 9 / Thief 4）。

**关键修正 2：`TrainingAvatar_*` 里的成员不是 ATTACK/WALK，是 13 个训练动作。**
`TRAVEL / SWIM / EQUESTRIAN / 狩猎 / SWORDPLAY / IDLE / CHESS / DEBATE / GYM / READ / DANCE / WRESTLE / §_-C4§`（`§_-C4§` 被混淆，语义 TODO）。真正的战斗动作在另一个包：

**`§_-KP§` 里 Archer 战斗类 56 个**：`ArcherT{2A,2B,3A,3B}[_U]_{ATTACK,DIE,HOLD,IDLE,KNOCKBACK,WALK,Sprite}`。
没有 `ArcherT1_*`——T1 的战斗动画缺失，已标 TODO。

**职业名映射（关键推断，medium）**：SWF 侧只有 `T2A/T2B` 代号，540 多个字符串里 grep 不到 `Ranger`/`Sniper`/`Javelineer`。但 il2cpp 的 `UnitEnum` 给了解剖结构：

| UnitEnum 顺序 | Tanner 类 | 推断 tier |
|---|---|---|
| Archer, Hunter, Ranger, Sniper, Sentinel | T1, T2A, T2B, T3A, T3B | 1,2,2,3,3 |

佐证：`Upgrade_Unit_3Archer` 的升级建筑叫**「哨兵尖塔」**，`Sentinel`=哨兵，与 Archer 线强关联。

**技能树是本次最硬的中文数据**：`§_-EY§/Upgrade_Unit_3Archer.as` 完整给出 5 级 × A/B 共 10 个技能标题+描述，价格 `[10,20,40,80,100]`（`§_-WE§.§_-7s§`），5 条职业线共用同一价格表。已原样落进 `tiers.json`，`text_zh.json` 同步一份。

**命名单位真实数值**：`§_-CS§` 用 `new §_-Ab§(jobClass, level, STR, AGI, INT, STA, name, dialogue)` 构造，签名从 `§_-Ab§.as:112` 读出。Archer 线拿到 2 个实例：Irvine（Ranger，L5/33/27/11/19）、Greg（Hunter，L5/24/39/7/20）。共 11 个实例 high 置信度。

### 2.4 职业树（`tiers.json`）

- 树的形状由 `UnitEnum` 分组推得，且被 SWF 的 36 个类独立验证：Knight 3（单线）、Warrior 5、Thief 2（**无 T1**）、Archer 5、Magician 5。
- 进阶费用/门槛来自 il2cpp 反汇编：T1→T2 花 **20 Kurestal**，T2→T3 花 **50**，`GetLevelRequiredFor()` 编译成常量 **5**。
- `advClasses[]` 的语义（只放直接下游还是含 T3）未反汇编消费方，标 TODO。

### 2.5 文本（`text_zh.json`）

四个来源：成就 108 条（英文原文，每条 10 字段，已拆到 `achievements.<code>.*`）、技能树 100 条、名字池 146 + 台词池 151（正则解析 `§_-CS§` 的 10 个大数组，含 `\n` 转义还原）、地名 14 组 + UI 文案。

### 2.6 与 il2cpp-spec 的对齐

`units.json` 已改用 `UnitInfo` 结构（displayName / unitCategory / currentClass / tier / advClasses / classStatBonuses 11 项 / description / quote / iconSpriteName / characterSpriteNames）。
**`classStatBonuses` 全部是 null**——这 11 项在 `ClassAdvHelper.infos[]`（Inspector 序列化），dump.cs 不展开。
SWF 的 `STR/AGI/INT/STA` 是 **Unit 实例四维**，不是 classStatBonuses，单独放 `swf_evidence.swf_stats`，两套不混用。

## 3. 置信度统计

| 文件 | high | medium | low | todo |
|---|---|---|---|---|
| units.json（含 12 实例） | 17 | 48 | 11 | 64 |
| tiers.json | 8 | 13 | 4 | 0 |
| locations.json | 18 | 2 | 2 | 1 |
| save_schema.json | 18 | 13 | 6 | 1 |
| **合计** | **61** | **76** | **23** | **66** |

`units.json` 那 64 个 todo 全是 `classStatBonuses`（64 个职业各一份），不是 64 个职业本身没数据。
职业条目本身：high 6 / medium 47 / low 11。low 的 11 个全是敌方与传奇单位（Bandit*/Black*/Drake*/GoldKnight/AndroidGuy/Windwalker 等）——它们的 unitCategory 与获取方式无从判断。

待办条目总数 198（units 93 / locations 43 / save_schema 38 / tiers 24）。

**校验状态**：5 个 JSON 全部通过 Python `json.load`；并在 Godot 4.7.2 headless 下用 `JSON.parse_string` 实测 PASS（units 77 条 / tiers 16 / locations 24 / text_zh 672，`get_unit("archer")`、`get_text("skill.archer.0.A.title")` 均取到值）。
⚠️ 复验注意：`--headless --script` 若遇到 `project/assets` 有新增图片未导入会长时间卡在导入阶段，不是 JSON 问题；清掉或等导入完成再跑。

## 4. 需要 lead 决策的 5 个点

1. **`advClasses[]` 放几层**：只放直接下游（当前做法）还是 T1 就列出全部 4 个 T3？
2. **`unitCategory` 冲突**：`UnitCategory` 顺序（Knight/Archer/Thief/Warrior/Magician）与 `ClassType` 顺序（Knight/Warrior/Thief/Archer/Magician）不同，units.json 目前用前者，需确认 Godot 侧用哪套。
3. **`BattlethonMatchNumber 0` 的键名含空格**（原版拼写错误），移植时是否清理。
4. **存档是否照搬 Temp/Actual 双份**，还是用 Godot 的原子写。
5. **`locations.json` 的 `Enemy` 三 int 语义**：需 Ghidra 反汇编 `UnitGenerator.GenerateUnitsEvent` 才能定，现在的 25→150 递增只能用"疑为战力"描述。

## 5. 缺口清单（按可补性排序）

**A. 只能靠更深反汇编/dump 补（Ghidra + il2cpp.h）**
- `classStatBonuses` 的 11 项 × 64 职业（`ClassAdvHelper.infos[]`，Inspector 数组）
- `UnitGenerator` 的 1D/2D 表（`unitAttacker`、`formation*`、`warriorTier2/3`、`statsLancer/Spearman/King`、`knightType…thiefType`）
- `LeagueManager.Initialization()` 的 `leagueAward[,]` / `matchAward[,]` / `rankingList[,]`
- `QuestRoyal.InitializeData()` 的 174 条任务表
- `KnockBackPosition` 的位移公式分支

**B. 材料内可再挖（本次未做）**
- `§_-WP§.as` 2.5 MB 的 `returnClassStats(param1..param5)`（718–8943 行）就是**等级成长公式**，被 8200 行平坦化代码包着，需写 push/pop 栈模拟器
- `§_-WP§` 构造函数 65–690 行的 `§_-Tn§` tier 映射（同样需栈模拟）
- `§_-6R§` 的 `§_-K0§`/`§_-FK§` 里 `§_-6J§=[500,1000,2000,5000]`、`§_-ZA§=[0,5,10,20]` 的语义
- `PlayerPrefs` 的 `Unit*` 18 段字段 ↔ il2cpp `Unit` 12 字段的逐列对齐
- `UpgradeXxx` 五段、`RecUnits*` 20 段、`SlotData*` 三段的结构含义

**C. 材料里根本没有（需从原版实机或线上资料补）**
- 全部单位的 `description` / `quote` 正文（SWF 只有 5 条线共 151 条通用招募台词池，没有逐职业描述）
- `iconSpriteName` / `characterSpriteNames` 的命名规则
- `Kurestal` 与 `TP` 的产出速率
- 120 天赛季的阶段划分（`_currentMapPhase` 无赋值点）
- 首都 Caldemount 为何不在 `TKLEventsManagerSave` 的 13 条里

## 6. 已推翻/修正的假设

| 原假设 | 实测 |
|---|---|
| SWF 有 537 个 .as | `raw/swf/scripts/` 实为 **129 个文件**（porting-plan 的 537 是 FFDec 全量导出数） |
| PlayerPrefs 964 键 | **980 条**（0 解析失败） |
| Archer 22 个类 | **9 个 TrainingAvatar + 56 个战斗类**（概念不同，不能相加） |
| TrainingAvatar 动作含 ATTACK/SHOOT | 实为 13 个**训练**动作；战斗动作在 `§_-KP§` |
| Thief 有 T1 | **无**；UnitEnum 只给 Thief/Assassin 两个，起始阶 T2 |
| Knight 有 T2A/T2B | **无**；单线 T1→T2→T3，UnitEnum 3 项 |
| `SaveGameCollector` 是存档系统 | il2cpp 确认是 EasyFeedback 反馈收集器，与存档无关 |

## 7. 复现

```bash
# 1) PlayerPrefs（980 条）
python -c "import re;raw=open('raw/apk/unpacked/PlayerPrefs.decoded.txt',encoding='utf-8').read();\
print(len([m for s in raw.split(' ;; ') if (m:=re.match(r'^(.*?) :: (.*?) :: (System\.\w+)\s*$',s,re.S))]))"
# 2) 技能树中文
grep -oE '(§_-G3§|UpgradeDesc[0-9]\.[AB]_(title|desc)) *= *"[^"]*"' \
  'raw/swf/scripts/§_-EY§/Upgrade_Unit_3Archer.as'
# 3) Archer 战斗类
ls 'raw/swf/scripts/§_-KP§/' | grep -c '^ArcherT'
```
