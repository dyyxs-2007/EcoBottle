#import "EBLabTheme.h"
#import <QuartzCore/QuartzCore.h>

@interface EBInkButtonAnimator : NSObject
+ (void)attachToButton:(UIButton *)button;
@end

@implementation EBInkButtonAnimator

+ (instancetype)shared {
    static EBInkButtonAnimator *inst;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ inst = [[self alloc] init]; });
    return inst;
}

+ (void)attachToButton:(UIButton *)button {
    EBInkButtonAnimator *target = [self shared];
    [button removeTarget:target action:NULL forControlEvents:UIControlEventTouchDown | UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [button addTarget:target action:@selector(onDown:) forControlEvents:UIControlEventTouchDown];
    [button addTarget:target action:@selector(onUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
}

- (void)onDown:(UIButton *)sender {
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:0.09 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
        if (reduceMotion) {
            sender.alpha = 0.78;
        } else {
            sender.transform = CGAffineTransformMakeScale(0.96, 0.96);
        }
    } completion:nil];
}

- (void)onUp:(UIButton *)sender {
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:0.18 delay:0 usingSpringWithDamping:0.80 initialSpringVelocity:0.35
                        options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        sender.transform = CGAffineTransformIdentity;
        sender.alpha = 1.0;
    } completion:nil];
}

@end

@implementation EBLabTheme

+ (UIColor *)paperColor { return [UIColor colorWithRed:0.957 green:0.941 blue:0.910 alpha:1.0]; }    // #F4F0E8 serene warm linen
+ (UIColor *)vellumColor { return [UIColor colorWithRed:0.922 green:0.894 blue:0.843 alpha:1.0]; }   // #EBE4D7
+ (UIColor *)inkPrimary { return [UIColor colorWithRed:0.110 green:0.137 blue:0.118 alpha:1.0]; }    // #1C231E
+ (UIColor *)inkSecondary { return [UIColor colorWithRed:0.341 green:0.314 blue:0.275 alpha:1.0]; }  // #575046
+ (UIColor *)inkMuted { return [UIColor colorWithRed:0.533 green:0.502 blue:0.451 alpha:1.0]; }      // #888073
+ (UIColor *)mossAccent { return [UIColor colorWithRed:0.173 green:0.333 blue:0.227 alpha:1.0]; }    // #2C553A refined botanical pine
+ (UIColor *)amberWarn { return [UIColor colorWithRed:0.725 green:0.451 blue:0.141 alpha:1.0]; }     // #B97324
+ (UIColor *)rustDanger { return [UIColor colorWithRed:0.620 green:0.235 blue:0.200 alpha:1.0]; }    // #9E3C33
+ (UIColor *)hairlineColor { return [UIColor colorWithRed:0.110 green:0.137 blue:0.118 alpha:0.10]; }

+ (UIImage *)paperBackgroundImage {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGSize size = CGSizeMake(240.0, 240.0);
        UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:size];
        cached = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            CGContextRef g = ctx.CGContext;
            [[self paperColor] setFill];
            CGContextFillRect(g, CGRectMake(0, 0, size.width, size.height));

            // Ultra-subtle fine warm linen weave (no distracting dot grid)
            uint32_t rng = 0x51A7BEEFu;
            for (int i = 0; i < 360; ++i) {
                rng = rng * 1664525u + 1013904223u;
                CGFloat x = (rng & 0xFFFF) / 65535.0 * size.width;
                rng = rng * 1664525u + 1013904223u;
                CGFloat y = (rng & 0xFFFF) / 65535.0 * size.height;
                CGFloat alpha = ((i % 2 == 0) ? 0.018 : 0.014);
                UIColor *fleck = (i % 3 == 0)
                    ? [UIColor colorWithRed:0.45 green:0.38 blue:0.26 alpha:alpha]
                    : [UIColor colorWithWhite:1.0 alpha:alpha * 1.4];
                [fleck setFill];
                CGContextFillRect(g, CGRectMake(x, y, 2.0, 0.8));
            }
        }];
    });
    return cached;
}

+ (UIColor *)paperPatternColor {
    return [UIColor colorWithPatternImage:[self paperBackgroundImage]];
}

+ (void)applyPaperBackgroundToView:(UIView *)view {
    view.backgroundColor = [self paperPatternColor];
}

+ (void)configureNavigationBarAppearance:(UINavigationBar *)navBar {
    if (!navBar) { return; }
    UINavigationBarAppearance *app = [[UINavigationBarAppearance alloc] init];
    [app configureWithOpaqueBackground];
    app.backgroundColor = [self paperColor];
    app.shadowColor = [self hairlineColor];
    app.titleTextAttributes = @{
        NSForegroundColorAttributeName: [self inkPrimary],
        NSFontAttributeName: [self serifTitleFontOfSize:17.5],
    };
    navBar.standardAppearance = app;
    navBar.scrollEdgeAppearance = app;
    navBar.compactAppearance = app;
    navBar.tintColor = [self inkPrimary];
}

+ (void)configureTransparentNavigationBarAppearance:(UINavigationBar *)navBar {
    if (!navBar) { return; }
    UINavigationBarAppearance *app = [[UINavigationBarAppearance alloc] init];
    [app configureWithTransparentBackground];
    app.titleTextAttributes = @{
        NSForegroundColorAttributeName: [self inkPrimary],
        NSFontAttributeName: [self serifTitleFontOfSize:17.5],
    };
    navBar.standardAppearance = app;
    navBar.scrollEdgeAppearance = app;
    navBar.compactAppearance = app;
    navBar.tintColor = [self inkPrimary];
}

+ (UIFont *)serifTitleFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HiraMinProN-W6" size:size];
    if (f) { return f; }
    UIFontDescriptor *desc = [[UIFont systemFontOfSize:size weight:UIFontWeightSemibold].fontDescriptor
                              fontDescriptorWithDesign:UIFontDescriptorSystemDesignSerif];
    if (desc) { return [UIFont fontWithDescriptor:desc size:size]; }
    return [UIFont fontWithName:@"PingFangSC-Semibold" size:size] ?: [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
}

+ (UIFont *)handwrittenFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HiraMinProN-W3" size:size];
    if (f) { return f; }
    UIFontDescriptor *desc = [[UIFont systemFontOfSize:size weight:UIFontWeightRegular].fontDescriptor
                              fontDescriptorWithDesign:UIFontDescriptorSystemDesignSerif];
    if (desc) { return [UIFont fontWithDescriptor:desc size:size]; }
    return [self bodyFontOfSize:size];
}

+ (UIFont *)bodyFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"PingFangSC-Regular" size:size];
    return f ?: [UIFont systemFontOfSize:size weight:UIFontWeightRegular];
}

+ (UIFont *)bodyMediumFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"PingFangSC-Medium" size:size];
    return f ?: [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
}

+ (UIFont *)monoMetricFontOfSize:(CGFloat)size weight:(UIFontWeight)weight {
    return [UIFont monospacedDigitSystemFontOfSize:size weight:weight];
}

+ (NSAttributedString *)attributedBodyText:(NSString *)text
                                 fontSize:(CGFloat)size
                                    color:(UIColor *)color
                              lineSpacing:(CGFloat)lineSpacing {
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineSpacing = lineSpacing;
    ps.lineBreakStrategy = NSLineBreakStrategyStandard;
    return [[NSAttributedString alloc] initWithString:(text ?: @"") attributes:@{
        NSFontAttributeName: [self bodyFontOfSize:size],
        NSForegroundColorAttributeName: color ?: [self inkPrimary],
        NSParagraphStyleAttributeName: ps,
    }];
}

+ (void)attachPressFeedbackToButton:(UIButton *)button {
    if (button) {
        [EBInkButtonAnimator attachToButton:button];
    }
}

+ (void)configureCompactSegmentedControl:(UISegmentedControl *)seg {
    if (!seg) { return; }
    seg.backgroundColor = [[self vellumColor] colorWithAlphaComponent:0.92];
    seg.selectedSegmentTintColor = [UIColor colorWithWhite:1.0 alpha:0.96];
    [seg setTitleTextAttributes:@{
        NSFontAttributeName: [self bodyMediumFontOfSize:12.5],
        NSForegroundColorAttributeName: [self inkSecondary],
    } forState:UIControlStateNormal];
    UIFont *selFont = [UIFont fontWithName:@"PingFangSC-Semibold" size:12.5] ?: [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    [seg setTitleTextAttributes:@{
        NSFontAttributeName: selFont,
        NSForegroundColorAttributeName: [self inkPrimary],
    } forState:UIControlStateSelected];
    NSLayoutConstraint *h = [seg.heightAnchor constraintGreaterThanOrEqualToConstant:34.0];
    h.priority = UILayoutPriorityDefaultHigh;
    h.active = YES;
}

+ (void)styleInkButton:(UIButton *)button primary:(BOOL)primary {
    button.layer.cornerRadius = 12.0;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    UIFont *btnFont = [UIFont fontWithName:@"PingFangSC-Semibold" size:(primary ? 15.0 : 14.0)]
                   ?: [UIFont systemFontOfSize:(primary ? 15.0 : 14.0) weight:UIFontWeightSemibold];
    button.titleLabel.font = btnFont;
    button.contentEdgeInsets = UIEdgeInsetsMake(10, 16, 10, 16);
    if (primary) {
        button.backgroundColor = [self mossAccent];
        [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        button.tintColor = [UIColor whiteColor];
        button.layer.borderWidth = 0.0;
        button.layer.shadowColor = [self mossAccent].CGColor;
        button.layer.shadowOpacity = 0.14f;
        button.layer.shadowRadius = 8.0;
        button.layer.shadowOffset = CGSizeMake(0, 3);
    } else {
        button.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.68];
        [button setTitleColor:[self inkPrimary] forState:UIControlStateNormal];
        button.tintColor = [self inkPrimary];
        button.layer.borderWidth = 0.5;
        button.layer.borderColor = [self hairlineColor].CGColor;
        button.layer.shadowOpacity = 0.0f;
    }
    NSLayoutConstraint *minH = [button.heightAnchor constraintGreaterThanOrEqualToConstant:(primary ? 48.0 : 44.0)];
    minH.priority = UILayoutPriorityDefaultHigh;
    minH.active = YES;
    [EBInkButtonAnimator attachToButton:button];
}

+ (UIVisualEffectView *)frostedSheetViewWithCornerRadius:(CGFloat)radius {
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialLight];
    UIVisualEffectView *vev = [[UIVisualEffectView alloc] initWithEffect:blur];
    vev.contentView.backgroundColor = [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:0.80];
    vev.layer.cornerRadius = radius;
    vev.layer.cornerCurve = kCACornerCurveContinuous;
    vev.layer.borderWidth = 0.5;
    vev.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.85].CGColor;
    vev.clipsToBounds = YES;
    return vev;
}

+ (UIButton *)circularIconButtonWithSystemName:(NSString *)symbolName {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:16.0 weight:UIImageSymbolWeightMedium];
    [btn setImage:[UIImage systemImageNamed:symbolName withConfiguration:cfg] forState:UIControlStateNormal];
    btn.tintColor = [self inkPrimary];
    btn.backgroundColor = [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:0.86];
    btn.layer.cornerRadius = 22.0;
    btn.layer.borderWidth = 0.5;
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.85].CGColor;
    [btn.widthAnchor constraintEqualToConstant:44.0].active = YES;
    [btn.heightAnchor constraintEqualToConstant:44.0].active = YES;
    [EBInkButtonAnimator attachToButton:btn];
    return btn;
}

+ (UIView *)statusPillView {
    UIView *pill = [[UIView alloc] init];
    pill.layer.cornerRadius = 11.0;
    pill.layer.cornerCurve = kCACornerCurveContinuous;
    pill.layer.borderWidth = 0.5;

    UIView *dot = [[UIView alloc] init];
    dot.tag = 101;
    dot.layer.cornerRadius = 3.0;
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    [pill addSubview:dot];

    UILabel *lbl = [[UILabel alloc] init];
    lbl.tag = 102;
    lbl.font = [self bodyMediumFontOfSize:11.5];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    [lbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [lbl setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [pill addSubview:lbl];

    [NSLayoutConstraint activateConstraints:@[
        [dot.leadingAnchor constraintEqualToAnchor:pill.leadingAnchor constant:9],
        [dot.centerYAnchor constraintEqualToAnchor:pill.centerYAnchor],
        [dot.widthAnchor constraintEqualToConstant:6],
        [dot.heightAnchor constraintEqualToConstant:6],

        [lbl.leadingAnchor constraintEqualToAnchor:dot.trailingAnchor constant:5],
        [lbl.trailingAnchor constraintEqualToAnchor:pill.trailingAnchor constant:-9],
        [lbl.topAnchor constraintEqualToAnchor:pill.topAnchor constant:4],
        [lbl.bottomAnchor constraintEqualToAnchor:pill.bottomAnchor constant:-4],
    ]];
    return pill;
}

+ (void)updateStatusPill:(UIView *)pill text:(NSString *)text color:(UIColor *)color {
    UIColor *c = color ?: [self mossAccent];
    pill.backgroundColor = [c colorWithAlphaComponent:0.12];
    pill.layer.borderColor = [c colorWithAlphaComponent:0.35].CGColor;
    UIView *dot = [pill viewWithTag:101];
    dot.backgroundColor = c;
    UILabel *lbl = (UILabel *)[pill viewWithTag:102];
    lbl.text = text;
    lbl.textColor = c;
}

+ (void)configurePopoverForController:(UIViewController *)vc
                           sourceView:(UIView *)sourceView
                        barButtonItem:(UIBarButtonItem *)barItem {
    UIPopoverPresentationController *pop = vc.popoverPresentationController;
    if (!pop) { return; }
    if (barItem) {
        pop.barButtonItem = barItem;
    } else if (sourceView) {
        pop.sourceView = sourceView;
        pop.sourceRect = sourceView.bounds;
    }
}

+ (void)animatePageTurnInView:(UIView *)view forward:(BOOL)forward {
    if (!view) { return; }
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    CGFloat offset = reduceMotion ? 0.0 : (forward ? 12.0 : -12.0);
    view.alpha = reduceMotion ? 0.5 : 0.35;
    if (!reduceMotion) {
        view.transform = CGAffineTransformMakeTranslation(offset, 0.0);
    }
    [UIView animateWithDuration:0.22
                          delay:0
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
        view.alpha = 1.0;
        view.transform = CGAffineTransformIdentity;
    } completion:nil];
}

+ (void)animateStampInView:(UIView *)view {
    if (!view) { return; }
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    if (reduceMotion) {
        view.alpha = 0.4;
        [UIView animateWithDuration:0.20 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            view.alpha = 1.0;
        } completion:nil];
        return;
    }
    view.transform = CGAffineTransformMakeScale(1.14, 1.14);
    view.alpha = 0.25;
    [UIView animateWithDuration:0.30 delay:0 usingSpringWithDamping:0.68 initialSpringVelocity:0.5
                        options:UIViewAnimationOptionCurveEaseOut animations:^{
        view.transform = CGAffineTransformIdentity;
        view.alpha = 1.0;
    } completion:nil];
}

@end
