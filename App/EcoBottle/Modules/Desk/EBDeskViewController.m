#import "EBDeskViewController.h"
#import "EBLabTheme.h"
#import "EBBottleSceneBuilder.h"
#import "EBBottleCameraController.h"
#import "EBVisualMapper.h"
#import <SceneKit/SceneKit.h>

/// Button with an expanded non-overlapping minimum touch target while preserving compact visual geometry.
@interface EBExpandedHitButton : UIButton
@property (nonatomic, assign) CGSize minHitSize;
@end

@implementation EBExpandedHitButton
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGFloat dx = MAX(0.0, (_minHitSize.width - self.bounds.size.width) * 0.5);
    CGFloat dy = MAX(0.0, (_minHitSize.height - self.bounds.size.height) * 0.5);
    return CGRectContainsPoint(CGRectInset(self.bounds, -dx, -dy), point);
}
@end

@interface EBLabContractsSheetViewController : UIViewController
- (instancetype)initWithContracts:(NSArray<NSDictionary *> *)contracts;
@end

@implementation EBLabContractsSheetViewController {
    NSArray<NSDictionary *> *_contracts;
}

- (instancetype)initWithContracts:(NSArray<NSDictionary *> *)contracts {
    self = [super initWithNibName:nil bundle:nil];
    if (self) { _contracts = [contracts copy]; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"实验课题";
    [EBLabTheme applyPaperBackgroundToView:self.view];
    [EBLabTheme configureNavigationBarAppearance:self.navigationController.navigationBar];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"完成"
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(onTapClose)];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    NSInteger doneCount = 0;
    for (NSDictionary *c in _contracts) { if ([c[@"completed"] boolValue]) { doneCount++; } }

    UIView *summary = [[UIView alloc] init];
    summary.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.96];
    summary.layer.cornerRadius = [EBLabTheme radiusLarge];
    summary.layer.cornerCurve = kCACornerCurveContinuous;
    summary.layer.borderWidth = 0.5;
    summary.layer.borderColor = [EBLabTheme hairlineColor].CGColor;

    UILabel *sumTitle = [[UILabel alloc] init];
    sumTitle.font = [EBLabTheme bodyMediumFontOfSize:13.0];
    sumTitle.textColor = [EBLabTheme inkPrimary];
    sumTitle.text = @"课题完成进度";

    UILabel *sumRatio = [[UILabel alloc] init];
    sumRatio.font = [EBLabTheme monoMetricFontOfSize:13.5 weight:UIFontWeightSemibold];
    sumRatio.textColor = [EBLabTheme mossAccent];
    sumRatio.textAlignment = NSTextAlignmentRight;
    sumRatio.text = [NSString stringWithFormat:@"%ld / %lu", (long)doneCount, (unsigned long)_contracts.count];

    UIStackView *sumHead = [[UIStackView alloc] initWithArrangedSubviews:@[sumTitle, sumRatio]];
    sumHead.axis = UILayoutConstraintAxisHorizontal;

    UIProgressView *sumBar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    sumBar.progressTintColor = [EBLabTheme mossAccent];
    sumBar.trackTintColor = [EBLabTheme hairlineColor];
    sumBar.layer.cornerRadius = 2.0;
    sumBar.clipsToBounds = YES;
    sumBar.progress = _contracts.count > 0 ? ((float)doneCount / (float)_contracts.count) : 0.0f;
    [sumBar.heightAnchor constraintEqualToConstant:4.0].active = YES;

    UILabel *sumLbl = [[UILabel alloc] init];
    sumLbl.numberOfLines = 0;
    sumLbl.attributedText = [EBLabTheme attributedBodyText:@"达成里程碑逐步解锁稀有植物与微生态生物。"
                                                  fontSize:12.0
                                                     color:[EBLabTheme inkSecondary]
                                               lineSpacing:3.0];

    UIStackView *sumStack = [[UIStackView alloc] initWithArrangedSubviews:@[sumHead, sumBar, sumLbl]];
    sumStack.axis = UILayoutConstraintAxisVertical;
    sumStack.spacing = 8.0;
    sumStack.translatesAutoresizingMaskIntoConstraints = NO;
    [summary addSubview:sumStack];
    [NSLayoutConstraint activateConstraints:@[
        [sumStack.topAnchor constraintEqualToAnchor:summary.topAnchor constant:12],
        [sumStack.bottomAnchor constraintEqualToAnchor:summary.bottomAnchor constant:-12],
        [sumStack.leadingAnchor constraintEqualToAnchor:summary.leadingAnchor constant:14],
        [sumStack.trailingAnchor constraintEqualToAnchor:summary.trailingAnchor constant:-14],
    ]];
    [stack addArrangedSubview:summary];

    for (NSDictionary *c in _contracts) {
        BOOL done = [c[@"completed"] boolValue];
        UIView *card = [[UIView alloc] init];
        card.backgroundColor = done
            ? [[EBLabTheme mossAccent] colorWithAlphaComponent:0.07]
            : [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.96];
        card.layer.cornerRadius = [EBLabTheme radiusLarge];
        card.layer.cornerCurve = kCACornerCurveContinuous;
        card.layer.borderWidth = 0.5;
        card.layer.borderColor = (done ? [[EBLabTheme mossAccent] colorWithAlphaComponent:0.35] : [EBLabTheme hairlineColor]).CGColor;

        UIImageSymbolConfiguration *iconCfg = [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightSemibold];
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(done ? @"checkmark.circle.fill" : @"circle")
                                                                       withConfiguration:iconCfg]];
        icon.tintColor = done ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted];
        [icon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        UILabel *titleLbl = [[UILabel alloc] init];
        titleLbl.font = [EBLabTheme serifTitleFontOfSize:16.0];
        titleLbl.textColor = [EBLabTheme inkPrimary];
        titleLbl.text = c[@"title"];

        UILabel *progLbl = [[UILabel alloc] init];
        progLbl.font = [EBLabTheme monoMetricFontOfSize:12.0 weight:UIFontWeightMedium];
        progLbl.textColor = done ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted];
        progLbl.text = done ? @"已达成" : c[@"progress"];
        [progLbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        UIStackView *head = [[UIStackView alloc] initWithArrangedSubviews:@[icon, titleLbl, progLbl]];
        head.axis = UILayoutConstraintAxisHorizontal;
        head.spacing = 8.0;
        head.alignment = UIStackViewAlignmentCenter;

        UILabel *descLbl = [[UILabel alloc] init];
        descLbl.numberOfLines = 0;
        descLbl.attributedText = [EBLabTheme attributedBodyText:c[@"desc"]
                                                       fontSize:12.5
                                                          color:[EBLabTheme inkSecondary]
                                                    lineSpacing:3.5];

        UILabel *rewardLbl = [[UILabel alloc] init];
        rewardLbl.font = [EBLabTheme bodyMediumFontOfSize:12.0];
        rewardLbl.textColor = done ? [EBLabTheme mossAccent] : [EBLabTheme inkPrimary];
        rewardLbl.text = c[@"reward"];

        UIStackView *inner = [[UIStackView alloc] initWithArrangedSubviews:@[head, descLbl, rewardLbl]];
        inner.axis = UILayoutConstraintAxisVertical;
        inner.spacing = 6.0;
        inner.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:inner];
        [NSLayoutConstraint activateConstraints:@[
            [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
            [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
            [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        ]];
        [stack addArrangedSubview:card];
    }

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:14],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];
}

- (void)onTapClose {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

@interface EBDeskViewController () <EBBottleCameraDelegate>
@end

@implementation EBDeskViewController {
    EBDeskViewModel *_vm;
    __weak id<EBNavigationCoordinating> _coordinator;

    SCNView *_scnView;
    EBBottleSceneBuilder *_sceneBuilder;
    EBBottleCameraController *_cameraController;
    EBVisualMapper *_visualMapper;

    UIView *_zoneShadowHost;
    UIVisualEffectView *_zonePill;
    UILabel *_zoneTitleLabel;
    UILabel *_zoneMetaLabel;
    NSMutableArray<UIView *> *_slotDotViews;
    NSMutableArray<NSLayoutConstraint *> *_slotDotWidthConstraints;

    UIVisualEffectView *_bannerView;
    UILabel *_bannerLabel;

    UIView *_dockShadowHost;
    UIVisualEffectView *_dockSheet;
    UIStackView *_dockContentStack;
    UIBarButtonItem *_shelfItem;
    UIButton *_shelfNavButton;
    UIButton *_codexNavButton;
    UIButton *_contractsNavButton;

    // Persistent dock subviews (never destroyed on sim ticks so button touches never cancel)
    UIStackView *_filledDockStack;
    UILabel *_bottleNameLabel;
    UIView *_statusDotView;
    UILabel *_statusTextLabel;
    UILabel *_dayLabel;
    UILabel *_o2ValueLabel;
    UILabel *_rhValueLabel;
    UILabel *_tempValueLabel;
    UIButton *_enterBtn;
    UIButton *_newBtn;
    UISelectionFeedbackGenerator *_slotHaptic;

    UIStackView *_emptyDockStack;
    UILabel *_emptyTitleLabel;
    UILabel *_emptySubLabel;
    UIButton *_emptyCreateBtn;

    NSInteger _focusedSlot;
    NSInteger _lastLitSlot;
    NSInteger _lastDotFocusedSlot;
    NSUInteger _lastDotOccupancyMask;
    NSString *_lastBuiltBottleID;
    NSString *_lastBuiltBottleSignature;
    double _lastAppliedSimMinute;
    BOOL _isVisible;
}

- (instancetype)initWithViewModel:(EBDeskViewModel *)viewModel
                      coordinator:(id<EBNavigationCoordinating>)coordinator {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _vm = viewModel;
        _coordinator = coordinator;
        _visualMapper = [[EBVisualMapper alloc] init];
        _lastAppliedSimMinute = -1.0;
        _lastLitSlot = -1;
    }
    return self;
}

- (UIButton *)deskNavButtonWithSymbol:(NSString *)symbolName
                    accessibilityLabel:(NSString *)label
                                action:(SEL)action {
    UIImageSymbolConfiguration *navCfg = [UIImageSymbolConfiguration configurationWithPointSize:16.5 weight:UIImageSymbolWeightMedium];
    UIImage *img = [[UIImage systemImageNamed:symbolName withConfiguration:navCfg]
                    imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    EBExpandedHitButton *btn = [EBExpandedHitButton buttonWithType:UIButtonTypeCustom];
    btn.minHitSize = CGSizeMake(44.0, 44.0);
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    [btn.widthAnchor constraintEqualToConstant:40.0].active = YES;
    [btn.heightAnchor constraintEqualToConstant:40.0].active = YES;
    [btn setImage:img forState:UIControlStateNormal];
    [btn setImage:img forState:UIControlStateHighlighted];
    btn.tintColor = [EBLabTheme inkPrimary];
    btn.tintAdjustmentMode = UIViewTintAdjustmentModeNormal;
    btn.adjustsImageWhenHighlighted = NO;
    btn.accessibilityLabel = label;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [EBLabTheme attachPressFeedbackToButton:btn];
    return btn;
}

- (void)resetNavigationButtonAppearance {
    UINavigationBar *bar = self.navigationController.navigationBar;
    bar.tintColor = [EBLabTheme inkPrimary];
    bar.tintAdjustmentMode = UIViewTintAdjustmentModeNormal;
    for (UIButton *btn in @[_shelfNavButton ?: [NSNull null], _codexNavButton ?: [NSNull null], _contractsNavButton ?: [NSNull null]]) {
        if ([btn isKindOfClass:[UIButton class]]) {
            btn.highlighted = NO;
            btn.selected = NO;
            btn.alpha = 1.0;
            btn.transform = CGAffineTransformIdentity;
            btn.tintAdjustmentMode = UIViewTintAdjustmentModeNormal;
            btn.tintColor = [EBLabTheme inkPrimary];
        }
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"生态实验桌";
    self.view.backgroundColor = [EBLabTheme paperColor];
    [EBLabTheme configureTransparentNavigationBarAppearance:self.navigationController.navigationBar];

    _shelfNavButton = [self deskNavButtonWithSymbol:@"archivebox" accessibilityLabel:@"标本架" action:@selector(onTapShelf)];
    _shelfItem = [[UIBarButtonItem alloc] initWithCustomView:_shelfNavButton];

    _codexNavButton = [self deskNavButtonWithSymbol:@"book.closed" accessibilityLabel:@"物种图鉴" action:@selector(onTapCodex)];
    UIBarButtonItem *codexItem = [[UIBarButtonItem alloc] initWithCustomView:_codexNavButton];
    self.navigationItem.rightBarButtonItems = @[_shelfItem, codexItem];

    _contractsNavButton = [self deskNavButtonWithSymbol:@"checklist" accessibilityLabel:@"实验课题" action:@selector(onTapContracts)];
    UIBarButtonItem *contractsItem = [[UIBarButtonItem alloc] initWithCustomView:_contractsNavButton];
    self.navigationItem.leftBarButtonItem = contractsItem;
    [self resetNavigationButtonAppearance];

    [self setupFullBleedScene];
    [self setupFloatingStudioUI];
    _slotHaptic = [[UISelectionFeedbackGenerator alloc] init];
    [_slotHaptic prepare];

    __weak typeof(self) weakSelf = self;
    _vm.onUpdate = ^{ [weakSelf syncUIThrottled]; };
    [self rebuildSlotSceneAndUI];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onAppWillResignActive)
                                                 name:UIApplicationWillResignActiveNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onAppDidBecomeActive)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    _scnView.playing = NO;
    _scnView.delegate = nil;
}

- (void)onAppWillResignActive {
    _scnView.playing = NO;
}

- (void)onAppDidBecomeActive {
    _scnView.playing = NO;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _isVisible = YES;
    [EBLabTheme configureTransparentNavigationBarAppearance:self.navigationController.navigationBar];
    [self resetNavigationButtonAppearance];
    _scnView.playing = NO;
    [_vm reload];
    [self syncSceneToFocusedSlotForce:YES];
    [self updateDockContent];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self resetNavigationButtonAppearance];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _isVisible = NO;
    _scnView.playing = NO;
}

- (NSString *)bottleSignatureForRecord:(EBBottleRecord *)record {
    if (!record) { return @""; }
    NSMutableString *sig = [NSMutableString stringWithFormat:@"%@|%ld|%.2f|%lu",
                            record.bottleID ?: @"",
                            (long)record.config.bottleShape,
                            record.config.volumeL,
                            (unsigned long)record.config.plants.count];
    for (EBPlantPlacement *pl in record.config.plants) {
        [sig appendFormat:@",%ld", (long)pl.speciesCode];
    }
    return sig;
}

- (void)setupFullBleedScene {
    if (_vm.slots.count == 0) {
        [_vm reload];
    }
    EBDeskSlotItem *initialItem = (_focusedSlot >= 0 && _focusedSlot < (NSInteger)_vm.slots.count)
        ? _vm.slots[_focusedSlot]
        : nil;

    EBBottleConfig *initialCfg = nil;
    uint32_t seed = 2026u;
    if (initialItem.record) {
        initialCfg = initialItem.record.config;
        seed = [EBBottleSceneBuilder visualSeedForIdentifier:initialItem.record.bottleID config:initialCfg];
    } else if (initialItem) {
        initialCfg = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
            @"lightPos": @(initialItem.lightPos),
            @"lightIntensityUmol": @(initialItem.defaultLightIntensityUmol),
            @"plants": @[],
        }];
        seed = [EBBottleSceneBuilder visualSeedForIdentifier:nil config:initialCfg];
    } else {
        initialCfg = [EBBottleConfig presetNamed:@"A"];
        seed = [EBBottleSceneBuilder visualSeedForIdentifier:nil config:initialCfg];
    }

    _sceneBuilder = [[EBBottleSceneBuilder alloc] initWithConfig:initialCfg visualSeed:seed];
    _sceneBuilder.preserveZoneLighting = YES;
    [_sceneBuilder setEnvironmentStyle:EBSceneEnvironmentDesk];
    if (initialItem) {
        [_sceneBuilder setLightingForZonePosition:initialItem.lightPos intensityUmol:initialItem.defaultLightIntensityUmol];
        _lastLitSlot = _focusedSlot;
        if (initialItem.record) {
            _lastBuiltBottleID = [initialItem.record.bottleID copy];
            _lastBuiltBottleSignature = [self bottleSignatureForRecord:initialItem.record];
            _sceneBuilder.soilNode.rootNode.hidden = NO;
            if (initialItem.snapshot) {
                _lastAppliedSimMinute = initialItem.snapshot.simTimeMinutes;
                EBVisualState *vs = [_visualMapper visualStateFromPrevious:nil
                                                                   current:initialItem.snapshot
                                                                     alpha:1.0
                                                                  lightPos:initialItem.lightPos
                                                              wallPhaseSec:0.0];
                [_sceneBuilder applyVisualState:vs moldTexture:nil deltaTime:0.016];
            }
        } else {
            NSString *ghostID = [NSString stringWithFormat:@"empty_%ld", (long)_focusedSlot];
            _lastBuiltBottleID = ghostID;
            _lastBuiltBottleSignature = ghostID;
            _sceneBuilder.soilNode.rootNode.hidden = YES;
        }
    }

    _cameraController = [[EBBottleCameraController alloc] initWithScene:_sceneBuilder.scene
                                                                targetY:_sceneBuilder.bottleHeightM * 0.42f
                                                 enableMotionAndHaptics:NO];
    [_cameraController setDefaultDistance:0.64f];
    [_cameraController setCameraOrbitPitch:0.18f distance:0.64f animated:NO];
    [_cameraController setVerticalFramingOffset:-0.022f distanceMultiplier:1.0f animated:NO];
    [_sceneBuilder updateForCameraWorldPosition:_cameraController.cameraWorldPosition];
    __weak typeof(_sceneBuilder) weakBuilder = _sceneBuilder;
    _cameraController.onCameraDidMove = ^(SCNVector3 camPos) {
        [weakBuilder updateForCameraWorldPosition:camPos];
    };
    _cameraController.delegate = self;

    _scnView = [[SCNView alloc] initWithFrame:self.view.bounds];
    _scnView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scnView.antialiasingMode = SCNAntialiasingModeMultisampling2X;
    _scnView.preferredFramesPerSecond = 60;
    _scnView.scene = _sceneBuilder.scene;
    _scnView.pointOfView = _cameraController.cameraNode;
    _scnView.playing = NO;
    [self.view addSubview:_scnView];
    [_cameraController attachToView:_scnView];

    UIView *topScrim = [EBLabTheme topNavigationScrimView];
    [self.view addSubview:topScrim];
    [NSLayoutConstraint activateConstraints:@[
        [topScrim.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [topScrim.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [topScrim.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [topScrim.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:26.0],
    ]];
}

- (void)setupFloatingStudioUI {
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;

    // Bottom-anchored sleek zone switcher pill sitting cleanly above the dock card (never blocks window!)
    _zoneShadowHost = [[UIView alloc] init];
    _zoneShadowHost.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    _zoneShadowHost.layer.shadowOpacity = 0.06f;
    _zoneShadowHost.layer.shadowRadius = 10.0;
    _zoneShadowHost.layer.shadowOffset = CGSizeMake(0, 3);
    _zoneShadowHost.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_zoneShadowHost];

    _zonePill = [EBLabTheme frostedSheetViewWithCornerRadius:18.0];
    _zonePill.translatesAutoresizingMaskIntoConstraints = NO;
    [_zoneShadowHost addSubview:_zonePill];

    UIImageSymbolConfiguration *chevCfg = [UIImageSymbolConfiguration configurationWithPointSize:12.0 weight:UIImageSymbolWeightSemibold];
    EBExpandedHitButton *prevSlotBtn = [EBExpandedHitButton buttonWithType:UIButtonTypeSystem];
    prevSlotBtn.minHitSize = CGSizeMake(44.0, 44.0);
    [prevSlotBtn setImage:[UIImage systemImageNamed:@"chevron.left" withConfiguration:chevCfg] forState:UIControlStateNormal];
    prevSlotBtn.tintColor = [EBLabTheme inkSecondary];
    prevSlotBtn.accessibilityLabel = @"上一实验桌位";
    [prevSlotBtn addTarget:self action:@selector(onTapPrevSlot) forControlEvents:UIControlEventTouchUpInside];
    [EBLabTheme attachPressFeedbackToButton:prevSlotBtn];
    [prevSlotBtn.widthAnchor constraintEqualToConstant:36.0].active = YES;
    [prevSlotBtn.heightAnchor constraintEqualToConstant:36.0].active = YES;

    EBExpandedHitButton *nextSlotBtn = [EBExpandedHitButton buttonWithType:UIButtonTypeSystem];
    nextSlotBtn.minHitSize = CGSizeMake(44.0, 44.0);
    [nextSlotBtn setImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chevCfg] forState:UIControlStateNormal];
    nextSlotBtn.tintColor = [EBLabTheme inkSecondary];
    nextSlotBtn.accessibilityLabel = @"下一实验桌位";
    [nextSlotBtn addTarget:self action:@selector(onTapNextSlot) forControlEvents:UIControlEventTouchUpInside];
    [EBLabTheme attachPressFeedbackToButton:nextSlotBtn];
    [nextSlotBtn.widthAnchor constraintEqualToConstant:36.0].active = YES;
    [nextSlotBtn.heightAnchor constraintEqualToConstant:36.0].active = YES;

    _zoneTitleLabel = [[UILabel alloc] init];
    _zoneTitleLabel.font = [EBLabTheme serifTitleFontOfSize:13.5];
    _zoneTitleLabel.textColor = [EBLabTheme inkPrimary];
    [_zoneTitleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];

    _zoneMetaLabel = [[UILabel alloc] init];
    _zoneMetaLabel.font = [EBLabTheme monoMetricFontOfSize:11.0 weight:UIFontWeightMedium];
    _zoneMetaLabel.textColor = [EBLabTheme inkMuted];
    [_zoneMetaLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *zoneTitleRow = [[UIStackView alloc] initWithArrangedSubviews:@[_zoneTitleLabel, _zoneMetaLabel]];
    zoneTitleRow.axis = UILayoutConstraintAxisHorizontal;
    zoneTitleRow.alignment = UIStackViewAlignmentFirstBaseline;
    zoneTitleRow.spacing = 6.0;

    _slotDotViews = [NSMutableArray arrayWithCapacity:5];
    _slotDotWidthConstraints = [NSMutableArray arrayWithCapacity:5];
    UIStackView *dotsStack = [[UIStackView alloc] init];
    dotsStack.axis = UILayoutConstraintAxisHorizontal;
    dotsStack.spacing = 7.0;
    dotsStack.alignment = UIStackViewAlignmentCenter;
    for (NSInteger i = 0; i < 5; ++i) {
        EBExpandedHitButton *dotBtn = [EBExpandedHitButton buttonWithType:UIButtonTypeCustom];
        dotBtn.minHitSize = CGSizeMake(14.0, 32.0); // Non-overlapping expanded vertical touch target
        dotBtn.tag = i;
        dotBtn.layer.cornerRadius = 2.5;
        dotBtn.accessibilityLabel = [NSString stringWithFormat:@"实验桌第 %ld 号位", (long)(i + 1)];
        dotBtn.translatesAutoresizingMaskIntoConstraints = NO;
        [dotBtn addTarget:self action:@selector(onTapSlotDot:) forControlEvents:UIControlEventTouchUpInside];
        NSLayoutConstraint *w = [dotBtn.widthAnchor constraintEqualToConstant:(i == 0 ? 18.0 : 5.0)];
        w.active = YES;
        [dotBtn.heightAnchor constraintEqualToConstant:5.0].active = YES;
        [_slotDotViews addObject:dotBtn];
        [_slotDotWidthConstraints addObject:w];
        [dotsStack addArrangedSubview:dotBtn];
    }

    UIStackView *zoneCenter = [[UIStackView alloc] initWithArrangedSubviews:@[zoneTitleRow, dotsStack]];
    zoneCenter.axis = UILayoutConstraintAxisVertical;
    zoneCenter.alignment = UIStackViewAlignmentCenter;
    zoneCenter.spacing = 5.0;

    UIStackView *zoneRow = [[UIStackView alloc] initWithArrangedSubviews:@[prevSlotBtn, zoneCenter, nextSlotBtn]];
    zoneRow.axis = UILayoutConstraintAxisHorizontal;
    zoneRow.alignment = UIStackViewAlignmentCenter;
    zoneRow.spacing = 4.0;
    zoneRow.translatesAutoresizingMaskIntoConstraints = NO;
    [_zonePill.contentView addSubview:zoneRow];

    // Offline catch-up compact 1-line frosted notice
    _bannerView = [EBLabTheme frostedSheetViewWithCornerRadius:[EBLabTheme radiusMedium]];
    _bannerView.contentView.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.94];
    _bannerView.hidden = YES;
    _bannerView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_bannerView];

    UIView *bannerDot = [[UIView alloc] init];
    bannerDot.backgroundColor = [EBLabTheme amberWarn];
    bannerDot.layer.cornerRadius = 3.0;
    bannerDot.translatesAutoresizingMaskIntoConstraints = NO;
    [bannerDot.widthAnchor constraintEqualToConstant:6.0].active = YES;
    [bannerDot.heightAnchor constraintEqualToConstant:6.0].active = YES;

    _bannerLabel = [[UILabel alloc] init];
    _bannerLabel.font = [EBLabTheme bodyMediumFontOfSize:12.0];
    _bannerLabel.textColor = [EBLabTheme inkPrimary];
    _bannerLabel.numberOfLines = 1;
    _bannerLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_bannerLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    UIImageSymbolConfiguration *xCfg = [UIImageSymbolConfiguration configurationWithPointSize:11.0 weight:UIImageSymbolWeightSemibold];
    UIImageView *closeMark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"xmark" withConfiguration:xCfg]];
    closeMark.tintColor = [EBLabTheme inkMuted];
    [closeMark setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [closeMark setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *bannerRow = [[UIStackView alloc] initWithArrangedSubviews:@[bannerDot, _bannerLabel, closeMark]];
    bannerRow.axis = UILayoutConstraintAxisHorizontal;
    bannerRow.alignment = UIStackViewAlignmentCenter;
    bannerRow.spacing = 8.0;
    bannerRow.translatesAutoresizingMaskIntoConstraints = NO;
    [_bannerView.contentView addSubview:bannerRow];
    [_bannerView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapDismissBanner)]];

    // Floating frosted bottom specimen dock (20pt outer + 16pt inset -> 12pt inner buttons)
    _dockShadowHost = [[UIView alloc] init];
    _dockShadowHost.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    _dockShadowHost.layer.shadowOpacity = 0.08f;
    _dockShadowHost.layer.shadowRadius = 18.0;
    _dockShadowHost.layer.shadowOffset = CGSizeMake(0, 8);
    _dockShadowHost.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_dockShadowHost];

    _dockSheet = [EBLabTheme frostedSheetViewWithCornerRadius:[EBLabTheme radiusLarge]];
    _dockSheet.translatesAutoresizingMaskIntoConstraints = NO;
    [_dockShadowHost addSubview:_dockSheet];

    _dockContentStack = [[UIStackView alloc] init];
    _dockContentStack.axis = UILayoutConstraintAxisVertical;
    _dockContentStack.spacing = 12.0;
    _dockContentStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_dockSheet.contentView addSubview:_dockContentStack];

    // Persistent filled specimen dock views
    _bottleNameLabel = [[UILabel alloc] init];
    _bottleNameLabel.font = [EBLabTheme serifTitleFontOfSize:21.0];
    _bottleNameLabel.textColor = [EBLabTheme inkPrimary];
    _bottleNameLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    _statusDotView = [[UIView alloc] init];
    _statusDotView.layer.cornerRadius = 3.0;
    _statusDotView.translatesAutoresizingMaskIntoConstraints = NO;
    [_statusDotView.widthAnchor constraintEqualToConstant:6.0].active = YES;
    [_statusDotView.heightAnchor constraintEqualToConstant:6.0].active = YES;

    _statusTextLabel = [[UILabel alloc] init];
    _statusTextLabel.font = [EBLabTheme bodyMediumFontOfSize:12.5];
    _statusTextLabel.textColor = [EBLabTheme mossAccent];
    [_statusTextLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_statusTextLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    _dayLabel = [[UILabel alloc] init];
    _dayLabel.font = [EBLabTheme monoMetricFontOfSize:12.5 weight:UIFontWeightRegular];
    _dayLabel.textColor = [EBLabTheme inkMuted];
    _dayLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    UIView *metaSpacer = [[UIView alloc] init];
    [metaSpacer setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *metaRow = [[UIStackView alloc] initWithArrangedSubviews:@[_statusDotView, _statusTextLabel, _dayLabel, metaSpacer]];
    metaRow.axis = UILayoutConstraintAxisHorizontal;
    metaRow.spacing = 5.0;
    metaRow.alignment = UIStackViewAlignmentCenter;

    UIStackView *headerStack = [[UIStackView alloc] initWithArrangedSubviews:@[_bottleNameLabel, metaRow]];
    headerStack.axis = UILayoutConstraintAxisVertical;
    headerStack.spacing = 4.0;

    UIView *rule = [[UIView alloc] init];
    rule.backgroundColor = [EBLabTheme hairlineColor];
    [rule.heightAnchor constraintEqualToConstant:0.5].active = YES;

    UIView *o2Col = [self vitalColumnWithTitle:@"氧气" outValueLabel:&_o2ValueLabel];
    UIView *rhCol = [self vitalColumnWithTitle:@"湿度" outValueLabel:&_rhValueLabel];
    UIView *tempCol = [self vitalColumnWithTitle:@"温度" outValueLabel:&_tempValueLabel];
    UIStackView *vitals = [[UIStackView alloc] initWithArrangedSubviews:@[o2Col, rhCol, tempCol]];
    vitals.axis = UILayoutConstraintAxisHorizontal;
    vitals.distribution = UIStackViewDistributionFillEqually;
    vitals.alignment = UIStackViewAlignmentCenter;

    _enterBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_enterBtn setTitle:@"进入观察" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:_enterBtn primary:YES];
    [_enterBtn addTarget:self action:@selector(onTapEnterDetail) forControlEvents:UIControlEventTouchUpInside];

    _newBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *plusCfg = [UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightMedium];
    [_newBtn setImage:[UIImage systemImageNamed:@"plus" withConfiguration:plusCfg] forState:UIControlStateNormal];
    [_newBtn setTitle:@"新建" forState:UIControlStateNormal];
    _newBtn.accessibilityLabel = @"在空位新建生态瓶";
    [EBLabTheme styleInkButton:_newBtn primary:NO];
    _newBtn.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 16);
    _newBtn.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
    [_newBtn.heightAnchor constraintEqualToConstant:46.0].active = YES;
    [_newBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_newBtn setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_newBtn addTarget:self action:@selector(onTapCreatePrimary) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *btnRow = [[UIStackView alloc] initWithArrangedSubviews:@[_enterBtn, _newBtn]];
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.spacing = 10.0;

    _filledDockStack = [[UIStackView alloc] initWithArrangedSubviews:@[headerStack, rule, vitals, btnRow]];
    _filledDockStack.axis = UILayoutConstraintAxisVertical;
    _filledDockStack.spacing = 12.0;

    // Persistent empty slot dock views
    _emptyTitleLabel = [[UILabel alloc] init];
    _emptyTitleLabel.font = [EBLabTheme serifTitleFontOfSize:19.0];
    _emptyTitleLabel.textColor = [EBLabTheme inkPrimary];
    _emptyTitleLabel.textAlignment = NSTextAlignmentCenter;
    _emptyTitleLabel.text = @"空置实验位";

    _emptySubLabel = [[UILabel alloc] init];
    _emptySubLabel.numberOfLines = 0;
    _emptySubLabel.textAlignment = NSTextAlignmentCenter;

    _emptyCreateBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_emptyCreateBtn setTitle:@"+ 在此培育新生态瓶" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:_emptyCreateBtn primary:YES];
    [_emptyCreateBtn addTarget:self action:@selector(onTapCreatePrimary) forControlEvents:UIControlEventTouchUpInside];

    _emptyDockStack = [[UIStackView alloc] initWithArrangedSubviews:@[_emptyTitleLabel, _emptySubLabel, _emptyCreateBtn]];
    _emptyDockStack.axis = UILayoutConstraintAxisVertical;
    _emptyDockStack.spacing = 12.0;
    _emptyDockStack.hidden = YES;

    [_dockContentStack addArrangedSubview:_filledDockStack];
    [_dockContentStack addArrangedSubview:_emptyDockStack];

    UISwipeGestureRecognizer *swipeLeft = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onTapNextSlot)];
    swipeLeft.direction = UISwipeGestureRecognizerDirectionLeft;
    [_dockShadowHost addGestureRecognizer:swipeLeft];
    UISwipeGestureRecognizer *swipeRight = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onTapPrevSlot)];
    swipeRight.direction = UISwipeGestureRecognizerDirectionRight;
    [_dockShadowHost addGestureRecognizer:swipeRight];

    UISwipeGestureRecognizer *zoneSwipeL = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onTapNextSlot)];
    zoneSwipeL.direction = UISwipeGestureRecognizerDirectionLeft;
    [_zoneShadowHost addGestureRecognizer:zoneSwipeL];
    UISwipeGestureRecognizer *zoneSwipeR = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onTapPrevSlot)];
    zoneSwipeR.direction = UISwipeGestureRecognizerDirectionRight;
    [_zoneShadowHost addGestureRecognizer:zoneSwipeR];

    [NSLayoutConstraint activateConstraints:@[
        [_zoneShadowHost.bottomAnchor constraintEqualToAnchor:_dockShadowHost.topAnchor constant:-10],
        [_zoneShadowHost.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_zoneShadowHost.widthAnchor constraintGreaterThanOrEqualToConstant:248.0],
        [_zoneShadowHost.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-36.0],

        [_zonePill.topAnchor constraintEqualToAnchor:_zoneShadowHost.topAnchor],
        [_zonePill.bottomAnchor constraintEqualToAnchor:_zoneShadowHost.bottomAnchor],
        [_zonePill.leadingAnchor constraintEqualToAnchor:_zoneShadowHost.leadingAnchor],
        [_zonePill.trailingAnchor constraintEqualToAnchor:_zoneShadowHost.trailingAnchor],

        [zoneRow.topAnchor constraintEqualToAnchor:_zonePill.contentView.topAnchor constant:3],
        [zoneRow.bottomAnchor constraintEqualToAnchor:_zonePill.contentView.bottomAnchor constant:-3],
        [zoneRow.leadingAnchor constraintEqualToAnchor:_zonePill.contentView.leadingAnchor constant:4],
        [zoneRow.trailingAnchor constraintEqualToAnchor:_zonePill.contentView.trailingAnchor constant:-4],

        [_bannerView.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [_bannerView.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_bannerView.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-40.0],
        [bannerRow.topAnchor constraintEqualToAnchor:_bannerView.contentView.topAnchor constant:7],
        [bannerRow.bottomAnchor constraintEqualToAnchor:_bannerView.contentView.bottomAnchor constant:-7],
        [bannerRow.leadingAnchor constraintEqualToAnchor:_bannerView.contentView.leadingAnchor constant:12],
        [bannerRow.trailingAnchor constraintEqualToAnchor:_bannerView.contentView.trailingAnchor constant:-12],

        [_dockShadowHost.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],
        [_dockShadowHost.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [_dockShadowHost.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],

        [_dockSheet.topAnchor constraintEqualToAnchor:_dockShadowHost.topAnchor],
        [_dockSheet.bottomAnchor constraintEqualToAnchor:_dockShadowHost.bottomAnchor],
        [_dockSheet.leadingAnchor constraintEqualToAnchor:_dockShadowHost.leadingAnchor],
        [_dockSheet.trailingAnchor constraintEqualToAnchor:_dockShadowHost.trailingAnchor],

        [_dockContentStack.topAnchor constraintEqualToAnchor:_dockSheet.contentView.topAnchor constant:14],
        [_dockContentStack.bottomAnchor constraintEqualToAnchor:_dockSheet.contentView.bottomAnchor constant:-14],
        [_dockContentStack.leadingAnchor constraintEqualToAnchor:_dockSheet.contentView.leadingAnchor constant:16],
        [_dockContentStack.trailingAnchor constraintEqualToAnchor:_dockSheet.contentView.trailingAnchor constant:-16],
    ]];
}

- (void)syncUIThrottled {
    if (!_isVisible) { return; }
    [self syncSceneToFocusedSlotForce:NO];
    [self updateDockContent];
}

- (void)rebuildSlotSceneAndUI {
    [self syncSceneToFocusedSlotForce:YES];
    [self updateDockContent];
}

- (void)syncSceneToFocusedSlotForce:(BOOL)force {
    if (_focusedSlot < 0 || _focusedSlot >= (NSInteger)_vm.slots.count) { return; }
    EBDeskSlotItem *item = _vm.slots[_focusedSlot];

    _zoneTitleLabel.text = item.zoneTitle;
    _zoneMetaLabel.text = [NSString stringWithFormat:@"%.0f μmol", item.defaultLightIntensityUmol];

    NSUInteger occMask = 0;
    for (NSInteger i = 0; i < (NSInteger)_vm.slots.count && i < 16; ++i) {
        if (_vm.slots[i].record != nil) { occMask |= (1u << i); }
    }
    BOOL dotsChanged = force || (_lastDotFocusedSlot != _focusedSlot) || (_lastDotOccupancyMask != occMask);
    if (dotsChanged) {
        _lastDotFocusedSlot = _focusedSlot;
        _lastDotOccupancyMask = occMask;
        BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
        void (^updateDots)(void) = ^{
            for (NSInteger i = 0; i < (NSInteger)self->_slotDotViews.count && i < (NSInteger)self->_vm.slots.count; ++i) {
                BOOL active = (i == self->_focusedSlot);
                BOOL occupied = (self->_vm.slots[i].record != nil);
                self->_slotDotWidthConstraints[i].constant = active ? 16.0 : (occupied ? 5.0 : 4.0);
                self->_slotDotViews[i].backgroundColor = active
                    ? [EBLabTheme mossAccent]
                    : (occupied ? [[EBLabTheme mossAccent] colorWithAlphaComponent:0.35] : [EBLabTheme hairlineColor]);
            }
            [self->_zonePill.contentView layoutIfNeeded];
        };
        if (force && !reduceMotion) {
            [UIView animateWithDuration:0.20 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:updateDots completion:nil];
        } else {
            updateDots();
        }
    }

    // Keep Desk showcase zone lighting rock-steady (never flicker across diurnal ticks on Desk)
    _sceneBuilder.preserveZoneLighting = YES;

    if (item.record) {
        NSString *sig = [self bottleSignatureForRecord:item.record];
        BOOL bottleChanged = ![_lastBuiltBottleSignature isEqualToString:sig];
        if (bottleChanged) {
            _lastBuiltBottleID = [item.record.bottleID copy];
            _lastBuiltBottleSignature = sig;
            uint32_t seed = [EBBottleSceneBuilder visualSeedForIdentifier:item.record.bottleID config:item.record.config];
            [_sceneBuilder rebuildBottleContentsWithConfig:item.record.config visualSeed:seed];
            _sceneBuilder.soilNode.rootNode.hidden = NO;
            _lastAppliedSimMinute = -1.0;
        }
        BOOL needsVisualSync = (_lastAppliedSimMinute < 0.0) || fabs(item.snapshot.simTimeMinutes - _lastAppliedSimMinute) >= 30.0;
        if (item.snapshot && needsVisualSync) {
            _lastAppliedSimMinute = item.snapshot.simTimeMinutes;
            EBVisualState *vs = [_visualMapper visualStateFromPrevious:nil current:item.snapshot alpha:1.0
                                                       lightPos:item.lightPos
                                                   wallPhaseSec:0.0];
            [SCNTransaction begin];
            [SCNTransaction setDisableActions:YES];
            [_sceneBuilder applyVisualState:vs moldTexture:nil deltaTime:0.016];
            [SCNTransaction commit];
        }
        if (_lastLitSlot != _focusedSlot) {
            _lastLitSlot = _focusedSlot;
            [SCNTransaction begin];
            [SCNTransaction setDisableActions:YES];
            [_sceneBuilder setLightingForZonePosition:item.lightPos intensityUmol:item.defaultLightIntensityUmol];
            [_sceneBuilder updateForCameraWorldPosition:_cameraController.cameraWorldPosition];
            [SCNTransaction commit];
        }
    } else {
        NSString *ghostID = [NSString stringWithFormat:@"empty_%ld", (long)_focusedSlot];
        if (![_lastBuiltBottleSignature isEqualToString:ghostID]) {
            _lastBuiltBottleID = ghostID;
            _lastBuiltBottleSignature = ghostID;
            EBBottleConfig *emptyCfg = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
                @"lightPos": @(item.lightPos),
                @"lightIntensityUmol": @(item.defaultLightIntensityUmol),
                @"plants": @[],
            }];
            [_sceneBuilder rebuildBottleContentsWithConfig:emptyCfg];
            _sceneBuilder.soilNode.rootNode.hidden = YES;
            _lastLitSlot = -1;
        }
        if (_lastLitSlot != _focusedSlot) {
            _lastLitSlot = _focusedSlot;
            [SCNTransaction begin];
            [SCNTransaction setDisableActions:YES];
            [_sceneBuilder setLightingForZonePosition:item.lightPos intensityUmol:item.defaultLightIntensityUmol];
            [_sceneBuilder updateForCameraWorldPosition:_cameraController.cameraWorldPosition];
            [SCNTransaction commit];
        }
    }
}

- (UIView *)vitalColumnWithTitle:(NSString *)title outValueLabel:(UILabel *__strong *)outVal {
    UILabel *t = [[UILabel alloc] init];
    t.font = [EBLabTheme bodyFontOfSize:11.0];
    t.textColor = [EBLabTheme inkMuted];
    t.text = title;
    t.textAlignment = NSTextAlignmentCenter;

    UILabel *v = [[UILabel alloc] init];
    v.font = [EBLabTheme monoMetricFontOfSize:17.0 weight:UIFontWeightMedium];
    v.textColor = [EBLabTheme inkPrimary];
    v.text = @"--";
    v.textAlignment = NSTextAlignmentCenter;
    if (outVal) { *outVal = v; }

    UIStackView *col = [[UIStackView alloc] initWithArrangedSubviews:@[t, v]];
    col.axis = UILayoutConstraintAxisVertical;
    col.spacing = 2.0;
    col.alignment = UIStackViewAlignmentCenter;
    return col;
}

- (NSInteger)firstFreeSlotIndex {
    for (EBDeskSlotItem *slot in _vm.slots) {
        if (!slot.record) { return slot.slotIndex; }
    }
    return NSNotFound;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_zoneShadowHost && !CGRectIsEmpty(_zoneShadowHost.bounds)) {
        _zoneShadowHost.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_zoneShadowHost.bounds cornerRadius:18.0].CGPath;
    }
    if (_dockShadowHost && !CGRectIsEmpty(_dockShadowHost.bounds)) {
        _dockShadowHost.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_dockShadowHost.bounds cornerRadius:[EBLabTheme radiusLarge]].CGPath;
    }
}

- (void)updateDockContent {
    if (_focusedSlot < 0 || _focusedSlot >= (NSInteger)_vm.slots.count) { return; }
    EBDeskSlotItem *item = _vm.slots[_focusedSlot];

    if (_vm.catchUpBannerText.length > 0) {
        _bannerView.hidden = NO;
        _bannerView.alpha = 1.0;
        _bannerLabel.text = _vm.catchUpBannerText;
    } else {
        _bannerView.hidden = YES;
    }

    BOOL hasRecord = (item.record != nil);
    _filledDockStack.hidden = !hasRecord;
    _emptyDockStack.hidden = hasRecord;

    if (hasRecord) {
        _bottleNameLabel.text = item.record.name;
        UIColor *stampColor = [EBLabTheme mossAccent];
        if (item.snapshot.status == EBBottleStatusWarning) { stampColor = [EBLabTheme amberWarn]; }
        else if (item.snapshot.status >= EBBottleStatusEndangered) { stampColor = [EBLabTheme rustDanger]; }
        _statusDotView.backgroundColor = stampColor;
        _statusTextLabel.textColor = stampColor;
        _statusTextLabel.text = [_vm statusTitleForSnapshot:item.snapshot];

        double days = item.snapshot ? (item.snapshot.simTimeMinutes / 1440.0) : (item.record.lastSimMinutes / 1440.0);
        NSString *weatherTag = @"晴朗";
        if (item.snapshot) {
            if (item.snapshot.weatherTempOffsetC <= -2.0) { weatherTag = @"寒潮"; }
            else if (item.snapshot.weatherTempOffsetC >= 2.0) { weatherTag = @"热浪"; }
            else if (item.snapshot.weatherLightMult < 0.80) { weatherTag = @"阴雨"; }
        }
        NSMutableString *dayStr = [NSMutableString stringWithFormat:@"· 第 %.1f 天 · %@ · %@", days, weatherTag, item.zoneTitle];
        if (item.generation > 0) {
            [dayStr appendFormat:@" · F%ld", (long)item.generation];
        }
        if (days >= 7.0 && item.isPureSealed) {
            [dayStr appendString:@" · 纯密闭"];
        }
        _dayLabel.text = dayStr;
        if (item.snapshot) {
            _o2ValueLabel.attributedText = [EBLabTheme attributedMetricValue:[NSString stringWithFormat:@"%.1f", item.snapshot.airO2Frac * 100.0]
                                                                        unit:@"%"
                                                                   valueSize:17.0
                                                                      weight:UIFontWeightMedium
                                                                       color:[EBLabTheme inkPrimary]];

            // Show informative moisture state + trend instead of static 98% RH (check severe waterlogging first)
            double wfps = item.snapshot.meanSoilWFPS;
            double rh = item.snapshot.airRH;
            NSString *moistState = @"润泽";
            UIColor *moistCol = [EBLabTheme mossAccent];
            if (wfps > 0.84) {
                moistState = @"过涝 ↑";
                moistCol = [EBLabTheme rustDanger];
            } else if (wfps > 0.72 || (rh > 0.96 && wfps > 0.62)) {
                moistState = @"偏湿 ↑";
                moistCol = [EBLabTheme amberWarn];
            } else if (wfps < 0.28 || rh < 0.65) {
                moistState = @"偏干 ↓";
                moistCol = [EBLabTheme amberWarn];
            }
            _rhValueLabel.attributedText = [EBLabTheme attributedMetricValue:moistState
                                                                        unit:[NSString stringWithFormat:@"%.0f%%", wfps * 100.0]
                                                                   valueSize:15.0
                                                                      weight:UIFontWeightSemibold
                                                                       color:moistCol];

            _tempValueLabel.attributedText = [EBLabTheme attributedMetricValue:[NSString stringWithFormat:@"%.1f", item.snapshot.airTempC]
                                                                          unit:@"°C"
                                                                     valueSize:17.0
                                                                        weight:UIFontWeightMedium
                                                                         color:[EBLabTheme inkPrimary]];
        } else {
            _o2ValueLabel.text = @"--";
            _rhValueLabel.text = @"--";
            _tempValueLabel.text = @"--";
        }
        _newBtn.hidden = ([self firstFreeSlotIndex] == NSNotFound);
    } else {
        NSString *desc = [NSString stringWithFormat:@"%@ · %.0f μmol", item.zoneSubtitle, item.defaultLightIntensityUmol];
        NSMutableAttributedString *attr = [[EBLabTheme attributedBodyText:desc
                                                                 fontSize:13.0
                                                                    color:[EBLabTheme inkSecondary]
                                                              lineSpacing:4.0] mutableCopy];
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.lineSpacing = 4.0;
        ps.alignment = NSTextAlignmentCenter;
        ps.lineBreakStrategy = NSLineBreakStrategyStandard;
        [attr addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, attr.length)];
        _emptySubLabel.attributedText = attr;
    }
}

#pragma mark - Actions

- (void)animateBottleSlotTransitionForward:(BOOL)forward {
    [_slotHaptic selectionChanged];
    [_slotHaptic prepare];
    SCNNode *bottleNode = _sceneBuilder.bottleRootNode;
    if (!bottleNode || UIAccessibilityIsReduceMotionEnabled()) { return; }

    float restY = bottleNode.position.y;
    float slideDX = forward ? 0.082f : -0.082f;
    [SCNTransaction begin];
    [SCNTransaction setDisableActions:YES];
    bottleNode.opacity = 0.0;
    bottleNode.scale = SCNVector3Make(0.96f, 0.96f, 0.96f);
    bottleNode.position = SCNVector3Make(slideDX, restY, 0.0f);
    [SCNTransaction commit];

    // Smooth camera pan glide along the workbench while incoming vessel slides into place
    SCNNode *cam = _cameraController.cameraNode;
    SCNVector3 camRest = cam.position;
    [SCNTransaction begin];
    [SCNTransaction setDisableActions:YES];
    cam.position = SCNVector3Make(camRest.x + (forward ? 0.045f : -0.045f), camRest.y, camRest.z);
    [SCNTransaction commit];

    [SCNTransaction begin];
    [SCNTransaction setAnimationDuration:0.32];
    [SCNTransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    bottleNode.opacity = 1.0;
    bottleNode.scale = SCNVector3Make(1.0f, 1.0f, 1.0f);
    bottleNode.position = SCNVector3Make(0.0f, restY, 0.0f);
    cam.position = camRest;
    [SCNTransaction commit];
}

- (void)onTapSlotDot:(UIButton *)btn {
    NSInteger target = btn.tag;
    if (target < 0 || target >= 5 || target == _focusedSlot) { return; }
    BOOL forward = (target > _focusedSlot);
    _focusedSlot = target;
    [EBLabTheme animatePageTurnInView:_dockShadowHost forward:forward];
    [self rebuildSlotSceneAndUI];
    [self animateBottleSlotTransitionForward:forward];
}

- (void)onTapPrevSlot {
    _focusedSlot = (_focusedSlot + 4) % 5;
    [EBLabTheme animatePageTurnInView:_dockShadowHost forward:NO];
    [self rebuildSlotSceneAndUI];
    [self animateBottleSlotTransitionForward:NO];
}

- (void)onTapNextSlot {
    _focusedSlot = (_focusedSlot + 1) % 5;
    [EBLabTheme animatePageTurnInView:_dockShadowHost forward:YES];
    [self rebuildSlotSceneAndUI];
    [self animateBottleSlotTransitionForward:YES];
}

- (void)onTapEnterDetail {
    if (self.navigationController && self.navigationController.topViewController != self) { return; }
    if (_focusedSlot < 0 || _focusedSlot >= (NSInteger)_vm.slots.count) { return; }
    EBBottleRecord *rec = _vm.slots[_focusedSlot].record;
    if (rec) { [_coordinator openDetailForBottleID:rec.bottleID]; }
}

- (void)onTapCreatePrimary {
    NSInteger targetSlot = _focusedSlot;
    if (targetSlot >= 0 && targetSlot < (NSInteger)_vm.slots.count && _vm.slots[targetSlot].record != nil) {
        NSInteger freeSlot = [self firstFreeSlotIndex];
        if (freeSlot != NSNotFound) { targetSlot = freeSlot; }
    }
    [_coordinator openCreationForDeskSlot:targetSlot prefillConfig:nil];
}

- (void)onTapDismissBanner {
    [UIView animateWithDuration:0.16 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self->_bannerView.alpha = 0.0;
    } completion:^(BOOL finished) {
        self->_bannerView.alpha = 1.0;
        [self->_vm dismissCatchUpBanner];
    }];
}
- (void)onTapShelf { [_coordinator openShelf]; }
- (void)onTapCodex { [_coordinator openCodex]; }

- (void)onTapContracts {
    [_vm reload];
    EBLabContractsSheetViewController *vc = [[EBLabContractsSheetViewController alloc] initWithContracts:_vm.labContractsSummary];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    if (sheet) {
        sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
        sheet.prefersGrabberVisible = YES;
    }
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)bottleCameraDidTapGlass {
    [_sceneBuilder triggerGlassTapImpulse];
}

@end
