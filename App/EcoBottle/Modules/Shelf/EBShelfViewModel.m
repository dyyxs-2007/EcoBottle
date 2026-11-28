#import "EBShelfViewModel.h"

@implementation EBShelfPlantOption
- (instancetype)initWithIndex:(NSInteger)idx name:(NSString *)name eligible:(BOOL)eligible summary:(NSString *)summary {
    self = [super init];
    if (self) {
        _plantIndex = idx;
        _plantName = [name copy];
        _eligibleForHarvest = eligible;
        _biomassSummary = [summary copy];
    }
    return self;
}
@end

@implementation EBShelfBottleItem
- (instancetype)initWithBottleID:(NSString *)bid name:(NSString *)name days:(double)days timeScale:(double)scale options:(NSArray<EBShelfPlantOption *> *)options {
    self = [super init];
    if (self) {
        _bottleID = [bid copy];
        _name = [name copy];
        _survivalDays = days;
        _timeScale = scale;
        _plantOptions = [options copy];
    }
    return self;
}
@end

@implementation EBShelfViewModel {
    id<EBBottleStoreProtocol> _store;
    EBSpeciesRepository *_species;
}

- (instancetype)initWithBottleStore:(id<EBBottleStoreProtocol>)store
                  speciesRepository:(EBSpeciesRepository *)species {
    self = [super init];
    if (self) {
        _store = store;
        _species = species;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onStoreChanged:)
                                                     name:EBBottleStoreDidChangeNotification object:nil];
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

- (void)reload {
    NSArray<EBBottleRecord *> *recs = [_store shelfBottles];
    NSMutableArray<EBShelfBottleItem *> *out = [NSMutableArray arrayWithCapacity:recs.count];
    for (EBBottleRecord *rec in recs) {
        id<EBSimulationEngineProtocol> eng = [_store engineForBottleID:rec.bottleID];
        EBBottleSnapshot *snap = [eng currentSnapshot];
        double days = snap ? (snap.simTimeMinutes / 1440.0) : (rec.lastSimMinutes / 1440.0);

        NSMutableArray<EBShelfPlantOption *> *opts = [NSMutableArray array];
        for (NSInteger i = 0; i < (NSInteger)snap.plants.count; ++i) {
            EBPlantSnapshot *p = snap.plants[i];
            EBPlantSpecies *sp = [_species plantSpeciesWithCode:p.speciesIndex];
            BOOL eligible = (p.alive != 0) && ((p.leafGC + p.stemGC) >= 0.05);
            NSString *sum = [NSString stringWithFormat:@"叶茎碳 %.2f gC · 健康 %.0f%%", p.leafGC + p.stemGC, p.health * 100.0];
            [opts addObject:[[EBShelfPlantOption alloc] initWithIndex:i
                                                                  name:sp.nameZH ?: @"植物"
                                                              eligible:eligible
                                                               summary:sum]];
        }
        [out addObject:[[EBShelfBottleItem alloc] initWithBottleID:rec.bottleID
                                                              name:rec.name
                                                              days:days
                                                         timeScale:rec.timeScale
                                                           options:opts]];
    }
    _items = [out copy];

    NSDictionary<NSNumber *, NSNumber *> *inv = [_store cuttingInventory];
    if (inv.count == 0) {
        _cuttingInventorySummary = @"插穗与孢子袋：暂无存货";
    } else {
        NSMutableArray *parts = [NSMutableArray array];
        for (NSNumber *code in inv) {
            EBPlantSpecies *sp = [_species plantSpeciesWithCode:code.integerValue];
            [parts addObject:[NSString stringWithFormat:@"%@×%@", sp.nameZH ?: @"植物", inv[code]]];
        }
        _cuttingInventorySummary = [NSString stringWithFormat:@"已采插穗/孢子：%@", [parts componentsJoinedByString:@"、"]];
    }

    if (_onUpdate) { _onUpdate(); }
}

- (BOOL)harvestCuttingFromBottleID:(NSString *)bottleID plantIndex:(NSInteger)plantIndex error:(NSError **)error {
    BOOL ok = [_store harvestCuttingFromBottleID:bottleID plantIndex:plantIndex error:error];
    [self reload];
    return ok;
}

@end
