#import "EBBottleDetailViewModel.h"
#import <QuartzCore/QuartzCore.h>
#import <os/lock.h>

@implementation EBPlantRowItem
- (instancetype)initWithPlantIndex:(NSInteger)plantIndex
                       speciesCode:(NSInteger)speciesCode
                              name:(NSString *)name
                             alive:(BOOL)alive
                            health:(double)health
                            height:(double)h
                     leafAndStemGC:(double)leafAndStemGC
                eligibleForHarvest:(BOOL)eligible
                            detail:(NSString *)detail {
    self = [super init];
    if (self) {
        _plantIndex = plantIndex;
        _speciesCode = speciesCode;
        _name = [name copy];
        _alive = alive;
        _health = health;
        _heightCM = h;
        _leafAndStemGC = leafAndStemGC;
        _eligibleForHarvest = eligible;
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
    os_unfair_lock _stateLock;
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
        _stateLock = OS_UNFAIR_LOCK_INIT;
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
    EBBottleRecord *rec = [_store recordForBottleID:_bottleID];
    _engine = [_store engineForBottleID:_bottleID];
    EBBottleSnapshot *snap = [_engine currentSnapshot];
    _cachedEvents = [_repo fetchEventsForBottleID:_bottleID limit:32 error:nil] ?: @[];
    os_unfair_lock_lock(&_stateLock);
    _record = rec;
    if (snap) {
        if (!_previousSnapshot) { _previousSnapshot = snap; }
        _currentSnapshot = snap;
        _lastSnapshotWallTime = CACurrentMediaTime();
    }
    os_unfair_lock_unlock(&_stateLock);
    if (snap) {
        [_achievementService evaluateSnapshot:snap events:_cachedEvents bottleID:_bottleID];
        NSArray<NSString *> *unlockedNow = [_store evaluateProgressionWithSnapshot:snap bottleID:_bottleID];
        if (unlockedNow.count > 0) {
            _newlyUnlockedNotice = [NSString stringWithFormat:@"解锁新物种：%@", [unlockedNow componentsJoinedByString:@"、"]];
        }
    }
    _generation = [_store generationForBottleID:_bottleID];
    _motherBottleName = [_store motherBottleNameForBottleID:_bottleID];
    _interventionCount = [_store interventionCountForBottleID:_bottleID];
    _isPureSealed = (_interventionCount == 0);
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
    _isOnShelf = (_record.location == EBBottleLocationShelf);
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

    NSString *weatherTag = @"晴朗";
    if (s.weatherTempOffsetC <= -2.0) { weatherTag = @"寒潮"; }
    else if (s.weatherTempOffsetC >= 2.0) { weatherTag = @"热浪"; }
    else if (s.weatherLightMult < 0.80) { weatherTag = @"阴雨"; }

    _quickMetricsText = [NSString stringWithFormat:@"O2 %.1f%% · RH %.0f%% · %.1f °C (%@) · 霉 %.0f%%",
                         s.airO2Frac * 100.0, s.airRH * 100.0, s.airTempC, weatherTag, s.meanMoldCoverage * 100.0];
    _detailedMetricsText = [NSString stringWithFormat:
                            @"CO2 %.0f ppm  |  孔隙水 %.0f%%  |  厌氧 %.0f%%  |  天气 %.1f°C / %.0f%%\n"
                            @"跳虫 %ld · 鼠妇 %ld · 蜗牛 %ld · 拟蝎 %ld  |  临界 %.2f",
                            s.airCO2ppm, s.meanSoilWFPS * 100.0, s.meanSoilAnaerobic * 100.0,
                            s.weatherTempOffsetC, s.weatherLightMult * 100.0,
                            (long)s.springtailCount, (long)s.isopodCount, (long)s.snailCount, (long)s.predatorCount,
                            s.criticalIndex];

    NSMutableArray<EBPlantRowItem *> *rows = [NSMutableArray arrayWithCapacity:s.plants.count];
    for (NSInteger idx = 0; idx < (NSInteger)s.plants.count; ++idx) {
        EBPlantSnapshot *p = s.plants[idx];
        EBPlantSpecies *sp = [_speciesRepository plantSpeciesWithCode:p.speciesIndex];
        NSString *name = sp.nameZH ?: [NSString stringWithFormat:@"植物 #%ld", (long)p.plantID];
        double leafStem = p.leafGC + p.stemGC;
        BOOL eligible = (p.alive != 0) && (leafStem >= 0.05);
        NSString *detail = p.alive
            ? [NSString stringWithFormat:@"%.0f%% · 高 %.1f cm", p.health * 100.0, p.heightCM]
            : @"已枯萎";
        [rows addObject:[[EBPlantRowItem alloc] initWithPlantIndex:idx
                                                       speciesCode:p.speciesIndex
                                                              name:name
                                                             alive:(p.alive != 0)
                                                            health:p.health
                                                            height:p.heightCM
                                                     leafAndStemGC:leafStem
                                                eligibleForHarvest:eligible
                                                            detail:detail]];
    }
    _plantRows = [rows copy];

    NSDictionary<NSNumber *, NSNumber *> *inv = [_store cuttingInventory];
    if (inv.count == 0) {
        _cuttingInventorySummary = @"尚无插穗库存";
    } else {
        NSMutableArray *parts = [NSMutableArray array];
        for (NSNumber *code in inv) {
            EBPlantSpecies *sp = [_speciesRepository plantSpeciesWithCode:code.integerValue];
            [parts addObject:[NSString stringWithFormat:@"%@×%@", sp.nameZH ?: @"植物", inv[code]]];
        }
        _cuttingInventorySummary = [NSString stringWithFormat:@"已存：%@", [parts componentsJoinedByString:@"、"]];
    }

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

- (BOOL)harvestCuttingAtPlantIndex:(NSInteger)plantIndex error:(NSError **)error {
    BOOL ok = [_store harvestCuttingFromBottleID:_bottleID plantIndex:plantIndex error:error];
    [self reload];
    return ok;
}

- (BOOL)deleteBottleWithError:(NSError **)error {
    [_engine removeObserver:self];
    return [_store deleteBottleWithID:_bottleID error:error];
}

- (BOOL)commitInterventionWithSuccess:(BOOL)ok {
    if (!ok) { return NO; }
    [_store recordInterventionForBottleID:_bottleID];
    NSData *state = [_engine serializeState];
    EBBottleSnapshot *s = [_engine currentSnapshot];
    if (state && s) { [_repo saveWorldState:state forBottleID:_bottleID simMinutes:s.simTimeMinutes error:nil]; }
    [self reload];
    return YES;
}

- (BOOL)performVentilationWithError:(NSError **)error {
    return [self commitInterventionWithSuccess:[_engine ventilateBottleWithError:error]];
}

- (BOOL)performMistingWithError:(NSError **)error {
    return [self commitInterventionWithSuccess:[_engine mistWaterML:12.0 error:error]];
}

- (BOOL)performInoculateSpringtailsWithError:(NSError **)error {
    return [self commitInterventionWithSuccess:[_engine inoculateSpringtails:10 error:error]];
}

- (BOOL)performInoculateSnailsWithError:(NSError **)error {
    return [self commitInterventionWithSuccess:[_engine inoculateSnails:3 error:error]];
}

- (BOOL)performInoculatePredatorsWithError:(NSError **)error {
    return [self commitInterventionWithSuccess:[_engine inoculatePredators:2 error:error]];
}

- (BOOL)performPruneDeadPlantsWithError:(NSError **)error {
    return [self commitInterventionWithSuccess:[_engine pruneDeadPlantsWithError:error]];
}

- (BOOL)relocateLightingToSlot:(NSInteger)slot
                      lightPos:(EBLightPosition)lightPos
                 intensityUmol:(double)umol
                         error:(NSError **)error {
    BOOL ok = [_store relocateBottle:_bottleID toDeskSlot:slot lightPos:lightPos lightIntensityUmol:umol error:error];
    if (ok) { [self reload]; }
    return ok;
}

- (NSArray<EBBottleSnapshot *> *)snapshotsForTimelapse {
    NSArray<EBBottleSnapshot *> *hourly = [_repo fetchHourlySnapshotsForBottleID:_bottleID limit:240 error:nil] ?: @[];
    if (hourly.count >= 2) { return hourly; }
    os_unfair_lock_lock(&_stateLock);
    EBBottleSnapshot *curr = _currentSnapshot;
    os_unfair_lock_unlock(&_stateLock);
    return curr ? @[curr] : @[];
}

- (void)readRenderStatePrevious:(EBBottleSnapshot * __autoreleasing *)outPrev
                        current:(EBBottleSnapshot * __autoreleasing *)outCurr
                       wallTime:(CFTimeInterval *)outWallTime
                       lightPos:(EBLightPosition *)outLightPos {
    os_unfair_lock_lock(&_stateLock);
    if (outPrev) { *outPrev = _previousSnapshot; }
    if (outCurr) { *outCurr = _currentSnapshot; }
    if (outWallTime) { *outWallTime = _lastSnapshotWallTime; }
    if (outLightPos) {
        *outLightPos = _record ? (EBLightPosition)_record.config.lightPos : EBLightWindowIndirect;
    }
    os_unfair_lock_unlock(&_stateLock);
}

#pragma mark - EBSimulationObserver

- (void)simulationEngine:(id<EBSimulationEngineProtocol>)engine
      didProduceSnapshot:(EBBottleSnapshot *)snapshot
                  events:(NSArray<EBEcoEvent *> *)events {
    CFTimeInterval now = CACurrentMediaTime();
    EBBottleStatus prevStatus;
    os_unfair_lock_lock(&_stateLock);
    prevStatus = _currentSnapshot ? _currentSnapshot.status : snapshot.status;
    _previousSnapshot = _currentSnapshot ?: snapshot;
    _currentSnapshot = snapshot;
    _lastSnapshotWallTime = now;
    os_unfair_lock_unlock(&_stateLock);
    if (events.count > 0) {
        _cachedEvents = [_repo fetchEventsForBottleID:_bottleID limit:32 error:nil] ?: events;
    }
    [_achievementService evaluateSnapshot:snapshot events:events bottleID:_bottleID];
    NSArray<NSString *> *unlockedNow = [_store evaluateProgressionWithSnapshot:snapshot bottleID:_bottleID];
    if (unlockedNow.count > 0) {
        _newlyUnlockedNotice = [NSString stringWithFormat:@"解锁新物种：%@", [unlockedNow componentsJoinedByString:@"、"]];
    }
    if (now - _lastUIEmitTime >= 0.25 || events.count > 0 || prevStatus != snapshot.status || unlockedNow.count > 0) {
        _lastUIEmitTime = now;
        _generation = [_store generationForBottleID:_bottleID];
        _motherBottleName = [_store motherBottleNameForBottleID:_bottleID];
        _interventionCount = [_store interventionCountForBottleID:_bottleID];
        _isPureSealed = (_interventionCount == 0);
        [self rebuildDerivedFields];
        if (_onSnapshotUpdated) { _onSnapshotUpdated(); }
    }
}

@end
