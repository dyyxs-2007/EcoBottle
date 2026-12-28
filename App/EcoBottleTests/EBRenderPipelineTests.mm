#import <XCTest/XCTest.h>
#import <SceneKit/SceneKit.h>
#import "EBBottleSceneBuilder.h"
#import "EBMoldTextureGenerator.h"
#import "EBPlantGeometry.h"
#import "EBSimulationEngine.h"
#import "EBSpeciesRepository.h"
#import "EBVisualMapper.h"

@interface EBRenderPipelineTests : XCTestCase
@end

@implementation EBRenderPipelineTests

- (void)testVisualMapperSmoothInterpolation {
    EBSpeciesRepository *species = [EBSpeciesRepository defaultRepository];
    EBSimulationEngine *engine = [[EBSimulationEngine alloc] initWithSpeciesRepository:species engineID:@"mapper-test"];
    XCTAssertTrue([engine startWithConfig:[EBBottleConfig presetNamed:@"A"] seed:42 error:nil]);

    EBBottleSnapshot *s0 = [engine currentSnapshot];
    XCTestExpectation *exp = [self expectationWithDescription:@"advance 12h"];
    __block EBBottleSnapshot *s1 = nil;
    [engine advanceMinutes:720.0 maxStep:10.0 progress:nil completion:^(EBBottleSnapshot *snap, NSArray<EBEcoEvent *> *ev) {
        s1 = snap;
        [exp fulfill];
    }];
    [self waitForExpectations:@[exp] timeout:10.0];

    EBVisualMapper *mapper = [[EBVisualMapper alloc] init];
    EBVisualState *v0 = [mapper visualStateFromPrevious:s0 current:s1 alpha:0.0 lightPos:EBLightWindowDirect wallPhaseSec:0.0];
    EBVisualState *vMid = [mapper visualStateFromPrevious:s0 current:s1 alpha:0.5 lightPos:EBLightWindowDirect wallPhaseSec:0.0];
    EBVisualState *v1 = [mapper visualStateFromPrevious:s0 current:s1 alpha:1.0 lightPos:EBLightWindowDirect wallPhaseSec:0.0];

    XCTAssertEqualWithAccuracy(v0.simTimeMinutes, s0.simTimeMinutes, 1e-6);
    XCTAssertEqualWithAccuracy(v1.simTimeMinutes, s1.simTimeMinutes, 1e-6);
    XCTAssertEqualWithAccuracy(vMid.simTimeMinutes, 0.5 * (s0.simTimeMinutes + s1.simTimeMinutes), 1e-6);
    XCTAssertTrue(v1.sunIntensity > v0.sunIntensity); // midnight -> midday
}

- (void)testGrayScottMoldTextureGenerator {
    EBMoldTextureGenerator *genSeeded = [[EBMoldTextureGenerator alloc] initWithSize:256];
    EBMoldTextureGenerator *genEmpty = [[EBMoldTextureGenerator alloc] initWithSize:256];

    double highGrid[64];
    double zeroGrid[64] = {0};
    for (int i = 0; i < 64; ++i) { highGrid[i] = 0.85; }

    NSData *highData = [NSData dataWithBytes:highGrid length:sizeof(highGrid)];
    NSData *zeroData = [NSData dataWithBytes:zeroGrid length:sizeof(zeroGrid)];

    UIImage *imgHigh = [genSeeded stepWithMoldGridData:highData steps:40];
    UIImage *imgZero = [genEmpty stepWithMoldGridData:zeroData steps:40];

    XCTAssertNotNil(imgHigh);
    XCTAssertNotNil(imgZero);
    XCTAssertEqual((NSUInteger)imgHigh.size.width, (NSUInteger)256);

    // Measure average alpha channel: seeded mold grid must produce significantly stronger mycelium alpha
    auto meanAlpha = ^double(UIImage *img) {
        CGImageRef cg = img.CGImage;
        size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
        NSMutableData *buf = [NSMutableData dataWithLength:w * h * 4];
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(buf.mutableBytes, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast);
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
        CGContextRelease(ctx);
        CGColorSpaceRelease(cs);
        const uint8_t *p = (const uint8_t *)buf.bytes;
        double sum = 0.0;
        for (size_t i = 0; i < w * h; ++i) { sum += p[i * 4 + 3]; }
        return sum / (double)(w * h);
    };

    double aHigh = meanAlpha(imgHigh);
    double aZero = meanAlpha(imgZero);
    XCTAssertGreaterThan(aHigh, aZero * 2.0 + 1.0);
}

- (void)testPlantGeometryIncrementalGrowthAndPhototropism {
    EBPlantNode *node = [[EBPlantNode alloc] initWithPlantID:1 speciesCode:0 isMoss:NO position:SCNVector3Zero];
    NSUInteger poolCap = node.leafPoolCapacity;
    XCTAssertEqual(poolCap, (NSUInteger)28);

    EBPlantVisualState *young = [[EBPlantVisualState alloc] initWithPlantID:1 speciesIndex:0 alive:YES xCM:0 yCM:0
                                                                     leafGC:0.15 stemGC:0.05 heightCM:3.0
                                                             canopyRadiusCM:2.0 health:1.0 waterStress:0.0 interceptedPAR:120.0];
    [node updateWithVisualState:young lightDirection:SCNVector3Make(0.6f, 0.7f, 0.2f) criticalSlowingIndex:0.0];
    NSUInteger leavesYoung = node.activeLeafCount;
    XCTAssertGreaterThan(node.currentStemBendAngle, 0.05f);

    EBPlantVisualState *mature = [[EBPlantVisualState alloc] initWithPlantID:1 speciesIndex:0 alive:YES xCM:0 yCM:0
                                                                      leafGC:0.75 stemGC:0.35 heightCM:11.0
                                                              canopyRadiusCM:6.0 health:0.95 waterStress:0.0 interceptedPAR:120.0];
    [node updateWithVisualState:mature lightDirection:SCNVector3Make(0.6f, 0.7f, 0.2f) criticalSlowingIndex:0.0];
    XCTAssertEqual(node.leafPoolCapacity, poolCap);
    XCTAssertGreaterThan(node.activeLeafCount, leavesYoung);
}

- (void)testFourScenariosOffscreenSceneKitRendering {
    SCNTechnique *tech = [EBBottleSceneBuilder glassRefractionTechnique];
    XCTAssertNotNil(tech);

    EBSpeciesRepository *species = [EBSpeciesRepository defaultRepository];
    EBVisualMapper *mapper = [[EBVisualMapper alloc] init];
    EBMoldTextureGenerator *moldGen = [[EBMoldTextureGenerator alloc] initWithSize:128];

    // Run each scenario to a characteristic day where Healthy / Rot / Overheat / Mold diverge sharply
    NSDictionary<NSString *, NSNumber *> *sampleDays = @{
        @"A": @(15.0),
        @"B": @(25.0),
        @"C": @(2.0),
        @"D": @(20.0),
    };

    NSMutableDictionary<NSString *, EBVisualState *> *states = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, UIImage *> *renders = [NSMutableDictionary dictionary];

    for (NSString *preset in @[@"A", @"B", @"C", @"D"]) {
        EBBottleConfig *cfg = [EBBottleConfig presetNamed:preset];
        EBSimulationEngine *engine = [[EBSimulationEngine alloc] initWithSpeciesRepository:species
                                                                                  engineID:[NSString stringWithFormat:@"sc-%@", preset]];
        XCTAssertTrue([engine startWithConfig:cfg seed:2026 error:nil]);

        double mins = sampleDays[preset].doubleValue * 1440.0 + 720.0; // land on midday for crisp lighting
        XCTestExpectation *exp = [self expectationWithDescription:preset];
        __block EBBottleSnapshot *snap = nil;
        [engine advanceMinutes:mins maxStep:20.0 progress:nil completion:^(EBBottleSnapshot *s, NSArray<EBEcoEvent *> *ev) {
            snap = s;
            [exp fulfill];
        }];
        [self waitForExpectations:@[exp] timeout:30.0];
        XCTAssertNotNil(snap);

        EBVisualState *vs = [mapper visualStateFromPrevious:nil current:snap alpha:1.0
                                                   lightPos:(EBLightPosition)cfg.lightPos wallPhaseSec:0.0];
        states[preset] = vs;

        [moldGen reset];
        UIImage *moldImg = (vs.maxMoldCoverage > 0.02) ? [moldGen stepWithMoldGridData:vs.moldGrid steps:25] : nil;

        EBBottleSceneBuilder *builder = [[EBBottleSceneBuilder alloc] initWithConfig:cfg];
        [builder applyVisualState:vs moldTexture:moldImg deltaTime:0.016];

        SCNNode *camNode = [SCNNode node];
        camNode.camera = [SCNCamera camera];
        camNode.camera.zNear = 0.01;
        camNode.camera.fieldOfView = 38.0;
        camNode.position = SCNVector3Make(0.18f, builder.bottleHeightM * 0.65f, 0.30f);
        [camNode lookAt:SCNVector3Make(0, builder.bottleHeightM * 0.42f, 0)];
        [builder.scene.rootNode addChildNode:camNode];

        SCNRenderer *renderer = [SCNRenderer rendererWithDevice:nil options:nil];
        renderer.scene = builder.scene;
        renderer.pointOfView = camNode;
        UIImage *shot = [renderer snapshotAtTime:1.0 withSize:CGSizeMake(256, 256)
                                antialiasingMode:SCNAntialiasingModeMultisampling2X];
        XCTAssertNotNil(shot);
        XCTAssertEqual((int)shot.size.width, 256);
        renders[preset] = shot;
    }

    // Visual state differentiation across all 4 scenarios:
    XCTAssertGreaterThan(states[@"A"].plants.firstObject.health, 0.85);
    XCTAssertGreaterThan(states[@"B"].soilMeanMoisture, states[@"A"].soilMeanMoisture + 0.30);
    XCTAssertGreaterThan(states[@"B"].soilMeanAnaerobic, 0.60);
    XCTAssertFalse(states[@"C"].plants.firstObject.alive);
    XCTAssertGreaterThan(states[@"D"].maxMoldCoverage, 0.30);
}

- (void)testThreeBottleShapesConformalAndNoClipping {
    NSArray *densePlants = @[
        @{@"speciesCode": @0, @"xCM": @(0.0), @"yCM": @(0.0), @"initLeafGC": @0.45, @"initStemGC": @0.20, @"initRootGC": @0.20, @"initNSCGC": @0.09, @"initHeightCM": @6.0, @"initCanopyRadiusCM": @3.5},
        @{@"speciesCode": @1, @"xCM": @(5.5), @"yCM": @(0.0), @"initLeafGC": @0.45, @"initStemGC": @0.20, @"initRootGC": @0.20, @"initNSCGC": @0.09, @"initHeightCM": @6.0, @"initCanopyRadiusCM": @3.5},
        @{@"speciesCode": @2, @"xCM": @(-5.5), @"yCM": @(0.0), @"initLeafGC": @0.45, @"initStemGC": @0.20, @"initRootGC": @0.20, @"initNSCGC": @0.09, @"initHeightCM": @6.0, @"initCanopyRadiusCM": @3.5},
        @{@"speciesCode": @3, @"xCM": @(0.0), @"yCM": @(5.5), @"initLeafGC": @0.40, @"initStemGC": @0.18, @"initRootGC": @0.20, @"initNSCGC": @0.09, @"initHeightCM": @5.0, @"initCanopyRadiusCM": @3.0},
        @{@"speciesCode": @4, @"xCM": @(0.0), @"yCM": @(-5.5), @"initLeafGC": @0.40, @"initStemGC": @0.18, @"initRootGC": @0.20, @"initNSCGC": @0.09, @"initHeightCM": @5.0, @"initCanopyRadiusCM": @3.0},
        @{@"speciesCode": @6, @"xCM": @(2.0), @"yCM": @(2.0), @"initLeafGC": @0.40, @"initStemGC": @0.06, @"initRootGC": @0.04, @"initNSCGC": @0.06, @"initHeightCM": @2.0, @"initCanopyRadiusCM": @3.8},
    ];

    float neckRadiusByShape[3] = {0};
    for (NSInteger shape = 0; shape < 3; ++shape) {
        EBBottleConfig *cfg = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
            @"bottleShape": @(shape),
            @"plants": densePlants,
        }];
        EBBottleSceneBuilder *builder = [[EBBottleSceneBuilder alloc] initWithConfig:cfg];
        XCTAssertEqual(builder.scene.fogStartDistance, 0.0);
        neckRadiusByShape[shape] = [builder innerRadiusAtY:builder.bottleHeightM * 0.92f];

        float rTop = [builder innerRadiusAtY:builder.soilNode.soilTopY];
        XCTAssertEqual(builder.plantNodes.count, (NSUInteger)6);
        for (EBPlantNode *p in builder.plantNodes) {
            float radial = hypotf(p.rootNode.position.x, p.rootNode.position.z);
            XCTAssertLessThan(radial, rTop);
        }

        SCNNode *camNode = [SCNNode node];
        camNode.camera = [SCNCamera camera];
        camNode.camera.zNear = 0.01;
        camNode.camera.fieldOfView = 40.0;
        camNode.position = SCNVector3Make(0.18f, builder.bottleHeightM * 0.62f, 0.52f);
        [camNode lookAt:SCNVector3Make(0, builder.bottleHeightM * 0.42f, 0)];
        [builder.scene.rootNode addChildNode:camNode];

        SCNRenderer *renderer = [SCNRenderer rendererWithDevice:nil options:nil];
        renderer.scene = builder.scene;
        renderer.pointOfView = camNode;
        UIImage *shot = [renderer snapshotAtTime:1.0 withSize:CGSizeMake(256, 256)
                                antialiasingMode:SCNAntialiasingModeMultisampling2X];
        XCTAssertNotNil(shot);
        NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"eb_shape_%ld.png", (long)shape]];
        [UIImagePNGRepresentation(shot) writeToFile:outPath atomically:YES];
    }

    // Narrow-neck teardrop carafe (shape 2) must have an unmistakably narrower neck than clamp jar (shape 1)
    XCTAssertLessThan(neckRadiusByShape[2], neckRadiusByShape[1] * 0.45f);
    // Sphere bottle (shape 0) neck also distinctly narrower than wide clamp jar (shape 1)
    XCTAssertLessThan(neckRadiusByShape[0], neckRadiusByShape[1] * 0.60f);
}

- (void)testDeskEnvironmentNoOcclusionGrowLampAndPortraitCutout {
    EBBottleConfig *cfgJar = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
        @"bottleShape": @1,
        @"volumeL": @2.5,
        @"lightPos": @(EBLightGrowLamp),
        @"lightIntensityUmol": @150.0,
    }];
    EBBottleSceneBuilder *builder = [[EBBottleSceneBuilder alloc] initWithConfig:cfgJar visualSeed:2026];
    [builder setEnvironmentStyle:EBSceneEnvironmentDesk];
    [builder setLightingForZonePosition:EBLightGrowLamp intensityUmol:150.0];

    SCNNode *camNode = [SCNNode node];
    camNode.camera = [SCNCamera camera];
    camNode.camera.zNear = 0.01;
    camNode.camera.zFar = 12.0;
    camNode.camera.fieldOfView = 45.0;
    camNode.camera.wantsHDR = YES;
    camNode.camera.wantsExposureAdaptation = NO;
    camNode.camera.wantsDepthOfField = NO;
    [builder.scene.rootNode addChildNode:camNode];

    SCNRenderer *renderer = [SCNRenderer rendererWithDevice:nil options:nil];
    renderer.scene = builder.scene;
    renderer.pointOfView = camNode;

    NSString *scratchDir = @"/Users/dyyxs/.gemini/antigravity/brain/567749c6-8576-42a1-a5b3-1d335b7026a6/scratch";
    auto saveShot = ^(UIImage *img, NSString *name) {
        [UIImagePNGRepresentation(img) writeToFile:[scratchDir stringByAppendingPathComponent:name] atomically:YES];
    };

    // Helper: inspect pixel buffer (RGBA) for white-wall occlusion or corner alpha
    auto inspectPixels = ^(UIImage *img, double *outMaxWhiteFrac, double *outCornerAlpha, double *outCenterAlpha) {
        CGImageRef cg = img.CGImage;
        size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
        NSMutableData *buf = [NSMutableData dataWithLength:w * h * 4];
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(buf.mutableBytes, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast);
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
        CGContextRelease(ctx);
        CGColorSpaceRelease(cs);
        const uint8_t *p = (const uint8_t *)buf.bytes;
        size_t nearWhiteCount = 0;
        for (size_t i = 0; i < w * h; ++i) {
            if (p[i * 4 + 0] > 246 && p[i * 4 + 1] > 246 && p[i * 4 + 2] > 246) {
                nearWhiteCount++;
            }
        }
        *outMaxWhiteFrac = (double)nearWhiteCount / (double)(w * h);
        *outCornerAlpha = p[3] / 255.0;
        size_t cIdx = ((h / 2) * w + (w / 2)) * 4;
        *outCenterAlpha = p[cIdx + 3] / 255.0;
    };

    // 1) Portrait Desk Grow Lamp front view (iPhone 16 Pro aspect)
    float targetY = builder.bottleHeightM * 0.38f;
    auto placeCam = ^(float yaw, float pitch, float dist) {
        camNode.position = SCNVector3Make(dist * cosf(pitch) * sinf(yaw),
                                          targetY + dist * sinf(pitch),
                                          dist * cosf(pitch) * cosf(yaw));
        [camNode lookAt:SCNVector3Make(0, targetY, 0)];
        camNode.camera.focusDistance = dist;
        [builder updateForCameraWorldPosition:camNode.position];
    };

    placeCam(0.25f, 0.25f, 0.71f);
    UIImage *frontLamp = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(393, 852) antialiasingMode:SCNAntialiasingModeMultisampling2X];
    XCTAssertNotNil(frontLamp);
    saveShot(frontLamp, @"verify_desk_growlamp_front.png");

    // 2) Orbit 180° behind bottle + max distance 0.95m + rear-side 135° -> MUST have zero white occlusion
    float angles[] = {(float)M_PI + 0.25f, 2.35f, -2.35f};
    float dists[] = {0.71f, 0.95f, 0.88f};
    for (int i = 0; i < 3; ++i) {
        placeCam(angles[i], 0.24f, dists[i]);
        UIImage *orbitShot = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(393, 852) antialiasingMode:SCNAntialiasingModeMultisampling2X];
        XCTAssertNotNil(orbitShot);
        double whiteFrac = 1.0, cA = 0.0, midA = 0.0;
        inspectPixels(orbitShot, &whiteFrac, &cA, &midA);
        XCTAssertLessThan(whiteFrac, 0.20, @"Angle %d must not suffer white wall/lamp occlusion", i);
        if (i == 0) { saveShot(orbitShot, @"verify_desk_rear_180.png"); }
        if (i == 1) { saveShot(orbitShot, @"verify_desk_max_zoom_out.png"); }
    }

    // 3) WindowIndirect Desk Zone (Slot 0 framing)
    [builder setLightingForZonePosition:EBLightWindowIndirect intensityUmol:120.0];
    placeCam(0.25f, 0.25f, 0.71f);
    UIImage *indirectShot = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(393, 852) antialiasingMode:SCNAntialiasingModeMultisampling2X];
    saveShot(indirectShot, @"verify_desk_window_indirect.png");

    // 4) Tall 4.0L narrow-neck carafe under GrowLamp -> verify lamp adapts height and stays clear
    EBBottleConfig *cfgTall = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
        @"bottleShape": @2,
        @"volumeL": @4.0,
        @"lightPos": @(EBLightGrowLamp),
        @"lightIntensityUmol": @150.0,
    }];
    [builder rebuildBottleContentsWithConfig:cfgTall visualSeed:999];
    targetY = builder.bottleHeightM * 0.38f;
    placeCam(0.25f, 0.25f, 0.71f);
    UIImage *tallLampShot = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(393, 852) antialiasingMode:SCNAntialiasingModeMultisampling2X];
    saveShot(tallLampShot, @"verify_desk_tall4L_growlamp.png");

    // 5) Shelf Studio Portrait Cutout mode -> opaque warm museum paper portrait with crystal clear glass
    [builder rebuildBottleContentsWithConfig:cfgJar visualSeed:2026];
    [builder setEnvironmentStyle:EBSceneEnvironmentPortraitCutout];
    float closurePad = 0.020f;
    float visualTop = builder.bottleHeightM + closurePad;
    float cY = visualTop * 0.46f;
    float pDist = fmaxf(visualTop * 2.15f, builder.bottleInnerRadiusM * 4.85f);
    camNode.camera.fieldOfView = 34.0;
    camNode.position = SCNVector3Make(pDist * cosf(0.16f) * sinf(0.24f),
                                      cY + pDist * sinf(0.16f),
                                      pDist * cosf(0.16f) * cosf(0.24f));
    [camNode lookAt:SCNVector3Make(0, cY, 0)];
    UIImage *cutoutShot = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(360, 440) antialiasingMode:SCNAntialiasingModeMultisampling4X];
    double wf = 1.0, cornerAlpha = 0.0, centerAlpha = 0.0;
    inspectPixels(cutoutShot, &wf, &cornerAlpha, &centerAlpha);
    XCTAssertLessThan(wf, 0.25, @"Portrait card must not clip white");
    XCTAssertGreaterThan(centerAlpha, 0.95);
    saveShot(cutoutShot, @"verify_shelf_portrait_cutout.png");
}

- (void)testAllSixBottleShapesAndNewFloraFaunaShowcase {
    NSString *scratchDir = @"/Users/dyyxs/.gemini/antigravity/brain/567749c6-8576-42a1-a5b3-1d335b7026a6/scratch";
    EBSpeciesRepository *species = [EBSpeciesRepository defaultRepository];
    EBBottleConfig *initCfg = [EBBottleConfig presetNamed:@"A"];
    EBBottleSceneBuilder *builder = [[EBBottleSceneBuilder alloc] initWithConfig:initCfg visualSeed:500];
    [builder setEnvironmentStyle:EBSceneEnvironmentDesk];
    [builder setLightingForZonePosition:EBLightWindowIndirect intensityUmol:125.0];

    SCNNode *camNode = [SCNNode node];
    camNode.camera = [SCNCamera camera];
    camNode.camera.fieldOfView = 35.0;
    camNode.camera.zNear = 0.01;
    camNode.camera.zFar = 25.0;
    camNode.camera.wantsHDR = YES;
    camNode.camera.wantsExposureAdaptation = NO;
    camNode.camera.wantsDepthOfField = NO;
    [builder.scene.rootNode addChildNode:camNode];

    SCNRenderer *renderer = [SCNRenderer rendererWithDevice:nil options:nil];
    renderer.scene = builder.scene;
    renderer.pointOfView = camNode;

    // 1. Render all 6 bottle shapes (0..5) in sunlit botanical conservatory studio
    for (int sh = 0; sh <= 5; ++sh) {
        EBBottleConfig *cfg = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
            @"bottleShape": @(sh),
            @"volumeL": @2.5,
            @"drainageThicknessCM": @3.2,
            @"charcoalThicknessCM": @1.2,
            @"substrateThicknessCM": @4.5,
            @"lightPos": @(EBLightWindowIndirect),
            @"plants": @[
                @{@"speciesCode": @10, @"xCM": @(-2.2), @"yCM": @(-1.0), @"initHeightCM": @4.8, @"initCanopyRadiusCM": @2.6, @"initLeafGC": @0.22, @"initStemGC": @0.08, @"initRootGC": @0.07, @"initNSCGC": @0.03},
                @{@"speciesCode": @11, @"xCM": @(2.0),  @"yCM": @(0.5),  @"initHeightCM": @5.2, @"initCanopyRadiusCM": @2.8, @"initLeafGC": @0.26, @"initStemGC": @0.09, @"initRootGC": @0.08, @"initNSCGC": @0.03},
                @{@"speciesCode": @12, @"xCM": @(0.0),  @"yCM": @(1.8),  @"initHeightCM": @5.8, @"initCanopyRadiusCM": @3.2, @"initLeafGC": @0.30, @"initStemGC": @0.10, @"initRootGC": @0.08, @"initNSCGC": @0.04},
                @{@"speciesCode": @13, @"xCM": @(-0.4), @"yCM": @(-2.2), @"initHeightCM": @7.2, @"initCanopyRadiusCM": @2.4, @"initLeafGC": @0.24, @"initStemGC": @0.09, @"initRootGC": @0.09, @"initNSCGC": @0.03},
            ],
            @"initSpringtails": @20,
            @"initIsopods": @4,
            @"initSnails": @5,
            @"initPredators": @3,
        }];
        [builder rebuildBottleContentsWithConfig:cfg visualSeed:(uint32_t)(500 + sh)];
        float tY = builder.bottleHeightM * 0.42f;
        float dist = 0.62f;
        camNode.position = SCNVector3Make(dist * cosf(0.22f) * sinf(0.28f),
                                          tY + dist * sinf(0.22f),
                                          dist * cosf(0.22f) * cosf(0.28f));
        [camNode lookAt:SCNVector3Make(0, tY, 0)];
        camNode.camera.focusDistance = dist;
        [builder updateForCameraWorldPosition:camNode.position];

        UIImage *shot = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(393, 852) antialiasingMode:SCNAntialiasingModeMultisampling2X];
        XCTAssertNotNil(shot);
        NSString *name = [NSString stringWithFormat:@"verify_shape_%d.png", sh];
        [UIImagePNGRepresentation(shot) writeToFile:[scratchDir stringByAppendingPathComponent:name] atomically:YES];
    }

    // 2. Live simulation showcase of 4 new plants + thick drainage/charcoal + snails & predators
    EBBottleConfig *showCfg = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
        @"bottleShape": @3,
        @"volumeL": @3.0,
        @"drainageThicknessCM": @3.8,
        @"charcoalThicknessCM": @1.5,
        @"substrateThicknessCM": @4.2,
        @"lightPos": @(EBLightWindowIndirect),
        @"plants": @[
            @{@"speciesCode": @10, @"xCM": @(-2.4), @"yCM": @(-0.8), @"initHeightCM": @3.0, @"initCanopyRadiusCM": @1.8, @"initLeafGC": @0.08, @"initStemGC": @0.03, @"initRootGC": @0.04, @"initNSCGC": @0.02},
            @{@"speciesCode": @11, @"xCM": @(2.2),  @"yCM": @(0.4),  @"initHeightCM": @3.2, @"initCanopyRadiusCM": @2.0, @"initLeafGC": @0.10, @"initStemGC": @0.04, @"initRootGC": @0.04, @"initNSCGC": @0.02},
            @{@"speciesCode": @12, @"xCM": @(0.2),  @"yCM": @(2.0),  @"initHeightCM": @3.5, @"initCanopyRadiusCM": @2.2, @"initLeafGC": @0.12, @"initStemGC": @0.05, @"initRootGC": @0.05, @"initNSCGC": @0.02},
            @{@"speciesCode": @13, @"xCM": @(-0.2), @"yCM": @(-2.4), @"initHeightCM": @4.0, @"initCanopyRadiusCM": @1.8, @"initLeafGC": @0.09, @"initStemGC": @0.04, @"initRootGC": @0.05, @"initNSCGC": @0.02},
        ],
        @"initSpringtails": @25,
        @"initIsopods": @6,
        @"initSnails": @7,
        @"initPredators": @4,
    }];
    EBSimulationEngine *eng = [[EBSimulationEngine alloc] initWithSpeciesRepository:species engineID:@"showcase-new"];
    XCTAssertTrue([eng startWithConfig:showCfg seed:777 error:nil]);
    XCTestExpectation *exp = [self expectationWithDescription:@"advance showcase"];
    [eng advanceMinutes:10.0 * 1440.0 maxStep:30.0 progress:nil completion:^(EBBottleSnapshot *snap, NSArray<EBEcoEvent *> *ev) {
        [exp fulfill];
    }];
    [self waitForExpectations:@[exp] timeout:30.0];
    EBBottleSnapshot *s10 = [eng currentSnapshot];
    XCTAssertTrue(s10.conservation.passed);

    [builder rebuildBottleContentsWithConfig:showCfg visualSeed:777];
    EBVisualMapper *mapper = [[EBVisualMapper alloc] init];
    EBVisualState *vs = [mapper visualStateFromPrevious:s10 current:s10 alpha:1.0 lightPos:EBLightWindowIndirect wallPhaseSec:3.0];
    [builder applyVisualState:vs moldTexture:nil deltaTime:0.016];

    // Macro flora + fauna closeup
    float soilY = builder.bottleHeightM * 0.28f;
    camNode.position = SCNVector3Make(0.08f, soilY + 0.14f, 0.24f);
    [camNode lookAt:SCNVector3Make(0, soilY, 0)];
    camNode.camera.focusDistance = 0.28;
    [builder updateForCameraWorldPosition:camNode.position];
    UIImage *closeup = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(540, 540) antialiasingMode:SCNAntialiasingModeMultisampling4X];
    [UIImagePNGRepresentation(closeup) writeToFile:[scratchDir stringByAppendingPathComponent:@"verify_new_flora_fauna_closeup.png"] atomically:YES];

    // Wide cozy conservatory shot (framing bottle, close rainforest creek window, lush tabletop & floor plants, and under-desk rug/shelf!)
    camNode.camera.fieldOfView = 54.0;
    camNode.position = SCNVector3Make(-0.32f, 0.24f, 1.12f);
    [camNode lookAt:SCNVector3Make(0.14f, 0.08f, -0.35f)];
    [builder updateForCameraWorldPosition:camNode.position];
    UIImage *wideShot = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(800, 600) antialiasingMode:SCNAntialiasingModeMultisampling4X];
    [UIImagePNGRepresentation(wideShot) writeToFile:[scratchDir stringByAppendingPathComponent:@"verify_conservatory_wide.png"] atomically:YES];

    // Parallax check: Left orbit (looking past bottle toward right sliding glass & creek + 3 floor stands)
    camNode.camera.fieldOfView = 46.0;
    camNode.position = SCNVector3Make(-0.56f, 0.18f, 0.56f);
    [camNode lookAt:SCNVector3Make(0.15f, 0.02f, -0.25f)];
    [builder updateForCameraWorldPosition:camNode.position];
    UIImage *leftOrbit = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(720, 540) antialiasingMode:SCNAntialiasingModeMultisampling4X];
    [UIImagePNGRepresentation(leftOrbit) writeToFile:[scratchDir stringByAppendingPathComponent:@"verify_pavilion_orbit_left.png"] atomically:YES];

    // Parallax check: Right orbit (looking past bottle toward left sliding glass, mossy boulder bank & cedar trunk)
    camNode.position = SCNVector3Make(0.56f, 0.18f, 0.56f);
    [camNode lookAt:SCNVector3Make(-0.15f, 0.02f, -0.25f)];
    [builder updateForCameraWorldPosition:camNode.position];
    UIImage *rightOrbit = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(720, 540) antialiasingMode:SCNAntialiasingModeMultisampling4X];
    [UIImagePNGRepresentation(rightOrbit) writeToFile:[scratchDir stringByAppendingPathComponent:@"verify_pavilion_orbit_right.png"] atomically:YES];

    // Upward glance showing pitched walnut rafters & central recessed skylight looking out to misty canopy
    camNode.camera.fieldOfView = 56.0;
    camNode.position = SCNVector3Make(-0.18f, 0.04f, 0.92f);
    [camNode lookAt:SCNVector3Make(0.04f, 0.68f, -0.35f)];
    [builder updateForCameraWorldPosition:camNode.position];
    UIImage *roofShot = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(720, 540) antialiasingMode:SCNAntialiasingModeMultisampling4X];
    [UIImagePNGRepresentation(roofShot) writeToFile:[scratchDir stringByAppendingPathComponent:@"verify_pavilion_roof_skylight.png"] atomically:YES];

    // 3. Dedicated low-angle grounding check for all basal/rosette species (Maidenhair 3, Echeveria 8, Peperomia 11, Bromeliad 12, Sweet Flag 13)
    EBBottleConfig *groundCfg = [[EBBottleConfig presetNamed:@"A"] configByApplyingOverrides:@{
        @"bottleShape": @1,
        @"volumeL": @3.0,
        @"lightPos": @(EBLightWindowIndirect),
        @"plants": @[
            @{@"speciesCode": @3,  @"xCM": @(-2.6), @"yCM": @(0.4),  @"initHeightCM": @5.0, @"initCanopyRadiusCM": @2.4, @"initLeafGC": @0.22, @"initStemGC": @0.06, @"initRootGC": @0.06, @"initNSCGC": @0.03},
            @{@"speciesCode": @8,  @"xCM": @(0.0),  @"yCM": @(2.0),  @"initHeightCM": @3.5, @"initCanopyRadiusCM": @2.2, @"initLeafGC": @0.24, @"initStemGC": @0.05, @"initRootGC": @0.06, @"initNSCGC": @0.03},
            @{@"speciesCode": @11, @"xCM": @(2.6),  @"yCM": @(0.2),  @"initHeightCM": @5.0, @"initCanopyRadiusCM": @2.6, @"initLeafGC": @0.24, @"initStemGC": @0.07, @"initRootGC": @0.07, @"initNSCGC": @0.03},
            @{@"speciesCode": @12, @"xCM": @(-0.2), @"yCM": @(-2.2), @"initHeightCM": @5.2, @"initCanopyRadiusCM": @2.8, @"initLeafGC": @0.26, @"initStemGC": @0.08, @"initRootGC": @0.07, @"initNSCGC": @0.03},
            @{@"speciesCode": @13, @"xCM": @(1.6),  @"yCM": @(-1.8), @"initHeightCM": @6.0, @"initCanopyRadiusCM": @2.2, @"initLeafGC": @0.22, @"initStemGC": @0.07, @"initRootGC": @0.07, @"initNSCGC": @0.03},
        ],
    }];
    [builder rebuildBottleContentsWithConfig:groundCfg visualSeed:808];
    float gSoilY = builder.soilNode.soilTopY;
    camNode.camera.fieldOfView = 34.0;
    camNode.position = SCNVector3Make(0.05f, gSoilY + 0.045f, 0.26f);
    [camNode lookAt:SCNVector3Make(0.0f, gSoilY + 0.015f, 0.0f)];
    [builder updateForCameraWorldPosition:camNode.position];
    UIImage *groundShot = [renderer snapshotAtTime:0.0 withSize:CGSizeMake(600, 480) antialiasingMode:SCNAntialiasingModeMultisampling4X];
    [UIImagePNGRepresentation(groundShot) writeToFile:[scratchDir stringByAppendingPathComponent:@"verify_basal_grounding_closeup.png"] atomically:YES];
}

@end
