# 围城界面还原（第二轮）：14 行列表 → 原版单领地弹窗

> 权威对照：`tmp/shots/orig/ingame_siege.png`（Ruffle 原版实拍，700×480）。
> 只动 `scripts/scenes/siege.gd`、`scripts/systems/siege_system.gd`（仅新增 `monthly_yield`）、
> `data/locations.json`（village_01 的 `yield`）、`tests/test_siege.gd`、本文件。
> `data/siege.json`、`game_hub`、其它 scenes/systems/autoload **未改**。

## 0. 运行与测试

```bash
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_siege.gd
bash tmp/run_tests.sh        # 全量 headless：32/32 PASS
```

`test_siege` 新增逻辑组 `monthly_yield` 与异步「界面结构冒烟」：14 张领地卡、进入即弹窗、
领地名/难度星/角色/开销/需要时间/月收益文本、切领地（城堡 5★/6 DAYS/−1610）、未开放与围攻中按钮态、
关闭回列表。**全量 32/32 PASS**（`test_battle_wire` 的「围城出战按钮」仍满足：列表卡保留 `BattleButton`）。

## 1. 重做映射（实拍 → 实现，1280×720）

列表视图：14 张领地卡（2 列 × 7 行，`Card_<pid>`），点击 → 单领地弹窗（`Dialog` 800×500 @ 240,104）。
有 AVAILABLE 领地时进入界面即自动弹出第一处（原版是从地图点领地直接进弹窗）。

| 原版实拍 | 重制实现 |
|---|---|
| 紫色标题栏 + 右上 ✕ | `DlgTitleBar` h40（`#8A6BAE` 实色）+ 左侧两条装饰点 + `DlgClose` |
| 左：领地缩略图（暗城墙底 + 金色村镇图 + 右下城堡徽记） | `DlgThumb` (20,46,250,282)：`ui_siege_siegeimg_img` 城墙底纹 + `DlgCastle` + `DlgSigil` |
| 缩略图按状态变色（紫/金/红） | `ui_siege_cityicon_{village,town,city,castle}_{idle,av,us}`：未开放紫 / 可围城金 / 围攻·已占红 |
| 右上「!」+ 细分隔线 | `DlgBang` + 2px 分隔线 |
| 「难度 : ★☆☆☆☆」 | `DlgStars` 5 颗（`ui_quest_questinfo_info_diff_star_on/off`），亮星数 = `difficulty` |
| 「角色 : ⚔ ATTACKER」 | `ui_siege_siegeinfo_role_attacker` + `DlgRole`（我方攻城固定 ATTACKER） |
| 「攻城开销 : 💰 -210」 | `ui_league_resource_money_big` + `DlgCost`（值 = `SiegeSystem.siege_cost`，取负显示） |
| 「需要时间 : ⏳ 3 DAYS」 | `ui_quest_questinfo_info_timereq_icon` + `DlgDays`（`required_days`） |
| 分隔线 + 「HILLTOWN」 | 分隔线 + `DlgName`（`name` 的英文主名大写，非列表里的「Hilltown 乡」） |
| 「💰 +400  💎 +2  🏳 +1  / 每月」 | `DlgYieldGold/Crystal/TP` + `DlgYieldPerMonth`（图标 money/crystal/kurestal） |
| 底部「后退」「遭遇 💰 -210」 | `DlgBack` / `DlgChallenge`（遭遇 = 开始围攻；围攻到期变「出战」进真实战斗） |

底部按钮文案随状态：`遭遇 -cost`（可围城）/ `未开放（等月度事件）` / `金币不足（需 N）` /
`围攻中 · 第 N 天可结算` / `出战` / `已攻占`，不可行动时 disabled。列表卡保留「出战」小按钮（仅围攻中显示），
A1 进入战斗接线不变。

## 2. 月收益数据（locations.json 的 `yield`）

原版 `TklEventsManager.GetTotalMonthlyGold/Kurestal/TP` 的产出表**未导出**（`locations.json` 全为 `"TODO"`）。
本轮把实拍里唯一可读的一行落成数据，其余不编造：

- `locations.json` → `village_01.yield = {gold:400, kurestal:2, training_point:1, _inferred:true, _source:实拍}`；
- `SiegeSystem.monthly_yield(point_id, siege_data, locations)`：`yield` 是字典 → `inferred=false` 直用；
  仍是 `"TODO"`/缺失 → 回退实拍值 **+400 金 / +2 晶 / +1 训练点**，`inferred=true`，且**不改写 JSON**；
- 界面在 `inferred=true` 时显示「月产出：原版产出表未导出，此值按原版实拍推断（非还原值）」。
  即 HILLTOWN 也是实拍推断值（单一来源），其余 13 处显示同一回退值并明确标注 —— 不当作还原数值。

## 3. 截图（`tmp/shots/siege/`）

| 文件 | 内容 |
|---|---|
| `siege_compare.png` | **并排**：左原版实拍裁弹窗区（放大 720 高）/ 右重制 HILLTOWN 弹窗 |
| `siege_dialog_hilltown_after.png` | HILLTOWN：1★ / ATTACKER / −210 / 3 DAYS / +400 +2 +1 / 每月 |
| `siege_dialog_capital_after.png` | CALDEMOUNT：5★ / −1610 / 6 DAYS / 未开放（按钮禁用） |
| `siege_dialog_sieging_after.png` | HOLLORIM 围攻中：红色城堡 / 按钮「围攻中 · 第 4 天可结算」 |
| `siege_dialog_nogold_after.png` | 金币 0：按钮「金币不足（需 210）」 |
| `siege_list_after.png` | 列表视图（14 卡 × 2 列，状态色条 + 类型×状态插图） |
| `siege_list_before_after.png` | 改造前 14 行列表 vs 改造后（同存档同数据） |

复现：`$G --path project --script F:/sgfd8314/klo_remake/tmp/siege_shot.gd -- after`（脚本不进测试套件）。

同屏数值自洽可与实拍逐项对齐：Hilltown 乡镇 100 + 1 个 T1Lv1 单位（10+100）= **210**，实拍正是 `−210`；
难度 1 → 1 亮星；`required_days=3` → 3 DAYS；月收益 +400/+2/+1 —— 四项与实拍一致。

## 4. 差异与未还原（如实标注）

1. **整页 vs 模态**：原版弹窗盖在游戏 HUD 上；重制围城是独立整页（入口 `GameState.goto_siege` 不变），
   弹窗外是压暗的领地列表（0.68 遮罩），比原版多一层可点遮罩关闭。
2. **弹窗占比**：原版宽约屏幕 91%（手游全屏档）；1280×720 下取 800×500（62.5%）为 PC 模态尺度，
   保持左右两栏与底部按钮条的相同结构比例。
3. **角色**：数据里没有 role 字段，原版攻城固定 `ATTACKER`，按实拍常量实现（不做数据编造）。
4. **左栏新增信息**：缩略图底部状态字（可围城/围攻中/已占/未开放）与缩略图下方「守军 N 体 · 阵型 · 战力」
   是重制新增（原版该处留白），方便不开战斗就知道敌方编成；战力标明是战斗强度，不是门槛。
5. **月收益为推断**（见 §2），非还原值；原版第三图标（训练点）用 `lobby_top_bar_resources_kurestal` 近似。
6. **字体/质感**：仍是 Godot 默认字体 + 描边（原版粗衬线），未加原版内容区噪点纹理与标题栏渐变。
7. 弹出位置与尺寸固定，未做分辨率自适应（工程固定 1280×720 canvas_items 拉伸）。

## 5. 接线与不改动项

- 门槛未改：`SiegeSystem.can_siege` = `TklEvent=AVAILABLE` + `gold ≥ siege_cost`（无战力门槛）；
  `start_siege(strict=true)`、`resolve_siege`、`open_monthly_events`、`serialize/parse` 语义原样。
- 进入战斗未改：`_on_battle` → `GameState.build_battle_context("siege", {pid, return_scene})` → `goto_battle_with`。
- 日记/月度事件/调试快捷（F1 胜、F2 负）与存档键 `siege_points` 全部保留；攻占仍写 `EGS.mark_location_liberated` 并触发成就。
- 唯一数据改动：`locations.json` 的 `village_01.yield`（其余 13 处保持 `"TODO"`）；`siege.json` 未改。
