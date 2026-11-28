#!/usr/bin/env python3
"""Unit test for macro texture delighting and seamless tiling."""

import os
import sys
import tempfile
import unittest

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(__file__))
import make_seamless  # noqa: E402


class TestMakeSeamless(unittest.TestCase):
    def test_delight_and_seam_reduction(self):
        rng = np.random.default_rng(42)
        h, w = 256, 256
        yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
        # Strong left-to-right + top-to-bottom illumination gradient + organic grain
        illum = 0.55 + 0.45 * (xx / w) + 0.25 * (yy / h)
        base = np.stack([110 * illum, 85 * illum, 60 * illum], axis=-1)
        noise = rng.normal(0.0, 8.0, size=(h, w, 3))
        img = np.clip(base + noise, 0, 255).astype(np.uint8)

        with tempfile.TemporaryDirectory() as tmp:
            in_p = os.path.join(tmp, "soil.png")
            out_d = os.path.join(tmp, "out")
            Image.fromarray(img).save(in_p)

            before, after = make_seamless.process_texture(in_p, out_d, size=256, sigma=32.0)
            self.assertGreater(before, 20.0)
            self.assertLess(after, before * 0.50)
            self.assertTrue(os.path.exists(os.path.join(out_d, "soil_albedo.png")))
            self.assertTrue(os.path.exists(os.path.join(out_d, "soil_normal.png")))


if __name__ == "__main__":
    unittest.main()
