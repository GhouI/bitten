/* AVSampleBufferAudioRenderer plays sample buffers of sound, linear PCM or
 * what an AudioConverter decodes, at the times they carry, by the timebase of
 * an AVSampleBufferRenderSynchronizer. What is queued is kept as stereo
 * floats; the output's thread takes from them. */
#import "AVHost.h"
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#define NAME(name) NSString *const name = @#name;
NAME(AVSampleBufferAudioRendererWasFlushedAutomaticallyNotification)
NAME(AVSampleBufferAudioRendererOutputConfigurationDidChangeNotification)
NAME(AVSampleBufferRenderSynchronizerRateDidChangeNotification)
NAME(AVSampleBufferAudioRendererFlushTimeKey)

/* ---- the queue, which the output's thread reads ----------------------------------- */

enum { OUTPUT_RATE = 48000 };
#define ENOUGH 1.0 /* seconds queued that need no more */
#define ADRIFT 0.1 /* seconds the sound may be off its time before it jumps */
#define AHEAD 0.09 /* seconds the output takes before they are heard: the buffer in pulse.c */
#define SHORT 0.001 /* seconds between two chunks that are bridged: silence would click */
struct chunk { struct chunk *next; double start, rate; UInt32 frames; float samples[]; };
struct queue {
    pthread_mutex_t lock;
    struct chunk *first, **end;
    double seconds; /* queued */
    double at;      /* the time of the next frame to play, or NAN after a stop */
    double ended;   /* when the last chunk that was heard did, and its last frame */
    float held[2];
    double starts;  /* the rate the timebase is to have from the next output on, or 0 */
    CMTimebaseRef timebase;
    float volume;
    BOOL muted;
};
static double ends(const struct chunk *c) { return c->start + c->frames / c->rate; }
static void drop_first(struct queue *q) {
    struct chunk *c = q->first;
    q->ended = ends(c);
    memcpy(q->held, c->samples + 2 * (c->frames - 1), sizeof q->held);
    q->first = c->next;
    if (!q->first) q->end = &q->first;
    q->seconds -= c->frames / c->rate;
    free(c);
}
static void next_frame(struct queue *q, double step, float *left, float *right) {
    const double close = 0.5 / OUTPUT_RATE;
    *left = *right = 0;
    while (q->first && ends(q->first) <= q->at + close / 1000) drop_first(q);
    struct chunk *c = q->first;
    if (c && q->at >= c->start - close) {
        double place = fmax((q->at - c->start) * c->rate, 0);
        UInt32 i = (UInt32)(place + 1e-4);
        float part = (float)fmax(place - i, 0);
        const float *a = c->samples + 2 * i, *b = a;
        if (i + 1 < c->frames) b = a + 2;
        else if (c->next && fabs(c->next->start - ends(c)) < close) b = c->next->samples;
        *left = a[0] + (b[0] - a[0]) * part;
        *right = a[1] + (b[1] - a[1]) * part;
    } else if (c && c->start - q->ended < SHORT && q->at >= q->ended - close) {
        *left = q->held[0];
        *right = q->held[1];
    }
    q->at += step;
}
static OSStatus play(void *context, UInt32 *flags, const AudioTimeStamp *when, UInt32 bus, UInt32 frames, AudioBufferList *out) {
    struct queue *q = context;
    float *to = out->mBuffers[0].mData;
    memset(to, 0, out->mBuffers[0].mDataByteSize);
    pthread_mutex_lock(&q->lock);
    if (q->starts && q->timebase) { /* from the first frame, however long it takes until the clock is read below */
        q->at = CMTimeGetSeconds(CMTimebaseGetTime(q->timebase));
        CMTimebaseSetRate(q->timebase, q->starts);
    }
    q->starts = 0;
    double rate = q->timebase ? CMTimebaseGetRate(q->timebase) : 0;
    if (rate <= 0) q->at = NAN;
    else {
        double now = CMTimeGetSeconds(CMTimebaseGetTime(q->timebase)), faster = fmax(rate, 1);
        if (isnan(q->at) || q->at < now - ADRIFT * faster || q->at > now + (AHEAD + ADRIFT) * faster) q->at = now;
        float volume = q->muted ? 0 : q->volume;
        for (UInt32 i = 0; i < frames; i++) {
            next_frame(q, rate / OUTPUT_RATE, &to[2 * i], &to[2 * i + 1]);
            to[2 * i] *= volume;
            to[2 * i + 1] *= volume;
        }
    }
    pthread_mutex_unlock(&q->lock);
    return 0;
}

/* ---- the renderer --------------------------------------------------------------------- */

@interface AVSampleBufferAudioRenderer ()
- (BOOL)_bn_start:(CMTimebaseRef)timebase;
- (void)_bn_stop;
- (BOOL)_bn_startAt:(double)rate;
- (BOOL)_bn_isPlayedOut;
@end
@implementation AVSampleBufferAudioRenderer {
    struct queue *_queue;
    AudioUnit _unit;
    BOOL _playing;
    AudioConverterRef _converter;
    CMFormatDescriptionRef _source;
    AVQueuedSampleBufferRenderingStatus _status;
    NSError *_error;
    dispatch_source_t _request;
}
- (instancetype)init {
    if ((self = [super init])) {
        _queue = calloc(1, sizeof *_queue);
        pthread_mutex_init(&_queue->lock, NULL);
        _queue->end = &_queue->first;
        _queue->at = NAN;
        _queue->volume = 1;
        _audioTimePitchAlgorithm = @"Spectral";
    }
    return self;
}
- (void)dealloc {
    [self stopRequestingMediaData];
    [self _bn_stop]; /* waits for the output's thread */
    while (_queue->first) drop_first(_queue);
    if (_converter) AudioConverterDispose(_converter);
    if (_source) CFRelease(_source);
    pthread_mutex_destroy(&_queue->lock);
    free(_queue);
}
- (AVQueuedSampleBufferRenderingStatus)status { return _status; }
- (NSError *)error { return _error; }
- (void)_bn_setStatus:(AVQueuedSampleBufferRenderingStatus)status error:(NSError *)error {
    if (status == _status) return;
    [self willChangeValueForKey:@"error"];
    [self willChangeValueForKey:@"status"];
    _status = status;
    _error = error;
    [self didChangeValueForKey:@"status"];
    [self didChangeValueForKey:@"error"];
}
- (CMTimebaseRef)timebase { return _queue->timebase; }
- (BOOL)_bn_start:(CMTimebaseRef)timebase {
    const AudioStreamBasicDescription stereo = {OUTPUT_RATE, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0};
    const BNRender render = {play, _queue};
    pthread_mutex_lock(&_queue->lock);
    _queue->timebase = (CMTimebaseRef)CFRetain(timebase);
    pthread_mutex_unlock(&_queue->lock);
    if (!(_unit = BNNewUnit())) return NO;
    AudioUnitSetProperty(_unit, BNStreamFormat, BNInputScope, 0, &stereo, sizeof stereo);
    AudioUnitSetProperty(_unit, BNRenderCallback, BNInputScope, 0, &render, sizeof render);
    return _playing = !AudioUnitInitialize(_unit) && !AudioOutputUnitStart(_unit);
}
/* Starts the timebase with the next output, so that nothing is skipped while
 * the output's thread waits for the device; 0 takes that back. */
- (BOOL)_bn_startAt:(double)rate {
    if (!_playing) return NO;
    pthread_mutex_lock(&_queue->lock);
    _queue->starts = rate;
    pthread_mutex_unlock(&_queue->lock);
    return YES;
}
/* Whether the output has taken all there is. */
- (BOOL)_bn_isPlayedOut {
    BOOL out = YES;
    pthread_mutex_lock(&_queue->lock);
    for (struct chunk *c = _queue->first; c && _playing; c = c->next) out = !isnan(_queue->at) && ends(c) <= _queue->at + 0.5 / OUTPUT_RATE;
    pthread_mutex_unlock(&_queue->lock);
    return out;
}
- (void)_bn_stop {
    _playing = NO;
    if (_unit) AudioComponentInstanceDispose(_unit);
    _unit = NULL;
    pthread_mutex_lock(&_queue->lock);
    if (_queue->timebase) CFRelease(_queue->timebase);
    _queue->timebase = NULL;
    _queue->at = NAN;
    _queue->starts = 0;
    pthread_mutex_unlock(&_queue->lock);
}
- (float)volume { return _queue->volume; }
- (void)setVolume:(float)volume {
    pthread_mutex_lock(&_queue->lock);
    _queue->volume = fminf(fmaxf(volume, 0), 1);
    pthread_mutex_unlock(&_queue->lock);
}
- (BOOL)isMuted { return _queue->muted; }
- (void)setMuted:(BOOL)muted {
    pthread_mutex_lock(&_queue->lock);
    _queue->muted = muted;
    pthread_mutex_unlock(&_queue->lock);
}

- (void)enqueueSampleBuffer:(CMSampleBufferRef)buffer {
    if (!buffer || !CMSampleBufferDataIsReady(buffer) || _status == AVQueuedSampleBufferRenderingStatusFailed) return;
    CMTime start = CMSampleBufferGetOutputPresentationTimeStamp(buffer);
    CMFormatDescriptionRef format = CMSampleBufferGetFormatDescription(buffer);
    const AudioStreamBasicDescription *source = format ? CMAudioFormatDescriptionGetStreamBasicDescription(format) : NULL;
    if (!source || !CMTIME_IS_NUMERIC(start)) return;
    const AudioStreamBasicDescription stereo = {source->mSampleRate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0};
    @synchronized(self) {
        if (!_converter || !CFEqual(format, _source)) {
            if (_converter) AudioConverterDispose(_converter);
            _converter = NULL;
            if (_source) CFRelease(_source);
            _source = (CMFormatDescriptionRef)CFRetain(format);
            if (BNNewConverter(format, &stereo, &_converter)) {
                [self _bn_setStatus:AVQueuedSampleBufferRenderingStatusFailed error:BNError(AVErrorDecoderNotFound, @"Cannot Decode")];
                return;
            }
        }
        CMSampleBufferRef converted = BNConvertSamples(_converter, buffer, &stereo);
        if (!converted) return;
        CMBlockBufferRef data = CMSampleBufferGetDataBuffer(converted);
        size_t bytes = CMBlockBufferGetDataLength(data);
        struct chunk *c = malloc(sizeof *c + bytes);
        if (c && bytes) {
            *c = (struct chunk){NULL, CMTimeGetSeconds(start), source->mSampleRate, (UInt32)(bytes / 8)};
            CMBlockBufferCopyDataBytes(data, 0, bytes, c->samples);
            pthread_mutex_lock(&_queue->lock);
            *_queue->end = c;
            _queue->end = &c->next;
            _queue->seconds += c->frames / c->rate;
            pthread_mutex_unlock(&_queue->lock);
        } else free(c);
        CFRelease(converted);
    }
    [self _bn_setStatus:AVQueuedSampleBufferRenderingStatusRendering error:nil];
}
- (BOOL)isReadyForMoreMediaData {
    pthread_mutex_lock(&_queue->lock);
    BOOL ready = _queue->seconds < ENOUGH;
    pthread_mutex_unlock(&_queue->lock);
    return ready && _status != AVQueuedSampleBufferRenderingStatusFailed;
}
- (BOOL)hasSufficientMediaDataForReliablePlaybackStart {
    pthread_mutex_lock(&_queue->lock);
    BOOL any = _queue->first != NULL;
    pthread_mutex_unlock(&_queue->lock);
    return any;
}
- (void)flush {
    pthread_mutex_lock(&_queue->lock);
    while (_queue->first) drop_first(_queue);
    _queue->seconds = 0;
    pthread_mutex_unlock(&_queue->lock);
    [self _bn_setStatus:AVQueuedSampleBufferRenderingStatusUnknown error:nil];
}
- (void)flushFromSourceTime:(CMTime)time completionHandler:(void (^)(BOOL))handler {
    double from = CMTimeGetSeconds(time);
    pthread_mutex_lock(&_queue->lock);
    /* Not what is about to be heard. */
    BOOL can = _status != AVQueuedSampleBufferRenderingStatusFailed && !isnan(from) && (isnan(_queue->at) || from > _queue->at);
    for (struct chunk **c = &_queue->first; can && *c;) {
        struct chunk *one = *c;
        if (one->start >= from) {
            *c = one->next;
            _queue->seconds -= one->frames / one->rate;
            free(one);
            continue;
        }
        if (ends(one) > from) {
            UInt32 keep = (UInt32)ceil((from - one->start) * one->rate);
            _queue->seconds -= (one->frames - keep) / one->rate;
            one->frames = keep;
        }
        c = &one->next;
    }
    _queue->end = &_queue->first;
    while (*_queue->end) _queue->end = &(*_queue->end)->next;
    pthread_mutex_unlock(&_queue->lock);
    if (handler) dispatch_async(dispatch_get_global_queue(0, 0), ^{ handler(can); });
}
/* The block is called whenever there is room, until it is told to stop. */
- (void)requestMediaDataWhenReadyOnQueue:(dispatch_queue_t)queue usingBlock:(void (^)(void))block {
    [self stopRequestingMediaData];
    __weak AVSampleBufferAudioRenderer *renderer = self;
    dispatch_source_t request = BNAskWhile(queue, ^{ return renderer.isReadyForMoreMediaData; }, block);
    @synchronized(self) { _request = request; }
}
- (void)stopRequestingMediaData {
    @synchronized(self) {
        BNStop(&_request);
    }
}
@end

/* ---- the synchronizer --------------------------------------------------------------------- */

@interface BNTimeObserver : NSObject
@property (nonatomic) dispatch_queue_t queue;
@property (copy) void (^each)(CMTime);  /* periodic */
@property (copy) void (^passed)(void);  /* at boundaries */
@property double interval, last;
@property NSArray<NSNumber *> *times;
@end
@implementation BNTimeObserver
- (void)setQueue:(dispatch_queue_t)queue { BNHoldQueue(&_queue, queue); }
- (void)dealloc { BNHoldQueue(&_queue, NULL); }
@end

@implementation AVSampleBufferRenderSynchronizer {
    CMTimebaseRef _timebase;
    NSMutableArray *_renderers;
    NSMutableArray<BNTimeObserver *> *_observers;
    dispatch_source_t _ticks;
    float _rate;
    BOOL _waiting; /* for media data, to begin */
}
- (instancetype)init {
    if (!(self = [super init])) return nil;
    CMTimebaseCreateWithSourceClock(NULL, CMClockGetHostTimeClock(), &_timebase);
    _renderers = [NSMutableArray array];
    _observers = [NSMutableArray array];
    _delaysRateChangeUntilHasSufficientMediaData = YES;
    return self;
}
- (void)dealloc {
    BNStop(&_ticks);
    for (id renderer in _renderers) [renderer respondsToSelector:@selector(_bn_stop)] ? [renderer _bn_stop] : [renderer _bn_setTimebase:NULL];
    CFRelease(_timebase);
}
- (CMTimebaseRef)timebase { return _timebase; }
- (CMTime)currentTime { return CMTimebaseGetTime(_timebase); }
- (NSArray *)renderers {
    @synchronized(self) { return [_renderers copy]; }
}
- (float)rate {
    @synchronized(self) { return _rate; }
}
- (void)setRate:(float)rate { [self setRate:rate time:kCMTimeInvalid]; }
- (void)setRate:(float)rate time:(CMTime)time { [self setRate:rate time:time atHostTime:kCMTimeInvalid]; }
- (BOOL)_bn_sufficient {
    for (id renderer in _renderers)
        if ([renderer isKindOfClass:AVSampleBufferAudioRenderer.class] && ![renderer hasSufficientMediaDataForReliablePlaybackStart]) return NO;
    return YES;
}
/* Runs the timebase from where it stands: with the first output of a renderer
 * that has one, or else at once. */
- (void)_bn_begin {
    for (id renderer in _renderers)
        if ([renderer isKindOfClass:AVSampleBufferAudioRenderer.class] && [renderer _bn_startAt:_rate]) return;
    CMTimebaseSetRate(_timebase, _rate);
}
- (void)setRate:(float)rate time:(CMTime)time atHostTime:(CMTime)host {
    BOOL changed;
    [self willChangeValueForKey:@"rate"];
    @synchronized(self) {
        changed = _rate != rate;
        for (id renderer in _renderers)
            if ([renderer isKindOfClass:AVSampleBufferAudioRenderer.class]) [renderer _bn_startAt:0];
        double was = CMTimebaseGetRate(_timebase);
        BOOL timed = CMTIME_IS_NUMERIC(host), begins = !was && rate > 0 && !timed && _delaysRateChangeUntilHasSufficientMediaData;
        _waiting = begins && !self._bn_sufficient;
        _rate = rate;
        double now = begins ? 0 : rate;
        if (CMTIME_IS_NUMERIC(time)) CMTimebaseSetRateAndAnchorTime(_timebase, now, time, timed ? host : CMClockGetTime(CMClockGetHostTimeClock()));
        else CMTimebaseSetRate(_timebase, now);
        if (begins && !_waiting) [self _bn_begin];
        CMTime at = self.currentTime;
        for (BNTimeObserver *o in _observers) {
            o.last = CMTimeGetSeconds(at);
            void (^each)(CMTime) = o.each;
            if (each) dispatch_async(o.queue, ^{ each(at); });
        }
        [self _bn_watch];
    }
    [self didChangeValueForKey:@"rate"];
    if (changed) [NSNotificationCenter.defaultCenter postNotificationName:AVSampleBufferRenderSynchronizerRateDidChangeNotification object:self];
}
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    return ![key isEqualToString:@"rate"] && [super automaticallyNotifiesObserversForKey:key];
}
/* Looks at the time while there is something to wait for. */
- (void)_bn_watch {
    BOOL needed = _waiting || (_observers.count && _rate);
    if (needed == (_ticks != NULL)) return;
    if (!needed) {
        BNStop(&_ticks);
        return;
    }
    _ticks = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(0, 0));
    __weak AVSampleBufferRenderSynchronizer *synchronizer = self;
    dispatch_source_set_timer(_ticks, DISPATCH_TIME_NOW, 5 * NSEC_PER_MSEC, NSEC_PER_MSEC);
    dispatch_source_set_event_handler(_ticks, ^{ [synchronizer _bn_tick]; });
    dispatch_resume(_ticks);
}
- (void)_bn_tick {
    @synchronized(self) {
        if (_waiting && self._bn_sufficient) {
            _waiting = NO;
            [self _bn_begin];
        }
        CMTime time = self.currentTime;
        double now = CMTimeGetSeconds(time);
        for (BNTimeObserver *o in _observers) {
            double before = o.last;
            o.last = now;
            if (o.each) {
                if (floor(now / o.interval) == floor(before / o.interval)) continue;
                void (^each)(CMTime) = o.each;
                dispatch_async(o.queue, ^{ each(time); });
            } else for (NSNumber *n in o.times) {
                double at = n.doubleValue;
                if ((before < at && now >= at) || (before > at && now <= at && _rate < 0)) {
                    dispatch_async(o.queue, o.passed);
                    break;
                }
            }
        }
        [self _bn_watch];
    }
}
- (id)_bn_observe:(BNTimeObserver *)observer queue:(dispatch_queue_t)queue {
    observer.queue = queue ?: dispatch_get_main_queue();
    @synchronized(self) {
        observer.last = CMTimeGetSeconds(self.currentTime);
        [_observers addObject:observer];
        [self _bn_watch];
    }
    return observer;
}
- (id)addPeriodicTimeObserverForInterval:(CMTime)interval queue:(dispatch_queue_t)queue usingBlock:(void (^)(CMTime))block {
    BNTimeObserver *observer = [BNTimeObserver new];
    observer.each = block;
    observer.interval = CMTIME_IS_NUMERIC(interval) && interval.value > 0 ? CMTimeGetSeconds(interval) : 0.5;
    return [self _bn_observe:observer queue:queue];
}
- (id)addBoundaryTimeObserverForTimes:(NSArray<NSValue *> *)times queue:(dispatch_queue_t)queue usingBlock:(void (^)(void))block {
    BNTimeObserver *observer = [BNTimeObserver new];
    NSMutableArray *seconds = [NSMutableArray array];
    for (NSValue *value in times) {
        CMTime time = kCMTimeInvalid;
        [value getValue:&time];
        if (CMTIME_IS_NUMERIC(time)) [seconds addObject:@(CMTimeGetSeconds(time))];
    }
    observer.times = seconds;
    observer.passed = block;
    return [self _bn_observe:observer queue:queue];
}
- (void)removeTimeObserver:(id)observer {
    @synchronized(self) {
        [_observers removeObjectIdenticalTo:observer];
        [self _bn_watch];
    }
}

- (void)addRenderer:(id<AVQueuedSampleBufferRendering>)renderer {
    if (!renderer) [NSException raise:NSInvalidArgumentException format:@"*** -[AVSampleBufferRenderSynchronizer addRenderer:]: renderer is nil"];
    @synchronized(self) {
        if ([_renderers containsObject:renderer]) return;
        BOOL sound = [renderer isKindOfClass:AVSampleBufferAudioRenderer.class];
        if (sound && ((AVSampleBufferAudioRenderer *)renderer).timebase)
            [NSException raise:NSInvalidArgumentException format:@"*** -[AVSampleBufferRenderSynchronizer addRenderer:]: the renderer belongs to another synchronizer"];
        [_renderers addObject:renderer];
        if (sound) [(AVSampleBufferAudioRenderer *)renderer _bn_start:_timebase];
        else [(AVSampleBufferDisplayLayer *)renderer _bn_setTimebase:_timebase];
    }
}
- (void)removeRenderer:(id<AVQueuedSampleBufferRendering>)renderer atTime:(CMTime)time completionHandler:(void (^)(BOOL))handler {
    double wait = 0;
    @synchronized(self) {
        double rate = CMTimebaseGetRate(_timebase);
        if (rate > 0 && CMTIME_IS_NUMERIC(time)) wait = (CMTimeGetSeconds(time) - CMTimeGetSeconds(self.currentTime)) / rate;
    }
    void (^removal)(void) = ^{
        BOOL had;
        @synchronized(self) {
            had = [self->_renderers containsObject:renderer];
            [self->_renderers removeObject:renderer];
            if (had && self->_rate && !self->_waiting && !CMTimebaseGetRate(self->_timebase)) [self _bn_begin];
        }
        if (had) [renderer isKindOfClass:AVSampleBufferAudioRenderer.class] ? [(AVSampleBufferAudioRenderer *)renderer _bn_stop]
                                                                            : [(AVSampleBufferDisplayLayer *)renderer _bn_setTimebase:NULL];
        if (handler) handler(had);
    };
    if (wait > 0) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_global_queue(0, 0), removal);
    else removal();
}
@end
