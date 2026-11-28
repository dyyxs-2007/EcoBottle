#import <UIKit/UIKit.h>
#import "EBBottleSnapshot.h"

NS_ASSUME_NONNULL_BEGIN

/// Lightweight CoreGraphics live multi-series chart for the P2 debug dashboard.
@interface EBDebugChartView : UIView
- (void)appendSnapshot:(EBBottleSnapshot *)snapshot;
- (void)reset;
@end

NS_ASSUME_NONNULL_END
