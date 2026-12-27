#import "EBVisualState.h"

@implementation EBPlantVisualState

- (instancetype)initWithPlantID:(NSInteger)plantID
                   speciesIndex:(NSInteger)speciesIndex
                          alive:(BOOL)alive
                            xCM:(double)xCM
                            yCM:(double)yCM
                         leafGC:(double)leafGC
                         stemGC:(double)stemGC
                       heightCM:(double)heightCM
                 canopyRadiusCM:(double)canopyRadiusCM
                         health:(double)health
                    waterStress:(double)waterStress
                 interceptedPAR:(double)interceptedPAR {
    self = [super init];
    if (self) {
        _plantID = plantID;
        _speciesIndex = speciesIndex;
        _alive = alive;
        _xCM = xCM;
        _yCM = yCM;
        _leafGC = leafGC;
        _stemGC = stemGC;
        _heightCM = heightCM;
        _canopyRadiusCM = canopyRadiusCM;
        _health = health;
        _waterStress = waterStress;
        _interceptedPAR = interceptedPAR;
    }
    return self;
}

@end

@implementation EBVisualState

- (instancetype)initWithSimTimeMinutes:(double)simTimeMinutes
                             hourOfDay:(double)hourOfDay
                       sunElevationRad:(double)sunElevationRad
                         sunAzimuthRad:(double)sunAzimuthRad
                              sunColor:(UIColor *)sunColor
                          sunIntensity:(double)sunIntensity
                      ambientIntensity:(double)ambientIntensity
                        lightDirection:(SCNVector3)lightDirection
                   condensationDensity:(double)condensationDensity
                     dropletSlidePhase:(double)dropletSlidePhase
                     fogOscillationAmp:(double)fogOscillationAmp
                  criticalSlowingIndex:(double)criticalSlowingIndex
                      soilMeanMoisture:(double)soilMeanMoisture
                     soilMeanAnaerobic:(double)soilMeanAnaerobic
                      meanMoldCoverage:(double)meanMoldCoverage
                       maxMoldCoverage:(double)maxMoldCoverage
                       springtailCount:(NSInteger)springtailCount
                                plants:(NSArray<EBPlantVisualState *> *)plants
                          soilWFPSGrid:(NSData *)soilWFPSGrid
                     soilAnaerobicGrid:(NSData *)soilAnaerobicGrid
                              moldGrid:(NSData *)moldGrid {
    self = [super init];
    if (self) {
        _simTimeMinutes = simTimeMinutes;
        _hourOfDay = hourOfDay;
        _sunElevationRad = sunElevationRad;
        _sunAzimuthRad = sunAzimuthRad;
        _sunColor = sunColor;
        _sunIntensity = sunIntensity;
        _ambientIntensity = ambientIntensity;
        _lightDirection = lightDirection;
        _condensationDensity = condensationDensity;
        _dropletSlidePhase = dropletSlidePhase;
        _fogOscillationAmp = fogOscillationAmp;
        _criticalSlowingIndex = criticalSlowingIndex;
        _soilMeanMoisture = soilMeanMoisture;
        _soilMeanAnaerobic = soilMeanAnaerobic;
        _meanMoldCoverage = meanMoldCoverage;
        _maxMoldCoverage = maxMoldCoverage;
        _springtailCount = springtailCount;
        _airTempC = 22.0;
        _airO2Frac = 0.208;
        _airCO2ppm = 420.0;
        _plants = [plants copy];
        _soilWFPSGrid = [soilWFPSGrid copy];
        _soilAnaerobicGrid = [soilAnaerobicGrid copy];
        _moldGrid = [moldGrid copy];
    }
    return self;
}

@end
