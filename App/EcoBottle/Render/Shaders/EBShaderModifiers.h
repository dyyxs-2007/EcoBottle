#import <SceneKit/SceneKit.h>

NS_ASSUME_NONNULL_BEGIN

/// SceneKit Metal shader modifiers for glass condensation, leaf physiology, soil moisture/anoxia, and moss shells.
@interface EBShaderModifiers : NSObject
+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)glassCondensationModifiers;
+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)crystalGlassModifiers;
+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)leafPhysiologyModifiers;
+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)soilProfileModifiers;
+ (NSDictionary<SCNShaderModifierEntryPoint, NSString *> *)mossShellModifiers;
@end

NS_ASSUME_NONNULL_END
