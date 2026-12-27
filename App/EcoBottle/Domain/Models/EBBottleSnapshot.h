#import <Foundation/Foundation.h>
#import "eco_core.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EBBottleStatus) {
    EBBottleStatusHealthy = 0, EBBottleStatusWarning = 1, EBBottleStatusEndangered = 2, EBBottleStatusCollapsed = 3
};

@interface EBConservationReport : NSObject
@property (nonatomic, readonly) double initialCarbonG;
@property (nonatomic, readonly) double currentCarbonG;
@property (nonatomic, readonly) double relErrCarbon;
@property (nonatomic, readonly) double initialOxygenMol;
@property (nonatomic, readonly) double currentOxygenMol;
@property (nonatomic, readonly) double relErrOxygen;
@property (nonatomic, readonly) double initialWaterEquivG;
@property (nonatomic, readonly) double currentWaterEquivG;
@property (nonatomic, readonly) double relErrWater;
@property (nonatomic, readonly) BOOL passed;
- (instancetype)initWithCReport:(const eco_conservation_report_t *)report;
- (instancetype)initWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)toDictionary;
@end

@interface EBPlantSnapshot : NSObject
@property (nonatomic, readonly) NSInteger plantID;
@property (nonatomic, readonly) NSInteger speciesIndex;
@property (nonatomic, readonly) NSInteger alive;
@property (nonatomic, readonly) double xCM;
@property (nonatomic, readonly) double yCM;
@property (nonatomic, readonly) double leafGC;
@property (nonatomic, readonly) double stemGC;
@property (nonatomic, readonly) double rootGC;
@property (nonatomic, readonly) double nscGC;
@property (nonatomic, readonly) double heightCM;
@property (nonatomic, readonly) double canopyRadiusCM;
@property (nonatomic, readonly) double leafAreaCM2;
@property (nonatomic, readonly) double health;
@property (nonatomic, readonly) double waterStress;
@property (nonatomic, readonly) double lightStress;
@property (nonatomic, readonly) double toxinStress;
@property (nonatomic, readonly) double interceptedPAR;
- (instancetype)initWithCPlant:(const eco_plant_snapshot_t *)plant;
- (instancetype)initWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)toDictionary;
@end

/// Immutable snapshot of one bottle at one simulation instant (thread-safe to share with the UI).
@interface EBBottleSnapshot : NSObject
@property (nonatomic, readonly) double simTimeMinutes;
@property (nonatomic, readonly) uint64_t stepCount;
@property (nonatomic, readonly) double airO2Frac;
@property (nonatomic, readonly) double airCO2ppm;
@property (nonatomic, readonly) double airRH;
@property (nonatomic, readonly) double airTempC;
@property (nonatomic, readonly) double glassTempC;
@property (nonatomic, readonly) double condensedWaterG;
@property (nonatomic, readonly) double totalSoilWaterG;
@property (nonatomic, readonly) double meanSoilWFPS;
@property (nonatomic, readonly) double meanSoilAnaerobic;
@property (nonatomic, readonly) double meanSoilToxGC;
@property (nonatomic, readonly) double charcoalRemainingFrac;
@property (nonatomic, readonly) double meanMoldCoverage;
@property (nonatomic, readonly) double maxMoldCoverage;
@property (nonatomic, readonly) double totalPlantCarbonG;
@property (nonatomic, readonly) double criticalIndex;
@property (nonatomic, readonly) double weatherTempOffsetC;
@property (nonatomic, readonly) double weatherLightMult;
@property (nonatomic, readonly) NSInteger springtailCount;
@property (nonatomic, readonly) NSInteger isopodCount;
@property (nonatomic, readonly) NSInteger snailCount;
@property (nonatomic, readonly) NSInteger predatorCount;
@property (nonatomic, readonly) NSInteger livingPlantCount;
@property (nonatomic, readonly) NSInteger plantCount;
@property (nonatomic, readonly) NSInteger status;
@property (nonatomic, readonly, strong) EBConservationReport *conservation;
@property (nonatomic, readonly, copy) NSArray<EBPlantSnapshot *> *plants;
/// 3 x 8 x 8 doubles (layer, y, x); empty when restored from the database.
@property (nonatomic, readonly, copy) NSData *soilWFPS;
@property (nonatomic, readonly, copy) NSData *soilAnaerobic;
/// 8 x 8 doubles.
@property (nonatomic, readonly, copy) NSData *moldCoverage;

- (instancetype)initWithCSnapshot:(const eco_snapshot_t *)snapshot;
- (instancetype)initWithDictionary:(NSDictionary *)dictionary;
/// Scalar fields + plants + conservation (grids are not serialized).
- (NSDictionary *)toDictionary;
@end

NS_ASSUME_NONNULL_END
