#import <Foundation/Foundation.h>
#import "EBBottleRecord.h"
#import "EBBottleSnapshot.h"
#import "EBBottleStoreProtocol.h"
#import "EBClockProtocol.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBDeskSlotItem : NSObject
@property (nonatomic, readonly) NSInteger slotIndex;
@property (nonatomic, readonly, copy) NSString *zoneTitle;
@property (nonatomic, readonly, copy) NSString *zoneSubtitle;
@property (nonatomic, readonly) EBLightPosition lightPos;
@property (nonatomic, readonly) double defaultLightIntensityUmol;
@property (nonatomic, readonly, nullable, strong) EBBottleRecord *record;
@property (nonatomic, readonly, nullable, strong) EBBottleSnapshot *snapshot;
@property (nonatomic, readonly) NSInteger generation;
@property (nonatomic, readonly) BOOL isPureSealed;
@property (nonatomic, readonly) NSInteger interventionCount;
@end

@interface EBDeskViewModel : NSObject
@property (nonatomic, readonly, copy) NSArray<EBDeskSlotItem *> *slots;
@property (nonatomic, readonly) NSInteger shelfBottleCount;
@property (nonatomic, readonly, copy) NSArray<NSDictionary *> *labContractsSummary;
@property (nonatomic, readonly, nullable, copy) NSString *catchUpBannerText;
@property (nonatomic, copy, nullable) void (^onUpdate)(void);

- (instancetype)initWithBottleStore:(id<EBBottleStoreProtocol>)bottleStore
                              clock:(id<EBClockProtocol>)clock NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)reload;
- (void)dismissCatchUpBanner;
- (NSString *)statusTitleForSnapshot:(nullable EBBottleSnapshot *)snapshot;
@end

NS_ASSUME_NONNULL_END
