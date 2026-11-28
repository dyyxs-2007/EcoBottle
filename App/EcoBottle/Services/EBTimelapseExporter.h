#import <UIKit/UIKit.h>
#import "EBBottleConfig.h"
#import "EBBottleSnapshot.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBTimelapseExporter : NSObject
+ (void)exportTimelapseWithConfig:(EBBottleConfig *)config
                        snapshots:(NSArray<EBBottleSnapshot *> *)snapshots
                       bottleName:(NSString *)bottleName
                       renderSize:(CGSize)renderSize
                              fps:(int32_t)fps
                         progress:(nullable void (^)(double fraction))progress
                       completion:(void (^)(NSURL *_Nullable outputURL, NSError *_Nullable error))completion;
@end

NS_ASSUME_NONNULL_END
