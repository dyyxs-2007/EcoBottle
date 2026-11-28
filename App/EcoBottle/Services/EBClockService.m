#import "EBClockService.h"
#import <QuartzCore/QuartzCore.h>

NSNotificationName const EBClockDidFinishCatchUpNotification = @"EBClockDidFinishCatchUpNotification";

@interface EBWeakDisplayLinkTarget : NSObject
@property (nonatomic, weak) id target;
@property (nonatomic) SEL action;
@end

@implementation EBWeakDisplayLinkTarget
- (void)onTick:(CADisplayLink *)link {
    id t = self.target;
    if (t && [t respondsToSelector:self.action]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        [t performSelector:self.action withObject:link];
#pragma clang diagnostic pop
    } else {
        [link invalidate];
    }
}
@end

@interface EBClockEntry : NSObject
@property (nonatomic, strong) EBBottleRecord *record;
@property (nonatomic, strong) id<EBSimulationEngineProtocol> engine;
@property (nonatomic) double timeScale;
@property (nonatomic) double accumulatedSimMinutes;
@property (nonatomic) NSInteger lastPersistedSimHour;
@end

@implementation EBClockEntry
@end

@implementation EBClockService {
    id<EBBottleRepositoryProtocol> _repo;
    EBEventNarrator *_narrator;
    NSMutableDictionary<NSString *, EBClockEntry *> *_entries;
    CADisplayLink *_displayLink;
    CFTimeInterval _lastLinkTimestamp;
    double _pendingWallDelta;
    BOOL _running;
}

- (instancetype)initWithRepository:(id<EBBottleRepositoryProtocol>)repository narrator:(EBEventNarrator *)narrator {
    self = [super init];
    if (self) {
        _repo = repository;
        _narrator = narrator;
        _entries = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)dealloc {
    [_displayLink invalidate];
}

#pragma mark - Registration

- (void)registerRecord:(EBBottleRecord *)record engine:(id<EBSimulationEngineProtocol>)engine {
    EBClockEntry *entry = [[EBClockEntry alloc] init];
    entry.record = record;
    entry.engine = engine;
    entry.timeScale = MAX(0.0, record.timeScale);
    EBBottleSnapshot *snap = [engine currentSnapshot];
    entry.lastPersistedSimHour = snap ? (NSInteger)floor(snap.simTimeMinutes / 60.0) : -1;
    @synchronized (_entries) { _entries[record.bottleID] = entry; }
}

- (void)unregisterBottleID:(NSString *)bottleID {
    @synchronized (_entries) { [_entries removeObjectForKey:bottleID]; }
}

- (void)setTimeScale:(double)timeScale forBottleID:(NSString *)bottleID {
    @synchronized (_entries) {
        EBClockEntry *e = _entries[bottleID];
        if (e) { e.timeScale = MAX(0.0, timeScale); }
    }
}

- (double)timeScaleForBottleID:(NSString *)bottleID {
    @synchronized (_entries) { return _entries[bottleID].timeScale; }
}

#pragma mark - Foreground DisplayLink

- (void)start {
    if (_running) { return; }
    _running = YES;
    _lastLinkTimestamp = 0.0;
    _pendingWallDelta = 0.0;
    EBWeakDisplayLinkTarget *proxy = [[EBWeakDisplayLinkTarget alloc] init];
    proxy.target = self;
    proxy.action = @selector(onDisplayLink:);
    _displayLink = [CADisplayLink displayLinkWithTarget:proxy selector:@selector(onTick:)];
    [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)pause {
    _running = NO;
    [_displayLink invalidate];
    _displayLink = nil;
}

- (void)onDisplayLink:(CADisplayLink *)link {
    if (_lastLinkTimestamp <= 0.0) { _lastLinkTimestamp = link.timestamp; return; }
    CFTimeInterval dt = link.timestamp - _lastLinkTimestamp;
    _lastLinkTimestamp = link.timestamp;
    if (dt <= 0.0 || dt > 1.0) { return; }
    _pendingWallDelta += dt;
    if (_pendingWallDelta >= 0.1) {
        double wallDelta = _pendingWallDelta;
        _pendingWallDelta = 0.0;
        [self tickWithWallDelta:wallDelta completion:nil];
    }
}

- (void)persistHourlyIfNeededForEntry:(EBClockEntry *)entry
                             snapshot:(EBBottleSnapshot *)snapshot
                               events:(NSArray<EBEcoEvent *> *)events {
    if (!snapshot) { return; }
    NSInteger hour = (NSInteger)floor(snapshot.simTimeMinutes / 60.0);
    if (hour > entry.lastPersistedSimHour) {
        entry.lastPersistedSimHour = hour;
        [_repo appendHourlySnapshot:snapshot forBottleID:entry.record.bottleID simHour:hour error:nil];
    }
    if (events.count > 0) {
        [_repo appendEvents:events forBottleID:entry.record.bottleID error:nil];
    }
}

- (void)tickWithWallDelta:(NSTimeInterval)dt completion:(dispatch_block_t)completion {
    NSArray<EBClockEntry *> *snapshotList;
    @synchronized (_entries) { snapshotList = _entries.allValues; }
    if (snapshotList.count == 0) {
        if (completion) { completion(); }
        return;
    }

    dispatch_group_t group = dispatch_group_create();
    for (EBClockEntry *entry in snapshotList) {
        double simDeltaMinutes = (dt * entry.timeScale) / 60.0;
        entry.accumulatedSimMinutes += simDeltaMinutes;
        if (entry.accumulatedSimMinutes < 0.5 && entry.timeScale < 50.0) { continue; }
        double toAdvance = entry.accumulatedSimMinutes;
        entry.accumulatedSimMinutes = 0.0;
        if (toAdvance <= 0.0) { continue; }

        dispatch_group_enter(group);
        double maxStep = toAdvance > 120.0 ? 20.0 : 10.0;
        [entry.engine advanceMinutes:toAdvance maxStep:maxStep progress:nil
                          completion:^(EBBottleSnapshot *snap, NSArray<EBEcoEvent *> *events) {
            [self persistHourlyIfNeededForEntry:entry snapshot:snap events:events];
            dispatch_group_leave(group);
        }];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (completion) { completion(); }
    });
}

#pragma mark - Background / Offline Catch-up

- (void)handleDidEnterBackground {
    [self pause];
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    NSArray<EBClockEntry *> *list;
    @synchronized (_entries) { list = _entries.allValues; }
    for (EBClockEntry *entry in list) {
        NSData *state = [entry.engine serializeState];
        EBBottleSnapshot *snap = [entry.engine currentSnapshot];
        double simMin = snap ? snap.simTimeMinutes : entry.record.lastSimMinutes;
        if (state) {
            [_repo saveWorldState:state forBottleID:entry.record.bottleID simMinutes:simMin error:nil];
        }
        entry.record = [entry.record recordWithLastWallTimestamp:now lastSimMinutes:simMin];
        [_repo saveBottle:entry.record error:nil];
    }
}

- (void)handleWillEnterForeground {
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    NSArray<EBClockEntry *> *list;
    @synchronized (_entries) { list = _entries.allValues; }

    NSTimeInterval maxElapsed = 0.0;
    for (EBClockEntry *entry in list) {
        if (entry.record.lastWallTimestamp > 0.0) {
            maxElapsed = MAX(maxElapsed, now - entry.record.lastWallTimestamp);
        }
    }
    if (maxElapsed < 1.0) { [self start]; return; }

    [self catchUpWithWallSeconds:maxElapsed progress:nil completion:^(NSArray<EBOfflineSummary *> *summaries) {
        [[NSNotificationCenter defaultCenter] postNotificationName:EBClockDidFinishCatchUpNotification
                                                            object:self
                                                          userInfo:@{@"summaries": summaries}];
        [self start];
    }];
}

- (void)catchUpWithWallSeconds:(NSTimeInterval)seconds
                      progress:(void (^)(NSString *, double))progress
                    completion:(void (^)(NSArray<EBOfflineSummary *> *))completion {
    NSArray<EBClockEntry *> *list;
    @synchronized (_entries) { list = _entries.allValues; }
    if (list.count == 0 || seconds <= 0.0) {
        if (completion) { completion(@[]); }
        return;
    }

    NSMutableArray<EBOfflineSummary *> *summaries = [NSMutableArray array];
    dispatch_group_t group = dispatch_group_create();
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;

    for (EBClockEntry *entry in list) {
        double simMinutes = (seconds * entry.timeScale) / 60.0;
        if (simMinutes <= 0.0) { continue; }
        // Offline catch-up coarse step per GDD: 30 min up to 7 sim days, 60 min beyond
        double maxStep = (simMinutes > 7.0 * 1440.0) ? 60.0 : 30.0;

        dispatch_group_enter(group);
        [entry.engine advanceMinutes:simMinutes maxStep:maxStep progress:^(double fraction) {
            if (progress) { progress(entry.record.bottleID, fraction); }
        } completion:^(EBBottleSnapshot *snap, NSArray<EBEcoEvent *> *events) {
            [self persistHourlyIfNeededForEntry:entry snapshot:snap events:events];
            NSData *state = [entry.engine serializeState];
            if (state) {
                [self->_repo saveWorldState:state forBottleID:entry.record.bottleID
                                 simMinutes:snap.simTimeMinutes error:nil];
            }
            entry.record = [entry.record recordWithLastWallTimestamp:now lastSimMinutes:snap.simTimeMinutes];
            [self->_repo saveBottle:entry.record error:nil];

            NSMutableArray<NSString *> *lines = [NSMutableArray array];
            for (NSUInteger i = 0; i < MIN(events.count, (NSUInteger)5); ++i) {
                [lines addObject:[self->_narrator narrateEvent:events[i]]];
            }
            if (lines.count == 0 && snap) {
                [lines addObject:[NSString stringWithFormat:@"O2 %.1f%% · CO2 %.0f ppm · 湿度 %.0f%% · 温度 %.1f °C",
                                  snap.airO2Frac * 100.0, snap.airCO2ppm, snap.airRH * 100.0, snap.airTempC]];
            }
            NSString *headline = [self->_narrator headlineForOfflineMinutes:simMinutes eventCount:events.count];
            EBOfflineSummary *summary = [[EBOfflineSummary alloc] initWithBottleID:entry.record.bottleID
                                                                          headline:headline
                                                                elapsedWallSeconds:seconds
                                                                  simulatedMinutes:simMinutes
                                                                             lines:lines
                                                                            events:events
                                                                       endSnapshot:snap];
            @synchronized (summaries) { [summaries addObject:summary]; }
            dispatch_group_leave(group);
        }];
    }

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (completion) { completion([summaries copy]); }
    });
}

@end
