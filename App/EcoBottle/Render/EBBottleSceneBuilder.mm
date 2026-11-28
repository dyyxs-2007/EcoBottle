#import "EBBottleSceneBuilder.h"
#import "EBProceduralTextures.h"
#import "EBShaderModifiers.h"
#include <math.h>
#include <vector>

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
    SCNNode *_rimLightNode;
    SCNNode *_contactShadowNode;
    SCNNode *_selectionRingNode;
    NSMutableArray<EBPlantNode *> *_mutablePlants;
    NSInteger _bottleShape;
    float _tapShake;
    float _lastDropletPhase;
}

+ (float)innerRadiusForNormalizedY:(float)t shape:(NSInteger)shape baseRadius:(float)rIn {
    t = fmaxf(0.0f, fminf(1.0f, t));
    if (shape == 0) {
        if (t < 0.06f) {
            float u = t / 0.06f;
            float s = sinf(u * (float)M_PI * 0.5f);
            return rIn * (0.48f + 0.12f * s);
        }
        if (t > 0.87f) {
            return rIn * 0.36f;
        }
        if (t > 0.72f) {
            float u = (t - 0.72f) / 0.15f;
            float s = u * u * (3.0f - 2.0f * u);
            float rShoulder = rIn * 0.82f;
            return rShoulder + (rIn * 0.36f - rShoulder) * s;
        }
        float dy = (t - 0.42f) / 0.46f;
        float arc = sqrtf(fmaxf(0.28f, 1.0f - dy * dy));
        return rIn * (0.36f + 0.67f * arc);
    } else if (shape == 2) {
        float rNeck = rIn * 0.27f;
        if (t < 0.07f) {
            float u = t / 0.07f;
            float s = sinf(u * (float)M_PI * 0.5f);
            return rIn * (0.74f + 0.25f * s);
        } else if (t < 0.32f) {
            float u = (t - 0.07f) / 0.25f;
            float swell = sinf(u * (float)M_PI);
            return rIn * (0.99f + 0.05f * swell);
        } else if (t <= 0.76f) {
            float u = (t - 0.32f) / 0.44f;
            float s = u * u * (3.0f - 2.0f * u);
            return rIn * 0.99f + (rNeck - rIn * 0.99f) * s;
        } else if (t <= 0.96f) {
            return rNeck;
        } else {
            float u = (t - 0.96f) / 0.04f;
            return rNeck + rIn * 0.035f * (u * u);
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
            float s = u * u * (3.0f - 2.0f * u);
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
    self = [super init];
    if (self) {
        _scene = [SCNScene scene];
        UIColor *studioBg = [UIColor colorWithRed:0.957 green:0.937 blue:0.902 alpha:1.0];
        _scene.background.contents = studioBg;
        _scene.fogStartDistance = 0.0;
        _scene.fogEndDistance = 0.0;
        _scene.lightingEnvironment.contents = [EBProceduralTextures indoorEnvironmentTexture];
        _scene.lightingEnvironment.intensity = 1.15;

        [self updateDimensionsForConfig:config];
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
        hCM = 2.95 * rCM;
    }
    _bottleInnerRadiusM = (float)(rCM * 0.01);
    _bottleHeightM = (float)(hCM * 0.01);
}

- (void)rebuildBottleContentsWithConfig:(EBBottleConfig *)config {
    [SCNTransaction begin];
    [SCNTransaction setDisableActions:YES];
    [_bottleRootNode removeFromParentNode];
    [self updateDimensionsForConfig:config];
    [self updateContactShadowSize];
    [self buildBottleAndContentsWithConfig:config];
    [self setLightingForZonePosition:(EBLightPosition)config.lightPos intensityUmol:config.lightIntensityUmol];
    [SCNTransaction commit];
}

- (void)buildDeskAndLights {
    SCNCylinder *desk = [SCNCylinder cylinderWithRadius:2.60 height:0.02];
    desk.radialSegmentCount = 64;
    SCNMaterial *deskMat = [SCNMaterial material];
    deskMat.lightingModelName = SCNLightingModelPhysicallyBased;
    deskMat.diffuse.contents = [EBProceduralTextures woodDeskTexture];
    deskMat.diffuse.contentsTransform = SCNMatrix4MakeScale(6.0f, 6.0f, 1.0f);
    deskMat.diffuse.wrapS = SCNWrapModeRepeat;
    deskMat.diffuse.wrapT = SCNWrapModeRepeat;
    deskMat.normal.contents = [EBProceduralTextures woodDeskNormalTexture];
    deskMat.normal.contentsTransform = SCNMatrix4MakeScale(6.0f, 6.0f, 1.0f);
    deskMat.normal.wrapS = SCNWrapModeRepeat;
    deskMat.normal.wrapT = SCNWrapModeRepeat;
    deskMat.normal.intensity = 0.20;
    deskMat.roughness.contents = @(0.62);
    desk.materials = @[deskMat];

    SCNNode *deskNode = [SCNNode nodeWithGeometry:desk];
    deskNode.position = SCNVector3Make(0, -0.01f, 0.0f);
    [_scene.rootNode addChildNode:deskNode];

    // Full 360-degree seamless studio backdrop dome eliminating white/gray horizon splits from every orbit angle
    std::vector<SCNVector3> domeVerts, domeNorms;
    std::vector<CGPoint> domeUVs;
    std::vector<int32_t> domeIdx;
    const int domeSegs = 48;
    const float domeR = 2.55f;
    const float yBot = -0.02f;
    const float yTop = 3.20f;
    for (int s = 0; s <= domeSegs; ++s) {
        float u = (float)s / domeSegs;
        float ang = (float)(2.0 * M_PI * u);
        float ca = cosf(ang), sa = sinf(ang);
        SCNVector3 inward = SCNVector3Make(-ca, 0.0f, -sa);
        domeVerts.push_back(SCNVector3Make(domeR * ca, yBot, domeR * sa));
        domeVerts.push_back(SCNVector3Make(domeR * ca, yTop, domeR * sa));
        domeNorms.push_back(inward);
        domeNorms.push_back(inward);
        domeUVs.push_back(CGPointMake(u, 1.0));
        domeUVs.push_back(CGPointMake(u, 0.0));
    }
    for (int s = 0; s < domeSegs; ++s) {
        int32_t a = s * 2, b = a + 1, c = a + 2, d = a + 3;
        domeIdx.push_back(a); domeIdx.push_back(d); domeIdx.push_back(b);
        domeIdx.push_back(a); domeIdx.push_back(c); domeIdx.push_back(d);
    }
    SCNGeometrySource *dvSrc = [SCNGeometrySource geometrySourceWithVertices:domeVerts.data() count:domeVerts.size()];
    SCNGeometrySource *dnSrc = [SCNGeometrySource geometrySourceWithNormals:domeNorms.data() count:domeNorms.size()];
    SCNGeometrySource *duSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:domeUVs.data() count:domeUVs.size()];
    SCNGeometryElement *deElem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:domeIdx.data() length:domeIdx.size() * sizeof(int32_t)]
                                                               primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                              primitiveCount:domeIdx.size() / 3
                                                               bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *domeGeom = [SCNGeometry geometryWithSources:@[dvSrc, dnSrc, duSrc] elements:@[deElem]];

    UIGraphicsImageRenderer *gradRenderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(2, 256)];
    UIImage *domeTex = [gradRenderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        NSArray *colors = @[
            (id)[UIColor colorWithRed:0.957 green:0.937 blue:0.902 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.953 green:0.929 blue:0.890 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.937 green:0.910 blue:0.863 alpha:1.0].CGColor,
        ];
        CGFloat locs[] = {0.0, 0.72, 1.0};
        CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, locs);
        CGContextDrawLinearGradient(ctx.CGContext, grad, CGPointMake(0, 0), CGPointMake(0, 256), 0);
        CGGradientRelease(grad);
        CGColorSpaceRelease(cs);
    }];

    SCNMaterial *domeMat = [SCNMaterial material];
    domeMat.lightingModelName = SCNLightingModelConstant;
    domeMat.diffuse.contents = domeTex;
    domeMat.diffuse.wrapT = SCNWrapModeClamp;
    domeMat.doubleSided = YES;
    domeGeom.materials = @[domeMat];
    SCNNode *domeNode = [SCNNode nodeWithGeometry:domeGeom];
    domeNode.castsShadow = NO;
    [_scene.rootNode addChildNode:domeNode];

    SCNPlane *shadowPlane = [SCNPlane planeWithWidth:1.0 height:1.0];
    SCNMaterial *sMat = [SCNMaterial material];
    sMat.diffuse.contents = [EBProceduralTextures contactShadowTexture];
    sMat.blendMode = SCNBlendModeAlpha;
    sMat.transparencyMode = SCNTransparencyModeAOne;
    sMat.writesToDepthBuffer = NO;
    sMat.lightingModelName = SCNLightingModelConstant;
    shadowPlane.materials = @[sMat];
    _contactShadowNode = [SCNNode nodeWithGeometry:shadowPlane];
    _contactShadowNode.eulerAngles = SCNVector3Make((float)(-M_PI * 0.5), 0, 0);
    _contactShadowNode.position = SCNVector3Make(0, 0.0004f, 0);
    _contactShadowNode.renderingOrder = 5;
    [_scene.rootNode addChildNode:_contactShadowNode];
    [self updateContactShadowSize];

    _sunLightNode = [SCNNode node];
    _sunLightNode.light = [SCNLight light];
    _sunLightNode.light.type = SCNLightTypeDirectional;
    _sunLightNode.light.castsShadow = YES;
    _sunLightNode.light.shadowSampleCount = 8;
    _sunLightNode.light.shadowRadius = 7.0;
    _sunLightNode.light.shadowMapSize = CGSizeMake(1024, 1024);
    _sunLightNode.light.shadowColor = [UIColor colorWithRed:0.22 green:0.20 blue:0.18 alpha:0.24];
    _sunLightNode.light.intensity = 780.0;
    _sunLightNode.position = SCNVector3Make(-0.34f, 0.46f, 0.30f);
    [_sunLightNode lookAt:SCNVector3Make(0, _bottleHeightM * 0.45f, 0)];
    [_scene.rootNode addChildNode:_sunLightNode];

    _rimLightNode = [SCNNode node];
    _rimLightNode.light = [SCNLight light];
    _rimLightNode.light.type = SCNLightTypeDirectional;
    _rimLightNode.light.color = [UIColor colorWithRed:0.93 green:0.97 blue:1.0 alpha:1.0];
    _rimLightNode.light.intensity = 240.0;
    _rimLightNode.position = SCNVector3Make(0.42f, 0.35f, -0.35f);
    [_rimLightNode lookAt:SCNVector3Make(0, _bottleHeightM * 0.5f, 0)];
    [_scene.rootNode addChildNode:_rimLightNode];

    _ambientLightNode = [SCNNode node];
    _ambientLightNode.light = [SCNLight light];
    _ambientLightNode.light.type = SCNLightTypeAmbient;
    _ambientLightNode.light.color = [UIColor colorWithRed:1.0 green:0.99 blue:0.97 alpha:1.0];
    _ambientLightNode.light.intensity = 320.0;
    [_scene.rootNode addChildNode:_ambientLightNode];
}

- (void)updateContactShadowSize {
    float rBase = [self innerRadiusAtY:0.0f];
    float d = MAX(rBase, _bottleInnerRadiusM * 0.78f) * 2.55f;
    _contactShadowNode.scale = SCNVector3Make(d, d, 1.0f);
}

- (void)setLightingForZonePosition:(EBLightPosition)lightPos intensityUmol:(double)umol {
    switch (lightPos) {
        case EBLightWindowDirect:
            _sunLightNode.light.color = [UIColor colorWithRed:1.0 green:0.95 blue:0.84 alpha:1.0];
            _sunLightNode.light.intensity = 1080.0;
            _ambientLightNode.light.intensity = 440.0;
            break;
        case EBLightGrowLamp:
            _sunLightNode.light.color = [UIColor colorWithRed:0.99 green:0.97 blue:1.00 alpha:1.0];
            _sunLightNode.light.intensity = 900.0;
            _ambientLightNode.light.intensity = 380.0;
            break;
        case EBLightShaded:
            _sunLightNode.light.color = [UIColor colorWithRed:0.88 green:0.92 blue:0.98 alpha:1.0];
            _sunLightNode.light.intensity = 580.0;
            _ambientLightNode.light.intensity = 340.0;
            break;
        default:
            _sunLightNode.light.color = [UIColor colorWithRed:1.0 green:0.98 blue:0.94 alpha:1.0];
            _sunLightNode.light.intensity = MAX(780.0, MIN(1050.0, umol * 7.8));
            _ambientLightNode.light.intensity = 420.0;
            break;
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

- (SCNGeometry *)buildOuterGlassGeometryWithWallM:(float)wallM shape:(NSInteger)shape {
    const int profileSteps = 72;
    const int startIdx = 3;
    std::vector<SCNVector3> ringPts;
    float rFloor = [EBBottleSceneBuilder innerRadiusForNormalizedY:0.0f shape:shape baseRadius:_bottleInnerRadiusM] * 0.74f;
    float startT = (float)startIdx / profileSteps;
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
        float t = (float)i / profileSteps;
        float r = [EBBottleSceneBuilder innerRadiusForNormalizedY:t shape:shape baseRadius:_bottleInnerRadiusM];
        ringPts.push_back(SCNVector3Make(r + wallM, t * _bottleHeightM, t));
    }
    return [self buildLatheFromRadii:ringPts radialSegs:84 invertWinding:NO];
}

- (SCNGeometry *)buildInnerGlassGeometryWithShape:(NSInteger)shape {
    const int profileSteps = 72;
    const int startIdx = 5;
    std::vector<SCNVector3> ringPts;
    float rFloor = [EBBottleSceneBuilder innerRadiusForNormalizedY:0.05f shape:shape baseRadius:_bottleInnerRadiusM] * 0.74f;
    float innerFloorY = 0.0082f;
    float startT = (float)startIdx / profileSteps;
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
        float t = (float)i / profileSteps;
        float r = [EBBottleSceneBuilder innerRadiusForNormalizedY:t shape:shape baseRadius:_bottleInnerRadiusM];
        ringPts.push_back(SCNVector3Make(r, t * _bottleHeightM, t));
    }
    return [self buildLatheFromRadii:ringPts radialSegs:84 invertWinding:YES];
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
    mat.metalness.contents = @(0.03);
    mat.roughness.contents = @(0.028);
    mat.fresnelExponent = 3.4;
    mat.writesToDepthBuffer = NO;
    mat.shaderModifiers = [EBShaderModifiers crystalGlassModifiers];
    return mat;
}

- (void)buildClosureForShape:(NSInteger)shape wallM:(float)wallM {
    float rRim = [self innerRadiusAtY:_bottleHeightM] + wallM;

    if (shape == 1) {
        // Authentic Bail-Wire Clear Glass Clamp Lid (透明玻璃卡扣密封盖 + 圆润抛光不锈钢丝)
        float gasketY = _bottleHeightM + wallM * 0.65f;
        SCNTorus *gasket = [SCNTorus torusWithRingRadius:rRim - wallM * 0.40f pipeRadius:wallM * 0.62f];
        gasket.ringSegmentCount = 72;
        gasket.pipeSegmentCount = 16;
        SCNMaterial *gasketMat = [SCNMaterial material];
        gasketMat.lightingModelName = SCNLightingModelPhysicallyBased;
        gasketMat.diffuse.contents = [UIColor colorWithRed:0.98 green:0.98 blue:0.96 alpha:1.0];
        gasketMat.roughness.contents = @(0.48);
        gasketMat.transparency = 0.88;
        gasket.materials = @[gasketMat];
        SCNNode *gasketNode = [SCNNode nodeWithGeometry:gasket];
        gasketNode.position = SCNVector3Make(0, gasketY, 0);
        [_bottleRootNode addChildNode:gasketNode];

        // Double-walled thin clear crystal glass domed lid
        float lidBaseY = gasketY + wallM * 0.45f;
        float lidH = 0.011f;
        std::vector<SCNVector3> lidProf;
        for (int i = 0; i <= 18; ++i) {
            float u = (float)i / 18.0f;
            float r = (rRim + wallM * 0.55f) * cosf(u * (float)M_PI * 0.495f);
            float y = lidBaseY + lidH * sinf(u * (float)M_PI * 0.5f);
            lidProf.push_back(SCNVector3Make(fmaxf(0.0005f, r), y, u));
        }
        SCNGeometry *lidGeom = [self buildLatheFromRadii:lidProf radialSegs:72 invertWinding:NO];
        SCNMaterial *lidGlassMat = [self createClearCrystalGlassMaterial];
        lidGeom.materials = @[lidGlassMat];
        SCNNode *lidNode = [SCNNode nodeWithGeometry:lidGeom];
        lidNode.renderingOrder = 22;
        lidNode.castsShadow = NO;
        [_bottleRootNode addChildNode:lidNode];

        // Lid edge bevel glass ring for crisp light refraction around clamp lid rim
        SCNTorus *lidBevel = [SCNTorus torusWithRingRadius:rRim + wallM * 0.45f pipeRadius:wallM * 0.45f];
        lidBevel.ringSegmentCount = 72;
        lidBevel.pipeSegmentCount = 16;
        lidBevel.materials = @[lidGlassMat];
        SCNNode *bevelNode = [SCNNode nodeWithGeometry:lidBevel];
        bevelNode.position = SCNVector3Make(0, lidBaseY + 0.0006f, 0);
        bevelNode.renderingOrder = 23;
        [_bottleRootNode addChildNode:bevelNode];

        // Gleaming Brushed Satin Stainless Steel Wire Clasp with rounded smooth filleted bends
        SCNMaterial *steelMat = [SCNMaterial material];
        steelMat.lightingModelName = SCNLightingModelPhysicallyBased;
        steelMat.diffuse.contents = [UIColor colorWithRed:0.91 green:0.92 blue:0.94 alpha:1.0];
        steelMat.metalness.contents = @(0.72);
        steelMat.roughness.contents = @(0.24);

        float wireR = 0.0012f;
        float collarY = _bottleHeightM - 0.0085f;
        SCNTorus *collar = [SCNTorus torusWithRingRadius:rRim + wireR * 1.1f pipeRadius:wireR];
        collar.ringSegmentCount = 72;
        collar.pipeSegmentCount = 16;
        collar.materials = @[steelMat];
        SCNNode *collarNode = [SCNNode nodeWithGeometry:collar];
        collarNode.position = SCNVector3Make(0, collarY, 0);
        [_bottleRootNode addChildNode:collarNode];

        // Side pivot hinge barrels (-X and +X)
        for (int side = -1; side <= 1; side += 2) {
            SCNCylinder *hinge = [SCNCylinder cylinderWithRadius:wireR * 1.45f height:0.0045];
            hinge.radialSegmentCount = 12;
            hinge.materials = @[steelMat];
            SCNNode *hn = [SCNNode nodeWithGeometry:hinge];
            hn.position = SCNVector3Make(side * (rRim + wireR * 1.4f), collarY, 0);
            hn.eulerAngles = SCNVector3Make((float)(M_PI * 0.5), 0, 0);
            [_bottleRootNode addChildNode:hn];
        }

        // Smooth continuous arched bail wire arching softly over glass lid
        float rSpan = rRim + wireR * 2.0f;
        std::vector<SCNVector3> bailPts;
        bailPts.push_back(SCNVector3Make(-rSpan, collarY, 0.0f));
        bailPts.push_back(SCNVector3Make(-rSpan * 1.03f, lidBaseY + 0.003f, 0.0f));
        for (int i = 0; i <= 16; ++i) {
            float u = (float)i / 16.0f;
            float ang = (float)M_PI * (1.0f - u);
            float x = rSpan * cosf(ang) * 0.94f;
            float y = lidBaseY + 0.003f + (lidH + 0.003f) * sinf(ang);
            bailPts.push_back(SCNVector3Make(x, y, 0.0f));
        }
        bailPts.push_back(SCNVector3Make(rSpan * 1.03f, lidBaseY + 0.003f, 0.0f));
        bailPts.push_back(SCNVector3Make(rSpan, collarY, 0.0f));
        [_bottleRootNode addChildNode:[self buildSmoothRoundedTubeFromPoints:bailPts
                                                                filletRadius:0.0045f
                                                                  tubeRadius:wireR
                                                                    material:steelMat]];

        // Smooth rounded U-shaped front buckle latch (+Z) + twin tension link struts connecting lid rim
        float latchW = rRim * 0.27f;
        float zFront = rRim + wireR * 1.8f;
        float shoulderZ = [self innerRadiusAtY:collarY - 0.019f] + wallM + wireR * 3.2f;
        std::vector<SCNVector3> latchPts = {
            SCNVector3Make(-latchW, collarY, zFront),
            SCNVector3Make(-latchW * 1.08f, collarY - 0.015f, shoulderZ),
            SCNVector3Make(-latchW * 0.65f, collarY - 0.023f, shoulderZ + 0.002f),
            SCNVector3Make(latchW * 0.65f, collarY - 0.023f, shoulderZ + 0.002f),
            SCNVector3Make(latchW * 1.08f, collarY - 0.015f, shoulderZ),
            SCNVector3Make(latchW, collarY, zFront),
        };
        [_bottleRootNode addChildNode:[self buildSmoothRoundedTubeFromPoints:latchPts
                                                                filletRadius:0.0052f
                                                                  tubeRadius:wireR * 0.96f
                                                                    material:steelMat]];

        // Authentic Kilner double-link front tension clasp bridging glass lid bezel down to flip-latch
        float linkW = latchW * 0.72f;
        float lidFrontZ = rRim + wallM * 0.55f + wireR * 0.8f;
        std::vector<SCNVector3> tensionPts = {
            SCNVector3Make(-linkW, collarY - 0.006f, zFront + 0.0012f),
            SCNVector3Make(-linkW, lidBaseY + 0.002f, lidFrontZ),
            SCNVector3Make(linkW, lidBaseY + 0.002f, lidFrontZ),
            SCNVector3Make(linkW, collarY - 0.006f, zFront + 0.0012f),
        };
        [_bottleRootNode addChildNode:[self buildSmoothRoundedTubeFromPoints:tensionPts
                                                                filletRadius:0.0028f
                                                                  tubeRadius:wireR * 0.84f
                                                                    material:steelMat]];
    } else if (shape == 2) {
        float rInNeck = [self innerRadiusAtY:_bottleHeightM * 0.92f];
        SCNMaterial *woodMat = [SCNMaterial material];
        woodMat.lightingModelName = SCNLightingModelPhysicallyBased;
        woodMat.diffuse.contents = [EBProceduralTextures corkDiffuseTexture];
        woodMat.normal.contents = [EBProceduralTextures corkNormalTexture];
        woodMat.normal.intensity = 0.65;
        woodMat.roughness.contents = @(0.68);

        SCNCone *plug = [SCNCone coneWithTopRadius:rInNeck * 1.04f bottomRadius:rInNeck * 0.86f height:0.018];
        plug.radialSegmentCount = 32;
        plug.materials = @[woodMat];
        SCNNode *plugNode = [SCNNode nodeWithGeometry:plug];
        plugNode.position = SCNVector3Make(0, _bottleHeightM - 0.003f, 0);
        [_bottleRootNode addChildNode:plugNode];

        SCNSphere *finial = [SCNSphere sphereWithRadius:rInNeck * 1.24f];
        finial.segmentCount = 24;
        finial.materials = @[woodMat];
        SCNNode *finialNode = [SCNNode nodeWithGeometry:finial];
        finialNode.scale = SCNVector3Make(1.0f, 0.86f, 1.0f);
        finialNode.position = SCNVector3Make(0, _bottleHeightM + 0.012f, 0);
        [_bottleRootNode addChildNode:finialNode];
    } else {
        float rInNeck = [self innerRadiusAtY:_bottleHeightM * 0.94f];
        SCNMaterial *woodMat = [SCNMaterial material];
        woodMat.lightingModelName = SCNLightingModelPhysicallyBased;
        woodMat.diffuse.contents = [EBProceduralTextures corkDiffuseTexture];
        woodMat.normal.contents = [EBProceduralTextures corkNormalTexture];
        woodMat.normal.intensity = 0.65;
        woodMat.roughness.contents = @(0.66);

        SCNCone *plug = [SCNCone coneWithTopRadius:rInNeck * 1.12f bottomRadius:rInNeck * 0.94f height:0.016];
        plug.radialSegmentCount = 36;
        plug.materials = @[woodMat];
        SCNNode *plugNode = [SCNNode nodeWithGeometry:plug];
        plugNode.position = SCNVector3Make(0, _bottleHeightM - 0.001f, 0);
        [_bottleRootNode addChildNode:plugNode];

        SCNCylinder *capDisc = [SCNCylinder cylinderWithRadius:rRim * 1.03f height:0.009];
        capDisc.radialSegmentCount = 40;
        capDisc.materials = @[woodMat];
        SCNNode *capNode = [SCNNode nodeWithGeometry:capDisc];
        capNode.position = SCNVector3Make(0, _bottleHeightM + 0.007f, 0);
        [_bottleRootNode addChildNode:capNode];
    }
}

- (void)buildBottleAndContentsWithConfig:(EBBottleConfig *)config {
    _bottleRootNode = [SCNNode node];
    _bottleRootNode.name = @"bottle_root";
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
                                            avoidXZPoints:avoidPts];
    [_bottleRootNode addChildNode:_soilNode.rootNode];

    float rSoil = [self innerRadiusAtY:_soilNode.soilTopY] - 0.003f;
    float maxPlantSpreadR = fmaxf(0.010f, rSoil * 0.68f);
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

    _mutablePlants = [NSMutableArray array];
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
                                                                             leafGC:MAX(0.18, pl.initLeafGC)
                                                                             stemGC:MAX(0.06, pl.initStemGC)
                                                                           heightCM:MAX(1.5, pl.initHeightCM)
                                                                     canopyRadiusCM:MAX(1.6, pl.initCanopyRadiusCM)
                                                                             health:1.0
                                                                        waterStress:0.0
                                                                     interceptedPAR:110.0];
        [pNode updateWithVisualState:initState lightDirection:SCNVector3Make(0.3f, 0.9f, 0.25f) criticalSlowingIndex:0.0];
        [_bottleRootNode addChildNode:pNode.rootNode];
        [_mutablePlants addObject:pNode];
    }
    _plantNodes = [_mutablePlants copy];

    _springtailSystem = [[EBSpringtailSystem alloc] initWithRadiusM:rSoil * 0.92f
                                                           surfaceY:_soilNode.soilTopY];
    [_bottleRootNode addChildNode:_springtailSystem.rootNode];

    float wallM = (float)(MAX(2.6, config.glassThicknessMM) * 0.001);
    [self buildClosureForShape:config.bottleShape wallM:wallM];

    // True Double-Walled Blown Glass:
    // 1) Inner Cavity Glass Wall (rendered at order 17 cleanly separating glass thickness)
    SCNGeometry *innerGlassGeom = [self buildInnerGlassGeometryWithShape:config.bottleShape];
    SCNMaterial *innerGlassMat = [self createClearCrystalGlassMaterial];
    innerGlassMat.cullMode = SCNCullModeBack;
    innerGlassGeom.materials = @[innerGlassMat];
    SCNNode *innerGlassNode = [SCNNode nodeWithGeometry:innerGlassGeom];
    innerGlassNode.name = @"bottle_inner_glass";
    innerGlassNode.renderingOrder = 17;
    innerGlassNode.castsShadow = NO;
    [_bottleRootNode addChildNode:innerGlassNode];

    // 2) Crystal-clear glass mouth lip ring bridging inner & outer walls seamlessly
    float neckR = [self innerRadiusAtY:_bottleHeightM] + wallM * 0.55f;
    SCNTorus *lip = [SCNTorus torusWithRingRadius:neckR pipeRadius:wallM * 0.65f];
    lip.ringSegmentCount = 72;
    lip.pipeSegmentCount = 16;
    SCNMaterial *lipMat = [self createClearCrystalGlassMaterial];
    lip.materials = @[lipMat];
    SCNNode *lipNode = [SCNNode nodeWithGeometry:lip];
    lipNode.position = SCNVector3Make(0, _bottleHeightM, 0);
    lipNode.renderingOrder = 21;
    lipNode.castsShadow = NO;
    [_bottleRootNode addChildNode:lipNode];

    // 3) Outer Glass Shell with crystal optical refraction & condensation shader
    SCNGeometry *glassGeom = [self buildOuterGlassGeometryWithWallM:wallM shape:config.bottleShape];
    _glassMaterial = [SCNMaterial material];
    _glassMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    _glassMaterial.transparencyMode = SCNTransparencyModeAOne;
    _glassMaterial.transparency = 0.99;
    _glassMaterial.blendMode = SCNBlendModeAlpha;
    _glassMaterial.diffuse.contents = [UIColor colorWithRed:0.99 green:0.995 blue:1.0 alpha:1.0];
    _glassMaterial.metalness.contents = @(0.03);
    _glassMaterial.roughness.contents = @(0.028);
    _glassMaterial.fresnelExponent = 3.4;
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
    [node refreshBoundaryConstraints];
    _selectionRingNode.position = SCNVector3Make(px, surfaceY + 0.0025f, pz);
    _selectionRingNode.hidden = NO;
}

- (void)applyVisualState:(EBVisualState *)state moldTexture:(UIImage *)moldTexture deltaTime:(NSTimeInterval)dt {
    _sunLightNode.light.color = state.sunColor;
    _sunLightNode.light.intensity = state.sunIntensity;
    SCNVector3 d = state.lightDirection;
    _sunLightNode.position = SCNVector3Make(d.x * 0.6f, fmaxf(0.12f, d.y * 0.6f), d.z * 0.6f);
    [_sunLightNode lookAt:SCNVector3Make(0, _bottleHeightM * 0.45f, 0)];
    _ambientLightNode.light.intensity = state.ambientIntensity;

    if (_tapShake > 0.001f && dt > 0.0) {
        _tapShake *= expf(-(float)dt * 3.5f);
    }
    _lastDropletPhase = (float)state.dropletSlidePhase;

    [_glassMaterial setValue:@((float)state.condensationDensity) forKey:@"eb_condensation"];
    [_glassMaterial setValue:@(_lastDropletPhase) forKey:@"eb_dropletPhase"];
    [_glassMaterial setValue:@(_tapShake) forKey:@"eb_tapShake"];
    [_glassMaterial setValue:@((float)state.fogOscillationAmp) forKey:@"eb_fogOsc"];

    [_soilNode updateWithVisualState:state moldTexture:moldTexture];
    [_springtailSystem updateWithSpringtailCount:state.springtailCount deltaTime:dt];

    for (NSUInteger i = 0; i < _mutablePlants.count && i < state.plants.count; ++i) {
        [_mutablePlants[i] updateWithVisualState:state.plants[i]
                                  lightDirection:state.lightDirection
                            criticalSlowingIndex:state.criticalSlowingIndex];
    }
}

- (void)triggerGlassTapImpulse {
    _tapShake = 1.0f;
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
