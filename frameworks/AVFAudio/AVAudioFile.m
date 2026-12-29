/* AVAudioFile: a file of sound read into buffers or written from them, through
 * ExtAudioFile. */
#import <AVFAudio/AVFAudio.h>
#include <AudioToolbox/AudioToolbox.h>

extern OSStatus AudioConverterSetProperty(void *converter, UInt32 property, UInt32 size, const void *value);

static BOOL failed(OSStatus status, NSError **error) {
    if (error) *error = [NSError errorWithDomain:@"com.apple.coreaudio.avfaudio" code:status userInfo:nil];
    return NO;
}

@implementation AVAudioFile {
    ExtAudioFileRef _file;
}
- (instancetype)initForReading:(NSURL *)url error:(NSError **)error {
    return [self initForReading:url commonFormat:AVAudioPCMFormatFloat32 interleaved:NO error:error];
}
- (instancetype)initForReading:(NSURL *)url commonFormat:(AVAudioCommonFormat)common interleaved:(BOOL)interleaved error:(NSError **)error {
    if (!(self = [super init])) return nil;
    OSStatus status = ExtAudioFileOpenURL((__bridge CFURLRef)url, &_file);
    if (!status) status = [self describe:url commonFormat:common interleaved:interleaved channelLayout:nil];
    if (!status) return self;
    failed(status, error);
    return nil;
}
- (instancetype)initForWriting:(NSURL *)url settings:(NSDictionary<NSString *, id> *)settings error:(NSError **)error {
    return [self initForWriting:url settings:settings commonFormat:AVAudioPCMFormatFloat32 interleaved:NO error:error];
}
/* The samples that files of a type have which are most like those asked for:
 * their size and kind are the program's to say, their order may be the type's.
 * In a file the channels are never apart. */
static BOOL stored(UInt32 type, AudioStreamBasicDescription *format) {
    const AudioFileTypeAndFormatID both = {type, format->mFormatID};
    const UInt32 wanted = format->mFormatFlags & ~(UInt32)kAudioFormatFlagIsNonInterleaved;
    AudioStreamBasicDescription all[16];
    UInt32 size = sizeof all;
    BOOL found = NO;
    if (AudioFileGetGlobalInfo(kAudioFileGlobalInfo_AvailableStreamDescriptionsForFormat, sizeof both, &both, &size, all)) return NO;
    if (format->mFormatID != kAudioFormatLinearPCM) return YES; /* there is one way to encode it */
    for (UInt32 i = 0; i < size / sizeof *all; i++) {
        const UInt32 flags = all[i].mFormatFlags;
        if (all[i].mBitsPerChannel != format->mBitsPerChannel || (flags ^ wanted) & kAudioFormatFlagIsFloat || (found && flags != wanted)) continue;
        format->mFormatFlags = flags;
        found = YES;
    }
    format->mFramesPerPacket = 1;
    format->mBytesPerFrame = format->mBytesPerPacket = format->mChannelsPerFrame * format->mBitsPerChannel / 8;
    return found;
}
/* How the settings want it encoded, where there is an encoder. AVAssetWriter's too. */
extern OSStatus BNSetEncoding(ExtAudioFileRef file, NSDictionary<NSString *, id> *settings, UInt32 channels);
OSStatus BNSetEncoding(ExtAudioFileRef file, NSDictionary<NSString *, id> *settings, UInt32 channels) {
    NSNumber *all = settings[AVEncoderBitRateKey], *each = settings[AVEncoderBitRatePerChannelKey], *quality = settings[AVEncoderAudioQualityForVBRKey];
    const BOOL varies = quality && [settings[AVEncoderBitRateStrategyKey] isEqual:AVAudioBitRateStrategy_Variable];
    if (!varies && !all && !each) return 0;
    void *converter = NULL;
    const UInt32 value = varies ? quality.unsignedIntValue : all ? all.unsignedIntValue : each.unsignedIntValue * channels;
    const OSStatus status = ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioConverter, &(UInt32){sizeof converter}, &converter);
    return status ? status : AudioConverterSetProperty(converter, varies ? 'vbrq' : 'brat', sizeof value, &value);
}
/* The type goes by the extension, unless the settings say it. */
- (instancetype)initForWriting:(NSURL *)url settings:(NSDictionary<NSString *, id> *)settings commonFormat:(AVAudioCommonFormat)common interleaved:(BOOL)interleaved
                         error:(NSError **)error {
    if (!(self = [super init])) return nil;
    AVAudioFormat *asked = [[AVAudioFormat alloc] initWithSettings:settings];
    NSNumber *said = settings[AVAudioFileTypeKey];
    __attribute__((objc_precise_lifetime)) NSString *extension = url.pathExtension;
    const CFStringRef named = (__bridge CFStringRef)extension;
    UInt32 types[16] = {said.unsignedIntValue}, size = said ? sizeof *types : sizeof types;
    OSStatus status = kAudioFileUnsupportedDataFormatError;
    if (!said && (!extension || AudioFileGetGlobalInfo(kAudioFileGlobalInfo_TypesForExtension, sizeof named, &named, &size, types))) size = 0;
    if (!size) status = kAudioFileUnsupportedFileTypeError;
    if (common == AVAudioOtherFormat || common > AVAudioPCMFormatInt32) asked = nil;
    for (UInt32 i = 0; asked && i < size / sizeof *types; i++) {
        AudioStreamBasicDescription format = *asked.streamDescription;
        if (!stored(types[i], &format)) continue;
        status = ExtAudioFileCreateWithURL((__bridge CFURLRef)url, types[i], &format, asked.channelLayout.layout, kAudioFileFlags_EraseFile, &_file);
        break;
    }
    if (!status) status = [self describe:url commonFormat:common interleaved:interleaved channelLayout:asked.channelLayout];
    if (!status && asked.streamDescription->mFormatID != kAudioFormatLinearPCM) status = BNSetEncoding(_file, settings, asked.channelCount);
    if (!status) return self;
    failed(status, error);
    return nil;
}
/* What the file that was opened is, and what its buffers are to be: their
 * channels are in the order that was asked for, or else in the file's. */
- (OSStatus)describe:(NSURL *)url commonFormat:(AVAudioCommonFormat)common interleaved:(BOOL)interleaved channelLayout:(AVAudioChannelLayout *)asked {
    AudioStreamBasicDescription format;
    AudioChannelLayout layout;
    UInt32 size = sizeof format, length = sizeof _length, room = sizeof layout;
    OSStatus status = ExtAudioFileGetProperty(_file, kExtAudioFileProperty_FileDataFormat, &size, &format);
    if (!status) status = ExtAudioFileGetProperty(_file, kExtAudioFileProperty_FileLengthFrames, &length, &_length);
    if (!status) {
        AVAudioChannelLayout *named = ExtAudioFileGetProperty(_file, kExtAudioFileProperty_FileChannelLayout, &room, &layout) ? nil : [AVAudioChannelLayout layoutWithLayout:&layout];
        _url = url;
        _fileFormat = [[AVAudioFormat alloc] initWithStreamDescription:&format channelLayout:named];
        if (named && asked) named = asked;
        _processingFormat = named ? [[AVAudioFormat alloc] initWithCommonFormat:common sampleRate:format.mSampleRate interleaved:interleaved channelLayout:named]
                                  : [[AVAudioFormat alloc] initWithCommonFormat:common sampleRate:format.mSampleRate channels:format.mChannelsPerFrame interleaved:interleaved];
        status = !_processingFormat ? kExtAudioFileError_NonPCMClientFormat
                                    : ExtAudioFileSetProperty(_file, kExtAudioFileProperty_ClientDataFormat, sizeof format, _processingFormat.streamDescription);
    }
    return status;
}
- (void)dealloc { [self close]; }
- (void)close {
    if (_file) ExtAudioFileDispose(_file);
    _file = NULL;
}
- (BOOL)isOpen { return _file != NULL; }
- (AVAudioFramePosition)framePosition {
    int64_t at = 0;
    if (_file) ExtAudioFileTell(_file, &at);
    return at;
}
- (void)setFramePosition:(AVAudioFramePosition)at {
    if (_file) ExtAudioFileSeek(_file, at);
}
- (BOOL)readIntoBuffer:(AVAudioPCMBuffer *)buffer error:(NSError **)error { return [self readIntoBuffer:buffer frameCount:buffer.frameCapacity error:error]; }
/* At the end of the file it is NO, without an error: there is none. */
- (BOOL)readIntoBuffer:(AVAudioPCMBuffer *)buffer frameCount:(AVAudioFrameCount)frames error:(NSError **)error {
    if (!_file || !buffer || ![buffer.format isEqual:_processingFormat]) return failed(-50, error);
    buffer.frameLength = frames; /* no more than there is room for */
    frames = buffer.frameLength;
    if (!frames) return YES;
    OSStatus status = ExtAudioFileRead(_file, &frames, buffer.mutableAudioBufferList);
    buffer.frameLength = status ? 0 : frames;
    return status ? failed(status, error) : frames > 0;
}
- (BOOL)writeFromBuffer:(const AVAudioPCMBuffer *)buffer error:(NSError **)error {
    if (!_file || !buffer || ![buffer.format isEqual:_processingFormat]) return failed(-50, error);
    const OSStatus status = ExtAudioFileWrite(_file, buffer.frameLength, buffer.audioBufferList);
    ExtAudioFileGetProperty(_file, kExtAudioFileProperty_FileLengthFrames, &(UInt32){sizeof _length}, &_length);
    return status ? failed(status, error) : YES;
}
@end
