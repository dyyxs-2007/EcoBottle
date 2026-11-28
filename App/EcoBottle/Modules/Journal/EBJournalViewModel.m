#import "EBJournalViewModel.h"

@implementation EBJournalDaySection
- (instancetype)initWithDay:(NSInteger)day header:(NSString *)header badge:(NSString *)badge entries:(NSArray<NSString *> *)entries {
    self = [super init];
    if (self) {
        _dayNumber = day;
        _dayHeaderTitle = [header copy];
        _dailyTelemetryBadge = [badge copy];
        _narratedEntries = [entries copy];
    }
    return self;
}
@end

@implementation EBJournalViewModel {
    id<EBBottleRepositoryProtocol> _repo;
    EBEventNarrator *_narrator;
}

- (instancetype)initWithBottleID:(NSString *)bottleID
                      repository:(id<EBBottleRepositoryProtocol>)repo
                        narrator:(EBEventNarrator *)narrator {
    self = [super init];
    if (self) {
        _bottleID = [bottleID copy];
        _repo = repo;
        _narrator = narrator;
        [self reload];
    }
    return self;
}

- (void)reload {
    NSArray<EBEcoEvent *> *events = [_repo fetchEventsForBottleID:_bottleID limit:256 error:nil] ?: @[];
    NSArray<EBBottleSnapshot *> *snaps = [_repo fetchHourlySnapshotsForBottleID:_bottleID limit:720 error:nil] ?: @[];

    // Index representative snapshot per simulated day (1-indexed)
    NSMutableDictionary<NSNumber *, EBBottleSnapshot *> *daySnapMap = [NSMutableDictionary dictionary];
    for (EBBottleSnapshot *s in snaps) {
        NSInteger day = (NSInteger)floor(s.simTimeMinutes / 1440.0) + 1;
        daySnapMap[@(day)] = s;
    }

    NSMutableDictionary<NSNumber *, NSMutableArray<NSString *> *> *dayEntries = [NSMutableDictionary dictionary];
    NSMutableSet<NSNumber *> *allDays = [NSMutableSet setWithArray:daySnapMap.allKeys];

    for (EBEcoEvent *ev in events) {
        NSInteger day = (NSInteger)floor(ev.simTimeMinutes / 1440.0) + 1;
        [allDays addObject:@(day)];
        NSMutableArray<NSString *> *list = dayEntries[@(day)];
        if (!list) { list = [NSMutableArray array]; dayEntries[@(day)] = list; }

        NSMutableArray<NSString *> *fluxes = [NSMutableArray array];
        for (NSNumber *fid in ev.dominantFluxIDs) {
            if (fid.integerValue > 0) {
                [fluxes addObject:[_narrator fluxDisplayName:fid.integerValue]];
            }
        }
        NSString *line = [_narrator narrateEvent:ev];
        if (fluxes.count > 0) {
            line = [NSString stringWithFormat:@"%@\n[主导通量：%@]", line, [fluxes componentsJoinedByString:@" · "]];
        }
        [list addObject:line];
    }

    NSArray<NSNumber *> *sortedDays = [allDays.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        return [b compare:a]; // newest day first
    }];

    NSMutableArray<EBJournalDaySection *> *sections = [NSMutableArray arrayWithCapacity:sortedDays.count];
    for (NSNumber *d in sortedDays) {
        EBBottleSnapshot *s = daySnapMap[d];
        NSString *badge = s
            ? [NSString stringWithFormat:@"当日留影：O2 %.1f%% · %.1f °C · RH %.0f%% · 活株 %ld/%ld",
               s.airO2Frac * 100.0, s.airTempC, s.airRH * 100.0, (long)s.livingPlantCount, (long)s.plantCount]
            : @"当日暂无整点快照";
        NSArray *entries = dayEntries[d] ?: @[@"生态瓶平稳呼吸中，未触发异常事件。"];
        EBJournalDaySection *sec = [[EBJournalDaySection alloc] initWithDay:d.integerValue
                                                                     header:[NSString stringWithFormat:@"第 %ld 天", (long)d.integerValue]
                                                                      badge:badge
                                                                    entries:entries];
        [sections addObject:sec];
    }
    _sections = [sections copy];
}

@end
