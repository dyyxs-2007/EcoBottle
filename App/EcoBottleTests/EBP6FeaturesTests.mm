#import <XCTest/XCTest.h>
#import <SceneKit/SceneKit.h>
#import "EBBottleSceneBuilder.h"
#import "EBProceduralTextures.h"
#import "EBRecipeCodeService.h"
#import "EBReplicationGuideRenderer.h"
#import "EBTimelapseExporter.h"
#import "EBAchievementService.h"
#import "EBTwinBottleViewModel.h"
#import "EBSimulationEngine.h"
#import "EBSpeciesRepository.h"
#import "eco_core.h"

@interface EBP6FeaturesTests : XCTestCase
@end

@implementation EBP6FeaturesTests

- (void)testClearGlassMaterialAndInitialVisiblePlantsAndTextureCaching {
    EBBottleConfig *cfg = [EBBottleConfig presetNamed:@"A"];
    EBBottleSceneBuilder *builder = [[EBBottleSceneBuilder alloc] initWithConfig:cfg];

    XCTAssertNotNil(builder.glassMaterial);
    XCTAssertEqual(builder.glassMaterial.transparencyMode, SCNTransparencyModeAOne);
    XCTAssertLessThan(builder.glassMaterial.transparency, 1.0);
    XCTAssertFalse(builder.glassMaterial.writesToDepthBuffer);

    XCTAssertGreaterThan(builder.plantNodes.count, (NSUInteger)0);
    for (EBPlantNode *node in builder.plantNodes) {
        XCTAssertGreaterThan(node.activeLeafCount, (NSUInteger)0);
    }

    // Texture caching returns identical pointers on repeated calls
    UIImage *l1 = [EBProceduralTextures leafDiffuseTextureForSpeciesCode:0];
    UIImage *l2 = [EBProceduralTextures leafDiffuseTextureForSpeciesCode:0];
    XCTAssertTrue(l1 == l2);
    UIImage *e1 = [EBProceduralTextures indoorEnvironmentTexture];
    UIImage *e2 = [EBProceduralTextures indoorEnvironmentTexture];
    XCTAssertTrue(e1 == e2);
}

- (void)testRecipeCodeBase58RoundtripAndQRCode {
    EBBottleConfig *cfg = [EBBottleConfig presetNamed:@"A"];
    NSError *err = nil;
    NSString *code = [EBRecipeCodeService encodeConfig:cfg seed:987654321ULL error:&err];
    XCTAssertNotNil(code);
    XCTAssertTrue([code hasPrefix:@"ECO-"]);

    EBBottleConfig *decoded = nil;
    uint64_t decodedSeed = 0;
    XCTAssertTrue([EBRecipeCodeService decodeRecipeCode:code outConfig:&decoded outSeed:&decodedSeed error:&err]);
    XCTAssertNotNil(decoded);
    XCTAssertEqual(decodedSeed, 987654321ULL);
    XCTAssertEqualWithAccuracy(decoded.volumeL, cfg.volumeL, 1e-6);
    XCTAssertEqualWithAccuracy(decoded.initialWaterML, cfg.initialWaterML, 1e-6);
    XCTAssertEqual(decoded.plants.count, cfg.plants.count);

    UIImage *qr = [EBRecipeCodeService qrCodeImageForRecipeCode:code size:160.0];
    XCTAssertNotNil(qr);
    XCTAssertEqual((NSInteger)qr.size.width, 160);
}

- (void)testReplicationGuideRendererProducesChecklistImage {
    EBBottleConfig *cfg = [EBBottleConfig presetNamed:@"A"];
    EBSpeciesRepository *sp = [EBSpeciesRepository defaultRepository];
    NSString *code = [EBRecipeCodeService encodeConfig:cfg seed:42 error:nil];
    UIImage *guide = [EBReplicationGuideRenderer renderGuideImageForBottleName:@"测试生态瓶"
                                                                        config:cfg
                                                                       species:sp
                                                                    recipeCode:code];
    XCTAssertNotNil(guide);
    XCTAssertGreaterThan(guide.size.width, 500.0);
    XCTAssertGreaterThan(guide.size.height, 800.0);
}

- (void)testTimelapseExporterWritesValidMP4 {
    EBBottleConfig *cfg = [EBBottleConfig presetNamed:@"A"];
    EBSpeciesRepository *sp = [EBSpeciesRepository defaultRepository];
    EBSimulationEngine *eng = [[EBSimulationEngine alloc] initWithSpeciesRepository:sp engineID:@"tl-test"];
    XCTAssertTrue([eng startWithConfig:cfg seed:101 error:nil]);

    NSMutableArray<EBBottleSnapshot *> *snaps = [NSMutableArray array];
    [snaps addObject:[eng currentSnapshot]];
    for (int i = 0; i < 4; ++i) {
        XCTestExpectation *stepExp = [self expectationWithDescription:@"step"];
        [eng advanceMinutes:720.0 maxStep:20.0 progress:nil completion:^(EBBottleSnapshot *s, NSArray<EBEcoEvent *> *ev) {
            if (s) { [snaps addObject:s]; }
            [stepExp fulfill];
        }];
        [self waitForExpectations:@[stepExp] timeout:10.0];
    }

    XCTestExpectation *exp = [self expectationWithDescription:@"export mp4"];
    __block NSURL *videoURL = nil;
    __block NSError *exportErr = nil;
    [EBTimelapseExporter exportTimelapseWithConfig:cfg
                                         snapshots:snaps
                                        bottleName:@"TimelapseTest"
                                        renderSize:CGSizeMake(320, 480)
                                               fps:12
                                          progress:nil
                                        completion:^(NSURL *url, NSError *error) {
        videoURL = url;
        exportErr = error;
        [exp fulfill];
    }];
    [self waitForExpectations:@[exp] timeout:30.0];

    XCTAssertNil(exportErr);
    XCTAssertNotNil(videoURL);
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:videoURL.path error:nil];
    XCTAssertGreaterThan([attrs[NSFileSize] unsignedLongLongValue], 2048ULL);
    [[NSFileManager defaultManager] removeItemAtURL:videoURL error:nil];
}

- (void)testTwinBottleBifurcationAndAchievements {
    NSString *suite = [NSString stringWithFormat:@"com.ecobottle.p6tests.%@", [[NSUUID UUID] UUIDString]];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    EBAchievementService *ach = [[EBAchievementService alloc] initWithUserDefaults:defaults];
    EBSpeciesRepository *sp = [EBSpeciesRepository defaultRepository];

    // Water +15% on a borderline moisture bottle (480 mL, no drainage) triggers divergence vs baseline
    EBBottleConfig *border = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
        @"initialWaterML": @(500.0),
        @"drainageType": @(EBDrainageNone),
        @"drainageThicknessCM": @(0.0),
    }];
    EBTwinBottleViewModel *twin = [[EBTwinBottleViewModel alloc] initWithBaseConfig:border
                                                                                seed:2026
                                                                             species:sp
                                                                        achievements:ach];
    [twin resetWithTweakMode:EBTwinTweakWaterPlus15];

    XCTestExpectation *exp = [self expectationWithDescription:@"twin advance"];
    [twin advanceBothByDays:35.0 completion:^{
        [exp fulfill];
    }];
    [self waitForExpectations:@[exp] timeout:30.0];

    XCTAssertGreaterThan(twin.history.count, (NSUInteger)5);

    // Evaluate Prophet, Latimer, Biosphere 2 achievement paths
    [ach recordEarlyWarningObservedForBottleID:@"b-warn"];
    NSDictionary *collapsedDict = @{
        @"simTimeMinutes": @(20.0 * 1440.0),
        @"stepCount": @100,
        @"airO2Frac": @0.17,
        @"airCO2ppm": @4000.0,
        @"airRH": @0.90,
        @"airTempC": @24.0,
        @"glassTempC": @22.0,
        @"condensedWaterG": @3.0,
        @"totalSoilWaterG": @250.0,
        @"meanSoilWFPS": @0.75,
        @"meanSoilAnaerobic": @0.5,
        @"meanSoilToxGC": @0.2,
        @"charcoalRemainingFrac": @0.2,
        @"meanMoldCoverage": @0.1,
        @"maxMoldCoverage": @0.2,
        @"totalPlantCarbonG": @0.0,
        @"criticalIndex": @0.5,
        @"springtailCount": @0,
        @"isopodCount": @0,
        @"livingPlantCount": @0,
        @"plantCount": @1,
        @"status": @(EBBottleStatusCollapsed),
        @"conservation": @{@"passed": @YES},
        @"plants": @[],
    };
    EBBottleSnapshot *collapsedSnap = [[EBBottleSnapshot alloc] initWithDictionary:collapsedDict];
    EBEcoEvent *aerobicLowO2 = [[EBEcoEvent alloc] initWithDictionary:@{
        @"type": @(EBEcoEventLowO2),
        @"simTimeMinutes": @(20.0 * 1440.0),
        @"value": @0.17,
        @"subjectIndex": @0,
        @"dominantFluxIDs": @[@(ECO_FLUX_AEROBIC_DECOMP)],
        @"dominantFluxValues": @[@1.0],
    }];
    [ach evaluateSnapshot:collapsedSnap events:@[aerobicLowO2] bottleID:@"b-warn"];
    XCTAssertTrue([ach isUnlocked:EBAchievementProphet]);
    XCTAssertTrue([ach isUnlocked:EBAchievementBiosphere2]);

    NSMutableDictionary *latimerDict = [collapsedDict mutableCopy];
    latimerDict[@"simTimeMinutes"] = @(62.0 * 1440.0);
    latimerDict[@"livingPlantCount"] = @2;
    latimerDict[@"status"] = @(EBBottleStatusHealthy);
    EBBottleSnapshot *latimerSnap = [[EBBottleSnapshot alloc] initWithDictionary:latimerDict];
    [ach evaluateSnapshot:latimerSnap events:@[] bottleID:@"b-lat"];
    XCTAssertTrue([ach isUnlocked:EBAchievementLatimer]);

    [defaults removePersistentDomainForName:suite];
}

@end
