#import <UIKit/UIKit.h>
#import "EBBottleConfig.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBRecipeCodeService : NSObject
+ (nullable NSString *)encodeConfig:(EBBottleConfig *)config seed:(uint64_t)seed error:(NSError **)error;
+ (BOOL)decodeRecipeCode:(NSString *)code
               outConfig:(EBBottleConfig *_Nullable *_Nullable)outConfig
                 outSeed:(nullable uint64_t *)outSeed
                   error:(NSError **)error;
+ (nullable UIImage *)qrCodeImageForRecipeCode:(NSString *)code size:(CGFloat)size;
@end

NS_ASSUME_NONNULL_END
