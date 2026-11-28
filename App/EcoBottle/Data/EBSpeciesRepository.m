#import "EBSpeciesRepository.h"

@implementation EBSpeciesRepository

+ (instancetype)defaultRepository {
    static EBSpeciesRepository *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSBundle *bundle = [NSBundle bundleForClass:self];
        NSURL *dir = [bundle.resourceURL URLByAppendingPathComponent:@"data" isDirectory:YES];
        NSError *error = nil;
        shared = [[self alloc] initWithDataDirectory:dir error:&error];
        if (!shared) { NSLog(@"[EBSpeciesRepository] failed to load data: %@", error); }
    });
    return shared;
}

+ (nullable NSDictionary *)loadJSONAtURL:(NSURL *)url error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:error];
    if (!data) { return nil; }
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
    return [obj isKindOfClass:[NSDictionary class]] ? obj : nil;
}

- (nullable instancetype)initWithDataDirectory:(NSURL *)directory error:(NSError **)error {
    self = [super init];
    if (!self) { return nil; }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *speciesDir = [directory URLByAppendingPathComponent:@"species" isDirectory:YES];
    NSArray<NSURL *> *files = [fm contentsOfDirectoryAtURL:speciesDir includingPropertiesForKeys:nil options:0 error:error];
    if (!files) { return nil; }
    files = [files sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        return [a.lastPathComponent compare:b.lastPathComponent];
    }];

    NSMutableArray *plants = [NSMutableArray array];
    NSMutableArray *animals = [NSMutableArray array];
    for (NSURL *file in files) {
        if (![file.pathExtension isEqualToString:@"json"]) { continue; }
        NSDictionary *doc = [EBSpeciesRepository loadJSONAtURL:file error:error];
        if (!doc) { return nil; }
        if ([doc[@"category"] isEqualToString:@"animal"]) {
            [animals addObject:[[EBAnimalSpecies alloc] initWithDocument:doc codeKey:@"species_code"]];
        } else {
            [plants addObject:[[EBPlantSpecies alloc] initWithDocument:doc codeKey:@"species_code"]];
        }
    }
    [plants sortUsingComparator:^NSComparisonResult(EBPlantSpecies *a, EBPlantSpecies *b) {
        return a.code < b.code ? NSOrderedAscending : (a.code > b.code ? NSOrderedDescending : NSOrderedSame);
    }];
    [animals sortUsingComparator:^NSComparisonResult(EBAnimalSpecies *a, EBAnimalSpecies *b) {
        return a.code < b.code ? NSOrderedAscending : (a.code > b.code ? NSOrderedDescending : NSOrderedSame);
    }];

    NSDictionary *subDoc = [EBSpeciesRepository loadJSONAtURL:[directory URLByAppendingPathComponent:@"substrates.json"]
                                                        error:error];
    if (!subDoc) { return nil; }
    NSMutableArray *subs = [NSMutableArray array];
    for (NSDictionary *item in subDoc[@"substrates"]) {
        [subs addObject:[[EBSubstrateSpec alloc] initWithDocument:item codeKey:@"substrate_code"]];
    }
    [subs sortUsingComparator:^NSComparisonResult(EBSubstrateSpec *a, EBSubstrateSpec *b) {
        return a.code < b.code ? NSOrderedAscending : (a.code > b.code ? NSOrderedDescending : NSOrderedSame);
    }];

    _plantSpecies = [plants copy];
    _animalSpecies = [animals copy];
    _substrates = [subs copy];
    return self;
}

- (EBPlantSpecies *)plantSpeciesWithCode:(NSInteger)code {
    for (EBPlantSpecies *s in _plantSpecies) {
        if (s.code == code) { return s; }
    }
    return nil;
}

@end
