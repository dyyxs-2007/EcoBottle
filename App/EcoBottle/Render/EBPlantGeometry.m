#import "EBPlantGeometry.h"
#import "EBProceduralTextures.h"
#import "EBShaderModifiers.h"
#include <math.h>
#include <stdint.h>

static const NSUInteger kEBMaxPooledLeaves = 28;
static const NSUInteger kEBStemSegments = 4;
static const NSInteger kEBNumSideBranches = 2;

static inline float EBLeafRand(NSInteger seedA, NSUInteger seedB, NSUInteger salt) {
    uint32_t h = (uint32_t)(seedA * 2654435761u ^ (uint32_t)seedB * 2246822519u ^ (uint32_t)salt * 3266489917u);
    h = (h ^ (h >> 15)) * 668265263u;
    h ^= (h >> 13);
    return (float)(h & 0xFFFFu) / 65535.0f;
}

static inline float EBLeafContourHalfWidth(NSInteger speciesCode, float v) {
    float vc = fmaxf(0.0f, fminf(1.0f, v));
    float env = 0.0f;
    if (speciesCode == 1) {
        float s = sinf(powf(vc, 0.78f) * (float)M_PI);
        env = powf(fmaxf(0.0f, s), 0.86f) * (1.0f - 0.10f * vc);
    } else if (speciesCode == 5) {
        float s = sinf(powf(vc, 0.62f) * (float)M_PI);
        env = powf(fmaxf(0.0f, s), 0.72f);
    } else if (speciesCode == 9) {
        float s = sinf(powf(vc, 0.84f) * (float)M_PI);
        env = powf(fmaxf(0.0f, s), 0.76f);
    } else if (speciesCode == 10) {
        float s = sinf(powf(vc, 0.72f) * (float)M_PI);
        env = powf(fmaxf(0.0f, s), 0.78f) * (1.0f - 0.14f * vc);
    } else if (speciesCode == 11) {
        float s = sinf(powf(vc, 0.58f) * (float)M_PI);
        env = powf(fmaxf(0.0f, s), 0.54f);
    } else if (speciesCode == 12) {
        env = powf(fmaxf(0.0f, 1.0f - vc * 0.88f), 0.42f) * (0.36f + 0.64f * sinf(powf(vc, 0.62f) * (float)M_PI));
    } else if (speciesCode == 13) {
        env = powf(fmaxf(0.0f, 1.0f - vc * 0.92f), 0.55f) * (0.45f + 0.55f * sinf(powf(vc, 0.45f) * (float)M_PI));
    } else {
        float s = sinf(powf(vc, 0.78f) * (float)M_PI);
        env = powf(fmaxf(0.0f, s), 0.72f) * (1.0f - 0.06f * vc);
    }
    return fmaxf(0.055f, env);
}

static inline void EBAppendFloat3(NSMutableData *buf, float x, float y, float z) {
    float v[3] = {x, y, z};
    [buf appendBytes:v length:sizeof(v)];
}

static inline void EBAppendFloat2(NSMutableData *buf, float u, float v) {
    float t[2] = {u, v};
    [buf appendBytes:t length:sizeof(t)];
}

static inline void EBAppendColor4(NSMutableData *buf, float r, float g, float b, float a) {
    float c[4] = {r, g, b, a};
    [buf appendBytes:c length:sizeof(c)];
}

static inline void EBAppendTri(NSMutableData *buf, int32_t a, int32_t b, int32_t c) {
    int32_t tri[3] = {a, b, c};
    [buf appendBytes:tri length:sizeof(tri)];
}

static void EBAppendTubeSegment(NSMutableData *verts, NSMutableData *norms, NSMutableData *uvs,
                                NSMutableData *cols, NSMutableData *indices,
                                SCNVector3 p0, SCNVector3 p1, float r0, float r1,
                                int segs, int sides, float aoStart, float aoEnd) {
    int baseV = (int)(verts.length / (sizeof(float) * 3));
    float dx = p1.x - p0.x, dy = p1.y - p0.y, dz = p1.z - p0.z;
    float len = sqrtf(dx * dx + dy * dy + dz * dz);
    if (len < 1e-6f) { return; }
    float fx = dx / len, fy = dy / len, fz = dz / len;
    // Construct stable orthonormal frame (right, up) perpendicular to tangent f
    float refX = (fabsf(fy) > 0.9f) ? 1.0f : 0.0f;
    float refY = (fabsf(fy) > 0.9f) ? 0.0f : 1.0f;
    float rx = refY * fz - 0.0f * fy;
    float ry = 0.0f * fx - refX * fz;
    float rz = refX * fy - refY * fx;
    float rl = sqrtf(rx * rx + ry * ry + rz * rz);
    rx /= rl; ry /= rl; rz /= rl;
    float ux = fy * rz - fz * ry;
    float uy = fz * rx - fx * rz;
    float uz = fx * ry - fy * rx;

    for (int s = 0; s <= segs; ++s) {
        float t = (float)s / (float)segs;
        float px = p0.x + dx * t;
        float py = p0.y + dy * t + sinf(t * (float)M_PI) * len * 0.04f;
        float pz = p0.z + dz * t;
        float r = r0 + (r1 - r0) * t;
        float ao = aoStart + (aoEnd - aoStart) * t;
        for (int k = 0; k < sides; ++k) {
            float a = ((float)k / (float)sides) * (float)(M_PI * 2.0);
            float ca = cosf(a), sa = sinf(a);
            float nx = rx * ca + ux * sa;
            float ny = ry * ca + uy * sa;
            float nz = rz * ca + uz * sa;
            EBAppendFloat3(verts, px + nx * r, py + ny * r, pz + nz * r);
            EBAppendFloat3(norms, nx, ny, nz);
            EBAppendFloat2(uvs, (float)k / (float)sides, t);
            EBAppendColor4(cols, ao, ao, ao, 1.0f);
        }
    }

    for (int s = 0; s < segs; ++s) {
        for (int k = 0; k < sides; ++k) {
            int kn = (k + 1) % sides;
            int32_t a = baseV + s * sides + k;
            int32_t b = baseV + s * sides + kn;
            int32_t c = baseV + (s + 1) * sides + k;
            int32_t d = baseV + (s + 1) * sides + kn;
            EBAppendTri(indices, a, c, d);
            EBAppendTri(indices, a, d, b);
        }
    }
}

/// Appends one individual 3D V-folded lanceolate/ovate leaflet (for Spikemoss, Parlor Palm, or Moss) with real 3D keel camber.
static void EBAppend3DVFoldedLeaflet(NSMutableData *verts, NSMutableData *norms, NSMutableData *uvs,
                                     NSMutableData *cols, NSMutableData *indices,
                                     SCNVector3 origin, float yaw, float pitch, float roll,
                                     float len, float maxW, float arch, float vCamber,
                                     SCNVector3 tint, BOOL addThicknessLip) {
    const int nu = 4; // 0(left), 1, 2(midrib keel), 3, 4(right)
    const int nv = 4; // 0(base) -> 4(tip)
    int baseV = (int)(verts.length / (sizeof(float) * 3));

    float cy = cosf(yaw), sy = sinf(yaw);
    float cp = cosf(pitch), sp = sinf(pitch);
    float cr = cosf(roll), sr = sinf(roll);

    // Local frame helper: apply roll around Z, pitch around X, yaw around Y
    for (int iv = 0; iv <= nv; ++iv) {
        float v = (float)iv / (float)nv;
        float wEnv = sinf(powf(v, 0.70f) * (float)M_PI) * (1.0f - 0.14f * v);
        float zL = v * len;
        float yLBase = sinf(v * (float)M_PI * 0.85f) * arch - (v * v) * arch * 0.72f;
        for (int iu = 0; iu <= nu; ++iu) {
            float u = (float)iu / (float)nu;
            float dx = (u - 0.5f) * 2.0f; // -1..1
            float xL = dx * (maxW * 0.5f) * fmaxf(0.06f, wEnv);
            // Pronounced V-fold keel crease along dx=0 so light hits left & right facets differently
            float yL = yLBase + fabsf(dx) * vCamber * sinf(v * (float)M_PI);

            // Roll (Z)
            float x1 = xL * cr - yL * sr;
            float y1 = xL * sr + yL * cr;
            float z1 = zL;
            // Pitch (X): positive pitch tilts upward (+Y) along +Z
            float y2 = y1 * cp + z1 * sp;
            float z2 = -y1 * sp + z1 * cp;
            float x2 = x1;
            // Yaw (Y)
            float x3 = x2 * cy + z2 * sy;
            float z3 = -x2 * sy + z2 * cy;
            float y3 = y2;

            // Approximate facet normal in local space -> rotated
            float nSide = (dx < -0.05f) ? -0.42f : ((dx > 0.05f) ? 0.42f : 0.0f);
            float nlx = -nSide, nly = 0.90f, nlz = 0.06f;
            float nx1 = nlx * cr - nly * sr, ny1 = nlx * sr + nly * cr;
            float ny2 = ny1 * cp + nlz * sp, nz2 = -ny1 * sp + nlz * cp;
            float nx3 = nx1 * cy + nz2 * sy, nz3 = -nx1 * sy + nz2 * cy;

            EBAppendFloat3(verts, origin.x + x3, origin.y + y3, origin.z + z3);
            EBAppendFloat3(norms, nx3, ny2, nz3);
            EBAppendFloat2(uvs, u, 1.0f - v);
            float tipBright = 0.92f + 0.14f * v;
            EBAppendColor4(cols, fminf(1.25f, tint.x * tipBright), fminf(1.25f, tint.y * tipBright), fminf(1.25f, tint.z * tipBright), 1.0f);
        }
    }

    int stride = nu + 1;
    for (int iv = 0; iv < nv; ++iv) {
        for (int iu = 0; iu < nu; ++iu) {
            int32_t a = baseV + iv * stride + iu;
            int32_t b = a + 1;
            int32_t c = baseV + (iv + 1) * stride + iu;
            int32_t d = c + 1;
            EBAppendTri(indices, a, c, d);
            EBAppendTri(indices, a, d, b);
        }
    }

    if (addThicknessLip) {
        // Add subtle lower center midrib keel underside strip so grazing side views see real 3D thickness
        int midV = (int)(verts.length / (sizeof(float) * 3));
        float thick = len * 0.045f;
        for (int iv = 0; iv <= nv; ++iv) {
            float v = (float)iv / (float)nv;
            float zL = v * len;
            float yL = sinf(v * (float)M_PI * 0.85f) * arch - (v * v) * arch * 0.72f - thick * sinf(v * (float)M_PI);
            float y2 = yL * cp + zL * sp;
            float z2 = -yL * sp + zL * cp;
            float x3 = z2 * sy, z3 = z2 * cy;
            EBAppendFloat3(verts, origin.x + x3, origin.y + y2, origin.z + z3);
            EBAppendFloat3(norms, 0.0f, -1.0f, 0.0f);
            EBAppendFloat2(uvs, 0.5f, 1.0f - v);
            EBAppendColor4(cols, tint.x * 1.12f, tint.y * 1.10f, tint.z * 1.14f, 1.0f);
        }
        for (int iv = 0; iv < nv; ++iv) {
            int32_t cTop = baseV + iv * stride + 2;
            int32_t cNext = baseV + (iv + 1) * stride + 2;
            int32_t k0 = midV + iv, k1 = midV + iv + 1;
            EBAppendTri(indices, cTop, k1, cNext);
            EBAppendTri(indices, cTop, k0, k1);
        }
    }
}

/// Appends an individual 3D cupped scalloped Maidenhair Fern fan pinna at tip of a black wire petiolule.
static void EBAppend3DMaidenhairFanPinna(NSMutableData *verts, NSMutableData *norms, NSMutableData *uvs,
                                         NSMutableData *cols, NSMutableData *indices,
                                         SCNVector3 origin, float yaw, float pitch, float roll,
                                         float radius, SCNVector3 tint) {
    const int nArc = 6;
    int baseV = (int)(verts.length / (sizeof(float) * 3));

    float cy = cosf(yaw), sy = sinf(yaw);
    float cp = cosf(pitch), sp = sinf(pitch);
    float cr = cosf(roll), sr = sinf(roll);

    SCNVector3 (^transformVec)(float, float, float) = ^SCNVector3(float lx, float ly, float lz) {
        float x1 = lx * cr - ly * sr;
        float y1 = lx * sr + ly * cr;
        float y2 = y1 * cp + lz * sp;
        float z2 = -y1 * sp + lz * cp;
        return SCNVector3Make(origin.x + x1 * cy + z2 * sy, origin.y + y2, origin.z - x1 * sy + z2 * cy);
    };

    // Base apex point of wedge
    SCNVector3 pRoot = transformVec(0, 0, 0);
    SCNVector3 nUp = transformVec(0, 1, 0);
    EBAppendFloat3(verts, pRoot.x - origin.x + origin.x, pRoot.y, pRoot.z);
    EBAppendFloat3(norms, nUp.x - origin.x, nUp.y - origin.y, nUp.z - origin.z);
    EBAppendFloat2(uvs, 0.5f, 1.0f);
    EBAppendColor4(cols, tint.x * 0.92f, tint.y * 0.92f, tint.z * 0.92f, 1.0f);

    // Mid-fan radial ring + scalloped cupped outer arc ring
    for (int ring = 1; ring <= 2; ++ring) {
        float rf = (ring == 1) ? 0.52f : 1.0f;
        for (int k = 0; k <= nArc; ++k) {
            float u = (float)k / (float)nArc;
            float a = (u - 0.5f) * 1.65f;
            float scallop = (ring == 2) ? (1.0f + 0.11f * sinf(u * (float)M_PI * 5.0f)) : 1.0f;
            float rLocal = radius * rf * scallop;
            float lx = sinf(a) * rLocal;
            float lz = cosf(a) * rLocal;
            // Gentle 3D bowl cup + slight ruffle along outer lobes
            float cup = (u - 0.5f) * (u - 0.5f) * 4.0f * radius * 0.18f * rf;
            float droop = (ring == 2) ? (-radius * 0.08f) : (radius * 0.08f);
            float ruffle = (ring == 2) ? (sinf(u * (float)M_PI * 3.0f) * radius * 0.07f) : 0.0f;
            SCNVector3 pw = transformVec(lx, cup + droop + ruffle, lz);
            SCNVector3 nw = transformVec(-sinf(a) * 0.25f, 0.92f, -0.15f);
            EBAppendFloat3(verts, pw.x, pw.y, pw.z);
            EBAppendFloat3(norms, nw.x - origin.x, nw.y - origin.y, nw.z - origin.z);
            EBAppendFloat2(uvs, u, 1.0f - rf);
            float bright = (ring == 2) ? 1.06f : 0.98f;
            EBAppendColor4(cols, fminf(1.25f, tint.x * bright), fminf(1.25f, tint.y * bright), fminf(1.25f, tint.z * bright), 1.0f);
        }
    }

    int ring1 = baseV + 1;
    int ring2 = baseV + 1 + (nArc + 1);
    for (int k = 0; k < nArc; ++k) {
        EBAppendTri(indices, baseV, ring1 + k, ring1 + k + 1);
        int32_t a = ring1 + k, b = ring1 + k + 1;
        int32_t c = ring2 + k, d = ring2 + k + 1;
        EBAppendTri(indices, a, c, d);
        EBAppendTri(indices, a, d, b);
    }
}

@implementation EBPlantNeighborInfo
@end

@implementation EBPlantNode {
    SCNNode *_stemPivotNodes[kEBStemSegments];
    SCNNode *_stemGeomNodes[kEBStemSegments];
    SCNNode *_sideBranchPivot[kEBNumSideBranches];
    SCNNode *_sideBranchStem[kEBNumSideBranches];
    SCNNode *_mainApicalBudNode;
    SCNNode *_sideBranchApicalBud[kEBNumSideBranches];
    SCNNode *_seedKernelNode;
    SCNNode *_basalCrownNode;

    NSMutableArray<SCNNode *> *_leafNodes;
    SCNMaterial *_leafMaterial;
    SCNMaterial *_stemMaterial;
    UIColor *_baseStemColor;

    NSInteger _leafBranchIndex[kEBMaxPooledLeaves]; // -1 = main stem, 0/1 = articulated side branch
    double _leafBaseSizes[kEBMaxPooledLeaves];
    double _leafAngles[kEBMaxPooledLeaves];
    double _leafHeights[kEBMaxPooledLeaves];
    double _leafTilt[kEBMaxPooledLeaves];
    double _leafRoll[kEBMaxPooledLeaves];
    float _leafReachM[kEBMaxPooledLeaves];
    BOOL _leafDropped[kEBMaxPooledLeaves];
    float _leafDropOffsetX[kEBMaxPooledLeaves];
    float _leafDropOffsetZ[kEBMaxPooledLeaves];
    float _leafDropYaw[kEBMaxPooledLeaves];
    float _baseSideBranchYaw[kEBNumSideBranches];
    float _sideBranchYaw[kEBNumSideBranches];
    float _sideBranchPitch[kEBNumSideBranches];
    float _sideBranchAttachY[kEBNumSideBranches];
    float _sideBranchMaxLen[kEBNumSideBranches];
    float _segBendOffsetX[kEBStemSegments];
    float _segBendOffsetZ[kEBStemSegments];
    float _refLengthM;
    float _lastTotalH;
    float _lastSegLen;
    float _lastCanopyScale;
    float _lastDroopFactor;
    float _lastHealth;
}

+ (EBPlantGrowthMode)modeForSpeciesCode:(NSInteger)code isMoss:(BOOL)isMoss {
    if (isMoss || code == 6 || code == 7) { return EBPlantGrowthMossCushion; }
    if (code == 2 || code == 3 || code == 4 || code == 5) { return EBPlantGrowthLSystem; }
    return EBPlantGrowthRosette;
}

/// Closed 3D volumetric broadleaf builder: convex/quilted adaxial face, paler abaxial face + raised 3D midrib keel,
/// continuous beveled leaf-margin thickness strip, 3D curved tapered petiole (element 1), and per-vertex Crown AO colors.
+ (SCNGeometry *)buildVolumetricBroadleafWithSpecies:(NSInteger)speciesCode
                                               width:(float)width
                                              length:(float)length
                                           thickness:(float)thickness
                                          petioleLen:(float)petioleLen
                                                arch:(float)archH
                                            tipDroop:(float)tipDroop
                                            cupDepth:(float)cupDepth
                                               twist:(float)twistAngle
                                             waveAmp:(float)waveAmp
                                           wavePhase:(float)wavePhase
                                         adaxialTint:(SCNVector3)adaxialTint
                                         abaxialTint:(SCNVector3)abaxialTint
                                            leafMats:(NSArray<SCNMaterial *> *)materials {
    const int nx = 6;
    const int ny = 7;
    const int gridCount = (nx + 1) * (ny + 1); // 56
    const int rimRingCount = 2 * (nx + ny);    // 26
    const int pSegs = 4;
    const int pSides = 5;
    const int pVerts = (pSegs + 1) * pSides;   // 25

    const int totalVerts = gridCount * 2 + rimRingCount * 2 + pVerts; // 189
    SCNVector3 verts[189];
    SCNVector3 norms[189];
    CGPoint uvs[189];
    float colors[189 * 4];

    const int gridTris = nx * ny * 2;          // 84
    const int bladeTriCount = gridTris * 2 + rimRingCount * 2; // 220
    int32_t bladeIndices[220 * 3];
    const int petioleTriCount = pSegs * pSides * 2; // 40
    int32_t petioleIndices[40 * 3];

    float petioleRise = archH * 0.25f;
    float baseZ = petioleLen;

    int stride = nx + 1;
    for (int iy = 0; iy <= ny; ++iy) {
        float v = (float)iy / (float)ny;
        float halfW = (width * 0.5f) * EBLeafContourHalfWidth(speciesCode, v);
        float zCenter = baseZ + v * length;
        float yArch = petioleRise + sinf(v * (float)M_PI * 0.85f) * archH - (v * v) * tipDroop;
        float twistTheta = twistAngle * sinf(v * (float)M_PI * 0.65f);
        float cosT = cosf(twistTheta), sinT = sinf(twistTheta);

        for (int ix = 0; ix <= nx; ++ix) {
            float u = (float)ix / (float)nx;
            float dx = (u - 0.5f) * 2.0f;
            float ad = fabsf(dx);
            float xLocal = dx * halfW;

            float cup = (dx * dx) * cupDepth * sinf(v * (float)M_PI);
            float midGroove = -thickness * 0.26f * expf(-ad * ad * 24.0f) * (1.0f - 0.65f * v);
            float marginWave = waveAmp * sinf(v * 9.4f + wavePhase + (dx > 0 ? 0.0f : 1.3f)) * (ad * ad) * sinf(v * (float)M_PI);

            float yRelUpper = cup + midGroove + marginWave;
            float rx = xLocal * cosT - yRelUpper * sinT;
            float ry = xLocal * sinT + yRelUpper * cosT;

            int uIdx = iy * stride + ix;
            verts[uIdx] = SCNVector3Make(rx, yArch + ry, zCenter);
            uvs[uIdx] = CGPointMake(u, 1.0f - v);
            norms[uIdx] = SCNVector3Make(0, 1, 0);

            float gradLum = 0.88f + 0.16f * v + 0.05f * (ad * ad);
            colors[uIdx * 4 + 0] = fminf(1.25f, adaxialTint.x * gradLum);
            colors[uIdx * 4 + 1] = fminf(1.25f, adaxialTint.y * gradLum);
            colors[uIdx * 4 + 2] = fminf(1.25f, adaxialTint.z * gradLum);
            colors[uIdx * 4 + 3] = 1.0f;

            float edgeProfile = 0.46f + 0.54f * sqrtf(fmaxf(0.0f, 1.0f - ad * ad));
            float keel = thickness * 0.90f * expf(-ad * ad * 20.0f) * (1.0f - 0.65f * v);
            float localThick = thickness * edgeProfile * (1.0f - 0.35f * v) + keel;
            float yRelLower = cup + marginWave - localThick;
            float lx = xLocal * cosT - yRelLower * sinT;
            float ly = xLocal * sinT + yRelLower * cosT;

            int lIdx = gridCount + uIdx;
            verts[lIdx] = SCNVector3Make(lx, yArch + ly, zCenter);
            uvs[lIdx] = CGPointMake(u, 1.0f - v);
            norms[lIdx] = SCNVector3Make(0, -1, 0);

            float abGrad = 0.90f + 0.12f * v;
            colors[lIdx * 4 + 0] = fminf(1.25f, abaxialTint.x * abGrad);
            colors[lIdx * 4 + 1] = fminf(1.25f, abaxialTint.y * abGrad);
            colors[lIdx * 4 + 2] = fminf(1.25f, abaxialTint.z * abGrad);
            colors[lIdx * 4 + 3] = 1.0f;
        }
    }

    for (int side = 0; side < 2; ++side) {
        int baseOff = side * gridCount;
        float targetSign = (side == 0) ? 1.0f : -1.0f;
        for (int iy = 0; iy <= ny; ++iy) {
            int ym = MAX(0, iy - 1), yp = MIN(ny, iy + 1);
            for (int ix = 0; ix <= nx; ++ix) {
                int xm = MAX(0, ix - 1), xp = MIN(nx, ix + 1);
                SCNVector3 px0 = verts[baseOff + iy * stride + xm], px1 = verts[baseOff + iy * stride + xp];
                SCNVector3 py0 = verts[baseOff + ym * stride + ix], py1 = verts[baseOff + yp * stride + ix];
                SCNVector3 du = SCNVector3Make(px1.x - px0.x, px1.y - px0.y, px1.z - px0.z);
                SCNVector3 dv = SCNVector3Make(py1.x - py0.x, py1.y - py0.y, py1.z - py0.z);
                SCNVector3 n = SCNVector3Make(
                    dv.y * du.z - dv.z * du.y,
                    dv.z * du.x - dv.x * du.z,
                    dv.x * du.y - dv.y * du.x
                );
                float nl = sqrtf(n.x * n.x + n.y * n.y + n.z * n.z);
                if (nl > 1e-6f) {
                    if (n.y * targetSign < 0.0f) { n.x = -n.x; n.y = -n.y; n.z = -n.z; }
                    norms[baseOff + iy * stride + ix] = SCNVector3Make(n.x / nl, n.y / nl, n.z / nl);
                }
            }
        }
    }

    int bIdx = 0;
    for (int iy = 0; iy < ny; ++iy) {
        for (int ix = 0; ix < nx; ++ix) {
            int32_t a = iy * stride + ix, b = a + 1;
            int32_t c = (iy + 1) * stride + ix, d = c + 1;
            bladeIndices[bIdx++] = a; bladeIndices[bIdx++] = c; bladeIndices[bIdx++] = d;
            bladeIndices[bIdx++] = a; bladeIndices[bIdx++] = d; bladeIndices[bIdx++] = b;

            int32_t la = gridCount + a, lb = gridCount + b, lc = gridCount + c, ld = gridCount + d;
            bladeIndices[bIdx++] = la; bladeIndices[bIdx++] = ld; bladeIndices[bIdx++] = lc;
            bladeIndices[bIdx++] = la; bladeIndices[bIdx++] = lb; bladeIndices[bIdx++] = ld;
        }
    }

    int rimGridIndices[26];
    int rp = 0;
    for (int ix = 0; ix <= nx; ++ix) { rimGridIndices[rp++] = 0 * stride + ix; }
    for (int iy = 1; iy <= ny; ++iy) { rimGridIndices[rp++] = iy * stride + nx; }
    for (int ix = nx - 1; ix >= 0; --ix) { rimGridIndices[rp++] = ny * stride + ix; }
    for (int iy = ny - 1; iy >= 1; --iy) { rimGridIndices[rp++] = iy * stride + 0; }

    int rimVertOffset = gridCount * 2;
    for (int r = 0; r < rimRingCount; ++r) {
        int g = rimGridIndices[r];
        SCNVector3 up = verts[g];
        SCNVector3 lo = verts[gridCount + g];
        int gPrev = rimGridIndices[(r + rimRingCount - 1) % rimRingCount];
        int gNext = rimGridIndices[(r + 1) % rimRingCount];
        SCNVector3 tang = SCNVector3Make(verts[gNext].x - verts[gPrev].x, 0.0f, verts[gNext].z - verts[gPrev].z);
        SCNVector3 outN = SCNVector3Make(tang.z, 0.12f, -tang.x);
        float nl = sqrtf(outN.x * outN.x + outN.y * outN.y + outN.z * outN.z);
        if (nl > 1e-6f) { outN = SCNVector3Make(outN.x / nl, outN.y / nl, outN.z / nl); }
        else { outN = SCNVector3Make(0, 0, 1); }

        int rUpIdx = rimVertOffset + r * 2;
        int rLoIdx = rUpIdx + 1;
        verts[rUpIdx] = up;
        verts[rLoIdx] = lo;
        norms[rUpIdx] = outN;
        norms[rLoIdx] = outN;
        uvs[rUpIdx] = uvs[g];
        uvs[rLoIdx] = uvs[g];
        for (int c = 0; c < 4; ++c) {
            colors[rUpIdx * 4 + c] = (c < 3) ? fminf(1.25f, colors[g * 4 + c] * 1.06f) : 1.0f;
            colors[rLoIdx * 4 + c] = (c < 3) ? fminf(1.25f, colors[(gridCount + g) * 4 + c] * 1.04f) : 1.0f;
        }
    }

    for (int r = 0; r < rimRingCount; ++r) {
        int rNext = (r + 1) % rimRingCount;
        int32_t u0 = rimVertOffset + r * 2;
        int32_t l0 = u0 + 1;
        int32_t u1 = rimVertOffset + rNext * 2;
        int32_t l1 = u1 + 1;
        bladeIndices[bIdx++] = u0; bladeIndices[bIdx++] = u1; bladeIndices[bIdx++] = l1;
        bladeIndices[bIdx++] = u0; bladeIndices[bIdx++] = l1; bladeIndices[bIdx++] = l0;
    }

    // 3D Curved Tapered Petiole (叶柄) starting inside stem center (0,0,0) into leaf blade base
    int pVertOffset = rimVertOffset + rimRingCount * 2;
    float pEndZ = baseZ + 0.0014f;
    for (int s = 0; s <= pSegs; ++s) {
        float t = (float)s / (float)pSegs;
        float pz = -0.0005f + t * (pEndZ + 0.0005f); // Embeds cleanly inside stem axis
        float py = t * (petioleRise + 0.0002f) + sinf(t * (float)M_PI) * 0.0005f;
        float rad = (thickness * 0.65f + 0.00052f) * (1.0f - 0.25f * sinf(t * (float)M_PI * 0.85f));
        for (int k = 0; k < pSides; ++k) {
            float ang = ((float)k / (float)pSides) * (float)(M_PI * 2.0);
            float cx = cosf(ang), cy = sinf(ang);
            int idx = pVertOffset + s * pSides + k;
            verts[idx] = SCNVector3Make(cx * rad, py + cy * rad, pz);
            norms[idx] = SCNVector3Make(cx, cy, 0.0f);
            uvs[idx] = CGPointMake((float)k / (float)pSides, t);
            float ao = fminf(1.0f, 0.72f + 0.25f * t * adaxialTint.y);
            colors[idx * 4 + 0] = ao;
            colors[idx * 4 + 1] = ao;
            colors[idx * 4 + 2] = ao;
            colors[idx * 4 + 3] = 1.0f;
        }
    }

    int pIdx = 0;
    for (int s = 0; s < pSegs; ++s) {
        for (int k = 0; k < pSides; ++k) {
            int kn = (k + 1) % pSides;
            int32_t a = pVertOffset + s * pSides + k;
            int32_t b = pVertOffset + s * pSides + kn;
            int32_t c = pVertOffset + (s + 1) * pSides + k;
            int32_t d = pVertOffset + (s + 1) * pSides + kn;
            petioleIndices[pIdx++] = a; petioleIndices[pIdx++] = c; petioleIndices[pIdx++] = d;
            petioleIndices[pIdx++] = a; petioleIndices[pIdx++] = d; petioleIndices[pIdx++] = b;
        }
    }

    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithVertices:verts count:totalVerts];
    SCNGeometrySource *nSrc = [SCNGeometrySource geometrySourceWithNormals:norms count:totalVerts];
    SCNGeometrySource *tSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:uvs count:totalVerts];
    SCNGeometrySource *cSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:colors length:sizeof(colors)]
                                                             semantic:SCNGeometrySourceSemanticColor
                                                          vectorCount:totalVerts
                                                      floatComponents:YES
                                                  componentsPerVector:4
                                                    bytesPerComponent:sizeof(float)
                                                           dataOffset:0
                                                           dataStride:sizeof(float) * 4];
    SCNGeometryElement *bladeElem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:bladeIndices length:sizeof(bladeIndices)]
                                                                  primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                 primitiveCount:bladeTriCount
                                                                  bytesPerIndex:sizeof(int32_t)];
    SCNGeometryElement *petioleElem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:petioleIndices length:sizeof(petioleIndices)]
                                                                    primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                   primitiveCount:petioleTriCount
                                                                    bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *geom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc, cSrc] elements:@[bladeElem, petioleElem]];
    geom.materials = materials;
    return geom;
}

/// Pure 3D individual-leaflet compound frond builder (NO 2D cutout sheets):
/// Builds individual 3D V-folded leaflets or 3D cupped fan pinnae along a 3D curved rachis + petiolules.
+ (SCNGeometry *)build3DCompoundFrondWithSpecies:(NSInteger)speciesCode
                                          length:(float)length
                                            arch:(float)archH
                                        tipDroop:(float)tipDroop
                                           twist:(float)twistAngle
                                         leafIdx:(NSUInteger)leafIdx
                                            tint:(SCNVector3)tint
                                       materials:(NSArray<SCNMaterial *> *)materials {
    NSMutableData *verts = [NSMutableData dataWithCapacity:8192];
    NSMutableData *norms = [NSMutableData dataWithCapacity:8192];
    NSMutableData *uvs = [NSMutableData dataWithCapacity:4096];
    NSMutableData *cols = [NSMutableData dataWithCapacity:8192];
    NSMutableData *leafIndices = [NSMutableData dataWithCapacity:8192];
    NSMutableData *stemIndices = [NSMutableData dataWithCapacity:2048];

    SCNVector3 (^spinePosAt)(float) = ^SCNVector3(float v) {
        float z = v * length;
        float y = sinf(v * (float)M_PI * 0.86f) * archH - v * v * tipDroop;
        float x = sinf(v * (float)M_PI) * twistAngle * length * 0.14f;
        return SCNVector3Make(x, y, z);
    };

    // Build curved tapered central 3D rachis / wire stem
    float rBase = (speciesCode == 4) ? 0.00068f : ((speciesCode == 3) ? 0.00023f : 0.00044f);
    int rSegs = 6;
    for (int s = 0; s < rSegs; ++s) {
        float v0 = (float)s / (float)rSegs * 0.94f;
        float v1 = (float)(s + 1) / (float)rSegs * 0.94f;
        EBAppendTubeSegment(verts, norms, uvs, cols, stemIndices,
                            spinePosAt(v0), spinePosAt(v1),
                            rBase * (1.0f - 0.72f * v0), rBase * (1.0f - 0.72f * v1),
                            1, 4, 0.76f + 0.18f * v0, 0.76f + 0.18f * v1);
    }

    if (speciesCode == 3) {
        // Maidenhair Fern (铁线蕨): slender arched black wire stalk (lower 28% bare) + 6 staggered airy pairs of dainty 3D fan pinnae
        const int pairs = 6;
        for (int p = 0; p < pairs; ++p) {
            float f = (float)p / (float)(pairs - 1);
            float v = 0.28f + f * 0.64f;
            float reach = length * (0.20f - 0.09f * f);
            for (int side = -1; side <= 1; side += 2) {
                float vStagger = fminf(0.95f, v + (side > 0 ? 0.0f : 0.022f));
                SCNVector3 pBase = spinePosAt(vStagger);
                float pYaw = side * (1.12f - 0.30f * f);
                SCNVector3 pTip = SCNVector3Make(
                    pBase.x + sinf(pYaw) * reach,
                    pBase.y + reach * 0.14f,
                    pBase.z + cosf(pYaw) * reach
                );
                EBAppendTubeSegment(verts, norms, uvs, cols, stemIndices, pBase, pTip, 0.00014f, 0.00010f, 1, 4, 0.82f, 0.88f);
                float fanR = length * (0.098f - 0.024f * f);
                float roll = side * 0.28f + twistAngle * 0.35f;
                EBAppend3DMaidenhairFanPinna(verts, norms, uvs, cols, leafIndices,
                                             pTip, pYaw * 0.82f, 0.04f - 0.14f * f, roll, fanR, tint);
            }
        }
        // Dainty terminal fan pinna
        EBAppend3DMaidenhairFanPinna(verts, norms, uvs, cols, leafIndices,
                                     spinePosAt(0.94f), 0.0f, 0.04f, twistAngle * 0.3f, length * 0.088f, tint);
    } else if (speciesCode == 4) {
        // Parlor Palm (袖珍椰子): 10 opposing pairs + 1 terminal of 3D V-folded narrow arching palm blades
        const int pairs = 10;
        for (int p = 0; p < pairs; ++p) {
            float f = (float)p / (float)(pairs - 1);
            float v = 0.18f + f * 0.74f;
            SCNVector3 pBase = spinePosAt(v);
            float pLen = length * (0.34f + 0.14f * sinf(f * (float)M_PI)) * (1.0f - 0.36f * f);
            float pWidth = pLen * 0.21f;
            for (int side = -1; side <= 1; side += 2) {
                float pYaw = side * (1.02f - 0.34f * f);
                float pitch = 0.24f - 0.18f * f;
                float roll = -side * 0.22f + twistAngle * 0.35f;
                EBAppend3DVFoldedLeaflet(verts, norms, uvs, cols, leafIndices,
                                         pBase, pYaw, pitch, roll, pLen, pWidth, pLen * 0.14f, pWidth * 0.28f, tint, YES);
            }
        }
        EBAppend3DVFoldedLeaflet(verts, norms, uvs, cols, leafIndices,
                                 spinePosAt(0.92f), 0.0f, 0.08f, 0.0f, length * 0.22f, length * 0.048f, length * 0.025f, 0.0012f, tint, YES);
    } else if (speciesCode == 2) {
        // Spikemoss (卷柏): 9 alternating pairs + terminal of plump 3D V-folded feathery frondlets
        const int pairs = 9;
        for (int p = 0; p < pairs; ++p) {
            float f = (float)p / (float)(pairs - 1);
            float v = 0.14f + f * 0.78f;
            float pLen = length * (0.28f * sinf(powf(f, 0.72f) * (float)M_PI * 0.92f) + 0.09f);
            float pWidth = pLen * 0.36f;
            for (int side = -1; side <= 1; side += 2) {
                float stagger = (side > 0) ? 0.0f : 0.025f;
                SCNVector3 pBase = spinePosAt(fminf(0.94f, v + stagger));
                float pYaw = side * (0.90f - 0.32f * f);
                float pitch = 0.26f - 0.14f * f;
                float roll = -side * 0.20f + ((leafIdx % 2 == 0) ? 0.08f : -0.08f);
                EBAppend3DVFoldedLeaflet(verts, norms, uvs, cols, leafIndices,
                                         pBase, pYaw, pitch, roll, pLen, pWidth, pLen * 0.12f, pWidth * 0.26f, tint, YES);
            }
        }
        EBAppend3DVFoldedLeaflet(verts, norms, uvs, cols, leafIndices,
                                 spinePosAt(0.92f), 0.0f, 0.14f, 0.0f, length * 0.18f, length * 0.068f, length * 0.02f, 0.0010f, tint, NO);
    } else {
        // Moss (白发藓 / 大灰藓): 8 spiraling 3D V-cupped gametophyte micro-leaves around slender stem
        const int leavesN = 8;
        for (int p = 0; p < leavesN; ++p) {
            float f = (float)p / (float)(leavesN - 1);
            float v = 0.12f + f * 0.78f;
            SCNVector3 pBase = spinePosAt(v);
            float pYaw = p * 2.39996f;
            float pLen = length * (0.42f * (1.0f - 0.35f * f));
            float pitch = 0.55f - 0.22f * f;
            EBAppend3DVFoldedLeaflet(verts, norms, uvs, cols, leafIndices,
                                     pBase, pYaw, pitch, 0.0f, pLen, pLen * 0.38f, pLen * 0.08f, pLen * 0.14f, tint, NO);
        }
    }

    NSUInteger vCount = verts.length / (sizeof(float) * 3);
    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithData:verts semantic:SCNGeometrySourceSemanticVertex
                                                          vectorCount:vCount floatComponents:YES componentsPerVector:3
                                                    bytesPerComponent:sizeof(float) dataOffset:0 dataStride:sizeof(float) * 3];
    SCNGeometrySource *nSrc = [SCNGeometrySource geometrySourceWithData:norms semantic:SCNGeometrySourceSemanticNormal
                                                          vectorCount:vCount floatComponents:YES componentsPerVector:3
                                                    bytesPerComponent:sizeof(float) dataOffset:0 dataStride:sizeof(float) * 3];
    SCNGeometrySource *tSrc = [SCNGeometrySource geometrySourceWithData:uvs semantic:SCNGeometrySourceSemanticTexcoord
                                                          vectorCount:vCount floatComponents:YES componentsPerVector:2
                                                    bytesPerComponent:sizeof(float) dataOffset:0 dataStride:sizeof(float) * 2];
    SCNGeometrySource *cSrc = [SCNGeometrySource geometrySourceWithData:cols semantic:SCNGeometrySourceSemanticColor
                                                          vectorCount:vCount floatComponents:YES componentsPerVector:4
                                                    bytesPerComponent:sizeof(float) dataOffset:0 dataStride:sizeof(float) * 4];
    SCNGeometryElement *leafElem = [SCNGeometryElement geometryElementWithData:leafIndices primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                primitiveCount:(leafIndices.length / sizeof(int32_t)) / 3
                                                                 bytesPerIndex:sizeof(int32_t)];
    SCNGeometryElement *stemElem = [SCNGeometryElement geometryElementWithData:stemIndices primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                primitiveCount:(stemIndices.length / sizeof(int32_t)) / 3
                                                                 bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *geom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc, cSrc] elements:@[leafElem, stemElem]];
    geom.materials = materials;
    return geom;
}

/// Terminal apical growing shoot bud (2 tender furled young shoots clasping a central meristem bud).
+ (SCNGeometry *)buildApicalBudGeometryWithTint:(SCNVector3)tint materials:(NSArray<SCNMaterial *> *)materials {
    NSMutableData *verts = [NSMutableData dataWithCapacity:2048];
    NSMutableData *norms = [NSMutableData dataWithCapacity:2048];
    NSMutableData *uvs = [NSMutableData dataWithCapacity:1024];
    NSMutableData *cols = [NSMutableData dataWithCapacity:2048];
    NSMutableData *leafIndices = [NSMutableData dataWithCapacity:2048];
    NSMutableData *stemIndices = [NSMutableData dataWithCapacity:512];

    // Tiny tapered meristem bud stalk
    EBAppendTubeSegment(verts, norms, uvs, cols, stemIndices,
                        SCNVector3Make(0, -0.0010f, 0), SCNVector3Make(0, 0.0042f, 0),
                        0.00105f, 0.00048f, 1, 5, 0.92f, 1.05f);

    // 2 upright furled baby shoots + small central unfurling leaf clasp at stem apex
    for (int side = -1; side <= 1; side += 2) {
        float yaw = (side > 0) ? 0.0f : (float)M_PI;
        EBAppend3DVFoldedLeaflet(verts, norms, uvs, cols, leafIndices,
                                 SCNVector3Make(0, 0.0012f, 0),
                                 yaw, 1.06f, side * 0.16f,
                                 0.0096f, 0.0052f, 0.0011f, 0.0014f,
                                 SCNVector3Make(fminf(1.22f, tint.x * 1.14f), fminf(1.25f, tint.y * 1.18f), fminf(1.18f, tint.z * 0.90f)),
                                 YES);
    }

    NSUInteger vCount = verts.length / (sizeof(float) * 3);
    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithData:verts semantic:SCNGeometrySourceSemanticVertex
                                                          vectorCount:vCount floatComponents:YES componentsPerVector:3
                                                    bytesPerComponent:sizeof(float) dataOffset:0 dataStride:sizeof(float) * 3];
    SCNGeometrySource *nSrc = [SCNGeometrySource geometrySourceWithData:norms semantic:SCNGeometrySourceSemanticNormal
                                                          vectorCount:vCount floatComponents:YES componentsPerVector:3
                                                    bytesPerComponent:sizeof(float) dataOffset:0 dataStride:sizeof(float) * 3];
    SCNGeometrySource *tSrc = [SCNGeometrySource geometrySourceWithData:uvs semantic:SCNGeometrySourceSemanticTexcoord
                                                          vectorCount:vCount floatComponents:YES componentsPerVector:2
                                                    bytesPerComponent:sizeof(float) dataOffset:0 dataStride:sizeof(float) * 2];
    SCNGeometrySource *cSrc = [SCNGeometrySource geometrySourceWithData:cols semantic:SCNGeometrySourceSemanticColor
                                                          vectorCount:vCount floatComponents:YES componentsPerVector:4
                                                    bytesPerComponent:sizeof(float) dataOffset:0 dataStride:sizeof(float) * 4];
    SCNGeometryElement *leafElem = [SCNGeometryElement geometryElementWithData:leafIndices primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                primitiveCount:(leafIndices.length / sizeof(int32_t)) / 3
                                                                 bytesPerIndex:sizeof(int32_t)];
    SCNGeometryElement *stemElem = [SCNGeometryElement geometryElementWithData:stemIndices primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                primitiveCount:(stemIndices.length / sizeof(int32_t)) / 3
                                                                 bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *geom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc, cSrc] elements:@[leafElem, stemElem]];
    geom.materials = materials;
    return geom;
}

/// Plump 3D volumetric succulent petal with per-petal AO & curvature variation for Echeveria rosettes.
+ (SCNGeometry *)buildSucculentPetalWithCup:(float)cupScale
                                 adaxialTint:(SCNVector3)adaxialTint
                                 abaxialTint:(SCNVector3)abaxialTint
                                    material:(SCNMaterial *)material {
    const int nx = 4;
    const int ny = 6;
    const float width = 0.016f;
    const float length = 0.022f;
    const int halfVerts = (nx + 1) * (ny + 1); // 35
    const int vertexCount = halfVerts * 2;     // 70
    const int halfTris = nx * ny * 2;          // 48
    const int indexCount = halfTris * 2 * 3;   // 288
    SCNVector3 verts[70];
    SCNVector3 norms[70];
    CGPoint uvs[70];
    float colors[70 * 4];
    int32_t indices[288];

    for (int side = 0; side < 2; ++side) {
        float signY = (side == 0) ? 1.0f : -1.0f;
        SCNVector3 tint = (side == 0) ? adaxialTint : abaxialTint;
        int off = side * halfVerts;
        for (int iy = 0; iy <= ny; ++iy) {
            float v = (float)iy / (float)ny;
            float zPos = v * length;
            float taper = sinf(powf(v, 1.15f) * (float)M_PI) * 0.92f + 0.14f * (1.0f - v);
            float thickness = 0.0029f * sinf(powf(v, 0.8f) * (float)M_PI);
            float cup = 0.0018f * cupScale * v;
            for (int ix = 0; ix <= nx; ++ix) {
                float u = (float)ix / (float)nx;
                float dx = (u - 0.5f) * 2.0f;
                float xPos = (u - 0.5f) * width * taper;
                float profileEdge = sqrtf(fmaxf(0.0f, 1.0f - dx * dx));
                float yPos = (side == 0)
                    ? (cup * (dx * dx) + thickness * 0.28f * profileEdge)
                    : (-thickness * 1.18f * profileEdge + cup * 0.25f);
                int idx = off + iy * (nx + 1) + ix;
                verts[idx] = SCNVector3Make(xPos, yPos, zPos);
                norms[idx] = SCNVector3Make(dx * 0.35f, signY * 0.92f, 0.08f);
                uvs[idx] = CGPointMake(u, 1.0f - v);
                colors[idx * 4 + 0] = tint.x;
                colors[idx * 4 + 1] = tint.y;
                colors[idx * 4 + 2] = tint.z;
                colors[idx * 4 + 3] = 1.0f;
            }
        }
    }

    int iIdx = 0;
    int stride = nx + 1;
    for (int side = 0; side < 2; ++side) {
        int off = side * halfVerts;
        for (int iy = 0; iy < ny; ++iy) {
            for (int ix = 0; ix < nx; ++ix) {
                int32_t a = off + iy * stride + ix, b = a + 1;
                int32_t c = off + (iy + 1) * stride + ix, d = c + 1;
                if (side == 0) {
                    indices[iIdx++] = a; indices[iIdx++] = c; indices[iIdx++] = d;
                    indices[iIdx++] = a; indices[iIdx++] = d; indices[iIdx++] = b;
                } else {
                    indices[iIdx++] = a; indices[iIdx++] = d; indices[iIdx++] = c;
                    indices[iIdx++] = a; indices[iIdx++] = b; indices[iIdx++] = d;
                }
            }
        }
    }

    SCNGeometrySource *vSrc = [SCNGeometrySource geometrySourceWithVertices:verts count:vertexCount];
    SCNGeometrySource *nSrc = [SCNGeometrySource geometrySourceWithNormals:norms count:vertexCount];
    SCNGeometrySource *tSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:uvs count:vertexCount];
    SCNGeometrySource *cSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:colors length:sizeof(colors)]
                                                             semantic:SCNGeometrySourceSemanticColor
                                                          vectorCount:vertexCount
                                                      floatComponents:YES
                                                  componentsPerVector:4
                                                    bytesPerComponent:sizeof(float)
                                                           dataOffset:0
                                                           dataStride:sizeof(float) * 4];
    SCNGeometryElement *elem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:indices length:sizeof(indices)]
                                                             primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                            primitiveCount:indexCount / 3
                                                             bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *geom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc, cSrc] elements:@[elem]];
    geom.materials = @[material];
    return geom;
}

- (BOOL)isClosedVolumetricBroadleaf {
    return (_speciesCode == 0 || _speciesCode == 1 || _speciesCode == 5 || _speciesCode == 9 ||
            _speciesCode == 10 || _speciesCode == 11 || _speciesCode == 12 || _speciesCode == 13);
}

- (BOOL)hasArticulatedSideBranches {
    return (_speciesCode == 0 || _speciesCode == 1 || _speciesCode == 5);
}

- (BOOL)isDecussatePhyllotaxis {
    return (_speciesCode == 0 || _speciesCode == 1 || _speciesCode == 9);
}

- (SCNGeometry *)leafGeometryForIndex:(NSUInteger)idx
                           tierHeight:(float)tierH
                           isSideBranch:(BOOL)isBranch
                            outLength:(float *)outLen {
    // Strictly acropetal gradient: tierH = 0 (lowest old leaf) -> tierH = 1 (top young shoot)
    float ht = fmaxf(0.0f, fminf(1.0f, tierH));
    float r1 = EBLeafRand(_plantID, idx, 1);
    float r2 = EBLeafRand(_plantID, idx, 2);
    float r3 = EBLeafRand(_plantID, idx, 3);

    // Lower leaves: LARGE broad blades, LONG spreading petioles, gentle wavy droop, deeper shaded AO
    // Upper leaves: SMALL young blades, SHORT snug petioles, upright cupped posture, brighter tender green
    float acropetalBlade = 1.42f - 0.88f * powf(ht, 0.82f); // ~1.30 bottom -> ~0.58 top (clear botanical scaling)
    if (isBranch) { acropetalBlade *= 0.82f; }

    float crownAO = 0.66f + 0.38f * powf(ht, 0.82f) + (r1 - 0.5f) * 0.08f;
    if (isBranch) { crownAO *= 0.92f; }

    SCNVector3 hueBias = (ht > 0.68f)
        ? SCNVector3Make(1.05f, 1.09f, 0.90f)
        : ((ht < 0.32f) ? SCNVector3Make(0.88f, 0.94f, 0.98f) : SCNVector3Make(0.98f, 1.02f, 0.95f));
    float jitter = 0.96f + 0.08f * EBLeafRand(_plantID, idx, 7);
    SCNVector3 adaxial = SCNVector3Make(crownAO * hueBias.x * jitter, crownAO * hueBias.y * jitter, crownAO * hueBias.z * jitter);
    SCNVector3 abaxial = SCNVector3Make(
        fminf(1.22f, adaxial.x * 1.18f + 0.06f),
        fminf(1.22f, adaxial.y * 1.14f + 0.08f),
        fminf(1.22f, adaxial.z * 1.22f + 0.06f)
    );

    if (_speciesCode == 8) {
        if (outLen) { *outLen = 0.022f; }
        float tier = (float)idx / (float)kEBMaxPooledLeaves;
        return [EBPlantNode buildSucculentPetalWithCup:(0.75f + 0.55f * (1.0f - tier))
                                           adaxialTint:adaxial
                                           abaxialTint:abaxial
                                              material:_leafMaterial];
    }

    if ([self isClosedVolumetricBroadleaf]) {
        float baseW = 0.0205f, baseL = 0.0235f, thick = 0.00058f, petBase = 0.0068f;
        float arch = 0.0040f, droop = 0.0042f, cup = -0.0012f;
        if (_speciesCode == 1) {
            baseW = 0.0175f; baseL = 0.0265f; thick = 0.00054f; petBase = 0.0072f;
            arch = 0.0046f; droop = 0.0048f; cup = -0.0011f;
        } else if (_speciesCode == 5) {
            baseW = 0.0150f; baseL = 0.0165f; thick = 0.00048f; petBase = 0.0042f;
            arch = 0.0030f; droop = 0.0034f; cup = -0.0009f;
        } else if (_speciesCode == 9) {
            baseW = 0.0215f; baseL = 0.0245f; thick = 0.00060f; petBase = 0.0070f;
            arch = 0.0044f; droop = 0.0046f; cup = 0.0024f;
        } else if (_speciesCode == 10) {
            baseW = 0.0175f; baseL = 0.0245f; thick = 0.00056f; petBase = 0.0046f;
            arch = 0.0038f; droop = 0.0040f; cup = -0.0010f;
        } else if (_speciesCode == 11) {
            baseW = 0.0220f; baseL = 0.0235f; thick = 0.00062f; petBase = 0.0105f;
            arch = 0.0022f; droop = 0.0052f; cup = -0.0016f;
        } else if (_speciesCode == 12) {
            baseW = 0.0125f; baseL = 0.0365f; thick = 0.00064f; petBase = 0.0018f;
            arch = 0.0095f; droop = 0.0085f; cup = 0.0038f;
        } else if (_speciesCode == 13) {
            baseW = 0.0044f; baseL = 0.0440f; thick = 0.00038f; petBase = 0.0016f;
            arch = 0.0068f; droop = 0.0052f; cup = 0.0009f;
        }
        // Petioles get markedly shorter higher up the stem (2.05x long below -> 0.35x snug above)
        float petFactor = 2.05f - 1.70f * powf(ht, 0.80f);
        if (isBranch) { petFactor *= 0.80f; }

        float finalW = baseW * acropetalBlade * (0.94f + 0.12f * r2);
        float finalL = baseL * acropetalBlade * (0.94f + 0.12f * r3);
        float finalPet = petBase * petFactor * (0.92f + 0.16f * r1);
        float twist = ((idx % 2 == 0) ? 1.0f : -1.0f) * (0.06f + 0.14f * (1.0f - ht) + 0.06f * r2);
        float waveAmp = (0.00025f + 0.00085f * (1.0f - ht));
        float finalArch = arch * acropetalBlade * (0.85f + 0.35f * sinf(ht * (float)M_PI));
        float finalDroop = droop * acropetalBlade * (1.35f - 0.85f * ht);

        if (outLen) { *outLen = finalL + finalPet; }
        return [EBPlantNode buildVolumetricBroadleafWithSpecies:_speciesCode
                                                         width:finalW
                                                        length:finalL
                                                     thickness:thick
                                                    petioleLen:finalPet
                                                          arch:finalArch
                                                      tipDroop:finalDroop
                                                      cupDepth:cup
                                                         twist:twist
                                                       waveAmp:waveAmp
                                                     wavePhase:r2 * 6.28318f
                                                   adaxialTint:adaxial
                                                   abaxialTint:abaxial
                                                      leafMats:@[_leafMaterial, _stemMaterial]];
    }

    // Pure 3D individual-leaflet compound fronds (Spikemoss 2, Maidenhair 3, Parlor Palm 4, Moss 6/7)
    float l = 0.040f, arch = 0.0078f, droop = 0.0110f;
    if (_speciesCode == 3) {
        // Right-sized miniature terrarium maidenhair fern arching fountain frond
        l = 0.0235f; arch = 0.0085f; droop = 0.0062f;
    } else if (_speciesCode == 4) {
        l = 0.048f; arch = 0.0105f; droop = 0.0145f;
    } else if (_growthMode == EBPlantGrowthMossCushion) {
        l = 0.016f; arch = 0.0032f; droop = 0.0036f;
    }
    float frondLen = l * acropetalBlade * (0.94f + 0.12f * r3);
    float twist = ((idx % 2 == 0) ? 1.0f : -1.0f) * (0.12f + 0.10f * r2);
    if (outLen) { *outLen = frondLen; }
    return [EBPlantNode build3DCompoundFrondWithSpecies:_speciesCode
                                                 length:frondLen
                                                   arch:arch * acropetalBlade
                                               tipDroop:droop * (1.30f - 0.70f * ht)
                                                  twist:twist
                                                leafIdx:idx
                                                   tint:adaxial
                                              materials:@[_leafMaterial, _stemMaterial]];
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
        _refLengthM = 0.032f;
        _envTempC = 22.0f;
        _envO2Frac = 0.208f;
        _envCO2ppm = 420.0f;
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
    _leafMaterial.normal.contents = [EBProceduralTextures leafNormalTextureForSpeciesCode:_speciesCode];
    _leafMaterial.metalness.contents = @(0.0);
    _leafMaterial.shaderModifiers = [EBShaderModifiers leafPhysiologyModifiers];
    [_leafMaterial setValue:@(1.0f) forKey:@"eb_health"];
    [_leafMaterial setValue:@(0.0f) forKey:@"eb_waterStress"];
    [_leafMaterial setValue:@(0.0f) forKey:@"eb_criticalSlowing"];
    [_leafMaterial setValue:@(0.25f) forKey:@"eb_backlit"];

    if ([self isClosedVolumetricBroadleaf] || _speciesCode == 8) {
        _leafMaterial.doubleSided = NO;
        double rough = 0.44;
        if (_speciesCode == 8) rough = 0.56;
        else if (_speciesCode == 9 || _speciesCode == 12) rough = 0.25;
        else if (_speciesCode == 5 || _speciesCode == 11 || _speciesCode == 13) rough = 0.34;
        else if (_speciesCode == 10) rough = 0.72; // velvety jewel orchid surface
        _leafMaterial.roughness.contents = @(rough);
    } else {
        _leafMaterial.doubleSided = YES;
        _leafMaterial.roughness.contents = @(0.38);
    }

    _stemMaterial = [SCNMaterial material];
    _stemMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    if (_speciesCode == 3) {
        _baseStemColor = [UIColor colorWithRed:0.10 green:0.08 blue:0.07 alpha:1.0];
        _stemMaterial.roughness.contents = @(0.34);
    } else if (_speciesCode == 2) {
        _baseStemColor = [UIColor colorWithRed:0.32 green:0.50 blue:0.18 alpha:1.0];
        _stemMaterial.roughness.contents = @(0.62);
    } else if (_speciesCode == 4) {
        _baseStemColor = [UIColor colorWithRed:0.25 green:0.43 blue:0.18 alpha:1.0];
        _stemMaterial.roughness.contents = @(0.52);
    } else if (_speciesCode == 5) {
        _baseStemColor = [UIColor colorWithRed:0.28 green:0.34 blue:0.18 alpha:1.0];
        _stemMaterial.roughness.contents = @(0.70);
    } else if (_speciesCode == 10) {
        _baseStemColor = [UIColor colorWithRed:0.34 green:0.21 blue:0.18 alpha:1.0];
        _stemMaterial.roughness.contents = @(0.58);
    } else if (_speciesCode == 11) {
        _baseStemColor = [UIColor colorWithRed:0.48 green:0.23 blue:0.21 alpha:1.0];
        _stemMaterial.roughness.contents = @(0.42);
    } else if (_speciesCode == 12 || _speciesCode == 13) {
        _baseStemColor = [UIColor colorWithRed:0.36 green:0.53 blue:0.22 alpha:1.0];
        _stemMaterial.roughness.contents = @(0.48);
    } else {
        _baseStemColor = [UIColor colorWithRed:0.19 green:0.37 blue:0.15 alpha:1.0];
        _stemMaterial.roughness.contents = @(0.66);
    }
    _stemMaterial.diffuse.contents = _baseStemColor;
}

- (void)buildStemHierarchy {
    SCNNode *parent = _rootNode;
    for (NSUInteger i = 0; i < kEBStemSegments; ++i) {
        SCNNode *pivot = [SCNNode node];
        pivot.position = (i == 0) ? SCNVector3Zero : SCNVector3Make(0, 0.012f, 0);
        [parent addChildNode:pivot];

        SCNCylinder *seg = [SCNCylinder cylinderWithRadius:0.0018 height:0.013];
        seg.radialSegmentCount = 8;
        seg.materials = @[_stemMaterial];
        SCNNode *geom = [SCNNode nodeWithGeometry:seg];
        geom.position = SCNVector3Make(0, 0.0065f, 0);
        [pivot addChildNode:geom];

        _stemPivotNodes[i] = pivot;
        _stemGeomNodes[i] = geom;
        parent = pivot;
    }

    // Main-stem terminal growing bud node (positioned dynamically at highest active stem tip)
    SCNGeometry *mainBudGeom = [EBPlantNode buildApicalBudGeometryWithTint:SCNVector3Make(1.04f, 1.08f, 0.92f)
                                                                 materials:@[_leafMaterial, _stemMaterial]];
    _mainApicalBudNode = [SCNNode nodeWithGeometry:mainBudGeom];
    _mainApicalBudNode.castsShadow = NO;
    [_stemPivotNodes[0] addChildNode:_mainApicalBudNode];

    // 2 articulated side branches joined straight into the lower main stem (_stemPivotNodes[0])
    for (int b = 0; b < kEBNumSideBranches; ++b) {
        float baseYaw = EBLeafRand(_plantID, 99, 5) * (float)(M_PI * 2.0);
        _baseSideBranchYaw[b] = baseYaw + (float)b * (float)M_PI + (EBLeafRand(_plantID, b, 31) - 0.5f) * 0.45f;
        _sideBranchYaw[b] = _baseSideBranchYaw[b];
        _sideBranchPitch[b] = 0.46f + 0.12f * EBLeafRand(_plantID, b, 33);
        _sideBranchAttachY[b] = 0.0025f + 0.0020f * (float)b;
        _sideBranchMaxLen[b] = 0.018f;

        SCNNode *bPivot = [SCNNode node];
        bPivot.position = SCNVector3Make(0, _sideBranchAttachY[b], 0);
        bPivot.eulerAngles = SCNVector3Make(_sideBranchPitch[b], _sideBranchYaw[b], 0);
        [_stemPivotNodes[0] addChildNode:bPivot];

        SCNCylinder *bSeg = [SCNCylinder cylinderWithRadius:0.0012 height:0.018];
        bSeg.radialSegmentCount = 6;
        bSeg.materials = @[_stemMaterial];
        SCNNode *bStem = [SCNNode nodeWithGeometry:bSeg];
        bStem.position = SCNVector3Make(0, 0.009f, 0);
        bStem.castsShadow = NO;
        [bPivot addChildNode:bStem];

        SCNGeometry *bBudGeom = [EBPlantNode buildApicalBudGeometryWithTint:SCNVector3Make(0.96f, 1.02f, 0.90f)
                                                                    materials:@[_leafMaterial, _stemMaterial]];
        SCNNode *bBud = [SCNNode nodeWithGeometry:bBudGeom];
        bBud.scale = SCNVector3Make(0.82f, 0.82f, 0.82f);
        bBud.position = SCNVector3Make(0, 0.018f, 0);
        bBud.castsShadow = NO;
        [bPivot addChildNode:bBud];

        bPivot.hidden = YES;
        _sideBranchPivot[b] = bPivot;
        _sideBranchStem[b] = bStem;
        _sideBranchApicalBud[b] = bBud;
    }

    // Small organic 3D seed/spore kernel visible at soil surface during germination stage (leafGC < 0.065)
    SCNSphere *seedGeom = [SCNSphere sphereWithRadius:0.0014f];
    seedGeom.segmentCount = 10;
    SCNMaterial *seedMat = [SCNMaterial material];
    seedMat.lightingModelName = SCNLightingModelPhysicallyBased;
    seedMat.diffuse.contents = [UIColor colorWithRed:0.38 green:0.28 blue:0.17 alpha:1.0];
    seedMat.roughness.contents = @(0.78);
    seedGeom.materials = @[seedMat];
    _seedKernelNode = [SCNNode nodeWithGeometry:seedGeom];
    _seedKernelNode.scale = SCNVector3Make(1.0f, 0.72f, 1.35f);
    _seedKernelNode.position = SCNVector3Make(0.0f, 0.0028f, 0.0f);
    _seedKernelNode.castsShadow = NO;
    _seedKernelNode.hidden = YES;
    [_rootNode addChildNode:_seedKernelNode];

    // Grounded tapered basal root-crown buried neatly into topsoil (-2.6mm..+0.6mm relative to soil surface)
    // so rosette, fern, peperomia, bromeliad, and grass species emerge organically with zero visible cylinder stump.
    BOOL isRosetteHeart = (_speciesCode == 8 || _speciesCode == 12);
    SCNCone *crownGeom = [SCNCone coneWithTopRadius:(isRosetteHeart ? 0.0020 : 0.0018)
                                       bottomRadius:(isRosetteHeart ? 0.0034 : 0.0030)
                                             height:(isRosetteHeart ? 0.0032 : 0.0030)];
    crownGeom.radialSegmentCount = 12;
    SCNMaterial *crownMat = [SCNMaterial material];
    crownMat.lightingModelName = SCNLightingModelPhysicallyBased;
    if (_speciesCode == 8) {
        crownMat.diffuse.contents = [UIColor colorWithRed:0.24 green:0.38 blue:0.28 alpha:1.0];
    } else if (_speciesCode == 12) {
        crownMat.diffuse.contents = [UIColor colorWithRed:0.18 green:0.30 blue:0.14 alpha:1.0];
    } else if (_speciesCode == 11) {
        crownMat.diffuse.contents = [UIColor colorWithRed:0.32 green:0.18 blue:0.15 alpha:1.0];
    } else {
        crownMat.diffuse.contents = [UIColor colorWithRed:0.18 green:0.15 blue:0.11 alpha:1.0];
    }
    crownMat.roughness.contents = @(0.84);
    crownGeom.materials = @[crownMat];
    _basalCrownNode = [SCNNode nodeWithGeometry:crownGeom];
    _basalCrownNode.position = SCNVector3Make(0.0f, 0.0014f, 0.0f);
    _basalCrownNode.castsShadow = NO;
    _basalCrownNode.hidden = YES;
    [_rootNode addChildNode:_basalCrownNode];
}

- (void)buildLeafPool {
    const double goldenAngle = 2.399963229728653;
    float maxRefLen = 0.020f;
    BOOL useDecussate = [self isDecussatePhyllotaxis];
    BOOL useSideBranches = [self hasArticulatedSideBranches];
    float basePlantYaw = EBLeafRand(_plantID, 12, 3) * (float)(M_PI * 2.0);

    for (NSUInteger i = 0; i < kEBMaxPooledLeaves; ++i) {
        NSInteger branchIdx = -1;
        float tierH = 0.5f;
        float leafYaw = 0.0f;
        float leafTilt = 0.0f;

        if (useDecussate) {
            // Interleaved slot layout:
            // Main stem has 6 clean opposite decussate pairs (12 leaves): indices organized so bottom, mid, upper
            // tiers + articulated side branches emerge gracefully as activeLeafCount grows from 8 -> 28.
            // Indices 0..5 = main pairs 0,2,4 (3 pairs: bottom, mid, top)
            // Indices 6..11 = side branch pairs (low/mid on branch 0 & branch 1)
            // Indices 12..17 = main pairs 1,3,5 (in-between decussate pairs for dense layering)
            // Indices 18..27 = remaining outer/upper branch pairs
            static const NSInteger kOrderBranch[28] = {
                -1,-1,-1,-1,-1,-1,   0,0,1,1,-1,-1,
                -1,-1,-1,-1, 0,0,    1,1,0,0,1,1,  0,0,1,1
            };
            // Normalized height along main stem (if branch == -1) or along branch [0..1] (if branch >= 0)
            static const float kOrderHeight[28] = {
                0.14f,0.14f, 0.46f,0.46f, 0.80f,0.80f,
                0.28f,0.28f, 0.30f,0.30f, 0.63f,0.63f,
                0.30f,0.30f, 0.94f,0.94f, 0.62f,0.62f,
                0.64f,0.64f, 0.90f,0.90f, 0.92f,0.92f,
                0.45f,0.45f, 0.47f,0.47f
            };
            // Pair orthogonal rotation step (each height tier rotates 90 degrees cleanly!)
            static const int kPairRotStep[28] = {
                0,0, 1,1, 2,2,
                0,0, 0,0, 3,3,
                4,4, 5,5, 1,1,
                1,1, 2,2, 2,2,
                3,3, 3,3
            };

            branchIdx = useSideBranches ? kOrderBranch[i] : -1;
            tierH = kOrderHeight[i];
            float rYaw = (EBLeafRand(_plantID, i, 11) - 0.5f) * 0.20f;

            if (branchIdx < 0) {
                leafYaw = basePlantYaw + kPairRotStep[i] * (float)(M_PI * 0.5) + ((i % 2) * (float)M_PI) + rYaw;
                // Strictly acropetal posture: bottom spreads horizontal (+0.04), mid arches (-0.22), top reaches up (-0.64)
                leafTilt = 0.04f - 0.68f * powf(tierH, 0.90f);
            } else {
                // Opposite pairs along branch local Y axis (rotate relative to branch tilt)
                leafYaw = (float)(M_PI * 0.5) * (float)kPairRotStep[i] + ((i % 2) * (float)M_PI) + rYaw * 0.8f;
                leafTilt = -0.18f - 0.46f * tierH;
            }
        } else if (_speciesCode == 8) {
            double tier = (double)i / (double)kEBMaxPooledLeaves;
            branchIdx = -1;
            tierH = 0.14f + 0.80f * (float)(1.0 - tier);
            leafYaw = i * (float)goldenAngle;
            leafTilt = -0.78f + 0.85f * (float)tier;
        } else if (_speciesCode == 4) {
            // Parlor palm: clean 3D arched crown from mid-upper stem, acropetal outer older -> inner young spears
            float tier = (float)i / (float)(kEBMaxPooledLeaves - 1);
            branchIdx = -1;
            tierH = 0.36f + 0.60f * tier;
            leafYaw = basePlantYaw + i * (float)goldenAngle;
            leafTilt = 0.08f - 0.72f * tier;
        } else if (_speciesCode == 5) {
            // Creeping Fig: alternating pairs on main + side branches
            branchIdx = useSideBranches ? ((i % 4 == 2) ? 0 : ((i % 4 == 3) ? 1 : -1)) : -1;
            float tier = (float)i / (float)(kEBMaxPooledLeaves - 1);
            tierH = 0.18f + 0.76f * tier;
            leafYaw = basePlantYaw + i * (float)goldenAngle;
            leafTilt = 0.06f - 0.54f * tier;
        } else if (_speciesCode == 10) {
            // Macodes Jewel Orchid: ascending spiral leaves along fleshy stem
            float tier = (float)i / (float)(kEBMaxPooledLeaves - 1);
            branchIdx = -1;
            tierH = 0.16f + 0.74f * tier;
            leafYaw = basePlantYaw + i * (float)goldenAngle;
            leafTilt = -0.06f - 0.46f * tier;
        } else if (_speciesCode == 11) {
            // Watermelon Peperomia: tufted radial mound of long-petioled peltate shields
            float tier = (float)i / (float)(kEBMaxPooledLeaves - 1);
            branchIdx = -1;
            tierH = 0.08f + 0.24f * tier;
            leafYaw = basePlantYaw + i * (float)goldenAngle;
            leafTilt = -0.38f - 0.54f * (1.0f - tier);
        } else if (_speciesCode == 12) {
            // Mini Bromeliad: funnel-cup water-tank strap rosette (inner upright, outer arching)
            double tier = (double)i / (double)kEBMaxPooledLeaves;
            branchIdx = -1;
            tierH = 0.06f + 0.34f * (float)(1.0 - tier);
            leafYaw = basePlantYaw + i * (float)goldenAngle;
            leafTilt = -0.92f + 0.90f * (float)tier;
        } else if (_speciesCode == 13) {
            // Dwarf Sweet Flag: basal wetland sword-grass fan tuft
            float tier = (float)i / (float)(kEBMaxPooledLeaves - 1);
            branchIdx = -1;
            tierH = 0.04f + 0.16f * (float)(i % 3) * 0.5f;
            leafYaw = basePlantYaw + i * (float)goldenAngle + (EBLeafRand(_plantID, i, 11) - 0.5f) * 0.18f;
            leafTilt = -1.10f + 0.52f * tier;
        } else if (_growthMode == EBPlantGrowthLSystem) {
            // Spikemoss (2), Maidenhair (3): layered rosette/spiral fronds tapering up cleanly
            float tier = (float)i / (float)(kEBMaxPooledLeaves - 1);
            branchIdx = -1;
            tierH = 0.16f + 0.78f * tier;
            leafYaw = basePlantYaw + i * (float)goldenAngle + (EBLeafRand(_plantID, i, 11) - 0.5f) * 0.16f;
            leafTilt = (_speciesCode == 3 ? -0.10f : 0.12f) - 0.64f * tier;
        } else {
            // Moss cushion sprigs (6, 7)
            float tier = (float)i / (float)(kEBMaxPooledLeaves - 1);
            branchIdx = -1;
            tierH = 0.12f + 0.72f * tier;
            leafYaw = basePlantYaw + i * (float)goldenAngle;
            leafTilt = 0.24f - 0.45f * tier;
        }

        float geomLen = 0.032f;
        SCNGeometry *leafGeom = [self leafGeometryForIndex:i
                                                tierHeight:tierH
                                              isSideBranch:(branchIdx >= 0)
                                                 outLength:&geomLen];
        if (geomLen > maxRefLen) { maxRefLen = geomLen; }

        SCNNode *leafHolder = [SCNNode node];
        SCNNode *leafMesh = [SCNNode nodeWithGeometry:leafGeom];
        [leafHolder addChildNode:leafMesh];

        _leafBranchIndex[i] = branchIdx;
        _leafHeights[i] = tierH;
        _leafAngles[i] = leafYaw;
        _leafBaseSizes[i] = 1.0; // Acropetal sizing is sculpted natively into each leaf's geometry + petiole
        _leafTilt[i] = leafTilt;
        _leafReachM[i] = fmaxf(0.008f, geomLen);

        // Pre-seed deterministic abscised fallen-leaf scatter coordinates around plant base
        float dropAng = (float)i * 2.39996f + EBLeafRand(_plantID, i, 41) * 0.85f;
        float dropDist = 0.007f + 0.015f * EBLeafRand(_plantID, i, 43);
        _leafDropOffsetX[i] = cosf(dropAng) * dropDist;
        _leafDropOffsetZ[i] = sinf(dropAng) * dropDist;
        _leafDropYaw[i] = EBLeafRand(_plantID, i, 47) * (float)(M_PI * 2.0);
        _leafDropped[i] = NO;

        double qRoll = fmod((double)(i + 3) * 0.754877666, 1.0);
        _leafRoll[i] = (_speciesCode == 8) ? 0.0 : ((qRoll - 0.5) * 0.20);

        leafHolder.hidden = YES;
        if (branchIdx >= 0 && branchIdx < kEBNumSideBranches) {
            [_sideBranchPivot[branchIdx] addChildNode:leafHolder];
        } else {
            NSUInteger segIdx = MIN(kEBStemSegments - 1, (NSUInteger)floorf(tierH * kEBStemSegments));
            [_stemPivotNodes[segIdx] addChildNode:leafHolder];
        }
        [_leafNodes addObject:leafHolder];
    }
    _refLengthM = maxRefLen;
}

- (void)updateWithVisualState:(EBPlantVisualState *)state
               lightDirection:(SCNVector3)lightDirection
         criticalSlowingIndex:(double)criticalIndex {
    _rootNode.hidden = NO;

    float px = _rootNode.position.x;
    float pz = _rootNode.position.z;
    BOOL isDead = (!state.alive || state.health <= 0.05);

    if (isDead) {
        // Plant is dead: broken dry bent stalk + abscised withered litter leaves on the soil (never vanish into thin air)
        _activeLeafCount = 0;
        if (_seedKernelNode) { _seedKernelNode.hidden = YES; }
        if (_mainApicalBudNode) { _mainApicalBudNode.hidden = YES; }
        if (_basalCrownNode) { _basalCrownNode.hidden = YES; }
        for (int b = 0; b < kEBNumSideBranches; ++b) {
            _sideBranchPivot[b].hidden = YES;
        }
        _stemMaterial.diffuse.contents = [UIColor colorWithRed:0.35 green:0.27 blue:0.18 alpha:1.0];
        BOOL hideMain = (_growthMode == EBPlantGrowthMossCushion || _speciesCode == 8 || _speciesCode == 11 || _speciesCode == 12 || _speciesCode == 13);
        float deadH = fmaxf(0.009f, _lastTotalH > 0.0f ? _lastTotalH : 0.018f);
        float segLen = deadH / (float)kEBStemSegments;
        float snapYaw = EBLeafRand(_plantID, 7, 17) * (float)(M_PI * 2.0);
        for (NSUInteger i = 0; i < kEBStemSegments; ++i) {
            SCNNode *pivot = _stemPivotNodes[i];
            pivot.position = (i == 0) ? SCNVector3Zero : SCNVector3Make(0, segLen, 0);
            float segTilt = (i == 0) ? 0.18f : ((i == 1) ? 1.38f : 0.22f); // Crisp hinge fracture collapse at segment 1
            pivot.eulerAngles = SCNVector3Make(cosf(snapYaw) * segTilt, 0, -sinf(snapYaw) * segTilt);
            _stemGeomNodes[i].hidden = hideMain || (i >= 3);
        }
        // Leave 6 dried fallen leaves scattered naturally on the soil beneath the broken stalk
        for (NSUInteger i = 0; i < kEBMaxPooledLeaves; ++i) {
            SCNNode *holder = _leafNodes[i];
            if (i < 6 && _speciesCode != 8 && _growthMode != EBPlantGrowthMossCushion) {
                _leafDropped[i] = YES;
                holder.hidden = NO;
                if (holder.parentNode != _rootNode) { [_rootNode addChildNode:holder]; }
                float dropX = _leafDropOffsetX[i];
                float dropZ = _leafDropOffsetZ[i];
                float floorY = _floorYAtXZ ? (_floorYAtXZ(px + dropX, pz + dropZ) - _rootNode.position.y + 0.0014f) : 0.0016f;
                holder.position = SCNVector3Make(dropX, floorY, dropZ);
                float sc = 0.58f + 0.18f * EBLeafRand(_plantID, i, 61);
                holder.scale = SCNVector3Make(sc, sc, sc);
                holder.eulerAngles = SCNVector3Make(0.05f, _leafDropYaw[i], ((i % 2 == 0) ? 0.25f : -0.25f));
            } else {
                holder.hidden = YES;
            }
        }
        [_leafMaterial setValue:@(0.04f) forKey:@"eb_health"];
        [_leafMaterial setValue:@(1.0f) forKey:@"eb_waterStress"];
        [_leafMaterial setValue:@(1.0f) forKey:@"eb_criticalSlowing"];
        [_leafMaterial setValue:@(0.0f) forKey:@"eb_backlit"];
        return;
    }

    _stemMaterial.diffuse.contents = _baseStemColor;

    // 1. Live Environmental Equilibrium Factors (PAR + Temp + O2 + CO2 -> smooth asymptotic vigor & etiolation)
    float tempDelta = (_envTempC - 22.5f) / 11.0f;
    float tempFactor = expf(-tempDelta * tempDelta);
    float o2Factor = 0.62f + 0.42f * fminf(1.0f, fmaxf(0.0f, (_envO2Frac - 0.10f) / 0.11f));
    float co2Factor = 0.94f + 0.14f * tanhf(fmaxf(0.0f, _envCO2ppm - 250.0f) / 700.0f);
    float envVigor = tempFactor * o2Factor * co2Factor;

    // Universal seed-to-mature scaling across ALL 10 species (0..9)
    float seedMaturity = fmaxf(0.14f, fminf(1.0f, (float)((state.leafGC - 0.015) / 0.14)));
    if (_seedKernelNode) {
        _seedKernelNode.hidden = (state.leafGC >= 0.065);
    }

    // Weak light causes shade etiolation (elongated thinner stems reaching up for light)
    float etiolation = (state.interceptedPAR < 45.0 && state.leafGC > 0.06)
        ? (1.0f + 0.20f * fmaxf(0.0f, 1.0f - (float)(state.interceptedPAR / 45.0)))
        : 1.0f;

    BOOL isBasalRosette = (_growthMode == EBPlantGrowthMossCushion || _speciesCode == 8 || _speciesCode == 3 || _speciesCode == 11 || _speciesCode == 12 || _speciesCode == 13);

    float rawH = (float)MAX(0.010, state.heightCM * 0.0088);
    float maxCapH = (_maxStemHeightM > 0.015f) ? (_maxStemHeightM * 0.86f) : 0.11f;
    if (_speciesCode == 8 || _speciesCode == 12) {
        // Tight basal rosette anchored directly in topsoil (rootNode sits 2.6mm below topsoil surface)
        maxCapH = 0.0046f;
        rawH = 0.0042f;
    } else if (_speciesCode == 3 || _speciesCode == 11 || _speciesCode == 13) {
        // Basal tuft (Maidenhair wire rachis, Peperomia petioles, Dwarf Sweet Flag blades) emerging right at soil level
        maxCapH = 0.0034f;
        rawH = 0.0031f;
    } else if (_growthMode == EBPlantGrowthMossCushion) {
        // Moss sprigs hug topsoil cushion directly
        maxCapH = 0.0030f;
        rawH = 0.0028f;
    } else if (_speciesCode == 0 || _speciesCode == 1) {
        maxCapH = fminf(maxCapH, 0.044f);
        rawH = (float)MAX(0.012, state.heightCM * 0.0070);
    }
    // Smooth asymptotic environmental equilibrium curve (never a brick-wall freeze)
    float eqH = maxCapH * tanhf((rawH * etiolation * (0.82f + 0.24f * envVigor)) / fmaxf(0.0025f, maxCapH));
    float totalH = isBasalRosette
        ? fmaxf(0.0026f, fminf(maxCapH, 0.0026f + (eqH - 0.0026f) * seedMaturity))
        : fmaxf(0.0045f, eqH * (0.24f + 0.76f * seedMaturity));

    float segLen = totalH / (float)kEBStemSegments;
    float stemRadius = (float)MAX(0.00055, MIN(0.0024, 0.00080 + state.stemGC * 0.0017)) / sqrtf(etiolation);
    if (_speciesCode == 3 || _speciesCode == 5) { stemRadius *= 0.60f; }
    else if (_speciesCode == 0 || _speciesCode == 1) { stemRadius *= 0.72f; }

    // 2. Asymmetric Dominance Competition & Gap-Seeking Phototropism
    float selfTopY = _rootNode.position.y + totalH;
    float steerX = lightDirection.x;
    float steerZ = lightDirection.z;
    for (EBPlantNeighborInfo *nb in _neighbors) {
        if (!nb.alive || nb.plantID == _plantID) { continue; }
        float vx = px - nb.x;
        float vz = pz - nb.z;
        float dist = hypotf(vx, vz);
        float influence = nb.canopyRadiusM + 0.030f;
        if (dist < influence && dist > 1e-4f) {
            // Asymmetric: shorter shaded plants flee strongly from taller canopy; taller dominants stay upright toward light
            BOOL shadedByNeighbor = (nb.topY >= selfTopY - 0.004f);
            float shadeWeight = shadedByNeighbor ? 1.60f : 0.14f;
            float push = ((influence - dist) / influence) * shadeWeight;
            steerX += (vx / dist) * push;
            steerZ += (vz / dist) * push;
        }
    }
    if (_wallRadiusAtY) {
        float rMid = fmaxf(0.014f, _wallRadiusAtY(_rootNode.position.y + totalH * 0.6f) - 0.009f);
        float pr = hypotf(px, pz);
        if (pr > rMid * 0.60f && pr > 1e-4f) {
            float wallPush = (pr - rMid * 0.60f) / fmaxf(0.008f, rMid * 0.40f);
            steerX -= (px / pr) * wallPush * 1.15f;
            steerZ -= (pz / pr) * wallPush * 1.15f;
        }
    }

    float steerLen = hypotf(steerX, steerZ);
    float lightHoriz = hypotf(lightDirection.x, lightDirection.z);
    // Progressive stem wilt droop under stress/damage
    float wiltBend = (state.health < 0.50) ? (float)((0.50 - state.health) / 0.50) * 0.78f : 0.0f;
    float targetBend = (_growthMode == EBPlantGrowthMossCushion || _speciesCode == 8 || _speciesCode == 11 || _speciesCode == 12 || _speciesCode == 13)
        ? (0.04f + wiltBend * 0.25f)
        : MIN(0.92f, fmaxf(lightHoriz * 0.28f, steerLen * 0.24f) * (float)MAX(0.25, state.health) + wiltBend);
    _currentStemBendAngle = targetBend;

    float bendYaw = (steerLen > 1e-4f) ? atan2f(steerX, steerZ) : 0.0f;
    float bendPerSeg = targetBend / (float)kEBStemSegments;
    float bendX = cosf(bendYaw) * bendPerSeg;
    float bendZ = -sinf(bendYaw) * bendPerSeg;

    NSUInteger active = (NSUInteger)MAX(2, MIN((NSInteger)kEBMaxPooledLeaves, (NSInteger)llround(1.5 + state.leafGC * 32.0)));
    _activeLeafCount = active;

    // 3. Leaf Abscission Trigger: sustained stress/shading drops older lower leaves onto the soil surface
    float stressIndex = fmaxf(1.0f - (float)state.health,
                              (float)state.waterStress * 0.70f + (state.interceptedPAR < 18.0 && state.leafGC > 0.06 ? 0.30f : 0.0f));
    float dropFrac = (stressIndex > 0.42f) ? fminf(0.75f, (stressIndex - 0.42f) * 1.35f) : 0.0f;
    for (NSUInteger i = 0; i < kEBMaxPooledLeaves; ++i) {
        if (i >= active) {
            _leafDropped[i] = NO;
            continue;
        }
        // Older/lower leaves drop before young crown leaves
        float vulnerability = (1.0f - (float)_leafHeights[i]) * 0.65f + EBLeafRand(_plantID, i, 71) * 0.35f;
        if (dropFrac > 0.0f && vulnerability > (1.0f - dropFrac) && active > 2) {
            _leafDropped[i] = YES;
        } else if (stressIndex < 0.28f) {
            _leafDropped[i] = NO;
        }
    }

    // Determine highest attached active leaf on main stem and each side branch
    float maxMainNorm = 0.20f;
    float maxBranchNorm[kEBNumSideBranches] = {0.0f, 0.0f};
    BOOL hasBranchLeaves[kEBNumSideBranches] = {NO, NO};
    for (NSUInteger i = 0; i < active; ++i) {
        if (_leafDropped[i]) { continue; }
        NSInteger b = _leafBranchIndex[i];
        float h = (float)_leafHeights[i];
        if (b < 0) {
            if (h > maxMainNorm) { maxMainNorm = h; }
        } else if (b < kEBNumSideBranches) {
            hasBranchLeaves[b] = YES;
            if (h > maxBranchNorm[b]) { maxBranchNorm[b] = h; }
        }
    }

    float activeMainH = fmaxf(0.0035f, totalH * fminf(1.0f, maxMainNorm + 0.02f));
    BOOL hideStems = isBasalRosette;
    if (_basalCrownNode) {
        _basalCrownNode.hidden = !hideStems || (_growthMode == EBPlantGrowthMossCushion);
        float cScale = 0.55f + 0.45f * seedMaturity;
        _basalCrownNode.scale = SCNVector3Make(cScale, 1.0f, cScale);
    }

    NSUInteger budSegIdx = 0;
    float budLocalY = 0.0f;
    float curOffsetX = 0.0f, curOffsetZ = 0.0f;
    float curTiltAngle = 0.0f;
    for (NSUInteger i = 0; i < kEBStemSegments; ++i) {
        SCNNode *pivot = _stemPivotNodes[i];
        pivot.position = (i == 0) ? SCNVector3Zero : SCNVector3Make(0, segLen, 0);
        pivot.eulerAngles = SCNVector3Make(bendX, 0, bendZ);

        curTiltAngle += bendPerSeg;
        _segBendOffsetX[i] = curOffsetX;
        _segBendOffsetZ[i] = curOffsetZ;
        curOffsetX += sinf(bendYaw) * sinf(curTiltAngle) * segLen;
        curOffsetZ += cosf(bendYaw) * sinf(curTiltAngle) * segLen;

        float segStart = (float)i * segLen;
        float visibleLen = fmaxf(0.0f, fminf(segLen, activeMainH - segStart));
        BOOL segVisible = !hideStems && (visibleLen > 0.0005f);
        _stemGeomNodes[i].hidden = !segVisible;

        if (segVisible) {
            SCNCylinder *cyl = (SCNCylinder *)_stemGeomNodes[i].geometry;
            if (fabsf((float)cyl.height - visibleLen) > 0.00025f) {
                cyl.height = visibleLen;
            }
            float targetRadius = stemRadius * (1.0f - 0.16f * (float)i);
            if (fabsf((float)cyl.radius - targetRadius) > 0.00008f) {
                cyl.radius = targetRadius;
            }
            _stemGeomNodes[i].position = SCNVector3Make(0, visibleLen * 0.5f, 0);
            budSegIdx = i;
            budLocalY = visibleLen;
        }
    }

    // Place terminal apical bud cleanly at top of highest active main stem segment
    if (_mainApicalBudNode) {
        _mainApicalBudNode.hidden = hideStems || (state.health < 0.25);
        if (_mainApicalBudNode.parentNode != _stemPivotNodes[budSegIdx]) {
            [_stemPivotNodes[budSegIdx] addChildNode:_mainApicalBudNode];
        }
        _mainApicalBudNode.position = SCNVector3Make(0, budLocalY, 0);
        float budScale = fminf(1.0f, fmaxf(0.32f, (float)state.canopyRadiusCM * 0.32f * seedMaturity));
        _mainApicalBudNode.scale = SCNVector3Make(budScale, budScale, budScale);
    }

    float healthShrink = (state.health < 0.35) ? (0.76f + 0.24f * (float)(state.health / 0.35)) : 1.0f;
    float rawCanopy = (float)MAX(0.22, state.canopyRadiusCM * 0.24);
    float maxCanopyCap = 1.65f;
    float eqCanopy = maxCanopyCap * tanhf((rawCanopy * (0.80f + 0.24f * envVigor)) / maxCanopyCap);
    float canopyScale = eqCanopy * (0.24f + 0.76f * seedMaturity) * healthShrink;

    // Steer articulated side branches dynamically toward open interior / away from glass & taller shading neighbors
    for (int b = 0; b < kEBNumSideBranches; ++b) {
        float bTotalLen = fmaxf(0.006f, totalH * 0.52f);
        _sideBranchMaxLen[b] = bTotalLen;
        BOOL branchVis = !hideStems && hasBranchLeaves[b];
        _sideBranchPivot[b].hidden = !branchVis;
        if (branchVis) {
            float bestYaw = _baseSideBranchYaw[b];
            float bestScore = -1e9f;
            for (int step = -3; step <= 3; ++step) {
                float candYaw = _baseSideBranchYaw[b] + (float)step * 0.36f;
                float bx = sinf(candYaw), bz = cosf(candYaw);
                float tipX = px + bx * (sinf(_sideBranchPitch[b]) * bTotalLen + 0.012f);
                float tipZ = pz + bz * (sinf(_sideBranchPitch[b]) * bTotalLen + 0.012f);
                float score = 0.0f;
                if (_wallRadiusAtY) {
                    float rB = _wallRadiusAtY(_rootNode.position.y + bTotalLen * 0.6f) - 0.008f;
                    score += (rB - hypotf(tipX, tipZ)) * 2.5f;
                }
                for (EBPlantNeighborInfo *nb in _neighbors) {
                    if (!nb.alive || nb.plantID == _plantID) { continue; }
                    if (nb.topY >= selfTopY - 0.004f) {
                        score += hypotf(tipX - nb.x, tipZ - nb.z) - nb.canopyRadiusM * 0.6f;
                    }
                }
                if (b == 1) {
                    float dOther = cosf(candYaw - _sideBranchYaw[0]);
                    score -= fmaxf(0.0f, dOther) * 0.03f;
                }
                score -= fabsf((float)step) * 0.0012f;
                if (score > bestScore) { bestScore = score; bestYaw = candYaw; }
            }
            _sideBranchYaw[b] = bestYaw;
            _sideBranchPivot[b].eulerAngles = SCNVector3Make(_sideBranchPitch[b], _sideBranchYaw[b], 0);

            float bVisLen = fmaxf(0.004f, bTotalLen * fminf(1.0f, maxBranchNorm[b] + 0.02f));
            SCNCylinder *bCyl = (SCNCylinder *)_sideBranchStem[b].geometry;
            if (fabsf((float)bCyl.height - bVisLen) > 0.00025f) { bCyl.height = bVisLen; }
            float bRad = stemRadius * 0.62f;
            if (fabsf((float)bCyl.radius - bRad) > 0.00008f) { bCyl.radius = bRad; }
            _sideBranchStem[b].position = SCNVector3Make(0, bVisLen * 0.5f, 0);
            _sideBranchApicalBud[b].position = SCNVector3Make(0, bVisLen, 0);
            _sideBranchApicalBud[b].hidden = (state.health < 0.25);
        }
    }

    float droopFactor = (float)state.waterStress * 0.42f + (state.health < 0.40 ? (float)(0.40 - state.health) * 0.55f : 0.0f);
    _lastTotalH = totalH;
    _lastSegLen = segLen;
    _lastCanopyScale = canopyScale;
    _lastDroopFactor = droopFactor;
    _lastHealth = (float)state.health;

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

        // Dropped abscised leaf resting dry on soil floor
        if (_leafDropped[i]) {
            if (holder.parentNode != _rootNode) {
                [_rootNode addChildNode:holder];
            }
            float dropX = _leafDropOffsetX[i];
            float dropZ = _leafDropOffsetZ[i];
            float floorY = _floorYAtXZ ? (_floorYAtXZ(px + dropX, pz + dropZ) - _rootNode.position.y + 0.0014f) : 0.0016f;
            holder.position = SCNVector3Make(dropX, floorY, dropZ);
            float dropScale = fmaxf(0.28f, canopyScale * 0.70f);
            holder.scale = SCNVector3Make(dropScale, dropScale, dropScale);
            holder.eulerAngles = SCNVector3Make(0.06f, _leafDropYaw[i], ((i % 2 == 0) ? 0.22f : -0.22f));
            continue;
        }

        NSInteger branchIdx = _leafBranchIndex[i];
        if (branchIdx >= 0 && branchIdx < kEBNumSideBranches) {
            if (holder.parentNode != _sideBranchPivot[branchIdx]) {
                [_sideBranchPivot[branchIdx] addChildNode:holder];
            }
        } else {
            NSUInteger segIdx = MIN(kEBStemSegments - 1, (NSUInteger)floorf((float)_leafHeights[i] * kEBStemSegments));
            if (holder.parentNode != _stemPivotNodes[segIdx]) {
                [_stemPivotNodes[segIdx] addChildNode:holder];
            }
        }

        float s = (float)_leafBaseSizes[i] * canopyScale;
        float tilt = (float)_leafTilt[i] + droopFactor;
        float leafReach = fmaxf(0.010f, _leafReachM[i]);

        float leafOriginX = px;
        float leafOriginZ = pz;
        float approxY = _rootNode.position.y;
        float baseYaw = (float)_leafAngles[i];
        float worldYaw = baseYaw;

        if (branchIdx >= 0 && branchIdx < kEBNumSideBranches) {
            float bLen = _sideBranchMaxLen[branchIdx];
            float localY = (float)_leafHeights[i] * bLen;
            holder.position = SCNVector3Make(0, localY, 0);

            float bPitch = _sideBranchPitch[branchIdx];
            float bYaw = _sideBranchYaw[branchIdx];
            float horizR = sinf(bPitch) * localY;
            leafOriginX += sinf(bYaw) * horizR;
            leafOriginZ += cosf(bYaw) * horizR;
            approxY += _sideBranchAttachY[branchIdx] + cosf(bPitch) * localY;
            worldYaw = bYaw + baseYaw;
        } else {
            NSUInteger segIdx = MIN(kEBStemSegments - 1, (NSUInteger)floorf((float)_leafHeights[i] * kEBStemSegments));
            float segLocalY = ((float)_leafHeights[i] * totalH) - (float)segIdx * segLen;
            holder.position = SCNVector3Make(0, MAX(0.0f, MIN(segLen, segLocalY)), 0);
            leafOriginX += _segBendOffsetX[segIdx];
            leafOriginZ += _segBendOffsetZ[segIdx];
            approxY += (float)_leafHeights[i] * totalH;
        }

        float dx = sinf(worldYaw);
        float dz = cosf(worldYaw);
        float yawDelta = 0.0f;

        // 1. Strict multi-elevation glass wall clearance + gap-seeking deflection (ZERO outside-glass clipping)
        if (_wallRadiusAtY) {
            float estReach = leafReach * s;
            float tipApproxY = approxY - sinf(tilt) * estReach + 0.008f;
            float midApproxY = approxY - sinf(tilt) * (estReach * 0.5f) + 0.004f;
            float rMin = fminf(_wallRadiusAtY(approxY), fminf(_wallRadiusAtY(midApproxY), _wallRadiusAtY(tipApproxY)));
            float rWall = fmaxf(0.008f, rMin - 0.0085f);

            float b = leafOriginX * dx + leafOriginZ * dz;
            float c = leafOriginX * leafOriginX + leafOriginZ * leafOriginZ - rWall * rWall;
            float disc = b * b - c;
            float dMax = (disc > 0.0f) ? (-b + sqrtf(disc)) : 0.004f;

            if (estReach > dMax && hypotf(leafOriginX, leafOriginZ) > 0.005f) {
                float inwardYaw = atan2f(-leafOriginX, -leafOriginZ);
                float diff = atan2f(sinf(inwardYaw - worldYaw), cosf(inwardYaw - worldYaw));
                float steer = fmaxf(-0.48f, fminf(0.48f, diff * 0.55f));
                yawDelta += steer;
                float deflectedYaw = worldYaw + steer;
                dx = sinf(deflectedYaw);
                dz = cosf(deflectedYaw);

                b = leafOriginX * dx + leafOriginZ * dz;
                disc = b * b - c;
                dMax = (disc > 0.0f) ? (-b + sqrtf(disc)) : 0.004f;
            }

            float maxScale = fmaxf(0.12f, dMax / leafReach);
            if (s > maxScale) {
                float squeeze = fminf(1.0f, (s - maxScale) / fmaxf(0.1f, s));
                s = maxScale;
                tilt = fmaxf(-0.92f, tilt - squeeze * 0.24f);
            }
        }

        // 2. Asymmetric Inter-Plant Dominance Competition:
        //    - Dominated (shorter/equal) plants are suppressed & pushed away by taller canopies
        //    - Dominant taller plants spread freely over shorter ones (only avoiding piercing their solid central stem)
        if (_neighbors.count > 0) {
            float effYaw = worldYaw + yawDelta;
            dx = sinf(effYaw);
            dz = cosf(effYaw);
            for (EBPlantNeighborInfo *nb in _neighbors) {
                if (!nb.alive || nb.plantID == _plantID) { continue; }
                BOOL isTallDominant = (approxY > nb.topY + 0.005f);
                if (approxY < nb.baseY - 0.008f) { continue; }
                float vx = leafOriginX - nb.x;
                float vz = leafOriginZ - nb.z;
                float safeR = isTallDominant ? 0.0038f : (nb.canopyRadiusM * 0.72f + 0.003f);
                float b = vx * dx + vz * dz;
                if (b >= 0.0f) { continue; }
                float c = vx * vx + vz * vz - safeR * safeR;
                float disc = b * b - c;
                if (disc <= 0.0f) { continue; }

                float enterDist = (c <= 0.0f) ? 0.004f : (-b - sqrtf(disc));
                float curReach = leafReach * s;
                if (enterDist < curReach) {
                    if (isTallDominant) { continue; } // Dominant plant shades shorter plant rather than retreating!

                    float awayYaw = atan2f(vx, vz);
                    float diff = atan2f(sinf(awayYaw - effYaw), cosf(awayYaw - effYaw));
                    float steer = fmaxf(-0.42f, fminf(0.42f, diff * 0.45f));
                    yawDelta += steer;
                    effYaw += steer;
                    dx = sinf(effYaw);
                    dz = cosf(effYaw);

                    b = vx * dx + vz * dz;
                    disc = b * b - c;
                    if (b < 0.0f && disc > 0.0f) {
                        enterDist = (c <= 0.0f) ? 0.004f : (-b - sqrtf(disc));
                        float allowedScale = fmaxf(0.15f, enterDist / leafReach);
                        if (s > allowedScale) {
                            float suppression = (nb.topY > approxY + 0.004f) ? 0.94f : 0.70f;
                            s = s * (1.0f - suppression) + allowedScale * suppression;
                        }
                    }
                }
            }
        }

        // 3. Soil / hardscape floor clearance
        if (_floorYAtXZ) {
            BOOL basalFloor = (_growthMode == EBPlantGrowthMossCushion || _speciesCode == 8 || _speciesCode == 3 || _speciesCode == 11 || _speciesCode == 12 || _speciesCode == 13);
            float effYaw = worldYaw + yawDelta;
            float fdx = sinf(effYaw);
            float fdz = cosf(effYaw);
            float reach = fmaxf(0.004f, leafReach * s * cosf(tilt));
            float tipX = leafOriginX + fdx * reach;
            float tipZ = leafOriginZ + fdz * reach;
            float leafLen = leafReach * s;
            float tipY = approxY - sinf(tilt) * leafLen - (basalFloor ? 0.0018f : 0.0048f) * s;
            float minAllowedY = _floorYAtXZ(tipX, tipZ) + (basalFloor ? 0.0009f : 0.0030f);
            if (tipY < minAllowedY) {
                float deficit = minAllowedY - tipY;
                float liftAngle = asinf(fminf(0.88f, deficit / fmaxf(0.010f, leafLen)));
                tilt = fmaxf(-0.95f, tilt - liftAngle - (basalFloor ? 0.03f : 0.08f));
            }
        }

        holder.scale = SCNVector3Make(s, s, s);
        holder.eulerAngles = SCNVector3Make(tilt, baseYaw + yawDelta, (float)_leafRoll[i]);
    }
}

@end
