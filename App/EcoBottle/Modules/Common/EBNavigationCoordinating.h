#import <Foundation/Foundation.h>
#import "EBBottleConfig.h"
#import "EBBottleSnapshot.h"

NS_ASSUME_NONNULL_BEGIN

@protocol EBNavigationCoordinating <NSObject>
- (void)openCreationForDeskSlot:(NSInteger)deskSlot prefillConfig:(nullable EBBottleConfig *)prefillConfig;
- (void)openDetailForBottleID:(NSString *)bottleID;
- (void)openJournalForBottleID:(NSString *)bottleID;
- (void)openAutopsyForBottleID:(NSString *)bottleID snapshot:(nullable EBBottleSnapshot *)snapshot;
- (void)openTwinExperimentForBottleID:(NSString *)bottleID;
- (void)openShelf;
- (void)openCodex;
- (void)openDebugDashboard;
@end

NS_ASSUME_NONNULL_END
