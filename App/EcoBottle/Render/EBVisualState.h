#import <UIKit/UIKit.h>
#import <SceneKit/SceneKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface EBPlantVisualState : NSObject
@property (nonatomic, readonly) NSInteger plantID;
@property (nonatomic, readonly) NSInteger speciesIndex;
@property (nonatomic, readonly) BOOL alive;
@property (nonatomic, readonly) double xCM;
@property (nonatomic, readonly) double yCM;
@property (nonatomic, readonly) double leafGC;
@property (nonatomic, readonly) double stemGC;
@property (nonatomic, readonly) double heightCM;
@property (nonatomic, readonly) double canopyRadiusCM;
@property (nonatomic, readonly) double health;
@property (nonatomic, readonly) double waterStress;
@property (nonatomic, readonly) double interceptedPAR;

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
                 interceptedPAR:(double)interceptedPAR;
@end

/// Immutable interpolated visual state consumed by EBBottleSceneBuilder every frame.
@interface EBVisualState : NSObject
@property (nonatomic, readonly) double simTimeMinutes;
@property (nonatomic, readonly) double hourOfDay;
@property (nonatomic, readonly) double sunElevationRad;
@property (nonatomic, readonly) double sunAzimuthRad;
@property (nonatomic, readonly, strong) UIColor *sunColor;
@property (nonatomic, readonly) double sunIntensity;
@property (nonatomic, readonly) double ambientIntensity;
@property (nonatomic, readonly) SCNVector3 lightDirection;

@property (nonatomic, readonly) double condensationDensity;
@property (nonatomic, readonly) double dropletSlidePhase;
@property (nonatomic, readonly) double fogOscillationAmp;
@property (nonatomic, readonly) double criticalSlowingIndex;

@property (nonatomic, readonly) double soilMeanMoisture;
@property (nonatomic, readonly) double soilMeanAnaerobic;
@property (nonatomic, readonly) double meanMoldCoverage;
@property (nonatomic, readonly) double maxMoldCoverage;
@property (nonatomic, readonly) NSInteger springtailCount;
@property (nonatomic) NSInteger isopodCount;
@property (nonatomic) NSInteger snailCount;
@property (nonatomic) NSInteger predatorCount;
@property (nonatomic) double airTempC;
@property (nonatomic) double airO2Frac;
@property (nonatomic) double airCO2ppm;

@property (nonatomic, readonly, copy) NSArray<EBPlantVisualState *> *plants;
/// 3 x 8 x 8 doubles.
@property (nonatomic, readonly, copy) NSData *soilWFPSGrid;
@property (nonatomic, readonly, copy) NSData *soilAnaerobicGrid;
/// 8 x 8 doubles.
@property (nonatomic, readonly, copy) NSData *moldGrid;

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
                              moldGrid:(NSData *)moldGrid;
@end

NS_ASSUME_NONNULL_END
