#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Immutable species / substrate description loaded from EcoCore/data JSON files.
@interface EBSpeciesBase : NSObject
@property (nonatomic, readonly, copy) NSString *speciesID;
@property (nonatomic, readonly) NSInteger code;
@property (nonatomic, readonly, copy) NSString *nameZH;
@property (nonatomic, readonly, copy) NSString *nameEN;
@property (nonatomic, readonly, copy) NSString *category;
/// Raw numeric parameters (keys identical to the C struct field names of EcoCore).
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSNumber *> *params;
- (instancetype)initWithDocument:(NSDictionary *)document codeKey:(NSString *)codeKey;
@end

@interface EBPlantSpecies : EBSpeciesBase
@property (nonatomic, readonly) BOOL isMoss;
@property (nonatomic, readonly) BOOL isTrapPlant;
@end

@interface EBAnimalSpecies : EBSpeciesBase
@end

@interface EBSubstrateSpec : EBSpeciesBase
@end

NS_ASSUME_NONNULL_END
