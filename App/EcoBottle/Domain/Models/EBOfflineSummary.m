#import "EBOfflineSummary.h"

@implementation EBOfflineSummary

- (instancetype)initWithBottleID:(NSString *)bottleID
                        headline:(NSString *)headline
              elapsedWallSeconds:(NSTimeInterval)elapsed
                simulatedMinutes:(double)simulated
                           lines:(NSArray<NSString *> *)lines
                          events:(NSArray<EBEcoEvent *> *)events
                     endSnapshot:(EBBottleSnapshot *)endSnapshot {
    self = [super init];
    if (self) {
        _bottleID = [bottleID copy];
        _headline = [headline copy];
        _elapsedWallSeconds = elapsed;
        _simulatedMinutes = simulated;
        _lines = [lines copy];
        _events = [events copy];
        _endSnapshot = endSnapshot;
    }
    return self;
}

@end
