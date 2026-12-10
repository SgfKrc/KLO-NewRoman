# DLC-1《魔幻神罗》实施记录 · 第一步（Overlay 数据 + ContentDB 加载 + 联赛覆写）

> 设计依据：`docs/dlc-magna-germania.md`（§6.2 Overlay 结构 / §2 七选帝侯 / §4 联赛改造 / §5.5 汉萨 / §5.6 遗迹 / §5.7 十杰）
> 实施范围：设计稿 §9「下一步」第 1–3 项中**数据与加载期**部分。**DLC 关闭（`dlc_enabled == ""`）时原版行为完全不变**——由 32 个既有测试 + 1 个新测试共 33 个 headless 测试验证。

## 1. 实施进度

| 设计稿 §9 步骤 | 状态 | 说明 |
|---|---|---|
| 1. `data/dlc_magna_germania.json` 起草 | ✅ 完成 | 按 §6.2 结构：`_meta` / `world_state` / `electors`(7) / `factions_override`(4) / `league_overrides`(4) / `endgame_climax`，另含 §5.5 `hansa`、§5.6 `relics`(7)、§5.7 `heroes`(10) |
| 2. ContentDB Overlay 合并 + `dlc_enabled` 存档键 | ✅ 完成（第二步补开关 UI） | 惰性装载、开关判定、生效视图与访问器；存档键已加；**主菜单存档区开关入口见第二步** |
| 3. 联赛 4 层覆写（层名 / 将军名） | ✅ 完成（显示层 + 加冕判定） | 层显示名 + 对手名 + 排名表对手名同步；**加冕决战 Boss 判定见第二步**（战斗入口未做） |
| 4. 四大势力任务叙事覆写 | ✅ 完成（第二步，见文末「第二步」） | 数据段 `quests_override`（87 条）+ `QuestSystem.apply_dlc_quests()` + 任务界面派系标签/中文文案 |
| 5. 14 领地 / 地图重塑 | ⏸ 未开始 | 仅 `capital_location_id` 按 §5.1 现有槽位做了映射 |
| 6. 兵种 / 成就 M 组 | ⏸ 未开始 | — |
| 7. 内战前夜终幕（D7 + 定格演出） | ⏸ 未开始 | 仅 `endgame_climax` 数据段就位 |

## 2. 文件与改动

### 新增
- **`project/data/dlc_magna_germania.json`**：Overlay 覆盖层。数值全部取自设计稿原文；与现有 `dungeon.json`（7 层房间数 3/4/4/5/5/5/6 与难度 3/3/4/5/5/5/5）和 `market.json`（5 档汇率真值表）**逐值核对一致**，测试内联校验。未给的值不编造：一律 `null` / 省略 + `_todo` 字段说明（见 §5）。
- **`project/tests/test_dlc_overlay.gd`**：新测试（结构 / 开关 / 覆写 / 关闭不生效 / 存档键 / 界面）。
- **`docs/dlc-implement.md`**：本文件。

### 修改（严格限制在 4 个既有文件）
- **`scripts/autoload/content_db.gd`**：新增 DLC 段（约 130 行，原有 `load_all` / 访问器 / `_load_json` 未动）
  - `load_dlc(active_id = "")`：读 `res://data/dlc_magna_germania.json` → 用 `SaveSystem.data.dlc_enabled`（或显式传参）比对 `_meta.dlc_id` 判定生效；不写盘。
  - `get_dlc()`：生效视图（未启用 `{}`）；首次访问**惰性装载**，因此**不需要改 `boot.gd`**（`ContentDB` 早于 `SaveSystem` 初始化，读不到存档即按关闭处理）。
  - `get_dlc_raw()` / `is_dlc_enabled()` / `saved_dlc_id()` / `get_faction_override()` / `get_league_override()` / `get_elector()` / `elector_ids()`。
  - `_build_dlc_view()`：原始文件深拷贝 + 派生 `factions`（每项补 `id`），保证调用方改视图污染不到 `dlc_raw`。
- **`scripts/autoload/save_system.gd`**：`_default_data()` 加 `"dlc_enabled": ""`（空=原版）。**未 bump `SAVE_VERSION`**：旧档缺该键时读侧按 `""` 兜底（`String(data.get("dlc_enabled", ""))`），避免迁移行为变化。
- **`scripts/systems/league_system.gd`**：新增纯函数段
  - `apply_dlc_overrides(league_data, dlc)`：深拷贝后只覆写 `leagues[id].display_name` / `display_name_zh` / `generals[i].name` / `standings.rivals[j].name`（前 3 名同步，否则排名表显示旧名、对阵卡显示新名）。**`dlc` 为空时原样返回入参**（引用相等、零改动）。
  - `league_names(state, data, dlc = {})` 增加可选第三参（内部先合并）；新增 `general_name()` / `opponent_names()` / `opponent_name_of()`。
  - 场次 3/5/5/7、`min_ranking`、`league_award`、评分公式**全部沿用原版**（§4.1 明确保留），覆写只碰名字。
- **`scripts/scenes/league.gd`**：`_ready()` 取 `_dlc_overlay()` 并合并进 `_data`；层中文名改走 `_league_zh(lid, fallback)`（DLC 开启优先 Overlay，关闭回落原 `LEAGUE_ZH` 常量）。3 处调用点替换，其余逻辑未动。

### 未触碰
其余 scenes / systems / autoload 一律未改。`git status` 只有上述 4 改 + 2 新增。

## 3. 数据要点（Overlay 内容）

- **world_state**：`starting_year 1617`、`imperial_tension_init 0`、`range [-100, 100]`（−100 南 ↔ +100 北）、`per_quest ±2~3`、`south_leader bavaria` / `north_leader brandenburg`、`climax eve_of_civil_war`、玩家起点 `village_01`（海尔布隆）、南北票数 4:3。
- **electors（7）**：三教会（mainz / cologne / trier）+ 四世俗（bavaria / brandenburg / palatinate / saxony），每席含 `name_zh` / `title` / `capital_location_id` / `religion` / `bloc` / `signature_units` / `king_league_general_slot` / `champion_name`。`seat` 1–7、`king_league_general_slot` 恰好覆盖 0–6，与 T3 的 7 场一一对应（测试校验）。
- **factions_override（4）**：`royal` 帝国国教（南）/ `golden` 新教（北）/ `blade` 条顿（北）/ `shadow` 医院（南），含 `label` / `faction_name` / `bloc` / `tension_direction` / `tension_shift`。
- **league_overrides（4）**：帝国骑士圈 / 自由市与修会 / 帝国议会诸侯 / 七选帝侯角逐（对应 village / city / capital / king，场次 3/5/5/7 不变）。T3 七名代表严格照 §4.2 顺序：Kronberg / Metternich / Fürstenberg / 安哈尔特 / 萨克森亲卫 / 霍亨索伦红鹰 / 蒂利伯爵；`opponent_elector_slots` 与 `electors[*].king_league_general_slot` 双向一致。
- **endgame_climax**：`final_dungeon_id dungeon7`、`event prague_defenestration`、`title 大选帝侯加冕裁决战`、`south_boss bavaria` / `north_boss brandenburg`、`boss_rule_zh` 记录「偏北→巴伐利亚、偏南→勃兰登堡」的动态裁决与中立（张力=0）未定的 TODO。
- **hansa**：5 自由市（吕贝克/汉堡/不来梅/但泽/科尼斯堡）+ 5 档汇率 + 四季商站市集（28 天周期 / 14 天开放）+ 双阵营声望映射。
- **relics（7）** / **heroes（10）**：层名·时代·守卫·门槛·剧情钩子与十杰（独有职业 / 四维 / 专属被动 / 招募条件 / A·B 进化轨）全部照 §5.6 / §5.7 原文。

## 4. 测试

新增 `tests/test_dlc_overlay.gd`（headless，`--script`）：

1. **JSON 结构**：`_meta` / `world_state` 逐字段 / 七选帝侯字段齐全与 seat 1–7 / 南北票数 4:3 与 `bloc` 实际计数一致 / 四派系映射 / 四层显示名与对手数=场次 / `endgame_climax` Boss 属七席 / hansa·relics·heroes 段存在。
2. **引用一致性**：7 层遗迹的 `id`、`rooms`、`difficulty` 与 `dungeon.json` 逐层一致；汉萨 5 档汇率与 `market.json` `tables` 逐值一致；十杰 A 轨 5 / B 轨 5，抽查两人四维与 §5.7 相符。
3. **加载开关**：缺键 / 空串 → 不启用且 `get_dlc()` 为 `{}`；`"magna_germania"` → 启用，`get_dlc` / `get_elector` / `get_league_override` / `get_faction_override` 可用；未知 id 不启用；显式传参优先于存档。
4. **覆写生效**：层名与对手名换成 DLC 值，`standings.rivals` 同步；`total_match` / `min_ranking` / `league_award` / `days_to_first_match` 与原版逐值相等；`generals[i].strength` 保留原值（不编造）；合并后排名表对手名与 generals 同源。
5. **关闭不生效**：`apply_dlc_overrides(league, {})` 返回入参本身；原版 `display_name_zh` / 将军名不被就地修改；无 `_dlc_overlay_applied` 标记。
6. **存档键**：`new_game(0)` 后 `dlc_enabled == ""`。
7. **界面**：`league.tscn` 在 DLC 开启时窗口标题含「帝国骑士圈」、对手显示「铁手葛兹」；关闭时标题含「乡村联赛」、对手为原版 `OSMON`。

**结果：33/33 PASS**（`tmp/run_tests.sh`：原有 32 个 + 本次新增 1 个，0 失败）。

## 5. 遗留与 TODO

**数据层（文件内已标 `_todo`，不编造）**
1. 选帝侯首府槽位：§5.1 的 14 领地只覆盖慕尼黑 `capital_01` / 柏林-科恩 `city_03` / 美因茨 `city_02` / 海德堡 `town_04`；**科隆(波恩) / 特里尔 / 德累斯顿** 未列，`capital_location_id` 为 `null`。
2. `factions_override[*].tension_shift` 为 `null`：§4.3/§8.4 只给「每任务 ±2~3」区间，逐派系数值未定，仅给 `tension_direction`（南 −1 / 北 +1）。
3. `faction_name`（4 派系英文阵营名）为拟定显示名，待文案定稿；对手 / 代表的德文·英文显示名同样未给。
4. `palatinate` 的 T3 代表「安哈尔特」：它是倒向勃兰登堡的阿斯坎尼盟邦而非选帝侯本人，归属关系待 lead 复核。
5. 加冕决战「张力恰好为 0」时的裁决规则未定。

**功能层**
- 主菜单 / 设置里的 DLC 切换入口（本轮只加存档键，按任务约定留给后续 agent）。
- 加冕决战 Boss 判定、南北张力累积（`imperial_tension` 的写入方在各任务/占领系统）、终局触发改为「第 4 层第 1 + 加冕决战胜利」。
- 任务叙事覆写、14 领地重塑、兵种 / 成就 M 组、D7 终幕演出。

> 以上「功能层」前两条已在第二步落地，见下文；终局触发与 D7 终幕仍待接。

**已知既有现象（非本轮引入）**
- `league.gd` 的 `_update_header()` 通过 `Header/Subtitle` 节点写副标题，但 `UI.header_bar()` 在 `subtitle == ""` 时不创建该节点，而联赛传入的正是空串 → 副标题当前不显示（代码路径早已存在）。因此 DLC 层名以**窗口标题 `WindowTitle`** 为准；`_league_zh()` 已同时在 `_update_header` 生效，将来补副标题即可显示。
- 若后续要「DLC 开关即时生效」，在切换写入 `dlc_enabled` 后调用一次 `ContentDB.load_dlc()` 即可（本实现支持反复调用）。

---

# DLC-1 第二步实施记录（主菜单开关 / 南北张力 / 加冕决战 Boss）

> 范围：设计稿 §4.3（南北分裂触发）、§4.4（名义共治，背景设定不实现）、§5.4（内战前夜收束）、§8.4（lead 裁决）。
> 硬约束：**DLC 关闭（`dlc_enabled` 不是 `magna_germania`）时原版行为一个字节都不变**——张力写入与 Boss 判定全部 no-op，
> 主菜单显示「未启用」，联赛结算与终局流程维持原样。由 headless 测试验证（本步新增 `test_dlc_entry.gd`）。

## 1. 本轮交付

| 任务 | 状态 | 落地位置 |
|---|---|---|
| ① 主菜单 DLC 开关入口 | ✅ 完成 | `scripts/scenes/main_menu.gd`（存档区 `DlcToggle` + `DlcHint`） |
| ② 南北张力累积 | ✅ 接口完成 / 调用点待接 | 新增 `scripts/systems/dlc_system.gd` + `scripts/autoload/content_db.gd` 张力段 |
| ③ 加冕决战 Boss 判定 | ✅ 完成（判定 + 存档记录 + 供终局读取） | `scripts/scenes/league.gd`（`resolve_climax_boss()` / `climax_boss()`） |
| ④ 测试 | ✅ 新增 `tests/test_dlc_entry.gd`，34/34 PASS | `tests/test_dlc_entry.gd` |
| ⑤ 文档 | ✅ 本节 | `docs/dlc-implement.md` |

**文件所有权**：只改上述 4 个既有/新增脚本 + 1 个测试 + 本文件；`quest.gd` / `siege.gd` / `end_game.gd` / 其它 scenes·systems·autoload **未改**（接入点见 §5）。

## 2. 文件与改动

### 新增
- **`scripts/systems/dlc_system.gd`**（`class_name DlcSystem`，纯静态、不依赖 autoload、不写盘）：
  - 生效判定 `enabled(dlc)`；`world_state()` / `tension_range()` / `tension_init()` / `per_quest_magnitude()`。
  - 方向解析 `bloc_of()` / `bloc_direction()` / `tension_direction()`（读 `factions_override[*].tension_direction`，缺字段按 `bloc` 推）。
  - 张力读写 `tension_of(save)` / `record_tension(save, faction, delta)` / `record_bloc_tension(save, bloc, delta)` /
    `record_quest_completed(save, faction, won, magnitude)` / `record_territory_captured(save, bloc, magnitude)` / `tension_side()`。
  - Boss 判定 `climax_decision(dlc, tension)` / `climax_boss(dlc, tension)` / `climax_boss_name(dlc, boss_id)`。
- **`tests/test_dlc_entry.gd`**：开关入口 / 张力边界 / Boss 三态 / 关闭 no-op（见 §4）。

### 修改
- **`scripts/autoload/content_db.gd`**：追加「南北张力与加冕决战」段（约 90 行），薄封装 `DlcSystem` 并把 `SaveSystem.data`
  作为默认 save：`tension()` / `record_tension()` / `record_bloc_tension()` / `record_quest_tension()` /
  `record_territory_tension()` / `tension_side()` / `climax_decision()` / `climax_boss()` / `climax_boss_name()` / `world_state()`。
  原有 Overlay 逻辑与访问器**一行未动**；本段只改内存里的 save 字典，不落盘（调用方 `SaveSystem.save_game()`）。
- **`scripts/scenes/main_menu.gd`**：槽位面板（存档区）标题行右侧新增 `DlcToggle` 勾选按钮 + 下方 `DlcHint` 状态行；
  新增 `is_dlc_enabled()` / `set_dlc_enabled(on)` / `_refresh_dlc_switch()` / `_on_dlc_toggled(on)`；
  `_ready` 末尾与 `open_slots()` 各刷新一次。`set_dlc_enabled` 写 `SaveSystem.data.dlc_enabled`
  （`"magna_germania"` / `""`）→ 调 `ContentDB.load_dlc()` 立即重判 → **仅当当前槽有档时** `save_game()`
  （不新建存档、不动其它槽）→ 刷新按钮与提示。
- **`scripts/scenes/league.gd`**：新增 `resolve_climax_boss(tension = null)` / `climax_boss()` / `_is_final_league()` /
  `_resolve_climax_if_champion(rank)`；`_finish()` 在结算写盘前调用判定，状态栏追加「加冕决战 Boss：…（…，帝国张力 ±N）」。

## 3. 关键口径

**张力（`imperial_tension`）**
- 存档键 `imperial_tension`（int），范围取 `world_state.imperial_tension_range` = **-100（极南）..+100（极北）**，越界 clamp。
- `delta` 的**绝对值是幅度**，符号由阵营决定：`factions_override.royal/shadow`（南）→ **-1**，`golden/blade`（北）→ **+1**。
  例：`record_tension(save, "golden", 3)` → +3；`record_tension(save, "royal", 2)` → -2。
- 边界：到 ±100 后 `applied = 0`、`clamped = true`、`reason = "at_limit"`；拒绝路径 `dlc_disabled` / `unknown_faction` / `unknown_bloc` / `no_direction`。
- 任务钩子 `record_quest_completed`：**胜利才计**，失败不计（设计稿未给失败反向）；幅度缺省取 `world_state.imperial_tension_per_quest.min_abs`
  = 2（§8.4「每任务 ±2~3」区间下限），返回值带 `magnitude_source` 说明来源。
- 占领领地钩子 `record_territory_captured`：按 `locations.json` 的 `bloc` 标签（south / north；free 不属两边 → 拒绝），
  幅度同样缺省 2 并在返回值 `todo` 里标注「§4.3 未给占领领地数值」——**不编造新数值**。

**加冕决战 Boss（§4.3）**
| 张力 | 倾向 | Boss | 依据 |
|---|---|---|---|
| `< 0` | south（偏南） | **勃兰登堡**（`endgame_climax.north_boss`） | 偏南 → 北方联合普法尔茨 / 条顿「拒绝承认教廷傀儡」 |
| `> 0` | north（偏北） | **巴伐利亚**（`endgame_climax.south_boss`） | 偏北 → 巴伐利亚指控「亵渎金玺」率南方同盟封锁法兰克福 |
| `== 0` | neutral | **默认为巴伐利亚**（回落 `south_boss`）+ `todo` 标注 | 设计稿未定；不随机，保证可复现可测 |

- 判定结果写 `SaveSystem.data["climax"] = {boss, name, tension, side, rule, todo, resolved: true}`，由 `_save()` 落盘。
- 触发条件：**最终层（`league_ids` 最后一层，即原版 king / DLC 七选帝侯角逐）第 1 名**。rank ≠ 1、非最终层、DLC 关闭 → 不判定、不新增存档键。
- `climax_boss()` 优先读已判定记录，未判定时按当前张力现算（只读不写盘），供终局 / 终幕读取；DLC 关闭一律返回 `""`。

## 4. 测试（`tests/test_dlc_entry.gd`）

1. **开关入口**：新档 `dlc_enabled == ""` → 按钮显示「未启用」且未勾选；`set_dlc_enabled(true)` → 存档键写 `magna_germania`、
   `ContentDB.is_dlc_enabled()` 立即为 true、按钮显示「开启」、**已落盘到当前槽**；`_on_dlc_toggled(false)` → 写空串并落盘；
   旧档缺键 → 按未启用处理。
2. **张力累积**：四派系方向（royal/shadow −1、golden/blade +1）与 `bloc` 一致；连续累积 +3/-2/-4/+10 = 7；
   上界 99+3 → 100（applied 1、clamped）、再 +3 → applied 0 / `at_limit`；下界 -99-3 → -100、再 -50 → applied 0；
   未知派系拒绝且存档不变；delta=0 不变；任务钩子（胜利 +2、失败不改、显式幅度 3）；领地钩子（north +2 带 TODO、free 拒绝、south 显式 4）；
   `tension_side` 三态。
3. **Boss 三态**：-1/-100 → `brandenburg`；+1/+100 → `bavaria`；0 → `bavaria` 且 `todo` 含「TODO」；决策明细取自
   `endgame_climax.south_boss/north_boss`；DLC 关闭 → `""`；Boss 显示名（马克西米利安一世 / 格奥尔格·威廉·冯·霍亨索伦）。
4. **联赛场景**：T3 打满 7 场后 `_finish(1)` → 存档 `climax` 记录正确（boss/name/tension/side/resolved）、状态栏含「加冕决战」；
   张力 +40 → `bavaria`；张力 0 → `bavaria` + TODO；`_finish(3)`、village 层第 1 名 → 均不判定；DLC 关闭 → 无 `climax` 键。
5. **关闭不生效**：`ContentDB.record_tension` / `record_quest_tension` / `record_territory_tension` 全部 `ok=false`、
   `reason=dlc_disabled` 且存档值不变；`climax_boss` / `climax_decision` 为空；存档不出现 `imperial_tension` / `climax` 键。

**结果：35/35 PASS**（`tmp/run_tests.sh`：33 个既有 + 本步新增 `test_dlc_entry.gd` + 另一并行 agent 的 `test_dlc_quests.gd`，0 失败）。

## 5. 遗留与待接（本轮只提供接口，未越权改文件）

1. **任务结算调用点（待接，`scripts/scenes/quest.gd` 不在本轮所有权）**：
   `_quick_resolve(won)` 与 `GameState._writeback_quest(won)` 的胜利分支后调用
   `ContentDB.record_quest_tension(null, <quest_type>, true)`（`quest_type` 即 royal/golden/blade/shadow），随后 `SaveSystem.save_game()`。
2. **占领领地调用点（待接，`scripts/scenes/siege.gd` 不在本轮所有权）**：
   `_quick_resolve(won)` 与 `GameState._writeback_siege(won)` 的 `captured` 分支后调用
   `ContentDB.record_territory_tension(null, <bloc>)`；领地 `bloc` 标签（south/north/free）需由 `locations.json` 覆写补齐（§5.1 / §6 尚未做）。
3. **终局消费（待接，`scripts/scenes/end_game.gd` 不在本轮所有权）**：读取 `SaveSystem.data["climax"].boss`
   （或 `ContentDB.climax_boss(SaveSystem.data)`，或场景内 `league.gd.climax_boss()`）以显示加冕决战对手 / 终幕文本；
   「终局触发改为第 4 层第 1 + 加冕决战胜利」尚未实现（加冕决战该场战斗入口与胜负也未做）。
4. **张力=0 的裁决规则**：仍待 lead 拍板；数据侧可在 `endgame_climax` 增 `neutral_boss` 覆盖（代码已支持该键），
   否则默认 `south_boss`（巴伐利亚）并带 TODO 标注。
5. **UI 即时性**：切换 DLC 后 `ContentDB.load_dlc()` 立即重判，联赛等**重进 / 重渲染即生效**；已打开的界面与
   已进入的存档流程保持原状，彻底生效需重启（按钮下方提示行已写明）。

---

# DLC-1 任务叙事覆写实施记录（④ 四大势力 87 条 + 派系标签）

> 范围：设计稿 §1.2（信仰冲突）、§3（四大势力映射）、§5.3（任务与成就 —— 叙事重构，**原有数值不变**）。
> 硬约束：**DLC 关闭时 `quests.json` 与任务界面一个字节都不变**——`apply_dlc_quests()` 在 dlc 为空时原样返回入参
> （引用相等），页签 / 派系行 / 标题 / 描述 / tooltip 全部回落原版；`quests.json` 本身未被修改。
> 由 `tests/test_dlc_quests.gd` 覆盖，全套 **35/35 PASS**（33 个既有 + `test_dlc_entry.gd` + 本步 `test_dlc_quests.gd`）。

## 1. 本轮交付

| 任务 | 状态 | 落地位置 |
|---|---|---|
| ① `quests_override` 数据段（87 条） | ✅ 完成 | `project/data/dlc_magna_germania.json`（追加段，原字段与数值一行未改） |
| ② 纯函数 `apply_dlc_quests(quests_data, dlc)` | ✅ 完成 | `scripts/systems/quest_system.gd` |
| ③ 任务界面显示覆写 + 派系标签 | ✅ 完成 | `scripts/scenes/quest.gd` |
| ④ 测试 | ✅ 新增 `tests/test_dlc_quests.gd`（9 组断言） | `tests/test_dlc_quests.gd` |
| ⑤ 文档 | ✅ 本节 | `docs/dlc-implement.md` |

**文件所有权**：只写上述 3 个既有文件 + 1 个新测试 + 本文件；其它 scenes / systems / autoload **未改**（`quests.json` 与
`ContentDB` 也未改，Overlay 走既有 `ContentDB.get_dlc()` 生效视图）。

## 2. 文件与改动

### 数据（只追加文案段）
- **`project/data/dlc_magna_germania.json`**：在 `factions_override` 与 `league_overrides` 之间插入 **`quests_override`**
  （87 条 = royal 7 / golden 24 / blade 27 / shadow 29），并在 `_meta` 补 3 处说明（`structure_source` 加 §5.3、
  `overlay_policy_zh` 写明 `apply_dlc_quests()`、`_todo` 加 2 条）。**原有字节由文本级插入保证不变**（不是整文件重排）。
  - `quests_override._meta`：`policy_zh`（只覆写文案）/ `merge_api` / `design_source` / `faction_label_map_zh` /
    `label_vs_factions_override_zh`（任务界面标签 vs 势力短标签）/ `arcs_zh` / `inferred_count` / `confidence_counts` / `_todo`。
  - `quests_override.factions`：4 派系 `type_id` / `label`（任务界面标签）/ `label_zh` / `label_en` / `tab_en`（页签英文短名）/
    `bloc` / `arcs`（§5.3 三条线）/ `quest_count` / `quest_ids`（按 `index_in_type` 排序，测试逐条比对）/ `narrative_zh`（本派系叙事主线）。
  - `quests_override.quests.<qid>`：`quest_type` / `faction_label` / `arc_zh` / `title_zh` / `title_en` / `description_zh` /
    `inferred` / `confidence` / `confidence_note_zh`。**没有任何数值字段**（难度、奖励、声望、天数、敌军编成都不在这段里）。

### 修改
- **`scripts/systems/quest_system.gd`**（新增纯静态段，原有函数未动）：`has_dlc_quests(dlc)` / `apply_dlc_quests(quests_data, dlc)` /
  `faction_label(data, quest_type)` / `tab_label(data, quest_type, fallback)` / `quest_faction_label(q)`。
  - `apply_dlc_quests`：`duplicate(true)` 深拷贝 → 逐条 `title ← title_zh`、`description ← description_zh`，
    并补 `title_en` / `faction_label` / `arc_zh`（`inferred` 条目再加 `dlc_inferred`）；`types[*]` 挂
    `faction_label` / `faction_label_zh` / `faction_label_en` / `faction_label_short`；返回体带
    `_dlc_quests_applied` / `_dlc_quests_count`。只合并 `quests.json` 里真实存在的 qid（不缺、不多）。
  - **关闭语义**：`quests_data` 为空、`dlc` 为空、无 `quests_override`、或 `quests` 为空 → **原样返回入参本身**。
- **`scripts/scenes/quest.gd`**：`_ready` 里 `_data = apply_dlc_quests(_data, _dlc_overlay())`（`_dlc_overlay()` 与
  `league.gd` 同款，取 `ContentDB.get_dlc()`）；新增 `_tab_text(t)`（DLC → 「帝国国教 CURIA」，关闭 → 原版「皇家 Royal」）；
  `_refresh` 的派系行在 DLC 时显示派系标签而不是原版英文阵营名；`_make_row` 给卡片命名 `QuestRow<index>`、标题 Label 命名
  `Title`（供测试与后续自动化定位），tooltip 在 DLC 时多一行「派系标签（叙事线）」，关闭时该行为空（tooltip 与覆写前逐字一致）。

### 新增
- **`tests/test_dlc_quests.gd`**：9 组断言（§6）。

## 3. 文案设计（§5.3 四条主线）

| 派系（映射） | 任务界面标签 | 条数 | 叙事主线 | §5.3 三条线分布（镇压/护送/整肃…） |
|---|---|---|---|---|
| `royal` 皇家 | **帝国国教** | 7 | 追查以红龙血（腥红圣血）炼制控心药剂、意图在法兰克福议会前操纵选帝侯的异端阴谋，线头最终落到一间私印伪经的印刷所 | 镇压异端 4 / 护送圣物 2 / 整肃印刷所 1 |
| `golden` 黄金 | **新教教会** | 24 | 在国教《反异端通商敕令》封锁下，靠汉萨商路输送活字圣经与符文火药：护住传道人的路、夺回被土匪与查缉队把住的矿脉、补给纽伦堡火器行 | 保护传道 8 / 夺矿脉 2 / 资助火药 14 |
| `blade` 荣耀之刃 | **条顿骑士团** | 27 | 马尔堡黑十字把余脉押在勃兰登堡一侧，守易北河以东边墙：清剿越境匪兽亡灵、整肃佣兵与地方械斗、重甲突击拔除邪教与死灵据点 | 边境御敌 11 / 军纪 7 / 重甲突击 9 |
| `shadow` 暗影 | **医院骑士团** | 29 | 博登湖战地修会以圣医与暗影审讯官守南方：收治瘟疫、救回被掠的药草与人命、用换书换冠换透镜谈成密约、在「灰棘会」翻乱南方账本前剪掉它的枝蔓 | 瘟疫救援 7 / 秘密外交 12 / 异端肃清 10 |

- 每条任务都**先保留原版任务的行动语义**（如「All That Glitters」= 矿区清剿 → 「银矿之争」；「Are You Ninja Enough」= 龙穴采药
  → 「龙穴采药」为瘟疫药引；「Falling Bridge」= 巨魔占桥 → 「断桥巨魔」），再把它接到该派系的三条叙事线上——不重写任务目标、
  不改敌人编成，只换「谁委托、为什么、要什么」。
- 专有名词统一取自设计稿：帝国圣晶、金玺、选帝侯、法兰克福议会、美因茨枢机院、维滕贝格、马尔堡、博登湖、汉萨、敕令、
  圣髑、符文火绳枪、战地神甫、暗影审讯官。

## 4. 合并语义（「只覆写文案」为什么可被机器验证）

- **覆写范围**：`title` / `description` / `faction_label`（并新增 `title_en` / `arc_zh` / `dlc_inferred`）。`types[*]` 只新增
  `faction_label*` 四个键，**已有键一个不改**。
- **不触碰**：`difficulty` / `gold` / `kurestal` / `rep_points` / `requirement` / `location` / `unique` / `enemy_units` /
  `enemy_formation` / `enemy_stats` / `enemy_type` / `required_days` / `reputation_tier` / `story_pkid` / `index_in_type`，
  以及顶层 `story_totals` / `quest_text_map` / `reputation`（声望阶梯）与 `types[*]` 原有字段。
  测试对**原版每条任务的每个非文案字段**逐一 `JSON.stringify` 比对（含 `_confidence` / `_source` 等元字段），不靠抽样。
- **覆盖性**：87/87 条全部换成 DLC 文案（`_dlc_quests_count == 87`）；覆写段少一条、多一条、或 qid 拼错都会让测试失败。
- **无就地修改**：合并只在深拷贝上做，原版 `quests.json` 解析结果与 `types` 不被改写（测试断言原版 `royal_01` 仍是
  `Secure The Perimeter`、`types.royal` 仍无 `faction_label`）。

## 5. 界面接线（`quest.gd`）

- **页签**：`Tab_royal` … `Tab_shadow` 四个按钮，DLC 开启 → 「帝国国教 CURIA / 新教教会 EVANGEL / 条顿骑士团 TEUTONIC /
  医院骑士团 HOSPITALLER」；关闭 → 原版「皇家 Royal / 黄金 Golden / 利刃 Blade / 暗影 Shadow」。
- **派系行**（`FactionHeader`）：DLC 开启 → `帝国国教 CURIA（IMPERIAL CATHOLIC CURIA）　故事任务 0 / 7　声望 Neutral · 0 点（阈值未导出）`；
  关闭 → 原版 `皇家 Royal（THE ROYAL CONTINGENT）…`（括号内始终是阵营英文名，DLC 时换成四大势力英文名）。
- **任务卡**：标题用 DLC 中文标题（`short_title` 仍按 22 字符截断，全部标题 ≤ 12 汉字），tooltip 增加「派系标签（叙事线）」一行，
  点击状态栏显示 DLC 描述；DLC 关闭时三者与覆写前逐字一致。
- 覆写后 87 条**不再出现「（文本未导出）」**（原版 royal_07 / blade_14 在 DLC 下由推断文案补全）。

## 6. 测试（`tests/test_dlc_quests.gd`）

1. **数据段**：`quests_override` 存在；`quests` 87 条；四派系 `quest_count` 7/24/27/29 且 `quest_ids` 顺序与
   `quests.json` 的 `index_in_type` 逐条一致；每条 9 个字段齐全、`title_zh ≤ 22`、`quest_type` 与原版一致、
   `confidence ∈ {high, medium, low}`、`inferred` 是 bool；`_meta.inferred_count` 与逐条标记一致。
2. **派系标签映射**：`royal 帝国国教 / golden 新教教会 / blade 条顿骑士团 / shadow 医院骑士团`；每条任务的
   `faction_label` 等于其派系标签；与 `factions_override` 的短标签（帝国国教 / 新教 / 条顿 / 医院）不冲突。
3. **叙事线**：每条 `arc_zh` 属于该派系 §5.3 三条线之一，且每派系三条线都有任务（不出现只写一条线的「假覆写」）。
4. **推断标注**：royal_07 / blade_14 / shadow_12 标 `inferred: true`（置信度 low / medium / medium），且原版确实缺
   title 或 description；反向校验：未标 inferred 的条目原版文本必须齐全（不假装推断）。
5. **覆写生效**：87/87 条 `title == title_zh`、`description == description_zh`、带 `title_en` / `faction_label` / `arc_zh`；
   DLC 下无「文本未导出」；原版入参未被就地修改。
6. **数值不变**：17 个数值/编成/阶梯字段 + 原版每条任务的**全部非文案字段**逐值相等；`story_totals` / `quest_text_map` /
   `reputation` / `types[*]` 原有字段不变。
7. **关闭不生效**：`apply_dlc_quests(plain, {})` 与原版内容相等且无标记；只有 `_meta`、`quests` 为空的 Overlay 也原样返回；
   空数据不炸；原版 `royal_01` / `blade_27` 标题、`royal_07` / `blade_14` 的「文本未导出」、`types.royal.faction` 均保持不变。
8. **标签 API**：开 → 四势力标签与页签（含标签、不回落）；关 → `faction_label()` 回落原版 `label_zh`、
   `tab_label()` 回落 fallback、`quest_faction_label()` 为空；未知派系不炸。
9. **场景**：DLC 开启 → `Tab_royal` 含「帝国国教」、`Tab_golden` 含「新教教会」、`FactionHeader` 含「帝国国教」、
   `QuestRow0` 标题为「圣区戒严」、tooltip 含派系标签、`_data._dlc_quests_count == 87`；关闭 → 页签「皇家 Royal」、
   派系行为 `THE ROYAL CONTINGENT`、`QuestRow0` 为 `Secure The Perimeter`、tooltip 无 DLC 标签、`_data` 无合并标记。

**结果：35/35 PASS**（`tmp/run_tests.sh`：33 个既有 + `test_dlc_entry.gd` + 本步 `test_dlc_quests.gd`，0 失败）。

## 7. 推断与置信度（不编造原版文本）

| 条目 | 原版缺失 | `inferred` | 置信度 | 依据 |
|---|---|---|---|---|
| `royal_07` | title + description 全缺 | true | **low** | 故事链第 7 条（d5 / 5 敌 / 3000 金），按第 1–6 条「控心药剂 → 私印坊」的收束推断为整肃印刷所 |
| `blade_14` | 缺 title（description 完整） | true | **medium** | 描述为「代表公会参加佣兵比武」，标题自拟「佣兵之擂」 |
| `shadow_12` | 缺 description（title 在） | true | **medium** | 按灰棘会链（shadow_10–14）推断，「修枝」即剪掉会指挥的人 |

其余 84 条为 `inferred: false`；其中原版描述过简（< 60 字符）的 `golden_14` / `golden_15` 标 `medium`，其余 82 条 `high`
（原版 title + description 完整，叙事改写有据）。**末条的数值一个都没有改**。

## 8. 遗留与 TODO

1. `title_en`（DLC 英文显示名）为自拟，待文案定稿；原版英文标题仍在 `quests.json` 中（未被覆写）。
2. 描述只做中文单版本；若后续出英文 UI，按同结构追加 `description_en`（`apply_dlc_quests` 只需加一个分支）。
3. `arc_zh` 目前只做叙事分类与界面标注，**不接线南北张力**；第三步的 `ContentDB.record_quest_tension(save, quest_type, won)`
   可直接用 `quest_type` 调用（本轮未改 `quest.gd` 的结算路径，接入点在第三步文档 §5.1）。
4. 页签宽度按 291px / 18px 字体验算（最长「医院骑士团 HOSPITALLER」+ 40px 徽章 ≈ 250px），未做像素级截图复核。
5. 线索文案与设计稿的「南北内战前夜」终幕尚未交叉（终幕演出属 §9 第 7 项，未开始）。

# DLC-1 第五步实施记录（成就 M 组 M1–M10 接入）

> 设计依据：`docs/dlc-magna-germania.md` §5.3（M1–M10 名称与「各 10-25 点」）、§1.3 教随国定、§2 玩家起点、
> §3 四大势力、§4.2 T3 代表、§5.4 终局评级、§5.5 汉萨、§5.6 D7。
> **DLC 关闭（`dlc_enabled != "magna_germania"`）时原版行为完全不变**：54 条 / 640 点 / 六档阈值 30/119/297/534 /
> 事件目录 11 个 / 界面 2 个页签，全部与接入前逐字一致：本步 1 个新测试 + 35 个既有测试（共 36 个）验证；
> 连同并行步骤的 `test_dlc_map.gd`，`tmp/run_tests.sh` 全套 **37/37 全绿**。

## 1. 本轮交付

| 交付 | 状态 | 位置 |
|---|---|---|
| M1–M10 定义（10 条 / 160 点） | ✅ | `data/dlc_magna_germania.json` → `achievements_override` |
| 合并纯函数 `apply_dlc_achievements(data, dlc)` | ✅ | `scripts/systems/achievement_system.gd` |
| 点数 / 等级阈值按 800 点换算 | ✅ | 同上（`rank_thresholds(800) = [38,149,371,667]`，满点 A5） |
| `on_event` 认可 M 组事件（10 条全部可触发） | ✅ | 同上（合并后 data 的 trigger 走原有 count/threshold/match 语义） |
| 界面 64 条 + M 组页签 / 徽章 / 总结页 M 组行 | ✅ | `scripts/scenes/achievement.gd` |
| 测试 `tests/test_dlc_achievements.gd` | ✅ 全绿 | 5 组共 130+ 断言 |
| 35 个既有测试 | ✅ 全绿（全套 37/37，含本步新测试与并行 `test_dlc_map`） | `tmp/run_tests.sh` |

## 2. 文件与改动（严格限制在授权的 4 个文件 + 1 个新测试）

- **`project/data/dlc_magna_germania.json`**（追加 `achievements_override` 段，其余段一字未动）
  - `_meta`：`base_count 54 / base_total_points 640 / dlc_count 10 / dlc_total_points 160 / count 64 /
    total_points 800 / rank_thresholds [38,149,371,667]`，逐条 `_todo` 标注推断项。
  - `group`：M 组定义（`prefix M` / `category dlc_magna_germania` / `label_zh 魔幻神罗（DLC-1）`）。
  - `events`：8 个 M 组新事件名 + 各自的 ctx 形状 / 调用点 / `wired:false`。
  - `achievements`：M1–M10，字段对齐原版 54 条（`code/group/order/name/name_zh/description/points/type/
    goal_count/trigger`），另有 `title_zh` / `title_en` / `_confidence` / `_source`。
- **`project/scripts/systems/achievement_system.gd`**（新增 DLC 段，原有函数零改动）
  - `has_dlc_achievements(dlc)` / `dlc_group_def(dlc)` / `apply_dlc_achievements(data, dlc)` /
    `dlc_achievement_entry(code, raw)` / `dlc_group_achievements(data, state)` / `dlc_group_summary(data, state)`。
  - `on_event` / `add_count` / `list_achievements` / `medal_summary` / `rank_for_points` **一行未改**：
    M 组事件与 M 组条目走同一套既有语义，合并后自动生效。
- **`project/scripts/scenes/achievement.gd`**
  - `_ready()` 先 `_dlc_overlay()` 再 `apply_dlc_achievements()`（DLC 关闭时返回入参本身）。
  - 页签从硬编码 2 个改为按 `_dlc_on()` 生成（关闭 2×540px，开启 3×360px，`_tab_box` 支持左右圆角）。
  - 第 3 页签「魔幻神罗 M」复用细节列表滚动区，只把行筛到 `group == "M"` 并按 `order` 排序（M1…M10）。
  - 总结页新增 M 组徽章 + M 组行（`DlcMedal` / `DlcGroupLine`），关闭时整行隐藏；「点数 / 满点」随 800 变化。
  - 列表行名 DLC 优先 `name_zh`（原版 54 条 `name_zh` 为 null → 仍显示英文名，行为不变）。
  - `_save()` 保留存档里当前视图不认识的键（DLC 开关来回切不会抹掉 M 组进度）。
- **`project/tests/test_dlc_achievements.gd`**（新增）。
- **`docs/dlc-implement.md`**（本段）。

## 3. M 组 10 条（§5.3 原文名称；点数按区间分配）

| code | 名称 | 点数 | 事件（trigger） | 规则 |
|---|---|---|---|---|
| M1 | 帝国自由骑士 | 10 | `league_won`（复用原版事件轴） | match `league == village`（T0 帝国骑士圈夺冠 = 受封自由骑士） |
| M2 | 汉萨同盟之主 | 15 | `hansa_master` | threshold `stations >= 5`（五大自由市全通） |
| M3 | 条顿剑兄 | 15 | `teutonic_honoured` | match `faction == blade` |
| M4 | 医院大十字 | 15 | `hospitaller_honoured` | match `faction == shadow` |
| M5 | 教随国定 | 20 | `faction_honoured`（复用原版事件轴） | threshold `honoured_count >= 4`（四派系全 Honoured） |
| M6 | 巴伐利亚雄狮 | 15 | `bavaria_tilly_defeated` | match `elector == bavaria`（T3 第 7 位代表蒂利伯爵） |
| M7 | 勃兰登堡红鹰 | 15 | `brandenburg_schwarzenberg_defeated` | match `elector == brandenburg`（T3 第 6 位代表施瓦岑贝格） |
| M8 | 大选帝侯 | 20 | `grosskurfurst` | match `title == grosskurfurst`（加冕决战胜利 → 授金玺） |
| M9 | 布拉格掷出窗外 | 20 | `gutenberg_dungeon` | match `dungeon == dungeon7`（D7 终幕） |
| M10 | 三十年风暴前夜 | 15 | `endgame_a_rank` | match `rank == A`（终局面板 A 级） |

合计 **160 点**（设计稿只给「各 10-25 点」，逐条分配为本步推断，已在数据 `_meta._todo` 记明）。

## 4. 合并语义（可被机器验证）

- **只追加**：遍历 `achievements_override.achievements`，**同 code 已存在一律跳过**（`_dlc_achievements_skipped` 收集），
  因此原版 54 条一个字段都不会被改写；测试对原版每条的 `JSON.stringify` 逐一比对，不抽样。
- **原字典不被就地修改**：`data.duplicate(true)` 后只动副本；测试断言原版 `achievements.size()==54`、`groups` 无 `M`。
- **groups / event_hooks / _meta 只追加**：原版 7 组与 11 个事件名逐值不变（测试比对），新增 8 个事件名与 M 组定义。
- **关闭即原样**：`dlc` 为空 / 无 `achievements_override` / `achievements` 为空 → `is_same()` 返回入参本身（引用相等，零拷贝）。
- **上限实算**：`_meta.total_points` 写的是 `max_points(合并后 data)` 的结果（不是抄 DLC 数据里的声明值），
  测试另把 `_meta` 声明值与原版逐条点数实算对账。

## 5. 点数 / 等级阈值（只换总量，公式不动）

| 项目 | 原版（DLC 关闭） | DLC 开启 |
|---|---|---|
| 条数 / 满点 | 54 / 640 | 64 / 800 |
| 六档阈值（`rank_thresholds`） | 30 / 119 / 297 / 534 | **38 / 149 / 371 / 667** |
| rank 判定 | 严格 `>`；满点 `>=` → A5 | 同左（阈值按 `req×800/1080` 等比，`floor+1`） |
| 奖章等级 | 640 / 50 级 = 12.8 点/级 | 800 / 50 级 = 16 点/级 |
| 月收入 | 每点 +2 金、每 40 点 +1 晶 | 同左（800 点 = 1600 金 + 20 晶/月） |

- 换算来自原版 `RankingReqAry`（1080 点制 50/200/500/900），本作 640 点制沿用该等比逻辑；
  DLC 只是把 `max_points` 换成 800，`rank_thresholds` / `rank_for_points` / `medal_summary` 全部吃参数，无新常量。
- 测试覆盖：`rank_thresholds(640)/(800)/(1080)` 三档；阈值 ≡ 判定自洽（`rank_for_points(th)==i+1`、
  `rank_for_points(th-1)==i`）；空档 / 满点 `medal_summary`、月收入、M 组统计。

## 6. 界面（`achievement.gd`）

- **页签**：关闭 → 「总结」「细节列表」（2×540px，与接入前一致）；开启 → 追加「魔幻神罗 M」（3×360px）。
- **细节列表**：关闭 54 行；开启 64 行（M 组行显示 `name_zh` 中文名，如「帝国自由骑士」）。
- **M 组页**：只显示 10 行，按 `order` 升序（M1…M10；`list_achievements` 的字符串排序会把 M10 排在 M2 前，
  故 M 页单独按 order 排）；统计行「魔幻神罗 M 组（DLC-1 §5.3）· 已解锁 n / 10 · 成就点 x / 160 · 原版 54 条保持原样」。
- **总结页**：M 组徽章 + 「魔幻神罗（DLC-1）M 组：已解锁 n / 10 · 成就点 x / 160 · 满点 800（原版 640 + DLC 160）」；
  关闭时整行隐藏（`DlcMedal` / `DlcGroupLine` 均 `visible=false`）。
- **行名/进度**：徽章序号沿用全局列表序号（M 组与「细节列表」页同一枚章），不另造映射。
- **事件调试栏**：关闭 8 个按钮（原版事件）；开启追加第 9 个「加冕大选帝侯」（`grosskurfurst`），
  用于在界面里直接验证 M 组事件链路（点击 → M8 解锁 → 总结页 M 组行进 1 / 10、+20 点）。
- **帮助文案**：`?` 的 tooltip 与状态行按 `max_points(_data)` 生成（640 点制 30/119/297/534 + 12.8 点/级；
  DLC 800 点制 38/149/371/667 + 16 点/级），不再硬编码 640。

## 7. 事件接线状态

| 事件 | 触发点（现状） | wired |
|---|---|---|
| `league_won`（M1 复用） | `league.gd` 夺冠结算（原版已接线，M1 自动搭车） | ✅ |
| `faction_honoured`（M5 复用） | `quest.gd` 声望升 Honoured（原版已接线；M5 需 ctx 额外带 `honoured_count`） | ⚠️ 需补 ctx |
| `bavaria_tilly_defeated` | T3 第 7 轮击败蒂利（`league.gd` 逐轮对手判定） | ⏸ 未接 |
| `brandenburg_schwarzenberg_defeated` | T3 第 6 轮击败施瓦岑贝格 | ⏸ 未接 |
| `hansa_master` | 黑市五档自由市全通（`market.gd`） | ⏸ 未接 |
| `teutonic_honoured` / `hospitaller_honoured` | 条顿 / 医院声望升 Honoured（与 `faction_honoured` 同点） | ⏸ 未接 |
| `grosskurfurst` | 加冕决战胜利（加冕入口未实现） | ⏸ 未接 |
| `gutenberg_dungeon` | D7 通关（`dungeon.gd` 的 `dungeon_completed` 同点） | ⏸ 未接 |
| `endgame_a_rank` | 终局面板评级落库（`end_game.gd`） | ⏸ 未接 |

**本步只做系统层与成就界面**，按文件所有权未改任何玩法场景；8 个新事件名 + ctx 形状已写进 DLC 数据
`achievements_override.events`，接线方按表补发即可（`on_event` 已认可这些事件名）。

## 8. 测试（`tests/test_dlc_achievements.gd`）

1. **数据段**：10 条 / 160 点；每条的 code/group/order/标题（逐条对齐 §5.3 原文）/title_en/描述长度/
   点数（逐条 + 落在 10-25 区间）/One_time/goal_count/trigger 的 event 属 M 组事件集合、kind 合法、
   缺字段校验（match 要 field+value、threshold 要 metric+threshold）、`inferred=true`；8 个新事件各带 ctx 说明。
2. **点数声明**：`_meta` 的 54/640/10/160/64/800 与六档阈值 [38,149,371,667]；并与原版逐条点数实算对账。
3. **合并**：64 条；原版 54 条 `JSON.stringify` 逐条相同；原字典未被就地修改；groups 追加 M 且原 7 组仍在；
   事件目录 11→19、原 11 个逐值不变；`_meta` base 640 / total 800；M 条目带 `dlc`/中文名/trigger；
   `max_points == 800`；skipped 为空（无 code 冲突）。
4. **关闭**：空 dlc / 无覆写 / 空覆写 / 只有 `_meta` / 空 data → `is_same()` 返回入参；关闭时 54 条 / 640 点 / 11 事件。
5. **点数与等级**：`rank_thresholds(640/800/1080)`；`rank_for_points` 边界（37/38、148/149、370/371、666/667、799/800）；
   阈值与判定自洽；空档 `medal_summary`（Lv.1、下一档 38 点）；满点（Lv.50 / A5 / `is_max`）月收入 1600 金；
   M 组统计（0/10·0/160 → 10/10·160/160）；M 组条目按 order 排序；关闭时 M 组统计为空。
6. **事件**：10 条 M 成就逐个解锁 + 幂等；阈值/匹配值不满足时不触发（stations 4 / elector 错 / rank B / dungeon1）；
   `grosskurfurst` 只解锁 M8 不误伤；`on_events` 批量；事件目录含 M 组事件。
7. **关闭时事件**：同一批 M 组事件零命中、不写入任何 M 键；原版轴仍正常（`league_won village` → L1、
   `faction_honoured all` → Q9，均不含 M1/M5）。
8. **场景**：关闭 → 54 条 / 2 页签 / 54 行 / M 行与徽章隐藏 / `成就点 0 / 640` / B1 行仍是「Decathon」/
   无 `_dlc_achievements_added` 标记；开启 → 64 条 / 3 页签（第 3 个 `TabDlc`「魔幻神罗 M」）/ 64 行 /
   `成就点 0 / 800` / M 组行可见且含「0 / 10」「160」/ M1 行「帝国自由骑士」/ 切第 3 页签后 10 行且首尾为
   `Row_M1`…`Row_M10`；事件调试栏 8→9 个按钮（第 9 个「加冕大选帝侯」tooltip 含 `grosskurfurst`）；
   触发一次 `grosskurfurst` → 总结页 M 组行进到「1 / 10」且 +20 点、`_state[M8].is_achieved == true`、
   M 组页统计同步「1 / 10」。

**结果：37/37 PASS**（`tmp/run_tests.sh`：35 个既有 + 本步 `test_dlc_achievements.gd` + 并行步骤的 `test_dlc_map.gd`，0 失败）；
本步单独运行 `--script res://tests/test_dlc_achievements.gd` 时全部 10 段（8 组系统断言 + 2 组场景）全绿。

## 9. 遗留与 TODO

1. **M 组点数逐条分配**是区间内的设计取舍（10/15/15/15/20/15/15/20/20/15 = 160），设计稿只给总量区间；
   若后续要调，只改 `achievements_override.achievements[*].points` 与 `_meta` 声明值（测试会同时校验）。
2. **M5 教随国定的事件语义**为推断（`faction_honoured` + `honoured_count`）；接入方需在声望结算处同时传
   `honoured_count`（0..4），否则 M5 不会触发（`inferred: true`，见数据 `_meta._todo`）。
3. **8 个 M 组新事件尚未在玩法场景接线**（`league.gd` / `market.gd` / `dungeon.gd` / `end_game.gd` /
   加冕决战入口）；本步只保证 `on_event` 认可这些事件名与 ctx 形状。
4. `title_en` 为自拟英文显示名；界面在 DLC 开启时优先显示 `title_zh`（原版 54 条仍显示英文名）。
5. **跨 DLC 开关的进度保留**：`_save()` 会保留存档里当前视图不认识的键，所以 DLC 关闭期间保存一次不会抹掉
   已解锁的 M 组进度；但 `new_state()` 只按当前 `_data` 建表，关闭时 M 组不进内存（界面/统计自然为 0）。
6. 成就界面 DLC 下的视觉走查（3 页签宽度、M 组行与「等级/收入」说明行的间距）未做像素级截图复核。
7. 第 4 层第 1 名 → 加冕决战的「M8 大选帝侯」事件仍依赖尚未实现的加冕入口（与第二步文档 §5 的加冕 Boss 判定同一遗留）。

---

# DLC-1 第四步实施记录（14 领地名称与产出覆写 + 场景显示）

> 范围：设计稿 §5.1（14 领地重塑）、§2（玩家起点 = `village_01` 海尔布隆自由骑士领）、§5.5（吕贝克 = 汉萨档 0）。
> 硬约束：**DLC 关闭时原版领地名逐字不变**（`Hilltown 乡` / `Luogh 村` / `Caldemount` …），围城开销 / 难度 / 天数 /
> 敌军编成 / 月收益**一个数字都不受影响**——覆写段只装显示名，装不下任何数值。由 `tests/test_dlc_map.gd` 验证。

## 1. 本轮交付

| 任务 | 状态 | 落地位置 |
|---|---|---|
| ① `locations_override`（14 领地显示名） | ✅ 完成 | `data/dlc_magna_germania.json`（追加 `locations_override` 段，14 条 + 4 条 `_meta` 说明） |
| ② 访问器 | ✅ 完成 | `scripts/autoload/content_db.gd`（只加 `get_locations_override()`，**没有**新增读 yield 的接口） |
| ③ 场景显示 | ✅ 完成 | `scripts/scenes/world_map.gd`（卡片名 + tooltip + 状态条）、`scripts/scenes/siege.gd`（列表卡 + 弹窗大标题）、`scripts/scenes/game_hub.gd`（顶栏封地标签） |
| ④ 测试 | ✅ 完成 | 新增 `tests/test_dlc_map.gd`；全套 **37/37 PASS**（35 个既有 + 本步 + 另一并行 agent 的 `test_dlc_achievements.gd`） |
| ⑤ 文档 | ✅ 本节 | `docs/dlc-implement.md` |

**文件所有权**：只写上述 2 个数据/autoload 文件 + 3 个场景脚本 + 1 个新测试 + 本文件；
`siege_system.gd` / `end_game_system.gd` / `locations.json` / `siege.json` / 其它 scenes·systems·autoload **未改**。

## 2. 文件与改动

### 数据（只追加一段，不改任何原版文件）
- **`data/dlc_magna_germania.json`** 末尾追加 `locations_override`：
  - 14 条领地键，**顺序 = `locations.json` 的 index 顺序**（`village_01..06` / `town_01..04` / `city_01..03` / `capital_01`）。
  - 每条 3 个数据字段 + 1 条注释字段：
    `name_zh`（§5.1 正文短名，tooltip 用）/ `display_name_zh`（§5.1 全名，卡片与封地标签用）/
    `name_en`（史实西文名，围城弹窗大标题用）/ `_role_zh`（§5.1 括号里的定位，供审计）。
  - `_meta` 写清 `yield_policy_zh`（本段**不写** yield 的原因）、`name_en_note_zh`（西文名的来源与待定稿项）、
    `order_zh`、`name_fields_zh`。
  - **未新增任何数值**：没有 `yield`、没有 `base_price`、没有 `difficulty` / `required_days` / `enemy`。

### 修改
- **`scripts/autoload/content_db.gd`**：只加一个访问器
  ```gdscript
  func get_locations_override() -> Dictionary:
      var lo = get_dlc().get("locations_override", {})
      if not (lo is Dictionary):
          return {}
      return lo as Dictionary
  ```
  走既有 `get_dlc()` 的生效判定（含「存档切档后自动重判」），关闭时返回 `{}`。没有派生段、没有写盘。
- **`scripts/scenes/world_map.gd`**：
  - `_loc_override(id)` / `_loc_title(id, loc)` / `_loc_tooltip(id, title, type)` 三个小工具。
  - 卡片主名 `display_name_zh`（关闭时回落 `loc.name`）；tooltip = `短名（西文名） · 类型`（关闭时为空，与旧版一致）；
    `_on_liberate` 状态条同样用覆写名。
  - 卡片新增 `name = "Card_<id>"`（原来匿名），供测试与定位用——不影响布局与回调。
  - **价格/类型/插图仍然只读 `locations.json`**，一行没动。
- **`scripts/scenes/siege.gd`**：
  - 列表卡 `NameLabel`（新增节点名）：DLC 开启 → `display_name_zh`；关闭 → `siege.json` 原版 `name`（`Hilltown 乡`）。
    `_refresh_cards()` 里同步一次（切档重进场景时不会留下旧名）。
  - 弹窗大标题 `DlgName`：DLC 开启 → `name_en.to_upper()`（沿用原版「纯西文大写」形态：`HILLTOWN` → `HEILBRONN`）；
    关闭 → 走原有「取 name 里的 ASCII 主名」逻辑，逐字不变。
  - **开销 / 难度星 / 天数 / 守护情报 / 月收益 / 状态机全部未改**：这些字段只读 `siege.json` + `locations.json`。
- **`scripts/scenes/game_hub.gd`**：`_build_topbar()` 增加一次 `_build_home_label(bar)`（在周内日进度与右侧资源条之间）。
  DLC 关闭 → 函数立刻 `return`，**一个节点都不建**，原版顶栏结构与文案逐字不变；
  DLC 开启 → 建 `HomeTerritory` 标签「封地　<`display_name_zh`>」，领地 id 取 `world_state.player_start_location_id`
  （= `village_01` → 「封地　海尔布隆骑士领」），宽度 228px / 16px 字，最长「封地　慕尼黑-雷根斯堡双城」≈ 208px 不溢出。

### 新增
- **`tests/test_dlc_map.gd`**（见 §6）。

## 3. 14 领地映射表（§5.1 逐条）

| 槽位 | 类型 | 原版名（`locations.json`） | `name_zh` | `display_name_zh` | `name_en` | §5.1 定位 / 交叉引用 |
|---|---|---|---|---|---|---|
| `village_01` | VILLAGE | Hilltown 乡 | 海尔布隆 | 海尔布隆骑士领 | Heilbronn | 玩家起点 · 帝国边境自由领（`world_state.player_start_location_id`） |
| `village_02` | VILLAGE | Luogh 村 | 瓦尔特堡 | 瓦尔特堡林村 | Wartburg | 新教译经圣地 |
| `village_03` | VILLAGE | Jainesmire | 帕绍 | 帕绍河谷 | Passau | 多瑙河畔教区乡邑 |
| `village_04` | VILLAGE | Tevmont | 沃尔姆斯 | 沃尔姆斯教区 | Worms | 莱茵河畔帝国教区 |
| `village_05` | VILLAGE | Kettsford 村 | 库尔姆 | 库尔姆边境村 | Kulm | 条顿骑士团前哨 |
| `village_06` | VILLAGE | Bartarium | 康斯坦茨 | 康斯坦茨湖镇 | Konstanz | 医院骑士团渡口（博登湖） |
| `town_01` | TOWN | Hollorim | 纽伦堡 | 纽伦堡自由市 | Nürnberg | 火器中心 |
| `town_02` | TOWN | Drogus | 奥格斯堡 | 奥格斯堡自由市 | Augsburg | 福格尔商行 |
| `town_03` | TOWN | Gladery | 吕贝克 | 吕贝克汉萨城 | Lübeck | 汉萨女王（§5.5 黑市档 0） |
| `town_04` | TOWN | Cheviot | 海德堡 | 海德堡选帝城 | Heidelberg | 普法尔茨首府（`electors.palatinate.capital_location_id`） |
| `city_01` | CITY | Lundene | 马尔堡 | 马尔堡修会要塞 | Marburg | 条顿大团长（`factions_override.blade.hq_zh`） |
| `city_02` | CITY | Jemsworth | 美因茨-医院棱堡 | 美因茨-医院棱堡 | Mainz-Hospitaler-Bastion | 美因茨大主教区 + 医院棱堡（`electors.mainz.capital_location_id`） |
| `city_03` | CITY | Aldor | 柏林-科恩 | 柏林-科恩要塞 | Berlin-Cölln | 勃兰登堡首府（`electors.brandenburg.capital_location_id`） |
| `capital_01` | CAPITAL | Caldemount | 慕尼黑-雷根斯堡 | 慕尼黑-雷根斯堡双城 | München-Regensburg | 巴伐利亚王都 + 帝国议会（`electors.bavaria.capital_location_id`） |

- **类型配额不变**：6 村 / 4 镇 / 3 城 / 1 都，与 `locations.json` 的 `type` 逐条一致（测试逐条比对）。
- **短名 / 全名分工**：`name_zh` 是 §5.1 正文的短名（卡片 tooltip、状态栏需要短的时候用），`display_name_zh` 是任务书与
  §5.1 括号里的全名（卡片主名、封地标签）。`city_02` 的短名与全名相同（设计稿只给一个名字），已允许。
- **西文名**：设计稿 §5.1 只给中文，`name_en` 取史实地名的标准德文拼写；三个复合领地
  （`Berlin-Cölln` / `München-Regensburg` / `Mainz-Hospitaler-Bastion`）按中文复合结构给出 → 见 §7 待定稿项。

## 4. 为什么 `locations_override` 里不写 `yield`

设计稿 §5.1 只说「保留 14 槽位与围城费用公式」，并明确**产出与原版一致**。因此本轮：

1. 覆写段里**一个 `yield` 都没有**（测试断言 14 条都不带 `yield`，连 `base_price` 都不许带）。
2. 围城月收益继续走 `SiegeSystem.monthly_yield(pid, siege.json, locations.json)` 的原路径：
   `village_01` = 实拍 `+400 金 / +2 晶 / +1 训练点`（带 `inferred` 标注），其余 13 处仍为 `"TODO"` → 回退实拍值 + `inferred`。
3. 写一份「和原版一样的 yield」进覆写层只会制造**第二真值源**（将来改一边忘一边），且对 UI 毫无作用 → 不写。
4. 测试反过来钉住「原版没被改」：`locations.json` 的 `village_01.yield` 仍是 `400/2/1`、`village_02.yield` 仍是 `"TODO"`，
   原版 `name`（`Hilltown 乡` / `Caldemount`）与 `siege.json` 的 `name` 也逐字未动。

## 5. 界面接线（三处，均为「开则换名、关则还原」）

| 场景 | 位置 | DLC 开启 | DLC 关闭 |
|---|---|---|---|
| `world_map.gd` | 领地卡片主名 | `display_name_zh`（海尔布隆骑士领 / 慕尼黑-雷根斯堡双城） | `locations.json` 的 `name`（Hilltown 乡 / Caldemount） |
| `world_map.gd` | 卡片 tooltip | 「短名（西文名） · 类型」（海尔布隆（Heilbronn） · 乡镇） | 空（与旧版逐字一致） |
| `world_map.gd` | 底部状态条 | 「解放 海尔布隆骑士领（- 100 Gold）」 | 「解放 Hilltown 乡（- 100 Gold）」 |
| `siege.gd` | 列表卡 `NameLabel` | `display_name_zh` | `siege.json` 的 `name`（Hilltown 乡） |
| `siege.gd` | 弹窗大标题 `DlgName` | `name_en` 大写（HEILBRONN / NÜRNBERG / MÜNCHEN-REGENSBURG） | `HILLTOWN` / `CALDEMOUNT`（原逻辑逐字不变） |
| `game_hub.gd` | 顶栏 `HomeTerritory` | 「封地　海尔布隆骑士领」 | **不建节点**（原版顶栏结构与文案不变） |

## 6. 测试（`tests/test_dlc_map.gd`）

| # | 覆盖 | 关键断言 |
|---|---|---|
| 1 | JSON 结构 | `locations_override` 恰 14 条；键序 = `locations.json` index 顺序；14 条 `name_zh` / `display_name_zh` / `name_en` **逐条**等于 §5.1 期望（`EXPECT` 常量，不抽样）；全名必含短名；`name_en` 无中日韩字符、无空格、只含拉丁字母/变音/连字符；`type` 与 `locations.json` 逐条一致 |
| 2 | 不编造数值 | 14 条都不带 `yield` / `base_price`；`locations.json` 的 `village_01.yield` 仍 `400/2/1`、`village_02.yield` 仍 `"TODO"`；原版 `name` 与 `siege.json` 的 `name` 未被就地修改 |
| 3 | 交叉引用 | `world_state.player_start_location_id == village_01`；`electors.{bavaria,brandenburg,mainz,palatinate}.capital_location_id` 分别落在 `capital_01 / city_03 / city_02 / town_04` |
| 4 | 访问器开关 | 缺键 / 空串 → `load_dlc()` 为 false 且 `get_locations_override()` 为空；`magna_germania` → 14 条、顺序正确、无派生 yield 段 |
| 5 | `world_map` 场景 | 开 → `Card_village_01` 含「海尔布隆骑士领」、tooltip 含「海尔布隆」「Heilbronn」、价格仍是 `100 Gold`；首都卡含「慕尼黑-雷根斯堡双城」+ `1500 Gold`；关 → 「Hilltown 乡」/「Caldemount」、tooltip 为空 |
| 6 | `siege` 场景 | 开 → 列表卡 `NameLabel` = 「海尔布隆骑士领」、首都卡 = 「慕尼黑-雷根斯堡双城」、自动弹出的 `DlgName` = `HEILBRONN`；关 → 「Hilltown 乡」/ `HILLTOWN`；**开/关两侧 `DlgCost` / `DlgDays` / `DlgYieldGold` 逐字相同**（-210 / 3 DAYS / +400） |
| 7 | `game_hub` 场景 | 开 → 顶栏有 `HomeTerritory` 且文本含「封地」「海尔布隆骑士领」；关 → `HomeTerritory` 不存在、原版 `DateLabel` 仍在 |

**结果：37/37 PASS**（`tmp/run_tests.sh`：35 个既有 + 本步 `test_dlc_map.gd` + 另一并行 agent 的 `test_dlc_achievements.gd`，0 失败）。
`test_dlc_map.gd` 单跑同样 PASS（`[TEST] dlc_map ALL PASS`）。

## 7. 遗留与 TODO

1. **`name_en` 待文案定稿**：§5.1 只给中文名，现取史实地名的标准德文拼写；`Berlin-Cölln` / `München-Regensburg` /
   `Mainz-Hospitaler-Bastion` 三个复合名是按中文结构自拟，未经设计稿确认。若定稿要英文（Berlin-Cologne / Munich-Regensburg …），
   只改 JSON 的 `name_en`，代码零改动（弹窗大标题会跟着变）。
2. **复合领地的短名**：`city_02` 的 `name_zh` 与 `display_name_zh` 相同（「美因茨-医院棱堡」）。若文案要
   「美因茨」/「美因茨-医院棱堡」两级命名，改 `name_zh` 即可。
3. **短名/西文名只在 tooltip 与围城弹窗出现**：世界地图卡片主名用全名（8–10 字在 288px 卡内不溢出），未做「短名优先」的自适应。
4. **`capital_01` 双城读作一城**：原版 1 座首都槽位，DLC 是「慕尼黑-雷根斯堡双城」合读；若将来要拆成两座需改
   `locations.json` 的槽位数（会破坏 14 槽位与 `siege.json` 一一对应），**不在本轮范围**。
5. **德文 `Lübeck` / `Nürnberg` / `München-Regensburg` 的大写化**：`String.to_upper()` 对 `ü/ö` 的映射由引擎决定，
   headless 下已验证产出的字符串非空且为拉丁大写；若某些平台渲染出小写变音，属排版细节，不影响数据。
6. **`locations_override` 与终局 / 成就 / 存档的接线**：存档仍以 `id`（`village_01` …）为键，**不写显示名**，
   所以改 DLC 名不会让旧档失效；终局面板（§5.4「帝国分裂态势总结」）与成就文案若要显示 DLC 领地名，
   直接读 `ContentDB.get_locations_override()[id].display_name_zh` 即可（本轮未改这两个场景）。
7. **南北张力接线未动**：占领领地的张力钩子（`ContentDB.record_territory_tension`）仍在第二步标注的待接点，
   本轮没碰 `siege.gd` 的结算路径（只换显示名）。
