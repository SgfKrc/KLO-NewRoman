# 经济细节补齐：地下城奖励 / 招募（池·等级·工资·稀有度）/ 终局权重

> 本轮只补数据与系统层（`scripts/systems/{dungeon,recruitment,end_game}_system.gd`、
> `data/{dungeon,recruitment,end_game}.json`、对应 3 份测试），未改场景/autoload/game_state。
> 原则不变：**材料里读不到的值写 null + 证据，不估算**。全部结论可用
> `tmp/il2cpp/dis2.py <RVA> N 1 | python tmp/il2cpp/annot.py <file>` 复现。

## 1. 地下城奖励：**原版就没有**（置信度 high）

任务书假设「每层奖励未导出」，实际是「不存在」，三条独立证据：

| 证据 | 内容 |
|---|---|
| 结构 | `DungeonManager` 只有 `material/dungeonProgress/OnDungeonProgressChanged/loadingDone`；`DungeonInfo` 只有 mapType/state/boss 文案/difficulty/roomNumber/currentProgress/matchDescs/qRequirement/battleSceneBackground；`DungeonPanel`/`DungeonExploringPanel` 无任何 gold/kurestal/reward 字段 |
| 结算入口 | `BattleManager` 只有 `GenerateBattleResultSiege/Battlethon/League/Ques/EventLancerSpearman`，**无** Dungeon 变体；`ActivateReport`(0x5EAA70) 按 BattleType 查表（`[3,4,5,6,7,8,7,9]`，idx=table[t]-3），`Dungeon=6` → idx 4 → 0x5EAB20 直接 `ret`，一个面板都不激活 |
| 唯一落账 | `SetPlayerExploreDungeon`(0x5EC0EC) = `PlayerPrefs.SetInt("PlayerExploreDungeon", isVictory?1:0)`；键名见 stringliteral 的 `PlayerExploreDungeon` |

**实现**：`resolve_room()` 仍返回 `reward={}`/`reward_missing=true`，新增 `result_flag={key:"PlayerExploreDungeon", value:1/0}` 供上层如实回写原版标志位；`data/dungeon.json.battle_result`
记录 reward=null + 三条证据。副产品：stringliteral 里 **7 层各有一条** `Complete the X dungeon.` 文案（0x160D530..0x160D5C0），
但 `achievements.json` 只有 D1/D3/D6/D7 的编码 → D2/D4/D5 编码仍 `null`（已改掉旧数据里「D2/D4/D5 无成就」的错误说法）。

## 2. 招募（本轮修正 4 处旧结论，置信度 high）

**① 池 ≠ 候选等级。** `RecUnits{Place}` 是**该地点的可招募物种池**（UnitEnum id），来源是
`RecruitmentControl..ctor`(0x5FD1D8) 的 `InitializeArray` 常量块（global-metadata `$ArrayType=$field-` 默认值直读），
与 `save_schema` 实存样本**逐位一致**（连 city 那 21 段都对上，所以「20 段」不是硬规则）：

| 地点 | 池（年 1） | 构成 | 年 2 / 年 3 追加 |
|---|---|---|---|
| urban | 20 段 | Warrior×14 + Archer×6 | +[4,4,6,6,8] / +[8,4,4,6,6] |
| forest | 20 段 | Warrior×6 + Archer×14 | +[8,11,11,12,12,15,15] / 同 |
| mountain | 20 段 | Warrior×2 + Archer×4 + Magician×14 | +[8,16,16,17,17] / +[16,16,17,17] |
| city | **21 段** | Knight×5 + Warrior×5 + Thief×1 + Archer×5 + Magician×5 | +[1,1,4,4,6,6] / +[1,4,6,8,11,12,16,17] |

**② 槽位→职业不是 `slot%5`。** `UnitRandomrizer`(0x5FFDA0)：`n=min(numOfUnitIn{Place}, 池长)`，
随机取**下标**去重（去重的是 index，所以池内重复值变成权重、结果允许同职业重复）；`numOfUnitIn{Place}`（ctor 常量
0xD4/0xD8/0xDC/0xE0）= 村 **3**、林 **4**、山 **4**、城 **5** → 每轮抽 **3 / 4 / 4 / 5** 个（注意 0xD0 段是
`uniqueAndroidGuy=46`，不是村的数量；先前误读已修正）。`AddUniqueCharacter`(0x5FFF80) 先按
`recruitmentPlace` 把 `isUni*Enable` 为真的独特角色塞进结果，占掉的名额要从 n 里扣。

**③ 等级 = 年月 + 职业 tier（`GetLevel` 0x6091D4）。** `Split(CalendarManager.GetDate())` 的 [0]=年、[1]=月：
1810→1、1811→3、1812→5，月份 >6 再 +1，其它年份 6；tier∈{2,3} 的职业下限 5。
tier 来自 ctor 两张常量表（0x1047380 给 3/4/5 → 0x1047440 给 1/2/3），与 `data/units.json` 的 47 个 tier **0 冲突**。

**④ 工资（`GetSalary` 0x60941C，与 `Initialization` 0x606E68-0x606E9C 同式内联）：**
```
salary = (rarity*level + level*level + Random.Range(1,4)) * 100 + tier*1000      // rand ∈ 1..3
```
`Recruit`(0x60F070)：`Gold < unit.Salary` 就报错、够则扣该单位工资 ⇒ **招募付款 = 工资**（旧数据 `recruit_cost:null` 已修正）。
注意原版每次重建列表都重掷 rand 部分（同单位工资在 ±300 内浮动），本实现把 rng 做成可注入参数。

**稀有度**：`RarityEnum{Common=0,Uncommon=1,Rare=2,Unique=3}`（TDI 4041）、`ColorName.RarityCommon..Unique = 20..23`；
`rarityName[]`(0x2B0)/`rarityColour[]`(0x3C8) 是 Inspector 序列化数组（全库无写入点）→ **名称/颜色仍为 null**。
**原版没有「等级→稀有度」规则**：`iRarity` 是逐单位字段，`UpdateProfie` 尾部(0x60A230-0x60A30C) 从单位详情串
`name|dialogue|type|rarity|dialogueId` 的第 4 段 Parse 而来。因此旧实现的 `rarity_inferred`（按等级猜稀有度）已删除。

**unique 13 个**：ctor 常量（0xA0..0xD0）登记为 `ctor_value`；其中 `uniqueAndroidGuy=46` 恰好等于
`UnitEnum.AndroidGuy`，但同类值里 15/18 各出现 3 次（Cleric/Lancer/Spearman/Hunter/Champion/Javelineer 共用），
与 UnitEnum 对不上 → **语义未定**，只登记不参与规则；`isUni*Enable` 开关名与地点分发已写入数据。

## 3. 终局评级：7 项权重全部解出（置信度 high）

`EndGameControl.CalculateRating`(0x56C748) 逐条反汇编，得分式（各项 `fcvtzs` 截断）：

```
score = (int)(领地%/100*2000) + (int)(升级%/100*2000) + (int)(声望%/100*2000)
      + (int)(uniChar/avaUniChar * 1000)
      + (int)(已达成成就 / 成就总数 * 1000)                  ← 名人堂项
      + min(500, (int)((Gold + 680 * iKurestal) * 0.002))    ← 资源项（原样加）
      + {Normal:0, Hard:1000, Insane:2000}                   ← 难度项（原样加）
      + (int)(((max(0, 总月数-36) * -2) + 100) / 100 * 1500) ← 联赛时长项
score >= 10000 → 9999（0x56C9B4），再按 9900/9600/9300/9000/8000/7000 判 SSS..D
```
常量：0x1046334=2000.0、0x104632C=1000.0、0x1046330=0.002、0x1045CCC=**1500.0**、0x2A8=680。

**满分基数也一并解出**：领地 full = {Normal 16, Hard 18, Insane 19}（其它 13，value=通关地下城 + 空闲建筑）、
升级 full = **41**（16 设施 + 25 职业升级）、声望 full = **12**（`QuestRoyal.GetQuestRepForEndGameResult`）、
独特角色 ava = {10, 12, 13}；难度取自 `PlayerInfoManager.get_Difficulty()`。

**两处旧结论修正**：① 时长项不是「-2 分/月」，而是「36 月内满分 **1500**，之后每 1 月 **-30**」（`(m*-2+100)/100*1500`，
拖太久会转负）；② 理论上限 = 6000+1000+1000+500+2000+1500 = **12000**，所以 9999 封顶是必需的，不是保险。
`unknown_terms` 语义改为「权重未知项」（现恒空），缺输入改列 `missing_inputs`，`complete` 只表示权重是否齐全。

## 4. 未解项 / 交给别人（不编造）

1. 稀有度名称与颜色（Inspector 数组）、`unique*` ctor_value 语义、`RecNum*` 详情串的生成点。
2. Y2/Y3 池的触发点（`AddYear2Units`/`AddYear3Units` 的调用方）与 `RecruitmentDays` 浮点倒计时时序；编队上限（roster capacity）。
3. 场景层文案需要同步（不在本轮文件所有权内）：`scenes/end_game` 仍写「名人堂/资源/难度权重不会臆造」且时长行按
   「× -2」显示；`scenes/recruitment` 仍硬编码「工资 —（GetSalary 未反汇编）」、`scenes/dungeon` 仍指向已改名的
   `reward_todo`。系统层已提供 `salary`/`salary_range`/`duration.score`/`battle_result` 可直读。
4. 招募时扣工资、`PlayerExploreDungeon` 标志回写需要 SaveSystem/场景接线（本层只返回数值与标志，不写存档）。
5. EndGameAtlas 的 rank/helmet sprite rect 仍未从 SpriteAtlas 导出。

## 5. 验证

```
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_dungeon.gd
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_recruitment.gd
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_end_game.gd
```
三份全 ALL PASS（含 dungeon 场景冒烟）；工程 25 份 `tests/test_*.gd` 全量跑一遍 **0 失败**；
`scenes/{dungeon,recruitment,end_game}.tscn` headless `--quit-after 90` 无 SCRIPT ERROR。
