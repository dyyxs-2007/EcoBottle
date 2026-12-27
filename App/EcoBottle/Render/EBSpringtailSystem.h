#import <SceneKit/SceneKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Pool of tiny articulated springtails and armored dwarf white isopods wandering on topsoil.
@interface EBSpringtailSystem : NSObject
@property (nonatomic, readonly, strong) SCNNode *rootNode;
@property (nonatomic, readonly) NSUInteger visibleCount;

- (instancetype)initWithRadiusM:(float)radiusM surfaceY:(float)surfaceY;
- (instancetype)initWithRadiusM:(float)radiusM
                       surfaceY:(float)surfaceY
                     heightAtXZ:(nullable float (^)(float x, float z))heightAtXZ
               hardscapeAnchors:(nullable NSArray<NSValue *> *)hardscapeAnchors
                   wallCavities:(nullable NSArray<NSValue *> *)wallCavities
                     visualSeed:(uint32_t)visualSeed NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
- (void)updateWithSpringtailCount:(NSInteger)count deltaTime:(NSTimeInterval)dt;
- (void)updateWithSpringtailCount:(NSInteger)springtails isopodCount:(NSInteger)isopods deltaTime:(NSTimeInterval)dt;
- (void)updateWithSpringtailCount:(NSInteger)springtails
                      isopodCount:(NSInteger)isopods
                       snailCount:(NSInteger)snails
                    predatorCount:(NSInteger)predators
                        deltaTime:(NSTimeInterval)dt;
@end

NS_ASSUME_NONNULL_END
