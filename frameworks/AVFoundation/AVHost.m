/* Audio units, conversion and WAVE files for the rest of AVFoundation. */
#import "AVHost.h"
#include <stdlib.h>
#include <string.h>

AudioUnit BNNewUnit(void) {
    const BNComponent any = {'auou', 'ahal', 'appl', 0, 0};
    AudioUnit unit = NULL;
    void *component = AudioComponentFindNext(NULL, &any);
    return component && !AudioComponentInstanceNew(component, &unit) ? unit : NULL;
}

dispatch_source_t BNAskWhile(dispatch_queue_t queue, BOOL (^room)(void), void (^block)(void)) {
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, 20 * NSEC_PER_MSEC, 5 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer, ^{
        if (room()) block();
    });
    dispatch_resume(timer);
    return timer;
}

/* ---- formats ----------------------------------------------------------------- */

BOOL BNFormatFromSettings(NSDictionary *settings, const AudioStreamBasicDescription *source, AudioStreamBasicDescription *out) {
    NSNumber *kind = settings[AVFormatIDKey], *bits = settings[AVLinearPCMBitDepthKey], *real = settings[AVLinearPCMIsFloatKey];
    if (kind && kind.unsignedIntValue != kAudioFormatLinearPCM) return NO;
    double rate = settings[AVSampleRateKey] ? [settings[AVSampleRateKey] doubleValue] : source->mSampleRate;
    UInt32 channels = settings[AVNumberOfChannelsKey] ? [settings[AVNumberOfChannelsKey] unsignedIntValue] : source->mChannelsPerFrame;
    BOOL is_float = real ? real.boolValue : !bits && source->mFormatFlags & kAudioFormatFlagIsFloat;
    UInt32 depth = bits ? bits.unsignedIntValue : real || source->mFormatID != kAudioFormatLinearPCM ? (is_float ? 32 : 16) : source->mBitsPerChannel;
    BOOL apart = [settings[AVLinearPCMIsNonInterleaved] boolValue];
    if (rate <= 0 || !channels || depth % 8 || depth > (is_float ? 64 : 32) || depth < (is_float ? 32 : 8)) return NO;
    UInt32 frame = depth / 8 * (apart ? 1 : channels);
    UInt32 flags = kAudioFormatFlagIsPacked | (is_float ? kAudioFormatFlagIsFloat : depth > 8 ? kAudioFormatFlagIsSignedInteger : 0) |
                   ([settings[AVLinearPCMIsBigEndianKey] boolValue] ? kAudioFormatFlagIsBigEndian : 0) | (apart ? kAudioFormatFlagIsNonInterleaved : 0);
    *out = (AudioStreamBasicDescription){rate, kAudioFormatLinearPCM, flags, frame, 1, frame, channels, depth, 0};
    return YES;
}

struct once { const AudioBufferList *list; UInt32 frames; };
static OSStatus give(AudioConverterRef converter, UInt32 *packets, AudioBufferList *list, void **descriptions, void *context) {
    struct once *once = context;
    *packets = once->frames;
    for (UInt32 i = 0; i < list->mNumberBuffers; i++) {
        if (i < once->list->mNumberBuffers) list->mBuffers[i] = once->list->mBuffers[i];
        if (!once->frames) list->mBuffers[i].mDataByteSize = 0;
    }
    once->frames = 0;
    return 0;
}
static size_t list_size(UInt32 buffers) { return sizeof(AudioBufferList) + (buffers ? buffers - 1 : 0) * sizeof(AudioBuffer); }
CMSampleBufferRef BNConvertSamples(AudioConverterRef converter, CMSampleBufferRef from, const AudioStreamBasicDescription *to) {
    size_t size = 0;
    CMBlockBufferRef block = NULL;
    if (CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(from, &size, NULL, 0, NULL, NULL, 0, NULL)) return NULL;
    AudioBufferList *in = malloc(size);
    if (CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(from, NULL, in, size, NULL, NULL, 0, &block)) {
        free(in);
        return NULL;
    }
    const AudioStreamBasicDescription *given = CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(from));
    struct once once = {in, (UInt32)CMSampleBufferGetNumSamples(from)};
    UInt32 frames = (UInt32)(once.frames * to->mSampleRate / given->mSampleRate) + 2;
    UInt32 buffers = to->mFormatFlags & kAudioFormatFlagIsNonInterleaved ? to->mChannelsPerFrame : 1;
    AudioBufferList *out = malloc(list_size(buffers));
    uint8_t *memory = malloc((size_t)frames * to->mBytesPerFrame * buffers);
    out->mNumberBuffers = buffers;
    for (UInt32 i = 0; i < buffers; i++)
        out->mBuffers[i] = (AudioBuffer){buffers > 1 ? 1 : to->mChannelsPerFrame, frames * to->mBytesPerFrame, memory + (size_t)i * frames * to->mBytesPerFrame};
    CMSampleBufferRef made = NULL;
    CMFormatDescriptionRef format = NULL;
    OSStatus status = AudioConverterFillComplexBuffer(converter, give, &once, &frames, out, NULL);
    if (!status && frames && !CMAudioFormatDescriptionCreate(NULL, to, 0, NULL, 0, NULL, NULL, &format) &&
        !CMAudioSampleBufferCreateWithPacketDescriptions(NULL, NULL, false, NULL, NULL, format, frames,
                                                         CMSampleBufferGetPresentationTimeStamp(from), NULL, &made)) {
        if (CMSampleBufferSetDataBufferFromAudioBufferList(made, NULL, NULL, 0, out)) {
            CFRelease(made);
            made = NULL;
        } else CMSampleBufferSetDataReady(made);
    }
    if (format) CFRelease(format);
    if (block) CFRelease(block);
    free(memory);
    free(out);
    free(in);
    return made;
}

/* ---- WAVE files ----------------------------------------------------------------- */

static uint32_t little(const uint8_t *p, int bytes) {
    uint32_t n = 0;
    while (bytes--) n = n << 8 | p[bytes];
    return n;
}
@implementation BNSoundFile {
    NSData *_file;
    size_t _start;
}
+ (instancetype)soundFileWithURL:(NSURL *)URL {
    return URL.isFileURL ? [[self alloc] initWithFile:[NSData dataWithContentsOfURL:URL options:NSDataReadingMappedIfSafe error:NULL]] : nil;
}
- (instancetype)initWithFile:(NSData *)file {
    if (!(self = [super init])) return nil;
    const uint8_t *p = file.bytes;
    size_t size = file.length, at = 12, length = 0;
    if (size < 12 || memcmp(p, "RIFF", 4) || memcmp(p + 8, "WAVE", 4)) return nil;
    while (at + 8 <= size && !_start) {
        size_t n = little(p + at + 4, 4), room = size - at - 8;
        const uint8_t *chunk = p + at + 8;
        if (!memcmp(p + at, "data", 4)) {
            _start = at + 8;
            length = n < room ? n : room; /* one that was never finished says more than there is */
        } else if (n > room) return nil;
        else if (!memcmp(p + at, "fmt ", 4) && n >= 16) {
            enum { INTEGER = 1, FLOAT = 3, EXTENSIBLE = 0xfffe };
            uint32_t kind = little(chunk, 2), channels = little(chunk + 2, 2), frame = little(chunk + 12, 2), bits = little(chunk + 14, 2);
            if (kind == EXTENSIBLE && n >= 26) kind = little(chunk + 24, 2);
            if ((kind != INTEGER && kind != FLOAT) || !channels || bits % 8 || !bits || frame != channels * bits / 8) return nil;
            if (kind == FLOAT ? bits != 32 && bits != 64 : bits > 32) return nil;
            UInt32 flags = kAudioFormatFlagIsPacked | (kind == FLOAT ? kAudioFormatFlagIsFloat : bits > 8 ? kAudioFormatFlagIsSignedInteger : 0);
            _format = (AudioStreamBasicDescription){little(chunk + 4, 4), kAudioFormatLinearPCM, flags, frame, 1, frame, channels, bits, 0};
        }
        at += 8 + n + (n & 1);
    }
    if (!_start || _format.mSampleRate < 1) return nil;
    _file = file;
    _frames = (int64_t)(length / _format.mBytesPerFrame);
    _duration = CMTimeMake(_frames, (int32_t)_format.mSampleRate);
    return CMAudioFormatDescriptionCreate(NULL, &_format, 0, NULL, 0, NULL, NULL, &_formatDescription) ? nil : self;
}
- (void)dealloc {
    if (_formatDescription) CFRelease(_formatDescription);
}
- (CMSampleBufferRef)newSamplesFrom:(int64_t)first count:(int64_t)count {
    if (first < 0 || first >= _frames || count < 1) return NULL;
    if (count > _frames - first) count = _frames - first;
    CMBlockBufferRef block = NULL;
    CMSampleBufferRef made = NULL;
    size_t bytes = (size_t)count * _format.mBytesPerFrame;
    if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, bytes, NULL, NULL, 0, bytes, kCMBlockBufferAssureMemoryNowFlag, &block)) return NULL;
    CMBlockBufferReplaceDataBytes((const uint8_t *)_file.bytes + _start + (size_t)first * _format.mBytesPerFrame, block, 0, bytes);
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, _formatDescription, count, CMTimeMake(first, (int32_t)_format.mSampleRate), NULL, &made);
    CFRelease(block);
    return made;
}
@end
