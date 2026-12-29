/* AAC that AVAssetWriter puts into .m4a and .mp4 files as it is: the same
 * packets, heard at their times in the session, also where these leave gaps or
 * drift. What cannot be told in such a file is refused. With `write FOLDER` it only copies the file of
 * asset_writer_aac that is there, each copy beside its samples, for
 * tests/loader/sound_files.py to decode. */
#import <AVFoundation/AVFoundation.h>
#include <AudioToolbox/AudioToolbox.h>
#include "aac_files.h"

extern CFTypeRef CFAutorelease(CFTypeRef);
extern OSStatus CMSampleBufferCreateCopyWithNewTiming(CFAllocatorRef, CMSampleBufferRef, CFIndex, const CMSampleTimingInfo *, CMSampleBufferRef *);
extern OSStatus CMVideoFormatDescriptionCreate(CFAllocatorRef, FourCharCode, int32_t width, int32_t height, CFDictionaryRef, CMFormatDescriptionRef *);

enum { AAC = kAudioFormatMPEG4AAC, FORMAT = kAudioFileUnsupportedDataFormatError, POSITION = kAudioFilePositionError, PARAMETER = -50 };
static NSString *folder;
static NSArray<NSData *> *packets;
static NSData *cookie;
static int64_t all; /* frames of the packets */
static const AudioStreamBasicDescription stereo = {RATE, AAC, 0, 0, 1024, 0, 2, 0, 0};

static NSURL *place(NSString *extension) {
    static int count;
    return [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.%@", count++, extension]]];
}
static BOOL there(NSURL *url) { return [NSFileManager.defaultManager fileExistsAtPath:url.path]; }
static CMTime at(int64_t frame) { return CMTimeMake(frame, RATE); }
static CMFormatDescriptionRef described(AudioStreamBasicDescription f, NSData *how) {
    CMFormatDescriptionRef made;
    CHECK(!CMAudioFormatDescriptionCreate(NULL, &f, 0, NULL, how.length, how.bytes, NULL, &made));
    return (CMFormatDescriptionRef)CFAutorelease(made);
}
static void trim(CMSampleBufferRef samples, CFStringRef key, int64_t frames) {
    CFDictionaryRef length = CMTimeCopyAsDictionary(at(frames), NULL);
    if (frames) CMSetAttachment(samples, key, length, 1);
    CFRelease(length);
}
static CMSampleBufferRef buffer(CMFormatDescriptionRef format, NSArray<NSData *> *of, const CMSampleTimingInfo *times, CFIndex timings) {
    NSMutableData *bytes = [NSMutableData data];
    size_t sizes[64];
    CMBlockBufferRef block;
    CMSampleBufferRef made;
    CHECK(of.count <= 64);
    for (NSUInteger i = 0; i < of.count; i++) {
        sizes[i] = of[i].length;
        [bytes appendData:of[i]];
    }
    CHECK(!CMBlockBufferCreateWithMemoryBlock(NULL, NULL, bytes.length, NULL, NULL, 0, bytes.length, kCMBlockBufferAssureMemoryNowFlag, &block) && !CMBlockBufferReplaceDataBytes(bytes.bytes, block, 0, bytes.length));
    CHECK(!CMSampleBufferCreateReady(NULL, block, format, (CFIndex)of.count, timings, times, (CFIndex)of.count, sizes, &made));
    CFRelease(block);
    return (CMSampleBufferRef)CFAutorelease(made);
}
/* Some of the packets, whose first is the priming's. */
static CMSampleBufferRef some(NSUInteger first, NSUInteger count, CMTime when) {
    const CMSampleTimingInfo time = {at(1024), when, kCMTimeInvalid};
    return buffer(described(stereo, cookie), [packets subarrayWithRange:NSMakeRange(first, count)], &time, 1);
}

static AVAssetWriterInput *input_of(CMFormatDescriptionRef hint) { return [[AVAssetWriterInput alloc] initWithMediaType:AVMediaTypeAudio outputSettings:nil sourceFormatHint:hint]; }
static AVAssetWriter *started(NSURL *url, CMFormatDescriptionRef hint, CMTime start, AVAssetWriterInput **input) {
    AVAssetWriter *made = [AVAssetWriter assetWriterWithURL:url fileType:[url.pathExtension isEqualToString:@"mp4"] ? AVFileTypeMPEG4 : AVFileTypeAppleM4A error:NULL];
    *input = input_of(hint);
    CHECK([made canAddInput:*input]);
    [made addInput:*input];
    CHECK([made startWriting] && made.status == AVAssetWriterStatusWriting && !made.error);
    [made startSessionAtSourceTime:start];
    return made;
}
static AVAssetWriterStatus finish(AVAssetWriter *writer) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
    CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)));
    dispatch_release(done);
    CHECK((writer.status == AVAssetWriterStatusFailed) == (writer.error != nil));
    return writer.status;
}
static OSStatus why(AVAssetWriter *writer) {
    CHECK(writer.status == AVAssetWriterStatusFailed && writer.error.code == AVErrorUnknown);
    return (OSStatus)[writer.error.userInfo[NSUnderlyingErrorKey] code];
}

/* ---- what is in a file ---- */

static void packets_are(NSURL *url, NSArray<NSData *> *want, int64_t lead, int64_t frames) {
    AudioFileID file;
    AudioFilePacketTableInfo table;
    int64_t count = -1;
    UInt32 type = 0;
    CHECK(!AudioFileOpenURL((__bridge CFURLRef)url, kAudioFileReadPermission, 0, &file));
    CHECK(!AudioFileGetProperty(file, kAudioFilePropertyAudioDataPacketCount, &(UInt32){8}, &count) && !AudioFileGetProperty(file, kAudioFilePropertyFileFormat, &(UInt32){4}, &type));
    CHECK(!AudioFileGetProperty(file, kAudioFilePropertyPacketTableInfo, &(UInt32){sizeof table}, &table));
    if (count != (int64_t)want.count || table.mPrimingFrames != lead || table.mNumberValidFrames != frames)
        printf("%lld packets, %d frames and then %lld\n", count, table.mPrimingFrames, table.mNumberValidFrames);
    CHECK(count == (int64_t)want.count && table.mPrimingFrames == lead && table.mNumberValidFrames == frames);
    CHECK(type == ([url.pathExtension isEqualToString:@"mp4"] ? kAudioFileMPEG4Type : kAudioFileM4AType));
    for (int64_t i = 0; i < count; i++) {
        uint8_t one[1536];
        UInt32 n = 1, size = sizeof one;
        AudioStreamPacketDescription is;
        CHECK(!AudioFileReadPacketData(file, false, &size, &is, i, &n, one) && n == 1 && [[NSData dataWithBytes:one length:size] isEqual:want[(NSUInteger)i]]);
    }
    CHECK(!AudioFileClose(file));
}
/* The wave from a frame of it on, after some silence, and nothing else. */
static void sounds_like(NSURL *url, int64_t delay, int64_t first, int64_t frames) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetTrack *track = asset.tracks.firstObject;
    CHECK(asset.playable && !CMTimeCompare(asset.duration, at(delay + frames)) && !CMTimeCompare(track.timeRange.start, at(delay)) && !CMTimeCompare(track.timeRange.duration, at(frames)));
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
    AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:@{AVFormatIDKey : @(kAudioFormatLinearPCM), AVLinearPCMIsFloatKey : @YES, AVLinearPCMBitDepthKey : @32}];
    [reader addOutput:output];
    CHECK([reader startReading]);
    float *got = malloc((size_t)frames * 8);
    int64_t had = 0;
    for (CMSampleBufferRef samples; (samples = [output copyNextSampleBuffer]); CFRelease(samples)) {
        const int64_t n = CMSampleBufferGetNumSamples(samples);
        CHECK(!CMTimeCompare(CMSampleBufferGetPresentationTimeStamp(samples), at(delay + had)) && had + n <= frames);
        CHECK(!CMBlockBufferCopyDataBytes(CMSampleBufferGetDataBuffer(samples), 0, (size_t)n * 8, got + 2 * had));
        had += n;
    }
    const int64_t before = first < 0 ? -first : 0, wave = MIN(frames, FRAMES - first) - before;
    CHECK(had == frames && match(got + 2 * before, wave, first + before) > 25);
    free(got);
}

/* ---- copies ---- */

/* All packets, in pieces, with the times that a reader gives them. */
static void append_all(AVAssetWriterInput *input, NSUInteger piece, int64_t shift, BOOL trimmed) {
    for (NSUInteger i = 0, n; i < packets.count; i += n) {
        n = MIN(piece, packets.count - i);
        CMSampleBufferRef samples = some(i, n, at(shift + (int64_t)i * 1024 - PRIMING));
        if (trimmed && !i) trim(samples, kCMSampleBufferAttachmentKey_TrimDurationAtStart, PRIMING);
        if (trimmed && i + n == packets.count) trim(samples, kCMSampleBufferAttachmentKey_TrimDurationAtEnd, all - PRIMING - FRAMES);
        CHECK(input.readyForMoreMediaData && [input appendSampleBuffer:samples]);
    }
}
static void copies(void) {
    static const uint8_t bare[2] = {0x11, 0x90}; /* the configuration alone */
    AudioStreamBasicDescription said = stereo;
    said.mFormatFlags = 2; /* Low Complexity */
    for (int i = 0; i < 6; i++) {
        NSURL *url = place(i & 1 ? @"mp4" : @"m4a");
        AVAssetWriterInput *input;
        AVAssetWriter *to = started(url, described(i ? stereo : said, i < 2 ? cookie : i < 4 ? [NSData dataWithBytes:bare length:2] : nil), at(i * 100000), &input);
        append_all(input, (NSUInteger[]){1, 7, 64, 2, 13, 5}[i], i * 100000, YES);
        CHECK(finish(to) == AVAssetWriterStatusCompleted);
        packets_are(url, packets, PRIMING, FRAMES);
        sounds_like(url, 0, 0, FRAMES);
    }
}
/* From a file to a file, as programs do it. */
static NSURL *copied(NSURL *from, CMTimeRange range, NSString *extension) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:from options:nil];
    AVAssetTrack *track = asset.tracks.firstObject;
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
    AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:nil];
    NSURL *url = place(extension);
    AVAssetWriterInput *input;
    AVAssetWriter *to = started(url, (__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject, range.start, &input);
    reader.timeRange = range;
    [reader addOutput:output];
    CHECK([reader startReading]);
    for (CMSampleBufferRef samples; (samples = [output copyNextSampleBuffer]); CFRelease(samples)) CHECK([input appendSampleBuffer:samples]);
    CHECK(reader.status == AVAssetReaderStatusCompleted && finish(to) == AVAssetWriterStatusCompleted);
    return url;
}
static void from_files(void) {
    const CMTimeRange whole = {kCMTimeZero, kCMTimePositiveInfinity};
    NSURL *m4a = place(@"m4a"), *late = place(@"m4a"), *adts = place(@"aac");
    CHECK([movie(packets, cookie, (struct kind){"soun", "mp4a", 1, PRIMING}) writeToURL:m4a atomically:NO] && [stream(packets) writeToURL:adts atomically:NO]);
    CHECK([movie(packets, cookie, (struct kind){"soun", "mp4a", 1, PRIMING, NULL, 250}) writeToURL:late atomically:NO]);
    NSURL *url = m4a;
    for (int i = 0; i < 3; i++) { /* a copy of a copy is the same */
        url = copied(url, whole, i & 1 ? @"m4a" : @"mp4");
        packets_are(url, packets, PRIMING, FRAMES);
    }
    sounds_like(url, 0, 0, FRAMES);
    url = copied(late, whole, @"m4a");
    packets_are(url, packets, PRIMING, FRAMES);
    sounds_like(url, 12000, 0, FRAMES);
    url = copied(adts, whole, @"m4a"); /* which does not say what is priming */
    packets_are(url, packets, 0, all);
    sounds_like(url, 0, -PRIMING, all);
    /* a part starts a packet early, for the decoder */
    url = copied(m4a, (CMTimeRange){at(10000), at(5001)}, @"mp4");
    packets_are(url, [packets subarrayWithRange:NSMakeRange(9, 7)], 10000 + PRIMING - 9 * 1024, 5001);
    sounds_like(url, 0, 10000, 5001);
}

/* ---- times ---- */

static void sessions(void) {
    const struct { int64_t start, end; BOOL trimmed; int64_t delay, first, frames; } those[] = {
        {5000, 0, YES, 0, 5000, FRAMES - 5000}, {5000, 20001, YES, 0, 5000, 15001}, {0, 1, YES, 0, 0, 1}, {0, 1000000, YES, 0, 0, FRAMES},
        {-7777, 0, YES, 7777, 0, FRAMES}, {-7777, 10000, YES, 7777, 0, 10000}, {-PRIMING, 0, YES, PRIMING, 0, FRAMES}, {-PRIMING, 0, NO, 0, -PRIMING, 0}, {-PRIMING - 1, 0, NO, 1, -PRIMING, 0},
    };
    for (size_t i = 0; i < sizeof those / sizeof *those; i++)
        for (int early = 0; early < 2; early++) { /* the end is said before the samples too */
            NSURL *url = place(i & 1 ? @"mp4" : @"m4a");
            AVAssetWriterInput *input;
            AVAssetWriter *to = started(url, described(stereo, cookie), at(those[i].start), &input);
            const int64_t frames = those[i].frames ?: all;
            if (early && those[i].end) [to endSessionAtSourceTime:at(those[i].end)];
            append_all(input, 4, 0, those[i].trimmed);
            if (!early && those[i].end) [to endSessionAtSourceTime:at(those[i].end)];
            CHECK(finish(to) == AVAssetWriterStatusCompleted);
            if (!early || !those[i].end) packets_are(url, packets, those[i].first + PRIMING, frames);
            if (frames > 1) sounds_like(url, those[i].delay, those[i].first, frames);
        }
    /* Nothing is heard: it is before the start, after the end, or not there. */
    for (int i = 0; i < 3; i++) {
        NSURL *url = place(@"m4a");
        AVAssetWriterInput *input;
        AVAssetWriter *to = started(url, described(stereo, cookie), at(i ? -9000 : 90000), &input);
        if (i < 2) append_all(input, 4, 0, YES);
        if (i) [to endSessionAtSourceTime:at(-8000)];
        CHECK(finish(to) == AVAssetWriterStatusFailed && why(to) == kAudioFileUnspecifiedError && !there(url));
    }
}
/* Times that are rounded, or a little off in a recording, or not there. */
static void rounded(void) {
    for (int i = 0; i < 4; i++) {
        NSURL *url = place(@"m4a");
        AVAssetWriterInput *input;
        const double from = 1234.5678;
        AVAssetWriter *to = started(url, described(stereo, cookie), i == 3 ? at(0) : CMTimeMakeWithSeconds(from, i ? 1000 : 600), &input);
        input.expectsMediaDataInRealTime = i == 2;
        for (NSUInteger p = 0; p < packets.count; p++) {
            const double off = i == 2 && p ? 0.09 * sin((double)p) : 0;
            CHECK([input appendSampleBuffer:some(p, 1, i == 3 ? kCMTimeInvalid : CMTimeMakeWithSeconds(from + (double)p * 1024 / RATE + off, i == 2 ? 1000000000 : i ? 1000 : 600))]);
        }
        CHECK(finish(to) == AVAssetWriterStatusCompleted);
        const int64_t late = i == 2 ? 10 : 0; /* the start is rounded up */
        packets_are(url, packets, late, all - late);
    }
}
/* What comes before the packets that do not fit in stays. */
static void stops(CMSampleBufferRef next, OSStatus status) {
    NSURL *url = place(@"m4a");
    AVAssetWriterInput *input;
    AVAssetWriter *to = started(url, described(stereo, cookie), kCMTimeZero, &input);
    CMSampleBufferRef first = some(0, 10, at(-PRIMING));
    trim(first, kCMSampleBufferAttachmentKey_TrimDurationAtStart, PRIMING);
    CHECK([input appendSampleBuffer:first] && ![input appendSampleBuffer:next]);
    if (why(to) != status) printf("%d, not %d\n", (int)why(to), (int)status);
    CHECK(why(to) == status && !input.readyForMoreMediaData && ![input appendSampleBuffer:first] && finish(to) == AVAssetWriterStatusFailed);
    packets_are(url, [packets subarrayWithRange:NSMakeRange(0, 10)], PRIMING, 9 * 1024);
    sounds_like(url, 0, 0, 9 * 1024);
}
static void misplaced(void) {
    const int64_t next = 9 * 1024;
    CMSampleTimingInfo times[3];
    stops(some(10, 3, at(next - 1024)), POSITION); /* they overlap */
    stops(some(10, 3, at(next - 100)), POSITION);
    stops(some(10, 3, CMTimeMake(next * 1000000 / RATE - 3000, 1000000)), POSITION);
    stops(some(10, 3, CMTimeMake(1700000000, 1)), POSITION);
    stops(some(10, 3, (CMTime){INT64_MAX, 1, 1, 0}), POSITION);
    for (int i = 0; i < 3; i++) times[i] = (CMSampleTimingInfo){at(1024), at(next + i * 1024 - (i == 2) * 500), kCMTimeInvalid};
    stops(buffer(described(stereo, cookie), [packets subarrayWithRange:NSMakeRange(10, 3)], times, 3), POSITION);
    CMSampleBufferRef cut = some(10, 3, at(next)); /* frames in the middle that are not to be heard */
    trim(cut, kCMSampleBufferAttachmentKey_TrimDurationAtStart, 100);
    stops(cut, kAudioFileOperationNotSupportedError);

    AVAssetWriterInput *input;
    NSURL *url = place(@"m4a");
    AVAssetWriter *to = started(url, described(stereo, cookie), kCMTimeZero, &input); /* another clock than the session's */
    CHECK(![input appendSampleBuffer:some(0, 3, CMTimeMake(1700000000, 1))] && why(to) == POSITION && !there(url));

    /* Trimmed at the end, and then there is more. */
    to = started(url = place(@"m4a"), described(stereo, cookie), at(-PRIMING), &input);
    cut = some(0, 10, at(-PRIMING));
    trim(cut, kCMSampleBufferAttachmentKey_TrimDurationAtEnd, 200);
    CHECK([input appendSampleBuffer:cut] && ![input appendSampleBuffer:some(10, 3, at(next))] && why(to) == kAudioFileOperationNotSupportedError);
    packets_are(url, [packets subarrayWithRange:NSMakeRange(0, 10)], 0, 10 * 1024 - 200);
}

/* ---- packets that are not one right after another ---- */

/* How far the packets are from the times that they should have, at most, from
 * one of them on. They are those that were given, again and again. */
static double far(NSURL *url, NSUInteger count, NSUInteger from, double (^when)(NSUInteger)) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    CHECK(asset.tracks.count == 1);
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
    AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:asset.tracks.firstObject outputSettings:nil];
    NSUInteger i = 0;
    double most = 0;
    [reader addOutput:output];
    CHECK([reader startReading]);
    for (CMSampleBufferRef samples; (samples = [output copyNextSampleBuffer]); CFRelease(samples)) {
        AudioStreamPacketDescription each[64];
        size_t size = 0;
        char *bytes;
        const CMTime start = CMSampleBufferGetPresentationTimeStamp(samples);
        CHECK(!CMSampleBufferGetAudioStreamPacketDescriptions(samples, sizeof each, each, &size) && !CMBlockBufferGetDataPointer(CMSampleBufferGetDataBuffer(samples), 0, NULL, NULL, &bytes));
        CHECK(start.timescale == RATE);
        for (NSUInteger k = 0; k < size / sizeof *each; k++, i++) {
            NSData *want = packets[i % packets.count];
            CHECK(i < count && each[k].mDataByteSize == want.length && !memcmp(bytes + each[k].mStartOffset, want.bytes, want.length));
            if (i >= from) most = fmax(most, fabs((double)(start.value + (int64_t)k * 1024) - when(i)));
        }
    }
    CHECK(reader.status == AVAssetReaderStatusCompleted && i == count);
    return most;
}
/* Sound in pieces, each at its time but for a millisecond, and the decoder goes on from one to the next. */
static void pieces(NSURL *url, int64_t first, int64_t frames, int64_t (^when)(int64_t)) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
    AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:asset.tracks.firstObject outputSettings:@{AVFormatIDKey : @(kAudioFormatLinearPCM), AVLinearPCMIsFloatKey : @YES, AVLinearPCMBitDepthKey : @32}];
    float *got = malloc((size_t)frames * 8);
    int64_t had = 0;
    CHECK(!CMTimeCompare(asset.duration, at(when(first + frames - 1) + 1)));
    [reader addOutput:output];
    CHECK([reader startReading]);
    for (CMSampleBufferRef samples; (samples = [output copyNextSampleBuffer]); CFRelease(samples)) {
        const int64_t n = CMSampleBufferGetNumSamples(samples), start = CMSampleBufferGetPresentationTimeStamp(samples).value;
        CHECK(had + n <= frames && llabs(start - when(first + had)) <= RATE / 1000 && llabs(start + n - 1 - when(first + had + n - 1)) <= RATE / 1000);
        CHECK(!CMBlockBufferCopyDataBytes(CMSampleBufferGetDataBuffer(samples), 0, (size_t)n * 8, got + 2 * had));
        had += n;
    }
    CHECK(reader.status == AVAssetReaderStatusCompleted && had == frames && match(got, frames, first) > 25);
    free(got);
}
static void gaps(void) {
    /* frames that were left out before some of the packets, counted together */
    int64_t (^added)(int64_t) = ^(int64_t packet) { return (int64_t)(packet < 5 ? 0 : packet < 6 ? 3 : packet < 12 ? 48003 : packet < 20 ? 48004 : 148004); };
    int64_t (^start)(int64_t) = ^(int64_t packet) { return packet * 1024 - PRIMING + added(packet); };
    int64_t (^when)(int64_t) = ^(int64_t frame) { return frame + added((frame + PRIMING) / 1024); };
    const int32_t scales[] = {RATE, 2 * RATE, 1000000000, 1000000, 600};
    const double within[] = {0, 0, 2, 2, 81};
    for (int s = 0; s < 5; s++)
        for (NSUInteger together = 1; together <= 25; together += 8) { /* a time for each packet of some */
            NSURL *url = place(s & 1 ? @"mp4" : @"m4a");
            AVAssetWriterInput *input;
            AVAssetWriter *to = started(url, described(stereo, cookie), kCMTimeZero, &input);
            for (NSUInteger i = 0, n; i < packets.count; i += n) {
                CMSampleTimingInfo times[25];
                n = MIN(together, packets.count - i);
                for (NSUInteger k = 0; k < n; k++) times[k] = (CMSampleTimingInfo){at(1024), CMTimeMake(llround((double)start((int64_t)(i + k)) * scales[s] / RATE), scales[s]), kCMTimeInvalid};
                CMSampleBufferRef samples = buffer(described(stereo, cookie), [packets subarrayWithRange:NSMakeRange(i, n)], times, (CFIndex)n);
                if (!i) trim(samples, kCMSampleBufferAttachmentKey_TrimDurationAtStart, PRIMING);
                if (i + n == packets.count) trim(samples, kCMSampleBufferAttachmentKey_TrimDurationAtEnd, all - PRIMING - FRAMES);
                CHECK([input appendSampleBuffer:samples]);
            }
            CHECK(finish(to) == AVAssetWriterStatusCompleted);
            if (s < 4) packets_are(url, packets, PRIMING, FRAMES); /* the other rounds the priming's time too */
            const double off = far(url, packets.count, 0, ^(NSUInteger i) { return (double)start((int64_t)i); });
            if (off > within[s]) printf("%g frames off by a clock of %d\n", off, scales[s]);
            CHECK(off <= within[s]);
            if (within[s]) continue;
            pieces(url, 0, FRAMES, when);
            for (int i = 0; i < 2; i++) url = copied(url, (CMTimeRange){kCMTimeZero, kCMTimePositiveInfinity}, i ? @"m4a" : @"mp4");
            CHECK(!far(url, packets.count, 0, ^(NSUInteger i) { return (double)start((int64_t)i); }));
            pieces(url, 0, FRAMES, when);
        }

    /* A session that starts or ends in a gap, or a frame around it */
    const int64_t gap = start(6), before = start(5) + 1024;
    const struct { int64_t start, end, first, frames; } those[] = {
        {0, gap - 1000, 0, 5 * 1024}, {0, before, 0, 5 * 1024}, {0, before - 1, 0, 5 * 1024 - 1}, {0, gap, 0, 5 * 1024}, {0, gap + 1, 0, 5 * 1024 + 1},
        {before, 0, 5 * 1024, FRAMES - 5 * 1024}, {gap - 1000, 0, 5 * 1024, FRAMES - 5 * 1024}, {gap, 0, 5 * 1024, FRAMES - 5 * 1024}, {gap + 7, 0, 5 * 1024 + 7, FRAMES - 5 * 1024 - 7},
        {before - 5, gap + 5, 5 * 1024 - 5, 10},
    };
    for (size_t i = 0; i < sizeof those / sizeof *those; i++) {
        const int64_t begin = those[i].start;
        NSURL *url = place(@"m4a");
        AVAssetWriterInput *input;
        AVAssetWriter *to = started(url, described(stereo, cookie), at(begin), &input);
        for (NSUInteger k = 0; k < packets.count; k++) {
            CMSampleBufferRef samples = some(k, 1, at(start((int64_t)k)));
            if (!k) trim(samples, kCMSampleBufferAttachmentKey_TrimDurationAtStart, PRIMING);
            if (k + 1 == packets.count) trim(samples, kCMSampleBufferAttachmentKey_TrimDurationAtEnd, all - PRIMING - FRAMES);
            CHECK([input appendSampleBuffer:samples]);
        }
        if (those[i].end) [to endSessionAtSourceTime:at(those[i].end)];
        CHECK(finish(to) == AVAssetWriterStatusCompleted);
        packets_are(url, packets, PRIMING + those[i].first, those[i].frames);
        pieces(url, those[i].first, those[i].frames, ^(int64_t frame) { return when(frame) - begin; });
    }

    /* Samples whose only time says that each lasts longer than it does */
    NSURL *url = place(@"m4a");
    AVAssetWriterInput *input;
    AVAssetWriter *to = started(url, described(stereo, cookie), kCMTimeZero, &input);
    const CMSampleTimingInfo time = {at(1500), kCMTimeZero, kCMTimeInvalid};
    CHECK([input appendSampleBuffer:buffer(described(stereo, cookie), packets, &time, 1)] && finish(to) == AVAssetWriterStatusCompleted);
    CHECK(!far(url, packets.count, 0, ^(NSUInteger i) { return (double)i * 1500; }));

    /* A gap is as long as other readers can tell, but no longer */
    for (int i = 0; i < 2; i++) {
        to = started(url = place(@"m4a"), described(stereo, cookie), kCMTimeZero, &input);
        CHECK([input appendSampleBuffer:some(0, 1, kCMTimeZero)]);
        CHECK([input appendSampleBuffer:some(1, 1, at((int64_t)INT32_MAX + i))] == !i);
        if (i) CHECK(why(to) == POSITION);
        else CHECK(finish(to) == AVAssetWriterStatusCompleted);
        CHECK(!far(url, i ? 1 : 2, 0, ^(NSUInteger k) { return k ? (double)INT32_MAX : 0; }));
    }
}

/* Many packets whose times are by another clock than the one that made them,
 * and off by up to `noise` seconds; how far off they are in the file. */
static double drifts(double by, int32_t scale, BOOL live, double noise, NSUInteger count, NSUInteger together, NSUInteger from) {
    NSURL *url = place(@"m4a");
    AVAssetWriterInput *input;
    AVAssetWriter *to = started(url, described(stereo, cookie), kCMTimeZero, &input);
    const double start = 1000;
    uint32_t random = 1;
    input.expectsMediaDataInRealTime = live;
    for (NSUInteger i = 0, n; i < count; i += n) @autoreleasepool {
        n = MIN(MIN(together, count - i), packets.count - i % packets.count);
        const double off = noise * ((random = random * 1664525 + 1013904223) / 2147483648.0 - 1);
        const double seconds = (start + (double)i * 1024) * (1 + by) / RATE + off;
        if (![input appendSampleBuffer:some(i % packets.count, n, CMTimeMake(llround(seconds * scale), scale))]) {
            printf("stopped at %lu of %lu with %d\n", (unsigned long)i, (unsigned long)count, (int)why(to));
            exit(1);
        }
    }
    CHECK(finish(to) == AVAssetWriterStatusCompleted);
    const double most = far(url, count, from, ^(NSUInteger i) { return (start + (double)i * 1024) * (1 + by); });
    [NSFileManager.defaultManager removeItemAtURL:url error:NULL];
    return most;
}
static void clocks(NSUInteger count) {
    const struct { double by; int32_t scale; BOOL live; double noise; NSUInteger together, from; double within; } those[] = {
        {50e-6, RATE, NO, 0, 1, 0, 1}, {-50e-6, RATE, NO, 0, 5, 0, 1}, {200e-6, 1000000000, NO, 0, 3, 0, 4}, {-200e-6, 1000000000, NO, 0, 1, 0, 4},
        {50e-6, 600, NO, 0, 2, 0, 130}, {-1e-3, 600, NO, 0, 1, 0, 130}, {5e-3, 44100, NO, 0, 1, 0, 10}, {-1.5e-3, 44100, NO, 0, 1, 0, 10},
        {50e-6, 1000000000, YES, 0, 1, 0, 300}, {-50e-6, 1000000000, YES, 0.02, 1, 3000, 400}, {200e-6, 1000000000, YES, 0.045, 4, 9000, 600}, {-500e-6, 1000, YES, 0.01, 1, 3000, 500},
    };
    for (size_t i = 0; i < sizeof those / sizeof *those; i++) {
        const double off = drifts(those[i].by, those[i].scale, those[i].live, those[i].noise, count, those[i].together, those[i].from);
        if (count > 20000 || off > those[i].within) printf("%g ppm by a clock of %d%s, noise of %g: %g frames off in %.1f hours\n", those[i].by * 1e6, those[i].scale, those[i].live ? " in real time" : "", those[i].noise, off, (double)count * 1024 / RATE / 3600);
        CHECK(off <= those[i].within);
    }
}

/* ---- what is not AAC-LC, or not whole ---- */

static CMSampleBufferRef raw(AudioStreamBasicDescription f, NSData *how, size_t length, CFIndex samples, CFIndex sizes, const size_t *size) {
    const CMSampleTimingInfo time = {at(1024), at(9 * 1024), kCMTimeInvalid};
    NSMutableData *bytes = [NSMutableData dataWithLength:length + 1];
    CMBlockBufferRef block = NULL;
    CMSampleBufferRef made;
    memset(bytes.mutableBytes, 0x21, length);
    if (length) CHECK(!CMBlockBufferCreateWithMemoryBlock(NULL, NULL, length, NULL, NULL, 0, length, kCMBlockBufferAssureMemoryNowFlag, &block) && !CMBlockBufferReplaceDataBytes(bytes.bytes, block, 0, length));
    CHECK(!CMSampleBufferCreateReady(NULL, block, described(f, how), samples, 1, &time, sizes, size, &made));
    if (block) CFRelease(block);
    return (CMSampleBufferRef)CFAutorelease(made);
}
static void malformed(void) {
    const size_t sizes[3] = {100, 100, 100}, hole[3] = {100, 0, 100}, vast[3] = {100, 100, 1u << 30};
    static const uint8_t efficient[] = {0x13, 0x10, 0x56, 0xe5, 0xa0}, other[] = {0x12, 0x10};
    AudioStreamBasicDescription f = stereo;
    stops(raw(f, cookie, 299, 3, 3, sizes), PARAMETER);
    stops(raw(f, cookie, 300, 3, 3, hole), PARAMETER);
    stops(raw(f, cookie, 300, 3, 3, vast), PARAMETER);
    stops(raw(f, cookie, 300, 3, 0, NULL), PARAMETER);
    stops(raw(f, cookie, 0, 3, 3, sizes), PARAMETER);
    stops(raw(f, [NSData dataWithBytes:efficient length:5], 300, 3, 3, sizes), FORMAT);
    stops(raw(f, [NSData dataWithBytes:other length:2], 300, 3, 3, sizes), FORMAT); /* at 44100 */
    stops(raw(f, [cookie subdataWithRange:NSMakeRange(0, 20)], 300, 3, 3, sizes), FORMAT);
    f.mSampleRate = 44100;
    stops(raw(f, nil, 300, 3, 3, sizes), FORMAT);
    f = stereo;
    f.mChannelsPerFrame = 1;
    stops(raw(f, nil, 300, 3, 3, sizes), FORMAT);
    f = stereo;
    f.mFramesPerPacket = 960;
    stops(raw(f, nil, 300, 3, 3, sizes), FORMAT);
    stops(raw((AudioStreamBasicDescription){RATE, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0}, nil, 800, 100, 1, &(size_t){8}), FORMAT);
    NSMutableData *framed = [NSMutableData dataWithBytes:(uint8_t[]){0xff, 0xf1, 0x4c, 0x80, 0x0d, 0xff, 0xfc} length:7]; /* as a stream has it */
    [framed appendData:packets[10]];
    const CMSampleTimingInfo time = {at(1024), at(9 * 1024), kCMTimeInvalid};
    stops(buffer(described(stereo, cookie), @[ framed ], &time, 1), FORMAT);

    /* Nothing is no error, one packet needs no size, and an encoder may have more to say of the same stream. */
    AVAssetWriterInput *input;
    NSURL *url = place(@"m4a");
    AVAssetWriter *to = started(url, described(stereo, cookie), at(9 * 1024), &input);
    static const uint8_t bare[2] = {0x11, 0x90};
    CHECK([input appendSampleBuffer:raw(stereo, nil, 0, 0, 0, NULL)]);
    CHECK([input appendSampleBuffer:raw(stereo, [NSData dataWithBytes:bare length:2], 50, 1, 0, NULL)] && finish(to) == AVAssetWriterStatusCompleted);
    AudioFileID file;
    uint8_t got[64];
    UInt32 size = sizeof got;
    CHECK(!AudioFileOpenURL((__bridge CFURLRef)url, kAudioFileReadPermission, 0, &file) && !AudioFileGetProperty(file, kAudioFilePropertyMagicCookieData, &size, got));
    CHECK([[NSData dataWithBytes:got length:size] isEqual:cookie] && !AudioFileClose(file));
}
static BOOL raises(void (^block)(void)) {
    @try { block(); } @catch (NSException *e) { return [e.name isEqualToString:NSInvalidArgumentException]; }
    return NO;
}
static void refused(void) {
    static const uint8_t efficient[] = {0x2b, 0x11, 0x88, 0}, main_profile[] = {0x09, 0x90};
    CMFormatDescriptionRef pcm = described((AudioStreamBasicDescription){RATE, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0}, nil), good = described(stereo, cookie), picture;
    CHECK(!CMVideoFormatDescriptionCreate(NULL, 'avc1', 64, 64, NULL, &picture));
    CHECK(raises(^{ (void)[[AVAssetWriterInput alloc] initWithMediaType:AVMediaTypeAudio outputSettings:nil sourceFormatHint:picture]; }));
    for (int mp4 = 0; mp4 < 2; mp4++) {
        NSURL *url = place(mp4 ? @"mp4" : @"m4a");
        AVAssetWriter *(^made)(void) = ^{ return [AVAssetWriter assetWriterWithURL:url fileType:mp4 ? AVFileTypeMPEG4 : AVFileTypeAppleM4A error:NULL]; };
        /* what the samples are has to be known before, and PCM does not go in */
        CHECK([made() canApplyOutputSettings:nil forMediaType:AVMediaTypeAudio] && ![made() canAddInput:input_of(NULL)] && ![made() canAddInput:input_of(pcm)]);
        CHECK(raises(^{ [made() addInput:input_of(NULL)]; }) && raises(^{ [made() addInput:input_of(pcm)]; }));
        AudioStreamBasicDescription f[8];
        NSData *how[8] = {nil};
        for (int i = 0; i < 8; i++) f[i] = stereo;
        how[0] = [NSData dataWithBytes:efficient length:4];
        how[1] = [NSData dataWithBytes:main_profile length:2];
        f[2].mFormatID = 'alac';
        f[3].mFormatID = 'aach';
        f[4].mFormatID = '.mp3';
        f[5].mFormatFlags = 5; /* Spectral Band Replication */
        f[6].mSampleRate = 47000;
        f[7].mChannelsPerFrame = 7;
        for (int i = 0; i < 8; i++) {
            AVAssetWriter *to = made();
            [to addInput:input_of(described(f[i], how[i]))];
            CHECK(![to startWriting] && why(to) == FORMAT && !there(url));
        }
        /* a file that is there stays */
        NSData *text = [@"Something else that is dear to someone." dataUsingEncoding:NSUTF8StringEncoding];
        AVAssetWriter *to = made();
        [to addInput:input_of(good)];
        CHECK([text writeToURL:url atomically:NO] && ![to startWriting] && to.error.code == AVErrorFileAlreadyExists && [[NSData dataWithContentsOfURL:url] isEqual:text]);
        /* one that is cancelled does not */
        AVAssetWriterInput *input;
        url = place(mp4 ? @"mp4" : @"m4a");
        to = started(url, good, kCMTimeZero, &input);
        append_all(input, 5, 0, YES);
        [to cancelWriting];
        CHECK(to.status == AVAssetWriterStatusCancelled && !there(url));
    }
    /* Pictures, or two sounds */
    for (int i = 0; i < 2; i++) {
        NSURL *url = place(@"mp4");
        AVAssetWriter *to = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeMPEG4 error:NULL];
        [to addInput:input_of(good)];
        [to addInput:i ? input_of(good) : [[AVAssetWriterInput alloc] initWithMediaType:AVMediaTypeVideo outputSettings:nil sourceFormatHint:picture]];
        CHECK(![to startWriting] && to.error.code == AVErrorEncoderNotFound && !there(url));
    }
    CFRelease(picture);
}
/* Sound that is encoded goes into .mp4 files as it does into .m4a files. */
static void encodes(void) {
    NSURL *url = place(@"mp4");
    AVAssetWriter *to = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeMPEG4 error:NULL];
    NSDictionary *how = @{AVFormatIDKey : @(AAC), AVSampleRateKey : @(RATE), AVNumberOfChannelsKey : @2, AVEncoderBitRateKey : @192000}, *plain = @{AVFormatIDKey : @(kAudioFormatLinearPCM), AVSampleRateKey : @(RATE), AVNumberOfChannelsKey : @2};
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:how];
    CHECK(![to canApplyOutputSettings:plain forMediaType:AVMediaTypeAudio]);
    [to addInput:input];
    CHECK([to startWriting]);
    [to startSessionAtSourceTime:kCMTimeZero];
    float all_of[2 * FRAMES];
    for (int i = 0; i < 2 * FRAMES; i++) all_of[i] = wave(i / 2, i & 1);
    CMFormatDescriptionRef pcm = described((AudioStreamBasicDescription){RATE, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0}, nil);
    CMBlockBufferRef block;
    CMSampleBufferRef samples;
    CHECK(!CMBlockBufferCreateWithMemoryBlock(NULL, NULL, sizeof all_of, NULL, NULL, 0, sizeof all_of, kCMBlockBufferAssureMemoryNowFlag, &block) && !CMBlockBufferReplaceDataBytes(all_of, block, 0, sizeof all_of));
    CHECK(!CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, pcm, FRAMES, kCMTimeZero, NULL, &samples));
    CHECK([input appendSampleBuffer:samples] && finish(to) == AVAssetWriterStatusCompleted);
    CFRelease(samples);
    CFRelease(block);
    sounds_like(url, 0, 0, FRAMES);
}

/* A copy whose packets are apart, once by gaps and once by a clock that is slow
 * at first and then fast, with the times that they have to have beside it: that
 * of the first is 0. */
static void leave_apart(AVURLAsset *asset, NSData *samples, BOOL drift) {
    NSURL *url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"aac-apart%d-2-48000-1024-0.m4a", drift]]];
    AVAssetTrack *track = asset.tracks.firstObject;
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
    AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:nil];
    NSMutableData *times = [NSMutableData data];
    AVAssetWriterInput *input;
    AVAssetWriter *to = started(url, (__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject, kCMTimeZero, &input);
    int64_t i = 0;
    [reader addOutput:output];
    CHECK([reader startReading]);
    for (CMSampleBufferRef one; (one = [output copyNextSampleBuffer]); CFRelease(one)) {
        const CFIndex n = CMSampleBufferGetNumSamples(one);
        CMSampleTimingInfo each[64];
        CMSampleBufferRef moved;
        CHECK(n <= 64);
        for (CFIndex k = 0; k < n; k++, i++) {
            const int64_t when = i * 1024 + (drift ? MIN(MAX(i - 1, 0), 30) - 2 * MAX(i - 31, 0) : i < 7 ? 0 : i < 19 ? 24000 : i < 40 ? 24100 : 72100);
            each[k] = (CMSampleTimingInfo){at(1024), at(when - PRIMING), kCMTimeInvalid};
            [times appendBytes:&when length:sizeof when];
        }
        CHECK(!CMSampleBufferCreateCopyWithNewTiming(NULL, one, n, each, &moved) && [input appendSampleBuffer:moved]);
        CFRelease(moved);
    }
    CHECK(finish(to) == AVAssetWriterStatusCompleted);
    CHECK([times writeToURL:[url URLByAppendingPathExtension:@"times"] atomically:NO] && [samples writeToURL:[url URLByAppendingPathExtension:@"raw"] atomically:NO]);
}
/* Copies of a file, for another decoder: one of all of it, one of a part, and
 * one that starts late. Their names say what is before the sound. */
static void leave(void) {
    NSString *from = [folder stringByAppendingPathComponent:@"aac-writer0-2-48000.m4a"];
    NSData *samples = [NSData dataWithContentsOfFile:[from stringByAppendingPathExtension:@"raw"]];
    const struct { NSString *name; int64_t start, end, first, frames; } those[] = {
        {@"aac-copy0-2-48000.mp4", 0, 48000, 0, 48000}, {@"aac-copy1-2-48000-11024-0.m4a", 10000, 40000, 10000, 30000}, {@"aac-copy2-2-48000-1024-7000.mp4", -7000, 48000, 0, 48000},
    };
    for (int i = 0; i < 2; i++) leave_apart([AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:from] options:nil], samples, i);
    for (int i = 0; i < 3; i++) {
        NSURL *url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:those[i].name]];
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:from] options:nil];
        AVAssetTrack *track = asset.tracks.firstObject;
        AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
        AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:nil];
        AVAssetWriterInput *input;
        AVAssetWriter *to = started(url, (__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject, at(those[i].start), &input);
        [reader addOutput:output];
        CHECK([reader startReading]);
        for (CMSampleBufferRef one; (one = [output copyNextSampleBuffer]); CFRelease(one)) CHECK([input appendSampleBuffer:one]);
        [to endSessionAtSourceTime:at(those[i].end)];
        CHECK(finish(to) == AVAssetWriterStatusCompleted);
        CHECK([[samples subdataWithRange:NSMakeRange((NSUInteger)those[i].first * 8, (NSUInteger)those[i].frames * 8)] writeToURL:[url URLByAppendingPathExtension:@"raw"] atomically:NO]);
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 3 && !strcmp(argv[1], "write")) {
            folder = @(argv[2]);
            leave();
            return 0;
        }
        const NSUInteger count = argc == 3 && !strcmp(argv[1], "drift") ? (NSUInteger)atoi(argv[2]) : 12000; /* packets */
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-passthrough-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSData *how;
        packets = encoded(&how);
        cookie = how;
        all = (int64_t)packets.count * 1024;
        copies();
        from_files();
        sessions();
        rounded();
        misplaced();
        gaps();
        clocks(count);
        malformed();
        refused();
        encodes();
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("asset writer passthrough ok");
    return 0;
}
