#import <UIKit/UIKit.h>
#import "EBBottleDetailViewModel.h"
#import "EBNavigationCoordinating.h"
#import "EBAmbientAudioService.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBBottleDetailViewController : UIViewController
- (instancetype)initWithViewModel:(EBBottleDetailViewModel *)viewModel
                      coordinator:(id<EBNavigationCoordinating>)coordinator
                     ambientAudio:(nullable EBAmbientAudioService *)ambientAudio NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
