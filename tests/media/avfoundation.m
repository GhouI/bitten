/* AVFoundation says honestly that it cannot play a movie, and shows uncompressed frames. */
#import <AVFoundation/AVFoundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Watcher : NSObject
@property NSMutableArray<NSString *> *seen;
@end
@implementation Watcher
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    [self.seen addObject:path];
}
@end
static BOOL until(BOOL (^done)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!done() && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return done();
}

static void playback(void) {
    [@"not a movie" writeToFile:@"/tmp/bitten-avf.mp4" atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    AVAsset *asset = [AVAsset assetWithURL:[NSURL fileURLWithPath:@"/tmp/bitten-avf.mp4"]];
    NSArray *keys = @[ @"playable", @"tracks" ];
    __block BOOL loaded = NO;
    CHECK([asset isKindOfClass:AVURLAsset.class] && [asset statusOfValueForKey:@"playable" error:NULL] == AVKeyValueStatusUnknown);
    [asset loadValuesAsynchronouslyForKeys:keys completionHandler:^{ dispatch_async(dispatch_get_main_queue(), ^{ loaded = YES; }); }];
    CHECK(until(^{ return loaded; }));
    NSError *error = nil;
    CHECK([asset statusOfValueForKey:@"playable" error:&error] == AVKeyValueStatusLoaded && !error && !asset.playable);
    CHECK([asset statusOfValueForKey:@"tracks" error:&error] == AVKeyValueStatusFailed && error.code == AVErrorDecoderNotFound);

    AVPlayer *player = [[AVPlayer alloc] init];
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
    Watcher *watcher = [Watcher new];
    watcher.seen = [NSMutableArray array];
    [item addObserver:watcher forKeyPath:@"status" options:0 context:NULL];
    [player addObserver:watcher forKeyPath:@"rate" options:0 context:NULL];
    CHECK(item.status == AVPlayerItemStatusUnknown);
    [player replaceCurrentItemWithPlayerItem:item];
    CHECK(until(^{ return (BOOL)(item.status == AVPlayerItemStatusFailed); }));
    CHECK([item.error.domain isEqualToString:AVFoundationErrorDomain] && [watcher.seen isEqualToArray:@[ @"status" ]]);
    [player play];
    CHECK(player.rate == 0 && watcher.seen.count == 2 && CMTimeCompare(player.currentTime, kCMTimeZero) == 0);
    __block int finished = -1;
    [player seekToTime:CMTimeMake(5, 1) completionHandler:^(BOOL done) { finished = done; }];
    CHECK(until(^{ return (BOOL)(finished >= 0); }) && finished == 0);
    [item removeObserver:watcher forKeyPath:@"status"];
    [player removeObserver:watcher forKeyPath:@"rate"];
    AVPlayerLayer *layer = [AVPlayerLayer playerLayerWithPlayer:player];
    CHECK(layer.player == player && !layer.readyForDisplay && [layer.videoGravity isEqualToString:AVLayerVideoGravityResizeAspect]);
    AVPlayer *missing = [AVPlayer playerWithURL:[NSURL fileURLWithPath:@"/tmp/bitten-none.mp4"]];
    CHECK(until(^{ return (BOOL)(missing.currentItem.status == AVPlayerItemStatusFailed); }));
    CHECK(missing.currentItem.error.code == NSURLErrorFileDoesNotExist);
    [NSFileManager.defaultManager removeItemAtPath:@"/tmp/bitten-avf.mp4" error:NULL];
}

static CMSampleBufferRef frame(uint8_t blue, CMTime when, BOOL now) {
    CVPixelBufferRef image;
    CMFormatDescriptionRef format;
    CMSampleBufferRef sample;
    CHECK(CVPixelBufferCreate(NULL, 8, 4, kCVPixelFormatType_32BGRA, NULL, &image) == 0);
    uint8_t *bytes = CVPixelBufferGetBaseAddress(image);
    for (size_t i = 0; i < CVPixelBufferGetBytesPerRow(image) * 4; i += 4) {
        bytes[i] = blue;
        bytes[i + 1] = bytes[i + 2] = 0;
        bytes[i + 3] = 255;
    }
    CHECK(CMVideoFormatDescriptionCreateForImageBuffer(NULL, image, &format) == 0);
    CMSampleTimingInfo timing = {kCMTimeInvalid, when, kCMTimeInvalid};
    CHECK(CMSampleBufferCreateReadyWithImageBuffer(NULL, image, format, &timing, &sample) == 0);
    if (now)
        CFDictionarySetValue((CFMutableDictionaryRef)CFArrayGetValueAtIndex(CMSampleBufferGetSampleAttachmentsArray(sample, 1), 0),
                             kCMSampleAttachmentKey_DisplayImmediately, kCFBooleanTrue);
    CFRelease(image);
    CFRelease(format);
    return sample;
}
static int blue_of(AVSampleBufferDisplayLayer *layer) {
    if (!layer.contents) return -1;
    uint8_t pixels[8 * 4 * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 8, 4, 8, 32, space, 1 /* RGBA, premultiplied */);
    [layer renderInContext:context];
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return pixels[2 * 32 + 3 * 4 + 2];
}

static void display(void) {
    AVSampleBufferDisplayLayer *layer = [AVSampleBufferDisplayLayer layer];
    layer.bounds = CGRectMake(0, 0, 8, 4);
    layer.videoGravity = AVLayerVideoGravityResize;
    CHECK(layer.status == AVQueuedSampleBufferRenderingStatusUnknown && [layer.contentsGravity isEqualToString:kCAGravityResize]);
    CMSampleBufferRef first = frame(200, kCMTimeInvalid, YES);
    [layer enqueueSampleBuffer:first];
    CHECK(layer.status == AVQueuedSampleBufferRenderingStatusRendering && blue_of(layer) == 200);
    CMTime now = CMClockGetTime(CMClockGetHostTimeClock());
    now.value += 50000000;
    CMSampleBufferRef second = frame(90, now, NO);
    [layer.sampleBufferRenderer enqueueSampleBuffer:second];
    CHECK(blue_of(layer) == 200 && until(^{ return (BOOL)(blue_of(layer) == 90); }));
    __block BOOL flushed = NO;
    [layer.sampleBufferRenderer flushWithRemovalOfDisplayedImage:YES completionHandler:^{ flushed = YES; }];
    CHECK(flushed && !layer.contents);

    /* By a timebase of its own, a frame waits until that gets there. */
    CMTimebaseRef control;
    CMSampleBufferRef third = frame(30, CMTimeMake(5, 1), NO);
    CHECK(!CMTimebaseCreateWithSourceClock(NULL, CMClockGetHostTimeClock(), &control));
    layer.controlTimebase = control;
    CHECK(layer.timebase == control && layer.readyForMoreMediaData);
    [layer enqueueSampleBuffer:third];
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
    CHECK(!layer.contents);
    CMTimebaseSetTime(control, CMTimeMake(5, 1));
    CHECK(until(^{ return (BOOL)(blue_of(layer) == 30); }));
    layer.controlTimebase = NULL;
    [layer flushAndRemoveImage];
    CFRelease(control);
    CFRelease(third);

    CMSampleBufferRef compressed;
    CHECK(CMSampleBufferCreateReady(NULL, NULL, NULL, 0, 0, NULL, 0, NULL, &compressed) == 0);
    [layer enqueueSampleBuffer:compressed];
    CHECK(layer.status == AVQueuedSampleBufferRenderingStatusFailed && layer.error.code == AVErrorDecoderNotFound);
    [layer enqueueSampleBuffer:first];
    CHECK(!layer.contents);
    [layer flush];
    [layer enqueueSampleBuffer:first];
    CHECK(blue_of(layer) == 200 && !layer.error);
    CFRelease(first);
    CFRelease(second);
    CFRelease(compressed);
}

int main(void) {
    @autoreleasepool {
        playback();
        display();
    }
    puts("avfoundation ok");
    return 0;
}
