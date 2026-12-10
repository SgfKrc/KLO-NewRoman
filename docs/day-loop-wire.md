# 日循环接线报告（DayLoop → 各系统）

> 工程 `F:\sgfd8314\klo_remake\project`（Godot 4.7.2）。本轮只改 `scripts/systems/day_loop_system.gd`、`scripts/scenes/{training,league,siege,quest,recruitment}.gd` 的推进部分，新增 `tests/test_day_loop_wire.gd` 与本文件；未改其他 systems / data / autoload / game_state / main_menu / battle / ui。

## 0. 一句话

「推进一天」不再由各场景各自局部推进：统一走 `DayLoopSystem.advance(days, ctx)`，逐日按 `HOOK_ORDER = [event, siege, quest, training, league, endgame]` 广播并原地写回 `SaveSystem.data`，返回事件/资源/触发摘要。月长 28 天由反汇编**确认**（原为 medium 推断）。

## 1. 统一入口

```gdscript
DayLoopSystem.advance(days: int, ctx: Dictionary) -> Dictionary
```

- 旧签名 `advance(calendar: Dictionary, days: int)` 由同一函数分派（`test_day_loop` 与 `scenes/end_game.gd` 继续可用，语义不变）。
- **逐日循环**：每天一次 `dispatch(cal, 1, hooks)`，跨周/跨月在一日内精确发生（不是"推 N 天再补算"）。
- `ctx` 全部可选：`save`（通常 `SaveSystem.data`，Dictionary 引用语义 → 原地写回）、`calendar`、`facility_state`、`facility_data`、`league_data`、`base_full_tp`(10)、`xp_per_day`(50)、`base_days_before_match`(28)、`rng`、`hooks`（同名覆盖内置钩子）。
- 写回键：`day`、`calendar`（含对齐 PlayerPrefs `CurrentDate` 的 6 段串 `年/月/周/日/剩余天数/布尔`）、`tp`、`player_unit`、`league`(`days_left`/`days_b4_match`/`season_day`)、`quests`（`QuestSystem.to_save` 形态）、`recruitment`、`events`（存在时）。
- 返回：`date`、`events`（只含 week/month/year，日事件折叠为计数）、`months_passed`、`tp{before,after,full,restored,spent,month_refreshes}`、`resources{gold,kurestal,tp}`、`training{days,skipped,xp_gained,tp_spent,level_ups}`、`league{days_b4_match,declare_match,season_day}`、`siege{ready,sieging}`、`quest{advanced,ready}`、`recruitment{advanced,completed,window_closed,candidates}`。

## 2. 各系统映射

| 系统 | 每日动作 | 复用 |
|---|---|---|
| event | `save["events"]` 的 `days_left` 递减、过期回收 | `tick_events` |
| siege | 只读扫描：`state==SIEGE` 且 `current_day >= siege_end_day` → 报 `ready` | `SiegeSystem` 绝对天数 |
| quest | `active_quests` 的 `days_left` 递减，归 0 报 `ready` | `QuestSystem.advance_day` |
| training | ①已买训练天数：`DaysTrained+1`，结业置 `is_in_training=false`（不重复扣 TP）；②切片：`-1 TP`、`+50 XP × 训练设施倍率` | `advance_training` / `TrainingSystem.train_one_day` |
| league | 剩余天数 = `base - (current_day-1)`（夹 0），写回 `days_left`；`season_day+1` | `LeagueSystem.advance_day` |
| 招募 | 搜索倒计时 → 候选窗口递减 | `RecruitmentSystem.advance_days` |
| TP 月刷新 | 跨月当天补满到 `10 + 设施 max_tp_bonus`（不按日恢复） | `refresh_tp_monthly` |
| 终局 | 只读 `complete_one_league`/`total_league_passed` | — |

## 3. 场景接入

- **training**：`_on_train()` 先把 `_unit_state` 交给存档，调统一入口 1 天，再从 `SaveSystem.data.player_unit` 读回并刷新；文案带日期与升级数。
- **league**：`_on_day()` 先落盘当前赛季，推进 1 天后 `_load_state()` 重建（`days_left` 来自日历），状态行显示日期与剩余天数。
- **siege**：新增「推进一天」按钮（底部，`DayButton`）；推进后刷新 Day 与「可结算」领地提示；结算仍由场景调 `SiegeSystem.resolve_siege`。
- **quest**：`_on_advance(qid)` 先落盘任务状态，推进 1 天后重建 `_state`，再按 `is_due` 走原结算路径。
- **recruitment**：`_on_day()` 先 `_save_state()`，推进 1 天后 `_load_state()`；状态提示改用摘要 `completed/window_closed`。

五个场景的 UI 结构、控件键名与回调签名均未改。

## 4. 月长 28 天验证（反汇编复核）

`dump.cs` 的 `CalendarManager` 字段之外，直接反汇编 `libil2cpp.so`（`tmp/disasm_rva.py`，ARM64）：

| 证据 | 位置 | 语义 |
|---|---|---|
| `fmov s1,#7.0; fcmp currentDay,s1; > 7 → currentDay-=7; UpdateDate(); AddWeek(1)` | `AddDay` 0x4C265C–0x4C2688 | **1 周 = 7 天** |
| `currentWeek == 3 → DeclareNextOpponentOrLeague()`；`currentWeek >= 5 → currentWeek=1; AddMonth(1)` | `AddWeek` 0x4C4018–0x4C4044 | **1 月 = 4 周** |
| `currentMonth >= 13 → currentMonth=1; AddYear(1)` | `AddMonth` 0x4C466C–0x4C4684 | **1 年 = 12 月** |
| `daysB4Match = 28`（cctor）；`CheckDaysB4MatchUpdate` 在 `currentDay==1` 时直接 return，否则把 `(int)currentDay-1` 交给 `AdjustDaysBeforeMatch`；后者是纯减法 `daysB4Match -= iDays` | 0x4C4410 / 0x71F88C | 倒计时基准 28 |

**结论：7 × 4 = 28 天/月、336 天/年，置信度 high**（不再是 medium 推断），与 `daysB4Match=28` 一致。
澄清：原版 `currentDay` 是**周内日**（被 `-7` 归一到 1..7），对应本实现的 `cal.day`；`cal.current_day` 是累计序号（扩展，供存档与倒计时用）。`CheckDaysB4MatchUpdate` 的**调用时机**仍无法从反汇编确定（initialization / Update 均未定位），故"剩余 = base − 已过天数"仍是 medium。

## 5. 测试

`tests/test_day_loop_wire.gd`（headless，exit=0）覆盖 10 组：

1. 推进 1 天：日期 `1/01/1/2`、`save.day` + CurrentDate 串、−1 TP/+50 XP、联赛 27 天、空存档也推进日历、0 天拒绝。
2. 月长边界：28 天 → `1/02/1/1` 且跨月 1 次；27 天 → `1/01/4/7` 不跨月；56 天 → 第 3 月；336 天 → 第 2 年。
3. TP 月刷新：TP=3 推 28 天 → 训练 3 天、跳过 25 天、跨月补满 10、restored=10；27 天不刷新。
4. 训练：第 2 天升级、结业单位不自动训练。
5. 联赛：28→0 夹取、第 29 天 `declare_match`、不回负。
6. 任务：RequiredDays 3→0 报 `ready`。
7. 招募：5 天搜索完成 → 7 天窗口 → 清空。
8. 围城：绝对天数 Day3 报 `ready`。
9. 持久化：JSON 往返后 `day/calendar/tp/league` 一致，继续推进不漂移；无 `calendar` 键时由 `day` 反推。
10. 设施：训练 1/2 级 MAX TP 13/16（+6 覆盖 +3）、4 级每日 XP ×2、外部 hooks 覆盖且顺序仍按 `HOOK_ORDER`。

全量回归：`tests/test_*.gd` 共 25 个 headless 测试全部 exit=0（含既有 23 个 + 本测试；`test_battle_skills.gd` 为并行新增）。

## 6. 遗留

1. **招募候选窗口天数**：原版 `Rec*` 存档键没有该字段，`RecruitmentSystem.from_save_dict` 每次恢复都把窗口重置 7 天。统一入口与 `recruitment.gd` 用扩展键 `_window_days` 延续；扩到系统层需改 `recruitment_system`（不在本轮所有权）。
2. **TP 刷新与训练的当日顺序**：本实现在「钩子之后」刷新（跨月当天先结算训练再补满），原版 AddDay/AddMonth 内部顺序未反汇编 → medium。
3. **`CheckDaysB4MatchUpdate` 调用时机**未定位；比赛宣战/结算流程仍由联赛场景驱动，统一入口只维护倒计时。
4. **赛季总天数**（`league.json constants.season_days=null`）与围城奖励/领地产出仍未导出，未编造。
5. 训练曲线仍是切片占位（`XP_PER_DAY=50`），设施 ×2 只放大 XP；原版 `trainingDays/trainingTP` 的"买天数"模式已支持（`is_in_training + training_days_total`），但场景仍走切片模式。
6. 统一入口目前只接 5 个场景入口；战斗返回、地下城、Battlethon 的每日结算尚未经此入口（可选后续接入）。

验证命令：

```bash
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_day_loop_wire.gd
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_day_loop.gd
```
