#import <Foundation/Foundation.h>
#import "EBBottleRecord.h"
#import "EBBottleSnapshot.h"
#import "EBEcoEvent.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXTERN NSErrorDomain const EBRepositoryErrorDomain;

@protocol EBBottleRepositoryProtocol <NSObject>
- (BOOL)saveBottle:(EBBottleRecord *)record error:(NSError **)error;
- (nullable EBBottleRecord *)fetchBottleWithID:(NSString *)bottleID error:(NSError **)error;
- (nullable NSArray<EBBottleRecord *> *)fetchAllBottles:(NSError **)error;
- (BOOL)deleteBottleWithID:(NSString *)bottleID error:(NSError **)error;

/// World state is the opaque eco_world_serialize blob.
- (BOOL)saveWorldState:(NSData *)state forBottleID:(NSString *)bottleID simMinutes:(double)simMinutes error:(NSError **)error;
- (nullable NSData *)loadWorldStateForBottleID:(NSString *)bottleID error:(NSError **)error;

/// One snapshot row per simulated hour (time-lapse source); replaces an existing row of the same hour.
- (BOOL)appendHourlySnapshot:(EBBottleSnapshot *)snapshot forBottleID:(NSString *)bottleID simHour:(NSInteger)simHour error:(NSError **)error;
- (nullable NSArray<EBBottleSnapshot *> *)fetchHourlySnapshotsForBottleID:(NSString *)bottleID limit:(NSInteger)limit error:(NSError **)error;

- (BOOL)appendEvents:(NSArray<EBEcoEvent *> *)events forBottleID:(NSString *)bottleID error:(NSError **)error;
/// Events ordered by simulation time ascending.
- (nullable NSArray<EBEcoEvent *> *)fetchEventsForBottleID:(NSString *)bottleID limit:(NSInteger)limit error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
