# 黑市 / 地下城 / Battlethon 还原报告

> 目标：以「素材/数据是资料、不编造数值」为原则，还原 KLO 原版三个系统。
> 所有数值要么来自反汇编/存档/AS3 真值，要么显式 `null` + `TODO`。

## 0. 交付物与运行

| 类型 | 文件 |
|---|---|
| 系统（纯逻辑） | `scripts/systems/{market,dungeon,battlethon}_system.gd` |
| 数据 | `data/{market,dungeon,battlethon}.json` |
| 场景 | `scenes/{market,dungeon,battlethon}.tscn` + `scripts/scenes/*.gd` |
| 测试 | `tests/test_{market,dungeon,battlethon}.gd`（逻辑 + 场景冒烟） |

```bash
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_market.gd
# 同理 test_dungeon / test_battlethon（每个都含 tscn 实例化冒烟）
```

未改 `main_menu/world_map/game_state/autoload/`现有场景与系统；三个场景各自读 `res://data/*.json`，
用 autoload `SaveSystem`/`GameState`，退出走 `GameState.goto_menu()`。**入口需 lead 在菜单/地图里挂**
（`goto_scene("res://scenes/market.tscn")` 等，本任务无权改 `game_state.gd`）。

自检：三份测试均「逻辑 + 场景冒烟」双通过；三个场景已在窗口模式实渲染截图
（`tmp/work/shots/ui_market.png`、`ui_dungeon.png`、`ui_battlethon.png`）确认布局不炸。
黑市场景默认走 Inspector 表（缺值 → 「报价不可用」并禁成交），点「切换参照表（Flash 版）」才用参照值。


## 1. 黑市 BlackMarket（置信度：机制 high / 数值 null）

**原版是什么**：反汇编 `BlackMarketManager` + `data/BlackMarketAtlas.png` 证实，黑市是
**金币 ↔ 库雷斯塔(Kurestal) 双向兑换**，不是物品商店：字段只有 `iGold/iCrystal`、`TradeState`
（`MoneyForCrystal`/`CrystalForMoney`）、5 个数量档、两阵营 `GoldenScale`/`ShadowCorps`、
声望 bonus。**没有任何 item / rarity 字段** —— 任务书里的「稀有度」在原版没有对应证据。

**规则（真值）**：
- 5 档（`Initialization()` 循环 0..4）；阵营决定哪一侧 bonus 更肥。
- 声望 bonus 硬编码表（反汇编 `CalculateReputationBonus` 0x4BA12C）：金鳞 `rep2→水晶+1, rep3→+2`、
  `金币 bonus = rep+1`；暗影 `rep2→金币+1, rep3→+2`、`水晶 bonus = rep+1`（`rep<2` 为 0）。
- 加成公式（反汇编 `CalculateBonus` 0x4BAA2C）：`bonus = floor(value × (iBasePercentage × bonusType) / 100)`，
  乘积 ≤ 0 时返回 0。
- 两张 bonus 表是**交叉**派生的（`bonusMoneyForCrystal ← iBonusCrystal`，`bonusCrystalForMoney ← iBonusMoney`），
  数据里如实记录。
- 限时：由 `TklEvent`（`EventTypes.BlackMarket = 8`）驱动，`BlackMarketController` 有
  `Unavailable(0)/Available(1)` 与 `interval`/`availableDuration`。

**缺什么（全部 `null` + TODO，界面照实显示「未导出」）**：移动版 `baseMoneyForCrystal` /
`baseCrystalForMoney`（Inspector `float[,]`）、`iBasePercentage`、`interval`/`availableDuration`、
`bMSelection` 的确切语义（样本 0）。UnityPy 只能读 404/5306 个 MonoBehaviour 的 typetree，取不到这些表。

**有据可查的参照**：同游戏 2013 Flash 版有黑市，AS3 真值（`§_-3A§/§_-Sj§.as` + `§_-Dk§.as`）：
金币→水晶 `800/3900/7500/14400/34000 → 1/5/10/20/50`；水晶→金币 `2/4/9/16/30 → 1000/2000/5000/10000/20000`；
周期 28 天、初始倒计时 7 天。写进 `data/market.json.reference_tables`，
系统需显式 `use_reference=true` 才用，界面标「Flash 参照表」——它是另一平台版本，**不冒充移动版数值**。

**UI**：左栏 `BlackMarketAtlas` 原图 + 阵营/声望/方向/档位控制 + 报价面板（付/得/bonus/来源），
缺表时给「公式自检」输入框（只验公式，不伪造价格）。

## 2. 地下城 Dungeon 1-7（置信度：high）

**数据**：`DungeonHelper.InsertData`（RVA 0x55768C）内联构造 7 个 `DungeonInfo`，
difficulty/roomNumber/背景/声望门槛/文案全部直读（il2cpp string literal 二级解引用）：

| # | 标题 | 难度 | 房间 | 背景 | 声望门槛 | 成就 |
|---|---|---|---|---|---|---|
|1|Chaos Caverns|3|3|QuestCave|无|D1|
|2|Misty Shroud|3|4|QuestJungle|shadow≥Friendly|-|
|3|Storm Legion|4|4|QuestJungle|blade≥Respected|D3|
|4|Vanquish Valley|5|5|QuestCave|blade≥Honoured|-|
|5|Justice Frontier|5|5|SiegeCity|royal≥Honoured|-|
|6|Dweller's Torment|5|5|QuestCave|golden/blade/shadow≥Honoured|D6|
|7|Truth And Dare|5|6|Catacombs|无|D7|

交叉验证：D1/D3/D6/D7 标题与 `achievements.json`（「Complete the Chaos Caverns dungeon」等）逐字一致；
D2/D4/D5 在成就表里本来就没有（`text_zh` 也只镜像 4 条）——三来源自洽。

**进度语义（反汇编确定）**：`-1` 未解锁；`0` 已解锁；`1..N` 打到第 N 房间；`== N` 通关。
`IsDungeonAvailable = (p < roomNumber) && (p >= 0)`（0x55B5A8 的 `b.ge` + bit31 测试）；
`IsDungeonCompleted = (p == roomNumber)`（0x555274 的 `cset eq`）；胜利时 `IncreDungeonProgressCount` 只 +1。
存档串对齐样本：`Dungeon1;-1|Dungeon2;-1|…|Dungeon7;-1`（7 段）。Dungeon7 通关后原版点亮
`completeKingNotification`（通关通知）。

**差异**：2013 Flash 版**没有地下城**。证据：SWF 二进制里 `Dungeon`/`Catacomb` 命中 0 次，
而同一文件 `Battlethon` 22 次、`BlackMarket` 9 次；537 个 AS3 脚本无 dungeon 类。
所以地下城**没有 Ruffle 原版截图可对照**，基线只能是移动版反汇编 + 素材图集。

**缺口**：每层通关奖励（`DungeonManager` 无奖励字段，`BattleManager` 也没有
`GenerateBattleResultDungeon`）→ `resolve_room()` 返回 `reward_missing=true`，界面明说「未发放」；
每场敌人编成（`UnitGenerator.GenerateUnitsQuest` 的 `iStats/iUnits` 由任务侧传入）、
解锁条件的数值（`DungeonInit.condition` 只是 enum，实际触发在成就/事件回调）。

**UI**：左栏 7 层列表（进度/通关态），中栏标题/难度星/BOSS/逐场文案/BOSS 台词/声望门槛/关联成就，
右栏 `DungeonAtlas` + `Dungeon{N}Atlas` + 场景图（按 `battleSceneBackground` 映射
QuestCave→quest_cavern、QuestJungle→quest_forest、SiegeCity→citysiege_city、Catacombs→catacombs）。

## 3. Battlethon 竞技场（置信度：high）

**奖励公式（反汇编真值）**：`BattleManager.GenerateBattleResultBattlethon`（0x5EC1B8）里
`n = 当前连胜`，`gold = 100 + 100·Σi`，`kurestal = 1 + 0.2·Σi`（`i=1..n`，`fcvtzs` 截断）；
常量 `.rodata`：0x103D624 = `100.0`、0x104631C = `0.2`。`BattlethonPanel.GetResource` 与
`BattleManager.GetResource` 是同一个 `init + incre·Σi` 循环，互为佐证。
边界：`n==0 → 0/0`（0x5ECAC4）；`n<0 → 100/1`（0x5ECAD0）。
档位示例：1→200/1、3→700/2、5→1600/4、10→5600/12、15→12100/25、20→21100/43、30→46600/94。

**连胜规则**：胜 +1（`OnClickButton` 显示 `count+1`）；输一场清零（面板原文 *your winning streak is
lost once you lose*）；中途离开也清零（`ApplyCloseBattletthonPanel` → `set_BattlethonBattleCount(0)`），
但已赢到的奖励仍可领取（面板 *collect the rewards at the counter*）。
**成就**：B1 Decathon=10、B2=15、B3=20、B4=30（`achievements.json`，One_time）。
**月度**：`LastBattlethonMonth` 跨月重开；`BattlethonMatchNumber `（原版键名**含空格**，保留 legacy 映射）；
`BackFromBattlethon` 样本 `-1`。

**差异**：Flash 版公式是**线性** `gold = 200n`、`kurestal = 1+round(0.2n)`（`§_-3A§/§_-3S§.as`：
`§_-1U§=200`、`§_-aV§=0.2`）。同一 n 差距很大（n=10：Flash 2000 vs 移动版 5600）——
移动版改成「累进」，正好对应面板文案 *the more you win, the more you get*。实现采用移动版，Flash 版
存 `data/battlethon.json.flash_reference` 供对照。

**缺口**：每场对手强度曲线（`UnitGenerator.GenerateUnitsBattlethon` 表）、月度重置的精确时机、
`bestBattlethonMatchRecord` 的写回点、`BackFromBattlethon = -1` 语义。

**UI**：左栏 `BattlethonAtlas` + 连胜/场次/已赢/最佳；中栏逐场奖励表（1..10 与 11..15）与成就表；
右栏面板原文文案（INIT/VIC/LOST_DESC）。

## 4. Ruffle 截图对照

- 已跑通原版 SWF（`tools/ruffle/ruffle.exe` + `tmp/ruffle_nav.ps1`，PrintWindow/CopyFromScreen 截图），
  截图落在 `tmp/work/shots/`（`hub1/hub2/s1/s2`＝标题与开始菜单、声音开关）。原版 Flash 主菜单只暴露
  「开始游戏 / 开启声音」，本轮**未能进入城市场景**，因此没拿到黑市/竞技场**界面**截图。
- 替代证据（可复核）：
  1. SWF 二进制字符串计数：`Battlethon` 22 次、`BlackMarket` 9 次、`Dungeon`/`Catacomb` **0 次**；
  2. AS3 可读返回值表：黑市 5 档双向兑换（上节）、Battlethon `200·n` 线性奖励；
  3. `raw/swf/texts/61114.txt` = `BATTLETHON`；`62012.txt` 的失败台词与移动版
     `LOST_FIRST_MATCH_DESC` 逐字相同（仅移动版多 `Until next time!`）→ 两版同源。
- 差异结论：**地下城 = 移动版专属**（Flash 无 dungeon 类/无文案/无字符串）；
  **黑市与竞技场两平台都有但数值不同**（黑市 Flash 有明确档位表、移动版表未导出；
  竞技场 Flash 线性、移动版三角累进）。
- 未能截到的部分（如实记录）：黑市面板、Battlethon 面板、任何移动版 UI —— 移动版是 Unity IL2CPP，
  场景在 `.assets` 里且 UnityPy 只能读 404/5306 个 MonoBehaviour 的 typetree，无法取 Inspector 表。


## 5. 总缺口（TODO）

1. 黑市：移动版 `baseMoneyForCrystal`/`baseCrystalForMoney`/`iBasePercentage`/`interval`/`availableDuration`、
   `bMSelection` 语义 —— 需 Frida 运行时 dump 或解 MonoBehaviour typetree。
2. 地下城：每层通关奖励（金/库雷斯塔/单位）、每场敌人编成、解锁条件数值。
3. Battlethon：对手强度曲线、月度重置实现细节、最佳纪录写回点。
4. 三者的中文文案：原版移动版文案在 `stringliteral.json` 与 Inspector 数组里，未导出。
