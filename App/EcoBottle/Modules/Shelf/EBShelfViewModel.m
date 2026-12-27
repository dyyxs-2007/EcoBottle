#import "EBShelfViewModel.h"

@implementation EBShelfPlantOption
- (instancetype)initWithIndex:(NSInteger)idx speciesCode:(NSInteger)speciesCode name:(NSString *)name eligible:(BOOL)eligible summary:(NSString *)summary {
    self = [super init];
    if (self) {
        _plantIndex = idx;
        _speciesCode = speciesCode;
        _plantName = [name copy];
        _eligibleForHarvest = eligible;
        _biomassSummary = [summary copy];
    }
    return self;
}
@end

@implementation EBShelfBottleItem
- (instancetype)initWithBottleID:(NSString *)bid
                            name:(NSString *)name
                            days:(double)days
                       timeScale:(double)scale
                      generation:(NSInteger)generation
                      pureSealed:(BOOL)pureSealed
                         volumeL:(double)volumeL
                          status:(EBBottleStatus)status
                          config:(EBBottleConfig *)config
                        snapshot:(nullable EBBottleSnapshot *)snapshot
              uniqueSpeciesCodes:(NSArray<NSNumber *> *)uniqueSpeciesCodes
                         options:(NSArray<EBShelfPlantOption *> *)options {
    self = [super init];
    if (self) {
        _bottleID = [bid copy];
        _name = [name copy];
        _survivalDays = days;
        _timeScale = scale;
        _generation = generation;
        _isPureSealed = pureSealed;
        _volumeL = volumeL;
        _status = status;
        _config = config;
        _snapshot = snapshot;
        _uniqueSpeciesCodes = [uniqueSpeciesCodes copy];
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
        NSMutableArray<NSNumber *> *uniqueCodes = [NSMutableArray array];
        NSMutableSet<NSNumber *> *seenCodes = [NSMutableSet set];
        for (NSInteger i = 0; i < (NSInteger)snap.plants.count; ++i) {
            EBPlantSnapshot *p = snap.plants[i];
            if (![seenCodes containsObject:@(p.speciesIndex)]) {
                [seenCodes addObject:@(p.speciesIndex)];
                [uniqueCodes addObject:@(p.speciesIndex)];
            }
            EBPlantSpecies *sp = [_species plantSpeciesWithCode:p.speciesIndex];
            BOOL eligible = (p.alive != 0) && ((p.leafGC + p.stemGC) >= 0.05);
            NSString *sum = [NSString stringWithFormat:@"叶茎碳 %.2f gC · 健康 %.0f%%", p.leafGC + p.stemGC, p.health * 100.0];
            [opts addObject:[[EBShelfPlantOption alloc] initWithIndex:i
                                                          speciesCode:p.speciesIndex
                                                                 name:sp.nameZH ?: @"植物"
                                                             eligible:eligible
                                                              summary:sum]];
        }
        EBBottleConfig *cfg = rec.config ?: [EBBottleConfig presetNamed:@"A"];
        [out addObject:[[EBShelfBottleItem alloc] initWithBottleID:rec.bottleID
                                                              name:rec.name
                                                              days:days
                                                         timeScale:rec.timeScale
                                                        generation:[_store generationForBottleID:rec.bottleID]
                                                        pureSealed:([_store interventionCountForBottleID:rec.bottleID] == 0)
                                                           volumeL:cfg.volumeL
                                                            status:(snap ? snap.status : EBBottleStatusHealthy)
                                                            config:cfg
                                                          snapshot:snap
                                                uniqueSpeciesCodes:uniqueCodes
                                                           options:opts]];
    }
    _items = [out copy];

    NSDictionary<NSNumber *, NSNumber *> *inv = [_store cuttingInventory];
    if (inv.count == 0) {
        _cuttingInventorySummary = @"尚无插穗存货 · 轻点下方标本进入观察页采集，子瓶享储糖 +75% 与 F1 继承";
    } else {
        NSMutableArray *parts = [NSMutableArray array];
        for (NSNumber *code in inv) {
            EBPlantSpecies *sp = [_species plantSpeciesWithCode:code.integerValue];
            [parts addObject:[NSString stringWithFormat:@"%@×%@", sp.nameZH ?: @"植物", inv[code]]];
        }
        _cuttingInventorySummary = [NSString stringWithFormat:@"已采驯化插穗：%@ · 造瓶栽种享 +75%% 储糖及世代继承", [parts componentsJoinedByString:@"、"]];
    }

    if (_onUpdate) { _onUpdate(); }
}

- (BOOL)harvestCuttingFromBottleID:(NSString *)bottleID plantIndex:(NSInteger)plantIndex error:(NSError **)error {
    BOOL ok = [_store harvestCuttingFromBottleID:bottleID plantIndex:plantIndex error:error];
    [self reload];
    return ok;
}

@end
