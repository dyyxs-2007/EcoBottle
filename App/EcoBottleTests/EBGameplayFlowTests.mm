#import <XCTest/XCTest.h>
#import "EBSQLiteBottleRepository.h"
#import "EBSpeciesRepository.h"
#import "EBEventNarrator.h"
#import "EBAutopsyService.h"
#import "EBClockService.h"
#import "EBBottleStore.h"
#import "EBDeskViewModel.h"
#import "EBCreationViewModel.h"
#import "EBBottleDetailViewModel.h"
#import "EBJournalViewModel.h"
#import "EBAutopsyViewModel.h"
#import "EBShelfViewModel.h"
#import "EBCodexViewModel.h"
#import "EBCodexViewController.h"
#import "EBLabTheme.h"
#import "EBCreationViewController.h"
#import "EBShelfViewController.h"
#import "EBBottleDetailViewController.h"
#import "EBDeskViewController.h"
#import "EBBottleSceneBuilder.h"
#import "EBAmbientAudioService.h"

@interface EBGameplayFlowTests : XCTestCase
@end

@implementation EBGameplayFlowTests {
    NSString *_dbPath;
    NSString *_suiteName;
    NSUserDefaults *_defaults;
    EBSpeciesRepository *_species;
    EBSQLiteBottleRepository *_repo;
    EBEventNarrator *_narrator;
    EBAutopsyService *_autopsy;
    EBClockService *_clock;
    EBBottleStore *_store;
}

- (void)setUp {
    [super setUp];
    _dbPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
               [NSString stringWithFormat:@"eb_p5_%@.sqlite", [[NSUUID UUID] UUIDString]]];
    _suiteName = [NSString stringWithFormat:@"com.ecobottle.tests.%@", [[NSUUID UUID] UUIDString]];
    _defaults = [[NSUserDefaults alloc] initWithSuiteName:_suiteName];
    _species = [EBSpeciesRepository defaultRepository];
    NSError *err = nil;
    _repo = [[EBSQLiteBottleRepository alloc] initWithPath:_dbPath error:&err];
    XCTAssertNotNil(_repo);
    _narrator = [[EBEventNarrator alloc] initWithSpeciesRepository:_species];
    _autopsy = [[EBAutopsyService alloc] initWithNarrator:_narrator];
    _clock = [[EBClockService alloc] initWithRepository:_repo narrator:_narrator];
    _store = [[EBBottleStore alloc] initWithRepository:_repo species:_species clock:_clock userDefaults:_defaults];
}

- (void)tearDown {
    [_clock pause];
    _store = nil;
    _clock = nil;
    [_repo close];
    _repo = nil;
    [_defaults removePersistentDomainForName:_suiteName];
    [[NSFileManager defaultManager] removeItemAtPath:_dbPath error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:[_dbPath stringByAppendingString:@"-wal"] error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:[_dbPath stringByAppendingString:@"-shm"] error:nil];
    [super tearDown];
}

- (void)testCreationSubstrateNormalizationAndRadarMetrics {
    EBCreationViewModel *vm = [[EBCreationViewModel alloc] initWithBottleStore:_store
                                                             speciesRepository:_species
                                                                      deskSlot:0
                                                                 prefillConfig:nil];
    XCTAssertEqual(vm.currentStep, EBCreationStepBottle);
    [vm setSubstrateFraction:0.60 atIndex:3]; // 60% leaf mold
    double sum = 0.0;
    for (NSNumber *n in vm.substrateFracs) { sum += n.doubleValue; }
    XCTAssertEqualWithAccuracy(sum, 1.0, 1e-6);
    double highOrganic = vm.radarOrganicMatter;

    [vm setSubstrateFraction:0.80 atIndex:2]; // 80% inorganic akadama
    sum = 0.0;
    for (NSNumber *n in vm.substrateFracs) { sum += n.doubleValue; }
    XCTAssertEqualWithAccuracy(sum, 1.0, 1e-6);
    XCTAssertGreaterThan(vm.radarDrainage, 0.55);
    XCTAssertGreaterThan(highOrganic, vm.radarOrganicMatter);
}

- (void)testCreationPlantSpatialCollisionCheck {
    EBCreationViewModel *vm = [[EBCreationViewModel alloc] initWithBottleStore:_store
                                                             speciesRepository:_species
                                                                      deskSlot:1
                                                                 prefillConfig:nil];
    // Clear prefilled plants to test placement geometry cleanly
    while (vm.plants.count > 0) { [vm removePlantAtIndex:0]; }
    [vm jumpToStep:EBCreationStepPlanting];
    XCTAssertFalse([vm canAdvance]);

    // Placing outside inner glass wall must fail
    NSError *err = nil;
    XCTAssertFalse([vm addPlantWithSpeciesCode:6 atX:20.0 atY:0.0 error:&err]);
    XCTAssertNotNil(err);

    // Valid placement inside left half succeeds
    XCTAssertTrue([vm addPlantWithSpeciesCode:6 atX:-1.8 atY:0.0 error:nil]);
    XCTAssertTrue([vm canAdvance]);

    // Overlapping too tightly onto (-1.8, 0) fails; spaced across center succeeds
    XCTAssertFalse([vm addPlantWithSpeciesCode:6 atX:-1.5 atY:0.2 error:nil]);
    XCTAssertTrue([vm addPlantWithSpeciesCode:6 atX:2.5 atY:0.0 error:nil]);
}

- (void)testEndToEndCreateSimulateCollapseJournalAndAutopsy {
    // Scenario C (Direct sun / overheat) crashes fast and reliably emits events
    EBBottleConfig *hotCfg = [EBBottleConfig presetNamed:@"C"];
    EBCreationViewModel *cvm = [[EBCreationViewModel alloc] initWithBottleStore:_store
                                                              speciesRepository:_species
                                                                       deskSlot:2
                                                                  prefillConfig:hotCfg];
    [cvm jumpToStep:EBCreationStepSeal];
    NSError *err = nil;
    EBBottleRecord *rec = [cvm sealAndCreateBottleWithError:&err];
    XCTAssertNotNil(rec);

    id<EBSimulationEngineProtocol> eng = [_store engineForBottleID:rec.bottleID];
    XCTAssertNotNil(eng);

    XCTestExpectation *exp = [self expectationWithDescription:@"advance C to collapse"];
    __block EBBottleSnapshot *endSnap = nil;
    __block NSArray<EBEcoEvent *> *allEvents = nil;
    [eng advanceMinutes:3.0 * 1440.0 maxStep:10.0 progress:nil completion:^(EBBottleSnapshot *s, NSArray<EBEcoEvent *> *events) {
        endSnap = s;
        allEvents = events;
        [self->_repo appendEvents:events forBottleID:rec.bottleID error:nil];
        [self->_repo appendHourlySnapshot:s forBottleID:rec.bottleID simHour:72 error:nil];
        [exp fulfill];
    }];
    [self waitForExpectations:@[exp] timeout:30.0];

    XCTAssertGreaterThan(allEvents.count, (NSUInteger)0);
    XCTAssertFalse(endSnap.plants.firstObject.alive);

    EBJournalViewModel *jvm = [[EBJournalViewModel alloc] initWithBottleID:rec.bottleID repository:_repo narrator:_narrator];
    XCTAssertGreaterThan(jvm.sections.count, (NSUInteger)0);
    XCTAssertGreaterThan(jvm.sections.firstObject.narratedEntries.count, (NSUInteger)0);

    EBAutopsyViewModel *avm = [[EBAutopsyViewModel alloc] initWithBottleID:rec.bottleID
                                                                  snapshot:endSnap
                                                               bottleStore:_store
                                                                repository:_repo
                                                                   autopsy:_autopsy];
    XCTAssertGreaterThanOrEqual(avm.causalChain.count, (NSUInteger)3);
    XCTAssertLessThanOrEqual(avm.causalChain.count, (NSUInteger)6);
    XCTAssertGreaterThan(avm.suggestionText.length, (NSUInteger)8);
    XCTAssertEqual(avm.suggestedRetryConfig.lightPos, EBLightWindowIndirect);
}

- (void)testShelfArchiveAndCuttingHarvestEcologicalImpact {
    EBBottleRecord *rec = [_store createBottleWithName:@"长寿对照瓶"
                                                config:[EBBottleConfig presetNamed:@"A"]
                                                  seed:42
                                              deskSlot:0
                                                 error:nil];
    XCTAssertNotNil(rec);
    id<EBSimulationEngineProtocol> eng = [_store engineForBottleID:rec.bottleID];

    // Advance 8 simulated days (> 7d milestone)
    XCTestExpectation *exp = [self expectationWithDescription:@"advance A 8d"];
    [eng advanceMinutes:8.0 * 1440.0 maxStep:20.0 progress:nil completion:^(EBBottleSnapshot *s, NSArray<EBEcoEvent *> *ev) {
        [exp fulfill];
    }];
    [self waitForExpectations:@[exp] timeout:30.0];

    EBBottleDetailViewModel *dvm = [[EBBottleDetailViewModel alloc] initWithBottleID:rec.bottleID
                                                                         bottleStore:_store
                                                                          repository:_repo
                                                                             species:_species
                                                                               clock:_clock
                                                                            narrator:_narrator];
    XCTAssertTrue(dvm.canMoveToShelf);
    XCTAssertTrue([dvm moveToShelfWithError:nil]);

    EBBottleRecord *moved = [_store recordForBottleID:rec.bottleID];
    XCTAssertEqual(moved.location, EBBottleLocationShelf);
    XCTAssertEqualWithAccuracy(moved.timeScale, 1.0, 1e-6);

    EBShelfViewModel *svm = [[EBShelfViewModel alloc] initWithBottleStore:_store speciesRepository:_species];
    XCTAssertEqual(svm.items.count, (NSUInteger)1);

    EBBottleSnapshot *before = [eng currentSnapshot];
    double beforeMass = before.plants.firstObject.leafGC + before.plants.firstObject.stemGC;

    NSError *harvErr = nil;
    XCTAssertTrue([svm harvestCuttingFromBottleID:rec.bottleID plantIndex:0 error:&harvErr]);

    EBBottleSnapshot *after = [eng currentSnapshot];
    double afterMass = after.plants.firstObject.leafGC + after.plants.firstObject.stemGC;
    XCTAssertLessThan(afterMass, beforeMass);
    XCTAssertTrue(after.conservation.passed);

    NSInteger spCode = before.plants.firstObject.speciesIndex;
    XCTAssertEqual([_store cuttingInventory][@(spCode)].integerValue, (NSInteger)1);
}

- (void)testDeskAndCodexViewModels {
    [_store bootstrapIfNeeded];
    EBDeskViewModel *deskVM = [[EBDeskViewModel alloc] initWithBottleStore:_store clock:_clock];
    XCTAssertEqual(deskVM.slots.count, (NSUInteger)5);
    XCTAssertNotNil(deskVM.slots[0].record);
    XCTAssertNil(deskVM.slots[1].record);

    EBCodexViewModel *codexVM = [[EBCodexViewModel alloc] initWithBottleStore:_store speciesRepository:_species];
    XCTAssertEqual(codexVM.entries.count, (NSUInteger)(_species.plantSpecies.count + _species.animalSpecies.count));
    XCTAssertGreaterThan(codexVM.unlockedCount, (NSInteger)0);
}

- (void)testProgressionUnlockTreeAcclimatedCuttingAndMaintenance {
    [_store bootstrapIfNeeded];

    // Tier 0 starter unlocked; Tier 1/2 locked initially
    XCTAssertTrue([_store isPlantSpeciesUnlocked:0]);
    XCTAssertTrue([_store isAnimalSpeciesUnlocked:0]);
    XCTAssertFalse([_store isPlantSpeciesUnlocked:5]);
    XCTAssertFalse([_store isPlantSpeciesUnlocked:9]);

    EBCreationViewModel *lockedVM = [[EBCreationViewModel alloc] initWithBottleStore:_store
                                                                   speciesRepository:_species
                                                                            deskSlot:1
                                                                       prefillConfig:nil];
    while (lockedVM.plants.count > 0) { [lockedVM removePlantAtIndex:0]; }
    NSError *lockErr = nil;
    XCTAssertFalse([lockedVM addPlantWithSpeciesCode:5 atX:0.0 atY:0.0 error:&lockErr]);
    XCTAssertNotNil(lockErr);

    // Advance starter bottle 8 days, move to shelf, harvest cutting -> unlocks fern (3), spikemoss (2), isopod (animal_1), creeping fig (5)
    EBBottleRecord *starter = [_store bottleAtDeskSlot:0];
    id<EBSimulationEngineProtocol> eng = [_store engineForBottleID:starter.bottleID];
    XCTestExpectation *exp = [self expectationWithDescription:@"advance 8d"];
    [eng advanceMinutes:8.0 * 1440.0 maxStep:20.0 progress:nil completion:^(EBBottleSnapshot *s, NSArray<EBEcoEvent *> *ev) {
        [exp fulfill];
    }];
    [self waitForExpectations:@[exp] timeout:30.0];

    EBBottleDetailViewModel *dvm = [[EBBottleDetailViewModel alloc] initWithBottleID:starter.bottleID
                                                                         bottleStore:_store
                                                                          repository:_repo
                                                                             species:_species
                                                                               clock:_clock
                                                                            narrator:_narrator];
    XCTAssertTrue(dvm.isPureSealed);
    XCTAssertTrue([dvm moveToShelfWithError:nil]);
    XCTAssertTrue([_store harvestCuttingFromBottleID:starter.bottleID plantIndex:0 error:nil]);

    XCTAssertTrue([_store isPlantSpeciesUnlocked:3]);
    XCTAssertTrue([_store isPlantSpeciesUnlocked:2]);
    XCTAssertTrue([_store isAnimalSpeciesUnlocked:1]);
    XCTAssertTrue([_store isPlantSpeciesUnlocked:5]);

    // Plant child using harvested cutting of species 0 -> receives +75% NSC boost & consumes inventory on seal -> F1 lineage
    EBCreationViewModel *childVM = [[EBCreationViewModel alloc] initWithBottleStore:_store
                                                                  speciesRepository:_species
                                                                           deskSlot:1
                                                                      prefillConfig:nil];
    while (childVM.plants.count > 0) { [childVM removePlantAtIndex:0]; }
    XCTAssertTrue([childVM addPlantWithSpeciesCode:0 atX:0.0 atY:0.0 error:nil]);
    EBMutablePlantPlacement *placed = childVM.plants.firstObject;
    XCTAssertTrue(placed.fromCutting);
    XCTAssertGreaterThan(placed.initNSCGC, 0.12);
    XCTAssertEqual([childVM availableCuttingCountForSpeciesCode:0], (NSInteger)0);
    XCTAssertEqual([childVM projectedGeneration], (NSInteger)1);

    EBBottleRecord *childRec = [childVM sealAndCreateBottleWithError:nil];
    XCTAssertNotNil(childRec);
    XCTAssertEqual([_store cuttingInventory][@0].integerValue, (NSInteger)0);
    XCTAssertEqual([_store generationForBottleID:childRec.bottleID], (NSInteger)1);

    // Relocate lighting preserves Pure Sealed; ventilate/mist/inoculate break Pure Sealed while preserving conservation
    EBBottleDetailViewModel *childDetail = [[EBBottleDetailViewModel alloc] initWithBottleID:childRec.bottleID
                                                                                 bottleStore:_store
                                                                                  repository:_repo
                                                                                     species:_species
                                                                                       clock:_clock
                                                                                    narrator:_narrator];
    XCTAssertTrue([childDetail relocateLightingToSlot:2 lightPos:EBLightWindowDirect intensityUmol:320.0 error:nil]);
    XCTAssertTrue(childDetail.isPureSealed);

    XCTAssertTrue([childDetail performVentilationWithError:nil]);
    XCTAssertFalse(childDetail.isPureSealed);
    XCTAssertEqual(childDetail.interventionCount, (NSInteger)1);
    XCTAssertTrue([childDetail performMistingWithError:nil]);
    XCTAssertTrue([childDetail performInoculateSpringtailsWithError:nil]);
    XCTAssertEqual(childDetail.interventionCount, (NSInteger)3);
    XCTAssertTrue([[_store engineForBottleID:childRec.bottleID] currentSnapshot].conservation.passed);

    // Verify all 12 redesigned herbarium emblems render cleanly in unlocked & locked states and export contact sheet
    NSArray<NSString *> *emblemNames = @[@"网纹草", @"冷水花", @"卷柏", @"铁线蕨", @"袖珍椰子", @"薜荔",
                                         @"白发藓", @"大灰藓", @"拟石莲", @"罗勒", @"跳虫", @"白鼠妇"];
    UIGraphicsImageRenderer *sheetRenderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(640, 520)];
    UIImage *sheetImg = [sheetRenderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [[EBLabTheme paperColor] setFill];
        CGContextFillRect(ctx.CGContext, CGRectMake(0, 0, 640, 520));
        for (NSInteger i = 0; i < 12; ++i) {
            BOOL isAnimal = (i >= 10);
            NSInteger code = isAnimal ? (i - 10) : i;
            UIImage *unl = [EBLabTheme botanicalIconForSpeciesCode:code isAnimal:isAnimal size:CGSizeMake(96, 96) tintColor:[EBLabTheme mossAccent]];
            UIImage *lck = [EBLabTheme botanicalIconForSpeciesCode:code isAnimal:isAnimal size:CGSizeMake(34, 34) tintColor:[EBLabTheme inkMuted]];
            XCTAssertNotNil(unl);
            XCTAssertNotNil(lck);
            CGFloat col = i % 4, row = i / 4;
            CGRect card = CGRectMake(16 + col * 154, 16 + row * 164, 142, 152);
            [[EBLabTheme surfaceRaised] setFill];
            [[UIBezierPath bezierPathWithRoundedRect:card cornerRadius:16] fill];
            [unl drawInRect:CGRectMake(card.origin.x + 23, card.origin.y + 12, 96, 96)];
            [lck drawInRect:CGRectMake(card.origin.x + 102, card.origin.y + 8, 28, 28)];
            [emblemNames[i] drawAtPoint:CGPointMake(card.origin.x + 14, card.origin.y + 118) withAttributes:@{
                NSFontAttributeName: [EBLabTheme bodyMediumFontOfSize:13.0],
                NSForegroundColorAttributeName: [EBLabTheme inkPrimary],
            }];
        }
    }];
    NSData *png = UIImagePNGRepresentation(sheetImg);
    XCTAssertGreaterThan(png.length, (NSUInteger)4096);
    [png writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@"eb_codex_emblems_sheet.png"] atomically:YES];
}

static UIImage *EBCaptureViewImage(UIView *view) {
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = 2.0;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size format:fmt];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [view drawViewHierarchyInRect:view.bounds afterScreenUpdates:YES];
    }];
}

static void EBPumpMainRunLoop(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    [[NSRunLoop mainRunLoop] runUntilDate:until];
}

- (void)testCreationStabilitySixAxisRadarAndShelfGalleryObservation {
    // 1. Soil wall roots/stones must remain identical when adding/removing plants
    EBCreationViewModel *cvm = [[EBCreationViewModel alloc] initWithBottleStore:_store
                                                               speciesRepository:_species
                                                                        deskSlot:0
                                                                   prefillConfig:nil];
    EBBottleConfig *cfg1 = [cvm buildConfig];
    EBBottleSceneBuilder *builder = [[EBBottleSceneBuilder alloc] initWithConfig:cfg1 visualSeed:7777u];
    EBSoilAndMossNode *initialSoil = builder.soilNode;
    NSArray<NSValue *> *initialCavities = [initialSoil.wallCavityWorldPoints copy];
    NSArray<NSValue *> *initialCrevices = [initialSoil.hardscapeCreviceAnchors copy];
    NSUInteger initialPlantCount = builder.plantNodes.count;

    XCTAssertTrue([cvm addPlantWithSpeciesCode:1 atX:-2.4 atY:2.4 error:nil]);
    [builder syncPlantsOnlyWithConfig:[cvm buildConfig]];
    XCTAssertEqual(builder.soilNode, initialSoil);
    XCTAssertEqualObjects(builder.soilNode.wallCavityWorldPoints, initialCavities);
    XCTAssertEqualObjects(builder.soilNode.hardscapeCreviceAnchors, initialCrevices);
    XCTAssertEqual(builder.plantNodes.count, initialPlantCount + 1);

    // 2. Every creation step influences the 6-axis Bottle Ecology Radar & species counts work
    NSArray<NSNumber *> *baseRadar = [cvm bottleRadarValues];
    XCTAssertEqual(baseRadar.count, (NSUInteger)6);
    XCTAssertEqual([cvm placedCountForSpeciesCode:1], (NSInteger)1);
    XCTAssertEqual([cvm placedCountForSpeciesCode:9], (NSInteger)0);

    cvm.drainageType = EBDrainageNone;
    cvm.drainageThicknessCM = 0.0;
    XCTAssertLessThan(cvm.bottleRadarAeration, baseRadar[1].doubleValue);

    [cvm setSubstrateFraction:0.65 atIndex:0];
    double fertileBefore = cvm.bottleRadarFertility;
    cvm.initIsopods = 10;
    XCTAssertGreaterThan(cvm.bottleRadarFertility, fertileBefore);

    double moldDefBefore = cvm.bottleRadarMoldDefense;
    cvm.initSpringtails = 60;
    XCTAssertGreaterThan(cvm.bottleRadarMoldDefense, moldDefBefore);

    double microBefore = cvm.bottleRadarMicroclimate;
    cvm.ambientTempC = 30.0;
    XCTAssertLessThan(cvm.bottleRadarMicroclimate, microBefore);

    double photoBefore = cvm.bottleRadarPhotosynthesis;
    while (cvm.plants.count > 0) { [cvm removePlantAtIndex:0]; }
    XCTAssertLessThan(cvm.bottleRadarPhotosynthesis, photoBefore);

    // Restore balanced plants for UI snapshot verification
    [cvm applyRecommendedPlanting];
    cvm.ambientTempC = 22.0;
    cvm.drainageType = EBDrainageLeca;
    cvm.drainageThicknessCM = 2.5;

    UIWindow *win = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 393.0, 852.0)];
    win.backgroundColor = [EBLabTheme paperColor];

    EBCreationViewController *creationVC = [[EBCreationViewController alloc] initWithViewModel:cvm coordinator:nil];
    UINavigationController *creationNav = [[UINavigationController alloc] initWithRootViewController:creationVC];
    win.rootViewController = creationNav;
    [win makeKeyAndVisible];
    EBPumpMainRunLoop(0.55);

    NSString *outDir = @"/tmp";
    [UIImagePNGRepresentation(EBCaptureViewImage(creationNav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_creation_step0.png"] atomically:YES];
    UIScrollView *stepScroll = [creationVC valueForKey:@"_stepScroll"];
    if (stepScroll && stepScroll.contentSize.height > stepScroll.bounds.size.height) {
        CGFloat maxOff = MAX(0.0, stepScroll.contentSize.height - stepScroll.bounds.size.height);
        [stepScroll setContentOffset:CGPointMake(0, maxOff) animated:NO];
        EBPumpMainRunLoop(0.15);
        [UIImagePNGRepresentation(EBCaptureViewImage(creationNav.view))
            writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_creation_step0_strata.png"] atomically:YES];
    }

    // Switch Creation UI to Page 1 (Planting) & capture
    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [creationVC performSelector:NSSelectorFromString(@"onTapNext")];
    #pragma clang diagnostic pop
    EBPumpMainRunLoop(0.30);
    [UIImagePNGRepresentation(EBCaptureViewImage(creationNav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_creation_step1.png"] atomically:YES];

    // 3. Seed & promote 2 specimen bottles onto Shelf and verify 2-column gallery cards + Shelf Detail + Cutting Sheet
    EBBottleRecord *b1 = [_store createBottleWithName:@"苔藓蕨林一号"
                                               config:[EBBottleConfig presetNamed:@"A"]
                                                 seed:101ULL
                                             deskSlot:0
                                                error:nil];
    EBBottleConfig *cfg2 = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
        @"bottleShape": @0,
        @"volumeL": @4.0,
        @"plants": @[
            @{@"speciesCode": @3, @"xCM": @(-1.8), @"yCM": @0.0, @"initLeafGC": @0.22, @"initStemGC": @0.10, @"initRootGC": @0.10, @"initNSCGC": @0.08, @"initHeightCM": @5.2, @"initCanopyRadiusCM": @2.4},
            @{@"speciesCode": @1, @"xCM": @2.0, @"yCM": @0.5, @"initLeafGC": @0.24, @"initStemGC": @0.12, @"initRootGC": @0.10, @"initNSCGC": @0.08, @"initHeightCM": @4.0, @"initCanopyRadiusCM": @2.0},
            @{@"speciesCode": @6, @"xCM": @0.2, @"yCM": @1.2, @"initLeafGC": @0.30, @"initStemGC": @0.05, @"initRootGC": @0.04, @"initNSCGC": @0.06, @"initHeightCM": @1.4, @"initCanopyRadiusCM": @2.4},
        ],
    }];
    EBBottleRecord *b2 = [_store createBottleWithName:@"云雾球瓶 · 蕨苔"
                                               config:cfg2
                                                 seed:202ULL
                                             deskSlot:1
                                                error:nil];
    XCTAssertNotNil(b1);
    XCTAssertNotNil(b2);
    id<EBSimulationEngineProtocol> eng1 = [_store engineForBottleID:b1.bottleID];
    id<EBSimulationEngineProtocol> eng2 = [_store engineForBottleID:b2.bottleID];
    XCTestExpectation *advExp = [self expectationWithDescription:@"advance shelf bottles 8d"];
    advExp.expectedFulfillmentCount = 2;
    [eng1 advanceMinutes:8.0 * 1440.0 maxStep:20.0 progress:nil completion:^(EBBottleSnapshot *s, NSArray<EBEcoEvent *> *ev) {
        [advExp fulfill];
    }];
    [eng2 advanceMinutes:8.0 * 1440.0 maxStep:20.0 progress:nil completion:^(EBBottleSnapshot *s, NSArray<EBEcoEvent *> *ev) {
        [advExp fulfill];
    }];
    [self waitForExpectations:@[advExp] timeout:30.0];
    XCTAssertTrue([_store moveBottleToShelf:b1.bottleID error:nil]);
    XCTAssertTrue([_store moveBottleToShelf:b2.bottleID error:nil]);

    // Also place a bottle on Desk Slot 0 (WindowIndirect) and Slot 1 (GrowLamp) to verify physical desk environment
    EBBottleRecord *d0 = [_store createBottleWithName:@"窗畔示教瓶"
                                               config:[EBBottleConfig presetNamed:@"A"]
                                                 seed:303ULL
                                             deskSlot:0
                                                error:nil];
    EBBottleConfig *lampCfg = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
        @"bottleShape": @2,
        @"volumeL": @2.5,
        @"lightPos": @(EBLightGrowLamp),
        @"lightIntensityUmol": @150.0,
    }];
    EBBottleRecord *d1 = [_store createBottleWithName:@"植物灯实验瓶"
                                               config:lampCfg
                                                 seed:404ULL
                                             deskSlot:1
                                                error:nil];
    XCTAssertNotNil(d0);
    XCTAssertNotNil(d1);

    EBDeskViewModel *deskVM = [[EBDeskViewModel alloc] initWithBottleStore:_store clock:_clock];
    EBDeskViewController *deskVC = [[EBDeskViewController alloc] initWithViewModel:deskVM coordinator:nil];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:deskVC];
    win.rootViewController = nav;
    [win makeKeyAndVisible];
    EBPumpMainRunLoop(0.60);
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_desk_env.png"] atomically:YES];

    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [deskVC performSelector:NSSelectorFromString(@"onTapNextSlot")];
    #pragma clang diagnostic pop
    EBPumpMainRunLoop(0.45);
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_desk_growlamp.png"] atomically:YES];

    // Push Shelf onto Nav & verify Shelf specimen plate gallery cards
    EBShelfViewModel *shelfVM = [[EBShelfViewModel alloc] initWithBottleStore:_store speciesRepository:_species];
    XCTAssertEqual(shelfVM.items.count, (NSUInteger)2);
    XCTAssertGreaterThan(shelfVM.items[1].uniqueSpeciesCodes.count, (NSUInteger)0);
    EBShelfViewController *shelfVC = [[EBShelfViewController alloc] initWithViewModel:shelfVM coordinator:nil];
    [nav pushViewController:shelfVC animated:NO];
    [EBLabTheme configureNavigationBarAppearance:nav.navigationBar];
    [nav.view layoutIfNeeded];
    EBPumpMainRunLoop(0.25);
    [nav.view layoutIfNeeded];
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_shelf_gallery.png"] atomically:YES];

    // Pop back to Desk and verify nav bar buttons stay crisp dark ink (not dimmed grey)
    [nav popViewControllerAnimated:NO];
    [EBLabTheme configureTransparentNavigationBarAppearance:nav.navigationBar];
    EBPumpMainRunLoop(0.25);
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_desk_after_shelf.png"] atomically:YES];
    for (UIBarButtonItem *item in deskVC.navigationItem.rightBarButtonItems) {
        XCTAssertNotNil(item.customView);
        XCTAssertEqual(item.customView.tintAdjustmentMode, UIViewTintAdjustmentModeNormal);
        XCTAssertEqualWithAccuracy(item.customView.alpha, 1.0, 0.01);
    }

    // Open Shelf Observation Mode (EBBottleDetailViewController when isOnShelf == YES)
    EBBottleDetailViewModel *detailVM = [[EBBottleDetailViewModel alloc] initWithBottleID:b1.bottleID
                                                                              bottleStore:_store
                                                                               repository:_repo
                                                                                  species:_species
                                                                                    clock:_clock
                                                                                 narrator:_narrator];
    XCTAssertTrue(detailVM.isOnShelf);
    EBAmbientAudioService *audio = [[EBAmbientAudioService alloc] init];
    EBBottleDetailViewController *detailVC = [[EBBottleDetailViewController alloc] initWithViewModel:detailVM
                                                                                         coordinator:nil
                                                                                        ambientAudio:audio];
    [nav pushViewController:detailVC animated:NO];
    [EBLabTheme configureTransparentNavigationBarAppearance:nav.navigationBar];
    EBPumpMainRunLoop(0.35);
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_shelf_detail.png"] atomically:YES];

    // Open redesigned Botanical Cutting Harvest Sheet & capture
    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [detailVC performSelector:NSSelectorFromString(@"onTapHarvestCutting")];
    #pragma clang diagnostic pop
    EBPumpMainRunLoop(0.45);
    UIViewController *presented = detailVC.presentedViewController;
    XCTAssertNotNil(presented);
    [UIImagePNGRepresentation(EBCaptureViewImage(presented.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_cutting_sheet.png"] atomically:YES];
    [presented dismissViewControllerAnimated:NO completion:nil];
    EBPumpMainRunLoop(0.15);

    // Also open Active Desk Detail (d0, non-shelf) to verify floating Care Toolbar above frosted drawer
    EBBottleDetailViewModel *deskDetailVM = [[EBBottleDetailViewModel alloc] initWithBottleID:d0.bottleID
                                                                                  bottleStore:_store
                                                                                   repository:_repo
                                                                                      species:_species
                                                                                        clock:_clock
                                                                                     narrator:_narrator];
    XCTAssertFalse(deskDetailVM.isOnShelf);
    EBBottleDetailViewController *deskDetailVC = [[EBBottleDetailViewController alloc] initWithViewModel:deskDetailVM
                                                                                             coordinator:nil
                                                                                            ambientAudio:audio];
    [nav pushViewController:deskDetailVC animated:NO];
    [EBLabTheme configureTransparentNavigationBarAppearance:nav.navigationBar];
    EBPumpMainRunLoop(0.45);
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_desk_detail_care.png"] atomically:YES];

    // Capture unified EBLabDialogController variants (Sheet + QR Card + Alert) on active Detail
    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [deskDetailVC performSelector:NSSelectorFromString(@"presentRelocateLightSheet")];
    #pragma clang diagnostic pop
    EBPumpMainRunLoop(0.45);
    XCTAssertTrue([deskDetailVC.presentedViewController isKindOfClass:[EBLabDialogController class]]);
    [UIImagePNGRepresentation(EBCaptureViewImage(deskDetailVC.presentedViewController.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_dialog_sheet.png"] atomically:YES];
    [deskDetailVC.presentedViewController dismissViewControllerAnimated:NO completion:nil];
    EBPumpMainRunLoop(0.15);

    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [deskDetailVC performSelector:NSSelectorFromString(@"presentRecipeCodeAlert")];
    #pragma clang diagnostic pop
    EBPumpMainRunLoop(0.45);
    XCTAssertTrue([deskDetailVC.presentedViewController isKindOfClass:[EBLabDialogController class]]);
    [UIImagePNGRepresentation(EBCaptureViewImage(deskDetailVC.presentedViewController.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_dialog_qr.png"] atomically:YES];
    [deskDetailVC.presentedViewController dismissViewControllerAnimated:NO completion:nil];
    EBPumpMainRunLoop(0.15);

    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [deskDetailVC performSelector:NSSelectorFromString(@"confirmDeleteBottle")];
    #pragma clang diagnostic pop
    EBPumpMainRunLoop(0.45);
    XCTAssertTrue([deskDetailVC.presentedViewController isKindOfClass:[EBLabDialogController class]]);
    [UIImagePNGRepresentation(EBCaptureViewImage(deskDetailVC.presentedViewController.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_dialog_alert.png"] atomically:YES];
    [deskDetailVC.presentedViewController dismissViewControllerAnimated:NO completion:nil];
    EBPumpMainRunLoop(0.15);

    // Capture redesigned roomy Creation ViewController (Pages 0, 1, 2, 3 + verify >=420pt scroll height!)
    EBCreationViewModel *r6CreateVM = [[EBCreationViewModel alloc] initWithBottleStore:_store
                                                                     speciesRepository:_species
                                                                              deskSlot:2
                                                                         prefillConfig:nil];
    EBCreationViewController *createVC = [[EBCreationViewController alloc] initWithViewModel:r6CreateVM coordinator:nil];
    [nav pushViewController:createVC animated:NO];
    [EBLabTheme configureTransparentNavigationBarAppearance:nav.navigationBar];
    [nav.view layoutIfNeeded];
    EBPumpMainRunLoop(0.40);
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_creation_p0.png"] atomically:YES];
    UIScrollView *createScroll = [createVC valueForKey:@"_stepScroll"];
    XCTAssertNotNil(createScroll);
    XCTAssertGreaterThanOrEqual(createScroll.bounds.size.height, 420.0,
                                @"Creation scrollable control zone must span >= 420pt (~50%+ of screen)");

    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [createVC performSelector:NSSelectorFromString(@"onTapNext")];
    #pragma clang diagnostic pop
    EBPumpMainRunLoop(0.30);
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_creation_p1.png"] atomically:YES];

    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [createVC performSelector:NSSelectorFromString(@"onTapNext")];
    #pragma clang diagnostic pop
    EBPumpMainRunLoop(0.30);
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_creation_p2.png"] atomically:YES];

    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [createVC performSelector:NSSelectorFromString(@"onTapNext")];
    #pragma clang diagnostic pop
    EBPumpMainRunLoop(0.30);
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_creation_p3.png"] atomically:YES];

    // Capture Codex list & concentric Specimen Plate detail
    EBCodexViewModel *codexVM = [[EBCodexViewModel alloc] initWithBottleStore:_store speciesRepository:_species];
    EBCodexViewController *codexVC = [[EBCodexViewController alloc] initWithViewModel:codexVM];
    [nav pushViewController:codexVC animated:NO];
    [EBLabTheme configureNavigationBarAppearance:nav.navigationBar];
    EBPumpMainRunLoop(0.25);
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_codex_list.png"] atomically:YES];
    [codexVC tableView:codexVC.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    EBPumpMainRunLoop(0.25);
    [UIImagePNGRepresentation(EBCaptureViewImage(nav.view))
        writeToFile:[outDir stringByAppendingPathComponent:@"eb_verify_codex_detail.png"] atomically:YES];

    win.rootViewController = nil;
    win.hidden = YES;
    EBPumpMainRunLoop(0.10);
}

- (void)testCustomThicknessesFoodWebPredationAndNewUnlocks {
    [_store bootstrapIfNeeded];

    // Verify all 14 plants & 4 animals loaded from EcoCore/data/species
    XCTAssertGreaterThanOrEqual(_species.plantSpecies.count, (NSUInteger)14);
    XCTAssertGreaterThanOrEqual(_species.animalSpecies.count, (NSUInteger)4);

    // Custom drainage/charcoal/substrate thickness & bottleShape 5 hex prism
    EBCreationViewModel *vm = [[EBCreationViewModel alloc] initWithBottleStore:_store
                                                             speciesRepository:_species
                                                                      deskSlot:0
                                                                 prefillConfig:nil];
    vm.bottleShape = 5;
    vm.drainageType = EBDrainageGravel;
    vm.drainageThicknessCM = 3.6;
    double highDrainScore = vm.bottleRadarAeration;
    vm.charcoalThicknessCM = 1.4;
    double highMoldDefense = vm.bottleRadarMoldDefense;
    vm.substrateThicknessCM = 4.8;

    vm.drainageType = EBDrainageNone;
    vm.drainageThicknessCM = 0.0;
    vm.charcoalThicknessCM = 0.0;
    XCTAssertGreaterThan(highDrainScore, vm.bottleRadarAeration);
    XCTAssertGreaterThan(highMoldDefense, vm.bottleRadarMoldDefense);

    // Restore custom thicknesses and verify config + contracts
    vm.drainageType = EBDrainageLeca;
    vm.drainageThicknessCM = 3.6;
    vm.charcoalThicknessCM = 1.4;
    EBBottleConfig *cfg = [vm buildConfig];
    XCTAssertEqual(cfg.bottleShape, 5);
    XCTAssertEqualWithAccuracy(cfg.drainageThicknessCM, 3.6, 1e-6);
    XCTAssertEqualWithAccuracy(cfg.charcoalThicknessCM, 1.4, 1e-6);
    XCTAssertEqualWithAccuracy(cfg.substrateThicknessCM, 4.8, 1e-6);

    // Create two bottles -> unlocks animal_2 (snail) & species 11 (peperomia) via createdCount >= 2, and advance 18d for predator/foodweb/rare unlocks
    EBBottleRecord *bFood = [_store createBottleWithName:@"食物网测试瓶" config:cfg seed:2026 deskSlot:1 error:nil];
    XCTAssertNotNil(bFood);
    id<EBSimulationEngineProtocol> eng = [_store engineForBottleID:bFood.bottleID];

    XCTestExpectation *exp = [self expectationWithDescription:@"advance 18d"];
    [eng advanceMinutes:18.0 * 1440.0 maxStep:20.0 progress:nil completion:^(EBBottleSnapshot *s, NSArray<EBEcoEvent *> *ev) {
        [exp fulfill];
    }];
    [self waitForExpectations:@[exp] timeout:30.0];

    EBBottleSnapshot *snap18 = [eng currentSnapshot];
    [_store evaluateProgressionWithSnapshot:snap18 bottleID:bFood.bottleID];
    NSString *diag = [NSString stringWithFormat:@"status=%ld plants=%ld days=%.2f o2=%.3f co2=%.0f wfps=%.2f",
                      (long)snap18.status, (long)snap18.livingPlantCount, snap18.simTimeMinutes / 1440.0,
                      snap18.airO2Frac, snap18.airCO2ppm, snap18.meanSoilWFPS];
    XCTAssertTrue([_store isAnimalSpeciesUnlocked:2], @"%@", diag);
    XCTAssertTrue([_store isAnimalSpeciesUnlocked:3], @"%@", diag);
    XCTAssertTrue([_store isPlantSpeciesUnlocked:10], @"%@", diag);
    XCTAssertTrue([_store isPlantSpeciesUnlocked:11], @"%@", diag);
    XCTAssertTrue([_store isPlantSpeciesUnlocked:12], @"%@", diag);
    XCTAssertTrue([_store isPlantSpeciesUnlocked:13], @"%@", diag);
    XCTAssertGreaterThanOrEqual([_store labContractsSummary].count, (NSUInteger)12);

    // Detail interventions: inoculate snails & predators & prune dead plants
    EBBottleDetailViewModel *dvm = [[EBBottleDetailViewModel alloc] initWithBottleID:bFood.bottleID
                                                                         bottleStore:_store
                                                                          repository:_repo
                                                                             species:_species
                                                                               clock:_clock
                                                                            narrator:_narrator];
    XCTAssertTrue([dvm performInoculateSnailsWithError:nil]);
    XCTAssertTrue([dvm performInoculatePredatorsWithError:nil]);
    XCTAssertGreaterThan(dvm.currentSnapshot.snailCount, (NSInteger)0);
    XCTAssertGreaterThan(dvm.currentSnapshot.predatorCount, (NSInteger)0);
    XCTAssertTrue([dvm.detailedMetricsText containsString:@"蜗牛"]);
    XCTAssertTrue([dvm.detailedMetricsText containsString:@"拟蝎"]);
    XCTAssertTrue(dvm.currentSnapshot.conservation.passed);

    // Prune dead plants if any or ensure API handles clean live state gracefully
    NSError *pruneErr = nil;
    [dvm performPruneDeadPlantsWithError:&pruneErr];
}

@end
