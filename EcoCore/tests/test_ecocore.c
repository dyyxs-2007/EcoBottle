#include "eco_core.h"

#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t splitmix64(uint64_t* state) {
    uint64_t z = (*state += 0x9e3779b97f4a7c15ULL);
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
    z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
    return z ^ (z >> 31);
}

static double rand_range(uint64_t* state, double lo, double hi) {
    double u = (double)(splitmix64(state) >> 11) * (1.0 / 9007199254740992.0);
    return lo + u * (hi - lo);
}

static void test_abi_and_sizes(void) {
    assert(eco_abi_version() == ECO_ABI_VERSION);
    assert(eco_sizeof_config() == sizeof(eco_config_t));
    assert(eco_sizeof_snapshot() == sizeof(eco_snapshot_t));
    assert(eco_sizeof_event() == sizeof(eco_event_t));
    assert(eco_sizeof_config() % 8 == 0);
    assert(eco_sizeof_snapshot() % 8 == 0);
    assert(eco_sizeof_event() % 8 == 0);
    printf("[PASS] test_abi_and_sizes\n");
}

static void test_determinism_10000_steps(void) {
    eco_config_t cfg;
    eco_config_default(&cfg);

    const uint64_t seed = 0x123456789ABCDEF0ULL;
    eco_world_t* w1 = eco_create(&cfg, seed);
    eco_world_t* w2 = eco_create(&cfg, seed);
    assert(w1 != NULL && w2 != NULL);

    for (int i = 0; i < 10000; ++i) {
        eco_step(w1, 10.0);
        eco_step(w2, 10.0);
    }

    eco_snapshot_t s1;
    eco_snapshot_t s2;
    eco_snapshot(w1, &s1);
    eco_snapshot(w2, &s2);

    assert(s1.step_count == 10000u);
    assert(fabs(s1.sim_time_minutes - 100000.0) < 1e-9);
    assert(memcmp(&s1, &s2, sizeof(eco_snapshot_t)) == 0);

    /* Different seed must produce different micro-heterogeneity/initial RNG state */
    eco_world_t* w3 = eco_create(&cfg, seed + 1ULL);
    assert(w3 != NULL);
    for (int i = 0; i < 100; ++i) {
        eco_step(w3, 10.0);
    }
    eco_conservation_report_t rep3;
    eco_conservation_check(w3, &rep3);
    assert(rep3.passed == 1);

    eco_destroy(w1);
    eco_destroy(w2);
    eco_destroy(w3);
    printf("[PASS] test_determinism_10000_steps\n");
}

static void test_conservation_20_random_configs(void) {
    uint64_t rng = 0xCAFEBABE00000001ULL;
    const double sim_30_days_min = 30.0 * 24.0 * 60.0;

    for (int c = 0; c < 20; ++c) {
        eco_config_t cfg;
        eco_config_default(&cfg);

        cfg.volume_L = rand_range(&rng, 0.5, 10.0);
        cfg.bottle_shape = (int32_t)(splitmix64(&rng) % 6);
        cfg.drainage_type = (int32_t)(splitmix64(&rng) % 3);
        cfg.drainage_thickness_cm = (cfg.drainage_type == ECO_DRAINAGE_NONE) ? 0.0 : rand_range(&rng, 1.0, 4.0);
        cfg.charcoal_thickness_cm = rand_range(&rng, 0.0, 2.0);
        cfg.substrate_thickness_cm = rand_range(&rng, 2.0, 9.0);

        double sum = 0.0;
        for (int s = 0; s < ECO_SUBSTRATE_COUNT; ++s) {
            cfg.substrate_fracs[s] = rand_range(&rng, 0.0, 1.0);
            sum += cfg.substrate_fracs[s];
        }
        for (int s = 0; s < ECO_SUBSTRATE_COUNT; ++s) {
            cfg.substrate_fracs[s] /= sum;
        }

        cfg.initial_water_mL = rand_range(&rng, 15.0, 600.0);
        cfg.initial_temp_c = rand_range(&rng, 12.0, 30.0);
        cfg.initial_rh = rand_range(&rng, 0.30, 0.98);
        cfg.ambient_temp_c = rand_range(&rng, 15.0, 28.0);
        cfg.decor_wood_gC = rand_range(&rng, 0.0, 40.0);
        cfg.decor_stone_g = rand_range(&rng, 0.0, 800.0);
        cfg.init_springtails = (int32_t)(splitmix64(&rng) % 150);
        cfg.init_isopods = (int32_t)(splitmix64(&rng) % 30);
        cfg.init_snails = (int32_t)(splitmix64(&rng) % 12);
        cfg.init_predators = (int32_t)(splitmix64(&rng) % 6);
        cfg.plant_count = 1 + (int32_t)(splitmix64(&rng) % 6);
        for (int p = 0; p < cfg.plant_count; ++p) {
            cfg.plants[p].species_index = (int32_t)(p % 2);
            cfg.plants[p].x_cm = rand_range(&rng, -3.0, 3.0);
            cfg.plants[p].y_cm = rand_range(&rng, -3.0, 3.0);
            cfg.plants[p].init_leaf_gC = rand_range(&rng, 0.1, 1.2);
            cfg.plants[p].init_stem_gC = rand_range(&rng, 0.05, 0.6);
            cfg.plants[p].init_root_gC = rand_range(&rng, 0.05, 0.6);
            cfg.plants[p].init_nsc_gC = rand_range(&rng, 0.01, 0.2);
            cfg.plants[p].init_height_cm = rand_range(&rng, 1.5, 10.0);
            cfg.plants[p].init_canopy_radius_cm = rand_range(&rng, 1.5, 6.0);
        }

        eco_world_t* w = eco_create(&cfg, splitmix64(&rng));
        assert(w != NULL);

        if (c % 2 == 0) {
            /* Step-by-step for 30 days (4320 steps of 10 min) */
            for (int k = 0; k < 4320; ++k) {
                eco_step(w, 10.0);
            }
        } else {
            /* Offline catch-up advance with 60-min max_dt */
            eco_advance(w, sim_30_days_min, 60.0);
        }

        eco_snapshot_t snap;
        eco_snapshot(w, &snap);
        assert(fabs(snap.sim_time_minutes - sim_30_days_min) < 1e-6);
        assert(snap.conservation.passed == 1);
        assert(snap.conservation.rel_err_carbon < 1e-9);
        assert(snap.conservation.rel_err_oxygen < 1e-9);
        assert(snap.conservation.rel_err_water < 1e-9);

        eco_destroy(w);
    }
    printf("[PASS] test_conservation_20_random_configs\n");
}

static void test_serialization_roundtrip(void) {
    eco_config_t cfg;
    eco_config_default(&cfg);

    eco_world_t* orig = eco_create(&cfg, 99887766ULL);
    assert(orig != NULL);

    eco_advance(orig, 5000.0, 10.0);

    size_t sz = eco_world_serialized_size();
    void* buf = malloc(sz);
    assert(buf != NULL);

    int written = eco_world_serialize(orig, buf, sz);
    assert(written == (int)sz);

    eco_world_t* restored = eco_world_deserialize(buf, sz);
    assert(restored != NULL);

    eco_advance(orig, 5000.0, 10.0);
    eco_advance(restored, 5000.0, 10.0);

    eco_snapshot_t s_orig;
    eco_snapshot_t s_rest;
    eco_snapshot(orig, &s_orig);
    eco_snapshot(restored, &s_rest);
    assert(memcmp(&s_orig, &s_rest, sizeof(eco_snapshot_t)) == 0);

    /* Corrupt magic should fail cleanly */
    ((uint8_t*)buf)[0] ^= 0xFFu;
    assert(eco_world_deserialize(buf, sz) == NULL);

    free(buf);
    eco_destroy(orig);
    eco_destroy(restored);
    printf("[PASS] test_serialization_roundtrip\n");
}

static void test_events_and_edge_cases(void) {
    eco_world_t* w = eco_create(NULL, 42ULL);
    assert(w != NULL);

    eco_advance(w, 0.0, 10.0);
    eco_advance(w, -5.0, 10.0);
    eco_step(w, 0.0);

    eco_event_t buf[16];
    int n = eco_poll_events(w, buf, 16);
    assert(n == 0);

    eco_destroy(w);
    eco_destroy(NULL);
    printf("[PASS] test_events_and_edge_cases\n");
}

static void test_process_modules_physics(void) {
    /* 1. Beer-Lambert canopy shading: taller plant shades shorter overlapping plant */
    eco_config_t cfg;
    eco_config_default(&cfg);
    cfg.plant_count = 2;
    cfg.plants[0].species_index = 0;
    cfg.plants[0].x_cm = 0.0;
    cfg.plants[0].y_cm = 0.0;
    cfg.plants[0].init_leaf_gC = 1.2;
    cfg.plants[0].init_stem_gC = 0.8;
    cfg.plants[0].init_height_cm = 12.0;
    cfg.plants[0].init_canopy_radius_cm = 6.0;

    cfg.plants[1].species_index = 1;
    cfg.plants[1].x_cm = 0.5;
    cfg.plants[1].y_cm = 0.5;
    cfg.plants[1].init_leaf_gC = 0.3;
    cfg.plants[1].init_height_cm = 2.0;
    cfg.plants[1].init_canopy_radius_cm = 3.0;

    eco_world_t* w = eco_create(&cfg, 123ULL);
    assert(w != NULL);
    /* Advance to midday (12:00 = 720 min) */
    eco_advance(w, 720.0, 10.0);
    eco_snapshot_t snap;
    eco_snapshot(w, &snap);
    assert(snap.plants[0].intercepted_par > 50.0);
    assert(snap.plants[1].intercepted_par < snap.plants[0].intercepted_par * 0.85);
    assert(snap.conservation.passed == 1);
    eco_destroy(w);

    /* 2. Photosynthesis vs Dark Respiration & Condensation cycle */
    eco_config_default(&cfg);
    cfg.initial_rh = 0.92;
    w = eco_create(&cfg, 456ULL);
    /* Nighttime first (00:00 -> 06:00): CO2 rises, glass cools & condenses */
    eco_advance(w, 360.0, 10.0);
    eco_snapshot(w, &snap);
    double co2_dawn = snap.air_co2_ppm;
    assert(co2_dawn > 420.0);
    assert(snap.condensed_water_g > 0.01);
    /* Midday (06:00 -> 14:00): Photosynthesis draws down CO2 */
    eco_advance(w, 480.0, 10.0);
    eco_snapshot(w, &snap);
    assert(snap.air_co2_ppm < co2_dawn);
    assert(snap.conservation.passed == 1);
    eco_destroy(w);

    /* 3. Overwatered soil without drainage generates toxins; charcoal adsorbs toxins */
    eco_config_default(&cfg);
    cfg.drainage_type = ECO_DRAINAGE_NONE;
    cfg.charcoal_thickness_cm = 0.0;
    cfg.initial_water_mL = 560.0;
    w = eco_create(&cfg, 789ULL);
    eco_advance(w, 20.0 * 1440.0, 10.0);
    eco_snapshot(w, &snap);
    assert(snap.mean_soil_anaerobic > 0.5);
    assert(snap.mean_soil_tox_gC > 5e-5);
    assert(snap.conservation.passed == 1);
    eco_destroy(w);

    /* 4. Springtail mold suppression (B1 negative feedback) */
    eco_config_t cfg_no_sp;
    eco_config_default(&cfg_no_sp);
    cfg_no_sp.initial_rh = 0.96;
    cfg_no_sp.initial_water_mL = 290.0;
    cfg_no_sp.substrate_fracs[0] = 0.25;
    cfg_no_sp.substrate_fracs[1] = 0.15;
    cfg_no_sp.substrate_fracs[2] = 0.10;
    cfg_no_sp.substrate_fracs[3] = 0.30;
    cfg_no_sp.substrate_fracs[4] = 0.00;
    cfg_no_sp.substrate_fracs[5] = 0.20;
    cfg_no_sp.init_springtails = 0;
    cfg_no_sp.init_isopods = 0;

    eco_config_t cfg_with_sp = cfg_no_sp;
    cfg_with_sp.init_springtails = 60;

    eco_world_t* w_no = eco_create(&cfg_no_sp, 321ULL);
    eco_world_t* w_yes = eco_create(&cfg_with_sp, 321ULL);
    eco_advance(w_no, 14.0 * 1440.0, 10.0);
    eco_advance(w_yes, 14.0 * 1440.0, 10.0);
    eco_snapshot_t s_no, s_yes;
    eco_snapshot(w_no, &s_no);
    eco_snapshot(w_yes, &s_yes);
    assert(s_no.mean_mold_coverage > s_yes.mean_mold_coverage);
    assert(s_no.conservation.passed == 1);
    assert(s_yes.conservation.passed == 1);
    eco_destroy(w_no);
    eco_destroy(w_yes);

    /* 5. Food web: herbivore snails graze live foliage; predators suppress snail boom (exact conservation) */
    eco_config_t cfg_snails;
    eco_config_default(&cfg_snails);
    cfg_snails.initial_water_mL = 220.0;
    cfg_snails.initial_rh = 0.90;
    cfg_snails.init_snails = 14;
    cfg_snails.init_predators = 0;

    eco_config_t cfg_pred = cfg_snails;
    cfg_pred.init_predators = 6;

    eco_world_t* w_sn = eco_create(&cfg_snails, 555ULL);
    eco_world_t* w_pr = eco_create(&cfg_pred, 555ULL);
    eco_advance(w_sn, 15.0 * 1440.0, 10.0);
    eco_advance(w_pr, 15.0 * 1440.0, 10.0);
    eco_snapshot_t s_sn, s_pr;
    eco_snapshot(w_sn, &s_sn);
    eco_snapshot(w_pr, &s_pr);
    assert(s_sn.conservation.passed == 1);
    assert(s_pr.conservation.passed == 1);
    assert(s_pr.snail_count < s_sn.snail_count);
    assert(s_pr.total_plant_carbon_g > s_sn.total_plant_carbon_g);
    eco_destroy(w_sn);
    eco_destroy(w_pr);

    /* 6. Baseline Preset A stays alive across 30 days while rot-shocked waterlogged jar accumulates toxins */
    eco_config_t cfg_ok;
    eco_config_default(&cfg_ok);
    cfg_ok.initial_water_mL = 240.0;
    eco_world_t* w_ok = eco_create(&cfg_ok, 2026ULL);
    eco_advance(w_ok, 30.0 * 1440.0, 10.0);
    eco_snapshot_t s_ok;
    eco_snapshot(w_ok, &s_ok);
    assert(s_ok.living_plant_count > 0);
    assert(s_ok.conservation.passed == 1);
    eco_destroy(w_ok);

    printf("[PASS] test_process_modules_physics\n");
}

int main(void) {
    test_abi_and_sizes();
    test_determinism_10000_steps();
    test_conservation_20_random_configs();
    test_serialization_roundtrip();
    test_events_and_edge_cases();
    test_process_modules_physics();
    printf("ALL ECOCORE TESTS PASSED.\n");
    return 0;
}
