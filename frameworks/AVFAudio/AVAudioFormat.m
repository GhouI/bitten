/* AVAudioFormat and AVAudioChannelLayout: linear PCM in the forms programs
 * compute with, and whatever else a file or a stream may be. */
#import <AVFAudio/AVFAudio.h>
#include <stdlib.h>
#include <string.h>

extern OSStatus AudioFormatGetPropertyInfo(UInt32, UInt32, const void *, UInt32 *), AudioFormatGetProperty(UInt32, UInt32, const void *, UInt32 *, void *);
enum { UseDescriptions = 0, UseBitmap = 1 << 16 };

@implementation AVAudioChannelLayout {
    NSData *_layout;
}
+ (instancetype)layoutWithLayoutTag:(AudioChannelLayoutTag)tag { return [[self alloc] initWithLayoutTag:tag]; }
+ (instancetype)layoutWithLayout:(const AudioChannelLayout *)layout { return [[self alloc] initWithLayout:layout]; }
- (instancetype)initWithLayoutTag:(AudioChannelLayoutTag)tag {
    if (tag == UseDescriptions || tag == UseBitmap) return nil; /* which say nothing alone */
    return [self initWithLayout:&(AudioChannelLayout){.mChannelLayoutTag = tag}];
}
- (instancetype)initWithLayout:(const AudioChannelLayout *)layout {
    if (!layout || !(self = [super init])) return nil;
    const UInt32 more = layout->mNumberChannelDescriptions > 1 ? layout->mNumberChannelDescriptions - 1 : 0;
    _layout = [NSData dataWithBytes:layout length:sizeof *layout + more * sizeof(AudioChannelDescription)];
    return self;
}
- (const AudioChannelLayout *)layout { return _layout.bytes; }
- (AudioChannelLayoutTag)layoutTag { return self.layout->mChannelLayoutTag; }
- (AVAudioChannelCount)channelCount {
    const AudioChannelLayout *l = self.layout;
    return l->mChannelLayoutTag == UseDescriptions ? l->mNumberChannelDescriptions
           : l->mChannelLayoutTag == UseBitmap ? (AVAudioChannelCount)__builtin_popcount(l->mChannelBitmap) : l->mChannelLayoutTag & 0xffff;
}
- (NSArray<NSNumber *> *)_bn_labels {
    const AudioChannelLayout *l = self.layout;
    NSMutableData *described = [_layout mutableCopy];
    const UInt32 tag = l->mChannelLayoutTag, property = tag == UseBitmap ? 'cmpb' : 'cmpl', *of = tag == UseBitmap ? &l->mChannelBitmap : &tag;
    UInt32 size = 0;
    if (tag != UseDescriptions) {
        if (AudioFormatGetPropertyInfo(property, sizeof *of, of, &size)) return nil;
        described.length = size;
        if (AudioFormatGetProperty(property, sizeof *of, of, &size, described.mutableBytes)) return nil;
    }
    const AudioChannelLayout *all = described.bytes;
    NSMutableArray *labels = [NSMutableArray array];
    for (UInt32 i = 0; i < all->mNumberChannelDescriptions; i++) [labels addObject:@(all->mChannelDescriptions[i].mChannelLabel)];
    return labels;
}
- (BOOL)isEqual:(id)other { return [other isKindOfClass:AVAudioChannelLayout.class] && [_layout isEqual:((AVAudioChannelLayout *)other)->_layout]; }
- (NSUInteger)hash { return _layout.hash; }
@end

@implementation AVAudioFormat {
    AudioStreamBasicDescription _asbd;
    AVAudioCommonFormat _common;
}
- (instancetype)initStandardFormatWithSampleRate:(double)rate channels:(AVAudioChannelCount)channels {
    return [self initWithCommonFormat:AVAudioPCMFormatFloat32 sampleRate:rate channels:channels interleaved:NO];
}
- (instancetype)initStandardFormatWithSampleRate:(double)rate channelLayout:(AVAudioChannelLayout *)layout {
    return [self initWithCommonFormat:AVAudioPCMFormatFloat32 sampleRate:rate interleaved:NO channelLayout:layout];
}
static AudioStreamBasicDescription described(AVAudioCommonFormat format, double rate, AVAudioChannelCount channels, BOOL interleaved) {
    const UInt32 bytes = format == AVAudioPCMFormatFloat64 ? 8 : format == AVAudioPCMFormatInt16 ? 2 : 4, frame = interleaved ? bytes * channels : bytes;
    const UInt32 flags = kAudioFormatFlagIsPacked | (format <= AVAudioPCMFormatFloat64 ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger) |
                         (interleaved ? 0 : kAudioFormatFlagIsNonInterleaved);
    return (AudioStreamBasicDescription){rate, kAudioFormatLinearPCM, flags, frame, 1, frame, channels, bytes * 8, 0};
}
- (instancetype)initWithCommonFormat:(AVAudioCommonFormat)format sampleRate:(double)rate channels:(AVAudioChannelCount)channels interleaved:(BOOL)interleaved {
    if (format == AVAudioOtherFormat || format > AVAudioPCMFormatInt32) return nil;
    const AudioStreamBasicDescription asbd = described(format, rate, channels, interleaved);
    return [self initWithStreamDescription:&asbd];
}
- (instancetype)initWithCommonFormat:(AVAudioCommonFormat)format sampleRate:(double)rate interleaved:(BOOL)interleaved channelLayout:(AVAudioChannelLayout *)layout {
    if ((self = [self initWithCommonFormat:format sampleRate:rate channels:layout.channelCount interleaved:interleaved])) _channelLayout = layout;
    return self;
}
- (instancetype)initWithStreamDescription:(const AudioStreamBasicDescription *)asbd { return [self initWithStreamDescription:asbd channelLayout:nil]; }
- (instancetype)initWithStreamDescription:(const AudioStreamBasicDescription *)asbd channelLayout:(AVAudioChannelLayout *)layout {
    if (!asbd || !(asbd->mSampleRate > 0) || !asbd->mChannelsPerFrame || (layout && layout.channelCount != asbd->mChannelsPerFrame)) return nil;
    if (!(self = [super init])) return nil;
    _asbd = *asbd;
    _channelLayout = layout;
    for (AVAudioCommonFormat f = AVAudioPCMFormatFloat32; !_common && f <= AVAudioPCMFormatInt32; f++) {
        const AudioStreamBasicDescription same = described(f, asbd->mSampleRate, asbd->mChannelsPerFrame, self.interleaved);
        /* whether it is called packed does not matter: it is by its size */
        _asbd.mFormatFlags |= kAudioFormatFlagIsPacked;
        if (!memcmp(&_asbd, &same, offsetof(AudioStreamBasicDescription, mReserved))) _common = f;
        _asbd.mFormatFlags = asbd->mFormatFlags;
    }
    return self;
}
- (instancetype)initWithSettings:(NSDictionary<NSString *, id> *)settings {
    NSNumber *bits = settings[AVLinearPCMBitDepthKey];
    const BOOL real = [settings[AVLinearPCMIsFloatKey] boolValue], apart = [settings[AVLinearPCMIsNonInterleaved] boolValue];
    AudioStreamBasicDescription f = {[settings[AVSampleRateKey] doubleValue], [settings[AVFormatIDKey] unsignedIntValue], 0, 0, 0, 0, [settings[AVNumberOfChannelsKey] unsignedIntValue], 0, 0};
    if (f.mFormatID == kAudioFormatLinearPCM) {
        f.mBitsPerChannel = bits ? bits.unsignedIntValue : real ? 32 : 16;
        f.mFormatFlags = kAudioFormatFlagIsPacked | (real ? kAudioFormatFlagIsFloat : f.mBitsPerChannel > 8 ? kAudioFormatFlagIsSignedInteger : 0) |
                         ([settings[AVLinearPCMIsBigEndianKey] boolValue] ? kAudioFormatFlagIsBigEndian : 0) | (apart ? kAudioFormatFlagIsNonInterleaved : 0);
        f.mFramesPerPacket = 1;
        f.mBytesPerFrame = f.mBytesPerPacket = f.mBitsPerChannel / 8 * (apart ? 1 : f.mChannelsPerFrame);
    } else if (f.mFormatID == kAudioFormatMPEG4AAC) f.mFramesPerPacket = 1024;
    else return nil;
    NSData *layout = settings[AVChannelLayoutKey];
    return [self initWithStreamDescription:&f channelLayout:layout.length >= sizeof(AudioChannelLayout) ? [AVAudioChannelLayout layoutWithLayout:layout.bytes] : nil];
}
- (NSDictionary<NSString *, id> *)settings {
    NSMutableDictionary *all = [@{AVFormatIDKey : @(_asbd.mFormatID), AVSampleRateKey : @(_asbd.mSampleRate), AVNumberOfChannelsKey : @(_asbd.mChannelsPerFrame)} mutableCopy];
    if (_asbd.mFormatID == kAudioFormatLinearPCM)
        [all addEntriesFromDictionary:@{
            AVLinearPCMBitDepthKey : @(_asbd.mBitsPerChannel), AVLinearPCMIsFloatKey : @((_asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0),
            AVLinearPCMIsBigEndianKey : @((_asbd.mFormatFlags & kAudioFormatFlagIsBigEndian) != 0), AVLinearPCMIsNonInterleaved : @(!self.interleaved),
        }];
    if (_channelLayout) {
        const AudioChannelLayout *l = _channelLayout.layout;
        const UInt32 more = l->mNumberChannelDescriptions > 1 ? l->mNumberChannelDescriptions - 1 : 0;
        all[AVChannelLayoutKey] = [NSData dataWithBytes:l length:sizeof *l + more * sizeof(AudioChannelDescription)];
    }
    return all;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (double)sampleRate { return _asbd.mSampleRate; }
- (AVAudioChannelCount)channelCount { return _asbd.mChannelsPerFrame; }
- (AVAudioCommonFormat)commonFormat { return _common; }
- (BOOL)isInterleaved { return !(_asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved); }
- (BOOL)isStandard { return _common == AVAudioPCMFormatFloat32 && !self.interleaved; }
- (const AudioStreamBasicDescription *)streamDescription { return &_asbd; }
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:[AVAudioFormat class]]) return NO;
    AVAudioFormat *f = o;
    if (f.sampleRate != self.sampleRate || f.channelCount != self.channelCount || f.commonFormat != _common || f.interleaved != self.interleaved) return NO;
    if (_common == AVAudioOtherFormat && memcmp(&_asbd, &f->_asbd, sizeof _asbd)) return NO;
    return _channelLayout == f->_channelLayout || !_channelLayout || !f->_channelLayout || [_channelLayout isEqual:f->_channelLayout];
}
- (NSUInteger)hash { return (NSUInteger)self.sampleRate ^ self.channelCount; }
- (NSString *)description {
    static NSString *const names[] = {@"PCM", @"Float32", @"Float64", @"Int16", @"Int32"};
    const UInt32 kind = __builtin_bswap32(_asbd.mFormatID);
    NSString *what = _asbd.mFormatID != kAudioFormatLinearPCM ? [[NSString alloc] initWithBytes:&kind length:4 encoding:NSASCIIStringEncoding]
                                                              : [names[_common] stringByAppendingString:self.interleaved ? @", interleaved" : @", deinterleaved"];
    return [NSString stringWithFormat:@"<AVAudioFormat %p: %u ch, %g Hz, %@>", (void *)self, self.channelCount, self.sampleRate, what];
}
@end
