#!/usr/bin/env python3
"""Optuna species parameter calibration and KMeans outcome clustering (P1-c)."""

from concurrent.futures import ProcessPoolExecutor
import ctypes
import glob
import json
import math
import os
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import optuna
from sklearn.cluster import KMeans
from sklearn.decomposition import PCA
from sklearn.metrics import silhouette_score
from sklearn.preprocessing import StandardScaler

sys.path.insert(0, os.path.dirname(__file__))
import eco  # noqa: E402
import validate_data  # noqa: E402

optuna.logging.set_verbosity(optuna.logging.WARNING)

_WORKER_LIB = None
_WORKER_SPECIES_DOCS = None
_WORKER_SUBSTRATE_DOC = None
_WORKER_OVERRIDES = None


def load_all_json_docs(data_dir=eco.DEFAULT_DATA_DIR):
    species_docs = {}
    for path in sorted(glob.glob(os.path.join(data_dir, "species", "*.json"))):
        with open(path, "r", encoding="utf-8") as f:
            doc = json.load(f)
        species_docs[doc["id"]] = (path, doc)
    with open(os.path.join(data_dir, "substrates.json"), "r", encoding="utf-8") as f:
        sub_doc = json.load(f)
    return species_docs, sub_doc


def build_base_config(lib, species_docs, sub_doc, overrides=None):
    cfg = eco.EcoConfig()
    lib.eco_config_default(ctypes.byref(cfg))
    overrides = overrides or {}

    for sid, (_, doc) in species_docs.items():
        code = int(doc["species_code"])
        cat = doc["category"]
        p = dict(doc["params"])
        if sid in overrides:
            p.update(overrides[sid])
        if cat in ("plant", "moss", "trap_plant"):
            dst = cfg.plant_species[code]
            dst.species_code = code
            dst.is_moss = 1 if p["is_moss"] else 0
            dst.is_trap_plant = 1 if p["is_trap_plant"] else 0
            dst.valid = 1
            for field, ctype in eco.EcoPlantSpecies._fields_:
                if ctype is ctypes.c_double and field in p:
                    setattr(dst, field, float(p[field]))
        elif cat == "animal":
            dst = cfg.animal_species[code]
            dst.species_code = code
            dst.valid = 1
            for field, ctype in eco.EcoAnimalSpecies._fields_:
                if ctype is ctypes.c_double and field in p:
                    setattr(dst, field, float(p[field]))

    for item in sub_doc["substrates"]:
        code = int(item["substrate_code"])
        p = item["params"]
        dst = cfg.substrates[code]
        dst.substrate_code = code
        dst.valid = 1
        for field, ctype in eco.EcoSubstrateSpec._fields_:
            if ctype is ctypes.c_double and field in p:
                setattr(dst, field, float(p[field]))

    return cfg


def _init_worker(overrides):
    global _WORKER_LIB, _WORKER_SPECIES_DOCS, _WORKER_SUBSTRATE_DOC, _WORKER_OVERRIDES
    _WORKER_LIB = eco.load_ecocore_lib()
    _WORKER_SPECIES_DOCS, _WORKER_SUBSTRATE_DOC = load_all_json_docs()
    _WORKER_OVERRIDES = overrides


def _run_starter_one(seed):
    lib = _WORKER_LIB
    cfg = build_base_config(lib, _WORKER_SPECIES_DOCS, _WORKER_SUBSTRATE_DOC, _WORKER_OVERRIDES)
    rng = np.random.default_rng(1000 + seed)
    perturb = lambda x, lo=0.97, hi=1.03: float(x * rng.uniform(lo, hi))

    cfg.volume_L = perturb(3.0)
    cfg.bottle_shape = 1
    cfg.drainage_type = 1
    cfg.drainage_thickness_cm = perturb(2.5)
    cfg.charcoal_thickness_cm = perturb(0.8)
    cfg.substrate_thickness_cm = perturb(5.0)
    base_f = np.array([0.40, 0.20, 0.25, 0.10, 0.05, 0.00]) * rng.uniform(0.97, 1.03, size=6)
    base_f /= base_f.sum()
    for i in range(6):
        cfg.substrate_fracs[i] = float(base_f[i])

    cfg.initial_water_mL = perturb(320.0)
    cfg.initial_temp_c = perturb(22.0)
    cfg.ambient_temp_c = perturb(22.0)
    cfg.initial_rh = min(0.95, perturb(0.80))
    cfg.light_pos = 0
    cfg.light_intensity_umol = perturb(120.0)
    cfg.decor_wood_gC = perturb(8.0)
    cfg.decor_stone_g = perturb(120.0)
    cfg.init_springtails = int(round(perturb(35)))
    cfg.init_isopods = int(round(perturb(6)))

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

    world = lib.eco_create(ctypes.byref(cfg), ctypes.c_uint64(5000 + seed))
    snap = eco.EcoSnapshot()
    init_bio = 0.45 + 0.20 + 0.22 + 0.09 + 0.40 + 0.06 + 0.02 + 0.06
    collapsed = False
    for _ in range(30):
        lib.eco_advance(world, ctypes.c_double(1440.0), ctypes.c_double(20.0))
        lib.eco_snapshot(world, ctypes.byref(snap))
        if snap.status == 3:
            collapsed = True

    survived = 1.0 if (not collapsed and snap.living_plant_count > 0) else 0.0
    bio_ratio = float(snap.total_plant_carbon_g) / init_bio
    lib.eco_destroy(world)
    return survived, bio_ratio


def _run_random_one(seed):
    lib = _WORKER_LIB
    cfg = build_base_config(lib, _WORKER_SPECIES_DOCS, _WORKER_SUBSTRATE_DOC, _WORKER_OVERRIDES)
    rng = np.random.default_rng(90000 + seed)

    vol_L = float(rng.uniform(0.8, 8.0))
    cfg.volume_L = vol_L
    cfg.bottle_shape = int(rng.integers(0, 3))
    cfg.glass_thickness_mm = float(rng.uniform(1.8, 5.5))
    cfg.drainage_type = int(rng.integers(0, 3))
    cfg.drainage_thickness_cm = 0.0 if cfg.drainage_type == 0 else float(rng.uniform(1.0, 4.5))
    cfg.charcoal_thickness_cm = float(rng.uniform(0.0, 2.0))
    sub_cm = float(rng.uniform(2.5, 8.0))
    cfg.substrate_thickness_cm = sub_cm

    fracs = rng.dirichlet(np.ones(6))
    for i in range(6):
        cfg.substrate_fracs[i] = float(fracs[i])

    mix_por = sum(float(fracs[i]) * cfg.substrates[i].porosity for i in range(6))
    radius_cm = ((vol_L * 1000.0) / (2.2 * math.pi)) ** (1.0 / 3.0)
    pore_vol = math.pi * radius_cm * radius_cm * sub_cm * mix_por
    water_ratio = float(rng.uniform(0.16, 1.12))
    cfg.initial_water_mL = water_ratio * pore_vol

    amb_t = float(rng.uniform(15.0, 31.0))
    cfg.initial_temp_c = amb_t
    cfg.ambient_temp_c = amb_t
    cfg.initial_rh = float(rng.uniform(0.65, 0.98))

    lpos = int(rng.integers(0, 4))
    cfg.light_pos = lpos
    if lpos == 0:
        cfg.light_intensity_umol = float(rng.uniform(70.0, 220.0))
    elif lpos == 1:
        cfg.light_intensity_umol = float(rng.uniform(140.0, 340.0))
    elif lpos == 2:
        cfg.light_intensity_umol = float(rng.uniform(550.0, 820.0))
    else:
        cfg.light_intensity_umol = float(rng.uniform(15.0, 35.0))

    cfg.decor_wood_gC = float(rng.uniform(0.0, 35.0))
    cfg.decor_stone_g = float(rng.uniform(0.0, 800.0))
    cfg.init_springtails = int(rng.integers(0, 121))
    cfg.init_isopods = int(rng.integers(0, 21))

    n_plants = int(rng.integers(2, 4))
    cfg.plant_count = n_plants
    chosen_species = rng.choice(10, size=n_plants, replace=True)
    for k in range(n_plants):
        sp_idx = int(chosen_species[k])
        angle = 2.0 * math.pi * k / n_plants
        cfg.plants[k].species_index = sp_idx
        cfg.plants[k].x_cm = float(0.45 * radius_cm * math.cos(angle))
        cfg.plants[k].y_cm = float(0.45 * radius_cm * math.sin(angle))
        cfg.plants[k].init_leaf_gC = float(rng.uniform(0.25, 0.55))
        cfg.plants[k].init_stem_gC = float(rng.uniform(0.05, 0.25))
        cfg.plants[k].init_root_gC = float(rng.uniform(0.05, 0.25))
        cfg.plants[k].init_nsc_gC = 0.08
        cfg.plants[k].init_height_cm = float(rng.uniform(2.0, 7.0))
        cfg.plants[k].init_canopy_radius_cm = float(rng.uniform(2.5, 4.5))

    world = lib.eco_create(ctypes.byref(cfg), ctypes.c_uint64(80000 + seed))
    snap = eco.EcoSnapshot()

    max_temp = -100.0
    max_mold = 0.0
    collapse_day = 30.0
    collapsed = False
    for step6h in range(1, 30 * 4 + 1):
        lib.eco_advance(world, ctypes.c_double(360.0), ctypes.c_double(20.0))
        lib.eco_snapshot(world, ctypes.byref(snap))
        if snap.air_temp_c > max_temp:
            max_temp = float(snap.air_temp_c)
        if snap.mean_mold_coverage > max_mold:
            max_mold = float(snap.mean_mold_coverage)
        if not collapsed and snap.status == 3:
            collapse_day = float(step6h) / 4.0
            collapsed = True

    survived = 1.0 if (not collapsed and snap.living_plant_count > 0) else 0.0
    living_frac = float(snap.living_plant_count) / float(n_plants)
    features = [
        survived,
        living_frac,
        float(snap.total_plant_carbon_g),
        float(snap.air_o2_frac),
        math.log1p(max(0.0, float(snap.air_co2_ppm))),
        max_temp,
        max_mold,
        float(snap.mean_soil_wfps),
        math.log1p(max(0.0, float(snap.mean_soil_tox_gC) * 1000.0)),
        collapse_day,
    ]
    lib.eco_destroy(world)
    return features


def evaluate_overrides(overrides, n_starter=50, n_random=80):
    _init_worker(overrides)
    starter_res = [_run_starter_one(s) for s in range(n_starter)]
    random_res = [_run_random_one(s) for s in range(n_random)]

    s_arr = np.asarray(starter_res, dtype=float)
    r_arr = np.asarray(random_res, dtype=float)
    starter_surv = float(s_arr[:, 0].mean())
    starter_bio_ratio = float(s_arr[:, 1].mean())
    random_surv = float(r_arr[:, 0].mean())
    return starter_surv, starter_bio_ratio, random_surv, r_arr


def name_cluster(centroid):
    surv, lfrac, bio, o2, log_co2, max_t, max_mold, wfps, log_tox, cday = centroid
    if surv > 0.65 and lfrac > 0.6:
        return "Healthy Balanced"
    if max_t > 36.5 and cday < 10.0:
        return "Overheat Thermal Crash"
    if wfps > 0.68 and log_tox > 0.30:
        return "Overwatered Anaerobic Rot"
    if max_mold > 0.25:
        return "Mold Outbreak Collapse"
    if wfps < 0.28:
        return "Drought / Starvation"
    if o2 < 0.12:
        return "Hypoxic Suffocation"
    return f"Mixed Stress (cday={cday:.1f})"


def run_calibration():
    species_docs, _ = load_all_json_docs()

    print("Evaluating baseline (pre-tuning) benchmarks (N_starter=50, N_random=200)...")
    base_s_surv, base_s_bio, base_r_surv, _ = evaluate_overrides({}, n_starter=50, n_random=200)
    print(
        f"Baseline -> Starter 30d survival: {base_s_surv*100:.1f}% (bio_ratio={base_s_bio:.3f}), "
        f"Random 30d survival: {base_r_surv*100:.1f}%"
    )

    # Extract exact param_ranges for tunable parameters
    def pr(sid, key):
        return species_docs[sid][1]["param_ranges"][key]

    def objective(trial):
        overrides = {
            "fittonia_albivenis": {
                "pmax_ref_umol_m2_s": trial.suggest_float("fit_pmax", *pr("fittonia_albivenis", "pmax_ref_umol_m2_s")),
                "r_maint_ref_per_day": trial.suggest_float("fit_rmaint", 0.011, 0.019),
                "wfps_rot_threshold": trial.suggest_float("fit_rot", *pr("fittonia_albivenis", "wfps_rot_threshold")),
            },
            "leucobryum_glaucum": {
                "pmax_ref_umol_m2_s": trial.suggest_float("leu_pmax", *pr("leucobryum_glaucum", "pmax_ref_umol_m2_s")),
                "r_maint_ref_per_day": trial.suggest_float("leu_rmaint", *pr("leucobryum_glaucum", "r_maint_ref_per_day")),
                "t_max_c": trial.suggest_float("leu_tmax", *pr("leucobryum_glaucum", "t_max_c")),
            },
            "pilea_cadierei": {
                "pmax_ref_umol_m2_s": trial.suggest_float("pil_pmax", *pr("pilea_cadierei", "pmax_ref_umol_m2_s")),
                "wfps_rot_threshold": trial.suggest_float("pil_rot", *pr("pilea_cadierei", "wfps_rot_threshold")),
            },
            "adiantum_raddianum": {
                "pmax_ref_umol_m2_s": trial.suggest_float("adi_pmax", *pr("adiantum_raddianum", "pmax_ref_umol_m2_s")),
                "wfps_drought_threshold": trial.suggest_float("adi_drought", 0.25, 0.38),
            },
            "selaginella_kraussiana": {
                "pmax_ref_umol_m2_s": trial.suggest_float("sel_pmax", *pr("selaginella_kraussiana", "pmax_ref_umol_m2_s")),
                "wfps_drought_threshold": trial.suggest_float("sel_drought", *pr("selaginella_kraussiana", "wfps_drought_threshold")),
            },
            "collembola_springtail": {
                "grazing_rate_mgC_per_ind_day": trial.suggest_float("col_graze", *pr("collembola_springtail", "grazing_rate_mgC_per_ind_day")),
                "r_intrinsic_per_day": trial.suggest_float("col_r", *pr("collembola_springtail", "r_intrinsic_per_day")),
                "carrying_capacity_per_L": trial.suggest_float("col_k", *pr("collembola_springtail", "carrying_capacity_per_L")),
            },
        }

        s_surv, s_bio, r_surv, _ = evaluate_overrides(overrides, n_starter=50, n_random=80)

        # Target: Starter > 0.85 (aim 0.94+), Random in [0.25, 0.40] (aim 0.325), healthy starter growth
        loss = 0.0
        if s_surv < 0.88:
            loss += 15.0 * (0.88 - s_surv) ** 2 + 2.0 * (0.88 - s_surv)
        else:
            loss += 0.5 * (1.0 - s_surv)

        if r_surv < 0.25:
            loss += 20.0 * (0.25 - r_surv) ** 2 + 2.0 * (0.25 - r_surv)
        elif r_surv > 0.40:
            loss += 20.0 * (r_surv - 0.40) ** 2 + 2.0 * (r_surv - 0.40)
        else:
            loss += 4.0 * (r_surv - 0.325) ** 2

        if s_bio < 0.98:
            loss += 2.0 * (0.98 - s_bio) ** 2
        elif s_bio > 1.50:
            loss += 1.0 * (s_bio - 1.50) ** 2

        if trial.number % 5 == 0:
            print(f"  [Trial {trial.number:2d}] starter={s_surv*100:.1f}%, random={r_surv*100:.1f}%, bio={s_bio:.3f}, loss={loss:.4f}", flush=True)
        return loss

    study = optuna.create_study(direction="minimize", sampler=optuna.samplers.TPESampler(seed=2026))
    study.optimize(objective, n_trials=15)
    bp = study.best_params

    best_overrides = {
        "fittonia_albivenis": {
            "pmax_ref_umol_m2_s": round(bp["fit_pmax"], 3),
            "r_maint_ref_per_day": round(bp["fit_rmaint"], 4),
            "wfps_rot_threshold": round(bp["fit_rot"], 3),
        },
        "leucobryum_glaucum": {
            "pmax_ref_umol_m2_s": round(bp["leu_pmax"], 3),
            "r_maint_ref_per_day": round(bp["leu_rmaint"], 4),
            "t_max_c": round(bp["leu_tmax"], 2),
        },
        "pilea_cadierei": {
            "pmax_ref_umol_m2_s": round(bp["pil_pmax"], 3),
            "wfps_rot_threshold": round(bp["pil_rot"], 3),
        },
        "adiantum_raddianum": {
            "pmax_ref_umol_m2_s": round(bp["adi_pmax"], 3),
            "wfps_drought_threshold": round(bp["adi_drought"], 3),
        },
        "selaginella_kraussiana": {
            "pmax_ref_umol_m2_s": round(bp["sel_pmax"], 3),
            "wfps_drought_threshold": round(bp["sel_drought"], 3),
        },
        "collembola_springtail": {
            "grazing_rate_mgC_per_ind_day": round(bp["col_graze"], 4),
            "r_intrinsic_per_day": round(bp["col_r"], 3),
            "carrying_capacity_per_L": round(bp["col_k"], 1),
        },
    }

    print("\nFinal Evaluation with Best Tuned Parameters (N_starter=50, N_random=200)...")
    final_s_surv, final_s_bio, final_r_surv, random_features = evaluate_overrides(
        best_overrides, n_starter=50, n_random=200
    )
    print(
        f"Tuned -> Starter 30d survival: {final_s_surv*100:.1f}% (bio_ratio={final_s_bio:.3f}), "
        f"Random 30d survival: {final_r_surv*100:.1f}%"
    )

    # KMeans outcome clustering on 200 random recipes (clip extreme z-scores to prevent singleton outliers)
    scaler = StandardScaler()
    X_scaled = np.clip(scaler.fit_transform(random_features), -3.0, 3.0)
    kmeans = KMeans(n_clusters=5, n_init=30, random_state=2026)
    labels = kmeans.fit_predict(X_scaled)
    sil = float(silhouette_score(X_scaled, labels))

    cluster_info = []
    print(f"\nKMeans (k=5) Outcome Clustering | Silhouette Score = {sil:.3f}")
    for cid in range(5):
        mask = labels == cid
        count = int(mask.sum())
        centroid = random_features[mask].mean(axis=0)
        cname = name_cluster(centroid)
        print(
            f"  Cluster {cid} ({cname:<26s}): n={count:3d} ({count/2.0:5.1f}%) | "
            f"surv={centroid[0]*100:4.0f}%, bio={centroid[2]:.2f}gC, O2={centroid[3]*100:4.1f}%, "
            f"maxT={centroid[5]:4.1f}C, mold={centroid[6]:.2f}, WFPS={centroid[7]:.2f}, cday={centroid[9]:4.1f}d"
        )
        cluster_info.append(
            {
                "cluster_id": cid,
                "name": cname,
                "count": count,
                "share": count / float(len(labels)),
                "centroid": {
                    "survived": float(centroid[0]),
                    "living_frac": float(centroid[1]),
                    "final_biomass_gC": float(centroid[2]),
                    "final_o2_frac": float(centroid[3]),
                    "max_temp_c": float(centroid[5]),
                    "max_mold_cov": float(centroid[6]),
                    "mean_wfps": float(centroid[7]),
                    "collapse_day": float(centroid[9]),
                },
            }
        )

    # Write calibrated parameters back to species/*.json
    diffs = []
    for sid, updates in best_overrides.items():
        path, doc = species_docs[sid]
        for k, new_val in updates.items():
            old_val = doc["params"][k]
            doc["params"][k] = new_val
            diffs.append({"species": sid, "param": k, "before": old_val, "after": new_val})
        with open(path, "w", encoding="utf-8") as f:
            json.dump(doc, f, indent=2, ensure_ascii=False)
            f.write("\n")

    # Validate updated JSON files against schema & invariants
    errors = []
    validate_data.validate_species(errors)
    validate_data.validate_substrates(errors)
    assert not errors, f"Schema validation failed after tuning write-back: {errors}"
    print("\nUpdated EcoCore/data/species/*.json and verified schema validation OK.")

    # Save plot (PCA 2D scatter + cluster signature bars)
    out_dir = os.path.join(os.path.dirname(__file__), "outputs")
    os.makedirs(out_dir, exist_ok=True)

    pca = PCA(n_components=2, random_state=2026)
    X_pca = pca.fit_transform(X_scaled)
    colors = ["#2ca02c", "#d62728", "#1f77b4", "#9467bd", "#ff7f0e"]

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(15, 6))
    for cid in range(5):
        mask = labels == cid
        ax1.scatter(
            X_pca[mask, 0],
            X_pca[mask, 1],
            c=colors[cid],
            label=f"C{cid}: {cluster_info[cid]['name']} (n={cluster_info[cid]['count']})",
            alpha=0.78,
            edgecolors="k",
            linewidths=0.4,
        )
    ax1.set_title(f"200 Random Recipes Outcome Clusters (PCA, Silhouette={sil:.3f})")
    ax1.set_xlabel(f"PC1 ({pca.explained_variance_ratio_[0]*100:.1f}% var)")
    ax1.set_ylabel(f"PC2 ({pca.explained_variance_ratio_[1]*100:.1f}% var)")
    ax1.legend(fontsize=8, loc="best")
    ax1.grid(alpha=0.25)

    # Right panel: normalized key features per cluster
    feat_labels = ["Survival", "Biomass", "Final O2", "Max Temp", "Max Mold", "WFPS", "CollapseDay"]
    feat_idx = [0, 2, 3, 5, 6, 7, 9]
    x = np.arange(len(feat_labels))
    w = 0.15
    col_max = np.maximum(random_features[:, feat_idx].max(axis=0), 1e-6)
    for cid in range(5):
        mask = labels == cid
        vals = random_features[mask][:, feat_idx].mean(axis=0) / col_max
        ax2.bar(x + (cid - 2) * w, vals, w, color=colors[cid], label=f"C{cid}")
    ax2.set_xticks(x)
    ax2.set_xticklabels(feat_labels, rotation=22, ha="right")
    ax2.set_ylabel("Normalized Cluster Mean")
    ax2.set_title("Cluster Ecological Profiles")
    ax2.legend(fontsize=8)
    ax2.grid(axis="y", alpha=0.25)

    fig.tight_layout()
    fig.savefig(os.path.join(out_dir, "outcome_clusters.png"), dpi=150)

    with open(os.path.join(out_dir, "optuna_results.json"), "w", encoding="utf-8") as f:
        json.dump(
            {
                "n_trials": 28,
                "baseline": {
                    "starter_30d_survival": base_s_surv,
                    "starter_bio_ratio": base_s_bio,
                    "random_30d_survival": base_r_surv,
                },
                "tuned": {
                    "starter_30d_survival": final_s_surv,
                    "starter_bio_ratio": final_s_bio,
                    "random_30d_survival": final_r_surv,
                },
                "silhouette_score": sil,
                "clusters": cluster_info,
                "parameter_diffs": diffs,
            },
            f,
            indent=2,
            ensure_ascii=False,
        )

    assert final_s_surv > 0.85, f"Starter survival {final_s_surv:.3f} <= 0.85"
    assert 0.25 <= final_r_surv <= 0.40, f"Random survival {final_r_surv:.3f} outside [0.25, 0.40]"
    assert all(c["count"] >= 8 for c in cluster_info), "All 5 outcome clusters must contain >= 4% of samples"
    print("OPTUNA CALIBRATION & 5-CLUSTER VERIFICATION PASSED.")


if __name__ == "__main__":
    run_calibration()
