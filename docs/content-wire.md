# 内容接线（还原度审计 P1）修复报告

> 目标：把 `docs/restore-audit.md` P1 的 4 项「数据有、界面/流程没接上」补成真接线。
> 原则不变：**材料里读不到的一律 null / todo 并明示，不编造数值**；反汇编结论标出处与置信度。

## 0. 交付物与运行

| 类型 | 文件 |
|---|---|
| 系统 | `scripts/systems/{recruitment,quest,achievement,siege}_system.gd` |
| 场景 | `scripts/scenes/{recruitment,quest,achievement,siege}.gd` |
| 数据 | `data/{recruitment,quests,achievements,siege}.json` |
| 测试 | `tests/test_{content_wire,recruitment,quest,achievement,siege}.gd` |

```bash
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_content_wire.gd
```

未改 `main_menu/boot/save_system/training/league/battle/market/upgrade_facility/world_map/end_game`
与其他 systems；`tests/test_*.gd` 全量 **31/31 通过**（30 个既有 + 新增 `test_content_wire`）。

## 1. 招募 unique 投放（原 B7）

**结论（机制 high）** —— 原版是**开关驱动、一次性、每次最多 1 个**，不是概率表：

1. `EventUniqueCharManager.OnDayPassed(iDay)`（0x59EA64）把 `iDay` 累加到 13 个独立静态计数器
   `iLancerDayCount`(0x28)…`iAndroidGuyDayCount`(0x64)；累计 ≥ `eventDurationDay`(0xDC) 时调用
   `ActivateXxx()` 把 `RecruitmentControl.isUni*Enable` 置 true。
2. `RecruitmentControl.AddUniqueCharacter()`（0x5FFF80）：读 `recruitmentPlace`(0xC) 做 4 路跳转
   （`add w10,w9,#5 / cmp w9,#4 / csel` 结构），逐条检查该地点 unique 的 `isUni*Enable`，
   **第一个为真者**把其 int 常量（0xA0..0xD0）加入候选，随后 `strb wzr` 把该开关置 false。
3. `.cctor`（0x602E7C）把 13 个开关**全部初始化为 false** → 开局不投放。
4. 招募后 `EventUniqueCharManager.DisableRecruitedUniCha(id)`（0x5A30AC）按
   `UniqueCharacter{Lancer=0…AndroidGuy=12}` 关闭该开关。
5. Lancer/Spearman 另有 `EventLancerSpearmanChecking()`（0x6008B0）：`Random.Range(0,100) <= 5`
   （**5%**）且 `isGenTutorialUnits` 为真、未招募。

**接线**：`RecruitmentSystem` 新增 `unique_pool_of/activate_unique/disable_unique/advance_unique_days/
pending_unique/unique_status/attach_unique_to_candidates`；`generate_candidates(..., opts)` 里
先投放 unique（slot 0）再抽 `n-u` 个普通候选。缺省 `opts` 为空 → **不投放**（与原版 cctor 一致，
因此既有测试语义不变）。`recruit()` 招募 unique 时写入 `unique_owned` 并关闭开关。
`data/recruitment.json` 的 13 条按地点登记（urban 1 / forest 4 / mountain 3 / city 5；注意数据里的
`urban` 是**乡镇 Village**、`city` 是**城市 City**，与 `places[].name_zh` 一致），
11 条能落到 `units.json` 的命名实例（`unique_irvine/unique_quinsforth/premium_jeanne`…），
`rarity=3`（Unique）；界面用金色卡片 + `UNIQUE` 角标 + 详情「稀有度 3（Unique）· 招募后不再出现」。

**置信度**：机制/顺序/一次性/5% **high**（反汇编）；`unit_id` 映射 **medium**（units.json 的
`of_class` 对应；`uniqueChampion↔premium_jeanne` 另由 SWF 56550 的 Jeanne 剧情文案交叉）；
`rarity=3` **medium**（字段名 `isUni*` + 成就 R15/R16「Recruit 5/10 Unique Characters」佐证）。

**未解**：`eventDurationDay`/`eventInterval` 是 Inspector 序列化 int，UnityPy 取不到 → `null`，
界面显示「激活门槛 未导出（等原版事件）」，演示用 `F4` 手动模拟 `ActivateXxx`；`unique*` 的
int 常量（13/15/17/18/20/21/22/24/46）语义未定（不是 UnitEnum id）；`iSageWaitingDays` 的 Sage
二次等待逻辑未完全还原；Katrine the Javelineer / Royal Guard 在 units.json 无实例。

## 2. 任务标题/描述（原 B8）

**结论（段→阵营 high / 段内顺序 medium）**：`text_zh.json` 里**没有** `quest_*` 键（670 键中 0 条），
SWF `texts/` 只有 4 个代表任务名（54141.txt）。真正的 87 组文案在移动版
`global-metadata` 的 stringliteral 里，成三段排列：

| 段 | 地址 | 项数 | 阵营 | 任务数 |
|---|---|---|---|---|
| A | 0x16113a8–0x1611548 | 54（`BANDIT` + 53） | blade | 27 |
| B | 0x16115e0–0x1611758 | 48 | golden | 24 |
| C | 0x16117b8–0x16119d8 | 69 | royal 6 对 + shadow 29 | 7 + 29 |

**证据**：① 段内对数与四阵营故事任务数逐一吻合（`quests.json` 的 `story_totals` = 7/24/27/29）；
② 段 A 首任务 `Glory Of The Blades`、段 B 第 13 个 `The Larcenist`、段 C `Enjoying The Dark` 与
`One Step Too Late`，四个名字与 SWF 54141.txt 的 4 个代表任务逐字一致 → 四段即四阵营；
③ 段 A 首项 `BANDIT` 是 `Quest.EnemyType` 串，不属 title/desc。

**接线**：`quests.json` 写入 85/87 条 `title`/`description`（+`_text_confidence`/`_text_source`/
`quest_text_map`）；`QuestSystem.quest_title/quest_description/short_title/has_text`；
任务列表第一列显示**标题**（悬停看完整描述 + id，点卡片状态栏显示描述），
缺文本显示「（文本未导出）」——**不再显示 `q_royal_01` 这类 id**。

**未解**：`royal_07` 文本在 metadata 中未单独出现；`blade_14` 只有描述（标题缺失，0x1611470/
0x1611478 两条连续描述）；`shadow_12` 只有标题（描述缺失，0x16118c8 后直接是 `Burning The Bush`）。
这三条保留 `null` + todo，未猜。段内顺序属推断（metadata 字面量顺序=代码引用顺序），未做逐条 UI 截图比对。

## 3. 成就自动触发（原 B9）

**结论**：原版 `AchievementManager.AddAchievementCount(name, count)` 的**调用点未导出**，但 54 条
成就的 `description` 就是原版文案，事件类型/阈值/匹配值可**逐字**读出（high）。据此在
`data/achievements.json` 给每条加 `trigger{event,kind,metric/threshold/field/value,require,inferred}`，
系统新增 `on_event(state, data, event, ctx)` / `on_events(...)`，三种语义：

- `count`：每次事件 +1（Q1–Q4 任务数、R1–R3 招募数、R15/R16 unique 数、C4/C5 防守数）；
- `threshold`：`ctx[metric] >= threshold` 时 +1（B1–B4 连胜 10/15/20/30、C1/C2 占城 3/7、
  C3 `-1`=全部）；
- `match`：`ctx[field] == value`（D1/D3/D6/D7 地下城、L1–L7 联赛层 + `no_loss`、Q5–Q9 阵营、
  R4–R17 指定 unique、U1–U5 设施、U6–U11 职业线）。

**已接线**（本任务所有权内的场景）：`quest.gd` 结算成功 → `quest_completed`，声望到 Honoured →
`faction_honoured`（四阵营全满再发 `faction=all`）；`recruitment.gd` 招募 → `unit_recruited`，
带 unique 再发 `unique_recruited{unit_id,field}`；`siege.gd` 攻占 → `city_captured{total,all}`。
`achievement.gd` 增加 8 个事件模拟按钮（标注演示），`+1` 按钮降为调试。

**未解**：battlethon/dungeon/league/facility/class 五类事件未接线（对应系统不在本任务文件所有权内），
只提供 `on_event` 接口并在 `event_hooks._events[].wired=false` 明示原因；`city_defended` 需要
EnemySiege 分支（siege.json 标未实现）；C3 的「all」是否等于 14 个领地未确认 → 由调用方传 `all`。

## 4. 围城门槛（原 B10）

**结论（high）**：原版**没有**「玩家战力 ≥ 敌方×k」的解锁门槛，旧实现的 `total_stats×0.8` 是自造
启发式，已删除。真实门槛只有两道：

1. `TklEvent.EventState` 必须是 **AVAILABLE**（`UNAVAILABLE` 未开放 / `IDLE` 本月无事件 /
   `SIEGE` 围攻中 / `SIEGED` 已占领）；`TklEventData.state` 是唯一开关，`save_schema` 的
   `TKLEventsManagerSave = 领地英文名,STATE,int,int,int;` 是同一状态串。
2. 费用 `gold >= siegeCost`（`SiegeDataPrototype.siegeCost`；公式 `Σ(tier×10+level²×100)+price_table`，
   SWF `§_-6R§.siegeCost` 反编译）。
   时间门槛 `required_days`（`timeRequired`）在结算时校验。

`TklEventData.enemySiegeAverageStats` 与 `difficulty` 是**战斗强度/展示值**，不是解锁条件 →
`can_siege` 的 `required_stats` 现在显式 `null` + `required_stats_missing=true`，
`enemy_stats` 单独给出并注明角色。新增 `open_monthly_events(points, data, count, rng)` 对应
`TklEventsManager.OnMonthPassed` 把部分领地置 AVAILABLE（数量未导出 → `open_count_missing=true`，
场景按钮演示开放 3 处并标注）。`data/siege.json` 新增 `gate` 段记录来源与删除的启发式。

**未解**：月度开放数量/概率、`siegeInterval`、围城奖励（`Reward.gold/kurestal/trainingPoint`）未导出；
EnemySiege 分支未实现。

## 5. 测试

`test_content_wire.gd` 覆盖：unique 数据/投放/一次性/5% 门、任务文本（85/87 + 代表任务逐字 + 不显示 id）、
成就触发规则（54 条全覆盖 + count/threshold/match/require/all 语义 + 存档往返）、围城门槛
（UNAVAILABLE 拒绝 / AVAILABLE+费用 / `required_stats==null` / 月度开放）、4 个场景实例化冒烟。
既有 `test_{recruitment,quest,achievement,siege}` 同步更新断言（如 siege 不再断言 `gate_is_heuristic`）。
`start_siege(..., strict=false)` 保留旧的脚本化调用契约（只拒绝已占领/围攻中），界面传 `strict=true`
走 TklEvent 状态 + 费用全门槛 —— 因此 `test_wire_fix` 等既有测试无需改动即保持通过。
全量 **31/31 通过**。

## 6. 未解总表

1. unique：`eventDurationDay/eventInterval`、`unique*` 常量语义、Sage 二次等待、2 个无实例角色。
2. 任务：`royal_07` 全文、`blade_14` 标题、`shadow_12` 描述；段内顺序仅 medium。
3. 成就：五类事件未接线（所有权限制）；C3「全部」口径；Accumulative 的 goal 是否即上限。
4. 围城：月度开放数量、奖励、EnemySiege。
5. 全局：`text_zh` 无 quest 键、移动版 UI 截图未逐条比对（P1 之外的缺口）。
