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
    // 1) Compact, intimate solid-oak window-side botanical workbench (1.24m x 0.72m, front bevel at z = +0.16m)
    _deskNode = [SCNNode node];
    [_scene.rootNode addChildNode:_deskNode];

    SCNMaterial *deskMat = [SCNMaterial material];
    deskMat.lightingModelName = SCNLightingModelPhysicallyBased;
    deskMat.diffuse.contents = [EBProceduralTextures woodDeskTexture];
    deskMat.diffuse.contentsTransform = SCNMatrix4MakeScale(2.1f, 1.4f, 1.0f);
    deskMat.diffuse.wrapS = SCNWrapModeRepeat;
    deskMat.diffuse.wrapT = SCNWrapModeRepeat;
    deskMat.normal.contents = [EBProceduralTextures woodDeskNormalTexture];
    deskMat.normal.contentsTransform = SCNMatrix4MakeScale(2.1f, 1.4f, 1.0f);
    deskMat.normal.wrapS = SCNWrapModeRepeat;
    deskMat.normal.wrapT = SCNWrapModeRepeat;
    deskMat.normal.intensity = 0.14;
    deskMat.roughness.contents = [EBProceduralTextures woodDeskRoughnessTexture];
    deskMat.roughness.contentsTransform = SCNMatrix4MakeScale(2.1f, 1.4f, 1.0f);
    deskMat.roughness.wrapS = SCNWrapModeRepeat;
    deskMat.roughness.wrapT = SCNWrapModeRepeat;

    SCNBox *deskSlab = [SCNBox boxWithWidth:1.24 height:0.038 length:0.72 chamferRadius:0.005];
    deskSlab.materials = @[deskMat];
    SCNNode *slabNode = [SCNNode nodeWithGeometry:deskSlab];
    slabNode.position = SCNVector3Make(0, -0.019f, -0.20f); // Compact window-side table: z in [-0.56, +0.16]!
    slabNode.renderingOrder = 0;
    slabNode.castsShadow = NO;
    [_deskNode addChildNode:slabNode];

    // Crafted oak apron, 4 sturdy tapered legs, and a slatted under-desk botanical storage shelf
    SCNMaterial *apronMat = [SCNMaterial material];
    apronMat.lightingModelName = SCNLightingModelPhysicallyBased;
    apronMat.diffuse.contents = [UIColor colorWithRed:0.58 green:0.48 blue:0.37 alpha:1.0];
    apronMat.roughness.contents = @(0.68);

    SCNBox *frontApron = [SCNBox boxWithWidth:1.10 height:0.048 length:0.024 chamferRadius:0.002];
    frontApron.materials = @[apronMat];
    SCNNode *fApronNode = [SCNNode nodeWithGeometry:frontApron];
    fApronNode.position = SCNVector3Make(0, -0.062f, 0.10f);
    fApronNode.castsShadow = NO;
    [_deskNode addChildNode:fApronNode];

    SCNNode *bApronNode = [SCNNode nodeWithGeometry:frontApron];
    bApronNode.position = SCNVector3Make(0, -0.062f, -0.50f);
    bApronNode.castsShadow = NO;
    [_deskNode addChildNode:bApronNode];

    const float legX[2] = {-0.54f, 0.54f};
    const float legZ[2] = {-0.49f, 0.09f};
    for (int ix = 0; ix < 2; ++ix) {
        for (int iz = 0; iz < 2; ++iz) {
            SCNBox *leg = [SCNBox boxWithWidth:0.044 height:0.64 length:0.044 chamferRadius:0.0035];
            leg.materials = @[apronMat];
            SCNNode *legNode = [SCNNode nodeWithGeometry:leg];
            legNode.position = SCNVector3Make(legX[ix], -0.34f, legZ[iz]);
            legNode.castsShadow = NO;
            [_deskNode addChildNode:legNode];
        }
        // Side stretchers connecting front & back legs
        SCNBox *sideRail = [SCNBox boxWithWidth:0.024 height:0.042 length:0.56 chamferRadius:0.002];
        sideRail.materials = @[apronMat];
        SCNNode *sr = [SCNNode nodeWithGeometry:sideRail];
        sr.position = SCNVector3Make(legX[ix], -0.062f, -0.20f);
        sr.castsShadow = NO;
        [_deskNode addChildNode:sr];
    }

    // Lower slatted oak storage shelf at y = -0.44m (fills under-desk visual space with warm craft)
    for (int s = 0; s < 5; ++s) {
        float sz = -0.43f + (float)s * 0.115f;
        SCNBox *slat = [SCNBox boxWithWidth:1.06 height:0.016 length:0.082 chamferRadius:0.002];
        slat.materials = @[deskMat];
        SCNNode *sn = [SCNNode nodeWithGeometry:slat];
        sn.position = SCNVector3Make(0, -0.44f, sz);
        sn.castsShadow = NO;
        [_deskNode addChildNode:sn];
    }
    for (int ix = 0; ix < 2; ++ix) {
        SCNBox *bearer = [SCNBox boxWithWidth:0.026 height:0.026 length:0.58 chamferRadius:0.002];
        bearer.materials = @[apronMat];
        SCNNode *bn = [SCNNode nodeWithGeometry:bearer];
        bn.position = SCNVector3Make(legX[ix], -0.456f, -0.20f);
        bn.castsShadow = NO;
        [_deskNode addChildNode:bn];
    }

    // Warm Scandinavian oak plank flooring + braided natural jute rug directly under workbench
    SCNMaterial *floorMat = [SCNMaterial material];
    floorMat.lightingModelName = SCNLightingModelPhysicallyBased;
    floorMat.diffuse.contents = [EBProceduralTextures studioFloorHerringboneTexture];
    floorMat.diffuse.contentsTransform = SCNMatrix4MakeScale(4.0f, 4.0f, 1.0f);
    floorMat.diffuse.wrapS = SCNWrapModeRepeat;
    floorMat.diffuse.wrapT = SCNWrapModeRepeat;
    floorMat.roughness.contents = @(0.62);
    SCNBox *studioFloor = [SCNBox boxWithWidth:2.60 height:0.04 length:2.60 chamferRadius:0.0];
    studioFloor.materials = @[floorMat];
    SCNNode *floorNode = [SCNNode nodeWithGeometry:studioFloor];
    floorNode.position = SCNVector3Make(0, -0.68f, 0.16f);
    floorNode.castsShadow = NO;
    [_deskNode addChildNode:floorNode];

    SCNMaterial *rugMat = [SCNMaterial material];
    rugMat.lightingModelName = SCNLightingModelPhysicallyBased;
    rugMat.diffuse.contents = [EBProceduralTextures wovenJuteRugTexture];
    rugMat.diffuse.contentsTransform = SCNMatrix4MakeScale(2.5f, 1.8f, 1.0f);
    rugMat.diffuse.wrapS = SCNWrapModeRepeat;
    rugMat.diffuse.wrapT = SCNWrapModeRepeat;
    rugMat.roughness.contents = @(0.94);
    rugMat.doubleSided = YES;
    SCNBox *juteRug = [SCNBox boxWithWidth:1.68 height:0.008 length:1.18 chamferRadius:0.003];
    juteRug.materials = @[rugMat];
    SCNNode *rugNode = [SCNNode nodeWithGeometry:juteRug];
    rugNode.position = SCNVector3Make(0, -0.656f, -0.18f);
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

    // 2) Intimate Cozy Botanical Conservatory Room (2.36m x 2.32m, snug against the sunlit rainforest bay window!)
    _roomNode = [SCNNode node];
    [_scene.rootNode addChildNode:_roomNode];

    _wallMat = [SCNMaterial material];
    _wallMat.lightingModelName = SCNLightingModelPhysicallyBased;
    _wallMat.diffuse.contents = [EBProceduralTextures studioPlasterWallTexture];
    _wallMat.diffuse.contentsTransform = SCNMatrix4MakeScale(4.0f, 3.0f, 1.0f);
    _wallMat.diffuse.wrapS = SCNWrapModeRepeat;
    _wallMat.diffuse.wrapT = SCNWrapModeRepeat;
    _wallMat.roughness.contents = @(0.91);

    auto addWall = ^(float w, float h, float l, float x, float y, float z, SCNMaterial *mat) {
        SCNBox *box = [SCNBox boxWithWidth:w height:h length:l chamferRadius:0.0];
        box.materials = @[mat];
        SCNNode *wn = [SCNNode nodeWithGeometry:box];
        wn.position = SCNVector3Make(x, y, z);
        wn.castsShadow = NO;
        [self->_roomNode addChildNode:wn];
    };
    // Carve an expansive floor-to-header glasshouse window aperture in the close rear wall (z = -0.98m):
    // x in [-0.92, +0.52] (width 1.44m, center -0.20m), y in [-0.42, +0.94] (height 1.36m, center +0.26m)
    SCNMaterial *narrowWallMat = [_wallMat copy];
    narrowWallMat.diffuse.contentsTransform = SCNMatrix4MakeScale(0.9f, 3.0f, 1.0f);
    SCNMaterial *headerWallMat = [_wallMat copy];
    headerWallMat.diffuse.contentsTransform = SCNMatrix4MakeScale(1.8f, 0.7f, 1.0f);

    addWall(0.28f, 1.88f, 0.04f, -1.06f,  0.24f, -0.98f, narrowWallMat); // Rear-left wall pier
    addWall(0.68f, 1.88f, 0.04f,  0.86f,  0.24f, -0.98f, _wallMat);      // Rear-right wall flank
    addWall(1.44f, 0.28f, 0.04f, -0.20f, -0.56f, -0.98f, headerWallMat); // Low dado below window sill
    addWall(1.44f, 0.24f, 0.04f, -0.20f,  1.06f, -0.98f, headerWallMat); // Compact header above window
    // Architectural recessed window jambs
    addWall(0.024f, 1.38f, 0.09f, -0.92f, 0.26f, -0.995f, headerWallMat);
    addWall(0.024f, 1.38f, 0.09f,  0.52f, 0.26f, -0.995f, headerWallMat);
    addWall(1.464f, 0.024f, 0.09f, -0.20f, 0.945f, -0.995f, headerWallMat);

    // Intimate cozy enclosing walls & warm timber ceiling (x in [-1.18, +1.18], z in [-0.98, +1.34])
    addWall(2.40f, 1.88f, 0.04f,  0.0f,  0.24f,  1.34f, _wallMat); // Rear bounce wall behind viewer
    addWall(0.04f, 1.88f, 2.36f, -1.18f, 0.24f,  0.18f, _wallMat); // Left cozy wall
    addWall(0.04f, 1.88f, 2.36f,  1.18f, 0.24f,  0.18f, _wallMat); // Right cozy wall
    addWall(2.40f, 0.04f, 2.36f,  0.0f,  1.16f,  0.18f, _wallMat); // Cozy conservatory ceiling

    // Modern editorial botanical studio materials (travertine, blackened bronze, smoked walnut, stoneware, textured real foliage)
    SCNMaterial *travertineMat = [SCNMaterial material];
    travertineMat.lightingModelName = SCNLightingModelPhysicallyBased;
    travertineMat.diffuse.contents = [UIColor colorWithRed:0.86 green:0.84 blue:0.79 alpha:1.0];
    travertineMat.roughness.contents = @(0.74);

    SCNMaterial *bronzeFrameMat = [SCNMaterial material];
    bronzeFrameMat.lightingModelName = SCNLightingModelPhysicallyBased;
    bronzeFrameMat.diffuse.contents = [UIColor colorWithRed:0.15 green:0.16 blue:0.15 alpha:1.0];
    bronzeFrameMat.metalness.contents = @(0.68);
    bronzeFrameMat.roughness.contents = @(0.34);

    SCNMaterial *walnutPropMat = [SCNMaterial material];
    walnutPropMat.lightingModelName = SCNLightingModelPhysicallyBased;
    walnutPropMat.diffuse.contents = [UIColor colorWithRed:0.30 green:0.23 blue:0.17 alpha:1.0];
    walnutPropMat.roughness.contents = @(0.48);

    SCNMaterial *brassPropMat = [SCNMaterial material];
    brassPropMat.lightingModelName = SCNLightingModelPhysicallyBased;
    brassPropMat.diffuse.contents = [UIColor colorWithRed:0.78 green:0.65 blue:0.38 alpha:1.0];
    brassPropMat.metalness.contents = @(0.88);
    brassPropMat.roughness.contents = @(0.24);

    SCNMaterial *steelToolMat = [SCNMaterial material];
    steelToolMat.lightingModelName = SCNLightingModelPhysicallyBased;
    steelToolMat.diffuse.contents = [UIColor colorWithRed:0.76 green:0.78 blue:0.80 alpha:1.0];
    steelToolMat.metalness.contents = @(0.90);
    steelToolMat.roughness.contents = @(0.22);

    SCNMaterial *smokedGlassMat = [SCNMaterial material];
    smokedGlassMat.lightingModelName = SCNLightingModelPhysicallyBased;
    smokedGlassMat.diffuse.contents = [UIColor colorWithRed:0.20 green:0.23 blue:0.21 alpha:1.0];
    smokedGlassMat.roughness.contents = @(0.08);
    smokedGlassMat.metalness.contents = @(0.05);
    smokedGlassMat.transparency = 0.72;
    smokedGlassMat.fresnelExponent = 2.4;

    SCNMaterial *creamStonewareMat = [SCNMaterial material];
    creamStonewareMat.lightingModelName = SCNLightingModelPhysicallyBased;
    creamStonewareMat.diffuse.contents = [UIColor colorWithRed:0.90 green:0.88 blue:0.84 alpha:1.0];
    creamStonewareMat.roughness.contents = @(0.66);

    SCNMaterial *warmTerracottaMat = [SCNMaterial material];
    warmTerracottaMat.lightingModelName = SCNLightingModelPhysicallyBased;
    warmTerracottaMat.diffuse.contents = [UIColor colorWithRed:0.67 green:0.44 blue:0.33 alpha:1.0];
    warmTerracottaMat.roughness.contents = @(0.78);
    warmTerracottaMat.doubleSided = YES;

    SCNMaterial *basaltCeramicMat = [SCNMaterial material];
    basaltCeramicMat.lightingModelName = SCNLightingModelPhysicallyBased;
    basaltCeramicMat.diffuse.contents = [UIColor colorWithRed:0.24 green:0.25 blue:0.25 alpha:1.0];
    basaltCeramicMat.roughness.contents = @(0.64);

    SCNMaterial *slateTrayMat = [SCNMaterial material];
    slateTrayMat.lightingModelName = SCNLightingModelPhysicallyBased;
    slateTrayMat.diffuse.contents = [UIColor colorWithRed:0.30 green:0.31 blue:0.30 alpha:1.0];
    slateTrayMat.roughness.contents = @(0.72);

    SCNMaterial *potSoilMat = [SCNMaterial material];
    potSoilMat.lightingModelName = SCNLightingModelPhysicallyBased;
    potSoilMat.diffuse.contents = [UIColor colorWithRed:0.15 green:0.12 blue:0.09 alpha:1.0];
    potSoilMat.roughness.contents = @(0.94);

    // Textured realistic indoor foliage materials using botanical leaf diffuse & normal maps
    SCNMaterial *monsteraLeafMat = [SCNMaterial material];
    monsteraLeafMat.lightingModelName = SCNLightingModelPhysicallyBased;
    monsteraLeafMat.diffuse.contents = [EBProceduralTextures leafDiffuseTextureForSpeciesCode:5];
    monsteraLeafMat.normal.contents = [EBProceduralTextures leafNormalTexture];
    monsteraLeafMat.normal.intensity = 0.65;
    monsteraLeafMat.multiply.contents = [UIColor colorWithRed:0.62 green:0.78 blue:0.58 alpha:1.0];
    monsteraLeafMat.roughness.contents = @(0.30);
    monsteraLeafMat.doubleSided = YES;

    SCNMaterial *fernLeafMat = [SCNMaterial material];
    fernLeafMat.lightingModelName = SCNLightingModelPhysicallyBased;
    fernLeafMat.diffuse.contents = [UIColor colorWithRed:0.17 green:0.38 blue:0.16 alpha:1.0];
    fernLeafMat.normal.contents = [EBProceduralTextures leafNormalTexture];
    fernLeafMat.normal.intensity = 0.35;
    fernLeafMat.roughness.contents = @(0.66);
    fernLeafMat.doubleSided = YES;

    SCNMaterial *peperomiaMat = [SCNMaterial material];
    peperomiaMat.lightingModelName = SCNLightingModelPhysicallyBased;
    peperomiaMat.diffuse.contents = [EBProceduralTextures leafDiffuseTextureForSpeciesCode:11];
    peperomiaMat.normal.contents = [EBProceduralTextures leafNormalTextureForSpeciesCode:11];
    peperomiaMat.normal.intensity = 0.55;
    peperomiaMat.roughness.contents = @(0.34);
    peperomiaMat.doubleSided = YES;

    SCNMaterial *pothosLeafMat = [SCNMaterial material];
    pothosLeafMat.lightingModelName = SCNLightingModelPhysicallyBased;
    pothosLeafMat.diffuse.contents = [EBProceduralTextures leafDiffuseTextureForSpeciesCode:0];
    pothosLeafMat.normal.contents = [EBProceduralTextures leafNormalTexture];
    pothosLeafMat.normal.intensity = 0.45;
    pothosLeafMat.multiply.contents = [UIColor colorWithRed:0.78 green:0.92 blue:0.72 alpha:1.0];
    pothosLeafMat.roughness.contents = @(0.34);
    pothosLeafMat.doubleSided = YES;

    SCNMaterial *plantStemMat = [SCNMaterial material];
    plantStemMat.lightingModelName = SCNLightingModelPhysicallyBased;
    plantStemMat.diffuse.contents = [UIColor colorWithRed:0.16 green:0.34 blue:0.14 alpha:1.0];
    plantStemMat.roughness.contents = @(0.54);

    SCNMaterial *succulentPropMat = [SCNMaterial material];
    succulentPropMat.lightingModelName = SCNLightingModelPhysicallyBased;
    succulentPropMat.diffuse.contents = [UIColor colorWithRed:0.36 green:0.52 blue:0.41 alpha:1.0];
    succulentPropMat.roughness.contents = @(0.48);
    succulentPropMat.doubleSided = YES;

    // Warm exposed oak ceiling beam for cozy architectural character
    SCNBox *beam = [SCNBox boxWithWidth:2.36 height:0.065 length:0.075 chamferRadius:0.004];
    beam.materials = @[apronMat];
    SCNNode *beamNode = [SCNNode nodeWithGeometry:beam];
    beamNode.position = SCNVector3Make(0, 1.11f, -0.42f);
    beamNode.castsShadow = NO;
    [_roomNode addChildNode:beamNode];

    // Minimalist honed-travertine architectural baseboard sitting cleanly on the hardwood floor (y = -0.66m)
    auto addBaseboardRun = ^(float lenX, float lenZ, float posX, float posZ) {
        SCNBox *panel = [SCNBox boxWithWidth:lenX height:0.065 length:lenZ chamferRadius:0.001];
        panel.materials = @[travertineMat];
        SCNNode *pn = [SCNNode nodeWithGeometry:panel];
        pn.position = SCNVector3Make(posX, -0.628f, posZ);
        pn.castsShadow = NO;
        [self->_roomNode addChildNode:pn];
    };
    addBaseboardRun(2.36f, 0.014f,  0.0f,  -0.955f);
    addBaseboardRun(2.36f, 0.014f,  0.0f,   1.315f);
    addBaseboardRun(0.014f, 2.30f, -1.155f, 0.18f);
    addBaseboardRun(0.014f, 2.30f,  1.155f, 0.18f);

    // Subtle sunlit plaster bounce across upper-right gallery wall
    SCNPlane *wallWash = [SCNPlane planeWithWidth:0.85 height:0.65];
    SCNMaterial *washMat = [SCNMaterial material];
    washMat.diffuse.contents = [EBProceduralTextures dappledSunGoboTexture];
    washMat.blendMode = SCNBlendModeAlpha;
    washMat.transparencyMode = SCNTransparencyModeAOne;
    washMat.writesToDepthBuffer = NO;
    washMat.lightingModelName = SCNLightingModelConstant;
    wallWash.materials = @[washMat];
    _wallSunWashNode = [SCNNode nodeWithGeometry:wallWash];
    _wallSunWashNode.position = SCNVector3Make(0.84f, 0.36f, -0.955f);
    _wallSunWashNode.renderingOrder = 1;
    _wallSunWashNode.castsShadow = NO;
    [_roomNode addChildNode:_wallSunWashNode];

    // 2a) Panoramic Clear-Glass Conservatory Bay Window + Photorealistic Tropical Rainforest & Rocky Creek Outside
    _windowOutsideNode = [SCNNode node];
    [_roomNode addChildNode:_windowOutsideNode];

    // Pure unobstructed high-resolution tropical rainforest & rocky stream photograph (16:9 true aspect, ZERO cartoon overlays!)
    _windowSkyMat = [SCNMaterial material];
    _windowSkyMat.lightingModelName = SCNLightingModelConstant;
    _windowSkyMat.diffuse.contents = [EBProceduralTextures windowSkyLayerTextureForLightPos:_currentLightPos];
    _windowMidMat = nil;
    _windowNearMat = nil;
    SCNPlane *skyPlane = [SCNPlane planeWithWidth:2.88 height:1.62];
    skyPlane.materials = @[_windowSkyMat];
    SCNNode *skyNode = [SCNNode nodeWithGeometry:skyPlane];
    skyNode.position = SCNVector3Make(-0.20f, 0.24f, -1.68f);
    skyNode.castsShadow = NO;
    [_windowOutsideNode addChildNode:skyNode];

    SCNNode *winGroup = [SCNNode node];
    winGroup.position = SCNVector3Make(-0.20f, 0.26f, -0.96f);
    [_roomNode addChildNode:winGroup];

    // Crystal-clear architectural window glass pane using the exact bottle optical Fresnel glass shader
    _windowPaneMat = [self createClearCrystalGlassMaterial];
    _windowPaneMat.roughness.contents = @(0.050);
    SCNPlane *winPane = [SCNPlane planeWithWidth:1.44 height:1.36];
    winPane.materials = @[_windowPaneMat];
    SCNNode *winPaneNode = [SCNNode nodeWithGeometry:winPane];
    winPaneNode.categoryBitMask = kEBLightMaskGlass;
    winPaneNode.renderingOrder = 3;
    winPaneNode.castsShadow = NO;
    [winGroup addChildNode:winPaneNode];

    // Honed warm limestone/travertine deep architectural window sill
    SCNBox *sillBox = [SCNBox boxWithWidth:1.52 height:0.024 length:0.125 chamferRadius:0.0025];
    sillBox.materials = @[travertineMat];
    SCNNode *sillNode = [SCNNode nodeWithGeometry:sillBox];
    sillNode.position = SCNVector3Make(0, -0.685f, 0.035f);
    sillNode.castsShadow = NO;
    [winGroup addChildNode:sillNode];

    // Ultra-slim blackened-bronze steel conservatory glazing bars (3 wide unobstructed panoramic bays + sleek transom)
    const float vMulX[4] = {-0.720f, -0.240f, 0.240f, 0.720f};
    const float vMulW[4] = {0.018f, 0.010f, 0.010f, 0.018f};
    for (int i = 0; i < 4; ++i) {
        SCNBox *mb = [SCNBox boxWithWidth:vMulW[i] height:1.37 length:0.022 chamferRadius:0.0015];
        mb.materials = @[bronzeFrameMat];
        SCNNode *mn = [SCNNode nodeWithGeometry:mb];
        mn.position = SCNVector3Make(vMulX[i], 0.0f, 0.008f);
        mn.castsShadow = NO;
        [winGroup addChildNode:mn];
    }
    const float hMulY[3] = {-0.676f, 0.340f, 0.680f};
    for (int i = 0; i < 3; ++i) {
        SCNBox *hb = [SCNBox boxWithWidth:1.46 height:(i == 1 ? 0.010f : 0.018f) length:0.022 chamferRadius:0.0015];
        hb.materials = @[bronzeFrameMat];
        SCNNode *hn = [SCNNode nodeWithGeometry:hb];
        hn.position = SCNVector3Make(0, hMulY[i], 0.008f);
        hn.castsShadow = NO;
        [winGroup addChildNode:hn];
    }

    // Contact shadow helper for grounded planters, vessels, and shelf items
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

    // 2b) Grounded Under-Desk Storage Props on Lower Slatted Shelf (y = -0.432m — eliminates empty space under desk!)
    {
        // Stacked matte terracotta nursery pots (left side of lower shelf)
        SCNNode *potStack = [SCNNode node];
        potStack.position = SCNVector3Make(-0.32f, -0.432f, -0.22f);
        [_deskNode addChildNode:potStack];
        addGroundAO(potStack, 0.22f, 0.001f);
        std::vector<SCNVector3> nPotProf = {
            SCNVector3Make(0.044f, 0.000f, 0.00f),
            SCNVector3Make(0.062f, 0.095f, 0.78f),
            SCNVector3Make(0.068f, 0.112f, 0.94f),
            SCNVector3Make(0.058f, 0.114f, 1.00f),
        };
        SCNGeometry *nPotGeom = [self buildLatheFromRadii:nPotProf radialSegs:22 invertWinding:NO];
        nPotGeom.materials = @[warmTerracottaMat];
        for (int k = 0; k < 2; ++k) {
            SCNNode *np = [SCNNode nodeWithGeometry:nPotGeom];
            np.position = SCNVector3Make(0, k * 0.036f, 0);
            np.castsShadow = NO;
            [potStack addChildNode:np];
        }
        SCNNode *sidePot = [SCNNode nodeWithGeometry:nPotGeom];
        sidePot.position = SCNVector3Make(0.13f, 0.0f, 0.04f);
        sidePot.scale = SCNVector3Make(0.82f, 0.82f, 0.82f);
        sidePot.castsShadow = NO;
        [potStack addChildNode:sidePot];

        // Woven natural seagrass storage basket (right side of lower shelf)
        SCNNode *basket = [SCNNode node];
        basket.position = SCNVector3Make(0.28f, -0.432f, -0.20f);
        [_deskNode addChildNode:basket];
        addGroundAO(basket, 0.28f, 0.001f);
        std::vector<SCNVector3> bskProf = {
            SCNVector3Make(0.095f, 0.000f, 0.00f),
            SCNVector3Make(0.118f, 0.065f, 0.42f),
            SCNVector3Make(0.115f, 0.155f, 0.92f),
            SCNVector3Make(0.106f, 0.158f, 1.00f),
        };
        SCNGeometry *bskGeom = [self buildLatheFromRadii:bskProf radialSegs:24 invertWinding:NO];
        bskGeom.materials = @[rugMat];
        SCNNode *bskNode = [SCNNode nodeWithGeometry:bskGeom];
        bskNode.castsShadow = NO;
        [basket addChildNode:bskNode];
    }

    // 2c) Tall Floor-Standing Botanical Conservatory Planters Framing BOTH Sides of Compact Workbench!
    // Floor Plant 1: Left Floor Corner Tall Potted Monstera Deliciosa (rising from floor y=-0.66m past tabletop!)
    SCNNode *floorMonstera = [SCNNode node];
    floorMonstera.position = SCNVector3Make(-0.84f, -0.66f, -0.40f);
    [_roomNode addChildNode:floorMonstera];
    addGroundAO(floorMonstera, 0.44f, 0.002f);
    {
        // Walnut low cross plant stand + tall ribbed matte cream stoneware planter
        for (int leg = 0; leg < 4; ++leg) {
            float a = (float)(M_PI * 0.25 + leg * M_PI * 0.5);
            SCNCylinder *stLeg = [SCNCylinder cylinderWithRadius:0.011 height:0.20];
            stLeg.radialSegmentCount = 10;
            stLeg.materials = @[walnutPropMat];
            SCNNode *ln = [SCNNode nodeWithGeometry:stLeg];
            ln.position = SCNVector3Make(cosf(a) * 0.125f, 0.10f, sinf(a) * 0.125f);
            ln.castsShadow = NO;
            [floorMonstera addChildNode:ln];
        }
        std::vector<SCNVector3> potProf = {
            SCNVector3Make(0.095f, 0.080f, 0.00f),
            SCNVector3Make(0.124f, 0.160f, 0.30f),
            SCNVector3Make(0.134f, 0.320f, 0.85f),
            SCNVector3Make(0.138f, 0.360f, 0.96f),
            SCNVector3Make(0.124f, 0.365f, 1.00f),
        };
        SCNGeometry *potGeom = [self buildLatheFromRadii:potProf radialSegs:32 invertWinding:NO];
        potGeom.materials = @[creamStonewareMat];
        SCNNode *potNode = [SCNNode nodeWithGeometry:potGeom];
        potNode.castsShadow = NO;
        [floorMonstera addChildNode:potNode];

        SCNCylinder *potSoil = [SCNCylinder cylinderWithRadius:0.120 height:0.014];
        potSoil.radialSegmentCount = 24;
        potSoil.materials = @[potSoilMat];
        SCNNode *psn = [SCNNode nodeWithGeometry:potSoil];
        psn.position = SCNVector3Make(0, 0.345f, 0);
        psn.castsShadow = NO;
        [floorMonstera addChildNode:psn];

        // 11 big lush fenestrated glossy 3D Monstera blades fanning generously up past tabletop level (up to y = +0.44m!)
        SCNGeometry *mBlade = buildCurvedLeafGeom(0.26f, 0.21f, 0.048f, 0.056f, 0.016f, YES, monsteraLeafMat);
        for (int k = 0; k < 11; ++k) {
            float tier = (float)k / 10.0f;
            float ya = 0.25f + (float)k * 2.39996f;
            float stemH = 0.28f + 0.44f * tier;
            float outR = 0.14f - 0.05f * tier;
            float tipX = sinf(ya) * outR;
            float tipZ = cosf(ya) * outR;
            float tipY = 0.34f + stemH;
            std::vector<SCNVector3> petPts = {
                SCNVector3Make(sinf(ya) * 0.018f, 0.34f, cosf(ya) * 0.018f),
                SCNVector3Make(tipX * 0.56f, 0.34f + stemH * 0.65f, tipZ * 0.56f),
                SCNVector3Make(tipX, tipY, tipZ),
            };
            SCNNode *petNode = [self buildSmoothRoundedTubeFromPoints:petPts filletRadius:0.045f tubeRadius:0.0046f material:plantStemMat];
            petNode.castsShadow = NO;
            [floorMonstera addChildNode:petNode];

            SCNNode *leafN = [SCNNode nodeWithGeometry:mBlade];
            leafN.position = SCNVector3Make(tipX, tipY, tipZ);
            float sc = 1.08f - 0.24f * tier;
            leafN.scale = SCNVector3Make(sc, sc, sc);
            leafN.eulerAngles = SCNVector3Make(0.26f + 0.16f * (k % 3), ya, (k % 2 == 0 ? 0.14f : -0.14f));
            leafN.castsShadow = NO;
            [floorMonstera addChildNode:leafN];
        }
    }

    // Floor Plant 2: Right Floor Corner Tall Lush Parlour Palm (rising past tabletop with 14 multi-pinna 3D fronds!)
    SCNNode *floorPalm = [SCNNode node];
    floorPalm.position = SCNVector3Make(0.84f, -0.66f, -0.38f);
    [_roomNode addChildNode:floorPalm];
    addGroundAO(floorPalm, 0.42f, 0.002f);
    {
        std::vector<SCNVector3> potProf = {
            SCNVector3Make(0.095f, 0.000f, 0.00f),
            SCNVector3Make(0.124f, 0.100f, 0.34f),
            SCNVector3Make(0.132f, 0.285f, 0.88f),
            SCNVector3Make(0.122f, 0.295f, 1.00f),
        };
        SCNGeometry *potGeom = [self buildLatheFromRadii:potProf radialSegs:28 invertWinding:NO];
        potGeom.materials = @[basaltCeramicMat];
        SCNNode *potNode = [SCNNode nodeWithGeometry:potGeom];
        potNode.castsShadow = NO;
        [floorPalm addChildNode:potNode];

        SCNCylinder *potSoil = [SCNCylinder cylinderWithRadius:0.116 height:0.014];
        potSoil.radialSegmentCount = 22;
        potSoil.materials = @[potSoilMat];
        SCNNode *psn = [SCNNode nodeWithGeometry:potSoil];
        psn.position = SCNVector3Make(0, 0.278f, 0);
        psn.castsShadow = NO;
        [floorPalm addChildNode:psn];

        SCNGeometry *palmFrond = buildCompoundFrondGeom(0.46f, 0.115f, 0.018f, 0.16f, 0.14f, 14, fernLeafMat);
        for (int k = 0; k < 14; ++k) {
            float tier = (float)k / 13.0f;
            float ya = (float)k * 2.39996f + 0.5f;
            float sc = 1.08f - 0.30f * tier;
            float stemH = 0.22f + 0.22f * tier;
            std::vector<SCNVector3> stPts = {
                SCNVector3Make(sinf(ya) * 0.020f, 0.275f, cosf(ya) * 0.020f),
                SCNVector3Make(sinf(ya) * 0.055f, 0.275f + stemH, cosf(ya) * 0.055f),
            };
            SCNNode *st = [self buildSmoothRoundedTubeFromPoints:stPts filletRadius:0.02f tubeRadius:0.0038f material:plantStemMat];
            st.castsShadow = NO;
            [floorPalm addChildNode:st];

            SCNNode *fn = [SCNNode nodeWithGeometry:palmFrond];
            fn.position = stPts.back();
            fn.scale = SCNVector3Make(sc, sc, sc);
            fn.eulerAngles = SCNVector3Make(-0.35f - 0.50f * tier, ya, (k % 2 == 0 ? 0.10f : -0.10f));
            fn.castsShadow = NO;
            [floorPalm addChildNode:fn];
        }
    }

    // 2d) Lush, Generously Scaled Tabletop Potted Plants (Grounded Solidly on Compact Workbench!)
    // Tabletop Plant 1: Left-Rear Lush Cascading Boston Fern (18 true multi-pinna 3D compound fronds in matte terracotta!)
    SCNNode *deskFern = [SCNNode node];
    deskFern.position = SCNVector3Make(-0.48f, 0.0f, -0.40f);
    [_roomNode addChildNode:deskFern];
    addGroundAO(deskFern, 0.25f, 0.0008f);
    {
        std::vector<SCNVector3> potProf = {
            SCNVector3Make(0.058f, 0.000f, 0.00f),
            SCNVector3Make(0.074f, 0.032f, 0.28f),
            SCNVector3Make(0.084f, 0.098f, 0.85f),
            SCNVector3Make(0.088f, 0.114f, 0.96f),
            SCNVector3Make(0.078f, 0.116f, 1.00f),
        };
        SCNGeometry *potGeom = [self buildLatheFromRadii:potProf radialSegs:28 invertWinding:NO];
        potGeom.materials = @[warmTerracottaMat];
        SCNNode *potNode = [SCNNode nodeWithGeometry:potGeom];
        potNode.castsShadow = NO;
        [deskFern addChildNode:potNode];

        SCNCylinder *potSoil = [SCNCylinder cylinderWithRadius:0.075 height:0.010];
        potSoil.radialSegmentCount = 22;
        potSoil.materials = @[potSoilMat];
        SCNNode *psn = [SCNNode nodeWithGeometry:potSoil];
        psn.position = SCNVector3Make(0, 0.106f, 0);
        psn.castsShadow = NO;
        [deskFern addChildNode:psn];

        SCNGeometry *bostonFrond = buildCompoundFrondGeom(0.24f, 0.044f, 0.010f, 0.082f, 0.095f, 15, fernLeafMat);
        for (int k = 0; k < 18; ++k) {
            float tier = (float)k / 17.0f;
            float ya = (float)k * 2.39996f + 0.18f;
            float sc = 1.12f - 0.36f * tier;
            float pitch = -0.18f - 0.72f * tier; // outer fronds cascade lushly over rim, inner fronds fountain up
            SCNNode *fn = [SCNNode nodeWithGeometry:bostonFrond];
            fn.position = SCNVector3Make(sinf(ya) * 0.014f, 0.108f, cosf(ya) * 0.014f);
            fn.scale = SCNVector3Make(sc, sc, sc);
            fn.eulerAngles = SCNVector3Make(pitch, ya, (k % 2 == 0 ? 0.12f : -0.12f));
            fn.castsShadow = NO;
            [deskFern addChildNode:fn];
        }
    }

    // Tabletop Plant 2: Right-Rear Lush Potted Watermelon Peperomia / Calathea Bush + Clear Glass Cutting Vase
    SCNNode *deskPeperomia = [SCNNode node];
    deskPeperomia.position = SCNVector3Make(0.48f, 0.0f, -0.40f);
    [_roomNode addChildNode:deskPeperomia];
    addGroundAO(deskPeperomia, 0.24f, 0.0008f);
    {
        std::vector<SCNVector3> potProf = {
            SCNVector3Make(0.056f, 0.000f, 0.00f),
            SCNVector3Make(0.072f, 0.028f, 0.25f),
            SCNVector3Make(0.082f, 0.096f, 0.86f),
            SCNVector3Make(0.074f, 0.114f, 1.00f),
        };
        SCNGeometry *potGeom = [self buildLatheFromRadii:potProf radialSegs:28 invertWinding:NO];
        potGeom.materials = @[creamStonewareMat];
        SCNNode *potNode = [SCNNode nodeWithGeometry:potGeom];
        potNode.castsShadow = NO;
        [deskPeperomia addChildNode:potNode];

        SCNCylinder *potSoil = [SCNCylinder cylinderWithRadius:0.072 height:0.010];
        potSoil.radialSegmentCount = 22;
        potSoil.materials = @[potSoilMat];
        SCNNode *psn = [SCNNode nodeWithGeometry:potSoil];
        psn.position = SCNVector3Make(0, 0.104f, 0);
        psn.castsShadow = NO;
        [deskPeperomia addChildNode:psn];

        SCNGeometry *pepBlade = buildCurvedLeafGeom(0.115f, 0.094f, 0.022f, 0.028f, 0.008f, NO, peperomiaMat);
        for (int k = 0; k < 12; ++k) {
            float tier = (float)k / 11.0f;
            float ya = (float)k * 2.39996f + 0.42f;
            float stemH = 0.065f + 0.085f * tier;
            float outR = 0.062f - 0.026f * tier;
            SCNVector3 tip = SCNVector3Make(sinf(ya) * outR, 0.102f + stemH, cosf(ya) * outR);
            std::vector<SCNVector3> petPts = {
                SCNVector3Make(sinf(ya) * 0.010f, 0.100f, cosf(ya) * 0.010f),
                SCNVector3Make(tip.x * 0.55f, 0.102f + stemH * 0.65f, tip.z * 0.55f),
                tip,
            };
            SCNNode *pet = [self buildSmoothRoundedTubeFromPoints:petPts filletRadius:0.018f tubeRadius:0.0022f material:plantStemMat];
            pet.castsShadow = NO;
            [deskPeperomia addChildNode:pet];

            SCNNode *ln = [SCNNode nodeWithGeometry:pepBlade];
            ln.position = tip;
            float sc = 1.08f - 0.28f * tier;
            ln.scale = SCNVector3Make(sc, sc, sc);
            ln.eulerAngles = SCNVector3Make(0.22f + 0.14f * (k % 3), ya, (k % 2 == 0 ? 0.12f : -0.12f));
            ln.castsShadow = NO;
            [deskPeperomia addChildNode:ln];
        }
    }

    // Plant 3: Upper-Left Suspended Bone-White Ceramic Planter with Lush 9-Vine 3D Cascading Trailing Pothos
    SCNNode *hangPot = [SCNNode node];
    hangPot.position = SCNVector3Make(-0.46f, 0.66f, -0.68f);
    [_roomNode addChildNode:hangPot];
    {
        SCNCylinder *rod = [SCNCylinder cylinderWithRadius:0.0016 height:0.52];
        rod.radialSegmentCount = 8;
        rod.materials = @[brassPropMat];
        SCNNode *rodNode = [SCNNode nodeWithGeometry:rod];
        rodNode.position = SCNVector3Make(0, 0.26f, 0);
        rodNode.castsShadow = NO;
        [hangPot addChildNode:rodNode];

        std::vector<SCNVector3> bowlProf = {
            SCNVector3Make(0.014f, -0.048f, 0.00f),
            SCNVector3Make(0.048f, -0.036f, 0.24f),
            SCNVector3Make(0.072f, -0.005f, 0.65f),
            SCNVector3Make(0.075f,  0.028f, 0.94f),
            SCNVector3Make(0.066f,  0.030f, 1.00f),
        };
        SCNGeometry *bowlGeom = [self buildLatheFromRadii:bowlProf radialSegs:24 invertWinding:NO];
        bowlGeom.materials = @[creamStonewareMat];
        SCNNode *bowlNode = [SCNNode nodeWithGeometry:bowlGeom];
        bowlNode.castsShadow = NO;
        [hangPot addChildNode:bowlNode];

        SCNGeometry *pBlade = buildCurvedLeafGeom(0.062f, 0.046f, 0.010f, 0.012f, 0.005f, NO, pothosLeafMat);
        for (int v = 0; v < 9; ++v) {
            float ya = -1.65f + (float)v * 0.42f;
            float vLen = 0.16f + (v % 3) * 0.065f;
            float rRim = 0.072f;
            std::vector<SCNVector3> vinePts = {
                SCNVector3Make(sinf(ya) * 0.028f,  0.026f, cosf(ya) * 0.028f),
                SCNVector3Make(sinf(ya) * (rRim + 0.014f), 0.014f, cosf(ya) * (rRim + 0.014f)),
                SCNVector3Make(sinf(ya + 0.09f) * (rRim + 0.022f), -vLen * 0.48f, cosf(ya + 0.09f) * (rRim + 0.022f)),
                SCNVector3Make(sinf(ya - 0.07f) * (rRim + 0.012f), -vLen, cosf(ya - 0.07f) * (rRim + 0.012f)),
            };
            SCNNode *vineStem = [self buildSmoothRoundedTubeFromPoints:vinePts filletRadius:0.018f tubeRadius:0.0018f material:plantStemMat];
            vineStem.castsShadow = NO;
            [hangPot addChildNode:vineStem];

            for (int l = 0; l < 5; ++l) {
                float lf = 0.16f + 0.20f * (float)l;
                SCNVector3 pA = vinePts[1], pB = vinePts[3];
                float lx = pA.x + (pB.x - pA.x) * lf;
                float ly = pA.y + (pB.y - pA.y) * lf;
                float lz = pA.z + (pB.z - pA.z) * lf;
                SCNNode *ln = [SCNNode nodeWithGeometry:pBlade];
                ln.position = SCNVector3Make(lx, ly, lz);
                float sc = 1.08f - 0.12f * (float)l;
                ln.scale = SCNVector3Make(sc, sc, sc);
                ln.eulerAngles = SCNVector3Make(0.45f + 0.10f * l, ya + ((l % 2 == 0) ? 0.58f : -0.58f), ((l % 2 == 0) ? 0.24f : -0.24f));
                ln.castsShadow = NO;
                [hangPot addChildNode:ln];
            }
        }
    }

    // 2e) Cozy Rear-Right Wall Smoked-Walnut Shelf & Framed Botanical Herbarium Prints
    _wallShelfNode = [SCNNode node];
    _wallShelfNode.position = SCNVector3Make(0.84f, 0.36f, -0.90f);
    [_roomNode addChildNode:_wallShelfNode];

    SCNBox *shelfPlank = [SCNBox boxWithWidth:0.42 height:0.018 length:0.12 chamferRadius:0.002];
    shelfPlank.materials = @[walnutPropMat];
    SCNNode *plankNode = [SCNNode nodeWithGeometry:shelfPlank];
    plankNode.castsShadow = NO;
    [_wallShelfNode addChildNode:plankNode];

    for (int side = -1; side <= 1; side += 2) {
        SCNBox *brk = [SCNBox boxWithWidth:0.009 height:0.032 length:0.082 chamferRadius:0.001];
        brk.materials = @[bronzeFrameMat];
        SCNNode *bn = [SCNNode nodeWithGeometry:brk];
        bn.position = SCNVector3Make(side * 0.14f, -0.024f, -0.014f);
        bn.castsShadow = NO;
        [_wallShelfNode addChildNode:bn];
    }

    {
        std::vector<SCNVector3> vaseProf = {
            SCNVector3Make(0.018f, 0.009f, 0.00f),
            SCNVector3Make(0.030f, 0.036f, 0.30f),
            SCNVector3Make(0.026f, 0.072f, 0.65f),
            SCNVector3Make(0.011f, 0.095f, 0.88f),
            SCNVector3Make(0.013f, 0.112f, 1.00f),
        };
        SCNGeometry *vGeom = [self buildLatheFromRadii:vaseProf radialSegs:24 invertWinding:NO];
        vGeom.materials = @[creamStonewareMat];
        SCNNode *vn = [SCNNode nodeWithGeometry:vGeom];
        vn.position = SCNVector3Make(-0.11f, 0.0f, 0.005f);
        vn.castsShadow = NO;
        [_wallShelfNode addChildNode:vn];

        SCNGeometry *sprigLeaf = buildCurvedLeafGeom(0.046f, 0.026f, 0.007f, 0.007f, 0.003f, NO, fernLeafMat);
        std::vector<SCNVector3> stPts = {
            SCNVector3Make(-0.11f, 0.095f, 0.005f),
            SCNVector3Make(-0.095f, 0.155f, 0.012f),
            SCNVector3Make(-0.070f, 0.205f, 0.018f),
        };
        SCNNode *st = [self buildSmoothRoundedTubeFromPoints:stPts filletRadius:0.02f tubeRadius:0.0014f material:plantStemMat];
        st.castsShadow = NO;
        [_wallShelfNode addChildNode:st];
        for (int e = 0; e < 5; ++e) {
            float u = 0.28f + 0.16f * e;
            SCNNode *el = [SCNNode nodeWithGeometry:sprigLeaf];
            el.position = SCNVector3Make(-0.11f + 0.038f * u, 0.115f + 0.090f * u, 0.008f + 0.010f * u);
            el.eulerAngles = SCNVector3Make(-0.25f, (e % 2 == 0 ? 0.9f : -0.9f), 0.15f);
            el.castsShadow = NO;
            [_wallShelfNode addChildNode:el];
        }
    }

    SCNMaterial *linenBookMat = [SCNMaterial material];
    linenBookMat.lightingModelName = SCNLightingModelPhysicallyBased;
    linenBookMat.diffuse.contents = [UIColor colorWithRed:0.84 green:0.81 blue:0.74 alpha:1.0];
    linenBookMat.roughness.contents = @(0.88);
    SCNMaterial *oliveBookMat = [SCNMaterial material];
    oliveBookMat.lightingModelName = SCNLightingModelPhysicallyBased;
    oliveBookMat.diffuse.contents = [UIColor colorWithRed:0.31 green:0.37 blue:0.29 alpha:1.0];
    oliveBookMat.roughness.contents = @(0.86);

    SCNBox *book1 = [SCNBox boxWithWidth:0.115 height:0.016 length:0.082 chamferRadius:0.002];
    book1.materials = @[oliveBookMat];
    SCNNode *b1n = [SCNNode nodeWithGeometry:book1];
    b1n.position = SCNVector3Make(0.055f, 0.017f, 0.004f);
    b1n.castsShadow = NO;
    [_wallShelfNode addChildNode:b1n];

    SCNBox *book2 = [SCNBox boxWithWidth:0.104 height:0.013 length:0.074 chamferRadius:0.002];
    book2.materials = @[linenBookMat];
    SCNNode *b2n = [SCNNode nodeWithGeometry:book2];
    b2n.position = SCNVector3Make(0.052f, 0.0315f, 0.006f);
    b2n.eulerAngles = SCNVector3Make(0, 0.06f, 0);
    b2n.castsShadow = NO;
    [_wallShelfNode addChildNode:b2n];

    auto addFramedPrint = ^(float width, float height, SCNVector3 pos, float yawY, NSInteger variant) {
        SCNNode *fg = [SCNNode node];
        fg.position = pos;
        fg.eulerAngles = SCNVector3Make(0, yawY, 0);
        [self->_roomNode addChildNode:fg];

        SCNBox *frameBox = [SCNBox boxWithWidth:width height:height length:0.010 chamferRadius:0.001];
        frameBox.materials = @[bronzeFrameMat];
        SCNNode *fn = [SCNNode nodeWithGeometry:frameBox];
        fn.castsShadow = NO;
        [fg addChildNode:fn];

        SCNPlane *artPlane = [SCNPlane planeWithWidth:width - 0.012f height:height - 0.012f];
        SCNMaterial *artMat = [SCNMaterial material];
        artMat.lightingModelName = SCNLightingModelPhysicallyBased;
        artMat.diffuse.contents = [EBProceduralTextures botanicalWallPrintTextureVariant:variant];
        artMat.roughness.contents = @(0.88);
        artPlane.materials = @[artMat];
        SCNNode *an = [SCNNode nodeWithGeometry:artPlane];
        an.position = SCNVector3Make(0, 0, 0.0055f);
        an.castsShadow = NO;
        [fg addChildNode:an];
    };
    addFramedPrint(0.180f, 0.220f, SCNVector3Make( 0.84f, 0.160f, -0.952f), 0.0f, 0);
    addFramedPrint(0.220f, 0.270f, SCNVector3Make( 0.12f, 0.280f,  1.312f), (float)M_PI, 1);
    addFramedPrint(0.200f, 0.250f, SCNVector3Make( 1.152f, 0.280f, -0.10f), (float)(-M_PI * 0.5), 0);
    addFramedPrint(0.200f, 0.250f, SCNVector3Make(-1.152f, 0.280f,  0.10f), (float)( M_PI * 0.5), 1);

    // 3) Curated Modern Botanical Workbench Vignette (Snug Rear-Left of Hero Bottle on Honed Slate Tray)
    _tablePropsNode = [SCNNode node];
    [_scene.rootNode addChildNode:_tablePropsNode];

    SCNNode *leftProps = [SCNNode node];
    leftProps.position = SCNVector3Make(-0.23f, 0.0f, -0.34f);
    leftProps.eulerAngles = SCNVector3Make(0, 0.26f, 0);
    [_tablePropsNode addChildNode:leftProps];
    addGroundAO(leftProps, 0.22f, 0.0007f);

    SCNBox *trayBox = [SCNBox boxWithWidth:0.165 height:0.007 length:0.095 chamferRadius:0.003];
    trayBox.materials = @[slateTrayMat];
    SCNNode *trayNode = [SCNNode nodeWithGeometry:trayBox];
    trayNode.position = SCNVector3Make(0.020f, 0.0035f, -0.006f);
    trayNode.castsShadow = NO;
    [leftProps addChildNode:trayNode];

    // Designer Lathe-Turned Smoked-Glass & Brushed-Brass Botanical Plant Mister
    {
        SCNNode *mister = [SCNNode node];
        mister.position = SCNVector3Make(-0.026f, 0.007f, 0.002f);
        [leftProps addChildNode:mister];

        std::vector<SCNVector3> glassProf = {
            SCNVector3Make(0.022f, 0.000f, 0.00f),
            SCNVector3Make(0.029f, 0.012f, 0.18f),
            SCNVector3Make(0.030f, 0.034f, 0.52f),
            SCNVector3Make(0.021f, 0.056f, 0.78f),
            SCNVector3Make(0.011f, 0.068f, 0.94f),
            SCNVector3Make(0.011f, 0.074f, 1.00f),
        };
        SCNGeometry *mBodyGeom = [self buildLatheFromRadii:glassProf radialSegs:28 invertWinding:NO];
        mBodyGeom.materials = @[smokedGlassMat];
        SCNNode *mBodyNode = [SCNNode nodeWithGeometry:mBodyGeom];
        mBodyNode.categoryBitMask = kEBLightMaskGlass;
        mBodyNode.renderingOrder = 14;
        mBodyNode.castsShadow = NO;
        [mister addChildNode:mBodyNode];

        std::vector<SCNVector3> pumpProf = {
            SCNVector3Make(0.0115f, 0.072f, 0.00f),
            SCNVector3Make(0.0120f, 0.084f, 0.45f),
            SCNVector3Make(0.0085f, 0.090f, 0.72f),
            SCNVector3Make(0.0072f, 0.098f, 0.90f),
            SCNVector3Make(0.0010f, 0.100f, 1.00f),
        };
        SCNGeometry *pumpGeom = [self buildLatheFromRadii:pumpProf radialSegs:20 invertWinding:NO];
        pumpGeom.materials = @[brassPropMat];
        SCNNode *pumpNode = [SCNNode nodeWithGeometry:pumpGeom];
        pumpNode.castsShadow = NO;
        [mister addChildNode:pumpNode];

        std::vector<SCNVector3> spoutPts = {
            SCNVector3Make(0.006f, 0.088f, 0.0f),
            SCNVector3Make(0.024f, 0.092f, 0.0f),
            SCNVector3Make(0.034f, 0.094f, 0.0f),
        };
        SCNNode *spoutNode = [self buildSmoothRoundedTubeFromPoints:spoutPts filletRadius:0.008f tubeRadius:0.0022f material:brassPropMat];
        spoutNode.castsShadow = NO;
        [mister addChildNode:spoutNode];

        SCNTorus *fingerRing = [SCNTorus torusWithRingRadius:0.0095 pipeRadius:0.0014];
        fingerRing.ringSegmentCount = 20;
        fingerRing.pipeSegmentCount = 8;
        fingerRing.materials = @[brassPropMat];
        SCNNode *ringNode = [SCNNode nodeWithGeometry:fingerRing];
        ringNode.eulerAngles = SCNVector3Make((float)(M_PI * 0.5), 0, 0);
        ringNode.position = SCNVector3Make(-0.017f, 0.082f, 0.0f);
        ringNode.castsShadow = NO;
        [mister addChildNode:ringNode];
    }

    // Companion Mini Cream Stoneware Succulent Dish + Slender Stainless-Steel Terrarium Tweezers
    {
        SCNNode *dish = [SCNNode node];
        dish.position = SCNVector3Make(0.056f, 0.007f, -0.014f);
        [leftProps addChildNode:dish];

        std::vector<SCNVector3> dishProf = {
            SCNVector3Make(0.022f, 0.000f, 0.00f),
            SCNVector3Make(0.030f, 0.012f, 0.40f),
            SCNVector3Make(0.031f, 0.028f, 0.90f),
            SCNVector3Make(0.027f, 0.029f, 1.00f),
        };
        SCNGeometry *dishGeom = [self buildLatheFromRadii:dishProf radialSegs:24 invertWinding:NO];
        dishGeom.materials = @[creamStonewareMat];
        SCNNode *dishNode = [SCNNode nodeWithGeometry:dishGeom];
        dishNode.castsShadow = NO;
        [dish addChildNode:dishNode];

        SCNCylinder *dSoil = [SCNCylinder cylinderWithRadius:0.026 height:0.005];
        dSoil.radialSegmentCount = 18;
        dSoil.materials = @[potSoilMat];
        SCNNode *dsn = [SCNNode nodeWithGeometry:dSoil];
        dsn.position = SCNVector3Make(0, 0.024f, 0);
        dsn.castsShadow = NO;
        [dish addChildNode:dsn];

        SCNGeometry *sPetal = buildCurvedLeafGeom(0.024f, 0.014f, 0.005f, 0.002f, 0.0035f, NO, succulentPropMat);
        for (int p = 0; p < 12; ++p) {
            float tf = (float)p / 11.0f;
            float ya = (float)p * 2.39996f;
            float sc = 1.08f - 0.52f * tf;
            SCNNode *pn = [SCNNode nodeWithGeometry:sPetal];
            pn.position = SCNVector3Make(0, 0.026f + 0.005f * tf, 0);
            pn.scale = SCNVector3Make(sc, sc, sc);
            pn.eulerAngles = SCNVector3Make(-0.14f - 0.72f * tf, ya, 0);
            pn.castsShadow = NO;
            [dish addChildNode:pn];
        }

        // Brushed-steel terrarium aquascaping tweezers resting neatly on the slate tray front edge
        for (int arm = -1; arm <= 1; arm += 2) {
            SCNBox *tweezerArm = [SCNBox boxWithWidth:0.115 height:0.0018 length:0.0032 chamferRadius:0.0005];
            tweezerArm.materials = @[steelToolMat];
            SCNNode *tn = [SCNNode nodeWithGeometry:tweezerArm];
            tn.position = SCNVector3Make(0.024f, 0.009f, 0.028f + arm * 0.0026f);
            tn.eulerAngles = SCNVector3Make(0, -0.05f + arm * 0.032f, 0);
            tn.castsShadow = NO;
            [leftProps addChildNode:tn];
        }
    }

    // NOTE: Removed floating mid-air _foregroundLeafNode slabs; Phase 2 replaces room decor with grounded 3D potted plants.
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
        if (_windowMidMat) { _windowMidMat.diffuse.contents = [EBProceduralTextures windowMidFoliageLayerTextureForLightPos:lightPos]; }
        if (_windowNearMat) { _windowNearMat.diffuse.contents = [EBProceduralTextures windowNearSilhouetteLayerTextureForLightPos:lightPos]; }
        switch (lightPos) {
            case EBLightWindowDirect:
                _sunLightNode.light.color = [UIColor colorWithRed:1.00 green:0.93 blue:0.80 alpha:1.0];
                _sunLightNode.light.intensity = 1160.0;
                _fillLightNode.light.color = [UIColor colorWithRed:0.80 green:0.89 blue:1.00 alpha:1.0];
                _fillLightNode.light.intensity = 250.0;
                _rimLightNode.light.color = [UIColor colorWithRed:1.00 green:0.96 blue:0.86 alpha:1.0];
                _rimLightNode.light.intensity = 390.0;
                _ambientLightNode.light.intensity = 330.0;
                _sunPatchNode.opacity = 0.80;
                _wallSunWashNode.opacity = 0.16;
                _wallMat.multiply.contents = [UIColor colorWithRed:1.00 green:0.99 blue:0.96 alpha:1.0];
                break;
            case EBLightGrowLamp:
                _sunLightNode.light.color = [UIColor colorWithRed:1.00 green:0.96 blue:0.92 alpha:1.0];
                _sunLightNode.light.intensity = 880.0;
                _fillLightNode.light.color = [UIColor colorWithRed:0.74 green:0.82 blue:0.98 alpha:1.0];
                _fillLightNode.light.intensity = 210.0;
                _rimLightNode.light.color = [UIColor colorWithRed:0.92 green:0.95 blue:1.00 alpha:1.0];
                _rimLightNode.light.intensity = 310.0;
                _ambientLightNode.light.intensity = 290.0;
                _sunPatchNode.opacity = 0.12;
                _wallSunWashNode.opacity = 0.0;
                _growLampLightNode.light.intensity = 0.14;
                _growLampBulbMat.emission.intensity = 0.78;
                _wallMat.multiply.contents = [UIColor colorWithRed:0.92 green:0.94 blue:0.99 alpha:1.0];
                break;
            case EBLightShaded:
                _sunLightNode.light.color = [UIColor colorWithRed:0.88 green:0.93 blue:0.99 alpha:1.0];
                _sunLightNode.light.intensity = 680.0;
                _fillLightNode.light.color = [UIColor colorWithRed:0.84 green:0.90 blue:0.98 alpha:1.0];
                _fillLightNode.light.intensity = 240.0;
                _rimLightNode.light.color = [UIColor colorWithRed:0.90 green:0.95 blue:1.00 alpha:1.0];
                _rimLightNode.light.intensity = 260.0;
                _ambientLightNode.light.intensity = 300.0;
                _sunPatchNode.opacity = 0.08;
                _wallSunWashNode.opacity = 0.0;
                _wallMat.multiply.contents = [UIColor colorWithRed:0.91 green:0.93 blue:0.97 alpha:1.0];
                break;
            default:
                _sunLightNode.light.color = [UIColor colorWithRed:1.00 green:0.96 blue:0.88 alpha:1.0];
                _sunLightNode.light.intensity = MAX(840.0, MIN(1060.0, umol * 7.8));
                _fillLightNode.light.color = [UIColor colorWithRed:0.82 green:0.90 blue:1.00 alpha:1.0];
                _fillLightNode.light.intensity = 230.0;
                _rimLightNode.light.color = [UIColor colorWithRed:1.00 green:0.98 blue:0.92 alpha:1.0];
                _rimLightNode.light.intensity = 340.0;
                _ambientLightNode.light.intensity = 310.0;
                _sunPatchNode.opacity = 0.52;
                _wallSunWashNode.opacity = 0.10;
                _wallMat.multiply.contents = [UIColor colorWithRed:0.99 green:0.98 blue:0.97 alpha:1.0];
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

    // Sweep 12-gon circular ring with twist-free parallel transport frames
    const int segs = 12;
    std::vector<SCNVector3> verts, norms;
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

        for (int s = 0; s <= segs; ++s) {
            float ang = (float)(2.0 * M_PI * s / segs);
            float ca = cosf(ang), sa = sinf(ang);
            SCNVector3 radial = EBVAdd(EBVMul(nAxis, ca), EBVMul(bAxis, sa));
            verts.push_back(EBVAdd(path[i], EBVMul(radial, tubeR)));
            norms.push_back(radial);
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
    SCNGeometryElement *elem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:indices.data()
                                                                                         length:indices.size() * sizeof(int32_t)]
                                                             primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                            primitiveCount:indices.size() / 3
                                                             bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *geom = [SCNGeometry geometryWithSources:@[vSrc, nSrc] elements:@[elem]];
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
