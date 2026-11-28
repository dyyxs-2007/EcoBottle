#import <UIKit/UIKit.h>
#import "EBJournalViewModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBJournalViewController : UITableViewController
- (instancetype)initWithViewModel:(EBJournalViewModel *)viewModel NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithStyle:(UITableViewStyle)style NS_UNAVAILABLE;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
