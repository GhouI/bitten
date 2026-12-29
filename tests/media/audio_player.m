/* AVAudioFormat, AVAudioFile and AVAudioPlayer with files of our own: read to
 * the frame, played by the clock. tests/loader/heard.py listens to the rest. */
#import <AVFAudio/AVFAudio.h>
#include "aac_files.h"

static BOOL until(double seconds, BOOL (^done)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!done() && limit.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    return done();
}
static NSString *folder;
static NSURL *saved(NSData *file) {
    static int count;
    NSString *path = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d", count++]];
    CHECK([file writeToFile:path atomically:NO]);
    return [NSURL fileURLWithPath:path];
}
/* 16-bit stereo, the right side the left turned over: a line up and down again. */
enum { LINE = 8000 };
static int16_t line(int64_t frame) { return (int16_t)(4 * (frame % LINE) - 2 * LINE + 1); }
static NSData *wave_file(uint32_t rate, uint32_t frames) {
    NSMutableData *file = [NSMutableData dataWithBytes:"RIFF\0\0\0\0WAVEfmt \x10\0\0\0\1\0\2\0" length:24];
    const uint32_t numbers[2] = {rate, rate * 4}, bytes = frames * 4;
    [file appendBytes:numbers length:8];
    [file appendBytes:"\4\0\x10\0data" length:8];
    [file appendBytes:&bytes length:4];
    for (uint32_t i = 0; i < frames; i++) {
        const int16_t both[2] = {line(i), (int16_t)-line(i)};
        [file appendBytes:both length:4];
    }
    return file;
}

static void formats(void) {
    const AudioStreamBasicDescription deep = {96000, kAudioFormatLinearPCM, kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 6, 1, 6, 2, 24, 0};
    AVAudioFormat *f = [[AVAudioFormat alloc] initWithStreamDescription:&deep];
    CHECK(f.commonFormat == AVAudioOtherFormat && f.streamDescription->mBitsPerChannel == 24 && f.interleaved && !f.standard && f.channelCount == 2);
    CHECK([f.settings[AVLinearPCMBitDepthKey] isEqual:@24] && [[[AVAudioFormat alloc] initWithSettings:f.settings] isEqual:f]);
    const AudioStreamBasicDescription coded = {.mSampleRate = 44100, .mFormatID = kAudioFormatMPEG4AAC, .mFramesPerPacket = 1024, .mChannelsPerFrame = 2};
    AVAudioFormat *aac = [[AVAudioFormat alloc] initWithStreamDescription:&coded];
    CHECK(aac && aac.commonFormat == AVAudioOtherFormat && !aac.settings[AVLinearPCMBitDepthKey] && ![[AVAudioPCMBuffer alloc] initWithPCMFormat:aac frameCapacity:10]);
    AVAudioFormat *plain = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100 channels:2];
    CHECK(plain.standard && !plain.interleaved && [[[AVAudioFormat alloc] initWithStreamDescription:plain.streamDescription] isEqual:plain] && ![plain isEqual:aac]);
    CHECK([[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:8000 channels:1 interleaved:YES].streamDescription->mBytesPerFrame == 2);
    CHECK(![[AVAudioFormat alloc] initWithCommonFormat:AVAudioOtherFormat sampleRate:8000 channels:1 interleaved:YES]);
    AVAudioChannelLayout *six = [AVAudioChannelLayout layoutWithLayoutTag:121 << 16 | 6];
    AVAudioFormat *around = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000 channelLayout:six];
    CHECK(six.channelCount == 6 && around.channelCount == 6 && [around.channelLayout isEqual:six] && around.standard);
    CHECK([[[AVAudioFormat alloc] initWithSettings:around.settings].channelLayout isEqual:six]);
    CHECK(![[AVAudioFormat alloc] initWithStreamDescription:&coded channelLayout:six]);
}

static void files(NSURL *waves, NSURL *coded, NSURL *bad) {
    NSError *error = nil;
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:waves error:&error];
    CHECK(file && !error && file.open && [file.url isEqual:waves] && file.length == 5000 && !file.framePosition);
    CHECK(file.fileFormat.commonFormat == AVAudioPCMFormatInt16 && file.fileFormat.interleaved && file.fileFormat.sampleRate == 22050);
    CHECK(file.processingFormat.standard && file.processingFormat.channelCount == 2 && file.processingFormat.sampleRate == 22050);
    AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:file.processingFormat frameCapacity:1500];
    int64_t at = 0;
    while ([file readIntoBuffer:buffer error:&error]) {
        CHECK(buffer.frameLength == MIN(1500, 5000 - at));
        for (UInt32 i = 0; i < buffer.frameLength; i++)
            CHECK(buffer.floatChannelData[0][i] == line(at + i) / 32768.0f && buffer.floatChannelData[1][i] == -line(at + i) / 32768.0f);
        at += buffer.frameLength;
        CHECK(file.framePosition == at);
    }
    CHECK(at == 5000 && !error && !buffer.frameLength); /* the end is no error */
    file.framePosition = 3210;
    CHECK([file readIntoBuffer:buffer frameCount:7 error:&error] && buffer.frameLength == 7 && buffer.floatChannelData[0][6] == line(3216) / 32768.0f && file.framePosition == 3217);
    AVAudioPCMBuffer *other = [[AVAudioPCMBuffer alloc] initWithPCMFormat:[[AVAudioFormat alloc] initStandardFormatWithSampleRate:8000 channels:2] frameCapacity:10];
    CHECK(![file readIntoBuffer:other error:&error] && error);
    [file close];
    CHECK(!file.open && ![file readIntoBuffer:buffer error:NULL]);

    file = [[AVAudioFile alloc] initForReading:waves commonFormat:AVAudioPCMFormatInt16 interleaved:YES error:NULL];
    buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:file.processingFormat frameCapacity:6000];
    CHECK([file readIntoBuffer:buffer error:NULL] && buffer.frameLength == 5000);
    for (int i = 0; i < 5000; i++) CHECK(buffer.int16ChannelData[0][2 * i] == line(i) && buffer.int16ChannelData[0][2 * i + 1] == -line(i));

    file = [[AVAudioFile alloc] initForReading:coded error:NULL];
    CHECK(file.length == FRAMES && file.fileFormat.streamDescription->mFormatID == kAudioFormatMPEG4AAC && file.processingFormat.channelLayout.layoutTag == (101 << 16 | 2));
    buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:file.processingFormat frameCapacity:4000];
    for (int64_t from = 11111, turn = 0; turn < 2; from += 4000, turn++) {
        if (!turn) file.framePosition = from;
        CHECK([file readIntoBuffer:buffer error:NULL] && buffer.frameLength == 4000);
        float together[8000];
        for (int i = 0; i < 8000; i++) together[i] = buffer.floatChannelData[i & 1][i / 2];
        CHECK(match(together, 4000, from) > 30);
    }
    file = [[AVAudioFile alloc] initForReading:bad error:NULL];
    at = 0;
    error = nil;
    for (; [file readIntoBuffer:buffer error:&error]; at += buffer.frameLength) CHECK(!error);
    CHECK(at == 11 * 1024 && error.code == 'bada');
    CHECK(![[AVAudioFile alloc] initForReading:[NSURL fileURLWithPath:@"/none/such.wav"] error:&error] && error.code == -43);
}

@interface Listener : NSObject <AVAudioPlayerDelegate>
@property int ends, good;
@property (strong) NSError *error;
@end
@implementation Listener
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    CHECK(NSThread.isMainThread && !player.playing);
    self.ends++;
    self.good += flag;
}
- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error { self.error = error; }
@end
static double seconds(AVAudioPlayer *player, Listener *listener) {
    const int ends = listener.ends;
    const double from = player.deviceCurrentTime;
    CHECK([player play] && player.playing && [player play]);
    CHECK(until(20, ^{ return (BOOL)(listener.ends > ends); }) && !player.playing);
    return player.deviceCurrentTime - from;
}
static void players(NSData *waves, NSURL *coded, NSURL *bad) { /* the first is 0.3 s, the second 0.5 s */
    NSError *error = nil;
    Listener *listener = [Listener new];
    CHECK(![[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:@"/none/such.wav"] error:&error] && [error.domain isEqual:NSOSStatusErrorDomain] && error.code == -43);
    CHECK(![[AVAudioPlayer alloc] initWithData:[@"no sound" dataUsingEncoding:NSUTF8StringEncoding] error:&error] && error.code == 'typ?');
    AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithData:waves error:&error];
    player.delegate = listener;
    CHECK(player && player.numberOfChannels == 2 && fabs(player.duration - 0.3) < 1e-9 && !player.playing && !player.currentTime && [player.data isEqual:waves] && !player.url);
    CHECK(player.volume == 1 && !player.pan && player.rate == 1 && !player.enableRate && !player.numberOfLoops && [player.settings[AVSampleRateKey] isEqual:@16000]);
    CHECK([player prepareToPlay] && !player.playing);
    double took = seconds(player, listener);
    CHECK(took > 0.28 && listener.good == 1 && !player.currentTime);
    player.numberOfLoops = 2;
    CHECK(seconds(player, listener) > 0.85 && listener.good == 2);
    player.numberOfLoops = 0;
    player.rate = 0.5f; /* which does nothing yet */
    took = seconds(player, listener);
    CHECK(took > 0.28 && took < 0.59);
    player.enableRate = YES;
    CHECK(seconds(player, listener) > 0.58);
    player.enableRate = NO;

    /* Stopped, it stays where it is, and says nothing. */
    int ends = listener.ends;
    player.meteringEnabled = YES;
    CHECK([player peakPowerForChannel:0] == -160 && [player play] && until(5, ^{ return (BOOL)(player.currentTime > 0.1); }));
    [player updateMeters];
    CHECK([player peakPowerForChannel:0] > -10 && [player peakPowerForChannel:1] <= 0 && [player averagePowerForChannel:0] < [player peakPowerForChannel:0] && [player averagePowerForChannel:0] > -20);
    [player pause];
    const double at = player.currentTime;
    CHECK(at > 0.1 && at < 0.3 && !player.playing && !until(0.35, ^{ return (BOOL)(listener.ends > ends); }) && player.currentTime == at);
    CHECK([player play] && until(5, ^{ return (BOOL)(player.currentTime > at); }));
    [player stop];
    CHECK(!player.playing && player.currentTime > at);
    player.currentTime = 0.05;
    CHECK(player.currentTime == 0.05);
    player.currentTime = 9;
    CHECK(player.currentTime == player.duration);
    player.currentTime = 0;

    /* later, and with a voice that goes away */
    const double from = player.deviceCurrentTime;
    [player setVolume:0 fadeDuration:0.1];
    CHECK([player playAtTime:from + 0.3] && player.playing && !until(0.1, ^{ return (BOOL)(player.currentTime > 0); }));
    CHECK(until(20, ^{ return (BOOL)(listener.ends == ends + 1); }) && player.deviceCurrentTime - from > 0.55 && !player.volume);

    player = [[AVAudioPlayer alloc] initWithContentsOfURL:coded error:NULL];
    player.delegate = listener;
    CHECK(player.duration == 0.5 && [player.url isEqual:coded] && [player.settings[AVFormatIDKey] isEqual:@(kAudioFormatMPEG4AAC)] && player.format.channelCount == 2);
    player.currentTime = 0.3;
    took = seconds(player, listener);
    CHECK(took > 0.18 && took < 0.45);
    ends = listener.ends;
    __weak AVAudioPlayer *gone = player;
    @autoreleasepool {
        [player play];
        player = nil; /* with which the sound ends */
    }
    CHECK(!gone && !until(0.1, ^{ return (BOOL)(listener.ends > ends); }));

    player = [[AVAudioPlayer alloc] initWithContentsOfURL:bad error:NULL];
    player.delegate = listener;
    const int good = listener.good;
    seconds(player, listener);
    CHECK(listener.good == good && listener.error.code == 'bada');
}

/* For heard.py: plays a file, or a sound of our own as AAC, in one of several ways. */
static int heard(NSString *what, NSString *way) {
    BOOL isFolder = NO;
    [NSFileManager.defaultManager fileExistsAtPath:what isDirectory:&isFolder];
    if (isFolder) {
        NSData *cookie;
        NSArray<NSData *> *packets = encoded(&cookie);
        NSData *file = movie(packets, cookie, (struct kind){"soun", "mp4a", 1, PRIMING});
        NSMutableData *all = [NSMutableData dataWithLength:FRAMES * 8];
        for (int i = 0; i < 2 * FRAMES; i++) ((float *)all.mutableBytes)[i] = wave(i / 2, i & 1);
        [all writeToFile:[what stringByAppendingPathComponent:@"wave.floats"] atomically:NO];
        what = [what stringByAppendingPathComponent:@"wave.m4a"];
        [file writeToFile:what atomically:NO];
    }
    Listener *listener = [Listener new];
    AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithContentsOfURL:[NSURL fileURLWithPath:what] error:NULL];
    player.delegate = listener;
    if ([way isEqual:@"twice"]) player.numberOfLoops = 1;
    if ([way isEqual:@"left"]) player.pan = -1;
    if ([way isEqual:@"half"]) player.volume = 0.5f;
    if ([way isEqual:@"slow"]) player.enableRate = YES, player.rate = 0.5f;
    if ([way isEqual:@"later"]) player.currentTime = 0.25;
    [player play];
    if ([way isEqual:@"paused"]) {
        until(5, ^{ return (BOOL)(player.currentTime > 0.1); });
        [player pause];
        until(0.2, ^{ return NO; });
        [player play];
    }
    return !until(20, ^{ return (BOOL)(listener.good == 1); });
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 2 && !strcmp(argv[1], "heard")) return heard(@(argv[2]), argc > 3 ? @(argv[3]) : nil);
        setenv("BITTEN_AUDIO_NULL", "1", 1);
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-player-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSData *cookie;
        NSArray<NSData *> *packets = encoded(&cookie);
        const struct kind plain = {"soun", "mp4a", 1, PRIMING};
        NSMutableArray *broken = [packets mutableCopy];
        broken[12] = [NSData dataWithBytes:"\xff\xff\xff\xff\xff\xff\xff\xff" length:8];
        NSURL *coded = saved(movie(packets, cookie, plain)), *bad = saved(movie(broken, cookie, plain));
        formats();
        files(saved(wave_file(22050, 5000)), coded, bad);
        players(wave_file(16000, 4800), coded, bad);
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("audio player ok");
    return 0;
}
