#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Botanical Studio visual system: serene warm linen tones, frosted glass panels, tabular typography.
@interface EBLabTheme : NSObject

+ (UIColor *)paperColor;
+ (UIColor *)vellumColor;
+ (UIColor *)inkPrimary;
+ (UIColor *)inkSecondary;
+ (UIColor *)inkMuted;
+ (UIColor *)mossAccent;
+ (UIColor *)amberWarn;
+ (UIColor *)rustDanger;
+ (UIColor *)hairlineColor;

+ (UIImage *)paperBackgroundImage;
+ (UIColor *)paperPatternColor;
+ (void)applyPaperBackgroundToView:(UIView *)view;
+ (void)configureNavigationBarAppearance:(nullable UINavigationBar *)navBar;
+ (void)configureTransparentNavigationBarAppearance:(nullable UINavigationBar *)navBar;

+ (UIFont *)serifTitleFontOfSize:(CGFloat)size;
+ (UIFont *)handwrittenFontOfSize:(CGFloat)size;
+ (UIFont *)bodyFontOfSize:(CGFloat)size;
+ (UIFont *)bodyMediumFontOfSize:(CGFloat)size;
+ (UIFont *)monoMetricFontOfSize:(CGFloat)size weight:(UIFontWeight)weight;
+ (NSAttributedString *)attributedBodyText:(NSString *)text
                                 fontSize:(CGFloat)size
                                    color:(UIColor *)color
                              lineSpacing:(CGFloat)lineSpacing;

/// Styles an ink button with >=44pt touch height (48pt primary), continuous squircle corners, and press scale 0.96.
+ (void)styleInkButton:(UIButton *)button primary:(BOOL)primary;
+ (void)attachPressFeedbackToButton:(UIButton *)button;
+ (void)configureCompactSegmentedControl:(UISegmentedControl *)seg;
+ (UIVisualEffectView *)frostedSheetViewWithCornerRadius:(CGFloat)radius;
+ (UIButton *)circularIconButtonWithSystemName:(NSString *)symbolName;

+ (UIView *)statusPillView;
+ (void)updateStatusPill:(UIView *)pill text:(NSString *)text color:(UIColor *)color;
+ (void)configurePopoverForController:(UIViewController *)vc
                           sourceView:(nullable UIView *)sourceView
                        barButtonItem:(nullable UIBarButtonItem *)barItem;

+ (void)animatePageTurnInView:(UIView *)view forward:(BOOL)forward;
+ (void)animateStampInView:(UIView *)view;

@end

NS_ASSUME_NONNULL_END
