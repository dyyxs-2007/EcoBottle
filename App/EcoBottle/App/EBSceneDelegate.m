#import "EBSceneDelegate.h"
#import "EBAppCoordinator.h"
#import "EBServiceContainer.h"

@implementation EBSceneDelegate {
    EBAppCoordinator *_coordinator;
}

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    UIWindowScene *windowScene = (UIWindowScene *)scene;
    if (![windowScene isKindOfClass:[UIWindowScene class]]) { return; }
    self.window = [[UIWindow alloc] initWithWindowScene:windowScene];
    _coordinator = [[EBAppCoordinator alloc] initWithWindow:self.window container:[EBServiceContainer sharedContainer]];
    [_coordinator start];
}

- (void)sceneWillEnterForeground:(UIScene *)scene {
    [[EBServiceContainer sharedContainer].clockService handleWillEnterForeground];
}

- (void)sceneDidEnterBackground:(UIScene *)scene {
    EBServiceContainer *c = [EBServiceContainer sharedContainer];
    [c.ambientAudioService stop];
    [c.clockService handleDidEnterBackground];
}

@end
