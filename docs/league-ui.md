# 联赛界面还原报告（对阵 → 战斗 → 结算 → 排名表）

> 交付物：重做的 `scripts/scenes/league.gd` + `league_system.gd` 排名接口 + `data/league.json` 排名数据
> + 更新后的 `tests/test_league.gd` + 本报告。只动这五个文件，未改 game_hub / 其它 scenes / systems / autoload。
> 权威对照：`tmp/shots/orig/ingame_league_{match,match2,result,ranking}.png`（Ruffle 原版实拍）。

## 0. 运行与测试

```bash
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_league.gd
bash tmp/run_tests.sh          # 全量 32 个 headless 测试
```

结果：`test_league` 10 项 PASS；**全量 32/32 PASS**（含 `test_battle_wire` 的「联赛 BattleButton」接线断言）。

## 1. 重做映射（截图直读 → 实现）

| 原版（实拍） | 重制实现 | 素材 |
|---|---|---|
| 紫色大窗 + 顶部紫带 + 右上 ✕ | `WIN=(96,74,1088,536)` 紫窗（`#745AA0`）+ 34px 标题带（层名）+ `CloseButton`→`goto_menu` | 纯色块（原版无九宫格） |
| 内深灰面板 | `PANEL=(120,116,1040,404)` 深灰 + 3px 暗边 | 纯色块 |
| 左：蓝旗 +「你」+ 排位/评分 | `_player_flag()` 蓝旗叠白狮；`PlayerName/Rank/RatingLabel` | `ui_flag_ally_bg` + `ui_flag_ally_icon_01` |
| 右：对手名 + 红旗骷髅 + 排位/评分 | `OpponentName/Rank/RatingLabel`（右对齐）+ `ui_flag_common_enemy` | 同上图集 |
| 横贯面板的分隔线 | 2px `ColorRect`（`#8A857E`） | — |
| 「联赛记录」+ 两侧桂冠 | `RecordTitle` + 桂冠左右各取 `laurel` 的**左半/右半** region | `ui_league_announcement_laurel` |
| 1ST / 2ND BATTLE 紫带（下尖角） | `BattleTag` 文字 + `BattleTagBand` 底图 | `ui_league_nextopponent_record_matchinfo` |
| 三格记录 1/2/3 + 连接条，胜格金冠 | `RecordCell0..n`（`mark` meta：win/loss/empty/unknown）+ 连接条；格数 = 层 `total_match`（村 3 / 城 5 / 王 7） | `match01..10`、`wintab`、`losetab`、`connectors` |
| 底部整条紫「进行战斗」 | 直角 `WIN_BTN=(96,520,1088,90)` 条 + 透明 `BattleButton`；文字随状态变「进行结算 / 下一季」 | 纯色 + 透明按钮 |
| 结算页：旗帜 + 评分 1100 + 排名 1 +「好」 | `ResultHeadline/Subline`、两张紫卡（评分 `1000 → 1100`、`+100`；联赛排名 评分/排名）、「好」→ 排名表 | 蓝旗；紫卡用 `LabelBackground` 九宫格 |
| 排名表：4 行（排位/名字/胜利数/失败数/评分）+「下一个」 | `RankingTable` + `RankRow1..4_{rank,name,win,loss,rating}`；玩家行紫底、对手深灰底 | `ui_league_ranking_roster_ally_tier` / `_ai_tier` |

## 2. 数据与派生（不进存档的都不进）

- **评分**：`ranking.start_rating=1000`、`win_rating=100`、`loss_rating=50`（实拍逐值：胜 1000→1100、负 1000→950）。
  玩家评分 = `1000 + 胜×100 − 负×50`，**由存档 win/loss 派生**，不新增存档字段（避免与 save_schema 冲突）。
- **排名**：每层 `standings.rivals` 固定 3 名对手 + `result_by_round`（`W/L/-`；`-` = 该轮与本玩家对战，
  对手战绩取玩家该场结果的反面）。排序：评分降序 → 同分玩家优先 → 名字升序。对阵卡排位未入榜时用
  原版占位：玩家 99（榜外）、对手 0（未定）。
- **逐场记录**：`league.match_results = ["win","loss",…]` 由 `resolve_match` 逐场追加，供三格点亮；
  旧档没有该键 → 已打格标 `unknown`（不猜胜负），并由 `resolve_match` 补齐对齐索引。
- **置信度**：乡村层第 1 轮（玩家胜 OSMON、CHARLES 胜 MACK、MACK 0-1 950、OSMON 0-1 950）为**实拍直读**；
  第 2 轮起的对手互战、城市/首都/王层的名单与逐轮结果标 `low`（材料未给出，仅保证赛程自洽），见各层
  `standings._confidence`。

## 3. 流程与接线

对阵页「进行战斗」→ `_on_primary` → `_on_battle` → `GameState.goto_battle_with(build_battle_context("league"))`
（与旧版同一入口，未改）；战斗结束 `GameState.apply_battle_result` 回写 `SaveSystem.data["league"]` 并返回本场景，
`_ready` 读 `GameState.last_battle_result`（`source=="league"`）→ 直接进结算页 →「好」→ 排名表 →「下一个」→ 对阵页。
季节打满后主按钮变「进行结算」（按当前名次 `_finish`），结算后变「下一季」。调试保留：F1 快胜 / F2 快负、
窗口外调试行（推进 1 天 / 赛季结算第 1·3 名 / 下一季）、Esc 返回。原版对局页没有这些入口，故放在窗口外
（`DebugRow`），不侵入主视觉。

## 4. 截图对比

- 重制：`tmp/shots/league/league_{match,match2,result,ranking}.png`（1280×720，Godot viewport 直出）
- 并排：`tmp/shots/league/compare_{match,match2,result,ranking}.png`（左原版裁剪舞台区，右重制）
- 复现：`G --path project --script F:/sgfd8314/klo_remake/tmp/league_shot.gd --resolution 1280x720`

**逐项对齐**：双方旗帜/名字/两行数值、联赛记录标题与桂冠、1ST→2ND BATTLE 切换、三格 1/2/3 与胜格金冠、
底部整条紫按钮、结算评分 `1000 → 1100`（+100）、排名表 4 行数值（1 你 1/0/1100、2 CHARLES 1/0/1100、
3 MACK 0/1/950、4 OSMON 0/1/950）——与原版逐值一致。

**仍存在的差异**（有意/受限）：
1. 原版窗口是浮在 Lobby 上的模态；重制保留场景顶部 `Header`（紫色 `#4E3277`）+ 底部调试行/状态条。
2. 原版结算页左卡内容为空、旗帜旁有「!」图标；重制左卡写评分变化（`1000 → 1100` / `+100`），文字代替图标。
3. 原版第二场对阵页底部按钮是「好」（关闭窗口回 Lobby）；重制在同一位置按状态放「进行战斗 / 进行结算 / 下一季」，
   关闭窗口由右上 ✕ 承担（对局页需要继续打第 2 场）。
4. 原版排名表底部还有「◀ ● ▶」翻页条、「下一个」在其下；重制固定 4 行，省去翻页条。
5. 原版窗口更方（4:3 舞台 700×480），重制按 16:9 加宽（1100×536），比例不可能逐像素一致（见 `restore-audit.md` §1）。
6. 三格下标：原版对阵页小字无标签（图标+数字）；重制用「排位 / 评分」中文标签（可读性优先）。
7. 原版大数字体是粗衬线；重制沿用工程默认字体（C1 未解决）。

## 5. 测试（`tests/test_league.gd`，语义同步更新）

原有 6 项逻辑测试保留并通过；**新增 4 项**：
`rating_and_standings`（评分 1000/1100/950、4 行与实拍逐行一致、第 2 场排位 1/3、输场名次下降）、
`record_cells`（三格 win/empty、旧档 unknown、5 场层 5 格）、
`scene_structure`（对阵卡节点与文本、1ST/2ND/3RD BATTLE、三格 `mark`、结算 +100/−50、排名表 4 行数值与紫底、
城市层第 5 格存在且第 6 格不存在）、`BattleButton` 接线（`pressed` 连接 `_on_primary`、
`build_battle_context("league")` 能构造敌编成）。
说明：界面测试用内存 `SaveSystem.data["league"]` 摆存档，不写盘；`--script` 模式下不能直接引用 autoload 标识符，
故用 `root.get_node("SaveSystem")` 取。
