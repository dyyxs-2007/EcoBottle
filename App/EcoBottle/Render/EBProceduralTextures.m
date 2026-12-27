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

            // Calm, matte Scandinavian pale white-oak (reduced stripe contrast so bottle & flora lead)
            double shade = (0.945 + 0.055 * fiberMix + 0.025 * rayGlow - vesselDark * 0.55) * plankTone;
            shade *= (1.0 - hairlineSeam * 0.45);

            double r = 0.785 * shade;
            double g = 0.708 * shade;
            double b = 0.602 * shade;

            double rough = 0.62 + 0.12 * (1.0 - fineFiber) + 0.06 * vesselDark + hairlineSeam * 0.35;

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
    *outNorm = EBNormalImageFromHeight(hts, size, size, 0.45);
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

+ (UIImage *)studioPlasterWallTexture {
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
                // Bright luminous warm sunlit limewash plaster
                double cloud = EBPeriodicFBM(u, v, 3, 3, 3);
                double trowel = EBPeriodicFBM(u + 0.37, v + 0.61, 8, 5, 3);
                double sweep = EBPeriodicFBM(u * 1.4 + 0.19, v * 0.7 + 0.73, 4, 2, 2);
                double sand = EBPeriodicNoise(u * 72.0, v * 72.0, 72, 72);
                double shade = 0.89 + 0.09 * cloud + 0.04 * trowel + 0.03 * (sweep - 0.5) + 0.02 * (sand - 0.5);
                double r = 0.948 * shade;
                double g = 0.928 * shade;
                double b = 0.892 * shade;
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

        const int w = 384, h = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;

        // EBLightPosition: 0=GrowLamp, 1=WindowIndirect, 2=WindowDirect, 3=Shaded
        BOOL isLamp = (lightPos == 0);
        BOOL isDirect = (lightPos == 2);
        BOOL isShaded = (lightPos == 3);

        for (int y = 0; y < h; ++y) {
            double v = (double)y / (double)(h - 1); // 0 = top sky, 1 = bottom horizon
            for (int x = 0; x < w; ++x) {
                double u = (double)x / (double)(w - 1);
                double cloud = EBFBM(u * 3.4 + 0.7, v * 2.5 + 0.2, 4);
                double cloudSoft = smoothstep_local(0.46, 0.80, cloud) * (1.0 - smoothstep_local(0.42, 0.74, v));
                double horiz = smoothstep_local(0.08, 0.68, v);
                double sunDist = hypot((u - 0.28) * 1.4, (v - 0.24) * 1.2);
                double sunGlow = exp(-sunDist * sunDist * 3.6);

                double r, g, b;
                if (isLamp) {
                    // Serene conservatory twilight dusk: deep slate-cerulean zenith -> warm muted mauve-amber horizon
                    r = (0.24 + 0.30 * horiz) + 0.06 * cloudSoft;
                    g = (0.33 + 0.16 * horiz) + 0.05 * cloudSoft;
                    b = (0.50 - 0.03 * horiz) + 0.04 * cloudSoft;
                } else if (isDirect) {
                    // Radiant sunlit garden sky: crisp sky blue -> luminous golden-apricot horizon + sun bloom
                    r = (0.60 + 0.36 * horiz) + 0.12 * sunGlow + 0.06 * cloudSoft;
                    g = (0.78 + 0.16 * horiz) + 0.09 * sunGlow + 0.06 * cloudSoft;
                    b = (0.94 - 0.14 * horiz) + 0.03 * sunGlow + 0.04 * cloudSoft;
                } else if (isShaded) {
                    // Soft misty overcast morning sky: cool silver-blue -> pale milky mist
                    r = (0.68 + 0.16 * horiz) + 0.04 * cloudSoft;
                    g = (0.74 + 0.13 * horiz) + 0.04 * cloudSoft;
                    b = (0.81 + 0.07 * horiz) + 0.03 * cloudSoft;
                } else {
                    // WindowIndirect: fresh bright powder-blue daylight sky -> warm airy cream horizon
                    r = (0.60 + 0.33 * horiz) + 0.07 * sunGlow + 0.07 * cloudSoft;
                    g = (0.78 + 0.16 * horiz) + 0.06 * sunGlow + 0.07 * cloudSoft;
                    b = (0.93 - 0.05 * horiz) + 0.02 * sunGlow + 0.05 * cloudSoft;
                }

                // Distant misty garden ridge along lower 28% with heavy atmospheric aerial perspective
                double ridgeH = 0.70 + 0.06 * sin(u * 5.2 + 0.8) + 0.045 * (EBFBM(u * 4.0 + 3.1, 1.2, 3) - 0.5);
                double ridgeMask = smoothstep_local(ridgeH - 0.04, ridgeH + 0.05, v);
                double hr = isLamp ? 0.22 : (isShaded ? 0.54 : (isDirect ? 0.58 : 0.52));
                double hg = isLamp ? 0.28 : (isShaded ? 0.60 : (isDirect ? 0.68 : 0.64));
                double hb = isLamp ? 0.34 : (isShaded ? 0.58 : (isDirect ? 0.52 : 0.56));
                r = r * (1.0 - ridgeMask) + hr * ridgeMask;
                g = g * (1.0 - ridgeMask) + hg * ridgeMask;
                b = b * (1.0 - ridgeMask) + hb * ridgeMask;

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

+ (UIImage *)windowMidFoliageLayerTextureForLightPos:(NSInteger)lightPos {
    static NSMutableDictionary<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    @synchronized (cache) {
        UIImage *cached = cache[@(lightPos)];
        if (cached) { return cached; }

        const int w = 384, h = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;

        BOOL isLamp = (lightPos == 0);
        BOOL isDirect = (lightPos == 2);
        BOOL isShaded = (lightPos == 3);

        // Organic garden tree crowns & hedges framing left, right, and lower courtyard while keeping bright sky open above!
        struct CrownBlob { double cx, cy, rx, ry, sun; };
        static const struct CrownBlob blobs[] = {
            {0.10, 0.56, 0.24, 0.30, 0.85},
            {0.24, 0.68, 0.22, 0.26, 0.72},
            {0.44, 0.82, 0.26, 0.24, 0.90},
            {0.68, 0.74, 0.24, 0.26, 0.78},
            {0.88, 0.58, 0.25, 0.32, 0.82},
            {0.05, 0.26, 0.17, 0.22, 0.92},
            {0.93, 0.28, 0.16, 0.20, 0.84},
            {0.54, 0.94, 0.55, 0.20, 0.55},
        };
        static const int blobCount = (int)(sizeof(blobs) / sizeof(blobs[0]));

        // Golden sun-dapple bokeh circles filtering through foliage gaps
        static const double bokehs[5][3] = {
            {0.20, 0.58, 0.075},
            {0.35, 0.74, 0.065},
            {0.62, 0.69, 0.080},
            {0.78, 0.55, 0.070},
            {0.48, 0.81, 0.055},
        };

        for (int y = 0; y < h; ++y) {
            double v = (double)y / (double)(h - 1);
            for (int x = 0; x < w; ++x) {
                double u = (double)x / (double)(w - 1);
                double leafNoise = EBFBM(u * 10.5 + 1.4, v * 8.5 + 2.3, 4);
                double fineLeaf = EBFBM(u * 24.0 + 4.2, v * 20.0 + 1.1, 2);

                double density = 0.0;
                double sunLit = 0.0;
                for (int i = 0; i < blobCount; ++i) {
                    double dx = (u - blobs[i].cx) / blobs[i].rx;
                    double dy = (v - blobs[i].cy) / blobs[i].ry;
                    double dist = hypot(dx, dy) + (leafNoise - 0.5) * 0.42;
                    double m = 1.0 - smoothstep_local(0.62, 1.06, dist);
                    if (m > density) {
                        density = m;
                        // Top-left rim of each crown catches sunlit chartreuse highlight
                        double crownTop = EBClamp01(0.5 - dy * 0.48 - dx * 0.22);
                        sunLit = blobs[i].sun * crownTop;
                    }
                }

                // Subtle leaf-gap perforations near crown fringes so light filters naturally
                double gapCut = smoothstep_local(0.20, 0.58, leafNoise * 0.7 + fineLeaf * 0.3);
                double alpha = EBClamp01(density * (0.65 + 0.50 * gapCut));
                if (v > 0.86) { alpha = fmax(alpha, smoothstep_local(0.86, 0.96, v)); }

                double bokehGlow = 0.0;
                for (int b = 0; b < 5; ++b) {
                    double bd = hypot((u - bokehs[b][0]) * 1.45, (v - bokehs[b][1]));
                    double disc = 1.0 - smoothstep_local(bokehs[b][2] * 0.35, bokehs[b][2], bd);
                    bokehGlow = fmax(bokehGlow, disc);
                }

                double r, g, b;
                if (isLamp) {
                    r = 0.16 + 0.09 * sunLit + 0.08 * fineLeaf + 0.12 * bokehGlow;
                    g = 0.22 + 0.11 * sunLit + 0.09 * fineLeaf + 0.09 * bokehGlow;
                    b = 0.26 + 0.07 * sunLit + 0.06 * fineLeaf + 0.04 * bokehGlow;
                } else if (isDirect) {
                    r = 0.24 + 0.30 * sunLit + 0.10 * fineLeaf + 0.28 * bokehGlow;
                    g = 0.42 + 0.28 * sunLit + 0.11 * fineLeaf + 0.24 * bokehGlow;
                    b = 0.20 + 0.12 * sunLit + 0.06 * fineLeaf + 0.10 * bokehGlow;
                } else if (isShaded) {
                    r = 0.24 + 0.14 * sunLit + 0.07 * fineLeaf;
                    g = 0.36 + 0.16 * sunLit + 0.08 * fineLeaf;
                    b = 0.30 + 0.11 * sunLit + 0.06 * fineLeaf;
                } else {
                    // WindowIndirect: fresh airy sunlit eucalyptus & garden olive green + cream sun dapple
                    r = 0.22 + 0.24 * sunLit + 0.09 * fineLeaf + 0.20 * bokehGlow;
                    g = 0.41 + 0.24 * sunLit + 0.10 * fineLeaf + 0.20 * bokehGlow;
                    b = 0.25 + 0.12 * sunLit + 0.06 * fineLeaf + 0.09 * bokehGlow;
                }

                // Premultiplied RGBA output
                double aOut = EBClamp01(alpha * 0.94);
                int idx = (y * w + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * aOut * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * aOut * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * aOut * 255.0);
                p[idx + 3] = (uint8_t)(aOut * 255.0);
            }
        }
        UIImage *img = EBImageFromRGBA(p, w, h);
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

        const int w = 384, h = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;

        BOOL isLamp = (lightPos == 0);
        BOOL isDirect = (lightPos == 2);

        // Delicate botanical sprigs framing top-left, top-right, and lower sill edges outside the window glass
        struct SprigLeaf { double cx, cy, rx, ry, ang; };
        static const struct SprigLeaf leaves[] = {
            // Top-left drooping ivy/eucalyptus spray
            {0.08, 0.10, 0.075, 0.038,  0.55},
            {0.15, 0.17, 0.068, 0.034,  0.35},
            {0.11, 0.25, 0.062, 0.032,  0.72},
            {0.21, 0.08, 0.064, 0.032,  0.18},
            // Top-right soft vine tendril
            {0.90, 0.12, 0.072, 0.035, -0.52},
            {0.83, 0.19, 0.060, 0.030, -0.34},
            // Bottom-left & bottom-right sill fern silhouettes
            {0.12, 0.88, 0.100, 0.042, -0.62},
            {0.22, 0.93, 0.095, 0.038, -0.38},
            {0.84, 0.90, 0.105, 0.042,  0.58},
            {0.75, 0.95, 0.090, 0.036,  0.34},
        };
        static const int leafCount = (int)(sizeof(leaves) / sizeof(leaves[0]));

        for (int y = 0; y < h; ++y) {
            double v = (double)y / (double)(h - 1);
            for (int x = 0; x < w; ++x) {
                double u = (double)x / (double)(w - 1);
                double n = EBFBM(u * 14.0 + 2.1, v * 14.0 + 0.9, 3);
                double alpha = 0.0;
                double rimLight = 0.0;

                for (int i = 0; i < leafCount; ++i) {
                    double dx = u - leaves[i].cx;
                    double dy = v - leaves[i].cy;
                    double ca = cos(leaves[i].ang), sa = sin(leaves[i].ang);
                    double lx = (dx * ca + dy * sa) / leaves[i].rx;
                    double ly = (-dx * sa + dy * ca) / leaves[i].ry;
                    double d = hypot(lx, ly) + (n - 0.5) * 0.16;
                    double m = 1.0 - smoothstep_local(0.72, 1.04, d);
                    if (m > alpha) {
                        alpha = m;
                        rimLight = smoothstep_local(0.42, 0.92, d);
                    }
                }

                // Translucent backlit leaf edge glow
                double r = isLamp ? (0.11 + 0.05 * rimLight) : (isDirect ? (0.20 + 0.24 * rimLight) : (0.16 + 0.16 * rimLight));
                double g = isLamp ? (0.17 + 0.06 * rimLight) : (isDirect ? (0.36 + 0.28 * rimLight) : (0.31 + 0.22 * rimLight));
                double b = isLamp ? (0.19 + 0.05 * rimLight) : (isDirect ? (0.15 + 0.10 * rimLight) : (0.18 + 0.10 * rimLight));

                double aOut = EBClamp01(alpha * 0.84);
                int idx = (y * w + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(r) * aOut * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(g) * aOut * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(b) * aOut * 255.0);
                p[idx + 3] = (uint8_t)(aOut * 255.0);
            }
        }
        UIImage *img = EBImageFromRGBA(p, w, h);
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

+ (UIImage *)indoorEnvironmentTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int w = 512, h = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(w * h * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < h; ++y) {
            double v = (double)y / (double)(h - 1);
            for (int x = 0; x < w; ++x) {
                double u = (double)x / (double)(w - 1);
                // Smooth studio conservatory HDRI: feathered vertical window softbox + soft sky rim + warm oak bounce (zero hard edges or pinpoint spikes)
                double ambientWall = 0.36 + 0.18 * (1.0 - v);
                double oakBounce = (v > 0.58) ? pow((v - 0.58) / 0.42, 1.35) * 0.22 : 0.0;
                // Tall feathered sunlit window softbox on left (u = 0.22) with gently blurred timber mullions
                double s1x = 1.0 - smoothstep_local(0.032, 0.095, fabs(u - 0.22));
                double s1y = smoothstep_local(0.06, 0.18, v) * (1.0 - smoothstep_local(0.62, 0.78, v));
                double mullionV = 0.48 + 0.52 * smoothstep_local(0.004, 0.016, fabs(u - 0.22));
                double mullionH = 0.52 + 0.48 * smoothstep_local(0.008, 0.026, fabs(v - 0.40));
                double box1 = s1x * s1y * mullionV * mullionH * 0.88;
                // Soft cool vertical skylight rim strip on opposite side (u = 0.74)
                double s2x = 1.0 - smoothstep_local(0.016, 0.056, fabs(u - 0.74));
                double s2y = smoothstep_local(0.10, 0.22, v) * (1.0 - smoothstep_local(0.60, 0.76, v));
                double box2 = s2x * s2y * 0.54;
                // Gentle broad horizon glow (never a harsh razor line)
                double horizBand = exp(-pow((v - 0.48) * 7.5, 2.0)) * 0.24;
                // Soft overhead conservatory skylight diffusion
                double topFill = (1.0 - smoothstep_local(0.04, 0.24, v)) * 0.34;

                double r = ambientWall * 1.00 + oakBounce * 1.15 + box1 * 1.00 + box2 * 0.90 + horizBand * 1.00 + topFill * 0.98;
                double g = ambientWall * 1.00 + oakBounce * 0.96 + box1 * 0.98 + box2 * 0.95 + horizBand * 0.99 + topFill * 0.99;
                double b = ambientWall * 1.01 + oakBounce * 0.75 + box1 * 0.92 + box2 * 1.02 + horizBand * 1.01 + topFill * 1.02;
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

static double smoothstep_local(double e0, double e1, double x) {
    double t = EBClamp01((x - e0) / (e1 - e0));
    return t * t * (3.0 - 2.0 * t);
}

@end
