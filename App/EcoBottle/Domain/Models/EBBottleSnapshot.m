#import "EBBottleSnapshot.h"

#pragma mark - EBConservationReport

static NSArray<NSString *> *EBConservationKeys(void) {
    return @[@"initialCarbonG", @"currentCarbonG", @"relErrCarbon", @"initialOxygenMol", @"currentOxygenMol",
             @"relErrOxygen", @"initialWaterEquivG", @"currentWaterEquivG", @"relErrWater", @"passed"];
}

@implementation EBConservationReport

- (instancetype)initWithCReport:(const eco_conservation_report_t *)r {
    self = [super init];
    if (self) {
        _initialCarbonG = r->initial_carbon_g;
        _currentCarbonG = r->current_carbon_g;
        _relErrCarbon = r->rel_err_carbon;
        _initialOxygenMol = r->initial_oxygen_mol;
        _currentOxygenMol = r->current_oxygen_mol;
        _relErrOxygen = r->rel_err_oxygen;
        _initialWaterEquivG = r->initial_water_equiv_g;
        _currentWaterEquivG = r->current_water_equiv_g;
        _relErrWater = r->rel_err_water;
        _passed = (r->passed != 0);
    }
    return self;
}

- (instancetype)initWithDictionary:(NSDictionary *)d {
    self = [super init];
    if (self) {
        for (NSString *key in EBConservationKeys()) {
            if (d[key]) { [self setValue:d[key] forKey:key]; }
        }
    }
    return self;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *key in EBConservationKeys()) { out[key] = [self valueForKey:key]; }
    return out;
}

@end

#pragma mark - EBPlantSnapshot

static NSArray<NSString *> *EBPlantSnapshotKeys(void) {
    return @[@"plantID", @"speciesIndex", @"alive", @"xCM", @"yCM", @"leafGC", @"stemGC", @"rootGC", @"nscGC",
             @"heightCM", @"canopyRadiusCM", @"leafAreaCM2", @"health", @"waterStress", @"lightStress",
             @"toxinStress", @"interceptedPAR"];
}

@implementation EBPlantSnapshot

- (instancetype)initWithCPlant:(const eco_plant_snapshot_t *)p {
    self = [super init];
    if (self) {
        _plantID = p->id;
        _speciesIndex = p->species_index;
        _alive = p->alive;
        _xCM = p->x_cm;
        _yCM = p->y_cm;
        _leafGC = p->leaf_gC;
        _stemGC = p->stem_gC;
        _rootGC = p->root_gC;
        _nscGC = p->nsc_gC;
        _heightCM = p->height_cm;
        _canopyRadiusCM = p->canopy_radius_cm;
        _leafAreaCM2 = p->leaf_area_cm2;
        _health = p->health;
        _waterStress = p->water_stress;
        _lightStress = p->light_stress;
        _toxinStress = p->toxin_stress;
        _interceptedPAR = p->intercepted_par;
    }
    return self;
}

- (instancetype)initWithDictionary:(NSDictionary *)d {
    self = [super init];
    if (self) {
        for (NSString *key in EBPlantSnapshotKeys()) {
            if (d[key]) { [self setValue:d[key] forKey:key]; }
        }
    }
    return self;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *key in EBPlantSnapshotKeys()) { out[key] = [self valueForKey:key]; }
    return out;
}

@end

#pragma mark - EBBottleSnapshot

static NSArray<NSString *> *EBSnapshotScalarKeys(void) {
    return @[@"simTimeMinutes", @"stepCount", @"airO2Frac", @"airCO2ppm", @"airRH", @"airTempC", @"glassTempC",
             @"condensedWaterG", @"totalSoilWaterG", @"meanSoilWFPS", @"meanSoilAnaerobic", @"meanSoilToxGC",
             @"charcoalRemainingFrac", @"meanMoldCoverage", @"maxMoldCoverage", @"totalPlantCarbonG",
             @"criticalIndex", @"weatherTempOffsetC", @"weatherLightMult",
             @"springtailCount", @"isopodCount", @"snailCount", @"predatorCount",
             @"livingPlantCount", @"plantCount", @"status"];
}

@implementation EBBottleSnapshot

- (instancetype)initWithCSnapshot:(const eco_snapshot_t *)s {
    self = [super init];
    if (self) {
        _simTimeMinutes = s->sim_time_minutes;
        _stepCount = s->step_count;
        _airO2Frac = s->air_o2_frac;
        _airCO2ppm = s->air_co2_ppm;
        _airRH = s->air_rh;
        _airTempC = s->air_temp_c;
        _glassTempC = s->glass_temp_c;
        _condensedWaterG = s->condensed_water_g;
        _totalSoilWaterG = s->total_soil_water_g;
        _meanSoilWFPS = s->mean_soil_wfps;
        _meanSoilAnaerobic = s->mean_soil_anaerobic;
        _meanSoilToxGC = s->mean_soil_tox_gC;
        _charcoalRemainingFrac = s->charcoal_remaining_frac;
        _meanMoldCoverage = s->mean_mold_coverage;
        _maxMoldCoverage = s->max_mold_coverage;
        _totalPlantCarbonG = s->total_plant_carbon_g;
        _criticalIndex = s->critical_index;
        _weatherTempOffsetC = s->weather_temp_offset_c;
        _weatherLightMult = s->weather_light_mult;
        _springtailCount = s->springtail_count;
        _isopodCount = s->isopod_count;
        _snailCount = s->snail_count;
        _predatorCount = s->predator_count;
        _livingPlantCount = s->living_plant_count;
        _plantCount = s->plant_count;
        _status = s->status;
        _conservation = [[EBConservationReport alloc] initWithCReport:&s->conservation];

        NSMutableArray *plants = [NSMutableArray array];
        for (int i = 0; i < s->plant_count && i < ECO_MAX_PLANTS; ++i) {
            [plants addObject:[[EBPlantSnapshot alloc] initWithCPlant:&s->plants[i]]];
        }
        _plants = [plants copy];
        _soilWFPS = [NSData dataWithBytes:s->soil_wfps length:sizeof(s->soil_wfps)];
        _soilAnaerobic = [NSData dataWithBytes:s->soil_anaerobic length:sizeof(s->soil_anaerobic)];
        _moldCoverage = [NSData dataWithBytes:s->mold_coverage length:sizeof(s->mold_coverage)];
    }
    return self;
}

- (instancetype)initWithDictionary:(NSDictionary *)d {
    self = [super init];
    if (self) {
        for (NSString *key in EBSnapshotScalarKeys()) {
            if (d[key]) { [self setValue:d[key] forKey:key]; }
        }
        _conservation = [[EBConservationReport alloc] initWithDictionary:d[@"conservation"] ?: @{}];
        NSMutableArray *plants = [NSMutableArray array];
        for (NSDictionary *pd in d[@"plants"]) {
            [plants addObject:[[EBPlantSnapshot alloc] initWithDictionary:pd]];
        }
        _plants = [plants copy];
        _soilWFPS = [NSData data];
        _soilAnaerobic = [NSData data];
        _moldCoverage = [NSData data];
    }
    return self;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *key in EBSnapshotScalarKeys()) { out[key] = [self valueForKey:key]; }
    out[@"conservation"] = [_conservation toDictionary];
    NSMutableArray *plants = [NSMutableArray array];
    for (EBPlantSnapshot *p in _plants) { [plants addObject:[p toDictionary]]; }
    out[@"plants"] = plants;
    return out;
}

@end
