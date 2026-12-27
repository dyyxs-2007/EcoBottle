#import "EBCreationViewModel.h"
#include <math.h>

@implementation EBMutablePlantPlacement
- (EBPlantPlacement *)toImmutablePlacement {
    return [[EBPlantPlacement alloc] initWithDictionary:@{
        @"speciesCode": @(_speciesCode),
        @"xCM": @(_xCM),
        @"yCM": @(_yCM),
        @"initLeafGC": @(_initLeafGC),
        @"initStemGC": @(_initStemGC),
        @"initRootGC": @(_initRootGC),
        @"initNSCGC": @(_initNSCGC),
        @"initHeightCM": @(_initHeightCM),
        @"initCanopyRadiusCM": @(_initCanopyRadiusCM),
    }];
}
@end

@implementation EBCreationViewModel {
    id<EBBottleStoreProtocol> _store;
    NSMutableArray<NSNumber *> *_fracs;
    NSMutableArray<EBMutablePlantPlacement *> *_mutablePlants;
}

- (instancetype)initWithBottleStore:(id<EBBottleStoreProtocol>)store
                  speciesRepository:(EBSpeciesRepository *)species
                           deskSlot:(NSInteger)deskSlot
                      prefillConfig:(EBBottleConfig *)prefillConfig {
    self = [super init];
    if (self) {
        _store = store;
        _speciesRepository = species;
        _deskSlot = MAX(0, MIN(4, deskSlot));
        _currentStep = EBCreationStepBottle;

        EBBottleConfig *base = prefillConfig ?: [EBBottleConfig presetNamed:@"A"];
        _bottleName = prefillConfig ? @"复刻实验瓶" : [NSString stringWithFormat:@"实验瓶 #%ld", (long)([store allBottles].count + 1)];
        _bottleShape = base.bottleShape;
        _volumeL = base.volumeL;
        _drainageType = base.drainageType;
        _drainageThicknessCM = base.drainageThicknessCM;
        _barrierType = base.barrierType;
        _charcoalThicknessCM = base.charcoalThicknessCM;
        _substrateThicknessCM = base.substrateThicknessCM;
        _fracs = [base.substrateFracs mutableCopy];
        while (_fracs.count < 6) { [_fracs addObject:@(0.0)]; }
        [self normalizeFracsPinningIndex:-1];

        _mutablePlants = [NSMutableArray array];
        for (EBPlantPlacement *p in base.plants) {
            EBMutablePlantPlacement *m = [[EBMutablePlantPlacement alloc] init];
            m.speciesCode = p.speciesCode;
            m.xCM = p.xCM; m.yCM = p.yCM;
            m.initLeafGC = p.initLeafGC; m.initStemGC = p.initStemGC;
            m.initRootGC = p.initRootGC; m.initNSCGC = p.initNSCGC;
            m.initHeightCM = p.initHeightCM; m.initCanopyRadiusCM = p.initCanopyRadiusCM;
            [_mutablePlants addObject:m];
        }

        _initSpringtails = base.initSpringtails;
        _initIsopods = base.initIsopods;
        _initSnails = base.initSnails;
        _initPredators = base.initPredators;
        _initialWaterML = base.initialWaterML;
        _ambientTempC = base.ambientTempC;
        _startFromSeeds = (prefillConfig == nil);
        if (_startFromSeeds) {
            [self applyPlantStartStage:YES];
        }
        [self applyLightDefaultsForDeskSlot:_deskSlot];
    }
    return self;
}

- (void)setDeskSlot:(NSInteger)deskSlot {
    _deskSlot = MAX(0, MIN(4, deskSlot));
    [self applyLightDefaultsForDeskSlot:_deskSlot];
}

- (void)applyLightDefaultsForDeskSlot:(NSInteger)slot {
    switch (slot) {
        case 0: _lightPos = EBLightWindowIndirect; _lightIntensityUmol = 120.0; break;
        case 1: _lightPos = EBLightGrowLamp; _lightIntensityUmol = 150.0; break;
        case 2: _lightPos = EBLightWindowDirect; _lightIntensityUmol = 320.0; break;
        case 3: _lightPos = EBLightWindowIndirect; _lightIntensityUmol = 85.0; break;
        default: _lightPos = EBLightShaded; _lightIntensityUmol = 45.0; break;
    }
}

- (NSArray<NSNumber *> *)substrateFracs { return [_fracs copy]; }
- (NSArray<EBMutablePlantPlacement *> *)plants { return [_mutablePlants copy]; }
- (NSDictionary<NSNumber *, NSNumber *> *)cuttingInventory { return [_store cuttingInventory]; }

- (double)innerRadiusCM {
    // Matches EcoCore / EBBottleSceneBuilder geometric scaling across 6 bottle shapes
    double r = cbrt((_volumeL * 1000.0) / (M_PI * 2.2));
    if (_bottleShape == 0) { r = cbrt((3.0 * _volumeL * 1000.0) / (3.4 * M_PI)) * 0.90; }
    else if (_bottleShape == 2) { r = cbrt((_volumeL * 1000.0) / (M_PI * 2.5)) * 0.90; }
    else if (_bottleShape == 4) { r *= 1.06; }
    else if (_bottleShape == 5) { r *= 0.94; }
    return fmax(5.0, fmin(14.5, r));
}

- (double)estimatedWFPSPercent {
    double r = self.innerRadiusCM;
    double areaCM2 = M_PI * r * r;
    double poreVol = areaCM2 * fmax(1.5, _substrateThicknessCM) * self.radarPorosity * 0.92;
    if (poreVol <= 1.0) { return 50.0; }
    return fmin(100.0, fmax(5.0, (_initialWaterML / poreVol) * 100.0));
}

- (double)radarWaterRetention {
    double acc = 0.0;
    NSArray<EBSubstrateSpec *> *specs = _speciesRepository.substrates;
    for (NSUInteger i = 0; i < specs.count && i < _fracs.count; ++i) {
        acc += _fracs[i].doubleValue * [specs[i].params[@"water_holding_capacity"] doubleValue];
    }
    return fmin(0.98, fmax(0.08, acc / 0.72));
}

- (double)radarPorosity {
    double acc = 0.0;
    NSArray<EBSubstrateSpec *> *specs = _speciesRepository.substrates;
    for (NSUInteger i = 0; i < specs.count && i < _fracs.count; ++i) {
        acc += _fracs[i].doubleValue * [specs[i].params[@"porosity"] doubleValue];
    }
    return fmin(0.98, fmax(0.08, acc));
}

- (double)radarOrganicMatter {
    double acc = 0.0;
    NSArray<EBSubstrateSpec *> *specs = _speciesRepository.substrates;
    for (NSUInteger i = 0; i < specs.count && i < _fracs.count; ++i) {
        acc += _fracs[i].doubleValue * [specs[i].params[@"initial_oc_gC_per_L"] doubleValue];
    }
    return fmin(0.98, fmax(0.05, acc / 55.0));
}

- (double)radarDrainage {
    double acc = 0.0;
    NSArray<EBSubstrateSpec *> *specs = _speciesRepository.substrates;
    for (NSUInteger i = 0; i < specs.count && i < _fracs.count; ++i) {
        acc += _fracs[i].doubleValue * [specs[i].params[@"drainage_rate"] doubleValue];
    }
    double bonus = (_drainageType == EBDrainageNone) ? -0.10 : (0.04 * _drainageThicknessCM);
    return fmin(0.98, fmax(0.08, acc + bonus));
}

static inline double EBClampRadar(double v) {
    return fmin(0.98, fmax(0.08, v));
}

- (double)bottleRadarWaterReserve {
    double wfps = self.estimatedWFPSPercent;
    double wfpsScore = (wfps < 25.0) ? (wfps / 25.0) * 0.45
                     : ((wfps <= 62.0) ? (0.45 + 0.55 * (1.0 - fabs(wfps - 50.0) / 25.0))
                                       : fmax(0.45, 1.0 - (wfps - 62.0) / 55.0));
    NSInteger mossCount = 0;
    for (EBMutablePlantPlacement *p in _mutablePlants) {
        EBPlantSpecies *sp = [_speciesRepository plantSpeciesWithCode:p.speciesCode];
        if (sp ? sp.isMoss : (p.speciesCode == 6 || p.speciesCode == 7)) { mossCount++; }
    }
    double volBuffer = fmin(1.0, fmax(0.0, (_volumeL - 1.2) / 3.0)) * 0.10;
    double mossBonus = fmin(0.10, mossCount * 0.05);
    double v = 0.40 * self.radarWaterRetention + 0.46 * wfpsScore + volBuffer + mossBonus;
    return EBClampRadar(v);
}

- (double)bottleRadarAeration {
    double wfps = self.estimatedWFPSPercent;
    double waterlogPenalty = (wfps > 60.0) ? fmin(0.42, (wfps - 60.0) * 0.011) : 0.0;
    double drainBonus = (_drainageType == EBDrainageNone || _drainageThicknessCM < 0.2)
        ? -0.15
        : fmin(0.18, 0.045 * _drainageThicknessCM);
    double charBonus = fmin(0.10, _charcoalThicknessCM * 0.06) - (_charcoalThicknessCM < 0.1 ? 0.04 : 0.0);
    double shapeOffset = (_bottleShape == 2 || _bottleShape == 4) ? -0.05 : ((_bottleShape == 1 || _bottleShape == 3) ? 0.03 : 0.0);
    double v = 0.43 * self.radarPorosity + 0.41 * self.radarDrainage + drainBonus + charBonus + shapeOffset - waterlogPenalty;
    return EBClampRadar(v);
}

- (double)bottleRadarFertility {
    double thickBonus = fmin(0.18, (_substrateThicknessCM / 6.0) * 0.14);
    double isopodBonus = fmin(0.14, (_initIsopods / 12.0) * 0.14);
    double snailRecycle = fmin(0.05, _initSnails * 0.008);
    double volBonus = fmin(0.08, (_volumeL / 4.5) * 0.08);
    double v = 0.65 * self.radarOrganicMatter + thickBonus + isopodBonus + snailRecycle + volBonus;
    return EBClampRadar(v);
}

- (double)bottleRadarPhotosynthesis {
    if (_mutablePlants.count == 0) {
        return 0.08;
    }
    NSMutableSet<NSNumber *> *speciesSet = [NSMutableSet set];
    for (EBMutablePlantPlacement *p in _mutablePlants) {
        [speciesSet addObject:@(p.speciesCode)];
    }
    double countCurve = fmin(1.0, (double)_mutablePlants.count / 4.0) * 0.80 + fmin(0.20, speciesSet.count * 0.065);
    if (_mutablePlants.count > 7) {
        countCurve -= (_mutablePlants.count - 7) * 0.04;
    }
    double lightScore = 0.55;
    if (_lightIntensityUmol < 65.0) {
        lightScore = 0.25 + (_lightIntensityUmol / 65.0) * 0.35;
    } else if (_lightIntensityUmol <= 190.0) {
        lightScore = 0.94 - fabs(_lightIntensityUmol - 135.0) * 0.0016;
    } else {
        lightScore = fmax(0.32, 0.86 - (_lightIntensityUmol - 190.0) * 0.0028);
    }
    double totalBedCM = _drainageThicknessCM + _charcoalThicknessCM + _substrateThicknessCM;
    double headspacePenalty = (totalBedCM > 10.0) ? fmin(0.18, (totalBedCM - 10.0) * 0.035) : 0.0;
    double grazeRisk = (_initSnails > 0 && _initPredators == 0)
        ? fmin(0.18, _initSnails * 0.025)
        : fmin(0.06, MAX(0, _initSnails - _initPredators * 2) * 0.015);
    double cuttingBonus = fmin(0.12, self.draftCuttingCount * 0.05);
    double stageAdj = _startFromSeeds ? -0.04 : 0.03;
    double v = 0.48 * countCurve + 0.46 * lightScore + cuttingBonus + stageAdj - headspacePenalty - grazeRisk;
    return EBClampRadar(v);
}

- (double)bottleRadarMicroclimate {
    double tempDist = fabs(_ambientTempC - 22.5);
    double tempScore = fmax(0.18, 0.96 - tempDist * 0.085);
    double volInertia = fmin(0.16, (_volumeL / 4.0) * 0.16);
    double heatSpikePenalty = (_lightPos == EBLightWindowDirect) ? 0.16 : 0.0;
    double wfpsBalance = fmax(0.20, 1.0 - fabs(self.estimatedWFPSPercent - 50.0) / 52.0);
    double shapeBonus = (_bottleShape == 0 || _bottleShape == 3) ? 0.03 : ((_bottleShape == 2 || _bottleShape == 5) ? 0.02 : 0.0);
    double bedReserve = fmin(0.05, _drainageThicknessCM * 0.012);
    double v = 0.48 * tempScore + 0.34 * wfpsBalance + volInertia + shapeBonus + bedReserve - heatSpikePenalty;
    return EBClampRadar(v);
}

- (double)bottleRadarMoldDefense {
    double spScore = fmin(1.0, sqrt(fmax(0.0, (double)_initSpringtails) / 36.0));
    double isoBonus = fmin(0.10, (_initIsopods / 10.0) * 0.10);
    double charBonus = fmin(0.18, _charcoalThicknessCM * 0.12) - (_charcoalThicknessCM < 0.1 ? 0.06 : 0.0);
    double drainBonus = (_drainageType != EBDrainageNone && _drainageThicknessCM >= 0.4)
        ? fmin(0.12, 0.04 + _drainageThicknessCM * 0.025)
        : -0.09;
    double predBalance = (_initPredators > 0 && (_initSpringtails + _initSnails) > 0) ? 0.04 : 0.0;
    double wfps = self.estimatedWFPSPercent;
    double wetPenalty = (wfps > 64.0) ? fmin(0.32, (wfps - 64.0) * 0.010) : 0.0;
    double warmPenalty = (_ambientTempC > 26.0) ? (_ambientTempC - 26.0) * 0.035 : 0.0;
    NSInteger warnCount = 0;
    for (NSString *n in self.compatibilityNotices) {
        if ([n hasPrefix:@"⚠"]) { warnCount++; }
    }
    double crowdPenalty = (_mutablePlants.count > 6) ? (_mutablePlants.count - 6) * 0.035 : 0.0;
    double v = 0.46 * spScore + charBonus + drainBonus + isoBonus + predBalance + 0.16 - wetPenalty - warmPenalty - warnCount * 0.07 - crowdPenalty;
    return EBClampRadar(v);
}

- (NSArray<NSString *> *)bottleRadarAxisTitles {
    return @[@"保水", @"透气", @"肥力", @"光合", @"温湿", @"控霉"];
}

- (NSArray<NSNumber *> *)bottleRadarValues {
    return @[
        @(self.bottleRadarWaterReserve),
        @(self.bottleRadarAeration),
        @(self.bottleRadarFertility),
        @(self.bottleRadarPhotosynthesis),
        @(self.bottleRadarMicroclimate),
        @(self.bottleRadarMoldDefense),
    ];
}

- (NSInteger)bottleRadarOverallScore {
    NSArray<NSNumber *> *vals = [self bottleRadarValues];
    double sum = 0.0;
    for (NSNumber *n in vals) { sum += n.doubleValue; }
    return (NSInteger)llround((sum / MAX(1, (double)vals.count)) * 100.0);
}

- (NSInteger)placedCountForSpeciesCode:(NSInteger)speciesCode {
    NSInteger count = 0;
    for (EBMutablePlantPlacement *p in _mutablePlants) {
        if (p.speciesCode == speciesCode) { count++; }
    }
    return count;
}

- (void)normalizeFracsPinningIndex:(NSInteger)pin {
    for (NSInteger i = 0; i < 6; ++i) {
        double v = _fracs[i].doubleValue;
        _fracs[i] = @(fmin(1.0, fmax(0.0, v)));
    }
    if (pin >= 0 && pin < 6) {
        double pinned = _fracs[pin].doubleValue;
        double remTarget = 1.0 - pinned;
        double otherSum = 0.0;
        for (NSInteger i = 0; i < 6; ++i) {
            if (i != pin) { otherSum += _fracs[i].doubleValue; }
        }
        if (otherSum <= 1e-9) {
            double share = remTarget / 5.0;
            for (NSInteger i = 0; i < 6; ++i) {
                if (i != pin) { _fracs[i] = @(share); }
            }
        } else {
            double scale = remTarget / otherSum;
            for (NSInteger i = 0; i < 6; ++i) {
                if (i != pin) { _fracs[i] = @(_fracs[i].doubleValue * scale); }
            }
        }
    } else {
        double sum = 0.0;
        for (NSNumber *n in _fracs) { sum += n.doubleValue; }
        if (sum <= 1e-9) { _fracs[0] = @(1.0); }
        else {
            for (NSInteger i = 0; i < 6; ++i) { _fracs[i] = @(_fracs[i].doubleValue / sum); }
        }
    }
}

- (void)setSubstrateFraction:(double)value atIndex:(NSInteger)index {
    if (index < 0 || index >= 6) { return; }
    _fracs[index] = @(fmin(1.0, fmax(0.0, value)));
    [self normalizeFracsPinningIndex:index];
}

- (double)defaultCanopyForSpeciesCode:(NSInteger)code {
    EBPlantSpecies *sp = [_speciesRepository plantSpeciesWithCode:code];
    double maxCanopy = [sp.params[@"max_canopy_radius_cm"] doubleValue];
    if (maxCanopy <= 0.1) { maxCanopy = 3.0; }
    return fmin(2.4, fmax(1.2, maxCanopy * 0.22));
}

- (BOOL)canPlaceSpeciesCode:(NSInteger)speciesCode
                        atX:(double)xCM
                        atY:(double)yCM
                ignoreIndex:(NSInteger)ignoreIndex
                     reason:(NSString **)outReason {
    double rNew = [self defaultCanopyForSpeciesCode:speciesCode];
    double wallLimit = self.innerRadiusCM - 0.55;
    double distFromCenter = hypot(xCM, yCM);
    if (distFromCenter + rNew * 0.65 > wallLimit) {
        if (outReason) { *outReason = @"植物离瓶壁过近，叶片将挤压起腐"; }
        return NO;
    }
    for (NSInteger i = 0; i < (NSInteger)_mutablePlants.count; ++i) {
        if (i == ignoreIndex) { continue; }
        EBMutablePlantPlacement *other = _mutablePlants[i];
        double spacingFactor = _startFromSeeds ? 0.45 : 0.72;
        double minDist = spacingFactor * (rNew + other.initCanopyRadiusCM);
        if (hypot(xCM - other.xCM, yCM - other.yCM) < minDist) {
            if (outReason) {
                *outReason = _startFromSeeds
                    ? @"种子间距过近，萌发后将难以出芽"
                    : @"与相邻植株距离过近，冠层将严重遮光";
            }
            return NO;
        }
    }
    return YES;
}

- (BOOL)addPlantWithSpeciesCode:(NSInteger)speciesCode atX:(double)xCM atY:(double)yCM error:(NSError **)error {
    if (![self isSpeciesUnlocked:speciesCode]) {
        EBPlantSpecies *lockedSp = [_speciesRepository plantSpeciesWithCode:speciesCode];
        NSString *hint = [self unlockHintForSpeciesCode:speciesCode];
        NSString *msg = [NSString stringWithFormat:@"尚未解锁「%@」：%@", lockedSp.nameZH ?: @"物种", hint];
        if (error) { *error = [NSError errorWithDomain:@"com.ecobottle.creation" code:4 userInfo:@{NSLocalizedDescriptionKey: msg}]; }
        return NO;
    }
    if (_mutablePlants.count >= 12) {
        if (error) { *error = [NSError errorWithDomain:@"com.ecobottle.creation" code:1 userInfo:@{NSLocalizedDescriptionKey: @"单瓶最多建议栽种 12 株植物"}]; }
        return NO;
    }
    NSString *reason = nil;
    if (![self canPlaceSpeciesCode:speciesCode atX:xCM atY:yCM ignoreIndex:-1 reason:&reason]) {
        if (error) { *error = [NSError errorWithDomain:@"com.ecobottle.creation" code:2 userInfo:@{NSLocalizedDescriptionKey: reason ?: @"空间不足"}]; }
        return NO;
    }
    EBPlantSpecies *sp = [_speciesRepository plantSpeciesWithCode:speciesCode];
    double canopy = [self defaultCanopyForSpeciesCode:speciesCode];
    double height = sp.isMoss ? 1.2 : fmax(2.0, canopy * 1.4);

    EBMutablePlantPlacement *p = [[EBMutablePlantPlacement alloc] init];
    p.speciesCode = speciesCode;
    p.xCM = xCM;
    p.yCM = yCM;

    BOOL useCutting = ([self availableCuttingCountForSpeciesCode:speciesCode] > 0);
    if (useCutting) {
        NSDictionary *meta = [_store cuttingMetadataForSpeciesCode:speciesCode];
        p.fromCutting = YES;
        p.motherBottleName = meta[@"motherName"];
        p.motherGeneration = [meta[@"motherGeneration"] integerValue];
        double baseLeaf = sp.isMoss ? 0.35 : 0.25;
        double baseStem = sp.isMoss ? 0.05 : 0.14;
        double baseRoot = sp.isMoss ? 0.06 : 0.14;
        p.initLeafGC = baseLeaf * 1.35;
        p.initStemGC = baseStem * 1.35;
        p.initRootGC = baseRoot * 1.30;
        p.initNSCGC = 0.08 * 1.75; // +75% NSC acclimation reserve
        p.initHeightCM = height;
        p.initCanopyRadiusCM = canopy;
    } else if (_startFromSeeds) {
        p.initLeafGC = sp.isMoss ? 0.045 : 0.025;
        p.initStemGC = sp.isMoss ? 0.012 : 0.012;
        p.initRootGC = 0.018;
        p.initNSCGC = 0.048; // Germination endosperm reserve
        p.initHeightCM = sp.isMoss ? 0.6 : 0.9;
        p.initCanopyRadiusCM = sp.isMoss ? 0.85 : 0.70;
    } else {
        double baseLeaf = sp.isMoss ? 0.35 : 0.25;
        double baseStem = sp.isMoss ? 0.05 : 0.14;
        double baseRoot = sp.isMoss ? 0.06 : 0.14;
        p.initLeafGC = baseLeaf;
        p.initStemGC = baseStem;
        p.initRootGC = baseRoot;
        p.initNSCGC = 0.08;
        p.initHeightCM = height;
        p.initCanopyRadiusCM = canopy;
    }
    [_mutablePlants addObject:p];
    return YES;
}

- (BOOL)movePlantAtIndex:(NSInteger)index toX:(double)xCM toY:(double)yCM error:(NSError **)error {
    if (index < 0 || index >= (NSInteger)_mutablePlants.count) { return NO; }
    EBMutablePlantPlacement *p = _mutablePlants[index];
    NSString *reason = nil;
    if (![self canPlaceSpeciesCode:p.speciesCode atX:xCM atY:yCM ignoreIndex:index reason:&reason]) {
        if (error) { *error = [NSError errorWithDomain:@"com.ecobottle.creation" code:3 userInfo:@{NSLocalizedDescriptionKey: reason ?: @"位置受阻"}]; }
        return NO;
    }
    p.xCM = xCM;
    p.yCM = yCM;
    return YES;
}

- (BOOL)slideAndMovePlantAtIndex:(NSInteger)index
                         targetX:(double)xCM
                         targetY:(double)yCM
                       outFinalX:(double *)outX
                       outFinalY:(double *)outY {
    if (index < 0 || index >= (NSInteger)_mutablePlants.count) { return NO; }
    EBMutablePlantPlacement *p = _mutablePlants[index];
    double rNew = [self defaultCanopyForSpeciesCode:p.speciesCode];
    double maxR = fmax(0.5, self.innerRadiusCM - 0.55 - rNew * 0.65);

    double cx = xCM, cy = yCM;
    double dCenter = hypot(cx, cy);
    if (dCenter > maxR && dCenter > 1e-6) {
        cx *= maxR / dCenter;
        cy *= maxR / dCenter;
    }

    for (int iter = 0; iter < 4; ++iter) {
        for (NSInteger i = 0; i < (NSInteger)_mutablePlants.count; ++i) {
            if (i == index) { continue; }
            EBMutablePlantPlacement *other = _mutablePlants[i];
            double minDist = 0.72 * (rNew + other.initCanopyRadiusCM) + 0.02;
            double dx = cx - other.xCM;
            double dy = cy - other.yCM;
            double dist = hypot(dx, dy);
            if (dist < minDist) {
                double ang = (dist > 1e-4) ? atan2(dy, dx) : ((double)index * 1.9);
                cx = other.xCM + cos(ang) * minDist;
                cy = other.yCM + sin(ang) * minDist;
            }
        }
        double dc = hypot(cx, cy);
        if (dc > maxR && dc > 1e-6) {
            cx *= maxR / dc;
            cy *= maxR / dc;
        }
    }

    p.xCM = cx;
    p.yCM = cy;
    if (outX) { *outX = cx; }
    if (outY) { *outY = cy; }
    return YES;
}

- (void)removePlantAtIndex:(NSInteger)index {
    if (index >= 0 && index < (NSInteger)_mutablePlants.count) {
        [_mutablePlants removeObjectAtIndex:index];
    }
}

- (void)applyPlantStartStage:(BOOL)fromSeeds {
    _startFromSeeds = fromSeeds;
    for (EBMutablePlantPlacement *p in _mutablePlants) {
        if (p.fromCutting) { continue; }
        EBPlantSpecies *sp = [_speciesRepository plantSpeciesWithCode:p.speciesCode];
        BOOL isMoss = (sp != nil) ? sp.isMoss : (p.speciesCode == 6 || p.speciesCode == 7);
        if (fromSeeds) {
            p.initLeafGC = isMoss ? 0.045 : 0.025;
            p.initStemGC = isMoss ? 0.012 : 0.012;
            p.initRootGC = 0.018;
            p.initNSCGC = 0.048;
            p.initHeightCM = isMoss ? 0.6 : 0.9;
            p.initCanopyRadiusCM = isMoss ? 0.85 : 0.70;
        } else {
            double canopy = [self defaultCanopyForSpeciesCode:p.speciesCode];
            double height = isMoss ? 1.2 : fmax(2.0, canopy * 1.4);
            p.initLeafGC = isMoss ? 0.35 : 0.25;
            p.initStemGC = isMoss ? 0.05 : 0.14;
            p.initRootGC = isMoss ? 0.06 : 0.14;
            p.initNSCGC = 0.08;
            p.initHeightCM = height;
            p.initCanopyRadiusCM = canopy;
        }
    }
}

- (void)applyRecommendedPlanting {
    [_mutablePlants removeAllObjects];
    EBBottleConfig *rec = [EBBottleConfig presetNamed:@"A"];
    for (EBPlantPlacement *p in rec.plants) {
        EBMutablePlantPlacement *m = [[EBMutablePlantPlacement alloc] init];
        m.speciesCode = p.speciesCode;
        m.xCM = p.xCM; m.yCM = p.yCM;
        m.initLeafGC = p.initLeafGC; m.initStemGC = p.initStemGC;
        m.initRootGC = p.initRootGC; m.initNSCGC = p.initNSCGC;
        m.initHeightCM = p.initHeightCM; m.initCanopyRadiusCM = p.initCanopyRadiusCM;
        [_mutablePlants addObject:m];
    }
    if (_startFromSeeds) {
        [self applyPlantStartStage:YES];
    }
}

#pragma mark - Navigation & Tips

- (BOOL)canAdvance {
    if (_currentStep == EBCreationStepPlanting) {
        return _mutablePlants.count > 0;
    }
    return _currentStep < EBCreationStepSeal;
}

- (void)goNextStep {
    if (_currentStep < EBCreationStepSeal) { _currentStep = (EBCreationStep)(_currentStep + 1); }
}

- (void)goPreviousStep {
    if (_currentStep > EBCreationStepBottle) { _currentStep = (EBCreationStep)(_currentStep - 1); }
}

- (void)jumpToStep:(EBCreationStep)step {
    _currentStep = MAX(EBCreationStepBottle, MIN(EBCreationStepSeal, step));
}

- (NSString *)stepTitle {
    NSArray *titles = @[
        @"1/7 · 选择玻璃瓶器",
        @"2/7 · 铺设排水与隔离层",
        @"3/7 · 调配土壤基质",
        @"4/7 · 布置与栽种植物",
        @"5/7 · 放入分解者与定水",
        @"6/7 · 设定温度与桌位光线",
        @"7/7 · 封瓶检查与放入桌面",
    ];
    return titles[_currentStep];
}

- (NSString *)notebookTipTitle {
    NSArray *tips = @[
        @"手账提示 · 空间与热惯性",
        @"手账提示 · 为什么先铺陶粒",
        @"手账提示 · 有机质是一把双刃剑",
        @"手账提示 · 留出叶缘透气缝",
        @"手账提示 · 跳虫不是害虫",
        @"手账提示 · 玻璃温室效应",
        @"手账提示 · 闭合那一刻起",
    ];
    return tips[_currentStep];
}

- (NSString *)notebookTipBody {
    switch (_currentStep) {
        case EBCreationStepBottle:
            return @"容积越大的瓶子热惯性和气体缓冲库越大，昼夜剧烈振荡越轻；窄口酒瓶散热慢但水分散失极少。";
        case EBCreationStepLayers:
            return @"排水层能托住多余渗水，防止根区长期泡水引发厌氧发酵；活性炭可吸附腐败初期产生的硫化物/有机酸毒素。";
        case EBCreationStepSubstrate:
            return @"腐叶土和泥炭养分足，但微生物好氧呼吸也剧烈，配比过高叠加大水极易耗尽氧气；赤玉土与河沙可提供透气骨架。";
        case EBCreationStepPlanting:
            return @"贴玻璃的叶片更容易在冷凝水膜中浸润起霉；高低错落栽种能减少冠层互相遮荫。";
        case EBCreationStepFaunaWater:
            return @"跳虫与鼠妇以菌丝和枯落物为食，是封闭生态里的负反馈清道夫；初次浇水让孔隙饱和度落在 40%–55% 最稳妥。";
        case EBCreationStepEnvironment:
            return @"窗台正午直射可让封闭瓶内升温超过外界 10 °C 以上，触发 Q10 呼吸狂飙；植物灯与窗边散射最易达成多年稳定。";
        case EBCreationStepSeal:
            return @"封瓶后系统严格遵循碳/氧/水质量守恒，成败完全由内部耦合反馈自己演化出来。";
    }
}

- (EBBottleConfig *)buildConfig {
    NSMutableArray<NSDictionary *> *plantDicts = [NSMutableArray arrayWithCapacity:_mutablePlants.count];
    for (EBMutablePlantPlacement *m in _mutablePlants) {
        [plantDicts addObject:[[m toImmutablePlacement] toDictionary]];
    }
    NSInteger effectiveSpringtails = _initSpringtails;
    if (self.draftCuttingCount > 0 && effectiveSpringtails == 0) {
        effectiveSpringtails = 3; // Symbiotic micro-fauna carryover from acclimated mother soil
    }
    return [[EBBottleConfig alloc] initWithDictionary:@{
        @"volumeL": @(_volumeL),
        @"glassThicknessMM": @(3.0),
        @"openingDiameterCM": @((_bottleShape == 2 || _bottleShape == 4) ? 3.2 : 8.5),
        @"drainageThicknessCM": @(_drainageThicknessCM),
        @"charcoalThicknessCM": @(_charcoalThicknessCM),
        @"substrateThicknessCM": @(_substrateThicknessCM),
        @"initialWaterML": @(_initialWaterML),
        @"initialTempC": @(_ambientTempC),
        @"initialRH": @(0.68),
        @"ambientTempC": @(_ambientTempC),
        @"lightIntensityUmol": @(_lightIntensityUmol),
        @"decorWoodGC": @(1.5),
        @"decorStoneG": @(120.0),
        @"bottleShape": @(_bottleShape),
        @"drainageType": @(_drainageType),
        @"barrierType": @(_barrierType),
        @"lightPos": @(_lightPos),
        @"initSpringtails": @(effectiveSpringtails),
        @"initIsopods": @(_initIsopods),
        @"initSnails": @(_initSnails),
        @"initPredators": @(_initPredators),
        @"substrateFracs": _fracs,
        @"plants": plantDicts,
    }];
}

- (EBBottleRecord *)sealAndCreateBottleWithError:(NSError **)error {
    EBBottleConfig *cfg = [self buildConfig];
    uint64_t seed = _customSeed;
    if (seed == 0) {
        seed = ((uint64_t)arc4random() << 32) | (uint64_t)arc4random();
        if (seed == 0) { seed = 20261126ULL; }
    }
    NSInteger nextGen = self.projectedGeneration;
    NSString *firstMother = nil;
    for (EBMutablePlantPlacement *m in _mutablePlants) {
        if (m.fromCutting && m.motherBottleName.length > 0) {
            firstMother = m.motherBottleName;
            break;
        }
    }
    EBBottleRecord *created = [_store createBottleWithName:_bottleName config:cfg seed:seed deskSlot:_deskSlot error:error];
    if (created) {
        for (EBMutablePlantPlacement *m in _mutablePlants) {
            if (m.fromCutting) {
                [_store consumeCuttingForSpeciesCode:m.speciesCode];
            }
        }
        if (nextGen > 0) {
            [_store setLineageGeneration:nextGen motherName:firstMother forBottleID:created.bottleID];
        }
    }
    return created;
}

- (BOOL)isSpeciesUnlocked:(NSInteger)speciesCode {
    return [_store isPlantSpeciesUnlocked:speciesCode];
}

- (BOOL)isIsopodUnlocked {
    return [_store isAnimalSpeciesUnlocked:1];
}

- (BOOL)isSnailUnlocked {
    return [_store isAnimalSpeciesUnlocked:2];
}

- (BOOL)isPredatorUnlocked {
    return [_store isAnimalSpeciesUnlocked:3];
}

- (NSString *)unlockHintForSpeciesCode:(NSInteger)speciesCode {
    return [_store unlockRequirementForSpeciesCode:speciesCode isAnimal:NO];
}

- (NSString *)isopodUnlockHint {
    return [_store unlockRequirementForSpeciesCode:1 isAnimal:YES];
}

- (NSString *)snailUnlockHint {
    return [_store unlockRequirementForSpeciesCode:2 isAnimal:YES];
}

- (NSString *)predatorUnlockHint {
    return [_store unlockRequirementForSpeciesCode:3 isAnimal:YES];
}

- (NSString *)foodWebHintText {
    if (_initSnails > 0 && _initPredators == 0 && _mutablePlants.count < 3) {
        return @"⚠ 食物网失衡：仅投放琥珀蜗牛且植被偏少时，幼苗可能被过度啃食；建议搭配拟蝎控群。";
    }
    if (_initPredators > 0 && (_initSnails == 0 && _initSpringtails < 10 && _initIsopods == 0)) {
        return @"⚠ 猎物不足：拟蝎缺少跳虫/蜗牛作为猎物时将很快饥饿消退。";
    }
    if (_initSnails > 0 && _initPredators > 0) {
        return @"★ 三级食物网就绪：植物 → 蜗牛/跳虫 → 拟蝎 将在模拟中演化出动态种群波动。";
    }
    return @"提示：白跳虫清霉、白鼠妇分解枯落物、琥珀蜗牛适度控草、拟蝎抑制虫口爆发。";
}

- (NSInteger)availableCuttingCountForSpeciesCode:(NSInteger)speciesCode {
    NSInteger stored = [_store cuttingInventory][@(speciesCode)].integerValue;
    NSInteger reserved = 0;
    for (EBMutablePlantPlacement *p in _mutablePlants) {
        if (p.fromCutting && p.speciesCode == speciesCode) { reserved++; }
    }
    return MAX(0, stored - reserved);
}

- (NSInteger)draftCuttingCount {
    NSInteger c = 0;
    for (EBMutablePlantPlacement *p in _mutablePlants) {
        if (p.fromCutting) { c++; }
    }
    return c;
}

- (NSInteger)projectedGeneration {
    NSInteger maxMother = -1;
    for (EBMutablePlantPlacement *p in _mutablePlants) {
        if (p.fromCutting) { maxMother = MAX(maxMother, p.motherGeneration); }
    }
    return (maxMother >= 0) ? (maxMother + 1) : 0;
}

- (NSArray<NSString *> *)compatibilityNotices {
    NSMutableArray<NSString *> *notices = [NSMutableArray array];
    BOOL hasSucculent = NO, hasMoss = NO, hasBasil = NO, hasFern = NO;
    for (EBMutablePlantPlacement *p in _mutablePlants) {
        if (p.speciesCode == 8) { hasSucculent = YES; }
        if (p.speciesCode == 6 || p.speciesCode == 7) { hasMoss = YES; }
        if (p.speciesCode == 9) { hasBasil = YES; }
        if (p.speciesCode == 3) { hasFern = YES; }
    }
    if (self.draftCuttingCount > 0) {
        [notices addObject:[NSString stringWithFormat:@"★ 已启用 %ld 株母瓶驯化插穗：初始储糖 NSC +75%%、根叶更饱满，并将继承为 F%ld 代",
                            (long)self.draftCuttingCount, (long)self.projectedGeneration]];
    }
    if (hasSucculent && (hasMoss || self.estimatedWFPSPercent > 48.0)) {
        [notices addObject:@"⚠ 湿度冲突：多肉拟石莲耐旱怕涝，与苔藓或较高浇水同瓶易烂根"];
    }
    if (hasBasil && _lightIntensityUmol < 95.0) {
        [notices addObject:@"⚠ 光照偏弱：罗勒光补偿点较高，放在背光槽位易徒长黄化"];
    }
    if (hasFern && _lightPos == EBLightWindowDirect) {
        [notices addObject:@"⚠ 强光焦灼：铁线蕨偏喜柔和散射光，窗口直晒极易积热萎蔫"];
    }
    if (self.estimatedWFPSPercent > 65.0 && _drainageType == EBDrainageNone) {
        [notices addObject:@"⚠ 厌氧风险：无陶粒排水层且 WFPS 偏高，底部易缺氧发黑"];
    }
    if (_initSnails > 0 && _initPredators == 0 && _mutablePlants.count < 3) {
        [notices addObject:@"⚠ 植食过载：植物较少且无拟蝎天敌时，琥珀蜗牛易啃光幼嫩叶片"];
    }
    if ((_drainageThicknessCM + _charcoalThicknessCM + _substrateThicknessCM) > 11.5) {
        [notices addObject:@"⚠ 基质过厚：底床占去过多瓶高，压缩植物舒展与气库空间"];
    }
    return [notices copy];
}

@end
