# 训练场重做（第三轮）：原版实拍对照 + 训练项效果

只写 `scripts/scenes/training.gd`、`scripts/systems/training_system.gd`、`data/training.json`（新增）、
`tests/test_training*.gd`、本文件。未改 day_loop / 设施 / 联赛 / hub。

权威对照：`tmp/shots/orig/ingame_training.png`（Ruffle 实拍）。
截图：`tmp/shots/training_01_rest.png`（对齐原版的休息态）、`training_02_progress.png`（训练中 3/6）、
`training_compare.png`（并排）。

## 1. 关键语义澄清：12 档曲线 = 12 个训练项

上一轮把 `TrainingManager.trainingDays/trainingTP`（12 档）当「等级档位」。本轮反汇编确认：
**`TraningEnum`（TDI 4044）12 项的顺序就是曲线下标** —— `TrainingManager.trainingState` 既写入
`Unit.TrainingType`（0x58），又是 `trainingDays/trainingTP` 的下标；截图默认选中「休息」且进度
条 `0/0`，正对上 `TRAINING_DAYS[0]=0 / TRAINING_TP[0]=0`。所以：

| 训练项 | 下标 | 天 / TP | 训练项 | 下标 | 天 / TP |
|---|---|---|---|---|---|
| 休息 Rest | 0 | 0 / 0 | 剑术 Swordplay | 6 | 12 / 5 |
| 健身 Gym | 1 | 6 / 3 | 骑术 Equestrian | 7 | 12 / 5 |
| 阅读 Read | 2 | 6 / 3 | 辩论 Debate | 8 | 12 / 5 |
| 跳舞 Dance | 3 | 6 / 3 | 棋艺 Chess | 9 | 12 / 5 |
| 游泳 Swim | 4 | 6 / 3 | 摔跤 Wrestle | 10 | 12 / 5 |
| 旅行 Travel | 5 | 9 / 4 | 狩猎 Hunting | 11 | 15 / 8 |

基础 5 项（1~5）+ 强化 6 项（6~11）与截图的「基础训练 / 强化训练」两组、左侧「训练点数」消耗
完全吻合；「休息」= 不安排训练（`ApplyTraining` 在 `trainingState==0` 直接关窗）。

## 2. 效果数据：来源与置信度

数据落在 `data/training.json`（每项 `milestones:[{day,stat,exp}]`）。全部来自
`libil2cpp.so` 反汇编，不是推测：

- `LobbyUnitManager.UpdateTrainingDays`（RVA **0x579030**）对 `trainingState` 的跳转表
  **@0x1046810**（15 槽）解出 12 个分支：每项在 `DaysTrained == N` 时调用
  `UpdateStatPoint(iStatType, iExp)`。
- `LobbyUnitManager.UpdateStatPoint`（**0x579418**）：`iStatType` 0=体/1=力/2=智/3=敏
  （`LobbyUnitManager.statType` 枚举）；经验累到 `requiredExp` 后该属性 +1、经验清零；
  `IsUpgradeActivated(7)`（训练设施全升级）时**经验 ×2**（0x579478 `lsl w22,w22,#1`）。
- `CalculateExpRequirement`（**0x578F1C**）+ `TriangularNumber`（**0x579018**）：
  `requiredExp = 3 + tri(floor(stat/3))`，`tri(n)=n(n+1)/2`。
- 随机项（旅行/狩猎）用 `UnityEngine.Random.Range(0,4)` 抽四维之一（0x5791A4 / 0x579354）。
- `TrainingManager.ApplyTraining`（**0x650420**）：`trainingState != 0` 才扣 `selectedTP`、
  `Unit.TrainingType = trainingState`、`IsInTraining = 1`、`IdleDays = 0`。

里程碑（**high**，跳转表直读）：

| 项 | 里程碑 | 项 | 里程碑 |
|---|---|---|---|
| 健身 | 第 2、4 天 力+3 | 剑术 | 第 2 天 力+3；第 6 天 敏+6；第 10 天 力+3 |
| 阅读 | 第 2、4 天 智+3 | 骑术 | 第 2 天 敏+3；第 6 天 体+6；第 10 天 敏+3 |
| 跳舞 | 第 2、4 天 敏+3 | 辩论 | 第 2 天 智+3；第 6 天 体+6；第 10 天 智+3 |
| 游泳 | 第 2、4 天 体+3 | 棋艺 | 第 2 天 智+3；第 6 天 敏+6；第 10 天 智+3 |
| 旅行 | 第 3 天 随机+4 | 摔跤 | 第 2、10 天 力+3（第 6 天代码无收益） |
| | | 狩猎 | 第 2、5、9 天 随机+5；第 13 天 随机+2 |

所有里程碑天数都 ≤ 该项总天数（旅行 3≤9、狩猎 13≤15），自洽。

**inferred（已在 json 标注）**：
1. 强化 6 项中文名（剑术/骑术/辩论/棋艺/摔跤/狩猎）：原版中文文本未导出，按 `TraningEnum` 英名直译。
2. 「休息」= 不训练 / 不消耗 / 不涨四维：`trainingState==0` 分支直接关窗 + 曲线 0 号档为 0，代码里没有 case 0 的效果分支。
3. 训练项图标：原版 `TrainingIconSmall` 图集未导出。

**todo**：`UnitTraining00` 存档 8 段语义未解（未接）；「休息」是否恢复 IdleDays 未找到写入点。

## 3. 重做映射（原版元素 → 实现）

| 原版（截图） | 重制 |
|---|---|
| 训练点数 15/15 + ? 帮助 | 顶条「训练点数 10/10 + Gold/Kurestal」+ 右侧 `?`；`?` 展开数据来源说明 |
| 左卡：LV 盾徽 + LV1 | `GenericWindowAtlas.ui_trpr_profile_stats_level` 图标 + `LV N` |
| 「选择训练项目」+ TRISTAN | 同位置两行；单位名/职业取自 `units.json` 与存档 |
| 四维 力10/体14/智8/敏10 + ↑ | `ui_trpr_profile_stats_{str,vit,int,agi}` 图标 + 数值 + ▲；选中项会涨的属性亮橙 |
| 训练进度条 0/0 + 沙漏/zZ | 深槽 + 橙填充 + `已训/总天数`（原版 0/0）+ zZ 徽章 |
| 基础训练 / 强化训练 页签 | 两个按钮，选中 `royal`、未选 `ghost`；切组显示 6 张卡 |
| 6 项网格（休息橙选中 zZ） | 6 张卡（2 列 × 3 行）：名称 + 里程碑 + 天数/TP + 图标；选中橙 `#FEBD00` |
| 「进行训练」通栏 | 同位置通栏橙按钮；文案带训练项与消耗 |
| —（原版无） | 底部功能条：推进 1 天 / 进入战斗 / 进阶 / 保存并返回 + 状态行 |

单位卡四维读取：`units.json` 命名实例顶层 `str/sta/int/agi`（`starter_tristan` = 10/14/8/10，
与截图逐项一致）或职业条目 `swf_evidence.swf_stats`（`archer` = 6/4/2/8）。
立绘回退链：`unit_id` → `of_class` → `apk_frames_dir` 末段（Knight 的素材目录实为 `kni`）。

流程保留：选训练项 →「进行训练」`TrainingSystem.start_training`（扣 TP）→「推进 1 天」
`DayLoopSystem.tick_day`（日历 + `DaysTrained` + 每日 XP）→ 命中里程碑 `TrainingSystem.settle_day`
（四维经验，×设施倍率）→ 满天数结业；进阶 / 进入战斗 / 保存返回接线不变。

## 4. 截图对比

`training_compare.png`：左侧原版、右侧重制（同一存档态：TRISTAN 10/14/8/10、TP 满、休息选中）。

一致：左卡纵向结构（LV→名字→立绘→四维→进度）、四维数值与箭头、`0/0`、两页签、
休息橙选中 + zZ、6 项网格、通栏「进行训练」。

差异：
1. 顶栏：原版是紫罗兰大窗口（含关闭按钮），重制沿用项目红色标题条 + 独立 TP 行。
2. TP 上限：原版 15/15，重制 10/10（`DayLoopSystem.TP_BASE_FULL=10` 是推断值，属 B1 遗留，本轮不动）。
3. 训练项图标：原版为专用图标（拳/书/舞鞋/泳者/马车），重制用四维图标 + 文字（旅/狩），素材缺口。
4. 原版左卡有圆点纹理与底部沙漏；重制只有渐变底与 zZ 方块。
5. 重制每卡多出「天数 / TP」和「里程碑」两行，并多一条底部功能条（保留旧功能）；原版靠日循环推进、进阶在别处。
6. 原版四维箭头是浅色三角贴图，重制用 `▲` 字形（`assets/ui/ui_arrow_down.png` 仅 92 个有效像素，调色后不可见）。

## 5. 测试

- `tests/test_training.gd`：新增 3 组 —— `item_data`（12 项 = TraningEnum 顺序、分组 6+6、
  索引即曲线下标、休息 0 天 0 TP、健身 6/3、狩猎 15/8）、`item_milestones`（健身 2/4 天、
  狩猎 2/5/9/13、旅行随机）、`stat_exp`（`req(6)=6 / req(10)=9 / req(14)=13`、满值 +1、
  设施 ×2 只放大经验、非里程碑日与休息不结算、`base_stats_of`）。
- `tests/test_training_flow.gd`：**语义变化** —— 原版默认选「休息」（0 天，不训练），
  测试改为先 `_on_select_type(1)`（健身 6 天 / 3 TP）再买；新增断言「健身 6 天 → 力 6→7」
  （第 2/4 天各 +3 经验，满 `req(6)=6`）。
- `tests/test_training_wire.gd`：训练场段落同样先点选健身再断言「6 天 / 3 TP」。
- 全量：**32 个 headless 测试全绿**（`bash tmp/run_tests.sh`）。

验证：`bash tmp/run_tests.sh test_training`；截图 `bash tmp/shots/seed_training_shot.sh
"res://scenes/training.tscn" training_01_rest.png rest 4.5`。
