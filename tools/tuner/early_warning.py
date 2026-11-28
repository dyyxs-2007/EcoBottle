#!/usr/bin/env python3
"""Critical Slowing Down (CSD) early-warning signal verification (P1-c)."""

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


def make_cfg(lib, overwater_mL=None):
    cfg = eco.EcoConfig()
    lib.eco_config_default(ctypes.byref(cfg))
    eco.load_data_into_config(cfg)

    cfg.volume_L = 3.0
    cfg.bottle_shape = 1
    cfg.light_pos = 0
    cfg.light_intensity_umol = 120.0
    cfg.initial_temp_c = 22.0
    cfg.ambient_temp_c = 22.0
    cfg.init_springtails = 35
    cfg.init_isopods = 6

    if overwater_mL is None:
        # Healthy control
        cfg.drainage_type = 1
        cfg.drainage_thickness_cm = 2.5
        cfg.charcoal_thickness_cm = 0.8
        cfg.substrate_fracs[:] = [0.40, 0.20, 0.25, 0.10, 0.05, 0.00]
        cfg.initial_water_mL = 320.0
        cfg.initial_rh = 0.80
    else:
        # Slow-rot approaching collapse (Fittonia monoculture without drainage -> collapses cleanly in ~20-35 days)
        cfg.drainage_type = 0
        cfg.drainage_thickness_cm = 0.0
        cfg.charcoal_thickness_cm = 0.0
        cfg.substrate_fracs[:] = [0.45, 0.15, 0.05, 0.25, 0.00, 0.10]
        cfg.initial_water_mL = float(overwater_mL)
        cfg.initial_rh = 0.88

    cfg.plant_count = 1 if overwater_mL is not None else 2
    cfg.plants[0].species_index = 0
    cfg.plants[0].x_cm = -1.5
    cfg.plants[0].y_cm = 0.0
    cfg.plants[0].init_leaf_gC = 0.45
    cfg.plants[0].init_stem_gC = 0.20
    cfg.plants[0].init_root_gC = 0.22
    cfg.plants[0].init_nsc_gC = 0.09
    cfg.plants[0].init_height_cm = 5.0
    cfg.plants[0].init_canopy_radius_cm = 3.5

    if cfg.plant_count > 1:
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


def compute_sliding_csd(daily_series, window=7):
    n = len(daily_series)
    var_arr = np.full(n, np.nan)
    ar1_arr = np.full(n, np.nan)
    t_idx = np.arange(window, dtype=float)
    for i in range(window - 1, n):
        seg = daily_series[i - window + 1 : i + 1]
        # Linear detrend to separate oscillatory/slowing fluctuations from smooth slope
        slope, intercept = np.polyfit(t_idx, seg, 1)
        resid = seg - (slope * t_idx + intercept)
        var_arr[i] = float(np.var(resid))
        if np.std(resid[:-1]) > 1e-9 and np.std(resid[1:]) > 1e-9:
            ar1_arr[i] = float(np.corrcoef(resid[:-1], resid[1:])[0, 1])
        else:
            ar1_arr[i] = 0.0
    return var_arr, ar1_arr


def simulate_hourly(lib, cfg, days=45):
    with eco.EcoSimulation(cfg=cfg, seed=2026) as sim:
        recs = sim.run_trajectory(days=float(days), dt_minutes=10.0, sample_every_minutes=60.0)
    df = eco.to_dataframe(recs[1:])  # drop t=0 so len == days * 24
    daily_co2 = df["air_co2_ppm"].values.reshape(days, 24).mean(axis=1)
    daily_crit = df["critical_index"].values.reshape(days, 24).max(axis=1)
    daily_status = df["status"].values.reshape(days, 24).max(axis=1)
    return daily_co2, daily_crit, daily_status


def run_early_warning():
    lib = eco.load_ecocore_lib()

    # Use bifurcation tipping point if available to choose a slow-collapse watering volume
    bif_path = os.path.join(os.path.dirname(__file__), "outputs", "bifurcation_results.json")
    # Use slow-rot waterlogging just above tipping point so full collapse occurs cleanly in ~18-35 days
    rot_water = 595.0
    if os.path.exists(bif_path):
        with open(bif_path, "r", encoding="utf-8") as f:
            bdata = json.load(f)
        rot_water = max(595.0, float(bdata["tipping_point_mL"]) * 1.035)

    days = 40
    h_co2, h_crit, h_stat = simulate_hourly(lib, make_cfg(lib, None), days=days)
    c_co2, c_crit, c_stat = simulate_hourly(lib, make_cfg(lib, rot_water), days=days)

    collapse_days = np.where(c_stat == 3)[0]
    t_collapse = int(collapse_days[0]) + 1 if len(collapse_days) > 0 else days

    h_var, h_ar1 = compute_sliding_csd(h_co2, window=7)
    c_var, c_ar1 = compute_sliding_csd(c_co2, window=7)

    # Compare early baseline (days 7..13, idx 6..12) vs pre-collapse window (7 days leading up to collapse)
    pre_end = max(14, t_collapse - 1)
    early_slice = slice(6, min(13, pre_end))
    late_slice = slice(max(6, pre_end - 7), pre_end)

    early_var = float(np.nanmean(c_var[early_slice]))
    pre_var = float(np.nanmean(c_var[late_slice]))
    early_ar1 = float(np.nanmean(c_ar1[early_slice]))
    pre_ar1 = float(np.nanmean(c_ar1[late_slice]))
    early_crit = float(c_crit[early_slice].mean())
    pre_crit = float(c_crit[late_slice].max())
    healthy_max_crit = float(h_crit.max())

    print(f"Slow-Rot bottle (water={rot_water:.1f} mL) collapses on Day {t_collapse}")
    print(f"  Detrended CO2 Variance -> Early: {early_var:.2e} -> Pre-collapse: {pre_var:.2e}")
    print(f"  Lag-1 Autocorrelation  -> Early: {early_ar1:.3f} -> Pre-collapse: {pre_ar1:.3f}")
    print(f"  Kernel critical_index  -> Early: {early_crit:.3f} -> Pre-collapse max: {pre_crit:.3f} (Healthy max: {healthy_max_crit:.3f})")

    out_dir = os.path.join(os.path.dirname(__file__), "outputs")
    os.makedirs(out_dir, exist_ok=True)
    x_days = np.arange(1, days + 1)

    fig, axes = plt.subplots(4, 1, figsize=(11, 12), sharex=True)
    axes[0].plot(x_days, h_co2, color="#2ca02c", label="Healthy Control")
    axes[0].plot(x_days, c_co2, color="#d62728", label=f"Approaching Collapse ({rot_water:.0f} mL)")
    axes[0].axvline(t_collapse, color="black", linestyle="--", label=f"Collapse Day {t_collapse}")
    axes[0].set_ylabel("Daily Mean CO2 (ppm)")
    axes[0].set_title("Critical Slowing Down Early-Warning Signals Before Collapse")
    axes[0].legend(fontsize=8)
    axes[0].grid(alpha=0.25)

    axes[1].plot(x_days, np.log10(np.maximum(h_var, 1.0)), color="#2ca02c", label="Healthy Control")
    axes[1].plot(x_days, np.log10(np.maximum(c_var, 1.0)), color="#d62728", label="Pre-Collapse")
    axes[1].axvline(t_collapse, color="black", linestyle="--")
    axes[1].set_ylabel("log10(Detrended Var)")
    axes[1].grid(alpha=0.25)

    axes[2].plot(x_days, h_ar1, color="#2ca02c", label="Healthy Control")
    axes[2].plot(x_days, c_ar1, color="#d62728", label="Pre-Collapse")
    axes[2].axvline(t_collapse, color="black", linestyle="--")
    axes[2].set_ylabel("Lag-1 AR(1)")
    axes[2].set_ylim(-0.8, 1.05)
    axes[2].grid(alpha=0.25)

    axes[3].plot(x_days, h_crit, color="#2ca02c", label="Healthy critical_index")
    axes[3].plot(x_days, c_crit, color="#d62728", label="Pre-Collapse critical_index")
    axes[3].axhline(0.55, color="orange", linestyle=":", label="Warning Threshold (0.55)")
    axes[3].axvline(t_collapse, color="black", linestyle="--")
    axes[3].set_ylabel("Kernel critical_index")
    axes[3].set_xlabel("Simulated Days")
    axes[3].set_ylim(-0.05, 1.05)
    axes[3].legend(fontsize=8)
    axes[3].grid(alpha=0.25)

    fig.tight_layout()
    fig.savefig(os.path.join(out_dir, "early_warning.png"), dpi=150)

    with open(os.path.join(out_dir, "early_warning_results.json"), "w", encoding="utf-8") as f:
        json.dump(
            {
                "rot_water_mL": rot_water,
                "collapse_day": t_collapse,
                "early_detrended_var": early_var,
                "pre_collapse_detrended_var": pre_var,
                "early_ar1": early_ar1,
                "pre_collapse_ar1": pre_ar1,
                "early_critical_index": early_crit,
                "pre_collapse_max_critical_index": pre_crit,
                "healthy_max_critical_index": healthy_max_crit,
            },
            f,
            indent=2,
        )

    assert pre_var > early_var, "Detrended CO2 variance must rise ahead of collapse"
    assert pre_crit > healthy_max_crit + 0.15, "Kernel critical_index must clearly rise before collapse"
    print("CRITICAL SLOWING DOWN EARLY-WARNING VERIFICATION PASSED.")


if __name__ == "__main__":
    run_early_warning()
