#import <Foundation/Foundation.h>
#import "EBBottleSnapshot.h"
#import "EBEcoEvent.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EBAchievementID) {
    EBAchievementProphet = 0,         // 先知: 崩盘前打开过预警详情并最终崩溃
    EBAchievementLatimer = 1,         // Latimer 致敬: 存活超过 60 模拟天
    EBAchievementBiosphere2 = 2,      // 生物圈 2 号: 土壤好氧呼吸引发低氧
    EBAchievementFateBifurcation = 3, // 命运分岔: 孪生瓶 1% 微调出现分化
    EBAchievementFoodWeb = 4,         // 三级食物网: 植物+蜗牛+拟蝎协同存活满 15 天
    EBAchievementResilientRecovery = 5, // 化险为夷: 从临界/腐败高压恢复至稳态
    EBAchievementGlasshouseCollector = 6, // 花房收藏家: 培育珍稀物种或高多样性健康生态瓶
};

@interface EBAchievementInfo : NSObject
@property (nonatomic, readonly) EBAchievementID achievementID;
@property (nonatomic, readonly, copy) NSString *title;
@property (nonatomic, readonly, copy) NSString *subtitle;
@property (nonatomic, readonly) BOOL unlocked;
@end

@interface EBAchievementService : NSObject
- (instancetype)initWithUserDefaults:(NSUserDefaults *)defaults NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)recordEarlyWarningObservedForBottleID:(NSString *)bottleID;
- (void)evaluateSnapshot:(EBBottleSnapshot *)snapshot events:(NSArray<EBEcoEvent *> *)events bottleID:(NSString *)bottleID;
- (BOOL)unlockAchievement:(EBAchievementID)achievementID;
- (BOOL)isUnlocked:(EBAchievementID)achievementID;
- (NSArray<EBAchievementInfo *> *)allAchievements;
@end

NS_ASSUME_NONNULL_END
