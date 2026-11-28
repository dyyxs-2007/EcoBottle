#import <Foundation/Foundation.h>
#import "EBBottleConfig.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EBBottleLocation) { EBBottleLocationDesk = 0, EBBottleLocationShelf = 1 };

/// Immutable bottle metadata persisted in the `bottles` table.
@interface EBBottleRecord : NSObject
@property (nonatomic, readonly, copy) NSString *bottleID;
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly) EBBottleLocation location;
/// Simulation speed multiplier (Desk default 24 = 1 real hour per sim day, Hardcore / Shelf 1).
@property (nonatomic, readonly) double timeScale;
@property (nonatomic, readonly) uint64_t seed;
@property (nonatomic, readonly) NSInteger paramVersion;
@property (nonatomic, readonly) NSTimeInterval createdAt;
@property (nonatomic, readonly) NSTimeInterval lastWallTimestamp;
@property (nonatomic, readonly) double lastSimMinutes;
@property (nonatomic, readonly, strong) EBBottleConfig *config;

- (instancetype)initWithBottleID:(NSString *)bottleID
                            name:(NSString *)name
                        location:(EBBottleLocation)location
                       timeScale:(double)timeScale
                            seed:(uint64_t)seed
                    paramVersion:(NSInteger)paramVersion
                       createdAt:(NSTimeInterval)createdAt
               lastWallTimestamp:(NSTimeInterval)lastWallTimestamp
                  lastSimMinutes:(double)lastSimMinutes
                          config:(EBBottleConfig *)config;

- (EBBottleRecord *)recordWithLastWallTimestamp:(NSTimeInterval)wall lastSimMinutes:(double)sim;
- (EBBottleRecord *)recordWithLocation:(EBBottleLocation)location timeScale:(double)timeScale;
@end

NS_ASSUME_NONNULL_END
