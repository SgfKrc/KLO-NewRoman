#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
从 APK textures 里切出高清素材（KLO 立绘群 / 高清背景）：
- ClassAdv*.png 职业进阶图集：alpha 连通域（膨胀合并碎片）-> 单立绘
- Recruitment*.png / KingFight.png：整图直接作为背景样本
不写回原始素材，只输出到 dlc/train（由 build_train.py 汇总前先跑本脚本到 dlc/_sliced）
"""
import os, sys, json
import numpy as np
from PIL import Image
from scipy import ndimage

TEX = r"F:\sgfd8314\klo_remake\raw\apk\unpacked\textures"
OUT = r"F:\sgfd8314\klo_remake\dlc\_sliced"
BG = (41, 30, 59)
PAD = 0.08
MIN_AREA = 9000          # 单立绘最少像素
MIN_LONG = 128

SLICE_SRC = [
    "ClassAdvKnight.png", "ClassAdvArcher.png", "ClassAdvMagician.png",
    "ClassAdvWarrior.png", "ClassAdvThief.png",
]
BG_SRC = ["RecruitmentCity.png", "RecruitmentForest.png",
          "RecruitmentMountain.png", "RecruitmentUrban.png", "KingFight.png"]


def slice_atlas(path, outdir, tag):
    im = Image.open(path).convert("RGBA")
    a = np.array(im)
    mask = a[:, :, 3] >= 128
    # 膨胀合并相邻碎块（部件之间有透明缝）
    merged = ndimage.binary_dilation(mask, iterations=2)
    lab, n = ndimage.label(merged)
    out = []
    for i in range(1, n + 1):
        ys, xs = np.where(lab == i)
        if len(ys) < MIN_AREA * 0.5:
            continue
        y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
        # 用未膨胀的 mask 在该 bbox 内精修
        sub = mask[y0:y1, x0:x1]
        yy, xx = np.where(sub)
        if len(yy) < MIN_AREA:
            continue
        y0 += yy.min(); y1 = y0 + yy.max() - yy.min() + 1
        x0 += xx.min(); x1 = x0 + xx.max() - xx.min() + 1
        w, h = x1 - x0, y1 - y0
        if max(w, h) < MIN_LONG:
            continue
        # 单立绘约束：过大 bbox = 多张合并；覆盖比过低 = 多张+大空隙
        if w > 460 or h > 460:
            continue
        if not (0.35 <= w / max(h, 1) <= 2.8):
            continue
        cover = mask[y0:y1, x0:x1].sum() / max(w * h, 1)
        if cover < 0.34:
            continue
        # 质量：色彩饱和度/亮度
        rgba = a[y0:y1, x0:x1]
        m = rgba[:, :, 3] >= 128
        if m.sum() < MIN_AREA:
            continue
        rgb = rgba[:, :, :3][m].astype(float)
        mx = rgb.max(axis=1); mn = rgb.min(axis=1)
        sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1), 0)
        val = mx / 255.0
        s_med = float(np.median(sat)); v_med = float(np.median(val))
        if n := 0:
            pass
        # 纯色/近灰丢弃
        uniq = len(np.unique(rgb.astype(np.uint8).reshape(-1, 3)[:: max(1, len(rgb) // 5000)], axis=0))
        if uniq <= 16 or s_med < 0.06:
            continue
        # 裁 + pad + 合成
        padx = int(w * PAD); pady = int(h * PAD)
        bx = (max(0, x0 - padx), max(0, y0 - pady),
              min(im.width, x1 + padx), min(im.height, y1 + pady))
        crop = im.crop(bx)
        canvas = Image.new("RGB", crop.size, BG)
        canvas.paste(crop, (0, 0), crop)
        name = f"{tag}_{w}x{h}_{x0}_{y0}.png"
        canvas.save(os.path.join(outdir, name))
        out.append(dict(file=name, w=int(w), h=int(h), s_med=round(float(s_med), 3),
                        v_med=round(float(v_med), 3), uniq=int(uniq),
                        src=os.path.basename(path)))
    return out


def main():
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        if f.endswith((".png", ".txt")):
            os.remove(os.path.join(OUT, f))
    recs = []
    print("== slicing ClassAdv atlases ==")
    for fn in SLICE_SRC:
        p = os.path.join(TEX, fn)
        if not os.path.exists(p):
            print(f"  missing {fn}"); continue
        tag = "unit_" + fn.replace("ClassAdv", "").replace(".png", "").lower()
        r = slice_atlas(p, OUT, tag)
        recs.extend(r)
        print(f"  {fn}: {len(r)} pieces")
    print("== copying hi-res backgrounds ==")
    bgs = []
    for fn in BG_SRC:
        p = os.path.join(TEX, fn)
        if not os.path.exists(p):
            print(f"  missing {fn}"); continue
        im = Image.open(p).convert("RGBA")
        canvas = Image.new("RGB", im.size, BG)
        canvas.paste(im, (0, 0), im)
        name = "bg_" + fn.replace(".png", "") + ".png"
        canvas.save(os.path.join(OUT, name))
        recs.append(dict(file=name, w=int(im.width), h=int(im.height), src=fn, cls="bg"))
        bgs.append(name)
        print(f"  {fn} {im.size} -> {name}")
    with open(os.path.join(OUT, "slice_report.json"), "w", encoding="utf-8") as f:
        json.dump(recs, f, ensure_ascii=False, indent=1)
    print(f"\nTOTAL {len(recs)} pieces -> {OUT}")


if __name__ == "__main__":
    main()
