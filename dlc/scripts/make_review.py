#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""给训练集生成带序号的审查拼图，便于人工标记要剔除的样本（如含文字/整屏 UI 截图）。"""
import os, json, sys
from PIL import Image, ImageDraw, ImageFont

TRAIN = r"F:\sgfd8314\klo_remake\dlc\train"
OUTDIR = r"F:\sgfd8314\klo_remake\dlc\logs"
CELL = 200
COLS = 9
PER = 45           # 每张拼图 45 格


def main():
    items = []
    for fn in sorted(os.listdir(TRAIN)):
        if fn.endswith(".png"):
            items.append(fn)
    print("total", len(items))
    try:
        font = ImageFont.truetype("arial.ttf", 22)
    except Exception:
        font = ImageFont.load_default()
    mapping = {}
    for page in range(0, len(items), PER):
        chunk = items[page:page + PER]
        rows = (len(chunk) + COLS - 1) // COLS
        sheet = Image.new("RGB", (CELL * COLS, CELL * rows), (18, 18, 18))
        dr = ImageDraw.Draw(sheet)
        for i, fn in enumerate(chunk):
            idx = page + i
            im = Image.open(os.path.join(TRAIN, fn))
            im.thumbnail((CELL - 8, CELL - 8))
            x = (i % COLS) * CELL + (CELL - im.width) // 2
            y = (i // COLS) * CELL + (CELL - im.height) // 2
            sheet.paste(im, (x, y))
            gx = (i % COLS) * CELL
            gy = (i // COLS) * CELL
            dr.rectangle([gx, gy, gx + 34, gy + 26], fill=(0, 0, 0))
            dr.text((gx + 3, gy + 2), str(idx), fill=(255, 255, 0), font=font)
            mapping[str(idx)] = fn
        p = os.path.join(OUTDIR, f"review_{page//PER}.png")
        sheet.save(p)
        print("->", p, len(chunk))
    with open(os.path.join(OUTDIR, "review_index.json"), "w", encoding="utf-8") as f:
        json.dump(mapping, f, ensure_ascii=False, indent=0)


if __name__ == "__main__":
    main()
