/* Capture with a silent microphone, no camera, and a screen that may not be
 * recorded. */
#import <AVFoundation/AVFoundation.h>
#include <stdio.h>
#include <stdlib.h>

extern uint32_t CGMainDisplayID(void);
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static BOOL until(BOOL (^done)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!done() && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    return done();
}
static BOOL throws(void (^block)(void)) {
    @try { block(); }
    @catch (NSException *e) { return [e.name isEqualToString:NSInvalidArgumentException]; }
    return NO;
}

@interface Ear : NSObject <AVCaptureAudioDataOutputSampleBufferDelegate>
@property int buffers;
@property int64_t frames;
@property BOOL good;
@property CMTime last;
@end
@implementation Ear
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)buffer fromConnection:(AVCaptureConnection *)connection {
    const AudioStreamBasicDescription *f = CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(buffer));
    CMTime time = CMSampleBufferGetPresentationTimeStamp(buffer);
    BOOL good = f->mChannelsPerFrame == 1 && f->mBitsPerChannel == 16 && connection == output.connections.firstObject;
    good &= CMTIME_IS_NUMERIC(time) && (!self.buffers || CMTimeCompare(time, self.last) > 0);
    good &= CMBlockBufferGetDataLength(CMSampleBufferGetDataBuffer(buffer)) == (size_t)CMSampleBufferGetNumSamples(buffer) * 2;
    self.good = good && (self.good || !self.buffers);
    self.last = time;
    self.frames += CMSampleBufferGetNumSamples(buffer);
    self.buffers++;
}
@end

static void microphone(void) {
    AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeAudio];
    CHECK(device.uniqueID.length && device.localizedName.length && [device hasMediaType:AVMediaTypeAudio] && ![device hasMediaType:AVMediaTypeVideo]);
    CHECK([AVCaptureDevice deviceWithUniqueID:device.uniqueID] == device && device.formats.count == 1 && device.activeFormat);
    CHECK([AVCaptureDeviceDiscoverySession discoverySessionWithDeviceTypes:@[ AVCaptureDeviceTypeMicrophone ] mediaType:nil
                                                                  position:AVCaptureDevicePositionUnspecified].devices.firstObject == device);
    AVCaptureSession *session = [AVCaptureSession new];
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:NULL];
    AVCaptureAudioDataOutput *output = [AVCaptureAudioDataOutput new];
    Ear *ear = [Ear new];
    dispatch_queue_t queue = dispatch_queue_create("ear", NULL);
    [output setSampleBufferDelegate:ear queue:queue];
    output.audioSettings = @{AVFormatIDKey : @(kAudioFormatLinearPCM), AVNumberOfChannelsKey : @1, AVLinearPCMBitDepthKey : @16};
    CHECK([session canAddInput:input] && [session canAddOutput:output]);
    [session addInput:input];
    CHECK(![session canAddInput:input] && !output.connections.count);
    [session addOutput:output];
    AVCaptureConnection *connection = [output connectionWithMediaType:AVMediaTypeAudio];
    CHECK(connection && connection.output == output && !connection.active && connection.audioChannels.count == 2 && session.connections.count == 1);
    [session startRunning];
    CHECK(connection.active && until(^{ return (BOOL)(ear.frames > 9600); }));
    [session stopRunning];
    dispatch_sync(queue, ^{});
    int buffers = ear.buffers;
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    CHECK(ear.good && ear.buffers == buffers && !connection.active);
    [session removeInput:input];
    CHECK(!output.connections.count && [session canAddInput:input]);
    dispatch_release(queue);
}

static void camera(void) {
    AVCaptureSession *session = [AVCaptureSession new];
    AVCapturePhotoOutput *photos = [AVCapturePhotoOutput new];
    AVCaptureStillImageOutput *stills = [AVCaptureStillImageOutput new];
    [session addOutput:photos];
    [session addOutput:stills];
    [session startRunning];
    AVCapturePhotoSettings *settings = [AVCapturePhotoSettings photoSettingsWithFormat:@{AVVideoCodecKey : AVVideoCodecTypeJPEG}];
    CHECK([AVCapturePhotoSettings photoSettings].uniqueID != settings.uniqueID && ((AVCapturePhotoSettings *)[settings copy]).uniqueID == settings.uniqueID);
    CHECK(!photos.availablePhotoCodecTypes.count && ![photos connectionWithMediaType:AVMediaTypeVideo]);
    CHECK(throws(^{ [photos capturePhotoWithSettings:settings delegate:(id)settings]; }));
    CHECK(throws(^{ [stills captureStillImageAsynchronouslyFromConnection:[AVCaptureConnection new] completionHandler:^(CMSampleBufferRef b, NSError *e) {}]; }));
    [session stopRunning];
}

static void screen(void) {
    AVCaptureScreenInput *input = [[AVCaptureScreenInput alloc] initWithDisplayID:CGMainDisplayID()];
    if (!input) return; /* no display */
    AVCaptureSession *session = [AVCaptureSession new];
    AVCaptureVideoDataOutput *output = [AVCaptureVideoDataOutput new];
    [session addInput:input];
    [session addOutput:output];
    CHECK([output connectionWithMediaType:AVMediaTypeVideo] && [output.availableVideoCVPixelFormatTypes containsObject:@((UInt32)'BGRA')]);
    __block NSError *error = nil;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:AVCaptureSessionRuntimeErrorNotification object:session queue:nil
                                                           usingBlock:^(NSNotification *n) { error = n.userInfo[AVCaptureSessionErrorKey]; }];
    [session startRunning];
    CHECK(until(^{ return (BOOL)(error != nil); }) && error.code == AVErrorScreenCaptureFailed && !session.running);
    [NSNotificationCenter.defaultCenter removeObserver:token];
}

int main(void) {
    setenv("BITTEN_AUDIO_NULL", "input", 1);
    @autoreleasepool {
        microphone();
        camera();
        screen();
    }
    puts("avfoundation capture ok");
    return 0;
}
