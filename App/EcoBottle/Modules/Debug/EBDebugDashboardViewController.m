#import "EBDebugDashboardViewController.h"
#import "EBDebugChartView.h"
#import "EBSimulationEngine.h"
#import "EBLabTheme.h"

@interface EBDebugDashboardViewController () <EBSimulationObserver>
@end

@implementation EBDebugDashboardViewController {
    id<EBBottleRepositoryProtocol> _repo;
    EBSpeciesRepository *_species;
    id<EBClockProtocol> _clock;
    EBEventNarrator *_narrator;
    EBAutopsyService *_autopsy;

    EBBottleRecord *_record;
    EBSimulationEngine *_engine;
    NSMutableArray<EBEcoEvent *> *_events;

    UILabel *_headerLabel;
    UILabel *_metricsLabel;
    UILabel *_conservationLabel;
    UILabel *_speedLabel;
    UISlider *_speedSlider;
    UISegmentedControl *_presetSegment;
    EBDebugChartView *_chartView;
    UITextView *_logView;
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
        _events = [NSMutableArray array];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"EcoBottle P2 模拟调试台";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    [self setupUI];
    [self loadOrCreateInitialBottle];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onOfflineCatchUp:)
                                                 name:EBClockDidFinishCatchUpNotification object:nil];
}

- (void)setupUI {
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [stack.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
    ]];

    _presetSegment = [[UISegmentedControl alloc] initWithItems:@[@"A 稳态", @"B 腐败", @"C 过热", @"D 霉菌"]];
    _presetSegment.selectedSegmentIndex = 0;
    [_presetSegment addTarget:self action:@selector(onPresetChanged:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:_presetSegment];

    _headerLabel = [[UILabel alloc] init];
    _headerLabel.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold];
    [stack addArrangedSubview:_headerLabel];

    _metricsLabel = [[UILabel alloc] init];
    _metricsLabel.numberOfLines = 0;
    _metricsLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    [stack addArrangedSubview:_metricsLabel];

    _conservationLabel = [[UILabel alloc] init];
    _conservationLabel.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightMedium];
    _conservationLabel.textColor = [UIColor systemGreenColor];
    [stack addArrangedSubview:_conservationLabel];

    _chartView = [[EBDebugChartView alloc] init];
    [_chartView.heightAnchor constraintEqualToConstant:170].active = YES;
    [stack addArrangedSubview:_chartView];

    _speedLabel = [[UILabel alloc] init];
    _speedLabel.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium];
    [stack addArrangedSubview:_speedLabel];

    _speedSlider = [[UISlider alloc] init];
    _speedSlider.minimumValue = 0.0f; // 10^0 = 1x
    _speedSlider.maximumValue = 4.0f; // 10^4 = 10000x
    _speedSlider.value = log10f(24.0f);
    [_speedSlider addTarget:self action:@selector(onSpeedChanged:) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:_speedSlider];

    UIStackView *buttons = [[UIStackView alloc] init];
    buttons.axis = UILayoutConstraintAxisHorizontal;
    buttons.distribution = UIStackViewDistributionFillEqually;
    buttons.spacing = 8.0;

    UIButton *offlineBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [offlineBtn setTitle:@"模拟离线 24h" forState:UIControlStateNormal];
    [offlineBtn addTarget:self action:@selector(onSimulateOffline) forControlEvents:UIControlEventTouchUpInside];

    UIButton *saveBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [saveBtn setTitle:@"存档/重载测试" forState:UIControlStateNormal];
    [saveBtn addTarget:self action:@selector(onSaveAndReload) forControlEvents:UIControlEventTouchUpInside];

    [buttons addArrangedSubview:offlineBtn];
    [buttons addArrangedSubview:saveBtn];
    [stack addArrangedSubview:buttons];

    _logView = [[UITextView alloc] init];
    _logView.editable = NO;
    _logView.font = [UIFont systemFontOfSize:12];
    _logView.backgroundColor = [UIColor secondarySystemBackgroundColor];
    _logView.layer.cornerRadius = 8.0;
    [stack addArrangedSubview:_logView];
}

- (void)loadOrCreateInitialBottle {
    NSArray<EBBottleRecord *> *existing = [_repo fetchAllBottles:nil];
    if (existing.count > 0) {
        EBBottleRecord *rec = existing.firstObject;
        NSData *state = [_repo loadWorldStateForBottleID:rec.bottleID error:nil];
        if (state && [self activateBottleRecord:rec serializedState:state]) {
            [_clock handleWillEnterForeground];
            return;
        }
    }
    [self createNewBottleWithPreset:@"A"];
}

- (void)createNewBottleWithPreset:(NSString *)preset {
    if (_record) { [_clock unregisterBottleID:_record.bottleID]; }
    EBBottleConfig *cfg = [EBBottleConfig presetNamed:preset];
    NSString *bid = @"debug-active-bottle";
    EBBottleRecord *rec = [[EBBottleRecord alloc] initWithBottleID:bid
                                                              name:[NSString stringWithFormat:@"调试瓶-%@", preset]
                                                          location:EBBottleLocationDesk
                                                         timeScale:pow(10.0, _speedSlider.value)
                                                              seed:2026
                                                      paramVersion:1
                                                         createdAt:[NSDate date].timeIntervalSince1970
                                                 lastWallTimestamp:[NSDate date].timeIntervalSince1970
                                                    lastSimMinutes:0.0
                                                            config:cfg];
    [self activateBottleRecord:rec serializedState:nil];
    [_repo saveBottle:rec error:nil];
    NSData *state = [_engine serializeState];
    if (state) { [_repo saveWorldState:state forBottleID:bid simMinutes:0.0 error:nil]; }
}

- (BOOL)activateBottleRecord:(EBBottleRecord *)rec serializedState:(nullable NSData *)state {
    [_events removeAllObjects];
    [_chartView reset];

    EBSimulationEngine *engine = [[EBSimulationEngine alloc] initWithSpeciesRepository:_species engineID:rec.bottleID];
    NSError *err = nil;
    BOOL ok = state
        ? [engine restoreFromSerializedState:state config:rec.config error:&err]
        : [engine startWithConfig:rec.config seed:rec.seed error:&err];
    if (!ok) { return NO; }

    _record = rec;
    _engine = engine;
    [_engine addObserver:self];
    [_clock registerRecord:rec engine:engine];

    double speed = pow(10.0, _speedSlider.value);
    [_clock setTimeScale:speed forBottleID:rec.bottleID];
    _speedLabel.text = [NSString stringWithFormat:@"时间倍速: %.0fx (1x=真实时间, 24x=1小时/天)", speed];

    EBBottleSnapshot *snap = [_engine currentSnapshot];
    if (snap) { [self renderSnapshot:snap]; }
    return YES;
}

- (void)onPresetChanged:(UISegmentedControl *)sender {
    NSArray *names = [EBBottleConfig presetNames];
    [self createNewBottleWithPreset:names[sender.selectedSegmentIndex]];
}

- (void)onSpeedChanged:(UISlider *)sender {
    double speed = pow(10.0, sender.value);
    _speedLabel.text = [NSString stringWithFormat:@"时间倍速: %.0fx", speed];
    if (_record) { [_clock setTimeScale:speed forBottleID:_record.bottleID]; }
}

- (void)onSimulateOffline {
    if (!_record) { return; }
    // Simulate 1 real hour away at 24x (= 1 sim day) or at least 24 sim hours
    NSTimeInterval wallSec = MAX(3600.0, 24.0 * 3600.0 / MAX(1.0, [_clock timeScaleForBottleID:_record.bottleID]));
    [_clock catchUpWithWallSeconds:wallSec progress:nil completion:^(NSArray<EBOfflineSummary *> *summaries) {
        EBOfflineSummary *s = summaries.firstObject;
        if (!s) { return; }
        NSString *msg = [NSString stringWithFormat:@"%@\n%@", s.headline, [s.lines componentsJoinedByString:@"\n"]];
        EBLabDialogController *dlg = [EBLabDialogController dialogWithTitle:@"你不在的时候……"
                                                                    message:msg
                                                                       tone:EBLabDialogToneNeutral
                                                                 symbolName:@"clock.arrow.circlepath"
                                                             preferredStyle:EBLabDialogStyleAlert];
        [dlg addAction:[EBLabDialogAction actionWithTitle:@"知道了" style:EBLabDialogActionStylePrimary handler:nil]];
        [dlg presentFromViewController:self animated:YES];
    }];
}

- (void)onSaveAndReload {
    if (!_record || !_engine) { return; }
    NSData *state = [_engine serializeState];
    EBBottleSnapshot *before = [_engine currentSnapshot];
    [_repo saveWorldState:state forBottleID:_record.bottleID simMinutes:before.simTimeMinutes error:nil];
    NSData *reloaded = [_repo loadWorldStateForBottleID:_record.bottleID error:nil];
    [self activateBottleRecord:_record serializedState:reloaded];
    EBBottleSnapshot *after = [_engine currentSnapshot];
    NSString *info = [NSString stringWithFormat:@"存档与恢复一致: step=%llu, ΔC=%.2e",
                      after.stepCount, fabs(after.totalPlantCarbonG - before.totalPlantCarbonG)];
    _logView.text = [[info stringByAppendingString:@"\n"] stringByAppendingString:_logView.text ?: @""];
}

- (void)onOfflineCatchUp:(NSNotification *)note {
    NSArray<EBOfflineSummary *> *summaries = note.userInfo[@"summaries"];
    EBOfflineSummary *s = summaries.firstObject;
    if (s && s.lines.count > 0) {
        _logView.text = [NSString stringWithFormat:@"%@\n%@\n%@", s.headline,
                         [s.lines componentsJoinedByString:@"\n"], _logView.text ?: @""];
    }
}

#pragma mark - EBSimulationObserver

- (void)simulationEngine:(id<EBSimulationEngineProtocol>)engine
      didProduceSnapshot:(EBBottleSnapshot *)snapshot
                  events:(NSArray<EBEcoEvent *> *)events {
    if (events.count > 0) { [_events addObjectsFromArray:events]; }
    [self renderSnapshot:snapshot];
    if (events.count > 0) { [self renderLogsWithSnapshot:snapshot]; }
}

- (void)renderSnapshot:(EBBottleSnapshot *)s {
    NSArray *statusNames = @[@"健康", @"预警", @"濒危", @"崩溃"];
    NSString *st = (s.status >= 0 && s.status < 4) ? statusNames[s.status] : @"?";
    _headerLabel.text = [NSString stringWithFormat:@"第 %.2f 模拟天 (%llu 步) · 状态: %@",
                         s.simTimeMinutes / 1440.0, s.stepCount, st];
    _metricsLabel.text = [NSString stringWithFormat:
                          @"O2: %.2f%%   CO2: %.0f ppm   RH: %.1f%%   Temp: %.1f °C\n"
                          @"存活: %ld/%ld   生物量: %.3f gC   霉菌均值: %.2f   跳虫: %ld\n"
                          @"WFPS: %.2f   毒素: %.3f mgC   临界指数: %.2f",
                          s.airO2Frac * 100.0, s.airCO2ppm, s.airRH * 100.0, s.airTempC,
                          (long)s.livingPlantCount, (long)s.plantCount, s.totalPlantCarbonG,
                          s.meanMoldCoverage, (long)s.springtailCount,
                          s.meanSoilWFPS, s.meanSoilToxGC * 1000.0, s.criticalIndex];

    double maxErr = MAX(s.conservation.relErrCarbon, MAX(s.conservation.relErrOxygen, s.conservation.relErrWater));
    _conservationLabel.text = [NSString stringWithFormat:@"守恒校验 %@ (最大相对误差 %.2e)",
                               s.conservation.passed ? @"PASS" : @"FAIL", maxErr];
    _conservationLabel.textColor = s.conservation.passed ? [UIColor systemGreenColor] : [UIColor systemRedColor];
    [_chartView appendSnapshot:s];
}

- (void)renderLogsWithSnapshot:(EBBottleSnapshot *)s {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (EBEcoEvent *e in [_events reverseObjectEnumerator]) {
        [lines addObject:[_narrator narrateEvent:e]];
        if (lines.count >= 25) { break; }
    }
    if (s.status == EBBottleStatusCollapsed) {
        NSArray *chain = [_autopsy causalChainForSnapshot:s events:_events];
        [lines insertObject:[NSString stringWithFormat:@"【尸检因果】%@", [chain componentsJoinedByString:@" → "]] atIndex:0];
        [lines insertObject:[_autopsy suggestionForSnapshot:s events:_events] atIndex:1];
    }
    _logView.text = [lines componentsJoinedByString:@"\n"];
}

@end
