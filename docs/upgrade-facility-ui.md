# 升级设施重做（Ruffle 实拍对照）：两级导航 + 4×4 格

只写 `scripts/scenes/upgrade_facility.gd`、`scripts/systems/upgrade_facility_system.gd`（追加 UI 语义纯函数）、
`data/upgrade_facility.json`（追加 `ui` / `swf_compare` 段）、`tests/test_upgrade_facility.gd`、本文件。
未改 game_hub / 其它 scenes / systems / autoload。

权威对照：`tmp/shots/orig/ingame_upgrade_select.png`、`ingame_upgrade_facility.png`、
`ingame_upgrade_facility_lv2.png`。重制截图：`tmp/shots/upgrade_0*.png`，并排：`upgrade_compare_*.png`。

## 1. 关键纠正：设施页是 **4 格不是 5 格**

早期记录（`docs/ruffle-ingame2.md`、任务描述）写「4 线 × 5 格」。本轮像素与反编译双重确认是 **4 格**：

- **像素**：`ingame_upgrade_facility.png` 里每行图标框的亮边起点在 x=**165 / 244 / 324 / 404**（格宽 45、
  周期 79.5），第 4 格右边界 448，之后是右栏（477 起）。原图 700×480 下只有 4 列；所谓第 5 格是把右栏左边缘当成格子。
- **代码**：SWF 类 `§_-0u§`（升级设施界面）构造里
  `§_-MY§ = [btn_u_admin1..4, btn_u_training1..4, btn_u_battle1..4, btn_u_quest1..4]`（16 个按钮），
  `§_-2z§ = [admin1a..quest4a]`（16 个内容 MC）；`§_-Xb§` 是 `4 × 4` 双循环。没有第 5 个格位。
- **数据**：`§_-3-§` 的 `§_-7s§ = [1500,3000,12000,30000]`，`FacLevel ∈ [0,4]`，4 级。

所以 data 的「4 级」是对的，**不需要补第 5 级**；重做直接 4 行 × 4 格 = 16 项。

## 2. 两级导航（原版结构 → 实现）

| 原版（实拍） | 重制 |
|---|---|
| 窗口：紫标题条 + 右上橙色 X | `_build_window`（紫 `StyleBoxFlat` + 底亮线；X 用 `GenericWindowAtlas/uui_top_close_bar`） |
| 提示条（灰条 + `!`） | `_build_hint`（`uui_top_helpbar_grey` + `!` + 文案，取自 `data.ui.hint_*`） |
| ① 升级选项：设施卡 / 部队卡 | `_show_stage(STAGE_SELECT)`：`ui_upgsel_fac_idle` + `ui_upgsel_unit_locked/idle`，卡上文字的英文区按实拍色重绘为中文 |
| 设施卡「可进行升级 4」 | `UFS.available_upgrade_count(state,data,gold)`（对齐 `calcAvailableFacUpgrade`：未满级且金币够的线条数） |
| 部队卡「需要升级 / 作战总部 / 高级职业」 | `data.ui.unit_card_locked` 三行；`battle` 等级 ≥1 时按原版 `returnBattleHQLevel()>=1` 切 idle 卡 |
| ② 升级设施：4 行标签 | `upgpanel_*` 只裁图标区 + 自绘紫块 + 中文（主管/训练/战斗/任务，取自 `data.ui.row_labels`） |
| 4×4 格 | `_build_cell`，图标用 `upgtier_<cat><tier>_{_i,_u}` 两态图 |
| 格间橙色 ▶ | 格右侧 `▶` 字形 |
| 右栏：设施图标 + 名称 + 等级名 + 描述 + 按钮 | `ui_upg_upginfo_bg` + `_refresh_detail`（四元组 = `returnUpgradeDetails`） |
| 「升级设施 −1500」黄按钮 / 灰按钮 | 自绘底板（`#FFB800` / `#4D4D4D`）+ 裁 `upgfacbtn_*` 图标 + 中文 + 价格 |
| 「已升级」条 | `ui_upgfac_upgraded_label` 图，已达成时替代按钮 |
| X 关闭 | 设施页 X → 升级选项；选项页 X → 主菜单（原版 removeMe 逐层退） |

**格位三态**（对齐 `§_-Xb§`，`tier` 为 1-based 等级，`level` = 已购级数）：

| 条件 | 原版 | 重制 | 表现 |
|---|---|---|---|
| tier ≤ level | `upgradedMC` | `TIER_UPGRADED` | 紫底 + 亮图标 |
| tier = level+1 | `idleMC` | `TIER_IDLE` | 深灰底 + 白框图标（可点，当前可买） |
| tier > level+1 | `lockedMC` | `TIER_LOCKED` | 暗底 + 暗图标，不可点 |

**右栏费用**（对齐 `returnUpgradeDetails`）：已达成 / 未解锁都**隐藏按钮**（原版返回哨兵 0 / 1），
只有 idle 格显示按钮；金币不足换灰按钮。

## 3. 数据与数值：SWF 与 APK 的差异（不混用）

| 项 | SWF（实拍，`§_-3-§`） | APK（`upgrade_facility.json`，现用） |
|---|---|---|
| 费用 | 1500 / 3000 / **12000** / **30000** | 1500 / 3000 / **20000** / **50000** |
| 级数 | 4 | 4 |
| 面板名 | 行政办公室 / 训练设施 / 战斗总部 / 任务总汇 | 行政厅 / 训练场 / 战斗总部 / 任务公会 |
| 行标签 | 主管 / 训练 / 战斗 / 任务 | 无（本轮补进 data.ui） |

界面**按 SWF 实拍重做**（行标签、面板名、提示语、部队卡文案全部用 SWF 中文），
但**数值仍以 APK 的 `categories[].costs` 为唯一事实源**：它已被系统扣费、成就、存档链与测试引用，
换值会改动其它系统语义。SWF 值在 `data.swf_compare.costs_swf` 留档，样式走实拍、数值走 APK，互不覆盖。

data 新增 `ui` 段：`row_labels` / `row_sprites` / `panel_titles` / `hint_select` / `hint_facility` /
`fac_card_*` / `unit_card_locked` / `confirm_upgrade`；`atlas_note` 更新为「sprite rect 已在
`data/ui_sprites.json`，直接查表」（旧注释「rect 未导出」作废）。

## 4. 截图对比

- `upgrade_compare_select.png`：左原版 / 右重制。一致：紫标题条 + 橙 X、灰提示条 + `!` + 同文案、
  两张大地卡（设施紫 / 部队灰，上半场景横幅、下部黑条），设施卡「可进行升级 4」（金色）、
  部队卡三行「需要升级 / 作战总部 / 高级职业」。
- `upgrade_compare_facility.png`：4 行标签 + 每行「首格亮、其余暗」+ 右栏图标/名称/描述/黄按钮 −1500。
- `upgrade_compare_facility_lv2.png`：原版战斗线前 2 格紫底、第 3 格亮；重制主管线 1、2 格紫底、
  第 3 格选中金边，结构一致。原版右栏描述只剩「20%.」（CN 缺字），重制显示完整中文。
- 另：`upgrade_01_select.png`（battle 已升 → 部队卡解开态）、`upgrade_05_upgraded.png`（已达成格 →
  隐藏按钮 + UPGRADED）。

## 5. 差异（与原版逐项）

1. **美术语言**：APK 图集是英文（FACILITIES / UNITS / UPGRADE FACILITY / ADMIN…）；中文版在原位置覆写。
   重制对双卡标题/状态区用实测底色的多段色块盖英文再写中文，行标签只裁图标区、紫块与中文自绘，按钮只裁建筑图标 + 自绘底板 —— 保证无英文残留、无接缝。
2. **行标签造型**：原版行标签右侧带箭头尖角；重制用圆角矩形（裁图只取图标）。行间距 124（原版行紧贴）。
3. **右栏比例**：原版 205/700 ≈ 29% 宽；重制 300/1280 ≈ 23%，按钮 266 宽在栏内居中。
4. **顶部 HUD**：原版是全局顶栏（年/月/周/日 + 金币/水晶/TP）；重制窗口内只显示金币（`ui_upgfac_resource_bar` + 金币图标）。
5. **信息量**：重制多一条底部状态行（累计效果摘要 / 升级回执）与「返回主菜单」按钮；原版只有 X。
   右栏多一行「花费 N 金币后可升级到 Lv.N / 金币不足（还差 N）」（原版只有按钮价格）。
6. **已升级标签**：原版是金黄花字暗底；重制直接用同一张 `upgraded_label` 图（白 modulate），中文提示在旁。
7. **部队卡已开放态**：原版进入 `Upgrade_Unit` 系统；重制没有该系统，点开只在状态行提示「尚未重制」，不导航。
8. 原版格与格之间用箭头紧连、行条贯通；重制行条贯通但格距 36px，格子为独立圆角方块（差异来自 1280 版式重排）。

## 6. 测试

`tests/test_upgrade_facility.gd` 新增 `_test_ui_semantics`（9 组断言）：三态矩阵（0/2/4 级）、
`tier_details` 四元组（idle 费用 = `next_cost`、locked/upgraded 为 −1 且不可买）、
`available_upgrade_count`（0/1500/2999/3000/1499 金）、原版名称表（`row_label` / `panel_title` /
`row_sprite` / 提示语 / 部队卡三行）、`swf_compare` 数值留档。原有 8 组逻辑断言全部保留。

全量：**32 个 headless 测试全绿**（`bash tmp/run_tests.sh`）；`test_achievement_wire` 仍通过
（场景 instantiate + `_on_upgrade("admin")` 签名保持兼容）。

截图脚本：`tmp/shots/seed_upgrade_shot.sh [x] [y] [mid|fresh]`（用隔离的 `APPDATA`
`tmp/shots/_upg_userdata`，不碰共享存档），拼图：`upgrade_compare_*.png`。
