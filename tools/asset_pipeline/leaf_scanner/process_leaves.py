#!/usr/bin/env python3
"""Segment front-diffuse + backlit flatbed leaf scans, compute height/normal/transmittance maps,
and pack a power-of-two texture atlas + atlas_meta.json."""

import argparse
import json
import math
import os

import numpy as np
from PIL import Image
from scipy import ndimage


def next_pow2(n):
    p = 1
    while p < n:
        p *= 2
    return p


def segment_leaves(rgb_arr, min_area_px=400):
    """Segment leaves against a light flatbed background using saturation and darkness."""
    r = rgb_arr[:, :, 0].astype(np.float32) / 255.0
    g = rgb_arr[:, :, 1].astype(np.float32) / 255.0
    b = rgb_arr[:, :, 2].astype(np.float32) / 255.0

    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    sat = np.where(mx > 1e-6, (mx - mn) / mx, 0.0)
    lum = 0.2126 * r + 0.7152 * g + 0.0722 * b

    # Background is bright and low-saturation (white/light-gray scanner lid)
    fg = (lum < 0.88) | (sat > 0.14)
    fg = ndimage.binary_closing(fg, structure=np.ones((5, 5)))
    fg = ndimage.binary_fill_holes(fg)
    fg = ndimage.binary_opening(fg, structure=np.ones((3, 3)))

    labeled, n_comp = ndimage.label(fg)
    masks = []
    for cid in range(1, n_comp + 1):
        comp = labeled == cid
        if int(comp.sum()) >= min_area_px:
            masks.append(comp)
    return masks


def compute_normal_map(height, strength=2.5):
    """Compute tangent-space RGB normal map from [0, 1] height field via Sobel gradients."""
    gx = ndimage.sobel(height.astype(np.float32), axis=1) / 8.0
    gy = ndimage.sobel(height.astype(np.float32), axis=0) / 8.0

    nx = -gx * strength
    ny = -gy * strength
    nz = np.ones_like(height, dtype=np.float32)
    norm = np.sqrt(nx * nx + ny * ny + nz * nz)
    nx /= norm
    ny /= norm
    nz /= norm

    rgb = np.stack([(nx * 0.5 + 0.5), (ny * 0.5 + 0.5), (nz * 0.5 + 0.5)], axis=-1)
    return np.clip(rgb * 255.0, 0, 255).astype(np.uint8)


def process_leaf_scans(species_id, diffuse_path, backlit_path, outdir, dpi=600.0, atlas_size=0, normal_strength=2.5):
    os.makedirs(outdir, exist_ok=True)
    diff_img = Image.open(diffuse_path).convert("RGB")
    back_img = Image.open(backlit_path).convert("RGB")
    if back_img.size != diff_img.size:
        back_img = back_img.resize(diff_img.size, Image.Resampling.BILINEAR)

    diff_arr = np.asarray(diff_img)
    back_arr = np.asarray(back_img)
    masks = segment_leaves(diff_arr)
    if not masks:
        raise RuntimeError(f"No leaf components segmented from {diffuse_path}")

    cm_per_px = 2.54 / float(dpi)
    pad = 8
    crops = []
    for idx, mask in enumerate(masks):
        ys, xs = np.where(mask)
        y0, y1 = max(0, int(ys.min()) - pad), min(diff_arr.shape[0], int(ys.max()) + 1 + pad)
        x0, x1 = max(0, int(xs.min()) - pad), min(diff_arr.shape[1], int(xs.max()) + 1 + pad)

        sub_mask = mask[y0:y1, x0:x1]
        alpha = (ndimage.gaussian_filter(sub_mask.astype(np.float32), sigma=0.7) * 255.0).clip(0, 255).astype(np.uint8)
        sub_diff = diff_arr[y0:y1, x0:x1]
        rgba = np.dstack([sub_diff, alpha])

        sub_back = back_arr[y0:y1, x0:x1].astype(np.float32) / 255.0
        trans_lum = 0.2126 * sub_back[:, :, 0] + 0.7152 * sub_back[:, :, 1] + 0.0722 * sub_back[:, :, 2]
        trans_u8 = np.clip(trans_lum * sub_mask * 255.0, 0, 255).astype(np.uint8)

        diff_lum = (0.2126 * sub_diff[:, :, 0] + 0.7152 * sub_diff[:, :, 1] + 0.0722 * sub_diff[:, :, 2]) / 255.0
        height = np.where(sub_mask, diff_lum, 0.0)
        normal = compute_normal_map(height, strength=normal_strength)

        w_px = x1 - x0
        h_px = y1 - y0
        leaf_w_px = int(xs.max() - xs.min() + 1)
        leaf_h_px = int(ys.max() - ys.min() + 1)
        crops.append(
            {
                "index": idx,
                "rgba": rgba,
                "trans": trans_u8,
                "normal": normal,
                "w": w_px,
                "h": h_px,
                "width_cm": leaf_w_px * cm_per_px,
                "length_cm": leaf_h_px * cm_per_px,
            }
        )

    # Shelf-pack into a power-of-two atlas
    crops.sort(key=lambda c: c["h"], reverse=True)
    if atlas_size <= 0:
        total_area = sum(c["w"] * c["h"] for c in crops) * 1.4
        max_dim = max(max(c["w"], c["h"]) for c in crops)
        side = max(256, next_pow2(max(max_dim + 16, int(math.ceil(math.sqrt(total_area))))))
    else:
        side = next_pow2(atlas_size)

    albedo_atlas = np.zeros((side, side, 4), dtype=np.uint8)
    normal_atlas = np.zeros((side, side, 3), dtype=np.uint8)
    normal_atlas[:, :, 0] = 128
    normal_atlas[:, :, 1] = 128
    normal_atlas[:, :, 2] = 255
    trans_atlas = np.zeros((side, side), dtype=np.uint8)

    cursor_x, cursor_y, row_h = 4, 4, 0
    leaf_meta = []
    for c in crops:
        if cursor_x + c["w"] + 4 > side:
            cursor_x = 4
            cursor_y += row_h + 4
            row_h = 0
        if cursor_y + c["h"] + 4 > side:
            raise RuntimeError(f"Atlas size {side} too small for all cropped leaves")

        albedo_atlas[cursor_y : cursor_y + c["h"], cursor_x : cursor_x + c["w"]] = c["rgba"]
        normal_atlas[cursor_y : cursor_y + c["h"], cursor_x : cursor_x + c["w"]] = c["normal"]
        trans_atlas[cursor_y : cursor_y + c["h"], cursor_x : cursor_x + c["w"]] = c["trans"]

        leaf_meta.append(
            {
                "leaf_id": f"{species_id}_{c['index']:02d}",
                "rect_px": [cursor_x, cursor_y, c["w"], c["h"]],
                "uv_rect": [
                    round(cursor_x / side, 6),
                    round(cursor_y / side, 6),
                    round(c["w"] / side, 6),
                    round(c["h"] / side, 6),
                ],
                "width_cm": round(c["width_cm"], 3),
                "length_cm": round(c["length_cm"], 3),
                "aspect_ratio": round(c["length_cm"] / max(1e-6, c["width_cm"]), 3),
            }
        )
        cursor_x += c["w"] + 4
        row_h = max(row_h, c["h"])

    Image.fromarray(albedo_atlas, mode="RGBA").save(os.path.join(outdir, "albedo_atlas.png"))
    Image.fromarray(normal_atlas, mode="RGB").save(os.path.join(outdir, "normal_atlas.png"))
    Image.fromarray(trans_atlas, mode="L").save(os.path.join(outdir, "transmittance_atlas.png"))

    meta = {
        "species_id": species_id,
        "dpi": dpi,
        "atlas_size_px": side,
        "leaf_count": len(leaf_meta),
        "leaves": leaf_meta,
    }
    with open(os.path.join(outdir, "atlas_meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)
    return meta


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--species", required=True)
    parser.add_argument("--diffuse", required=True)
    parser.add_argument("--backlit", required=True)
    parser.add_argument("--outdir", required=True)
    parser.add_argument("--dpi", type=float, default=600.0)
    parser.add_argument("--atlas-size", type=int, default=0)
    parser.add_argument("--normal-strength", type=float, default=2.5)
    args = parser.parse_args()
    meta = process_leaf_scans(
        args.species, args.diffuse, args.backlit, args.outdir, args.dpi, args.atlas_size, args.normal_strength
    )
    print(f"Packed {meta['leaf_count']} leaves into {meta['atlas_size_px']}x{meta['atlas_size_px']} atlas")


if __name__ == "__main__":
    main()
