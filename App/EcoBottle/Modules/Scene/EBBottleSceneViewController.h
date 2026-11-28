#import <UIKit/UIKit.h>
#import "EBClockProtocol.h"
#import "EBBottleRepositoryProtocol.h"
#import "EBSpeciesRepository.h"
#import "EBEventNarrator.h"
#import "EBAutopsyService.h"

NS_ASSUME_NONNULL_BEGIN

/// Interactive 3D SceneKit viewer for the active EcoBottle, interpolated at 60fps from snapshots.
@interface EBBottleSceneViewController : UIViewController
- (instancetype)initWithRepository:(id<EBBottleRepositoryProtocol>)repository
                           species:(EBSpeciesRepository *)species
                             clock:(id<EBClockProtocol>)clock
                          narrator:(EBEventNarrator *)narrator
                           autopsy:(EBAutopsyService *)autopsy;
@end

NS_ASSUME_NONNULL_END
