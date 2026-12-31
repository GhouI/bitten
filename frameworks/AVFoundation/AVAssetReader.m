/* Tracks and AVAssetReader. Only sound can be read (see AVSoundFile.m), as it is
 * in the file or as linear PCM. */
#import "AVHost.h"

@implementation AVAssetTrack
- (instancetype)initWithAsset:(AVAsset *)asset sound:(BNSoundFile *)sound {
    if ((self = [super init])) {
        _asset = asset;
        __bn_sound = sound;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (int32_t)trackID { return 1; }
/* A track is there once its asset has been read, so everything is known. */
- (AVKeyValueStatus)statusOfValueForKey:(NSString *)key error:(NSError **)error {
    if (error) *error = nil;
    return AVKeyValueStatusLoaded;
}
- (void)loadValuesAsynchronouslyForKeys:(NSArray<NSString *> *)keys completionHandler:(void (^)(void))handler {
    if (handler) dispatch_async(dispatch_get_global_queue(0, 0), handler);
}
- (NSString *)mediaType { return AVMediaTypeAudio; }
- (NSArray *)formatDescriptions { return @[ (__bridge id)__bn_sound.formatDescription ]; }
- (BOOL)isPlayable { return YES; }
- (BOOL)isDecodable { return YES; }
- (BOOL)isEnabled { return YES; }
- (BOOL)isSelfContained { return YES; }
- (long long)totalSampleDataLength { return __bn_sound.bytes; }
- (CMTimeRange)timeRange {
    const CMTime start = CMTimeMake(__bn_sound.delay, self.naturalTimeScale); /* of what there is to hear */
    return (CMTimeRange){start, CMTimeSubtract(__bn_sound.duration, start)};
}
- (int32_t)naturalTimeScale { return (int32_t)__bn_sound.format.mSampleRate; }
- (float)estimatedDataRate { return __bn_sound.frames ? (float)((double)__bn_sound.bytes * 8 / CMTimeGetSeconds(self.timeRange.duration)) : 0; }
- (float)preferredVolume { return 1; }
- (float)nominalFrameRate { return 0; }
- (CGSize)naturalSize { return CGSizeMake(0, 0); }
- (CGAffineTransform)preferredTransform { return CGAffineTransformMake(1, 0, 0, 1, 0, 0); }
- (NSString *)languageCode { return nil; }
- (NSString *)extendedLanguageTag { return nil; }
- (NSArray *)commonMetadata { return @[]; }
- (NSArray *)metadata { return @[]; }
- (BOOL)hasMediaCharacteristic:(NSString *)characteristic { return [characteristic isEqualToString:AVMediaCharacteristicAudible]; }
@end

@interface AVAssetReaderOutput ()
@property (weak) AVAssetReader *_bn_reader;
@property BOOL _bn_added, _bn_done;
- (NSError *)_bn_startFrom:(CMTime)start to:(CMTime)end;
@end
@interface AVAssetReader ()
- (void)_bn_outputEnded;
- (void)_bn_outputFailed;
@end

@implementation AVAssetReaderOutput
@synthesize _bn_reader = _reader, _bn_added = _added, _bn_done = _done;
- (instancetype)init {
    if ((self = [super init])) _alwaysCopiesSampleData = YES;
    return self;
}
- (NSString *)mediaType { return AVMediaTypeAudio; }
- (NSError *)_bn_startFrom:(CMTime)start to:(CMTime)end { return nil; }
- (CMSampleBufferRef)copyNextSampleBuffer { return NULL; }
@end

@implementation AVAssetReaderTrackOutput {
    AudioStreamBasicDescription _format;
    AudioConverterRef _converter;
    BNSoundReader *_reading;
}
+ (instancetype)assetReaderTrackOutputWithTrack:(AVAssetTrack *)track outputSettings:(NSDictionary *)settings {
    return [[self alloc] initWithTrack:track outputSettings:settings];
}
- (instancetype)initWithTrack:(AVAssetTrack *)track outputSettings:(NSDictionary *)settings {
    if (!track) [NSException raise:NSInvalidArgumentException format:@"*** -[AVAssetReaderTrackOutput initWithTrack:outputSettings:]: invalid parameter not satisfying: track != nil"];
    if (!(self = [super init])) return nil;
    _track = track;
    _outputSettings = [settings copy];
    AudioStreamBasicDescription source = track._bn_sound.format;
    if (settings && !BNFormatFromSettings(settings, &source, &_format))
        [NSException raise:NSInvalidArgumentException format:@"*** -[AVAssetReaderTrackOutput initWithTrack:outputSettings:]: output settings must be for linear PCM"];
    return self;
}
- (void)dealloc {
    if (_converter) AudioConverterDispose(_converter);
}
- (NSString *)mediaType { return _track.mediaType; }
- (NSError *)_bn_startFrom:(CMTime)start to:(CMTime)end {
    BNSoundFile *sound = _track._bn_sound;
    AudioStreamBasicDescription source = sound.plainFormat;
    if (_outputSettings && AudioConverterNew(&source, &_format, &_converter)) return BNNoDecoder();
    int64_t from = CMTIME_IS_NUMERIC(start) ? (int64_t)(CMTimeGetSeconds(start) * source.mSampleRate + 0.5) : 0;
    int64_t to = CMTIME_IS_NUMERIC(end) ? (int64_t)(CMTimeGetSeconds(end) * source.mSampleRate + 0.5) : sound.frames;
    _reading = [[BNSoundReader alloc] initWithFile:sound stored:!_outputSettings from:from to:to];
    return _reading ? nil : BNNoDecoder();
}
- (CMSampleBufferRef)copyNextSampleBuffer {
    enum { FRAMES = 8192 };
    AVAssetReader *reader = self._bn_reader;
    if (!self._bn_added) [NSException raise:NSInternalInconsistencyException format:@"*** -[AVAssetReaderTrackOutput copyNextSampleBuffer] cannot copy next sample buffer before adding this output to an instance of AVAssetReader (using -addOutput:) and calling -startReading on that asset reader"];
    @synchronized(self) {
        if (reader.status != AVAssetReaderStatusReading || self._bn_done) return NULL;
        CMSampleBufferRef samples = [_reading newSamples:FRAMES];
        if (!samples) {
            self._bn_done = YES;
            if (_reading.failed) [reader _bn_outputFailed];
            else [reader _bn_outputEnded];
            return NULL;
        }
        if (!_converter) return samples;
        CMSampleBufferRef converted = BNConvertSamples(_converter, samples, &_format);
        CFRelease(samples);
        return converted;
    }
}
@end

@implementation AVAssetReader {
    NSMutableArray<AVAssetReaderOutput *> *_outputs;
}
+ (instancetype)assetReaderWithAsset:(AVAsset *)asset error:(NSError **)error { return [[self alloc] initWithAsset:asset error:error]; }
- (instancetype)initWithAsset:(AVAsset *)asset error:(NSError **)error {
    if (!asset) [NSException raise:NSInvalidArgumentException format:@"*** -[AVAssetReader initWithAsset:error:]: invalid parameter not satisfying: asset != nil"];
    if (!(self = [super init])) return nil;
    if (!asset._bn_sound) {
        if (error) *error = asset._bn_failure;
        return nil;
    }
    _asset = asset;
    _outputs = [NSMutableArray array];
    _timeRange = (CMTimeRange){kCMTimeZero, kCMTimePositiveInfinity};
    return self;
}
- (NSArray *)outputs {
    @synchronized(self) { return [_outputs copy]; }
}
- (BOOL)canAddOutput:(AVAssetReaderOutput *)output {
    if (![output isKindOfClass:AVAssetReaderTrackOutput.class] || output._bn_added || _status != AVAssetReaderStatusUnknown) return NO;
    return ((AVAssetReaderTrackOutput *)output).track.asset == _asset;
}
- (void)addOutput:(AVAssetReaderOutput *)output {
    if (![self canAddOutput:output]) [NSException raise:NSInvalidArgumentException format:@"*** -[AVAssetReader addOutput:] cannot add this output"];
    @synchronized(self) { [_outputs addObject:output]; }
    output._bn_reader = self;
    output._bn_added = YES;
}
- (BOOL)startReading {
    if (_status != AVAssetReaderStatusUnknown)
        [NSException raise:NSInternalInconsistencyException format:@"*** -[AVAssetReader startReading] cannot call -startReading more than once"];
    CMTime end = CMTIME_IS_NUMERIC(_timeRange.duration) ? CMTimeAdd(_timeRange.start, _timeRange.duration) : kCMTimePositiveInfinity;
    for (AVAssetReaderOutput *output in _outputs)
        if ((_error = [output _bn_startFrom:_timeRange.start to:end])) {
            _status = AVAssetReaderStatusFailed;
            return NO;
        }
    _status = AVAssetReaderStatusReading;
    return YES;
}
- (void)_bn_outputEnded {
    @synchronized(self) {
        for (AVAssetReaderOutput *output in _outputs) if (!output._bn_done) return;
        if (_status == AVAssetReaderStatusReading) _status = AVAssetReaderStatusCompleted;
    }
}
- (void)_bn_outputFailed {
    @synchronized(self) {
        if (_status != AVAssetReaderStatusReading) return;
        _error = BNDamaged();
        _status = AVAssetReaderStatusFailed;
    }
}
- (void)cancelReading {
    @synchronized(self) {
        if (_status == AVAssetReaderStatusReading) _status = AVAssetReaderStatusCancelled;
    }
}
@end
