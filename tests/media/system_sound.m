/* System sounds from files of our own: how long they take, what is called when
 * they are over, and what is not. tests/loader/heard.py listens to them. */
#import <Foundation/Foundation.h>
#include <AudioToolbox/AudioToolbox.h>
#include "aac_files.h"

static NSString *folder;
static NSURL *saved(NSString *name, NSData *file) {
    NSURL *url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:name]];
    CHECK([file writeToURL:url atomically:NO]);
    return url;
}
static NSData *tone(uint32_t rate, uint32_t frames) {
    NSMutableData *file = [NSMutableData dataWithBytes:"RIFF\0\0\0\0WAVEfmt \x10\0\0\0\1\0\1\0" length:24];
    const uint32_t numbers[2] = {rate, rate * 2}, bytes = frames * 2;
    [file appendBytes:numbers length:8];
    [file appendBytes:"\2\0\x10\0data" length:8];
    [file appendBytes:&bytes length:4];
    NSMutableData *samples = [NSMutableData dataWithLength:bytes];
    for (uint32_t i = 0; i < frames; i++) ((int16_t *)samples.mutableBytes)[i] = (int16_t)(i % 100 * 100);
    [file appendData:samples];
    return file;
}
static double now(void) { return NSProcessInfo.processInfo.systemUptime; }
static BOOL until(double seconds, BOOL (^done)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!done() && limit.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    return done();
}
static SystemSoundID made(NSURL *url) {
    SystemSoundID sound = 0;
    CHECK(!AudioServicesCreateSystemSoundID((__bridge CFURLRef)url, &sound) && sound > kSystemSoundID_UserPreferredAlert);
    return sound;
}

static int calls;
static SystemSoundID called;
static NSThread *thread;
static void over(SystemSoundID sound, void *context) {
    CHECK(context == &calls);
    called = sound;
    thread = NSThread.currentThread;
    calls++;
}

static void refused(NSURL *longest) {
    SystemSoundID sound = 1;
    CHECK(AudioServicesCreateSystemSoundID((__bridge CFURLRef)[NSURL fileURLWithPath:@"/none/such.wav"], &sound) == -43 && !sound);
    CHECK(AudioServicesCreateSystemSoundID((__bridge CFURLRef)saved(@"text", [@"no sound" dataUsingEncoding:NSUTF8StringEncoding]), &sound) == 'typ?');
    CHECK(!AudioServicesDisposeSystemSoundID(made(longest)));
    CHECK(AudioServicesCreateSystemSoundID((__bridge CFURLRef)saved(@"longer.wav", tone(1000, 30001)), &sound) == kAudioServicesSystemSoundExceededMaximumDurationError);
    CHECK(AudioServicesDisposeSystemSoundID(99999));
}
static void properties(SystemSoundID sound) {
    UInt32 value = 0, size = 0;
    Boolean writable = 0;
    CHECK(!AudioServicesGetPropertyInfo(kAudioServicesPropertyIsUISound, 4, &sound, &size, &writable) && size == 4 && writable);
    CHECK(!AudioServicesGetProperty(kAudioServicesPropertyIsUISound, 4, &sound, &size, &value) && value == 1);
    CHECK(!AudioServicesSetProperty(kAudioServicesPropertyIsUISound, 4, &sound, 4, &(UInt32){0}));
    CHECK(!AudioServicesGetProperty(kAudioServicesPropertyIsUISound, 4, &sound, &size, &value) && !value);
    CHECK(!AudioServicesGetProperty(kAudioServicesPropertyCompletePlaybackIfAppDies, 4, &sound, &size, &value) && !value);
    CHECK(AudioServicesSetProperty(kAudioServicesPropertyIsUISound, 4, &sound, 2, &value) == kAudioServicesBadPropertySizeError);
    CHECK(AudioServicesGetProperty(kAudioServicesPropertyIsUISound, 2, &sound, &size, &value) == kAudioServicesBadSpecifierSizeError);
    CHECK(AudioServicesGetProperty('none', 4, &sound, &size, &value) == kAudioServicesUnsupportedPropertyError);
}
static void functions(SystemSoundID sound) { /* of 0.3 s */
    CHECK(!AudioServicesAddSystemSoundCompletion(sound, NULL, NULL, over, &calls));
    double from = now();
    AudioServicesPlaySystemSound(sound);
    CHECK(!calls && until(20, ^{ return (BOOL)(calls == 1); }) && now() - from > 0.28 && called == sound && thread.isMainThread);

    /* two at a time, each with its own end; an unknown one says nothing here */
    from = now();
    AudioServicesPlaySystemSound(sound);
    AudioServicesPlayAlertSound(sound);
    AudioServicesPlaySystemSound(99999);
    CHECK(until(20, ^{ return (BOOL)(calls == 3); }) && now() - from < 0.59);

    /* removed while it plays, or once it is over but before the loop has come to it */
    AudioServicesPlaySystemSound(sound);
    AudioServicesRemoveSystemSoundCompletion(sound);
    CHECK(!until(0.6, ^{ return (BOOL)(calls > 3); }));
    CHECK(!AudioServicesAddSystemSoundCompletion(sound, CFRunLoopGetMain(), kCFRunLoopDefaultMode, over, &calls));
    AudioServicesPlaySystemSound(sound);
    [NSThread sleepForTimeInterval:0.6];
    AudioServicesRemoveSystemSoundCompletion(sound);
    CHECK(!until(0.1, ^{ return (BOOL)(calls > 3); }));
}
static void blocks(SystemSoundID sound) {
    static int ends;
    static BOOL main;
    void (^end)(void) = ^{
        main |= NSThread.isMainThread;
        __atomic_add_fetch(&ends, 1, __ATOMIC_SEQ_CST);
    };
    const double from = now();
    AudioServicesPlaySystemSoundWithCompletion(sound, end);
    CHECK(until(20, ^{ return (BOOL)(ends == 1); }) && now() - from > 0.28 && !main);
    AudioServicesPlayAlertSoundWithCompletion(99999, end); /* there is no such sound, and it is over */
    CHECK(until(20, ^{ return (BOOL)(ends == 2); }));
    AudioServicesPlaySystemSoundWithCompletion(kSystemSoundID_UserPreferredAlert, end);
    CHECK(until(20, ^{ return (BOOL)(ends == 3); }));
    AudioServicesPlaySystemSoundWithCompletion(sound, NULL);

    /* Disposed of, it stops: the block is told, the function is not. */
    SystemSoundID longest = made([NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"longest.wav"]]);
    CHECK(!AudioServicesAddSystemSoundCompletion(longest, NULL, NULL, over, &calls));
    const int before = calls;
    AudioServicesPlaySystemSoundWithCompletion(longest, end);
    until(0.1, ^{ return NO; });
    CHECK(ends == 3 && !AudioServicesDisposeSystemSoundID(longest));
    CHECK(until(5, ^{ return (BOOL)(ends == 4); }) && calls == before && AudioServicesDisposeSystemSoundID(longest));
}

/* For heard.py: plays a file, a sound of our own as AAC, or without either the alert. */
static int heard(NSString *what) {
    SystemSoundID sound = kSystemSoundID_UserPreferredAlert;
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
    if (what) sound = made([NSURL fileURLWithPath:what]);
    CHECK(!AudioServicesAddSystemSoundCompletion(sound, NULL, NULL, over, &calls));
    AudioServicesPlaySystemSound(sound);
    return !until(20, ^{ return (BOOL)(calls == 1); });
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1 && !strcmp(argv[1], "heard")) return heard(argc > 2 ? @(argv[2]) : nil);
        setenv("BITTEN_AUDIO_NULL", "1", 1);
        folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-sounds-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        SystemSoundID sound = made(saved(@"short.wav", tone(16000, 4800)));
        refused(saved(@"longest.wav", tone(1000, 30000)));
        properties(sound);
        functions(sound);
        blocks(sound);
        CHECK(!AudioServicesDisposeSystemSoundID(sound));
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("system sounds ok");
    return 0;
}
