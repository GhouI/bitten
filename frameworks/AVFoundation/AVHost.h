/* What AVFoundation's files use of CoreAudio, AudioToolbox and CoreMedia, and
 * of each other. */
#import <AVFoundation/AVFoundation.h>
#include <AudioToolbox/AudioToolbox.h>

#pragma clang assume_nonnull begin

typedef struct { OSStatus (*_Nullable call)(void *, UInt32 *, const AudioTimeStamp *, UInt32 bus, UInt32 frames, AudioBufferList *_Nullable); void *_Nullable context; } BNRender;
typedef struct { UInt32 type, subtype, maker, flags, mask; } BNComponent;
typedef struct { UInt32 selector, scope, element; } BNAddress;
extern void *_Nullable AudioComponentFindNext(void *_Nullable, const BNComponent *);
extern OSStatus AudioComponentInstanceNew(void *, AudioUnit _Nullable *_Nonnull), AudioComponentInstanceDispose(AudioUnit);
extern OSStatus AudioUnitSetProperty(AudioUnit, UInt32 property, UInt32 scope, UInt32 element, const void *, UInt32 size);
extern OSStatus AudioUnitInitialize(AudioUnit), AudioOutputUnitStart(AudioUnit), AudioOutputUnitStop(AudioUnit);
extern OSStatus AudioUnitRender(AudioUnit, UInt32 *, const AudioTimeStamp *, UInt32 bus, UInt32 frames, AudioBufferList *);
extern OSStatus AudioObjectGetPropertyData(UInt32 object, const BNAddress *, UInt32, const void *_Nullable, UInt32 *size, void *);
enum { BNStreamFormat = 8, BNRenderCallback = 23, BNEnableIO = 2003, BNInputCallback = 2005, BNCurrentDevice = 2000,
       BNInputScope = 1, BNOutputScope = 2 };
/* A unit that plays or records through the host's sound server, not started. */
AudioUnit _Nullable BNNewUnit(void);

typedef struct OpaqueAudioConverter *AudioConverterRef;
extern OSStatus AudioConverterNew(const AudioStreamBasicDescription *, const AudioStreamBasicDescription *, AudioConverterRef _Nullable *_Nonnull);
extern OSStatus AudioConverterDispose(AudioConverterRef);
extern OSStatus AudioConverterSetProperty(AudioConverterRef, UInt32 property, UInt32 size, const void *);
typedef OSStatus (*BNInput)(AudioConverterRef, UInt32 *packets, AudioBufferList *, AudioStreamPacketDescription *_Nullable *_Nullable, void *_Nullable context);
extern OSStatus AudioConverterFillComplexBuffer(AudioConverterRef, BNInput, void *_Nullable, UInt32 *packets, AudioBufferList *, void *_Nullable);

/* Linear PCM that an output's settings ask for, where they leave things out
 * as in the source; NO for anything else. */
BOOL BNFormatFromSettings(NSDictionary *_Nullable settings, const AudioStreamBasicDescription *source, AudioStreamBasicDescription *out);
/* A converter from what is described, decoding if it is compressed. */
OSStatus BNNewConverter(CMFormatDescriptionRef from, const AudioStreamBasicDescription *to, AudioConverterRef _Nullable *_Nonnull made);
/* A sample buffer's audio in another format, as a new buffer, without what
 * its attachments say to trim. */
CMSampleBufferRef _Nullable BNConvertSamples(AudioConverterRef, CMSampleBufferRef, const AudioStreamBasicDescription *) CF_RETURNS_RETAINED;
/* Frames that one of those attachments says are not to be heard. */
UInt32 BNTrimmedFrames(CMSampleBufferRef, CFStringRef attachment, double rate);
extern const void *_Nullable CMAudioFormatDescriptionGetChannelLayout(CMFormatDescriptionRef, size_t *_Nullable size);
/* AVFAudio's: has a file encode as settings say. */
extern OSStatus BNSetEncoding(ExtAudioFileRef, NSDictionary<NSString *, id> *settings, UInt32 channels);

/* Packets come one right after another, but where their times say otherwise:
 * those from `packet` on start at frame `at`. The first of a list of these is
 * packet 0. AudioFile has the others in its own property 'gaps', where the first
 * packet is at 0. */
typedef struct { int64_t packet, at; } BNBreak;
enum { BNPacketFrames = 1024 };
/* When a decoded frame is heard, and the first that is heard at a time or after it. */
int64_t BNTimeOfFrame(NSData *breaks, int64_t frame);
int64_t BNFrameAtTime(NSData *breaks, int64_t time);

/* The sound of a file that can be read (AVSoundFile.m), through AudioFile. */
@interface BNSoundFile : NSObject
+ (nullable BNSoundFile *)soundFileWithURL:(NSURL *)URL;
@property (readonly) AudioStreamBasicDescription format;      /* as it is in the file */
@property (readonly) AudioStreamBasicDescription plainFormat; /* linear PCM, as a reader gives it */
@property (readonly) CMFormatDescriptionRef formatDescription;
@property (readonly) int64_t bytes, packets;
@property (readonly) int64_t frames; /* from the start to the end, also those without any sound */
@property (readonly) int64_t delay;  /* those at the start */
@property (readonly) CMTime duration;
@end
/* Reads a stretch of a file from one end to the other, for one user. */
@interface BNSoundReader : NSObject
- (nullable instancetype)initWithFile:(BNSoundFile *)file stored:(BOOL)stored from:(int64_t)first to:(int64_t)end;
/* About this many more frames; NULL at the end, or after a failure. */
- (nullable CMSampleBufferRef)newSamples:(int64_t)count CF_RETURNS_RETAINED;
@property (readonly) BOOL failed;
@end
@interface AVAsset ()
- (nullable NSError *)_bn_failure;
- (nullable BNSoundFile *)_bn_sound;
@end
@interface AVAssetTrack ()
- (instancetype)initWithAsset:(AVAsset *)asset sound:(BNSoundFile *)sound;
@property (readonly) BNSoundFile *_bn_sound;
@end
@interface AVSampleBufferVideoRenderer ()
- (void)_bn_setTimebase:(nullable CMTimebaseRef)timebase;
@end
@interface AVSampleBufferDisplayLayer ()
- (void)_bn_setTimebase:(nullable CMTimebaseRef)timebase;
@end
@interface AVSampleBufferAudioRenderer (BNPlaying)
- (BOOL)_bn_isPlayedOut;
@end
@interface AVPlayerItem ()
@property CMTime _bn_start; /* where a player begins it */
@end
@interface AVPlayer ()
- (void)_bn_advance; /* the current item is over: on to the next */
@end
@interface AVQueuePlayer ()
- (void)_bn_setLooper:(nullable AVPlayerLooper *)looper;
@end
@interface AVPlayerItemOutput ()
@property (weak) AVPlayerItem *_bn_item;
@end

/* No decoder is there for this, or it found the data damaged. */
NSError *BNNoDecoder(void);
NSError *BNDamaged(void);
NSString *BNContentsGravity(NSString *_Nullable videoGravity);
/* Calls the block on the queue, again and again while there is room, until it is cancelled. */
/* Dispatch's objects are counted by hand here. */
static inline void BNHoldQueue(dispatch_queue_t _Nullable *_Nonnull slot, dispatch_queue_t _Nullable queue) {
    if (queue) dispatch_retain(queue);
    if (*slot) dispatch_release(*slot);
    *slot = queue;
}
static inline void BNStop(dispatch_source_t _Nullable *_Nonnull slot) {
    if (!*slot) return;
    dispatch_source_cancel(*slot);
    dispatch_release(*slot);
    *slot = NULL;
}
dispatch_source_t BNAskWhile(dispatch_queue_t, BOOL (^room)(void), void (^block)(void));

static inline NSError *BNError(NSInteger code, NSString *_Nullable what) {
    return [NSError errorWithDomain:AVFoundationErrorDomain code:code userInfo:what ? @{NSLocalizedDescriptionKey : what} : @{}];
}

#pragma clang assume_nonnull end
