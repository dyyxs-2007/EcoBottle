#import <Foundation/Foundation.h>
#import "EBBottleConfig.h"
#import "EBBottleSnapshot.h"
#import "EBBottleRecord.h"
#import "EBBottleStoreProtocol.h"
#import "EBSpeciesRepository.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBShelfPlantOption : NSObject
@property (nonatomic, readonly) NSInteger plantIndex;
@property (nonatomic, readonly) NSInteger speciesCode;
@property (nonatomic, readonly, copy) NSString *plantName;
@property (nonatomic, readonly) BOOL eligibleForHarvest;
@property (nonatomic, readonly, copy) NSString *biomassSummary;
@end

@interface EBShelfBottleItem : NSObject
@property (nonatomic, readonly, copy) NSString *bottleID;
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly) double survivalDays;
@property (nonatomic, readonly) double timeScale;
@property (nonatomic, readonly) NSInteger generation;
@property (nonatomic, readonly) BOOL isPureSealed;
@property (nonatomic, readonly) double volumeL;
@property (nonatomic, readonly) EBBottleStatus status;
@property (nonatomic, readonly, strong) EBBottleConfig *config;
@property (nonatomic, readonly, nullable, strong) EBBottleSnapshot *snapshot;
@property (nonatomic, readonly, copy) NSArray<NSNumber *> *uniqueSpeciesCodes;
@property (nonatomic, readonly, copy) NSArray<EBShelfPlantOption *> *plantOptions;
@end

@interface EBShelfViewModel : NSObject
@property (nonatomic, readonly, copy) NSArray<EBShelfBottleItem *> *items;
@property (nonatomic, readonly, copy) NSString *cuttingInventorySummary;
@property (nonatomic, copy, nullable) void (^onUpdate)(void);

- (instancetype)initWithBottleStore:(id<EBBottleStoreProtocol>)store
                  speciesRepository:(EBSpeciesRepository *)species NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)reload;
- (BOOL)harvestCuttingFromBottleID:(NSString *)bottleID plantIndex:(NSInteger)plantIndex error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
