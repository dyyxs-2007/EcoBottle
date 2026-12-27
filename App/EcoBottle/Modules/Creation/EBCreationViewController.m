#import "EBCreationViewController.h"
#import "EBLabTheme.h"
#import "EBLabStickyNoteView.h"
#import "EBLabRadarChartView.h"
#import "EBBottleSceneBuilder.h"
#import "EBBottleCameraController.h"
#import "EBRecipeCodeService.h"
#import <SceneKit/SceneKit.h>

/// Interactive side cross-section strata drag widget: lets the user drag boundary handles vertically
/// to adjust drainage (0..5cm), charcoal (0..2.5cm), and substrate (2.5..8cm) thicknesses directly.
@interface EBStrataCrossSectionControl : UIControl
@property (nonatomic, assign) double drainageCM;
@property (nonatomic, assign) double charcoalCM;
@property (nonatomic, assign) double substrateCM;
@property (nonatomic, assign) NSInteger drainageType; // 0=none, 1=leca, 2=volcanic
@end

@implementation EBStrataCrossSectionControl {
    NSInteger _activeHandle; // -1=none, 0=drainage, 1=charcoal, 2=substrate
    CGFloat _dragStartY;
    double _dragStartVal;
    double _lastHapticVal;
    UIImpactFeedbackGenerator *_haptic;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [EBLabTheme surfaceSunken];
        self.layer.cornerRadius = [EBLabTheme radiusMedium];
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
        self.clipsToBounds = YES;
        _activeHandle = -1;
        _haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPanStrata:)];
        pan.maximumNumberOfTouches = 1;
        [self addGestureRecognizer:pan];
    }
    return self;
}

- (void)setDrainageCM:(double)drainageCM { _drainageCM = drainageCM; [self setNeedsDisplay]; }
- (void)setCharcoalCM:(double)charcoalCM { _charcoalCM = charcoalCM; [self setNeedsDisplay]; }
- (void)setSubstrateCM:(double)substrateCM { _substrateCM = substrateCM; [self setNeedsDisplay]; }
- (void)setDrainageType:(NSInteger)drainageType { _drainageType = drainageType; [self setNeedsDisplay]; }

- (void)computeVesselMetrics:(CGRect *)outVessel
                   yDrainTop:(CGFloat *)outDrainTop
                    yCharTop:(CGFloat *)outCharTop
                     ySubTop:(CGFloat *)outSubTop {
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat vesselW = MAX(110.0, floor(w * 0.55));
    CGRect vr = CGRectMake(14.0, 14.0, vesselW, MAX(80.0, h - 34.0));
    CGFloat yBottom = CGRectGetMaxY(vr) - 3.0;
    CGFloat usableH = vr.size.height - 14.0;
    const double maxCM = 15.5;

    CGFloat dH = (CGFloat)(MAX(0.0, _drainageCM) / maxCM) * usableH;
    CGFloat cH = (CGFloat)(MAX(0.0, _charcoalCM) / maxCM) * usableH;
    CGFloat sH = (CGFloat)(MAX(0.0, _substrateCM) / maxCM) * usableH;

    CGFloat yD = yBottom - dH;
    CGFloat yC = yD - cH;
    CGFloat yS = yC - sH;

    if (outVessel) { *outVessel = vr; }
    if (outDrainTop) { *outDrainTop = yD; }
    if (outCharTop) { *outCharTop = yC; }
    if (outSubTop) { *outSubTop = yS; }
}

- (void)onPanStrata:(UIPanGestureRecognizer *)gr {
    CGRect vr = CGRectZero;
    CGFloat yD = 0, yC = 0, yS = 0;
    [self computeVesselMetrics:&vr yDrainTop:&yD yCharTop:&yC ySubTop:&yS];
    CGFloat usableH = MAX(40.0, vr.size.height - 14.0);
    CGPoint pt = [gr locationInView:self];

    if (gr.state == UIGestureRecognizerStateBegan) {
        CGFloat d0 = fabs(pt.y - yD);
        CGFloat d1 = fabs(pt.y - yC);
        CGFloat d2 = fabs(pt.y - yS);
        // Smart tie-breaker if drainage or charcoal is currently 0 cm
        if (_drainageCM <= 0.05 && pt.y >= yD - 10.0) {
            _activeHandle = 0;
        } else if (d2 <= d1 && d2 <= d0) {
            _activeHandle = 2;
        } else if (d1 <= d0) {
            _activeHandle = 1;
        } else {
            _activeHandle = 0;
        }
        _dragStartY = pt.y;
        _dragStartVal = (_activeHandle == 0) ? _drainageCM : ((_activeHandle == 1) ? _charcoalCM : _substrateCM);
        _lastHapticVal = _dragStartVal;
        [_haptic prepare];
        [self setNeedsDisplay];
    } else if (gr.state == UIGestureRecognizerStateChanged && _activeHandle >= 0) {
        CGFloat dy = pt.y - _dragStartY;
        double deltaCM = -(double)(dy / usableH) * 15.5;
        double raw = _dragStartVal + deltaCM;
        double minV = (_activeHandle == 2) ? 2.5 : 0.0;
        double maxV = (_activeHandle == 0) ? 5.0 : ((_activeHandle == 1) ? 2.5 : 8.0);
        double clamped = round(MIN(maxV, MAX(minV, raw)) * 10.0) / 10.0;
        BOOL changed = NO;
        if (_activeHandle == 0 && fabs(clamped - _drainageCM) > 1e-4) {
            _drainageCM = clamped;
            changed = YES;
        } else if (_activeHandle == 1 && fabs(clamped - _charcoalCM) > 1e-4) {
            _charcoalCM = clamped;
            changed = YES;
        } else if (_activeHandle == 2 && fabs(clamped - _substrateCM) > 1e-4) {
            _substrateCM = clamped;
            changed = YES;
        }
        if (changed) {
            if (fabs(clamped - _lastHapticVal) >= 0.3) {
                [_haptic impactOccurred];
                _lastHapticVal = clamped;
            }
            [self setNeedsDisplay];
            [self sendActionsForControlEvents:UIControlEventValueChanged];
        }
    } else {
        _activeHandle = -1;
        [self setNeedsDisplay];
    }
}

- (void)drawRect:(CGRect)rect {
    CGContextRef g = UIGraphicsGetCurrentContext();
    if (!g) { return; }

    CGRect vr = CGRectZero;
    CGFloat yD = 0, yC = 0, yS = 0;
    [self computeVesselMetrics:&vr yDrainTop:&yD yCharTop:&yC ySubTop:&yS];
    CGFloat yBottom = CGRectGetMaxY(vr) - 3.0;

    // 1. Rounded glass vessel cutaway clipping path
    UIBezierPath *vesselPath = [UIBezierPath bezierPathWithRoundedRect:vr
                                                     byRoundingCorners:(UIRectCornerBottomLeft | UIRectCornerBottomRight)
                                                           cornerRadii:CGSizeMake(18.0, 18.0)];
    CGContextSaveGState(g);
    [vesselPath addClip];

    // Subtle glass interior tint
    [[UIColor colorWithRed:0.95 green:0.96 blue:0.94 alpha:0.95] setFill];
    CGContextFillRect(g, vr);

    // 2. Substrate band (loam soil + fine organic flecks + soft moss rim)
    CGRect subRect = CGRectMake(vr.origin.x, yS, vr.size.width, MAX(0.0, yC - yS));
    if (subRect.size.height > 0.5) {
        [[UIColor colorWithRed:0.35 green:0.27 blue:0.20 alpha:0.92] setFill];
        CGContextFillRect(g, subRect);
        [[UIColor colorWithRed:0.26 green:0.19 blue:0.13 alpha:0.45] setFill];
        for (int i = 0; i < 28; ++i) {
            CGFloat fx = vr.origin.x + 8.0 + fmod(i * 37.3, MAX(12.0, vr.size.width - 16.0));
            CGFloat fy = subRect.origin.y + 5.0 + fmod(i * 19.7, MAX(6.0, subRect.size.height - 8.0));
            CGContextFillEllipseInRect(g, CGRectMake(fx, fy, 2.5, 2.0));
        }
        // Soft moss surface ribbon along top of soil
        UIBezierPath *moss = [UIBezierPath bezierPath];
        [moss moveToPoint:CGPointMake(vr.origin.x, yS + 2.5)];
        for (int s = 0; s <= 12; ++s) {
            CGFloat u = (CGFloat)s / 12.0;
            CGFloat mx = vr.origin.x + vr.size.width * u;
            CGFloat my = yS + sin(u * M_PI * 3.0) * 1.6;
            [moss addLineToPoint:CGPointMake(mx, my)];
        }
        [moss addLineToPoint:CGPointMake(CGRectGetMaxX(vr), yS + 4.5)];
        [moss addLineToPoint:CGPointMake(vr.origin.x, yS + 4.5)];
        [moss closePath];
        [[[EBLabTheme mossAccent] colorWithAlphaComponent:0.85] setFill];
        [moss fill];
    }

    // 3. Charcoal filtration band (deep carbon slate granules)
    CGRect charRect = CGRectMake(vr.origin.x, yC, vr.size.width, MAX(0.0, yD - yC));
    if (charRect.size.height > 0.5) {
        [[UIColor colorWithRed:0.17 green:0.18 blue:0.19 alpha:0.94] setFill];
        CGContextFillRect(g, charRect);
        [[UIColor colorWithWhite:0.42 alpha:0.45] setFill];
        for (int i = 0; i < 22; ++i) {
            CGFloat fx = vr.origin.x + 6.0 + fmod(i * 29.1, MAX(12.0, vr.size.width - 12.0));
            CGFloat fy = charRect.origin.y + 1.5 + fmod(i * 13.7, MAX(2.0, charRect.size.height - 3.0));
            CGContextFillRect(g, CGRectMake(fx, fy, 3.0, 2.0));
        }
    }

    // 4. Drainage band (terracotta leca pebbles or dark volcanic gravel)
    CGRect drainRect = CGRectMake(vr.origin.x, yD, vr.size.width, MAX(0.0, yBottom - yD + 3.0));
    if (drainRect.size.height > 0.5) {
        UIColor *baseCol = (_drainageType == 2)
            ? [UIColor colorWithRed:0.32 green:0.31 blue:0.32 alpha:0.92]
            : [UIColor colorWithRed:0.62 green:0.39 blue:0.26 alpha:0.90];
        UIColor *pebCol = (_drainageType == 2)
            ? [UIColor colorWithRed:0.22 green:0.21 blue:0.23 alpha:0.65]
            : [UIColor colorWithRed:0.48 green:0.27 blue:0.16 alpha:0.65];
        [baseCol setFill];
        CGContextFillRect(g, drainRect);
        [pebCol setFill];
        for (int i = 0; i < 26; ++i) {
            CGFloat fx = vr.origin.x + 6.0 + fmod(i * 23.7, MAX(12.0, vr.size.width - 14.0));
            CGFloat fy = drainRect.origin.y + 2.0 + fmod(i * 11.3, MAX(3.0, drainRect.size.height - 6.0));
            CGContextFillEllipseInRect(g, CGRectMake(fx, fy, 6.2, 4.6));
        }
    }

    // Left glass reflection streak
    [[UIColor colorWithWhite:1.0 alpha:0.36] setFill];
    CGContextFillRect(g, CGRectMake(vr.origin.x + 6.0, vr.origin.y + 4.0, 4.0, vr.size.height - 18.0));

    CGContextRestoreGState(g);

    // 5. Glass vessel stroke
    [[[EBLabTheme inkPrimary] colorWithAlphaComponent:0.32] setStroke];
    vesselPath.lineWidth = 1.6;
    [vesselPath stroke];

    // 6. Three interactive boundary handles + crisp right-side cm callouts
    CGFloat handleYs[3] = {yD, yC, yS};
    NSString *titles[3] = {@"排水层", @"活性炭", @"种植基质"};
    double vals[3] = {_drainageCM, _charcoalCM, _substrateCM};
    UIColor *dots[3] = {
        (_drainageType == 2) ? [UIColor colorWithRed:0.36 green:0.35 blue:0.37 alpha:1.0]
                             : [UIColor colorWithRed:0.66 green:0.41 blue:0.27 alpha:1.0],
        [UIColor colorWithRed:0.20 green:0.21 blue:0.23 alpha:1.0],
        [EBLabTheme mossAccent]
    };

    // Draw handle bars across vessel (gentle horizontal pill stagger prevents overlap on thin charcoal layers)
    CGFloat pillOffsetsX[3] = {-22.0, 22.0, 0.0};
    for (int i = 0; i < 3; ++i) {
        BOOL active = (_activeHandle == i);
        CGFloat hy = handleYs[i];
        UIColor *lineCol = active ? [EBLabTheme mossAccent] : [[UIColor whiteColor] colorWithAlphaComponent:0.86];
        [lineCol setStroke];
        CGContextSetLineWidth(g, active ? 2.0 : 1.0);
        CGContextMoveToPoint(g, vr.origin.x + 2.0, hy);
        CGContextAddLineToPoint(g, CGRectGetMaxX(vr) - 2.0, hy);
        CGContextStrokePath(g);

        // Tactile drag pill
        CGFloat pillW = active ? 28.0 : 20.0;
        CGFloat pillH = active ? 6.5 : 4.2;
        CGRect pillR = CGRectMake(CGRectGetMidX(vr) + pillOffsetsX[i] - pillW * 0.5, hy - pillH * 0.5, pillW, pillH);
        UIBezierPath *pill = [UIBezierPath bezierPathWithRoundedRect:pillR cornerRadius:pillH * 0.5];
        [(active ? [EBLabTheme mossAccent] : [UIColor colorWithWhite:1.0 alpha:0.95]) setFill];
        [pill fill];
        [[[EBLabTheme inkPrimary] colorWithAlphaComponent:(active ? 0.35 : 0.28)] setStroke];
        pill.lineWidth = 0.8;
        [pill stroke];
    }

    // Right-side aligned legend rows (top=substrate, mid=charcoal, bottom=drainage)
    CGFloat rightX = CGRectGetMaxX(vr) + 12.0;
    CGFloat rightW = MAX(72.0, self.bounds.size.width - rightX - 10.0);
    CGFloat rowYs[3] = {vr.origin.y + vr.size.height - 22.0, CGRectGetMidY(vr) - 2.0, vr.origin.y + 18.0};
    for (int i = 2; i >= 0; --i) {
        BOOL active = (_activeHandle == i);
        CGFloat ry = rowYs[i];

        // Hairline connector dot + text
        [dots[i] setFill];
        CGContextFillEllipseInRect(g, CGRectMake(rightX, ry - 4.0, 8.0, 8.0));

        NSDictionary *tAttr = @{
            NSFontAttributeName: active ? [EBLabTheme bodyMediumFontOfSize:11.5] : [EBLabTheme bodyFontOfSize:11.0],
            NSForegroundColorAttributeName: active ? [EBLabTheme mossAccent] : [EBLabTheme inkSecondary]
        };
        [titles[i] drawInRect:CGRectMake(rightX + 12.0, ry - 8.0, rightW - 12.0, 15.0) withAttributes:tAttr];

        NSString *cmStr = [NSString stringWithFormat:@"%.1f cm", vals[i]];
        NSDictionary *vAttr = @{
            NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:12.5 weight:(active ? UIFontWeightBold : UIFontWeightSemibold)],
            NSForegroundColorAttributeName: active ? [EBLabTheme mossAccent] : [EBLabTheme inkPrimary]
        };
        [cmStr drawInRect:CGRectMake(rightX + 12.0, ry + 6.0, rightW - 12.0, 16.0) withAttributes:vAttr];
    }

    // Bottom quiet hint
    NSDictionary *hintAttr = @{
        NSFontAttributeName: [EBLabTheme bodyFontOfSize:10.0],
        NSForegroundColorAttributeName: [EBLabTheme inkMuted]
    };
    [@"上下拖动分层横杠调整厚度" drawInRect:CGRectMake(14.0, CGRectGetMaxY(vr) + 3.0, self.bounds.size.width - 28.0, 14.0)
                         withAttributes:hintAttr];
}

@end

@interface EBCreationViewController () <UITextFieldDelegate>
@end

@implementation EBCreationViewController {
    EBCreationViewModel *_vm;
    __weak id<EBNavigationCoordinating> _coordinator;

    SCNView *_scnView;
    EBBottleSceneBuilder *_sceneBuilder;
    EBBottleCameraController *_cameraController;
    UIVisualEffectView *_sceneHintPill;
    UILabel *_sceneHintLabel;
    NSLayoutConstraint *_scnViewHeightConstraint;
    UIButton *_zoomStageBtn;
    UIButton *_dragModeBtn;
    BOOL _stageExpanded;
    BOOL _plantDragMode;

    NSInteger _uiPage; // 0..3 streamlined steps
    BOOL _showAdvancedRadar;

    NSMutableArray<UIView *> *_stepProgressBars;
    UILabel *_stepHeaderLabel;
    UIButton *_stepTipBtn;
    UIButton *_radarToggleBtn;
    UIView *_bottleRadarCard;
    NSLayoutConstraint *_bottleRadarCardHeight;
    NSLayoutConstraint *_scrollTopGap;
    EBLabRadarChartView *_bottleRadarView;
    NSMutableArray<UIView *> *_radarMetricDots;
    NSMutableArray<UILabel *> *_radarMetricLabels;
    BOOL _radarExpanded;

    UIScrollView *_stepScroll;
    UIStackView *_stepContentStack;
    UIButton *_prevBtn;
    UIButton *_nextBtn;

    NSMutableArray<UISlider *> *_substrateSliders;
    NSMutableArray<UILabel *> *_substrateValueLabels;
    NSMutableArray<UIButton *> *_shapeButtons;
    NSMutableArray<UIImageView *> *_shapeIconViews;
    NSMutableArray<UILabel *> *_shapeTitleLabels;
    UISegmentedControl *_drainTypeSeg;
    EBStrataCrossSectionControl *_strataControl;
    BOOL _showExactStrataSliders;
    NSInteger _activeQuickPresetIndex; // -1=custom, 0=balanced, 1=rainforest, 2=arid
    NSMutableArray<UIButton *> *_quickPresetButtons;
    UISlider *_drainageSlider;
    UILabel *_drainageValueLabel;
    UISlider *_charcoalSlider;
    UILabel *_charcoalValueLabel;
    UISlider *_substrateThickSlider;
    UILabel *_substrateThickValueLabel;
    UILabel *_foodWebHintLabel;
    UILabel *_waterWFPSLabel;
    UILabel *_tempValueLabel;
    NSInteger _selectedPlacedIndex;
    uint32_t _previewVisualSeed;
    UILabel *_nudgeCoordLabel;
    BOOL _didSeal;
}

- (instancetype)initWithViewModel:(EBCreationViewModel *)viewModel
                      coordinator:(id<EBNavigationCoordinating>)coordinator {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _vm = viewModel;
        _coordinator = coordinator;
        _selectedPlacedIndex = 0;
        _uiPage = 0;
        _showAdvancedRadar = NO;
        _activeQuickPresetIndex = -1;
        _radarExpanded = NO; // Collapsed by default so >55% of viewport goes to interactive controls
        _previewVisualSeed = (_vm.customSeed != 0) ? (uint32_t)(_vm.customSeed & 0xFFFFFFFFu) : (arc4random_uniform(0xFFFFFFFEu) + 1u);
    }
    return self;
}

- (void)dealloc {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"造瓶";
    [EBLabTheme applyPaperBackgroundToView:self.view];
    [EBLabTheme configureTransparentNavigationBarAppearance:self.navigationController.navigationBar];

    UIBarButtonItem *cancelItem = [[UIBarButtonItem alloc] initWithTitle:@"取消"
                                                                   style:UIBarButtonItemStylePlain
                                                                  target:self
                                                                  action:@selector(onTapCancel)];
    [cancelItem setTitleTextAttributes:@{NSFontAttributeName: [EBLabTheme bodyMediumFontOfSize:15.0]} forState:UIControlStateNormal];
    self.navigationItem.leftBarButtonItem = cancelItem;

    UIImageSymbolConfiguration *qrCfg = [UIImageSymbolConfiguration configurationWithPointSize:16.0 weight:UIImageSymbolWeightMedium];
    UIBarButtonItem *importItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"qrcode" withConfiguration:qrCfg]
                                                                   style:UIBarButtonItemStylePlain
                                                                  target:self
                                                                  action:@selector(onTapImportRecipeCode)];
    importItem.accessibilityLabel = @"导入配方码";
    self.navigationItem.rightBarButtonItem = importItem;

    [self setupLayout];
    [self setupPersistentScene];
    [self renderPageAnimated:NO forward:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    _scnView.playing = NO;
}

- (void)setupLayout {
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;

    // Seamless edge-to-edge 3D studio stage at top (no harsh box border)
    _scnView = [[SCNView alloc] initWithFrame:CGRectZero];
    _scnView.antialiasingMode = SCNAntialiasingModeMultisampling2X;
    _scnView.preferredFramesPerSecond = 60;
    _scnView.playing = NO;
    _scnView.backgroundColor = [UIColor clearColor];
    _scnView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_scnView];

    UITapGestureRecognizer *tapScene = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapScenePreview:)];
    [_scnView addGestureRecognizer:tapScene];
    UIPanGestureRecognizer *panScene = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPanScenePreview:)];
    [_scnView addGestureRecognizer:panScene];
    UIPinchGestureRecognizer *pinchScene = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(onPinchScenePreview:)];
    [_scnView addGestureRecognizer:pinchScene];

    _zoomStageBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _zoomStageBtn.titleLabel.font = [EBLabTheme bodyMediumFontOfSize:12.0];
    [_zoomStageBtn setTitleColor:[EBLabTheme inkPrimary] forState:UIControlStateNormal];
    _zoomStageBtn.tintColor = [EBLabTheme inkPrimary];
    _zoomStageBtn.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.90];
    _zoomStageBtn.layer.cornerRadius = 17.0;
    _zoomStageBtn.layer.cornerCurve = kCACornerCurveContinuous;
    _zoomStageBtn.layer.borderWidth = 0.5;
    _zoomStageBtn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.9].CGColor;
    _zoomStageBtn.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    _zoomStageBtn.layer.shadowOpacity = 0.06f;
    _zoomStageBtn.layer.shadowRadius = 8.0;
    _zoomStageBtn.layer.shadowOffset = CGSizeMake(0, 2);
    _zoomStageBtn.contentEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 12);
    _zoomStageBtn.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
    [_zoomStageBtn.heightAnchor constraintEqualToConstant:34.0].active = YES;
    [_zoomStageBtn addTarget:self action:@selector(onTapToggleStageZoom) forControlEvents:UIControlEventTouchUpInside];
    [EBLabTheme attachPressFeedbackToButton:_zoomStageBtn];

    _dragModeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _dragModeBtn.titleLabel.font = [EBLabTheme bodyMediumFontOfSize:12.0];
    _dragModeBtn.layer.cornerRadius = 17.0;
    _dragModeBtn.layer.cornerCurve = kCACornerCurveContinuous;
    _dragModeBtn.layer.borderWidth = 0.5;
    _dragModeBtn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.5].CGColor;
    _dragModeBtn.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    _dragModeBtn.layer.shadowOpacity = 0.08f;
    _dragModeBtn.layer.shadowRadius = 8.0;
    _dragModeBtn.layer.shadowOffset = CGSizeMake(0, 2);
    _dragModeBtn.contentEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 12);
    _dragModeBtn.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
    [_dragModeBtn.heightAnchor constraintEqualToConstant:34.0].active = YES;
    _dragModeBtn.hidden = YES;
    [_dragModeBtn addTarget:self action:@selector(onTapToggleDragMode) forControlEvents:UIControlEventTouchUpInside];
    [EBLabTheme attachPressFeedbackToButton:_dragModeBtn];

    UIStackView *stageToolbar = [[UIStackView alloc] initWithArrangedSubviews:@[_dragModeBtn, _zoomStageBtn]];
    stageToolbar.axis = UILayoutConstraintAxisHorizontal;
    stageToolbar.spacing = 8.0;
    stageToolbar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stageToolbar];

    _sceneHintPill = [EBLabTheme frostedSheetViewWithCornerRadius:[EBLabTheme radiusSmall]];
    _sceneHintPill.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_sceneHintPill];

    _sceneHintLabel = [[UILabel alloc] init];
    _sceneHintLabel.font = [EBLabTheme monoMetricFontOfSize:11.0 weight:UIFontWeightMedium];
    _sceneHintLabel.textColor = [EBLabTheme inkSecondary];
    _sceneHintLabel.textAlignment = NSTextAlignmentCenter;
    _sceneHintLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_sceneHintPill.contentView addSubview:_sceneHintLabel];

    // Frosted studio lower sheet
    UIVisualEffectView *sheet = [EBLabTheme frostedSheetViewWithCornerRadius:[EBLabTheme radiusLarge]];
    sheet.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    sheet.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:sheet];
    UIView *sheetContent = sheet.contentView;

    _stepProgressBars = [NSMutableArray arrayWithCapacity:4];
    UIStackView *progressRow = [[UIStackView alloc] init];
    progressRow.axis = UILayoutConstraintAxisHorizontal;
    progressRow.spacing = 6.0;
    progressRow.distribution = UIStackViewDistributionFillEqually;
    progressRow.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSInteger i = 0; i < 4; ++i) {
        UIView *bar = [[UIView alloc] init];
        bar.layer.cornerRadius = 1.75;
        bar.backgroundColor = [EBLabTheme hairlineColor];
        [bar.heightAnchor constraintEqualToConstant:3.5].active = YES;
        [_stepProgressBars addObject:bar];
        [progressRow addArrangedSubview:bar];
    }
    [sheetContent addSubview:progressRow];

    _stepHeaderLabel = [[UILabel alloc] init];
    _stepHeaderLabel.font = [EBLabTheme serifTitleFontOfSize:17.5];
    _stepHeaderLabel.textColor = [EBLabTheme inkPrimary];
    [_stepHeaderLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _stepTipBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *tipCfg = [UIImageSymbolConfiguration configurationWithPointSize:14.5 weight:UIImageSymbolWeightMedium];
    [_stepTipBtn setImage:[UIImage systemImageNamed:@"questionmark.circle" withConfiguration:tipCfg] forState:UIControlStateNormal];
    _stepTipBtn.tintColor = [EBLabTheme inkSecondary];
    _stepTipBtn.accessibilityLabel = @"查看本步博物提示";
    [_stepTipBtn.widthAnchor constraintEqualToConstant:30.0].active = YES;
    [_stepTipBtn.heightAnchor constraintEqualToConstant:30.0].active = YES;
    [_stepTipBtn addTarget:self action:@selector(onTapShowStepGuide) forControlEvents:UIControlEventTouchUpInside];
    [EBLabTheme attachPressFeedbackToButton:_stepTipBtn];

    _radarToggleBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _radarToggleBtn.titleLabel.font = [EBLabTheme monoMetricFontOfSize:11.5 weight:UIFontWeightSemibold];
    _radarToggleBtn.backgroundColor = [EBLabTheme surfaceSunken];
    _radarToggleBtn.tintColor = [EBLabTheme mossAccent];
    [_radarToggleBtn setTitleColor:[EBLabTheme mossAccent] forState:UIControlStateNormal];
    _radarToggleBtn.layer.cornerRadius = 14.0;
    _radarToggleBtn.layer.cornerCurve = kCACornerCurveContinuous;
    _radarToggleBtn.layer.borderWidth = 0.5;
    _radarToggleBtn.layer.borderColor = [[EBLabTheme mossAccent] colorWithAlphaComponent:0.25].CGColor;
    _radarToggleBtn.contentEdgeInsets = UIEdgeInsetsMake(4, 10, 4, 10);
    _radarToggleBtn.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
    [_radarToggleBtn.heightAnchor constraintEqualToConstant:28.0].active = YES;
    [_radarToggleBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_radarToggleBtn addTarget:self action:@selector(onTapToggleBottleRadar) forControlEvents:UIControlEventTouchUpInside];
    [EBLabTheme attachPressFeedbackToButton:_radarToggleBtn];

    UIStackView *headerRow = [[UIStackView alloc] initWithArrangedSubviews:@[_stepHeaderLabel, _stepTipBtn, _radarToggleBtn]];
    headerRow.axis = UILayoutConstraintAxisHorizontal;
    headerRow.spacing = 6.0;
    headerRow.alignment = UIStackViewAlignmentCenter;
    headerRow.translatesAutoresizingMaskIntoConstraints = NO;
    [sheetContent addSubview:headerRow];

    // Live 6-Axis Bottle Ecology Radar Card reacting across all 4 steps
    _bottleRadarCard = [[UIView alloc] init];
    _bottleRadarCard.backgroundColor = [[EBLabTheme surfaceSunken] colorWithAlphaComponent:0.92];
    _bottleRadarCard.layer.cornerRadius = [EBLabTheme radiusMedium];
    _bottleRadarCard.layer.cornerCurve = kCACornerCurveContinuous;
    _bottleRadarCard.layer.borderWidth = 0.5;
    _bottleRadarCard.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _bottleRadarCard.clipsToBounds = YES;
    _bottleRadarCard.translatesAutoresizingMaskIntoConstraints = NO;
    [sheetContent addSubview:_bottleRadarCard];

    _bottleRadarView = [[EBLabRadarChartView alloc] init];
    _bottleRadarView.compactLabels = YES;
    _bottleRadarView.translatesAutoresizingMaskIntoConstraints = NO;
    [_bottleRadarCard addSubview:_bottleRadarView];

    _radarMetricDots = [NSMutableArray arrayWithCapacity:6];
    _radarMetricLabels = [NSMutableArray arrayWithCapacity:6];
    UIStackView *metricsGrid = [[UIStackView alloc] init];
    metricsGrid.axis = UILayoutConstraintAxisVertical;
    metricsGrid.spacing = 4.0;
    metricsGrid.distribution = UIStackViewDistributionFillEqually;
    metricsGrid.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSInteger r = 0; r < 3; ++r) {
        UIStackView *row = [[UIStackView alloc] init];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.spacing = 8.0;
        row.distribution = UIStackViewDistributionFillEqually;
        for (NSInteger c = 0; c < 2; ++c) {
            UIView *dot = [[UIView alloc] init];
            dot.layer.cornerRadius = 3.0;
            dot.translatesAutoresizingMaskIntoConstraints = NO;
            [dot.widthAnchor constraintEqualToConstant:6.0].active = YES;
            [dot.heightAnchor constraintEqualToConstant:6.0].active = YES;

            UILabel *lbl = [[UILabel alloc] init];
            lbl.font = [EBLabTheme monoMetricFontOfSize:11.5 weight:UIFontWeightMedium];
            lbl.textColor = [EBLabTheme inkPrimary];
            lbl.adjustsFontSizeToFitWidth = YES;
            lbl.minimumScaleFactor = 0.85;

            UIStackView *cell = [[UIStackView alloc] initWithArrangedSubviews:@[dot, lbl]];
            cell.axis = UILayoutConstraintAxisHorizontal;
            cell.spacing = 5.0;
            cell.alignment = UIStackViewAlignmentCenter;
            [_radarMetricDots addObject:dot];
            [_radarMetricLabels addObject:lbl];
            [row addArrangedSubview:cell];
        }
        [metricsGrid addArrangedSubview:row];
    }
    [_bottleRadarCard addSubview:metricsGrid];

    _stepScroll = [[UIScrollView alloc] init];
    _stepScroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _stepScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [sheetContent addSubview:_stepScroll];

    _stepContentStack = [[UIStackView alloc] init];
    _stepContentStack.axis = UILayoutConstraintAxisVertical;
    _stepContentStack.spacing = 8.0;
    _stepContentStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_stepScroll addSubview:_stepContentStack];

    _prevBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_prevBtn setTitle:@"上一步" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:_prevBtn primary:NO];
    [_prevBtn addTarget:self action:@selector(onTapPrev) forControlEvents:UIControlEventTouchUpInside];

    _nextBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_nextBtn setTitle:@"下一步" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:_nextBtn primary:YES];
    [_nextBtn addTarget:self action:@selector(onTapNext) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *btnRow = [[UIStackView alloc] initWithArrangedSubviews:@[_prevBtn, _nextBtn]];
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.spacing = 12.0;
    btnRow.distribution = UIStackViewDistributionFillEqually;
    btnRow.translatesAutoresizingMaskIntoConstraints = NO;
    [sheetContent addSubview:btnRow];

    // Adaptive 29% preview stage (1-tap expandable to 62%) leaves >55% of the screen for uncluttered options!
    _scnViewHeightConstraint = [_scnView.heightAnchor constraintEqualToAnchor:self.view.heightAnchor multiplier:0.29];
    _bottleRadarCardHeight = [_bottleRadarCard.heightAnchor constraintEqualToConstant:0.0];
    _scrollTopGap = [_stepScroll.topAnchor constraintEqualToAnchor:_bottleRadarCard.bottomAnchor constant:4.0];
    [NSLayoutConstraint activateConstraints:@[
        [_scnView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_scnView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_scnView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        _scnViewHeightConstraint,

        [stageToolbar.bottomAnchor constraintEqualToAnchor:sheet.topAnchor constant:-8],
        [stageToolbar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-14],

        [_sceneHintPill.centerYAnchor constraintEqualToAnchor:stageToolbar.centerYAnchor],
        [_sceneHintPill.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:14],
        [_sceneHintPill.trailingAnchor constraintLessThanOrEqualToAnchor:stageToolbar.leadingAnchor constant:-8],

        [_sceneHintLabel.topAnchor constraintEqualToAnchor:_sceneHintPill.contentView.topAnchor constant:3],
        [_sceneHintLabel.bottomAnchor constraintEqualToAnchor:_sceneHintPill.contentView.bottomAnchor constant:-3],
        [_sceneHintLabel.leadingAnchor constraintEqualToAnchor:_sceneHintPill.contentView.leadingAnchor constant:10],
        [_sceneHintLabel.trailingAnchor constraintEqualToAnchor:_sceneHintPill.contentView.trailingAnchor constant:-10],

        [sheet.topAnchor constraintEqualToAnchor:_scnView.bottomAnchor constant:-20],
        [sheet.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [sheet.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [sheet.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [progressRow.topAnchor constraintEqualToAnchor:sheetContent.topAnchor constant:12],
        [progressRow.leadingAnchor constraintEqualToAnchor:sheetContent.leadingAnchor constant:18],
        [progressRow.trailingAnchor constraintEqualToAnchor:sheetContent.trailingAnchor constant:-18],

        [headerRow.topAnchor constraintEqualToAnchor:progressRow.bottomAnchor constant:7],
        [headerRow.leadingAnchor constraintEqualToAnchor:sheetContent.leadingAnchor constant:18],
        [headerRow.trailingAnchor constraintEqualToAnchor:sheetContent.trailingAnchor constant:-18],

        [_bottleRadarCard.topAnchor constraintEqualToAnchor:headerRow.bottomAnchor constant:6],
        [_bottleRadarCard.leadingAnchor constraintEqualToAnchor:sheetContent.leadingAnchor constant:18],
        [_bottleRadarCard.trailingAnchor constraintEqualToAnchor:sheetContent.trailingAnchor constant:-18],
        _bottleRadarCardHeight,

        [_bottleRadarView.leadingAnchor constraintEqualToAnchor:_bottleRadarCard.leadingAnchor constant:8],
        [_bottleRadarView.topAnchor constraintEqualToAnchor:_bottleRadarCard.topAnchor constant:4],
        [_bottleRadarView.bottomAnchor constraintEqualToAnchor:_bottleRadarCard.bottomAnchor constant:-4],
        [_bottleRadarView.widthAnchor constraintEqualToConstant:136.0],

        [metricsGrid.leadingAnchor constraintEqualToAnchor:_bottleRadarView.trailingAnchor constant:8],
        [metricsGrid.trailingAnchor constraintEqualToAnchor:_bottleRadarCard.trailingAnchor constant:-12],
        [metricsGrid.centerYAnchor constraintEqualToAnchor:_bottleRadarCard.centerYAnchor],

        _scrollTopGap,
        [_stepScroll.leadingAnchor constraintEqualToAnchor:sheetContent.leadingAnchor],
        [_stepScroll.trailingAnchor constraintEqualToAnchor:sheetContent.trailingAnchor],
        [_stepScroll.bottomAnchor constraintEqualToAnchor:btnRow.topAnchor constant:-8],

        [_stepContentStack.topAnchor constraintEqualToAnchor:_stepScroll.contentLayoutGuide.topAnchor constant:2],
        [_stepContentStack.bottomAnchor constraintEqualToAnchor:_stepScroll.contentLayoutGuide.bottomAnchor constant:-14],
        [_stepContentStack.leadingAnchor constraintEqualToAnchor:_stepScroll.contentLayoutGuide.leadingAnchor constant:18],
        [_stepContentStack.trailingAnchor constraintEqualToAnchor:_stepScroll.contentLayoutGuide.trailingAnchor constant:-18],
        [_stepContentStack.widthAnchor constraintEqualToAnchor:_stepScroll.frameLayoutGuide.widthAnchor constant:-36],

        [btnRow.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],
        [btnRow.leadingAnchor constraintEqualToAnchor:sheetContent.leadingAnchor constant:18],
        [btnRow.trailingAnchor constraintEqualToAnchor:sheetContent.trailingAnchor constant:-18],
    ]];
}

- (void)setupPersistentScene {
    EBBottleConfig *cfg = [_vm buildConfig];
    _sceneBuilder = [[EBBottleSceneBuilder alloc] initWithConfig:cfg visualSeed:_previewVisualSeed];
    [_sceneBuilder setEnvironmentStyle:EBSceneEnvironmentCreation];
    _cameraController = [[EBBottleCameraController alloc] initWithScene:_sceneBuilder.scene
                                                                targetY:_sceneBuilder.bottleHeightM * 0.46f
                                                 enableMotionAndHaptics:NO];
    [_cameraController setDefaultDistance:0.50f];
    _scnView.scene = _sceneBuilder.scene;
    _scnView.pointOfView = _cameraController.cameraNode;
    [self refreshSceneHintText];
}

- (void)scheduleDebouncedPreviewUpdate {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performInPlacePreviewRebuild) object:nil];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performPlantsOnlySync) object:nil];
    [self performSelector:@selector(performInPlacePreviewRebuild) withObject:nil afterDelay:0.06];
}

- (void)performInPlacePreviewRebuild {
    if (!_sceneBuilder) { return; }
    [_sceneBuilder rebuildBottleContentsWithConfig:[_vm buildConfig] visualSeed:_previewVisualSeed];
    [_sceneBuilder highlightPlantAtIndex:(_uiPage == 1 ? _selectedPlacedIndex : -1)];
    [self refreshSceneHintText];
    [self refreshBottleRadarChart];
}

- (void)scheduleDebouncedPlantsOnlySync {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performPlantsOnlySync) object:nil];
    [self performSelector:@selector(performPlantsOnlySync) withObject:nil afterDelay:0.04];
}

- (void)performPlantsOnlySync {
    if (!_sceneBuilder) { return; }
    [_sceneBuilder syncPlantsOnlyWithConfig:[_vm buildConfig]];
    [_sceneBuilder highlightPlantAtIndex:(_uiPage == 1 ? _selectedPlacedIndex : -1)];
    [self refreshSceneHintText];
    [self refreshBottleRadarChart];
}

- (void)refreshBottleRadarChart {
    NSArray<NSString *> *titles = [_vm bottleRadarAxisTitles];
    NSArray<NSNumber *> *vals = [_vm bottleRadarValues];
    [_bottleRadarView configureWithAxisTitles:titles values:vals];

    for (NSUInteger i = 0; i < titles.count && i < vals.count && i < _radarMetricLabels.count; ++i) {
        NSInteger pct = (NSInteger)llround(vals[i].doubleValue * 100.0);
        _radarMetricLabels[i].text = [NSString stringWithFormat:@"%@ %ld", titles[i], (long)pct];
        UIColor *c = (pct >= 65) ? [EBLabTheme mossAccent] : ((pct >= 40) ? [EBLabTheme amberWarn] : [EBLabTheme rustDanger]);
        _radarMetricDots[i].backgroundColor = c;
    }

    NSInteger score = [_vm bottleRadarOverallScore];
    UIImageSymbolConfiguration *hexCfg = [UIImageSymbolConfiguration configurationWithPointSize:11.0 weight:UIImageSymbolWeightSemibold];
    [_radarToggleBtn setImage:[UIImage systemImageNamed:@"hexagon.fill" withConfiguration:hexCfg] forState:UIControlStateNormal];
    [_radarToggleBtn setTitle:[NSString stringWithFormat:@"六维 %ld %@", (long)score, (_radarExpanded ? @"▴" : @"▾")]
                     forState:UIControlStateNormal];

    _bottleRadarCard.hidden = !_radarExpanded;
    _bottleRadarCardHeight.constant = _radarExpanded ? 104.0 : 0.0;
    _scrollTopGap.constant = _radarExpanded ? 8.0 : 2.0;
}

- (void)onTapToggleBottleRadar {
    _radarExpanded = !_radarExpanded;
    [self refreshBottleRadarChart];
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:(reduceMotion ? 0.14 : 0.24)
                          delay:0
         usingSpringWithDamping:1.0
          initialSpringVelocity:0.25
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
        [self.view layoutIfNeeded];
    } completion:nil];
}

- (void)onTapShowStepGuide {
    NSArray *titles = @[
        @"容器与底床分层",
        @"基质配比与植栽",
        @"浇水、微动物与光温",
        @"封瓶守恒说明",
    ];
    NSArray *bodies = @[
        @"• 容积越大热惯性与气体缓冲越稳。\n• 陶粒排水层承接多余积水，防止根区缺氧发黑。\n• 活性炭吸附腐败初期的有机酸与硫化物。",
        @"• 赤玉土/河沙维持孔隙透气，腐叶土提供长期养分。\n• 留出叶缘缝隙减少贴壁冷凝起霉。\n• 种子培育会产生自然遮荫竞争。",
        @"• 初始浇水使孔隙饱水度 WFPS 落在 40%–55% 最稳。\n• 白跳虫清霉、鼠妇分解枯叶、蜗牛控草、拟蝎抑虫。\n• 窗台直晒易触发高温呼吸飙升。",
        @"• 封瓶后碳、氧、水严格遵循物理守恒。\n• 后续生根、冷凝与种群波动均由封闭反馈自然演化。",
    ];
    NSInteger idx = MAX(0, MIN(3, _uiPage));
    EBLabDialogController *dlg = [EBLabDialogController dialogWithTitle:titles[idx]
                                                                message:bodies[idx]
                                                                   tone:(_uiPage == 2 ? EBLabDialogToneWarning : EBLabDialogToneNeutral)
                                                             symbolName:@"book.pages"
                                                         preferredStyle:EBLabDialogStyleAlert];
    dlg.dismissesOnBackdropTap = YES;
    [dlg addAction:[EBLabDialogAction actionWithTitle:@"知道了" style:EBLabDialogActionStylePrimary handler:nil]];
    [dlg presentFromViewController:self animated:YES];
}

- (void)refreshSceneHintText {
    if (_uiPage == 1) {
        _sceneHintLabel.text = _plantDragMode ? @"拖曳土面移动选中植物" : @"单指旋转 · 双指缩放";
    } else {
        _sceneHintLabel.text = [NSString stringWithFormat:@"%.1fL · 植物 %ld 株 · 跳虫 %ld 只",
                                _vm.volumeL, (long)_vm.plants.count, (long)_vm.initSpringtails];
    }
    _sceneHintLabel.textColor = [EBLabTheme inkSecondary];
}

- (void)renderPageAnimated:(BOOL)animated forward:(BOOL)forward {
    NSArray *headers = @[
        @"1/4 · 瓶器与底床",
        @"2/4 · 基质与植物",
        @"3/4 · 水分与生态",
        @"4/4 · 命名与封瓶",
    ];

    for (NSInteger i = 0; i < (NSInteger)_stepProgressBars.count; ++i) {
        _stepProgressBars[i].backgroundColor = (i <= _uiPage) ? [EBLabTheme mossAccent] : [EBLabTheme hairlineColor];
    }

    _stepHeaderLabel.text = headers[_uiPage];
    [self refreshBottleRadarChart];

    if (!_stageExpanded) {
        CGFloat targetMult = 0.29;
        if (fabs(_scnViewHeightConstraint.multiplier - targetMult) > 0.01) {
            [self.view removeConstraint:_scnViewHeightConstraint];
            _scnViewHeightConstraint = [_scnView.heightAnchor constraintEqualToAnchor:self.view.heightAnchor multiplier:targetMult];
            _scnViewHeightConstraint.active = YES;
        }
    }

    for (UIView *v in _stepContentStack.arrangedSubviews) {
        [_stepContentStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }

    switch (_uiPage) {
        case 0: [self buildPage0BottleAndBase]; break;
        case 1: [self buildPage1SubstrateAndPlants]; break;
        case 2: [self buildPage2WaterFaunaLight]; break;
        default: [self buildPage3Seal]; break;
    }

    if (animated) { [EBLabTheme animatePageTurnInView:_stepScroll forward:forward]; }

    _prevBtn.enabled = (_uiPage > 0);
    _prevBtn.alpha = _prevBtn.enabled ? 1.0 : 0.45;
    [UIView performWithoutAnimation:^{
        [self->_nextBtn setTitle:(self->_uiPage == 3 ? @"封瓶放入书桌" : @"下一步") forState:UIControlStateNormal];
        [self->_nextBtn layoutIfNeeded];
    }];

    BOOL canGo = (_uiPage == 1) ? (_vm.plants.count > 0) : YES;
    _nextBtn.enabled = canGo;
    _nextBtn.alpha = canGo ? 1.0 : 0.50;
    if (_uiPage == 1) {
        _plantDragMode = YES;
        [self updateStageModePills];
        [_sceneBuilder highlightPlantAtIndex:_selectedPlacedIndex];
    } else {
        _plantDragMode = NO;
        [self updateStageModePills];
        [_sceneBuilder highlightPlantAtIndex:-1];
    }
    [self refreshSceneHintText];
}

- (void)updateStageModePills {
    _dragModeBtn.hidden = (_uiPage != 1);
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:12.0 weight:UIImageSymbolWeightMedium];
    if (_plantDragMode) {
        [_dragModeBtn setImage:[UIImage systemImageNamed:@"hand.draw" withConfiguration:cfg] forState:UIControlStateNormal];
        [_dragModeBtn setTitle:@"移动植物" forState:UIControlStateNormal];
        _dragModeBtn.backgroundColor = [EBLabTheme mossAccent];
        _dragModeBtn.tintColor = [UIColor whiteColor];
        [_dragModeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    } else {
        [_dragModeBtn setImage:[UIImage systemImageNamed:@"rotate.3d" withConfiguration:cfg] forState:UIControlStateNormal];
        [_dragModeBtn setTitle:@"旋转视角" forState:UIControlStateNormal];
        _dragModeBtn.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.90];
        _dragModeBtn.tintColor = [EBLabTheme inkPrimary];
        [_dragModeBtn setTitleColor:[EBLabTheme inkPrimary] forState:UIControlStateNormal];
    }
    NSString *zoomIcon = _stageExpanded ? @"arrow.down.right.and.arrow.up.left" : @"arrow.up.left.and.arrow.down.right";
    [_zoomStageBtn setImage:[UIImage systemImageNamed:zoomIcon withConfiguration:cfg] forState:UIControlStateNormal];
    [_zoomStageBtn setTitle:(_stageExpanded ? @"还原视窗" : @"放大预览") forState:UIControlStateNormal];
}

#pragma mark - Helpers

- (UILabel *)sectionLabel:(NSString *)text {
    UILabel *l = [[UILabel alloc] init];
    l.font = [EBLabTheme bodyMediumFontOfSize:13.5];
    l.textColor = [EBLabTheme inkPrimary];
    l.text = text;
    return l;
}

- (UIView *)switchRowWithTitle:(NSString *)title on:(BOOL)on selector:(SEL)sel {
    UILabel *lbl = [self sectionLabel:title];
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = on;
    sw.onTintColor = [EBLabTheme mossAccent];
    [sw addTarget:self action:sel forControlEvents:UIControlEventValueChanged];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[lbl, sw]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    return row;
}

- (UIView *)sliderRowWithTitle:(NSString *)title min:(float)min max:(float)max value:(float)value tag:(NSInteger)tag action:(SEL)sel outValueLabel:(UILabel **)outLabel outSlider:(UISlider **)outSlider {
    UILabel *titleLbl = [self sectionLabel:title];
    UILabel *valLbl = [[UILabel alloc] init];
    valLbl.font = [EBLabTheme monoMetricFontOfSize:13.0 weight:UIFontWeightSemibold];
    valLbl.textColor = [EBLabTheme mossAccent];
    valLbl.textAlignment = NSTextAlignmentRight;

    UIStackView *head = [[UIStackView alloc] initWithArrangedSubviews:@[titleLbl, valLbl]];
    head.axis = UILayoutConstraintAxisHorizontal;

    UISlider *slider = [[UISlider alloc] init];
    slider.minimumValue = min;
    slider.maximumValue = max;
    slider.value = value;
    slider.tag = tag;
    slider.tintColor = [EBLabTheme mossAccent];
    [slider addTarget:self action:sel forControlEvents:UIControlEventValueChanged];

    UIStackView *box = [[UIStackView alloc] initWithArrangedSubviews:@[head, slider]];
    box.axis = UILayoutConstraintAxisVertical;
    box.spacing = 4.0;
    if (outLabel) { *outLabel = valLbl; }
    if (outSlider) { *outSlider = slider; }
    return box;
}

#pragma mark - 4 Streamlined Pages

- (void)buildPage0BottleAndBase {
    // One-tap ecosystem quick presets (sets matched strata + soil + water defaults)
    _quickPresetButtons = [NSMutableArray arrayWithCapacity:3];
    UIStackView *presetRow = [[UIStackView alloc] init];
    presetRow.axis = UILayoutConstraintAxisHorizontal;
    presetRow.distribution = UIStackViewDistributionFillEqually;
    presetRow.spacing = 8.0;
    NSArray<NSString *> *presetTitles = @[@"均衡新手", @"雨林湿润", @"耐旱疏水"];
    for (NSInteger p = 0; p < 3; ++p) {
        BOOL activePreset = (_activeQuickPresetIndex == p);
        UIButton *pBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        pBtn.tag = p;
        [pBtn setTitle:presetTitles[p] forState:UIControlStateNormal];
        [EBLabTheme styleInkButton:pBtn primary:NO];
        pBtn.titleLabel.font = [EBLabTheme bodyMediumFontOfSize:12.5];
        pBtn.contentEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 8);
        pBtn.layer.cornerRadius = 10.0;
        if (activePreset) {
            pBtn.backgroundColor = [[EBLabTheme mossAccent] colorWithAlphaComponent:0.14];
            [pBtn setTitleColor:[EBLabTheme mossAccent] forState:UIControlStateNormal];
            pBtn.layer.borderWidth = 1.0;
            pBtn.layer.borderColor = [EBLabTheme mossAccent].CGColor;
        }
        [pBtn.heightAnchor constraintEqualToConstant:40.0].active = YES;
        [pBtn addTarget:self action:@selector(onTapQuickEcoPreset:) forControlEvents:UIControlEventTouchUpInside];
        [_quickPresetButtons addObject:pBtn];
        [presetRow addArrangedSubview:pBtn];
    }

    NSArray<NSString *> *shapeTitles = @[@"球形瓶", @"广口卡扣罐", @"水滴窄口瓶", @"药房钟罩瓶", @"锥形烧瓶", @"六棱几何瓶"];
    _shapeButtons = [NSMutableArray arrayWithCapacity:6];
    _shapeIconViews = [NSMutableArray arrayWithCapacity:6];
    _shapeTitleLabels = [NSMutableArray arrayWithCapacity:6];
    UIStackView *grid = [[UIStackView alloc] init];
    grid.axis = UILayoutConstraintAxisVertical;
    grid.spacing = 8.0;
    for (NSInteger row = 0; row < 2; ++row) {
        UIStackView *rowStack = [[UIStackView alloc] init];
        rowStack.axis = UILayoutConstraintAxisHorizontal;
        rowStack.distribution = UIStackViewDistributionFillEqually;
        rowStack.spacing = 8.0;
        for (NSInteger col = 0; col < 3; ++col) {
            NSInteger idx = row * 3 + col;
            BOOL selected = (_vm.bottleShape == idx);
            UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
            btn.tag = idx;
            btn.accessibilityLabel = shapeTitles[idx];
            [EBLabTheme styleInkButton:btn primary:selected];
            btn.layer.cornerRadius = 12.0;
            btn.contentEdgeInsets = UIEdgeInsetsZero;
            [btn addTarget:self action:@selector(onTapShapeButton:) forControlEvents:UIControlEventTouchUpInside];
            [btn.heightAnchor constraintEqualToConstant:58.0].active = YES;

            UIColor *fg = selected ? [UIColor colorWithRed:0.99 green:0.98 blue:0.95 alpha:1.0] : [EBLabTheme inkPrimary];
            UIImageView *iv = [[UIImageView alloc] initWithImage:[EBLabTheme bottleShapeSilhouetteIcon:idx
                                                                                                  size:CGSizeMake(28, 28)
                                                                                             tintColor:fg]];
            iv.contentMode = UIViewContentModeScaleAspectFit;
            iv.userInteractionEnabled = NO;
            [iv.widthAnchor constraintEqualToConstant:28.0].active = YES;
            [iv.heightAnchor constraintEqualToConstant:28.0].active = YES;

            UILabel *lbl = [[UILabel alloc] init];
            lbl.text = shapeTitles[idx];
            lbl.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
            lbl.textColor = fg;
            lbl.textAlignment = NSTextAlignmentCenter;
            lbl.adjustsFontSizeToFitWidth = YES;
            lbl.minimumScaleFactor = 0.82;
            lbl.userInteractionEnabled = NO;

            UIStackView *inner = [[UIStackView alloc] initWithArrangedSubviews:@[iv, lbl]];
            inner.axis = UILayoutConstraintAxisVertical;
            inner.alignment = UIStackViewAlignmentCenter;
            inner.spacing = 4.0;
            inner.userInteractionEnabled = NO;
            inner.translatesAutoresizingMaskIntoConstraints = NO;
            [btn addSubview:inner];
            [NSLayoutConstraint activateConstraints:@[
                [inner.centerXAnchor constraintEqualToAnchor:btn.centerXAnchor],
                [inner.centerYAnchor constraintEqualToAnchor:btn.centerYAnchor],
                [inner.leadingAnchor constraintGreaterThanOrEqualToAnchor:btn.leadingAnchor constant:4.0],
                [inner.trailingAnchor constraintLessThanOrEqualToAnchor:btn.trailingAnchor constant:-4.0],
            ]];

            [_shapeButtons addObject:btn];
            [_shapeIconViews addObject:iv];
            [_shapeTitleLabels addObject:lbl];
            [rowStack addArrangedSubview:btn];
        }
        [grid addArrangedSubview:rowStack];
    }

    NSInteger volIdx = (_vm.volumeL < 2.0) ? 0 : ((_vm.volumeL > 3.2) ? 2 : 1);
    UISegmentedControl *volSeg = [[UISegmentedControl alloc] initWithItems:@[@"迷你 1.5L", @"标准 2.5L", @"大型 4.0L"]];
    volSeg.selectedSegmentIndex = volIdx;
    [EBLabTheme configureCompactSegmentedControl:volSeg];
    [volSeg addTarget:self action:@selector(onVolumeChanged:) forControlEvents:UIControlEventValueChanged];

    UISegmentedControl *drainTypeSeg = [[UISegmentedControl alloc] initWithItems:@[@"无排水层", @"轻质陶粒", @"火山碎石"]];
    drainTypeSeg.selectedSegmentIndex = MIN(2, MAX(0, _vm.drainageType));
    [EBLabTheme configureCompactSegmentedControl:drainTypeSeg];
    [drainTypeSeg addTarget:self action:@selector(onDrainageTypeChanged:) forControlEvents:UIControlEventValueChanged];
    _drainTypeSeg = drainTypeSeg;

    EBStrataCrossSectionControl *strata = [[EBStrataCrossSectionControl alloc] init];
    strata.drainageCM = _vm.drainageThicknessCM;
    strata.charcoalCM = _vm.charcoalThicknessCM;
    strata.substrateCM = _vm.substrateThicknessCM;
    strata.drainageType = _vm.drainageType;
    [strata.heightAnchor constraintEqualToConstant:134.0].active = YES;
    [strata addTarget:self action:@selector(onStrataControlChanged:) forControlEvents:UIControlEventValueChanged];
    _strataControl = strata;

    UIButton *toggleExactBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [toggleExactBtn setTitle:(_showExactStrataSliders ? @"收起精确滑块" : @"精确滑块微调") forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:toggleExactBtn primary:NO];
    toggleExactBtn.titleLabel.font = [EBLabTheme bodyFontOfSize:12.5];
    [toggleExactBtn.heightAnchor constraintEqualToConstant:36.0].active = YES;
    [toggleExactBtn addTarget:self action:@selector(onTapToggleExactStrataSliders) forControlEvents:UIControlEventTouchUpInside];

    [_stepContentStack addArrangedSubview:[self sectionLabel:@"快捷预设"]];
    [_stepContentStack addArrangedSubview:presetRow];
    [_stepContentStack addArrangedSubview:[self sectionLabel:@"玻璃瓶型"]];
    [_stepContentStack addArrangedSubview:grid];
    [_stepContentStack addArrangedSubview:volSeg];
    [_stepContentStack addArrangedSubview:[self sectionLabel:@"底床分层（拖拽剖面）"]];
    [_stepContentStack addArrangedSubview:drainTypeSeg];
    [_stepContentStack addArrangedSubview:strata];
    [_stepContentStack addArrangedSubview:toggleExactBtn];

    _drainageSlider = nil;
    _drainageValueLabel = nil;
    _charcoalSlider = nil;
    _charcoalValueLabel = nil;
    _substrateThickSlider = nil;
    _substrateThickValueLabel = nil;

    if (_showExactStrataSliders) {
        UILabel *drainLbl = nil;
        UISlider *drainSl = nil;
        UIView *drainRow = [self sliderRowWithTitle:@"排水层厚度 (cm)" min:0.0f max:5.0f value:(float)_vm.drainageThicknessCM tag:0
                                             action:@selector(onDrainageThicknessChanged:) outValueLabel:&drainLbl outSlider:&drainSl];
        drainLbl.text = [NSString stringWithFormat:@"%.1f cm", _vm.drainageThicknessCM];
        _drainageSlider = drainSl;
        _drainageValueLabel = drainLbl;

        UILabel *charLbl = nil;
        UISlider *charSl = nil;
        UIView *charRow = [self sliderRowWithTitle:@"活性炭净水层 (cm)" min:0.0f max:2.5f value:(float)_vm.charcoalThicknessCM tag:0
                                            action:@selector(onCharcoalThicknessChanged:) outValueLabel:&charLbl outSlider:&charSl];
        charLbl.text = [NSString stringWithFormat:@"%.1f cm", _vm.charcoalThicknessCM];
        _charcoalSlider = charSl;
        _charcoalValueLabel = charLbl;

        UILabel *subThickLbl = nil;
        UISlider *subSl = nil;
        UIView *subThickRow = [self sliderRowWithTitle:@"种植基质厚度 (cm)" min:2.5f max:8.0f value:(float)_vm.substrateThicknessCM tag:0
                                                action:@selector(onSubstrateThicknessChanged:) outValueLabel:&subThickLbl outSlider:&subSl];
        subThickLbl.text = [NSString stringWithFormat:@"%.1f cm", _vm.substrateThicknessCM];
        _substrateThickSlider = subSl;
        _substrateThickValueLabel = subThickLbl;

        [_stepContentStack addArrangedSubview:drainRow];
        [_stepContentStack addArrangedSubview:charRow];
        [_stepContentStack addArrangedSubview:subThickRow];
    }
}

- (void)buildPage1SubstrateAndPlants {
    UISegmentedControl *subPreset = [[UISegmentedControl alloc] initWithItems:@[@"均衡通气", @"湿润雨林", @"疏水多颗粒"]];
    subPreset.selectedSegmentIndex = UISegmentedControlNoSegment;
    [EBLabTheme configureCompactSegmentedControl:subPreset];
    [subPreset addTarget:self action:@selector(onSubstratePreset:) forControlEvents:UIControlEventValueChanged];
    [_stepContentStack addArrangedSubview:subPreset];

    UIButton *advBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [advBtn setTitle:(_showAdvancedRadar ? @"收起配比 ▴" : @"基质微调 ▾") forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:advBtn primary:NO];
    advBtn.titleLabel.font = [EBLabTheme bodyMediumFontOfSize:12.5];
    [advBtn.heightAnchor constraintEqualToConstant:38.0].active = YES;
    [advBtn addTarget:self action:@selector(onTapToggleRadar) forControlEvents:UIControlEventTouchUpInside];

    UIButton *recBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [recBtn setTitle:@"一键推荐群落" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:recBtn primary:NO];
    recBtn.titleLabel.font = [EBLabTheme bodyMediumFontOfSize:12.5];
    [recBtn setTitleColor:[EBLabTheme mossAccent] forState:UIControlStateNormal];
    recBtn.layer.borderColor = [[EBLabTheme mossAccent] colorWithAlphaComponent:0.35].CGColor;
    [recBtn.heightAnchor constraintEqualToConstant:38.0].active = YES;
    [recBtn addTarget:self action:@selector(onTapApplyRecommendedPlants) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *quickToolRow = [[UIStackView alloc] initWithArrangedSubviews:@[advBtn, recBtn]];
    quickToolRow.axis = UILayoutConstraintAxisHorizontal;
    quickToolRow.distribution = UIStackViewDistributionFillEqually;
    quickToolRow.spacing = 8.0;
    [_stepContentStack addArrangedSubview:quickToolRow];

    if (_showAdvancedRadar) {
        _substrateSliders = [NSMutableArray array];
        _substrateValueLabels = [NSMutableArray array];
        NSArray<EBSubstrateSpec *> *specs = _vm.speciesRepository.substrates;
        for (NSInteger i = 0; i < (NSInteger)specs.count && i < 6; ++i) {
            UILabel *vLbl = nil;
            UISlider *sl = nil;
            double frac = _vm.substrateFracs[i].doubleValue;
            UIView *row = [self sliderRowWithTitle:specs[i].nameZH min:0.0f max:1.0f value:(float)frac tag:i
                                            action:@selector(onSubstrateSliderChanged:) outValueLabel:&vLbl outSlider:&sl];
            vLbl.text = [NSString stringWithFormat:@"%.0f%%", frac * 100.0];
            [_substrateSliders addObject:sl];
            [_substrateValueLabels addObject:vLbl];
            [_stepContentStack addArrangedSubview:row];
        }
    }

    UISegmentedControl *stageSeg = [[UISegmentedControl alloc] initWithItems:@[@"种子培育", @"幼苗移栽"]];
    stageSeg.selectedSegmentIndex = _vm.startFromSeeds ? 0 : 1;
    [EBLabTheme configureCompactSegmentedControl:stageSeg];
    [stageSeg addTarget:self action:@selector(onPlantStartStageChanged:) forControlEvents:UIControlEventValueChanged];
    [_stepContentStack addArrangedSubview:stageSeg];

    [_stepContentStack addArrangedSubview:[self sectionLabel:(_vm.startFromSeeds ? @"点击播种" : @"点击移栽")]];

    NSArray<EBPlantSpecies *> *allSpecies = _vm.speciesRepository.plantSpecies;
    UIStackView *gridStack = [[UIStackView alloc] init];
    gridStack.axis = UILayoutConstraintAxisVertical;
    gridStack.spacing = 8.0;

    UIStackView *curRow = nil;
    for (NSUInteger sIdx = 0; sIdx < allSpecies.count; ++sIdx) {
        if (sIdx % 2 == 0) {
            curRow = [[UIStackView alloc] init];
            curRow.axis = UILayoutConstraintAxisHorizontal;
            curRow.spacing = 8.0;
            curRow.distribution = UIStackViewDistributionFillEqually;
            [gridStack addArrangedSubview:curRow];
        }
        EBPlantSpecies *sp = allSpecies[sIdx];
        BOOL unlocked = [_vm isSpeciesUnlocked:sp.code];
        NSInteger cCount = unlocked ? [_vm availableCuttingCountForSpeciesCode:sp.code] : 0;
        NSInteger placedCount = [_vm placedCountForSpeciesCode:sp.code];

        UIButton *card = [UIButton buttonWithType:UIButtonTypeSystem];
        card.backgroundColor = !unlocked
            ? [EBLabTheme surfaceSunken]
            : ((placedCount > 0 || cCount > 0) ? [[EBLabTheme mossAccent] colorWithAlphaComponent:0.11] : [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.92]);
        card.layer.cornerRadius = [EBLabTheme radiusMedium];
        card.layer.cornerCurve = kCACornerCurveContinuous;
        card.layer.borderWidth = unlocked ? (placedCount > 0 ? 1.0 : 0.75) : 0.0;
        card.layer.borderColor = (placedCount > 0 ? [EBLabTheme mossAccent] : (cCount > 0 ? [[EBLabTheme mossAccent] colorWithAlphaComponent:0.45] : [EBLabTheme hairlineColor])).CGColor;
        [card.heightAnchor constraintEqualToConstant:48.0].active = YES;
        card.tag = sp.code;
        [card addTarget:self action:@selector(onTapAddSpecies:) forControlEvents:UIControlEventTouchUpInside];
        if (unlocked) {
            [EBLabTheme attachPressFeedbackToButton:card];
        }

        UIImage *emblem = [EBLabTheme botanicalIconForSpeciesCode:sp.code
                                                         isAnimal:NO
                                                             size:CGSizeMake(22.0, 22.0)
                                                        tintColor:(unlocked ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted])];
        UIImageView *iconView = [[UIImageView alloc] initWithImage:[emblem imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]];
        iconView.contentMode = UIViewContentModeScaleAspectFit;
        iconView.userInteractionEnabled = NO;
        iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [iconView.widthAnchor constraintEqualToConstant:22.0].active = YES;
        [iconView.heightAnchor constraintEqualToConstant:22.0].active = YES;

        UILabel *nameLbl = [[UILabel alloc] init];
        nameLbl.font = [EBLabTheme bodyMediumFontOfSize:13.0];
        nameLbl.textColor = unlocked ? [EBLabTheme inkPrimary] : [EBLabTheme inkMuted];
        nameLbl.text = sp.nameZH ?: @"植物";
        nameLbl.adjustsFontSizeToFitWidth = YES;
        nameLbl.minimumScaleFactor = 0.82;
        nameLbl.userInteractionEnabled = NO;

        NSString *subText = !unlocked
            ? @"未解锁"
            : (cCount > 0 ? [NSString stringWithFormat:@"插穗×%ld", (long)cCount]
                          : (sp.isMoss ? @"匍匐苔藓" : (_vm.startFromSeeds ? @"点击播种" : @"点击移栽")));
        UILabel *subLbl = [[UILabel alloc] init];
        subLbl.font = [EBLabTheme bodyFontOfSize:10.5];
        subLbl.textColor = (unlocked && cCount > 0) ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted];
        subLbl.text = subText;
        subLbl.userInteractionEnabled = NO;

        UIStackView *txtStack = [[UIStackView alloc] initWithArrangedSubviews:@[nameLbl, subLbl]];
        txtStack.axis = UILayoutConstraintAxisVertical;
        txtStack.spacing = 1.5;
        txtStack.userInteractionEnabled = NO;
        [txtStack setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

        UILabel *countBadge = [[UILabel alloc] init];
        countBadge.font = [EBLabTheme monoMetricFontOfSize:11.0 weight:UIFontWeightSemibold];
        countBadge.textAlignment = NSTextAlignmentCenter;
        countBadge.layer.cornerRadius = 9.0;
        countBadge.layer.masksToBounds = YES;
        countBadge.userInteractionEnabled = NO;
        if (!unlocked) {
            countBadge.hidden = YES;
        } else if (placedCount > 0) {
            countBadge.text = [NSString stringWithFormat:@"×%ld", (long)placedCount];
            countBadge.textColor = [UIColor whiteColor];
            countBadge.backgroundColor = [EBLabTheme mossAccent];
        } else {
            countBadge.text = @"0";
            countBadge.textColor = [EBLabTheme inkMuted];
            countBadge.backgroundColor = [EBLabTheme surfaceSunken];
        }
        [countBadge setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [countBadge.widthAnchor constraintGreaterThanOrEqualToConstant:22.0].active = YES;
        [countBadge.heightAnchor constraintEqualToConstant:18.0].active = YES;

        UIStackView *inner = [[UIStackView alloc] initWithArrangedSubviews:@[iconView, txtStack, countBadge]];
        inner.axis = UILayoutConstraintAxisHorizontal;
        inner.alignment = UIStackViewAlignmentCenter;
        inner.spacing = 6.0;
        inner.userInteractionEnabled = NO;
        inner.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:inner];
        [NSLayoutConstraint activateConstraints:@[
            [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:9],
            [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-8],
            [inner.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        ]];
        [curRow addArrangedSubview:card];
    }
    if (allSpecies.count % 2 == 1 && curRow) {
        UIView *spacer = [[UIView alloc] init];
        [curRow addArrangedSubview:spacer];
    }
    [_stepContentStack addArrangedSubview:gridStack];

    if (_vm.plants.count > 0) {
        UILabel *placedTitle = [[UILabel alloc] init];
        placedTitle.font = [EBLabTheme bodyFontOfSize:11.5];
        placedTitle.textColor = [EBLabTheme inkMuted];
        placedTitle.text = @"已放置（点选高亮，点 ✕ 移除）";
        [_stepContentStack addArrangedSubview:placedTitle];

        UIScrollView *chipScroll = [[UIScrollView alloc] init];
        chipScroll.showsHorizontalScrollIndicator = NO;
        [chipScroll.heightAnchor constraintEqualToConstant:36.0].active = YES;
        UIStackView *chipRow = [[UIStackView alloc] init];
        chipRow.axis = UILayoutConstraintAxisHorizontal;
        chipRow.spacing = 8.0;
        chipRow.translatesAutoresizingMaskIntoConstraints = NO;
        [chipScroll addSubview:chipRow];
        [NSLayoutConstraint activateConstraints:@[
            [chipRow.topAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.topAnchor],
            [chipRow.bottomAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.bottomAnchor],
            [chipRow.leadingAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.leadingAnchor],
            [chipRow.trailingAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.trailingAnchor],
            [chipRow.heightAnchor constraintEqualToAnchor:chipScroll.frameLayoutGuide.heightAnchor],
        ]];

        UIImageSymbolConfiguration *rmCfg = [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightMedium];
        for (NSInteger i = 0; i < (NSInteger)_vm.plants.count; ++i) {
            EBMutablePlantPlacement *pl = _vm.plants[i];
            EBPlantSpecies *sp = [_vm.speciesRepository plantSpeciesWithCode:pl.speciesCode];
            BOOL sel = (i == _selectedPlacedIndex);

            UIView *chip = [[UIView alloc] init];
            chip.backgroundColor = sel ? [[EBLabTheme mossAccent] colorWithAlphaComponent:0.14] : [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.84];
            chip.layer.cornerRadius = [EBLabTheme radiusSmall];
            chip.layer.cornerCurve = kCACornerCurveContinuous;
            chip.layer.borderWidth = sel ? 1.0 : 0.0;
            chip.layer.borderColor = [EBLabTheme mossAccent].CGColor;
            [chip.heightAnchor constraintEqualToConstant:38.0].active = YES;

            UIButton *selBtn = [UIButton buttonWithType:UIButtonTypeSystem];
            [selBtn setTitle:[NSString stringWithFormat:@"%@#%ld %@",
                              (pl.fromCutting ? @"★ " : @""),
                              (long)i + 1, sp.nameZH ?: @"植物"]
                    forState:UIControlStateNormal];
            selBtn.titleLabel.font = sel ? [EBLabTheme bodyMediumFontOfSize:12.5] : [EBLabTheme bodyFontOfSize:12.5];
            [selBtn setTitleColor:(sel ? [EBLabTheme mossAccent] : [EBLabTheme inkPrimary]) forState:UIControlStateNormal];
            selBtn.contentEdgeInsets = UIEdgeInsetsMake(0, 10, 0, 4);
            selBtn.tag = i;
            [selBtn addTarget:self action:@selector(onTapSelectPlacedPlant:) forControlEvents:UIControlEventTouchUpInside];
            selBtn.translatesAutoresizingMaskIntoConstraints = NO;

            UIButton *rmBtn = [UIButton buttonWithType:UIButtonTypeSystem];
            [rmBtn setImage:[UIImage systemImageNamed:@"xmark.circle.fill" withConfiguration:rmCfg] forState:UIControlStateNormal];
            rmBtn.tintColor = sel ? [EBLabTheme rustDanger] : [EBLabTheme inkMuted];
            rmBtn.accessibilityLabel = [NSString stringWithFormat:@"移除 %@", sp.nameZH ?: @"植物"];
            rmBtn.tag = i;
            [rmBtn addTarget:self action:@selector(onTapRemovePlacedPlant:) forControlEvents:UIControlEventTouchUpInside];
            rmBtn.translatesAutoresizingMaskIntoConstraints = NO;

            [chip addSubview:selBtn];
            [chip addSubview:rmBtn];
            [NSLayoutConstraint activateConstraints:@[
                [selBtn.leadingAnchor constraintEqualToAnchor:chip.leadingAnchor],
                [selBtn.topAnchor constraintEqualToAnchor:chip.topAnchor],
                [selBtn.bottomAnchor constraintEqualToAnchor:chip.bottomAnchor],
                [rmBtn.leadingAnchor constraintEqualToAnchor:selBtn.trailingAnchor],
                [rmBtn.trailingAnchor constraintEqualToAnchor:chip.trailingAnchor constant:-4],
                [rmBtn.topAnchor constraintEqualToAnchor:chip.topAnchor],
                [rmBtn.bottomAnchor constraintEqualToAnchor:chip.bottomAnchor],
                [rmBtn.widthAnchor constraintEqualToConstant:32.0],
            ]];
            [chipRow addArrangedSubview:chip];
        }
        [_stepContentStack addArrangedSubview:chipScroll];

        // Precision XY Position Fine-Tuning Bar (no scene rebuild, rocks/wood stay fixed)
        NSInteger selIdx = MAX(0, MIN(_selectedPlacedIndex, (NSInteger)_vm.plants.count - 1));
        EBMutablePlantPlacement *selPl = _vm.plants[selIdx];
        EBPlantSpecies *selSp = [_vm.speciesRepository plantSpeciesWithCode:selPl.speciesCode];

        UIView *nudgeBox = [[UIView alloc] init];
        nudgeBox.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.86];
        nudgeBox.layer.cornerRadius = [EBLabTheme radiusMedium];
        nudgeBox.layer.cornerCurve = kCACornerCurveContinuous;
        nudgeBox.layer.borderWidth = 0.5;
        nudgeBox.layer.borderColor = [EBLabTheme hairlineColor].CGColor;

        _nudgeCoordLabel = [[UILabel alloc] init];
        _nudgeCoordLabel.font = [EBLabTheme bodyMediumFontOfSize:12.0];
        _nudgeCoordLabel.textColor = [EBLabTheme inkPrimary];
        _nudgeCoordLabel.text = [NSString stringWithFormat:@"#%ld %@",
                                 (long)selIdx + 1, selSp.nameZH ?: @"植物"];
        [_nudgeCoordLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

        NSArray *dirIcons = @[@"arrow.left", @"arrow.right", @"arrow.up", @"arrow.down"];
        UIStackView *nudgeBtns = [[UIStackView alloc] init];
        nudgeBtns.axis = UILayoutConstraintAxisHorizontal;
        nudgeBtns.spacing = 6.0;
        nudgeBtns.distribution = UIStackViewDistributionFillEqually;
        UIImageSymbolConfiguration *dirCfg = [UIImageSymbolConfiguration configurationWithPointSize:12.5 weight:UIImageSymbolWeightMedium];
        for (NSInteger d = 0; d < 4; ++d) {
            UIButton *db = [UIButton buttonWithType:UIButtonTypeSystem];
            [db setImage:[UIImage systemImageNamed:dirIcons[d] withConfiguration:dirCfg] forState:UIControlStateNormal];
            [EBLabTheme styleInkButton:db primary:NO];
            db.contentEdgeInsets = UIEdgeInsetsZero;
            [db.widthAnchor constraintEqualToConstant:36.0].active = YES;
            [db.heightAnchor constraintEqualToConstant:32.0].active = YES;
            db.tag = d;
            [db addTarget:self action:@selector(onTapNudgeSelectedPlant:) forControlEvents:UIControlEventTouchUpInside];
            [nudgeBtns addArrangedSubview:db];
        }

        UIStackView *nudgeInner = [[UIStackView alloc] initWithArrangedSubviews:@[_nudgeCoordLabel, nudgeBtns]];
        nudgeInner.axis = UILayoutConstraintAxisHorizontal;
        nudgeInner.alignment = UIStackViewAlignmentCenter;
        nudgeInner.spacing = 8.0;
        nudgeInner.translatesAutoresizingMaskIntoConstraints = NO;
        [nudgeBox addSubview:nudgeInner];
        [NSLayoutConstraint activateConstraints:@[
            [nudgeInner.topAnchor constraintEqualToAnchor:nudgeBox.topAnchor constant:7],
            [nudgeInner.bottomAnchor constraintEqualToAnchor:nudgeBox.bottomAnchor constant:-7],
            [nudgeInner.leadingAnchor constraintEqualToAnchor:nudgeBox.leadingAnchor constant:12],
            [nudgeInner.trailingAnchor constraintEqualToAnchor:nudgeBox.trailingAnchor constant:-10],
        ]];
        [_stepContentStack addArrangedSubview:nudgeBox];
    }

    NSArray<NSString *> *compat = _vm.compatibilityNotices;
    if (compat.count > 0) {
        UIView *compatBox = [[UIView alloc] init];
        compatBox.backgroundColor = [EBLabTheme surfaceSunken];
        compatBox.layer.cornerRadius = [EBLabTheme radiusMedium];
        compatBox.layer.cornerCurve = kCACornerCurveContinuous;

        UILabel *compatLbl = [[UILabel alloc] init];
        compatLbl.numberOfLines = 0;
        compatLbl.attributedText = [EBLabTheme attributedBodyText:[compat componentsJoinedByString:@"\n"]
                                                         fontSize:11.5
                                                            color:[EBLabTheme inkSecondary]
                                                      lineSpacing:3.5];
        compatLbl.translatesAutoresizingMaskIntoConstraints = NO;
        [compatBox addSubview:compatLbl];
        [NSLayoutConstraint activateConstraints:@[
            [compatLbl.topAnchor constraintEqualToAnchor:compatBox.topAnchor constant:9],
            [compatLbl.bottomAnchor constraintEqualToAnchor:compatBox.bottomAnchor constant:-9],
            [compatLbl.leadingAnchor constraintEqualToAnchor:compatBox.leadingAnchor constant:12],
            [compatLbl.trailingAnchor constraintEqualToAnchor:compatBox.trailingAnchor constant:-12],
        ]];
        [_stepContentStack addArrangedSubview:compatBox];
    }
}

- (UIView *)lockedFaunaCardWithText:(NSString *)text {
    UIView *lockBox = [[UIView alloc] init];
    lockBox.backgroundColor = [EBLabTheme surfaceSunken];
    lockBox.layer.cornerRadius = [EBLabTheme radiusMedium];
    UILabel *lockLbl = [[UILabel alloc] init];
    lockLbl.numberOfLines = 0;
    lockLbl.attributedText = [EBLabTheme attributedBodyText:text
                                                   fontSize:11.5
                                                      color:[EBLabTheme inkMuted]
                                                lineSpacing:3.0];
    lockLbl.translatesAutoresizingMaskIntoConstraints = NO;
    [lockBox addSubview:lockLbl];
    [NSLayoutConstraint activateConstraints:@[
        [lockLbl.topAnchor constraintEqualToAnchor:lockBox.topAnchor constant:8],
        [lockLbl.bottomAnchor constraintEqualToAnchor:lockBox.bottomAnchor constant:-8],
        [lockLbl.leadingAnchor constraintEqualToAnchor:lockBox.leadingAnchor constant:12],
        [lockLbl.trailingAnchor constraintEqualToAnchor:lockBox.trailingAnchor constant:-12],
    ]];
    return lockBox;
}

- (void)buildPage2WaterFaunaLight {
    UILabel *wLbl = nil;
    UIView *wRow = [self sliderRowWithTitle:@"初始浇水" min:100 max:650 value:(float)_vm.initialWaterML tag:0
                                     action:@selector(onWaterChanged:) outValueLabel:&wLbl outSlider:nil];
    wLbl.text = [NSString stringWithFormat:@"%.0f mL", _vm.initialWaterML];

    _waterWFPSLabel = [[UILabel alloc] init];
    _waterWFPSLabel.font = [EBLabTheme monoMetricFontOfSize:12.0 weight:UIFontWeightMedium];
    [self refreshWaterWFPSLabel];

    UILabel *spLbl = nil;
    UIView *spRow = [self sliderRowWithTitle:@"白跳虫 · 抑霉" min:0 max:80 value:(float)_vm.initSpringtails tag:0
                                      action:@selector(onSpringtailChanged:) outValueLabel:&spLbl outSlider:nil];
    spLbl.text = [NSString stringWithFormat:@"%ld 只", (long)_vm.initSpringtails];

    UIView *isoSection = nil;
    if ([_vm isIsopodUnlocked]) {
        UILabel *isoLbl = nil;
        isoSection = [self sliderRowWithTitle:@"白鼠妇 · 分解" min:0 max:20 value:(float)_vm.initIsopods tag:0
                                       action:@selector(onIsopodChanged:) outValueLabel:&isoLbl outSlider:nil];
        isoLbl.text = [NSString stringWithFormat:@"%ld 只", (long)_vm.initIsopods];
    } else {
        isoSection = [self lockedFaunaCardWithText:[NSString stringWithFormat:@"白鼠妇（%@）", _vm.isopodUnlockHint]];
    }

    UIView *snailSection = nil;
    if ([_vm isSnailUnlocked]) {
        UILabel *snLbl = nil;
        snailSection = [self sliderRowWithTitle:@"琥珀蜗牛 · 植食" min:0 max:10 value:(float)_vm.initSnails tag:0
                                         action:@selector(onSnailChanged:) outValueLabel:&snLbl outSlider:nil];
        snLbl.text = [NSString stringWithFormat:@"%ld 只", (long)_vm.initSnails];
    } else {
        snailSection = [self lockedFaunaCardWithText:[NSString stringWithFormat:@"琥珀蜗牛（%@）", _vm.snailUnlockHint]];
    }

    UIView *predSection = nil;
    if ([_vm isPredatorUnlocked]) {
        UILabel *prLbl = nil;
        predSection = [self sliderRowWithTitle:@"热带拟蝎 · 捕食" min:0 max:6 value:(float)_vm.initPredators tag:0
                                        action:@selector(onPredatorChanged:) outValueLabel:&prLbl outSlider:nil];
        prLbl.text = [NSString stringWithFormat:@"%ld 只", (long)_vm.initPredators];
    } else {
        predSection = [self lockedFaunaCardWithText:[NSString stringWithFormat:@"热带拟蝎（%@）", _vm.predatorUnlockHint]];
    }

    _foodWebHintLabel = [[UILabel alloc] init];
    _foodWebHintLabel.numberOfLines = 0;
    [self refreshFoodWebHintLabel];

    UISegmentedControl *slotSeg = [[UISegmentedControl alloc] initWithItems:@[@"窗散射", @"植物灯", @"窗直晒", @"架柔光", @"背光"]];
    slotSeg.selectedSegmentIndex = _vm.deskSlot;
    [EBLabTheme configureCompactSegmentedControl:slotSeg];
    [slotSeg addTarget:self action:@selector(onDeskSlotChanged:) forControlEvents:UIControlEventValueChanged];

    _tempValueLabel = [self sectionLabel:[NSString stringWithFormat:@"室温 %.0f °C", _vm.ambientTempC]];
    UIStepper *tempStep = [[UIStepper alloc] init];
    tempStep.minimumValue = 16.0;
    tempStep.maximumValue = 30.0;
    tempStep.stepValue = 1.0;
    tempStep.value = _vm.ambientTempC;
    [tempStep addTarget:self action:@selector(onTempStepChanged:) forControlEvents:UIControlEventValueChanged];
    UIStackView *tempRow = [[UIStackView alloc] initWithArrangedSubviews:@[_tempValueLabel, tempStep]];
    tempRow.axis = UILayoutConstraintAxisHorizontal;
    tempRow.alignment = UIStackViewAlignmentCenter;

    [_stepContentStack addArrangedSubview:wRow];
    [_stepContentStack addArrangedSubview:_waterWFPSLabel];
    [_stepContentStack addArrangedSubview:spRow];
    [_stepContentStack addArrangedSubview:isoSection];
    [_stepContentStack addArrangedSubview:snailSection];
    [_stepContentStack addArrangedSubview:predSection];
    [_stepContentStack addArrangedSubview:_foodWebHintLabel];
    [_stepContentStack addArrangedSubview:[self sectionLabel:@"书桌光照与室温"]];
    [_stepContentStack addArrangedSubview:slotSeg];
    [_stepContentStack addArrangedSubview:tempRow];
}

- (UIView *)summaryTileWithTitle:(NSString *)title value:(NSString *)value {
    UIView *tile = [[UIView alloc] init];
    tile.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.92];
    tile.layer.cornerRadius = [EBLabTheme radiusMedium];
    tile.layer.cornerCurve = kCACornerCurveContinuous;
    tile.layer.borderWidth = 0.5;
    tile.layer.borderColor = [EBLabTheme hairlineColor].CGColor;

    UILabel *t = [[UILabel alloc] init];
    t.font = [EBLabTheme bodyFontOfSize:11.0];
    t.textColor = [EBLabTheme inkMuted];
    t.text = title;

    UILabel *v = [[UILabel alloc] init];
    v.font = [EBLabTheme monoMetricFontOfSize:13.0 weight:UIFontWeightSemibold];
    v.textColor = [EBLabTheme inkPrimary];
    v.numberOfLines = 2;
    v.text = value;

    UIStackView *col = [[UIStackView alloc] initWithArrangedSubviews:@[t, v]];
    col.axis = UILayoutConstraintAxisVertical;
    col.spacing = 3.0;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    [tile addSubview:col];
    [NSLayoutConstraint activateConstraints:@[
        [col.topAnchor constraintEqualToAnchor:tile.topAnchor constant:9],
        [col.bottomAnchor constraintEqualToAnchor:tile.bottomAnchor constant:-9],
        [col.leadingAnchor constraintEqualToAnchor:tile.leadingAnchor constant:11],
        [col.trailingAnchor constraintEqualToAnchor:tile.trailingAnchor constant:-11],
    ]];
    return tile;
}

- (void)buildPage3Seal {
    UITextField *nameField = [[UITextField alloc] init];
    nameField.text = _vm.bottleName;
    nameField.placeholder = @"输入生态瓶名称";
    nameField.font = [EBLabTheme serifTitleFontOfSize:16.0];
    nameField.textColor = [EBLabTheme inkPrimary];
    nameField.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.92];
    nameField.layer.cornerRadius = [EBLabTheme radiusMedium];
    nameField.layer.cornerCurve = kCACornerCurveContinuous;
    nameField.layer.borderWidth = 0.5;
    nameField.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    nameField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 44)];
    nameField.leftViewMode = UITextFieldViewModeAlways;
    nameField.delegate = self;
    [nameField addTarget:self action:@selector(onNameChanged:) forControlEvents:UIControlEventEditingChanged];
    [nameField.heightAnchor constraintEqualToConstant:44.0].active = YES;

    NSArray *shapeNames = @[@"球形瓶", @"广口罐", @"水滴瓶", @"钟罩瓶", @"烧瓶", @"六棱瓶"];
    NSArray *lightNames = @[@"植物灯", @"窗散射", @"窗直晒", @"背光"];

    UIView *t1 = [self summaryTileWithTitle:@"瓶器与底床"
                                      value:[NSString stringWithFormat:@"%@ %.1fL\n排%.1f·炭%.1f·土%.1fcm",
                                             shapeNames[MIN(5, MAX(0, _vm.bottleShape))], _vm.volumeL,
                                             _vm.drainageThicknessCM, _vm.charcoalThicknessCM, _vm.substrateThicknessCM]];
    UIView *t2 = [self summaryTileWithTitle:@"植物与微动物"
                                      value:[NSString stringWithFormat:@"植物 %ld 株%@\n跳%ld·鼠%ld·蜗%ld·蝎%ld",
                                             (long)_vm.plants.count,
                                             (_vm.projectedGeneration > 0 ? [NSString stringWithFormat:@" · F%ld", (long)_vm.projectedGeneration] : @""),
                                             (long)_vm.initSpringtails, (long)_vm.initIsopods,
                                             (long)_vm.initSnails, (long)_vm.initPredators]];
    UIView *t3 = [self summaryTileWithTitle:@"初始浇水"
                                      value:[NSString stringWithFormat:@"%.0f mL\nWFPS %.0f%%",
                                             _vm.initialWaterML, _vm.estimatedWFPSPercent]];
    UIView *t4 = [self summaryTileWithTitle:@"光照与室温"
                                      value:[NSString stringWithFormat:@"%@ · %.0f μmol\n室温 %.0f °C",
                                             lightNames[MIN(3, MAX(0, (NSInteger)_vm.lightPos))],
                                             _vm.lightIntensityUmol, _vm.ambientTempC]];

    UIStackView *r1 = [[UIStackView alloc] initWithArrangedSubviews:@[t1, t2]];
    r1.axis = UILayoutConstraintAxisHorizontal;
    r1.distribution = UIStackViewDistributionFillEqually;
    r1.spacing = 8.0;
    UIStackView *r2 = [[UIStackView alloc] initWithArrangedSubviews:@[t3, t4]];
    r2.axis = UILayoutConstraintAxisHorizontal;
    r2.distribution = UIStackViewDistributionFillEqually;
    r2.spacing = 8.0;

    [_stepContentStack addArrangedSubview:[self sectionLabel:@"瓶签命名"]];
    [_stepContentStack addArrangedSubview:nameField];
    [_stepContentStack addArrangedSubview:r1];
    [_stepContentStack addArrangedSubview:r2];

    NSMutableArray<NSString *> *warns = [NSMutableArray array];
    for (NSString *w in _vm.compatibilityNotices) {
        if ([w hasPrefix:@"⚠"]) { [warns addObject:w]; }
    }
    if (warns.count > 0) {
        UIView *warnBox = [[UIView alloc] init];
        warnBox.backgroundColor = [[EBLabTheme amberWarn] colorWithAlphaComponent:0.10];
        warnBox.layer.cornerRadius = [EBLabTheme radiusMedium];
        warnBox.layer.cornerCurve = kCACornerCurveContinuous;
        UILabel *wl = [[UILabel alloc] init];
        wl.numberOfLines = 0;
        wl.attributedText = [EBLabTheme attributedBodyText:[warns componentsJoinedByString:@"\n"]
                                                  fontSize:11.5
                                                     color:[EBLabTheme amberWarn]
                                               lineSpacing:3.0];
        wl.translatesAutoresizingMaskIntoConstraints = NO;
        [warnBox addSubview:wl];
        [NSLayoutConstraint activateConstraints:@[
            [wl.topAnchor constraintEqualToAnchor:warnBox.topAnchor constant:8],
            [wl.bottomAnchor constraintEqualToAnchor:warnBox.bottomAnchor constant:-8],
            [wl.leadingAnchor constraintEqualToAnchor:warnBox.leadingAnchor constant:12],
            [wl.trailingAnchor constraintEqualToAnchor:warnBox.trailingAnchor constant:-12],
        ]];
        [_stepContentStack addArrangedSubview:warnBox];
    }
}

- (void)refreshWaterWFPSLabel {
    double wfps = _vm.estimatedWFPSPercent;
    if (wfps > 68.0) {
        _waterWFPSLabel.textColor = [EBLabTheme rustDanger];
        _waterWFPSLabel.text = [NSString stringWithFormat:@"WFPS %.0f%% · 偏涝（易厌氧）", wfps];
    } else if (wfps < 30.0) {
        _waterWFPSLabel.textColor = [EBLabTheme amberWarn];
        _waterWFPSLabel.text = [NSString stringWithFormat:@"WFPS %.0f%% · 偏干", wfps];
    } else {
        _waterWFPSLabel.textColor = [EBLabTheme mossAccent];
        _waterWFPSLabel.text = [NSString stringWithFormat:@"WFPS %.0f%% · 适宜（40–60%%）", wfps];
    }
}

#pragma mark - Scene Tap/Drag Planting & Pinch/Expand

- (void)onTapToggleStageZoom {
    _stageExpanded = !_stageExpanded;
    [self.view removeConstraint:_scnViewHeightConstraint];
    _scnViewHeightConstraint = [_scnView.heightAnchor constraintEqualToAnchor:self.view.heightAnchor
                                                                   multiplier:(_stageExpanded ? 0.62 : 0.29)];
    _scnViewHeightConstraint.active = YES;
    [self updateStageModePills];
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:(reduceMotion ? 0.14 : 0.28)
                          delay:0
         usingSpringWithDamping:1.0
          initialSpringVelocity:0.25
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
        [self.view layoutIfNeeded];
    } completion:nil];
    if (_stageExpanded) {
        [_cameraController setCameraOrbitPitch:(_uiPage == 1 ? 0.54f : 0.28f) distance:(_uiPage == 1 ? 0.40f : 0.48f) animated:YES];
    } else {
        [_cameraController setCameraOrbitPitch:0.24f distance:0.50f animated:YES];
    }
}

- (void)onTapToggleDragMode {
    _plantDragMode = !_plantDragMode;
    [self updateStageModePills];
    _sceneHintLabel.text = _plantDragMode ? @"直接拖曳土面移动选中植物 · 双指可缩放" : @"单指滑动旋转瓶身 · 双指捏合缩放";
}

- (void)soilCoordinatesFromTouchPoint:(CGPoint)pt outXCM:(double *)outX outYCM:(double *)outY {
    double limit = _vm.innerRadiusCM * 0.72;
    SCNVector3 p0 = [_scnView unprojectPoint:SCNVector3Make((float)pt.x, (float)pt.y, 0.0f)];
    SCNVector3 p1 = [_scnView unprojectPoint:SCNVector3Make((float)pt.x, (float)pt.y, 1.0f)];
    float dy = p1.y - p0.y;
    float planeY = _sceneBuilder.soilNode.soilTopY;
    if (fabsf(dy) > 1e-5f) {
        float t = (planeY - p0.y) / dy;
        if (t > 0.0f && t < 10.0f) {
            float wx = p0.x + (p1.x - p0.x) * t;
            float wz = p0.z + (p1.z - p0.z) * t;
            double xCM = wx / 0.0075;
            double yCM = wz / 0.0075;
            double d = hypot(xCM, yCM);
            if (d > limit && d > 1e-4) {
                xCM *= limit / d;
                yCM *= limit / d;
            }
            *outX = xCM;
            *outY = yCM;
            return;
        }
    }
    CGSize sz = _scnView.bounds.size;
    double normX = ((pt.x / MAX(1.0, sz.width)) - 0.5) * 2.0;
    double normY = ((pt.y / MAX(1.0, sz.height)) - 0.5) * 2.0;
    *outX = MAX(-limit, MIN(limit, normX * limit));
    *outY = MAX(-limit, MIN(limit, normY * limit));
}

- (void)placeOrMoveSelectedAtTouchPoint:(CGPoint)pt liveDragOnly:(BOOL)liveOnly {
    if (_uiPage != 1 || _vm.plants.count == 0) { return; }
    double xCM = 0.0, yCM = 0.0;
    [self soilCoordinatesFromTouchPoint:pt outXCM:&xCM outYCM:&yCM];

    NSInteger idx = MIN(_selectedPlacedIndex, (NSInteger)_vm.plants.count - 1);
    double finalX = xCM, finalY = yCM;
    if ([_vm slideAndMovePlantAtIndex:idx targetX:xCM targetY:yCM outFinalX:&finalX outFinalY:&finalY]) {
        // Move plant node smoothly in-place without rebuilding soil/rocks/wood!
        [_sceneBuilder movePlantNodeAtIndex:idx toXCM:finalX yCM:finalY];
        EBMutablePlantPlacement *selPl = _vm.plants[idx];
        EBPlantSpecies *selSp = [_vm.speciesRepository plantSpeciesWithCode:selPl.speciesCode];
        _sceneHintLabel.text = [NSString stringWithFormat:@"正在移动 #%ld %@", (long)idx + 1, selSp.nameZH ?: @"植物"];
        _sceneHintLabel.textColor = [EBLabTheme mossAccent];
        _nudgeCoordLabel.text = [NSString stringWithFormat:@"微调位置 · #%ld %@",
                                 (long)idx + 1, selSp.nameZH ?: @"植物"];
    } else {
        _sceneHintLabel.text = @"植物位置已贴边限制";
        _sceneHintLabel.textColor = [EBLabTheme amberWarn];
    }
}

- (void)onTapNudgeSelectedPlant:(UIButton *)btn {
    if (_vm.plants.count == 0) { return; }
    NSInteger idx = MAX(0, MIN(_selectedPlacedIndex, (NSInteger)_vm.plants.count - 1));
    EBMutablePlantPlacement *pl = _vm.plants[idx];
    EBPlantSpecies *selSp = [_vm.speciesRepository plantSpeciesWithCode:pl.speciesCode];
    const double step = 0.45;
    double dx = (btn.tag == 0) ? -step : ((btn.tag == 1) ? step : 0.0);
    double dy = (btn.tag == 2) ? -step : ((btn.tag == 3) ? step : 0.0);
    double finalX = pl.xCM, finalY = pl.yCM;
    if ([_vm slideAndMovePlantAtIndex:idx targetX:pl.xCM + dx targetY:pl.yCM + dy outFinalX:&finalX outFinalY:&finalY]) {
        [_sceneBuilder movePlantNodeAtIndex:idx toXCM:finalX yCM:finalY];
        _sceneHintLabel.text = [NSString stringWithFormat:@"已微调 #%ld %@", (long)idx + 1, selSp.nameZH ?: @"植物"];
        _sceneHintLabel.textColor = [EBLabTheme mossAccent];
        _nudgeCoordLabel.text = [NSString stringWithFormat:@"微调位置 · #%ld %@", (long)idx + 1, selSp.nameZH ?: @"植物"];
    } else {
        _sceneHintLabel.text = @"植物位置已贴边限制";
        _sceneHintLabel.textColor = [EBLabTheme amberWarn];
    }
}

- (void)onTapScenePreview:(UITapGestureRecognizer *)gr {
    if (_uiPage == 1 && _plantDragMode) {
        [self placeOrMoveSelectedAtTouchPoint:[gr locationInView:_scnView] liveDragOnly:YES];
        [self renderPageAnimated:NO forward:YES];
    }
}

- (void)onPanScenePreview:(UIPanGestureRecognizer *)gr {
    if (_uiPage == 1 && _plantDragMode) {
        BOOL isEnded = (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled);
        [self placeOrMoveSelectedAtTouchPoint:[gr locationInView:_scnView] liveDragOnly:!isEnded];
        if (isEnded) {
            [self renderPageAnimated:NO forward:YES];
        }
    } else {
        [_cameraController handlePanGesture:gr];
    }
}

- (void)onPinchScenePreview:(UIPinchGestureRecognizer *)gr {
    [_cameraController handlePinchGesture:gr];
}

#pragma mark - Control Callbacks

- (void)onNameChanged:(UITextField *)tf { _vm.bottleName = tf.text ?: @""; }

- (void)clearQuickPresetHighlightIfNeeded {
    if (_activeQuickPresetIndex < 0) { return; }
    _activeQuickPresetIndex = -1;
    for (UIButton *b in _quickPresetButtons) {
        b.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.78];
        [b setTitleColor:[EBLabTheme inkPrimary] forState:UIControlStateNormal];
        b.layer.borderWidth = 0.5;
        b.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    }
}

- (void)onTapQuickEcoPreset:(UIButton *)btn {
    // 0=均衡新手, 1=雨林湿润, 2=耐旱疏水
    _activeQuickPresetIndex = btn.tag;
    if (btn.tag == 0) {
        _vm.drainageType = EBDrainageLeca;
        _vm.barrierType = 1;
        _vm.drainageThicknessCM = 2.4;
        _vm.charcoalThicknessCM = 1.0;
        _vm.substrateThicknessCM = 4.5;
        double p[] = {0.25, 0.20, 0.30, 0.15, 0.05, 0.05};
        for (int i = 0; i < 6; ++i) { [_vm setSubstrateFraction:p[i] atIndex:i]; }
        _vm.initialWaterML = 140.0;
    } else if (btn.tag == 1) {
        _vm.drainageType = EBDrainageGravel;
        _vm.barrierType = 1;
        _vm.drainageThicknessCM = 3.2;
        _vm.charcoalThicknessCM = 1.4;
        _vm.substrateThicknessCM = 5.4;
        double p[] = {0.35, 0.25, 0.15, 0.20, 0.00, 0.05};
        for (int i = 0; i < 6; ++i) { [_vm setSubstrateFraction:p[i] atIndex:i]; }
        _vm.initialWaterML = 185.0;
    } else {
        _vm.drainageType = EBDrainageGravel;
        _vm.barrierType = 1;
        _vm.drainageThicknessCM = 3.8;
        _vm.charcoalThicknessCM = 0.8;
        _vm.substrateThicknessCM = 3.6;
        double p[] = {0.10, 0.15, 0.45, 0.10, 0.15, 0.05};
        for (int i = 0; i < 6; ++i) { [_vm setSubstrateFraction:p[i] atIndex:i]; }
        _vm.initialWaterML = 95.0;
    }
    UIImpactFeedbackGenerator *h = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [h impactOccurred];
    [self renderPageAnimated:NO forward:YES];
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onTapShapeButton:(UIButton *)btn {
    _vm.bottleShape = btn.tag;
    for (NSInteger i = 0; i < (NSInteger)_shapeButtons.count; ++i) {
        UIButton *b = _shapeButtons[i];
        BOOL selected = (b.tag == _vm.bottleShape);
        [EBLabTheme styleInkButton:b primary:selected];
        b.layer.cornerRadius = 12.0;
        b.contentEdgeInsets = UIEdgeInsetsZero;
        UIColor *fg = selected ? [UIColor colorWithRed:0.99 green:0.98 blue:0.95 alpha:1.0] : [EBLabTheme inkPrimary];
        if (i < (NSInteger)_shapeIconViews.count) {
            _shapeIconViews[i].image = [EBLabTheme bottleShapeSilhouetteIcon:b.tag size:CGSizeMake(28, 28) tintColor:fg];
        }
        if (i < (NSInteger)_shapeTitleLabels.count) {
            _shapeTitleLabels[i].textColor = fg;
        }
    }
    UIImpactFeedbackGenerator *h = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [h impactOccurred];
    [self refreshBottleRadarChart];
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onStrataControlChanged:(EBStrataCrossSectionControl *)ctrl {
    [self clearQuickPresetHighlightIfNeeded];
    _vm.drainageThicknessCM = ctrl.drainageCM;
    _vm.charcoalThicknessCM = ctrl.charcoalCM;
    _vm.substrateThicknessCM = ctrl.substrateCM;
    if (ctrl.drainageCM > 0.1 && _vm.drainageType == EBDrainageNone) {
        _vm.drainageType = EBDrainageLeca;
        _vm.barrierType = 1;
        ctrl.drainageType = EBDrainageLeca;
        if (_drainTypeSeg) { _drainTypeSeg.selectedSegmentIndex = EBDrainageLeca; }
    } else if (ctrl.drainageCM <= 0.1 && _vm.drainageType != EBDrainageNone) {
        _vm.drainageType = EBDrainageNone;
        _vm.barrierType = 0;
        ctrl.drainageType = EBDrainageNone;
        if (_drainTypeSeg) { _drainTypeSeg.selectedSegmentIndex = EBDrainageNone; }
    }
    if (_drainageSlider) { _drainageSlider.value = (float)_vm.drainageThicknessCM; }
    if (_drainageValueLabel) { _drainageValueLabel.text = [NSString stringWithFormat:@"%.1f cm", _vm.drainageThicknessCM]; }
    if (_charcoalSlider) { _charcoalSlider.value = (float)_vm.charcoalThicknessCM; }
    if (_charcoalValueLabel) { _charcoalValueLabel.text = [NSString stringWithFormat:@"%.1f cm", _vm.charcoalThicknessCM]; }
    if (_substrateThickSlider) { _substrateThickSlider.value = (float)_vm.substrateThicknessCM; }
    if (_substrateThickValueLabel) { _substrateThickValueLabel.text = [NSString stringWithFormat:@"%.1f cm", _vm.substrateThicknessCM]; }
    [self refreshBottleRadarChart];
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onTapToggleExactStrataSliders {
    _showExactStrataSliders = !_showExactStrataSliders;
    [self renderPageAnimated:NO forward:YES];
}

- (void)onVolumeChanged:(UISegmentedControl *)seg {
    double vols[] = {1.5, 2.5, 4.0};
    _vm.volumeL = vols[MIN(2, MAX(0, seg.selectedSegmentIndex))];
    [self refreshBottleRadarChart];
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onDrainageTypeChanged:(UISegmentedControl *)seg {
    [self clearQuickPresetHighlightIfNeeded];
    _vm.drainageType = seg.selectedSegmentIndex;
    _vm.barrierType = (seg.selectedSegmentIndex == EBDrainageNone) ? 0 : 1;
    if (seg.selectedSegmentIndex == EBDrainageNone) {
        _vm.drainageThicknessCM = 0.0;
        if (_drainageSlider) { _drainageSlider.value = 0.0f; }
        if (_drainageValueLabel) { _drainageValueLabel.text = @"0.0 cm"; }
    } else if (_vm.drainageThicknessCM < 0.8) {
        _vm.drainageThicknessCM = 2.0;
        if (_drainageSlider) { _drainageSlider.value = 2.0f; }
        if (_drainageValueLabel) { _drainageValueLabel.text = @"2.0 cm"; }
    }
    if (_strataControl) {
        _strataControl.drainageType = _vm.drainageType;
        _strataControl.drainageCM = _vm.drainageThicknessCM;
    }
    [self refreshBottleRadarChart];
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onDrainageThicknessChanged:(UISlider *)sl {
    [self clearQuickPresetHighlightIfNeeded];
    double v = round(sl.value * 10.0) / 10.0;
    _vm.drainageThicknessCM = v;
    if (v > 0.1 && _vm.drainageType == EBDrainageNone) {
        _vm.drainageType = EBDrainageLeca;
        _vm.barrierType = 1;
        if (_drainTypeSeg) { _drainTypeSeg.selectedSegmentIndex = EBDrainageLeca; }
    } else if (v <= 0.1) {
        _vm.drainageType = EBDrainageNone;
        _vm.barrierType = 0;
        if (_drainTypeSeg) { _drainTypeSeg.selectedSegmentIndex = EBDrainageNone; }
    }
    if (_strataControl) {
        _strataControl.drainageType = _vm.drainageType;
        _strataControl.drainageCM = v;
    }
    UIStackView *head = ((UIStackView *)sl.superview).arrangedSubviews.firstObject;
    ((UILabel *)head.arrangedSubviews.lastObject).text = [NSString stringWithFormat:@"%.1f cm", v];
    [self refreshBottleRadarChart];
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onCharcoalThicknessChanged:(UISlider *)sl {
    [self clearQuickPresetHighlightIfNeeded];
    double v = round(sl.value * 10.0) / 10.0;
    _vm.charcoalThicknessCM = v;
    if (_strataControl) { _strataControl.charcoalCM = v; }
    UIStackView *head = ((UIStackView *)sl.superview).arrangedSubviews.firstObject;
    ((UILabel *)head.arrangedSubviews.lastObject).text = [NSString stringWithFormat:@"%.1f cm", v];
    [self refreshBottleRadarChart];
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onSubstrateThicknessChanged:(UISlider *)sl {
    [self clearQuickPresetHighlightIfNeeded];
    double v = round(sl.value * 10.0) / 10.0;
    _vm.substrateThicknessCM = v;
    if (_strataControl) { _strataControl.substrateCM = v; }
    UIStackView *head = ((UIStackView *)sl.superview).arrangedSubviews.firstObject;
    ((UILabel *)head.arrangedSubviews.lastObject).text = [NSString stringWithFormat:@"%.1f cm", v];
    [self refreshBottleRadarChart];
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onSubstratePreset:(UISegmentedControl *)seg {
    // 0=balanced, 1=rainforest humid, 2=airy granular
    if (seg.selectedSegmentIndex == 0) {
        double p[] = {0.25, 0.20, 0.30, 0.15, 0.05, 0.05};
        for (int i = 0; i < 6; ++i) { [_vm setSubstrateFraction:p[i] atIndex:i]; }
    } else if (seg.selectedSegmentIndex == 1) {
        double p[] = {0.35, 0.25, 0.15, 0.20, 0.00, 0.05};
        for (int i = 0; i < 6; ++i) { [_vm setSubstrateFraction:p[i] atIndex:i]; }
    } else {
        double p[] = {0.10, 0.15, 0.45, 0.10, 0.15, 0.05};
        for (int i = 0; i < 6; ++i) { [_vm setSubstrateFraction:p[i] atIndex:i]; }
    }
    [self renderPageAnimated:NO forward:YES];
}

- (void)onTapToggleRadar {
    _showAdvancedRadar = !_showAdvancedRadar;
    [self renderPageAnimated:NO forward:YES];
}

- (void)onSubstrateSliderChanged:(UISlider *)sender {
    [_vm setSubstrateFraction:sender.value atIndex:sender.tag];
    for (NSInteger i = 0; i < (NSInteger)_substrateSliders.count; ++i) {
        double f = _vm.substrateFracs[i].doubleValue;
        if (i != sender.tag) { _substrateSliders[i].value = (float)f; }
        _substrateValueLabels[i].text = [NSString stringWithFormat:@"%.0f%%", f * 100.0];
    }
    [self refreshBottleRadarChart];
}

- (void)onPlantStartStageChanged:(UISegmentedControl *)seg {
    [_vm applyPlantStartStage:(seg.selectedSegmentIndex == 0)];
    [self renderPageAnimated:NO forward:YES];
    [self scheduleDebouncedPlantsOnlySync];
}

- (void)onTapApplyRecommendedPlants {
    [_vm applyRecommendedPlanting];
    _selectedPlacedIndex = 0;
    [self renderPageAnimated:NO forward:YES];
    [self scheduleDebouncedPlantsOnlySync];
}

- (void)onTapAddSpecies:(UIButton *)btn {
    double rMax = _vm.innerRadiusCM * 0.65;
    BOOL added = NO;
    NSError *lastErr = nil;
    for (int ring = 0; ring < 5 && !added; ++ring) {
        double r = (ring == 0) ? 0.0 : (rMax * (ring / 4.0));
        int count = (ring == 0) ? 1 : 8;
        for (int k = 0; k < count && !added; ++k) {
            double ang = (2.0 * M_PI * k) / count;
            if ([_vm addPlantWithSpeciesCode:btn.tag atX:r * cos(ang) atY:r * sin(ang) error:&lastErr]) {
                added = YES;
                _selectedPlacedIndex = _vm.plants.count - 1;
            }
        }
    }
    if (!added && lastErr) {
        _sceneHintLabel.text = lastErr.localizedDescription;
        _sceneHintLabel.textColor = (lastErr.code == 4) ? [EBLabTheme amberWarn] : [EBLabTheme rustDanger];
    } else {
        [self renderPageAnimated:NO forward:YES];
        [self scheduleDebouncedPlantsOnlySync];
    }
}

- (void)refreshFoodWebHintLabel {
    if (!_foodWebHintLabel) { return; }
    NSString *msg = [_vm foodWebHintText];
    BOOL hasAlert = ([msg hasPrefix:@"⚠"] || [msg hasPrefix:@"★"]);
    _foodWebHintLabel.hidden = !hasAlert;
    if (!hasAlert) { return; }
    UIColor *col = [msg hasPrefix:@"⚠"] ? [EBLabTheme amberWarn] : [EBLabTheme mossAccent];
    _foodWebHintLabel.attributedText = [EBLabTheme attributedBodyText:msg fontSize:11.5 color:col lineSpacing:3.0];
}

- (void)onIsopodChanged:(UISlider *)sl {
    _vm.initIsopods = (NSInteger)llround(sl.value);
    UIStackView *head = ((UIStackView *)sl.superview).arrangedSubviews.firstObject;
    ((UILabel *)head.arrangedSubviews.lastObject).text = [NSString stringWithFormat:@"%ld 只", (long)_vm.initIsopods];
    [self refreshFoodWebHintLabel];
    [self refreshSceneHintText];
    [self refreshBottleRadarChart];
}

- (void)onSnailChanged:(UISlider *)sl {
    _vm.initSnails = (NSInteger)llround(sl.value);
    UIStackView *head = ((UIStackView *)sl.superview).arrangedSubviews.firstObject;
    ((UILabel *)head.arrangedSubviews.lastObject).text = [NSString stringWithFormat:@"%ld 只", (long)_vm.initSnails];
    [self refreshFoodWebHintLabel];
    [self refreshSceneHintText];
    [self refreshBottleRadarChart];
}

- (void)onPredatorChanged:(UISlider *)sl {
    _vm.initPredators = (NSInteger)llround(sl.value);
    UIStackView *head = ((UIStackView *)sl.superview).arrangedSubviews.firstObject;
    ((UILabel *)head.arrangedSubviews.lastObject).text = [NSString stringWithFormat:@"%ld 只", (long)_vm.initPredators];
    [self refreshFoodWebHintLabel];
    [self refreshSceneHintText];
    [self refreshBottleRadarChart];
}

- (void)onTapSelectPlacedPlant:(UIButton *)btn {
    _selectedPlacedIndex = btn.tag;
    [_sceneBuilder highlightPlantAtIndex:_selectedPlacedIndex];
    [self renderPageAnimated:NO forward:YES];
}

- (void)onTapRemovePlacedPlant:(UIButton *)btn {
    if (btn.tag >= 0 && btn.tag < (NSInteger)_vm.plants.count) {
        [_vm removePlantAtIndex:btn.tag];
        _selectedPlacedIndex = MAX(0, MIN(_selectedPlacedIndex, (NSInteger)_vm.plants.count - 1));
    }
    [self renderPageAnimated:NO forward:YES];
    [self scheduleDebouncedPlantsOnlySync];
}

- (void)onSpringtailChanged:(UISlider *)sl {
    _vm.initSpringtails = (NSInteger)llround(sl.value);
    UIStackView *head = ((UIStackView *)sl.superview).arrangedSubviews.firstObject;
    ((UILabel *)head.arrangedSubviews.lastObject).text = [NSString stringWithFormat:@"%ld 只", (long)_vm.initSpringtails];
    [self refreshFoodWebHintLabel];
    [self refreshSceneHintText];
    [self refreshBottleRadarChart];
}

- (void)onWaterChanged:(UISlider *)sl {
    _vm.initialWaterML = sl.value;
    UIStackView *head = ((UIStackView *)sl.superview).arrangedSubviews.firstObject;
    ((UILabel *)head.arrangedSubviews.lastObject).text = [NSString stringWithFormat:@"%.0f mL", _vm.initialWaterML];
    [self refreshWaterWFPSLabel];
    [self refreshBottleRadarChart];
}

- (void)onTempStepChanged:(UIStepper *)st {
    _vm.ambientTempC = st.value;
    _tempValueLabel.text = [NSString stringWithFormat:@"室温 %.0f °C", _vm.ambientTempC];
    [self refreshBottleRadarChart];
}

- (void)onDeskSlotChanged:(UISegmentedControl *)seg {
    _vm.deskSlot = seg.selectedSegmentIndex;
    [_sceneBuilder setLightingForZonePosition:_vm.lightPos intensityUmol:_vm.lightIntensityUmol];
    [self refreshBottleRadarChart];
}

- (void)onTapCancel {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)onTapImportRecipeCode {
    EBLabDialogController *dlg = [EBLabDialogController dialogWithTitle:@"导入配方码"
                                                                message:@"粘贴 ECO-... 配方短码以复现完全一致的初始瓶"
                                                                   tone:EBLabDialogToneNeutral
                                                             symbolName:@"qrcode.viewfinder"
                                                         preferredStyle:EBLabDialogStyleAlert];
    [dlg addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"ECO-...";
        tf.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak EBLabDialogController *weakDlg = dlg;
    [dlg addAction:[EBLabDialogAction actionWithTitle:@"取消" style:EBLabDialogActionStyleCancel handler:nil]];
    [dlg addAction:[EBLabDialogAction actionWithTitle:@"导入" style:EBLabDialogActionStylePrimary handler:^(EBLabDialogAction *a) {
        NSString *code = weakDlg.textFields.firstObject.text ?: @"";
        EBBottleConfig *cfg = nil;
        uint64_t seed = 0;
        NSError *err = nil;
        if ([EBRecipeCodeService decodeRecipeCode:code outConfig:&cfg outSeed:&seed error:&err] && cfg) {
            self->_vm.bottleShape = cfg.bottleShape;
            self->_vm.volumeL = cfg.volumeL;
            self->_vm.drainageType = cfg.drainageType;
            self->_vm.drainageThicknessCM = cfg.drainageThicknessCM;
            self->_vm.charcoalThicknessCM = cfg.charcoalThicknessCM;
            self->_vm.initialWaterML = cfg.initialWaterML;
            self->_vm.initSpringtails = cfg.initSpringtails;
            self->_vm.ambientTempC = cfg.ambientTempC;
            self->_vm.lightPos = (EBLightPosition)cfg.lightPos;
            self->_vm.lightIntensityUmol = cfg.lightIntensityUmol;
            self->_vm.customSeed = seed;
            for (NSInteger i = 0; i < (NSInteger)cfg.substrateFracs.count && i < 6; ++i) {
                [self->_vm setSubstrateFraction:cfg.substrateFracs[i].doubleValue atIndex:i];
            }
            while (self->_vm.plants.count > 0) { [self->_vm removePlantAtIndex:0]; }
            for (EBPlantPlacement *p in cfg.plants) {
                [self->_vm addPlantWithSpeciesCode:p.speciesCode atX:p.xCM atY:p.yCM error:nil];
            }
            [self performInPlacePreviewRebuild];
            [self renderPageAnimated:YES forward:YES];
            [self refreshBottleRadarChart];
        } else {
            EBLabDialogController *e = [EBLabDialogController dialogWithTitle:@"导入失败"
                                                                      message:err.localizedDescription ?: @"配方码格式无效"
                                                                         tone:EBLabDialogToneWarning
                                                                   symbolName:nil
                                                               preferredStyle:EBLabDialogStyleAlert];
            [e addAction:[EBLabDialogAction actionWithTitle:@"知道了" style:EBLabDialogActionStylePrimary handler:nil]];
            [e presentFromViewController:self animated:YES];
        }
    }]];
    [dlg presentFromViewController:self animated:YES];
}

- (void)onTapPrev {
    if (_uiPage > 0) {
        _uiPage--;
        [self renderPageAnimated:YES forward:NO];
    }
}

- (void)onTapNext {
    if (_uiPage == 3) {
        if (_didSeal) { return; }
        _didSeal = YES;
        NSError *err = nil;
        EBBottleRecord *created = [_vm sealAndCreateBottleWithError:&err];
        if (!created) {
            _didSeal = NO;
            EBLabDialogController *dlg = [EBLabDialogController dialogWithTitle:@"封瓶失败"
                                                                        message:err.localizedDescription ?: @"请检查瓶内配置后重试"
                                                                           tone:EBLabDialogToneWarning
                                                                     symbolName:nil
                                                                 preferredStyle:EBLabDialogStyleAlert];
            [dlg addAction:[EBLabDialogAction actionWithTitle:@"知道了" style:EBLabDialogActionStylePrimary handler:nil]];
            [dlg presentFromViewController:self animated:YES];
            return;
        }
        [EBLabTheme animateStampInView:_scnView];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self.navigationController popViewControllerAnimated:NO];
            [self->_coordinator openDetailForBottleID:created.bottleID];
        });
        return;
    }
    if (_uiPage == 1 && _vm.plants.count == 0) { return; }
    _uiPage++;
    [self renderPageAnimated:YES forward:YES];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

@end
