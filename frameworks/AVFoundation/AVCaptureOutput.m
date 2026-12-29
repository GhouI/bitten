/* Connections, and the outputs of a capture session. Sound comes from the
 * microphone; with no camera there is never a connection for video, which is
 * what an output that takes pictures complains of. */
#import "AVCaptureHost.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>

#define STRING(name) NSString *const name = @#name
STRING(AVVideoCodecKey);
STRING(AVVideoWidthKey);
STRING(AVVideoHeightKey);
STRING(AVVideoScalingModeKey);
STRING(AVVideoScalingModeResizeAspectFill);
NSString *const AVVideoCodecTypeJPEG = @"jpeg";

@interface AVCaptureAudioChannel ()
@property (readwrite) float averagePowerLevel, peakHoldLevel;
@end
@implementation AVCaptureAudioChannel
- (instancetype)init {
    if ((self = [super init])) {
        _averagePowerLevel = _peakHoldLevel = -INFINITY; /* decibels: silence */
        _volume = 1;
        _enabled = YES;
    }
    return self;
}
@end

@implementation AVCaptureConnection
@synthesize _bn_session = _session;
- (instancetype)initWithOutput:(AVCaptureOutput *)output channels:(UInt32)channels {
    if ((self = [super init])) {
        NSMutableArray *list = [NSMutableArray array];
        while (channels--) [list addObject:[AVCaptureAudioChannel new]];
        _output = output;
        _audioChannels = list;
        _enabled = YES;
    }
    return self;
}
- (BOOL)isActive { return _enabled && self._bn_session.isRunning; }
- (BOOL)isVideoMirroringSupported { return NO; }
- (BOOL)isVideoOrientationSupported { return NO; }
/* Applies each channel's volume, and notes how loud it is. */
- (void)_bn_measure:(CMSampleBufferRef)samples {
    float *data;
    size_t bytes, channels = _audioChannels.count;
    if (CMBlockBufferGetDataPointer(CMSampleBufferGetDataBuffer(samples), 0, NULL, &bytes, (char **)&data)) return;
    size_t frames = bytes / sizeof(float) / channels;
    for (size_t c = 0; c < channels && frames; c++) {
        AVCaptureAudioChannel *channel = _audioChannels[c];
        float volume = channel.enabled ? channel.volume : 0, sum = 0, peak = 0;
        for (size_t i = 0; i < frames; i++) {
            float v = data[i * channels + c] *= volume;
            sum += v * v;
            peak = fmaxf(peak, fabsf(v));
        }
        channel.averagePowerLevel = 10 * log10f(sum / frames);
        channel.peakHoldLevel = 20 * log10f(peak);
    }
}
@end

@implementation AVCaptureOutput
@synthesize _bn_session = _session, _bn_connection = _connection;
- (BOOL)_bn_takes:(NSString *)mediaType { return NO; }
- (void)_bn_take:(CMSampleBufferRef)samples {}
- (NSArray *)connections {
    AVCaptureConnection *connection = _connection;
    return connection ? @[ connection ] : @[];
}
- (AVCaptureConnection *)connectionWithMediaType:(NSString *)type { return [self _bn_takes:type] ? _connection : nil; }
@end

@implementation AVCaptureVideoDataOutput {
    __weak id _delegate;
    dispatch_queue_t _queue;
}
- (instancetype)init {
    if ((self = [super init])) {
        _videoSettings = @{};
        _alwaysDiscardsLateVideoFrames = YES;
    }
    return self;
}
- (BOOL)_bn_takes:(NSString *)mediaType { return [mediaType isEqualToString:AVMediaTypeVideo]; }
- (void)setSampleBufferDelegate:(id)delegate queue:(dispatch_queue_t)queue {
    _delegate = delegate;
    BNHoldQueue(&_queue, queue);
}
- (void)dealloc { BNHoldQueue(&_queue, NULL); }
- (id)sampleBufferDelegate { return _delegate; }
- (dispatch_queue_t)sampleBufferCallbackQueue { return _queue; }
- (NSArray<NSNumber *> *)availableVideoCVPixelFormatTypes { return @[ @((UInt32)'420v'), @((UInt32)'420f'), @((UInt32)'BGRA') ]; }
@end

@implementation AVCaptureAudioDataOutput {
    __weak id<AVCaptureAudioDataOutputSampleBufferDelegate> _delegate;
    dispatch_queue_t _queue;
    NSDictionary *_settings;
    AudioStreamBasicDescription _format;
    AudioConverterRef _converter; /* NULL gives the sound as it comes */
    atomic_int _waiting;          /* buffers that the delegate has not taken */
}
- (void)dealloc {
    if (_converter) AudioConverterDispose(_converter);
    BNHoldQueue(&_queue, NULL);
}
- (BOOL)_bn_takes:(NSString *)mediaType { return [mediaType isEqualToString:AVMediaTypeAudio]; }
- (void)setSampleBufferDelegate:(id<AVCaptureAudioDataOutputSampleBufferDelegate>)delegate queue:(dispatch_queue_t)queue {
    if (delegate && !queue) [NSException raise:NSInvalidArgumentException format:@"*** -[AVCaptureAudioDataOutput setSampleBufferDelegate:queue:] NULL queue passed"];
    @synchronized(self) {
        _delegate = delegate;
        BNHoldQueue(&_queue, queue);
    }
}
- (id<AVCaptureAudioDataOutputSampleBufferDelegate>)sampleBufferDelegate { return _delegate; }
- (dispatch_queue_t)sampleBufferCallbackQueue { return _queue; }
- (NSDictionary *)audioSettings { return _settings ?: @{}; }
- (void)setAudioSettings:(NSDictionary *)settings {
    @synchronized(self) {
        AudioConverterRef converter = NULL;
        AudioStreamBasicDescription format = BNMicrophoneFormat;
        if (settings.count && (!BNFormatFromSettings(settings, &BNMicrophoneFormat, &format) || AudioConverterNew(&BNMicrophoneFormat, &format, &converter)))
            [NSException raise:NSInvalidArgumentException format:@"*** -[AVCaptureAudioDataOutput setAudioSettings:] the settings must be for linear PCM"];
        if (_converter) AudioConverterDispose(_converter);
        _converter = converter;
        _format = format;
        _settings = [settings copy];
    }
}
- (void)_bn_take:(CMSampleBufferRef)samples {
    enum { MOST = 100 }; /* about a second */
    AVCaptureConnection *connection = self._bn_connection;
    @synchronized(self) {
        if (!_queue || !connection || atomic_load(&_waiting) >= MOST) return;
        CMSampleBufferRef given = _converter ? BNConvertSamples(_converter, samples, &_format) : (CMSampleBufferRef)CFRetain(samples);
        if (!given) return;
        atomic_fetch_add(&_waiting, 1);
        dispatch_async(_queue, ^{
            id<AVCaptureAudioDataOutputSampleBufferDelegate> delegate = self->_delegate;
            if (connection.isActive && [delegate respondsToSelector:@selector(captureOutput:didOutputSampleBuffer:fromConnection:)])
                [delegate captureOutput:self didOutputSampleBuffer:given fromConnection:connection];
            CFRelease(given);
            atomic_fetch_sub(&self->_waiting, 1);
        });
    }
}
@end

/* ---- still pictures ------------------------------------------------------------------ */

@implementation AVCaptureStillImageOutput
- (instancetype)init {
    if ((self = [super init])) _outputSettings = @{AVVideoCodecKey : AVVideoCodecTypeJPEG};
    return self;
}
- (BOOL)_bn_takes:(NSString *)mediaType { return [mediaType isEqualToString:AVMediaTypeVideo]; }
- (NSArray *)availableImageDataCVPixelFormatTypes { return @[ @((UInt32)'420v'), @((UInt32)'420f'), @((UInt32)'BGRA') ]; }
- (NSArray *)availableImageDataCodecTypes { return @[ AVVideoCodecTypeJPEG ]; }
- (BOOL)isCapturingStillImage { return NO; }
- (void)captureStillImageAsynchronouslyFromConnection:(AVCaptureConnection *)connection
                                    completionHandler:(void (^)(CMSampleBufferRef, NSError *))handler {
    [NSException raise:NSInvalidArgumentException format:@"*** -[AVCaptureStillImageOutput captureStillImageAsynchronouslyFromConnection:completionHandler:] - inactive/invalid connection passed."];
}
+ (NSData *)jpegStillImageNSDataRepresentation:(CMSampleBufferRef)buffer {
    CMFormatDescriptionRef format = buffer ? CMSampleBufferGetFormatDescription(buffer) : NULL;
    CMBlockBufferRef block = buffer ? CMSampleBufferGetDataBuffer(buffer) : NULL;
    if (!format || !block || CMFormatDescriptionGetMediaSubType(format) != 'jpeg')
        [NSException raise:NSInvalidArgumentException format:@"*** +[AVCaptureStillImageOutput jpegStillImageNSDataRepresentation:] - Not a jpeg sample buffer."];
    NSMutableData *data = [NSMutableData dataWithLength:CMBlockBufferGetDataLength(block)];
    return CMBlockBufferCopyDataBytes(block, 0, data.length, data.mutableBytes) ? nil : data;
}
@end

@implementation AVCapturePhotoSettings
- (instancetype)initWithFormat:(NSDictionary *)format {
    static atomic_llong last;
    if ((self = [super init])) {
        _uniqueID = atomic_fetch_add(&last, 1) + 1;
        _format = [format copy];
    }
    return self;
}
+ (instancetype)photoSettings { return [[self alloc] initWithFormat:@{AVVideoCodecKey : AVVideoCodecTypeJPEG}]; }
+ (instancetype)photoSettingsWithFormat:(NSDictionary *)format { return format ? [[self alloc] initWithFormat:format] : [self photoSettings]; }
+ (instancetype)photoSettingsFromPhotoSettings:(AVCapturePhotoSettings *)settings { return [[self alloc] initWithFormat:settings.format]; }
- (id)copyWithZone:(NSZone *)zone {
    AVCapturePhotoSettings *copy = [[self.class alloc] initWithFormat:_format];
    copy->_uniqueID = _uniqueID;
    return copy;
}
@end
@implementation AVCapturePhotoOutput
- (BOOL)_bn_takes:(NSString *)mediaType { return [mediaType isEqualToString:AVMediaTypeVideo]; }
/* What there is depends on the camera. */
- (NSArray *)availablePhotoPixelFormatTypes { return @[]; }
- (NSArray *)availablePhotoCodecTypes { return @[]; }
- (void)capturePhotoWithSettings:(AVCapturePhotoSettings *)settings delegate:(id<AVCapturePhotoCaptureDelegate>)delegate {
    [NSException raise:NSInvalidArgumentException format:@"*** -[AVCapturePhotoOutput capturePhotoWithSettings:delegate:] No active and enabled video connection"];
}
@end
