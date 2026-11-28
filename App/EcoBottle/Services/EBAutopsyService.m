#import "EBAutopsyService.h"
#import "eco_core.h"

@implementation EBAutopsyService {
    EBEventNarrator *_narrator;
}

- (instancetype)initWithNarrator:(EBEventNarrator *)narrator {
    self = [super init];
    if (self) { _narrator = narrator; }
    return self;
}

- (NSInteger)dominantFluxInEvents:(NSArray<EBEcoEvent *> *)events {
    NSMutableDictionary<NSNumber *, NSNumber *> *scores = [NSMutableDictionary dictionary];
    for (EBEcoEvent *e in events) {
        for (NSUInteger i = 0; i < e.dominantFluxIDs.count && i < e.dominantFluxValues.count; ++i) {
            NSNumber *fid = e.dominantFluxIDs[i];
            if (fid.integerValue == ECO_FLUX_NONE) { continue; }
            scores[fid] = @(scores[fid].doubleValue + e.dominantFluxValues[i].doubleValue);
        }
    }
    NSInteger best = ECO_FLUX_NONE;
    double bestScore = -1.0;
    for (NSNumber *fid in scores) {
        if (scores[fid].doubleValue > bestScore) { bestScore = scores[fid].doubleValue; best = fid.integerValue; }
    }
    return best;
}

- (NSArray<NSString *> *)causalChainForSnapshot:(EBBottleSnapshot *)snapshot events:(NSArray<EBEcoEvent *> *)events {
    NSInteger dom = [self dominantFluxInEvents:events];
    if (dom == ECO_FLUX_HEAT_GAIN || snapshot.airTempC > 38.0) {
        return @[
            @"强直射光照入瓶壁温室",
            [NSString stringWithFormat:@"瓶内空气过热（当前 %.1f °C）", snapshot.airTempC],
            @"呼吸速率随 Q10 指数攀升而光合受阻",
            @"热胁迫叠加缺氧导致植株与动物成片死亡",
        ];
    }
    if (dom == ECO_FLUX_TOXIN_ACCUMULATION || dom == ECO_FLUX_ANAEROBIC_DECOMP || snapshot.meanSoilWFPS > 0.72) {
        return @[
            [NSString stringWithFormat:@"土壤充水孔隙率过高（WFPS %.0f%%）", snapshot.meanSoilWFPS * 100.0],
            @"孔隙氧气扩散受阻，微生物转向厌氧发酵",
            [NSString stringWithFormat:@"硫化物/有机酸毒素积聚（活性炭余量 %.0f%%）", snapshot.charcoalRemainingFrac * 100.0],
            @"根系坏死并释放枯落物，推动腐败正反馈螺旋",
        ];
    }
    if (dom == ECO_FLUX_MOLD_GROWTH || snapshot.maxMoldCoverage > 0.30) {
        return @[
            [NSString stringWithFormat:@"长期高湿（RH %.0f%%）叠加表层易分解物", snapshot.airRH * 100.0],
            @"缺少足量跳虫啃食控霉，菌丝快速扩张",
            @"菌丝覆叶并耗氧，触发植物成片萎蔫",
        ];
    }
    return @[
        [NSString stringWithFormat:@"主导过程：%@", [_narrator fluxDisplayName:dom]],
        [NSString stringWithFormat:@"空气 O2 %.1f%% / CO2 %.0f ppm", snapshot.airO2Frac * 100.0, snapshot.airCO2ppm],
        @"物质与能量收支持续偏离稳态吸引盆",
        @"植物陆续死亡引发系统崩溃",
    ];
}

- (NSString *)suggestionForSnapshot:(EBBottleSnapshot *)snapshot events:(NSArray<EBEcoEvent *> *)events {
    NSInteger dom = [self dominantFluxInEvents:events];
    if (dom == ECO_FLUX_HEAT_GAIN || snapshot.airTempC > 38.0) {
        return @"下次可以试试：把瓶子移离窗边直晒区（改用散射光或植物灯），或加放石块提高热惯性。";
    }
    if (dom == ECO_FLUX_TOXIN_ACCUMULATION || dom == ECO_FLUX_ANAEROBIC_DECOMP || snapshot.meanSoilWFPS > 0.72) {
        return @"下次可以试试：铺设至少 2.5 cm 陶粒排水层、加入活性炭层，并把初始浇水量降到孔隙 40%–55%。";
    }
    if (dom == ECO_FLUX_MOLD_GROWTH || snapshot.maxMoldCoverage > 0.30) {
        return @"下次可以试试：投放 30+ 只跳虫建立控霉负反馈，或降低泥炭/腐叶土比例与初始湿度。";
    }
    return @"下次可以试试：保证中等散射光照与适中浇水，避免高有机质基质与弱光同时出现。";
}

@end
