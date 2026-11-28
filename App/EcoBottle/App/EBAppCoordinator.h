#import <UIKit/UIKit.h>
#import "EBServiceContainer.h"
#import "EBNavigationCoordinating.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBAppCoordinator : NSObject <EBNavigationCoordinating>
- (instancetype)initWithWindow:(UIWindow *)window container:(EBServiceContainer *)container;
- (void)start;
@end

NS_ASSUME_NONNULL_END
