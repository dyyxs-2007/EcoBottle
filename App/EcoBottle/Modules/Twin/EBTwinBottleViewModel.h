#import <Foundation/Foundation.h>
#import "EBBottleConfig.h"
#import "EBBottleSnapshot.h"
#import "EBSpeciesRepository.h"
#import "EBAchievementService.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EBTwinTweakMode) {
    EBTwinTweakWaterPlus3 = 0,
    EBTwinTweakWaterPlus15 = 1,
    EBTwinTweakTempPlus3 = 2,
    EBTwinTweakLightPlus25 = 3,
};

@interface EBTwinPoint : NSObject
@property (nonatomic, readonly) double day;
@property (nonatomic, readonly) double controlBiomassG;
@property (nonatomic, readonly) double variantBiomassG;
@property (nonatomic, readonly) double controlO2Pct;
@property (nonatomic, readonly) double variantO2Pct;
@end

@interface EBTwinBottleViewModel : NSObject
@property (nonatomic, readonly, strong) EBBottleConfig *controlConfig;
@property (nonatomic, readonly, strong) EBBottleConfig *variantConfig;
@property (nonatomic, readonly) uint64_t sharedSeed;
@property (nonatomic) EBTwinTweakMode tweakMode;
@property (nonatomic, readonly, nullable, strong) EBBottleSnapshot *controlSnapshot;
@property (nonatomic, readonly, nullable, strong) EBBottleSnapshot *variantSnapshot;
@property (nonatomic, readonly, copy) NSArray<EBTwinPoint *> *history;
@property (nonatomic, readonly) BOOL bifurcationDetected;
@property (nonatomic, readonly) double bifurcationDay;
@property (nonatomic, readonly, copy) NSString *comparisonSummary;
@property (nonatomic, copy, nullable) void (^onUpdated)(void);

- (instancetype)initWithBaseConfig:(EBBottleConfig *)baseConfig
                              seed:(uint64_t)seed
                           species:(EBSpeciesRepository *)species
                      achievements:(nullable EBAchievementService *)achievements NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)resetWithTweakMode:(EBTwinTweakMode)mode;
- (void)advanceBothByDays:(double)days completion:(nullable dispatch_block_t)completion;
@end

NS_ASSUME_NONNULL_END
