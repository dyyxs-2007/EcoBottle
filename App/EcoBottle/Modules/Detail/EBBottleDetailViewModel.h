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
@property (nonatomic, readonly) NSInteger plantIndex;
@property (nonatomic, readonly) NSInteger speciesCode;
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly) BOOL alive;
@property (nonatomic, readonly) double health;
@property (nonatomic, readonly) double heightCM;
@property (nonatomic, readonly) double leafAndStemGC;
@property (nonatomic, readonly) BOOL eligibleForHarvest;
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
@property (nonatomic, readonly) BOOL isOnShelf;
@property (nonatomic, readonly) BOOL canMoveToShelf;
@property (nonatomic, readonly, copy) NSString *cuttingInventorySummary;
@property (nonatomic, readonly) double currentSpeed;
@property (nonatomic, readonly) NSInteger generation;
@property (nonatomic, readonly, nullable, copy) NSString *motherBottleName;
@property (nonatomic, readonly) NSInteger interventionCount;
@property (nonatomic, readonly) BOOL isPureSealed;
@property (nonatomic, readonly, nullable, copy) NSString *newlyUnlockedNotice;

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
- (BOOL)harvestCuttingAtPlantIndex:(NSInteger)plantIndex error:(NSError **)error;
- (BOOL)deleteBottleWithError:(NSError **)error;
- (BOOL)performVentilationWithError:(NSError **)error;
- (BOOL)performMistingWithError:(NSError **)error;
- (BOOL)performInoculateSpringtailsWithError:(NSError **)error;
- (BOOL)performInoculateSnailsWithError:(NSError **)error;
- (BOOL)performInoculatePredatorsWithError:(NSError **)error;
- (BOOL)performPruneDeadPlantsWithError:(NSError **)error;
- (BOOL)relocateLightingToSlot:(NSInteger)slot
                      lightPos:(EBLightPosition)lightPos
                 intensityUmol:(double)umol
                         error:(NSError **)error;
- (NSArray<EBBottleSnapshot *> *)snapshotsForTimelapse;
- (void)readRenderStatePrevious:(EBBottleSnapshot * _Nullable __autoreleasing * _Nullable)outPrev
                        current:(EBBottleSnapshot * _Nullable __autoreleasing * _Nullable)outCurr
                       wallTime:(nullable CFTimeInterval *)outWallTime
                       lightPos:(nullable EBLightPosition *)outLightPos;
@end

NS_ASSUME_NONNULL_END
