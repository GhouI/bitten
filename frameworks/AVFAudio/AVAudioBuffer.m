/* AVAudioBuffer and AVAudioPCMBuffer: samples in memory. */
#import <AVFAudio/AVFAudio.h>
#include <stdlib.h>

@implementation AVAudioBuffer {
@protected
    AVAudioFormat *_format;
    AudioBufferList *_list;
}
- (AVAudioFormat *)format { return _format; }
- (const AudioBufferList *)audioBufferList { return _list; }
- (AudioBufferList *)mutableAudioBufferList { return _list; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

@implementation AVAudioPCMBuffer {
    AVAudioFrameCount _capacity, _length;
    void **_channels;
}
- (instancetype)initWithPCMFormat:(AVAudioFormat *)format frameCapacity:(AVAudioFrameCount)capacity {
    if (format.streamDescription->mFormatID != kAudioFormatLinearPCM) return nil;
    if ((self = [super init])) {
        _format = format;
        _capacity = capacity;
        UInt32 n = format.isInterleaved ? 1 : format.channelCount;
        UInt32 bpf = format.streamDescription->mBytesPerFrame;
        _list = calloc(1, sizeof(AudioBufferList) + (n ? n - 1 : 0) * sizeof(AudioBuffer));
        _channels = calloc(n, sizeof(void *));
        _list->mNumberBuffers = n;
        for (UInt32 i = 0; i < n; i++) {
            _channels[i] = calloc(capacity ? capacity : 1, bpf);
            _list->mBuffers[i].mNumberChannels = format.isInterleaved ? format.channelCount : 1;
            _list->mBuffers[i].mData = _channels[i];
            _list->mBuffers[i].mDataByteSize = 0;
        }
    }
    return self;
}
- (void)dealloc {
    for (UInt32 i = 0; _list && i < _list->mNumberBuffers; i++) free(_channels[i]);
    free(_channels);
    free(_list);
}
- (AVAudioFrameCount)frameCapacity { return _capacity; }
- (AVAudioFrameCount)frameLength { return _length; }
- (void)setFrameLength:(AVAudioFrameCount)n {
    if (n > _capacity) n = _capacity;
    _length = n;
    for (UInt32 i = 0; i < _list->mNumberBuffers; i++)
        _list->mBuffers[i].mDataByteSize = n * _format.streamDescription->mBytesPerFrame;
}
- (NSUInteger)stride { return _format.isInterleaved ? _format.channelCount : 1; }
- (float *const *)floatChannelData {
    return _format.commonFormat == AVAudioPCMFormatFloat32 ? (float *const *)_channels : NULL;
}
- (int16_t *const *)int16ChannelData {
    return _format.commonFormat == AVAudioPCMFormatInt16 ? (int16_t *const *)_channels : NULL;
}
- (int32_t *const *)int32ChannelData {
    return _format.commonFormat == AVAudioPCMFormatInt32 ? (int32_t *const *)_channels : NULL;
}
@end
