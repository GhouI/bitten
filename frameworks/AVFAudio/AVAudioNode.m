/* The nodes of an engine but for the player, and how sound goes from one to the
 * next: a node keeps what one of its links has read and another has not, and
 * each link changes the rate and has a volume of its own. */
#import "AVAudioGraph.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

extern void bitten_stereo_gains(const AudioChannelLayout *, UInt32 size, UInt32 channels, float (*gains)[2]);

enum { NoInput = -10851, NoSuchComponent = -3000, NoMoreNow = 'wait', Quality = 'srcq', BestQuality = 0x7f };
#define HEARD_AFTER 0.09 /* seconds that the output has in hand (coreaudio/pulse.c) */

void BNRaise(NSString *reason) {
    @throw [NSException exceptionWithName:@"com.apple.coreaudio.avfaudio" reason:reason userInfo:nil];
}
BOOL BNFail(OSStatus status, NSString *what, NSError **error) {
    if (error) *error = [NSError errorWithDomain:@"com.apple.coreaudio.avfaudio" code:status userInfo:what ? @{NSLocalizedDescriptionKey : what} : nil];
    return NO;
}

/* ---- memory and formats ---------------------------------------------------------------- */

float *const *BNFloatsFor(BNFloats *f, UInt32 channels, size_t frames) {
    if (channels > f->channels || frames > f->room) {
        const UInt32 all = MAX(channels, f->channels);
        const size_t room = MAX(frames + frames / 2, f->room);
        f->channel = realloc(f->channel, all * sizeof *f->channel);
        for (UInt32 c = 0; c < all; c++) f->channel[c] = realloc(c < f->channels ? f->channel[c] : NULL, room * sizeof(float));
        f->channels = all;
        f->room = room;
    }
    return f->channel;
}
void BNFloatsFree(BNFloats *f) {
    for (UInt32 c = 0; c < f->channels; c++) free(f->channel[c]);
    free(f->channel);
    *f = (BNFloats){0};
}
AudioBufferList *BNList(uint8_t *storage, float *const *channel, UInt32 channels, UInt32 frames) {
    AudioBufferList *list = (AudioBufferList *)(void *)storage;
    list->mNumberBuffers = channels;
    for (UInt32 c = 0; c < channels; c++) list->mBuffers[c] = (AudioBuffer){1, frames * (UInt32)sizeof(float), channel[c]};
    return list;
}
AVAudioFormat *BNStandard(AVAudioFormat *f) {
    if (!f || f.standard) return f;
    return f.channelLayout ? [[AVAudioFormat alloc] initStandardFormatWithSampleRate:f.sampleRate channelLayout:f.channelLayout]
                           : [[AVAudioFormat alloc] initStandardFormatWithSampleRate:f.sampleRate channels:f.channelCount];
}
BNConverterRef BNConverterFor(AVAudioFormat *from, AVAudioFormat *to) {
    BNConverterRef made = NULL;
    if (AudioConverterNew(from.streamDescription, to.streamDescription, &made)) return NULL;
    AudioConverterSetProperty(made, Quality, sizeof(UInt32), &(UInt32){BestQuality});
    return made;
}
struct once { const AudioBufferList *list; UInt32 frames; };
static OSStatus give_once(BNConverterRef c, UInt32 *frames, AudioBufferList *list, AudioStreamPacketDescription **descriptions, void *context) {
    struct once *once = context;
    if (!once->frames) {
        *frames = 0;
        return NoMoreNow;
    }
    for (UInt32 i = 0; i < list->mNumberBuffers && i < once->list->mNumberBuffers; i++) list->mBuffers[i] = once->list->mBuffers[i];
    *frames = once->frames;
    once->frames = 0;
    return 0;
}
UInt32 BNConvert(BNConverterRef c, const AudioBufferList *from, UInt32 frames, AudioBufferList *to, UInt32 room) {
    struct once once = {from, frames};
    if (!c || !frames) return 0;
    AudioConverterFillComplexBuffer(c, give_once, &once, &room, to, NULL);
    return room;
}

/* ---- taps --------------------------------------------------------------------------------- */

@interface BNTap : NSObject {
@package
    AVAudioNodeTapBlock block;
    AVAudioFrameCount size;
    AVAudioFormat *asked;
    dispatch_queue_t queue;
    AVAudioPCMBuffer *filling;
    int64_t first;         /* the frame that it starts with */
    UInt64 host;
    /* below here only on the queue */
    BNConverterRef converter;
    AVAudioFormat *from;
    int64_t follows, given;
}
@property (atomic) BOOL removed;
@end
@implementation BNTap
- (void)dealloc {
    if (converter) AudioConverterDispose(converter);
    dispatch_release(queue);
}
- (void)take:(float *const *)channel frames:(UInt32)frames format:(AVAudioFormat *)format position:(int64_t)position host:(UInt64)when {
    for (UInt32 done = 0; done < frames;) {
        if (filling && (first + filling.frameLength != position + done || ![filling.format isEqual:format])) filling = nil;
        if (!filling) {
            filling = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:size];
            first = position + done;
            host = when ? when + (UInt64)(done / format.sampleRate * 1e9) : 0;
        }
        const UInt32 had = filling.frameLength, n = MIN(frames - done, size - had);
        for (UInt32 c = 0; c < format.channelCount; c++) memcpy(filling.floatChannelData[c] + had, channel[c] + done, n * sizeof(float));
        filling.frameLength = had + n;
        done += n;
        if (had + n < size) break;
        AVAudioPCMBuffer *full = filling;
        const int64_t at = first;
        const UInt64 then = host;
        filling = nil;
        dispatch_async(queue, ^{ [self give:full position:at host:then]; });
    }
}
- (void)give:(AVAudioPCMBuffer *)buffer position:(int64_t)position host:(UInt64)when {
    if (self.removed) return;
    if (asked && ![asked isEqual:buffer.format]) {
        const double times = asked.sampleRate / buffer.format.sampleRate;
        if (![from isEqual:buffer.format] || follows != position) {
            if (converter) AudioConverterDispose(converter);
            converter = BNConverterFor(from = buffer.format, asked);
            given = llround((double)position * times);
        }
        follows = position + buffer.frameLength;
        const UInt32 room = (UInt32)ceil(buffer.frameLength * times) + 256;
        AVAudioPCMBuffer *made = [[AVAudioPCMBuffer alloc] initWithPCMFormat:asked frameCapacity:room];
        made.frameLength = room;
        made.frameLength = BNConvert(converter, buffer.audioBufferList, buffer.frameLength, made.mutableAudioBufferList, room);
        if (when) when += (UInt64)(int64_t)llround(((double)given / asked.sampleRate - (double)position / buffer.format.sampleRate) * 1e9);
        position = given;
        given += made.frameLength;
        buffer = made;
        if (!buffer.frameLength) return;
    }
    const double rate = buffer.format.sampleRate;
    block(buffer, when ? [AVAudioTime timeWithHostTime:when sampleTime:position atRate:rate] : [AVAudioTime timeWithSampleTime:position atRate:rate]);
}
@end

/* ---- from node to node ------------------------------------------------------------------- */

@implementation BNLink
- (instancetype)init {
    if ((self = [super init])) self.volume = 1;
    return self;
}
- (void)dealloc {
    if (converter) AudioConverterDispose(converter);
    BNFloatsFree(&mixing);
    BNFloatsFree(&feeding);
    free(gains);
}
@end

static UInt64 host_of(int64_t position, double rate, const BNMoment *m) {
    return m->host ? m->host + (UInt64)(int64_t)llround(((double)position / rate - m->at / m->rate) * 1e9) : 0;
}
static AVAudioTime *time_of(int64_t position, double rate, const BNMoment *m) {
    return m->host ? [AVAudioTime timeWithHostTime:host_of(position, rate, m) sampleTime:position atRate:rate] : [AVAudioTime timeWithSampleTime:position atRate:rate];
}
/* The first time a node is read in a turn: what all have read goes. A node that
 * was not read in the turn before starts anew where the engine is. */
static void begin(AVAudioNode *n, AVAudioFormat *format, const BNMoment *m) {
    const double rate = format.sampleRate;
    const UInt32 channels = format.channelCount;
    if (n->_bn_turn + 1 == m->turn && n->_bn_rate == rate && n->_bn_channels == channels) {
        int64_t keep = n->_bn_end;
        for (BNLink *l in n._bn_outputs) if (l->turn == n->_bn_turn) keep = MIN(keep, l->next);
        const size_t gone = (size_t)(keep - n->_bn_first), left = (size_t)(n->_bn_end - keep);
        for (UInt32 c = 0; gone && left && c < channels; c++) memmove(n->_bn_held.channel[c], n->_bn_held.channel[c] + gone, left * sizeof(float));
        n->_bn_first = keep;
    } else {
        for (BNLink *l in n._bn_outputs) l->turn = 0;
        n->_bn_first = n->_bn_end = llround(m->at * rate / m->rate);
        n->_bn_rate = rate;
        n->_bn_channels = channels;
    }
    n->_bn_turn = m->turn;
    if (!n._bn_records) n._bn_rendered = time_of(n->_bn_end, rate, m);
}
static void read_node(BNLink *l, UInt32 frames, float *const *to, const BNMoment *m) {
    AVAudioNode *n = l->source;
    const UInt32 channels = n->_bn_channels;
    const int64_t more = l->next + frames - n->_bn_end;
    if (more > 0) {
        const size_t had = (size_t)(n->_bn_end - n->_bn_first);
        float *const *held = BNFloatsFor(&n->_bn_held, channels, had + (size_t)more), *end[channels];
        for (UInt32 c = 0; c < channels; c++) end[c] = held[c] + had;
        AVAudioFormat *format = BNStandard(n._bn_output);
        [n _bn_render:(UInt32)more into:end format:format position:n->_bn_end moment:m];
        if (!n._bn_records) [n._bn_tap take:end frames:(UInt32)more format:format position:n->_bn_end host:host_of(n->_bn_end, n->_bn_rate, m)];
        n->_bn_end += more;
    }
    for (UInt32 c = 0; c < channels; c++) memcpy(to[c], n->_bn_held.channel[c] + (l->next - n->_bn_first), frames * sizeof(float));
    l->next += frames;
}
struct reading { __unsafe_unretained BNLink *link; const BNMoment *moment; };
static OSStatus feed(BNConverterRef c, UInt32 *frames, AudioBufferList *list, AudioStreamPacketDescription **descriptions, void *context) {
    struct reading *r = context;
    const UInt32 channels = r->link->source->_bn_channels;
    float *const *to = BNFloatsFor(&r->link->feeding, channels, *frames);
    read_node(r->link, *frames, to, r->moment);
    BNList((uint8_t *)list, to, channels, *frames);
    return 0;
}
/* The next frames at a rate, in the channels that the source has; how many those are. */
static UInt32 read_link(BNLink *l, UInt32 frames, double rate, float *const **out, const BNMoment *m) {
    AVAudioFormat *format = l->source._bn_output;
    if (l->source->_bn_turn != m->turn) begin(l->source, format, m);
    if (l->turn != m->turn) {
        if (l->turn + 1 != m->turn || l->from != l->source->_bn_rate || l->to != rate) {
            l->next = l->source->_bn_first;
            if (l->converter) AudioConverterDispose(l->converter);
            l->converter = NULL;
            l->in = 0;
        }
        l->turn = m->turn;
        l->from = l->source->_bn_rate;
        l->to = rate;
    }
    const UInt32 channels = l->source->_bn_channels;
    float *const *to = *out = BNFloatsFor(&l->mixing, channels, frames);
    if (l->from == rate) {
        read_node(l, frames, to, m);
        return channels;
    }
    if (!l->converter) {
        AVAudioFormat *from = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:l->from channels:channels];
        l->converter = BNConverterFor(from, [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:channels]);
    }
    struct reading reading = {l, m};
    BNListStorage storage;
    UInt32 made = l->converter ? frames : 0;
    if (made) AudioConverterFillComplexBuffer(l->converter, feed, &reading, &made, BNList(storage, to, channels, frames), NULL);
    for (UInt32 c = 0; c < channels; c++) memset(to[c] + made, 0, (frames - made) * sizeof(float));
    return channels;
}
/* How loud each channel that comes in is in each that goes out. The balance only takes away. */
static void levels(AVAudioFormat *from, UInt32 in, UInt32 out, float volume, float pan, float *gains) {
    float sides[in][2];
    AVAudioChannelLayout *layout = from.channelLayout;
    const AudioChannelLayout *l = layout.layout;
    const UInt32 more = l && l->mNumberChannelDescriptions > 1 ? l->mNumberChannelDescriptions - 1 : 0;
    bitten_stereo_gains(l, (UInt32)(sizeof *l + more * sizeof(AudioChannelDescription)), in, sides);
    for (UInt32 i = 0; i < in; i++)
        for (UInt32 o = 0; o < out; o++) {
            float g = in == 1 ? 1 : in == out ? i == o : out == 1 ? (sides[i][0] + sides[i][1]) / 2 : out == 2 ? sides[i][o] : i == o;
            if (out == 2) g *= fminf(1, o ? 1 + pan : 1 - pan);
            gains[i * out + o] = g * volume;
        }
}
/* All that goes into a node. Levels that have changed are reached at the end, for a jump would be heard. */
static void mix(AVAudioNode *node, UInt32 frames, AVAudioFormat *as, float *const *to, BOOL mixes, const BNMoment *m) {
    const UInt32 out = as.channelCount;
    for (UInt32 o = 0; o < out; o++) memset(to[o], 0, frames * sizeof(float));
    for (BNLink *l in node._bn_inputs) {
        float *const *sound;
        const UInt32 in = read_link(l, frames, as.sampleRate, &sound, m);
        float now[in * out];
        levels(l->source._bn_output, in, out, mixes ? l.volume : 1, mixes ? l.pan : 0, now);
        if (l->in != in || l->out != out) {
            l->gains = realloc(l->gains, sizeof now);
            memcpy(l->gains, now, sizeof now);
            l->in = in;
            l->out = out;
        }
        for (UInt32 i = 0; i < in; i++)
            for (UInt32 o = 0; o < out; o++) {
                const float was = l->gains[i * out + o], is = now[i * out + o], *s = sound[i];
                float *t = to[o];
                if (was == is && is) for (UInt32 k = 0; k < frames; k++) t[k] += s[k] * is;
                else if (was != is) for (UInt32 k = 0; k < frames; k++) t[k] += s[k] * (was + (is - was) * (float)(k + 1) / (float)frames);
            }
        memcpy(l->gains, now, sizeof now);
    }
}

/* ---- nodes ----------------------------------------------------------------------------------- */

@implementation AVAudioNode {
    _Atomic float _volume, _pan; /* another thread may be connecting it */
}
- (instancetype)init {
    if ((self = [super init])) {
        _volume = 1;
        self._bn_inputs = self._bn_outputs = @[];
    }
    return self;
}
- (void)dealloc { BNFloatsFree(&_bn_held); }
- (AVAudioEngine *)engine { return self._bn_engine; }
- (NSUInteger)numberOfInputs { return 1; }
- (NSUInteger)numberOfOutputs { return 1; }
- (AVAudioFormat *)_bn_output { return self._bn_format ?: [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100 channels:2]; }
- (AVAudioFormat *)outputFormatForBus:(AVAudioNodeBus)bus { return self._bn_output; }
- (AVAudioFormat *)inputFormatForBus:(AVAudioNodeBus)bus {
    for (BNLink *l in self._bn_inputs) if (l->bus == bus) return l->source._bn_output;
    return self._bn_output;
}
- (NSString *)nameForInputBus:(AVAudioNodeBus)bus { return nil; }
- (NSString *)nameForOutputBus:(AVAudioNodeBus)bus { return nil; }
- (AVAudioTime *)lastRenderTime { return self._bn_engine.running ? self._bn_rendered : nil; }
- (NSTimeInterval)latency { return 0; }
- (NSTimeInterval)outputPresentationLatency { return HEARD_AFTER; }
- (void)reset {}
- (BOOL)_bn_records { return NO; }
- (void)_bn_attached:(BNGraph *)graph { self._bn_graph = graph; }
- (void)_bn_engineStopped {}
- (void)_bn_render:(UInt32)frames into:(float *const *)to format:(AVAudioFormat *)format position:(int64_t)position moment:(const BNMoment *)moment {
    for (UInt32 c = 0; c < format.channelCount; c++) memset(to[c], 0, frames * sizeof(float));
}
static BOOL valid(AVAudioFormat *f) { return f.sampleRate > 0 && f.channelCount && f.channelCount <= 64 && f.streamDescription->mFormatID == kAudioFormatLinearPCM; }
#define IsFormatSampleRateAndChannelCountValid valid
- (void)installTapOnBus:(AVAudioNodeBus)bus bufferSize:(AVAudioFrameCount)size format:(AVAudioFormat *)format block:(AVAudioNodeTapBlock)block {
    REQUIRE(bus < self.numberOfOutputs);
    REQUIRE(block != nil);
    REQUIRE(IsFormatSampleRateAndChannelCountValid(format ?: [self outputFormatForBus:bus]));
    BNTap *tap = [BNTap new];
    tap->block = [block copy];
    tap->size = size ?: 4096;
    tap->asked = format;
    tap->queue = dispatch_queue_create("com.bitten.audio-tap", NULL);
    BOOL had;
    @synchronized(self) {
        if (!(had = self._bn_tap != nil)) self._bn_tap = tap;
    }
    if (had) BNRaise(@"required condition is false: nullptr == Tap()");
}
- (void)removeTapOnBus:(AVAudioNodeBus)bus {
    @synchronized(self) {
        self._bn_tap.removed = YES;
        self._bn_tap = nil;
    }
}
- (float)volume { return _volume; }
- (void)setVolume:(float)volume {
    _volume = volume;
    for (BNLink *l in self._bn_outputs) l.volume = volume;
}
- (float)pan { return _pan; }
- (void)setPan:(float)pan {
    _pan = fminf(fmaxf(pan, -1), 1);
    for (BNLink *l in self._bn_outputs) l.pan = _pan;
}
- (AVAudioMixingDestination *)destinationForMixer:(AVAudioNode *)mixer bus:(AVAudioNodeBus)bus {
    for (BNLink *l in self._bn_outputs)
        if (l->into == mixer && l->bus == bus && [mixer isKindOfClass:AVAudioMixerNode.class]) return [[AVAudioMixingDestination alloc] initBNWithLink:l];
    return nil;
}
@end

@implementation AVAudioConnectionPoint
- (instancetype)initWithNode:(AVAudioNode *)node bus:(AVAudioNodeBus)bus {
    if ((self = [super init])) {
        _node = node;
        _bus = bus;
    }
    return self;
}
@end
@implementation AVAudioMixingDestination {
    BNLink *_link;
}
- (instancetype)initBNWithLink:(BNLink *)link {
    if ((self = [super init])) {
        _link = link;
        _connectionPoint = [[AVAudioConnectionPoint alloc] initWithNode:link->into bus:link->bus];
    }
    return self;
}
- (float)volume { return _link.volume; }
- (void)setVolume:(float)volume { _link.volume = volume; }
- (float)pan { return _link.pan; }
- (void)setPan:(float)pan { _link.pan = fminf(fmaxf(pan, -1), 1); }
- (AVAudioMixingDestination *)destinationForMixer:(AVAudioNode *)mixer bus:(AVAudioNodeBus)bus { return _link->into == mixer && _link->bus == bus ? self : nil; }
@end

@implementation AVAudioMixerNode {
    _Atomic float _output;
    float _applied; /* the volume, up to the frame `_next` */
    int64_t _next;
}
- (instancetype)init {
    if ((self = [super init])) {
        _output = 1;
        _next = -1;
    }
    return self;
}
/* Until it is told otherwise it makes what the engine is to give, so that nothing is converted twice. */
- (AVAudioFormat *)_bn_output { return self._bn_format ?: BNStandard(self._bn_graph.format) ?: [super _bn_output]; }
- (float)outputVolume { return _output; }
- (void)setOutputVolume:(float)volume { _output = volume; }
- (AVAudioNodeBus)nextAvailableInputBus {
    NSMutableIndexSet *used = [NSMutableIndexSet indexSet];
    for (BNLink *l in self._bn_inputs) [used addIndex:l->bus];
    AVAudioNodeBus bus = 0;
    while ([used containsIndex:bus]) bus++;
    return bus;
}
- (NSUInteger)numberOfInputs {
    NSUInteger most = 1;
    for (BNLink *l in self._bn_inputs) most = MAX(most, l->bus + 1);
    return most;
}
- (void)_bn_render:(UInt32)frames into:(float *const *)to format:(AVAudioFormat *)format position:(int64_t)position moment:(const BNMoment *)moment {
    const float is = _output, was = position == _next ? _applied : is;
    mix(self, frames, format, to, YES, moment);
    for (UInt32 c = 0; (is != 1 || was != 1) && c < format.channelCount; c++)
        for (UInt32 k = 0; k < frames; k++) to[c][k] *= was == is ? is : was + (is - was) * (float)(k + 1) / (float)frames;
    _applied = is;
    _next = position + frames;
}
@end

@implementation AVAudioIONode
- (NSTimeInterval)presentationLatency { return HEARD_AFTER; }
- (AudioUnit)audioUnit { return NULL; }
- (BOOL)isVoiceProcessingEnabled { return NO; }
- (BOOL)setVoiceProcessingEnabled:(BOOL)enabled error:(NSError **)error {
    return !enabled || BNFail(NoSuchComponent, @"Voice processing is not available.", error);
}
@end
@implementation AVAudioOutputNode
- (NSUInteger)numberOfOutputs { return 0; }
- (AVAudioFormat *)_bn_output { return self._bn_graph.format ?: [super _bn_output]; }
- (AudioUnit)audioUnit {
    BNGraph *graph = self._bn_graph;
    return graph ? graph->unit : NULL;
}
- (void)_bn_render:(UInt32)frames into:(float *const *)to format:(AVAudioFormat *)format position:(int64_t)position moment:(const BNMoment *)moment {
    mix(self, frames, format, to, NO, moment);
    self._bn_rendered = time_of(position, moment->rate, moment);
}
@end

/* The microphone gives its frames on a thread of its own, and a tap has them from there, all of
 * them. The output, which has a clock of its own and asks for many at once, takes them out of a queue. It
 * starts to when some are in hand, and with more in hand after they ran out. */
#define LEAST_IN_HAND 0.04
#define MOST_IN_HAND 0.2
#define TOO_MANY 0.3 /* seconds: then the oldest are left out */
@implementation AVAudioInputNode {
    AVAudioIONodeInputBlock _block;
    BNConverterRef _converter;
    BNFloats _queue;
    size_t _queued;
    BOOL _anew, _flows;
    double _hand;
    int64_t _position; /* of the next frame that comes in, */
    UInt64 _due;       /* and when that would be, if nothing stopped */
}
- (instancetype)init {
    if ((self = [super init])) _hand = LEAST_IN_HAND;
    return self;
}
- (void)dealloc {
    if (_converter) AudioConverterDispose(_converter);
    BNFloatsFree(&_queue);
}
- (NSUInteger)numberOfInputs { return 0; }
- (NSTimeInterval)presentationLatency { return 0; }
- (AudioUnit)audioUnit {
    BNGraph *graph = self._bn_graph;
    return graph ? graph->microphone : NULL;
}
- (BOOL)_bn_records { return !self._bn_graph.manual; }
- (BOOL)_bn_used { return self._bn_outputs.count || self._bn_tap; }
- (BOOL)_bn_present { return self._bn_records ? self._bn_graph.heard != nil : _block != nil; }
- (AVAudioFormat *)_bn_output {
    BNGraph *graph = self._bn_graph;
    return (!graph.manual ? graph.heard : _block ? self._bn_format : nil) ?: [[AVAudioFormat alloc] initBNWithNothing];
}
- (void)_bn_listenAnew { _anew = YES; }
- (void)leaveOut:(size_t)frames {
    for (UInt32 c = 0; c < _queue.channels; c++) memmove(_queue.channel[c], _queue.channel[c] + frames, (_queued - frames) * sizeof(float));
    _queued -= frames;
}
- (void)_bn_record:(float *const *)channel frames:(UInt32)frames format:(AVAudioFormat *)format host:(UInt64)host {
    const double rate = format.sampleRate;
    if (_anew) {
        if (_due && host > _due) _position += llround((double)(host - _due) / 1e9 * rate);
        _queued = 0;
        _anew = _flows = NO;
    }
    self._bn_rendered = [AVAudioTime timeWithHostTime:host sampleTime:_position atRate:rate];
    [self._bn_tap take:channel frames:frames format:format position:_position host:host];
    _position += frames;
    _due = host + (UInt64)(frames / rate * 1e9);
    if (!self._bn_outputs.count) return;
    float *const *to = BNFloatsFor(&_queue, format.channelCount, _queued + frames);
    for (UInt32 c = 0; c < format.channelCount; c++) memcpy(to[c] + _queued, channel[c], frames * sizeof(float));
    _queued += frames;
    if (_queued > (size_t)(TOO_MANY * rate)) [self leaveOut:_queued - (size_t)(_hand * rate)];
}
- (void)take:(UInt32)frames into:(float *const *)to format:(AVAudioFormat *)format {
    if (!_flows) _flows = _queued >= frames + (size_t)(_hand * format.sampleRate);
    const UInt32 n = _flows ? (UInt32)MIN(frames, _queued) : 0;
    for (UInt32 c = 0; c < format.channelCount; c++) {
        if (n) memcpy(to[c], _queue.channel[c], n * sizeof(float));
        memset(to[c] + n, 0, (frames - n) * sizeof(float));
    }
    if (n) [self leaveOut:n];
    if (!_flows || n == frames) return;
    _flows = NO;
    _hand = fmin(_hand * 1.5, MOST_IN_HAND);
}
- (void)removeTapOnBus:(AVAudioNodeBus)bus {
    [super removeTapOnBus:bus];
    [self._bn_graph listen];
}
- (void)installTapOnBus:(AVAudioNodeBus)bus bufferSize:(AVAudioFrameCount)size format:(AVAudioFormat *)format block:(AVAudioNodeTapBlock)block {
    REQUIRE(self._bn_present || !self._bn_engine.running); /* which would never call it */
    [super installTapOnBus:bus bufferSize:size format:format block:block];
    [self._bn_graph listen];
}
- (BOOL)setManualRenderingInputPCMFormat:(AVAudioFormat *)format inputBlock:(AVAudioIONodeInputBlock)block {
    BNGraph *graph = self._bn_graph;
    if (!graph.manual || graph.running || !valid(format) || !block) return NO;
    self._bn_format = format;
    _block = [block copy];
    if (_converter) AudioConverterDispose(_converter);
    _converter = BNConverterFor(format, BNStandard(format));
    return YES;
}
- (void)_bn_render:(UInt32)frames into:(float *const *)to format:(AVAudioFormat *)format position:(int64_t)position moment:(const BNMoment *)moment {
    if (self._bn_records) {
        [self take:frames into:to format:format];
        return;
    }
    AVAudioFormat *theirs = self._bn_format;
    const AudioBufferList *given = theirs && _block ? _block(frames) : NULL;
    BNListStorage storage;
    UInt32 n = 0;
    if (given) n = BNConvert(_converter, given, MIN(frames, given->mBuffers[0].mDataByteSize / theirs.streamDescription->mBytesPerFrame), BNList(storage, to, format.channelCount, frames), frames);
    for (UInt32 c = 0; c < format.channelCount; c++) memset(to[c] + n, 0, (frames - n) * sizeof(float));
    if (n < frames) self._bn_graph->starved = YES;
}
@end

@implementation AVAudioSourceNode {
    AVAudioSourceNodeRenderBlock _render;
    AVAudioFormat *_given, *_made;
    BNConverterRef _converter;
    AVAudioPCMBuffer *_buffer;
    int64_t _next;
    double _asked;
    const BNMoment *_moment;
}
- (instancetype)initWithRenderBlock:(AVAudioSourceNodeRenderBlock)block {
    if ((self = [super init])) _render = [block copy];
    return self;
}
- (instancetype)initWithFormat:(AVAudioFormat *)format renderBlock:(AVAudioSourceNodeRenderBlock)block {
    if ((self = [self initWithRenderBlock:block])) _given = format;
    return self;
}
- (void)dealloc {
    if (_converter) AudioConverterDispose(_converter);
}
- (NSUInteger)numberOfInputs { return 0; }
- (AVAudioFormat *)_bn_output { return self._bn_format ?: BNStandard(_given) ?: [super _bn_output]; }
- (void)ask:(UInt32)frames list:(AudioBufferList *)list rate:(double)rate {
    AudioTimeStamp when = {.mSampleTime = _asked, .mRateScalar = 1, .mFlags = kAudioTimeStampSampleTimeValid | 1 << 2 /* rate */};
    if ((when.mHostTime = host_of(llround(_asked), rate, _moment))) when.mFlags |= kAudioTimeStampHostTimeValid;
    BNListStorage kept; /* the block may change the list */
    const UInt32 count = list->mNumberBuffers;
    memcpy(kept, list, sizeof(UInt32) * 2 + count * sizeof *list->mBuffers);
    const AudioBufferList *mine = (const AudioBufferList *)(const void *)kept;
    for (UInt32 i = 0; i < count; i++) memset(mine->mBuffers[i].mData, 0, mine->mBuffers[i].mDataByteSize);
    BOOL silent = NO;
    const OSStatus status = _render ? _render(&silent, &when, frames, list) : 0;
    for (UInt32 i = 0; i < count; i++) {
        const AudioBuffer own = mine->mBuffers[i], theirs = list->mBuffers[i];
        if (silent || status || !theirs.mData) memset(own.mData, 0, own.mDataByteSize);
        else if (theirs.mData != own.mData) memcpy(own.mData, theirs.mData, MIN(own.mDataByteSize, theirs.mDataByteSize));
        list->mBuffers[i] = own;
    }
    _asked += frames;
}
static OSStatus ask(BNConverterRef c, UInt32 *frames, AudioBufferList *list, AudioStreamPacketDescription **descriptions, void *context) {
    AVAudioSourceNode *n = (__bridge AVAudioSourceNode *)context;
    if (n->_buffer.frameCapacity < *frames) n->_buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:n->_given frameCapacity:*frames * 2];
    n->_buffer.frameLength = *frames;
    [n ask:*frames list:n->_buffer.mutableAudioBufferList rate:n->_given.sampleRate];
    memcpy(list->mBuffers, n->_buffer.audioBufferList->mBuffers, n->_buffer.audioBufferList->mNumberBuffers * sizeof *list->mBuffers);
    return 0;
}
- (void)_bn_render:(UInt32)frames into:(float *const *)to format:(AVAudioFormat *)format position:(int64_t)position moment:(const BNMoment *)moment {
    const UInt32 channels = format.channelCount;
    const BOOL plain = !_given || (_given.standard && _given.sampleRate == format.sampleRate && _given.channelCount == channels);
    const BOOL anew = position != _next || ![format isEqual:_made];
    if (anew) _asked = plain ? (double)position : round((double)position * _given.sampleRate / format.sampleRate);
    if (anew && !plain) {
        if (_converter) AudioConverterDispose(_converter);
        _converter = BNConverterFor(_given, format);
    }
    _made = format;
    _next = position + frames;
    _moment = moment;
    BNListStorage storage;
    AudioBufferList *list = BNList(storage, to, channels, frames);
    if (plain) [self ask:frames list:list rate:format.sampleRate];
    else {
        UInt32 n = _converter ? frames : 0;
        if (n) AudioConverterFillComplexBuffer(_converter, ask, (__bridge void *)self, &n, list, NULL);
        for (UInt32 c = 0; c < channels; c++) memset(to[c] + n, 0, (frames - n) * sizeof(float));
    }
    _moment = NULL;
}
@end

@implementation AVAudioUnit
+ (void)instantiateWithComponentDescription:(AudioComponentDescription)what options:(UInt32)options completionHandler:(void (^)(__kindof AVAudioUnit *, NSError *))handler {
    handler = [handler copy];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ handler(nil, [NSError errorWithDomain:NSOSStatusErrorDomain code:NoSuchComponent userInfo:nil]); });
}
@end
