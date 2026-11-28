#!/usr/bin/env python3
"""Unit tests for the Python ctypes bridge to EcoCore."""

import ctypes
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import eco  # noqa: E402


class TestEcoPythonBridge(unittest.TestCase):
    def test_abi_and_struct_sizes(self):
        lib = eco.load_ecocore_lib()
        self.assertEqual(lib.eco_abi_version(), eco.ECO_ABI_VERSION)
        self.assertEqual(lib.eco_sizeof_config(), ctypes.sizeof(eco.EcoConfig))
        self.assertEqual(lib.eco_sizeof_snapshot(), ctypes.sizeof(eco.EcoSnapshot))
        self.assertEqual(lib.eco_sizeof_event(), ctypes.sizeof(eco.EcoEvent))

    def test_load_json_and_run_30_days(self):
        with eco.EcoSimulation(seed=101, load_json_data=True) as sim:
            self.assertEqual(sim.cfg.plant_species[9].is_trap_plant, 1)
            self.assertAlmostEqual(sim.cfg.plant_species[9].pmax_ref_umol_m2_s, 18.5)
            self.assertAlmostEqual(sim.cfg.substrates[3].initial_oc_gC_per_L, 64.0)

            records = sim.run_trajectory(days=30.0, dt_minutes=10.0, sample_every_minutes=720.0)
            self.assertEqual(len(records), 61)
            last = records[-1]
            self.assertAlmostEqual(last["sim_days"], 30.0, places=6)
            self.assertTrue(last["conservation_passed"])
            self.assertLess(last["rel_err_carbon"], 1e-9)
            self.assertLess(last["rel_err_oxygen"], 1e-9)
            self.assertLess(last["rel_err_water"], 1e-9)

    def test_determinism_across_runs(self):
        with eco.EcoSimulation(seed=777) as s1, eco.EcoSimulation(seed=777) as s2:
            r1 = s1.run_trajectory(days=10.0, dt_minutes=10.0, sample_every_minutes=1440.0)
            r2 = s2.run_trajectory(days=10.0, dt_minutes=10.0, sample_every_minutes=1440.0)
            self.assertEqual(r1, r2)

    def test_dataframe_export(self):
        with eco.EcoSimulation(seed=555) as sim:
            df = sim.run_dataframe(days=5.0, dt_minutes=10.0, sample_every_minutes=720.0)
            self.assertEqual(len(df), 11)
            self.assertIn("air_o2_frac", df.columns)
            self.assertTrue(df["conservation_passed"].all())


if __name__ == "__main__":
    unittest.main()
