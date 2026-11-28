#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Cached photorealistic procedural PBR textures (foliage, soil strata + normal, wood desk + normal,
/// natural porous cork + normal, contact AO shadow, river slate, and studio softbox HDRI).
@interface EBProceduralTextures : NSObject
+ (UIImage *)leafDiffuseTextureForSpeciesCode:(NSInteger)speciesCode;
+ (UIImage *)leafNormalTexture;
+ (UIImage *)soilStrataTextureWithHasDrainage:(BOOL)hasDrainage hasCharcoal:(BOOL)hasCharcoal;
+ (UIImage *)soilStrataNormalTextureWithHasDrainage:(BOOL)hasDrainage hasCharcoal:(BOOL)hasCharcoal;
+ (UIImage *)drainagePebbleDiffuseTexture;
+ (UIImage *)drainagePebbleNormalTexture;
+ (UIImage *)charcoalLayerDiffuseTexture;
+ (UIImage *)charcoalLayerNormalTexture;
+ (UIImage *)humusSoilDiffuseTexture;
+ (UIImage *)humusSoilNormalTexture;
+ (UIImage *)meshBarrierTexture;
+ (UIImage *)volcanicRockNormalTexture;
+ (UIImage *)mossDiffuseTexture;
+ (UIImage *)woodDeskTexture;
+ (UIImage *)woodDeskNormalTexture;
+ (UIImage *)corkDiffuseTexture;
+ (UIImage *)corkNormalTexture;
+ (UIImage *)contactShadowTexture;
+ (UIImage *)stoneDiffuseTexture;
+ (UIImage *)indoorEnvironmentTexture;
@end

NS_ASSUME_NONNULL_END
