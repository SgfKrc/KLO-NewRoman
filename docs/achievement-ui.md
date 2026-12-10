# 成就界面还原报告（奖励向：奖章等级 + 月收入 + 最近 5 格 + 双页签）

> 交付物：重做的 `project/scripts/scenes/achievement.gd`、`achievement_system.gd` 新增推导层、
> 更新后的 `tests/test_achievement.gd` / `test_achievement_wire.gd`、本报告。
> 未改 `game_hub` / 其它 scenes / systems / autoload；`data/achievements.json` **未改**（奖励全部由 points 推导）。
> 权威对照：`tmp/shots/orig/ingame_achievement.png`（Ruffle 原版实拍，700×480）。

## 0. 运行与测试

```bash
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_achievement.gd
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_achievement_wire.gd
bash tmp/run_tests.sh     # 全量 32 个 headless 测试
```

`test_achievement` 新增「medal/income」「recent」「ui smoke」三组断言（含场景实例化：双页签切换、
最近 5 格、54 行列表）；`test_achievement_wire` 新增 `reward_dashboard`（等级/收入/最近 5 格与事件联动、
UI 只读系统推导的静态校验）。**全量 32/32 PASS**。

## 1. 重做映射（实拍直读 → 实现，1280×720）

| 原版实拍 | 重制实现（节点 / 坐标） |
|---|---|
| 紫渐变标题栏 + 左端点装饰 + 右上 ✕ | `TitleBar` y 34..74（`#74588F` 上深下浅 + 两点）+ `Close`/`Help` 按钮 |
| 左上大圆形奖章（金辐条 + 紫盘 + 骑士） | `MedalBig` (150,100,176,176)，按等级取 NotificationAtlas 金章；0 点用灰章 |
| 「（ 收入： [金] 0 + [晶] 0 / 每月 ）」 | `Income` 行 (370,158)：文字 + `ui_league_resource_{money,crystal}_big` 图标 |
| 金色进度条 + 右下「10 / 50」 | `MedalProgress` (370,196,770,24) 紫槽 + 金填充；`ProgressText` 右下「Lv.N / 50」 |
| 「最近的成就」+ 5 个圆形格（1 亮 4 暗） | `Recent5`：圆心 y=354、步长 200、半径 52；已解锁金章 + 名称，未解锁 `bg_empty` 暗圆 + N/A |
| 底部「总结」「细节列表」双页签 | `TabSummary`/`TabDetail` y 546..586，激活页签浅紫（实拍同款） |
| （原版未拍到细节页） | `PageDetail`：统计行 + 表头 + `DetailList` 54 行（滚动，每行 +1 调试） |
| （原版无） | 概览 4 格（已解锁/成就点/等级/月收入）+ 收入公式行 + 下一级所需点数 |

总结页与细节页同区域切换（`PageSummary`/`PageDetail` visible），数据同源 `AchievementSystem`。
底部保留 8 个事件模拟按钮（调试）+ 状态行 + 返回，不侵入弹窗主视觉。

## 2. 数据推导（原版表未导出 → 重制约定，集中在 3 个常量）

`AchievementModel`（10 字段）没有等级/收入字段，原版等级表与收入表未导出。本重制按已得成就点线性推导，
常量在 `achievement_system.gd`：`MEDAL_LEVELS=50`、`INCOME_GOLD_PER_POINT=2`、`INCOME_CRYSTAL_PER_POINTS=40`。

- **奖章等级**：640 点均分 50 级 → 12.8 点/级；`level = floor(points / 12.8) + 1`，夹在 1..50。
  进度条 = `points / 640`（整条进度），右侧「Lv.N / 50」（原版 10/50 即等级/满级，实拍条长约 20% 与之一致）。
- **月收入**：`金 = points × 2`、`晶 = floor(points / 40)`。**0 点 = 0 金 + 0 晶**，与原版实拍同屏数值一致。
- **最近 5 格**：只取已解锁，按 `achieved_time` 倒序（同秒按列表序号稳定），最多 5 条；不足补 N/A。
- 自检：5 条解锁（D6+D7+R16+R15+B1 = 120 点）→ Lv.10 / 50、240 金 + 3 晶；满 640 点 → Lv.50、1280 金 + 16 晶。
  这两组数值写进了测试，改常量必须同步改测试（防止 UI/文档漂移）。

## 3. 截图与对比

- 重制：`tmp/shots/achievement/ach_summary.png`（Lv.10 态）、`ach_summary_empty.png`（空档）、
  `ach_detail.png` / `ach_detail_empty.png`（细节页）。
- 并排：`tmp/shots/achievement/ach_compare.png`（左原版实拍、右重制 Lv.10 态）。
- 复现：`G --path project --script F:/sgfd8314/klo_remake/tmp/ach_shot.gd`（脚本为临时的，不进测试套件）。
- 逐项核对：标题栏配色与页签双色、奖章位置、收入行措辞与图标位、进度条槽/金填充/右侧 N 名 50、
  「最近的成就」居中标题 + 5 格等距 + 未解锁 N/A、双页签底部整条——均与实拍同构。

## 4. 差异与未还原（如实标注）

1. **大徽章图案**：原版是专用的「金辐条环 + 紫盘 + 橙色骑士」等级徽章，导出图集里没有；
   重制改用 NotificationAtlas 的同系列金色圆章（等级驱动，等级越高换图），观感接近但纹样不同。
2. **收入数值**：实拍是 10/50 且「0 金 + 0 晶」，说明原版收入在那一刻未结算/未开放；重制按点数线性给收入，
   因此同等级下收入 > 0。等级/收入均为**推断值**，不是还原值（`?` 按钮与界面底栏都标了）。
3. **帮助按钮**：原版 `?` 在内容区右上；重制移到标题栏（与 ✕ 并排），避免压住进度条与成就点文字。
4. **整页 vs 弹窗**：原版是盖在游戏 HUD 上的模态窗；重制是整页（`GameState.goto_achievement` 入口不变），
   背景保留紫罗兰舞台 + 弹窗形态面板。底部事件模拟栏/状态行/返回按钮是重制新增（原版没有）。
5. **新增信息层**：概览 4 格、收入公式行、「距离下一级还需 N 点」为可用性补充，原版实拍没有。
6. **细节页**：原版实拍未拍到列表页，表头列与行样式沿用旧版成就列表（缩到 1000 宽），
   行内「+1」保留为调试入口（正式触发在 quest/recruitment/siege 等场景）。
7. 未加原版内容区的噪点纹理（需要额外素材，纯色块更稳）。

## 5. 接线与不改动项

- 事件钩子不变：`AchievementSystem.on_event` → `add_count`，存档键 `achievements_state` 不变，
  与 quest/recruitment/siege/battlethon/dungeon/league/upgrade_facility/classadv 的既有接线完全兼容。
- `achievement_system.gd` 只**新增**推导函数（`medal_summary` / `monthly_income` / `income_formula` /
  `recent_achievements`），未改动任何已有函数语义，其它场景不受影响。
