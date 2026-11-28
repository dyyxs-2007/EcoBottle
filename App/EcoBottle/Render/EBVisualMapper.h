#import <Foundation/Foundation.h>
#import "EBBottleConfig.h"
#import "EBBottleSnapshot.h"
#import "EBVisualState.h"

NS_ASSUME_NONNULL_BEGIN

/// Maps adjacent simulation snapshots into smooth interpolated visual parameters.
@interface EBVisualMapper : NSObject
- (EBVisualState *)visualStateFromPrevious:(nullable EBBottleSnapshot *)prev
                                   current:(EBBottleSnapshot *)curr
                                     alpha:(double)alpha
                                  lightPos:(EBLightPosition)lightPos
                              wallPhaseSec:(double)wallPhaseSec;
@end

NS_ASSUME_NONNULL_END
