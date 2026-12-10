#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""只读盘点：raw/swf/images 与 raw/apk/frames 的尺寸/alpha/内容bbox 分布。
不修改任何原始素材，只打印统计。"""
import os, sys, json
from collections import Counter
from PIL import Image

RAW = r"F:\sgfd8314\klo_remake\raw"
SWF = os.path.join(RAW, "swf", "images")
FRAMES = os.path.join(RAW, "apk", "frames")
TEX = os.path.join(RAW, "apk", "unpacked", "textures")

def size_bucket(n):
    if n < 48: return "<48"
    if n < 96: return "48-96"
    if n < 128: return "96-128"
    if n < 200: return "128-200"
    if n < 320: return "200-320"
    if n < 512: return "320-512"
    return ">=512"

def probe_dir(root, label, limit=None):
    stats = Counter(); ext = Counter(); alpha_n = 0; total = 0
    content_long = Counter()
    biggest = []
    files = []
    for dp, _, fns in os.walk(root):
        for fn in fns:
            if fn.lower().endswith((".png", ".jpg", ".jpeg")):
                files.append(os.path.join(dp, fn))
    files.sort()
    if limit: files = files[:limit]
    for p in files:
        total += 1
        ext[os.path.splitext(p)[1].lower()] += 1
        try:
            im = Image.open(p)
        except Exception:
            continue
        stats[f"{im.width}x{im.height}"] += 1
        has_alpha = im.mode in ("RGBA", "LA") or "transparency" in im.info
        if has_alpha:
            alpha_n += 1
            im2 = im.convert("RGBA")
            bbox = im2.getchannel("A").getbbox()
            if bbox:
                w = bbox[2] - bbox[0]; h = bbox[3] - bbox[1]
            else:
                w = h = 0
        else:
            w, h = im.width, im.height
        cl = max(w, h)
        content_long[size_bucket(cl)] += 1
        if cl >= 128:
            biggest.append((cl, p, w, h, has_alpha))
    biggest.sort(reverse=True)
    print(f"\n===== {label}: {root}")
    print(f"  files={total}  with_alpha={alpha_n}")
    print(f"  ext={dict(ext)}")
    print(f"  top sizes={stats.most_common(8)}")
    print(f"  content_long buckets={dict(sorted(content_long.items()))}")
    print(f"  >=128 count = {len(biggest)}")
    for cl, p, w, h, a in biggest[:15]:
        print(f"    {cl:5d} {w}x{h} alpha={a} {os.path.relpath(p, root)}")
    return total, len(biggest), biggest

if __name__ == "__main__":
    probe_dir(SWF, "SWF images")
    # frames: 每个兵种一个目录
    if os.path.isdir(FRAMES):
        subs = sorted(os.listdir(FRAMES))
        print(f"\n===== APK frames: {len(subs)} subdirs, first={subs[:5]}")
        probe_dir(FRAMES, "APK frames (whole)")
    probe_dir(TEX, "APK textures")
