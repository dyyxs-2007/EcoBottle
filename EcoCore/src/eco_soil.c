#include "eco_internal.h"
#include <math.h>

static double clamp_d(double v, double lo, double hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static double rothc_temp_factor(double temp_c) {
    /* Coleman & Jenkinson (1996) RothC temperature factor */
    double t = (temp_c < -14.0) ? -14.0 : temp_c;
    return 47.91 / (1.0 + exp(106.06 / (t + 18.27)));
}

static double rothc_moisture_factor(double wfps) {
    if (wfps <= 0.05) return 0.15;
    if (wfps <= 0.65) {
        return 0.20 + 0.80 * ((wfps - 0.05) / 0.60);
    }
    /* Above 0.65, excess water begins restricting aerobic enzyme contact */
    return clamp_d(1.0 - 0.35 * ((wfps - 0.65) / 0.35), 0.55, 1.0);
}

void eco_soil_step(eco_world_t* w, double dt_minutes) {
    if (!w || dt_minutes <= 0.0) return;

    const double dt_days = dt_minutes / 1440.0;
    const double dt_years = dt_days / 365.0;

    /* 1. Slow driftwood decay into surface RPM across grid (strictly conservative) */
    if (w->decor_wood_gC > 1e-9) {
        double wood_loss = w->decor_wood_gC * (0.18 * dt_years) * rothc_temp_factor(w->air_temp_c);
        wood_loss = clamp_d(wood_loss, 0.0, w->decor_wood_gC);
        w->decor_wood_gC -= wood_loss;
        double per_cell = wood_loss / (double)(ECO_GRID_X * ECO_GRID_Y);
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                w->soil[0][y][x].rpm_gC += per_cell;
            }
        }
    }

    /* RothC annual decay constants (yr^-1) */
    const double k_dpm = 10.0;
    const double k_rpm = 0.30;
    const double k_bio = 0.66;
    const double k_hum = 0.02;

    double a_T = rothc_temp_factor(w->air_temp_c);
    if (w->rot_burst_gC > 1e-12) {
        w->rot_burst_gC *= exp(-0.35 * dt_days);
    } else {
        w->rot_burst_gC = 0.0;
    }
    double rot_boost = 1.0 + 1.5 * clamp_d(w->rot_burst_gC / 0.5, 0.0, 1.5);

    /* 2. Decomposition & Anaerobic Fermentation in layers 0 and 1 */
    for (int l = 0; l < 2; ++l) {
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                eco_soil_cell_t* c = &w->soil[l][y][x];
                double wfps = (c->pore_volume_cm3 > 1e-9)
                            ? clamp_d(c->water_g / c->pore_volume_cm3, 0.0, 1.0) : 0.0;

                double b_M = rothc_moisture_factor(wfps);
                /* Fresh dead-plant litter burst boosts labile decomposition & O2 demand */
                double rate_scale = a_T * b_M * w->mix_microbial_activity * 0.036 * rot_boost * dt_years;

                /* Anaerobic fraction: coupled WFPS logistic + pore O2 depletion */
                double anaer_wfps = 1.0 / (1.0 + exp(-15.0 * (wfps - 0.62)));
                double pore_air_cm3 = fmax(0.0, c->pore_volume_cm3 * (1.0 - wfps));
                double expected_o2_mol = 0.2095 * (ECO_STD_PRESSURE_PA * pore_air_cm3 * 1e-6)
                                       / (ECO_GAS_R * (w->air_temp_c + 273.15));
                double o2_ratio = (expected_o2_mol > 1e-12) ? clamp_d(c->pore_o2_mol / expected_o2_mol, 0.0, 1.0) : 0.0;
                double anaer_o2 = 1.0 - o2_ratio;
                double anaer = clamp_d(0.65 * anaer_wfps + 0.35 * anaer_o2, 0.0, 1.0);
                c->anaerobic_frac = anaer;

                double* pools[4] = { &c->dpm_gC, &c->rpm_gC, &c->bio_gC, &c->hum_gC };
                double dpm_surge = 1.0 + 2.5 * clamp_d(w->rot_burst_gC / 0.35, 0.0, 2.0);
                const double ks[4] = { k_dpm * dpm_surge, k_rpm, k_bio, k_hum };

                for (int p = 0; p < 4; ++p) {
                    double pool_c = *pools[p];
                    if (pool_c <= 1e-12) continue;

                    double aero_req = pool_c * (1.0 - exp(-ks[p] * rate_scale * (1.0 - anaer)));
                    double anaer_req = pool_c * (1.0 - exp(-ks[p] * rate_scale * anaer * 1.40));

                    /* Aerobic pathway: 25% recycled to BIO/HUM, 75% respired */
                    if (aero_req > 1e-12) {
                        double actual_aero = fmin(aero_req, *pools[p]);
                        double recycle = 0.25 * actual_aero;
                        double resp_target = actual_aero - recycle;
                        double resp_done = eco_rxn_aerobic_resp(w, &c->pore_o2_mol, &c->water_g, resp_target, pools[p]);

                        /* Recycle proportional to resp_done so carbon stays exact */
                        double ratio_done = (resp_target > 1e-12) ? (resp_done / resp_target) : 0.0;
                        double rec_done = fmin(recycle * ratio_done, *pools[p]);
                        *pools[p] -= rec_done;
                        c->bio_gC += 0.46 * rec_done;
                        c->hum_gC += 0.54 * rec_done;

                        /* Mineralize N from oxidized organic matter (~18 mg N per gC oxidized) */
                        c->mineral_n_mg += resp_done * 18.0;
                        w->step_flux[ECO_FLUX_AEROBIC_DECOMP] += resp_done;

                        /* If pore O2 ran out, remainder shifts to anaerobic fermentation */
                        double shortfall = (resp_target - resp_done);
                        if (shortfall > 1e-12 && *pools[p] > 1e-12) {
                            anaer_req += 0.30 * shortfall;
                        }
                    }

                    /* Anaerobic pathway: 20% recycled to BIO/HUM, 80% fermented -> CO2 + Tox */
                    if (anaer_req > 1e-12 && *pools[p] > 1e-12) {
                        double actual_anaer = fmin(anaer_req, *pools[p]);
                        double recycle = 0.20 * actual_anaer;
                        double ferm_target = actual_anaer - recycle;
                        double ferm_done = eco_rxn_anaerobic_ferment(w, c, ferm_target, pools[p]);

                        double ratio_done = (ferm_target > 1e-12) ? (ferm_done / ferm_target) : 0.0;
                        double rec_done = fmin(recycle * ratio_done, *pools[p]);
                        *pools[p] -= rec_done;
                        c->bio_gC += 0.35 * rec_done;
                        c->hum_gC += 0.65 * rec_done;

                        w->step_flux[ECO_FLUX_ANAEROBIC_DECOMP] += ferm_done;
                        w->step_flux[ECO_FLUX_TOXIN_ACCUMULATION] += 0.5 * ferm_done;
                    }
                }

                /* Aerobic toxin biodegradation when well-aerated */
                if (c->tox_gC > 1e-9 && anaer < 0.35) {
                    double ox_req = c->tox_gC * 0.25 * (1.0 - anaer) * dt_days;
                    eco_rxn_oxidize_toxin(w, c, ox_req);
                }
            }
        }
    }

    /* 3. Activated charcoal adsorption of toxins from layer 1 (strictly conservative) */
    double cap_rem = w->charcoal_capacity_gC - w->charcoal_adsorbed_tox_gC;
    if (cap_rem > 1e-12) {
        for (int y = 0; y < ECO_GRID_Y && cap_rem > 1e-12; ++y) {
            for (int x = 0; x < ECO_GRID_X && cap_rem > 1e-12; ++x) {
                eco_soil_cell_t* c1 = &w->soil[1][y][x];
                eco_soil_cell_t* c0 = &w->soil[0][y][x];
                if (c1->tox_gC > 1e-12) {
                    double ads = fmin(c1->tox_gC * (1.0 - exp(-2.5 * dt_days)), cap_rem);
                    c1->tox_gC -= ads;
                    w->charcoal_adsorbed_tox_gC += ads;
                    cap_rem -= ads;
                }
                /* Also mild downward toxin leaching from layer 0 to layer 1 */
                if (c0->tox_gC > 1e-12) {
                    double leach = c0->tox_gC * 0.15 * dt_days;
                    c0->tox_gC -= leach;
                    c1->tox_gC += leach;
                }
            }
        }
    }

    /* 4. Vertical percolation & capillary wicking + gentle lateral diffusion (water conservative) */
    double barrier_wick = (w->cfg.barrier_type == ECO_BARRIER_NONE) ? 0.50 :
                          (w->cfg.barrier_type == ECO_BARRIER_SPHAGNUM ? 0.35 : 0.18);

    for (int y = 0; y < ECO_GRID_Y; ++y) {
        for (int x = 0; x < ECO_GRID_X; ++x) {
            eco_soil_cell_t* c0 = &w->soil[0][y][x];
            eco_soil_cell_t* c1 = &w->soil[1][y][x];
            eco_soil_cell_t* c2 = &w->soil[2][y][x];

            /* Layer 0 -> Layer 1 gravity percolation when above WHC */
            if (c0->water_g > c0->whc_water_g) {
                double excess = c0->water_g - c0->whc_water_g;
                double room1 = fmax(0.0, c1->pore_volume_cm3 - c1->water_g);
                double flow = fmin(excess * clamp_d(w->mix_drainage_rate * 4.0 * dt_days, 0.0, 0.9), room1);
                c0->water_g -= flow;
                c1->water_g += flow;
            }

            /* Layer 1 -> Layer 2 drainage if drainage layer exists */
            if (w->cfg.drainage_type != ECO_DRAINAGE_NONE && c2->pore_volume_cm3 > 1e-6) {
                if (c1->water_g > c1->whc_water_g) {
                    double excess = c1->water_g - c1->whc_water_g;
                    double room2 = fmax(0.0, c2->pore_volume_cm3 - c2->water_g);
                    double flow = fmin(excess * clamp_d(w->mix_drainage_rate * 5.0 * dt_days, 0.0, 0.95), room2);
                    c1->water_g -= flow;
                    c2->water_g += flow;
                }
                /* Capillary wicking back up when layer 0 dries below WHC */
                if (c0->water_g < 0.75 * c0->whc_water_g && c1->water_g > 0.30 * c1->whc_water_g) {
                    double deficit = 0.75 * c0->whc_water_g - c0->water_g;
                    double wick = fmin(deficit * barrier_wick * dt_days, 0.25 * c1->water_g);
                    c1->water_g -= wick;
                    c0->water_g += wick;
                }
            } else {
                /* Without drainage layer, capillary equilibrium pulls excess between layer 0 and 1 */
                if (c1->water_g > c1->whc_water_g && c0->water_g < c0->pore_volume_cm3) {
                    double push = fmin(0.25 * (c1->water_g - c1->whc_water_g) * dt_days,
                                       c0->pore_volume_cm3 - c0->water_g);
                    c1->water_g -= push;
                    c0->water_g += push;
                }
            }
        }
    }

    /* Lateral moisture and toxin smoothing within layers 0 and 1 (pairwise conservative) */
    double lat_rate = clamp_d(0.30 * dt_days, 0.0, 0.15);
    double tox_lat_rate = clamp_d(0.22 * dt_days, 0.0, 0.15);
    for (int l = 0; l < 2; ++l) {
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                eco_soil_cell_t* a = &w->soil[l][y][x];
                if (x + 1 < ECO_GRID_X) {
                    eco_soil_cell_t* b = &w->soil[l][y][x + 1];
                    double diff = (a->water_g - b->water_g) * lat_rate;
                    a->water_g -= diff;
                    b->water_g += diff;
                    double tdiff = (a->tox_gC - b->tox_gC) * tox_lat_rate;
                    a->tox_gC -= tdiff;
                    b->tox_gC += tdiff;
                }
                if (y + 1 < ECO_GRID_Y) {
                    eco_soil_cell_t* b = &w->soil[l][y + 1][x];
                    double diff = (a->water_g - b->water_g) * lat_rate;
                    a->water_g -= diff;
                    b->water_g += diff;
                    double tdiff = (a->tox_gC - b->tox_gC) * tox_lat_rate;
                    a->tox_gC -= tdiff;
                    b->tox_gC += tdiff;
                }
            }
        }
    }
}
