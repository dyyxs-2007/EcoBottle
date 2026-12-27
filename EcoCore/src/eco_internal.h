#ifndef ECO_INTERNAL_H
#define ECO_INTERNAL_H

#include "eco_core.h"

#define ECO_CONSERVATION_REL_TOL 1e-9
#define ECO_SERIAL_MAGIC 0x45434F57524C4431ULL /* "ECOWRLD1" */

typedef struct eco_rng {
    uint64_t state;
    uint64_t inc;
} eco_rng_t;

typedef struct eco_soil_cell {
    double water_g;
    double dpm_gC;
    double rpm_gC;
    double bio_gC;
    double hum_gC;
    double mineral_n_mg;
    double tox_gC;
    double pore_o2_mol;
    double root_gC;
    double anaerobic_frac;
    double pore_volume_cm3;
    double whc_water_g;
} eco_soil_cell_t;

typedef struct eco_plant_state {
    double x_cm;
    double y_cm;
    double leaf_gC;
    double stem_gC;
    double root_gC;
    double nsc_gC;
    double height_cm;
    double canopy_radius_cm;
    double health;
    double water_stress;
    double light_stress;
    double toxin_stress;
    double intercepted_par;

    int32_t id;
    int32_t species_index;
    int32_t alive;
    int32_t reserved;
} eco_plant_state_t;

struct eco_world {
    uint64_t seed;
    uint64_t step_count;
    double sim_time_minutes;

    eco_rng_t rng;
    eco_config_t cfg;

    /* Derived geometry */
    double bottle_radius_cm;
    double bottle_height_cm;
    double bottle_surface_area_cm2;
    double headspace_volume_L;
    double cell_area_cm2;
    double thermal_capacity_J_per_K;

    /* Air & glass compartment */
    double n_n2_mol;
    double n_o2_mol;
    double n_co2_mol;
    double n_h2o_vapor_mol;
    double air_temp_c;
    double glass_temp_c;
    double condensed_water_g;
    double current_par_umol;
    double current_solar_wm2;

    /* Derived substrate mix properties */
    double mix_microbial_activity;
    double mix_drainage_rate;

    /* Soil 3 layers x 8 x 8 grid + surface mold */
    eco_soil_cell_t soil[ECO_SOIL_LAYERS][ECO_GRID_Y][ECO_GRID_X];
    double mold_gC[ECO_GRID_Y][ECO_GRID_X];
    double charcoal_capacity_gC;
    double charcoal_adsorbed_tox_gC;
    double decor_wood_gC;

    /* Plants */
    int32_t plant_count;
    int32_t status;
    double critical_index;
    eco_plant_state_t plants[ECO_MAX_PLANTS];

    /* Fauna carbon pools */
    double springtail_gC;
    double isopod_gC;
    double snail_gC;
    double predator_gC;
    int32_t initial_springtail_count;
    int32_t initial_isopod_count;
    int32_t initial_snail_count;
    int32_t initial_predator_count;

    /* Stochastic micro-climate waves & rot cascade shock */
    double weather_temp_offset_c;
    double weather_light_mult;
    double weather_update_accum_min;
    double rot_burst_gC;

    /* Step flux accumulators and 12h EMA (used for event attribution) */
    double step_flux[ECO_FLUX_COUNT];
    double ema_flux[ECO_FLUX_COUNT];

    /* Collapse / warning duration trackers & rolling 48h CO2 buffer */
    double low_o2_minutes;
    double high_tox_minutes;
    double overheat_minutes;
    double high_mold_minutes;
    double co2_ring[48];
    double co2_sample_accum_min;
    double co2_day_accum;
    double co2_day_hours;
    double co2_daily_ring[16];
    double csd_variance_score;
    double csd_ar1_score;
    int32_t co2_ring_head;
    int32_t co2_ring_count;
    int32_t co2_daily_head;
    int32_t co2_daily_count;
    uint32_t plant_stressed_mask;
    uint32_t reserved_pad;

    /* Event ring buffer */
    eco_event_t events[ECO_EVENT_QUEUE_CAP];
    int32_t event_head;
    int32_t event_count;
    int32_t emitted_flags;
    int32_t reserved;

    /* Conservation baselines */
    double init_carbon_g;
    double init_oxygen_mol;
    double init_water_equiv_g;
};

/* PCG32 RNG */
void eco_rng_seed(eco_rng_t* rng, uint64_t initstate, uint64_t initseq);
uint32_t eco_rng_u32(eco_rng_t* rng);
double eco_rng_uniform01(eco_rng_t* rng);

/* Conservation & exact stoichiometry helpers */
void eco_conservation_init(eco_world_t* w);
void eco_conservation_compute(const eco_world_t* w, eco_conservation_report_t* out);
void eco_conservation_verify(const eco_world_t* w);
double eco_rxn_photosynthesis(eco_world_t* w, eco_soil_cell_t* water_src, double dn_mol);
double eco_rxn_aerobic_resp(eco_world_t* w, double* o2_pool_mol, double* water_dst_g, double req_gC, double* c_src_gC);
double eco_rxn_anaerobic_ferment(eco_world_t* w, eco_soil_cell_t* cell, double req_gC, double* c_src_gC);
double eco_rxn_oxidize_toxin(eco_world_t* w, eco_soil_cell_t* cell, double req_gC);

/* Air & thermodynamic helpers */
double eco_sat_vapor_pressure_kpa(double temp_c);
double eco_compute_air_rh(const eco_world_t* w);

/* Operator-split process steps */
void eco_light_step(eco_world_t* w, double dt_minutes);
void eco_plant_step(eco_world_t* w, double dt_minutes);
void eco_soil_step(eco_world_t* w, double dt_minutes);
void eco_fauna_step(eco_world_t* w, double dt_minutes);
void eco_mold_step(eco_world_t* w, double dt_minutes);
void eco_air_transport_step(eco_world_t* w, double dt_minutes);
void eco_events_step(eco_world_t* w, double dt_minutes);

/* Event queue helper */
void eco_events_push(eco_world_t* w, eco_event_type_t type, int32_t subject_index, double value);
void eco_plant_pos_to_grid(const eco_world_t* w, double x_cm, double y_cm, int* gx, int* gy);

#endif /* ECO_INTERNAL_H */
