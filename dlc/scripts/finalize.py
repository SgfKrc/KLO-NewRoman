#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
最终产物：raw/*.png -> final/*.png
立绘：GrabCut 抠透明底（raw 上抠，背景深紫时色差法失效）-> 再降饱和（只动 RGB）
背景/UI：整图降饱和
顺序很关键：先抠图后调色（调色会缩小主体与背景色差，导致抠图失败）
"""
import os, sys, glob, json
import numpy as np
import cv2
from PIL import Image

RAW = r"F:\sgfd8314\klo_remake\dlc\output\raw"
FIN = r"F:\sgfd8314\klo_remake\dlc\output\final"
LOG = r"F:\sgfd8314\klo_remake\dlc\logs\finalize.json"
TARGET_S = {"unit": 0.49, "bg": 0.47, "ui": 0.48}


def med_sv(rgb_arr):
    a = rgb_arr.astype(np.float64) / 255.0
    mx = a.max(axis=2); mn = a.min(axis=2)
    s = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-9), 0)
    m = mx > 0.02
    return (float(np.median(s[m])), float(np.median(mx[m]))) if m.sum() else (0.0, 0.0)


def desat(rgb_arr, target):
    s_med, _ = med_sv(rgb_arr)
    fs = target / s_med if s_med > 0.02 else 1.0
    fs = float(np.clip(fs, 0.35, 1.0))
    hsv = cv2.cvtColor(rgb_arr, cv2.COLOR_BGR2HSV).astype(np.float64)
    hsv[..., 1] = np.clip(hsv[..., 1] * fs, 0, 255)
    out = cv2.cvtColor(hsv.astype(np.uint8), cv2.COLOR_HSV2BGR)
    return out, fs, s_med


def grabcut(path, inset=0.04, iters=6):
    im = cv2.imread(path, cv2.IMREAD_COLOR)
    h, w = im.shape[:2]
    mask = np.zeros((h, w), np.uint8)
    rect = (int(w * inset), int(h * inset), w - 2 * int(w * inset), h - 2 * int(h * inset))
    bgd, fgd = np.zeros((1, 65), np.float64), np.zeros((1, 65), np.float64)
    cv2.grabCut(im, mask, rect, bgd, fgd, iters, cv2.GC_INIT_WITH_RECT)
    fg = np.isin(mask, [cv2.GC_FGD, cv2.GC_PR_FGD]).astype(np.uint8)
    k = np.ones((5, 5), np.uint8)
    fg = cv2.morphologyEx(fg, cv2.MORPH_CLOSE, k, iterations=2)
    n, lab, stats, _ = cv2.connectedComponentsWithStats(fg, 8)
    if n > 1:
        idx = 1 + int(np.argmax(stats[1:, cv2.CC_STAT_AREA]))
        fg = (lab == idx).astype(np.uint8)
    alpha = cv2.GaussianBlur(fg * 255, (5, 5), 0)
    return im, alpha, float(fg.mean())


def main():
    os.makedirs(FIN, exist_ok=True)
    recs = []
    for f in sorted(glob.glob(os.path.join(RAW, "*.png"))):
        name = os.path.basename(f)
        cls = name.split("_")[0]
        ts = TARGET_S.get(cls, 0.49)
        if name.startswith("unit_"):
            bgr, alpha, frac = grabcut(f)
            bgr2, fs, s0 = desat(bgr, ts)
            out = np.dstack([bgr2, alpha])
            cv2.imwrite(os.path.join(FIN, name), out)
            rec = dict(file=name, cls=cls, alpha="grabcut", fg_ratio=round(frac, 3),
                       s_before=round(s0, 3), s_factor=round(fs, 3))
        else:
            bgr = cv2.imread(f, cv2.IMREAD_COLOR)
            bgr2, fs, s0 = desat(bgr, ts)
            cv2.imwrite(os.path.join(FIN, name), bgr2)
            rec = dict(file=name, cls=cls, alpha="none(opaque)",
                       s_before=round(s0, 3), s_factor=round(fs, 3))
        recs.append(rec)
        print(f"{name:28s} {rec['alpha']:14s} s {rec['s_before']:.3f} x{rec['s_factor']:.2f}"
              + (f" fg={rec.get('fg_ratio')}" if 'fg_ratio' in rec else ""))
    with open(LOG, "w", encoding="utf-8") as fh:
        json.dump(dict(items=recs), fh, ensure_ascii=False, indent=1)
    print(f"\n{len(recs)} files -> {FIN}")


if __name__ == "__main__":
    main()
