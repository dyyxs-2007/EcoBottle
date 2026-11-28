#import "EBServiceContainer.h"
#import "EBSQLiteBottleRepository.h"
#import "EBClockService.h"
#import "EBBottleStore.h"

@implementation EBServiceContainer

+ (instancetype)sharedContainer {
    static EBServiceContainer *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *docs = [[[NSFileManager defaultManager] URLsForDirectory:NSDocumentDirectory
                                                              inDomains:NSUserDomainMask] firstObject];
        NSString *dbPath = [docs URLByAppendingPathComponent:@"ecobottle.sqlite"].path;
        shared = [[self alloc] initWithDatabasePath:dbPath species:[EBSpeciesRepository defaultRepository]];
    });
    return shared;
}

- (instancetype)initWithDatabasePath:(NSString *)dbPath species:(EBSpeciesRepository *)species {
    self = [super init];
    if (self) {
        _speciesRepository = species;
        NSError *error = nil;
        _bottleRepository = [[EBSQLiteBottleRepository alloc] initWithPath:dbPath error:&error];
        if (!_bottleRepository) { NSLog(@"[EBServiceContainer] DB init failed: %@", error); }
        _narrator = [[EBEventNarrator alloc] initWithSpeciesRepository:_speciesRepository];
        _autopsyService = [[EBAutopsyService alloc] initWithNarrator:_narrator];
        _clockService = [[EBClockService alloc] initWithRepository:_bottleRepository narrator:_narrator];
        _bottleStore = [[EBBottleStore alloc] initWithRepository:_bottleRepository
                                                         species:_speciesRepository
                                                           clock:_clockService
                                                    userDefaults:[NSUserDefaults standardUserDefaults]];
        _achievementService = [[EBAchievementService alloc] initWithUserDefaults:[NSUserDefaults standardUserDefaults]];
        _ambientAudioService = [[EBAmbientAudioService alloc] init];
    }
    return self;
}

@end
