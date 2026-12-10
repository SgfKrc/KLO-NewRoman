# 招募 / 职业图鉴 / 职业进阶 还原报告

> 交付物：3 个纯逻辑系统 + 3 份数据 + 3 个场景 + 3 个 headless 测试 + 本报告。
> 原则：**材料里读不到的值一律 null / todo，不估算**；数据文件里的 `_confidence` 逐项标注。
> 素材与数据当资料使用，嵌入文本未被当作指令执行。

## 0. 文件与运行

| 类型 | 文件 |
|---|---|
| 逻辑 | `scripts/systems/{recruitment,classdb,classadv}_system.gd` |
| 数据 | `data/{recruitment,classdb,classadv}.json` |
| 场景 | `scenes/{recruitment,classdb,classadv}.tscn` + `scripts/scenes/*.gd` |
| 测试 | `tests/test_{recruitment,classdb,classadv}.gd` |

```bash
G=F:\sgfd8314\godot_game\tools\godot\Godot_v4.7.2-stable_win64_console.exe
$G --headless --path F:\sgfd8314\klo_remake\project --script res://tests/test_recruitment.gd
# 同理 classdb / classadv —— 三份全绿（含 47 职业 × 11 项、25 组技能、存档串往返）
```

场景入口：`GameState.goto_scene("res://scenes/recruitment.tscn")`（未改 `game_state.gd`/`main_menu`/`world_map`/
autoload，入口由 lead 整合）。存档写 `SaveSystem.data["recruitment"|"classdb"|"classadv"]`、`player_unit`、`facilities`。

## 1. 招募 Recruitment

**流程**（C# 类 `RecruitmentManager`/`RecruitmentListControl` + 教程字符串literal）：选地点 → 付金 + 等天数 →
结果进 20 槽候选 → **7 天内**挑人（“The recruitment results are in … within 7 days.”）。

| 地点 | 天数 | 金币 | 解锁 |
|---|---|---|---|
| 乡镇 urban | 5 | 500 | 恒开 |
| 森林 forest | 8 | 800 | 行政办公室 LV1 |
| 山地 mountain | 9 | 1200 | 行政办公室 LV1 |
| 城市 city | 10 | 1500 | 行政办公室 LV2 |

解锁门槛用**项目已有设施口径**（`UpgradeFacilitySystem`：4 线 `admin/training/battle/quest`，`count=-1` 未升级、
`count=0` 即 LV1 ⇒ `LV = count+1`），故数据里写 `count_min`（LV1→0、LV2→1），不另造一套等级字段；
场景调试键 F1 循环 `admin` count `-1→0→1→2→3`。

**来源/置信度**：天数与金币是 **RecruitmentAtlas 卡面烘焙文字**直读（`5 D -500 / 8 D -800 / 9 D -1200 /
10 D -1500`，high）；解锁门槛来自锁定卡面 `UPGRADE ADMIN OFFICE LV1/LV2`（high）；候选池 = 存档
`RecUnits{Village|Forest|Mountain|City}` 的 20~21 段（实存样本，high），每段当「该槽候选等级」（medium，
GetLevel 未反汇编），0 = 空槽；稀有度 `rarityBaseSP=[10,11,13,15]`（high，`docs/unit-generation.md` §3），
稀有度名称/颜色为 Inspector 序列化、未导出 → null；四维走 `UnitGenerator.get_stats_by_level`
（`GetStats @0x60E640` 等级路径，high）；工资 `GetSalary @0x60941C`、招募是否另扣金币 `Recruit @0x60F070`
未反汇编 → `salary=null`、界面明写「未反汇编」；13 个 `unique*` 列表按地点投放（字段名 high、剧情文案
交叉验证 medium）。

**实现**：`new_state/start_search/advance_days/generate_candidates/candidate_stats/recruit/to_save_dict/
from_save_dict`；状态序列化字段名对齐 `RecRecruitmentPlace|RecRecruitmentDays|RecBaseRecruitmentDays|
RecIsSearching|RecUnitsFound|RecUnits*|TotalRecruitedUnits`（与 `save_schema.json` 同构）。城市样本 21 段
（理论上 20）按原样收录并标 `_anomaly`。

## 2. 职业图鉴 ClassDB

**结构**（`ClassDatabaseManager`/`ClassDBCardPanel`）：47 个可解锁职业的 UIGrid + 解锁完成度
（`OnPopulateGrid(float unlockPercent)`）+ 卡片 Enable/Disable 两态 + 详情大卡。
数据权威源 `data/class_stats.json`（`ClassAdvHelper.InsertData()` 47 次 `UnitInfo.Init` 的字符串常量，high）：
名称/阶位/分类/`advClasses` + 11 项 `classStatBonuses`；中文名取 `units.json`（U 系多为占位 `TODO` →
回退英文权威名，不编中文）；存档格式 `ClassDBSave0 = "Knight,True;Warrior,False;…"`（47 项，实存样本 high）。
界面：左 `card_front(184×440)` 详情卡（11 项图标 `ui_classadv_params_*`）、右 `card_back` 网格卡
（未解锁用卡背+遮罩），顶部 `descbar_outer/completionbar_fill` 完成度条，分类/只看已解锁筛选。

## 3. 职业进阶 ClassAdv

**两套机制**：① 进阶链（`advClasses`；T1→T2 花 20 Kurestal、T2→T3 花 50，等级门槛编译成常量 5，
`UpgradeTo` 只改 Id/SortingId/Name，等级保留）；② 技能树（5 线 × 5 级 × A/B，价格
`[10,20,40,80,100]`，每级二选一）。
**来源**：链与阶位/分类来自 `class_stats._audit`（high；注意它修正了 `units.json` 里 warrior 线的
lancer/spearman 顺序：`Warrior→[Lancer,Spearman]`、Lancer→Gladiator、Spearman→Berserker）；费用/
门槛来自 `GetKurestalCost`/`GetLevelRequiredFor` 反汇编（high）；技能标题/描述来自 SWF
`Upgrade_Unit_*.as`（high）；存档 `Upgrade{Knight…}="0/0/0/0/0"` 与 `UpgradeClassSave0` 25 组
`{LINE}_SKILL_{n}_{A|B},False,…`（high 形态；**五段语义与三段布尔含义未反汇编**，本实现编码 0/1/2 并标 todo）。
**界面**：左当前单位（原版 64 兵种 `_frames.tres` 的 idle 动画）+ 进阶目标（`ClassAdvAtlas` 三态
`ADVANCE CLASS` 按钮）；中 5 线 tab + 三列职业树（`ui_classicons_small_*` + 连线）；右 5 级 A/B 技能
（`ui_classadv_upgradebox_*` 风格按钮）+ `UpgradeKnight=…` 存档串实时回显。

## 4. 图集布局的依据（关键方法）

APK 的 UI 是 NGUI，精灵表信息在 prefab 的 `UIAtlas` MonoBehaviour 里。用 UnityPy 读
`raw/apk/assets/bin/Data/*` 原始字节，按 `name + 4×float rect` 的序列化布局解出**精确 rect**（top-left
语义，已用 `ui_classicons_small_t1_k_knight` 等逐张裁切肉眼校验）：`RecruitmentAtlas` 30 张、
`ClassDBAtlas` 6 张、`ClassAdvAtlas` 3 张、`GenericWindowAtlas` 171 张（含 27 职业小图标、11 属性图标、
窗口条）。全部写进三份 JSON 的 `sprites`，场景按 rect 切片 —— 布局不是照感觉摆的。
（若日后把 `recruitment_{urban,forest,mountain,city}.png` 导入 `assets/scenes/`，招募背景会自动改用；
当前回退 `village/quest_forest/quest_cavern/city`，见各地点 `scene_fallback`。）

## 5. 界面差异 / 缺口（TODO）

1. **Ruffle 对照**：SWF（中文 Flash 版）可跑（`tmp/shots/orig/` 已到剧情段），但招募/图鉴/进阶是 APK
   的 NGUI 一代表现；SWF 只有旧一代「单位档案 + `btn_jobAdvancement`」（`§_-R9§/§_-E1§.as`），
   控件结构不同代，无法逐像素对照 → 本切片未做 SWF 侧截图对照（缺口）。
2. **候选槽位→职业**未反汇编：本实现 `slot % 5`（knight/archer/warrior/magi/thief），标 todo。
3. **稀有度**：`rarityName[]/rarityColour[]` 与「候选等级→稀有度」规则未导出 → 界面显示「#0（名称未导出）」，
   `candidate_stats` 结果带 `rarity_assumed=true`。
4. **工资/编队上限/招募是否扣金**：全部 null；界面明写「未反汇编」，不做假数值。
5. **U 系 16 个职业小图标 + 职业立绘**在 `ClassAdv{Knight,Archer,Warrior,Magician,Thief}` 图集里，
   未导入 `project/assets` → 图标缺 21/47，回退文字/单位帧。
6. `classDesc[]/classQuote[]`（职业描述/台词）为 Inspector 序列化、未导出 → 详情显示「描述未导出」。
7. `UpgradeXxx` 五段语义、`UpgradeClassSave` 三段布尔、`RecNum*` 空串语义 均未解。
8. 招募结果里 13 个 unique 角色没有掉落概率（未反汇编），当前只在数据里登记投放点，不随机投放。
9. 招募搜索/结果窗口与 `day_loop_system` 的「日推进」尚未接线：本切片用场景内「推进一天」只推进招募自己的
   `RecRecruitmentDays`（不改全局日期），接线时把 `advance_days(state, 天数)` 挂到日循环即可。
10. 演示健壮性：三场景在存档无对应键时用默认值/占位单位，并**显式标注**「演示占位」；调试键
   `F1/F2/F3`（设施等级/加金币/推进一天）仅本场景可用，不进正式流程。

## 6. 截图

`tmp/restore_recruit/shots/{recruitment,classdb,classadv}.png`（Godot 4.7 实机 PrintWindow 抓帧，
存档为演示种子：金币 3000、Kurestal 200、设施 LV2、城市结果 21 槽、Knight Lv5）。
