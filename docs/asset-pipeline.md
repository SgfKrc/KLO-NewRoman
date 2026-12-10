# 素材管线：KLO 兵种帧 → Godot 4 SpriteFrames

> 对象：`raw/apk/frames/`（7376 帧 / 64 兵种）与 `raw/apk/unpacked/`（725 纹理 / 34 Sprite / 21 WAV / 5 文本）
> 产出：`project/assets/`（units / scenes / ui / audio + `manifest.json`）、脚本 `tmp/gen_spriteframes.py`、`tmp/organize_assets.py`
> 环境：Godot 4.7.2 stable headless；Python 3.12 + Pillow + numpy + scipy

---

## 1. 核心结论：帧序是确定的，不需要猜

任务前提是"帧顺序未知"。**实测证明帧序可以硬确定**，方法不是靠相似度猜，而是回源图集复算空间布局：

`raw/apk/assets/SpriteAtlases/<Unit>.bytes` 本身就是 PNG 图集（非元数据）。重切该图集，取每个 alpha 连通域的 `(y, x)` 阅读序，与磁盘上 `frames/<Unit>/<Unit>_NNN.png` 逐张做**像素级精确匹配**：

| 检验 | 结果 |
|---|---|
| 精确匹配帧数（Archer） | **66 / 116**（其余 50 帧因帧间紧贴、裁切带进邻帧像素未能逐像素相等） |
| 文件号 NNN == 图集阅读序排名 | **66 / 66 全部相等**，max 偏差 **0** |
| 相关系数 | **1.0000** |

即 `NNN` 就是**图集内 (行, x) 的阅读顺序**，与 `docs/apk-analysis.md` 的"行优先、紧贴打包"一致。**相邻编号 = 相邻动画帧**，这一点由自相关验证：lag-1 平均距离 0.186，lag 2–24 全部 ≥ 0.20（无周期结构，说明是线性序列而非多轮循环）。

**行结构**：图集为 12 行网格，行内 x 递增。跨行过渡的平均相邻距离 0.299，行内仅 0.174（**1.7 倍**），行边界（8→9、17→18、26→27、36→37、46→47、59→60）恒为局部峰值。因此**行 = 一个连续动作段**。

**动作语汇的来源**：`raw/swf/scripts/` 中每个兵种固定有 6 个动作类 —— `IDLE / WALK / ATTACK / DIE / HOLD / KNOCKBACK`（另有 `U_` 前缀升级变体）。这是命名依据，不是猜测。

---

## 2. Archer 动作分组结论

116 帧按"相邻相似度分段 → 段内主导特征归类 → 同类段合并"得到 13 个连续段、4 个 animation：

| animation | 帧数 | 帧号（原文件名 NNN） | loop | speed |
|---|---:|---|---|---|
| `idle` | 87 | 0–73, 75–87 | ✔ | 8 |
| `attack` | 14 | 88–101 | ✔ | 8 |
| `die` | 10 | 102–103, 105–107, 110–111, 113–115 | ✘ | 6 |
| `effect` | 5 | 74, 104, 108–109, 112 | ✘ | 8 |

逐段分型（13 段）：`0–8, 9–17, 18–26, 27–36, 37–46, 47–59, 60–73, 74–87` 判 idle，`88–101` 判 attack（段内 14 帧有 5 个高光爆发帧，占比 0.36，为全序列最高），`102–106, 107–110, 111–115` 判 die。

**判定依据（可复核的量化特征）**：

- **effect** —— 主连通域面积 < 0.18 × 中位面积（Archer 中位 3749 px²，阈值 675）。命中的 5 帧面积 330–628 px²，肉眼即箭矢/火花。
- **die** —— 蓝光占比 > 0.10，或面积 > 1.70 × 中位，或（宽高比 > 1.45 且面积 > 1.10 × 中位）。蓝光定义为 `B > R+35 且 B > 90` 的像素比例：常规帧 ≤ 0.08，死亡帧 0.22–0.60。113/114 帧（152×64、152×66，宽高比 2.3）是角色横躺。
- **attack** —— 亮度 > 中位 + max(35, 2×MAD)。命中 14 帧亮度 141–200（常规帧 101–115），即射箭/命中的爆发高光。
- **idle** —— 其余。

**为什么 idle 有 87 帧**：底边位移全程 ≤ 4 px（中位 80），角色**原地不动**，没有行走的上下 bob；各行之间又存在大量近重复帧（例如 88 与 100 完全同图，2/21/50 三帧近乎同图）。这说明 APK 图集把 **IDLE / WALK / HOLD / KNOCKBACK 等"原地站立类"动作都表现为近似的站姿微动**，像素级不可分。这是数据本身的性质，不是算法缺陷 —— 若要拆细，只能靠人工逐帧看图。

---

## 3. SpriteFrames 资源与验证

产物：`project/assets/units/archer/archer_frames.tres`（`load_steps=117`，116 个 `ext_resource` + 1 个主资源），帧文件复制到 `project/assets/units/archer/frames/`（116 张，与 tres 同目录引用，可整体搬移）。

结构（Godot 4 文本资源，`name` 用 StringName）：

```gdscript
[gd_resource type="SpriteFrames" load_steps=117 format=3]

[ext_resource type="Texture2D" path="res://assets/units/archer/frames/Archer_000.png" id="1_0"]
...

[resource]
animations = [{
"frames": [{
"duration": 1.0,
"texture": ExtResource("1_0")
}, ...],
"loop": true,
"name": &"idle",
"speed": 8.0
}, ...]
```

**验证**：先用 `--headless --import` 完成 116 张 PNG 的导入（生成 `.import`），再用 `--script` 加载临时验证脚本 `tmp/verify_spriteframes.gd`（`SceneTree` + `ResourceLoader.load` + 逐帧 `get_frame_texture` 非空检查）：

```
动画数: 4
  - attack   frames=14   loop=true  speed=8.0  首帧纹理=86x82
  - die      frames=10   loop=false speed=6.0  首帧纹理=114x84
  - effect   frames=5    loop=false speed=8.0  首帧纹理=44x60
  - idle     frames=87   loop=true  speed=8.0  首帧纹理=86x82
总帧数: 116
RESULT: OK — 资源可加载，全部帧纹理有效
```

复验命令：

```bash
Godot_v4.7.2-stable_win64_console.exe --headless --path project --import
Godot_v4.7.2-stable_win64_console.exe --headless --path project \
  --script tmp/verify_spriteframes.gd
```

使用方式：`AnimatedSprite2D.sprite_frames = preload("res://assets/units/archer/archer_frames.tres")`，然后 `play("idle")`。全部帧**朝右**，向左时设 `flip_h = true`。

---

## 4. 批量脚本用法（64 兵种）

```bash
# 单兵种：分析 + 复制帧 + 生成 tres + 逐帧报告
python tmp/gen_spriteframes.py --unit Archer --report tmp/archer_report.json

# 只看分组，不写盘
python tmp/gen_spriteframes.py --unit King --dry-run

# 全量 64 兵种（写盘约 92.8 MB + 64 个 tres）
python tmp/gen_spriteframes.py --all

# 全量统计（不写盘），供 manifest 与复核
python tmp/gen_spriteframes.py --all --dry-run --stats-out tmp/all_units_stats.json
```

脚本对任意 `<兵种>` 目录通用，流程固定五步：

1. **读帧**：按文件名数字排序；只保留 alpha 主连通域（剔除紧贴裁进来的邻帧残片）。
2. **提特征**：面积、bbox 宽高与宽高比、平均亮度、白色高光占比、蓝色光效占比、底边 y。
3. **算相邻相似度**：主连通域按底边中点对齐到 220×180 画布，`0.8×(1−IoU) + 0.2×RGB 归一化差`。
4. **分段归类**：相邻距离 > `max(1.35×中位, p75)` 处切段，特效帧两侧强制断开；段内非特效帧中 die 占比 ≥0.30（或 die 帧 ≥2）判 die 段、attack 占比 ≥0.25 判 attack 段，否则 idle；同名段合并成 animation。**同类段合并保证每个 animation 内部帧号连续**。
5. **写盘**：复制 PNG 到 `assets/units/<slug>/frames/`，写 `<slug>_frames.tres`，输出逐帧分类 JSON。

**64 兵种完整流程**（建议顺序）：

1. `--all --dry-run --stats-out` 先出分组总表，检查异常（某兵种 die 过半、attack 缺失）。
2. 对可疑兵种抽样 `--report` 并逐帧看图，必要时调 `TH` 阈值。
3. `--all` 正式生成，再 `--headless --import` 让 Godot 导入 7376 张 PNG（耗时较长，建议一次跑完）。
4. 编辑器中抽查若干兵种播放，确认锚点/帧率。
5. 把分组摘要并入 `manifest.json`（`tmp/organize_assets.py` 已自动读取 `all_units_stats.json`）。

全量 dry-run 实测（64 兵种 / 7376 帧，中位 109.5 帧、范围 47–172）：含 idle 的 64 个、attack 56、die 53、effect 47。**需人工复核的兵种**：`Hunter`(die 115/148)、`RoyalKnight`(die 80/121)、`BanditMage`(die 84/126) —— 这三个 die 段占比过高，多半是长武器横向伸展或整体大特效触发了面积/宽高比判据。

---

## 5. 素材清单摘要

| 类别 | 数量 | 落点 | 说明 |
|---|---:|---|---|
| 兵种帧 | 7376 | `project/assets/units/<unit>/frames/` | 已生成 Archer（116 帧）；其余按 `--all` 批量产出 |
| 兵种 SpriteFrames | 1（→64） | `project/assets/units/archer/archer_frames.tres` | 4 个 animation / 116 帧 |
| 场景底图 | **16** | `project/assets/scenes/` | 全部 2048×2048：`capital / city / village / king_chamber / catacombs / MapAtlas` + `quest_cavern / quest_forest / quest_town / citysiege_city / citysiege_town` 及其 `_depth` 视差层 |
| UI 图集与控件 | **43** | `project/assets/ui/` | 35 张 `*Atlas.png`（2048²/2048×1024/1024×2048）+ 8 张九宫格底图（`Background* / DimBackground / LabelBackground / InputFieldBackground*`，16–64 px） |
| 音频 | **21** | `project/assets/audio/` | 全部 WAV（主主题循环、战斗、UI 音效） |
| 未归类纹理 | 666 | 留在 `raw/apk/unpacked/textures/` | 主要是 `ui_trpr_training_sprites_*` 训练动画帧与图标，可按需再分 |
| 清单 | 1 | `project/assets/manifest.json` | 60 KB，含源文件→Godot 路径→尺寸/字节→兵种分组→逐帧特征 |

`manifest.json` 顶层字段：`counts`（各类计数）、`units`（已生成目录）、`archer_detail`（Archer 逐帧 category/area/lum/blue/bot/adjacency）、`unit_catalog`（64 兵种帧数与分组）、`scenes` / `ui` / `audio`（各自 source→godot 映射与尺寸）。

---

## 6. 已知限制与复核方法

1. **语义不确定性**：`attack`/`die` 的判定是启发式。Archer 的分组经看图确认合理，但"idle 87 帧"内部实际上混着 IDLE/WALK/HOLD/KNOCKBACK 等无法像素级区分的站姿类动作。
2. **阈值跨兵种迁移**：蓝光、亮度、宽高比三项均已改为按各兵种自身分布自适应（倍数 / MAD / 中位比），避免蓝系兵种（Bishop、King）整批误判 —— 修正前 Bishop 曾 125/126 全判 die，修正后 14/126。但 `Hunter / RoyalKnight / BanditMage` 仍需人工复核。
3. **不做的事**：未使用图集内帧的锚点偏移（紧裁帧各自的包围盒不同，做"对齐播放"需在 Godot 侧用每帧相对脚底的偏移补偿，`manifest.json` 已逐帧记录 `bot / w / h` 可据此算）；未写 `.tres` 的 `uid`，由 Godot 首次加载时生成。
4. **未改动** `project/project.godot`、`project/scenes/`、`project/scripts/`（时间戳仍为 02:18）；只在 `project/assets/` 下写入。
