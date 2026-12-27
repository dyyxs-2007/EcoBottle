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

@interface EBCuttingHarvestSheetViewController : UIViewController
- (instancetype)initWithViewModel:(EBBottleDetailViewModel *)viewModel;
@end

@implementation EBCuttingHarvestSheetViewController {
    EBBottleDetailViewModel *_vm;
    UIView *_inventoryCard;
    UILabel *_inventoryLabel;
    UIView *_toastBanner;
    UILabel *_toastLabel;
    UIStackView *_plantsStack;
    UINotificationFeedbackGenerator *_haptic;
}

- (instancetype)initWithViewModel:(EBBottleDetailViewModel *)viewModel {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _vm = viewModel;
        _haptic = [[UINotificationFeedbackGenerator alloc] init];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"采集驯化插穗";
    [EBLabTheme applyPaperBackgroundToView:self.view];
    [EBLabTheme configureNavigationBarAppearance:self.navigationController.navigationBar];

    UIBarButtonItem *doneBtn = [[UIBarButtonItem alloc] initWithTitle:@"完成"
                                                                style:UIBarButtonItemStyleDone
                                                               target:self
                                                               action:@selector(onTapDone)];
    [doneBtn setTitleTextAttributes:@{NSFontAttributeName: [EBLabTheme bodyMediumFontOfSize:15.5]} forState:UIControlStateNormal];
    self.navigationItem.rightBarButtonItem = doneBtn;

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.alwaysBounceVertical = YES;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *rootStack = [[UIStackView alloc] init];
    rootStack.axis = UILayoutConstraintAxisVertical;
    rootStack.spacing = 12.0;
    rootStack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:rootStack];

    // Live Inventory Banner
    _inventoryCard = [[UIView alloc] init];
    _inventoryCard.backgroundColor = [[EBLabTheme mossAccent] colorWithAlphaComponent:0.10];
    _inventoryCard.layer.cornerRadius = [EBLabTheme radiusMedium];
    _inventoryCard.layer.cornerCurve = kCACornerCurveContinuous;
    _inventoryCard.layer.borderWidth = 0.5;
    _inventoryCard.layer.borderColor = [[EBLabTheme mossAccent] colorWithAlphaComponent:0.25].CGColor;

    UIImageSymbolConfiguration *leafCfg = [UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightMedium];
    UIImageView *leafIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"leaf.fill" withConfiguration:leafCfg]];
    leafIcon.tintColor = [EBLabTheme mossAccent];
    [leafIcon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    _inventoryLabel = [[UILabel alloc] init];
    _inventoryLabel.font = [EBLabTheme bodyMediumFontOfSize:12.5];
    _inventoryLabel.textColor = [EBLabTheme mossAccent];
    _inventoryLabel.numberOfLines = 0;

    UIStackView *invRow = [[UIStackView alloc] initWithArrangedSubviews:@[leafIcon, _inventoryLabel]];
    invRow.axis = UILayoutConstraintAxisHorizontal;
    invRow.spacing = 8.0;
    invRow.alignment = UIStackViewAlignmentCenter;
    invRow.translatesAutoresizingMaskIntoConstraints = NO;
    [_inventoryCard addSubview:invRow];
    [NSLayoutConstraint activateConstraints:@[
        [invRow.topAnchor constraintEqualToAnchor:_inventoryCard.topAnchor constant:10],
        [invRow.bottomAnchor constraintEqualToAnchor:_inventoryCard.bottomAnchor constant:-10],
        [invRow.leadingAnchor constraintEqualToAnchor:_inventoryCard.leadingAnchor constant:12],
        [invRow.trailingAnchor constraintEqualToAnchor:_inventoryCard.trailingAnchor constant:-12],
    ]];
    [rootStack addArrangedSubview:_inventoryCard];

    UILabel *noteLbl = [[UILabel alloc] init];
    noteLbl.font = [EBLabTheme bodyFontOfSize:12.0];
    noteLbl.textColor = [EBLabTheme inkMuted];
    noteLbl.text = @"采穗防起霉 · 子瓶享 NSC +75% 与世代继承";
    [rootStack addArrangedSubview:noteLbl];

    // Inline feedback toast banner (hidden until a cutting is harvested)
    _toastBanner = [[UIView alloc] init];
    _toastBanner.backgroundColor = [EBLabTheme mossButtonFill];
    _toastBanner.layer.cornerRadius = [EBLabTheme radiusMedium];
    _toastBanner.layer.cornerCurve = kCACornerCurveContinuous;
    _toastBanner.hidden = YES;

    _toastLabel = [[UILabel alloc] init];
    _toastLabel.font = [EBLabTheme bodyMediumFontOfSize:12.5];
    _toastLabel.textColor = [UIColor whiteColor];
    _toastLabel.numberOfLines = 0;
    _toastLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_toastBanner addSubview:_toastLabel];
    [NSLayoutConstraint activateConstraints:@[
        [_toastLabel.topAnchor constraintEqualToAnchor:_toastBanner.topAnchor constant:9],
        [_toastLabel.bottomAnchor constraintEqualToAnchor:_toastBanner.bottomAnchor constant:-9],
        [_toastLabel.leadingAnchor constraintEqualToAnchor:_toastBanner.leadingAnchor constant:12],
        [_toastLabel.trailingAnchor constraintEqualToAnchor:_toastBanner.trailingAnchor constant:-12],
    ]];
    [rootStack addArrangedSubview:_toastBanner];

    UILabel *secLbl = [[UILabel alloc] init];
    secLbl.font = [EBLabTheme bodyMediumFontOfSize:13.0];
    secLbl.textColor = [EBLabTheme inkMuted];
    secLbl.text = @"瓶内植株状态 · 选择对象采集";
    [rootStack addArrangedSubview:secLbl];

    _plantsStack = [[UIStackView alloc] init];
    _plantsStack.axis = UILayoutConstraintAxisVertical;
    _plantsStack.spacing = 10.0;
    [rootStack addArrangedSubview:_plantsStack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],

        [rootStack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:14],
        [rootStack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [rootStack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [rootStack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [rootStack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];

    [self rebuildCards];
}

- (void)rebuildCards {
    _inventoryLabel.text = _vm.cuttingInventorySummary;
    for (UIView *v in _plantsStack.arrangedSubviews) {
        [_plantsStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }

    NSArray<EBPlantRowItem *> *rows = _vm.plantRows;
    if (rows.count == 0) {
        UILabel *empty = [[UILabel alloc] init];
        empty.font = [EBLabTheme bodyFontOfSize:13.0];
        empty.textColor = [EBLabTheme inkMuted];
        empty.text = @"当前瓶内暂无可采集植株。";
        [_plantsStack addArrangedSubview:empty];
        return;
    }

    for (EBPlantRowItem *row in rows) {
        UIView *card = [[UIView alloc] init];
        card.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.96];
        card.layer.cornerRadius = [EBLabTheme radiusLarge];
        card.layer.cornerCurve = kCACornerCurveContinuous;
        card.layer.borderWidth = 0.5;
        card.layer.borderColor = (row.eligibleForHarvest ? [[EBLabTheme mossAccent] colorWithAlphaComponent:0.28] : [EBLabTheme hairlineColor]).CGColor;

        UIView *emblemWrap = [[UIView alloc] init];
        emblemWrap.backgroundColor = row.eligibleForHarvest
            ? [[EBLabTheme mossAccent] colorWithAlphaComponent:0.10]
            : [EBLabTheme surfaceSunken];
        emblemWrap.layer.cornerRadius = 12.0;
        emblemWrap.layer.cornerCurve = kCACornerCurveContinuous;
        emblemWrap.translatesAutoresizingMaskIntoConstraints = NO;
        [emblemWrap.widthAnchor constraintEqualToConstant:44.0].active = YES;
        [emblemWrap.heightAnchor constraintEqualToConstant:44.0].active = YES;

        UIImage *emblem = [EBLabTheme botanicalIconForSpeciesCode:row.speciesCode
                                                         isAnimal:NO
                                                             size:CGSizeMake(24.0, 24.0)
                                                        tintColor:(row.eligibleForHarvest ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted])];
        UIImageView *iv = [[UIImageView alloc] initWithImage:[emblem imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]];
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.translatesAutoresizingMaskIntoConstraints = NO;
        [emblemWrap addSubview:iv];
        [NSLayoutConstraint activateConstraints:@[
            [iv.centerXAnchor constraintEqualToAnchor:emblemWrap.centerXAnchor],
            [iv.centerYAnchor constraintEqualToAnchor:emblemWrap.centerYAnchor],
            [iv.widthAnchor constraintEqualToConstant:26.0],
            [iv.heightAnchor constraintEqualToConstant:26.0],
        ]];

        UILabel *nameLbl = [[UILabel alloc] init];
        nameLbl.font = [EBLabTheme bodyMediumFontOfSize:15.0];
        nameLbl.textColor = row.alive ? [EBLabTheme inkPrimary] : [EBLabTheme rustDanger];
        nameLbl.text = row.name;

        UILabel *metaLbl = [[UILabel alloc] init];
        metaLbl.font = [EBLabTheme monoMetricFontOfSize:11.5 weight:UIFontWeightRegular];
        metaLbl.textColor = [EBLabTheme inkSecondary];
        metaLbl.text = row.alive
            ? [NSString stringWithFormat:@"叶茎碳 %.2f gC · 健康 %.0f%%", row.leafAndStemGC, row.health * 100.0]
            : @"植株已枯萎";

        UIProgressView *bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
        bar.progress = (float)(row.alive ? row.health : 0.0);
        bar.progressTintColor = (row.health > 0.65) ? [EBLabTheme mossAccent] : ((row.health > 0.35) ? [EBLabTheme amberWarn] : [EBLabTheme rustDanger]);
        bar.trackTintColor = [EBLabTheme hairlineColor];
        bar.layer.cornerRadius = 2.0;
        bar.clipsToBounds = YES;
        [bar.heightAnchor constraintEqualToConstant:4.0].active = YES;

        UIStackView *infoStack = [[UIStackView alloc] initWithArrangedSubviews:@[nameLbl, metaLbl, bar]];
        infoStack.axis = UILayoutConstraintAxisVertical;
        infoStack.spacing = 4.0;
        [infoStack setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

        UIButton *cutBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        cutBtn.tag = row.plantIndex;
        if (row.eligibleForHarvest) {
            UIImageSymbolConfiguration *sCfg = [UIImageSymbolConfiguration configurationWithPointSize:12.0 weight:UIImageSymbolWeightSemibold];
            [cutBtn setImage:[UIImage systemImageNamed:@"scissors" withConfiguration:sCfg] forState:UIControlStateNormal];
            [cutBtn setTitle:@"采集" forState:UIControlStateNormal];
            [EBLabTheme styleInkButton:cutBtn primary:YES];
            cutBtn.contentEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 12);
            cutBtn.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
        } else {
            [cutBtn setTitle:(row.alive ? @"生物量不足" : @"已枯萎") forState:UIControlStateNormal];
            [EBLabTheme styleInkButton:cutBtn primary:NO];
            cutBtn.contentEdgeInsets = UIEdgeInsetsMake(0, 10, 0, 10);
            cutBtn.enabled = NO;
            cutBtn.alpha = 0.55;
        }
        [cutBtn.heightAnchor constraintEqualToConstant:36.0].active = YES;
        [cutBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [cutBtn setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [cutBtn addTarget:self action:@selector(onTapHarvestRow:) forControlEvents:UIControlEventTouchUpInside];

        UIStackView *rowStack = [[UIStackView alloc] initWithArrangedSubviews:@[emblemWrap, infoStack, cutBtn]];
        rowStack.axis = UILayoutConstraintAxisHorizontal;
        rowStack.spacing = 12.0;
        rowStack.alignment = UIStackViewAlignmentCenter;
        rowStack.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:rowStack];
        [NSLayoutConstraint activateConstraints:@[
            [rowStack.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
            [rowStack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
            [rowStack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
            [rowStack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        ]];
        [_plantsStack addArrangedSubview:card];
    }
}

- (void)onTapHarvestRow:(UIButton *)sender {
    NSInteger idx = sender.tag;
    NSString *plantName = @"植物";
    for (EBPlantRowItem *r in _vm.plantRows) {
        if (r.plantIndex == idx) { plantName = r.name; break; }
    }
    NSError *err = nil;
    if ([_vm harvestCuttingAtPlantIndex:idx error:&err]) {
        [_haptic notificationOccurred:UINotificationFeedbackTypeSuccess];
        _toastLabel.text = [NSString stringWithFormat:@"已采下「%@」驯化插穗并存入造瓶库存（母株保留根基继续生长）", plantName];
        _toastBanner.hidden = NO;
        [self rebuildCards];
        [EBLabTheme animateStampInView:_inventoryCard];
    } else if (err) {
        [_haptic notificationOccurred:UINotificationFeedbackTypeWarning];
        EBLabDialogController *errDlg = [EBLabDialogController dialogWithTitle:@"无法采集"
                                                                       message:err.localizedDescription
                                                                          tone:EBLabDialogToneWarning
                                                                    symbolName:nil
                                                                preferredStyle:EBLabDialogStyleAlert];
        [errDlg addAction:[EBLabDialogAction actionWithTitle:@"知道了" style:EBLabDialogActionStylePrimary handler:nil]];
        [errDlg presentFromViewController:self animated:YES];
    }
}

- (void)onTapDone {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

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

    UIView *_careToolbarHost;
    UIVisualEffectView *_careToolbarView;
    UIView *_careFeedbackPill;
    UILabel *_careFeedbackLabel;
    UIView *_dragToolGhost;
    UIImageView *_dragToolGhostIcon;
    UILabel *_dragToolHintLabel;
    BOOL _dragTargetEngaged;
    NSInteger _dragToolTag;
    UINotificationFeedbackGenerator *_careNotifyHaptic;
    UISelectionFeedbackGenerator *_careSelectHaptic;

    UIView *_drawerShadowHost;
    UIVisualEffectView *_drawerView;
    UIView *_drawerHeaderHitView;
    NSLayoutConstraint *_drawerHeightConstraint;
    NSArray<NSLayoutConstraint *> *_expandedOnlyConstraints;
    BOOL _drawerExpanded;
    UIViewPropertyAnimator *_drawerAnimator;

    UIBarButtonItem *_magnifierItem;
    UIBarButtonItem *_journalItem;
    UIBarButtonItem *_toolsItem;

    UILabel *_headlineLabel;
    UIView *_statusDotView;
    UILabel *_statusLabel;
    UILabel *_dayMetaLabel;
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
    UIView *_controlSlotContainer;
    UIView *_deskSpeedContainer;
    UISegmentedControl *_speedSeg;
    UILabel *_speedHintLabel;
    UIView *_shelfSpecimenBar;
    UILabel *_shelfSpecimenMetaLabel;
    UIButton *_harvestCuttingBtn;
    UIScrollView *_tabScroll;
    UIStackView *_tabStack;
    UIButton *_autopsyBtn;
    UIButton *_shelfBtn;
    BOOL _isVisible;
    BOOL _hasAppliedEnvLighting;
    BOOL _lastAppliedShelfMode;
    EBLightPosition _lastAppliedLightPos;
    double _lastAppliedLightUmol;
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
    [self setupFloatingCareToolbar];

    _careNotifyHaptic = [[UINotificationFeedbackGenerator alloc] init];
    _careSelectHaptic = [[UISelectionFeedbackGenerator alloc] init];

    __weak typeof(self) weakSelf = self;
    _vm.onSnapshotUpdated = ^{ [weakSelf syncDrawerFromViewModel]; };
    [self syncDrawerFromViewModel];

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
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    _scnView.playing = NO;
    _scnView.delegate = nil;
}

- (void)onAppWillResignActive {
    _scnView.playing = NO;
}

- (void)onAppDidBecomeActive {
    if (_isVisible) {
        _scnView.playing = YES;
    }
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

    NSMutableArray<UIMenuElement *> *sections = [NSMutableArray array];

    if (_vm.isOnShelf) {
        UIAction *harvestAction = [UIAction actionWithTitle:@"采集驯化插穗 / 孢子"
                                                      image:[UIImage systemImageNamed:@"scissors"]
                                                 identifier:nil
                                                    handler:^(__kindof UIAction *a) {
            [weakSelf onTapHarvestCutting];
        }];
        if (_vm.isCollapsed) {
            harvestAction.attributes = UIMenuElementAttributesDisabled;
        }
        [sections addObject:[UIMenu menuWithTitle:@"标本培育"
                                            image:nil
                                       identifier:nil
                                          options:UIMenuOptionsDisplayInline
                                         children:@[harvestAction]]];
    } else {
        UIAction *relocateAction = [UIAction actionWithTitle:@"移位调光（保留纯密闭）"
                                                       image:[UIImage systemImageNamed:@"sun.max"]
                                                  identifier:nil
                                                     handler:^(__kindof UIAction *a) {
            [weakSelf presentRelocateLightSheet];
        }];
        UIAction *ventAction = [UIAction actionWithTitle:@"开盖换气（降湿/补 O₂）"
                                                   image:[UIImage systemImageNamed:@"wind"]
                                              identifier:nil
                                                 handler:^(__kindof UIAction *a) {
            [weakSelf triggerCareActionWithTag:2 fromDrag:NO];
        }];
        UIAction *mistAction = [UIAction actionWithTitle:@"微雾补水（+12 mL）"
                                                   image:[UIImage systemImageNamed:@"drop"]
                                              identifier:nil
                                                 handler:^(__kindof UIAction *a) {
            [weakSelf triggerCareActionWithTag:0 fromDrag:NO];
        }];
        UIAction *springtailAction = [UIAction actionWithTitle:@"补投跳虫（+10 只）"
                                                         image:[UIImage systemImageNamed:@"ant"]
                                                    identifier:nil
                                                       handler:^(__kindof UIAction *a) {
            [weakSelf triggerFaunaInoculation:0];
        }];
        UIAction *pruneAction = [UIAction actionWithTitle:@"清理腐株枯叶（阻断霉变）"
                                                    image:[UIImage systemImageNamed:@"scissors"]
                                               identifier:nil
                                                  handler:^(__kindof UIAction *a) {
            [weakSelf triggerCareActionWithTag:1 fromDrag:NO];
        }];
        UIAction *snailAction = [UIAction actionWithTitle:@"投放琥珀蜗牛（+3 只）"
                                                    image:[UIImage systemImageNamed:@"tortoise"]
                                               identifier:nil
                                                  handler:^(__kindof UIAction *a) {
            [weakSelf triggerFaunaInoculation:2];
        }];
        UIAction *predatorAction = [UIAction actionWithTitle:@"投放天敌拟蝎（+2 只）"
                                                       image:[UIImage systemImageNamed:@"ladybug"]
                                                  identifier:nil
                                                     handler:^(__kindof UIAction *a) {
            [weakSelf triggerFaunaInoculation:3];
        }];
        if (_vm.isCollapsed) {
            ventAction.attributes = UIMenuElementAttributesDisabled;
            mistAction.attributes = UIMenuElementAttributesDisabled;
            springtailAction.attributes = UIMenuElementAttributesDisabled;
            pruneAction.attributes = UIMenuElementAttributesDisabled;
            snailAction.attributes = UIMenuElementAttributesDisabled;
            predatorAction.attributes = UIMenuElementAttributesDisabled;
        }
        [sections addObject:[UIMenu menuWithTitle:@"微气候养护"
                                            image:nil
                                       identifier:nil
                                          options:UIMenuOptionsDisplayInline
                                         children:@[relocateAction, ventAction, mistAction, pruneAction, springtailAction, snailAction, predatorAction]]];
    }

    UIAction *twinAction = [UIAction actionWithTitle:@"孪生瓶对照实验（±微调）"
                                               image:[UIImage systemImageNamed:@"square.split.2x1"]
                                          identifier:nil
                                             handler:^(__kindof UIAction *a) {
        [weakSelf onTapTwinExperiment];
    }];
    UIAction *autopsyAction = [UIAction actionWithTitle:(_vm.isCollapsed ? @"尸检报告" : @"尸检报告（生态死亡后解锁）")
                                                  image:[UIImage systemImageNamed:@"stethoscope"]
                                             identifier:nil
                                                handler:^(__kindof UIAction *a) {
        [weakSelf onTapAutopsy];
    }];
    if (!_vm.isCollapsed) {
        autopsyAction.attributes = UIMenuElementAttributesDisabled;
    }
    UIAction *achieveAction = [UIAction actionWithTitle:@"实验室成就"
                                                  image:[UIImage systemImageNamed:@"medal"]
                                             identifier:nil
                                                handler:^(__kindof UIAction *a) {
        [weakSelf presentAchievementsAlert];
    }];
    [sections addObject:[UIMenu menuWithTitle:@"实验分析"
                                        image:nil
                                   identifier:nil
                                      options:UIMenuOptionsDisplayInline
                                     children:@[twinAction, autopsyAction, achieveAction]]];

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
    [sections addObject:[UIMenu menuWithTitle:@"分享与工具"
                                        image:nil
                                   identifier:nil
                                      options:UIMenuOptionsDisplayInline
                                     children:@[recipeAction, timelapseAction, guideAction, audioAction, debugAction]]];

    NSMutableArray<UIAction *> *manageActions = [NSMutableArray array];
    if (!_vm.isOnShelf) {
        UIAction *shelfAction = [UIAction actionWithTitle:@"移上标本架"
                                                    image:[UIImage systemImageNamed:@"archivebox"]
                                               identifier:nil
                                                  handler:^(__kindof UIAction *a) {
            [weakSelf onTapMoveToShelf];
        }];
        if (!_vm.canMoveToShelf) {
            shelfAction.attributes = UIMenuElementAttributesDisabled;
        }
        [manageActions addObject:shelfAction];
    }
    UIAction *deleteAction = [UIAction actionWithTitle:@"删除此生态瓶"
                                                 image:[UIImage systemImageNamed:@"trash"]
                                            identifier:nil
                                               handler:^(__kindof UIAction *a) {
        [weakSelf confirmDeleteBottle];
    }];
    deleteAction.attributes = UIMenuElementAttributesDestructive;
    [manageActions addObject:deleteAction];

    [sections addObject:[UIMenu menuWithTitle:@""
                                        image:nil
                                   identifier:nil
                                      options:UIMenuOptionsDisplayInline
                                     children:manageActions]];

    return sections;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _isVisible = YES;
    [_vm reload];
    _scnView.playing = YES;
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    if (!_drawerExpanded && _drawerHeightConstraint) {
        _drawerHeightConstraint.constant = [self collapsedDrawerHeight];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _isVisible = NO;
    _scnView.playing = NO;
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _isVisible = NO;
    [_cameraController stopMotion];
    _scnView.playing = NO;
}

- (void)setupSceneView {
    EBBottleConfig *cfg = _vm.record.config ?: [EBBottleConfig presetNamed:@"A"];
    uint32_t seed = [EBBottleSceneBuilder visualSeedForIdentifier:_vm.record.bottleID config:cfg];
    _sceneBuilder = [[EBBottleSceneBuilder alloc] initWithConfig:cfg visualSeed:seed];
    [_sceneBuilder setEnvironmentStyle:(_vm.isOnShelf ? EBSceneEnvironmentShelf : EBSceneEnvironmentDesk)];
    [_sceneBuilder setLightingForZonePosition:(EBLightPosition)cfg.lightPos intensityUmol:cfg.lightIntensityUmol];
    _cameraController = [[EBBottleCameraController alloc] initWithScene:_sceneBuilder.scene
                                                                targetY:_sceneBuilder.bottleHeightM * 0.45f];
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
    _scnView.delegate = self;
    _scnView.playing = YES;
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

- (void)setupWarningPill {
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    _warningPill = [[UIView alloc] init];
    _warningPill.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.95];
    _warningPill.layer.cornerRadius = [EBLabTheme radiusMedium];
    _warningPill.layer.cornerCurve = kCACornerCurveContinuous;
    _warningPill.layer.borderWidth = 0.5;
    _warningPill.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _warningPill.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    _warningPill.layer.shadowOpacity = 0.07f;
    _warningPill.layer.shadowRadius = 10.0;
    _warningPill.layer.shadowOffset = CGSizeMake(0, 3);
    _warningPill.hidden = YES;
    _warningPill.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_warningPill];

    UIView *accentBar = [[UIView alloc] init];
    accentBar.backgroundColor = [EBLabTheme rustDanger];
    accentBar.layer.cornerRadius = 1.5;
    accentBar.translatesAutoresizingMaskIntoConstraints = NO;
    [_warningPill addSubview:accentBar];

    _warningLabel = [[UILabel alloc] init];
    _warningLabel.font = [EBLabTheme bodyFontOfSize:12.0];
    _warningLabel.textColor = [EBLabTheme inkPrimary];
    _warningLabel.numberOfLines = 2;
    _warningLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_warningPill addSubview:_warningLabel];

    [NSLayoutConstraint activateConstraints:@[
        [_warningPill.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [_warningPill.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [_warningPill.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],

        [accentBar.leadingAnchor constraintEqualToAnchor:_warningPill.leadingAnchor constant:10],
        [accentBar.topAnchor constraintEqualToAnchor:_warningPill.topAnchor constant:9],
        [accentBar.bottomAnchor constraintEqualToAnchor:_warningPill.bottomAnchor constant:-9],
        [accentBar.widthAnchor constraintEqualToConstant:3.0],

        [_warningLabel.topAnchor constraintEqualToAnchor:_warningPill.topAnchor constant:9],
        [_warningLabel.bottomAnchor constraintEqualToAnchor:_warningPill.bottomAnchor constant:-9],
        [_warningLabel.leadingAnchor constraintEqualToAnchor:accentBar.trailingAnchor constant:9],
        [_warningLabel.trailingAnchor constraintEqualToAnchor:_warningPill.trailingAnchor constant:-12],
    ]];
}

- (CGFloat)collapsedDrawerHeight {
    CGFloat base = _vm.isOnShelf ? 238.0 : 244.0;
    return base + self.view.safeAreaInsets.bottom;
}

- (UIView *)metricColumnWithTitle:(NSString *)title outValueLabel:(UILabel *__strong *)outVal {
    UILabel *t = [[UILabel alloc] init];
    t.font = [EBLabTheme bodyFontOfSize:10.5];
    t.textColor = [EBLabTheme inkMuted];
    t.text = title;
    t.textAlignment = NSTextAlignmentCenter;

    UILabel *v = [[UILabel alloc] init];
    v.font = [EBLabTheme monoMetricFontOfSize:14.5 weight:UIFontWeightMedium];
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

    _drawerView = [EBLabTheme frostedSheetViewWithCornerRadius:[EBLabTheme radiusLarge]];
    _drawerView.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    _drawerView.translatesAutoresizingMaskIntoConstraints = NO;
    [_drawerShadowHost addSubview:_drawerView];

    UIView *content = _drawerView.contentView;
    _drawerHeaderHitView = [[UIView alloc] init];
    _drawerHeaderHitView.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:_drawerHeaderHitView];

    UIView *handle = [[UIView alloc] init];
    handle.backgroundColor = [EBLabTheme hairlineColor];
    handle.layer.cornerRadius = 2.0;
    handle.translatesAutoresizingMaskIntoConstraints = NO;
    [_drawerHeaderHitView addSubview:handle];

    _headlineLabel = [[UILabel alloc] init];
    _headlineLabel.font = [EBLabTheme serifTitleFontOfSize:19.0];
    _headlineLabel.textColor = [EBLabTheme inkPrimary];
    _headlineLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    _statusDotView = [[UIView alloc] init];
    _statusDotView.layer.cornerRadius = 3.0;
    _statusDotView.translatesAutoresizingMaskIntoConstraints = NO;
    [_statusDotView.widthAnchor constraintEqualToConstant:6.0].active = YES;
    [_statusDotView.heightAnchor constraintEqualToConstant:6.0].active = YES;

    _statusLabel = [[UILabel alloc] init];
    _statusLabel.font = [EBLabTheme bodyMediumFontOfSize:12.0];
    _statusLabel.textColor = [EBLabTheme mossAccent];
    [_statusLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_statusLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    _dayMetaLabel = [[UILabel alloc] init];
    _dayMetaLabel.font = [EBLabTheme monoMetricFontOfSize:12.0 weight:UIFontWeightRegular];
    _dayMetaLabel.textColor = [EBLabTheme inkMuted];
    _dayMetaLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    UIView *metaSpacer = [[UIView alloc] init];
    [metaSpacer setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *metaRow = [[UIStackView alloc] initWithArrangedSubviews:@[_statusDotView, _statusLabel, _dayMetaLabel, metaSpacer]];
    metaRow.axis = UILayoutConstraintAxisHorizontal;
    metaRow.spacing = 5.0;
    metaRow.alignment = UIStackViewAlignmentCenter;

    UIStackView *titleInfoStack = [[UIStackView alloc] initWithArrangedSubviews:@[_headlineLabel, metaRow]];
    titleInfoStack.axis = UILayoutConstraintAxisVertical;
    titleInfoStack.spacing = 2.5;
    [titleInfoStack setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _toggleDrawerBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *chevCfg = [UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightSemibold];
    [_toggleDrawerBtn setImage:[UIImage systemImageNamed:@"chevron.up" withConfiguration:chevCfg] forState:UIControlStateNormal];
    _toggleDrawerBtn.tintColor = [EBLabTheme inkSecondary];
    _toggleDrawerBtn.accessibilityLabel = @"展开详情";
    [_toggleDrawerBtn addTarget:self action:@selector(onTapToggleDrawer) forControlEvents:UIControlEventTouchUpInside];
    [EBLabTheme attachPressFeedbackToButton:_toggleDrawerBtn];
    [_toggleDrawerBtn.widthAnchor constraintEqualToConstant:44.0].active = YES;
    [_toggleDrawerBtn.heightAnchor constraintEqualToConstant:44.0].active = YES;

    UIStackView *topRow = [[UIStackView alloc] initWithArrangedSubviews:@[titleInfoStack, _toggleDrawerBtn]];
    topRow.axis = UILayoutConstraintAxisHorizontal;
    topRow.spacing = 8.0;
    topRow.alignment = UIStackViewAlignmentCenter;
    topRow.translatesAutoresizingMaskIntoConstraints = NO;
    [_drawerHeaderHitView addSubview:topRow];

    UIView *o2Col = [self metricColumnWithTitle:@"氧气" outValueLabel:&_o2ValLabel];
    UIView *rhCol = [self metricColumnWithTitle:@"湿度" outValueLabel:&_rhValLabel];
    UIView *tempCol = [self metricColumnWithTitle:@"温度" outValueLabel:&_tempValLabel];
    UIView *moldCol = [self metricColumnWithTitle:@"霉菌" outValueLabel:&_moldValLabel];
    UIStackView *metricsRow = [[UIStackView alloc] initWithArrangedSubviews:@[o2Col, rhCol, tempCol, moldCol]];
    metricsRow.axis = UILayoutConstraintAxisHorizontal;
    metricsRow.distribution = UIStackViewDistributionFillEqually;
    metricsRow.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:metricsRow];

    UIView *metricsDivider = [[UIView alloc] init];
    metricsDivider.backgroundColor = [EBLabTheme hairlineColor];
    metricsDivider.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:metricsDivider];

    UIView *co2Col = [self metricColumnWithTitle:@"CO₂" outValueLabel:&_co2ValLabel];
    UIView *wfpsCol = [self metricColumnWithTitle:@"土壤含水" outValueLabel:&_wfpsValLabel];
    UIView *spCol = [self metricColumnWithTitle:@"白跳虫" outValueLabel:&_springtailValLabel];
    UIView *critCol = [self metricColumnWithTitle:@"临界指数" outValueLabel:&_criticalValLabel];
    UIStackView *metricsRow2 = [[UIStackView alloc] initWithArrangedSubviews:@[co2Col, wfpsCol, spCol, critCol]];
    metricsRow2.axis = UILayoutConstraintAxisHorizontal;
    metricsRow2.distribution = UIStackViewDistributionFillEqually;
    metricsRow2.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:metricsRow2];

    _controlSlotContainer = [[UIView alloc] init];
    _controlSlotContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:_controlSlotContainer];

    _deskSpeedContainer = [[UIView alloc] init];
    _deskSpeedContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [_controlSlotContainer addSubview:_deskSpeedContainer];

    _speedSeg = [[UISegmentedControl alloc] initWithItems:@[@"暂停", @"1×", @"24×", @"120×", @"1000×"]];
    _speedSeg.selectedSegmentIndex = 2;
    [EBLabTheme configureCompactSegmentedControl:_speedSeg];
    [_speedSeg addTarget:self action:@selector(onSpeedSegChanged:) forControlEvents:UIControlEventValueChanged];
    _speedSeg.translatesAutoresizingMaskIntoConstraints = NO;
    [_deskSpeedContainer addSubview:_speedSeg];

    _speedHintLabel = [[UILabel alloc] init];
    _speedHintLabel.font = [EBLabTheme bodyFontOfSize:11.0];
    _speedHintLabel.textColor = [EBLabTheme inkMuted];
    _speedHintLabel.textAlignment = NSTextAlignmentCenter;
    _speedHintLabel.text = @"标准观察 · 1 小时 ≈ 1 天";
    _speedHintLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_deskSpeedContainer addSubview:_speedHintLabel];

    // Shelf Specimen Action Bar (1:1 real-time display + prominent Cutting Harvest CTA)
    _shelfSpecimenBar = [[UIView alloc] init];
    _shelfSpecimenBar.backgroundColor = [EBLabTheme surfaceSunken];
    _shelfSpecimenBar.layer.cornerRadius = [EBLabTheme radiusMedium];
    _shelfSpecimenBar.layer.cornerCurve = kCACornerCurveContinuous;
    _shelfSpecimenBar.layer.borderWidth = 0.5;
    _shelfSpecimenBar.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _shelfSpecimenBar.translatesAutoresizingMaskIntoConstraints = NO;
    [_controlSlotContainer addSubview:_shelfSpecimenBar];

    UILabel *shelfModeBadge = [[UILabel alloc] init];
    shelfModeBadge.font = [EBLabTheme bodyMediumFontOfSize:12.5];
    shelfModeBadge.textColor = [EBLabTheme mossAccent];
    shelfModeBadge.text = @"标本架陈列 · 1:1 实时同步";

    _shelfSpecimenMetaLabel = [[UILabel alloc] init];
    _shelfSpecimenMetaLabel.font = [EBLabTheme monoMetricFontOfSize:11.0 weight:UIFontWeightRegular];
    _shelfSpecimenMetaLabel.textColor = [EBLabTheme inkSecondary];
    _shelfSpecimenMetaLabel.text = @"可随时修剪采集驯化插穗";
    _shelfSpecimenMetaLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    UIStackView *shelfInfoStack = [[UIStackView alloc] initWithArrangedSubviews:@[shelfModeBadge, _shelfSpecimenMetaLabel]];
    shelfInfoStack.axis = UILayoutConstraintAxisVertical;
    shelfInfoStack.spacing = 2.0;
    [shelfInfoStack setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _harvestCuttingBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *cutCfg = [UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightSemibold];
    [_harvestCuttingBtn setImage:[UIImage systemImageNamed:@"scissors" withConfiguration:cutCfg] forState:UIControlStateNormal];
    [_harvestCuttingBtn setTitle:@"采插穗" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:_harvestCuttingBtn primary:YES];
    _harvestCuttingBtn.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);
    _harvestCuttingBtn.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
    [_harvestCuttingBtn.heightAnchor constraintEqualToConstant:38.0].active = YES;
    [_harvestCuttingBtn setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_harvestCuttingBtn setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_harvestCuttingBtn addTarget:self action:@selector(onTapHarvestCutting) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *shelfBarRow = [[UIStackView alloc] initWithArrangedSubviews:@[shelfInfoStack, _harvestCuttingBtn]];
    shelfBarRow.axis = UILayoutConstraintAxisHorizontal;
    shelfBarRow.spacing = 10.0;
    shelfBarRow.alignment = UIStackViewAlignmentCenter;
    shelfBarRow.translatesAutoresizingMaskIntoConstraints = NO;
    [_shelfSpecimenBar addSubview:shelfBarRow];

    [NSLayoutConstraint activateConstraints:@[
        [_deskSpeedContainer.topAnchor constraintEqualToAnchor:_controlSlotContainer.topAnchor],
        [_deskSpeedContainer.bottomAnchor constraintEqualToAnchor:_controlSlotContainer.bottomAnchor],
        [_deskSpeedContainer.leadingAnchor constraintEqualToAnchor:_controlSlotContainer.leadingAnchor],
        [_deskSpeedContainer.trailingAnchor constraintEqualToAnchor:_controlSlotContainer.trailingAnchor],

        [_speedSeg.topAnchor constraintEqualToAnchor:_deskSpeedContainer.topAnchor],
        [_speedSeg.leadingAnchor constraintEqualToAnchor:_deskSpeedContainer.leadingAnchor],
        [_speedSeg.trailingAnchor constraintEqualToAnchor:_deskSpeedContainer.trailingAnchor],

        [_speedHintLabel.topAnchor constraintEqualToAnchor:_speedSeg.bottomAnchor constant:4],
        [_speedHintLabel.bottomAnchor constraintEqualToAnchor:_deskSpeedContainer.bottomAnchor],
        [_speedHintLabel.leadingAnchor constraintEqualToAnchor:_deskSpeedContainer.leadingAnchor],
        [_speedHintLabel.trailingAnchor constraintEqualToAnchor:_deskSpeedContainer.trailingAnchor],

        [_shelfSpecimenBar.topAnchor constraintEqualToAnchor:_controlSlotContainer.topAnchor],
        [_shelfSpecimenBar.bottomAnchor constraintLessThanOrEqualToAnchor:_controlSlotContainer.bottomAnchor],
        [_shelfSpecimenBar.leadingAnchor constraintEqualToAnchor:_controlSlotContainer.leadingAnchor],
        [_shelfSpecimenBar.trailingAnchor constraintEqualToAnchor:_controlSlotContainer.trailingAnchor],

        [shelfBarRow.topAnchor constraintEqualToAnchor:_shelfSpecimenBar.topAnchor constant:9],
        [shelfBarRow.bottomAnchor constraintEqualToAnchor:_shelfSpecimenBar.bottomAnchor constant:-9],
        [shelfBarRow.leadingAnchor constraintEqualToAnchor:_shelfSpecimenBar.leadingAnchor constant:12],
        [shelfBarRow.trailingAnchor constraintEqualToAnchor:_shelfSpecimenBar.trailingAnchor constant:-10],
    ]];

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

        [_drawerHeaderHitView.topAnchor constraintEqualToAnchor:content.topAnchor],
        [_drawerHeaderHitView.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [_drawerHeaderHitView.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],

        [handle.topAnchor constraintEqualToAnchor:_drawerHeaderHitView.topAnchor constant:8],
        [handle.centerXAnchor constraintEqualToAnchor:_drawerHeaderHitView.centerXAnchor],
        [handle.widthAnchor constraintEqualToConstant:36],
        [handle.heightAnchor constraintEqualToConstant:4],

        [topRow.topAnchor constraintEqualToAnchor:handle.bottomAnchor constant:2],
        [topRow.bottomAnchor constraintEqualToAnchor:_drawerHeaderHitView.bottomAnchor],
        [topRow.leadingAnchor constraintEqualToAnchor:_drawerHeaderHitView.leadingAnchor constant:16],
        [topRow.trailingAnchor constraintEqualToAnchor:_drawerHeaderHitView.trailingAnchor constant:-12],

        [metricsRow.topAnchor constraintEqualToAnchor:_drawerHeaderHitView.bottomAnchor constant:6],
        [metricsRow.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:12],
        [metricsRow.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],

        [metricsDivider.topAnchor constraintEqualToAnchor:metricsRow.bottomAnchor constant:5],
        [metricsDivider.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [metricsDivider.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [metricsDivider.heightAnchor constraintEqualToConstant:0.5],

        [metricsRow2.topAnchor constraintEqualToAnchor:metricsDivider.bottomAnchor constant:5],
        [metricsRow2.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:12],
        [metricsRow2.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-12],

        [_controlSlotContainer.topAnchor constraintEqualToAnchor:metricsRow2.bottomAnchor constant:10],
        [_controlSlotContainer.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [_controlSlotContainer.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],

        [_expandedContainer.topAnchor constraintEqualToAnchor:_controlSlotContainer.bottomAnchor constant:8],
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
    [_drawerHeaderHitView addGestureRecognizer:up];
    UISwipeGestureRecognizer *down = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(onSwipeDrawerDown)];
    down.direction = UISwipeGestureRecognizerDirectionDown;
    [_drawerHeaderHitView addGestureRecognizer:down];
}

- (void)setupFloatingCareToolbar {
    _careToolbarHost = [[UIView alloc] init];
    _careToolbarHost.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    _careToolbarHost.layer.shadowOpacity = 0.08f;
    _careToolbarHost.layer.shadowRadius = 10.0;
    _careToolbarHost.layer.shadowOffset = CGSizeMake(0, 3);
    _careToolbarHost.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_careToolbarHost];

    _careToolbarView = [EBLabTheme frostedSheetViewWithCornerRadius:22.0];
    _careToolbarView.translatesAutoresizingMaskIntoConstraints = NO;
    [_careToolbarHost addSubview:_careToolbarView];

    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.distribution = UIStackViewDistributionFillEqually;
    row.spacing = 4.0;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [_careToolbarView.contentView addSubview:row];

    NSArray<NSDictionary *> *tools = @[
        @{@"title": @"喷雾", @"icon": @"drop", @"tag": @0},
        @{@"title": @"修剪", @"icon": @"scissors", @"tag": @1},
        @{@"title": @"换气", @"icon": @"wind", @"tag": @2},
        @{@"title": @"投放", @"icon": @"ant", @"tag": @3},
    ];
    UIImageSymbolConfiguration *icCfg = [UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightMedium];
    for (NSDictionary *t in tools) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        btn.tag = [t[@"tag"] integerValue];
        btn.tintColor = [EBLabTheme inkPrimary];
        [btn setImage:[UIImage systemImageNamed:t[@"icon"] withConfiguration:icCfg] forState:UIControlStateNormal];
        [btn setTitle:[NSString stringWithFormat:@" %@", t[@"title"]] forState:UIControlStateNormal];
        [btn setTitleColor:[EBLabTheme inkPrimary] forState:UIControlStateNormal];
        btn.titleLabel.font = [EBLabTheme bodyMediumFontOfSize:12.0];
        btn.contentEdgeInsets = UIEdgeInsetsMake(0, 10, 0, 10);
        btn.accessibilityLabel = t[@"title"];
        [btn addTarget:self action:@selector(onTapCareToolButton:) forControlEvents:UIControlEventTouchUpInside];
        [EBLabTheme attachPressFeedbackToButton:btn];

        UIPanGestureRecognizer *drag = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPanCareToolButton:)];
        [btn addGestureRecognizer:drag];
        [row addArrangedSubview:btn];
    }

    // Brief unobtrusive care feedback pill directly above the Care Toolbar
    _careFeedbackPill = [[UIView alloc] init];
    _careFeedbackPill.backgroundColor = [[EBLabTheme mossButtonFill] colorWithAlphaComponent:0.94];
    _careFeedbackPill.layer.cornerRadius = 14.0;
    _careFeedbackPill.layer.cornerCurve = kCACornerCurveContinuous;
    _careFeedbackPill.alpha = 0.0;
    _careFeedbackPill.userInteractionEnabled = NO;
    _careFeedbackPill.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_careFeedbackPill];

    _careFeedbackLabel = [[UILabel alloc] init];
    _careFeedbackLabel.font = [EBLabTheme bodyMediumFontOfSize:12.0];
    _careFeedbackLabel.textColor = [UIColor colorWithRed:0.99 green:0.98 blue:0.95 alpha:1.0];
    _careFeedbackLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_careFeedbackPill addSubview:_careFeedbackLabel];

    [NSLayoutConstraint activateConstraints:@[
        [_careToolbarHost.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_careToolbarHost.bottomAnchor constraintEqualToAnchor:_drawerShadowHost.topAnchor constant:-10.0],
        [_careToolbarHost.heightAnchor constraintEqualToConstant:44.0],
        [_careToolbarHost.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:16.0],
        [_careToolbarHost.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16.0],

        [_careToolbarView.topAnchor constraintEqualToAnchor:_careToolbarHost.topAnchor],
        [_careToolbarView.bottomAnchor constraintEqualToAnchor:_careToolbarHost.bottomAnchor],
        [_careToolbarView.leadingAnchor constraintEqualToAnchor:_careToolbarHost.leadingAnchor],
        [_careToolbarView.trailingAnchor constraintEqualToAnchor:_careToolbarHost.trailingAnchor],

        [row.topAnchor constraintEqualToAnchor:_careToolbarView.contentView.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:_careToolbarView.contentView.bottomAnchor],
        [row.leadingAnchor constraintEqualToAnchor:_careToolbarView.contentView.leadingAnchor constant:6.0],
        [row.trailingAnchor constraintEqualToAnchor:_careToolbarView.contentView.trailingAnchor constant:-6.0],

        [_careFeedbackPill.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_careFeedbackPill.bottomAnchor constraintEqualToAnchor:_careToolbarHost.topAnchor constant:-8.0],
        [_careFeedbackLabel.topAnchor constraintEqualToAnchor:_careFeedbackPill.topAnchor constant:6.0],
        [_careFeedbackLabel.bottomAnchor constraintEqualToAnchor:_careFeedbackPill.bottomAnchor constant:-6.0],
        [_careFeedbackLabel.leadingAnchor constraintEqualToAnchor:_careFeedbackPill.leadingAnchor constant:12.0],
        [_careFeedbackLabel.trailingAnchor constraintEqualToAnchor:_careFeedbackPill.trailingAnchor constant:-12.0],
    ]];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_careToolbarHost && !CGRectIsEmpty(_careToolbarHost.bounds)) {
        _careToolbarHost.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_careToolbarHost.bounds cornerRadius:22.0].CGPath;
    }
    if (_drawerShadowHost && !CGRectIsEmpty(_drawerShadowHost.bounds)) {
        _drawerShadowHost.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_drawerShadowHost.bounds
                                                                   byRoundingCorners:(UIRectCornerTopLeft | UIRectCornerTopRight)
                                                                         cornerRadii:CGSizeMake([EBLabTheme radiusLarge], [EBLabTheme radiusLarge])].CGPath;
    }
}

- (void)showCareFeedbackToast:(NSString *)text {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideCareFeedbackToast) object:nil];
    _careFeedbackLabel.text = text;
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    if (!reduceMotion && _careFeedbackPill.alpha < 0.1) {
        _careFeedbackPill.transform = CGAffineTransformMakeTranslation(0, 6.0);
    }
    [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_careFeedbackPill.alpha = 1.0;
        self->_careFeedbackPill.transform = CGAffineTransformIdentity;
    } completion:nil];
    [self performSelector:@selector(hideCareFeedbackToast) withObject:nil afterDelay:2.0];
}

- (void)hideCareFeedbackToast {
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_careFeedbackPill.alpha = 0.0;
        if (!reduceMotion) {
            self->_careFeedbackPill.transform = CGAffineTransformMakeTranslation(0, -6.0);
        }
    } completion:^(BOOL finished) {
        if (finished && self->_careFeedbackPill.alpha < 0.05) {
            self->_careFeedbackPill.transform = CGAffineTransformIdentity;
        }
    }];
}

- (void)onTapCareToolButton:(UIButton *)btn {
    [self triggerCareActionWithTag:btn.tag fromDrag:NO];
}

- (void)onPanCareToolButton:(UIPanGestureRecognizer *)gr {
    UIView *btn = gr.view;
    if (!btn || _vm.isOnShelf || _vm.isCollapsed) { return; }
    CGPoint pt = [gr locationInView:self.view];
    CGFloat targetLineY = CGRectGetMinY(_careToolbarHost.frame) - 34.0;
    BOOL insideTarget = (pt.y < targetLineY);

    NSArray<NSString *> *outlineIcons = @[@"drop", @"scissors", @"wind", @"ant"];
    NSArray<NSString *> *activeIcons = @[@"drop.fill", @"scissors", @"wind", @"ant.fill"];
    NSArray<NSString *> *names = @[@"喷雾", @"修剪", @"换气", @"投放"];
    NSInteger idx = MIN(3, MAX(0, btn.tag));
    UIImageSymbolConfiguration *ghostCfg = [UIImageSymbolConfiguration configurationWithPointSize:20.0 weight:UIImageSymbolWeightMedium];

    if (gr.state == UIGestureRecognizerStateBegan) {
        _dragToolTag = idx;
        _dragTargetEngaged = NO;
        [_careSelectHaptic prepare];

        if (!_dragToolGhost) {
            _dragToolGhost = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 56, 56)];
            _dragToolGhost.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.96];
            _dragToolGhost.layer.cornerRadius = 28.0;
            _dragToolGhost.layer.borderWidth = 1.5;
            _dragToolGhost.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
            _dragToolGhost.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
            _dragToolGhost.layer.shadowOpacity = 0.16f;
            _dragToolGhost.layer.shadowRadius = 12.0;
            _dragToolGhost.layer.shadowOffset = CGSizeMake(0, 4);
            _dragToolGhost.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:_dragToolGhost.bounds].CGPath;
            _dragToolGhost.userInteractionEnabled = NO;

            _dragToolGhostIcon = [[UIImageView alloc] initWithFrame:CGRectMake(14, 14, 28, 28)];
            _dragToolGhostIcon.contentMode = UIViewContentModeScaleAspectFit;
            [_dragToolGhost addSubview:_dragToolGhostIcon];

            _dragToolHintLabel = [[UILabel alloc] initWithFrame:CGRectMake(-44, -26, 144, 20)];
            _dragToolHintLabel.font = [EBLabTheme bodyMediumFontOfSize:11.0];
            _dragToolHintLabel.textAlignment = NSTextAlignmentCenter;
            _dragToolHintLabel.textColor = [EBLabTheme mossAccent];
            [_dragToolGhost addSubview:_dragToolHintLabel];
        }
        _dragToolGhostIcon.image = [UIImage systemImageNamed:outlineIcons[idx] withConfiguration:ghostCfg];
        _dragToolGhostIcon.tintColor = [EBLabTheme inkPrimary];
        _dragToolHintLabel.text = [NSString stringWithFormat:@"拖到瓶身上%@", names[idx]];
        _dragToolGhost.center = CGPointMake(pt.x, pt.y - 28.0);
        _dragToolGhost.transform = CGAffineTransformMakeScale(0.85, 0.85);
        _dragToolGhost.alpha = 0.0;
        [self.view addSubview:_dragToolGhost];
        [UIView animateWithDuration:0.16 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self->_dragToolGhost.alpha = 1.0;
            self->_dragToolGhost.transform = CGAffineTransformIdentity;
        } completion:nil];
    } else if (gr.state == UIGestureRecognizerStateChanged) {
        _dragToolGhost.center = CGPointMake(pt.x, pt.y - 34.0);
        if (insideTarget != _dragTargetEngaged) {
            _dragTargetEngaged = insideTarget;
            [_careSelectHaptic selectionChanged];
            UIImage *nextIcon = [UIImage systemImageNamed:(insideTarget ? activeIcons[idx] : outlineIcons[idx])
                                        withConfiguration:ghostCfg];
            if (@available(iOS 17.0, *)) {
                [_dragToolGhostIcon setSymbolImage:nextIcon withContentTransition:[NSSymbolReplaceContentTransition replaceOffUpTransition]];
            } else {
                _dragToolGhostIcon.image = nextIcon;
            }
            [UIView animateWithDuration:0.16 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
                self->_dragToolGhost.transform = insideTarget ? CGAffineTransformMakeScale(1.16, 1.16) : CGAffineTransformIdentity;
                self->_dragToolGhost.layer.borderColor = (insideTarget ? [EBLabTheme mossAccent] : [EBLabTheme hairlineColor]).CGColor;
                self->_dragToolGhostIcon.tintColor = insideTarget ? [EBLabTheme mossAccent] : [EBLabTheme inkPrimary];
                self->_dragToolHintLabel.text = insideTarget
                    ? [NSString stringWithFormat:@"松手执行「%@」", names[idx]]
                    : [NSString stringWithFormat:@"拖到瓶身上%@", names[idx]];
            } completion:nil];
        }
    } else {
        BOOL shouldRun = (gr.state == UIGestureRecognizerStateEnded && _dragTargetEngaged);
        NSInteger chosenTag = _dragToolTag;
        [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            self->_dragToolGhost.alpha = 0.0;
            self->_dragToolGhost.transform = CGAffineTransformMakeScale(0.75, 0.75);
        } completion:^(BOOL finished) {
            [self->_dragToolGhost removeFromSuperview];
        }];
        _dragTargetEngaged = NO;
        if (shouldRun) {
            [self triggerCareActionWithTag:chosenTag fromDrag:YES];
        }
    }
}

- (void)triggerCareActionWithTag:(NSInteger)tag fromDrag:(BOOL)fromDrag {
    if (_vm.isOnShelf || _vm.isCollapsed) { return; }
    if (tag == 3) {
        EBLabDialogController *sheet = [EBLabDialogController dialogWithTitle:@"投放微生态生物"
                                                                      message:@"选择引入瓶内的群落成员"
                                                               preferredStyle:EBLabDialogStyleSheet];
        __weak typeof(self) weakSelf = self;
        [sheet addAction:[EBLabDialogAction actionWithTitle:@"白跳虫 (+10 只)"
                                                   subtitle:@"抑霉主力 · 清理菌丝"
                                                 symbolName:@"ant"
                                                      style:EBLabDialogActionStyleDefault
                                                    handler:^(EBLabDialogAction *a) {
            [weakSelf triggerFaunaInoculation:0];
        }]];
        [sheet addAction:[EBLabDialogAction actionWithTitle:@"琥珀蜗牛 (+3 只)"
                                                   subtitle:@"植食啃食 · 控制植被"
                                                 symbolName:@"tortoise"
                                                      style:EBLabDialogActionStyleDefault
                                                    handler:^(EBLabDialogAction *a) {
            [weakSelf triggerFaunaInoculation:2];
        }]];
        [sheet addAction:[EBLabDialogAction actionWithTitle:@"天敌拟蝎 (+2 只)"
                                                   subtitle:@"肉食捕食 · 制衡虫口"
                                                 symbolName:@"ladybug"
                                                      style:EBLabDialogActionStyleDefault
                                                    handler:^(EBLabDialogAction *a) {
            [weakSelf triggerFaunaInoculation:3];
        }]];
        [sheet addAction:[EBLabDialogAction actionWithTitle:@"取消" style:EBLabDialogActionStyleCancel handler:nil]];
        [sheet presentFromViewController:self animated:YES];
        return;
    }

    __weak typeof(self) weakSelf = self;
    dispatch_block_t runBlock = ^{
        EBBottleDetailViewController *s = weakSelf;
        if (!s) { return; }
        BOOL ok = NO;
        if (tag == 0) {
            ok = [s->_vm performMistingWithError:nil];
            if (ok) {
                [s->_sceneBuilder triggerMistSprayAnimation];
                [s showCareFeedbackToast:@"已完成微雾补水 · +12 mL"];
            }
        } else if (tag == 1) {
            ok = [s->_vm performPruneDeadPlantsWithError:nil];
            if (ok) {
                [s->_sceneBuilder triggerPruneSparkleAnimation];
                [s showCareFeedbackToast:@"已清理瓶内枯叶与腐败残留"];
            }
        } else if (tag == 2) {
            ok = [s->_vm performVentilationWithError:nil];
            if (ok) {
                [s->_sceneBuilder triggerVentilationBreezeAnimation];
                [s showCareFeedbackToast:@"已开盖换气 · 湿度回落并补充 O₂"];
            }
        }
        if (ok) {
            [s->_careNotifyHaptic notificationOccurred:UINotificationFeedbackTypeSuccess];
        }
    };

    // Preserve Pure Sealed safety confirmation if not yet intervened; once unsealed, execute fluidly.
    if (_vm.isPureSealed) {
        if (tag == 0) {
            [self confirmInterventionTitle:@"微雾补水"
                                   message:@"向表土补充 12 mL 雾化水以缓解干旱，将打破「纯密闭认证」（记录 1 次人工干预）。确认执行？"
                                    action:runBlock];
        } else if (tag == 1) {
            [self confirmInterventionTitle:@"清理腐株枯叶"
                                   message:@"修剪移除瓶内已枯死腐败的植株残留，可有效截断易分解有机质与霉斑扩散，将打破「纯密闭认证」。"
                                    action:runBlock];
        } else {
            [self confirmInterventionTitle:@"开盖换气"
                                   message:@"开盖通风可迅速改善高湿与低氧，但会打破「纯密闭认证」（记录 1 次人工干预）。确认执行？"
                                    action:runBlock];
        }
    } else {
        (void)fromDrag;
        runBlock();
    }
}

- (void)triggerFaunaInoculation:(NSInteger)speciesCode {
    if (_vm.isOnShelf || _vm.isCollapsed) { return; }
    __weak typeof(self) weakSelf = self;
    dispatch_block_t runBlock = ^{
        EBBottleDetailViewController *s = weakSelf;
        if (!s) { return; }
        BOOL ok = NO;
        NSString *toast = nil;
        if (speciesCode == 0) {
            ok = [s->_vm performInoculateSpringtailsWithError:nil];
            toast = @"已投放 10 只白跳虫";
        } else if (speciesCode == 2) {
            ok = [s->_vm performInoculateSnailsWithError:nil];
            toast = @"已投放 3 只琥珀蜗牛";
        } else {
            ok = [s->_vm performInoculatePredatorsWithError:nil];
            toast = @"已投放 2 只热带拟蝎";
        }
        if (ok) {
            [s->_sceneBuilder triggerFaunaDropAnimationForSpecies:speciesCode];
            [s->_careNotifyHaptic notificationOccurred:UINotificationFeedbackTypeSuccess];
            if (toast) { [s showCareFeedbackToast:toast]; }
        }
    };

    if (_vm.isPureSealed) {
        NSString *title = (speciesCode == 0) ? @"补投白跳虫" : ((speciesCode == 2) ? @"投放迷你琥珀蜗牛" : @"投放热带拟蝎");
        NSString *msg = (speciesCode == 0)
            ? @"引入 10 只白跳虫帮助啃食初期霉菌菌丝，将打破「纯密闭认证」。确认执行？"
            : ((speciesCode == 2)
               ? @"引入 3 只植食琥珀蜗牛控草并转化凋落物；若植物偏少需搭配拟蝎制衡。确认执行？"
               : @"引入 2 只微型捕食拟蝎抑制蜗牛与跳虫爆发，建立三级食物网负反馈。确认执行？");
        [self confirmInterventionTitle:title message:msg action:runBlock];
    } else {
        runBlock();
    }
}

- (void)updateDrawerVisibilityForExpanded:(BOOL)expanded {
    _drawerExpanded = expanded;
    [_drawerAnimator stopAnimation:YES];

    _toggleDrawerBtn.accessibilityLabel = expanded ? @"收起详情" : @"展开详情";
    CGAffineTransform chevTransform = expanded ? CGAffineTransformMakeRotation((CGFloat)M_PI) : CGAffineTransformIdentity;

    if (expanded) {
        _expandedContainer.hidden = NO;
        [NSLayoutConstraint activateConstraints:_expandedOnlyConstraints];
        [self rebuildExpandedTabContent];
    } else {
        [NSLayoutConstraint deactivateConstraints:_expandedOnlyConstraints];
    }

    _drawerHeightConstraint.constant = expanded ? MIN(535.0, self.view.bounds.size.height * 0.58) : [self collapsedDrawerHeight];

    [_cameraController setVerticalFramingOffset:(expanded ? -0.110f : 0.0f)
                             distanceMultiplier:(expanded ? 1.18f : 1.0f)
                                       animated:YES];

    BOOL showCareBar = (!expanded && !_vm.isOnShelf && !_vm.isCollapsed);
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    if (reduceMotion) {
        _expandedContainer.alpha = expanded ? 1.0 : 0.0;
        _expandedContainer.hidden = !expanded;
        _careToolbarHost.alpha = showCareBar ? 1.0 : 0.0;
        _careToolbarHost.hidden = !showCareBar;
        _toggleDrawerBtn.imageView.transform = chevTransform;
        [self.view layoutIfNeeded];
        return;
    }

    if (showCareBar) { _careToolbarHost.hidden = NO; }
    _drawerAnimator = [[UIViewPropertyAnimator alloc] initWithDuration:0.28 dampingRatio:1.0 animations:^{
        self->_expandedContainer.alpha = expanded ? 1.0 : 0.0;
        self->_careToolbarHost.alpha = showCareBar ? 1.0 : 0.0;
        self->_toggleDrawerBtn.imageView.transform = chevTransform;
        [self.view layoutIfNeeded];
    }];
    __weak typeof(self) weakSelf = self;
    [_drawerAnimator addCompletion:^(UIViewAnimatingPosition finalPosition) {
        EBBottleDetailViewController *strongSelf = weakSelf;
        if (!strongSelf) { return; }
        if (!strongSelf->_drawerExpanded) {
            strongSelf->_expandedContainer.hidden = YES;
        }
        BOOL visibleCare = (!strongSelf->_drawerExpanded && !strongSelf->_vm.isOnShelf && !strongSelf->_vm.isCollapsed);
        strongSelf->_careToolbarHost.hidden = !visibleCare;
    }];
    [_drawerAnimator startAnimation];
}

- (void)syncDrawerFromViewModel {
    _headlineLabel.text = _vm.record.name ?: @"生态瓶";
    _shelfNoteLabel.text = _vm.shelfProgressText;

    EBBottleSnapshot *snap = _vm.currentSnapshot;
    double days = snap ? (snap.simTimeMinutes / 1440.0) : (_vm.record.lastSimMinutes / 1440.0);
    NSMutableString *metaText = [NSMutableString stringWithFormat:@"· 第 %.1f 天", days];
    if (_vm.generation > 0) {
        [metaText appendFormat:@" · F%ld", (long)_vm.generation];
    }
    [metaText appendString:(_vm.isPureSealed ? @" · 纯密闭" : [NSString stringWithFormat:@" · 已养护 %ld 次", (long)_vm.interventionCount])];
    _dayMetaLabel.text = metaText;

    if (snap) {
        _o2ValLabel.attributedText = [EBLabTheme attributedMetricValue:[NSString stringWithFormat:@"%.1f", snap.airO2Frac * 100.0]
                                                                    unit:@"%"
                                                               valueSize:14.5
                                                                  weight:UIFontWeightMedium
                                                                   color:[EBLabTheme inkPrimary]];
        _rhValLabel.attributedText = [EBLabTheme attributedMetricValue:[NSString stringWithFormat:@"%.0f", snap.airRH * 100.0]
                                                                    unit:@"%"
                                                               valueSize:14.5
                                                                  weight:UIFontWeightMedium
                                                                   color:[EBLabTheme inkPrimary]];
        _tempValLabel.attributedText = [EBLabTheme attributedMetricValue:[NSString stringWithFormat:@"%.1f", snap.airTempC]
                                                                      unit:@"°C"
                                                                 valueSize:14.5
                                                                    weight:UIFontWeightMedium
                                                                     color:[EBLabTheme inkPrimary]];
        double mold = snap.meanMoldCoverage;
        UIColor *moldColor = (mold > 0.20)
            ? [EBLabTheme rustDanger]
            : ((mold > 0.05) ? [EBLabTheme amberWarn] : [EBLabTheme inkPrimary]);
        _moldValLabel.attributedText = [EBLabTheme attributedMetricValue:[NSString stringWithFormat:@"%.0f", mold * 100.0]
                                                                      unit:@"%"
                                                                 valueSize:14.5
                                                                    weight:UIFontWeightMedium
                                                                     color:moldColor];

        _co2ValLabel.attributedText = [EBLabTheme attributedMetricValue:[NSString stringWithFormat:@"%.0f", snap.airCO2ppm]
                                                                     unit:@"ppm"
                                                                valueSize:14.5
                                                                   weight:UIFontWeightMedium
                                                                    color:[EBLabTheme inkPrimary]];
        _wfpsValLabel.attributedText = [EBLabTheme attributedMetricValue:[NSString stringWithFormat:@"%.0f", snap.meanSoilWFPS * 100.0]
                                                                      unit:@"%"
                                                                 valueSize:14.5
                                                                    weight:UIFontWeightMedium
                                                                     color:[EBLabTheme inkPrimary]];
        _springtailValLabel.attributedText = [EBLabTheme attributedMetricValue:[NSString stringWithFormat:@"%ld", (long)snap.springtailCount]
                                                                            unit:@"只"
                                                                       valueSize:14.5
                                                                          weight:UIFontWeightMedium
                                                                           color:[EBLabTheme inkPrimary]];
        UIColor *critColor = (snap.criticalIndex >= 0.35)
            ? [EBLabTheme rustDanger]
            : ((snap.criticalIndex >= 0.22) ? [EBLabTheme amberWarn] : [EBLabTheme inkPrimary]);
        _criticalValLabel.attributedText = [EBLabTheme attributedMetricValue:[NSString stringWithFormat:@"%.2f", snap.criticalIndex]
                                                                          unit:nil
                                                                     valueSize:14.5
                                                                        weight:UIFontWeightMedium
                                                                         color:critColor];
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
        _warningLabel.attributedText = [EBLabTheme attributedBodyText:_vm.criticalSlowingBannerText
                                                             fontSize:12.0
                                                                color:[EBLabTheme inkPrimary]
                                                          lineSpacing:3.0];
    } else {
        _warningPill.hidden = YES;
    }

    UIColor *stampColor = [EBLabTheme mossAccent];
    if (_vm.currentSnapshot.status == EBBottleStatusWarning) { stampColor = [EBLabTheme amberWarn]; }
    else if (_vm.currentSnapshot.status >= EBBottleStatusEndangered) { stampColor = [EBLabTheme rustDanger]; }
    _statusDotView.backgroundColor = stampColor;
    _statusLabel.textColor = stampColor;
    _statusLabel.text = _vm.statusTitle;

    BOOL shelfMode = _vm.isOnShelf;
    EBLightPosition curLightPos = _vm.record.config ? (EBLightPosition)_vm.record.config.lightPos : EBLightWindowIndirect;
    double curLightUmol = _vm.record.config ? _vm.record.config.lightIntensityUmol : 120.0;
    if (!_hasAppliedEnvLighting ||
        _lastAppliedShelfMode != shelfMode ||
        (!shelfMode && (_lastAppliedLightPos != curLightPos || fabs(_lastAppliedLightUmol - curLightUmol) > 0.5))) {
        _hasAppliedEnvLighting = YES;
        _lastAppliedShelfMode = shelfMode;
        _lastAppliedLightPos = curLightPos;
        _lastAppliedLightUmol = curLightUmol;
        [_sceneBuilder setEnvironmentStyle:(shelfMode ? EBSceneEnvironmentShelf : EBSceneEnvironmentDesk)];
        if (!shelfMode && _vm.record.config) {
            [_sceneBuilder setLightingForZonePosition:curLightPos intensityUmol:curLightUmol];
        }
    }
    // High-speed simulation (120x / 1000x) uses steady zone daylight to prevent rapid diurnal strobing
    _sceneBuilder.preserveZoneLighting = (!shelfMode && _vm.currentSpeed >= 100.0);
    _deskSpeedContainer.hidden = shelfMode;
    _shelfSpecimenBar.hidden = !shelfMode;
    BOOL showCareBar = (!shelfMode && !_vm.isCollapsed && !_drawerExpanded);
    _careToolbarHost.hidden = !showCareBar;
    _careToolbarHost.alpha = showCareBar ? 1.0 : 0.0;
    if (!_drawerExpanded && _drawerHeightConstraint) {
        _drawerHeightConstraint.constant = [self collapsedDrawerHeight];
    }

    if (shelfMode) {
        NSInteger eligibleCount = 0;
        for (EBPlantRowItem *r in _vm.plantRows) {
            if (r.eligibleForHarvest) { eligibleCount++; }
        }
        _shelfSpecimenMetaLabel.text = _vm.isCollapsed
            ? @"生态已终止，仅保留标本档案观察"
            : [NSString stringWithFormat:@"可采 %ld 株 · %@", (long)eligibleCount, _vm.cuttingInventorySummary];
        _harvestCuttingBtn.enabled = !_vm.isCollapsed;
        _harvestCuttingBtn.alpha = _vm.isCollapsed ? 0.45 : 1.0;
    } else {
        double spd = _vm.currentSpeed;
        NSInteger spdIdx = (spd <= 0.01) ? 0 : ((spd <= 2.0) ? 1 : ((spd <= 48.0) ? 2 : ((spd <= 300.0) ? 3 : 4)));
        if (_speedSeg.selectedSegmentIndex != spdIdx) {
            _speedSeg.selectedSegmentIndex = spdIdx;
        }
        NSArray<NSString *> *speedLegends = @[
            @"已暂停",
            @"1× 实时",
            @"24× · 1小时≈1天",
            @"120× · 1分≈2小时",
            @"1000× · 极速演化",
        ];
        _speedHintLabel.text = speedLegends[spdIdx];
    }

    if (_vm.isCollapsed) {
        _autopsyBtn.hidden = NO;
        _autopsyBtn.enabled = YES;
        _autopsyBtn.backgroundColor = [[EBLabTheme rustDanger] colorWithAlphaComponent:0.16];
        [_autopsyBtn setTitleColor:[EBLabTheme rustDanger] forState:UIControlStateNormal];
        _autopsyBtn.layer.borderWidth = 1.0;
        _autopsyBtn.layer.borderColor = [EBLabTheme rustDanger].CGColor;
    } else {
        _autopsyBtn.hidden = YES;
        _autopsyBtn.enabled = NO;
    }

    if (shelfMode) {
        _shelfBtn.hidden = YES;
        _shelfBtn.enabled = NO;
    } else {
        _shelfBtn.hidden = NO;
        _shelfBtn.enabled = _vm.canMoveToShelf;
        _shelfBtn.alpha = _vm.canMoveToShelf ? 1.0 : 0.45;
    }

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
        detailCard.backgroundColor = [[EBLabTheme surfaceSunken] colorWithAlphaComponent:0.88];
        detailCard.layer.cornerRadius = [EBLabTheme radiusMedium];
        detailCard.layer.cornerCurve = kCACornerCurveContinuous;
        detailCard.layer.borderWidth = 0.0;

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
            card.backgroundColor = [[EBLabTheme surfaceSunken] colorWithAlphaComponent:0.88];
            card.layer.cornerRadius = [EBLabTheme radiusMedium];
            card.layer.cornerCurve = kCACornerCurveContinuous;
            card.layer.borderWidth = 0.0;

            UILabel *nameLbl = [[UILabel alloc] init];
            nameLbl.font = [EBLabTheme bodyMediumFontOfSize:13.5];
            nameLbl.textColor = row.alive ? [EBLabTheme inkPrimary] : [EBLabTheme rustDanger];
            nameLbl.text = row.name;

            UILabel *detailLbl = [[UILabel alloc] init];
            detailLbl.font = [EBLabTheme monoMetricFontOfSize:11.5 weight:UIFontWeightMedium];
            detailLbl.textColor = [EBLabTheme inkMuted];
            detailLbl.textAlignment = NSTextAlignmentRight;
            detailLbl.text = _vm.isOnShelf
                ? [NSString stringWithFormat:@"%@ · %@", row.statusDetail, (row.eligibleForHarvest ? @"可采" : @"生长期")]
                : row.statusDetail;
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
    [_careSelectHaptic selectionChanged];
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

- (void)confirmInterventionTitle:(NSString *)title message:(NSString *)msg action:(dispatch_block_t)block {
    EBLabDialogController *dlg = [EBLabDialogController dialogWithTitle:title
                                                                message:msg
                                                                   tone:EBLabDialogToneNeutral
                                                             symbolName:@"leaf.arrow.triangle.circlepath"
                                                         preferredStyle:EBLabDialogStyleAlert];
    [dlg addAction:[EBLabDialogAction actionWithTitle:@"取消" style:EBLabDialogActionStyleCancel handler:nil]];
    [dlg addAction:[EBLabDialogAction actionWithTitle:@"确认执行" style:EBLabDialogActionStylePrimary handler:^(EBLabDialogAction *a) {
        if (block) { block(); }
    }]];
    [dlg presentFromViewController:self animated:YES];
}

- (void)presentRelocateLightSheet {
    EBLabDialogController *sheet = [EBLabDialogController dialogWithTitle:@"移位调光"
                                                                  message:@"仅调整书桌放置位与光照，保持纯密闭"
                                                           preferredStyle:EBLabDialogStyleSheet];
    NSArray *zones = @[
        @{@"t": @"窗边散射区", @"s": @"120 μmol · 均衡柔和", @"ic": @"sun.haze", @"slot": @0, @"pos": @(EBLightWindowIndirect), @"umol": @120.0},
        @{@"t": @"桌面植物灯", @"s": @"150 μmol · 稳定补光", @"ic": @"lamp.desk", @"slot": @1, @"pos": @(EBLightGrowLamp), @"umol": @150.0},
        @{@"t": @"南向窗台直晒", @"s": @"320 μmol · 强光高温", @"ic": @"sun.max", @"slot": @2, @"pos": @(EBLightWindowDirect), @"umol": @320.0},
        @{@"t": @"背光角落", @"s": @"45 μmol · 阴凉弱光", @"ic": @"cloud", @"slot": @4, @"pos": @(EBLightShaded), @"umol": @45.0},
    ];
    for (NSDictionary *z in zones) {
        [sheet addAction:[EBLabDialogAction actionWithTitle:z[@"t"]
                                                   subtitle:z[@"s"]
                                                 symbolName:z[@"ic"]
                                                      style:EBLabDialogActionStyleDefault
                                                    handler:^(EBLabDialogAction *a) {
            EBLightPosition pos = (EBLightPosition)[z[@"pos"] integerValue];
            double umol = [z[@"umol"] doubleValue];
            if ([self->_vm relocateLightingToSlot:[z[@"slot"] integerValue] lightPos:pos intensityUmol:umol error:nil]) {
                self->_hasAppliedEnvLighting = NO;
                [self->_sceneBuilder setLightingForZonePosition:pos intensityUmol:umol];
            }
        }]];
    }
    [sheet addAction:[EBLabDialogAction actionWithTitle:@"取消" style:EBLabDialogActionStyleCancel handler:nil]];
    [sheet presentFromViewController:self animated:YES];
}

- (void)confirmDeleteBottle {
    EBLabDialogController *dlg = [EBLabDialogController dialogWithTitle:@"删除生态瓶？"
                                                                message:@"将永久移除该生态瓶及全部历史日志，无法恢复。"
                                                                   tone:EBLabDialogToneDanger
                                                             symbolName:@"trash"
                                                         preferredStyle:EBLabDialogStyleAlert];
    [dlg addAction:[EBLabDialogAction actionWithTitle:@"取消" style:EBLabDialogActionStyleCancel handler:nil]];
    [dlg addAction:[EBLabDialogAction actionWithTitle:@"永久删除" style:EBLabDialogActionStyleDestructive handler:^(EBLabDialogAction *a) {
        if ([self->_vm deleteBottleWithError:nil]) {
            [self.navigationController popViewControllerAnimated:YES];
        }
    }]];
    [dlg presentFromViewController:self animated:YES];
}

- (void)presentRecipeCodeAlert {
    EBBottleRecord *rec = _vm.record;
    if (!rec) { return; }
    NSString *code = [EBRecipeCodeService encodeConfig:rec.config seed:rec.seed error:nil] ?: @"";
    UIImage *qr = [EBRecipeCodeService qrCodeImageForRecipeCode:code size:176.0];

    EBLabDialogController *dlg = [EBLabDialogController dialogWithTitle:@"生态瓶配方码"
                                                                message:@"扫描或复制下方短码即可复现相同初始瓶"
                                                                   tone:EBLabDialogToneNeutral
                                                             symbolName:@"qrcode"
                                                         preferredStyle:EBLabDialogStyleAlert];
    UIStackView *qrContent = [[UIStackView alloc] init];
    qrContent.axis = UILayoutConstraintAxisVertical;
    qrContent.alignment = UIStackViewAlignmentCenter;
    qrContent.spacing = 10.0;

    if (qr) {
        UIView *qrFrame = [[UIView alloc] init];
        qrFrame.backgroundColor = [UIColor whiteColor];
        qrFrame.layer.cornerRadius = 14.0;
        qrFrame.layer.cornerCurve = kCACornerCurveContinuous;
        qrFrame.layer.borderWidth = 0.5;
        qrFrame.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
        UIImageView *iv = [[UIImageView alloc] initWithImage:qr];
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.translatesAutoresizingMaskIntoConstraints = NO;
        [qrFrame addSubview:iv];
        [NSLayoutConstraint activateConstraints:@[
            [iv.topAnchor constraintEqualToAnchor:qrFrame.topAnchor constant:10],
            [iv.bottomAnchor constraintEqualToAnchor:qrFrame.bottomAnchor constant:-10],
            [iv.leadingAnchor constraintEqualToAnchor:qrFrame.leadingAnchor constant:10],
            [iv.trailingAnchor constraintEqualToAnchor:qrFrame.trailingAnchor constant:-10],
            [iv.widthAnchor constraintEqualToConstant:168.0],
            [iv.heightAnchor constraintEqualToConstant:168.0],
        ]];
        [qrContent addArrangedSubview:qrFrame];
    }

    UIView *codeChip = [[UIView alloc] init];
    codeChip.backgroundColor = [EBLabTheme surfaceSunken];
    codeChip.layer.cornerRadius = 10.0;
    codeChip.layer.cornerCurve = kCACornerCurveContinuous;
    UILabel *codeLbl = [[UILabel alloc] init];
    codeLbl.font = [EBLabTheme monoMetricFontOfSize:11.5 weight:UIFontWeightMedium];
    codeLbl.textColor = [EBLabTheme inkPrimary];
    codeLbl.textAlignment = NSTextAlignmentCenter;
    codeLbl.numberOfLines = 2;
    codeLbl.lineBreakMode = NSLineBreakByCharWrapping;
    codeLbl.text = code;
    codeLbl.translatesAutoresizingMaskIntoConstraints = NO;
    [codeChip addSubview:codeLbl];
    [NSLayoutConstraint activateConstraints:@[
        [codeLbl.topAnchor constraintEqualToAnchor:codeChip.topAnchor constant:8],
        [codeLbl.bottomAnchor constraintEqualToAnchor:codeChip.bottomAnchor constant:-8],
        [codeLbl.leadingAnchor constraintEqualToAnchor:codeChip.leadingAnchor constant:10],
        [codeLbl.trailingAnchor constraintEqualToAnchor:codeChip.trailingAnchor constant:-10],
    ]];
    [qrContent addArrangedSubview:codeChip];
    [codeChip.widthAnchor constraintEqualToAnchor:qrContent.widthAnchor].active = YES;

    dlg.customContentView = qrContent;
    dlg.dismissesOnBackdropTap = YES;
    [dlg addAction:[EBLabDialogAction actionWithTitle:@"关闭" style:EBLabDialogActionStyleCancel handler:nil]];
    [dlg addAction:[EBLabDialogAction actionWithTitle:@"复制配方码" style:EBLabDialogActionStylePrimary handler:^(EBLabDialogAction *a) {
        [UIPasteboard generalPasteboard].string = code;
    }]];
    [dlg presentFromViewController:self animated:YES];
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

    EBLabDialogController *prog = [EBLabDialogController loadingDialogWithTitle:@"正在导出延时摄影"
                                                                        message:@"离屏合成 1080p MP4 视频中…"];
    [prog presentFromViewController:self animated:YES];

    [EBTimelapseExporter exportTimelapseWithConfig:rec.config
                                         snapshots:snaps
                                        bottleName:rec.name
                                        renderSize:CGSizeMake(1080, 1920)
                                               fps:15
                                          progress:nil
                                        completion:^(NSURL *outputURL, NSError *error) {
        [prog dismissDialogAnimated:YES completion:^{
            if (outputURL) {
                UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[outputURL] applicationActivities:nil];
                [EBLabTheme configurePopoverForController:share sourceView:self.view barButtonItem:nil];
                [self presentViewController:share animated:YES completion:nil];
            } else {
                EBLabDialogController *errDlg = [EBLabDialogController dialogWithTitle:@"导出失败"
                                                                               message:error.localizedDescription ?: @"未知错误"
                                                                                  tone:EBLabDialogToneWarning
                                                                            symbolName:nil
                                                                        preferredStyle:EBLabDialogStyleAlert];
                [errDlg addAction:[EBLabDialogAction actionWithTitle:@"知道了" style:EBLabDialogActionStylePrimary handler:nil]];
                [errDlg presentFromViewController:self animated:YES];
            }
        }];
    }];
}

- (void)presentAchievementsAlert {
    NSArray<EBAchievementInfo *> *items = [_vm.achievementService allAchievements];
    NSInteger unlockedCnt = 0;
    for (EBAchievementInfo *a in items) { if (a.unlocked) { unlockedCnt++; } }

    EBLabDialogController *dlg = [EBLabDialogController dialogWithTitle:@"实验室成就"
                                                                message:[NSString stringWithFormat:@"已达成 %ld / %lu 项博物徽章", (long)unlockedCnt, (unsigned long)items.count]
                                                                   tone:EBLabDialogToneSuccess
                                                             symbolName:@"medal"
                                                         preferredStyle:EBLabDialogStyleAlert];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.showsVerticalScrollIndicator = YES;
    UIStackView *list = [[UIStackView alloc] init];
    list.axis = UILayoutConstraintAxisVertical;
    list.spacing = 8.0;
    list.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:list];

    UIImageSymbolConfiguration *icCfg = [UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightSemibold];
    for (EBAchievementInfo *a in items) {
        UIView *card = [[UIView alloc] init];
        card.backgroundColor = a.unlocked ? [[EBLabTheme mossAccent] colorWithAlphaComponent:0.08] : [EBLabTheme surfaceSunken];
        card.layer.cornerRadius = [EBLabTheme radiusMedium];
        card.layer.cornerCurve = kCACornerCurveContinuous;
        card.layer.borderWidth = 0.5;
        card.layer.borderColor = (a.unlocked ? [[EBLabTheme mossAccent] colorWithAlphaComponent:0.30] : [EBLabTheme hairlineColor]).CGColor;

        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:(a.unlocked ? @"checkmark.circle.fill" : @"circle")
                                                                       withConfiguration:icCfg]];
        icon.tintColor = a.unlocked ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted];
        [icon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        UILabel *t = [[UILabel alloc] init];
        t.font = [EBLabTheme bodyMediumFontOfSize:13.0];
        t.textColor = a.unlocked ? [EBLabTheme inkPrimary] : [EBLabTheme inkSecondary];
        t.text = a.title;

        UILabel *s = [[UILabel alloc] init];
        s.font = [EBLabTheme bodyFontOfSize:11.5];
        s.textColor = [EBLabTheme inkMuted];
        s.numberOfLines = 0;
        s.text = a.subtitle;

        UIStackView *txt = [[UIStackView alloc] initWithArrangedSubviews:@[t, s]];
        txt.axis = UILayoutConstraintAxisVertical;
        txt.spacing = 2.0;

        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, txt]];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentTop;
        row.spacing = 8.0;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:row];
        [NSLayoutConstraint activateConstraints:@[
            [row.topAnchor constraintEqualToAnchor:card.topAnchor constant:9],
            [row.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-9],
            [row.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
            [row.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10],
        ]];
        [list addArrangedSubview:card];
    }

    [NSLayoutConstraint activateConstraints:@[
        [list.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [list.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [list.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [list.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [list.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [scroll.heightAnchor constraintLessThanOrEqualToConstant:280.0],
    ]];
    NSLayoutConstraint *fitH = [scroll.heightAnchor constraintEqualToAnchor:list.heightAnchor];
    fitH.priority = UILayoutPriorityDefaultHigh;
    fitH.active = YES;

    dlg.customContentView = scroll;
    dlg.dismissesOnBackdropTap = YES;
    [dlg addAction:[EBLabDialogAction actionWithTitle:@"关闭" style:EBLabDialogActionStylePrimary handler:nil]];
    [dlg presentFromViewController:self animated:YES];
}

- (void)onTapToggleDrawer { [self updateDrawerVisibilityForExpanded:!_drawerExpanded]; }
- (void)onSwipeDrawerUp { [self updateDrawerVisibilityForExpanded:YES]; }
- (void)onSwipeDrawerDown { [self updateDrawerVisibilityForExpanded:NO]; }
- (void)onTabChanged:(UISegmentedControl *)sender { [self syncDrawerFromViewModel]; }

- (void)onSpeedSegChanged:(UISegmentedControl *)sender {
    double speeds[] = {0.0, 1.0, 24.0, 120.0, 1000.0};
    [_vm setSpeedMultiplier:speeds[MIN(4, MAX(0, sender.selectedSegmentIndex))]];
}

- (void)onTapJournal { [_coordinator openJournalForBottleID:_vm.bottleID]; }
- (void)onTapAutopsy {
    if (!_vm.isCollapsed) { return; }
    [_coordinator openAutopsyForBottleID:_vm.bottleID snapshot:_vm.currentSnapshot];
}

- (void)onTapHarvestCutting {
    if (_vm.isCollapsed) { return; }
    EBCuttingHarvestSheetViewController *vc = [[EBCuttingHarvestSheetViewController alloc] initWithViewModel:_vm];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    if (sheet) {
        sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
        sheet.prefersGrabberVisible = YES;
        sheet.preferredCornerRadius = 22.0;
    }
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)onTapMoveToShelf {
    NSError *err = nil;
    if ([_vm moveToShelfWithError:&err]) {
        [EBLabTheme animateStampInView:_statusLabel];
        EBLabDialogController *dlg = [EBLabDialogController dialogWithTitle:@"已移上标本架"
                                                                    message:@"该瓶转为 1:1 实时演化，可在标本架随时采穗繁育。"
                                                                       tone:EBLabDialogToneSuccess
                                                                 symbolName:@"archivebox"
                                                             preferredStyle:EBLabDialogStyleAlert];
        [dlg addAction:[EBLabDialogAction actionWithTitle:@"留在此处" style:EBLabDialogActionStyleCancel handler:nil]];
        [dlg addAction:[EBLabDialogAction actionWithTitle:@"前往标本架" style:EBLabDialogActionStylePrimary handler:^(EBLabDialogAction *a) {
            [self->_coordinator openShelf];
        }]];
        [dlg presentFromViewController:self animated:YES];
    }
}

#pragma mark - SCNSceneRendererDelegate & EBBottleCameraDelegate

- (void)renderer:(id<SCNSceneRenderer>)renderer updateAtTime:(NSTimeInterval)time {
    CFTimeInterval now = CACurrentMediaTime();
    NSTimeInterval dt = (_lastFrameTime > 0.0) ? MIN(0.05, now - _lastFrameTime) : 0.016;
    _lastFrameTime = now;
    [_cameraController updateParallax];

    EBBottleSnapshot *prev = nil;
    EBBottleSnapshot *curr = nil;
    CFTimeInterval snapWallTime = 0.0;
    EBLightPosition lp = EBLightWindowIndirect;
    [_vm readRenderStatePrevious:&prev current:&curr wallTime:&snapWallTime lightPos:&lp];
    if (!curr) { return; }
    double alpha = MIN(1.0, MAX(0.0, (now - snapWallTime) / 0.12));
    EBVisualState *vs = [_visualMapper visualStateFromPrevious:prev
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

    [SCNTransaction begin];
    [SCNTransaction setDisableActions:YES];
    [_sceneBuilder applyVisualState:vs moldTexture:_cachedMoldImage deltaTime:dt];
    [_sceneBuilder updateForCameraWorldPosition:_cameraController.cameraWorldPosition];
    [SCNTransaction commit];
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
