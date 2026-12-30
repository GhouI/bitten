/* AVAudioEngine rendered by hand, where every sample can be told, and by the
 * clock without a sound server. tests/loader/heard.py listens to the rest. */
#import <AVFAudio/AVFAudio.h>
#include <pthread.h>
#include <unistd.h>
#include "aac_files.h"

typedef AVAudioPCMBuffer Buffer;
static AVAudioFormat *format_of(double rate, UInt32 channels) { return [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:channels]; }
/* Whole numbers, which floats keep: frame i of channel c is first + i, the second channel the same below zero. */
static Buffer *ramp(double rate, UInt32 channels, UInt32 frames, int first) {
    Buffer *b = [[Buffer alloc] initWithPCMFormat:format_of(rate, channels) frameCapacity:frames];
    b.frameLength = frames;
    for (UInt32 c = 0; c < channels; c++) for (UInt32 i = 0; i < frames; i++) b.floatChannelData[c][i] = (c & 1 ? -1 : 1) * (float)(first + (int)i);
    return b;
}
static AVAudioEngine *by_hand(double rate, UInt32 channels) {
    AVAudioEngine *engine = [AVAudioEngine new];
    NSError *error = nil;
    CHECK([engine enableManualRenderingMode:AVAudioEngineManualRenderingModeOffline format:format_of(rate, channels) maximumFrameCount:4096 error:&error] && !error);
    return engine;
}
static AVAudioPlayerNode *player_in(AVAudioEngine *engine, AVAudioFormat *format) {
    AVAudioPlayerNode *player = [AVAudioPlayerNode new];
    [engine attachNode:player];
    [engine connect:player to:engine.mainMixerNode format:format];
    return player;
}
static void start(AVAudioEngine *engine) {
    NSError *error = nil;
    CHECK([engine startAndReturnError:&error] && !error && engine.running);
}
/* In pieces that are not all the same. */
static Buffer *render(AVAudioEngine *engine, UInt32 frames) {
    AVAudioFormat *format = engine.manualRenderingFormat;
    Buffer *all = [[Buffer alloc] initWithPCMFormat:format frameCapacity:frames], *some = [[Buffer alloc] initWithPCMFormat:format frameCapacity:4096];
    all.frameLength = frames;
    static NSMutableArray *kept; /* for whoever asks for its floats alone */
    [kept = kept ?: [NSMutableArray array] addObject:all];
    const UInt32 sizes[] = {512, 1, 77, 1024, 300}, each = format.streamDescription->mBytesPerFrame;
    for (UInt32 done = 0, i = 0; done < frames; i++) {
        const UInt32 n = MIN(sizes[i % 5], frames - done);
        const int64_t at = engine.manualRenderingSampleTime;
        NSError *error = nil;
        CHECK([engine renderOffline:n toBuffer:some error:&error] == AVAudioEngineManualRenderingStatusSuccess && !error && some.frameLength == n && engine.manualRenderingSampleTime == at + n);
        for (UInt32 c = 0; c < all.audioBufferList->mNumberBuffers; c++)
            memcpy((char *)all.audioBufferList->mBuffers[c].mData + done * each, some.audioBufferList->mBuffers[c].mData, n * each);
        done += n;
    }
    return all;
}
#define EACH(i, n) for (int i = 0; i < (int)(n); i++)
static BOOL soon(BOOL (^done)(void)) {
    for (int i = 0; i < 2000 && !done(); i++) usleep(1000);
    return done();
}

static void buffers(void) {
    AVAudioEngine *engine = by_hand(48000, 2);
    AVAudioPlayerNode *player = player_in(engine, format_of(48000, 2));
    CHECK(player.engine == engine && [engine.attachedNodes containsObject:player] && engine.isInManualRenderingMode && !player.playing && !player.lastRenderTime);
    start(engine);
    __block int called = 0, last = -1;
    [player scheduleBuffer:ramp(48000, 2, 1000, 1) completionHandler:^{ CHECK(called++ == 0); }];
    [player scheduleBuffer:ramp(48000, 2, 1, 1001) completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack completionHandler:^(AVAudioPlayerNodeCompletionCallbackType type) {
        CHECK(called++ == 1);
        last = (int)type;
    }];
    [player scheduleBuffer:ramp(48000, 2, 1500, 1002) completionCallbackType:AVAudioPlayerNodeCompletionDataRendered completionHandler:^(AVAudioPlayerNodeCompletionCallbackType type) { called++; }];
    float *const *s = render(engine, 100).floatChannelData;
    EACH(i, 100) CHECK(!s[0][i] && !s[1][i]); /* not told to play yet */
    [player play];
    CHECK(player.playing);
    s = render(engine, 3000).floatChannelData;
    EACH(i, 3000) CHECK(s[0][i] == (i < 2501 ? i + 1 : 0) && s[1][i] == -s[0][i]);
    CHECK(soon(^{ return (BOOL)(called == 3); }) && last == AVAudioPlayerNodeCompletionDataPlayedBack);
    /* its time goes on, and what is scheduled now comes at once */
    AVAudioTime *time = [player playerTimeForNodeTime:player.lastRenderTime];
    CHECK(time.sampleTimeValid && time.sampleRate == 48000 && time.sampleTime < 3000 && time.sampleTime >= 3000 - 1024);
    CHECK([player nodeTimeForPlayerTime:time].sampleTime == player.lastRenderTime.sampleTime);
    [player scheduleBuffer:ramp(48000, 2, 50, 7) completionHandler:nil];
    s = render(engine, 60).floatChannelData;
    EACH(i, 60) CHECK(s[0][i] == (i < 50 ? i + 7 : 0));
    /* paused in the middle, by itself and with the engine */
    [player scheduleBuffer:ramp(48000, 2, 900, 1) completionHandler:nil];
    s = render(engine, 300).floatChannelData;
    EACH(i, 300) CHECK(s[0][i] == i + 1);
    [player pause];
    CHECK(!player.playing && ![player playerTimeForNodeTime:player.lastRenderTime]);
    s = render(engine, 70).floatChannelData;
    EACH(i, 70) CHECK(!s[0][i]);
    [player play];
    s = render(engine, 300).floatChannelData;
    EACH(i, 300) CHECK(s[0][i] == i + 301);
    [engine pause];
    CHECK(!engine.running && player.playing && !player.lastRenderTime);
    Buffer *one = [[Buffer alloc] initWithPCMFormat:format_of(48000, 2) frameCapacity:10];
    NSError *error = nil;
    CHECK([engine renderOffline:10 toBuffer:one error:&error] == AVAudioEngineManualRenderingStatusError && error.code == AVAudioEngineManualRenderingErrorNotRunning);
    start(engine);
    s = render(engine, 400).floatChannelData;
    EACH(i, 400) CHECK(s[0][i] == (i < 300 ? i + 601 : 0));
    /* stopped: all that was scheduled is over */
    called = 0;
    EACH(i, 5) [player scheduleBuffer:ramp(48000, 2, 100, 1) completionHandler:^{ called++; }];
    [player stop];
    CHECK(!player.playing && soon(^{ return (BOOL)(called == 5); }));
    [player play];
    s = render(engine, 100).floatChannelData;
    EACH(i, 100) CHECK(!s[0][i]);
    CHECK([player playerTimeForNodeTime:player.lastRenderTime].sampleTime < 100);
    [engine stop];
    CHECK(!player.playing);
}
static void options(void) {
    AVAudioEngine *engine = by_hand(48000, 1);
    AVAudioPlayerNode *player = player_in(engine, format_of(48000, 1));
    start(engine);
    [player play];
    __block int loops = 0, ended = 0;
    [player scheduleBuffer:ramp(48000, 1, 100, 1) atTime:nil options:AVAudioPlayerNodeBufferLoops completionHandler:^{ loops++; }];
    float *s = render(engine, 1050).floatChannelData[0];
    EACH(i, 1050) CHECK(s[i] == i % 100 + 1);
    [player scheduleBuffer:ramp(48000, 1, 10, 501) atTime:nil options:AVAudioPlayerNodeBufferInterruptsAtLoop completionHandler:nil];
    [player scheduleBuffer:ramp(48000, 1, 100, 1) atTime:nil options:AVAudioPlayerNodeBufferLoops completionHandler:^{ ended++; }];
    usleep(20000);
    CHECK(!loops);
    s = render(engine, 100).floatChannelData[0];
    EACH(i, 100) CHECK(s[i] == (i < 50 ? i + 51 : i < 60 ? i + 451 : i - 59));
    CHECK(soon(^{ return (BOOL)(loops == 1); }) && !ended);
    [player scheduleBuffer:ramp(48000, 1, 10, 701) atTime:nil options:AVAudioPlayerNodeBufferInterrupts completionHandler:nil];
    s = render(engine, 20).floatChannelData[0];
    EACH(i, 20) CHECK(s[i] == (i < 10 ? i + 701 : 0));
    CHECK(soon(^{ return (BOOL)(ended == 1); }));
    /* at times, given out of order, one of them cutting off another, one past */
    [player stop];
    AVAudioTime *(^at)(int64_t, double) = ^(int64_t sample, double rate) { return [AVAudioTime timeWithSampleTime:sample atRate:rate]; };
    [player scheduleBuffer:ramp(48000, 1, 100, 1) atTime:at(2000, 48000) options:0 completionHandler:nil];
    [player scheduleBuffer:ramp(48000, 1, 100, 1) atTime:at(250, 24000) options:0 completionHandler:nil];
    [player scheduleBuffer:ramp(48000, 1, 10, 901) atTime:at(2050, 48000) options:AVAudioPlayerNodeBufferInterrupts completionHandler:nil];
    [player scheduleBuffer:ramp(48000, 1, 10, 801) atTime:at(3, 48000) options:0 completionHandler:nil];
    [player playAtTime:at(player.lastRenderTime.sampleTime + 1000, 48000)];
    const int late = 1000 - 20; /* the last render was one of 20 frames */
    s = render(engine, 4000).floatChannelData[0];
    EACH(i, 4000) {
        const int t = i - late;
        CHECK(s[i] == (t >= 3 && t < 13 ? 798 + t : t >= 500 && t < 600 ? t - 499 : t >= 2000 && t < 2050 ? t - 1999 : t >= 2050 && t < 2060 ? t - 2050 + 901 : 0));
    }
}
/* Two that are told the same time start together, whenever they were told. */
static void together(void) {
    AVAudioEngine *engine = by_hand(48000, 1);
    AVAudioPlayerNode *a = player_in(engine, format_of(48000, 1)), *b = player_in(engine, format_of(48000, 1));
    start(engine);
    render(engine, 777);
    [a scheduleBuffer:ramp(48000, 1, 2000, 1) completionHandler:nil];
    [b scheduleBuffer:ramp(48000, 1, 2000, 1) completionHandler:nil];
    AVAudioTime *time = [AVAudioTime timeWithSampleTime:1777 atRate:48000];
    [a playAtTime:time];
    render(engine, 400);
    [b playAtTime:time];
    float *s = render(engine, 1600).floatChannelData[0];
    EACH(i, 1600) CHECK(s[i] == (i < 600 ? 0 : 2 * (i - 599)));
}
/* By the host's clock, as what is rendered says it. */
static void punctual(void) {
    AVAudioEngine *engine = [AVAudioEngine new];
    AVAudioPlayerNode *player = player_in(engine, format_of(48000, 1));
    start(engine);
    __block uint64_t first = 0;
    [engine.mainMixerNode installTapOnBus:0 bufferSize:200 format:nil block:^(Buffer *b, AVAudioTime *when) {
        EACH(i, b.frameLength) if (!first && b.floatChannelData[0][i]) first = when.hostTime + (uint64_t)(i / when.sampleRate * 1e9);
    }];
    [player scheduleBuffer:ramp(48000, 1, 2000, 1) atTime:[AVAudioTime timeWithSampleTime:480 atRate:48000] options:0 completionHandler:nil];
    const uint64_t at = [AVAudioTime hostTimeForSeconds:NSProcessInfo.processInfo.systemUptime + 0.15];
    [player playAtTime:[AVAudioTime timeWithHostTime:at]];
    CHECK(player.playing && soon(^{ return (BOOL)(first != 0); }));
    printf("%.3f ms from its time\n", ((double)first - (double)at) / 1e6 - 10);
    CHECK(fabs(((double)first - (double)at) / 1e9 - 0.01) < 0.02); /* a busy machine wakes late */
    [engine stop];
}
static void mixing(void) {
    AVAudioEngine *engine = by_hand(48000, 2);
    AVAudioPlayerNode *a = player_in(engine, format_of(48000, 2)), *b = player_in(engine, format_of(48000, 1)), *six = player_in(engine, format_of(48000, 6));
    AVAudioMixerNode *part = [AVAudioMixerNode new];
    [engine attachNode:part];
    [engine connect:six to:part format:format_of(48000, 6)];
    [engine connect:part to:engine.mainMixerNode format:nil];
    CHECK([engine outputConnectionPointsForNode:six outputBus:0].count == 1 && [engine outputConnectionPointsForNode:six outputBus:0][0].node == part);
    CHECK([engine inputConnectionPointForNode:engine.mainMixerNode inputBus:0].node == a && [engine inputConnectionPointForNode:engine.mainMixerNode inputBus:2].node == part);
    CHECK(engine.mainMixerNode.nextAvailableInputBus == 3 && [engine.mainMixerNode inputFormatForBus:1].channelCount == 1);
    start(engine);
    a.volume = 0.5f;
    a.pan = -0.5f;
    part.outputVolume = 0.25f;
    engine.mainMixerNode.outputVolume = 2;
    AVAudioMixingDestination *way = [b destinationForMixer:engine.mainMixerNode bus:1];
    way.volume = 0.125f;
    way.pan = 1;
    CHECK(way && ![b destinationForMixer:part bus:0] && way.connectionPoint.node == engine.mainMixerNode);
    [a scheduleBuffer:ramp(48000, 2, 2000, 1) completionHandler:nil];
    [b scheduleBuffer:ramp(48000, 1, 2000, 1) completionHandler:nil];
    [six scheduleBuffer:ramp(48000, 6, 2000, 1) completionHandler:nil];
    [a play];
    [b play];
    float *const *s = render(engine, 1000).floatChannelData;
    EACH(i, 1000) CHECK(s[0][i] == (i + 1) * 1.0f && s[1][i] == (i + 1) * (-0.5f + 0.25f));
    [six play]; /* of whose six channels, without a layout, the first two are known */
    a.volume = way.volume = 0;
    render(engine, 1); /* a level that changes gets there over a piece */
    s = render(engine, 500).floatChannelData;
    EACH(i, 500) CHECK(s[0][i] == (i + 2) * 0.5f && s[1][i] == (i + 2) * -0.5f);
    a.volume = 1;
    a.pan = 0;
    s = render(engine, 499).floatChannelData; /* in one piece */
    EACH(i, 498) CHECK(s[0][i + 1] > s[0][i]);
}
static void graph(void) {
    AVAudioEngine *engine = by_hand(48000, 1);
    AVAudioFormat *mono = format_of(48000, 1);
    __block double next = 0;
    __block int calls = 0;
    AVAudioSourceNode *source = [[AVAudioSourceNode alloc] initWithRenderBlock:^OSStatus(BOOL *silent, const AudioTimeStamp *when, AVAudioFrameCount frames, AudioBufferList *list) {
        CHECK(when->mSampleTime == next && list->mNumberBuffers == 1 && list->mBuffers[0].mDataByteSize == frames * 4);
        EACH(i, frames) ((float *)list->mBuffers[0].mData)[i] = (float)(next + i);
        next += frames;
        calls++;
        return 0;
    }];
    [engine attachNode:source];
    AVAudioMixerNode *one = [AVAudioMixerNode new], *two = [AVAudioMixerNode new];
    [engine attachNode:one];
    [engine attachNode:two];
    [engine connect:one to:engine.mainMixerNode format:mono];
    [engine connect:two to:engine.mainMixerNode format:mono];
    /* to both, which hear the same */
    [engine connect:source toConnectionPoints:@[[[AVAudioConnectionPoint alloc] initWithNode:one bus:0], [[AVAudioConnectionPoint alloc] initWithNode:two bus:3]] fromBus:0 format:mono];
    two.outputVolume = 2;
    start(engine);
    float *s = render(engine, 2000).floatChannelData[0];
    EACH(i, 2000) CHECK(s[i] == i * 3.0f);
    CHECK(two.nextAvailableInputBus == 0 && [engine outputConnectionPointsForNode:source outputBus:0].count == 2);
    /* changed while it runs */
    [engine disconnectNodeInput:two bus:3];
    s = render(engine, 1000).floatChannelData[0];
    EACH(i, 1000) CHECK(s[i] == i + 2000);
    [engine disconnectNodeOutput:source];
    const int had = calls;
    s = render(engine, 1000).floatChannelData[0];
    EACH(i, 1000) CHECK(!s[i]);
    CHECK(calls == had);
    next = 4000; /* its time is the engine's again */
    [engine connect:source to:engine.mainMixerNode format:mono];
    s = render(engine, 1000).floatChannelData[0];
    EACH(i, 1000) CHECK(s[i] == i + 4000);
    [engine detachNode:source];
    CHECK(!source.engine && ![engine.attachedNodes containsObject:source] && !render(engine, 10).floatChannelData[0][9]);
    /* what cannot be */
    int raised = 0;
    AVAudioPlayerNode *loose = [AVAudioPlayerNode new];
    AVAudioFormat *none = engine.inputNode ? [engine.inputNode outputFormatForBus:0] : nil;
    CHECK(none && !none.sampleRate && !none.channelCount);
    [engine attachNode:loose];
    dispatch_block_t wrong[] = {
        ^{ [engine connect:source to:one format:mono]; }, ^{ [engine connect:one to:one format:mono]; }, ^{ [engine connect:engine.mainMixerNode to:one format:mono]; },
        ^{ [engine connect:one to:loose format:mono]; }, ^{ [loose play]; }, ^{ [loose scheduleBuffer:ramp(48000, 1, 5, 1) completionHandler:nil]; },
        ^{ [engine.inputNode installTapOnBus:0 bufferSize:100 format:nil block:^(Buffer *b, AVAudioTime *t) {}]; }, ^{ [engine connect:engine.inputNode to:one format:nil]; },
    };
    EACH(i, sizeof wrong / sizeof *wrong) {
        @try { wrong[i](); printf("no exception %d\n", i); } @catch (NSException *e) { raised += [e.name isEqual:@"com.apple.coreaudio.avfaudio"]; }
    }
    CHECK(raised == sizeof wrong / sizeof *wrong);
    /* stopped from the block that renders; and nothing is called after a stop */
    __weak AVAudioEngine *weak = engine;
    AVAudioSourceNode *last = [[AVAudioSourceNode alloc] initWithRenderBlock:^OSStatus(BOOL *silent, const AudioTimeStamp *when, AVAudioFrameCount frames, AudioBufferList *list) {
        [weak stop];
        *silent = YES;
        ((float *)list->mBuffers[0].mData)[0] = 5;
        return 0;
    }];
    [engine attachNode:last];
    [engine connect:last to:engine.mainMixerNode format:mono];
    Buffer *b = [[Buffer alloc] initWithPCMFormat:mono frameCapacity:10];
    CHECK([engine renderOffline:10 toBuffer:b error:NULL] == AVAudioEngineManualRenderingStatusSuccess && !b.floatChannelData[0][0] && !engine.running);
}
static double off(const float *s, int frames, double rate, double pitch, double shift) { /* from a sine, after the first moment, in dB */
    double worst = 0;
    for (int i = 400; i < frames - 400; i++) worst = fmax(worst, fabs(s[i] - sin(2 * M_PI * pitch * (i + shift) / rate)));
    return 20 * log10(worst + 1e-20);
}
static AVAudioSourceNode *tone(AVAudioFormat *format, double pitch) {
    return [[AVAudioSourceNode alloc] initWithFormat:format renderBlock:^OSStatus(BOOL *silent, const AudioTimeStamp *when, AVAudioFrameCount frames, AudioBufferList *list) {
        EACH(i, frames) {
            const double v = sin(2 * M_PI * pitch * (when->mSampleTime + i) / format.sampleRate);
            if (format.commonFormat == AVAudioPCMFormatInt16) EACH(c, format.channelCount) ((int16_t *)list->mBuffers[0].mData)[i * (int)format.channelCount + c] = (int16_t)lrint(v * 32767);
            else EACH(c, format.channelCount) ((float *)list->mBuffers[c].mData)[i] = (float)v;
        }
        return 0;
    }];
}
static void conversion(void) {
    static const double rates[] = {44100, 96000, 8000, 22050, 48000};
    EACH(i, 5) {
        AVAudioEngine *engine = by_hand(48000, 2);
        const double pitch = rates[i] < 44100 ? 1000 : 10000;
        AVAudioSourceNode *source = tone(format_of(rates[i], 1), pitch);
        [engine attachNode:source];
        [engine connect:source to:engine.mainMixerNode format:format_of(rates[i], 1)];
        start(engine);
        Buffer *b = render(engine, 9000);
        const double db = off(b.floatChannelData[0], 9000, 48000, pitch, 0);
        printf("%g Hz to 48000, a tone of %g Hz: %.1f dB\n", rates[i], pitch, db);
        CHECK(db < -90 && !memcmp(b.floatChannelData[0], b.floatChannelData[1], 9000 * 4));
    }
    /* the block's own samples, 16 bits side by side, to a connection of another rate, and out as such again */
    AVAudioEngine *engine = [AVAudioEngine new];
    AVAudioFormat *small = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:44100 channels:2 interleaved:YES];
    CHECK([engine enableManualRenderingMode:AVAudioEngineManualRenderingModeOffline format:small maximumFrameCount:4096 error:NULL]);
    AVAudioSourceNode *source = tone([[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:32000 channels:2 interleaved:YES], 5000);
    [engine attachNode:source];
    [engine connect:source to:engine.mainMixerNode format:format_of(48000, 2)];
    start(engine);
    Buffer *b = render(engine, 9000);
    float *s = malloc(9000 * 4);
    EACH(i, 9000) {
        CHECK(b.int16ChannelData[0][2 * i] == b.int16ChannelData[0][2 * i + 1]);
        s[i] = b.int16ChannelData[0][2 * i] / 32767.0f;
    }
    CHECK(off(s, 9000, 44100, 5000, 0) < -80);
    free(s);
    /* buffers of other samples than floats keep their value */
    engine = by_hand(48000, 1);
    AVAudioPlayerNode *player = player_in(engine, format_of(48000, 1));
    Buffer *whole = [[Buffer alloc] initWithPCMFormat:[[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:48000 channels:1 interleaved:NO] frameCapacity:500];
    whole.frameLength = 500;
    EACH(i, 500) whole.int16ChannelData[0][i] = (int16_t)(i * 60 - 15000);
    [player scheduleBuffer:whole completionHandler:nil];
    start(engine);
    [player play];
    s = render(engine, 500).floatChannelData[0];
    EACH(i, 500) CHECK(s[i] == (i * 60 - 15000) / 32768.0f);
}
static NSURL *wave_file(NSString *path, UInt32 rate, UInt32 channels, UInt32 frames) { /* 16 bits: 1, 2, ... */
    NSURL *url = [NSURL fileURLWithPath:path];
    @autoreleasepool {
        AVAudioFormat *f = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:rate channels:channels interleaved:YES];
        AVAudioFile *file = [[AVAudioFile alloc] initForWriting:url settings:f.settings commonFormat:AVAudioPCMFormatInt16 interleaved:YES error:NULL];
        Buffer *b = [[Buffer alloc] initWithPCMFormat:f frameCapacity:frames];
        b.frameLength = frames;
        EACH(i, frames * channels) b.int16ChannelData[0][i] = (int16_t)(i / (int)channels + 1);
        CHECK([file writeFromBuffer:b error:NULL]);
        [file close];
    }
    return url;
}
static void files(NSString *folder) {
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:wave_file([folder stringByAppendingPathComponent:@"ramp.wav"], 48000, 2, 20000) error:NULL];
    CHECK(file.length == 20000);
    AVAudioEngine *engine = by_hand(48000, 2);
    AVAudioPlayerNode *player = player_in(engine, file.processingFormat);
    start(engine);
    __block int called = 0;
    file.framePosition = 77; /* which is the program's own */
    [player scheduleFile:file atTime:nil completionHandler:^{ called++; }];
    [player scheduleSegment:file startingFrame:1000 frameCount:500 atTime:nil completionHandler:^{ called++; }];
    [player scheduleSegment:file startingFrame:19990 frameCount:500 atTime:nil completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack completionHandler:^(AVAudioPlayerNodeCompletionCallbackType type) { called++; }];
    [player scheduleBuffer:ramp(48000, 2, 10, 1) completionHandler:nil];
    [player play];
    Buffer *b = render(engine, 21000);
    EACH(i, 21000) CHECK(b.floatChannelData[0][i] == (i < 20000 ? (i + 1) / 32768.0f : i < 20500 ? (i - 18999) / 32768.0f : i < 20510 ? (i - 509) / 32768.0f : i < 20520 ? i - 20509 : 0));
    CHECK(file.framePosition == 77 && soon(^{ return (BOOL)(called == 3); }));
    /* at another rate its frames are as many as they last, and it follows a connection that changes */
    file = [[AVAudioFile alloc] initForReading:wave_file([folder stringByAppendingPathComponent:@"slow.wav"], 24000, 1, 6000) error:NULL];
    [player stop];
    [player scheduleFile:file atTime:nil completionHandler:^{ called++; }];
    [player play];
    b = render(engine, 6000);
    for (int i = 200; i < 6000; i++) CHECK(fabs(b.floatChannelData[1][i] * 32768 - (i / 2.0 + 1)) < 0.05);
    [engine connect:player to:engine.mainMixerNode format:format_of(24000, 1)];
    b = render(engine, 7000);
    for (int i = 200; i < 5700; i++) CHECK(fabs(b.floatChannelData[1][i] * 32768 - (i / 2.0 + 3001)) < 1);
    for (int i = 6200; i < 7000; i++) CHECK(fabs(b.floatChannelData[1][i]) < 1e-6);
    CHECK(soon(^{ return (BOOL)(called == 4); }));
}
static void taps(void) {
    AVAudioEngine *engine = by_hand(48000, 2);
    AVAudioPlayerNode *player = player_in(engine, format_of(48000, 2));
    NSMutableArray *whole = [NSMutableArray array], *slow = [NSMutableArray array];
    pthread_t me = pthread_self();
    [engine.mainMixerNode installTapOnBus:0 bufferSize:1000 format:nil block:^(Buffer *b, AVAudioTime *when) {
        CHECK(b.frameLength == 1000 && when.sampleTimeValid && when.sampleTime == (int64_t)whole.count * 1000 && !pthread_equal(me, pthread_self()));
        @synchronized(whole) { [whole addObject:b]; }
    }];
    [player installTapOnBus:0 bufferSize:1024 format:[[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt32 sampleRate:24000 channels:1 interleaved:NO] block:^(Buffer *b, AVAudioTime *when) {
        CHECK(b.format.sampleRate == 24000 && b.int32ChannelData && when.sampleRate == 24000);
        @synchronized(slow) { [slow addObject:b]; }
    }];
    BOOL raised = NO;
    @try { [player installTapOnBus:0 bufferSize:1 format:nil block:^(Buffer *b, AVAudioTime *when) {}]; } @catch (NSException *e) { raised = YES; }
    CHECK(raised);
    start(engine);
    player.volume = 0.5f; /* which is the mixer's to do */
    Buffer *quiet = ramp(48000, 2, 5120, 1);
    EACH(i, 5120) quiet.floatChannelData[0][i] /= 8192;
    [player scheduleBuffer:quiet completionHandler:nil];
    [player play];
    render(engine, 5120);
    CHECK(soon(^{ @synchronized(whole) { return (BOOL)(whole.count == 5); } }) && soon(^{ @synchronized(slow) { return (BOOL)(slow.count == 5); } }));
    EACH(k, 5) EACH(i, 1000) CHECK(((Buffer *)whole[(NSUInteger)k]).floatChannelData[0][i] == (k * 1000 + i + 1) / 16384.0f);
    int at = 0;
    for (Buffer *b in slow) EACH(i, b.frameLength) {
        if (at > 100 && at < 2400) CHECK(fabs(b.int32ChannelData[0][i] / 2147483648.0 - (2 * at + 1) / 8192.0) < 1e-4);
        at++;
    }
    CHECK(at > 2400 && at <= 2560);
    [engine.mainMixerNode removeTapOnBus:0];
    render(engine, 3000);
    usleep(20000);
    CHECK(whole.count == 5);
}
static void hands(void) {
    AVAudioEngine *engine = [AVAudioEngine new];
    NSError *error = nil;
    Buffer *b = [[Buffer alloc] initWithPCMFormat:format_of(48000, 1) frameCapacity:5000];
    CHECK(!engine.isInManualRenderingMode && [engine renderOffline:10 toBuffer:b error:&error] == AVAudioEngineManualRenderingStatusError && error.code == AVAudioEngineManualRenderingErrorInvalidMode);
    CHECK([engine enableManualRenderingMode:AVAudioEngineManualRenderingModeRealtime format:format_of(48000, 1) maximumFrameCount:1000 error:NULL]);
    CHECK(engine.manualRenderingMaximumFrameCount == 1000 && engine.manualRenderingMode == AVAudioEngineManualRenderingModeRealtime && [engine.manualRenderingFormat isEqual:format_of(48000, 1)]);
    /* what goes in is the program's too */
    __block int at = 0, most = 700;
    Buffer *in = ramp(48000, 1, 1000, 0);
    CHECK([engine.inputNode setManualRenderingInputPCMFormat:format_of(48000, 1) inputBlock:^const AudioBufferList *(AVAudioFrameCount frames) {
        const int n = MIN((int)frames, most - at);
        if (n <= 0) return NULL;
        EACH(i, n) in.floatChannelData[0][i] = (float)(at + i);
        at += n;
        in.frameLength = (AVAudioFrameCount)n;
        return in.audioBufferList;
    }]);
    [engine connect:engine.inputNode to:engine.mainMixerNode format:nil];
    start(engine);
    CHECK(![engine enableManualRenderingMode:AVAudioEngineManualRenderingModeOffline format:format_of(48000, 1) maximumFrameCount:10 error:&error] && error.code == AVAudioEngineManualRenderingErrorInitialized);
    CHECK([engine renderOffline:1001 toBuffer:b error:&error] == AVAudioEngineManualRenderingStatusError && error.code == -10874);
    AVAudioEngineManualRenderingBlock block = engine.manualRenderingBlock;
    OSStatus status = 1;
    b.frameLength = 500;
    CHECK(block(500, b.mutableAudioBufferList, &status) == AVAudioEngineManualRenderingStatusSuccess && !status && b.floatChannelData[0][499] == 499);
    CHECK(block(500, b.mutableAudioBufferList, &status) == AVAudioEngineManualRenderingStatusInsufficientDataFromInputNode && b.floatChannelData[0][199] == 699 && !b.floatChannelData[0][200]);
    [engine disableManualRenderingMode];
    CHECK(!engine.running && !engine.isInManualRenderingMode && [engine.outputNode outputFormatForBus:0].channelCount == 2);
    /* now it would have to be a microphone */
    error = nil;
    CHECK(![engine startAndReturnError:&error] && error.code && !engine.running && [engine.inputNode outputFormatForBus:0].channelCount == 0);
    [engine disconnectNodeOutput:engine.inputNode];
    CHECK(![engine.inputNode setVoiceProcessingEnabled:YES error:&error] && !engine.inputNode.voiceProcessingEnabled);
    __block int told = 0;
    [AVAudioUnit instantiateWithComponentDescription:(AudioComponentDescription){'aufx', 'rvb2', 'appl', 0, 0} options:0 completionHandler:^(AVAudioUnit *unit, NSError *e) { told = !unit && e.code == -3000; }];
    CHECK(soon(^{ return (BOOL)told; }));
}
static void times(void) {
    AVAudioTime *anchor = [AVAudioTime timeWithHostTime:5000000000 sampleTime:48000 atRate:48000];
    AVAudioTime *t = [[AVAudioTime timeWithHostTime:5500000000] extrapolateTimeFromAnchor:anchor];
    CHECK(t.sampleTimeValid && t.sampleTime == 72000 && t.sampleRate == 48000);
    t = [[AVAudioTime timeWithSampleTime:11025 atRate:44100] extrapolateTimeFromAnchor:anchor];
    CHECK(t.hostTimeValid && t.hostTime == 4250000000 && t.sampleTime == 11025);
    CHECK([AVAudioTime hostTimeForSeconds:1.5] == 1500000000 && [AVAudioTime secondsForHostTime:250000000] == 0.25);
    CHECK(![AVAudioTime timeWithHostTime:1].sampleTimeValid && [[AVAudioTime alloc] initWithSampleTime:7 atRate:2].audioTimeStamp.mSampleTime == 7);
}

/* By the clock: threads that change everything at once, and engines that go while they play. */
static uint32_t dice(uint32_t *seed) { return *seed = *seed * 1664525 + 1013904223, *seed >> 8; }
static void running(void) {
    AVAudioEngine *engine = [AVAudioEngine new];
    AVAudioFormat *stereo = format_of(44100, 2);
    __block int64_t next = 0;
    __block int wrong = 0, order = 0, done = 0;
    __block BOOL allowed = YES;
    AVAudioSourceNode *source = [[AVAudioSourceNode alloc] initWithRenderBlock:^OSStatus(BOOL *silent, const AudioTimeStamp *when, AVAudioFrameCount frames, AudioBufferList *list) {
        wrong += !allowed || when->mSampleTime < next || !(when->mFlags & kAudioTimeStampHostTimeValid);
        next = (int64_t)when->mSampleTime + frames;
        return 0;
    }];
    [engine attachNode:source];
    [engine connect:source to:engine.mainMixerNode format:stereo];
    AVAudioPlayerNode *player = player_in(engine, stereo);
    NSDate *began = [NSDate date];
    start(engine);
    CHECK([engine.outputNode outputFormatForBus:0].sampleRate > 0 && engine.outputNode.audioUnit);
    [player scheduleBuffer:ramp(44100, 2, 4410, 1) completionHandler:^{ order = order * 10 + 1; }];
    [player scheduleBuffer:ramp(44100, 2, 4410, 1) completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack completionHandler:^(AVAudioPlayerNodeCompletionCallbackType type) {
        done = (int)(-began.timeIntervalSinceNow * 1000); /* before what is waited for */
        order = order * 10 + 2;
        [player stop]; /* which must not wait for this */
    }];
    [player play];
    CHECK(soon(^{ return (BOOL)(order == 12); }) && done >= 200 && done < 2000);
    CHECK(player.lastRenderTime == nil || player.lastRenderTime.hostTimeValid);
    const int64_t had = next;
    [engine pause];
    allowed = NO; /* no block runs once it has returned */
    usleep(30000);
    allowed = YES;
    start(engine);
    CHECK(soon(^{ return (BOOL)(next > had + 4410); }));
    [engine stop];
    CHECK(!wrong && !engine.running && had > 44100 / 6);
}
static void many(void) {
    @autoreleasepool {
        AVAudioEngine *engine = [AVAudioEngine new];
        NSArray<AVAudioFormat *> *formats = @[format_of(48000, 2), format_of(44100, 1), format_of(22050, 2)];
        AVAudioMixerNode *part = [AVAudioMixerNode new];
        [engine attachNode:part];
        [engine connect:part to:engine.mainMixerNode format:nil];
        start(engine);
        __block _Atomic int scheduled = 0, called = 0;
        dispatch_group_t all = dispatch_group_create();
        for (uint32_t t = 0; t < 4; t++) dispatch_group_async(all, dispatch_get_global_queue(0, 0), ^{
            uint32_t seed = t + 1;
            for (int round = 0; round < 60; round++) @autoreleasepool {
                AVAudioFormat *f = formats[dice(&seed) % 3];
                AVAudioPlayerNode *player = [AVAudioPlayerNode new];
                [engine attachNode:player];
                [engine connect:player to:dice(&seed) & 1 ? part : engine.mainMixerNode format:f];
                [player installTapOnBus:0 bufferSize:64 format:nil block:^(Buffer *b, AVAudioTime *when) { CHECK(b.frameLength == 64); }];
                for (int i = 0; i < 4; i++) {
                    scheduled++;
                    [player scheduleBuffer:ramp(f.sampleRate, f.channelCount, 1 + dice(&seed) % 900, 1) completionHandler:^{ called++; }];
                }
                [player play];
                player.volume = (float)(dice(&seed) % 100) / 100;
                usleep(dice(&seed) % 8000);
                if (dice(&seed) & 1) [engine connect:player to:part format:formats[dice(&seed) % 3]];
                if (dice(&seed) & 1) [player removeTapOnBus:0];
                if (dice(&seed) & 1) [player pause];
                usleep(dice(&seed) % 4000);
                [engine detachNode:player];
            }
        });
        dispatch_group_wait(all, DISPATCH_TIME_FOREVER);
        dispatch_release(all);
        CHECK(soon(^{ return (BOOL)(called == scheduled); }) && scheduled == 960 && engine.attachedNodes.count == 3);
    }
    /* let go of while they play, some of them from the thread that renders */
    __block _Atomic int gone = 0;
    EACH(i, 40) @autoreleasepool {
        __block AVAudioEngine *engine = [AVAudioEngine new];
        __weak AVAudioEngine *weak = engine;
        AVAudioSourceNode *source = [[AVAudioSourceNode alloc] initWithRenderBlock:^OSStatus(BOOL *silent, const AudioTimeStamp *when, AVAudioFrameCount frames, AudioBufferList *list) {
            if (i & 1) engine = nil;
            return 0;
        }];
        [engine attachNode:source];
        [engine connect:source to:engine.mainMixerNode format:format_of(48000, 2)];
        start(engine);
        if (i % 3 == 0) usleep(1000);
        if (!(i & 1)) engine = nil;
        CHECK(soon(^{ return (BOOL)!weak; }));
        gone++;
    }
    CHECK(gone == 40);
}

/* For heard.py: a file through a player, or a sound of our own as AAC, in one of several ways. */
static int heard(NSString *what, NSString *way) {
    BOOL isFolder = NO;
    [NSFileManager.defaultManager fileExistsAtPath:what isDirectory:&isFolder];
    if (isFolder) {
        NSData *cookie;
        NSArray<NSData *> *packets = encoded(&cookie);
        NSMutableData *all = [NSMutableData dataWithLength:FRAMES * 8];
        EACH(i, 2 * FRAMES) ((float *)all.mutableBytes)[i] = wave(i / 2, i & 1);
        [all writeToFile:[what stringByAppendingPathComponent:@"wave.floats"] atomically:NO];
        what = [what stringByAppendingPathComponent:@"wave.m4a"];
        [movie(packets, cookie, (struct kind){"soun", "mp4a", 1, PRIMING}) writeToFile:what atomically:NO];
    }
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:[NSURL fileURLWithPath:what] error:NULL];
    AVAudioEngine *engine = [AVAudioEngine new];
    AVAudioPlayerNode *player = player_in(engine, file.processingFormat);
    __block _Atomic int left = 1;
    AVAudioPlayerNodeCompletionHandler over = ^(AVAudioPlayerNodeCompletionCallbackType type) { left--; };
    if ([way isEqual:@"half"]) player.volume = 0.5f;
    if ([way isEqual:@"left"]) player.pan = -1;
    if ([way isEqual:@"twice"]) {
        left++;
        [player scheduleFile:file atTime:nil completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack completionHandler:over];
    }
    const int64_t from = [way isEqual:@"later"] ? file.length / 2 : 0;
    [player scheduleSegment:file startingFrame:from frameCount:(AVAudioFrameCount)(file.length - from) atTime:nil completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack completionHandler:over];
    start(engine);
    [player play];
    int64_t (^at)(void) = ^{ return [player playerTimeForNodeTime:player.lastRenderTime ?: [AVAudioTime timeWithSampleTime:0 atRate:1]].sampleTime; };
    if ([way isEqual:@"paused"] || [way isEqual:@"engine"]) {
        const BOOL all = [way isEqual:@"engine"];
        CHECK(soon(^{ return (BOOL)(at() > 4800); }));
        if (all) [engine pause];
        else [player pause];
        usleep(200000);
        if (all) start(engine);
        else [player play];
    }
    if ([way isEqual:@"stuck"] || [way isEqual:@"restart"]) { /* the speaker takes nothing after the first moment */
        int64_t before = -1;
        for (int i = 0; i < 50 && (before <= 0 || at() != before); i++) before = at(), usleep(200000);
        CHECK(at() == before && before < file.length);
        NSDate *now = [NSDate date];
        if ([way isEqual:@"restart"]) {
            [engine pause];
            start(engine);
            CHECK(-now.timeIntervalSinceNow < 1.5);
            now = [NSDate date];
        }
        [engine stop];
        start(engine); /* which waits until it has stopped */
        CHECK(-now.timeIntervalSinceNow < 1.5);
        if ([way isEqual:@"stuck"]) return 0;
        [player stop];
        Buffer *fresh = ramp(48000, 2, 24000, 0);
        EACH(i, 24000) fresh.floatChannelData[0][i] = fresh.floatChannelData[1][i] = -0.25f;
        __block _Atomic int done = 0;
        [player scheduleBuffer:fresh completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack completionHandler:^(AVAudioPlayerNodeCompletionCallbackType type) { done++; }];
        CHECK([[NSData data] writeToFile:[what stringByAppendingString:@".resume"] atomically:NO]);
        [player play];
        CHECK(soon(^{ return (BOOL)done; }));
        [engine stop];
        return 0;
    }
    if ([way isEqual:@"changes"]) { /* others come and go, and it is not to be heard */
        uint32_t seed = 1;
        while (left) @autoreleasepool {
            AVAudioPlayerNode *other = player_in(engine, format_of(dice(&seed) & 1 ? 44100 : 48000, 1));
            Buffer *silent = ramp(48000, 1, 700, 0);
            EACH(i, 700) silent.floatChannelData[0][i] = 0;
            [other scheduleBuffer:silent completionHandler:nil];
            [other play];
            [player installTapOnBus:0 bufferSize:256 format:nil block:^(Buffer *b, AVAudioTime *when) {}];
            usleep(dice(&seed) % 9000);
            [player removeTapOnBus:0];
            [engine detachNode:other];
        }
    }
    for (int i = 0; i < 10 && left; i++) soon(^{ return (BOOL)!left; });
    [engine stop];
    return left != 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 2 && !strcmp(argv[1], "heard")) return heard(@(argv[2]), argc > 3 ? @(argv[3]) : nil);
        setenv("BITTEN_AUDIO_NULL", "1", 1);
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
        [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
        times();
        buffers();
        options();
        together();
        mixing();
        graph();
        files(folder);
        taps();
        hands();
        running();
        punctual();
        many();
        conversion();
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    printf("audio engine ok\n");
    return 0;
}
