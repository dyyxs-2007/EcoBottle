#include "eco_internal.h"
#include <math.h>

static double clamp_d(double v, double lo, double hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

void eco_mold_step(eco_world_t* w, double dt_minutes) {
    if (!w || dt_minutes <= 0.0) return;

    const double dt_days = dt_minutes / 1440.0;
    const double rh = eco_compute_air_rh(w);
    const double dry_mol = fmax(1e-9, w->n_n2_mol + w->n_o2_mol + w->n_co2_mol);
    const double o2_frac = w->n_o2_mol / dry_mol;

    /* Logistic humidity gate: fungal germination climbs rapidly above RH = 0.80, intensified by dead plant rot shock */
    double f_rh = 1.0 / (1.0 + exp(-26.0 * (rh - 0.80)));
    double f_temp = (w->air_temp_c >= 8.0 && w->air_temp_c <= 36.0)
                  ? exp(-pow((w->air_temp_c - 24.0) / 10.0, 2.0)) : 0.05;
    double f_o2 = clamp_d((o2_frac - 0.04) / 0.12, 0.0, 1.0);
    double rot_mold_boost = 1.0 + 0.85 * clamp_d(w->rot_burst_gC / 0.4, 0.0, 1.5);

    const double k_cap_gC = 0.0022; /* saturation mass per grid cell (~0.14 gC bottle-wide) */
    const double r_max_per_day = 1.05 * rot_mold_boost;

    /* 1. Reaction (logistic growth fueled primarily by labile surface DPM, stoichiometrically conserved) */
    for (int y = 0; y < ECO_GRID_Y; ++y) {
        for (int x = 0; x < ECO_GRID_X; ++x) {
            eco_soil_cell_t* c = &w->soil[0][y][x];
            double m = w->mold_gC[y][x];
            double food = c->dpm_gC;

            if (m > 1e-9 && food > 1e-9 && f_rh > 0.02) {
                double f_food = food / (food + 0.016);
                double growth_rate = r_max_per_day * f_rh * f_temp * f_o2 * f_food;
                double dM_pot = growth_rate * m * clamp_d(1.0 - m / k_cap_gC, 0.0, 1.0) * dt_days;

                /* 60% assimilated into mycelium, 40% respired */
                double total_c_need = dM_pot / 0.60;
                double taken_dpm = fmin(c->dpm_gC, total_c_need);
                double rem = total_c_need - taken_dpm;
                double taken_rpm = fmin(c->rpm_gC, rem);
                double total_taken = taken_dpm + taken_rpm;

                if (total_taken > 1e-12) {
                    c->dpm_gC -= taken_dpm;
                    c->rpm_gC -= taken_rpm;

                    double to_mycelium = 0.60 * total_taken;
                    double to_resp = total_taken - to_mycelium;
                    w->mold_gC[y][x] += to_mycelium;
                    /* Respire the remaining 40% via temporary carbon holder */
                    double resp_tmp = to_resp;
                    double resp_done = eco_rxn_aerobic_resp(w, &w->n_o2_mol, &c->water_g, resp_tmp, &resp_tmp);
                    /* Any unrespired carbon (if O2 empty) returns to dpm_gC */
                    if (resp_tmp > 1e-12) {
                        c->dpm_gC += resp_tmp;
                    }
                    (void)resp_done;
                    w->step_flux[ECO_FLUX_MOLD_GROWTH] += to_mycelium;
                }
            }

            /* Dryness or extreme heat causes mold dieback back to soil[0].dpm_gC */
            double die_rate = 0.03; /* basal turnover */
            if (rh < 0.72) die_rate += 0.38 * ((0.72 - rh) / 0.72);
            if (w->air_temp_c > 37.0) die_rate += 0.60;

            double avail_die = fmax(0.0, w->mold_gC[y][x] - 0.00001);
            double die_c = avail_die * clamp_d(die_rate * dt_days, 0.0, 0.9);
            if (die_c > 0.0) {
                w->mold_gC[y][x] -= die_c;
                c->dpm_gC += die_c;
            }
        }
    }

    /* 2. Conservative Fisher-KPP spatial diffusion across 4-neighbors */
    double diff_frac = clamp_d(0.18 * f_rh * dt_days, 0.0, 0.15);
    if (diff_frac > 1e-9) {
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                if (x + 1 < ECO_GRID_X) {
                    double flux = (w->mold_gC[y][x] - w->mold_gC[y][x + 1]) * diff_frac;
                    if (flux > 0.0) flux = fmin(flux, 0.2 * w->mold_gC[y][x]);
                    else flux = -fmin(-flux, 0.2 * w->mold_gC[y][x + 1]);
                    w->mold_gC[y][x] -= flux;
                    w->mold_gC[y][x + 1] += flux;
                }
                if (y + 1 < ECO_GRID_Y) {
                    double flux = (w->mold_gC[y][x] - w->mold_gC[y + 1][x]) * diff_frac;
                    if (flux > 0.0) flux = fmin(flux, 0.2 * w->mold_gC[y][x]);
                    else flux = -fmin(-flux, 0.2 * w->mold_gC[y + 1][x]);
                    w->mold_gC[y][x] -= flux;
                    w->mold_gC[y + 1][x] += flux;
                }
            }
        }
    }
}
