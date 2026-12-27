#import "EBEventNarrator.h"
#import "eco_core.h"

@implementation EBEventNarrator {
    EBSpeciesRepository *_species;
}

- (instancetype)initWithSpeciesRepository:(EBSpeciesRepository *)species {
    self = [super init];
    if (self) { _species = species; }
    return self;
}

- (NSString *)fluxDisplayName:(NSInteger)fluxID {
    switch (fluxID) {
        case ECO_FLUX_PHOTOSYNTHESIS: return @"光合固碳";
        case ECO_FLUX_PLANT_RESPIRATION: return @"植物呼吸";
        case ECO_FLUX_AEROBIC_DECOMP: return @"好氧分解";
        case ECO_FLUX_ANAEROBIC_DECOMP: return @"厌氧发酵";
        case ECO_FLUX_TOXIN_ACCUMULATION: return @"硫化物/毒素积累";
        case ECO_FLUX_TRANSPIRATION: return @"叶片蒸腾";
        case ECO_FLUX_CONDENSATION: return @"瓶壁冷凝";
        case ECO_FLUX_HEAT_GAIN: return @"温室增温";
        case ECO_FLUX_MOLD_GROWTH: return @"菌丝扩张";
        case ECO_FLUX_FAUNA_GRAZING: return @"分解者啃食";
        case ECO_FLUX_LIGHT_COMPETITION: return @"冠层遮荫";
        case ECO_FLUX_HERBIVORY: return @"植食啃食";
        case ECO_FLUX_PREDATION: return @"捕食调控";
        default: return @"微弱波动";
    }
}

- (NSString *)narrateEvent:(EBEcoEvent *)event {
    NSInteger day = (NSInteger)floor(event.simTimeMinutes / 1440.0) + 1;
    NSInteger hour = ((NSInteger)floor(event.simTimeMinutes / 60.0)) % 24;
    NSUInteger pick = ((NSUInteger)llround(event.simTimeMinutes) + (NSUInteger)event.type) % 3;

    NSString *plantName = @"植物";
    if (event.subjectIndex >= 0 && event.type == EBEcoEventPlantDied) {
        EBPlantSpecies *sp = [_species plantSpeciesWithCode:(NSInteger)llround(event.value)];
        if (sp.nameZH.length > 0) { plantName = sp.nameZH; }
    }

    NSString *body = nil;
    switch (event.type) {
        case EBEcoEventFirstCondensation: {
            NSArray *t = @[
                @"瓶壁温度跌破露点，玻璃内侧凝出第一层细密雾气。",
                @"水汽在微凉的玻璃内壁结成薄雾，封闭水循环正式接通。",
                @"夜间温差带来第一次冷凝，瓶壁挂上一层柔和的晨露。",
            ];
            body = t[pick];
            break;
        }
        case EBEcoEventMoldEmerged: {
            NSArray *t = @[
                [NSString stringWithFormat:@"表层基质冒出白色菌丝斑块（覆盖约 %.0f%%）。", event.value * 100.0],
                [NSString stringWithFormat:@"高湿环境触发霉菌萌发，菌丝覆盖率升至 %.0f%%。", event.value * 100.0],
                [NSString stringWithFormat:@"落叶与表土交界处出现灰白菌丝（%.0f%% 覆盖）。", event.value * 100.0],
            ];
            body = t[pick];
            break;
        }
        case EBEcoEventLowO2: {
            NSArray *t = @[
                [NSString stringWithFormat:@"瓶内氧气跌破警戒线（%.1f%%），呼吸耗氧正在压过产氧。", event.value * 100.0],
                [NSString stringWithFormat:@"空气含氧量降至 %.1f%%，密闭空间显得有些憋闷。", event.value * 100.0],
                [NSString stringWithFormat:@"监测到低氧信号（O2 %.1f%%），根区与动物活动受限。", event.value * 100.0],
            ];
            body = t[pick];
            break;
        }
        case EBEcoEventHighCO2: {
            NSArray *t = @[
                [NSString stringWithFormat:@"瓶内 CO2 聚积至 %.0f ppm，分解呼吸远高于白日同化。", event.value],
                [NSString stringWithFormat:@"二氧化碳浓度攀升到 %.0f ppm，微生物正剧烈呼吸。", event.value],
                [NSString stringWithFormat:@"空气 CO2 达 %.0f ppm，夜间呼吸累积显著。", event.value],
            ];
            body = t[pick];
            break;
        }
        case EBEcoEventOverheat: {
            NSArray *t = @[
                [NSString stringWithFormat:@"瓶内气温冲上 %.1f °C，玻璃温室效应正在放大热负荷。", event.value],
                [NSString stringWithFormat:@"出现高温预警（%.1f °C），植物呼吸速率按 Q10 陡增。", event.value],
                [NSString stringWithFormat:@"直射光下瓶温达 %.1f °C，叶片蒸腾与热胁迫加剧。", event.value],
            ];
            body = t[pick];
            break;
        }
        case EBEcoEventPlantStressed: {
            NSArray *t = @[
                [NSString stringWithFormat:@"第 %ld 号植株健康度滑落至 %.0f%%，叶缘显露疲态。", (long)event.subjectIndex + 1, event.value * 100.0],
                [NSString stringWithFormat:@"观察到第 %ld 号植株陷入胁迫（健康 %.0f%%）。", (long)event.subjectIndex + 1, event.value * 100.0],
                [NSString stringWithFormat:@"第 %ld 号植物活力下降（%.0f%%），正消耗储备维持代谢。", (long)event.subjectIndex + 1, event.value * 100.0],
            ];
            body = t[pick];
            break;
        }
        case EBEcoEventPlantDied: {
            NSArray *t = @[
                [NSString stringWithFormat:@"%@ 停止代谢并化为枯落物，碳氮回归表层基质。", plantName],
                [NSString stringWithFormat:@"%@ 未能熬过本轮胁迫，全部生物量转入分解库。", plantName],
                [NSString stringWithFormat:@"%@ 彻底萎蔫死亡，新生枯落物可能喂养后续菌群。", plantName],
            ];
            body = t[pick];
            break;
        }
        case EBEcoEventFaunaBoom: {
            NSArray *t = @[
                [NSString stringWithFormat:@"跳虫种群翻倍至 %.0f 只，表土可见细小白点频繁巡逻。", event.value],
                [NSString stringWithFormat:@"食物充足刺激跳虫繁殖，数量攀升到 %.0f 只。", event.value],
                [NSString stringWithFormat:@"分解者迎来繁荣期，跳虫规模扩大至 %.0f 只。", event.value],
            ];
            body = t[pick];
            break;
        }
        case EBEcoEventFaunaCrash: {
            NSArray *t = @[
                [NSString stringWithFormat:@"跳虫锐减至 %.0f 只，失去天敌后霉菌风险升高。", event.value],
                [NSString stringWithFormat:@"环境恶化导致跳虫近乎绝迹（仅余 %.0f 只）。", event.value],
                [NSString stringWithFormat:@"跳虫种群崩塌（%.0f 只），分解链条出现缺口。", event.value],
            ];
            body = t[pick];
            break;
        }
        case EBEcoEventCriticalWarning: {
            NSArray *t = @[
                [NSString stringWithFormat:@"捕捉到临界慢化信号（预警指数 %.2f），系统恢复力下降。", event.value],
                [NSString stringWithFormat:@"CO2 波动与生理指标同步恶化（临界指数 %.2f）。", event.value],
                [NSString stringWithFormat:@"生态瓶逼近稳态边界（临界指数 %.2f），正进入预警期。", event.value],
            ];
            body = t[pick];
            break;
        }
        case EBEcoEventCollapse: {
            NSArray *t = @[
                @"生态瓶跨越崩溃阈值，稳态彻底瓦解，可查看尸检因果链。",
                @"系统落入崩溃吸引盆，生命循环终止，已锁定归档待复盘。",
                @"瓶内生境失衡崩溃，所有关键事件已汇入尸检报告。",
            ];
            body = t[pick];
            break;
        }
        case EBEcoEventWeatherShift: {
            NSString *trend = (event.value >= 0.0)
                ? [NSString stringWithFormat:@"外部微气候显著升温（%+.1f °C），窗区蒸发与呼吸负荷上升。", event.value]
                : [NSString stringWithFormat:@"外部天气转凉（%+.1f °C），瓶壁露点凝结趋于活跃。", event.value];
            body = trend;
            break;
        }
        case EBEcoEventHerbivoreSurge: {
            NSArray *t = @[
                [NSString stringWithFormat:@"琥珀蜗牛数量增至 %.0f 只，鲜嫩叶片被明显啃食。", event.value],
                [NSString stringWithFormat:@"植食蜗牛迎来繁殖潮（%.0f 只），建议关注嫩叶保留率或引入拟蝎。", event.value],
                [NSString stringWithFormat:@"检测到蜗牛种群扩张（%.0f 只），表土氮磷周转加快。", event.value],
            ];
            body = t[pick];
            break;
        }
        default:
            body = @"瓶内微环境发生记录事件。";
            break;
    }

    NSInteger topFlux = event.dominantFluxIDs.count > 0 ? event.dominantFluxIDs.firstObject.integerValue : 0;
    NSString *driver = topFlux > 0 ? [NSString stringWithFormat:@" [主导: %@]", [self fluxDisplayName:topFlux]] : @"";
    return [NSString stringWithFormat:@"第 %ld 天 %02ld:00 — %@%@", (long)day, (long)hour, body, driver];
}

- (NSString *)headlineForOfflineMinutes:(double)minutes eventCount:(NSUInteger)count {
    double days = minutes / 1440.0;
    if (days >= 1.0) {
        return [NSString stringWithFormat:@"离线 %.1f 模拟天，记录 %lu 项变化", days, (unsigned long)count];
    }
    return [NSString stringWithFormat:@"离线 %.1f 模拟小时，记录 %lu 项变化", minutes / 60.0, (unsigned long)count];
}

@end
