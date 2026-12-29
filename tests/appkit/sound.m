/* NSSound with files of our own, in a program that links AppKit alone: names,
 * playing and what the delegate hears of it, copies and archives.
 * tests/loader/heard.py listens to the rest. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); exit(1); } } while (0)

static BOOL until(double seconds, BOOL (^done)(void)) {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!done() && limit.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    return done();
}
static double now(void) { return NSProcessInfo.processInfo.systemUptime; }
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

@interface Listener : NSObject <NSSoundDelegate>
@property int ends, whole;
@property (weak) NSSound *last;
@end
@implementation Listener
- (void)sound:(NSSound *)sound didFinishPlaying:(BOOL)flag {
    CHECK(NSThread.isMainThread && !sound.playing);
    self.ends++;
    self.whole += flag;
    self.last = sound;
}
@end

static void made(NSData *file, NSString *path) {
    CHECK(![[NSSound alloc] initWithContentsOfFile:@"/none/such.wav" byReference:YES] && ![[NSSound alloc] initWithContentsOfFile:@"/none/such.wav" byReference:NO]);
    CHECK(![[NSSound alloc] initWithData:[@"this is no sound" dataUsingEncoding:NSUTF8StringEncoding]] && ![[NSSound alloc] initWithData:[NSData data]]);
    CHECK([[NSSound alloc] initWithData:file].duration == 0.3 && [[NSSound alloc] initWithContentsOfFile:path byReference:YES].duration == 0.3);
    /* What only a Mac can decode is a sound, which says that it does not play. */
    NSSound *other = [[NSSound alloc] initWithData:[NSData dataWithBytes:"FORM\0\0\0\4AIFFCOMM" length:16]];
    CHECK(other && ![other play] && !other.playing && !other.duration && ![other pause] && ![other stop]);

    NSSound *sound = [[NSSound alloc] initWithContentsOfFile:path byReference:YES], *copy;
    CHECK(sound.volume == 1 && !sound.loops && !sound.currentTime && !sound.name && !sound.playbackDeviceIdentifier);
    sound.volume = 0.5f;
    sound.loops = YES;
    sound.currentTime = 0.1;
    copy = [sound copy];
    CHECK(copy != sound && copy.volume == 0.5f && copy.loops && !copy.currentTime && copy.duration == 0.3);
    sound.volume = 7;
    CHECK(sound.volume == 1 && copy.volume == 0.5f);
    for (int byRef = 0; byRef < 2; byRef++) {
        sound = [[NSSound alloc] initWithContentsOfFile:path byReference:byRef];
        NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:sound requiringSecureCoding:YES error:NULL];
        CHECK(archive && (archive.length < file.length) == byRef);
        CHECK([[NSKeyedUnarchiver unarchivedObjectOfClass:NSSound.class fromData:archive error:NULL] duration] == 0.3);
    }
    NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
    CHECK(![NSSound canInitWithPasteboard:board]);
    [sound writeToPasteboard:board];
    CHECK([NSSound canInitWithPasteboard:board] && [[NSSound alloc] initWithPasteboard:board].duration == 0.3);
    [board clearContents];
    CHECK([board writeObjects:@[ sound ]] && [[NSSound alloc] initWithPasteboard:board].duration == 0.3);
    CHECK([NSSound.soundUnfilteredTypes containsObject:@"com.microsoft.waveform-audio"] && [NSSound.soundUnfilteredTypes containsObject:@"public.aiff-audio"] && [NSSound.soundUnfilteredTypes containsObject:@"public.mp3"]);
}

static void names(NSData *file, NSString *folder) {
    NSString *sounds = [folder stringByAppendingPathComponent:@"Library/Sounds"];
    CHECK([NSFileManager.defaultManager createDirectoryAtPath:sounds withIntermediateDirectories:YES attributes:nil error:NULL]);
    CHECK(![NSSound soundNamed:@"Ours"] && ![NSSound soundNamed:@""]);
    CHECK([file writeToFile:[sounds stringByAppendingPathComponent:@"Ours.wav"] atomically:NO]);
    NSSound *ours = [NSSound soundNamed:@"Ours"];
    CHECK(ours.duration == 0.3 && [ours.name isEqual:@"Ours"] && [NSSound soundNamed:@"Ours"] == ours && [NSSound soundNamed:@"Ours.wav"].duration == 0.3);
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:ours requiringSecureCoding:YES error:NULL];
    CHECK([NSKeyedUnarchiver unarchivedObjectOfClass:NSSound.class fromData:archive error:NULL] == ours);

    NSSound *sound = [[NSSound alloc] initWithData:file];
    CHECK(![sound setName:@"Ours"] && !sound.name && [sound setName:@"Mine"] && [NSSound soundNamed:@"Mine"] == sound);
    CHECK([sound setName:@"Other"] && ![NSSound soundNamed:@"Mine"] && [NSSound soundNamed:@"Other"] == sound && [sound setName:nil] && ![NSSound soundNamed:@"Other"]);
    /* An AIFF file, as most that come with programs are: 0.25 s of one channel at 8000 Hz. */
    NSMutableData *other = [NSMutableData dataWithBytes:"FORM\0\0\x07\376AIFFCOMM\0\0\0\x12\0\1\0\0\x07\xd0\0\x08\x40\x0b\xfa\0\0\0\0\0\0\0SSND\0\0\x07\xd8\0\0\0\0\0\0\0\0" length:54];
    [other increaseLengthBy:2000];
    CHECK([other writeToFile:[sounds stringByAppendingPathComponent:@"Theirs.aiff"] atomically:NO] && [NSSound soundNamed:@"Theirs"].duration == 0.25);
    /* The names that every Mac has, though not its files. */
    CHECK([NSSound soundNamed:@"Glass"].duration > 0.1 && [NSSound soundNamed:@"Glass"] == [NSSound soundNamed:@"Glass"]);
}

static void plays(NSData *file) { /* 0.3 s */
    Listener *listener = [Listener new];
    NSSound *sound = [[NSSound alloc] initWithData:file];
    sound.delegate = listener;
    CHECK(![sound pause] && ![sound resume] && ![sound stop] && !listener.ends);
    double from = now();
    CHECK([sound play] && sound.playing && ![sound play] && ![sound resume]);
    CHECK(until(20, ^{ return (BOOL)(listener.ends == 1); }) && listener.whole == 1 && listener.last == sound && now() - from > 0.28 && !sound.currentTime);

    CHECK([sound play] && until(5, ^{ return (BOOL)(sound.currentTime > 0.1); }) && [sound pause] && ![sound pause] && !sound.playing);
    const double at = sound.currentTime;
    CHECK(!until(0.4, ^{ return (BOOL)(listener.ends > 1); }) && sound.currentTime == at && at < 0.3);
    CHECK([sound resume] && sound.playing && ![sound resume] && until(20, ^{ return (BOOL)(listener.ends == 2); }) && listener.whole == 2);

    /* Stopped, it says so at once, and starts over. */
    CHECK([sound play] && until(5, ^{ return (BOOL)(sound.currentTime > 0.1); }) && [sound stop]);
    CHECK(listener.ends == 3 && listener.whole == 2 && !sound.playing && !sound.currentTime && ![sound stop] && ![sound resume]);
    CHECK([sound play] && [sound pause] && [sound stop] && listener.ends == 4);
    CHECK(!until(0.4, ^{ return (BOOL)(listener.ends > 4); }));

    /* A loop ends when it is told to. */
    sound.loops = YES;
    from = now();
    CHECK([sound play] && !until(0.8, ^{ return (BOOL)(listener.ends > 4); }) && sound.playing);
    sound.loops = NO;
    CHECK(until(20, ^{ return (BOOL)(listener.ends == 5); }) && listener.whole == 3);

    /* It is over without a run loop too. */
    CHECK([sound play]);
    for (int i = 0; i < 2000 && sound.playing; i++) usleep(10000);
    CHECK(!sound.playing && listener.ends == 5 && until(5, ^{ return (BOOL)(listener.ends == 6); }));

    /* Let go of, it stops and says nothing. One that has a name is kept. */
    __weak NSSound *gone = sound;
    @autoreleasepool {
        [sound play];
        sound = nil;
    }
    CHECK(!gone && !until(0.4, ^{ return (BOOL)(listener.ends > 6); }));
    @autoreleasepool {
        [NSSound soundNamed:@"Ours"].delegate = listener;
        [[NSSound soundNamed:@"Ours"] play];
    }
    CHECK(until(20, ^{ return (BOOL)(listener.ends == 7); }) && listener.whole == 5);
    NSBeep();
}

/* For heard.py: plays a file in one of several ways. */
static int heard(NSString *path, NSString *way) {
    Listener *listener = [Listener new];
    NSSound *sound = [[NSSound alloc] initWithContentsOfFile:path byReference:YES];
    sound.delegate = listener;
    if ([way isEqual:@"twice"]) sound.loops = YES;
    if ([way isEqual:@"half"]) sound.volume = 0.5f;
    if ([way isEqual:@"later"]) sound.currentTime = 0.25;
    [sound play];
    if ([way isEqual:@"twice"]) {
        until(5, ^{ return (BOOL)(sound.currentTime > 0.3); });
        until(5, ^{ return (BOOL)(sound.currentTime < 0.2); });
        sound.loops = NO;
    }
    if ([way isEqual:@"paused"]) {
        until(5, ^{ return (BOOL)(sound.currentTime > 0.1); });
        [sound pause];
        until(0.2, ^{ return NO; });
        [sound resume];
    }
    return !until(20, ^{ return (BOOL)(listener.whole == 1); });
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 2 && !strcmp(argv[1], "heard")) return heard(@(argv[2]), argc > 3 ? @(argv[3]) : nil);
        setenv("BITTEN_AUDIO_NULL", "1", 1);
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-sound-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        setenv("HOME", folder.fileSystemRepresentation, 1);
        setenv("CFFIXED_USER_HOME", folder.fileSystemRepresentation, 1);
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSData *file = tone(16000, 4800);
        NSString *path = [folder stringByAppendingPathComponent:@"tone.wav"];
        CHECK([file writeToFile:path atomically:NO]);
        made(file, path);
        names(file, folder);
        plays(file);
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("sound ok");
    return 0;
}
