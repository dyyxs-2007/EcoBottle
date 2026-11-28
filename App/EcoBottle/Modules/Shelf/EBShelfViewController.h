#import <UIKit/UIKit.h>
#import "EBShelfViewModel.h"
#import "EBNavigationCoordinating.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBShelfViewController : UITableViewController
- (instancetype)initWithViewModel:(EBShelfViewModel *)viewModel
                      coordinator:(id<EBNavigationCoordinating>)coordinator NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithStyle:(UITableViewStyle)style NS_UNAVAILABLE;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
