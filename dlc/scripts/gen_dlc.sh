#!/usr/bin/env bash
# DLC 素材生成：sd.cpp CLI + KLO 风格 LoRA（prompt 内嵌 <lora:名:权重> 才会加载）
set -u
SD="H:/sdcpp/cli2.exe"
LORA_DIR="F:/sgfd8314/klo_remake/dlc/loras/sd"
OUT="F:/sgfd8314/klo_remake/dlc/output"
LOGDIR="F:/sgfd8314/klo_remake/dlc/logs"
mkdir -p "$OUT" "$LOGDIR"

COMMON=(
  --diffusion-model H:/qlh_models/qwen-image-2.1/qwen_image_2.1-Q4_K.gguf
  --vae H:/qlh_models/qwen-image-2.1/vae/qwen_image_2.1_vae_bf16.safetensors
  --llm H:/qlh_models/qwen-image-2.1/Qwen3VL-8B-Instruct-Q4_K_M.gguf
  --lora-model-dir "$LORA_DIR"
  --lora-apply-mode at_runtime
  --offload-to-cpu
  --model-args qwen_image_2_1_prefix_cache_type=q4_0
  --sampling-method euler
  --steps 26
  --cfg-scale 6.0
)

STYLE_UNIT="kloflat, flat vector cartoon game art, thick clean shapes, soft inner glow, violet and gold palette, royal purple and warm gold accents, no outlines, no texture, dark vignette"
NEG_UNIT="photorealistic, 3d render, pixel art, text, letters, numbers, watermark, signature, ui frame, blurry, gradient noise, extra limbs, extra weapons, busy background, harsh black outline, photo, realistic shading"
NEG_BG="photorealistic, 3d, text, letters, signage, ui buttons, characters, people, cluttered detail, noisy texture, watermark, photo, realistic shading"
NEG_UI="text, letters, numbers, watermark, photorealistic, 3d, photograph, character, portrait, noisy texture, photo"

gen() {  # name W H seed weight prompt negative
  local name="$1" W="$2" H="$3" seed="$4" wt="$5" prompt="$6" neg="$7"
  local p="kloflat<lora:klo_v1:$wt>, $prompt"
  echo "=== [$name] ${W}x${H} seed=$seed lora=$wt ==="
  "$SD" "${COMMON[@]}" -W "$W" -H "$H" -s "$seed" \
    -o "$OUT/$name.png" -p "$p" -n "$neg" \
    > "$LOGDIR/gen_$name.log" 2>&1
  local rc=$?
  echo "   exit=$rc  $(ls -la "$OUT/$name.png" 2>/dev/null | awk '{print $5" bytes"}')"
  return $rc
}

# --- 1) 新兵种立绘（1024²，透明 RGBA）---
gen unit_crossbow 1024 1024 1207 0.85 \
"${STYLE_UNIT}, a heavy crossbow knight in deep violet and gold-trimmed plate armor, standing three-quarter view, full body, centered, bold silhouette. This is an RGBA image with transparency. The image has alpha channel and the background is transparent." \
"$NEG_UNIT"

gen unit_shaman 1024 1024 1210 0.80 \
"${STYLE_UNIT}, a violet-robed frost shaman holding a glowing staff, horned mask, standing front view, full body, centered, bold silhouette. This is an RGBA image with transparency. The image has alpha channel and the background is transparent." \
"$NEG_UNIT"

gen unit_engineer 1024 1024 1213 0.80 \
"${STYLE_UNIT}, a gold and orange engineer dwarf with goggles and a wrench, side view, full body, centered, bold silhouette. This is an RGBA image with transparency. The image has alpha channel and the background is transparent." \
"$NEG_UNIT"

# --- 2) 新背景（1024x768，32 整除合法）---
gen bg_harbor 1024 768 1208 0.80 \
"${STYLE_UNIT}, a wide flat vector game background, violet dusk sky, gold banners on stone arches, distant harbor ships, empty stage backdrop, painted flat background, no characters, no text, soft inner glow, dark vignette" \
"$NEG_BG"

gen bg_forge 1024 768 1211 0.80 \
"${STYLE_UNIT}, a wide flat vector game background, underground forge chamber, violet stone walls, warm gold and orange furnace glow, anvil and chains, empty stage backdrop, no characters, no text, dark vignette" \
"$NEG_BG"

# --- 3) 新 UI 边框（1024²，九宫格友好）---
gen ui_panel 1024 1024 1209 0.75 \
"kloflat, flat vector ui frame, ornate gold corner flourishes on a deep violet parchment panel, thin gold inner border, symmetrical, empty center, nine-slice friendly, no letters, no icons, flat shading, no texture" \
"$NEG_UI"

gen ui_frame 1024 1024 1212 0.75 \
"kloflat, flat vector ui border frame, royal purple field with gold filigree edges, empty middle, symmetrical, nine-slice friendly, no letters, no icons, flat shading" \
"$NEG_UI"

# --- 4) LoRA 权重敏感性对照（同 seed 不同权重，验收报告用）---
gen unit_crossbow_w060 1024 1024 1207 0.60 \
"${STYLE_UNIT}, a heavy crossbow knight in deep violet and gold-trimmed plate armor, standing three-quarter view, full body, centered, bold silhouette. This is an RGBA image with transparency. The image has alpha channel and the background is transparent." \
"$NEG_UNIT"

gen unit_crossbow_w095 1024 1024 1207 0.95 \
"${STYLE_UNIT}, a heavy crossbow knight in deep violet and gold-trimmed plate armor, standing three-quarter view, full body, centered, bold silhouette. This is an RGBA image with transparency. The image has alpha channel and the background is transparent." \
"$NEG_UNIT"

echo "=== DONE ==="
ls -la "$OUT"
