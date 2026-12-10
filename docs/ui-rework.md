# UI 视觉重做（APK 素材）

把 4 个场景从"纯代码色块"重做成贴图 + 九宫格版本。**只动视觉构建**，回调、存档读写、状态切换一行未改。
新增唯一视觉模块：`scripts/ui/klo_ui.gd`（`KloUi`：素材加载、九宫格 StyleBox、文字样式、场景背景）。

## 一、素材盘点

### assets/scenes（16 张，均 2048×2048 画布）
关键发现：真实画面只占底部一条 **1136×768**（Unity 图集排版遗留），直接整图贴会露出大片空白，所以全部用 `AtlasTexture` 裁条带（例外：MapAtlas 的有效区是 1420×1009）。

| 素材 | 有效画面 | 用途 | 状态 |
|---|---|---|---|
| capital | 1136×768 | 首都城墙，主菜单背景 | **已用** |
| king_chamber | 1136×768 | 王座大厅，训练场背景 | **已用** |
| MapAtlas | 1420×1009 | 世界轮廓图，世界地图底图 | **已用** |
| citysiege_city | 1136×768 | 攻城全景（红天），战斗背景 | **已用** |
| citysiege_town | 1136×768 | 攻城全景（城镇），城镇围城战备用 | 备用 |
| city / village | 1136×768 | 城市街景 / 村庄远景，城市与村庄场景 | 备用 |
| quest_forest / quest_town / quest_cavern | 1136×768 | 森林 / 城镇 / 水晶洞窟，副本与任务场景 | 备用 |
| catacombs | 1136×768 | 地宫拱廊，地下副本 | 备用 |
| citysiege_city_depth / citysiege_town_depth / quest_town_depth / quest_cavern_depth / quest_forest_depth | 1136×206~768 | 前景遮挡层（只覆盖画面下部），做视差前景 | 备用 |

### assets/ui（43 张）
九宫格底图（圆角半径实测约 8px / 14px，`texture_margin` 必须盖住圆角）：

| 素材 | 尺寸 | 用途 | 状态 |
|---|---|---|---|
| Background / Background_r2 / Background_r3 | 32×32（三张像素完全相同） | 灰白圆角按钮底（normal） | **已用** |
| InputFieldBackground / _r2 / _r3 | 32×32（三张相同，纯白圆角） | 按钮 hover / pressed 提亮 | **已用** |
| LabelBackground | 64×64 | 圆角大面板（主面板、名牌、结算板） | **已用** |
| DimBackground | 16×16 | 压暗遮罩（改用同色 ColorRect 更省一次采样） | 替代实现 |
| ToolTipAtlas | 64×64 | 圆角 tooltip 底（自带箭头，不适合九宫格，未用） | 备用 |

功能图集（35 张，切片 rect 未提取，本阶段只做整张裁切用途）：MainMenuAtlas 2048×1024（**已用**：切出原版 logo 1147,649,446×364）、GenericWindowAtlas 2048×1024（窗口框）、BattleSceneAtlas 1024²、BattlethonAtlas 2048×1024、SiegeAtlas 1024×512、SmallAvatarsAtlas 1024²、ClassDBAtlas 512²、ClassAdvAtlas 512²、ClassAdvPEAtlas 2048²、RecruitmentAtlas / QuestAtlas / SettingAtlas / NotificationAtlas / LevelUpAtlas / LoadingWallAtlas / InitAtlas / EndGameAtlas / PremiumAtlas / AchievementsAtlas / AtlasUpgradeFacility / BlackMarketAtlas / CreditAtlas / CreditPointAtlas / MainMenuPointAtlas / TutorialAtlas / UIProfileBoxAtlas / DungeonAtlas + Dungeon1–7Atlas — 全部为对应系统的图标/窗口/边框图集，等 UI 系统展开时按 sprite rect 切片使用。

## 二、改动清单

| 文件 | 改动 |
|---|---|
| `scripts/ui/klo_ui.gd` | **新增**。裁切常量（SCENE_RECT / MAP_RECT / LOGO_RECT）、`scene_bg` / `vgradient` / `dim` / `stage_lighting`、`nine_box` / `panel_box` / `panel`、`style_button`（四态 + 按类型 accent 上色）、`label` / `divider`、`unit_portrait` / `ground_shadow` |
| `scripts/scenes/main_menu.gd` | capital 背景（紫调压暗 + 上下收边）；标题换成 MainMenuAtlas 裁出的原版 logo（缺失时退回文字）；三按钮九宫格 340×58，primary/plain/danger 三态配色；底部版本行 |
| `scripts/scenes/training.gd` | king_chamber 背景；LabelBackground 主面板 + 资源条底 + 立绘框；单位立绘用 AnimatedSprite2D 播 idle（1.5×，退回单帧）；按钮/标签统一描边样式。**`_labels` 键、`_promote_box`、全部回调与位置语义保留** |
| `scripts/scenes/world_map.gd` | MapAtlas 背景（cover 裁切）；顶部标题栏 + 金币条；卡片九宫格按领地类型上色（乡镇绿/城镇蓝/城市暗红/城堡金），已解放走 plain+disabled；底部状态条 |
| `scripts/scenes/battle.gd` | citysiege_city 背景 + 程序化地面层与地平线 + 单位落地投影；顶部 HUD（我方/敌方）；名牌背板化（HP 文本仍由 `_update_hp_label` 更新）；结算文字加九宫格背板 |
| `scenes/*.tscn` | 未改（视觉仍由脚本构建，三个 Control 场景本就是空壳） |

## 三、截图

`tmp/shots/`（`tmp/klo_shot_ui.ps1 -Mode menu|demo|map`，PrintWindow 抓帧）：
`01_main_menu.png`、`02_training.png`、`03_world_map.png`、`04_battle_start.png`、`05_battle_mid.png`、`06_battle_result.png`（旧截图移到 `legacy_prev/`）。

## 四、遗留

1. **九宫格底图只有灰/白两张**，金边靠 `modulate_color` 模拟，没有真正的描边素材；按钮视觉层次靠明度差。
2. 35 张功能图集的 sprite rect 未提取，只用了整张裁切（logo）；图标类 UI 待切片后接入。
3. 场景图有效区是 1136×768（≈1.48），拉到 1280×720 有约 12% 横向拉伸；MapAtlas 用 cover 裁切规避。
4. 单位帧仅 86×82，放大超过 1.5× 明显发糊，训练场立绘因此限制缩放并用动画播放。
5. `*_depth` 前景层未接入，视差/景深待战斗视觉系统。
6. 战斗精灵仍为原始尺寸（≈12% 屏高），若要更大需要换更高分辨率素材或接受放大模糊。
7. 字体仍为 Godot 默认字体 + 描边伪造风格；APK 内未导出字体文件。
8. `tests/demo*.gd` 在 `--script` 模式下场景不是 `current_scene`，战斗结束触发 `GameState.goto_menu()` 时新场景会与残留战斗节点叠一帧——截图据此把结算帧卡在 8.4s；真实流程（boot→menu）不受影响。
