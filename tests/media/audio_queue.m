/* Files of our own read with AudioFile and played through an AudioQueue, by
 * the clock. tests/loader/heard.py listens to what comes out. */
#include <AudioToolbox/AudioToolbox.h>
#include <stdatomic.h>
#include <unistd.h>
#include "aac_files.h"

/* As programs play a file: three buffers, filled again as each comes back. */
struct player {
    AudioFileID file;
    AudioQueueRef queue;
    AudioStreamBasicDescription format;
    AudioFilePacketTableInfo table;
    int64_t next, packets;
    UInt32 at_once;
    BOOL trims, idle;
    atomic_int given_back, refused, running, stopped, damaged;
};
static void fill(void *context, AudioQueueRef queue, AudioQueueBufferRef buffer) {
    struct player *p = context;
    UInt32 bytes = buffer->mAudioDataBytesCapacity, packets = p->at_once;
    p->given_back++;
    if (p->idle) return;
    CHECK(!AudioFileReadPacketData(p->file, 0, &bytes, buffer->mPacketDescriptions, p->next, &packets, buffer->mAudioData) || !packets);
    if (!packets) { /* which a short file does before the start */
        AudioQueueStop(queue, 0);
        return;
    }
    const BOOL first = !p->next, last = p->next + packets == p->packets;
    buffer->mAudioDataByteSize = bytes;
    buffer->mPacketDescriptionCount = buffer->mPacketDescriptions ? packets : 0;
    const OSStatus status = AudioQueueEnqueueBufferWithParameters(queue, buffer, 0, NULL, p->trims && first ? (UInt32)p->table.mPrimingFrames : 0,
                                                                  p->trims && last ? (UInt32)p->table.mRemainderFrames : 0, 0, NULL, NULL, NULL);
    if (status) {
        CHECK(status == kAudioQueueErr_EnqueueDuringReset);
        p->refused++;
    } else p->next += packets;
}
static void changed(void *context, AudioQueueRef queue, AudioQueuePropertyID property) {
    struct player *p = context;
    UInt32 value = 0, size = sizeof value;
    CHECK(!AudioQueueGetProperty(queue, property, &value, &size));
    if (property == kAudioQueueProperty_ConverterError) p->damaged += value == 'bada';
    else if (value) p->running++;
    else p->stopped++;
}
static void opened(struct player *p, NSString *path, UInt32 at_once) {
    UInt32 size = sizeof p->format, largest;
    *p = (struct player){.at_once = at_once};
    CHECK(!AudioFileOpenURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], kAudioFileReadPermission, 0, &p->file));
    CHECK(!AudioFileGetProperty(p->file, kAudioFilePropertyDataFormat, &size, &p->format));
    size = 4;
    CHECK(!AudioFileGetProperty(p->file, kAudioFilePropertyPacketSizeUpperBound, &size, &largest));
    size = 8;
    CHECK(!AudioFileGetProperty(p->file, kAudioFilePropertyAudioDataPacketCount, &size, &p->packets));
    CHECK(!AudioQueueNewOutput(&p->format, fill, p, NULL, NULL, 0, &p->queue));
    const BOOL coded = p->format.mFormatID != kAudioFormatLinearPCM;
    if (coded) {
        size = sizeof p->table;
        p->trims = !AudioFileGetProperty(p->file, kAudioFilePropertyPacketTableInfo, &size, &p->table);
        uint8_t cookie[256];
        size = sizeof cookie;
        const BOOL has = !AudioFileGetProperty(p->file, kAudioFilePropertyMagicCookieData, &size, cookie);
        CHECK(has == (p->format.mFormatID != kAudioFormatMPEGLayer3) && (!has || !AudioQueueSetProperty(p->queue, kAudioQueueProperty_MagicCookie, cookie, size)));
    }
    CHECK(!AudioQueueAddPropertyListener(p->queue, kAudioQueueProperty_IsRunning, changed, p));
    CHECK(!AudioQueueAddPropertyListener(p->queue, kAudioQueueProperty_ConverterError, changed, p));
    for (int i = 0; i < 3; i++) {
        AudioQueueBufferRef buffer;
        CHECK(!AudioQueueAllocateBufferWithPacketDescriptions(p->queue, at_once * largest, coded ? at_once : 0, &buffer));
        CHECK(buffer->mAudioDataBytesCapacity == at_once * largest && buffer->mPacketDescriptionCapacity == (coded ? at_once : 0));
        fill(p, p->queue, buffer);
    }
    p->given_back = 0;
}
static void closed(struct player *p) {
    CHECK(!AudioQueueDispose(p->queue, 1) && !AudioFileClose(p->file));
}
static BOOL until(double seconds, BOOL (^done)(void)) {
    const double limit = CFAbsoluteTimeGetCurrent() + seconds;
    while (!done() && CFAbsoluteTimeGetCurrent() < limit) usleep(2000);
    return done();
}
static double played(struct player *p) {
    AudioTimeStamp now;
    return AudioQueueGetCurrentTime(p->queue, NULL, &now, NULL) ? -1 : now.mSampleTime;
}
static double seconds(struct player *p) {
    const double from = CFAbsoluteTimeGetCurrent();
    CHECK(!AudioQueueStart(p->queue, NULL) && p->running == 1);
    CHECK(until(20, ^{ return (BOOL)(p->stopped == 1); }));
    return CFAbsoluteTimeGetCurrent() - from;
}

static NSString *folder;
static NSString *saved(NSString *name, NSData *file) {
    NSString *path = [folder stringByAppendingPathComponent:name];
    CHECK([file writeToFile:path atomically:NO]);
    return path;
}
static NSData *silence(uint16_t bits, uint32_t frames) { /* 16 kHz, one channel */
    const uint32_t bytes = frames * bits / 8, second = 16000u * bits / 8;
    const uint16_t frame = bits / 8;
    NSMutableData *file = [NSMutableData dataWithBytes:"RIFF\0\0\0\0WAVEfmt \x10\0\0\0\1\0\1\0\x80\x3e\0\0" length:28];
    [file appendBytes:&second length:4];
    [file appendBytes:&frame length:2];
    [file appendBytes:&bits length:2];
    [file appendBytes:"data" length:4];
    [file appendBytes:&bytes length:4];
    [file increaseLengthBy:bytes];
    return file;
}

static void refusals(void) {
    AudioQueueRef queue;
    AudioQueueBufferRef buffer;
    AudioStreamBasicDescription f = {.mSampleRate = 48000, .mFormatID = 'none', .mFramesPerPacket = 1152, .mChannelsPerFrame = 2};
    CHECK(AudioQueueNewOutput(&f, fill, NULL, NULL, NULL, 0, &queue) == 'fmt?' && !queue);
    f = (AudioStreamBasicDescription){.mSampleRate = 48000, .mFormatID = kAudioFormatMPEG4AAC, .mFramesPerPacket = 1024, .mChannelsPerFrame = 2};
    CHECK(!AudioQueueNewOutput(&f, fill, NULL, NULL, NULL, 0, &queue));
    CHECK(!AudioQueueAllocateBuffer(queue, 100, &buffer) && !buffer->mPacketDescriptions);
    CHECK(AudioQueueEnqueueBuffer(queue, buffer, 0, NULL) == kAudioQueueErr_BufferEmpty);
    buffer->mAudioDataByteSize = 100;
    CHECK(AudioQueueEnqueueBuffer(queue, buffer, 0, NULL) == -50);
    const AudioStreamPacketDescription beyond[2] = {{0, 0, 60}, {60, 0, 41}};
    CHECK(AudioQueueEnqueueBuffer(queue, buffer, 2, beyond) == -50 && !AudioQueueEnqueueBuffer(queue, buffer, 1, beyond));
    UInt32 frames;
    CHECK(!AudioQueuePrime(queue, 0, &frames) && frames == 1024);
    AudioTimeStamp now;
    CHECK(AudioQueueGetCurrentTime(queue, NULL, &now, NULL) == kAudioQueueErr_InvalidRunState);
    UInt32 size = sizeof f;
    CHECK(!AudioQueueGetProperty(queue, kAudioQueueProperty_StreamDescription, &f, &size) && f.mFormatID == kAudioFormatMPEG4AAC);
    CHECK(!AudioQueueFreeBuffer(queue, buffer));
}

static void playing(NSString *path, UInt32 at_once, double length) {
    struct player player, *p = &player;
    opened(p, path, at_once);
    const double took = seconds(p);
    CHECK(took > length - 0.02 && took < length + 0.3);
    CHECK(p->next == p->packets && p->given_back == (p->packets + at_once - 1) / at_once && !p->refused && !p->damaged);
    /* and once more */
    p->next = 0;
    p->running = p->stopped = 0;
    AudioQueueBufferRef buffer;
    CHECK(!AudioQueueAllocateBufferWithPacketDescriptions(p->queue, 100000, at_once, &buffer));
    fill(p, p->queue, buffer);
    CHECK(seconds(p) > length - 0.02 && p->next == p->packets);
    closed(p);
}
static void stopping(NSString *path) { /* one second */
    struct player player, *p = &player;
    opened(p, path, 4000);
    CHECK(!AudioQueueStart(p->queue, NULL) && until(5, ^{ return (BOOL)(played(p) > 1000); }) && played(p) < 16000);
    CHECK(!AudioQueuePause(p->queue));
    usleep(30000);
    const double at = played(p);
    const int back = p->given_back;
    usleep(300000);
    CHECK(played(p) == at && p->given_back == back && p->running == 1 && !p->stopped);
    CHECK(!AudioQueueStart(p->queue, NULL) && until(5, ^{ return (BOOL)(played(p) > at); }) && p->running == 1);

    /* Reset, it runs on without a sound. Each buffer comes back and is refused. */
    CHECK(!AudioQueueReset(p->queue) && until(5, ^{ return (BOOL)(p->given_back >= back + 3); }) && p->refused >= 2 && !p->stopped);
    usleep(30000);
    p->idle = YES;
    AudioQueueBufferRef buffer;
    CHECK(!AudioQueueAllocateBuffer(p->queue, 32000, &buffer));
    buffer->mAudioDataByteSize = 32000;
    CHECK(!AudioQueueEnqueueBuffer(p->queue, buffer, 0, NULL));
    const double from = CFAbsoluteTimeGetCurrent();
    p->given_back = 0;
    CHECK(!AudioQueueStop(p->queue, 1) && CFAbsoluteTimeGetCurrent() - from < 0.5 && p->given_back >= 1 && p->stopped == 1);
    CHECK(played(p) == -1);

    /* Paused, it still ends after what is queued. */
    p->given_back = p->running = p->stopped = 0;
    buffer->mAudioDataByteSize = 6400;
    CHECK(!AudioQueueEnqueueBuffer(p->queue, buffer, 0, NULL) && !AudioQueueStart(p->queue, NULL) && !AudioQueueStop(p->queue, 0) && !AudioQueuePause(p->queue));
    CHECK(AudioQueueEnqueueBuffer(p->queue, buffer, 0, NULL) == kAudioQueueErr_EnqueueDuringReset);
    usleep(300000);
    CHECK(!p->stopped && !AudioQueueStart(p->queue, NULL) && until(5, ^{ return (BOOL)(p->stopped == 1); }) && p->given_back == 1 && p->running == 1);

    /* Not at once, it goes when all was played, and calls nobody afterwards. */
    p->given_back = 0;
    CHECK(!AudioQueueEnqueueBuffer(p->queue, buffer, 0, NULL) && !AudioQueueStart(p->queue, NULL));
    const double then = CFAbsoluteTimeGetCurrent();
    CHECK(!AudioQueueDispose(p->queue, 0) && CFAbsoluteTimeGetCurrent() - then > 0.15 && p->given_back == 1 && p->stopped == 2);
    CHECK(!AudioFileClose(p->file));
}
static void leave(void *context, AudioQueueRef queue, AudioQueueBufferRef buffer) {
    if (++*(atomic_int *)context == 1) CHECK(!AudioQueueStop(queue, 1) && !AudioQueueDispose(queue, 1));
}
static void inside(void) { /* a queue that is stopped and disposed of by its callback */
    const AudioStreamBasicDescription f = {8000, kAudioFormatLinearPCM, kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 2, 1, 2, 1, 16, 0};
    atomic_int calls = 0, *count = &calls;
    AudioQueueRef queue;
    CHECK(!AudioQueueNewOutput(&f, leave, count, NULL, NULL, 0, &queue));
    for (int i = 0; i < 3; i++) {
        AudioQueueBufferRef buffer;
        CHECK(!AudioQueueAllocateBuffer(queue, 160, &buffer));
        buffer->mAudioDataByteSize = 160;
        CHECK(!AudioQueueEnqueueBuffer(queue, buffer, 0, NULL));
    }
    CHECK(!AudioQueueStart(queue, NULL) && until(5, ^{ return (BOOL)(*count == 3); }));
}

/* For heard.py: plays a file, or a sound of our own as AAC. */
static NSString *aac(NSString *into) {
    NSData *cookie;
    NSData *file = movie(encoded(&cookie), cookie, (struct kind){"soun", "mp4a", 1, PRIMING});
    NSMutableData *all = [NSMutableData dataWithLength:FRAMES * 8];
    for (int i = 0; i < 2 * FRAMES; i++) ((float *)all.mutableBytes)[i] = wave(i / 2, i & 1);
    folder = into;
    saved(@"wave.floats", all);
    return saved(@"wave.m4a", file);
}
static void returned(void *context, AudioQueueRef queue, AudioQueueBufferRef buffer) {
    atomic_fetch_add((atomic_int *)context, 1);
}
static int interrupted(NSString *way, NSString *resume) {
    AudioQueueRef q;
    AudioQueueBufferRef buffer;
    AudioStreamBasicDescription format = {48000, kAudioFormatLinearPCM, kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 4, 1, 4, 2, 16, 0};
    atomic_int count = 0, *back = &count;
    CHECK(!AudioQueueNewOutput(&format, returned, back, NULL, NULL, 0, &q));
    CHECK(!AudioQueueAllocateBuffer(q, 96000, &buffer));
    buffer->mAudioDataByteSize = 96000;
    memset(buffer->mAudioData, 0x20, 96000);
    CHECK(!AudioQueueEnqueueBuffer(q, buffer, 0, NULL) && !AudioQueueStart(q, NULL));
    if ([way isEqual:@"opening"]) {
        usleep(100000);
        double now = CFAbsoluteTimeGetCurrent();
        CHECK(!AudioQueueStop(q, 1) && *back == 1 && !AudioQueueDispose(q, 1));
        return CFAbsoluteTimeGetCurrent() - now > 0.3;
    }
    if ([way isEqual:@"gone"] || [way isEqual:@"drain"]) {
        CHECK(until(2, ^{ return (BOOL)(*back == 1); }));
        double now = CFAbsoluteTimeGetCurrent();
        CHECK(!AudioQueueDispose(q, 0));
        double elapsed = CFAbsoluteTimeGetCurrent() - now;
        return elapsed > 1.5 || ([way isEqual:@"drain"] && elapsed < 0.4);
    }
    AudioTimeStamp at;
    CHECK(until(5, ^{
        AudioTimeStamp t;
        return (BOOL)(!AudioQueueGetCurrentTime(q, NULL, &t, NULL) && t.mSampleTime > 0);
    }));
    usleep(200000);
    CHECK(!AudioQueueGetCurrentTime(q, NULL, &at, NULL) && at.mSampleTime < 24000 && !*back);
    double now = CFAbsoluteTimeGetCurrent();
    if ([way isEqual:@"dispose"]) {
        CHECK(!AudioQueueDispose(q, 0) && *back == 1);
        return CFAbsoluteTimeGetCurrent() - now > 1.5;
    }
    if ([way isEqual:@"reset"]) {
        CHECK(!AudioQueueReset(q) && until(1, ^{ return (BOOL)(*back == 1); }));
    } else {
        if ([way isEqual:@"restart"]) {
            CHECK(!AudioQueuePause(q) && !AudioQueueStart(q, NULL));
            CHECK(!AudioQueueStop(q, 1));
        } else CHECK(!AudioQueueStop(q, 0));
        CHECK(!AudioQueueStart(q, NULL) && *back == 1);
    }
    CHECK(CFAbsoluteTimeGetCurrent() - now < 1.5);
    memset(buffer->mAudioData, 0xe0, 96000);
    CHECK([[NSData data] writeToFile:resume atomically:NO]);
    CHECK(!AudioQueueEnqueueBuffer(q, buffer, 0, NULL));
    CHECK(until(5, ^{ return (BOOL)(*back == 2); }));
    CHECK(!AudioQueueDispose(q, 0));
    return 0;
}
/* What was not stopped is heard to its end. A callback stops the queue at once, starts it again and plays another buffer. */
static void restarts(void *context, AudioQueueRef queue, AudioQueueBufferRef buffer) {
    if (++*(atomic_int *)context != 1) return;
    CHECK(!AudioQueueStop(queue, 1) && !AudioQueueStart(queue, NULL));
    memset(buffer->mAudioData, 0xe0, buffer->mAudioDataByteSize);
    CHECK(!AudioQueueEnqueueBuffer(queue, buffer, 0, NULL));
}
static int whole(NSString *way) {
    const AudioStreamBasicDescription format = {48000, kAudioFormatLinearPCM, kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, 4, 1, 4, 2, 16, 0};
    const BOOL again = [way isEqual:@"again"];
    AudioQueueRef q;
    AudioQueueBufferRef buffer;
    atomic_int count = 0, *back = &count;
    CHECK(!AudioQueueNewOutput(&format, again ? restarts : returned, back, NULL, NULL, 0, &q) && !AudioQueueAllocateBuffer(q, 48000, &buffer));
    memset(buffer->mAudioData, 0x20, buffer->mAudioDataByteSize = 48000);
    CHECK(!AudioQueueEnqueueBuffer(q, buffer, 0, NULL) && !AudioQueueStart(q, NULL));
    if ([way isEqual:@"held"]) { /* paused on its way to the end, while the server still thinks */
        usleep(50000);
        CHECK(!AudioQueueStop(q, 0) && !AudioQueuePause(q));
        usleep(1200000);
        CHECK(!AudioQueueStart(q, NULL));
    } else CHECK(until(5, ^{ return (BOOL)(*back == (again ? 2 : 1)); }));
    CHECK(!AudioQueueDispose(q, 0) && *back == (again ? 2 : 1));
    return 0;
}
static int heard(NSString *what, NSString *way) {
    if ([@[@"slow", @"held", @"again"] containsObject:way ?: @""]) return whole(way);
    if (way && ![way isEqual:@"stuck"]) return interrupted(way, what);
    BOOL isFolder = NO;
    [NSFileManager.defaultManager fileExistsAtPath:what isDirectory:&isFolder];
    struct player player;
    opened(&player, isFolder ? aac(what) : what, isFolder ? 7 : 3333);
    if (way) { /* the speaker takes nothing after the first moment */
        CHECK(!AudioQueueStart(player.queue, NULL));
        double before = -1;
        for (int i = 0; i < 50 && (before <= 0 || played(&player) != before); i++) before = played(&player), usleep(200000);
        CHECK(played(&player) == before && !player.stopped);
        const double now = CFAbsoluteTimeGetCurrent();
        CHECK(!AudioQueueStop(player.queue, 1) && player.stopped == 1);
        closed(&player);
        return CFAbsoluteTimeGetCurrent() - now > 1.5;
    }
    seconds(&player);
    closed(&player);
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 2 && !strcmp(argv[1], "heard")) return heard(@(argv[2]), argc > 3 ? @(argv[3]) : nil);
        setenv("BITTEN_AUDIO_NULL", "1", 1);
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-queue-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSData *cookie;
        NSArray<NSData *> *packets = encoded(&cookie);
        const struct kind plain = {"soun", "mp4a", 1, PRIMING};
        refusals();
        playing(saved(@"coded", movie(packets, cookie, plain)), 5, 0.5);
        for (uint16_t bits = 8; bits <= 32; bits += 8) playing(saved(@"plain", silence(bits, 4000)), 1500, 0.25);
        stopping(saved(@"long", silence(16, 16000)));
        playing(saved(@"short", silence(8, 1600)), 1600, 0.1);
        inside();
        NSMutableArray *broken = [packets mutableCopy];
        broken[12] = [NSData dataWithBytes:"\xff\xff\xff\xff\xff\xff\xff\xff" length:8];
        struct player player;
        opened(&player, saved(@"broken", movie(broken, cookie, plain)), 5);
        CHECK(seconds(&player) > 0.48 && player.damaged == 1 && player.next == player.packets); /* it plays on */
        closed(&player);
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("audio queue ok");
    return 0;
}
