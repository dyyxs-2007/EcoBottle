#include <metal_stdlib>
#include <SceneKit/scn_metal>
using namespace metal;

struct EBRefractVertexIn {
    float4 position [[attribute(SCNVertexSemanticPosition)]];
};

struct EBRefractVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex EBRefractVertexOut eb_refract_vert(EBRefractVertexIn in [[stage_in]]) {
    EBRefractVertexOut out;
    out.position = in.position;
    out.uv = in.position.xy * 0.5f + 0.5f;
#if !defined(__METAL_MACOS__)
    out.uv.y = 1.0f - out.uv.y;
#else
    out.uv.y = 1.0f - out.uv.y;
#endif
    return out;
}

fragment half4 eb_refract_frag(
    EBRefractVertexOut in [[stage_in]],
    texture2d<half, access::sample> colorSampler [[texture(0)]],
    texture2d<float, access::sample> maskSampler [[texture(1)]]
) {
    constexpr sampler linSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = in.uv;

    // Mask texture encodes glass silhouette/normals in R/G and glass flag in B
    float4 maskSample = maskSampler.sample(linSampler, uv);
    float glassMask = smoothstep(0.02f, 0.20f, maskSample.a);

    // Subtle refraction offset from screen-space edge gradient
    float2 texel = float2(1.0f / 512.0f, 1.0f / 512.0f);
    float mx = maskSampler.sample(linSampler, uv + float2(texel.x, 0.0f)).a -
               maskSampler.sample(linSampler, uv - float2(texel.x, 0.0f)).a;
    float my = maskSampler.sample(linSampler, uv + float2(0.0f, texel.y)).a -
               maskSampler.sample(linSampler, uv - float2(0.0f, texel.y)).a;

    float2 refractedUV = clamp(uv + float2(mx, my) * 0.018f * glassMask, 0.001f, 0.999f);
    half4 baseCol = colorSampler.sample(linSampler, refractedUV);
    return baseCol;
}
