#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
生成图后处理（确定性，对应 artgen-workflow §8「LUT 后处理兜底」）：
1) 饱和度回归 KLO 分布：生成图实测 S 中位 0.64–1.00，KLO 参考 0.44–0.52（过饱和）
   -> 用自适应因子把 S 中位拉回目标值，保持色相与明度不动
2) 可选明度压暗（立绘类）
不改变色相，不引入新色板，可复现。
"""
import os, glob, json, shutil
import numpy as np
from PIL import Image

OUT = r"F:\sgfd8314\klo_remake\dlc\output"
RAW = os.path.join(OUT, "raw")
FIX = os.path.join(OUT, "fixed")
LOG = r"F:\sgfd8314\klo_remake\dlc\logs\postprocess.json"

TARGET_S = {"unit": 0.49, "bg": 0.47, "ui": 0.48, "icon": 0.50}
TARGET_V = {"unit": 0.30, "bg": 0.42, "ui": 0.30, "icon": 0.28}


def med_sv(im):
    a = np.array(im.convert("RGB")).astype(np.float64) / 255.0
    mx = a.max(axis=2); mn = a.min(axis=2)
    v = mx
    s = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-9), 0)
    m = v > 0.02
    if m.sum() == 0:
        return 0.0, 0.0
    return float(np.median(s[m])), float(np.median(v[m]))


def fix_one(path, out_path, cls):
    im = Image.open(path).convert("RGB")
    s_med, v_med = med_sv(im)
    ts = TARGET_S.get(cls, 0.49)
    tv = TARGET_V.get(cls, 0.30)
    # 饱和度因子（只降不升，且限制在合理区间避免把彩色图洗成灰）
    fs = ts / s_med if s_med > 0.02 else 1.0
    fs = float(np.clip(fs, 0.35, 1.0))
    fv = tv / v_med if v_med > 0.02 else 1.0
    fv = float(np.clip(fv, 0.75, 1.0))       # 明度只轻压，避免整体发黑
    hsv = np.array(im.convert("HSV")).astype(np.float64)
    hsv[..., 1] = np.clip(hsv[..., 1] * fs, 0, 255)
    hsv[..., 2] = np.clip(hsv[..., 2] * fv, 0, 255)
    out = Image.fromarray(hsv.astype(np.uint8), mode="HSV").convert("RGB")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    out.save(out_path)
    s2, v2 = med_sv(out)
    return dict(file=os.path.basename(path), cls=cls,
                s_before=round(s_med, 3), s_after=round(s2, 3), fs=round(fs, 3),
                v_before=round(v_med, 3), v_after=round(v2, 3), fv=round(fv, 3))


def main():
    os.makedirs(RAW, exist_ok=True)
    os.makedirs(FIX, exist_ok=True)
    files = sorted(glob.glob(os.path.join(OUT, "*.png")))
    recs = []
    for f in files:
        name = os.path.basename(f)
        cls = name.split("_")[0]
        if cls not in TARGET_S:
            cls = "unit"
        # 原图备份到 raw/
        shutil.copy2(f, os.path.join(RAW, name))
        recs.append(fix_one(f, os.path.join(FIX, name), cls))
    with open(LOG, "w", encoding="utf-8") as fh:
        json.dump(dict(target_s=TARGET_S, target_v=TARGET_V, items=recs),
                  fh, ensure_ascii=False, indent=1)
    print(f"{'file':26s} {'S_before':>8s} {'S_after':>8s} {'fs':>6s} {'V_before':>8s} {'V_after':>8s}")
    for r in recs:
        print(f"{r['file']:26s} {r['s_before']:8.3f} {r['s_after']:8.3f} "
              f"{r['fs']:6.2f} {r['v_before']:8.3f} {r['v_after']:8.3f}")


if __name__ == "__main__":
    main()
