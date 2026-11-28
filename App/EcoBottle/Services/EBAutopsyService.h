#import <Foundation/Foundation.h>
#import "EBBottleSnapshot.h"
#import "EBEcoEvent.h"
#import "EBEventNarrator.h"

NS_ASSUME_NONNULL_BEGIN

/// Builds a 3-6 node causal chain and actionable next-try advice when a bottle collapses.
@interface EBAutopsyService : NSObject
- (instancetype)initWithNarrator:(EBEventNarrator *)narrator NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (NSArray<NSString *> *)causalChainForSnapshot:(EBBottleSnapshot *)snapshot events:(NSArray<EBEcoEvent *> *)events;
- (NSString *)suggestionForSnapshot:(EBBottleSnapshot *)snapshot events:(NSArray<EBEcoEvent *> *)events;
@end

NS_ASSUME_NONNULL_END
