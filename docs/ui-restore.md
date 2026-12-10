# UI 还原第二轮：按原版布局重排 6 个界面

> 只动**视觉构建**：`scripts/scenes/{training,world_map,league,siege,quest,achievement}.gd` 的 `_build_ui`
> 与 `scripts/ui/klo_ui.gd` 的**新增** API。回调、数据读取、存档、`_labels` 键名、`_promote_box` 全部保留；
> main_menu / battle / systems / data / tests 未改。13 个 headless 测试仍全绿。

## 一、素材盘点（6 界面用到的 sprite）

`tmp/ui_atlas_scan.py`（连通域）实测 rect，全部走 `AtlasTexture` 裁切，不改原图。
关键新发现：`raw/apk/unpacked/textures/` 里有 Unity **原生小九宫格**（17×27 窗口、12×12 按钮、
62×64 标题条），比上一轮用的灰白 `Background.png` 更贴原版 —— 已复制为 `assets/ui/ui_*.png`。

| 图集 / 贴图 | sprite（region） | 用于 | 说明 |
|---|---|---|---|
| GenericWindowAtlas 2048×1024 | 四层联赛横幅 `village(898,774,374,72)` `city(888,699,346,72)` `capital(520,827,374,72)` `king(1276,774,364,72)` | 联赛 | 与 `league.json` 的 4 层 id 一一对应 |
| 同上 | 表头 `(912,849,960,55)`、数据行 `(0,902,910,60)` | 联赛/通用（备查） | 实测比例 960×55 压到 1200×28 会变形，本轮改用九宫格自绘表头 |
| QuestAtlas 2048×1024 | 派系徽章（金）`royal(362,152,253,120)` `golden(628,180,196,167)` `blade(655,477,107,115)` `shadow(877,616,112,111)`；同款紫色 y+625 | 任务页签/行标 | 4 类任务视觉语言 |
| SiegeAtlas 1024×512 | 城堡插图 `village(403,235,167,138)` `town(235,201,167,155)` `city(403,374,167,138)` `capital(235,357,167,155)` | 围城列表 / 世界地图卡片 | 紫/紫/红/金四档，颜色即等级 |
| AchievementsAtlas 2048×1024 | 圆形徽章 124×124，61 个（连通域列表见 `klo_ui.gd` 的 `ACH_BADGES`） | 成就行 / 联赛段位徽记 | 按序号取图，解锁后染色 |
| ui_window 17×27 / ui_button 12×12 / ui_header 62×64 / ui_box 12×12 | — | 面板 / 按钮 / 标题条 / 投影 | 原版九宫格本体 |

未使用（登记备查）：QuestAtlas 的 `UPGRADE QUEST UNION` 暗底 banner、SiegeAtlas 的攻城器械与
暗色城墙纹理、SmallAvatarsAtlas 的 135 个 Q 版将领头像（尺寸零碎，未做高质量裁切）。

## 二、原版对照（Ruffle 跑 CN SWF 1.33 截图 `tmp/shots/orig/`）

Ruffle + `tmp/ruffle_nav.ps1`（枚举真窗口 + 鼠标点击 + 截屏）走通了 `标题页 → 主菜单 → 存档槽 → 难度选择 → 开场漫画` 的导航
（`tmp/shots/orig/`：`o1_menu` / `o4_town` / `o8_b`（存档槽）/ `o9_b`（难度）/ `o10_c`（开场））。
**可复现的原版 UI 语言**：紫罗兰底 `#37165A`、橙色主行动按钮 `#FEBD00`、白粗体+深描边文字、
紫色圆角卡片配橙色卷花边角、底栏深色条 + 版权行。
但到游戏内主城后，训练/联赛/围城/任务/成就 5 个入口需要继续点主城热点，未在本轮跑通
（开场后 SWF 停在漫画段，进一步点击未定位到入口），因此下表游戏内条目仍是**推断**：依据图集本身
（原版就是用这批图集拼的）+ 上述实测视觉语言。这属本轮硬缺口，不当作已验证事实。

| 界面 | 原版布局要点 | 重制差异（本轮前） | 处理 |
|---|---|---|---|
| 训练场 | 实测主菜单：紫罗兰底、橙色主行动按钮、白粗体+深描边、底栏细线；推断训练页为「左立绘 + 右属性/操作」两栏 | 已是 king_chamber 背景 + 九宫格，但无一/二级信息层级，按钮灰紫平铺 | 顶部标题条（ui_header）+ 三格资源条；左立绘面板放大 1.9×、地面投影、名牌；右面板「训练（橙）/战斗（紫）」双主行动 + 进阶小节标题 + 进度条 |
| 世界地图 | 推断：地图铺满、领地以图标+名称+价格浮在地图上 | MapAtlas 底图 + 纯色卡片，无插图，信息全挤在按钮文字里 | 卡片左侧加 SiegeAtlas 城堡插图（按类型染色），文字左移 76px，标题条 + Gold 条 + 底部状态 |
| 联赛 | 原版素材直接给四层联赛横幅 + `NAME/LV/WIN/LOSE/RATING` 表头 —— 说明是「横幅 + 战绩表」结构 | 纯色 VBox 文本流，无横幅、无表格、按钮默认样式 | 联赛横幅按 `league_id` 换图；左「赛季/战绩」面板 + 圆章；右「名次奖励/规则」面板；原版表头条带；6 个操作按钮（橙=胜场） |
| 围城 | 推断：原版围城是领地列表 + 攻城插图 + 状态 | 14 行纯文本，无插图、无状态色 | 攻城全景做背景；三格概览（战力/天数/攻占数）；14 行卡片：城堡插图（按类型取图）+ 名称/类型 + 难度天数敌军费用 + 状态（未开放/围攻中/已攻占）分色 + 围城/结算按钮 |
| 任务 | 原版图集含 4 派系徽章与 `UPGRADE QUEST UNION` 暗底 —— 说明有派系页签 + 任务行 | 4 个默认按钮当页签，行内是一整句格式化文本 | 4 个派系页签（徽章 icon + 名称，选中橙）；派系进度/声望条；表头 + 任务卡（徽章/难度/奖励/耗时敌军/状态）+ 接受按钮（橙） |
| 成就 | 原版图集是 7 列圆形徽章墙 + 紫色花边解锁框 —— 说明「徽章 + 进度」而非纯列表 | 纯文本 + ASCII 进度条 | 圆形徽章（按序号取图、解锁染金）+ 真实进度条 + 三格统计（已解锁/成就点/类型）；两枚大徽章做背景装饰 |

## 三、实现

`klo_ui.gd` 新增（未改旧函数，main_menu 视觉不变）：
色板 `ROYAL_*` / `ACCENT_ORANGE`；九宫格 `window_box` / `plate_box` / `header_box` / `shadow_box` /
`solid_box`（白底贴图，tint 后得到**明亮**色块 —— 灰底 window/button 正片叠底会把橙压暗，这是本轮踩到的坑）；
骨架 `header_bar` / `stat_chip` / `table_head` / `row_back` / `section_title` / `progress` / `status_bar` / `royal_button`；
sprite `atlas_sprite` / `sprite` / `medal` / `league_banner` / `faction_badge` / `castle_icon` / `ach_badge`。

## 四、截图与工具

`tmp/shots/restore/`：`01_training` … `06_achievement`（Godot 1280×720 窗口实拍）、
`overview_6.png`（6 图总览）、`orig_flow_4.png`（原版四步：标题 / 主菜单 / 存档槽 / 难度）、
`compare_orig_vs_remake.png`（原版主菜单 vs 重制联赛并排）。原版原始帧在 `tmp/shots/orig/`。

本轮新增/复用的工具（都在 `tmp/`，不进工程）：`ui_atlas_scan.py`（图集连通域 → `ui_atlas.json`）、
`atlas_query.py`（按区域查 sprite / 导出裁剪）、`atlas_grid.py`（带坐标网格的图集预览）、
`ruffle_nav.ps1`（Ruffle 启动 + 枚举真窗口 + 鼠标点击 + PrintWindow/CopyFromScreen 截图）。

## 五、验证与遗留

- 13 个 headless 测试全部通过（`test_battle` / `test_training` / `test_training_flow` / `test_battle_flow` /
  `test_unit_stats` / `test_unit_generator` / `test_world_map` / `test_league` / `test_siege` / `test_quest` /
  `test_achievement` / `test_battle_scene` / `test_training_scene`）。
- 遗留：① 原版 6 个游戏内界面未截到（导航只到开场漫画，继续点后 Ruffle 窗口消失），对照表游戏内条目
  仍是推断（见 §二）；② 字体仍是 Godot 默认字体 + 描边，原版是粗衬线，字重差异补不回来；③ 联赛段位圆章、
  成就徽章在 92/30px 下细节糊，需要 2× 素材或重绘；④ SmallAvatarsAtlas 的 135 个将领头像未接入（尺寸零碎）；
  ⑤ 围城「未开放」状态下按钮全 disabled，橙底被 disabled 样式盖住，观感偏暗 —— 建议后续加"未开放"专用灰底；
  ⑥ 世界地图卡片 76px 让位对长领地名刚好，无余量；⑦ 部分界面底部仍有 20~60px 空区（如任务列表 7 行时），
  后续可做列表区自适应高度。
