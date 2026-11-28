#import "EBCreationViewController.h"
#import "EBLabTheme.h"
#import "EBLabStickyNoteView.h"
#import "EBLabRadarChartView.h"
#import "EBBottleSceneBuilder.h"
#import "EBBottleCameraController.h"
#import "EBRecipeCodeService.h"
#import <SceneKit/SceneKit.h>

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
    EBLabStickyNoteView *_stickyNote;
    UIScrollView *_stepScroll;
    UIStackView *_stepContentStack;
    UIButton *_prevBtn;
    UIButton *_nextBtn;

    EBLabRadarChartView *_radarView;
    NSMutableArray<UISlider *> *_substrateSliders;
    NSMutableArray<UILabel *> *_substrateValueLabels;
    UILabel *_waterWFPSLabel;
    UILabel *_tempValueLabel;
    NSInteger _selectedPlacedIndex;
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
    _scnView.antialiasingMode = SCNAntialiasingModeMultisampling4X;
    _scnView.preferredFramesPerSecond = 30;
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
    _zoomStageBtn.backgroundColor = [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:0.88];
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

    _sceneHintPill = [EBLabTheme frostedSheetViewWithCornerRadius:12.0];
    _sceneHintPill.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_sceneHintPill];

    _sceneHintLabel = [[UILabel alloc] init];
    _sceneHintLabel.font = [EBLabTheme monoMetricFontOfSize:11.0 weight:UIFontWeightMedium];
    _sceneHintLabel.textColor = [EBLabTheme inkSecondary];
    _sceneHintLabel.textAlignment = NSTextAlignmentCenter;
    _sceneHintLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_sceneHintPill.contentView addSubview:_sceneHintLabel];

    // Frosted studio lower sheet
    UIVisualEffectView *sheet = [EBLabTheme frostedSheetViewWithCornerRadius:24.0];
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
    _stepHeaderLabel.font = [EBLabTheme serifTitleFontOfSize:18.5];
    _stepHeaderLabel.textColor = [EBLabTheme inkPrimary];
    _stepHeaderLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [sheetContent addSubview:_stepHeaderLabel];

    _stickyNote = [[EBLabStickyNoteView alloc] init];
    _stickyNote.translatesAutoresizingMaskIntoConstraints = NO;
    [sheetContent addSubview:_stickyNote];

    _stepScroll = [[UIScrollView alloc] init];
    _stepScroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _stepScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [sheetContent addSubview:_stepScroll];

    _stepContentStack = [[UIStackView alloc] init];
    _stepContentStack.axis = UILayoutConstraintAxisVertical;
    _stepContentStack.spacing = 12.0;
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

    _scnViewHeightConstraint = [_scnView.heightAnchor constraintEqualToAnchor:self.view.heightAnchor multiplier:0.42];
    [NSLayoutConstraint activateConstraints:@[
        [_scnView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_scnView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_scnView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        _scnViewHeightConstraint,

        [stageToolbar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:6],
        [stageToolbar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-14],

        [_sceneHintPill.bottomAnchor constraintEqualToAnchor:sheet.topAnchor constant:-8],
        [_sceneHintPill.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_sceneHintPill.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor constant:-32],

        [_sceneHintLabel.topAnchor constraintEqualToAnchor:_sceneHintPill.contentView.topAnchor constant:4],
        [_sceneHintLabel.bottomAnchor constraintEqualToAnchor:_sceneHintPill.contentView.bottomAnchor constant:-4],
        [_sceneHintLabel.leadingAnchor constraintEqualToAnchor:_sceneHintPill.contentView.leadingAnchor constant:10],
        [_sceneHintLabel.trailingAnchor constraintEqualToAnchor:_sceneHintPill.contentView.trailingAnchor constant:-10],

        [sheet.topAnchor constraintEqualToAnchor:_scnView.bottomAnchor constant:-22],
        [sheet.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [sheet.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [sheet.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [progressRow.topAnchor constraintEqualToAnchor:sheetContent.topAnchor constant:14],
        [progressRow.leadingAnchor constraintEqualToAnchor:sheetContent.leadingAnchor constant:18],
        [progressRow.trailingAnchor constraintEqualToAnchor:sheetContent.trailingAnchor constant:-18],

        [_stepHeaderLabel.topAnchor constraintEqualToAnchor:progressRow.bottomAnchor constant:10],
        [_stepHeaderLabel.leadingAnchor constraintEqualToAnchor:sheetContent.leadingAnchor constant:18],
        [_stepHeaderLabel.trailingAnchor constraintEqualToAnchor:sheetContent.trailingAnchor constant:-18],

        [_stickyNote.topAnchor constraintEqualToAnchor:_stepHeaderLabel.bottomAnchor constant:8],
        [_stickyNote.leadingAnchor constraintEqualToAnchor:sheetContent.leadingAnchor constant:18],
        [_stickyNote.trailingAnchor constraintEqualToAnchor:sheetContent.trailingAnchor constant:-18],

        [_stepScroll.topAnchor constraintEqualToAnchor:_stickyNote.bottomAnchor constant:10],
        [_stepScroll.leadingAnchor constraintEqualToAnchor:sheetContent.leadingAnchor],
        [_stepScroll.trailingAnchor constraintEqualToAnchor:sheetContent.trailingAnchor],
        [_stepScroll.bottomAnchor constraintEqualToAnchor:btnRow.topAnchor constant:-10],

        [_stepContentStack.topAnchor constraintEqualToAnchor:_stepScroll.contentLayoutGuide.topAnchor constant:4],
        [_stepContentStack.bottomAnchor constraintEqualToAnchor:_stepScroll.contentLayoutGuide.bottomAnchor constant:-12],
        [_stepContentStack.leadingAnchor constraintEqualToAnchor:_stepScroll.contentLayoutGuide.leadingAnchor constant:18],
        [_stepContentStack.trailingAnchor constraintEqualToAnchor:_stepScroll.contentLayoutGuide.trailingAnchor constant:-18],
        [_stepContentStack.widthAnchor constraintEqualToAnchor:_stepScroll.frameLayoutGuide.widthAnchor constant:-36],

        [btnRow.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
        [btnRow.leadingAnchor constraintEqualToAnchor:sheetContent.leadingAnchor constant:18],
        [btnRow.trailingAnchor constraintEqualToAnchor:sheetContent.trailingAnchor constant:-18],
    ]];
}

- (void)setupPersistentScene {
    EBBottleConfig *cfg = [_vm buildConfig];
    _sceneBuilder = [[EBBottleSceneBuilder alloc] initWithConfig:cfg];
    _cameraController = [[EBBottleCameraController alloc] initWithScene:_sceneBuilder.scene
                                                                targetY:_sceneBuilder.bottleHeightM * 0.40f
                                                 enableMotionAndHaptics:NO];
    [_cameraController setDefaultDistance:0.46f];
    _scnView.scene = _sceneBuilder.scene;
    _scnView.pointOfView = _cameraController.cameraNode;
    [self refreshSceneHintText];
}

- (void)scheduleDebouncedPreviewUpdate {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performInPlacePreviewRebuild) object:nil];
    [self performSelector:@selector(performInPlacePreviewRebuild) withObject:nil afterDelay:0.06];
}

- (void)performInPlacePreviewRebuild {
    if (!_sceneBuilder) { return; }
    [_sceneBuilder rebuildBottleContentsWithConfig:[_vm buildConfig]];
    [_sceneBuilder highlightPlantAtIndex:(_uiPage == 1 ? _selectedPlacedIndex : -1)];
    [self refreshSceneHintText];
}

- (void)refreshSceneHintText {
    if (_uiPage == 1) {
        _sceneHintLabel.text = @"点拖瓶内土面可微调选中植株位置";
    } else {
        _sceneHintLabel.text = [NSString stringWithFormat:@"%.1fL · 植物 %ld 株 · 跳虫 %ld 只",
                                _vm.volumeL, (long)_vm.plants.count, (long)_vm.initSpringtails];
    }
    _sceneHintLabel.textColor = [EBLabTheme inkSecondary];
}

- (void)renderPageAnimated:(BOOL)animated forward:(BOOL)forward {
    NSArray *headers = @[
        @"1/4 · 瓶器与底层滤水",
        @"2/4 · 基质与植物群落",
        @"3/4 · 水分、跳虫与光线",
        @"4/4 · 命名封瓶入桌",
    ];
    NSArray *tipTitles = @[
        @"手账提示 · 容器与排水底",
        @"手账提示 · 透气骨架与留缝",
        @"手账提示 · 决定成败的三项核心参数",
        @"手账提示 · 物理守恒启动",
    ];
    NSArray *tipBodies = @[
        @"陶粒排水层接住多余积水避免烂根；薄层活性炭负责吸附腐败初期产生的毒素。",
        @"赤玉土等颗粒保持孔隙透气，腐叶土提供养分；植物间留出透气缝隙可减少冷凝起霉。",
        @"敏感性分析显示「初始浇水 / 跳虫控霉 / 放置光照」决定 85% 以上的长期存活走向。",
        @"封瓶后碳、氧、水严格守恒，所有冷凝水循环、生根长叶与竞争都由物理内核自行演化。",
    ];

    for (NSInteger i = 0; i < (NSInteger)_stepProgressBars.count; ++i) {
        _stepProgressBars[i].backgroundColor = (i <= _uiPage) ? [EBLabTheme mossAccent] : [EBLabTheme hairlineColor];
    }

    _stepHeaderLabel.text = headers[_uiPage];
    [_stickyNote setTitle:tipTitles[_uiPage]
                     body:tipBodies[_uiPage]
              accentColor:(_uiPage == 2) ? [EBLabTheme amberWarn] : [EBLabTheme mossAccent]
                 animated:animated];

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
    [_nextBtn setTitle:(_uiPage == 3 ? @"封瓶放入书桌" : @"下一步") forState:UIControlStateNormal];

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
        _dragModeBtn.backgroundColor = [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:0.90];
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
    UISegmentedControl *shapeSeg = [[UISegmentedControl alloc] initWithItems:@[@"球形瓶", @"玻璃卡扣罐", @"窄口梨形瓶"]];
    shapeSeg.selectedSegmentIndex = _vm.bottleShape;
    [EBLabTheme configureCompactSegmentedControl:shapeSeg];
    [shapeSeg addTarget:self action:@selector(onShapeChanged:) forControlEvents:UIControlEventValueChanged];

    NSInteger volIdx = (_vm.volumeL < 2.0) ? 0 : ((_vm.volumeL > 3.2) ? 2 : 1);
    UISegmentedControl *volSeg = [[UISegmentedControl alloc] initWithItems:@[@"迷你 1.5L", @"标准 2.5L", @"大型 4.0L"]];
    volSeg.selectedSegmentIndex = volIdx;
    [EBLabTheme configureCompactSegmentedControl:volSeg];
    [volSeg addTarget:self action:@selector(onVolumeChanged:) forControlEvents:UIControlEventValueChanged];

    [_stepContentStack addArrangedSubview:[self sectionLabel:@"玻璃容器"]];
    [_stepContentStack addArrangedSubview:shapeSeg];
    [_stepContentStack addArrangedSubview:volSeg];
    [_stepContentStack addArrangedSubview:[self switchRowWithTitle:@"铺设陶粒排水层（2.5 cm + 无纺布隔离）"
                                                                on:(_vm.drainageType != EBDrainageNone)
                                                          selector:@selector(onToggleDrainage:)]];
    [_stepContentStack addArrangedSubview:[self switchRowWithTitle:@"加入活性炭净水层（0.8 cm 吸附毒素）"
                                                                on:(_vm.charcoalThicknessCM > 0.1)
                                                          selector:@selector(onToggleCharcoal:)]];
}

- (void)buildPage1SubstrateAndPlants {
    UISegmentedControl *subPreset = [[UISegmentedControl alloc] initWithItems:@[@"均衡通气配方", @"湿润雨林配方", @"疏水多颗粒配方"]];
    subPreset.selectedSegmentIndex = UISegmentedControlNoSegment;
    [EBLabTheme configureCompactSegmentedControl:subPreset];
    [subPreset addTarget:self action:@selector(onSubstratePreset:) forControlEvents:UIControlEventValueChanged];
    [_stepContentStack addArrangedSubview:[self sectionLabel:@"土壤配比预设"]];
    [_stepContentStack addArrangedSubview:subPreset];

    UIButton *advBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [advBtn setTitle:(_showAdvancedRadar ? @"收起 6 基质与雷达图" : @"展开 6 基质雷达微调") forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:advBtn primary:NO];
    [advBtn addTarget:self action:@selector(onTapToggleRadar) forControlEvents:UIControlEventTouchUpInside];
    [_stepContentStack addArrangedSubview:advBtn];

    if (_showAdvancedRadar) {
        _radarView = [[EBLabRadarChartView alloc] init];
        [_radarView.heightAnchor constraintEqualToConstant:156.0].active = YES;
        [_radarView updateRetention:_vm.radarWaterRetention porosity:_vm.radarPorosity
                            organic:_vm.radarOrganicMatter drainage:_vm.radarDrainage];
        [_stepContentStack addArrangedSubview:_radarView];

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

    UIButton *recBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [recBtn setTitle:@"一键填入推荐群落（网纹草 + 铁线蕨 + 白发藓）" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:recBtn primary:NO];
    [recBtn addTarget:self action:@selector(onTapApplyRecommendedPlants) forControlEvents:UIControlEventTouchUpInside];
    [_stepContentStack addArrangedSubview:recBtn];

    UIScrollView *spScroll = [[UIScrollView alloc] init];
    spScroll.showsHorizontalScrollIndicator = NO;
    [spScroll.heightAnchor constraintEqualToConstant:48.0].active = YES;
    UIStackView *spRow = [[UIStackView alloc] init];
    spRow.axis = UILayoutConstraintAxisHorizontal;
    spRow.spacing = 8.0;
    spRow.translatesAutoresizingMaskIntoConstraints = NO;
    [spScroll addSubview:spRow];
    [NSLayoutConstraint activateConstraints:@[
        [spRow.topAnchor constraintEqualToAnchor:spScroll.contentLayoutGuide.topAnchor],
        [spRow.bottomAnchor constraintEqualToAnchor:spScroll.contentLayoutGuide.bottomAnchor],
        [spRow.leadingAnchor constraintEqualToAnchor:spScroll.contentLayoutGuide.leadingAnchor],
        [spRow.trailingAnchor constraintEqualToAnchor:spScroll.contentLayoutGuide.trailingAnchor],
        [spRow.heightAnchor constraintEqualToAnchor:spScroll.frameLayoutGuide.heightAnchor],
    ]];

    NSDictionary<NSNumber *, NSNumber *> *cuttings = _vm.cuttingInventory;
    for (EBPlantSpecies *sp in _vm.speciesRepository.plantSpecies) {
        NSInteger cCount = cuttings[@(sp.code)].integerValue;
        NSString *title = cCount > 0 ? [NSString stringWithFormat:@"+ %@ (插穗%ld)", sp.nameZH, (long)cCount]
                                     : [NSString stringWithFormat:@"+ %@", sp.nameZH];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:title forState:UIControlStateNormal];
        [EBLabTheme styleInkButton:b primary:NO];
        b.tag = sp.code;
        [b addTarget:self action:@selector(onTapAddSpecies:) forControlEvents:UIControlEventTouchUpInside];
        [spRow addArrangedSubview:b];
    }
    [_stepContentStack addArrangedSubview:spScroll];

    if (_vm.plants.count > 0) {
        UILabel *placedTitle = [[UILabel alloc] init];
        placedTitle.font = [EBLabTheme bodyFontOfSize:12.0];
        placedTitle.textColor = [EBLabTheme inkMuted];
        placedTitle.text = @"已放置植株 · 点选高亮拖拽，点 ✕ 移除";
        [_stepContentStack addArrangedSubview:placedTitle];

        UIScrollView *chipScroll = [[UIScrollView alloc] init];
        chipScroll.showsHorizontalScrollIndicator = NO;
        [chipScroll.heightAnchor constraintEqualToConstant:40.0].active = YES;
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
            chip.backgroundColor = sel ? [[EBLabTheme mossAccent] colorWithAlphaComponent:0.14] : [[UIColor whiteColor] colorWithAlphaComponent:0.68];
            chip.layer.cornerRadius = 12.0;
            chip.layer.cornerCurve = kCACornerCurveContinuous;
            chip.layer.borderWidth = sel ? 1.0 : 0.5;
            chip.layer.borderColor = (sel ? [EBLabTheme mossAccent] : [EBLabTheme hairlineColor]).CGColor;
            [chip.heightAnchor constraintEqualToConstant:38.0].active = YES;

            UIButton *selBtn = [UIButton buttonWithType:UIButtonTypeSystem];
            [selBtn setTitle:[NSString stringWithFormat:@"#%ld %@ (%.1f, %.1f)",
                              (long)i + 1, sp.nameZH ?: @"植物", pl.xCM, pl.yCM]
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
    }
}

- (void)buildPage2WaterFaunaLight {
    UILabel *wLbl = nil;
    UIView *wRow = [self sliderRowWithTitle:@"初始浇水量 (关键)" min:100 max:650 value:(float)_vm.initialWaterML tag:0
                                     action:@selector(onWaterChanged:) outValueLabel:&wLbl outSlider:nil];
    wLbl.text = [NSString stringWithFormat:@"%.0f mL", _vm.initialWaterML];

    _waterWFPSLabel = [[UILabel alloc] init];
    _waterWFPSLabel.font = [EBLabTheme monoMetricFontOfSize:12.5 weight:UIFontWeightMedium];
    [self refreshWaterWFPSLabel];

    UILabel *spLbl = nil;
    UIView *spRow = [self sliderRowWithTitle:@"白跳虫（控霉主力）" min:0 max:80 value:(float)_vm.initSpringtails tag:0
                                      action:@selector(onSpringtailChanged:) outValueLabel:&spLbl outSlider:nil];
    spLbl.text = [NSString stringWithFormat:@"%ld 只", (long)_vm.initSpringtails];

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
    [_stepContentStack addArrangedSubview:[self sectionLabel:@"书桌位置与光照"]];
    [_stepContentStack addArrangedSubview:slotSeg];
    [_stepContentStack addArrangedSubview:tempRow];
}

- (void)buildPage3Seal {
    UITextField *nameField = [[UITextField alloc] init];
    nameField.text = _vm.bottleName;
    nameField.placeholder = @"给这个生态瓶起个名字";
    nameField.font = [EBLabTheme serifTitleFontOfSize:16.0];
    nameField.textColor = [EBLabTheme inkPrimary];
    nameField.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.72];
    nameField.layer.cornerRadius = 12.0;
    nameField.layer.cornerCurve = kCACornerCurveContinuous;
    nameField.layer.borderWidth = 0.5;
    nameField.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    nameField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 44)];
    nameField.leftViewMode = UITextFieldViewModeAlways;
    nameField.delegate = self;
    [nameField addTarget:self action:@selector(onNameChanged:) forControlEvents:UIControlEventEditingChanged];
    [nameField.heightAnchor constraintEqualToConstant:44.0].active = YES;

    UILabel *ledger = [[UILabel alloc] init];
    ledger.numberOfLines = 0;
    NSArray *shapeNames = @[@"球形瓶", @"玻璃卡扣罐", @"窄口梨形瓶"];
    NSArray *lightNames = @[@"植物灯", @"窗边散射", @"窗台直晒", @"背光角落"];
    NSString *ledgerText = [NSString stringWithFormat:
                            @"• 容器：%@（%.1f L） · 排水 %.1f cm / 炭 %.1f cm\n"
                            @"• 植物：%ld 株 · 跳虫 %ld 只\n"
                            @"• 浇水：%.0f mL（WFPS %.0f%%）\n"
                            @"• 环境：%.0f °C · %@（%.0f μmol）",
                            shapeNames[MIN(2, MAX(0, _vm.bottleShape))], _vm.volumeL, _vm.drainageThicknessCM, _vm.charcoalThicknessCM,
                            (long)_vm.plants.count, (long)_vm.initSpringtails,
                            _vm.initialWaterML, _vm.estimatedWFPSPercent,
                            _vm.ambientTempC, lightNames[MIN(3, MAX(0, (NSInteger)_vm.lightPos))], _vm.lightIntensityUmol];
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineSpacing = 5.0;
    ps.lineBreakStrategy = NSLineBreakStrategyStandard;
    ledger.attributedText = [[NSAttributedString alloc] initWithString:ledgerText attributes:@{
        NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:12.5 weight:UIFontWeightRegular],
        NSForegroundColorAttributeName: [EBLabTheme inkPrimary],
        NSParagraphStyleAttributeName: ps,
    }];

    UIView *paperBox = [[UIView alloc] init];
    paperBox.backgroundColor = [UIColor colorWithRed:0.965 green:0.949 blue:0.914 alpha:0.88];
    paperBox.layer.cornerRadius = 12.0;
    paperBox.layer.cornerCurve = kCACornerCurveContinuous;
    paperBox.layer.borderWidth = 0.5;
    paperBox.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    ledger.translatesAutoresizingMaskIntoConstraints = NO;
    [paperBox addSubview:ledger];
    [NSLayoutConstraint activateConstraints:@[
        [ledger.topAnchor constraintEqualToAnchor:paperBox.topAnchor constant:12],
        [ledger.bottomAnchor constraintEqualToAnchor:paperBox.bottomAnchor constant:-12],
        [ledger.leadingAnchor constraintEqualToAnchor:paperBox.leadingAnchor constant:14],
        [ledger.trailingAnchor constraintEqualToAnchor:paperBox.trailingAnchor constant:-14],
    ]];

    [_stepContentStack addArrangedSubview:[self sectionLabel:@"瓶签命名"]];
    [_stepContentStack addArrangedSubview:nameField];
    [_stepContentStack addArrangedSubview:paperBox];
}

- (void)refreshWaterWFPSLabel {
    double wfps = _vm.estimatedWFPSPercent;
    if (wfps > 68.0) {
        _waterWFPSLabel.textColor = [EBLabTheme rustDanger];
        _waterWFPSLabel.text = [NSString stringWithFormat:@"孔隙饱水度 WFPS %.0f%%（偏涝，易厌氧腐败）", wfps];
    } else if (wfps < 30.0) {
        _waterWFPSLabel.textColor = [EBLabTheme amberWarn];
        _waterWFPSLabel.text = [NSString stringWithFormat:@"孔隙饱水度 WFPS %.0f%%（偏干，生长偏慢）", wfps];
    } else {
        _waterWFPSLabel.textColor = [EBLabTheme mossAccent];
        _waterWFPSLabel.text = [NSString stringWithFormat:@"孔隙饱水度 WFPS %.0f%%（推荐 40–60%%）", wfps];
    }
}

#pragma mark - Scene Tap/Drag Planting & Pinch/Expand

- (void)onTapToggleStageZoom {
    _stageExpanded = !_stageExpanded;
    [self.view removeConstraint:_scnViewHeightConstraint];
    _scnViewHeightConstraint = [_scnView.heightAnchor constraintEqualToAnchor:self.view.heightAnchor
                                                                   multiplier:(_stageExpanded ? 0.66 : 0.42)];
    _scnViewHeightConstraint.active = YES;
    [self updateStageModePills];
    [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0.4
                        options:UIViewAnimationOptionCurveEaseOut animations:^{
        [self.view layoutIfNeeded];
    } completion:nil];
    if (_stageExpanded) {
        [_cameraController setCameraOrbitPitch:(_uiPage == 1 ? 0.54f : 0.28f) distance:(_uiPage == 1 ? 0.40f : 0.48f) animated:YES];
    } else {
        [_cameraController setCameraOrbitPitch:0.24f distance:0.46f animated:YES];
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
        if (liveOnly) {
            [_sceneBuilder movePlantNodeAtIndex:idx toXCM:finalX yCM:finalY];
        } else {
            [self scheduleDebouncedPreviewUpdate];
        }
        _sceneHintLabel.text = [NSString stringWithFormat:@"选中 #%ld 移至 (%.1f, %.1f) cm", (long)idx + 1, finalX, finalY];
        _sceneHintLabel.textColor = [EBLabTheme mossAccent];
    } else {
        _sceneHintLabel.text = @"植物位置已贴边限制";
        _sceneHintLabel.textColor = [EBLabTheme amberWarn];
    }
}

- (void)onTapScenePreview:(UITapGestureRecognizer *)gr {
    if (_uiPage == 1) {
        [self placeOrMoveSelectedAtTouchPoint:[gr locationInView:_scnView] liveDragOnly:NO];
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

- (void)onShapeChanged:(UISegmentedControl *)seg {
    _vm.bottleShape = seg.selectedSegmentIndex;
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onVolumeChanged:(UISegmentedControl *)seg {
    double vols[] = {1.5, 2.5, 4.0};
    _vm.volumeL = vols[MIN(2, MAX(0, seg.selectedSegmentIndex))];
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onToggleDrainage:(UISwitch *)sw {
    _vm.drainageType = sw.on ? EBDrainageLeca : EBDrainageNone;
    _vm.drainageThicknessCM = sw.on ? 2.5 : 0.0;
    _vm.barrierType = sw.on ? 1 : 0;
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onToggleCharcoal:(UISwitch *)sw {
    _vm.charcoalThicknessCM = sw.on ? 0.8 : 0.0;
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
    [_radarView updateRetention:_vm.radarWaterRetention porosity:_vm.radarPorosity
                        organic:_vm.radarOrganicMatter drainage:_vm.radarDrainage];
}

- (void)onTapApplyRecommendedPlants {
    [_vm applyRecommendedPlanting];
    _selectedPlacedIndex = 0;
    [self renderPageAnimated:NO forward:YES];
    [self scheduleDebouncedPreviewUpdate];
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
        _sceneHintLabel.textColor = [EBLabTheme rustDanger];
    } else {
        [self renderPageAnimated:NO forward:YES];
        [self scheduleDebouncedPreviewUpdate];
    }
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
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onSpringtailChanged:(UISlider *)sl {
    _vm.initSpringtails = (NSInteger)llround(sl.value);
    UIStackView *head = ((UIStackView *)sl.superview).arrangedSubviews.firstObject;
    ((UILabel *)head.arrangedSubviews.lastObject).text = [NSString stringWithFormat:@"%ld 只", (long)_vm.initSpringtails];
    [self refreshSceneHintText];
}

- (void)onWaterChanged:(UISlider *)sl {
    _vm.initialWaterML = sl.value;
    UIStackView *head = ((UIStackView *)sl.superview).arrangedSubviews.firstObject;
    ((UILabel *)head.arrangedSubviews.lastObject).text = [NSString stringWithFormat:@"%.0f mL", _vm.initialWaterML];
    [self refreshWaterWFPSLabel];
}

- (void)onTempStepChanged:(UIStepper *)st {
    _vm.ambientTempC = st.value;
    _tempValueLabel.text = [NSString stringWithFormat:@"室温 %.0f °C", _vm.ambientTempC];
}

- (void)onDeskSlotChanged:(UISegmentedControl *)seg {
    _vm.deskSlot = seg.selectedSegmentIndex;
    [self scheduleDebouncedPreviewUpdate];
}

- (void)onTapCancel {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)onTapImportRecipeCode {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"导入配方码"
                                                               message:@"粘贴 ECO-... 配方短码以复现完全一致的配方"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"ECO-...";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"导入" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *code = ac.textFields.firstObject.text ?: @"";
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
        } else {
            UIAlertController *e = [UIAlertController alertControllerWithTitle:@"导入失败"
                                                                      message:err.localizedDescription ?: @"配方码无效"
                                                               preferredStyle:UIAlertControllerStyleAlert];
            [e addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
            [self presentViewController:e animated:YES completion:nil];
        }
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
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
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"封瓶失败"
                                                                       message:err.localizedDescription
                                                                preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
            [self presentViewController:ac animated:YES completion:nil];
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
