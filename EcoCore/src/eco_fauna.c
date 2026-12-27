#include "eco_internal.h"
#include <math.h>

static double clamp_d(double v, double lo, double hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static double gaussian_suitability(double x, double xmin, double xopt, double xmax) {
    if (x <= xmin || x >= xmax) return 0.0;
    double spread = (x < xopt) ? fmax(1e-3, xopt - xmin) : fmax(1e-3, xmax - xopt);
    double z = (x - xopt) / spread;
    return exp(-2.2 * z * z);
}

static void step_one_fauna(
    eco_world_t* w,
    const eco_animal_species_t* sp,
    double* pool_gC,
    double dt_days,
    double rh,
    double o2_frac,
    double mean_tox
) {
    if (!sp->valid || *pool_gC <= 1e-12) return;

    double mass_gC = fmax(1e-7, sp->body_mass_mgC * 1e-3);
    double ind_count = *pool_gC / mass_gC;
    double cap_gC = sp->carrying_capacity_per_L * w->cfg.volume_L * mass_gC;

    /* Available food across surface */
    double total_mold = 0.0;
    double total_dpm = 0.0;
    for (int y = 0; y < ECO_GRID_Y; ++y) {
        for (int x = 0; x < ECO_GRID_X; ++x) {
            total_mold += fmax(0.0, w->mold_gC[y][x] - 0.000005); /* keep trace spores */
            total_dpm += w->soil[0][y][x].dpm_gC;
        }
    }

    double f_T = gaussian_suitability(w->air_temp_c, sp->t_min_c, sp->t_opt_c, sp->t_max_c);
    double f_RH = (rh >= sp->rh_min && rh <= sp->rh_max)
                ? clamp_d(0.4 + 0.6 * gaussian_suitability(rh, sp->rh_min - 0.1, sp->rh_opt, sp->rh_max + 0.1), 0.1, 1.0)
                : 0.05;
    double f_O2 = (o2_frac >= sp->o2_min_frac) ? 1.0 : clamp_d(o2_frac / sp->o2_min_frac, 0.0, 1.0);
    double env_ok = f_T * f_RH * f_O2;

    double max_graze_gC = ind_count * (sp->grazing_rate_mgC_per_ind_day * 1e-3) * dt_days * (0.25 + 0.75 * env_ok);
    double req_mold = max_graze_gC * sp->diet_mold_frac * (total_mold / (total_mold + 0.0001));
    /* When primary fungal hyphae are scarce, fauna supplement from surface labile detritus/biofilm */
    double litter_share = sp->diet_litter_frac + (sp->diet_mold_frac * (1.0 - total_mold / (total_mold + 0.0005)) * 0.45);
    double req_litter = max_graze_gC * litter_share * (total_dpm / (total_dpm + 0.05));

    double eaten_mold = 0.0;
    if (req_mold > 1e-12 && total_mold > 1e-12) {
        double frac_take = clamp_d(req_mold / total_mold, 0.0, 0.85);
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                double avail = fmax(0.0, w->mold_gC[y][x] - 0.000005);
                double take = avail * frac_take;
                w->mold_gC[y][x] -= take;
                eaten_mold += take;
            }
        }
    }

    double eaten_litter = 0.0;
    if (req_litter > 1e-12 && total_dpm > 1e-12) {
        double frac_take = clamp_d(req_litter / total_dpm, 0.0, 0.50);
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                double take = w->soil[0][y][x].dpm_gC * frac_take;
                w->soil[0][y][x].dpm_gC -= take;
                eaten_litter += take;
            }
        }
    }

    double eaten_total = eaten_mold + eaten_litter;
    w->step_flux[ECO_FLUX_FAUNA_GRAZING] += eaten_total;

    /* Assimilate fraction (damped near carrying capacity), remainder returns as frass to soil[0] */
    double crowd = clamp_d(1.0 - (*pool_gC / fmax(1e-9, cap_gC)), 0.0, 1.0);
    double eff = sp->assimilation_eff * crowd * env_ok;
    double assim = eaten_total * eff;
    double frass = eaten_total - assim;

    *pool_gC += assim;
    if (frass > 0.0) {
        double per_cell = frass / (double)(ECO_GRID_X * ECO_GRID_Y);
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                w->soil[0][y][x].bio_gC += 0.3 * per_cell;
                w->soil[0][y][x].hum_gC += 0.7 * per_cell;
            }
        }
    }

    /* Respiration */
    double q10 = pow(2.0, (w->air_temp_c - 20.0) / 10.0);
    double resp_req = (*pool_gC) * sp->resp_rate_per_day * q10 * dt_days;
    eco_rxn_aerobic_resp(w, &w->n_o2_mol, NULL, resp_req, pool_gC);

    /* Mortality from hypoxia, heat, desiccation, or soil toxins -> returns carbon to soil[0].dpm_gC */
    double mort_rate = 0.015; /* baseline turnover */
    if (o2_frac < sp->o2_min_frac) mort_rate += 0.55 * (1.0 - o2_frac / sp->o2_min_frac);
    if (w->air_temp_c > sp->t_max_c) mort_rate += 0.45;
    if (w->air_temp_c < sp->t_min_c) mort_rate += 0.25;
    if (rh < sp->rh_min) mort_rate += 0.30 * ((sp->rh_min - rh) / fmax(0.05, sp->rh_min));
    if (mean_tox > 0.0006) mort_rate += clamp_d((mean_tox - 0.0006) * 200.0, 0.0, 0.6);

    double dead_c = (*pool_gC) * clamp_d(mort_rate * dt_days, 0.0, 0.9);
    if (dead_c > 0.0) {
        *pool_gC -= dead_c;
        double per_cell = dead_c / (double)(ECO_GRID_X * ECO_GRID_Y);
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                w->soil[0][y][x].dpm_gC += per_cell;
            }
        }
    }
}

static void return_carbon_to_topsoil(eco_world_t* w, double dpm_gC, double bio_gC, double hum_gC, double mineral_n_mg) {
    double per_dpm = dpm_gC / (double)(ECO_GRID_X * ECO_GRID_Y);
    double per_bio = bio_gC / (double)(ECO_GRID_X * ECO_GRID_Y);
    double per_hum = hum_gC / (double)(ECO_GRID_X * ECO_GRID_Y);
    double per_n = mineral_n_mg / (double)(ECO_GRID_X * ECO_GRID_Y);
    for (int y = 0; y < ECO_GRID_Y; ++y) {
        for (int x = 0; x < ECO_GRID_X; ++x) {
            w->soil[0][y][x].dpm_gC += per_dpm;
            w->soil[0][y][x].bio_gC += per_bio;
            w->soil[0][y][x].hum_gC += per_hum;
            w->soil[0][y][x].mineral_n_mg += per_n;
        }
    }
}

static void step_fauna_respiration_and_mortality(
    eco_world_t* w,
    const eco_animal_species_t* sp,
    double* pool_gC,
    double dt_days,
    double rh,
    double o2_frac,
    double mean_tox,
    double starvation_mort
) {
    if (*pool_gC <= 1e-12) return;
    double q10 = pow(2.0, (w->air_temp_c - 20.0) / 10.0);
    double resp_req = (*pool_gC) * sp->resp_rate_per_day * q10 * dt_days;
    eco_rxn_aerobic_resp(w, &w->n_o2_mol, NULL, resp_req, pool_gC);

    double mort_rate = 0.015 + starvation_mort;
    if (o2_frac < sp->o2_min_frac) mort_rate += 0.55 * (1.0 - o2_frac / sp->o2_min_frac);
    if (w->air_temp_c > sp->t_max_c) mort_rate += 0.45;
    if (w->air_temp_c < sp->t_min_c) mort_rate += 0.25;
    if (rh < sp->rh_min) mort_rate += 0.30 * ((sp->rh_min - rh) / fmax(0.05, sp->rh_min));
    if (mean_tox > 0.0006) mort_rate += clamp_d((mean_tox - 0.0006) * 200.0, 0.0, 0.6);

    double dead_c = (*pool_gC) * clamp_d(mort_rate * dt_days, 0.0, 0.9);
    if (dead_c > 0.0) {
        *pool_gC -= dead_c;
        return_carbon_to_topsoil(w, dead_c, 0.0, 0.0, 0.0);
    }
}

static void step_herbivore_snail(
    eco_world_t* w,
    const eco_animal_species_t* sp,
    double* pool_gC,
    double dt_days,
    double rh,
    double o2_frac,
    double mean_tox
) {
    if (!sp->valid || *pool_gC <= 1e-12) return;

    double mass_gC = fmax(1e-7, sp->body_mass_mgC * 1e-3);
    double ind_count = *pool_gC / mass_gC;
    double cap_gC = sp->carrying_capacity_per_L * w->cfg.volume_L * mass_gC;

    double total_mold = 0.0;
    double total_dpm = 0.0;
    for (int y = 0; y < ECO_GRID_Y; ++y) {
        for (int x = 0; x < ECO_GRID_X; ++x) {
            total_mold += fmax(0.0, w->mold_gC[y][x] - 0.000005);
            total_dpm += w->soil[0][y][x].dpm_gC;
        }
    }

    double pal_weights[ECO_MAX_PLANTS];
    double total_edible_leaf = 0.0;
    for (int i = 0; i < w->plant_count && i < ECO_MAX_PLANTS; ++i) {
        pal_weights[i] = 0.0;
        const eco_plant_state_t* p = &w->plants[i];
        if (!p->alive || p->species_index < 0 || p->species_index >= ECO_MAX_PLANT_SPECIES) continue;
        const eco_plant_species_t* psp = &w->cfg.plant_species[p->species_index];
        double avail = fmax(0.0, p->leaf_gC - 0.012);
        if (avail <= 1e-12) continue;
        double pal = (psp->is_moss || psp->species_code == 8 || psp->species_code == 12) ? 0.35 : 1.0;
        pal_weights[i] = avail * pal;
        total_edible_leaf += pal_weights[i];
    }

    double f_T = gaussian_suitability(w->air_temp_c, sp->t_min_c, sp->t_opt_c, sp->t_max_c);
    double f_RH = (rh >= sp->rh_min && rh <= sp->rh_max)
                ? clamp_d(0.4 + 0.6 * gaussian_suitability(rh, sp->rh_min - 0.1, sp->rh_opt, sp->rh_max + 0.1), 0.1, 1.0)
                : 0.05;
    double f_O2 = (o2_frac >= sp->o2_min_frac) ? 1.0 : clamp_d(o2_frac / sp->o2_min_frac, 0.0, 1.0);
    double env_ok = f_T * f_RH * f_O2;

    double live_share = clamp_d(sp->diet_live_plant_frac > 0.0 ? sp->diet_live_plant_frac : 0.65, 0.0, 0.90);
    double max_graze_gC = ind_count * (sp->grazing_rate_mgC_per_ind_day * 1e-3) * dt_days * (0.25 + 0.75 * env_ok);
    double req_live = max_graze_gC * live_share * (total_edible_leaf / (total_edible_leaf + 0.025));
    double req_mold = max_graze_gC * sp->diet_mold_frac * (total_mold / (total_mold + 0.0001));
    double req_litter = max_graze_gC * (1.0 - live_share - sp->diet_mold_frac) * (total_dpm / (total_dpm + 0.05));

    double eaten_live = 0.0;
    if (req_live > 1e-12 && total_edible_leaf > 1e-12) {
        double raw_frac = clamp_d(req_live / total_edible_leaf, 0.0, 0.35);
        for (int i = 0; i < w->plant_count && i < ECO_MAX_PLANTS; ++i) {
            if (pal_weights[i] <= 1e-12) continue;
            eco_plant_state_t* p = &w->plants[i];
            double avail = fmax(0.0, p->leaf_gC - 0.012);
            double take = fmin(avail, pal_weights[i] * raw_frac);
            if (take <= 0.0) continue;
            p->leaf_gC -= take;
            eaten_live += take;
            double dmg = clamp_d((take / fmax(0.04, p->leaf_gC + take)) * 0.42, 0.0, 0.08 * dt_days);
            p->health = clamp_d(p->health - dmg, 0.0, 1.0);
        }
    }

    double eaten_mold = 0.0;
    if (req_mold > 1e-12 && total_mold > 1e-12) {
        double frac_take = clamp_d(req_mold / total_mold, 0.0, 0.60);
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                double avail = fmax(0.0, w->mold_gC[y][x] - 0.000005);
                double take = avail * frac_take;
                w->mold_gC[y][x] -= take;
                eaten_mold += take;
            }
        }
    }

    double eaten_litter = 0.0;
    if (req_litter > 1e-12 && total_dpm > 1e-12) {
        double frac_take = clamp_d(req_litter / total_dpm, 0.0, 0.35);
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                double take = w->soil[0][y][x].dpm_gC * frac_take;
                w->soil[0][y][x].dpm_gC -= take;
                eaten_litter += take;
            }
        }
    }

    double eaten_total = eaten_live + eaten_mold + eaten_litter;
    w->step_flux[ECO_FLUX_HERBIVORY] += eaten_live;
    w->step_flux[ECO_FLUX_FAUNA_GRAZING] += eaten_mold + eaten_litter;

    double crowd = clamp_d(1.0 - (*pool_gC / fmax(1e-9, cap_gC)), 0.0, 1.0);
    double assim = eaten_total * sp->assimilation_eff * crowd * env_ok;
    double frass = eaten_total - assim;
    *pool_gC += assim;
    if (frass > 0.0) {
        return_carbon_to_topsoil(w, 0.0, 0.35 * frass, 0.65 * frass, frass * 8.0);
    }

    double hunger = (max_graze_gC > 1e-12) ? clamp_d(1.0 - (eaten_total / max_graze_gC), 0.0, 1.0) : 0.0;
    step_fauna_respiration_and_mortality(w, sp, pool_gC, dt_days, rh, o2_frac, mean_tox, hunger * 0.06);
}

static void step_predator_fauna(
    eco_world_t* w,
    const eco_animal_species_t* sp,
    double* pool_gC,
    double dt_days,
    double rh,
    double o2_frac,
    double mean_tox
) {
    if (!sp->valid || *pool_gC <= 1e-12) return;

    double mass_gC = fmax(1e-7, sp->body_mass_mgC * 1e-3);
    double ind_count = *pool_gC / mass_gC;
    double cap_gC = sp->carrying_capacity_per_L * w->cfg.volume_L * mass_gC;

    double snail_mass = fmax(1e-7, w->cfg.animal_species[2].body_mass_mgC * 1e-3);
    double sp_mass = fmax(1e-7, w->cfg.animal_species[0].body_mass_mgC * 1e-3);
    double iso_mass = fmax(1e-7, w->cfg.animal_species[1].body_mass_mgC * 1e-3);

    /* Safe prey refuges preserve Lotka-Volterra rebound cycles */
    double avail_snail = fmax(0.0, w->snail_gC - 0.35 * snail_mass);
    double avail_sp = fmax(0.0, w->springtail_gC - 5.0 * sp_mass);
    double avail_iso = fmax(0.0, w->isopod_gC - 1.0 * iso_mass);
    double weighted_prey = avail_snail + 0.55 * avail_sp + 0.45 * avail_iso;

    double f_T = gaussian_suitability(w->air_temp_c, sp->t_min_c, sp->t_opt_c, sp->t_max_c);
    double f_RH = (rh >= sp->rh_min && rh <= sp->rh_max)
                ? clamp_d(0.4 + 0.6 * gaussian_suitability(rh, sp->rh_min - 0.1, sp->rh_opt, sp->rh_max + 0.1), 0.1, 1.0)
                : 0.05;
    double f_O2 = (o2_frac >= sp->o2_min_frac) ? 1.0 : clamp_d(o2_frac / sp->o2_min_frac, 0.0, 1.0);
    double env_ok = f_T * f_RH * f_O2;

    double sat = weighted_prey / (weighted_prey + 0.0035);
    double max_hunt = ind_count * (sp->grazing_rate_mgC_per_ind_day * 1e-3) * dt_days * (0.25 + 0.75 * env_ok) * sat;

    double eaten_prey = 0.0;
    if (max_hunt > 1e-12 && weighted_prey > 1e-12) {
        double want_snail = max_hunt * 0.68;
        double take_snail = fmin(avail_snail, want_snail);
        w->snail_gC -= take_snail;
        eaten_prey += take_snail;

        double rem = max_hunt - take_snail;
        if (rem > 1e-12 && (avail_sp + avail_iso) > 1e-12) {
            double share_sp = avail_sp / (avail_sp + avail_iso);
            double take_sp = fmin(avail_sp, rem * share_sp);
            double take_iso = fmin(avail_iso, rem * (1.0 - share_sp));
            w->springtail_gC -= take_sp;
            w->isopod_gC -= take_iso;
            eaten_prey += take_sp + take_iso;
        }
    }

    w->step_flux[ECO_FLUX_PREDATION] += eaten_prey;
    double crowd = clamp_d(1.0 - (*pool_gC / fmax(1e-9, cap_gC)), 0.0, 1.0);
    double assim = eaten_prey * sp->assimilation_eff * crowd * env_ok;
    double remains = eaten_prey - assim;
    *pool_gC += assim;
    if (remains > 0.0) {
        return_carbon_to_topsoil(w, 0.40 * remains, 0.0, 0.60 * remains, 0.0);
    }

    double starvation = (sat < 0.25) ? 0.14 * (1.0 - sat / 0.25) : 0.0;
    step_fauna_respiration_and_mortality(w, sp, pool_gC, dt_days, rh, o2_frac, mean_tox, starvation);
}

void eco_fauna_step(eco_world_t* w, double dt_minutes) {
    if (!w || dt_minutes <= 0.0) return;

    const double dt_days = dt_minutes / 1440.0;
    const double rh = eco_compute_air_rh(w);
    const double dry_mol = fmax(1e-9, w->n_n2_mol + w->n_o2_mol + w->n_co2_mol);
    const double o2_frac = w->n_o2_mol / dry_mol;

    double tox_sum = 0.0;
    for (int y = 0; y < ECO_GRID_Y; ++y) {
        for (int x = 0; x < ECO_GRID_X; ++x) {
            tox_sum += w->soil[0][y][x].tox_gC;
        }
    }
    double mean_tox = tox_sum / (double)(ECO_GRID_X * ECO_GRID_Y);

    step_one_fauna(w, &w->cfg.animal_species[0], &w->springtail_gC, dt_days, rh, o2_frac, mean_tox);
    step_one_fauna(w, &w->cfg.animal_species[1], &w->isopod_gC, dt_days, rh, o2_frac, mean_tox);
    step_herbivore_snail(w, &w->cfg.animal_species[2], &w->snail_gC, dt_days, rh, o2_frac, mean_tox);
    step_predator_fauna(w, &w->cfg.animal_species[3], &w->predator_gC, dt_days, rh, o2_frac, mean_tox);
}
