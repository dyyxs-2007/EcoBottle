#import "EBPlantGeometry.h"
#import "EBProceduralTextures.h"
#import "EBShaderModifiers.h"
#include <math.h>

static const NSUInteger kEBMaxPooledLeaves = 28;
static const NSUInteger kEBStemSegments = 4;

@implementation EBPlantNode {
    SCNNode *_stemPivotNodes[kEBStemSegments];
    SCNNode *_stemGeomNodes[kEBStemSegments];
    NSMutableArray<SCNNode *> *_leafNodes;
    SCNMaterial *_leafMaterial;
    SCNMaterial *_stemMaterial;
    double _leafBaseSizes[kEBMaxPooledLeaves];
    double _leafAngles[kEBMaxPooledLeaves];
    double _leafHeights[kEBMaxPooledLeaves];
    double _leafTilt[kEBMaxPooledLeaves];
    double _leafRoll[kEBMaxPooledLeaves];
    float _lastTotalH;
    float _lastSegLen;
    float _lastCanopyScale;
    float _lastDroopFactor;
}

+ (EBPlantGrowthMode)modeForSpeciesCode:(NSInteger)code isMoss:(BOOL)isMoss {
    if (isMoss || code == 6 || code == 7) { return EBPlantGrowthMossCushion; }
    if (code == 2 || code == 3 || code == 4 || code == 5) { return EBPlantGrowthLSystem; }
    return EBPlantGrowthRosette;
}

/// Shared curved 3D arched leaf blade (V-folded midrib + graceful downward botanical arch)
+ (SCNGeometry *)sharedCurvedLeafGeometry {
    static SCNGeometry *templateGeom;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int nx = 4;
        const int ny = 6;
        const float width = 0.026f;
        const float length = 0.036f;

        const NSInteger vertexCount = (nx + 1) * (ny + 1); // 35
        const NSInteger indexCount = nx * ny * 6;          // 144
        SCNVector3 verts[35];
        SCNVector3 norms[35];
        CGPoint uvs[35];
        int32_t indices[144];

        NSInteger vIdx = 0;
        for (int iy = 0; iy <= ny; ++iy) {
            float v = (float)iy / (float)ny; // 0 = stem petiole base, 1 = tip
            // Natural arch: rises gently along petiole then drapes softly toward tip
            float yArc = sinf(v * (float)M_PI * 0.88f) * 0.0052f - v * v * 0.0080f;
            float zPos = v * length;
            // Petiole neck pinch for bottom 16% so leaf connects via slender stalk instead of square flap
            float widthScale = (v < 0.17f) ? (0.28f + 0.72f * (v / 0.17f)) : 1.0f;
            for (int ix = 0; ix <= nx; ++ix) {
                float u = (float)ix / (float)nx; // 0..1 across width
                float xCentered = (u - 0.5f) * width * widthScale;
                // Natural V-crease along midrib
                float foldY = fabsf(u - 0.5f) * 0.0048f * sinf(v * (float)M_PI) * widthScale;
                verts[vIdx] = SCNVector3Make(xCentered, yArc + foldY, zPos);
                float nxComp = (u < 0.5f) ? -0.20f : ((u > 0.5f) ? 0.20f : 0.0f);
                norms[vIdx] = SCNVector3Make(nxComp, 0.95f, -0.18f * (v - 0.3f));
                uvs[vIdx] = CGPointMake(u, 1.0f - v);
                vIdx++;
            }
        }

        NSInteger iIdx = 0;
        int stride = nx + 1;
        for (int iy = 0; iy < ny; ++iy) {
            for (int ix = 0; ix < nx; ++ix) {
                int32_t a = iy * stride + ix;
                int32_t b = a + 1;
                int32_t c = (iy + 1) * stride + ix;
                int32_t d = c + 1;
                indices[iIdx++] = a; indices[iIdx++] = c; indices[iIdx++] = d;
                indices[iIdx++] = a; indices[iIdx++] = d; indices[iIdx++] = b;
            }
        }

        SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithVertices:verts count:(NSInteger)vertexCount];
        SCNGeometrySource *nSrc = [SCNGeometrySource geometrySourceWithNormals:norms count:(NSInteger)vertexCount];
        SCNGeometrySource *tSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:uvs count:(NSInteger)vertexCount];
        SCNGeometryElement *elem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:indices
                                                                                              length:sizeof(indices)]
                                                                 primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                primitiveCount:(NSInteger)(indexCount / 3)
                                                                 bytesPerIndex:sizeof(int32_t)];
        templateGeom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc] elements:@[elem]];
    });
    return [templateGeom copy];
}

- (instancetype)initWithPlantID:(NSInteger)plantID
                    speciesCode:(NSInteger)speciesCode
                         isMoss:(BOOL)isMoss
                       position:(SCNVector3)position {
    self = [super init];
    if (self) {
        _plantID = plantID;
        _speciesCode = speciesCode;
        _growthMode = [EBPlantNode modeForSpeciesCode:speciesCode isMoss:isMoss];
        _rootNode = [SCNNode node];
        _rootNode.name = [NSString stringWithFormat:@"plant_%ld", (long)plantID];
        _rootNode.position = position;
        _leafPoolCapacity = kEBMaxPooledLeaves;
        _maxStemHeightM = 0.14f;
        _leafNodes = [NSMutableArray arrayWithCapacity:kEBMaxPooledLeaves];

        [self buildMaterials];
        [self buildStemHierarchy];
        [self buildLeafPool];
    }
    return self;
}

- (void)buildMaterials {
    _leafMaterial = [SCNMaterial material];
    _leafMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    UIImage *leafTex = [EBProceduralTextures leafDiffuseTextureForSpeciesCode:_speciesCode];
    _leafMaterial.diffuse.contents = leafTex;
    _leafMaterial.transparent.contents = leafTex;
    _leafMaterial.transparencyMode = SCNTransparencyModeAOne;
    _leafMaterial.normal.contents = [EBProceduralTextures leafNormalTexture];
    _leafMaterial.roughness.contents = @(0.38);
    _leafMaterial.metalness.contents = @(0.0);
    _leafMaterial.doubleSided = YES;
    _leafMaterial.shaderModifiers = [EBShaderModifiers leafPhysiologyModifiers];
    [_leafMaterial setValue:@(1.0f) forKey:@"eb_health"];
    [_leafMaterial setValue:@(0.0f) forKey:@"eb_waterStress"];
    [_leafMaterial setValue:@(0.0f) forKey:@"eb_criticalSlowing"];
    [_leafMaterial setValue:@(0.25f) forKey:@"eb_backlit"];

    _stemMaterial = [SCNMaterial material];
    _stemMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    _stemMaterial.diffuse.contents = [UIColor colorWithRed:0.20 green:0.38 blue:0.16 alpha:1.0];
    _stemMaterial.roughness.contents = @(0.70);
}

- (void)buildStemHierarchy {
    SCNNode *parent = _rootNode;
    for (NSUInteger i = 0; i < kEBStemSegments; ++i) {
        SCNNode *pivot = [SCNNode node];
        pivot.position = (i == 0) ? SCNVector3Make(0, 0, 0) : SCNVector3Make(0, 0.015f, 0);
        [parent addChildNode:pivot];

        SCNCylinder *seg = [SCNCylinder cylinderWithRadius:0.0020 height:0.016];
        seg.radialSegmentCount = 8;
        seg.materials = @[_stemMaterial];
        SCNNode *geom = [SCNNode nodeWithGeometry:seg];
        geom.position = SCNVector3Make(0, 0.008f, 0);
        [pivot addChildNode:geom];

        _stemPivotNodes[i] = pivot;
        _stemGeomNodes[i] = geom;
        parent = pivot;
    }
}

- (void)buildLeafPool {
    const double goldenAngle = 2.399963229728653;
    for (NSUInteger i = 0; i < kEBMaxPooledLeaves; ++i) {
        SCNGeometry *leafGeom = [EBPlantNode sharedCurvedLeafGeometry];
        leafGeom.materials = @[_leafMaterial];

        SCNNode *leafHolder = [SCNNode node];
        SCNNode *leafMesh = [SCNNode nodeWithGeometry:leafGeom];
        [leafHolder addChildNode:leafMesh];

        if (_growthMode == EBPlantGrowthRosette) {
            // Quasi-random golden-fraction stem heights so partial active counts never leave a bare top stick
            double q = fmod((double)i * 0.61803398875, 1.0);
            _leafAngles[i] = i * goldenAngle;
            _leafHeights[i] = 0.14 + 0.80 * q;
            _leafBaseSizes[i] = 1.24 - 0.38 * q;
            _leafTilt[i] = -0.22 + 0.56 * (1.0 - q);
        } else if (_growthMode == EBPlantGrowthLSystem) {
            double q = fmod((double)i * 0.61803398875, 1.0);
            NSUInteger branch = i % 4;
            _leafAngles[i] = branch * (M_PI * 0.5) + i * 0.55;
            _leafHeights[i] = 0.22 + 0.74 * q;
            _leafBaseSizes[i] = 1.15 - 0.32 * q;
            _leafTilt[i] = 0.08 + 0.34 * (1.0 - q);
        } else {
            double ring = (double)(i / 7) / 4.0;
            _leafAngles[i] = i * goldenAngle;
            _leafHeights[i] = 0.08 + 0.32 * ring;
            _leafBaseSizes[i] = 0.72 + 0.28 * (1.0 - ring);
            _leafTilt[i] = 0.15 + 0.30 * ring;
        }

        double qRoll = fmod((double)(i + 3) * 0.754877666, 1.0);
        _leafRoll[i] = (qRoll - 0.5) * 0.28;

        NSUInteger segIdx = MIN(kEBStemSegments - 1, (NSUInteger)floor(_leafHeights[i] * kEBStemSegments));
        leafHolder.hidden = YES;
        [_stemPivotNodes[segIdx] addChildNode:leafHolder];
        [_leafNodes addObject:leafHolder];
    }
}

- (void)updateWithVisualState:(EBPlantVisualState *)state
               lightDirection:(SCNVector3)lightDirection
         criticalSlowingIndex:(double)criticalIndex {
    if (!state.alive) {
        _rootNode.hidden = YES;
        _activeLeafCount = 0;
        return;
    }
    _rootNode.hidden = NO;

    float totalH = (float)MAX(0.015, state.heightCM * 0.0085);
    if (_growthMode == EBPlantGrowthMossCushion) {
        totalH = (float)MAX(0.012, MIN(0.025, state.heightCM * 0.008));
    } else if (_maxStemHeightM > 0.02f) {
        totalH = fminf(totalH, _maxStemHeightM * 0.85f);
    }
    float segLen = totalH / (float)kEBStemSegments;
    float stemRadius = (float)MAX(0.0009, MIN(0.0026, 0.0011 + state.stemGC * 0.0018));

    float horizLen = sqrtf(lightDirection.x * lightDirection.x + lightDirection.z * lightDirection.z);
    float targetBend = (_growthMode == EBPlantGrowthMossCushion) ? 0.04f : MIN(0.38f, horizLen * 0.28f * (float)state.health);
    _currentStemBendAngle = targetBend;

    float bendYaw = (horizLen > 1e-4f) ? atan2f(lightDirection.x, lightDirection.z) : 0.0f;
    float bendPerSeg = targetBend / (float)kEBStemSegments;
    float bendX = cosf(bendYaw) * bendPerSeg;
    float bendZ = -sinf(bendYaw) * bendPerSeg;

    for (NSUInteger i = 0; i < kEBStemSegments; ++i) {
        SCNNode *pivot = _stemPivotNodes[i];
        pivot.position = (i == 0) ? SCNVector3Zero : SCNVector3Make(0, segLen, 0);
        pivot.eulerAngles = SCNVector3Make(bendX, 0, bendZ);

        SCNCylinder *cyl = (SCNCylinder *)_stemGeomNodes[i].geometry;
        cyl.height = segLen;
        cyl.radius = stemRadius * (1.0f - 0.14f * (float)i);
        _stemGeomNodes[i].position = SCNVector3Make(0, segLen * 0.5f, 0);
        _stemGeomNodes[i].hidden = (_growthMode == EBPlantGrowthMossCushion);
    }

    NSUInteger active = (NSUInteger)MAX(4, MIN((NSInteger)kEBMaxPooledLeaves, (NSInteger)llround(5.0 + state.leafGC * 28.0)));
    _activeLeafCount = active;
    float canopyScale = (float)MAX(0.68, MIN(1.75, state.canopyRadiusCM * 0.25));
    float droopFactor = (float)state.waterStress * 0.42f;

    _lastTotalH = totalH;
    _lastSegLen = segLen;
    _lastCanopyScale = canopyScale;
    _lastDroopFactor = droopFactor;

    [self refreshBoundaryConstraints];

    [_leafMaterial setValue:@((float)state.health) forKey:@"eb_health"];
    [_leafMaterial setValue:@((float)state.waterStress) forKey:@"eb_waterStress"];
    [_leafMaterial setValue:@((float)criticalIndex) forKey:@"eb_criticalSlowing"];
    float backlit = (float)MAX(0.0, MIN(1.0, state.interceptedPAR / 160.0));
    [_leafMaterial setValue:@(backlit) forKey:@"eb_backlit"];
}

- (void)refreshBoundaryConstraints {
    if (_activeLeafCount == 0 || _lastTotalH <= 0.0f) { return; }
    float totalH = _lastTotalH;
    float segLen = _lastSegLen;
    float canopyScale = _lastCanopyScale;
    float droopFactor = _lastDroopFactor;
    float px = _rootNode.position.x;
    float pz = _rootNode.position.z;

    for (NSUInteger i = 0; i < kEBMaxPooledLeaves; ++i) {
        SCNNode *holder = _leafNodes[i];
        if (i >= _activeLeafCount) {
            holder.hidden = YES;
            continue;
        }
        holder.hidden = NO;
        float s = (float)_leafBaseSizes[i] * canopyScale;
        float tilt = (float)_leafTilt[i] + droopFactor;
        float segLocalY = ((float)_leafHeights[i] * totalH) - floorf((float)_leafHeights[i] * kEBStemSegments) * segLen;
        holder.position = SCNVector3Make(0, MAX(0.0f, MIN(segLen, segLocalY)), 0);

        float approxY = _rootNode.position.y + (float)_leafHeights[i] * totalH;
        float dx = sinf((float)_leafAngles[i]);
        float dz = cosf((float)_leafAngles[i]);

        if (_wallRadiusAtY) {
            float rWall = fmaxf(0.010f, _wallRadiusAtY(approxY) - 0.0055f);
            float b = px * dx + pz * dz;
            float c = px * px + pz * pz - rWall * rWall;
            float disc = b * b - c;
            float dMax = (disc > 0.0f) ? (-b + sqrtf(disc)) : 0.008f;
            float maxScale = fmaxf(0.28f, dMax / 0.036f);
            if (s > maxScale) {
                float squeeze = fminf(1.0f, (s - maxScale) / fmaxf(0.1f, s));
                s = maxScale;
                tilt -= squeeze * 0.28f;
            }
        }

        if (_floorYAtXZ) {
            float reach = fmaxf(0.004f, 0.036f * s * cosf(tilt));
            float tipX = px + dx * reach;
            float tipZ = pz + dz * reach;
            float leafLen = 0.036f * s;
            float tipY = approxY - sinf(tilt) * leafLen - 0.0055f * s;
            float minAllowedY = _floorYAtXZ(tipX, tipZ) + 0.0032f;
            if (tipY < minAllowedY) {
                float deficit = minAllowedY - tipY;
                float liftAngle = asinf(fminf(0.88f, deficit / fmaxf(0.010f, leafLen)));
                tilt = fmaxf(-0.95f, tilt - liftAngle - 0.08f);
            }
        }

        holder.scale = SCNVector3Make(s, s, s);
        holder.eulerAngles = SCNVector3Make(tilt, (float)_leafAngles[i], (float)_leafRoll[i]);
    }
}

@end
