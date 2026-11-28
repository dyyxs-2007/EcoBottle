#!/usr/bin/env python3
"""Unit tests for pure-Python analytical bottle profile and volume calculations."""

import math
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import bottle_profiles  # noqa: E402


class TestBottleProfiles(unittest.TestCase):
    def test_cylinder_volume_and_wall_thickness(self):
        data = bottle_profiles.bottle_profile("cylinder", wall_thickness_cm=0.35, steps=64)
        self.assertAlmostEqual(data["wall_thickness_cm"], 0.35)
        self.assertGreater(data["interior_volume_L"], 2.5)
        self.assertLess(data["interior_volume_L"], 3.1)
        for pin, pout in zip(data["inner_profile_cm"], data["outer_profile_cm"]):
            self.assertAlmostEqual(pin["z_cm"], pout["z_cm"], places=3)
            self.assertAlmostEqual(pout["r_cm"] - pin["r_cm"], 0.35, places=3)

    def test_sphere_volume_close_to_analytical_sphere(self):
        data = bottle_profiles.bottle_profile("sphere", wall_thickness_cm=0.30, steps=128)
        r_sph = 9.0
        v_ideal_L = (4.0 / 3.0) * math.pi * (r_sph ** 3) / 1000.0
        # Flattened base + top opening reduces slightly (< 5%), verify monotonic z and close volume
        self.assertGreater(data["interior_volume_L"], 0.90 * v_ideal_L)
        self.assertLess(data["interior_volume_L"], 1.01 * v_ideal_L)
        zs = [pt["z_cm"] for pt in data["inner_profile_cm"]]
        self.assertEqual(zs, sorted(zs))

    def test_wine_bottle_narrow_neck(self):
        data = bottle_profiles.bottle_profile("wine", wall_thickness_cm=0.30)
        self.assertAlmostEqual(data["opening_diameter_cm"], 5.2, places=2)
        self.assertGreater(data["interior_volume_L"], 1.5)


if __name__ == "__main__":
    unittest.main()
