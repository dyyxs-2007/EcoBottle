#import "EBBottleDetailViewModel.h"
#import <QuartzCore/QuartzCore.h>

@implementation EBPlantRowItem
- (instancetype)initWithName:(NSString *)name alive:(BOOL)alive health:(double)health height:(double)h detail:(NSString *)detail {
    self = [super init];
    if (self) {
        _name = [name copy];
        _alive = alive;
        _health = health;
        _heightCM = h;
        _statusDetail = [detail copy];
    }
    return self;
}
@end

@interface EBBottleDetailViewModel () <EBSimulationObserver>
@end

@implementation EBBottleDetailViewModel {
    id<EBBottleStoreProtocol> _store;
    id<EBBottleRepositoryProtocol> _repo;
    id<EBClockProtocol> _clock;
    EBEventNarrator *_narrator;
    id<EBSimulationEngineProtocol> _engine;
    NSArray<EBEcoEvent *> *_cachedEvents;
    CFTimeInterval _lastUIEmitTime;
}

- (instancetype)initWithBottleID:(NSString *)bottleID
                     bottleStore:(id<EBBottleStoreProtocol>)store
                      repository:(id<EBBottleRepositoryProtocol>)repo
                         species:(EBSpeciesRepository *)species
                           clock:(id<EBClockProtocol>)clock
                        narrator:(EBEventNarrator *)narrator {
    return [self initWithBottleID:bottleID bottleStore:store repository:repo
                          species:species clock:clock narrator:narrator achievements:nil];
}

- (instancetype)initWithBottleID:(NSString *)bottleID
                     bottleStore:(id<EBBottleStoreProtocol>)store
                      repository:(id<EBBottleRepositoryProtocol>)repo
                         species:(EBSpeciesRepository *)species
                           clock:(id<EBClockProtocol>)clock
                        narrator:(EBEventNarrator *)narrator
                    achievements:(EBAchievementService *)achievements {
    self = [super init];
    if (self) {
        _bottleID = [bottleID copy];
        _store = store;
        _repo = repo;
        _speciesRepository = species;
        _clock = clock;
        _narrator = narrator;
        _achievementService = achievements;
        _engine = [_store engineForBottleID:bottleID];
        [_engine addObserver:self];
        [self reload];
    }
    return self;
}

- (void)dealloc {
    [_engine removeObserver:self];
}

- (void)reload {
    _record = [_store recordForBottleID:_bottleID];
    _engine = [_store engineForBottleID:_bottleID];
    EBBottleSnapshot *snap = [_engine currentSnapshot];
    _cachedEvents = [_repo fetchEventsForBottleID:_bottleID limit:32 error:nil] ?: @[];
    if (snap) {
        if (!_previousSnapshot) { _previousSnapshot = snap; }
        _currentSnapshot = snap;
        _lastSnapshotWallTime = CACurrentMediaTime();
        [_achievementService evaluateSnapshot:snap events:_cachedEvents bottleID:_bottleID];
    }
    [self rebuildDerivedFields];
    if (_onSnapshotUpdated) { _onSnapshotUpdated(); }
}

- (void)rebuildDerivedFields {
    EBBottleSnapshot *s = _currentSnapshot;
    if (!s) {
        _dayHeadline = _record ? _record.name : @"加载中…";
        _statusTitle = @"待机";
        _quickMetricsText = @"正在读取快照";
        _detailedMetricsText = @"";
        _shelfProgressText = @"";
        _criticalSlowingBannerText = nil;
        _plantRows = @[];
        _recentTimelineEntries = @[];
        return;
    }

    double days = s.simTimeMinutes / 1440.0;
    _dayHeadline = [NSString stringWithFormat:@"%@ · 第 %.1f 天", _record.name ?: @"生态瓶", days];
    NSArray *titles = @[@"稳态中", @"预警", @"濒危", @"已崩溃"];
    _statusTitle = (s.status >= 0 && s.status < 4) ? titles[s.status] : @"观察中";
    _isCollapsed = (s.status == EBBottleStatusCollapsed);
    _canMoveToShelf = (_record.location == EBBottleLocationDesk && !_isCollapsed && days >= kEBShelfMilestoneSimDays);

    if (s.criticalIndex >= 0.35 && !_isCollapsed) {
        _criticalSlowingBannerText = [NSString stringWithFormat:@"临界预警（%.2f）：系统恢复速度下降，波动正在放大", s.criticalIndex];
    } else {
        _criticalSlowingBannerText = nil;
    }

    if (_record.location == EBBottleLocationShelf) {
        _shelfProgressText = @"标本架陈列中（1:1 实时演化）";
    } else if (_isCollapsed) {
        _shelfProgressText = @"生态已崩溃，点下方「尸检」查明因果链";
    } else if (days >= kEBShelfMilestoneSimDays) {
        _shelfProgressText = @"稳定达标！可移上标本架并采集插穗";
    } else {
        _shelfProgressText = [NSString stringWithFormat:@"再稳健 %.1f 天可移上标本架", MAX(0.0, kEBShelfMilestoneSimDays - days)];
    }

    _quickMetricsText = [NSString stringWithFormat:@"O2 %.1f%% · RH %.0f%% · %.1f °C · 霉 %.0f%%",
                         s.airO2Frac * 100.0, s.airRH * 100.0, s.airTempC, s.meanMoldCoverage * 100.0];
    _detailedMetricsText = [NSString stringWithFormat:
                            @"CO2 %.0f ppm  |  孔隙水 %.0f%%  |  厌氧 %.0f%%\n"
                            @"跳虫 %ld 只  |  鼠妇 %ld 只  |  临界指数 %.2f",
                            s.airCO2ppm, s.meanSoilWFPS * 100.0, s.meanSoilAnaerobic * 100.0,
                            (long)s.springtailCount, (long)s.isopodCount, s.criticalIndex];

    NSMutableArray<EBPlantRowItem *> *rows = [NSMutableArray arrayWithCapacity:s.plants.count];
    for (EBPlantSnapshot *p in s.plants) {
        EBPlantSpecies *sp = [_speciesRepository plantSpeciesWithCode:p.speciesIndex];
        NSString *name = sp.nameZH ?: [NSString stringWithFormat:@"植物 #%ld", (long)p.plantID];
        NSString *detail = p.alive
            ? [NSString stringWithFormat:@"%.0f%% · 高 %.1f cm", p.health * 100.0, p.heightCM]
            : @"已枯萎";
        [rows addObject:[[EBPlantRowItem alloc] initWithName:name alive:(p.alive != 0) health:p.health height:p.heightCM detail:detail]];
    }
    _plantRows = [rows copy];

    NSArray<EBEcoEvent *> *events = _cachedEvents ?: @[];
    if (events.count > 12) {
        events = [events subarrayWithRange:NSMakeRange(0, 12)];
    }
    NSMutableArray<NSString *> *notes = [NSMutableArray arrayWithCapacity:events.count];
    for (EBEcoEvent *ev in events.reverseObjectEnumerator) {
        [notes addObject:[_narrator narrateEvent:ev]];
    }
    _recentTimelineEntries = [notes copy];
}

- (double)currentSpeed {
    return [_clock timeScaleForBottleID:_bottleID];
}

- (void)setSpeedMultiplier:(double)multiplier {
    [_clock setTimeScale:multiplier forBottleID:_bottleID];
    [_clock start];
    if (_onSnapshotUpdated) { _onSnapshotUpdated(); }
}

- (BOOL)moveToShelfWithError:(NSError **)error {
    BOOL ok = [_store moveBottleToShelf:_bottleID error:error];
    [self reload];
    return ok;
}

- (BOOL)deleteBottleWithError:(NSError **)error {
    [_engine removeObserver:self];
    return [_store deleteBottleWithID:_bottleID error:error];
}

- (NSArray<EBBottleSnapshot *> *)snapshotsForTimelapse {
    NSArray<EBBottleSnapshot *> *hourly = [_repo fetchHourlySnapshotsForBottleID:_bottleID limit:240 error:nil] ?: @[];
    if (hourly.count >= 2) { return hourly; }
    return _currentSnapshot ? @[_currentSnapshot] : @[];
}

#pragma mark - EBSimulationObserver

- (void)simulationEngine:(id<EBSimulationEngineProtocol>)engine
      didProduceSnapshot:(EBBottleSnapshot *)snapshot
                  events:(NSArray<EBEcoEvent *> *)events {
    EBBottleStatus prevStatus = _currentSnapshot ? _currentSnapshot.status : snapshot.status;
    _previousSnapshot = _currentSnapshot ?: snapshot;
    _currentSnapshot = snapshot;
    CFTimeInterval now = CACurrentMediaTime();
    _lastSnapshotWallTime = now;
    if (events.count > 0) {
        _cachedEvents = [_repo fetchEventsForBottleID:_bottleID limit:32 error:nil] ?: events;
    }
    [_achievementService evaluateSnapshot:snapshot events:events bottleID:_bottleID];
    if (now - _lastUIEmitTime >= 0.25 || events.count > 0 || prevStatus != snapshot.status) {
        _lastUIEmitTime = now;
        [self rebuildDerivedFields];
        if (_onSnapshotUpdated) { _onSnapshotUpdated(); }
    }
}

@end
