/* AVAudioPlayer: a file of sound, or one in memory, decoded by ExtAudioFile as
 * an output unit asks for it. The unit runs at the file's rate, so that what
 * is heard at the usual speed is the file's own samples. */
#import <AVFAudio/AVFAudio.h>
#include <AudioToolbox/AudioToolbox.h>
#include <dispatch/dispatch.h>
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

typedef struct BNUnit *AudioUnit;
struct component { UInt32 type, subtype, maker, flags, mask; };
struct address { UInt32 selector, scope, element; };
struct callback { OSStatus (*call)(void *, UInt32 *, const AudioTimeStamp *, UInt32 bus, UInt32 frames, AudioBufferList *); void *context; };
extern void *AudioComponentFindNext(void *, const struct component *);
extern OSStatus AudioComponentInstanceNew(void *, AudioUnit *), AudioComponentInstanceDispose(AudioUnit);
extern OSStatus AudioUnitSetProperty(AudioUnit, UInt32 property, UInt32 scope, UInt32 element, const void *, UInt32 size);
extern OSStatus AudioUnitInitialize(AudioUnit), AudioOutputUnitStart(AudioUnit);
extern OSStatus AudioObjectGetPropertyData(UInt32 object, const struct address *, UInt32, const void *, UInt32 *size, void *);
extern UInt64 AudioGetCurrentHostTime(void);

@interface AVAudioChannelLayout ()
- (NSArray<NSNumber *> *)_bn_labels;
@end

enum { HELD = 1024, SILENT = -160 };
struct meter { float peak; double squares; };

/* ---- the sound, as it is played: the output's thread has it too ------------------- */

@interface BNSound : NSObject {
@package
    pthread_mutex_t lock;
    NSData *data;
    AudioFileID file;
    ExtAudioFileRef reader;
    AVAudioFormat *format;
    int64_t frames;
    UInt32 channels;
    float (*gains)[2];      /* of each channel, in the left and the right */
    float *held;            /* some frames, from `first` on */
    int64_t first;
    UInt32 count;
    OSStatus error;
    double at, speed;       /* the next frame, and how far on the one after it is */
    NSInteger loops, looped;
    float volume, target, step, pan;
    struct meter *meters;
    UInt32 metered;
    NSUInteger turn;        /* of outputs: only the last one plays */
}
@end
static OSStatus lend(void *context, int64_t at, UInt32 asked, void *to, UInt32 *got) {
    NSData *data = ((__bridge BNSound *)context)->data;
    *got = at < (int64_t)data.length ? (UInt32)MIN(asked, data.length - (NSUInteger)at) : 0;
    memcpy(to, (const uint8_t *)data.bytes + at, *got);
    return 0;
}
static int64_t size_of(void *context) { return (int64_t)((__bridge BNSound *)context)->data.length; }
/* Every channel into two: the middle and the sides go in at half their power. */
static void mix(BNSound *s) {
    enum { L = 1, R, C, LFE, Ls, Rs, Lc, Rc, Cs, Lsd, Rsd, Rls = 33, Rrs, Mono = 42 };
    NSArray<NSNumber *> *labels = s->format.channelLayout._bn_labels;
    const float half = (float)M_SQRT1_2;
    for (UInt32 c = 0; c < s->channels; c++) {
        const int label = labels.count == s->channels ? labels[c].intValue : c < 2 ? (int)c + 1 : 0;
        float *g = s->gains[c];
        if (s->channels == 1) g[0] = g[1] = 1;
        else if (label == L || label == R) g[label == R] = 1;
        else if (label == C || label == Mono) g[0] = g[1] = half;
        else if (label == Cs) g[0] = g[1] = 0.5f;
        else if (label == Ls || label == Lc || label == Lsd || label == Rls) g[0] = half;
        else if (label == Rs || label == Rc || label == Rsd || label == Rrs) g[1] = half;
    }
}
@implementation BNSound
- (OSStatus)open:(NSURL *)url {
    pthread_mutex_init(&lock, NULL);
    volume = target = 1;
    speed = 1;
    OSStatus status = data ? AudioFileOpenWithCallbacks((__bridge void *)self, lend, NULL, size_of, NULL, 0, &file)
                           : AudioFileOpenURL((__bridge CFURLRef)url, kAudioFileReadPermission, 0, &file);
    if (!status) status = ExtAudioFileWrapAudioFileID(file, false, &reader);
    if (status) return status;
    AudioStreamBasicDescription f;
    AudioChannelLayout layout;
    UInt32 size = sizeof f, length = sizeof frames, room = sizeof layout;
    ExtAudioFileGetProperty(reader, kExtAudioFileProperty_FileDataFormat, &size, &f);
    ExtAudioFileGetProperty(reader, kExtAudioFileProperty_FileLengthFrames, &length, &frames);
    BOOL named = !ExtAudioFileGetProperty(reader, kExtAudioFileProperty_FileChannelLayout, &room, &layout);
    format = [[AVAudioFormat alloc] initWithStreamDescription:&f channelLayout:named ? [AVAudioChannelLayout layoutWithLayout:&layout] : nil];
    channels = f.mChannelsPerFrame;
    held = malloc((HELD + 1) * channels * sizeof *held);
    gains = calloc(channels, sizeof *gains);
    meters = calloc(channels, sizeof *meters);
    mix(self);
    const AudioStreamBasicDescription plain = {f.mSampleRate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, channels * 4, 1, channels * 4, channels, 32, 0};
    return ExtAudioFileSetProperty(reader, kExtAudioFileProperty_ClientDataFormat, sizeof plain, &plain);
}
- (void)dealloc {
    if (reader) ExtAudioFileDispose(reader);
    if (file) AudioFileClose(file);
    free(held);
    free(gains);
    free(meters);
    pthread_mutex_destroy(&lock);
}
@end
/* A frame of the file, or NULL after its end or its damage. The one before
 * those that were read last stays, for speeds that come back to it. */
static const float *frame_at(BNSound *s, int64_t frame) {
    const UInt32 size = s->channels * sizeof(float);
    if (frame < s->first || frame >= s->first + s->count) {
        const BOOL on = s->count && frame == s->first + s->count;
        if (on) memmove(s->held, s->held + (s->count - 1) * s->channels, size);
        else if (ExtAudioFileSeek(s->reader, frame)) return NULL;
        UInt32 n = HELD;
        AudioBufferList list = {1, {{s->channels, HELD * size, s->held + on * s->channels}}};
        const OSStatus status = ExtAudioFileRead(s->reader, &n, &list);
        s->first = frame - on;
        s->count = n + on;
        if (status) s->error = status;
        if (!n) return NULL;
    }
    return s->held + (frame - s->first) * s->channels;
}
/* The next frame that is heard; NO when there is none. */
static BOOL next_frame(BNSound *s, float *out) {
    while (s->at >= (double)s->frames) {
        if (!s->frames || (s->loops >= 0 && s->looped >= s->loops)) return NO;
        s->looped++;
        s->at -= (double)s->frames;
    }
    const int64_t i = (int64_t)s->at;
    const float part = (float)(s->at - (double)i), *a = frame_at(s, i), *b;
    if (!a) return NO;
    float sides[2] = {0, 0};
    for (int turn = 0; turn < (part > 0 ? 2 : 1); turn++) {
        if (turn && (i + 1 >= s->frames || !(b = frame_at(s, i + 1)))) b = NULL;
        const float *from = turn ? b : a, share = !part ? 1 : turn ? part : 1 - part;
        if (!from) from = s->held + (s->count - 1) * s->channels; /* the last there is */
        for (UInt32 c = 0; c < s->channels; c++) {
            const float v = from[c];
            sides[0] += v * s->gains[c][0] * share;
            sides[1] += v * s->gains[c][1] * share;
            if (turn) continue;
            if (fabsf(v) > s->meters[c].peak) s->meters[c].peak = fabsf(v);
            s->meters[c].squares += v * v;
        }
    }
    s->metered++;
    if (s->step) {
        s->volume += s->step;
        if (s->step > 0 ? s->volume >= s->target : s->volume <= s->target) {
            s->volume = s->target;
            s->step = 0;
        }
    }
    out[0] = sides[0] * s->volume * fminf(1, 1 - s->pan);
    out[1] = sides[1] * s->volume * fminf(1, 1 + s->pan);
    s->at += s->speed;
    return YES;
}

/* ---- an output, from one start to the stop after it -------------------------------- */

@interface AVAudioPlayer ()
- (void)_bn_over:(NSUInteger)turn;
@end
@interface BNPlayerOutput : NSObject {
@package
    BNSound *sound;
    __weak AVAudioPlayer *player;
    NSUInteger turn;
    double starts;   /* in seconds of the host's clock, or 0 for at once */
    int64_t waits;   /* frames until then */
    BOOL over;
    AudioUnit unit;
}
@end
@implementation BNPlayerOutput
/* Stops when what the device has yet to play is played. */
- (void)close {
    AudioUnit was;
    @synchronized(self) {
        was = unit;
        unit = NULL;
    }
    if (was) AudioComponentInstanceDispose(was);
}
- (void)closeLater { dispatch_async(dispatch_get_global_queue(0, 0), ^{ [self close]; }); }
- (void)end {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        [self close];
        dispatch_async(dispatch_get_main_queue(), ^{ [self->player _bn_over:self->turn]; });
    });
}
@end
static OSStatus play(void *context, UInt32 *flags, const AudioTimeStamp *when, UInt32 bus, UInt32 frames, AudioBufferList *out) {
    BNPlayerOutput *o = (__bridge BNPlayerOutput *)context;
    BNSound *s = o->sound;
    float *to = out->mBuffers[0].mData;
    memset(to, 0, out->mBuffers[0].mDataByteSize);
    pthread_mutex_lock(&s->lock);
    if (o->turn == s->turn && !o->over) {
        if (o->starts) o->waits = llrint((o->starts - (double)when->mHostTime / 1e9) * s->format.sampleRate);
        o->starts = 0;
        UInt32 i = o->waits <= 0 ? 0 : o->waits < frames ? (UInt32)o->waits : frames;
        o->waits -= i;
        while (i < frames && next_frame(s, to + 2 * i)) i++;
        if (i < frames) {
            o->over = YES;
            [o end];
        }
    }
    pthread_mutex_unlock(&s->lock);
    return 0;
}

/* ---- the player ---------------------------------------------------------------------- */

@implementation AVAudioPlayer {
    BNSound *_sound;
    BNPlayerOutput *_output; /* while it plays */
    NSData *_meters;         /* as of the last update */
}
- (instancetype)initWithContentsOfURL:(NSURL *)url error:(NSError **)error { return [self initWithURL:url data:nil error:error]; }
- (instancetype)initWithContentsOfURL:(NSURL *)url fileTypeHint:(NSString *)hint error:(NSError **)error { return [self initWithURL:url data:nil error:error]; }
- (instancetype)initWithData:(NSData *)data error:(NSError **)error { return [self initWithURL:nil data:data ?: [NSData data] error:error]; }
- (instancetype)initWithData:(NSData *)data fileTypeHint:(NSString *)hint error:(NSError **)error { return [self initWithData:data error:error]; }
- (instancetype)initWithURL:(NSURL *)url data:(NSData *)data error:(NSError **)error {
    if (!(self = [super init])) return nil;
    _sound = [BNSound new];
    _url = url;
    _data = _sound->data = [data copy];
    _rate = 1;
    const OSStatus status = [_sound open:url];
    if (!status) return self;
    if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil];
    return nil;
}
- (void)dealloc { [self pause]; }

- (BOOL)_bn_startAt:(double)time {
    const struct component any = {'auou', 'ahal', 'appl', 0, 0};
    const AudioStreamBasicDescription stereo = {_sound->format.sampleRate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0};
    BNPlayerOutput *o = [BNPlayerOutput new];
    const struct callback render = {play, (__bridge void *)o};
    void *component = AudioComponentFindNext(NULL, &any);
    if (!component || AudioComponentInstanceNew(component, &o->unit)) return NO;
    o->sound = _sound;
    o->player = self;
    o->starts = time;
    pthread_mutex_lock(&_sound->lock);
    o->turn = ++_sound->turn;
    _sound->error = 0;
    pthread_mutex_unlock(&_sound->lock);
    AudioUnitSetProperty(o->unit, 8 /* stream format */, 1, 0, &stereo, sizeof stereo);
    AudioUnitSetProperty(o->unit, 23 /* render callback */, 1, 0, &render, sizeof render);
    if (AudioUnitInitialize(o->unit) || AudioOutputUnitStart(o->unit)) {
        [o close];
        return NO;
    }
    _output = o;
    return YES;
}
- (BOOL)prepareToPlay {
    pthread_mutex_lock(&_sound->lock);
    if (_sound->at < (double)_sound->frames) frame_at(_sound, (int64_t)_sound->at);
    const BOOL good = !_sound->error;
    pthread_mutex_unlock(&_sound->lock);
    return good;
}
- (BOOL)play {
    @synchronized(self) { return _output || [self _bn_startAt:0]; }
}
- (BOOL)playAtTime:(NSTimeInterval)time {
    @synchronized(self) { return _output || [self _bn_startAt:time]; }
}
- (void)pause {
    @synchronized(self) {
        if (!_output) return;
        pthread_mutex_lock(&_sound->lock);
        _sound->turn++;
        pthread_mutex_unlock(&_sound->lock);
        [_output closeLater];
        _output = nil;
    }
}
/* The sound stays where it is, as on a Mac. */
- (void)stop {
    [self pause];
    pthread_mutex_lock(&_sound->lock);
    _sound->looped = 0;
    pthread_mutex_unlock(&_sound->lock);
}
- (void)_bn_over:(NSUInteger)turn {
    OSStatus status;
    @synchronized(self) {
        if (!_output || _output->turn != turn) return;
        _output = nil;
        pthread_mutex_lock(&_sound->lock);
        status = _sound->error;
        _sound->at = 0;
        _sound->looped = 0;
        pthread_mutex_unlock(&_sound->lock);
    }
    id<AVAudioPlayerDelegate> delegate = self.delegate;
    if (status && [delegate respondsToSelector:@selector(audioPlayerDecodeErrorDidOccur:error:)])
        [delegate audioPlayerDecodeErrorDidOccur:self error:[NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil]];
    if ([delegate respondsToSelector:@selector(audioPlayerDidFinishPlaying:successfully:)]) [delegate audioPlayerDidFinishPlaying:self successfully:!status];
}
- (BOOL)isPlaying {
    @synchronized(self) { return _output != nil; }
}

- (AVAudioFormat *)format { return _sound->format; }
- (NSDictionary *)settings { return _sound->format.settings; }
- (NSUInteger)numberOfChannels { return _sound->channels; }
- (NSTimeInterval)duration { return (double)_sound->frames / _sound->format.sampleRate; }
- (NSTimeInterval)deviceCurrentTime { return (double)AudioGetCurrentHostTime() / 1e9; }
- (NSTimeInterval)currentTime {
    pthread_mutex_lock(&_sound->lock);
    const double at = MIN(_sound->at, (double)_sound->frames);
    pthread_mutex_unlock(&_sound->lock);
    return at / _sound->format.sampleRate;
}
- (void)setCurrentTime:(NSTimeInterval)time {
    @synchronized(self) {
        pthread_mutex_lock(&_sound->lock);
        _sound->at = fmin(fmax(rint(time * _sound->format.sampleRate), 0), (double)_sound->frames);
        const BOOL again = _output && _output->over; /* it had come to the end, and was about to say so */
        pthread_mutex_unlock(&_sound->lock);
        if (again) [self _bn_startAt:0];
    }
}
- (NSInteger)numberOfLoops { return _sound->loops; }
- (void)setNumberOfLoops:(NSInteger)loops {
    pthread_mutex_lock(&_sound->lock);
    _sound->loops = loops;
    pthread_mutex_unlock(&_sound->lock);
}
- (float)pan { return _sound->pan; }
- (void)setPan:(float)pan {
    pthread_mutex_lock(&_sound->lock);
    _sound->pan = fminf(fmaxf(pan, -1), 1);
    pthread_mutex_unlock(&_sound->lock);
}
- (float)volume { return _sound->target; }
- (void)setVolume:(float)volume { [self setVolume:volume fadeDuration:0]; }
- (void)setVolume:(float)volume fadeDuration:(NSTimeInterval)seconds {
    pthread_mutex_lock(&_sound->lock);
    const double frames = seconds * _sound->format.sampleRate / _sound->speed;
    _sound->target = fminf(fmaxf(volume, 0), 1);
    _sound->step = frames >= 1 ? (float)((_sound->target - _sound->volume) / frames) : 0;
    if (!_sound->step) _sound->volume = _sound->target;
    pthread_mutex_unlock(&_sound->lock);
}
/* Another speed changes the pitch with it. */
- (void)_bn_setSpeed {
    pthread_mutex_lock(&_sound->lock);
    _sound->speed = _enableRate ? _rate : 1;
    if (_sound->speed == 1) _sound->at = floor(_sound->at);
    pthread_mutex_unlock(&_sound->lock);
}
- (void)setEnableRate:(BOOL)enable {
    _enableRate = enable;
    [self _bn_setSpeed];
}
- (void)setRate:(float)rate {
    _rate = fminf(fmaxf(rate, 0.5f), 2);
    [self _bn_setSpeed];
}

/* There is one device to play on. */
- (void)setCurrentDevice:(NSString *)identifier {
    const struct address defaultOutput = {'dOut', 'glob', 0}, name = {'uid ', 'glob', 0};
    UInt32 device = 0, size = sizeof device, room = sizeof(CFStringRef);
    CFStringRef is = NULL;
    AudioObjectGetPropertyData(1, &defaultOutput, 0, NULL, &size, &device);
    AudioObjectGetPropertyData(device, &name, 0, NULL, &room, &is);
    NSString *there = (__bridge_transfer NSString *)is;
    if (!identifier || [identifier isEqual:there]) _currentDevice = [identifier copy];
}

/* What was played since the last time, in decibels of the loudest there can be. */
- (void)updateMeters {
    if (!_meteringEnabled) return;
    const UInt32 channels = _sound->channels;
    NSMutableData *now = [NSMutableData dataWithLength:channels * 2 * sizeof(float)];
    float *level = now.mutableBytes;
    pthread_mutex_lock(&_sound->lock);
    for (UInt32 c = 0; c < channels; c++) {
        level[2 * c] = fmaxf(20 * log10f(_sound->meters[c].peak), SILENT);
        level[2 * c + 1] = _sound->metered ? fmaxf((float)(10 * log10(_sound->meters[c].squares / _sound->metered)), SILENT) : SILENT;
    }
    const BOOL any = _sound->metered > 0;
    memset(_sound->meters, 0, channels * sizeof *_sound->meters);
    _sound->metered = 0;
    pthread_mutex_unlock(&_sound->lock);
    if (any || !self.playing) _meters = now;
}
- (float)_bn_level:(NSUInteger)channel average:(BOOL)average {
    return _meters && channel < _sound->channels ? ((const float *)_meters.bytes)[2 * channel + average] : SILENT;
}
- (float)peakPowerForChannel:(NSUInteger)channel { return [self _bn_level:channel average:NO]; }
- (float)averagePowerForChannel:(NSUInteger)channel { return [self _bn_level:channel average:YES]; }
@end
