#import <Foundation/Foundation.h>
#import "EBBottleRecord.h"
#import "EBBottleConfig.h"
#import "EBSimulationEngineProtocol.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXTERN NSNotificationName const EBBottleStoreDidChangeNotification;
FOUNDATION_EXTERN double const kEBShelfMilestoneSimDays;

@protocol EBBottleStoreProtocol <NSObject>
- (void)bootstrapIfNeeded;

- (NSArray<EBBottleRecord *> *)allBottles;
- (NSArray<EBBottleRecord *> *)deskBottles;
- (NSArray<EBBottleRecord *> *)shelfBottles;

- (nullable EBBottleRecord *)recordForBottleID:(NSString *)bottleID;
- (nullable id<EBSimulationEngineProtocol>)engineForBottleID:(NSString *)bottleID;

/// Returns assigned desk slot (0...4) for a desk bottle.
- (NSInteger)deskSlotForBottleID:(NSString *)bottleID;
- (nullable EBBottleRecord *)bottleAtDeskSlot:(NSInteger)slot;

- (nullable EBBottleRecord *)createBottleWithName:(NSString *)name
                                           config:(EBBottleConfig *)config
                                             seed:(uint64_t)seed
                                         deskSlot:(NSInteger)deskSlot
                                            error:(NSError **)error;

- (BOOL)moveBottleToShelf:(NSString *)bottleID error:(NSError **)error;
- (BOOL)deleteBottleWithID:(NSString *)bottleID error:(NSError **)error;

/// Harvests a cutting/spore sample from an eligible bottle & plant, returning YES on success.
- (BOOL)harvestCuttingFromBottleID:(NSString *)bottleID
                        plantIndex:(NSInteger)plantIndex
                             error:(NSError **)error;

- (NSSet<NSNumber *> *)unlockedSpeciesCodes;
/// Map of @(speciesCode) -> @(available cutting count).
- (NSDictionary<NSNumber *, NSNumber *> *)cuttingInventory;
- (BOOL)consumeCuttingForSpeciesCode:(NSInteger)speciesCode;
@end

NS_ASSUME_NONNULL_END
