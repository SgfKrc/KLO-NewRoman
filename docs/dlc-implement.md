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

---

# DLC-1 第七步实施记录（内战前夜终幕：D7 重构 / 加冕决战入口 / 终局面板 / 定格占位）

> 范围：设计稿 §5.4（内战前夜收束）、§5.6（D7 布拉格皇城炼金地宫）、§6（终局接驳）、§6.1（`endgame_climax`）。
> 硬约束：**DLC 关闭时原版行为完全不变** —— D7 仍是 `Truth And Dare`（英文 6 条文案 / Viceroy Kraig）、
> 联赛主按钮仍是 `BattleButton`「进行战斗 / 进行结算 / 下一季」、终局面板仍是原版 2 按钮、存档不产生
> `climax_won` 键、`data/dungeon.json` 与 `data/end_game.json` **一个字节都没改**。
> 由新增 `tests/test_dlc_climax.gd` + 37 个既有测试验证（全套 **38/38 PASS**）。

## 1. 本轮交付

| 任务 | 状态 | 落地位置 |
|---|---|---|
| ① D7 重构（布拉格皇城炼金地宫 / 6 室 / 剧情锁） | ✅ 完成（内存覆写，不改 `dungeon.json`） | `scripts/scenes/dungeon.gd` |
| ② 加冕决战入口（T3 第 1 → 按钮 → 真实战斗 → `climax_won`） | ✅ 完成 | `scripts/scenes/league.gd` |
| ③ 终局触发条件「T3 第 1 + climax_won」（DLC 时） | ✅ 完成 | `scripts/systems/end_game_system.gd` |
| ④ 终局面板（8 档 + 帝国分裂态势总结 + 定格插画占位 + 7 按钮） | ✅ 完成 | `scripts/scenes/end_game.gd` |
| ⑤ 终幕规则（climax_won / 态势总结 / 通牒文本） | ✅ 完成 | `scripts/systems/dlc_system.gd`（追加终幕段） |
| ⑥ 测试 | ✅ 新增 `tests/test_dlc_climax.gd`，全套 38/38 PASS | `tests/test_dlc_climax.gd` |
| ⑦ 文档 | ✅ 本节 | `docs/dlc-implement.md` |

**文件所有权**：只写上述 5 个脚本 + 1 个新测试 + 本文件。
`data/dungeon.json` / `data/end_game.json` / `data/dlc_magna_germania.json` **只读未改**；
`game_state.gd`（autoload）/ `battle.gd` / 其它 scenes·systems·autoload 未改。

## 2. 文件与改动

### 2.1 D7 重构（`scripts/scenes/dungeon.gd`）

- 新增 `_dlc_overlay()`（`ContentDB.get_dlc()`，关闭时 `{}`）+ `_apply_dlc_overlay(data, dlc)`：
  **在 `data.duplicate(true)` 的内存副本上**覆写 `dungeons.dungeon7`，`data/dungeon.json` 不动。
- 覆写来源优先级：**`dlc_magna_germania.json` 的 `relics[6]` 可选中文键**（`name_zh` / `name_de` / `rooms` /
  `difficulty` / `map_background` / `guardian_zh` / `era_zh` / `hook_zh` / `gate_story_lock_zh`，以及待补的
  `match_descs_zh` / `desc_zh` / `boss_defeat_speech_zh`）→ 缺键才用 `dungeon.gd` 里的设计稿文案常量。
  JSON 一旦补齐就自动优先，代码零改动。
- D7 面板显示：标题「布拉格皇城炼金地宫」（+ 德文名/时代在底行）、难度 ★5、6 室、BOSS「暗影摄政克雷格」、
  6 条逐场文案（忠盾加里安 / 狂言剑客杰沃特 / 机关炼金士米迦勒 / 新晋圣枪谢罗姆 / 暗影死神奎雷斯 / 暗影摄政克雷格）、
  BOSS 战败台词（克雷格**破窗坠落 = 掷出窗外** → 御林铁卫醒悟 → 他已**散布「大选帝侯篡位、皇帝已死」谣言** →
  走出地宫时南北两道以太光柱撕裂天空）。
- **剧情锁**（§5.6 门槛「剧情锁（加冕后）」）：`_story_locked(info)` = 有 `dlc_story_lock_zh` 且
  `SaveSystem.data.climax_won != true`。锁定时「解锁本层」「进入战斗」都会被拦下并在状态栏说明；
  门槛行显示「剧情锁 —— 加冕大选帝侯后开启（未达成 / 已达成）」。
- 成就：D7 通关额外发 `gutenberg_dungeon{dungeon:"dungeon7"}`（M9「布拉格掷出窗外」），
  判定数据换成 `AchievementSystem.apply_dlc_achievements(...)`（含 M 组 10 条）——否则 M9 不在原版 54 条里。
- 标题行 DLC 时改「地下城 · 帝国七大遗迹 D1-D7（DLC-1 魔幻神罗）」；关闭时逐字不变（「地下城 · DUNGEONS 1-7…」）。

### 2.2 加冕决战入口（`scripts/scenes/league.gd`）

- **入口判定** `_climax_available()` → `DlcSystem.climax_available(...)`：DLC 开启 + 赛季已结算 +
  **第 1 名** + **最终层（`league_ids` 最后一层 = king / 七选帝侯角逐）** + 尚未获胜。
- **按钮**：入口可用时主按钮文案「加冕决战」、节点名 `ClimaxButton`（原版 `BattleButton` 名保留给关闭态与
  其它系统的接线测试）；加冕胜利且停在结算态时主按钮变「前往终局面板」`EndGameButton`。
- **战斗上下文**：`build_battle_context("climax", {...})`，Boss = `climax_boss()`（已判定记录优先，否则按张力现算），
  `meta.climax_boss` 回传；`label` = `endgame_climax.title_zh` + Boss 显示名，`detail` 标「§4.1 Final」。
  敌军编成由本场景自造并显式传 `enemies`（原因见 §5 遗留 3）。
- **结算**：`_consume_battle_result()` 识别 `source == "climax"` → `DlcSystem.record_climax_result(...)`；
  胜利写 `SaveSystem.data["climax_won"] = true` + 发 `grosskurfurst`（M8「大选帝侯」）+ 状态栏提示；
  失败不置胜（保留 Boss 与张力记录，可重打）。
- **调试口**：加冕态下 `F1 快胜 / F2 快负` 直接结算加冕决战（不碰联赛场次）；
  加冕已胜后调试行出现「终局面板（DLC）」（`DebugEndGameButton`），避免点过「下一季」后入口消失。
- 联赛夺冠/加冕的成就判定也换成合并后的成就数据（M1 复用 `league_won` 自动搭车）。

### 2.3 终局触发（`scripts/systems/end_game_system.gd`）

- `should_trigger(snapshot, data, extra_requirements = [])`：第三个参数可选，**2 参数调用与原版逐字一致**。
- 新增 `dlc_requirements(dlc_on) -> Array`：DLC 开启时返回 `[{key:"climax_won", required:true, description_zh:…}]`，
  关闭返回 `[]`。需求解析新增 `climax_won` 分支（读 `snapshot.climax_won`）。
- `build_snapshot()` 追加 `climax_won` / `dlc_enabled`（存档缺键 → `false` / `""`，原版不受影响）。
- 新口径：**DLC 时终局 = 原版 2 条（league_complete + total_league_passed）+ climax_won**。
  「第 4 层第 1 名」隐含在 `climax_won` 里（加冕入口只在 T3 第 1 名后出现），不再另加判定。

### 2.4 终局面板（`scripts/scenes/end_game.gd`）

- `_build_ui()` 分两支：`_build_ui_plain()`（原版布局，逐字保持）/ `_build_ui_dlc()`（DLC 布局）。
- DLC 面板构成（1280×720）：
  - 左列：**8 档评级**（`end_game.json` ratings 原样，SSS/SS/S/A/B/C/D + 保留 E）+ 分数/难度/时长/通关状态；
    下方「**帝国分裂态势总结**」（`DlcSituationText`）——帝国张力（±100，含倾向文案）、南 4 票 / 北 3 票 +
    战备说明（白蓝战旗·多瑙河 / 红鹰烽火·易北河）、加冕结果、判词「和约已死，帝国一分为二」、存档锁定提示。
  - 右上「**定格插画占位**」（`DlcFreezeTitle/Scene/SouthNote/NorthNote/Todo`）：暗化面板 + 场景说明
    （白山原野对峙 / 第一发火炮引信燃至尽头未炸响）+ **两封最后通牒**（南方白蓝火漆 / 北方红鹰火漆）+
    `TODO（美术）` 占位标注。
  - 右下：原版统计明细（7 项 + 时长项）+ DLC 说明行。
  - 底部：**7 个按钮**（§5.4 用户拍板）；点「继续」时 `_save()` 改为**合并写**，不再抹掉 `civil_war_lock`。
- **评级落库**：正式结算（非预览）且触发条件满足时发 `endgame_a_rank{rank}`（M10「三十年风暴前夜」，
  数据侧只认 A 级）并写 `SaveSystem.data["end_game"].civil_war_lock = true` / `civil_war_chapter = "eve_of_civil_war"`。
- 未通关/预览时状态栏逐条列出未达成项（DLC 文案：「第 4 层「七选帝侯角逐」尚未夺冠」「加冕决战尚未获胜」）。

### 2.5 终幕规则（`scripts/systems/dlc_system.gd` 追加段）

- `CLIMAX_WON_KEY = "climax_won"`；`climax_won(save)`；`climax_available(dlc, save, finished, last_rank, is_final_league)`；
  `record_climax_result(save, dlc, won, boss_id)`（胜利置 `climax_won`、写 `climax.won/won_tension`；
  失败写 `climax.last_result = "loss"` 但**不置胜**；DLC 关闭 → `ok=false` 且不写任何键）。
- `climax_summary(save, dlc)`：终局面板的「帝国分裂态势总结」数据源（纯逻辑可单测）：
  `tension / side / side_zh / range`、`votes`（按 `electors[*].bloc` **实数票**，不硬编码 4:3）、
  `south / north`（领袖 / 票源 / 修会 / 集结说明 / 通牒文本 / 火漆）、`climax`（对手 / 已判 / 已胜）、
  `event`（§6.1 事件与终幕遗迹）、`verdict_zh`、`freeze`（定格说明 + 两封通牒 + TODO）、
  `lock`（内战前夜 / 三十年魔幻战争）、`todo[]`（设计稿未给口径的项逐条标注）。
- 通牒文本与定格说明以常量给出（§5.4 原文语义），可单测、可被界面直接引用。

## 3. 关键口径

| 口径 | 值 | 依据 |
|---|---|---|
| `climax_won` 存档键 | `SaveSystem.data["climax_won"] = bool` | §6「终局：第 4 层第 1 + 加冕决战胜利」 |
| 加冕入口条件 | DLC 开 + 赛季结算 + 第 1 名 + 最终层 + 未胜 | §4.1 Final / §4.3 |
| 加冕 Boss | 张力 < 0 → 勃兰登堡；> 0 → 巴伐利亚；= 0 → 巴伐利亚（TODO） | 第二步已定，本轮接入战斗 |
| 终局触发（DLC） | `league_complete` + `total_league_passed≥1` + `climax_won` | §6 终局接驳 |
| 评级 | 原版 8 档不变（SSS≥9900 … D≥0，E 保留不可达） | §5.4 / `CalculateRating` 反汇编 |
| 南北战备度 | 按选举票数折算（南 4 = 57% / 北 3 = 42%） | §2 票数；设计稿未给兵力数值 |
| D7 门槛 | 剧情锁（`climax_won == true` 才可解锁/进战斗） | §5.6 表 |
| D7 房数 / 难度 | 6 室 / ★5 / `Catacombs` | §5.6 表 / `relics[6]` |

## 4. 测试（`tests/test_dlc_climax.gd`）

| # | 覆盖 | 关键断言 |
|---|---|---|
| 1 | 数据段 | `relics[6]`：6 室 / ★5 / Catacombs / 守护者克雷格 / 六室说明含 5 铁卫 + 克雷格 / 钩子含「掷出窗外」「谣言」/ 剧情锁含「加冕」；`endgame_climax`：`final_dungeon_id=dungeon7`、`event=prague_defenestration`、事件名含「双鹰裂变」、南北 Boss；**8 档清单与 `end_game.json` ratings 逐项一致** |
| 2 | 终局触发 | `dlc_requirements(false)==[]`、`(true)` 恰 1 条 `climax_won`；`league` 条件满足但 `climax_won=false` → `requirements_unmet` 且 `unmet==["climax_won"]`；`true` → ok；**2 参数调用仍按原版判定（不看 climax_won）**；`build_snapshot` 带 `climax_won`/`dlc_enabled` |
| 3 | 终幕规则 | 关闭：`record_climax_result` 拒绝且不产生 `climax_won`/`climax` 键、`climax_available` false；开启：胜利置 `climax_won` + `climax.won/last_result=win/won_tension`，失败 `last_result=loss` 不置胜；`climax_available` 五条件逐条（未结算 / 非第 1 / 非最终层 / 已胜 / 正常） |
| 4 | 态势总结 | 关闭 `ok=false / dlc_disabled`；开启：张力 +40 → north + 文案指勃兰登堡；南 4 票 57%、北 3 票 42%、自由市属北；领袖 / 修会集结（多瑙河 / 易北河）/ 火漆（白蓝 / 红鹰）/ 通牒含「和约已死」/ 判词「帝国一分为二」；加冕结果 + 对手显示名；定格占位含两封通牒 + TODO + 「引信」；锁 `Chapter=内战前夜` / 继承「三十年魔幻战争」；事件与终幕遗迹 |
| 5 | D7 场景（开/关） | 开：标题「布拉格皇城炼金地宫」/ 6 室 / ★5 / BOSS 克雷格 / 6 条文案覆盖 5 铁卫 + 克雷格 / 战败台词含「掷出窗外」「谣言」/ 简介含克雷格 / 剧情锁字段 / `dlc_applied` / 门槛行显示「剧情锁 · 未达成」/ 未加冕点「进入战斗」被拒；**`data/dungeon.json` 的 D7 仍是 Truth And Dare + 6 条英文**；加冕后门槛「已达成」且可解锁；关闭：Truth And Dare / Viceroy Kraig / 首条含 Garion / 无剧情锁字段 / 门槛「无（全 Null）」 |
| 6 | D7 成就 | 7 层全通进度下：DLC 开 → `achievements_state.M9.is_achieved == true`（`gutenberg_dungeon`）；关闭 → 无 `M9` 键 |
| 7 | 加冕入口 | T3 打满 → 结算前不可用、`_finish(1)` 后可用 + `climax.boss=bavaria`；`ClimaxButton`「加冕决战」且无 `BattleButton`；战斗上下文 `source=climax` / 5 体敌军 / `meta.climax_boss` / 标题含 Boss 名 / 详情含「§4.1 Final」；失利不置胜且入口仍在；胜利 → `climax_won` + `climax.won` + **M8 解锁** + 状态栏「加冕决战胜利」+ 主按钮 `EndGameButton`「前往终局面板」；回场消费 `last_battle_result{source:climax,win:true}` → `climax_won` 且结果被清空；关闭：不可用 / 无 `ClimaxButton` / 仍是 `BattleButton` / 无 `climax_won` 与 `climax` 键 |
| 8 | 终局面板 | 构造恰好 **A 级**（9000 分）存档（14 领地 + 满升级 41 + 声望 12 + 名人堂 54 + 资源 500 + 难度 Normal + 36 月内）：`DlcButtons` 恰 7 个、文案「继续/再玩/玩第一代/更多/付费/制作组/提交分数」、禁用态逐项 `[false,false,true,true,true,false,true]`；态势总结含张力 / 南 4 票 / 北 3 票 / 已胜 / 「和约已死」/ 内战前夜；两封通牒火漆与文本；`DlcFreezeTodo` 含 TODO；**M10 解锁** + `end_game.civil_war_lock/chapter` 落库；关闭：无 `DlcButtons`/`DlcSituationText`/`DlcFreezeTodo`，评级仍 A，副标题回到原版 `LeagueComplete` |

**结果：38/38 PASS**（`tmp/run_tests.sh`：37 个既有 + 本步 `test_dlc_climax.gd`，0 失败）。

## 5. 遗留与 TODO

1. **定格插画美术素材未产出**（§5.4 用户拍板的「白山原野 / 第一发火炮引信定格」插画）：本轮为
   **暗化面板 + 两封最后通牒文本 + `TODO（美术）` 标注** 的占位（`DlcFreeze*` 节点）。
   `DlcSystem.climax_summary().freeze.image` 预留空串，接素材时只需填图片路径并在 `_fill_dlc_panels` 里加载
   （`UI.tex()` / `TextureRect` 一行），文案与布局不动。
2. **7 个按钮的去向**（§5.4 用户拍板清单，按需实现可点部分）：
   | 按钮 | 状态 | 去向 |
   |---|---|---|
   | 继续 `DlcBtn_continue` | ✅ 可点 | 落 `EndGameResultShown` 后回主菜单（原版 `_on_finish` 语义） |
   | 再玩 `DlcBtn_again` | ✅ 可点 | 回主菜单重开新档（新档入口在主菜单槽位页） |
   | 玩第一代 `DlcBtn_gen1` | ⏸ 禁用 | 原版跳《The King's League》第一代 —— 本重制无该产品 |
   | 更多 `DlcBtn_more` | ⏸ 禁用 | 原版跳商店 / 更多游戏页 —— 本重制无外链 |
   | 付费 `DlcBtn_premium` | ⏸ 禁用 | 原版 IAP（Premium Pack）—— 本重制无内购服务 |
   | 制作组 `DlcBtn_credits` | ✅ 可点 | `GameState.goto_credits()` 制作组 / 版权页 |
   | 提交分数 `DlcBtn_submit` | ⏸ 禁用 | 原版 GameCenter / Google Play 排行榜 —— 本重制无平台服务 |
   禁用按钮只给 `tooltip_text` + `disabled`，**不做假动作**；将来接平台服务时把 `disabled` 去掉并接回调即可。
3. **`GameState` 缺 `climax` 回写分支**（autoload 不在本轮文件所有权内）：`apply_battle_result` 对未知
   `source` 落到 `_writeback_training`（**+50 金**、note「训练场演示战（与旧版一致）」），所以加冕决战的
   战斗结算面板文案与奖励不是最终口径。待接：`match src: "climax" → _writeback_climax(win)`，只记结果
   （`DlcSystem.record_climax_result`）不发数值，`SOURCE_RETURN["climax"] = "res://scenes/league.tscn"`。
   同理 `GameState._enemy_plan` 没有 `"climax"` 分支，本场景**显式传 `enemies`** 绕过（否则会拿到训练场 40 点编成）。
4. **加冕决战（Final 场）敌军编成数据缺口**：原版/A PK 均未导出 Final 场编成 → 以「最终层最强对手 strength」
   为基线，套用联赛公式 `20 + strength×5 + league_index×10` 再 **+15（Boss 加成）**，`seed = 9031` 固定可复现
   （`league.gd` 的 `CLIMAX_STATS_BONUS` / `_climax_enemy_plan()`）。若拿到真值只改这两个常量。
5. **`dlc_magna_germania.json` 待补键**（本轮**不写该 JSON**，故 D7 文案落在 `dungeon.gd` 常量里）：
   `relics[6].match_descs_zh`（6 条逐场文案）、`relics[6].desc_zh`、`relics[6].boss_defeat_speech_zh`。
   优点：补齐后 `_apply_dlc_overlay` 自动优先用 JSON、代码零改动（当前已按此优先级写）。
6. **南北战备度无量化口径**：设计稿只给选举票数（南 4 : 北 3），没有兵力 / 战备度数值 → 态势总结按票数折算
   百分比（57% / 42%）并在 `climax_summary().todo` 里标注；若后续给兵力表，只改 `votes` 的派生字段。
7. **M10「三十年风暴前夜」只认 A 级**（第五步数据 `endgame_a_rank` 的 `match.value = "A"`，`inferred`）：
   SSS/SS/S/B/C/D 评级不会解锁 M10。若设计意图是「任何评级通关都解锁」，改 DLC 数据的 `value` 为 `""`/去掉 match
   （数据侧改动，代码已把实际评级传给事件）。
8. **终局面板入口的边界**：加冕胜利后停在结算态时主按钮是「前往终局面板」；若玩家点「下一季」，
   主按钮回到联赛流程，入口移到窗口外调试行的「终局面板（DLC）」按钮（`DebugEndGameButton`）。
   原版 `end_game.tscn` 本来就**没有从 Hub 的正式入口**（A5 遗留），本轮不新增 Hub 入口（`game_hub.gd` 不在所有权内）。
9. **`civil_war_lock` 只是标记**：写入 `SaveSystem.data["end_game"]`（`_save()` 已改为合并写，不会被「继续」抹掉），
   但**不做读档拦截**（不禁止继续游戏）——「存档锁定于内战前夜」目前是叙事提示，不是玩法门槛。
10. **D7 剧情锁的调试旁路**：`F1/F2 快速结算` 与「解锁全部 7 层」调试按钮不受剧情锁限制（调试口，已在代码注释说明）。
11. **DLC 终局面板未做像素级走查**：headless 只能验节点/文案/禁用态结构；7 按钮一行（7×158 + 6×8 = 1154px）、
    态势总结 336×222 的换行行数、两封通牒 356px / 368px 列宽的实际观感需在 1280×720 窗口里人眼确认一次。
    若通牒文本溢出，改 `_build_ui_dlc` 里两个 `Label.size` 的高度或字号即可（数据与口径不动）。

# DLC-1 第六步实施记录（帝国十杰独特英雄 + 独有职业接入）

> 设计依据：`docs/dlc-magna-germania.md` §5.7（十杰总表 / 进化 A·B 轨 / 接驳说明）、§4.2（T0/T1/T2 联赛对手）、
> §5.6（D1/D3/D4/D5 遗迹守护者）、§3（四大势力）。
> 硬约束：**DLC 关闭（`dlc_enabled != "magna_germania"`）时原版行为完全不变**——13 个 unique 槽位口径、
> 11 个可投放槽位、47 职业进阶链、`activate_unique` 的 `{ok, state, unit_id}` 返回结构、图鉴 47 职业网格，
> 全部与接入前逐字一致。本步 1 个新测试 + 38 个既有测试（共 **39/39**）验证，0 失败。

## 1. 本轮交付

| 任务 | 状态 | 落地位置 |
|---|---|---|
| ① `heroes_impl` 四段（units_override / signature_classes / hero_evolutions / recruitment_conditions） | ✅ | `data/dlc_magna_germania.json`（追加 `heroes_impl`，`heroes` 段原样保留） |
| ② `RecruitmentSystem`：十杰覆写 + 招募条件 + 价格 | ✅ | `scripts/systems/recruitment_system.gd`（追加 §5.7 段 + `activate_unique` 可选 ctx/dlc） |
| ③ `ClassAdvSystem`：A/B 轨专属分支 + 50/80 圣晶 + 觉醒礼赠 | ✅ | `scripts/systems/classadv_system.gd`（`advance_options` / `advance` / `nodes_view` / `hero_panel`） |
| ④ 图鉴「帝国十杰」页 + 徽章 | ✅ | `scripts/scenes/classdb.gd`（第 6 个筛选页 `Filter_Heroes`，10 卡 + 11 项明细 + ★/◆ 状态徽章） |
| ⑤ 职业进阶界面「专属觉醒」行 | ✅ | `scripts/scenes/classadv.gd`（右栏链尾 `ChainSig` 金色行，点它走觉醒） |
| ⑥ 测试 `tests/test_dlc_heroes.gd` | ✅ 全绿 | 8 组共 200+ 断言（含两个场景级链路） |
| ⑦ 38 个既有测试 | ✅ 全绿（全套 39/39，含并行步骤 `test_dlc_climax`） | `tmp/run_tests.sh` |

**文件所有权**：只写 `data/dlc_magna_germania.json`（追加 `heroes_impl`）+ `recruitment_system.gd` +
`classadv_system.gd` + `classdb.gd` + `classadv.gd` + 新测试 + 本文件。`units.json` / `recruitment.json` /
`classadv.json` / `class_stats.json` / `content_db.gd` / `save_system.gd` / `recruitment.gd` **未改一个字节**。

## 2. 数据段 `heroes_impl`（只追加一段）

```
heroes_impl
├── _meta                # 用途 / 消费方 / counts / tier 口径 / inferred 说明
├── units_override       # 10 条：覆写原版实例（8）+ 新增实例（2）
├── signature_classes    # 10 条：独有职业 sig_* + 11 项 classStatBonuses + 专属被动
├── hero_evolutions      # 10 条：A 轨（T2→T3）/ B 轨（T3→T3★）+ 等级 / 技能 / 圣晶 / gate / 礼赠
└── recruitment_conditions  # 10 条：地点 / 价格 / requires / slot_field（原版槽位接线）
```

### 2.1 覆写映射（`units_override`，§5.7 十杰总表）

| 原版实例 | 十杰 | 覆写后职业（入队阶） | 四维 STR/AGI/INT/STA | 招募 | 势力 |
|---|---|---|---|---|---|
| `unique_quinsforth` | 铁手葛兹 | `royal_knight`（T2） | 38/22/12/36 | 森林 3200 | 自由骑士领 |
| `premium_malzahra` | 华伦斯坦 | `battle_mage`（T3） | 34/32/56/40 | 山地 5800 | 波希米亚雇佣 |
| `android_guy` | 布拉格魔像 | `android_guy`（T3） | 45/25/30/55 | 城市 6500 | 皇家秘宝 |
| `unique_corthello` | 蒂利伯爵 | `cleric`（T2） | 18/16/44/38 | 村镇 3500 | 巴伐利亚 |
| `unique_irvine` | 施瓦岑贝格 | `ranger`（T2） | 36/34/18/22 | 城市 3800 | 勃兰登堡 |
| `unique_tybolt` | 普劳恩 | `spearman`（T2） | 42/26/14/34 | 森林 3600 | 条顿 |
| `unique_christabel` | 瓦莱特 | `thief`（T2） | 38/54/20/32 | 城市 3900 | 医院 |
| `premium_jeanne` | 圣女让娜 | `champion`（T3） | 57/38/40/65 | 城市 5500 | 条顿客卿 |
| （新增）`unique_katrine` | 卡特琳娜 | `javelineer`（T3） | 48/42/15/35 | 山地 4600 | 罗马军团遗民 |
| （新增）`unique_gustav` | 古斯塔夫 | `royal_guard`（T3） | 44/28/24/62 | 城市 5200 | 帝国禁卫 |

- **A 轨英雄入队为 T2 精英**（葛兹/蒂利/施瓦岑贝格/普劳恩/瓦莱特），**B 轨入队为 T3**（华伦斯坦/魔像/让娜/
  卡特琳娜/古斯塔夫）——与 §5.7 进化机制「A 轨 T2→T3 / B 轨 T3→T3★」一致。
- 覆写字段：`name / name_en / name_zh / title_zh / quote / quote_zh`、固定四维（`str/agi/int/sta` + `fixed_stats`）、
  `rarity=3`、`recruit_from / recruit_place / recruit_price`、`faction / faction_id`、`evolution_track`、
  `passive{id,name_zh,description_zh}`、`classStatBonuses`（入队职业的 11 项，与 `class_stats.json` 同值）。
- **原版 `units.json` 不动**：覆写只在 Overlay 里，`effective_unit_override()` 把覆写叠在原条目上（深拷贝）。

### 2.2 原版两个未映射槽位在 DLC 下接上新实例

`recruitment.json` 的 13 个 unique 槽位里有 2 个 `unit_id: null`（原版有槽位无实例）：

| 原版槽位 field | 地点 | DLC 接上的十杰 |
|---|---|---|
| `uniqueJavelineer` | mountain | `unique_katrine`（卡特琳娜，§5.6 D3 守护者「重标枪传人」） |
| `uniqueRoyalGuard` | city | `unique_gustav`（古斯塔夫，§5.6 D5 守护者「长城铁卫统领」） |

`recruitment_conditions[*].slot_field` 记录映射；DLC 开启时 `unique_pool_of()` 把它们补成可投放
（11 → 13 个可投放槽位），关闭时**原样 11 个**。

### 2.3 独有职业（`signature_classes`）

10 个 `sig_*`：`sig_gotz / sig_wallenstein / sig_prague_golem / sig_tilly / sig_schwarzenberg /
sig_plauen / sig_valette / sig_jeanne / sig_katrine / sig_gustav`。

- 字段：`name_zh / name_en / line / category / tier / tier_label_zh / star / from_class /
  classStatBonuses(11) / passive / rarity 3 / train_xp_bonus 0.2`。
- **T3★ 记 `tier=4` + `star=true` + `tier_label_zh="T3★"`**：原版 47 职业只到 T3，`tier=4` 是覆盖层内部阶位，
  **不进 `classadv.json`**；`ClassAdvSystem.nodes()` 恒为 47，生效视图 `nodes_view(dlc)` 才 57。
- 11 项 `classStatBonuses`：设计稿 §5.7 **没有**逐项表（不存在 §5.7.2 子表），本段按 **专属被动语义推导**，
  量级参照 `class_stats.json` 同线 T3 职业；每条 `_inferred.classStatBonuses=true`（详见 §6 遗留 1）。

### 2.4 进化（`hero_evolutions`）

| 英雄 | 轨 | from → to | 等级 | 技能 | 圣晶 | gate（进化条件） |
|---|---|---|---|---|---|---|
| 铁手葛兹 | A | `royal_knight` → `sig_gotz` | Lv6 | ≥3 | 50 | T0 联赛击败葛兹 |
| 蒂利伯爵 | A | `cleric` → `sig_tilly` | Lv6 | ≥3 | 50 | 国教 / 医院 Honoured |
| 施瓦岑贝格 | A | `ranger` → `sig_schwarzenberg` | Lv6 | ≥3 | 50 | 占领柏林或新教 Honoured |
| 普劳恩 | A | `spearman` → `sig_plauen` | Lv6 | ≥3 | 50 | T1 联赛击败 + 条顿 Honoured |
| 瓦莱特 | A | `thief` → `sig_valette` | Lv6 | ≥3 | 50 | T1 联赛击败 + 医院 Honoured |
| 华伦斯坦 | B | `battle_mage` → `sig_wallenstein` | Lv8 | ≥3 | 80 | T2 联赛击败 + 黑市 ≥3 次 |
| 布拉格魔像 | B | `android_guy` → `sig_prague_golem` | Lv8 | ≥3 | 80 | D1 通关 + ≥30 圣晶 |
| 圣女让娜 | B | `champion` → `sig_jeanne` | Lv8 | ≥3 | 80 | D4 通关 + 条顿 Honoured |
| 卡特琳娜 | B | `javelineer` → `sig_katrine` | Lv8 | ≥3 | 80 | D3 通关 + 条顿 Respected |
| 古斯塔夫 | B | `royal_guard` → `sig_gustav` | Lv8 | ≥3 | 80 | D5 通关 + 国教 Honoured |

- **觉醒礼赠**：`gift_stats` = 主属性 +12（四维最高）/ 副属性 +8（次高）/ 其余 +5，逐杰按 §5.7 固定四维算出，
  直接累加（`UpgradeTo` 语义：只改职业 id / tier，等级与四维保留）。
- gate 的 `league` 条带 `text_zh`（如「T0 帝国骑士圈联赛击败铁手葛兹」），界面可直接显示缺口。

### 2.5 招募条件（`recruitment_conditions`）

与 §5.7「招募条件」列逐条一致：`place` / `gold` / `requires`（`league` / `dungeon` / `reputation_any` /
`reputation_all` / `market_trades` / `territory_any` / `kurestal` / `any_of`）/ `text_zh` / `slot_field`。
`requires` 与进化 `gate` 共用同一套判定引擎（`RecruitmentSystem.check_requirements`），语义见 §3.1。

## 3. 系统改动

### 3.1 `scripts/systems/recruitment_system.gd`（追加 §5.7 段，原版函数体未改）

| 函数 | 用途 |
|---|---|
| `heroes_impl(dlc)` / `has_dlc_heroes(dlc)` | 取 `heroes_impl` 段 / 结构可用性判定 |
| `hero_instances(dlc)` / `hero_instance_ids(dlc)` / `hero_override(inst, dlc)` | `units_override` 表与单条 |
| `hero_id_of_instance` / `instance_of_hero` / `slot_unit_id(field, dlc)` | 三种反向索引（实例↔hero_id↔原版槽位） |
| `origin_unit(inst)` / `effective_unit_override(inst, dlc)` | 原版条目 / 原条目 + 覆写叠加（关闭时原条目本身，引用相等） |
| `hero_condition` / `hero_evolution` / `signature_class(s)` / `signature_class_of_hero` | 各段读取 |
| `hero_instance_of_unit(unit, dlc)` | 单位字典 → 十杰实例（`unique.unit_id` / `hero_id` / `unit_id` 三来源） |
| `hero_recruit_price(dlc, inst)` | 招募价（`recruit_price` → `gold`） |
| `check_requirements(req, ctx)` | 条件判定引擎（见下） |
| `hero_requirements_ok(dlc, inst, ctx)` | 十杰招募条件判定 |
| `hero_status(dlc, state)` | 十杰招募状态（顺序 = `units_override`） |
| `activate_unique(state, unit_id, ctx = {}, dlc = {})` | **扩展**：十杰先判定条件（不满足 → `ok=false, reason="condition", missing, price`，state 不动）；其余走原实现 `_activate_plain` |
| `unique_pool_of(place_id, only_mapped, dlc = {})` / `pending_unique(..., dlc)` / `unique_status(..., dlc)` | 加可选 dlc：两个新槽位补 `unit_id`；关闭时不复制条目 |

**`ctx` 形状**（招募条件与进化 gate 通用）：

```gdscript
{
  "leagues": {"village": {"defeated": ["gotz"]}},   # 或 {"village": ["gotz"]}
  "dungeons": ["dungeon1", "dungeon3"],
  "reputation": {"royal": 2, "blade": 3},           # 1=Friendly / 2=Respected / 3=Honoured；也认 {tier:int}
  "gold": 3200, "kurestal": 30, "market_trades": 3,
  "territories": ["berlin"],
}
```

`check_requirements` 语义：`any_of` 组间 OR（组内仍逐项 AND）；`reputation_any` 任一达标；其余逐项 AND；
**ctx 缺键按「不满足」处理（严格）**；返回 `{ok, missing:[{key, text_zh, children?}]}`。

**关闭语义**：`dlc` 为空且 `ContentDB.get_dlc()` 为 `{}` → `has_dlc_heroes` false →
`activate_unique` 返回 `{ok, state, unit_id}` 三键（与接入前**逐字一致**）、`unique_pool_of` 不复制不改条目、
`effective_unit_override` 返回 `units.json` 原条目本身。

### 3.2 `scripts/systems/classadv_system.gd`

| 函数 | 改动 |
|---|---|
| `nodes()` | **不变**（恒 47；既有测试口径不动） |
| `nodes_view(dlc)` | 新增：原版 47 + 10 个 `sig_*`（DLC 关闭返回原版表**本身**，引用相等） |
| `get_node / adv_of / tier_of / next_tier / node_name` | 加可选 `dlc`：原版优先（1 次 hash 查询），未命中再查 `sig_*`；新增 `tier_label(class, dlc)` 显示 `T3★` |
| `advance_options(unit, dlc = {})` | 十杰且当前职业 = 该英雄 `from_class` 时，**在原有分支之后追加**一条 `signature` 条目（50/80 圣晶、Lv6/Lv8、技能 ≥3、gate）；原分支抽出为 `_base_option`（字段/顺序逐字保留） |
| `advance(unit, target_id, dlc = {}, ctx = {})` | `target` 命中某英雄 `to_class` 且 `from_class` 匹配 → 走 `_signature_advance`：校验 level → kurestal → skill → gate，成功后改 `unit_id/tier`、扣圣晶、**应用觉醒礼赠**、写 `hero_id/signature_class/awakened`；其余走原实现 |
| `hero_panel(dlc)` / `hero_panel_summary(dlc, saved)` / `record_hero_state(saved, hero_id, patch)` | 十杰面板行（含 11 项加成 / 被动 / 四维 / 轨道 / 条件）/ 计数 / 存档状态合并写 |

**判定顺序与失败原因**：`level` → `kurestal` → `skill` → `gate`（与原版「等级 → 货币」顺序一致，追加项在后）。
`skill` 只在单位字典带 `skill_level` / `invested` 时校验（未给出 = `-1` 未知，不阻塞）；`gate` 只在显式传 `ctx`
时校验（未传 = `null` 未校验；界面显示条件文本）。**这些软条件的最终把关在调用方**（见 §6 遗留 4）。

### 3.3 界面

- **`scripts/scenes/classdb.gd`**（职业图鉴）：DLC 开启时筛选栏多一个「帝国十杰 10」页 + 标题行显示
  「帝国十杰 x / 10（已觉醒 y）」，职业页完成度右上追加「 · 十杰 x / 10」。十杰页 10 张卡复用原网格绘制
  （`_hero_cards()` 与 `filter_classes()` 的卡片同构），状态徽章：未招募 = 原版卡背 + 暗色；已招募 = 亮卡 + ◆；
  已觉醒 = ★。明细显示**独有职业 11 项加成**（`val_i`）+ 四维 + 专属被动 + 觉醒条件（`d_adv`）。
  状态读 `SaveSystem.data["dlc_heroes"] = {hero_id: {recruited, awakened, track, level, signature_class}}`
  （缺键 = 未招募，容错）。DLC 关闭 → 无十杰页、无该按钮、完成度文本逐字不变（47 职业）。
- **`scripts/scenes/classadv.gd`**（职业进阶）：DLC 开启且单位是十杰时，右栏链尾多一行 `ChainSig`
  「★ 独有职业名」（金色 tint，右侧注记 `N 圣晶` / `需 Lv.x` / `圣晶不足` / `技能需 ≥3 级` / `条件未达`）。
  点它 → `_on_advance` → 扣 50/80 圣晶、应用礼赠、写 `player_unit`（含 `hero_id/str/agi/int/sta`）与
  `SaveSystem.data["dlc_heroes"]`。关闭 → 无该行（`find_child("ChainSig") == null`）。
- `_advance_unit_dict()` 现在额外带 `skill_level`（当前线已投等级）、`hero_id`、`unique` 与四维，供系统识别。

## 4. 测试（`tests/test_dlc_heroes.gd`）

| # | 组 | 关键断言 |
|---|---|---|
| 1 | `section_shape` | 四段各 10 条；`heroes` 段保留 10 条；逐杰核对 name/四维/价格/地点/职业/独有职业名/11 项键集合/被动/rarity/A·B 轨 Lv6·8 + 50·80 + 礼赠 12/8/5（且 +12 落在四维最高项）/gate 存在 |
| 2 | `override_data` | 原版 `units.json` 不含两个新实例且文件内容一字未改；`hero_instance_of_unit` 三种来源；关闭时不识别 |
| 3 | `recruit_conditions` | 无 ctx → `ok=false / condition / missing / price` 且 state 不动；条件齐 → 激活 + `hero_id/track/price`；只缺 gold → missing 含 gold；hero_id / 原版 field 入参归一；遗迹+圣晶、声望、黑市、占领逐项正反例；**两个新槽位 DLC 下才映射**（11 → 13）；`hero_status` 10 条 |
| 4 | `signature_panel` | `nodes()` 47 / `nodes_view` 57 / 关闭引用相等；10 个 sig_* 的名称·阶·T3★；`nodes_view` 深拷贝；`hero_panel` 10 行（11 项加成 + 四维 + Lv6/50）；`hero_panel_summary` 10/2/1；`record_hero_state` 合并不覆盖 |
| 5 | `evolution` | 葛兹 2 条选项（原版 + 专属）、Lv5 → level、圣晶 49 → kurestal、技能 2 → skill、gate 不满足 → gate；成功扣 50 + `sig_gotz` + tier 3 + 礼赠 38→50 / 36→44 / 22→27 / 12→17；B 轨 Lv8/80 且 tier=4；目标不对 / 当前已是 T3 → not_allowed |
| 6 | `requirements_engine` | 空 ctx 报 7 项缺失；齐备通过；`reputation_any` / `reputation_all` / `any_of`（组内 AND、组外 AND）/ float·null 容错 / 空 req |
| 7 | `disabled_noop` | 关闭时 `has_dlc_heroes` false / `activate_unique` 三键原语义 / `sig_*` 不存在 / 面板空 / 葛兹只有 1 条原版分支 / `advance(sig)` not_allowed / battle_mage 无选项 |
| 8 | 场景 | 覆写叠加（`name_zh=铁手葛兹 / str=38 / price=3200 / of_class=royal_knight`）；关闭回落原条目**引用相等**；`classdb.tscn` 关闭 47 无页签、开启 10 卡 + 11 项明细（`+25%` 首项）+ ★/卡背 + 切页/退回；`classadv.tscn` 关闭无 `ChainSig`、开启点觉醒 → `sig_gotz` / 圣晶 200→150 / STR 38→50 / STA 36→44 / `dlc_heroes.gotz` 落库 |

**结果：39/39 PASS**（`tmp/run_tests.sh`：37 个既有 + 本步 `test_dlc_heroes.gd` + 并行终幕 `test_dlc_climax.gd`，0 失败）。

## 5. 关闭时的不变量（逐条可测）

1. `ClassAdvSystem.nodes().size() == 47`；`nodes_view({})` 与原表**引用相等**；`get_node("sig_*", {})` 为空。
2. `advance_options(unit)` 的条目数与顺序 = 接入前（葛兹样例 1 条 `kurestal_knight`）；`advance(unit, "sig_*")` = `not_allowed`。
3. `RecruitmentSystem.activate_unique(state, unit_id)` 返回键仍为 `{ok, state, unit_id}`（测试断言 `size()==3`），
   `unique_enabled` 内容与原版一致；`unique_pool_of` 可投放槽位仍 11、条目不被复制。
4. `effective_unit_override(inst, {})` 返回 `units.json` 原条目**本身**（引用相等）；`unique_katrine` 为空。
5. 图鉴无 `Filter_Heroes` 按钮、`_hero_panel` 空、完成度文本原格式；进阶界面无 `ChainSig`。
6. 原版 `units.json` / `recruitment.json` / `classadv.json` / `class_stats.json` 文件内容未变（测试比对原文件字节）。

## 6. 遗留与 TODO

1. **设计稿没有 §5.7.2 的 11 项逐项表**：设计稿 §5.7 只给十杰的固定四维与被动，没有 `classStatBonuses` 逐项数值。
   本段按被动语义推导（如葛兹「精钢义肢」→ 高物防/抗击退/击退力），量级参照 `class_stats.json` 同线 T3 职业；
   每条 `signature_classes[*]._inferred.classStatBonuses = true`、`_confidence = medium`。若后续补表，只改 JSON 11 个数字。
2. **十杰 `quote_zh` 为本段自拟台词**（设计稿只给十杰名称/被动，未给台词）：每条 `units_override[*]._inferred.quote_zh = true`。
   `name_en` 取史实/原版槽位原型名（如 Götz von Berlichingen / Katrine the Javelineer），设计稿只给中文名。
3. **`recruitment.gd` 场景未接新接口**（文件所有权外，**: 未改一个字节**）：
   - `unique_pool_of(_place_id)`（742 行）未传 `dlc` → DLC 下两个新槽位不会出现在界面列表；
   - `activate_unique(_state, uid)`（757 行）未传 `ctx`/`dlc` → DLC 下十杰招募会走「条件不足」返回，
     场景只取 `["state"]`，**表现为点了没反应（不崩、不误激活）**；
   - `generate_candidates(..., opts)` 的 `opts` 未带 `dlc` → 新槽位不进候选。
   接线方式（3 处一行）：
   ```gdscript
   var _dlc := (get_node("/root/ContentDB") as Node).get_dlc()
   RecruitmentSystem.unique_pool_of(_place_id, true, _dlc)
   RecruitmentSystem.activate_unique(_state, uid, _hero_ctx(), _dlc)   # _hero_ctx 见 §3.1
   RecruitmentSystem.generate_candidates(place, rng, y, m, -1, {"unique_enabled": ..., "unique_owned": ..., "dlc": _dlc})
   ```
4. **招募候选 → 队伍单位的 `hero_id` 传递**：`recruit()` 返回的 `unit["unique"]` 已带实例 id，
   `hero_instance_of_unit` 能识别；但 `GameState` 的 roster 写入 / 存档结构不在本轮所有权内，未确认队伍单位
   保留 `unique` 字段。若队长单位入库时丢了 `unique`，进阶界面认不出英雄 → 需在 `GameState`（或招募场景）
   写入 `hero_id`。**这是十杰觉醒链在真实流程中的最后一个接线点**。
5. **技能 ≥3 与 gate 的最终把关在调用方**：`advance()` 只在单位字典带 `skill_level`/`invested` 时校验技能，
   只在显式传 `ctx` 时校验 gate；未给出 = 不阻塞（界面显示条件文本，不再硬拒）。理由：这两个上下文
   （建筑技能进度 / 势力声望 / 遗迹通关）分别由 `UpgradeFacilitySystem`、`QuestSystem`、`DungeonSystem` 持有，
   `classadv.gd` 目前只拿得到当前线进度。收紧办法：在 `classadv.gd` 组出 `ctx`（声望从存档、遗迹从
   `SaveSystem.data.dungeons`）后传给 `advance(unit, target, dlc, ctx)`。
6. **`dlc_heroes` 未进 `save_schema.json`**（所有权外）：目前是 `SaveSystem.data` 的自由键
   （`save_game()` 序列化整个字典，未知键保留、读档不丢），但 schema 文档里没有它。
7. **T3★ 用 `tier=4` 表示**：`classdb.json.tiers` 只有 `{1:T1,2:T2,3:T3}`，界面不显示 T4 而是读
   `signature_classes[*].tier_label_zh`。若有其它系统按 `tier` 数值做分档（如训练/战斗），T3★ 会落到未知档
   → 需在各消费点确认 `tier>=4` 的容错（本轮只覆盖进阶与图鉴）。
8. **十杰只做了招募条件与进阶，未做专属被动/11 项加成的战斗生效**：`passive` 与 `classStatBonuses` 只是数据 +
   界面展示；战斗侧（`unit_stats.gd` / `battle_system.gd`）不在所有权内，未接线。被动效果（免疫缴械、
   开场暴击光环、圣晶脉冲…）需要战斗事件钩子，属后续工作。
9. **专属训练项 +20% 经验**：`signature_classes[*].train_xp_bonus = 0.2` 已就位，但训练场
   （`training_system.gd`）不读它——效果量口径设计稿没给公式，不编造，只登记。
10. **十杰在图鉴里不参与完成度**：`ClassDBSystem.completion()` 仍按 47 职业算（十杰单独一行「x/10」），
    避免把 DLC 目标混进原版完成度百分比。

---

# DLC-1 全流程 E2E 验收记录（端到端一条龙 + 场景截图）

> 定位：前七步各交付一段并各配一个单点测试；本步**只加测试与文档**，不加任何玩法逻辑
> （`project/` 下除 `tests/test_dlc_e2e.gd` 新增外，一个字节未改）。
> 目的：证明七段能**串起来跑通**（而不是各自在孤立状态下全绿），并在真实渲染下留一份界面证据。

## 1. 本轮交付

| # | 交付物 | 说明 |
|---|---|---|
| ① | `project/tests/test_dlc_e2e.gd`（新增，739 行） | 全流程端到端测试，7 段（E1–E7），正向 + 反向各跑一遍 |
| ② | `tmp/dlc_shot.gd`（新增，临时，不进测试套件） | 场景截图脚本（窗口渲染 1280×720） |
| ③ | `tmp/shots/dlc/*.png`（8 张） | 主菜单开关态 / T3 对阵 + 排名 / 加冕决战按钮 / D7 剧情锁 + 已解锁 / 终局面板 |
| ④ | 本文档本节 | 测试结果 / 截图清单 / 发现的问题 |

**测试命令**（与既有 39 个测试同一套）：

```bash
# 单跑
Godot_v4.7.2-stable_win64_console.exe --headless --path project --script res://tests/test_dlc_e2e.gd
# 全量
bash tmp/run_tests.sh
```

**结果：40/40 PASS，0 失败**（39 个既有 + 本步 `test_dlc_e2e.gd`）。
单跑输出：

```
[TEST] dlc_e2e boot ok (新档原版 → 勾选生效 → 7 选帝侯 / 主菜单开关态)
[TEST] dlc_e2e league ok (T3 7 场第 1 名 → 张力 -25 判定勃兰登堡 / ClimaxButton)
[TEST] dlc_e2e climax ok (Final 编成 → apply_battle_result → 回场 resolved → M8)
[TEST] dlc_e2e endgame ok (+climax_won 触发 / A 级 / 态势总结 / 7 按钮 / M10)
[TEST] dlc_e2e d7 ok (未加冕剧情锁 → 加冕后解锁 → 6 房真实结算 → M9)
[TEST] dlc_e2e tension ok (任务 ±2 / 领地 ±2 / free 不变 / ±100 钳制 / Boss 联动)
[TEST] dlc_e2e dlc_off ok (原版层名/无加冕入口/无新键/D7 不锁/原版终局条件/钩子 no-op)
[TEST] dlc_e2e ALL PASS
```

## 2. E2E 七段（都走真实入口，不直接摆结果）

| 段 | 做什么 | 真实入口 | 关键断言 |
|---|---|---|---|
| **E1 boot** | 新档默认原版 → 写 `dlc_enabled="magna_germania"` → 覆盖层生效 | `ContentDB.load_dlc()/get_dlc()/is_dlc_enabled()`、`main_menu.tscn` | 新档 `get_dlc()=={}`、`climax_boss()==""`；开启后 `_meta.dlc_id` / 7 选帝侯按 seat 升序 / `endgame_climax.final_dungeon_id=dungeon7` / starting_year 1617；未知 id 不生效；主菜单 `DlcToggle` 文案「开启/未启用」+ `DlcHint` 提示行切换 |
| **E2 league** | T3（king）7 场全胜 → 第 1 名 → 场景结算 → Boss 判定 | `LeagueSystem.new_season/resolve_match/finish_season/is_season_complete` + `league.tscn._finish(1)` | 7 场打满 → `rank=1` / `promoted` / `TotalLeaguePassed=1` / `CompleteOneLeague` / `league_repeat+1`；层名覆写「七选帝侯角逐」；7 支代表军团（Kronberg…蒂利伯爵）；张力 -25（偏南）→ `save[climax].boss=brandenburg`；`ClimaxButton` 文案「加冕决战」 |
| **E3 climax** | 加冕决战真实战斗上下文 → 结算 → 回场 → M8 | `league._build_climax_context()` → `GameState.apply_battle_result(true)`（source=climax）→ 重建 `league.tscn` 走 `_consume_battle_result` | 来源 climax / 5 体敌军 / `meta.climax_boss` / 回场场景 league；`climax_won=true`、`climax.won=true`、回场后补 `resolved/name/tension/side/last_result`；`M8` 达成；已胜后入口关闭、主按钮变 `EndGameButton`「前往终局面板」 |
| **E4 endgame** | 快照 → 触发判定 → 评级 → 态势总结 → 面板 | `EndGameSystem.build_snapshot/should_trigger/compute` + `DlcSystem.climax_summary` + `end_game.tscn` | 快照带 `climax_won/dlc_enabled`；原版两条条件 + `climax_won` 才触发，缺它 `unmet=["climax_won"]`；构造档 A 级 = 9000 分（系统层与场景 `_result` 一致）；态势总结张力 -25/south/南 4 票 57%/加冕已胜/「和约已死，帝国一分为二」；7 按钮 + `DlcSituationText` + 定格占位 TODO；`M10` 解锁 + `civil_war_lock`/`civil_war_chapter=eve_of_civil_war` |
| **E5 d7** | 剧情锁 → 解锁 → 6 房通关 → M9 | `dungeon.tscn._select/_story_locked/_on_unlock` + `GameState.apply_battle_result(true)`（source=dungeon）×6 | 未加冕：`_story_locked=true`，`_on_battle`/`_on_unlock` 均被拦（状态栏「剧情锁」）；加冕后：`_story_locked=false` → 解锁进度 0 → 6 房逐房真实结算 → `progress 6/6` == room_number → 通关；重进场景触发 `gutenberg_dungeon` → `M9`「布拉格掷出窗外」 |
| **E6 tension** | 任务胜利 / 领地占领两条真实回写链路 → 张力 | `GameState._writeback_quest → ContentDB.record_quest_tension`、`_writeback_siege → record_territory_tension` | royal（南）胜利 -2；golden（北）胜利 +2 回 0；任务失败不计；攻占 city_03（north）+2 且写 `locations`；village_01（free）不变；99→+100（applied +1、clamped）、顶格再记 applied 0 / `at_limit`、-99→-100；张力 ±100 与 Boss 联动（+100→bavaria / -100→brandenburg / 0→bavaria+TODO） |
| **E7 dlc_off** | 同一套流程逐段回原版 | 同上，`dlc_enabled=""` | 层名仍是 `King's League`；结算第 1 名仍写 `last_rank=1`/`TotalLeaguePassed=1` 但**不建** `ClimaxButton`、`climax`/`climax_won` 键都不产生、`climax_won()=false`；D7 仍是 `Truth And Dare`、无 `dlc_story_lock_zh`、不被锁；原版 2 条件即触发终局（且 `climax_won=true` 也不能绕过原版条件）；张力钩子 `ok=false/reason=dlc_disabled` 且 save 不被改；任务胜利仍按原版发金、不写 `imperial_tension` |

> 说明：E7 的「原版」断言用的是**同一批场景与系统入口**，只把 `dlc_enabled` 置空——
> 这比另写一套原版断言更能证明「开关只切覆盖层、不改流程」。

## 3. 截图清单（`tmp/shots/dlc/`）

截图脚本 `tmp/dlc_shot.gd`，**必须窗口渲染**（原因见 §4 问题 ⑤）：

```bash
Godot_v4.7.2-stable_win64_console.exe --path project \
    --script F:/sgfd8314/klo_remake/tmp/dlc_shot.gd --resolution 1280x720
```

| 文件 | 内容 | 证据 |
|---|---|---|
| `01_main_menu_dlc_off.png` | 主菜单存档区 · DLC 未启用（灰色按钮 + 「原版内容」提示行） | 对照态 |
| `02_main_menu_dlc_on.png` | 主菜单存档区 · DLC 已启用（橙色按钮「魔幻神罗 DLC：开启」+ 覆盖层提示行） | §6.2 开关入口 |
| `03_league_t3_match.png` | 联赛 T3 对阵页：标题「七选帝侯角逐」、第 4 场 vs 安哈尔特、3 胜 0 负金冠格、评分 1300 | §4.1 T3 |
| `04_league_t3_ranking.png` | T3 排名表：玩家第 1（1300）、FÜRSTENBERG / KRONBERG / METTERNICH（Overlay 对手名） | §4.2 |
| `05_climax_button.png` | SEASON END + 7 格全金冠 + 主按钮「加冕决战」+ 状态栏「加冕决战 Boss：格奥尔格·威廉·冯·霍亨索伦（brandenburg，帝国张力 -25）」 | §4.3 / §4.1 Final |
| `06_d7_story_locked.png` | D7「布拉格皇城炼金地宫」6 室 / ★5 / 暗影摄政克雷格 / 声望门槛「剧情锁 — 未达成：需先赢下加冕决战」 | §5.6 剧情锁 |
| `07_d7_unlocked.png` | 同一层加冕后：「（已达成：加冕大选帝侯）」+ 左栏「布拉格皇城炼金地宫 [房间 0/6]」 | §5.6 |
| `08_endgame_panel.png` | 终局面板 A 级 SCORE 9000 / 帝国分裂态势（张力 +40 极北、南 4 票 57% / 北 3 票 42%、加冕已胜、和约已死、锁于内战前夜）/ 定格插画两封通牒 + TODO / 7 按钮（4 个禁用） | §5.4 |

> **时点说明**：拍摄时定格插画美术素材尚未接入（`DlcSystem.climax_summary().freeze.image == ""`，
> 面板按「暗化背景 + 两封最后通牒 + TODO」占位渲染）。拍摄后并行任务产出了
> `project/assets/intro/dlc_freeze_eve.png`；截至本记录写入时 `end_game.gd` 尚未引用它
> （`grep dlc_freeze_eve project/` 无命中），所以 `08_*` 仍是占位态——素材接入后此张需重拍。

## 4. 发现的问题（按影响排序；均未在 `project/` 内修，超出本步文件所有权）

1. **【注释过时·中】`league.gd:840` 说「GameState 尚无 `climax` 的回写分支 → 会走 `_writeback_training`」，
   但 `game_state.gd:690` 已有 `_writeback_climax`。**
   E3 实测证伪：`apply_battle_result(true)`（source=climax）返回
   `note="加冕决战胜利——大选帝侯已加冕"`、`gold/kurestal/rep_points` 全为 0（没有 +50 训练场奖励），
   `save.climax_won=true`。**建议**：删掉这段注记（纯注释，无功能影响）。
   同类的还有 `content_db.gd:185`「本轮只提供接口，quest.gd / siege.gd 待接」——
   实际 `game_state.gd:618/646` 与 `quest.gd:394` 都已接线，E6 走真实链路验证通过。

2. **【界面文案·中】联赛窗口标题重复：DLC 开启时显示「七选帝侯角逐 · 七选帝侯角逐」。**
   原因：`league.gd:_build_window` 拼 `"%s · %s" % [_league_zh(lid), league.display_name]`，
   而 `apply_dlc_overrides` 把 `display_name` 与 `display_name_zh` **都**覆写成同一串中文
   （`dlc_magna_germania.json` 的 `league_overrides.*.display_name_todo` 明确写了「德文 / 英文显示名未给」）。
   原版是「国王 · King's League」（中文 · 英文），DLC 下就退化成两段相同中文。
   **建议**（二选一，都不改数值）：① 给 `league_overrides[*].display_name` 填德文名
   （如 `Kurfürstenkollegium`）；② 窗口标题拼接前去重（`zh == display_name` 时只显示一次）。
   证据：`03/04/05_*.png` 三张截图的窗口标题栏。

3. **【界面布局·中】D7 详情长文案在 720p 下溢出视口，底部按钮行被裁掉一半。**
   `dungeon.gd` 的 `_build_ui` 用 `VBoxContainer` 自动布局，DLC 的
   `boss_defeat_speech`（约 250 字）+ `dungeon_desc`（约 140 字）把中栏撑高，
   底部 5 个按钮（`解锁本层 / 进入战斗 / 解锁全部 7 层 / 回到初始档 / 返回主菜单`）被推到 720 之外。
   原版 D7 英文文案短，不触发。**建议**：中栏详情套 `ScrollContainer`，
   或底部按钮行改用锚点（`PRESET_BOTTOM_FULL`）。证据：`06/07_*.png` 底部。

4. **【口径说明·低】T3 排名表只有 4 行，而 §4.2 有 7 支代表军团。**
   `apply_dlc_overrides` 只同步 `standings.rivals[j]` 的**前 3 名**（原版 `Ranking` 4 席结构：
   玩家 + 3 对手），所以排名表只见 FÜRSTENBERG / KRONBERG / METTERNICH，第 4–7 场代表
   （安哈尔特 / 萨克森亲卫 / 霍亨索伦红鹰 / 蒂利伯爵）只在**对阵卡**逐场出现。
   这不是缺数据（对阵页 7 场全对得上），但「七选帝侯角逐」的榜上只看到 3 席容易被误读为没做完。
   **建议**：排名页加一行注记「本层 7 场 = 七支代表军团；榜单沿用原版 4 席」。

5. **【工具限制·低】`--headless` 无法出场景截图。**
   dummy 渲染驱动下 `RenderingServer.frame_post_draw` 永不触发、
   `get_texture().get_image()` 拿不到帧（实测探针脚本直接挂死到超时）。
   **结论**：截图脚本沿用既有 `tmp/*_shot.gd` 的做法（窗口渲染 + `--resolution 1280x720`），
   本文 §3 的复现命令即以此为准；测试本身仍是 `--headless`（不出图，只断言）。

6. **【记录项·低】加冕胜利后若玩家**不回联赛场景**，`save[climax]` 只有 `boss/won` 两个字段。**
   `GameState._writeback_climax` 只写这两项；`resolved / name / tension / side / last_result`
   由回场时 `league._on_climax_settled → DlcSystem.record_climax_result` 补齐。
   影响可控：`climax_summary` 对 `resolved` 的判定是「climax 字典非空」，`name` 缺省走
   `climax_boss_name(dlc, boss)` 兜底，`tension` 缺省用当前存档张力 → 终局面板照常显示；
   只有「获胜当时的张力快照」可能被当前张力覆盖。E3 已断言回场路径补齐了全部字段。

## 5. 端到端不变量（E7 反向断言的原文，可直接复跑）

1. `dlc_enabled=""` → `get_dlc()=={}`、`is_dlc_enabled()==false`、`climax_boss()==""`、`dlc_requirements(false)==[]`。
2. T3 第 1 名结算：仍写 `finished/last_rank=1/TotalLeaguePassed=1`，但**不产生** `climax`、`climax_won`
   两个键，不建 `ClimaxButton`（主按钮仍是 `BattleButton`），层名仍是 `King's League`。
3. D7 仍是 `Truth And Dare`，无 `dlc_story_lock_zh` 字段，`_story_locked()` 恒 false。
4. 终局：`should_trigger` 只认原版两条；`climax_won=true` 但原版条件不满足时**不触发**（原版口径）。
5. 张力钩子：`record_quest_tension(save, ...)` → `{ok:false, reason:"dlc_disabled"}` 且 save 不被改写；
   真实任务胜利链路（`apply_battle_result`）不产生 `imperial_tension` 键，但照常发金。
6. 原版数据文件（`league.json` / `dungeon.json` / `locations.json` / `end_game.json`）一个字节未变
   ——本步没有写任何 `project/data/*`。

---

# 并行步：§5.4 内战前夜「定格插画」+ 终局 7 按钮改进（`dlc-freeze-art`）

> 设计依据：`docs/dlc-magna-germania.md` §5.4（南北两军于白山原野对峙、第一发火炮引信燃至尽头未炸响 →
> 定格插画 + 两封最后通牒 → 终局面板）；用户拍板「定格插画 + 两封最后通牒」。
> 文件所有权：`project/assets/intro/dlc_freeze_eve.png`（新增）、`scripts/scenes/end_game.gd`（插画 / 按钮部分）、
> `docs/dlc-implement.md`（本段）、`tmp/`（生成与截图脚本）。**`scripts/systems/dlc_system.gd` 与其他
> scenes / systems / autoload 一个字节未动**（`climax_summary().freeze.image` 仍是空串，见 §4）。

## 1. 交付物

| 文件 | 说明 |
|---|---|
| `project/assets/intro/dlc_freeze_eve.png` | **新增** 1280×720 / 1.28 MB，§5.4 定格插画（本 DLC 原创） |
| `project/assets/intro/dlc_freeze_eve.png.import` | Godot 4.7 导入器生成（与同目录其它素材一致） |
| `tmp/gen_dlc_freeze.py` | 生成脚本（Python + numpy + PIL，确定性种子 20261210，可复跑） |
| `tmp/dlc_freeze_shot.gd` | 截图脚本（真实场景实例化 + 平台入口点击） |
| `tmp/shots/dlc_freeze/01_endgame_dlc_freeze.png` | DLC 终局面板实拍（1280×720） |
| `tmp/shots/dlc_freeze/02_endgame_dlc_btn_hint.png` | 点「玩第一代」→ 状态行提示实拍 |
| `tmp/shots/dlc_freeze/03_freeze_art_full.png` | 插画本体在 1280×720 窗口内的目检图 |
| `tmp/shots/dlc_freeze/_crop_freeze_block.png` | 定格区块 2× 特写（插画横幅 + 两封火漆通牒） |
| `tmp/shots/freeze/_full.png` / `_crop_inapp.png` | 生成期预览（原图 / 终局面板显示尺寸 352×198） |

## 2. 插画生成本身（构图与参数，可复现）

`python tmp/gen_dlc_freeze.py` → 写 `project/assets/intro/dlc_freeze_eve.png`。

- **天幕**：竖向渐变 `(0.028,0.015,0.050)` → 地平线暖雾 `(0.235,0.128,0.166)`；两层低频雾噪叠加成紫色云带；
  190 颗星（亮度随高度衰减）。
- **白山原野**：三条 numpy 掩膜山脊（最远脊 / 白山主丘 / 近脊），**不透明遮挡**而非加法（否则天幕会被染成
  "霓虹灯线"）；山顶雪冠用**混色**（`paint_ridge(snow=…)`）而不是加法亮线；丘顶 1.15× 的星形猎苑 / 小教堂剪影。
- **两道以太光柱**：南白蓝 `x=330`（核 `(0.60,0.79,1.0)` / 晕 `(0.22,0.40,0.85)`）、北黑红 `x=958`
  （核 `(1.0,0.55,0.42)` / 晕 `(0.60,0.10,0.06)`）；细核 + 宽晕 + 极宽雾晕 + 4 条断续细丝 + 3 道斜射光，
  底部带地面光池。
- **两军剪影**：中景横列 `army_line()`（3 排小兵 + 前排大兵 + 长矛簇 + 小三色旗），南 `x 10→470`
  （外缘 h≈38 → 内缘 h≈19，地面 y 566→512），北镜像 `x 1270→810`；面朝中央、中间留出空地。
- **战旗**：南白蓝巴伐利亚菱格旗（lozenge，飘动边 + 燕尾破损）2 面；北黑底红鹰战旗（双翼 5 羽 + 鹰喙 +
  尾羽 + 金球）2 面。
- **焦点**：中景火炮 `(640, 512)`（轮圈 + 辐条 + 昂起炮管），引信燃至尽头：`FX,FY` 处一根短引信 + 三层
  径向余烬光 + 4 粒**悬停火星**——"定格在炸响前一瞬"。
- **烽火**：北侧远山两台三脚火盆（火舌三层 + 火星 + 上升烟柱 + 暖光晕）。
- **收尾**：雪原纹理、亮部 bloom（模糊后加回 0.55）、暗角、胶片颗粒 σ=0.013。
- 法线：不追求写实，元素可读 + 氛围；全部程序化绘制，无外部素材 / 无字体 / 无版权依赖。

导入：`Godot --headless --path project --import` 生成 `.import` 与 `.godot/imported/*.ctex`（首次必须跑一次，
否则运行时 `ResourceLoader.exists()` 为 false，界面走文字占位——不崩）。

## 3. 接入终局面板（`scripts/scenes/end_game.gd`）

- 新增 `FREEZE_IMAGE := "res://assets/intro/dlc_freeze_eve.png"` 与 `FREEZE_STRIP_H := 132.0`。
- `_build_ui_dlc()` 的定格区块改为 `_build_freeze_block(Rect2(452, 108, 780, 240))`：
  - **有素材**：`Control`（`DlcFreezeClip`，`clip_contents`）内放 `TextureRect`（`DlcFreezeImage`，宽 780、
    高按 16:9 缩放 ≈ 439），竖直**取景到 60% 高度**（地平线 / 两军 / 火炮一带），即 132px 高的电影横幅；
    上 / 下各叠一层 `UI.vgradient` 压暗，保证标题与画面说明压在图上仍可读。
  - **无素材**（文件缺失 / 未导入 / load 失败）：不建 clip / TextureRect，只留标题 / 画面说明 /
    `DlcFreezeTodo`（此时显示 DlcSystem 的 `todo_zh`，含 "TODO"）——**界面不崩**。
  - 两封最后通牒换成**羊皮纸卡 + 火漆印**：`_notice_card()`（StyleBoxFlat 纸底 + 棕色边线 + 圆形火漆，
    南 `#BFD9F2/#5C8FD6`、北 `#C0392B/#7C1B12`），正文 `Label` 名仍是 `DlcFreezeSouthNote` /
    `DlcFreezeNorthNote`（既有测试与外部引用不变）。
  - `DlcFreezeTodo` 在**有素材时**显示 `"插画素材：dlc_freeze_eve.png · 1280×720 · 本 DLC 原创"`
    （来源 / 尺寸 / 原创标注），无素材时回落到 `freeze.todo_zh`。
- 右侧统计明细面板随之下移：`(452, 308, 780, 320)` → `(452, 356, 780, 272)`，明细 11 行 11px + 阈值说明
  10px，仍在面板内。
- 数据仍全部来自 `DlcSystem.climax_summary()`；本段只做渲染与文案拼接，**不写盘、不改逻辑**。

## 4. 为什么不改 `dlc_system.gd`（`freeze.image` 仍为空串）

`climax_summary()` 属另一文件所有权，本步**未动**；`freeze.image` 保持 `""`，由场景侧
`_freeze_texture()` 自行判定与加载。`tests/test_dlc_e2e.gd` 的既有断言已接受
「`DlcFreezeTodo` 含 `插画` 或 `TODO`」两态，因此**无需**改 `dlc_system.gd` 也能通过。
若后续要让 `climax_summary()` 直接回填资源路径（纯逻辑可单测），只改一行：`"image": "res://assets/intro/dlc_freeze_eve.png"`，
并让场景优先读它——本步不改，避免与 `dlc-freeze-*` 其它分支的文件所有权冲突。

## 5. 终局 7 按钮：4 个平台入口不再 disabled

`DLC_BUTTONS` 里给 `gen1 / more / premium / submit` 加 `"gated"` 标记（**不置灰**），`_build_dlc_buttons()`
统一 `pressed.connect(_on_dlc_button)`；样式用 `plain`（次级）与 3 个真实去向的 `primary` 区分，tooltip 保留。

- 点击反馈：状态行 `"「玩第一代」需要 KONGREGATE 游戏页，本版未接入（原版走 IAP / 商城 / 平台排行榜；
  §5.4 遗留，非故障）"`（`more`=商店/外链、`premium`=IAP 内购、`submit`=KONGREGATE/排行榜，文案随按钮）。
- 面板构建时先给一条常驻说明：`"平台入口说明：玩第一代 / 更多 / 付费 / 提交分数 需要 KONGREGATE · 商店 ·
  IAP 服务，本版未接入（点击查看）"`。
- 继续 / 再玩 / 制作组 行为不变（`_on_finish` / `goto_menu` / `goto_credits`）。

## 6. 测试（同步改动 + 结果）

`tests/test_dlc_climax.gd` **仅两处断言**随行为变化（其余 7 个按钮的 id / 文案断言原样保留）：

1. `expect_disabled = [false,false,true,true,true,false,true]` → 改为断言 7 个按钮**全部可点**；
   并新增：`DlcBtn_gen1.pressed.emit()` 后状态行含 `KONGREGATE` 与 `本版未接入`（可点 + 有反馈的证据）。
2. `DlcFreezeTodo` 断言 `"TODO"` → 断言含 `"插画"`（素材来源行）；并新增
   `DlcFreezeImage is TextureRect 且 texture != null`（真素材已接入）。

结果：`tmp/run_tests.sh` → **TOTAL pass=40 fail=0**（39 个基线 + 并行新增 `test_dlc_e2e.gd`，0 失败；
`test_dlc_climax` / `test_dlc_e2e` 均 ALL PASS）。

## 7. 遗留与 TODO

1. **插画非写实**：程序化剪影 + 体积光，意在氛围与构图；若后续要原版风格的厚涂卡片，替换同名 PNG 即可
   （`FREEZE_IMAGE` 路径不变，尺寸建议保持 1280×720）。
2. **终局面板只显示 60% 高度的横幅**（132px 高、780 宽）：天上光柱与地面两军不能同时全幅展示，是版面
   （右侧 780×240 区块 + 两封通牒）决定的；全幅 1280×720 见 `tmp/shots/freeze/_full.png` 与游戏内资产本身。
3. **无多分辨率 / 无压缩纹理**：单张 1.28 MB PNG（生成时带噪点，PNG 压不小）；若后续要 APK 体积优化，
   可加 640×360 版本或改 WebP（需同步 `.import`）。
4. **缺素材回退未单测**：`ResourceLoader.exists()` 为 false 的分支只做了代码审查（不建 clip、
   `DlcFreezeTodo` 回 TODO 文案）；要单测需临时移走素材或注入路径，本步不做（避免动其他测试的资产）。
5. **左侧评级卡「正式结算」文案两行**贴到态势面板上沿（既有排版，本步未改）；如需收紧可把 `state` 字号
   13→12 或卡片 240→252。
6. **平台入口仍是"说明"**：不接 IAP / 排行榜，本步只把"点了没反应"改成"点了有说明"，不做假动作。
