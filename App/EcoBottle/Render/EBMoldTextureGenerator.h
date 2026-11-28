#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Generates a 512x512 Gray-Scott reaction-diffusion mold texture via Metal compute
/// (seeded by the simulation's 8x8 mold coverage grid), with CPU fallback if Metal is unavailable.
@interface EBMoldTextureGenerator : NSObject
@property (nonatomic, readonly) NSUInteger textureSize;
@property (nonatomic, readonly) BOOL usingMetalGPU;

- (instancetype)initWithSize:(NSUInteger)size NS_DESIGNATED_INITIALIZER;
- (instancetype)init;

/// Steps the Gray-Scott simulation `steps` times with the 8x8 double grid (64 doubles) and returns an RGBA UIImage.
- (UIImage *)stepWithMoldGridData:(nullable NSData *)moldGridData steps:(NSUInteger)steps;
- (void)reset;
@end

NS_ASSUME_NONNULL_END
