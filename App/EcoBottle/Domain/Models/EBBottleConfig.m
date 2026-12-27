#import "EBBottleConfig.h"

static NSArray<NSString *> *EBPlantKeys(void) {
    return @[@"xCM", @"yCM", @"initLeafGC", @"initStemGC", @"initRootGC", @"initNSCGC",
             @"initHeightCM", @"initCanopyRadiusCM"];
}

@implementation EBPlantPlacement

- (instancetype)initWithDictionary:(NSDictionary *)d {
    self = [super init];
    if (self) {
        _speciesCode = [d[@"speciesCode"] integerValue];
        for (NSString *key in EBPlantKeys()) {
            if (d[key]) { [self setValue:d[key] forKey:key]; }
        }
    }
    return self;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *out = [NSMutableDictionary dictionaryWithObject:@(_speciesCode) forKey:@"speciesCode"];
    for (NSString *key in EBPlantKeys()) { out[key] = [self valueForKey:key]; }
    return out;
}

@end

static NSArray<NSString *> *EBConfigDoubleKeys(void) {
    return @[@"volumeL", @"glassThicknessMM", @"openingDiameterCM", @"drainageThicknessCM",
             @"charcoalThicknessCM", @"substrateThicknessCM", @"initialWaterML", @"initialTempC",
             @"initialRH", @"ambientTempC", @"lightIntensityUmol", @"decorWoodGC", @"decorStoneG"];
}

static NSArray<NSString *> *EBConfigIntKeys(void) {
    return @[@"bottleShape", @"drainageType", @"barrierType", @"lightPos",
             @"initSpringtails", @"initIsopods", @"initSnails", @"initPredators"];
}

static NSArray<NSDictionary *> *EBStandardPlants(void) {
    return @[
        @{@"speciesCode": @0, @"xCM": @(-1.5), @"yCM": @0.0, @"initLeafGC": @0.45, @"initStemGC": @0.20,
          @"initRootGC": @0.22, @"initNSCGC": @0.09, @"initHeightCM": @5.0, @"initCanopyRadiusCM": @3.5},
        @{@"speciesCode": @6, @"xCM": @2.0, @"yCM": @1.0, @"initLeafGC": @0.40, @"initStemGC": @0.06,
          @"initRootGC": @0.02, @"initNSCGC": @0.06, @"initHeightCM": @2.0, @"initCanopyRadiusCM": @4.0},
    ];
}

static NSDictionary *EBConfigDefaults(void) {
    return @{
        @"volumeL": @3.0, @"glassThicknessMM": @3.0, @"openingDiameterCM": @10.0,
        @"drainageThicknessCM": @2.5, @"charcoalThicknessCM": @0.8, @"substrateThicknessCM": @5.0,
        @"initialWaterML": @180.0, @"initialTempC": @22.0, @"initialRH": @0.78, @"ambientTempC": @22.0,
        @"lightIntensityUmol": @120.0, @"decorWoodGC": @8.0, @"decorStoneG": @120.0,
        @"bottleShape": @1, @"drainageType": @1, @"barrierType": @1, @"lightPos": @0,
        @"initSpringtails": @30, @"initIsopods": @6, @"initSnails": @0, @"initPredators": @0,
        @"substrateFracs": @[@0.40, @0.20, @0.25, @0.10, @0.05, @0.00],
        @"plants": EBStandardPlants(),
    };
}

@implementation EBBottleConfig

- (instancetype)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    if (self) {
        NSMutableDictionary *merged = [EBConfigDefaults() mutableCopy];
        [merged addEntriesFromDictionary:dictionary];
        for (NSString *key in EBConfigDoubleKeys()) { [self setValue:merged[key] forKey:key]; }
        for (NSString *key in EBConfigIntKeys()) { [self setValue:merged[key] forKey:key]; }
        _substrateFracs = [merged[@"substrateFracs"] copy];
        NSMutableArray *plants = [NSMutableArray array];
        for (NSDictionary *pd in merged[@"plants"]) {
            [plants addObject:[[EBPlantPlacement alloc] initWithDictionary:pd]];
        }
        _plants = [plants copy];
    }
    return self;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *key in EBConfigDoubleKeys()) { out[key] = [self valueForKey:key]; }
    for (NSString *key in EBConfigIntKeys()) { out[key] = [self valueForKey:key]; }
    out[@"substrateFracs"] = _substrateFracs;
    NSMutableArray *plants = [NSMutableArray array];
    for (EBPlantPlacement *p in _plants) { [plants addObject:[p toDictionary]]; }
    out[@"plants"] = plants;
    return out;
}

- (EBBottleConfig *)configByApplyingOverrides:(NSDictionary *)overrides {
    NSMutableDictionary *d = [[self toDictionary] mutableCopy];
    [d addEntriesFromDictionary:overrides];
    return [[EBBottleConfig alloc] initWithDictionary:d];
}

+ (NSArray<NSString *> *)presetNames { return @[@"A", @"B", @"C", @"D"]; }

+ (instancetype)presetNamed:(NSString *)name {
    NSDictionary *overrides = @{};
    if ([name isEqualToString:@"B"]) {
        overrides = @{@"drainageType": @0, @"drainageThicknessCM": @0.0, @"charcoalThicknessCM": @0.0,
                      @"substrateFracs": @[@0.45, @0.15, @0.05, @0.25, @0.0, @0.10],
                      @"initialWaterML": @620.0, @"initialRH": @0.90, @"lightIntensityUmol": @100.0,
                      @"initSpringtails": @20, @"initIsopods": @4};
    } else if ([name isEqualToString:@"C"]) {
        overrides = @{@"volumeL": @1.5, @"drainageThicknessCM": @2.0, @"charcoalThicknessCM": @0.6,
                      @"initialWaterML": @160.0, @"initialTempC": @25.0, @"ambientTempC": @26.0,
                      @"decorStoneG": @0.0, @"lightPos": @2, @"lightIntensityUmol": @750.0,
                      @"initSpringtails": @25, @"initIsopods": @4};
    } else if ([name isEqualToString:@"D"]) {
        overrides = @{@"substrateFracs": @[@0.25, @0.15, @0.10, @0.30, @0.0, @0.20],
                      @"initialWaterML": @340.0, @"initialRH": @0.96, @"lightIntensityUmol": @100.0,
                      @"initSpringtails": @0, @"initIsopods": @0};
    } else {
        overrides = @{@"initialWaterML": @320.0, @"initialRH": @0.80};
    }
    return [[EBBottleConfig alloc] initWithDictionary:overrides];
}

@end
