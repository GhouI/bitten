/* Sound in WAVE files: written, read back, and played by the clock. */
#import <AVFoundation/AVFoundation.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static BOOL until(BOOL (^done)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:20];
    while (!done() && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    return done();
}
enum { RATE = 8000, FRAMES = 4000 }; /* half a second */
static float tone(int64_t frame) { return 0.5f * sinf((float)frame * 0.05f); }

/* Stereo floats, the right side the left turned over. */
static CMSampleBufferRef sound(int64_t first, int count) {
    const AudioStreamBasicDescription f = {RATE, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0};
    CMFormatDescriptionRef format;
    CMBlockBufferRef block;
    CMSampleBufferRef samples;
    float *data = malloc(count * 8);
    for (int i = 0; i < count; i++) data[2 * i + 1] = -(data[2 * i] = tone(first + i));
    CHECK(!CMAudioFormatDescriptionCreate(NULL, &f, 0, NULL, 0, NULL, NULL, &format));
    CHECK(!CMBlockBufferCreateWithMemoryBlock(NULL, NULL, count * 8, NULL, NULL, 0, count * 8, kCMBlockBufferAssureMemoryNowFlag, &block));
    CHECK(!CMBlockBufferReplaceDataBytes(data, block, 0, count * 8));
    CHECK(!CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, format, count, CMTimeMake(first, RATE), NULL, &samples));
    CFRelease(format);
    CFRelease(block);
    free(data);
    return samples;
}

static NSURL *written(void) {
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"bitten-%@.wav", NSUUID.UUID.UUIDString]]];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeWAVE error:NULL];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio outputSettings:@{
        AVFormatIDKey : @(kAudioFormatLinearPCM), AVSampleRateKey : @(RATE), AVNumberOfChannelsKey : @2, AVLinearPCMBitDepthKey : @16,
        AVLinearPCMIsFloatKey : @NO, AVLinearPCMIsBigEndianKey : @NO, AVLinearPCMIsNonInterleaved : @NO,
    }];
    CHECK([writer canAddInput:input] && writer.status == AVAssetWriterStatusUnknown);
    [writer addInput:input];
    CHECK(![writer canAddInput:input] && [writer startWriting] && writer.status == AVAssetWriterStatusWriting);
    [writer startSessionAtSourceTime:kCMTimeZero];
    for (int at = 0; at < FRAMES; at += 1000) {
        CMSampleBufferRef samples = sound(at, 1000);
        CHECK(input.readyForMoreMediaData && [input appendSampleBuffer:samples]);
        CFRelease(samples);
    }
    [input markAsFinished];
    CHECK(!input.readyForMoreMediaData);
    __block BOOL finished = NO;
    [writer finishWritingWithCompletionHandler:^{ dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; }); }];
    CHECK(until(^{ return finished; }) && writer.status == AVAssetWriterStatusCompleted && !writer.error);
    NSData *file = [NSData dataWithContentsOfURL:url];
    CHECK(file.length == 44 + FRAMES * 4 && !memcmp(file.bytes, "RIFF", 4));
    /* It does not write over a file, or what it has no encoder for. */
    AVAssetWriter *again = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeWAVE error:NULL];
    CHECK(![again startWriting] && again.status == AVAssetWriterStatusFailed && again.error.code == AVErrorFileAlreadyExists);
    AVAssetWriter *movie = [AVAssetWriter assetWriterWithURL:[url URLByAppendingPathExtension:@"mov"] fileType:AVFileTypeQuickTimeMovie error:NULL];
    CHECK(![movie startWriting] && movie.error.code == AVErrorEncoderNotFound);
    return url;
}

static void reading(NSURL *url) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    CHECK(asset.playable && asset.readable && CMTimeCompare(asset.duration, CMTimeMake(1, 2)) == 0);
    AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeAudio].firstObject;
    CHECK(asset.tracks.count == 1 && track && ![asset tracksWithMediaType:AVMediaTypeVideo].count && track.naturalTimeScale == RATE);
    CMFormatDescriptionRef format = (__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject;
    CHECK(CMFormatDescriptionGetMediaType(format) == 'soun' && CMAudioFormatDescriptionGetStreamBasicDescription(format)->mBitsPerChannel == 16);

    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:NULL];
    AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:@{
        AVFormatIDKey : @(kAudioFormatLinearPCM), AVLinearPCMBitDepthKey : @32, AVLinearPCMIsFloatKey : @YES,
    }];
    reader.timeRange = (CMTimeRange){CMTimeMake(1, 8), CMTimeMake(1, 4)};
    CHECK([reader canAddOutput:output]);
    [reader addOutput:output];
    CHECK([reader startReading] && reader.status == AVAssetReaderStatusReading);
    int64_t frame = RATE / 8;
    for (CMSampleBufferRef samples; (samples = [output copyNextSampleBuffer]); CFRelease(samples)) {
        CHECK(CMTimeCompare(CMSampleBufferGetPresentationTimeStamp(samples), CMTimeMake(frame, RATE)) == 0);
        CMBlockBufferRef block = CMSampleBufferGetDataBuffer(samples);
        size_t bytes = CMBlockBufferGetDataLength(block);
        float *data = malloc(bytes);
        CHECK(!CMBlockBufferCopyDataBytes(block, 0, bytes, data) && bytes == (size_t)CMSampleBufferGetNumSamples(samples) * 8);
        for (size_t i = 0; i < bytes / 8; i++, frame++)
            CHECK(fabsf(data[2 * i] - tone(frame)) < 1e-3f && fabsf(data[2 * i + 1] + tone(frame)) < 1e-3f);
        free(data);
    }
    CHECK(frame == RATE / 8 + RATE / 4 && reader.status == AVAssetReaderStatusCompleted);

    NSError *error = nil;
    [@"not a sound" writeToURL:[url URLByAppendingPathExtension:@"mp3"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    AVAsset *other = [AVAsset assetWithURL:[url URLByAppendingPathExtension:@"mp3"]];
    CHECK(![AVAssetReader assetReaderWithAsset:other error:&error] && error.code == AVErrorDecoderNotFound);
    [NSFileManager.defaultManager removeItemAtURL:[url URLByAppendingPathExtension:@"mp3"] error:NULL];
}

/* Items in turn, and one going round. */
static void queued(NSURL *url) {
    AVPlayerItem *a = [AVPlayerItem playerItemWithURL:url], *b = [AVPlayerItem playerItemWithURL:url], *c = [AVPlayerItem playerItemWithURL:url];
    AVQueuePlayer *player = [AVQueuePlayer queuePlayerWithItems:@[ a, c ]];
    CHECK(player.currentItem == a && player.actionAtItemEnd == AVPlayerActionAtItemEndAdvance);
    CHECK(![player canInsertItem:c afterItem:nil] && ![player canInsertItem:b afterItem:[b copy]] && [player canInsertItem:b afterItem:a]);
    [player insertItem:b afterItem:a];
    CHECK([player.items isEqual:(@[ a, b, c ])]);
    a.forwardPlaybackEndTime = b.forwardPlaybackEndTime = CMTimeMake(1, 8);
    NSMutableArray *over = [NSMutableArray array];
    id ended = [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:nil queue:nil
                                                           usingBlock:^(NSNotification *n) { [over addObject:n.object]; }];
    NSDate *start = [NSDate date];
    [player play];
    CHECK(until(^{ return (BOOL)(over.count == 1); }) && -start.timeIntervalSinceNow > 0.1 && -start.timeIntervalSinceNow < 0.45);
    CHECK(player.currentItem == b && player.rate == 1);
    CHECK(until(^{ return (BOOL)(over.count == 2); }) && player.currentItem == c);
    [player advanceToNextItem];
    CHECK(!player.currentItem && !player.items.count && player.rate == 0 && [over isEqual:(@[ a, b ])]);
    BOOL raised = NO;
    @try { [AVPlayer new].actionAtItemEnd = AVPlayerActionAtItemEndAdvance; } @catch (NSException *e) { raised = YES; }
    CHECK(raised);

    [over removeAllObjects];
    player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
    AVPlayerLooper *looper = [AVPlayerLooper playerLooperWithPlayer:player templateItem:c timeRange:CMTimeRangeMake(CMTimeMake(1, 4), CMTimeMake(1, 8))];
    CHECK(looper.status == AVPlayerLooperStatusUnknown && looper.loopingPlayerItems.count >= 2 && ![looper.loopingPlayerItems containsObject:c]);
    [player play];
    CHECK(until(^{ return (BOOL)(looper.status == AVPlayerLooperStatusReady); }) && CMTimeGetSeconds(player.currentTime) >= 0.25);
    CHECK(until(^{ return (BOOL)(looper.loopCount == 5); }) && over.count == 5 && player.rate == 1 && CMTimeGetSeconds(player.currentTime) < 0.375);
    CHECK([player.items isEqual:(@[ looper.loopingPlayerItems[2], looper.loopingPlayerItems[0], looper.loopingPlayerItems[1] ])]);
    [looper disableLooping];
    CHECK(looper.status == AVPlayerLooperStatusCancelled && player.items.count == 1 && player.actionAtItemEnd == AVPlayerActionAtItemEndPause);
    CHECK(until(^{ return (BOOL)(over.count == 6); }) && player.rate == 0 && looper.loopCount == 5);
    [player removeAllItems];
    [NSNotificationCenter.defaultCenter removeObserver:ended];

    AVPlayerLooper *broken = [AVPlayerLooper playerLooperWithPlayer:player templateItem:[AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:@"/no/such.wav"]]];
    CHECK(until(^{ return (BOOL)(broken.status == AVPlayerLooperStatusFailed); }) && broken.error);
}

static void playing(NSURL *url) {
    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
    AVPlayer *player = [AVPlayer playerWithPlayerItem:item];
    AVPlayerItemVideoOutput *pictures = [[AVPlayerItemVideoOutput alloc] initWithPixelBufferAttributes:nil];
    [item addOutput:pictures];
    __block int ends = 0, periods = 0, passed = 0;
    id ended = [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:item queue:nil
                                                           usingBlock:^(NSNotification *n) { ends++; }];
    id period = [player addPeriodicTimeObserverForInterval:CMTimeMake(1, 20) queue:NULL usingBlock:^(CMTime time) { periods++; }];
    id boundary = [player addBoundaryTimeObserverForTimes:@[ [NSValue valueWithCMTime:CMTimeMake(1, 4)] ] queue:NULL usingBlock:^{ passed++; }];
    [player play]; /* before the item is known */
    CHECK(player.rate == 1 && player.timeControlStatus == AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate);
    NSDate *start = [NSDate date];
    CHECK(until(^{ return (BOOL)(item.status == AVPlayerItemStatusReadyToPlay); }));
    CHECK(CMTimeCompare(item.duration, CMTimeMake(1, 2)) == 0 && item.tracks.count == 1 && item.playbackLikelyToKeepUp);
    CHECK(CMTimeCompare([item.loadedTimeRanges.firstObject CMTimeRangeValue].duration, CMTimeMake(1, 2)) == 0);
    CHECK(until(^{ return (BOOL)(CMTimeGetSeconds(player.currentTime) > 0.1); }) && player.timeControlStatus == AVPlayerTimeControlStatusPlaying);
    CHECK(fabs(CMTimeGetSeconds([pictures itemTimeForHostTime:CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock()))]) - CMTimeGetSeconds(item.currentTime)) < 0.1);
    CHECK(![pictures hasNewPixelBufferForItemTime:item.currentTime] && ![pictures copyPixelBufferForItemTime:item.currentTime itemTimeForDisplay:NULL]);
    CHECK(until(^{ return (BOOL)(ends == 1); }) && player.rate == 0 && -start.timeIntervalSinceNow > 0.45);
    CHECK(CMTimeCompare(player.currentTime, item.duration) == 0 && passed == 1 && periods >= 5);
    [player play]; /* there is nothing after the end */
    CHECK(player.rate == 0);

    __block int sought = -1;
    [player seekToTime:CMTimeMake(3, 8) completionHandler:^(BOOL done) { sought = done; }];
    CHECK(until(^{ return (BOOL)(sought >= 0); }) && sought == 1 && CMTimeCompare(player.currentTime, CMTimeMake(3, 8)) == 0);
    [player play];
    CHECK(until(^{ return (BOOL)(ends == 2); }) && passed == 1); /* it began after the boundary */
    [player seekToTime:kCMTimeZero];
    [player play];
    CHECK(until(^{ return (BOOL)(CMTimeGetSeconds(player.currentTime) > 0.05); }));
    [player pause];
    CMTime held = player.currentTime;
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    CHECK(CMTimeCompare(player.currentTime, held) == 0 && CMTimeCompare(held, item.duration) < 0 && ends == 2);
    [player removeTimeObserver:period];
    [player removeTimeObserver:boundary];
    [player replaceCurrentItemWithPlayerItem:nil];
    CHECK(!player.currentItem && CMTimeCompare(player.currentTime, kCMTimeZero) == 0);
    [NSNotificationCenter.defaultCenter removeObserver:ended];
}

static void rendering(void) {
    AVSampleBufferRenderSynchronizer *synchronizer = [AVSampleBufferRenderSynchronizer new];
    AVSampleBufferAudioRenderer *renderer = [AVSampleBufferAudioRenderer new];
    [synchronizer addRenderer:renderer];
    CHECK(synchronizer.renderers.count == 1 && renderer.timebase == synchronizer.timebase && renderer.volume == 1 && !renderer.muted);
    CHECK(renderer.status == AVQueuedSampleBufferRenderingStatusUnknown && renderer.readyForMoreMediaData && !renderer.hasSufficientMediaDataForReliablePlaybackStart);
    [synchronizer setRate:1 time:CMTimeMake(1, 1)]; /* waits for the sound */
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    CHECK(synchronizer.rate == 1 && CMTimeCompare(synchronizer.currentTime, CMTimeMake(1, 1)) == 0);
    int64_t next = RATE;
    while (renderer.readyForMoreMediaData) {
        CMSampleBufferRef samples = sound(next, 1000);
        [renderer enqueueSampleBuffer:samples];
        CFRelease(samples);
        next += 1000;
    }
    CHECK(renderer.status == AVQueuedSampleBufferRenderingStatusRendering && next >= 2 * RATE);
    CHECK(until(^{ return (BOOL)(CMTimeGetSeconds(synchronizer.currentTime) > 1.2); }) && until(^{ return renderer.readyForMoreMediaData; })); /* some was played */
    __block int kept = -1;
    [renderer flushFromSourceTime:CMTimeMake(3, 2) completionHandler:^(BOOL done) { dispatch_async(dispatch_get_main_queue(), ^{ kept = done; }); }];
    CHECK(until(^{ return (BOOL)(kept >= 0); }) && kept == 1);
    synchronizer.rate = 0;
    CMTime stopped = synchronizer.currentTime;
    CHECK(CMTimebaseGetRate(synchronizer.timebase) == 0 && CMTimeCompare(stopped, synchronizer.currentTime) == 0);

    CMFormatDescriptionRef format;
    CMSampleBufferRef unknown;
    const AudioStreamBasicDescription f = {48000, 'wxyz', 0, 0, 1024, 0, 2, 0, 0};
    const size_t size = 4;
    CMBlockBufferRef block;
    CHECK(!CMAudioFormatDescriptionCreate(NULL, &f, 0, NULL, 0, NULL, NULL, &format));
    CHECK(!CMBlockBufferCreateWithMemoryBlock(NULL, NULL, size, NULL, NULL, 0, size, kCMBlockBufferAssureMemoryNowFlag, &block));
    CMSampleTimingInfo timing = {CMTimeMake(1024, 48000), kCMTimeZero, kCMTimeInvalid};
    CHECK(!CMSampleBufferCreateReady(NULL, block, format, 1, 1, &timing, 1, &size, &unknown));
    [renderer enqueueSampleBuffer:unknown];
    CHECK(renderer.status == AVQueuedSampleBufferRenderingStatusFailed && [renderer.error.domain isEqualToString:AVFoundationErrorDomain]);
    [renderer flush];
    CHECK(renderer.status == AVQueuedSampleBufferRenderingStatusUnknown && !renderer.error);
    CFRelease(unknown);
    CFRelease(block);
    CFRelease(format);
    __block int removed = -1;
    [synchronizer removeRenderer:renderer atTime:kCMTimeInvalid completionHandler:^(BOOL done) { removed = done; }];
    CHECK(removed == 1 && !synchronizer.renderers.count && !renderer.timebase);
}

/* A timebase over another runs at both their rates. */
static void timebases(void) {
    CMTimebaseRef first, second;
    CHECK(!CMTimebaseCreateWithSourceClock(NULL, CMClockGetHostTimeClock(), &first) && !CMTimebaseCreateWithSourceTimebase(NULL, first, &second));
    CHECK(CMTimebaseGetRate(second) == 0 && CMTimeCompare(CMTimebaseGetTime(second), kCMTimeZero) == 0);
    CHECK(!CMTimebaseSetTime(first, CMTimeMake(10, 1)) && !CMTimebaseSetRate(second, 2));
    CHECK(CMTimebaseGetEffectiveRate(second) == 0 && CMTimeCompare(CMTimebaseGetTime(second), kCMTimeZero) == 0);
    CHECK(!CMTimebaseSetTime(first, CMTimeMake(13, 1)) && CMTimeCompare(CMTimebaseGetTime(second), CMTimeMake(6, 1)) == 0);
    CHECK(!CMTimebaseSetRate(first, 1) && CMTimebaseGetEffectiveRate(second) == 2 && CMTimebaseSetTime(first, kCMTimeInvalid));
    CMTime then = CMTimebaseGetTime(second);
    CHECK(until(^{ return (BOOL)(CMTimeGetSeconds(CMTimebaseGetTime(second)) > CMTimeGetSeconds(then) + 0.02); }));
    CFRelease(second);
    CFRelease(first);
}

static void names(void) {
    AVMutableMetadataItem *title = [AVMutableMetadataItem metadataItem];
    title.identifier = AVMetadataIdentifieriTunesMetadataSongName;
    title.value = @"A song";
    CHECK([title.keySpace isEqualToString:AVMetadataKeySpaceiTunes] && [(NSString *)title.key isEqualToString:@"\u00a9nam"]);
    CHECK([title.commonKey isEqualToString:AVMetadataCommonKeyTitle] && [title.stringValue isEqualToString:@"A song"]);
    AVMutableMetadataItem *track = [AVMutableMetadataItem metadataItem];
    track.keySpace = AVMetadataKeySpaceID3;
    track.key = @"TRCK";
    track.value = @"7";
    CHECK([track.identifier isEqualToString:@"id3/TRCK"] && !track.commonKey && track.numberValue.intValue == 7);
    NSArray *items = @[ title, [track copy] ];
    CHECK([AVMetadataItem metadataItemsFromArray:items filteredByIdentifier:AVMetadataCommonIdentifierTitle].firstObject == title);
    CHECK([AVMetadataItem metadataItemsFromArray:items withKey:@"TRCK" keySpace:AVMetadataKeySpaceID3].count == 1);
    CHECK([[AVMetadataItem identifierForKey:@"\u00a9nam" keySpace:AVMetadataKeySpaceiTunes] isEqualToString:AVMetadataIdentifieriTunesMetadataSongName]);

    AVAudioApplication *application = AVAudioApplication.sharedInstance;
    __block int told = 0;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:AVAudioApplicationInputMuteStateChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *n) { told += [n.userInfo[AVAudioApplicationMuteStateKey] boolValue] ? 1 : 10; }];
    CHECK(!application.inputMuted && [application setInputMuted:YES error:NULL] && application.inputMuted && told == 1);
    [application setInputMuteStateChangeHandler:^(BOOL muted) { return NO; } error:NULL];
    CHECK(![application setInputMuted:NO error:NULL] && application.inputMuted && told == 1);
    [NSNotificationCenter.defaultCenter removeObserver:token];
}

/* For tests/loader/heard.py, which listens. */
static int heard(NSString *path) {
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
    if (argc == 3 && !strcmp(argv[1], "heard")) @autoreleasepool { return heard(@(argv[2])); }
    setenv("BITTEN_AUDIO_NULL", "1", 1);
    @autoreleasepool {
        NSURL *url = written();
        reading(url);
        playing(url);
        queued(url);
        [NSFileManager.defaultManager removeItemAtURL:url error:NULL];
        rendering();
        timebases();
        names();
    }
    puts("avfoundation sound ok");
    return 0;
}
