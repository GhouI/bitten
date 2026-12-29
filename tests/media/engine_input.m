/* AVAudioEngine's input node: a silent microphone by the clock, with taps, connections and stops,
 * and for tests/loader/heard.py one that says something, is stuck, goes away or is refused. */
#import <AVFoundation/AVFoundation.h>
#include <AudioToolbox/AudioToolbox.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define EACH(i, n) for (int i = 0; i < (int)(n); i++)

typedef AVAudioPCMBuffer Buffer;
extern OSStatus AudioUnitGetProperty(AudioUnit, UInt32, UInt32, UInt32, void *, UInt32 *);
static BOOL soon(BOOL (^done)(void)) {
    for (int i = 0; i < 4000 && !done(); i++) usleep(1000);
    return done();
}
static AVAudioEngine *started(AVAudioEngine *engine) {
    NSError *error = nil;
    CHECK([engine startAndReturnError:&error] && !error && engine.running);
    return engine;
}
/* What a tap was given. */
@interface Ear : NSObject {
@public
    _Atomic int buffers;
    _Atomic int64_t frames;
    int64_t next, lost;
    uint64_t due;
    double late; /* the most, in seconds */
    NSMutableData *sound;
}
@end
@implementation Ear
- (AVAudioNodeTapBlock)block:(AVAudioFormat *)format size:(UInt32)size {
    return ^(Buffer *b, AVAudioTime *when) {
        CHECK([b.format isEqual:format] && b.frameLength && (!size || b.frameLength == size) && when.sampleTimeValid && when.hostTimeValid && when.sampleRate == format.sampleRate);
        if (self->buffers) {
            CHECK(when.sampleTime >= self->next && when.hostTime + 200000000 > self->due);
            self->lost += when.sampleTime - self->next;
        }
        self->next = when.sampleTime + b.frameLength;
        self->due = when.hostTime + (uint64_t)(b.frameLength / format.sampleRate * 1e9);
        self->late = fmax(self->late, ((double)[AVAudioTime hostTimeForSeconds:NSProcessInfo.processInfo.systemUptime] - (double)self->due) / 1e9);
        if (self->sound) [self->sound appendBytes:b.floatChannelData[0] length:b.frameLength * 4];
        else if (b.floatChannelData) EACH(i, b.frameLength) CHECK(!b.floatChannelData[0][i]);
        self->frames += b.frameLength;
        self->buffers++;
    };
}
- (void)hear:(AVAudioNode *)node size:(UInt32)size format:(AVAudioFormat *)format {
    [node installTapOnBus:0 bufferSize:size format:format block:[self block:format ?: [node outputFormatForBus:0] size:format ? 0 : size]];
}
@end

static void taps(void) {
    AVAudioEngine *engine = [AVAudioEngine new];
    AVAudioInputNode *input = engine.inputNode;
    AVAudioFormat *format = [input outputFormatForBus:0], *speech = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:16000 channels:1 interleaved:YES];
    CHECK(input == engine.inputNode && input.engine == engine && format.standard && format.sampleRate == 48000 && format.channelCount == 2 && [[input inputFormatForBus:0] isEqual:format]);
    UInt32 device = 0, size = sizeof device;
    CHECK(input.audioUnit && !AudioUnitGetProperty(input.audioUnit, 2000, 0, 0, &device, &size) && device == 4);
    Ear *ear = [Ear new];
    [ear hear:input size:1000 format:nil];
    CHECK(!ear->buffers && !input.lastRenderTime);
    started(engine);
    CHECK(soon(^{ return (BOOL)(ear->buffers >= 5); }) && !ear->lost && ear->late < 0.5 && input.lastRenderTime.hostTimeValid);
    /* gone while it runs, and another in its place */
    [input removeTapOnBus:0];
    usleep(20000);
    const int had = ear->buffers;
    usleep(60000);
    CHECK(ear->buffers == had);
    Ear *second = [Ear new];
    [second hear:input size:0 format:speech];
    CHECK(soon(^{ return (BOOL)(second->frames > 4000); }) && !second->lost);
    /* a pause is a time in which nothing was recorded */
    [engine pause];
    CHECK(!engine.running);
    [input removeTapOnBus:0];
    [ear hear:input size:1000 format:nil];
    usleep(100000);
    CHECK(ear->buffers == had);
    started(engine);
    CHECK(soon(^{ return (BOOL)(ear->buffers >= had + 3); }) && ear->lost > 4800);
    [engine stop];
    dispatch_sync(dispatch_get_global_queue(0, 0), ^{});
    /* one that comes when the engine runs, whose block takes it away */
    [input removeTapOnBus:0];
    started(engine);
    __block _Atomic int times = 0;
    [input installTapOnBus:0 bufferSize:256 format:nil block:^(Buffer *b, AVAudioTime *when) {
        times++;
        [input removeTapOnBus:0];
        [engine stop];
    }];
    CHECK(soon(^{ return (BOOL)!engine.running; }) && times == 1);
}
/* Into the output, on the way through a mixer, a rate and one channel, and into an AVAudioConverter. */
static void connections(void) {
    AVAudioEngine *engine = [AVAudioEngine new];
    AVAudioFormat *mono = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100 channels:1];
    AVAudioMixerNode *mixer = [AVAudioMixerNode new];
    [engine attachNode:mixer];
    [engine connect:engine.inputNode to:mixer format:[engine.inputNode outputFormatForBus:0]];
    [engine connect:mixer to:engine.mainMixerNode format:mono];
    Ear *before = [Ear new], *after = [Ear new];
    [before hear:engine.inputNode size:512 format:nil];
    [after hear:mixer size:700 format:nil];
    started(engine);
    CHECK(soon(^{ return (BOOL)(before->buffers > 5 && after->buffers > 5); }) && !before->lost && !after->lost);
    [engine disconnectNodeOutput:engine.inputNode];
    const int had = after->buffers, heard = before->buffers;
    CHECK(soon(^{ return (BOOL)(before->buffers > heard + 3 && after->buffers > had + 3); })); /* the tap keeps the microphone on, and the mixer goes on */
    [engine.inputNode removeTapOnBus:0];
    [engine connect:engine.inputNode to:mixer format:nil];
    const int then = after->buffers;
    CHECK(soon(^{ return (BOOL)(after->buffers > then + 3); }));
    [engine stop];
    AVAudioFormat *from = [engine.inputNode outputFormatForBus:0];
    AVAudioConverter *converter = [[AVAudioConverter alloc] initFromFormat:from toFormat:[[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:16000 channels:1 interleaved:NO]];
    __block _Atomic int64_t taken = 0, given = 0;
    [engine.inputNode installTapOnBus:0 bufferSize:4096 format:from block:^(Buffer *b, AVAudioTime *when) {
        Buffer *out = [[Buffer alloc] initWithPCMFormat:converter.outputFormat frameCapacity:4096];
        __block Buffer *left = b;
        CHECK([converter convertToBuffer:out error:NULL withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount asked, AVAudioConverterInputStatus *said) {
            Buffer *one = left;
            left = nil;
            *said = one ? AVAudioConverterInputStatus_HaveData : AVAudioConverterInputStatus_NoDataNow;
            return one;
        }] == AVAudioConverterOutputStatus_InputRanDry);
        taken += b.frameLength;
        given += out.frameLength;
    }];
    started(engine);
    CHECK(soon(^{ return (BOOL)(taken >= 4 * 4096); }));
    [engine stop];
    usleep(20000);
    CHECK(llabs(taken - 3 * given) < 300);
}
/* Rendered by hand the microphone is not used, and is again afterwards. */
static void hands(void) {
    AVAudioEngine *engine = [AVAudioEngine new];
    AVAudioFormat *format = [engine.inputNode outputFormatForBus:0];
    CHECK([engine enableManualRenderingMode:AVAudioEngineManualRenderingModeOffline format:format maximumFrameCount:512 error:NULL] && ![engine.inputNode outputFormatForBus:0].channelCount);
    [engine disableManualRenderingMode];
    CHECK([[engine.inputNode outputFormatForBus:0] isEqual:format]);
    Ear *ear = [Ear new];
    [ear hear:engine.inputNode size:100 format:nil];
    started(engine);
    CHECK(soon(^{ return (BOOL)(ear->buffers > 5); }));
    [engine stop];
}
/* Threads that change what records, and engines that go while it does, also from the tap itself. */
static void many(void) {
    AVAudioEngine *engine = [AVAudioEngine new];
    AVAudioInputNode *input = engine.inputNode;
    [engine connect:input to:engine.mainMixerNode format:nil];
    dispatch_apply(4, dispatch_get_global_queue(0, 0), ^(size_t who) {
        EACH(i, 40) @autoreleasepool {
            if (who == 0) {
                [engine startAndReturnError:NULL];
                usleep(4000);
                if (i & 1) [engine pause];
                else [engine stop];
            } else if (who == 1) {
                [input installTapOnBus:0 bufferSize:64 format:nil block:^(Buffer *b, AVAudioTime *when) { CHECK(b.frameLength == 64); }];
                usleep(3000);
                [input removeTapOnBus:0];
            } else if (who == 2) {
                [engine connect:input to:engine.mainMixerNode fromBus:0 toBus:(NSUInteger)i % 3 format:nil];
                usleep(2000);
                [engine disconnectNodeOutput:input];
            } else {
                (void)input.lastRenderTime;
                input.volume = (float)i / 40;
                usleep(2500);
            }
        }
    });
    [engine stop];
    EACH(i, 20) @autoreleasepool {
        __block AVAudioEngine *one = [AVAudioEngine new];
        __weak AVAudioEngine *weak = one;
        __block _Atomic int calls = 0;
        const BOOL itself = i & 1;
        [one.inputNode installTapOnBus:0 bufferSize:64 format:nil block:^(Buffer *b, AVAudioTime *when) {
            if (!calls++ && itself) one = nil;
        }];
        started(one);
        CHECK(soon(^{ return (BOOL)(calls > 0); }));
        if (!itself) one = nil;
        CHECK(soon(^{ return (BOOL)!weak; }));
    }
}

/* For heard.py. */
static int heard(NSString *way, NSString *file) {
    AVAudioEngine *engine = [AVAudioEngine new];
    AVAudioInputNode *input = engine.inputNode;
    if ([way isEqual:@"none"]) {
        CHECK(![input outputFormatForBus:0].channelCount && !input.audioUnit);
        [engine connect:engine.mainMixerNode to:engine.outputNode format:nil];
        [started(engine) stop]; /* the rest still goes */
        return 0;
    }
    if ([way isEqual:@"refused"]) {
        CHECK(AVAudioApplication.sharedInstance.recordPermission == AVAudioApplicationRecordPermissionGranted); /* nobody has asked */
        __block _Atomic int said = 0;
        [AVAudioApplication requestRecordPermissionWithCompletionHandler:^(BOOL granted) { said += granted ? 100 : 1; }];
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL granted) { said += granted ? 100 : 1; }];
        CHECK(soon(^{ return (BOOL)(said == 2); }) && AVAudioApplication.sharedInstance.recordPermission == AVAudioApplicationRecordPermissionDenied);
        CHECK([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] == AVAuthorizationStatusDenied);
    }
    Ear *ear = [Ear new];
    const BOOL silent = [way isEqual:@"refused"], stuck = [way isEqual:@"stuck"];
    if (!silent) ear->sound = [NSMutableData data];
    [ear hear:input size:480 format:nil];
    if ([way isEqual:@"through"]) [engine connect:input to:engine.mainMixerNode format:nil];
    started(engine);
    CHECK(soon(^{ return (BOOL)(ear->frames >= (stuck ? 4800 : 48000)); }));
    if (stuck) usleep(100000);
    NSDate *now = [NSDate date];
    [engine stop];
    started(engine); /* which waits until the microphone is off */
    [engine stop];
    CHECK(-now.timeIntervalSinceNow < 0.5 && ear->late < 0.5);
    if (![way isEqual:@"through"]) CHECK(ear->next - ear->frames >= 0);
    [ear->sound writeToFile:file atomically:NO];
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 3 && !strcmp(argv[1], "heard")) return heard(@(argv[2]), @(argv[3]));
        setenv("BITTEN_AUDIO_NULL", "input", 1);
        CHECK(AVAudioApplication.sharedInstance.recordPermission == AVAudioApplicationRecordPermissionGranted);
        taps();
        connections();
        hands();
        many();
    }
    printf("engine input ok\n");
    return 0;
}
