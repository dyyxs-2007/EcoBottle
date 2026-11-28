#import "EBSimulationEngine.h"

extern "C" {
#include "eco_internal.h"
}

#include <math.h>
#include <string.h>
#include <vector>

NSErrorDomain const EBSimulationEngineErrorDomain = @"com.ecobottle.simulation";

static NSError *EBEngineError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:EBSimulationEngineErrorDomain code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

#pragma mark - Config translation

void EBFillCoreConfig(eco_config_t *cfg, EBBottleConfig *c, EBSpeciesRepository *species) {
    eco_config_default(cfg);

    for (EBPlantSpecies *s in species.plantSpecies) {
        if (s.code < 0 || s.code >= ECO_MAX_PLANT_SPECIES) { continue; }
        eco_plant_species_t *d = &cfg->plant_species[s.code];
        NSDictionary *p = s.params;
#define PD(f) d->f = [p[@#f] doubleValue]
        PD(light_comp_umol_m2_s); PD(light_sat_umol_m2_s); PD(pmax_ref_umol_m2_s); PD(alpha_quantum_yield);
        PD(theta_curvature); PD(co2_comp_ppm); PD(co2_kc_ppm); PD(t_opt_c); PD(t_min_c); PD(t_max_c);
        PD(q10_resp); PD(r_maint_ref_per_day); PD(growth_eff); PD(alloc_leaf); PD(alloc_stem); PD(alloc_root);
        PD(max_height_cm); PD(max_canopy_radius_cm); PD(sla_cm2_per_gC); PD(wfps_rot_threshold);
        PD(wfps_drought_threshold); PD(shade_tolerance); PD(n_demand_mg_per_gC); PD(litter_cn_ratio);
        PD(dpm_rpm_ratio); PD(stomatal_cond_max);
#undef PD
        d->species_code = (int32_t)s.code;
        d->is_moss = s.isMoss ? 1 : 0;
        d->is_trap_plant = s.isTrapPlant ? 1 : 0;
        d->valid = 1;
    }

    for (EBAnimalSpecies *s in species.animalSpecies) {
        if (s.code < 0 || s.code >= ECO_ANIMAL_SPECIES_COUNT) { continue; }
        eco_animal_species_t *d = &cfg->animal_species[s.code];
        NSDictionary *p = s.params;
#define AD(f) d->f = [p[@#f] doubleValue]
        AD(t_opt_c); AD(t_min_c); AD(t_max_c); AD(rh_opt); AD(rh_min); AD(rh_max); AD(diet_mold_frac);
        AD(diet_litter_frac); AD(r_intrinsic_per_day); AD(o2_min_frac); AD(body_mass_mgC);
        AD(grazing_rate_mgC_per_ind_day); AD(assimilation_eff); AD(resp_rate_per_day); AD(carrying_capacity_per_L);
#undef AD
        d->species_code = (int32_t)s.code;
        d->valid = 1;
    }

    for (EBSubstrateSpec *s in species.substrates) {
        if (s.code < 0 || s.code >= ECO_SUBSTRATE_COUNT) { continue; }
        eco_substrate_spec_t *d = &cfg->substrates[s.code];
        NSDictionary *p = s.params;
#define SD(f) d->f = [p[@#f] doubleValue]
        SD(water_holding_capacity); SD(porosity); SD(bulk_density_g_per_cm3); SD(initial_oc_gC_per_L);
        SD(initial_dpm_frac); SD(initial_rpm_frac); SD(initial_bio_frac); SD(initial_hum_frac);
        SD(initial_microbial_activity); SD(initial_mineral_n_mg_per_L); SD(ph); SD(drainage_rate);
#undef SD
        d->substrate_code = (int32_t)s.code;
        d->valid = 1;
    }

    cfg->volume_L = c.volumeL;
    cfg->opening_diameter_cm = c.openingDiameterCM;
    cfg->glass_thickness_mm = c.glassThicknessMM;
    cfg->drainage_thickness_cm = c.drainageThicknessCM;
    cfg->charcoal_thickness_cm = c.charcoalThicknessCM;
    cfg->substrate_thickness_cm = c.substrateThicknessCM;
    for (int i = 0; i < ECO_SUBSTRATE_COUNT; ++i) {
        cfg->substrate_fracs[i] = (i < (int)c.substrateFracs.count) ? c.substrateFracs[i].doubleValue : 0.0;
    }
    cfg->initial_water_mL = c.initialWaterML;
    cfg->initial_temp_c = c.initialTempC;
    cfg->initial_rh = c.initialRH;
    cfg->ambient_temp_c = c.ambientTempC;
    cfg->light_intensity_umol = c.lightIntensityUmol;
    cfg->decor_wood_gC = c.decorWoodGC;
    cfg->decor_stone_g = c.decorStoneG;
    cfg->bottle_shape = (int32_t)c.bottleShape;
    cfg->drainage_type = (int32_t)c.drainageType;
    cfg->barrier_type = (int32_t)c.barrierType;
    cfg->light_pos = (int32_t)c.lightPos;
    cfg->init_springtails = (int32_t)c.initSpringtails;
    cfg->init_isopods = (int32_t)c.initIsopods;

    NSInteger plantCount = MIN((NSInteger)c.plants.count, (NSInteger)ECO_MAX_PLANTS);
    cfg->plant_count = (int32_t)plantCount;
    for (NSInteger i = 0; i < plantCount; ++i) {
        EBPlantPlacement *p = c.plants[i];
        eco_plant_init_t *d = &cfg->plants[i];
        d->species_index = (int32_t)p.speciesCode;
        d->x_cm = p.xCM;
        d->y_cm = p.yCM;
        d->init_leaf_gC = p.initLeafGC;
        d->init_stem_gC = p.initStemGC;
        d->init_root_gC = p.initRootGC;
        d->init_nsc_gC = p.initNSCGC;
        d->init_height_cm = p.initHeightCM;
        d->init_canopy_radius_cm = p.initCanopyRadiusCM;
    }
}

#pragma mark - Engine

@implementation EBSimulationEngine {
    eco_world_t *_world;
    dispatch_queue_t _queue;
    NSHashTable<id<EBSimulationObserver>> *_observers;
    EBSpeciesRepository *_species;
}

- (instancetype)initWithSpeciesRepository:(EBSpeciesRepository *)species engineID:(NSString *)engineID {
    self = [super init];
    if (self) {
        _species = species;
        _engineID = [engineID copy];
        _queue = dispatch_queue_create([[@"com.ecobottle.sim." stringByAppendingString:engineID] UTF8String],
                                       DISPATCH_QUEUE_SERIAL);
        _observers = [NSHashTable weakObjectsHashTable];
    }
    return self;
}

- (void)dealloc {
    if (_world) { eco_destroy(_world); _world = NULL; }
}

#pragma mark Lifecycle of the world

- (BOOL)startWithConfig:(EBBottleConfig *)config seed:(uint64_t)seed error:(NSError **)error {
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        std::vector<eco_config_t> cfg(1);
        EBFillCoreConfig(&cfg[0], config, self->_species);
        eco_world_t *w = eco_create(&cfg[0], seed);
        if (!w) { return; }
        if (self->_world) { eco_destroy(self->_world); }
        self->_world = w;
        ok = YES;
    });
    if (!ok && error) { *error = EBEngineError(1, @"eco_create failed"); }
    return ok;
}

- (BOOL)restoreFromSerializedState:(NSData *)state config:(EBBottleConfig *)config error:(NSError **)error {
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        eco_world_t *w = eco_world_deserialize(state.bytes, state.length);
        if (!w) { return; }
        if (self->_world) { eco_destroy(self->_world); }
        self->_world = w;
        ok = YES;
    });
    if (!ok && error) { *error = EBEngineError(2, @"eco_world_deserialize failed (bad magic / size / ABI)"); }
    return ok;
}

#pragma mark Snapshot helpers (call on queue only)

- (EBBottleSnapshot *)buildSnapshotOnQueue {
    if (!_world) { return nil; }
    std::vector<eco_snapshot_t> snap(1);
    eco_snapshot(_world, &snap[0]);
    return [[EBBottleSnapshot alloc] initWithCSnapshot:&snap[0]];
}

- (void)collectEventsOnQueueInto:(NSMutableArray<EBEcoEvent *> *)out {
    eco_event_t buf[64];
    int n = 0;
    while ((n = eco_poll_events(_world, buf, 64)) > 0) {
        for (int i = 0; i < n; ++i) { [out addObject:[[EBEcoEvent alloc] initWithCEvent:&buf[i]]]; }
    }
}

- (void)notifyObserversWithSnapshot:(EBBottleSnapshot *)snapshot events:(NSArray<EBEcoEvent *> *)events {
    NSArray *observers;
    @synchronized (_observers) { observers = _observers.allObjects; }
    for (id<EBSimulationObserver> o in observers) {
        [o simulationEngine:self didProduceSnapshot:snapshot events:events];
    }
}

#pragma mark Stepping

- (void)stepMinutes:(double)minutes {
    dispatch_async(_queue, ^{
        if (!self->_world || minutes <= 0.0) { return; }
        eco_step(self->_world, minutes);
        NSMutableArray<EBEcoEvent *> *events = [NSMutableArray array];
        [self collectEventsOnQueueInto:events];
        EBBottleSnapshot *snap = [self buildSnapshotOnQueue];
        dispatch_async(dispatch_get_main_queue(), ^{ [self notifyObserversWithSnapshot:snap events:events]; });
    });
}

- (void)advanceMinutes:(double)minutes
               maxStep:(double)maxStep
              progress:(void (^)(double))progress
            completion:(void (^)(EBBottleSnapshot *, NSArray<EBEcoEvent *> *))completion {
    dispatch_async(_queue, ^{
        NSMutableArray<EBEcoEvent *> *events = [NSMutableArray array];
        if (self->_world && minutes > 0.0) {
            const double step = maxStep > 0.0 ? maxStep : 10.0;
            const double chunk = 720.0;   // 12 simulated hours per chunk keeps the event queue from overflowing
            double done = 0.0;
            while (done < minutes - 1e-12) {
                double c = MIN(chunk, minutes - done);
                eco_advance(self->_world, c, step);
                done += c;
                [self collectEventsOnQueueInto:events];
                if (progress && minutes > chunk) {
                    double fraction = MIN(1.0, done / minutes);
                    dispatch_async(dispatch_get_main_queue(), ^{ progress(fraction); });
                }
            }
        }
        EBBottleSnapshot *snap = [self buildSnapshotOnQueue];
        NSArray<EBEcoEvent *> *frozen = [events copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (snap) { [self notifyObserversWithSnapshot:snap events:frozen]; }
            if (completion) { completion(snap, frozen); }
        });
    });
}

#pragma mark Accessors

- (EBBottleSnapshot *)currentSnapshot {
    __block EBBottleSnapshot *snap = nil;
    dispatch_sync(_queue, ^{ snap = [self buildSnapshotOnQueue]; });
    return snap;
}

- (NSData *)serializeState {
    __block NSData *data = nil;
    dispatch_sync(_queue, ^{
        if (!self->_world) { return; }
        size_t size = eco_world_serialized_size();
        NSMutableData *buf = [NSMutableData dataWithLength:size];
        if (eco_world_serialize(self->_world, buf.mutableBytes, size) > 0) { data = [buf copy]; }
    });
    return data;
}

- (BOOL)harvestCuttingFromPlantIndex:(NSInteger)plantIndex
                            fraction:(double)fraction
                harvestedSpeciesCode:(NSInteger *)outSpeciesCode
                    harvestedCarbonG:(double *)outCarbonG
                               error:(NSError **)error {
    __block BOOL ok = NO;
    __block NSString *errMsg = nil;
    __block NSInteger speciesCode = 0;
    __block double exportedCarbon = 0.0;
    __block EBBottleSnapshot *snap = nil;

    dispatch_sync(_queue, ^{
        if (!self->_world) {
            errMsg = @"模拟世界尚未初始化";
            return;
        }
        if (plantIndex < 0 || plantIndex >= self->_world->plant_count) {
            errMsg = @"无效的植株索引";
            return;
        }
        eco_plant_state_t *p = &self->_world->plants[plantIndex];
        if (!p->alive) {
            errMsg = @"已死亡的植株无法采集插穗/孢子";
            return;
        }
        double available = p->leaf_gC + p->stem_gC;
        if (available < 0.05) {
            errMsg = @"该植株当前生物量过低，暂不可采集";
            return;
        }

        double frac = fmin(0.35, fmax(0.10, fraction));
        double takenLeaf = p->leaf_gC * frac;
        double takenStem = p->stem_gC * frac;
        double totalTaken = takenLeaf + takenStem;

        p->leaf_gC -= takenLeaf;
        p->stem_gC -= takenStem;
        double geomScale = 1.0 - 0.35 * frac;
        p->height_cm = fmax(0.4, p->height_cm * geomScale);
        p->canopy_radius_cm = fmax(0.5, p->canopy_radius_cm * geomScale);
        p->health = fmax(0.15, p->health - 0.08);

        double diam = fmax(1.0, 2.0 * self->_world->bottle_radius_cm);
        int gx = (int)floor(((p->x_cm / diam) + 0.5) * ECO_GRID_X);
        int gy = (int)floor(((p->y_cm / diam) + 0.5) * ECO_GRID_Y);
        if (gx < 0) { gx = 0; } else if (gx >= ECO_GRID_X) { gx = ECO_GRID_X - 1; }
        if (gy < 0) { gy = 0; } else if (gy >= ECO_GRID_Y) { gy = ECO_GRID_Y - 1; }
        self->_world->soil[0][gy][gx].dpm_gC += 0.20 * totalTaken;

        // 80% of cutting carbon physically leaves the bottle; re-baseline exact conservation.
        eco_conservation_init(self->_world);

        speciesCode = p->species_index;
        exportedCarbon = 0.80 * totalTaken;
        snap = [self buildSnapshotOnQueue];
        ok = YES;
    });

    if (!ok) {
        if (error) { *error = EBEngineError(3, errMsg ?: @"采集失败"); }
        return NO;
    }
    if (outSpeciesCode) { *outSpeciesCode = speciesCode; }
    if (outCarbonG) { *outCarbonG = exportedCarbon; }
    if (snap) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self notifyObserversWithSnapshot:snap events:@[]];
        });
    }
    return YES;
}

- (void)addObserver:(id<EBSimulationObserver>)observer {
    @synchronized (_observers) { [_observers addObject:observer]; }
}

- (void)removeObserver:(id<EBSimulationObserver>)observer {
    @synchronized (_observers) { [_observers removeObject:observer]; }
}

@end
