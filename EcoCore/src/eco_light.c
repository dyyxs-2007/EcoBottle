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

static double smoothstep01(double x) {
    x = clamp_d(x, 0.0, 1.0);
    return x * x * (3.0 - 2.0 * x);
}

static double circle_overlap_area(double r1, double r2, double d) {
    if (d >= r1 + r2) return 0.0;
    if (d <= fabs(r1 - r2)) {
        double rmin = (r1 < r2) ? r1 : r2;
        return M_PI * rmin * rmin;
    }
    double r1_sq = r1 * r1;
    double r2_sq = r2 * r2;
    double a1 = clamp_d((d * d + r1_sq - r2_sq) / (2.0 * d * r1), -1.0, 1.0);
    double a2 = clamp_d((d * d + r2_sq - r1_sq) / (2.0 * d * r2), -1.0, 1.0);
    double part1 = r1_sq * acos(a1);
    double part2 = r2_sq * acos(a2);
    double root = (-d + r1 + r2) * (d + r1 - r2) * (d - r1 + r2) * (d + r1 + r2);
    double part3 = 0.5 * sqrt(fmax(0.0, root));
    return part1 + part2 - part3;
}

void eco_light_step(eco_world_t* w, double dt_minutes) {
    if (!w || dt_minutes <= 0.0) return;

    /* Evaluate photoperiod at midpoint of step */
    double mid_min = w->sim_time_minutes + 0.5 * dt_minutes;
    double hour = fmod(mid_min / 60.0, 24.0);
    if (hour < 0.0) hour += 24.0;

    double ext_par = 0.0;
    double solar_per_par = 0.25;
    double cfg_par = (w->cfg.light_intensity_umol > 0.0) ? w->cfg.light_intensity_umol : 120.0;

    switch (w->cfg.light_pos) {
        case ECO_LIGHT_GROW_LAMP: {
            /* 07:00 - 19:00 LED schedule with 30-min smooth dawn/dusk ramp */
            if (hour >= 7.0 && hour <= 19.0) {
                double ramp_on = smoothstep01((hour - 7.0) / 0.5);
                double ramp_off = smoothstep01((19.0 - hour) / 0.5);
                ext_par = cfg_par * fmin(ramp_on, ramp_off);
            }
            solar_per_par = 0.22;
            break;
        }
        case ECO_LIGHT_WINDOW_INDIRECT: {
            if (hour >= 6.0 && hour <= 18.0) {
                double s = sin(M_PI * (hour - 6.0) / 12.0);
                double peak = fmax(cfg_par, 160.0);
                ext_par = peak * fmax(0.0, s);
            }
            solar_per_par = 0.45;
            break;
        }
        case ECO_LIGHT_WINDOW_DIRECT: {
            if (hour >= 6.0 && hour <= 18.0) {
                double s = sin(M_PI * (hour - 6.0) / 12.0);
                double peak = fmax(cfg_par, 700.0);
                ext_par = peak * fmax(0.0, s);
            }
            solar_per_par = 1.25;
            break;
        }
        case ECO_LIGHT_SHADED:
        default: {
            if (hour >= 6.0 && hour <= 18.0) {
                double s = sin(M_PI * (hour - 6.0) / 12.0);
                double peak = fmin(cfg_par, 28.0);
                ext_par = peak * fmax(0.0, s);
            }
            solar_per_par = 0.25;
            break;
        }
    }

    double w_light = (w->weather_light_mult > 0.1) ? w->weather_light_mult : 1.0;
    if (w->cfg.light_pos == ECO_LIGHT_GROW_LAMP) {
        w_light = 1.0 + 0.35 * (w_light - 1.0);
    }
    ext_par *= w_light;
    double ext_solar = ext_par * solar_per_par;

    /* Glass transmission attenuated by thickness and condensation fog */
    double fog_factor = clamp_d(w->condensed_water_g / fmax(1.0, 0.004 * w->bottle_surface_area_cm2), 0.0, 1.0);
    double tau = clamp_d(0.92 - 0.008 * w->cfg.glass_thickness_mm - 0.12 * fog_factor, 0.55, 0.92);

    w->current_par_umol = ext_par * tau;
    w->current_solar_wm2 = ext_solar * tau;

    /* Canopy Beer-Lambert light competition (k = 0.6) */
    const double k_ext = 0.6;
    int order[ECO_MAX_PLANTS];
    int n_alive = 0;

    for (int i = 0; i < w->plant_count && i < ECO_MAX_PLANTS; ++i) {
        if (w->plants[i].alive) {
            order[n_alive++] = i;
        } else {
            w->plants[i].intercepted_par = 0.0;
        }
    }

    /* Insertion sort tallest-first (zero heap allocation) */
    for (int a = 1; a < n_alive; ++a) {
        int key = order[a];
        double h_key = w->plants[key].height_cm;
        int b = a - 1;
        while (b >= 0 && w->plants[order[b]].height_cm < h_key) {
            order[b + 1] = order[b];
            --b;
        }
        order[b + 1] = key;
    }

    double shaded_loss_accum = 0.0;
    for (int a = 0; a < n_alive; ++a) {
        int idx = order[a];
        eco_plant_state_t* p = &w->plants[idx];
        double r_self = fmax(0.5, p->canopy_radius_cm);
        double area_self = M_PI * r_self * r_self;

        double lai_above = 0.0;
        for (int b = 0; b < a; ++b) {
            int top_idx = order[b];
            const eco_plant_state_t* top = &w->plants[top_idx];
            if (top->height_cm <= p->height_cm + 0.1) continue;
            if (top->species_index < 0 || top->species_index >= ECO_MAX_PLANT_SPECIES) continue;
            const eco_plant_species_t* sp_top = &w->cfg.plant_species[top->species_index];
            if (!sp_top->valid) continue;

            double r_top = fmax(0.5, top->canopy_radius_cm);
            double area_top = M_PI * r_top * r_top;
            double dx = top->x_cm - p->x_cm;
            double dy = top->y_cm - p->y_cm;
            double dist = sqrt(dx * dx + dy * dy);
            double overlap = circle_overlap_area(r_self, r_top, dist);
            if (overlap <= 0.0) continue;

            double la_top_cm2 = top->leaf_gC * sp_top->sla_cm2_per_gC;
            double lai_top = la_top_cm2 / area_top;
            double overlap_frac = overlap / area_self;
            lai_above += lai_top * overlap_frac;
        }

        double atten = exp(-k_ext * lai_above);
        p->intercepted_par = w->current_par_umol * atten;
        shaded_loss_accum += (1.0 - atten) * w->current_par_umol * 1e-4;
    }

    w->step_flux[ECO_FLUX_LIGHT_COMPETITION] += shaded_loss_accum * (dt_minutes / 60.0);
}
