#ifndef ECO_CORE_H
#define ECO_CORE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ECO_ABI_VERSION 2u

#define ECO_GRID_X 8
#define ECO_GRID_Y 8
#define ECO_SOIL_LAYERS 3 /* 0 = upper substrate, 1 = lower substrate, 2 = drainage */

#define ECO_MAX_PLANTS 32
#define ECO_MAX_PLANT_SPECIES 16
#define ECO_SUBSTRATE_COUNT 6
#define ECO_ANIMAL_SPECIES_COUNT 4
#define ECO_EVENT_QUEUE_CAP 256

/* Physical & stoichiometric constants */
#define ECO_MOLAR_MASS_C 12.011
#define ECO_MOLAR_MASS_H2O 18.01528
#define ECO_GAS_R 8.314462618
#define ECO_STD_PRESSURE_PA 101325.0

typedef enum eco_bottle_shape {
    ECO_SHAPE_SPHERE = 0,
    ECO_SHAPE_CYLINDER = 1,
    ECO_SHAPE_WINE = 2,
    ECO_SHAPE_APOTHECARY = 3,
    ECO_SHAPE_FLASK = 4,
    ECO_SHAPE_HEXAGON = 5
} eco_bottle_shape_t;

typedef enum eco_drainage_type {
    ECO_DRAINAGE_NONE = 0,
    ECO_DRAINAGE_LECA = 1,
    ECO_DRAINAGE_GRAVEL = 2
} eco_drainage_type_t;

typedef enum eco_barrier_type {
    ECO_BARRIER_NONE = 0,
    ECO_BARRIER_NONWOVEN = 1,
    ECO_BARRIER_SPHAGNUM = 2
} eco_barrier_type_t;

typedef enum eco_light_pos {
    ECO_LIGHT_GROW_LAMP = 0,
    ECO_LIGHT_WINDOW_INDIRECT = 1,
    ECO_LIGHT_WINDOW_DIRECT = 2,
    ECO_LIGHT_SHADED = 3
} eco_light_pos_t;

typedef enum eco_event_type {
    ECO_EVENT_NONE = 0,
    ECO_EVENT_FIRST_CONDENSATION = 1,
    ECO_EVENT_MOLD_EMERGED = 2,
    ECO_EVENT_LOW_O2 = 3,
    ECO_EVENT_HIGH_CO2 = 4,
    ECO_EVENT_OVERHEAT = 5,
    ECO_EVENT_PLANT_STRESSED = 6,
    ECO_EVENT_PLANT_DIED = 7,
    ECO_EVENT_FAUNA_BOOM = 8,
    ECO_EVENT_FAUNA_CRASH = 9,
    ECO_EVENT_CRITICAL_WARNING = 10,
    ECO_EVENT_COLLAPSE = 11,
    ECO_EVENT_WEATHER_SHIFT = 12,
    ECO_EVENT_HERBIVORE_SURGE = 13
} eco_event_type_t;

typedef enum eco_flux_id {
    ECO_FLUX_NONE = 0,
    ECO_FLUX_PHOTOSYNTHESIS = 1,
    ECO_FLUX_PLANT_RESPIRATION = 2,
    ECO_FLUX_AEROBIC_DECOMP = 3,
    ECO_FLUX_ANAEROBIC_DECOMP = 4,
    ECO_FLUX_TOXIN_ACCUMULATION = 5,
    ECO_FLUX_TRANSPIRATION = 6,
    ECO_FLUX_CONDENSATION = 7,
    ECO_FLUX_HEAT_GAIN = 8,
    ECO_FLUX_MOLD_GROWTH = 9,
    ECO_FLUX_FAUNA_GRAZING = 10,
    ECO_FLUX_LIGHT_COMPETITION = 11,
    ECO_FLUX_HERBIVORY = 12,
    ECO_FLUX_PREDATION = 13,
    ECO_FLUX_COUNT = 14
} eco_flux_id_t;

typedef enum eco_bottle_status {
    ECO_STATUS_HEALTHY = 0,
    ECO_STATUS_WARNING = 1,
    ECO_STATUS_ENDANGERED = 2,
    ECO_STATUS_COLLAPSED = 3
} eco_bottle_status_t;

/* Flat POD structs: 8-byte fields first, even number of 4-byte fields to prevent hidden padding. */

typedef struct eco_plant_species {
    double light_comp_umol_m2_s;
    double light_sat_umol_m2_s;
    double pmax_ref_umol_m2_s;
    double alpha_quantum_yield;
    double theta_curvature;
    double co2_comp_ppm;
    double co2_kc_ppm;
    double t_opt_c;
    double t_min_c;
    double t_max_c;
    double q10_resp;
    double r_maint_ref_per_day;
    double growth_eff;
    double alloc_leaf;
    double alloc_stem;
    double alloc_root;
    double max_height_cm;
    double max_canopy_radius_cm;
    double sla_cm2_per_gC;
    double wfps_rot_threshold;
    double wfps_drought_threshold;
    double shade_tolerance;
    double n_demand_mg_per_gC;
    double litter_cn_ratio;
    double dpm_rpm_ratio;
    double stomatal_cond_max;

    int32_t species_code;
    int32_t is_moss;
    int32_t is_trap_plant;
    int32_t valid;
} eco_plant_species_t;

typedef struct eco_animal_species {
    double t_opt_c;
    double t_min_c;
    double t_max_c;
    double rh_opt;
    double rh_min;
    double rh_max;
    double diet_mold_frac;
    double diet_litter_frac;
    double diet_live_plant_frac;
    double diet_prey_frac;
    double r_intrinsic_per_day;
    double o2_min_frac;
    double body_mass_mgC;
    double grazing_rate_mgC_per_ind_day;
    double assimilation_eff;
    double resp_rate_per_day;
    double carrying_capacity_per_L;

    int32_t species_code;
    int32_t valid;
} eco_animal_species_t;

typedef struct eco_substrate_spec {
    double water_holding_capacity;
    double porosity;
    double bulk_density_g_per_cm3;
    double initial_oc_gC_per_L;
    double initial_dpm_frac;
    double initial_rpm_frac;
    double initial_bio_frac;
    double initial_hum_frac;
    double initial_microbial_activity;
    double initial_mineral_n_mg_per_L;
    double ph;
    double drainage_rate;

    int32_t substrate_code;
    int32_t valid;
} eco_substrate_spec_t;

typedef struct eco_plant_init {
    double x_cm;
    double y_cm;
    double init_leaf_gC;
    double init_stem_gC;
    double init_root_gC;
    double init_nsc_gC;
    double init_height_cm;
    double init_canopy_radius_cm;

    int32_t species_index;
    int32_t reserved;
} eco_plant_init_t;

typedef struct eco_config {
    double volume_L;
    double opening_diameter_cm;
    double glass_thickness_mm;
    double drainage_thickness_cm;
    double charcoal_thickness_cm;
    double substrate_thickness_cm;
    double substrate_fracs[ECO_SUBSTRATE_COUNT];
    double initial_water_mL;
    double initial_temp_c;
    double initial_rh;
    double ambient_temp_c;
    double light_intensity_umol;
    double decor_wood_gC;
    double decor_stone_g;

    int32_t bottle_shape;
    int32_t drainage_type;
    int32_t barrier_type;
    int32_t light_pos;
    int32_t init_springtails;
    int32_t init_isopods;
    int32_t init_snails;
    int32_t init_predators;
    int32_t plant_count;
    int32_t param_version;

    eco_plant_init_t plants[ECO_MAX_PLANTS];
    eco_plant_species_t plant_species[ECO_MAX_PLANT_SPECIES];
    eco_animal_species_t animal_species[ECO_ANIMAL_SPECIES_COUNT];
    eco_substrate_spec_t substrates[ECO_SUBSTRATE_COUNT];
} eco_config_t;

typedef struct eco_conservation_report {
    double initial_carbon_g;
    double current_carbon_g;
    double rel_err_carbon;
    double initial_oxygen_mol;
    double current_oxygen_mol;
    double rel_err_oxygen;
    double initial_water_equiv_g;
    double current_water_equiv_g;
    double rel_err_water;

    int32_t passed;
    int32_t reserved;
} eco_conservation_report_t;

typedef struct eco_plant_snapshot {
    double x_cm;
    double y_cm;
    double leaf_gC;
    double stem_gC;
    double root_gC;
    double nsc_gC;
    double height_cm;
    double canopy_radius_cm;
    double leaf_area_cm2;
    double health;
    double water_stress;
    double light_stress;
    double toxin_stress;
    double intercepted_par;

    int32_t id;
    int32_t species_index;
    int32_t alive;
    int32_t reserved;
} eco_plant_snapshot_t;

typedef struct eco_snapshot {
    double sim_time_minutes;
    uint64_t step_count;
    double air_o2_frac;
    double air_co2_ppm;
    double air_rh;
    double air_temp_c;
    double glass_temp_c;
    double condensed_water_g;
    double n_o2_mol;
    double n_co2_mol;
    double n_h2o_vapor_mol;
    double total_soil_water_g;
    double mean_soil_wfps;
    double mean_soil_anaerobic;
    double mean_soil_tox_gC;
    double charcoal_remaining_frac;
    double mean_mold_coverage;
    double max_mold_coverage;
    double total_plant_carbon_g;
    double critical_index;
    double weather_temp_offset_c;
    double weather_light_mult;

    int32_t springtail_count;
    int32_t isopod_count;
    int32_t snail_count;
    int32_t predator_count;
    int32_t living_plant_count;
    int32_t plant_count;
    int32_t status;
    int32_t reserved;

    eco_conservation_report_t conservation;
    eco_plant_snapshot_t plants[ECO_MAX_PLANTS];

    double soil_wfps[ECO_SOIL_LAYERS][ECO_GRID_Y][ECO_GRID_X];
    double soil_anaerobic[ECO_SOIL_LAYERS][ECO_GRID_Y][ECO_GRID_X];
    double mold_coverage[ECO_GRID_Y][ECO_GRID_X];
} eco_snapshot_t;

typedef struct eco_event {
    double sim_time_minutes;
    double value;
    double dominant_flux_values[3];

    int32_t dominant_flux_ids[3];
    int32_t type;
    int32_t subject_index;
    int32_t reserved;
} eco_event_t;

typedef struct eco_world eco_world_t;

uint32_t eco_abi_version(void);
size_t eco_sizeof_config(void);
size_t eco_sizeof_snapshot(void);
size_t eco_sizeof_event(void);

void eco_config_default(eco_config_t* cfg);
eco_world_t* eco_create(const eco_config_t* cfg, uint64_t seed);

void eco_step(eco_world_t* w, double dt_minutes);
void eco_advance(eco_world_t* w, double total_minutes, double max_dt);
void eco_snapshot(const eco_world_t* w, eco_snapshot_t* out);
int eco_poll_events(eco_world_t* w, eco_event_t* buf, int cap);
void eco_conservation_check(const eco_world_t* w, eco_conservation_report_t* out);

size_t eco_world_serialized_size(void);
int eco_world_serialize(const eco_world_t* w, void* buf, size_t cap);
eco_world_t* eco_world_deserialize(const void* buf, size_t size);

void eco_destroy(eco_world_t* w);

#ifdef __cplusplus
}
#endif

#endif /* ECO_CORE_H */
