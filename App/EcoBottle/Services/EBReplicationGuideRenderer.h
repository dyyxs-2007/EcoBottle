#import <UIKit/UIKit.h>
#import "EBBottleConfig.h"
#import "EBSpeciesRepository.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBReplicationGuideRenderer : NSObject
+ (UIImage *)renderGuideImageForBottleName:(NSString *)name
                                    config:(EBBottleConfig *)config
                                   species:(EBSpeciesRepository *)species
                                recipeCode:(nullable NSString *)recipeCode;
@end

NS_ASSUME_NONNULL_END
