#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
图集切分 v2：行列投影找空白分隔带 -> 网格切分 -> 每格内连通域精修。
避免 v1 的膨胀过度合并（一张切出多个立绘）。
"""
import os, json
import numpy as np
from PIL import Image
from scipy import ndimage

TEX = r"F:\sgfd8314\klo_remake\raw\apk\unpacked\textures"
OUT = r"F:\sgfd8314\klo_remake\dlc\_sliced"
BG = (41, 30, 59)
PAD = 0.08
MIN_AREA = 7000
MIN_LONG = 128
GAP_TOL = 2          # 允许 2px 宽的非空列仍视为分隔（抗噪）


def runs(mask1d, want_empty):
    """返回连续区间的 [(start,end)]"""
    out = []
    i = 0
    n = len(mask1d)
    while i < n:
        v = mask1d[i]
        j = i
        while j < n and mask1d[j] == v:
            j += 1
        if (v == 0) == want_empty:
            out.append((i, j))
        i = j
    return out


def split_grid(mask):
    """用行/列投影把图集切成格。返回 [(x0,y0,x1,y1)]"""
    H, W = mask.shape
    colsum = mask.sum(axis=0)          # 每列内容像素数
    rowsum = mask.sum(axis=1)
    # 空白列/行（内容像素 <= GAP_TOL）
    empty_cols = colsum <= GAP_TOL
    empty_rows = rowsum <= GAP_TOL
    xs = runs(empty_cols, True)
    ys = runs(empty_rows, True)
    # 内容段 = 空白段的补
    xsegs = []
    prev = 0
    for a, b in xs:
        if a > prev: xsegs.append((prev, a))
        prev = max(prev, b)
    if prev < W: xsegs.append((prev, W))
    ysegs = []
    prev = 0
    for a, b in ys:
        if a > prev: ysegs.append((prev, a))
        prev = max(prev, b)
    if prev < H: ysegs.append((prev, H))
    # 过窄的内容段（<20px）视为噪声并入相邻
    xsegs = [(a, b) for a, b in xsegs if b - a >= 20]
    ysegs = [(a, b) for a, b in ysegs if b - a >= 20]
    return xsegs, ysegs


def quality_of(rgba, m):
    rgb = rgba[:, :, :3][m].astype(float)
    mx = rgb.max(axis=1); mn = rgb.min(axis=1)
    sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1), 0)
    val = mx / 255.0
    s_med = float(np.median(sat)); v_med = float(np.median(val))
    # 唯一色（抽样）
    step = max(1, len(rgb) // 4000)
    uniq = len(np.unique(rgb.astype(np.uint8)[::step].reshape(-1, 3), axis=0))
    return s_med, v_med, uniq


def slice_atlas(path, outdir, tag):
    im = Image.open(path).convert("RGBA")
    a = np.array(im)
    mask = a[:, :, 3] >= 128
    xsegs, ysegs = split_grid(mask)
    out = []
    for (x0, x1) in xsegs:
        for (y0, y1) in ysegs:
            cell = mask[y0:y1, x0:x1]
            if cell.sum() < MIN_AREA * 0.4:
                continue
            # 格内连通域精修：取最大连通块 + 与其重叠的其他块
            lab, n = ndimage.label(ndimage.binary_dilation(cell, iterations=2))
            if n == 0:
                continue
            sizes = ndimage.sum(cell, lab, range(1, n + 1))
            big = [i + 1 for i, s in enumerate(sizes) if s >= MIN_AREA * 0.25]
            if not big:
                continue
            sel = np.isin(lab, big)
            yy, xx = np.where(sel)
            if len(yy) < MIN_AREA:
                continue
            cy0, cy1 = y0 + yy.min(), y0 + yy.max() + 1
            cx0, cx1 = x0 + xx.min(), x0 + xx.max() + 1
            w, h = cx1 - cx0, cy1 - cy0
            if max(w, h) < MIN_LONG:
                continue
            rgba = a[cy0:cy1, cx0:cx1]
            m = rgba[:, :, 3] >= 128
            if m.sum() < MIN_AREA:
                continue
            s_med, v_med, uniq = quality_of(rgba, m)
            if uniq <= 16 or s_med < 0.06:
                continue
            padx = int(w * PAD); pady = int(h * PAD)
            bx = (max(0, cx0 - padx), max(0, cy0 - pady),
                  min(im.width, cx1 + padx), min(im.height, cy1 + pady))
            crop = im.crop(bx)
            canvas = Image.new("RGB", crop.size, BG)
            canvas.paste(crop, (0, 0), crop)
            name = f"{tag}_{int(w)}x{int(h)}_{int(cx0)}_{int(cy0)}.png"
            canvas.save(os.path.join(outdir, name))
            out.append(dict(file=name, w=int(w), h=int(h), s_med=round(s_med, 3),
                            v_med=round(v_med, 3), uniq=int(uniq),
                            src=os.path.basename(path), area=int(w * h)))
    return out


SLICE_SRC = ["ClassAdvKnight.png", "ClassAdvArcher.png", "ClassAdvMagician.png",
             "ClassAdvWarrior.png", "ClassAdvThief.png"]

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        if f.endswith((".png", ".txt")):
            os.remove(os.path.join(OUT, f))
    recs = []
    for fn in SLICE_SRC:
        p = os.path.join(TEX, fn)
        if not os.path.exists(p):
            print("missing", fn); continue
        tag = "unit_" + fn.replace("ClassAdv", "").replace(".png", "").lower()
        r = slice_atlas(p, OUT, tag)
        recs.extend(r)
        print(f"  {fn}: {len(r)} pieces")
    with open(os.path.join(OUT, "slice_report.json"), "w", encoding="utf-8") as f:
        json.dump(recs, f, ensure_ascii=False, indent=1)
    print("TOTAL", len(recs))
