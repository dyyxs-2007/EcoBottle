#import "EBAmbientAudioService.h"
#import <AVFoundation/AVFoundation.h>
#include <math.h>
#include <stdatomic.h>

@implementation EBAmbientAudioService {
    AVAudioEngine *_engine;
    AVAudioSourceNode *_sourceNode;
    _Atomic float _daylight;
    _Atomic float _tapEnv;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        atomic_init(&_daylight, 0.7f);
        atomic_init(&_tapEnv, 0.0f);
    }
    return self;
}

- (void)setEnabled:(BOOL)enabled {
    if (_enabled == enabled) { return; }
    _enabled = enabled;
    if (enabled) { [self startEngine]; }
    else { [self stop]; }
}

- (void)startEngine {
    if (!_engine) {
        _engine = [[AVAudioEngine alloc] init];
        __block double phase = 0.0;
        __block float lp = 0.0f;
        __weak typeof(self) weakSelf = self;
        AVAudioFormat *fmt = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:22050.0 channels:1];
        _sourceNode = [[AVAudioSourceNode alloc] initWithFormat:fmt renderBlock:^OSStatus(BOOL *isSilence, const AudioTimeStamp *timestamp, AVAudioFrameCount frameCount, AudioBufferList *outputData) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || !strongSelf->_enabled) {
                *isSilence = YES;
                return noErr;
            }
            float day = atomic_load(&strongSelf->_daylight);
            float tap = atomic_load(&strongSelf->_tapEnv);
            float *out = (float *)outputData->mBuffers[0].mData;
            for (AVAudioFrameCount i = 0; i < frameCount; ++i) {
                float noise = ((float)(rand() & 0x7FFF) / 16383.5f) - 1.0f;
                lp = lp + 0.04f * (noise - lp); // soft pink-ish breeze
                float nightChirp = (1.0f - day) * 0.008f * sinf((float)phase * 2.0f * (float)M_PI * 1850.0f / 22050.0f);
                float ping = tap * 0.08f * sinf((float)phase * 2.0f * (float)M_PI * 980.0f / 22050.0f);
                out[i] = lp * (0.015f + 0.012f * day) + nightChirp + ping;
                phase += 1.0;
                tap *= 0.9985f;
            }
            atomic_store(&strongSelf->_tapEnv, tap);
            return noErr;
        }];
        [_engine attachNode:_sourceNode];
        [_engine connect:_sourceNode to:_engine.mainMixerNode format:fmt];
    }
    NSError *err = nil;
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryAmbient error:nil];
    [[AVAudioSession sharedInstance] setActive:YES error:nil];
    if (![_engine isRunning]) {
        [_engine startAndReturnError:&err];
    }
}

- (void)updateWithDaylight:(float)daylight bottleHealth:(float)health {
    atomic_store(&_daylight, fminf(1.0f, fmaxf(0.0f, daylight * health)));
}

- (void)triggerGlassTapPing {
    if (_enabled) {
        atomic_store(&_tapEnv, 1.0f);
    }
}

- (void)stop {
    if (_engine.isRunning) { [_engine pause]; }
}

@end
