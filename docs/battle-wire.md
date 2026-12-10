# 战斗接线（A1 战斗接结算 / A2 难度系统）

> 对象：`project/`（Godot 4.7）。本轮只改「战斗 ↔ 各系统结算」与「难度」的接线，
> 不改数值公式、不改 `data/` 结构。审计条目见 `docs/restore-audit.md` §3 A1/A2。
> 验证：`tests/test_battle_wire.gd`（新增）+ 原有 25 份 headless 测试全绿。

## 1. 结论

- A1：`battle.tscn` 不再固定 5v5 演示，改为读「战斗上下文」装配敌方编成/数量/难度；
  任务、围城、联赛、地下城、Battlethon 的「直接结算」入口全部改为「进入真实战斗」，
  战斗结束后由 `GameState.apply_battle_result(win)` 按来源回调各自系统的 `resolve` 并写存档。
- A2：主菜单三卡选择 Normal/Hard/Insane（0/1/2），写 `SaveSystem.data["difficulty"]`；
  装配敌人时调用 `UnitStats.apply_difficulty`，玩家侧不缩放；战斗结束再把难度写回存档。
- 训练场仍是「演示战」（固定 5v5，+50/+10 金），保留旧行为以覆盖场景闭环测试。

## 2. 战斗上下文（A1）

`GameState`（autoload）持有 `battle_context`，两个入口：

- `goto_battle()`：清空上下文 → 训练场演示（旧行为）。
- `goto_battle_with(ctx)`：带上下文进 `battle.tscn`（各系统唯一入口）。
- `build_battle_context(source, params)`：装配上下文；`apply_battle_result(win)`：回写。

上下文字段：

| 字段 | 含义 |
|---|---|
| `source` | `quest`/`siege`/`league`/`dungeon`/`battlethon`/`training` |
| `return_scene` | 结算后返回的场景（training 为空 → 主菜单） |
| `difficulty` / `difficulty_name` / `difficulty_zh` | 难度 0/1/2 |
| `label` / `detail` | HUD 与结算板文案 |
| `seed` / `max_time` | 战斗随机种子 / 单场上限（测试可缩短） |
| `allies[]` / `enemies[]` | 已算好的战斗条目 `{unit_id,name,class_type,stats,level}` |
| `enemy_plan` | 编成计划 `{units,formation,stats,label,detail,seed}` |
| `meta` | 回写字段（qid / pid / match_no / dungeon_id+room …） |

`params` 中除保留键（`return_scene/difficulty/seed/max_time/label/detail/allies/enemies`）外全部进 `meta`。

## 3. 接线方式

| 界面 | 原动作 | 现动作（真实战斗） | 回写 |
|---|---|---|---|
| 任务 | 到期后「几天后完成」直接 `resolve_quest(...,true)` | 到期行变「出战」→ `quest` 上下文 | `QuestSystem.resolve_quest` + 金币/水晶/声望存档 |
| 围城 | 「结算」直接 `resolve_siege(...,true)` | 到期行「出战」→ `siege` 上下文 | `SiegeSystem.resolve_siege`（胜=攻占） |
| 联赛 | 「打一场（胜）/（负）」 | 单按钮「进入战斗」→ `league` 上下文 | `LeagueSystem.resolve_match` + bonus 奖励 |
| 地下城 | 「打一场（胜）/（负）」 | 「进入战斗」→ `dungeon` 上下文 | `DungeonSystem.resolve_room` + `PlayerExploreDungeon` 标志 |
| Battlethon | 「打一场（胜）/（负）」 | 「进入战斗」→ `battlethon` 上下文 | `BattlethonSystem.resolve_battle`（胜利只记账，回面板领取） |

调试用快速胜/负保留为 **F1（胜）/ F2（负）**，五个界面各有一份 `_quick_resolve/_resolve`，
不经战斗直接调系统 `resolve`（截图/手测用，与正式链路共用同一套存档写入）。

`battle.tscn` 结束流程：引擎 `result()` → 等 1.2s → `apply_battle_result(win)` → 结算板
（来源 · 难度 · 奖励 · 备注）→ 2.5s → `goto_scene(return_scene)`。

## 4. 难度（A2）

- 枚举与 `EndGameSystem.difficulty_index` 一致：`Normal=0 / Hard=1 / Insane=2`。
- 主菜单 `_build_difficulty()` 三卡（`Difficulty0/1/2`）；「开始游戏/继续游戏」把难度写进存档。
  Hub 顶部显示当前难度。存档缺字段时按 Normal。
- 装配敌人时对每个单位 `stats = UnitStats.apply_difficulty(stats, difficulty)`：
  Hard = HP×1.2+15 / P_Atk×1.1 / P_Def×1.2+2；Insane = HP×1.3+30 / P_Atk×1.2 / P_Def×1.2+6。
  玩家侧不吃缩放（与原版一致）。
- `apply_battle_result` 结束时把难度写回 `SaveSystem.data["difficulty"]`；终局评分侧
  `EndGameSystem.difficulty_index_from_save` 已读该键，`score.terms` 的难度项（0/1000/2000）随之生效。

## 5. 敌方编成

- 数值链：`data/unit_generation.json` 阵型池 `formations[formation][i]` → `UnitGenerator.get_class_id`
  → `generate_data`（四维，float32 复刻）→ `UnitStats.compute`（branch）→ `apply_difficulty`。
- 数量：`enemy_plan.units` 夹到 1..5（原版 formations 每行 5 个）；
  BOSS/普通房、联赛/竞技场对手由 `_enemy_plan` 决定。
- 玩家侧：`recruitment_roster`（招募编队，含 class_id/tier/level/四维）优先 →
  `SaveSystem.data["units"]` → `player_unit`；四维走 `UnitGenerator.get_stats_by_level`，上限 5 体。

## 6. 数据缺口（明确 heuristic，不冒充原值）

| 缺口 | 处理 |
|---|---|
| `quests.json.enemy_stats` 全为 null | `20 + quest.difficulty × 6` |
| 联赛对手强度曲线未导出 | `20 + general.strength × 5 + league_index × 10`，5 体 |
| 地下城每房间编成未导出 | `18 + dungeon.difficulty × 6 + (room−1) × 4`；BOSS 房 5 体、普通房 3 体 |
| Battlethon 每场对手曲线未导出 | `20 + streak × 6`，3 体 |
| 地下城无独立奖励 | 按原版只写 `PlayerExploreDungeon` 标志 |
| 围城奖励未导出 | `reward_missing`，界面明示未发放 |

## 7. 语义变化（需说明）

1. 任务到期不再自动成功：必须「出战」并打赢才发奖励；失败只消耗任务（记 `success=false`、无奖励）。
2. 围城「结算」改为「出战」：到 `siege_end_day` 后可出战，胜负决定攻占/保留。
3. 联赛/地下城/Battlethon 的胜/负按钮移除；胜负由战斗决定，F1/F2 仅调试。
4. `BattlethonSystem.to_save` 不落 `finished`，输一场写 `back_from=true`；面板重进时据此还原
   「本次会话已结束」（`battlethon.gd::_load_state`），否则刷新后可绕过重新入场。
5. 战斗奖励改由 `GameState` 统一发放（原先只加固定 50/10 金），训练场仍为 50/10。

## 8. 测试

`tests/test_battle_wire.gd`（141 checks）：难度存取/夹取、六来源上下文、同 seed 下的
Hard/Insane 缩放公式与玩家侧不变、五系统胜/负回写（含存档键）、各面板 `BattleButton`
存在且绑定 qid/pid、主菜单难度卡写档、Hub 显示难度、以及真实 `battle.tscn` 1v1 结束回写。
`test_battlethon.gd` / `test_dungeon.gd` 的交互链路同步改调 `_resolve(bool)`。

## 9. 遗留

- §6 的 4 条 heuristic 待原始数据导出后替换；`_enemy_plan` 是唯一改动点。
- 玩家进阶（tier）加成未接入装配（tier 加成表未导出）。
- 结算结果只在结算板展示一次，返回场景后从存档重建、不回显细项。
- 主菜单仍按单档存档实现难度卡（三槽/开场漫画属 B3，未做）。
