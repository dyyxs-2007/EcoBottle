#import "EBVisualMapper.h"
#include <math.h>

static inline double EBLerp(double a, double b, double t) {
    return a + (b - a) * t;
}

static inline double EBClamp(double v, double lo, double hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

@implementation EBVisualMapper

- (EBVisualState *)visualStateFromPrevious:(EBBottleSnapshot *)prev
                                   current:(EBBottleSnapshot *)curr
                                     alpha:(double)alpha
                                  lightPos:(EBLightPosition)lightPos
                              wallPhaseSec:(double)wallPhaseSec {
    double t = EBClamp(alpha, 0.0, 1.0);
    EBBottleSnapshot *p0 = prev ?: curr;

    double simMin = EBLerp(p0.simTimeMinutes, curr.simTimeMinutes, t);
    double hour = fmod(simMin / 60.0, 24.0);
    if (hour < 0.0) { hour += 24.0; }

    // Diurnal sun elevation & color temperature
    BOOL isDay = (lightPos == EBLightGrowLamp) ? (hour >= 7.0 && hour <= 19.0) : (hour >= 6.0 && hour <= 18.0);
    double dayProgress = isDay ? ((hour - (lightPos == EBLightGrowLamp ? 7.0 : 6.0)) / 12.0) : 0.0;
    double sunSin = isDay ? sin(M_PI * EBClamp(dayProgress, 0.0, 1.0)) : 0.0;

    double elevationRad = 0.35;
    double azimuthRad = 0.0;
    double sunIntensity = 180.0;
    UIColor *sunColor = [UIColor colorWithRed:0.65 green:0.74 blue:0.95 alpha:1.0];
    double ambientIntensity = 220.0;

    if (lightPos == EBLightGrowLamp) {
        elevationRad = 1.28; // nearly overhead desk grow lamp
        azimuthRad = 0.25;
        sunIntensity = isDay ? (760.0 + 180.0 * sunSin) : 340.0;
        sunColor = isDay
            ? [UIColor colorWithRed:1.0 green:0.97 blue:0.93 alpha:1.0]
            : [UIColor colorWithRed:1.0 green:0.93 blue:0.84 alpha:1.0];
        ambientIntensity = isDay ? 320.0 : 240.0;
    } else if (lightPos == EBLightWindowDirect || lightPos == EBLightWindowIndirect) {
        double baseElev = (lightPos == EBLightWindowDirect) ? 0.45 : 0.65;
        elevationRad = baseElev + 0.52 * sunSin;
        azimuthRad = -0.82 + 1.64 * dayProgress;
        double peak = (lightPos == EBLightWindowDirect) ? 980.0 : 540.0;
        sunIntensity = isDay ? (440.0 + peak * sunSin) : 340.0;
        double warmth = 1.0 - sunSin;
        sunColor = isDay
            ? [UIColor colorWithRed:1.0 green:(0.98 - 0.08 * warmth) blue:(0.94 - 0.16 * warmth) alpha:1.0]
            : [UIColor colorWithRed:1.0 green:0.94 blue:0.86 alpha:1.0];
        ambientIntensity = isDay ? (300.0 + 90.0 * sunSin) : 260.0;
    } else {
        // Shaded corner
        elevationRad = 0.85;
        azimuthRad = 0.55;
        sunIntensity = isDay ? 520.0 : 300.0;
        sunColor = isDay
            ? [UIColor colorWithRed:0.94 green:0.96 blue:0.99 alpha:1.0]
            : [UIColor colorWithRed:0.98 green:0.93 blue:0.86 alpha:1.0];
        ambientIntensity = isDay ? 290.0 : 240.0;
    }

    // Light direction vector pointing toward light source (used for plant phototropism)
    SCNVector3 lightDir = SCNVector3Make(
        (float)(cos(elevationRad) * sin(azimuthRad)),
        (float)sin(elevationRad),
        (float)(cos(elevationRad) * cos(azimuthRad))
    );

    double condWater = EBLerp(p0.condensedWaterG, curr.condensedWaterG, t);
    double rh = EBLerp(p0.airRH, curr.airRH, t);
    double condDensity = EBClamp((condWater / 0.20) * 0.72 + MAX(0.0, rh - 0.86) * 2.1, 0.0, 1.0);

    double critIdx = EBLerp(p0.criticalIndex, curr.criticalIndex, t);
    double fogOsc = critIdx * 0.12 * sin(wallPhaseSec * 2.2);
    double dropletPhase = simMin * 0.02 + wallPhaseSec * (condDensity > 0.35 ? 0.35 : 0.06);

    double meanMoisture = EBClamp(EBLerp(p0.meanSoilWFPS, curr.meanSoilWFPS, t), 0.0, 1.0);
    double meanAnaer = EBClamp(EBLerp(p0.meanSoilAnaerobic, curr.meanSoilAnaerobic, t), 0.0, 1.0);
    double meanMold = EBClamp(EBLerp(p0.meanMoldCoverage, curr.meanMoldCoverage, t), 0.0, 1.0);
    double maxMold = EBClamp(EBLerp(p0.maxMoldCoverage, curr.maxMoldCoverage, t), 0.0, 1.0);
    NSInteger springtails = (NSInteger)llround(EBLerp((double)p0.springtailCount, (double)curr.springtailCount, t));
    NSInteger isopods = (NSInteger)llround(EBLerp((double)p0.isopodCount, (double)curr.isopodCount, t));
    NSInteger snails = (NSInteger)llround(EBLerp((double)p0.snailCount, (double)curr.snailCount, t));
    NSInteger predators = (NSInteger)llround(EBLerp((double)p0.predatorCount, (double)curr.predatorCount, t));

    NSMutableArray<EBPlantVisualState *> *plants = [NSMutableArray arrayWithCapacity:curr.plants.count];
    for (NSUInteger i = 0; i < curr.plants.count; ++i) {
        EBPlantSnapshot *cP = curr.plants[i];
        EBPlantSnapshot *pP = (i < p0.plants.count) ? p0.plants[i] : cP;
        EBPlantVisualState *vs = [[EBPlantVisualState alloc]
            initWithPlantID:cP.plantID
               speciesIndex:cP.speciesIndex
                      alive:(cP.alive != 0)
                        xCM:cP.xCM
                        yCM:cP.yCM
                     leafGC:EBLerp(pP.leafGC, cP.leafGC, t)
                     stemGC:EBLerp(pP.stemGC, cP.stemGC, t)
                   heightCM:EBLerp(pP.heightCM, cP.heightCM, t)
             canopyRadiusCM:EBLerp(pP.canopyRadiusCM, cP.canopyRadiusCM, t)
                     health:EBClamp(EBLerp(pP.health, cP.health, t), 0.0, 1.0)
                waterStress:EBClamp(EBLerp(pP.waterStress, cP.waterStress, t), 0.0, 1.0)
             interceptedPAR:EBLerp(pP.interceptedPAR, cP.interceptedPAR, t)];
        [plants addObject:vs];
    }

    EBVisualState *out = [[EBVisualState alloc] initWithSimTimeMinutes:simMin
                                                               hourOfDay:hour
                                                         sunElevationRad:elevationRad
                                                           sunAzimuthRad:azimuthRad
                                                                sunColor:sunColor
                                                            sunIntensity:sunIntensity
                                                        ambientIntensity:ambientIntensity
                                                          lightDirection:lightDir
                                                     condensationDensity:condDensity
                                                       dropletSlidePhase:dropletPhase
                                                       fogOscillationAmp:fogOsc
                                                    criticalSlowingIndex:critIdx
                                                        soilMeanMoisture:meanMoisture
                                                       soilMeanAnaerobic:meanAnaer
                                                        meanMoldCoverage:meanMold
                                                         maxMoldCoverage:maxMold
                                                         springtailCount:springtails
                                                                  plants:plants
                                                            soilWFPSGrid:curr.soilWFPS
                                                       soilAnaerobicGrid:curr.soilAnaerobic
                                                                moldGrid:curr.moldCoverage];
    out.isopodCount = isopods;
    out.snailCount = snails;
    out.predatorCount = predators;
    out.airTempC = EBLerp(p0.airTempC, curr.airTempC, t);
    out.airO2Frac = EBLerp(p0.airO2Frac, curr.airO2Frac, t);
    out.airCO2ppm = EBLerp(p0.airCO2ppm, curr.airCO2ppm, t);
    return out;
}

@end
