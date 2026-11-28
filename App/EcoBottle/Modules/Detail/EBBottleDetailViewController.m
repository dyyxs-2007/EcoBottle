#import "EBBottleDetailViewController.h"
#import "EBLabTheme.h"
#import "EBBottleSceneBuilder.h"
#import "EBBottleCameraController.h"
#import "EBVisualMapper.h"
#import "EBMoldTextureGenerator.h"
#import "EBRecipeCodeService.h"
#import "EBReplicationGuideRenderer.h"
#import "EBTimelapseExporter.h"
#import <SceneKit/SceneKit.h>

@interface EBBottleDetailViewController () <SCNSceneRendererDelegate, EBBottleCameraDelegate>
@end

@implementation EBBottleDetailViewController {
    EBBottleDetailViewModel *_vm;
    __weak id<EBNavigationCoordinating> _coordinator;
    EBAmbientAudioService *_ambientAudio;

    SCNView *_scnView;
    EBBottleSceneBuilder *_sceneBuilder;
    EBBottleCameraController *_cameraController;
    EBVisualMapper *_visualMapper;
    EBMoldTextureGenerator *_moldGenerator;
    CFTimeInterval _lastFrameTime;
    CFTimeInterval _lastMoldUpdateTime;
    UIImage *_cachedMoldImage;

    UIView *_warningPill;
    UILabel *_warningLabel;

    UIView *_drawerShadowHost;
    UIVisualEffectView *_drawerView;
    NSLayoutConstraint *_drawerHeightConstraint;
    NSArray<NSLayoutConstraint *> *_expandedOnlyConstraints;
    BOOL _drawerExpanded;
    UIViewPropertyAnimator *_drawerAnimator;

    UIBarButtonItem *_magnifierItem;
    UIBarButtonItem *_journalItem;
    UIBarButtonItem *_toolsItem;

    UILabel *_headlineLabel;
    UIView *_statusPill;
    UILabel *_o2ValLabel;
    UILabel *_rhValLabel;
    UILabel *_tempValLabel;
    UILabel *_moldValLabel;
    UILabel *_co2ValLabel;
    UILabel *_wfpsValLabel;
    UILabel *_springtailValLabel;
    UILabel *_criticalValLabel;
    UIView *_expandedContainer;
    UILabel *_shelfNoteLabel;
    UIButton *_toggleDrawerBtn;
    UISegmentedControl *_tabSeg;
    UISegmentedControl *_speedSeg;
    UIScrollView *_tabScroll;
    UIStackView *_tabStack;
    UIButton *_autopsyBtn;
    UIButton *_shelfBtn;
}

- (instancetype)initWithViewModel:(EBBottleDetailViewModel *)viewModel
                      coordinator:(id<EBNavigationCoordinating>)coordinator
                     ambientAudio:(EBAmbientAudioService *)ambientAudio {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _vm = viewModel;
        _coordinator = coordinator;
        _ambientAudio = ambientAudio;
        _visualMapper = [[EBVisualMapper alloc] init];
        _moldGenerator = [[EBMoldTextureGenerator alloc] initWithSize:256];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _vm.record.name ?: @"生态瓶观察";
    self.view.backgroundColor = [EBLabTheme paperColor];
    [EBLabTheme configureTransparentNavigationBarAppearance:self.navigationController.navigationBar];

    [self setupNavigationBarItems];
    [self setupSceneView];
    [self setupWarningPill];
    [self setupFrostedNotebookDrawer];

    __weak typeof(self) weakSelf = self;
    _vm.onSnapshotUpdated = ^{ [weakSelf syncDrawerFromViewModel]; };
    [self syncDrawerFromViewModel];
}

- (void)setupNavigationBarItems {
    UIImageSymbolConfiguration *navCfg = [UIImageSymbolConfiguration configurationWithPointSize:16.5 weight:UIImageSymbolWeightMedium];
    _magnifierItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass" withConfiguration:navCfg]
                                                      style:UIBarButtonItemStylePlain
                                                     target:self
                                                     action:@selector(onTapMagnifier)];
    _magnifierItem.accessibilityLabel = @"放大镜";

    _journalItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"note.text" withConfiguration:navCfg]
                                                    style:UIBarButtonItemStylePlain
                                                   target:self
                                                   action:@selector(onTapJournal)];
    _journalItem.accessibilityLabel = @"观察笔记";

    __weak typeof(self) weakSelf = self;
    UIDeferredMenuElement *dynamicTools = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
        EBBottleDetailViewController *strongSelf = weakSelf;
        if (!strongSelf) { completion(@[]); return; }
        completion([strongSelf buildGroupedToolsMenuChildren]);
    }];
    UIMenu *toolsMenu = [UIMenu menuWithTitle:@"" children:@[dynamicTools]];
    _toolsItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle" withConfiguration:navCfg]
                                                   menu:toolsMenu];
    _toolsItem.accessibilityLabel = @"实验工具";
    self.navigationItem.rightBarButtonItems = @[_toolsItem, _journalItem, _magnifierItem];
}

- (NSArray<UIMenuElement *> *)buildGroupedToolsMenuChildren {
    __weak typeof(self) weakSelf = self;
    UIAction *twinAction = [UIAction actionWithTitle:@"孪生瓶对照实验（±微调）"
                                               image:[UIImage systemImageNamed:@"square.split.2x1"]
                                          identifier:nil
                                             handler:^(__kindof UIAction *a) {
        [weakSelf onTapTwinExperiment];
    }];
    UIAction *autopsyAction = [UIAction actionWithTitle:@"尸检报告"
                                                  image:[UIImage systemImageNamed:@"stethoscope"]
                                             identifier:nil
                                                handler:^(__kindof UIAction *a) {
        [weakSelf onTapAutopsy];
    }];
    UIAction *achieveAction = [UIAction actionWithTitle:@"实验室成就"
                                                  image:[UIImage systemImageNamed:@"medal"]
                                             identifier:nil
                                                handler:^(__kindof UIAction *a) {
        [weakSelf presentAchievementsAlert];
    }];
    UIMenu *analysisGroup = [UIMenu menuWithTitle:@"实验分析"
                                            image:nil
                                       identifier:nil
                                          options:UIMenuOptionsDisplayInline
                                         children:@[twinAction, autopsyAction, achieveAction]];

    UIAction *recipeAction = [UIAction actionWithTitle:@"配方码与二维码"
                                                 image:[UIImage systemImageNamed:@"qrcode"]
                                            identifier:nil
                                               handler:^(__kindof UIAction *a) {
        [weakSelf presentRecipeCodeAlert];
    }];
    UIAction *timelapseAction = [UIAction actionWithTitle:@"导出 1080p 延时摄影 (MP4)"
                                                    image:[UIImage systemImageNamed:@"film"]
                                               identifier:nil
                                                  handler:^(__kindof UIAction *a) {
        [weakSelf exportTimelapseVideo];
    }];
    UIAction *guideAction = [UIAction actionWithTitle:@"生成复刻制作清单图"
                                                image:[UIImage systemImageNamed:@"list.clipboard"]
                                           identifier:nil
                                              handler:^(__kindof UIAction *a) {
        [weakSelf exportReplicationChecklist];
    }];
    BOOL audioOn = _ambientAudio.isEnabled;
    UIAction *audioAction = [UIAction actionWithTitle:(audioOn ? @"关闭昼夜环境声景" : @"开启昼夜环境声景")
                                                image:[UIImage systemImageNamed:(audioOn ? @"speaker.slash" : @"speaker.wave.2")]
                                           identifier:nil
                                              handler:^(__kindof UIAction *a) {
        [weakSelf toggleAmbientAudio];
    }];
    UIAction *debugAction = [UIAction actionWithTitle:@"物理调试台"
                                                image:[UIImage systemImageNamed:@"slider.horizontal.3"]
                                           identifier:nil
                                              handler:^(__kindof UIAction *a) {
        [weakSelf onTapDebugDashboard];
    }];
    UIMenu *toolsGroup = [UIMenu menuWithTitle:@"分享与工具"
                                         image:nil
                                    identifier:nil
                                       options:UIMenuOptionsDisplayInline
                                      children:@[recipeAction, timelapseAction, guideAction, audioAction, debugAction]];

    UIAction *shelfAction = [UIAction actionWithTitle:@"移上标本架"
                                                image:[UIImage systemImageNamed:@"archivebox"]
                                           identifier:nil
                                              handler:^(__kindof UIAction *a) {
        [weakSelf onTapMoveToShelf];
    }];
    if (!_vm.canMoveToShelf) {
        shelfAction.attributes = UIMenuElementAttributesDisabled;
    }
    UIAction *deleteAction = [UIAction actionWithTitle:@"删除此生态瓶"
                                                 image:[UIImage systemImageNamed:@"trash"]
                                            identifier:nil
                                               handler:^(__kindof UIAction *a) {
        [weakSelf confirmDeleteBottle];
    }];
    deleteAction.attributes = UIMenuElementAttributesDestructive;
    UIMenu *manageGroup = [UIMenu menuWithTitle:@""
                                          image:nil
                                     identifier:nil
                                        options:UIMenuOptionsDisplayInline
                                       children:@[shelfAction, deleteAction]];

    return @[analysisGroup, toolsGroup, manageGroup];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_vm reload];
    _scnView.playing = YES;
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    if (!_drawerExpanded && _drawerHeightConstraint) {
        _drawerHeightConstraint.constant = [self collapsedDrawerHeight];
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_cameraController stopMotion];
    _scnView.playing = NO;
}

- (void)setupSceneView {
    EBBottleConfig *cfg = _vm.record.config ?: [EBBottleConfig presetNamed:@"A"];
    _sceneBuilder = [[EBBottleSceneBuilder alloc] initWithConfig:cfg];
    _cameraController = [[EBBottleCameraController alloc] initWithScene:_sceneBuilder.scene
                                                                targetY:_sceneBuilder.bottleHeightM * 0.45f];
    _cameraController.delegate = self;

    _scnView = [[SCNView alloc] initWithFrame:self.view.bounds];
    _scnView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scnView.antialiasingMode = SCNAntialiasingModeMultisampling4X;
    _scnView.preferredFramesPerSecond = 30; // battery-friendly smooth 30fps, boosts on interaction
    _scnView.scene = _sceneBuilder.scene;
    _scnView.pointOfView = _cameraController.cameraNode;
    _scnView.delegate = self;
    _scnView.playing = YES;
    [self.view addSubview:_scnView];
    [_cameraController attachToView:_scnView];
}

- (void)setupWarningPill {
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    _warningPill = [[UIView alloc] init];
    _warningPill.backgroundColor = [[EBLabTheme rustDanger] colorWithAlphaComponent:0.90];
    _warningPill.layer.cornerRadius = 12.0;
    _warningPill.hidden = YES;
    _warningPill.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_warningPill];

    _warningLabel = [[UILabel alloc] init];
    _warningLabel.font = [EBLabTheme monoMetricFontOfSize:11.5 weight:UIFontWeightSemibold];
    _warningLabel.textColor = [UIColor whiteColor];
    _warningLabel.numberOfLines = 2;
    _warningLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_warningPill addSubview:_warningLabel];

    [NSLayoutConstraint activateConstraints:@[
        [_warningPill.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [_warningPill.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [_warningPill.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [_warningLabel.topAnchor constraintEqualToAnchor:_warningPill.topAnchor constant:8],
        [_warningLabel.bottomAnchor constraintEqualToAnchor:_warningPill.bottomAnchor constant:-8],
        [_warningLabel.leadingAnchor constraintEqualToAnchor:_warningPill.leadingAnchor constant:12],
        [_warningLabel.trailingAnchor constraintEqualToAnchor:_warningPill.trailingAnchor constant:-12],
    ]];
}

- (CGFloat)collapsedDrawerHeight {
    return 228.0 + self.view.safeAreaInsets.bottom;
}

- (UIView *)metricColumnWithTitle:(NSString *)title outValueLabel:(UILabel *__strong *)outVal {
    UILabel *t = [[UILabel alloc] init];
    t.font = [EBLabTheme bodyFontOfSize:10.5];
    t.textColor = [EBLabTheme inkMuted];
    t.text = title;
    t.textAlignment = NSTextAlignmentCenter;

    UILabel *v = [[UILabel alloc] init];
    v.font = [EBLabTheme monoMetricFontOfSize:14.5 weight:UIFontWeightSemibold];
    v.textColor = [EBLabTheme inkPrimary];
    v.text = @"--";
    v.textAlignment = NSTextAlignmentCenter;
    v.adjustsFontSizeToFitWidth = YES;
    v.minimumScaleFactor = 0.85;
    if (outVal) { *outVal = v; }

    UIStackView *col = [[UIStackView alloc] initWithArrangedSubviews:@[t, v]];
    col.axis = UILayoutConstraintAxisVertical;
    col.spacing = 1.5;
    col.alignment = UIStackViewAlignmentCenter;
    return col;
}

- (void)setupFrostedNotebookDrawer {
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;

    _drawerShadowHost = [[UIView alloc] init];
    _drawerShadowHost.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    _drawerShadowHost.layer.shadowOpacity = 0.08f;
    _drawerShadowHost.layer.shadowRadius = 16.0;
    _drawerShadowHost.layer.shadowOffset = CGSizeMake(0, -4);
    _drawerShadowHost.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_drawerShadowHost];

    _drawerView = [EBLabTheme frostedSheetViewWithCornerRadius:24.0];
    _drawerView.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    _drawerView.translatesAutoresizingMaskIntoConstraints = NO;
    [_drawerShadowHost addSubview:_drawerView];

    UIView *content = _drawerView.contentView;
    UIView *handle = [[UIView alloc] init];
    handle.backgroundColor = [EBLabTheme hairlineColor];
    handle.layer.cornerRadius = 2.0;
    handle.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:handle];

    _headlineLabel = [[UILabel alloc] init];
    _headlineLabel.font = [EBLabTheme serifTitleFontOfSize:18.5];
    _headlineLabel.textColor = [EBLabTheme inkPrimary];
    _headlineLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_headlineLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _statusPill = [EBLabTheme statusPillView];
    [_statusPill setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_statusPill setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    _toggleDrawerBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_toggleDrawerBtn setTitle:@"详情" forState:UIControlStateNormal];
    UIImageSymbolConfiguration *chevCfg = [UIImageSymbolConfiguration configurationWithPointSize:11.5 weight:UIImageSymbolWeightSemibold];
    [_toggleDrawerBtn setImage:[UIImage systemImageNamed:@"chevron.up" withConfiguration:chevCfg] forState:UIControlStateNormal];
    _toggleDrawerBtn.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    _toggleDrawerBtn.titleLabel.font = [EBLabTheme bodyMediumFontOfSize:12.5];
    _toggleDrawerBtn.tintColor = [EBLabTheme mossAccent];
    [_toggleDrawerBtn setTitleColor:[EBLabTheme mossAccent] forState:UIControlStateNormal];
    _toggleDrawerBtn.imageEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
    _toggleDrawerBtn.contentEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 4);
    [_toggleDrawerBtn addTarget:self action:@selector(onTapToggleDrawer) forControlEvents:UIControlEventTouchUpInside];
    [EBLabTheme attachPressFeedbackToButton:_toggleDrawerBtn];
    [_toggleDrawerBtn.heightAnchor constraintGreaterThanOrEqualToConstant:44.0].active = YES;
    [_toggleDrawerBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_toggleDrawerBtn setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *topRow = [[UIStackView alloc] initWithArrangedSubviews:@[_headlineLabel, _statusPill, _toggleDrawerBtn]];
    topRow.axis = UILayoutConstraintAxisHorizontal;
    topRow.spacing = 8.0;
    topRow.alignment = UIStackViewAlignmentCenter;
    topRow.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:topRow];

    UIView *o2Col = [self metricColumnWithTitle:@"氧气 O2" outValueLabel:&_o2ValLabel];
    UIView *rhCol = [self metricColumnWithTitle:@"空气湿度" outValueLabel:&_rhValLabel];
    UIView *tempCol = [self metricColumnWithTitle:@"瓶内室温" outValueLabel:&_tempValLabel];
    UIView *moldCol = [self metricColumnWithTitle:@"霉菌覆盖" outValueLabel:&_moldValLabel];
    UIStackView *metricsRow = [[UIStackView alloc] initWithArrangedSubviews:@[o2Col, rhCol, tempCol, moldCol]];
    metricsRow.axis = UILayoutConstraintAxisHorizontal;
    metricsRow.distribution = UIStackViewDistributionFillEqually;
    metricsRow.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:metricsRow];

    UIView *metricsDivider = [[UIView alloc] init];
    metricsDivider.backgroundColor = [EBLabTheme hairlineColor];
    metricsDivider.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:metricsDivider];

    UIView *co2Col = [self metricColumnWithTitle:@"CO2 ppm" outValueLabel:&_co2ValLabel];
    UIView *wfpsCol = [self metricColumnWithTitle:@"土壤含水" outValueLabel:&_wfpsValLabel];
    UIView *spCol = [self metricColumnWithTitle:@"白跳虫" outValueLabel:&_springtailValLabel];
    UIView *critCol = [self metricColumnWithTitle:@"临界指数" outValueLabel:&_criticalValLabel];
    UIStackView *metricsRow2 = [[UIStackView alloc] initWithArrangedSubviews:@[co2Col, wfpsCol, spCol, critCol]];
    metricsRow2.axis = UILayoutConstraintAxisHorizontal;
    metricsRow2.distribution = UIStackViewDistributionFillEqually;
    metricsRow2.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:metricsRow2];

    _speedSeg = [[UISegmentedControl alloc] initWithItems:@[@"1x", @"24x", @"120x", @"1000x"]];
    _speedSeg.selectedSegmentIndex = 1;
    [EBLabTheme configureCompactSegmentedControl:_speedSeg];
    [_speedSeg addTarget:self action:@selector(onSpeedSegChanged:) forControlEvents:UIControlEventValueChanged];
    _speedSeg.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:_speedSeg];

    _expandedContainer = [[UIView alloc] init];
    _expandedContainer.hidden = YES;
    _expandedContainer.alpha = 0.0;
    _expandedContainer.clipsToBounds = YES;
    _expandedContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:_expandedContainer];

    UIView *expRule = [[UIView alloc] init];
    expRule.backgroundColor = [EBLabTheme hairlineColor];
    expRule.translatesAutoresizingMaskIntoConstraints = NO;
    [_expandedContainer addSubview:expRule];

    _shelfNoteLabel = [[UILabel alloc] init];
    _shelfNoteLabel.font = [EBLabTheme bodyFontOfSize:12.0];
    _shelfNoteLabel.textColor = [EBLabTheme inkSecondary];
    _shelfNoteLabel.numberOfLines = 1;
    _shelfNoteLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_shelfNoteLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _autopsyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_autopsyBtn setTitle:@"尸检" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:_autopsyBtn primary:NO];
    _autopsyBtn.contentEdgeInsets = UIEdgeInsetsMake(6, 12, 6, 12);
    [_autopsyBtn.heightAnchor constraintEqualToConstant:36.0].active = YES;
    [_autopsyBtn addTarget:self action:@selector(onTapAutopsy) forControlEvents:UIControlEventTouchUpInside];

    _shelfBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_shelfBtn setTitle:@"移上架子" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:_shelfBtn primary:YES];
    _shelfBtn.contentEdgeInsets = UIEdgeInsetsMake(6, 12, 6, 12);
    [_shelfBtn.heightAnchor constraintEqualToConstant:36.0].active = YES;
    [_shelfBtn addTarget:self action:@selector(onTapMoveToShelf) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *milestoneRow = [[UIStackView alloc] initWithArrangedSubviews:@[_shelfNoteLabel, _autopsyBtn, _shelfBtn]];
    milestoneRow.axis = UILayoutConstraintAxisHorizontal;
    milestoneRow.spacing = 8.0;
    milestoneRow.alignment = UIStackViewAlignmentCenter;
    milestoneRow.translatesAutoresizingMaskIntoConstraints = NO;
    [_expandedContainer addSubview:milestoneRow];

    _tabSeg = [[UISegmentedControl alloc] initWithItems:@[@"植被状态", @"时间线"]];
    _tabSeg.selectedSegmentIndex = 0;
    [EBLabTheme configureCompactSegmentedControl:_tabSeg];
    [_tabSeg addTarget:self action:@selector(onTabChanged:) forControlEvents:UIControlEventValueChanged];
    _tabSeg.translatesAutoresizingMaskIntoConstraints = NO;
    [_expandedContainer addSubview:_tabSeg];

    _tabScroll = [[UIScrollView alloc] init];
    _tabScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [_expandedContainer addSubview:_tabScroll];

    _tabStack = [[UIStackView alloc] init];
    _tabStack.axis = UILayoutConstraintAxisVertical;
    _tabStack.spacing = 8.0;
    _tabStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_tabScroll addSubview:_tabStack];

    _drawerHeightConstraint = [_drawerShadowHost.heightAnchor constraintEqualToConstant:[self collapsedDrawerHeight]];
    [NSLayoutConstraint activateConstraints:@[
        [_drawerShadowHost.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_drawerShadowHost.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_drawerShadowHost.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        _drawerHeightConstraint,

        [_drawerView.topAnchor constraintEqualToAnchor:_drawerShadowHost.topAnchor],
        [_drawerView.bottomAnchor constraintEqualToAnchor:_drawerShadowHost.bottomAnchor],
        [_drawerView.leadingAnchor constraintEqualToAnchor:_drawerShadowHost.leadingAnchor],
        [_drawerView.trailingAnchor constraintEqualToAnchor:_drawerShadowHost.trailingAnchor],

        [handle.topAnchor constraintEqualToAnchor:content.topAnchor constant:8],
        [handle.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [handle.widthAnchor constraintEqualToConstant:36],
        [handle.heightAnchor constraintEqualToConstant:4],

        [topRow.topAnchor constraintEqualToAnchor:handle.bottomAnchor constant:4],
        [topRow.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [topRow.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],

        [metricsRow.topAnchor constraintEqualToAnchor:topRow.bottomAnchor constant:8],
        [metricsRow.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:12],
        [metricsRow.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],

        [metricsDivider.topAnchor constraintEqualToAnchor:metricsRow.bottomAnchor constant:7],
        [metricsDivider.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [metricsDivider.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [metricsDivider.heightAnchor constraintEqualToConstant:0.5],

        [metricsRow2.topAnchor constraintEqualToAnchor:metricsDivider.bottomAnchor constant:7],
        [metricsRow2.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:12],
        [metricsRow2.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],

        [_speedSeg.topAnchor constraintEqualToAnchor:metricsRow2.bottomAnchor constant:12],
        [_speedSeg.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [_speedSeg.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],

        [_expandedContainer.topAnchor constraintEqualToAnchor:_speedSeg.bottomAnchor constant:10],
        [_expandedContainer.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [_expandedContainer.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],

        [expRule.topAnchor constraintEqualToAnchor:_expandedContainer.topAnchor],
        [expRule.leadingAnchor constraintEqualToAnchor:_expandedContainer.leadingAnchor constant:16],
        [expRule.trailingAnchor constraintEqualToAnchor:_expandedContainer.trailingAnchor constant:-16],
        [expRule.heightAnchor constraintEqualToConstant:0.5],

        [milestoneRow.leadingAnchor constraintEqualToAnchor:_expandedContainer.leadingAnchor constant:16],
        [milestoneRow.trailingAnchor constraintEqualToAnchor:_expandedContainer.trailingAnchor constant:-16],

        [_tabSeg.leadingAnchor constraintEqualToAnchor:_expandedContainer.leadingAnchor constant:16],
        [_tabSeg.trailingAnchor constraintEqualToAnchor:_expandedContainer.trailingAnchor constant:-16],

        [_tabScroll.leadingAnchor constraintEqualToAnchor:_expandedContainer.leadingAnchor constant:16],
        [_tabScroll.trailingAnchor constraintEqualToAnchor:_expandedContainer.trailingAnchor constant:-16],

        [_tabStack.topAnchor constraintEqualToAnchor:_tabScroll.contentLayoutGuide.topAnchor],
        [_tabStack.bottomAnchor constraintEqualToAnchor:_tabScroll.contentLayoutGuide.bottomAnchor constant:-6],
        [_tabStack.leadingAnchor constraintEqualToAnchor:_tabScroll.contentLayoutGuide.leadingAnchor],
        [_tabStack.trailingAnchor constraintEqualToAnchor:_tabScroll.contentLayoutGuide.trailingAnchor],
        [_tabStack.widthAnchor constraintEqualToAnchor:_tabScroll.frameLayoutGuide.widthAnchor],
    ]];

    // Expanded-only vertical chain activated solely when drawer is expanded (prevents collapsed Auto Layout clipping conflicts)
    _expandedOnlyConstraints = @[
        [_expandedContainer.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8],
        [milestoneRow.topAnchor constraintEqualToAnchor:expRule.bottomAnchor constant:10],
        [_tabSeg.topAnchor constraintEqualToAnchor:milestoneRow.bottomAnchor constant:8],
        [_tabScroll.topAnchor constraintEqualToAnchor:_tabSeg.bottomAnchor constant:8],
        [_tabScroll.bottomAnchor constraintEqualToAnchor:_expandedContainer.bottomAnchor],
    ];

    UISwipeGestureRecognizer *up = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onSwipeDrawerUp)];
    up.direction = UISwipeGestureRecognizerDirectionUp;
    [_drawerView addGestureRecognizer:up];
    UISwipeGestureRecognizer *down = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onSwipeDrawerDown)];
    down.direction = UISwipeGestureRecognizerDirectionDown;
    [_drawerView addGestureRecognizer:down];
}

- (void)updateDrawerVisibilityForExpanded:(BOOL)expanded {
    _drawerExpanded = expanded;
    [_drawerAnimator stopAnimation:YES];

    UIImageSymbolConfiguration *chevCfg = [UIImageSymbolConfiguration configurationWithPointSize:11.5 weight:UIImageSymbolWeightSemibold];
    [_toggleDrawerBtn setTitle:(expanded ? @"收起" : @"详情") forState:UIControlStateNormal];
    [_toggleDrawerBtn setImage:[UIImage systemImageNamed:(expanded ? @"chevron.down" : @"chevron.up") withConfiguration:chevCfg]
                      forState:UIControlStateNormal];

    if (expanded) {
        _expandedContainer.hidden = NO;
        [NSLayoutConstraint activateConstraints:_expandedOnlyConstraints];
        [self rebuildExpandedTabContent];
    } else {
        [NSLayoutConstraint deactivateConstraints:_expandedOnlyConstraints];
    }

    _drawerHeightConstraint.constant = expanded ? MAX(400.0, MIN(430.0, self.view.bounds.size.height * 0.48)) : [self collapsedDrawerHeight];

    [_cameraController setVerticalFramingOffset:(expanded ? -0.075f : 0.0f)
                             distanceMultiplier:(expanded ? 1.24f : 1.0f)
                                       animated:YES];

    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    if (reduceMotion) {
        _expandedContainer.alpha = expanded ? 1.0 : 0.0;
        _expandedContainer.hidden = !expanded;
        [self.view layoutIfNeeded];
        return;
    }

    _drawerAnimator = [[UIViewPropertyAnimator alloc] initWithDuration:0.28 dampingRatio:0.92 animations:^{
        self->_expandedContainer.alpha = expanded ? 1.0 : 0.0;
        [self.view layoutIfNeeded];
    }];
    __weak typeof(self) weakSelf = self;
    [_drawerAnimator addCompletion:^(UIViewAnimatingPosition finalPosition) {
        EBBottleDetailViewController *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        if (!strongSelf->_drawerExpanded) {
            strongSelf->_expandedContainer.hidden = YES;
        }
    }];
    [_drawerAnimator startAnimation];
}

- (void)syncDrawerFromViewModel {
    _headlineLabel.text = _vm.dayHeadline;
    _shelfNoteLabel.text = _vm.shelfProgressText;

    EBBottleSnapshot *snap = _vm.currentSnapshot;
    if (snap) {
        _o2ValLabel.text = [NSString stringWithFormat:@"%.1f%%", snap.airO2Frac * 100.0];
        _rhValLabel.text = [NSString stringWithFormat:@"%.0f%%", snap.airRH * 100.0];
        _tempValLabel.text = [NSString stringWithFormat:@"%.1f°C", snap.airTempC];
        double mold = snap.meanMoldCoverage;
        _moldValLabel.text = [NSString stringWithFormat:@"%.0f%%", mold * 100.0];
        _moldValLabel.textColor = (mold > 0.20)
            ? [EBLabTheme rustDanger]
            : ((mold > 0.05) ? [EBLabTheme amberWarn] : [EBLabTheme inkPrimary]);

        _co2ValLabel.text = [NSString stringWithFormat:@"%.0f", snap.airCO2ppm];
        _wfpsValLabel.text = [NSString stringWithFormat:@"%.0f%%", snap.meanSoilWFPS * 100.0];
        _springtailValLabel.text = [NSString stringWithFormat:@"%ld 只", (long)snap.springtailCount];
        _criticalValLabel.text = [NSString stringWithFormat:@"%.2f", snap.criticalIndex];
        _criticalValLabel.textColor = (snap.criticalIndex >= 0.35)
            ? [EBLabTheme rustDanger]
            : ((snap.criticalIndex >= 0.22) ? [EBLabTheme amberWarn] : [EBLabTheme inkPrimary]);
    } else {
        _o2ValLabel.text = @"--";
        _rhValLabel.text = @"--";
        _tempValLabel.text = @"--";
        _moldValLabel.text = @"--";
        _moldValLabel.textColor = [EBLabTheme inkPrimary];
        _co2ValLabel.text = @"--";
        _wfpsValLabel.text = @"--";
        _springtailValLabel.text = @"--";
        _criticalValLabel.text = @"--";
        _criticalValLabel.textColor = [EBLabTheme inkPrimary];
    }

    if (_vm.criticalSlowingBannerText.length > 0) {
        _warningPill.hidden = NO;
        _warningLabel.text = _vm.criticalSlowingBannerText;
    } else {
        _warningPill.hidden = YES;
    }

    UIColor *stampColor = [EBLabTheme mossAccent];
    if (_vm.currentSnapshot.status == EBBottleStatusWarning) { stampColor = [EBLabTheme amberWarn]; }
    else if (_vm.currentSnapshot.status >= EBBottleStatusEndangered) { stampColor = [EBLabTheme rustDanger]; }
    [EBLabTheme updateStatusPill:_statusPill text:_vm.statusTitle color:stampColor];

    double spd = _vm.currentSpeed;
    NSInteger spdIdx = (spd <= 2.0) ? 0 : ((spd <= 48.0) ? 1 : ((spd <= 300.0) ? 2 : 3));
    if (_speedSeg.selectedSegmentIndex != spdIdx) {
        _speedSeg.selectedSegmentIndex = spdIdx;
    }

    if (_vm.isCollapsed) {
        _autopsyBtn.backgroundColor = [[EBLabTheme rustDanger] colorWithAlphaComponent:0.16];
        [_autopsyBtn setTitleColor:[EBLabTheme rustDanger] forState:UIControlStateNormal];
        _autopsyBtn.layer.borderColor = [EBLabTheme rustDanger].CGColor;
    }

    _shelfBtn.enabled = _vm.canMoveToShelf;
    _shelfBtn.alpha = _vm.canMoveToShelf ? 1.0 : 0.45;

    if (_drawerExpanded) {
        [self rebuildExpandedTabContent];
    }
}

- (void)rebuildExpandedTabContent {
    for (UIView *v in _tabStack.arrangedSubviews) {
        [_tabStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }

    if (_tabSeg.selectedSegmentIndex == 0) {
        UIView *detailCard = [[UIView alloc] init];
        detailCard.backgroundColor = [UIColor colorWithRed:0.965 green:0.949 blue:0.914 alpha:0.88];
        detailCard.layer.cornerRadius = 12.0;
        detailCard.layer.cornerCurve = kCACornerCurveContinuous;
        detailCard.layer.borderWidth = 0.5;
        detailCard.layer.borderColor = [EBLabTheme hairlineColor].CGColor;

        UILabel *det = [[UILabel alloc] init];
        det.numberOfLines = 0;
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.lineSpacing = 3.5;
        ps.lineBreakStrategy = NSLineBreakStrategyStandard;
        det.attributedText = [[NSAttributedString alloc] initWithString:(_vm.detailedMetricsText ?: @"") attributes:@{
            NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:11.5 weight:UIFontWeightRegular],
            NSForegroundColorAttributeName: [EBLabTheme inkSecondary],
            NSParagraphStyleAttributeName: ps,
        }];
        det.translatesAutoresizingMaskIntoConstraints = NO;
        [detailCard addSubview:det];
        [NSLayoutConstraint activateConstraints:@[
            [det.topAnchor constraintEqualToAnchor:detailCard.topAnchor constant:10],
            [det.bottomAnchor constraintEqualToAnchor:detailCard.bottomAnchor constant:-10],
            [det.leadingAnchor constraintEqualToAnchor:detailCard.leadingAnchor constant:12],
            [det.trailingAnchor constraintEqualToAnchor:detailCard.trailingAnchor constant:-12],
        ]];
        [_tabStack addArrangedSubview:detailCard];

        for (EBPlantRowItem *row in _vm.plantRows) {
            UIView *card = [[UIView alloc] init];
            card.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.65];
            card.layer.cornerRadius = 12.0;
            card.layer.cornerCurve = kCACornerCurveContinuous;
            card.layer.borderWidth = 0.5;
            card.layer.borderColor = [EBLabTheme hairlineColor].CGColor;

            UILabel *nameLbl = [[UILabel alloc] init];
            nameLbl.font = [EBLabTheme bodyMediumFontOfSize:13.5];
            nameLbl.textColor = row.alive ? [EBLabTheme inkPrimary] : [EBLabTheme rustDanger];
            nameLbl.text = row.name;

            UILabel *detailLbl = [[UILabel alloc] init];
            detailLbl.font = [EBLabTheme monoMetricFontOfSize:11.5 weight:UIFontWeightMedium];
            detailLbl.textColor = [EBLabTheme inkMuted];
            detailLbl.textAlignment = NSTextAlignmentRight;
            detailLbl.text = row.statusDetail;
            [detailLbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

            UIStackView *head = [[UIStackView alloc] initWithArrangedSubviews:@[nameLbl, detailLbl]];
            head.axis = UILayoutConstraintAxisHorizontal;
            head.spacing = 8.0;
            head.alignment = UIStackViewAlignmentCenter;

            UIProgressView *bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
            bar.progress = (float)(row.alive ? row.health : 0.0);
            bar.progressTintColor = (row.health > 0.65) ? [EBLabTheme mossAccent] : ((row.health > 0.35) ? [EBLabTheme amberWarn] : [EBLabTheme rustDanger]);
            bar.trackTintColor = [EBLabTheme hairlineColor];
            bar.layer.cornerRadius = 2.0;
            bar.clipsToBounds = YES;
            [bar.heightAnchor constraintEqualToConstant:4.0].active = YES;

            UIStackView *rowBox = [[UIStackView alloc] initWithArrangedSubviews:@[head, bar]];
            rowBox.axis = UILayoutConstraintAxisVertical;
            rowBox.spacing = 6.0;
            rowBox.translatesAutoresizingMaskIntoConstraints = NO;
            [card addSubview:rowBox];
            [NSLayoutConstraint activateConstraints:@[
                [rowBox.topAnchor constraintEqualToAnchor:card.topAnchor constant:10],
                [rowBox.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-10],
                [rowBox.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
                [rowBox.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
            ]];
            [_tabStack addArrangedSubview:card];
        }
    } else {
        NSArray<NSString *> *logs = _vm.recentTimelineEntries;
        if (logs.count == 0) {
            UILabel *empty = [[UILabel alloc] init];
            empty.font = [EBLabTheme handwrittenFontOfSize:14.0];
            empty.textColor = [EBLabTheme inkMuted];
            empty.numberOfLines = 0;
            empty.text = @"暂无显著生态事件，可提高倍速继续观察。";
            [_tabStack addArrangedSubview:empty];
        } else {
            for (NSUInteger i = 0; i < logs.count; ++i) {
                UILabel *evLbl = [[UILabel alloc] init];
                evLbl.numberOfLines = 0;
                evLbl.attributedText = [EBLabTheme attributedBodyText:logs[i]
                                                             fontSize:12.5
                                                                color:[EBLabTheme inkPrimary]
                                                          lineSpacing:4.0];
                [_tabStack addArrangedSubview:evLbl];
                if (i + 1 < logs.count) {
                    UIView *sep = [[UIView alloc] init];
                    sep.backgroundColor = [EBLabTheme hairlineColor];
                    [sep.heightAnchor constraintEqualToConstant:0.5].active = YES;
                    [_tabStack addArrangedSubview:sep];
                }
            }
        }
    }
}

#pragma mark - Actions & P6 Tools

- (void)onTapMagnifier {
    BOOL next = !_cameraController.isMagnifierEnabled;
    [_cameraController setMagnifierEnabled:next animated:YES];
    UIImageSymbolConfiguration *navCfg = [UIImageSymbolConfiguration configurationWithPointSize:16.5 weight:UIImageSymbolWeightMedium];
    _magnifierItem.image = [UIImage systemImageNamed:(next ? @"minus.magnifyingglass" : @"magnifyingglass")
                                   withConfiguration:navCfg];
    _magnifierItem.tintColor = next ? [EBLabTheme mossAccent] : nil;
}

- (void)onTapTwinExperiment {
    [_coordinator openTwinExperimentForBottleID:_vm.bottleID];
}

- (void)toggleAmbientAudio {
    _ambientAudio.enabled = !_ambientAudio.isEnabled;
}

- (void)onTapDebugDashboard {
    [_coordinator openDebugDashboard];
}

- (void)confirmDeleteBottle {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"删除生态瓶？"
                                                               message:@"将永久移除该生态瓶及所有历史日志，无法恢复。"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        if ([self->_vm deleteBottleWithError:nil]) {
            [self.navigationController popViewControllerAnimated:YES];
        }
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)presentRecipeCodeAlert {
    EBBottleRecord *rec = _vm.record;
    if (!rec) { return; }
    NSString *code = [EBRecipeCodeService encodeConfig:rec.config seed:rec.seed error:nil] ?: @"";
    UIImage *qr = [EBRecipeCodeService qrCodeImageForRecipeCode:code size:180.0];

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"生态瓶配方码"
                                                               message:[NSString stringWithFormat:@"复制此码分享或复现相同初始瓶：\n%@", code]
                                                        preferredStyle:UIAlertControllerStyleAlert];
    if (qr) {
        UIImageView *iv = [[UIImageView alloc] initWithImage:qr];
        iv.frame = CGRectMake(45, 0, 180, 180);
        UIViewController *holder = [[UIViewController alloc] init];
        holder.preferredContentSize = CGSizeMake(270, 190);
        [holder.view addSubview:iv];
        [ac setValue:holder forKey:@"contentViewController"];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"复制配方码" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [UIPasteboard generalPasteboard].string = code;
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)exportReplicationChecklist {
    EBBottleRecord *rec = _vm.record;
    if (!rec) { return; }
    NSString *code = [EBRecipeCodeService encodeConfig:rec.config seed:rec.seed error:nil];
    UIImage *guide = [EBReplicationGuideRenderer renderGuideImageForBottleName:rec.name
                                                                        config:rec.config
                                                                       species:_vm.speciesRepository
                                                                    recipeCode:code];
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[guide] applicationActivities:nil];
    [EBLabTheme configurePopoverForController:share sourceView:self.view barButtonItem:nil];
    [self presentViewController:share animated:YES completion:nil];
}

- (void)exportTimelapseVideo {
    EBBottleRecord *rec = _vm.record;
    NSArray<EBBottleSnapshot *> *snaps = [_vm snapshotsForTimelapse];
    if (!rec || snaps.count == 0) { return; }

    UIAlertController *prog = [UIAlertController alertControllerWithTitle:@"正在导出延时摄影…"
                                                                 message:@"使用离屏渲染合成 MP4"
                                                          preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:prog animated:YES completion:nil];

    [EBTimelapseExporter exportTimelapseWithConfig:rec.config
                                         snapshots:snaps
                                        bottleName:rec.name
                                        renderSize:CGSizeMake(1080, 1920)
                                               fps:15
                                          progress:nil
                                        completion:^(NSURL *outputURL, NSError *error) {
        [prog dismissViewControllerAnimated:YES completion:^{
            if (outputURL) {
                UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[outputURL] applicationActivities:nil];
                [EBLabTheme configurePopoverForController:share sourceView:self.view barButtonItem:nil];
                [self presentViewController:share animated:YES completion:nil];
            } else {
                UIAlertController *errAc = [UIAlertController alertControllerWithTitle:@"导出失败"
                                                                              message:error.localizedDescription ?: @"未知错误"
                                                                       preferredStyle:UIAlertControllerStyleAlert];
                [errAc addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
                [self presentViewController:errAc animated:YES completion:nil];
            }
        }];
    }];
}

- (void)presentAchievementsAlert {
    NSMutableString *msg = [NSMutableString string];
    for (EBAchievementInfo *a in [_vm.achievementService allAchievements]) {
        [msg appendFormat:@"%@ %@\n%@\n\n", a.unlocked ? @"★" : @"☆", a.title, a.subtitle];
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"实验室成就与彩蛋"
                                                               message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)onTapToggleDrawer { [self updateDrawerVisibilityForExpanded:!_drawerExpanded]; }
- (void)onSwipeDrawerUp { [self updateDrawerVisibilityForExpanded:YES]; }
- (void)onSwipeDrawerDown { [self updateDrawerVisibilityForExpanded:NO]; }
- (void)onTabChanged:(UISegmentedControl *)sender { [self syncDrawerFromViewModel]; }

- (void)onSpeedSegChanged:(UISegmentedControl *)sender {
    double speeds[] = {1.0, 24.0, 120.0, 1000.0};
    [_vm setSpeedMultiplier:speeds[MIN(3, MAX(0, sender.selectedSegmentIndex))]];
}

- (void)onTapJournal { [_coordinator openJournalForBottleID:_vm.bottleID]; }
- (void)onTapAutopsy { [_coordinator openAutopsyForBottleID:_vm.bottleID snapshot:_vm.currentSnapshot]; }

- (void)onTapMoveToShelf {
    NSError *err = nil;
    if ([_vm moveToShelfWithError:&err]) {
        [EBLabTheme animateStampInView:_statusPill];
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"已移上架子"
                                                                   message:@"该瓶已转为 1:1 实时演化，可在标本架随时采集插穗或孢子。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"前往标本架" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self->_coordinator openShelf];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"留在此处" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    }
}

#pragma mark - SCNSceneRendererDelegate & EBBottleCameraDelegate

- (void)renderer:(id<SCNSceneRenderer>)renderer updateAtTime:(NSTimeInterval)time {
    CFTimeInterval now = CACurrentMediaTime();
    NSTimeInterval dt = (_lastFrameTime > 0.0) ? MIN(0.05, now - _lastFrameTime) : 0.016;
    _lastFrameTime = now;
    [_cameraController updateParallax];

    EBBottleSnapshot *curr = _vm.currentSnapshot;
    if (!curr) { return; }
    double alpha = MIN(1.0, MAX(0.0, (now - _vm.lastSnapshotWallTime) / 0.12));
    EBLightPosition lp = (EBLightPosition)_vm.record.config.lightPos;
    EBVisualState *vs = [_visualMapper visualStateFromPrevious:_vm.previousSnapshot
                                                       current:curr
                                                         alpha:alpha
                                                      lightPos:lp
                                                  wallPhaseSec:now];

    if (vs.maxMoldCoverage > 0.02 && (now - _lastMoldUpdateTime) >= 0.10) {
        _lastMoldUpdateTime = now;
        _cachedMoldImage = [_moldGenerator stepWithMoldGridData:vs.moldGrid steps:2];
    } else if (vs.maxMoldCoverage <= 0.01) {
        _cachedMoldImage = nil;
    }

    [_sceneBuilder applyVisualState:vs moldTexture:_cachedMoldImage deltaTime:dt];
    if (_ambientAudio.isEnabled) {
        float health = curr.plants.firstObject ? (float)curr.plants.firstObject.health : 0.8f;
        [_ambientAudio updateWithDaylight:(float)fmin(1.0, vs.sunIntensity / 900.0) bottleHealth:health];
    }
}

- (void)bottleCameraDidTapGlass {
    [_sceneBuilder triggerGlassTapImpulse];
    [_ambientAudio triggerGlassTapPing];
}

@end
