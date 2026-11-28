#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Translucent vellum margin note ("手账提示") with top tape strip and handwritten title.
@interface EBLabStickyNoteView : UIView
- (void)setTitle:(NSString *)title body:(NSString *)body accentColor:(nullable UIColor *)accentColor animated:(BOOL)animated;
@end

NS_ASSUME_NONNULL_END
