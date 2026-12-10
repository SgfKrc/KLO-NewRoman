# KLO 重制还原度独立审计

> 对象：`klo_remake/project`（Godot 4.7，1280×720，17 场景 / 18 系统 / 20 数据 / 25 测试）
> 对照：Ruffle 原版截图（`tmp/shots/orig/`）、APK 图集与 `data/ui_sprites.json`（35 图集 / 1166 rect）、
> `docs/` 反汇编规格、`data/*.json`。本审计**只读工程**，只写本文档与 `tmp/audit/`。
> 审计日期 2026-12-07。证据分级：**A** 截图逐像素 / **B** 图集 rect 与序列化数据 / **C** 反汇编·存档·JSON / **D** 推断。

## 0. 结论

- **数值层还原度高**：13/14 个系统的关键公式与常量有反汇编或存档证据；抽查 12 项（伤害/击退/攻速/闪避/双击/招募工资/等级路径/终局阈值/联赛奖励/设施费用/Battlethon 累进/训练曲线）逐条核对，其中 11 项与规格一致，训练曲线 1 项**未采用**（见 B1）。
- **主要差距不在数值，而在接线**：战斗未接入任何系统结算（A1）、设施升级与招募断键（A3）、终局评分三项输入恒 0（A5）、难度系统整体缺失（A2）。
- **游戏内已截图对照**（2026-12-08 补，见 §6）：Ruffle 已进入游戏内，截取 Lobby/招募/训练/图鉴/设置/联赛对阵/战斗/排名/任务/收入结算共 19 个规范界面；训练、招募、职业图鉴、联赛、任务、战斗的布局结论从「B/D 推断」升级为 **A 级截图对照**；黑市、地下城、Battlethon、升级设施、围城、终局、成就、职业进阶仍无原版截图，保持 B/D 推断（§5）。

## 1. 方法与边界

原版 SWF 文件头（FWS v12）舞台 **700×480**，本轮 Ruffle 窗口 1022×842（含菜单栏，舞台居中缩放，上下黑边）；重制 1280×720（16:9）。**宽高比不同**（1.46 vs 1.78），布局只能按视觉语言重排，逐像素对齐既不必要也不可行；A 级证据用于主菜单类页面与 §6 中有原版截图的游戏内界面（布局/信息/流程逐项可见）。

Ruffle 可复现：`powershell -File tmp/ruffle_nav.ps1 -Steps "wait:30;shot:name"`；**2026-12-08 已用 `tmp/ruffle_live_launch.ps1`（常驻启动）+ `tmp/ruffle_live_act.ps1`（逐步 wait/shot/click）进入游戏内**。实测链路：启动页「开始奥德赛」→ **音频页（开启/关闭声音）**→ 主界面「开始游戏」→ 3 存档槽 → 难度三卡 → 开场漫画（点右侧 SKIP 圆箭头 (978,157)，文字标签不可点）→ Lobby（世界地图）。游戏内截图 `tmp/shots/orig/ingame_*.png`，方法与逐界面对照见 `docs/ruffle-ingame.md`。旧结论「Ruffle 未进入游戏内」作废。

覆盖矩阵（56 格 = 14 系统 × 4 维）：**布局 A=6/B=0/D=8**（训练场、招募、职业图鉴、联赛、任务、战斗/世界地图已有原版截图逐项对照；黑市、地下城、Battlethon、升级设施、围城、成就、终局、职业进阶仍无原版截图，保持 D 推断）；信息以 C 级为主，其中 3 项存在 null 字段（招募稀有度、任务标题、编队上限）；流程 C=14；数值 C=13/D=1（黑市汇率表未导出）。主菜单/Hub/启动流程另列 5 项，其中主菜单为 A 级。

## 2. 审计清单：14 系统 × 4 维

| 系统 | 布局 | 信息 | 流程 | 数值 | 主要证据 |
|---|---|---|---|---|---|
| 训练场 | A 左单位卡+右 6 项网格（§6） | C XP/阶位/TP；缺真实训练天数 | C 训练→进阶→战斗入口 | **B1 曲线占位** | `training_system.gd:12-13`；`01_training.png` |
| 招募 | A 地点四卡+候选页签（§6） | B7 稀有度/编队上限 null | C 搜索→7 天窗口→入选 | C 工资/等级路径正确 | `recruitment_system.gd:280,384`；`data/recruitment.json` |
| 职业图鉴 | A 8×5 网格+右大卡（§6） | C 47 职业 11 项 | D 解锁态 | C 47 节点 | `class_stats.json` |
| 职业进阶 | D 左中右三栏 | C 中文技能标题/描述 | C 进阶链+25 技能 | C 20/50、10/20/40/80/100 | `classadv_system.gd:74-84` |
| 黑市 | D 图集原图 | C 5 档/阵营 bonus | C 双向兑换 | **A6 汇率表 null** | `market.json tables` |
| 地下城 | D 三层列表 | C 7 层 32 房/BOSS/门槛 | C 进度 -1/0/1..N | C 难度 3/3/4/5/5/5/5 | `dungeon.json` |
| Battlethon | D 左中右 | C 连胜/奖励/成就 | C 胜+1 输清零 | C 累进公式逐值核对 | `battlethon_system.gd:64` |
| 升级设施 | D 4×4 卡 | C 16 项原文 | C 费用链 | C 费用 [1500,3000,20000,50000] | `upgrade_facility.json` |
| 联赛 | A 对阵卡+记录三格（§6） | C 4 层/将军/奖励 | C 赛季节奏 | B11 首场间隔忽略 | `league.json`；`league_system.gd:46` |
| 围城 | D 14 行+城堡图 | C 费用/天数/敌军 | C 状态机 | **B10 门槛启发式** | `siege_system.gd:63-78` |
| 任务 | A 4 派系+详情+结算（§6） | **B8 标题/描述 null** | C 接受→计时→结算 | C 87 条奖励/耗时 | `quests.json` |
| 成就 | D 表格（非徽章墙） | C 54 条/640 点 | **B9 无自动触发** | C 存档直读 | `achievements.json` |
| 世界地图 | A 地图视图+顶栏（§6，原版无领地卡片） | C 名称/类型/价格 | **A4 金币直接购买** | C 价格表 | `world_map.gd:163-177` |
| 终局 | D 评级页 | C 7 项明细 | C LeagueComplete 触发 | **A5 三项输入恒 0** | `end_game.gd:197-250` |

## 3. 差异清单

### P0（影响玩法）

| ID | 系统·维 | 原版行为 | 重制现状 | 证据 | 建议 |
|---|---|---|---|---|---|
| A1 | 战斗·流程 | 每场任务/围城/联赛/地下城/Battlethon 进 `UnitBattleManager` 战斗，结果由战斗决定 | 5 个界面用「打一场（胜/负）」按钮直接调 `resolve(...,true)`；`battle.tscn` 仅训练场可进且固定 5v5 演示（四维/加成硬编码） | `quest.gd:310`、`siege.gd:312`、`league.gd:149-150`、`dungeon.gd:153`、`battlethon.gd:174`；`battle.gd:23-26,90-133` | 定义 `BattleRequest{编成,难度,战场}` + 结果回写；先接任务链 |
| A2 | 全局·流程/数值 | 开局选 Normal/Hard/Insane，敌人数值按难度缩放（HP×1.2+15 等） | 无开局难度选择与存档字段；战斗不调用 `apply_difficulty`（该函数仅定义、无调用）；仅终局把难度当评分标签 | `unit_stats.gd:96`；`end_game_system.gd:127-134`；grep 无战斗侧调用 | 主菜单加难度选择→写 `save.difficulty`→battle 调用 |
| A3 | 升级设施↔招募·流程 | 行政厅 LV 解锁森林/山地/城市招募 | 设施写 `data["upgrade_facility"]`，招募读 `data["facilities"]`，只有调试键 F1 写后者 → **升级行政厅不解除招募锁定** | `upgrade_facility.gd:11,67`；`recruitment.gd:95,602`；`recruitment_system.gd:229` | 统一键名（推荐 facilities）+ 存档迁移 |
| A4 | 世界地图/围城·流程 | 领地是围城战的目标（世界地图为地图视图；该点属 D 级推断） | 地图「点卡片花金币直接 liberated」；围城写 `siege_points`，两者互不读；终局领地统计只读 `locations` | `world_map.gd:163-177`、`siege.gd:15`、`end_game.gd:211-218` | 地图改为只读视图；解放/攻占共用一份 location 状态 |
| A5 | 终局·数值 | 7 项：领地/升级/声望各 ×2000、独特 ×1000、名人堂 ×1000、资源 ≤500、难度 0/1000/2000、时长 1500 | 未传 `achieved_achievements`/`total_achievements`/`gold`/`kurestal`/`difficulty` → **名人堂、资源、难度三项恒 0**；升级用 /16（原版 /41）；声望用完成数/87（原版声望/12）；独特用 `total_units` 占位 | `end_game.gd:197-250`；`end_game_system.gd:215-255`；`end_game.json score.terms` | 按 JSON 的 `stat_key` 组装快照；补 achievements/gold/difficulty |
| A6 | 黑市·数值 | 金币↔Kurestal 双向 5 档兑换 | 移动版汇率表未导出，默认 `use_reference=false` → **核心兑换不可用**，只显示「报价不可用」 | `market.json base_percentage/tables=null`；`market_system.gd` | Frida 运行时 dump（唯一路径）；界面明示阻塞（已做） |

### P1（明显体验差异）

| ID | 系统·维 | 原版行为 | 重制现状 | 证据 | 建议 |
|---|---|---|---|---|---|
| B1 | 训练·数值 | `trainingDays=[0,6,6,6,6,9,12,12,12,12,12,15]`、`trainingTP=[0,3,3,3,3,4,5,5,5,5,5,8]`，花 TP 买训练天数 | `XP_BASE=100 / ×1.5`、每天 +50XP、耗 1TP（自标 TODO） | `training_system.gd:12-13,36`；`restore-upgrade-endgame.md` §3；`day_loop_system.gd` 已含真实曲线 | 训练场改用 `DayLoopSystem` 的 plan/advance_training |
| B2 | 主菜单·布局 | o4_town：logo 左上、右赞助+PREMIUM 区、橙色「开始游戏」+两枚次级按钮、右下国王、底栏版权/音量 | logo 居中 400×327、仅「继续/退出」两枚紫色按钮、无赞助/版权/音量/国王 | `o4_town.png`；`tmp/audit/remake_main_menu.png`；`main_menu.gd:38-40,78-85`；`klo_ui.gd:190-195` | 按截图重排；主行动用 `ACCENT_ORANGE` |
| B3 | 启动流程·流程 | 启动页「开始奥德赛」→主界面→3 存档槽→难度→开场漫画→游戏 | boot→主菜单→Hub；单档 `savegame.json`；无漫画（工程内无漫画帧素材） | `o1_menu/o8_b/o9_b/o10_c`；`boot.gd:8-12`；`save_system.gd:6` | 补 3 槽存档；漫画帧从 SWF 提取（Ruffle 已有 o10~o12 帧） |
| B4 | Hub·信息/流程 | 主城场景 + 热点入口 + 资源/日期信息 | 2 列 13 个纯文字按钮，无 Gold/Kurestal/TP/日期；**「终局」指向不存在的 `endgame.tscn`** | `hub_02.png`；`game_hub.gd:22,42-58` vs `scenes/end_game.tscn` | 修路径；顶部加资源条；入口换场景热点或图标卡 |
| B5 | 升级设施·流程 | 16 项效果：围城战利 ×1.2、费用 ×0.8、训练 ×2、任务奖励/声望、领地收入 +20%、水晶双倍 | 仅 MAX TP 接线（day_loop）；`apply_siege_cost/training_multiplier/unlocked_quest_factions` 无调用 | grep 仅定义；`day_loop_system.gd:837` | 在围城/训练/任务/市场结算点接入 effects |
| B6 | 日循环·流程 | `OnDayPassed` 广播 + TP 按月刷新 + 周/月事件 | 各界面只调 `DLS.advance(1)`；`tick`（月刷新/事件）无调用 | `day_loop_system.gd:369-460`；grep `tick` 无场景调用 | 在 Hub 每回合调 `tick`，或 advance 内联月逻辑 |
| B7 | 招募·信息 | 20 槽候选、unique 角色先占名额、稀有度名/色、编队上限 | unique 不投放（恒 null）、稀有度名/色 null、编队上限「未导出」 | `recruitment_system.gd:384,431`；`recruitment.gd:435,535` | 补 `AddUniqueCharacter`（投放点已登记）；稀有度留空标注 |
| B8 | 任务·信息 | 任务有标题/描述/敌人组成 | `title/description/enemy_type=null`，列表首列直接显示 `q_royal_01` 之类 id | `quests.json:royal_01`；`quest.gd:227-228`；`overview_6.png` 任务页 | 从 stringliteral 按顺序映射（已有锚点思路）；界面先显示「文本未导出」而非 id |
| B9 | 成就·流程 | `AddAchievementCount` 被玩法事件调用 | 仅手动 +1 按钮，无自动触发 | `achievement_system.gd:56`；`achievement.gd:236` | 在胜场/击退/招募等事件点挂钩 |
| B10 | 围城·数值 | 围城门槛来自原版（未导出） | 门槛 = `enemy.total_stats×0.8`（自标 heuristic）；玩家战力 = `Σ(tier×10+level²×100)` 自造；空存档 0 → 初期全锁 | `siege_system.gd:63-78`；`siege.gd:99-103` | 保持标注；改为按编队/等级可调，或等原版数据 |
| B11 | 联赛·数值 | 每层首场间隔 `days_to_first_match` 14/42/42/42（SWF 构造） | 统一 `days_left=28`，字段未消费 | `league.json`；`league_system.gd:46,85` | 首场用层内 `days_to_first_match`，其后 28 |
| B12 | 经济·数值 | 初始资源应够启动循环（未导出） | 占位 100 金 / 50 水晶 / 10 TP；招募最低 500 金 → 开局不能招募 | `save_system.gd:57-62`；`recruitment.json places` | 先做任务线获金，或把占位调到 ≥500 并标 TODO |

### P2（细节）

| ID | 系统·维 | 差异 | 证据 | 建议 |
|---|---|---|---|---|
| C1 | 全局·布局 | 默认无衬线+描边，原版粗衬线/中文风格；92px 徽章糊 | `klo_ui.gd:234-246`；`ui-restore.md` §五 | 引入原版近似字体（如 Noto Serif SC），徽章 2× |
| C2 | 全局·布局 | 底色 `#291E3B`（原版紫 `#37165A`）；主行动橙仅 `royal_button` 使用，主菜单/Hub 用紫 | `main_menu.gd:9`、`game_hub.gd:25`；`klo_ui.gd:350,680`；`klo_ui.gd:190-195` | 主行动统一 `ACCENT_ORANGE` |
| C3 | 成就·布局 | 行表格 + 单徽章列；推断原版是 7 列徽章墙 | `overview_6.png`；`ui-restore.md` §二 | 改 7 列网格，试 61 个连通域 rect |
| C4 | 图集·信息 | 硬编码 rect 与权威表有 6~9px 偏差（LOGO 1147,649,446,364 vs `ui_mainmenu_logo` 1138,636,467,388）；35 图集约 23 个未接（EndGame/UpgradeFacility/ClassAdvPE/Credit/Setting/Premium/Dungeon1-7…） | `klo_ui.gd:30`；`ui_sprites.json` | 改用 `sprite_from` 统一取 rect |
| C5 | 世界地图·布局 | MapAtlas 被 `dim(0.26)`+tint 压暗，地图细节几乎不可见 | `world_map.gd:54-62`；`02_world_map.png` | 降 dim、卡片半透明 |
| C6 | 联赛·布局 | 横幅 400px 与表头 1200px 行宽不匹配 | `league.gd:105,136` | 横幅随行宽或居中加底衬 |
| C7 | 战斗·流程 | 「进入战斗」固定演示，无编成/难度/战场选择 | `battle.gd:90-133`；`training.gd:122` | 与 A1 同源，随 BattleRequest 解决 |
| C8 | 围城·布局 | 未开放按钮被 disabled 样式压暗 | `siege.gd:253-264`；`ui-restore.md` §五⑤ | 加「未开放」灰底专用样式 |

## 4. 优先修复建议

1. **A3（半天）**：统一设施存档键——一行改动，直接解除招募 3 个地点的死锁。
2. **A4（1~2 天）**：世界地图改只读、与围城共用状态；终局领地统计改读共用键。
3. **A5（1 天）**：按 `end_game.json` 的 `stat_key` 组装快照（补 achievements/gold/kurestal/difficulty、分母改 41/12），评级即可回到规格。
4. **A1+B12（3~5 天）**：`BattleRequest` + 结果回写先接任务；同时修初始资源。
5. **A2（1 天）**：难度选择 + 存档 + `apply_difficulty`。
6. **B1/B5/B6（2~3 天）**：训练曲线与设施效果接线（day_loop 已备好数据）。
7. **B2/B4 + C1/C2（2 天）**：主菜单/Hub 按截图重排（截图与代码证据齐备，收益最直观）。
8. **B8/B9（2 天）**：任务文本映射、成就事件挂钩。
9. **B3（3 天+）**：3 存档槽 + 难度 + 开场漫画，属流程大件，放最后。

## 5. 未验证与不冒充声明

- **原版截图未覆盖**（2026-12-08 更新）：**黑市、地下城、Battlethon、升级设施、围城、终局、成就、职业进阶**仍无原版截图（本轮 Ruffle 会话未进入这些界面：前六者入口未找到、可能属移动版/需通关推进；进阶推断位于单位详情内，未截到）。其布局结论仍为 **B/D 级推断**：依据图集 rect、序列化数据与可复现视觉语言（紫 `#37165A`、橙 `#FEBD00`、紫卡+橙卷花边、底部版权条），**未逐像素对照**。**已覆盖**：训练场、招募、职业图鉴、联赛、任务、世界地图（Lobby）、战斗、设置、每日收入结算、联赛排名——见 `docs/ruffle-ingame.md` 与 §6。
- **材料缺口（不是实现错误）**：黑市移动版汇率表、任务标题/描述、稀有度名/色、编队上限、声望阈值、围城奖励/门槛、联赛 rating 公式、地下城通关奖励（原版本身不存在）、终局三项权重对应输入未导出。重制已按「null + 明示」处理，本审计不判为伪造。
- **已修正的旧结论**：`slice-status.md` §5 仍称「技能未实现」「6 界面推断」；实际 `battle_system.gd` 已实现 Blast/Heal/Regen（`battle-skills.md`），文档滞后于代码。
- 本审计仅基于静态代码/数据/截图 + 抽样运行 3 份 headless 测试（`test_battle` / `test_end_game` / `test_recruitment` 均 ALL PASS）；未跑全量 25 份。测试只验证公式与序列化，不覆盖 §3 的系统间接线，**测试绿灯不等于还原度**。

---

附：审计临时产物 `tmp/audit/remake_main_menu.png`（重制主菜单实拍）与 `tmp/audit/shoot_menu.ps1`。

## 修复记录（完善 pass 2，2026-12-07）

本审计的 P0/P1 差异已由后续完善 pass 修复：

| 审计项 | 状态 | 修复 |
|---|---|---|
| A1 战斗不参与结算 | ✅ | 五系统「进入战斗」：`GameState.goto_battle_with(ctx)` + `apply_battle_result` 按来源回写 |
| A2 难度缺失 | ✅ | 主菜单三卡 → `SaveSystem.data.difficulty`；`UnitStats.apply_difficulty` 接入敌人（玩家不缩放） |
| A3 设施↔招募断键 | ✅ | 存档键统一 `upgrade_facility`（单一事实源 + 旧键迁移），行政厅解锁招募地点生效 |
| A4 地图/围城双轨 | ✅ | `locations[id].liberated` 为事实源；围城攻占写入 `game_state._writeback_siege` + `siege._quick_resolve`；读取并集兼容旧档 |
| A5 终局输入不全 | ✅ | 快照补 achievements/gold/kurestal/difficulty；分母 41/12/10–13 |
| A6 黑市汇率 | ✅ | **C# 字段初始化器解出**（global-metadata FieldDefaultValues）：金→水晶 `[[1200,1],[5900,5],[11600,10],[22600,20],[55000,50]]`、水晶→金 `[[2,1000],[4,2000],[9,5000],[16,10000],[30,20000]]`、`iBasePercentage=5.0`、28 天开放 14 天；成交已启用 |
| B1 训练曲线 | ✅ | `training_system` 读 `DayLoopSystem.TRAINING_DAYS/TP`（12 档真实值） |
| B5 设施效果 | ✅ | 训练 XP×2 / 围城战利×1.2 / 费用×0.8 / 任务声望×2 全接线 |
| B6 日循环 tick | ✅ | `DayLoopSystem.tick_day/tick_days`（TP 按月刷新） |
| B7 招募 unique | ✅ | `EventUniqueCharManager` 机制还原（按天累加开关、每轮最多 1 个），13 条按地点投放 |
| B8 任务标题/描述 | ✅ | 移动版 stringliteral 提取 **85/87 条**（与 SWF 文本交叉验证） |
| B9 成就自动触发 | ✅ | 54 条 description 推 trigger，quest/recruitment/siege 已接线 |
| B10 围城门槛 | ✅ | 删自造 heuristic，恢复 `EventState=AVAILABLE` + `gold≥siegeCost` |
| B11 联赛首场 | ✅ | `first_match_days` 14/42 + 后续 28 |
| B2 主菜单/存档/开场 | ✅ | 3 存档槽 + 开场漫画（TKL2Intro 抽 12 帧）+ 启动页 + 制作组 + 音量 |
| B12 黑市不可成交 | ✅ | 见 A6 |

遗留（本轮未做，如实）：
- 初始资源 100 金 < 招募 500 金（**原版数据本身**，玩家先打联赛/任务赚钱）
- 国王立绘、PREMIUM 徽章原图、Kurechii 标识抠色、漫画中文旁白（素材未导出/未擅自添加）
- 技能接触协程正文、loopHold 动画帧（需美术补帧）
- 成就剩余 5 类事件（battlethon/dungeon/league/facility/class）接口已留、未接线

## 6. 游戏内对照（本轮，2026-12-08）

Ruffle 已进入游戏内（`tmp/shots/orig/ingame_*.png`，方法见 `docs/ruffle-ingame.md`）。以下为**截图直读**的对照结果，取代 §5 中「游戏内全部界面无原版截图」的旧陈述。

| 系统 | 原版界面（截图） | 重制对应 | 布局 | 信息 | 流程 |
|---|---|---|---|---|---|
| Lobby/主界面 | `ingame_main_lobby.png`：世界地图 + 顶栏 日期/金币/水晶/TP + 7 图标导航 + 底部 5 孔编队条（锁孔 −3000） | `hub_02.png` 王座厅 13 文字按钮 | **D**：入口形态完全不同 | 原版有日期/资源/编队/倒计时，重制无 | 原版点地图推进天数，重制按钮进场景 |
| 训练场 | `ingame_training.png`：TP 15/15、左单位卡（四维+沙漏）、右「基础/强化训练」页签 + 6 训练项 +「进行训练」 | `restore/01_training.png`：训练一天(−1TP,+50XP)+进入战斗+进阶 | **C**：同为左卡右面板，右区结构不同 | 原版 6 项日程训练；重制单按钮 | 原版按项训练推进天数；重制 XP 抽象 |
| 招募 | `ingame_recruit_places.png`（乡村/森林/山地/城市，锁→升级主管办公室）、`ingame_recruit_candidate.png`（CYRENO/GALVARIO/ARISTO 页签、四维 6/4/2/8、−1500、7 DAYS LEFT）、`ingame_recruit_progress.png`（进度条） | 地点卡+候选列表（稀有度 null） | **C**：地点卡结构一致 | 候选页签/大立绘/四维/倒计时缺 | 一致（选地点→等天数→入队） |
| 职业图鉴 | `ingame_classdb.png`：8×5=40 格，仅 1 解锁、39「?」，右大卡+级数 | `atlas_classdb.png` 卡前/卡背网格 | **C**：网格+大卡同构 | 未解锁「?」格表现缺 | 一致 |
| 联赛 | `ingame_league_match.png`（你 vs OSMON、1ST BATTLE、联赛记录 1/2/3）、`ingame_league_match2.png`（2ND BATTLE、第 1 格金冠章）、`ingame_league_result.png`（评分 1000→1100、排名 1）、`ingame_league_ranking.png`（4 行排名表：排位/名字/胜/负/评分） | `restore/03_league.png` 信息卡+奖励表+调试按钮 | **D**：缺对阵页与战斗进度三格 | 原版评分/排名/胜负记录逐场可见 | 原版「对阵→战斗→结算→排名」；重制按钮直结 |
| 任务 | `ingame_quest_factions.png`（4 派系，友好/中立+锁）、`ingame_quest_detail.png`（**Mount Aldor. ?**、★、+500 金、3 DAYS、遭遇）、`ingame_quest_result.png`（+500 金/+150 声望/阵营友好） | `restore/05_quest.png` 4 派系页签（标题 null） | **C**：4 派系一致 | 原版标题为英文地名（非中文缺失）；声望/阵营展示缺 | 一致（接受→计时→战斗→结算） |
| 战斗 | `ingame_battle_castle.png`（城堡战场 3v3、双旗+金盾皇冠+分段血条、底部单位栏血条）、`ingame_battle_forest.png`（森林战场，任务战） | `battle.tscn` 固定 5v5 演示 | **D**：多地形/状态条/单位栏未还原 | 原版自动战斗+快速结算 | **A1 未接线**（重制战斗不参与系统结算） |
| 设置 | `ingame_settings.png`：VERSION 1.33/KURECHI STUDIO、MUSIC/SOUND 旋钮、**游戏速度 1X/2X/3X**、职业数据库、主菜单 | 无游戏速度档 | **C**：面板结构不同 | 时间加速缺（影响等待类玩法） | 缺 |
| 每日收入 | `ingame_income.png`：点地图 → 税收 +200/声望 +0/总收入 200/水晶 +0 | `DayLoopSystem.tick_day` 无结算面板 | **D** | 收入明细缺 | 原版每日结算面板，重制静默 |

**新发现（可回填代码/文档）**
1. 原版开场链路多一步：启动页「开始奥德赛」→ **音频开关页（开启/关闭声音）** → 主界面；重制 boot→主菜单少这一层（B3 需补）。
2. 联赛评分实测：胜一场 **1000→1100（+100）**，对手 MACK/OSMON 失败后 1000→950（−50）；联赛记录三格「1/2/3」逐场点亮，胜格显示金冠章——可作 rating 公式与 UI 还原依据。
3. 任务标题本就是英文（`Mount Aldor. ?`），重制 B8「从 stringliteral 按顺序映射」可优先产出英文地名而非留 id。
4. 招募锁定原因写死在 UI：「升级主管办公室」「升级任务工会」——A3 修复方向正确（设施驱动解锁）。
5. 训练消耗：乡村招募 5 天 −500 金；训练 TP 15/15 上限、单次消耗待测；编队第 3/4 孔解锁价 3000 金。
6. 存档链路可用：`%LOCALAPPDATA%\ruffle\SharedObjects\localhost\#kurechii\TKLO_01a.sol` 与 `TKLO_Globala.sol` 已生成，后续可直接注入 AMF3 跳过开场。

**卡点与已排除**
- 非 SDK 阻塞：`lvlboost/herokuapp` 请求 `InvalidDomain(#2032)` 持续失败不影响游戏内；Kongregate shadow services 正常加载；进程稳定。
- 真卡点：自动化时序（界面切换 3–6s，固定等待会点到未就绪帧）与窗口脚本 bug（`SetWindowPos` 把窗口移到 (0,0)；点 y<30 命中标题栏会关闭/最小化，造成「NO WINDOW」假象）；漫画 SKIP 只能点右侧圆箭头。
- 未截到：黑市、地下城、Battlethon、升级设施、围城、成就、终局、职业进阶（入口未找到/未推进到）——保持 §5 的 B/D 推断，不冒充 A 级。

### 6.2 补截第二轮（2026-12-08 晚，1:1 参数）

方法见 `docs/ruffle-ingame2.md`：`--no-gui --width 700 --height 480 --scale exact-fit`，客户区 700×480，截图 1:1。
上一条「未截到」中 **Battlethon / 升级设施 / 成就 / 职业进阶 已补到原版截图**；黑市、围城、终局仍卡住；**地下城原版不存在**。

| 系统 | 原版界面（新截图） | 重制对应 | 布局 | 信息 | 流程 |
|---|---|---|---|---|---|
| 升级设施 | `ingame_upgrade_select.png`（设施/部队双卡）→ `ingame_upgrade_facility.png`（4 线×5 格，升级 −1500） | `upgrade_facility.tscn` 4 线×4 级平铺 | **D**：缺「升级选择」导航层，格数表现不同 | 原版单格单价 1500→3000 递增；重制纯数据列表 | 原版两级导航 + 部队/高级职业入口；重制单页 |
| 成就 | `ingame_achievement.png`：排名奖章 + 进度 10/50 + **每月收入加成** + 最近成就 5 格 + 总结/细节列表双页签 | `systems/achievement.png` 单页 54 行清单 | **D**：奖励向界面 vs 数据向调试页 | 原版有等级/月收入；重制无 | 原版与联赛解锁挂钩（`d_CurrentLeagueState==1 && d_NoLeague`） |
| Battlethon | `ingame_battlethon.png`：居中弹窗 + 大徽章 START 戳 + 下一场奖励 200 金/1 晶 + 最佳纪录 | `ui_battlethon.png` 1302×776 三栏调试面板 | **D**：弹窗 vs 全屏数据面板 | 原版只 2 个数字；重制逐场奖励表 | 原版按月开赛、连胜清零 |
| 职业进阶 | `ingame_class_advance.png`：5 职业页签 + 3×5 节点（−10 水晶）+ 进阶链 | 训练场「进阶：游侠/猎手」 | **D**：独立界面 vs 训练场子区 | 原版按职业分页给整条链；重制 2 条分支 | 原版前置＝战斗总部 Lv2（升级设施），重制＝Lv5+20 Kurestal |
| 联赛（补充） | `ingame_league_match_5slot.png`（第 2 层 5 场）、`ingame_league_rewards.png`（1st 3000+50 … 4th 800+20，42 天倒计时） | 固定 3 格/单季 | **C→D** | 原版场次随层数递增；重制固定 | 评分每胜 +100（1000→1100→1200→1300），对手失败 −50 |

**卡点（保持未验证，不冒充）**
- 黑市 / 围城：入口是战斗地图热点（`§_-Hx§.as §_-F3§` case 6 → `ui_BlackMarket.addMe()`、case 7 → `ui_siegeUI.§_-4f§`）。
  实测大厅地图 8 个标记全部无响应（只推进天数/弹联赛/弹月结）；改存档 `d_SiegeUnlocked` 后重载仍无热区。需真实进度。
- 终局：需越过第 4 层联赛（`LeagueComplete=1`），本轮只到第 2 层。
- **地下城：Flash 原版无此界面**（SWF 无 Dungeon/地下城/地牢 字符串，AS3 无对应类）。`dungeon.tscn` 应标为自加系统，不进还原度分母。
- 成就/升级设施的截图是**存档注入**（改 `.sol` AMF3 布尔位 `d_AchievementUnlocked`/`d_UpgradeUnlocked`/`d_BattlethonModeOn`，备份 `tmp/TKLO_01a.sol.bak`）后取得，非正常通关进度。
- 界面**本地化缺字**是原版事实：Battlethon 正文只剩标点、成就标题只剩「!」、战斗结算奖励区空白——重制中文文案不能以「原版缺失」为由省掉。

### 6.3 补截第三轮：围城拿到 / 黑市仍未拿到（2026-12-08 夜）

方法见 `docs/ruffle-ingame3.md`（AMF3 `.sol` 解析 + `activatedBoo`/`_onGoingDays` 注入，备份后还原）。

| 系统 | 原版界面（新截图） | 重制对应 | 布局 | 信息 | 流程 |
|---|---|---|---|---|---|
| 围城 | `ingame_siege.png`：单领地弹窗（左缩略图 + 难度★1 / 角色 ATTACKER / 攻城开销 −210 / 3 DAYS / HILLTOWN 月 +400 金 +2 晶 +1 / 后退·遭遇） | `restore/04_siege.png`：14 行领地列表 + 战力/天数/已占三格 | **D**：弹窗 vs 全屏列表 | 原版有攻/防角色与月收益；重制是费用/战力/状态表，奖励未导出（TODO） | 原版由「地图被围攻事件」驱动；重制是常驻列表 + 第 N 天结算（无事件前置） |

**新增事实**
- 围城/黑市是「日常事件」：`dailyEventChecker` 每天 +1，围城首轮 35 天、黑市 29 天；触发时自动把地图平移到该点。
- **真实门槛是 `activatedBoo`**：只在打穿 3 层联赛（`d_TotalLeagueWentThrough>2 && d_NoLeague`）后由
  `UnlockFeatures()` 置 true；否则 `§_-Dk§/§_-8X§.nextDay()` 直接跳过，计数根本不动（实测 16 天后 `_CountDownUntilNextMarket` 仍为 7）。
- 围城 UI 的点击入口是**被染红的城镇图标**（`§_-Ty§[i].siegeState == §_-6k§`），不是围城图标本身。

**卡点（保持未验证，不冒充）**
- **黑市未拿到**：注入 `activatedBoo=true` + 计数 28 后地图上无可点图标；改「游戏回写过的 8079B 存档」再注入会导致**读档卡死在 LOGO 屏**（已回滚）。
- 终局未动：需第 4 层联赛 `LeagueComplete=1`。
- 存档已还原至 `tmp/TKLO_01a.sol.bak`（8051B）；本轮备份 `tmp/TKLO_01a.sol.bak3`、`tmp/TKLO_01a.sol.bak4_real`（后者为损坏的混合存档，勿用）。
