/* AVAudioConverter: AudioConverter with buffers, whose input comes from a block. */
#import "AVAudioGraph.h"
#include <string.h>

extern OSStatus AudioConverterReset(BNConverterRef), AudioConverterGetProperty(BNConverterRef, UInt32 property, UInt32 *size, void *value);
enum { ParamError = -50, NoMoreNow = 'wait' };

@implementation AVAudioConverter {
    BNConverterRef _converter;
    BOOL _ended; /* what the block said last */
    BOOL _dry;   /* it had nothing, in this call */
    /* What it gave and is not used up. It is the program's again after the call, so what is left then is copied. */
    AVAudioBuffer *_given;
    BOOL _own;
    UInt32 _at, _left; /* frames or packets */
    __unsafe_unretained AVAudioConverterInputBlock _block;
    NSData *_cookie;
    NSString *_strategy;
}
- (instancetype)initFromFormat:(AVAudioFormat *)from toFormat:(AVAudioFormat *)to {
    if (!(self = [super init]) || !from || !to || !(_converter = BNConverterFor(from, to))) return nil;
    _inputFormat = from;
    _outputFormat = to;
    _sampleRateConverterQuality = AVAudioQualityMax;
    _sampleRateConverterAlgorithm = AVSampleRateConverterAlgorithm_Normal;
    _primeMethod = AVAudioConverterPrimeMethod_Normal;
    [self tell:'icl ' layout:from.channelLayout];
    [self tell:'ocl ' layout:to.channelLayout];
    return self;
}
- (void)dealloc {
    if (_converter) AudioConverterDispose(_converter);
}
- (void)reset {
    AudioConverterReset(_converter);
    _given = nil;
    _left = 0;
    _ended = NO;
}

/* ---- conversion ---- */

static BOOL fits(const AVAudioBuffer *buffer, AVAudioFormat *format) {
    const AudioStreamBasicDescription *a = buffer.format.streamDescription, *b = format.streamDescription;
    if (!buffer || !b) return NO;
    if (b->mFormatID == kAudioFormatLinearPCM) return [buffer isKindOfClass:AVAudioPCMBuffer.class] && [buffer.format isEqual:format];
    return [buffer isKindOfClass:AVAudioCompressedBuffer.class] && a->mFormatID == b->mFormatID && a->mSampleRate == b->mSampleRate && a->mChannelsPerFrame == b->mChannelsPerFrame;
}
/* Frames as many as are asked for, and packets one by one, so that a damaged one is the only one lost. */
static OSStatus feed(BNConverterRef converter, UInt32 *count, AudioBufferList *list, AudioStreamPacketDescription **descriptions, void *context) {
    AVAudioConverter *c = (__bridge AVAudioConverter *)context;
    const BOOL packets = descriptions != NULL;
    const UInt32 asked = *count;
    *count = 0;
    if (!c->_left && !c->_ended) {
        AVAudioConverterInputStatus said = AVAudioConverterInputStatus_HaveData;
        AVAudioBuffer *given = c->_block(asked, &said);
        c->_ended = said == AVAudioConverterInputStatus_EndOfStream;
        if (said == AVAudioConverterInputStatus_HaveData && given) {
            if (!fits(given, c->_inputFormat)) return ParamError;
            c->_left = packets ? ((AVAudioCompressedBuffer *)given).packetCount : ((AVAudioPCMBuffer *)given).frameLength;
            c->_given = given;
            c->_own = NO;
            c->_at = 0;
        }
    }
    if (c->_ended) return 0;
    if ((c->_dry = !c->_left)) return NoMoreNow;
    const AudioBufferList *from = c->_given.audioBufferList;
    const UInt32 n = packets ? 1 : MIN(asked, c->_left), each = c->_inputFormat.streamDescription->mBytesPerFrame;
    for (UInt32 i = 0; i < from->mNumberBuffers; i++) {
        list->mBuffers[i] = from->mBuffers[i];
        if (packets) continue;
        list->mBuffers[i].mData = (uint8_t *)from->mBuffers[i].mData + (size_t)c->_at * each;
        list->mBuffers[i].mDataByteSize = n * each;
    }
    if (packets) *descriptions = ((AVAudioCompressedBuffer *)c->_given).packetDescriptions + c->_at;
    c->_at += n;
    c->_left -= n;
    *count = n;
    return 0;
}
- (AVAudioConverterOutputStatus)convertToBuffer:(AVAudioBuffer *)out error:(NSError **)error withInputFromBlock:(AVAudioConverterInputBlock)block {
    if (error) *error = nil;
    if (!block || !fits(out, _outputFormat)) {
        BNFail(ParamError, nil, error);
        return AVAudioConverterOutputStatus_Error;
    }
    AVAudioCompressedBuffer *packed = [out isKindOfClass:AVAudioCompressedBuffer.class] ? (AVAudioCompressedBuffer *)out : nil;
    AVAudioPCMBuffer *samples = packed ? nil : (AVAudioPCMBuffer *)out;
    const UInt32 most = packed ? packed.packetCapacity : samples.frameCapacity;
    UInt32 made = most;
    samples.frameLength = most;
    packed.byteLength = packed.byteCapacity;
    _block = block;
    _dry = NO;
    const OSStatus status = AudioConverterFillComplexBuffer(_converter, feed, (__bridge void *)self, &made, out.mutableAudioBufferList, packed.packetDescriptions);
    _block = nil;
    samples.frameLength = made;
    packed.packetCount = made;
    if (!made) packed.byteLength = 0;
    if (!_left) _given = nil;
    else if (!_own) {
        _given = [_given copy];
        _own = YES;
    }
    if (status && !_dry) {
        BNFail(status, nil, error);
        return AVAudioConverterOutputStatus_Error;
    }
    return made == most ? AVAudioConverterOutputStatus_HaveData : _dry ? AVAudioConverterOutputStatus_InputRanDry : made ? AVAudioConverterOutputStatus_HaveData : AVAudioConverterOutputStatus_EndOfStream;
}
- (BOOL)convertToBuffer:(AVAudioPCMBuffer *)out fromBuffer:(const AVAudioPCMBuffer *)in error:(NSError **)error {
    if (error) *error = nil;
    if (![out isKindOfClass:AVAudioPCMBuffer.class] || ![in isKindOfClass:AVAudioPCMBuffer.class] || !fits(out, _outputFormat) || !fits(in, _inputFormat) ||
        _inputFormat.sampleRate != _outputFormat.sampleRate || out.frameCapacity < in.frameLength) return BNFail(ParamError, nil, error);
    out.frameLength = in.frameLength;
    out.frameLength = BNConvert(_converter, in.audioBufferList, in.frameLength, out.mutableAudioBufferList, in.frameLength);
    return YES;
}

/* ---- what it can be told ---- */

- (void)tell:(UInt32)property layout:(AVAudioChannelLayout *)layout {
    const AudioChannelLayout *l = layout.layout;
    if (l) AudioConverterSetProperty(_converter, property, (UInt32)(offsetof(AudioChannelLayout, mChannelDescriptions) + l->mNumberChannelDescriptions * sizeof(AudioChannelDescription)), l);
}
- (BOOL)tell:(UInt32)property value:(UInt32)value { return !AudioConverterSetProperty(_converter, property, sizeof value, &value); }
- (UInt32)value:(UInt32)property {
    UInt32 value = 0;
    return AudioConverterGetProperty(_converter, property, &(UInt32){sizeof value}, &value) ? 0 : value;
}
- (NSData *)data:(UInt32)property {
    uint8_t bytes[1024] __attribute__((aligned(8)));
    UInt32 size = sizeof bytes;
    return AudioConverterGetProperty(_converter, property, &size, bytes) ? nil : [NSData dataWithBytes:bytes length:size];
}
- (NSArray<NSNumber *> *)channelMap {
    NSData *data = [self data:'chmp'];
    NSMutableArray *map = [NSMutableArray array];
    for (NSUInteger i = 0; i < data.length / sizeof(int32_t); i++) [map addObject:@(((const int32_t *)data.bytes)[i])];
    return map;
}
- (void)setChannelMap:(NSArray<NSNumber *> *)map {
    const UInt32 count = (UInt32)map.count;
    if (count != _outputFormat.channelCount) return;
    int32_t from[count];
    for (UInt32 i = 0; i < count; i++) from[i] = map[i].intValue;
    AudioConverterSetProperty(_converter, 'chmp', count * (UInt32)sizeof *from, from);
}
- (NSData *)magicCookie { return [self data:'cmgc'] ?: _cookie; }
- (void)setMagicCookie:(NSData *)cookie {
    if (cookie && !AudioConverterSetProperty(_converter, 'dmgc', (UInt32)cookie.length, cookie.bytes)) _cookie = [cookie copy];
}
- (void)setDownmix:(BOOL)on {
    if ([self tell:'dmix' value:on]) _downmix = on;
}
- (void)setDither:(BOOL)on {
    if ([self tell:'dith' value:on]) _dither = on;
}
- (void)setPrimeMethod:(AVAudioConverterPrimeMethod)method {
    if ([self tell:'prmm' value:(UInt32)method]) _primeMethod = method;
}
- (AVAudioConverterPrimeInfo)primeInfo {
    AVAudioConverterPrimeInfo info = {0, 0};
    AudioConverterGetProperty(_converter, 'prim', &(UInt32){sizeof info}, &info);
    return info;
}
- (void)setPrimeInfo:(AVAudioConverterPrimeInfo)info {}
@end

@implementation AVAudioConverter (Encoding)
- (NSInteger)bitRate { return [self value:'brat']; }
- (void)setBitRate:(NSInteger)rate { [self tell:'brat' value:(UInt32)MAX(0, MIN(rate, INT32_MAX))]; }
- (NSString *)bitRateStrategy { return _strategy; }
- (void)setBitRateStrategy:(NSString *)strategy {
    if (self.bitRate) _strategy = strategy;
}
- (NSInteger)maximumOutputPacketSize { return [self value:'xops']; }
- (NSArray<NSNumber *> *)rates:(UInt32)property {
    NSData *data = [self data:property];
    const double *ranges = data.bytes;
    NSMutableArray *rates = data ? [NSMutableArray array] : nil;
    for (NSUInteger i = 0; i < data.length / sizeof *ranges; i += 2) [rates addObject:@(ranges[i])]; /* each is one alone */
    return rates;
}
- (NSArray<NSNumber *> *)availableEncodeBitRates { return [self rates:'vebr']; }
- (NSArray<NSNumber *> *)applicableEncodeBitRates { return [self rates:'aebr']; }
- (NSArray<NSNumber *> *)availableEncodeSampleRates { return [self rates:'vesr']; }
- (NSArray<NSNumber *> *)applicableEncodeSampleRates { return [self rates:'aesr']; }
- (NSArray<NSNumber *> *)availableEncodeChannelLayoutTags {
    const UInt32 tag = [self value:'aecl'];
    return tag ? @[ @(tag) ] : nil;
}
@end
