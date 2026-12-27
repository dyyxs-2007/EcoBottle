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

/// Non-interactive translucent warm-linen gradient scrim placed over full-bleed 3D scenes
/// behind the transparent navigation bar so dark-ink status bar, title, and nav icons stay crisp.
+ (UIView *)topNavigationScrimView;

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

#pragma mark - Unified Botanical Dialog System

typedef NS_ENUM(NSInteger, EBLabDialogStyle) {
    EBLabDialogStyleAlert = 0,
    EBLabDialogStyleSheet = 1,
};

typedef NS_ENUM(NSInteger, EBLabDialogTone) {
    EBLabDialogToneNeutral = 0,
    EBLabDialogToneSuccess = 1,
    EBLabDialogToneWarning = 2,
    EBLabDialogToneDanger = 3,
};

typedef NS_ENUM(NSInteger, EBLabDialogActionStyle) {
    EBLabDialogActionStyleDefault = 0,
    EBLabDialogActionStylePrimary = 1,
    EBLabDialogActionStyleDestructive = 2,
    EBLabDialogActionStyleCancel = 3,
};

@interface EBLabDialogAction : NSObject
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, nullable, readonly) NSString *subtitle;
@property (nonatomic, copy, nullable, readonly) NSString *symbolName;
@property (nonatomic, assign, readonly) EBLabDialogActionStyle style;
@property (nonatomic, copy, nullable, readonly) void (^handler)(EBLabDialogAction *action);

+ (instancetype)actionWithTitle:(NSString *)title
                          style:(EBLabDialogActionStyle)style
                        handler:(nullable void (^)(EBLabDialogAction *action))handler;

+ (instancetype)actionWithTitle:(NSString *)title
                       subtitle:(nullable NSString *)subtitle
                     symbolName:(nullable NSString *)symbolName
                          style:(EBLabDialogActionStyle)style
                        handler:(nullable void (^)(EBLabDialogAction *action))handler;
@end

/// Unified decoupled botanical-studio modal dialog & action sheet replacing all UIAlertController instances.
/// Shares EcoBottle's linen/ink/moss/serif/hairline visual language with Lab Contracts and Specimen Shelf.
@interface EBLabDialogController : UIViewController

@property (nonatomic, copy, nullable) NSString *dialogTitle;
@property (nonatomic, copy, nullable) NSString *message;
@property (nonatomic, copy, nullable) NSString *symbolName;
@property (nonatomic, assign) EBLabDialogTone tone;
@property (nonatomic, assign, readonly) EBLabDialogStyle preferredStyle;
@property (nonatomic, strong, nullable) UIView *customContentView;
@property (nonatomic, assign) BOOL showsLoadingIndicator;
@property (nonatomic, assign) BOOL dismissesOnBackdropTap;
@property (nonatomic, readonly, copy) NSArray<UITextField *> *textFields;
@property (nonatomic, readonly, copy) NSArray<EBLabDialogAction *> *actions;

+ (instancetype)dialogWithTitle:(nullable NSString *)title
                        message:(nullable NSString *)message
                 preferredStyle:(EBLabDialogStyle)style;

+ (instancetype)dialogWithTitle:(nullable NSString *)title
                        message:(nullable NSString *)message
                           tone:(EBLabDialogTone)tone
                     symbolName:(nullable NSString *)symbolName
                 preferredStyle:(EBLabDialogStyle)style;

+ (instancetype)loadingDialogWithTitle:(NSString *)title
                               message:(nullable NSString *)message;

- (void)addAction:(EBLabDialogAction *)action;
- (void)addTextFieldWithConfigurationHandler:(nullable void (^)(UITextField *textField))configurationHandler;

- (void)presentFromViewController:(UIViewController *)presenter animated:(BOOL)animated;
- (void)dismissDialogAnimated:(BOOL)animated completion:(nullable dispatch_block_t)completion;

@end

NS_ASSUME_NONNULL_END
