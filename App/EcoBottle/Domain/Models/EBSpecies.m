#import "EBSpecies.h"

@implementation EBSpeciesBase

- (instancetype)initWithDocument:(NSDictionary *)document codeKey:(NSString *)codeKey {
    self = [super init];
    if (self) {
        _speciesID = [document[@"id"] copy] ?: @"";
        _code = [document[codeKey] integerValue];
        _nameZH = [document[@"name_zh"] copy] ?: @"";
        _nameEN = [document[@"name_en"] copy] ?: @"";
        _category = [document[@"category"] copy] ?: @"substrate";
        NSDictionary *p = document[@"params"];
        _params = [p isKindOfClass:[NSDictionary class]] ? [p copy] : @{};
    }
    return self;
}

@end

@implementation EBPlantSpecies
- (BOOL)isMoss { return [self.params[@"is_moss"] boolValue]; }
- (BOOL)isTrapPlant { return [self.params[@"is_trap_plant"] boolValue]; }
@end

@implementation EBAnimalSpecies
@end

@implementation EBSubstrateSpec
@end
