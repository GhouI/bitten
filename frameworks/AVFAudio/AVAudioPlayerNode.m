/* AVAudioPlayerNode: buffers and pieces of files, one after the other or at
 * their times. The player's own time counts the frames since it was told to
 * play, without those in which it was paused. */
#import "AVAudioGraph.h"
#include <math.h>
#include <string.h>

enum { Loops = AVAudioPlayerNodeBufferLoops, Interrupts = AVAudioPlayerNodeBufferInterrupts, AtLoop = AVAudioPlayerNodeBufferInterruptsAtLoop };

/* What was scheduled: a buffer of floats, or frames of a file, which is opened
 * a second time so that the program can go on reading its own. */
@interface BNPiece : NSObject {
@package
    AVAudioPCMBuffer *buffer;
    ExtAudioFileRef file;
    int64_t from, frames; /* in the file */
    double fileRate, rate;
    UInt32 channels;      /* and the rate: how the file is read */
    int64_t length, at;
    AVAudioTime *when;
    AVAudioPlayerNodeBufferOptions options;
    BOOL begun;
    AVAudioPlayerNodeCompletionCallbackType type;
    AVAudioPlayerNodeCompletionHandler handler;
}
@end
@implementation BNPiece
- (void)dealloc {
    if (file) ExtAudioFileDispose(file);
}
@end

/* A file converts its sound itself. Another rate or number of channels goes on where it was. */
static void read_as(BNPiece *p, AVAudioFormat *format) {
    if (!p->file || (p->rate == format.sampleRate && p->channels == format.channelCount)) return;
    BNConverterRef converter = NULL;
    const int64_t done = p->rate ? MIN(p->frames, llround((double)p->at * p->fileRate / p->rate)) : 0;
    AVAudioFormat *plain = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:p->rate = format.sampleRate channels:p->channels = format.channelCount];
    ExtAudioFileSetProperty(p->file, kExtAudioFileProperty_ClientDataFormat, sizeof(AudioStreamBasicDescription), plain.streamDescription);
    if (!ExtAudioFileGetProperty(p->file, kExtAudioFileProperty_AudioConverter, &(UInt32){sizeof converter}, &converter) && converter)
        AudioConverterSetProperty(converter, 'srcq', sizeof(UInt32), &(UInt32){0x7f});
    ExtAudioFileSeek(p->file, p->from + done);
    p->length = (int64_t)ceil((double)(p->frames - done) * p->rate / p->fileRate - 1e-6);
    p->at = 0;
    p->from += done;
    p->frames -= done;
}
/* Some of the next frames; none when there are no more, or the file is damaged. */
static UInt32 read_piece(BNPiece *p, UInt32 frames, float *const *to, UInt32 channels) {
    frames = (UInt32)MIN((int64_t)frames, p->length - p->at);
    if (p->file && frames) {
        BNListStorage storage;
        if (ExtAudioFileRead(p->file, &frames, BNList(storage, to, channels, frames))) frames = 0;
    } else if (frames) {
        const UInt32 has = p->buffer.format.channelCount;
        for (UInt32 c = 0; c < channels; c++) {
            if (c < has || has == 1) memcpy(to[c], p->buffer.floatChannelData[has == 1 ? 0 : c] + p->at, frames * sizeof(float));
            else memset(to[c], 0, frames * sizeof(float));
        }
    }
    p->at += frames;
    return frames;
}

@implementation AVAudioPlayerNode {
    pthread_mutex_t _lock; /* never held while a block of the program runs */
    dispatch_queue_t _calls;
    NSMutableArray<BNPiece *> *_pieces;
    BOOL _playing, _waits; /* for the time that it is to start at */
    AVAudioTime *_starts;
    int64_t _time;         /* the player's */
    int64_t _origin;       /* where on the node's timeline its own begins */
    int64_t _next;         /* the node's next frame */
}
- (instancetype)init {
    if ((self = [super init])) {
        pthread_mutex_init(&_lock, NULL);
        _pieces = [NSMutableArray array];
        _calls = dispatch_queue_create("com.bitten.audio-player", NULL);
    }
    return self;
}
- (void)dealloc {
    pthread_mutex_destroy(&_lock);
    dispatch_release(_calls);
}
- (NSUInteger)numberOfInputs { return 0; }

/* ---- rendering ---- */

/* They are over `seconds` into this turn. By hand nothing has to be waited for. */
- (void)finish:(NSUInteger)count after:(double)seconds moment:(const BNMoment *)m {
    seconds = m && m->delay ? m->delay + seconds : 0;
    for (BNPiece *p in [_pieces subarrayWithRange:NSMakeRange(0, count)]) {
        AVAudioPlayerNodeCompletionHandler handler = p->handler;
        const AVAudioPlayerNodeCompletionCallbackType type = p->type;
        p->handler = nil;
        if (!handler) continue;
        if (type == AVAudioPlayerNodeCompletionDataPlayedBack && seconds > 0) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), _calls, ^{ handler(type); });
        else dispatch_async(_calls, ^{ handler(type); });
    }
    [_pieces removeObjectsInRange:NSMakeRange(0, count)];
}
/* When a piece is to start, by the player's time; one without a time of its own may at once. */
- (int64_t)start:(BNPiece *)p rate:(double)rate moment:(const BNMoment *)m {
    AVAudioTime *when = p->when;
    if (!when || p->begun) return INT64_MIN;
    if (when.sampleTimeValid) return llround((double)when.sampleTime * rate / (when.sampleRate > 0 ? when.sampleRate : rate));
    return when.hostTimeValid && m->host ? [self node:when rate:rate moment:m] - _origin : INT64_MIN;
}
/* The node's frame at a time of the host's clock. */
- (int64_t)node:(AVAudioTime *)when rate:(double)rate moment:(const BNMoment *)m {
    return llround((m->at / m->rate + (double)(int64_t)(when.hostTime - m->host) / 1e9) * rate);
}
- (void)play:(UInt32)frames into:(float *const *)to channels:(UInt32)channels rate:(double)rate moment:(const BNMoment *)m {
    const int64_t begin = _time;
    float *at[channels];
    while (_time < begin + frames && _pieces.count) {
        const UInt32 done = (UInt32)(_time - begin);
        int64_t left = frames - done;
        NSUInteger cut = 0; /* the last that is due to take the place of those before it */
        for (NSUInteger i = 1; i < _pieces.count; i++) {
            BNPiece *p = _pieces[i];
            if (!(p->options & Interrupts)) continue;
            const int64_t start = [self start:p rate:rate moment:m];
            if (start <= _time) cut = i;
            else left = MIN(left, start - _time);
        }
        if (cut) {
            [self finish:cut after:done / rate moment:m];
            continue;
        }
        BNPiece *p = _pieces[0];
        const int64_t start = [self start:p rate:rate moment:m];
        if (start > _time) {
            _time += MIN(left, start - _time);
            continue;
        }
        p->begun = YES;
        for (UInt32 c = 0; c < channels; c++) at[c] = to[c] + done;
        const UInt32 n = read_piece(p, (UInt32)left, at, channels);
        _time += n;
        if (n && p->at < p->length) continue;
        if (n && p->options & Loops) {
            NSUInteger next = 0;
            for (NSUInteger i = 1; i < _pieces.count; i++)
                if (_pieces[i]->options & AtLoop && [self start:_pieces[i] rate:rate moment:m] <= _time) next = i;
            p->at = 0;
            if (next) [self finish:next after:(double)(_time - begin) / rate moment:m];
        } else [self finish:1 after:(double)(_time - begin) / rate moment:m];
    }
    _time = begin + frames;
}
- (void)_bn_render:(UInt32)frames into:(float *const *)to format:(AVAudioFormat *)format position:(int64_t)position moment:(const BNMoment *)m {
    [super _bn_render:frames into:to format:format position:position moment:m];
    const UInt32 channels = format.channelCount;
    const double rate = format.sampleRate;
    pthread_mutex_lock(&_lock);
    if (_playing) {
        int64_t start = position;
        if (_waits && _starts.sampleTimeValid) start = llround((double)_starts.sampleTime * rate / (_starts.sampleRate > 0 ? _starts.sampleRate : rate));
        else if (_waits && _starts.hostTimeValid && m->host) start = [self node:_starts rate:rate moment:m];
        const UInt32 quiet = start <= position ? 0 : (UInt32)MIN(start - position, (int64_t)frames);
        _origin = MAX(start, position) - _time; /* where it was, unless the node was not asked for a while */
        if (quiet < frames) {
            float *from[channels];
            for (UInt32 c = 0; c < channels; c++) from[c] = to[c] + quiet;
            _waits = NO;
            for (BNPiece *p in _pieces) read_as(p, format);
            [self play:frames - quiet into:from channels:channels rate:rate moment:m];
        }
    }
    _next = position + frames;
    pthread_mutex_unlock(&_lock);
}

/* ---- scheduling ---- */

- (void)schedule:(BNPiece *)p atTime:(AVAudioTime *)when options:(AVAudioPlayerNodeBufferOptions)options type:(AVAudioPlayerNodeCompletionCallbackType)type
         handler:(AVAudioPlayerNodeCompletionHandler)handler {
    p->when = when.sampleTimeValid || when.hostTimeValid ? when : nil;
    p->options = options;
    p->type = type;
    p->handler = [handler copy];
    pthread_mutex_lock(&_lock);
    NSUInteger i = _pieces.count;
    /* Times may be given in any order. */
    while (p->when.sampleTimeValid && i && _pieces[i - 1]->when.sampleTimeValid && !_pieces[i - 1]->begun &&
           (double)_pieces[i - 1]->when.sampleTime * p->when.sampleRate > (double)p->when.sampleTime * _pieces[i - 1]->when.sampleRate) i--;
    [_pieces insertObject:p atIndex:i];
    pthread_mutex_unlock(&_lock);
}
static AVAudioPlayerNodeCompletionHandler plain(AVAudioNodeCompletionHandler handler) {
    return handler ? ^(AVAudioPlayerNodeCompletionCallbackType type) { handler(); } : (AVAudioPlayerNodeCompletionHandler)nil;
}
- (void)scheduleBuffer:(AVAudioPCMBuffer *)buffer completionHandler:(AVAudioNodeCompletionHandler)handler { [self scheduleBuffer:buffer atTime:nil options:0 completionHandler:handler]; }
- (void)scheduleBuffer:(AVAudioPCMBuffer *)buffer completionCallbackType:(AVAudioPlayerNodeCompletionCallbackType)type completionHandler:(AVAudioPlayerNodeCompletionHandler)handler {
    [self scheduleBuffer:buffer atTime:nil options:0 completionCallbackType:type completionHandler:handler];
}
- (void)scheduleBuffer:(AVAudioPCMBuffer *)buffer atTime:(AVAudioTime *)when options:(AVAudioPlayerNodeBufferOptions)options completionHandler:(AVAudioNodeCompletionHandler)handler {
    [self scheduleBuffer:buffer atTime:when options:options completionCallbackType:AVAudioPlayerNodeCompletionDataConsumed completionHandler:plain(handler)];
}
/* As on macOS a buffer's rate is taken to be the node's. */
- (void)scheduleBuffer:(AVAudioPCMBuffer *)buffer atTime:(AVAudioTime *)when options:(AVAudioPlayerNodeBufferOptions)options
    completionCallbackType:(AVAudioPlayerNodeCompletionCallbackType)type completionHandler:(AVAudioPlayerNodeCompletionHandler)handler {
    REQUIRE(buffer != nil);
    REQUIRE([self outputFormatForBus:0].channelCount == buffer.format.channelCount);
    BNPiece *p = [BNPiece new];
    p->length = buffer.frameLength;
    p->buffer = buffer;
    if (!buffer.format.standard && p->length) {
        p->buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:BNStandard(buffer.format) frameCapacity:buffer.frameLength];
        p->buffer.frameLength = buffer.frameLength;
        BNConverterRef converter = BNConverterFor(buffer.format, p->buffer.format);
        p->length = BNConvert(converter, buffer.audioBufferList, buffer.frameLength, p->buffer.mutableAudioBufferList, buffer.frameLength);
        if (converter) AudioConverterDispose(converter);
    }
    [self schedule:p atTime:when options:options type:type handler:handler];
}
- (void)scheduleFile:(AVAudioFile *)file atTime:(AVAudioTime *)when completionHandler:(AVAudioNodeCompletionHandler)handler {
    [self scheduleFile:file atTime:when completionCallbackType:AVAudioPlayerNodeCompletionDataConsumed completionHandler:plain(handler)];
}
- (void)scheduleFile:(AVAudioFile *)file atTime:(AVAudioTime *)when completionCallbackType:(AVAudioPlayerNodeCompletionCallbackType)type
    completionHandler:(AVAudioPlayerNodeCompletionHandler)handler {
    [self schedule:file from:0 frames:file.length atTime:when type:type handler:handler];
}
- (void)scheduleSegment:(AVAudioFile *)file startingFrame:(AVAudioFramePosition)start frameCount:(AVAudioFrameCount)frames atTime:(AVAudioTime *)when
      completionHandler:(AVAudioNodeCompletionHandler)handler {
    [self schedule:file from:start frames:frames atTime:when type:AVAudioPlayerNodeCompletionDataConsumed handler:plain(handler)];
}
- (void)scheduleSegment:(AVAudioFile *)file startingFrame:(AVAudioFramePosition)start frameCount:(AVAudioFrameCount)frames atTime:(AVAudioTime *)when
    completionCallbackType:(AVAudioPlayerNodeCompletionCallbackType)type completionHandler:(AVAudioPlayerNodeCompletionHandler)handler {
    [self schedule:file from:start frames:frames atTime:when type:type handler:handler];
}
- (void)schedule:(AVAudioFile *)file from:(int64_t)start frames:(int64_t)frames atTime:(AVAudioTime *)when type:(AVAudioPlayerNodeCompletionCallbackType)type
         handler:(AVAudioPlayerNodeCompletionHandler)handler {
    REQUIRE(file != nil);
    REQUIRE(start >= 0);
    BNPiece *p = [BNPiece new];
    p->from = MIN(start, file.length);
    p->frames = MIN(frames, file.length - p->from);
    p->fileRate = file.fileFormat.sampleRate;
    if (p->frames && ExtAudioFileOpenURL((__bridge CFURLRef)file.url, &p->file)) p->file = NULL; /* it is gone: over at once */
    read_as(p, [self outputFormatForBus:0]);
    [self schedule:p atTime:when options:0 type:type handler:handler];
}
/* A file is ready to be read when it was scheduled, and buffers are in memory. */
- (void)prepareWithFrameCount:(AVAudioFrameCount)frames {}

/* ---- playing ---- */

- (void)play { [self playAtTime:nil]; }
- (void)playAtTime:(AVAudioTime *)when {
    AVAudioEngine *_engine = self.engine;
    REQUIRE(_engine != nil);
    REQUIRE(_engine.isRunning);
    if (!self._bn_outputs.count) BNRaise(@"player started when in a disconnected state");
    pthread_mutex_lock(&_lock);
    if (!_playing) {
        _playing = YES;
        _waits = when.sampleTimeValid || when.hostTimeValid;
        _starts = _waits ? when : nil;
        _origin = _next - _time;
        if (_waits && when.sampleTimeValid) {
            const double rate = [self outputFormatForBus:0].sampleRate;
            _origin = MAX(_next, llround((double)when.sampleTime * rate / (when.sampleRate > 0 ? when.sampleRate : rate))) - _time;
        }
    }
    pthread_mutex_unlock(&_lock);
}
- (void)pause {
    pthread_mutex_lock(&_lock);
    _playing = NO;
    pthread_mutex_unlock(&_lock);
}
- (void)stop {
    pthread_mutex_lock(&_lock);
    _playing = NO;
    _time = 0;
    [self finish:_pieces.count after:0 moment:NULL];
    pthread_mutex_unlock(&_lock);
}
- (void)_bn_attached:(BNGraph *)graph {
    [super _bn_attached:graph];
    if (!graph) [self stop];
}
- (void)_bn_engineStopped { [self pause]; }
- (BOOL)isPlaying {
    pthread_mutex_lock(&_lock);
    const BOOL playing = _playing;
    pthread_mutex_unlock(&_lock);
    return playing;
}
- (AVAudioTime *)moved:(AVAudioTime *)time by:(int)sign {
    if (!time.sampleTimeValid) time = [time extrapolateTimeFromAnchor:self.lastRenderTime];
    const double rate = [self outputFormatForBus:0].sampleRate;
    pthread_mutex_lock(&_lock);
    const BOOL playing = _playing;
    const int64_t origin = _origin;
    pthread_mutex_unlock(&_lock);
    if (!playing || !time.sampleTimeValid) return nil;
    const int64_t sample = llround((double)time.sampleTime * rate / (time.sampleRate > 0 ? time.sampleRate : rate)) + sign * origin;
    return time.hostTimeValid ? [AVAudioTime timeWithHostTime:time.hostTime sampleTime:sample atRate:rate] : [AVAudioTime timeWithSampleTime:sample atRate:rate];
}
- (AVAudioTime *)nodeTimeForPlayerTime:(AVAudioTime *)time { return [self moved:time by:1]; }
- (AVAudioTime *)playerTimeForNodeTime:(AVAudioTime *)time { return [self moved:time by:-1]; }
@end
