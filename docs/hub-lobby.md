# Hub / Lobby 重做对照（世界地图 + 顶栏 + 7 图标导航 + 编队条）

> 目标：把王座厅 Hub 从「14 个文字按钮 2 列」改成原版 Lobby 形态。
> 权威对照：`tmp/shots/orig/ingame_main_lobby.png`（Ruffle 跑原版 SWF 的实拍）。
> 产物：`scripts/scenes/game_hub.gd`（重写）、`tests/test_hub.gd`（重写断言）、本文件。
> 截图：`tmp/shots/hub_lobby_01.png`（主界面）、`_02`（更多系统面板）、`hub_lobby_compare.png`（并排）。

## 1. 重做映射（原版元素 → 重制实现）

| 原版元素（截图直读） | 重制实现（`game_hub.gd`） | 数据源 |
|---|---|---|
| 世界地图背景（压暗 + 斜纹遮罩） | `MapAtlas` 的 `UI.MAP_RECT` 条带 cover 铺满 + `UI.dim(0.30)` + 上下渐变压暗；4 个城堡装饰 | `assets/scenes/MapAtlas.png` |
| 顶栏「年 1810 月 2 周 4 日」 | `DateLabel`：`年/月/周/日` 四段，读日历 | `DayLoopSystem._calendar_from(SaveSystem.data,{})`（`save.calendar`，无则按 `save.day` 反推） |
| 顶栏金色分段进度条 | `DayProgress`：7 段，前 `day` 段金色 | 同上（周内日 `day` 1..7） |
| 顶栏金币 2850 | `GoldLabel` + 钱袋图标 | `SaveSystem.data.gold` |
| 顶栏水晶 0 | `CrystalLabel` + 水晶图标（紫） | `SaveSystem.data.kurestal` |
| 顶栏 TP 15/15 | `TpLabel` + 沙漏图标（青） | `save.tp` / `DayLoopSystem._full_tp`（基数 10 + 训练设施 MAX TP 加成） |
| 7 图标导航（招募/训练/单位/下一场/任务/联赛/设置） | `NavBar` 下 7 个 `Nav_<id>` 按钮：图集 sprite 图标 + 中文小标签；图标取不到时退回文字按钮（`meta.nav_icon` 记空） | `const NAV` |
| 中间金徽章「下一场比赛 3 DAYS」 | `Nav_nextmatch`：金边 + 深紫内芯 + 左右月桂 + 两行文案（`BadgeCaption`/`BadgeDays`） | 见 §3 赛程 |
| 任务图标红点数字 | `QuestDot`：红底圆角 + 数字 | `save.quests.active_quests.size()`（>0 才画） |
| 底部编队条 5 孔 | `PartyBar/PartySlots`：`Slot1..5` | 见 §2 |
| 单位槽（LV1 + 立绘 + 名字 + HP 条） | 头像 + `Level` + `UnitName` + `HpFill`/`HpLabel` | `GameState.ally_units()`（招募编队 → `save.units` → `save.player_unit`；HP 取 UnitStats 的 max_hp，存档无现成血量） |
| 空槽（圆环 + 紫色底槽） | `EmptyRing`（白圆叠深色内圆成环）+ `EmptyTrack` + 「空」 | — |
| LOCKED 槽（N/A + LOCKED + 钱袋 −3000） | `LockedTag` / `LockedLabel` / `LockedPriceIcon` + `LockedPrice` = `-3000` | 常量 `LOCKED_PRICE=3000` |
| 底栏（制作组/音效/音量/更多游戏） | `Footer`：更多系统 ▸ / 制作组 / 音乐 / 音效 / 难度 / 主菜单 | `save.settings.bgm/sfx`、`GameState.difficulty_zh()` |

## 2. 导航接线（只调 GameState 既有入口）

| 导航 | 目标 | 说明 |
|---|---|---|
| 招募 | `res://scenes/recruitment.tscn` | |
| 训练 | `res://scenes/training.tscn` | |
| 单位 | `res://scenes/classdb.tscn` | 原版「单位」打开单位/职业信息 |
| 下一场比赛 | `res://scenes/league.tscn` | |
| 任务 | `res://scenes/quest.tscn` | |
| 联赛 | `res://scenes/league.tscn` | 与原版一致，与徽章同目标 |
| 设置 | `GameState.goto_menu()` | **工程没有 settings.tscn**（音量/难度/存档都在主菜单），故指向主菜单；`meta.nav_scene` 为空、`meta.nav_goto="menu"` |

原版 7 图标之外的系统（职业进阶 / 黑市 / 地下城 / Battlethon / 升级设施 / 围城 / 成就 / 世界地图）收进底栏「更多系统」面板，**保留旧版语义：按 `ResourceLoader.exists(path)` 存在才显示**，不会出现死按钮。

## 3. 赛程倒计时（下一场比赛 N DAYS）

`_next_match_days()` 三级来源：1) `save.league.days_left`（赛季进行中，`LeagueSystem.resolve_match` 每场改写）；
2) 无联赛存档 → `data/league.json` 该层 `days_to_first_match`（village 14 / city·capital·king 42，`LeagueSystem.first_match_days`）；
3) `league.json` 缺失 → `LeagueSystem.DEFAULT_DAYS_BEFORE_MATCH = 28`（与 `daysB4Match` 同值）。

截图数据（注入）：`days_left=3` → 徽章「3 DAYS」，与原版一致。

## 4. 素材来源（全部为 `assets/ui` 现有图集，`data/ui_sprites.json` 的 rect 直读，不新增图片）

| 位置 | 图集 / sprite |
|---|---|
| 顶栏·金币 | `GenericWindowAtlas / lobby_top_bar_resources_gold` |
| 顶栏·水晶 | `GenericWindowAtlas / lobby_top_bar_resources_kurestal`（紫 tint） |
| 顶栏·TP | `GenericWindowAtlas / lobby_top_bar_resources_tp`（青 tint） |
| 顶栏·日历格 | `QuestAtlas / ui_quest_questinfo_info_timereq_icon`（沙漏，近似） |
| 条带底纹 | `MainMenuPointAtlas / ui_noise_black_bg`（平铺；缺失退回纯色） |
| 招募 | `GenericWindowAtlas / ui_spot_icon_character_rumor`（星形人像，近似） |
| 训练 | `AtlasUpgradeFacility / ui_upgfac_upgtier_train2_i`（举重白框，近似） |
| 单位 | `GenericWindowAtlas / uui_classicons_small_t1_k_knight`（白盾，最还原） |
| 徽章月桂 | `GenericWindowAtlas / ui_league_announcement_laurel` 裁 `(0,741,62,159)` 与 `(259,741,62,159)` |
| 任务 | `QuestAtlas / ui_quest_questinfo_img_icon_quest_scroll`（白卷轴） |
| 联赛 | `GenericWindowAtlas / ui_league_icon_medium_village`（盾+城堡徽章） |
| 设置 | `GenericWindowAtlas / uui_classicons_small_t2_k_templar`（放射圆，近似齿轮） |
| 空槽圆环 | `assets/ui/ui_circle.png`（白圆叠深色内圆） |
| 单位头像 | `KloUi.avatar`（`SmallAvatarsAtlas`）；无头像时 `class_icon_tex` 兜底 |
| 地图装饰 | `KloUi.castle_icon`（`SiegeAtlas`），仅装饰 |

## 5. 截图对比

`tmp/shots/hub_lobby_compare.png`（左原版 / 右重制）。结构已对齐：顶栏四段日期 + 金色分段进度 + 三资源块；7 格导航 + 下垂金徽章；5 孔编队（单位 / 空环+紫槽 / LOCKED −3000）；底栏一行。
另见 `hub_lobby_02.png`（更多系统面板）。

## 6. 差异与遗留

| 项 | 原版 | 重制 | 原因 |
|---|---|---|---|
| 地图素材 | SWF 彩色手绘地图 + 45° 斜纹遮罩 | APK `MapAtlas`（灰度、上采样略糊），无斜纹 | 两套素材不同源；未新增图片 |
| TP 上限 | 15/15 | 10/10（默认存档基线） | 上限由训练设施加成决定，属系统数值，未改 |
| 招募图标 | 两人 + 加号 | 星形人像（`ui_spot_icon_character_rumor`） | 原版图标在 APK 图集无对应 sprite |
| 训练图标 | 人 + 剑 + 加号 | 白框举重人 | 同上 |
| 设置图标 | 齿轮 | 白色放射圆 | 图集无齿轮 |
| 导航标签 | 只有图标 | 图标 + 中文小标签 | 便于识读（也算「图标不可用」时的标注位） |
| 单位名 | 玩家自定（TRISTAN） | `units.json` 的 displayName（Knight） | 重制没有改名系统 |
| 槽内口哨按钮 | 有（左下圆钮） | 无 | 无哨子素材，且无对应音效回调 |
| 地图城堡热点 | 领地/训练地点入口 | 4 个装饰（`MapDeco_*`，不接回调） | 领地入口在 `world_map.tscn`；不伪造交互 |
| 编队解锁 | LOCKED 可花钱解锁 | 只显示 −3000，未接解锁 | 解锁属系统逻辑，超出本次 UI 任务 |
| 底栏 | 制作组/音效/音量/更多游戏 | 更多系统/制作组/音乐/音效/难度/主菜单 | 重制没有 Kongregate 社交入口 |

## 7. 测试

`tests/test_hub.gd` 语义变化：旧版断言「按钮数与文案」；重做后断言结构——
顶栏（`DateLabel` 含年/月/周/日且反映 `day`；`GoldLabel`=注入值；`CrystalLabel`；`TpLabel` 为 `当前/上限`；`DayProgress` 7 段且金色段数 = `day`）、
导航（7 个 `Nav_<id>` 齐全；每格有图标 sprite 或文字；目标场景存在或有 `goto`；`pressed` 已接线；徽章 `BadgeCaption`+`BadgeDays`；任务红点数字）、
编队（5 孔；第 1 孔读存档单位与 HP 条；第 4/5 孔 LOCKED 且 `-3000`）、
底栏（更多系统按钮可展开 `MorePanel`；制作组/音乐/音效/主菜单按钮存在）。
**全部 32 个 headless 测试通过**（`tmp/run_tests.sh` → `TOTAL pass=32 fail=0`）。

复现截图：临时 demo 注入存档（gold 2850 / kurestal 0 / tp 10 / day 4 / calendar 1810-2-4-4 / league days_left 3 / units{knight}（HP 由 UnitStats 算） / active_quests 1），
`--script` 加载 `game_hub.tscn` 后由 PowerShell `PrintWindow` 截图（脚本 `tmp/hub_lobby_shot.ps1`）。
