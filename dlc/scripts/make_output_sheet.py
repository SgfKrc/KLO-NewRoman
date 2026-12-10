#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""把生成结果拼成审查图：左原图、右带指标标注（给人工盲评用）。"""
import os, sys, json, glob
from PIL import Image, ImageDraw, ImageFont

OUT = r"F:\sgfd8314\klo_remake\dlc\output"
LOGS = r"F:\sgfd8314\klo_remake\dlc\logs"
ACC = os.path.join(LOGS, "acceptance.json")
CELL = 420


def main():
    files = sorted(glob.glob(os.path.join(OUT, "*.png")))
    if not files:
        print("no outputs"); return
    acc = {}
    if os.path.exists(ACC):
        d = json.load(open(ACC, encoding="utf-8"))
        acc = {i["file"]: i for i in d.get("items", [])}
    try:
        font = ImageFont.truetype("arial.ttf", 15)
    except Exception:
        font = ImageFont.load_default()
    cols = 3
    rows = (len(files) + cols - 1) // cols
    pad = 6
    sheet = Image.new("RGB", (cols * CELL, rows * (CELL + 46)), (18, 18, 18))
    dr = ImageDraw.Draw(sheet)
    for i, f in enumerate(files):
        im = Image.open(f)
        bgc = (41, 30, 59) if im.mode == "RGBA" else None
        if bgc:
            tmp = Image.new("RGB", im.size, bgc)
            tmp.paste(im, (0, 0), im)
            im2 = tmp
        else:
            im2 = im.convert("RGB")
        im2.thumbnail((CELL - 2 * pad, CELL - 2 * pad))
        cx = (i % cols) * CELL
        cy = (i // cols) * (CELL + 46)
        sheet.paste(im2, (cx + (CELL - im2.width) // 2, cy + (CELL - im2.height) // 2))
        a = acc.get(os.path.basename(f))
        if a:
            line1 = f"{os.path.basename(f)}  {'PASS' if a['pass'] else 'FAIL'} {a['score']}"
            line2 = (f"dE med={a['de_median']} w={a['de_weighted']} "
                     f"top4={a['de_top4_klo']} cos={a['hue_cos']}")
            line3 = f"V={a['v_med']} S={a['s_med']}  {','.join(k for k,v in a['checks'].items() if not v)}"
        else:
            line1, line2, line3 = os.path.basename(f), "", ""
        dr.text((cx + 4, cy + CELL + 2), line1, fill=(255, 240, 120), font=font)
        dr.text((cx + 4, cy + CELL + 18), line2, fill=(180, 220, 255), font=font)
        dr.text((cx + 4, cy + CELL + 32), line3, fill=(255, 160, 160), font=font)
    p = os.path.join(LOGS, "review_outputs.png")
    sheet.save(p)
    print("->", p, sheet.size)


if __name__ == "__main__":
    main()
