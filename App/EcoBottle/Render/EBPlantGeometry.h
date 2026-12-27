#import <SceneKit/SceneKit.h>
#import "EBVisualState.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EBPlantGrowthMode) {
    EBPlantGrowthRosette = 0,  // Golden-angle phyllotaxis (137.508 deg)
    EBPlantGrowthLSystem = 1,  // Tiered L-system fronds / creeping branches
    EBPlantGrowthMossCushion = 2
};

/// Lightweight snapshot of a neighboring plant used for gap-seeking phototropism & crown shyness avoidance.
@interface EBPlantNeighborInfo : NSObject
@property (nonatomic) NSInteger plantID;
@property (nonatomic) float x;
@property (nonatomic) float z;
@property (nonatomic) float baseY;
@property (nonatomic) float topY;
@property (nonatomic) float canopyRadiusM;
@property (nonatomic) BOOL alive;
@end

/// Manages one procedurally-grown plant SCNNode with pooled incremental leaves and phototropic stem bending.
@interface EBPlantNode : NSObject
@property (nonatomic, readonly) NSInteger plantID;
@property (nonatomic, readonly) NSInteger speciesCode;
@property (nonatomic, readonly) EBPlantGrowthMode growthMode;
@property (nonatomic, readonly, strong) SCNNode *rootNode;
/// Total pre-allocated leaf nodes in the pool (invariant across frames -> zero per-frame allocation).
@property (nonatomic, readonly) NSUInteger leafPoolCapacity;
@property (nonatomic, readonly) NSUInteger activeLeafCount;
@property (nonatomic, readonly) float currentStemBendAngle;
/// Upper vertical bound inside glass container so tall stems stay beneath the cork.
@property (nonatomic) float maxStemHeightM;
/// Optional wall-radius callback in bottle coordinates (y in meters) to prevent leaf-glass clipping.
@property (nonatomic, copy, nullable) float (^wallRadiusAtY)(float y);
/// Optional local topsoil Y elevation callback to prevent lower leaves from stabbing into soil.
@property (nonatomic, copy, nullable) float (^floorYAtXZ)(float x, float z);
/// Neighboring plants in the same bottle for gap-seeking leaning & inter-plant crown avoidance.
@property (nonatomic, copy, nullable) NSArray<EBPlantNeighborInfo *> *neighbors;
/// Live environmental equilibrium metrics driving phenotypic plasticity & vigor.
@property (nonatomic) float envTempC;
@property (nonatomic) float envO2Frac;
@property (nonatomic) float envCO2ppm;

- (instancetype)initWithPlantID:(NSInteger)plantID
                    speciesCode:(NSInteger)speciesCode
                     isMoss:(BOOL)isMoss
                       position:(SCNVector3)position;

- (void)updateWithVisualState:(EBPlantVisualState *)state
               lightDirection:(SCNVector3)lightDirection
         criticalSlowingIndex:(double)criticalIndex;
- (void)refreshBoundaryConstraints;
@end

NS_ASSUME_NONNULL_END
