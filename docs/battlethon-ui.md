# Battlethon 弹窗重做（按 Ruffle 实拍）

只写 `scripts/scenes/battlethon.gd`、`data/battlethon.json`、`tests/test_battlethon.gd`、本文件；
截图脚本 `tmp/battlethon_shot.gd` 为临时验证用。**未改** game_hub / 其他 scenes / systems / autoload。

权威对照：`tmp/shots/orig/ingame_battlethon.png`（700×480，Ruffle 实拍）。
截图：`tmp/shots/battlethon_01_init.png`（Init 态，对齐原版）、`02_win`（连胜 2）、
`03_lost`（失败）、`04_table`（逐场奖励表浮层）、`battlethon_compare.png`（与并排原版）。

## 1. 重做映射

原版弹窗（700×480）→ 重制（1280×720）的关键矩形写进 `data/battlethon.json` 的 `ui.layout_zh`，
与 `battlethon.gd` 常量一致（测试断言防漂移）。

| 原版实拍 | 重制 | 实现 |
|---|---|---|
| 窗口 x45..655 / y34..410 | `WIN(82,51,1116,564)` | 外沿 #3B2A50 + 窗紫 #5F4587 + 标题带 |
| 标题带 y36..85（亮上暗下） | `WIN_TITLE(82,51,1116,86)` | #8868AD / #694F82 / 阴影 #4A3663 + 顶亮线 #A087C0 |
| 标题「BATTLETHON」 | (113,76) 28px 白字 | Label |
| 右上 X 方块 | (1136,75,46,42) | Button ✕，#4A2E66 底 |
| 深灰面板 y96..367 | `PANEL(102,144,1076,406)` | #2C2C2C + 64² 灰噪声平铺（原版 42..47 噪点） |
| 左栏正文（CN 缺字只剩标点） | 130..770 | 金句 + 金句 + 中文正文 + 连胜/场次/已赢小字 |
| 大徽章：黄盾 + 齿轮 + 紫丝带 | `BADGE(846,146,324,310)` | `BattlethonAtlas/ui_battlethon_shield_bg` + `ui_battlethon_shield_btt_logo` |
| 「START BATTLETHON」戳章丝带 | 886..1129 / y326..410 | 自绘 `Ribbon`（弧顶 + 缝线虚线）+ 两行白字，与 sprite 两侧翘角接成一条 |
| 下一场比赛奖励 200 金 + 1 水晶 | y480 行 | 钱袋/水晶图标（GenericWindowAtlas `ui_league_resource_money_big` / `..._crystal_big`）+ 金 200 + 紫 1 |
| 你的最佳纪录 0 | `BEST(818,481,332,48)` | #535353 条 + 白字 + 金数字 |
| 底「进行战斗」紫带 | `WIN_BTN(82,550,1116,60)` | #8868AD 整条 + 透明 Button（hover 微亮） |

- 背景压暗：世界地图铺底 + 遮罩 0.62 + 上下暗角（原版是大厅画面压暗）。
- Win 态（连胜>0）：丝带换成 `ui_battlethon_banner_winning_streak`（数据 `panel_strings.win_ribbon`），
  戳章文字隐藏；Lost 态主按钮改「重新入场」，正文换 lost 段。
- 调试入口（重新入场 / 领取 / 离开清连胜 / 下个月 / 逐场奖励表 / 返回主菜单）收进窗口下方一角；
  F1/F2 快胜快负与状态行保留；原三栏奖励表变成默认隐藏的「逐场奖励表」浮层。
- 真实战斗接线不变：主按钮仍走 `GameState.build_battle_context("battlethon", …)` → `goto_battle_with`。

## 2. 数据

- 下一场奖励 = `BattlethonSystem.reward_for(next_match_number(state))` = `reward_for(streak+1)`：
  连胜 0 → **200 金 / 1 水晶**（`int(1+0.2)`），与原版实拍一致；连胜 1 → 400 / 1；连胜 2 → 700 / 2。
- 最佳纪录 = `state.best`（存档 `battlethon.best` ← `bestBattlethonMatchRecord`），原版实拍是 0。
- 连胜/场次/已赢小字直接读 state；奖励公式与边界（n=0 → 0/0、n<0 → 100/1）不变，仍由 system 单测覆盖。

## 3. 截图对比

`battlethon_compare.png`：左原版（按高 720 等比放大）、右重制。

- 一致：居中弹窗比例、紫标题带（亮上暗下）、深灰噪点面板、右侧大徽章（黄盾 + 齿轮 + 紫丝带
  「START BATTLETHON」）、左下「下一场比赛 奖励：200 金 + 1 晶」、右下深灰「你的最佳纪录 0」、
  底部整条紫「进行战斗」。
- Init 左上金句/白句对原版「!」「?」，正文补全中文；`02_win` 丝带换 WINNING STREAK、下一场 700/2、
  纪录 2；`03_lost` 文案与按钮切换、纪录保留；`04_table` 逐场奖励表（1..10 档）。

## 4. 差异与遗留

1. 原版标题带左上角是斜切角；重制直角。
2. 原版丝带文字沿弧线排列（带透视）；重制水平两行（Label 不逐字旋转）。
3. 原版 logo 矛尖略伸出盾顶；重制用 sprite 原图，矛尖在盾内。
4. 重制背景没有大厅顶栏 HUD（年月/资源，不在本界面范围）。
5. 原版「进行战斗」字号更小（约 22），重制 30（1280 宽下更易读）。
6. 原版 CN SWF 正文缺字（只剩 `! ? , , ! . ?`），重制补中文；任务描述里的
   「START BATTLELTHON」按实拍写作 **START BATTLETHON**。
7. 原版 X 关面板会清进度；重制 X = 返回主菜单，清连胜保留在明确的「离开（清连胜）」入口。

测试：`tests/test_battlethon.gd` 新增弹窗节点/奖励/纪录/戳章/状态切换断言，全量 32 个 headless 测试通过。
