#import "EBBottleSceneViewController.h"
#import "EBBottleCameraController.h"
#import "EBBottleSceneBuilder.h"
#import "EBDebugDashboardViewController.h"
#import "EBMoldTextureGenerator.h"
#import "EBSimulationEngine.h"
#import "EBVisualMapper.h"
#import <SceneKit/SceneKit.h>

@interface EBBottleSceneViewController () <SCNSceneRendererDelegate, EBSimulationObserver, EBBottleCameraDelegate>
@end

@implementation EBBottleSceneViewController {
    id<EBBottleRepositoryProtocol> _repo;
    EBSpeciesRepository *_species;
    id<EBClockProtocol> _clock;
    EBEventNarrator *_narrator;
    EBAutopsyService *_autopsy;

    SCNView *_scnView;
    EBBottleSceneBuilder *_sceneBuilder;
    EBBottleCameraController *_cameraController;
    EBVisualMapper *_visualMapper;
    EBMoldTextureGenerator *_moldGenerator;

    EBBottleRecord *_record;
    EBSimulationEngine *_engine;
    EBBottleSnapshot *_prevSnapshot;
    EBBottleSnapshot *_currSnapshot;
    CFTimeInterval _lastSnapshotWallTime;
    CFTimeInterval _snapshotInterval;
    CFTimeInterval _lastMoldUpdateWallTime;
    CFTimeInterval _lastFrameTime;
    UIImage *_cachedMoldImage;

    UISegmentedControl *_presetControl;
    UIButton *_magnifierButton;
    UILabel *_telemetryLabel;
    UILabel *_speedLabel;
    UISlider *_speedSlider;
}

- (instancetype)initWithRepository:(id<EBBottleRepositoryProtocol>)repository
                           species:(EBSpeciesRepository *)species
                             clock:(id<EBClockProtocol>)clock
                          narrator:(EBEventNarrator *)narrator
                           autopsy:(EBAutopsyService *)autopsy {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _repo = repository;
        _species = species;
        _clock = clock;
        _narrator = narrator;
        _autopsy = autopsy;
        _visualMapper = [[EBVisualMapper alloc] init];
        _moldGenerator = [[EBMoldTextureGenerator alloc] initWithSize:256];
        _snapshotInterval = 0.1;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"生态瓶 · 观察台";
    self.view.backgroundColor = [UIColor colorWithRed:0.95 green:0.93 blue:0.89 alpha:1.0];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"调试台"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(openDebugDashboard)];

    [self setupSceneView];
    [self setupOverlayHUD];
    [self loadPreset:@"A"];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_cameraController stopMotion];
}

- (void)setupSceneView {
    _scnView = [[SCNView alloc] initWithFrame:self.view.bounds];
    _scnView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scnView.antialiasingMode = SCNAntialiasingModeMultisampling4X;
    _scnView.preferredFramesPerSecond = 60;
    _scnView.delegate = self;
    _scnView.playing = YES;
    [self.view addSubview:_scnView];
}

- (void)setupOverlayHUD {
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;

    // Top lab bar (outer radius 18 = inner radius 10 + padding 8 -> concentric)
    UIView *topCard = [[UIView alloc] init];
    topCard.backgroundColor = [[UIColor systemBackgroundColor] colorWithAlphaComponent:0.82];
    topCard.layer.cornerRadius = 18.0;
    topCard.layer.shadowColor = [UIColor blackColor].CGColor;
    topCard.layer.shadowOpacity = 0.10f;
    topCard.layer.shadowRadius = 10.0;
    topCard.layer.shadowOffset = CGSizeMake(0, 3);
    topCard.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:topCard];

    _presetControl = [[UISegmentedControl alloc] initWithItems:@[@"A 稳态", @"B 腐败", @"C 过热", @"D 霉菌"]];
    _presetControl.selectedSegmentIndex = 0;
    [_presetControl addTarget:self action:@selector(onPresetChanged:) forControlEvents:UIControlEventValueChanged];

    _magnifierButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_magnifierButton setTitle:@"放大镜" forState:UIControlStateNormal];
    _magnifierButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    _magnifierButton.layer.cornerRadius = 10.0;
    _magnifierButton.backgroundColor = [UIColor secondarySystemBackgroundColor];
    [_magnifierButton addTarget:self action:@selector(onToggleMagnifier) forControlEvents:UIControlEventTouchUpInside];
    [_magnifierButton addTarget:self action:@selector(onButtonDown:) forControlEvents:UIControlEventTouchDown];
    [_magnifierButton addTarget:self action:@selector(onButtonUp:) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [_magnifierButton.widthAnchor constraintGreaterThanOrEqualToConstant:74.0].active = YES;
    [_magnifierButton.heightAnchor constraintGreaterThanOrEqualToConstant:44.0].active = YES;

    UIStackView *topRow = [[UIStackView alloc] initWithArrangedSubviews:@[_presetControl, _magnifierButton]];
    topRow.axis = UILayoutConstraintAxisHorizontal;
    topRow.spacing = 8.0;
    topRow.alignment = UIStackViewAlignmentCenter;
    topRow.translatesAutoresizingMaskIntoConstraints = NO;
    [topCard addSubview:topRow];

    // Bottom telemetry card
    UIView *bottomCard = [[UIView alloc] init];
    bottomCard.backgroundColor = [[UIColor systemBackgroundColor] colorWithAlphaComponent:0.86];
    bottomCard.layer.cornerRadius = 18.0;
    bottomCard.layer.shadowColor = [UIColor blackColor].CGColor;
    bottomCard.layer.shadowOpacity = 0.12f;
    bottomCard.layer.shadowRadius = 12.0;
    bottomCard.layer.shadowOffset = CGSizeMake(0, 4);
    bottomCard.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bottomCard];

    _telemetryLabel = [[UILabel alloc] init];
    _telemetryLabel.numberOfLines = 2;
    _telemetryLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium];

    _speedLabel = [[UILabel alloc] init];
    _speedLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    _speedLabel.textColor = [UIColor secondaryLabelColor];

    _speedSlider = [[UISlider alloc] init];
    _speedSlider.minimumValue = 0.0f;
    _speedSlider.maximumValue = 4.0f;
    _speedSlider.value = log10f(24.0f);
    [_speedSlider addTarget:self action:@selector(onSpeedChanged:) forControlEvents:UIControlEventValueChanged];

    UIStackView *bottomStack = [[UIStackView alloc] initWithArrangedSubviews:@[_telemetryLabel, _speedLabel, _speedSlider]];
    bottomStack.axis = UILayoutConstraintAxisVertical;
    bottomStack.spacing = 6.0;
    bottomStack.translatesAutoresizingMaskIntoConstraints = NO;
    [bottomCard addSubview:bottomStack];

    [NSLayoutConstraint activateConstraints:@[
        [topCard.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [topCard.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [topCard.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],

        [topRow.topAnchor constraintEqualToAnchor:topCard.topAnchor constant:8],
        [topRow.bottomAnchor constraintEqualToAnchor:topCard.bottomAnchor constant:-8],
        [topRow.leadingAnchor constraintEqualToAnchor:topCard.leadingAnchor constant:8],
        [topRow.trailingAnchor constraintEqualToAnchor:topCard.trailingAnchor constant:-8],

        [bottomCard.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],
        [bottomCard.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [bottomCard.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],

        [bottomStack.topAnchor constraintEqualToAnchor:bottomCard.topAnchor constant:12],
        [bottomStack.bottomAnchor constraintEqualToAnchor:bottomCard.bottomAnchor constant:-12],
        [bottomStack.leadingAnchor constraintEqualToAnchor:bottomCard.leadingAnchor constant:14],
        [bottomStack.trailingAnchor constraintEqualToAnchor:bottomCard.trailingAnchor constant:-14],
    ]];
}

- (void)loadPreset:(NSString *)preset {
    if (_record) { [_clock unregisterBottleID:_record.bottleID]; }
    EBBottleConfig *cfg = [EBBottleConfig presetNamed:preset];
    NSString *bid = @"scene-active-bottle";
    double speed = pow(10.0, _speedSlider.value);

    _record = [[EBBottleRecord alloc] initWithBottleID:bid name:[NSString stringWithFormat:@"3D-%@", preset]
                                              location:EBBottleLocationDesk timeScale:speed seed:2026
                                          paramVersion:1 createdAt:[NSDate date].timeIntervalSince1970
                                     lastWallTimestamp:[NSDate date].timeIntervalSince1970
                                        lastSimMinutes:0.0 config:cfg];
    _engine = [[EBSimulationEngine alloc] initWithSpeciesRepository:_species engineID:bid];
    [_engine startWithConfig:cfg seed:2026 error:nil];
    [_engine addObserver:self];
    [_clock registerRecord:_record engine:_engine];
    [_clock setTimeScale:speed forBottleID:bid];
    [_clock start];

    _sceneBuilder = [[EBBottleSceneBuilder alloc] initWithConfig:cfg];
    _cameraController = [[EBBottleCameraController alloc] initWithScene:_sceneBuilder.scene
                                                                targetY:_sceneBuilder.bottleHeightM * 0.45f];
    _cameraController.delegate = self;
    [_cameraController attachToView:_scnView];

    _scnView.scene = _sceneBuilder.scene;
    _scnView.pointOfView = _cameraController.cameraNode;

    [_moldGenerator reset];
    _cachedMoldImage = nil;
    _currSnapshot = [_engine currentSnapshot];
    _prevSnapshot = _currSnapshot;
    _lastSnapshotWallTime = CACurrentMediaTime();
    _speedLabel.text = [NSString stringWithFormat:@"倍速 %.0fx · 拖动旋转 · 双指缩放 · 轻敲瓶壁震落水珠", speed];
    [self updateTelemetryText:_currSnapshot];
}

- (void)onPresetChanged:(UISegmentedControl *)sender {
    NSArray *names = [EBBottleConfig presetNames];
    [self loadPreset:names[sender.selectedSegmentIndex]];
}

- (void)onSpeedChanged:(UISlider *)sender {
    double speed = pow(10.0, sender.value);
    _speedLabel.text = [NSString stringWithFormat:@"倍速 %.0fx · 拖动旋转 · 双指缩放 · 轻敲瓶壁震落水珠", speed];
    if (_record) { [_clock setTimeScale:speed forBottleID:_record.bottleID]; }
}

- (void)onButtonDown:(UIButton *)btn {
    [UIView animateWithDuration:0.10 animations:^{ btn.transform = CGAffineTransformMakeScale(0.96, 0.96); }];
}

- (void)onButtonUp:(UIButton *)btn {
    [UIView animateWithDuration:0.14 animations:^{ btn.transform = CGAffineTransformIdentity; }];
}

- (void)onToggleMagnifier {
    [self onButtonUp:_magnifierButton];
    BOOL next = !_cameraController.isMagnifierEnabled;
    [_cameraController setMagnifierEnabled:next animated:YES];
    _magnifierButton.backgroundColor = next ? [UIColor systemGreenColor] : [UIColor secondarySystemBackgroundColor];
    [_magnifierButton setTitleColor:next ? [UIColor whiteColor] : [UIColor labelColor] forState:UIControlStateNormal];
}

- (void)openDebugDashboard {
    EBDebugDashboardViewController *vc = [[EBDebugDashboardViewController alloc] initWithRepository:_repo
                                                                                            species:_species
                                                                                              clock:_clock
                                                                                           narrator:_narrator
                                                                                            autopsy:_autopsy];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)updateTelemetryText:(EBBottleSnapshot *)s {
    if (!s) { return; }
    NSArray *stNames = @[@"健康", @"预警", @"濒危", @"崩溃"];
    NSString *st = (s.status >= 0 && s.status < 4) ? stNames[s.status] : @"?";
    _telemetryLabel.text = [NSString stringWithFormat:
                            @"第 %.1f 天 [%@] · 存活 %ld/%ld · 跳虫 %ld\n"
                            @"O2 %.1f%% · CO2 %.0f ppm · T %.1f °C · RH %.0f%% · 霉 %.0f%%",
                            s.simTimeMinutes / 1440.0, st, (long)s.livingPlantCount, (long)s.plantCount,
                            (long)s.springtailCount, s.airO2Frac * 100.0, s.airCO2ppm, s.airTempC,
                            s.airRH * 100.0, s.meanMoldCoverage * 100.0];
}

#pragma mark - EBSimulationObserver & EBBottleCameraDelegate

- (void)simulationEngine:(id<EBSimulationEngineProtocol>)engine
      didProduceSnapshot:(EBBottleSnapshot *)snapshot
                  events:(NSArray<EBEcoEvent *> *)events {
    CFTimeInterval now = CACurrentMediaTime();
    if (_currSnapshot) {
        _prevSnapshot = _currSnapshot;
        _snapshotInterval = MAX(0.05, now - _lastSnapshotWallTime);
    }
    _currSnapshot = snapshot;
    _lastSnapshotWallTime = now;
    [self updateTelemetryText:snapshot];
}

- (void)bottleCameraDidTapGlass {
    [_sceneBuilder triggerGlassTapImpulse];
}

#pragma mark - SCNSceneRendererDelegate (60fps interpolated update)

- (void)renderer:(id<SCNSceneRenderer>)renderer updateAtTime:(NSTimeInterval)time {
    EBBottleSnapshot *curr = _currSnapshot;
    if (!curr) { return; }

    CFTimeInterval now = CACurrentMediaTime();
    NSTimeInterval dt = (_lastFrameTime > 0.0) ? (now - _lastFrameTime) : (1.0 / 60.0);
    _lastFrameTime = now;

    double alpha = MIN(1.0, MAX(0.0, (now - _lastSnapshotWallTime) / MAX(0.05, _snapshotInterval)));
    EBVisualState *vs = [_visualMapper visualStateFromPrevious:_prevSnapshot
                                                       current:curr
                                                         alpha:alpha
                                                      lightPos:(EBLightPosition)_record.config.lightPos
                                                  wallPhaseSec:now];

    // Throttle Gray-Scott reaction-diffusion compute updates to ~10 Hz when mold is active
    if (vs.maxMoldCoverage > 0.02 && (now - _lastMoldUpdateWallTime) >= 0.10) {
        _lastMoldUpdateWallTime = now;
        _cachedMoldImage = [_moldGenerator stepWithMoldGridData:vs.moldGrid steps:4];
    }

    [_sceneBuilder applyVisualState:vs moldTexture:_cachedMoldImage deltaTime:dt];
    [_cameraController updateParallax];
}

@end
