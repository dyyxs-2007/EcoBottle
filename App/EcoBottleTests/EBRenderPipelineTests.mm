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

@end
