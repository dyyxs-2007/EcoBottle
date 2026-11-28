#import <Foundation/Foundation.h>
#import "EBBottleRecord.h"
#import "EBBottleSnapshot.h"
#import "EBEcoEvent.h"
#import "EBBottleRepositoryProtocol.h"
#import "EBBottleStoreProtocol.h"
#import "EBClockProtocol.h"
#import "EBEventNarrator.h"
#import "EBSpeciesRepository.h"
#import "EBAchievementService.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBPlantRowItem : NSObject
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly) BOOL alive;
@property (nonatomic, readonly) double health;
@property (nonatomic, readonly) double heightCM;
@property (nonatomic, readonly, copy) NSString *statusDetail;
@end

@interface EBBottleDetailViewModel : NSObject
@property (nonatomic, readonly, copy) NSString *bottleID;
@property (nonatomic, readonly, nullable, strong) EBBottleRecord *record;
@property (atomic, readonly, nullable, strong) EBBottleSnapshot *previousSnapshot;
@property (atomic, readonly, nullable, strong) EBBottleSnapshot *currentSnapshot;
@property (atomic, readonly) CFTimeInterval lastSnapshotWallTime;

@property (nonatomic, readonly, copy) NSString *dayHeadline;
@property (nonatomic, readonly, copy) NSString *statusTitle;
@property (nonatomic, readonly, copy) NSString *quickMetricsText;
@property (nonatomic, readonly, copy) NSString *detailedMetricsText;
@property (nonatomic, readonly, copy) NSString *shelfProgressText;
@property (nonatomic, readonly, nullable, copy) NSString *criticalSlowingBannerText;
@property (nonatomic, readonly) BOOL isCollapsed;
@property (nonatomic, readonly) BOOL canMoveToShelf;
@property (nonatomic, readonly) double currentSpeed;

@property (nonatomic, readonly, strong) EBSpeciesRepository *speciesRepository;
@property (nonatomic, readonly, nullable, strong) EBAchievementService *achievementService;
@property (nonatomic, readonly, copy) NSArray<EBPlantRowItem *> *plantRows;
@property (nonatomic, readonly, copy) NSArray<NSString *> *recentTimelineEntries;
@property (nonatomic, copy, nullable) void (^onSnapshotUpdated)(void);

- (instancetype)initWithBottleID:(NSString *)bottleID
                     bottleStore:(id<EBBottleStoreProtocol>)store
                      repository:(id<EBBottleRepositoryProtocol>)repo
                         species:(EBSpeciesRepository *)species
                           clock:(id<EBClockProtocol>)clock
                        narrator:(EBEventNarrator *)narrator;

- (instancetype)initWithBottleID:(NSString *)bottleID
                     bottleStore:(id<EBBottleStoreProtocol>)store
                      repository:(id<EBBottleRepositoryProtocol>)repo
                         species:(EBSpeciesRepository *)species
                           clock:(id<EBClockProtocol>)clock
                        narrator:(EBEventNarrator *)narrator
                    achievements:(nullable EBAchievementService *)achievements NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)reload;
- (void)setSpeedMultiplier:(double)multiplier;
- (BOOL)moveToShelfWithError:(NSError **)error;
- (BOOL)deleteBottleWithError:(NSError **)error;
- (NSArray<EBBottleSnapshot *> *)snapshotsForTimelapse;
@end

NS_ASSUME_NONNULL_END
