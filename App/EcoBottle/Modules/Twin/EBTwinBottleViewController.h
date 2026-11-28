#import <UIKit/UIKit.h>
#import "EBTwinBottleViewModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBTwinBottleViewController : UIViewController
- (instancetype)initWithViewModel:(EBTwinBottleViewModel *)viewModel NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
