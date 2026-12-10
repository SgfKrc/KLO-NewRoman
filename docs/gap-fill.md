# 零散还原度缺口收尾（TP 上限 / 训练素材 / 地图 / 成就）

> 本轮只碰 `scripts/systems/day_loop_system.gd`、`data/{training,save_schema,league}.json`、
> `tests/test_{day_loop,day_loop_wire,training,training_wire}.gd`、`project/assets/scenes/`、本文件。
> 原则：**数据是资料，不编造**；读不到就写 `null` / `missing` 并给复现路径。

## 1. TP 上限：**15**（原推断 10 废止），加成是累加不是覆盖

### 证据（4 条独立）

| # | 证据 | 内容 |
|---|---|---|
| 1 | `dump.cs` `GoldManager` 字段 | `public static int iFullTP` (0xC)、`private int iBasedFullTP` (0x5C)、`private int[] iTPIncrement` (0x60) |
| 2 | `libil2cpp.so` `GoldManager..ctor` @0x5B0610 | `mov w8,#0xf` → `str w8,[x19,#0x5c]`：**iBasedFullTP = 15**；随后 `InitializeArray` 填 `iTPIncrement` |
| 3 | 同 ctor 的元数据 blob（global-metadata.dat @0x2EFDE6） | **iTPIncrement = [1,1,2,3]** |
| 4 | `AddDefaulValue` @0x5B1814 | `set_iGold(2500)` → `iKurestal=0` → **`set_iTP(15)`** → `iFullTP = 15`（新游戏满 TP） |

旁证：`raw/apk/unpacked/PlayerPrefs.decoded.txt` 实值 **FullTP0=15 / FullTP1=15 / TP0=15**；
Ruffle 实拍 `tmp/shots/orig/ingame_main_lobby.png` 顶栏 **15/15**。

### 上限公式（`GetMaxTP` @0x5B1A98 逐条反汇编）

```
FullTP = 15
       + 3   if TRAINING_1 已升级（IsUpgradeActivated(4) → IncreaseMaxTP(3)）
       + 6   if TRAINING_2 已升级（IsUpgradeActivated(5) → IncreaseMaxTP(6)）
       + sum(iTPIncrement[0 .. LeagueManager.league-1])   # [1,1,2,3] → 1/2/4/7
```

- 设施两级是**两次独立 `IncreaseMaxTP`** → **累加**（15/18/24），旧文档的「后级覆盖前级 3→6」是错的。
- 联赛层增量对应 stringliteral 0x1614800 的 "increased by capturing territories"。
- 例：新游戏 15；King's 层 + 训练满级 = 15+9+7 = 31。

### 改动

- `TP_BASE_FULL` 10 → **15**；新增 `TP_TRAINING_BONUS = {1:3, 2:6}`、`TP_INC_PER_LEAGUE = [1,1,2,3]`。
- 新增公开函数 `training_tp_bonus(save,ctx)` / `league_tp_bonus(save,ctx)` / `full_tp_max(save,ctx)`。
- `_full_tp()` 改为 基数 + 设施累加 + 联赛累加；**不再**读 `UpgradeFacilitySystem.effects().max_tp_bonus`
  （那里仍是覆盖式 3→6 语义，只影响显示，见遗留 3）。
- `data/save_schema.json`：currency 家族加 `tp_cap_model`（基数/加成/累计/新游戏值/6 条 evidence）。
- `data/league.json`：加 `tp_cap_by_layer`（每层上限 16/17/19/22，基础 15 未买设施时）。

### 测试

`test_day_loop_wire`：默认上限 10→**15**、跨月补满 10→15、训练 1 级 13→**18**、2 级 16→**24**；
新增断言：King's 层 `league_tp_bonus==4`、City 层 `==1`、`15+1=16`、`15+9+4=28`。
`test_training_wire`：跨月补满 10→15。

## 2. 训练项素材：立绘找到了，卡面图标确认缺失

- **找到**：`TrainingSpriteEnum`（TDI 4043）的 12 个训练项数组 = 训练立绘。APK 已把
  `Atlas/TrainingSprites/{basic,advance}/<enum>/` 图集拆成 **564 张独立 PNG（256×256 RGBA）**：
  `raw/apk/unpacked/textures/ui_trpr_training_sprites_<group>_<enum>_<tier>_<class>.png`，
  每项 **47 个变体**（t1/t2/t3/u_t2/u_t3 × 职业 k/w/t/a/m + t3 特殊职 + unq_android）。
  sprite 名与 `stringliteral.json` 的 564 条完全一致（high）。
- `data/training.json`：每项加 `icon_assets`（kind=`training_avatar`、sprite、变体模板、
  variants、source_file、target_path、`card_icon:null`）；`_meta.icon_assets` 记素材包与接线方式。
  `test_training` 新增 `item_icons` 断言（12 项命名与 `TraningEnum` 对齐、47 变体、card_icon 保持 null）。
- **仍缺**：原版训练场 6 个页签卡片的图标（握拳/书/舞者/泳者/马车）——
  APK 图集与 `data/ui_sprites.json` 里**没有**对应 sprite（全图集只有 3 个
  `ui_trpr_training_tab_advance_*` 页签名），它们是 SWF 矢量图形。见 §3 的 FFDec 限制。
- 接线（1 行 + 12 个文件，交 lead）：把 12 张 `..._t1_k_knight.png` 复制到
  `project/assets/ui/training/`，`training.gd` 卡片图标读 `icon_assets.target_path`。

## 3. 地图：**「原版彩色」这个前提是错的**

- Ruffle 实拍 `tmp/shots/orig/ingame_main_lobby.png` 的地图是**灰调手绘地形**（雪原白、大陆深灰），
  与 APK `MapAtlas` 同一张图；差异只在 45° 浅色斜纹遮罩 + 整体压暗。所以不存在「彩色素材缺口」。
- SWF 侧地图是**矢量 sprite**：`DefineSprite chid 60911`（Lobby 里实例名 `mapMC`），由
  `DefineShape 61100..61103`（填充色含紫 0x663399 / 橙 0xff6600 / 深灰 0x333333）与若干位图组成；
  `raw/swf/images/` 4844 张里**没有整幅地图位图**（最大 680×462 是 Premium 广告，不是地图）。
- **导出不可行（本轮）**：FFDec 11.3.0 需要 Java ≤17，本机只有 Java 21，
  `java -jar ffdec.jar` 直接 `Could not initialize class Configuration`（`setConfigurationFields` 反射失败）。
  因此**没有**导出彩色/矢量地图，如实报告。
- 斜纹遮罩：`raw/swf/images/60905.png` 是 `fog2MC` 的雾（灰 0.12、alpha 154），**不是**斜纹；
  全量扫 4844 张没有单色平行斜线 pattern（α 覆盖率 0.25–0.75 且低饱和的候选 = 0）→ 斜纹也是矢量。
- **已导出**：`project/assets/scenes/map_world_apk.png`（1420×1009，= `KloUi.MAP_RECT (0,1039,1420,1009)`
  从 `MapAtlas.png` 裁出，灰调手绘地图，来源 APK，置信度 high）。可直接给 `world_map`/`hub` 当独立贴图，
  省掉 2048² 图集。

## 4. `city_defended`：确认依赖 `EnemySiege`，保留 `wired:false`

- 成就侧已完备：C4「Defend five cities」(goal 5)、C5「Defend ten cities」(goal 10)，
  trigger `{event:"city_defended", kind:"count"}`，`goal_count` 来自 `PlayerPrefs AchManagerSave0C4/C5`（high）。
- 缺的是**触发源**。原版链路（`dump.cs`）：
  `SiegeManager.Type.EnemySiege = 1`；`SiegeManager.GetEnemySiegeDataList` / `InsertEnemySiegeData` @0x4E2ACC；
  `TklEventData{ eventName, state, siegeDuration, enemySiegeAverageStats, defendBuildingCount }`；
  `TklEvent.EventState.SIEGED` 表示"被围"。
- 重制侧现状：`SiegeSystem` 只有玩家攻城模型（`start_siege`/`resolve_siege`，`BattleType.siege=2`），
  `day_loop` 的 siege hook 只按 `state=="SIEGE"` 扫描结算日，**不区分敌我**；`data/siege.json` 已存
  `enemy_state_fields` 与 `siege_manager_types`，但没有敌方围城的生成/防守战斗。
- 结论：维持 `wired:false`（`achievements.json` `_todo` 已说明）。最小实现需要 4 步：
  ① 事件态机 `AVAILABLE→IDLE→SIEGE/SIEGED`；② 按 `enemySiegeAverageStats` 生成敌军（`UnitGenerator.GenerateUnitsEvent`）；
  ③ 防守结算（胜利 +1 次 `city_defended`）；④ `SiegeSystem` 增加 `defend()` 分支（本任务无该文件写权限）。

## 5. 测试与遗留

- **32 个 headless 测试全绿**（`bash tmp/run_tests.sh` → `TOTAL pass=32 fail=0`）。
- 修掉两处**既有**测试问题（都不是本轮逻辑引入，`run_tests` 的 grep 规则只认 `[TEST] PASS`，
  会把这些 SCRIPT ERROR 掩盖）：
  1. `test_training.gd::_test_stat_exp`：设施 ×2 时 `3×2=6` 恰等于 `req(6)=6`，实现会立即 +1 力并清零，
     旧断言却期望"经验留 6"。改为断言 `events.exp==6 / 力+1 / 经验清零`，实现无改动。
  2. `test_training_wire.gd::_test_league_scene`：读 `inst._labels["days"/"footer"]`，但 `league.gd`
     重做后已无 `_labels` 与设施摘要行（改为 `_status` 状态栏）。改为断言 `_status.text` 含「推进 1 天」。
- 全量脚本额外扫了一遍 **`SCRIPT ERROR` = 0**（不再有被掩盖的断言失败）。

遗留（交 lead / 其他文件所有权）：

1. `scripts/autoload/save_system.gd:195` 新档 `"tp": 10` 应改 **15**（`AddDefaulValue` `set_iTP(0xf)`），
   否则开局显示 10/15。
2. `scripts/scenes/training.gd::_tp_text()` 硬编码 `10 + UpgradeFacilitySystem.max_tp_bonus(...)`，
   与 hub 的 `DayLoopSystem._full_tp` 不一致（会显示 10/13/16 而不是 15/18/24）；
   改读 `DayLoopSystem.full_tp_max(SaveSystem.data)`。
3. `UpgradeFacilitySystem.effects().max_tp_bonus` 仍是覆盖式 3→6；建议改为累加 3+6，
   或标注"仅展示用"，避免别处再按它算上限。
4. 训练立绘复制 + `training.gd` 接线见 §2；斜纹遮罩需 Java ≤17 的 FFDec 或 shader 程序化。
5. 成就 `city_defended` 触发链见 §4。
