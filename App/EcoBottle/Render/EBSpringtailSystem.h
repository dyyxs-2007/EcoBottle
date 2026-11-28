#import <SceneKit/SceneKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Pool of tiny wandering springtail nodes across the top soil surface (visible in Magnifier mode).
@interface EBSpringtailSystem : NSObject
@property (nonatomic, readonly, strong) SCNNode *rootNode;
@property (nonatomic, readonly) NSUInteger visibleCount;

- (instancetype)initWithRadiusM:(float)radiusM surfaceY:(float)surfaceY;
- (void)updateWithSpringtailCount:(NSInteger)count deltaTime:(NSTimeInterval)dt;
@end

NS_ASSUME_NONNULL_END
