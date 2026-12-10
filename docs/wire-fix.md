# 接线修复：A3 设施↔招募 / A4 世界地图↔围城 / A5 终局输入

> 依据 `docs/restore-audit.md` §3 的 A3/A4/A5；规格 `docs/restore-upgrade-endgame.md`、`docs/economy-detail.md` §3。
> 本轮只改：`scripts/systems/{upgrade_facility,end_game}_system.gd`、`scripts/scenes/{upgrade_facility,recruitment,world_map,end_game}.gd`、
> `tests/test_{upgrade_facility,recruitment,end_game,wire_fix}.gd`、本文档。未改 battle/quest/siege/league/dungeon/battlethon/main_menu/game_hub，
> 未改任何 `data/*.json` 结构与数值。

## 0. 结论

| 审计 | 症状 | 现状 |
|---|---|---|
| A3 | 升级行政厅不解除森林/山地/城市招募锁定 | **修复**：设施存档键统一为 `upgrade_facility`，招募读同一键；旧键只读兼容并迁移 |
| A4 | 地图花金币直接 liberated、围城只写 `siege_points`、终局只读 `locations` | **修复（读取侧 + 地图写侧）**：已解放 = `locations[id].liberated`；终局读并集，围城攻占计入；围城写 `locations` 的两行 patch 交 lead 合入 |
| A5 | 名人堂/资源/难度恒 0；升级 /16、声望 完成/87 | **修复**：快照补齐 achievements/gold/kurestal/difficulty；分母改 41 / 12 / 10·12·13 |

新增 `tests/test_wire_fix.gd`（7 组断言：A3 系统链/场景链/迁移、A4 归属/围城契约/地图场景、A5 终局场景）。

## 1. A3：设施存档键单一事实源

- **事实源**：`SaveSystem.data["upgrade_facility"]`（与 PlayerPrefs `UpgradeFacilitySave` 同构，4 个 int）。
- **系统层收口**（`upgrade_facility_system.gd:32,343,359`）：
  - `state_from_save(save)`：读 `upgrade_facility`（Dictionary 或逗号串）→ 旧键 `facilities` / `upgrade_facility_raw`（只读兼容）→ 全未升级；
  - `write_to_save(save, state)`：只写 `upgrade_facility`，并 `erase` 旧键（读旧档写一次即迁移完成，**不双写**）。
- **调用方**：`upgrade_facility.gd` 的 `_load_state/_save`、`recruitment.gd` 的 `_facilities()`（:97）与 F1 调试键（:606）全部改走这两个函数；`day_loop_system.gd` 原本就是 `upgrade_facility → facilities` 的顺序，无需改动。
- **验证**：行政厅 Lv1（count 0）→ 森林/山地解锁、Lv2（count 1）→ 城市解锁。
  - `tests/test_upgrade_facility.gd`「save_key / recruit_unlock」；`tests/test_recruitment.gd`「facility_bridge」；`tests/test_wire_fix.gd`「A3 系统链」。
  - 场景链：招募场景 `_facilities()` 实读到 `admin=1` → 城市解锁；升级设施场景从旧键 `facilities` 入职读、升级后 `facilities` 键消失、`upgrade_facility.admin=1` 落盘（两组场景冒烟均断言）。
  - 实拍 `tmp/shots/wire_04_recruitment.png`：右上「设施 4」= 存档 `admin=3`；`tmp/shots/wire_03_upgrade.png` 底栏「可招募地点: 森林、山地、城市」。

## 2. A4：地图与围城共用一份领地状态

- **事实源**：`locations[id].liberated`（附 `source` = `map`/`siege`、`price_paid`、`day`）。`siege_points[id]` 保留为**战绩**（state/captured/天数/结果），不再承担「是否已解放」判定。
- **读取统一**（`end_game_system.gd:127-173`）：
  - `location_liberated(save,id)` = `locations.liberated` ∪ `siege_points.captured`（同一 id 只算一次，旧档兼容；lead 的 patch 合入后自然只剩 locations）；
  - `liberated_ids` / `territory_summary`（可按已知 14 个领地 id 限定范围）/ `location_source`。
- **世界地图**（`world_map.gd:118,169`）：刷新与购买判定都走 `location_liberated`；解放时 `mark_location_liberated(...,"map")` + `mirror_siege_capture(...,"map")`（镜像只补 captured/state=SIEGED/last_result，不覆盖围城记录其它字段）。已解放或围城已攻占的领地再点不扣钱（旧版 `siege_type=="sieged"` 的死判断已删除）。
- **终局**：领地统计改走 `build_snapshot → territory_summary`，所以**即使包围城的 patch 尚未合入，围城攻占也已计入评分**（`test_wire_fix`「A4 围城写 locations 契约」用 `SiegeSystem.resolve_siege` 真实产出 `captured`）。
- **待 lead 合入的写入侧 patch**（这两处不在本轮文件所有权内；围城结算已随 A1 收敛到 `game_state.gd`）：
  1. `scripts/autoload/game_state.gd` 顶部加 `const EGS := preload("res://scripts/systems/end_game_system.gd")`，在 `_writeback_siege()` 的 `points[pid] = r["state"]` 与 `SaveSystem.data["siege_points"] = points` 之间插入
     `if bool(r["captured"]): EGS.mark_location_liberated(SaveSystem.data, pid, "siege")`；
  2. `scripts/scenes/siege.gd::_quick_resolve()` 的 `_points[pid] = r["state"]` 之后、`_save()` 之前插同一段（F1/F2 调试直结路径）。
  合入后 `locations` 成为唯一写入口，并集读取按约定保留作旧档兼容。

## 3. A5：终局评分输入补全

`end_game.gd:_build_snapshot()` 只提供数据文件侧计数（14 个领地 id、成就总数 54），其余由 `EndGameSystem.build_snapshot(save, data, ctx)` 从存档组装（可 headless 单测）。

| 项 | 输入（存档键） | 满分 | 状态 |
|---|---|---|---|
| 领地和占领率 | `locations.liberated` ∪ `siege_points.captured` | 领地总数 14 | 围城攻占计入 |
| 设施升级率 | `upgrade_facility` + `classadv` | **41**（16 设施 + 25 职业升级） | `/16` → 41 |
| 任务声望点 | `quests.reputation{派系}.tier` 之和（0..3） | **12**（4 派系 × 3 档） | 完成数/87 → 声望/12 |
| 独特角色 | `recruitment_roster` 去重（`unique` 或 rarity=3） | **10/12/13**（随难度） | 不再用 total_units 占位 |
| 名人堂 | `achievements_state` 已达成数 | 成就总数 54 | 恒 0 → 有输入 |
| 资源 | `gold` + 680×`kurestal` | ≤500 | 恒 0 → 有输入 |
| 难度 | `save["difficulty"]`（int 或 "Normal/Hard/Insane"） | 0/1000/2000 | 恒 0 → 读档 |
| 时长 | `day`（28 天/月） | 1500（36 月内） | 不变 |

- `compute()` 结果新增 `difficulty_mode`，终局难度标签不再硬编码 Normal；百分比项明细同时显示原始计数与分母（领地分母显示领地总数，不再出现「57% 配 19」的错位）。
- 验证：`tests/test_end_game.gd`「build_snapshot」断言 3/4 领地（含 1 个仅 siege_points）、23/41、6/12、名人堂 37、资源 186、难度 1000、总分 6426、`missing_inputs` 为空；`tests/test_wire_fix.gd`「A5 终局场景」断言 Insane→13/2000、成就总数 54。
- 实拍 `tmp/shots/wire_01_end_game.png`：8/14 领地（含围城城）、18/41、8/12、3/13、20/54、资源 500、难度 2000、时长 1500 → **7920 分 C**，7 项全部非 0。

## 4. 验证

```
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_wire_fix.gd
$G --headless --path ... --script res://tests/test_{upgrade_facility,recruitment,end_game,world_map}.gd
```
全量 `tests/test_*.gd`：**27/27 通过**（含 battle-wire 并行合入的 `test_battle_wire` 与其修好的 `test_battlethon`/`test_dungeon`）。本轮改动前 25 个测试全绿，改动后仍全绿。

## 5. 遗留

1. 围城写 `locations` 的两行 patch 待 lead 合入（见 §2）。
2. 领地 value 是重制映射：原版 `GetTerritoriesCount` = 通关地下城数 + 空闲建筑数（full 16/18/19）；本实现用「已解放领地 / 14」，接地下城/建筑统计时需同步改 `build_snapshot`。
3. 独特角色、声望点两项的原版取值函数未导出，分别按 roster 去重与派系档位之和还原（medium）；导出后可改走显式存档键 `unique_characters` / `quest_rep_points`（已支持）。
4. 难度存档键由 A2 负责写入；未写时按 Normal（难度项 0 分）。
5. 成就自动触发（审计 B9）未做 → 名人堂项只在已有达成成就时非 0。
6. 直接启动 `world_map.tscn` 不走 boot、不加载 ContentDB（既有行为，经主菜单进入正常）。
