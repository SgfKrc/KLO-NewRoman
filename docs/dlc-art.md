# KLO 风格 LoRA → DLC 素材生成（dlc-art）

> 执行 2026-12-07。工具全本地：LoRAlab（Qwen-Image 2.1 NF4，系统 Python 3.12 + torch 2.13/cu126）+ sd.cpp CLI（commit 290148d，CUDA0 8187 MiB）。
> 产物：`dlc/train/`、`dlc/loras/klo_v1/`、`dlc/output/`、`dlc/logs/`、`dlc/scripts/`。素材与文档只作数据读取；H 盘只读，写入只在 `dlc/`。

## 1. 结论

管线跑通，三类 DLC 素材都出了可用产物，**9/9 通过客观验收**：色板 ΔE 中位 5.9–12.8（KLO 原素材基线 6.2–7.8）、色相分布余弦 0.995–1.0。
但要说清楚：**"像 KLO"这一半来自 LoRA，另一半来自确定性后处理**（降饱和 + GrabCut 抠图）——原始生成图饱和度 0.64–1.00，KLO 是 0.44–0.52，不后处理过不了阈值。

## 2. 训练集：4844 → 132

| 门 | 规则 | 剩余 |
|---|---|---|
| 内容尺寸 | alpha bbox 长边 ≥128（非文件尺寸） | 236 |
| 质量 | 唯一色≤16；灰装饰层（S<0.06 且 V<0.35）；暗噪声（无 alpha 且 V<0.15,S<0.20）；不透明<3% | 177 |
| 近似去重 | dHash 9×8 汉明≤5，留面积最大 | 118 |
| 补量 | APK frames 高清帧 → 只有 9 帧够格，+4 | 122 |
| 补量 | `textures/ClassAdv*.png` 职业图集 alpha 连通域切片 +58；Recruitment×4+KingFight 高清背景 +5 | 183 |
| 人工审查 | 逐张看 `logs/review_*.png`：剔文字（LEVEL UP!/THE KING/PREMIUM CONTENT）、特效爆炸、空框渐变、橙剪影，-48 | 135 |
| 合成图文字复检 | 对"裁切+紫底合成后"的图跑白碎笔画判据，再抓 3 张 553xx 段 LEVEL UP | **132** |

最终 `bg 20 / unit 78 / ui 28 / icon 6`；来源 `swf 118 / apkslice 61 / apkframe 4`。unit 按轮廓 aHash 聚 65 簇，最大簇仅 5 张（6%），无单一主体垄断。
caption 用「固定风格词 + 中性主体词」，**故意不写具体内容**——触发词只绑风格，否则 DLC 新兵种会被拉回原构图。

**三个文档没写、实测才发现的坑**：
1. **APK frames 不是高清补充**。64 兵种 7376 帧内容 bbox 普遍 134×150，全库仅 9 帧面积 ≥40000px。真高清立绘在 `textures/ClassAdv*.png`（2048×1024，60–70% 透明区，可连通域切）。
2. **文字图必须在合成后检**。整图扫不到（弹窗带大量透明边），按文件编号段猜也漏（552xx 排了，553xx 漏 3 张）。
3. 切图集实测两种失败：膨胀过大把相邻立绘合并、行列投影法全废（图集内部没有整行整列空白）。

## 3. 训练

预缓存（NF4，area 262144 / max_side 1280 / multiple 32）：132 张约 **9 分钟**。
训练 rank16/alpha16 rsLoRA、targets=blocks、lr 3e-4 cosine warmup80、batch1×grad4、512² 面积桶（实测 352×768…576×448）、800 步、seed 42、每 150 步 preview。

**实测 4.06–4.80 s/it，总耗时约 60 分钟**，显存峰值 6.2 GB。产物 84 MB（`QwenImage21_FINAL_LoRA.safetensors`）+ step_150/300/450/600/750 可回退。

> **配置陷阱**：`train_klo.json` 里 `project_name` 非空时，脚本用它拼 `H:/…/Cache_Data/cached_data_qwen_image21_{name}` 与 `H:/…/Outputs/…_{name}`，**完全忽略 `cache_dir`/`output_dir`**；设成 `""` 才用绝对路径。第一次因此直接报 "Cache directory is empty"。

预览曲线（512²，20 步，CFG 5，custom prompt 是"紫甲骑士"）：step150 模糊场景 → step300–450 清晰的紫金城堡剪影 → **step600 变暗、出现重复模板（退化）**。但预览 prompt 要的是骑士却一直出场景，说明内容控制弱；这也预示了后面 w095 的漂移。

## 4. 生成（sd.cpp）

公共参数照 `artgen-workflow.md` §6：Q4_K diffusion + bf16 VAE + Qwen3VL Q4_K，`--offload-to-cpu`、`prefix_cache_type=q4_0`、euler、26 步、CFG 6.0；1024² 立绘/UI、1024×768 背景。**每张约 2.5–3 分钟**。

**LoRA 加载的实证**（这条最容易假成功）：
- 日志 `lora.hpp:1046 → (672/672) LoRA tensors have been applied` 是唯一硬证据；`grep -i lora` 为空即没加载。
- prompt 内嵌 `<lora:klo_v1:0.85>` **确实生效**：严格对照（同 seed、同 prompt，只多这个 tag）md5 不同，视觉从"亮紫荧光骑士"变成"深紫扁平 + 金边重弩骑士"。
- 权重值**也生效**（修复后 0.60/0.85/0.95 三张 md5 互不相同）。但 0.95 会把内容漂移成十字架纹章——印证文档"高于 0.9 会把原图内容当风格搬进来"。

> **我自己的 bug（重要教训）**：第一轮 `gen_dlc.sh` 收了 weight 参数却没把 `<lora:…>` 拼进 prompt，9 张全是"无 LoRA"产物且三张权重图 md5 完全相同。这类"参数收了但没用"必须在日志里查 `tensors have been applied` 才能发现。首轮图留作 `output/baseline_nolora/` 对照。

## 5. 后处理与验收

**后处理（确定性，对应 §8 LUT 兜底）**：① 自适应降饱和把 S 中位拉回 0.47–0.49；② 立绘用 OpenCV GrabCut 抠透明底（色差法在深紫背景上失效，GrabCut 前景 28–46%）。**顺序必须是先抠图后调色**，反过来背景与主体色差被压掉，抠图会失败（实测 fg 掉到 0–3%）。

验收口径**按原素材重标定**（文档的原始阈值在原素材上就过不了）：
- 文档"前 4 主色 ΔE ≤8"：KLO 原素材实测 p50=11.3、p90=27.4 → 阈值改按类别 p90/p95 设。
- 文档"明度 0.25–0.45"：KLO bg 实测中位 0.45、p90 0.71（昼景）→ 按类分区间。
- 单一参考直方图对 bg 无效（KLO 背景多风格）→ 改**按类建参考 + 最近邻余弦**。
- **基线自洽性检查**：KLO 原素材 132 张按此口径 **119/132 = 90.2% 通过**，再拿同一口径验生成图。

**生成结果（`output/final/`，9 张全 PASS）**：

| 文件 | 类别 | ΔE中位 | 加权ΔE | top4 | 色相cos |
|---|---|---|---|---|---|
| bg_forge | 背景 | 8.9 | 9.1 | 11.8 | 0.999 |
| bg_harbor | 背景 | 8.4 | 7.1 | 12.4 | 0.995 |
| ui_panel | UI | 12.8 | 5.6 | 27.2 | 0.996 |
| ui_frame | UI | 6.1 | 7.2 | 15.1 | 0.998 |
| unit_crossbow (0.85) | 立绘 | 6.2 | 3.4 | 10.8 | 0.998 |
| unit_crossbow_w060 | 立绘 | 9.3 | 4.6 | 10.9 | 0.999 |
| unit_crossbow_w095 | 立绘 | 5.9 | 2.8 | 10.4 | 1.000 |
| unit_engineer | 立绘 | 10.1 | 5.0 | 18.5 | 0.995 |
| unit_shaman | 立绘 | 7.8 | 4.7 | 12.3 | 0.999 |

**指标可信度分级（诚实）**：dE 与 hue_cos 有判别力；**V/S 两项判别力弱**——RGBA 立绘在验收时被合到统一紫底，V 中位恒为 0.231，且 S 是被后处理"拉"到目标的，达标是必然而非质量证据。

## 6. 产物清单

- `dlc/train/` 132 张 + 同名 caption + `report.json`（含去重/分类/质量记录）
- `dlc/loras/klo_v1/` FINAL + 5 个检查点 + 4 张 preview + `metrics.jsonl`
- `dlc/loras/sd/` 部署副本（sd.cpp `--lora-model-dir` 用）
- `dlc/output/raw/` 9 张原始生成图；`output/final/` 后处理成品（立绘 RGBA）；`output/baseline_nolora/` 无 LoRA 对照
- `dlc/logs/` 训练/预缓存/生成日志、`acceptance.json`、`finalize.json`、审查拼图
- `dlc/scripts/` build_train / slice_atlas / probe_* / gen_dlc / accept / finalize / postprocess_*（可复现）

## 7. 风险

**许可（最高优先）**：KLO 素材是 Kurechii 商业资源，训练自用尚可，**DLC 对外发布或商用有实质侵权风险**；Qwen-Image 2.1 是 **Qwen Research License（非商用）**。Steam 自 2024 要求披露 AI 内容并承诺未侵权，用商业游戏素材训 LoRA 大概率不被接受。要发布必须换自绘/授权素材重训。

**风格漂移**：① 权重 >0.9 会把内容搬成纹章（实测 w095 变十字架）；② 预览从 step600 起退化，建议发布用 step_450–600 而非 FINAL；③ 立绘类"内容控制"偏弱（预览要骑士出场景），真正要姿势/轮廓时仍需 img2img（`-i/--strength`，sd.cpp 支持）。

**验收指标本身的局限**：S/V 对合成紫底图判别力弱（见 §5）；色板 ΔE 对"深紫底 + 大色块"这类结构宽容度偏高，会放过"色对但形体糊"的图——人工盲评仍不可省，本次只抽了 9 张全看。

**未做**：① 每类 20 张以上的盲评（§7 要求），本次样本 9 张；② 回归集 12 prompt × seed 1207–1218；③ 九宫格 margin 标定（`ui_panel` 可做 NinePatchRect，`ui_frame` 是环形构图，不适用九宫格）；④ 文字仍必须由 Godot `Label` 渲染，生图不出字。
