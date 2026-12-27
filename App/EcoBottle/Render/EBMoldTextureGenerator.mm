#import "EBMoldTextureGenerator.h"
#import <Metal/Metal.h>
#import <UIKit/UIKit.h>
#include <atomic>
#include <math.h>
#include <stdint.h>
#include <vector>

typedef struct EBGrayScottParams {
    float feedBase;
    float killRate;
    float diffU;
    float diffV;
    float dt;
    float gridScale;
    uint32_t width;
    uint32_t height;
} EBGrayScottParams;

@implementation EBMoldTextureGenerator {
    id<MTLDevice> _device;
    id<MTLCommandQueue> _queue;
    id<MTLComputePipelineState> _stepPSO;
    id<MTLComputePipelineState> _rgbaPSO;
    id<MTLTexture> _ping;
    id<MTLTexture> _pong;
    id<MTLTexture> _rgbaTex;
    id<MTLBuffer> _gridBuf;
    BOOL _pingIsSrc;

    // CPU fallback state (used only if Metal device/pipeline unavailable)
    std::vector<float> _cpuU;
    std::vector<float> _cpuV;
    NSUInteger _cpuSide;
    std::vector<uint8_t> _rgbaStaging;
    std::atomic<bool> _inBackground;
}

- (instancetype)init {
    return [self initWithSize:512];
}

- (instancetype)initWithSize:(NSUInteger)size {
    self = [super init];
    if (self) {
        _textureSize = MAX((NSUInteger)64, size);
        _rgbaStaging.resize(_textureSize * _textureSize * 4, 0);
        _inBackground.store(false);
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onAppDidEnterBackground)
                                                     name:UIApplicationDidEnterBackgroundNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onAppDidBecomeActive)
                                                     name:UIApplicationWillEnterForegroundNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(onAppDidBecomeActive)
                                                     name:UIApplicationDidBecomeActiveNotification
                                                   object:nil];
        [self setupMetal];
        [self reset];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)onAppDidEnterBackground {
    _inBackground.store(true);
}

- (void)onAppDidBecomeActive {
    _inBackground.store(false);
}

static NSString *const EBMoldGrayScottEmbeddedMSL =
@"#include <metal_stdlib>\n"
"using namespace metal;\n"
"struct GrayScottParams {\n"
"    float feedBase; float killRate; float diffU; float diffV;\n"
"    float dt; float gridScale; uint32_t width; uint32_t height;\n"
"};\n"
"static inline float sample_mold_grid(constant float *grid, float2 uv) {\n"
"    float2 p = clamp(uv, 0.0f, 0.9999f) * 7.0f;\n"
"    int2 i0 = int2(floor(p));\n"
"    int2 i1 = min(i0 + 1, int2(7, 7));\n"
"    float2 f = p - float2(i0);\n"
"    float c00 = grid[i0.y * 8 + i0.x];\n"
"    float c10 = grid[i0.y * 8 + i1.x];\n"
"    float c01 = grid[i1.y * 8 + i0.x];\n"
"    float c11 = grid[i1.y * 8 + i1.x];\n"
"    return mix(mix(c00, c10, f.x), mix(c01, c11, f.x), f.y);\n"
"}\n"
"kernel void gray_scott_step(\n"
"    texture2d<float, access::read> srcTex [[texture(0)]],\n"
"    texture2d<float, access::write> dstTex [[texture(1)]],\n"
"    constant GrayScottParams &params [[buffer(0)]],\n"
"    constant float *moldGrid [[buffer(1)]],\n"
"    uint2 gid [[thread_position_grid]]) {\n"
"    if (gid.x >= params.width || gid.y >= params.height) { return; }\n"
"    int w = int(params.width), h = int(params.height);\n"
"    int x = int(gid.x), y = int(gid.y);\n"
"    int xm = (x - 1 + w) % w, xp = (x + 1) % w;\n"
"    int ym = (y - 1 + h) % h, yp = (y + 1) % h;\n"
"    float2 c = srcTex.read(uint2(x, y)).xy;\n"
"    float2 l = srcTex.read(uint2(xm, y)).xy, r = srcTex.read(uint2(xp, y)).xy;\n"
"    float2 d = srcTex.read(uint2(x, ym)).xy, u = srcTex.read(uint2(x, yp)).xy;\n"
"    float2 tl = srcTex.read(uint2(xm, yp)).xy, tr = srcTex.read(uint2(xp, yp)).xy;\n"
"    float2 bl = srcTex.read(uint2(xm, ym)).xy, br = srcTex.read(uint2(xp, ym)).xy;\n"
"    float2 lap = 0.20f * (l + r + d + u) + 0.05f * (tl + tr + bl + br) - c;\n"
"    float2 uv = float2(float(x) / float(w), float(y) / float(h));\n"
"    float moldCov = sample_mold_grid(moldGrid, uv);\n"
"    float feed = params.feedBase + 0.024f * moldCov;\n"
"    float kill = params.killRate - 0.004f * moldCov;\n"
"    float uVal = c.x, vVal = c.y, uvv = uVal * vVal * vVal;\n"
"    float du = params.diffU * lap.x - uvv + feed * (1.0f - uVal);\n"
"    float dv = params.diffV * lap.y + uvv - (feed + kill) * vVal;\n"
"    float nextU = clamp(uVal + du * params.dt, 0.0f, 1.0f);\n"
"    float nextV = clamp(vVal + dv * params.dt + 0.0015f * moldCov * (1.0f - vVal), 0.0f, 1.0f);\n"
"    dstTex.write(float4(nextU, nextV, 0.0f, 1.0f), gid);\n"
"}\n"
"kernel void gray_scott_to_rgba(\n"
"    texture2d<float, access::read> srcTex [[texture(0)]],\n"
"    texture2d<half, access::write> outTex [[texture(1)]],\n"
"    constant float *moldGrid [[buffer(0)]],\n"
"    uint2 gid [[thread_position_grid]]) {\n"
"    uint w = outTex.get_width(), h = outTex.get_height();\n"
"    if (gid.x >= w || gid.y >= h) { return; }\n"
"    float vVal = srcTex.read(gid).y;\n"
"    float2 uv = float2(float(gid.x) / float(w), float(gid.y) / float(h));\n"
"    float cov = sample_mold_grid(moldGrid, uv);\n"
"    float density = clamp(smoothstep(0.10f, 0.42f, vVal) * (0.25f + 0.95f * cov), 0.0f, 1.0f);\n"
"    half3 innerCol = half3(0.92h, 0.94h, 0.90h), edgeCol = half3(0.56h, 0.64h, 0.54h);\n"
"    half3 col = mix(edgeCol, innerCol, half(smoothstep(0.25f, 0.85f, density)));\n"
"    outTex.write(half4(col, half(density * 0.92f)), gid);\n"
"}\n";

- (void)setupMetal {
    _device = MTLCreateSystemDefaultDevice();
    if (!_device) { return; }
    id<MTLLibrary> lib = [_device newDefaultLibrary];
    if (!lib) {
        NSBundle *bundle = [NSBundle bundleForClass:[self class]];
        NSURL *url = [bundle URLForResource:@"EBMoldGrayScott" withExtension:@"metal"]
                  ?: [[NSBundle mainBundle] URLForResource:@"EBMoldGrayScott" withExtension:@"metal"];
        NSString *src = url ? [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil] : nil;
        if (!src) {
            src = EBMoldGrayScottEmbeddedMSL;
        }
        NSError *compileErr = nil;
        lib = [_device newLibraryWithSource:src options:nil error:&compileErr];
    }
    if (!lib) { return; }
    id<MTLFunction> fStep = [lib newFunctionWithName:@"gray_scott_step"];
    id<MTLFunction> fRGBA = [lib newFunctionWithName:@"gray_scott_to_rgba"];
    if (!fStep || !fRGBA) { return; }

    NSError *err = nil;
    _stepPSO = [_device newComputePipelineStateWithFunction:fStep error:&err];
    _rgbaPSO = [_device newComputePipelineStateWithFunction:fRGBA error:&err];
    if (!_stepPSO || !_rgbaPSO) { return; }

    _queue = [_device newCommandQueue];
    MTLTextureDescriptor *stateDesc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRG32Float
                                                                                       width:_textureSize
                                                                                      height:_textureSize
                                                                                   mipmapped:NO];
    stateDesc.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    _ping = [_device newTextureWithDescriptor:stateDesc];
    _pong = [_device newTextureWithDescriptor:stateDesc];

    MTLTextureDescriptor *outDesc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                                     width:_textureSize
                                                                                    height:_textureSize
                                                                                 mipmapped:NO];
    outDesc.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    _rgbaTex = [_device newTextureWithDescriptor:outDesc];
    _gridBuf = [_device newBufferWithLength:64 * sizeof(float) options:MTLResourceStorageModeShared];
    _usingMetalGPU = (_ping && _pong && _rgbaTex && _gridBuf && _queue);
}

- (void)reset {
    if (_usingMetalGPU) {
        std::vector<float> init(_textureSize * _textureSize * 2, 0.0f);
        for (NSUInteger y = 0; y < _textureSize; ++y) {
            for (NSUInteger x = 0; x < _textureSize; ++x) {
                NSUInteger idx = (y * _textureSize + x) * 2;
                init[idx] = 1.0f;
                // Deterministic pseudo-random spore spots across the 512x512 domain
                uint32_t h = (uint32_t)((x * 73856093u) ^ (y * 19349663u));
                if ((h % 97u) == 0u) {
                    init[idx] = 0.50f;
                    init[idx + 1] = 0.25f;
                }
            }
        }
        MTLRegion region = MTLRegionMake2D(0, 0, _textureSize, _textureSize);
        [_ping replaceRegion:region mipmapLevel:0 withBytes:init.data() bytesPerRow:_textureSize * 2 * sizeof(float)];
        [_pong replaceRegion:region mipmapLevel:0 withBytes:init.data() bytesPerRow:_textureSize * 2 * sizeof(float)];
        _pingIsSrc = YES;
    } else {
        _cpuSide = 128;
        _cpuU.assign(_cpuSide * _cpuSide, 1.0f);
        _cpuV.assign(_cpuSide * _cpuSide, 0.0f);
        for (NSUInteger i = 0; i < _cpuSide * _cpuSide; ++i) {
            if ((i % 73u) == 0u) { _cpuU[i] = 0.5f; _cpuV[i] = 0.25f; }
        }
    }
}

- (UIImage *)imageFromRGBA:(const uint8_t *)bytes side:(NSUInteger)side {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate((void *)bytes, side, side, 8, side * 4, cs, kCGImageAlphaPremultipliedLast);
    if (!ctx) {
        if (cs) { CGColorSpaceRelease(cs); }
        return nil;
    }
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!cg) {
        if (cs) { CGColorSpaceRelease(cs); }
        return nil;
    }

    UIImage *img = nil;
    if (side != _textureSize) {
        CGContextRef scaledCtx = CGBitmapContextCreate(NULL, _textureSize, _textureSize, 8, _textureSize * 4, cs, kCGImageAlphaPremultipliedLast);
        if (scaledCtx) {
            CGContextSetInterpolationQuality(scaledCtx, kCGInterpolationHigh);
            CGContextDrawImage(scaledCtx, CGRectMake(0, 0, (CGFloat)_textureSize, (CGFloat)_textureSize), cg);
            CGImageRef scaledCG = CGBitmapContextCreateImage(scaledCtx);
            if (scaledCG) {
                img = [UIImage imageWithCGImage:scaledCG];
                CGImageRelease(scaledCG);
            }
            CGContextRelease(scaledCtx);
        }
    } else {
        img = [UIImage imageWithCGImage:cg];
    }
    CGImageRelease(cg);
    if (cs) { CGColorSpaceRelease(cs); }
    return img;
}

- (UIImage *)stepWithMoldGridData:(NSData *)moldGridData steps:(NSUInteger)steps {
    if (_inBackground.load()) {
        return nil;
    }
    float grid[64] = {0};
    if (moldGridData.length >= 64 * sizeof(double)) {
        const double *src = (const double *)moldGridData.bytes;
        for (int i = 0; i < 64; ++i) {
            float v = (float)src[i];
            grid[i] = v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v);
        }
    }

    if (_usingMetalGPU) {
        memcpy(_gridBuf.contents, grid, sizeof(grid));
        EBGrayScottParams params = {
            .feedBase = 0.034f,
            .killRate = 0.060f,
            .diffU = 0.16f,
            .diffV = 0.08f,
            .dt = 1.0f,
            .gridScale = 1.0f,
            .width = (uint32_t)_textureSize,
            .height = (uint32_t)_textureSize,
        };

        id<MTLCommandBuffer> cmd = [_queue commandBuffer];
        if (!cmd) { return nil; }
        id<MTLComputeCommandEncoder> enc = [cmd computeCommandEncoder];
        if (!enc) { return nil; }
        MTLSize tgSize = MTLSizeMake(16, 16, 1);
        MTLSize gridSize = MTLSizeMake(_textureSize, _textureSize, 1);

        [enc setComputePipelineState:_stepPSO];
        [enc setBytes:&params length:sizeof(params) atIndex:0];
        [enc setBuffer:_gridBuf offset:0 atIndex:1];
        for (NSUInteger s = 0; s < steps; ++s) {
            id<MTLTexture> src = _pingIsSrc ? _ping : _pong;
            id<MTLTexture> dst = _pingIsSrc ? _pong : _ping;
            [enc setTexture:src atIndex:0];
            [enc setTexture:dst atIndex:1];
            [enc dispatchThreads:gridSize threadsPerThreadgroup:tgSize];
            _pingIsSrc = !_pingIsSrc;
        }

        [enc setComputePipelineState:_rgbaPSO];
        [enc setTexture:(_pingIsSrc ? _ping : _pong) atIndex:0];
        [enc setTexture:_rgbaTex atIndex:1];
        [enc setBuffer:_gridBuf offset:0 atIndex:0];
        [enc dispatchThreads:gridSize threadsPerThreadgroup:tgSize];
        [enc endEncoding];

        [cmd commit];
        [cmd waitUntilCompleted];
        if (cmd.status != MTLCommandBufferStatusCompleted) {
            return nil;
        }

        [_rgbaTex getBytes:_rgbaStaging.data()
               bytesPerRow:_textureSize * 4
                fromRegion:MTLRegionMake2D(0, 0, _textureSize, _textureSize)
               mipmapLevel:0];
        return [self imageFromRGBA:_rgbaStaging.data() side:_textureSize];
    }

    // CPU fallback (only when Metal unavailable)
    NSUInteger n = _cpuSide;
    std::vector<float> nextU(n * n), nextV(n * n);
    for (NSUInteger s = 0; s < steps; ++s) {
        for (NSUInteger y = 0; y < n; ++y) {
            for (NSUInteger x = 0; x < n; ++x) {
                NSUInteger idx = y * n + x;
                NSUInteger xm = (x + n - 1) % n, xp = (x + 1) % n;
                NSUInteger ym = (y + n - 1) % n, yp = (y + 1) % n;
                float lu = 0.25f * (_cpuU[y * n + xm] + _cpuU[y * n + xp] + _cpuU[ym * n + x] + _cpuU[yp * n + x]) - _cpuU[idx];
                float lv = 0.25f * (_cpuV[y * n + xm] + _cpuV[y * n + xp] + _cpuV[ym * n + x] + _cpuV[yp * n + x]) - _cpuV[idx];
                int gx = (int)((x * 8) / n), gy = (int)((y * 8) / n);
                float cov = grid[gy * 8 + gx];
                float feed = 0.034f + 0.024f * cov;
                float kill = 0.060f - 0.004f * cov;
                float uvv = _cpuU[idx] * _cpuV[idx] * _cpuV[idx];
                nextU[idx] = fminf(1.0f, fmaxf(0.0f, _cpuU[idx] + 0.16f * lu - uvv + feed * (1.0f - _cpuU[idx])));
                nextV[idx] = fminf(1.0f, fmaxf(0.0f, _cpuV[idx] + 0.08f * lv + uvv - (feed + kill) * _cpuV[idx] + 0.002f * cov));
            }
        }
        _cpuU.swap(nextU);
        _cpuV.swap(nextV);
    }
    std::vector<uint8_t> out(n * n * 4, 0);
    for (NSUInteger y = 0; y < n; ++y) {
        for (NSUInteger x = 0; x < n; ++x) {
            int gx = (int)((x * 8) / n), gy = (int)((y * 8) / n);
            float cov = grid[gy * 8 + gx];
            float d = fminf(1.0f, fmaxf(0.0f, _cpuV[y * n + x] * 2.2f * (0.25f + 0.95f * cov)));
            NSUInteger o = (y * n + x) * 4;
            out[o + 0] = (uint8_t)(220 * d);
            out[o + 1] = (uint8_t)(230 * d);
            out[o + 2] = (uint8_t)(215 * d);
            out[o + 3] = (uint8_t)(235 * d);
        }
    }
    return [self imageFromRGBA:out.data() side:n];
}

@end
