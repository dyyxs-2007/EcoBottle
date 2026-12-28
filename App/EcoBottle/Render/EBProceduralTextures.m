#import "EBProceduralTextures.h"
#include <math.h>
#include <stdint.h>

static inline double EBClamp01(double v) {
    return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
}

static double smoothstep_local(double e0, double e1, double x);

static inline double EBHash2(int ix, int iy) {
    uint32_t h = (uint32_t)(ix * 374761393u + iy * 668265263u + 1442695041u);
    h = (h ^ (h >> 13)) * 1274126177u;
    h ^= (h >> 16);
    return (double)(h & 0xFFFFu) / 65535.0;
}

static double EBValueNoise(double x, double y) {
    int ix = (int)floor(x);
    int iy = (int)floor(y);
    double fx = x - ix;
    double fy = y - iy;
    double ux = fx * fx * (3.0 - 2.0 * fx);
    double uy = fy * fy * (3.0 - 2.0 * fy);
    double a = EBHash2(ix, iy);
    double b = EBHash2(ix + 1, iy);
    double c = EBHash2(ix, iy + 1);
    double d = EBHash2(ix + 1, iy + 1);
    return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy;
}

static double EBFBM(double x, double y, int octaves) {
    double sum = 0.0, amp = 0.5, norm = 0.0;
    for (int o = 0; o < octaves; ++o) {
        sum += amp * EBValueNoise(x, y);
        norm += amp;
        x *= 2.03;
        y *= 2.03;
        amp *= 0.5;
    }
    return sum / norm;
}

static double EBPeriodicNoise(double x, double y, int px, int py) {
    int ix = (int)floor(x);
    int iy = (int)floor(y);
    double fx = x - ix;
    double fy = y - iy;
    double ux = fx * fx * (3.0 - 2.0 * fx);
    double uy = fy * fy * (3.0 - 2.0 * fy);
    int x0 = ((ix % px) + px) % px;
    int x1 = (x0 + 1) % px;
    int y0 = ((iy % py) + py) % py;
    int y1 = (y0 + 1) % py;
    double a = EBHash2(x0, y0);
    double b = EBHash2(x1, y0);
    double c = EBHash2(x0, y1);
    double d = EBHash2(x1, y1);
    return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy;
}

static double EBPeriodicFBM(double u, double v, int baseFreqX, int baseFreqY, int octaves) {
    double sum = 0.0, amp = 0.5, norm = 0.0;
    int fx = baseFreqX, fy = baseFreqY;
    for (int o = 0; o < octaves; ++o) {
        sum += amp * EBPeriodicNoise(u * fx, v * fy, fx, fy);
        norm += amp;
        fx *= 2;
        fy *= 2;
        amp *= 0.5;
    }
    return sum / norm;
}

/// Evaluates botanical broadleaf surface relief & reticulate venation in UV space:
/// u in [0, 1] (left->right margin, 0.5 midrib), v in [0, 1] (0=petiole base, 1=leaf apex).
static void EBBroadleafEval(NSInteger speciesCode,
                            double u,
                            double v,
                            double *outHeight,
                            double *outPrimaryVein,
                            double *outFineVein,
                            double *outPillow) {
    double du = u - (0.5 + 0.006 * sin(v * M_PI * 1.35));
    double ad = fabs(du);
    double adNorm = fmin(1.0, ad * 2.0); // 0 at midrib, 1 at margin
    double sideSign = (du >= 0.0) ? 1.0 : -1.0;

    // Smooth C1-continuous central midrib tapering toward apex
    double midW = (speciesCode == 9 ? 0.017 : 0.013) * (1.0 - 0.68 * pow(v, 0.85));
    double midMask = exp(-(du * du) / fmax(1e-6, midW * midW * 1.25));
    midMask *= smoothstep_local(0.0, 0.04, v) * (1.0 - smoothstep_local(0.90, 0.99, v));

    // Lateral arching veins alternating gently left vs right & sweeping gracefully forward
    double veinFreq = (speciesCode == 0) ? 5.6 : (speciesCode == 1 ? 4.4 : 4.8);
    double phaseOff = (sideSign > 0.0) ? 0.24 : -0.18;
    double forwardCurve = 0.26 * pow(adNorm, 1.45) + 0.02 * sin(adNorm * M_PI);
    double vVeinCoord = (v - forwardCurve) * veinFreq + phaseOff;
    double cellPhase = vVeinCoord - floor(vVeinCoord);
    double distToLat = fabs(cellPhase - 0.5) / veinFreq;

    double latWidth = (speciesCode == 0 ? 0.0068 : 0.0058) * (1.0 - 0.55 * adNorm) * (1.0 - 0.35 * v);
    double latMask = exp(-(distToLat * distToLat) / fmax(1e-7, latWidth * latWidth * 1.1));
    double spanMask = smoothstep_local(0.03, 0.14, adNorm)
                    * (1.0 - smoothstep_local(0.76, 0.95, adNorm))
                    * smoothstep_local(0.05, 0.14, v)
                    * (1.0 - smoothstep_local(0.84, 0.96, v));
    latMask *= spanMask;

    // Smooth continuous secondary vein loops/forks near mid-blade (no high-freq dotted aliasing)
    double netMask = 0.0;
    if (speciesCode == 0 || speciesCode == 10) {
        double subCoord = (v - forwardCurve * 0.72) * (veinFreq * 2.0) + phaseOff * 0.5 + 0.15 * sin(adNorm * 5.0);
        double subDist = fabs((subCoord - floor(subCoord)) - 0.5) / (veinFreq * 2.0);
        double subBranch = exp(-(subDist * subDist) / (0.0036 * 0.0036));
        // Bridge arcs between lateral veins around mid-lamina
        double arcCoord = adNorm * 4.2 + 0.14 * sin(v * 14.0 + sideSign);
        double arcDist = fabs((arcCoord - floor(arcCoord)) - 0.5) / 4.2;
        double arcVein = exp(-(arcDist * arcDist) / (0.009 * 0.009));
        double netEnv = smoothstep_local(0.14, 0.30, adNorm)
                      * (1.0 - smoothstep_local(0.74, 0.94, adNorm))
                      * smoothstep_local(0.08, 0.18, v)
                      * (1.0 - smoothstep_local(0.84, 0.96, v));
        netMask = fmax(subBranch * 0.65, arcVein * 0.45) * netEnv;
    }

    // Smooth C1-continuous bullate inter-vein quilted pillow (zero V-notch crease at midrib!)
    double interVeinSin = sin(fmin(1.0, fabs(cellPhase - 0.5) * 2.0) * M_PI * 0.5);
    double latSpread = smoothstep_local(0.04, 0.36, adNorm) * (1.0 - smoothstep_local(0.68, 0.98, adNorm));
    double pillow = pow(fmax(0.0, interVeinSin * latSpread), 0.85);
    double microCell = EBFBM(u * 24.0 + speciesCode * 3.1, v * 28.0, 2) - 0.5;

    double relief = 0.0;
    if (speciesCode == 8) {
        relief = 0.25 * (1.0 - adNorm * adNorm) + 0.03 * microCell;
    } else if (speciesCode == 9) {
        relief = 0.32 * pillow - 0.14 * midMask - 0.08 * latMask + 0.04 * microCell;
    } else if (speciesCode == 10) {
        relief = 0.34 * pillow - 0.12 * midMask - 0.09 * latMask + 0.06 * microCell;
    } else if (speciesCode == 11) {
        relief = 0.18 * (1.0 - adNorm * adNorm) + 0.08 * sin(atan2(u - 0.5, v - 0.24) * 11.0) * 0.25 + 0.03 * microCell;
    } else if (speciesCode == 12 || speciesCode == 13) {
        double ribGroove = 0.08 * sin(adNorm * M_PI * 6.0);
        relief = 0.16 * (1.0 - adNorm * adNorm) + ribGroove + 0.03 * microCell;
    } else {
        double quiltScale = (speciesCode == 0 || speciesCode == 1) ? 0.38 : 0.26;
        relief = quiltScale * pillow - 0.15 * midMask - 0.11 * latMask + 0.04 * microCell;
    }

    if (outHeight) { *outHeight = relief; }
    if (outPrimaryVein) { *outPrimaryVein = fmax(midMask, latMask * 0.86); }
    if (outFineVein) { *outFineVein = netMask; }
    if (outPillow) { *outPillow = pillow; }
}

static UIImage *EBImageFromRGBA(uint8_t *rgba, int w, int h) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(rgba, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast);
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    UIImage *img = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    return img;
}

static UIImage *EBNormalImageFromHeight(const double *heights, int w, int h, double strength) {
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
    uint8_t *p = (uint8_t *)rgba.mutableBytes;
    for (int y = 0; y < h; ++y) {
        int ym = (y > 0) ? y - 1 : y;
        int yp = (y + 1 < h) ? y + 1 : y;
        for (int x = 0; x < w; ++x) {
            int xm = (x + w - 1) % w;
            int xp = (x + 1) % w;
            double dx = (heights[y * w + xp] - heights[y * w + xm]) * strength;
            double dy = (heights[yp * w + x] - heights[ym * w + x]) * strength;
            double nx = -dx, ny = -dy, nz = 1.0;
            double len = sqrt(nx * nx + ny * ny + nz * nz);
            nx /= len; ny /= len; nz /= len;
            int idx = (y * w + x) * 4;
            p[idx + 0] = (uint8_t)(EBClamp01(nx * 0.5 + 0.5) * 255.0);
            p[idx + 1] = (uint8_t)(EBClamp01(ny * 0.5 + 0.5) * 255.0);
            p[idx + 2] = (uint8_t)(EBClamp01(nz * 0.5 + 0.5) * 255.0);
            p[idx + 3] = 255;
        }
    }
    return EBImageFromRGBA(p, w, h);
}

@implementation EBProceduralTextures

+ (UIImage *)leafDiffuseTextureForSpeciesCode:(NSInteger)speciesCode {
    static NSMutableDictionary<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    @synchronized (cache) {
        UIImage *cached = cache[@(speciesCode)];
        if (cached) { return cached; }

        BOOL isCompoundLeaflet = (speciesCode == 2 || speciesCode == 3 || speciesCode == 4 || speciesCode == 6 || speciesCode == 7);
        const int size = 256;
        UIImage *img = nil;

        if (isCompoundLeaflet) {
            // Full-bleed opaque 256x256 single-leaflet texture mapped individually onto 3D compound leaflets
            NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
            uint8_t *p = (uint8_t *)rgba.mutableBytes;

            for (int y = 0; y < size; ++y) {
                double v = 1.0 - (double)y / (double)(size - 1); // 0 = base, 1 = apex
                for (int x = 0; x < size; ++x) {
                    double u = (double)x / (double)(size - 1); // 0 = left margin, 1 = right margin
                    double du = u - 0.5;
                    double ad = fabs(du);
                    double grain = EBFBM(u * 26.0 + speciesCode * 2.1, v * 30.0 + 4.3, 2) - 0.5;
                    double midVein = exp(-(du * du) / (0.018 * 0.018)) * (1.0 - smoothstep_local(0.86, 1.0, v));
                    double margin = smoothstep_local(0.36, 0.50, ad);
                    double r = 0.20, g = 0.50, b = 0.18;

                    if (speciesCode == 3) {
                        // Maidenhair Fern (铁线蕨) single scalloped fan pinna: fine dichotomous veins + emerald fade
                        double angle = atan2(v + 0.05, du * 0.9);
                        double fanVeins = 0.5 + 0.5 * cos(angle * 22.0);
                        double veinLine = smoothstep_local(0.75, 0.96, fanVeins) * smoothstep_local(0.08, 0.28, v) * (1.0 - smoothstep_local(0.84, 0.98, v));
                        double shade = 0.92 + 0.18 * v + 0.07 * grain;
                        r = (0.19 + 0.07 * v) * shade - 0.06 * veinLine + 0.05 * margin;
                        g = (0.48 + 0.14 * v) * shade - 0.08 * veinLine + 0.08 * margin;
                        b = (0.21 + 0.04 * v) * shade - 0.04 * veinLine + 0.02 * margin;
                    } else if (speciesCode == 4) {
                        // Parlor Palm (袖珍椰子) lance leaflet: deep glossy palm green + pale central midrib keel + parallel veins
                        double stripes = 0.5 + 0.5 * cos(du * 76.0);
                        double shade = 0.92 + 0.14 * v - 0.04 * stripes + 0.06 * grain;
                        r = (0.12 + 0.06 * v) * shade + 0.16 * midVein;
                        g = (0.41 + 0.12 * v) * shade + 0.22 * midVein;
                        b = (0.14 + 0.04 * v) * shade + 0.09 * midVein;
                    } else if (speciesCode == 2) {
                        // Spikemoss (卷柏) micro-frondlet: vibrant warm chartreuse-lime gradient + crisp center rib
                        double shade = 0.90 + 0.20 * v + 0.08 * grain;
                        r = (0.24 + 0.13 * v) * shade + 0.08 * midVein + 0.04 * margin;
                        g = (0.49 + 0.17 * v) * shade + 0.12 * midVein + 0.07 * margin;
                        b = (0.15 + 0.04 * v) * shade + 0.04 * midVein;
                    } else {
                        // Moss gametophyte leaflets (白发藓 6 / 大灰藓 7)
                        double tip = smoothstep_local(0.45, 0.96, v);
                        if (speciesCode == 6) {
                            r = (0.24 + 0.34 * tip) * (0.94 + 0.08 * grain);
                            g = (0.48 + 0.28 * tip) * (0.94 + 0.08 * grain);
                            b = (0.28 + 0.30 * tip) * (0.94 + 0.08 * grain);
                        } else {
                            r = (0.17 + 0.19 * tip) * (0.94 + 0.08 * grain);
                            g = (0.43 + 0.21 * tip) * (0.94 + 0.08 * grain);
                            b = (0.14 + 0.08 * tip) * (0.94 + 0.08 * grain);
                        }
                    }

                    int idx = (y * size + x) * 4;
                    p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                    p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                    p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                    p[idx + 3] = 255;
                }
            }
            img = EBImageFromRGBA(p, size, size);
        } else {
            // Full-bleed 512x512 opaque botanical blade texture for closed volumetric 3D broadleaf meshes:
            // Fittonia (0), Pilea (1), Creeping Fig (5), Echeveria (8), Sweet Basil (9)
            NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
            uint8_t *p = (uint8_t *)rgba.mutableBytes;

            for (int y = 0; y < size; ++y) {
                double v = 1.0 - (double)y / (double)(size - 1); // 0 = base, 1 = apex
                for (int x = 0; x < size; ++x) {
                    double u = (double)x / (double)(size - 1); // 0 = left margin, 1 = right margin
                    double relief = 0.0, primVein = 0.0, fineVein = 0.0, pillow = 0.0;
                    EBBroadleafEval(speciesCode, u, v, &relief, &primVein, &fineVein, &pillow);

                    double macroPatch = EBFBM(u * 4.5 + speciesCode * 2.3, v * 5.2 + 1.1, 3);
                    double cellGrain = EBFBM(u * 46.0 + 3.7, v * 54.0 + 7.9, 2);
                    double edgeDist = 1.0 - fmin(1.0, fabs(u - 0.5) * 2.0);
                    double rimGlow = (1.0 - smoothstep_local(0.0, 0.14, edgeDist));
                    double basePocket = 1.0 - smoothstep_local(0.0, 0.22, v);

                    double r = 0.16, g = 0.42, b = 0.18;
                    if (speciesCode == 0) {
                        // Fittonia (网纹草): velvety deep forest green with pale ivory-pink-tinted spiderweb veins
                        double rBase = 0.085 + 0.065 * v + 0.045 * macroPatch;
                        double gBase = 0.265 + 0.135 * v + 0.075 * macroPatch;
                        double bBase = 0.115 + 0.055 * v + 0.025 * macroPatch;
                        double shade = 0.86 + 0.26 * pillow - 0.16 * primVein - 0.14 * basePocket + 0.08 * (cellGrain - 0.5);
                        r = rBase * shade + 0.055 * rimGlow;
                        g = gBase * shade + 0.105 * rimGlow;
                        b = bBase * shade + 0.030 * rimGlow;
                        double vMix = EBClamp01(primVein * 0.92 + fineVein * 0.56);
                        r = r * (1.0 - vMix) + 0.90 * vMix;
                        g = g * (1.0 - vMix) + 0.86 * vMix;
                        b = b * (1.0 - vMix) + 0.78 * vMix;
                    } else if (speciesCode == 1) {
                        // Pilea cadierei (冷水花): dark jade lamina + shimmering metallic silver-emerald cushion patches
                        double rBase = 0.095 + 0.050 * v + 0.035 * macroPatch;
                        double gBase = 0.300 + 0.110 * v + 0.065 * macroPatch;
                        double bBase = 0.145 + 0.055 * v + 0.025 * macroPatch;
                        double shade = 0.88 + 0.22 * pillow - 0.12 * basePocket + 0.07 * (cellGrain - 0.5);
                        r = rBase * shade;
                        g = gBase * shade;
                        b = bBase * shade;
                        double silverMask = pow(EBClamp01(pillow), 1.45)
                                          * (1.0 - EBClamp01(primVein * 1.4))
                                          * smoothstep_local(0.08, 0.26, v)
                                          * (1.0 - smoothstep_local(0.76, 0.94, v));
                        double blotchTex = smoothstep_local(0.28, 0.78, silverMask * (0.72 + 0.52 * cellGrain));
                        r = r * (1.0 - blotchTex) + 0.79 * blotchTex;
                        g = g * (1.0 - blotchTex) + 0.88 * blotchTex;
                        b = b * (1.0 - blotchTex) + 0.84 * blotchTex;
                        r *= (1.0 - 0.20 * primVein);
                        g *= (1.0 - 0.16 * primVein);
                        b *= (1.0 - 0.18 * primVein);
                        g += 0.06 * rimGlow;
                    } else if (speciesCode == 5) {
                        // Creeping Fig (薜荔): compact leathery olive-emerald with delicate warm veins
                        double rBase = 0.135 + 0.085 * v + 0.040 * macroPatch;
                        double gBase = 0.325 + 0.145 * v + 0.065 * macroPatch;
                        double bBase = 0.130 + 0.045 * v + 0.020 * macroPatch;
                        double shade = 0.90 + 0.18 * pillow - 0.12 * basePocket + 0.07 * (cellGrain - 0.5);
                        r = rBase * shade + 0.05 * rimGlow;
                        g = gBase * shade + 0.09 * rimGlow;
                        b = bBase * shade + 0.02 * rimGlow;
                        double vMix = EBClamp01(primVein * 0.45 + fineVein * 0.26);
                        r = r * (1.0 - vMix) + 0.46 * vMix;
                        g = g * (1.0 - vMix) + 0.65 * vMix;
                        b = b * (1.0 - vMix) + 0.34 * vMix;
                    } else if (speciesCode == 8) {
                        // Echeveria succulent petal: glaucous sage-blue farina + rose-coral tip & margin blush
                        double bloom = 0.85 + 0.15 * EBFBM(u * 12.0, v * 12.0, 2);
                        r = (0.31 + 0.16 * v) * bloom;
                        g = (0.49 + 0.15 * v) * bloom;
                        b = (0.43 + 0.13 * v) * bloom;
                        double tipBlush = smoothstep_local(0.68, 0.98, v) + 0.42 * rimGlow * smoothstep_local(0.42, 0.85, v);
                        tipBlush = EBClamp01(tipBlush);
                        r = r * (1.0 - tipBlush) + 0.86 * tipBlush;
                        g = g * (1.0 - tipBlush) + 0.48 * tipBlush;
                        b = b * (1.0 - tipBlush) + 0.50 * tipBlush;
                    } else if (speciesCode == 10) {
                        // Macodes petola (宝石兰): dark velvety obsidian-emerald leaf with shimmering copper-gold lightning veins
                        double rBase = 0.042 + 0.025 * v + 0.018 * macroPatch;
                        double gBase = 0.105 + 0.045 * v + 0.032 * macroPatch;
                        double bBase = 0.055 + 0.022 * v + 0.015 * macroPatch;
                        double shade = 0.86 + 0.22 * pillow - 0.12 * basePocket + 0.10 * (cellGrain - 0.5);
                        r = rBase * shade + 0.03 * rimGlow;
                        g = gBase * shade + 0.05 * rimGlow;
                        b = bBase * shade + 0.02 * rimGlow;
                        double glint = 0.85 + 0.30 * EBFBM(u * 38.0 + 1.3, v * 42.0, 2);
                        double vMix = EBClamp01(primVein * 0.96 + fineVein * 0.78);
                        r = r * (1.0 - vMix) + EBClamp01(0.88 * glint) * vMix;
                        g = g * (1.0 - vMix) + EBClamp01(0.64 * glint) * vMix;
                        b = b * (1.0 - vMix) + EBClamp01(0.24 * glint) * vMix;
                    } else if (speciesCode == 11) {
                        // Peperomia argyreia (西瓜皮椒草): emerald ribs alternating with frosted silver-mint radiating bands
                        double dxHub = u - 0.5;
                        double dyHub = v - 0.25;
                        double rayAngle = atan2(dxHub, dyHub + 0.015);
                        double wave = 0.5 + 0.5 * cos(rayAngle * 11.0);
                        double silverStripe = smoothstep_local(0.28, 0.78, wave) * smoothstep_local(0.06, 0.24, hypot(dxHub, dyHub));
                        double shade = 0.90 + 0.14 * pillow + 0.06 * (cellGrain - 0.5);
                        r = (0.11 + 0.03 * v + 0.02 * macroPatch) * shade;
                        g = (0.33 + 0.08 * v + 0.04 * macroPatch) * shade;
                        b = (0.15 + 0.03 * v) * shade;
                        r = r * (1.0 - 0.82 * silverStripe) + 0.64 * (0.82 * silverStripe);
                        g = g * (1.0 - 0.82 * silverStripe) + 0.78 * (0.82 * silverStripe);
                        b = b * (1.0 - 0.82 * silverStripe) + 0.68 * (0.82 * silverStripe);
                        // Tiny warm rose-bronze peltate petiole hub dot
                        double hubMask = 1.0 - smoothstep_local(0.025, 0.085, hypot(dxHub, dyHub));
                        r = r * (1.0 - hubMask) + 0.52 * hubMask;
                        g = g * (1.0 - hubMask) + 0.28 * hubMask;
                        b = b * (1.0 - hubMask) + 0.24 * hubMask;
                    } else if (speciesCode == 12) {
                        // Neoregelia 'Fireball' (积水小凤梨): vibrant chartreuse-lime strap fading to coral-crimson leaf tip
                        double stripe = 0.5 + 0.5 * cos((u - 0.5) * 44.0);
                        double baseMix = 0.88 + 0.14 * (cellGrain - 0.5) - 0.06 * stripe;
                        r = (0.34 + 0.24 * v + 0.04 * macroPatch) * baseMix;
                        g = (0.62 - 0.10 * v + 0.05 * macroPatch) * baseMix;
                        b = (0.14 + 0.04 * v) * baseMix;
                        double redFlush = smoothstep_local(0.52, 0.94, v + 0.08 * macroPatch)
                                        + 0.34 * rimGlow * smoothstep_local(0.32, 0.78, v);
                        redFlush = EBClamp01(redFlush);
                        r = r * (1.0 - redFlush) + 0.76 * redFlush;
                        g = g * (1.0 - redFlush) + 0.19 * redFlush;
                        b = b * (1.0 - redFlush) + 0.22 * redFlush;
                    } else if (speciesCode == 13) {
                        // Dwarf Sweet Flag (迷你菖蒲): luminous golden-emerald striped wetland sword blades
                        double varStripe = 0.5 + 0.5 * cos((u - 0.5) * 20.0 + 0.4 * macroPatch);
                        double fineRib = 0.5 + 0.5 * cos((u - 0.5) * 68.0);
                        double shade = 0.92 + 0.12 * v + 0.05 * (cellGrain - 0.5) - 0.04 * fineRib;
                        double rLeaf = (0.18 + 0.10 * v) * shade;
                        double gLeaf = (0.50 + 0.16 * v) * shade;
                        double bLeaf = (0.16 + 0.04 * v) * shade;
                        double goldMix = smoothstep_local(0.35, 0.75, varStripe) * (0.45 + 0.35 * rimGlow);
                        r = rLeaf * (1.0 - goldMix) + 0.56 * goldMix;
                        g = gLeaf * (1.0 - goldMix) + 0.76 * goldMix;
                        b = bLeaf * (1.0 - goldMix) + 0.24 * goldMix;
                    } else {
                        // Sweet Basil (9) or fallback: glossy vibrant warm spring-chlorophyll blade
                        double rBase = 0.160 + 0.115 * v + 0.045 * macroPatch;
                        double gBase = 0.440 + 0.195 * v + 0.075 * macroPatch;
                        double bBase = 0.135 + 0.050 * v + 0.020 * macroPatch;
                        double shade = 0.90 + 0.18 * pillow - 0.10 * basePocket + 0.06 * (cellGrain - 0.5);
                        r = rBase * shade + 0.06 * rimGlow;
                        g = gBase * shade + 0.10 * rimGlow;
                        b = bBase * shade + 0.02 * rimGlow;
                        double vMix = EBClamp01(primVein * 0.42);
                        r = r * (1.0 - vMix) + 0.56 * vMix;
                        g = g * (1.0 - vMix) + 0.78 * vMix;
                        b = b * (1.0 - vMix) + 0.36 * vMix;
                    }

                    int idx = (y * size + x) * 4;
                    p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                    p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                    p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                    p[idx + 3] = 255;
                }
            }
            img = EBImageFromRGBA(p, size, size);
        }

        if (img) { cache[@(speciesCode)] = img; }
        return img;
    }
}

+ (UIImage *)leafNormalTextureForSpeciesCode:(NSInteger)speciesCode {
    static NSMutableDictionary<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    @synchronized (cache) {
        UIImage *cached = cache[@(speciesCode)];
        if (cached) { return cached; }

        const int size = 256;
        NSMutableData *heightsData = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
        double *h = (double *)heightsData.mutableBytes;

        BOOL isFrond = (speciesCode == 2 || speciesCode == 3 || speciesCode == 4 || speciesCode == 6 || speciesCode == 7);
        for (int y = 0; y < size; ++y) {
            double v = 1.0 - (double)y / (double)(size - 1);
            for (int x = 0; x < size; ++x) {
                double u = (double)x / (double)(size - 1);
                double val = 0.0;
                if (isFrond) {
                    double midGroove = -0.26 * exp(-pow((u - 0.5) * 24.0, 2.0));
                    double ribs = (speciesCode == 3)
                        ? cos(atan2(v + 0.05, (u - 0.5) * 0.9) * 20.0) * 0.12
                        : cos((u - 0.5) * 68.0) * 0.08 * (1.0 - fabs(u - 0.5));
                    val = ribs + midGroove + 0.04 * EBFBM(u * 22.0, v * 22.0, 2);
                } else {
                    EBBroadleafEval(speciesCode, u, v, &val, NULL, NULL, NULL);
                }
                h[y * size + x] = val;
            }
        }

        double strength = (speciesCode == 0 || speciesCode == 1) ? 2.1 : (speciesCode == 8 ? 1.0 : (isFrond ? 2.0 : 1.7));
        UIImage *img = EBNormalImageFromHeight(h, size, size, strength);
        if (img) { cache[@(speciesCode)] = img; }
        return img;
    }
}

+ (UIImage *)leafNormalTexture {
    return [self leafNormalTextureForSpeciesCode:0];
}

+ (void)generateSoilMapsWithDrainage:(BOOL)hasDrainage
                             charcoal:(BOOL)hasCharcoal
                           outDiffuse:(UIImage *__strong *)outDiff
                            outNormal:(UIImage *__strong *)outNorm {
    const int w = 512, h = 512;
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
    NSMutableData *heightBuf = [NSMutableData dataWithLength:(NSUInteger)(w * h * sizeof(double))];
    uint8_t *p = (uint8_t *)rgba.mutableBytes;
    double *hts = (double *)heightBuf.mutableBytes;

    // LECA terracotta clay ball cellular grid (Voronoi-style packed rounded pellets)
    const double cellSize = 24.0;
    for (int y = 0; y < h; ++y) {
        double v = (double)y / (double)(h - 1);
        for (int x = 0; x < w; ++x) {
            double u = (double)x / (double)(w - 1);
            double nCoarse = EBFBM(u * 18.0, v * 18.0, 3);
            double nFine = EBFBM(u * 68.0 + 7.3, v * 68.0 + 2.1, 2);
            double hVal = nCoarse * 0.5 + nFine * 0.5;
            double r = 0.22, g = 0.16, b = 0.12;

            if (hasDrainage && v > 0.72) {
                // Packed rounded LECA clay spheres with dark gaps
                double gx = (double)x / cellSize;
                double gy = (double)y / cellSize;
                int ix = (int)floor(gx), iy = (int)floor(gy);
                double bestD = 9.0, seedTone = 0.5;
                for (int dy = -1; dy <= 1; ++dy) {
                    for (int dx = -1; dx <= 1; ++dx) {
                        int cx = ix + dx, cy = iy + dy;
                        int wrapX = ((cx % (int)(w / cellSize)) + (int)(w / cellSize)) % (int)(w / cellSize);
                        double px = cx + 0.22 + 0.56 * EBHash2(wrapX, cy * 7 + 3);
                        double py = cy + 0.22 + 0.56 * EBHash2(wrapX * 5 + 11, cy);
                        double dist = hypot(gx - px, gy - py);
                        if (dist < bestD) {
                            bestD = dist;
                            seedTone = EBHash2(wrapX * 13, cy * 19);
                        }
                    }
                }
                double sphere = EBClamp01(1.0 - (bestD / 0.52));
                double dome = sqrt(fmax(0.0, sphere));
                double tone = 0.78 + 0.34 * seedTone;
                // Terracotta clay pellet shaded by dome + granular pore micro-texture
                double clay = dome * (0.88 + 0.14 * nFine);
                r = (0.10 + 0.44 * clay) * tone;
                g = (0.07 + 0.24 * clay) * tone;
                b = (0.05 + 0.15 * clay) * tone;
                hVal = 0.25 + 0.75 * dome;
            } else if (hasCharcoal && v > 0.62 && v <= 0.72) {
                // Fractured black activated carbon granules
                double shard = (nFine > 0.52) ? 0.16 : 0.06;
                double glint = (nFine > 0.80) ? 0.08 : 0.0;
                r = shard + glint;
                g = shard + glint + 0.005;
                b = shard + glint + 0.01;
                hVal = nFine * 0.9;
            } else {
                // Rich forest humus & peat substrate + subtle pale perlite/sand grains
                double seamFade = (v > 0.59 && v <= 0.62) ? ((v - 0.59) / 0.03) * 0.15 : 0.0;
                double grain = EBHash2(x * 3 + y, y * 5 - x);
                r = 0.17 + 0.12 * nCoarse + 0.06 * nFine - seamFade * 0.25;
                g = 0.12 + 0.09 * nCoarse + 0.04 * nFine - seamFade * 0.20;
                b = 0.09 + 0.06 * nCoarse + 0.03 * nFine - seamFade * 0.15;
                if (grain > 0.986) {
                    // Occasional tiny cream/quartz sand or perlite fleck
                    r = 0.72; g = 0.67; b = 0.59;
                    hVal = 0.92;
                }
            }

            hts[y * w + x] = hVal;
            int idx = (y * w + x) * 4;
            p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
            p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
            p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
            p[idx + 3] = 255;
        }
    }
    *outDiff = EBImageFromRGBA(p, w, h);
    *outNorm = EBNormalImageFromHeight(hts, w, h, 3.2);
}

+ (NSArray<UIImage *> *)cachedSoilStrataMapsWithHasDrainage:(BOOL)hasDrainage hasCharcoal:(BOOL)hasCharcoal {
    static NSMutableDictionary<NSNumber *, NSArray<UIImage *> *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    NSNumber *key = @((hasDrainage ? 2 : 0) + (hasCharcoal ? 1 : 0));
    @synchronized (cache) {
        NSArray<UIImage *> *pair = cache[key];
        if (!pair) {
            UIImage *d = nil, *n = nil;
            [self generateSoilMapsWithDrainage:hasDrainage charcoal:hasCharcoal outDiffuse:&d outNormal:&n];
            pair = @[d ?: [UIImage new], n ?: [UIImage new]];
            cache[key] = pair;
        }
        return pair;
    }
}

+ (UIImage *)soilStrataTextureWithHasDrainage:(BOOL)hasDrainage hasCharcoal:(BOOL)hasCharcoal {
    return [self cachedSoilStrataMapsWithHasDrainage:hasDrainage hasCharcoal:hasCharcoal][0];
}

+ (UIImage *)soilStrataNormalTextureWithHasDrainage:(BOOL)hasDrainage hasCharcoal:(BOOL)hasCharcoal {
    return [self cachedSoilStrataMapsWithHasDrainage:hasDrainage hasCharcoal:hasCharcoal][1];
}

static void EBVoronoiCell2D(double x, double y, int wrapCells, double *outD1, double *outD2, double *outTone) {
    int ix = (int)floor(x), iy = (int)floor(y);
    double d1 = 9.0, d2 = 9.0, tone = 0.5;
    for (int dy = -1; dy <= 1; ++dy) {
        for (int dx = -1; dx <= 1; ++dx) {
            int cx = ix + dx, cy = iy + dy;
            int wx = (wrapCells > 0) ? (((cx % wrapCells) + wrapCells) % wrapCells) : cx;
            double px = cx + 0.18 + 0.64 * EBHash2(wx * 3 + 1, cy * 7 + 3);
            double py = cy + 0.18 + 0.64 * EBHash2(wx * 5 + 11, cy * 2 + 5);
            double dist = hypot(x - px, y - py);
            if (dist < d1) {
                d2 = d1;
                d1 = dist;
                tone = EBHash2(wx * 13 + 7, cy * 19 + 3);
            } else if (dist < d2) {
                d2 = dist;
            }
        }
    }
    *outD1 = d1;
    if (outD2) { *outD2 = d2; }
    if (outTone) { *outTone = tone; }
}

+ (void)generateDrainageMapsOutDiffuse:(UIImage *__strong *)outDiff outNormal:(UIImage *__strong *)outNorm {
    const int size = 512;
    const int cells = 28;
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
    NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
    uint8_t *p = (uint8_t *)rgba.mutableBytes;
    double *hts = (double *)hBuf.mutableBytes;

    for (int y = 0; y < size; ++y) {
        double v = (double)y / (double)(size - 1);
        for (int x = 0; x < size; ++x) {
            double u = (double)x / (double)(size - 1);
            double d1 = 0, d2 = 0, tone = 0;
            EBVoronoiCell2D(u * cells, v * cells, cells, &d1, &d2, &tone);
            double dSmall = 0, toneSmall = 0;
            EBVoronoiCell2D(u * 44.0 + 3.7, v * 44.0 + 1.9, 44, &dSmall, NULL, &toneSmall);
            double pore = EBFBM(u * 75.0, v * 75.0, 2);

            double edgeDist = d2 - d1;
            double radiusFit = EBClamp01(1.0 - d1 / 0.50);
            double gapMask = EBClamp01(edgeDist * 5.6);
            double dome = sqrt(fmax(0.0, radiusFit)) * (0.28 + 0.72 * gapMask);

            // Fine-to-medium natural cream/oatmeal-beige/sandy-tan/taupe river gravel (aligned to photo)
            double grain = 0.84 + 0.24 * pore;
            double shading = 0.68 + 0.32 * dome;
            double r, g, b;
            if (tone < 0.34) {
                // Pale cream / milky quartz pebble
                double s = 0.64 + 0.14 * toneSmall;
                r = s * 1.02 * grain * shading;
                g = s * 0.98 * grain * shading;
                b = s * 0.90 * grain * shading;
            } else if (tone < 0.64) {
                // Light oatmeal-beige / warm sandy tan gravel
                double s = 0.54 + 0.14 * toneSmall;
                r = s * 1.08 * grain * shading;
                g = s * 0.97 * grain * shading;
                b = s * 0.80 * grain * shading;
            } else if (tone < 0.88) {
                // Soft dove-taupe / weathered light gray stone
                double s = 0.46 + 0.14 * toneSmall;
                r = s * 0.99 * grain * shading;
                g = s * 0.98 * grain * shading;
                b = s * 0.96 * grain * shading;
            } else {
                // Subtle warm tan-amber sandstone fleck
                double s = 0.48 + 0.14 * toneSmall;
                r = s * 1.12 * grain * shading;
                g = s * 0.90 * grain * shading;
                b = s * 0.68 * grain * shading;
            }
            if (edgeDist < 0.065) {
                double darkVoid = edgeDist / 0.065;
                r *= 0.62 + 0.38 * darkVoid;
                g *= 0.62 + 0.38 * darkVoid;
                b *= 0.62 + 0.38 * darkVoid;
            }
            hts[y * size + x] = dome * 0.85 + pore * 0.15;
            int idx = (y * size + x) * 4;
            p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
            p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
            p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
            p[idx + 3] = 255;
        }
    }
    *outDiff = EBImageFromRGBA(p, size, size);
    *outNorm = EBNormalImageFromHeight(hts, size, size, 3.2);
}

+ (void)generateCharcoalMapsOutDiffuse:(UIImage *__strong *)outDiff outNormal:(UIImage *__strong *)outNorm {
    const int size = 256;
    const int cells = 28;
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
    NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
    uint8_t *p = (uint8_t *)rgba.mutableBytes;
    double *hts = (double *)hBuf.mutableBytes;

    for (int y = 0; y < size; ++y) {
        double v = (double)y / (double)(size - 1);
        for (int x = 0; x < size; ++x) {
            double u = (double)x / (double)(size - 1);
            double d1 = 0, d2 = 0, tone = 0;
            EBVoronoiCell2D(u * cells, v * cells, cells, &d1, &d2, &tone);
            double micro = EBFBM(u * 55.0 + 4.1, v * 55.0 + 8.3, 2);
            double edge = EBClamp01((d2 - d1) * 7.5);
            double facet = (0.45 + 0.55 * tone) * edge * (0.70 + 0.30 * micro);
            // Crisp black-anthracite activated carbon shards with slight mineral glint
            double base = 0.04 + 0.14 * facet + ((tone > 0.86 && edge > 0.55) ? 0.07 : 0.0);
            hts[y * size + x] = facet;
            int idx = (y * size + x) * 4;
            p[idx + 0] = (uint8_t)(EBClamp01(base) * 255.0);
            p[idx + 1] = (uint8_t)(EBClamp01(base * 1.03) * 255.0);
            p[idx + 2] = (uint8_t)(EBClamp01(base * 1.08) * 255.0);
            p[idx + 3] = 255;
        }
    }
    *outDiff = EBImageFromRGBA(p, size, size);
    *outNorm = EBNormalImageFromHeight(hts, size, size, 3.6);
}

+ (void)generateHumusMapsOutDiffuse:(UIImage *__strong *)outDiff
                         outNormal:(UIImage *__strong *)outNorm
                      outRoughness:(UIImage *__strong *)outRough {
    const int size = 384;
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
    NSMutableData *roughRgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
    NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
    uint8_t *p = (uint8_t *)rgba.mutableBytes;
    uint8_t *rp = (uint8_t *)roughRgba.mutableBytes;
    double *hts = (double *)hBuf.mutableBytes;

    for (int y = 0; y < size; ++y) {
        double v = (double)y / (double)(size - 1);
        for (int x = 0; x < size; ++x) {
            double u = (double)x / (double)(size - 1);

            // Multi-scale seamless organic humus matrix (matching real moist peat/forest soil photo)
            double nMacro = EBPeriodicFBM(u, v, 6, 6, 3);
            double nWarmPeat = EBPeriodicFBM(u + 0.37, v + 0.61, 5, 5, 3);
            double nClump = EBPeriodicFBM(u + 0.13, v + 0.29, 20, 20, 3);
            double nPowdery = EBPeriodicFBM(u + 0.53, v + 0.17, 64, 64, 2);
            double nUltra = EBPeriodicNoise(u * 160.0, v * 160.0, 160, 160);
            double fiber = EBPeriodicFBM(u + 0.21, v + 0.43, 88, 26, 2);

            // Organic flakes, crisp fine crumbly dirt clumps, and dark micro-crevices (aligned to user photo)
            double organicBody = nClump * 0.42 + nPowdery * 0.38 + fiber * 0.20;
            double microEdge = EBClamp01((organicBody - 0.36) / 0.36);
            double crevice = EBClamp01((0.46 - nClump) / 0.16) * EBClamp01((0.52 - nPowdery) / 0.20);
            double poreDark = crevice * 0.88 + EBClamp01((0.32 - nPowdery) / 0.16) * 0.42;

            // Rich deep dark charcoal-brown / espresso-umber soil with crisp dry-edged micro-crumbs
            double tone = 0.68 + 0.68 * nMacro;
            double r = (0.040 + 0.135 * microEdge + 0.032 * nUltra) * tone;
            double g = (0.031 + 0.100 * microEdge + 0.024 * nUltra) * tone;
            double b = (0.023 + 0.070 * microEdge + 0.017 * nUltra) * tone;

            // Natural warm reddish-brown moist peat/sphagnum clouding patches (~14% organic pockets)
            double warmMask = EBClamp01((nWarmPeat - 0.56) / 0.18);
            if (warmMask > 0.01) {
                double wk = warmMask * 0.78;
                r = r * (1.0 - wk) + (0.215 + 0.065 * microEdge) * wk;
                g = g * (1.0 - wk) + (0.125 + 0.040 * microEdge) * wk;
                b = b * (1.0 - wk) + (0.075 + 0.025 * microEdge) * wk;
            }

            // Very sparse crisp pinprick pale mineral/perlite micro-specks (~0.35%)
            double speckD = 0, speckTone = 0;
            EBVoronoiCell2D(u * 56.0 + 7.1, v * 56.0 + 13.7, 56, &speckD, NULL, &speckTone);
            BOOL isSpeck = (speckTone > 0.962 && speckD < 0.24);

            double hVal = 0.16 + 0.64 * microEdge + 0.20 * nUltra;
            double roughVal = 0.62 + 0.30 * (1.0 - nMacro);

            if (poreDark > 0.01 && !isSpeck) {
                double dk = EBClamp01(poreDark);
                r = r * (1.0 - dk * 0.84) + 0.010 * dk;
                g = g * (1.0 - dk * 0.84) + 0.008 * dk;
                b = b * (1.0 - dk * 0.84) + 0.006 * dk;
                hVal *= (1.0 - dk * 0.85);
                roughVal = roughVal * (1.0 - dk * 0.5) + 0.96 * (dk * 0.5);
            }

            if (isSpeck) {
                double pop = EBClamp01(1.0 - speckD / 0.24);
                r = r * (1.0 - pop) + 0.76 * pop;
                g = g * (1.0 - pop) + 0.73 * pop;
                b = b * (1.0 - pop) + 0.66 * pop;
                hVal = fmax(hVal, 0.88);
            }

            hts[y * size + x] = hVal;
            int idx = (y * size + x) * 4;
            p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
            p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
            p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
            p[idx + 3] = 255;

            uint8_t rByte = (uint8_t)(EBClamp01(roughVal) * 255.0);
            rp[idx + 0] = rByte;
            rp[idx + 1] = rByte;
            rp[idx + 2] = rByte;
            rp[idx + 3] = 255;
        }
    }
    *outDiff = EBImageFromRGBA(p, size, size);
    *outNorm = EBNormalImageFromHeight(hts, size, size, 6.6);
    *outRough = EBImageFromRGBA(rp, size, size);
}

+ (NSArray<UIImage *> *)cachedHumusMaps {
    static NSArray<UIImage *> *triple;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil, *r = nil;
        [self generateHumusMapsOutDiffuse:&d outNormal:&n outRoughness:&r];
        if (d && n && r) { triple = @[d, n, r]; }
    });
    return triple;
}

+ (NSArray<UIImage *> *)cachedDrainageMaps {
    static NSArray<UIImage *> *pair;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil;
        [self generateDrainageMapsOutDiffuse:&d outNormal:&n];
        pair = @[d ?: [UIImage new], n ?: [UIImage new]];
    });
    return pair;
}

+ (UIImage *)drainagePebbleDiffuseTexture {
    return [self cachedDrainageMaps][0];
}
+ (UIImage *)drainagePebbleNormalTexture {
    return [self cachedDrainageMaps][1];
}

+ (NSArray<UIImage *> *)cachedCharcoalMaps {
    static NSArray<UIImage *> *pair;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil;
        [self generateCharcoalMapsOutDiffuse:&d outNormal:&n];
        pair = @[d ?: [UIImage new], n ?: [UIImage new]];
    });
    return pair;
}

+ (UIImage *)charcoalLayerDiffuseTexture {
    return [self cachedCharcoalMaps][0];
}
+ (UIImage *)charcoalLayerNormalTexture {
    return [self cachedCharcoalMaps][1];
}
+ (UIImage *)humusSoilDiffuseTexture {
    return [self cachedHumusMaps][0];
}
+ (UIImage *)humusSoilNormalTexture {
    return [self cachedHumusMaps][1];
}
+ (UIImage *)humusSoilRoughnessTexture {
    return [self cachedHumusMaps][2];
}

+ (UIImage *)meshBarrierTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double v = (double)y / (double)size;
            for (int x = 0; x < size; ++x) {
                double u = (double)x / (double)size;
                // Fine-woven natural horticultural separator fabric / mesh
                double uDiag = (u + v) * 14.0;
                double vDiag = (u - v) * 14.0;
                double du = fabs(uDiag - floor(uDiag) - 0.5);
                double dv = fabs(vDiag - floor(vDiag) - 0.5);
                double strandA = 1.0 - smoothstep_local(0.07, 0.14, du);
                double strandB = 1.0 - smoothstep_local(0.07, 0.14, dv);
                double weave = fmax(strandA, strandB);
                double crossShade = 0.88 + 0.10 * sin(uDiag * 3.14159) * sin(vDiag * 3.14159);
                double alphaF = 0.16 + 0.58 * weave;
                double luma = 0.72 * crossShade * alphaF; // premultiplied alpha
                int idx = (y * size + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(luma) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(luma * 0.98) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(luma * 0.94) * 255.0);
                p[idx + 3] = (uint8_t)(EBClamp01(alphaF) * 255.0);
            }
        }
        cached = EBImageFromRGBA(p, size, size);
    });
    return cached;
}

+ (void)generateWoodMapsOutDiffuse:(UIImage *__strong *)outDiff
                         outNormal:(UIImage *__strong *)outNorm
                      outRoughness:(UIImage *__strong *)outRough {
    const int size = 384;
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
    NSMutableData *roughRgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
    NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
    uint8_t *p = (uint8_t *)rgba.mutableBytes;
    uint8_t *rp = (uint8_t *)roughRgba.mutableBytes;
    double *hts = (double *)hBuf.mutableBytes;

    // Fine-grained natural oiled ash & warm walnut timber (continuous grain, hairline joinery, zero thick dark stripes)
    const int plankCount = 4;
    for (int y = 0; y < size; ++y) {
        double v = (double)y / size;
        double pCoord = v * plankCount;
        int plankIdx = (int)floor(pCoord) % plankCount;
        double pFrac = pCoord - floor(pCoord);
        double seamDist = fmin(pFrac, 1.0 - pFrac);
        double hairlineSeam = (1.0 - smoothstep_local(0.0, 0.0045, seamDist)) * 0.10;

        double plankSeed = EBHash2(plankIdx + 17, 43);
        double plankTone = 0.985 + 0.03 * plankSeed;
        double plankShiftU = plankSeed * 0.53;
        double plankShiftV = EBHash2(plankIdx + 5, 89) * 0.41;

        for (int x = 0; x < size; ++x) {
            double u = (double)x / size;
            double uu = u + plankShiftU;
            double vv = v + plankShiftV;

            double warp = (EBPeriodicFBM(uu, vv, 2, 2, 2) - 0.5) * 0.14;
            double fineFiber = EBPeriodicFBM(uu, vv + warp * 0.16, 2, 28, 3);
            double microVessel = EBPeriodicFBM(uu + 0.27, vv + 0.61, 10, 88, 2);
            double rayGlow = EBPeriodicFBM(uu + 0.71, vv + 0.13, 4, 8, 2);
            double softRing = 0.5 + 0.5 * sin((vv * 2.5 + warp * 1.2) * M_PI * 2.0);

            double fiberMix = 0.58 * fineFiber + 0.22 * microVessel + 0.20 * softRing;
            double vesselDark = smoothstep_local(0.68, 0.92, microVessel) * 0.042;
            double hVal = (fiberMix * 0.50 - vesselDark * 0.28) * (1.0 - hairlineSeam * 1.1);

            // Warm smoked Kyoto walnut / aged hinoki-walnut timber (Concept C unified timber family:
            // rich natural heartwood grain variation, fine pores, hairline plank joinery, hand-oiled satin-matte)
            double heartStreak = 0.5 + 0.5 * sin((vv * 5.2 + warp * 3.4 + fineFiber * 2.0) * M_PI * 2.0);
            double plankVar = 0.90 + 0.18 * plankSeed;
            double shade = (0.78 + 0.20 * fiberMix + 0.10 * heartStreak + 0.06 * rayGlow - vesselDark * 1.45) * plankVar;
            shade *= (1.0 - hairlineSeam * 1.15);

            double r = 0.435 * shade;
            double g = 0.302 * shade;
            double b = 0.195 * shade;

            double rough = 0.56 + 0.18 * (1.0 - fineFiber) + 0.10 * vesselDark + hairlineSeam * 0.32;

            hts[y * size + x] = hVal;
            int idx = (y * size + x) * 4;
            p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
            p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
            p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
            p[idx + 3] = 255;

            uint8_t rb = (uint8_t)(EBClamp01(rough) * 255.0);
            rp[idx + 0] = rb;
            rp[idx + 1] = rb;
            rp[idx + 2] = rb;
            rp[idx + 3] = 255;
        }
    }
    *outDiff = EBImageFromRGBA(p, size, size);
    *outNorm = EBNormalImageFromHeight(hts, size, size, 0.85);
    *outRough = EBImageFromRGBA(rp, size, size);
}

+ (NSArray<UIImage *> *)cachedWoodMaps {
    static NSArray<UIImage *> *triple;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil, *r = nil;
        [self generateWoodMapsOutDiffuse:&d outNormal:&n outRoughness:&r];
        triple = @[d ?: [UIImage new], n ?: [UIImage new], r ?: [UIImage new]];
    });
    return triple;
}

+ (UIImage *)woodDeskTexture {
    return [self cachedWoodMaps][0];
}

+ (UIImage *)woodDeskNormalTexture {
    return [self cachedWoodMaps][1];
}

+ (UIImage *)woodDeskRoughnessTexture {
    return [self cachedWoodMaps][2];
}

+ (UIImage *)studioRoomBackdropTextureForLightPos:(NSInteger)lightPos {
    static NSMutableDictionary<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    @synchronized (cache) {
        UIImage *cached = cache[@(lightPos)];
        if (cached) { return cached; }

        const int w = 512, h = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;

        // Zone mood parameters (0=WindowDirect, 1=WindowIndirect, 2=GrowLamp, 3=Shaded)
        BOOL isDirect = (lightPos == 0);
        BOOL isLamp = (lightPos == 2);
        BOOL isShaded = (lightPos == 3);

        double baseR = isLamp ? 0.72 : (isShaded ? 0.78 : (isDirect ? 0.87 : 0.84));
        double baseG = isLamp ? 0.69 : (isShaded ? 0.79 : (isDirect ? 0.84 : 0.82));
        double baseB = isLamp ? 0.65 : (isShaded ? 0.80 : (isDirect ? 0.78 : 0.77));

        // Pre-seed soft f/2.8 out-of-focus sunlit window & botanical bokeh in the camera-visible elevation band
        // Note: camera at y~0.24 looking slightly down hits the R=2.2m dome in v in [0.60, 0.84]
        typedef struct { double u, v, ru, rv, strength, warm; } EBBokehSpec;
        const EBBokehSpec bokehs[] = {
            {0.62, 0.69, 0.075, 0.075, 0.90, 1.0}, // Primary out-of-focus sunlit window glow (left-rear)
            {0.69, 0.71, 0.055, 0.068, 0.72, 0.9}, // Window right sash glow
            {0.57, 0.65, 0.020, 0.024, 0.48, 0.7}, // Upper foliage specular bokeh 1
            {0.65, 0.64, 0.016, 0.020, 0.42, 0.8}, // Upper foliage specular bokeh 2
            {0.73, 0.74, 0.024, 0.026, 0.35, 0.6}, // Lower plant bokeh 3
            {0.22, 0.72, 0.065, 0.065, 0.28, 0.4}, // Rear room ambient window fill (visible on 180-deg orbit)
            {0.92, 0.70, 0.045, 0.055, 0.22, 0.5}, // Side plaster soft bounce
        };

        for (int y = 0; y < h; ++y) {
            double v = (double)y / (double)(h - 1); // 0 = top ceiling (+2.6m), 1 = below floor (-0.6m)
            // Keep upper zone calmly muted so navigation bar & top pill stay effortlessly legible
            double topCalm = 0.86 + 0.14 * smoothstep_local(0.0, 0.58, v);
            double lowerRoomFade = 1.0 - 0.36 * smoothstep_local(0.77, 0.96, v);
            // Soft architectural horizon shadow band where tabletop meets distant studio wall (v ~ 0.80)
            double horizonBand = exp(-pow((v - 0.81) * 26.0, 2.0)) * 0.09;

            for (int x = 0; x < w; ++x) {
                double u = (double)x / (double)(w - 1); // 360 deg wrap (0.71..0.75 = directly behind bottle)
                double plaster = (EBPeriodicFBM(u, v, 8, 5, 3) - 0.5) * 0.045;
                double softWall = (EBPeriodicFBM(u + 0.31, v + 0.17, 3, 2, 2) - 0.5) * 0.065;

                // Subtle soft out-of-focus sunlit room tonal gradient
                double azimWave = 0.5 + 0.5 * cos((u - 0.64) * 2.0 * M_PI);
                double wallShade = 0.84 + 0.16 * azimWave + plaster + softWall - horizonBand;

                double r = baseR * wallShade * topCalm * lowerRoomFade;
                double g = baseG * wallShade * topCalm * lowerRoomFade;
                double b = baseB * wallShade * topCalm * lowerRoomFade;

                double winGain = isLamp ? 0.14 : (isShaded ? 0.18 : (isDirect ? 0.24 : 0.19));
                for (size_t k = 0; k < sizeof(bokehs) / sizeof(bokehs[0]); ++k) {
                    double du = fabs(u - bokehs[k].u);
                    if (du > 0.5) { du = 1.0 - du; }
                    double dv = v - bokehs[k].v;
                    double d = hypot(du / bokehs[k].ru, dv / bokehs[k].rv);
                    if (d < 1.45) {
                        double disc = exp(-d * d * 1.35) * bokehs[k].strength * winGain;
                        r += disc * (0.98 + 0.08 * bokehs[k].warm);
                        g += disc * (0.93 + 0.02 * bokehs[k].warm);
                        b += disc * (0.83 - 0.08 * bokehs[k].warm);
                    }
                }

                // Warm lamp backdrop halo behind upper-right when on GrowLamp slot
                if (isLamp) {
                    double duLamp = fabs(u - 0.78);
                    if (duLamp > 0.5) { duLamp = 1.0 - duLamp; }
                    double dvLamp = v - 0.73;
                    double dL = hypot(duLamp / 0.12, dvLamp / 0.10);
                    double lampWash = exp(-dL * dL * 1.4) * 0.14;
                    r += lampWash * 1.05;
                    g += lampWash * 0.88;
                    b += lampWash * 0.66;
                }

                // Cap maximum dome luminance so no wall spot ever turns pure white behind white/glass UI
                r = fmin(0.92, r);
                g = fmin(0.90, g);
                b = fmin(0.86, b);

                int idx = (y * w + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                p[idx + 3] = 255;
            }
        }
        UIImage *img = EBImageFromRGBA(p, w, h);
        if (img) { cache[@(lightPos)] = img; }
        return img;
    }
}

+ (NSArray<UIImage *> *)cachedPlasterWallMaps {
    static NSArray<UIImage *> *pair;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        double *hts = (double *)hBuf.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double v = (double)y / (double)size;
            for (int x = 0; x < size; ++x) {
                double u = (double)x / (double)size;
                // Concept C Wabi-Sabi ultra-matte warm sand-beige earthen diatomaceous plaster (珪藻土)
                // Luminous warm oatmeal-sand base + subtle hand-trowel relief + fine mineral grit (zero glare, never muddy!)
                double cloud = EBPeriodicFBM(u, v, 3, 3, 3);
                double trowel = EBPeriodicFBM(u + 0.37, v + 0.61, 8, 5, 3);
                double fineSand = EBPeriodicNoise(u * 96.0, v * 96.0, 96, 96);
                double fleck = (EBPeriodicNoise(u * 48.0 + 7.1, v * 48.0 + 3.3, 48, 48) > 0.86) ? -0.055 : 0.0;
                double hVal = 0.42 * cloud + 0.33 * trowel + 0.25 * fineSand;
                double shade = 0.90 + 0.09 * cloud + 0.045 * trowel + 0.030 * (fineSand - 0.5) + fleck;
                double r = 0.795 * shade;
                double g = 0.742 * shade;
                double b = 0.648 * shade;
                hts[y * size + x] = hVal;
                int idx = (y * size + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                p[idx + 3] = 255;
            }
        }
        UIImage *diff = EBImageFromRGBA(p, size, size);
        UIImage *norm = EBNormalImageFromHeight(hts, size, size, 1.35);
        pair = @[diff ?: [UIImage new], norm ?: [UIImage new]];
    });
    return pair;
}

+ (UIImage *)studioPlasterWallTexture {
    return [self cachedPlasterWallMaps][0];
}

+ (UIImage *)studioPlasterWallNormalTexture {
    return [self cachedPlasterWallMaps][1];
}

+ (NSArray<UIImage *> *)cachedSlateFloorMaps {
    static NSArray<UIImage *> *pair;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 512;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        double *hts = (double *)hBuf.mutableBytes;

        // Concept C honed pale-grey natural Kyoto slate flagstones (青灰自然石板地砖)
        // Staggered ashlar stone courses with organic per-tile tonal variation, natural cleft layers, & recessed matte grout
        const int rows = 4;
        const int cols = 2;
        for (int y = 0; y < size; ++y) {
            double v = (double)y / (double)size;
            double rowF = v * rows;
            int row = (int)floor(rowF) % rows;
            double localV = rowF - floor(rowF);
            double rowShift = (row % 2 == 0) ? 0.0 : 0.46;

            for (int x = 0; x < size; ++x) {
                double u = fmod((double)x / (double)size + rowShift, 1.0);
                double colF = u * cols;
                int col = (int)floor(colF) % cols;
                double localU = colF - floor(colF);

                uint32_t hSeed = (uint32_t)(row * 97u + col * 211u + 53u);
                hSeed = (hSeed ^ (hSeed >> 13)) * 1274126177u;
                double tileTone = 0.88 + 0.22 * ((double)(hSeed & 0xFFu) / 255.0);
                double tileWarm = ((double)((hSeed >> 8) & 0xFFu) / 255.0 - 0.5) * 0.04;

                double cleft = EBPeriodicFBM(u + row * 0.23, v + col * 0.31, 4, 6, 4);
                double mineral = EBPeriodicFBM(u + 0.57, v + 0.19, 14, 14, 3);
                double fineGrit = EBPeriodicNoise(u * 72.0, v * 72.0, 72, 72);

                double dEdgeV = fmin(localV, 1.0 - localV);
                double dEdgeU = fmin(localU, 1.0 - localU);
                BOOL inGrout = (dEdgeV < 0.015 || dEdgeU < 0.0085);
                double bevel = smoothstep_local(0.015, 0.036, dEdgeV) * smoothstep_local(0.0085, 0.022, dEdgeU);

                double hVal = (0.48 * cleft + 0.34 * mineral + 0.18 * fineGrit) * (0.45 + 0.55 * bevel);
                double r, g, b;
                if (inGrout) {
                    double gs = 0.36 + 0.05 * fineGrit;
                    r = gs * 0.98; g = gs * 1.00; b = gs * 1.01;
                    hVal = 0.12;
                } else {
                    double shade = tileTone * (0.86 + 0.17 * cleft + 0.07 * mineral + 0.03 * (fineGrit - 0.5)) * (0.90 + 0.10 * bevel);
                    // Cool-neutral natural pale slate grey-blue with subtle warm mineral balance
                    r = (0.455 + tileWarm) * shade;
                    g = (0.485 + tileWarm * 0.6) * shade;
                    b = (0.495 - tileWarm * 0.5) * shade;
                }

                hts[y * size + x] = hVal;
                int idx = (y * size + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                p[idx + 3] = 255;
            }
        }
        UIImage *diff = EBImageFromRGBA(p, size, size);
        UIImage *norm = EBNormalImageFromHeight(hts, size, size, 1.45);
        pair = @[diff ?: [UIImage new], norm ?: [UIImage new]];
    });
    return pair;
}

+ (UIImage *)studioFloorHerringboneTexture {
    return [self cachedSlateFloorMaps][0];
}

+ (UIImage *)studioFloorNormalTexture {
    return [self cachedSlateFloorMaps][1];
}

+ (UIImage *)exteriorMossyGroundTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 512;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double v = (double)y / (double)size;
            for (int x = 0; x < size; ++x) {
                double u = (double)x / (double)size;
                // Damp Kyoto cedar forest floor: rich humus earth, mossy patches, scattered grey pebbles & cedar litter
                double mossPatch = EBPeriodicFBM(u, v, 4, 4, 4);
                double leafLitter = EBPeriodicFBM(u + 0.31, v + 0.53, 14, 14, 3);
                double gravel = EBPeriodicFBM(u + 0.71, v + 0.17, 34, 34, 3);
                double mossW = smoothstep_local(0.46, 0.68, mossPatch);
                double pebbleW = smoothstep_local(0.72, 0.88, gravel) * (1.0 - mossW * 0.7);

                double soilR = 0.19 + 0.12 * leafLitter;
                double soilG = 0.16 + 0.09 * leafLitter;
                double soilB = 0.11 + 0.06 * leafLitter;

                double mossR = 0.14 + 0.13 * leafLitter;
                double mossG = 0.27 + 0.18 * leafLitter;
                double mossB = 0.10 + 0.06 * leafLitter;

                double r = soilR * (1.0 - mossW) + mossR * mossW;
                double g = soilG * (1.0 - mossW) + mossG * mossW;
                double b = soilB * (1.0 - mossW) + mossB * mossW;

                r = r * (1.0 - pebbleW * 0.6) + 0.36 * pebbleW * 0.6;
                g = g * (1.0 - pebbleW * 0.6) + 0.36 * pebbleW * 0.6;
                b = b * (1.0 - pebbleW * 0.6) + 0.35 * pebbleW * 0.6;

                int idx = (y * size + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                p[idx + 3] = 255;
            }
        }
        cached = EBImageFromRGBA(p, size, size);
    });
    return cached;
}

+ (UIImage *)exteriorGroundRadialMaskTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double ny = ((double)y / (double)(size - 1)) * 2.0 - 1.0;
            for (int x = 0; x < size; ++x) {
                double nx = ((double)x / (double)(size - 1)) * 2.0 - 1.0;
                double r = hypot(nx, ny);
                double edgeNoise = (EBFBM(nx * 3.5 + 2.1, ny * 3.5 + 4.7, 3) - 0.5) * 0.16;
                // Opaque in near-field (r < 0.48), softly feathered out before r = 0.92 so zero harsh horizon edge!
                double a = 1.0 - smoothstep_local(0.46, 0.92, r + edgeNoise);
                uint8_t v = (uint8_t)(EBClamp01(a) * 255.0);
                int idx = (y * size + x) * 4;
                p[idx + 0] = v;
                p[idx + 1] = v;
                p[idx + 2] = v;
                p[idx + 3] = 255;
            }
        }
        cached = EBImageFromRGBA(p, size, size);
    });
    return cached;
}

+ (UIImage *)skylightCanopySkyTextureForLightPos:(NSInteger)lightPos {
    static NSMutableDictionary<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    @synchronized (cache) {
        UIImage *cached = cache[@(lightPos)];
        if (cached) { return cached; }

        const int size = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        BOOL isLamp = (lightPos == 0);
        BOOL isDirect = (lightPos == 2);
        BOOL isShaded = (lightPos == 3);

        for (int y = 0; y < size; ++y) {
            double ny = ((double)y / (double)(size - 1)) * 2.0 - 1.0;
            for (int x = 0; x < size; ++x) {
                double nx = ((double)x / (double)(size - 1)) * 2.0 - 1.0;
                double rad = hypot(nx, ny);
                double cloud = EBFBM(nx * 2.8 + 1.3, ny * 2.8 + 3.1, 4);
                double canopyNoise = EBFBM(nx * 9.5 + 4.2, ny * 9.5 + 0.7, 4);
                // Luminous overcast woodland sky center with soft out-of-focus cedar canopy framing the perimeter
                double canopyMask = smoothstep_local(0.32, 0.88, rad + (canopyNoise - 0.5) * 0.36);

                double sr = isLamp ? (0.24 + 0.10 * cloud) : (isDirect ? (0.94 + 0.06 * cloud) : (isShaded ? (0.74 + 0.08 * cloud) : (0.85 + 0.09 * cloud)));
                double sg = isLamp ? (0.34 + 0.10 * cloud) : (isDirect ? (0.93 + 0.05 * cloud) : (isShaded ? (0.80 + 0.08 * cloud) : (0.89 + 0.08 * cloud)));
                double sb = isLamp ? (0.48 + 0.10 * cloud) : (isDirect ? (0.84 + 0.05 * cloud) : (isShaded ? (0.82 + 0.07 * cloud) : (0.88 + 0.07 * cloud)));

                double fr = isLamp ? 0.10 : (isDirect ? 0.24 : 0.19);
                double fg = isLamp ? 0.17 : (isDirect ? 0.38 : 0.32);
                double fb = isLamp ? 0.22 : (isDirect ? 0.20 : 0.20);

                double r = sr * (1.0 - canopyMask * 0.72) + fr * (canopyMask * 0.72);
                double g = sg * (1.0 - canopyMask * 0.72) + fg * (canopyMask * 0.72);
                double b = sb * (1.0 - canopyMask * 0.72) + fb * (canopyMask * 0.72);

                int idx = (y * size + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                p[idx + 3] = 255;
            }
        }
        UIImage *img = EBImageFromRGBA(p, size, size);
        if (img) { cache[@(lightPos)] = img; }
        return img;
    }
}

+ (UIImage *)exteriorCreekWaterNormalTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 256;
        NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
        double *hts = (double *)hBuf.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double v = (double)y / (double)size;
            for (int x = 0; x < size; ++x) {
                double u = (double)x / (double)size;
                // Anisotropic flowing mountain stream ripples over river pebbles
                double r1 = EBPeriodicFBM(u, v, 6, 18, 3);
                double r2 = sin((v * 22.0 + r1 * 2.8) * M_PI * 2.0) * 0.5 + 0.5;
                double r3 = EBPeriodicFBM(u + 0.41, v + 0.19, 16, 28, 2);
                hts[y * size + x] = 0.45 * r1 + 0.32 * r2 + 0.23 * r3;
            }
        }
        cached = EBNormalImageFromHeight(hts, size, size, 1.65);
    });
    return cached;
}

+ (UIImage *)wovenJuteRugTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double v = (double)y / (double)size;
            for (int x = 0; x < size; ++x) {
                double u = (double)x / (double)size;
                // Natural braided warm oatmeal-jute rug weave with subtle woven border stripe
                double warp = sin(u * M_PI * 44.0) * 0.5 + 0.5;
                double weft = sin(v * M_PI * 22.0 + ((int)(u * 22.0) % 2) * M_PI) * 0.5 + 0.5;
                double braid = 0.55 * warp + 0.45 * weft;
                double slub = EBPeriodicFBM(u, v, 10, 6, 3);
                BOOL borderStripe = (v > 0.06 && v < 0.10) || (v > 0.90 && v < 0.94);
                double shade = (borderStripe ? 0.78 : 0.92) * (0.86 + 0.16 * braid + 0.08 * (slub - 0.5));
                double r = 0.84 * shade;
                double g = 0.78 * shade;
                double b = 0.67 * shade;
                int idx = (y * size + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                p[idx + 3] = 255;
            }
        }
        cached = EBImageFromRGBA(p, size, size);
    });
    return cached;
}

+ (UIImage *)windowSkyLayerTextureForLightPos:(NSInteger)lightPos {
    static NSMutableDictionary<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    @synchronized (cache) {
        UIImage *cached = cache[@(lightPos)];
        if (cached) { return cached; }

        // Load bundled seamless 360-degree Kyoto cedar woodland & rocky stream panorama
        UIImage *photo = [UIImage imageNamed:@"KyotoWoodlandPanorama"];
        if (!photo) {
            photo = [UIImage imageNamed:@"KyotoWoodlandPanorama"
                               inBundle:[NSBundle bundleForClass:self]
          compatibleWithTraitCollection:nil];
        }

        // EBLightPosition: 0=GrowLamp (blue-hour twilight), 1=WindowIndirect (crisp daylight),
        //                  2=WindowDirect (warm golden morning sun), 3=Shaded (cool misty cloud-forest)
        if (photo) {
            CGSize sz = photo.size;
            UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
            fmt.scale = 1.0;
            fmt.opaque = YES;
            UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:sz format:fmt];
            UIImage *graded = [r imageWithActions:^(UIGraphicsImageRendererContext *rCtx) {
                CGContextRef ctx = rCtx.CGContext;
                CGRect bounds = CGRectMake(0, 0, sz.width, sz.height);
                [photo drawInRect:bounds];

                if (lightPos == 0) {
                    // GrowLamp: serene blue-hour rainforest twilight outside so indoor warm brass lamp glows!
                    CGContextSetBlendMode(ctx, kCGBlendModeMultiply);
                    [[UIColor colorWithRed:0.24 green:0.35 blue:0.52 alpha:1.0] setFill];
                    CGContextFillRect(ctx, bounds);
                    CGContextSetBlendMode(ctx, kCGBlendModeScreen);
                    [[UIColor colorWithRed:0.05 green:0.10 blue:0.18 alpha:0.65] setFill];
                    CGContextFillRect(ctx, bounds);
                } else if (lightPos == 2) {
                    // WindowDirect: radiant warm golden morning sunbeams & lifted sunlit highlights
                    CGContextSetBlendMode(ctx, kCGBlendModeSoftLight);
                    [[UIColor colorWithRed:1.00 green:0.90 blue:0.68 alpha:0.52] setFill];
                    CGContextFillRect(ctx, bounds);
                    CGContextSetBlendMode(ctx, kCGBlendModeScreen);
                    [[UIColor colorWithRed:0.22 green:0.17 blue:0.07 alpha:0.38] setFill];
                    CGContextFillRect(ctx, bounds);
                } else if (lightPos == 3) {
                    // Shaded: cool misty overcast cloud-forest mood
                    CGContextSetBlendMode(ctx, kCGBlendModeMultiply);
                    [[UIColor colorWithRed:0.78 green:0.86 blue:0.90 alpha:1.0] setFill];
                    CGContextFillRect(ctx, bounds);
                    CGContextSetBlendMode(ctx, kCGBlendModeScreen);
                    [[UIColor colorWithRed:0.16 green:0.21 blue:0.23 alpha:0.42] setFill];
                    CGContextFillRect(ctx, bounds);
                } else {
                    // WindowIndirect: natural luminous sunlit rainforest daylight (gentle airy lift)
                    CGContextSetBlendMode(ctx, kCGBlendModeScreen);
                    [[UIColor colorWithRed:0.08 green:0.09 blue:0.07 alpha:0.32] setFill];
                    CGContextFillRect(ctx, bounds);
                }
            }];
            if (graded) {
                cache[@(lightPos)] = graded;
                return graded;
            }
        }

        // Fallback procedural rainforest creek gradient (only if asset catalog unavailable)
        const int w = 768, h = 512;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;

        // EBLightPosition: 0=GrowLamp, 1=WindowIndirect, 2=WindowDirect, 3=Shaded
        BOOL isLamp = (lightPos == 0);
        BOOL isDirect = (lightPos == 2);
        BOOL isShaded = (lightPos == 3);

        for (int y = 0; y < h; ++y) {
            double v = (double)y / (double)(h - 1); // 0 = sky zenith, 1 = foreground creek bed
            for (int x = 0; x < w; ++x) {
                double u = (double)x / (double)(w - 1);

                // 1) Sky + soft rainforest canopy mist + diagonal Tyndall sunbeams
                double cloud = EBFBM(u * 4.2 + 0.5, v * 3.0 + 0.2, 4);
                double cloudMask = smoothstep_local(0.45, 0.80, cloud) * (1.0 - smoothstep_local(0.32, 0.58, v));
                double horiz = smoothstep_local(0.04, 0.56, v);
                double sunDist = hypot((u - 0.34) * 1.35, (v - 0.18) * 1.25);
                double sunGlow = exp(-sunDist * sunDist * 3.2);
                // Diagonal volumetric light shafts slanting through the rainforest ravine
                double beamCoord = (u - 0.34) * 1.15 - (v - 0.14) * 0.58;
                double shaft1 = exp(-pow((beamCoord - 0.02) * 7.5, 2.0));
                double shaft2 = exp(-pow((beamCoord + 0.16) * 10.5, 2.0)) * 0.72;
                double shaft3 = exp(-pow((beamCoord - 0.21) * 9.0, 2.0)) * 0.58;
                double sunShafts = (shaft1 + shaft2 + shaft3) * smoothstep_local(0.04, 0.26, v) * (1.0 - smoothstep_local(0.70, 0.96, v));

                double r, g, b;
                if (isLamp) {
                    // Calm rainforest twilight mist (blue-teal dusk sky)
                    r = (0.18 + 0.22 * horiz) + 0.05 * cloudMask;
                    g = (0.28 + 0.17 * horiz) + 0.05 * cloudMask;
                    b = (0.42 + 0.05 * horiz) + 0.05 * cloudMask;
                } else if (isDirect) {
                    // Radiant golden-sunlit tropical sky
                    r = (0.54 + 0.42 * horiz) + 0.15 * sunGlow + 0.06 * cloudMask;
                    g = (0.76 + 0.19 * horiz) + 0.11 * sunGlow + 0.06 * cloudMask;
                    b = (0.91 - 0.12 * horiz) + 0.04 * sunGlow + 0.04 * cloudMask;
                } else if (isShaded) {
                    // Cool misty cloud-forest morning sky
                    r = (0.64 + 0.17 * horiz) + 0.04 * cloudMask;
                    g = (0.73 + 0.14 * horiz) + 0.04 * cloudMask;
                    b = (0.79 + 0.09 * horiz) + 0.03 * cloudMask;
                } else {
                    // Crisp daylight tropical valley sky -> luminous pale mint-cream mist
                    r = (0.55 + 0.34 * horiz) + 0.09 * sunGlow + 0.06 * cloudMask;
                    g = (0.77 + 0.18 * horiz) + 0.07 * sunGlow + 0.06 * cloudMask;
                    b = (0.91 - 0.04 * horiz) + 0.03 * sunGlow + 0.04 * cloudMask;
                }

                // 2) Far misty rainforest mountain ridge (v ~ 0.36..0.58)
                double farTreeTex = EBFBM(u * 26.0 + 1.1, v * 12.0, 3);
                double farRidgeY = 0.38 + 0.065 * sin(u * 4.5 + 0.6) + 0.035 * cos(u * 9.0 - 1.2) - 0.028 * farTreeTex;
                double farMask = smoothstep_local(farRidgeY - 0.010, farRidgeY + 0.012, v);
                if (farMask > 0.001) {
                    double mistGrad = smoothstep_local(farRidgeY, 0.66, v);
                    double fr = isLamp ? 0.16 : (isShaded ? 0.36 : (isDirect ? 0.34 : 0.30));
                    double fg = isLamp ? 0.25 : (isShaded ? 0.48 : (isDirect ? 0.50 : 0.46));
                    double fb = isLamp ? 0.31 : (isShaded ? 0.46 : (isDirect ? 0.40 : 0.42));
                    // Valley mist lightens the bottom of the far ridge
                    fr += 0.16 * mistGrad; fg += 0.17 * mistGrad; fb += 0.15 * mistGrad;
                    r = r * (1.0 - farMask) + fr * farMask;
                    g = g * (1.0 - farMask) + fg * farMask;
                    b = b * (1.0 - farMask) + fb * farMask;
                }

                // 3) Mid rainforest valley jungle slopes framing a sunlit central ravine (v ~ 0.48..0.76)
                double canopyTex = EBFBM(u * 22.0 + 3.7, v * 18.0 + 1.3, 4);
                double microLeaf = EBFBM(u * 54.0 + 0.8, v * 46.0 + 2.4, 3);
                // Ravine dips down near u ~ 0.46 so the sunlit sky & creek eye-line opens naturally
                double valleyDip = 0.14 * exp(-pow((u - 0.47) * 3.8, 2.0));
                double midRidgeY = 0.48 + valleyDip + 0.045 * sin(u * 7.8 + 1.9) - 0.045 * canopyTex;
                double midMask = smoothstep_local(midRidgeY - 0.008, midRidgeY + 0.010, v);
                if (midMask > 0.001) {
                    double crownSun = smoothstep_local(0.36, 0.78, canopyTex * 0.65 + microLeaf * 0.35) * (1.0 - smoothstep_local(midRidgeY + 0.02, 0.82, v));
                    double mr = isLamp ? (0.09 + 0.06 * crownSun) : (isDirect ? (0.14 + 0.22 * crownSun) : (0.12 + 0.17 * crownSun));
                    double mg = isLamp ? (0.16 + 0.09 * crownSun) : (isDirect ? (0.31 + 0.26 * crownSun) : (0.28 + 0.21 * crownSun));
                    double mb = isLamp ? (0.18 + 0.06 * crownSun) : (isDirect ? (0.14 + 0.09 * crownSun) : (0.17 + 0.09 * crownSun));
                    if (isShaded) { mr *= 0.88; mg *= 0.92; mb *= 1.08; }
                    // Soft morning mist clinging inside the valley bottom
                    double ravineMist = exp(-pow((v - 0.64) * 11.0, 2.0)) * exp(-pow((u - 0.48) * 3.2, 2.0)) * (isLamp ? 0.18 : 0.34);
                    mr = mr * (1.0 - ravineMist) + 0.82 * ravineMist;
                    mg = mg * (1.0 - ravineMist) + 0.88 * ravineMist;
                    mb = mb * (1.0 - ravineMist) + 0.84 * ravineMist;
                    r = r * (1.0 - midMask) + mr * midMask;
                    g = g * (1.0 - midMask) + mg * midMask;
                    b = b * (1.0 - midMask) + mb * midMask;
                }

                // 4) Lush mossy forest floor & meandering sunlit rainforest creek (v >= 0.64)
                double bankNoise = EBFBM(u * 18.0 + 6.2, v * 16.0 + 4.1, 4);
                double floorEdgeY = 0.67 + 0.025 * sin(u * 6.0) - 0.022 * bankNoise;
                double floorMask = smoothstep_local(floorEdgeY - 0.012, floorEdgeY + 0.014, v);
                if (floorMask > 0.001) {
                    // Winding stream centerline meandering from (u=0.47, v=0.67) -> (u=0.55, v=0.84) -> (u=0.45, v=1.0)
                    double sProg = EBClamp01((v - 0.66) / 0.34);
                    double creekCenter = 0.47 + 0.075 * sin(sProg * 4.2) + 0.03 * sProg;
                    // Perspective widening toward foreground
                    double creekHalfW = 0.026 + 0.145 * pow(sProg, 1.32) + 0.018 * (bankNoise - 0.5);
                    double distFromCreek = fabs(u - creekCenter);

                    double fr, fg, fb;
                    if (distFromCreek < creekHalfW) {
                        // Clear shallow rainforest stream: sky/canopy reflection + water ripples + white micro-rapids
                        double edgeF = distFromCreek / fmax(0.001, creekHalfW);
                        double ripple = EBFBM(u * 38.0, v * 125.0 + 2.0, 3);
                        double shimmer = smoothstep_local(0.60, 0.84, ripple) * (1.0 - edgeF * 0.65);
                        // Gentle cascading whitewater step bands
                        double rapidBand1 = exp(-pow((v - 0.74 - 0.012 * sin(u * 26.0)) * 55.0, 2.0));
                        double rapidBand2 = exp(-pow((v - 0.86 - 0.014 * cos(u * 22.0)) * 45.0, 2.0));
                        double foam = EBClamp01((rapidBand1 + rapidBand2) * (0.45 + 0.55 * ripple) * (1.0 - edgeF * 0.45));

                        // Shallow emerald-turquoise water tinted by canopy reflections near banks & sky in center
                        double bankShade = smoothstep_local(0.50, 1.0, edgeF);
                        double wr = isLamp ? 0.14 : (isDirect ? 0.36 : 0.30);
                        double wg = isLamp ? 0.24 : (isDirect ? 0.56 : 0.50);
                        double wb = isLamp ? 0.30 : (isDirect ? 0.55 : 0.54);
                        // Deep dark green bank reflection
                        wr = wr * (1.0 - bankShade * 0.58) + 0.08 * bankShade;
                        wg = wg * (1.0 - bankShade * 0.48) + 0.19 * bankShade;
                        wb = wb * (1.0 - bankShade * 0.52) + 0.13 * bankShade;
                        // Sky specular glint + crisp whitewater ripples
                        double glintGain = isLamp ? 0.16 : (isDirect ? 0.44 : 0.32);
                        wr += glintGain * shimmer + 0.52 * foam;
                        wg += glintGain * shimmer * 1.04 + 0.54 * foam;
                        wb += glintGain * shimmer * 1.02 + 0.56 * foam;
                        fr = wr; fg = wg; fb = wb;
                    } else {
                        // Wet mossy basalt boulders & dense forest ferns lining the creek banks
                        double bankDist = distFromCreek - creekHalfW;
                        double rockBand = 1.0 - smoothstep_local(0.0, 0.085 + 0.04 * sProg, bankDist);
                        double rockTex = EBFBM(u * 32.0 + 2.3, v * 34.0 + 0.7, 4);
                        double mossTop = smoothstep_local(0.42, 0.74, rockTex * 0.6 + microLeaf * 0.4);
                        // Wet dark river stone with bright velvety emerald moss patches
                        double rr = (0.14 + 0.12 * rockTex) * (1.0 - mossTop * 0.55) + 0.14 * mossTop;
                        double rg = (0.15 + 0.12 * rockTex) * (1.0 - mossTop * 0.45) + 0.34 * mossTop;
                        double rb = (0.14 + 0.11 * rockTex) * (1.0 - mossTop * 0.55) + 0.12 * mossTop;
                        // Dense dark emerald rainforest fern banks beyond the stones
                        double br = 0.09 + 0.12 * microLeaf + 0.05 * bankNoise;
                        double bg = 0.22 + 0.20 * microLeaf + 0.07 * bankNoise;
                        double bb = 0.10 + 0.07 * microLeaf;
                        fr = br * (1.0 - rockBand) + rr * rockBand;
                        fg = bg * (1.0 - rockBand) + rg * rockBand;
                        fb = bb * (1.0 - rockBand) + rb * rockBand;
                        if (isLamp) { fr *= 0.52; fg *= 0.58; fb *= 0.68; }
                        else if (isDirect) { fr *= 1.18; fg *= 1.14; fb *= 0.96; }
                        else if (isShaded) { fr *= 0.86; fg *= 0.92; fb *= 1.04; }
                    }
                    r = r * (1.0 - floorMask) + fr * floorMask;
                    g = g * (1.0 - floorMask) + fg * floorMask;
                    b = b * (1.0 - floorMask) + fb * floorMask;
                }

                // 5) Overlay soft warm sunlit Tyndall rays across the rainforest ravine
                double rayStrength = isLamp ? 0.0 : (isDirect ? 0.22 : (isShaded ? 0.05 : 0.13));
                r += sunShafts * rayStrength * 1.05;
                g += sunShafts * rayStrength * 1.00;
                b += sunShafts * rayStrength * 0.84;

                int idx = (y * w + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                p[idx + 3] = 255;
            }
        }
        UIImage *img = EBImageFromRGBA(p, w, h);
        if (img) { cache[@(lightPos)] = img; }
        return img;
    }
}

/// CoreGraphics helper painting a crisp botanical arching fern/palm frond with individual pinnae.
static void EBDrawRainforestFrond(CGContextRef ctx, CGPoint origin, CGFloat length, CGFloat angleRad,
                                  CGFloat curveRad, NSInteger leafletPairs, CGFloat maxLeafletLen,
                                  UIColor *darkCol, UIColor *litCol) {
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, origin.x, origin.y);
    CGContextRotateCTM(ctx, angleRad);

    // Draw slender central rachis stem
    UIBezierPath *stem = [UIBezierPath bezierPath];
    [stem moveToPoint:CGPointZero];
    CGPoint ctrl = CGPointMake(length * 0.52, curveRad * length * 0.24);
    CGPoint tip = CGPointMake(length, curveRad * length * 0.42);
    [stem addQuadCurveToPoint:tip controlPoint:ctrl];
    [darkCol setStroke];
    stem.lineWidth = MAX(1.8, length * 0.012);
    stem.lineCapStyle = kCGLineCapRound;
    [stem stroke];

    // Draw paired tapered pinnae leaflets along the arched rachis
    for (NSInteger i = 1; i <= leafletPairs; ++i) {
        CGFloat t = (CGFloat)i / (CGFloat)(leafletPairs + 1);
        CGFloat mt = 1.0 - t;
        CGFloat px = 2.0 * mt * t * ctrl.x + t * t * tip.x;
        CGFloat py = 2.0 * mt * t * ctrl.y + t * t * tip.y;
        CGFloat tx = 2.0 * mt * (ctrl.x) + 2.0 * t * (tip.x - ctrl.x);
        CGFloat ty = 2.0 * mt * (ctrl.y) + 2.0 * t * (tip.y - ctrl.y);
        CGFloat tangAng = atan2(ty, tx);

        CGFloat env = sin(pow(t, 0.72) * M_PI) * (1.0 - 0.16 * t);
        CGFloat lLen = maxLeafletLen * MAX(0.18, env);
        CGFloat lWid = lLen * 0.22;

        for (NSInteger side = -1; side <= 1; side += 2) {
            CGContextSaveGState(ctx);
            CGContextTranslateCTM(ctx, px, py);
            CGContextRotateCTM(ctx, tangAng + side * (1.02 - 0.34 * t));
            UIBezierPath *pinna = [UIBezierPath bezierPath];
            [pinna moveToPoint:CGPointZero];
            [pinna addQuadCurveToPoint:CGPointMake(lLen, side * lLen * 0.10)
                          controlPoint:CGPointMake(lLen * 0.48, -lWid)];
            [pinna addQuadCurveToPoint:CGPointZero
                          controlPoint:CGPointMake(lLen * 0.46, lWid)];
            [pinna closePath];
            [(side < 0 ? litCol : darkCol) setFill];
            [pinna fill];
            CGContextRestoreGState(ctx);
        }
    }
    CGContextRestoreGState(ctx);
}

/// CoreGraphics helper painting a broad tropical Alocasia / Monstera / Heliconia leaf with center vein.
static void EBDrawTropicalBroadLeaf(CGContextRef ctx, CGPoint origin, CGFloat length, CGFloat width,
                                    CGFloat angleRad, BOOL fenestrated, UIColor *baseCol, UIColor *veinCol) {
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, origin.x, origin.y);
    CGContextRotateCTM(ctx, angleRad);

    UIBezierPath *blade = [UIBezierPath bezierPath];
    [blade moveToPoint:CGPointZero];
    if (fenestrated) {
        // Stylized Monstera heart-lobed outline with crisp tropical split notches
        [blade addCurveToPoint:CGPointMake(length * 0.34, -width * 0.46)
                 controlPoint1:CGPointMake(-length * 0.04, -width * 0.28)
                 controlPoint2:CGPointMake(length * 0.14, -width * 0.52)];
        [blade addLineToPoint:CGPointMake(length * 0.38, -width * 0.22)];
        [blade addLineToPoint:CGPointMake(length * 0.46, -width * 0.45)];
        [blade addCurveToPoint:CGPointMake(length * 0.68, -width * 0.34)
                 controlPoint1:CGPointMake(length * 0.56, -width * 0.45)
                 controlPoint2:CGPointMake(length * 0.64, -width * 0.40)];
        [blade addLineToPoint:CGPointMake(length * 0.69, -width * 0.18)];
        [blade addLineToPoint:CGPointMake(length * 0.76, -width * 0.28)];
        [blade addQuadCurveToPoint:CGPointMake(length, 0.0)
                      controlPoint:CGPointMake(length * 0.92, -width * 0.18)];
        [blade addQuadCurveToPoint:CGPointMake(length * 0.76, width * 0.28)
                      controlPoint:CGPointMake(length * 0.92, width * 0.18)];
        [blade addLineToPoint:CGPointMake(length * 0.69, width * 0.18)];
        [blade addLineToPoint:CGPointMake(length * 0.68, width * 0.34)];
        [blade addCurveToPoint:CGPointMake(length * 0.46, width * 0.45)
                 controlPoint1:CGPointMake(length * 0.64, width * 0.40)
                 controlPoint2:CGPointMake(length * 0.56, width * 0.45)];
        [blade addLineToPoint:CGPointMake(length * 0.38, width * 0.22)];
        [blade addLineToPoint:CGPointMake(length * 0.34, width * 0.46)];
        [blade addCurveToPoint:CGPointZero
                 controlPoint1:CGPointMake(length * 0.14, width * 0.52)
                 controlPoint2:CGPointMake(-length * 0.04, width * 0.28)];
    } else {
        [blade addCurveToPoint:CGPointMake(length, 0.0)
                 controlPoint1:CGPointMake(length * 0.24, -width * 0.56)
                 controlPoint2:CGPointMake(length * 0.72, -width * 0.44)];
        [blade addCurveToPoint:CGPointZero
                 controlPoint1:CGPointMake(length * 0.72, width * 0.44)
                 controlPoint2:CGPointMake(length * 0.24, width * 0.56)];
    }
    [blade closePath];
    [baseCol setFill];
    [blade fill];

    // Crisp central midrib & primary lateral veins
    UIBezierPath *vein = [UIBezierPath bezierPath];
    [vein moveToPoint:CGPointMake(length * 0.04, 0.0)];
    [vein addLineToPoint:CGPointMake(length * 0.90, 0.0)];
    for (int v = 1; v <= 4; ++v) {
        CGFloat t = 0.18 + 0.16 * v;
        [vein moveToPoint:CGPointMake(length * t, 0.0)];
        [vein addLineToPoint:CGPointMake(length * (t + 0.10), -width * 0.26 * (1.1 - t * 0.5))];
        [vein moveToPoint:CGPointMake(length * t, 0.0)];
        [vein addLineToPoint:CGPointMake(length * (t + 0.10),  width * 0.26 * (1.1 - t * 0.5))];
    }
    [veinCol setStroke];
    vein.lineWidth = MAX(1.2, width * 0.018);
    [vein stroke];
    CGContextRestoreGState(ctx);
}

+ (UIImage *)windowMidFoliageLayerTextureForLightPos:(NSInteger)lightPos {
    static NSMutableDictionary<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    @synchronized (cache) {
        UIImage *cached = cache[@(lightPos)];
        if (cached) { return cached; }

        // Crisp mid-ground rainforest shrubs, arching palm/tree-fern fronds & stream-edge broadleaves
        // (zero muddy blurry blobs — open central sightline straight down to the sunlit rainforest creek!)
        CGSize sz = CGSizeMake(768, 512);
        UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
        fmt.scale = 1.0;
        fmt.opaque = NO;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:sz format:fmt];

        BOOL isLamp = (lightPos == 0);
        BOOL isDirect = (lightPos == 2);
        BOOL isShaded = (lightPos == 3);

        UIColor *deepJungle = isLamp
            ? [UIColor colorWithRed:0.08 green:0.17 blue:0.16 alpha:0.95]
            : (isShaded ? [UIColor colorWithRed:0.12 green:0.27 blue:0.20 alpha:0.95]
                        : [UIColor colorWithRed:0.11 green:0.28 blue:0.15 alpha:0.96]);
        UIColor *midEmerald = isLamp
            ? [UIColor colorWithRed:0.12 green:0.24 blue:0.21 alpha:0.94]
            : (isDirect ? [UIColor colorWithRed:0.20 green:0.44 blue:0.19 alpha:0.96]
                        : [UIColor colorWithRed:0.16 green:0.39 blue:0.20 alpha:0.95]);
        UIColor *sunlitOlive = isLamp
            ? [UIColor colorWithRed:0.16 green:0.30 blue:0.25 alpha:0.92]
            : (isDirect ? [UIColor colorWithRed:0.38 green:0.59 blue:0.23 alpha:0.95]
                        : [UIColor colorWithRed:0.28 green:0.52 blue:0.24 alpha:0.94]);
        UIColor *veinTint = [sunlitOlive colorWithAlphaComponent:0.55];

        UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *rCtx) {
            CGContextRef ctx = rCtx.CGContext;
            CGContextClearRect(ctx, CGRectMake(0, 0, sz.width, sz.height));

            // Left rainforest bank: layered tropical palm fronds + fern fans + broad Alocasia leaves
            EBDrawRainforestFrond(ctx, CGPointMake(-18, 250), 270, -0.42,  0.65, 16, 56, deepJungle, midEmerald);
            EBDrawRainforestFrond(ctx, CGPointMake(-10, 320), 255, -0.15,  0.55, 15, 52, deepJungle, sunlitOlive);
            EBDrawRainforestFrond(ctx, CGPointMake( 20, 445), 240, -0.82,  0.48, 14, 48, midEmerald, sunlitOlive);
            EBDrawRainforestFrond(ctx, CGPointMake( 95, 498), 200, -1.18,  0.42, 13, 40, deepJungle, midEmerald);
            EBDrawTropicalBroadLeaf(ctx, CGPointMake(45, 470), 155, 92, -1.25, NO, midEmerald, veinTint);
            EBDrawTropicalBroadLeaf(ctx, CGPointMake(118, 495), 130, 80, -0.92, YES, deepJungle, veinTint);
            EBDrawTropicalBroadLeaf(ctx, CGPointMake(18, 372), 140, 82, -0.58, YES, sunlitOlive, veinTint);

            // Right rainforest bank: arching tree ferns + banana/broadleaf shrubs framing the creek edge
            EBDrawRainforestFrond(ctx, CGPointMake(785, 225), 295,  3.52, -0.62, 16, 58, deepJungle, midEmerald);
            EBDrawRainforestFrond(ctx, CGPointMake(776, 305), 260,  3.25, -0.52, 15, 52, deepJungle, sunlitOlive);
            EBDrawRainforestFrond(ctx, CGPointMake(735, 445), 245, -2.32, -0.46, 14, 48, midEmerald, sunlitOlive);
            EBDrawRainforestFrond(ctx, CGPointMake(655, 502), 205, -1.96, -0.40, 13, 42, deepJungle, midEmerald);
            EBDrawTropicalBroadLeaf(ctx, CGPointMake(720, 465), 160, 96, -1.95, NO, midEmerald, veinTint);
            EBDrawTropicalBroadLeaf(ctx, CGPointMake(632, 496), 132, 82, -2.28, YES, deepJungle, veinTint);
            EBDrawTropicalBroadLeaf(ctx, CGPointMake(744, 368), 145, 84, -2.62, YES, sunlitOlive, veinTint);

            // Upper overhanging rainforest canopy vines & hanging fern fronds (leaving clear sunlit center!)
            EBDrawRainforestFrond(ctx, CGPointMake(-12,  60), 250,  0.34,  0.52, 14, 44, deepJungle, sunlitOlive);
            EBDrawRainforestFrond(ctx, CGPointMake( 95, -12), 210,  0.72,  0.40, 13, 38, midEmerald, sunlitOlive);
            EBDrawRainforestFrond(ctx, CGPointMake(780,  55), 260,  2.78, -0.48, 14, 46, deepJungle, sunlitOlive);
            EBDrawRainforestFrond(ctx, CGPointMake(665, -14), 215,  2.42, -0.38, 13, 38, midEmerald, sunlitOlive);
        }];
        if (img) { cache[@(lightPos)] = img; }
        return img;
    }
}

+ (UIImage *)windowNearSilhouetteLayerTextureForLightPos:(NSInteger)lightPos {
    static NSMutableDictionary<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    @synchronized (cache) {
        UIImage *cached = cache[@(lightPos)];
        if (cached) { return cached; }

        // Crisp close-up tropical Monstera & delicate fern branches framing just outside the clear window glass
        CGSize sz = CGSizeMake(768, 512);
        UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
        fmt.scale = 1.0;
        fmt.opaque = NO;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:sz format:fmt];

        BOOL isLamp = (lightPos == 0);
        BOOL isDirect = (lightPos == 2);

        UIColor *nearDark = isLamp
            ? [UIColor colorWithRed:0.06 green:0.13 blue:0.12 alpha:0.92]
            : [UIColor colorWithRed:0.08 green:0.22 blue:0.12 alpha:0.93];
        UIColor *nearLit = isLamp
            ? [UIColor colorWithRed:0.11 green:0.21 blue:0.18 alpha:0.90]
            : (isDirect ? [UIColor colorWithRed:0.24 green:0.46 blue:0.18 alpha:0.92]
                        : [UIColor colorWithRed:0.17 green:0.38 blue:0.19 alpha:0.91]);
        UIColor *veinCol = [nearLit colorWithAlphaComponent:0.55];

        UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *rCtx) {
            CGContextRef ctx = rCtx.CGContext;
            CGContextClearRect(ctx, CGRectMake(0, 0, sz.width, sz.height));

            // Top-left & bottom-left crisp Monstera & overhanging rainforest frond
            EBDrawTropicalBroadLeaf(ctx, CGPointMake(-22,  48), 165, 118,  0.46, YES, nearDark, veinCol);
            EBDrawRainforestFrond(ctx, CGPointMake(-10,  16), 210,  0.42,  0.45, 13, 36, nearDark, nearLit);
            EBDrawTropicalBroadLeaf(ctx, CGPointMake(-16, 482), 178, 126, -0.78, YES, nearDark, veinCol);
            EBDrawRainforestFrond(ctx, CGPointMake( 42, 520), 185, -1.24,  0.38, 12, 34, nearDark, nearLit);

            // Top-right & bottom-right crisp overhanging botanical sprigs
            EBDrawTropicalBroadLeaf(ctx, CGPointMake(790,  58), 168, 120,  2.66, YES, nearDark, veinCol);
            EBDrawRainforestFrond(ctx, CGPointMake(780,  24), 205,  2.70, -0.45, 13, 36, nearDark, nearLit);
            EBDrawTropicalBroadLeaf(ctx, CGPointMake(784, 486), 175, 124, -2.35, YES, nearDark, veinCol);
            EBDrawRainforestFrond(ctx, CGPointMake(718, 520), 182, -1.92, -0.38, 12, 34, nearDark, nearLit);
        }];
        if (img) { cache[@(lightPos)] = img; }
        return img;
    }
}

+ (UIImage *)windowGardenBackdropTextureForLightPos:(NSInteger)lightPos {
    return [self windowSkyLayerTextureForLightPos:lightPos];
}

+ (UIImage *)botanicalWallPrintTextureVariant:(NSInteger)variant {
    static NSMutableDictionary<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    @synchronized (cache) {
        UIImage *cached = cache[@(variant)];
        if (cached) { return cached; }

        const int w = 192, h = 240;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;

        for (int y = 0; y < h; ++y) {
            double v = (double)y / (double)(h - 1);
            for (int x = 0; x < w; ++x) {
                double u = (double)x / (double)(w - 1);
                double grain = EBFBM(u * 24.0, v * 28.0, 2) - 0.5;
                // Cream mat border + slightly recessed warm archival cotton plate
                BOOL inInner = (u > 0.14 && u < 0.86 && v > 0.11 && v < 0.87);
                double bevel = (fabs(u - 0.14) < 0.010 || fabs(u - 0.86) < 0.010 ||
                                fabs(v - 0.11) < 0.008 || fabs(v - 0.87) < 0.008) ? 0.90 : 1.0;

                double r = (inInner ? 0.945 : 0.915) + 0.018 * grain;
                double g = (inInner ? 0.928 : 0.896) + 0.018 * grain;
                double b = (inInner ? 0.885 : 0.855) + 0.015 * grain;
                r *= bevel; g *= bevel; b *= bevel;

                // Fine botanical hairline inner plate border
                BOOL innerRule = ((fabs(u - 0.175) < 0.005 || fabs(u - 0.825) < 0.005) && v >= 0.14 && v <= 0.84)
                              || ((fabs(v - 0.14) < 0.0045 || fabs(v - 0.84) < 0.0045) && u >= 0.175 && u <= 0.825);
                if (innerRule) {
                    r *= 0.86; g *= 0.85; b *= 0.81;
                }

                // Pressed herbarium botanical specimen illustration in center
                double cx = u - 0.50;
                double stemSway = (variant == 0 ? 0.035 * sin((v - 0.25) * 6.5) : 0.05 * sin((v - 0.25) * 4.8));
                double stemDist = fabs(cx - stemSway);
                double onStem = (v > 0.23 && v < 0.73) ? (1.0 - smoothstep_local(0.004, 0.011, stemDist)) : 0.0;
                double onLeaf = 0.0;

                if (variant == 0) {
                    // Delicate pressed fern frond pinnae
                    for (int k = 0; k < 8; ++k) {
                        double py = 0.30 + k * 0.048;
                        double span = 0.16 * (1.0 - (k / 9.2));
                        double side = (k % 2 == 0) ? 1.0 : -1.0;
                        double lx = 0.50 + 0.035 * sin((py - 0.25) * 6.5) + side * (span * 0.52);
                        double ly = py - 0.016;
                        double dx = (u - lx) * cos(side * 0.38) + (v - ly) * sin(side * 0.38);
                        double dy = -(u - lx) * sin(side * 0.38) + (v - ly) * cos(side * 0.38);
                        double d = hypot(dx / (span * 0.55), dy / 0.015);
                        onLeaf = fmax(onLeaf, 1.0 - smoothstep_local(0.75, 1.0, d));

                        double lx2 = 0.50 + 0.035 * sin((py - 0.25) * 6.5) - side * (span * 0.48);
                        double ly2 = py - 0.012;
                        double dx2 = (u - lx2) * cos(-side * 0.38) + (v - ly2) * sin(-side * 0.38);
                        double dy2 = -(u - lx2) * sin(-side * 0.38) + (v - ly2) * cos(-side * 0.38);
                        double d2 = hypot(dx2 / (span * 0.50), dy2 / 0.014);
                        onLeaf = fmax(onLeaf, 1.0 - smoothstep_local(0.75, 1.0, d2));
                    }
                } else {
                    // Botanical eucalyptus sprig with alternate oval leaves
                    for (int k = 0; k < 6; ++k) {
                        double py = 0.31 + k * 0.064;
                        double side = (k % 2 == 0) ? 1.0 : -1.0;
                        double rx = 0.056 * (1.0 - 0.07 * k);
                        double lx = 0.50 + 0.05 * sin((py - 0.25) * 4.8) + side * (rx * 0.85);
                        double ly = py - 0.022;
                        double dx = (u - lx) * cos(side * 0.52) + (v - ly) * sin(side * 0.52);
                        double dy = -(u - lx) * sin(side * 0.52) + (v - ly) * cos(side * 0.52);
                        double d = hypot(dx / rx, dy / 0.028);
                        onLeaf = fmax(onLeaf, 1.0 - smoothstep_local(0.78, 1.0, d));
                    }
                }

                // Muted archival botanical ink-green & sepia stem
                double inkMix = fmax(onStem * 0.85, onLeaf * 0.88);
                if (inkMix > 0.005) {
                    double ir = (onStem > onLeaf) ? 0.34 : 0.28 + 0.04 * grain;
                    double ig = (onStem > onLeaf) ? 0.30 : 0.40 + 0.04 * grain;
                    double ib = (onStem > onLeaf) ? 0.23 : 0.30 + 0.03 * grain;
                    r = r * (1.0 - inkMix) + ir * inkMix;
                    g = g * (1.0 - inkMix) + ig * inkMix;
                    b = b * (1.0 - inkMix) + ib * inkMix;
                }

                // Subtle Latin specimen typographic lines near bottom
                BOOL labelLine1 = (v > 0.770 && v < 0.778 && u > 0.36 && u < 0.64);
                BOOL labelLine2 = (v > 0.794 && v < 0.800 && u > 0.41 && u < 0.59);
                if (labelLine1 || labelLine2) {
                    r *= 0.68; g *= 0.66; b *= 0.62;
                }

                int idx = (y * w + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                p[idx + 3] = 255;
            }
        }
        UIImage *img = EBImageFromRGBA(p, w, h);
        if (img) { cache[@(variant)] = img; }
        return img;
    }
}

+ (UIImage *)shelfPortraitBackdropTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int w = 360, h = 440;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < h; ++y) {
            double ny = (double)y / (double)(h - 1);
            // Warm museum archival linen paper vertical gradient + soft studio radial glow behind bottle
            double baseR = 0.920 - 0.058 * ny;
            double baseG = 0.900 - 0.066 * ny;
            double baseB = 0.858 - 0.078 * ny;
            for (int x = 0; x < w; ++x) {
                double nx = (double)x / (double)(w - 1);
                double d = hypot((nx - 0.48) * 1.15, (ny - 0.44) * 0.95);
                double halo = exp(-d * d * 2.4) * 0.048;
                double paperGrain = (EBHash2(x, y) - 0.5) * 0.012;
                double r = baseR + halo + paperGrain;
                double g = baseG + halo * 0.98 + paperGrain;
                double b = baseB + halo * 0.90 + paperGrain;
                int idx = (y * w + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                p[idx + 3] = 255;
            }
        }
        cached = EBImageFromRGBA(p, w, h);
    });
    return cached;
}

+ (void)generateCorkMapsOutDiffuse:(UIImage *__strong *)outDiff outNormal:(UIImage *__strong *)outNorm {
    const int size = 256;
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
    NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
    uint8_t *p = (uint8_t *)rgba.mutableBytes;
    double *hts = (double *)hBuf.mutableBytes;

    for (int y = 0; y < size; ++y) {
        double v = (double)y / size;
        for (int x = 0; x < size; ++x) {
            double u = (double)x / size;
            // Turned Scandinavian pale beechwood stopper with subtle fine silky grain
            double grain = EBFBM(u * 4.0, v * 28.0, 3);
            double lathe = 0.5 + 0.5 * sin(v * 52.0 + grain * 2.5);
            double micro = EBFBM(u * 32.0, v * 32.0, 2);
            double hVal = grain * 0.55 + lathe * 0.25 + micro * 0.20;
            double r = 0.79 + 0.08 * grain + 0.025 * lathe;
            double g = 0.68 + 0.08 * grain + 0.022 * lathe;
            double b = 0.53 + 0.07 * grain + 0.018 * lathe;
            hts[y * size + x] = hVal;
            int idx = (y * size + x) * 4;
            p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
            p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
            p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
            p[idx + 3] = 255;
        }
    }
    *outDiff = EBImageFromRGBA(p, size, size);
    *outNorm = EBNormalImageFromHeight(hts, size, size, 0.9);
}

+ (NSArray<UIImage *> *)cachedCorkMaps {
    static NSArray<UIImage *> *pair;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil;
        [self generateCorkMapsOutDiffuse:&d outNormal:&n];
        pair = @[d ?: [UIImage new], n ?: [UIImage new]];
    });
    return pair;
}

+ (UIImage *)corkDiffuseTexture {
    return [self cachedCorkMaps][0];
}

+ (UIImage *)corkNormalTexture {
    return [self cachedCorkMaps][1];
}

+ (UIImage *)volcanicRockNormalTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 256;
        NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
        double *hts = (double *)hBuf.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double v = (double)y / (size - 1);
            for (int x = 0; x < size; ++x) {
                double u = (double)x / (size - 1);
                // Vesicular pitted scoria / pumice micro-pores
                double macro = EBFBM(u * 10.0, v * 10.0, 3);
                double pD = 0.0;
                EBVoronoiCell2D(u * 24.0, v * 24.0, 24, &pD, NULL, NULL);
                double pit = (pD < 0.26) ? (1.0 - pD / 0.26) : 0.0;
                double micro = EBFBM(u * 48.0, v * 48.0, 2);
                hts[y * size + x] = macro * 0.45 + micro * 0.25 - pit * 0.65;
            }
        }
        cached = EBNormalImageFromHeight(hts, size, size, 3.2);
    });
    return cached;
}

+ (void)generateMossMapsOutDiffuse:(UIImage *__strong *)outDiff outNormal:(UIImage *__strong *)outNorm {
    const int size = 256;
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
    NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
    uint8_t *p = (uint8_t *)rgba.mutableBytes;
    double *hts = (double *)hBuf.mutableBytes;

    for (int y = 0; y < size; ++y) {
        double v = (double)y / (double)size;
        for (int x = 0; x < size; ++x) {
            double u = (double)x / (double)size;
            // High-res 512x512 fine velvet bryophyte micro-rosettes + organic cushion undulation
            double clump = EBPeriodicFBM(u, v, 8, 8, 3);
            double tuft = EBPeriodicFBM(u + 0.19, v + 0.37, 26, 26, 3);
            double micro = EBPeriodicFBM(u + 0.61, v + 0.13, 72, 72, 2);
            double d1 = 0.0, d2 = 0.0, tone1 = 0.5;
            EBVoronoiCell2D(u * 44.0, v * 44.0, 44, &d1, &d2, &tone1);
            double d3 = 0.0, d4 = 0.0, tone2 = 0.5;
            EBVoronoiCell2D(u * 64.0 + 4.3, v * 64.0 + 7.1, 64, &d3, &d4, &tone2);

            double rosette = smoothstep_local(0.015, 0.16, d2 - d1) * 0.60
                           + smoothstep_local(0.015, 0.16, d4 - d3) * 0.40;
            double rosetteH = (0.36 * clump + 0.34 * tuft + 0.30 * micro) * (0.32 + 0.68 * rosette);
            double tipMask = smoothstep_local(0.52, 0.85, rosetteH);
            double deepShadow = 1.0 - smoothstep_local(0.0, 0.25, rosetteH);
            double tone = 0.5 * tone1 + 0.5 * tone2;

            // Rich damp forest crevices -> emerald-olive midtones -> warm golden-chartreuse tips
            double r = 0.15 * (1.0 - 0.66 * deepShadow) + 0.15 * tipMask + 0.03 * tone * rosette;
            double g = 0.29 * (1.0 - 0.62 * deepShadow) + 0.16 * tipMask + 0.04 * tone * rosette;
            double b = 0.08 * (1.0 - 0.65 * deepShadow) + 0.05 * tipMask;

            if (deepShadow > 0.45) {
                r = r * (1.0 - deepShadow) + 0.05 * deepShadow;
                g = g * (1.0 - deepShadow) + 0.11 * deepShadow;
                b = b * (1.0 - deepShadow) + 0.03 * deepShadow;
            }

            hts[y * size + x] = rosetteH;
            int idx = (y * size + x) * 4;
            p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
            p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
            p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
            p[idx + 3] = 255;
        }
    }
    *outDiff = EBImageFromRGBA(p, size, size);
    *outNorm = EBNormalImageFromHeight(hts, size, size, 3.0);
}

+ (NSArray<UIImage *> *)cachedMossMaps {
    static NSArray<UIImage *> *maps;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil;
        [self generateMossMapsOutDiffuse:&d outNormal:&n];
        maps = @[d ?: [UIImage new], n ?: [UIImage new]];
    });
    return maps;
}

+ (UIImage *)mossDiffuseTexture {
    return [self cachedMossMaps][0];
}

+ (UIImage *)mossNormalTexture {
    return [self cachedMossMaps][1];
}

+ (void)generateSeiryuRockMapsOutDiffuse:(UIImage *__strong *)outDiff outNormal:(UIImage *__strong *)outNorm {
    const int size = 256;
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
    NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
    uint8_t *p = (uint8_t *)rgba.mutableBytes;
    double *hts = (double *)hBuf.mutableBytes;

    for (int y = 0; y < size; ++y) {
        double v = (double)y / (double)size;
        for (int x = 0; x < size; ++x) {
            double u = (double)x / (double)size;
            // Authentic mineral rock texture: anisotropic warped FBM cleavage + fine basalt speckle + irregular quartz veins (zero Voronoi polygons)
            double warpX = (EBPeriodicFBM(u, v, 3, 3, 3) - 0.5) * 0.24;
            double warpY = (EBPeriodicFBM(u + 0.43, v + 0.29, 3, 3, 3) - 0.5) * 0.24;
            double strata = EBPeriodicFBM(u + warpX, v * 1.4 + warpY, 5, 8, 4);
            double ridge = EBPeriodicFBM(u + 0.17 + warpY * 0.5, v + 0.63, 14, 10, 4);
            double speckle = EBPeriodicFBM(u + 0.73, v + 0.19, 36, 36, 3);
            double microGrit = EBPeriodicFBM(u + 0.31, v + 0.89, 64, 64, 2);

            // Irregular warped micro-fissure crease (thin, subtle, non-repeating)
            double crevField = fabs(EBPeriodicFBM(u * 1.2 + warpX, v * 1.1 + warpY, 4, 4, 3) - 0.48);
            double fissure = 1.0 - smoothstep_local(0.0, 0.022, crevField);

            // Delicate branching calcite quartz hairlines
            double veinNoiseA = fabs(EBPeriodicFBM(u * 1.1 + warpX * 0.7, v * 1.5 - warpY * 0.6, 3, 3, 3) - 0.52);
            double veinNoiseB = fabs(EBPeriodicFBM(u * 2.1 + 0.31, v * 1.7 + 0.71 + ridge * 0.18, 5, 5, 2) - 0.50);
            double vein = fmax((1.0 - smoothstep_local(0.0, 0.013, veinNoiseA)) * 0.75,
                               (1.0 - smoothstep_local(0.0, 0.010, veinNoiseB)) * 0.55);

            double hVal = strata * 0.44 + ridge * 0.30 + speckle * 0.16 + microGrit * 0.10 - fissure * 0.28 + vein * 0.04;
            double base = 0.21 + 0.12 * strata + 0.08 * ridge + 0.06 * speckle - 0.07 * fissure;
            double r = base * 0.97 + vein * 0.22;
            double g = base * 0.99 + vein * 0.22;
            double b = base * 1.02 + vein * 0.21;

            hts[y * size + x] = hVal;
            int idx = (y * size + x) * 4;
            p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
            p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
            p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
            p[idx + 3] = 255;
        }
    }
    *outDiff = EBImageFromRGBA(p, size, size);
    *outNorm = EBNormalImageFromHeight(hts, size, size, 2.8);
}

+ (NSArray<UIImage *> *)cachedSeiryuRockMaps {
    static NSArray<UIImage *> *maps;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil;
        [self generateSeiryuRockMapsOutDiffuse:&d outNormal:&n];
        maps = @[d ?: [UIImage new], n ?: [UIImage new]];
    });
    return maps;
}

+ (UIImage *)seiryuRockDiffuseTexture {
    return [self cachedSeiryuRockMaps][0];
}

+ (UIImage *)seiryuRockNormalTexture {
    return [self cachedSeiryuRockMaps][1];
}

+ (void)generateDriftwoodBarkMapsOutDiffuse:(UIImage *__strong *)outDiff outNormal:(UIImage *__strong *)outNorm {
    const int size = 256;
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
    NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
    uint8_t *p = (uint8_t *)rgba.mutableBytes;
    double *hts = (double *)hBuf.mutableBytes;

    for (int y = 0; y < size; ++y) {
        double v = (double)y / (double)size;
        for (int x = 0; x < size; ++x) {
            double u = (double)x / (double)size;
            // Longitudinal fibrous weathered bogwood / spiderwood bark furrows + subtle knot whorls
            double grainWarp = EBPeriodicFBM(u, v, 4, 3, 3) * 0.22;
            double furrow = EBPeriodicFBM(u + grainWarp * 0.35, v * 0.25, 16, 4, 4);
            double fiber = EBPeriodicFBM(u + 0.13, v + 0.41, 40, 8, 3);
            double knot = EBPeriodicFBM(u + 0.57, v + 0.73, 6, 6, 2);
            double splitMask = smoothstep_local(0.28, 0.42, 1.0 - furrow) * smoothstep_local(0.45, 0.72, fiber);

            double hVal = furrow * 0.56 + fiber * 0.30 + knot * 0.14 - splitMask * 0.35;
            double shade = 0.20 + 0.36 * furrow + 0.14 * fiber - 0.14 * splitMask;
            double r = shade * 1.16;
            double g = shade * 0.86;
            double b = shade * 0.58;

            hts[y * size + x] = hVal;
            int idx = (y * size + x) * 4;
            p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
            p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
            p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
            p[idx + 3] = 255;
        }
    }
    *outDiff = EBImageFromRGBA(p, size, size);
    *outNorm = EBNormalImageFromHeight(hts, size, size, 3.4);
}

+ (NSArray<UIImage *> *)cachedDriftwoodBarkMaps {
    static NSArray<UIImage *> *maps;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil;
        [self generateDriftwoodBarkMapsOutDiffuse:&d outNormal:&n];
        maps = @[d ?: [UIImage new], n ?: [UIImage new]];
    });
    return maps;
}

+ (UIImage *)driftwoodBarkDiffuseTexture {
    return [self cachedDriftwoodBarkMaps][0];
}

+ (UIImage *)driftwoodBarkNormalTexture {
    return [self cachedDriftwoodBarkMaps][1];
}

+ (UIImage *)contactShadowTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Pure Multiply-blended soft grounding shadow map: pure white (1.0) at outer boundary -> dark warm-umber core.
        // Multiply mode guarantees zero pale/bright halo artifact while grounding the vessel cleanly onto oak wood.
        const int size = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double ny = ((double)y / (size - 1)) * 2.0 - 1.0;
            for (int x = 0; x < size; ++x) {
                double nx = ((double)x / (size - 1)) * 2.0 - 1.0;
                double r = hypot(nx, ny);
                // Core ambient occlusion beneath glass footprint (r ~ 0.0..0.68) + crisp contact lip + soft penumbra
                double coreDark = 0.44 * (1.0 - smoothstep_local(0.52, 0.86, r));
                double rimOcclusion = 0.28 * exp(-pow((r - 0.66) / 0.13, 2.0));
                // Soft directional cast shadow tail toward front-right (away from rear-left window)
                double dirDist = hypot((nx - 0.16) * 0.88, (ny - 0.12) * 0.96);
                double dirDark = 0.24 * (1.0 - smoothstep_local(0.36, 0.90, dirDist));
                // Strict edge fade to 0.0 before r = 0.98 so quad edges are completely invisible
                double edgeGuard = 1.0 - smoothstep_local(0.84, 0.98, r);
                double dark = EBClamp01((fmax(coreDark, coreDark * 0.74 + rimOcclusion) + dirDark * 0.82) * edgeGuard);
                dark = fmin(0.54, dark);

                // Warm neutral shadow tint (slightly cooler blue drop -> warm wood stays rich, never muddy gray)
                double sr = EBClamp01(1.0 - dark * 0.90);
                double sg = EBClamp01(1.0 - dark * 0.95);
                double sb = EBClamp01(1.0 - dark * 1.02);

                int idx = (y * size + x) * 4;
                p[idx + 0] = (uint8_t)(sr * 255.0);
                p[idx + 1] = (uint8_t)(sg * 255.0);
                p[idx + 2] = (uint8_t)(sb * 255.0);
                p[idx + 3] = 255;
            }
        }
        cached = EBImageFromRGBA(p, size, size);
    });
    return cached;
}

+ (UIImage *)stoneDiffuseTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 128;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < size; ++y) {
            for (int x = 0; x < size; ++x) {
                double n = EBFBM(x / 18.0, y / 18.0, 3);
                double base = 0.24 + 0.16 * n;
                int idx = (y * size + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(base * 0.98) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(base * 0.96) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(base * 0.94) * 255.0);
                p[idx + 3] = 255;
            }
        }
        cached = EBImageFromRGBA(p, size, size);
    });
    return cached;
}

+ (UIImage *)linenCoasterTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double ny = ((double)y / (size - 1)) * 2.0 - 1.0;
            for (int x = 0; x < size; ++x) {
                double nx = ((double)x / (size - 1)) * 2.0 - 1.0;
                double rDist = hypot(nx, ny);
                double warp = sin(x * 1.15) * 0.5 + 0.5;
                double weft = sin(y * 1.15) * 0.5 + 0.5;
                double weave = 0.88 + 0.12 * ((x + y) % 2 == 0 ? warp : weft);
                double fleck = EBFBM(nx * 14.0 + 3.1, ny * 14.0 + 7.4, 2);
                double stitch = exp(-pow((rDist - 0.88) * 32.0, 2.0));
                double outerEdge = smoothstep_local(0.92, 0.99, rDist);

                double baseR = (0.76 + 0.08 * fleck) * weave;
                double baseG = (0.70 + 0.07 * fleck) * weave;
                double baseB = (0.59 + 0.06 * fleck) * weave;
                // Warm stitched cream thread ring near outer rim
                double cr = baseR * (1.0 - 0.30 * outerEdge) + 0.18 * stitch;
                double cg = baseG * (1.0 - 0.30 * outerEdge) + 0.17 * stitch;
                double cb = baseB * (1.0 - 0.30 * outerEdge) + 0.15 * stitch;

                int idx = (y * size + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(cr) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(cg) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(cb) * 255.0);
                p[idx + 3] = 255;
            }
        }
        cached = EBImageFromRGBA(p, size, size);
    });
    return cached;
}

+ (UIImage *)dappledSunGoboTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double ny = ((double)y / (size - 1)) * 2.0 - 1.0;
            for (int x = 0; x < size; ++x) {
                double nx = ((double)x / (size - 1)) * 2.0 - 1.0;
                // Angled soft window-pane & gentle leaf-shadow dapple
                double uRot = nx * 0.82 - ny * 0.57;
                double vRot = nx * 0.57 + ny * 0.82;
                double pane1 = smoothstep_local(0.06, 0.16, fabs(uRot));
                double pane2 = smoothstep_local(0.06, 0.16, fabs(vRot));
                double radial = smoothstep_local(0.0, 0.85, EBClamp01(1.0 - hypot(nx * 0.96, ny * 1.12)));
                double foliageDapple = 0.72 + 0.28 * sin(uRot * 11.0 + vRot * 6.0) * cos(vRot * 9.0);
                double intensity = pow(radial, 1.8) * pane1 * pane2 * foliageDapple;

                int idx = (y * size + x) * 4;
                double a = EBClamp01(intensity * 0.22);
                p[idx + 0] = (uint8_t)(255.0 * a);
                p[idx + 1] = (uint8_t)(244.0 * a);
                p[idx + 2] = (uint8_t)(214.0 * a);
                p[idx + 3] = (uint8_t)(255.0 * a);
            }
        }
        cached = EBImageFromRGBA(p, size, size);
    });
    return cached;
}

+ (UIImage *)woodlandEnvironmentTextureForLightPos:(NSInteger)lightPos {
    static NSMutableDictionary<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    @synchronized (cache) {
        UIImage *cached = cache[@(lightPos)];
        if (cached) { return cached; }

        // Unified Concept C IBL HDRI: matches the recessed skylight well + 360° misty Kyoto woodland
        // panorama + warm smoked-walnut workbench bounce so bottle glass reflections & room feel 100% one world!
        const int w = 512, h = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;

        BOOL isLamp = (lightPos == 0);
        BOOL isDirect = (lightPos == 2);
        BOOL isShaded = (lightPos == 3);

        for (int y = 0; y < h; ++y) {
            double v = (double)y / (double)(h - 1);
            for (int x = 0; x < w; ++x) {
                double u = (double)x / (double)(w - 1);

                // Overhead rectangular skylight glow + dark timber rafters around zenith
                double skylight = (1.0 - smoothstep_local(0.05, 0.22, v)) * (isLamp ? 0.28 : (isDirect ? 0.92 : (isShaded ? 0.62 : 0.78)));
                // Timber roof band (v ~ 0.18..0.34): warm muted walnut ceiling reflection
                double roofBand = smoothstep_local(0.14, 0.24, v) * (1.0 - smoothstep_local(0.30, 0.40, v));
                // 360° woodland glazing horizon band (v ~ 0.34..0.66): luminous misty forest canopy + 3 glass window bays
                double winBand = smoothstep_local(0.30, 0.42, v) * (1.0 - smoothstep_local(0.62, 0.74, v));
                double baySoftbox = 0.68 + 0.32 * (0.5 + 0.5 * cos((u - 0.5) * M_PI * 6.0));
                double valleyGlow = exp(-pow((u - 0.50) * 4.5, 2.0)) * exp(-pow((v - 0.42) * 5.2, 2.0)) * (isLamp ? 0.16 : 0.42);
                // Lower smoked-walnut workbench & honed slate floor bounce (v > 0.66)
                double floorBounce = smoothstep_local(0.64, 0.84, v);

                double skyR = isLamp ? 0.40 : (isDirect ? 1.00 : (isShaded ? 0.82 : 0.94));
                double skyG = isLamp ? 0.52 : (isDirect ? 0.96 : (isShaded ? 0.88 : 0.96));
                double skyB = isLamp ? 0.72 : (isDirect ? 0.86 : (isShaded ? 0.92 : 0.95));

                double forR = isLamp ? 0.14 : (isDirect ? 0.44 : (isShaded ? 0.32 : 0.36));
                double forG = isLamp ? 0.22 : (isDirect ? 0.54 : (isShaded ? 0.44 : 0.48));
                double forB = isLamp ? 0.30 : (isDirect ? 0.36 : (isShaded ? 0.40 : 0.38));

                // Warm desk lamp bounce highlight in upper-right when GrowLamp is active
                double lampGlow = 0.0;
                if (isLamp) {
                    double duL = fabs(u - 0.58);
                    if (duL > 0.5) { duL = 1.0 - duL; }
                    double dL = hypot(duL * 7.5, (v - 0.28) * 5.5);
                    lampGlow = exp(-dL * dL) * 0.68;
                }

                double r = 0.18 + skylight * skyR + roofBand * 0.26 + winBand * baySoftbox * forR + valleyGlow * skyR + floorBounce * 0.24 + lampGlow * 1.05;
                double g = 0.18 + skylight * skyG + roofBand * 0.19 + winBand * baySoftbox * forG + valleyGlow * skyG + floorBounce * 0.20 + lampGlow * 0.88;
                double b = 0.18 + skylight * skyB + roofBand * 0.14 + winBand * baySoftbox * forB + valleyGlow * skyB + floorBounce * 0.16 + lampGlow * 0.62;

                int idx = (y * w + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
                p[idx + 3] = 255;
            }
        }
        UIImage *img = EBImageFromRGBA(p, w, h);
        if (img) { cache[@(lightPos)] = img; }
        return img;
    }
}

+ (UIImage *)indoorEnvironmentTexture {
    return [self woodlandEnvironmentTextureForLightPos:1];
}

static double smoothstep_local(double e0, double e1, double x) {
    double t = EBClamp01((x - e0) / (e1 - e0));
    return t * t * (3.0 - 2.0 * t);
}

@end
