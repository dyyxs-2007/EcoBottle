#import <XCTest/XCTest.h>
#import "EBSimulationEngine.h"
#import "EBSQLiteBottleRepository.h"
#import "EBSpeciesRepository.h"

@interface EBPersistenceDeterminismTests : XCTestCase
@end

@implementation EBPersistenceDeterminismTests

- (void)testSQLiteSaveReloadContinuesIdenticallyToUninterruptedRun {
    EBSpeciesRepository *species = [EBSpeciesRepository defaultRepository];
    EBBottleConfig *cfg = [EBBottleConfig presetNamed:@"A"];
    const uint64_t seed = 987654321ULL;

    // 1. Uninterrupted 1000-step reference engine
    EBSimulationEngine *refEngine = [[EBSimulationEngine alloc] initWithSpeciesRepository:species engineID:@"ref"];
    XCTAssertTrue([refEngine startWithConfig:cfg seed:seed error:nil]);
    XCTestExpectation *refDone = [self expectationWithDescription:@"ref 1000 steps"];
    [refEngine advanceMinutes:10000.0 maxStep:10.0 progress:nil
                   completion:^(EBBottleSnapshot *snapshot, NSArray<EBEcoEvent *> *events) { [refDone fulfill]; }];
    [self waitForExpectations:@[refDone] timeout:15.0];
    EBBottleSnapshot *refSnap = [refEngine currentSnapshot];
    NSData *refBytes = [refEngine serializeState];

    // 2. Interrupted engine: 500 steps -> save to SQLite -> destroy -> reload -> 500 steps
    NSString *dbPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
                        [NSString stringWithFormat:@"eb_test_%@.sqlite", NSUUID.UUID.UUIDString]];
    NSError *err = nil;
    EBSQLiteBottleRepository *repo = [[EBSQLiteBottleRepository alloc] initWithPath:dbPath error:&err];
    XCTAssertNotNil(repo, @"%@", err);

    NSString *bid = @"bottle-persisted-1";
    EBBottleRecord *rec = [[EBBottleRecord alloc] initWithBottleID:bid name:@"Test" location:EBBottleLocationDesk
                                                         timeScale:24.0 seed:seed paramVersion:1
                                                         createdAt:100.0 lastWallTimestamp:100.0
                                                    lastSimMinutes:0.0 config:cfg];
    XCTAssertTrue([repo saveBottle:rec error:&err], @"%@", err);

    @autoreleasepool {
        EBSimulationEngine *part1 = [[EBSimulationEngine alloc] initWithSpeciesRepository:species engineID:@"part1"];
        XCTAssertTrue([part1 startWithConfig:cfg seed:seed error:&err], @"%@", err);
        XCTestExpectation *p1Done = [self expectationWithDescription:@"part1 500 steps"];
        __block NSArray<EBEcoEvent *> *p1Events = nil;
        __block EBBottleSnapshot *p1Snap = nil;
        [part1 advanceMinutes:5000.0 maxStep:10.0 progress:nil
                   completion:^(EBBottleSnapshot *snapshot, NSArray<EBEcoEvent *> *events) {
            p1Snap = snapshot;
            p1Events = events;
            [p1Done fulfill];
        }];
        [self waitForExpectations:@[p1Done] timeout:15.0];

        NSData *savedBlob = [part1 serializeState];
        XCTAssertNotNil(savedBlob);
        XCTAssertTrue([repo saveWorldState:savedBlob forBottleID:bid simMinutes:p1Snap.simTimeMinutes error:&err], @"%@", err);
        XCTAssertTrue([repo appendHourlySnapshot:p1Snap forBottleID:bid simHour:83 error:&err], @"%@", err);
        XCTAssertTrue([repo appendEvents:p1Events forBottleID:bid error:&err], @"%@", err);
    }

    // Reload into a brand-new repository instance & brand-new engine
    EBSQLiteBottleRepository *repo2 = [[EBSQLiteBottleRepository alloc] initWithPath:dbPath error:&err];
    XCTAssertNotNil(repo2, @"%@", err);
    EBBottleRecord *loadedRec = [repo2 fetchBottleWithID:bid error:&err];
    XCTAssertNotNil(loadedRec, @"%@", err);
    NSData *loadedBlob = [repo2 loadWorldStateForBottleID:bid error:&err];
    XCTAssertNotNil(loadedBlob, @"%@", err);
    NSArray<EBBottleSnapshot *> *hourly = [repo2 fetchHourlySnapshotsForBottleID:bid limit:10 error:&err];
    XCTAssertEqual(hourly.count, (NSUInteger)1);

    EBSimulationEngine *part2 = [[EBSimulationEngine alloc] initWithSpeciesRepository:species engineID:@"part2"];
    XCTAssertTrue([part2 restoreFromSerializedState:loadedBlob config:loadedRec.config error:&err], @"%@", err);
    XCTestExpectation *p2Done = [self expectationWithDescription:@"part2 500 steps"];
    [part2 advanceMinutes:5000.0 maxStep:10.0 progress:nil
               completion:^(EBBottleSnapshot *snapshot, NSArray<EBEcoEvent *> *events) { [p2Done fulfill]; }];
    [self waitForExpectations:@[p2Done] timeout:15.0];

    EBBottleSnapshot *resSnap = [part2 currentSnapshot];
    NSData *resBytes = [part2 serializeState];

    XCTAssertEqualObjects(resBytes, refBytes, @"Restored world must produce bit-identical state");
    XCTAssertEqual(resSnap.stepCount, refSnap.stepCount);
    XCTAssertEqualWithAccuracy(resSnap.totalPlantCarbonG, refSnap.totalPlantCarbonG, 1e-12);
    XCTAssertEqualWithAccuracy(resSnap.airCO2ppm, refSnap.airCO2ppm, 1e-12);
    XCTAssertEqualWithAccuracy(resSnap.airO2Frac, refSnap.airO2Frac, 1e-12);

    [repo close];
    [repo2 close];
    [[NSFileManager defaultManager] removeItemAtPath:dbPath error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:[dbPath stringByAppendingString:@"-wal"] error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:[dbPath stringByAppendingString:@"-shm"] error:nil];
}

@end
