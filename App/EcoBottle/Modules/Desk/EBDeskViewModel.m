#import "EBDeskViewModel.h"
#import "EBOfflineSummary.h"
#import <QuartzCore/QuartzCore.h>

@implementation EBDeskSlotItem
- (instancetype)initWithSlot:(NSInteger)slot
                       title:(NSString *)title
                    subtitle:(NSString *)subtitle
                    lightPos:(EBLightPosition)lightPos
                   intensity:(double)intensity
                      record:(EBBottleRecord *)record
                  snapshot:(EBBottleSnapshot *)snapshot
                generation:(NSInteger)generation
                pureSealed:(BOOL)pureSealed
             interventions:(NSInteger)interventions {
    self = [super init];
    if (self) {
        _slotIndex = slot;
        _zoneTitle = [title copy];
        _zoneSubtitle = [subtitle copy];
        _lightPos = lightPos;
        _defaultLightIntensityUmol = intensity;
        _record = record;
        _snapshot = snapshot;
        _generation = generation;
        _isPureSealed = pureSealed;
        _interventionCount = interventions;
    }
    return self;
}
@end

@interface EBDeskViewModel () <EBSimulationObserver>
@end

@implementation EBDeskViewModel {
    id<EBBottleStoreProtocol> _store;
    id<EBClockProtocol> _clock;
    NSMutableSet<NSString *> *_observedBottleIDs;
    CFTimeInterval _lastTickNotifyTime;
}

- (instancetype)initWithBottleStore:(id<EBBottleStoreProtocol>)bottleStore
                              clock:(id<EBClockProtocol>)clock {
    self = [super init];
    if (self) {
        _store = bottleStore;
        _clock = clock;
        _observedBottleIDs = [NSMutableSet set];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onStoreChanged:)
                                                     name:EBBottleStoreDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onCatchUpFinished:)
                                                     name:EBClockDidFinishCatchUpNotification
                                                   object:nil];
        [self reload];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)onStoreChanged:(NSNotification *)note {
    [self reload];
}

- (void)onCatchUpFinished:(NSNotification *)note {
    NSArray<EBOfflineSummary *> *summaries = note.userInfo[@"summaries"];
    EBOfflineSummary *meaningful = nil;
    for (EBOfflineSummary *s in summaries) {
        if (s.simulatedMinutes >= 60.0 || s.events.count > 0) {
            meaningful = s;
            break;
        }
    }
    if (!meaningful) {
        _catchUpBannerText = nil;
        [self reload];
        return;
    }

    if (meaningful.simulatedMinutes >= 1440.0) {
        double days = meaningful.simulatedMinutes / 1440.0;
        _catchUpBannerText = (meaningful.events.count > 0)
            ? [NSString stringWithFormat:@"离线 %.1f 天 · 记录 %lu 项生态变化", days, (unsigned long)meaningful.events.count]
            : [NSString stringWithFormat:@"离线 %.1f 天 · 瓶内生态持续演化", days];
    } else {
        double hrs = meaningful.simulatedMinutes / 60.0;
        _catchUpBannerText = (meaningful.events.count > 0)
            ? [NSString stringWithFormat:@"离线 %.1f 小时 · 记录 %lu 项生态变化", hrs, (unsigned long)meaningful.events.count]
            : [NSString stringWithFormat:@"离线 %.1f 小时 · 瓶内生态平稳演化", hrs];
    }
    [self reload];
}

- (void)dismissCatchUpBanner {
    _catchUpBannerText = nil;
    if (_onUpdate) { _onUpdate(); }
}

- (void)reload {
    NSArray *slotSpecs = @[
        @{@"title": @"窗边散射区", @"sub": @"柔和自然日光 · 昼夜波动小", @"pos": @(EBLightWindowIndirect), @"umol": @(120.0)},
        @{@"title": @"桌面植物灯", @"sub": @"12h 规律光期 · 光合最稳健", @"pos": @(EBLightGrowLamp), @"umol": @(150.0)},
        @{@"title": @"南向窗台直晒", @"sub": @"正午强晒 · 极易引发温室过热", @"pos": @(EBLightWindowDirect), @"umol": @(320.0)},
        @{@"title": @"书架侧光位", @"sub": @"中等偏暗 · 适合喜阴苔藓与蕨类", @"pos": @(EBLightWindowIndirect), @"umol": @(85.0)},
        @{@"title": @"背光角落", @"sub": @"低光微凉 · 高湿需足量跳虫防霉", @"pos": @(EBLightShaded), @"umol": @(45.0)},
    ];

    NSMutableArray<EBDeskSlotItem *> *items = [NSMutableArray arrayWithCapacity:slotSpecs.count];
    for (NSInteger i = 0; i < (NSInteger)slotSpecs.count; ++i) {
        NSDictionary *spec = slotSpecs[i];
        EBBottleRecord *rec = [_store bottleAtDeskSlot:i];
        EBBottleSnapshot *snap = nil;
        if (rec) {
            id<EBSimulationEngineProtocol> eng = [_store engineForBottleID:rec.bottleID];
            if (eng) {
                if (![_observedBottleIDs containsObject:rec.bottleID]) {
                    [eng addObserver:self];
                    [_observedBottleIDs addObject:rec.bottleID];
                }
                snap = [eng currentSnapshot];
                if (snap) {
                    [_store evaluateProgressionWithSnapshot:snap bottleID:rec.bottleID];
                }
            }
        }
        NSInteger gen = rec ? [_store generationForBottleID:rec.bottleID] : 0;
        NSInteger interv = rec ? [_store interventionCountForBottleID:rec.bottleID] : 0;
        EBDeskSlotItem *item = [[EBDeskSlotItem alloc] initWithSlot:i
                                                              title:spec[@"title"]
                                                           subtitle:spec[@"sub"]
                                                           lightPos:[spec[@"pos"] integerValue]
                                                          intensity:[spec[@"umol"] doubleValue]
                                                             record:rec
                                                           snapshot:snap
                                                         generation:gen
                                                         pureSealed:(interv == 0)
                                                      interventions:interv];
        [items addObject:item];
    }
    _slots = [items copy];
    _shelfBottleCount = [_store shelfBottles].count;
    _labContractsSummary = [_store labContractsSummary];
    if (_onUpdate) { _onUpdate(); }
}

- (NSString *)statusTitleForSnapshot:(EBBottleSnapshot *)snapshot {
    if (!snapshot) { return @"待校准"; }
    switch (snapshot.status) {
        case EBBottleStatusHealthy: return @"稳态中";
        case EBBottleStatusWarning: return @"轻度预警";
        case EBBottleStatusEndangered: return @"濒危";
        case EBBottleStatusCollapsed: return @"已崩溃";
        default: return @"观察中";
    }
}

#pragma mark - EBSimulationObserver

- (void)simulationEngine:(id<EBSimulationEngineProtocol>)engine
      didProduceSnapshot:(EBBottleSnapshot *)snapshot
                  events:(NSArray<EBEcoEvent *> *)events {
    if (_slots.count > 0) {
        NSMutableArray<EBDeskSlotItem *> *updated = [_slots mutableCopy];
        for (NSUInteger i = 0; i < updated.count; ++i) {
            EBDeskSlotItem *it = updated[i];
            if (it.record && [_store engineForBottleID:it.record.bottleID] == engine) {
                [_store evaluateProgressionWithSnapshot:snapshot bottleID:it.record.bottleID];
                NSInteger gen = [_store generationForBottleID:it.record.bottleID];
                NSInteger interv = [_store interventionCountForBottleID:it.record.bottleID];
                updated[i] = [[EBDeskSlotItem alloc] initWithSlot:it.slotIndex
                                                            title:it.zoneTitle
                                                         subtitle:it.zoneSubtitle
                                                         lightPos:it.lightPos
                                                        intensity:it.defaultLightIntensityUmol
                                                           record:it.record
                                                         snapshot:snapshot
                                                       generation:gen
                                                       pureSealed:(interv == 0)
                                                    interventions:interv];
            }
        }
        _slots = [updated copy];
    }
    CFTimeInterval now = CACurrentMediaTime();
    if (now - _lastTickNotifyTime >= 0.5 || events.count > 0) {
        _lastTickNotifyTime = now;
        if (_onUpdate) { _onUpdate(); }
    }
}

@end
