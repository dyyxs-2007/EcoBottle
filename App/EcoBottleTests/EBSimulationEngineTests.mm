#import <XCTest/XCTest.h>
#import "EBSimulationEngine.h"
#import "EBSpeciesRepository.h"
#import "eco_core.h"

#include <vector>

@interface EBTestObserver : NSObject <EBSimulationObserver>
@property (nonatomic, strong) XCTestExpectation *expectation;
@property (nonatomic, strong) EBBottleSnapshot *lastSnapshot;
@property (nonatomic) BOOL notifiedOnMainThread;
@end

@implementation EBTestObserver
- (void)simulationEngine:(id<EBSimulationEngineProtocol>)engine
      didProduceSnapshot:(EBBottleSnapshot *)snapshot
                  events:(NSArray<EBEcoEvent *> *)events {
    self.lastSnapshot = snapshot;
    self.notifiedOnMainThread = [NSThread isMainThread];
    [self.expectation fulfill];
}
@end

@interface EBSimulationEngineTests : XCTestCase
@end

@implementation EBSimulationEngineTests

- (void)testSnapshotMatchesDirectCCoreAndNotifiesOnMainThread {
    EBSpeciesRepository *species = [EBSpeciesRepository defaultRepository];
    XCTAssertEqual(species.plantSpecies.count, (NSUInteger)10);
    XCTAssertEqual(species.animalSpecies.count, (NSUInteger)2);
    XCTAssertEqual(species.substrates.count, (NSUInteger)6);

    EBBottleConfig *cfg = [EBBottleConfig presetNamed:@"A"];
    const uint64_t seed = 424242ULL;

    // 1. Direct C simulation for 144 steps (24 sim hours)
    std::vector<eco_config_t> cCfg(1);
    EBFillCoreConfig(&cCfg[0], cfg, species);
    eco_world_t *rawWorld = eco_create(&cCfg[0], seed);
    XCTAssertTrue(rawWorld != NULL);
    eco_advance(rawWorld, 1440.0, 10.0);
    std::vector<eco_snapshot_t> cSnap(1);
    eco_snapshot(rawWorld, &cSnap[0]);

    // 2. ObjC++ bridge simulation with same config + seed
    EBSimulationEngine *engine = [[EBSimulationEngine alloc] initWithSpeciesRepository:species engineID:@"test-match"];
    NSError *err = nil;
    XCTAssertTrue([engine startWithConfig:cfg seed:seed error:&err], @"%@", err);

    EBTestObserver *obs = [[EBTestObserver alloc] init];
    obs.expectation = [self expectationWithDescription:@"observer notified"];
    [engine addObserver:obs];

    XCTestExpectation *done = [self expectationWithDescription:@"advance complete"];
    __block EBBottleSnapshot *ocSnap = nil;
    [engine advanceMinutes:1440.0 maxStep:10.0 progress:nil completion:^(EBBottleSnapshot *snapshot, NSArray<EBEcoEvent *> *events) {
        ocSnap = snapshot;
        [done fulfill];
    }];
    [self waitForExpectations:@[obs.expectation, done] timeout:10.0];

    XCTAssertTrue(obs.notifiedOnMainThread);
    XCTAssertNotNil(ocSnap);
    XCTAssertEqual(ocSnap.stepCount, cSnap[0].step_count);
    XCTAssertEqualWithAccuracy(ocSnap.simTimeMinutes, cSnap[0].sim_time_minutes, 1e-12);
    XCTAssertEqualWithAccuracy(ocSnap.airO2Frac, cSnap[0].air_o2_frac, 1e-12);
    XCTAssertEqualWithAccuracy(ocSnap.airCO2ppm, cSnap[0].air_co2_ppm, 1e-12);
    XCTAssertEqualWithAccuracy(ocSnap.airRH, cSnap[0].air_rh, 1e-12);
    XCTAssertEqualWithAccuracy(ocSnap.airTempC, cSnap[0].air_temp_c, 1e-12);
    XCTAssertEqualWithAccuracy(ocSnap.totalPlantCarbonG, cSnap[0].total_plant_carbon_g, 1e-12);
    XCTAssertEqual(ocSnap.livingPlantCount, cSnap[0].living_plant_count);
    XCTAssertTrue(ocSnap.conservation.passed);
    XCTAssertLessThan(ocSnap.conservation.relErrCarbon, 1e-9);
    XCTAssertLessThan(ocSnap.conservation.relErrOxygen, 1e-9);
    XCTAssertLessThan(ocSnap.conservation.relErrWater, 1e-9);

    eco_destroy(rawWorld);
}

@end
