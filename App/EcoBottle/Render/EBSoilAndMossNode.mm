#import "EBSoilAndMossNode.h"
#import "EBBottleSceneBuilder.h"
#import "EBProceduralTextures.h"
#import "EBShaderModifiers.h"
#include <math.h>
#include <vector>

static const int kMossCushionCount = 7;
static const float kSoilBaseY = 0.0085f;
static const float kWallInsetM = 0.00045f;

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
    // Organic miniature landscape: two gentle asymmetrical rear mounds + shallow foreground hollow + natural grit ripples
    float dMoundA = hypotf(x + 0.022f, z + 0.018f) / 0.036f;
    float dMoundB = hypotf(x - 0.026f, z + 0.014f) / 0.032f;
    float dHollow = hypotf(x - 0.005f, z - 0.022f) / 0.034f;
    float hills = 0.0046f * expf(-dMoundA * dMoundA)
                + 0.0036f * expf(-dMoundB * dMoundB)
                - 0.0026f * expf(-dHollow * dHollow);
    float micro = 0.0022f * sinf(x * 74.0f + 0.5f) * cosf(z * 68.0f - 0.3f)
                + 0.0012f * cosf((x + z) * 124.0f)
                + 0.0008f * sinf((x - z * 1.3f) * 215.0f + 1.1f);
    return hills + micro;
}

static inline float EBSoilRimWave(float ang) {
    return 0.0025f * sinf(ang * 3.0f + 0.6f)
         + 0.0013f * cosf(ang * 5.0f - 1.1f)
         + 0.0006f * sinf(ang * 8.0f + 0.3f);
}

// Low-poly sharp angular rock for charcoal chips & faceted Seiryu accent stones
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
                                         uint32_t seed,
                                         int rings = 5,
                                         int segs = 8) {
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

struct EBWallCavitySpec {
    float ang;
    float vCenter;
    float angHalfW;
    float vHalfH;
    float depthM;
};

struct EBHardscapeRockSpec {
    float x;
    float y;
    float z;
    float rx;
    float ry;
    float rz;
    BOOL isWood;
};

// Natural cleavage-plane-fractured rock (14 rings x 22 segs) supporting 4 mineral styles without periodic stripes
static void EBAppendNaturalFracturedRock(std::vector<SCNVector3> &verts,
                                         std::vector<SCNVector3> &norms,
                                         std::vector<CGPoint> &uvs,
                                         std::vector<SCNVector3> &colors,
                                         std::vector<int32_t> &indices,
                                         SCNVector3 center,
                                         float rx, float ry, float rz,
                                         float yaw, float pitch, float roll,
                                         float cr, float cg, float cb,
                                         uint32_t stoneStyle,
                                         uint32_t seed) {
    const int rings = 14;
    const int segs = 22;
    const int stride = segs + 1;
    int32_t baseIdx = (int32_t)verts.size();

    float cy = cosf(yaw), sy = sinf(yaw);
    float cp = cosf(pitch), sp = sinf(pitch);
    float crl = cosf(roll), srl = sinf(roll);

    struct CleavagePlane { float nx, ny, nz, d; };
    CleavagePlane planes[10];
    int planeCount = (stoneStyle == 3) ? 7 : (7 + (int)(EBSoilHash(seed + 13u) % 3u));
    for (int p = 0; p < planeCount; ++p) {
        uint32_t ps = seed + (uint32_t)(p * 97 + 401);
        float a = EBSoilRand(ps + 1u) * (float)(2.0 * M_PI);
        float zDir = (EBSoilRand(ps + 2u) - 0.5f) * 2.0f;
        float rXY = sqrtf(fmaxf(0.0f, 1.0f - zDir * zDir));
        float nx = rXY * cosf(a);
        float ny = zDir;
        float nz = rXY * sinf(a);
        if (stoneStyle == 2 && p < 3) {
            // Slanted layered slate cleavage slabs
            nx = 0.28f + (EBSoilRand(ps + 3u) - 0.5f) * 0.25f;
            ny = 0.88f + (EBSoilRand(ps + 4u) - 0.5f) * 0.14f;
            nz = 0.20f + (EBSoilRand(ps + 5u) - 0.5f) * 0.25f;
            float nl = sqrtf(nx * nx + ny * ny + nz * nz);
            nx /= nl; ny /= nl; nz /= nl;
            planes[p] = {nx, ny, nz, 0.42f + 0.18f * EBSoilRand(ps + 6u)};
        } else {
            float dMin = (stoneStyle == 3) ? 0.56f : 0.44f;
            float dSpan = (stoneStyle == 3) ? 0.24f : 0.32f;
            planes[p] = {nx, ny, nz, dMin + dSpan * EBSoilRand(ps + 6u)};
        }
    }

    float sPhase = (float)(seed % 31u) * 0.37f;
    std::vector<SCNVector3> localVerts((size_t)((rings + 1) * stride));
    std::vector<SCNVector3> localNorms((size_t)((rings + 1) * stride), SCNVector3Make(0, 0, 0));

    for (int ir = 0; ir <= rings; ++ir) {
        float v = (float)ir / (float)rings;
        float phi = v * (float)M_PI;
        float sphi = sinf(phi), cphi = cosf(phi);
        for (int is = 0; is <= segs; ++is) {
            float u = (float)is / (float)segs;
            float theta = u * (float)(2.0 * M_PI);
            float vx = sphi * cosf(theta);
            float vy = cphi;
            float vz = sphi * sinf(theta);

            // Clip sharply against bold seeded mineral fracture planes
            float cutWeight = 0.0f;
            for (int p = 0; p < planeCount; ++p) {
                float proj = vx * planes[p].nx + vy * planes[p].ny + vz * planes[p].nz;
                if (proj > planes[p].d) {
                    float over = proj - planes[p].d;
                    vx -= planes[p].nx * over * 0.97f;
                    vy -= planes[p].ny * over * 0.97f;
                    vz -= planes[p].nz * over * 0.97f;
                    cutWeight += over;
                }
            }

            // Style-specific organic mineral roughness (zero periodic waves)
            float rough = 1.0f + 0.045f * sinf(vx * 7.3f + vz * 5.9f + sPhase) * cosf(vy * 6.1f - sPhase);
            if (stoneStyle == 1) {
                // Vesicular lava/basalt pits
                float pit = fmaxf(0.0f, sinf(vx * 16.0f + sPhase) * sinf(vy * 14.0f) * cosf(vz * 15.0f) - 0.38f);
                rough -= pit * 0.09f;
            }
            if (vy < -0.22f) {
                rough *= (1.0f - (-vy - 0.22f) * 0.32f);
            }

            float px = vx * rx * rough;
            float py = vy * ry * rough;
            float pz = vz * rz * rough;

            float x1 = px * crl - py * srl, y1 = px * srl + py * crl, z1 = pz;
            float y2 = y1 * cp - z1 * sp, z2 = y1 * sp + z1 * cp, x2 = x1;
            float x3 = x2 * cy + z2 * sy, z3 = -x2 * sy + z2 * cy, y3 = y2;

            size_t idx = (size_t)(ir * stride + is);
            localVerts[idx] = SCNVector3Make(center.x + x3, center.y + y3, center.z + z3);
            uvs.push_back(CGPointMake(u * 1.4f + (seed % 7u) * 0.13f, v * 1.4f + (seed % 5u) * 0.17f));

            // Deep base burial AO + subtle fracture edge lightening + damp mossy shoulder tint
            float burFrac = fminf(1.0f, fmaxf(0.0f, (vy + 0.55f) / 1.25f));
            float ao = 0.48f + 0.52f * burFrac;
            float edgeChalk = fminf(0.14f, cutWeight * 0.22f);
            float mossTint = (vy > -0.35f && vy < 0.06f && (stoneStyle == 0 || stoneStyle == 2))
                ? fmaxf(0.0f, 0.18f * sinf(theta * 3.0f + sPhase)) : 0.0f;
            float vr = fminf(1.0f, (cr * ao + edgeChalk) * (1.0f - mossTint * 0.45f) + mossTint * 0.08f);
            float vg = fminf(1.0f, (cg * ao + edgeChalk) * (1.0f - mossTint * 0.25f) + mossTint * 0.15f);
            float vb = fminf(1.0f, (cb * ao + edgeChalk) * (1.0f - mossTint * 0.50f) + mossTint * 0.05f);
            colors.push_back(SCNVector3Make(vr, vg, vb));
        }
    }

    for (int ir = 0; ir < rings; ++ir) {
        for (int is = 0; is < segs; ++is) {
            int32_t a = ir * stride + is, b = a + 1;
            int32_t c = (ir + 1) * stride + is, d = c + 1;
            int32_t tris[2][3] = {{a, d, c}, {a, b, d}};
            for (int t = 0; t < 2; ++t) {
                int32_t i0 = tris[t][0], i1 = tris[t][1], i2 = tris[t][2];
                indices.push_back(baseIdx + i0);
                indices.push_back(baseIdx + i1);
                indices.push_back(baseIdx + i2);
                SCNVector3 p0 = localVerts[(size_t)i0], p1 = localVerts[(size_t)i1], p2 = localVerts[(size_t)i2];
                SCNVector3 e1 = SCNVector3Make(p1.x - p0.x, p1.y - p0.y, p1.z - p0.z);
                SCNVector3 e2 = SCNVector3Make(p2.x - p0.x, p2.y - p0.y, p2.z - p0.z);
                SCNVector3 fn = SCNVector3Make(e1.y * e2.z - e1.z * e2.y,
                                               e1.z * e2.x - e1.x * e2.z,
                                               e1.x * e2.y - e1.y * e2.x);
                localNorms[(size_t)i0].x += fn.x; localNorms[(size_t)i0].y += fn.y; localNorms[(size_t)i0].z += fn.z;
                localNorms[(size_t)i1].x += fn.x; localNorms[(size_t)i1].y += fn.y; localNorms[(size_t)i1].z += fn.z;
                localNorms[(size_t)i2].x += fn.x; localNorms[(size_t)i2].y += fn.y; localNorms[(size_t)i2].z += fn.z;
            }
        }
    }
    for (int ir = 0; ir <= rings; ++ir) {
        size_t i0 = (size_t)(ir * stride);
        size_t iN = (size_t)(ir * stride + segs);
        SCNVector3 sum = SCNVector3Make(localNorms[i0].x + localNorms[iN].x,
                                        localNorms[i0].y + localNorms[iN].y,
                                        localNorms[i0].z + localNorms[iN].z);
        localNorms[i0] = sum;
        localNorms[iN] = sum;
    }
    for (size_t i = 0; i < localVerts.size(); ++i) {
        float l = sqrtf(localNorms[i].x * localNorms[i].x + localNorms[i].y * localNorms[i].y + localNorms[i].z * localNorms[i].z);
        SCNVector3 n = (l > 1e-8f)
            ? SCNVector3Make(localNorms[i].x / l, localNorms[i].y / l, localNorms[i].z / l)
            : SCNVector3Make(0, 1, 0);
        verts.push_back(localVerts[i]);
        norms.push_back(n);
    }
}

// Organic twisted driftwood branch with flared soil collar, furrowed bark fluting, and fine tapered pointed tip
static void EBAppendOrganicDriftwoodBranch(std::vector<SCNVector3> &verts,
                                         std::vector<SCNVector3> &norms,
                                         std::vector<CGPoint> &uvs,
                                         std::vector<SCNVector3> &colors,
                                         std::vector<int32_t> &indices,
                                         const std::vector<SCNVector3> &pts,
                                         float baseR,
                                         float tipR,
                                         float twistTurns,
                                         uint32_t seed) {
    if (pts.size() < 2) { return; }
    const int sides = 10;
    const int stride = sides + 1;
    int32_t baseIdx = (int32_t)verts.size();
    float seedPhase = (float)(seed % 31u) * 0.31f;

    for (size_t i = 0; i < pts.size(); ++i) {
        float frac = (float)i / (float)(pts.size() - 1);
        float flare = (i == 0) ? 1.18f : ((i == 1) ? 1.06f : 1.0f);
        float rad = (baseR + (tipR - baseR) * powf(frac, 0.78f)) * flare;

        SCNVector3 tang;
        if (i == 0) {
            tang = SCNVector3Make(pts[1].x - pts[0].x, pts[1].y - pts[0].y, pts[1].z - pts[0].z);
        } else if (i + 1 == pts.size()) {
            tang = SCNVector3Make(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y, pts[i].z - pts[i - 1].z);
        } else {
            tang = SCNVector3Make(pts[i + 1].x - pts[i - 1].x, pts[i + 1].y - pts[i - 1].y, pts[i + 1].z - pts[i - 1].z);
        }
        float tLen = sqrtf(tang.x * tang.x + tang.y * tang.y + tang.z * tang.z);
        if (tLen < 1e-6f) { tang = SCNVector3Make(0, 1, 0); tLen = 1.0f; }
        tang.x /= tLen; tang.y /= tLen; tang.z /= tLen;

        SCNVector3 upRef = (fabsf(tang.y) < 0.90f) ? SCNVector3Make(0, 1, 0) : SCNVector3Make(1, 0, 0);
        SCNVector3 side = SCNVector3Make(tang.y * upRef.z - tang.z * upRef.y,
                                         tang.z * upRef.x - tang.x * upRef.z,
                                         tang.x * upRef.y - tang.y * upRef.x);
        float sLen = sqrtf(side.x * side.x + side.y * side.y + side.z * side.z);
        if (sLen < 1e-6f) { side = SCNVector3Make(0, 0, 1); sLen = 1.0f; }
        side.x /= sLen; side.y /= sLen; side.z /= sLen;
        SCNVector3 out = SCNVector3Make(tang.y * side.z - tang.z * side.y,
                                        tang.z * side.x - tang.x * side.z,
                                        tang.x * side.y - tang.y * side.x);

        float dryHeight = fminf(1.0f, fmaxf(0.0f, frac * 1.15f));
        for (int s = 0; s <= sides; ++s) {
            float u = (float)s / (float)sides;
            float a = u * (float)(2.0 * M_PI);
            float ca = cosf(a), sa = sinf(a);
            float flute = 1.0f + 0.13f * cosf(5.0f * a + frac * twistTurns + seedPhase)
                               + 0.06f * sinf(3.0f * a - frac * 3.5f);
            float rLocal = rad * flute;
            SCNVector3 n = SCNVector3Make(out.x * ca + side.x * sa,
                                          out.y * ca + side.y * sa,
                                          out.z * ca + side.z * sa);
            verts.push_back(SCNVector3Make(pts[i].x + n.x * rLocal,
                                           pts[i].y + n.y * rLocal,
                                           pts[i].z + n.z * rLocal));
            norms.push_back(n);
            uvs.push_back(CGPointMake(u * 2.0f, frac * 4.0f));

            float upSun = fmaxf(0.0f, n.y * 0.5f + 0.5f);
            float ridgeMix = fminf(1.0f, 0.20f * dryHeight + 0.80f * upSun * (0.35f + 0.65f * dryHeight));
            float mult = 0.36f + 0.62f * ridgeMix;
            colors.push_back(SCNVector3Make(mult, mult * 0.96f, mult * 0.90f));
        }
    }

    for (size_t i = 0; i + 1 < pts.size(); ++i) {
        for (int s = 0; s < sides; ++s) {
            int32_t a = baseIdx + (int32_t)i * stride + s;
            int32_t b = a + 1;
            int32_t c = a + stride;
            int32_t d = c + 1;
            indices.push_back(a); indices.push_back(c); indices.push_back(d);
            indices.push_back(a); indices.push_back(d); indices.push_back(b);
        }
    }

    // Pinch smoothly into a weathered tapered/splintered point at tip
    size_t lastRow = (pts.size() - 1) * (size_t)stride;
    SCNVector3 tEnd = SCNVector3Make(pts.back().x - pts[pts.size() - 2].x,
                                     pts.back().y - pts[pts.size() - 2].y,
                                     pts.back().z - pts[pts.size() - 2].z);
    float teL = sqrtf(tEnd.x * tEnd.x + tEnd.y * tEnd.y + tEnd.z * tEnd.z);
    if (teL > 1e-6f) { tEnd.x /= teL; tEnd.y /= teL; tEnd.z /= teL; }
    else { tEnd = SCNVector3Make(0, 1, 0); }
    int32_t tipCenter = (int32_t)verts.size();
    verts.push_back(SCNVector3Make(pts.back().x + tEnd.x * (tipR * 2.8f),
                                   pts.back().y + tEnd.y * (tipR * 2.8f),
                                   pts.back().z + tEnd.z * (tipR * 2.8f)));
    norms.push_back(tEnd);
    uvs.push_back(CGPointMake(0.5f, 1.0f));
    colors.push_back(SCNVector3Make(0.84f, 0.80f, 0.75f));
    for (int s = 0; s < sides; ++s) {
        int32_t r0 = baseIdx + (int32_t)lastRow + s;
        indices.push_back(tipCenter); indices.push_back(r0 + 1); indices.push_back(r0);
    }
}

static inline float EBWrapAngleDiff(float a, float b) {
    float d = fmodf(a - b + (float)M_PI, (float)(2.0 * M_PI));
    if (d < 0.0f) { d += (float)(2.0 * M_PI); }
    return d - (float)M_PI;
}

@implementation EBSoilAndMossNode {
    float _innerRadius;
    NSInteger _shape;
    float _bottleHeightM;
    float _soilHeight;
    float _slopeAmp;
    float _slopeDirX;
    float _slopeDirZ;
    float _humusBottomY;
    float _drainBaseY;
    float _drainH;
    uint32_t _bottleSeed;
    std::vector<EBWallCavitySpec> _wallCavities;
    std::vector<EBHardscapeRockSpec> _hardscapeRocks;
    std::vector<SCNVector3> _vascularPlantXZ;
    NSArray<NSValue *> *_avoidXZPoints;
    SCNMaterial *_soilMaterial;
    SCNMaterial *_soilCoreMaterial;
    SCNMaterial *_soilGranulesMaterial;
    SCNMaterial *_moldOverlayMaterial;
    SCNMaterial *_mossBedMaterial;
    NSMutableArray<SCNMaterial *> *_mossShellMaterials;
    SCNNode *_waterNode;
    SCNNode *_moldOverlayNode;
    SCNNode *_mossCushionsRoot;
    std::vector<uint8_t> _soilOverlayPixels;
}

- (instancetype)initWithConfig:(EBBottleConfig *)config innerRadiusM:(float)innerRadiusM {
    double hEst = MAX(0.14, innerRadiusM * 2.2);
    return [self initWithConfig:config innerRadiusM:innerRadiusM shape:config.bottleShape bottleHeightM:(float)hEst avoidXZPoints:nil visualSeed:0];
}

- (instancetype)initWithConfig:(EBBottleConfig *)config
                  innerRadiusM:(float)innerRadiusM
                         shape:(NSInteger)shape
                 bottleHeightM:(float)bottleHeightM {
    return [self initWithConfig:config innerRadiusM:innerRadiusM shape:shape bottleHeightM:bottleHeightM avoidXZPoints:nil visualSeed:0];
}

- (instancetype)initWithConfig:(EBBottleConfig *)config
                  innerRadiusM:(float)innerRadiusM
                         shape:(NSInteger)shape
                 bottleHeightM:(float)bottleHeightM
                 avoidXZPoints:(NSArray<NSValue *> *)avoidXZPoints {
    return [self initWithConfig:config innerRadiusM:innerRadiusM shape:shape bottleHeightM:bottleHeightM avoidXZPoints:avoidXZPoints visualSeed:0];
}

- (instancetype)initWithConfig:(EBBottleConfig *)config
                  innerRadiusM:(float)innerRadiusM
                         shape:(NSInteger)shape
                 bottleHeightM:(float)bottleHeightM
                 avoidXZPoints:(NSArray<NSValue *> *)avoidXZPoints
                    visualSeed:(uint32_t)visualSeed {
    self = [super init];
    if (self) {
        _innerRadius = innerRadiusM;
        _shape = shape;
        _bottleHeightM = MAX(0.11f, bottleHeightM);
        _avoidXZPoints = [avoidXZPoints copy];

        if (visualSeed != 0u) {
            _bottleSeed = visualSeed;
        } else {
            uint32_t h = (uint32_t)(llround(config.volumeL * 100.0) * 2654435761u)
                       ^ (uint32_t)(llround(config.substrateThicknessCM * 100.0) * 2246822519u)
                       ^ (uint32_t)(config.bottleShape * 3266489917u + config.plants.count * 668265263u);
            for (EBPlantPlacement *pl in config.plants) {
                h = EBSoilHash(h ^ (uint32_t)(pl.speciesCode * 97 + llround(pl.xCM * 31.0) + llround(pl.yCM * 53.0)));
            }
            _bottleSeed = (h == 0u) ? 0x9E3779B9u : h;
        }

        for (NSUInteger i = 0; i < config.plants.count; ++i) {
            EBPlantPlacement *pl = config.plants[i];
            if (pl.speciesCode == 6 || pl.speciesCode == 7) { continue; }
            float px = (i < avoidXZPoints.count) ? (float)avoidXZPoints[i].CGPointValue.x : (float)(pl.xCM * 0.0075);
            float pz = (i < avoidXZPoints.count) ? (float)avoidXZPoints[i].CGPointValue.y : (float)(pl.yCM * 0.0075);
            _vascularPlantXZ.push_back(SCNVector3Make(px, 0.0f, pz));
        }

        double drnCM = (config.drainageType == EBDrainageNone) ? 0.0 : MAX(0.0, config.drainageThicknessCM);
        double chrCM = MAX(0.0, config.charcoalThicknessCM);
        double subCM = MAX(2.0, config.substrateThicknessCM);
        // Keep combined bed height <= ~1/3 of bottle height so foliage & headspace breathe naturally
        float maxTotalM = (_shape == 2 || _shape == 4) ? (_bottleHeightM * 0.30f) : (_bottleHeightM * 0.34f);
        float rawTotalM = (float)((drnCM + chrCM + subCM) * 0.01);
        float scale = (rawTotalM > maxTotalM && rawTotalM > 0.01f) ? (maxTotalM / rawTotalM) : 1.0f;

        float drainH = (drnCM > 0.05) ? fmaxf(0.0040f, fminf(0.0260f, (float)(drnCM * 0.01) * scale * 0.85f)) : 0.0f;
        float charH = (float)(chrCM * 0.01) * scale;
        float subH = fmaxf(0.016f, (float)(subCM * 0.01) * scale);
        _soilHeight = drainH + charH + subH;
        _soilTopY = kSoilBaseY + _soilHeight;
        _slopeAmp = fminf(0.0145f, subH * 0.44f);

        float slopeAz = (EBSoilRand(_bottleSeed + 17u) - 0.5f) * 0.56f;
        _slopeDirZ = 0.78f * cosf(slopeAz) - 0.22f * sinf(slopeAz);
        _slopeDirX = 0.22f * cosf(slopeAz) + 0.78f * sinf(slopeAz);

        // Generate 6-7 dynamic per-bottle localized air cavities around 360° (~3-4 visible from front)
        int cavTarget = 6 + (int)(EBSoilHash(_bottleSeed + 23u) % 2u);
        for (int attempt = 0; attempt < 64 && (int)_wallCavities.size() < cavTarget; ++attempt) {
            uint32_t cs = _bottleSeed + (uint32_t)(attempt * 193 + 501);
            float ang = EBSoilRand(cs + 1u) * (float)(2.0 * M_PI);
            BOOL tooClose = NO;
            for (const EBWallCavitySpec &ex : _wallCavities) {
                if (fabsf(EBWrapAngleDiff(ang, ex.ang)) < 0.54f) { tooClose = YES; break; }
            }
            if (tooClose) { continue; }
            EBWallCavitySpec spec;
            spec.ang = ang;
            spec.vCenter = 0.28f + 0.42f * EBSoilRand(cs + 2u);
            spec.angHalfW = 0.085f + 0.040f * EBSoilRand(cs + 3u);
            spec.vHalfH = 0.085f + 0.035f * EBSoilRand(cs + 4u);
            spec.depthM = 0.0048f + 0.0016f * EBSoilRand(cs + 5u);
            _wallCavities.push_back(spec);
        }

        _rootNode = [SCNNode node];
        _rootNode.name = @"soil_and_moss_root";
        _soilOverlayPixels.resize(64 * 64 * 4, 0);

        [self buildConformalLayersDrainH:drainH charH:charH subH:subH barrierType:config.barrierType];
        {
            NSMutableArray<NSValue *> *cavPts = [NSMutableArray arrayWithCapacity:_wallCavities.size()];
            for (const EBWallCavitySpec &cav : _wallCavities) {
                float yBot = _humusBottomY + EBSoilRimWave(cav.ang);
                float yTop = [self topRimYAtAngle:cav.ang];
                float span = fmaxf(0.010f, yTop - yBot);
                float yPos = yBot + cav.vCenter * span;
                float r = [self conformalRadiusAtY:yPos inset:kWallInsetM + cav.depthM * 0.65f];
                float halfSpan = fminf(0.0045f, cav.depthM * 0.85f);
                SCNVector4 v4 = SCNVector4Make(r * cosf(cav.ang), yPos, r * sinf(cav.ang), halfSpan);
                [cavPts addObject:[NSValue valueWithSCNVector4:v4]];
            }
            _wallCavityWorldPoints = [cavPts copy];
        }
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

- (float)conformalRadiusAtY:(float)y angle:(float)ang inset:(float)insetM {
    float rApothem = [self conformalRadiusAtY:y inset:insetM];
    if (_shape == 5) {
        // Exact hexagonal polar radius matching buildHexPrismFromRadii (vertices at k * pi/3)
        float sector = fmodf(ang, (float)(M_PI / 3.0));
        if (sector < 0.0f) { sector += (float)(M_PI / 3.0); }
        float da = fabsf(sector - (float)(M_PI / 6.0));
        float hexScale = 1.0f / fmaxf(0.8660254f, cosf(da));
        return fmaxf(0.008f, rApothem * hexScale);
    }
    return rApothem;
}

- (float)conformalRadiusAtY:(float)y {
    return [self conformalRadiusAtY:y inset:kWallInsetM];
}

- (float)slopeOffsetAtX:(float)x z:(float)z {
    float rRef = fmaxf(0.015f, [self conformalRadiusAtY:_soilTopY]);
    float normOff = (-_slopeDirZ * (z / rRef) - _slopeDirX * (x / rRef));
    float maxDrop = fmaxf(0.004f, (_soilTopY - _humusBottomY) - 0.009f);
    float raw = normOff * _slopeAmp;
    return fmaxf(-fminf(0.0145f, maxDrop), fminf(0.0145f, raw));
}

- (float)topRimYAtAngle:(float)ang {
    float rEst = [self conformalRadiusAtY:_soilTopY angle:ang inset:kWallInsetM];
    float x = rEst * cosf(ang), z = rEst * sinf(ang);
    return _soilTopY + [self slopeOffsetAtX:x z:z] + EBSoilRimWave(ang);
}

- (float)topsoilYAtX:(float)x z:(float)z {
    float ang = atan2f(z, x);
    float yRimEst = [self topRimYAtAngle:ang];
    float rTop = [self conformalRadiusAtY:yRimEst angle:ang inset:kWallInsetM];
    float rf = fminf(1.0f, hypotf(x, z) / fmaxf(0.005f, rTop));
    float rf3 = rf * rf * rf;
    float edgeTaper = 1.0f - rf3;
    return _soilTopY + [self slopeOffsetAtX:x z:z] + EBTopsoilHeightOffset(x, z) * edgeTaper + EBSoilRimWave(ang) * rf3;
}

- (SCNGeometry *)buildConformalLayerFromY:(float)y0
                                      toY:(float)y1
                                    inset:(float)insetM
                               waveBottom:(BOOL)waveBot
                                  waveTop:(BOOL)waveTop
                              microBumpMM:(float)microMM
                                    tileU:(float)tileU
                                    tileV:(float)tileV {
    return [self buildConformalLayerFromY:y0
                                      toY:y1
                                    inset:insetM
                                 topInset:insetM
                               waveBottom:waveBot
                                  waveTop:waveTop
                                 slopeTop:NO
                              microBumpMM:microMM
                                    tileU:tileU
                                    tileV:tileV];
}

- (SCNGeometry *)buildConformalLayerFromY:(float)y0
                                      toY:(float)y1
                                    inset:(float)insetM
                                 topInset:(float)topInsetM
                               waveBottom:(BOOL)waveBot
                                  waveTop:(BOOL)waveTop
                                 slopeTop:(BOOL)slopeTop
                              microBumpMM:(float)microMM
                                    tileU:(float)tileU
                                    tileV:(float)tileV {
    const int radialSegs = 60;
    const int vRings = 12;

    std::vector<SCNVector3> verts;
    std::vector<SCNVector3> norms;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> indices;

    float rEstTop = [self conformalRadiusAtY:y1 inset:insetM];

    for (int iv = 0; iv <= vRings; ++iv) {
        float v = (float)iv / (float)vRings;
        // Flare recessed inner core cleanly outward only at the top ring so topsoil & rim seal without an exposed band
        float ringInset = insetM;
        if (topInsetM != insetM && v > 0.88f) {
            float f = (v - 0.88f) / 0.12f;
            float smooth = f * f * (3.0f - 2.0f * f);
            ringInset = insetM + (topInsetM - insetM) * smooth;
        }
        for (int is = 0; is <= radialSegs; ++is) {
            float sFrac = (float)is / (float)radialSegs;
            float ang = (float)(2.0 * M_PI * sFrac);
            float ca = cosf(ang), sa = sinf(ang);
            float w = EBSoilRimWave(ang);
            float yb = y0 + (waveBot ? w : 0.0f);
            float slopeOff = slopeTop ? [self slopeOffsetAtX:rEstTop * ca z:rEstTop * sa] : 0.0f;
            float yt = y1 + (waveTop ? w : 0.0f) + slopeOff;
            float y = yb + (yt - yb) * v;
            float clod = (microMM > 0.0f && v < 0.94f)
                ? (microMM * 0.001f * (0.6f * sinf(ang * 13.0f + iv * 2.1f) * cosf(ang * 7.0f - iv * 1.4f)
                                     + 0.4f * sinf(ang * 23.0f - iv * 3.2f)))
                : 0.0f;
            float r = [self conformalRadiusAtY:y angle:ang inset:ringInset] - fmaxf(0.0f, clod);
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
    int rows = MIN(6, MAX(3, (int)ceilf(spanH / 0.0028f)));

    std::vector<SCNVector3> verts, norms, colors;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> indices;

    // 1) Outer glass-facing tightly packed natural 4.2-6.8mm river gravel (pale cream, oatmeal beige, sandy tan, light taupe)
    for (int row = 0; row < rows; ++row) {
        float rowFrac = (row + 0.5f) / (float)rows;
        float yCenter = y0 + rowFrac * spanH;
        float rWall = [self conformalRadiusAtY:yCenter inset:kWallInsetM];
        float circum = (float)(2.0 * M_PI * rWall);
        int cols = MAX(30, (int)(circum / 0.0040f));
        float anglePhase = (row % 2) * ((float)M_PI / cols);

        for (int col = 0; col < cols; ++col) {
            uint32_t seed = (uint32_t)(row * 131 + col * 19 + 4001) + _bottleSeed * 17u;
            float ang = anglePhase + ((float)col / cols) * (float)(2.0 * M_PI)
                      + (EBSoilRand(seed + 1u) - 0.5f) * (1.2f / cols);
            float yTopWave = y1 + EBSoilRimWave(ang);
            float localSpan = fmaxf(0.0035f, yTopWave - y0);
            float yJit = (EBSoilRand(seed + 2u) - 0.5f) * (localSpan / (rows * 1.9f));
            float yPos = fmaxf(y0 + 0.0010f, fminf(yTopWave - 0.0008f, y0 + rowFrac * localSpan + yJit));

            float baseDiam = 0.0042f + 0.0026f * EBSoilRand(seed + 3u);
            float rx = baseDiam * (0.48f + 0.12f * EBSoilRand(seed + 4u));
            float ry = baseDiam * (0.42f + 0.12f * EBSoilRand(seed + 5u));
            float rz = baseDiam * (0.50f + 0.14f * EBSoilRand(seed + 6u));

            float rCenter = fmaxf(0.005f, [self conformalRadiusAtY:yPos angle:ang inset:kWallInsetM] - rx * 0.88f);
            SCNVector3 cPos = SCNVector3Make(rCenter * cosf(ang), yPos, rCenter * sinf(ang));

            float cr, cg, cb;
            float tone = EBSoilRand(seed + 7u);
            float vShade = 0.88f + 0.22f * EBSoilRand(seed + 8u);
            if (tone < 0.34f) {
                // Pale cream / milky quartz pebble
                float s = 0.55f * vShade;
                cr = s * 1.03f; cg = s * 0.99f; cb = s * 0.90f;
            } else if (tone < 0.64f) {
                // Light oatmeal-beige / warm sandy tan gravel
                float s = 0.45f * vShade;
                cr = s * 1.07f; cg = s * 0.96f; cb = s * 0.78f;
            } else if (tone < 0.88f) {
                // Soft light dove-taupe / weathered river gray
                float s = 0.38f * vShade;
                cr = s * 0.99f; cg = s * 0.98f; cb = s * 0.96f;
            } else {
                // Subtle warm muted sandstone accent
                float s = 0.41f * vShade;
                cr = s * 1.10f; cg = s * 0.88f; cb = s * 0.64f;
            }
            if (rowFrac < 0.14f) {
                cr *= 0.90f; cg *= 0.90f; cb *= 0.90f;
            }

            EBAppendOrganicVolcanicStone(verts, norms, uvs, colors, indices,
                                         cPos, rx, ry, rz,
                                         -ang + (EBSoilRand(seed + 9u) - 0.5f) * 0.45f,
                                         (EBSoilRand(seed + 10u) - 0.5f) * 0.65f,
                                         (EBSoilRand(seed + 11u) - 0.5f) * 0.65f,
                                         cr, cg, cb, seed, 4, 6);
        }
    }

    // 2) Interlocking second-row backing stones tucked directly behind Layer 1 so crevices show stones, never black voids
    for (int row = 0; row < rows; ++row) {
        float rowFrac = (row + 0.25f + 0.5f * ((row + 1) % 2)) / (float)rows;
        float yCenter = y0 + fmaxf(0.08f, fminf(0.92f, rowFrac)) * spanH;
        float rWall = [self conformalRadiusAtY:yCenter inset:kWallInsetM];
        float circum = (float)(2.0 * M_PI * rWall);
        int cols2 = MAX(18, (int)(circum / 0.0064f));
        float anglePhase = ((row + 1) % 2) * ((float)M_PI / cols2);

        for (int col = 0; col < cols2; ++col) {
            uint32_t seed = (uint32_t)(row * 167 + col * 23 + 11003) + _bottleSeed * 23u;
            float ang = anglePhase + ((float)col / cols2) * (float)(2.0 * M_PI)
                      + (EBSoilRand(seed + 1u) - 0.5f) * (1.2f / cols2);
            float yJit = (EBSoilRand(seed + 2u) - 0.5f) * (spanH / (rows * 2.0f));
            float yPos = fmaxf(y0 + 0.0010f, fminf(y1 - 0.0008f, yCenter + yJit));

            float baseDiam = 0.0044f + 0.0024f * EBSoilRand(seed + 3u);
            float rx = baseDiam * (0.48f + 0.12f * EBSoilRand(seed + 4u));
            float ry = baseDiam * (0.42f + 0.12f * EBSoilRand(seed + 5u));
            float rz = baseDiam * (0.50f + 0.12f * EBSoilRand(seed + 6u));

            float rCenter = fmaxf(0.005f, [self conformalRadiusAtY:yPos angle:ang inset:kWallInsetM] - rx * 1.42f);
            SCNVector3 cPos = SCNVector3Make(rCenter * cosf(ang), yPos, rCenter * sinf(ang));

            float cr, cg, cb;
            float tone = EBSoilRand(seed + 7u);
            float vShade = (0.86f + 0.18f * EBSoilRand(seed + 8u)) * 0.82f;
            if (tone < 0.36f) {
                float s = 0.52f * vShade;
                cr = s * 1.03f; cg = s * 0.99f; cb = s * 0.90f;
            } else if (tone < 0.72f) {
                float s = 0.43f * vShade;
                cr = s * 1.06f; cg = s * 0.95f; cb = s * 0.78f;
            } else {
                float s = 0.37f * vShade;
                cr = s * 0.99f; cg = s * 0.98f; cb = s * 0.95f;
            }
            if (rowFrac < 0.14f) {
                cr *= 0.90f; cg *= 0.90f; cb *= 0.90f;
            }

            EBAppendOrganicVolcanicStone(verts, norms, uvs, colors, indices,
                                         cPos, rx, ry, rz,
                                         -ang + (EBSoilRand(seed + 9u) - 0.5f) * 0.6f,
                                         (EBSoilRand(seed + 10u) - 0.5f) * 0.8f,
                                         (EBSoilRand(seed + 11u) - 0.5f) * 0.8f,
                                         cr, cg, cb, seed, 3, 5);
        }
    }

    // 3) Fine interstitial light river sand/gravel sealing gaps between pebbles
    float rMean = [self conformalRadiusAtY:(y0 + y1) * 0.5f inset:kWallInsetM];
    int gravelCount = MAX(90, (int)((2.0 * M_PI * rMean) / 0.0040f));
    for (int g = 0; g < gravelCount; ++g) {
        uint32_t seed = (uint32_t)(g * 73 + 17001) + _bottleSeed * 31u;
        float ang = ((float)g / gravelCount) * (float)(2.0 * M_PI) + EBSoilRand(seed + 1u) * 0.25f;
        float relH = EBSoilRand(seed + 2u);
        float localSpan = fmaxf(0.0035f, (y1 + EBSoilRimWave(ang)) - y0);
        float yPos = y0 + 0.0008f + (localSpan - 0.0015f) * relH;
        float rad = 0.00085f + 0.00045f * EBSoilRand(seed + 3u);
        float rCenter = fmaxf(0.005f, [self conformalRadiusAtY:yPos inset:kWallInsetM] - rad * 1.15f);
        float s = 0.42f + 0.14f * EBSoilRand(seed + 4u);
        if (relH < 0.14f) { s *= 0.90f; }
        EBAppendOrganicVolcanicStone(verts, norms, uvs, colors, indices,
                                     SCNVector3Make(rCenter * cosf(ang), yPos, rCenter * sinf(ang)),
                                     rad * 1.15f, rad * 0.88f, rad,
                                     EBSoilRand(seed + 5u) * 3.0f, EBSoilRand(seed + 6u) * 2.0f, 0.0f,
                                     s * 1.05f, s * 0.96f, s * 0.82f, seed, 3, 4);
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
    node.castsShadow = NO;
    return node;
}

- (SCNNode *)buildCharcoalChipsFromY:(float)y0 toY:(float)y1 {
    float spanH = fmaxf(0.004f, y1 - y0);
    int rows = MIN(5, MAX(3, (int)ceilf(spanH / 0.0034f)));

    std::vector<SCNVector3> verts, norms, colors;
    std::vector<int32_t> indices;

    for (int row = 0; row < rows; ++row) {
        float yCenter = y0 + ((row + 0.5f) / rows) * spanH;
        float rWall = [self conformalRadiusAtY:yCenter inset:kWallInsetM];
        int cols = MAX(18, (int)((2.0 * M_PI * rWall) / 0.0058f));
        float phase = (row % 2) * ((float)M_PI / cols);

        for (int col = 0; col < cols; ++col) {
            uint32_t seed = (uint32_t)(row * 131 + col * 19 + 9001) + _bottleSeed * 13u;
            float ang = phase + ((float)col / cols) * (float)(2.0 * M_PI) + (EBSoilRand(seed + 1u) - 0.5f) * (1.2f / cols);
            float wave = EBSoilRimWave(ang);
            float yPos = fmaxf(y0 + wave - 0.0004f, fminf(y1 + wave + 0.0005f, yCenter + wave + (EBSoilRand(seed + 2u) - 0.5f) * 0.0016f));
            float rx = 0.0024f + 0.0015f * EBSoilRand(seed + 3u);
            float ry = 0.0016f + 0.0009f * EBSoilRand(seed + 4u);
            float rz = 0.0021f + 0.0013f * EBSoilRand(seed + 5u);
            float maxHalf = fmaxf(rx, fmaxf(ry, rz));
            float rCenter = fmaxf(0.005f, [self conformalRadiusAtY:yPos angle:ang inset:kWallInsetM] - maxHalf * 0.85f);
            float v = 0.045f + 0.065f * EBSoilRand(seed + 6u);
            EBAppendFacetedRock(verts, norms, colors, indices,
                                SCNVector3Make(rCenter * cosf(ang), yPos, rCenter * sinf(ang)),
                                rx, ry, rz,
                                ang + EBSoilRand(seed + 7u) * 2.0f,
                                EBSoilRand(seed + 8u) * 1.6f,
                                EBSoilRand(seed + 9u) * 1.6f,
                                v, v * 1.02f, v * 1.05f, seed);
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
    mat.roughness.contents = @(0.84);
    mat.metalness.contents = @(0.0);
    geom.materials = @[mat];
    SCNNode *node = [SCNNode nodeWithGeometry:geom];
    node.castsShadow = NO;
    return node;
}

- (float)pocketIndentAtAngle:(float)ang vFrac:(float)vFrac outMask:(float *)outPocketMask {
    float bestMask = 0.0f;
    float bestIndent = 0.0f;
    float pOff = (float)(_bottleSeed % 97u) * 0.13f;
    float edgeWarp = 1.0f + 0.28f * sinf(ang * 29.0f + vFrac * 23.0f + pOff)
                          + 0.16f * cosf(ang * 43.0f - vFrac * 31.0f - pOff);
    for (size_t i = 0; i < _wallCavities.size(); ++i) {
        float da = EBWrapAngleDiff(ang, _wallCavities[i].ang) / _wallCavities[i].angHalfW;
        float dv = (vFrac - _wallCavities[i].vCenter) / _wallCavities[i].vHalfH;
        float dist = sqrtf(da * da + dv * dv) / fmaxf(0.55f, edgeWarp);
        if (dist < 1.0f) {
            float m = 1.0f - dist;
            float steep = powf(m, 0.65f);
            if (steep > bestMask) {
                bestMask = steep;
                bestIndent = steep * _wallCavities[i].depthM;
            }
        }
    }
    float vTaper = 1.0f;
    if (vFrac > 0.88f) { vTaper *= fmaxf(0.0f, (1.0f - vFrac) / 0.12f); }
    if (vFrac < 0.08f) { vTaper *= fmaxf(0.0f, vFrac / 0.08f); }
    float topSeal = (vFrac > 0.94f) ? fmaxf(0.0f, (1.0f - vFrac) / 0.06f) : 1.0f;
    float subtleWave = (0.00028f * (0.5f + 0.5f * sinf(ang * 7.0f + vFrac * 6.0f + pOff))
                      + 0.00018f * (0.5f + 0.5f * cosf(ang * 13.0f - vFrac * 11.0f - pOff))) * topSeal;
    float finalMask = bestMask * vTaper;
    if (outPocketMask) { *outPocketMask = finalMask; }
    return bestIndent * vTaper + subtleWave;
}

- (SCNGeometry *)buildSculptedHumusWallFromY:(float)y0
                                         toY:(float)y1
                                  waveBottom:(BOOL)waveBot
                                       tileU:(float)tileU
                                       tileV:(float)tileV {
    const int radialSegs = 60;
    const int vRings = 18;
    const int stride = radialSegs + 1;

    std::vector<SCNVector3> verts((size_t)((vRings + 1) * stride));
    std::vector<SCNVector3> norms((size_t)((vRings + 1) * stride), SCNVector3Make(0, 0, 0));
    std::vector<CGPoint> uvs((size_t)((vRings + 1) * stride));
    std::vector<SCNVector3> colors((size_t)((vRings + 1) * stride));
    std::vector<int32_t> indices;
    indices.reserve((size_t)(vRings * radialSegs * 6));

    float rEstTop = [self conformalRadiusAtY:y1 inset:kWallInsetM];

    for (int iv = 0; iv <= vRings; ++iv) {
        float v = (float)iv / (float)vRings;
        // Outside the 5 localized air cavities, wall presses flush against glass like real moist peat soil
        float topSeal = (v > 0.94f) ? fmaxf(0.0f, (1.0f - v) / 0.06f) : 1.0f;
        float ringInset = kWallInsetM + 0.00025f * topSeal;
        for (int is = 0; is <= radialSegs; ++is) {
            float sFrac = (float)is / (float)radialSegs;
            float ang = (float)(2.0 * M_PI * sFrac);
            float ca = cosf(ang), sa = sinf(ang);
            float w = EBSoilRimWave(ang);
            float yb = y0 + (waveBot ? w : 0.0f);
            float slopeOff = [self slopeOffsetAtX:rEstTop * ca z:rEstTop * sa];
            float yt = y1 + w + slopeOff;
            float y = yb + (yt - yb) * v;

            float pocketMask = 0.0f;
            float indent = [self pocketIndentAtAngle:ang vFrac:v outMask:&pocketMask];
            float r = [self conformalRadiusAtY:y angle:ang inset:ringInset] - indent;

            size_t idx = (size_t)(iv * stride + is);
            verts[idx] = SCNVector3Make(r * ca, y, r * sa);
            uvs[idx] = CGPointMake(sFrac * tileU, v * tileV);
            float ao = 1.0f - 0.94f * pocketMask;
            colors[idx] = SCNVector3Make(ao * 1.15f, ao * 1.10f, ao * 1.05f);
        }
    }

    for (int iv = 0; iv < vRings; ++iv) {
        for (int is = 0; is < radialSegs; ++is) {
            int32_t a = iv * stride + is, b = a + 1;
            int32_t c = (iv + 1) * stride + is, d = c + 1;
            int32_t tris[2][3] = {{a, c, d}, {a, d, b}};
            for (int t = 0; t < 2; ++t) {
                int32_t i0 = tris[t][0], i1 = tris[t][1], i2 = tris[t][2];
                indices.push_back(i0);
                indices.push_back(i1);
                indices.push_back(i2);
                SCNVector3 p0 = verts[(size_t)i0], p1 = verts[(size_t)i1], p2 = verts[(size_t)i2];
                SCNVector3 e1 = SCNVector3Make(p1.x - p0.x, p1.y - p0.y, p1.z - p0.z);
                SCNVector3 e2 = SCNVector3Make(p2.x - p0.x, p2.y - p0.y, p2.z - p0.z);
                // Outward-facing cross product for CCW winding
                SCNVector3 fn = SCNVector3Make(e1.y * e2.z - e1.z * e2.y,
                                               e1.z * e2.x - e1.x * e2.z,
                                               e1.x * e2.y - e1.y * e2.x);
                norms[(size_t)i0].x += fn.x; norms[(size_t)i0].y += fn.y; norms[(size_t)i0].z += fn.z;
                norms[(size_t)i1].x += fn.x; norms[(size_t)i1].y += fn.y; norms[(size_t)i1].z += fn.z;
                norms[(size_t)i2].x += fn.x; norms[(size_t)i2].y += fn.y; norms[(size_t)i2].z += fn.z;
            }
        }
    }

    // Stitch periodic seam normals at is == 0 and is == radialSegs
    for (int iv = 0; iv <= vRings; ++iv) {
        size_t i0 = (size_t)(iv * stride + 0);
        size_t iN = (size_t)(iv * stride + radialSegs);
        SCNVector3 sum = SCNVector3Make(norms[i0].x + norms[iN].x,
                                        norms[i0].y + norms[iN].y,
                                        norms[i0].z + norms[iN].z);
        norms[i0] = sum;
        norms[iN] = sum;
    }
    for (size_t i = 0; i < norms.size(); ++i) {
        float l = sqrtf(norms[i].x * norms[i].x + norms[i].y * norms[i].y + norms[i].z * norms[i].z);
        if (l > 1e-8f) {
            norms[i].x /= l; norms[i].y /= l; norms[i].z /= l;
        } else {
            norms[i] = SCNVector3Make(0, 1, 0);
        }
    }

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
    return [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc, cSrc] elements:@[elem]];
}

- (SCNNode *)buildBarrierMeshCupAtY:(float)y0 skirtHeight:(float)skirtH {
    const int radialSegs = 60;
    const int floorRings = 3;
    const int wallRings = 9;
    const int totalRings = floorRings + wallRings;
    const int stride = radialSegs + 1;

    float insetWall = fmaxf(0.00022f, kWallInsetM - 0.00018f);
    float rRef = [self conformalRadiusAtY:y0 inset:insetWall];
    float circum = (float)(2.0 * M_PI * rRef);
    float tileScale = 0.009f;
    float meshTileU = fmaxf(12.0f, circum / tileScale);
    float pOff = (float)(_bottleSeed % 71u) * 0.17f;

    std::vector<SCNVector3> verts((size_t)((totalRings + 1) * stride));
    std::vector<SCNVector3> norms((size_t)((totalRings + 1) * stride));
    std::vector<CGPoint> uvs((size_t)((totalRings + 1) * stride));
    std::vector<int32_t> indices;
    indices.reserve((size_t)(totalRings * radialSegs * 6));

    for (int is = 0; is <= radialSegs; ++is) {
        float sFrac = (float)is / (float)radialSegs;
        float ang = (float)(2.0 * M_PI * sFrac);
        float ca = cosf(ang), sa = sinf(ang);
        float w = EBSoilRimWave(ang);
        float yFold = y0 + w;
        float rFold = [self conformalRadiusAtY:yFold angle:ang inset:insetWall];
        float rInner = fmaxf(0.005f, rFold - 0.015f);
        float cutWave = 0.00025f * sinf(ang * 3.0f + pOff) + 0.00015f * cosf(ang * 5.0f - pOff * 1.3f);
        float localSkirt = fmaxf(0.0014f, skirtH + cutWave);

        float arcLen = 0.0f;
        SCNVector3 prevPt = SCNVector3Make(0, 0, 0);
        for (int ir = 0; ir <= totalRings; ++ir) {
            SCNVector3 pt;
            SCNVector3 n;
            if (ir <= floorRings) {
                float f = (float)ir / (float)floorRings;
                float r = rInner + (rFold - rInner) * f;
                // Gentle cup curve tucking under charcoal/soil above gravel
                float y = yFold - 0.00045f * (1.0f - f * f);
                pt = SCNVector3Make(r * ca, y, r * sa);
                float tilt = f * 0.6f;
                n = SCNVector3Make(ca * tilt, sqrtf(1.0f - tilt * tilt), sa * tilt);
            } else {
                float f = (float)(ir - floorRings) / (float)wallRings;
                float y = yFold + localSkirt * f;
                float r = [self conformalRadiusAtY:y angle:ang inset:insetWall];
                pt = SCNVector3Make(r * ca, y, r * sa);
                n = SCNVector3Make(ca, 0.0f, sa);
            }
            if (ir > 0) {
                float dx = pt.x - prevPt.x, dy = pt.y - prevPt.y, dz = pt.z - prevPt.z;
                arcLen += sqrtf(dx * dx + dy * dy + dz * dz);
            }
            prevPt = pt;
            size_t idx = (size_t)(ir * stride + is);
            verts[idx] = pt;
            norms[idx] = n;
            uvs[idx] = CGPointMake(sFrac * meshTileU, arcLen / tileScale);
        }
    }

    for (int ir = 0; ir < totalRings; ++ir) {
        for (int is = 0; is < radialSegs; ++is) {
            int32_t a = ir * stride + is, b = a + 1;
            int32_t c = (ir + 1) * stride + is, d = c + 1;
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
    SCNGeometry *cupGeom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc] elements:@[elem]];

    SCNMaterial *meshMat = [SCNMaterial material];
    meshMat.lightingModelName = SCNLightingModelPhysicallyBased;
    meshMat.diffuse.contents = [EBProceduralTextures meshBarrierTexture];
    meshMat.diffuse.wrapS = SCNWrapModeRepeat;
    meshMat.diffuse.wrapT = SCNWrapModeRepeat;
    meshMat.multiply.contents = [UIColor colorWithRed:0.78 green:0.76 blue:0.72 alpha:1.0];
    meshMat.transparencyMode = SCNTransparencyModeAOne;
    meshMat.blendMode = SCNBlendModeAlpha;
    meshMat.writesToDepthBuffer = NO;
    meshMat.doubleSided = YES;
    meshMat.roughness.contents = @(0.88);
    cupGeom.materials = @[meshMat];

    SCNNode *cupNode = [SCNNode nodeWithGeometry:cupGeom];
    cupNode.renderingOrder = 13;
    cupNode.castsShadow = NO;
    return cupNode;
}

- (void)buildConformalLayersDrainH:(float)drainH
                             charH:(float)charH
                              subH:(float)subH
                       barrierType:(NSInteger)barrierType {
    float curY = kSoilBaseY;
    _drainBaseY = curY;
    _drainH = drainH;

    if (drainH > 0.002f) {
        SCNMaterial *coreMat = [SCNMaterial material];
        coreMat.lightingModelName = SCNLightingModelPhysicallyBased;
        coreMat.diffuse.contents = [EBProceduralTextures drainagePebbleDiffuseTexture];
        coreMat.diffuse.wrapS = SCNWrapModeRepeat;
        coreMat.diffuse.wrapT = SCNWrapModeRepeat;
        coreMat.multiply.contents = [UIColor colorWithRed:0.86 green:0.83 blue:0.78 alpha:1.0];
        coreMat.normal.contents = [EBProceduralTextures drainagePebbleNormalTexture];
        coreMat.normal.wrapS = SCNWrapModeRepeat;
        coreMat.normal.wrapT = SCNWrapModeRepeat;
        coreMat.normal.intensity = 0.85;
        coreMat.roughness.contents = @(0.86);
        [self addConformalLayerNodeFromY:curY toY:curY + drainH
                                   inset:kWallInsetM + 0.0022f
                              waveBottom:NO waveTop:YES
                             microBumpMM:0.0f
                                   tileU:6.0f tileV:2.0f
                             castsShadow:NO
                                material:coreMat];

        [_rootNode addChildNode:[self buildVolcanicDrainagePileFromY:curY toY:curY + drainH + 0.0004f]];

        // Subtle, crystal-clear water-table meniscus dynamically scaled by soil moisture
        SCNMaterial *waterMat = [SCNMaterial material];
        waterMat.lightingModelName = SCNLightingModelPhysicallyBased;
        waterMat.transparencyMode = SCNTransparencyModeAOne;
        waterMat.diffuse.contents = [UIColor colorWithRed:0.80 green:0.88 blue:0.89 alpha:0.14];
        waterMat.transparency = 0.08;
        waterMat.roughness.contents = @(0.02);
        waterMat.metalness.contents = @(0.0);
        waterMat.writesToDepthBuffer = NO;
        SCNGeometry *waterGeom = [self buildConformalLayerFromY:curY
                                                            toY:curY + drainH * 0.36f
                                                          inset:kWallInsetM + 0.0005f
                                                     waveBottom:NO waveTop:NO
                                                    microBumpMM:0.0f
                                                          tileU:1.0f tileV:1.0f];
        waterGeom.materials = @[waterMat];
        _waterNode = [SCNNode nodeWithGeometry:waterGeom];
        _waterNode.pivot = SCNMatrix4MakeTranslation(0.0f, curY, 0.0f);
        _waterNode.position = SCNVector3Make(0.0f, curY, 0.0f);
        _waterNode.scale = SCNVector3Make(1.0f, 0.30f, 1.0f);
        _waterNode.renderingOrder = 14;
        _waterNode.castsShadow = NO;
        [_rootNode addChildNode:_waterNode];

        curY += drainH;

        if (barrierType > 0) {
            float skirtH = 0.0018f + 0.0005f * EBSoilRand(_bottleSeed + 37u);
            [_rootNode addChildNode:[self buildBarrierMeshCupAtY:curY skirtHeight:skirtH]];
            curY += 0.0004f;
        }
    }

    if (charH > 0.002f) {
        SCNMaterial *charCoreMat = [SCNMaterial material];
        charCoreMat.lightingModelName = SCNLightingModelPhysicallyBased;
        charCoreMat.diffuse.contents = [EBProceduralTextures charcoalLayerDiffuseTexture];
        charCoreMat.diffuse.wrapS = SCNWrapModeRepeat;
        charCoreMat.diffuse.wrapT = SCNWrapModeRepeat;
        charCoreMat.normal.contents = [EBProceduralTextures charcoalLayerNormalTexture];
        charCoreMat.normal.wrapS = SCNWrapModeRepeat;
        charCoreMat.normal.wrapT = SCNWrapModeRepeat;
        charCoreMat.normal.intensity = 1.1;
        charCoreMat.roughness.contents = @(0.86);
        [self addConformalLayerNodeFromY:curY toY:curY + charH
                                   inset:0.0065f
                              waveBottom:YES waveTop:YES
                             microBumpMM:0.0f
                                   tileU:4.0f tileV:1.0f
                             castsShadow:NO
                                material:charCoreMat];

        [_rootNode addChildNode:[self buildCharcoalChipsFromY:curY toY:curY + charH]];
        curY += charH;
    }

    _humusBottomY = curY;

    _soilMaterial = [SCNMaterial material];
    _soilMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    _soilMaterial.diffuse.contents = [EBProceduralTextures humusSoilDiffuseTexture];
    _soilMaterial.diffuse.wrapS = SCNWrapModeRepeat;
    _soilMaterial.diffuse.wrapT = SCNWrapModeRepeat;
    _soilMaterial.normal.contents = [EBProceduralTextures humusSoilNormalTexture];
    _soilMaterial.normal.wrapS = SCNWrapModeRepeat;
    _soilMaterial.normal.wrapT = SCNWrapModeRepeat;
    _soilMaterial.normal.intensity = 1.60;
    _soilMaterial.roughness.contents = [EBProceduralTextures humusSoilRoughnessTexture];
    _soilMaterial.roughness.wrapS = SCNWrapModeRepeat;
    _soilMaterial.roughness.wrapT = SCNWrapModeRepeat;
    _soilMaterial.shaderModifiers = [EBShaderModifiers soilProfileModifiers];
    [_soilMaterial setValue:@(0.4f) forKey:@"eb_moisture"];
    [_soilMaterial setValue:@(0.0f) forKey:@"eb_anaerobic"];

    _soilCoreMaterial = [SCNMaterial material];
    _soilCoreMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    _soilCoreMaterial.diffuse.contents = [EBProceduralTextures humusSoilDiffuseTexture];
    _soilCoreMaterial.diffuse.wrapS = SCNWrapModeRepeat;
    _soilCoreMaterial.diffuse.wrapT = SCNWrapModeRepeat;
    _soilCoreMaterial.multiply.contents = [UIColor colorWithRed:0.96 green:0.94 blue:0.92 alpha:1.0];
    _soilCoreMaterial.normal.contents = [EBProceduralTextures humusSoilNormalTexture];
    _soilCoreMaterial.normal.wrapS = SCNWrapModeRepeat;
    _soilCoreMaterial.normal.wrapT = SCNWrapModeRepeat;
    _soilCoreMaterial.normal.intensity = 1.95;
    _soilCoreMaterial.roughness.contents = [EBProceduralTextures humusSoilRoughnessTexture];
    _soilCoreMaterial.roughness.wrapS = SCNWrapModeRepeat;
    _soilCoreMaterial.roughness.wrapT = SCNWrapModeRepeat;
    _soilCoreMaterial.shaderModifiers = [EBShaderModifiers soilProfileModifiers];
    [_soilCoreMaterial setValue:@(0.4f) forKey:@"eb_moisture"];
    [_soilCoreMaterial setValue:@(0.0f) forKey:@"eb_anaerobic"];

    float rMid = [self conformalRadiusAtY:(curY + _soilTopY) * 0.5f inset:kWallInsetM];
    float tileU = fmaxf(4.5f, (float)(2.0 * M_PI * rMid) / 0.048f);
    float tileV = fmaxf(1.5f, subH / 0.042f);
    SCNGeometry *coreGeom = [self buildSculptedHumusWallFromY:curY
                                                          toY:_soilTopY
                                                   waveBottom:(drainH > 0.002f || charH > 0.002f)
                                                        tileU:tileU
                                                        tileV:tileV];
    coreGeom.materials = @[_soilCoreMaterial];
    SCNNode *coreNode = [SCNNode nodeWithGeometry:coreGeom];
    coreNode.castsShadow = NO;
    [_rootNode addChildNode:coreNode];

    [_rootNode addChildNode:[self buildHumusPerimeterMatrixFromY:curY hasCharcoal:(charH > 0.002f)]];
}

- (SCNNode *)buildHumusPerimeterMatrixFromY:(float)y0 hasCharcoal:(BOOL)hasCharcoal {
    float meanTopY = _soilTopY;
    float meanSpanH = fmaxf(0.012f, meanTopY - y0);

    std::vector<SCNVector3> verts, norms, colors;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> indices;

    // 1) Loose tiny irregular dark humus crumbs ONLY inside & along rims of this bottle's localized air cavities
    for (size_t c = 0; c < _wallCavities.size(); ++c) {
        const EBWallCavitySpec &cav = _wallCavities[c];
        for (int k = 0; k < 12; ++k) {
            uint32_t seed = (uint32_t)(c * 997u + (size_t)k * 53u + 21011u) + _bottleSeed * 19u;
            float da = (EBSoilRand(seed + 1u) - 0.5f) * cav.angHalfW * 1.65f;
            float dv = (EBSoilRand(seed + 2u) - 0.5f) * cav.vHalfH * 1.65f;
            float ang = cav.ang + da;
            float vFrac = fmaxf(0.10f, fminf(0.88f, cav.vCenter + dv));
            float yBot = y0 + EBSoilRimWave(ang);
            float yTop = [self topRimYAtAngle:ang];
            float yPos = yBot + vFrac * fmaxf(0.010f, yTop - yBot);

            float pocketMask = 0.0f;
            float indent = [self pocketIndentAtAngle:ang vFrac:vFrac outMask:&pocketMask];
            float rWall = [self conformalRadiusAtY:yPos inset:kWallInsetM];
            float rad = 0.00032f + 0.00036f * EBSoilRand(seed + 3u); // 0.64 - 1.36 mm irregular fine crumb
            float rCenter = fmaxf(0.004f, rWall - 0.00025f - indent * 0.80f);
            float hTone = 0.72f + 0.45f * EBSoilRand(seed + 4u);
            float ao = 0.65f + 0.35f * (1.0f - pocketMask);
            float cr = 0.068f * hTone * ao;
            float cg = 0.048f * hTone * ao;
            float cb = 0.032f * hTone * ao;

            EBAppendFacetedRock(verts, norms, colors, indices,
                                SCNVector3Make(rCenter * cosf(ang), yPos, rCenter * sinf(ang)),
                                rad * (0.8f + 0.4f * EBSoilRand(seed + 5u)),
                                rad * (0.7f + 0.3f * EBSoilRand(seed + 6u)),
                                rad * (0.8f + 0.4f * EBSoilRand(seed + 7u)),
                                EBSoilRand(seed + 8u) * 3.0f,
                                EBSoilRand(seed + 9u) * 2.0f,
                                EBSoilRand(seed + 10u) * 2.0f,
                                cr, cg, cb, seed);
            for (int u = 0; u < 60; ++u) { uvs.push_back(CGPointMake(0.5, 0.5)); }
        }
    }

    // 2) Dynamic per-bottle 3-4 distinct contrasting mineral stones biased toward vascular plant locations
    static const float kStonePalette[6][3] = {
        {0.34f, 0.21f, 0.14f}, // Warm ochre-terracotta river stone
        {0.44f, 0.35f, 0.23f}, // Pale tan sandstone chip
        {0.55f, 0.51f, 0.44f}, // Pale cream limestone/pumice chip
        {0.38f, 0.39f, 0.40f}, // Cool light granite pebble
        {0.47f, 0.41f, 0.32f}, // Pale beige river gravel
        {0.34f, 0.36f, 0.38f}, // Light slate chip
    };
    std::vector<float> plantAnchors;
    float fallbackAnchor = 0.50f + EBSoilRand(_bottleSeed + 79u) * 2.10f;
    for (size_t i = 0; i < _vascularPlantXZ.size(); ++i) {
        float px = _vascularPlantXZ[i].x, pz = _vascularPlantXZ[i].z;
        if (hypotf(px, pz) > 0.008f) {
            plantAnchors.push_back(atan2f(pz, px));
        } else {
            plantAnchors.push_back(fallbackAnchor);
        }
    }
    if (plantAnchors.empty()) {
        plantAnchors.push_back(fallbackAnchor);
    }

    int stoneTarget = 3 + (int)(EBSoilHash(_bottleSeed + 41u) % 2u); // 3..4 stones biased toward plants
    std::vector<float> placedStoneAngles;
    for (int attempt = 0; attempt < 72 && (int)placedStoneAngles.size() < stoneTarget; ++attempt) {
        uint32_t seed = (uint32_t)(attempt * 409 + 8801) + _bottleSeed * 23u;
        float anchorAng = plantAnchors[(size_t)attempt % plantAnchors.size()];
        float ang = anchorAng + (EBSoilRand(seed + 1u) - 0.5f) * 1.55f;
        BOOL bad = NO;
        for (float ex : placedStoneAngles) {
            if (fabsf(EBWrapAngleDiff(ang, ex)) < 0.28f) { bad = YES; break; }
        }
        if (!bad) {
            for (const EBWallCavitySpec &cav : _wallCavities) {
                if (fabsf(EBWrapAngleDiff(ang, cav.ang)) < cav.angHalfW + 0.12f) { bad = YES; break; }
            }
        }
        if (bad) { continue; }
        placedStoneAngles.push_back(ang);

        int palIdx = (int)(EBSoilHash(seed + 7u) % 6u);
        float toneJitter = 0.88f + 0.24f * EBSoilRand(seed + 8u);
        float sr = kStonePalette[palIdx][0] * toneJitter;
        float sg = kStonePalette[palIdx][1] * toneJitter;
        float sb = kStonePalette[palIdx][2] * toneJitter;
        float vFrac = 0.24f + 0.52f * EBSoilRand(seed + 2u);
        float w = 0.0028f + 0.0020f * EBSoilRand(seed + 3u);
        float h = w * (0.65f + 0.22f * EBSoilRand(seed + 4u));
        BOOL rounded = (EBSoilRand(seed + 5u) < 0.55f);

        float yBot = y0 + EBSoilRimWave(ang);
        float yTop = [self topRimYAtAngle:ang];
        float yPos = yBot + vFrac * fmaxf(0.010f, yTop - yBot);
        float radialHalf = w * 0.42f;
        float rWall = [self conformalRadiusAtY:yPos inset:kWallInsetM];
        float rCenter = fmaxf(0.004f, rWall - radialHalf * 0.78f);
        SCNVector3 pos = SCNVector3Make(rCenter * cosf(ang), yPos, rCenter * sinf(ang));
        if (rounded) {
            EBAppendOrganicVolcanicStone(verts, norms, uvs, colors, indices,
                                         pos, radialHalf, h, w,
                                         -ang, 0.14f, -0.10f,
                                         sr, sg, sb, seed, 4, 8);
        } else {
            EBAppendFacetedRock(verts, norms, colors, indices,
                                pos, radialHalf, h, w,
                                -ang, 0.25f, 0.18f,
                                sr, sg, sb, seed);
            for (int u = 0; u < 60; ++u) { uvs.push_back(CGPointMake(0.5, 0.5)); }
        }
    }

    // 3) Sparse irregular tiny pale quartz/perlite micro-specks seeded per bottle
    for (int g = 0; g < 24; ++g) {
        uint32_t seed = (uint32_t)(g * 227 + 9901) + _bottleSeed * 29u;
        float ang = EBSoilRand(seed + 1u) * (float)(2.0 * M_PI);
        float rowFrac = 0.08f + 0.84f * EBSoilRand(seed + 2u);
        float yBot = y0 + EBSoilRimWave(ang);
        float yTop = [self topRimYAtAngle:ang];
        float yPos = yBot + rowFrac * fmaxf(0.010f, yTop - yBot);
        float rad = 0.00024f + 0.00016f * EBSoilRand(seed + 3u);
        float rWall = [self conformalRadiusAtY:yPos inset:kWallInsetM];
        float rCenter = fmaxf(0.004f, rWall - rad * 0.65f);
        float q = 0.46f + 0.24f * EBSoilRand(seed + 4u);
        EBAppendOrganicVolcanicStone(verts, norms, uvs, colors, indices,
                                     SCNVector3Make(rCenter * cosf(ang), yPos, rCenter * sinf(ang)),
                                     rad * 0.9f, rad * 0.85f, rad,
                                     -ang, 0.2f, 0.1f,
                                     q * 1.04f, q * 0.99f, q * 0.92f, seed, 3, 5);
    }

    // 4) Subtle charcoal seam intermingling along lower humus-charcoal interface (~20 tiny shards)
    if (hasCharcoal) {
        for (int s = 0; s < 20; ++s) {
            uint32_t seed = (uint32_t)(s * 83 + 55001) + _bottleSeed * 37u;
            float ang = ((float)s / 20.0f) * (float)(2.0 * M_PI) + EBSoilRand(seed + 1u) * 0.18f;
            float yBot = y0 + EBSoilRimWave(ang);
            float yPos = yBot + (EBSoilRand(seed + 2u) - 0.35f) * 0.0038f;
            float rad = 0.00065f + 0.00042f * EBSoilRand(seed + 3u);
            float rWall = [self conformalRadiusAtY:yPos inset:kWallInsetM];
            float rCenter = fmaxf(0.004f, rWall - rad * 1.02f);
            float v = 0.042f + 0.032f * EBSoilRand(seed + 4u);
            EBAppendFacetedRock(verts, norms, colors, indices,
                                SCNVector3Make(rCenter * cosf(ang), yPos, rCenter * sinf(ang)),
                                rad * 1.1f, rad * 0.72f, rad,
                                EBSoilRand(seed + 5u) * 3.0f, EBSoilRand(seed + 6u) * 2.0f, 0.0f,
                                v, v, v * 1.03f, seed);
            for (int k = 0; k < 60; ++k) { uvs.push_back(CGPointMake(0.5, 0.5)); }
        }
    }

    (void)meanSpanH;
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

    _soilGranulesMaterial = [SCNMaterial material];
    _soilGranulesMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    _soilGranulesMaterial.diffuse.contents = [UIColor whiteColor];
    _soilGranulesMaterial.normal.contents = [EBProceduralTextures humusSoilNormalTexture];
    _soilGranulesMaterial.normal.wrapS = SCNWrapModeRepeat;
    _soilGranulesMaterial.normal.wrapT = SCNWrapModeRepeat;
    _soilGranulesMaterial.normal.intensity = 0.70;
    _soilGranulesMaterial.roughness.contents = @(0.86);
    _soilGranulesMaterial.shaderModifiers = [EBShaderModifiers soilProfileModifiers];
    [_soilGranulesMaterial setValue:@(0.4f) forKey:@"eb_moisture"];
    [_soilGranulesMaterial setValue:@(0.0f) forKey:@"eb_anaerobic"];
    geom.materials = @[_soilGranulesMaterial];

    SCNNode *node = [SCNNode nodeWithGeometry:geom];
    node.castsShadow = NO;
    return node;
}

- (void)buildTopsoilTerrainAndDecor {
    float rTop = [self conformalRadiusAtY:_soilTopY];
    const int radialSegs = 60;
    const int ringSteps = 16;

    std::vector<SCNVector3> verts, norms, topCols;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> indices;

    for (int ir = 0; ir <= ringSteps; ++ir) {
        float rf = (float)ir / (float)ringSteps;
        float rf3 = rf * rf * rf;
        for (int is = 0; is <= radialSegs; ++is) {
            float ang = (float)(2.0 * M_PI * is / radialSegs);
            float yRim = [self topRimYAtAngle:ang];
            float rRim = [self conformalRadiusAtY:yRim angle:ang inset:kWallInsetM];
            float r = rf * rRim;
            float x = r * cosf(ang), z = r * sinf(ang);
            float edgeTaper = 1.0f - rf3;
            float hLocal = EBTopsoilHeightOffset(x, z) * edgeTaper;
            float y = _soilTopY + [self slopeOffsetAtX:x z:z] + hLocal + EBSoilRimWave(ang) * rf3;
            verts.push_back(SCNVector3Make(x, y, z));

            float hEps = 0.0016f;
            float dx = ([self topsoilYAtX:x + hEps z:z] - [self topsoilYAtX:x - hEps z:z]) / (2.0f * hEps);
            float dz = ([self topsoilYAtX:x z:z + hEps] - [self topsoilYAtX:x z:z - hEps]) / (2.0f * hEps);
            float len = sqrtf(dx * dx + 1.0f + dz * dz);
            norms.push_back(SCNVector3Make(-dx / len, 1.0f / len, -dz / len));
            uvs.push_back(CGPointMake(0.5 + (x / (rTop * 2.0f)) * 3.0f, 0.5 + (z / (rTop * 2.0f)) * 3.0f));

            // Natural micro-hollow & glass rim crevice ambient occlusion
            float hollowAO = 1.0f - fmaxf(0.0f, fminf(0.28f, (-hLocal / 0.0040f) * 0.28f));
            float rimAO = (rf > 0.86f) ? (1.0f - 0.34f * ((rf - 0.86f) / 0.14f)) : 1.0f;
            float ao = hollowAO * rimAO;
            topCols.push_back(SCNVector3Make(ao, ao * 0.98f, ao * 0.96f));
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
    SCNGeometrySource *cSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:topCols.data() length:topCols.size() * sizeof(SCNVector3)]
                                                               semantic:SCNGeometrySourceSemanticColor
                                                            vectorCount:topCols.size()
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
    SCNGeometry *topGeom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc, cSrc] elements:@[elem]];
    topGeom.materials = @[_soilMaterial];

    SCNNode *topNode = [SCNNode nodeWithGeometry:topGeom];
    topNode.castsShadow = NO;
    [_rootNode addChildNode:topNode];

    // ~110 organic irregular dark peat clods, flat decomposed bark fibers & crumbly dirt clusters
    std::vector<SCNVector3> dVerts, dNorms, dColors;
    std::vector<CGPoint> dUVs;
    std::vector<int32_t> dIndices;
    for (int k = 0; k < 110; ++k) {
        uint32_t seed = (uint32_t)(k * 131 + 1234) + _bottleSeed * 41u;
        float rf = 0.06f + 0.89f * sqrtf(EBSoilRand(seed + 1u));
        float ang = EBSoilRand(seed + 2u) * (float)(2.0 * M_PI);
        float yRim = [self topRimYAtAngle:ang];
        float rRim = [self conformalRadiusAtY:yRim inset:kWallInsetM];
        float px = rRim * rf * cosf(ang);
        float pz = rRim * rf * sinf(ang);
        float py = [self topsoilYAtX:px z:pz];

        BOOL isBarkFiber = (k % 5 == 0);
        float rx, ry, rz;
        float cr, cg, cb;
        if (isBarkFiber) {
            float len = 0.0012f + 0.0014f * EBSoilRand(seed + 3u);
            rx = len * 0.35f; ry = len * 0.22f; rz = len;
            float bTone = 0.75f + 0.40f * EBSoilRand(seed + 4u);
            cr = 0.095f * bTone; cg = 0.058f * bTone; cb = 0.036f * bTone;
        } else {
            float rad = 0.00055f + 0.00085f * EBSoilRand(seed + 3u); // 1.1 - 2.8 mm irregular peat crumb
            rx = rad * (0.75f + 0.60f * EBSoilRand(seed + 5u));
            ry = rad * (0.45f + 0.35f * EBSoilRand(seed + 6u));
            rz = rad * (0.75f + 0.60f * EBSoilRand(seed + 7u));
            float t = 0.70f + 0.56f * EBSoilRand(seed + 8u);
            cr = 0.065f * t; cg = 0.048f * t; cb = 0.034f * t;
        }

        EBAppendFacetedRock(dVerts, dNorms, dColors, dIndices,
                            SCNVector3Make(px, py + ry * 0.22f, pz),
                            rx, ry, rz,
                            ang + EBSoilRand(seed + 9u) * 2.8f,
                            (EBSoilRand(seed + 10u) - 0.5f) * 0.8f,
                            (EBSoilRand(seed + 11u) - 0.5f) * 0.8f,
                            cr, cg, cb, seed);
        for (int u = 0; u < 60; ++u) { dUVs.push_back(CGPointMake(0.5, 0.5)); }
    }

    // 16 tiny crisp pale mineral/quartz flecks + 18 smooth river micro-pebbles + 10 delicate amber-brown fallen leaf bits on topsoil
    for (int s = 0; s < 16; ++s) {
        uint32_t seed = (uint32_t)(s * 241 + 6101) + _bottleSeed * 43u;
        float rf = 0.14f + 0.76f * sqrtf(EBSoilRand(seed + 1u));
        float ang = EBSoilRand(seed + 2u) * (float)(2.0 * M_PI);
        float yRim = [self topRimYAtAngle:ang];
        float rRim = [self conformalRadiusAtY:yRim inset:kWallInsetM];
        float px = rRim * rf * cosf(ang);
        float pz = rRim * rf * sinf(ang);
        float py = [self topsoilYAtX:px z:pz];
        float rad = 0.00024f + 0.00016f * EBSoilRand(seed + 3u);
        float q = 0.46f + 0.22f * EBSoilRand(seed + 4u);
        EBAppendOrganicVolcanicStone(dVerts, dNorms, dUVs, dColors, dIndices,
                                     SCNVector3Make(px, py + rad * 0.25f, pz),
                                     rad * 1.1f, rad * 0.7f, rad,
                                     ang, 0.2f, 0.1f,
                                     q * 1.04f, q * 0.99f, q * 0.90f, seed, 3, 5);
    }
    for (int p = 0; p < 18; ++p) {
        uint32_t seed = (uint32_t)(p * 313 + 7717) + _bottleSeed * 47u;
        float rf = 0.16f + 0.74f * sqrtf(EBSoilRand(seed + 1u));
        float ang = EBSoilRand(seed + 2u) * (float)(2.0 * M_PI);
        float yRim = [self topRimYAtAngle:ang];
        float rRim = [self conformalRadiusAtY:yRim inset:kWallInsetM];
        float px = rRim * rf * cosf(ang);
        float pz = rRim * rf * sinf(ang);
        float py = [self topsoilYAtX:px z:pz];
        float rad = 0.0014f + 0.0016f * EBSoilRand(seed + 3u); // 2.8 - 6.0 mm smooth natural river accent pebbles
        float tone = EBSoilRand(seed + 4u);
        float cr = (tone < 0.5f) ? 0.34f : 0.48f;
        float cg = (tone < 0.5f) ? 0.33f : 0.44f;
        float cb = (tone < 0.5f) ? 0.31f : 0.38f;
        EBAppendOrganicVolcanicStone(dVerts, dNorms, dUVs, dColors, dIndices,
                                     SCNVector3Make(px, py + rad * 0.32f, pz),
                                     rad * 1.25f, rad * 0.62f, rad * 0.95f,
                                     ang + EBSoilRand(seed + 5u) * 2.0f, 0.18f, 0.14f,
                                     cr, cg, cb, seed, 4, 6);
    }
    for (int lf = 0; lf < 10; ++lf) {
        uint32_t seed = (uint32_t)(lf * 197 + 9127) + _bottleSeed * 53u;
        float rf = 0.18f + 0.70f * sqrtf(EBSoilRand(seed + 1u));
        float ang = EBSoilRand(seed + 2u) * (float)(2.0 * M_PI);
        float yRim = [self topRimYAtAngle:ang];
        float rRim = [self conformalRadiusAtY:yRim inset:kWallInsetM];
        float px = rRim * rf * cosf(ang);
        float pz = rRim * rf * sinf(ang);
        float py = [self topsoilYAtX:px z:pz];
        float len = 0.0038f + 0.0028f * EBSoilRand(seed + 3u);
        float t = 0.75f + 0.35f * EBSoilRand(seed + 4u);
        // Tiny warm russet-ochre dried forest leaf litter resting on damp humus
        EBAppendFacetedRock(dVerts, dNorms, dColors, dIndices,
                            SCNVector3Make(px, py + 0.0006f, pz),
                            len * 0.48f, 0.00035f, len,
                            ang + EBSoilRand(seed + 5u) * 3.1f,
                            (EBSoilRand(seed + 6u) - 0.5f) * 0.32f,
                            (EBSoilRand(seed + 7u) - 0.5f) * 0.32f,
                            0.24f * t, 0.14f * t, 0.065f * t, seed);
        for (int u = 0; u < 60; ++u) { dUVs.push_back(CGPointMake(0.5, 0.5)); }
    }

    SCNGeometrySource *cvSrc = [SCNGeometrySource geometrySourceWithVertices:dVerts.data() count:dVerts.size()];
    SCNGeometrySource *cnSrc = [SCNGeometrySource geometrySourceWithNormals:dNorms.data() count:dNorms.size()];
    SCNGeometrySource *ctSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:dUVs.data() count:dUVs.size()];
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
    SCNGeometry *crumbGeom = [SCNGeometry geometryWithSources:@[cvSrc, cnSrc, ctSrc, ccSrc] elements:@[ceElem]];
    SCNMaterial *crumbMat = [SCNMaterial material];
    crumbMat.lightingModelName = SCNLightingModelPhysicallyBased;
    crumbMat.diffuse.contents = [UIColor whiteColor];
    crumbMat.normal.contents = [EBProceduralTextures humusSoilNormalTexture];
    crumbMat.normal.wrapS = SCNWrapModeRepeat;
    crumbMat.normal.wrapT = SCNWrapModeRepeat;
    crumbMat.normal.intensity = 0.70;
    crumbMat.roughness.contents = @(0.88);
    crumbGeom.materials = @[crumbMat];
    SCNNode *crumbNode = [SCNNode nodeWithGeometry:crumbGeom];
    crumbNode.castsShadow = NO;
    [_rootNode addChildNode:crumbNode];

    // 1) Diverse cleaved hardscape rocks (4 geological mineral styles x 3 asymmetric compositions per bottle)
    _hardscapeRocks.clear();
    NSMutableArray<NSValue *> *creviceAnchors = [NSMutableArray array];

    std::vector<SCNVector3> rockVerts, rockNorms, rockCols;
    std::vector<CGPoint> rockUVs;
    std::vector<int32_t> rockIndices;

    std::vector<SCNVector3> collarVerts, collarNorms, collarCols;
    std::vector<CGPoint> collarUVs;
    std::vector<int32_t> collarIndices;

    float baseClusterAng = 0.42f + (EBSoilRand(_bottleSeed + 109u) - 0.5f) * 0.72f;
    for (int shiftTry = 0; shiftTry < 8; ++shiftTry) {
        float testAng = baseClusterAng + shiftTry * 0.55f;
        float tx = rTop * 0.58f * cosf(testAng);
        float tz = rTop * 0.58f * sinf(testAng);
        BOOL blocked = NO;
        for (NSValue *v in _avoidXZPoints) {
            CGPoint pt = v.CGPointValue;
            if (hypotf(tx - (float)pt.x, tz - (float)pt.y) < rTop * 0.30f + 0.014f) {
                blocked = YES;
                break;
            }
        }
        if (!blocked) {
            baseClusterAng = testAng;
            break;
        }
    }

    uint32_t stoneStyle = EBSoilHash(_bottleSeed + 881u) % 4u; // 0:Seiryu, 1:Basalt, 2:Slate slabs, 3:Stream granite
    uint32_t compStyle = EBSoilHash(_bottleSeed + 919u) % 3u;  // 0:Hero+Companion+Toe, 1:Stepped ridge, 2:Bold crag+pebbles
    struct RockLayoutSpec {
        float angOffset;
        float rFrac;
        float rxFrac;
        float ryFrac;
        float rzFrac;
        float buryFrac;
        float pitch;
        float roll;
    };
    const RockLayoutSpec layoutsByComp[3][3] = {
        // Style 0: Asymmetric main peak + wedged companion slab forming crevice + small toe stone
        {
            { 0.00f, 0.55f, 0.195f, 0.150f, 0.132f, 0.06f,  0.22f, -0.18f},
            { 0.54f, 0.57f, 0.128f, 0.095f, 0.096f, 0.08f, -0.18f,  0.20f},
            {-0.46f, 0.61f, 0.078f, 0.055f, 0.066f, 0.12f,  0.12f,  0.10f},
        },
        // Style 1: 3-stone stepped mountain ridge climbing the flank
        {
            {-0.22f, 0.52f, 0.165f, 0.140f, 0.120f, 0.05f,  0.16f, -0.24f},
            { 0.28f, 0.58f, 0.145f, 0.105f, 0.112f, 0.09f, -0.14f,  0.16f},
            { 0.72f, 0.62f, 0.092f, 0.068f, 0.078f, 0.12f,  0.10f,  0.14f},
        },
        // Style 2: Bold solitary crag outcrop + 2 nested low half-buried pebbles
        {
            { 0.10f, 0.56f, 0.220f, 0.162f, 0.142f, 0.07f,  0.20f,  0.14f},
            {-0.42f, 0.60f, 0.072f, 0.048f, 0.062f, 0.15f,  0.08f, -0.10f},
            { 0.60f, 0.61f, 0.065f, 0.045f, 0.056f, 0.15f, -0.09f,  0.12f},
        },
    };
    const int rockCount = 3;
    for (int i = 0; i < rockCount; ++i) {
        uint32_t rSeed = _bottleSeed + (uint32_t)(i * 313 + 7703);
        const RockLayoutSpec &sp = layoutsByComp[compStyle][i];
        float ang = baseClusterAng + sp.angOffset + (EBSoilRand(rSeed + 1u) - 0.5f) * 0.20f;
        float rx = rTop * sp.rxFrac * (0.90f + 0.20f * EBSoilRand(rSeed + 2u));
        float ry = rTop * sp.ryFrac * (0.90f + 0.20f * EBSoilRand(rSeed + 3u));
        float rz = rTop * sp.rzFrac * (0.90f + 0.20f * EBSoilRand(rSeed + 4u));
        if (stoneStyle == 2) {
            // Slate slabs slightly flatter and wider
            rx *= 1.12f;
            ry *= 0.80f;
        }
        float d = rTop * sp.rFrac;
        float px = d * cosf(ang);
        float pz = d * sinf(ang);

        for (NSValue *v in _avoidXZPoints) {
            CGPoint pt = v.CGPointValue;
            float sep = hypotf(px - (float)pt.x, pz - (float)pt.y);
            float minClear = rx + 0.011f;
            if (sep < minClear) {
                ang += (i % 2 == 0) ? 0.42f : -0.42f;
                px = d * cosf(ang);
                pz = d * sinf(ang);
                break;
            }
        }

        float pyEst = [self topsoilYAtX:px z:pz];
        float maxHalf = fmaxf(rx, rz) * 1.15f;
        float safeR = fmaxf(0.006f, [self conformalRadiusAtY:pyEst + ry inset:kWallInsetM] - maxHalf - 0.004f);
        float dNow = hypotf(px, pz);
        if (dNow > safeR && dNow > 1e-5f) {
            px *= safeR / dNow;
            pz *= safeR / dNow;
        }
        float py = [self topsoilYAtX:px z:pz];
        float centerY = py - ry * sp.buryFrac;

        // Per-style mineral chromatic base tint
        float tone = 0.86f + 0.24f * EBSoilRand(rSeed + 5u);
        float cr, cg, cb;
        if (stoneStyle == 0) {
            // Seiryu cool dark blue-charcoal mountain stone
            cr = 0.44f * tone; cg = 0.47f * tone; cb = 0.52f * tone;
        } else if (stoneStyle == 1) {
            // Dark brown-charcoal porous basalt / volcanic stone
            cr = 0.42f * tone; cg = 0.37f * tone; cb = 0.33f * tone;
        } else if (stoneStyle == 2) {
            // Cool weathered olive-slate river slabs
            cr = 0.43f * tone; cg = 0.45f * tone; cb = 0.43f * tone;
        } else {
            // Warm taupe-grey stream granite
            cr = 0.50f * tone; cg = 0.48f * tone; cb = 0.44f * tone;
        }

        EBAppendNaturalFracturedRock(rockVerts, rockNorms, rockUVs, rockCols, rockIndices,
                                     SCNVector3Make(px, centerY, pz),
                                     rx, ry, rz,
                                     ang + 0.55f + (EBSoilRand(rSeed + 6u) - 0.5f) * 0.65f,
                                     sp.pitch, sp.roll,
                                     cr, cg, cb, stoneStyle, rSeed);

        EBHardscapeRockSpec spec = {px, py, pz, rx, ry, rz, NO};
        _hardscapeRocks.push_back(spec);
        [creviceAnchors addObject:[NSValue valueWithSCNVector4:SCNVector4Make(px, py, pz, fmaxf(rx, rz))]];

        int collarCount = (i == 0) ? 18 : 13;
        for (int c = 0; c < collarCount; ++c) {
            uint32_t cSeed = rSeed + (uint32_t)(c * 59u + 991u);
            float ca = ((float)c / (float)collarCount) * (float)(2.0 * M_PI) + EBSoilRand(cSeed + 1u) * 0.35f;
            float rCollar = fmaxf(rx, rz) * (0.82f + 0.24f * EBSoilRand(cSeed + 2u));
            float cx = px + cosf(ca) * rCollar;
            float cz = pz + sinf(ca) * rCollar;
            float rWallLim = [self conformalRadiusAtY:py inset:kWallInsetM] - 0.002f;
            float cd = hypotf(cx, cz);
            if (cd > rWallLim && cd > 1e-5f) {
                cx *= rWallLim / cd;
                cz *= rWallLim / cd;
            }
            float cy = [self topsoilYAtX:cx z:cz];
            float crRad = 0.00055f + 0.00075f * EBSoilRand(cSeed + 3u);
            float hTone = 0.62f + 0.42f * EBSoilRand(cSeed + 4u);
            EBAppendFacetedRock(collarVerts, collarNorms, collarCols, collarIndices,
                                SCNVector3Make(cx, cy + crRad * 0.22f, cz),
                                crRad * 1.15f, crRad * 0.58f, crRad * 0.95f,
                                ca, (EBSoilRand(cSeed + 5u) - 0.5f) * 0.6f, (EBSoilRand(cSeed + 6u) - 0.5f) * 0.6f,
                                0.055f * hTone, 0.040f * hTone, 0.028f * hTone, cSeed);
            for (int u = 0; u < 60; ++u) { collarUVs.push_back(CGPointMake(0.5, 0.5)); }
        }
    }

    if (!rockVerts.empty()) {
        SCNGeometrySource *rvSrc = [SCNGeometrySource geometrySourceWithVertices:rockVerts.data() count:rockVerts.size()];
        SCNGeometrySource *rnSrc = [SCNGeometrySource geometrySourceWithNormals:rockNorms.data() count:rockNorms.size()];
        SCNGeometrySource *rtSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:rockUVs.data() count:rockUVs.size()];
        SCNGeometrySource *rcSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:rockCols.data() length:rockCols.size() * sizeof(SCNVector3)]
                                                                    semantic:SCNGeometrySourceSemanticColor
                                                                 vectorCount:rockCols.size()
                                                             floatComponents:YES
                                                         componentsPerVector:3
                                                           bytesPerComponent:sizeof(float)
                                                                  dataOffset:0
                                                                  dataStride:sizeof(SCNVector3)];
        SCNGeometryElement *reElem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:rockIndices.data()
                                                                                               length:rockIndices.size() * sizeof(int32_t)]
                                                                   primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                  primitiveCount:rockIndices.size() / 3
                                                                   bytesPerIndex:sizeof(int32_t)];
        SCNGeometry *rockGeom = [SCNGeometry geometryWithSources:@[rvSrc, rnSrc, rtSrc, rcSrc] elements:@[reElem]];
        SCNMaterial *rockMat = [SCNMaterial material];
        rockMat.lightingModelName = SCNLightingModelPhysicallyBased;
        rockMat.diffuse.contents = [EBProceduralTextures seiryuRockDiffuseTexture];
        rockMat.diffuse.wrapS = SCNWrapModeRepeat;
        rockMat.diffuse.wrapT = SCNWrapModeRepeat;
        rockMat.normal.contents = [EBProceduralTextures seiryuRockNormalTexture];
        rockMat.normal.wrapS = SCNWrapModeRepeat;
        rockMat.normal.wrapT = SCNWrapModeRepeat;
        rockMat.normal.intensity = 1.20;
        rockMat.roughness.contents = @(stoneStyle == 1 ? 0.78 : 0.66);
        rockGeom.materials = @[rockMat];
        SCNNode *rockNode = [SCNNode nodeWithGeometry:rockGeom];
        rockNode.castsShadow = YES;
        [_rootNode addChildNode:rockNode];
    }

    // 2) Realistic multi-archetype weathered driftwood (spiderwood roots / half-buried deadwood log / twin bogwood twigs)
    uint32_t woodSeed = _bottleSeed + 5107u;
    uint32_t woodStyle = EBSoilHash(_bottleSeed + 613u) % 3u;
    // Choose a visible foreground/side flank opposite/beside the stone cluster and clear of plant stems
    float candLeft = baseClusterAng + 1.15f;
    float candRight = baseClusterAng - 1.15f;
    float woodBaseAng = (sinf(candLeft) >= sinf(candRight)) ? candLeft : candRight;
    woodBaseAng += (EBSoilRand(woodSeed + 1u) - 0.5f) * 0.30f;
    for (int tryIdx = 0; tryIdx < 8; ++tryIdx) {
        float cand = woodBaseAng + tryIdx * ((tryIdx % 2 == 0 ? 1.0f : -1.0f) * 0.25f);
        float bx = rTop * 0.62f * cosf(cand), bz = rTop * 0.62f * sinf(cand);
        BOOL nearPlant = NO;
        for (NSValue *v in _avoidXZPoints) {
            CGPoint pt = v.CGPointValue;
            if (hypotf(bx - (float)pt.x, bz - (float)pt.y) < 0.015f) { nearPlant = YES; break; }
        }
        if (!nearPlant) { woodBaseAng = cand; break; }
    }

    auto clampWoodPt = [&](float px, float pz, float desiredY) -> SCNVector3 {
        for (NSValue *v in _avoidXZPoints) {
            CGPoint pt = v.CGPointValue;
            float dxP = px - (float)pt.x, dzP = pz - (float)pt.y;
            float distP = hypotf(dxP, dzP);
            if (distP < 0.014f) {
                float push = 0.014f / fmaxf(0.002f, distP);
                px = (float)pt.x + dxP * push;
                pz = (float)pt.y + dzP * push;
            }
        }
        float rBound = [self conformalRadiusAtY:desiredY inset:kWallInsetM] - 0.0065f;
        float pd = hypotf(px, pz);
        if (pd > rBound && pd > 1e-5f) {
            px *= rBound / pd;
            pz *= rBound / pd;
        }
        return SCNVector3Make(px, desiredY, pz);
    };

    std::vector<SCNVector3> woodVerts, woodNorms, woodCols;
    std::vector<CGPoint> woodUVs;
    std::vector<int32_t> woodIndices;

    float sx = rTop * 0.60f * cosf(woodBaseAng);
    float sz = rTop * 0.60f * sinf(woodBaseAng);

    if (woodStyle == 0) {
        // Archetype 0: Sculptural 3D arching spiderwood / azalea root rising organically with 3 forked branches
        float endAng = woodBaseAng + 1.08f + 0.25f * EBSoilRand(woodSeed + 2u);
        float rise = fminf(0.0175f, rTop * 0.28f);
        std::vector<SCNVector3> mainPts;
        for (int k = 0; k < 12; ++k) {
            float f = (float)k / 11.0f;
            float angK = woodBaseAng + (endAng - woodBaseAng) * f + sinf(f * 5.2f) * 0.12f;
            float radK = rTop * (0.60f - 0.08f * f + 0.06f * sinf(f * (float)M_PI));
            float px = radK * cosf(angK), pz = radK * sinf(angK);
            float pyFloor = [self topsoilYAtX:px z:pz];
            float py = (f < 0.18f) ? (pyFloor - 0.0022f * (1.0f - f / 0.18f)) : (pyFloor + 0.0028f + sinf(f * (float)M_PI * 0.82f) * rise);
            mainPts.push_back(clampWoodPt(px, pz, py));
        }
        sx = mainPts[0].x; sz = mainPts[0].z;
        EBAppendOrganicDriftwoodBranch(woodVerts, woodNorms, woodUVs, woodCols, woodIndices,
                                       mainPts, 0.0046f, 0.00055f, 4.8f, woodSeed);
        for (int r = 0; r < 3; ++r) {
            size_t oi = (size_t)(3 + r * 2);
            SCNVector3 o = mainPts[oi];
            SCNVector3 p = mainPts[oi - 1];
            float outA = atan2f(o.z, o.x);
            float dirA = outA * 0.42f + atan2f(o.z - p.z, o.x - p.x) * 0.58f + ((r % 2 == 0) ? 0.56f : -0.62f);
            float len = rTop * (0.30f - r * 0.04f);
            std::vector<SCNVector3> subPts;
            for (int s = 0; s < 7; ++s) {
                float u = (float)s / 6.0f;
                float fx = o.x + cosf(dirA + sinf(u * 3.5f) * 0.28f) * len * u;
                float fz = o.z + sinf(dirA + sinf(u * 3.5f) * 0.28f) * len * u;
                float fyFloor = [self topsoilYAtX:fx z:fz];
                float lift = (r == 1) ? (0.0095f * sinf(u * (float)M_PI * 0.65f)) : (0.0042f * sinf(u * (float)M_PI));
                float fy = o.y * (1.0f - u * 0.60f) + (fyFloor + 0.0024f) * (u * 0.60f) + lift;
                subPts.push_back(clampWoodPt(fx, fz, fy));
            }
            EBAppendOrganicDriftwoodBranch(woodVerts, woodNorms, woodUVs, woodCols, woodIndices,
                                           subPts, 0.0024f, 0.00038f, 3.6f, woodSeed + (uint32_t)(r * 67 + 19));
        }
    } else if (woodStyle == 1) {
        // Archetype 1: Sculpted arching weathered bogwood trunk + 2 upward-forked twigs
        float logEndAng = woodBaseAng + 0.92f;
        std::vector<SCNVector3> logPts;
        for (int k = 0; k < 10; ++k) {
            float f = (float)k / 9.0f;
            float angK = woodBaseAng + (logEndAng - woodBaseAng) * f;
            float radK = rTop * (0.58f + 0.05f * sinf(f * (float)M_PI));
            float px = radK * cosf(angK), pz = radK * sinf(angK);
            float pyFloor = [self topsoilYAtX:px z:pz];
            float py = pyFloor + (f < 0.20f ? -0.0012f : 0.0085f * sinf(f * (float)M_PI * 0.85f) + 0.0020f);
            logPts.push_back(clampWoodPt(px, pz, py));
        }
        sx = logPts[0].x; sz = logPts[0].z;
        EBAppendOrganicDriftwoodBranch(woodVerts, woodNorms, woodUVs, woodCols, woodIndices,
                                       logPts, 0.0052f, 0.00080f, 3.2f, woodSeed);
        for (int nub = 0; nub < 2; ++nub) {
            size_t oi = (size_t)(3 + nub * 3);
            SCNVector3 o = logPts[oi];
            float dirA = atan2f(o.z, o.x) + (nub == 0 ? 0.65f : -0.70f);
            std::vector<SCNVector3> nubPts;
            for (int s = 0; s < 5; ++s) {
                float u = (float)s / 4.0f;
                float fx = o.x + cosf(dirA) * rTop * 0.22f * u;
                float fz = o.z + sinf(dirA) * rTop * 0.22f * u;
                float fy = o.y + 0.0110f * u;
                nubPts.push_back(clampWoodPt(fx, fz, fy));
            }
            EBAppendOrganicDriftwoodBranch(woodVerts, woodNorms, woodUVs, woodCols, woodIndices,
                                           nubPts, 0.0019f, 0.00038f, 2.5f, woodSeed + (uint32_t)(nub * 83 + 41));
        }
    } else {
        // Archetype 2: Twin slender crooked bogwood twigs nestled naturally across damp soil & rock seam
        for (int tw = 0; tw < 2; ++tw) {
            float a0 = woodBaseAng + tw * 0.42f;
            float a1 = a0 + (tw == 0 ? 0.72f : -0.58f);
            float r0 = rTop * (0.60f - tw * 0.05f);
            std::vector<SCNVector3> twPts;
            for (int k = 0; k < 9; ++k) {
                float f = (float)k / 8.0f;
                float angK = a0 + (a1 - a0) * f + sinf(f * 4.5f + tw) * 0.08f;
                float radK = r0 + sinf(f * (float)M_PI) * rTop * 0.04f;
                float px = radK * cosf(angK), pz = radK * sinf(angK);
                float pyFloor = [self topsoilYAtX:px z:pz];
                float py = pyFloor + ((f < 0.22f) ? -0.0012f : (0.0015f + 0.0062f * sinf(f * (float)M_PI * 0.8f)));
                twPts.push_back(clampWoodPt(px, pz, py));
            }
            if (tw == 0) { sx = twPts[0].x; sz = twPts[0].z; }
            EBAppendOrganicDriftwoodBranch(woodVerts, woodNorms, woodUVs, woodCols, woodIndices,
                                           twPts, (tw == 0 ? 0.0028f : 0.0021f), 0.00032f, 4.2f + tw, woodSeed + (uint32_t)(tw * 113));
        }
    }

    if (!woodVerts.empty()) {
        SCNGeometrySource *wvSrc = [SCNGeometrySource geometrySourceWithVertices:woodVerts.data() count:woodVerts.size()];
        SCNGeometrySource *wnSrc = [SCNGeometrySource geometrySourceWithNormals:woodNorms.data() count:woodNorms.size()];
        SCNGeometrySource *wtSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:woodUVs.data() count:woodUVs.size()];
        SCNGeometrySource *wcSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:woodCols.data() length:woodCols.size() * sizeof(SCNVector3)]
                                                                    semantic:SCNGeometrySourceSemanticColor
                                                                 vectorCount:woodCols.size()
                                                             floatComponents:YES
                                                         componentsPerVector:3
                                                           bytesPerComponent:sizeof(float)
                                                                  dataOffset:0
                                                                  dataStride:sizeof(SCNVector3)];
        SCNGeometryElement *weElem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:woodIndices.data()
                                                                                               length:woodIndices.size() * sizeof(int32_t)]
                                                                   primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                  primitiveCount:woodIndices.size() / 3
                                                                   bytesPerIndex:sizeof(int32_t)];
        SCNGeometry *woodGeom = [SCNGeometry geometryWithSources:@[wvSrc, wnSrc, wtSrc, wcSrc] elements:@[weElem]];
        SCNMaterial *woodMat = [SCNMaterial material];
        woodMat.lightingModelName = SCNLightingModelPhysicallyBased;
        woodMat.diffuse.contents = [EBProceduralTextures driftwoodBarkDiffuseTexture];
        woodMat.diffuse.wrapS = SCNWrapModeRepeat;
        woodMat.diffuse.wrapT = SCNWrapModeRepeat;
        woodMat.normal.contents = [EBProceduralTextures driftwoodBarkNormalTexture];
        woodMat.normal.wrapS = SCNWrapModeRepeat;
        woodMat.normal.wrapT = SCNWrapModeRepeat;
        woodMat.normal.intensity = 1.25;
        woodMat.roughness.contents = @(0.84);
        woodGeom.materials = @[woodMat];
        SCNNode *woodNode = [SCNNode nodeWithGeometry:woodGeom];
        woodNode.castsShadow = YES;
        [_rootNode addChildNode:woodNode];
    }

    // Record driftwood base point as shelter/moss anchor & pile damp soil collar crumbs at root entry
    float woodBaseSoilY = [self topsoilYAtX:sx z:sz];
    _hardscapeRocks.push_back({sx, woodBaseSoilY, sz, 0.0055f, 0.0040f, 0.0055f, YES});
    [creviceAnchors addObject:[NSValue valueWithSCNVector4:SCNVector4Make(sx, woodBaseSoilY, sz, 0.0055f)]];
    _hardscapeCreviceAnchors = [creviceAnchors copy];

    for (int c = 0; c < 12; ++c) {
        uint32_t cSeed = woodSeed + (uint32_t)(c * 43u + 331u);
        float ca = ((float)c / 12.0f) * (float)(2.0 * M_PI);
        float cx = sx + cosf(ca) * (0.0038f + 0.0018f * EBSoilRand(cSeed + 1u));
        float cz = sz + sinf(ca) * (0.0038f + 0.0018f * EBSoilRand(cSeed + 2u));
        float cy = [self topsoilYAtX:cx z:cz];
        float crRad = 0.00055f + 0.00060f * EBSoilRand(cSeed + 3u);
        EBAppendFacetedRock(collarVerts, collarNorms, collarCols, collarIndices,
                            SCNVector3Make(cx, cy + crRad * 0.25f, cz),
                            crRad * 1.1f, crRad * 0.6f, crRad * 0.9f,
                            ca, 0.2f, -0.2f, 0.052f, 0.038f, 0.026f, cSeed);
        for (int u = 0; u < 60; ++u) { collarUVs.push_back(CGPointMake(0.5, 0.5)); }
    }

    if (!collarVerts.empty()) {
        SCNGeometrySource *cv2Src = [SCNGeometrySource geometrySourceWithVertices:collarVerts.data() count:collarVerts.size()];
        SCNGeometrySource *cn2Src = [SCNGeometrySource geometrySourceWithNormals:collarNorms.data() count:collarNorms.size()];
        SCNGeometrySource *ct2Src = [SCNGeometrySource geometrySourceWithTextureCoordinates:collarUVs.data() count:collarUVs.size()];
        SCNGeometrySource *cc2Src = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:collarCols.data() length:collarCols.size() * sizeof(SCNVector3)]
                                                                     semantic:SCNGeometrySourceSemanticColor
                                                                  vectorCount:collarCols.size()
                                                              floatComponents:YES
                                                          componentsPerVector:3
                                                            bytesPerComponent:sizeof(float)
                                                                   dataOffset:0
                                                                   dataStride:sizeof(SCNVector3)];
        SCNGeometryElement *ce2Elem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:collarIndices.data()
                                                                                                length:collarIndices.size() * sizeof(int32_t)]
                                                                    primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                   primitiveCount:collarIndices.size() / 3
                                                                    bytesPerIndex:sizeof(int32_t)];
        SCNGeometry *collarGeom = [SCNGeometry geometryWithSources:@[cv2Src, cn2Src, ct2Src, cc2Src] elements:@[ce2Elem]];
        collarGeom.materials = @[crumbMat];
        SCNNode *collarNode = [SCNNode nodeWithGeometry:collarGeom];
        collarNode.castsShadow = YES;
        [_rootNode addChildNode:collarNode];
    }
}

static void EBAppendRootStrand(std::vector<SCNVector3> &verts,
                               std::vector<SCNVector3> &norms,
                               std::vector<SCNVector3> &colors,
                               std::vector<int32_t> &indices,
                               const std::vector<SCNVector3> &pts,
                               float baseR,
                               float tipR,
                               float cr, float cg, float cb) {
    if (pts.size() < 2) { return; }
    const int sides = 4;
    int32_t baseIdx = (int32_t)verts.size();

    for (size_t i = 0; i < pts.size(); ++i) {
        float frac = (float)i / (float)(pts.size() - 1);
        float rad = baseR + (tipR - baseR) * frac;

        SCNVector3 tang;
        if (i == 0) {
            tang = SCNVector3Make(pts[1].x - pts[0].x, pts[1].y - pts[0].y, pts[1].z - pts[0].z);
        } else if (i + 1 == pts.size()) {
            tang = SCNVector3Make(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y, pts[i].z - pts[i - 1].z);
        } else {
            tang = SCNVector3Make(pts[i + 1].x - pts[i - 1].x, pts[i + 1].y - pts[i - 1].y, pts[i + 1].z - pts[i - 1].z);
        }
        float tLen = sqrtf(tang.x * tang.x + tang.y * tang.y + tang.z * tang.z);
        if (tLen < 1e-6f) { tang = SCNVector3Make(0, -1, 0); tLen = 1.0f; }
        tang.x /= tLen; tang.y /= tLen; tang.z /= tLen;

        // Outward glass normal as primary radial axis so root tube hugs curved glass wall
        float radialLen = hypotf(pts[i].x, pts[i].z);
        SCNVector3 out = (radialLen > 1e-5f)
            ? SCNVector3Make(pts[i].x / radialLen, 0.0f, pts[i].z / radialLen)
            : SCNVector3Make(1.0f, 0.0f, 0.0f);
        // Side tangent = cross(tang, out)
        SCNVector3 side = SCNVector3Make(tang.y * out.z - tang.z * out.y,
                                         tang.z * out.x - tang.x * out.z,
                                         tang.x * out.y - tang.y * out.x);
        float sLen = sqrtf(side.x * side.x + side.y * side.y + side.z * side.z);
        if (sLen < 1e-5f) { side = SCNVector3Make(0, 0, 1); sLen = 1.0f; }
        side.x /= sLen; side.y /= sLen; side.z /= sLen;
        // Re-orthogonalize out = cross(side, tang)
        out = SCNVector3Make(side.y * tang.z - side.z * tang.y,
                             side.z * tang.x - side.x * tang.z,
                             side.x * tang.y - side.y * tang.x);

        float shade = 1.0f - 0.24f * frac;
        SCNVector3 col = SCNVector3Make(cr * shade, cg * shade, cb * shade);

        for (int s = 0; s <= sides; ++s) {
            float a = (float)(2.0 * M_PI * s / sides);
            float ca = cosf(a), sa = sinf(a);
            SCNVector3 n = SCNVector3Make(out.x * ca + side.x * sa,
                                          out.y * ca + side.y * sa,
                                          out.z * ca + side.z * sa);
            verts.push_back(SCNVector3Make(pts[i].x + n.x * rad,
                                           pts[i].y + n.y * rad,
                                           pts[i].z + n.z * rad));
            norms.push_back(n);
            colors.push_back(col);
        }
    }

    int stride = sides + 1;
    for (size_t i = 0; i + 1 < pts.size(); ++i) {
        for (int s = 0; s < sides; ++s) {
            int32_t a = baseIdx + (int32_t)i * stride + s;
            int32_t b = a + 1;
            int32_t c = a + stride;
            int32_t d = c + 1;
            indices.push_back(a); indices.push_back(c); indices.push_back(d);
            indices.push_back(a); indices.push_back(d); indices.push_back(b);
        }
    }
}

- (void)buildPerimeterRoots {
    if (_vascularPlantXZ.empty()) { return; }

    std::vector<SCNVector3> verts, norms, colors;
    std::vector<int32_t> indices;

    int totalRoots = 0;
    for (size_t pIdx = 0; pIdx < _vascularPlantXZ.size() && totalRoots < 5; ++pIdx) {
        float px = _vascularPlantXZ[pIdx].x;
        float pz = _vascularPlantXZ[pIdx].z;
        float yCrown = [self topsoilYAtX:px z:pz] - 0.0042f;
        float plantDist = hypotf(px, pz);
        float centerAng = (plantDist > 0.008f)
            ? atan2f(pz, px)
            : ((float)M_PI * 0.5f + (EBSoilRand(_bottleSeed + (uint32_t)pIdx * 67u) - 0.5f) * 1.6f);

        int rootsForPlant = 2 + (int)(EBSoilHash(_bottleSeed + (uint32_t)pIdx * 37u + 11u) % 2u); // 2..3 roots biased toward plant side
        for (int rIdx = 0; rIdx < rootsForPlant && totalRoots < 5; ++rIdx) {
            ++totalRoots;
            uint32_t seed = _bottleSeed + (uint32_t)(pIdx * 733u + rIdx * 197u + 7701u);

            // Azimuth focuses in a natural localized fan near this plant's side rather than 360° everywhere
            float spreadFrac = ((float)rIdx + 0.5f) / (float)rootsForPlant - 0.5f;
            float exitAng = centerAng + spreadFrac * 1.15f + (EBSoilRand(seed + 1u) - 0.5f) * 0.28f;

            float yRimExit = [self topRimYAtAngle:exitAng];
            float localSpan = fmaxf(0.010f, yRimExit - (_humusBottomY + 0.002f));
            // Emerge against the glass at mid-upper depth (22% - 50% below rim), NOT at the top rim!
            float emergeDrop = localSpan * (0.20f + 0.28f * EBSoilRand(seed + 2u));
            float yAtHit = fmaxf(_humusBottomY + 0.006f, yRimExit - emergeDrop);
            float totalDrop = localSpan * (0.50f + 0.36f * EBSoilRand(seed + 3u));
            float yBottom = fmaxf(_humusBottomY + 0.0018f, yRimExit - totalDrop);
            float spanBelowHit = fmaxf(0.004f, yAtHit - yBottom);

            float rWallAtHit = [self conformalRadiusAtY:yAtHit inset:kWallInsetM + 0.00022f];
            float tHit = 0.26f + 0.18f * EBSoilRand(seed + 4u);
            float driftSign = (EBSoilRand(seed + 5u) > 0.5f) ? 1.0f : -1.0f;
            float driftMag = 0.10f + 0.14f * EBSoilRand(seed + 6u);
            float seedWave = EBSoilRand(seed + 7u) * 6.28f;

            const int ptsCount = 12;
            std::vector<SCNVector3> mainPts;
            mainPts.reserve(ptsCount);
            int firstWallIdx = ptsCount;

            for (int k = 0; k < ptsCount; ++k) {
                float frac = (float)k / (float)(ptsCount - 1);
                if (frac < tHit) {
                    // Phase 1: Buried inside soil, arching outward and downward from plant crown toward glass wall
                    float u = frac / tHit;
                    float radialEase = powf(u, 0.85f);
                    float angOffset = sinf(seedWave) * 0.11f * u;
                    float ex = rWallAtHit * cosf(exitAng + angOffset);
                    float ez = rWallAtHit * sinf(exitAng + angOffset);
                    float x = px + (ex - px) * radialEase;
                    float z = pz + (ez - pz) * radialEase;
                    float y = yCrown + (yAtHit - yCrown) * (u * u * 0.90f + 0.10f * u);
                    mainPts.push_back(SCNVector3Make(x, y, z));
                } else if (frac <= 0.88f) {
                    // Phase 2: Grazing along inner glass wall with subtle dipping into soil crevices & pockets
                    if (firstWallIdx > k) { firstWallIdx = k; }
                    float u = (frac - tHit) / (0.88f - tHit);
                    float ang = exitAng + driftSign * driftMag * u + sinf(u * 4.8f + seedWave) * 0.11f;
                    float y = yAtHit - spanBelowHit * u;
                    float yTopAtAng = [self topRimYAtAngle:ang];
                    float vFrac = fmaxf(0.05f, fminf(0.95f, (y - _humusBottomY) / fmaxf(0.01f, yTopAtAng - _humusBottomY)));
                    float pocketMask = 0.0f;
                    float pocketIndent = [self pocketIndentAtAngle:ang vFrac:vFrac outMask:&pocketMask];
                    float dip = 0.00020f + 0.00048f * fmaxf(0.0f, sinf(u * 6.2f + seedWave));
                    float r = [self conformalRadiusAtY:y inset:kWallInsetM + dip + pocketIndent * 0.45f];
                    mainPts.push_back(SCNVector3Make(r * cosf(ang), y, r * sinf(ang)));
                } else {
                    // Phase 3: Tip curves smoothly back inward into soil instead of terminating abruptly on glass
                    SCNVector3 prev = mainPts.back();
                    float prevAng = atan2f(prev.z, prev.x);
                    float u = (frac - 0.88f) / 0.12f;
                    float a = prevAng + driftSign * 0.05f * u;
                    float y = fmaxf(_humusBottomY + 0.0012f, prev.y - 0.0020f * u);
                    float r = [self conformalRadiusAtY:y inset:kWallInsetM + 0.0004f + 0.0028f * u];
                    mainPts.push_back(SCNVector3Make(r * cosf(a), y, r * sinf(a)));
                }
            }

            float baseR = 0.00024f + 0.00010f * EBSoilRand(seed + 8u);
            EBAppendRootStrand(verts, norms, colors, indices, mainPts, baseR, 0.00008f, 0.54f, 0.47f, 0.35f);

            // 1-2 delicate lateral rootlets sprouting only along the glass-visible segment and tucking back into soil
            int branches = 1 + (int)(EBSoilHash(seed + 9u) % 2u);
            for (int b = 0; b < branches; ++b) {
                int startIdx = firstWallIdx + 1 + b * 2;
                if (startIdx >= ptsCount - 2) { break; }
                float sideDir = ((b + rIdx) % 2 == 0) ? 1.0f : -1.0f;
                SCNVector3 origin = mainPts[(size_t)startIdx];
                float originAng = atan2f(origin.z, origin.x);
                std::vector<SCNVector3> subPts;
                subPts.push_back(origin);
                float bSpanY = spanBelowHit * (0.22f + 0.18f * EBSoilRand(seed + 40u + (uint32_t)b));
                float bSpanAng = sideDir * (0.09f + 0.09f * EBSoilRand(seed + 50u + (uint32_t)b));
                for (int sk = 1; sk <= 4; ++sk) {
                    float sf = (float)sk / 4.0f;
                    float a = originAng + bSpanAng * sf + sinf(sf * 3.1f) * 0.025f;
                    float sy = fmaxf(_humusBottomY + 0.0014f, origin.y - bSpanY * sf);
                    float yTopA = [self topRimYAtAngle:a];
                    float svFrac = fmaxf(0.05f, fminf(0.95f, (sy - _humusBottomY) / fmaxf(0.01f, yTopA - _humusBottomY)));
                    float pocketMask = 0.0f;
                    float pocketIndent = [self pocketIndentAtAngle:a vFrac:svFrac outMask:&pocketMask];
                    float tuckIn = (sk == 4) ? 0.0018f : 0.0f;
                    float sr = [self conformalRadiusAtY:sy inset:kWallInsetM + 0.00035f + pocketIndent * 0.45f + tuckIn];
                    subPts.push_back(SCNVector3Make(sr * cosf(a), sy, sr * sinf(a)));
                }
                EBAppendRootStrand(verts, norms, colors, indices, subPts, baseR * 0.56f, 0.00007f, 0.48f, 0.41f, 0.30f);
            }
        }
    }

    if (verts.empty()) { return; }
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
    SCNGeometry *rootGeom = [SCNGeometry geometryWithSources:@[vSrc, nSrc, cSrc] elements:@[elem]];
    SCNMaterial *rootMat = [SCNMaterial material];
    rootMat.lightingModelName = SCNLightingModelPhysicallyBased;
    rootMat.diffuse.contents = [UIColor whiteColor];
    rootMat.roughness.contents = @(0.78);
    rootMat.doubleSided = YES;
    rootGeom.materials = @[rootMat];

    SCNNode *node = [SCNNode nodeWithGeometry:rootGeom];
    node.castsShadow = NO;
    [_rootNode addChildNode:node];
}

- (void)buildMoldOverlay {
    float rTop = [self conformalRadiusAtY:_soilTopY] * 0.94f;
    const int radialSegs = 36;
    const int ringSteps = 6;
    std::vector<SCNVector3> verts, norms;
    std::vector<CGPoint> uvs;
    std::vector<int32_t> indices;

    for (int ir = 0; ir <= ringSteps; ++ir) {
        float rf = (float)ir / (float)ringSteps;
        float r = rf * rTop;
        for (int is = 0; is <= radialSegs; ++is) {
            float ang = (float)(2.0 * M_PI * is / radialSegs);
            float x = r * cosf(ang), z = r * sinf(ang);
            float y = [self topsoilYAtX:x z:z] + 0.0014f;
            verts.push_back(SCNVector3Make(x, y, z));
            norms.push_back(SCNVector3Make(0, 1, 0));
            uvs.push_back(CGPointMake(0.5f + x / (2.0f * fmaxf(0.01f, rTop)), 0.5f + z / (2.0f * fmaxf(0.01f, rTop))));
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
    SCNGeometryElement *elem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:indices.data() length:indices.size() * sizeof(int32_t)]
                                                             primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                            primitiveCount:indices.size() / 3
                                                             bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *cap = [SCNGeometry geometryWithSources:@[vSrc, nSrc, tSrc] elements:@[elem]];
    _moldOverlayMaterial = [SCNMaterial material];
    _moldOverlayMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    _moldOverlayMaterial.diffuse.contents = [UIColor clearColor];
    _moldOverlayMaterial.transparent.contents = [UIColor clearColor];
    _moldOverlayMaterial.transparencyMode = SCNTransparencyModeAOne;
    _moldOverlayMaterial.roughness.contents = @(0.92);
    _moldOverlayMaterial.writesToDepthBuffer = NO;
    cap.materials = @[_moldOverlayMaterial];

    _moldOverlayNode = [SCNNode nodeWithGeometry:cap];
    _moldOverlayNode.hidden = YES;
    [_rootNode addChildNode:_moldOverlayNode];
}

- (void)buildMossCushions {
    float rTop = [self conformalRadiusAtY:_soilTopY];
    _mossCushionsRoot = [SCNNode node];
    _mossShellMaterials = [NSMutableArray arrayWithCapacity:5];

    _mossBedMaterial = [SCNMaterial material];
    _mossBedMaterial.lightingModelName = SCNLightingModelPhysicallyBased;
    _mossBedMaterial.diffuse.contents = [EBProceduralTextures mossDiffuseTexture];
    _mossBedMaterial.diffuse.wrapS = SCNWrapModeRepeat;
    _mossBedMaterial.diffuse.wrapT = SCNWrapModeRepeat;
    _mossBedMaterial.normal.contents = [EBProceduralTextures mossNormalTexture];
    _mossBedMaterial.normal.wrapS = SCNWrapModeRepeat;
    _mossBedMaterial.normal.wrapT = SCNWrapModeRepeat;
    _mossBedMaterial.normal.intensity = 1.40;
    _mossBedMaterial.roughness.contents = @(0.96);

    struct MossMoundSpec {
        float mx;
        float mz;
        float rCushion;
        float heightScale;
        BOOL isSeamTuft;
    };
    std::vector<MossMoundSpec> mounds;
    float mossPhase = (float)(_bottleSeed % 53u) * 0.12f;

    // 1) Crevice cushions tucked against hardscape rocks & driftwood base seams
    for (size_t hi = 0; hi < _hardscapeRocks.size(); ++hi) {
        const EBHardscapeRockSpec &hs = _hardscapeRocks[hi];
        uint32_t seed = _bottleSeed + (uint32_t)(hi * 419u + 8831u);
        int padsForAnchor = (hi == 0) ? 2 : 1;
        for (int p = 0; p < padsForAnchor; ++p) {
            float angFromAnchor = atan2f(hs.z, hs.x) + (float)M_PI * (0.45f + 0.55f * p) + (EBSoilRand(seed + (uint32_t)p * 7u) - 0.5f) * 0.8f;
            float offsetR = fmaxf(hs.rx, hs.rz) * (0.86f + 0.25f * EBSoilRand(seed + (uint32_t)p * 11u));
            float mx = hs.x + cosf(angFromAnchor) * offsetR;
            float mz = hs.z + sinf(angFromAnchor) * offsetR;
            float rc = fminf(rTop * 0.17f, fmaxf(0.0055f, fmaxf(hs.rx, hs.rz) * (0.95f - 0.15f * p)));
            mounds.push_back({mx, mz, rc, 0.42f, YES});
        }
    }

    // 2) Organic damp-slope moss pillows distributed across foreground & flanks
    for (int i = 0; i < 6; ++i) {
        uint32_t seed = _bottleSeed + (uint32_t)(i * 211u + 3001u);
        double angCenter = (2.0 * M_PI * i) / 6.0 + (i % 2) * 0.28 + mossPhase;
        float distFrac = (i == 0) ? 0.16f : (0.34f + 0.28f * ((i % 3) / 2.0f));
        float rCushion = fminf(rTop * 0.22f, rTop * (0.15f + 0.05f * (i % 2)));
        float mx = rTop * distFrac * cosf((float)angCenter);
        float mz = rTop * distFrac * sinf((float)angCenter);
        mounds.push_back({mx, mz, rCushion, 0.36f + 0.06f * EBSoilRand(seed + 1u), NO});
    }

    // Optimized organic pillow geometry (rings = 7, segs = 18) + 3 volumetric fur shells for smooth GPU frame times
    std::vector<SCNVector3> bedVerts, bedNorms, bedCols;
    std::vector<CGPoint> bedUVs;
    std::vector<float> rimTapers;
    std::vector<int32_t> bedIndices;

    for (size_t i = 0; i < mounds.size(); ++i) {
        const MossMoundSpec &md = mounds[i];
        const int rings = 7, segs = 18;
        int32_t bBase = (int32_t)bedVerts.size();
        float pOff = (float)(_bottleSeed % 47u) * 0.19f + (float)i * 1.13f;

        for (int ir = 0; ir <= rings; ++ir) {
            float rf = (float)ir / (float)rings;
            float taper = powf(fmaxf(0.0f, cosf(rf * (float)(M_PI * 0.5))), 0.65f);
            for (int is = 0; is <= segs; ++is) {
                float u = (float)is / (float)segs;
                float th = u * (float)(2.0 * M_PI);
                float lobe = 0.78f + 0.22f * sinf(th * 3.0f + pOff) + 0.12f * cosf(th * 5.0f - pOff * 0.7f);
                float rr = rf * md.rCushion * lobe;
                float vx = md.mx + rr * cosf(th);
                float vz = md.mz + rr * sinf(th);

                float baseY = [self topsoilYAtX:vx z:vz];
                float rSafeWall = fminf(rTop, [self conformalRadiusAtY:baseY inset:kWallInsetM]) * 0.88f;
                float dMax = hypotf(vx, vz);
                if (dMax > rSafeWall && dMax > 1e-4f) {
                    vx *= rSafeWall / dMax;
                    vz *= rSafeWall / dMax;
                    baseY = [self topsoilYAtX:vx z:vz];
                }

                float microUndulate = 0.86f + 0.18f * sinf(vx * 180.0f + pOff) * cosf(vz * 180.0f - pOff);
                float dome = cosf(rf * (float)(M_PI * 0.5)) * md.rCushion * md.heightScale * microUndulate;
                float tuckSink = (rf > 0.72f) ? (((rf - 0.72f) / 0.28f) * 0.0018f) : 0.0f;
                float vy = baseY + dome - tuckSink;

                bedVerts.push_back(SCNVector3Make(vx, vy, vz));
                SCNVector3 nrm = SCNVector3Make(cosf(th) * rf * 0.45f, 0.89f, sinf(th) * rf * 0.45f);
                float nl = sqrtf(nrm.x * nrm.x + nrm.y * nrm.y + nrm.z * nrm.z);
                if (nl > 1e-6f) { nrm.x /= nl; nrm.y /= nl; nrm.z /= nl; }
                bedNorms.push_back(nrm);
                bedUVs.push_back(CGPointMake(0.5 + vx * 36.0, 0.5 + vz * 36.0));
                rimTapers.push_back(taper);

                float ao = 1.16f - 0.68f * powf(rf, 1.55f);
                if (md.isSeamTuft && rf > 0.6f) { ao *= 0.86f; }
                bedCols.push_back(SCNVector3Make(ao * 0.96f, ao * 1.02f, ao * 0.90f));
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
    }

    // Layer 0: Opaque deep mossy bed core
    SCNGeometrySource *bvSrc = [SCNGeometrySource geometrySourceWithVertices:bedVerts.data() count:bedVerts.size()];
    SCNGeometrySource *bnSrc = [SCNGeometrySource geometrySourceWithNormals:bedNorms.data() count:bedNorms.size()];
    SCNGeometrySource *btSrc = [SCNGeometrySource geometrySourceWithTextureCoordinates:bedUVs.data() count:bedUVs.size()];
    SCNGeometrySource *bcSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:bedCols.data() length:bedCols.size() * sizeof(SCNVector3)]
                                                                semantic:SCNGeometrySourceSemanticColor
                                                             vectorCount:bedCols.size()
                                                         floatComponents:YES
                                                     componentsPerVector:3
                                                       bytesPerComponent:sizeof(float)
                                                              dataOffset:0
                                                              dataStride:sizeof(SCNVector3)];
    SCNGeometryElement *bElem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:bedIndices.data()
                                                                                          length:bedIndices.size() * sizeof(int32_t)]
                                                              primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                             primitiveCount:bedIndices.size() / 3
                                                              bytesPerIndex:sizeof(int32_t)];
    SCNGeometry *bedGeom = [SCNGeometry geometryWithSources:@[bvSrc, bnSrc, btSrc, bcSrc] elements:@[bElem]];
    bedGeom.materials = @[_mossBedMaterial];
    SCNNode *bedNode = [SCNNode nodeWithGeometry:bedGeom];
    bedNode.castsShadow = NO;
    [_mossCushionsRoot addChildNode:bedNode];

    // Layers 1..3: Volumetric GPU procedural star-moss shells (cuts overdraw ~40% while keeping velvety depth)
    for (int sh = 1; sh <= 3; ++sh) {
        float shNorm = (float)sh / 3.0f;
        float disp = shNorm * 0.00145f;
        std::vector<SCNVector3> shVerts(bedVerts.size());
        for (size_t vi = 0; vi < bedVerts.size(); ++vi) {
            float d = disp * rimTapers[vi];
            shVerts[vi] = SCNVector3Make(bedVerts[vi].x + bedNorms[vi].x * d,
                                         bedVerts[vi].y + bedNorms[vi].y * d,
                                         bedVerts[vi].z + bedNorms[vi].z * d);
        }
        SCNGeometrySource *svSrc = [SCNGeometrySource geometrySourceWithVertices:shVerts.data() count:shVerts.size()];
        SCNGeometry *shGeom = [SCNGeometry geometryWithSources:@[svSrc, bnSrc, btSrc] elements:@[bElem]];
        SCNMaterial *shMat = [SCNMaterial material];
        shMat.lightingModelName = SCNLightingModelPhysicallyBased;
        shMat.diffuse.contents = [UIColor whiteColor];
        shMat.roughness.contents = @(0.94);
        shMat.doubleSided = YES;
        shMat.writesToDepthBuffer = YES;
        shMat.shaderModifiers = [EBShaderModifiers mossShellModifiers];
        [shMat setValue:@(shNorm) forKey:@"eb_shellIndex"];
        [shMat setValue:@(1.0f) forKey:@"eb_mossHealth"];
        shGeom.materials = @[shMat];
        [_mossShellMaterials addObject:shMat];

        SCNNode *shNode = [SCNNode nodeWithGeometry:shGeom];
        shNode.castsShadow = NO;
        shNode.renderingOrder = 1;
        [_mossCushionsRoot addChildNode:shNode];
    }

    // Delicate botanical moss sporophyte setae + tiny nodding olive-amber capsules for close-up realism
    std::vector<SCNVector3> spVerts, spNorms, spCols;
    std::vector<int32_t> spIndices;
    int totalSporophytes = 0;
    for (size_t i = 0; i < mounds.size() && totalSporophytes < 14; ++i) {
        if ((i % 2) != 0) { continue; }
        const MossMoundSpec &md = mounds[i];
        for (int p = 0; p < 2 && totalSporophytes < 14; ++p) {
            ++totalSporophytes;
            uint32_t seed = _bottleSeed + (uint32_t)(i * 193 + p * 73 + 911);
            float sf = 0.22f + 0.35f * EBSoilRand(seed + 1u);
            float sa = EBSoilRand(seed + 2u) * (float)(2.0 * M_PI);
            float sx = md.mx + md.rCushion * sf * cosf(sa);
            float sz = md.mz + md.rCushion * sf * sinf(sa);
            float rSafeWall = fminf(rTop, [self conformalRadiusAtY:_soilTopY inset:kWallInsetM]) * 0.84f;
            if (hypotf(sx, sz) > rSafeWall) { continue; }
            float sy = [self topsoilYAtX:sx z:sz] + cosf(sf * (float)(M_PI * 0.5)) * md.rCushion * md.heightScale;
            float setaH = 0.0036f + 0.0018f * EBSoilRand(seed + 3u);
            float leanAng = EBSoilRand(seed + 4u) * (float)(2.0 * M_PI);
            float leanR = 0.0008f + 0.0006f * EBSoilRand(seed + 5u);

            std::vector<SCNVector3> stemPts = {
                SCNVector3Make(sx, sy - 0.0002f, sz),
                SCNVector3Make(sx + cosf(leanAng) * leanR * 0.35f, sy + setaH * 0.55f, sz + sinf(leanAng) * leanR * 0.35f),
                SCNVector3Make(sx + cosf(leanAng) * leanR, sy + setaH, sz + sinf(leanAng) * leanR),
            };
            EBAppendRootStrand(spVerts, spNorms, spCols, spIndices, stemPts, 0.00009f, 0.00006f, 0.42f, 0.34f, 0.16f);

            // Tiny nodding oval olive-amber sporangium capsule at tip
            SCNVector3 tip = stemPts.back();
            std::vector<CGPoint> capUVs;
            EBAppendOrganicVolcanicStone(spVerts, spNorms, capUVs, spCols, spIndices,
                                         SCNVector3Make(tip.x + cosf(leanAng) * 0.00022f, tip.y + 0.00010f, tip.z + sinf(leanAng) * 0.00022f),
                                         0.00020f, 0.00034f, 0.00020f,
                                         leanAng, 0.65f, 0.0f,
                                         0.48f, 0.44f, 0.17f, seed, 3, 5);
        }
    }
    if (!spVerts.empty()) {
        SCNGeometrySource *svSrc = [SCNGeometrySource geometrySourceWithVertices:spVerts.data() count:spVerts.size()];
        SCNGeometrySource *snSrc = [SCNGeometrySource geometrySourceWithNormals:spNorms.data() count:spNorms.size()];
        SCNGeometrySource *scSrc = [SCNGeometrySource geometrySourceWithData:[NSData dataWithBytes:spCols.data() length:spCols.size() * sizeof(SCNVector3)]
                                                                    semantic:SCNGeometrySourceSemanticColor
                                                                 vectorCount:spCols.size()
                                                             floatComponents:YES
                                                         componentsPerVector:3
                                                           bytesPerComponent:sizeof(float)
                                                                  dataOffset:0
                                                                  dataStride:sizeof(SCNVector3)];
        SCNGeometryElement *sElem = [SCNGeometryElement geometryElementWithData:[NSData dataWithBytes:spIndices.data()
                                                                                              length:spIndices.size() * sizeof(int32_t)]
                                                                  primitiveType:SCNGeometryPrimitiveTypeTriangles
                                                                 primitiveCount:spIndices.size() / 3
                                                                  bytesPerIndex:sizeof(int32_t)];
        SCNGeometry *spGeom = [SCNGeometry geometryWithSources:@[svSrc, snSrc, scSrc] elements:@[sElem]];
        SCNMaterial *spMat = [SCNMaterial material];
        spMat.lightingModelName = SCNLightingModelPhysicallyBased;
        spMat.diffuse.contents = [UIColor whiteColor];
        spMat.roughness.contents = @(0.62);
        spGeom.materials = @[spMat];
        SCNNode *spNode = [SCNNode nodeWithGeometry:spGeom];
        spNode.castsShadow = NO;
        spNode.renderingOrder = 2;
        [_mossCushionsRoot addChildNode:spNode];
    }

    _mossCushionsRoot.hidden = YES;
    [_rootNode addChildNode:_mossCushionsRoot];
}

- (void)updateWithVisualState:(EBVisualState *)state moldTexture:(UIImage *)moldTexture {
    NSNumber *moistureVal = @((float)state.soilMeanMoisture);
    NSNumber *anaerobicVal = @((float)state.soilMeanAnaerobic);
    if (_soilMaterial) {
        [_soilMaterial setValue:moistureVal forKey:@"eb_moisture"];
        [_soilMaterial setValue:anaerobicVal forKey:@"eb_anaerobic"];
    }
    if (_soilCoreMaterial) {
        [_soilCoreMaterial setValue:moistureVal forKey:@"eb_moisture"];
        [_soilCoreMaterial setValue:anaerobicVal forKey:@"eb_anaerobic"];
    }
    if (_soilGranulesMaterial) {
        [_soilGranulesMaterial setValue:moistureVal forKey:@"eb_moisture"];
        [_soilGranulesMaterial setValue:anaerobicVal forKey:@"eb_anaerobic"];
    }
    if (_waterNode && _drainH > 0.002f) {
        float m = (float)state.soilMeanMoisture;
        if (!isfinite(m)) { m = 0.4f; }
        if (m <= 0.28f) {
            _waterNode.hidden = YES;
        } else {
            _waterNode.hidden = NO;
            float waterFrac = (m <= 0.65f)
                ? (0.07f + 0.09f * ((m - 0.28f) / 0.37f))
                : (0.16f + 0.20f * fminf(1.0f, (m - 0.65f) / 0.35f));
            float yScale = fmaxf(0.15f, fminf(1.0f, waterFrac / 0.36f));
            _waterNode.scale = SCNVector3Make(1.0f, yScale, 1.0f);
        }
    }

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
        NSNumber *hVal = @((float)h);
        for (SCNMaterial *shMat in _mossShellMaterials) {
            [shMat setValue:hVal forKey:@"eb_mossHealth"];
        }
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
