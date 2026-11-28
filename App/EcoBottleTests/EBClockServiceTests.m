#import <XCTest/XCTest.h>
#import "EBClockService.h"
#import "EBSimulationEngine.h"
#import "EBSQLiteBottleRepository.h"
#import "EBSpeciesRepository.h"

@interface EBClockServiceTests : XCTestCase
@end

@implementation EBClockServiceTests

- (void)testIndependentDeskAndShelfSpeedsAndOfflineSummary {
    EBSpeciesRepository *species = [EBSpeciesRepository defaultRepository];
    NSString *dbPath = [NSTemporaryDirectory() stringByAppendingPathComponent:
                        [NSString stringWithFormat:@"eb_clock_%@.sqlite", NSUUID.UUID.UUIDString]];
    EBSQLiteBottleRepository *repo = [[EBSQLiteBottleRepository alloc] initWithPath:dbPath error:nil];
    EBEventNarrator *narrator = [[EBEventNarrator alloc] initWithSpeciesRepository:species];
    EBClockService *clock = [[EBClockService alloc] initWithRepository:repo narrator:narrator];

    EBBottleConfig *cfg = [EBBottleConfig presetNamed:@"A"];
    EBBottleRecord *deskRec = [[EBBottleRecord alloc] initWithBottleID:@"desk" name:@"Desk"
                                                              location:EBBottleLocationDesk
                                                             timeScale:24.0 seed:11 paramVersion:1
                                                             createdAt:0 lastWallTimestamp:0
                                                        lastSimMinutes:0 config:cfg];
    EBBottleRecord *shelfRec = [[EBBottleRecord alloc] initWithBottleID:@"shelf" name:@"Shelf"
                                                               location:EBBottleLocationShelf
                                                              timeScale:1.0 seed:11 paramVersion:1
                                                              createdAt:0 lastWallTimestamp:0
                                                         lastSimMinutes:0 config:cfg];

    EBSimulationEngine *deskEngine = [[EBSimulationEngine alloc] initWithSpeciesRepository:species engineID:@"desk"];
    EBSimulationEngine *shelfEngine = [[EBSimulationEngine alloc] initWithSpeciesRepository:species engineID:@"shelf"];
    XCTAssertTrue([deskEngine startWithConfig:cfg seed:11 error:nil]);
    XCTAssertTrue([shelfEngine startWithConfig:cfg seed:11 error:nil]);

    [clock registerRecord:deskRec engine:deskEngine];
    [clock registerRecord:shelfRec engine:shelfEngine];

    XCTestExpectation *tickDone = [self expectationWithDescription:@"tick done"];
    [clock tickWithWallDelta:600.0 completion:^{ [tickDone fulfill]; }];
    [self waitForExpectations:@[tickDone] timeout:10.0];

    EBBottleSnapshot *deskSnap = [deskEngine currentSnapshot];
    EBBottleSnapshot *shelfSnap = [shelfEngine currentSnapshot];
    // 600s wall * 24x = 240 sim min; 600s wall * 1x = 10 sim min
    XCTAssertEqualWithAccuracy(deskSnap.simTimeMinutes, 240.0, 1e-6);
    XCTAssertEqualWithAccuracy(shelfSnap.simTimeMinutes, 10.0, 1e-6);

    // Offline catch-up for 1 real hour -> desk advances 24 sim hours and produces summary
    XCTestExpectation *catchUpDone = [self expectationWithDescription:@"catch-up done"];
    __block NSArray<EBOfflineSummary *> *summaries = nil;
    [clock catchUpWithWallSeconds:3600.0 progress:nil completion:^(NSArray<EBOfflineSummary *> *res) {
        summaries = res;
        [catchUpDone fulfill];
    }];
    [self waitForExpectations:@[catchUpDone] timeout:15.0];

    XCTAssertEqual(summaries.count, (NSUInteger)2);
    EBOfflineSummary *deskSummary = nil;
    for (EBOfflineSummary *s in summaries) {
        if ([s.bottleID isEqualToString:@"desk"]) { deskSummary = s; }
    }
    XCTAssertNotNil(deskSummary);
    XCTAssertEqualWithAccuracy(deskSummary.simulatedMinutes, 1440.0, 1e-6);
    XCTAssertTrue(deskSummary.lines.count > 0);
    XCTAssertTrue(deskSummary.endSnapshot.conservation.passed);

    [[NSFileManager defaultManager] removeItemAtPath:dbPath error:nil];
}

@end
