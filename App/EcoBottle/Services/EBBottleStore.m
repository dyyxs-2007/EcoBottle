#import "EBBottleStore.h"
#import "EBSimulationEngine.h"

NSNotificationName const EBBottleStoreDidChangeNotification = @"EBBottleStoreDidChangeNotification";
double const kEBShelfMilestoneSimDays = 7.0;

static NSString *const kEBUlockedSpeciesKey = @"com.ecobottle.codex.unlocked";
static NSString *const kEBCuttingInventoryKey = @"com.ecobottle.inventory.cuttings";
static NSString *const kEBCuttingMetaKey = @"com.ecobottle.inventory.cuttingMeta";
static NSString *const kEBBottleMetaKey = @"com.ecobottle.bottle.lineageMeta";
static NSString *const kEBProgressionStatsKey = @"com.ecobottle.progression.stats";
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
        [self ensureStarterSpeciesUnlocked];
        [self evaluateProgressionWithSnapshot:nil bottleID:nil];
        [_clock start];
    }
}

- (void)ensureStarterSpeciesUnlocked {
    NSMutableSet<NSString *> *set = [NSMutableSet setWithArray:[_defaults arrayForKey:kEBUlockedSpeciesKey] ?: @[]];
    [set addObjectsFromArray:@[@"0", @"1", @"6", @"7", @"animal_0"]];
    [_defaults setObject:set.allObjects forKey:kEBUlockedSpeciesKey];
}

- (NSMutableDictionary *)mutableStats {
    return [([_defaults dictionaryForKey:kEBProgressionStatsKey] ?: @{}) mutableCopy];
}

- (NSMutableDictionary *)mutableBottleMeta {
    return [([_defaults dictionaryForKey:kEBBottleMetaKey] ?: @{}) mutableCopy];
}

- (void)unlockSpeciesFromConfig:(EBBottleConfig *)config {
    NSMutableSet<NSString *> *set = [NSMutableSet setWithArray:[_defaults arrayForKey:kEBUlockedSpeciesKey] ?: @[]];
    [set addObjectsFromArray:@[@"0", @"1", @"6", @"7", @"animal_0"]];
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
        NSMutableDictionary *stats = [self mutableStats];
        stats[@"createdBottleCount"] = @([stats[@"createdBottleCount"] integerValue] + 1);
        [_defaults setObject:stats forKey:kEBProgressionStatsKey];
        [self evaluateProgressionWithSnapshot:snap0 bottleID:bid];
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
        NSMutableDictionary *stats = [self mutableStats];
        stats[@"shelfCount"] = @(MAX([stats[@"shelfCount"] integerValue] + 1, (NSInteger)[self shelfBottles].count));
        [_defaults setObject:stats forKey:kEBProgressionStatsKey];
        [self evaluateProgressionWithSnapshot:snap bottleID:bottleID];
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

        EBBottleRecord *mother = [self recordForBottleID:bottleID];
        NSMutableDictionary *cMeta = [([_defaults dictionaryForKey:kEBCuttingMetaKey] ?: @{}) mutableCopy];
        cMeta[key] = @{
            @"motherName": mother.name ?: @"标本架母瓶",
            @"motherGeneration": @([self generationForBottleID:bottleID]),
        };
        [_defaults setObject:cMeta forKey:kEBCuttingMetaKey];

        NSMutableDictionary *stats = [self mutableStats];
        stats[@"harvestCount"] = @([stats[@"harvestCount"] integerValue] + 1);
        [_defaults setObject:stats forKey:kEBProgressionStatsKey];
        [self evaluateProgressionWithSnapshot:snap bottleID:bottleID];

        [self postChange];
        return YES;
    }
}

- (NSSet<NSNumber *> *)unlockedSpeciesCodes {
    [self ensureStarterSpeciesUnlocked];
    NSArray<NSString *> *raw = [_defaults arrayForKey:kEBUlockedSpeciesKey] ?: @[];
    NSMutableSet<NSNumber *> *out = [NSMutableSet setWithObjects:@0, @1, @6, @7, nil];
    for (NSString *s in raw) {
        if ([s hasPrefix:@"animal_"]) { continue; }
        [out addObject:@(s.integerValue)];
    }
    return out;
}

- (BOOL)isPlantSpeciesUnlocked:(NSInteger)speciesCode {
    if (speciesCode == 0 || speciesCode == 1 || speciesCode == 6 || speciesCode == 7) { return YES; }
    return [[self unlockedSpeciesCodes] containsObject:@(speciesCode)];
}

- (BOOL)isAnimalSpeciesUnlocked:(NSInteger)animalCode {
    if (animalCode == 0) { return YES; }
    NSArray<NSString *> *raw = [_defaults arrayForKey:kEBUlockedSpeciesKey] ?: @[];
    return [raw containsObject:[NSString stringWithFormat:@"animal_%ld", (long)animalCode]];
}

- (NSString *)unlockRequirementForSpeciesCode:(NSInteger)code isAnimal:(BOOL)isAnimal {
    if (isAnimal) {
        switch (code) {
            case 0: return @"初始随瓶附带";
            case 1: return @"单瓶活体满 10 模拟天，或有 1 瓶移上标本架";
            case 2: return @"单瓶活体满 7 模拟天，或累计造瓶 2 只";
            case 3: return @"单瓶满 12 模拟天、完成 1 次尸检，或瓶内投放 ≥3 只琥珀蜗牛";
            default: return @"推进生态演化解锁";
        }
    }
    switch (code) {
        case 0:
        case 1:
        case 6:
        case 7: return @"初始自带物种";
        case 3: return @"任一活瓶稳定度过第 7 模拟天";
        case 2: return @"将 1 只稳态瓶移上标本架";
        case 5: return @"从标本架成功采集 1 次插穗或孢子";
        case 4: return @"单瓶纯密闭（或稳态）健康满 21 模拟天";
        case 9: return @"完成 1 次生态尸检或孪生瓶对照实验";
        case 8: return @"累计造瓶 3 只，或单瓶存活满 30 模拟天";
        case 10: return @"单瓶满 15 模拟天，或中弱光瓶健康满 12 天";
        case 11: return @"累计造瓶 2 只，或单瓶满 10 模拟天";
        case 12: return @"单瓶存活满 18 模拟天，或成功采穗 1 次";
        case 13: return @"单瓶存活满 8 模拟天，或观察到高湿基质 (WFPS > 65%)";
        default: return @"推进生态演化解锁";
    }
}

- (NSArray<NSString *> *)evaluateProgressionWithSnapshot:(EBBottleSnapshot *)snapshot bottleID:(NSString *)bottleID {
    @synchronized (self) {
        [self ensureStarterSpeciesUnlocked];
        NSMutableDictionary *stats = [self mutableStats];
        double maxSimDays = [stats[@"maxSimDays"] doubleValue];
        BOOL pure21d = [stats[@"pureSealed21d"] boolValue];
        BOOL highHumidity = [stats[@"highHumidityObserved"] boolValue];
        BOOL lowLight12d = [stats[@"lowLight12d"] boolValue];
        BOOL hasSnailRich = [stats[@"snailRichObserved"] boolValue];
        BOOL hasFoodWeb = [stats[@"foodWebObserved"] boolValue];

        if (snapshot && snapshot.status != EBBottleStatusCollapsed && snapshot.livingPlantCount > 0) {
            double days = snapshot.simTimeMinutes / 1440.0;
            maxSimDays = MAX(maxSimDays, days);
            if (days >= 21.0 && bottleID.length > 0 && [self interventionCountForBottleID:bottleID] == 0) {
                pure21d = YES;
            }
            if (snapshot.meanSoilWFPS > 0.65) { highHumidity = YES; }
            if (snapshot.snailCount >= 3) { hasSnailRich = YES; }
            if (snapshot.snailCount > 0 && snapshot.predatorCount > 0) { hasFoodWeb = YES; }
        }
        for (EBBottleRecord *r in _records.allValues) {
            id<EBSimulationEngineProtocol> eng = _engines[r.bottleID];
            EBBottleSnapshot *s = [eng currentSnapshot];
            double days = s ? (s.simTimeMinutes / 1440.0) : (r.lastSimMinutes / 1440.0);
            BOOL alive = s ? (s.status != EBBottleStatusCollapsed && s.livingPlantCount > 0) : YES;
            if (alive) {
                maxSimDays = MAX(maxSimDays, days);
                if (days >= 21.0 && [self interventionCountForBottleID:r.bottleID] == 0) {
                    pure21d = YES;
                }
                if (days >= 12.0 && r.config.lightIntensityUmol <= 140.0) {
                    lowLight12d = YES;
                }
                if (s && s.meanSoilWFPS > 0.65) { highHumidity = YES; }
                if ((s && s.snailCount >= 3) || r.config.initSnails >= 3) { hasSnailRich = YES; }
                if (s && s.snailCount > 0 && s.predatorCount > 0) { hasFoodWeb = YES; }
            }
        }

        NSInteger shelfCount = MAX([stats[@"shelfCount"] integerValue], (NSInteger)[self shelfBottles].count);
        NSInteger harvestCount = [stats[@"harvestCount"] integerValue];
        NSInteger createdCount = MAX([stats[@"createdBottleCount"] integerValue], (NSInteger)_records.count);
        NSInteger autopsyCount = [stats[@"autopsyCount"] integerValue];
        NSInteger twinCount = [stats[@"twinCount"] integerValue];

        stats[@"maxSimDays"] = @(maxSimDays);
        stats[@"pureSealed21d"] = @(pure21d);
        stats[@"highHumidityObserved"] = @(highHumidity);
        stats[@"lowLight12d"] = @(lowLight12d);
        stats[@"snailRichObserved"] = @(hasSnailRich);
        stats[@"foodWebObserved"] = @(hasFoodWeb);
        stats[@"shelfCount"] = @(shelfCount);
        stats[@"createdBottleCount"] = @(createdCount);
        [_defaults setObject:stats forKey:kEBProgressionStatsKey];

        NSMutableSet<NSString *> *unlocked = [NSMutableSet setWithArray:[_defaults arrayForKey:kEBUlockedSpeciesKey] ?: @[]];
        NSMutableArray<NSString *> *newly = [NSMutableArray array];

        void (^unlockKey)(NSString *, NSString *) = ^(NSString *key, NSString *label) {
            if (![unlocked containsObject:key]) {
                [unlocked addObject:key];
                [newly addObject:label];
            }
        };

        if (maxSimDays >= 7.0) { unlockKey(@"3", @"铁线蕨"); }
        if (maxSimDays >= 7.0 || createdCount >= 2) { unlockKey(@"animal_2", @"迷你琥珀蜗牛"); }
        if (maxSimDays >= 8.0 || highHumidity) { unlockKey(@"13", @"迷你菖蒲"); }
        if (shelfCount >= 1) { unlockKey(@"2", @"卷柏"); }
        if (maxSimDays >= 10.0 || shelfCount >= 1) { unlockKey(@"animal_1", @"白鼠妇"); }
        if (createdCount >= 2 || maxSimDays >= 10.0) { unlockKey(@"11", @"西瓜皮椒草"); }
        if (maxSimDays >= 12.0 || autopsyCount >= 1 || hasSnailRich) { unlockKey(@"animal_3", @"热带拟蝎"); }
        if (harvestCount >= 1) { unlockKey(@"5", @"薜荔"); }
        if (maxSimDays >= 15.0 || lowLight12d) { unlockKey(@"10", @"宝石兰"); }
        if (maxSimDays >= 18.0 || harvestCount >= 1 || hasFoodWeb) { unlockKey(@"12", @"积水小凤梨"); }
        if (pure21d || maxSimDays >= 21.0) { unlockKey(@"4", @"袖珍椰子"); }
        if (autopsyCount >= 1 || twinCount >= 1) { unlockKey(@"9", @"罗勒"); }
        if (createdCount >= 3 || maxSimDays >= 30.0) { unlockKey(@"8", @"多肉（拟石莲属）"); }

        if (newly.count > 0) {
            [_defaults setObject:unlocked.allObjects forKey:kEBUlockedSpeciesKey];
            [self postChange];
        }
        return [newly copy];
    }
}

- (void)recordAutopsyCompleted {
    @synchronized (self) {
        NSMutableDictionary *stats = [self mutableStats];
        stats[@"autopsyCount"] = @([stats[@"autopsyCount"] integerValue] + 1);
        [_defaults setObject:stats forKey:kEBProgressionStatsKey];
        [self evaluateProgressionWithSnapshot:nil bottleID:nil];
    }
}

- (void)recordTwinExperimentCompleted {
    @synchronized (self) {
        NSMutableDictionary *stats = [self mutableStats];
        stats[@"twinCount"] = @([stats[@"twinCount"] integerValue] + 1);
        [_defaults setObject:stats forKey:kEBProgressionStatsKey];
        [self evaluateProgressionWithSnapshot:nil bottleID:nil];
    }
}

- (NSArray<NSDictionary *> *)labContractsSummary {
    NSDictionary *stats = [self mutableStats];
    double maxDays = [stats[@"maxSimDays"] doubleValue];
    BOOL pure21d = [stats[@"pureSealed21d"] boolValue];
    BOOL highHumidity = [stats[@"highHumidityObserved"] boolValue];
    BOOL lowLight12d = [stats[@"lowLight12d"] boolValue];
    BOOL hasSnailRich = [stats[@"snailRichObserved"] boolValue];
    BOOL hasFoodWeb = [stats[@"foodWebObserved"] boolValue];
    NSInteger shelfCount = MAX([stats[@"shelfCount"] integerValue], (NSInteger)[self shelfBottles].count);
    NSInteger harvestCount = [stats[@"harvestCount"] integerValue];
    NSInteger createdCount = MAX([stats[@"createdBottleCount"] integerValue], (NSInteger)_records.count);
    NSInteger autopsyCount = [stats[@"autopsyCount"] integerValue];
    NSInteger researchCount = autopsyCount + [stats[@"twinCount"] integerValue];

    return @[
        @{@"id": @"c_7d", @"title": @"第一周稳态",
          @"desc": @"任意活体生态瓶稳定跨越 7 模拟天，解锁「标本架」陈列资格。",
          @"reward": @"解锁植物 · 铁线蕨",
          @"progress": [NSString stringWithFormat:@"%.1f / 7.0 天", MIN(7.0, maxDays)],
          @"completed": @(maxDays >= 7.0)},
        @{@"id": @"c_herbivore", @"title": @"植食平衡实验",
          @"desc": @"单瓶活体满 7 模拟天或累计造瓶 2 只，引入植食动物观察适度啃食平衡。",
          @"reward": @"解锁微动物 · 迷你琥珀蜗牛",
          @"progress": [NSString stringWithFormat:@"%.1f / 7.0 天", MIN(7.0, maxDays)],
          @"completed": @(maxDays >= 7.0 || createdCount >= 2)},
        @{@"id": @"c_wetland", @"title": @"湿地积水生境",
          @"desc": @"维持单瓶跨越 8 模拟天，或在高孔隙湿度（WFPS > 65%）条件下育苗。",
          @"reward": @"解锁植物 · 迷你菖蒲",
          @"progress": [NSString stringWithFormat:@"%.1f / 8.0 天", MIN(8.0, maxDays)],
          @"completed": @(maxDays >= 8.0 || highHumidity)},
        @{@"id": @"c_shelf", @"title": @"移上标本架",
          @"desc": @"将至少 1 只稳态达标的瓶子移上标本架，转为 1:1 实时陈列。",
          @"reward": @"解锁植物 · 卷柏",
          @"progress": [NSString stringWithFormat:@"%ld / 1 瓶", (long)MIN(1, shelfCount)],
          @"completed": @(shelfCount >= 1)},
        @{@"id": @"c_harvest", @"title": @"母瓶驯化采穗",
          @"desc": @"从标本架修剪 1 份插穗或孢子，用于子瓶高储糖（NSC +75%）培育。",
          @"reward": @"解锁植物 · 薜荔（小叶）",
          @"progress": [NSString stringWithFormat:@"%ld / 1 次", (long)MIN(1, harvestCount)],
          @"completed": @(harvestCount >= 1)},
        @{@"id": @"c_isopod", @"title": @"腐食分解群落",
          @"desc": @"单瓶稳定存活满 10 模拟天或完成初次上架，观察大型食腐分解者。",
          @"reward": @"解锁微动物 · 白鼠妇",
          @"progress": [NSString stringWithFormat:@"%.1f / 10.0 天", MIN(10.0, maxDays)],
          @"completed": @(maxDays >= 10.0 || shelfCount >= 1)},
        @{@"id": @"c_predator", @"title": @"天敌生物防治",
          @"desc": @"单瓶满 12 天、完成 1 次尸检，或在瓶内投放 ≥3 只琥珀蜗牛以解锁拟蝎控群。",
          @"reward": @"解锁微动物 · 热带拟蝎",
          @"progress": [NSString stringWithFormat:@"%.1f / 12.0 天", MIN(12.0, maxDays)],
          @"completed": @(maxDays >= 12.0 || autopsyCount >= 1 || hasSnailRich)},
        @{@"id": @"c_canopy", @"title": @"花房冠层收集",
          @"desc": @"累计造瓶 2 只解锁西瓜皮椒草，单瓶满 15 天或低光育满 12 天解锁宝石兰。",
          @"reward": @"解锁植物 · 西瓜皮椒草 / 宝石兰",
          @"progress": [NSString stringWithFormat:@"%.1f / 15.0 天", MIN(15.0, maxDays)],
          @"completed": @(maxDays >= 15.0 || lowLight12d)},
        @{@"id": @"c_foodweb", @"title": @"三级食物网闭环",
          @"desc": @"同一生态瓶内实现植物、蜗牛/跳虫与天敌拟蝎协同共存（或跨越 18 天/采穗）。",
          @"reward": @"解锁植物 · 积水小凤梨",
          @"progress": [NSString stringWithFormat:@"%.1f / 18.0 天", MIN(18.0, maxDays)],
          @"completed": @(maxDays >= 18.0 || harvestCount >= 1 || hasFoodWeb)},
        @{@"id": @"c_research", @"title": @"因果分析与对照",
          @"desc": @"完成 1 次生态尸检报告或孪生瓶对比实验，理解系统临界分叉。",
          @"reward": @"解锁植物 · 罗勒",
          @"progress": [NSString stringWithFormat:@"%ld / 1 次", (long)MIN(1, researchCount)],
          @"completed": @(researchCount >= 1)},
        @{@"id": @"c_21d", @"title": @"三周纯密闭",
          @"desc": @"单瓶零开盖纯密闭（或任意瓶稳态）健康跨越 21 模拟天。",
          @"reward": @"解锁植物 · 袖珍椰子",
          @"progress": [NSString stringWithFormat:@"%.1f / 21.0 天", MIN(21.0, maxDays)],
          @"completed": @(pure21d || maxDays >= 21.0)},
        @{@"id": @"c_master", @"title": @"多光区实验手札",
          @"desc": @"累计造瓶 3 只（或单瓶跨越 30 天），对比不同配比与光照梯度。",
          @"reward": @"解锁植物 · 多肉（拟石莲属）",
          @"progress": [NSString stringWithFormat:@"%ld / 3 瓶", (long)MIN(3, createdCount)],
          @"completed": @(createdCount >= 3 || maxDays >= 30.0)},
    ];
}

- (NSDictionary *)cuttingInventory {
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

- (NSDictionary *)cuttingMetadataForSpeciesCode:(NSInteger)speciesCode {
    NSDictionary *all = [_defaults dictionaryForKey:kEBCuttingMetaKey] ?: @{};
    return all[@(speciesCode).stringValue];
}

- (NSInteger)generationForBottleID:(NSString *)bottleID {
    if (bottleID.length == 0) { return 0; }
    NSDictionary *meta = [_defaults dictionaryForKey:kEBBottleMetaKey][bottleID];
    return [meta[@"generation"] integerValue];
}

- (NSString *)motherBottleNameForBottleID:(NSString *)bottleID {
    if (bottleID.length == 0) { return nil; }
    NSDictionary *meta = [_defaults dictionaryForKey:kEBBottleMetaKey][bottleID];
    return meta[@"motherName"];
}

- (void)setLineageGeneration:(NSInteger)generation motherName:(NSString *)motherName forBottleID:(NSString *)bottleID {
    if (bottleID.length == 0) { return; }
    @synchronized (self) {
        NSMutableDictionary *all = [self mutableBottleMeta];
        NSMutableDictionary *entry = [(all[bottleID] ?: @{}) mutableCopy];
        entry[@"generation"] = @(MAX(0, generation));
        if (motherName.length > 0) { entry[@"motherName"] = motherName; }
        all[bottleID] = entry;
        [_defaults setObject:all forKey:kEBBottleMetaKey];
        [self postChange];
    }
}

- (NSInteger)interventionCountForBottleID:(NSString *)bottleID {
    if (bottleID.length == 0) { return 0; }
    NSDictionary *meta = [_defaults dictionaryForKey:kEBBottleMetaKey][bottleID];
    return [meta[@"interventions"] integerValue];
}

- (void)recordInterventionForBottleID:(NSString *)bottleID {
    if (bottleID.length == 0) { return; }
    @synchronized (self) {
        NSMutableDictionary *all = [self mutableBottleMeta];
        NSMutableDictionary *entry = [(all[bottleID] ?: @{}) mutableCopy];
        entry[@"interventions"] = @([entry[@"interventions"] integerValue] + 1);
        all[bottleID] = entry;
        [_defaults setObject:all forKey:kEBBottleMetaKey];
        [self postChange];
    }
}

- (BOOL)relocateBottle:(NSString *)bottleID
            toDeskSlot:(NSInteger)slot
              lightPos:(EBLightPosition)lightPos
     lightIntensityUmol:(double)umol
                 error:(NSError **)error {
    @synchronized (self) {
        EBBottleRecord *rec = [self recordForBottleID:bottleID];
        EBSimulationEngine *eng = _engines[bottleID];
        if (!rec || !eng) { return NO; }
        if (![eng updateLightingPosition:lightPos intensityUmol:umol error:error]) {
            return NO;
        }
        EBBottleConfig *newCfg = [rec.config configByApplyingOverrides:@{
            @"lightPos": @(lightPos),
            @"lightIntensityUmol": @(umol),
        }];
        EBBottleSnapshot *snap = [eng currentSnapshot];
        double simMin = snap ? snap.simTimeMinutes : rec.lastSimMinutes;
        EBBottleRecord *updated = [[EBBottleRecord alloc] initWithBottleID:rec.bottleID
                                                                      name:rec.name
                                                                  location:rec.location
                                                                 timeScale:rec.timeScale
                                                                      seed:rec.seed
                                                              paramVersion:rec.paramVersion
                                                                 createdAt:rec.createdAt
                                                         lastWallTimestamp:[NSDate date].timeIntervalSince1970
                                                            lastSimMinutes:simMin
                                                                    config:newCfg];
        if (![_repo saveBottle:updated error:error]) { return NO; }
        NSData *state = [eng serializeState];
        if (state) { [_repo saveWorldState:state forBottleID:bottleID simMinutes:simMin error:nil]; }
        _records[bottleID] = updated;
        if (rec.location == EBBottleLocationDesk && slot >= 0 && slot < 5) {
            EBBottleRecord *occupant = [self bottleAtDeskSlot:slot];
            if (!occupant || [occupant.bottleID isEqualToString:bottleID]) {
                [self assignDeskSlot:slot forBottleID:bottleID];
            }
        }
        [self postChange];
        return YES;
    }
}

@end
