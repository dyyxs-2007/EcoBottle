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
+ (UIColor *)surfaceBase { return [self paperColor]; }                                               // #F4F0E8
+ (UIColor *)surfaceRaised { return [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:1.0]; } // #FCFBF8
+ (UIColor *)surfaceSunken { return [UIColor colorWithRed:0.937 green:0.918 blue:0.878 alpha:1.0]; } // #EFEAE0
+ (UIColor *)inkPrimary { return [UIColor colorWithRed:0.110 green:0.137 blue:0.118 alpha:1.0]; }    // #1C231E
+ (UIColor *)inkSecondary { return [UIColor colorWithRed:0.341 green:0.314 blue:0.275 alpha:1.0]; }  // #575046
+ (UIColor *)inkMuted { return [UIColor colorWithRed:0.533 green:0.502 blue:0.451 alpha:1.0]; }      // #888073
+ (UIColor *)mossAccent { return [UIColor colorWithRed:0.173 green:0.333 blue:0.227 alpha:1.0]; }    // #2C553A refined botanical pine
+ (UIColor *)mossButtonFill { return [UIColor colorWithRed:0.212 green:0.388 blue:0.275 alpha:1.0]; } // #366346 calmer primary button fill
+ (UIColor *)amberWarn { return [UIColor colorWithRed:0.725 green:0.451 blue:0.141 alpha:1.0]; }     // #B97324
+ (UIColor *)rustDanger { return [UIColor colorWithRed:0.620 green:0.235 blue:0.200 alpha:1.0]; }    // #9E3C33
+ (UIColor *)hairlineColor { return [UIColor colorWithRed:0.110 green:0.137 blue:0.118 alpha:0.10]; }

+ (CGFloat)radiusSmall { return 8.0; }
+ (CGFloat)radiusMedium { return 12.0; }
+ (CGFloat)radiusLarge { return 20.0; }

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
    UIFont *f = [UIFont fontWithName:@"STSongti-SC-Bold" size:size];
    if (f) { return f; }
    // Avoid HiraMinProN-W6 which lacks Simplified Chinese glyphs and causes mixed serif/sans lines
    return [UIFont fontWithName:@"PingFangSC-Semibold" size:size] ?: [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
}

+ (UIFont *)handwrittenFontOfSize:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"STSongti-SC-Regular" size:size];
    if (f) { return f; }
    return [self bodyFontOfSize:size];
}

+ (UIFont *)bodyFontOfSize:(CGFloat)size {
    UIFont *base = [UIFont fontWithName:@"PingFangSC-Regular" size:size] ?: [UIFont systemFontOfSize:size weight:UIFontWeightRegular];
    return [[UIFontMetrics defaultMetrics] scaledFontForFont:base maximumPointSize:ceil(size * 1.25)];
}

+ (UIFont *)bodyMediumFontOfSize:(CGFloat)size {
    UIFont *base = [UIFont fontWithName:@"PingFangSC-Medium" size:size] ?: [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    return [[UIFontMetrics defaultMetrics] scaledFontForFont:base maximumPointSize:ceil(size * 1.25)];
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

+ (NSAttributedString *)attributedMetricValue:(NSString *)value
                                         unit:(nullable NSString *)unit
                                    valueSize:(CGFloat)valueSize
                                       weight:(UIFontWeight)weight
                                        color:(nullable UIColor *)color {
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:(value ?: @"") attributes:@{
        NSFontAttributeName: [self monoMetricFontOfSize:valueSize weight:weight],
        NSForegroundColorAttributeName: color ?: [self inkPrimary],
    }];
    if (unit.length > 0) {
        BOOL needsSpace = !([unit hasPrefix:@"%"] || [unit hasPrefix:@"°"]);
        NSString *unitStr = needsSpace ? [NSString stringWithFormat:@" %@", unit] : unit;
        CGFloat unitSz = MAX(9.5, round(valueSize * 0.62));
        NSAttributedString *uAttr = [[NSAttributedString alloc] initWithString:unitStr attributes:@{
            NSFontAttributeName: [self monoMetricFontOfSize:unitSz weight:UIFontWeightRegular],
            NSForegroundColorAttributeName: [self inkMuted],
        }];
        [attr appendAttributedString:uAttr];
    }
    return attr;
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
    button.layer.cornerRadius = [self radiusMedium];
    button.layer.cornerCurve = kCACornerCurveContinuous;
    UIFont *btnFont = [UIFont fontWithName:@"PingFangSC-Semibold" size:(primary ? 15.0 : 14.0)]
                   ?: [UIFont systemFontOfSize:(primary ? 15.0 : 14.0) weight:UIFontWeightSemibold];
    button.titleLabel.font = btnFont;
    button.contentEdgeInsets = UIEdgeInsetsMake(10, 16, 10, 16);
    if (primary) {
        button.backgroundColor = [self mossButtonFill];
        [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        button.tintColor = [UIColor whiteColor];
        button.layer.borderWidth = 0.0;
        button.layer.shadowOpacity = 0.0f;
    } else {
        button.backgroundColor = [[self surfaceRaised] colorWithAlphaComponent:0.78];
        [button setTitleColor:[self inkPrimary] forState:UIControlStateNormal];
        button.tintColor = [self inkPrimary];
        button.layer.borderWidth = 0.5;
        button.layer.borderColor = [self hairlineColor].CGColor;
        button.layer.shadowOpacity = 0.0f;
    }
    NSLayoutConstraint *minH = [button.heightAnchor constraintGreaterThanOrEqualToConstant:(primary ? 46.0 : 44.0)];
    minH.priority = UILayoutPriorityDefaultHigh;
    minH.active = YES;
    [EBInkButtonAnimator attachToButton:button];
}

+ (UIVisualEffectView *)frostedSheetViewWithCornerRadius:(CGFloat)radius {
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialLight];
    UIVisualEffectView *vev = [[UIVisualEffectView alloc] initWithEffect:blur];
    vev.contentView.backgroundColor = [[self surfaceRaised] colorWithAlphaComponent:0.82];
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
    btn.backgroundColor = [[self surfaceRaised] colorWithAlphaComponent:0.88];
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

+ (UIImage *)botanicalIconForSpeciesCode:(NSInteger)code
                                isAnimal:(BOOL)isAnimal
                                    size:(CGSize)size
                               tintColor:(nullable UIColor *)tintColor {
    CGSize sz = CGSizeMake(MAX(12.0, size.width), MAX(12.0, size.height));
    UIColor *ink = tintColor ?: [self mossAccent];
    CGFloat tr = 0.0, tg = 0.0, tb = 0.0, ta = 1.0;
    [ink getRed:&tr green:&tg blue:&tb alpha:&ta];
    BOOL monoSketch = (tintColor != nil) && (fabs(tr - tg) < 0.08 && fabs(tg - tb) < 0.08);

    UIColor *wash = monoSketch ? [ink colorWithAlphaComponent:0.12] : [ink colorWithAlphaComponent:0.20];
    UIColor *deepWash = monoSketch ? [ink colorWithAlphaComponent:0.18] : [ink colorWithAlphaComponent:0.34];
    UIColor *accentRose = monoSketch ? [ink colorWithAlphaComponent:0.22] : [UIColor colorWithRed:0.74 green:0.39 blue:0.38 alpha:0.78];
    UIColor *accentLime = monoSketch ? wash : [UIColor colorWithRed:0.38 green:0.58 blue:0.23 alpha:0.26];
    UIColor *accentGlaucous = monoSketch ? wash : [UIColor colorWithRed:0.33 green:0.53 blue:0.49 alpha:0.24];
    UIColor *accentBlushVein = monoSketch ? [UIColor colorWithWhite:0.96 alpha:0.72] : [UIColor colorWithRed:0.98 green:0.93 blue:0.89 alpha:0.90];
    UIColor *accentAmber = monoSketch ? [ink colorWithAlphaComponent:0.40] : [self amberWarn];
    UIColor *ebonyWire = monoSketch ? ink : [UIColor colorWithRed:0.14 green:0.12 blue:0.11 alpha:1.0];

    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:sz];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef g = ctx.CGContext;
        CGContextScaleCTM(g, sz.width / 100.0, sz.height / 100.0);
        CGContextSetLineCap(g, kCGLineCapRound);
        CGContextSetLineJoin(g, kCGLineJoinRound);
        CGFloat strokeW = MAX(2.0, MIN(4.5, 115.0 / sz.width));

        if (isAnimal) {
            if (code == 1) {
                // 白鼠妇 Dwarf White Isopod: armored dorsal carapace with 7 overlapping tergites, dorsal ridge, 7 leg pairs & antennae
                UIColor *shellFill = monoSketch ? wash : [UIColor colorWithRed:0.94 green:0.92 blue:0.88 alpha:0.92];
                UIColor *shellDark = monoSketch ? [ink colorWithAlphaComponent:0.45] : [UIColor colorWithRed:0.30 green:0.29 blue:0.26 alpha:1.0];

                [shellDark setStroke];
                CGContextSetLineWidth(g, strokeW * 0.68);
                // 7 tiny pairs of pereiopods along carapace flanks
                for (int s = -3; s <= 3; ++s) {
                    CGFloat x = 48.0 + s * 7.8;
                    CGFloat halfH = 22.0 * sqrt(MAX(0.20, 1.0 - (s * 7.8 / 32.0) * (s * 7.8 / 32.0)));
                    CGContextMoveToPoint(g, x, 50.0 - halfH + 1.0);
                    CGContextAddQuadCurveToPoint(g, x - 3.0, 50.0 - halfH - 5.0, x - 6.0, 50.0 - halfH - 8.5);
                    CGContextMoveToPoint(g, x, 50.0 + halfH - 1.0);
                    CGContextAddQuadCurveToPoint(g, x - 3.0, 50.0 + halfH + 5.0, x - 6.0, 50.0 + halfH + 8.5);
                }
                // Twin geniculate (elbowed) antennae at right cephalon
                CGContextMoveToPoint(g, 77, 45);
                CGContextAddLineToPoint(g, 86, 37);
                CGContextAddLineToPoint(g, 92, 26);
                CGContextMoveToPoint(g, 77, 55);
                CGContextAddLineToPoint(g, 86, 63);
                CGContextAddLineToPoint(g, 92, 74);
                CGContextStrokePath(g);

                // Main armored oval carapace
                UIBezierPath *carapace = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(18, 28, 62, 44)];
                [shellFill setFill];
                [carapace fill];
                [shellDark setStroke];
                carapace.lineWidth = strokeW;
                [carapace stroke];

                // Pearlescent dorsal ridge highlight
                [[UIColor colorWithWhite:1.0 alpha:(monoSketch ? 0.35 : 0.75)] setStroke];
                CGContextSetLineWidth(g, strokeW * 0.9);
                CGContextMoveToPoint(g, 28, 50);
                CGContextAddLineToPoint(g, 68, 50);
                CGContextStrokePath(g);

                // 7 curved tergite plate sutures + tiny dark ocelli dots
                [shellDark setStroke];
                CGContextSetLineWidth(g, strokeW * 0.58);
                for (int s = -2; s <= 3; ++s) {
                    CGFloat x = 47.0 + s * 7.8;
                    CGFloat halfH = 20.5 * sqrt(MAX(0.18, 1.0 - (s * 7.8 / 31.0) * (s * 7.8 / 31.0)));
                    CGContextMoveToPoint(g, x, 50.0 - halfH + 1.5);
                    CGContextAddQuadCurveToPoint(g, x + 3.2, 50.0, x, 50.0 + halfH - 1.5);
                }
                CGContextStrokePath(g);
                [shellDark setFill];
                CGContextFillEllipseInRect(g, CGRectMake(71.5, 42.5, 2.8, 2.8));
                CGContextFillEllipseInRect(g, CGRectMake(71.5, 54.5, 2.8, 2.8));
            } else {
                // 跳虫 Tropical Springtail: dynamic leaping side-profile posture with furcula spring & dotted leap arc
                UIColor *bodyFill = monoSketch ? wash : [UIColor colorWithRed:0.95 green:0.94 blue:0.90 alpha:0.92];
                UIColor *bodyInk = monoSketch ? [ink colorWithAlphaComponent:0.55] : [UIColor colorWithRed:0.26 green:0.30 blue:0.27 alpha:1.0];

                // Subtle dotted leap trajectory arc
                CGContextSaveGState(g);
                CGFloat dash[] = {3.0, 5.0};
                CGContextSetLineDash(g, 0, dash, 2);
                [[bodyInk colorWithAlphaComponent:0.35] setStroke];
                CGContextSetLineWidth(g, strokeW * 0.55);
                CGContextMoveToPoint(g, 14, 82);
                CGContextAddQuadCurveToPoint(g, 42, 72, 60, 62);
                CGContextStrokePath(g);
                CGContextRestoreGState(g);

                // Segmented body angled slightly upward in mid-leap
                CGContextSaveGState(g);
                CGContextTranslateCTM(g, 52, 48);
                CGContextRotateCTM(g, -0.22);

                // Deployed furcula spring fork from rear abdomen
                [bodyInk setStroke];
                CGContextSetLineWidth(g, strokeW * 0.72);
                CGContextMoveToPoint(g, -22, 6);
                CGContextAddQuadCurveToPoint(g, -34, 16, -42, 22);
                CGContextMoveToPoint(g, -22, 6);
                CGContextAddQuadCurveToPoint(g, -36, 12, -41, 14);
                // 3 pairs of delicate legs
                for (int l = 0; l < 3; ++l) {
                    CGFloat lx = -2.0 + l * 8.0;
                    CGContextMoveToPoint(g, lx, 8.0);
                    CGContextAddLineToPoint(g, lx - 4.0, 22.0);
                }
                // 4-segmented curved antennae
                CGContextMoveToPoint(g, 24, -2);
                CGContextAddQuadCurveToPoint(g, 34, -14, 38, -24);
                CGContextMoveToPoint(g, 24, 3);
                CGContextAddQuadCurveToPoint(g, 35, -3, 41, -8);
                CGContextStrokePath(g);

                UIBezierPath *abdomen = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(-26, -9, 34, 19)];
                UIBezierPath *thorax = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(3, -8, 15, 16)];
                UIBezierPath *head = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(14, -7, 13, 14)];
                [bodyFill setFill];
                [abdomen fill]; [thorax fill]; [head fill];
                [bodyInk setStroke];
                abdomen.lineWidth = strokeW * 0.92;
                thorax.lineWidth = strokeW * 0.92;
                head.lineWidth = strokeW * 0.92;
                [abdomen stroke]; [thorax stroke]; [head stroke];
                CGContextRestoreGState(g);
            }
            if (code == 2) {
                // 琥珀蜗牛 Amber Snail: clear spiral shell + creeping foot + twin delicate eyestalks
                CGContextClearRect(g, CGRectMake(0, 0, 100, 100));
                UIColor *shellFill = monoSketch ? wash : [UIColor colorWithRed:0.84 green:0.56 blue:0.24 alpha:0.82];
                UIColor *footFill = monoSketch ? wash : [UIColor colorWithRed:0.88 green:0.82 blue:0.68 alpha:0.90];
                UIColor *darkInk = monoSketch ? ink : [UIColor colorWithRed:0.30 green:0.22 blue:0.12 alpha:1.0];

                UIBezierPath *foot = [UIBezierPath bezierPath];
                [foot moveToPoint:CGPointMake(16, 74)];
                [foot addQuadCurveToPoint:CGPointMake(84, 70) controlPoint:CGPointMake(52, 62)];
                [foot addQuadCurveToPoint:CGPointMake(76, 80) controlPoint:CGPointMake(88, 76)];
                [foot addQuadCurveToPoint:CGPointMake(16, 74) controlPoint:CGPointMake(46, 80)];
                [foot closePath];
                [footFill setFill];
                [foot fill];
                [darkInk setStroke];
                foot.lineWidth = strokeW * 0.85;
                [foot stroke];

                // Twin eyestalks
                CGContextMoveToPoint(g, 76, 66); CGContextAddLineToPoint(g, 84, 52);
                CGContextMoveToPoint(g, 80, 67); CGContextAddLineToPoint(g, 90, 56);
                CGContextStrokePath(g);

                // Coiled shell
                UIBezierPath *shell = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(24, 24, 46, 44)];
                [shellFill setFill]; [shell fill];
                shell.lineWidth = strokeW * 0.95; [shell stroke];
                UIBezierPath *spiral = [UIBezierPath bezierPath];
                [spiral moveToPoint:CGPointMake(47, 46)];
                [spiral addCurveToPoint:CGPointMake(58, 38) controlPoint1:CGPointMake(49, 40) controlPoint2:CGPointMake(56, 36)];
                [spiral addCurveToPoint:CGPointMake(34, 48) controlPoint1:CGPointMake(62, 54) controlPoint2:CGPointMake(36, 60)];
                spiral.lineWidth = strokeW * 0.72; [spiral stroke];
            } else if (code == 3) {
                // 热带拟蝎 Pseudoscorpion: flat pear-shaped abdomen + cephalothorax + twin curved front chela pincers
                CGContextClearRect(g, CGRectMake(0, 0, 100, 100));
                UIColor *bodyFill = monoSketch ? wash : [UIColor colorWithRed:0.55 green:0.25 blue:0.14 alpha:0.86];
                UIColor *bodyInk = monoSketch ? ink : [UIColor colorWithRed:0.26 green:0.11 blue:0.06 alpha:1.0];
                [bodyInk setStroke];
                CGContextSetLineWidth(g, strokeW * 0.85);
                // 4 leg pairs
                for (int s = 0; s < 4; ++s) {
                    CGFloat y = 48.0 + s * 8.0;
                    CGContextMoveToPoint(g, 40, y); CGContextAddLineToPoint(g, 26, y + 6);
                    CGContextMoveToPoint(g, 60, y); CGContextAddLineToPoint(g, 74, y + 6);
                }
                CGContextStrokePath(g);

                UIBezierPath *abd = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(34, 48, 32, 38)];
                [bodyFill setFill]; [abd fill];
                abd.lineWidth = strokeW * 0.95; [abd stroke];
                UIBezierPath *ceph = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(40, 34, 20, 18)];
                [bodyFill setFill]; [ceph fill];
                ceph.lineWidth = strokeW * 0.90; [ceph stroke];

                // Twin curved pedipalp pincers
                CGContextSetLineWidth(g, strokeW * 0.92);
                CGContextMoveToPoint(g, 42, 36);
                CGContextAddQuadCurveToPoint(g, 24, 26, 34, 14);
                CGContextMoveToPoint(g, 58, 36);
                CGContextAddQuadCurveToPoint(g, 76, 26, 66, 14);
                CGContextStrokePath(g);
                UIBezierPath *cL = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(28, 10, 10, 14)];
                UIBezierPath *cR = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(62, 10, 10, 14)];
                [bodyFill setFill]; [cL fill]; [cR fill];
                cL.lineWidth = strokeW * 0.78; cR.lineWidth = strokeW * 0.78;
                [cL stroke]; [cR stroke];
            }
            return;
        }

        [ink setStroke];
        [wash setFill];
        switch (code) {
            case 0: {
                // 网纹草 Fittonia: 3-leaf low mounding rosette with signature reticulated ivory-blush nerve veins
                CGFloat rots[3] = {-0.72f, 0.72f, 0.0f};
                CGFloat scales[3] = {0.72f, 0.72f, 0.96f};
                CGPoint pivots[3] = {{42, 66}, {58, 66}, {50, 74}};
                for (int k = 0; k < 3; ++k) {
                    CGContextSaveGState(g);
                    CGContextTranslateCTM(g, pivots[k].x, pivots[k].y);
                    CGContextRotateCTM(g, rots[k]);
                    CGContextScaleCTM(g, scales[k], scales[k]);
                    UIBezierPath *leaf = [UIBezierPath bezierPath];
                    [leaf moveToPoint:CGPointMake(0, 0)];
                    [leaf addQuadCurveToPoint:CGPointMake(0, -60) controlPoint:CGPointMake(-34, -30)];
                    [leaf addQuadCurveToPoint:CGPointMake(0, 0) controlPoint:CGPointMake(34, -30)];
                    [leaf closePath];
                    [(k == 2 ? deepWash : wash) setFill];
                    [leaf fill];
                    [ink setStroke];
                    leaf.lineWidth = strokeW * 0.90;
                    [leaf stroke];

                    // Ivory-blush spiderweb midrib & lateral veins
                    [accentBlushVein setStroke];
                    CGContextSetLineWidth(g, strokeW * 0.56);
                    CGContextMoveToPoint(g, 0, -2);
                    CGContextAddLineToPoint(g, 0, -54);
                    for (int v = 0; v < 4; ++v) {
                        CGFloat y = -14.0 - v * 10.5;
                        CGFloat w = 17.5 - fabs(v - 1.3) * 4.2;
                        CGContextMoveToPoint(g, 0, y);
                        CGContextAddQuadCurveToPoint(g, -w * 0.55, y - 2.5, -w, y - 8.5);
                        CGContextMoveToPoint(g, 0, y);
                        CGContextAddQuadCurveToPoint(g, w * 0.55, y - 2.5, w, y - 8.5);
                    }
                    CGContextStrokePath(g);
                    CGContextRestoreGState(g);
                }
                break;
            }
            case 1: {
                // 冷水花 Pilea: twin-stem serrated elliptic leaves with signature frosted metallic-silver quilted blotches
                CGFloat rots[2] = {-0.38f, 0.34f};
                CGFloat sc[2] = {0.82f, 0.96f};
                CGPoint pv[2] = {{42, 78}, {54, 82}};
                for (int k = 0; k < 2; ++k) {
                    CGContextSaveGState(g);
                    CGContextTranslateCTM(g, pv[k].x, pv[k].y);
                    CGContextRotateCTM(g, rots[k]);
                    CGContextScaleCTM(g, sc[k], sc[k]);
                    UIBezierPath *leaf = [UIBezierPath bezierPath];
                    [leaf moveToPoint:CGPointMake(0, 0)];
                    [leaf addQuadCurveToPoint:CGPointMake(0, -64) controlPoint:CGPointMake(-27, -32)];
                    [leaf addQuadCurveToPoint:CGPointMake(0, 0) controlPoint:CGPointMake(27, -32)];
                    [leaf closePath];
                    [(k == 1 ? deepWash : wash) setFill];
                    [leaf fill];

                    // Frosted metallic silver quilted patches
                    [[UIColor colorWithRed:0.93 green:0.96 blue:0.94 alpha:(monoSketch ? 0.55 : 0.84)] setFill];
                    for (int r = 0; r < 3; ++r) {
                        CGFloat py = -46.0 + r * 12.0;
                        CGFloat pw = 6.8 + (r == 1 ? 1.8 : 0.0);
                        CGContextFillEllipseInRect(g, CGRectMake(-12.5, py, pw, 8.2));
                        CGContextFillEllipseInRect(g, CGRectMake(12.5 - pw, py, pw, 8.2));
                    }

                    [ink setStroke];
                    leaf.lineWidth = strokeW * 0.90;
                    [leaf stroke];
                    CGContextSetLineWidth(g, strokeW * 0.55);
                    CGContextMoveToPoint(g, 0, 8);
                    CGContextAddLineToPoint(g, 0, -59);
                    CGContextStrokePath(g);
                    CGContextRestoreGState(g);
                }
                break;
            }
            case 2: {
                // 卷柏 Spikemoss: asymmetric arching lime feathery spray + curled fiddlehead shoot at base
                [ink setStroke];
                CGContextSetLineWidth(g, strokeW * 0.85);
                CGContextMoveToPoint(g, 38, 90);
                CGContextAddQuadCurveToPoint(g, 46, 48, 66, 14);
                CGContextStrokePath(g);

                // Curled juvenile fiddlehead crozier shoot at bottom left
                UIBezierPath *crozier = [UIBezierPath bezierPath];
                [crozier moveToPoint:CGPointMake(38, 86)];
                [crozier addQuadCurveToPoint:CGPointMake(22, 68) controlPoint:CGPointMake(22, 82)];
                [crozier addArcWithCenter:CGPointMake(25.5, 68) radius:3.5 startAngle:M_PI endAngle:M_PI * 2.3 clockwise:YES];
                crozier.lineWidth = strokeW * 0.78;
                [crozier stroke];

                [accentLime setFill];
                for (int i = 0; i < 7; ++i) {
                    CGFloat t = (CGFloat)i / 6.0;
                    CGFloat omt = 1.0 - t;
                    CGFloat sx = omt * omt * 38 + 2 * omt * t * 46 + t * t * 66;
                    CGFloat sy = omt * omt * 86 + 2 * omt * t * 48 + t * t * 14;
                    CGFloat len = (24.0 - t * 11.0);
                    for (int side = -1; side <= 1; side += 2) {
                        UIBezierPath *fr = [UIBezierPath bezierPath];
                        [fr moveToPoint:CGPointMake(sx, sy)];
                        [fr addQuadCurveToPoint:CGPointMake(sx + side * len, sy - 11)
                                   controlPoint:CGPointMake(sx + side * len * 0.55, sy - 11.5)];
                        [fr addQuadCurveToPoint:CGPointMake(sx, sy)
                                   controlPoint:CGPointMake(sx + side * len * 0.45, sy - 1.5)];
                        [fr fill];
                        fr.lineWidth = strokeW * 0.62;
                        [fr stroke];
                    }
                }
                break;
            }
            case 3: {
                // 铁线蕨 Maidenhair Fern: jet-black hair-thin forked wire stems + 7 scalloped fan pinnae
                [ebonyWire setStroke];
                CGContextSetLineWidth(g, strokeW * 0.72);
                CGContextMoveToPoint(g, 50, 92);
                CGContextAddQuadCurveToPoint(g, 48, 66, 30, 44);
                CGContextMoveToPoint(g, 48, 68);
                CGContextAddQuadCurveToPoint(g, 60, 56, 72, 44);
                CGContextMoveToPoint(g, 48, 62);
                CGContextAddQuadCurveToPoint(g, 40, 46, 36, 29);
                CGContextMoveToPoint(g, 49, 58);
                CGContextAddQuadCurveToPoint(g, 56, 44, 62, 28);
                CGContextMoveToPoint(g, 48, 56);
                CGContextAddLineToPoint(g, 50, 20);
                CGContextStrokePath(g);

                CGPoint tips[7] = {{21, 48}, {32, 34}, {43, 24}, {52, 18}, {63, 26}, {74, 38}, {78, 52}};
                CGFloat radii[7] = {10.5, 11.0, 11.5, 12.0, 11.0, 10.5, 9.5};
                [wash setFill];
                [ink setStroke];
                for (int i = 0; i < 7; ++i) {
                    UIBezierPath *fan = [UIBezierPath bezierPath];
                    [fan moveToPoint:CGPointMake(tips[i].x, tips[i].y + 8)];
                    [fan addArcWithCenter:CGPointMake(tips[i].x, tips[i].y + 8) radius:radii[i]
                               startAngle:-M_PI * 0.88 endAngle:-M_PI * 0.12 clockwise:YES];
                    [fan closePath];
                    [fan fill];
                    fan.lineWidth = strokeW * 0.68;
                    [fan stroke];
                }
                break;
            }
            case 4: {
                // 袖珍椰子 Parlor Palm: ringed bamboo cane + twin gracefully arching pinnate fountain fronds
                [ink setStroke];
                // Ringed slender stem at bottom
                CGContextSetLineWidth(g, strokeW * 1.15);
                CGContextMoveToPoint(g, 44, 92);
                CGContextAddLineToPoint(g, 46, 68);
                CGContextStrokePath(g);

                CGPoint endPts[2] = {{20, 24}, {82, 20}};
                CGPoint ctrlPts[2] = {{34, 38}, {56, 36}};
                for (int f = 0; f < 2; ++f) {
                    CGContextSetLineWidth(g, strokeW * 0.78);
                    CGContextMoveToPoint(g, 46, 68);
                    CGContextAddQuadCurveToPoint(g, ctrlPts[f].x, ctrlPts[f].y, endPts[f].x, endPts[f].y);
                    CGContextStrokePath(g);

                    int count = 6;
                    for (int i = 0; i < count; ++i) {
                        CGFloat t = 0.22 + ((CGFloat)i / (count - 1)) * 0.74;
                        CGFloat omt = 1.0 - t;
                        CGFloat sx = omt * omt * 46 + 2 * omt * t * ctrlPts[f].x + t * t * endPts[f].x;
                        CGFloat sy = omt * omt * 68 + 2 * omt * t * ctrlPts[f].y + t * t * endPts[f].y;
                        CGFloat len = 18.5 - t * 6.0;
                        CGFloat dir = (f == 0) ? -1.0 : 1.0;
                        for (int side = -1; side <= 1; side += 2) {
                            UIBezierPath *leaflet = [UIBezierPath bezierPath];
                            [leaflet moveToPoint:CGPointMake(sx, sy)];
                            CGPoint tip = CGPointMake(sx + dir * 4.0 + side * len * 0.78, sy - len * 0.62);
                            [leaflet addQuadCurveToPoint:tip controlPoint:CGPointMake(sx + side * len * 0.45, sy - len * 0.48)];
                            [leaflet addQuadCurveToPoint:CGPointMake(sx, sy) controlPoint:CGPointMake(sx + side * len * 0.22, sy - len * 0.14)];
                            [leaflet fill];
                            leaflet.lineWidth = strokeW * 0.56;
                            [leaflet stroke];
                        }
                    }
                }
                break;
            }
            case 5: {
                // 薜荔 Creeping Fig: S-curving woody aerial vine with clinging rootlets + 4 staggered leathery heart leaves
                [ink setStroke];
                CGContextSetLineWidth(g, strokeW * 0.85);
                CGContextMoveToPoint(g, 16, 82);
                CGContextAddCurveToPoint(g, 34, 66, 62, 46, 84, 20);
                CGContextStrokePath(g);

                // Tiny aerial rootlet tendrils along vine
                CGContextSetLineWidth(g, strokeW * 0.48);
                CGPoint roots[3] = {{26, 73}, {44, 59}, {66, 40}};
                for (int r = 0; r < 3; ++r) {
                    CGContextMoveToPoint(g, roots[r].x, roots[r].y);
                    CGContextAddLineToPoint(g, roots[r].x + 5, roots[r].y + 7);
                    CGContextMoveToPoint(g, roots[r].x + 2, roots[r].y - 1);
                    CGContextAddLineToPoint(g, roots[r].x + 8, roots[r].y + 4);
                }
                CGContextStrokePath(g);

                CGPoint pts[4] = {{24, 56}, {49, 64}, {55, 32}, {78, 34}};
                CGFloat rot[4] = {-0.75f, 0.90f, -0.45f, 0.75f};
                CGFloat sc[4] = {0.85f, 0.92f, 0.88f, 0.78f};
                for (int i = 0; i < 4; ++i) {
                    CGContextSaveGState(g);
                    CGContextTranslateCTM(g, pts[i].x, pts[i].y);
                    CGContextRotateCTM(g, rot[i]);
                    CGContextScaleCTM(g, sc[i], sc[i]);
                    UIBezierPath *hl = [UIBezierPath bezierPath];
                    [hl moveToPoint:CGPointMake(0, 11)];
                    [hl addQuadCurveToPoint:CGPointMake(0, -14) controlPoint:CGPointMake(-15, -2)];
                    [hl addQuadCurveToPoint:CGPointMake(0, 11) controlPoint:CGPointMake(15, -2)];
                    [hl closePath];
                    [deepWash setFill];
                    [hl fill];
                    hl.lineWidth = strokeW * 0.72;
                    [hl stroke];
                    CGContextRestoreGState(g);
                }
                break;
            }
            case 6: {
                // 白发藓 Pincushion Moss: twin plump tufted moss domes with frosted silver-white crown & radial sprigs
                // Small back dome
                UIBezierPath *smallDome = [UIBezierPath bezierPath];
                [smallDome moveToPoint:CGPointMake(48, 76)];
                [smallDome addQuadCurveToPoint:CGPointMake(88, 76) controlPoint:CGPointMake(68, 42)];
                [smallDome closePath];
                [wash setFill];
                [smallDome fill];
                smallDome.lineWidth = strokeW * 0.85;
                [smallDome stroke];

                // Main large pincushion dome
                UIBezierPath *dome = [UIBezierPath bezierPath];
                [dome moveToPoint:CGPointMake(12, 78)];
                [dome addQuadCurveToPoint:CGPointMake(70, 78) controlPoint:CGPointMake(41, 28)];
                [dome closePath];
                [deepWash setFill];
                [dome fill];
                // Frosted silver-white upper tuft band
                [[UIColor colorWithRed:0.93 green:0.96 blue:0.94 alpha:(monoSketch ? 0.45 : 0.78)] setFill];
                UIBezierPath *frost = [UIBezierPath bezierPath];
                [frost moveToPoint:CGPointMake(22, 62)];
                [frost addQuadCurveToPoint:CGPointMake(60, 62) controlPoint:CGPointMake(41, 34)];
                [frost closePath];
                [frost fill];
                [ink setStroke];
                dome.lineWidth = strokeW * 0.92;
                [dome stroke];

                CGContextSetLineWidth(g, strokeW * 0.62);
                for (int i = -3; i <= 3; ++i) {
                    CGFloat bx = 41.0 + i * 6.5;
                    CGFloat by = 52.0 + fabs(i) * 3.5;
                    CGContextMoveToPoint(g, bx, by);
                    CGContextAddLineToPoint(g, bx + i * 2.8, by - 19.0 + fabs(i) * 2.0);
                }
                CGContextStrokePath(g);
                break;
            }
            case 7: {
                // 大灰藓 Sheet Moss: layered undulating feathery carpet + 2 nodding amber sporophyte capsules (孢蒴)
                UIBezierPath *mat = [UIBezierPath bezierPath];
                [mat moveToPoint:CGPointMake(12, 76)];
                [mat addCurveToPoint:CGPointMake(88, 76) controlPoint1:CGPointMake(32, 52) controlPoint2:CGPointMake(68, 56)];
                [mat closePath];
                [deepWash setFill];
                [mat fill];
                mat.lineWidth = strokeW * 0.92;
                [mat stroke];

                // Feathery horizontal shoot tips
                CGContextSetLineWidth(g, strokeW * 0.64);
                for (int i = 0; i < 6; ++i) {
                    CGFloat x = 22.0 + i * 11.0;
                    CGContextMoveToPoint(g, x, 64);
                    CGContextAddQuadCurveToPoint(g, x + 5, 51, x + 10, 47);
                }
                CGContextStrokePath(g);

                // Two slender setae + nodding spore capsules
                [accentAmber setStroke];
                [accentAmber setFill];
                CGContextSetLineWidth(g, strokeW * 0.60);
                CGPoint capBase[2] = {{36, 58}, {64, 60}};
                CGPoint capTop[2] = {{39, 25}, {68, 30}};
                for (int c = 0; c < 2; ++c) {
                    CGContextMoveToPoint(g, capBase[c].x, capBase[c].y);
                    CGContextAddQuadCurveToPoint(g, capBase[c].x - 3, 38, capTop[c].x, capTop[c].y);
                    CGContextStrokePath(g);
                    CGContextFillEllipseInRect(g, CGRectMake(capTop[c].x - 1.5, capTop[c].y - 2.0, 6.5, 4.2));
                }
                break;
            }
            case 8: {
                // 多肉拟石莲 Echeveria: 3-ring geometric rosette in glaucous teal + signature rose-blushed petal tips
                int counts[3] = {8, 6, 5};
                CGFloat radii[3] = {36.0, 24.0, 14.0};
                CGFloat widths[3] = {13.0, 10.5, 7.5};
                for (int ring = 0; ring < 3; ++ring) {
                    int count = counts[ring];
                    CGFloat rad = radii[ring];
                    CGFloat pw = widths[ring];
                    CGFloat phase = (ring % 2 == 0) ? 0.0 : (M_PI / count);
                    for (int p = 0; p < count; ++p) {
                        CGFloat a = phase + (2.0 * M_PI * p) / count;
                        CGContextSaveGState(g);
                        CGContextTranslateCTM(g, 50, 50);
                        CGContextRotateCTM(g, a);
                        UIBezierPath *pet = [UIBezierPath bezierPath];
                        [pet moveToPoint:CGPointMake(0, 0)];
                        [pet addQuadCurveToPoint:CGPointMake(0, -rad) controlPoint:CGPointMake(-pw, -rad * 0.68)];
                        [pet addQuadCurveToPoint:CGPointMake(0, 0) controlPoint:CGPointMake(pw, -rad * 0.68)];
                        [pet closePath];
                        [(ring == 2 ? wash : accentGlaucous) setFill];
                        [pet fill];
                        pet.lineWidth = strokeW * 0.62;
                        [ink setStroke];
                        [pet stroke];
                        // Subtle rose tip blush mucro dot
                        [accentRose setFill];
                        CGContextFillEllipseInRect(g, CGRectMake(-2.0, -rad - 1.0, 4.0, 4.0));
                        CGContextRestoreGState(g);
                    }
                }
                break;
            }
            case 10: {
                // 宝石兰 Macodes petola: dark emerald-obsidian ovate blade + copper-gold lightning reticulate veins
                UIBezierPath *blade = [UIBezierPath bezierPath];
                [blade moveToPoint:CGPointMake(50, 86)];
                [blade addQuadCurveToPoint:CGPointMake(50, 16) controlPoint:CGPointMake(16, 52)];
                [blade addQuadCurveToPoint:CGPointMake(50, 86) controlPoint:CGPointMake(84, 52)];
                [blade closePath];
                [(monoSketch ? deepWash : [UIColor colorWithRed:0.09 green:0.18 blue:0.12 alpha:0.90]) setFill];
                [blade fill];
                [ink setStroke];
                blade.lineWidth = strokeW * 0.9;
                [blade stroke];

                [accentAmber setStroke];
                CGContextSetLineWidth(g, strokeW * 0.72);
                CGContextMoveToPoint(g, 50, 82); CGContextAddLineToPoint(g, 50, 22);
                CGContextMoveToPoint(g, 50, 68); CGContextAddQuadCurveToPoint(g, 34, 58, 30, 44);
                CGContextMoveToPoint(g, 50, 68); CGContextAddQuadCurveToPoint(g, 66, 58, 70, 44);
                CGContextMoveToPoint(g, 50, 48); CGContextAddQuadCurveToPoint(g, 38, 40, 36, 30);
                CGContextMoveToPoint(g, 50, 48); CGContextAddQuadCurveToPoint(g, 62, 40, 64, 30);
                CGContextStrokePath(g);
                break;
            }
            case 11: {
                // 西瓜皮椒草 Watermelon Peperomia: orbicular peltate shield + radiating silver ribs
                [ink setStroke];
                CGContextSetLineWidth(g, strokeW * 0.85);
                CGContextMoveToPoint(g, 50, 90); CGContextAddLineToPoint(g, 50, 56);
                CGContextStrokePath(g);
                UIBezierPath *shield = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(20, 16, 60, 58)];
                [deepWash setFill]; [shield fill];
                shield.lineWidth = strokeW * 0.92; [shield stroke];
                [accentBlushVein setStroke];
                CGContextSetLineWidth(g, strokeW * 0.72);
                for (int r = -2; r <= 2; ++r) {
                    CGContextMoveToPoint(g, 50, 54);
                    CGContextAddQuadCurveToPoint(g, 50 + r * 9.0, 36, 50 + r * 12.0, 22 + abs(r) * 4.0);
                }
                CGContextStrokePath(g);
                break;
            }
            case 12: {
                // 积水小凤梨 Fireball Bromeliad: funnel rosette with crimson-flushed strap tips
                CGFloat angles[5] = {-0.75, -0.35, 0.0, 0.35, 0.75};
                for (int i = 0; i < 5; ++i) {
                    CGContextSaveGState(g);
                    CGContextTranslateCTM(g, 50, 84);
                    CGContextRotateCTM(g, angles[i]);
                    UIBezierPath *strap = [UIBezierPath bezierPath];
                    [strap moveToPoint:CGPointMake(-5, 0)];
                    [strap addQuadCurveToPoint:CGPointMake(0, -64) controlPoint:CGPointMake(-9, -38)];
                    [strap addQuadCurveToPoint:CGPointMake(5, 0) controlPoint:CGPointMake(9, -38)];
                    [strap closePath];
                    [(abs(i - 2) <= 1 ? accentRose : accentLime) setFill];
                    [strap fill];
                    [ink setStroke];
                    strap.lineWidth = strokeW * 0.78;
                    [strap stroke];
                    CGContextRestoreGState(g);
                }
                break;
            }
            case 13: {
                // 迷你菖蒲 Dwarf Sweet Flag: slim upright arched sword-grass fan
                [ink setStroke];
                for (int i = -3; i <= 3; ++i) {
                    CGFloat dx = i * 9.0;
                    CGFloat h = 68.0 - abs(i) * 8.0;
                    UIBezierPath *blade = [UIBezierPath bezierPath];
                    [blade moveToPoint:CGPointMake(50 + i * 2.5, 88)];
                    [blade addQuadCurveToPoint:CGPointMake(50 + dx * 1.15, 88 - h) controlPoint:CGPointMake(50 + dx * 0.45, 88 - h * 0.55)];
                    blade.lineWidth = strokeW * 0.92;
                    [blade stroke];
                }
                break;
            }
            default: {
                // 罗勒 Sweet Basil (9): upright herb stem + 2 crossed decussate spoon leaf tiers + apical bud spike
                [ink setStroke];
                CGContextSetLineWidth(g, strokeW * 0.88);
                CGContextMoveToPoint(g, 50, 90);
                CGContextAddLineToPoint(g, 50, 18);
                CGContextStrokePath(g);

                CGFloat tierY[2] = {68.0, 46.0};
                CGFloat tierLen[2] = {30.0, 22.0};
                for (int t = 0; t < 2; ++t) {
                    for (int side = -1; side <= 1; side += 2) {
                        CGContextSaveGState(g);
                        CGContextTranslateCTM(g, 50, tierY[t]);
                        CGContextRotateCTM(g, side * (t == 0 ? 0.82 : 0.64));
                        UIBezierPath *bl = [UIBezierPath bezierPath];
                        [bl moveToPoint:CGPointMake(0, 0)];
                        [bl addQuadCurveToPoint:CGPointMake(0, -tierLen[t]) controlPoint:CGPointMake(-15, -tierLen[t] * 0.52)];
                        [bl addQuadCurveToPoint:CGPointMake(0, 0) controlPoint:CGPointMake(15, -tierLen[t] * 0.52)];
                        [bl closePath];
                        [(t == 1 ? deepWash : wash) setFill];
                        [bl fill];
                        bl.lineWidth = strokeW * 0.78;
                        [bl stroke];
                        CGContextRestoreGState(g);
                    }
                }
                UIBezierPath *topBud = [UIBezierPath bezierPath];
                [topBud moveToPoint:CGPointMake(50, 34)];
                [topBud addQuadCurveToPoint:CGPointMake(50, 12) controlPoint:CGPointMake(40, 22)];
                [topBud addQuadCurveToPoint:CGPointMake(50, 34) controlPoint:CGPointMake(60, 22)];
                [topBud closePath];
                [deepWash setFill];
                [topBud fill];
                topBud.lineWidth = strokeW * 0.74;
                [topBud stroke];
                break;
            }
        }
    }];
}

+ (UIImage *)bottleShapeSilhouetteIcon:(NSInteger)shape
                                  size:(CGSize)size
                             tintColor:(nullable UIColor *)tintColor {
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.opaque = NO;
    fmt.scale = [UIScreen mainScreen].scale;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt];
    UIColor *ink = tintColor ?: [self inkPrimary];
    UIColor *glassWash = [ink colorWithAlphaComponent:0.10];
    UIColor *corkWash = [ink colorWithAlphaComponent:0.24];

    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef g = ctx.CGContext;
        CGContextScaleCTM(g, size.width / 100.0, size.height / 100.0);
        CGContextSetLineCap(g, kCGLineCapRound);
        CGContextSetLineJoin(g, kCGLineJoinRound);
        CGFloat sw = 4.2;

        UIBezierPath *body = [UIBezierPath bezierPath];
        UIBezierPath *cap = [UIBezierPath bezierPath];
        UIBezierPath *detail = [UIBezierPath bezierPath];

        switch (shape) {
            case 0: { // 球形瓶: spherical glass body + narrow neck + tapered cork
                [body moveToPoint:CGPointMake(39, 24)];
                [body addLineToPoint:CGPointMake(39, 34)];
                [body addCurveToPoint:CGPointMake(20, 62) controlPoint1:CGPointMake(26, 39) controlPoint2:CGPointMake(20, 49)];
                [body addCurveToPoint:CGPointMake(50, 88) controlPoint1:CGPointMake(20, 78) controlPoint2:CGPointMake(33, 88)];
                [body addCurveToPoint:CGPointMake(80, 62) controlPoint1:CGPointMake(67, 88) controlPoint2:CGPointMake(80, 78)];
                [body addCurveToPoint:CGPointMake(61, 34) controlPoint1:CGPointMake(80, 49) controlPoint2:CGPointMake(74, 39)];
                [body addLineToPoint:CGPointMake(61, 24)];
                [body closePath];

                [cap moveToPoint:CGPointMake(40, 12)];
                [cap addLineToPoint:CGPointMake(60, 12)];
                [cap addLineToPoint:CGPointMake(57, 24)];
                [cap addLineToPoint:CGPointMake(43, 24)];
                [cap closePath];

                [detail moveToPoint:CGPointMake(31, 52)];
                [detail addQuadCurveToPoint:CGPointMake(34, 70) controlPoint:CGPointMake(28, 61)];
                break;
            }
            case 1: { // 广口卡扣罐: wide cylindrical jar + glass dome lid + side bail wire
                [body moveToPoint:CGPointMake(28, 28)];
                [body addQuadCurveToPoint:CGPointMake(23, 38) controlPoint:CGPointMake(23, 32)];
                [body addLineToPoint:CGPointMake(23, 79)];
                [body addQuadCurveToPoint:CGPointMake(32, 88) controlPoint:CGPointMake(23, 88)];
                [body addLineToPoint:CGPointMake(68, 88)];
                [body addQuadCurveToPoint:CGPointMake(77, 79) controlPoint:CGPointMake(77, 88)];
                [body addLineToPoint:CGPointMake(77, 38)];
                [body addQuadCurveToPoint:CGPointMake(72, 28) controlPoint:CGPointMake(77, 32)];
                [body closePath];

                // Glass domed lid
                [cap moveToPoint:CGPointMake(28, 26)];
                [cap addQuadCurveToPoint:CGPointMake(72, 26) controlPoint:CGPointMake(50, 14)];
                [cap closePath];

                // Bail wire clasp arching over top + side hinges
                [detail moveToPoint:CGPointMake(23, 34)];
                [detail addLineToPoint:CGPointMake(18, 34)];
                [detail addLineToPoint:CGPointMake(18, 23)];
                [detail addQuadCurveToPoint:CGPointMake(82, 23) controlPoint:CGPointMake(50, 6)];
                [detail addLineToPoint:CGPointMake(82, 34)];
                [detail addLineToPoint:CGPointMake(77, 34)];
                break;
            }
            case 2: { // 水滴窄口瓶: slender neck + smooth teardrop belly + ring cork
                [body moveToPoint:CGPointMake(43, 22)];
                [body addLineToPoint:CGPointMake(43, 35)];
                [body addCurveToPoint:CGPointMake(22, 69) controlPoint1:CGPointMake(39, 47) controlPoint2:CGPointMake(22, 54)];
                [body addCurveToPoint:CGPointMake(50, 88) controlPoint1:CGPointMake(22, 82) controlPoint2:CGPointMake(34, 88)];
                [body addCurveToPoint:CGPointMake(78, 69) controlPoint1:CGPointMake(66, 88) controlPoint2:CGPointMake(78, 82)];
                [body addCurveToPoint:CGPointMake(57, 35) controlPoint1:CGPointMake(78, 54) controlPoint2:CGPointMake(61, 47)];
                [body addLineToPoint:CGPointMake(57, 22)];
                [body closePath];

                [cap moveToPoint:CGPointMake(42, 13)];
                [cap addLineToPoint:CGPointMake(58, 13)];
                [cap addLineToPoint:CGPointMake(56, 22)];
                [cap addLineToPoint:CGPointMake(44, 22)];
                [cap closePath];

                [detail moveToPoint:CGPointMake(33, 60)];
                [detail addQuadCurveToPoint:CGPointMake(36, 75) controlPoint:CGPointMake(30, 68)];
                break;
            }
            case 3: { // 药房钟罩瓶: bell apothecary body + arched cloche + spherical finial knob
                [body moveToPoint:CGPointMake(24, 88)];
                [body addLineToPoint:CGPointMake(24, 52)];
                [body addCurveToPoint:CGPointMake(50, 22) controlPoint1:CGPointMake(24, 33) controlPoint2:CGPointMake(35, 22)];
                [body addCurveToPoint:CGPointMake(76, 52) controlPoint1:CGPointMake(65, 22) controlPoint2:CGPointMake(76, 33)];
                [body addLineToPoint:CGPointMake(76, 88)];
                [body closePath];

                [cap appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(44, 10, 12, 12)]];

                // Base wooden pedestal rim line
                [detail moveToPoint:CGPointMake(19, 88)];
                [detail addLineToPoint:CGPointMake(81, 88)];
                [detail moveToPoint:CGPointMake(33, 46)];
                [detail addQuadCurveToPoint:CGPointMake(33, 68) controlPoint:CGPointMake(31, 57)];
                break;
            }
            case 4: { // 锥形烧瓶: Erlenmeyer conical flask + narrow neck + tapered cork
                [body moveToPoint:CGPointMake(42, 22)];
                [body addLineToPoint:CGPointMake(42, 38)];
                [body addLineToPoint:CGPointMake(20, 80)];
                [body addQuadCurveToPoint:CGPointMake(28, 88) controlPoint:CGPointMake(18, 88)];
                [body addLineToPoint:CGPointMake(72, 88)];
                [body addQuadCurveToPoint:CGPointMake(80, 80) controlPoint:CGPointMake(82, 88)];
                [body addLineToPoint:CGPointMake(58, 38)];
                [body addLineToPoint:CGPointMake(58, 22)];
                [body closePath];

                [cap moveToPoint:CGPointMake(41, 12)];
                [cap addLineToPoint:CGPointMake(59, 12)];
                [cap addLineToPoint:CGPointMake(57, 22)];
                [cap addLineToPoint:CGPointMake(43, 22)];
                [cap closePath];

                // Lip flare + graduation mark
                [detail moveToPoint:CGPointMake(39, 22)];
                [detail addLineToPoint:CGPointMake(61, 22)];
                [detail moveToPoint:CGPointMake(55, 62)];
                [detail addLineToPoint:CGPointMake(62, 62)];
                [detail moveToPoint:CGPointMake(58, 72)];
                [detail addLineToPoint:CGPointMake(66, 72)];
                break;
            }
            default: { // 5 六棱几何瓶: faceted hexagonal prism terrarium + brass ribs + flat hex cap
                [body moveToPoint:CGPointMake(34, 24)];
                [body addLineToPoint:CGPointMake(20, 46)];
                [body addLineToPoint:CGPointMake(24, 82)];
                [body addLineToPoint:CGPointMake(50, 89)];
                [body addLineToPoint:CGPointMake(76, 82)];
                [body addLineToPoint:CGPointMake(80, 46)];
                [body addLineToPoint:CGPointMake(66, 24)];
                [body closePath];

                [cap moveToPoint:CGPointMake(37, 15)];
                [cap addLineToPoint:CGPointMake(63, 15)];
                [cap addLineToPoint:CGPointMake(66, 24)];
                [cap addLineToPoint:CGPointMake(34, 24)];
                [cap closePath];

                // Facet vertical ribs
                [detail moveToPoint:CGPointMake(39, 24)];
                [detail addLineToPoint:CGPointMake(36, 48)];
                [detail addLineToPoint:CGPointMake(38, 86)];
                [detail moveToPoint:CGPointMake(61, 24)];
                [detail addLineToPoint:CGPointMake(64, 48)];
                [detail addLineToPoint:CGPointMake(62, 86)];
                break;
            }
        }

        [glassWash setFill];
        [body fill];
        [corkWash setFill];
        [cap fill];

        [ink setStroke];
        body.lineWidth = sw;
        [body stroke];
        cap.lineWidth = sw * 0.85;
        [cap stroke];
        detail.lineWidth = sw * 0.62;
        [[ink colorWithAlphaComponent:0.65] setStroke];
        [detail stroke];
    }];
}

@end
