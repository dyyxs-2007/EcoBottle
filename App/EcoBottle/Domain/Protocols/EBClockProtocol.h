#import <Foundation/Foundation.h>
#import "EBBottleRecord.h"
#import "EBOfflineSummary.h"
#import "EBSimulationEngineProtocol.h"

NS_ASSUME_NONNULL_BEGIN

/// Posted on the main queue after a foreground catch-up; userInfo[@"summaries"] is NSArray<EBOfflineSummary *>.
FOUNDATION_EXTERN NSNotificationName const EBClockDidFinishCatchUpNotification;

@protocol EBClockProtocol <NSObject>
/// Time scale is taken from record.timeScale (Desk 24x, Hardcore/Shelf 1x, Debug 1x...10000x).
- (void)registerRecord:(EBBottleRecord *)record engine:(id<EBSimulationEngineProtocol>)engine;
- (void)unregisterBottleID:(NSString *)bottleID;
- (void)setTimeScale:(double)timeScale forBottleID:(NSString *)bottleID;
- (double)timeScaleForBottleID:(NSString *)bottleID;

/// Foreground CADisplayLink driver.
- (void)start;
- (void)pause;
/// Advance every registered bottle by `dt` wall seconds * its time scale (also used by the display link).
- (void)tickWithWallDelta:(NSTimeInterval)dt completion:(nullable dispatch_block_t)completion;

/// Lifecycle: persist state + wall timestamp on background, catch up on foreground.
- (void)handleDidEnterBackground;
- (void)handleWillEnterForeground;
/// Offline catch-up for `seconds` of wall time (uses 30 min steps up to 7 sim days, 60 min beyond).
- (void)catchUpWithWallSeconds:(NSTimeInterval)seconds
                      progress:(nullable void (^)(NSString *bottleID, double fraction))progress
                    completion:(void (^)(NSArray<EBOfflineSummary *> *summaries))completion;
@end

NS_ASSUME_NONNULL_END
