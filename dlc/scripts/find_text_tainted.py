#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""找训练集里与已知含文字样本（LEVEL UP! 弹窗等）视觉相似的图 -> 补进排除集。
锚点按 build_train 同款方式合成（bbox+8%pad+紫底）后再比 aHash。"""
import os, json, sys
sys.path.insert(0, os.path.dirname(__file__))
from PIL import Image
from build_train import content_bbox, dhash, hamming, BG, PAD

SWF = r"F:\sgfd8314\klo_remake\raw\swf\images"
TRAIN = r"F:\sgfd8314\klo_remake\dlc\train"

ANCHORS = ["55247.png", "55249.png", "55251.png", "55253.png", "55255.png",
           "55257.png", "55261.png", "55263.png", "55265.png", "55269.png",
           "55277.png", "55243.png", "55295.png", "61106.png", "61152.png",
           "62116.jpg"]


def compose(path):
    im = Image.open(path)
    im.load()
    bb, ha = content_bbox(im)
    if bb is None:
        return None
    w = bb[2] - bb[0]; h = bb[3] - bb[1]
    padx = int(w * PAD); pady = int(h * PAD)
    box = (max(0, bb[0] - padx), max(0, bb[1] - pady),
           min(im.width, bb[2] + padx), min(im.height, bb[3] + pady))
    crop = im.crop(box)
    canvas = Image.new("RGB", crop.size, BG)
    canvas.paste(crop.convert("RGBA"), (0, 0), crop.convert("RGBA"))
    return canvas


def main():
    ah = []
    for a in ANCHORS:
        p = os.path.join(SWF, a)
        if not os.path.exists(p):
            print("anchor missing", a); continue
        c = compose(p)
        if c is None:
            continue
        ah.append((a, dhash(c), c))
    print("anchors", len(ah))
    rep = json.load(open(os.path.join(TRAIN, "report.json"), encoding="utf-8"))
    hits = []
    for it in rep["items"]:
        im = Image.open(os.path.join(TRAIN, it["file"]))
        h = dhash(im)
        best = min(((hamming(h, x[1]), x[0]) for x in ah), default=(999, None))
        if best[0] <= 14:
            hits.append((best[0], it["file"], it["src_path"], best[1]))
    hits.sort()
    print(f"near-text hits: {len(hits)}")
    for d, f, s, a in hits:
        print(f"  d={d:2d} {f} <- {s}  (like {a})")
    json.dump(sorted({h[2] for h in hits}),
              open(os.path.join(TRAIN, "..", "logs", "text_taint_src.json"),
                   "w", encoding="utf-8"), ensure_ascii=False, indent=0)


if __name__ == "__main__":
    main()
