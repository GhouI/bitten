/* What the engine's nodes have between them. Sound is pulled: the output asks
 * the nodes that lead to it, a quantum at a time, for floats whose channels are
 * apart. All of that happens under the graph's lock, which whoever changes
 * the connections takes too; so once a node is disconnected or the engine is
 * stopped, no block of the program is still running for it. */
#import <AVFAudio/AVFAudio.h>
#include <AudioToolbox/AudioToolbox.h>
#include <dispatch/dispatch.h>
#include <pthread.h>

typedef struct BNConverter *BNConverterRef;
typedef OSStatus (*BNFeed)(BNConverterRef, UInt32 *frames, AudioBufferList *, AudioStreamPacketDescription **, void *context);
extern OSStatus AudioConverterNew(const AudioStreamBasicDescription *, const AudioStreamBasicDescription *, BNConverterRef *), AudioConverterDispose(BNConverterRef);
extern OSStatus AudioConverterFillComplexBuffer(BNConverterRef, BNFeed, void *context, UInt32 *frames, AudioBufferList *, void *);
extern OSStatus AudioConverterSetProperty(BNConverterRef, UInt32 property, UInt32 size, const void *value);

/* A program's mistake, for which macOS raises too. */
#define REQUIRE(condition) do { if (!(condition)) BNRaise(@"required condition is false: " #condition); } while (0)
extern void BNRaise(NSString *reason) __attribute__((visibility("hidden"), noreturn));
#define HIDDEN extern __attribute__((visibility("hidden")))
HIDDEN BOOL BNFail(OSStatus status, NSString *what, NSError **error);

/* One go of the output, and where it is on the engine's timeline. */
typedef struct {
    UInt64 turn;
    double at, rate; /* the frame of the output that the turn starts with */
    UInt64 host;     /* when that is, or 0 if nobody waits for it */
    double delay;    /* seconds from being rendered to being heard */
} BNMoment;

/* Memory for channels of floats, or for buffers of a format. */
typedef struct { float **channel; UInt32 channels; size_t room; } BNFloats;
HIDDEN float *const *BNFloatsFor(BNFloats *, UInt32 channels, size_t frames);
HIDDEN void BNFloatsFree(BNFloats *);
HIDDEN AVAudioFormat *BNStandard(AVAudioFormat *);
HIDDEN BNConverterRef BNConverterFor(AVAudioFormat *from, AVAudioFormat *to);
/* All of what is given, as far as it makes frames. */
HIDDEN UInt32 BNConvert(BNConverterRef, const AudioBufferList *from, UInt32 frames, AudioBufferList *to, UInt32 room);
HIDDEN AudioBufferList *BNList(uint8_t storage[static sizeof(AudioBufferList) + 64 * sizeof(AudioBuffer)], float *const *channel, UInt32 channels, UInt32 frames);
typedef uint8_t BNListStorage[sizeof(AudioBufferList) + 64 * sizeof(AudioBuffer)] __attribute__((aligned(8)));

@class BNGraph, BNTap;

/* One output of a node going into one input of another. */
@interface BNLink : NSObject {
@package
    AVAudioNode *source;
    __weak AVAudioNode *into;
    AVAudioNodeBus bus;
    /* below here only while rendering */
    UInt64 turn;            /* the last in which it was read */
    int64_t next;           /* the frame it reads next */
    BNConverterRef converter;
    double from, to;
    BNFloats mixing, feeding;
    float *gains;           /* that were applied last, [in][out] */
    UInt32 in, out;
}
@property (atomic) float volume, pan;
@end

@interface AVAudioNode () {
@package
    /* only while rendering */
    UInt64 _bn_turn;
    int64_t _bn_first, _bn_end; /* the frames that are held for the links that read them */
    double _bn_rate;
    UInt32 _bn_channels;
    BNFloats _bn_held;
}
@property (atomic, weak) AVAudioEngine *_bn_engine;
@property (atomic, strong) BNGraph *_bn_graph; /* of that engine */
@property (atomic, copy) NSArray<BNLink *> *_bn_inputs, *_bn_outputs;
@property (atomic, strong) AVAudioFormat *_bn_format; /* what a connection said */
@property (atomic, strong) AVAudioTime *_bn_rendered;
@property (atomic, strong) BNTap *_bn_tap;
- (AVAudioFormat *)_bn_output;
- (BOOL)_bn_records; /* its sound comes from a device, whether or not it is asked for */
/* Fills all of it. `position` is the first frame's, on the node's own timeline. */
- (void)_bn_render:(UInt32)frames into:(float *const *)to format:(AVAudioFormat *)format position:(int64_t)position moment:(const BNMoment *)moment;
- (void)_bn_attached:(BNGraph *)graph;
- (void)_bn_engineStopped;
/* AVAudioMixing, for the nodes that have it. */
@property (nonatomic) float volume, pan;
- (AVAudioMixingDestination *)destinationForMixer:(AVAudioNode *)mixer bus:(AVAudioNodeBus)bus;
@end
@interface AVAudioFormat ()
- (instancetype)initBNWithNothing; /* the format of a device that is not there */
@end
@interface AVAudioInputNode ()
@property (readonly) BOOL _bn_present, _bn_used;
- (void)_bn_listenAnew;
/* What the microphone gave, which `host` is the first frame's time of. */
- (void)_bn_record:(float *const *)channel frames:(UInt32)frames format:(AVAudioFormat *)format host:(UInt64)host;
@end

@interface BNGraph : NSObject {
@package
    pthread_mutex_t lock; /* a block of the program that is rendering may change the graph */
    AVAudioOutputNode *output;
    AVAudioInputNode *input;
    BNMoment moment;
    AudioUnit unit, microphone; /* there from when their nodes are */
    dispatch_queue_t units;     /* where they are started and stopped, */
    BOOL playing, listening;    /* and what they do, as it knows */
    BOOL rendering, starved;
    AVAudioFrameCount most;
    pthread_t renderer;
    BNFloats mixed, recorded;
    BNConverterRef converter; /* to what is rendered by hand */
}
@property (atomic) BOOL running;
@property (atomic, strong) AVAudioFormat *hardware, *manual; /* what the output is, if it is not rendered by hand */
@property (atomic, strong) AVAudioFormat *heard;             /* what the microphone gives, if there is one */
- (AVAudioFormat *)format;
- (void)listen; /* or not, after something that may change whether the input is used */
@end
@interface AVAudioMixingDestination ()
- (instancetype)initBNWithLink:(BNLink *)link;
@end
