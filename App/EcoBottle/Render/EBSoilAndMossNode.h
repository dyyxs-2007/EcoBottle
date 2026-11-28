#import <SceneKit/SceneKit.h>
#import "EBBottleConfig.h"
#import "EBVisualState.h"

NS_ASSUME_NONNULL_BEGIN

/// Renders the layered substrate column, dynamic moisture/anaerobic/mold 8x8 overlay,
/// procedural root filaments visible against the glass wall, and multi-shell moss carpet.
@interface EBSoilAndMossNode : NSObject
@property (nonatomic, readonly, strong) SCNNode *rootNode;
@property (nonatomic, readonly) float soilTopY;

- (instancetype)initWithConfig:(EBBottleConfig *)config
                 innerRadiusM:(float)innerRadiusM;

- (instancetype)initWithConfig:(EBBottleConfig *)config
                 innerRadiusM:(float)innerRadiusM
                        shape:(NSInteger)shape
                bottleHeightM:(float)bottleHeightM;

- (instancetype)initWithConfig:(EBBottleConfig *)config
                 innerRadiusM:(float)innerRadiusM
                        shape:(NSInteger)shape
                bottleHeightM:(float)bottleHeightM
                avoidXZPoints:(nullable NSArray<NSValue *> *)avoidXZPoints;

- (float)topsoilYAtX:(float)x z:(float)z;

- (void)updateWithVisualState:(EBVisualState *)state
                  moldTexture:(nullable UIImage *)moldTexture;
@end

NS_ASSUME_NONNULL_END
