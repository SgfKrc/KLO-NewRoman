#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""检测"紫渐变底 + 白色碎笔画文字"的 UI 弹窗图（LEVEL UP! 系列），
这类图会把文字教进 LoRA，必须排除。输出候选清单供人工确认。"""
import os, sys, json
import numpy as np
from PIL import Image
from scipy import ndimage

SWF = r"F:\sgfd8314\klo_remake\raw\swf\images"
TRAIN = r"F:\sgfd8314\klo_remake\dlc\train"


def text_score(img):
    """返回 (是否像文字, 诊断dict)"""
    a = np.array(img.convert("RGB"))
    mx = a.max(axis=2).astype(np.int16)
    mn = a.min(axis=2).astype(np.int16)
    v = mx
    s = np.where(mx > 0, (mx - mn) * 255 // np.maximum(mx, 1), 0)
    # 白色/近白、低饱和的高亮像素 = 文字候选
    bright = (v > 200) & (s < 70)
    frac = bright.mean()
    if frac < 0.004 or frac > 0.14:
        return False, dict(frac=round(float(frac), 4), reason="frac")
    lab, n = ndimage.label(bright)
    if n == 0 or n > 120:
        return False, dict(frac=round(float(frac), 4), n=int(n), reason="n")
    sizes = ndimage.sum(bright, lab, range(1, n + 1))
    small = sizes[sizes < 900]
    # 文字：多个小而碎的高亮连通域
    if len(small) >= 5 and len(small) / n > 0.6:
        # 竖向集中在图像中部（文字带）
        ys, xs = np.where(bright)
        hh = a.shape[0]
        in_mid = ((ys > hh * 0.25) & (ys < hh * 0.75)).mean()
        return True, dict(frac=round(float(frac), 4), n=int(n),
                          small=int(len(small)), mid=round(float(in_mid), 2))
    return False, dict(frac=round(float(frac), 4), n=int(n), reason="not-script")


def main():
    hits = []
    # 扫训练集
    rep = json.load(open(os.path.join(TRAIN, "report.json"), encoding="utf-8"))
    for it in rep["items"]:
        p = os.path.join(TRAIN, it["file"])
        im = Image.open(p)
        ok, d = text_score(im)
        if ok:
            hits.append(dict(dataset=it["file"], src=it["src_path"], **d))
    print(f"training set text-like: {len(hits)}")
    for h in hits:
        print("  ", h)
    # 扫全量 swf 候选（长边>=128）找漏网的，供排除
    allhits = []
    for fn in sorted(os.listdir(SWF)):
        if not fn.lower().endswith((".png", ".jpg", ".jpeg")):
            continue
        p = os.path.join(SWF, fn)
        try:
            im = Image.open(p); im.load()
        except Exception:
            continue
        if max(im.size) < 128:
            continue
        ok, d = text_score(im)
        if ok:
            allhits.append(dict(file=fn, size=f"{im.width}x{im.height}", **d))
    print(f"\nswf candidates text-like: {len(allhits)}")
    for h in allhits:
        print("  ", h)
    with open(os.path.join(TRAIN, "..", "logs", "text_detect.json"), "w", encoding="utf-8") as f:
        json.dump(allhits, f, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
