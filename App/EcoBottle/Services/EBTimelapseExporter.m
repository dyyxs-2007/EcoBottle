#import "EBTimelapseExporter.h"
#import "EBBottleSceneBuilder.h"
#import "EBVisualMapper.h"
#import "EBLabTheme.h"
#import <AVFoundation/AVFoundation.h>
#import <SceneKit/SceneKit.h>

static NSErrorDomain const EBTimelapseErrorDomain = @"com.ecobottle.timelapse";

@implementation EBTimelapseExporter

+ (void)exportTimelapseWithConfig:(EBBottleConfig *)config
                        snapshots:(NSArray<EBBottleSnapshot *> *)snapshots
                       bottleName:(NSString *)bottleName
                       renderSize:(CGSize)renderSize
                              fps:(int32_t)fps
                         progress:(void (^)(double))progress
                       completion:(void (^)(NSURL *, NSError *))completion {
    if (snapshots.count == 0) {
        NSError *err = [NSError errorWithDomain:EBTimelapseErrorDomain code:1
                                       userInfo:@{NSLocalizedDescriptionKey: @"暂无足够的整点快照用于生成延时摄影"}];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err); });
        return;
    }

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *fileName = [NSString stringWithFormat:@"ecobottle_timelapse_%@.mp4", [[NSUUID UUID] UUIDString]];
        NSURL *outURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:fileName]];
        [[NSFileManager defaultManager] removeItemAtURL:outURL error:nil];

        NSInteger w = MAX(160, ((NSInteger)renderSize.width / 2) * 2);
        NSInteger h = MAX(240, ((NSInteger)renderSize.height / 2) * 2);
        int32_t safeFPS = MAX(10, fps);

        NSError *err = nil;
        AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:outURL fileType:AVFileTypeMPEG4 error:&err];
        if (!writer) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err); });
            return;
        }

        NSDictionary *videoSettings = @{
            AVVideoCodecKey: AVVideoCodecTypeH264,
            AVVideoWidthKey: @(w),
            AVVideoHeightKey: @(h),
        };
        AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:videoSettings];
        input.expectsMediaDataInRealTime = NO;

        NSDictionary *bufAttrs = @{
            (NSString *)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (NSString *)kCVPixelBufferWidthKey: @(w),
            (NSString *)kCVPixelBufferHeightKey: @(h),
            (NSString *)kCVPixelBufferCGImageCompatibilityKey: @YES,
            (NSString *)kCVPixelBufferCGBitmapContextCompatibilityKey: @YES,
        };
        AVAssetWriterInputPixelBufferAdaptor *adaptor =
            [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input
                                                                             sourcePixelBufferAttributes:bufAttrs];
        if (![writer canAddInput:input]) {
            NSError *e = [NSError errorWithDomain:EBTimelapseErrorDomain code:2 userInfo:@{NSLocalizedDescriptionKey: @"视频编码器不可用"}];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, e); });
            return;
        }
        [writer addInput:input];
        if (![writer startWriting]) {
            NSError *we = writer.error;
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, we); });
            return;
        }
        [writer startSessionAtSourceTime:kCMTimeZero];

        EBBottleSceneBuilder *builder = [[EBBottleSceneBuilder alloc] initWithConfig:config];
        EBVisualMapper *mapper = [[EBVisualMapper alloc] init];
        SCNNode *camNode = [SCNNode node];
        camNode.camera = [SCNCamera camera];
        camNode.camera.zNear = 0.01;
        camNode.camera.fieldOfView = 36.0;
        camNode.position = SCNVector3Make(0.16f, builder.bottleHeightM * 0.62f, 0.34f);
        [camNode lookAt:SCNVector3Make(0, builder.bottleHeightM * 0.44f, 0)];
        [builder.scene.rootNode addChildNode:camNode];

        SCNRenderer *renderer = [SCNRenderer rendererWithDevice:nil options:nil];
        renderer.scene = builder.scene;
        renderer.pointOfView = camNode;

        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        for (NSUInteger i = 0; i < snapshots.count; ++i) {
            @autoreleasepool {
                while (!input.isReadyForMoreMediaData) {
                    [NSThread sleepForTimeInterval:0.005];
                }
                EBBottleSnapshot *s = snapshots[i];
                EBBottleSnapshot *prev = (i > 0) ? snapshots[i - 1] : nil;
                EBVisualState *vs = [mapper visualStateFromPrevious:prev current:s alpha:1.0
                                                           lightPos:(EBLightPosition)config.lightPos
                                                       wallPhaseSec:(double)i * 0.1];
                [builder applyVisualState:vs moldTexture:nil deltaTime:0.04];

                UIImage *shot = [renderer snapshotAtTime:(double)i / safeFPS
                                                withSize:CGSizeMake(w, h)
                                        antialiasingMode:SCNAntialiasingModeMultisampling2X];

                CVPixelBufferRef pb = NULL;
                CVReturn cvRet = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, adaptor.pixelBufferPool, &pb);
                if (cvRet == kCVReturnSuccess && pb) {
                    CVPixelBufferLockBaseAddress(pb, 0);
                    void *base = CVPixelBufferGetBaseAddress(pb);
                    size_t bpr = CVPixelBufferGetBytesPerRow(pb);
                    CGContextRef ctx = CGBitmapContextCreate(base, w, h, 8, bpr, cs,
                                                             kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
                    if (ctx && shot.CGImage) {
                        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), shot.CGImage);

                        // Watermark overlay using UIKit on top of context
                        UIGraphicsPushContext(ctx);
                        CGContextTranslateCTM(ctx, 0, h);
                        CGContextScaleCTM(ctx, 1.0, -1.0);
                        NSString *wm = [NSString stringWithFormat:@"%@ · 第 %.1f 天\nO2 %.1f%% · RH %.0f%% · %.1f °C",
                                        bottleName, s.simTimeMinutes / 1440.0, s.airO2Frac * 100.0, s.airRH * 100.0, s.airTempC];
                        NSDictionary *attrs = @{
                            NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:MAX(12.0, w * 0.032) weight:UIFontWeightSemibold],
                            NSForegroundColorAttributeName: [EBLabTheme inkPrimary],
                            NSBackgroundColorAttributeName: [[EBLabTheme paperColor] colorWithAlphaComponent:0.82],
                        };
                        [wm drawAtPoint:CGPointMake(16.0, h - MAX(52.0, h * 0.12)) withAttributes:attrs];
                        UIGraphicsPopContext();
                    }
                    if (ctx) { CGContextRelease(ctx); }
                    CVPixelBufferUnlockBaseAddress(pb, 0);
                    [adaptor appendPixelBuffer:pb withPresentationTime:CMTimeMake((int64_t)i, safeFPS)];
                    CVPixelBufferRelease(pb);
                }

                if (progress) {
                    double frac = (double)(i + 1) / (double)snapshots.count;
                    dispatch_async(dispatch_get_main_queue(), ^{ progress(frac); });
                }
            }
        }
        CGColorSpaceRelease(cs);
        [input markAsFinished];
        [writer finishWritingWithCompletionHandler:^{
            dispatch_async(dispatch_get_main_queue(), ^{
                if (writer.status == AVAssetWriterStatusCompleted) {
                    completion(outURL, nil);
                } else {
                    completion(nil, writer.error);
                }
            });
        }];
    });
}

@end
