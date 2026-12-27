#import "EBAchievementService.h"
#import "eco_core.h"

static NSString *const kEBAchievementsKey = @"com.ecobottle.achievements.unlocked";
static NSString *const kEBObservedWarnKey = @"com.ecobottle.achievements.observedWarnings";
static NSString *const kEBObservedStressKey = @"com.ecobottle.achievements.observedStress";

@implementation EBAchievementInfo
- (instancetype)initWithID:(EBAchievementID)aid title:(NSString *)t subtitle:(NSString *)sub unlocked:(BOOL)u {
    self = [super init];
    if (self) {
        _achievementID = aid;
        _title = [t copy];
        _subtitle = [sub copy];
        _unlocked = u;
    }
    return self;
}
@end

@implementation EBAchievementService {
    NSUserDefaults *_defaults;
}

- (instancetype)initWithUserDefaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (self) {
        _defaults = defaults ?: [NSUserDefaults standardUserDefaults];
    }
    return self;
}

- (void)recordEarlyWarningObservedForBottleID:(NSString *)bottleID {
    if (bottleID.length == 0) { return; }
    @synchronized (self) {
        NSMutableSet *set = [NSMutableSet setWithArray:[_defaults arrayForKey:kEBObservedWarnKey] ?: @[]];
        [set addObject:bottleID];
        [_defaults setObject:set.allObjects forKey:kEBObservedWarnKey];
    }
}

- (BOOL)hasObservedEarlyWarningForBottleID:(NSString *)bottleID {
    NSArray *arr = [_defaults arrayForKey:kEBObservedWarnKey] ?: @[];
    return [arr containsObject:bottleID];
}

- (BOOL)isUnlocked:(EBAchievementID)achievementID {
    NSArray<NSNumber *> *arr = [_defaults arrayForKey:kEBAchievementsKey] ?: @[];
    return [arr containsObject:@(achievementID)];
}

- (BOOL)unlockAchievement:(EBAchievementID)achievementID {
    @synchronized (self) {
        NSMutableSet<NSNumber *> *set = [NSMutableSet setWithArray:[_defaults arrayForKey:kEBAchievementsKey] ?: @[]];
        if ([set containsObject:@(achievementID)]) { return NO; }
        [set addObject:@(achievementID)];
        [_defaults setObject:set.allObjects forKey:kEBAchievementsKey];
        return YES;
    }
}

- (void)evaluateSnapshot:(EBBottleSnapshot *)snapshot events:(NSArray<EBEcoEvent *> *)events bottleID:(NSString *)bottleID {
    if (!snapshot) { return; }

    if (snapshot.criticalIndex >= 0.30) {
        [self recordEarlyWarningObservedForBottleID:bottleID];
    }
    if (snapshot.status == EBBottleStatusCollapsed && [self hasObservedEarlyWarningForBottleID:bottleID]) {
        [self unlockAchievement:EBAchievementProphet];
    }
    if ((snapshot.simTimeMinutes / 1440.0) >= 60.0 && snapshot.livingPlantCount > 0) {
        [self unlockAchievement:EBAchievementLatimer];
    }
    if (snapshot.airO2Frac < 0.185) {
        BOOL soilRespDom = NO;
        for (EBEcoEvent *ev in events) {
            if ([ev.dominantFluxIDs.firstObject integerValue] == ECO_FLUX_AEROBIC_DECOMP) {
                soilRespDom = YES;
                break;
            }
        }
        if (soilRespDom) {
            [self unlockAchievement:EBAchievementBiosphere2];
        }
    }

    double simDays = snapshot.simTimeMinutes / 1440.0;
    if (simDays >= 15.0 && snapshot.livingPlantCount > 0 && snapshot.snailCount > 0 && snapshot.predatorCount > 0) {
        [self unlockAchievement:EBAchievementFoodWeb];
    }

    if (bottleID.length > 0) {
        if (snapshot.criticalIndex >= 0.42 || snapshot.meanMoldCoverage >= 0.22 || fabs(snapshot.weatherTempOffsetC) >= 2.6) {
            @synchronized (self) {
                NSMutableSet *stressSet = [NSMutableSet setWithArray:[_defaults arrayForKey:kEBObservedStressKey] ?: @[]];
                [stressSet addObject:bottleID];
                [_defaults setObject:stressSet.allObjects forKey:kEBObservedStressKey];
            }
        } else if (snapshot.status == EBBottleStatusHealthy && snapshot.criticalIndex < 0.22 && snapshot.meanMoldCoverage < 0.12) {
            NSArray *stressArr = [_defaults arrayForKey:kEBObservedStressKey] ?: @[];
            if ([stressArr containsObject:bottleID]) {
                [self unlockAchievement:EBAchievementResilientRecovery];
            }
        }
    }

    if (snapshot.status == EBBottleStatusHealthy && snapshot.livingPlantCount > 0) {
        BOOL hasRarePlant = NO;
        for (EBPlantSnapshot *p in snapshot.plants) {
            if (p.alive && p.speciesIndex >= 10) {
                hasRarePlant = YES;
                break;
            }
        }
        if (hasRarePlant || (snapshot.livingPlantCount >= 4 && simDays >= 10.0)) {
            [self unlockAchievement:EBAchievementGlasshouseCollector];
        }
    }
}

- (NSArray<EBAchievementInfo *> *)allAchievements {
    return @[
        [[EBAchievementInfo alloc] initWithID:EBAchievementProphet
                                        title:@"先知 · 临界慢化观测者"
                                     subtitle:@"在崩溃前打开过预警详情页并见证系统跨过临界点"
                                     unlocked:[self isUnlocked:EBAchievementProphet]],
        [[EBAchievementInfo alloc] initWithID:EBAchievementLatimer
                                        title:@"Latimer 致敬 · 四十载孤瓶"
                                     subtitle:@"让一只全封闭生态瓶健康跨越 60 模拟天"
                                     unlocked:[self isUnlocked:EBAchievementLatimer]],
        [[EBAchievementInfo alloc] initWithID:EBAchievementBiosphere2
                                        title:@"生物圈 2 号回响"
                                     subtitle:@"见证高有机质基质好氧呼吸将空气 O2 拉低至警戒以下"
                                     unlocked:[self isUnlocked:EBAchievementBiosphere2]],
        [[EBAchievementInfo alloc] initWithID:EBAchievementFateBifurcation
                                        title:@"命运分岔 · 蝴蝶效应"
                                     subtitle:@"在孪生瓶对照实验中观察到微小扰动引发的稳态分叉"
                                     unlocked:[self isUnlocked:EBAchievementFateBifurcation]],
        [[EBAchievementInfo alloc] initWithID:EBAchievementFoodWeb
                                        title:@"三级食物网 · 动态平衡"
                                     subtitle:@"让植物、琥珀蜗牛与天敌拟蝎在同一瓶内协同共存满 15 模拟天"
                                     unlocked:[self isUnlocked:EBAchievementFoodWeb]],
        [[EBAchievementInfo alloc] initWithID:EBAchievementResilientRecovery
                                        title:@"化险为夷 · 稳态回弹"
                                     subtitle:@"在经历天气波或霉变高压预警后通过养护/自调节恢复健康稳态"
                                     unlocked:[self isUnlocked:EBAchievementResilientRecovery]],
        [[EBAchievementInfo alloc] initWithID:EBAchievementGlasshouseCollector
                                        title:@"花房收藏家"
                                     subtitle:@"成功培育珍稀花房植物（宝石兰/凤梨等），或让 ≥4 种植物稳定共生 10 天"
                                     unlocked:[self isUnlocked:EBAchievementGlasshouseCollector]],
    ];
}

@end
