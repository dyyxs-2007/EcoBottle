#import "EBDeskViewController.h"
#import "EBLabTheme.h"
#import "EBBottleSceneBuilder.h"
#import "EBBottleCameraController.h"
#import "EBVisualMapper.h"
#import <SceneKit/SceneKit.h>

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

    // Persistent dock subviews (never destroyed on sim ticks so button touches never cancel)
    UIStackView *_filledDockStack;
    UILabel *_bottleNameLabel;
    UILabel *_dayLabel;
    UIView *_statusPill;
    UILabel *_o2ValueLabel;
    UILabel *_rhValueLabel;
    UILabel *_tempValueLabel;
    UIButton *_enterBtn;
    UIButton *_newBtn;

    UIStackView *_emptyDockStack;
    UILabel *_emptyTitleLabel;
    UILabel *_emptySubLabel;
    UIButton *_emptyCreateBtn;

    NSInteger _focusedSlot;
    NSString *_lastBuiltBottleID;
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
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"生态实验桌";
    self.view.backgroundColor = [EBLabTheme paperColor];
    [EBLabTheme configureTransparentNavigationBarAppearance:self.navigationController.navigationBar];

    UIImageSymbolConfiguration *navCfg = [UIImageSymbolConfiguration configurationWithPointSize:16.5 weight:UIImageSymbolWeightMedium];
    _shelfItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"archivebox" withConfiguration:navCfg]
                                                  style:UIBarButtonItemStylePlain
                                                 target:self
                                                 action:@selector(onTapShelf)];
    _shelfItem.accessibilityLabel = @"标本架";
    UIBarButtonItem *codexItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"book.closed" withConfiguration:navCfg]
                                                                  style:UIBarButtonItemStylePlain
                                                                 target:self
                                                                 action:@selector(onTapCodex)];
    codexItem.accessibilityLabel = @"物种图鉴";
    self.navigationItem.rightBarButtonItems = @[_shelfItem, codexItem];

    [self setupFullBleedScene];
    [self setupFloatingStudioUI];

    __weak typeof(self) weakSelf = self;
    _vm.onUpdate = ^{ [weakSelf syncUIThrottled]; };
    [self rebuildSlotSceneAndUI];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _isVisible = YES;
    [EBLabTheme configureTransparentNavigationBarAppearance:self.navigationController.navigationBar];
    _scnView.playing = YES;
    [_vm reload];
    [self syncSceneToFocusedSlotForce:YES];
    [self updateDockContent];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _isVisible = NO;
    _scnView.playing = NO;
}

- (void)setupFullBleedScene {
    EBBottleConfig *initial = [EBBottleConfig presetNamed:@"A"];
    _sceneBuilder = [[EBBottleSceneBuilder alloc] initWithConfig:initial];
    _cameraController = [[EBBottleCameraController alloc] initWithScene:_sceneBuilder.scene
                                                                targetY:_sceneBuilder.bottleHeightM * 0.38f
                                                 enableMotionAndHaptics:NO];
    [_cameraController setDefaultDistance:0.78f];
    _cameraController.delegate = self;

    _scnView = [[SCNView alloc] initWithFrame:self.view.bounds];
    _scnView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scnView.antialiasingMode = SCNAntialiasingModeMultisampling4X;
    _scnView.preferredFramesPerSecond = 30;
    _scnView.scene = _sceneBuilder.scene;
    _scnView.pointOfView = _cameraController.cameraNode;
    _scnView.playing = YES;
    [self.view addSubview:_scnView];
    [_cameraController attachToView:_scnView];
}

- (void)setupFloatingStudioUI {
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;

    // Top frosted zone switcher pill with inline 5 micro-dots
    _zoneShadowHost = [[UIView alloc] init];
    _zoneShadowHost.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    _zoneShadowHost.layer.shadowOpacity = 0.06f;
    _zoneShadowHost.layer.shadowRadius = 12.0;
    _zoneShadowHost.layer.shadowOffset = CGSizeMake(0, 4);
    _zoneShadowHost.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_zoneShadowHost];

    _zonePill = [EBLabTheme frostedSheetViewWithCornerRadius:22.0];
    _zonePill.translatesAutoresizingMaskIntoConstraints = NO;
    [_zoneShadowHost addSubview:_zonePill];

    UIImageSymbolConfiguration *chevCfg = [UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightSemibold];
    UIButton *prevSlotBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [prevSlotBtn setImage:[UIImage systemImageNamed:@"chevron.left" withConfiguration:chevCfg] forState:UIControlStateNormal];
    prevSlotBtn.tintColor = [EBLabTheme inkSecondary];
    prevSlotBtn.accessibilityLabel = @"上一实验桌位";
    [prevSlotBtn addTarget:self action:@selector(onTapPrevSlot) forControlEvents:UIControlEventTouchUpInside];
    [EBLabTheme attachPressFeedbackToButton:prevSlotBtn];
    [prevSlotBtn.widthAnchor constraintEqualToConstant:44.0].active = YES;
    [prevSlotBtn.heightAnchor constraintEqualToConstant:44.0].active = YES;

    UIButton *nextSlotBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [nextSlotBtn setImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chevCfg] forState:UIControlStateNormal];
    nextSlotBtn.tintColor = [EBLabTheme inkSecondary];
    nextSlotBtn.accessibilityLabel = @"下一实验桌位";
    [nextSlotBtn addTarget:self action:@selector(onTapNextSlot) forControlEvents:UIControlEventTouchUpInside];
    [EBLabTheme attachPressFeedbackToButton:nextSlotBtn];
    [nextSlotBtn.widthAnchor constraintEqualToConstant:44.0].active = YES;
    [nextSlotBtn.heightAnchor constraintEqualToConstant:44.0].active = YES;

    _zoneTitleLabel = [[UILabel alloc] init];
    _zoneTitleLabel.font = [EBLabTheme serifTitleFontOfSize:14.5];
    _zoneTitleLabel.textColor = [EBLabTheme inkPrimary];
    [_zoneTitleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];

    _zoneMetaLabel = [[UILabel alloc] init];
    _zoneMetaLabel.font = [EBLabTheme monoMetricFontOfSize:11.5 weight:UIFontWeightMedium];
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
    dotsStack.spacing = 5.0;
    dotsStack.alignment = UIStackViewAlignmentCenter;
    for (NSInteger i = 0; i < 5; ++i) {
        UIView *dot = [[UIView alloc] init];
        dot.layer.cornerRadius = 2.0;
        dot.translatesAutoresizingMaskIntoConstraints = NO;
        NSLayoutConstraint *w = [dot.widthAnchor constraintEqualToConstant:(i == 0 ? 16.0 : 4.0)];
        w.active = YES;
        [dot.heightAnchor constraintEqualToConstant:4.0].active = YES;
        [_slotDotViews addObject:dot];
        [_slotDotWidthConstraints addObject:w];
        [dotsStack addArrangedSubview:dot];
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

    // Offline catch-up compact 1-line frosted pill
    _bannerView = [EBLabTheme frostedSheetViewWithCornerRadius:15.0];
    _bannerView.contentView.backgroundColor = [UIColor colorWithRed:0.984 green:0.961 blue:0.910 alpha:0.92];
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

    // Floating frosted bottom specimen dock (24pt outer + 16pt inset -> 12pt inner button)
    _dockShadowHost = [[UIView alloc] init];
    _dockShadowHost.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    _dockShadowHost.layer.shadowOpacity = 0.08f;
    _dockShadowHost.layer.shadowRadius = 18.0;
    _dockShadowHost.layer.shadowOffset = CGSizeMake(0, 8);
    _dockShadowHost.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_dockShadowHost];

    _dockSheet = [EBLabTheme frostedSheetViewWithCornerRadius:24.0];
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
    [_bottleNameLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _statusPill = [EBLabTheme statusPillView];
    [_statusPill setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_statusPill setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIView *titleSpacer = [[UIView alloc] init];
    [titleSpacer setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];
    [titleSpacer setContentCompressionResistancePriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *titleRow = [[UIStackView alloc] initWithArrangedSubviews:@[_bottleNameLabel, titleSpacer, _statusPill]];
    titleRow.axis = UILayoutConstraintAxisHorizontal;
    titleRow.spacing = 8.0;
    titleRow.alignment = UIStackViewAlignmentCenter;

    _dayLabel = [[UILabel alloc] init];
    _dayLabel.font = [EBLabTheme monoMetricFontOfSize:12.5 weight:UIFontWeightMedium];
    _dayLabel.textColor = [EBLabTheme inkMuted];

    UIStackView *headerStack = [[UIStackView alloc] initWithArrangedSubviews:@[titleRow, _dayLabel]];
    headerStack.axis = UILayoutConstraintAxisVertical;
    headerStack.spacing = 3.0;

    UIView *rule = [[UIView alloc] init];
    rule.backgroundColor = [EBLabTheme hairlineColor];
    [rule.heightAnchor constraintEqualToConstant:0.5].active = YES;

    UIView *o2Col = [self vitalColumnWithTitle:@"氧气 O2" outValueLabel:&_o2ValueLabel];
    UIView *rhCol = [self vitalColumnWithTitle:@"空气湿度" outValueLabel:&_rhValueLabel];
    UIView *tempCol = [self vitalColumnWithTitle:@"瓶内室温" outValueLabel:&_tempValueLabel];
    UIView *vDiv1 = [self verticalHairlineDivider];
    UIView *vDiv2 = [self verticalHairlineDivider];
    UIStackView *vitals = [[UIStackView alloc] initWithArrangedSubviews:@[o2Col, vDiv1, rhCol, vDiv2, tempCol]];
    vitals.axis = UILayoutConstraintAxisHorizontal;
    vitals.alignment = UIStackViewAlignmentCenter;
    [rhCol.widthAnchor constraintEqualToAnchor:o2Col.widthAnchor].active = YES;
    [tempCol.widthAnchor constraintEqualToAnchor:o2Col.widthAnchor].active = YES;

    _enterBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [_enterBtn setTitle:@"进入观察" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:_enterBtn primary:YES];
    [_enterBtn addTarget:self action:@selector(onTapEnterDetail) forControlEvents:UIControlEventTouchUpInside];

    _newBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *plusCfg = [UIImageSymbolConfiguration configurationWithPointSize:17.0 weight:UIImageSymbolWeightMedium];
    [_newBtn setImage:[UIImage systemImageNamed:@"plus" withConfiguration:plusCfg] forState:UIControlStateNormal];
    _newBtn.accessibilityLabel = @"在空位新建生态瓶";
    [EBLabTheme styleInkButton:_newBtn primary:NO];
    _newBtn.contentEdgeInsets = UIEdgeInsetsZero;
    [_newBtn addTarget:self action:@selector(onTapCreatePrimary) forControlEvents:UIControlEventTouchUpInside];
    [_newBtn.widthAnchor constraintEqualToConstant:48.0].active = YES;
    [_newBtn.heightAnchor constraintEqualToConstant:48.0].active = YES;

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

    [NSLayoutConstraint activateConstraints:@[
        [_zoneShadowHost.topAnchor constraintEqualToAnchor:safe.topAnchor constant:6],
        [_zoneShadowHost.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_zoneShadowHost.widthAnchor constraintGreaterThanOrEqualToConstant:256.0],
        [_zoneShadowHost.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-32.0],

        [_zonePill.topAnchor constraintEqualToAnchor:_zoneShadowHost.topAnchor],
        [_zonePill.bottomAnchor constraintEqualToAnchor:_zoneShadowHost.bottomAnchor],
        [_zonePill.leadingAnchor constraintEqualToAnchor:_zoneShadowHost.leadingAnchor],
        [_zonePill.trailingAnchor constraintEqualToAnchor:_zoneShadowHost.trailingAnchor],

        [zoneRow.topAnchor constraintEqualToAnchor:_zonePill.contentView.topAnchor constant:2],
        [zoneRow.bottomAnchor constraintEqualToAnchor:_zonePill.contentView.bottomAnchor constant:-2],
        [zoneRow.leadingAnchor constraintEqualToAnchor:_zonePill.contentView.leadingAnchor constant:4],
        [zoneRow.trailingAnchor constraintEqualToAnchor:_zonePill.contentView.trailingAnchor constant:-4],

        [_bannerView.topAnchor constraintEqualToAnchor:_zoneShadowHost.bottomAnchor constant:8],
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

- (UIView *)verticalHairlineDivider {
    UIView *div = [[UIView alloc] init];
    div.backgroundColor = [EBLabTheme hairlineColor];
    div.translatesAutoresizingMaskIntoConstraints = NO;
    [div.widthAnchor constraintEqualToConstant:0.5].active = YES;
    [div.heightAnchor constraintEqualToConstant:24.0].active = YES;
    return div;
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

    if (item.record) {
        BOOL sameBottle = [_lastBuiltBottleID isEqualToString:item.record.bottleID];
        if (force || !sameBottle) {
            _lastBuiltBottleID = [item.record.bottleID copy];
            [_sceneBuilder rebuildBottleContentsWithConfig:item.record.config];
            _sceneBuilder.soilNode.rootNode.hidden = NO;
            _lastAppliedSimMinute = -1.0;
        }
        if (item.snapshot && (force || fabs(item.snapshot.simTimeMinutes - _lastAppliedSimMinute) >= 2.0)) {
            _lastAppliedSimMinute = item.snapshot.simTimeMinutes;
            EBVisualState *vs = [_visualMapper visualStateFromPrevious:nil current:item.snapshot alpha:1.0
                                                       lightPos:(EBLightPosition)item.record.config.lightPos
                                                   wallPhaseSec:0.0];
            [_sceneBuilder applyVisualState:vs moldTexture:nil deltaTime:0.016];
        }
    } else {
        NSString *ghostID = [NSString stringWithFormat:@"empty_%ld", (long)_focusedSlot];
        if (force || ![_lastBuiltBottleID isEqualToString:ghostID]) {
            _lastBuiltBottleID = ghostID;
            EBBottleConfig *emptyCfg = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
                @"lightPos": @(item.lightPos),
                @"lightIntensityUmol": @(item.defaultLightIntensityUmol),
                @"plants": @[],
            }];
            [_sceneBuilder rebuildBottleContentsWithConfig:emptyCfg];
            _sceneBuilder.soilNode.rootNode.hidden = YES;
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
    v.font = [EBLabTheme monoMetricFontOfSize:17.5 weight:UIFontWeightSemibold];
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
        [EBLabTheme updateStatusPill:_statusPill text:[_vm statusTitleForSnapshot:item.snapshot] color:stampColor];

        double days = item.snapshot ? (item.snapshot.simTimeMinutes / 1440.0) : (item.record.lastSimMinutes / 1440.0);
        _dayLabel.text = [NSString stringWithFormat:@"第 %.1f 天 · %@", days, item.zoneTitle];
        _o2ValueLabel.text = item.snapshot ? [NSString stringWithFormat:@"%.1f%%", item.snapshot.airO2Frac * 100.0] : @"--";
        _rhValueLabel.text = item.snapshot ? [NSString stringWithFormat:@"%.0f%%", item.snapshot.airRH * 100.0] : @"--";
        _tempValueLabel.text = item.snapshot ? [NSString stringWithFormat:@"%.1f°C", item.snapshot.airTempC] : @"--";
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

- (void)onTapPrevSlot {
    _focusedSlot = (_focusedSlot + 4) % 5;
    [EBLabTheme animatePageTurnInView:_dockShadowHost forward:NO];
    [self rebuildSlotSceneAndUI];
}

- (void)onTapNextSlot {
    _focusedSlot = (_focusedSlot + 1) % 5;
    [EBLabTheme animatePageTurnInView:_dockShadowHost forward:YES];
    [self rebuildSlotSceneAndUI];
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

- (void)bottleCameraDidTapGlass {
    [_sceneBuilder triggerGlassTapImpulse];
}

@end
