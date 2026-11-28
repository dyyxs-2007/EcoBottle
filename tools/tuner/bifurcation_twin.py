#!/usr/bin/env python3
"""Watering bifurcation scan and 1% twin-bottle divergence verification (P1-c)."""

import ctypes
import json
import os
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
import eco  # noqa: E402


def make_bifurcation_config(lib, water_mL):
    cfg = eco.EcoConfig()
    lib.eco_config_default(ctypes.byref(cfg))
    eco.load_data_into_config(cfg)

    cfg.volume_L = 3.0
    cfg.bottle_shape = 1
    cfg.drainage_type = 0  # NONE -> creates sensitive waterlogging tipping point
    cfg.drainage_thickness_cm = 0.0
    cfg.charcoal_thickness_cm = 0.20
    cfg.substrate_thickness_cm = 5.0
    cfg.substrate_fracs[:] = [0.40, 0.20, 0.15, 0.15, 0.05, 0.05]

    cfg.initial_water_mL = float(water_mL)
    cfg.initial_temp_c = 22.0
    cfg.ambient_temp_c = 22.0
    cfg.initial_rh = 0.84
    cfg.light_pos = 0
    cfg.light_intensity_umol = 120.0
    cfg.init_springtails = 30
    cfg.init_isopods = 5

    cfg.plant_count = 2
    cfg.plants[0].species_index = 0  # Fittonia (wfps_rot ~ 0.84)
    cfg.plants[0].x_cm = -1.5
    cfg.plants[0].y_cm = 0.0
    cfg.plants[0].init_leaf_gC = 0.45
    cfg.plants[0].init_stem_gC = 0.20
    cfg.plants[0].init_root_gC = 0.22
    cfg.plants[0].init_nsc_gC = 0.09
    cfg.plants[0].init_height_cm = 5.0
    cfg.plants[0].init_canopy_radius_cm = 3.5

    cfg.plants[1].species_index = 6  # Leucobryum (wfps_rot = 0.90)
    cfg.plants[1].x_cm = 2.0
    cfg.plants[1].y_cm = 1.0
    cfg.plants[1].init_leaf_gC = 0.40
    cfg.plants[1].init_stem_gC = 0.06
    cfg.plants[1].init_root_gC = 0.02
    cfg.plants[1].init_nsc_gC = 0.06
    cfg.plants[1].init_height_cm = 2.0
    cfg.plants[1].init_canopy_radius_cm = 4.0
    return cfg


def eval_endpoint(lib, water_mL, seed=202601, days=60.0):
    cfg = make_bifurcation_config(lib, water_mL)
    w = lib.eco_create(ctypes.byref(cfg), ctypes.c_uint64(seed))
    snap = eco.EcoSnapshot()
    lib.eco_advance(w, ctypes.c_double(days * 1440.0), ctypes.c_double(10.0))
    lib.eco_snapshot(w, ctypes.byref(snap))
    res = {
        "water_mL": float(water_mL),
        "final_biomass_gC": float(snap.total_plant_carbon_g),
        "living_plants": int(snap.living_plant_count),
        "status": int(snap.status),
        "mean_wfps": float(snap.mean_soil_wfps),
        "mean_tox_mgC": float(snap.mean_soil_tox_gC * 1000.0),
        "o2_frac": float(snap.air_o2_frac),
    }
    lib.eco_destroy(w)
    return res


def run_bifurcation():
    lib = eco.load_ecocore_lib()
    waters = np.linspace(100.0, 640.0, 65)
    scan = [eval_endpoint(lib, w_ml) for w_ml in waters]

    # Locate sharpest drop in (living_plants * 2.0 + final_biomass_gC)
    scores = np.array([r["living_plants"] * 2.0 + r["final_biomass_gC"] for r in scan])
    drops = scores[:-1] - scores[1:]
    best_i = int(np.argmax(drops))
    lo_bracket = float(waters[best_i])
    hi_bracket = float(waters[best_i + 1])

    # Binary search to narrow down the 1% twin-bottle tipping point W*
    s_lo = scan[best_i]["status"]
    l_lo = scan[best_i]["living_plants"]
    for _ in range(16):
        mid = 0.5 * (lo_bracket + hi_bracket)
        r_mid = eval_endpoint(lib, mid)
        if r_mid["living_plants"] == l_lo and r_mid["status"] == s_lo:
            lo_bracket = mid
        else:
            hi_bracket = mid

    w_star = 0.5 * (lo_bracket + hi_bracket)
    w_low = w_star * 0.995
    w_high = w_low * 1.010  # exact +1.0% watering difference

    ep_low = eval_endpoint(lib, w_low)
    ep_high = eval_endpoint(lib, w_high)
    # If 0.995..1.005 didn't straddle cleanly, shift slightly right on the edge
    if ep_low["living_plants"] == ep_high["living_plants"] and ep_low["status"] == ep_high["status"]:
        w_low = lo_bracket
        w_high = w_low * 1.010
        ep_low = eval_endpoint(lib, w_low)
        ep_high = eval_endpoint(lib, w_high)

    print(f"Bifurcation scan complete (65 points, 100..640 mL). Tipping point W* ~= {w_star:.2f} mL")
    print(
        f"Twin A (seed=202601, water={w_low:.2f} mL): living={ep_low['living_plants']}/2, "
        f"status={ep_low['status']}, biomass={ep_low['final_biomass_gC']:.3f} gC, WFPS={ep_low['mean_wfps']:.3f}"
    )
    print(
        f"Twin B (seed=202601, water={w_high:.2f} mL, +1.0%): living={ep_high['living_plants']}/2, "
        f"status={ep_high['status']}, biomass={ep_high['final_biomass_gC']:.3f} gC, WFPS={ep_high['mean_wfps']:.3f}"
    )

    # Record 60-day trajectories (every 4 hours) for Twin A & Twin B
    def record_traj(w_ml):
        cfg = make_bifurcation_config(lib, w_ml)
        with eco.EcoSimulation(cfg=cfg, seed=202601) as sim:
            return sim.run_trajectory(days=60.0, dt_minutes=10.0, sample_every_minutes=240.0)

    traj_low = record_traj(w_low)
    traj_high = record_traj(w_high)

    days = np.array([r["sim_days"] for r in traj_low])
    bio_low = np.array([r["total_plant_carbon_g"] for r in traj_low])
    bio_high = np.array([r["total_plant_carbon_g"] for r in traj_high])
    tox_low = np.array([r["mean_soil_tox_gC"] * 1000.0 for r in traj_low])
    tox_high = np.array([r["mean_soil_tox_gC"] * 1000.0 for r in traj_high])
    liv_low = np.array([r["living_plant_count"] for r in traj_low])
    liv_high = np.array([r["living_plant_count"] for r in traj_high])

    div_day = None
    for d, bl, bh, ll, lh in zip(days, bio_low, bio_high, liv_low, liv_high):
        if ll != lh or abs(bl - bh) > 0.15 * max(bl, 0.1):
            div_day = float(d)
            break
    print(f"Twin-bottle divergence detected at Day {div_day:.2f}")

    out_dir = os.path.join(os.path.dirname(__file__), "outputs")
    os.makedirs(out_dir, exist_ok=True)

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(15, 5.8))

    # Left: Bifurcation diagram
    w_arr = [r["water_mL"] for r in scan]
    b_arr = [r["final_biomass_gC"] for r in scan]
    c_arr = ["#2ca02c" if r["living_plants"] == 2 else ("#ff7f0e" if r["living_plants"] == 1 else "#d62728") for r in scan]
    ax1.plot(w_arr, b_arr, color="#555555", alpha=0.5, linewidth=1.2)
    ax1.scatter(w_arr, b_arr, c=c_arr, s=36, zorder=3)
    ax1.axvline(w_star, color="crimson", linestyle="--", linewidth=1.5, label=f"Tipping Point W* = {w_star:.1f} mL")
    ax1.set_xlabel("Initial Watering (mL)")
    ax1.set_ylabel("60-Day Final Plant Biomass (gC)")
    ax1.set_title("Multi-Stability Bifurcation Diagram (Green=2 alive, Orange=1, Red=0)")
    ax1.legend()
    ax1.grid(alpha=0.25)

    # Right: Twin-bottle divergence
    ax2.plot(days, bio_low, color="#2ca02c", linewidth=2.0, label=f"Twin A: {w_low:.2f} mL (Biomass)")
    ax2.plot(days, bio_high, color="#d62728", linewidth=2.0, label=f"Twin B: {w_high:.2f} mL (+1%, Biomass)")
    if div_day is not None:
        ax2.axvline(div_day, color="purple", linestyle=":", linewidth=1.5, label=f"Divergence Day {div_day:.1f}")
    ax2.set_xlabel("Simulated Days")
    ax2.set_ylabel("Total Plant Carbon (gC)")
    ax2.set_title(f"Twin-Bottle Experiment (Same Seed=202601, +1% Watering)")
    ax2_r = ax2.twinx()
    ax2_r.plot(days, tox_low, color="#2ca02c", linestyle="--", alpha=0.6, label="Twin A Toxin (mgC)")
    ax2_r.plot(days, tox_high, color="#d62728", linestyle="--", alpha=0.6, label="Twin B Toxin (mgC)")
    ax2_r.set_ylabel("Mean Soil Toxin (mgC/cell)")
    ax2.legend(loc="upper left", fontsize=8)
    ax2_r.legend(loc="lower right", fontsize=8)
    ax2.grid(alpha=0.25)

    fig.tight_layout()
    fig.savefig(os.path.join(out_dir, "bifurcation_twin.png"), dpi=150)

    with open(os.path.join(out_dir, "bifurcation_results.json"), "w", encoding="utf-8") as f:
        json.dump(
            {
                "tipping_point_mL": w_star,
                "twin_low_mL": w_low,
                "twin_high_mL": w_high,
                "divergence_day": div_day,
                "twin_low_endpoint": ep_low,
                "twin_high_endpoint": ep_high,
                "scan": scan,
            },
            f,
            indent=2,
        )

    assert (ep_low["living_plants"] > ep_high["living_plants"]) or (ep_low["status"] < ep_high["status"]), (
        "Expected 1% twin-bottle pair to diverge into distinct outcomes"
    )
    print("BIFURCATION & TWIN-BOTTLE VERIFICATION PASSED.")


if __name__ == "__main__":
    run_bifurcation()
