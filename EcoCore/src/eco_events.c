#include "eco_internal.h"
#include <math.h>

enum {
    FLAG_FIRST_CONDENSATION = 1 << 0,
    FLAG_MOLD_EMERGED       = 1 << 1,
    FLAG_LOW_O2             = 1 << 2,
    FLAG_HIGH_CO2           = 1 << 3,
    FLAG_OVERHEAT           = 1 << 4,
    FLAG_FAUNA_BOOM         = 1 << 5,
    FLAG_FAUNA_CRASH        = 1 << 6,
    FLAG_CRITICAL_WARNING   = 1 << 7,
    FLAG_COLLAPSED          = 1 << 8,
    FLAG_WEATHER_SHIFT      = 1 << 9,
    FLAG_HERBIVORE_SURGE    = 1 << 10
};

static double clamp_d(double v, double lo, double hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

void eco_events_push(eco_world_t* w, eco_event_type_t type, int32_t subject_index, double value) {
    int32_t idx = (w->event_head + w->event_count) % ECO_EVENT_QUEUE_CAP;
    if (w->event_count == ECO_EVENT_QUEUE_CAP) {
        w->event_head = (w->event_head + 1) % ECO_EVENT_QUEUE_CAP;
    } else {
        w->event_count += 1;
    }

    int32_t top_ids[3] = { ECO_FLUX_NONE, ECO_FLUX_NONE, ECO_FLUX_NONE };
    double top_vals[3] = { 0.0, 0.0, 0.0 };
    const double flux_scales[ECO_FLUX_COUNT] = {
        1.0,    /* NONE */
        0.01,   /* PHOTOSYNTHESIS (gC) */
        0.01,   /* PLANT_RESPIRATION (gC) */
        0.01,   /* AEROBIC_DECOMP (gC) */
        0.004,  /* ANAEROBIC_DECOMP (gC) */
        0.0002, /* TOXIN_ACCUMULATION (gC) */
        0.5,    /* TRANSPIRATION (g H2O) */
        0.5,    /* CONDENSATION (g H2O) */
        8.0,    /* HEAT_GAIN (deg C) */
        0.0004, /* MOLD_GROWTH (gC) */
        0.0004, /* FAUNA_GRAZING (gC) */
        0.05,   /* LIGHT_COMPETITION */
        0.0005, /* HERBIVORY (gC) */
        0.0003  /* PREDATION (gC) */
    };

    for (int f = 1; f < ECO_FLUX_COUNT; ++f) {
        double raw = w->ema_flux[f];
        if (raw <= 0.0) raw = fabs(w->step_flux[f]);
        if (raw <= 0.0) continue;
        double mag = raw / flux_scales[f];

        for (int k = 0; k < 3; ++k) {
            if (mag > top_vals[k]) {
                for (int j = 2; j > k; --j) {
                    top_vals[j] = top_vals[j - 1];
                    top_ids[j] = top_ids[j - 1];
                }
                top_vals[k] = mag;
                top_ids[k] = f;
                break;
            }
        }
    }

    eco_event_t* ev = &w->events[idx];
    ev->sim_time_minutes = w->sim_time_minutes;
    ev->value = value;
    for (int k = 0; k < 3; ++k) {
        ev->dominant_flux_values[k] = top_vals[k];
        ev->dominant_flux_ids[k] = top_ids[k];
    }
    ev->type = (int32_t)type;
    ev->subject_index = subject_index;
    ev->reserved = 0;
}

void eco_events_step(eco_world_t* w, double dt_minutes) {
    if (!w || dt_minutes <= 0.0) return;

    double dry_mol = fmax(1e-9, w->n_n2_mol + w->n_o2_mol + w->n_co2_mol);
    double o2_frac = w->n_o2_mol / dry_mol;
    double co2_ppm = (w->n_co2_mol / dry_mol) * 1e6;

    /* Rolling 48h CO2 buffer (sample once per sim hour) + daily mean CO2 ring for Critical Slowing Down */
    w->co2_sample_accum_min += dt_minutes;
    if (w->co2_sample_accum_min >= 60.0) {
        w->co2_sample_accum_min -= 60.0;
        w->co2_ring[w->co2_ring_head] = co2_ppm;
        w->co2_ring_head = (w->co2_ring_head + 1) % 48;
        if (w->co2_ring_count < 48) w->co2_ring_count += 1;
    }

    w->co2_day_accum += co2_ppm * (dt_minutes / 60.0);
    w->co2_day_hours += (dt_minutes / 60.0);
    if (w->co2_day_hours >= 24.0) {
        double day_mean = w->co2_day_accum / w->co2_day_hours;
        w->co2_daily_ring[w->co2_daily_head] = day_mean;
        w->co2_daily_head = (w->co2_daily_head + 1) % 16;
        if (w->co2_daily_count < 16) w->co2_daily_count += 1;
        w->co2_day_accum = 0.0;
        w->co2_day_hours -= 24.0;
    }

    if (w->co2_daily_count >= 5) {
        double seq[16];
        int n_tot = w->co2_daily_count;
        int start = (n_tot == 16) ? w->co2_daily_head : 0;
        for (int k = 0; k < n_tot; ++k) {
            seq[k] = w->co2_daily_ring[(start + k) % 16];
        }
        int m = (n_tot > 8) ? 8 : n_tot;
        const double* win = &seq[n_tot - m];

        double mean = 0.0;
        for (int k = 0; k < m; ++k) mean += win[k];
        mean /= (double)m;

        double var = 0.0;
        for (int k = 0; k < m; ++k) {
            double d = win[k] - mean;
            var += d * d;
        }
        var /= (double)m;
        double cv = (mean > 100.0) ? sqrt(var) / mean : 0.0;

        /* Lag-1 autocorrelation AR(1) on daily CO2 */
        double mx = 0.0, my = 0.0;
        for (int k = 0; k < m - 1; ++k) {
            mx += win[k];
            my += win[k + 1];
        }
        mx /= (double)(m - 1);
        my /= (double)(m - 1);
        double num = 0.0, sx = 0.0, sy = 0.0;
        for (int k = 0; k < m - 1; ++k) {
            double dx = win[k] - mx;
            double dy = win[k + 1] - my;
            num += dx * dy;
            sx += dx * dx;
            sy += dy * dy;
        }
        double denom = sqrt(sx * sy);
        double r1 = (denom > 1e-9) ? (num / denom) : 0.0;

        w->csd_variance_score = clamp_d((cv - 0.06) / 0.25, 0.0, 1.0);
        w->csd_ar1_score = (cv > 0.03) ? clamp_d((r1 - 0.20) / 0.70, 0.0, 1.0) : 0.0;
    }

    /* Aggregate grid & plant metrics */
    double mold_sum = 0.0;
    double tox_sum = 0.0;
    for (int y = 0; y < ECO_GRID_Y; ++y) {
        for (int x = 0; x < ECO_GRID_X; ++x) {
            mold_sum += clamp_d(w->mold_gC[y][x] / 0.0020, 0.0, 1.0);
            tox_sum += w->soil[0][y][x].tox_gC + w->soil[1][y][x].tox_gC;
        }
    }
    double mean_mold = mold_sum / (double)(ECO_GRID_X * ECO_GRID_Y);
    double mean_tox = tox_sum / (double)(2 * ECO_GRID_X * ECO_GRID_Y);

    int living_plants = 0;
    double health_sum = 0.0;
    double min_health = 1.0;
    for (int i = 0; i < w->plant_count && i < ECO_MAX_PLANTS; ++i) {
        if (w->plants[i].alive) {
            living_plants += 1;
            health_sum += w->plants[i].health;
            if (w->plants[i].health < min_health) min_health = w->plants[i].health;
            if (w->plants[i].health < 0.45 && !(w->plant_stressed_mask & (1u << i))) {
                w->plant_stressed_mask |= (1u << i);
                eco_events_push(w, ECO_EVENT_PLANT_STRESSED, i, w->plants[i].health);
            }
        }
    }
    double mean_health = (living_plants > 0) ? (health_sum / (double)living_plants) : 0.0;

    /* One-shot / debounced threshold events */
    if (!(w->emitted_flags & FLAG_FIRST_CONDENSATION) && w->condensed_water_g > 0.08) {
        w->emitted_flags |= FLAG_FIRST_CONDENSATION;
        eco_events_push(w, ECO_EVENT_FIRST_CONDENSATION, -1, w->condensed_water_g);
    }
    if (!(w->emitted_flags & FLAG_MOLD_EMERGED) && mean_mold > 0.12) {
        w->emitted_flags |= FLAG_MOLD_EMERGED;
        eco_events_push(w, ECO_EVENT_MOLD_EMERGED, -1, mean_mold);
    }
    if (!(w->emitted_flags & FLAG_LOW_O2) && o2_frac < 0.15) {
        w->emitted_flags |= FLAG_LOW_O2;
        eco_events_push(w, ECO_EVENT_LOW_O2, -1, o2_frac);
    }
    if (!(w->emitted_flags & FLAG_HIGH_CO2) && co2_ppm > 25000.0) {
        w->emitted_flags |= FLAG_HIGH_CO2;
        eco_events_push(w, ECO_EVENT_HIGH_CO2, -1, co2_ppm);
    }
    if (!(w->emitted_flags & FLAG_OVERHEAT) && w->air_temp_c > 36.0) {
        w->emitted_flags |= FLAG_OVERHEAT;
        eco_events_push(w, ECO_EVENT_OVERHEAT, -1, w->air_temp_c);
    }

    double sp_mass_gC = fmax(1e-7, w->cfg.animal_species[0].body_mass_mgC * 1e-3);
    int sp_count = (int)llround(w->springtail_gC / sp_mass_gC);
    if (w->initial_springtail_count >= 5) {
        if (!(w->emitted_flags & FLAG_FAUNA_BOOM) && sp_count >= 2 * w->initial_springtail_count) {
            w->emitted_flags |= FLAG_FAUNA_BOOM;
            eco_events_push(w, ECO_EVENT_FAUNA_BOOM, 0, (double)sp_count);
        }
        if (!(w->emitted_flags & FLAG_FAUNA_CRASH) && sp_count <= 2) {
            w->emitted_flags |= FLAG_FAUNA_CRASH;
            eco_events_push(w, ECO_EVENT_FAUNA_CRASH, 0, (double)sp_count);
        }
    }

    if (!(w->emitted_flags & FLAG_WEATHER_SHIFT) && fabs(w->weather_temp_offset_c) > 2.8) {
        w->emitted_flags |= FLAG_WEATHER_SHIFT;
        eco_events_push(w, ECO_EVENT_WEATHER_SHIFT, -1, w->weather_temp_offset_c);
    }

    double snail_mass_gC = fmax(1e-7, w->cfg.animal_species[2].body_mass_mgC * 1e-3);
    int snail_count = (int)llround(w->snail_gC / snail_mass_gC);
    int surge_thresh = (10 > 2 * w->initial_snail_count) ? 10 : (2 * w->initial_snail_count);
    if (w->initial_snail_count >= 1 && !(w->emitted_flags & FLAG_HERBIVORE_SURGE) &&
        (snail_count >= surge_thresh)) {
        w->emitted_flags |= FLAG_HERBIVORE_SURGE;
        eco_events_push(w, ECO_EVENT_HERBIVORE_SURGE, 2, (double)snail_count);
    }

    /* Critical index (combines biophysical state + real-time Critical Slowing Down variance/AR(1)) */
    double c_o2 = clamp_d((0.18 - o2_frac) / 0.08, 0.0, 1.0);
    double c_tox = clamp_d(mean_tox / 0.0012, 0.0, 1.0);
    double c_mold = clamp_d(mean_mold / 0.65, 0.0, 1.0);
    double c_temp = clamp_d((w->air_temp_c - 32.0) / 12.0, 0.0, 1.0);
    double c_health = clamp_d((0.75 - mean_health) / 0.55, 0.0, 1.0);
    double csd_signal = 0.5 * w->csd_variance_score + 0.5 * w->csd_ar1_score;

    w->critical_index = clamp_d(
        0.24 * c_health + 0.18 * c_o2 + 0.16 * c_tox + 0.12 * c_mold + 0.10 * c_temp + 0.20 * csd_signal,
        0.0, 1.0
    );

    /* Duration accumulators for hard collapse rules */
    if (o2_frac < 0.10) w->low_o2_minutes += dt_minutes;
    else w->low_o2_minutes = 0.0;

    if (mean_tox > 0.0012 && w->charcoal_adsorbed_tox_gC >= w->charcoal_capacity_gC - 1e-9) {
        w->high_tox_minutes += dt_minutes;
    } else {
        w->high_tox_minutes = 0.0;
    }

    if (w->air_temp_c > 44.0) w->overheat_minutes += dt_minutes;
    else w->overheat_minutes = fmax(0.0, w->overheat_minutes - 0.25 * dt_minutes);

    if (mean_mold > 0.75) w->high_mold_minutes += dt_minutes;
    else w->high_mold_minutes = 0.0;

    /* Status state machine (sticky COLLAPSED once triggered) */
    if (w->status != ECO_STATUS_COLLAPSED) {
        int collapsed = 0;
        if (w->plant_count > 0 && living_plants == 0) collapsed = 1;
        if (w->low_o2_minutes >= 24.0 * 60.0) collapsed = 1;
        if (w->high_tox_minutes >= 48.0 * 60.0) collapsed = 1;
        if (w->overheat_minutes >= 4.0 * 60.0) collapsed = 1;
        if (w->high_mold_minutes >= 48.0 * 60.0) collapsed = 1;

        if (collapsed) {
            w->status = ECO_STATUS_COLLAPSED;
            if (!(w->emitted_flags & FLAG_COLLAPSED)) {
                w->emitted_flags |= FLAG_COLLAPSED;
                eco_events_push(w, ECO_EVENT_COLLAPSE, -1, w->critical_index);
            }
        } else if (o2_frac < 0.12 || mean_tox > 0.0008 || w->air_temp_c > 38.0 ||
                   mean_mold >= 0.55 || (living_plants == 1 && min_health < 0.20)) {
            w->status = ECO_STATUS_ENDANGERED;
        } else if (w->critical_index > 0.55 || o2_frac < 0.16 || mean_mold >= 0.25 || min_health < 0.45) {
            w->status = ECO_STATUS_WARNING;
            if (!(w->emitted_flags & FLAG_CRITICAL_WARNING)) {
                w->emitted_flags |= FLAG_CRITICAL_WARNING;
                eco_events_push(w, ECO_EVENT_CRITICAL_WARNING, -1, w->critical_index);
            }
        } else {
            w->status = ECO_STATUS_HEALTHY;
        }
    }
}
