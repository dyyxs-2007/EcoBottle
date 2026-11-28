#import <SceneKit/SceneKit.h>
#import "EBBottleConfig.h"
#import "EBVisualState.h"
#import "EBPlantGeometry.h"
#import "EBSoilAndMossNode.h"
#import "EBSpringtailSystem.h"

NS_ASSUME_NONNULL_BEGIN

/// Assembles and drives the complete SceneKit scene: wooden desk, HDRI environment,
/// diurnal directional light with soft shadows, double-walled glass bottle with condensation shader,
/// soil/moss strata, incremental procedural plants, springtails, and optional SCNTechnique refraction.
@interface EBBottleSceneBuilder : NSObject
@property (nonatomic, readonly, strong) SCNScene *scene;
@property (nonatomic, readonly, strong) SCNNode *bottleRootNode;
@property (nonatomic, readonly, strong) SCNNode *glassNode;
@property (nonatomic, readonly, strong) SCNMaterial *glassMaterial;
@property (nonatomic, readonly, strong) SCNNode *sunLightNode;
@property (nonatomic, readonly, strong) EBSoilAndMossNode *soilNode;
@property (nonatomic, readonly, copy) NSArray<EBPlantNode *> *plantNodes;
@property (nonatomic, readonly, strong) EBSpringtailSystem *springtailSystem;
@property (nonatomic, readonly) float bottleInnerRadiusM;
@property (nonatomic, readonly) float bottleHeightM;

- (instancetype)initWithConfig:(EBBottleConfig *)config;
- (void)rebuildBottleContentsWithConfig:(EBBottleConfig *)config;
- (void)setLightingForZonePosition:(EBLightPosition)lightPos intensityUmol:(double)umol;
- (void)applyVisualState:(EBVisualState *)state
             moldTexture:(nullable UIImage *)moldTexture
               deltaTime:(NSTimeInterval)dt;
- (void)triggerGlassTapImpulse;

+ (float)innerRadiusForNormalizedY:(float)t shape:(NSInteger)shape baseRadius:(float)rIn;
- (float)innerRadiusAtY:(float)y;
- (void)highlightPlantAtIndex:(NSInteger)index;
- (void)movePlantNodeAtIndex:(NSInteger)index toXCM:(double)xCM yCM:(double)yCM;

/// Screen-space refraction technique backed by EBGlassRefraction.metal.
+ (nullable SCNTechnique *)glassRefractionTechnique;
@end

NS_ASSUME_NONNULL_END
