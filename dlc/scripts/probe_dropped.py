#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""诊断：列出 236 张 >=128 中会被质量门丢弃的图 + 原因 + 缩略拼图。"""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
from PIL import Image
from build_train import (SWF, MIN_LONG, MIN_UNIQUE_COLORS, unique_colors,
                         quality, content_bbox, gather)

OUTP = r"F:\sgfd8314\klo_remake\dlc\logs\probe_dropped.png"


def main():
    items = gather(SWF, "swf")
    big = [it for it in items if it["long"] >= MIN_LONG]
    dropped = []
    for it in big:
        u = unique_colors(it["im"])
        it["uniq"] = u
        if u <= MIN_UNIQUE_COLORS:
            it["why"] = "flat"
            dropped.append(it); continue
        q = quality(it["im"], it["bbox"], it["has_alpha"])
        it.update(q)
        if q["n"] < 400:
            it["why"] = "tiny-pixels"; dropped.append(it); continue
        if it["has_alpha"] and q["opaque"] < 0.03:
            it["why"] = "transparent"; dropped.append(it); continue
        if (not it["has_alpha"]) and q["v_med"] < 0.15 and q["s_med"] < 0.20:
            it["why"] = "dark-noise"; dropped.append(it); continue
        if q["s_med"] < 0.06 and q["v_med"] < 0.35:
            it["why"] = "grey-dim"; dropped.append(it); continue
    print(f"dropped {len(dropped)} / {len(big)}")
    from collections import Counter
    print(Counter(d["why"] for d in dropped))
    for d in dropped:
        print(f'  {d["why"]:10s} {d["rel"]:14s} {d["w"]}x{d["h"]} a={d["has_alpha"]} '
              f'S={d["s_med"]:.2f} V={d["v_med"]:.2f} op={d["opaque"]:.2f} uq={d["uniq"]}')
    # 拼图
    cell = 150
    cols = 10
    rows = (len(dropped) + cols - 1) // cols
    sheet = Image.new("RGB", (cell * cols, cell * rows), (245, 245, 245))
    for i, d in enumerate(dropped):
        im = d["im"].convert("RGBA")
        canvas = Image.new("RGB", im.size, (41, 30, 59))
        canvas.paste(im, (0, 0), im)
        canvas.thumbnail((cell - 6, cell - 6))
        sheet.paste(canvas, ((i % cols) * cell, (i // cols) * cell))
    sheet.save(OUTP)
    print("sheet ->", OUTP, sheet.size)


if __name__ == "__main__":
    main()
