# 剩余素材：SWF 补出成就大徽章 + 训练项卡面图标

工具链换成 **FFDec 26.6 + JDK 21**（`gap-fill.md` 记的「11.3.0 在 JDK 21 崩」已不成立）：
`-export sprite -format sprite:svg` 出矢量 → Godot 4.7 `Image.load_svg_from_string()` 4× 光栅化
→ 透明底 PNG。**只加素材，不改逻辑**。

## 1. 导出清单（`project/assets/ui/`）

| 文件 | DefineSprite | 内容 |
|---|---|---|
| `ach_medal_big.png` | 56534（A0，主图） | 金辐条+紫盘+橙骑士（红头巾），402×384 |
| `ach_medal_lv0..lv5.png` | 56534,56466,56396,56324,56246,56166 | 六档 rank 徽章 A0..A5：红头巾→灰头巾→银盔→银盔+羽→金盔→金盔+红披风 |
| `train_icon_<enum>.png` ×6 基础 | 55809,55807,55805,55803,55797,55795 | zZ/握拳/书/舞者/泳者/马车，145×145 |
| `train_icon_<enum>.png` ×6 强化 | 55777,55775,55768,55766,55762,55760 | 双剑/马蹄/气泡/棋盘/摔跤/鹿头 |

`<enum>` = rest/gym/read/dance/swim/travel/swordplay/equestrian/debate/chess/wrestle/hunting。
命令：`java -jar ffdec.jar -format sprite:svg -selectid <ids> -export sprite <out> <swf>`。

**定位**：成就窗 `57436`(`_-HH._-KH`) → 子 `_-Vw`(57309) → `AvatarMC`=`56535`，其子 `A0..A5` 即六档；
脚本 `_-KH.as:502` 的 `§_-LC§(AvatarMC,"A"+CurrRankLevel)` 证明按 rank(0..5) 切子。训练窗 `55996`
→ 实例 `_-Jg`=`55810`，子实例名 **`training0..training11` = `TraningEnum` 下标**（`setTrainingIcon`
按 `name.substr(8)` 匹配）。12 个导出后与 `tmp/shots/orig/ingame_training.png` 卡面比对，全中。

**图像处理**：训练图标原 shape 是「白圆盘 + 透明图形洞」（单 path，`fill-rule=evenodd`），直接导出是白盘；
按圆盘外接圆取反成「图形剪影 + 盘透明」，图形内白色细节变透明 → 与原版「浅紫图形 + 卡面深色线条」同构。
脚本 `tmp/swfexport/invert_icon2.py`。

## 2. 接入

- `achievement.gd`：`MEDAL_SWF`(6 档) + `_medal_tex(level,levels)`，`MedalBig` 换真徽章；
  `rank = floor((level-1)*6/50)`（Lv.1→A0、Lv.10→A1、Lv.50→A5）；缺文件回退旧图集。
- `training.gd`：`_make_card_icon` 优先 `icon_swf`（`UI.tex`）；选中 `ICON_ON` 白 / 未选中 `ICON_IDLE` 浅紫
  （对应原版橙底白图标、紫底浅紫图标）；图标框 84²→104×106 贴合原版占比。
- `training.json`：12 项加 `icon_swf`+`icon_swf_source`，`_meta.swf_card_icon` 记来源/命令/算法。
  **`icon` 字段刻意不动**：`test_training.gd` 断言 `items[0].icon=="text:zZ"`，它是回退值。
- `ui_sprites.json`：加 `SWFUi` 段（`kind=standalone_files`）；`has_sprite` 遇本段返回 false，无影响。

## 3. 验证

`tmp/shots/swf/`：`ach_empty_lv1/ach_lv10/ach_lv50`（A0/A1/A5）、`train_basic`、`train_basic_gym`（选中白图标）、
`train_adv`、`_medal_3states.png`。复现 `G --path project --script .../tmp/swfexport/shot_assets.gd`。
全量 headless 测试 **32/32 PASS**。

## 4. 遗留

1. 徽章原始舞台仅 101×97，4× 到 402×384；`MedalBig` 显示 176² 够用，更大需重跑光栅化（SVG 在 `tmp/swfexport/svg_all/`）。
2. 原版 6 档 rank 与重制 50 级不是一套表（原版有独立 `RankingReqAry` 阈值），只能按等级均分到 6 档。
3. 「最近的成就」5 格仍用 APK 图集金章（原版那 5 格是 SWF `57278` 圆章，任务未要求）。
4. 训练立绘 564 张仍在 `raw/apk/unpacked/textures/`，未复制进 `assets/ui/training/`。
5. 开工时 `test_battle_wire.gd` 基线失败（围城「出战」按钮，`siege` 不在本任务范围），收尾时已被修好。
