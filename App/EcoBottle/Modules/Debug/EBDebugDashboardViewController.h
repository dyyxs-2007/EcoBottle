#import <UIKit/UIKit.h>
#import "EBClockProtocol.h"
#import "EBBottleRepositoryProtocol.h"
#import "EBSpeciesRepository.h"
#import "EBEventNarrator.h"
#import "EBAutopsyService.h"

NS_ASSUME_NONNULL_BEGIN

/// Temporary P2 debug panel: real-time metrics, chart, 1x–10000x speed slider, offline catch-up & save/reload.
@interface EBDebugDashboardViewController : UIViewController
- (instancetype)initWithRepository:(id<EBBottleRepositoryProtocol>)repository
                           species:(EBSpeciesRepository *)species
                             clock:(id<EBClockProtocol>)clock
                          narrator:(EBEventNarrator *)narrator
                           autopsy:(EBAutopsyService *)autopsy;
@end

NS_ASSUME_NONNULL_END
