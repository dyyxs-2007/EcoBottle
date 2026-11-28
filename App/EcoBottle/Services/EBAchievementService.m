#import "EBAchievementService.h"
#import "eco_core.h"

static NSString *const kEBAchievementsKey = @"com.ecobottle.achievements.unlocked";
static NSString *const kEBObservedWarnKey = @"com.ecobottle.achievements.observedWarnings";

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
    ];
}

@end
