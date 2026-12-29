/* AAC-LC in MPEG-4 files and ADTS streams: read, trimmed, sought and played
 * as sound in WAVE files is, and what cannot be decoded refused. */
#import <AVFoundation/AVFoundation.h>
#include "aac_files.h"

static BOOL until(BOOL (^done)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!done() && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    return done();
}

static NSString *folder;
static AVURLAsset *asset(NSData *file, NSString *extension) {
    static int count;
    NSString *path = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.%@", count++, extension]];
    CHECK([file writeToFile:path atomically:NO]);
    return [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
}

/* ---- */

static AVAssetReader *reader(AVAsset *asset, NSDictionary *settings, CMTimeRange range, AVAssetReaderTrackOutput **output) {
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
    *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:asset.tracks.firstObject outputSettings:settings];
    reader.timeRange = range;
    [reader addOutput:*output];
    CHECK([reader startReading]);
    return reader;
}
static const CMTimeRange whole = {{0, 1, 1, 0}, {0, 0, 5, 0}}; /* to positive infinity */
static NSDictionary *floats(void) { return @{AVFormatIDKey : @(kAudioFormatLinearPCM), AVLinearPCMIsFloatKey : @YES, AVLinearPCMBitDepthKey : @32}; }

static void decoded(AVAsset *asset, CMTimeRange range, int64_t first, int64_t frames, int64_t shift) {
    AVAssetReaderTrackOutput *output;
    AVAssetReader *from = reader(asset, floats(), range, &output);
    NSMutableData *all = [NSMutableData data];
    CMSampleBufferRef samples;
    while ((samples = [output copyNextSampleBuffer])) {
        CMBlockBufferRef data = CMSampleBufferGetDataBuffer(samples);
        size_t bytes = CMBlockBufferGetDataLength(data), had = all.length;
        CHECK(CMTimeCompare(CMSampleBufferGetPresentationTimeStamp(samples), CMTimeMake(first + (int64_t)had / 8, RATE)) == 0);
        [all increaseLengthBy:bytes];
        CHECK(!CMBlockBufferCopyDataBytes(data, 0, bytes, (uint8_t *)all.mutableBytes + had));
        CFRelease(samples);
    }
    CHECK(from.status == AVAssetReaderStatusCompleted && (int64_t)all.length == frames * 8);
    int64_t early = first < shift ? shift - first : 0; /* before the sound */
    double quality = match((const float *)all.bytes + 2 * early, MIN(frames - early, FRAMES), first + early - shift);
    if (quality < 30) printf("%g dB from %lld\n", quality, first);
    CHECK(quality > 30);
}
/* The packets themselves, and what is said to be left out of them. */
static void stored(AVAsset *asset, NSArray<NSData *> *packets, NSData *cookie, CMTime first) {
    AVAssetReaderTrackOutput *output;
    AVAssetReader *from = reader(asset, nil, whole, &output);
    CMSampleBufferRef samples;
    NSUInteger count = 0;
    CMTime heard = first;
    extern CMTime CMSampleBufferGetOutputDuration(CMSampleBufferRef);
    while ((samples = [output copyNextSampleBuffer])) {
        CMFormatDescriptionRef format = CMSampleBufferGetFormatDescription(samples);
        const AudioStreamBasicDescription *is = CMAudioFormatDescriptionGetStreamBasicDescription(format);
        size_t size = 0, at = 0;
        CHECK(is->mFormatID == kAudioFormatMPEG4AAC && is->mSampleRate == RATE && is->mFramesPerPacket == 1024 && is->mChannelsPerFrame == 2);
        const void *said = CMAudioFormatDescriptionGetMagicCookie(format, &size);
        CHECK(size == cookie.length && !memcmp(said, cookie.bytes, size));
        CHECK(CMTimeCompare(CMSampleBufferGetOutputPresentationTimeStamp(samples), heard) == 0);
        heard = CMTimeAdd(heard, CMSampleBufferGetOutputDuration(samples));
        AudioStreamPacketDescription each[64];
        CFIndex n = CMSampleBufferGetNumSamples(samples);
        CHECK(n <= 64 && !CMSampleBufferGetAudioStreamPacketDescriptions(samples, sizeof each, each, &size) && size == (size_t)n * sizeof *each);
        for (CFIndex i = 0; i < n; at += each[i++].mDataByteSize, count++) {
            uint8_t bytes[1536];
            CHECK(each[i].mDataByteSize == packets[count].length && each[i].mStartOffset == (int64_t)at);
            CHECK(!CMBlockBufferCopyDataBytes(CMSampleBufferGetDataBuffer(samples), at, each[i].mDataByteSize, bytes));
            CHECK(!memcmp(bytes, packets[count].bytes, each[i].mDataByteSize));
        }
        CFRelease(samples);
    }
    CHECK(from.status == AVAssetReaderStatusCompleted && count == packets.count && CMTimeCompare(CMTimeSubtract(heard, first), CMTimeMake(1, 2)) == 0);
}
static void refused(NSData *file, NSString *extension) {
    AVURLAsset *made = asset(file, extension);
    NSError *error = nil;
    CHECK(!made.playable && !made.readable && !made.tracks.count);
    CHECK(![AVAssetReader assetReaderWithAsset:made error:&error] && error.code == AVErrorDecoderNotFound);
}
static void damaged(NSArray<NSData *> *packets, NSData *cookie) {
    NSMutableArray *bad = [packets mutableCopy];
    NSMutableData *one = [packets[12] mutableCopy];
    memset(one.mutableBytes, 0xff, one.length);
    bad[12] = one;
    AVURLAsset *file = asset(movie(bad, cookie, (struct kind){"soun", "mp4a", 1, PRIMING}), @"m4a");
    AVAssetReaderTrackOutput *output;
    AVAssetReader *from = reader(file, floats(), whole, &output);
    CMSampleBufferRef samples;
    int64_t frames = 0;
    while ((samples = [output copyNextSampleBuffer])) {
        frames += CMSampleBufferGetNumSamples(samples);
        CFRelease(samples);
    }
    CHECK(frames == 11 * 1024 && from.status == AVAssetReaderStatusFailed && from.error.code == AVErrorDecodeFailed);
    AVPlayer *player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:file]];
    __block NSError *why = nil;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemFailedToPlayToEndTimeNotification object:player.currentItem queue:nil
        usingBlock:^(NSNotification *n) { why = n.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey]; }];
    [player play];
    CHECK(until(^{ return (BOOL)(why != nil); }) && why.code == AVErrorDecodeFailed && player.rate == 0);
    [NSNotificationCenter.defaultCenter removeObserver:token];
}
static void playing(AVAsset *sound) {
    AVPlayer *player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:sound]];
    __block int ends = 0;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:player.currentItem queue:nil
                                                           usingBlock:^(NSNotification *n) { ends++; }];
    NSDate *start = [NSDate date];
    [player play];
    CHECK(until(^{ return (BOOL)(ends == 1); }) && -start.timeIntervalSinceNow > 0.45);
    CHECK(CMTimeCompare(player.currentTime, CMTimeMake(1, 2)) == 0);
    [NSNotificationCenter.defaultCenter removeObserver:token];

    /* A renderer decodes what it is given too. */
    AVSampleBufferRenderSynchronizer *synchronizer = [AVSampleBufferRenderSynchronizer new];
    AVSampleBufferAudioRenderer *renderer = [AVSampleBufferAudioRenderer new];
    [synchronizer addRenderer:renderer];
    AVAssetReaderTrackOutput *output;
    AVAssetReader *from = reader(sound, nil, whole, &output);
    CMSampleBufferRef samples;
    while ((samples = [output copyNextSampleBuffer])) {
        [renderer enqueueSampleBuffer:samples];
        CFRelease(samples);
    }
    CHECK(from.status == AVAssetReaderStatusCompleted);
    CHECK(renderer.status == AVQueuedSampleBufferRenderingStatusRendering && renderer.hasSufficientMediaDataForReliablePlaybackStart);
    [synchronizer setRate:1 time:kCMTimeZero];
    CHECK(until(^{ return (BOOL)(CMTimeGetSeconds(synchronizer.currentTime) > 0.1); }));
    [synchronizer setRate:0];
}

/* A file whose sound starts a quarter of a second late, as another edit says. */
static void late(NSArray<NSData *> *packets, NSData *cookie) {
    enum { LATE = 12000 };
    const struct kind kind = {"soun", "mp4a", 1, PRIMING, NULL, 250};
    AVURLAsset *sound = asset(movie(packets, cookie, kind), @"m4a");
    AVAssetTrack *track = sound.tracks.firstObject;
    CHECK(sound.playable && CMTimeCompare(sound.duration, CMTimeMake(3, 4)) == 0);
    CHECK(CMTimeCompare(track.timeRange.start, CMTimeMake(1, 4)) == 0 && CMTimeCompare(track.timeRange.duration, CMTimeMake(1, 2)) == 0);
    CHECK(fabs(track.estimatedDataRate - (double)track.totalSampleDataLength * 16) < 1);
    decoded(sound, whole, LATE, FRAMES, LATE);
    decoded(sound, (CMTimeRange){CMTimeMake(3000, RATE), CMTimeMake(LATE, RATE)}, LATE, 3000, LATE);
    decoded(sound, (CMTimeRange){CMTimeMake(20001, RATE), CMTimeMake(4000, RATE)}, 20001, 4000, LATE);
    stored(sound, packets, cookie, CMTimeMake(1, 4));
    for (int i = 0; i < 2; i++) { /* nothing yet */
        AVAssetReaderTrackOutput *output;
        AVAssetReader *from = reader(sound, i ? floats() : nil, (CMTimeRange){CMTimeMake(100, RATE), CMTimeMake(LATE - 100, RATE)}, &output);
        CHECK(![output copyNextSampleBuffer] && from.status == AVAssetReaderStatusCompleted);
    }
    AVPlayer *player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:sound]];
    __block BOOL ended = NO;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:player.currentItem queue:nil
                                                           usingBlock:^(NSNotification *n) { ended = YES; }];
    NSDate *start = [NSDate date];
    [player play];
    CHECK(until(^{ return ended; }) && -start.timeIntervalSinceNow > 0.7 && CMTimeCompare(player.currentTime, CMTimeMake(3, 4)) == 0);
    [NSNotificationCenter.defaultCenter removeObserver:token];
    /* silence in the middle, or nothing else */
    refused(movie(packets, cookie, (struct kind){"soun", "mp4a", 2, PRIMING, NULL, 250}), @"m4a");
    refused(movie(packets, cookie, (struct kind){"soun", "mp4a", 1, 0xffffffff, NULL, 250}), @"m4a");
    refused(movie(packets, cookie, (struct kind){"soun", "mp4a", 0, 0, NULL, 250}), @"m4a");
}

/* A file whose packets leave a gap, and then so little that it is taken for a
 * clock's fault: then what is decoded is up to a millisecond behind. */
enum { GAP = 4776, STEP = 72, BEHIND = 48, UNTIL_GAP = 7 * 1024, UNTIL_STEP = 15 * 1024 };
static const struct kind apart = {"soun", "mp4a", 1, PRIMING, NULL, 0, GAP, STEP};
static void parted(NSArray<NSData *> *packets, NSData *cookie) {
    AVURLAsset *sound = asset(movie(packets, cookie, apart), @"m4a");
    AVAssetReaderTrackOutput *output;
    CHECK(sound.playable && CMTimeCompare(sound.duration, CMTimeMake(FRAMES + GAP + STEP, RATE)) == 0);
    const int64_t second = UNTIL_GAP + GAP, third = UNTIL_STEP + GAP + STEP, end = FRAMES + GAP + STEP;
    decoded(sound, (CMTimeRange){kCMTimeZero, CMTimeMake(second - 100, RATE)}, 0, UNTIL_GAP, 0);
    decoded(sound, (CMTimeRange){CMTimeMake(3000, RATE), CMTimeMake(3000, RATE)}, 3000, 3000, 0);
    decoded(sound, (CMTimeRange){CMTimeMake(UNTIL_GAP + 9, RATE), CMTimeMake(GAP + 1000, RATE)}, second, 1009, GAP);
    decoded(sound, (CMTimeRange){CMTimeMake(second + 77, RATE), CMTimeMake(4000, RATE)}, second + 77, 4000, GAP);
    decoded(sound, (CMTimeRange){CMTimeMake(third, RATE), CMTimeMake(5000, RATE)}, third, 5000, GAP + STEP - BEHIND);
    for (int i = 0; i < 2; i++) { /* packets have their times to the frame, and nothing is lost */
        AVAssetReader *from = reader(sound, i ? floats() : nil, whole, &output);
        int64_t frames = 0, last = 0;
        for (CMSampleBufferRef samples; (samples = [output copyNextSampleBuffer]); CFRelease(samples)) {
            const int64_t n = CMSampleBufferGetNumSamples(samples) * (i ? 1 : 1024), start = CMSampleBufferGetPresentationTimeStamp(samples).value;
            const int64_t before = frames - (i ? 0 : PRIMING), late = before < UNTIL_GAP ? 0 : before < UNTIL_STEP ? GAP : GAP + STEP;
            CHECK(start - before - late == (i && before >= UNTIL_STEP ? -BEHIND : 0));
            frames += n;
            last = start + n;
        }
        CHECK(from.status == AVAssetReaderStatusCompleted && frames == (i ? FRAMES : (int64_t)packets.count * 1024) && (!i || last == end - BEHIND));
    }
    /* packets that all overlap */
    NSMutableData *file = [movie(packets, cookie, (struct kind){"soun", "mp4a", 1, PRIMING}) mutableCopy];
    const NSRange table = [file rangeOfData:[NSData dataWithBytes:"stts" length:4] options:0 range:NSMakeRange(0, file.length)];
    [file replaceBytesInRange:NSMakeRange(table.location + 16, 4) withBytes:number(900).bytes];
    refused(file, @"m4a");
}

/* For tests/loader/heard.py, which listens: the file, and what it should sound like. */
static int heard(NSData *file, BOOL gaps) {
    NSString *path = [folder stringByAppendingPathComponent:@"wave.m4a"];
    [file writeToFile:path atomically:NO];
    NSMutableData *all = [NSMutableData dataWithLength:(FRAMES + (gaps ? GAP + STEP - BEHIND : 0)) * 8];
    float *to = all.mutableBytes;
    for (int i = 0; i < FRAMES; i++) {
        if (gaps && i == UNTIL_GAP) to += 2 * GAP;
        for (int k = 0; gaps && i == UNTIL_STEP && k < 2 * (STEP - BEHIND); k++) *to++ = wave(i - 1, k & 1); /* not silence, which would click */
        for (int side = 0; side < 2; side++) *to++ = wave(i, side);
    }
    [all writeToFile:[folder stringByAppendingPathComponent:@"wave.floats"] atomically:NO];
    AVPlayer *player = [AVPlayer playerWithURL:[NSURL fileURLWithPath:path]];
    __block BOOL ended = NO;
    [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:player.currentItem queue:nil
                                                usingBlock:^(NSNotification *n) { ended = YES; }];
    [player play];
    BOOL good = until(^{ return ended; });
    [player replaceCurrentItemWithPlayerItem:nil];
    return !good;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSData *cookie;
        NSArray<NSData *> *packets = encoded(&cookie);
        const struct kind plain = {"soun", "mp4a", 1, PRIMING};
        NSData *file = movie(packets, cookie, plain);
        if (argc >= 3 && !strcmp(argv[1], "heard")) {
            folder = @(argv[2]);
            return heard(argc == 4 ? movie(packets, cookie, apart) : file, argc == 4);
        }
        setenv("BITTEN_AUDIO_NULL", "1", 1);
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-aac-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);

        AVURLAsset *sound = asset(file, @"m4a");
        AVAssetTrack *track = sound.tracks.firstObject;
        long long bytes = 0;
        for (NSData *packet in packets) bytes += (long long)packet.length;
        CHECK(sound.playable && sound.readable && sound.tracks.count == 1 && CMTimeCompare(sound.duration, CMTimeMake(1, 2)) == 0);
        CHECK(track.decodable && track.totalSampleDataLength == bytes && track.naturalTimeScale == RATE);
        CHECK(fabs(track.estimatedDataRate - (double)bytes * 16) < 1);
        decoded(sound, whole, 0, FRAMES, 0);
        for (int64_t first = 1; first < FRAMES; first += 5003) decoded(sound, (CMTimeRange){CMTimeMake(first, RATE), CMTimeMake(4000, RATE)}, first, MIN(4000, FRAMES - first), 0);
        stored(sound, packets, cookie, kCMTimeZero);
        playing(sound);

        late(packets, cookie);
        parted(packets, cookie);

        /* Without an edit the priming is part of the sound, as in a stream. */
        int64_t all = (int64_t)packets.count * 1024;
        AVURLAsset *unedited = asset(movie(packets, cookie, (struct kind){"soun", "mp4a", 0, 0}), @"m4a"), *adts = asset(stream(packets), @"aac");
        CHECK(CMTimeCompare(unedited.duration, CMTimeMake(all, RATE)) == 0 && CMTimeCompare(adts.duration, CMTimeMake(all, RATE)) == 0);
        decoded(unedited, whole, 0, all, PRIMING);
        decoded(adts, whole, 0, all, PRIMING);

        /* iTunes says it in a tag: 1024 frames before, 576 after, 24000 of sound. */
        AVURLAsset *noted = asset(movie(packets, cookie, (struct kind){"soun", "mp4a", 0, 0, " 00000000 00000400 00000240 0000000000005DC0 00000000 00000000"}), @"m4a");
        CHECK(CMTimeCompare(noted.duration, CMTimeMake(1, 2)) == 0);
        decoded(noted, whole, 0, FRAMES, 0);

        /* 16-bit integers unless told otherwise */
        AVAssetReaderTrackOutput *output;
        AVAssetReader *integers = reader(sound, @{AVFormatIDKey : @(kAudioFormatLinearPCM)}, whole, &output);
        CMSampleBufferRef samples = [output copyNextSampleBuffer];
        CHECK(samples && integers.status == AVAssetReaderStatusReading);
        const AudioStreamBasicDescription *is = CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(samples));
        CHECK(is->mBitsPerChannel == 16 && is->mFormatFlags & kAudioFormatFlagIsSignedInteger && is->mBytesPerFrame == 4);
        CFRelease(samples);

        /* What would not come out right is not opened. */
        refused(movie(packets, cookie, (struct kind){"vide", "mp4a", 1, PRIMING}), @"mp4");
        refused(movie(packets, cookie, (struct kind){"soun", "enca", 1, PRIMING}), @"m4a");
        refused(movie(packets, cookie, (struct kind){"soun", "alac", 1, PRIMING}), @"m4a");
        refused(movie(packets, cookie, (struct kind){"soun", "mp4a", 2, PRIMING}), @"m4a");
        refused(movie(packets, cookie, (struct kind){"soun", "mp4a", 1, 0xffffffff}), @"m4a");
        const uint8_t efficient[] = {3, 27, 0, 0, 0, 4, 19, 0x40, 0x15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 4, 0x2b, 0x11, 0x88, 0, 6, 1, 2};
        refused(movie(packets, [NSData dataWithBytes:efficient length:sizeof efficient], plain), @"m4a");
        for (NSUInteger cut = file.length - 1; cut > 8; cut -= MIN(cut, 97)) refused([file subdataWithRange:NSMakeRange(0, cut)], @"m4a");
        damaged(packets, cookie);

        CHECK([AVURLAsset isPlayableExtendedMIMEType:@"audio/mp4"] && [AVURLAsset isPlayableExtendedMIMEType:@"audio/mp4; codecs=\"mp4a.40.2\""]);
        CHECK(![AVURLAsset isPlayableExtendedMIMEType:@"audio/mp4; codecs=\"mp4a.40.5\""] && ![AVURLAsset isPlayableExtendedMIMEType:@"video/mp4"]);
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("avfoundation aac ok");
    return 0;
}
