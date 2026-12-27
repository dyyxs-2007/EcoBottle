#import "EBTwinBottleViewController.h"
#import "EBLabTheme.h"
#import "EBBottleSceneBuilder.h"
#import "EBVisualMapper.h"
#import <SceneKit/SceneKit.h>
#import <QuartzCore/QuartzCore.h>

@interface EBTwinDivergenceChartView : UIView
@property (nonatomic, copy) NSArray<EBTwinPoint *> *points;
@end

@implementation EBTwinDivergenceChartView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.96];
        self.layer.cornerRadius = [EBLabTheme radiusLarge];
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    }
    return self;
}

- (void)setPoints:(NSArray<EBTwinPoint *> *)points {
    _points = [points copy];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) { return; }

    // Top legend strip with colored dots
    CGFloat legendY = 12.0;
    CGFloat x = 14.0;
    [[EBLabTheme mossAccent] setFill];
    CGContextFillEllipseInRect(ctx, CGRectMake(x, legendY + 4.0, 6.0, 6.0));
    x += 10.0;
    NSDictionary *legendAttrs = @{
        NSFontAttributeName: [EBLabTheme bodyMediumFontOfSize:11.0],
        NSForegroundColorAttributeName: [EBLabTheme inkSecondary],
    };
    [@"原瓶对照" drawAtPoint:CGPointMake(x, legendY) withAttributes:legendAttrs];
    x += 58.0;

    [[EBLabTheme rustDanger] setFill];
    CGContextFillEllipseInRect(ctx, CGRectMake(x, legendY + 4.0, 6.0, 6.0));
    x += 10.0;
    [@"微调实验" drawAtPoint:CGPointMake(x, legendY) withAttributes:legendAttrs];

    NSDictionary *unitAttrs = @{
        NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:10.5 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: [EBLabTheme inkMuted],
    };
    NSString *unitStr = @"总生物量 gC";
    CGSize unitSz = [unitStr sizeWithAttributes:unitAttrs];
    [unitStr drawAtPoint:CGPointMake(CGRectGetWidth(rect) - unitSz.width - 14.0, legendY + 1.0)
          withAttributes:unitAttrs];

    if (_points.count < 2) { return; }

    CGRect plot = CGRectMake(14.0, 36.0, CGRectGetWidth(rect) - 52.0, CGRectGetHeight(rect) - 50.0);
    double maxB = 0.5;
    for (EBTwinPoint *p in _points) {
        maxB = MAX(maxB, MAX(p.controlBiomassG, p.variantBiomassG));
    }

    // Subtle horizontal dashed gridlines + right-side scale labels
    NSDictionary *axisAttrs = @{
        NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:9.5 weight:UIFontWeightRegular],
        NSForegroundColorAttributeName: [EBLabTheme inkMuted],
    };
    CGContextSaveGState(ctx);
    CGFloat dash[] = {3.0, 3.0};
    CGContextSetLineDash(ctx, 0, dash, 2);
    CGContextSetLineWidth(ctx, 0.5);
    [[EBLabTheme hairlineColor] setStroke];
    for (int g = 0; g <= 2; ++g) {
        CGFloat frac = g * 0.5;
        CGFloat y = plot.origin.y + plot.size.height * (1.0 - frac);
        CGContextMoveToPoint(ctx, CGRectGetMinX(plot), y);
        CGContextAddLineToPoint(ctx, CGRectGetMaxX(plot), y);
        CGContextStrokePath(ctx);

        NSString *tick = [NSString stringWithFormat:@"%.2f", maxB * frac];
        [tick drawAtPoint:CGPointMake(CGRectGetMaxX(plot) + 6.0, y - 6.0) withAttributes:axisAttrs];
    }
    CGContextRestoreGState(ctx);

    CGPoint (^pointAt)(NSUInteger, BOOL) = ^CGPoint(NSUInteger idx, BOOL isVariant) {
        EBTwinPoint *pt = self->_points[idx];
        CGFloat px = plot.origin.x + plot.size.width * ((CGFloat)idx / (CGFloat)(self->_points.count - 1));
        double val = isVariant ? pt.variantBiomassG : pt.controlBiomassG;
        CGFloat py = plot.origin.y + plot.size.height * (1.0 - (CGFloat)(val / maxB));
        return CGPointMake(px, py);
    };

    // Subtle control area fill
    UIBezierPath *fillPath = [UIBezierPath bezierPath];
    CGPoint p0 = pointAt(0, NO);
    [fillPath moveToPoint:CGPointMake(p0.x, CGRectGetMaxY(plot))];
    for (NSUInteger i = 0; i < _points.count; ++i) {
        [fillPath addLineToPoint:pointAt(i, NO)];
    }
    CGPoint pLast = pointAt(_points.count - 1, NO);
    [fillPath addLineToPoint:CGPointMake(pLast.x, CGRectGetMaxY(plot))];
    [fillPath closePath];
    [[[EBLabTheme mossAccent] colorWithAlphaComponent:0.08] setFill];
    [fillPath fill];

    void (^drawSeries)(BOOL, UIColor *) = ^(BOOL isVariant, UIColor *col) {
        UIBezierPath *path = [UIBezierPath bezierPath];
        path.lineCapStyle = kCGLineCapRound;
        path.lineJoinStyle = kCGLineJoinRound;
        for (NSUInteger i = 0; i < self->_points.count; ++i) {
            CGPoint pt = pointAt(i, isVariant);
            if (i == 0) { [path moveToPoint:pt]; }
            else { [path addLineToPoint:pt]; }
        }
        [col setStroke];
        path.lineWidth = 2.2;
        [path stroke];

        CGPoint endPt = pointAt(self->_points.count - 1, isVariant);
        [col setFill];
        UIBezierPath *endDot = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(endPt.x - 3.0, endPt.y - 3.0, 6.0, 6.0)];
        [endDot fill];
    };

    drawSeries(NO, [EBLabTheme mossAccent]);
    drawSeries(YES, [EBLabTheme rustDanger]);
}

@end

@implementation EBTwinBottleViewController {
    EBTwinBottleViewModel *_vm;
    UIImageView *_leftThumb;
    UIImageView *_rightThumb;
    UILabel *_leftMetaLabel;
    UILabel *_rightMetaLabel;
    UIView *_bifurcationBanner;
    UILabel *_bifurcationStamp;
    UILabel *_summaryLabel;
    EBTwinDivergenceChartView *_chartView;
    UIButton *_advanceBtn;
}

- (instancetype)initWithViewModel:(EBTwinBottleViewModel *)viewModel {
    self = [super initWithNibName:nil bundle:nil];
    if (self) { _vm = viewModel; }
    return self;
}

- (UIView *)twinComparisonCardWithTitle:(NSString *)title
                              dotColor:(UIColor *)dotColor
                          outImageView:(UIImageView *__strong *)outImg
                          outMetaLabel:(UILabel *__strong *)outMeta {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.96];
    card.layer.cornerRadius = [EBLabTheme radiusLarge];
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [EBLabTheme hairlineColor].CGColor;

    UIView *dot = [[UIView alloc] init];
    dot.backgroundColor = dotColor;
    dot.layer.cornerRadius = 3.5;
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    [dot.widthAnchor constraintEqualToConstant:7.0].active = YES;
    [dot.heightAnchor constraintEqualToConstant:7.0].active = YES;

    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.font = [EBLabTheme bodyMediumFontOfSize:12.5];
    titleLbl.textColor = [EBLabTheme inkPrimary];
    titleLbl.text = title;

    UIStackView *head = [[UIStackView alloc] initWithArrangedSubviews:@[dot, titleLbl]];
    head.axis = UILayoutConstraintAxisHorizontal;
    head.spacing = 6.0;
    head.alignment = UIStackViewAlignmentCenter;

    UIImageView *iv = [[UIImageView alloc] init];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.backgroundColor = [EBLabTheme surfaceBase];
    iv.layer.cornerRadius = [EBLabTheme radiusMedium];
    iv.layer.cornerCurve = kCACornerCurveContinuous;
    iv.clipsToBounds = YES;
    [iv.heightAnchor constraintEqualToConstant:156.0].active = YES;

    UILabel *meta = [[UILabel alloc] init];
    meta.font = [EBLabTheme monoMetricFontOfSize:11.0 weight:UIFontWeightMedium];
    meta.textColor = [EBLabTheme inkMuted];
    meta.textAlignment = NSTextAlignmentCenter;
    meta.text = @"--";

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[head, iv, meta]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:10],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-10],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10],
    ]];

    if (outImg) { *outImg = iv; }
    if (outMeta) { *outMeta = meta; }
    return card;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"孪生瓶对照实验";
    [EBLabTheme applyPaperBackgroundToView:self.view];
    [EBLabTheme configureNavigationBarAppearance:self.navigationController.navigationBar];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *contentStack = [[UIStackView alloc] init];
    contentStack.axis = UILayoutConstraintAxisVertical;
    contentStack.spacing = 12.0;
    contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:contentStack];

    UISegmentedControl *modeSeg = [[UISegmentedControl alloc] initWithItems:@[@"浇水+3%", @"浇水+15%", @"室温+3°C", @"光照+25%"]];
    modeSeg.selectedSegmentIndex = 0;
    [EBLabTheme configureCompactSegmentedControl:modeSeg];
    [modeSeg addTarget:self action:@selector(onModeChanged:) forControlEvents:UIControlEventValueChanged];

    UIView *leftCard = [self twinComparisonCardWithTitle:@"原瓶对照"
                                                dotColor:[EBLabTheme mossAccent]
                                            outImageView:&_leftThumb
                                            outMetaLabel:&_leftMetaLabel];
    UIView *rightCard = [self twinComparisonCardWithTitle:@"微调实验"
                                                 dotColor:[EBLabTheme rustDanger]
                                             outImageView:&_rightThumb
                                             outMetaLabel:&_rightMetaLabel];

    UIStackView *twinsRow = [[UIStackView alloc] initWithArrangedSubviews:@[leftCard, rightCard]];
    twinsRow.axis = UILayoutConstraintAxisHorizontal;
    twinsRow.spacing = 10.0;
    twinsRow.distribution = UIStackViewDistributionFillEqually;

    _bifurcationBanner = [[UIView alloc] init];
    _bifurcationBanner.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.96];
    _bifurcationBanner.layer.cornerRadius = [EBLabTheme radiusMedium];
    _bifurcationBanner.layer.cornerCurve = kCACornerCurveContinuous;
    _bifurcationBanner.layer.borderWidth = 0.5;
    _bifurcationBanner.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _bifurcationBanner.hidden = YES;

    UIView *biAccent = [[UIView alloc] init];
    biAccent.backgroundColor = [EBLabTheme rustDanger];
    biAccent.layer.cornerRadius = 1.5;
    biAccent.translatesAutoresizingMaskIntoConstraints = NO;
    [_bifurcationBanner addSubview:biAccent];

    UIImageSymbolConfiguration *branchCfg = [UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightSemibold];
    UIImageView *branchIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.triangle.branch" withConfiguration:branchCfg]];
    branchIcon.tintColor = [EBLabTheme rustDanger];
    [branchIcon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    _bifurcationStamp = [[UILabel alloc] init];
    _bifurcationStamp.font = [EBLabTheme bodyMediumFontOfSize:12.5];
    _bifurcationStamp.textColor = [EBLabTheme inkPrimary];
    _bifurcationStamp.numberOfLines = 0;

    UIStackView *biStack = [[UIStackView alloc] initWithArrangedSubviews:@[branchIcon, _bifurcationStamp]];
    biStack.axis = UILayoutConstraintAxisHorizontal;
    biStack.spacing = 8.0;
    biStack.alignment = UIStackViewAlignmentCenter;
    biStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_bifurcationBanner addSubview:biStack];
    [NSLayoutConstraint activateConstraints:@[
        [biAccent.leadingAnchor constraintEqualToAnchor:_bifurcationBanner.leadingAnchor constant:10],
        [biAccent.topAnchor constraintEqualToAnchor:_bifurcationBanner.topAnchor constant:9],
        [biAccent.bottomAnchor constraintEqualToAnchor:_bifurcationBanner.bottomAnchor constant:-9],
        [biAccent.widthAnchor constraintEqualToConstant:3.0],

        [biStack.topAnchor constraintEqualToAnchor:_bifurcationBanner.topAnchor constant:10],
        [biStack.bottomAnchor constraintEqualToAnchor:_bifurcationBanner.bottomAnchor constant:-10],
        [biStack.leadingAnchor constraintEqualToAnchor:biAccent.trailingAnchor constant:9],
        [biStack.trailingAnchor constraintEqualToAnchor:_bifurcationBanner.trailingAnchor constant:-12],
    ]];

    _chartView = [[EBTwinDivergenceChartView alloc] init];
    [_chartView.heightAnchor constraintEqualToConstant:172.0].active = YES;

    UIView *summaryCard = [[UIView alloc] init];
    summaryCard.backgroundColor = [EBLabTheme surfaceSunken];
    summaryCard.layer.cornerRadius = [EBLabTheme radiusMedium];
    summaryCard.layer.cornerCurve = kCACornerCurveContinuous;
    summaryCard.layer.borderWidth = 0.0;

    _summaryLabel = [[UILabel alloc] init];
    _summaryLabel.numberOfLines = 0;
    _summaryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [summaryCard addSubview:_summaryLabel];
    [NSLayoutConstraint activateConstraints:@[
        [_summaryLabel.topAnchor constraintEqualToAnchor:summaryCard.topAnchor constant:12],
        [_summaryLabel.bottomAnchor constraintEqualToAnchor:summaryCard.bottomAnchor constant:-12],
        [_summaryLabel.leadingAnchor constraintEqualToAnchor:summaryCard.leadingAnchor constant:14],
        [_summaryLabel.trailingAnchor constraintEqualToAnchor:summaryCard.trailingAnchor constant:-14],
    ]];

    [contentStack addArrangedSubview:modeSeg];
    [contentStack addArrangedSubview:twinsRow];
    [contentStack addArrangedSubview:_bifurcationBanner];
    [contentStack addArrangedSubview:_chartView];
    [contentStack addArrangedSubview:summaryCard];

    _advanceBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_advanceBtn setTitle:@"同步推演 15 天" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:_advanceBtn primary:YES];
    [_advanceBtn addTarget:self action:@selector(onTapAdvance) forControlEvents:UIControlEventTouchUpInside];

    UIButton *resetBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [resetBtn setTitle:@"重置" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:resetBtn primary:NO];
    [resetBtn addTarget:self action:@selector(onTapReset) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *btnRow = [[UIStackView alloc] initWithArrangedSubviews:@[resetBtn, _advanceBtn]];
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.spacing = 10.0;
    btnRow.distribution = UIStackViewDistributionFillEqually;
    btnRow.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:btnRow];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:btnRow.topAnchor constant:-10],

        [contentStack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:12],
        [contentStack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-12],
        [contentStack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [contentStack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [contentStack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],

        [btnRow.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
        [btnRow.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [btnRow.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
    ]];

    __weak typeof(self) weakSelf = self;
    _vm.onUpdated = ^{ [weakSelf syncUI]; };
    [self syncUI];
}

- (UIImage *)snapshotThumbnailWithConfig:(EBBottleConfig *)cfg snapshot:(EBBottleSnapshot *)snap {
    EBBottleSceneBuilder *b = [[EBBottleSceneBuilder alloc] initWithConfig:cfg];
    if (snap) {
        EBVisualMapper *m = [[EBVisualMapper alloc] init];
        [b applyVisualState:[m visualStateFromPrevious:nil current:snap alpha:1.0 lightPos:(EBLightPosition)cfg.lightPos wallPhaseSec:0.0]
                moldTexture:nil deltaTime:0.016];
    }
    SCNNode *cam = [SCNNode node];
    cam.camera = [SCNCamera camera];
    cam.camera.zNear = 0.01;
    cam.camera.fieldOfView = 36.0;
    cam.position = SCNVector3Make(0.14f, b.bottleHeightM * 0.62f, 0.30f);
    [cam lookAt:SCNVector3Make(0, b.bottleHeightM * 0.42f, 0)];
    [b.scene.rootNode addChildNode:cam];

    SCNRenderer *r = [SCNRenderer rendererWithDevice:nil options:nil];
    r.scene = b.scene;
    r.pointOfView = cam;
    return [r snapshotAtTime:0.5 withSize:CGSizeMake(180, 200) antialiasingMode:SCNAntialiasingModeMultisampling4X];
}

- (void)syncUI {
    _leftThumb.image = [self snapshotThumbnailWithConfig:_vm.controlConfig snapshot:_vm.controlSnapshot];
    _rightThumb.image = [self snapshotThumbnailWithConfig:_vm.variantConfig snapshot:_vm.variantSnapshot];
    if (_vm.controlSnapshot) {
        _leftMetaLabel.text = [NSString stringWithFormat:@"O2 %.1f%% · %.2fg",
                               _vm.controlSnapshot.airO2Frac * 100.0, _vm.controlSnapshot.totalPlantCarbonG];
    }
    if (_vm.variantSnapshot) {
        _rightMetaLabel.text = [NSString stringWithFormat:@"O2 %.1f%% · %.2fg",
                                _vm.variantSnapshot.airO2Frac * 100.0, _vm.variantSnapshot.totalPlantCarbonG];
    }

    _chartView.points = _vm.history;

    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineSpacing = 4.5;
    ps.lineBreakStrategy = NSLineBreakStrategyStandard;
    _summaryLabel.attributedText = [[NSAttributedString alloc] initWithString:(_vm.comparisonSummary ?: @"") attributes:@{
        NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:12.5 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: [EBLabTheme inkPrimary],
        NSParagraphStyleAttributeName: ps,
    }];

    if (_vm.bifurcationDetected) {
        BOOL wasHidden = _bifurcationBanner.hidden;
        _bifurcationBanner.hidden = NO;
        _bifurcationStamp.text = [NSString stringWithFormat:@"命运分岔已触发 · 第 %.1f 天两条轨迹显著分离（已解锁成就）", _vm.bifurcationDay];
        if (wasHidden) { [EBLabTheme animateStampInView:_bifurcationBanner]; }
    } else {
        _bifurcationBanner.hidden = YES;
    }
}

- (void)onModeChanged:(UISegmentedControl *)seg {
    [_vm resetWithTweakMode:(EBTwinTweakMode)seg.selectedSegmentIndex];
}

- (void)onTapAdvance {
    _advanceBtn.enabled = NO;
    _advanceBtn.alpha = 0.65;
    [_advanceBtn setTitle:@"推演中…" forState:UIControlStateNormal];
    [_vm advanceBothByDays:15.0 completion:^{
        self->_advanceBtn.enabled = YES;
        self->_advanceBtn.alpha = 1.0;
        [self->_advanceBtn setTitle:@"同步推演 15 天" forState:UIControlStateNormal];
    }];
}

- (void)onTapReset {
    [_vm resetWithTweakMode:_vm.tweakMode];
}

@end
