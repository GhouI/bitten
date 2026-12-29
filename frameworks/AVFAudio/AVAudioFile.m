/* AVAudioFile: a file of sound read into buffers, through ExtAudioFile. */
#import <AVFAudio/AVFAudio.h>
#include <AudioToolbox/AudioToolbox.h>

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
    AudioStreamBasicDescription format;
    AudioChannelLayout layout;
    UInt32 size = sizeof format, length = sizeof _length, room = sizeof layout;
    OSStatus status = ExtAudioFileOpenURL((__bridge CFURLRef)url, &_file);
    if (!status) status = ExtAudioFileGetProperty(_file, kExtAudioFileProperty_FileDataFormat, &size, &format);
    if (!status) status = ExtAudioFileGetProperty(_file, kExtAudioFileProperty_FileLengthFrames, &length, &_length);
    if (!status) {
        AVAudioChannelLayout *named = ExtAudioFileGetProperty(_file, kExtAudioFileProperty_FileChannelLayout, &room, &layout) ? nil : [AVAudioChannelLayout layoutWithLayout:&layout];
        _url = url;
        _fileFormat = [[AVAudioFormat alloc] initWithStreamDescription:&format channelLayout:named];
        _processingFormat = named ? [[AVAudioFormat alloc] initWithCommonFormat:common sampleRate:format.mSampleRate interleaved:interleaved channelLayout:named]
                                  : [[AVAudioFormat alloc] initWithCommonFormat:common sampleRate:format.mSampleRate channels:format.mChannelsPerFrame interleaved:interleaved];
        status = !_processingFormat ? kExtAudioFileError_NonPCMClientFormat
                                    : ExtAudioFileSetProperty(_file, kExtAudioFileProperty_ClientDataFormat, sizeof format, _processingFormat.streamDescription);
    }
    if (!status) return self;
    failed(status, error);
    return nil;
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
@end
