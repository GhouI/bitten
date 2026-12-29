/* .m4a files that AVAssetWriter makes of tones that say which channel and which
 * frame they are: as long as the session, to the frame, and each sound at its
 * time. What fails says so, and what is cancelled leaves nothing. With `write
 * FOLDER` it only makes files, each beside its samples, for
 * tests/loader/sound_files.py to decode. */
#import <AVFoundation/AVFoundation.h>
#include <AudioToolbox/AudioToolbox.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
enum { AAC = kAudioFormatMPEG4AAC, PCM = kAudioFormatLinearPCM, REAL = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, WHOLE = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
       APART = kAudioFormatFlagIsNonInterleaved };

static NSString *folder;
static NSURL *place(void) {
    static int count;
    return [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.m4a", count++]]];
}
static BOOL there(NSURL *url) { return [NSFileManager.defaultManager fileExistsAtPath:url.path]; }
static uint32_t noise(void) {
    static uint32_t at = 0x2545f491;
    at ^= at << 13;
    at ^= at >> 17;
    return at ^= at << 5;
}
/* A rising tone for each channel. */
static float tone(double rate, UInt32 channel, int64_t frame) {
    const double t = (double)frame / rate;
    return (float)(0.4 * sin(2 * M_PI * (400 + 170 * channel + 300 * t) * t));
}
static AudioStreamBasicDescription pcm(double rate, UInt32 channels, UInt32 flags, UInt32 bits) {
    const UInt32 frame = bits / 8 * (flags & APART ? 1 : channels);
    return (AudioStreamBasicDescription){rate, PCM, flags, frame, 1, frame, channels, bits, 0};
}
/* Frames of the tones from one on, in any of the formats above. */
static CMSampleBufferRef sound(AudioStreamBasicDescription f, const void *layout, int64_t first, int count, CMTime when) {
    const UInt32 each = f.mBitsPerChannel / 8;
    const size_t bytes = (size_t)count * each * f.mChannelsPerFrame;
    uint8_t *data = malloc(bytes);
    for (int i = 0; i < count; i++)
        for (UInt32 c = 0; c < f.mChannelsPerFrame; c++) {
            const float v = tone(f.mSampleRate, c, first + i);
            uint8_t *to = data + each * (f.mFormatFlags & APART ? c * (UInt32)count + (UInt32)i : (UInt32)i * f.mChannelsPerFrame + c);
            if (each == 4) memcpy(to, &v, 4);
            else if (each == 2) *(int16_t *)(void *)to = (int16_t)lrintf(v * 32767);
            else *to = (uint8_t)(128 + lrintf(v * 127));
        }
    CMFormatDescriptionRef format;
    CMBlockBufferRef block;
    CMSampleBufferRef samples;
    CHECK(!CMAudioFormatDescriptionCreate(NULL, &f, layout ? 12 : 0, layout, 0, NULL, NULL, &format));
    CHECK(!CMBlockBufferCreateWithMemoryBlock(NULL, NULL, bytes, NULL, NULL, 0, bytes, kCMBlockBufferAssureMemoryNowFlag, &block) && !CMBlockBufferReplaceDataBytes(data, block, 0, bytes));
    CHECK(!CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, format, count, when, NULL, &samples));
    CFRelease(format);
    CFRelease(block);
    free(data);
    return samples;
}
static NSDictionary *settings(double rate, int channels) { return @{AVFormatIDKey : @(AAC), AVSampleRateKey : @(rate), AVNumberOfChannelsKey : @(channels)}; }
static AVAssetWriter *writer(NSURL *url, NSDictionary *how, AVAssetWriterInput **input) {
    NSError *error = nil;
    AVAssetWriter *made = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeAppleM4A error:&error];
    *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:how];
    CHECK(made && !error && [made canAddInput:*input] && !(*input).readyForMoreMediaData);
    [made addInput:*input];
    CHECK(![made canAddInput:[AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:how]]);
    return made;
}
static AVAssetWriter *started(NSURL *url, NSDictionary *how, CMTime start, AVAssetWriterInput **input) {
    AVAssetWriter *made = writer(url, how, input);
    CHECK([made startWriting] && made.status == AVAssetWriterStatusWriting && !made.error && there(url));
    [made startSessionAtSourceTime:start];
    CHECK((*input).readyForMoreMediaData);
    return made;
}
static BOOL append(AVAssetWriterInput *input, AudioStreamBasicDescription f, int64_t first, int count, CMTime when) {
    CMSampleBufferRef samples = sound(f, NULL, first, count, when);
    const BOOL good = [input appendSampleBuffer:samples];
    CFRelease(samples);
    return good;
}
static AVAssetWriterStatus finish(AVAssetWriter *writer) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
    CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)));
    dispatch_release(done);
    CHECK((writer.status == AVAssetWriterStatusFailed) == (writer.error != nil));
    return writer.status;
}

/* All of a file as floats, which is as long as it says. */
static float *heard(NSURL *url, double rate, UInt32 channels, int64_t frames) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetTrack *track = asset.tracks.firstObject;
    CHECK(asset.playable && asset.tracks.count == 1 && [track.mediaType isEqualToString:AVMediaTypeAudio]);
    const AudioStreamBasicDescription *is = CMAudioFormatDescriptionGetStreamBasicDescription((__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject);
    CHECK(is->mFormatID == AAC && is->mSampleRate == rate && is->mChannelsPerFrame == channels);
    if (CMTimeCompare(asset.duration, CMTimeMake(frames, (int32_t)rate))) printf("%lld of %d, not %lld\n", asset.duration.value, asset.duration.timescale, frames);
    CHECK(!CMTimeCompare(asset.duration, CMTimeMake(frames, (int32_t)rate)));
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
    AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:@{AVFormatIDKey : @(PCM), AVLinearPCMIsFloatKey : @YES, AVLinearPCMBitDepthKey : @32}];
    [reader addOutput:output];
    CHECK([reader startReading]);
    float *all = calloc((size_t)frames * channels + 1, 4);
    int64_t at = 0;
    for (CMSampleBufferRef samples; (samples = [output copyNextSampleBuffer]); CFRelease(samples)) {
        CHECK(!CMTimeCompare(CMSampleBufferGetPresentationTimeStamp(samples), CMTimeMake(at, (int32_t)rate)));
        const int64_t n = CMSampleBufferGetNumSamples(samples);
        CHECK(at + n <= frames && !CMBlockBufferCopyDataBytes(CMSampleBufferGetDataBuffer(samples), 0, (size_t)n * channels * 4, all + at * channels));
        at += n;
    }
    CHECK(at == frames && reader.status == AVAssetReaderStatusCompleted);
    return all;
}
/* What a file should sound like: stretches of the tones, and silence between. */
struct stretch { int64_t at, first, frames; };
static float *wanted(double rate, UInt32 channels, int64_t frames, const struct stretch *of, int count) {
    float *all = calloc((size_t)frames * channels, 4);
    for (int s = 0; s < count; s++)
        for (int64_t i = 0; i < of[s].frames && of[s].at + i < frames; i++)
            for (UInt32 c = 0; c < channels; c++) all[(of[s].at + i) * channels + c] = tone(rate, c, of[s].first + i);
    return all;
}
static void sounds_like(NSURL *url, double rate, UInt32 channels, int64_t frames, const struct stretch *of, int count, double least) {
    float *got = heard(url, rate, channels, frames), *want = wanted(rate, channels, frames, of, count);
    for (UInt32 c = 0; c < channels; c++) {
        double all = 0, other = 1e-12;
        for (int64_t i = 0; i < frames; i++) {
            const double w = want[i * channels + c], d = got[i * channels + c] - w;
            all += w * w;
            other += d * d;
        }
        if (10 * log10(all / other) < least) printf("%g Hz, channel %u of %u: %.1f dB\n", rate, (unsigned)c, (unsigned)channels, 10 * log10(all / other));
        CHECK(10 * log10(all / other) >= least);
    }
    free(got);
    free(want);
}

/* ---- sound at its time ---- */

/* In pieces of all sizes, of a session that starts anywhere. */
static void whole(NSURL *url, AudioStreamBasicDescription f, double rate, int frames, CMTime start) {
    AVAssetWriterInput *input;
    AVAssetWriter *to = started(url, settings(rate, (int)f.mChannelsPerFrame), start, &input);
    for (int at = 0, n; at < frames; at += n) {
        n = MIN(frames - at, 1 + (int)(noise() % 3000));
        CHECK(append(input, f, at, n, CMTimeAdd(start, CMTimeMake(at, (int32_t)f.mSampleRate))));
    }
    [input markAsFinished];
    CHECK(!input.readyForMoreMediaData && !append(input, f, 0, 100, start));
    CHECK(finish(to) == AVAssetWriterStatusCompleted && !append(input, f, 0, 100, start));
}
static void formats(void) {
    const struct { AudioStreamBasicDescription from; double rate; double least; } all[] = {
        {pcm(44100, 2, REAL, 32), 44100, 20}, {pcm(48000, 1, WHOLE, 16), 48000, 20}, {pcm(48000, 2, REAL | APART, 32), 48000, 20}, {pcm(22050, 2, WHOLE | APART, 16), 22050, 20},
        {pcm(8000, 1, kAudioFormatFlagIsPacked, 8), 8000, 15}, {pcm(48000, 2, REAL, 32), 44100, 20}, {pcm(22050, 1, WHOLE, 16), 48000, 15},
    };
    const CMTime starts[] = {{0, 1, 1, 0}, {123456789012345, 1000000000, 1, 0}, {-600, 600, 1, 0}};
    for (size_t i = 0; i < sizeof all / sizeof *all; i++) {
        const int frames = 20000 + (int)(noise() % 5000);
        const int64_t made = (int64_t)ceil(frames * all[i].rate / all[i].from.mSampleRate - 1e-6);
        NSURL *url = place();
        whole(url, all[i].from, all[i].rate, frames, starts[i % 3]);
        sounds_like(url, all[i].rate, all[i].from.mChannelsPerFrame, made, &(struct stretch){0, 0, made}, 1, all[i].least);
    }
    /* sizes of files that end where a packet does, and right by it */
    for (int frames = 1; frames < 4100; frames = frames < 1023 ? 1023 : frames % 1024 < 2 || frames % 1024 == 1023 ? frames + 1 : frames + 1021) {
        NSURL *url = place();
        whole(url, pcm(44100, 1, REAL, 32), 44100, frames, kCMTimeZero);
        free(heard(url, 44100, 1, frames));
    }
}
/* What is before the session or after it is left out, to the frame. */
static void sessions(void) {
    const AudioStreamBasicDescription f = pcm(48000, 2, REAL, 32);
    for (int i = 0; i < 4; i++) { /* the end is said before the last samples, after them, long after them, or where there are none */
        NSURL *url = place();
        AVAssetWriterInput *input;
        AVAssetWriter *to = started(url, settings(48000, 2), CMTimeMake(5500, 48000), &input);
        const int64_t end = i == 3 ? 90000 : 25000;
        for (int at = 0; at < (i == 2 ? 50000 : 30000); at += 2000) {
            if (!i && at == 24000) [to endSessionAtSourceTime:CMTimeMake(end, 48000)];
            CHECK(append(input, f, at, 2000, CMTimeMake(at, 48000)));
        }
        if (i) [to endSessionAtSourceTime:CMTimeMake(end, 48000)];
        CHECK(finish(to) == AVAssetWriterStatusCompleted);
        const int64_t frames = MIN(end, 30000) - 5500;
        sounds_like(url, 48000, 2, frames, &(struct stretch){0, 5500, frames}, 1, 20);
    }
    /* a session with nothing in it, by its times or since nothing came */
    for (int i = 0; i < 3; i++) {
        NSURL *url = place();
        AVAssetWriterInput *input;
        AVAssetWriter *to = started(url, settings(48000, 2), CMTimeMake(1, 1), &input);
        if (i) CHECK(append(input, f, 0, 2000, i == 1 ? kCMTimeZero : CMTimeMake(1, 1)));
        if (i == 2) [to endSessionAtSourceTime:CMTimeMake(1, 2)];
        CHECK(finish(to) == AVAssetWriterStatusFailed && to.error.code == AVErrorUnknown && !there(url));
    }
}
static void gaps(void) {
    const AudioStreamBasicDescription f = pcm(48000, 1, REAL, 32), small = pcm(48000, 1, kAudioFormatFlagIsPacked, 8);
    for (int i = 0; i < 2; i++) { /* silence is not zero in 8 bits */
        NSURL *url = place();
        AVAssetWriterInput *input;
        AVAssetWriter *to = started(url, settings(48000, 1), kCMTimeZero, &input);
        const struct stretch parts[] = {{777, 0, 9000}, {19777, 9000, 5000}, {24777, 14000, 5000}, {70000, 19000, 8000}};
        for (int s = 0; s < 4; s++) CHECK(append(input, i ? small : f, parts[s].first, (int)parts[s].frames, CMTimeMake(parts[s].at, 48000)));
        CHECK(finish(to) == AVAssetWriterStatusCompleted);
        sounds_like(url, 48000, 1, 78000, parts, 4, i ? 10 : 15);
        float *all = heard(url, 48000, 1, 78000);
        for (int at = 32000; at < 68000; at++) CHECK(fabsf(all[at]) < 1e-3f);
        free(all);
    }
    /* Times that are rounded, or that a recording has a little late, are no gaps; nor are samples that say no time. */
    for (int i = 0; i < 4; i++) {
        NSURL *url = place();
        AVAssetWriterInput *input;
        const CMTime start = CMTimeMakeWithSeconds(1234.5678, i ? 600 : 1000);
        AVAssetWriter *to = writer(url, settings(48000, 1), &input);
        input.expectsMediaDataInRealTime = i == 2;
        CHECK([to startWriting]);
        [to startSessionAtSourceTime:start];
        for (int at = 0; at < 48000; at += 480) {
            const double late = i == 2 ? noise() % 90 * 0.001 : 0, seconds = CMTimeGetSeconds(start) + at / 48000.0;
            CHECK(append(input, f, at, 480, i == 3 ? kCMTimeInvalid : i == 2 && at ? CMTimeMakeWithSeconds(seconds + late, 1000000000) : CMTimeMakeWithSeconds(seconds, start.timescale)));
        }
        CHECK(finish(to) == AVAssetWriterStatusCompleted);
        sounds_like(url, 48000, 1, 48000, &(struct stretch){0, 0, 48000}, 1, 20);
    }
    /* Frames that attachments say are not to be heard. */
    NSURL *url = place();
    AVAssetWriterInput *input;
    AVAssetWriter *to = started(url, settings(48000, 1), kCMTimeZero, &input);
    for (int at = 0; at < 20000; at += 5000) {
        CMSampleBufferRef samples = sound(f, NULL, at - (at ? 0 : 700), 5000 + (at ? 0 : 700) + (at == 15000 ? 300 : 0), CMTimeMake(at - (at ? 0 : 700), 48000));
        CFDictionaryRef before = CMTimeCopyAsDictionary(CMTimeMake(700, 48000), NULL), after = CMTimeCopyAsDictionary(CMTimeMake(300, 48000), NULL);
        if (!at) CMSetAttachment(samples, kCMSampleBufferAttachmentKey_TrimDurationAtStart, before, 1);
        if (at == 15000) CMSetAttachment(samples, kCMSampleBufferAttachmentKey_TrimDurationAtEnd, after, 1);
        CHECK([input appendSampleBuffer:samples]);
        CFRelease(before);
        CFRelease(after);
        CFRelease(samples);
    }
    CHECK(finish(to) == AVAssetWriterStatusCompleted);
    sounds_like(url, 48000, 1, 20000, &(struct stretch){0, 0, 20000}, 1, 20);
}
/* Six channels as the samples say they are, or as the settings do: the file has them in AAC's order, and a reader gives L R C LFE Ls Rs. */
static void speakers(NSURL *url, int how) {
    static const UInt32 usual[3] = {121 << 16 | 6} /* L R C LFE Ls Rs */, coded[3] = {124 << 16 | 6} /* C L R Ls Rs LFE */;
    const AudioChannelLayout said = {.mChannelLayoutTag = how == 2 ? coded[0] : usual[0]};
    NSMutableDictionary *asked = [settings(48000, 6) mutableCopy];
    if (how) asked[AVChannelLayoutKey] = [NSData dataWithBytes:&said length:sizeof said];
    AVAssetWriterInput *input;
    AVAssetWriter *to = started(url, asked, kCMTimeZero, &input);
    CMSampleBufferRef samples = sound(pcm(48000, 6, REAL, 32), how == 1 ? NULL : usual, 0, 30000, kCMTimeZero);
    CHECK([input appendSampleBuffer:samples] && finish(to) == AVAssetWriterStatusCompleted);
    CFRelease(samples);
}
/* As programs hand it over: on a queue of theirs, while there is room. */
static void asked(void) {
    NSURL *url = place();
    AVAssetWriterInput *input;
    NSMutableDictionary *how = [settings(44100, 1) mutableCopy];
    NSUInteger sizes[2];
    for (int i = 0; i < 2; i++, url = place()) {
        how[AVEncoderBitRateKey] = i ? @128000 : @32000;
        AVAssetWriter *to = started(url, how, kCMTimeZero, &input);
        dispatch_queue_t queue = dispatch_queue_create("samples", NULL);
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block int at = 0;
        AVAssetWriterInput *into = input;
        [input requestMediaDataWhenReadyOnQueue:queue usingBlock:^{
            while (into.readyForMoreMediaData && at < 44100) {
                CHECK(append(into, pcm(44100, 1, WHOLE, 16), at, 2100, CMTimeMake(at, 44100)));
                at += 2100;
            }
            [into markAsFinished];
            dispatch_semaphore_signal(done);
        }];
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) && finish(to) == AVAssetWriterStatusCompleted);
        dispatch_release(done);
        dispatch_release(queue);
        sounds_like(url, 44100, 1, 44100, &(struct stretch){0, 0, 44100}, 1, 15);
        sizes[i] = [NSData dataWithContentsOfURL:url].length;
    }
    if (sizes[0] * 3 >= sizes[1] * 2) printf("%lu %lu\n", (unsigned long)sizes[0], (unsigned long)sizes[1]);
    CHECK(sizes[0] * 3 < sizes[1] * 2);
}

/* ---- what does not come to an end ---- */

static void cancelled(void) {
    const AudioStreamBasicDescription f = pcm(44100, 2, REAL, 32);
    for (int i = 0; i < 2; i++) {
        NSURL *url = place();
        AVAssetWriterInput *input;
        AVAssetWriter *to = started(url, settings(44100, 2), kCMTimeZero, &input);
        if (i) CHECK(append(input, f, 0, 30000, kCMTimeZero));
        [to cancelWriting];
        CHECK(to.status == AVAssetWriterStatusCancelled && !to.error && !there(url) && !input.readyForMoreMediaData);
        CHECK(!append(input, f, 30000, 100, CMTimeMake(30000, 44100)) && finish(to) == AVAssetWriterStatusCancelled && !there(url));
    }
}
static void failed(void) {
    const AudioStreamBasicDescription f = pcm(44100, 2, REAL, 32);
    AVAssetWriterInput *input;
    /* Samples in another format: what came before them is a file. */
    NSURL *url = place();
    AVAssetWriter *to = started(url, settings(44100, 2), kCMTimeZero, &input);
    CHECK(append(input, f, 0, 30000, kCMTimeZero) && !append(input, pcm(48000, 2, REAL, 32), 0, 100, CMTimeMake(1, 1)));
    NSError *why = to.error.userInfo[NSUnderlyingErrorKey];
    CHECK(to.status == AVAssetWriterStatusFailed && to.error.code == AVErrorUnknown && [to.error.domain isEqualToString:AVFoundationErrorDomain]);
    CHECK([why.domain isEqualToString:NSOSStatusErrorDomain] && why.code == kExtAudioFileError_InvalidOperationOrder);
    CHECK(!input.readyForMoreMediaData && !append(input, f, 30000, 100, CMTimeMake(30000, 44100)) && finish(to) == AVAssetWriterStatusFailed);
    sounds_like(url, 44100, 2, 30000, &(struct stretch){0, 0, 30000}, 1, 20);

    /* Times of another clock than the session's */
    url = place();
    to = started(url, settings(44100, 2), kCMTimeZero, &input);
    CHECK(!append(input, f, 0, 100, CMTimeMake(1700000000, 1)) && [to.error.userInfo[NSUnderlyingErrorKey] code] == kAudioFilePositionError && !there(url));

    /* The program's order of calls */
    to = writer(place(), settings(44100, 2), &input);
    CMSampleBufferRef samples = sound(f, NULL, 0, 100, kCMTimeZero);
    BOOL raised = NO;
    @try { [input appendSampleBuffer:samples]; } @catch (NSException *e) { raised = [e.name isEqualToString:NSInternalInconsistencyException]; }
    CHECK(raised && [to startWriting]);
    raised = NO;
    @try { [input appendSampleBuffer:samples]; } @catch (NSException *e) { raised = [e.name isEqualToString:NSInternalInconsistencyException]; }
    CHECK(raised && to.status == AVAssetWriterStatusWriting);
    raised = NO;
    @try { [to startWriting]; } @catch (NSException *e) { raised = YES; }
    CHECK(raised);
    [to startSessionAtSourceTime:kCMTimeZero];
    CHECK([input appendSampleBuffer:samples] && finish(to) == AVAssetWriterStatusCompleted);
    CFRelease(samples);

    /* A file that is there stays, and there has to be a folder. */
    NSData *text = [@"Something else that is dear to someone." dataUsingEncoding:NSUTF8StringEncoding];
    url = place();
    CHECK([text writeToURL:url atomically:NO]);
    to = writer(url, settings(44100, 2), &input);
    CHECK(![to startWriting] && to.status == AVAssetWriterStatusFailed && to.error.code == AVErrorFileAlreadyExists && [[NSData dataWithContentsOfURL:url] isEqual:text]);
    to = writer([place() URLByAppendingPathComponent:@"none.m4a"], settings(44100, 2), &input);
    CHECK(![to startWriting] && to.status == AVAssetWriterStatusFailed && to.error.code == AVErrorUnknown && [to.error.userInfo[NSUnderlyingErrorKey] code] == kAudioFileFileNotFoundError);
}
static void refused(void) {
    NSDictionary *bare = @{AVFormatIDKey : @(AAC)}, *plain = @{AVFormatIDKey : @(PCM), AVSampleRateKey : @44100, AVNumberOfChannelsKey : @2};
    NSURL *url = place();
    AVAssetWriter *to = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeAppleM4A error:NULL];
    CHECK([to canApplyOutputSettings:settings(44100, 2) forMediaType:AVMediaTypeAudio] && ![to canApplyOutputSettings:settings(44100, 2) forMediaType:AVMediaTypeVideo]);
    CHECK(![to canApplyOutputSettings:nil forMediaType:AVMediaTypeVideo]);
    CHECK(![to canApplyOutputSettings:settings(44000, 2) forMediaType:AVMediaTypeAudio] && ![to canApplyOutputSettings:settings(44100, 7) forMediaType:AVMediaTypeAudio]);
    CHECK(![to canApplyOutputSettings:bare forMediaType:AVMediaTypeAudio] && ![to canApplyOutputSettings:plain forMediaType:AVMediaTypeAudio]);
    BOOL raised = NO;
    @try { [to addInput:[AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:nil]]; } @catch (NSException *e) { raised = [e.name isEqualToString:NSInvalidArgumentException]; }
    CHECK(raised && !to.inputs.count);
    /* What a Mac has an encoder for, or takes as it is, fails when it starts. */
    AVAssetWriterInput *input;
    for (int i = 0; i < 2; i++) {
        to = writer(url, i ? @{AVFormatIDKey : @((UInt32)'alac'), AVSampleRateKey : @44100, AVNumberOfChannelsKey : @2} : nil, &input);
        CHECK(![to startWriting] && to.status == AVAssetWriterStatusFailed && to.error.code == AVErrorEncoderNotFound && !there(url));
    }
    /* Speakers that AAC does not have */
    const AudioChannelLayout quad = {.mChannelLayoutTag = 108 << 16 | 4};
    NSMutableDictionary *four = [settings(44100, 4) mutableCopy];
    four[AVChannelLayoutKey] = [NSData dataWithBytes:&quad length:sizeof quad];
    to = writer(url, four, &input);
    CHECK(![to startWriting] && [to.error.userInfo[NSUnderlyingErrorKey] code] == kAudioFileUnsupportedDataFormatError && !there(url));
}

/* Files for another decoder: NAME, and NAME.raw with the frames as floats. */
static void leave(void) {
    static const struct stretch parts[] = {{0, 500, 20000}, {33000, 20500, 15000}}, one[] = {{0, 0, 22050}};
    NSURL *(^named)(NSString *) = ^(NSString *name) { return [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:name]]; };
    NSURL *urls[] = {named(@"aac-writer0-2-48000.m4a"), named(@"aac-writer1-1-22050.m4a"), named(@"aac-writer2-6-48000.m4a")};
    AVAssetWriterInput *input;
    AVAssetWriter *to = started(urls[0], settings(48000, 2), CMTimeMake(500, 48000), &input);
    CHECK(append(input, pcm(48000, 2, REAL, 32), 0, 20500, kCMTimeZero) && append(input, pcm(48000, 2, REAL, 32), 20500, 15000, CMTimeMake(33500, 48000)) && finish(to) == AVAssetWriterStatusCompleted);
    whole(urls[1], pcm(22050, 1, WHOLE, 16), 22050, 22050, CMTimeMake(7, 3));
    speakers(urls[2], 0);
    float *wants[] = {wanted(48000, 2, 48000, parts, 2), wanted(22050, 1, 22050, one, 1), malloc(30000 * 6 * 4)};
    static const UInt32 from[6] = {2, 0, 1, 4, 5, 3};
    for (int k = 0; k < 30000 * 6; k++) wants[2][k] = tone(48000, from[k % 6], k / 6);
    const NSUInteger sizes[] = {48000 * 2 * 4, 22050 * 4, 30000 * 6 * 4};
    for (int i = 0; i < 3; i++) CHECK([[NSData dataWithBytesNoCopy:wants[i] length:sizes[i]] writeToURL:[urls[i] URLByAppendingPathExtension:@"raw"] atomically:NO]);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 3 && !strcmp(argv[1], "write")) {
            folder = @(argv[2]);
            leave();
            return 0;
        }
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-writer-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        formats();
        sessions();
        gaps();
        for (int how = 0; how < 3; how++) {
            NSURL *url = place();
            speakers(url, how);
            sounds_like(url, 48000, 6, 30000, &(struct stretch){0, 0, 30000}, 1, 20);
        }
        asked();
        cancelled();
        failed();
        refused();
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("asset writer aac ok");
    return 0;
}
