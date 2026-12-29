/* The sound of files, read through AudioFile, and the reader that decodes it
 * through ExtAudioFile. Movies with pictures are not opened at all. */
#import "AVHost.h"
#include <stdlib.h>

@implementation BNSoundFile {
@package
    AudioFileID _file;
}
static UInt32 property(AudioFileID file, AudioFilePropertyID name, UInt32 size, void *to) { return AudioFileGetProperty(file, name, &size, to) ? 0 : size; }
+ (BNSoundFile *)soundFileWithURL:(NSURL *)URL { return URL.isFileURL ? [[self alloc] initWithURL:URL] : nil; }
- (instancetype)initWithURL:(NSURL *)URL {
    if (!(self = [super init])) return nil;
    UInt32 pictures = 0, layout[8], cookieSize = 0;
    if (AudioFileOpenURL((__bridge CFURLRef)URL, kAudioFileReadPermission, 0, &_file) || !property(_file, 'vide', sizeof pictures, &pictures) || pictures) return nil;
    property(_file, kAudioFilePropertyDataFormat, sizeof _format, &_format);
    property(_file, kAudioFilePropertyAudioDataByteCount, sizeof _bytes, &_bytes);
    property(_file, kAudioFilePropertyAudioDataPacketCount, sizeof _packets, &_packets);
    _frames = _packets * _format.mFramesPerPacket;
    AudioFilePacketTableInfo table;
    if (property(_file, kAudioFilePropertyPacketTableInfo, sizeof table, &table)) {
        _frames = table.mNumberValidFrames;
        _lead = table.mPrimingFrames;
    }
    property(_file, 'late', sizeof _delay, &_delay);
    _frames += _delay;
    _duration = CMTimeMake(_frames, (int32_t)_format.mSampleRate);
    AudioFileGetPropertyInfo(_file, kAudioFilePropertyMagicCookieData, &cookieSize, NULL);
    NSMutableData *cookie = [NSMutableData dataWithLength:cookieSize];
    if (cookieSize) property(_file, kAudioFilePropertyMagicCookieData, cookieSize, cookie.mutableBytes);
    return CMAudioFormatDescriptionCreate(NULL, &_format, property(_file, kAudioFilePropertyChannelLayout, sizeof layout, layout), layout, cookieSize,
                                          cookieSize ? cookie.bytes : NULL, NULL, &_formatDescription) ? nil : self;
}
- (void)dealloc {
    if (_formatDescription) CFRelease(_formatDescription);
    if (_file) AudioFileClose(_file);
}
/* As in the file, or floats of what is decoded. */
- (AudioStreamBasicDescription)plainFormat {
    if (_format.mFormatID == kAudioFormatLinearPCM) return _format;
    UInt32 channels = _format.mChannelsPerFrame, frame = channels * 4;
    return (AudioStreamBasicDescription){_format.mSampleRate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, frame, 1, frame, channels, 32, 0};
}
- (CMSampleBufferRef)newSamplesFrom:(int64_t)first count:(int64_t)count {
    if (first < 0 || first >= _packets || count < 1) return NULL;
    BOOL coded = _format.mFormatID != kAudioFormatLinearPCM;
    UInt32 packets = (UInt32)MIN(count, _packets - first), largest = 0;
    property(_file, kAudioFilePropertyMaximumPacketSize, sizeof largest, &largest);
    UInt32 bytes = packets * largest;
    AudioStreamPacketDescription *each = coded ? malloc(packets * sizeof *each) : NULL;
    void *data = malloc(bytes);
    CMBlockBufferRef block = NULL;
    CMSampleBufferRef made = NULL;
    if (!AudioFileReadPacketData(_file, false, &bytes, each, first, &packets, data) &&
        !CMBlockBufferCreateWithMemoryBlock(NULL, NULL, bytes, NULL, NULL, 0, bytes, kCMBlockBufferAssureMemoryNowFlag, &block)) {
        CMBlockBufferReplaceDataBytes(data, block, 0, bytes);
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, _formatDescription, packets,
                                                             CMTimeMake(_delay + first * _format.mFramesPerPacket - _lead, (int32_t)_format.mSampleRate), each, &made);
        CFRelease(block);
    }
    free(data);
    free(each);
    return made;
}
@end

@implementation BNSoundReader {
    BNSoundFile *_file;
    int64_t _at, _end;       /* frames */
    int64_t _packet, _skip;  /* of what is stored: the next to read, and frames of it to leave out */
    ExtAudioFileRef _decoder;
    CMFormatDescriptionRef _plain;
}
- (instancetype)initWithFile:(BNSoundFile *)file stored:(BOOL)stored from:(int64_t)first to:(int64_t)end {
    if (!(self = [super init])) return nil;
    const AudioStreamBasicDescription plain = file.plainFormat;
    const UInt32 each = file.format.mFramesPerPacket, channels = plain.mChannelsPerFrame;
    _file = file;
    const int64_t before = file.lead - file.delay;
    _at = MAX(first, file.delay);
    _end = end > file.frames ? file.frames : end;
    _packet = (_at + before) / each;
    if (each > 1 && _packet) _packet--; /* a packet needs the one before it to come out right */
    _skip = _at + before - _packet * each;
    if (stored || each == 1) return self;
    static const UInt32 leftFirst[9] = {0, 100, 101, 113, 115, 117, 121, 0, 126}; /* kAudioChannelLayoutTag_MPEG_5_1_A, and so on */
    const UInt32 layout[8] = {leftFirst[channels] << 16 | channels};
    if (ExtAudioFileWrapAudioFileID(file->_file, false, &_decoder) ||
        ExtAudioFileSetProperty(_decoder, kExtAudioFileProperty_ClientDataFormat, sizeof plain, &plain) ||
        ExtAudioFileSetProperty(_decoder, kExtAudioFileProperty_ClientChannelLayout, sizeof layout, layout) ||
        CMAudioFormatDescriptionCreate(NULL, &plain, sizeof layout, layout, 0, NULL, NULL, &_plain)) return nil;
    if (_at < _end) ExtAudioFileSeek(_decoder, _at - file.delay);
    return self;
}
- (void)dealloc {
    if (_decoder) ExtAudioFileDispose(_decoder);
    if (_plain) CFRelease(_plain);
}
static void trim(CMSampleBufferRef samples, CFStringRef key, int64_t frames, double rate) {
    if (frames <= 0) return;
    CFDictionaryRef length = CMTimeCopyAsDictionary(CMTimeMake(frames, (int32_t)rate), NULL);
    CMSetAttachment(samples, key, length, 1 /* carried on to copies */);
    CFRelease(length);
}
- (CMSampleBufferRef)newSamples:(int64_t)count {
    if (_failed || _at >= _end || count < 1) return NULL;
    if (count > _end - _at) count = _end - _at;
    CMSampleBufferRef made = NULL;
    if (!_decoder) {
        const int64_t each = _file.format.mFramesPerPacket, packets = (_skip + count + each - 1) / each;
        if (!(made = [_file newSamplesFrom:_packet count:packets])) {
            _failed = YES;
            return NULL;
        }
        int64_t frames = packets * each - _skip, over = _at + frames - _end;
        trim(made, kCMSampleBufferAttachmentKey_TrimDurationAtStart, _skip, _file.format.mSampleRate);
        trim(made, kCMSampleBufferAttachmentKey_TrimDurationAtEnd, over, _file.format.mSampleRate);
        _packet += packets;
        _at += frames;
        _skip = 0;
        return made;
    }
    const AudioStreamBasicDescription plain = _file.plainFormat;
    UInt32 frames = (UInt32)count;
    AudioBufferList list = {1, {{plain.mChannelsPerFrame, frames * plain.mBytesPerFrame, malloc((size_t)frames * plain.mBytesPerFrame)}}};
    CMBlockBufferRef block = NULL;
    if (ExtAudioFileRead(_decoder, &frames, &list) || !frames) _failed = YES;
    size_t bytes = (size_t)frames * plain.mBytesPerFrame;
    if (!_failed && !CMBlockBufferCreateWithMemoryBlock(NULL, NULL, bytes, NULL, NULL, 0, bytes, kCMBlockBufferAssureMemoryNowFlag, &block)) {
        CMBlockBufferReplaceDataBytes(list.mBuffers[0].mData, block, 0, bytes);
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, _plain, frames, CMTimeMake(_at, (int32_t)plain.mSampleRate), NULL, &made);
        CFRelease(block);
        _at += frames;
    }
    free(list.mBuffers[0].mData);
    return made;
}
@end
