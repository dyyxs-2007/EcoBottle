#import "EBBottleStore.h"
#import "EBSimulationEngine.h"

NSNotificationName const EBBottleStoreDidChangeNotification = @"EBBottleStoreDidChangeNotification";
double const kEBShelfMilestoneSimDays = 7.0;

static NSString *const kEBUlockedSpeciesKey = @"com.ecobottle.codex.unlocked";
static NSString *const kEBCuttingInventoryKey = @"com.ecobottle.inventory.cuttings";
static NSString *const kEBDeskSlotMapKey = @"com.ecobottle.desk.slotMap";

@implementation EBBottleStore {
    id<EBBottleRepositoryProtocol> _repo;
    EBSpeciesRepository *_species;
    id<EBClockProtocol> _clock;
    NSUserDefaults *_defaults;
    NSMutableDictionary<NSString *, EBSimulationEngine *> *_engines;
    NSMutableDictionary<NSString *, EBBottleRecord *> *_records;
    BOOL _bootstrapped;
}

- (instancetype)initWithRepository:(id<EBBottleRepositoryProtocol>)repository
                           species:(EBSpeciesRepository *)species
                             clock:(id<EBClockProtocol>)clock
                      userDefaults:(NSUserDefaults *)userDefaults {
    self = [super init];
    if (self) {
        _repo = repository;
        _species = species;
        _clock = clock;
        _defaults = userDefaults ?: [NSUserDefaults standardUserDefaults];
        _engines = [NSMutableDictionary dictionary];
        _records = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)postChange {
    dispatch_block_t block = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:EBBottleStoreDidChangeNotification object:self];
    };
    if ([NSThread isMainThread]) { block(); }
    else { dispatch_async(dispatch_get_main_queue(), block); }
}

- (void)bootstrapIfNeeded {
    @synchronized (self) {
        if (_bootstrapped) { return; }
        _bootstrapped = YES;

        NSArray<EBBottleRecord *> *existing = [_repo fetchAllBottles:nil] ?: @[];
        if (existing.count == 0) {
            EBBottleConfig *starter = [EBBottleConfig presetNamed:@"A"];
            [self createBottleWithName:@"窗畔一号 · 示范瓶" config:starter seed:2026 deskSlot:0 error:nil];
        } else {
            for (EBBottleRecord *rec in existing) {
                EBSimulationEngine *eng = [[EBSimulationEngine alloc] initWithSpeciesRepository:_species engineID:rec.bottleID];
                NSData *blob = [_repo loadWorldStateForBottleID:rec.bottleID error:nil];
                BOOL loaded = blob ? [eng restoreFromSerializedState:blob config:rec.config error:nil] : NO;
                if (!loaded) {
                    [eng startWithConfig:rec.config seed:rec.seed error:nil];
                }
                _engines[rec.bottleID] = eng;
                _records[rec.bottleID] = rec;
                [self unlockSpeciesFromConfig:rec.config];
                [_clock registerRecord:rec engine:eng];
            }
        }
        [_clock start];
    }
}

- (void)unlockSpeciesFromConfig:(EBBottleConfig *)config {
    NSMutableSet<NSString *> *set = [NSMutableSet setWithArray:[_defaults arrayForKey:kEBUlockedSpeciesKey] ?: @[]];
    for (EBPlantPlacement *p in config.plants) {
        [set addObject:@(p.speciesCode).stringValue];
    }
    if (config.initSpringtails > 0) { [set addObject:@"animal_0"]; }
    if (config.initIsopods > 0) { [set addObject:@"animal_1"]; }
    [_defaults setObject:set.allObjects forKey:kEBUlockedSpeciesKey];
}

- (NSArray<EBBottleRecord *> *)allBottles {
    @synchronized (self) {
        if (_bootstrapped && _records.count > 0) {
            return [_records.allValues copy];
        }
        NSArray<EBBottleRecord *> *fetched = [_repo fetchAllBottles:nil];
        if (fetched) {
            for (EBBottleRecord *r in fetched) { _records[r.bottleID] = r; }
            return fetched;
        }
        return _records.allValues;
    }
}

- (NSArray<EBBottleRecord *> *)deskBottles {
    NSMutableArray *out = [NSMutableArray array];
    for (EBBottleRecord *r in [self allBottles]) {
        if (r.location == EBBottleLocationDesk) { [out addObject:r]; }
    }
    [out sortUsingComparator:^NSComparisonResult(EBBottleRecord *a, EBBottleRecord *b) {
        NSInteger sa = [self deskSlotForBottleID:a.bottleID];
        NSInteger sb = [self deskSlotForBottleID:b.bottleID];
        return sa < sb ? NSOrderedAscending : (sa > sb ? NSOrderedDescending : NSOrderedSame);
    }];
    return out;
}

- (NSArray<EBBottleRecord *> *)shelfBottles {
    NSMutableArray *out = [NSMutableArray array];
    for (EBBottleRecord *r in [self allBottles]) {
        if (r.location == EBBottleLocationShelf) { [out addObject:r]; }
    }
    return out;
}

- (EBBottleRecord *)recordForBottleID:(NSString *)bottleID {
    if (!bottleID) { return nil; }
    @synchronized (self) {
        EBBottleRecord *cached = _records[bottleID];
        if (cached) { return cached; }
        EBBottleRecord *fresh = [_repo fetchBottleWithID:bottleID error:nil];
        if (fresh) { _records[bottleID] = fresh; return fresh; }
        return nil;
    }
}

- (id<EBSimulationEngineProtocol>)engineForBottleID:(NSString *)bottleID {
    @synchronized (self) {
        return _engines[bottleID];
    }
}

- (NSInteger)deskSlotForBottleID:(NSString *)bottleID {
    NSDictionary<NSString *, NSNumber *> *map = [_defaults dictionaryForKey:kEBDeskSlotMapKey];
    NSNumber *n = map[bottleID];
    if (n) { return MAX(0, MIN(4, n.integerValue)); }
    EBBottleRecord *rec = [self recordForBottleID:bottleID];
    if (rec) {
        switch (rec.config.lightPos) {
            case EBLightWindowIndirect: return 0;
            case EBLightGrowLamp: return 1;
            case EBLightWindowDirect: return 2;
            case EBLightShaded: return 4;
            default: break;
        }
    }
    return 0;
}

- (EBBottleRecord *)bottleAtDeskSlot:(NSInteger)slot {
    for (EBBottleRecord *r in [self deskBottles]) {
        if ([self deskSlotForBottleID:r.bottleID] == slot) { return r; }
    }
    return nil;
}

- (NSInteger)firstFreeDeskSlot {
    for (NSInteger s = 0; s < 5; ++s) {
        if (![self bottleAtDeskSlot:s]) { return s; }
    }
    return 0;
}

- (void)assignDeskSlot:(NSInteger)slot forBottleID:(NSString *)bottleID {
    NSMutableDictionary *map = [([_defaults dictionaryForKey:kEBDeskSlotMapKey] ?: @{}) mutableCopy];
    map[bottleID] = @(MAX(0, MIN(4, slot)));
    [_defaults setObject:map forKey:kEBDeskSlotMapKey];
}

- (EBBottleRecord *)createBottleWithName:(NSString *)name
                                  config:(EBBottleConfig *)config
                                    seed:(uint64_t)seed
                                deskSlot:(NSInteger)deskSlot
                                   error:(NSError **)error {
    @synchronized (self) {
        NSInteger slot = (deskSlot >= 0 && deskSlot < 5 && ![self bottleAtDeskSlot:deskSlot])
                       ? deskSlot : [self firstFreeDeskSlot];
        NSString *bid = [[NSUUID UUID] UUIDString];
        EBSimulationEngine *eng = [[EBSimulationEngine alloc] initWithSpeciesRepository:_species engineID:bid];
        if (![eng startWithConfig:config seed:seed error:error]) { return nil; }

        NSTimeInterval now = [NSDate date].timeIntervalSince1970;
        EBBottleRecord *rec = [[EBBottleRecord alloc] initWithBottleID:bid
                                                                  name:name.length > 0 ? name : @"未命名生态瓶"
                                                              location:EBBottleLocationDesk
                                                             timeScale:24.0
                                                                  seed:seed
                                                          paramVersion:1
                                                             createdAt:now
                                                     lastWallTimestamp:now
                                                        lastSimMinutes:0.0
                                                                config:config];
        if (![_repo saveBottle:rec error:error]) { return nil; }
        NSData *state = [eng serializeState];
        if (state && ![_repo saveWorldState:state forBottleID:bid simMinutes:0.0 error:error]) { return nil; }
        EBBottleSnapshot *snap0 = [eng currentSnapshot];
        if (snap0) { [_repo appendHourlySnapshot:snap0 forBottleID:bid simHour:0 error:nil]; }

        _engines[bid] = eng;
        _records[bid] = rec;
        [self assignDeskSlot:slot forBottleID:bid];
        [self unlockSpeciesFromConfig:config];
        [_clock registerRecord:rec engine:eng];
        [_clock start];
        [self postChange];
        return rec;
    }
}

- (BOOL)moveBottleToShelf:(NSString *)bottleID error:(NSError **)error {
    @synchronized (self) {
        EBBottleRecord *rec = [self recordForBottleID:bottleID];
        if (!rec) { return NO; }
        EBSimulationEngine *eng = _engines[bottleID];
        EBBottleSnapshot *snap = [eng currentSnapshot];
        double simMin = snap ? snap.simTimeMinutes : rec.lastSimMinutes;
        EBBottleRecord *updated = [[rec recordWithLastWallTimestamp:[NSDate date].timeIntervalSince1970
                                                     lastSimMinutes:simMin]
                                   recordWithLocation:EBBottleLocationShelf
                                   timeScale:1.0];
        if (![_repo saveBottle:updated error:error]) { return NO; }
        NSData *state = [eng serializeState];
        if (state) { [_repo saveWorldState:state forBottleID:bottleID simMinutes:simMin error:nil]; }
        _records[bottleID] = updated;
        [_clock setTimeScale:1.0 forBottleID:bottleID];
        [self postChange];
        return YES;
    }
}

- (BOOL)deleteBottleWithID:(NSString *)bottleID error:(NSError **)error {
    @synchronized (self) {
        [_clock unregisterBottleID:bottleID];
        [_engines removeObjectForKey:bottleID];
        [_records removeObjectForKey:bottleID];
        NSMutableDictionary *map = [([_defaults dictionaryForKey:kEBDeskSlotMapKey] ?: @{}) mutableCopy];
        [map removeObjectForKey:bottleID];
        [_defaults setObject:map forKey:kEBDeskSlotMapKey];
        BOOL ok = [_repo deleteBottleWithID:bottleID error:error];
        [self postChange];
        return ok;
    }
}

- (BOOL)harvestCuttingFromBottleID:(NSString *)bottleID
                        plantIndex:(NSInteger)plantIndex
                             error:(NSError **)error {
    @synchronized (self) {
        EBSimulationEngine *eng = _engines[bottleID];
        if (!eng) { return NO; }
        NSInteger speciesCode = 0;
        double carbonG = 0.0;
        if (![eng harvestCuttingFromPlantIndex:plantIndex
                                      fraction:0.25
                          harvestedSpeciesCode:&speciesCode
                              harvestedCarbonG:&carbonG
                                         error:error]) {
            return NO;
        }
        NSData *state = [eng serializeState];
        EBBottleSnapshot *snap = [eng currentSnapshot];
        if (state && snap) {
            [_repo saveWorldState:state forBottleID:bottleID simMinutes:snap.simTimeMinutes error:nil];
        }
        NSMutableDictionary *inv = [([_defaults dictionaryForKey:kEBCuttingInventoryKey] ?: @{}) mutableCopy];
        NSString *key = @(speciesCode).stringValue;
        inv[key] = @([inv[key] integerValue] + 1);
        [_defaults setObject:inv forKey:kEBCuttingInventoryKey];
        [self postChange];
        return YES;
    }
}

- (NSSet<NSNumber *> *)unlockedSpeciesCodes {
    NSArray<NSString *> *raw = [_defaults arrayForKey:kEBUlockedSpeciesKey] ?: @[];
    NSMutableSet<NSNumber *> *out = [NSMutableSet set];
    for (NSString *s in raw) {
        if ([s hasPrefix:@"animal_"]) { continue; }
        [out addObject:@(s.integerValue)];
    }
    return out;
}

- (NSDictionary<NSNumber *, NSNumber *> *)cuttingInventory {
    NSDictionary<NSString *, NSNumber *> *raw = [_defaults dictionaryForKey:kEBCuttingInventoryKey] ?: @{};
    NSMutableDictionary<NSNumber *, NSNumber *> *out = [NSMutableDictionary dictionary];
    for (NSString *k in raw) {
        NSInteger count = raw[k].integerValue;
        if (count > 0) { out[@(k.integerValue)] = @(count); }
    }
    return out;
}

- (BOOL)consumeCuttingForSpeciesCode:(NSInteger)speciesCode {
    @synchronized (self) {
        NSMutableDictionary *inv = [([_defaults dictionaryForKey:kEBCuttingInventoryKey] ?: @{}) mutableCopy];
        NSString *key = @(speciesCode).stringValue;
        NSInteger count = [inv[key] integerValue];
        if (count <= 0) { return NO; }
        if (count == 1) { [inv removeObjectForKey:key]; }
        else { inv[key] = @(count - 1); }
        [_defaults setObject:inv forKey:kEBCuttingInventoryKey];
        [self postChange];
        return YES;
    }
}

@end
