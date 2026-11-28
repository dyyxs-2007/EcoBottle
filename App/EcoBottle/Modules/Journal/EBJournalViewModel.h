#import <Foundation/Foundation.h>
#import "EBBottleRepositoryProtocol.h"
#import "EBEventNarrator.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBJournalDaySection : NSObject
@property (nonatomic, readonly) NSInteger dayNumber;
@property (nonatomic, readonly, copy) NSString *dayHeaderTitle;
@property (nonatomic, readonly, copy) NSString *dailyTelemetryBadge;
@property (nonatomic, readonly, copy) NSArray<NSString *> *narratedEntries;
@end

@interface EBJournalViewModel : NSObject
@property (nonatomic, readonly, copy) NSString *bottleID;
@property (nonatomic, readonly, copy) NSArray<EBJournalDaySection *> *sections;

- (instancetype)initWithBottleID:(NSString *)bottleID
                      repository:(id<EBBottleRepositoryProtocol>)repo
                        narrator:(EBEventNarrator *)narrator NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)reload;
@end

NS_ASSUME_NONNULL_END
