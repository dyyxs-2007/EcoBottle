#!/usr/bin/env python3
"""Unit test for flatbed leaf scan segmentation, normal/transmittance maps, and atlas packing."""

import json
import os
import sys
import tempfile
import unittest

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(__file__))
import process_leaves  # noqa: E402


class TestProcessLeaves(unittest.TestCase):
    def test_synthetic_leaf_pipeline(self):
        dpi = 300.0
        px_per_cm = dpi / 2.54
        w_cm, l_cm = 3.0, 5.0
        rx = 0.5 * w_cm * px_per_cm
        ry = 0.5 * l_cm * px_per_cm

        img_h, img_w = 800, 600
        yy, xx = np.mgrid[0:img_h, 0:img_w]
        cy, cx = img_h / 2.0, img_w / 2.0
        ellipse = (((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2) <= 1.0

        # Front diffuse: green leaf with darker midrib vein on pure white scanner lid
        diffuse = np.full((img_h, img_w, 3), 248, dtype=np.uint8)
        diffuse[ellipse] = [48, 125, 58]
        midrib = ellipse & (np.abs(xx - cx) < 4)
        diffuse[midrib] = [28, 78, 36]

        # Backlit: bright translucent blade, slightly darker midrib
        backlit = np.full((img_h, img_w, 3), 255, dtype=np.uint8)
        backlit[ellipse] = [140, 210, 120]
        backlit[midrib] = [70, 120, 60]

        with tempfile.TemporaryDirectory() as tmp:
            diff_p = os.path.join(tmp, "diff.png")
            back_p = os.path.join(tmp, "back.png")
            out_dir = os.path.join(tmp, "out")
            Image.fromarray(diffuse).save(diff_p)
            Image.fromarray(backlit).save(back_p)

            meta = process_leaves.process_leaf_scans("fittonia_test", diff_p, back_p, out_dir, dpi=dpi)
            side = meta["atlas_size_px"]
            self.assertEqual(side & (side - 1), 0)  # power of two
            self.assertEqual(meta["leaf_count"], 1)

            leaf = meta["leaves"][0]
            self.assertLess(abs(leaf["width_cm"] - w_cm) / w_cm, 0.02)
            self.assertLess(abs(leaf["length_cm"] - l_cm) / l_cm, 0.02)

            albedo = np.asarray(Image.open(os.path.join(out_dir, "albedo_atlas.png")))
            normal = np.asarray(Image.open(os.path.join(out_dir, "normal_atlas.png"))).astype(np.float32)
            trans = np.asarray(Image.open(os.path.join(out_dir, "transmittance_atlas.png")))

            self.assertEqual(albedo.shape, (side, side, 4))
            self.assertGreater((albedo[:, :, 3] > 200).sum(), int(ellipse.sum() * 0.90))
            self.assertGreater(trans.max(), 150)

            vec = (normal / 255.0) * 2.0 - 1.0
            lens = np.sqrt((vec ** 2).sum(axis=-1))
            self.assertLess(np.abs(lens - 1.0).max(), 0.04)

            with open(os.path.join(out_dir, "atlas_meta.json"), "r", encoding="utf-8") as f:
                loaded = json.load(f)
            self.assertEqual(loaded["species_id"], "fittonia_test")


if __name__ == "__main__":
    unittest.main()
