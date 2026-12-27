#import "EBSpringtailSystem.h"
#include <math.h>
#include <stdint.h>

static const NSUInteger kMaxSpringtailInstances = 24;
static const NSUInteger kMaxIsopodInstances = 10;
static const NSUInteger kMaxSnailInstances = 10;
static const NSUInteger kMaxPredatorInstances = 6;
static const NSUInteger kMaxFaunaAnchors = 16;

@implementation EBSpringtailSystem {
    float _radius;
    float _surfaceY;
    float (^_heightAtXZ)(float x, float z);
    SCNVector4 _anchors[kMaxFaunaAnchors];
    NSUInteger _anchorCount;
    SCNVector4 _wallCavs[kMaxFaunaAnchors];
    NSUInteger _wallCavCount;

    NSMutableArray<SCNNode *> *_springtailNodes;
    NSMutableArray<SCNNode *> *_isopodNodes;
    NSMutableArray<SCNNode *> *_snailNodes;
    NSMutableArray<SCNNode *> *_predatorNodes;
    float _spAngles[kMaxSpringtailInstances];
    float _spRadii[kMaxSpringtailInstances];
    float _spHeadings[kMaxSpringtailInstances];
    float _spHopCooldown[kMaxSpringtailInstances];
    float _spHopProgress[kMaxSpringtailInstances];
    BOOL _spIsCavityDweller[kMaxSpringtailInstances];
    float _spCavU[kMaxSpringtailInstances];
    float _spCavV[kMaxSpringtailInstances];
    float _spCavHeading[kMaxSpringtailInstances];

    float _isoAngles[kMaxIsopodInstances];
    float _isoRadii[kMaxIsopodInstances];
    float _isoHeadings[kMaxIsopodInstances];
    float _isoPauseTimer[kMaxIsopodInstances];
    float _isoMoveTimer[kMaxIsopodInstances];

    float _snailAngles[kMaxSnailInstances];
    float _snailRadii[kMaxSnailInstances];
    float _snailHeadings[kMaxSnailInstances];

    float _predAngles[kMaxPredatorInstances];
    float _predRadii[kMaxPredatorInstances];
    float _predHeadings[kMaxPredatorInstances];
    float _predPauseTimer[kMaxPredatorInstances];
    float _predMoveTimer[kMaxPredatorInstances];
    uint32_t _rngState;
}

- (instancetype)initWithRadiusM:(float)radiusM surfaceY:(float)surfaceY {
    return [self initWithRadiusM:radiusM
                        surfaceY:surfaceY
                      heightAtXZ:nil
                hardscapeAnchors:nil
                    wallCavities:nil
                      visualSeed:0x51A7BEEFu];
}

- (instancetype)initWithRadiusM:(float)radiusM
                       surfaceY:(float)surfaceY
                     heightAtXZ:(float (^)(float x, float z))heightAtXZ
               hardscapeAnchors:(NSArray<NSValue *> *)hardscapeAnchors
                   wallCavities:(NSArray<NSValue *> *)wallCavities
                     visualSeed:(uint32_t)visualSeed {
    self = [super init];
    if (self) {
        _radius = radiusM * 0.85f;
        _surfaceY = surfaceY + 0.0011f;
        _heightAtXZ = [heightAtXZ copy];
        _anchorCount = 0;
        for (NSValue *v in hardscapeAnchors) {
            if (_anchorCount >= kMaxFaunaAnchors) { break; }
            _anchors[_anchorCount++] = v.SCNVector4Value;
        }
        _wallCavCount = 0;
        for (NSValue *v in wallCavities) {
            if (_wallCavCount >= kMaxFaunaAnchors) { break; }
            _wallCavs[_wallCavCount++] = v.SCNVector4Value;
        }

        _rootNode = [SCNNode node];
        _rootNode.name = @"springtails_root";
        _springtailNodes = [NSMutableArray arrayWithCapacity:kMaxSpringtailInstances];
        _isopodNodes = [NSMutableArray arrayWithCapacity:kMaxIsopodInstances];
        _snailNodes = [NSMutableArray arrayWithCapacity:kMaxSnailInstances];
        _predatorNodes = [NSMutableArray arrayWithCapacity:kMaxPredatorInstances];
        _rngState = (visualSeed != 0u) ? visualSeed : 0x51A7BEEFu;

        // 1) Realistic tiny 0.8mm slender ivory-white articulated Springtails (head + segmented body + twin antennae)
        SCNMaterial *spMat = [SCNMaterial material];
        spMat.lightingModelName = SCNLightingModelPhysicallyBased;
        spMat.diffuse.contents = [UIColor colorWithRed:0.95 green:0.94 blue:0.90 alpha:1.0];
        spMat.roughness.contents = @(0.52);

        SCNSphere *spBodyGeom = [SCNSphere sphereWithRadius:0.00028];
        spBodyGeom.segmentCount = 6;
        spBodyGeom.materials = @[spMat];

        SCNSphere *spHeadGeom = [SCNSphere sphereWithRadius:0.00018];
        spHeadGeom.segmentCount = 6;
        spHeadGeom.materials = @[spMat];

        SCNCylinder *spAntGeom = [SCNCylinder cylinderWithRadius:0.00004 height:0.00034];
        spAntGeom.radialSegmentCount = 4;
        spAntGeom.materials = @[spMat];

        for (NSUInteger i = 0; i < kMaxSpringtailInstances; ++i) {
            SCNNode *bug = [SCNNode node];
            bug.castsShadow = NO;
            SCNNode *abdomen = [SCNNode nodeWithGeometry:spBodyGeom];
            abdomen.scale = SCNVector3Make(0.65f, 0.55f, 1.85f);
            abdomen.castsShadow = NO;
            [bug addChildNode:abdomen];

            SCNNode *head = [SCNNode nodeWithGeometry:spHeadGeom];
            head.position = SCNVector3Make(0, 0.00004f, 0.00046f);
            head.castsShadow = NO;
            [bug addChildNode:head];

            BOOL cavDweller = (_wallCavCount > 0 && (i % 4 == 0));
            _spIsCavityDweller[i] = cavDweller;
            _spHopCooldown[i] = 1.2f + [self nextRand] * 3.0f;
            _spHopProgress[i] = -1.0f;

            if (cavDweller) {
                NSUInteger ci = (i / 4) % _wallCavCount;
                SCNVector4 cav = _wallCavs[ci];
                float halfS = fmaxf(0.0012f, cav.w * 0.60f);
                _spCavU[i] = ([self nextRand] - 0.5f) * 2.0f * halfS;
                _spCavV[i] = ([self nextRand] - 0.5f) * 2.0f * halfS * 0.75f;
                _spCavHeading[i] = [self nextRand] * (float)(2.0 * M_PI);
                float cAng = atan2f(cav.z, cav.x);
                float tx = -sinf(cAng), tz = cosf(cAng);
                bug.position = SCNVector3Make(cav.x + tx * _spCavU[i], cav.y + _spCavV[i], cav.z + tz * _spCavU[i]);
            } else {
                float a = [self nextRand] * (float)(2.0 * M_PI);
                float r = sqrtf([self nextRand]) * _radius;
                _spAngles[i] = a;
                _spRadii[i] = r;
                _spHeadings[i] = [self nextRand] * (float)(2.0 * M_PI);
                float x = r * cosf(a), z = r * sinf(a);
                float y = [self surfaceHeightAtX:x z:z] + 0.00025f;
                bug.position = SCNVector3Make(x, y, z);
            }
            bug.hidden = YES;
            [_rootNode addChildNode:bug];
            [_springtailNodes addObject:bug];
        }

        // 2) Distinct ~2.4mm Dwarf White Isopods (warm cream-ochre oval armored carapace + 3 dark tergite ridge bands)
        SCNMaterial *isoShellMat = [SCNMaterial material];
        isoShellMat.lightingModelName = SCNLightingModelPhysicallyBased;
        isoShellMat.diffuse.contents = [UIColor colorWithRed:0.86 green:0.82 blue:0.74 alpha:1.0];
        isoShellMat.roughness.contents = @(0.42);

        SCNMaterial *isoBandMat = [SCNMaterial material];
        isoBandMat.lightingModelName = SCNLightingModelPhysicallyBased;
        isoBandMat.diffuse.contents = [UIColor colorWithRed:0.62 green:0.56 blue:0.46 alpha:1.0];
        isoBandMat.roughness.contents = @(0.55);

        SCNSphere *isoBodyGeom = [SCNSphere sphereWithRadius:0.00095];
        isoBodyGeom.segmentCount = 10;
        isoBodyGeom.materials = @[isoShellMat];

        SCNTorus *isoRidgeGeom = [SCNTorus torusWithRingRadius:0.00072 pipeRadius:0.00009];
        isoRidgeGeom.ringSegmentCount = 10;
        isoRidgeGeom.pipeSegmentCount = 6;
        isoRidgeGeom.materials = @[isoBandMat];

        SCNCylinder *isoAntGeom = [SCNCylinder cylinderWithRadius:0.00006 height:0.00055];
        isoAntGeom.radialSegmentCount = 4;
        isoAntGeom.materials = @[isoBandMat];

        for (NSUInteger i = 0; i < kMaxIsopodInstances; ++i) {
            SCNNode *iso = [SCNNode node];
            iso.castsShadow = NO;
            SCNNode *shell = [SCNNode nodeWithGeometry:isoBodyGeom];
            shell.scale = SCNVector3Make(0.85f, 0.36f, 1.42f);
            shell.castsShadow = NO;
            [iso addChildNode:shell];

            for (int rIdx = 0; rIdx < 2; ++rIdx) {
                SCNNode *ridge = [SCNNode nodeWithGeometry:isoRidgeGeom];
                ridge.position = SCNVector3Make(0, 0.00010f, (rIdx == 0 ? -0.00032f : 0.00032f));
                ridge.scale = SCNVector3Make(0.88f, 0.45f, 0.40f);
                ridge.castsShadow = NO;
                [iso addChildNode:ridge];
            }

            float x = 0.0f, z = 0.0f;
            if (_anchorCount > 0 && (i % 2 == 0)) {
                // Spawn half of isopods right along rock/wood seams for authentic foraging
                SCNVector4 anc = _anchors[i % _anchorCount];
                float sa = [self nextRand] * (float)(2.0 * M_PI);
                float sr = anc.w * 1.12f + 0.002f * [self nextRand];
                x = anc.x + cosf(sa) * sr;
                z = anc.z + sinf(sa) * sr;
                float d = hypotf(x, z);
                if (d > _radius && d > 1e-5f) { x *= _radius / d; z *= _radius / d; }
                _isoAngles[i] = atan2f(z, x);
                _isoRadii[i] = hypotf(x, z);
            } else {
                float a = [self nextRand] * (float)(2.0 * M_PI);
                float r = (0.35f + 0.65f * sqrtf([self nextRand])) * _radius;
                _isoAngles[i] = a;
                _isoRadii[i] = r;
                x = r * cosf(a);
                z = r * sinf(a);
            }
            _isoHeadings[i] = [self nextRand] * (float)(2.0 * M_PI);
            _isoMoveTimer[i] = 0.8f + [self nextRand] * 1.6f;
            _isoPauseTimer[i] = 0.0f;
            float y = [self surfaceHeightAtX:x z:z] + 0.00022f;
            iso.position = SCNVector3Make(x, y, z);
            iso.hidden = YES;
            [_rootNode addChildNode:iso];
            [_isopodNodes addObject:iso];
        }

        // 3) 3D Mini Amber Snails (translucent honey-amber coiled shell + pale foot + twin eyestalks)
        SCNMaterial *snailShellMat = [SCNMaterial material];
        snailShellMat.lightingModelName = SCNLightingModelPhysicallyBased;
        snailShellMat.diffuse.contents = [UIColor colorWithRed:0.78 green:0.48 blue:0.16 alpha:1.0];
        snailShellMat.roughness.contents = @(0.22);
        snailShellMat.transparency = 0.90;

        SCNMaterial *snailFootMat = [SCNMaterial material];
        snailFootMat.lightingModelName = SCNLightingModelPhysicallyBased;
        snailFootMat.diffuse.contents = [UIColor colorWithRed:0.86 green:0.80 blue:0.66 alpha:1.0];
        snailFootMat.roughness.contents = @(0.62);

        SCNSphere *snailWhorlMain = [SCNSphere sphereWithRadius:0.00145];
        snailWhorlMain.segmentCount = 10;
        snailWhorlMain.materials = @[snailShellMat];

        SCNSphere *snailWhorlMid = [SCNSphere sphereWithRadius:0.00095];
        snailWhorlMid.segmentCount = 8;
        snailWhorlMid.materials = @[snailShellMat];

        SCNSphere *snailApex = [SCNSphere sphereWithRadius:0.00050];
        snailApex.segmentCount = 6;
        snailApex.materials = @[snailShellMat];

        SCNSphere *snailFootGeom = [SCNSphere sphereWithRadius:0.00072];
        snailFootGeom.segmentCount = 8;
        snailFootGeom.materials = @[snailFootMat];

        SCNCylinder *snailStalkGeom = [SCNCylinder cylinderWithRadius:0.000055 height:0.00088];
        snailStalkGeom.radialSegmentCount = 5;
        snailStalkGeom.materials = @[snailFootMat];

        for (NSUInteger i = 0; i < kMaxSnailInstances; ++i) {
            SCNNode *snail = [SCNNode node];
            snail.castsShadow = NO;

            SCNNode *foot = [SCNNode nodeWithGeometry:snailFootGeom];
            foot.scale = SCNVector3Make(0.70f, 0.32f, 2.40f);
            foot.position = SCNVector3Make(0, 0.00018f, 0.0002f);
            foot.castsShadow = NO;
            [snail addChildNode:foot];

            SCNNode *whorl1 = [SCNNode nodeWithGeometry:snailWhorlMain];
            whorl1.scale = SCNVector3Make(0.84f, 0.86f, 1.05f);
            whorl1.position = SCNVector3Make(0.0001f, 0.00118f, -0.00035f);
            whorl1.eulerAngles = SCNVector3Make(-0.18f, 0, -0.22f);
            whorl1.castsShadow = NO;
            [snail addChildNode:whorl1];

            SCNNode *whorl2 = [SCNNode nodeWithGeometry:snailWhorlMid];
            whorl2.position = SCNVector3Make(0.00088f, 0.00148f, -0.00030f);
            whorl2.castsShadow = NO;
            [snail addChildNode:whorl2];

            SCNNode *apex = [SCNNode nodeWithGeometry:snailApex];
            apex.position = SCNVector3Make(0.00132f, 0.00168f, -0.00028f);
            apex.castsShadow = NO;
            [snail addChildNode:apex];

            for (int side = -1; side <= 1; side += 2) {
                SCNNode *stalk = [SCNNode nodeWithGeometry:snailStalkGeom];
                stalk.position = SCNVector3Make(side * 0.00024f, 0.00062f, 0.00178f);
                stalk.eulerAngles = SCNVector3Make(0.45f, 0, -side * 0.25f);
                stalk.castsShadow = NO;
                [snail addChildNode:stalk];
            }

            float a = [self nextRand] * (float)(2.0 * M_PI);
            float r = (0.28f + 0.68f * sqrtf([self nextRand])) * _radius;
            _snailAngles[i] = a;
            _snailRadii[i] = r;
            _snailHeadings[i] = [self nextRand] * (float)(2.0 * M_PI);
            float x = r * cosf(a), z = r * sinf(a);
            snail.position = SCNVector3Make(x, [self surfaceHeightAtX:x z:z] + 0.00018f, z);
            snail.hidden = YES;
            [_rootNode addChildNode:snail];
            [_snailNodes addObject:snail];
        }

        // 4) 3D Tropical Pseudoscorpions (glossy mahogany oval abdomen + cephalothorax + twin curved front pincers)
        SCNMaterial *predBodyMat = [SCNMaterial material];
        predBodyMat.lightingModelName = SCNLightingModelPhysicallyBased;
        predBodyMat.diffuse.contents = [UIColor colorWithRed:0.46 green:0.18 blue:0.09 alpha:1.0];
        predBodyMat.roughness.contents = @(0.32);

        SCNMaterial *predClawMat = [SCNMaterial material];
        predClawMat.lightingModelName = SCNLightingModelPhysicallyBased;
        predClawMat.diffuse.contents = [UIColor colorWithRed:0.28 green:0.10 blue:0.05 alpha:1.0];
        predClawMat.roughness.contents = @(0.28);

        SCNSphere *predAbdGeom = [SCNSphere sphereWithRadius:0.00060];
        predAbdGeom.segmentCount = 8;
        predAbdGeom.materials = @[predBodyMat];

        SCNSphere *predHeadGeom = [SCNSphere sphereWithRadius:0.00038];
        predHeadGeom.segmentCount = 8;
        predHeadGeom.materials = @[predBodyMat];

        SCNCylinder *predArmGeom = [SCNCylinder cylinderWithRadius:0.000075 height:0.00125];
        predArmGeom.radialSegmentCount = 5;
        predArmGeom.materials = @[predBodyMat];

        SCNSphere *predChelaGeom = [SCNSphere sphereWithRadius:0.00019];
        predChelaGeom.segmentCount = 6;
        predChelaGeom.materials = @[predClawMat];

        for (NSUInteger i = 0; i < kMaxPredatorInstances; ++i) {
            SCNNode *pred = [SCNNode node];
            pred.castsShadow = NO;

            SCNNode *abd = [SCNNode nodeWithGeometry:predAbdGeom];
            abd.scale = SCNVector3Make(1.08f, 0.28f, 1.38f);
            abd.position = SCNVector3Make(0, 0.00018f, -0.00025f);
            abd.castsShadow = NO;
            [pred addChildNode:abd];

            SCNNode *head = [SCNNode nodeWithGeometry:predHeadGeom];
            head.scale = SCNVector3Make(0.88f, 0.34f, 1.05f);
            head.position = SCNVector3Make(0, 0.00020f, 0.00062f);
            head.castsShadow = NO;
            [pred addChildNode:head];

            for (int side = -1; side <= 1; side += 2) {
                SCNNode *arm = [SCNNode nodeWithGeometry:predArmGeom];
                arm.position = SCNVector3Make(side * 0.00048f, 0.00020f, 0.00112f);
                arm.eulerAngles = SCNVector3Make((float)(M_PI * 0.48), 0, -side * 0.38f);
                arm.castsShadow = NO;
                [pred addChildNode:arm];

                SCNNode *chela = [SCNNode nodeWithGeometry:predChelaGeom];
                chela.scale = SCNVector3Make(0.74f, 0.44f, 1.62f);
                chela.position = SCNVector3Make(side * 0.00056f, 0.00022f, 0.00178f);
                chela.eulerAngles = SCNVector3Make(0, -side * 0.32f, 0);
                chela.castsShadow = NO;
                [pred addChildNode:chela];
            }

            float a = [self nextRand] * (float)(2.0 * M_PI);
            float r = (0.30f + 0.65f * sqrtf([self nextRand])) * _radius;
            _predAngles[i] = a;
            _predRadii[i] = r;
            _predHeadings[i] = [self nextRand] * (float)(2.0 * M_PI);
            _predMoveTimer[i] = 0.6f + [self nextRand] * 1.4f;
            _predPauseTimer[i] = 0.0f;
            float x = r * cosf(a), z = r * sinf(a);
            pred.position = SCNVector3Make(x, [self surfaceHeightAtX:x z:z] + 0.00018f, z);
            pred.hidden = YES;
            [_rootNode addChildNode:pred];
            [_predatorNodes addObject:pred];
        }
    }
    return self;
}

- (float)surfaceHeightAtX:(float)x z:(float)z {
    return _heightAtXZ ? _heightAtXZ(x, z) : _surfaceY;
}

- (void)computeTerrainTiltAtX:(float)x z:(float)z heading:(float)heading outPitch:(float *)outPitch outRoll:(float *)outRoll {
    if (!_heightAtXZ) {
        *outPitch = 0.0f;
        *outRoll = 0.0f;
        return;
    }
    const float eps = 0.0025f;
    float fx = cosf(heading), fz = sinf(heading);
    float rx = sinf(heading), rz = -cosf(heading);
    float dhFwd = [self surfaceHeightAtX:x + fx * eps z:z + fz * eps] - [self surfaceHeightAtX:x - fx * eps z:z - fz * eps];
    float dhLeft = [self surfaceHeightAtX:x + rx * eps z:z + rz * eps] - [self surfaceHeightAtX:x - rx * eps z:z - rz * eps];
    float p = atan2f(-dhFwd, 2.0f * eps);
    float r = atan2f(dhLeft, 2.0f * eps);
    *outPitch = fmaxf(-0.55f, fminf(0.55f, p));
    *outRoll = fmaxf(-0.55f, fminf(0.55f, r));
}

- (void)steerPositionX:(float *)ioX z:(float *)ioZ heading:(float *)ioH step:(float)step isSeamSeeker:(BOOL)seamSeeker {
    float x = *ioX + cosf(*ioH) * step;
    float z = *ioZ + sinf(*ioH) * step;

    // Gentle thigmotaxis toward nearest hardscape seam + crisp collision deflection off rock interiors
    float bestDist = 1e6f;
    NSUInteger bestIdx = 0;
    for (NSUInteger a = 0; a < _anchorCount; ++a) {
        float dx = x - _anchors[a].x;
        float dz = z - _anchors[a].z;
        float d = hypotf(dx, dz);
        float minR = _anchors[a].w + 0.0010f;
        if (d < minR) {
            float nx = (d > 1e-5f) ? (dx / d) : cosf(*ioH + (float)M_PI);
            float nz = (d > 1e-5f) ? (dz / d) : sinf(*ioH + (float)M_PI);
            x = _anchors[a].x + nx * minR;
            z = _anchors[a].z + nz * minR;
            *ioH = atan2f(nz, nx) + (([self nextRand] - 0.5f) * 1.1f);
            d = minR;
        }
        if (d < bestDist) {
            bestDist = d;
            bestIdx = a;
        }
    }

    if (seamSeeker && _anchorCount > 0 && bestDist > _anchors[bestIdx].w + 0.0025f && bestDist < _anchors[bestIdx].w + 0.015f) {
        float seamAng = atan2f(_anchors[bestIdx].z - z, _anchors[bestIdx].x - x) + 1.15f;
        float diff = atan2f(sinf(seamAng - *ioH), cosf(seamAng - *ioH));
        *ioH += diff * 0.08f;
    }

    float dist = hypotf(x, z);
    if (dist > _radius && dist > 1e-5f) {
        *ioH += (float)M_PI;
        x *= _radius / dist;
        z *= _radius / dist;
    }
    *ioX = x;
    *ioZ = z;
}

- (float)nextRand {
    _rngState = _rngState * 1664525u + 1013904223u;
    return (float)(_rngState >> 8) / 16777216.0f;
}

- (void)updateWithSpringtailCount:(NSInteger)count deltaTime:(NSTimeInterval)dt {
    [self updateWithSpringtailCount:count isopodCount:0 snailCount:0 predatorCount:0 deltaTime:dt];
}

- (void)updateWithSpringtailCount:(NSInteger)springtails isopodCount:(NSInteger)isopods deltaTime:(NSTimeInterval)dt {
    [self updateWithSpringtailCount:springtails isopodCount:isopods snailCount:0 predatorCount:0 deltaTime:dt];
}

- (void)updateWithSpringtailCount:(NSInteger)springtails
                      isopodCount:(NSInteger)isopods
                       snailCount:(NSInteger)snails
                    predatorCount:(NSInteger)predators
                        deltaTime:(NSTimeInterval)dt {
    NSUInteger activeSp = (NSUInteger)MAX(0, MIN((NSInteger)kMaxSpringtailInstances, springtails / 3 + (springtails > 0 ? 1 : 0)));
    NSUInteger activeIso = (NSUInteger)MAX(0, MIN((NSInteger)kMaxIsopodInstances, isopods / 2 + (isopods > 0 ? 1 : 0)));
    NSUInteger activeSnails = (NSUInteger)MAX(0, MIN((NSInteger)kMaxSnailInstances, snails));
    NSUInteger activePreds = (NSUInteger)MAX(0, MIN((NSInteger)kMaxPredatorInstances, predators));
    _visibleCount = activeSp + activeIso + activeSnails + activePreds;

    float clDt = (float)MIN(0.05, MAX(0.0, dt));
    float stepSp = clDt * 0.013f;
    for (NSUInteger i = 0; i < kMaxSpringtailInstances; ++i) {
        SCNNode *n = _springtailNodes[i];
        if (i >= activeSp) {
            n.hidden = YES;
            continue;
        }
        n.hidden = NO;
        if (clDt <= 0.0f) { continue; }

        if (_spIsCavityDweller[i] && _wallCavCount > 0) {
            NSUInteger ci = (i / 4) % _wallCavCount;
            SCNVector4 cav = _wallCavs[ci];
            float halfS = fmaxf(0.0012f, cav.w * 0.62f);
            _spCavHeading[i] += ([self nextRand] - 0.5f) * 0.9f;
            float speedCav = clDt * 0.0045f;
            float nu = _spCavU[i] + cosf(_spCavHeading[i]) * speedCav;
            float nv = _spCavV[i] + sinf(_spCavHeading[i]) * speedCav;
            if (fabsf(nu) > halfS) {
                nu = fmaxf(-halfS, fminf(halfS, nu));
                _spCavHeading[i] = (float)M_PI - _spCavHeading[i];
            }
            if (fabsf(nv) > halfS * 0.75f) {
                nv = fmaxf(-halfS * 0.75f, fminf(halfS * 0.75f, nv));
                _spCavHeading[i] = -_spCavHeading[i];
            }
            _spCavU[i] = nu;
            _spCavV[i] = nv;
            float cAng = atan2f(cav.z, cav.x);
            float tx = -sinf(cAng), tz = cosf(cAng);
            n.position = SCNVector3Make(cav.x + tx * nu, cav.y + nv, cav.z + tz * nu);
            n.eulerAngles = SCNVector3Make(0, -cAng + (float)M_PI, _spCavHeading[i]);
            continue;
        }

        _spHeadings[i] += ([self nextRand] - 0.5f) * 0.75f;
        float x = _spRadii[i] * cosf(_spAngles[i]);
        float z = _spRadii[i] * sinf(_spAngles[i]);

        // Intermittent crisp springtail micro-hops instead of constant sine bouncing
        float hopOffset = 0.0f;
        if (_spHopProgress[i] >= 0.0f) {
            _spHopProgress[i] += clDt * 5.5f;
            if (_spHopProgress[i] >= 1.0f) {
                _spHopProgress[i] = -1.0f;
                _spHopCooldown[i] = 1.6f + [self nextRand] * 3.2f;
            } else {
                hopOffset = sinf(_spHopProgress[i] * (float)M_PI) * 0.00085f;
                [self steerPositionX:&x z:&z heading:&_spHeadings[i] step:stepSp * 1.9f isSeamSeeker:YES];
            }
        } else {
            _spHopCooldown[i] -= clDt;
            if (_spHopCooldown[i] <= 0.0f) {
                _spHopProgress[i] = 0.0f;
            }
            [self steerPositionX:&x z:&z heading:&_spHeadings[i] step:stepSp isSeamSeeker:YES];
        }

        _spRadii[i] = hypotf(x, z);
        _spAngles[i] = atan2f(z, x);
        float y = [self surfaceHeightAtX:x z:z] + 0.00025f + hopOffset;
        float pitch = 0.0f, roll = 0.0f;
        [self computeTerrainTiltAtX:x z:z heading:_spHeadings[i] outPitch:&pitch outRoll:&roll];
        n.position = SCNVector3Make(x, y, z);
        n.eulerAngles = SCNVector3Make(pitch, -_spHeadings[i] + (float)(M_PI * 0.5), roll);
    }

    float stepIso = clDt * 0.0068f;
    for (NSUInteger i = 0; i < kMaxIsopodInstances; ++i) {
        SCNNode *n = _isopodNodes[i];
        if (i >= activeIso) {
            n.hidden = YES;
            continue;
        }
        n.hidden = NO;
        if (clDt <= 0.0f) { continue; }

        if (_isoPauseTimer[i] > 0.0f) {
            _isoPauseTimer[i] -= clDt;
            if (_isoPauseTimer[i] <= 0.0f) {
                _isoMoveTimer[i] = 1.0f + [self nextRand] * 2.2f;
            }
            continue;
        }

        _isoMoveTimer[i] -= clDt;
        if (_isoMoveTimer[i] <= 0.0f) {
            _isoPauseTimer[i] = 1.1f + [self nextRand] * 2.6f;
            continue;
        }

        _isoHeadings[i] += ([self nextRand] - 0.5f) * 0.36f;
        float x = _isoRadii[i] * cosf(_isoAngles[i]);
        float z = _isoRadii[i] * sinf(_isoAngles[i]);
        [self steerPositionX:&x z:&z heading:&_isoHeadings[i] step:stepIso isSeamSeeker:YES];
        _isoRadii[i] = hypotf(x, z);
        _isoAngles[i] = atan2f(z, x);

        float y = [self surfaceHeightAtX:x z:z] + 0.00022f;
        float pitch = 0.0f, roll = 0.0f;
        [self computeTerrainTiltAtX:x z:z heading:_isoHeadings[i] outPitch:&pitch outRoll:&roll];
        n.position = SCNVector3Make(x, y, z);
        n.eulerAngles = SCNVector3Make(pitch, -_isoHeadings[i] + (float)(M_PI * 0.5), roll);
    }

    float stepSnail = clDt * 0.0022f;
    for (NSUInteger i = 0; i < kMaxSnailInstances; ++i) {
        SCNNode *n = _snailNodes[i];
        if (i >= activeSnails) {
            n.hidden = YES;
            continue;
        }
        n.hidden = NO;
        if (clDt <= 0.0f) { continue; }

        _snailHeadings[i] += ([self nextRand] - 0.5f) * 0.20f;
        float x = _snailRadii[i] * cosf(_snailAngles[i]);
        float z = _snailRadii[i] * sinf(_snailAngles[i]);
        [self steerPositionX:&x z:&z heading:&_snailHeadings[i] step:stepSnail isSeamSeeker:NO];
        _snailRadii[i] = hypotf(x, z);
        _snailAngles[i] = atan2f(z, x);

        float y = [self surfaceHeightAtX:x z:z] + 0.00018f;
        float pitch = 0.0f, roll = 0.0f;
        [self computeTerrainTiltAtX:x z:z heading:_snailHeadings[i] outPitch:&pitch outRoll:&roll];
        n.position = SCNVector3Make(x, y, z);
        n.eulerAngles = SCNVector3Make(pitch, -_snailHeadings[i] + (float)(M_PI * 0.5), roll);
    }

    float stepPred = clDt * 0.0056f;
    for (NSUInteger i = 0; i < kMaxPredatorInstances; ++i) {
        SCNNode *n = _predatorNodes[i];
        if (i >= activePreds) {
            n.hidden = YES;
            continue;
        }
        n.hidden = NO;
        if (clDt <= 0.0f) { continue; }

        if (_predPauseTimer[i] > 0.0f) {
            _predPauseTimer[i] -= clDt;
            if (_predPauseTimer[i] <= 0.0f) {
                _predMoveTimer[i] = 0.7f + [self nextRand] * 1.8f;
            }
            continue;
        }
        _predMoveTimer[i] -= clDt;
        if (_predMoveTimer[i] <= 0.0f) {
            _predPauseTimer[i] = 1.4f + [self nextRand] * 2.5f;
            continue;
        }

        _predHeadings[i] += ([self nextRand] - 0.5f) * 0.45f;
        float x = _predRadii[i] * cosf(_predAngles[i]);
        float z = _predRadii[i] * sinf(_predAngles[i]);
        [self steerPositionX:&x z:&z heading:&_predHeadings[i] step:stepPred isSeamSeeker:YES];
        _predRadii[i] = hypotf(x, z);
        _predAngles[i] = atan2f(z, x);

        float y = [self surfaceHeightAtX:x z:z] + 0.00018f;
        float pitch = 0.0f, roll = 0.0f;
        [self computeTerrainTiltAtX:x z:z heading:_predHeadings[i] outPitch:&pitch outRoll:&roll];
        n.position = SCNVector3Make(x, y, z);
        n.eulerAngles = SCNVector3Make(pitch, -_predHeadings[i] + (float)(M_PI * 0.5), roll);
    }
}

@end
