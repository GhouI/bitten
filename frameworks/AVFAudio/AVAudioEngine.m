/* AVAudioEngine: a graph of nodes that an output unit plays, or that the program
 * renders by hand. Both go through the same frames. */
#import "AVAudioGraph.h"
#include <math.h>
#include <string.h>

struct component { UInt32 type, subtype, maker, flags, mask; };
struct address { UInt32 selector, scope, element; };
struct callback { OSStatus (*call)(void *, UInt32 *, const AudioTimeStamp *, UInt32 bus, UInt32 frames, AudioBufferList *); void *context; };
extern void *AudioComponentFindNext(void *, const struct component *);
extern OSStatus AudioComponentInstanceNew(void *, AudioUnit *), AudioComponentInstanceDispose(AudioUnit);
extern OSStatus AudioUnitSetProperty(AudioUnit, UInt32 property, UInt32 scope, UInt32 element, const void *, UInt32 size);
extern OSStatus AudioUnitInitialize(AudioUnit), AudioOutputUnitStart(AudioUnit), AudioOutputUnitStop(AudioUnit);
extern OSStatus AudioUnitRender(AudioUnit, UInt32 *flags, const AudioTimeStamp *, UInt32 bus, UInt32 frames, AudioBufferList *);
extern OSStatus AudioObjectGetPropertyData(UInt32 object, const struct address *, UInt32, const void *, UInt32 *size, void *);

NSNotificationName const AVAudioEngineConfigurationChangeNotification = @"AVAudioEngineConfigurationChangeNotification";
enum { ParamError = -50, FormatNotSupported = -10868, NoInput = -10851, TooManyFrames = -10874, NotStarted = -10875 };
#define AnyBus ((AVAudioNodeBus)NSNotFound) /* the first of a mixer's that is free */

/* ---- the devices -------------------------------------------------------------------------- */

static OSStatus play(void *context, UInt32 *flags, const AudioTimeStamp *when, UInt32 bus, UInt32 frames, AudioBufferList *out);
static OSStatus record(void *context, UInt32 *flags, const AudioTimeStamp *when, UInt32 bus, UInt32 frames, AudioBufferList *none);
@implementation BNGraph
- (instancetype)init {
    if (!(self = [super init])) return nil;
    pthread_mutexattr_t again;
    pthread_mutexattr_init(&again);
    pthread_mutexattr_settype(&again, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&lock, &again);
    pthread_mutexattr_destroy(&again);
    units = dispatch_queue_create("com.bitten.audio-engine", NULL);
    moment.turn = 2;
    [self ask];
    moment.rate = self.hardware.sampleRate;
    return self;
}
- (void)dealloc {
    if (unit) AudioComponentInstanceDispose(unit);
    if (microphone) AudioComponentInstanceDispose(microphone);
    if (converter) AudioConverterDispose(converter);
    BNFloatsFree(&mixed);
    BNFloatsFree(&recorded);
    pthread_mutex_destroy(&lock);
    dispatch_release(units);
}
/* What the device is like. It may be told another rate. */
static UInt32 device(UInt32 which, double *rate) {
    const struct address standard = {which, 'glob', 0}, nominal = {'nsrt', 'glob', 0};
    UInt32 device = 0, size = sizeof device, room = sizeof *rate;
    if (AudioObjectGetPropertyData(1, &standard, 0, NULL, &size, &device) || AudioObjectGetPropertyData(device, &nominal, 0, NULL, &room, rate)) return 0;
    return device;
}
- (void)ask {
    double rate = 0;
    device('dOut', &rate);
    if (rate != self.hardware.sampleRate) self.hardware = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate > 0 ? rate : 48000 channels:2];
}
- (AVAudioFormat *)format { return self.manual ?: self.hardware; }
- (void)askMicrophone {
    double rate = 0;
    const BOOL there = device('dIn ', &rate) != 0;
    if (!there || rate != self.heard.sampleRate) self.heard = there ? [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate channels:2] : nil;
}
static AudioUnit new_unit(void) {
    const struct component any = {'auou', 'ahal', 'appl', 0, 0};
    void *component = AudioComponentFindNext(NULL, &any);
    AudioUnit made = NULL;
    return component && !AudioComponentInstanceNew(component, &made) ? made : NULL;
}
- (void)makeUnit {
    const struct callback render = {play, (__bridge void *)self}; /* the unit goes before the graph does */
    if ((unit = new_unit())) AudioUnitSetProperty(unit, 23 /* render callback */, 1, 0, &render, sizeof render);
}
- (void)makeMicrophone {
    const struct callback taken = {record, (__bridge void *)self};
    const UInt32 on = 1, off = 0, from = device('dIn ', &(double){0});
    [self askMicrophone];
    if (!self.heard || !(microphone = new_unit())) return;
    AudioUnitSetProperty(microphone, 2003 /* enable */, 2, 0, &off, sizeof off);
    AudioUnitSetProperty(microphone, 2003, 1, 1, &on, sizeof on);
    AudioUnitSetProperty(microphone, 2000 /* device */, 0, 0, &from, sizeof from);
    AudioUnitSetProperty(microphone, 2005 /* input callback */, 0, 0, &taken, sizeof taken);
}
/* On the queue, as the next. */
- (OSStatus)startPlaying {
    pthread_mutex_lock(&lock);
    const AudioStreamBasicDescription stereo = {moment.rate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0};
    const BOOL wanted = self.running && !self.manual && output && unit; /* or it was stopped meanwhile */
    pthread_mutex_unlock(&lock);
    if (!wanted || playing) return 0;
    AudioUnitSetProperty(unit, 8 /* stream format */, 1, 0, &stereo, sizeof stereo);
    const OSStatus status = AudioUnitInitialize(unit) ?: AudioOutputUnitStart(unit);
    playing = !status;
    return status;
}
- (OSStatus)listenOrNot {
    pthread_mutex_lock(&lock);
    AVAudioFormat *format = self.heard;
    const BOOL wanted = self.running && !self.manual && microphone && format && input._bn_used;
    if (wanted && !listening) [input _bn_listenAnew];
    pthread_mutex_unlock(&lock);
    if (wanted == listening) return 0;
    if ((listening = wanted)) {
        AudioUnitSetProperty(microphone, 8, 2, 1, format.streamDescription, sizeof(AudioStreamBasicDescription));
        const OSStatus status = AudioUnitInitialize(microphone) ?: AudioOutputUnitStart(microphone);
        listening = !status;
        return status;
    }
    AudioOutputUnitStop(microphone);
    return 0;
}
- (void)listen {
    pthread_mutex_lock(&lock);
    const BOOL may = microphone != NULL;
    pthread_mutex_unlock(&lock);
    if (may) dispatch_async(units, ^{ [self listenOrNot]; });
}
/* With the lock. */
- (void)render:(UInt32)frames format:(AVAudioFormat *)format into:(float *const *)to host:(UInt64)host {
    const BNMoment now = {moment.turn, moment.at, moment.rate, host, host ? 0.09 : 0};
    renderer = pthread_self();
    rendering = YES;
    @autoreleasepool {
        [output _bn_render:frames into:to format:format position:llround(now.at) moment:&now];
    }
    rendering = NO;
    if (moment.turn != now.turn) return; /* a block stopped the engine */
    moment.at += frames;
    moment.turn++;
}
/* What is held of the nodes' sound, and the state of the filters, is of no use any more. */
- (void)startAnew { moment.turn += 2; }
- (AVAudioEngineManualRenderingStatus)renderByHand:(UInt32)frames list:(AudioBufferList *)list error:(OSStatus *)error {
    AVAudioEngineManualRenderingStatus status = AVAudioEngineManualRenderingStatusError;
    OSStatus why = 0;
    pthread_mutex_lock(&lock);
    AVAudioFormat *format = self.manual;
    const UInt32 each = format ? format.streamDescription->mBytesPerFrame : 1, count = format.interleaved ? 1 : format.channelCount;
    if (!format) why = AVAudioEngineManualRenderingErrorInvalidMode;
    else if (!self.running) why = AVAudioEngineManualRenderingErrorNotRunning;
    else if (frames > most) why = TooManyFrames;
    else if (!list || list->mNumberBuffers != count) why = ParamError;
    for (UInt32 i = 0; !why && i < count; i++) if (!list->mBuffers[i].mData || list->mBuffers[i].mDataByteSize / each < frames) why = ParamError;
    if (!why && rendering) status = AVAudioEngineManualRenderingStatusCannotDoInCurrentContext;
    else if (!why) {
        const UInt32 channels = format.channelCount;
        float *direct[channels];
        for (UInt32 c = 0; format.standard && c < channels; c++) direct[c] = list->mBuffers[c].mData;
        float *const *to = format.standard ? direct : BNFloatsFor(&mixed, channels, frames);
        starved = NO;
        if (frames) [self render:frames format:BNStandard(format) into:to host:0];
        BNListStorage storage;
        if (!format.standard && frames) BNConvert(converter, BNList(storage, to, channels, frames), frames, list, frames);
        for (UInt32 i = 0; i < count; i++) list->mBuffers[i].mDataByteSize = frames * each;
        status = starved ? AVAudioEngineManualRenderingStatusInsufficientDataFromInputNode : AVAudioEngineManualRenderingStatusSuccess;
    }
    pthread_mutex_unlock(&lock);
    if (error) *error = why;
    return status;
}
@end
static OSStatus play(void *context, UInt32 *flags, const AudioTimeStamp *when, UInt32 bus, UInt32 frames, AudioBufferList *out) {
    BNGraph *g = (__bridge BNGraph *)context;
    float *to = out->mBuffers[0].mData;
    memset(to, 0, out->mBuffers[0].mDataByteSize);
    pthread_mutex_lock(&g->lock);
    if (g.running && !g.manual && g->output) {
        float *const *sides = BNFloatsFor(&g->mixed, 2, frames);
        AVAudioFormat *stereo = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:g->moment.rate channels:2];
        [g render:frames format:stereo into:sides host:when->mHostTime];
        for (UInt32 k = 0; k < frames; k++) {
            to[2 * k] = sides[0][k];
            to[2 * k + 1] = sides[1][k];
        }
    }
    pthread_mutex_unlock(&g->lock);
    return 0;
}

static OSStatus record(void *context, UInt32 *flags, const AudioTimeStamp *when, UInt32 bus, UInt32 frames, AudioBufferList *none) {
    BNGraph *g = (__bridge BNGraph *)context;
    pthread_mutex_lock(&g->lock);
    @autoreleasepool {
        AVAudioFormat *format = g.heard;
        if (g.running && !g.manual && g->input && format) {
            BNListStorage storage;
            float *const *to = BNFloatsFor(&g->recorded, format.channelCount, frames);
            if (!AudioUnitRender(g->microphone, flags, when, bus, frames, BNList(storage, to, format.channelCount, frames)))
                [g->input _bn_record:to frames:frames format:format host:when->mHostTime];
        }
    }
    pthread_mutex_unlock(&g->lock);
    return 0;
}

/* ---- the engine ------------------------------------------------------------------------------ */

@interface AVAudioEngine ()
@property (atomic, copy) NSSet<AVAudioNode *> *_bn_nodes;
@property (atomic, strong) AVAudioMixerNode *_bn_mixer;
@property (atomic, strong) AVAudioOutputNode *_bn_output;
@property (atomic, strong) AVAudioInputNode *_bn_input;
@end
@implementation AVAudioEngine {
    BNGraph *_graph;
}
- (instancetype)init {
    if ((self = [super init])) {
        _graph = [BNGraph new];
        self._bn_nodes = [NSSet set];
    }
    return self;
}
- (void)dealloc {
    BNGraph *graph = _graph;
    pthread_mutex_lock(&graph->lock);
    graph.running = NO;
    graph->output = nil;
    graph->input = nil;
    for (AVAudioNode *node in self._bn_nodes) {
        node._bn_inputs = node._bn_outputs = @[];
        [node _bn_attached:nil];
    }
    pthread_mutex_unlock(&graph->lock);
    /* A unit's thread may be the one we are on: it has to end elsewhere. */
    dispatch_async(graph->units, ^{
        if (graph->unit) AudioComponentInstanceDispose(graph->unit);
        if (graph->microphone) AudioComponentInstanceDispose(graph->microphone);
        graph->unit = graph->microphone = NULL;
    });
}

/* ---- nodes ---- */

- (NSSet<AVAudioNode *> *)attachedNodes { return self._bn_nodes; }
- (BOOL)has:(AVAudioNode *)node { return node && node._bn_graph == _graph; }
- (void)attachNode:(AVAudioNode *)node {
    REQUIRE(node != nil);
    if ([self has:node]) return;
    REQUIRE(node.engine == nil);
    pthread_mutex_lock(&_graph->lock);
    self._bn_nodes = [self._bn_nodes setByAddingObject:node];
    node._bn_engine = self;
    [node _bn_attached:_graph];
    pthread_mutex_unlock(&_graph->lock);
}
- (void)detachNode:(AVAudioNode *)node {
    REQUIRE(node != nil);
    if (![self has:node] || node == self._bn_output || node == self._bn_input) return;
    pthread_mutex_lock(&_graph->lock);
    for (BNLink *l in [node._bn_inputs arrayByAddingObjectsFromArray:node._bn_outputs]) cut(l);
    NSMutableSet *left = [self._bn_nodes mutableCopy];
    [left removeObject:node];
    self._bn_nodes = left;
    if (node == self._bn_mixer) self._bn_mixer = nil;
    node._bn_engine = nil;
    [node _bn_attached:nil];
    pthread_mutex_unlock(&_graph->lock);
    [_graph listen];
}
- (AVAudioOutputNode *)outputNode {
    AVAudioOutputNode *node = self._bn_output;
    if (node) return node;
    pthread_mutex_lock(&_graph->lock);
    if (!(node = self._bn_output)) {
        [_graph makeUnit];
        [self attachNode:node = [AVAudioOutputNode new]];
        self._bn_output = _graph->output = node;
        BNGraph *graph = _graph;
        if (graph.running) dispatch_async(graph->units, ^{ [graph startPlaying]; }); /* it only recorded before */
    }
    pthread_mutex_unlock(&_graph->lock);
    return node;
}
- (AVAudioInputNode *)inputNode {
    AVAudioInputNode *node = self._bn_input;
    if (node) return node;
    pthread_mutex_lock(&_graph->lock);
    if (!(node = self._bn_input)) {
        [_graph makeMicrophone];
        [self attachNode:node = [AVAudioInputNode new]];
        self._bn_input = _graph->input = node;
    }
    pthread_mutex_unlock(&_graph->lock);
    return node;
}
/* It is there, and goes to the output, from when it is first asked for. */
- (AVAudioMixerNode *)mainMixerNode {
    AVAudioMixerNode *node = self._bn_mixer;
    if (node) return node;
    pthread_mutex_lock(&_graph->lock);
    if (!(node = self._bn_mixer)) {
        [self attachNode:node = [AVAudioMixerNode new]];
        self._bn_mixer = node;
        if (!self.outputNode._bn_inputs.count) [self connect:node to:self.outputNode format:nil];
    }
    pthread_mutex_unlock(&_graph->lock);
    return node;
}

/* ---- connections ---- */

static void cut(BNLink *l) {
    AVAudioNode *into = l->into;
    NSMutableArray *in = [into._bn_inputs mutableCopy], *out = [l->source._bn_outputs mutableCopy];
    [in removeObjectIdenticalTo:l];
    [out removeObjectIdenticalTo:l];
    if (in) into._bn_inputs = in;
    if (out) l->source._bn_outputs = out;
}
static BOOL leads(AVAudioNode *from, AVAudioNode *to) {
    if (from == to) return YES;
    for (BNLink *l in from._bn_outputs) if (leads(l->into, to)) return YES;
    return NO;
}
static BOOL IsFormatSampleRateAndChannelCountValid(AVAudioFormat *f) {
    return f.sampleRate > 0 && f.channelCount && f.channelCount <= 64 && f.streamDescription->mFormatID == kAudioFormatLinearPCM;
}
- (void)connect:(AVAudioNode *)a to:(AVAudioNode *)b format:(AVAudioFormat *)format {
    REQUIRE(a != nil && b != nil);
    [self connect:a to:b fromBus:0 toBus:[b isKindOfClass:AVAudioMixerNode.class] ? AnyBus : 0 format:format];
}
- (void)connect:(AVAudioNode *)a to:(AVAudioNode *)b fromBus:(AVAudioNodeBus)from toBus:(AVAudioNodeBus)bus format:(AVAudioFormat *)format {
    REQUIRE(a != nil && b != nil);
    [self connect:a toConnectionPoints:@[[[AVAudioConnectionPoint alloc] initWithNode:b bus:bus]] fromBus:from format:format];
}
- (void)connect:(AVAudioNode *)source toConnectionPoints:(NSArray<AVAudioConnectionPoint *> *)points fromBus:(AVAudioNodeBus)bus format:(AVAudioFormat *)format {
    REQUIRE([self has:source]);
    REQUIRE(source != self._bn_output && bus == 0);
    REQUIRE(IsFormatSampleRateAndChannelCountValid(format ?: [source outputFormatForBus:bus]));
    REQUIRE(source != self._bn_input || ((AVAudioInputNode *)source)._bn_present || !_graph.running); /* there is nothing to record from */
    for (AVAudioConnectionPoint *p in points) {
        AVAudioNode *into = p.node;
        REQUIRE([self has:into]);
        REQUIRE([into isKindOfClass:AVAudioMixerNode.class] || p.bus < into.numberOfInputs);
        if (leads(into, source)) BNRaise(@"the nodes would be connected in a circle");
    }
    pthread_mutex_lock(&_graph->lock);
    for (BNLink *l in source._bn_outputs) cut(l);
    if (format && ![source isKindOfClass:AVAudioInputNode.class]) source._bn_format = format;
    for (AVAudioConnectionPoint *p in points) {
        AVAudioNode *into = p.node;
        const AVAudioNodeBus bus = p.bus == AnyBus ? ((AVAudioMixerNode *)into).nextAvailableInputBus : p.bus;
        for (BNLink *l in into._bn_inputs) if (l->bus == bus) cut(l);
        BNLink *made = [BNLink new];
        made->source = source;
        made->into = into;
        made->bus = bus;
        made.volume = source.volume;
        made.pan = source.pan;
        into._bn_inputs = [into._bn_inputs arrayByAddingObject:made];
        source._bn_outputs = [source._bn_outputs arrayByAddingObject:made];
    }
    pthread_mutex_unlock(&_graph->lock);
    [_graph listen];
}
- (void)cut:(NSArray<BNLink *> *)links bus:(NSInteger)bus {
    pthread_mutex_lock(&_graph->lock);
    for (BNLink *l in links) if (bus < 0 || l->bus == (AVAudioNodeBus)bus) cut(l);
    pthread_mutex_unlock(&_graph->lock);
    [_graph listen];
}
- (void)disconnectNodeOutput:(AVAudioNode *)node { [self cut:node._bn_outputs bus:-1]; }
- (void)disconnectNodeOutput:(AVAudioNode *)node bus:(AVAudioNodeBus)bus {
    if (!bus) [self disconnectNodeOutput:node];
}
- (void)disconnectNodeInput:(AVAudioNode *)node { [self cut:node._bn_inputs bus:-1]; }
- (void)disconnectNodeInput:(AVAudioNode *)node bus:(AVAudioNodeBus)bus { [self cut:node._bn_inputs bus:(NSInteger)bus]; }
- (AVAudioConnectionPoint *)inputConnectionPointForNode:(AVAudioNode *)node inputBus:(AVAudioNodeBus)bus {
    for (BNLink *l in node._bn_inputs) if (l->bus == bus) return [[AVAudioConnectionPoint alloc] initWithNode:l->source bus:0];
    return nil;
}
- (NSArray<AVAudioConnectionPoint *> *)outputConnectionPointsForNode:(AVAudioNode *)node outputBus:(AVAudioNodeBus)bus {
    NSMutableArray *all = [NSMutableArray array];
    for (BNLink *l in bus ? nil : node._bn_outputs) [all addObject:[[AVAudioConnectionPoint alloc] initWithNode:l->into bus:l->bus]];
    return all;
}

/* ---- running ---- */

- (BOOL)isRunning { return _graph.running; }
- (void)prepare {}
- (BOOL)startAndReturnError:(NSError **)error {
    BNGraph *graph = _graph;
    if (graph.running) return YES;
    AVAudioInputNode *input = self._bn_input;
    if (input && !graph.manual) [graph askMicrophone];
    if (input._bn_used && !input._bn_present) return BNFail(NoInput, @"There is no microphone to record from.", error);
    /* A program that records, and has not asked for a node that leads to the output, plays nothing. */
    AVAudioOutputNode *output = input._bn_used && !graph.manual ? self._bn_output : self.outputNode;
    if (graph.manual) {
        graph.running = YES;
        return YES;
    }
    const BOOL within = graph->rendering && pthread_equal(graph->renderer, pthread_self());
    if (!within) dispatch_sync(graph->units, ^{}); /* what was played before comes to its end */
    if (output && !graph->unit) return BNFail(NotStarted, @"There is no sound output.", error);
    [graph ask];
    pthread_mutex_lock(&graph->lock);
    BNLink *last = output._bn_inputs.firstObject;
    const double rate = last ? last->source._bn_output.sampleRate : graph.hardware.sampleRate; /* so that what is heard is not converted twice */
    graph->moment.at = round(graph->moment.at * rate / graph->moment.rate);
    graph->moment.rate = rate;
    graph.running = YES;
    pthread_mutex_unlock(&graph->lock);
    __block OSStatus status = 0;
    dispatch_block_t begin = ^{
        status = [graph listenOrNot] ?: [graph startPlaying];
        if (!status) return;
        graph.running = NO;
        [graph listenOrNot];
    };
    if (within) dispatch_async(graph->units, begin);
    else dispatch_sync(graph->units, begin);
    return !status || BNFail(status, nil, error);
}
/* No block of the program runs any more when this returns, but the device still plays what it has. */
- (void)halt:(BOOL)over {
    BNGraph *graph = _graph;
    pthread_mutex_lock(&graph->lock);
    const BOOL was = graph.running;
    graph.running = NO;
    if (over) [graph startAnew];
    pthread_mutex_unlock(&graph->lock);
    if (over) for (AVAudioNode *node in self._bn_nodes) [node _bn_engineStopped];
    if (!was || graph.manual) return;
    dispatch_async(graph->units, ^{
        if (graph->playing) AudioOutputUnitStop(graph->unit);
        graph->playing = NO;
        [graph listenOrNot];
    });
}
- (void)pause { [self halt:NO]; }
- (void)stop { [self halt:YES]; }
- (void)reset {
    pthread_mutex_lock(&_graph->lock);
    [_graph startAnew];
    if (_graph.manual) _graph->moment.at = 0;
    pthread_mutex_unlock(&_graph->lock);
    for (AVAudioNode *node in self._bn_nodes) [node reset];
}

/* ---- rendering by hand ---- */

- (BOOL)enableManualRenderingMode:(AVAudioEngineManualRenderingMode)mode format:(AVAudioFormat *)format maximumFrameCount:(AVAudioFrameCount)most error:(NSError **)error {
    BNGraph *graph = _graph;
    if (graph.running) return BNFail(AVAudioEngineManualRenderingErrorInitialized, @"The engine is running.", error);
    if (!IsFormatSampleRateAndChannelCountValid(format) || !most) return BNFail(FormatNotSupported, nil, error);
    BNConverterRef converter = BNConverterFor(BNStandard(format), format);
    if (!converter) return BNFail(FormatNotSupported, nil, error);
    pthread_mutex_lock(&graph->lock);
    if (graph->converter) AudioConverterDispose(graph->converter);
    graph->converter = converter;
    graph->most = most;
    graph->moment.at = 0;
    graph->moment.rate = format.sampleRate;
    graph.manual = format;
    [graph startAnew];
    pthread_mutex_unlock(&graph->lock);
    _manualRenderingMode = mode;
    return YES;
}
- (void)disableManualRenderingMode {
    if (!_graph.manual) return;
    [self stop];
    pthread_mutex_lock(&_graph->lock);
    _graph.manual = nil;
    _graph->moment.at = 0;
    _graph->moment.rate = _graph.hardware.sampleRate;
    pthread_mutex_unlock(&_graph->lock);
}
- (BOOL)isInManualRenderingMode { return _graph.manual != nil; }
- (AVAudioFormat *)manualRenderingFormat { return _graph.format; }
- (AVAudioFrameCount)manualRenderingMaximumFrameCount { return _graph.manual ? _graph->most : 0; }
- (AVAudioFramePosition)manualRenderingSampleTime { return _graph.manual ? (AVAudioFramePosition)_graph->moment.at : 0; }
- (AVAudioEngineManualRenderingBlock)manualRenderingBlock {
    BNGraph *graph = _graph;
    return ^(AVAudioFrameCount frames, AudioBufferList *list, OSStatus *error) { return [graph renderByHand:frames list:list error:error]; };
}
- (AVAudioEngineManualRenderingStatus)renderOffline:(AVAudioFrameCount)frames toBuffer:(AVAudioPCMBuffer *)buffer error:(NSError **)error {
    OSStatus status = ParamError;
    AVAudioEngineManualRenderingStatus done = AVAudioEngineManualRenderingStatusError;
    if (!_graph.manual || [buffer.format isEqual:_graph.manual]) {
        const BOOL room = frames <= buffer.frameCapacity;
        buffer.frameLength = frames;
        done = [_graph renderByHand:frames list:buffer.mutableAudioBufferList error:&status];
        if (done == AVAudioEngineManualRenderingStatusError) buffer.frameLength = 0;
        if (!room && status == ParamError) status = TooManyFrames;
    }
    if (done == AVAudioEngineManualRenderingStatusError) BNFail(status, nil, error);
    return done;
}
@end
