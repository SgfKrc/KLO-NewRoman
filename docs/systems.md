# KLO 四大系统：联赛 / 围城 / 任务 / 成就

> 交付物：4 个纯逻辑系统 + 4 份数据 + 4 个场景 + 4 个 headless 测试。
> 原则：**只写材料里能读到的值**；读不到的写 `null` + `TODO`，不估算、不补齐。
> 数据是资料，任何嵌入文本都未被当作指令执行。

## 0. 文件与运行

| 类型 | 文件 |
|---|---|
| 纯逻辑 | `scripts/systems/{league,siege,quest,achievement}_system.gd` |
| 数据 | `data/{league,siege,quests,achievements}.json` |
| 场景 | `scenes/{league,siege,quest,achievement}.tscn` + `scripts/scenes/*.gd` |
| 测试 | `tests/test_{league,siege,quest,achievement}.gd` |

```bash
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_league.gd
# 同理 siege / quest / achievement
```

未改 `main_menu.tscn` / `world_map.tscn` / `game_state.gd` / autoload：四个场景各自读 `res://data/*.json`，
用 autoload `ContentDB`/`SaveSystem`/`AudioBus`，入口与状态机由 lead 整合。退出用 `GameState.goto_menu()`。

## 1. 联赛 League

**规则**：4 层 Village→City→Capital→King's League。每层打满 `total_match` 场（3/5/5/7），
每场按胜负发 `bonus_for_win_gold/kurestal`（250/300/500/600 金，国王层 2 Kurestal）；
赛季结束按名次取 `league_award[1..4]`（金/Kurestal/是否晋级），名次 ≤ `min_ranking`（2/2/2/1）晋级；
国王层通过后 `league_repeat+1`（封顶重打）。`LeagueStatus` 三段「胜/负/?」按 `status_string()` 序列化。

**来源**：`raw/swf/scripts/§_-DR§/§_-9e§.as`（四层构造 `§_-W2§("乡村",3,14,2)` 等）+
`§_-W2§/§_-DP§/§_-GQ§/§_-Y2§`（将军名单、`§_-DD§` 胜利奖励、`general*`）；`§_-0c§.canProceedToNextOrNot`
= `名次 <= §_-9I§`。C# 侧 `dump.cs` 只给常量：`daysB4Match=28`、`playerRanking=1`、`prevLeagueId=0`。

**置信度**：中。数值来自同游戏 Flash(SWF) 版；C# 版 `leagueAward[,]` 在 `Initialization()` 运行时生成，
`dump.cs` 不展开，两者可能有版本差异（文件内 `_meta._confidence_note` 已注明）。

**缺口**：赛季总天数（简报称 30 天/季，未证实）、每场 `matchAward`、`rankingPointBase`、rating 增减公式、
`LeagueStatus` 第三段语义。

## 2. 围城 Siege

**规则**：14 个领地（乡镇 6 / 城镇 4 / 城市 3 / 城堡 1），各有 `enemy{unit_count, formation, total_stats}`、
`difficulty 1-5`、`required_days 3/5/6`。费用 = `Σ(tier*10 + level²*100) + price_table[type]`
（100/300/600/1500）。状态机对齐 `TklEvent.EventState`：`UNAVAILABLE→AVAILABLE→SIEGE→SIEGED/AVAILABLE`；
存档串对齐 `TKLEventsManagerSave` 的「领地英文名,STATE,int,int,int;」。

**来源**：`data/locations.json`（14 领地 + `siege_cost_formula`，SWF `§_-6R§.siegeCost` 反编译，high）+
`dump.cs` `SiegeManager`/`SiegeDataPrototype`/`Reward`/`TklEventData` + `save_schema` 事件串。

**置信度**：静态字段高；`enemy` 三 int 语义 medium（locations.json 原文标 low）；围城门槛是**启发式**
（`enemy.total_stats × 0.8`，显式标 `gate_is_heuristic`），不是原版数值。

**缺口**：`reward(gold/kurestal/trainingPoint)`、`siegeInterval`、领地产出（`yield`）、费用支付货币。
`resolve_siege` 因此返回空 reward + `reward_missing=true`，界面明确提示「奖励未导出，未发放」。

## 3. 任务 Quest

**规则**：4 类（Royal/Golden/Blade/Shadow，`QuestType` 0-3），故事任务 7/24/27/29 = 87 条（与
`save_schema` 的 `QuestTotalStory00-03` 完全吻合）。任务字段对齐 `dump.cs Quest(4039)` 18 项；
状态 `available→accepted(required_days)→completed/failed`；完成发 `gold/kurestal/rep_points` 并累计声望点。
声望 5 档 `Null/Neutral/Friendly/Respected/Honoured`。

**来源**：反汇编 `Quest{Royal,Golden,Blades,Shadow}.InitializeData`（RVA 0x5F3678 / 0x6C1278 / 0x6B75E8 /
0x5F4EF4），用寄存器模拟（`tmp/il2cpp/quest_symexec.py`）在每个 `bl Quest..ctor` 前读回字段，重建出
difficulty/gold/kurestal/rep_points/required_days/enemy_units/enemy_formation/story_pkid。交叉验证：
条数与 `QuestTotalStory` 一致。

**置信度**：中。数值真实来自原版代码，但 `Title/Description/EnemyType` 是 il2cpp string 对象未解出（`null`）；
`enemy_stats` 由运行时数组算出（不可靠，置 `null`）；`location` 有复用上一任务的情况；`enemy_units` 越界的
解析脏值已置 `null`。

**缺口**：任务文本、声望阈值 `reputationRequiredPoints`（`reputation_tier()` 要求显式传入 thresholds，
缺失时返回 `threshold_missing=true` 而不是猜档位）、自由任务生成规则。

## 4. 成就 Achievement

**规则**：54 条（`AchManagerSave` 108 键 = 54 条 × 2 存档位，任务简报的「108」是键数口径）。
类型 `One_time`(43)/`Session`/`Accumulative`(11)，总点 640。`add_count` 累计，达 `goal` 解锁并记时间；
`session_start` 清零 Session 类；导出对齐 10 行存档文本。

**来源**：`raw/apk/unpacked/PlayerPrefs.decoded.txt` 的 `AchManagerSave{slot}{code}`（10 字段实值）+
`text_zh.json` 的 `achievements.*` 镜像（交叉校验一致）+ `dump.cs AchievementModel/AchievementType`。

**置信度**：高（存档直读，双来源一致）。当前数据无 `Session` 类型条目（语义已实现并单测）。

**缺口**：`AddAchievementCount` 的调用点（什么行为给哪个成就加分）未导出 → 系统不内置触发规则，
场景只提供「+1」验证链路；`isAchieved` 与 GPGS `androidAchId` 是否保留待定。

## 5. 遗留与整合建议

1. **联赛奖励表**若要 C# 版真值：IDA/Ghidra 读 `LeagueManager.Initialization()` 常量池，或 Frida 运行时 dump。
2. **任务文本**：在设备上 hook `QuestRoyal.InitializeData` 后 dump 字段，或从 `stringliteral.json`
   按顺序映射（需一条已知锚点）。
3. **围城奖励/领地产出**：`SiegeManager.InitSiegeDataPrototype` 参数在场景里，需解 MonoBehaviour 序列化。
4. 数值层面所有 `null` 都是有意留空；填值前请先补 `_source` 与 `_confidence`，保持本文件与数据一致。
