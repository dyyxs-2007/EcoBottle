#import <Foundation/Foundation.h>
#import "EBClockProtocol.h"
#import "EBBottleRepositoryProtocol.h"
#import "EBEventNarrator.h"

NS_ASSUME_NONNULL_BEGIN

/// Drives foreground simulation via CADisplayLink (throttled to <=10 Hz sim updates)
/// and performs background timestamp persistence + foreground offline catch-up.
@interface EBClockService : NSObject <EBClockProtocol>
- (instancetype)initWithRepository:(id<EBBottleRepositoryProtocol>)repository
                          narrator:(EBEventNarrator *)narrator NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
