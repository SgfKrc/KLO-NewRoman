# 升级设施 / 终局 / 每日循环 还原报告

> 工程 `F:\sgfd8314\klo_remake\project`（Godot 4.7.2）。本轮**只写**三个系统与其数据/场景/测试，未改 `main_menu`/`world_map`/`game_state`/autoload/既有场景系统；日循环以 `dispatch()` + hooks 交给 lead 接线。
> 原则沿用 `docs/systems.md`：**只写材料里能读到的值**，读不到的写 `null` + TODO。

## 0. 交付物

| 类型 | 文件 |
|---|---|
| 纯逻辑 | `scripts/systems/{upgrade_facility,end_game,day_loop}_system.gd` |
| 数据 | `data/upgrade_facility.json`、`data/end_game.json` |
| 场景 | `scenes/{upgrade_facility,end_game}.tscn` + `scripts/scenes/{upgrade_facility,end_game}.gd` |
| 测试 | `tests/test_{upgrade_facility,end_game,day_loop}.gd`（全绿） |

## 1. 升级设施 UpgradeFacility

**一处关键纠正**：原版升级设施**不是** 5 座职业建筑（那是 `UpgradeClassManager`，存档键 `UpgradeKnight`…），而是 **4 条设施线 × 4 级 = 16 项** `UpgradeItem`：ADMIN / TRAINING / BATTLE / QUEST。

- **费用 [1500, 3000, 20000, 50000] Gold，四条线完全相同**。来源：APK `assets/bin/Data/9d0bda44…`（Lobby 场景）里 pid=7314 `UpgradeFacilityManager` 的 Unity 序列化字段 `admin/training/battle/questUpgradeCosts`，用 UnityPy 按 typetree 顺序解出；四条相同是原版数据本身，不做"修正"。
- **购买规则**（`GetUpgradeCost` @0x775014 / `Upgrade` @0x7764F8 反汇编）：`cost = costs[count + 1]`；`count >= costs.Length` 返回 false；满级返回哨兵 **999999999**（0x3B9AC9FF）。`count` 从 **-1** 起（存档实值 `-1,-1,-1,-1`），显示等级 = count+1。
- **存档**：`UpgradeFacilitySave` / `TempUpgradeFacilitySave`，逗号分隔 4 个 int（PlayerPrefs 实值 `-1,-1,-1,-1`）。
- **效果**（16 条 title/description 为 stringliteral 原文）：行政=解锁森林+山地招募→城市招募→领地收入 +20%→水晶双倍；训练=MAX TP +3→+6→解锁进阶训练→训练效果 ×2；战斗=围城战利 ×1.2→解锁职业升级→围城费用 ×0.8→解锁最终进阶；任务=解锁「荣耀之刃」→「暗影军团」→奖励提升→声望 ×2。
- **置信度**：费用/等级/存档 high；效果文本 high；数值 high（+3/+6/×1.2/×0.8/×2 均来自 dump.cs 常量或原文）；领地收益百分比 high、基数公式未导出；quest3 奖励倍率、battle3 天数缩减 **null（不猜）**。
- 实现细节：`upgrade()` 把扣款收口到系统层（原版 `Upgrade()` 本身不扣钱，扣费在 UI，语义等价）；MAX TP 加成按"后级覆盖前级"处理，避免臆造 3+6=9。

## 2. 终局 EndGame

- **触发**：`LeagueManager.ProceedNextLeague`（0x718C18）在层号越过第 4 层（King's League）时写 `LeagueComplete=1` 且 `TotalLeaguePassed++`；`CalendarManager` 持有 `isLeagueComplete` / `isEndGameResultShown` / `isEndlessModeEnable` 与 `EndGame` 物体。结算**只展示一次**（`EndGameResultShown`），之后走无尽模式。条件即 `league_complete && total_league_passed >= 1`。
- **任务书里的"120 天 / 好感度"未采纳**：dump.cs 与反汇编中未见对应判定（`QuestReputation` 是声望不是好感度）。标为**未证实**，不写进规则。
- **评级（`CalculateRating` @0x56C748 逐条反汇编）**：`score = 领地%×2000/100 + 升级%×2000/100 + 声望%×2000/100 + 独特角色比×1000 + 名人堂/资源/难度（权重未解出）+ max(0,月数-36)×(-2)`；`score>=10000` 先封顶 **9999**；阈值 **SSS≥9900 / SS≥9600 / S≥9300 / A≥9000 / B≥8000 / C≥7000 / 其余 D**；`Rating` 枚举有 E（7）但公式不产出（保留）。`duration_label` = 2.5/2.3/2.1/1.9/1.7/1.5/1.0。`GetPercentage` = `(int)(value/full*100)`。
- **置信度**：阈值/罚分/E 档 high；7 项统计项与字段映射 high；三项百分比 ×2000 与独特角色 ×1000 已解出（medium-high）；名人堂/资源/难度权重、各项满分基数 `null`。界面**如实显示"权重未导出（本版不计分）"**，总分标 `complete=false`。
- 场景统计项由 `SaveSystem.data` 组装：领地=liberated/14、升级=级数/16、任务=completed/87、独特角色=total_units/total_units（原版两字段未导出 → 只作占位）。

## 3. 每日循环 DayLoop

- **日历模型**：`CalendarManager` 有 年/月/周/日 与浮点 `currentDay`、整数 `days` 倒计时；`AddDay`（0x4C2294）里 `currentDay += iDay`、`days -= iDay`。`CheckDaysB4MatchUpdate`（0x4C4410）把 `(int)currentDay-1` 交给 `LeagueManager.AdjustDaysBeforeMatch`（0x71F88C，纯减法）。本实现取 `daysB4Match = base - (currentDay-1)` 的"剩余天数"语义（避免每日重复扣减），base=28。
- **28 天/月（4 周×7 天）**：原版未直接导出，但 `daysB4Match=28` 与 周/月结构同时成立，取 28；置信度 medium，标 TODO。
- **TP 按月刷新**（不是按日）：stringliteral 0x1614800「It will be refreshed monthly, and maximum TP can be increased by … upgrading training facilities」。上限加成来自升级设施 TRAINING_1/2。
- **训练曲线（APK 场景 pid=6381 `TrainingManager` 序列化实值）**：`trainingDays=[0,6,6,6,6,9,12,12,12,12,12,15]`、`trainingTP=[0,3,3,3,3,4,5,5,5,5,5,8]`（12 档）。设施 ×2 只放大"效果"，不减免消耗。
- **OnDayPassed 广播**：`CalendarManager.OnDayPassed(iDay)` 是 MulticastDelegate，订阅者含 `TklEventsManager` / `QuestManager` / `SiegeManager` / `BlackMarketController` / `LancerSpearmanController` / `TklEvent` / `EndGameControl`。本实现 `dispatch()` 按 `HOOK_ORDER = [event, siege, quest, training, league, endgame]` 调用外部 Callable，顺序置信度 medium。
- **游戏速度** `gameSpeed=[1.5,1.2,0.9,0.5]`（APK 场景实值）。
- **接入（lead 做）**：每回合 `DayLoopSystem.tick(cal, days, tp, full_tp)` 拿到月/周事件与 TP 建议；或 `dispatch(cal, days, hooks)` 一次性广播。系统不持有全局状态、不写存档；存档字段沿用 `SaveSystem.data["day"]`。

## 4. Ruffle 原版对照（能截到的部分）

Ruffle 可跑 `The-King's-League-Odyssey-cn.swf`，但进入 Lobby 需走完新游戏教程，短窗口内只稳定截到 3 层：

| 图 | 内容 |
|---|---|
| `tmp/shots/orig/r01_menu.png` | 原版主菜单（logo + 开始奥德赛 + 玩国王联赛一代） |
| `tmp/shots/orig/r02_after_start.png` | 首启声音开关层（开启/关闭声音） |
| `tmp/shots/orig/r05_hub.png` | 存档槽 3 格（新游戏 × 3） |
| `tmp/shots/restore_01_upgrade_facility.png` | 重制版升级设施（4 列 × 4 级、费用/效果/金币门槛） |
| `tmp/shots/restore_02_end_game.png` | 重制版终局（评级 D、7 项明细、权重未导出提示） |

**差异**：① 原版 `UpgradeFacility` / `EndGame` 面板**未截到**（需 tutorials 数分钟），两面板的文案与数值改用 stringliteral 原文 + MonoBehaviour 序列化数据对照，不靠截图猜；② 重制版用九宫格卡片 + 中文标题，原版是图集图标按钮（`ui_upgfac_upgtier_*` / `ui_endgame_rating_*`）；③ 原版中文 SWF 与 APK 英文文本混用，重制版统一中文，英文原名列在数据里备查。

## 5. 缺口（TODO）

1. **图集 sprite rect**：`AtlasUpgradeFacility.png`(2048²)、`EndGameAtlas.png`(512²) 已导入，但 `ui_upgfac_upgtier_*` / `ui_endgame_rating_*` 的 rect 未从 `assets/SpriteAtlases/*.bytes` 导出 → 场景暂用文字卡片。
2. **权重/基数**：EndGame 的名人堂/资源/难度权重、7 项满分基数；`difficultyTitle` 的 DifficultySetting 数值映射。
3. **设施效果作用点**：`IncreaseMaxTpUponUpgrade` 之外的收入/水晶/围城结算改写位置未逐一定位；quest3 奖励倍率与 battle3 天数缩减比例未导出。
4. **日历细节**：月长 28 天为推断；`GetDate` 串格式未解出（本实现用 `y/m/w/d`）；每周/每月"确切时刻"（AddWeek/AddMonth 的触发点）未反汇编。
5. **"120 天 / 好感度"** 未在原版代码中出现 → 未实现为通关条件。

## 6. 验证

```bash
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_upgrade_facility.gd
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_end_game.gd
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_day_loop.gd
```

三个新测试 ALL PASS；既有 13 个回归测试（battle/training/flow/unit_*/world_map/league/siege/quest/achievement/两个场景冒烟）全部 exit=0 通过。新场景 headless 直跑 exit=0（`resources still in use` 为已知良性 AudioBus 告警）。
