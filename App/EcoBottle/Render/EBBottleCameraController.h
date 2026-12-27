#import <SceneKit/SceneKit.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@protocol EBBottleCameraDelegate <NSObject>
- (void)bottleCameraDidTapGlass;
@end

/// Manages orbit pan, pinch zoom, CoreMotion handheld parallax, Magnifier shallow-DoF macro mode,
/// and CoreHaptics crisp glass-knock feedback.
@interface EBBottleCameraController : NSObject
@property (nonatomic, readonly, strong) SCNNode *cameraNode;
@property (nonatomic, readonly, getter=isMagnifierEnabled) BOOL magnifierEnabled;
@property (nonatomic, readonly) SCNVector3 cameraWorldPosition;
@property (nonatomic, copy, nullable) void (^onCameraDidMove)(SCNVector3 worldPosition);
@property (nonatomic, weak, nullable) id<EBBottleCameraDelegate> delegate;

- (instancetype)initWithScene:(SCNScene *)scene targetY:(float)targetY;
- (instancetype)initWithScene:(SCNScene *)scene targetY:(float)targetY enableMotionAndHaptics:(BOOL)enableMotion;
- (void)attachToView:(SCNView *)view;
- (void)setDefaultDistance:(float)distance;
- (void)setCameraOrbitPitch:(float)pitch distance:(float)distance animated:(BOOL)animated;
- (void)setVerticalFramingOffset:(float)offsetY distanceMultiplier:(float)distMul animated:(BOOL)animated;
- (void)handlePanGesture:(UIPanGestureRecognizer *)gr;
- (void)handlePinchGesture:(UIPinchGestureRecognizer *)gr;
- (void)setMagnifierEnabled:(BOOL)enabled animated:(BOOL)animated;
- (void)updateParallax;
- (void)stopMotion;
@end

NS_ASSUME_NONNULL_END
