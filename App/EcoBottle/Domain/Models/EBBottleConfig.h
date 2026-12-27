#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EBDrainageType) { EBDrainageNone = 0, EBDrainageLeca = 1, EBDrainageGravel = 2 };
typedef NS_ENUM(NSInteger, EBLightPosition) {
    EBLightGrowLamp = 0, EBLightWindowIndirect = 1, EBLightWindowDirect = 2, EBLightShaded = 3
};

/// One plant placed in the bottle. `speciesCode` is the EcoCore plant species code (0..15).
@interface EBPlantPlacement : NSObject
@property (nonatomic, readonly) NSInteger speciesCode;
@property (nonatomic, readonly) double xCM;
@property (nonatomic, readonly) double yCM;
@property (nonatomic, readonly) double initLeafGC;
@property (nonatomic, readonly) double initStemGC;
@property (nonatomic, readonly) double initRootGC;
@property (nonatomic, readonly) double initNSCGC;
@property (nonatomic, readonly) double initHeightCM;
@property (nonatomic, readonly) double initCanopyRadiusCM;
- (instancetype)initWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)toDictionary;
@end

/// Immutable bottle creation recipe (maps 1:1 to eco_config_t).
@interface EBBottleConfig : NSObject
@property (nonatomic, readonly) double volumeL;
@property (nonatomic, readonly) double glassThicknessMM;
@property (nonatomic, readonly) double openingDiameterCM;
@property (nonatomic, readonly) double drainageThicknessCM;
@property (nonatomic, readonly) double charcoalThicknessCM;
@property (nonatomic, readonly) double substrateThicknessCM;
@property (nonatomic, readonly) double initialWaterML;
@property (nonatomic, readonly) double initialTempC;
@property (nonatomic, readonly) double initialRH;
@property (nonatomic, readonly) double ambientTempC;
@property (nonatomic, readonly) double lightIntensityUmol;
@property (nonatomic, readonly) double decorWoodGC;
@property (nonatomic, readonly) double decorStoneG;
@property (nonatomic, readonly) NSInteger bottleShape;
@property (nonatomic, readonly) NSInteger drainageType;
@property (nonatomic, readonly) NSInteger barrierType;
@property (nonatomic, readonly) NSInteger lightPos;
@property (nonatomic, readonly) NSInteger initSpringtails;
@property (nonatomic, readonly) NSInteger initIsopods;
@property (nonatomic, readonly) NSInteger initSnails;
@property (nonatomic, readonly) NSInteger initPredators;
/// peat, coco coir, akadama, leaf mold, river sand, forest soil (sums to 1).
@property (nonatomic, readonly, copy) NSArray<NSNumber *> *substrateFracs;
@property (nonatomic, readonly, copy) NSArray<EBPlantPlacement *> *plants;

/// Missing keys fall back to the recommended starter-bottle defaults.
- (instancetype)initWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)toDictionary;
/// Same recipe with selected keys replaced (e.g. @{@"initialWaterML": @(330)}).
- (EBBottleConfig *)configByApplyingOverrides:(NSDictionary *)overrides;

/// Scenario presets used by the P1 validation: "A" starter, "B" overwatered, "C" direct sun, "D" mold.
+ (instancetype)presetNamed:(NSString *)name;
+ (NSArray<NSString *> *)presetNames;
@end

NS_ASSUME_NONNULL_END
