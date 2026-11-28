#import "EBSoilAndMossNode.h"
#import "EBBottleSceneBuilder.h"
#import "EBProceduralTextures.h"
#import "EBShaderModifiers.h"
#include <math.h>
#include <vector>

static const int kMossCushionCount = 9;
static const float kSoilBaseY = 0.0085f;
static const float kWallInsetM = 0.0020f;

static inline uint32_t EBSoilHash(uint32_t x) {
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    x ^= x >> 16;
    return x;
}

static inline float EBSoilRand(uint32_t seed) {
    return (float)(EBSoilHash(seed) & 0xFFFFu) / 65535.0f;
}

static float EBTopsoilHeightOffset(float x, float z) {
    return 0.0024f * sinf(x * 75.0f + 0.5f) * cosf(z * 70.0f - 0.3f)
         + 0.0014f * cosf((x + z) * 120.0f);
}

// Low-poly sharp angular rock for charcoal chips, soil crumbs, & faceted Seiryu accent stones
static void EBAppendFacetedRock(std::vector<SCNVector3> &verts,
                                std::vector<SCNVector3> &norms,
                                std::vector<SCNVector3> &colors,
                                std::vector<int32_t> &indices,
                                SCNVector3 center,
                                float rx, float ry, float rz,
                                float yaw, float pitch, float roll,
                                float cr, float cg, float cb,
                                uint32_t seed) {
    static const float phi = 1.61803398875f;
    static const float raw[12][3] = {
        {-1,  phi, 0}, { 1,  phi, 0}, {-1, -phi, 0}, { 1, -phi, 0},
        { 0, -1,  phi}, { 0,  1,  phi}, { 0, -1, -phi}, { 0,  1, -phi},
        { phi, 0, -1}, { phi, 0,  1}, {-phi, 0, -1}, {-phi, 0,  1}
    };
    static const int tris[20][3] = {
        {0,11,5},{0,5,1},{0,1,7},{0,7,10},{0,10,11},
        {1,5,9},{5,11,4},{11,10,2},{10,7,6},{7,1,8},
        {3,9,4},{3,4,2},{3,2,6},{3,6,8},{3,8,9},
        {4,9,5},{2,4,11},{6,2,10},{8,6,7},{9,8,1}
    };

    float cy = cosf(yaw), sy = sinf(yaw);
    float cp = cosf(pitch), sp = sinf(pitch);
    float crl = cosf(roll), srl = sinf(roll);

    SCNVector3 localV[12];
    for (int i = 0; i < 12; ++i) {
        float vx = raw[i][0], vy = raw[i][1], vz = raw[i][2];
        float invLen = 1.0f / sqrtf(vx * vx + vy * vy + vz * vz);
        float jitter = 0.78f + 0.38f * EBSoilRand(seed + (uint32_t)i * 37u);
        float px = vx * invLen * rx * jitter;
        float py = vy * invLen * ry * jitter;
        float pz = vz * invLen * rz * jitter;

        float x1 = px * crl - py * srl, y1 = px * srl + py * crl, z1 = pz;
        float y2 = y1 * cp - z1 * sp, z2 = y1 * sp + z1 * cp, x2 = x1;
        float x3 = x2 * cy + z2 * sy, z3 = -x2 * sy + z2 * cy, y3 = y2;
        localV[i] = SCNVector3Make(center.x + x3, center.y + y3, center.z + z3);
    }

    for (int t = 0; t < 20; ++t) {
        SCNVector3 a = localV[tris[t][0]];
        SCNVector3 b = localV[tris[t][1]];
        SCNVector3 c = localV[tris[t][2]];
        SCNVector3 ab = SCNVector3Make(b.x - a.x, b.y - a.y, b.z - a.z);
        SCNVector3 ac = SCNVector3Make(c.x - a.x, c.y - a.y, c.z - a.z);
        SCNVector3 n = SCNVector3Make(ab.y * ac.z - ab.z * ac.y,
                                      ab.z * ac.x - ab.x * ac.z,
                                      ab.x * ac.y - ab.y * ac.x);
        float nl = sqrtf(n.x * n.x + n.y * n.y + n.z * n.z);
        if (nl > 1e-6f) { n.x /= nl; n.y /= nl; n.z /= nl; }
        float shade = 0.88f + 0.22f * EBSoilRand(seed + 500u + (uint32_t)t * 13u);
        SCNVector3 col = SCNVector3Make(fminf(1.0f, cr * shade),
                                        fminf(1.0f, cg * shade),
                                        fminf(1.0f, cb * shade));
        int32_t baseIdx = (int32_t)verts.size();
        verts.push_back(a); verts.push_back(b); verts.push_back(c);
        norms.push_back(n); norms.push_back(n); norms.push_back(n);
        colors.push_back(col); colors.push_back(col); colors.push_back(col);
        indices.push_back(baseIdx);
        indices.push_back(baseIdx + 1);
        indices.push_back(baseIdx + 2);
    }
}

// Rounded organic UV-sphere (5 rings x 8 segs = 40 tris smooth-shaded) for realistic porous volcanic scoria & river stone
static void EBAppendOrganicVolcanicStone(std::vector<SCNVector3> &verts,
                                         std::vector<SCNVector3> &norms,
                                         std::vector<CGPoint> &uvs,
                                         std::vector<SCNVector3> &colors,
                                         std::vector<int32_t> &indices,
                                         SCNVector3 center,
                                         float rx, float ry, float rz,
                                         float yaw, float pitch, float roll,
                                         float cr, float cg, float cb,
                                         uint32_t seed) {
    const int rings = 5;
    const int segs = 8;
    float cy = cosf(yaw), sy = sinf(yaw);
    float cp = cosf(pitch), sp = sinf(pitch);
    float crl = cosf(roll), srl = sinf(roll);

    int32_t baseIdx = (int32_t)verts.size();
    for (int ir = 0; ir <= rings; ++ir) {
        float v = (float)ir / rings;
        float phi = v * (float)M_PI;
        float sphi = sinf(phi), cphi = cosf(phi);
        for (int is = 0; is <= segs; ++is) {
            float u = (float)is / segs;
            float theta = u * (float)(2.0 * M_PI);
            float dx = sphi * cosf(theta);
            float dy = cphi;
            float dz = sphi * sinf(theta);

            // Smooth organic asymmetrical stone bulge without harsh spiky edges
            float bump = 0.86f + 0.14f * sinf(dx * 3.1f + (seed % 7)) * cosf(dz * 2.9f + (seed % 5))
                       + 0.08f * sinf(dy * 4.2f + (seed % 11));
            float px = dx * rx * bump;
            float py = dy * ry * bump;
            float pz = dz * rz * bump;

            float x1 = px * crl - py * srl, y1 = px * srl + py * crl, z1 = pz;
            float y2 = y1 * cp - z1 * sp, z2 = y1 * sp + z1 * cp, x2 = x1;
            float x3 = x2 * cy + z2 * sy, z3 = -x2 * sy + z2 * cy, y3 = y2;

            float nx1 = dx * crl - dy * srl, ny1 = dx * srl + dy * crl, nz1 = dz;
            float ny2 = ny1 * cp - nz1 * sp, nz2 = ny1 * sp + nz1 * cp, nx2 = nx1;
            float nx3 = nx2 * cy + nz2 * sy, nz3 = -nx2 * sy + nz2 * cy, ny3 = ny2;

            verts.push_back(SCNVector3Make(center.x + x3, center.y + y3, center.z + z3));
            norms.push_back(SCNVector3Make(nx3, ny3, nz3));
            uvs.push_back(CGPointMake(u * 2.0f, v * 2.0f));
            float shade = 0.90f + 0.16f * bump;
            colors.push_back(SCNVector3Make(fminf(1.0f, cr * shade),
                                            fminf(1.0f, cg * shade),
                                            fminf(1.0f, cb * shade)));
        }
    }

    int stride = segs + 1;
    for (int ir = 0; ir < rings; ++ir) {
        for (int is = 0; is < segs; ++is) {
            int32_t a = baseIdx + ir * stride + is;
            int32_t b = a + 1;
            int32_t c = a + stride;
            int32_t d = c + 1;
            // Outward CCW winding matching +(x,y,z) vertex normals
            indices.push_back(a); indices.push_back(d); indices.push_back(c);
            indices.push_back(a); indices.push_back(b); indices.push_back(d);
        }
    }
}

@implementation EBSoilAndMossNode {
    float _innerRadius;
    NSInteger _shape;
    float _bottleHeightM;
    float _soilHeight;
    NSArray<NSValue *> *_avoidXZPoints;
    SCNMaterial *_soilMaterial;
    SCNMaterial *_moldOverlayMaterial;
    SCNMaterial *_mossBedMaterial;
    SCNNode *_moldOverlayNode;
    SCNNode *_mossCushionsRoot;
    std::vector<uint8_t> _soilOverlayPixels;
}

- (instancetype)initWithConfig:(EBBottleConfig *)config innerRadiusM:(float)innerRadiusM {
    double hEst = MAX(0.14, innerRadiusM * 2.2);
    return [self initWithConfig:config innerRadiusM:innerRadiusM shape:config.bottleShape bottleHeightM:(float)hEst avoidXZPoints:nil];
}

- (instancetype)initWithConfig:(EBBottleConfig *)config
                  innerRadiusM:(float)innerRadiusM
                         shape:(NSInteger)shape
                 bottleHeightM:(float)bottleHeightM {
    return [self initWithConfig:config innerRadiusM:innerRadiusM shape:shape bottleHeightM:bottleHeightM avoidXZPoints:nil];
}

- (instancetype)initWithConfig:(EBBottleConfig *)config
                  innerRadiusM:(float)innerRadiusM
                         shape:(NSInteger)shape
                 bottleHeightM:(float)bottleHeightM
                 avoidXZPoints:(NSArray<NSValue *> *)avoidXZPoints {
    self = [super init];
    if (self) {
        _innerRadius = innerRadiusM;
        _shape = shape;
        _bottleHeightM = MAX(0.11f, bottleHeightM);
        _avoidXZPoints = [avoidXZPoints copy];

        double drnCM = (config.drainageType == EBDrainageNone) ? 0.0 : MAX(0.8, config.drainageThicknessCM);
        double chrCM = MAX(0.0, config.charcoalThicknessCM);
        double subCM = MAX(2.0, config.substrateThicknessCM);
        float maxTotalM = (_shape == 2) ? (_bottleHeightM * 0.40f) : (_bottleHeightM * 0.46f);
        float rawTotalM = (float)((drnCM + chrCM + subCM) * 0.01);
        float scale = (rawTotalM > maxTotalM && rawTotalM > 0.01f) ? (maxTotalM / rawTotalM) : 1.0f;

        float drainH = (float)(drnCM * 0.01) * scale;
        float charH = (float)(chrCM * 0.01) * scale;
        float subH = fmaxf(0.018f, (float)(subCM * 0.01) * scale);
        _soilHeight = drainH + charH + subH;
        _soilTopY = kSoilBaseY + _soilHeight;

        _rootNode = [SCNNode node];
        _rootNode.name = @"soil_and_moss_root";
        _soilOverlayPixels.resize(64 * 64 * 4, 0);

        [self buildConformalLayersDrainH:drainH charH:charH subH:subH barrierType:config.barrierType];
        [self buildTopsoilTerrainAndDecor];
        [self buildPerimeterRoots];
        [self buildMoldOverlay];
        [self buildMossCushions];
    }
    return self;
}

- (float)conformalRadiusAtY:(float)y inset:(float)insetM {
    float t = fmaxf(0.0f, fminf(1.0f, y / fmaxf(0.05f, _bottleHeightM)));
    float r = [EBBottleSceneBuilder innerRadiusForNormalizedY:t shape:_shape baseRadius:_innerRadius];
    return fmaxf(0.008f, r - insetM);
}

- (float)conformalRadiusAtY:(float)y {
    return [self conformalRadiusAtY:y inset:kWallInsetM];
}

- (float)topsoilYAtX:(float)x z:(float)z {
    float rTop = [self conformalRadiusAtY:_soilTopY];
    float rf = fminf(1.0f, hypotf(x, z) / fmaxf(0.005f, rTop));
    float edgeTaper = 1.0f - powf(rf, 3.0f);
    return _soilTopY + EBTopsoilHeightOffset(x, z) * edgeTaper;
}

- (SCNGeometry *)buildConformalLayerFromY:(float)y0
                                      toY:(float)y1
                                    inset:(float)insetM
                               waveBottom:(BOOL)waveBot
                                  waveTop:(BOOL)waveTop
                              microBumpMM:(float)microMM
                                    tileU:(float)tileU
                                    tileV:(float)tileV {
    const int radialSegs = 52;
    const int vRings = 10;

    std::vector<SCNVector3> verts;
    std::vector<SCNVector3> norms;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> indices;

    for (int iv = 0; iv <= vRings; ++iv) {
        float v = (float)iv / (float)vRings;
        for (int is = 0; is <= radialSegs; ++is) {
            float sFrac = (float)is / (float)radialSegs;
            float ang = (float)(2.0 * M_PI * sFrac);
            float w = 0.0010f * sinf(ang * 5.0f + 0.7f) + 0.0005f * cosf(ang * 9.0f - 1.2f);
            float yb = y0 + (waveBot ? w : 0.0f);
            float yt = y1 + (waveTop ? w : 0.0f);
            float y = yb + (yt - yb) * v;
            float clod = (microMM > 0.0f) ? (microMM * 0.001f * sinf(ang * 13.0f + iv * 2.1f) * cosf(ang * 7.0f - iv * 1.4f)) : 0.0f;
            float r = [self conformalRadiusAtY:y inset:insetM] - fmaxf(0.0f, clod);
            float ca = cosf(ang), sa = sinf(ang);
            verts.push_back(SCNVector3Make(r * ca, y, r * sa));
            norms.push_back(SCNVector3Make(ca, 0.0f, sa));
            uvs.push_back(CGPointMake(sFrac * tileU, v * tileV));
        }
    }

    int stride = radialSegs + 1;
    for (int iv = 0; iv < vRings; ++iv) {
        for (int is = 0; is < radialSegs; ++is) {
            int32_t a = iv * stride + is, b = a + 1;
            int32_t c = (iv + 1) * stride + is, d = c + 1;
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
    return [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc] elements:@[elem]];
}

- (void)addConformalLayerNodeFromY:(float)y0
                               toY:(float)y1
                             inset:(float)insetM
                        waveBottom:(BOOL)waveBot
                           waveTop:(BOOL)waveTop
                       microBumpMM:(float)microMM
                             tileU:(float)tileU
                             tileV:(float)tileV
                        castsShadow:(BOOL)castsShadow
                          material:(SCNMaterial *)mat {
    SCNGeometry *geom = [self buildConformalLayerFromY:y0 toY:y1 inset:insetM waveBottom:waveBot waveTop:waveTop microBumpMM:microMM tileU:tileU tileV:tileV];
    geom.materials = @[mat];
    SCNNode *node = [SCNNode nodeWithGeometry:geom];
    node.castsShadow = castsShadow;
    [_rootNode addChildNode:node];
}

- (SCNNode *)buildVolcanicDrainagePileFromY:(float)y0 toY:(float)y1 {
    float spanH = fmaxf(0.004f, y1 - y0);
    int rows = MIN(5, MAX(3, (int)ceilf(spanH / 0.0056f)));

    std::vector<SCNVector3> verts, norms, colors;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> indices;

    // 1) Varied porous rounded volcanic lava/scoria rocks + river stones (smooth organic UVs + porous normal map)
    for (int row = 0; row < rows; ++row) {
        float rowFrac = (row + 0.5f) / (float)rows;
        float yCenter = y0 + rowFrac * spanH;
        float rWall = [self conformalRadiusAtY:yCenter inset:kWallInsetM];
        float circum = (float)(2.0 * M_PI * rWall);
        int cols = MAX(16, (int)(circum / 0.0092f));
        float anglePhase = (row % 2) * ((float)M_PI / cols);

        for (int col = 0; col < cols; ++col) {
            uint32_t seed = (uint32_t)(row * 131 + col * 19 + 4001);
            float ang = anglePhase + ((float)col / cols) * (float)(2.0 * M_PI)
                      + (EBSoilRand(seed + 1u) - 0.5f) * (1.2f / cols);
            float yJit = (EBSoilRand(seed + 2u) - 0.5f) * (spanH / (rows * 2.1f));
            float yPos = fmaxf(y0 + 0.0024f, fminf(y1 - 0.0020f, yCenter + yJit));

            float baseDiam = 0.0068f + 0.0046f * EBSoilRand(seed + 3u); // rich varied 7mm-11mm sizes
            float rx = baseDiam * (0.48f + 0.14f * EBSoilRand(seed + 4u));
            float ry = baseDiam * (0.36f + 0.14f * EBSoilRand(seed + 5u));
            float rz = baseDiam * (0.42f + 0.14f * EBSoilRand(seed + 6u));
            float maxHalf = fmaxf(rx, fmaxf(ry, rz));

            float rCenter = fmaxf(0.005f, [self conformalRadiusAtY:yPos inset:kWallInsetM] - maxHalf * 0.88f);
            SCNVector3 cPos = SCNVector3Make(rCenter * cosf(ang), yPos, rCenter * sinf(ang));

            float cr, cg, cb;
            float tone = EBSoilRand(seed + 7u);
            if (tone < 0.42f) {
                // Dark porous volcanic basalt scoria (matte charcoal brown-gray)
                float d = 0.16f + 0.09f * EBSoilRand(seed + 8u);
                cr = d * 1.08f; cg = d * 0.98f; cb = d * 0.94f;
            } else if (tone < 0.80f) {
                // Red-rust porous volcanic pumice/lava stone
                float b = EBSoilRand(seed + 8u);
                cr = 0.36f + 0.12f * b;
                cg = 0.20f + 0.07f * b;
                cb = 0.15f + 0.05f * b;
            } else {
                // Warm natural tan/slate river stone accent
                float s = 0.38f + 0.14f * EBSoilRand(seed + 8u);
                cr = s * 1.03f; cg = s * 0.97f; cb = s * 0.88f;
            }

            EBAppendOrganicVolcanicStone(verts, norms, uvs, colors, indices,
                                         cPos, rx, ry, rz,
                                         ang + EBSoilRand(seed + 9u) * 1.4f,
                                         (EBSoilRand(seed + 10u) - 0.5f) * 0.8f,
                                         (EBSoilRand(seed + 11u) - 0.5f) * 0.8f,
                                         cr, cg, cb, seed);
        }
    }

    // 2) Interstitial 3-4mm fine dark lava gravel filling air voids between larger stones
    float rMean = [self conformalRadiusAtY:(y0 + y1) * 0.5f inset:kWallInsetM];
    int gravelCount = MAX(90, (int)((2.0 * M_PI * rMean) / 0.0036f));
    for (int g = 0; g < gravelCount; ++g) {
        uint32_t seed = (uint32_t)(g * 73 + 17001);
        float ang = ((float)g / gravelCount) * (float)(2.0 * M_PI) + EBSoilRand(seed + 1u) * 0.25f;
        float yPos = y0 + 0.0018f + (spanH - 0.0034f) * EBSoilRand(seed + 2u);
        float rad = 0.0018f + 0.0010f * EBSoilRand(seed + 3u);
        float rCenter = fmaxf(0.005f, [self conformalRadiusAtY:yPos inset:kWallInsetM] - rad * 1.15f);
        float d = 0.14f + 0.10f * EBSoilRand(seed + 4u);
        EBAppendOrganicVolcanicStone(verts, norms, uvs, colors, indices,
                                     SCNVector3Make(rCenter * cosf(ang), yPos, rCenter * sinf(ang)),
                                     rad * 1.15f, rad * 0.85f, rad,
                                     EBSoilRand(seed + 5u) * 3.0f, EBSoilRand(seed + 6u) * 2.0f, 0.0f,
                                     d * 1.06f, d * 0.98f, d * 0.92f, seed);
    }

    if (verts.empty()) { return [SCNNode node]; }

    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithVertices:verts.data() count:verts.size()];
    SCNGeometrySource *nSrc = [SCNGeometrySource geometrySourceWithNormals:norms.data() count:norms.size()];
    SCNGeometrySource *tSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:uvs.data() count:uvs.size()];
    SCNGeometrySource *cSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:colors.data() length:colors.size() * sizeof(SCNVector3)]
                                                               semantic:SCNGeometrySourceSemanticColor
                                                            vectorCount:colors.size()
                                                        floatComponents:YES
                                                    componentsPerVector:3
                                                      bytesPerComponent:sizeof(float)
                                                             dataOffset:0
                                                             dataStride:sizeof(SCNVector3)];
    SCNGeometryElement *elem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:indices.data()
                                                                                         length:indices.size() * sizeof(int32_t)]
                                                             primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                            primitiveCount:indices.size() / 3
                                                             bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *geom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc, cSrc] elements:@[elem]];
    SCNMaterial *mat = [SCNMaterial material];
    mat.lightingModelName = SCNLightingModelPhysicallyBased;
    mat.diffuse.contents = [UIColor whiteColor];
    mat.normal.contents = [EBProceduralTextures volcanicRockNormalTexture];
    mat.normal.intensity = 1.25;
    mat.roughness.contents = @(0.90);
    mat.metalness.contents = @(0.02);
    geom.materials = @[mat];

    SCNNode *node = [SCNNode nodeWithGeometry:geom];
    node.castsShadow = YES;
    return node;
}

- (SCNNode *)buildCharcoalChipsFromY:(float)y0 toY:(float)y1 {
    float spanH = fmaxf(0.004f, y1 - y0);
    int rows = MIN(4, MAX(2, (int)ceilf(spanH / 0.0042f)));

    std::vector<SCNVector3> verts, norms, colors;
    std::vector<int32_t> indices;

    for (int row = 0; row < rows; ++row) {
        float yCenter = y0 + ((row + 0.5f) / rows) * spanH;
        float rWall = [self conformalRadiusAtY:yCenter inset:kWallInsetM];
        int cols = MAX(20, (int)((2.0 * M_PI * rWall) / 0.0052f));
        float phase = (row % 2) * ((float)M_PI / cols);

        for (int col = 0; col < cols; ++col) {
            uint32_t seed = (uint32_t)(row * 131 + col * 19 + 9001);
            float ang = phase + ((float)col / cols) * (float)(2.0 * M_PI) + (EBSoilRand(seed + 1u) - 0.5f) * (1.2f / cols);
            float yPos = fmaxf(y0 + 0.0014f, fminf(y1 - 0.0012f, yCenter + (EBSoilRand(seed + 2u) - 0.5f) * 0.0018f));
            float rx = 0.0024f + 0.0015f * EBSoilRand(seed + 3u);
            float ry = 0.0016f + 0.0009f * EBSoilRand(seed + 4u);
            float rz = 0.0021f + 0.0013f * EBSoilRand(seed + 5u);
            float maxHalf = fmaxf(rx, fmaxf(ry, rz));
            float rCenter = fmaxf(0.005f, [self conformalRadiusAtY:yPos inset:kWallInsetM] - maxHalf * 0.85f);
            float v = 0.055f + 0.105f * EBSoilRand(seed + 6u);
            EBAppendFacetedRock(verts, norms, colors, indices,
                                SCNVector3Make(rCenter * cosf(ang), yPos, rCenter * sinf(ang)),
                                rx, ry, rz,
                                ang + EBSoilRand(seed + 7u) * 2.0f,
                                EBSoilRand(seed + 8u) * 1.6f,
                                EBSoilRand(seed + 9u) * 1.6f,
                                v, v * 1.03f, v * 1.09f, seed);
        }
    }

    if (verts.empty()) { return [SCNNode node]; }
    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithVertices:verts.data() count:verts.size()];
    SCNGeometrySource *nSrc = [SCNGeometrySource geometrySourceWithNormals:norms.data() count:norms.size()];
    SCNGeometrySource *cSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:colors.data() length:colors.size() * sizeof(SCNVector3)]
                                                               semantic:SCNGeometrySourceSemanticColor
                                                            vectorCount:colors.size()
                                                        floatComponents:YES
                                                    componentsPerVector:3
                                                      bytesPerComponent:sizeof(float)
                                                             dataOffset:0
                                                             dataStride:sizeof(SCNVector3)];
    SCNGeometryElement *elem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:indices.data()
                                                                                         length:indices.size() * sizeof(int32_t)]
                                                             primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                            primitiveCount:indices.size() / 3
                                                             bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *geom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, cSrc] elements:@[elem]];
    SCNMaterial *mat = [SCNMaterial material];
    mat.lightingModelName = SCNLightingModelPhysicallyBased;
    mat.diffuse.contents = [UIColor whiteColor];
    mat.roughness.contents = @(0.32);
    mat.metalness.contents = @(0.08);
    geom.materials = @[mat];
    SCNNode *node = [SCNNode nodeWithGeometry:geom];
    node.castsShadow = YES;
    return node;
}

- (void)buildConformalLayersDrainH:(float)drainH
                             charH:(float)charH
                              subH:(float)subH
                       barrierType:(NSInteger)barrierType {
    float curY = kSoilBaseY;

    if (drainH > 0.002f) {
        SCNMaterial *coreMat = [SCNMaterial material];
        coreMat.lightingModelName = SCNLightingModelPhysicallyBased;
        coreMat.diffuse.contents = [UIColor colorWithRed:0.06 green:0.05 blue:0.045 alpha:1.0];
        coreMat.roughness.contents = @(0.95);
        [self addConformalLayerNodeFromY:curY toY:curY + drainH
                                   inset:0.0085f
                              waveBottom:NO waveTop:YES
                             microBumpMM:0.0f
                                   tileU:1.0f tileV:1.0f
                             castsShadow:YES
                                material:coreMat];

        [_rootNode addChildNode:[self buildVolcanicDrainagePileFromY:curY toY:curY + drainH]];
        curY += drainH;

        if (barrierType > 0) {
            float meshH = 0.0018f;
            SCNMaterial *meshMat = [SCNMaterial material];
            meshMat.lightingModelName = SCNLightingModelPhysicallyBased;
            meshMat.diffuse.contents = [EBProceduralTextures meshBarrierTexture];
            meshMat.diffuse.wrapS = SCNWrapModeRepeat;
            meshMat.diffuse.wrapT = SCNWrapModeRepeat;
            meshMat.roughness.contents = @(0.88);
            [self addConformalLayerNodeFromY:curY toY:curY + meshH
                                       inset:kWallInsetM
                                  waveBottom:YES waveTop:YES
                                 microBumpMM:0.0f
                                       tileU:6.0f tileV:0.5f
                                 castsShadow:NO
                                    material:meshMat];
            curY += meshH;
        }
    }

    if (charH > 0.002f) {
        SCNMaterial *charCoreMat = [SCNMaterial material];
        charCoreMat.lightingModelName = SCNLightingModelPhysicallyBased;
        charCoreMat.diffuse.contents = [UIColor colorWithRed:0.04 green:0.04 blue:0.05 alpha:1.0];
        charCoreMat.roughness.contents = @(0.65);
        [self addConformalLayerNodeFromY:curY toY:curY + charH
                                   inset:0.0065f
                              waveBottom:YES waveTop:YES
                             microBumpMM:0.0f
                                   tileU:1.0f tileV:1.0f
                             castsShadow:YES
                                material:charCoreMat];

        [_rootNode addChildNode:[self buildCharcoalChipsFromY:curY toY:curY + charH]];
        curY += charH;
    }

    _soilMaterial = [SCNMaterial material];
    _soilMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    _soilMaterial.diffuse.contents = [EBProceduralTextures humusSoilDiffuseTexture];
    _soilMaterial.diffuse.wrapS = SCNWrapModeRepeat;
    _soilMaterial.diffuse.wrapT = SCNWrapModeRepeat;
    _soilMaterial.normal.contents = [EBProceduralTextures humusSoilNormalTexture];
    _soilMaterial.normal.wrapS = SCNWrapModeRepeat;
    _soilMaterial.normal.wrapT = SCNWrapModeRepeat;
    _soilMaterial.normal.intensity = 1.25;
    _soilMaterial.roughness.contents = @(0.90);
    _soilMaterial.shaderModifiers = [EBShaderModifiers soilProfileModifiers];
    [_soilMaterial setValue:@(0.4f) forKey:@"eb_moisture"];
    [_soilMaterial setValue:@(0.0f) forKey:@"eb_anaerobic"];

    float rMid = [self conformalRadiusAtY:(curY + _soilTopY) * 0.5f inset:kWallInsetM];
    float tileU = fmaxf(4.0f, (float)(2.0 * M_PI * rMid) / 0.055f);
    float tileV = fmaxf(0.8f, subH / 0.055f);
    [self addConformalLayerNodeFromY:curY toY:_soilTopY
                               inset:kWallInsetM
                          waveBottom:(drainH > 0.002f || charH > 0.002f) waveTop:NO
                         microBumpMM:0.55f
                               tileU:tileU tileV:tileV
                         castsShadow:YES
                            material:_soilMaterial];
}

- (void)buildTopsoilTerrainAndDecor {
    float rTop = [self conformalRadiusAtY:_soilTopY];
    const int radialSegs = 40;
    const int ringSteps = 8;

    std::vector<SCNVector3> verts, norms;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> indices;

    for (int ir = 0; ir <= ringSteps; ++ir) {
        float rf = (float)ir / (float)ringSteps;
        float r = rf * rTop;
        for (int is = 0; is <= radialSegs; ++is) {
            float ang = (float)(2.0 * M_PI * is / radialSegs);
            float x = r * cosf(ang), z = r * sinf(ang);
            float edgeTaper = 1.0f - powf(rf, 3.0f);
            float hOff = EBTopsoilHeightOffset(x, z) * edgeTaper;
            verts.push_back(SCNVector3Make(x, _soilTopY + hOff, z));

            float dx = (EBTopsoilHeightOffset(x + 0.002f, z) - EBTopsoilHeightOffset(x - 0.002f, z)) * 250.0f * edgeTaper;
            float dz = (EBTopsoilHeightOffset(x, z + 0.002f) - EBTopsoilHeightOffset(x, z - 0.002f)) * 250.0f * edgeTaper;
            float len = sqrtf(dx * dx + 1.0f + dz * dz);
            norms.push_back(SCNVector3Make(-dx / len, 1.0f / len, -dz / len));
            uvs.push_back(CGPointMake(0.5 + (x / (rTop * 2.0f)) * 2.0f, 0.5 + (z / (rTop * 2.0f)) * 2.0f));
        }
    }

    int stride = radialSegs + 1;
    for (int ir = 0; ir < ringSteps; ++ir) {
        for (int is = 0; is < radialSegs; ++is) {
            int32_t a = ir * stride + is, b = a + 1;
            int32_t c = (ir + 1) * stride + is, d = c + 1;
            indices.push_back(a); indices.push_back(d); indices.push_back(c);
            indices.push_back(a); indices.push_back(b); indices.push_back(d);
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
    SCNGeometry *topGeom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc] elements:@[elem]];
    topGeom.materials = @[_soilMaterial];

    SCNNode *topNode = [SCNNode nodeWithGeometry:topGeom];
    topNode.castsShadow = NO;
    [_rootNode addChildNode:topNode];

    // 48 loose 3D soil clods + cream perlite grains + sculpted miniature Seiryu limestone rocks batched together
    std::vector<SCNVector3> dVerts, dNorms, dColors;
    std::vector<int32_t> dIndices;
    for (int k = 0; k < 48; ++k) {
        uint32_t seed = (uint32_t)(k * 97 + 1234);
        float rf = 0.14f + 0.74f * sqrtf(EBSoilRand(seed + 1u));
        float ang = EBSoilRand(seed + 2u) * (float)(2.0 * M_PI);
        float px = rTop * rf * cosf(ang);
        float pz = rTop * rf * sinf(ang);
        float py = [self topsoilYAtX:px z:pz];
        BOOL isPerlite = (k % 5 == 0);
        float rad = isPerlite ? 0.0014f : (0.0018f + 0.0015f * EBSoilRand(seed + 3u));
        float cr = isPerlite ? 0.85f : (0.18f + 0.08f * EBSoilRand(seed + 4u));
        float cg = isPerlite ? 0.82f : (0.13f + 0.06f * EBSoilRand(seed + 4u));
        float cb = isPerlite ? 0.76f : (0.09f + 0.04f * EBSoilRand(seed + 4u));
        EBAppendFacetedRock(dVerts, dNorms, dColors, dIndices,
                            SCNVector3Make(px, py + rad * 0.35f, pz),
                            rad, rad * 0.70f, rad * 0.90f,
                            ang, EBSoilRand(seed + 5u), EBSoilRand(seed + 6u),
                            cr, cg, cb, seed);
    }

    // 2 jagged aquascape Seiryu/slate hardscape rocks nestled into soil away from stems
    struct AquascapeSpec { float rFrac; float ang; float rx; float ry; float rz; };
    AquascapeSpec aqua[2] = {
        {0.50f, 0.88f, rTop * 0.19f, rTop * 0.13f, rTop * 0.14f},
        {0.54f, 3.05f, rTop * 0.14f, rTop * 0.10f, rTop * 0.11f},
    };
    for (int i = 0; i < 2; ++i) {
        float d = rTop * aqua[i].rFrac;
        float ang = aqua[i].ang;
        float px = d * cosf(ang), pz = d * sinf(ang);
        for (NSValue *v in _avoidXZPoints) {
            CGPoint pt = v.CGPointValue;
            if (hypot(px - pt.x, pz - pt.y) < aqua[i].rx + 0.012f) {
                ang += 0.72f;
                px = d * cosf(ang); pz = d * sinf(ang);
                break;
            }
        }
        float py = [self topsoilYAtX:px z:pz];
        EBAppendFacetedRock(dVerts, dNorms, dColors, dIndices,
                            SCNVector3Make(px, py + aqua[i].ry * 0.36f, pz),
                            aqua[i].rx, aqua[i].ry, aqua[i].rz,
                            ang + 0.6f, 0.18f, -0.14f,
                            0.30f, 0.33f, 0.36f, (uint32_t)(7700 + i * 313));
    }

    SCNGeometrySource *cvSrc = [SCNGeometrySource geometrySourceWithVertices:dVerts.data() count:dVerts.size()];
    SCNGeometrySource *cnSrc = [SCNGeometrySource geometrySourceWithNormals:dNorms.data() count:dNorms.size()];
    SCNGeometrySource *ccSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:dColors.data() length:dColors.size() * sizeof(SCNVector3)]
                                                                semantic:SCNGeometrySourceSemanticColor
                                                             vectorCount:dColors.size()
                                                         floatComponents:YES
                                                     componentsPerVector:3
                                                       bytesPerComponent:sizeof(float)
                                                              dataOffset:0
                                                              dataStride:sizeof(SCNVector3)];
    SCNGeometryElement *ceElem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:dIndices.data()
                                                                                           length:dIndices.size() * sizeof(int32_t)]
                                                               primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                              primitiveCount:dIndices.size() / 3
                                                               bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *crumbGeom = [SCNGeometry geometryWithSources:@[cvSrc, cnSrc, ccSrc] elements:@[ceElem]];
    SCNMaterial *crumbMat = [SCNMaterial material];
    crumbMat.lightingModelName = SCNLightingModelPhysicallyBased;
    crumbMat.diffuse.contents = [UIColor whiteColor];
    crumbMat.roughness.contents = @(0.88);
    crumbGeom.materials = @[crumbMat];
    SCNNode *crumbNode = [SCNNode nodeWithGeometry:crumbGeom];
    crumbNode.castsShadow = YES;
    [_rootNode addChildNode:crumbNode];

    // 1 miniature natural driftwood accent twig resting obliquely across topsoil
    float twigAng = 4.6f;
    float tx = rTop * 0.42f * cosf(twigAng);
    float tz = rTop * 0.42f * sinf(twigAng);
    float ty = [self topsoilYAtX:tx z:tz];
    SCNCylinder *twig = [SCNCylinder cylinderWithRadius:0.0026 height:rTop * 0.46f];
    twig.radialSegmentCount = 10;
    SCNMaterial *twigMat = [SCNMaterial material];
    twigMat.lightingModelName = SCNLightingModelPhysicallyBased;
    twigMat.diffuse.contents = [UIColor colorWithRed:0.32 green:0.24 blue:0.17 alpha:1.0];
    twigMat.normal.contents = [EBProceduralTextures woodDeskNormalTexture];
    twigMat.roughness.contents = @(0.88);
    twig.materials = @[twigMat];
    SCNNode *twigNode = [SCNNode nodeWithGeometry:twig];
    twigNode.position = SCNVector3Make(tx, ty + 0.0028f, tz);
    twigNode.eulerAngles = SCNVector3Make(1.36f, twigAng + 0.8f, 0.25f);
    twigNode.castsShadow = YES;
    [_rootNode addChildNode:twigNode];
}

- (void)buildPerimeterRoots {
    SCNMaterial *rootMat = [SCNMaterial material];
    rootMat.diffuse.contents = [UIColor colorWithRed:0.78 green:0.70 blue:0.52 alpha:0.76];
    rootMat.roughness.contents = @(0.75);

    const int rootStrands = 7;
    for (int i = 0; i < rootStrands; ++i) {
        double baseAngle = (2.0 * M_PI * i) / rootStrands + 0.35;
        const int pts = 7;
        SCNVector3 verts[pts];
        for (int k = 0; k < pts; ++k) {
            double frac = (double)k / (pts - 1);
            double ang = baseAngle + sin(frac * 4.5 + i) * 0.16;
            float y = kSoilBaseY + _soilHeight * (0.94f - 0.38f * (float)frac);
            float r = [self conformalRadiusAtY:y] + 0.0002f;
            verts[k] = SCNVector3Make((float)(r * cos(ang)), y, (float)(r * sin(ang)));
        }
        int32_t indices[(pts - 1) * 2];
        for (int k = 0; k < pts - 1; ++k) {
            indices[k * 2 + 0] = k;
            indices[k * 2 + 1] = k + 1;
        }
        SCNGeometrySource *src = [SCNGeometrySource geometrySourceWithVertices:verts count:pts];
        SCNGeometryElement *elem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:indices length:sizeof(indices)]
                                                                 primitiveType:SCNGeometryPrimitiveTypeLine
                                                                primitiveCount:pts - 1
                                                                 bytesPerIndex:sizeof(int32_t)];
        SCNGeometry *lineGeom = [SCNGeometry geometryWithSources:@[src] elements:@[elem]];
        lineGeom.materials = @[rootMat];
        SCNNode *node = [SCNNode nodeWithGeometry:lineGeom];
        [_rootNode addChildNode:node];
    }
}

- (void)buildMoldOverlay {
    float rTop = [self conformalRadiusAtY:_soilTopY] * 0.94f;
    SCNCylinder *cap = [SCNCylinder cylinderWithRadius:rTop height:0.0012];
    cap.radialSegmentCount = 36;
    _moldOverlayMaterial = [SCNMaterial material];
    _moldOverlayMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    _moldOverlayMaterial.diffuse.contents = [UIColor clearColor];
    _moldOverlayMaterial.transparent.contents = [UIColor clearColor];
    _moldOverlayMaterial.transparencyMode = SCNTransparencyModeAOne;
    _moldOverlayMaterial.roughness.contents = @(0.92);
    _moldOverlayMaterial.writesToDepthBuffer = NO;
    cap.materials = @[_moldOverlayMaterial];

    _moldOverlayNode = [SCNNode nodeWithGeometry:cap];
    _moldOverlayNode.position = SCNVector3Make(0, _soilTopY + 0.0025f, 0);
    _moldOverlayNode.hidden = YES;
    [_rootNode addChildNode:_moldOverlayNode];
}

- (void)buildMossCushions {
    float rTop = [self conformalRadiusAtY:_soilTopY];
    _mossCushionsRoot = [SCNNode node];
    _mossBedMaterial = [SCNMaterial material];
    _mossBedMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    _mossBedMaterial.diffuse.contents = [EBProceduralTextures mossDiffuseTexture];
    _mossBedMaterial.diffuse.wrapS = SCNWrapModeRepeat;
    _mossBedMaterial.diffuse.wrapT = SCNWrapModeRepeat;
    _mossBedMaterial.normal.contents = [EBProceduralTextures volcanicRockNormalTexture];
    _mossBedMaterial.normal.intensity = 1.1;
    _mossBedMaterial.roughness.contents = @(0.96);

    // 1) Organic uneven moss-bed mounds + 2) ~320 upright micro-tuft gametophyte blades batched in 1 geometry
    std::vector<SCNVector3> bedVerts, bedNorms;
    std::vector<CGPoint> bedUVs;
    std::vector<int32_t> bedIndices;

    std::vector<SCNVector3> sprigVerts, sprigNorms, sprigCols;
    std::vector<int32_t> sprigIndices;

    for (int i = 0; i < kMossCushionCount; ++i) {
        double angCenter = (2.0 * M_PI * i) / kMossCushionCount + (i % 2) * 0.34;
        float distFrac = (i == 0) ? 0.14f : (0.32f + 0.30f * ((i % 3) / 2.0f));
        float rCushion = fminf(rTop * 0.25f, rTop * (0.19f + 0.06f * (i % 2)));
        float mx = rTop * distFrac * cosf((float)angCenter);
        float mz = rTop * distFrac * sinf((float)angCenter);

        const int rings = 4, segs = 12;
        int32_t bBase = (int32_t)bedVerts.size();
        for (int ir = 0; ir <= rings; ++ir) {
            float rf = (float)ir / rings;
            for (int is = 0; is <= segs; ++is) {
                float u = (float)is / segs;
                float th = u * (float)(2.0 * M_PI);
                float lobe = 0.78f + 0.28f * sinf(th * 3.0f + i * 1.4f) + 0.14f * cosf(th * 5.0f - i);
                float rr = rf * rCushion * lobe;
                float vx = mx + rr * cosf(th);
                float vz = mz + rr * sinf(th);
                // Keep moss mound strictly inside soil boundary
                float dMax = hypotf(vx, vz);
                if (dMax > rTop * 0.88f && dMax > 1e-4f) {
                    vx *= (rTop * 0.88f) / dMax;
                    vz *= (rTop * 0.88f) / dMax;
                }
                float dome = (1.0f - rf * rf) * rCushion * 0.28f * (0.85f + 0.20f * sinf(vx * 180.0f));
                float baseY = [self topsoilYAtX:vx z:vz];
                bedVerts.push_back(SCNVector3Make(vx, baseY + dome - 0.0005f, vz));
                bedNorms.push_back(SCNVector3Make(cosf(th) * rf * 0.4f, 0.92f, sinf(th) * rf * 0.4f));
                bedUVs.push_back(CGPointMake(0.5 + vx * 28.0, 0.5 + vz * 28.0));
            }
        }
        int bStride = segs + 1;
        for (int ir = 0; ir < rings; ++ir) {
            for (int is = 0; is < segs; ++is) {
                int32_t a = bBase + ir * bStride + is, b = a + 1;
                int32_t c = a + bStride, d = c + 1;
                bedIndices.push_back(a); bedIndices.push_back(d); bedIndices.push_back(c);
                bedIndices.push_back(a); bedIndices.push_back(b); bedIndices.push_back(d);
            }
        }

        // Scatter 36 tiny upright fuzzy moss gametophyte sprigs per mound (324 tufts total)
        for (int sp = 0; sp < 36; ++sp) {
            uint32_t seed = (uint32_t)(i * 317 + sp * 29 + 555);
            float sf = sqrtf(EBSoilRand(seed + 1u)) * 0.82f;
            float sa = EBSoilRand(seed + 2u) * (float)(2.0 * M_PI);
            float sx = mx + rCushion * sf * cosf(sa);
            float sz = mz + rCushion * sf * sinf(sa);
            float sd = hypotf(sx, sz);
            if (sd > rTop * 0.86f) { continue; }

            float sy = [self topsoilYAtX:sx z:sz] + (1.0f - sf * sf) * rCushion * 0.26f;
            float bladeH = 0.0022f + 0.0022f * EBSoilRand(seed + 3u);
            float bladeW = 0.0010f + 0.0005f * EBSoilRand(seed + 4u);
            float yaw = EBSoilRand(seed + 5u) * (float)M_PI;
            float leanX = (EBSoilRand(seed + 6u) - 0.5f) * 0.0014f;
            float leanZ = (EBSoilRand(seed + 7u) - 0.5f) * 0.0014f;

            float wx = cosf(yaw) * bladeW * 0.5f;
            float wz = sinf(yaw) * bladeW * 0.5f;
            int32_t vBase = (int32_t)sprigVerts.size();
            SCNVector3 p0 = SCNVector3Make(sx - wx, sy - 0.0003f, sz - wz);
            SCNVector3 p1 = SCNVector3Make(sx + wx, sy - 0.0003f, sz + wz);
            SCNVector3 p2 = SCNVector3Make(sx + leanX, sy + bladeH, sz + leanZ);
            SCNVector3 colBot = SCNVector3Make(0.11f, 0.25f, 0.09f);
            float tipBright = 0.85f + 0.25f * EBSoilRand(seed + 8u);
            SCNVector3 colTop = SCNVector3Make(0.32f * tipBright, 0.54f * tipBright, 0.18f * tipBright);
            SCNVector3 upN = SCNVector3Make(-sinf(yaw) * 0.3f, 0.94f, cosf(yaw) * 0.3f);

            sprigVerts.push_back(p0); sprigVerts.push_back(p1); sprigVerts.push_back(p2);
            sprigNorms.push_back(upN); sprigNorms.push_back(upN); sprigNorms.push_back(upN);
            sprigCols.push_back(colBot); sprigCols.push_back(colBot); sprigCols.push_back(colTop);
            sprigIndices.push_back(vBase); sprigIndices.push_back(vBase + 1); sprigIndices.push_back(vBase + 2);
        }
    }

    SCNGeometrySource *bvSrc = [SCNGeometrySource geometrySourceWithVertices:bedVerts.data() count:bedVerts.size()];
    SCNGeometrySource *bnSrc = [SCNGeometrySource geometrySourceWithNormals:bedNorms.data() count:bedNorms.size()];
    SCNGeometrySource *btSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:bedUVs.data() count:bedUVs.size()];
    SCNGeometryElement *bElem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:bedIndices.data()
                                                                                          length:bedIndices.size() * sizeof(int32_t)]
                                                              primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                             primitiveCount:bedIndices.size() / 3
                                                              bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *bedGeom = [SCNGeometry geometryWithSources:@[bvSrc, bnSrc, btSrc] elements:@[bElem]];
    bedGeom.materials = @[_mossBedMaterial];
    SCNNode *bedNode = [SCNNode nodeWithGeometry:bedGeom];
    bedNode.castsShadow = NO;
    [_mossCushionsRoot addChildNode:bedNode];

    if (!sprigVerts.empty()) {
        SCNGeometrySource *svSrc = [SCNGeometrySource geometrySourceWithVertices:sprigVerts.data() count:sprigVerts.size()];
        SCNGeometrySource *snSrc = [SCNGeometrySource geometrySourceWithNormals:sprigNorms.data() count:sprigNorms.size()];
        SCNGeometrySource *scSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:sprigCols.data() length:sprigCols.size() * sizeof(SCNVector3)]
                                                                    semantic:SCNGeometrySourceSemanticColor
                                                                 vectorCount:sprigCols.size()
                                                             floatComponents:YES
                                                         componentsPerVector:3
                                                           bytesPerComponent:sizeof(float)
                                                                  dataOffset:0
                                                                  dataStride:sizeof(SCNVector3)];
        SCNGeometryElement *sElem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:sprigIndices.data()
                                                                                              length:sprigIndices.size() * sizeof(int32_t)]
                                                                  primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                 primitiveCount:sprigIndices.size() / 3
                                                                  bytesPerIndex:sizeof(int32_t)];
        SCNGeometry *sprigGeom = [SCNGeometry geometryWithSources:@[svSrc, snSrc, scSrc] elements:@[sElem]];
        SCNMaterial *sprigMat = [SCNMaterial material];
        sprigMat.lightingModelName = SCNLightingModelPhysicallyBased;
        sprigMat.diffuse.contents = [UIColor whiteColor];
        sprigMat.roughness.contents = @(0.92);
        sprigMat.doubleSided = YES;
        sprigGeom.materials = @[sprigMat];
        SCNNode *sprigNode = [SCNNode nodeWithGeometry:sprigGeom];
        sprigNode.castsShadow = NO;
        [_mossCushionsRoot addChildNode:sprigNode];
    }

    _mossCushionsRoot.hidden = YES;
    [_rootNode addChildNode:_mossCushionsRoot];
}

- (void)updateWithVisualState:(EBVisualState *)state moldTexture:(UIImage *)moldTexture {
    [_soilMaterial setValue:@((float)state.soilMeanMoisture) forKey:@"eb_moisture"];
    [_soilMaterial setValue:@((float)state.soilMeanAnaerobic) forKey:@"eb_anaerobic"];

    double mossHealth = 0.0;
    BOOL hasMoss = NO;
    for (EBPlantVisualState *p in state.plants) {
        if (p.speciesIndex == 6 || p.speciesIndex == 7) {
            hasMoss = YES;
            mossHealth = MAX(mossHealth, p.alive ? p.health : 0.0);
        }
    }
    _mossCushionsRoot.hidden = (!hasMoss || mossHealth <= 0.02);
    if (hasMoss) {
        double h = fmin(1.0, fmax(0.0, mossHealth));
        _mossBedMaterial.multiply.contents = [UIColor colorWithRed:(0.75 + 0.25 * h)
                                                             green:(0.72 + 0.28 * h)
                                                              blue:(0.58 + 0.42 * h)
                                                             alpha:1.0];
    }

    if (moldTexture && state.maxMoldCoverage > 0.02) {
        _moldOverlayNode.hidden = NO;
        _moldOverlayMaterial.diffuse.contents = moldTexture;
        _moldOverlayMaterial.transparent.contents = moldTexture;
    } else {
        _moldOverlayNode.hidden = YES;
    }
}

@end
