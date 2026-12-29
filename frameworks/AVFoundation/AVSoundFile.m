/* The sound of files, read through AudioFile, and the reader that decodes it
 * through ExtAudioFile. Movies with pictures are not opened at all. */
#import "AVHost.h"
#include <stdlib.h>

/* The one of the breaks that a packet comes after, or a time. */
static NSUInteger break_before(NSData *breaks, BOOL timed, int64_t is) {
    const BNBreak *all = breaks.bytes;
    NSUInteger low = 0, high = breaks.length / sizeof *all;
    while (high - low > 1) {
        const NSUInteger middle = (low + high) / 2;
        if ((timed ? all[middle].at : all[middle].packet) <= is) low = middle;
        else high = middle;
    }
    return low;
}
int64_t BNTimeOfFrame(NSData *breaks, int64_t frame) {
    const BNBreak *is = (const BNBreak *)breaks.bytes + break_before(breaks, NO, frame / BNPacketFrames);
    return is->at + frame - is->packet * BNPacketFrames;
}
int64_t BNFrameAtTime(NSData *breaks, int64_t time) {
    const BNBreak *all = breaks.bytes;
    const NSUInteger i = break_before(breaks, YES, time);
    const int64_t frame = MAX(time - all[i].at, 0) + all[i].packet * BNPacketFrames;
    return i + 1 < breaks.length / sizeof *all ? MIN(frame, all[i + 1].packet * BNPacketFrames) : frame;
}
/* Times that differ by less than can be told from sound that goes on are often
 * only rounded, and to follow them in what is decoded would be heard. They are
 * followed as far as they differ by more, which for clocks that drift is a frame
 * now and then. A real gap stays as it is, and so does all until a frame, the
 * first that is heard. */
static NSData *smooth(NSData *breaks, double rate, int64_t frame) {
    const int64_t little = (int64_t)(rate / 1000);
    const BNBreak *all = breaks.bytes;
    NSUInteger i = break_before(breaks, NO, frame / BNPacketFrames);
    NSMutableData *made = [NSMutableData dataWithBytes:all length:(i + 1) * sizeof *all];
    BNBreak last = all[i];
    while (++i < breaks.length / sizeof *all) {
        const int64_t next = last.at + (all[i].packet - last.packet) * BNPacketFrames, off = all[i].at - next;
        if (llabs(off) <= little) continue;
        last = (BNBreak){all[i].packet, off > 2 * little ? all[i].at : off > 0 ? next + off - little : next + off + little};
        [made appendBytes:&last length:sizeof last];
    }
    return made;
}

@implementation BNSoundFile {
@package
    AudioFileID _file;
    NSData *_breaks;
    int64_t _first, _last; /* decoded frames: the first that is heard, and the end of them */
    int64_t _zero;         /* when the file starts, by the breaks' times */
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
    _last = _packets * _format.mFramesPerPacket;
    AudioFilePacketTableInfo table;
    if (property(_file, kAudioFilePropertyPacketTableInfo, sizeof table, &table)) {
        _first = table.mPrimingFrames;
        _last = _first + table.mNumberValidFrames;
    }
    property(_file, 'late', sizeof _delay, &_delay);
    UInt32 gaps = 0;
    AudioFileGetPropertyInfo(_file, 'gaps', &gaps, NULL);
    NSMutableData *breaks = [NSMutableData dataWithLength:sizeof(BNBreak) + gaps];
    if (gaps) property(_file, 'gaps', gaps, (BNBreak *)breaks.mutableBytes + 1);
    _breaks = breaks;
    _zero = BNTimeOfFrame(_breaks, _first) - _delay;
    _frames = _last > _first ? BNTimeOfFrame(_breaks, _last - 1) + 1 - _zero : _delay;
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
/* Samples as they are in the file: packets, which are frames of linear PCM. */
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
                                                             CMTimeMake(BNTimeOfFrame(_breaks, first * _format.mFramesPerPacket) - _zero, (int32_t)_format.mSampleRate), each, &made);
        CFRelease(block);
    }
    free(data);
    free(each);
    return made;
}
@end

@implementation BNSoundReader {
    BNSoundFile *_file;
    NSData *_breaks;
    int64_t _at, _end;       /* decoded frames: the next that is given, and the end */
    int64_t _packet, _skip;  /* of what is stored: the next to read, and frames from there to leave out */
    int64_t _decoded;        /* the next frame that the decoder has */
    ExtAudioFileRef _decoder;
    CMFormatDescriptionRef _plain;
}
- (instancetype)initWithFile:(BNSoundFile *)file stored:(BOOL)stored from:(int64_t)first to:(int64_t)end {
    if (!(self = [super init])) return nil;
    const AudioStreamBasicDescription plain = file.plainFormat;
    const UInt32 each = file.format.mFramesPerPacket, channels = plain.mChannelsPerFrame;
    _file = file;
    _breaks = stored ? file->_breaks : smooth(file->_breaks, plain.mSampleRate, file->_first);
    _at = MAX(BNFrameAtTime(_breaks, first + file->_zero), file->_first);
    _end = end < file.frames ? MIN(BNFrameAtTime(_breaks, end + file->_zero), file->_last) : file->_last;
    _at = BNFrameAtTime(_breaks, BNTimeOfFrame(_breaks, _at));
    _packet = _at / each;
    AudioPacketRollDistanceTranslation roll = {_packet, 0}; /* a packet may need others before it to come out right */
    if (each > 1) property(file->_file, kAudioFilePropertyPacketToRollDistance, sizeof roll, &roll);
    _packet -= roll.mRollDistance;
    _skip = _at - _packet * each;
    if (stored || each == 1) return self;
    static const UInt32 leftFirst[9] = {0, 100, 101, 113, 115, 117, 121, 0, 126}; /* kAudioChannelLayoutTag_MPEG_5_1_A, and so on */
    const UInt32 layout[8] = {leftFirst[channels] << 16 | channels};
    if (ExtAudioFileWrapAudioFileID(file->_file, false, &_decoder) ||
        ExtAudioFileSetProperty(_decoder, kExtAudioFileProperty_ClientDataFormat, sizeof plain, &plain) ||
        ExtAudioFileSetProperty(_decoder, kExtAudioFileProperty_ClientChannelLayout, sizeof layout, layout) ||
        CMAudioFormatDescriptionCreate(NULL, &plain, sizeof layout, layout, 0, NULL, NULL, &_plain)) return nil;
    if (_at < _end) ExtAudioFileSeek(_decoder, _at - file->_first);
    _decoded = _at;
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
/* Decodes up to a frame, whose sound the packets before it are too long for. */
- (BOOL)_bn_passOver:(int64_t)frame {
    const UInt32 each = _file.plainFormat.mBytesPerFrame;
    while (_decoded < frame) {
        UInt32 frames = (UInt32)MIN(frame - _decoded, BNPacketFrames);
        AudioBufferList list = {1, {{_file.plainFormat.mChannelsPerFrame, frames * each, malloc((size_t)frames * each)}}};
        const OSStatus status = ExtAudioFileRead(_decoder, &frames, &list);
        free(list.mBuffers[0].mData);
        if (status || !frames) return NO;
        _decoded += frames;
    }
    return YES;
}
- (CMSampleBufferRef)newSamples:(int64_t)count {
    if (_failed || _at >= _end || count < 1) return NULL;
    CMSampleBufferRef made = NULL;
    /* Samples have one time, so there are none beyond the next break. */
    const BNBreak *is = (const BNBreak *)_breaks.bytes + break_before(_breaks, NO, (_decoder ? _at : _packet * BNPacketFrames) / BNPacketFrames);
    const BNBreak *next = is + 1 < (const BNBreak *)_breaks.bytes + _breaks.length / sizeof *is ? is + 1 : NULL;
    if (!_decoder) {
        const int64_t each = _file.format.mFramesPerPacket;
        int64_t packets = (_skip + MIN(count, _end - _at) + each - 1) / each;
        if (next) packets = MIN(packets, next->packet - _packet);
        if (!(made = [_file newSamplesFrom:_packet count:packets])) {
            _failed = YES;
            return NULL;
        }
        const int64_t skip = MIN(_skip, packets * each);
        _packet += packets;
        _skip -= skip;
        _at += packets * each - skip;
        trim(made, kCMSampleBufferAttachmentKey_TrimDurationAtStart, skip, _file.format.mSampleRate);
        trim(made, kCMSampleBufferAttachmentKey_TrimDurationAtEnd, _at - _end, _file.format.mSampleRate);
        return made;
    }
    if (next) count = MIN(count, MIN(next->packet * BNPacketFrames, is->packet * BNPacketFrames + next->at - is->at) - _at);
    count = MIN(count, _end - _at);
    if (![self _bn_passOver:_at]) {
        _failed = YES;
        return NULL;
    }
    const AudioStreamBasicDescription plain = _file.plainFormat;
    UInt32 frames = (UInt32)count;
    AudioBufferList list = {1, {{plain.mChannelsPerFrame, frames * plain.mBytesPerFrame, malloc((size_t)frames * plain.mBytesPerFrame)}}};
    CMBlockBufferRef block = NULL;
    if (ExtAudioFileRead(_decoder, &frames, &list) || !frames) _failed = YES;
    size_t bytes = (size_t)frames * plain.mBytesPerFrame;
    if (!_failed && !CMBlockBufferCreateWithMemoryBlock(NULL, NULL, bytes, NULL, NULL, 0, bytes, kCMBlockBufferAssureMemoryNowFlag, &block)) {
        CMBlockBufferReplaceDataBytes(list.mBuffers[0].mData, block, 0, bytes);
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, _plain, frames, CMTimeMake(BNTimeOfFrame(_breaks, _at) - _file->_zero, (int32_t)plain.mSampleRate), NULL, &made);
        CFRelease(block);
        _decoded += frames;
        _at = BNFrameAtTime(_breaks, BNTimeOfFrame(_breaks, _decoded)); /* the next packets may have started */
    }
    free(list.mBuffers[0].mData);
    return made;
}
@end
