#import <Foundation/Foundation.h>
#import "EBBottleRepositoryProtocol.h"
#import "EBClockProtocol.h"
#import "EBBottleStoreProtocol.h"
#import "EBSpeciesRepository.h"
#import "EBEventNarrator.h"
#import "EBAutopsyService.h"
#import "EBAchievementService.h"
#import "EBAmbientAudioService.h"

NS_ASSUME_NONNULL_BEGIN

/// Composition root holding long-lived repositories and services.
@interface EBServiceContainer : NSObject
@property (nonatomic, readonly, strong) EBSpeciesRepository *speciesRepository;
@property (nonatomic, readonly, strong) id<EBBottleRepositoryProtocol> bottleRepository;
@property (nonatomic, readonly, strong) EBEventNarrator *narrator;
@property (nonatomic, readonly, strong) EBAutopsyService *autopsyService;
@property (nonatomic, readonly, strong) id<EBClockProtocol> clockService;
@property (nonatomic, readonly, strong) id<EBBottleStoreProtocol> bottleStore;
@property (nonatomic, readonly, strong) EBAchievementService *achievementService;
@property (nonatomic, readonly, strong) EBAmbientAudioService *ambientAudioService;

+ (instancetype)sharedContainer;
- (instancetype)initWithDatabasePath:(NSString *)dbPath species:(EBSpeciesRepository *)species;
@end

NS_ASSUME_NONNULL_END
