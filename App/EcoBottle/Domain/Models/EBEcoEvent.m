#import "EBEcoEvent.h"

@implementation EBEcoEvent

- (instancetype)initWithCEvent:(const eco_event_t *)e {
    self = [super init];
    if (self) {
        _type = (EBEcoEventType)e->type;
        _simTimeMinutes = e->sim_time_minutes;
        _value = e->value;
        _subjectIndex = e->subject_index;
        _dominantFluxIDs = @[@(e->dominant_flux_ids[0]), @(e->dominant_flux_ids[1]), @(e->dominant_flux_ids[2])];
        _dominantFluxValues = @[@(e->dominant_flux_values[0]), @(e->dominant_flux_values[1]),
                                @(e->dominant_flux_values[2])];
    }
    return self;
}

- (instancetype)initWithDictionary:(NSDictionary *)d {
    self = [super init];
    if (self) {
        _type = (EBEcoEventType)[d[@"type"] integerValue];
        _simTimeMinutes = [d[@"simTimeMinutes"] doubleValue];
        _value = [d[@"value"] doubleValue];
        _subjectIndex = [d[@"subjectIndex"] integerValue];
        _dominantFluxIDs = [d[@"dominantFluxIDs"] copy] ?: @[@0, @0, @0];
        _dominantFluxValues = [d[@"dominantFluxValues"] copy] ?: @[@0, @0, @0];
    }
    return self;
}

- (NSDictionary *)toDictionary {
    return @{@"type": @(_type), @"simTimeMinutes": @(_simTimeMinutes), @"value": @(_value),
             @"subjectIndex": @(_subjectIndex), @"dominantFluxIDs": _dominantFluxIDs,
             @"dominantFluxValues": _dominantFluxValues};
}

@end
