#!/usr/bin/env python3
"""Sobol global sensitivity analysis for EcoBottle creation parameters (P1-c)."""

from concurrent.futures import ProcessPoolExecutor
import ctypes
import json
import math
import os
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from SALib.analyze import sobol as sobol_analyze
from SALib.sample import sobol as sobol_sample

sys.path.insert(0, os.path.dirname(__file__))
import eco  # noqa: E402


PROBLEM = {
    "num_vars": 13,
    "names": [
        "volume_L",
        "glass_thickness_mm",
        "drainage_thickness_cm",
        "charcoal_thickness_cm",
        "substrate_thickness_cm",
        "organic_rich_share",
        "inorganic_aeration_share",
        "water_pore_ratio",
        "ambient_temp_c",
        "light_intensity_umol",
        "init_springtails",
        "decor_wood_gC",
        "decor_stone_g",
    ],
    "bounds": [
        [0.5, 10.0],
        [1.5, 6.0],
        [0.0, 5.0],
        [0.0, 2.0],
        [2.0, 10.0],
        [0.0, 0.8],
        [0.0, 0.7],
        [0.15, 1.15],
        [14.0, 32.0],
        [20.0, 750.0],
        [0.0, 150.0],
        [0.0, 60.0],
        [0.0, 1500.0],
    ],
}

_WORKER_LIB = None
_BASE_CFG = None


def _init_worker():
    global _WORKER_LIB, _BASE_CFG
    _WORKER_LIB = eco.load_ecocore_lib()
    _BASE_CFG = eco.EcoConfig()
    _WORKER_LIB.eco_config_default(ctypes.byref(_BASE_CFG))
    eco.load_data_into_config(_BASE_CFG)

    # Standard 2-plant community (Fittonia + Pincushion Moss)
    _BASE_CFG.plant_count = 2
    _BASE_CFG.plants[0].species_index = 0
    _BASE_CFG.plants[0].x_cm = -1.5
    _BASE_CFG.plants[0].y_cm = 0.0
    _BASE_CFG.plants[0].init_leaf_gC = 0.45
    _BASE_CFG.plants[0].init_stem_gC = 0.20
    _BASE_CFG.plants[0].init_root_gC = 0.22
    _BASE_CFG.plants[0].init_nsc_gC = 0.09
    _BASE_CFG.plants[0].init_height_cm = 5.0
    _BASE_CFG.plants[0].init_canopy_radius_cm = 3.5

    _BASE_CFG.plants[1].species_index = 6
    _BASE_CFG.plants[1].x_cm = 2.0
    _BASE_CFG.plants[1].y_cm = 1.0
    _BASE_CFG.plants[1].init_leaf_gC = 0.40
    _BASE_CFG.plants[1].init_stem_gC = 0.06
    _BASE_CFG.plants[1].init_root_gC = 0.02
    _BASE_CFG.plants[1].init_nsc_gC = 0.06
    _BASE_CFG.plants[1].init_height_cm = 2.0
    _BASE_CFG.plants[1].init_canopy_radius_cm = 4.0


def _eval_one(args):
    idx, row = args
    lib = _WORKER_LIB
    cfg = eco.EcoConfig()
    ctypes.memmove(ctypes.byref(cfg), ctypes.byref(_BASE_CFG), ctypes.sizeof(eco.EcoConfig))

    (
        vol_L,
        glass_mm,
        drn_cm,
        char_cm,
        sub_cm,
        org_share,
        inorg_share,
        water_ratio,
        amb_t,
        light_umol,
        springtails,
        wood_gC,
        stone_g,
    ) = [float(x) for x in row]

    cfg.volume_L = vol_L
    cfg.glass_thickness_mm = glass_mm
    if drn_cm < 0.5:
        cfg.drainage_type = 0  # NONE
        cfg.drainage_thickness_cm = 0.0
    elif drn_cm < 2.75:
        cfg.drainage_type = 2  # GRAVEL
        cfg.drainage_thickness_cm = drn_cm
    else:
        cfg.drainage_type = 1  # LECA
        cfg.drainage_thickness_cm = drn_cm

    cfg.charcoal_thickness_cm = char_cm
    cfg.substrate_thickness_cm = sub_cm

    # Normalize 6 substrate fractions: [peat, coir, akadama, leaf_mold, sand, forest_soil]
    total_special = org_share + inorg_share
    if total_special > 0.95:
        scale = 0.95 / total_special
        org_share *= scale
        inorg_share *= scale
    base_share = 1.0 - org_share - inorg_share
    fracs = [
        0.65 * base_share,
        0.35 * base_share,
        0.75 * inorg_share,
        0.60 * org_share,
        0.25 * inorg_share,
        0.40 * org_share,
    ]
    for i, f in enumerate(fracs):
        cfg.substrate_fracs[i] = f

    mix_por = sum(fracs[i] * cfg.substrates[i].porosity for i in range(6))
    radius_cm = ((vol_L * 1000.0) / (2.2 * math.pi)) ** (1.0 / 3.0)
    cross_area = math.pi * radius_cm * radius_cm
    pore_vol_cm3 = cross_area * sub_cm * mix_por
    cfg.initial_water_mL = water_ratio * pore_vol_cm3

    cfg.initial_temp_c = amb_t
    cfg.ambient_temp_c = amb_t
    cfg.initial_rh = 0.82
    cfg.light_intensity_umol = light_umol
    if light_umol < 45.0:
        cfg.light_pos = 3  # SHADED
    elif light_umol < 220.0:
        cfg.light_pos = 0  # GROW_LAMP
    elif light_umol < 460.0:
        cfg.light_pos = 1  # WINDOW_INDIRECT
    else:
        cfg.light_pos = 2  # WINDOW_DIRECT

    cfg.init_springtails = int(round(springtails))
    cfg.init_isopods = max(0, int(round(springtails / 6.0)))
    cfg.decor_wood_gC = wood_gC
    cfg.decor_stone_g = stone_g

    world = lib.eco_create(ctypes.byref(cfg), ctypes.c_uint64(10000 + idx))
    snap = eco.EcoSnapshot()

    collapse_day = 60.0
    collapsed = False
    for day in range(1, 61):
        lib.eco_advance(world, ctypes.c_double(1440.0), ctypes.c_double(20.0))
        lib.eco_snapshot(world, ctypes.byref(snap))
        if not collapsed and snap.status == 3:
            collapse_day = float(day)
            collapsed = True

    survived = 1.0 if (not collapsed and snap.living_plant_count > 0) else 0.0
    final_biomass = float(snap.total_plant_carbon_g)
    lib.eco_destroy(world)
    return survived, final_biomass, collapse_day


def run_sobol(n_base=128):
    param_values = sobol_sample.sample(PROBLEM, n_base, calc_second_order=False, seed=2026)
    n_total = len(param_values)
    print(f"Running Sobol sensitivity analysis: N={n_base}, D={PROBLEM['num_vars']}, total runs={n_total}")

    tasks = list(enumerate(param_values))
    with ProcessPoolExecutor(initializer=_init_worker) as pool:
        results = list(pool.map(_eval_one, tasks, chunksize=16))

    arr = np.asarray(results, dtype=float)
    y_surv = arr[:, 0]
    y_bio = arr[:, 1]
    y_cday = arr[:, 2]

    print(
        f"Summary across {n_total} Sobol samples: survival={y_surv.mean()*100:.1f}%, "
        f"mean_biomass={y_bio.mean():.3f} gC, mean_collapse_day={y_cday.mean():.1f} d"
    )

    si_surv = sobol_analyze.analyze(PROBLEM, y_surv, calc_second_order=False, seed=2026)
    si_bio = sobol_analyze.analyze(PROBLEM, y_bio, calc_second_order=False, seed=2026)
    si_cday = sobol_analyze.analyze(PROBLEM, y_cday, calc_second_order=False, seed=2026)

    summary_rows = []
    ineffective = []
    print("\nParameter                | S1_surv | ST_surv | S1_bio  | ST_bio  | S1_cday | ST_cday | Flag")
    print("-" * 96)
    for i, name in enumerate(PROBLEM["names"]):
        s1_s, st_s = float(si_surv["S1"][i]), float(si_surv["ST"][i])
        s1_b, st_b = float(si_bio["S1"][i]), float(si_bio["ST"][i])
        s1_c, st_c = float(si_cday["S1"][i]), float(si_cday["ST"][i])
        max_st = max(st_s, st_b, st_c)
        flag = "INEFFECTIVE (ST<0.01)" if max_st < 0.01 else "active"
        if max_st < 0.01:
            ineffective.append(name)
        print(
            f"{name:<24s} | {s1_s:7.3f} | {st_s:7.3f} | {s1_b:7.3f} | {st_b:7.3f} | {s1_c:7.3f} | {st_c:7.3f} | {flag}"
        )
        summary_rows.append(
            {
                "name": name,
                "S1_survived": s1_s,
                "ST_survived": st_s,
                "S1_biomass": s1_b,
                "ST_biomass": st_b,
                "S1_collapse_day": s1_c,
                "ST_collapse_day": st_c,
                "max_ST": max_st,
                "ineffective": max_st < 0.01,
            }
        )

    out_dir = os.path.join(os.path.dirname(__file__), "outputs")
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "sobol_results.json"), "w", encoding="utf-8") as f:
        json.dump(
            {
                "n_base": n_base,
                "total_runs": n_total,
                "survival_rate": float(y_surv.mean()),
                "mean_biomass_gC": float(y_bio.mean()),
                "mean_collapse_day": float(y_cday.mean()),
                "ineffective_params": ineffective,
                "indices": summary_rows,
            },
            f,
            indent=2,
        )

    # Plot ST grouped bars
    names = PROBLEM["names"]
    x = np.arange(len(names))
    width = 0.26
    fig, ax = plt.subplots(figsize=(14, 6))
    ax.bar(x - width, [r["ST_survived"] for r in summary_rows], width, label="ST (60d Survival)", color="#2ca02c")
    ax.bar(x, [r["ST_biomass"] for r in summary_rows], width, label="ST (Final Biomass)", color="#1f77b4")
    ax.bar(x + width, [r["ST_collapse_day"] for r in summary_rows], width, label="ST (Collapse Day)", color="#ff7f0e")
    ax.axhline(0.01, color="red", linestyle="--", linewidth=1.2, label="ST = 0.01 threshold")
    ax.set_xticks(x)
    ax.set_xticklabels(names, rotation=32, ha="right", fontsize=9)
    ax.set_ylabel("Sobol Total-Order Sensitivity Index (ST)")
    ax.set_title(f"EcoBottle Global Sensitivity Analysis (N={n_base}, {n_total} runs)")
    ax.legend()
    ax.grid(axis="y", alpha=0.25)
    fig.tight_layout()
    fig.savefig(os.path.join(out_dir, "sobol_sensitivity.png"), dpi=150)
    print(f"\nSaved Sobol results & chart to {out_dir}")


if __name__ == "__main__":
    run_sobol(128)
