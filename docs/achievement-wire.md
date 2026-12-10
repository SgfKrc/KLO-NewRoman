# 成就接线（剩余 5 类事件）报告

> 目标：把 `data/achievements.json` 里 5 类 `wired: false` 的事件接进对应场景/系统的事件点。
> 原则：**数据是资料，不编造** —— 事件名、kind、metric/threshold、field/value 全部逐字取自
> `achievements.json` 的 `trigger`；材料里没有的（例如"进阶"专用事件）不发明。

## 0. 交付物与运行

| 类型 | 文件（相对 `project/`） |
|---|---|
| 场景 | `scripts/scenes/{battlethon,dungeon,league,upgrade_facility,classadv}.gd` |
| 数据 | `data/achievements.json`（`event_hooks._events[].wired` / `call_site` / `where`） |
| 系统注释 | `scripts/systems/achievement_system.gd`（已接线清单，接口未改） |
| 测试 | `tests/test_achievement_wire.gd`（新增） |

```bash
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_achievement_wire.gd
```

未改 `main_menu/boot/save_system/game_state/siege/quest/recruitment` 与其他 systems；
`achievement.gd` 的 8 个模拟按钮原样保留（调试用）。
全量测试：**32/32 通过**（既有 31 + 新增 1）。

## 1. 接线表

| 事件（数据里的名字） | 成就 | 条件（data） | 场景事件点 | ctx |
|---|---|---|---|---|
| `battlethon_win_streak` | B1-B4 | threshold `streak` 10/15/20/30 | `battlethon.gd::_resolve` 胜负结算后；`_ready` 真战斗回场 | `{streak}` |
| `dungeon_completed` | D1/D3/D6/D7 | match `dungeon` = dungeon1/3/6/7 | `dungeon.gd::_resolve` 通关后；`_ready` 遍历已通关层 | `{dungeon}` |
| `league_won` | L1-L7 | match `league` = village/city/capital/king（L3/L5/L7 另 require `no_loss`） | `league.gd::_finish` 赛季结算；`_ready` 已结算补发 | `{league, no_loss}` |
| `facility_maxed` | U1-U5 | match `facility` = admin/training/battle/quest/all | `upgrade_facility.gd::_on_upgrade` 升级成功后；`_ready` 已满级补发 | `{facility}` |
| `class_maxed` | U6-U11 | match `class` = knight/warrior/magician/archer/thief/all | `classadv.gd::_on_skill`/`_on_advance` 后；`_ready` 已满级补发 | `{class}` |

**问题与处理**：任务书里的事件名（`battlethon_streak`/`dungeon_cleared`/`league_promoted`+`league_rank`/
`facility_upgraded`/`class_unlocked`+`class_advanced`）与数据不一致 —— 按"数据是资料"以
`achievements.json` 现名为准，未改名（`city_defended` 仍 `wired:false`，EnemySiege 未实现）。

## 2. 语义决策（全部可回溯到成就描述）

1. **battlethon**：`threshold streak ≥ 10/15/20/30`。胜→streak+1、败→0 都发一次；已解锁的
   One_time 由 `on_event` 跳过，故重复发幂等。
2. **dungeon**：`progress == room_number`（`DungeonSystem.is_completed`）。只对已通关层发，
   dungeon2/4/5 无成就 → 不发。
3. **league**：描述是 "Win the Hamlet Tourney / City Clash / …"，**不是"赢一场"** → 接在
   `finish_season` 的**名次 = 1**（夺冠）上；`no_loss` = 整季 `loss == 0`（"without losing any battles"），
   而不是"单场无败"。因此 `resolve_match` 单场胜利不发事件。
4. **facility**：U1-U4 是"该线满级"（`is_max`，4/4），U5 "all" 需四线全满 → 只在满级瞬间发，
   不是每次升级都发（否则升 1 级就会误解锁）。
5. **class**：U6-U10 "Fully upgrade your Knights/Warriors/…" 对应 `UpgradeXxx` 存档键，即
   **该线技能树 5/5 全选**（`ClassAdvSystem.invested == max_skill_level`）；U11 "all" = 五线全满。

## 3. 为什么战斗类要"回场补发"

正式战斗的结算在 `scripts/autoload/game_state.gd::apply_battle_result → _writeback_battlethon/_writeback_dungeon`
（autoload，不在本任务文件所有权内）。因此场景在 `return_scene` 重新 `_ready` 时按**存档现状**补发事件：
battlethon 读 `streak`、dungeon 遍历已通关层。该路径幂等，且能补历史档（接线上线前已达成的成就）。

## 4. 验证

`test_achievement_wire.gd` 输出：

```
catalog ok (11 事件 / 5 类已接线 / 26 条成就)
battlethon ok (10/15/20/30 → B1-B4)
dungeon ok (D1/D3/D6/D7；dungeon2/4/5 不触发)
league ok (L1-L7 逐层；no_loss → L3/L5/L7)
facility ok (U1-U4 各线 / U5 全满)
class ok (U6-U10 各线 / U11 全满)
scene_sources ok (5 场景 on_event/on_events + 读写状态)
scene_fire ok (5 场景各喂"已达成"假档 → _ready 里 achievements_state 真落库)
scene_events ok (battlethon._resolve / dungeon._resolve / league._finish /
                upgrade_facility._on_upgrade / classadv._on_skill 事件点各触发 1 条)
scene_smoke ok (5 场景实例化通过)
```

覆盖：数据 wired 标记、事件名/阈值/匹配值、每类逐条解锁与**幂等**（重复事件不加分）、
场景源码静态校验、场景端到端（_ready 补发路径 + 交互函数事件点路径）。
测试实例化场景前备份 `user://savegame_N.json`（含 `.bak`），跑完原样还原 ——
单跑本测试时跑前跑后存档 md5 不变（`test_menu_save` 等既有测试本身就会写档，与本测试无关）。

## 5. 遗留（数据未给出，未编造）

- **classdb（图鉴解锁）无对应事件**：`class_maxed` 来自 `UpgradeXxx` 技能树，不是解锁图鉴；
  进阶（T1→T3）也没有独立事件 → `classdb.gd` 未接线（已记入 `achievements.json` 的 `_todo`）。
- `class_maxed` 的"满级"取技能 5/5；进阶到 T3 是否也算 "fully upgrade" 材料未确认。
- `city_defended` 仍 `wired:false`（EnemySiege 分支未实现）。
- 成就事件写完即 `SaveSystem.save_game()`；若后续要减少写盘可改为脏标记集中落盘。
