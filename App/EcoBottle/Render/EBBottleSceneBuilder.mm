#import "EBBottleSceneBuilder.h"
#import "EBProceduralTextures.h"
#import "EBShaderModifiers.h"
#include <math.h>
#include <vector>

static const NSUInteger kEBLightMaskSolid = (1u << 0);
static const NSUInteger kEBLightMaskGlass = (1u << 1);

static inline SCNVector3 EBVAdd(SCNVector3 a, SCNVector3 b) { return SCNVector3Make(a.x + b.x, a.y + b.y, a.z + b.z); }
static inline SCNVector3 EBVSub(SCNVector3 a, SCNVector3 b) { return SCNVector3Make(a.x - b.x, a.y - b.y, a.z - b.z); }
static inline SCNVector3 EBVMul(SCNVector3 a, float s) { return SCNVector3Make(a.x * s, a.y * s, a.z * s); }
static inline float EBVLen(SCNVector3 a) { return sqrtf(a.x * a.x + a.y * a.y + a.z * a.z); }
static inline float EBVDot(SCNVector3 a, SCNVector3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static inline SCNVector3 EBVNorm(SCNVector3 a) {
    float l = EBVLen(a);
    return (l > 1e-6f) ? SCNVector3Make(a.x / l, a.y / l, a.z / l) : SCNVector3Make(0, 1, 0);
}
static inline SCNVector3 EBVCross(SCNVector3 a, SCNVector3 b) {
    return SCNVector3Make(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x);
}

@implementation EBBottleSceneBuilder {
    SCNMaterial *_glassMaterial;
    SCNNode *_ambientLightNode;
    SCNNode *_fillLightNode;
    SCNNode *_rimLightNode;
    SCNNode *_growLampLightNode;
    SCNNode *_deskNode;
    SCNNode *_coasterNode;
    SCNNode *_innerCoasterShadowNode;
    SCNNode *_roomNode;
    SCNNode *_tablePropsNode;
    SCNNode *_foregroundLeafNode;
    SCNNode *_wallShelfNode;
    SCNMaterial *_wallMat;
    SCNMaterial *_windowPaneMat;
    SCNMaterial *_windowSkyMat;
    SCNMaterial *_skylightCapMat;
    SCNMaterial *_exteriorMistMat;
    SCNMaterial *_windowMidMat;
    SCNMaterial *_windowNearMat;
    SCNNode *_windowOutsideNode;
    SCNNode *_wallSunWashNode;
    SCNNode *_contactShadowNode;
    SCNNode *_sunPatchNode;
    SCNNode *_growLampNode;
    SCNMaterial *_growLampBulbMat;
    SCNVector3 _growLampHeadWorldPos;
    SCNNode *_selectionRingNode;
    UIColor *_studioBgColor;
    NSMutableArray<EBPlantNode *> *_mutablePlants;
    NSInteger _bottleShape;
    EBSceneEnvironmentStyle _environmentStyle;
    EBLightPosition _currentLightPos;
    double _currentLightUmol;
    double _lastPlantStateSimMinutes;
    BOOL _plantsNeedInitialSync;
    BOOL _hasSmoothedDiurnal;
    double _smoothedSunIntensity;
    double _smoothedAmbientIntensity;
    SCNVector3 _smoothedSunDir;
    uint32_t _visualSeed;
    float _tapShake;
    float _lastDropletPhase;
}

+ (uint32_t)visualSeedForIdentifier:(nullable NSString *)identifier config:(EBBottleConfig *)config {
    uint32_t h = 2166136261u;
    auto mixByte = [&](uint8_t b) {
        h ^= b;
        h *= 16777619u;
    };
    auto mixDouble = [&](double v) {
        int64_t q = (int64_t)llround(v * 100.0);
        for (int i = 0; i < 8; ++i) { mixByte((uint8_t)((q >> (i * 8)) & 0xFF)); }
    };

    if (identifier.length > 0) {
        const char *utf8 = identifier.UTF8String;
        if (utf8) {
            for (const unsigned char *p = (const unsigned char *)utf8; *p; ++p) {
                mixByte(*p);
            }
        }
    } else if (config) {
        mixDouble(config.volumeL);
        mixDouble(config.substrateThicknessCM);
        mixDouble(config.drainageThicknessCM);
        mixDouble(config.charcoalThicknessCM);
        mixDouble(config.decorStoneG);
        mixDouble(config.decorWoodGC);
        mixByte((uint8_t)config.bottleShape);
        mixByte((uint8_t)config.drainageType);
        for (NSNumber *n in config.substrateFracs) { mixDouble(n.doubleValue); }
        for (EBPlantPlacement *pl in config.plants) {
            mixByte((uint8_t)(pl.speciesCode & 0xFF));
            mixDouble(pl.xCM);
            mixDouble(pl.yCM);
        }
    }
    h ^= h >> 16;
    h *= 0x7feb352du;
    h ^= h >> 15;
    return (h == 0u) ? 0x9E3779B9u : h;
}

+ (float)innerRadiusForNormalizedY:(float)t shape:(NSInteger)shape baseRadius:(float)rIn {
    t = fmaxf(0.0f, fminf(1.0f, t));
    if (shape == 0) {
        // C1-continuous blown spherical globe + smooth flat-base fillet + slender corked neck
        auto globeR = [&](float tv) -> float {
            float dy = (tv - 0.42f) / 0.46f;
            float arc = sqrtf(fmaxf(0.04f, 1.0f - dy * dy));
            return rIn * (0.36f + 0.68f * arc);
        };
        float rNeck = rIn * 0.36f;
        float rAt08 = globeR(0.08f);
        float rAt72 = globeR(0.72f);
        if (t < 0.08f) {
            float u = t / 0.08f;
            float s = sinf(u * (float)M_PI * 0.5f);
            float rBase = rIn * 0.58f;
            return rBase + (rAt08 - rBase) * s;
        }
        if (t <= 0.72f) {
            return globeR(t);
        }
        if (t <= 0.88f) {
            float u = (t - 0.72f) / 0.16f;
            float s = 0.5f - 0.5f * cosf(u * (float)M_PI);
            return rAt72 + (rNeck - rAt72) * s;
        }
        if (t <= 0.95f) {
            return rNeck;
        }
        float u = (t - 0.95f) / 0.05f;
        return rNeck + rIn * 0.022f * sinf(u * (float)M_PI * 0.5f);
    } else if (shape == 2) {
        // Refined graceful teardrop decanter with plump base, smooth S-curve shoulder, slender neck & subtle rolled lip
        float rNeck = rIn * 0.30f;
        if (t < 0.06f) {
            float u = t / 0.06f;
            float s = sinf(u * (float)M_PI * 0.5f);
            return rIn * (0.76f + 0.22f * s);
        } else if (t < 0.34f) {
            float u = (t - 0.06f) / 0.28f;
            float swell = sinf(u * (float)M_PI);
            return rIn * (0.98f + 0.07f * swell);
        } else if (t <= 0.76f) {
            float u = (t - 0.34f) / 0.42f;
            float s = 0.5f - 0.5f * cosf(u * (float)M_PI);
            return rIn * 0.98f + (rNeck - rIn * 0.98f) * s;
        } else if (t <= 0.94f) {
            return rNeck;
        } else {
            float u = (t - 0.94f) / 0.06f;
            return rNeck + rIn * 0.022f * sinf(u * (float)M_PI * 0.5f);
        }
    } else if (shape == 3) {
        // Classic Victorian Apothecary bell-shoulder jar
        float rMouth = rIn * 0.62f;
        if (t < 0.06f) {
            float u = t / 0.06f;
            return rIn * (0.86f + 0.10f * sinf(u * (float)M_PI * 0.5f));
        } else if (t <= 0.58f) {
            return rIn * 0.96f;
        } else if (t <= 0.84f) {
            float u = (t - 0.58f) / 0.26f;
            float s = 0.5f - 0.5f * cosf(u * (float)M_PI);
            return rIn * 0.96f + (rMouth - rIn * 0.96f) * s;
        } else if (t <= 0.95f) {
            return rMouth;
        } else {
            float u = (t - 0.95f) / 0.05f;
            return rMouth + rIn * 0.022f * sinf(u * (float)M_PI * 0.5f);
        }
    } else if (shape == 4) {
        // Authentic C1-smooth blown Erlenmeyer laboratory conical flask (zero polygon kinks!)
        float rBase = rIn * 1.05f;
        float rNeck = rIn * 0.34f;
        if (t < 0.11f) {
            float u = t / 0.11f;
            float rBot = rIn * 0.84f;
            return rBot + (rBase - rBot) * sinf(u * (float)M_PI * 0.5f);
        } else if (t <= 0.78f) {
            // Smoothly ease off base tangent into cone line, then polynomial smooth-max fillet into vertical neck
            float uCone = (t - 0.11f) / 0.57f;
            float easeStart = (uCone < 0.12f) ? (uCone * uCone / 0.24f) : (uCone - 0.06f);
            float rCone = rBase + (rNeck - rBase) * fminf(1.35f, fmaxf(0.0f, easeStart / 0.94f));
            float k = rIn * 0.14f;
            float h = fmaxf(k - fabsf(rCone - rNeck), 0.0f) / k;
            return fmaxf(rCone, rNeck) + h * h * k * 0.25f;
        } else if (t <= 0.94f) {
            return rNeck;
        } else {
            float u = (t - 0.94f) / 0.06f;
            return rNeck + rIn * 0.025f * sinf(u * (float)M_PI * 0.5f);
        }
    } else if (shape == 5) {
        // Architectural hexagonal Wardian prism terrarium (inner apothem)
        float rBody = rIn * 0.94f;
        float rMouth = rIn * 0.68f;
        if (t < 0.04f) {
            float u = t / 0.04f;
            return rIn * (0.88f + 0.06f * u);
        } else if (t <= 0.72f) {
            return rBody;
        } else if (t <= 0.92f) {
            float u = (t - 0.72f) / 0.20f;
            return rBody + (rMouth - rBody) * u;
        } else {
            return rMouth;
        }
    } else {
        float rNeck = rIn * 0.82f;
        if (t < 0.06f) {
            float u = t / 0.06f;
            float s = sinf(u * (float)M_PI * 0.5f);
            return rIn * (0.84f + 0.16f * s);
        } else if (t <= 0.75f) {
            return rIn;
        } else if (t <= 0.89f) {
            float u = (t - 0.75f) / 0.14f;
            float s = 0.5f - 0.5f * cosf(u * (float)M_PI);
            return rIn + (rNeck - rIn) * s;
        } else {
            return rNeck;
        }
    }
}

- (float)innerRadiusAtY:(float)y {
    float t = fmaxf(0.0f, fminf(1.0f, y / fmaxf(0.05f, _bottleHeightM)));
    return [EBBottleSceneBuilder innerRadiusForNormalizedY:t shape:_bottleShape baseRadius:_bottleInnerRadiusM];
}

- (instancetype)initWithConfig:(EBBottleConfig *)config {
    return [self initWithConfig:config visualSeed:[EBBottleSceneBuilder visualSeedForIdentifier:nil config:config]];
}

- (instancetype)initWithConfig:(EBBottleConfig *)config visualSeed:(uint32_t)visualSeed {
    self = [super init];
    if (self) {
        _visualSeed = (visualSeed == 0u) ? [EBBottleSceneBuilder visualSeedForIdentifier:nil config:config] : visualSeed;
        _scene = [SCNScene scene];
        _studioBgColor = [UIColor colorWithRed:0.935 green:0.925 blue:0.895 alpha:1.0];
        _scene.background.contents = _studioBgColor;
        _scene.fogStartDistance = 0.0;
        _scene.fogEndDistance = 0.0;
        _scene.lightingEnvironment.contents = [EBProceduralTextures indoorEnvironmentTexture];
        _scene.lightingEnvironment.intensity = 1.15;

        [self updateDimensionsForConfig:config];
        _currentLightPos = (EBLightPosition)config.lightPos;
        _currentLightUmol = config.lightIntensityUmol;
        [self buildDeskAndLights];
        [self buildBottleAndContentsWithConfig:config];
        [self setLightingForZonePosition:(EBLightPosition)config.lightPos intensityUmol:config.lightIntensityUmol];
    }
    return self;
}

- (void)updateDimensionsForConfig:(EBBottleConfig *)config {
    _bottleShape = config.bottleShape;
    double volCM3 = MAX(500.0, config.volumeL * 1000.0);
    double rCM = cbrt(volCM3 / (2.2 * M_PI));
    double hCM = 2.2 * rCM;
    if (config.bottleShape == 0) {
        rCM = cbrt((3.0 * volCM3) / (3.4 * M_PI));
        hCM = 1.95 * rCM;
    } else if (config.bottleShape == 2) {
        rCM = cbrt(volCM3 / (2.5 * M_PI));
        hCM = 2.85 * rCM;
    } else if (config.bottleShape == 3) {
        rCM = cbrt(volCM3 / (2.05 * M_PI));
        hCM = 2.05 * rCM;
    } else if (config.bottleShape == 4) {
        rCM = cbrt(volCM3 / (1.65 * M_PI));
        hCM = 2.65 * rCM;
    } else if (config.bottleShape == 5) {
        rCM = cbrt(volCM3 / (2.35 * M_PI));
        hCM = 2.35 * rCM;
    }
    _bottleInnerRadiusM = (float)(rCM * 0.01);
    _bottleHeightM = (float)(hCM * 0.01);
}

- (void)rebuildBottleContentsWithConfig:(EBBottleConfig *)config {
    uint32_t seed = [EBBottleSceneBuilder visualSeedForIdentifier:nil config:config];
    [self rebuildBottleContentsWithConfig:config visualSeed:seed];
}

- (void)rebuildBottleContentsWithConfig:(EBBottleConfig *)config visualSeed:(uint32_t)visualSeed {
    [SCNTransaction begin];
    [SCNTransaction setDisableActions:YES];
    _visualSeed = (visualSeed == 0u) ? [EBBottleSceneBuilder visualSeedForIdentifier:nil config:config] : visualSeed;
    [_bottleRootNode removeFromParentNode];
    [self updateDimensionsForConfig:config];
    [self updateContactShadowSize];
    [self rebuildGrowLampGeometryForBottleHeight:_bottleHeightM bottleRadius:_bottleInnerRadiusM];
    [self buildBottleAndContentsWithConfig:config];
    [self setLightingForZonePosition:(EBLightPosition)config.lightPos intensityUmol:config.lightIntensityUmol];
    [SCNTransaction commit];
}

- (void)buildDeskAndLights {
    // 1) Concept C Wabi-Sabi Compact Smoked-Walnut Workbench (1.06m x 0.66m, serene clean tabletop)
    _deskNode = [SCNNode node];
    [_scene.rootNode addChildNode:_deskNode];

    SCNMaterial *deskMat = [SCNMaterial material];
    deskMat.lightingModelName = SCNLightingModelPhysicallyBased;
    deskMat.diffuse.contents = [EBProceduralTextures woodDeskTexture];
    deskMat.diffuse.contentsTransform = SCNMatrix4MakeScale(1.8f, 1.25f, 1.0f);
    deskMat.diffuse.wrapS = SCNWrapModeRepeat;
    deskMat.diffuse.wrapT = SCNWrapModeRepeat;
    deskMat.normal.contents = [EBProceduralTextures woodDeskNormalTexture];
    deskMat.normal.contentsTransform = SCNMatrix4MakeScale(1.8f, 1.25f, 1.0f);
    deskMat.normal.wrapS = SCNWrapModeRepeat;
    deskMat.normal.wrapT = SCNWrapModeRepeat;
    deskMat.normal.intensity = 0.28;
    deskMat.roughness.contents = [EBProceduralTextures woodDeskRoughnessTexture];
    deskMat.roughness.contentsTransform = SCNMatrix4MakeScale(1.8f, 1.25f, 1.0f);
    deskMat.roughness.wrapS = SCNWrapModeRepeat;
    deskMat.roughness.wrapT = SCNWrapModeRepeat;
    deskMat.metalness.contents = @(0.0);

    SCNBox *deskSlab = [SCNBox boxWithWidth:1.06 height:0.036 length:0.66 chamferRadius:0.004];
    deskSlab.materials = @[deskMat];
    SCNNode *slabNode = [SCNNode nodeWithGeometry:deskSlab];
    slabNode.position = SCNVector3Make(0, -0.018f, -0.15f); // Compact walnut table: z in [-0.48, +0.18]
    slabNode.renderingOrder = 0;
    slabNode.castsShadow = NO;
    [_deskNode addChildNode:slabNode];

    // Unified smoked-walnut structural timber material (shared across desk frame, sliding glass mullions, rafters & plant stands!)
    SCNMaterial *apronMat = [SCNMaterial material];
    apronMat.lightingModelName = SCNLightingModelPhysicallyBased;
    apronMat.diffuse.contents = [EBProceduralTextures woodDeskTexture];
    apronMat.diffuse.contentsTransform = SCNMatrix4MakeScale(1.5f, 1.5f, 1.0f);
    apronMat.diffuse.wrapS = SCNWrapModeRepeat;
    apronMat.diffuse.wrapT = SCNWrapModeRepeat;
    apronMat.normal.contents = [EBProceduralTextures woodDeskNormalTexture];
    apronMat.normal.contentsTransform = SCNMatrix4MakeScale(1.5f, 1.5f, 1.0f);
    apronMat.normal.wrapS = SCNWrapModeRepeat;
    apronMat.normal.wrapT = SCNWrapModeRepeat;
    apronMat.normal.intensity = 0.15;
    apronMat.multiply.contents = [UIColor colorWithRed:0.88 green:0.84 blue:0.80 alpha:1.0];
    apronMat.roughness.contents = @(0.68);
    apronMat.metalness.contents = @(0.0);

    SCNBox *frontApron = [SCNBox boxWithWidth:0.94 height:0.048 length:0.024 chamferRadius:0.002];
    frontApron.materials = @[apronMat];
    SCNNode *fApronNode = [SCNNode nodeWithGeometry:frontApron];
    fApronNode.position = SCNVector3Make(0, -0.060f, 0.12f);
    fApronNode.castsShadow = NO;
    [_deskNode addChildNode:fApronNode];

    SCNNode *bApronNode = [SCNNode nodeWithGeometry:frontApron];
    bApronNode.position = SCNVector3Make(0, -0.060f, -0.42f);
    bApronNode.castsShadow = NO;
    [_deskNode addChildNode:bApronNode];

    const float legX[2] = {-0.46f, 0.46f};
    const float legZ[2] = {-0.41f, 0.11f};
    for (int ix = 0; ix < 2; ++ix) {
        for (int iz = 0; iz < 2; ++iz) {
            SCNBox *leg = [SCNBox boxWithWidth:0.044 height:0.64 length:0.044 chamferRadius:0.003];
            leg.materials = @[apronMat];
            SCNNode *legNode = [SCNNode nodeWithGeometry:leg];
            legNode.position = SCNVector3Make(legX[ix], -0.34f, legZ[iz]);
            legNode.castsShadow = NO;
            [_deskNode addChildNode:legNode];
        }
        SCNBox *sideRail = [SCNBox boxWithWidth:0.024 height:0.044 length:0.50 chamferRadius:0.002];
        sideRail.materials = @[apronMat];
        SCNNode *sr = [SCNNode nodeWithGeometry:sideRail];
        sr.position = SCNVector3Make(legX[ix], -0.060f, -0.15f);
        sr.castsShadow = NO;
        [_deskNode addChildNode:sr];
    }

    // Lower slatted walnut storage shelf at y = -0.44m
    for (int s = 0; s < 5; ++s) {
        float sz = -0.36f + (float)s * 0.105f;
        SCNBox *slat = [SCNBox boxWithWidth:0.90 height:0.016 length:0.074 chamferRadius:0.002];
        slat.materials = @[deskMat];
        SCNNode *sn = [SCNNode nodeWithGeometry:slat];
        sn.position = SCNVector3Make(0, -0.44f, sz);
        sn.castsShadow = NO;
        [_deskNode addChildNode:sn];
    }
    for (int ix = 0; ix < 2; ++ix) {
        SCNBox *bearer = [SCNBox boxWithWidth:0.026 height:0.026 length:0.52 chamferRadius:0.002];
        bearer.materials = @[apronMat];
        SCNNode *bn = [SCNNode nodeWithGeometry:bearer];
        bn.position = SCNVector3Make(legX[ix], -0.456f, -0.15f);
        bn.castsShadow = NO;
        [_deskNode addChildNode:bn];
    }

    // Concept C Honed Pale-Grey Kyoto Natural Slate Flagstone Floor + Woven Natural Jute Mat
    SCNMaterial *floorMat = [SCNMaterial material];
    floorMat.lightingModelName = SCNLightingModelPhysicallyBased;
    floorMat.diffuse.contents = [EBProceduralTextures studioFloorHerringboneTexture];
    floorMat.diffuse.contentsTransform = SCNMatrix4MakeScale(2.8f, 2.8f, 1.0f);
    floorMat.diffuse.wrapS = SCNWrapModeRepeat;
    floorMat.diffuse.wrapT = SCNWrapModeRepeat;
    floorMat.normal.contents = [EBProceduralTextures studioFloorNormalTexture];
    floorMat.normal.contentsTransform = SCNMatrix4MakeScale(2.8f, 2.8f, 1.0f);
    floorMat.normal.wrapS = SCNWrapModeRepeat;
    floorMat.normal.wrapT = SCNWrapModeRepeat;
    floorMat.normal.intensity = 0.42;
    floorMat.roughness.contents = @(0.85);
    floorMat.metalness.contents = @(0.0);
    SCNBox *studioFloor = [SCNBox boxWithWidth:2.64 height:0.04 length:2.64 chamferRadius:0.0];
    studioFloor.materials = @[floorMat];
    SCNNode *floorNode = [SCNNode nodeWithGeometry:studioFloor];
    floorNode.position = SCNVector3Make(0, -0.68f, 0.15f);
    floorNode.castsShadow = NO;
    [_deskNode addChildNode:floorNode];

    SCNMaterial *rugMat = [SCNMaterial material];
    rugMat.lightingModelName = SCNLightingModelPhysicallyBased;
    rugMat.diffuse.contents = [EBProceduralTextures wovenJuteRugTexture];
    rugMat.diffuse.contentsTransform = SCNMatrix4MakeScale(2.4f, 1.7f, 1.0f);
    rugMat.diffuse.wrapS = SCNWrapModeRepeat;
    rugMat.diffuse.wrapT = SCNWrapModeRepeat;
    rugMat.roughness.contents = @(0.96);
    rugMat.metalness.contents = @(0.0);
    rugMat.doubleSided = YES;
    SCNBox *juteRug = [SCNBox boxWithWidth:1.58 height:0.008 length:1.10 chamferRadius:0.003];
    juteRug.materials = @[rugMat];
    SCNNode *rugNode = [SCNNode nodeWithGeometry:juteRug];
    rugNode.position = SCNVector3Make(0, -0.656f, -0.14f);
    rugNode.castsShadow = NO;
    [_deskNode addChildNode:rugNode];

    // Handmade natural woven linen-cork mat grounding the glass vessel on the workbench
    SCNMaterial *coasterTopMat = [SCNMaterial material];
    coasterTopMat.lightingModelName = SCNLightingModelPhysicallyBased;
    coasterTopMat.diffuse.contents = [EBProceduralTextures linenCoasterTexture];
    coasterTopMat.normal.contents = [EBProceduralTextures corkNormalTexture];
    coasterTopMat.normal.intensity = 0.45;
    coasterTopMat.roughness.contents = @(0.88);
    coasterTopMat.multiply.contents = [UIColor colorWithRed:0.84 green:0.78 blue:0.70 alpha:1.0];

    SCNMaterial *coasterSideMat = [SCNMaterial material];
    coasterSideMat.lightingModelName = SCNLightingModelPhysicallyBased;
    coasterSideMat.diffuse.contents = [EBProceduralTextures corkDiffuseTexture];
    coasterSideMat.roughness.contents = @(0.90);

    SCNCylinder *coasterCyl = [SCNCylinder cylinderWithRadius:0.5 height:0.0028];
    coasterCyl.radialSegmentCount = 48;
    coasterCyl.materials = @[coasterSideMat, coasterTopMat, coasterSideMat];
    _coasterNode = [SCNNode nodeWithGeometry:coasterCyl];
    _coasterNode.position = SCNVector3Make(0, 0.0014f, 0);
    _coasterNode.renderingOrder = 9;
    _coasterNode.castsShadow = NO;
    [_scene.rootNode addChildNode:_coasterNode];

    // Helper 1: smooth 3D arched organic broadleaf blade (6x10 curved surface with midrib V-camber & Monstera lobes)
    auto buildCurvedLeafGeom = ^SCNGeometry *(float len, float maxW, float archH, float tipDroop, float vCup, BOOL monsteraLobes, SCNMaterial *mat) {
        const int nx = 6, ny = 10;
        std::vector<SCNVector3> verts, norms;
        std::vector<CGPoint> uvs;
        std::vector<int32_t> idx;
        for (int iy = 0; iy <= ny; ++iy) {
            float v = (float)iy / (float)ny;
            float env = sinf(powf(v, 0.72f) * (float)M_PI) * (1.0f - 0.08f * v);
            if (monsteraLobes) {
                float notch1 = expf(-powf((v - 0.34f) * 14.0f, 2.0f)) * 0.48f;
                float notch2 = expf(-powf((v - 0.62f) * 15.0f, 2.0f)) * 0.44f;
                env *= (1.0f - fminf(0.58f, notch1 + notch2));
            }
            float z = v * len;
            float yCenter = sinf(v * (float)M_PI * 0.88f) * archH - (v * v * v) * tipDroop;
            for (int ix = 0; ix <= nx; ++ix) {
                float u = (float)ix / (float)nx;
                float dx = (u - 0.5f) * 2.0f;
                float x = dx * (maxW * 0.5f) * fmaxf(0.03f, env);
                float y = yCenter + fabsf(dx) * vCup * sinf(v * (float)M_PI);
                verts.push_back(SCNVector3Make(x, y, z));
                float nxL = (dx < 0 ? 0.28f : (dx > 0 ? -0.28f : 0.0f));
                norms.push_back(EBVNorm(SCNVector3Make(nxL, 0.94f, -0.10f + 0.25f * v)));
                uvs.push_back(CGPointMake(u, 1.0f - v));
            }
        }
        int stride = nx + 1;
        for (int iy = 0; iy < ny; ++iy) {
            for (int ix = 0; ix < nx; ++ix) {
                int32_t a = iy * stride + ix, b = a + 1;
                int32_t c = a + stride, d = c + 1;
                idx.push_back(a); idx.push_back(c); idx.push_back(d);
                idx.push_back(a); idx.push_back(d); idx.push_back(b);
            }
        }
        SCNGeometrySource *vs = [SCNGeometrySource geometrySourceWithVertices:verts.data() count:verts.size()];
        SCNGeometrySource *ns = [SCNGeometrySource geometrySourceWithNormals:norms.data() count:norms.size()];
        SCNGeometrySource *ts = [SCNGeometrySource geometrySourceWithTextureCoordinates:uvs.data() count:uvs.size()];
        SCNGeometryElement *el = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:idx.data() length:idx.size() * sizeof(int32_t)]
                                                               primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                              primitiveCount:idx.size() / 3
                                                               bytesPerIndex:sizeof(int32_t)];
        SCNGeometry *g = [SCNGeometry geometryWithSources:@[vs, ns, ts] elements:@[el]];
        g.materials = @[mat];
        return g;
    };

    // Helper 2: true multi-pinna 3D compound arching Fern / Palm frond (central rachis + paired V-folded 3D leaflets!)
    auto buildCompoundFrondGeom = ^SCNGeometry *(float totalLen, float maxPinnaLen, float maxPinnaW, float archH, float droopH, int pairs, SCNMaterial *mat) {
        std::vector<SCNVector3> verts, norms;
        std::vector<CGPoint> uvs;
        std::vector<int32_t> idx;

        auto appendTri = [&](SCNVector3 a, SCNVector3 b, SCNVector3 c, SCNVector3 n, CGPoint ua, CGPoint ub, CGPoint uc) {
            int32_t base = (int32_t)verts.size();
            verts.push_back(a); verts.push_back(b); verts.push_back(c);
            norms.push_back(n); norms.push_back(n); norms.push_back(n);
            uvs.push_back(ua); uvs.push_back(ub); uvs.push_back(uc);
            idx.push_back(base); idx.push_back(base + 1); idx.push_back(base + 2);
        };

        auto spinePt = [&](float t) -> SCNVector3 {
            float z = t * totalLen;
            float y = sinf(t * (float)M_PI * 0.86f) * archH - (t * t * t) * droopH;
            return SCNVector3Make(0.0f, y, z);
        };

        // Slender central rachis ribbon along the arch
        const int rSegs = 12;
        for (int s = 0; s < rSegs; ++s) {
            float t0 = (float)s / (float)rSegs, t1 = (float)(s + 1) / (float)rSegs;
            SCNVector3 p0 = spinePt(t0), p1 = spinePt(t1);
            float rw0 = 0.0022f * (1.0f - 0.65f * t0), rw1 = 0.0022f * (1.0f - 0.65f * t1);
            SCNVector3 n = SCNVector3Make(0, 1, 0);
            appendTri(SCNVector3Make(-rw0, p0.y, p0.z), SCNVector3Make(rw0, p0.y, p0.z), SCNVector3Make(rw1, p1.y, p1.z), n, CGPointMake(0.5, t0), CGPointMake(0.5, t0), CGPointMake(0.5, t1));
            appendTri(SCNVector3Make(-rw0, p0.y, p0.z), SCNVector3Make(rw1, p1.y, p1.z), SCNVector3Make(-rw1, p1.y, p1.z), n, CGPointMake(0.5, t0), CGPointMake(0.5, t1), CGPointMake(0.5, t1));
        }

        // Paired 3D arched pinnae leaflets radiating left & right along the curving rachis
        for (int i = 1; i <= pairs; ++i) {
            float t = 0.14f + 0.82f * ((float)i / (float)(pairs + 1));
            SCNVector3 o = spinePt(t);
            float env = sinf(powf((t - 0.10f) / 0.90f, 0.72f) * (float)M_PI);
            float pLen = maxPinnaLen * fmaxf(0.22f, env);
            float pW = maxPinnaW * fmaxf(0.32f, env);
            float forwardSwept = 0.34f + 0.42f * t;

            for (int side = -1; side <= 1; side += 2) {
                float sx = (float)side;
                SCNVector3 mid = SCNVector3Make(o.x + sx * pLen * 0.54f, o.y + pLen * 0.14f, o.z + pLen * 0.54f * forwardSwept);
                SCNVector3 tip = SCNVector3Make(o.x + sx * pLen,         o.y - pLen * 0.08f, o.z + pLen * forwardSwept * 1.15f);
                SCNVector3 mL  = SCNVector3Make(mid.x, mid.y + pW * 0.16f, mid.z - pW * 0.55f);
                SCNVector3 mR  = SCNVector3Make(mid.x, mid.y + pW * 0.16f, mid.z + pW * 0.55f);
                SCNVector3 nA  = EBVNorm(SCNVector3Make(-sx * 0.22f, 0.95f, -0.18f));
                SCNVector3 nB  = EBVNorm(SCNVector3Make(-sx * 0.22f, 0.95f,  0.18f));
                appendTri(o, mL, tip, nA, CGPointMake(0.5, 0.0), CGPointMake(0.1, 0.5), CGPointMake(0.5, 1.0));
                appendTri(o, tip, mR, nB, CGPointMake(0.5, 0.0), CGPointMake(0.5, 1.0), CGPointMake(0.9, 0.5));
            }
        }

        SCNGeometrySource *vs = [SCNGeometrySource geometrySourceWithVertices:verts.data() count:verts.size()];
        SCNGeometrySource *ns = [SCNGeometrySource geometrySourceWithNormals:norms.data() count:norms.size()];
        SCNGeometrySource *ts = [SCNGeometrySource geometrySourceWithTextureCoordinates:uvs.data() count:uvs.size()];
        SCNGeometryElement *el = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:idx.data() length:idx.size() * sizeof(int32_t)]
                                                               primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                              primitiveCount:idx.size() / 3
                                                               bytesPerIndex:sizeof(int32_t)];
        SCNGeometry *g = [SCNGeometry geometryWithSources:@[vs, ns, ts] elements:@[el]];
        g.materials = @[mat];
        return g;
    };

    // 2) Concept C Wabi-Sabi Kyoto Woodland Timber & Glass Pavilion (2.44m x 2.42m, 360° wrap-around glazing!)
    _roomNode = [SCNNode node];
    [_scene.rootNode addChildNode:_roomNode];

    // Ultra-matte warm sand-beige earthen diatomaceous plaster (珪藻土: roughness 0.97, metalness 0 -> ZERO specular glare, never muddy!)
    _wallMat = [SCNMaterial material];
    _wallMat.lightingModelName = SCNLightingModelPhysicallyBased;
    _wallMat.diffuse.contents = [EBProceduralTextures studioPlasterWallTexture];
    _wallMat.diffuse.contentsTransform = SCNMatrix4MakeScale(3.6f, 1.2f, 1.0f);
    _wallMat.diffuse.wrapS = SCNWrapModeRepeat;
    _wallMat.diffuse.wrapT = SCNWrapModeRepeat;
    _wallMat.normal.contents = [EBProceduralTextures studioPlasterWallNormalTexture];
    _wallMat.normal.contentsTransform = SCNMatrix4MakeScale(3.6f, 1.2f, 1.0f);
    _wallMat.normal.wrapS = SCNWrapModeRepeat;
    _wallMat.normal.wrapT = SCNWrapModeRepeat;
    _wallMat.normal.intensity = 0.52;
    _wallMat.roughness.contents = @(0.97);
    _wallMat.metalness.contents = @(0.0);

    SCNMaterial *plasterPierMat = [_wallMat copy];
    plasterPierMat.diffuse.contentsTransform = SCNMatrix4MakeScale(0.45f, 3.2f, 1.0f);
    plasterPierMat.normal.contentsTransform = SCNMatrix4MakeScale(0.45f, 3.2f, 1.0f);

    // Unified smoked-walnut architectural framing & pitched timber ceiling materials (identical wood family to workbench!)
    SCNMaterial *walnutFrameMat = [apronMat copy];
    walnutFrameMat.roughness.contents = @(0.64);

    SCNMaterial *walnutCeilingMat = [deskMat copy];
    walnutCeilingMat.diffuse.contentsTransform = SCNMatrix4MakeScale(2.6f, 2.2f, 1.0f);
    walnutCeilingMat.normal.contentsTransform = SCNMatrix4MakeScale(2.6f, 2.2f, 1.0f);
    walnutCeilingMat.roughness.contents = @(0.74);

    SCNMaterial *walnutDarkTrackMat = [SCNMaterial material];
    walnutDarkTrackMat.lightingModelName = SCNLightingModelPhysicallyBased;
    walnutDarkTrackMat.diffuse.contents = [UIColor colorWithRed:0.20 green:0.14 blue:0.09 alpha:1.0];
    walnutDarkTrackMat.roughness.contents = @(0.72);
    walnutDarkTrackMat.metalness.contents = @(0.0);

    SCNMaterial *brassPropMat = [SCNMaterial material];
    brassPropMat.lightingModelName = SCNLightingModelPhysicallyBased;
    brassPropMat.diffuse.contents = [UIColor colorWithRed:0.74 green:0.60 blue:0.34 alpha:1.0];
    brassPropMat.metalness.contents = @(0.86);
    brassPropMat.roughness.contents = @(0.28);

    SCNMaterial *matteBlackCeramicMat = [SCNMaterial material];
    matteBlackCeramicMat.lightingModelName = SCNLightingModelPhysicallyBased;
    matteBlackCeramicMat.diffuse.contents = [UIColor colorWithRed:0.13 green:0.14 blue:0.14 alpha:1.0];
    matteBlackCeramicMat.roughness.contents = @(0.58);
    matteBlackCeramicMat.metalness.contents = @(0.04);

    // Handmade Wabi-Sabi earthy mottled stoneware vessels (double-sided so open rims look solid)
    SCNMaterial *stonewareOatMat = [SCNMaterial material];
    stonewareOatMat.lightingModelName = SCNLightingModelPhysicallyBased;
    stonewareOatMat.diffuse.contents = [EBProceduralTextures studioPlasterWallTexture];
    stonewareOatMat.normal.contents = [EBProceduralTextures studioPlasterWallNormalTexture];
    stonewareOatMat.normal.intensity = 0.40;
    stonewareOatMat.multiply.contents = [UIColor colorWithRed:0.84 green:0.80 blue:0.73 alpha:1.0];
    stonewareOatMat.roughness.contents = @(0.80);
    stonewareOatMat.doubleSided = YES;

    SCNMaterial *stonewareUmberMat = [stonewareOatMat copy];
    stonewareUmberMat.multiply.contents = [UIColor colorWithRed:0.56 green:0.50 blue:0.42 alpha:1.0];

    SCNMaterial *stonewareClayMat = [stonewareOatMat copy];
    stonewareClayMat.multiply.contents = [UIColor colorWithRed:0.68 green:0.58 blue:0.47 alpha:1.0];

    SCNMaterial *potSoilMat = [SCNMaterial material];
    potSoilMat.lightingModelName = SCNLightingModelPhysicallyBased;
    potSoilMat.diffuse.contents = [UIColor colorWithRed:0.15 green:0.12 blue:0.09 alpha:1.0];
    potSoilMat.roughness.contents = @(0.95);

    SCNMaterial *fernLeafMat = [SCNMaterial material];
    fernLeafMat.lightingModelName = SCNLightingModelPhysicallyBased;
    fernLeafMat.diffuse.contents = [UIColor colorWithRed:0.16 green:0.36 blue:0.15 alpha:1.0];
    fernLeafMat.normal.contents = [EBProceduralTextures leafNormalTexture];
    fernLeafMat.normal.intensity = 0.38;
    fernLeafMat.roughness.contents = @(0.64);
    fernLeafMat.doubleSided = YES;

    SCNMaterial *woodlandFernMat = [SCNMaterial material];
    woodlandFernMat.lightingModelName = SCNLightingModelPhysicallyBased;
    woodlandFernMat.diffuse.contents = [UIColor colorWithRed:0.19 green:0.39 blue:0.16 alpha:1.0];
    woodlandFernMat.normal.contents = [EBProceduralTextures leafNormalTexture];
    woodlandFernMat.normal.intensity = 0.40;
    woodlandFernMat.roughness.contents = @(0.68);
    woodlandFernMat.doubleSided = YES;

    SCNMaterial *woodlandBroadMat = [SCNMaterial material];
    woodlandBroadMat.lightingModelName = SCNLightingModelPhysicallyBased;
    woodlandBroadMat.diffuse.contents = [EBProceduralTextures leafDiffuseTextureForSpeciesCode:5];
    woodlandBroadMat.normal.contents = [EBProceduralTextures leafNormalTexture];
    woodlandBroadMat.normal.intensity = 0.55;
    woodlandBroadMat.multiply.contents = [UIColor colorWithRed:0.68 green:0.84 blue:0.56 alpha:1.0];
    woodlandBroadMat.roughness.contents = @(0.52);
    woodlandBroadMat.doubleSided = YES;

    SCNMaterial *peperomiaMat = [SCNMaterial material];
    peperomiaMat.lightingModelName = SCNLightingModelPhysicallyBased;
    peperomiaMat.diffuse.contents = [EBProceduralTextures leafDiffuseTextureForSpeciesCode:11];
    peperomiaMat.normal.contents = [EBProceduralTextures leafNormalTextureForSpeciesCode:11];
    peperomiaMat.normal.intensity = 0.55;
    peperomiaMat.roughness.contents = @(0.38);
    peperomiaMat.doubleSided = YES;

    SCNMaterial *plantStemMat = [SCNMaterial material];
    plantStemMat.lightingModelName = SCNLightingModelPhysicallyBased;
    plantStemMat.diffuse.contents = [UIColor colorWithRed:0.17 green:0.32 blue:0.14 alpha:1.0];
    plantStemMat.roughness.contents = @(0.58);

    SCNMaterial *bonsaiBarkMat = [SCNMaterial material];
    bonsaiBarkMat.lightingModelName = SCNLightingModelPhysicallyBased;
    bonsaiBarkMat.diffuse.contents = [EBProceduralTextures driftwoodBarkDiffuseTexture];
    bonsaiBarkMat.normal.contents = [EBProceduralTextures driftwoodBarkNormalTexture];
    bonsaiBarkMat.normal.intensity = 0.65;
    bonsaiBarkMat.roughness.contents = @(0.88);

    SCNMaterial *kokedamaMossMat = [SCNMaterial material];
    kokedamaMossMat.lightingModelName = SCNLightingModelPhysicallyBased;
    kokedamaMossMat.diffuse.contents = [EBProceduralTextures mossDiffuseTexture];
    kokedamaMossMat.normal.contents = [EBProceduralTextures mossNormalTexture];
    kokedamaMossMat.normal.intensity = 0.72;
    kokedamaMossMat.roughness.contents = @(0.94);

    // Crystal-clear architectural window glass pane using exact optical Fresnel glass shader
    _windowPaneMat = [self createClearCrystalGlassMaterial];
    _windowPaneMat.roughness.contents = @(0.042);

    // Pavilion enclosure geometry: x in [-1.22, +1.22] (2.44m), z in [-1.06, +1.36] (2.42m),
    // floor y = -0.66m, knee wall top y = -0.22m, eave beam y = +0.96m, skylight well y = +1.24..+1.38m
    const float roomHalfW = 1.22f;
    const float roomRearZ = -1.06f;
    const float roomFrontZ = 1.36f;
    const float roomCenterZ = 0.5f * (roomRearZ + roomFrontZ); // +0.15m
    const float roomDepth = roomFrontZ - roomRearZ;            // 2.42m
    const float floorY = -0.66f;
    const float kneeH = 0.44f;
    const float sillY = floorY + kneeH;                        // -0.22m
    const float eaveY = 0.96f;
    const float glassH = eaveY - sillY;                        // 1.18m

    // Helper: builds one full-span Wabi-Sabi wall with 44cm diatomaceous plaster knee wall + 3 staggered walnut sliding glass panels
    auto addSlidingGlassWall = ^(float spanLen, SCNVector3 centerPos, float yawY, BOOL includeGlassPane) {
        SCNNode *wallG = [SCNNode node];
        wallG.position = centerPos;
        wallG.eulerAngles = SCNVector3Make(0, yawY, 0);
        [self->_roomNode addChildNode:wallG];

        // 1) Ultra-matte warm sand diatomaceous plaster knee wall (44cm high, 9cm deep)
        SCNBox *kneeBox = [SCNBox boxWithWidth:spanLen height:kneeH length:0.090 chamferRadius:0.004];
        kneeBox.materials = @[self->_wallMat];
        SCNNode *kn = [SCNNode nodeWithGeometry:kneeBox];
        kn.position = SCNVector3Make(0, floorY + kneeH * 0.5f, 0);
        kn.castsShadow = NO;
        [wallG addChildNode:kn];

        // 2) Recessed dark walnut sliding door track & upper lintel header beam
        SCNBox *botTrack = [SCNBox boxWithWidth:spanLen - 0.04f height:0.022 length:0.068 chamferRadius:0.002];
        botTrack.materials = @[walnutDarkTrackMat];
        SCNNode *bt = [SCNNode nodeWithGeometry:botTrack];
        bt.position = SCNVector3Make(0, sillY + 0.011f, -0.004f);
        bt.castsShadow = NO;
        [wallG addChildNode:bt];

        SCNBox *eaveBeam = [SCNBox boxWithWidth:spanLen + 0.08f height:0.072 length:0.094 chamferRadius:0.003];
        eaveBeam.materials = @[walnutFrameMat];
        SCNNode *eb = [SCNNode nodeWithGeometry:eaveBeam];
        eb.position = SCNVector3Make(0, eaveY + 0.030f, 0.0f);
        eb.castsShadow = NO;
        [wallG addChildNode:eb];

        // Outer side casing jambs
        for (int side = -1; side <= 1; side += 2) {
            SCNBox *jamb = [SCNBox boxWithWidth:0.036 height:glassH length:0.072 chamferRadius:0.002];
            jamb.materials = @[walnutFrameMat];
            SCNNode *jn = [SCNNode nodeWithGeometry:jamb];
            jn.position = SCNVector3Make(side * (spanLen * 0.5f - 0.022f), sillY + glassH * 0.5f, 0.0f);
            jn.castsShadow = NO;
            [wallG addChildNode:jn];
        }

        // 3) Three wide staggered Japanese wooden sliding glass sashes (wide unobstructed center panorama pane!)
        float innerSpan = spanLen - 0.08f;
        float centerW = innerSpan * 0.42f;
        float sideW = (innerSpan - centerW) * 0.5f + 0.022f;
        float sashWidths[3] = {sideW, centerW + 0.024f, sideW};
        float sashCenters[3] = {
            -innerSpan * 0.5f + (innerSpan - centerW) * 0.25f,
            0.0f,
            innerSpan * 0.5f - (innerSpan - centerW) * 0.25f,
        };
        float sashH = glassH - 0.024f;
        float sashMidY = sillY + 0.020f + sashH * 0.5f;
        const float stileW = 0.024f;
        const float railH = 0.028f;
        const float sashThick = 0.024f;

        for (int p = 0; p < 3; ++p) {
            float panelW = sashWidths[p];
            float px = sashCenters[p];
            float pz = (p == 1) ? -0.015f : 0.011f; // authentic double-track stagger
            SCNNode *sash = [SCNNode node];
            sash.position = SCNVector3Make(px, sashMidY, pz);
            [wallG addChildNode:sash];

            // Left & right slim walnut stiles
            for (int s = -1; s <= 1; s += 2) {
                SCNBox *stile = [SCNBox boxWithWidth:stileW height:sashH length:sashThick chamferRadius:0.0015];
                stile.materials = @[walnutFrameMat];
                SCNNode *sn = [SCNNode nodeWithGeometry:stile];
                sn.position = SCNVector3Make(s * (panelW * 0.5f - stileW * 0.5f), 0, 0);
                sn.castsShadow = NO;
                [sash addChildNode:sn];
            }
            // Top & bottom walnut rails
            for (int r = -1; r <= 1; r += 2) {
                SCNBox *rail = [SCNBox boxWithWidth:panelW height:railH length:sashThick chamferRadius:0.0015];
                rail.materials = @[walnutFrameMat];
                SCNNode *rn = [SCNNode nodeWithGeometry:rail];
                rn.position = SCNVector3Make(0, r * (sashH * 0.5f - railH * 0.5f), 0);
                rn.castsShadow = NO;
                [sash addChildNode:rn];
            }
        }

        // Single clean optical glass sheet across the wall aperture (keeps alpha overdraw minimal & razor-sharp!)
        if (includeGlassPane) {
            SCNPlane *gp = [SCNPlane planeWithWidth:innerSpan height:sashH];
            gp.materials = @[self->_windowPaneMat];
            SCNNode *gn = [SCNNode nodeWithGeometry:gp];
            gn.position = SCNVector3Make(0, sashMidY, 0.0f);
            gn.categoryBitMask = kEBLightMaskGlass;
            gn.renderingOrder = 3;
            gn.castsShadow = NO;
            [wallG addChildNode:gn];
        }
    };

    // Wrap ALL FOUR SIDES of the pavilion in sliding walnut glass doors + sand plaster knee walls!
    addSlidingGlassWall(roomHalfW * 2.0f, SCNVector3Make(0.0f, 0.0f, roomRearZ),  0.0f,                YES); // Rear vista (-Z)
    addSlidingGlassWall(roomDepth,        SCNVector3Make(-roomHalfW, 0.0f, roomCenterZ), (float)( M_PI * 0.5), YES); // Left vista (-X)
    addSlidingGlassWall(roomDepth,        SCNVector3Make( roomHalfW, 0.0f, roomCenterZ), (float)(-M_PI * 0.5), YES); // Right vista (+X)
    addSlidingGlassWall(roomHalfW * 2.0f, SCNVector3Make(0.0f, 0.0f, roomFrontZ), (float)M_PI,         YES); // Behind viewer (+Z)

    // Signature Concept C corner piers: warm sand-plaster column at rear-left + solid walnut posts at the other 3 corners
    {
        SCNBox *plasterPier = [SCNBox boxWithWidth:0.105 height:1.68 length:0.105 chamferRadius:0.004];
        plasterPier.materials = @[plasterPierMat];
        SCNNode *pp = [SCNNode nodeWithGeometry:plasterPier];
        pp.position = SCNVector3Make(-roomHalfW + 0.015f, floorY + 0.84f, roomRearZ + 0.015f);
        pp.castsShadow = NO;
        [_roomNode addChildNode:pp];

        const float cornerX[3] = { roomHalfW - 0.01f, -roomHalfW + 0.01f,  roomHalfW - 0.01f};
        const float cornerZ[3] = { roomRearZ + 0.01f,  roomFrontZ - 0.01f, roomFrontZ - 0.01f};
        for (int c = 0; c < 3; ++c) {
            SCNBox *post = [SCNBox boxWithWidth:0.078 height:1.68 length:0.078 chamferRadius:0.003];
            post.materials = @[walnutFrameMat];
            SCNNode *pn = [SCNNode nodeWithGeometry:post];
            pn.position = SCNVector3Make(cornerX[c], floorY + 0.84f, cornerZ[c]);
            pn.castsShadow = NO;
            [_roomNode addChildNode:pn];
        }
    }

    // 2a) Concept C Exposed-Rafter Pitched Walnut Roof + Central Recessed Rectangular Skylight Well!
    {
        const float skyHalfW = 0.44f;
        const float skyRearZ = -0.52f;
        const float skyFrontZ = 0.22f;
        const float skyCenterZ = 0.5f * (skyRearZ + skyFrontZ); // -0.15m
        const float skyLenZ = skyFrontZ - skyRearZ;             // 0.74m
        const float roofTopY = 1.24f;
        const float skyWellH = 0.14f;

        // Recessed skylight light-well vertical timber curbs (4 crisp framing sides)
        SCNBox *skyFB = [SCNBox boxWithWidth:skyHalfW * 2.0f + 0.08f height:skyWellH length:0.044 chamferRadius:0.002];
        skyFB.materials = @[walnutFrameMat];
        for (int s = 0; s < 2; ++s) {
            SCNNode *sn = [SCNNode nodeWithGeometry:skyFB];
            sn.position = SCNVector3Make(0, roofTopY + skyWellH * 0.5f - 0.01f, (s == 0 ? skyRearZ : skyFrontZ));
            sn.castsShadow = NO;
            [_roomNode addChildNode:sn];
        }
        SCNBox *skyLR = [SCNBox boxWithWidth:0.044 height:skyWellH length:skyLenZ + 0.04f chamferRadius:0.002];
        skyLR.materials = @[walnutFrameMat];
        for (int s = -1; s <= 1; s += 2) {
            SCNNode *sn = [SCNNode nodeWithGeometry:skyLR];
            sn.position = SCNVector3Make(s * skyHalfW, roofTopY + skyWellH * 0.5f - 0.01f, skyCenterZ);
            sn.castsShadow = NO;
            [_roomNode addChildNode:sn];
        }

        // Clear skylight glass pane crowning the recessed well
        SCNPlane *skyGlass = [SCNPlane planeWithWidth:skyHalfW * 2.0f height:skyLenZ];
        skyGlass.materials = @[_windowPaneMat];
        SCNNode *skyGlassNode = [SCNNode nodeWithGeometry:skyGlass];
        skyGlassNode.eulerAngles = SCNVector3Make((float)(M_PI * 0.5), 0, 0);
        skyGlassNode.position = SCNVector3Make(0, roofTopY + skyWellH - 0.015f, skyCenterZ);
        skyGlassNode.categoryBitMask = kEBLightMaskGlass;
        skyGlassNode.renderingOrder = 3;
        skyGlassNode.castsShadow = NO;
        [_roomNode addChildNode:skyGlassNode];

        // Watertight 4-face pitched timber roof built from exact shared 3D eave & skylight corner vertices
        // (0.000mm corner gaps!) + cleanly mitered exposed walnut rafters & diagonal hip beams!
        float yE = eaveY + 0.03f;
        float yT = roofTopY + 0.01f;
        // Extend outer eave skirt 16cm beyond glass for authentic Japanese pavilion eaves
        float oX = roomHalfW + 0.16f;
        float oRZ = roomRearZ - 0.16f;
        float oFZ = roomFrontZ + 0.16f;
        float yOuter = yE - 0.06f;

        SCNVector3 cRL  = SCNVector3Make(-oX,       yOuter, oRZ);
        SCNVector3 cRR  = SCNVector3Make( oX,       yOuter, oRZ);
        SCNVector3 cFL  = SCNVector3Make(-oX,       yOuter, oFZ);
        SCNVector3 cFR  = SCNVector3Make( oX,       yOuter, oFZ);
        SCNVector3 sRL  = SCNVector3Make(-skyHalfW, yT,     skyRearZ);
        SCNVector3 sRR  = SCNVector3Make( skyHalfW, yT,     skyRearZ);
        SCNVector3 sFL  = SCNVector3Make(-skyHalfW, yT,     skyFrontZ);
        SCNVector3 sFR  = SCNVector3Make( skyHalfW, yT,     skyFrontZ);

        SCNMaterial *deckMat2 = [walnutCeilingMat copy];
        deckMat2.doubleSided = YES;

        auto addWatertightRoofFace = ^(SCNVector3 p0, SCNVector3 p1, SCNVector3 p2, SCNVector3 p3, int rafterCount) {
            // Exact quad decking lifted 2.6cm above rafters so timber planking seals all 4 hip corners seamlessly
            SCNVector3 e1 = EBVSub(p1, p0);
            SCNVector3 e2 = EBVSub(p3, p0);
            SCNVector3 faceN = EBVNorm(EBVCross(e1, e2));
            if (faceN.y > 0) { faceN = EBVMul(faceN, -1.0f); } // point inward/downward into room
            SCNVector3 upOff = EBVMul(faceN, -0.026f);

            SCNVector3 qv[4] = { EBVAdd(p0, upOff), EBVAdd(p1, upOff), EBVAdd(p2, upOff), EBVAdd(p3, upOff) };
            SCNVector3 qn[4] = { faceN, faceN, faceN, faceN };
            CGPoint quv[4] = { CGPointMake(0, 0), CGPointMake(1, 0), CGPointMake(0.85, 1), CGPointMake(0.15, 1) };
            int32_t qidx[6] = {0, 1, 2, 0, 2, 3};
            SCNGeometry *dg = [SCNGeometry geometryWithSources:@[
                [SCNGeometrySource geometrySourceWithVertices:qv count:4],
                [SCNGeometrySource geometrySourceWithNormals:qn count:4],
                [SCNGeometrySource geometrySourceWithTextureCoordinates:quv count:4],
            ] elements:@[
                [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:qidx length:sizeof(qidx)]
                                              primitiveType:SCNGeometryPrimitiveTypeTriangles
                                             primitiveCount:2
                                              bytesPerIndex:sizeof(int32_t)]
            ]];
            dg.materials = @[deckMat2];
            SCNNode *dn = [SCNNode nodeWithGeometry:dg];
            dn.castsShadow = NO;
            [self->_roomNode addChildNode:dn];

            // Exposed rhythmic walnut rafters interpolating strictly between outer eave edge (p0->p1) and skylight edge (p3->p2)
            for (int r = 1; r < rafterCount; ++r) {
                float t = (float)r / (float)rafterCount;
                SCNVector3 a = SCNVector3Make(p0.x + (p1.x - p0.x) * t, p0.y + (p1.y - p0.y) * t, p0.z + (p1.z - p0.z) * t);
                SCNVector3 b = SCNVector3Make(p3.x + (p2.x - p3.x) * t, p3.y + (p2.y - p3.y) * t, p3.z + (p2.z - p3.z) * t);
                std::vector<SCNVector3> rPts = {a, b};
                SCNNode *rn = [self buildSmoothRoundedTubeFromPoints:rPts filletRadius:0.005f tubeRadius:0.017f material:walnutFrameMat];
                rn.castsShadow = NO;
                [self->_roomNode addChildNode:rn];
            }

            // Mid-slope horizontal purlin connecting midpoint of (p0->p3) to midpoint of (p1->p2)
            SCNVector3 m0 = SCNVector3Make(0.5f * (p0.x + p3.x), 0.5f * (p0.y + p3.y) - 0.010f, 0.5f * (p0.z + p3.z));
            SCNVector3 m1 = SCNVector3Make(0.5f * (p1.x + p2.x), 0.5f * (p1.y + p2.y) - 0.010f, 0.5f * (p1.z + p2.z));
            std::vector<SCNVector3> pPts = {m0, m1};
            SCNNode *pn = [self buildSmoothRoundedTubeFromPoints:pPts filletRadius:0.005f tubeRadius:0.019f material:walnutFrameMat];
            pn.castsShadow = NO;
            [self->_roomNode addChildNode:pn];
        };

        addWatertightRoofFace(cRL, cRR, sRR, sRL, 8); // Rear slope
        addWatertightRoofFace(cFR, cFL, sFL, sFR, 8); // Front slope
        addWatertightRoofFace(cFL, cRL, sRL, sFL, 8); // Left slope
        addWatertightRoofFace(cRR, cFR, sFR, sRR, 8); // Right slope

        // Four textured smoked-walnut diagonal hip beams along the exact shared roof edges
        SCNVector3 hipA[4] = {cRL, cRR, cFL, cFR};
        SCNVector3 hipB[4] = {sRL, sRR, sFL, sFR};
        for (int h = 0; h < 4; ++h) {
            std::vector<SCNVector3> hPts = {hipA[h], hipB[h]};
            SCNNode *hip = [self buildSmoothRoundedTubeFromPoints:hPts filletRadius:0.005f tubeRadius:0.024f material:walnutFrameMat];
            hip.castsShadow = NO;
            [_roomNode addChildNode:hip];
        }
    }

    // Wall shelf / wall sun-wash are retired in Concept C (all 4 walls are panoramic sliding glass doors)
    _wallShelfNode = [SCNNode node];
    _wallShelfNode.hidden = YES;
    _wallSunWashNode = [SCNNode node];
    _wallSunWashNode.hidden = YES;

    // 2b) FOUR-LAYER TRUE 3D PARALLAX KYOTO WOODLAND & MOUNTAIN CREEK EXTERIOR WORLD!
    _windowOutsideNode = [SCNNode node];
    [_roomNode addChildNode:_windowOutsideNode];

    // Layer 3: Seamless 360-degree curved Kyoto Woodland Panorama Cylinder (R = 7.2m, zero flat edges, aligned so creek flows cleanly at sill level!)
    _windowSkyMat = [SCNMaterial material];
    _windowSkyMat.lightingModelName = SCNLightingModelConstant;
    _windowSkyMat.diffuse.contents = [EBProceduralTextures windowSkyLayerTextureForLightPos:_currentLightPos];
    _windowSkyMat.diffuse.wrapS = SCNWrapModeRepeat;
    _windowSkyMat.diffuse.wrapT = SCNWrapModeClamp;
    _windowMidMat = nil;
    _windowNearMat = nil;

    {
        const int cylSegs = 64;
        const float cylR = 7.2f;
        const float yBot = -2.05f;
        const float yTop = 4.65f;
        std::vector<SCNVector3> verts, norms;
        std::vector<CGPoint> uvs;
        std::vector<int32_t> idx;
        for (int i = 0; i <= cylSegs; ++i) {
            float u = (float)i / (float)cylSegs;
            // Slight shift (-0.06 rad) centers the sunlit valley & meandering rocky creek directly behind the glass jar!
            float ang = (u - 0.50f) * (float)(2.0 * M_PI) - 0.06f;
            float cx = sinf(ang) * cylR;
            float cz = -cosf(ang) * cylR;
            SCNVector3 inwardN = SCNVector3Make(-sinf(ang), 0.0f, cosf(ang));
            verts.push_back(SCNVector3Make(cx, yBot, cz));
            norms.push_back(inwardN);
            uvs.push_back(CGPointMake(u, 1.0f));
            verts.push_back(SCNVector3Make(cx, yTop, cz));
            norms.push_back(inwardN);
            uvs.push_back(CGPointMake(u, 0.0f));
        }
        for (int i = 0; i < cylSegs; ++i) {
            int32_t a = i * 2, c = a + 1, b = a + 2, d = a + 3;
            idx.push_back(a); idx.push_back(b); idx.push_back(d);
            idx.push_back(a); idx.push_back(d); idx.push_back(c);
        }
        SCNGeometrySource *vs = [SCNGeometrySource geometrySourceWithVertices:verts.data() count:verts.size()];
        SCNGeometrySource *ns = [SCNGeometrySource geometrySourceWithNormals:norms.data() count:norms.size()];
        SCNGeometrySource *ts = [SCNGeometrySource geometrySourceWithTextureCoordinates:uvs.data() count:uvs.size()];
        SCNGeometryElement *el = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:idx.data() length:idx.size() * sizeof(int32_t)]
                                                               primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                              primitiveCount:idx.size() / 3
                                                               bytesPerIndex:sizeof(int32_t)];
        SCNGeometry *domeCyl = [SCNGeometry geometryWithSources:@[vs, ns, ts] elements:@[el]];
        domeCyl.materials = @[_windowSkyMat];
        SCNNode *domeNode = [SCNNode nodeWithGeometry:domeCyl];
        domeNode.position = SCNVector3Make(0.0f, 0.0f, 0.0f);
        domeNode.castsShadow = NO;
        [_windowOutsideNode addChildNode:domeNode];
    }

    // Overhead luminous overcast Kyoto woodland sky & soft cedar canopy cap (visible through recessed walnut skylight!)
    _skylightCapMat = [SCNMaterial material];
    _skylightCapMat.lightingModelName = SCNLightingModelConstant;
    _skylightCapMat.diffuse.contents = [EBProceduralTextures skylightCanopySkyTextureForLightPos:_currentLightPos];
    _skylightCapMat.doubleSided = YES;
    SCNPlane *skyCap = [SCNPlane planeWithWidth:15.6 height:15.6];
    skyCap.materials = @[_skylightCapMat];
    SCNNode *skyCapNode = [SCNNode nodeWithGeometry:skyCap];
    skyCapNode.eulerAngles = SCNVector3Make((float)(M_PI * 0.5), 0, 0);
    skyCapNode.position = SCNVector3Make(0, 4.55f, 0);
    skyCapNode.castsShadow = NO;
    [_windowOutsideNode addChildNode:skyCapNode];

    // Layer 1: Soft-Feathered Near-Field 3D Mossy Woodland Set-Extension (melts seamlessly into the 360° panoramic creek
    // with ZERO harsh flat-slab horizon line!) + Sculpted 3D Mossy Boulders + Delicate Multi-Pinna Woodland Ferns!
    SCNMaterial *extGroundMat = [SCNMaterial material];
    extGroundMat.lightingModelName = SCNLightingModelPhysicallyBased;
    extGroundMat.diffuse.contents = [EBProceduralTextures exteriorMossyGroundTexture];
    extGroundMat.diffuse.contentsTransform = SCNMatrix4MakeScale(3.6f, 3.6f, 1.0f);
    extGroundMat.diffuse.wrapS = SCNWrapModeRepeat;
    extGroundMat.diffuse.wrapT = SCNWrapModeRepeat;
    extGroundMat.transparent.contents = [EBProceduralTextures exteriorGroundRadialMaskTexture];
    extGroundMat.transparencyMode = SCNTransparencyModeRGBZero;
    extGroundMat.roughness.contents = @(0.96);
    extGroundMat.metalness.contents = @(0.0);

    SCNPlane *extGround = [SCNPlane planeWithWidth:6.8 height:6.8];
    extGround.materials = @[extGroundMat];
    SCNNode *extGroundNode = [SCNNode nodeWithGeometry:extGround];
    extGroundNode.eulerAngles = SCNVector3Make((float)(-M_PI * 0.5), 0, 0);
    extGroundNode.position = SCNVector3Make(0.0f, -0.84f, -0.15f);
    extGroundNode.castsShadow = NO;
    [_windowOutsideNode addChildNode:extGroundNode];

    // Sculpted 3D Moss-Capped River Boulders placed purely outside the pavilion walls (true foreground 3D parallax!)
    SCNMaterial *boulderRockMat = [SCNMaterial material];
    boulderRockMat.lightingModelName = SCNLightingModelPhysicallyBased;
    boulderRockMat.diffuse.contents = [EBProceduralTextures seiryuRockDiffuseTexture];
    boulderRockMat.normal.contents = [EBProceduralTextures seiryuRockNormalTexture];
    boulderRockMat.normal.intensity = 0.78;
    boulderRockMat.roughness.contents = @(0.80);

    auto addMossyBoulder = ^(float x, float y, float z, float rx, float ry, float rz, float yaw, BOOL withMossCap) {
        SCNNode *bn = [SCNNode node];
        bn.position = SCNVector3Make(x, y, z);
        bn.eulerAngles = SCNVector3Make(0, yaw, 0);
        [self->_windowOutsideNode addChildNode:bn];

        SCNSphere *rockSp = [SCNSphere sphereWithRadius:1.0];
        rockSp.segmentCount = 16;
        rockSp.materials = @[boulderRockMat];
        SCNNode *rn = [SCNNode nodeWithGeometry:rockSp];
        rn.scale = SCNVector3Make(rx, ry, rz);
        rn.castsShadow = NO;
        [bn addChildNode:rn];

        if (withMossCap) {
            SCNSphere *mossCap = [SCNSphere sphereWithRadius:1.0];
            mossCap.segmentCount = 14;
            mossCap.materials = @[kokedamaMossMat];
            SCNNode *mn = [SCNNode nodeWithGeometry:mossCap];
            mn.position = SCNVector3Make(0, ry * 0.26f, 0);
            mn.scale = SCNVector3Make(rx * 0.90f, ry * 0.78f, rz * 0.90f);
            mn.castsShadow = NO;
            [bn addChildNode:mn];
        }
    };

    // Left mossy woodland boulders (clearly seen through left sliding glass wall!)
    addMossyBoulder(-1.95f, -0.66f, -0.45f, 0.38f, 0.26f, 0.32f, 0.4f, YES);
    addMossyBoulder(-2.35f, -0.60f, -1.25f, 0.46f, 0.32f, 0.40f, 1.1f, YES);
    addMossyBoulder(-1.82f, -0.74f,  0.42f, 0.28f, 0.18f, 0.24f, 2.2f, YES);
    // Rear & side mossy stream-edge boulders (framing the photographic creek without blocking the central vista!)
    addMossyBoulder(-1.35f, -0.72f, -2.05f, 0.34f, 0.22f, 0.28f, 0.7f, YES);
    addMossyBoulder(-0.85f, -0.76f, -1.78f, 0.22f, 0.14f, 0.19f, 1.4f, YES);
    addMossyBoulder( 1.28f, -0.74f, -1.92f, 0.30f, 0.19f, 0.25f, 2.3f, YES);
    addMossyBoulder( 1.85f, -0.72f, -0.95f, 0.28f, 0.18f, 0.24f, 0.5f, YES);
    addMossyBoulder( 2.25f, -0.68f,  0.18f, 0.34f, 0.22f, 0.29f, 1.7f, YES);
    addMossyBoulder(-1.15f, -0.74f,  2.15f, 0.32f, 0.20f, 0.26f, 1.3f, YES);
    addMossyBoulder( 0.95f, -0.75f,  2.25f, 0.28f, 0.18f, 0.24f, 0.4f, YES);

    // Layer 2: Slender Realistic Japanese Cedar Trunks (杉木) framing Left & Far-Right Vistas (ZERO giant green cone collars,
    // ZERO giant plastic paddles, and keeping the central rear creek panorama 100% unobstructed!)
    SCNMaterial *cedarBarkMat = [SCNMaterial material];
    cedarBarkMat.lightingModelName = SCNLightingModelPhysicallyBased;
    cedarBarkMat.diffuse.contents = [EBProceduralTextures driftwoodBarkDiffuseTexture];
    cedarBarkMat.diffuse.contentsTransform = SCNMatrix4MakeScale(4.0f, 10.0f, 1.0f);
    cedarBarkMat.diffuse.wrapS = SCNWrapModeRepeat;
    cedarBarkMat.diffuse.wrapT = SCNWrapModeRepeat;
    cedarBarkMat.normal.contents = [EBProceduralTextures driftwoodBarkNormalTexture];
    cedarBarkMat.normal.contentsTransform = SCNMatrix4MakeScale(4.0f, 10.0f, 1.0f);
    cedarBarkMat.normal.wrapS = SCNWrapModeRepeat;
    cedarBarkMat.normal.wrapT = SCNWrapModeRepeat;
    cedarBarkMat.normal.intensity = 0.85;
    cedarBarkMat.multiply.contents = [UIColor colorWithRed:0.62 green:0.58 blue:0.52 alpha:1.0];
    cedarBarkMat.roughness.contents = @(0.94);

    SCNGeometry *extFernGeom = buildCompoundFrondGeom(0.56f, 0.115f, 0.018f, 0.16f, 0.20f, 15, woodlandFernMat);

    auto addCedarTree = ^(float x, float z, float radius, float height, float leanZ) {
        SCNNode *tree = [SCNNode node];
        tree.position = SCNVector3Make(x, -0.92f, z);
        tree.eulerAngles = SCNVector3Make(leanZ, x * 1.7f + z, 0);
        [self->_windowOutsideNode addChildNode:tree];

        SCNCone *trunk = [SCNCone coneWithTopRadius:radius * 0.60f bottomRadius:radius * 1.15f height:height];
        trunk.radialSegmentCount = 14;
        trunk.materials = @[cedarBarkMat];
        SCNNode *tn = [SCNNode nodeWithGeometry:trunk];
        tn.position = SCNVector3Make(0, height * 0.5f, 0);
        tn.castsShadow = NO;
        [tree addChildNode:tn];
    };

    // Flanking slender Japanese cedars on left bank, far corners & rear (+Z) -> rich 3D parallax without blocking center creek!
    addCedarTree(-2.05f, -0.68f, 0.115f, 6.2f,  0.012f); // Signature Kyoto cedar visible through left window!
    addCedarTree(-2.65f, -1.85f, 0.125f, 6.4f, -0.010f);
    addCedarTree(-1.82f, -2.55f, 0.110f, 6.2f,  0.014f); // Rear-left corner flank
    addCedarTree(-2.85f,  0.55f, 0.120f, 6.0f,  0.010f);
    addCedarTree( 1.92f, -2.35f, 0.115f, 6.2f, -0.012f); // Rear-right corner flank
    addCedarTree( 2.55f, -1.25f, 0.125f, 6.3f,  0.012f);
    addCedarTree( 2.85f,  0.35f, 0.120f, 6.1f, -0.010f);
    addCedarTree(-1.85f,  2.35f, 0.115f, 5.9f, -0.012f); // Behind viewer (+Z)
    addCedarTree( 1.65f,  2.45f, 0.115f, 5.9f,  0.010f);

    // Delicate 3D Exterior Woodland Fern Clusters positioned strictly >= 0.52m outside all glass walls (ZERO knee-wall clipping!)
    auto addExteriorFernCluster = ^(float x, float y, float z, float scale, int fronds) {
        SCNNode *cl = [SCNNode node];
        cl.position = SCNVector3Make(x, y, z);
        [self->_windowOutsideNode addChildNode:cl];
        for (int f = 0; f < fronds; ++f) {
            float ya = (float)f * 2.39996f + x * 2.1f + z;
            float tier = (float)f / (float)MAX(1, fronds - 1);
            SCNNode *fn = [SCNNode nodeWithGeometry:extFernGeom];
            float sc = scale * (1.06f - 0.34f * tier);
            fn.scale = SCNVector3Make(sc, sc, sc);
            fn.eulerAngles = SCNVector3Make(-0.18f - 0.54f * tier, ya, (f % 2 == 0 ? 0.08f : -0.08f));
            fn.castsShadow = NO;
            [cl addChildNode:fn];
        }
    };

    // Left glass exterior lush woodland fern embankment (all x <= -1.78m)
    addExteriorFernCluster(-1.82f, -0.80f, -0.08f, 0.88f, 9);
    addExteriorFernCluster(-1.92f, -0.78f, -0.95f, 0.96f, 9);
    addExteriorFernCluster(-1.84f, -0.80f,  0.75f, 0.84f, 8);
    addExteriorFernCluster(-2.45f, -0.70f, -0.52f, 1.05f, 9);
    // Rear window exterior creek-edge flanking ferns (all z <= -1.62m)
    addExteriorFernCluster(-1.28f, -0.82f, -1.68f, 0.90f, 8);
    addExteriorFernCluster(-0.68f, -0.84f, -1.82f, 0.78f, 7);
    addExteriorFernCluster( 1.24f, -0.82f, -1.70f, 0.90f, 8);
    // Right glass exterior bank ferns (all x >= +1.80m)
    addExteriorFernCluster( 1.82f, -0.82f, -0.58f, 0.84f, 8);
    addExteriorFernCluster( 1.88f, -0.82f,  0.65f, 0.88f, 8);
    addExteriorFernCluster( 2.48f, -0.78f, -0.15f, 0.98f, 8);
    // Behind-viewer (+Z >= 1.98m) ferns for 360° seamless orbits
    addExteriorFernCluster(-1.05f, -0.82f,  2.02f, 0.88f, 8);
    addExteriorFernCluster( 0.92f, -0.82f,  2.05f, 0.86f, 8);

    // Subtle atmospheric woodland mist veil separating midground creek vista from distant cedar forest
    _exteriorMistMat = [SCNMaterial material];
    _exteriorMistMat.lightingModelName = SCNLightingModelConstant;
    _exteriorMistMat.diffuse.contents = [UIColor colorWithRed:0.86 green:0.90 blue:0.87 alpha:0.09];
    _exteriorMistMat.blendMode = SCNBlendModeAlpha;
    _exteriorMistMat.writesToDepthBuffer = NO;
    _exteriorMistMat.doubleSided = YES;
    SCNPlane *mistPlane = [SCNPlane planeWithWidth:9.0 height:3.4];
    mistPlane.materials = @[_exteriorMistMat];
    SCNNode *mistNode = [SCNNode nodeWithGeometry:mistPlane];
    mistNode.position = SCNVector3Make(0.15f, 0.72f, -4.65f);
    mistNode.renderingOrder = 1;
    mistNode.castsShadow = NO;
    [_windowOutsideNode addChildNode:mistNode];

    // Contact shadow helper for grounded vessels, stands, and floor planters
    SCNPlane *propAoPlane = [SCNPlane planeWithWidth:1.0 height:1.0];
    SCNMaterial *propAoMat = [SCNMaterial material];
    propAoMat.diffuse.contents = [EBProceduralTextures contactShadowTexture];
    propAoMat.blendMode = SCNBlendModeMultiply;
    propAoMat.writesToDepthBuffer = NO;
    propAoMat.lightingModelName = SCNLightingModelConstant;
    propAoPlane.materials = @[propAoMat];

    auto addGroundAO = ^(SCNNode *parent, float diameter, float yOff) {
        SCNNode *ao = [SCNNode nodeWithGeometry:propAoPlane];
        ao.eulerAngles = SCNVector3Make((float)(-M_PI * 0.5), 0, 0);
        ao.position = SCNVector3Make(0, yOff, 0);
        ao.scale = SCNVector3Make(diameter, diameter, 1.0f);
        ao.renderingOrder = 2;
        ao.castsShadow = NO;
        [parent addChildNode:ao];
    };

    // 2c) Concept C Grounded Under-Desk Storage Props on Lower Walnut Slatted Shelf (y = -0.432m)
    // Three handmade matte earthy stoneware vessels + open-weave bamboo basket (matching Concept C!)
    {
        std::vector<SCNVector3> cupProf = {
            SCNVector3Make(0.048f, 0.000f, 0.00f),
            SCNVector3Make(0.056f, 0.032f, 0.25f),
            SCNVector3Make(0.059f, 0.105f, 0.86f),
            SCNVector3Make(0.054f, 0.116f, 0.96f),
            SCNVector3Make(0.049f, 0.114f, 1.00f),
        };
        SCNGeometry *cupGeomOat = [self buildLatheFromRadii:cupProf radialSegs:24 invertWinding:NO];
        cupGeomOat.materials = @[stonewareOatMat];
        SCNGeometry *cupGeomUmber = [self buildLatheFromRadii:cupProf radialSegs:24 invertWinding:NO];
        cupGeomUmber.materials = @[stonewareUmberMat];
        SCNGeometry *cupGeomClay = [self buildLatheFromRadii:cupProf radialSegs:24 invertWinding:NO];
        cupGeomClay.materials = @[stonewareClayMat];

        SCNNode *v1 = [SCNNode nodeWithGeometry:cupGeomOat];
        v1.position = SCNVector3Make(-0.18f, -0.432f, -0.10f);
        v1.scale = SCNVector3Make(1.06f, 1.08f, 1.06f);
        v1.castsShadow = NO;
        [_deskNode addChildNode:v1];
        addGroundAO(v1, 0.16f, 0.001f);

        SCNNode *v2 = [SCNNode nodeWithGeometry:cupGeomUmber];
        v2.position = SCNVector3Make(-0.04f, -0.432f, -0.23f);
        v2.scale = SCNVector3Make(0.96f, 0.92f, 0.96f);
        v2.castsShadow = NO;
        [_deskNode addChildNode:v2];
        addGroundAO(v2, 0.15f, 0.001f);

        SCNNode *v3 = [SCNNode nodeWithGeometry:cupGeomClay];
        v3.position = SCNVector3Make(-0.02f, -0.432f, -0.05f);
        v3.scale = SCNVector3Make(0.84f, 0.80f, 0.84f);
        v3.castsShadow = NO;
        [_deskNode addChildNode:v3];
        addGroundAO(v3, 0.14f, 0.001f);

        // Natural open-weave bamboo/rattan basket on right side of lower slatted shelf
        SCNNode *basket = [SCNNode node];
        basket.position = SCNVector3Make(0.20f, -0.432f, -0.16f);
        [_deskNode addChildNode:basket];
        addGroundAO(basket, 0.25f, 0.001f);
        std::vector<SCNVector3> bskProf = {
            SCNVector3Make(0.088f, 0.000f, 0.00f),
            SCNVector3Make(0.106f, 0.048f, 0.36f),
            SCNVector3Make(0.108f, 0.118f, 0.92f),
            SCNVector3Make(0.098f, 0.120f, 1.00f),
        };
        SCNGeometry *bskGeom = [self buildLatheFromRadii:bskProf radialSegs:24 invertWinding:NO];
        bskGeom.materials = @[rugMat];
        SCNNode *bskNode = [SCNNode nodeWithGeometry:bskGeom];
        bskNode.castsShadow = NO;
        [basket addChildNode:bskNode];
    }

    // 2d) Concept C Curated Floor Greenery on Low Handmade Kyoto Walnut Plant Stands (花几)!
    // Leaves generous calm slate-floor breathing room so the emerald terrarium leads as the hero centerpiece.
    auto buildWalnutPlinth = ^(SCNNode *parent, float topW, float topD, float height, BOOL tallStool) {
        SCNBox *top = [SCNBox boxWithWidth:topW height:0.018 length:topD chamferRadius:0.002];
        top.materials = @[walnutFrameMat];
        SCNNode *tn = [SCNNode nodeWithGeometry:top];
        tn.position = SCNVector3Make(0, height - 0.009f, 0);
        tn.castsShadow = NO;
        [parent addChildNode:tn];
        float lx = topW * 0.40f, lz = topD * 0.40f;
        float legW = tallStool ? 0.018f : 0.022f;
        for (int ix = -1; ix <= 1; ix += 2) {
            for (int iz = -1; iz <= 1; iz += 2) {
                SCNBox *leg = [SCNBox boxWithWidth:legW height:height - 0.012f length:legW chamferRadius:0.0015];
                leg.materials = @[walnutFrameMat];
                SCNNode *ln = [SCNNode nodeWithGeometry:leg];
                ln.position = SCNVector3Make(ix * lx, (height - 0.012f) * 0.5f, iz * lz);
                ln.castsShadow = NO;
                [parent addChildNode:ln];
            }
        }
        if (tallStool) {
            // Delicate cross-brace rung on the 4-legged fern stand
            SCNBox *rung = [SCNBox boxWithWidth:topW * 0.80f height:0.012 length:0.014 chamferRadius:0.001];
            rung.materials = @[walnutFrameMat];
            SCNNode *rn = [SCNNode nodeWithGeometry:rung];
            rn.position = SCNVector3Make(0, height * 0.36f, 0);
            rn.castsShadow = NO;
            [parent addChildNode:rn];
        }
    };

    // Floor Stand 1 (Rear-Right Left): 4-Legged Walnut Plant Stool + Lush Cascading Boston Fern (波士顿蕨)
    {
        SCNNode *stand1 = [SCNNode node];
        stand1.position = SCNVector3Make(0.54f, floorY, -0.82f);
        [_roomNode addChildNode:stand1];
        addGroundAO(stand1, 0.26f, 0.002f);
        const float standH = 0.135f;
        buildWalnutPlinth(stand1, 0.165f, 0.165f, standH, YES);

        std::vector<SCNVector3> potProf = {
            SCNVector3Make(0.056f, 0.000f, 0.00f),
            SCNVector3Make(0.068f, 0.036f, 0.30f),
            SCNVector3Make(0.074f, 0.115f, 0.88f),
            SCNVector3Make(0.066f, 0.120f, 1.00f),
        };
        SCNGeometry *potGeom = [self buildLatheFromRadii:potProf radialSegs:24 invertWinding:NO];
        potGeom.materials = @[stonewareClayMat];
        SCNNode *potNode = [SCNNode nodeWithGeometry:potGeom];
        potNode.position = SCNVector3Make(0, standH, 0);
        potNode.castsShadow = NO;
        [stand1 addChildNode:potNode];

        SCNCylinder *potSoil = [SCNCylinder cylinderWithRadius:0.064 height:0.010];
        potSoil.radialSegmentCount = 18;
        potSoil.materials = @[potSoilMat];
        SCNNode *psn = [SCNNode nodeWithGeometry:potSoil];
        psn.position = SCNVector3Make(0, standH + 0.110f, 0);
        psn.castsShadow = NO;
        [stand1 addChildNode:psn];

        SCNGeometry *bostonFrond = buildCompoundFrondGeom(0.22f, 0.042f, 0.0095f, 0.075f, 0.088f, 14, fernLeafMat);
        for (int k = 0; k < 16; ++k) {
            float tier = (float)k / 15.0f;
            float ya = (float)k * 2.39996f + 0.15f;
            float sc = 1.08f - 0.34f * tier;
            SCNNode *fn = [SCNNode nodeWithGeometry:bostonFrond];
            fn.position = SCNVector3Make(sinf(ya) * 0.012f, standH + 0.112f, cosf(ya) * 0.012f);
            fn.scale = SCNVector3Make(sc, sc, sc);
            fn.eulerAngles = SCNVector3Make(-0.16f - 0.68f * tier, ya, (k % 2 == 0 ? 0.10f : -0.10f));
            fn.castsShadow = NO;
            [stand1 addChildNode:fn];
        }
    }

    // Floor Stand 2 (Rear-Right Center): Low Kyoto Walnut Plinth + Stoneware Cylinder + Graceful Parlour Palm (袖珍椰子)
    {
        SCNNode *stand2 = [SCNNode node];
        stand2.position = SCNVector3Make(0.78f, floorY, -0.82f);
        [_roomNode addChildNode:stand2];
        addGroundAO(stand2, 0.28f, 0.002f);
        const float standH = 0.072f;
        buildWalnutPlinth(stand2, 0.185f, 0.185f, standH, NO);

        std::vector<SCNVector3> potProf = {
            SCNVector3Make(0.062f, 0.000f, 0.00f),
            SCNVector3Make(0.066f, 0.060f, 0.40f),
            SCNVector3Make(0.068f, 0.145f, 0.92f),
            SCNVector3Make(0.060f, 0.150f, 1.00f),
        };
        SCNGeometry *potGeom = [self buildLatheFromRadii:potProf radialSegs:24 invertWinding:NO];
        potGeom.materials = @[stonewareOatMat];
        SCNNode *potNode = [SCNNode nodeWithGeometry:potGeom];
        potNode.position = SCNVector3Make(0, standH, 0);
        potNode.castsShadow = NO;
        [stand2 addChildNode:potNode];

        SCNCylinder *potSoil = [SCNCylinder cylinderWithRadius:0.058 height:0.010];
        potSoil.radialSegmentCount = 18;
        potSoil.materials = @[potSoilMat];
        SCNNode *psn = [SCNNode nodeWithGeometry:potSoil];
        psn.position = SCNVector3Make(0, standH + 0.140f, 0);
        psn.castsShadow = NO;
        [stand2 addChildNode:psn];

        SCNGeometry *palmFrond = buildCompoundFrondGeom(0.28f, 0.065f, 0.011f, 0.105f, 0.088f, 12, fernLeafMat);
        for (int k = 0; k < 12; ++k) {
            float tier = (float)k / 11.0f;
            float ya = (float)k * 2.39996f + 0.6f;
            float sc = 1.05f - 0.30f * tier;
            float stemH = 0.095f + 0.125f * tier;
            std::vector<SCNVector3> stPts = {
                SCNVector3Make(sinf(ya) * 0.010f, standH + 0.138f, cosf(ya) * 0.010f),
                SCNVector3Make(sinf(ya) * 0.032f, standH + 0.138f + stemH, cosf(ya) * 0.032f),
            };
            SCNNode *st = [self buildSmoothRoundedTubeFromPoints:stPts filletRadius:0.014f tubeRadius:0.0024f material:plantStemMat];
            st.castsShadow = NO;
            [stand2 addChildNode:st];

            SCNNode *fn = [SCNNode nodeWithGeometry:palmFrond];
            fn.position = stPts.back();
            fn.scale = SCNVector3Make(sc, sc, sc);
            fn.eulerAngles = SCNVector3Make(-0.34f - 0.48f * tier, ya, (k % 2 == 0 ? 0.08f : -0.08f));
            fn.castsShadow = NO;
            [stand2 addChildNode:fn];
        }
    }

    // Floor Stand 3 (Rear-Right Corner): Low Kyoto Walnut Plinth + Shallow Stoneware Dish + Moss Kokedama Bonsai (苔玉盆景!)
    {
        SCNNode *stand3 = [SCNNode node];
        stand3.position = SCNVector3Make(1.01f, floorY, -0.78f);
        [_roomNode addChildNode:stand3];
        addGroundAO(stand3, 0.28f, 0.002f);
        const float standH = 0.072f;
        buildWalnutPlinth(stand3, 0.195f, 0.195f, standH, NO);

        // Shallow handmade ceramic saucer
        std::vector<SCNVector3> saucerProf = {
            SCNVector3Make(0.056f, 0.000f, 0.00f),
            SCNVector3Make(0.086f, 0.016f, 0.55f),
            SCNVector3Make(0.094f, 0.030f, 0.92f),
            SCNVector3Make(0.088f, 0.032f, 1.00f),
        };
        SCNGeometry *saucerGeom = [self buildLatheFromRadii:saucerProf radialSegs:24 invertWinding:NO];
        saucerGeom.materials = @[stonewareOatMat];
        SCNNode *sn = [SCNNode nodeWithGeometry:saucerGeom];
        sn.position = SCNVector3Make(0, standH, 0);
        sn.castsShadow = NO;
        [stand3 addChildNode:sn];

        // Velvet moss kokedama sphere nestled in the saucer
        SCNSphere *mossBall = [SCNSphere sphereWithRadius:0.064];
        mossBall.segmentCount = 20;
        mossBall.materials = @[kokedamaMossMat];
        SCNNode *mbn = [SCNNode nodeWithGeometry:mossBall];
        mbn.position = SCNVector3Make(0, standH + 0.062f, 0);
        mbn.scale = SCNVector3Make(1.06f, 0.88f, 1.04f);
        mbn.castsShadow = NO;
        [stand3 addChildNode:mbn];

        // Sculptural gnarled miniature Japanese maple/ficus bonsai trunk + delicate leafy crown pads
        std::vector<SCNVector3> trunkPts = {
            SCNVector3Make(0.000f, standH + 0.110f, 0.000f),
            SCNVector3Make(-0.018f, standH + 0.185f, 0.008f),
            SCNVector3Make( 0.014f, standH + 0.255f, -0.006f),
            SCNVector3Make(-0.006f, standH + 0.315f, 0.004f),
        };
        SCNNode *bTrunk = [self buildSmoothRoundedTubeFromPoints:trunkPts filletRadius:0.024f tubeRadius:0.0065f material:bonsaiBarkMat];
        bTrunk.castsShadow = NO;
        [stand3 addChildNode:bTrunk];

        std::vector<SCNVector3> branch1 = {
            SCNVector3Make(-0.012f, standH + 0.215f, 0.004f),
            SCNVector3Make(-0.062f, standH + 0.245f, 0.018f),
            SCNVector3Make(-0.095f, standH + 0.262f, 0.022f),
        };
        SCNNode *b1 = [self buildSmoothRoundedTubeFromPoints:branch1 filletRadius:0.016f tubeRadius:0.0036f material:bonsaiBarkMat];
        b1.castsShadow = NO;
        [stand3 addChildNode:b1];

        std::vector<SCNVector3> branch2 = {
            SCNVector3Make(0.010f, standH + 0.250f, -0.005f),
            SCNVector3Make(0.058f, standH + 0.285f, -0.016f),
            SCNVector3Make(0.092f, standH + 0.298f, -0.012f),
        };
        SCNNode *b2 = [self buildSmoothRoundedTubeFromPoints:branch2 filletRadius:0.016f tubeRadius:0.0036f material:bonsaiBarkMat];
        b2.castsShadow = NO;
        [stand3 addChildNode:b2];

        SCNGeometry *bonsaiLeaf = buildCurvedLeafGeom(0.042f, 0.028f, 0.008f, 0.006f, 0.004f, NO, fernLeafMat);
        const float padCenters[3][3] = {
            {-0.092f, standH + 0.265f,  0.022f},
            { 0.090f, standH + 0.300f, -0.012f},
            {-0.006f, standH + 0.328f,  0.004f},
        };
        for (int p = 0; p < 3; ++p) {
            for (int l = 0; l < 11; ++l) {
                float ya = (float)l * 2.39996f + p;
                float r = 0.012f + 0.026f * ((float)l / 10.0f);
                SCNNode *ln = [SCNNode nodeWithGeometry:bonsaiLeaf];
                ln.position = SCNVector3Make(padCenters[p][0] + sinf(ya) * r,
                                             padCenters[p][1] + 0.016f * (1.0f - r / 0.04f),
                                             padCenters[p][2] + cosf(ya) * r);
                ln.eulerAngles = SCNVector3Make(0.18f + 0.14f * (l % 3), ya, 0.08f);
                ln.castsShadow = NO;
                [stand3 addChildNode:ln];
            }
        }
    }

    // Floor Stand 4 (Left Perimeter): Low Walnut Plinth + Stoneware Pot + Watermelon Peperomia (balances left orbits!)
    {
        SCNNode *standL = [SCNNode node];
        standL.position = SCNVector3Make(-0.92f, floorY, -0.58f);
        [_roomNode addChildNode:standL];
        addGroundAO(standL, 0.28f, 0.002f);
        const float standH = 0.072f;
        buildWalnutPlinth(standL, 0.185f, 0.185f, standH, NO);

        std::vector<SCNVector3> potProf = {
            SCNVector3Make(0.062f, 0.000f, 0.00f),
            SCNVector3Make(0.074f, 0.055f, 0.42f),
            SCNVector3Make(0.078f, 0.132f, 0.90f),
            SCNVector3Make(0.070f, 0.138f, 1.00f),
        };
        SCNGeometry *potGeom = [self buildLatheFromRadii:potProf radialSegs:24 invertWinding:NO];
        potGeom.materials = @[stonewareUmberMat];
        SCNNode *potNode = [SCNNode nodeWithGeometry:potGeom];
        potNode.position = SCNVector3Make(0, standH, 0);
        potNode.castsShadow = NO;
        [standL addChildNode:potNode];

        SCNCylinder *potSoil = [SCNCylinder cylinderWithRadius:0.068 height:0.010];
        potSoil.radialSegmentCount = 18;
        potSoil.materials = @[potSoilMat];
        SCNNode *psn = [SCNNode nodeWithGeometry:potSoil];
        psn.position = SCNVector3Make(0, standH + 0.128f, 0);
        psn.castsShadow = NO;
        [standL addChildNode:psn];

        SCNGeometry *pepBlade = buildCurvedLeafGeom(0.105f, 0.086f, 0.020f, 0.026f, 0.008f, NO, peperomiaMat);
        for (int k = 0; k < 12; ++k) {
            float tier = (float)k / 11.0f;
            float ya = (float)k * 2.39996f + 0.4f;
            float stemH = 0.060f + 0.078f * tier;
            float outR = 0.058f - 0.024f * tier;
            SCNVector3 tip = SCNVector3Make(sinf(ya) * outR, standH + 0.128f + stemH, cosf(ya) * outR);
            std::vector<SCNVector3> petPts = {
                SCNVector3Make(sinf(ya) * 0.010f, standH + 0.126f, cosf(ya) * 0.010f),
                SCNVector3Make(tip.x * 0.55f, standH + 0.128f + stemH * 0.65f, tip.z * 0.55f),
                tip,
            };
            SCNNode *pet = [self buildSmoothRoundedTubeFromPoints:petPts filletRadius:0.016f tubeRadius:0.0022f material:plantStemMat];
            pet.castsShadow = NO;
            [standL addChildNode:pet];

            SCNNode *ln = [SCNNode nodeWithGeometry:pepBlade];
            ln.position = tip;
            float sc = 1.05f - 0.25f * tier;
            ln.scale = SCNVector3Make(sc, sc, sc);
            ln.eulerAngles = SCNVector3Make(0.20f + 0.14f * (k % 3), ya, (k % 2 == 0 ? 0.10f : -0.10f));
            ln.castsShadow = NO;
            [standL addChildNode:ln];
        }
    }

    // 3) Concept C Minimalist Desktop Companion: ONLY the Sculptural Matte-Black Ceramic & Brushed-Brass Plant Mister!
    // Keeps the smoked-walnut tabletop calm, uncluttered, and 100% focused on the hero glass terrarium.
    _tablePropsNode = [SCNNode node];
    [_scene.rootNode addChildNode:_tablePropsNode];

    {
        SCNNode *mister = [SCNNode node];
        mister.position = SCNVector3Make(0.235f, 0.0f, -0.095f);
        mister.eulerAngles = SCNVector3Make(0, -0.35f, 0);
        [_tablePropsNode addChildNode:mister];
        addGroundAO(mister, 0.11f, 0.0008f);

        std::vector<SCNVector3> bodyProf = {
            SCNVector3Make(0.025f, 0.000f, 0.00f),
            SCNVector3Make(0.032f, 0.014f, 0.18f),
            SCNVector3Make(0.033f, 0.056f, 0.60f),
            SCNVector3Make(0.023f, 0.076f, 0.84f),
            SCNVector3Make(0.013f, 0.088f, 0.95f),
            SCNVector3Make(0.013f, 0.094f, 1.00f),
        };
        SCNGeometry *mBodyGeom = [self buildLatheFromRadii:bodyProf radialSegs:28 invertWinding:NO];
        mBodyGeom.materials = @[matteBlackCeramicMat];
        SCNNode *mBodyNode = [SCNNode nodeWithGeometry:mBodyGeom];
        mBodyNode.castsShadow = NO;
        [mister addChildNode:mBodyNode];

        std::vector<SCNVector3> pumpProf = {
            SCNVector3Make(0.0135f, 0.092f, 0.00f),
            SCNVector3Make(0.0140f, 0.106f, 0.45f),
            SCNVector3Make(0.0095f, 0.114f, 0.72f),
            SCNVector3Make(0.0080f, 0.124f, 0.90f),
            SCNVector3Make(0.0012f, 0.127f, 1.00f),
        };
        SCNGeometry *pumpGeom = [self buildLatheFromRadii:pumpProf radialSegs:20 invertWinding:NO];
        pumpGeom.materials = @[brassPropMat];
        SCNNode *pumpNode = [SCNNode nodeWithGeometry:pumpGeom];
        pumpNode.castsShadow = NO;
        [mister addChildNode:pumpNode];

        std::vector<SCNVector3> spoutPts = {
            SCNVector3Make(0.006f, 0.112f, 0.0f),
            SCNVector3Make(0.028f, 0.116f, 0.0f),
            SCNVector3Make(0.038f, 0.119f, 0.0f),
        };
        SCNNode *spoutNode = [self buildSmoothRoundedTubeFromPoints:spoutPts filletRadius:0.008f tubeRadius:0.0024f material:brassPropMat];
        spoutNode.castsShadow = NO;
        [mister addChildNode:spoutNode];

        SCNTorus *fingerRing = [SCNTorus torusWithRingRadius:0.0105 pipeRadius:0.0016];
        fingerRing.ringSegmentCount = 20;
        fingerRing.pipeSegmentCount = 8;
        fingerRing.materials = @[brassPropMat];
        SCNNode *ringNode = [SCNNode nodeWithGeometry:fingerRing];
        ringNode.eulerAngles = SCNVector3Make((float)(M_PI * 0.5), 0, 0);
        ringNode.position = SCNVector3Make(-0.019f, 0.104f, 0.0f);
        ringNode.castsShadow = NO;
        [mister addChildNode:ringNode];
    }

    // NOTE: Removed floating mid-air _foregroundLeafNode slabs; Phase 2+ uses grounded 3D woodland & floor plants.
    _foregroundLeafNode = [SCNNode node];
    _foregroundLeafNode.hidden = YES;

    // Dappled window sunlit light patch across tabletop
    SCNPlane *goboPlane = [SCNPlane planeWithWidth:0.82 height:0.64];
    SCNMaterial *goboMat = [SCNMaterial material];
    goboMat.diffuse.contents = [EBProceduralTextures dappledSunGoboTexture];
    goboMat.blendMode = SCNBlendModeAlpha;
    goboMat.transparencyMode = SCNTransparencyModeAOne;
    goboMat.writesToDepthBuffer = NO;
    goboMat.lightingModelName = SCNLightingModelConstant;
    goboPlane.materials = @[goboMat];
    _sunPatchNode = [SCNNode nodeWithGeometry:goboPlane];
    _sunPatchNode.eulerAngles = SCNVector3Make((float)(-M_PI * 0.5), 0.0f, 0.0f);
    _sunPatchNode.position = SCNVector3Make(0.05f, 0.0006f, 0.01f);
    _sunPatchNode.renderingOrder = 3;
    _sunPatchNode.castsShadow = NO;
    [_scene.rootNode addChildNode:_sunPatchNode];

    // Adaptive matte charcoal & brushed brass desktop plant grow lamp (shown on GrowLamp zone)
    _growLampNode = [SCNNode node];
    [_scene.rootNode addChildNode:_growLampNode];
    [self rebuildGrowLampGeometryForBottleHeight:_bottleHeightM bottleRadius:_bottleInnerRadiusM];

    // Soft multiply-blended grounding shadow beneath coaster + inner glass rim shadow on top of coaster
    SCNPlane *shadowPlane = [SCNPlane planeWithWidth:1.0 height:1.0];
    SCNMaterial *sMat = [SCNMaterial material];
    sMat.diffuse.contents = [EBProceduralTextures contactShadowTexture];
    sMat.blendMode = SCNBlendModeMultiply;
    sMat.writesToDepthBuffer = NO;
    sMat.lightingModelName = SCNLightingModelConstant;
    shadowPlane.materials = @[sMat];
    _contactShadowNode = [SCNNode nodeWithGeometry:shadowPlane];
    _contactShadowNode.eulerAngles = SCNVector3Make((float)(-M_PI * 0.5), 0, 0);
    _contactShadowNode.position = SCNVector3Make(0, 0.0008f, 0);
    _contactShadowNode.renderingOrder = 8;
    _contactShadowNode.castsShadow = NO;
    [_scene.rootNode addChildNode:_contactShadowNode];

    _innerCoasterShadowNode = [SCNNode nodeWithGeometry:shadowPlane];
    _innerCoasterShadowNode.eulerAngles = SCNVector3Make((float)(-M_PI * 0.5), 0, 0);
    _innerCoasterShadowNode.position = SCNVector3Make(0, 0.0031f, 0);
    _innerCoasterShadowNode.renderingOrder = 10;
    _innerCoasterShadowNode.castsShadow = NO;
    [_scene.rootNode addChildNode:_innerCoasterShadowNode];
    [self updateContactShadowSize];

    // Three-point editorial conservatory lighting (scoped to solid objects via kEBLightMaskSolid so
    // zero-area directional lights never produce harsh pinpoint laser glints on curved glass;
    // glass receives silky continuous window reflections purely from the studio HDRI environment).
    // 1) Warm sunlit key from left-rear conservatory window
    _sunLightNode = [SCNNode node];
    _sunLightNode.light = [SCNLight light];
    _sunLightNode.light.type = SCNLightTypeDirectional;
    _sunLightNode.light.categoryBitMask = kEBLightMaskSolid;
    _sunLightNode.light.castsShadow = YES;
    _sunLightNode.light.shadowSampleCount = 4;
    _sunLightNode.light.shadowRadius = 2.6;
    _sunLightNode.light.shadowMapSize = CGSizeMake(512, 512);
    _sunLightNode.light.orthographicScale = 0.24;
    _sunLightNode.light.shadowBias = 1.5;
    _sunLightNode.light.shadowColor = [UIColor colorWithRed:0.18 green:0.16 blue:0.14 alpha:0.24];
    _sunLightNode.light.color = [UIColor colorWithRed:1.00 green:0.95 blue:0.86 alpha:1.0];
    _sunLightNode.light.intensity = 960.0;
    _sunLightNode.position = SCNVector3Make(-0.46f, 0.45f, 0.22f);
    [_sunLightNode lookAt:SCNVector3Make(0, _bottleHeightM * 0.45f, 0)];
    [_scene.rootNode addChildNode:_sunLightNode];

    // 2) Cool ambient sky bounce fill from opposite front-right (creates sculptural warm/cool contrast)
    _fillLightNode = [SCNNode node];
    _fillLightNode.light = [SCNLight light];
    _fillLightNode.light.type = SCNLightTypeDirectional;
    _fillLightNode.light.categoryBitMask = kEBLightMaskSolid;
    _fillLightNode.light.color = [UIColor colorWithRed:0.82 green:0.90 blue:1.00 alpha:1.0];
    _fillLightNode.light.intensity = 230.0;
    _fillLightNode.position = SCNVector3Make(0.52f, 0.28f, 0.36f);
    [_fillLightNode lookAt:SCNVector3Make(0, _bottleHeightM * 0.45f, 0)];
    [_scene.rootNode addChildNode:_fillLightNode];

    // 3) Crisp rear-edge silhouette rim light carving clean highlights along plants & hardscape
    _rimLightNode = [SCNNode node];
    _rimLightNode.light = [SCNLight light];
    _rimLightNode.light.type = SCNLightTypeDirectional;
    _rimLightNode.light.categoryBitMask = kEBLightMaskSolid;
    _rimLightNode.light.color = [UIColor colorWithRed:1.00 green:0.98 blue:0.93 alpha:1.0];
    _rimLightNode.light.intensity = 340.0;
    _rimLightNode.position = SCNVector3Make(-0.24f, 0.36f, -0.52f);
    [_rimLightNode lookAt:SCNVector3Make(0, _bottleHeightM * 0.50f, 0)];
    [_scene.rootNode addChildNode:_rimLightNode];

    _ambientLightNode = [SCNNode node];
    _ambientLightNode.light = [SCNLight light];
    _ambientLightNode.light.type = SCNLightTypeAmbient;
    _ambientLightNode.light.categoryBitMask = (kEBLightMaskSolid | kEBLightMaskGlass);
    _ambientLightNode.light.color = [UIColor colorWithRed:0.98 green:0.98 blue:0.99 alpha:1.0];
    _ambientLightNode.light.intensity = 310.0;
    [_scene.rootNode addChildNode:_ambientLightNode];
}

- (void)rebuildGrowLampGeometryForBottleHeight:(float)bottleH bottleRadius:(float)bottleR {
    if (!_growLampNode) { return; }

    for (SCNNode *child in [_growLampNode.childNodes copy]) {
        [child removeFromParentNode];
    }

    // Calibrated so the lamp stands clear behind-right of the jar inside the portrait viewport
    float baseX = 0.044f + bottleR * 0.38f;
    float baseZ = -(0.142f + bottleR * 0.48f);
    _growLampNode.position = SCNVector3Make(baseX, 0.0f, baseZ);

    float headY = fmaxf(0.220f, bottleH + 0.054f);
    float worldHeadX = baseX * 0.42f;
    float worldHeadZ = -0.028f;
    _growLampHeadWorldPos = SCNVector3Make(worldHeadX, headY, worldHeadZ);

    float lx = worldHeadX - baseX;
    float lz = worldHeadZ - baseZ;

    SCNMaterial *charcoalMat = [SCNMaterial material];
    charcoalMat.lightingModelName = SCNLightingModelPhysicallyBased;
    charcoalMat.diffuse.contents = [UIColor colorWithRed:0.17 green:0.18 blue:0.19 alpha:1.0];
    charcoalMat.metalness.contents = @(0.62);
    charcoalMat.roughness.contents = @(0.42);

    SCNMaterial *brassMat = [SCNMaterial material];
    brassMat.lightingModelName = SCNLightingModelPhysicallyBased;
    brassMat.diffuse.contents = [UIColor colorWithRed:0.78 green:0.64 blue:0.35 alpha:1.0];
    brassMat.metalness.contents = @(0.88);
    brassMat.roughness.contents = @(0.24);

    // Subtle multiply-blended grounded AO shadow under lamp base
    SCNPlane *lampAo = [SCNPlane planeWithWidth:0.096 height:0.096];
    SCNMaterial *lampAoMat = [SCNMaterial material];
    lampAoMat.diffuse.contents = [EBProceduralTextures contactShadowTexture];
    lampAoMat.blendMode = SCNBlendModeMultiply;
    lampAoMat.writesToDepthBuffer = NO;
    lampAoMat.lightingModelName = SCNLightingModelConstant;
    lampAo.materials = @[lampAoMat];
    SCNNode *aoNode = [SCNNode nodeWithGeometry:lampAo];
    aoNode.eulerAngles = SCNVector3Make((float)(-M_PI * 0.5), 0, 0);
    aoNode.position = SCNVector3Make(0, 0.0012f, 0);
    aoNode.renderingOrder = 4;
    aoNode.castsShadow = NO;
    [_growLampNode addChildNode:aoNode];

    // Weighted dark-anodized circular base + brass stem collar
    SCNCylinder *lampBase = [SCNCylinder cylinderWithRadius:0.030 height:0.009];
    lampBase.radialSegmentCount = 28;
    lampBase.materials = @[charcoalMat];
    SCNNode *baseNode = [SCNNode nodeWithGeometry:lampBase];
    baseNode.position = SCNVector3Make(0, 0.0045f, 0);
    baseNode.castsShadow = NO;
    [_growLampNode addChildNode:baseNode];

    SCNCylinder *collar = [SCNCylinder cylinderWithRadius:0.009 height:0.008];
    collar.radialSegmentCount = 20;
    collar.materials = @[brassMat];
    SCNNode *collarNode = [SCNNode nodeWithGeometry:collar];
    collarNode.position = SCNVector3Make(0, 0.012f, 0);
    collarNode.castsShadow = NO;
    [_growLampNode addChildNode:collarNode];

    // Lower brushed brass rigid upright stem
    float stemTopY = headY * 0.62f;
    SCNCylinder *uprightStem = [SCNCylinder cylinderWithRadius:0.0036 height:stemTopY - 0.014f];
    uprightStem.radialSegmentCount = 14;
    uprightStem.materials = @[brassMat];
    SCNNode *stemNode = [SCNNode nodeWithGeometry:uprightStem];
    stemNode.position = SCNVector3Make(0, 0.014f + (stemTopY - 0.014f) * 0.5f, 0);
    stemNode.castsShadow = NO;
    [_growLampNode addChildNode:stemNode];

    // Upper graceful curved gooseneck arching over the jar
    std::vector<SCNVector3> neckPts = {
        SCNVector3Make(0.0f, stemTopY - 0.004f, 0.0f),
        SCNVector3Make(lx * 0.10f, headY + 0.012f, lz * 0.25f),
        SCNVector3Make(lx * 0.45f, headY + 0.036f, lz * 0.60f),
        SCNVector3Make(lx * 0.85f, headY + 0.026f, lz * 0.88f),
        SCNVector3Make(lx, headY + 0.012f, lz),
    };
    SCNNode *gooseneck = [self buildSmoothRoundedTubeFromPoints:neckPts filletRadius:0.038f tubeRadius:0.0033f material:charcoalMat];
    gooseneck.castsShadow = NO;
    [_growLampNode addChildNode:gooseneck];

    // Aiming pivot (-Z points directly into bottle center)
    SCNNode *headPivot = [SCNNode node];
    headPivot.position = SCNVector3Make(lx, headY, lz);
    [_growLampNode addChildNode:headPivot];
    [headPivot lookAt:SCNVector3Make(0.0f, bottleH * 0.46f, 0.0f)];

    // Brass swivel cap at rear of hood
    SCNCylinder *swivel = [SCNCylinder cylinderWithRadius:0.0085 height:0.008];
    swivel.radialSegmentCount = 20;
    swivel.materials = @[brassMat];
    SCNNode *swivelNode = [SCNNode nodeWithGeometry:swivel];
    swivelNode.eulerAngles = SCNVector3Make((float)(M_PI * 0.5), 0, 0);
    swivelNode.position = SCNVector3Make(0, 0, 0.018f);
    swivelNode.castsShadow = NO;
    [headPivot addChildNode:swivelNode];

    // Conical dark matte anodized outer shade (wide mouth facing -Z toward jar)
    SCNCone *shade = [SCNCone coneWithTopRadius:0.010 bottomRadius:0.030 height:0.030];
    shade.radialSegmentCount = 28;
    shade.materials = @[charcoalMat];
    SCNNode *shadeNode = [SCNNode nodeWithGeometry:shade];
    shadeNode.eulerAngles = SCNVector3Make((float)(M_PI * 0.5), 0, 0);
    shadeNode.position = SCNVector3Make(0, 0, 0.002f);
    shadeNode.castsShadow = NO;
    [headPivot addChildNode:shadeNode];

    // Recessed warm botanical diffuser disc inside hood (back-face culled so never blocks camera from behind)
    _growLampBulbMat = [SCNMaterial material];
    _growLampBulbMat.lightingModelName = SCNLightingModelConstant;
    _growLampBulbMat.diffuse.contents = [UIColor colorWithRed:1.0 green:0.95 blue:0.86 alpha:1.0];
    _growLampBulbMat.emission.contents = [UIColor colorWithRed:1.0 green:0.93 blue:0.80 alpha:1.0];
    _growLampBulbMat.emission.intensity = 0.78;
    _growLampBulbMat.cullMode = SCNCullModeBack;

    SCNCylinder *bulbDisc = [SCNCylinder cylinderWithRadius:0.022 height:0.003];
    bulbDisc.radialSegmentCount = 24;
    bulbDisc.materials = @[_growLampBulbMat];
    SCNNode *bulbNode = [SCNNode nodeWithGeometry:bulbDisc];
    bulbNode.eulerAngles = SCNVector3Make((float)(M_PI * 0.5), 0, 0);
    bulbNode.position = SCNVector3Make(0, 0, -0.006f);
    bulbNode.castsShadow = NO;
    [headPivot addChildNode:bulbNode];

    // Warm 3800K soft spotlight aligned natively along headPivot's -Z axis (non-clipping physical candela scale)
    _growLampLightNode = [SCNNode node];
    _growLampLightNode.light = [SCNLight light];
    _growLampLightNode.light.type = SCNLightTypeSpot;
    _growLampLightNode.light.categoryBitMask = kEBLightMaskSolid;
    _growLampLightNode.light.spotInnerAngle = 10.0;
    _growLampLightNode.light.spotOuterAngle = 58.0;
    _growLampLightNode.light.attenuationStartDistance = 0.0;
    _growLampLightNode.light.attenuationEndDistance = 0.65;
    _growLampLightNode.light.attenuationFalloffExponent = 1.0;
    _growLampLightNode.light.color = [UIColor colorWithRed:1.0 green:0.92 blue:0.78 alpha:1.0];
    _growLampLightNode.light.intensity = 0.14;
    _growLampLightNode.light.castsShadow = NO;
    _growLampLightNode.position = SCNVector3Make(0, 0, -0.012f);
    [headPivot addChildNode:_growLampLightNode];

    BOOL showLamp = (_environmentStyle == EBSceneEnvironmentDesk && _currentLightPos == EBLightGrowLamp);
    _growLampNode.hidden = !showLamp;
}

- (void)updateContactShadowSize {
    float r0 = [self innerRadiusAtY:0.0f];
    float rLow = [self innerRadiusAtY:_bottleHeightM * 0.08f];
    float rFoot = MAX(MAX(r0, rLow), _bottleInnerRadiusM * 0.88f);
    if (_bottleShape == 5) {
        // Circumradius of hexagonal glass prism + brass bezel frame
        rFoot *= (1.0f / cosf((float)(M_PI / 6.0))) * 1.04f;
    } else if (_bottleShape == 4) {
        rFoot *= 1.05f;
    }
    float coasterDiam = rFoot * 2.34f;
    _coasterNode.scale = SCNVector3Make(coasterDiam, 1.0f, coasterDiam);
    float outerShadow = coasterDiam * 1.46f;
    _contactShadowNode.scale = SCNVector3Make(outerShadow, outerShadow, 1.0f);
    float innerShadow = rFoot * 2.40f;
    _innerCoasterShadowNode.scale = SCNVector3Make(innerShadow, innerShadow, 1.0f);
}

- (void)setEnvironmentStyle:(EBSceneEnvironmentStyle)style {
    [SCNTransaction begin];
    [SCNTransaction setDisableActions:YES];
    _environmentStyle = style;
    BOOL isDesk = (style == EBSceneEnvironmentDesk);
    BOOL isCutout = (style == EBSceneEnvironmentPortraitCutout);

    _deskNode.hidden = isCutout;
    _coasterNode.hidden = isCutout;
    _innerCoasterShadowNode.hidden = isCutout;
    _roomNode.hidden = isCutout;
    _windowOutsideNode.hidden = isCutout;
    _tablePropsNode.hidden = !isDesk;
    _foregroundLeafNode.hidden = !isDesk;
    _wallShelfNode.hidden = !isDesk;
    _wallSunWashNode.hidden = !isDesk;
    _contactShadowNode.hidden = NO;
    _sunPatchNode.hidden = (style == EBSceneEnvironmentShelf || isCutout);
    _growLampNode.hidden = (!isDesk || _currentLightPos != EBLightGrowLamp);
    _bottleRootNode.position = SCNVector3Make(0, isCutout ? 0.0f : 0.0028f, 0);

    if (isCutout) {
        _scene.background.contents = [EBProceduralTextures shelfPortraitBackdropTexture];
        _sunLightNode.light.castsShadow = NO;
        _sunLightNode.light.color = [UIColor colorWithRed:1.0 green:0.98 blue:0.95 alpha:1.0];
        _sunLightNode.light.intensity = 820.0;
        _fillLightNode.light.intensity = 220.0;
        _rimLightNode.light.intensity = 300.0;
        _ambientLightNode.light.intensity = 360.0;
    } else {
        _scene.background.contents = _studioBgColor;
        _sunLightNode.light.castsShadow = YES;
        _fillLightNode.light.intensity = 230.0;
        _rimLightNode.light.intensity = 340.0;
    }
    [SCNTransaction commit];
}

- (void)setLightingForZonePosition:(EBLightPosition)lightPos intensityUmol:(double)umol {
    [SCNTransaction begin];
    [SCNTransaction setDisableActions:YES];
    _currentLightPos = lightPos;
    _currentLightUmol = umol;
    BOOL isCutout = (_environmentStyle == EBSceneEnvironmentPortraitCutout);
    BOOL showLamp = (_environmentStyle == EBSceneEnvironmentDesk && lightPos == EBLightGrowLamp);
    _growLampNode.hidden = !showLamp;

    if (!isCutout) {
        _windowSkyMat.diffuse.contents = [EBProceduralTextures windowSkyLayerTextureForLightPos:lightPos];
        _skylightCapMat.diffuse.contents = [EBProceduralTextures skylightCanopySkyTextureForLightPos:lightPos];
        _scene.lightingEnvironment.contents = [EBProceduralTextures woodlandEnvironmentTextureForLightPos:lightPos];
        if (_windowMidMat) { _windowMidMat.diffuse.contents = [EBProceduralTextures windowMidFoliageLayerTextureForLightPos:lightPos]; }
        if (_windowNearMat) { _windowNearMat.diffuse.contents = [EBProceduralTextures windowNearSilhouetteLayerTextureForLightPos:lightPos]; }
        switch (lightPos) {
            case EBLightWindowDirect:
                _sunLightNode.light.color = [UIColor colorWithRed:1.00 green:0.93 blue:0.80 alpha:1.0];
                _sunLightNode.light.intensity = 1040.0;
                _fillLightNode.light.color = [UIColor colorWithRed:0.84 green:0.91 blue:0.96 alpha:1.0];
                _fillLightNode.light.intensity = 250.0;
                _rimLightNode.light.color = [UIColor colorWithRed:1.00 green:0.96 blue:0.86 alpha:1.0];
                _rimLightNode.light.intensity = 340.0;
                _ambientLightNode.light.color = [UIColor colorWithRed:0.98 green:0.96 blue:0.91 alpha:1.0];
                _ambientLightNode.light.intensity = 340.0;
                _scene.lightingEnvironment.intensity = 1.18;
                _sunPatchNode.opacity = 0.72;
                _wallSunWashNode.opacity = 0.0;
                _wallMat.multiply.contents = [UIColor colorWithRed:1.00 green:0.98 blue:0.94 alpha:1.0];
                _exteriorMistMat.diffuse.contents = [UIColor colorWithRed:0.94 green:0.92 blue:0.82 alpha:0.10];
                break;
            case EBLightGrowLamp:
                _sunLightNode.light.color = [UIColor colorWithRed:0.84 green:0.90 blue:0.99 alpha:1.0];
                _sunLightNode.light.intensity = 680.0;
                _fillLightNode.light.color = [UIColor colorWithRed:0.68 green:0.78 blue:0.96 alpha:1.0];
                _fillLightNode.light.intensity = 210.0;
                _rimLightNode.light.color = [UIColor colorWithRed:0.86 green:0.91 blue:1.00 alpha:1.0];
                _rimLightNode.light.intensity = 260.0;
                _ambientLightNode.light.color = [UIColor colorWithRed:0.86 green:0.90 blue:0.98 alpha:1.0];
                _ambientLightNode.light.intensity = 290.0;
                _scene.lightingEnvironment.intensity = 0.92;
                _sunPatchNode.opacity = 0.08;
                _wallSunWashNode.opacity = 0.0;
                _growLampLightNode.light.intensity = 0.16;
                _growLampBulbMat.emission.intensity = 0.82;
                _wallMat.multiply.contents = [UIColor colorWithRed:0.86 green:0.89 blue:0.96 alpha:1.0];
                _exteriorMistMat.diffuse.contents = [UIColor colorWithRed:0.35 green:0.46 blue:0.62 alpha:0.12];
                break;
            case EBLightShaded:
                _sunLightNode.light.color = [UIColor colorWithRed:0.89 green:0.94 blue:0.98 alpha:1.0];
                _sunLightNode.light.intensity = 640.0;
                _fillLightNode.light.color = [UIColor colorWithRed:0.84 green:0.91 blue:0.96 alpha:1.0];
                _fillLightNode.light.intensity = 260.0;
                _rimLightNode.light.color = [UIColor colorWithRed:0.90 green:0.95 blue:0.98 alpha:1.0];
                _rimLightNode.light.intensity = 250.0;
                _ambientLightNode.light.color = [UIColor colorWithRed:0.92 green:0.95 blue:0.96 alpha:1.0];
                _ambientLightNode.light.intensity = 330.0;
                _scene.lightingEnvironment.intensity = 0.96;
                _sunPatchNode.opacity = 0.06;
                _wallSunWashNode.opacity = 0.0;
                _wallMat.multiply.contents = [UIColor colorWithRed:0.92 green:0.94 blue:0.95 alpha:1.0];
                _exteriorMistMat.diffuse.contents = [UIColor colorWithRed:0.78 green:0.85 blue:0.86 alpha:0.14];
                break;
            default:
                _sunLightNode.light.color = [UIColor colorWithRed:0.99 green:0.97 blue:0.92 alpha:1.0];
                _sunLightNode.light.intensity = MAX(780.0, MIN(960.0, umol * 7.2));
                _fillLightNode.light.color = [UIColor colorWithRed:0.85 green:0.91 blue:0.94 alpha:1.0];
                _fillLightNode.light.intensity = 250.0;
                _rimLightNode.light.color = [UIColor colorWithRed:0.98 green:0.98 blue:0.94 alpha:1.0];
                _rimLightNode.light.intensity = 310.0;
                _ambientLightNode.light.color = [UIColor colorWithRed:0.96 green:0.97 blue:0.93 alpha:1.0];
                _ambientLightNode.light.intensity = 330.0;
                _scene.lightingEnvironment.intensity = 1.06;
                _sunPatchNode.opacity = 0.36;
                _wallSunWashNode.opacity = 0.0;
                _wallMat.multiply.contents = [UIColor colorWithRed:0.98 green:0.97 blue:0.95 alpha:1.0];
                _exteriorMistMat.diffuse.contents = [UIColor colorWithRed:0.86 green:0.90 blue:0.87 alpha:0.09];
                break;
        }
    }
    [SCNTransaction commit];
}

- (void)updateForCameraWorldPosition:(SCNVector3)camPos {
    if (_environmentStyle != EBSceneEnvironmentDesk || _currentLightPos != EBLightGrowLamp || _growLampNode.hidden) {
        _growLampNode.opacity = 1.0f;
        return;
    }
    float dx = camPos.x - _growLampHeadWorldPos.x;
    float dy = camPos.y - _growLampHeadWorldPos.y;
    float dz = camPos.z - _growLampHeadWorldPos.z;
    float dist = sqrtf(dx * dx + dy * dy + dz * dz);
    if (dist < 0.28f) {
        float t = fmaxf(0.0f, fminf(1.0f, (dist - 0.14f) / 0.14f));
        _growLampNode.opacity = 0.10f + 0.90f * t;
    } else {
        _growLampNode.opacity = 1.0f;
    }
}

- (SCNGeometry *)buildLatheFromRadii:(const std::vector<SCNVector3> &)profile radialSegs:(int)radialSegs invertWinding:(BOOL)invert {
    int ringCount = (int)profile.size();
    std::vector<float> profNR(ringCount, 1.0f), profNY(ringCount, 0.0f);
    for (int i = 0; i < ringCount; ++i) {
        int prev = (i > 0) ? (i - 1) : i;
        int next = (i + 1 < ringCount) ? (i + 1) : i;
        float dr = profile[next].x - profile[prev].x;
        float dy = profile[next].y - profile[prev].y;
        float len = sqrtf(dr * dr + dy * dy);
        if (len > 1e-6f) {
            float sign = invert ? -1.0f : 1.0f;
            profNR[i] = sign * (dy / len);
            profNY[i] = sign * (-dr / len);
        }
    }
    // 2-pass profile normal smoothing to eliminate facet kinks across high-curvature bottle shoulders
    for (int pass = 0; pass < 2 && ringCount >= 3; ++pass) {
        std::vector<float> smR = profNR, smY = profNY;
        for (int i = 1; i + 1 < ringCount; ++i) {
            float nr = 0.25f * profNR[i - 1] + 0.50f * profNR[i] + 0.25f * profNR[i + 1];
            float ny = 0.25f * profNY[i - 1] + 0.50f * profNY[i] + 0.25f * profNY[i + 1];
            float nl = sqrtf(nr * nr + ny * ny);
            if (nl > 1e-6f) {
                smR[i] = nr / nl;
                smY[i] = ny / nl;
            }
        }
        profNR.swap(smR);
        profNY.swap(smY);
    }

    std::vector<SCNVector3> verts, norms;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> indices;

    for (int i = 0; i < ringCount; ++i) {
        for (int s = 0; s <= radialSegs; ++s) {
            float ang = (float)(2.0 * M_PI * s / radialSegs);
            float ca = cosf(ang), sa = sinf(ang);
            verts.push_back(SCNVector3Make(profile[i].x * ca, profile[i].y, profile[i].x * sa));
            norms.push_back(SCNVector3Make(profNR[i] * ca, profNY[i], profNR[i] * sa));
            uvs.push_back(CGPointMake((CGFloat)s / radialSegs, profile[i].z));
        }
    }

    int stride = radialSegs + 1;
    for (int i = 0; i < ringCount - 1; ++i) {
        for (int s = 0; s < radialSegs; ++s) {
            int32_t a = i * stride + s, b = a + 1;
            int32_t c = (i + 1) * stride + s, d = c + 1;
            if (invert) {
                indices.push_back(a); indices.push_back(d); indices.push_back(c);
                indices.push_back(a); indices.push_back(b); indices.push_back(d);
            } else {
                indices.push_back(a); indices.push_back(c); indices.push_back(d);
                indices.push_back(a); indices.push_back(d); indices.push_back(b);
            }
        }
    }

    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithVertices:verts.data() count:verts.size()];
    SCNGeometrySource *nSrc = [SCNGeometrySource geometrySourceWithNormals:norms.data() count:norms.size()];
    SCNGeometrySource *tSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:uvs.data() count:uvs.size()];
    SCNGeometryElement *elem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:indices.data()
                                                                                         length:indices.size() * sizeof(int32_t)]
                                                             primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                            primitiveCount:indices.size() / 3
                                                             bytesPerIndex:sizeof(int32_t)];
    return [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc] elements:@[elem]];
}

- (SCNGeometry *)buildHexPrismFromRadii:(const std::vector<SCNVector3> &)profile invertWinding:(BOOL)invert {
    const int ringCount = (int)profile.size();
    const int sides = 6;
    std::vector<float> profNR(ringCount, 1.0f), profNY(ringCount, 0.0f);
    for (int i = 0; i < ringCount; ++i) {
        int prev = (i > 0) ? (i - 1) : i;
        int next = (i + 1 < ringCount) ? (i + 1) : i;
        float dr = profile[next].x - profile[prev].x;
        float dy = profile[next].y - profile[prev].y;
        float len = sqrtf(dr * dr + dy * dy);
        if (len > 1e-6f) {
            float sign = invert ? -1.0f : 1.0f;
            profNR[i] = sign * (dy / len);
            profNY[i] = sign * (-dr / len);
        }
    }

    std::vector<SCNVector3> verts, norms;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> indices;
    const float circumFactor = 1.0f / cosf((float)(M_PI / sides));

    for (int s = 0; s < sides; ++s) {
        float a0 = (float)(2.0 * M_PI * s / sides);
        float a1 = (float)(2.0 * M_PI * (s + 1) / sides);
        float am = 0.5f * (a0 + a1);
        float c0 = cosf(a0), s0 = sinf(a0);
        float c1 = cosf(a1), s1 = sinf(a1);
        float cm = cosf(am), sm = sinf(am);

        int32_t faceBase = (int32_t)verts.size();
        for (int i = 0; i < ringCount; ++i) {
            float rCirc = profile[i].x * circumFactor;
            verts.push_back(SCNVector3Make(rCirc * c0, profile[i].y, rCirc * s0));
            norms.push_back(SCNVector3Make(profNR[i] * cm, profNY[i], profNR[i] * sm));
            uvs.push_back(CGPointMake((CGFloat)s / sides, profile[i].z));

            verts.push_back(SCNVector3Make(rCirc * c1, profile[i].y, rCirc * s1));
            norms.push_back(SCNVector3Make(profNR[i] * cm, profNY[i], profNR[i] * sm));
            uvs.push_back(CGPointMake((CGFloat)(s + 1) / sides, profile[i].z));
        }
        for (int i = 0; i < ringCount - 1; ++i) {
            int32_t a = faceBase + i * 2;
            int32_t b = a + 1;
            int32_t c = a + 2;
            int32_t d = a + 3;
            if (invert) {
                indices.push_back(a); indices.push_back(d); indices.push_back(c);
                indices.push_back(a); indices.push_back(b); indices.push_back(d);
            } else {
                indices.push_back(a); indices.push_back(c); indices.push_back(d);
                indices.push_back(a); indices.push_back(d); indices.push_back(b);
            }
        }
    }

    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithVertices:verts.data() count:verts.size()];
    SCNGeometrySource *nSrc = [SCNGeometrySource geometrySourceWithNormals:norms.data() count:norms.size()];
    SCNGeometrySource *tSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:uvs.data() count:uvs.size()];
    SCNGeometryElement *elem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:indices.data()
                                                                                         length:indices.size() * sizeof(int32_t)]
                                                             primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                            primitiveCount:indices.size() / 3
                                                             bytesPerIndex:sizeof(int32_t)];
    return [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc] elements:@[elem]];
}

- (SCNGeometry *)buildOuterGlassGeometryWithWallM:(float)wallM shape:(NSInteger)shape {
    const int profileSteps = 44;
    const int startIdx = 2;
    std::vector<SCNVector3> ringPts;
    float rFloor = [EBBottleSceneBuilder innerRadiusForNormalizedY:0.0f shape:shape baseRadius:_bottleInnerRadiusM] * 0.74f;
    float startT = (float)startIdx / profileSteps;
    float endT = fmaxf(0.85f, 1.0f - (wallM * 0.25f) / fmaxf(0.05f, _bottleHeightM));
    float rSide = [EBBottleSceneBuilder innerRadiusForNormalizedY:startT shape:shape baseRadius:_bottleInnerRadiusM] + wallM;
    float ySide = startT * _bottleHeightM;

    ringPts.push_back(SCNVector3Make(0.0005f, 0.0f, 0.0f));
    const int filletSteps = 6;
    for (int f = 0; f <= filletSteps; ++f) {
        float u = (float)f / filletSteps;
        float ang = u * (float)(M_PI * 0.5);
        float rf = rFloor + (rSide - rFloor) * sinf(ang);
        float yf = ySide * (1.0f - cosf(ang));
        ringPts.push_back(SCNVector3Make(rf, yf, startT * u));
    }
    for (int i = startIdx + 1; i <= profileSteps; ++i) {
        float frac = (float)(i - startIdx) / (profileSteps - startIdx);
        float t = startT + (endT - startT) * frac;
        float r = [EBBottleSceneBuilder innerRadiusForNormalizedY:t shape:shape baseRadius:_bottleInnerRadiusM];
        ringPts.push_back(SCNVector3Make(r + wallM, t * _bottleHeightM, t));
    }
    if (shape == 5) {
        return [self buildHexPrismFromRadii:ringPts invertWinding:NO];
    }
    return [self buildLatheFromRadii:ringPts radialSegs:56 invertWinding:NO];
}

- (SCNGeometry *)buildInnerGlassGeometryWithShape:(NSInteger)shape {
    const int profileSteps = 44;
    const int startIdx = 3;
    std::vector<SCNVector3> ringPts;
    float wallM = 0.003f;
    float rFloor = [EBBottleSceneBuilder innerRadiusForNormalizedY:0.05f shape:shape baseRadius:_bottleInnerRadiusM] * 0.74f;
    float innerFloorY = 0.0082f;
    float startT = (float)startIdx / profileSteps;
    float endT = fmaxf(0.85f, 1.0f - (wallM * 0.25f) / fmaxf(0.05f, _bottleHeightM));
    float rSide = [EBBottleSceneBuilder innerRadiusForNormalizedY:startT shape:shape baseRadius:_bottleInnerRadiusM];
    float ySide = fmaxf(innerFloorY + 0.002f, startT * _bottleHeightM);

    ringPts.push_back(SCNVector3Make(0.0005f, innerFloorY, 0.0f));
    const int filletSteps = 6;
    for (int f = 0; f <= filletSteps; ++f) {
        float u = (float)f / filletSteps;
        float ang = u * (float)(M_PI * 0.5);
        float rf = rFloor + (rSide - rFloor) * sinf(ang);
        float yf = innerFloorY + (ySide - innerFloorY) * (1.0f - cosf(ang));
        ringPts.push_back(SCNVector3Make(rf, yf, startT * u));
    }
    for (int i = startIdx + 1; i <= profileSteps; ++i) {
        float frac = (float)(i - startIdx) / (profileSteps - startIdx);
        float t = startT + (endT - startT) * frac;
        float r = [EBBottleSceneBuilder innerRadiusForNormalizedY:t shape:shape baseRadius:_bottleInnerRadiusM];
        ringPts.push_back(SCNVector3Make(r, t * _bottleHeightM, t));
    }
    if (shape == 5) {
        return [self buildHexPrismFromRadii:ringPts invertWinding:YES];
    }
    return [self buildLatheFromRadii:ringPts radialSegs:56 invertWinding:YES];
}

/// Smooth rounded stainless tube mesh using quadratic Bézier corner fillets + parallel-transport frames
- (SCNNode *)buildSmoothRoundedTubeFromPoints:(const std::vector<SCNVector3> &)ctrlPts
                                 filletRadius:(float)filletR
                                   tubeRadius:(float)tubeR
                                     material:(SCNMaterial *)mat {
    if (ctrlPts.size() < 2) { return [SCNNode node]; }

    // Subdivide sharp corners into rounded fillets
    std::vector<SCNVector3> path;
    path.push_back(ctrlPts[0]);
    for (size_t i = 1; i + 1 < ctrlPts.size(); ++i) {
        SCNVector3 pPrev = ctrlPts[i - 1], pCurr = ctrlPts[i], pNext = ctrlPts[i + 1];
        SCNVector3 vIn = EBVSub(pCurr, pPrev);
        SCNVector3 vOut = EBVSub(pNext, pCurr);
        float lenIn = EBVLen(vIn), lenOut = EBVLen(vOut);
        if (lenIn < 1e-5f || lenOut < 1e-5f) {
            path.push_back(pCurr);
            continue;
        }
        float d1 = fminf(filletR, lenIn * 0.42f);
        float d2 = fminf(filletR, lenOut * 0.42f);
        SCNVector3 q0 = EBVSub(pCurr, EBVMul(EBVNorm(vIn), d1));
        SCNVector3 q2 = EBVAdd(pCurr, EBVMul(EBVNorm(vOut), d2));
        const int arcSteps = 6;
        for (int s = 0; s <= arcSteps; ++s) {
            float u = (float)s / arcSteps;
            float omt = 1.0f - u;
            SCNVector3 pt = SCNVector3Make(
                omt * omt * q0.x + 2.0f * omt * u * pCurr.x + u * u * q2.x,
                omt * omt * q0.y + 2.0f * omt * u * pCurr.y + u * u * q2.y,
                omt * omt * q0.z + 2.0f * omt * u * pCurr.z + u * u * q2.z
            );
            if (path.empty() || EBVLen(EBVSub(pt, path.back())) > 1e-5f) {
                path.push_back(pt);
            }
        }
    }
    if (EBVLen(EBVSub(ctrlPts.back(), path.back())) > 1e-5f) {
        path.push_back(ctrlPts.back());
    }
    if (path.size() < 2) { return [SCNNode node]; }

    // Sweep 12-gon circular ring with twist-free parallel transport frames + proper UVs for textured materials
    const int segs = 12;
    std::vector<SCNVector3> verts, norms;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> indices;

    SCNVector3 t0 = EBVNorm(EBVSub(path[1], path[0]));
    SCNVector3 ref = (fabsf(t0.y) < 0.85f) ? SCNVector3Make(0, 1, 0) : SCNVector3Make(1, 0, 0);
    SCNVector3 nAxis = EBVNorm(EBVCross(t0, ref));
    SCNVector3 bAxis = EBVNorm(EBVCross(t0, nAxis));

    for (size_t i = 0; i < path.size(); ++i) {
        SCNVector3 tang;
        if (i == 0) { tang = EBVNorm(EBVSub(path[1], path[0])); }
        else if (i + 1 == path.size()) { tang = EBVNorm(EBVSub(path[i], path[i - 1])); }
        else { tang = EBVNorm(EBVAdd(EBVNorm(EBVSub(path[i], path[i - 1])), EBVNorm(EBVSub(path[i + 1], path[i])))); }

        // Orthogonalize nAxis to new tangent (parallel transport)
        float proj = EBVDot(nAxis, tang);
        nAxis = EBVNorm(EBVSub(nAxis, EBVMul(tang, proj)));
        bAxis = EBVNorm(EBVCross(tang, nAxis));

        float vCoord = (path.size() > 1) ? ((float)i / (float)(path.size() - 1)) : 0.0f;
        for (int s = 0; s <= segs; ++s) {
            float uCoord = (float)s / (float)segs;
            float ang = (float)(2.0 * M_PI * uCoord);
            float ca = cosf(ang), sa = sinf(ang);
            SCNVector3 radial = EBVAdd(EBVMul(nAxis, ca), EBVMul(bAxis, sa));
            verts.push_back(EBVAdd(path[i], EBVMul(radial, tubeR)));
            norms.push_back(radial);
            uvs.push_back(CGPointMake(uCoord, vCoord));
        }
    }

    int stride = segs + 1;
    for (size_t i = 0; i + 1 < path.size(); ++i) {
        for (int s = 0; s < segs; ++s) {
            int32_t a = (int32_t)i * stride + s, b = a + 1;
            int32_t c = (int32_t)(i + 1) * stride + s, d = c + 1;
            indices.push_back(a); indices.push_back(c); indices.push_back(d);
            indices.push_back(a); indices.push_back(d); indices.push_back(b);
        }
    }

    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithVertices:verts.data() count:verts.size()];
    SCNGeometrySource *nSrc = [SCNGeometrySource geometrySourceWithNormals:norms.data() count:norms.size()];
    SCNGeometrySource *tSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:uvs.data() count:uvs.size()];
    SCNGeometryElement *elem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:indices.data()
                                                                                         length:indices.size() * sizeof(int32_t)]
                                                             primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                            primitiveCount:indices.size() / 3
                                                             bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *geom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc] elements:@[elem]];
    geom.materials = @[mat];
    SCNNode *node = [SCNNode nodeWithGeometry:geom];
    node.castsShadow = NO;
    return node;
}

- (SCNMaterial *)createClearCrystalGlassMaterial {
    SCNMaterial *mat = [SCNMaterial material];
    mat.lightingModelName = SCNLightingModelPhysicallyBased;
    mat.transparencyMode = SCNTransparencyModeAOne;
    mat.transparency = 0.99;
    mat.blendMode = SCNBlendModeAlpha;
    mat.diffuse.contents = [UIColor colorWithRed:0.99 green:0.995 blue:1.0 alpha:1.0];
    mat.metalness.contents = @(0.02);
    mat.roughness.contents = @(0.070);
    mat.fresnelExponent = 3.2;
    mat.writesToDepthBuffer = NO;
    mat.shaderModifiers = [EBShaderModifiers crystalGlassModifiers];
    return mat;
}

/// Hand-turned tapered cork stopper with softly chamfered top & bottom edges (no sharp cone rims)
- (SCNNode *)buildBeveledCorkTopRadius:(float)rTop
                          bottomRadius:(float)rBot
                                height:(float)h
                              material:(SCNMaterial *)mat {
    float bev = fminf(0.0022f, fminf(h * 0.14f, rBot * 0.16f));
    float halfH = h * 0.5f;
    std::vector<SCNVector3> prof;
    prof.push_back(SCNVector3Make(0.0005f, -halfH, 0.0f));
    prof.push_back(SCNVector3Make(fmaxf(0.001f, rBot - bev), -halfH, 0.08f));
    prof.push_back(SCNVector3Make(rBot, -halfH + bev, 0.16f));
    prof.push_back(SCNVector3Make(rTop, halfH - bev, 0.82f));
    // Smooth 4-step rounded upper crown bevel
    for (int i = 1; i <= 4; ++i) {
        float u = (float)i / 4.0f;
        float ang = u * (float)(M_PI * 0.5);
        float rx = (rTop - bev) + bev * cosf(ang);
        float ry = (halfH - bev) + bev * sinf(ang);
        prof.push_back(SCNVector3Make(rx, ry, 0.82f + 0.12f * u));
    }
    prof.push_back(SCNVector3Make(0.0005f, halfH, 1.0f));
    SCNGeometry *geom = [self buildLatheFromRadii:prof radialSegs:36 invertWinding:NO];
    geom.materials = @[mat];
    SCNNode *node = [SCNNode nodeWithGeometry:geom];
    node.castsShadow = NO;
    return node;
}

/// Vertex-aligned closed hexagonal bezel/cap matching buildHexPrismFromRadii (vertices at k * pi/3)
- (SCNNode *)buildHexCapWithApothem:(float)apothem height:(float)h material:(SCNMaterial *)mat {
    float bev = fminf(0.0018f, h * 0.22f);
    float halfH = h * 0.5f;
    std::vector<SCNVector3> prof = {
        SCNVector3Make(apothem - bev, -halfH, 0.0f),
        SCNVector3Make(apothem, -halfH + bev, 0.20f),
        SCNVector3Make(apothem, halfH - bev, 0.80f),
        SCNVector3Make(apothem - bev, halfH, 1.0f),
    };
    SCNGeometry *sideGeom = [self buildHexPrismFromRadii:prof invertWinding:NO];
    sideGeom.materials = @[mat];
    SCNNode *root = [SCNNode nodeWithGeometry:sideGeom];
    root.castsShadow = NO;

    // Flat hexagonal top & bottom cap lids matching vertex angles 2*pi*s/6
    const int sides = 6;
    float rCircTop = (apothem - bev) / cosf((float)(M_PI / sides));
    std::vector<SCNVector3> verts, norms;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> idx;
    // Top face (+Y)
    verts.push_back(SCNVector3Make(0, halfH, 0));
    norms.push_back(SCNVector3Make(0, 1, 0));
    uvs.push_back(CGPointMake(0.5, 0.5));
    for (int s = 0; s < sides; ++s) {
        float a = (float)(2.0 * M_PI * s / sides);
        verts.push_back(SCNVector3Make(rCircTop * cosf(a), halfH, rCircTop * sinf(a)));
        norms.push_back(SCNVector3Make(0, 1, 0));
        uvs.push_back(CGPointMake(0.5 + 0.45 * cosf(a), 0.5 + 0.45 * sinf(a)));
    }
    for (int s = 0; s < sides; ++s) {
        idx.push_back(0);
        idx.push_back(1 + (s + 1) % sides);
        idx.push_back(1 + s);
    }
    // Bottom face (-Y)
    int32_t bBase = (int32_t)verts.size();
    verts.push_back(SCNVector3Make(0, -halfH, 0));
    norms.push_back(SCNVector3Make(0, -1, 0));
    uvs.push_back(CGPointMake(0.5, 0.5));
    for (int s = 0; s < sides; ++s) {
        float a = (float)(2.0 * M_PI * s / sides);
        verts.push_back(SCNVector3Make(rCircTop * cosf(a), -halfH, rCircTop * sinf(a)));
        norms.push_back(SCNVector3Make(0, -1, 0));
        uvs.push_back(CGPointMake(0.5 + 0.45 * cosf(a), 0.5 + 0.45 * sinf(a)));
    }
    for (int s = 0; s < sides; ++s) {
        idx.push_back(bBase);
        idx.push_back(bBase + 1 + s);
        idx.push_back(bBase + 1 + (s + 1) % sides);
    }
    SCNGeometrySource *vs = [SCNGeometrySource geometrySourceWithVertices:verts.data() count:verts.size()];
    SCNGeometrySource *ns = [SCNGeometrySource geometrySourceWithNormals:norms.data() count:norms.size()];
    SCNGeometrySource *ts = [SCNGeometrySource geometrySourceWithTextureCoordinates:uvs.data() count:uvs.size()];
    SCNGeometryElement *el = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:idx.data() length:idx.size() * sizeof(int32_t)]
                                                           primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                          primitiveCount:idx.size() / 3
                                                           bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *capsGeom = [SCNGeometry geometryWithSources:@[vs, ns, ts] elements:@[el]];
    capsGeom.materials = @[mat];
    SCNNode *capsNode = [SCNNode nodeWithGeometry:capsGeom];
    capsNode.castsShadow = NO;
    [root addChildNode:capsNode];
    return root;
}

- (void)buildClosureForShape:(NSInteger)shape wallM:(float)wallM {
    float rRim = [self innerRadiusAtY:_bottleHeightM] + wallM;

    if (shape == 1) {
        // Authentic Bail-Wire Clear Glass Clamp Lid (超透薄壁玻璃密封盖 + 纤细拉丝不锈钢丝)
        float gasketY = _bottleHeightM + wallM * 0.45f;
        SCNTorus *gasket = [SCNTorus torusWithRingRadius:rRim - wallM * 0.42f pipeRadius:wallM * 0.34f];
        gasket.ringSegmentCount = 48;
        gasket.pipeSegmentCount = 12;
        SCNMaterial *gasketMat = [SCNMaterial material];
        gasketMat.lightingModelName = SCNLightingModelPhysicallyBased;
        gasketMat.diffuse.contents = [UIColor colorWithRed:0.93 green:0.92 blue:0.89 alpha:1.0];
        gasketMat.roughness.contents = @(0.52);
        gasketMat.transparency = 0.46;
        gasket.materials = @[gasketMat];
        SCNNode *gasketNode = [SCNNode nodeWithGeometry:gasket];
        gasketNode.position = SCNVector3Make(0, gasketY, 0);
        gasketNode.castsShadow = NO;
        [_bottleRootNode addChildNode:gasketNode];

        // Thin clear crystal glass domed lid (isolated on glass light mask so zero pinpoint glints!)
        float lidBaseY = gasketY + wallM * 0.34f;
        float lidH = 0.0105f;
        std::vector<SCNVector3> lidProf;
        for (int i = 0; i <= 14; ++i) {
            float u = (float)i / 14.0f;
            float r = (rRim + wallM * 0.38f) * cosf(u * (float)M_PI * 0.495f);
            float y = lidBaseY + lidH * sinf(u * (float)M_PI * 0.5f);
            lidProf.push_back(SCNVector3Make(fmaxf(0.0005f, r), y, u));
        }
        SCNGeometry *lidGeom = [self buildLatheFromRadii:lidProf radialSegs:48 invertWinding:NO];
        SCNMaterial *lidGlassMat = [self createClearCrystalGlassMaterial];
        lidGeom.materials = @[lidGlassMat];
        SCNNode *lidNode = [SCNNode nodeWithGeometry:lidGeom];
        lidNode.categoryBitMask = kEBLightMaskGlass;
        lidNode.renderingOrder = 22;
        lidNode.castsShadow = NO;
        [_bottleRootNode addChildNode:lidNode];

        // Delicate lid edge bevel glass ring
        SCNTorus *lidBevel = [SCNTorus torusWithRingRadius:rRim + wallM * 0.34f pipeRadius:wallM * 0.24f];
        lidBevel.ringSegmentCount = 48;
        lidBevel.pipeSegmentCount = 12;
        lidBevel.materials = @[lidGlassMat];
        SCNNode *bevelNode = [SCNNode nodeWithGeometry:lidBevel];
        bevelNode.position = SCNVector3Make(0, lidBaseY + 0.0004f, 0);
        bevelNode.categoryBitMask = kEBLightMaskGlass;
        bevelNode.renderingOrder = 23;
        bevelNode.castsShadow = NO;
        [_bottleRootNode addChildNode:bevelNode];

        // Refined slim brushed stainless steel wire clasp
        SCNMaterial *steelMat = [SCNMaterial material];
        steelMat.lightingModelName = SCNLightingModelPhysicallyBased;
        steelMat.diffuse.contents = [UIColor colorWithRed:0.78 green:0.80 blue:0.83 alpha:1.0];
        steelMat.metalness.contents = @(0.90);
        steelMat.roughness.contents = @(0.22);

        float wireR = 0.00078f;
        float collarY = _bottleHeightM - 0.0080f;
        SCNTorus *collar = [SCNTorus torusWithRingRadius:rRim + wireR * 1.1f pipeRadius:wireR];
        collar.ringSegmentCount = 48;
        collar.pipeSegmentCount = 10;
        collar.materials = @[steelMat];
        SCNNode *collarNode = [SCNNode nodeWithGeometry:collar];
        collarNode.position = SCNVector3Make(0, collarY, 0);
        collarNode.castsShadow = NO;
        [_bottleRootNode addChildNode:collarNode];

        // Side pivot hinge barrels (-X and +X)
        for (int side = -1; side <= 1; side += 2) {
            SCNCylinder *hinge = [SCNCylinder cylinderWithRadius:wireR * 1.42f height:0.0042];
            hinge.radialSegmentCount = 10;
            hinge.materials = @[steelMat];
            SCNNode *hn = [SCNNode nodeWithGeometry:hinge];
            hn.position = SCNVector3Make(side * (rRim + wireR * 1.35f), collarY, 0);
            hn.eulerAngles = SCNVector3Make((float)(M_PI * 0.5), 0, 0);
            hn.castsShadow = NO;
            [_bottleRootNode addChildNode:hn];
        }

        // Smooth continuous arched bail wire arching softly over glass lid
        float rSpan = rRim + wireR * 1.9f;
        std::vector<SCNVector3> bailPts;
        bailPts.push_back(SCNVector3Make(-rSpan, collarY, 0.0f));
        bailPts.push_back(SCNVector3Make(-rSpan * 1.02f, lidBaseY + 0.0025f, 0.0f));
        for (int i = 0; i <= 16; ++i) {
            float u = (float)i / 16.0f;
            float ang = (float)M_PI * (1.0f - u);
            float x = rSpan * cosf(ang) * 0.94f;
            float y = lidBaseY + 0.0025f + (lidH + 0.0026f) * sinf(ang);
            bailPts.push_back(SCNVector3Make(x, y, 0.0f));
        }
        bailPts.push_back(SCNVector3Make(rSpan * 1.02f, lidBaseY + 0.0025f, 0.0f));
        bailPts.push_back(SCNVector3Make(rSpan, collarY, 0.0f));
        SCNNode *bailNode = [self buildSmoothRoundedTubeFromPoints:bailPts
                                                     filletRadius:0.0045f
                                                       tubeRadius:wireR
                                                         material:steelMat];
        bailNode.castsShadow = NO;
        [_bottleRootNode addChildNode:bailNode];

        // Smooth rounded U-shaped front buckle latch hugging the shoulder curve cleanly
        float latchW = rRim * 0.26f;
        float zFront = rRim + wireR * 1.7f;
        float shoulderZ = [self innerRadiusAtY:collarY - 0.018f] + wallM + wireR * 2.2f;
        std::vector<SCNVector3> latchPts = {
            SCNVector3Make(-latchW, collarY, zFront),
            SCNVector3Make(-latchW * 1.06f, collarY - 0.014f, shoulderZ),
            SCNVector3Make(-latchW * 0.62f, collarY - 0.022f, shoulderZ + 0.0005f),
            SCNVector3Make(latchW * 0.62f, collarY - 0.022f, shoulderZ + 0.0005f),
            SCNVector3Make(latchW * 1.06f, collarY - 0.014f, shoulderZ),
            SCNVector3Make(latchW, collarY, zFront),
        };
        SCNNode *latchNode = [self buildSmoothRoundedTubeFromPoints:latchPts
                                                      filletRadius:0.0052f
                                                        tubeRadius:wireR * 0.94f
                                                          material:steelMat];
        latchNode.castsShadow = NO;
        [_bottleRootNode addChildNode:latchNode];

        // Authentic double-link front tension clasp bridging glass lid bezel down to flip-latch
        float linkW = latchW * 0.70f;
        float lidFrontZ = rRim + wallM * 0.48f + wireR * 0.8f;
        std::vector<SCNVector3> tensionPts = {
            SCNVector3Make(-linkW, collarY - 0.005f, zFront + 0.0010f),
            SCNVector3Make(-linkW, lidBaseY + 0.0018f, lidFrontZ),
            SCNVector3Make(linkW, lidBaseY + 0.0018f, lidFrontZ),
            SCNVector3Make(linkW, collarY - 0.005f, zFront + 0.0010f),
        };
        SCNNode *tensionNode = [self buildSmoothRoundedTubeFromPoints:tensionPts
                                                        filletRadius:0.0028f
                                                          tubeRadius:wireR * 0.82f
                                                            material:steelMat];
        tensionNode.castsShadow = NO;
        [_bottleRootNode addChildNode:tensionNode];
    } else if (shape == 2) {
        // Seated beveled natural wine-cork stopper + brushed-brass cap collar & ring pull
        float rInNeck = [self innerRadiusAtY:_bottleHeightM * 0.90f];
        SCNMaterial *corkMat = [SCNMaterial material];
        corkMat.lightingModelName = SCNLightingModelPhysicallyBased;
        corkMat.diffuse.contents = [EBProceduralTextures corkDiffuseTexture];
        corkMat.normal.contents = [EBProceduralTextures corkNormalTexture];
        corkMat.normal.intensity = 0.65;
        corkMat.roughness.contents = @(0.70);

        SCNNode *plugNode = [self buildBeveledCorkTopRadius:rInNeck * 1.08f
                                               bottomRadius:rInNeck * 0.88f
                                                     height:0.028f
                                                   material:corkMat];
        plugNode.position = SCNVector3Make(0, _bottleHeightM - 0.0015f, 0);
        [_bottleRootNode addChildNode:plugNode];

        SCNMaterial *brassMat = [SCNMaterial material];
        brassMat.lightingModelName = SCNLightingModelPhysicallyBased;
        brassMat.diffuse.contents = [UIColor colorWithRed:0.78 green:0.64 blue:0.35 alpha:1.0];
        brassMat.metalness.contents = @(0.86);
        brassMat.roughness.contents = @(0.28);

        SCNCylinder *capTrim = [SCNCylinder cylinderWithRadius:rInNeck * 1.11f height:0.0028];
        capTrim.radialSegmentCount = 32;
        capTrim.materials = @[brassMat];
        SCNNode *trimNode = [SCNNode nodeWithGeometry:capTrim];
        trimNode.position = SCNVector3Make(0, _bottleHeightM + 0.0132f, 0);
        trimNode.castsShadow = NO;
        [_bottleRootNode addChildNode:trimNode];

        SCNTorus *ringPull = [SCNTorus torusWithRingRadius:rInNeck * 0.40f pipeRadius:0.00095f];
        ringPull.ringSegmentCount = 24;
        ringPull.pipeSegmentCount = 8;
        ringPull.materials = @[brassMat];
        SCNNode *pullNode = [SCNNode nodeWithGeometry:ringPull];
        pullNode.eulerAngles = SCNVector3Make((float)(M_PI * 0.5), 0, 0);
        pullNode.position = SCNVector3Make(0, _bottleHeightM + 0.0205f, 0);
        pullNode.castsShadow = NO;
        [_bottleRootNode addChildNode:pullNode];
    } else if (shape == 3) {
        // Victorian Apothecary blown-glass domed lid + open-ended frosted ground-glass sleeve (no white disc!) + sculpted stemmed finial
        float rInNeck = [self innerRadiusAtY:_bottleHeightM * 0.90f];
        SCNMaterial *lidGlassMat = [self createClearCrystalGlassMaterial];

        // Delicate open-ended ground-glass inner seating sleeve (translucent crystal, zero opaque white band!)
        std::vector<SCNVector3> sleeveProf = {
            SCNVector3Make(rInNeck * 0.90f, _bottleHeightM - 0.010f, 0.0f),
            SCNVector3Make(rInNeck * 0.96f, _bottleHeightM - 0.001f, 1.0f),
        };
        SCNGeometry *sleeveGeom = [self buildLatheFromRadii:sleeveProf radialSegs:44 invertWinding:NO];
        SCNMaterial *frostMat = [self createClearCrystalGlassMaterial];
        frostMat.roughness.contents = @(0.28);
        frostMat.transparency = 0.55;
        sleeveGeom.materials = @[frostMat];
        SCNNode *gpNode = [SCNNode nodeWithGeometry:sleeveGeom];
        gpNode.categoryBitMask = kEBLightMaskGlass;
        gpNode.renderingOrder = 21;
        gpNode.castsShadow = NO;
        [_bottleRootNode addChildNode:gpNode];

        // Single continuous blown-glass Victorian bell dome flowing seamlessly into a stemmed finial orb
        std::vector<SCNVector3> bellProf;
        float lidH = 0.023f;
        float rFlange = rRim + wallM * 0.55f;
        float stemR = fmaxf(0.0028f, rInNeck * 0.11f);
        float knobR = fmaxf(0.0062f, rInNeck * 0.23f);
        // Rolled lip flange + dome arch up to stem waist
        bellProf.push_back(SCNVector3Make(rFlange - wallM * 0.2f, _bottleHeightM - 0.0006f, 0.0f));
        for (int i = 0; i <= 14; ++i) {
            float u = (float)i / 14.0f;
            float r = stemR + (rFlange - stemR) * cosf(u * (float)M_PI * 0.5f);
            float y = _bottleHeightM + lidH * sinf(u * (float)M_PI * 0.5f);
            bellProf.push_back(SCNVector3Make(r, y, 0.05f + 0.55f * u));
        }
        // Short slender finial neck rising into sculpted spherical crystal knob
        float knobCenterY = _bottleHeightM + lidH + 0.0038f + knobR * 0.85f;
        bellProf.push_back(SCNVector3Make(stemR * 0.86f, _bottleHeightM + lidH + 0.0032f, 0.66f));
        for (int i = 0; i <= 12; ++i) {
            float u = (float)i / 12.0f;
            float phi = -1.12f + (float)(M_PI * 0.5 + 1.12) * u;
            float r = fmaxf(0.0005f, knobR * cosf(phi));
            float y = knobCenterY + knobR * sinf(phi);
            bellProf.push_back(SCNVector3Make(r, y, 0.68f + 0.32f * u));
        }
        SCNGeometry *bellGeom = [self buildLatheFromRadii:bellProf radialSegs:48 invertWinding:NO];
        bellGeom.materials = @[lidGlassMat];
        SCNNode *bellNode = [SCNNode nodeWithGeometry:bellGeom];
        bellNode.categoryBitMask = kEBLightMaskGlass;
        bellNode.renderingOrder = 22;
        bellNode.castsShadow = NO;
        [_bottleRootNode addChildNode:bellNode];
    } else if (shape == 4) {
        // Erlenmeyer laboratory flask beveled walnut-cork bung seated authentically inside neck
        float rInNeck = [self innerRadiusAtY:_bottleHeightM * 0.90f];
        SCNMaterial *labBungMat = [SCNMaterial material];
        labBungMat.lightingModelName = SCNLightingModelPhysicallyBased;
        labBungMat.diffuse.contents = [EBProceduralTextures corkDiffuseTexture];
        labBungMat.normal.contents = [EBProceduralTextures corkNormalTexture];
        labBungMat.normal.intensity = 0.65;
        labBungMat.multiply.contents = [UIColor colorWithRed:0.78 green:0.72 blue:0.64 alpha:1.0];
        labBungMat.roughness.contents = @(0.66);

        SCNNode *plugNode = [self buildBeveledCorkTopRadius:rInNeck * 1.14f
                                               bottomRadius:rInNeck * 0.88f
                                                     height:0.028f
                                                   material:labBungMat];
        plugNode.position = SCNVector3Make(0, _bottleHeightM - 0.0005f, 0);
        [_bottleRootNode addChildNode:plugNode];
    } else if (shape == 5) {
        // Architectural hexagonal Wardian terrarium: vertex-aligned beveled wood crown + complete soldered brass frame
        float circumFactor = 1.0f / cosf((float)(M_PI / 6.0));
        float rInNeck = [self innerRadiusAtY:_bottleHeightM * 0.95f];
        SCNMaterial *woodMat = [SCNMaterial material];
        woodMat.lightingModelName = SCNLightingModelPhysicallyBased;
        woodMat.diffuse.contents = [EBProceduralTextures corkDiffuseTexture];
        woodMat.normal.contents = [EBProceduralTextures corkNormalTexture];
        woodMat.normal.intensity = 0.55;
        woodMat.multiply.contents = [UIColor colorWithRed:0.90 green:0.84 blue:0.74 alpha:1.0];
        woodMat.roughness.contents = @(0.68);

        SCNNode *capNode = [self buildHexCapWithApothem:rRim * 1.02f height:0.010f material:woodMat];
        capNode.position = SCNVector3Make(0, _bottleHeightM + 0.0048f, 0);
        [_bottleRootNode addChildNode:capNode];

        SCNNode *plugNode = [self buildHexCapWithApothem:rInNeck * 0.97f height:0.012f material:woodMat];
        plugNode.position = SCNVector3Make(0, _bottleHeightM - 0.0030f, 0);
        [_bottleRootNode addChildNode:plugNode];

        SCNMaterial *brassMat = [SCNMaterial material];
        brassMat.lightingModelName = SCNLightingModelPhysicallyBased;
        brassMat.diffuse.contents = [UIColor colorWithRed:0.74 green:0.60 blue:0.34 alpha:1.0];
        brassMat.metalness.contents = @(0.86);
        brassMat.roughness.contents = @(0.28);

        float rBot = ([EBBottleSceneBuilder innerRadiusForNormalizedY:0.03f shape:5 baseRadius:_bottleInnerRadiusM] + wallM) * circumFactor;
        float rBody = ([EBBottleSceneBuilder innerRadiusForNormalizedY:0.72f shape:5 baseRadius:_bottleInnerRadiusM] + wallM) * circumFactor;
        float rTop = ([EBBottleSceneBuilder innerRadiusForNormalizedY:0.985f shape:5 baseRadius:_bottleInnerRadiusM] + wallM) * circumFactor;
        float yBot = 0.003f;
        float ySh = 0.72f * _bottleHeightM;
        float yTop = 0.985f * _bottleHeightM;
        float tubeR = 0.00095f;

        // 3 horizontal soldered hexagonal rings (base, shoulder, mouth collar)
        float ringRadii[3] = {rBot, rBody, rTop};
        float ringYs[3] = {yBot, ySh, yTop};
        for (int rIdx = 0; rIdx < 3; ++rIdx) {
            std::vector<SCNVector3> loopPts;
            for (int s = 0; s <= 6; ++s) {
                float ang = (float)(2.0 * M_PI * (s % 6) / 6.0);
                loopPts.push_back(SCNVector3Make(ringRadii[rIdx] * cosf(ang), ringYs[rIdx], ringRadii[rIdx] * sinf(ang)));
            }
            SCNNode *ring = [self buildSmoothRoundedTubeFromPoints:loopPts filletRadius:0.0022f tubeRadius:tubeR material:brassMat];
            ring.castsShadow = NO;
            [_bottleRootNode addChildNode:ring];
        }

        // 6 continuous corner ribs welded from bottom base ring through shoulder straight into top mouth ring
        for (int s = 0; s < 6; ++s) {
            float ang = (float)(2.0 * M_PI * s / 6.0);
            float ca = cosf(ang), sa = sinf(ang);
            std::vector<SCNVector3> ribPts = {
                SCNVector3Make(rBot * ca, yBot, rBot * sa),
                SCNVector3Make(rBody * ca, ySh, rBody * sa),
                SCNVector3Make(rTop * ca, yTop, rTop * sa),
            };
            SCNNode *rib = [self buildSmoothRoundedTubeFromPoints:ribPts filletRadius:0.0045f tubeRadius:tubeR material:brassMat];
            rib.castsShadow = NO;
            [_bottleRootNode addChildNode:rib];
        }
    } else {
        // Shape 0 (Sphere): beveled natural cork stopper seated cleanly inside neck
        float rInNeck = [self innerRadiusAtY:_bottleHeightM * 0.92f];
        SCNMaterial *woodMat = [SCNMaterial material];
        woodMat.lightingModelName = SCNLightingModelPhysicallyBased;
        woodMat.diffuse.contents = [EBProceduralTextures corkDiffuseTexture];
        woodMat.normal.contents = [EBProceduralTextures corkNormalTexture];
        woodMat.normal.intensity = 0.65;
        woodMat.roughness.contents = @(0.68);

        SCNNode *plugNode = [self buildBeveledCorkTopRadius:rInNeck * 1.12f
                                               bottomRadius:rInNeck * 0.90f
                                                     height:0.024f
                                                   material:woodMat];
        plugNode.position = SCNVector3Make(0, _bottleHeightM + 0.0005f, 0);
        [_bottleRootNode addChildNode:plugNode];
    }
}

- (void)buildBottleAndContentsWithConfig:(EBBottleConfig *)config {
    _bottleRootNode = [SCNNode node];
    _bottleRootNode.name = @"bottle_root";
    _bottleRootNode.position = SCNVector3Make(0, (_environmentStyle == EBSceneEnvironmentPortraitCutout) ? 0.0f : 0.0028f, 0);
    [_scene.rootNode addChildNode:_bottleRootNode];

    // Pre-compute relaxed plant (x, z) coordinates before soil decor so accent stones don't overlap stems
    float maxRadiusApprox = _bottleInnerRadiusM * 0.68f;
    std::vector<SCNVector3> plantPos(config.plants.count);
    for (NSUInteger i = 0; i < config.plants.count; ++i) {
        EBPlantPlacement *pl = config.plants[i];
        float px = (float)(pl.xCM * 0.0075);
        float pz = (float)(pl.yCM * 0.0075);
        float d = hypotf(px, pz);
        if (d > maxRadiusApprox && d > 1e-5f) {
            px *= maxRadiusApprox / d;
            pz *= maxRadiusApprox / d;
        }
        plantPos[i] = SCNVector3Make(px, 0.0f, pz);
    }

    NSMutableArray<NSValue *> *avoidPts = [NSMutableArray arrayWithCapacity:config.plants.count];
    for (NSUInteger i = 0; i < config.plants.count; ++i) {
        [avoidPts addObject:[NSValue valueWithCGPoint:CGPointMake(plantPos[i].x, plantPos[i].z)]];
    }

    _soilNode = [[EBSoilAndMossNode alloc] initWithConfig:config
                                             innerRadiusM:_bottleInnerRadiusM
                                                    shape:config.bottleShape
                                            bottleHeightM:_bottleHeightM
                                            avoidXZPoints:avoidPts
                                               visualSeed:_visualSeed];
    [_bottleRootNode addChildNode:_soilNode.rootNode];

    [self syncPlantsOnlyWithConfig:config];

    float rSoil = [self innerRadiusAtY:_soilNode.soilTopY] - 0.003f;
    EBSoilAndMossNode * __weak weakSoil = _soilNode;
    float fallbackTopY = _soilNode.soilTopY;
    _springtailSystem = [[EBSpringtailSystem alloc] initWithRadiusM:rSoil * 0.92f
                                                           surfaceY:fallbackTopY
                                                         heightAtXZ:^float(float x, float z) {
        EBSoilAndMossNode *s = weakSoil;
        return s ? [s topsoilYAtX:x z:z] : fallbackTopY;
    }
                                                   hardscapeAnchors:_soilNode.hardscapeCreviceAnchors
                                                       wallCavities:_soilNode.wallCavityWorldPoints
                                                         visualSeed:_visualSeed];
    [_bottleRootNode addChildNode:_springtailSystem.rootNode];

    float wallM = (float)(MAX(2.6, config.glassThicknessMM) * 0.001);
    [self buildClosureForShape:config.bottleShape wallM:wallM];

    // True Double-Walled Blown Glass (assigned to kEBLightMaskGlass so pinpoint directional lights never create sharp white dots):
    // 1) Inner Cavity Glass Wall (rendered at order 17 cleanly separating glass thickness)
    SCNGeometry *innerGlassGeom = [self buildInnerGlassGeometryWithShape:config.bottleShape];
    SCNMaterial *innerGlassMat = [self createClearCrystalGlassMaterial];
    innerGlassMat.cullMode = SCNCullModeBack;
    innerGlassGeom.materials = @[innerGlassMat];
    SCNNode *innerGlassNode = [SCNNode nodeWithGeometry:innerGlassGeom];
    innerGlassNode.name = @"bottle_inner_glass";
    innerGlassNode.categoryBitMask = kEBLightMaskGlass;
    innerGlassNode.renderingOrder = 17;
    innerGlassNode.castsShadow = NO;
    [_bottleRootNode addChildNode:innerGlassNode];

    // 2) Refined glass mouth lip bead bridging inner & outer walls for open-cork round vessels (0, 2, 4)
    if (config.bottleShape == 0 || config.bottleShape == 2 || config.bottleShape == 4) {
        float neckR = [self innerRadiusAtY:_bottleHeightM] + wallM * 0.50f;
        SCNTorus *lip = [SCNTorus torusWithRingRadius:neckR pipeRadius:wallM * 0.44f];
        lip.ringSegmentCount = 48;
        lip.pipeSegmentCount = 12;
        SCNMaterial *lipMat = [self createClearCrystalGlassMaterial];
        lip.materials = @[lipMat];
        SCNNode *lipNode = [SCNNode nodeWithGeometry:lip];
        lipNode.position = SCNVector3Make(0, _bottleHeightM, 0);
        lipNode.categoryBitMask = kEBLightMaskGlass;
        lipNode.renderingOrder = 21;
        lipNode.castsShadow = NO;
        [_bottleRootNode addChildNode:lipNode];
    }

    // 3) Outer Glass Shell with crystal optical refraction & condensation shader
    SCNGeometry *glassGeom = [self buildOuterGlassGeometryWithWallM:wallM shape:config.bottleShape];
    _glassMaterial = [SCNMaterial material];
    _glassMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    _glassMaterial.transparencyMode = SCNTransparencyModeAOne;
    _glassMaterial.transparency = 0.99;
    _glassMaterial.blendMode = SCNBlendModeAlpha;
    _glassMaterial.diffuse.contents = [UIColor colorWithRed:0.99 green:0.995 blue:1.0 alpha:1.0];
    _glassMaterial.metalness.contents = @(0.02);
    _glassMaterial.roughness.contents = @(0.068);
    _glassMaterial.fresnelExponent = 3.2;
    _glassMaterial.writesToDepthBuffer = NO;
    _glassMaterial.cullMode = SCNCullModeBack;
    _glassMaterial.shaderModifiers = [EBShaderModifiers glassCondensationModifiers];
    [_glassMaterial setValue:@(0.10f) forKey:@"eb_condensation"];
    [_glassMaterial setValue:@(0.0f) forKey:@"eb_dropletPhase"];
    [_glassMaterial setValue:@(0.0f) forKey:@"eb_tapShake"];
    [_glassMaterial setValue:@(0.0f) forKey:@"eb_fogOsc"];
    glassGeom.materials = @[_glassMaterial];

    _glassNode = [SCNNode nodeWithGeometry:glassGeom];
    _glassNode.name = @"bottle_glass";
    _glassNode.renderingOrder = 20;
    _glassNode.castsShadow = NO;
    _glassNode.categoryBitMask = 1 << 1;
    [_bottleRootNode addChildNode:_glassNode];

    // Selection indicator ring for Step-2 planting UI
    SCNTorus *ring = [SCNTorus torusWithRingRadius:0.015 pipeRadius:0.0014];
    ring.ringSegmentCount = 28;
    SCNMaterial *ringMat = [SCNMaterial material];
    ringMat.diffuse.contents = [UIColor colorWithRed:0.20 green:0.56 blue:0.30 alpha:0.92];
    ringMat.emission.contents = [UIColor colorWithRed:0.22 green:0.65 blue:0.35 alpha:0.6];
    ringMat.lightingModelName = SCNLightingModelConstant;
    ring.materials = @[ringMat];
    _selectionRingNode = [SCNNode nodeWithGeometry:ring];
    _selectionRingNode.hidden = YES;
    _selectionRingNode.renderingOrder = 16;
    [_bottleRootNode addChildNode:_selectionRingNode];
}

- (void)syncPlantsOnlyWithConfig:(EBBottleConfig *)config {
    if (!_bottleRootNode || !_soilNode) { return; }

    [SCNTransaction begin];
    [SCNTransaction setDisableActions:YES];

    for (EBPlantNode *oldNode in _mutablePlants) {
        [oldNode.rootNode removeFromParentNode];
    }
    _mutablePlants = [NSMutableArray array];

    float rSoil = [self innerRadiusAtY:_soilNode.soilTopY] - 0.003f;
    float maxPlantSpreadR = fmaxf(0.010f, rSoil * 0.68f);
    std::vector<SCNVector3> plantPos(config.plants.count);
    for (NSUInteger i = 0; i < config.plants.count; ++i) {
        EBPlantPlacement *pl = config.plants[i];
        float px = (float)(pl.xCM * 0.0075);
        float pz = (float)(pl.yCM * 0.0075);
        float d = hypotf(px, pz);
        if (d > maxPlantSpreadR && d > 1e-5f) {
            px *= maxPlantSpreadR / d;
            pz *= maxPlantSpreadR / d;
        }
        plantPos[i] = SCNVector3Make(px, 0.0f, pz);
    }

    for (int iter = 0; iter < 4 && config.plants.count > 1; ++iter) {
        float minSep = fminf(0.018f, rSoil * 0.42f);
        for (NSUInteger i = 0; i < config.plants.count; ++i) {
            for (NSUInteger j = i + 1; j < config.plants.count; ++j) {
                float dx = plantPos[i].x - plantPos[j].x;
                float dz = plantPos[i].z - plantPos[j].z;
                float dist = hypotf(dx, dz);
                if (dist < minSep) {
                    float nx = (dist > 1e-4f) ? dx / dist : cosf((float)i * 2.1f);
                    float nz = (dist > 1e-4f) ? dz / dist : sinf((float)i * 2.1f);
                    float push = (minSep - dist) * 0.5f;
                    plantPos[i].x += nx * push; plantPos[i].z += nz * push;
                    plantPos[j].x -= nx * push; plantPos[j].z -= nz * push;
                }
            }
            float d = hypotf(plantPos[i].x, plantPos[i].z);
            if (d > maxPlantSpreadR && d > 1e-5f) {
                float sc = maxPlantSpreadR / d;
                plantPos[i].x *= sc;
                plantPos[i].z *= sc;
            }
        }
    }

    NSInteger capShape = _bottleShape;
    float capHeightM = fmaxf(0.05f, _bottleHeightM);
    float capRadiusM = _bottleInnerRadiusM;
    EBSoilAndMossNode *soilRef = _soilNode;

    for (NSUInteger i = 0; i < config.plants.count; ++i) {
        EBPlantPlacement *pl = config.plants[i];
        BOOL isMoss = (pl.speciesCode == 6 || pl.speciesCode == 7);
        float px = plantPos[i].x, pz = plantPos[i].z;
        float stemBaseY = [soilRef topsoilYAtX:px z:pz] - 0.0026f;
        SCNVector3 pos = SCNVector3Make(px, stemBaseY, pz);

        EBPlantNode *pNode = [[EBPlantNode alloc] initWithPlantID:(NSInteger)(i + 1)
                                                      speciesCode:pl.speciesCode
                                                           isMoss:isMoss
                                                         position:pos];
        float radial = hypotf(px, pz);
        float maxSafeY = _bottleHeightM * 0.84f;
        for (float testY = _soilNode.soilTopY + 0.015f; testY <= _bottleHeightM * 0.90f; testY += 0.005f) {
            if ([self innerRadiusAtY:testY] < radial + 0.015f) {
                maxSafeY = testY - 0.008f;
                break;
            }
        }
        pNode.maxStemHeightM = fmaxf(0.022f, maxSafeY - stemBaseY);
        pNode.wallRadiusAtY = ^float(float y) {
            float t = fmaxf(0.0f, fminf(1.0f, y / capHeightM));
            return [EBBottleSceneBuilder innerRadiusForNormalizedY:t shape:capShape baseRadius:capRadiusM];
        };
        pNode.floorYAtXZ = ^float(float x, float z) {
            return [soilRef topsoilYAtX:x z:z];
        };

        EBPlantVisualState *initState = [[EBPlantVisualState alloc] initWithPlantID:(NSInteger)(i + 1)
                                                                       speciesIndex:pl.speciesCode
                                                                              alive:YES
                                                                                xCM:pl.xCM
                                                                                yCM:pl.yCM
                                                                             leafGC:MAX(0.018, pl.initLeafGC)
                                                                             stemGC:MAX(0.006, pl.initStemGC)
                                                                           heightCM:MAX(0.6, pl.initHeightCM)
                                                                     canopyRadiusCM:MAX(0.55, pl.initCanopyRadiusCM)
                                                                             health:1.0
                                                                        waterStress:0.0
                                                                     interceptedPAR:110.0];
        [pNode updateWithVisualState:initState lightDirection:SCNVector3Make(0.3f, 0.9f, 0.25f) criticalSlowingIndex:0.0];
        [_bottleRootNode addChildNode:pNode.rootNode];
        [_mutablePlants addObject:pNode];
    }
    _plantNodes = [_mutablePlants copy];
    _plantsNeedInitialSync = YES;
    _lastPlantStateSimMinutes = -1.0;
    [self syncPlantNeighborsWithStates:nil];
    for (EBPlantNode *pNode in _mutablePlants) {
        [pNode refreshBoundaryConstraints];
    }

    [SCNTransaction commit];
}

- (void)highlightPlantAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)_mutablePlants.count) {
        _selectionRingNode.hidden = YES;
        return;
    }
    SCNVector3 p = _mutablePlants[index].rootNode.position;
    float surfaceY = [_soilNode topsoilYAtX:p.x z:p.z];
    _selectionRingNode.position = SCNVector3Make(p.x, surfaceY + 0.0025f, p.z);
    _selectionRingNode.hidden = NO;
}

- (void)syncPlantNeighborsWithStates:(nullable NSArray<EBPlantVisualState *> *)states {
    NSMutableArray<EBPlantNeighborInfo *> *infos = [NSMutableArray arrayWithCapacity:_mutablePlants.count];
    for (NSUInteger i = 0; i < _mutablePlants.count; ++i) {
        EBPlantNode *p = _mutablePlants[i];
        EBPlantNeighborInfo *info = [[EBPlantNeighborInfo alloc] init];
        info.plantID = p.plantID;
        info.x = p.rootNode.position.x;
        info.z = p.rootNode.position.z;
        info.baseY = p.rootNode.position.y;
        EBPlantVisualState *st = (states && i < states.count) ? states[i] : nil;
        info.alive = st ? st.alive : !p.rootNode.hidden;
        float hCM = st ? (float)st.heightCM : 3.5f;
        float rCM = st ? (float)st.canopyRadiusCM : 2.2f;
        info.topY = info.baseY + fmaxf(0.012f, hCM * 0.007f);
        info.canopyRadiusM = fmaxf(0.008f, rCM * 0.0075f);
        [infos addObject:info];
    }
    for (EBPlantNode *p in _mutablePlants) {
        p.neighbors = infos;
    }
}

- (void)movePlantNodeAtIndex:(NSInteger)index toXCM:(double)xCM yCM:(double)yCM {
    if (index < 0 || index >= (NSInteger)_mutablePlants.count) { return; }
    float rSoil = [self innerRadiusAtY:_soilNode.soilTopY] - 0.003f;
    float maxR = fmaxf(0.010f, rSoil * 0.70f);
    float px = (float)(xCM * 0.0075);
    float pz = (float)(yCM * 0.0075);
    float d = hypotf(px, pz);
    if (d > maxR && d > 1e-5f) {
        px *= maxR / d;
        pz *= maxR / d;
    }
    float surfaceY = [_soilNode topsoilYAtX:px z:pz];
    EBPlantNode *node = _mutablePlants[index];
    node.rootNode.position = SCNVector3Make(px, surfaceY - 0.0026f, pz);
    [self syncPlantNeighborsWithStates:nil];
    for (EBPlantNode *p in _mutablePlants) {
        [p refreshBoundaryConstraints];
    }
    _selectionRingNode.position = SCNVector3Make(px, surfaceY + 0.0025f, pz);
    _selectionRingNode.hidden = NO;
}

- (void)applyVisualState:(EBVisualState *)state moldTexture:(UIImage *)moldTexture deltaTime:(NSTimeInterval)dt {
    BOOL isCutout = (_environmentStyle == EBSceneEnvironmentPortraitCutout);
    if (!isCutout && !_preserveZoneLighting) {
        // Subtle diurnal color temperature drift with exponential temporal damping (eliminates abrupt jumps & flicker)
        double h = state.hourOfDay;
        double warmBias = (h >= 15.0 && h <= 19.5) ? sin(((h - 15.0) / 4.5) * M_PI) : 0.0;
        double coolBias = (h >= 5.5 && h <= 9.5) ? sin(((h - 5.5) / 4.0) * M_PI) : 0.0;
        CGFloat sr = 1.0, sg = 0.96, sb = 0.89, sa = 1.0;
        [state.sunColor getRed:&sr green:&sg blue:&sb alpha:&sa];
        sr = MIN(1.0, sr + 0.05 * warmBias - 0.04 * coolBias);
        sg = MIN(1.0, sg + 0.01 * warmBias + 0.01 * coolBias);
        sb = MIN(1.0, MAX(0.72, sb - 0.10 * warmBias + 0.06 * coolBias));

        double targetSun = state.sunIntensity;
        double targetAmb = state.ambientIntensity * 0.78;
        SCNVector3 d = state.lightDirection;
        SCNVector3 targetDir = SCNVector3Make(d.x * 0.6f, fmaxf(0.12f, d.y * 0.6f), d.z * 0.6f);
        if (!_hasSmoothedDiurnal || dt <= 0.0) {
            _hasSmoothedDiurnal = YES;
            _smoothedSunIntensity = targetSun;
            _smoothedAmbientIntensity = targetAmb;
            _smoothedSunDir = targetDir;
        } else {
            double k = 1.0 - exp(-MIN(0.05, dt) * 6.0);
            _smoothedSunIntensity += (targetSun - _smoothedSunIntensity) * k;
            _smoothedAmbientIntensity += (targetAmb - _smoothedAmbientIntensity) * k;
            _smoothedSunDir.x += (float)((targetDir.x - _smoothedSunDir.x) * k);
            _smoothedSunDir.y += (float)((targetDir.y - _smoothedSunDir.y) * k);
            _smoothedSunDir.z += (float)((targetDir.z - _smoothedSunDir.z) * k);
        }
        _sunLightNode.light.color = [UIColor colorWithRed:sr green:sg blue:sb alpha:1.0];
        _sunLightNode.light.intensity = _smoothedSunIntensity;
        _sunLightNode.position = _smoothedSunDir;
        [_sunLightNode lookAt:SCNVector3Make(0, _bottleHeightM * 0.45f, 0)];
        _ambientLightNode.light.intensity = _smoothedAmbientIntensity;
    } else if (!isCutout && _preserveZoneLighting) {
        _hasSmoothedDiurnal = NO;
    }

    if (!_preserveZoneLighting && _environmentStyle == EBSceneEnvironmentDesk && _currentLightPos == EBLightGrowLamp) {
        BOOL lampDay = (state.hourOfDay >= 7.0 && state.hourOfDay <= 19.0);
        _growLampLightNode.light.intensity = lampDay ? 0.14 : 0.04;
        _growLampBulbMat.emission.intensity = lampDay ? 0.78 : 0.22;
    }

    if (_tapShake > 0.001f && dt > 0.0) {
        _tapShake *= expf(-(float)dt * 3.5f);
    }
    _lastDropletPhase = (float)state.dropletSlidePhase;

    [_glassMaterial setValue:@((float)state.condensationDensity) forKey:@"eb_condensation"];
    [_glassMaterial setValue:@(_lastDropletPhase) forKey:@"eb_dropletPhase"];
    [_glassMaterial setValue:@(_tapShake) forKey:@"eb_tapShake"];
    [_glassMaterial setValue:@((float)state.fogOscillationAmp) forKey:@"eb_fogOsc"];

    [_soilNode updateWithVisualState:state moldTexture:moldTexture];
    [_springtailSystem updateWithSpringtailCount:state.springtailCount
                                     isopodCount:state.isopodCount
                                      snailCount:state.snailCount
                                   predatorCount:state.predatorCount
                                       deltaTime:dt];

    if (_plantsNeedInitialSync || fabs(state.simTimeMinutes - _lastPlantStateSimMinutes) >= 0.45) {
        _lastPlantStateSimMinutes = state.simTimeMinutes;
        _plantsNeedInitialSync = NO;
        [self syncPlantNeighborsWithStates:state.plants];
        for (NSUInteger i = 0; i < _mutablePlants.count && i < state.plants.count; ++i) {
            EBPlantNode *pn = _mutablePlants[i];
            pn.envTempC = (float)state.airTempC;
            pn.envO2Frac = (float)state.airO2Frac;
            pn.envCO2ppm = (float)state.airCO2ppm;
            [pn updateWithVisualState:state.plants[i]
                         lightDirection:state.lightDirection
                   criticalSlowingIndex:state.criticalSlowingIndex];
        }
    }
}

- (void)triggerGlassTapImpulse {
    _tapShake = 1.0f;
}

- (void)triggerMistSprayAnimation {
    float topY = _bottleHeightM * 0.88f;
    float soilY = _soilNode ? (_soilNode.soilTopY + 0.004f) : (_bottleHeightM * 0.28f);
    float rSafe = fmaxf(0.015f, [self innerRadiusAtY:soilY + 0.015f] * 0.68f);

    SCNMaterial *dropMat = [SCNMaterial material];
    dropMat.lightingModelName = SCNLightingModelConstant;
    dropMat.diffuse.contents = [UIColor colorWithRed:0.86 green:0.95 blue:0.99 alpha:0.86];
    dropMat.writesToDepthBuffer = NO;

    SCNSphere *dropGeom = [SCNSphere sphereWithRadius:0.0022];
    dropGeom.segmentCount = 8;
    dropGeom.materials = @[dropMat];

    for (int i = 0; i < 20; ++i) {
        SCNNode *p = [SCNNode nodeWithGeometry:dropGeom];
        float ang = ((float)i / 20.0f) * (float)(M_PI * 2.0) + (float)(arc4random_uniform(100)) * 0.004f;
        float rad = rSafe * (0.18f + 0.82f * ((float)arc4random_uniform(100) / 100.0f));
        float startX = cosf(ang) * rad * 0.25f;
        float startZ = sinf(ang) * rad * 0.25f;
        float endX = cosf(ang) * rad;
        float endZ = sinf(ang) * rad;
        p.position = SCNVector3Make(startX, topY, startZ);
        float sc = 0.7f + 0.65f * ((float)arc4random_uniform(100) / 100.0f);
        p.scale = SCNVector3Make(sc, sc, sc);
        p.castsShadow = NO;
        p.renderingOrder = 19;
        [_bottleRootNode addChildNode:p];

        NSTimeInterval delay = (i % 5) * 0.055;
        NSTimeInterval dur = 0.72 + ((float)arc4random_uniform(30) / 100.0);
        SCNAction *fall = [SCNAction moveTo:SCNVector3Make(endX, soilY, endZ) duration:dur];
        fall.timingMode = SCNActionTimingModeEaseInEaseOut;
        SCNAction *fade = [SCNAction sequence:@[
            [SCNAction waitForDuration:dur * 0.55],
            [SCNAction fadeOutWithDuration:dur * 0.45],
        ]];
        [p runAction:[SCNAction sequence:@[
            [SCNAction waitForDuration:delay],
            [SCNAction group:@[fall, fade]],
            [SCNAction removeFromParentNode],
        ]]];
    }
    _tapShake = 0.65f;
}

- (void)triggerVentilationBreezeAnimation {
    float soilY = _soilNode ? (_soilNode.soilTopY + 0.012f) : (_bottleHeightM * 0.30f);
    float exitY = _bottleHeightM + 0.045f;
    float rSafe = fmaxf(0.014f, [self innerRadiusAtY:_bottleHeightM * 0.65f] * 0.52f);

    SCNMaterial *puffMat = [SCNMaterial material];
    puffMat.lightingModelName = SCNLightingModelConstant;
    puffMat.diffuse.contents = [UIColor colorWithRed:0.94 green:0.97 blue:0.98 alpha:0.38];
    puffMat.writesToDepthBuffer = NO;

    SCNSphere *puffGeom = [SCNSphere sphereWithRadius:0.0085];
    puffGeom.segmentCount = 10;
    puffGeom.materials = @[puffMat];

    for (int i = 0; i < 12; ++i) {
        SCNNode *puff = [SCNNode nodeWithGeometry:puffGeom];
        float ang = ((float)i / 12.0f) * (float)(M_PI * 2.0);
        float rad = rSafe * (0.25f + 0.65f * ((float)arc4random_uniform(100) / 100.0f));
        puff.position = SCNVector3Make(cosf(ang) * rad, soilY + (i % 3) * 0.012f, sinf(ang) * rad);
        puff.scale = SCNVector3Make(0.45f, 0.45f, 0.45f);
        puff.opacity = 0.0;
        puff.castsShadow = NO;
        puff.renderingOrder = 19;
        [_bottleRootNode addChildNode:puff];

        NSTimeInterval delay = i * 0.045;
        NSTimeInterval dur = 0.95;
        SCNAction *rise = [SCNAction moveTo:SCNVector3Make(cosf(ang + 1.1f) * rad * 0.35f, exitY, sinf(ang + 1.1f) * rad * 0.35f)
                                   duration:dur];
        rise.timingMode = SCNActionTimingModeEaseOut;
        SCNAction *expand = [SCNAction scaleTo:1.65 duration:dur];
        SCNAction *alpha = [SCNAction sequence:@[
            [SCNAction fadeOpacityTo:0.85 duration:0.22],
            [SCNAction fadeOutWithDuration:dur - 0.22],
        ]];
        [puff runAction:[SCNAction sequence:@[
            [SCNAction waitForDuration:delay],
            [SCNAction group:@[rise, expand, alpha]],
            [SCNAction removeFromParentNode],
        ]]];
    }
}

- (void)triggerPruneSparkleAnimation {
    float soilY = _soilNode ? (_soilNode.soilTopY + 0.010f) : (_bottleHeightM * 0.30f);
    float rSafe = fmaxf(0.015f, [self innerRadiusAtY:soilY + 0.015f] * 0.62f);

    SCNMaterial *fleckMat = [SCNMaterial material];
    fleckMat.lightingModelName = SCNLightingModelConstant;
    fleckMat.diffuse.contents = [UIColor colorWithRed:0.78 green:0.86 blue:0.62 alpha:0.92];
    fleckMat.writesToDepthBuffer = NO;

    SCNBox *fleckGeom = [SCNBox boxWithWidth:0.0045 height:0.0018 length:0.0032 chamferRadius:0.0006];
    fleckGeom.materials = @[fleckMat];

    for (int i = 0; i < 14; ++i) {
        SCNNode *f = [SCNNode nodeWithGeometry:fleckGeom];
        float ang = ((float)i / 14.0f) * (float)(M_PI * 2.0);
        float rad = rSafe * (0.20f + 0.78f * ((float)arc4random_uniform(100) / 100.0f));
        float sx = cosf(ang) * rad;
        float sz = sinf(ang) * rad;
        f.position = SCNVector3Make(sx, soilY + 0.008f, sz);
        f.castsShadow = NO;
        f.renderingOrder = 19;
        [_bottleRootNode addChildNode:f];

        NSTimeInterval delay = (i % 4) * 0.04;
        NSTimeInterval dur = 0.85;
        SCNAction *lift = [SCNAction moveTo:SCNVector3Make(sx * 0.55f, soilY + 0.055f, sz * 0.55f) duration:dur];
        lift.timingMode = SCNActionTimingModeEaseOut;
        SCNAction *spin = [SCNAction rotateByX:2.2 y:3.1 z:1.4 duration:dur];
        SCNAction *fade = [SCNAction sequence:@[
            [SCNAction waitForDuration:0.35],
            [SCNAction fadeOutWithDuration:0.50],
        ]];
        [f runAction:[SCNAction sequence:@[
            [SCNAction waitForDuration:delay],
            [SCNAction group:@[lift, spin, fade]],
            [SCNAction removeFromParentNode],
        ]]];
    }
}

- (void)triggerFaunaDropAnimationForSpecies:(NSInteger)animalCode {
    float topY = _bottleHeightM * 0.86f;
    float soilY = _soilNode ? (_soilNode.soilTopY + 0.005f) : (_bottleHeightM * 0.28f);
    float rSafe = fmaxf(0.014f, [self innerRadiusAtY:soilY + 0.010f] * 0.58f);

    UIColor *col = [UIColor colorWithRed:0.96 green:0.95 blue:0.88 alpha:0.95]; // 0 = springtail ivory
    CGFloat radius = 0.0024;
    if (animalCode == 2) {
        col = [UIColor colorWithRed:0.82 green:0.56 blue:0.24 alpha:0.95]; // amber snail
        radius = 0.0038;
    } else if (animalCode == 3) {
        col = [UIColor colorWithRed:0.56 green:0.24 blue:0.14 alpha:0.95]; // pseudoscorpion mahogany
        radius = 0.0034;
    }

    SCNMaterial *mat = [SCNMaterial material];
    mat.lightingModelName = SCNLightingModelPhysicallyBased;
    mat.diffuse.contents = col;
    mat.roughness.contents = @(0.42);

    SCNSphere *geom = [SCNSphere sphereWithRadius:radius];
    geom.segmentCount = 10;
    geom.materials = @[mat];

    NSInteger count = (animalCode == 0) ? 10 : ((animalCode == 2) ? 4 : 3);
    for (NSInteger i = 0; i < count; ++i) {
        SCNNode *bug = [SCNNode nodeWithGeometry:geom];
        float ang = ((float)i / (float)count) * (float)(M_PI * 2.0) + 0.35f;
        float rad = rSafe * (0.25f + 0.65f * ((float)arc4random_uniform(100) / 100.0f));
        bug.position = SCNVector3Make(cosf(ang) * rad * 0.22f, topY, sinf(ang) * rad * 0.22f);
        bug.castsShadow = NO;
        bug.renderingOrder = 19;
        [_bottleRootNode addChildNode:bug];

        NSTimeInterval delay = i * 0.05;
        NSTimeInterval dur = 0.68;
        SCNAction *drop = [SCNAction moveTo:SCNVector3Make(cosf(ang) * rad, soilY, sinf(ang) * rad) duration:dur];
        drop.timingMode = SCNActionTimingModeEaseIn;
        SCNAction *settle = [SCNAction fadeOutWithDuration:0.25];
        [bug runAction:[SCNAction sequence:@[
            [SCNAction waitForDuration:delay],
            drop,
            settle,
            [SCNAction removeFromParentNode],
        ]]];
    }
}

+ (SCNTechnique *)glassRefractionTechnique {
    NSDictionary *dict = @{
        @"targets": @{
            @"maskTarget": @{@"type": @"color", @"format": @"rgba8"},
        },
        @"passes": @{
            @"renderScene": @{
                @"draw": @"DRAW_SCENE",
                @"outputs": @{@"color": @"COLOR", @"depth": @"DEPTH"},
            },
            @"renderGlassMask": @{
                @"draw": @"DRAW_NODE",
                @"node": @"bottle_glass",
                @"outputs": @{@"color": @"maskTarget"},
                @"colorStates": @{@"clear": @YES, @"clearColor": @"0 0 0 0"},
            },
            @"refractPass": @{
                @"draw": @"DRAW_QUAD",
                @"program": @"metal",
                @"metalVertexShader": @"eb_refract_vert",
                @"metalFragmentShader": @"eb_refract_frag",
                @"inputs": @{@"colorSampler": @"COLOR", @"maskSampler": @"maskTarget"},
                @"outputs": @{@"color": @"COLOR"},
            },
        },
        @"sequence": @[@"renderScene", @"renderGlassMask", @"refractPass"],
    };
    return [SCNTechnique techniqueWithDictionary:dict];
}

@end
