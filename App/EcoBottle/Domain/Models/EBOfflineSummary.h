#import <Foundation/Foundation.h>
#import "EBBottleSnapshot.h"
#import "EBEcoEvent.h"

NS_ASSUME_NONNULL_BEGIN

/// Result of an offline catch-up: the "你不在的时候……" card for one bottle.
@interface EBOfflineSummary : NSObject
@property (nonatomic, readonly, copy) NSString *bottleID;
@property (nonatomic, readonly, copy) NSString *headline;
@property (nonatomic, readonly) NSTimeInterval elapsedWallSeconds;
@property (nonatomic, readonly) double simulatedMinutes;
@property (nonatomic, readonly, copy) NSArray<NSString *> *lines;
@property (nonatomic, readonly, copy) NSArray<EBEcoEvent *> *events;
@property (nonatomic, readonly, strong, nullable) EBBottleSnapshot *endSnapshot;
- (instancetype)initWithBottleID:(NSString *)bottleID
                        headline:(NSString *)headline
              elapsedWallSeconds:(NSTimeInterval)elapsed
                simulatedMinutes:(double)simulated
                           lines:(NSArray<NSString *> *)lines
                          events:(NSArray<EBEcoEvent *> *)events
                     endSnapshot:(nullable EBBottleSnapshot *)endSnapshot;
@end

NS_ASSUME_NONNULL_END
