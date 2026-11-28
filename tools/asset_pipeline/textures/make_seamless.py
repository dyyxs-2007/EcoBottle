#!/usr/bin/env python3
"""Macro soil/moss delighting, seamless tile cross-fade blending, and normal map extraction."""

import argparse
import os

import numpy as np
from PIL import Image
from scipy import ndimage


def seam_error(arr):
    """Mean absolute edge discontinuity across horizontal and vertical wrap seams."""
    f = arr.astype(np.float32)
    h_diff = np.abs(f[:, 0] - f[:, -1]).mean()
    v_diff = np.abs(f[0, :] - f[-1, :]).mean()
    return float(0.5 * (h_diff + v_diff))


def delight_image(arr, sigma=48.0):
    """Remove low-frequency uneven illumination while preserving macro color & detail."""
    f = arr.astype(np.float32)
    lum = 0.2126 * f[:, :, 0] + 0.7152 * f[:, :, 1] + 0.0722 * f[:, :, 2]
    low = ndimage.gaussian_filter(lum, sigma=sigma, mode="reflect")
    mean_lum = float(low.mean())
    gain = np.clip(mean_lum / np.maximum(low, 1.0), 0.5, 2.0)[:, :, None]
    return np.clip(f * gain, 0, 255).astype(np.uint8)


def make_seamless_tile(arr, blend_frac=0.22):
    """Offset-and-crossfade tile synthesis eliminating border seams."""
    h, w, _ = arr.shape
    f = arr.astype(np.float32)
    shifted = np.roll(np.roll(f, h // 2, axis=0), w // 2, axis=1)

    # Distance from center cross (0 at center seam, 1 at interior)
    yy = np.abs(np.linspace(-1.0, 1.0, h))[:, None]
    xx = np.abs(np.linspace(-1.0, 1.0, w))[None, :]
    wx = np.clip(xx / blend_frac, 0.0, 1.0)
    wy = np.clip(yy / blend_frac, 0.0, 1.0)
    mask = np.minimum(wx, wy)[:, :, None]
    # Smoothstep weight: 1 uses shifted (continuous border), 0 uses original (continuous center)
    alpha = mask * mask * (3.0 - 2.0 * mask)
    blended = shifted * alpha + f * (1.0 - alpha)
    return np.clip(blended, 0, 255).astype(np.uint8)


def extract_normal_map(arr, strength=2.0):
    f = arr.astype(np.float32) / 255.0
    lum = 0.2126 * f[:, :, 0] + 0.7152 * f[:, :, 1] + 0.0722 * f[:, :, 2]
    gx = ndimage.sobel(lum, axis=1, mode="wrap") / 8.0
    gy = ndimage.sobel(lum, axis=0, mode="wrap") / 8.0
    nx, ny, nz = -gx * strength, -gy * strength, np.ones_like(lum)
    n = np.sqrt(nx * nx + ny * ny + nz * nz)
    rgb = np.stack([(nx / n) * 0.5 + 0.5, (ny / n) * 0.5 + 0.5, (nz / n) * 0.5 + 0.5], axis=-1)
    return np.clip(rgb * 255.0, 0, 255).astype(np.uint8)


def process_texture(input_path, outdir, size=1024, sigma=48.0):
    os.makedirs(outdir, exist_ok=True)
    img = Image.open(input_path).convert("RGB")
    if size > 0 and img.size != (size, size):
        img = img.resize((size, size), Image.Resampling.LANCZOS)
    raw = np.asarray(img)
    before = seam_error(raw)
    delit = delight_image(raw, sigma=sigma)
    seamless = make_seamless_tile(delit)
    after = seam_error(seamless)
    normal = extract_normal_map(seamless)

    base = os.path.splitext(os.path.basename(input_path))[0]
    Image.fromarray(seamless).save(os.path.join(outdir, f"{base}_albedo.png"))
    Image.fromarray(normal).save(os.path.join(outdir, f"{base}_normal.png"))
    return before, after


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True)
    parser.add_argument("--outdir", required=True)
    parser.add_argument("--size", type=int, default=1024)
    parser.add_argument("--sigma", type=float, default=48.0)
    args = parser.parse_args()
    before, after = process_texture(args.input, args.outdir, args.size, args.sigma)
    print(f"Seamless texture generated: seam_error {before:.2f} -> {after:.2f}")


if __name__ == "__main__":
    main()
