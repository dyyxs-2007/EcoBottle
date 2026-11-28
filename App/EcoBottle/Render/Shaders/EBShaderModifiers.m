#import "EBShaderModifiers.h"

@implementation EBShaderModifiers

+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)glassCondensationModifiers {
    NSString *surfaceMod = @
    "#pragma arguments\n"
    "float eb_condensation;\n"
    "float eb_dropletPhase;\n"
    "float eb_tapShake;\n"
    "float eb_fogOsc;\n"
    "#pragma body\n"
    "float3 n = normalize(_surface.normal);\n"
    "float3 v = normalize(_surface.view);\n"
    "float ndv = clamp(abs(dot(n, v)), 0.0, 1.0);\n"
    "float rimFade = smoothstep(0.0, 0.06, ndv);\n"
    "float fresnel = pow(1.0 - ndv, 3.0);\n"
    "float tirBand = smoothstep(0.48, 0.18, ndv) * smoothstep(0.01, 0.14, ndv);\n"
    "float edgeSpec = pow(1.0 - ndv, 4.2) * (0.50 + 0.50 * rimFade);\n"
    "float silhouetteMask = smoothstep(0.18, 0.42, ndv);\n"
    "float2 uv = _surface.diffuseTexcoord;\n"
    "// Ultra-fine upper/lower rim dew + anti-aliased crystal glass with smooth TIR rim\n"
    "float2 grid = float2(uv.x * 130.0, uv.y * 80.0 + eb_dropletPhase * 0.40 + eb_tapShake * 0.30);\n"
    "float2 cell = floor(grid);\n"
    "float2 f = fract(grid) - 0.5;\n"
    "float h1 = fract(sin(dot(cell, float2(127.1, 311.7))) * 43758.5453);\n"
    "float h2 = fract(sin(dot(cell, float2(269.5, 183.3))) * 43758.5453);\n"
    "float2 dPos = f - float2(h1 - 0.5, h2 - 0.5) * 0.52;\n"
    "float rimBand = smoothstep(0.34, 0.74, abs(uv.y - 0.48) * 1.45);\n"
    "float dropRadius = mix(0.025, 0.072, clamp(eb_condensation, 0.0, 1.0)) * step(0.72, h1) * rimBand;\n"
    "float droplet = (1.0 - smoothstep(dropRadius * 0.55, dropRadius, length(dPos))) * silhouetteMask;\n"
    "float streak = smoothstep(0.76, 0.96, h1) * smoothstep(0.16, 0.02, abs(f.x - (h1 - 0.5) * 0.52)) * silhouetteMask;\n"
    "float fogNoise = 0.75 + 0.25 * sin(uv.x * 17.0 + uv.y * 11.0);\n"
    "float fogAmt = clamp((eb_condensation + eb_fogOsc) * fogNoise * (1.0 - 0.55 * streak) * (0.35 + 0.65 * rimBand), 0.0, 0.12);\n"
    "float alpha = clamp(0.012 + tirBand * 0.18 + fresnel * 0.34 + edgeSpec * 0.18 + fogAmt * 0.12 + droplet * 0.08, 0.012, 0.50) * (0.82 + 0.18 * rimFade);\n"
    "float3 col = mix(float3(0.99, 0.995, 1.0), float3(0.46, 0.54, 0.53), tirBand * 0.50);\n"
    "col = mix(col, float3(1.0, 1.0, 1.0), clamp(edgeSpec * 0.65, 0.0, 0.65));\n"
    "col = mix(col, float3(0.99, 0.995, 1.0), clamp(fogAmt * 2.0 + droplet * 0.5, 0.0, 1.0));\n"
    "_surface.diffuse = float4(col, 1.0);\n"
    "_surface.roughness = clamp(0.028 + fogAmt * 0.35 - droplet * 0.04, 0.024, 0.32);\n"
    "_surface.transparent = float4(1.0, 1.0, 1.0, alpha);\n";

    return @{SCNShaderModifierEntryPointSurface: surfaceMod};
}

+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)crystalGlassModifiers {
    NSString *surfaceMod = @
    "#pragma body\n"
    "float3 n = normalize(_surface.normal);\n"
    "float3 v = normalize(_surface.view);\n"
    "float ndv = clamp(abs(dot(n, v)), 0.0, 1.0);\n"
    "float rimFade = smoothstep(0.0, 0.06, ndv);\n"
    "float fresnel = pow(1.0 - ndv, 3.0);\n"
    "float tirBand = smoothstep(0.48, 0.18, ndv) * smoothstep(0.01, 0.14, ndv);\n"
    "float edgeSpec = pow(1.0 - ndv, 4.2) * (0.50 + 0.50 * rimFade);\n"
    "float alpha = clamp(0.010 + tirBand * 0.14 + fresnel * 0.26 + edgeSpec * 0.14, 0.010, 0.38) * (0.80 + 0.20 * rimFade);\n"
    "float3 col = mix(float3(0.99, 0.995, 1.0), float3(0.50, 0.58, 0.57), tirBand * 0.45);\n"
    "col = mix(col, float3(1.0, 1.0, 1.0), clamp(edgeSpec * 0.55, 0.0, 0.55));\n"
    "_surface.diffuse = float4(col, 1.0);\n"
    "_surface.roughness = 0.028;\n"
    "_surface.transparent = float4(1.0, 1.0, 1.0, alpha);\n";

    return @{SCNShaderModifierEntryPointSurface: surfaceMod};
}

+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)leafPhysiologyModifiers {
    NSString *geoMod = @
    "#pragma arguments\n"
    "float eb_health;\n"
    "float eb_waterStress;\n"
    "float eb_criticalSlowing;\n"
    "float eb_backlit;\n"
    "#pragma body\n"
    "float u = clamp(_geometry.texcoords[0].x, 0.0, 1.0);\n"
    "float v = clamp(_geometry.texcoords[0].y, 0.0, 1.0);\n"
    "// Water stress droops tip downward along leaf length (v)\n"
    "float droop = clamp(eb_waterStress, 0.0, 1.0) * (v * v) * 0.012;\n"
    "_geometry.position.y -= droop;\n"
    "// Low health curls leaf margins inward\n"
    "float edge = abs(u - 0.5) * 2.0;\n"
    "float curl = clamp(1.0 - eb_health, 0.0, 1.0) * (edge * edge) * v * 0.008;\n"
    "_geometry.position.y += curl;\n";

    NSString *surfMod = @
    "#pragma arguments\n"
    "float eb_health;\n"
    "float eb_waterStress;\n"
    "float eb_criticalSlowing;\n"
    "float eb_backlit;\n"
    "#pragma body\n"
    "float h = clamp(eb_health, 0.0, 1.0);\n"
    "float3 healthy = _surface.diffuse.rgb;\n"
    "float3 yellow = float3(0.76, 0.68, 0.22);\n"
    "float3 brown = float3(0.35, 0.22, 0.13);\n"
    "float3 tint = (h >= 0.45) ? mix(yellow, healthy, (h - 0.45) / 0.55) : mix(brown, yellow, h / 0.45);\n"
    "_surface.diffuse.rgb = tint;\n"
    "// Cuticular gloss + critical slowing dulling\n"
    "_surface.roughness = clamp(_surface.roughness + 0.35 * clamp(eb_criticalSlowing, 0.0, 1.0) + 0.22 * (1.0 - h), 0.16, 0.92);\n"
    "// Warm sunlit botanical subsurface scatter stronger toward translucent leaf rim\n"
    "float rim = pow(1.0 - clamp(abs(dot(normalize(_surface.normal), normalize(_surface.view))), 0.0, 1.0), 2.4);\n"
    "_surface.emission.rgb += healthy * float3(0.07, 0.11, 0.03) * clamp(eb_backlit, 0.0, 1.0) * h * (0.45 + 0.55 * rim);\n";

    return @{
        SCNShaderModifierEntryPointGeometry: geoMod,
        SCNShaderModifierEntryPointSurface: surfMod,
    };
}

+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)soilProfileModifiers {
    NSString *surfMod = @
    "#pragma arguments\n"
    "float eb_moisture;\n"
    "float eb_anaerobic;\n"
    "#pragma body\n"
    "float m = clamp(eb_moisture, 0.0, 1.0);\n"
    "float a = clamp(eb_anaerobic, 0.0, 1.0);\n"
    "float2 uv = _surface.diffuseTexcoord;\n"
    "// Organic damp wet-glass meniscus patches vs aerated pockets\n"
    "float wetPatch = smoothstep(0.32, 0.72, 0.5 + 0.30 * sin(uv.x * 19.0 + uv.y * 13.0) + 0.20 * cos(uv.x * 37.0 - uv.y * 23.0));\n"
    "_surface.diffuse.rgb *= mix(1.0, 0.64, m * (0.45 + 0.55 * wetPatch));\n"
    "// Anaerobic sulfidic blackening patches\n"
    "float blotch = sin(uv.x * 14.0) * cos(uv.y * 11.0) * 0.5 + 0.5;\n"
    "float blackFactor = clamp(a * smoothstep(0.32, 0.78, blotch), 0.0, 0.85);\n"
    "_surface.diffuse.rgb = mix(_surface.diffuse.rgb, float3(0.05, 0.06, 0.05), blackFactor);\n"
    "_surface.roughness = clamp(mix(0.94, 0.26, m * wetPatch), 0.22, 0.96);\n";

    return @{SCNShaderModifierEntryPointSurface: surfMod};
}

+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)mossShellModifiers {
    NSString *surfMod = @
    "#pragma arguments\n"
    "float eb_shellIndex;\n"
    "float eb_mossHealth;\n"
    "#pragma body\n"
    "float2 uv = _surface.diffuseTexcoord * 48.0;\n"
    "float2 cell = floor(uv);\n"
    "float2 f = fract(uv) - 0.5;\n"
    "float rnd = fract(sin(dot(cell, float2(91.7, 217.3))) * 43758.5453);\n"
    "float strand = step(eb_shellIndex * 0.22, rnd) * (1.0 - smoothstep(0.18, 0.42, length(f)));\n"
    "float alpha = strand * clamp(eb_mossHealth, 0.05, 1.0);\n"
    "if (alpha < 0.08) { discard_fragment(); }\n"
    "float3 lush = mix(float3(0.16, 0.34, 0.14), float3(0.36, 0.58, 0.26), eb_shellIndex * 0.25 + rnd * 0.3);\n"
    "float3 dry = float3(0.45, 0.42, 0.20);\n"
    "_surface.diffuse.rgb = mix(dry, lush, clamp(eb_mossHealth, 0.0, 1.0));\n"
    "_surface.transparent = float4(1.0, 1.0, 1.0, alpha);\n";

    return @{SCNShaderModifierEntryPointSurface: surfMod};
}

@end
