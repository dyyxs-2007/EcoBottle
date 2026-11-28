#import <Foundation/Foundation.h>
#import "EBBottleConfig.h"
#import "EBBottleRecord.h"
#import "EBBottleSnapshot.h"
#import "EBBottleRepositoryProtocol.h"
#import "EBBottleStoreProtocol.h"
#import "EBAutopsyService.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBAutopsyViewModel : NSObject
@property (nonatomic, readonly, copy) NSString *bottleID;
@property (nonatomic, readonly, copy) NSString *bottleTitle;
@property (nonatomic, readonly, copy) NSString *summaryMetricsText;
@property (nonatomic, readonly, copy) NSArray<NSString *> *causalChain;
@property (nonatomic, readonly, copy) NSString *suggestionText;
@property (nonatomic, readonly, nullable, strong) EBBottleConfig *suggestedRetryConfig;

- (instancetype)initWithBottleID:(NSString *)bottleID
                        snapshot:(nullable EBBottleSnapshot *)snapshot
                     bottleStore:(id<EBBottleStoreProtocol>)store
                      repository:(id<EBBottleRepositoryProtocol>)repo
                         autopsy:(EBAutopsyService *)autopsy NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
