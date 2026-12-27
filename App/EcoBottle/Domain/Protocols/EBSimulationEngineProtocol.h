#import <Foundation/Foundation.h>
#import "EBBottleConfig.h"
#import "EBBottleSnapshot.h"
#import "EBEcoEvent.h"

NS_ASSUME_NONNULL_BEGIN

@protocol EBSimulationEngineProtocol;

/// Observers are notified on the main queue after every step / advance.
@protocol EBSimulationObserver <NSObject>
- (void)simulationEngine:(id<EBSimulationEngineProtocol>)engine
      didProduceSnapshot:(EBBottleSnapshot *)snapshot
                  events:(NSArray<EBEcoEvent *> *)events;
@end

FOUNDATION_EXTERN NSErrorDomain const EBSimulationEngineErrorDomain;

@protocol EBSimulationEngineProtocol <NSObject>
/// Synchronous: creates a fresh world.
- (BOOL)startWithConfig:(EBBottleConfig *)config seed:(uint64_t)seed error:(NSError **)error;
/// Synchronous: restores a world previously produced by -serializeState.
- (BOOL)restoreFromSerializedState:(NSData *)state config:(EBBottleConfig *)config error:(NSError **)error;
/// Asynchronous single step on the engine's serial queue.
- (void)stepMinutes:(double)minutes;
/// Asynchronous bulk advance (offline catch-up). `progress` (0...1) and `completion` arrive on the main queue.
- (void)advanceMinutes:(double)minutes
               maxStep:(double)maxStep
              progress:(nullable void (^)(double fraction))progress
            completion:(nullable void (^)(EBBottleSnapshot *snapshot, NSArray<EBEcoEvent *> *events))completion;
/// Blocks until all queued work finished and returns an immutable snapshot (nil before start).
- (nullable EBBottleSnapshot *)currentSnapshot;
- (nullable NSData *)serializeState;
/// Exports `fraction` (clamped 0.10...0.35) of a living plant's leaf+stem carbon as a cutting and re-baselines conservation.
- (BOOL)harvestCuttingFromPlantIndex:(NSInteger)plantIndex
                            fraction:(double)fraction
                harvestedSpeciesCode:(nullable NSInteger *)outSpeciesCode
                    harvestedCarbonG:(nullable double *)outCarbonG
                               error:(NSError **)error;
/// Exchanges headspace gas toward ambient air (re-baselines conservation).
- (BOOL)ventilateBottleWithError:(NSError **)error;
/// Adds gentle mist moisture (4..25 mL) to upper soil & headspace (re-baselines conservation).
- (BOOL)mistWaterML:(double)waterML error:(NSError **)error;
/// Inoculates 1..20 additional springtails into living fauna pool (re-baselines conservation).
- (BOOL)inoculateSpringtails:(NSInteger)count error:(NSError **)error;
/// Inoculates 1..8 amber micro-snails (herbivores) into living fauna pool (re-baselines conservation).
- (BOOL)inoculateSnails:(NSInteger)count error:(NSError **)error;
/// Inoculates 1..6 soil pseudoscorpions (carnivores) into living fauna pool (re-baselines conservation).
- (BOOL)inoculatePredators:(NSInteger)count error:(NSError **)error;
/// Prunes necrotic dead plant litter & surface mold hotspots to halt rot cascades (re-baselines conservation).
- (BOOL)pruneDeadPlantsWithError:(NSError **)error;
/// Updates external lighting placement & PPFD without breaking sealed atmosphere.
- (BOOL)updateLightingPosition:(EBLightPosition)lightPos intensityUmol:(double)umol error:(NSError **)error;
- (void)addObserver:(id<EBSimulationObserver>)observer;
- (void)removeObserver:(id<EBSimulationObserver>)observer;
@end

NS_ASSUME_NONNULL_END
