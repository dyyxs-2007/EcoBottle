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
    "float rimFade = smoothstep(0.0, 0.045, ndv);\n"
    "// Soft borosilicate optical Fresnel + delicate pale-jade edge refraction (zero pinpoint glints)\n"
    "float fresnel = pow(1.0 - ndv, 4.4);\n"
    "float tirBand = smoothstep(0.30, 0.11, ndv) * smoothstep(0.015, 0.09, ndv);\n"
    "float edgeSpec = pow(1.0 - ndv, 6.4) * (0.45 + 0.55 * rimFade);\n"
    "// Broad, silky curved-window reflection ribbon in view space (smooth area reflection, never sharp dots)\n"
    "float3 refl = reflect(-v, n);\n"
    "float winLeft = exp(-pow((refl.x + 0.58) * 3.1, 2.0)) * smoothstep(-0.35, 0.15, refl.y) * smoothstep(0.92, 0.35, refl.y);\n"
    "float winRight = exp(-pow((refl.x - 0.66) * 4.2, 2.0)) * smoothstep(-0.25, 0.20, refl.y) * smoothstep(0.85, 0.32, refl.y);\n"
    "float softWindowSheen = clamp(winLeft * 0.13 + winRight * 0.06, 0.0, 0.16) * (0.35 + 0.65 * (1.0 - ndv));\n"
    "float2 uv = _surface.diffuseTexcoord;\n"
    "// Smooth silky interior condensation restricted away from silhouette curves\n"
    "float mistZone = smoothstep(0.42, 0.58, uv.y) * smoothstep(0.86, 0.72, uv.y) * smoothstep(0.24, 0.54, ndv);\n"
    "float fogWave = 0.55 + 0.45 * sin(uv.x * 12.0 + uv.y * 9.0 + eb_dropletPhase * 0.15) * cos(uv.x * 7.0 - uv.y * 6.0 + eb_tapShake * 0.25);\n"
    "float cond = clamp(eb_condensation - 0.15, 0.0, 1.0);\n"
    "float fogAmt = clamp((cond + eb_fogOsc * 0.5) * fogWave * mistZone, 0.0, 0.15);\n"
    "// Subtle lower soil-contact capillary meniscus sheen\n"
    "float wetWall = smoothstep(0.06, 0.14, uv.y) * smoothstep(0.32, 0.22, uv.y) * clamp(eb_condensation * 1.1, 0.0, 1.0) * smoothstep(0.18, 0.55, ndv);\n"
    "float alpha = clamp(0.012 + tirBand * 0.13 + fresnel * 0.19 + edgeSpec * 0.12 + softWindowSheen * 0.62 + fogAmt * 0.14 + wetWall * 0.020, 0.012, 0.34) * (0.86 + 0.14 * rimFade);\n"
    "float3 col = mix(float3(0.95, 0.98, 0.97), float3(0.35, 0.48, 0.44), tirBand * 0.50);\n"
    "col = mix(col, float3(0.99, 0.995, 0.985), clamp(edgeSpec * 0.42 + softWindowSheen * 2.2, 0.0, 0.58));\n"
    "col = mix(col, float3(0.98, 0.99, 1.0), clamp(fogAmt * 1.6, 0.0, 0.65));\n"
    "_surface.diffuse = float4(col, 1.0);\n"
    "_surface.roughness = clamp(0.068 + fogAmt * 0.28 - wetWall * 0.010, 0.058, 0.32);\n"
    "_surface.transparent = float4(1.0, 1.0, 1.0, alpha);\n";

    return @{SCNShaderModifierEntryPointSurface: surfaceMod};
}

+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)crystalGlassModifiers {
    NSString *surfaceMod = @
    "#pragma body\n"
    "float3 n = normalize(_surface.normal);\n"
    "float3 v = normalize(_surface.view);\n"
    "float ndv = clamp(abs(dot(n, v)), 0.0, 1.0);\n"
    "float rimFade = smoothstep(0.0, 0.045, ndv);\n"
    "float fresnel = pow(1.0 - ndv, 4.8);\n"
    "float tirBand = smoothstep(0.28, 0.10, ndv) * smoothstep(0.015, 0.08, ndv);\n"
    "float edgeSpec = pow(1.0 - ndv, 6.8) * (0.45 + 0.55 * rimFade);\n"
    "float3 refl = reflect(-v, n);\n"
    "float winLeft = exp(-pow((refl.x + 0.58) * 3.1, 2.0)) * smoothstep(-0.35, 0.15, refl.y) * smoothstep(0.92, 0.35, refl.y);\n"
    "float softWindowSheen = clamp(winLeft * 0.10, 0.0, 0.12) * (0.35 + 0.65 * (1.0 - ndv));\n"
    "float alpha = clamp(0.010 + tirBand * 0.10 + fresnel * 0.16 + edgeSpec * 0.10 + softWindowSheen * 0.45, 0.010, 0.25) * (0.86 + 0.14 * rimFade);\n"
    "float3 col = mix(float3(0.95, 0.98, 0.97), float3(0.36, 0.49, 0.45), tirBand * 0.44);\n"
    "col = mix(col, float3(0.99, 0.995, 0.985), clamp(edgeSpec * 0.38 + softWindowSheen * 1.8, 0.0, 0.46));\n"
    "_surface.diffuse = float4(col, 1.0);\n"
    "_surface.roughness = 0.072;\n"
    "_surface.transparent = float4(1.0, 1.0, 1.0, alpha);\n";

    return @{SCNShaderModifierEntryPointSurface: surfaceMod};
}

+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)architecturalWindowGlassModifiers {
    // Museum low-iron sliding pavilion glass: whisper-subtle Fresnel edge reflection, ZERO milky vertical streaks!
    NSString *surfaceMod = @
    "#pragma body\n"
    "float3 n = normalize(_surface.normal);\n"
    "float3 v = normalize(_surface.view);\n"
    "float ndv = clamp(abs(dot(n, v)), 0.0, 1.0);\n"
    "float fresnel = pow(1.0 - ndv, 4.2);\n"
    "float alpha = clamp(0.010 + fresnel * 0.075, 0.010, 0.095);\n"
    "_surface.diffuse = float4(0.94, 0.98, 0.96, 1.0);\n"
    "_surface.roughness = 0.04;\n"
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
    "_surface.roughness = clamp(_surface.roughness + 0.35 * clamp(eb_criticalSlowing, 0.0, 1.0) + 0.22 * (1.0 - h), 0.22, 0.88);\n"
    "// Warm sunlit botanical subsurface scatter stronger toward translucent leaf rim & grazing angles\n"
    "float rim = pow(1.0 - clamp(abs(dot(normalize(_surface.normal), normalize(_surface.view))), 0.0, 1.0), 2.2);\n"
    "float marginGlow = smoothstep(0.55, 1.0, abs(_surface.diffuseTexcoord.x - 0.5) * 2.0);\n"
    "_surface.emission.rgb += healthy * float3(0.25, 0.37, 0.09) * clamp(eb_backlit, 0.0, 1.0) * h * (0.22 + 0.46 * rim + 0.26 * marginGlow);\n";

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
    "// Multi-frequency capillary wet-glass contact patches vs dry matte aerated soil pockets\n"
    "float macroWet = 0.50 + 0.28 * sin(uv.x * 13.0 + uv.y * 9.0) + 0.22 * cos(uv.x * 23.0 - uv.y * 17.0);\n"
    "float microCap = 0.50 + 0.30 * sin(uv.x * 57.0 - uv.y * 41.0) + 0.20 * cos(uv.x * 89.0 + uv.y * 63.0);\n"
    "float wetPatch = smoothstep(0.28, 0.76, mix(macroWet, microCap, 0.38));\n"
    "float sideWall = 1.0 - clamp(abs(dot(normalize(_surface.normal), float3(0.0, 1.0, 0.0))), 0.0, 1.0);\n"
    "_surface.diffuse.rgb *= mix(1.0, 0.58, m * (0.40 + 0.60 * wetPatch)) * mix(1.0, 0.86, m * sideWall);\n"
    "// Anaerobic sulfidic blackening patches\n"
    "float blotch = sin(uv.x * 14.0) * cos(uv.y * 11.0) * 0.5 + 0.5;\n"
    "float blackFactor = clamp(a * smoothstep(0.32, 0.78, blotch), 0.0, 0.85);\n"
    "_surface.diffuse.rgb = mix(_surface.diffuse.rgb, float3(0.05, 0.06, 0.05), blackFactor);\n"
    "_surface.roughness = clamp(_surface.roughness * mix(1.06, 0.42, m * wetPatch), 0.34, 0.96);\n";

    return @{SCNShaderModifierEntryPointSurface: surfMod};
}

+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)mossShellModifiers {
    NSString *surfMod = @
    "#pragma arguments\n"
    "float eb_shellIndex;\n"
    "float eb_mossHealth;\n"
    "#pragma body\n"
    "float sh = clamp(eb_shellIndex, 0.0, 1.0);\n"
    "float health = clamp(eb_mossHealth, 0.05, 1.0);\n"
    "// Dual high-density jittered organic cellular rosettes for velvety micro-bryophyte fuzz\n"
    "float2 uv1 = _surface.diffuseTexcoord * 40.0;\n"
    "float2 c1 = floor(uv1);\n"
    "float2 f1 = fract(uv1) - 0.5;\n"
    "float rnd1 = fract(sin(dot(c1, float2(91.7, 217.3))) * 43758.5453);\n"
    "float rnd1b = fract(sin(dot(c1, float2(157.3, 43.9))) * 29483.1721);\n"
    "float2 p1 = f1 - float2(rnd1 - 0.5, rnd1b - 0.5) * 0.40;\n"
    "float ang1 = atan2(p1.y, p1.x);\n"
    "float star1 = 0.74 + 0.26 * cos(5.0 * ang1 + rnd1 * 6.28318);\n"
    "float rLim1 = mix(0.56, 0.22, sh) * star1;\n"
    "float d1 = length(p1) / max(0.05, rLim1);\n"
    "float cov1 = (1.0 - smoothstep(0.62, 1.02, d1)) * step(sh * 0.58, rnd1);\n"
    "\n"
    "float2 uv2 = _surface.diffuseTexcoord * 56.0 + float2(7.3, 13.1);\n"
    "float2 c2 = floor(uv2);\n"
    "float2 f2 = fract(uv2) - 0.5;\n"
    "float rnd2 = fract(sin(dot(c2, float2(129.1, 311.7))) * 37195.8419);\n"
    "float rnd2b = fract(sin(dot(c2, float2(61.9, 193.7))) * 51827.3917);\n"
    "float2 p2 = f2 - float2(rnd2 - 0.5, rnd2b - 0.5) * 0.42;\n"
    "float ang2 = atan2(p2.y, p2.x);\n"
    "float star2 = 0.74 + 0.26 * cos(5.0 * ang2 + rnd2 * 6.28318);\n"
    "float rLim2 = mix(0.54, 0.20, sh) * star2;\n"
    "float d2 = length(p2) / max(0.05, rLim2);\n"
    "float cov2 = (1.0 - smoothstep(0.60, 1.02, d2)) * step(sh * 0.58, rnd2);\n"
    "\n"
    "float alpha = max(cov1, cov2) * mix(0.65, 1.0, health);\n"
    "if (alpha < 0.22) { discard_fragment(); }\n"
    "\n"
    "float tipRand = (cov1 >= cov2) ? rnd1b : rnd2b;\n"
    "float3 colLow = float3(0.05, 0.14, 0.03);\n"
    "float3 colMid = float3(0.12, 0.26, 0.06);\n"
    "float3 colTip = float3(0.23, 0.38, 0.11);\n"
    "float3 healthyCol = (sh < 0.55) ? mix(colLow, colMid, sh / 0.55) : mix(colMid, colTip, (sh - 0.55) / 0.45);\n"
    "healthyCol *= (0.86 + 0.28 * tipRand);\n"
    "float3 dryCol = float3(0.42, 0.39, 0.18);\n"
    "float3 finalCol = mix(dryCol, healthyCol, clamp(eb_mossHealth, 0.0, 1.0));\n"
    "float ndv = clamp(abs(dot(normalize(_surface.normal), normalize(_surface.view))), 0.0, 1.0);\n"
    "float sheen = pow(1.0 - ndv, 2.2) * 0.09 * clamp(eb_mossHealth, 0.0, 1.0);\n"
    "_surface.diffuse.rgb = finalCol + float3(sheen * 0.85, sheen * 1.05, sheen * 0.35);\n"
    "_surface.transparent = float4(1.0, 1.0, 1.0, 1.0);\n";

    return @{SCNShaderModifierEntryPointSurface: surfMod};
}

+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)mountainCreekWaterModifiers {
    // Calm, transparent, forest-shaded Kyoto mountain creek (matches Concept C photography: ZERO white mirror glare!):
    // clear olive-brown shallow stream showing dark wet riverbed pebbles + soft green canopy ripples + delicate sparse cascade foam!
    NSString *surfMod = @
    "#pragma arguments\n"
    "float3 eb_waterTint;\n"
    "float3 eb_foamColor;\n"
    "#pragma body\n"
    "float2 uv = _surface.diffuseTexcoord;\n"
    "float streamY = -5.5 + (1.0 - uv.y) * 21.0;\n"
    "float t = scn_frame.time;\n"
    "// Gentle dual-layer downstream ripples\n"
    "float2 p1 = float2(uv.x * 10.5, streamY * 2.2 + t * 1.25);\n"
    "float2 p2 = float2(uv.x * 17.0 + 3.7, streamY * 3.8 + t * 1.95);\n"
    "float w1 = sin(p1.x * 2.0 + p1.y * 1.8 + sin(p1.y * 0.80) * 1.3);\n"
    "float w2 = cos(p2.x * 1.6 - p2.y * 2.1 + cos(p2.x * 0.85) * 1.1);\n"
    "float w3 = sin((uv.x * 26.0 - streamY * 5.2) - t * 2.4);\n"
    "float ripple = (w1 * 0.48 + w2 * 0.34 + w3 * 0.18);\n"
    "// Subtle normal perturbation for organic shaded ripples (no blinding mirror glint!)\n"
    "float3 n0 = normalize(_surface.normal);\n"
    "float3 nPert = normalize(n0 + float3(w1 * 0.08 + w3 * 0.03, 0.0, w2 * 0.08 - w3 * 0.03));\n"
    "_surface.normal = nPert;\n"
    "float3 v = normalize(_surface.view);\n"
    "float ndv = clamp(abs(dot(nPert, v)), 0.0, 1.0);\n"
    "float fresnel = pow(1.0 - ndv, 3.4);\n"
    "// Delicate sparse whitewater ribbons ONLY at narrow stepped rock drops (~12-18% of surface, never flooding whole creek!)\n"
    "float rapid = exp(-pow(streamY - 2.95, 2.0) * 3.2) * 0.82\n"
    "            + exp(-pow(streamY - 4.45, 2.0) * 2.8) * 0.92\n"
    "            + exp(-pow(streamY - 6.15, 2.0) * 2.6) * 0.88\n"
    "            + exp(-pow(streamY - 7.75, 2.0) * 2.4) * 0.84\n"
    "            + exp(-pow(streamY - 9.60, 2.0) * 2.2) * 0.78;\n"
    "float bankDist = abs(uv.x - 0.5) * 2.0;\n"
    "float edgeFoam = smoothstep(0.76, 0.98, bankDist) * 0.36;\n"
    "float fStreak1 = 0.5 + 0.5 * sin(uv.x * 18.0 + sin(streamY * 2.8 + t * 1.8) * 2.2 + streamY * 3.6 + t * 2.2);\n"
    "float fStreak2 = 0.5 + 0.5 * cos(uv.x * 29.0 - streamY * 5.2 - t * 2.9 + w1 * 1.1);\n"
    "float foamField = clamp(rapid * (1.0 - 0.15 * bankDist) + edgeFoam, 0.0, 1.05) * (0.28 + 0.72 * fStreak1 * fStreak2);\n"
    "float foam = smoothstep(0.56, 0.82, foamField);\n"
    "// Deep forest-shaded translucent water showing dark pebbles beneath; soft muted canopy tint on Fresnel\n"
    "float3 canopyRefl = eb_waterTint * 2.1 + float3(0.05, 0.08, 0.06);\n"
    "float3 shallowWater = mix(eb_waterTint * 0.72, canopyRefl, clamp(fresnel * 0.70 + ripple * 0.08, 0.0, 0.72));\n"
    "float3 col = mix(shallowWater, eb_foamColor, foam * 0.84);\n"
    "float alpha = clamp(0.28 + fresnel * 0.30 + foam * 0.52, 0.24, 0.84);\n"
    "_surface.diffuse = float4(col, 1.0);\n"
    "_surface.roughness = mix(0.20, 0.68, foam);\n"
    "_surface.emission = float4(0.0, 0.0, 0.0, 1.0);\n"
    "_surface.transparent = float4(1.0, 1.0, 1.0, alpha);\n";

    NSString *fragMod = @
    "#pragma arguments\n"
    "float3 eb_mistColor;\n"
    "float eb_mistStrength;\n"
    "#pragma body\n"
    "float dist = length(_surface.position);\n"
    "float mist = smoothstep(11.5, 26.0, dist) * clamp(eb_mistStrength, 0.0, 0.65);\n"
    "_output.color.rgb = mix(_output.color.rgb, eb_mistColor, mist);\n";

    return @{
        SCNShaderModifierEntryPointSurface: surfMod,
        SCNShaderModifierEntryPointFragment: fragMod,
    };
}

+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)exteriorAerialMistModifiers {
    NSString *fragMod = @
    "#pragma arguments\n"
    "float3 eb_mistColor;\n"
    "float eb_mistStrength;\n"
    "#pragma body\n"
    "float dist = length(_surface.position);\n"
    "float mist = smoothstep(11.5, 26.0, dist) * clamp(eb_mistStrength, 0.0, 0.65);\n"
    "_output.color.rgb = mix(_output.color.rgb, eb_mistColor, mist);\n";

    return @{SCNShaderModifierEntryPointFragment: fragMod};
}

+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)exteriorFoliageMistModifiers {
    // Crisp alpha-cutout + rich velvety matte Kyoto forest greens + restrained far-valley aerial depth (zero milky near fog!)
    NSString *surfMod = @
    "#pragma arguments\n"
    "float eb_foliageGlow;\n"
    "#pragma body\n"
    "if (_surface.diffuse.a < 0.42) { discard_fragment(); }\n"
    "_surface.roughness = 0.82;\n"
    "_surface.emission.rgb += _surface.diffuse.rgb * float3(0.35, 0.52, 0.18) * clamp(eb_foliageGlow, 0.0, 0.08);\n";

    NSString *fragMod = @
    "#pragma arguments\n"
    "float3 eb_mistColor;\n"
    "float eb_mistStrength;\n"
    "#pragma body\n"
    "float dist = length(_surface.position);\n"
    "float mist = smoothstep(11.5, 26.0, dist) * clamp(eb_mistStrength, 0.0, 0.65);\n"
    "_output.color.rgb = mix(_output.color.rgb, eb_mistColor, mist);\n";

    return @{
        SCNShaderModifierEntryPointSurface: surfMod,
        SCNShaderModifierEntryPointFragment: fragMod,
    };
}

@end
