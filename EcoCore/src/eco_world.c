#include "eco_internal.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

typedef struct eco_serial_header {
    uint64_t magic;
    uint32_t abi_version;
    uint32_t world_size;
} eco_serial_header_t;

static double clamp_d(double v, double lo, double hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

uint32_t eco_abi_version(void) {
    return ECO_ABI_VERSION;
}

size_t eco_sizeof_config(void) {
    return sizeof(eco_config_t);
}

size_t eco_sizeof_snapshot(void) {
    return sizeof(eco_snapshot_t);
}

size_t eco_sizeof_event(void) {
    return sizeof(eco_event_t);
}

void eco_config_default(eco_config_t* cfg) {
    if (!cfg) return;
    memset(cfg, 0, sizeof(*cfg));

    cfg->volume_L = 3.0;
    cfg->opening_diameter_cm = 10.0;
    cfg->glass_thickness_mm = 3.0;
    cfg->drainage_thickness_cm = 2.5;
    cfg->charcoal_thickness_cm = 0.8;
    cfg->substrate_thickness_cm = 5.0;

    /* Default terrarium mix: 40% peat, 20% coco coir, 25% akadama, 10% leaf mold, 5% river sand */
    cfg->substrate_fracs[0] = 0.40;
    cfg->substrate_fracs[1] = 0.20;
    cfg->substrate_fracs[2] = 0.25;
    cfg->substrate_fracs[3] = 0.10;
    cfg->substrate_fracs[4] = 0.05;
    cfg->substrate_fracs[5] = 0.00;

    cfg->initial_water_mL = 180.0;
    cfg->initial_temp_c = 22.0;
    cfg->initial_rh = 0.78;
    cfg->ambient_temp_c = 22.0;
    cfg->light_intensity_umol = 120.0;
    cfg->decor_wood_gC = 8.0;
    cfg->decor_stone_g = 120.0;

    cfg->bottle_shape = ECO_SHAPE_CYLINDER;
    cfg->drainage_type = ECO_DRAINAGE_LECA;
    cfg->barrier_type = ECO_BARRIER_NONWOVEN;
    cfg->light_pos = ECO_LIGHT_GROW_LAMP;
    cfg->init_springtails = 30;
    cfg->init_isopods = 6;
    cfg->init_snails = 0;
    cfg->init_predators = 0;
    cfg->plant_count = 2;
    cfg->param_version = 2;

    /* Baseline default plant species 0 (Fittonia-like) & 1 (Moss-like) */
    cfg->plant_species[0].species_code = 0;
    cfg->plant_species[0].valid = 1;
    cfg->plant_species[0].light_comp_umol_m2_s = 8.0;
    cfg->plant_species[0].light_sat_umol_m2_s = 160.0;
    cfg->plant_species[0].pmax_ref_umol_m2_s = 7.5;
    cfg->plant_species[0].alpha_quantum_yield = 0.055;
    cfg->plant_species[0].theta_curvature = 0.72;
    cfg->plant_species[0].co2_comp_ppm = 45.0;
    cfg->plant_species[0].co2_kc_ppm = 320.0;
    cfg->plant_species[0].t_opt_c = 23.0;
    cfg->plant_species[0].t_min_c = 12.0;
    cfg->plant_species[0].t_max_c = 34.0;
    cfg->plant_species[0].q10_resp = 2.0;
    cfg->plant_species[0].r_maint_ref_per_day = 0.015;
    cfg->plant_species[0].growth_eff = 0.75;
    cfg->plant_species[0].alloc_leaf = 0.52;
    cfg->plant_species[0].alloc_stem = 0.23;
    cfg->plant_species[0].alloc_root = 0.25;
    cfg->plant_species[0].max_height_cm = 14.0;
    cfg->plant_species[0].max_canopy_radius_cm = 8.5;
    cfg->plant_species[0].sla_cm2_per_gC = 420.0;
    cfg->plant_species[0].wfps_rot_threshold = 0.84;
    cfg->plant_species[0].wfps_drought_threshold = 0.28;
    cfg->plant_species[0].shade_tolerance = 0.85;
    cfg->plant_species[0].n_demand_mg_per_gC = 28.0;
    cfg->plant_species[0].litter_cn_ratio = 24.0;
    cfg->plant_species[0].dpm_rpm_ratio = 1.6;
    cfg->plant_species[0].stomatal_cond_max = 0.35;

    cfg->plant_species[1] = cfg->plant_species[0];
    cfg->plant_species[1].species_code = 6;
    cfg->plant_species[1].is_moss = 1;
    cfg->plant_species[1].pmax_ref_umol_m2_s = 3.4;
    cfg->plant_species[1].max_height_cm = 4.5;
    cfg->plant_species[1].alloc_leaf = 0.82;
    cfg->plant_species[1].alloc_stem = 0.13;
    cfg->plant_species[1].alloc_root = 0.05;
    cfg->plant_species[1].sla_cm2_per_gC = 280.0;

    cfg->plants[0].species_index = 0;
    cfg->plants[0].x_cm = -2.0;
    cfg->plants[0].y_cm = 0.0;
    cfg->plants[0].init_leaf_gC = 0.40;
    cfg->plants[0].init_stem_gC = 0.18;
    cfg->plants[0].init_root_gC = 0.20;
    cfg->plants[0].init_nsc_gC = 0.08;
    cfg->plants[0].init_height_cm = 5.0;
    cfg->plants[0].init_canopy_radius_cm = 3.5;

    cfg->plants[1].species_index = 1;
    cfg->plants[1].x_cm = 2.0;
    cfg->plants[1].y_cm = 1.0;
    cfg->plants[1].init_leaf_gC = 0.35;
    cfg->plants[1].init_stem_gC = 0.06;
    cfg->plants[1].init_root_gC = 0.02;
    cfg->plants[1].init_nsc_gC = 0.05;
    cfg->plants[1].init_height_cm = 2.0;
    cfg->plants[1].init_canopy_radius_cm = 4.0;

    /* Default animal species */
    cfg->animal_species[0].species_code = 0;
    cfg->animal_species[0].valid = 1;
    cfg->animal_species[0].t_opt_c = 22.0;
    cfg->animal_species[0].t_min_c = 6.0;
    cfg->animal_species[0].t_max_c = 33.0;
    cfg->animal_species[0].rh_opt = 0.90;
    cfg->animal_species[0].rh_min = 0.65;
    cfg->animal_species[0].rh_max = 1.0;
    cfg->animal_species[0].diet_mold_frac = 0.85;
    cfg->animal_species[0].diet_litter_frac = 0.15;
    cfg->animal_species[0].diet_live_plant_frac = 0.0;
    cfg->animal_species[0].diet_prey_frac = 0.0;
    cfg->animal_species[0].r_intrinsic_per_day = 0.14;
    cfg->animal_species[0].o2_min_frac = 0.08;
    cfg->animal_species[0].body_mass_mgC = 0.015;
    cfg->animal_species[0].grazing_rate_mgC_per_ind_day = 0.012;
    cfg->animal_species[0].assimilation_eff = 0.45;
    cfg->animal_species[0].resp_rate_per_day = 0.09;
    cfg->animal_species[0].carrying_capacity_per_L = 180.0;

    cfg->animal_species[1].species_code = 1;
    cfg->animal_species[1].valid = 1;
    cfg->animal_species[1].t_opt_c = 24.0;
    cfg->animal_species[1].t_min_c = 12.0;
    cfg->animal_species[1].t_max_c = 34.0;
    cfg->animal_species[1].rh_opt = 0.88;
    cfg->animal_species[1].rh_min = 0.60;
    cfg->animal_species[1].rh_max = 1.0;
    cfg->animal_species[1].diet_mold_frac = 0.20;
    cfg->animal_species[1].diet_litter_frac = 0.80;
    cfg->animal_species[1].diet_live_plant_frac = 0.0;
    cfg->animal_species[1].diet_prey_frac = 0.0;
    cfg->animal_species[1].r_intrinsic_per_day = 0.045;
    cfg->animal_species[1].o2_min_frac = 0.10;
    cfg->animal_species[1].body_mass_mgC = 0.35;
    cfg->animal_species[1].grazing_rate_mgC_per_ind_day = 0.18;
    cfg->animal_species[1].assimilation_eff = 0.35;
    cfg->animal_species[1].resp_rate_per_day = 0.055;
    cfg->animal_species[1].carrying_capacity_per_L = 25.0;

    /* Animal species 2: Herbivorous Amber Micro-Snail */
    cfg->animal_species[2].species_code = 2;
    cfg->animal_species[2].valid = 1;
    cfg->animal_species[2].t_opt_c = 21.5;
    cfg->animal_species[2].t_min_c = 10.0;
    cfg->animal_species[2].t_max_c = 31.0;
    cfg->animal_species[2].rh_opt = 0.92;
    cfg->animal_species[2].rh_min = 0.72;
    cfg->animal_species[2].rh_max = 1.0;
    cfg->animal_species[2].diet_mold_frac = 0.10;
    cfg->animal_species[2].diet_litter_frac = 0.25;
    cfg->animal_species[2].diet_live_plant_frac = 0.65;
    cfg->animal_species[2].diet_prey_frac = 0.0;
    cfg->animal_species[2].r_intrinsic_per_day = 0.055;
    cfg->animal_species[2].o2_min_frac = 0.12;
    cfg->animal_species[2].body_mass_mgC = 1.8;
    cfg->animal_species[2].grazing_rate_mgC_per_ind_day = 0.72;
    cfg->animal_species[2].assimilation_eff = 0.34;
    cfg->animal_species[2].resp_rate_per_day = 0.045;
    cfg->animal_species[2].carrying_capacity_per_L = 10.0;

    /* Animal species 3: Carnivorous Soil Pseudoscorpion */
    cfg->animal_species[3].species_code = 3;
    cfg->animal_species[3].valid = 1;
    cfg->animal_species[3].t_opt_c = 23.0;
    cfg->animal_species[3].t_min_c = 12.0;
    cfg->animal_species[3].t_max_c = 33.0;
    cfg->animal_species[3].rh_opt = 0.85;
    cfg->animal_species[3].rh_min = 0.58;
    cfg->animal_species[3].rh_max = 1.0;
    cfg->animal_species[3].diet_mold_frac = 0.0;
    cfg->animal_species[3].diet_litter_frac = 0.0;
    cfg->animal_species[3].diet_live_plant_frac = 0.0;
    cfg->animal_species[3].diet_prey_frac = 1.0;
    cfg->animal_species[3].r_intrinsic_per_day = 0.038;
    cfg->animal_species[3].o2_min_frac = 0.12;
    cfg->animal_species[3].body_mass_mgC = 0.65;
    cfg->animal_species[3].grazing_rate_mgC_per_ind_day = 0.34;
    cfg->animal_species[3].assimilation_eff = 0.42;
    cfg->animal_species[3].resp_rate_per_day = 0.052;
    cfg->animal_species[3].carrying_capacity_per_L = 5.0;

    /* Default substrate physical specs (matches substrates.json order) */
    const double whc[6]  = {0.72, 0.65, 0.34, 0.58, 0.14, 0.54};
    const double por[6]  = {0.88, 0.86, 0.62, 0.76, 0.40, 0.72};
    const double rho[6]  = {0.14, 0.12, 0.72, 0.32, 1.52, 0.58};
    const double oc[6]   = {42.0, 38.0,  1.2, 64.0,  0.4, 52.0};
    const double dpm[6]  = {0.04, 0.05, 0.05, 0.18, 0.05, 0.14};
    const double rpm[6]  = {0.36, 0.45, 0.15, 0.40, 0.15, 0.34};
    const double bio[6]  = {0.02, 0.01, 0.05, 0.06, 0.05, 0.07};
    const double hum[6]  = {0.58, 0.49, 0.75, 0.36, 0.75, 0.45};
    const double act[6]  = {0.35, 0.25, 0.12, 0.82, 0.08, 0.90};
    const double mn[6]   = {45.0, 25.0,  8.0, 140.0, 3.0, 110.0};
    const double phv[6]  = {4.5,  5.8,  6.6,  6.2,  7.0,  5.9};
    const double drn[6]  = {0.35, 0.48, 0.82, 0.45, 0.95, 0.40};

    for (int i = 0; i < ECO_SUBSTRATE_COUNT; ++i) {
        cfg->substrates[i].substrate_code = i;
        cfg->substrates[i].valid = 1;
        cfg->substrates[i].water_holding_capacity = whc[i];
        cfg->substrates[i].porosity = por[i];
        cfg->substrates[i].bulk_density_g_per_cm3 = rho[i];
        cfg->substrates[i].initial_oc_gC_per_L = oc[i];
        cfg->substrates[i].initial_dpm_frac = dpm[i];
        cfg->substrates[i].initial_rpm_frac = rpm[i];
        cfg->substrates[i].initial_bio_frac = bio[i];
        cfg->substrates[i].initial_hum_frac = hum[i];
        cfg->substrates[i].initial_microbial_activity = act[i];
        cfg->substrates[i].initial_mineral_n_mg_per_L = mn[i];
        cfg->substrates[i].ph = phv[i];
        cfg->substrates[i].drainage_rate = drn[i];
    }
}

eco_world_t* eco_create(const eco_config_t* cfg, uint64_t seed) {
    eco_world_t* w = (eco_world_t*)calloc(1, sizeof(eco_world_t));
    if (!w) return NULL;

    if (cfg) {
        w->cfg = *cfg;
    } else {
        eco_config_default(&w->cfg);
    }

    w->seed = seed;
    eco_rng_seed(&w->rng, seed, 0x9E3779B97F4A7C15ULL ^ seed);

    /* Sanitize basic physical bounds */
    double vol_L = clamp_d(w->cfg.volume_L, 0.5, 10.0);
    double sub_cm = clamp_d(w->cfg.substrate_thickness_cm, 1.0, 12.0);
    double drn_cm = (w->cfg.drainage_type == ECO_DRAINAGE_NONE) ? 0.0 : clamp_d(w->cfg.drainage_thickness_cm, 0.0, 6.0);
    double char_cm = clamp_d(w->cfg.charcoal_thickness_cm, 0.0, 3.0);

    /* Approximate geometry from volume (aspect ratio h ~= 2.2 * r for cylinder, adjusted by shape) */
    double vol_cm3 = vol_L * 1000.0;
    double radius_cm = cbrt(vol_cm3 / (2.2 * M_PI));
    if (w->cfg.bottle_shape == ECO_SHAPE_SPHERE) {
        radius_cm = cbrt((3.0 * vol_cm3) / (4.0 * M_PI));
        w->bottle_height_cm = 2.0 * radius_cm;
        w->bottle_surface_area_cm2 = 4.0 * M_PI * radius_cm * radius_cm;
    } else if (w->cfg.bottle_shape == ECO_SHAPE_WINE) {
        radius_cm = cbrt(vol_cm3 / (3.0 * M_PI));
        w->bottle_height_cm = 3.0 * radius_cm;
        w->bottle_surface_area_cm2 = 2.0 * M_PI * radius_cm * (radius_cm + w->bottle_height_cm);
    } else if (w->cfg.bottle_shape == ECO_SHAPE_APOTHECARY) {
        radius_cm = cbrt(vol_cm3 / (2.05 * M_PI));
        w->bottle_height_cm = 2.05 * radius_cm;
        w->bottle_surface_area_cm2 = 2.0 * M_PI * radius_cm * (radius_cm + w->bottle_height_cm);
    } else if (w->cfg.bottle_shape == ECO_SHAPE_FLASK) {
        radius_cm = cbrt(vol_cm3 / (1.65 * M_PI));
        w->bottle_height_cm = 2.65 * radius_cm;
        w->bottle_surface_area_cm2 = 1.85 * M_PI * radius_cm * (radius_cm + w->bottle_height_cm);
    } else if (w->cfg.bottle_shape == ECO_SHAPE_HEXAGON) {
        radius_cm = cbrt(vol_cm3 / (2.35 * M_PI));
        w->bottle_height_cm = 2.35 * radius_cm;
        w->bottle_surface_area_cm2 = 2.0 * M_PI * radius_cm * (radius_cm + w->bottle_height_cm);
    } else {
        w->bottle_height_cm = 2.2 * radius_cm;
        w->bottle_surface_area_cm2 = 2.0 * M_PI * radius_cm * (radius_cm + w->bottle_height_cm);
    }
    w->bottle_radius_cm = radius_cm;

    double cross_area_cm2 = M_PI * radius_cm * radius_cm;
    double num_cells = (double)(ECO_GRID_X * ECO_GRID_Y);
    w->cell_area_cm2 = cross_area_cm2 / num_cells;

    double total_solid_cm = sub_cm + drn_cm + char_cm;
    double solid_vol_L = (cross_area_cm2 * total_solid_cm) / 1000.0;
    w->headspace_volume_L = fmax(0.2 * vol_L, vol_L - solid_vol_L);

    /* Weighted substrate blend */
    double frac_sum = 0.0;
    double fracs[ECO_SUBSTRATE_COUNT];
    for (int i = 0; i < ECO_SUBSTRATE_COUNT; ++i) {
        fracs[i] = fmax(0.0, w->cfg.substrate_fracs[i]);
        frac_sum += fracs[i];
    }
    if (frac_sum <= 1e-9) {
        fracs[0] = 1.0;
        frac_sum = 1.0;
    }
    for (int i = 0; i < ECO_SUBSTRATE_COUNT; ++i) {
        fracs[i] /= frac_sum;
    }

    double mix_whc = 0.0, mix_por = 0.0;
    double mix_dpm = 0.0, mix_rpm = 0.0, mix_bio = 0.0, mix_hum = 0.0;
    double mix_n_mg_L = 0.0;
    double mix_act = 0.0, mix_drn = 0.0;

    for (int i = 0; i < ECO_SUBSTRATE_COUNT; ++i) {
        const eco_substrate_spec_t* s = &w->cfg.substrates[i];
        double f = fracs[i];
        mix_whc += f * s->water_holding_capacity;
        mix_por += f * s->porosity;
        mix_dpm += f * s->initial_oc_gC_per_L * s->initial_dpm_frac;
        mix_rpm += f * s->initial_oc_gC_per_L * s->initial_rpm_frac;
        mix_bio += f * s->initial_oc_gC_per_L * s->initial_bio_frac;
        mix_hum += f * s->initial_oc_gC_per_L * s->initial_hum_frac;
        mix_n_mg_L += f * s->initial_mineral_n_mg_per_L;
        mix_act += f * s->initial_microbial_activity;
        mix_drn += f * s->drainage_rate;
    }
    w->mix_microbial_activity = clamp_d(mix_act, 0.05, 1.5);
    w->mix_drainage_rate = clamp_d(mix_drn, 0.05, 1.0);

    /* Air initialization using ideal gas law */
    w->air_temp_c = clamp_d(w->cfg.initial_temp_c, 5.0, 40.0);
    w->glass_temp_c = w->air_temp_c;
    double temp_k = w->air_temp_c + 273.15;
    double vol_m3 = w->headspace_volume_L * 1e-3;
    double total_air_mol = (ECO_STD_PRESSURE_PA * vol_m3) / (ECO_GAS_R * temp_k);

    double rh_init = clamp_d(w->cfg.initial_rh, 0.05, 1.0);
    double p_sat_pa = eco_sat_vapor_pressure_kpa(w->air_temp_c) * 1000.0;
    double p_v_pa = rh_init * p_sat_pa;
    double h2o_frac = clamp_d(p_v_pa / ECO_STD_PRESSURE_PA, 0.0, 0.25);

    w->n_h2o_vapor_mol = total_air_mol * h2o_frac;
    double dry_air_mol = total_air_mol - w->n_h2o_vapor_mol;
    w->n_o2_mol = dry_air_mol * 0.2095;
    w->n_co2_mol = dry_air_mol * 420e-6;
    w->n_n2_mol = dry_air_mol - w->n_o2_mol - w->n_co2_mol;

    /* Soil 8x8x3 initialization */
    double layer_thick[ECO_SOIL_LAYERS];
    layer_thick[0] = 0.5 * sub_cm;
    layer_thick[1] = 0.5 * sub_cm;
    layer_thick[2] = drn_cm;

    double drainage_por = (w->cfg.drainage_type == ECO_DRAINAGE_LECA) ? 0.52 :
                          (w->cfg.drainage_type == ECO_DRAINAGE_GRAVEL ? 0.38 : 0.05);
    double drainage_whc = (w->cfg.drainage_type == ECO_DRAINAGE_LECA) ? 0.16 :
                          (w->cfg.drainage_type == ECO_DRAINAGE_GRAVEL ? 0.04 : 0.02);

    double total_water_g = fmax(0.0, w->cfg.initial_water_mL);
    double layer_water_share[ECO_SOIL_LAYERS];
    if (drn_cm > 0.0) {
        layer_water_share[0] = 0.45;
        layer_water_share[1] = 0.45;
        layer_water_share[2] = 0.10;
    } else {
        layer_water_share[0] = 0.50;
        layer_water_share[1] = 0.50;
        layer_water_share[2] = 0.00;
    }

    for (int l = 0; l < ECO_SOIL_LAYERS; ++l) {
        double cell_vol_cm3 = w->cell_area_cm2 * layer_thick[l];
        double cell_vol_L = cell_vol_cm3 / 1000.0;
        double por = (l < 2) ? mix_por : drainage_por;
        double whc = (l < 2) ? mix_whc : drainage_whc;
        double pore_cm3 = fmax(1e-6, cell_vol_cm3 * por);

        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                eco_soil_cell_t* c = &w->soil[l][y][x];
                c->pore_volume_cm3 = pore_cm3;
                c->whc_water_g = cell_vol_cm3 * whc;
                c->water_g = (total_water_g * layer_water_share[l]) / num_cells;

                if (l < 2) {
                    /* Deterministic slight micro-heterogeneity (+/-2%) for organic pools */
                    double jitter = 0.98 + 0.04 * eco_rng_uniform01(&w->rng);
                    c->dpm_gC = mix_dpm * cell_vol_L * jitter;
                    c->rpm_gC = mix_rpm * cell_vol_L * jitter;
                    c->bio_gC = mix_bio * cell_vol_L * jitter;
                    c->hum_gC = mix_hum * cell_vol_L * jitter;
                    c->mineral_n_mg = mix_n_mg_L * cell_vol_L;
                }
                double wfps = clamp_d(c->water_g / pore_cm3, 0.0, 1.0);
                double air_pore_cm3 = pore_cm3 * (1.0 - wfps);
                double air_pore_m3 = air_pore_cm3 * 1e-6;
                c->pore_o2_mol = 0.2095 * (ECO_STD_PRESSURE_PA * air_pore_m3) / (ECO_GAS_R * temp_k);
                c->anaerobic_frac = 1.0 / (1.0 + exp(-12.0 * (wfps - 0.65)));
            }
        }
    }

    /* Activated charcoal adsorption capacity (~0.12 gC tox per cm thickness * cross-sectional factor) */
    w->charcoal_capacity_gC = char_cm * (cross_area_cm2 / 100.0) * 0.15;
    w->charcoal_adsorbed_tox_gC = 0.0;
    w->decor_wood_gC = fmax(0.0, w->cfg.decor_wood_gC);

    /* Thermal capacity: air + soil solids/water + decor stone */
    w->thermal_capacity_J_per_K = 1200.0 * vol_L + 4.184 * total_water_g + 0.84 * fmax(0.0, w->cfg.decor_stone_g);

    /* Plants */
    int32_t pcount = w->cfg.plant_count;
    if (pcount < 0) pcount = 0;
    if (pcount > ECO_MAX_PLANTS) pcount = ECO_MAX_PLANTS;
    w->plant_count = pcount;

    for (int i = 0; i < pcount; ++i) {
        const eco_plant_init_t* pi = &w->cfg.plants[i];
        eco_plant_state_t* ps = &w->plants[i];
        ps->id = i + 1;
        ps->species_index = pi->species_index;
        ps->x_cm = pi->x_cm;
        ps->y_cm = pi->y_cm;
        ps->leaf_gC = fmax(0.0, pi->init_leaf_gC);
        ps->stem_gC = fmax(0.0, pi->init_stem_gC);
        ps->root_gC = fmax(0.0, pi->init_root_gC);
        ps->nsc_gC = fmax(0.0, pi->init_nsc_gC);
        ps->height_cm = fmax(0.1, pi->init_height_cm);
        ps->canopy_radius_cm = fmax(0.5, pi->init_canopy_radius_cm);
        ps->health = 1.0;
        ps->alive = 1;
    }

    /* Fauna carbon pools */
    double sp_mass_gC = w->cfg.animal_species[0].body_mass_mgC * 1e-3;
    double iso_mass_gC = w->cfg.animal_species[1].body_mass_mgC * 1e-3;
    double snail_mass_gC = w->cfg.animal_species[2].body_mass_mgC * 1e-3;
    double pred_mass_gC = w->cfg.animal_species[3].body_mass_mgC * 1e-3;
    if (sp_mass_gC <= 0.0) sp_mass_gC = 0.000015;
    if (iso_mass_gC <= 0.0) iso_mass_gC = 0.00035;
    if (snail_mass_gC <= 0.0) snail_mass_gC = 0.0018;
    if (pred_mass_gC <= 0.0) pred_mass_gC = 0.00065;
    w->initial_springtail_count = (w->cfg.init_springtails > 0 ? w->cfg.init_springtails : 0);
    w->initial_isopod_count = (w->cfg.init_isopods > 0 ? w->cfg.init_isopods : 0);
    w->initial_snail_count = (w->cfg.init_snails > 0 ? w->cfg.init_snails : 0);
    w->initial_predator_count = (w->cfg.init_predators > 0 ? w->cfg.init_predators : 0);
    w->springtail_gC = (double)w->initial_springtail_count * sp_mass_gC;
    w->isopod_gC = (double)w->initial_isopod_count * iso_mass_gC;
    w->snail_gC = (double)w->initial_snail_count * snail_mass_gC;
    w->predator_gC = (double)w->initial_predator_count * pred_mass_gC;

    w->weather_temp_offset_c = 0.0;
    w->weather_light_mult = 1.0;
    w->weather_update_accum_min = 0.0;
    w->rot_burst_gC = 0.0;

    /* Baseline trace dormant fungal spore carbon (0.00001 gC/cell -> 0.5% initial coverage) */
    for (int y = 0; y < ECO_GRID_Y; ++y) {
        for (int x = 0; x < ECO_GRID_X; ++x) {
            w->mold_gC[y][x] = 0.00001;
        }
    }

    w->status = ECO_STATUS_HEALTHY;
    w->critical_index = 0.0;

    eco_conservation_init(w);
    return w;
}

void eco_step(eco_world_t* w, double dt_minutes) {
    if (!w || dt_minutes <= 0.0) return;

    double ema_decay = exp(-dt_minutes / 720.0);
    for (int i = 0; i < ECO_FLUX_COUNT; ++i) {
        w->step_flux[i] = 0.0;
        w->ema_flux[i] *= ema_decay;
    }

    /* Operator-splitting order:
     * Environment/Light -> Plant physiology -> Soil -> Fauna -> Mold -> Air/Water transport -> Events -> Conservation
     */
    eco_light_step(w, dt_minutes);
    eco_plant_step(w, dt_minutes);
    eco_soil_step(w, dt_minutes);
    eco_fauna_step(w, dt_minutes);
    eco_mold_step(w, dt_minutes);
    eco_air_transport_step(w, dt_minutes);

    for (int i = 0; i < ECO_FLUX_COUNT; ++i) {
        w->ema_flux[i] += fabs(w->step_flux[i]);
    }

    w->sim_time_minutes += dt_minutes;
    w->step_count += 1u;

    eco_events_step(w, dt_minutes);
    eco_conservation_verify(w);
}

void eco_advance(eco_world_t* w, double total_minutes, double max_dt) {
    if (!w || total_minutes <= 0.0) return;
    double step_cap = (max_dt > 0.0) ? max_dt : 10.0;
    double remaining = total_minutes;

    while (remaining > 1e-12) {
        double dt = (remaining > step_cap) ? step_cap : remaining;
        eco_step(w, dt);
        remaining -= dt;
    }
}

void eco_snapshot(const eco_world_t* w, eco_snapshot_t* out) {
    if (!w || !out) return;
    memset(out, 0, sizeof(*out));

    out->sim_time_minutes = w->sim_time_minutes;
    out->step_count = w->step_count;

    double dry_mol = w->n_n2_mol + w->n_o2_mol + w->n_co2_mol;
    out->air_o2_frac = (dry_mol > 1e-12) ? (w->n_o2_mol / dry_mol) : 0.0;
    out->air_co2_ppm = (dry_mol > 1e-12) ? (w->n_co2_mol / dry_mol) * 1e6 : 0.0;
    out->air_rh = eco_compute_air_rh(w);
    out->air_temp_c = w->air_temp_c;
    out->glass_temp_c = w->glass_temp_c;
    out->condensed_water_g = w->condensed_water_g;
    out->n_o2_mol = w->n_o2_mol;
    out->n_co2_mol = w->n_co2_mol;
    out->n_h2o_vapor_mol = w->n_h2o_vapor_mol;

    double soil_water_sum = 0.0;
    double wfps_sum = 0.0;
    double anaer_sum = 0.0;
    double tox_sum = 0.0;
    double active_cells = 0.0;

    for (int l = 0; l < ECO_SOIL_LAYERS; ++l) {
        for (int y = 0; y < ECO_GRID_Y; ++y) {
            for (int x = 0; x < ECO_GRID_X; ++x) {
                const eco_soil_cell_t* c = &w->soil[l][y][x];
                double wfps = (c->pore_volume_cm3 > 1e-3)
                            ? clamp_d(c->water_g / c->pore_volume_cm3, 0.0, 1.0)
                            : 0.0;
                out->soil_wfps[l][y][x] = wfps;
                out->soil_anaerobic[l][y][x] = (c->pore_volume_cm3 > 1e-3) ? c->anaerobic_frac : 0.0;
                soil_water_sum += c->water_g;
                if (l < 2 && c->pore_volume_cm3 > 1e-3) {
                    wfps_sum += wfps;
                    anaer_sum += c->anaerobic_frac;
                    tox_sum += c->tox_gC;
                    active_cells += 1.0;
                }
            }
        }
    }

    out->total_soil_water_g = soil_water_sum;
    out->mean_soil_wfps = (active_cells > 0.0) ? (wfps_sum / active_cells) : 0.0;
    out->mean_soil_anaerobic = (active_cells > 0.0) ? (anaer_sum / active_cells) : 0.0;
    out->mean_soil_tox_gC = (active_cells > 0.0) ? (tox_sum / active_cells) : 0.0;

    if (w->charcoal_capacity_gC > 1e-12) {
        double rem = (w->charcoal_capacity_gC - w->charcoal_adsorbed_tox_gC) / w->charcoal_capacity_gC;
        out->charcoal_remaining_frac = clamp_d(rem, 0.0, 1.0);
    } else {
        out->charcoal_remaining_frac = 0.0;
    }

    double mold_sum = 0.0;
    double mold_max = 0.0;
    for (int y = 0; y < ECO_GRID_Y; ++y) {
        for (int x = 0; x < ECO_GRID_X; ++x) {
            /* Coverage proxy saturates at ~0.0020 gC per cell (thin surface hyphal mat) */
            double cov = clamp_d(w->mold_gC[y][x] / 0.0020, 0.0, 1.0);
            out->mold_coverage[y][x] = cov;
            mold_sum += cov;
            if (cov > mold_max) mold_max = cov;
        }
    }
    out->mean_mold_coverage = mold_sum / (double)(ECO_GRID_Y * ECO_GRID_X);
    out->max_mold_coverage = mold_max;

    double sp_mass_gC = w->cfg.animal_species[0].body_mass_mgC * 1e-3;
    double iso_mass_gC = w->cfg.animal_species[1].body_mass_mgC * 1e-3;
    double snail_mass_gC = w->cfg.animal_species[2].body_mass_mgC * 1e-3;
    double pred_mass_gC = w->cfg.animal_species[3].body_mass_mgC * 1e-3;
    out->springtail_count = (sp_mass_gC > 0.0) ? (int32_t)llround(w->springtail_gC / sp_mass_gC) : 0;
    out->isopod_count = (iso_mass_gC > 0.0) ? (int32_t)llround(w->isopod_gC / iso_mass_gC) : 0;
    out->snail_count = (snail_mass_gC > 0.0) ? (int32_t)llround(w->snail_gC / snail_mass_gC) : 0;
    out->predator_count = (pred_mass_gC > 0.0) ? (int32_t)llround(w->predator_gC / pred_mass_gC) : 0;
    out->weather_temp_offset_c = w->weather_temp_offset_c;
    out->weather_light_mult = w->weather_light_mult;

    double plant_c = 0.0;
    int32_t living = 0;
    out->plant_count = w->plant_count;
    for (int i = 0; i < w->plant_count && i < ECO_MAX_PLANTS; ++i) {
        const eco_plant_state_t* ps = &w->plants[i];
        eco_plant_snapshot_t* dst = &out->plants[i];
        dst->id = ps->id;
        dst->species_index = ps->species_index;
        dst->alive = ps->alive;
        dst->x_cm = ps->x_cm;
        dst->y_cm = ps->y_cm;
        dst->leaf_gC = ps->leaf_gC;
        dst->stem_gC = ps->stem_gC;
        dst->root_gC = ps->root_gC;
        dst->nsc_gC = ps->nsc_gC;
        dst->height_cm = ps->height_cm;
        dst->canopy_radius_cm = ps->canopy_radius_cm;
        if (ps->species_index >= 0 && ps->species_index < ECO_MAX_PLANT_SPECIES) {
            dst->leaf_area_cm2 = ps->leaf_gC * w->cfg.plant_species[ps->species_index].sla_cm2_per_gC;
        }
        dst->health = ps->health;
        dst->water_stress = ps->water_stress;
        dst->light_stress = ps->light_stress;
        dst->toxin_stress = ps->toxin_stress;
        dst->intercepted_par = ps->intercepted_par;

        plant_c += ps->leaf_gC + ps->stem_gC + ps->root_gC + ps->nsc_gC;
        if (ps->alive) living += 1;
    }

    out->total_plant_carbon_g = plant_c;
    out->living_plant_count = living;
    out->status = w->status;
    out->critical_index = w->critical_index;

    eco_conservation_compute(w, &out->conservation);
}

int eco_poll_events(eco_world_t* w, eco_event_t* buf, int cap) {
    if (!w || !buf || cap <= 0) return 0;
    int count = 0;
    while (count < cap && w->event_count > 0) {
        buf[count] = w->events[w->event_head];
        w->event_head = (w->event_head + 1) % ECO_EVENT_QUEUE_CAP;
        w->event_count -= 1;
        count += 1;
    }
    return count;
}

void eco_conservation_check(const eco_world_t* w, eco_conservation_report_t* out) {
    if (!w || !out) return;
    eco_conservation_compute(w, out);
}

size_t eco_world_serialized_size(void) {
    return sizeof(eco_serial_header_t) + sizeof(eco_world_t);
}

int eco_world_serialize(const eco_world_t* w, void* buf, size_t cap) {
    size_t needed = eco_world_serialized_size();
    if (!w || !buf || cap < needed) return -1;

    eco_serial_header_t hdr;
    hdr.magic = ECO_SERIAL_MAGIC;
    hdr.abi_version = ECO_ABI_VERSION;
    hdr.world_size = (uint32_t)sizeof(eco_world_t);

    uint8_t* dst = (uint8_t*)buf;
    memcpy(dst, &hdr, sizeof(hdr));
    memcpy(dst + sizeof(hdr), w, sizeof(eco_world_t));
    return (int)needed;
}

eco_world_t* eco_world_deserialize(const void* buf, size_t size) {
    if (!buf || size != eco_world_serialized_size()) return NULL;

    eco_serial_header_t hdr;
    const uint8_t* src = (const uint8_t*)buf;
    memcpy(&hdr, src, sizeof(hdr));
    if (hdr.magic != ECO_SERIAL_MAGIC ||
        hdr.abi_version != ECO_ABI_VERSION ||
        hdr.world_size != (uint32_t)sizeof(eco_world_t)) {
        return NULL;
    }

    eco_world_t* w = (eco_world_t*)malloc(sizeof(eco_world_t));
    if (!w) return NULL;
    memcpy(w, src + sizeof(hdr), sizeof(eco_world_t));
    return w;
}

void eco_destroy(eco_world_t* w) {
    free(w);
}
