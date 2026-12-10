#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
阶段 A：KLO 原素材 -> LoRA 训练集
- 只读 raw/swf/images（+ 可选 raw/apk/frames 精选）
- 内容 bbox（alpha 通道）长边 >=128 才收
- dHash 9x8（64bit）汉明 <=5 视为重复，每组留内容面积最大
- 丢掉纯色/纯渐变（32x32 采样唯一色 <=16）
- 裁 bbox + 外扩 8% -> alpha_composite 到 #291E3B -> PNG
- 分类前缀 bg_/unit_/icon_/ui_，写 report.json + 同名 .txt caption
"""
import os, sys, json, hashlib
from collections import defaultdict, Counter
from PIL import Image, ImageDraw

RAW = r"F:\sgfd8314\klo_remake\raw"
SWF = os.path.join(RAW, "swf", "images")
FRAMES = os.path.join(RAW, "apk", "frames")
OUT = r"F:\sgfd8314\klo_remake\dlc\train"
REPORT = os.path.join(OUT, "report.json")
BG = (41, 30, 59)          # #291E3B 深紫底
MIN_LONG = 128
DHASH_HAMMING = 5
MIN_UNIQUE_COLORS = 16
PAD = 0.08

TRIGGER = "kloflat"
STYLE_TAIL = ("flat vector cartoon game art, thick clean shapes, soft inner glow, "
              "violet and gold palette, royal purple and warm gold accents, "
              "no outlines, no texture, dark vignette")

# 人工美术审查结论（logs/review_*.png 逐张看过）：从素材剔除的源文件。
# 三类：含文字（LEVEL UP!/THE KING/PREMIUM CONTENT）、纯特效/高光爆炸、空框纯渐变、橙色单色剪影。
EXCLUDE_SRC = {
    # 含文字（违反"文字由 Godot 渲染、生图不出字"纪律）
    "62116.jpg", "61106.png", "61152.png", "55247.png", "55249.png", "55251.png",
    "55253.png", "55255.png", "55263.png", "55257.png", "55261.png", "55265.png",
    "55269.png", "55277.png", "55243.png", "55295.png",
    "55306.png", "55308.png", "55312.png",   # 553xx 段同款 LEVEL UP! 弹窗（合成图判据补检）
    # 纯特效/爆炸高光（与"无写实高光"冲突）
    "62093.jpg", "62097.jpg", "62101.jpg", "62105.jpg", "62106.jpg", "50884.png",
    "50888.png", "50890.png", "61211.jpg", "50892.png", "50894.png",
    "AbyssKnight\\AbyssKnight_087.png", "AbyssKnight\\AbyssKnight_085.png",
    # 空框 / 纯渐变 / 低信息
    "59603.png", "54374.jpg", "59608.png", "59606.png", "767.png", "638.png",
    "59613.png", "59611.png", "59596.png", "59598.png",
    # 橙色单色剪影（会教模型出"无细节剪影"）
    "unit_archer_172x289_199_735.png", "unit_archer_179x243_606_781.png",
    "unit_archer_237x206_370_414.png", "unit_knight_189x195_1466_828.png",
    "unit_magician_305x239_1236_151.png", "unit_thief_356x394_476_433.png",
    "unit_warrior_146x215_1434_592.png", "unit_warrior_168x266_1016_229.png",
    "unit_warrior_185x284_180_198.png",
}
MAX_PER_SUBJECT = 4      # 同类主体（色相直方图余弦>0.96）最多保留张数，防"龙/骑士"占满


def dhash(im, hw=(9, 8)):
    g = im.convert("L").resize(hw, Image.LANCZOS)
    px = list(g.getdata())
    w = hw[0]
    bits = 0
    n = 0
    for y in range(hw[1]):
        for x in range(hw[0] - 1):
            left = px[y * w + x]
            right = px[y * w + x + 1]
            if left < right:          # 标准 dHash: 左<右 记 1
                bits |= (1 << n)
            n += 1
    return bits


def hamming(a, b):
    return bin(a ^ b).count("1")


def unique_colors(im):
    small = im.convert("RGB").resize((32, 32), Image.LANCZOS)
    return len(set(small.getdata()))


def quality(im, bb, has_alpha):
    """量化图片可用性：不透明占比、合成后亮度/饱和度。用于丢弃暗噪声/灰装饰层。"""
    rgba = im.convert("RGBA")
    a = rgba.getchannel("A")
    tot = rgba.width * rgba.height
    alpha_hist = a.histogram()
    opaque = sum(alpha_hist[128:]) / max(tot, 1)
    # 只在 bbox 内、且 alpha>64 的像素上统计色彩
    sub = rgba.crop(bb)
    hsv = sub.convert("RGB").convert("HSV")
    hp = hsv.getchannel("H").tobytes()
    sp = hsv.getchannel("S").tobytes()
    vp = hsv.getchannel("V").tobytes()
    ap = sub.getchannel("A").tobytes() if has_alpha else None
    S, V = [], []
    for i in range(0, len(vp), 3):
        if ap is not None and ap[i] <= 64:
            continue
        S.append(sp[i]); V.append(vp[i])
    if not V:
        return dict(opaque=opaque, s_med=0.0, v_med=0.0, n=0)
    S.sort(); V.sort()
    return dict(opaque=opaque,
                s_med=S[len(S)//2] / 255.0,
                v_med=V[len(V)//2] / 255.0,
                n=len(V))


def content_bbox(im):
    """返回内容区 (bbox, 是否有 alpha)。无 alpha 则整图。"""
    if im.mode in ("RGBA", "LA") or "transparency" in im.info:
        rgba = im.convert("RGBA")
        bb = rgba.getchannel("A").getbbox()
        if bb is None:
            return None, True
        return bb, True
    return (0, 0, im.width, im.height), False


def ahash16(im, bb):
    """16x16 均值哈希（256bit），比色相直方图更能区分『同一角色的不同帧』。
    KLO 全是紫金调，色相对所有主体都相似，只能靠轮廓/明度布局分簇。"""
    sub = im.convert("L").crop(bb).resize((16, 16), Image.LANCZOS)
    px = list(sub.get_flattened_data() if hasattr(sub, "get_flattened_data")
              else sub.getdata())
    avg = sum(px) / len(px)
    bits = 0
    for i, v in enumerate(px):
        if v > avg:
            bits |= (1 << i)
    return bits


def classify(bb, has_alpha, im):
    """分类只用于 caption 与清单管理，不拆数据集（§3-4：仍训一个 LoRA）。
    判据按『内容形状 + 是否带 alpha』，降低错标。"""
    w = max(bb[2] - bb[0], 1)
    h = max(bb[3] - bb[1], 1)
    ar = w / h
    long_side = max(w, h)
    if has_alpha and min(w, h) >= 100 and ar <= 3.0:
        return "unit"                       # 带 alpha 的主体（含横版怪物）
    if has_alpha and long_side >= 220:
        return "unit"
    if ar >= 1.8:                           # 宽横幅：背景或 UI 条
        return "bg" if min(w, h) >= 300 else "ui"
    if not has_alpha and min(w, h) >= 400:
        return "bg"
    if ar <= 0.88:                          # 竖条
        return "unit"
    if long_side <= 220:
        return "icon"
    return "ui"


def gather(root, tag, sub_prefix=None):
    items = []
    for dp, _, fns in os.walk(root):
        for fn in fns:
            if not fn.lower().endswith((".png", ".jpg", ".jpeg")):
                continue
            p = os.path.join(dp, fn)
            rel = os.path.relpath(p, root)
            try:
                im = Image.open(p)
                im.load()
            except Exception as e:
                print(f"  [skip open] {rel}: {e}")
                continue
            bb, has_alpha = content_bbox(im)
            if bb is None:
                continue
            w = bb[2] - bb[0]; h = bb[3] - bb[1]
            long_side = max(w, h)
            items.append(dict(path=p, rel=rel, src=tag, im=im, bbox=bb,
                              w=w, h=h, long=long_side, has_alpha=has_alpha,
                              area=w * h, prefix=sub_prefix))
    return items


def main():
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        if f.lower().endswith((".png", ".txt")):
            os.remove(os.path.join(OUT, f))

    print("[1/5] scanning swf/images ...")
    all_items = gather(SWF, "swf")
    print(f"      total files with content = {len(all_items)}")

    big = [it for it in all_items if it["long"] >= MIN_LONG]
    print(f"[2/5] content long >= {MIN_LONG}: {len(big)}")

    flat = []
    dropped_flat = 0
    for it in big:
        nuniq = unique_colors(it["im"])
        it["uniq"] = nuniq
        if nuniq <= MIN_UNIQUE_COLORS:
            dropped_flat += 1
            continue
        q = quality(it["im"], it["bbox"], it["has_alpha"])
        it.update(q)
        # 质量门：暗噪声 / 灰度装饰层 / 几乎透明
        if q["n"] < 400:
            dropped_flat += 1; continue
        if it["has_alpha"] and q["opaque"] < 0.03:
            dropped_flat += 1; continue
        if (not it["has_alpha"]) and q["v_med"] < 0.15 and q["s_med"] < 0.20:
            dropped_flat += 1; continue          # 深底低对比暗纹
        if q["s_med"] < 0.06 and q["v_med"] < 0.35:
            dropped_flat += 1; continue          # 近灰且偏暗
        flat.append(it)
    print(f"      drop flat/gradient + dark-noise (uniq<={MIN_UNIQUE_COLORS}): "
          f"removed {len(big)-len(flat)} -> left {len(flat)}")

    print("[3/5] dHash dedup (hamming<=%d) ..." % DHASH_HAMMING)
    for it in flat:
        it["hash"] = dhash(it["im"])
    # 按内容面积降序，贪心聚簇
    flat.sort(key=lambda x: -x["area"])
    kept, clusters = [], []
    for it in flat:
        merged = False
        for k in kept:
            if hamming(it["hash"], k["hash"]) <= DHASH_HAMMING:
                it["dup_of"] = k["rel"]
                k.setdefault("dups", []).append(it["rel"])
                merged = True
                break
        if not merged:
            kept.append(it)
    print(f"      clusters -> kept {len(kept)} (dropped {len(flat)-len(kept)} near-dups)")

    print("[4/5] optional top-up from apk/frames ...")
    topup = []
    MAX_PER_UNIT = 2
    # 每兵种取完整立绘帧：面积降序、滤特效帧、dHash 聚类留代表，最多 MAX_PER_UNIT 帧
    if os.path.isdir(FRAMES) and os.environ.get("KLO_NO_FRAMES") != "1":
        for unit in sorted(os.listdir(FRAMES)):
            ud = os.path.join(FRAMES, unit)
            if not os.path.isdir(ud):
                continue
            cand = []
            for fn in os.listdir(ud):
                if not fn.lower().endswith(".png"):
                    continue
                p = os.path.join(ud, fn)
                try:
                    im = Image.open(p); im.load()
                except Exception:
                    continue
                bb, ha = content_bbox(im)
                if bb is None:
                    continue
                w = bb[2]-bb[0]; h = bb[3]-bb[1]
                if max(w, h) < MIN_LONG or w == 0 or h == 0:
                    continue
                if w * h < 40000:                       # 太小的部件/残影
                    continue
                if (h / w) < 0.6:                       # 极扁：特效/刀刃
                    continue
                q = quality(im, bb, ha)
                if q["n"] < 400 or q["s_med"] < 0.12 or q["v_med"] < 0.12:
                    continue
                if q["opaque"] < 0.08 or q["opaque"] > 0.92:
                    continue                            # 几乎全透或全包
                if q["s_med"] > 0.85 and q["v_med"] > 0.85:
                    continue                            # 纯亮色特效（红/白爆炸）
                cand.append(dict(path=p, rel=os.path.join(unit, fn), src="apkframe",
                                 im=im, bbox=bb, w=w, h=h, long=max(w, h),
                                 has_alpha=ha, area=w * h, uniq=unique_colors(im),
                                 prefix=None, unit=unit, force_cls="unit", **q))
            cand.sort(key=lambda x: -x["area"])
            picked = []
            for c in cand:
                if len(picked) >= MAX_PER_UNIT:
                    break
                hh = dhash(c["im"])
                if any(hamming(hh, k["hash"]) <= DHASH_HAMMING for k in picked):
                    continue
                c["hash"] = hh
                picked.append(c)
            topup.extend(picked)
        # 与已选 swf 去重
        add = []
        for t in topup:
            if any(hamming(t["hash"], k["hash"]) <= DHASH_HAMMING for k in kept + add):
                continue
            add.append(t)
        kept = kept + add
        print(f"      frame units -> candidates {len(topup)} added {len(add)} "
              f"(MAX_PER_UNIT={MAX_PER_UNIT})")
    else:
        print("      skipped (KLO_NO_FRAMES=1 or missing)")

    # --- 合并 APK textures 切出的高清立绘/背景（_sliced，由 slice_atlas.py 产出）---
    SLICED = r"F:\sgfd8314\klo_remake\dlc\_sliced"
    if os.path.isdir(SLICED) and os.environ.get("KLO_NO_SLICED") != "1":
        added = 0
        for fn in sorted(os.listdir(SLICED)):
            if not fn.lower().endswith(".png"):
                continue
            p = os.path.join(SLICED, fn)
            try:
                im = Image.open(p); im.load()
            except Exception:
                continue
            cls = "bg" if fn.startswith("bg_") else "unit"
            if cls == "bg":
                it = dict(path=p, rel=fn, src="apkslice", im=im,
                          bbox=(0, 0, im.width, im.height), w=im.width,
                          h=im.height, long=max(im.size), has_alpha=False,
                          area=im.width * im.height, uniq=unique_colors(im),
                          force_cls="bg", s_med=1.0, v_med=1.0, opaque=1.0)
            else:
                imr = im.convert("RGBA")
                bb = imr.getchannel("A").getbbox()
                if bb is None:
                    continue
                q = quality(imr, bb, True)
                uq = unique_colors(im)
                # 纯橙/纯色剪影（双色块）对风格有害：教模型"无细节剪影"
                if q["s_med"] > 0.72 and uq <= 320:
                    continue
                it = dict(path=p, rel=fn, src="apkslice", im=im, bbox=bb,
                          w=bb[2]-bb[0], h=bb[3]-bb[1],
                          long=max(bb[2]-bb[0], bb[3]-bb[1]), has_alpha=True,
                          area=(bb[2]-bb[0]) * (bb[3]-bb[1]),
                          uniq=uq, force_cls="unit", **q)
            hh = dhash(im)
            if any(hamming(hh, k["hash"]) <= DHASH_HAMMING for k in kept):
                continue
            it["hash"] = hh
            kept.append(it)
            added += 1
        print(f"      apk textures slices -> added {added}")
    else:
        print("      _sliced skipped")

    # --- 人工审查排除清单 ---
    before = len(kept)
    kept = [x for x in kept if x["rel"] not in EXCLUDE_SRC]
    print(f"      review exclusions: -{before - len(kept)} (manual art review)")

    # --- 同类主体占比诊断（不删样本：KLO 单位重复度高属已知特性，
    #     用 rank16 / 步数 / 生成权重<=0.85 控制内容偏置，见 artgen-workflow §9）---
    for it in kept:
        it["cls"] = it.get("force_cls") or classify(it["bbox"], it["has_alpha"], it["im"])
    unit_items = sorted([x for x in kept if x["cls"] == "unit"], key=lambda x: -x["area"])
    clusters = []      # [[ahash, count]]
    AH_TH = 48
    subject_counts = []
    for x in unit_items:
        hh = ahash16(x["im"], x["bbox"])
        for c in clusters:
            if hamming(hh, c[0]) <= AH_TH:
                c[1] += 1
                break
        else:
            clusters.append([hh, 1])
    subject_counts = sorted((c[1] for c in clusters), reverse=True)
    if subject_counts:
        share = subject_counts[0] / max(len(unit_items), 1)
        print(f"      unit subjects: {len(unit_items)} imgs in {len(clusters)} shape-clusters, "
              f"largest cluster {subject_counts[0]} ({share:.0%})")

    print("[5/5] writing dataset ...")
    records = []
    for idx, it in enumerate(kept):
        im = it["im"]
        bb = it["bbox"]
        w = bb[2]-bb[0]; h = bb[3]-bb[1]
        padx = int(w * PAD); pady = int(h * PAD)
        box = (max(0, bb[0]-padx), max(0, bb[1]-pady),
               min(im.width, bb[2]+padx), min(im.height, bb[3]+pady))
        crop = im.crop(box)
        canvas = Image.new("RGB", crop.size, BG)
        canvas.paste(crop.convert("RGBA"), (0, 0), crop.convert("RGBA"))
        cls = it["cls"]
        base = f"{cls}_{idx:04d}"
        out_png = os.path.join(OUT, base + ".png")
        canvas.save(out_png)

        # caption：主体词保持中性（不绑死具体内容），风格词固定 -> 触发词只绑风格（§4）
        if cls == "bg":
            subj = "a wide flat game scenery backdrop, layered violet and gold shapes"
            extra = ("empty stage backdrop, painted flat background, distant architecture, "
                     "no text, wide establishing shot")
        elif cls == "unit":
            subj = "a fantasy character or creature, bold readable silhouette, chunky shapes"
            extra = "full body or half body, centered, three-quarter or front view, no ground"
        elif cls == "icon":
            subj = "a single small game object, simple bold shape, high legibility"
            extra = "centered, clean silhouette, no letters, no frame"
        else:
            subj = "a wide flat decorative game interface element, ornament and panel work"
            extra = ("empty ornate panel, flat shading, symmetrical, nine-slice friendly, "
                     "no letters")
        caption = f"{TRIGGER}, {STYLE_TAIL}, {subj}, {extra}"
        with open(os.path.join(OUT, base + ".txt"), "w", encoding="utf-8") as f:
            f.write(caption)

        records.append(dict(file=base + ".png", src=it["src"], src_path=it["rel"],
                            cls=cls, w=it["w"], h=it["h"], uniq=it.get("uniq"),
                            area=it["area"], s_med=round(it.get("s_med", 0), 3),
                            v_med=round(it.get("v_med", 0), 3),
                            opaque=round(it.get("opaque", 1), 3),
                            dups=it.get("dups", [])))

    stats = Counter(r["cls"] for r in records)
    rep = dict(
        trigger=TRIGGER, background=f"#{BG[0]:02X}{BG[1]:02X}{BG[2]:02X}",
        min_long=MIN_LONG, dhash_hamming=DHASH_HAMMING,
        min_unique_colors=MIN_UNIQUE_COLORS, pad_ratio=PAD,
        scanned_swf=len(all_items), pass_size=len(big),
        pass_flat=len(flat), after_dedup=len(kept),
        final_count=len(records), by_class=dict(stats),
        sources=dict(Counter(r["src"] for r in records)),
        items=records,
    )
    with open(REPORT, "w", encoding="utf-8") as f:
        json.dump(rep, f, ensure_ascii=False, indent=1)
    print(f"\nDONE -> {len(records)} images, classes={dict(stats)}, report={REPORT}")
    for r in records[:5]:
        print("   ", r["file"], r["cls"], f'{r["w"]}x{r["h"]}', r["src"])


if __name__ == "__main__":
    main()
