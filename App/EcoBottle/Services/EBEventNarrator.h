#import <Foundation/Foundation.h>
#import "EBEcoEvent.h"
#import "EBSpeciesRepository.h"

NS_ASSUME_NONNULL_BEGIN

/// Turns C ecological events into lab-journal Chinese notes (at least 3 variants per event type).
@interface EBEventNarrator : NSObject
- (instancetype)initWithSpeciesRepository:(EBSpeciesRepository *)species NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (NSString *)narrateEvent:(EBEcoEvent *)event;
- (NSString *)fluxDisplayName:(NSInteger)fluxID;
- (NSString *)headlineForOfflineMinutes:(double)minutes eventCount:(NSUInteger)count;
@end

NS_ASSUME_NONNULL_END
