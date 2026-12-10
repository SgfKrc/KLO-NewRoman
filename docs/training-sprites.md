# 训练场立绘（TrainingSprites）：复制、映射与接入

> 本轮只碰 `project/assets/ui/training/`（新素材）、`scripts/scenes/training.gd`（立绘段）、
> `data/training.json`（`sprite_pattern` + `sprite_map`）、`tests/test_training*.gd`、本文件。
> 未改 systems / 其他场景 / autoload。原则：**素材是资料，不改逻辑**。

## 1. 复制范围与取舍：全量 564（+1）

原版 `Atlas/TrainingSprites/{basic,advance}/<enum>/` 已被 APK 拆成独立 sprite：
`ui_trpr_training_sprites_<basic|advance>_<enum>_<tier>_<palette>_<class>.png`，
**256² RGBA**，12 个训练项 × **47 个职业/阶级变体 = 564 张，12.58 MB**。
已**全量**复制到 `project/assets/ui/training/`（565 个文件 = 564 + 原包多出的
`advance_equstrian_unq_android.png`，枚举名拼写重复但内容与 `equestrian` 版不同，代码不引用；
保留原样备查）。取舍：564 张仅 12.58MB，未采用「12 项 × 5 基础职业 = 60 张」的裁剪方案 ——
裁剪后高阶单位（T2/T3/U 系/特殊职业）会长期缺图，回退逻辑反而更脏。
Godot 导入：`--headless --import` 一次生成 565 个 `.import`（28s），ctex 走 lossless（不压 VRAM）。

## 2. 命名与映射

变体键 = 原文件名后缀：`<tier>_<palette>_<class>`，tier ∈ `t1/t2/t3/u_t2/u_t3/unq`，
palette 是原版 sprite 名的单字母分组（a/k/m/t/w/b/c/d/j/n/o/p/r），class 为职业名（保留原拼接：
`w_warr`、`m_mage`、`m_wiz`、`j_javenlineer`、`o_obsknight`）。

`data/training.json`：

- 每项加 **`sprite_pattern`**（完整 res:// 模板，组名已写死 basic/advance）：
  `res://assets/ui/training/ui_trpr_training_sprites_basic_rest_{variant}.png`
- 顶层 **`sprite_map`**：47 个 `variants`、`default_variant`（`t1_k_knight` = 原版主角 TRISTAN）、
  `unit_variant`（units.json 全部 76 单位 → 变体）、`class_variant`（职业名归一化 → 变体）、
  `resolve_order`。`icon_assets.status` 由 `found` 改为 `copied`。

单位 → 变体的解析顺序（`training.gd` 的 `training_sprite_variant`）：
`unit_variant[unit_id]` → `class_variant[当前 currentClass]` → `class_variant[of_class]` → 兜底。
高置信项：`archer→t1_a_archer`、`knight/starter_tristan→t1_k_knight`、
`starter_tezlar→t1_w_warr`、`royal_knight→t2_k_templar`、`kurestal_knight→t3_k_paladin`
（后两条依据 `units.json` 的 `swf_training_class = TrainingAvatar_Knight_T2/T3`，而 t2/t3 骑士变体
只有 templar / paladin）、`uhunter→u_t2_a_hunter`、`usniper→u_t3_a_sniper`（U_T2A/U_T3A）、
`android_guy→unq_android`。

**inferred（已在 json 标注）**：U 系 5 个无同族变体的单位按职业族就近
（`ucrusader→u_t2_k_templar`、`uhero→u_t3_k_paladin`、`uenchantress→u_t2_m_wiz`、
`upriest→u_t2_m_cleric`、`ukurestal_maiden→u_t3_m_bishop`）；`king`/`gold_knight_*`/`black_*`/
`bandit_*`/`drake_*`/`kuregon` 等敌方/怪物单位按骑士等族近似 —— 训练场只显示玩家单位，这些不会出现。

## 3. 接入（training.gd 立绘段）

- 左侧立绘区从「单位帧动画 / 首帧贴图」改为**训练立绘优先**：`TextureRect` 命名 `Portrait`，
  **256² 原尺寸 1:1** 居中于 `PORTRAIT_RECT`（原版 sprite 内容 bbox ≈126×157，1:1 与原版截图同尺度），
  `texture_filter = LINEAR`（项目默认 Nearest 是给矢量位图的）。
- `training_sprite_path(unit_id, type_index)`：取该项 `sprite_pattern` 替换 `{variant}`。
- `_refresh_portrait()` 在 `_refresh()` 开头调用 → **选训练项 / 切页签 / 换单位 / 推进一天都刷新**；
  训练中 `_selected_type` 已被锁定为 `training_type`，立绘即当前训练项。
- 回退链：训练立绘缺失 → `_build_portrait_fallback()`（SpriteFrames idle 循环，否则
  `UI.unit_portrait` 首帧），节点名 `PortraitFallback`；两者互斥显示。旧字段/节点名不变。
- 页签语义：基础页签的 6 项读 `..._basic_<enum>_...`，强化页签 6 项读 `..._advance_<enum>_...`
  （模板里已写死，不靠 item.group 的 `adv`/`advance` 拼写）。

## 4. 测试

- `test_training` 新增 **`sprite_assets`**：47 变体键、**12 项 × 47 变体 = 564 张逐一
  `ResourceLoader.exists`**、units.json 76 单位都在 `unit_variant` 且变体合法、关键映射逐条断言、
  立绘加载后 256²；`item_icons` 增加 `sprite_pattern` 前缀/`{variant}` 断言与 target_path 存在性。
- `test_training_scene`：场景构建后断言 `Portrait` 贴图 = `..._basic_rest_t1_k_knight.png`，并按
  健身(1)/跳舞(3)/剑术(6)/狩猎(11)/换单位 archer(阅读=2) 逐项断言路径、贴图与可见性。
- 全量：`bash tmp/run_tests.sh` → **32 个 headless 测试全绿**。

## 5. 截图与遗留

截图：`tmp/shots/training_21_rest.png`（休息态，TRISTAN→`basic_rest_t1_k_knight`）、
`tmp/shots/training_22_gym.png`（点「健身」→立绘换 `basic_gym_t1_k_knight`，举重动作）、
`tmp/shots/training_23_training.png`（训练中 3/6，立绘仍是健身项）、
`tmp/shots/training_sprites_compare.png`（原版 `orig/ingame_training.png` 左卡 vs 重制左卡并排：
立绘本体同一素材、同尺度；原版左卡的点阵/圆形纹样背景是既有差异，不属本轮）。

遗留：
1. **立绘是静态单帧**。原版是 SWF MovieClip（`TrainingAvatar_<Class>_T<n>` 动画），APK 只拆出
   每项一张 sprite，逐帧动画需 FFDec 导出 SWF 时间轴（FFDec 11.3.0 需 Java ≤17，本机 Java 21 报
   `Could not initialize class Configuration`）→ 暂用静态帧。
2. **卡面图标仍缺**（`card_icon: null`）：原版 6 个卡片图标是 SWF 矢量，卡面继续走 `icon_swf`。
3. 原包多出的 `advance_equstrian_unq_android.png` 未接入（拼写重复，内容与 equestrian 版不同，可能是
   原包冗余导出）。
4. U 系 5 个单位 / 敌方单位的变体为近似（见 2），若后续拿到原版 `LobbyCharControl` 的
   `TrainingSpriteEnum` 选择表可校正。
5. 立绘无入场/待机微动（原版有 MovieClip 循环）——静态帧下的取舍。
6. 原版左卡背景是点阵 + 圆形纹样（截图里立绘左后方的浅灰柱/月牙），重制仍是纯渐变 ——
   既有差异，与本轮立绘无关。
