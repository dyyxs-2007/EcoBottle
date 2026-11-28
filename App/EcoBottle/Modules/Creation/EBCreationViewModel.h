#import <Foundation/Foundation.h>
#import "EBBottleConfig.h"
#import "EBBottleRecord.h"
#import "EBBottleStoreProtocol.h"
#import "EBSpeciesRepository.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EBCreationStep) {
    EBCreationStepBottle = 0,
    EBCreationStepLayers = 1,
    EBCreationStepSubstrate = 2,
    EBCreationStepPlanting = 3,
    EBCreationStepFaunaWater = 4,
    EBCreationStepEnvironment = 5,
    EBCreationStepSeal = 6,
};

@interface EBMutablePlantPlacement : NSObject
@property (nonatomic) NSInteger speciesCode;
@property (nonatomic) double xCM;
@property (nonatomic) double yCM;
@property (nonatomic) double initHeightCM;
@property (nonatomic) double initCanopyRadiusCM;
@property (nonatomic) double initLeafGC;
@property (nonatomic) double initStemGC;
@property (nonatomic) double initRootGC;
@property (nonatomic) double initNSCGC;
- (EBPlantPlacement *)toImmutablePlacement;
@end

@interface EBCreationViewModel : NSObject
@property (nonatomic, readonly) EBCreationStep currentStep;
@property (nonatomic, readonly, copy) NSString *stepTitle;
@property (nonatomic, readonly, copy) NSString *notebookTipTitle;
@property (nonatomic, readonly, copy) NSString *notebookTipBody;

@property (nonatomic, copy) NSString *bottleName;
@property (nonatomic) NSInteger bottleShape;         // 0=sphere, 1=cylinder, 2=wine
@property (nonatomic) double volumeL;
@property (nonatomic) NSInteger drainageType;        // 0=none, 1=leca, 2=gravel
@property (nonatomic) double drainageThicknessCM;
@property (nonatomic) NSInteger barrierType;         // 0=none, 1=nonwoven, 2=sphagnum
@property (nonatomic) double charcoalThicknessCM;
@property (nonatomic) double substrateThicknessCM;
@property (nonatomic, readonly, copy) NSArray<NSNumber *> *substrateFracs; // 6 elements summing to 1.0
@property (nonatomic, readonly, copy) NSArray<EBMutablePlantPlacement *> *plants;

@property (nonatomic) NSInteger initSpringtails;
@property (nonatomic) NSInteger initIsopods;
@property (nonatomic) double initialWaterML;
@property (nonatomic) double ambientTempC;
@property (nonatomic) NSInteger deskSlot;
@property (nonatomic) EBLightPosition lightPos;
@property (nonatomic) double lightIntensityUmol;
@property (nonatomic) uint64_t customSeed;

// Computed substrate radar metrics (0...1)
@property (nonatomic, readonly) double radarWaterRetention;
@property (nonatomic, readonly) double radarPorosity;
@property (nonatomic, readonly) double radarOrganicMatter;
@property (nonatomic, readonly) double radarDrainage;
@property (nonatomic, readonly) double innerRadiusCM;
@property (nonatomic, readonly) double estimatedWFPSPercent;

@property (nonatomic, readonly, strong) EBSpeciesRepository *speciesRepository;
@property (nonatomic, readonly, copy) NSDictionary<NSNumber *, NSNumber *> *cuttingInventory;

- (instancetype)initWithBottleStore:(id<EBBottleStoreProtocol>)store
                  speciesRepository:(EBSpeciesRepository *)species
                           deskSlot:(NSInteger)deskSlot
                      prefillConfig:(nullable EBBottleConfig *)prefillConfig NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (BOOL)canAdvance;
- (void)goNextStep;
- (void)goPreviousStep;
- (void)jumpToStep:(EBCreationStep)step;

/// Updates substrate fraction at index (0...5) and re-normalizes remaining fractions so sum == 1.0.
- (void)setSubstrateFraction:(double)value atIndex:(NSInteger)index;

- (BOOL)canPlaceSpeciesCode:(NSInteger)speciesCode
                        atX:(double)xCM
                        atY:(double)yCM
                ignoreIndex:(NSInteger)ignoreIndex
                     reason:(NSString *_Nullable *_Nullable)outReason;

- (BOOL)addPlantWithSpeciesCode:(NSInteger)speciesCode atX:(double)xCM atY:(double)yCM error:(NSError **)error;
- (BOOL)movePlantAtIndex:(NSInteger)index toX:(double)xCM toY:(double)yCM error:(NSError **)error;
- (BOOL)slideAndMovePlantAtIndex:(NSInteger)index
                         targetX:(double)xCM
                         targetY:(double)yCM
                       outFinalX:(double *_Nullable)outX
                       outFinalY:(double *_Nullable)outY;
- (void)removePlantAtIndex:(NSInteger)index;
- (void)applyRecommendedPlanting;

- (EBBottleConfig *)buildConfig;
- (nullable EBBottleRecord *)sealAndCreateBottleWithError:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
