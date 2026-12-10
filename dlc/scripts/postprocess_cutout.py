#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
立绘后处理：从"紫底+主体"的生成图里定出 alpha（确定性，不依赖 prompt 是否判对）。
- 以四角中位色为背景种子，Lab 距离阈值 + 与边缘连通的区域判为背景
- 主体 alpha=255，边缘 1px 羽化；输出 RGBA PNG
- 同时输出抠图预览
只处理 unit_* 前缀；bg/ui 保持不透明（游戏里背景本就不要 alpha）。
"""
import os, sys, glob
import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

OUT = r"F:\sgfd8314\klo_remake\dlc\output"
POST = r"F:\sgfd8314\klo_remake\dlc\output\post"
LOGS = r"F:\sgfd8314\klo_remake\dlc\logs"


def srgb2lab(rgb):
    def f(c):
        return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    c = f(np.asarray(rgb, dtype=np.float64))
    M = np.array([[0.4124564, 0.3575761, 0.1804375],
                  [0.2126729, 0.7151522, 0.0721750],
                  [0.0193339, 0.1191920, 0.9503041]])
    xyz = c @ M.T
    white = np.array([0.95047, 1.0, 1.08883])
    t = xyz / white
    d = 6 / 29
    g = np.where(t > d ** 3, np.cbrt(t), t / (3 * d * d) + 4 / 29)
    return np.stack([116 * g[..., 1] - 16,
                     500 * (g[..., 0] - g[..., 1]),
                     200 * (g[..., 1] - g[..., 2])], axis=-1)


def cutout(path, out_path, thresh=26.0, feather=1.0):
    im = Image.open(path).convert("RGB")
    a = np.array(im).astype(np.float64) / 255.0
    lab = srgb2lab(a)
    h, w = lab.shape[:2]
    # 四角 40x40 中位色作背景种子
    cs = 40
    corners = np.concatenate([
        lab[:cs, :cs].reshape(-1, 3), lab[:cs, -cs:].reshape(-1, 3),
        lab[-cs:, :cs].reshape(-1, 3), lab[-cs:, -cs:].reshape(-1, 3)])
    bg = np.median(corners, axis=0)
    dist = np.linalg.norm(lab - bg, axis=2)
    near_bg = dist < thresh
    # 只保留"与图像边缘连通"的背景（主体内部的深色块不会被误删）
    lab_bg, n = ndimage.label(near_bg)
    edge_ids = set(lab_bg[0, :]) | set(lab_bg[-1, :]) | set(lab_bg[:, 0]) | set(lab_bg[:, -1])
    edge_ids.discard(0)
    bgmask = np.isin(lab_bg, list(edge_ids))
    fg = ~bgmask
    # 形态学清理：闭运算填内部小洞、开运算去边缘毛刺
    fg = ndimage.binary_closing(fg, structure=np.ones((5, 5)))
    fg = ndimage.binary_opening(fg, structure=np.ones((3, 3)))
    # 只保留最大的连通前景（骑士主体）
    fg_lab, m = ndimage.label(fg)
    if m > 0:
        sizes = ndimage.sum(fg, fg_lab, range(1, m + 1))
        keep = [i + 1 for i, s in enumerate(sizes) if s >= h * w * 0.004]
        fg = np.isin(fg_lab, keep)
        fg = ndimage.binary_closing(fg, structure=np.ones((5, 5)))
    alpha = (fg * 255).astype(np.uint8)
    aimg = Image.fromarray(alpha, mode="L")
    if feather > 0:
        aimg = aimg.filter(ImageFilter.GaussianBlur(feather))
    rgba = Image.merge("RGBA", (*im.split(), aimg))
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    rgba.save(out_path)
    fg_frac = float(fg.mean())
    return fg_frac, bg


def main():
    os.makedirs(POST, exist_ok=True)
    files = sorted(glob.glob(os.path.join(OUT, "unit_*.png")))
    if not files:
        print("no unit_*.png"); return
    for f in files:
        name = os.path.basename(f)
        op = os.path.join(POST, name)
        frac, bg = cutout(f, op)
        print(f"{name}: fg={frac:.1%} bgLab={np.round(bg,1)} -> {op}")


if __name__ == "__main__":
    main()
