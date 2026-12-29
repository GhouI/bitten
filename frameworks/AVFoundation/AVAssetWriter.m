/* AVAssetWriter: linear PCM into WAVE files, and AAC-LC into .m4a files through
 * ExtAudioFile. Everything else that macOS writes needs an encoder that is not
 * here, and fails to start as it does on a Mac without one. */
#import "AVHost.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define NAME(name, value) NSString *const name = value;
NAME(AVFileTypeQuickTimeMovie, @"com.apple.quicktime-movie") NAME(AVFileTypeMPEG4, @"public.mpeg-4")
NAME(AVFileTypeAppleM4V, @"com.apple.m4v-video") NAME(AVFileTypeAppleM4A, @"com.apple.m4a-audio") NAME(AVFileType3GPP, @"public.3gpp")
NAME(AVFileTypeCoreAudioFormat, @"com.apple.coreaudio-format") NAME(AVFileTypeWAVE, @"com.microsoft.waveform-audio")
NAME(AVFileTypeAIFF, @"public.aiff-audio") NAME(AVFileTypeAIFC, @"public.aifc-audio") NAME(AVFileTypeMPEGLayer3, @"public.mp3")
NAME(AVMediaCharacteristicVisual, @"AVMediaCharacteristicVisual") NAME(AVMediaCharacteristicAudible, @"AVMediaCharacteristicAudible")
NAME(AVMediaCharacteristicLegible, @"AVMediaCharacteristicLegible")
/* The compression properties are VideoToolbox's. */
NAME(AVVideoCompressionPropertiesKey, @"AVVideoCompressionPropertiesKey") NAME(AVVideoAverageBitRateKey, @"AverageBitRate")
NAME(AVVideoQualityKey, @"Quality") NAME(AVVideoMaxKeyFrameIntervalKey, @"MaxKeyFrameInterval") NAME(AVVideoProfileLevelKey, @"ProfileLevel")

@interface AVAssetWriterInput ()
@property (weak) AVAssetWriter *_bn_writer;
@property BOOL _bn_finished;
@end
@interface AVAssetWriter ()
- (BOOL)_bn_append:(CMSampleBufferRef)buffer input:(AVAssetWriterInput *)input;
@end

@implementation AVAssetWriterInput
@synthesize _bn_writer = _writer, _bn_finished = _finished;
+ (instancetype)assetWriterInputWithMediaType:(NSString *)type outputSettings:(NSDictionary *)settings {
    return [[self alloc] initWithMediaType:type outputSettings:settings];
}
- (instancetype)initWithMediaType:(NSString *)type outputSettings:(NSDictionary *)settings {
    return [self initWithMediaType:type outputSettings:settings sourceFormatHint:NULL];
}
- (instancetype)initWithMediaType:(NSString *)type outputSettings:(NSDictionary *)settings sourceFormatHint:(CMFormatDescriptionRef)hint {
    if (!type) [NSException raise:NSInvalidArgumentException format:@"*** -[AVAssetWriterInput initWithMediaType:outputSettings:sourceFormatHint:]: invalid parameter not satisfying: mediaType != nil"];
    if ((self = [super init])) {
        _mediaType = [type copy];
        _outputSettings = [settings copy];
        _sourceFormatHint = hint ? (CMFormatDescriptionRef)CFRetain(hint) : NULL;
        _metadata = @[];
        _transform = CGAffineTransformMake(1, 0, 0, 1, 0, 0);
    }
    return self;
}
- (void)dealloc {
    if (_sourceFormatHint) CFRelease(_sourceFormatHint);
}
/* What is appended is written at once. */
- (BOOL)isReadyForMoreMediaData { return !_finished && self._bn_writer.status == AVAssetWriterStatusWriting; }
- (void)requestMediaDataWhenReadyOnQueue:(dispatch_queue_t)queue usingBlock:(void (^)(void))block {
    __weak AVAssetWriterInput *input = self;
    dispatch_async(queue, ^{
        while (input.isReadyForMoreMediaData) block();
    });
}
- (BOOL)appendSampleBuffer:(CMSampleBufferRef)buffer {
    AVAssetWriter *writer = self._bn_writer;
    if (!writer || writer.status == AVAssetWriterStatusUnknown)
        [NSException raise:NSInternalInconsistencyException format:@"*** -[AVAssetWriterInput appendSampleBuffer:] Cannot call method when status is %ld", (long)writer.status];
    return !_finished && [writer _bn_append:buffer input:self];
}
- (void)markAsFinished { _finished = YES; }
@end

@implementation AVAssetWriter {
    NSMutableArray<AVAssetWriterInput *> *_inputs;
    FILE *_file;
    uint64_t _bytes;
    BOOL _session, _failedWrite;
    CMTime _start, _end;
    AudioStreamBasicDescription _source, _format;
    AudioConverterRef _converter;
    /* of an .m4a file: */
    AudioFileID _sound;
    ExtAudioFileRef _encoder;
    int64_t _given; /* frames that the encoder got, in the source's rate */
}
+ (instancetype)assetWriterWithURL:(NSURL *)URL fileType:(NSString *)type error:(NSError **)error {
    return [[self alloc] initWithURL:URL fileType:type error:error];
}
- (instancetype)initWithURL:(NSURL *)URL fileType:(NSString *)type error:(NSError **)error {
    if (!URL.isFileURL) [NSException raise:NSInvalidArgumentException format:@"*** -[AVAssetWriter initWithURL:fileType:error:]: a file URL is needed"];
    if ((self = [super init])) {
        _outputURL = [URL copy];
        _outputFileType = [type copy];
        _inputs = [NSMutableArray array];
        _metadata = @[];
        _movieFragmentInterval = kCMTimeInvalid;
        _start = _end = kCMTimeInvalid;
    }
    return self;
}
- (void)dealloc {
    if (_converter) AudioConverterDispose(_converter);
    if (_file) fclose(_file);
    if (_encoder) ExtAudioFileDispose(_encoder);
    if (_sound) AudioFileClose(_sound);
}
- (NSArray *)inputs {
    @synchronized(self) { return [_inputs copy]; }
}
/* The AAC that settings ask for, if it can be encoded. */
static AVAudioFormat *encoded(NSDictionary *settings) {
    const AudioStreamBasicDescription any = {44100, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 4, 1, 4, 1, 32, 0};
    AVAudioFormat *asked = [[AVAudioFormat alloc] initWithSettings:settings];
    AudioConverterRef converter = NULL;
    if (!asked || asked.streamDescription->mFormatID != kAudioFormatMPEG4AAC || AudioConverterNew(&any, asked.streamDescription, &converter)) return nil;
    AudioConverterDispose(converter);
    return asked;
}
- (BOOL)canApplyOutputSettings:(NSDictionary *)settings forMediaType:(NSString *)type {
    AudioStreamBasicDescription format, any = {44100, kAudioFormatLinearPCM, 0, 4, 1, 4, 2, 16, 0};
    if ([_outputFileType isEqualToString:AVFileTypeWAVE])
        return [type isEqualToString:AVMediaTypeAudio] && (!settings || BNFormatFromSettings(settings, &any, &format));
    if ([_outputFileType isEqualToString:AVFileTypeAppleM4A]) {
        const UInt32 kind = [settings[AVFormatIDKey] unsignedIntValue];
        if (![type isEqualToString:AVMediaTypeAudio]) return NO;
        if (kind == kAudioFormatLinearPCM || kind == kAudioFormatMPEG4AAC) return encoded(settings) != nil;
    }
    return [type isEqualToString:AVMediaTypeAudio] || [type isEqualToString:AVMediaTypeVideo]; /* whether there is an encoder shows later */
}
- (BOOL)canAddInput:(AVAssetWriterInput *)input {
    if (_status != AVAssetWriterStatusUnknown || !input || input._bn_writer) return NO;
    if (_inputs.count && ([_outputFileType isEqualToString:AVFileTypeWAVE] || [_outputFileType isEqualToString:AVFileTypeAppleM4A])) return NO; /* it holds one sound */
    return [self canApplyOutputSettings:input.outputSettings forMediaType:input.mediaType];
}
- (void)addInput:(AVAssetWriterInput *)input {
    if (![self canAddInput:input]) [NSException raise:NSInvalidArgumentException format:@"*** -[AVAssetWriter addInput:] cannot add this input"];
    @synchronized(self) { [_inputs addObject:input]; }
    input._bn_writer = self;
}
- (BOOL)_bn_fail:(NSError *)error {
    _error = error;
    _status = AVAssetWriterStatusFailed;
    return NO;
}
- (BOOL)_bn_failWith:(OSStatus)status {
    enum { DiskFull = -34 };
    return [self _bn_fail:[NSError errorWithDomain:AVFoundationErrorDomain code:status == DiskFull ? AVErrorDiskFull : AVErrorUnknown userInfo:@{
        NSLocalizedDescriptionKey : @"The operation could not be completed",
        NSUnderlyingErrorKey : [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil],
    }]];
}
static void put(uint8_t **p, uint32_t value, int bytes) {
    for (; bytes; bytes--, value >>= 8) *(*p)++ = (uint8_t)value;
}
- (BOOL)_bn_header {
    enum { INTEGER = 1, FLOAT = 3 };
    uint8_t head[44], *p = head;
    uint32_t bytes = _bytes > UINT32_MAX - 36 ? UINT32_MAX - 36 : (uint32_t)_bytes;
    memcpy(p, "RIFF", 4); p += 4;
    put(&p, bytes + 36 + (bytes & 1), 4);
    memcpy(p, "WAVEfmt ", 8); p += 8;
    put(&p, 16, 4);
    put(&p, _format.mFormatFlags & kAudioFormatFlagIsFloat ? FLOAT : INTEGER, 2);
    put(&p, _format.mChannelsPerFrame, 2);
    put(&p, (uint32_t)_format.mSampleRate, 4);
    put(&p, (uint32_t)_format.mSampleRate * _format.mBytesPerFrame, 4);
    put(&p, _format.mBytesPerFrame, 2);
    put(&p, _format.mBitsPerChannel, 2);
    memcpy(p, "data", 4); p += 4;
    put(&p, bytes, 4);
    return !fseek(_file, 0, SEEK_SET) && fwrite(head, sizeof head, 1, _file) == 1;
}
- (BOOL)startWriting {
    if (_status != AVAssetWriterStatusUnknown) [NSException raise:NSInternalInconsistencyException format:@"*** -[AVAssetWriter startWriting] cannot call method when status is %ld", (long)_status];
    if ([NSFileManager.defaultManager fileExistsAtPath:_outputURL.path]) return [self _bn_fail:BNError(AVErrorFileAlreadyExists, @"Cannot Save")];
    if ([_outputFileType isEqualToString:AVFileTypeAppleM4A]) return [self _bn_startSound];
    if (![_outputFileType isEqualToString:AVFileTypeWAVE]) return [self _bn_fail:BNError(AVErrorEncoderNotFound, @"Cannot Encode")];
    if (!(_file = fopen(_outputURL.fileSystemRepresentation, "wb"))) return [self _bn_fail:BNError(AVErrorUnknown, @"The operation could not be completed")];
    _status = AVAssetWriterStatusWriting;
    return YES;
}

/* ---- .m4a files ---- */

- (BOOL)_bn_startSound {
    NSDictionary *settings = _inputs.firstObject.outputSettings;
    AVAudioFormat *format = encoded(settings);
    if (!format) return [self _bn_fail:BNError(AVErrorEncoderNotFound, @"Cannot Encode")];
    OSStatus status = AudioFileCreateWithURL((__bridge CFURLRef)_outputURL, 'm4af', format.streamDescription, 0, &_sound);
    if (status) return [self _bn_failWith:status];
    if (format.channelLayout) {
        NSData *layout = settings[AVChannelLayoutKey];
        status = AudioFileSetProperty(_sound, kAudioFilePropertyChannelLayout, (UInt32)layout.length, layout.bytes);
    }
    if (!status) status = ExtAudioFileWrapAudioFileID(_sound, true, &_encoder);
    if (status) {
        [self _bn_closeSound];
        return [self _bn_failWith:status];
    }
    _status = AVAssetWriterStatusWriting;
    return YES;
}
/* The last packets and the tables, which make a file of what was encoded, also
 * when that is not all. Without any sound there is none. */
- (OSStatus)_bn_closeSound {
    OSStatus status = _encoder ? ExtAudioFileDispose(_encoder) : 0;
    AudioStreamBasicDescription format;
    AudioFilePacketTableInfo table;
    if (_given && CMTIME_IS_NUMERIC(_start) && CMTIME_IS_NUMERIC(_end) &&
        !AudioFileGetProperty(_sound, kAudioFilePropertyDataFormat, &(UInt32){sizeof format}, &format) &&
        !AudioFileGetProperty(_sound, kAudioFilePropertyPacketTableInfo, &(UInt32){sizeof table}, &table)) {
        const int64_t over = table.mNumberValidFrames - llround(CMTimeGetSeconds(CMTimeSubtract(_end, _start)) * format.mSampleRate);
        if (over >= table.mNumberValidFrames) _given = 0;
        else if (over > 0) { /* it was encoded before the session's end was known */
            table.mNumberValidFrames -= over;
            table.mRemainderFrames += over;
            const OSStatus cut = AudioFileSetProperty(_sound, kAudioFilePropertyPacketTableInfo, sizeof table, &table);
            if (!status) status = cut;
        }
    }
    const OSStatus closed = AudioFileClose(_sound);
    _encoder = NULL;
    _sound = NULL;
    if (!_given) {
        [NSFileManager.defaultManager removeItemAtURL:_outputURL error:NULL];
        if (!status) status = kAudioFileUnspecifiedError;
    }
    return status ? status : closed;
}
/* The first samples say what to encode from. */
- (OSStatus)_bn_encodeFrom:(CMFormatDescriptionRef)description settings:(NSDictionary *)settings {
    const AudioStreamBasicDescription *source = CMAudioFormatDescriptionGetStreamBasicDescription(description);
    if (!source || source->mFormatID != kAudioFormatLinearPCM) return kExtAudioFileError_NonPCMClientFormat;
    if (_source.mFormatID) return memcmp(source, &_source, sizeof _source) ? kExtAudioFileError_InvalidOperationOrder : 0;
    const UInt32 channels = [settings[AVNumberOfChannelsKey] unsignedIntValue];
    OSStatus status = ExtAudioFileSetProperty(_encoder, kExtAudioFileProperty_ClientDataFormat, sizeof *source, source);
    if (status) return status;
    if (channels > 2 && channels == source->mChannelsPerFrame) { /* fewer have one order */
        size_t size = 0;
        const void *layout = CMAudioFormatDescriptionGetChannelLayout(description, &size);
        NSData *said = settings[AVChannelLayoutKey];
        if (!layout) {
            layout = said.bytes;
            size = said.length;
        }
        if (layout) ExtAudioFileSetProperty(_encoder, kExtAudioFileProperty_ClientChannelLayout, (UInt32)size, layout);
    }
    _source = *source;
    return BNSetEncoding(_encoder, settings, channels);
}
- (OSStatus)_bn_encodeSilence:(int64_t)frames {
    enum { AT_ONCE = 8192 };
    const UInt32 buffers = _source.mFormatFlags & kAudioFormatFlagIsNonInterleaved ? _source.mChannelsPerFrame : 1;
    const UInt32 bytes = AT_ONCE * _source.mBytesPerFrame;
    AudioBufferList *list = malloc(sizeof *list + buffers * sizeof *list->mBuffers);
    void *silence = malloc(bytes);
    OSStatus status = 0;
    memset(silence, _source.mFormatFlags & (kAudioFormatFlagIsFloat | kAudioFormatFlagIsSignedInteger) ? 0 : 0x80, bytes);
    list->mNumberBuffers = buffers;
    for (UInt32 i = 0; i < buffers; i++) list->mBuffers[i] = (AudioBuffer){_source.mChannelsPerFrame / buffers, bytes, silence};
    for (UInt32 n; frames > 0 && !status; frames -= n) {
        n = (UInt32)MIN(frames, AT_ONCE);
        status = ExtAudioFileWrite(_encoder, n, list);
        _given += n;
    }
    free(silence);
    free(list);
    return status;
}
/* Samples at their time in the session: what is before it is left out, and
 * where there were none there is silence. Times are rounded to their scale, and
 * those of a recording are when it was heard of, so after the first samples a
 * little is no gap. As it is reckoned from the start, it does not add up. A
 * gap of more than a day is a mistake: silence is encoded too. */
- (OSStatus)_bn_encode:(CMSampleBufferRef)buffer input:(AVAssetWriterInput *)input {
    OSStatus status = [self _bn_encodeFrom:CMSampleBufferGetFormatDescription(buffer) settings:input.outputSettings];
    if (status) return status;
    const double rate = _source.mSampleRate;
    const CMTime when = CMSampleBufferGetPresentationTimeStamp(buffer);
    int64_t skip = BNTrimmedFrames(buffer, kCMSampleBufferAttachmentKey_TrimDurationAtStart, rate);
    int64_t frames = CMSampleBufferGetNumSamples(buffer) - skip - BNTrimmedFrames(buffer, kCMSampleBufferAttachmentKey_TrimDurationAtEnd, rate);
    int64_t gap = 0;
    enum { DAY = 24 * 60 * 60 };
    if (CMTIME_IS_NUMERIC(when) && CMTIME_IS_NUMERIC(_start)) {
        const double little = input.expectsMediaDataInRealTime ? 0.1 : MIN(1.0 / when.timescale, 0.01);
        gap = llround(CMTimeGetSeconds(CMTimeSubtract(when, _start)) * rate) + skip - _given;
        if (_given && gap <= little * rate + 1) gap = 0;
    }
    if (gap < 0) {
        skip -= gap;
        frames += gap;
    }
    if (frames <= 0) return 0;
    if (gap > DAY * rate) return kAudioFilePositionError;
    if (gap > 0 && (status = [self _bn_encodeSilence:gap])) return status;
    size_t size = 0;
    CMBlockBufferRef block = NULL;
    if ((status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(buffer, &size, NULL, 0, NULL, NULL, 0, NULL))) return status;
    AudioBufferList *list = malloc(size);
    if (!(status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(buffer, NULL, list, size, NULL, NULL, 0, &block))) {
        for (UInt32 i = 0; i < list->mNumberBuffers; i++) {
            list->mBuffers[i].mData = (uint8_t *)list->mBuffers[i].mData + skip * _source.mBytesPerFrame;
            list->mBuffers[i].mDataByteSize -= (UInt32)skip * _source.mBytesPerFrame;
        }
        status = ExtAudioFileWrite(_encoder, (UInt32)frames, list);
        _given += frames;
        CFRelease(block);
    }
    free(list);
    return status;
}

/* ---- */

- (void)startSessionAtSourceTime:(CMTime)time {
    @synchronized(self) {
        _start = time;
        _session = YES;
    }
}
- (void)endSessionAtSourceTime:(CMTime)time {
    @synchronized(self) { _end = time; }
}
/* The first samples say what to convert from. */
- (BOOL)_bn_prepareFor:(CMSampleBufferRef)buffer input:(AVAssetWriterInput *)input {
    const AudioStreamBasicDescription *source = CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(buffer));
    if (!source || source->mFormatID != kAudioFormatLinearPCM) return NO;
    if (_converter) return !memcmp(source, &_source, sizeof _source);
    NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithDictionary:input.outputSettings ?: @{}];
    settings[AVLinearPCMIsNonInterleaved] = @NO; /* which files have no way to say */
    settings[AVLinearPCMIsBigEndianKey] = @NO;
    if (!BNFormatFromSettings(settings, source, &_format) || AudioConverterNew(source, &_format, &_converter)) return NO;
    _source = *source;
    return [self _bn_header];
}
- (BOOL)_bn_append:(CMSampleBufferRef)buffer input:(AVAssetWriterInput *)input {
    @synchronized(self) {
        if (_status != AVAssetWriterStatusWriting) return NO;
        if (!_session) [NSException raise:NSInternalInconsistencyException format:@"*** -[AVAssetWriterInput appendSampleBuffer:] Cannot append sample buffer: Must start a session (using -[AVAssetWriter startSessionAtSourceTime:) first"];
        CMTime when = CMSampleBufferGetPresentationTimeStamp(buffer);
        if (_sound) {
            const OSStatus status = CMTIME_IS_NUMERIC(_end) && CMTimeCompare(when, _end) >= 0 ? 0 : [self _bn_encode:buffer input:input];
            if (!status) return YES;
            [self _bn_closeSound];
            return [self _bn_failWith:status];
        }
        if ((CMTIME_IS_NUMERIC(when) && CMTIME_IS_NUMERIC(_start) && CMTimeCompare(when, _start) < 0) ||
            (CMTIME_IS_NUMERIC(_end) && CMTimeCompare(when, _end) >= 0)) return YES; /* outside the session */
        if (![self _bn_prepareFor:buffer input:input]) return [self _bn_fail:BNError(AVErrorUnknown, @"Cannot Encode Media")];
        CMSampleBufferRef converted = BNConvertSamples(_converter, buffer, &_format);
        if (!converted) return YES; /* nothing in it */
        CMBlockBufferRef data = CMSampleBufferGetDataBuffer(converted);
        size_t bytes = CMBlockBufferGetDataLength(data);
        void *copy = malloc(bytes);
        BOOL written = copy && !CMBlockBufferCopyDataBytes(data, 0, bytes, copy) && fwrite(copy, 1, bytes, _file) == bytes;
        free(copy);
        CFRelease(converted);
        _bytes += bytes;
        return written || [self _bn_fail:BNError(AVErrorUnknown, @"The operation could not be completed")];
    }
}
- (void)finishWritingWithCompletionHandler:(void (^)(void))handler {
    if (_status == AVAssetWriterStatusUnknown) [NSException raise:NSInternalInconsistencyException format:@"*** -[AVAssetWriter finishWritingWithCompletionHandler:] Cannot call method when status is 0"];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        @synchronized(self) {
            if (self->_sound) {
                const OSStatus status = [self _bn_closeSound];
                if (status) [self _bn_failWith:status];
                else self->_status = AVAssetWriterStatusCompleted;
            } else if (self->_status == AVAssetWriterStatusWriting) {
                BOOL good = self->_converter && (!(self->_bytes & 1) || fputc(0, self->_file) != EOF) && [self _bn_header];
                good = !fclose(self->_file) && good;
                self->_file = NULL;
                if (good) self->_status = AVAssetWriterStatusCompleted;
                else {
                    [NSFileManager.defaultManager removeItemAtURL:self->_outputURL error:NULL];
                    [self _bn_fail:BNError(AVErrorUnknown, @"The operation could not be completed")];
                }
            }
        }
        handler();
    });
}
- (void)cancelWriting {
    @synchronized(self) {
        if (_status != AVAssetWriterStatusWriting) return;
        if (_sound) [self _bn_closeSound];
        else fclose(_file);
        _file = NULL;
        [NSFileManager.defaultManager removeItemAtURL:_outputURL error:NULL];
        _status = AVAssetWriterStatusCancelled;
    }
}
@end
