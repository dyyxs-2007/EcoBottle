#include <metal_stdlib>
using namespace metal;

struct GrayScottParams {
    float feedBase;
    float killRate;
    float diffU;
    float diffV;
    float dt;
    float gridScale;
    uint32_t width;
    uint32_t height;
};

static inline float sample_mold_grid(constant float *grid, float2 uv) {
    float2 p = clamp(uv, 0.0f, 0.9999f) * 7.0f;
    int2 i0 = int2(floor(p));
    int2 i1 = min(i0 + 1, int2(7, 7));
    float2 f = p - float2(i0);
    float c00 = grid[i0.y * 8 + i0.x];
    float c10 = grid[i0.y * 8 + i1.x];
    float c01 = grid[i1.y * 8 + i0.x];
    float c11 = grid[i1.y * 8 + i1.x];
    return mix(mix(c00, c10, f.x), mix(c01, c11, f.x), f.y);
}

kernel void gray_scott_step(
    texture2d<float, access::read> srcTex [[texture(0)]],
    texture2d<float, access::write> dstTex [[texture(1)]],
    constant GrayScottParams &params [[buffer(0)]],
    constant float *moldGrid [[buffer(1)]],
    uint2 gid [[thread_position_grid]]
) {
    if (gid.x >= params.width || gid.y >= params.height) {
        return;
    }

    int w = int(params.width);
    int h = int(params.height);
    int x = int(gid.x);
    int y = int(gid.y);

    int xm = (x - 1 + w) % w;
    int xp = (x + 1) % w;
    int ym = (y - 1 + h) % h;
    int yp = (y + 1) % h;

    float2 c  = srcTex.read(uint2(x, y)).xy;
    float2 l  = srcTex.read(uint2(xm, y)).xy;
    float2 r  = srcTex.read(uint2(xp, y)).xy;
    float2 d  = srcTex.read(uint2(x, ym)).xy;
    float2 u  = srcTex.read(uint2(x, yp)).xy;
    float2 tl = srcTex.read(uint2(xm, yp)).xy;
    float2 tr = srcTex.read(uint2(xp, yp)).xy;
    float2 bl = srcTex.read(uint2(xm, ym)).xy;
    float2 br = srcTex.read(uint2(xp, ym)).xy;

    // 9-point isotropic Laplacian
    float2 lap = 0.20f * (l + r + d + u) + 0.05f * (tl + tr + bl + br) - c;

    float2 uv = float2(float(x) / float(w), float(y) / float(h));
    float moldCov = sample_mold_grid(moldGrid, uv);

    // Modulate Gray-Scott feed rate & subtle local spore nucleation by simulation grid
    float feed = params.feedBase + 0.024f * moldCov;
    float kill = params.killRate - 0.004f * moldCov;

    float uVal = c.x;
    float vVal = c.y;
    float uvv = uVal * vVal * vVal;

    float du = params.diffU * lap.x - uvv + feed * (1.0f - uVal);
    float dv = params.diffV * lap.y + uvv - (feed + kill) * vVal;

    float nextU = clamp(uVal + du * params.dt, 0.0f, 1.0f);
    float nextV = clamp(vVal + dv * params.dt + 0.0015f * moldCov * (1.0f - vVal), 0.0f, 1.0f);

    dstTex.write(float4(nextU, nextV, 0.0f, 1.0f), gid);
}

kernel void gray_scott_to_rgba(
    texture2d<float, access::read> srcTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    constant float *moldGrid [[buffer(0)]],
    uint2 gid [[thread_position_grid]]
) {
    uint w = outTex.get_width();
    uint h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) {
        return;
    }

    float vVal = srcTex.read(gid).y;
    float2 uv = float2(float(gid.x) / float(w), float(gid.y) / float(h));
    float cov = sample_mold_grid(moldGrid, uv);

    float density = clamp(smoothstep(0.10f, 0.42f, vVal) * (0.25f + 0.95f * cov), 0.0f, 1.0f);
    // Fuzzy white to pale grey-green mycelium palette
    half3 innerCol = half3(0.92h, 0.94h, 0.90h);
    half3 edgeCol  = half3(0.56h, 0.64h, 0.54h);
    half3 col = mix(edgeCol, innerCol, half(smoothstep(0.25f, 0.85f, density)));
    outTex.write(half4(col, half(density * 0.92f)), gid);
}
