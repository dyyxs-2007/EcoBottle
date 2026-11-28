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

@end
