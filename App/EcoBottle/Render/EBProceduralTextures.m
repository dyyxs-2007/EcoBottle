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

        const int size = 256;
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 1.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();

        UIColor *baseCol = [UIColor colorWithRed:0.14 green:0.40 blue:0.16 alpha:1.0];
        UIColor *tipCol = [UIColor colorWithRed:0.28 green:0.59 blue:0.24 alpha:1.0];
        UIColor *veinCol = [UIColor colorWithRed:0.78 green:0.88 blue:0.72 alpha:0.62];
        if (speciesCode == 0) {
            // Fittonia nerve plant: velvety deep forest green + delicate branching blush-ivory reticulated veins
            baseCol = [UIColor colorWithRed:0.10 green:0.32 blue:0.14 alpha:1.0];
            tipCol = [UIColor colorWithRed:0.20 green:0.47 blue:0.20 alpha:1.0];
            veinCol = [UIColor colorWithRed:0.95 green:0.86 blue:0.82 alpha:0.78];
        } else if (speciesCode == 1) {
            baseCol = [UIColor colorWithRed:0.13 green:0.38 blue:0.17 alpha:1.0];
            tipCol = [UIColor colorWithRed:0.27 green:0.55 blue:0.27 alpha:1.0];
            veinCol = [UIColor colorWithRed:0.80 green:0.89 blue:0.82 alpha:0.70];
        } else if (speciesCode == 6 || speciesCode == 7) {
            baseCol = [UIColor colorWithRed:0.18 green:0.46 blue:0.15 alpha:1.0];
            tipCol = [UIColor colorWithRed:0.34 green:0.64 blue:0.22 alpha:1.0];
            veinCol = [UIColor colorWithRed:0.46 green:0.76 blue:0.30 alpha:0.48];
        } else if (speciesCode == 8) {
            baseCol = [UIColor colorWithRed:0.28 green:0.49 blue:0.44 alpha:1.0];
            tipCol = [UIColor colorWithRed:0.48 green:0.66 blue:0.59 alpha:1.0];
            veinCol = [UIColor colorWithRed:0.78 green:0.86 blue:0.82 alpha:0.36];
        }

        // Botanical leaf silhouette with delicate organic margin undulation (shifted up slightly above petiole)
        UIBezierPath *leaf = [UIBezierPath bezierPath];
        [leaf moveToPoint:CGPointMake(size * 0.5, size * 0.98)];
        [leaf addLineToPoint:CGPointMake(size * 0.485, size * 0.87)];
        const int steps = 20;
        for (int s = 0; s <= steps; ++s) {
            double f = (double)s / steps; // 0 = base, 1 = tip
            double wFactor = sin(pow(f, 0.72) * M_PI) * (1.0 - 0.18 * f);
            double wave = 0.015 * sin(f * 28.0);
            CGFloat x = size * (0.50 - (0.43 * wFactor + wave));
            CGFloat y = size * (0.87 - f * 0.83);
            [leaf addLineToPoint:CGPointMake(x, y)];
        }
        for (int s = steps; s >= 0; --s) {
            double f = (double)s / steps;
            double wFactor = sin(pow(f, 0.72) * M_PI) * (1.0 - 0.18 * f);
            double wave = 0.015 * cos(f * 28.0);
            CGFloat x = size * (0.50 + (0.43 * wFactor + wave));
            CGFloat y = size * (0.87 - f * 0.83);
            [leaf addLineToPoint:CGPointMake(x, y)];
        }
        [leaf addLineToPoint:CGPointMake(size * 0.515, size * 0.87)];
        [leaf closePath];

        CGContextSaveGState(ctx);
        [leaf addClip];

        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        NSArray *gradCols = @[(__bridge id)tipCol.CGColor, (__bridge id)baseCol.CGColor];
        CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)gradCols, NULL);
        CGContextDrawLinearGradient(ctx, grad, CGPointMake(size * 0.5, 0), CGPointMake(size * 0.5, size), 0);
        CGGradientRelease(grad);
        CGColorSpaceRelease(cs);

        // Organic chlorophyll mottling spots
        for (int m = 0; m < 18; ++m) {
            double mx = (0.18 + 0.64 * EBHash2(m * 11, (int)speciesCode + 3)) * size;
            double my = (0.12 + 0.72 * EBHash2(m * 17, (int)speciesCode + 9)) * size;
            double mr = (10.0 + 18.0 * EBHash2(m * 5, 29));
            UIColor *mCol = (m % 2 == 0) ? [tipCol colorWithAlphaComponent:0.14] : [baseCol colorWithAlphaComponent:0.18];
            [mCol setFill];
            CGContextFillEllipseInRect(ctx, CGRectMake(mx - mr, my - mr, mr * 2.0, mr * 2.0));
        }

        // Delicate primary midrib + curved secondary veins + fine branching tertiary capillaries
        [veinCol setStroke];
        CGContextSetLineCap(ctx, kCGLineCapRound);
        CGContextSetLineWidth(ctx, 2.4);
        CGContextMoveToPoint(ctx, size * 0.5, size * 0.97);
        CGContextAddLineToPoint(ctx, size * 0.5, size * 0.08);
        CGContextStrokePath(ctx);

        for (int i = 1; i <= 6; ++i) {
            CGFloat f = (CGFloat)i / 7.0;
            CGFloat y0 = size * (0.84 - f * 0.72);
            CGFloat y1 = y0 - size * (0.095 - f * 0.03);
            CGFloat spread = size * (0.34 * sin(pow(f, 0.72) * M_PI));
            CGContextSetLineWidth(ctx, 1.45 - f * 0.45);
            for (int side = -1; side <= 1; side += 2) {
                CGPoint p0 = CGPointMake(size * 0.5, y0);
                CGPoint pc = CGPointMake(size * 0.5 + side * spread * 0.55, y0 - 4);
                CGPoint p1 = CGPointMake(size * 0.5 + side * spread, y1);
                CGContextMoveToPoint(ctx, p0.x, p0.y);
                CGContextAddQuadCurveToPoint(ctx, pc.x, pc.y, p1.x, p1.y);
                CGContextStrokePath(ctx);

                // Branching delicate capillary fork near outer margin
                CGContextSetLineWidth(ctx, 0.8);
                CGPoint mid = CGPointMake(size * 0.5 + side * spread * 0.55, (y0 + y1) * 0.52);
                CGContextMoveToPoint(ctx, mid.x, mid.y);
                CGContextAddLineToPoint(ctx, mid.x + side * spread * 0.25, mid.y - 10);
                CGContextStrokePath(ctx);
                CGContextSetLineWidth(ctx, 1.45 - f * 0.45);
            }
        }
        CGContextRestoreGState(ctx);

        UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        if (img) { cache[@(speciesCode)] = img; }
        return img;
    }
}

+ (UIImage *)leafNormalTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 128;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double v = (double)y / (size - 1);
            for (int x = 0; x < size; ++x) {
                double u = (double)x / (size - 1);
                double nx = sin((u - 0.5) * 3.14159) * 0.24;
                double lateral = cos((v * 7.0 - fabs(u - 0.5) * 3.0) * 6.28318) * 0.14 * (1.0 - fabs(u - 0.5) * 1.6);
                double ny = sin((v - 0.5) * 6.28318) * 0.08 + lateral;
                double nz = sqrt(fmax(0.01, 1.0 - nx * nx - ny * ny));
                int idx = (y * size + x) * 4;
                p[idx + 0] = (uint8_t)((nx * 0.5 + 0.5) * 255.0);
                p[idx + 1] = (uint8_t)((ny * 0.5 + 0.5) * 255.0);
                p[idx + 2] = (uint8_t)((nz * 0.5 + 0.5) * 255.0);
                p[idx + 3] = 255;
            }
        }
        cached = EBImageFromRGBA(p, size, size);
    });
    return cached;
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

+ (UIImage *)soilStrataTextureWithHasDrainage:(BOOL)hasDrainage hasCharcoal:(BOOL)hasCharcoal {
    static NSMutableDictionary<NSNumber *, UIImage *> *diffCache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ diffCache = [NSMutableDictionary dictionary]; });
    NSNumber *key = @((hasDrainage ? 2 : 0) + (hasCharcoal ? 1 : 0));
    @synchronized (diffCache) {
        UIImage *img = diffCache[key];
        if (!img) {
            UIImage *d = nil, *n = nil;
            [self generateSoilMapsWithDrainage:hasDrainage charcoal:hasCharcoal outDiffuse:&d outNormal:&n];
            if (d) { diffCache[key] = d; }
            return d;
        }
        return img;
    }
}

+ (UIImage *)soilStrataNormalTextureWithHasDrainage:(BOOL)hasDrainage hasCharcoal:(BOOL)hasCharcoal {
    static NSMutableDictionary<NSNumber *, UIImage *> *normCache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ normCache = [NSMutableDictionary dictionary]; });
    NSNumber *key = @((hasDrainage ? 2 : 0) + (hasCharcoal ? 1 : 0));
    @synchronized (normCache) {
        UIImage *img = normCache[key];
        if (!img) {
            UIImage *d = nil, *n = nil;
            [self generateSoilMapsWithDrainage:hasDrainage charcoal:hasCharcoal outDiffuse:&d outNormal:&n];
            if (n) { normCache[key] = n; }
            return n;
        }
        return img;
    }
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
    const int cells = 22;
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
            EBVoronoiCell2D(u * 38.0 + 3.7, v * 38.0 + 1.9, 38, &dSmall, NULL, &toneSmall);
            double pore = EBFBM(u * 85.0, v * 85.0, 2);

            double edgeDist = d2 - d1;
            double radiusFit = EBClamp01(1.0 - d1 / 0.50);
            double gapMask = EBClamp01(edgeDist * 5.2);
            double dome = sqrt(fmax(0.0, radiusFit)) * (0.25 + 0.75 * gapMask);

            // Mix terracotta expanded clay balls with occasional pale gray/tan river gravel stones
            double r, g, b;
            if (tone > 0.78) {
                // Pale slate/quartz river pebble
                double s = 0.36 + 0.24 * toneSmall + 0.08 * pore;
                r = (0.14 + s * 0.75) * (0.35 + 0.65 * dome);
                g = (0.13 + s * 0.72) * (0.35 + 0.65 * dome);
                b = (0.12 + s * 0.66) * (0.35 + 0.65 * dome);
            } else {
                // Warm porous terracotta LECA pellet
                double warm = 0.76 + 0.36 * tone;
                double clay = dome * (0.84 + 0.20 * pore);
                r = (0.09 + 0.56 * clay) * warm;
                g = (0.06 + 0.29 * clay) * warm;
                b = (0.04 + 0.17 * clay) * warm;
            }
            if (edgeDist < 0.065) {
                double darkVoid = edgeDist / 0.065;
                r *= 0.25 + 0.75 * darkVoid;
                g *= 0.25 + 0.75 * darkVoid;
                b *= 0.25 + 0.75 * darkVoid;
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
    *outNorm = EBNormalImageFromHeight(hts, size, size, 3.4);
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

+ (void)generateHumusMapsOutDiffuse:(UIImage *__strong *)outDiff outNormal:(UIImage *__strong *)outNorm {
    const int size = 512;
    const int cells = 34;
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
            double nCoarse = EBFBM(u * 14.0, v * 14.0, 3);
            double nCrumb = EBFBM(u * 48.0 + 5.2, v * 48.0 + 3.1, 3);
            double fiber = EBFBM(u * 90.0, v * 28.0 + 9.4, 2);

            double clod = EBClamp01((d2 - d1) * 4.5) * (0.45 + 0.55 * nCrumb);
            double depth = 0.25 + 0.45 * clod + 0.30 * nCoarse;

            // Deep warm-espresso forest humus & coco coir fibers
            double r = 0.13 + 0.14 * depth + 0.05 * fiber;
            double g = 0.09 + 0.10 * depth + 0.03 * fiber;
            double b = 0.06 + 0.065 * depth + 0.015 * fiber;
            double hVal = depth;

            // Occasional pale cream perlite/quartz grit & golden akadama specks
            double gritD = 0, gritTone = 0;
            EBVoronoiCell2D(u * 42.0 + 17.3, v * 42.0 + 23.1, 42, &gritD, NULL, &gritTone);
            if (gritTone > 0.91 && gritD < 0.24) {
                // Cream perlite grain
                double pop = EBClamp01(1.0 - gritD / 0.24);
                r = r * (1.0 - pop) + 0.84 * pop;
                g = g * (1.0 - pop) + 0.80 * pop;
                b = b * (1.0 - pop) + 0.72 * pop;
                hVal = 0.88;
            } else if (gritTone > 0.80 && gritTone <= 0.91 && gritD < 0.28) {
                // Warm golden akadama / vermiculite flake
                double pop = EBClamp01(1.0 - gritD / 0.28) * 0.85;
                r = r * (1.0 - pop) + 0.56 * pop;
                g = g * (1.0 - pop) + 0.41 * pop;
                b = b * (1.0 - pop) + 0.25 * pop;
                hVal = fmax(hVal, 0.72);
            }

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

+ (UIImage *)drainagePebbleDiffuseTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ UIImage *d = nil, *n = nil; [self generateDrainageMapsOutDiffuse:&d outNormal:&n]; cached = d; });
    return cached;
}
+ (UIImage *)drainagePebbleNormalTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ UIImage *d = nil, *n = nil; [self generateDrainageMapsOutDiffuse:&d outNormal:&n]; cached = n; });
    return cached;
}
+ (UIImage *)charcoalLayerDiffuseTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ UIImage *d = nil, *n = nil; [self generateCharcoalMapsOutDiffuse:&d outNormal:&n]; cached = d; });
    return cached;
}
+ (UIImage *)charcoalLayerNormalTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ UIImage *d = nil, *n = nil; [self generateCharcoalMapsOutDiffuse:&d outNormal:&n]; cached = n; });
    return cached;
}
+ (UIImage *)humusSoilDiffuseTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ UIImage *d = nil, *n = nil; [self generateHumusMapsOutDiffuse:&d outNormal:&n]; cached = d; });
    return cached;
}
+ (UIImage *)humusSoilNormalTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ UIImage *d = nil, *n = nil; [self generateHumusMapsOutDiffuse:&d outNormal:&n]; cached = n; });
    return cached;
}

+ (UIImage *)meshBarrierTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 128;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < size; ++y) {
            for (int x = 0; x < size; ++x) {
                double wx = 0.5 + 0.5 * cos(x * 0.95);
                double wy = 0.5 + 0.5 * cos(y * 0.95);
                double strand = fmax(wx, wy);
                double c = 0.25 + 0.62 * strand;
                int idx = (y * size + x) * 4;
                p[idx + 0] = (uint8_t)(EBClamp01(c * 0.98) * 255.0);
                p[idx + 1] = (uint8_t)(EBClamp01(c * 0.96) * 255.0);
                p[idx + 2] = (uint8_t)(EBClamp01(c * 0.90) * 255.0);
                p[idx + 3] = 255;
            }
        }
        cached = EBImageFromRGBA(p, size, size);
    });
    return cached;
}

+ (void)generateWoodMapsOutDiffuse:(UIImage *__strong *)outDiff outNormal:(UIImage *__strong *)outNorm {
    const int size = 512;
    NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
    NSMutableData *hBuf = [NSMutableData dataWithLength:(NSUInteger)(size * size * sizeof(double))];
    uint8_t *p = (uint8_t *)rgba.mutableBytes;
    double *hts = (double *)hBuf.mutableBytes;

    for (int y = 0; y < size; ++y) {
        double v = (double)y / size;
        for (int x = 0; x < size; ++x) {
            double u = (double)x / size;
            // Style-A Scandinavian natural pale honey-ash oak (readable rich grain without blowing out white)
            double warp = EBFBM(u * 2.2, v * 3.0, 2) * 0.38;
            double grain = EBFBM(u * 2.8, (v + warp * 0.14) * 26.0, 3);
            double micro = EBFBM(u * 12.0, v * 90.0, 2);
            double hVal = grain * 0.65 + micro * 0.35;
            double r = 0.76 + 0.065 * grain + 0.018 * micro;
            double g = 0.70 + 0.058 * grain + 0.015 * micro;
            double b = 0.61 + 0.050 * grain + 0.012 * micro;
            hts[y * size + x] = hVal;
            int idx = (y * size + x) * 4;
            p[idx + 0] = (uint8_t)(EBClamp01(r) * 255.0);
            p[idx + 1] = (uint8_t)(EBClamp01(g) * 255.0);
            p[idx + 2] = (uint8_t)(EBClamp01(b) * 255.0);
            p[idx + 3] = 255;
        }
    }
    *outDiff = EBImageFromRGBA(p, size, size);
    *outNorm = EBNormalImageFromHeight(hts, size, size, 0.55);
}

+ (UIImage *)woodDeskTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil;
        [self generateWoodMapsOutDiffuse:&d outNormal:&n];
        cached = d;
    });
    return cached;
}

+ (UIImage *)woodDeskNormalTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil;
        [self generateWoodMapsOutDiffuse:&d outNormal:&n];
        cached = n;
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

+ (UIImage *)corkDiffuseTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil;
        [self generateCorkMapsOutDiffuse:&d outNormal:&n];
        cached = d;
    });
    return cached;
}

+ (UIImage *)corkNormalTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIImage *d = nil, *n = nil;
        [self generateCorkMapsOutDiffuse:&d outNormal:&n];
        cached = n;
    });
    return cached;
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

+ (UIImage *)mossDiffuseTexture {
    static UIImage *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int size = 256;
        NSMutableData *rgba = [NSMutableData dataWithLength:(NSUInteger)(size * size * 4)];
        uint8_t *p = (uint8_t *)rgba.mutableBytes;
        for (int y = 0; y < size; ++y) {
            double v = (double)y / (size - 1);
            for (int x = 0; x < size; ++x) {
                double u = (double)x / (size - 1);
                double cluster = EBFBM(u * 14.0, v * 14.0, 3);
                double fiber = EBFBM(u * 54.0 + 2.7, v * 54.0 + 4.1, 2);
                double tip = EBHash2(x * 7 + y, y * 11 - x);
                double r = 0.14 + 0.14 * cluster + 0.08 * fiber + (tip > 0.85 ? 0.09 : 0.0);
                double g = 0.28 + 0.22 * cluster + 0.14 * fiber + (tip > 0.85 ? 0.12 : 0.0);
                double b = 0.09 + 0.08 * cluster + 0.04 * fiber;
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

+ (UIImage *)contactShadowTexture {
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
                double r = sqrt(nx * nx + ny * ny);
                double falloff = EBClamp01(1.0 - r / 0.88);
                double shadowA = 0.28 * pow(falloff, 2.3);
                // Sunlit curved-glass base caustic crescent on right-rear (+x, -y) opposite key light
                double cDist = hypot(nx - 0.30, ny + 0.14);
                double causticRing = exp(-pow((cDist - 0.36) * 8.5, 2.0)) * EBClamp01(1.0 - r / 0.88);
                double caustA = 0.22 * causticRing;

                int idx = (y * size + x) * 4;
                double alpha = fmax(shadowA, caustA);
                double colR = (42.0 * shadowA + 255.0 * caustA) / fmax(0.001, shadowA + caustA);
                double colG = (34.0 * shadowA + 247.0 * caustA) / fmax(0.001, shadowA + caustA);
                double colB = (26.0 * shadowA + 225.0 * caustA) / fmax(0.001, shadowA + caustA);
                p[idx + 0] = (uint8_t)fmin(255.0, colR * alpha);
                p[idx + 1] = (uint8_t)fmin(255.0, colG * alpha);
                p[idx + 2] = (uint8_t)fmin(255.0, colB * alpha);
                p[idx + 3] = (uint8_t)(alpha * 255.0);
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
                // Balanced bright studio HDRI for gleaming silver stainless steel + optical crystal glass
                double darkWall = 0.36 + 0.20 * (1.0 - v);
                double floorBounce = (v > 0.65) ? 0.14 * ((v - 0.65) / 0.35) : 0.0;
                double base = darkWall + floorBounce;
                // Wide crisp sunlit key window softbox (u = 0.22)
                double s1x = fabs(u - 0.22) < 0.065 ? (1.0 - smoothstep_local(0.042, 0.065, fabs(u - 0.22))) : 0.0;
                double s1y = (v > 0.12 && v < 0.72) ? 1.0 : 0.0;
                double box1 = s1x * s1y * 1.45;
                // Razor-crisp cool sky rim strip (u = 0.74)
                double s2x = fabs(u - 0.74) < 0.030 ? (1.0 - smoothstep_local(0.014, 0.030, fabs(u - 0.74))) : 0.0;
                double s2y = (v > 0.14 && v < 0.70) ? 1.0 : 0.0;
                double box2 = s2x * s2y * 1.25;
                // Crisp metallic horizon reflection band (v = 0.44..0.52)
                double horizBand = exp(-pow((v - 0.48) * 16.0, 2.0)) * 0.55;
                // Overhead studio softlight ring
                double topFill = (v < 0.14) ? (1.0 - smoothstep_local(0.06, 0.14, v)) * 0.60 : 0.0;

                double r = base * 1.00 + box1 * 1.00 + box2 * 0.90 + horizBand + topFill;
                double g = base * 1.00 + box1 * 0.99 + box2 * 0.95 + horizBand + topFill;
                double b = base * 1.02 + box1 * 0.95 + box2 * 1.02 + horizBand * 1.04 + topFill;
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
