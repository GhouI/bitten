/* AVAudioBuffer: samples (AVAudioPCMBuffer) or packets (AVAudioCompressedBuffer) in memory. */
#import "AVAudioGraph.h"
#include <stdlib.h>
#include <string.h>

@implementation AVAudioBuffer {
@protected
    AVAudioFormat *_format;
    AudioBufferList *_list;
}
- (AVAudioFormat *)format { return _format; }
- (const AudioBufferList *)audioBufferList { return _list; }
- (AudioBufferList *)mutableAudioBufferList { return _list; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (id)mutableCopyWithZone:(NSZone *)zone { return [self copyWithZone:zone]; }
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
- (id)copyWithZone:(NSZone *)zone {
    AVAudioPCMBuffer *made = [[AVAudioPCMBuffer alloc] initWithPCMFormat:_format frameCapacity:_capacity];
    made.frameLength = _length;
    for (UInt32 i = 0; i < _list->mNumberBuffers; i++) memcpy(made->_channels[i], _list->mBuffers[i].mData, (size_t)_length * _format.streamDescription->mBytesPerFrame);
    return made;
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

@implementation AVAudioCompressedBuffer {
    AVAudioPacketCount _packets;
}
- (instancetype)initWithFormat:(AVAudioFormat *)format packetCapacity:(AVAudioPacketCount)capacity maximumPacketSize:(NSInteger)most {
    REQUIRE(format != nil && format.streamDescription->mFormatID != kAudioFormatLinearPCM);
    REQUIRE(most > 0 && (uint64_t)most * capacity <= UINT32_MAX);
    if ((self = [super init])) {
        _format = format;
        _packetCapacity = capacity;
        _maximumPacketSize = most;
        _byteCapacity = (uint32_t)most * capacity;
        _data = calloc(_byteCapacity ? _byteCapacity : 1, 1);
        if (!format.streamDescription->mBytesPerPacket) _packetDescriptions = calloc(capacity ? capacity : 1, sizeof *_packetDescriptions);
        _list = calloc(1, sizeof *_list);
        *_list = (AudioBufferList){1, {{format.channelCount, 0, _data}}};
    }
    return self;
}
- (instancetype)initWithFormat:(AVAudioFormat *)format packetCapacity:(AVAudioPacketCount)capacity {
    REQUIRE(format.streamDescription->mBytesPerPacket != 0);
    return [self initWithFormat:format packetCapacity:capacity maximumPacketSize:format.streamDescription->mBytesPerPacket];
}
- (void)dealloc {
    free(_data);
    free(_packetDescriptions);
    free(_list);
}
- (id)copyWithZone:(NSZone *)zone {
    AVAudioCompressedBuffer *made = [[AVAudioCompressedBuffer alloc] initWithFormat:_format packetCapacity:_packetCapacity maximumPacketSize:_maximumPacketSize];
    made.byteLength = self.byteLength;
    made.packetCount = _packets;
    memcpy(made->_data, _data, made.byteLength);
    if (_packetDescriptions) memcpy(made->_packetDescriptions, _packetDescriptions, _packets * sizeof *_packetDescriptions);
    return made;
}
- (AVAudioPacketCount)packetCount { return _packets; }
- (void)setPacketCount:(AVAudioPacketCount)n { _packets = MIN(n, _packetCapacity); }
- (uint32_t)byteLength { return MIN(_list->mBuffers[0].mDataByteSize, _byteCapacity); }
- (void)setByteLength:(uint32_t)n { _list->mBuffers[0].mDataByteSize = MIN(n, _byteCapacity); }
@end
