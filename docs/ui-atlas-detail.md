# UI 素材补全：35 图集 sprite rect + SmallAvatars 头像接入

> 只动视觉：`scripts/ui/klo_ui.gd`（纯新增 API）、`scripts/scenes/{recruitment,classdb,classadv}.gd`
> 的视觉构建段、新增 `data/ui_sprites.json`。回调、数据读取、存档、systems、main_menu、battle、
> game_state 一律未改；`assets/ui/*.png` 原图未改（全部走 `AtlasTexture` 裁切）。

## 1. 盘点：`assets/ui/` 35 张图集

全部 **1166 个 sprite rect 已解出**（`data/ui_sprites.json`）。旧文档里"rect 未切"的 35 张现在没有遗留。

| 图集 | 尺寸 | sprite |
|---|---|---|
| GenericWindowAtlas | 2048×1024 | 184（含 27 个 `uui_classicons_small_*`、12 个 `ui_classadv_params_*`） |
| AtlasUpgradeFacility | 2048×2048 | 139 |
| BattleSceneAtlas | 1024×1024 | 90（序列化 92，差 2 见 §7） |
| AchievementsAtlas | 2048×1024 | 78 |
| SmallAvatarsAtlas | 1024×1024 | 73（职业头像，本轮接入） |
| NotificationAtlas | 1024×1024 | 62 |
| MainMenuAtlas | 2048×1024 | 56 |
| BlackMarketAtlas | 512×512 | 35 |
| DungeonAtlas | 2048×1024 | 31 |
| QuestAtlas | 2048×1024 | 30 |
| RecruitmentAtlas | 2048×1024 | 30 |
| Dungeon7Atlas | 2048×1024 | 28 |
| MainMenuPointAtlas | 512×512 | 25 |
| Dungeon4/5/6Atlas | 1024×2048 | 24 / 24 / 24 |
| BattlethonAtlas | 2048×1024 | 22 |
| Dungeon2/3Atlas | 1024×2048 | 22 / 22 |
| PremiumAtlas | 2048×1024 | 22 |
| SettingAtlas | 1024×1024 | 22 |
| EndGameAtlas | 512×512 | 21 |
| Dungeon1Atlas | 1024×2048 | 20 |
| SiegeAtlas | 1024×512 | 17 |
| ClassAdvPEAtlas | 2048×2048 | 14 |
| CreditAtlas | 512×256 | 9 |
| LevelUpAtlas | 1024×1024 | 9 |
| TutorialAtlas | 256×256 | 9 |
| ClassDBAtlas | 512×512 | 7 |
| InitAtlas | 2048×1024 | 5 |
| LoadingWallAtlas | 1024×1024 | 5 |
| ClassAdvAtlas | 512×512 | 3 |
| ToolTipAtlas | 64×64 | 2 |
| CreditPointAtlas | 512×512 | 1 |
| UIProfileBoxAtlas | 512×512 | 1 |

两个盘点更正：

- **没有 TrainingAtlas**。训练场立绘在 `raw/apk/unpacked/textures/` 是 **565 张独立 256² 贴图**
  （`ui_trpr_training_sprites_<advance|basic>_<动作>_<tier>_<分类>_<职业>`），不是图集，本轮未接。
- `SmallAvatarsAtlas` 实测 **73 个** sprite，不是旧文档写的 135（依据见 §4）。

## 2. 解析方法

APK 是 Unity **2017.4.29f1**，APK 里的 MonoBehaviour 没有 typetree，`UnityPy` 只能拿到原始字节。
图集数据在 `UIAtlas` MonoBehaviour 里，条目结构（4 字节对齐）：

```
int32 name_len | name(pad4) | float32 x,y,w,h | float32 x,y,w,h(副本) | 4~5 × int32
```

列表前 4 字节是 **count**。踩到的坑：部分 sprite（旋转/裁剪变体）在 rect 之后还有一整段附加
字段，条目长度不固定，所以下一条目起点不按固定步长算，而是**在 [end, end+400) 内找第一个
`name_len + 合法名 + 合法 rect` 的位置**；用 count 做最终校验 —— 35 张里 34 张解出条数与
序列化条数**完全相等**（唯一例外见 §7）。

脚本：`tmp/atlas_detail/build_ui_sprites.py`（旧版 `tmp/restore_recruit/parse_atlas.py` 的推广）。
rect 语义 = 图集左上角原点到 sprite 左上角，与 `AtlasTexture.region` 一致；已用实机截图逐张核对
（§6 的 `atlas_sprite_sheet.png`：27 个职业剪影、12 个属性图标、48 个头像）。

## 3. 产出与 API

`data/ui_sprites.json`：

```json
{ "_meta": {...},
  "SmallAvatarsAtlas": {"source":"abdfbfab...", "serialized_count":73,
                        "count_match":true, "size":[1024,1024],
                        "sprites": {"ui_classadv_char_normal_t1_k_knight":[908,674,77,98], ...}} }
```

`klo_ui.gd` 新增（不碰旧函数）：

- `sprite_db()` / `sprite_rect(atlas, name)` / `has_sprite(atlas, name)` / `sprite_names(atlas, needle)`
- **`sprite_from(atlas, name)`** —— 通用查询，返回 `AtlasTexture`，查不到返回 `null`
- `sprite_named(name, atlas_hint="")` —— 不知道在哪张图集时全库找
- `avatar_name(unit_id, idle=false)` / `avatar_tex(...)` / `avatar(parent, unit_id, dest, opts)`
  —— 单位 → SmallAvatars 头像；`idle=true` 取的是**白色剪影**变体（`icons_idle_*`），只适合小图标
- `class_icon_tex(unit_id)` —— 27 个职业剪影；`param_icon_tex(key)` —— 11 项面板加成图标

JSON 走 `FileAccess.get_file_as_string` 读一次后静态缓存，不依赖 autoload（headless 下安全）。

## 4. SmallAvatars：73 个头像

**为什么是 73 而不是 135**：`UIAtlas` 序列化的 count 就是 73，解析出 73 条且逐条 rect 不越界。
旧文档的 135 应是另一种统计口径 —— 另 5 张 `ClassAdv{Knight,Archer,Warrior,Magician,Thief}`
图集里还有 **166 个**同族 `ui_classadv_char_*`（未导入工程），73 + 其中 62 恰好接近 135，但
这不是可验证的划分，故只按 73 记。连通域扫出 157 个组件是因为头像互相贴近/相连，不是 sprite 数。

命名规则（实测 73 条全符合）：

```
ui_classadv_char_[icons_idle_]<variant>_<p|t1|t2|t3>_<k|a|t|w|m>_<短名>
variant = normal | unique | premium   （premium 另有 p 组：premium_p_obsknight…）
icons_idle_ 前缀 = 白色剪影图标版；不带前缀 = 彩色 Q 版立绘
```

映射（`klo_ui.gd` 的 `AVATAR_BY_UNIT`）：**42 个精确对应**（短名 = 单位 enum 的小写/缩写，
如 `kurestal_knight→t3_k_kknight`、`royal_knight→t2_k_templar`、`ucrusader→unique_t2_k_crus`、
`battle_mage→premium_t3_m_battleshaman`），**3 个兜底**（`uhero`/`uenchantress`/`upriest` 原版
没有专属头像 → 回退同阶同类）。校验：`class_stats.json` 的 47 个职业**全部**能取到头像。
招募的 `class_key`（knight/archer/warrior/**magi**/thief）经 `CLASS_KEY_UNIT` 归一。

## 5. 接入点（三处，均带回退）

| 场景 | 位置 | 接入 |
|---|---|---|
| recruitment | 候选槽（112×86） | 43×52 彩色头像在左，Lv 文本右移 4px；右下 15×15 职业剪影角标 |
| recruitment | 详情面板 | 名字条右上 70×80 头像（名字标签宽 230→172） |
| classdb | 47 张网格卡（64×82） | 32×36 彩色头像（未解锁灰化 0.55），无名次冲突；回退原 26×29 剪影 |
| classdb | 分类页签 | 5 个页签加职业剪影图标 |
| classadv | 左栏当前单位 | 名字右侧 64×76 头像（名字宽 256→186） |
| classadv | 职业树节点卡 | 30×34 头像（当前节点不灰化） |

全部是"查不到就隐藏/回退原表现"，不动任何回调与数据。**training.gd 未改**（不在本切片文件
所有权内）：要接训练场立绘处的头像，只需 `UI.avatar(self, unit_id, rect)` 一行。

## 6. 验证

- headless：`tests/test_*.gd` **24 个全绿**（含 `test_day_loop`）；另跑一次性断言脚本核对
  73 条头像、27 剪影、11 属性图标、rect 抽查（`ui_classadv_char_normal_t1_k_knight =
  [908,674,77,98]`）。
- 截图（`tmp/shots/`）：`atlas_recruitment.png` / `atlas_classdb.png` / `atlas_classadv.png` /
  `atlas_sprite_sheet.png`（rect 裁切核对）/ `atlas_overview_4.png`（四格总览）。
  截图用**隔离的 APPDATA** 跑（`tmp/atlas_detail/shot_iso.sh`），避免与其他 agent 争用真实存档。

## 7. 剩余缺口

1. `BattleSceneAtlas` 90/92：两个 sprite 的名字或 rect 不满足合法性判据被跳过。该图集只服务
   战斗场景背景，本轮未用，未深挖。
2. **没有专属头像的单位**：12 个剧情/付费单位（`unique_irvine` … `premium_jeanne`、`starter_*`）
   与怪物系（`black_*` / `bandit_*` / `drake_*` / `kuregon` / `king`）→ 返回空，界面回退职业剪影。
3. `ClassAdv{Knight,Archer,Warrior,Magician,Thief}` 5 张图集（166 sprite）**未导入工程**，若要给
   职业树用更细的头像，需要复制到 `assets/ui/` 并扩 `ui_sprites.json`。
4. 565 张 `ui_trpr_training_sprites_*` 训练场立绘（256²，独立贴图）未接。
5. 原版招募页还有 `speechbubble_big` / `unittab_idle|active` 等 sprite 未上屏。
6. 头像原图 60~160px，放大到 100px 以上会糊（无 2× 素材）。
7. 未做 Ruffle 原版界面对照 —— 招募/图鉴/进阶是 APK 的 NGUI 一代，SWF 是另一代，控件结构不同。
