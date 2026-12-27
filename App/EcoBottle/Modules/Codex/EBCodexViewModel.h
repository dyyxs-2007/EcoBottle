#import <Foundation/Foundation.h>
#import "EBBottleStoreProtocol.h"
#import "EBSpeciesRepository.h"

NS_ASSUME_NONNULL_BEGIN

@interface EBCodexEntry : NSObject
@property (nonatomic, readonly) NSInteger code;
@property (nonatomic, readonly) BOOL isAnimal;
@property (nonatomic, readonly) BOOL isMoss;
@property (nonatomic, readonly) BOOL unlocked;
@property (nonatomic, readonly) NSInteger cuttingCount;
@property (nonatomic, readonly, copy) NSString *nameZH;
@property (nonatomic, readonly, copy) NSString *nameEN;
@property (nonatomic, readonly, copy) NSString *categoryLabel;
@property (nonatomic, readonly, copy) NSString *parameterSummary;
@property (nonatomic, readonly, copy) NSString *fieldNote;
@property (nonatomic, readonly, copy) NSString *unlockConditionText;
@end

@interface EBCodexViewModel : NSObject
@property (nonatomic, readonly, copy) NSArray<EBCodexEntry *> *entries;
@property (nonatomic, readonly) NSInteger unlockedCount;

- (instancetype)initWithBottleStore:(id<EBBottleStoreProtocol>)store
                  speciesRepository:(EBSpeciesRepository *)species NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (void)reload;
@end

NS_ASSUME_NONNULL_END
