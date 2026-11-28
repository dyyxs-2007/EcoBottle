#!/usr/bin/env python3
"""Run and plot the 4 canonical P1-b validation scenarios (A/B/C/D) using EcoCore."""

import ctypes
import os
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

sys.path.insert(0, os.path.dirname(__file__))
import eco  # noqa: E402


EVENT_NAMES = {
    0: "NONE",
    1: "FIRST_CONDENSATION",
    2: "MOLD_EMERGED",
    3: "LOW_O2",
    4: "HIGH_CO2",
    5: "OVERHEAT",
    6: "PLANT_STRESSED",
    7: "PLANT_DIED",
    8: "FAUNA_BOOM",
    9: "FAUNA_CRASH",
    10: "CRITICAL_WARNING",
    11: "COLLAPSE",
}

FLUX_NAMES = {
    0: "NONE",
    1: "PHOTOSYNTHESIS",
    2: "PLANT_RESPIRATION",
    3: "AEROBIC_DECOMP",
    4: "ANAEROBIC_DECOMP",
    5: "TOXIN_ACCUM",
    6: "TRANSPIRATION",
    7: "CONDENSATION",
    8: "HEAT_GAIN",
    9: "MOLD_GROWTH",
    10: "FAUNA_GRAZING",
    11: "LIGHT_COMP",
}

STATUS_NAMES = {0: "HEALTHY", 1: "WARNING", 2: "ENDANGERED", 3: "COLLAPSED"}


def make_base_config(lib):
    cfg = eco.EcoConfig()
    lib.eco_config_default(ctypes.byref(cfg))
    eco.load_data_into_config(cfg)

    # Plant 0: Fittonia (species_code=0), Plant 1: Pincushion Moss (species_code=6)
    cfg.plant_count = 2
    cfg.plants[0].species_index = 0
    cfg.plants[0].x_cm = -1.5
    cfg.plants[0].y_cm = 0.0
    cfg.plants[0].init_leaf_gC = 0.45
    cfg.plants[0].init_stem_gC = 0.20
    cfg.plants[0].init_root_gC = 0.22
    cfg.plants[0].init_nsc_gC = 0.09
    cfg.plants[0].init_height_cm = 5.0
    cfg.plants[0].init_canopy_radius_cm = 3.5

    cfg.plants[1].species_index = 6
    cfg.plants[1].x_cm = 2.0
    cfg.plants[1].y_cm = 1.0
    cfg.plants[1].init_leaf_gC = 0.40
    cfg.plants[1].init_stem_gC = 0.06
    cfg.plants[1].init_root_gC = 0.02
    cfg.plants[1].init_nsc_gC = 0.06
    cfg.plants[1].init_height_cm = 2.0
    cfg.plants[1].init_canopy_radius_cm = 4.0
    return cfg


def build_scenarios(lib):
    # A. 推荐新手配方：60 天稳定 (WFPS ~ 0.42)
    cfg_a = make_base_config(lib)
    cfg_a.volume_L = 3.0
    cfg_a.drainage_type = 1  # LECA
    cfg_a.drainage_thickness_cm = 2.5
    cfg_a.charcoal_thickness_cm = 0.8
    cfg_a.substrate_fracs[:] = [0.40, 0.20, 0.25, 0.10, 0.05, 0.00]
    cfg_a.initial_water_mL = 320.0
    cfg_a.initial_rh = 0.80
    cfg_a.light_pos = 0  # GROW_LAMP
    cfg_a.light_intensity_umol = 120.0
    cfg_a.init_springtails = 35
    cfg_a.init_isopods = 6

    # B. 浇水过多 + 无排水层：腐败螺旋崩溃 (WFPS ~ 0.88)
    cfg_b = make_base_config(lib)
    cfg_b.volume_L = 3.0
    cfg_b.drainage_type = 0  # NONE
    cfg_b.drainage_thickness_cm = 0.0
    cfg_b.charcoal_thickness_cm = 0.0
    cfg_b.substrate_fracs[:] = [0.45, 0.15, 0.05, 0.25, 0.00, 0.10]
    cfg_b.initial_water_mL = 620.0
    cfg_b.initial_rh = 0.90
    cfg_b.light_pos = 0
    cfg_b.light_intensity_umol = 100.0
    cfg_b.init_springtails = 20
    cfg_b.init_isopods = 4

    # C. 窗边直晒：过热崩溃
    cfg_c = make_base_config(lib)
    cfg_c.volume_L = 1.5
    cfg_c.drainage_type = 1
    cfg_c.drainage_thickness_cm = 2.0
    cfg_c.charcoal_thickness_cm = 0.6
    cfg_c.substrate_fracs[:] = [0.40, 0.20, 0.25, 0.10, 0.05, 0.00]
    cfg_c.initial_water_mL = 160.0
    cfg_c.initial_temp_c = 25.0
    cfg_c.ambient_temp_c = 26.0
    cfg_c.decor_stone_g = 0.0
    cfg_c.light_pos = 2  # WINDOW_DIRECT
    cfg_c.light_intensity_umol = 750.0
    cfg_c.init_springtails = 25
    cfg_c.init_isopods = 4

    # D. 高湿 + 无跳虫：霉菌爆发 (正常光照保证供氧，但高湿高有机质 + 零分解者)
    cfg_d = make_base_config(lib)
    cfg_d.volume_L = 3.0
    cfg_d.drainage_type = 1
    cfg_d.drainage_thickness_cm = 2.5
    cfg_d.charcoal_thickness_cm = 0.8
    cfg_d.substrate_fracs[:] = [0.25, 0.15, 0.10, 0.30, 0.00, 0.20]
    cfg_d.initial_water_mL = 340.0
    cfg_d.initial_rh = 0.96
    cfg_d.light_pos = 0  # GROW_LAMP
    cfg_d.light_intensity_umol = 100.0
    cfg_d.init_springtails = 0
    cfg_d.init_isopods = 0

    return [
        ("A: Balanced Starter (60d Stable)", cfg_a),
        ("B: Overwatered + No Drainage (Rot)", cfg_b),
        ("C: Direct Window Sun (Overheat)", cfg_c),
        ("D: High Humidity + No Springtails (Mold)", cfg_d),
    ]


def run_all():
    lib = eco.load_ecocore_lib()
    scenarios = build_scenarios(lib)

    fig, axes = plt.subplots(5, 4, figsize=(20, 16), sharex=True)
    results = {}

    for col, (title, cfg) in enumerate(scenarios):
        with eco.EcoSimulation(cfg=cfg, seed=2026) as sim:
            records = []
            events = []
            total_min = 60.0 * 1440.0
            sample_min = 240.0  # every 4 hours
            elapsed = 0.0

            records.append(eco.snapshot_to_record(sim.snapshot()))
            while elapsed < total_min - 1e-9:
                sim.advance(sample_min, max_dt=10.0)
                elapsed += sample_min
                snap = sim.snapshot()
                records.append(eco.snapshot_to_record(snap))
                events.extend(sim.poll_events(64))

            df = eco.to_dataframe(records)
            results[title] = (df, events)

            # Conservation assertion at every sample point
            assert df["conservation_passed"].all(), f"Conservation failed in {title}"
            max_c_err = df["rel_err_carbon"].max()
            max_o_err = df["rel_err_oxygen"].max()
            max_w_err = df["rel_err_water"].max()

            last = df.iloc[-1]
            print(f"\n=== {title} ===")
            print(
                f"Final Day {last['sim_days']:.1f} | Status: {STATUS_NAMES.get(int(last['status']), last['status'])} | "
                f"Living: {int(last['living_plant_count'])}/2 | PlantC: {last['total_plant_carbon_g']:.3f} gC | "
                f"O2: {last['air_o2_frac']*100:.2f}% | CO2: {last['air_co2_ppm']:.0f} ppm | "
                f"T: {last['air_temp_c']:.1f} C | RH: {last['air_rh']*100:.1f}% | "
                f"MoldMax: {last['max_mold_coverage']:.2f} | Springtails: {int(last['springtail_count'])}"
            )
            print(
                f"Max Conservation RelErr -> C: {max_c_err:.2e}, O: {max_o_err:.2e}, H2O: {max_w_err:.2e}"
            )
            for ev in events[:12]:
                ename = EVENT_NAMES.get(ev.type, str(ev.type))
                fluxes = [
                    f"{FLUX_NAMES.get(ev.dominant_flux_ids[k], '?')}({ev.dominant_flux_values[k]:.3g})"
                    for k in range(3)
                    if ev.dominant_flux_ids[k] != 0
                ]
                print(
                    f"  [Day {ev.sim_time_minutes/1440.0:5.2f}] {ename:<18s} val={ev.value:.4g} | top_flux={', '.join(fluxes)}"
                )

            days = df["sim_days"]
            # Row 0: O2 (%) & CO2 (ppm)
            ax0 = axes[0, col]
            ax0.plot(days, df["air_o2_frac"] * 100.0, color="#1f77b4", label="O2 (%)")
            ax0.set_ylabel("O2 (%)" if col == 0 else "")
            ax0.set_ylim(0, 26)
            ax0_r = ax0.twinx()
            ax0_r.plot(days, df["air_co2_ppm"], color="#ff7f0e", alpha=0.8, label="CO2 (ppm)")
            ax0_r.set_ylabel("CO2 (ppm)" if col == 3 else "")
            ax0.set_title(title, fontsize=11, fontweight="bold")
            if col == 0:
                ax0.legend(loc="upper left", fontsize=8)
                ax0_r.legend(loc="upper right", fontsize=8)

            # Row 1: Temp (C) & RH (%)
            ax1 = axes[1, col]
            ax1.plot(days, df["air_temp_c"], color="#d62728", label="Temp (C)")
            ax1.set_ylabel("Temp (C)" if col == 0 else "")
            ax1.set_ylim(10, 56)
            ax1_r = ax1.twinx()
            ax1_r.plot(days, df["air_rh"] * 100.0, color="#17becf", alpha=0.8, label="RH (%)")
            ax1_r.set_ylim(30, 105)
            ax1_r.set_ylabel("RH (%)" if col == 3 else "")

            # Row 2: Plant Biomass (gC) & Living Count
            ax2 = axes[2, col]
            ax2.plot(days, df["total_plant_carbon_g"], color="#2ca02c", label="Plant C (g)")
            ax2.set_ylabel("Plant C (g)" if col == 0 else "")
            ax2_r = ax2.twinx()
            ax2_r.plot(days, df["living_plant_count"], color="#8c564b", linestyle="--", label="Alive")
            ax2_r.set_ylim(-0.2, 2.5)
            ax2_r.set_ylabel("Alive" if col == 3 else "")

            # Row 3: Mold Coverage & Springtails
            ax3 = axes[3, col]
            ax3.plot(days, df["mean_mold_coverage"], color="#9467bd", label="Mean Mold")
            ax3.plot(days, df["max_mold_coverage"], color="#e377c2", linestyle=":", label="Max Mold")
            ax3.set_ylabel("Mold Cov" if col == 0 else "")
            ax3.set_ylim(-0.05, 1.05)
            ax3_r = ax3.twinx()
            ax3_r.plot(days, df["springtail_count"], color="#7f7f7f", label="Springtails")
            ax3_r.set_ylabel("Springtails" if col == 3 else "")

            # Row 4: Soil WFPS & Toxin
            ax4 = axes[4, col]
            ax4.plot(days, df["mean_soil_wfps"], color="#1f77b4", label="Mean WFPS")
            ax4.set_ylabel("WFPS" if col == 0 else "")
            ax4.set_ylim(0, 1.05)
            ax4.set_xlabel("Simulated Days")
            ax4_r = ax4.twinx()
            ax4_r.plot(days, df["mean_soil_tox_gC"] * 1000.0, color="#bcbd22", label="Tox (mgC/cell)")
            ax4_r.set_ylabel("Toxin (mgC)" if col == 3 else "")

    out_dir = os.path.join(os.path.dirname(__file__), "outputs")
    os.makedirs(out_dir, exist_ok=True)
    out_path = os.path.join(out_dir, "scenarios_abcd.png")
    fig.tight_layout()
    fig.savefig(out_path, dpi=150)
    print(f"\nSaved plot to {out_path}")

    # Emergent behavior assertions
    df_a = results["A: Balanced Starter (60d Stable)"][0]
    df_b = results["B: Overwatered + No Drainage (Rot)"][0]
    df_c = results["C: Direct Window Sun (Overheat)"][0]
    df_d = results["D: High Humidity + No Springtails (Mold)"][0]

    assert df_a.iloc[-1]["living_plant_count"] == 2, "Scenario A should keep both plants alive"
    assert df_a.iloc[-1]["status"] == 0, f"Scenario A should end HEALTHY, got {df_a.iloc[-1]['status']}"
    assert df_b.iloc[-1]["status"] == 3, f"Scenario B should COLLAPSE, got {df_b.iloc[-1]['status']}"
    assert df_c.iloc[-1]["status"] == 3, f"Scenario C should COLLAPSE, got {df_c.iloc[-1]['status']}"
    assert df_c["air_temp_c"].max() > 44.0, "Scenario C should overheat > 44C"
    assert df_d["mean_mold_coverage"].max() > 0.35, (
        f"Scenario D should experience mold outbreak, got max={df_d['mean_mold_coverage'].max():.3f}"
    )
    assert df_d["mean_mold_coverage"].max() > df_a["mean_mold_coverage"].max() * 3.0, (
        "Scenario D mold must significantly exceed Scenario A"
    )
    print("ALL 4 EMERGENT SCENARIO ASSERTIONS PASSED.")


if __name__ == "__main__":
    run_all()
