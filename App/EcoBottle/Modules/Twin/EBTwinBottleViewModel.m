#import "EBTwinBottleViewModel.h"
#import "EBSimulationEngine.h"

@implementation EBTwinPoint
- (instancetype)initWithDay:(double)d cb:(double)cb vb:(double)vb co2:(double)co2 vo2:(double)vo2 {
    self = [super init];
    if (self) {
        _day = d; _controlBiomassG = cb; _variantBiomassG = vb;
        _controlO2Pct = co2; _variantO2Pct = vo2;
    }
    return self;
}
@end

@implementation EBTwinBottleViewModel {
    EBSpeciesRepository *_species;
    EBAchievementService *_achievements;
    EBSimulationEngine *_controlEngine;
    EBSimulationEngine *_variantEngine;
    NSMutableArray<EBTwinPoint *> *_points;
}

- (instancetype)initWithBaseConfig:(EBBottleConfig *)baseConfig
                              seed:(uint64_t)seed
                           species:(EBSpeciesRepository *)species
                      achievements:(EBAchievementService *)achievements {
    self = [super init];
    if (self) {
        _controlConfig = baseConfig ?: [EBBottleConfig presetNamed:@"A"];
        _sharedSeed = seed ?: 2026ULL;
        _species = species;
        _achievements = achievements;
        _points = [NSMutableArray array];
        [self resetWithTweakMode:EBTwinTweakWaterPlus3];
    }
    return self;
}

- (EBBottleConfig *)configForMode:(EBTwinTweakMode)mode {
    switch (mode) {
        case EBTwinTweakWaterPlus3:
            return [_controlConfig configByApplyingOverrides:@{@"initialWaterML": @(_controlConfig.initialWaterML * 1.03)}];
        case EBTwinTweakWaterPlus15:
            return [_controlConfig configByApplyingOverrides:@{@"initialWaterML": @(_controlConfig.initialWaterML * 1.15)}];
        case EBTwinTweakTempPlus3:
            return [_controlConfig configByApplyingOverrides:@{@"ambientTempC": @(_controlConfig.ambientTempC + 3.0)}];
        case EBTwinTweakLightPlus25:
            return [_controlConfig configByApplyingOverrides:@{@"lightIntensityUmol": @(_controlConfig.lightIntensityUmol * 1.25)}];
    }
}

- (void)resetWithTweakMode:(EBTwinTweakMode)mode {
    _tweakMode = mode;
    _variantConfig = [self configForMode:mode];
    _bifurcationDetected = NO;
    _bifurcationDay = 0.0;
    [_points removeAllObjects];

    _controlEngine = [[EBSimulationEngine alloc] initWithSpeciesRepository:_species engineID:@"twin-control"];
    _variantEngine = [[EBSimulationEngine alloc] initWithSpeciesRepository:_species engineID:@"twin-variant"];
    [_controlEngine startWithConfig:_controlConfig seed:_sharedSeed error:nil];
    [_variantEngine startWithConfig:_variantConfig seed:_sharedSeed error:nil];

    _controlSnapshot = [_controlEngine currentSnapshot];
    _variantSnapshot = [_variantEngine currentSnapshot];
    [self recordCurrentPoint];
    if (_onUpdated) { _onUpdated(); }
}

- (void)recordCurrentPoint {
    if (!_controlSnapshot || !_variantSnapshot) { return; }
    double day = _controlSnapshot.simTimeMinutes / 1440.0;
    double cb = _controlSnapshot.totalPlantCarbonG;
    double vb = _variantSnapshot.totalPlantCarbonG;
    [_points addObject:[[EBTwinPoint alloc] initWithDay:day cb:cb vb:vb
                                                    co2:_controlSnapshot.airO2Frac * 100.0
                                                    vo2:_variantSnapshot.airO2Frac * 100.0]];
    _history = [_points copy];

    if (!_bifurcationDetected && day >= 1.0) {
        double relDiff = fabs(cb - vb) / MAX(0.08, MAX(cb, vb));
        BOOL statusSplit = (_controlSnapshot.status == EBBottleStatusCollapsed) != (_variantSnapshot.status == EBBottleStatusCollapsed);
        if (relDiff >= 0.25 || statusSplit) {
            _bifurcationDetected = YES;
            _bifurcationDay = day;
            [_achievements unlockAchievement:EBAchievementFateBifurcation];
        }
    }

    double relBio = fabs(cb - vb) / MAX(0.08, MAX(cb, vb)) * 100.0;
    _comparisonSummary = [NSString stringWithFormat:
                          @"第 %.1f 天（同 seed）\n对照生物量 %.2fg (O2 %.1f%%) vs 实验 %.2fg (O2 %.1f%%)\n当前轨迹差异：%.1f%%",
                          day, cb, _controlSnapshot.airO2Frac * 100.0,
                          vb, _variantSnapshot.airO2Frac * 100.0, relBio];
}

- (void)advanceBothByDays:(double)days completion:(dispatch_block_t)completion {
    NSInteger chunks = MAX(1, (NSInteger)llround(days * 2.0)); // 12h steps so trajectory chart stays smooth
    double stepMin = (days * 1440.0) / (double)chunks;
    [self advanceChunkIndex:0 totalChunks:chunks chunkMinutes:stepMin completion:completion];
}

- (void)advanceChunkIndex:(NSInteger)idx totalChunks:(NSInteger)total chunkMinutes:(double)mins completion:(dispatch_block_t)completion {
    if (idx >= total) {
        if (_onUpdated) { _onUpdated(); }
        if (completion) { completion(); }
        return;
    }
    dispatch_group_t grp = dispatch_group_create();
    __block EBBottleSnapshot *cSnap = nil;
    __block EBBottleSnapshot *vSnap = nil;
    dispatch_group_enter(grp);
    [_controlEngine advanceMinutes:mins maxStep:20.0 progress:nil completion:^(EBBottleSnapshot *s, NSArray<EBEcoEvent *> *ev) {
        cSnap = s;
        dispatch_group_leave(grp);
    }];
    dispatch_group_enter(grp);
    [_variantEngine advanceMinutes:mins maxStep:20.0 progress:nil completion:^(EBBottleSnapshot *s, NSArray<EBEcoEvent *> *ev) {
        vSnap = s;
        dispatch_group_leave(grp);
    }];
    dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
        self->_controlSnapshot = cSnap;
        self->_variantSnapshot = vSnap;
        [self recordCurrentPoint];
        if (self->_onUpdated) { self->_onUpdated(); }
        [self advanceChunkIndex:idx + 1 totalChunks:total chunkMinutes:mins completion:completion];
    });
}

@end
