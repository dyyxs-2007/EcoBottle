#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Botanical Studio visual system: serene warm linen tones, frosted glass panels, tabular typography.
@interface EBLabTheme : NSObject

+ (UIColor *)paperColor;
+ (UIColor *)vellumColor;
+ (UIColor *)surfaceBase;
+ (UIColor *)surfaceRaised;
+ (UIColor *)surfaceSunken;
+ (UIColor *)inkPrimary;
+ (UIColor *)inkSecondary;
+ (UIColor *)inkMuted;
+ (UIColor *)mossAccent;
+ (UIColor *)mossButtonFill;
+ (UIColor *)amberWarn;
+ (UIColor *)rustDanger;
+ (UIColor *)hairlineColor;

+ (CGFloat)radiusSmall;
+ (CGFloat)radiusMedium;
+ (CGFloat)radiusLarge;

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
+ (NSAttributedString *)attributedMetricValue:(NSString *)value
                                         unit:(nullable NSString *)unit
                                    valueSize:(CGFloat)valueSize
                                       weight:(UIFontWeight)weight
                                        color:(nullable UIColor *)color;

/// Styles an ink button with >=44pt touch height (46pt primary), continuous squircle corners, and press scale 0.96.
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

/// Bespoke MUJI-herbarium vector illustration icon for each plant (0..13) and animal (0..3) species.
+ (UIImage *)botanicalIconForSpeciesCode:(NSInteger)code
                                isAnimal:(BOOL)isAnimal
                                    size:(CGSize)size
                               tintColor:(nullable UIColor *)tintColor;

/// Minimalist line-art glass vessel silhouette icon for the 6 bottle shapes (0..5).
+ (UIImage *)bottleShapeSilhouetteIcon:(NSInteger)shape
                                  size:(CGSize)size
                             tintColor:(nullable UIColor *)tintColor;

@end

NS_ASSUME_NONNULL_END
