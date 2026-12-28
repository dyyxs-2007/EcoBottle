#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Cached photorealistic procedural PBR textures (foliage, soil strata + normal, wood desk + normal,
/// natural porous cork + normal, contact AO shadow, river slate, and studio softbox HDRI).
@interface EBProceduralTextures : NSObject
+ (UIImage *)leafDiffuseTextureForSpeciesCode:(NSInteger)speciesCode;
+ (UIImage *)leafNormalTexture;
+ (UIImage *)leafNormalTextureForSpeciesCode:(NSInteger)speciesCode;
+ (UIImage *)soilStrataTextureWithHasDrainage:(BOOL)hasDrainage hasCharcoal:(BOOL)hasCharcoal;
+ (UIImage *)soilStrataNormalTextureWithHasDrainage:(BOOL)hasDrainage hasCharcoal:(BOOL)hasCharcoal;
+ (UIImage *)drainagePebbleDiffuseTexture;
+ (UIImage *)drainagePebbleNormalTexture;
+ (UIImage *)charcoalLayerDiffuseTexture;
+ (UIImage *)charcoalLayerNormalTexture;
+ (UIImage *)humusSoilDiffuseTexture;
+ (UIImage *)humusSoilNormalTexture;
+ (UIImage *)humusSoilRoughnessTexture;
+ (UIImage *)meshBarrierTexture;
+ (UIImage *)volcanicRockNormalTexture;
+ (UIImage *)seiryuRockDiffuseTexture;
+ (UIImage *)seiryuRockNormalTexture;
+ (UIImage *)driftwoodBarkDiffuseTexture;
+ (UIImage *)driftwoodBarkNormalTexture;
+ (UIImage *)mossDiffuseTexture;
+ (UIImage *)mossNormalTexture;
+ (UIImage *)woodDeskTexture;
+ (UIImage *)woodDeskNormalTexture;
+ (UIImage *)woodDeskRoughnessTexture;
+ (UIImage *)studioRoomBackdropTextureForLightPos:(NSInteger)lightPos;
+ (UIImage *)studioPlasterWallTexture;
+ (UIImage *)studioPlasterWallNormalTexture;
+ (UIImage *)studioFloorHerringboneTexture;
+ (UIImage *)studioFloorNormalTexture;
+ (UIImage *)wovenJuteRugTexture;
+ (UIImage *)exteriorMossyGroundTexture;
+ (UIImage *)exteriorGroundRadialMaskTexture;
+ (UIImage *)exteriorCreekWaterNormalTexture;
+ (UIImage *)skylightCanopySkyTextureForLightPos:(NSInteger)lightPos;
+ (UIImage *)woodlandEnvironmentTextureForLightPos:(NSInteger)lightPos;
+ (UIImage *)windowGardenBackdropTextureForLightPos:(NSInteger)lightPos;
+ (UIImage *)windowSkyLayerTextureForLightPos:(NSInteger)lightPos;
+ (UIImage *)windowMidFoliageLayerTextureForLightPos:(NSInteger)lightPos;
+ (UIImage *)windowNearSilhouetteLayerTextureForLightPos:(NSInteger)lightPos;
+ (UIImage *)botanicalWallPrintTextureVariant:(NSInteger)variant;
+ (UIImage *)shelfPortraitBackdropTexture;
+ (UIImage *)linenCoasterTexture;
+ (UIImage *)dappledSunGoboTexture;
+ (UIImage *)corkDiffuseTexture;
+ (UIImage *)corkNormalTexture;
+ (UIImage *)contactShadowTexture;
+ (UIImage *)stoneDiffuseTexture;
+ (UIImage *)indoorEnvironmentTexture;
@end

NS_ASSUME_NONNULL_END
