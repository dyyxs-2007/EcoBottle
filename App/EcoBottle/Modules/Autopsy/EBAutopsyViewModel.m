#import "EBAutopsyViewModel.h"

@implementation EBAutopsyViewModel

- (instancetype)initWithBottleID:(NSString *)bottleID
                        snapshot:(EBBottleSnapshot *)snapshot
                     bottleStore:(id<EBBottleStoreProtocol>)store
                      repository:(id<EBBottleRepositoryProtocol>)repo
                         autopsy:(EBAutopsyService *)autopsy {
    self = [super init];
    if (self) {
        _bottleID = [bottleID copy];
        EBBottleRecord *rec = [store recordForBottleID:bottleID];
        EBBottleSnapshot *snap = snapshot ?: [[store engineForBottleID:bottleID] currentSnapshot];
        NSArray<EBEcoEvent *> *events = [repo fetchEventsForBottleID:bottleID limit:128 error:nil] ?: @[];

        _bottleTitle = [NSString stringWithFormat:@"%@ · 生态解剖报告", rec.name ?: @"生态瓶"];
        if (snap) {
            _summaryMetricsText = [NSString stringWithFormat:
                                   @"终止时刻：第 %.1f 天  |  存活植物：%ld/%ld\n"
                                   @"O2 %.1f%%  ·  CO2 %.0f ppm  ·  温度 %.1f °C  ·  WFPS %.0f%%  ·  霉菌 %.0f%%",
                                   snap.simTimeMinutes / 1440.0, (long)snap.livingPlantCount, (long)snap.plantCount,
                                   snap.airO2Frac * 100.0, snap.airCO2ppm, snap.airTempC,
                                   snap.meanSoilWFPS * 100.0, snap.maxMoldCoverage * 100.0];
            _causalChain = [autopsy causalChainForSnapshot:snap events:events];
            _suggestionText = [autopsy suggestionForSnapshot:snap events:events];
            _suggestedRetryConfig = [self buildRetryConfigFromOriginal:rec.config snapshot:snap];
        } else {
            _summaryMetricsText = @"尚无终止快照数据";
            _causalChain = @[@"未获取到有效状态快照", @"系统无法重构通量因果链"];
            _suggestionText = @"下次可以试试：以推荐配方启动一个对照瓶。";
            _suggestedRetryConfig = rec.config ?: [EBBottleConfig presetNamed:@"A"];
        }
    }
    return self;
}

- (EBBottleConfig *)buildRetryConfigFromOriginal:(EBBottleConfig *)orig snapshot:(EBBottleSnapshot *)snap {
    EBBottleConfig *base = orig ?: [EBBottleConfig presetNamed:@"A"];
    NSMutableDictionary *overrides = [NSMutableDictionary dictionary];
    if (snap.airTempC > 36.0 || base.lightPos == EBLightWindowDirect) {
        overrides[@"lightPos"] = @(EBLightWindowIndirect);
        overrides[@"lightIntensityUmol"] = @(120.0);
        overrides[@"ambientTempC"] = @(MIN(23.0, base.ambientTempC));
    }
    if (snap.meanSoilWFPS > 0.68 || snap.meanSoilAnaerobic > 0.45) {
        overrides[@"drainageType"] = @(EBDrainageLeca);
        overrides[@"drainageThicknessCM"] = @(MAX(2.5, base.drainageThicknessCM));
        overrides[@"charcoalThicknessCM"] = @(MAX(1.0, base.charcoalThicknessCM));
        overrides[@"initialWaterML"] = @(MIN(260.0, MAX(180.0, base.initialWaterML * 0.65)));
    }
    if (snap.maxMoldCoverage > 0.25) {
        overrides[@"initSpringtails"] = @(MAX(35, base.initSpringtails));
        overrides[@"initialWaterML"] = @(MIN(270.0, base.initialWaterML * 0.82));
    }
    if (overrides.count == 0) {
        overrides[@"lightPos"] = @(EBLightWindowIndirect);
        overrides[@"lightIntensityUmol"] = @(125.0);
        overrides[@"initSpringtails"] = @(MAX(25, base.initSpringtails));
    }
    return [base configByApplyingOverrides:overrides];
}

@end
