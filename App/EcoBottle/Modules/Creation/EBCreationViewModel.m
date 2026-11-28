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
        _initialWaterML = base.initialWaterML;
        _ambientTempC = base.ambientTempC;
        if (prefillConfig) {
            _lightPos = (EBLightPosition)base.lightPos;
            _lightIntensityUmol = base.lightIntensityUmol;
        } else {
            [self applyLightDefaultsForDeskSlot:_deskSlot];
        }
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
    // Matches EcoCore / EBBottleSceneBuilder geometric scaling
    double r = cbrt((_volumeL * 1000.0) / (M_PI * 2.2));
    if (_bottleShape == 0) { r = cbrt((3.0 * _volumeL * 1000.0) / (3.4 * M_PI)) * 0.90; }
    else if (_bottleShape == 2) { r = cbrt((_volumeL * 1000.0) / (M_PI * 2.5)) * 0.90; }
    return fmax(5.0, fmin(14.0, r));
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
        double minDist = 0.72 * (rNew + other.initCanopyRadiusCM);
        if (hypot(xCM - other.xCM, yCM - other.yCM) < minDist) {
            if (outReason) { *outReason = @"与相邻植株距离过近，冠层将严重遮光"; }
            return NO;
        }
    }
    return YES;
}

- (BOOL)addPlantWithSpeciesCode:(NSInteger)speciesCode atX:(double)xCM atY:(double)yCM error:(NSError **)error {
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
    p.initLeafGC = sp.isMoss ? 0.35 : 0.25;
    p.initStemGC = sp.isMoss ? 0.05 : 0.14;
    p.initRootGC = sp.isMoss ? 0.06 : 0.14;
    p.initNSCGC = 0.08;
    p.initHeightCM = height;
    p.initCanopyRadiusCM = canopy;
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
    return [[EBBottleConfig alloc] initWithDictionary:@{
        @"volumeL": @(_volumeL),
        @"glassThicknessMM": @(3.0),
        @"openingDiameterCM": @(_bottleShape == 2 ? 3.2 : 8.5),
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
        @"initSpringtails": @(_initSpringtails),
        @"initIsopods": @(_initIsopods),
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
    return [_store createBottleWithName:_bottleName config:cfg seed:seed deskSlot:_deskSlot error:error];
}

@end
