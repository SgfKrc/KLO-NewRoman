# KLO 素材 → LoRA → Qwen-Image 2.1 生成 DLC 素材：可执行工作流

> 调研日期 2026-12-07。只调研与写方案，**未跑训练/生成**，未改动 H 盘任何文件（`F:\tmp\` 下的盘点脚本是新增的）。
> 实测对象：`F:\sgfd8314\godot_game\extracted\ffdec\`（4844 图 / 46.4 MB）、`H:\sdcpp`（sd.cpp + cli2.exe，commit 290148d）、`H:\LoRAlab`（Qwen-Image 2.1 训练日志）、`H:\qlh_models\qwen-image-2.1{,-nf4}`。
> 机器：RTX 4060 Laptop **8188 MiB** / i9-13900H 20 线程 / 34 GB RAM。

## 0. 结论先行

1. **管线成立，但要改一个前提**：真正能进训练集的只有 **约 173 张视觉唯一的大图**（内容长边 ≥128px）；其余 4600+ 张是 100×100 级小图标/UI 零件，内容区常只有 40×70 px，放大 5 倍进 512² 只会学糊。
2. **一个风格 LoRA 就够，不要分成三个**。KLO 的辨识度是「紫罗兰大色块 + 金/橙点缀 + 扁平无描边矢量」，单位/背景/UI 共享这套色板与花边语言；拆三个 LoRA 反而各自漂移。用**触发词 + 主体词**区分内容，用同一 LoRA 保风格统一（这正是 DLC 扩展要的）。
3. **生成端走 sd.cpp CLI**（不是 ComfyUI，本机没装）。LoRA 必须写在 prompt 的 `<lora:名:权重>` 里——用户自己的测试图 `lora-test-A…E.png` 五张 **md5 完全相同**，只有带 tag 的 `F-tagged` 变了，这是「不加 tag 等于没加载」的铁证。
4. **三处冲突先说**（§9–§10）：Qwen-Image 2.1 是 **Qwen Research License 非商用**（不是 Apache 2.0）；`scripts/` 是 129 个 .as 含 538 个类（不是 537 个脚本文件）；FFDec 导出的 PNG 透明区 RGB 是垃圾色，**不做 alpha 合成直接看会误判素材损坏**。

## 1. 与既有美术决策的对齐

从 `形态与美术成本决策矩阵.md`、`零手绘约束下的美术可行性与形态选择.md`、`程序化美术能力评估.md`、`可行性判定与路线.md` 提炼的既定结论，本方案全部继承：

- **路线**：AI 补静态（80–85%）+ 程序化环境/特效（70–90%）+ 骨骼部件动画；**不做逐帧**。DLC 新素材属于「静态资产」，正是 AI 该补的那块 ✓
- **一致性纪律**（零手绘 §3）：锁 checkpoint/VAE/采样器/negative → 双参考 → ControlNet → img2img → **最后才 LoRA**。本方案把 LoRA 放在「风格锚定」位置，不是万能药：LoRA 管配色与形体语言，具体姿势/轮廓仍靠 img2img 与后处理收边。
- **禁止让生图出文字**（`qwen-image-2.1/NOTICE.md` 实测 "OPEN 24 HOURS"→"26 HOURS"）：新 UI 的**文字一律 Godot 渲染**，生图只出边框/羊皮纸/纹章。
- **确定性后处理**：大图生成 → 整数倍对齐 → Nearest 降采样 → **固定项目调色板 LUT**（KLO 用 §2 的 12 色族），每张图不许自带新色板。
- `bgm.md` 的纪律照搬：**验收靠客观指标，不靠"我觉得像"**。
- **既有 CG 约定**（《第三章设计》§5、《间章设计》§8）：设计文档里列「CG 清单 + 提示词要点 + 入库尺寸」（前者 480×270），qwen 生成后按尺寸入库。本方案沿用这条，只在其前加一层「LoRA 定风格」，清单格式不动。

## 2. 素材盘点（实测）

| 项 | 实测 |
|---|---|
| 总量 | 4844 张 / 46.4 MB；PNG 4756、JPG 88 |
| 带 alpha | 4741 张（98%），其中 4547 张 >50% 全透明 |
| 尺寸主峰 | 100×100 **2863**、125×125 674、125×100 398、150×125 180 |
| **内容**长边（按 alpha bbox） | <48: 382；48–96: **3806**；96–128: 420；128–200: 160；200–320: 40；320–512: 6；≥512: 30 |
| 视觉唯一（dHash≤5 近似去重） | 全量 4844 → **约 2158 张**（690 组近似重复，可省约 2686）；候选 236 → **173** |
| 完全重复 | 153 组 / 303 个多余文件 |
| 背景/整屏类（无 alpha 且短边≥400） | **22 张**（700×480、700×453、700×420、960×682、680×462） |
| 其它目录 | sounds 23、fonts 5、texts 386、scripts 129 文件/538 类 |

**KLO 色板（k-means，只统计不透明像素，236 张候选）**：

| 角色 | HEX | 占比（236 张全部像素采样） |
|---|---|---|
| 深紫底 | `#291E3B` | 5%（背景类里占 19%） |
| 中紫（主色） | `#694693` `#4F3773` `#8B74A5` | 32% |
| 灰紫过渡 | `#B2A7C7` `#7F6570` | 12% |
| 金/橙点缀 | `#E1A557` `#D5531C` | 7% |
| 米白/羊皮 | `#F5F3F5` `#DACCCE` | 12% |
| 黑（阴影/描边） | `#000000` | 9% |
| 青蓝高光 | `#3DAAEE` | 2% |
| 暗部中间色 | `#3C373A` `#565252` `#131014` | 15% |

这套色板（12 个色族 / 15 个 HEX）就是后处理 LUT 与验收基准。KLO 的视觉语言：大色块、无硬描边（同色系深色代替）、柔和内发光、明显暗角、Q 版夸张比例、**不要写实材质与高光反射**。

## 3. 阶段 A：筛选与清洗

目标：`F:\sgfd8314\godot_game\assets\gen\klo_dataset\`，**每条 = 裁切内容 bbox + 外扩 8% + 合成到 `#291E3B` 底 + PNG，同名 .txt**。

筛选规则（按优先级）：

1. **丢掉内容长边 <128 的（4608 张）**——它们在 512² 训练面积下只是插值模糊。
2. **丢掉近似重复**：dHash 汉明距离 ≤5 视为同帧，每组只留内容面积最大的一张（236→173）。
3. **丢掉 UI 纯色块/纯渐变**（如 `54374.jpg` 紫色 vignette，32×32 采样唯一色 ≤16，仅 21 张）。
4. **分开存放**（图集命名前缀，便于打标与配额管理）：`bg_*`（22 张背景/整屏）、`unit_*`（立绘/单位，内容高>宽×1.3 的长条 + 方形头像）、`icon_*`、`ui_*`。注意**分开只是管理手段**：训练时仍合在同一 `klo_dataset` 目录训**一个** LoRA（§0-2 的理由），不要建三个 dataset。
5. **可选补量**：从 96–128 里挑视觉唯一、非纯色的 ~40 张放大补到 200 张；**不要**把 100×100 图标拼成网格喂训练（会引入网格伪影）。
6. 生成清单与 stats 写进 `klo_dataset/report.json`（张数/尺寸/去重记录），便于 DLC 二次扩充时复现。
7. 数据集/输出目录放进 `assets/gen/` 会触发 Godot 导入，**放一个空 `.gdignore`** 让编辑器跳过；要进游戏的再拷到 `assets/` 正式目录。

脚本（只读素材、写 F 盘）：裁切 bbox → `Image.new("RGB", size, (41,30,59))` → `alpha_composite` → `save(png)`；判重用 §2 的 9×8 dHash。**注意**：不要直接拿 FFDec 原图训练——透明区的垃圾 RGB 会在合成时被 `alpha_composite` 正确丢弃，但直接 resize 原图会把噪声混进 latent。

## 4. 阶段 B：打标（caption）

**结论：KLO 不要用 Qwen3-VL 全自动散文打标，用「模板 + 主体词」半自动。** 理由：LoRAlab 实测的自动 caption 是 150 词英文散文（含背景、光照、配色、构图），对风格 LoRA 是灾难——模型会把「骑士列队 + 晴天 + 城堡」这些内容绑进触发词，DLC 出新兵种时全被拉回原图构图。

做法：按 §3 的分类给模板，主体词手填（173 张，1–2 小时可完成）：

```
kloflat, flat vector cartoon game art, thick clean shapes, soft inner glow, violet and gold palette,
{subject}, {view}, {framing}, no outlines, no texture, dark vignette
```

- `{subject}`：`a royal knight in silver plate with gold trim` / `a violet dragon with gold horns` / `a village blacksmith holding a hammer`
- `{view}`：`three-quarter view` / `side view` / `top-down view`（KLO 立绘多为 3/4 或正面）
- `{framing}`：`full body, centered` / `half body portrait` / `wide establishing shot`
- 背景类追加 `empty stage backdrop, painted flat background, no characters, no text`
- UI 类追加 `empty ornate panel, nine-slice friendly, no letters`
- **触发词 `kloflat` 放最前**，Style 词（flat vector / 无描边 / 紫金）固定不变，只换主体——这样触发词只绑定"风格"，不绑定内容。

给自动打标留位置：只在"认不出画的是什么"时用 Qwen3-VL 出草稿，再**手删背景/光照/构图句**，只留主体名词。成本：9.2 s/张（211 张 ≈ 32 分钟、占 5.5 GB 显存），173 张约 27 分钟。

## 5. 阶段 C：LoRA 训练

**环境已就绪**：系统 Python 3.12 里 torch 2.13+cu126（CUDA 可用）、diffusers 0.42.1、transformers 5.17.0；LoRAlab 的 Qwen-Image 2.1 训练脚本支持环境变量指定配置，**不必改 H 盘文件、不必开 GUI**：

```
cd /h/LoRAlab/AcademiaSD_LoRAlab-TrainerStudio-main
# 1) 预缓存（读 settings/pre_cache_settings_qwenimage21.json，可被 env 覆盖）
LORALAB_PRECACHE_CONFIG=F:/sgfd8314/godot_game/assets/gen/cfg/precache_klo.json python scripts/1_pre_cache_qwen_image21.py
# 2) 训练（可续训；output_dir 指向 F 盘，不污染 H 盘 Outputs）
LORALAB_TRAIN_CONFIG=F:/sgfd8314/godot_game/assets/gen/cfg/train_klo.json python scripts/2_train_lora_qwen_image21.py
```

`precache_klo.json`（其余字段照抄 H 盘现有配置）：

```json
{ "model_id": "H:/qlh_models/qwen-image-2.1-nf4",
  "dataset_path": "F:/sgfd8314/godot_game/assets/gen/klo_dataset",
  "cache_dir": "F:/sgfd8314/godot_game/assets/gen/.cache_klo",
  "target_area": 262144, "max_side": 1280, "multiple": 32,
  "text_encoder": "NF4", "trigger_word": "kloflat", "lora_type": "normal" }
```

`train_klo.json`：

```json
{ "model_id": "H:/qlh_models/qwen-image-2.1-nf4",
  "cache_dir": "F:/sgfd8314/godot_game/assets/gen/.cache_klo",
  "output_dir": "F:/sgfd8314/godot_game/assets/gen/lora/klo_v1",
  "total_steps": 900, "batch_size": 1, "grad_accum_steps": 4,
  "lr": 0.0003, "min_lr_ratio": 0.1, "warmup_steps": 100, "lr_scheduler": "cosine",
  "lora_rank": 16, "lora_alpha": 16, "use_rslora": true, "lora_targets": "blocks",
  "save_every": 150, "seed": 42, "timestep_sampling": "shift",
  "preview_every": 150, "preview_steps": 20, "preview_cfg": 5.0, "preview_size": 512,
  "trigger_word": "kloflat" }
```

选型依据（**全部来自本机实测，不是论文数字**）：

- 用户 v3 跑过 211 张 / 800 步 / rank 32 + rsLoRA / lr 4e-4 / 512² 面积桶（实际 bucket 672×384 等 11 个）/ batch1×grad4，**4.4 s/it，800 步 58 分钟**，transformer NF4 加载 5.9 s / 3.9 GB。
- 官方给 Qwen-Image 2.1 的验证配方是 rank 8 / lr 4e-4 / **500 步**（RTX 5080 约 9 分钟）；KLO 只有 173 张，rank 32 容易把内容记死，故降到 **rank 16、lr 3e-4**。
- **900 步 ≈ 5 个 epoch**（173×5≈865），在 4060 上约 **55–65 分钟**（rank 16 略快于 4.4 s/it）。先跑 500 步出 3 张 preview 判断是否过拟合，再续到 900；**不建议超过 1200 步**（小数据集上 1200 步后开始把每张图的内容背下来）。
- 保持 `512²` 训练：8 GB 卡 768² 已到 ~8.4 GB，1024² 训练峰值 7.6–8.4 GB、贴着上限（后台占一点就 OOM），不划算；且 KLO 素材本身没有 1024² 级细节可学。
- 显存前提：预缓存文本编码器用 **NF4**（6 GB+）；训练时别开浏览器/游戏。

**产物**：`assets/gen/lora/klo_v1/QwenImage21_FINAL_LoRA.safetensors`（rank16 约 **84 MB**；rank32 实测 167 MB），step_150/300/450/600/750/900 各一份可回退。

## 6. 阶段 D：生成

把 LoRA 放到**工作区**（不写 H 盘；`--lora-model-dir` 下放文件，prompt 只写不带扩展名的名字）：

```bash
mkdir -p "F:/sgfd8314/godot_game/assets/gen/lora/sd"
cp "F:/sgfd8314/godot_game/assets/gen/lora/klo_v1/QwenImage21_FINAL_LoRA.safetensors" \
   "F:/sgfd8314/godot_game/assets/gen/lora/sd/klo_v1.safetensors"
```

公共参数（8 GB 显存必备，来自 `qwen-image-2.1/NOTICE.md` 实测）：

```bash
SD="H:/sdcpp/cli2.exe"
COMMON='--diffusion-model H:/qlh_models/qwen-image-2.1/qwen_image_2.1-Q4_K.gguf \
 --vae H:/qlh_models/qwen-image-2.1/vae/qwen_image_2.1_vae_bf16.safetensors \
 --llm H:/qlh_models/qwen-image-2.1/Qwen3VL-8B-Instruct-Q4_K_M.gguf \
 --lora-model-dir F:/sgfd8314/godot_game/assets/gen/lora/sd --lora-apply-mode at_runtime \
 --offload-to-cpu --model-args qwen_image_2_1_prefix_cache_type=q4_0 \
 --sampling-method euler --steps 26 --cfg-scale 6.0'
```

> 权重共 9.3 GB > 8 GB 显存，`--offload-to-cpu` 是硬要求（权重留 RAM 按需搬）；`prefix_cache_type=q4_0` 把默认 4 GiB 的缓存压到 0.56 GiB。非 turbo 权重 **步数必须 ≥20**（实测 8 步几乎全黑）；尺寸**必须能被 32 整除**。

**场景 1：新兵种立绘（透明 RGBA，1024²，约 2 分钟）**

```bash
$SD $COMMON -W 1024 -H 1024 -s 1207 -o "F:/sgfd8314/godot_game/assets/gen/out/unit_crossbow_01.png" \
 -p "kloflat<lora:klo_v1:0.85>, flat vector cartoon game art, thick clean shapes, soft inner glow, violet and gold palette, a heavy crossbow knight in deep violet and gold-trimmed plate armor, standing three-quarter view, full body, centered, bold silhouette, no outlines, no texture. This is an RGBA image with transparency. The image has alpha channel and the background is transparent." \
 -n "photorealistic, 3d render, pixel art, text, letters, watermark, signature, ui frame, blurry, gradient noise, extra limbs, extra weapons, busy background, harsh black outline"
```

**场景 2：新背景（4:3，1024×768，约 2 分钟；移植版若 16:9 改 1024×576）**

```bash
$SD $COMMON -W 1024 -H 768 -s 1208 -o "F:/sgfd8314/godot_game/assets/gen/out/bg_harbor.png" \
 -p "kloflat<lora:klo_v1:0.8>, flat vector cartoon game background, violet dusk sky, gold banners on stone arches, distant harbor ships, empty stage backdrop, painted flat background, no characters, no text, dark vignette, soft inner glow" \
 -n "photorealistic, 3d, text, letters, signage, ui buttons, characters, people, cluttered detail, noisy texture"
```

**场景 3：新 UI 边框（九宫格友好，1024² 或 512²）**

```bash
$SD $COMMON -W 1024 -H 1024 -s 1209 -o "F:/sgfd8314/godot_game/assets/gen/out/ui_panel_01.png" \
 -p "kloflat<lora:klo_v1:0.75>, flat vector ui frame, ornate gold corner flourishes on a deep violet parchment panel, thin gold inner border, symmetrical, empty center, nine-slice friendly, no letters, no icons, flat shading" \
 -n "text, letters, numbers, watermark, photorealistic, 3d, photograph, character, portrait, noisy texture"
```

调用要点（都是实测踩过的）：

1. **LoRA 只能靠 prompt 内嵌 tag**：prompt 里只写 `klo_v1` 而不带 `<lora:klo_v1:0.85>`，LoRA **不会加载**（A–E 五张同 md5 就是"以为加载了其实没有"）；tag 里的名字不带路径、不带扩展名。
2. 权重扫描 **0.6/0.75/0.85**：低于 0.6 学不到色板，高于 0.9 会把原图内容当风格搬进来（KLO 单位重复度高，很容易）。
3. 透明通道**由 prompt 决定**，官方推荐句式必须原样带上；同一 prompt 多出 3–4 个 seed 挑一张 alpha 干净的（官方说明 alpha 由模型判断，不保证一次成型）。
4. **想走服务/批量**：`H:\sdcpp\sd-server.exe --model-dir H:/sdcpp` 后用 `POST /sdapi/v1/txt2img`，请求体里 `"lora":[{"path":"klo_v1.safetensors","multiplier":0.85}]`（**服务端不支持 prompt 内嵌 tag**，必须走结构化字段）；`/sdcpp/v1/img_gen` 是原生异步接口，注意轮询 job。sd.cpp 默认把参数写进 PNG metadata，混批靠它回溯。

## 7. 阶段 E：一致性验收

**三层，客观优先，人工只收尾**（每类至少 20 张才下结论）：

1. **色板命中**（最硬）：生成图 k-means 取前 6 主色，对 KLO 12 色族色板做 CIE76 ΔE；要求**中位 ΔE ≤ 12、前 4 主色最近色 ΔE ≤ 8、12 个色族命中 ≥6 个**。不达标先调 LoRA 权重/CFG，不要靠手修。
2. **色相分布**：RGB→HSV 取色相 30 bin 直方图（只用 S>0.15、V>0.1 像素），与 KLO 参考直方图算余弦相似度，**≥0.75**；同时报中位明度（目标 0.25–0.45，KLO 偏暗）与中位饱和度（0.35–0.60）。
3. **结构/人工**：无描边（边缘梯度中位低于阈值）、暗角存在、无非矢量材质（高光反射/景深）；每类抽 20 张盲评"像不像 KLO"≥70%。

**回归集**（DLC 每个版本都要跑）：固定 12 条 prompt × 固定 seed `1207–1218`，存 `assets/gen/lora/klo_v1/regress/`，记录每张的色板/直方图指标；换 LoRA 版本或换模型时对比漂移，**色板指标退化超过 20% 就不发布**。

## 8. 阶段 F：DLC 扩展怎么复用

- **LoRA 冻结**：`klo_v1.safetensors` 打版本号存档，新兵种只换 `{subject}` / `{view}`，其余模板字段（触发词、风格词、negative、seed 区间）冻结。
- **模板库**：`assets/gen/prompts/{unit,background,ui}.txt` 每条一行，生成脚本读模板拼 prompt，避免人手自由发挥导致漂移。
- **导出规约**：生成 1024 → Lanczos 降到目标尺寸（立绘 512、图标 256、背景 1280×720/1024×768）→ **统一量化到 KLO 色族 LUT** → 去 AA/描边收边 → 存 RGBA PNG。注意：1024×576 / 1024×768 是合法**生成**尺寸（32 整除）；1280×720 只是**导出**目标（720 不能被 32 整除）。量化脚本用 Python+Pillow（本机 PIL 12.2 已装），与 `程序化美术能力评估.md` 的「高分辨率出图 → 降采样 → 调色板量化」完全一致。
- **Godot 侧**：RGBA PNG；尺寸用 2 的幂（256/512/1024）便于 `AtlasTexture` 与压缩；导入给 `filter_nearest` 还是 `linear` 与全项目一致（当前 `project.godot` 是 `default_texture_filter=0` 即 Nearest，**KLO 素材是矢量位图，Nearest 放大在 4:3 拉伸下会锯齿，建议这批资产单独用 linear**）；九宫格 UI 用 `NinePatchRect`，把生成的边框做成 `ui_*_9p.png` 并把 margin 写进资源。**文字永远由 Label 渲染**，不要把字烤进图。

## 9. 风险与注意

**版权（最重要）**

- KLO 素材（Kurechii）是商业游戏资源：训练/自用/学习可以，**公开发布或商用移植版有实质侵权风险**；DLC 若对外发布，需换自绘/授权素材重训。
- **Qwen-Image 2.1 是 Qwen Research License（非商用）**，LoRAlab README 与 `qwen-image-2.1/NOTICE.md` 都这么写。用户文档 `零手绘约束下的美术可行性与形态选择.md` §3 写的「Qwen-Image 官方开源版 Apache 2.0 可商用」只对**初代 Qwen-Image** 成立，2.1 不成立。若将来商用，要么换回 Apache 2.0 的初代 Qwen-Image，要么重评估许可。
- Steam 自 2024 要求披露 AI 生成内容并承诺未侵权——用商业游戏素材训 LoRA 属大概率不被接受的一类。

**风格漂移**

- 173 张 + 内容高度重复（骑士/龙/图标）→ 模型容易把内容当风格。对策：主体词多样、rank≤16、步数≤1200、权重≤0.85。
- 色板会越生成越亮/越灰：每批跑 §7 指标，LUT 后处理兜底（能救色彩，救不了形体）。

**硬件与时间**

- 训练：173 张 / 900 步 ≈ **1 小时**（4060 8 GB，512²，rank 16）；预缓存约 10 分钟；打标手写 1–2 小时。首版从素材清洗到出第一张可用图，**一个人 1 天**是现实估计。
- 生成：1024² / 26 步 ≈ **2 分钟/张**（NOTICE 实测 25 步 124 s）；512² ≈ 30 s。一批 10 张兵种立绘约 20–30 分钟（含重生成）。
- 8 GB 天花板：训练只能 512²；生成 1024² 实测可行，1280² 未实测（面积是 1024² 的 1.56 倍，VAE 解码与 latent 带宽都上一个台阶），不建议在 8 GB 卡上试。

**Godot 2D 管线适配**

- 尺寸必须 32 整除（模型硬要求），不是 2 的幂；进图集前再说到最近 2 的幂/网格。
- alpha：立绘/图标带透明，背景类不要透明；两者分开输出目录。
- 图集：Godot 4 无自动打包，用 `AtlasTexture` 手拼或外部工具；KLO 原素材是单图（100×100），移植版沿用单图最省事。

## 10. 文档/工具与实物不符（诚实清单）

| 说法 | 实物 |
|---|---|
| 「scripts 537 个混淆 AS3 类」 | `scripts/` 是 **129 个 .as 文件**，共 **538 个 class**（FFDec 按类名合并导出） |
| 「有 ComfyUI workflow 可选」 | 本机 **无 ComfyUI**；只有 sd.cpp CLI + `sd-server.exe` + LoRAlab(diffusers)。API 两种接口都可用 |
| 「Qwen-Image 官方开源版 Apache 2.0 可商用」 | 初代才是 Apache 2.0；**2.1 是 Qwen Research License 非商用** |
| 「4844 张可训 LoRA」 | 可训练大图 **约 173 张**；其余是小图标，进训练只会学糊 |
| 素材"损坏/彩色噪点" | FFDec PNG 透明区 RGB 是垃圾色，`alpha_composite` 到纯色底即正常；**评估前必须合成** |
| sd.cpp 用 CPU 跑图（`gen4.log` 497 s/张） | 该日志是 CPU 后端；现在 `--list-devices` 已能识别 CUDA0（ggml-cuda.dll 已就位），带 `--offload-to-cpu` 的 8 GB 配方实测 1024² 约 2 分钟 |

**替代方案（若训练或生成环境坏掉）**：① sd.cpp + 现成 LoRA 走 img2img：以 KLO 素材为 `-i`、`--strength 0.55–0.7` 保风格，不训 KLO LoRA，代价是每张靠人挑；② 完全程序化（`程序化美术能力评估.md` 的路）：UI 边框/羊皮纸/纹章用 Godot `_draw()` + shader 生成，只有立绘用 AI。两条都能在「LoRA 训不出来」时保底。
