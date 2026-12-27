#import <Foundation/Foundation.h>
#import "eco_core.h"

NS_ASSUME_NONNULL_BEGIN

/// Numeric values are identical to eco_event_type_t.
typedef NS_ENUM(NSInteger, EBEcoEventType) {
    EBEcoEventNone = 0,
    EBEcoEventFirstCondensation = 1,
    EBEcoEventMoldEmerged = 2,
    EBEcoEventLowO2 = 3,
    EBEcoEventHighCO2 = 4,
    EBEcoEventOverheat = 5,
    EBEcoEventPlantStressed = 6,
    EBEcoEventPlantDied = 7,
    EBEcoEventFaunaBoom = 8,
    EBEcoEventFaunaCrash = 9,
    EBEcoEventCriticalWarning = 10,
    EBEcoEventCollapse = 11,
    EBEcoEventWeatherShift = 12,
    EBEcoEventHerbivoreSurge = 13
};

/// Immutable ecological event with its top-3 dominant process fluxes (for journal / autopsy).
@interface EBEcoEvent : NSObject
@property (nonatomic, readonly) EBEcoEventType type;
@property (nonatomic, readonly) double simTimeMinutes;
@property (nonatomic, readonly) double value;
@property (nonatomic, readonly) NSInteger subjectIndex;
/// eco_flux_id_t values (0 = none).
@property (nonatomic, readonly, copy) NSArray<NSNumber *> *dominantFluxIDs;
@property (nonatomic, readonly, copy) NSArray<NSNumber *> *dominantFluxValues;
- (instancetype)initWithCEvent:(const eco_event_t *)event;
- (instancetype)initWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)toDictionary;
@end

NS_ASSUME_NONNULL_END
