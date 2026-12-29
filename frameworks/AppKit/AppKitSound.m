/* NSSound, NSBeep and haptic feedback. A sound is played by an AVAudioPlayer;
 * AVFAudio is loaded with the first one. */
#import <AVFAudio/AVFAudio.h>
#import <AppKit/AppKit.h>
#include <AudioToolbox/AudioToolbox.h>
#include <dlfcn.h>
#include <math.h>
#include <string.h>

extern const void *bitten_alert_sound(UInt32 *size); /* system_sound.c: a WAVE file that stays */

void NSBeep(void) { AudioServicesPlayAlertSound(kSystemSoundID_UserPreferredAlert); }

static AVAudioPlayer *new_player(NSData *data, NSURL *url) {
    static Class player;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/Frameworks/AVFAudio.framework/Versions/A/AVFAudio", RTLD_LAZY);
        player = NSClassFromString(@"AVAudioPlayer");
    });
    return data ? [[player alloc] initWithData:data error:NULL] : [[player alloc] initWithContentsOfURL:url error:NULL];
}
/* Whether a Mac takes this for sound, though nothing here can decode it:
 * FLAC, AU, RF64, and what WAVE, AIFF, CAF and MPEG-4 files may have in them. */
static BOOL is_sound(NSData *data) {
    const uint8_t *b = data.bytes;
    if (data.length < 12) return NO;
    if (!memcmp(b, "FORM", 4)) return !memcmp(b + 8, "AIF", 3);
    if (!memcmp(b, "RIFF", 4) || !memcmp(b, "RF64", 4)) return !memcmp(b + 8, "WAVE", 4);
    if (!memcmp(b + 4, "ftyp", 4)) return YES;
    return !memcmp(b, "caff", 4) || !memcmp(b, "fLaC", 4) || !memcmp(b, ".snd", 4) || !memcmp(b, "ID3", 3) || (b[0] == 0xff && (b[1] & 0xe0) == 0xe0);
}

/* The names of the sounds that come with macOS. Its files are not here: each
 * is the alert, unless there is a file of that name. */
static BOOL is_system_name(NSString *name) {
    return [@[ @"Basso", @"Blow", @"Bottle", @"Frog", @"Funk", @"Glass", @"Hero", @"Morse", @"Ping", @"Pop", @"Purr", @"Sosumi", @"Submarine", @"Tink" ]
        containsObject:name];
}
/* Those that can be played come first, for sounds that are there twice. */
static NSString *file_named(NSString *name, NSString * (^find)(NSString *name, NSString *extension)) {
    NSString *path = name.pathExtension.length ? find(name, nil) : nil;
    if (path || !name.length) return path;
    for (NSString *extension in @[ @"wav", @"wave", @"m4a", @"mp4", @"aac", @"adts", @"aiff", @"aif", @"aifc", @"caf", @"mp3", @"au", @"snd" ])
        if ((path = find(name, extension))) return path;
    return nil;
}
static NSString *library_sound(NSString *name) {
    for (NSString *folder in @[ [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Sounds"], @"/Library/Sounds", @"/Network/Library/Sounds", @"/System/Library/Sounds" ]) {
        NSString *path = file_named(name, ^NSString *(NSString *file, NSString *extension) {
            NSString *at = [folder stringByAppendingPathComponent:extension ? [file stringByAppendingPathExtension:extension] : file];
            return [NSFileManager.defaultManager fileExistsAtPath:at] ? at : nil;
        });
        if (path) return path;
    }
    return nil;
}
@implementation NSBundle (NSBundleSoundExtensions)
- (NSString *)pathForSoundResource:(NSSoundName)name {
    return file_named(name, ^NSString *(NSString *file, NSString *extension) { return [self pathForResource:file ofType:extension]; });
}
@end

@interface NSSound () <AVAudioPlayerDelegate>
@end
@implementation NSSound {
    NSString *_name;
    BOOL _found;   /* by its name, which is all that is archived */
    NSURL *_url;   /* or this, when it is there by reference */
    NSData *_data;
    AVAudioPlayer *_player; /* nil for sound that cannot be decoded */
    BOOL _paused;
}
static NSMutableDictionary<NSString *, NSSound *> *named; /* with the class locked */

+ (instancetype)soundNamed:(NSSoundName)name {
    if (!name.length) return nil;
    @synchronized(NSSound.class) {
        NSSound *sound = named[name];
        if (sound) return sound;
        NSString *path = [NSBundle.mainBundle pathForSoundResource:name] ?: library_sound(name);
        UInt32 size;
        const void *alert = bitten_alert_sound(&size);
        if (path) sound = [[self alloc] initWithContentsOfFile:path byReference:YES];
        else if (is_system_name(name)) sound = [[self alloc] initWithData:[NSData dataWithBytes:alert length:size]];
        if (![sound setName:name]) return nil;
        sound->_found = YES;
        return sound;
    }
}
- (instancetype)initWithData:(NSData *)data url:(NSURL *)url {
    if ((!data && !url) || !(self = [super init])) return nil;
    _data = [data copy];
    _url = [url copy];
    _volume = 1;
    _player = new_player(_data, _url);
    _player.delegate = self;
    return _player || is_sound(_data ?: [NSData dataWithContentsOfURL:_url]) ? self : nil;
}
- (instancetype)initWithData:(NSData *)data { return [self initWithData:data url:nil]; }
- (instancetype)initWithContentsOfURL:(NSURL *)url byReference:(BOOL)byRef {
    return url && !byRef ? [self initWithData:[NSData dataWithContentsOfURL:url]] : [self initWithData:nil url:url];
}
- (instancetype)initWithContentsOfFile:(NSString *)path byReference:(BOOL)byRef {
    return [self initWithContentsOfURL:path ? [NSURL fileURLWithPath:path] : nil byReference:byRef];
}
- (id)copyWithZone:(NSZone *)zone {
    NSSound *copy = [[self.class alloc] initWithData:_data url:_url];
    copy.volume = _volume;
    copy.loops = _loops;
    copy.playbackDeviceIdentifier = self.playbackDeviceIdentifier;
    return copy;
}

- (NSSoundName)name { return _name; }
- (BOOL)setName:(NSSoundName)name {
    @synchronized(NSSound.class) {
        NSSound *other = name ? named[name] : nil;
        if (other && other != self) return NO;
        if (_name) [named removeObjectForKey:_name];
        _name = [name copy];
        _found = NO;
        if (!named) named = [NSMutableDictionary dictionary];
        if (_name) named[_name] = self;
        return YES;
    }
}

/* ---- playing ---- */

- (BOOL)play {
    if (_player.playing) return NO;
    _paused = NO;
    return [_player play];
}
- (BOOL)pause {
    if (!_player.playing) return NO;
    [_player pause];
    return _paused = YES;
}
- (BOOL)resume { return _paused && [self play]; }
/* The next play is from the start. */
- (BOOL)stop {
    if (!_player.playing && !_paused) return NO;
    _paused = NO;
    [_player stop];
    _player.currentTime = 0;
    if (NSThread.isMainThread) [self _bn_finished:NO];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self _bn_finished:NO]; });
    return YES;
}
- (void)_bn_finished:(BOOL)whole {
    id<NSSoundDelegate> delegate = _delegate;
    if ([delegate respondsToSelector:@selector(sound:didFinishPlaying:)]) [delegate sound:self didFinishPlaying:whole];
}
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)whole { [self _bn_finished:whole]; }
- (BOOL)isPlaying { return _player.playing; }
- (NSTimeInterval)duration { return _player.duration; }
- (NSTimeInterval)currentTime { return _player.currentTime; }
- (void)setCurrentTime:(NSTimeInterval)time { _player.currentTime = time; }
- (void)setVolume:(float)volume { _player.volume = _volume = fminf(fmaxf(volume, 0), 1); }
- (void)setLoops:(BOOL)loops {
    _loops = loops;
    _player.numberOfLoops = loops ? -1 : 0;
}
- (NSSoundPlaybackDeviceIdentifier)playbackDeviceIdentifier { return _player.currentDevice; }
- (void)setPlaybackDeviceIdentifier:(NSSoundPlaybackDeviceIdentifier)identifier { _player.currentDevice = identifier; }

/* ---- pasteboards and archives ---- */

+ (NSArray<NSString *> *)soundUnfilteredTypes {
    return @[ @"com.microsoft.waveform-audio", @"public.aiff-audio", @"public.aifc-audio", @"com.apple.coreaudio-format", @"com.apple.m4a-audio", @"public.mpeg-4-audio", @"public.aac-audio", @"public.mp3" ];
}
+ (NSArray<NSPasteboardType> *)readableTypesForPasteboard:(NSPasteboard *)board { return [@[ NSPasteboardTypeSound ] arrayByAddingObjectsFromArray:self.soundUnfilteredTypes]; }
+ (BOOL)canInitWithPasteboard:(NSPasteboard *)board { return [board availableTypeFromArray:[self readableTypesForPasteboard:board]] != nil; }
- (instancetype)initWithPasteboard:(NSPasteboard *)board {
    NSString *type = [board availableTypeFromArray:[self.class readableTypesForPasteboard:board]];
    return [self initWithData:type ? [board dataForType:type] : nil];
}
- (instancetype)initWithPasteboardPropertyList:(id)list ofType:(NSPasteboardType)type { return [self initWithData:[list isKindOfClass:NSData.class] ? list : nil]; }
- (NSArray<NSPasteboardType> *)writableTypesForPasteboard:(NSPasteboard *)board { return @[ NSPasteboardTypeSound ]; }
- (id)pasteboardPropertyListForType:(NSPasteboardType)type { return _data ?: [NSData dataWithContentsOfURL:_url]; }
- (void)writeToPasteboard:(NSPasteboard *)board {
    [board declareTypes:@[ NSPasteboardTypeSound ] owner:nil];
    [board setData:[self pasteboardPropertyListForType:NSPasteboardTypeSound] forType:NSPasteboardTypeSound];
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    if (_found) [coder encodeObject:_name forKey:@"NSName"];
    else if (_url) [coder encodeObject:_url forKey:@"NSURL"];
    else [coder encodeObject:_data forKey:@"NSData"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *name = [coder decodeObjectOfClass:NSString.class forKey:@"NSName"];
    if (name) return [NSSound soundNamed:name];
    return [self initWithData:[coder decodeObjectOfClass:NSData.class forKey:@"NSData"] url:[coder decodeObjectOfClass:NSURL.class forKey:@"NSURL"]];
}
@end

@interface BNHapticPerformer : NSObject <NSHapticFeedbackPerformer>
@end
@implementation BNHapticPerformer
- (void)performFeedbackPattern:(NSHapticFeedbackPattern)pattern performanceTime:(NSHapticFeedbackPerformanceTime)time {}
@end
@implementation NSHapticFeedbackManager
+ (id<NSHapticFeedbackPerformer>)defaultPerformer {
    static BNHapticPerformer *p;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ p = [BNHapticPerformer new]; });
    return p;
}
@end
