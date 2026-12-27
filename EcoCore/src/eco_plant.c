#include "eco_internal.h"
#include <math.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

static double clamp_d(double v, double lo, double hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

void eco_plant_pos_to_grid(const eco_world_t* w, double x_cm, double y_cm, int* gx, int* gy) {
    double r = fmax(1.0, w->bottle_radius_cm);
    double nx = (x_cm / (2.0 * r)) + 0.5;
    double ny = (y_cm / (2.0 * r)) + 0.5;
    int ix = (int)floor(nx * ECO_GRID_X);
    int iy = (int)floor(ny * ECO_GRID_Y);
    if (ix < 0) ix = 0;
    if (ix >= ECO_GRID_X) ix = ECO_GRID_X - 1;
    if (iy < 0) iy = 0;
    if (iy >= ECO_GRID_Y) iy = ECO_GRID_Y - 1;
    *gx = ix;
    *gy = iy;
}

static double beta_temp_response(double t, double tmin, double topt, double tmax) {
    if (t <= tmin || t >= tmax) return 0.0;
    if (topt <= tmin || topt >= tmax) return 0.5;
    double a = (topt - tmin) / (tmax - tmin);
    double b = (tmax - topt) / (tmax - tmin);
    double u = (t - tmin) / (tmax - tmin);
    double val = pow(u / a, a) * pow((1.0 - u) / b, b);
    return clamp_d(val, 0.0, 1.0);
}

static double deposit_litter(eco_soil_cell_t* cell, double c_gC, double dpm_rpm_ratio, double cn_ratio, double* n_return_mg) {
    if (c_gC <= 0.0) return 0.0;
    double dpm_frac = dpm_rpm_ratio / (1.0 + dpm_rpm_ratio);
    cell->dpm_gC += c_gC * dpm_frac;
    cell->rpm_gC += c_gC * (1.0 - dpm_frac);
    if (n_return_mg && cn_ratio > 0.0) {
        /* 30% of litter N is rapidly mineralizable into mineral N pool */
        double n_mg = 0.30 * (c_gC * 1000.0) / cn_ratio;
        *n_return_mg += n_mg;
    }
    return c_gC;
}

void eco_plant_step(eco_world_t* w, double dt_minutes) {
    if (!w || dt_minutes <= 0.0) return;

    const double dt_sec = dt_minutes * 60.0;
    const double dt_days = dt_minutes / 1440.0;
    const double dry_air_mol = fmax(1e-9, w->n_n2_mol + w->n_o2_mol + w->n_co2_mol);
    const double o2_frac = w->n_o2_mol / dry_air_mol;

    for (int i = 0; i < w->plant_count && i < ECO_MAX_PLANTS; ++i) {
        eco_plant_state_t* p = &w->plants[i];
        if (!p->alive) continue;
        if (p->species_index < 0 || p->species_index >= ECO_MAX_PLANT_SPECIES) continue;
        const eco_plant_species_t* sp = &w->cfg.plant_species[p->species_index];
        if (!sp->valid) continue;

        int gx = 0, gy = 0;
        eco_plant_pos_to_grid(w, p->x_cm, p->y_cm, &gx, &gy);
        eco_soil_cell_t* top_cell = &w->soil[0][gy][gx];
        eco_soil_cell_t* low_cell = &w->soil[1][gy][gx];

        double wfps0 = (top_cell->pore_volume_cm3 > 1e-9)
                     ? clamp_d(top_cell->water_g / top_cell->pore_volume_cm3, 0.0, 1.0) : 0.0;
        double wfps1 = (low_cell->pore_volume_cm3 > 1e-9)
                     ? clamp_d(low_cell->water_g / low_cell->pore_volume_cm3, 0.0, 1.0) : 0.0;
        double wfps_root = sp->is_moss ? wfps0 : (0.55 * wfps0 + 0.45 * wfps1);

        double local_tox = sp->is_moss ? top_cell->tox_gC : (top_cell->tox_gC + low_cell->tox_gC);
        double local_n_mg = top_cell->mineral_n_mg + low_cell->mineral_n_mg;
        double local_mold_cov = clamp_d(w->mold_gC[gy][gx] / 0.0020, 0.0, 1.0);

        /* 1. Environmental modifiers */
        double f_T = beta_temp_response(w->air_temp_c, sp->t_min_c, sp->t_opt_c, sp->t_max_c);

        double co2_ppm = (w->n_co2_mol / dry_air_mol) * 1e6;
        double gamma = sp->co2_comp_ppm;
        double kc = sp->co2_kc_ppm;
        double f_co2_ref = (420.0 - gamma) / (420.0 - gamma + kc);
        double f_co2 = 0.0;
        if (co2_ppm > gamma && f_co2_ref > 1e-9) {
            f_co2 = ((co2_ppm - gamma) / (co2_ppm - gamma + kc)) / f_co2_ref;
            f_co2 = clamp_d(f_co2, 0.0, 1.8);
        }

        double f_W = 1.0;
        if (wfps_root < sp->wfps_drought_threshold) {
            f_W = clamp_d(wfps_root / fmax(0.02, sp->wfps_drought_threshold), 0.0, 1.0);
        } else if (wfps_root > sp->wfps_rot_threshold) {
            double excess = (wfps_root - sp->wfps_rot_threshold) / fmax(0.05, 1.0 - sp->wfps_rot_threshold);
            f_W = clamp_d(1.0 - 0.85 * excess, 0.05, 1.0);
        }

        double cell_vol_L = (w->cell_area_cm2 * w->cfg.substrate_thickness_cm) / 1000.0;
        double k_n_mg = sp->n_demand_mg_per_gC * 0.12 * fmax(0.05, cell_vol_L * 10.0);
        double f_N = local_n_mg / (local_n_mg + k_n_mg);
        f_N = clamp_d(f_N, 0.20, 1.0);

        /* 2. Gross Photosynthesis (Non-rectangular hyperbola, umol CO2 / m2 / s) */
        double leaf_area_cm2 = p->leaf_gC * sp->sla_cm2_per_gC;
        double canopy_area_cm2 = fmax(2.0, M_PI * p->canopy_radius_cm * p->canopy_radius_cm);
        double lai_self = leaf_area_cm2 / canopy_area_cm2;
        double la_eff_m2 = (canopy_area_cm2 * 1e-4) * ((1.0 - exp(-0.6 * lai_self)) / 0.6);

        double p_max = sp->pmax_ref_umol_m2_s * f_T * f_co2 * f_W * f_N * clamp_d(p->health, 0.15, 1.0);
        double alpha_i = sp->alpha_quantum_yield * p->intercepted_par;
        double theta = clamp_d(sp->theta_curvature, 0.1, 0.99);

        double pg_umol_m2_s = 0.0;
        if (p_max > 1e-9 && alpha_i > 1e-9) {
            double sum_term = alpha_i + p_max;
            double disc = fmax(0.0, sum_term * sum_term - 4.0 * theta * alpha_i * p_max);
            pg_umol_m2_s = (sum_term - sqrt(disc)) / (2.0 * theta);
        }

        double req_co2_mol = pg_umol_m2_s * 1e-6 * la_eff_m2 * dt_sec;
        /* Prevent overshooting CO2 compensation point in a single step */
        double n_gamma_mol = (gamma * 1e-6) * dry_air_mol;
        double avail_co2_mol = fmax(0.0, w->n_co2_mol - n_gamma_mol);
        if (req_co2_mol > avail_co2_mol) {
            /* Smooth relaxation toward compensation point */
            req_co2_mol = avail_co2_mol * (1.0 - exp(-req_co2_mol / fmax(1e-12, avail_co2_mol)));
        }

        eco_soil_cell_t* water_src = (top_cell->water_g >= low_cell->water_g) ? top_cell : low_cell;
        double fixed_gC = eco_rxn_photosynthesis(w, water_src, req_co2_mol);
        p->nsc_gC += fixed_gC;
        w->step_flux[ECO_FLUX_PHOTOSYNTHESIS] += fixed_gC;

        /* 3. Maintenance respiration (Q10) */
        double q10_factor = pow(sp->q10_resp, (w->air_temp_c - 20.0) / 10.0);
        double resp_pool = p->leaf_gC + p->root_gC + 0.35 * p->stem_gC;
        double maint_req_gC = resp_pool * sp->r_maint_ref_per_day * q10_factor * dt_days;

        double resp_from_nsc = eco_rxn_aerobic_resp(w, &w->n_o2_mol, &top_cell->water_g, maint_req_gC, &p->nsc_gC);
        double rem_maint = maint_req_gC - resp_from_nsc;
        double resp_from_leaf = 0.0;
        if (rem_maint > 1e-12 && p->leaf_gC > 1e-6) {
            resp_from_leaf = eco_rxn_aerobic_resp(w, &w->n_o2_mol, &top_cell->water_g, rem_maint, &p->leaf_gC);
        }
        w->step_flux[ECO_FLUX_PLANT_RESPIRATION] += resp_from_nsc + resp_from_leaf;

        /* 4. Growth & Biomass Allocation */
        double struct_c = p->leaf_gC + p->stem_gC + p->root_gC;
        double target_nsc = 0.08 * fmax(0.05, struct_c);
        if (p->nsc_gC > target_nsc && p->health > 0.25) {
            double excess_nsc = p->nsc_gC - target_nsc;
            double max_alloc_rate = 0.12 * struct_c * dt_days;
            double nsc_used_budget = fmin(excess_nsc, max_alloc_rate);
            double growth_eff = clamp_d(sp->growth_eff, 0.5, 0.9);
            double resp_cost = nsc_used_budget * (1.0 - growth_eff);
            double actual_resp = eco_rxn_aerobic_resp(w, &w->n_o2_mol, &top_cell->water_g, resp_cost, &p->nsc_gC);
            w->step_flux[ECO_FLUX_PLANT_RESPIRATION] += actual_resp;

            double bio_gain = (growth_eff < 0.999) ? (actual_resp * growth_eff / (1.0 - growth_eff)) : 0.0;
            bio_gain = fmin(bio_gain, p->nsc_gC);
            if (bio_gain > 0.0) {
                p->nsc_gC -= bio_gain;

                double a_leaf = sp->alloc_leaf;
                double a_stem = sp->alloc_stem;
                double a_root = sp->alloc_root;
                /* If already near bottle ceiling or max height, divert stem growth into leaf/root */
                double max_h = fmin(sp->max_height_cm, 0.85 * w->bottle_height_cm);
                if (p->height_cm >= max_h) {
                    a_leaf += 0.6 * a_stem;
                    a_root += 0.4 * a_stem;
                    a_stem = 0.0;
                }
                double a_sum = fmax(1e-9, a_leaf + a_stem + a_root);
                p->leaf_gC += bio_gain * (a_leaf / a_sum);
                p->stem_gC += bio_gain * (a_stem / a_sum);
                p->root_gC += bio_gain * (a_root / a_sum);

                double n_need = bio_gain * sp->n_demand_mg_per_gC * 0.2;
                double n_take0 = fmin(top_cell->mineral_n_mg, 0.5 * n_need);
                top_cell->mineral_n_mg -= n_take0;
                double n_take1 = fmin(low_cell->mineral_n_mg, n_need - n_take0);
                low_cell->mineral_n_mg -= n_take1;
            }
        }

        /* 5. Background tissue turnover + stress shedding */
        double turnover_rate = 0.0022 * dt_days;
        double shed_leaf = p->leaf_gC * turnover_rate;
        if (shed_leaf > 0.0 && p->leaf_gC > shed_leaf) {
            p->leaf_gC -= shed_leaf;
            deposit_litter(top_cell, shed_leaf, sp->dpm_rpm_ratio, sp->litter_cn_ratio, &top_cell->mineral_n_mg);
        }

        /* Update allometry (height & canopy radius) */
        double est_height = 2.0 + 18.0 * pow(fmax(0.0, p->stem_gC + 0.3 * p->leaf_gC), 0.55);
        p->height_cm = clamp_d(est_height, 0.5, fmin(sp->max_height_cm, 0.90 * w->bottle_height_cm));
        double est_rad = 1.5 + 8.5 * pow(fmax(0.0, p->leaf_gC), 0.45);
        p->canopy_radius_cm = clamp_d(est_rad, 0.5, fmin(sp->max_canopy_radius_cm, 0.85 * w->bottle_radius_cm));

        /* 6. Stress & Health Dynamics */
        double w_stress = 0.0;
        if (wfps_root > sp->wfps_rot_threshold) {
            w_stress = (wfps_root - sp->wfps_rot_threshold) / fmax(0.04, 1.0 - sp->wfps_rot_threshold);
        } else if (wfps_root < sp->wfps_drought_threshold) {
            w_stress = (sp->wfps_drought_threshold - wfps_root) / fmax(0.04, sp->wfps_drought_threshold);
        }
        w_stress = clamp_d(w_stress, 0.0, 1.0);

        /* Toxin threshold: ~0.0004 gC per column (~30 mgC/L porewater), lethal > 0.0020 gC */
        double tox_stress = clamp_d((local_tox - 0.0004) / 0.0016, 0.0, 1.0);

        double heat_stress = 0.0;
        if (w->air_temp_c > sp->t_max_c) {
            heat_stress = clamp_d((w->air_temp_c - sp->t_max_c) / 6.0, 0.0, 1.0);
        } else if (w->air_temp_c < sp->t_min_c) {
            heat_stress = clamp_d((sp->t_min_c - w->air_temp_c) / 6.0, 0.0, 1.0);
        }

        double light_stress = 0.0;
        double nsc_ratio = p->nsc_gC / fmax(0.02, struct_c);
        if (nsc_ratio < 0.015) {
            light_stress = clamp_d((0.015 - nsc_ratio) / 0.015, 0.0, 1.0) * (1.0 - 0.45 * sp->shade_tolerance);
        }
        /* Photo-oxidative scorch under excessive PAR for shade-adapted flora */
        if (p->intercepted_par > sp->light_sat_umol_m2_s * 1.45) {
            double excess_par = (p->intercepted_par - sp->light_sat_umol_m2_s * 1.45) / fmax(60.0, sp->light_sat_umol_m2_s);
            double scorch = clamp_d(excess_par * (0.45 + 0.75 * sp->shade_tolerance), 0.0, 1.0);
            if (scorch > light_stress) { light_stress = scorch; }
        }

        double mold_stress = clamp_d((local_mold_cov - 0.22) / 0.56, 0.0, 1.0);
        double o2_stress = (o2_frac < 0.155) ? clamp_d((0.155 - o2_frac) / 0.08, 0.0, 1.0) : 0.0;
        double co2_stress = (co2_ppm > 55000.0) ? clamp_d((co2_ppm - 55000.0) / 35000.0, 0.0, 1.0) : 0.0;

        p->water_stress = w_stress;
        p->light_stress = light_stress;
        p->toxin_stress = tox_stress;

        double total_damage_rate = 0.40 * w_stress
                                 + 0.56 * tox_stress
                                 + 0.58 * heat_stress
                                 + 0.24 * light_stress
                                 + 0.36 * mold_stress
                                 + 0.36 * o2_stress
                                 + 0.08 * co2_stress;

        double recovery_rate = 0.055 * (1.0 - clamp_d(w_stress + tox_stress + heat_stress + mold_stress + o2_stress, 0.0, 1.0));
        if (total_damage_rate > 0.015) {
            p->health -= total_damage_rate * dt_days;
        } else {
            p->health += recovery_rate * dt_days;
        }
        p->health = clamp_d(p->health, 0.0, 1.0);

        /* Update root biomass mirrored in soil cells for visual/inventory reporting */
        top_cell->root_gC = 0.0;
        low_cell->root_gC = 0.0;

        /* 7. Plant mortality -> exact transfer to litter pools + necrotic rot shock */
        if (p->health <= 0.001 || (p->leaf_gC + p->stem_gC + p->root_gC + p->nsc_gC) <= 1e-6) {
            double above_c = p->leaf_gC + p->stem_gC + p->nsc_gC;
            double below_c = p->root_gC;
            p->leaf_gC = 0.0;
            p->stem_gC = 0.0;
            p->nsc_gC = 0.0;
            p->root_gC = 0.0;
            p->alive = 0;
            p->health = 0.0;
            p->intercepted_par = 0.0;

            w->rot_burst_gC += above_c;
            deposit_litter(top_cell, above_c, sp->dpm_rpm_ratio, sp->litter_cn_ratio, &top_cell->mineral_n_mg);
            deposit_litter(low_cell, below_c, sp->dpm_rpm_ratio, sp->litter_cn_ratio, &low_cell->mineral_n_mg);
            eco_events_push(w, ECO_EVENT_PLANT_DIED, i, (double)sp->species_code);
        }
    }
}
