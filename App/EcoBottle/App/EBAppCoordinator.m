#import "EBAppCoordinator.h"
#import "EBLabTheme.h"
#import "EBDeskViewModel.h"
#import "EBDeskViewController.h"
#import "EBCreationViewModel.h"
#import "EBCreationViewController.h"
#import "EBBottleDetailViewModel.h"
#import "EBBottleDetailViewController.h"
#import "EBJournalViewModel.h"
#import "EBJournalViewController.h"
#import "EBAutopsyViewModel.h"
#import "EBAutopsyViewController.h"
#import "EBShelfViewModel.h"
#import "EBShelfViewController.h"
#import "EBCodexViewModel.h"
#import "EBCodexViewController.h"
#import "EBTwinBottleViewModel.h"
#import "EBTwinBottleViewController.h"
#import "EBDebugDashboardViewController.h"

@interface EBSpatialTransitionAnimator : NSObject <UIViewControllerAnimatedTransitioning>
@property (nonatomic, assign) BOOL isPresenting;
- (instancetype)initWithPresenting:(BOOL)presenting;
@end

@implementation EBSpatialTransitionAnimator

- (instancetype)initWithPresenting:(BOOL)presenting {
    self = [super init];
    if (self) { _isPresenting = presenting; }
    return self;
}

- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)transitionContext {
    return _isPresenting ? 0.28 : 0.24;
}

- (void)animateTransition:(id<UIViewControllerContextTransitioning>)transitionContext {
    UIViewController *fromVC = [transitionContext viewControllerForKey:UITransitionContextFromViewControllerKey];
    UIViewController *toVC = [transitionContext viewControllerForKey:UITransitionContextToViewControllerKey];
    UIView *container = transitionContext.containerView;
    UIView *fromView = fromVC.view;
    UIView *toView = toVC.view;
    if (!fromView || !toView) {
        [transitionContext completeTransition:![transitionContext transitionWasCancelled]];
        return;
    }

    CGRect finalFrame = [transitionContext finalFrameForViewController:toVC];
    toView.frame = finalFrame;

    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    NSTimeInterval duration = [self transitionDuration:transitionContext];

    if (_isPresenting) {
        [container addSubview:toView];
        toView.alpha = 0.0;
        if (!reduceMotion) {
            toView.transform = CGAffineTransformMakeScale(0.985, 0.985);
        }
        [UIView animateWithDuration:duration delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            toView.alpha = 1.0;
            toView.transform = CGAffineTransformIdentity;
            fromView.alpha = 0.0;
        } completion:^(BOOL finished) {
            fromView.alpha = 1.0;
            toView.transform = CGAffineTransformIdentity;
            [transitionContext completeTransition:![transitionContext transitionWasCancelled]];
        }];
    } else {
        [container insertSubview:toView belowSubview:fromView];
        toView.alpha = 1.0;
        [UIView animateWithDuration:duration delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            fromView.alpha = 0.0;
            if (!reduceMotion) {
                fromView.transform = CGAffineTransformMakeTranslation(0.0, 10.0);
            }
        } completion:^(BOOL finished) {
            fromView.alpha = 1.0;
            fromView.transform = CGAffineTransformIdentity;
            if ([transitionContext transitionWasCancelled]) {
                [toView removeFromSuperview];
            }
            [transitionContext completeTransition:![transitionContext transitionWasCancelled]];
        }];
    }
}

@end

@interface EBAppCoordinator () <UINavigationControllerDelegate, UIGestureRecognizerDelegate>
@end

@implementation EBAppCoordinator {
    UIWindow *_window;
    EBServiceContainer *_container;
    UINavigationController *_nav;
}

- (instancetype)initWithWindow:(UIWindow *)window container:(EBServiceContainer *)container {
    self = [super init];
    if (self) {
        _window = window;
        _container = container;
    }
    return self;
}

- (void)start {
    [_container.bottleStore bootstrapIfNeeded];

    EBDeskViewModel *deskVM = [[EBDeskViewModel alloc] initWithBottleStore:_container.bottleStore
                                                                     clock:_container.clockService];
    EBDeskViewController *deskVC = [[EBDeskViewController alloc] initWithViewModel:deskVM coordinator:self];
    _nav = [[UINavigationController alloc] initWithRootViewController:deskVC];
    _nav.delegate = self;
    _nav.interactivePopGestureRecognizer.delegate = self;
    [EBLabTheme configureTransparentNavigationBarAppearance:_nav.navigationBar];
    _window.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    _window.rootViewController = _nav;
    [_window makeKeyAndVisible];
}

#pragma mark - UINavigationControllerDelegate & UIGestureRecognizerDelegate

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer == _nav.interactivePopGestureRecognizer) {
        return _nav.viewControllers.count > 1;
    }
    return YES;
}

- (id<UIViewControllerAnimatedTransitioning>)navigationController:(UINavigationController *)navigationController
                                  animationControllerForOperation:(UINavigationControllerOperation)operation
                                               fromViewController:(UIViewController *)fromVC
                                                 toViewController:(UIViewController *)toVC {
    if (operation == UINavigationControllerOperationPop &&
        navigationController.interactivePopGestureRecognizer.state == UIGestureRecognizerStateBegan) {
        return nil;
    }
    if (operation == UINavigationControllerOperationPush &&
        [fromVC isKindOfClass:[EBDeskViewController class]] &&
        [toVC isKindOfClass:[EBBottleDetailViewController class]]) {
        return [[EBSpatialTransitionAnimator alloc] initWithPresenting:YES];
    }
    if (operation == UINavigationControllerOperationPop &&
        [fromVC isKindOfClass:[EBBottleDetailViewController class]] &&
        [toVC isKindOfClass:[EBDeskViewController class]]) {
        return [[EBSpatialTransitionAnimator alloc] initWithPresenting:NO];
    }
    return nil;
}

- (void)navigationController:(UINavigationController *)navigationController
      willShowViewController:(UIViewController *)viewController
                    animated:(BOOL)animated {
    BOOL transparentBar = ([viewController isKindOfClass:[EBDeskViewController class]] ||
                           [viewController isKindOfClass:[EBBottleDetailViewController class]] ||
                           [viewController isKindOfClass:[EBCreationViewController class]]);
    if (transparentBar) {
        [EBLabTheme configureTransparentNavigationBarAppearance:navigationController.navigationBar];
    } else {
        [EBLabTheme configureNavigationBarAppearance:navigationController.navigationBar];
    }
}

#pragma mark - EBNavigationCoordinating

- (void)openCreationForDeskSlot:(NSInteger)deskSlot prefillConfig:(EBBottleConfig *)prefillConfig {
    EBCreationViewModel *vm = [[EBCreationViewModel alloc] initWithBottleStore:_container.bottleStore
                                                             speciesRepository:_container.speciesRepository
                                                                      deskSlot:deskSlot
                                                                 prefillConfig:prefillConfig];
    EBCreationViewController *vc = [[EBCreationViewController alloc] initWithViewModel:vm coordinator:self];
    [_nav pushViewController:vc animated:YES];
}

- (void)openDetailForBottleID:(NSString *)bottleID {
    EBBottleDetailViewModel *vm = [[EBBottleDetailViewModel alloc] initWithBottleID:bottleID
                                                                        bottleStore:_container.bottleStore
                                                                         repository:_container.bottleRepository
                                                                            species:_container.speciesRepository
                                                                              clock:_container.clockService
                                                                           narrator:_container.narrator
                                                                       achievements:_container.achievementService];
    EBBottleDetailViewController *vc = [[EBBottleDetailViewController alloc] initWithViewModel:vm
                                                                                   coordinator:self
                                                                                  ambientAudio:_container.ambientAudioService];
    [_nav pushViewController:vc animated:YES];
}

- (void)openTwinExperimentForBottleID:(NSString *)bottleID {
    [_container.bottleStore recordTwinExperimentCompleted];
    EBBottleRecord *rec = [_container.bottleStore recordForBottleID:bottleID];
    EBTwinBottleViewModel *vm = [[EBTwinBottleViewModel alloc] initWithBaseConfig:rec.config
                                                                             seed:rec.seed
                                                                          species:_container.speciesRepository
                                                                     achievements:_container.achievementService];
    EBTwinBottleViewController *vc = [[EBTwinBottleViewController alloc] initWithViewModel:vm];
    [_nav pushViewController:vc animated:YES];
}

- (void)openJournalForBottleID:(NSString *)bottleID {
    EBJournalViewModel *vm = [[EBJournalViewModel alloc] initWithBottleID:bottleID
                                                               repository:_container.bottleRepository
                                                                 narrator:_container.narrator];
    EBJournalViewController *vc = [[EBJournalViewController alloc] initWithViewModel:vm];
    [_nav pushViewController:vc animated:YES];
}

- (void)openAutopsyForBottleID:(NSString *)bottleID snapshot:(EBBottleSnapshot *)snapshot {
    [_container.bottleStore recordAutopsyCompleted];
    EBAutopsyViewModel *vm = [[EBAutopsyViewModel alloc] initWithBottleID:bottleID
                                                                 snapshot:snapshot
                                                              bottleStore:_container.bottleStore
                                                               repository:_container.bottleRepository
                                                                  autopsy:_container.autopsyService];
    EBAutopsyViewController *vc = [[EBAutopsyViewController alloc] initWithViewModel:vm coordinator:self];
    [_nav pushViewController:vc animated:YES];
}

- (void)openShelf {
    EBShelfViewModel *vm = [[EBShelfViewModel alloc] initWithBottleStore:_container.bottleStore
                                                       speciesRepository:_container.speciesRepository];
    EBShelfViewController *vc = [[EBShelfViewController alloc] initWithViewModel:vm coordinator:self];
    [_nav pushViewController:vc animated:YES];
}

- (void)openCodex {
    EBCodexViewModel *vm = [[EBCodexViewModel alloc] initWithBottleStore:_container.bottleStore
                                                       speciesRepository:_container.speciesRepository];
    EBCodexViewController *vc = [[EBCodexViewController alloc] initWithViewModel:vm];
    [_nav pushViewController:vc animated:YES];
}

- (void)openDebugDashboard {
    EBDebugDashboardViewController *vc = [[EBDebugDashboardViewController alloc] initWithRepository:_container.bottleRepository
                                                                                            species:_container.speciesRepository
                                                                                              clock:_container.clockService
                                                                                           narrator:_container.narrator
                                                                                            autopsy:_container.autopsyService];
    [_nav pushViewController:vc animated:YES];
}

@end
