#import "EBBottleRecord.h"

@implementation EBBottleRecord

- (instancetype)initWithBottleID:(NSString *)bottleID
                            name:(NSString *)name
                        location:(EBBottleLocation)location
                       timeScale:(double)timeScale
                            seed:(uint64_t)seed
                    paramVersion:(NSInteger)paramVersion
                       createdAt:(NSTimeInterval)createdAt
               lastWallTimestamp:(NSTimeInterval)lastWallTimestamp
                  lastSimMinutes:(double)lastSimMinutes
                          config:(EBBottleConfig *)config {
    self = [super init];
    if (self) {
        _bottleID = [bottleID copy];
        _name = [name copy];
        _location = location;
        _timeScale = timeScale;
        _seed = seed;
        _paramVersion = paramVersion;
        _createdAt = createdAt;
        _lastWallTimestamp = lastWallTimestamp;
        _lastSimMinutes = lastSimMinutes;
        _config = config;
    }
    return self;
}

- (EBBottleRecord *)recordWithLastWallTimestamp:(NSTimeInterval)wall lastSimMinutes:(double)sim {
    return [[EBBottleRecord alloc] initWithBottleID:_bottleID name:_name location:_location timeScale:_timeScale
                                               seed:_seed paramVersion:_paramVersion createdAt:_createdAt
                                  lastWallTimestamp:wall lastSimMinutes:sim config:_config];
}

- (EBBottleRecord *)recordWithLocation:(EBBottleLocation)location timeScale:(double)timeScale {
    return [[EBBottleRecord alloc] initWithBottleID:_bottleID name:_name location:location timeScale:timeScale
                                               seed:_seed paramVersion:_paramVersion createdAt:_createdAt
                                  lastWallTimestamp:_lastWallTimestamp lastSimMinutes:_lastSimMinutes
                                             config:_config];
}

@end
