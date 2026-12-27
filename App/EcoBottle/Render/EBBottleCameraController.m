#import "EBBottleCameraController.h"
#import <CoreHaptics/CoreHaptics.h>
#import <CoreMotion/CoreMotion.h>
#include <math.h>

@implementation EBBottleCameraController {
    SCNNode *_pivotNode;
    float _targetY;
    float _yaw;
    float _pitch;
    float _distance;
    float _defaultDistance;
    float _parallaxX;
    float _parallaxY;
    float _framingOffsetY;
    float _framingDistScale;

    CMMotionManager *_motionManager;
    CHHapticEngine *_hapticEngine;
    UIImpactFeedbackGenerator *_fallbackHaptic;
}

- (instancetype)initWithScene:(SCNScene *)scene targetY:(float)targetY {
    return [self initWithScene:scene targetY:targetY enableMotionAndHaptics:YES];
}

- (instancetype)initWithScene:(SCNScene *)scene targetY:(float)targetY enableMotionAndHaptics:(BOOL)enableMotion {
    self = [super init];
    if (self) {
        _targetY = targetY;
        _yaw = 0.25f;
        _pitch = 0.20f;
        _defaultDistance = 0.74f;
        _distance = _defaultDistance;
        _framingOffsetY = 0.0f;
        _framingDistScale = 1.0f;

        _pivotNode = [SCNNode node];
        _pivotNode.position = SCNVector3Make(0, targetY, 0);
        [scene.rootNode addChildNode:_pivotNode];

        _cameraNode = [SCNNode node];
        _cameraNode.camera = [SCNCamera camera];
        _cameraNode.camera.zNear = 0.01;
        _cameraNode.camera.zFar = 10.0;
        _cameraNode.camera.fieldOfView = 40.0;
        _cameraNode.camera.wantsHDR = YES;
        _cameraNode.camera.wantsExposureAdaptation = NO;
        _cameraNode.camera.exposureOffset = -0.08;
        _cameraNode.camera.contrast = 0.06;
        _cameraNode.camera.saturation = 1.04;
        _cameraNode.camera.bloomIntensity = 0.0;
        _cameraNode.camera.bloomThreshold = 1.40;
        _cameraNode.camera.wantsDepthOfField = YES;
        _cameraNode.camera.focusDistance = _distance;
        _cameraNode.camera.fStop = 2.8;
        _cameraNode.camera.apertureBladeCount = 6;
        _cameraNode.camera.focalBlurSampleCount = 10;
        _cameraNode.camera.screenSpaceAmbientOcclusionIntensity = 0.0;
        _cameraNode.camera.screenSpaceAmbientOcclusionRadius = 0.018;
        _cameraNode.camera.screenSpaceAmbientOcclusionBias = 0.002;
        _cameraNode.camera.screenSpaceAmbientOcclusionDepthThreshold = 0.03;
        _cameraNode.camera.screenSpaceAmbientOcclusionNormalThreshold = 0.30;
        [_pivotNode addChildNode:_cameraNode];

        [self applyCameraTransform];
        if (enableMotion) {
            [self setupMotionAndHaptics];
        }
    }
    return self;
}

- (void)dealloc {
    [self stopMotion];
}

- (void)setupMotionAndHaptics {
    _motionManager = [[CMMotionManager alloc] init];
    if (_motionManager.isDeviceMotionAvailable) {
        _motionManager.deviceMotionUpdateInterval = 1.0 / 60.0;
        [_motionManager startDeviceMotionUpdates];
    }

    _fallbackHaptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleRigid];
    if ([CHHapticEngine capabilitiesForHardware].supportsHaptics) {
        NSError *err = nil;
        _hapticEngine = [[CHHapticEngine alloc] initAndReturnError:&err];
        if (_hapticEngine) { [_hapticEngine startAndReturnError:nil]; }
    }
}

- (void)stopMotion {
    [_motionManager stopDeviceMotionUpdates];
}

- (void)attachToView:(SCNView *)view {
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(onPinch:)];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap:)];
    [view addGestureRecognizer:pan];
    [view addGestureRecognizer:pinch];
    [view addGestureRecognizer:tap];
}

- (void)applyCameraTransform {
    float baseY = _magnifierEnabled ? (_targetY * 0.72f) : _targetY;
    float minPitch = (_framingOffsetY < -0.001f) ? 0.16f : 0.08f;
    _pitch = MAX(minPitch, MIN(1.12f, _pitch));
    _pivotNode.position = SCNVector3Make(0, baseY, 0);
    _pivotNode.eulerAngles = SCNVector3Make(-_pitch + _parallaxY, _yaw + _parallaxX, 0);
    float camZ = _distance * _framingDistScale;
    _cameraNode.position = SCNVector3Make(0, _framingOffsetY, camZ);
    if (_cameraNode.camera.wantsDepthOfField) {
        _cameraNode.camera.focusDistance = MAX(0.10, hypotf(_framingOffsetY, camZ));
        _cameraNode.camera.fStop = _magnifierEnabled ? 1.8 : 2.8;
    }
    if (_onCameraDidMove) {
        _onCameraDidMove(self.cameraWorldPosition);
    }
}

- (SCNVector3)cameraWorldPosition {
    return _cameraNode.presentationNode ? _cameraNode.worldPosition : _cameraNode.worldPosition;
}

- (void)updateParallax {
    CMDeviceMotion *dm = _motionManager.deviceMotion;
    if (dm) {
        float tx = (float)MAX(-0.08, MIN(0.08, dm.attitude.roll * 0.04));
        float ty = (float)MAX(-0.06, MIN(0.06, (dm.attitude.pitch - 0.6) * 0.03));
        _parallaxX += (tx - _parallaxX) * 0.12f;
        _parallaxY += (ty - _parallaxY) * 0.12f;
        [self applyCameraTransform];
    }
}

- (void)setDefaultDistance:(float)distance {
    _defaultDistance = MAX(0.24f, MIN(0.95f, distance));
    if (!_magnifierEnabled) {
        _distance = _defaultDistance;
        [self applyCameraTransform];
    }
}

- (void)setCameraOrbitPitch:(float)pitch distance:(float)distance animated:(BOOL)animated {
    [SCNTransaction begin];
    [SCNTransaction setAnimationDuration:animated ? 0.30 : 0.0];
    [SCNTransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    float minPitch = (_framingOffsetY < -0.001f) ? 0.16f : 0.08f;
    _pitch = MAX(minPitch, MIN(1.12f, pitch));
    _distance = MAX(0.16f, MIN(0.95f, distance));
    [self applyCameraTransform];
    [SCNTransaction commit];
}

- (void)setVerticalFramingOffset:(float)offsetY distanceMultiplier:(float)distMul animated:(BOOL)animated {
    [SCNTransaction begin];
    BOOL dur = (animated && !UIAccessibilityIsReduceMotionEnabled());
    [SCNTransaction setAnimationDuration:(dur ? 0.28 : 0.0)];
    [SCNTransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    _framingOffsetY = offsetY;
    _framingDistScale = MAX(0.7f, MIN(2.0f, distMul));
    float minPitch = (_framingOffsetY < -0.001f) ? 0.18f : 0.08f;
    if (_pitch < minPitch) { _pitch = minPitch; }
    [self applyCameraTransform];
    [SCNTransaction commit];
}

- (void)handlePanGesture:(UIPanGestureRecognizer *)gr {
    [self onPan:gr];
}

- (void)handlePinchGesture:(UIPinchGestureRecognizer *)gr {
    [self onPinch:gr];
}

- (void)setMagnifierEnabled:(BOOL)enabled animated:(BOOL)animated {
    _magnifierEnabled = enabled;
    [SCNTransaction begin];
    [SCNTransaction setAnimationDuration:animated ? 0.35 : 0.0];
    [SCNTransaction setAnimationTimingFunction:[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]];
    if (enabled) {
        _distance = 0.20f;
        _pitch = 0.18f;
        _cameraNode.camera.wantsDepthOfField = YES;
        _cameraNode.camera.focusDistance = 0.18;
        _cameraNode.camera.fStop = 1.8;
        _cameraNode.camera.focalBlurSampleCount = 12;
    } else {
        _distance = _defaultDistance;
        _pitch = 0.20f;
        _cameraNode.camera.wantsDepthOfField = YES;
        _cameraNode.camera.fStop = 2.8;
        _cameraNode.camera.focalBlurSampleCount = 10;
    }
    [self applyCameraTransform];
    [SCNTransaction commit];
}

- (void)onPan:(UIPanGestureRecognizer *)gr {
    CGPoint tr = [gr translationInView:gr.view];
    [gr setTranslation:CGPointZero inView:gr.view];
    _yaw -= (float)tr.x * 0.008f;
    float minPitch = (_framingOffsetY < -0.001f) ? 0.16f : 0.08f;
    _pitch = MAX(minPitch, MIN(1.12f, _pitch + (float)tr.y * 0.006f));
    [self applyCameraTransform];
}

- (void)onPinch:(UIPinchGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateChanged) {
        _distance = MAX(0.14f, MIN(0.95f, _distance / (float)gr.scale));
        gr.scale = 1.0;
        if (_cameraNode.camera.wantsDepthOfField) {
            _cameraNode.camera.focusDistance = MAX(0.08, _distance - 0.03);
        }
        [self applyCameraTransform];
    }
}

- (void)onTap:(UITapGestureRecognizer *)gr {
    [self playGlassKnockHaptic];
    [self.delegate bottleCameraDidTapGlass];
}

- (void)playGlassKnockHaptic {
    if (_hapticEngine) {
        CHHapticEventParameter *intensity = [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity value:0.85f];
        CHHapticEventParameter *sharpness = [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticSharpness value:0.92f];
        CHHapticEvent *ev = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticTransient
                                                          parameters:@[intensity, sharpness]
                                                        relativeTime:0.0];
        CHHapticPattern *pat = [[CHHapticPattern alloc] initWithEvents:@[ev] parameters:@[] error:nil];
        if (pat) {
            id<CHHapticPatternPlayer> player = [_hapticEngine createPlayerWithPattern:pat error:nil];
            [player startAtTime:0 error:nil];
            return;
        }
    }
    [_fallbackHaptic impactOccurred];
}

@end
