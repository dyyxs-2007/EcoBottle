#import <Foundation/Foundation.h>
#import "EBBottleStoreProtocol.h"
#import "EBBottleRepositoryProtocol.h"
#import "EBClockProtocol.h"
#import "EBSpeciesRepository.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBBottleStore : NSObject <EBBottleStoreProtocol>
- (instancetype)initWithRepository:(id<EBBottleRepositoryProtocol>)repository
                           species:(EBSpeciesRepository *)species
                             clock:(id<EBClockProtocol>)clock
                      userDefaults:(NSUserDefaults *)userDefaults NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
