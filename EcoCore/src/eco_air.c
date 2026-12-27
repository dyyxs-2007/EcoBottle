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

double eco_sat_vapor_pressure_kpa(double temp_c) {
    /* Tetens formula (1930) */
    return 0.6108 * exp((17.27 * temp_c) / (temp_c + 237.3));
}

double eco_compute_air_rh(const eco_world_t* w) {
    if (!w) return 0.0;
    double total_gas_mol = w->n_n2_mol + w->n_o2_mol + w->n_co2_mol + w->n_h2o_vapor_mol;
    if (total_gas_mol <= 1e-12) return 0.0;

    double temp_k = w->air_temp_c + 273.15;
    double vol_m3 = w->headspace_volume_L * 1e-3;
    double p_v_kpa = (w->n_h2o_vapor_mol * ECO_GAS_R * temp_k) / (vol_m3 * 1000.0);
    double p_sat_kpa = eco_sat_vapor_pressure_kpa(w->air_temp_c);
    if (p_sat_kpa <= 1e-12) return 0.0;

    return clamp_d(p_v_kpa / p_sat_kpa, 0.0, 1.0);
}

void eco_air_transport_step(eco_world_t* w, double dt_minutes) {
    if (!w || dt_minutes <= 0.0) return;

    const double dt_sec = dt_minutes * 60.0;
    const double dt_days = dt_minutes / 1440.0;

    /* 0. Deterministic external micro-climate front updates every 6 simulated hours */
    w->weather_update_accum_min += dt_minutes;
    while (w->weather_update_accum_min >= 360.0) {
        w->weather_update_accum_min -= 360.0;
        double uT = eco_rng_uniform01(&w->rng);
        double uL = eco_rng_uniform01(&w->rng);
        w->weather_temp_offset_c = clamp_d(0.74 * w->weather_temp_offset_c + (uT - 0.49) * 3.2, -3.8, 4.2);
        double lAmp = (w->cfg.light_pos == ECO_LIGHT_GROW_LAMP) ? 0.10 : 0.36;
        double lMin = (w->cfg.light_pos == ECO_LIGHT_GROW_LAMP) ? 0.92 : 0.58;
        double lMax = (w->cfg.light_pos == ECO_LIGHT_GROW_LAMP) ? 1.08 : 1.24;
        w->weather_light_mult = clamp_d(1.0 + 0.65 * (w->weather_light_mult - 1.0) + (uL - 0.50) * lAmp, lMin, lMax);
    }

    /* 1. Thermal energy balance (first-order implicit exponential relaxation) */
    double mid_min = w->sim_time_minutes + 0.5 * dt_minutes;
    double hour = fmod(mid_min / 60.0, 24.0);
    if (hour < 0.0) hour += 24.0;

    double t_room = w->cfg.ambient_temp_c + w->weather_temp_offset_c + 1.5 * sin(2.0 * M_PI * (hour - 9.0) / 24.0);
    double area_m2 = w->bottle_surface_area_cm2 * 1e-4;
    double h_ext = 6.2 / (1.0 + 0.06 * w->cfg.glass_thickness_mm);
    double ua_w_per_k = h_ext * area_m2;

    /* Projected sunlit cross-section captures solar radiation */
    double proj_area_m2 = 0.36 * area_m2;
    double q_solar_w = 0.78 * w->current_solar_wm2 * proj_area_m2;

    double t_eq = t_room + q_solar_w / fmax(1e-6, ua_w_per_k);
    double tau_th = w->thermal_capacity_J_per_K / fmax(1e-6, ua_w_per_k);
    double alpha = 1.0 - exp(-dt_sec / fmax(1.0, tau_th));

    double old_t = w->air_temp_c;
    w->air_temp_c = old_t + alpha * (t_eq - old_t);
    w->step_flux[ECO_FLUX_HEAT_GAIN] += fabs(w->air_temp_c - old_t);

    /* Glass wall temperature lags toward cooler room at night, enabling dew-point condensation */
    double is_night = (w->current_par_umol < 5.0) ? 1.0 : 0.0;
    w->glass_temp_c = 0.40 * w->air_temp_c + 0.60 * t_room - 0.85 * is_night;

    /* 2. VPD-driven plant transpiration & soil surface evaporation */
    double temp_k = w->air_temp_c + 273.15;
    double vol_m3 = w->headspace_volume_L * 1e-3;
    double e_sat_air = eco_sat_vapor_pressure_kpa(w->air_temp_c);
    double e_air = (w->n_h2o_vapor_mol * ECO_GAS_R * temp_k) / (vol_m3 * 1000.0);
    double vpd_kpa = fmax(0.0, e_sat_air - e_air);
    double max_vapor_mol = (e_sat_air * 1000.0 * vol_m3) / (ECO_GAS_R * temp_k);

    double light_open = clamp_d(w->current_par_umol / 40.0, 0.08, 1.0);
    double transp_capacity_g = 0.0;
    for (int i = 0; i < w->plant_count && i < ECO_MAX_PLANTS; ++i) {
        const eco_plant_state_t* p = &w->plants[i];
        if (!p->alive) continue;
        if (p->species_index < 0 || p->species_index >= ECO_MAX_PLANT_SPECIES) continue;
        const eco_plant_species_t* sp = &w->cfg.plant_species[p->species_index];
        if (!sp->valid) continue;

        double la_m2 = p->leaf_gC * sp->sla_cm2_per_gC * 1e-4;
        /* g H2O per step proportional to leaf area, stomatal conductance, VPD */
        transp_capacity_g += la_m2 * sp->stomatal_cond_max * light_open * vpd_kpa * p->health * 120.0 * dt_days * 24.0;
    }

    /* Soil evaporation from layer 0 (modulated by surface moisture & cover) */
    double evap_pot_g = (w->bottle_radius_cm * w->bottle_radius_cm * M_PI * 1e-4) * vpd_kpa * 28.0 * dt_days * 24.0;
    double total_vap_pot_mol = (transp_capacity_g + evap_pot_g) / ECO_MOLAR_MASS_H2O;
    double vap_room_mol = fmax(0.0, max_vapor_mol - w->n_h2o_vapor_mol);
    double actual_vap_mol = fmin(total_vap_pot_mol, vap_room_mol);

    if (actual_vap_mol > 1e-12) {
        double req_g = actual_vap_mol * ECO_MOLAR_MASS_H2O;
        double total_top_water = 0.0;
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                total_top_water += fmax(0.0, w->soil[0][y][x].water_g - 0.1 * w->soil[0][y][x].whc_water_g);
            }
        }
        double draw_g = fmin(req_g, total_top_water);
        if (draw_g > 1e-12 && total_top_water > 1e-12) {
            double frac = draw_g / total_top_water;
            for (int y = 0; y < ECO_GRID_Y; ++y) {
                for (int x = 0; x < ECO_GRID_X; ++x) {
                    double avail = fmax(0.0, w->soil[0][y][x].water_g - 0.1 * w->soil[0][y][x].whc_water_g);
                    double take = avail * frac;
                    w->soil[0][y][x].water_g -= take;
                }
            }
            w->n_h2o_vapor_mol += draw_g / ECO_MOLAR_MASS_H2O;
            w->step_flux[ECO_FLUX_TRANSPIRATION] += draw_g;
        }
    }

    /* 3. Dew-point condensation on glass & re-evaporation */
    double e_sat_glass = eco_sat_vapor_pressure_kpa(w->glass_temp_c);
    double e_air_now = (w->n_h2o_vapor_mol * ECO_GAS_R * temp_k) / (vol_m3 * 1000.0);
    double sat_glass_mol = (e_sat_glass * 1000.0 * vol_m3) / (ECO_GAS_R * temp_k);

    if (e_air_now > e_sat_glass && w->n_h2o_vapor_mol > sat_glass_mol) {
        double excess_mol = w->n_h2o_vapor_mol - sat_glass_mol;
        double cond_mol = excess_mol * (1.0 - exp(-8.0 * dt_days * 24.0));
        cond_mol = fmin(cond_mol, w->n_h2o_vapor_mol);
        w->n_h2o_vapor_mol -= cond_mol;
        double cond_g = cond_mol * ECO_MOLAR_MASS_H2O;
        w->condensed_water_g += cond_g;
        w->step_flux[ECO_FLUX_CONDENSATION] += cond_g;
    } else if (e_air_now < e_sat_glass && w->condensed_water_g > 1e-12) {
        double room_mol = fmax(0.0, sat_glass_mol - w->n_h2o_vapor_mol);
        double evap_g = fmin(w->condensed_water_g * (1.0 - exp(-5.0 * dt_days * 24.0)),
                             room_mol * ECO_MOLAR_MASS_H2O);
        w->condensed_water_g -= evap_g;
        w->n_h2o_vapor_mol += evap_g / ECO_MOLAR_MASS_H2O;
    }

    /* 4. Drip of excess condensation back into perimeter soil[0] cells */
    double max_film_g = 0.0025 * w->bottle_surface_area_cm2;
    if (w->condensed_water_g > max_film_g) {
        double drip_g = w->condensed_water_g - max_film_g;
        w->condensed_water_g -= drip_g;
        double perim_count = (double)(2 * ECO_GRID_X + 2 * (ECO_GRID_Y - 2));
        double per_cell = drip_g / perim_count;
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                if (x == 0 || x == ECO_GRID_X - 1 || y == 0 || y == ECO_GRID_Y - 1) {
                    w->soil[0][y][x].water_g += per_cell;
                }
            }
        }
    }

    /* 5. Soil pore O2 <-> headspace air O2 diffusion (Millington-Quirk tortuosity) */
    double dry_mol = w->n_n2_mol + w->n_o2_mol + w->n_co2_mol;
    double air_o2_frac = (dry_mol > 1e-12) ? (w->n_o2_mol / dry_mol) : 0.0;

    for (int l = 0; l < ECO_SOIL_LAYERS; ++l) {
        double depth_factor = (l == 0) ? 1.0 : ((l == 1) ? 0.35 : 0.15);
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                eco_soil_cell_t* c = &w->soil[l][y][x];
                double wfps = (c->pore_volume_cm3 > 1e-9)
                            ? clamp_d(c->water_g / c->pore_volume_cm3, 0.0, 1.0) : 0.0;
                double air_pore_cm3 = fmax(0.0, c->pore_volume_cm3 * (1.0 - wfps));
                double eq_o2_mol = air_o2_frac * (ECO_STD_PRESSURE_PA * air_pore_cm3 * 1e-6) / (ECO_GAS_R * temp_k);

                double tortuosity = pow(1.0 - wfps, 2.2);
                double k_diff_per_day = 24.0 * tortuosity * depth_factor;
                double alpha_diff = 1.0 - exp(-k_diff_per_day * dt_days);
                double delta_mol = (eq_o2_mol - c->pore_o2_mol) * alpha_diff;

                if (delta_mol > 0.0) {
                    delta_mol = fmin(delta_mol, 0.5 * w->n_o2_mol);
                } else {
                    delta_mol = -fmin(-delta_mol, c->pore_o2_mol);
                }
                w->n_o2_mol -= delta_mol;
                c->pore_o2_mol += delta_mol;
            }
        }
    }
}
