#import <Foundation/Foundation.h>
#import "EBSimulationEngineProtocol.h"
#import "EBSpeciesRepository.h"
#import "eco_core.h"

NS_ASSUME_NONNULL_BEGIN

/// Translates an immutable recipe + species data into the flat C config (used by the engine and by tests).
FOUNDATION_EXTERN void EBFillCoreConfig(eco_config_t *cfg, EBBottleConfig *config, EBSpeciesRepository *species);

/// Objective-C++ wrapper around eco_world_t. The world is touched only on a private serial queue;
/// every result handed out is an immutable Objective-C object.
@interface EBSimulationEngine : NSObject <EBSimulationEngineProtocol>
@property (nonatomic, readonly, copy) NSString *engineID;
- (instancetype)initWithSpeciesRepository:(EBSpeciesRepository *)species engineID:(NSString *)engineID NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
