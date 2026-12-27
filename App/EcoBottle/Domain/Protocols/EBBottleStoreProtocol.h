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
- (BOOL)isPlantSpeciesUnlocked:(NSInteger)speciesCode;
- (BOOL)isAnimalSpeciesUnlocked:(NSInteger)animalCode;
- (NSString *)unlockRequirementForSpeciesCode:(NSInteger)code isAnimal:(BOOL)isAnimal;
/// Evaluates ecological & milestone progression, returning display names of any newly unlocked species.
- (NSArray<NSString *> *)evaluateProgressionWithSnapshot:(nullable EBBottleSnapshot *)snapshot
                                               bottleID:(nullable NSString *)bottleID;
- (NSArray<NSDictionary *> *)labContractsSummary;
- (void)recordAutopsyCompleted;
- (void)recordTwinExperimentCompleted;

/// Map of @(speciesCode) -> @(available cutting count).
- (NSDictionary<NSNumber *, NSNumber *> *)cuttingInventory;
- (BOOL)consumeCuttingForSpeciesCode:(NSInteger)speciesCode;
- (nullable NSDictionary *)cuttingMetadataForSpeciesCode:(NSInteger)speciesCode;

- (NSInteger)generationForBottleID:(NSString *)bottleID;
- (nullable NSString *)motherBottleNameForBottleID:(NSString *)bottleID;
- (void)setLineageGeneration:(NSInteger)generation
                  motherName:(nullable NSString *)motherName
                 forBottleID:(NSString *)bottleID;

- (NSInteger)interventionCountForBottleID:(NSString *)bottleID;
- (void)recordInterventionForBottleID:(NSString *)bottleID;

/// Relocates bottle to another desk lighting zone (updates engine + record without breaking Pure Sealed).
- (BOOL)relocateBottle:(NSString *)bottleID
            toDeskSlot:(NSInteger)slot
              lightPos:(EBLightPosition)lightPos
     lightIntensityUmol:(double)umol
                 error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
