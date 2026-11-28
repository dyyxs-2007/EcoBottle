#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface EBAmbientAudioService : NSObject
@property (nonatomic, getter=isEnabled) BOOL enabled;
- (void)updateWithDaylight:(float)daylight bottleHealth:(float)health;
- (void)triggerGlassTapPing;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
