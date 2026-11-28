#import <UIKit/UIKit.h>
#import "EBCreationViewModel.h"
#import "EBNavigationCoordinating.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBCreationViewController : UIViewController
- (instancetype)initWithViewModel:(EBCreationViewModel *)viewModel
                      coordinator:(id<EBNavigationCoordinating>)coordinator NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
