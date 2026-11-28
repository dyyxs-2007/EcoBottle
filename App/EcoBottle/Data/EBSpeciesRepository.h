#import <Foundation/Foundation.h>
#import "EBSpecies.h"

NS_ASSUME_NONNULL_BEGIN

/// Loads species (EcoCore/data/species/*.json) and substrates (EcoCore/data/substrates.json).
@interface EBSpeciesRepository : NSObject
@property (nonatomic, readonly, copy) NSArray<EBPlantSpecies *> *plantSpecies;
@property (nonatomic, readonly, copy) NSArray<EBAnimalSpecies *> *animalSpecies;
@property (nonatomic, readonly, copy) NSArray<EBSubstrateSpec *> *substrates;

/// Reads the `data` folder reference bundled with the app.
+ (instancetype)defaultRepository;
- (nullable instancetype)initWithDataDirectory:(NSURL *)directory error:(NSError **)error;
- (nullable EBPlantSpecies *)plantSpeciesWithCode:(NSInteger)code;
@end

NS_ASSUME_NONNULL_END
