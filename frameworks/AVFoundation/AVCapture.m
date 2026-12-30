/* Capture sessions and their inputs. A session with the microphone records
 * through an audio unit while it runs. One with a screen runs into an error,
 * because the host does not show its screen to programs. */
#import "AVCaptureHost.h"

#define STRING(name) NSString *const name = @#name
STRING(AVCaptureSessionRuntimeErrorNotification);
STRING(AVCaptureSessionDidStartRunningNotification);
STRING(AVCaptureSessionDidStopRunningNotification);
STRING(AVCaptureSessionErrorKey);
STRING(AVCaptureSessionPresetPhoto);
STRING(AVCaptureSessionPresetHigh);
STRING(AVCaptureSessionPresetMedium);
STRING(AVCaptureSessionPresetLow);
STRING(AVCaptureSessionPreset320x240);
STRING(AVCaptureSessionPreset352x288);
STRING(AVCaptureSessionPreset640x480);
STRING(AVCaptureSessionPreset960x540);
STRING(AVCaptureSessionPreset1280x720);
STRING(AVCaptureSessionPreset1920x1080);
STRING(AVCaptureSessionPreset3840x2160);
STRING(AVCaptureSessionPresetiFrame960x540);
STRING(AVCaptureSessionPresetiFrame1280x720);

@implementation AVCaptureInput
@synthesize _bn_session = _session;
- (NSString *)_bn_mediaType { return AVMediaTypeVideo; }
@end
@implementation AVCaptureDeviceInput
+ (instancetype)deviceInputWithDevice:(AVCaptureDevice *)device error:(NSError **)error {
    return [[self alloc] initWithDevice:device error:error];
}
- (instancetype)initWithDevice:(AVCaptureDevice *)device error:(NSError **)error {
    if (!device) {
        if (error) *error = BNError(AVErrorDeviceNotConnected, nil);
        return nil;
    }
    if ((self = [super init])) _device = device;
    return self;
}
- (NSString *)_bn_mediaType { return AVMediaTypeAudio; }
@end
extern CGRect CGDisplayBounds(uint32_t display);
@implementation AVCaptureScreenInput
- (instancetype)initWithDisplayID:(uint32_t)display {
    CGRect bounds = CGDisplayBounds(display);
    if (bounds.size.width <= 0) return nil;
    if ((self = [super init])) {
        _minFrameDuration = kCMTimeInvalid;
        _scaleFactor = 1;
        _capturesCursor = _removesDuplicateFrames = YES;
    }
    return self;
}
@end

@implementation AVCaptureSession {
    NSMutableArray<AVCaptureInput *> *_inputs;
    NSMutableArray<AVCaptureOutput *> *_outputs;
    AudioUnit _unit;
}
- (instancetype)init {
    if ((self = [super init])) {
        _inputs = [NSMutableArray array];
        _outputs = [NSMutableArray array];
        _sessionPreset = AVCaptureSessionPresetHigh;
    }
    return self;
}
- (void)dealloc { [self _bn_silence]; }
- (NSArray *)inputs {
    @synchronized(self) { return [_inputs copy]; }
}
- (NSArray<AVCaptureOutput *> *)outputs {
    @synchronized(self) { return [_outputs copy]; }
}
- (NSArray *)connections {
    NSMutableArray *all = [NSMutableArray array];
    for (AVCaptureOutput *output in self.outputs) [all addObjectsFromArray:output.connections];
    return all;
}
- (BOOL)canSetSessionPreset:(NSString *)preset { return YES; }

/* ---- the microphone ---- */

static OSStatus record(void *context, UInt32 *flags, const AudioTimeStamp *when, UInt32 bus, UInt32 frames, AudioBufferList *none) {
    @autoreleasepool {
        AVCaptureSession *session = (__bridge AVCaptureSession *)context;
        [session _bn_record:frames at:when bus:bus];
    }
    return 0;
}
- (void)_bn_record:(UInt32)frames at:(const AudioTimeStamp *)when bus:(UInt32)bus {
    size_t bytes = (size_t)frames * BNMicrophoneFormat.mBytesPerFrame;
    CMBlockBufferRef block = NULL;
    CMSampleBufferRef samples = NULL;
    CMFormatDescriptionRef format = NULL;
    char *data;
    UInt32 flags = 0;
    if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, bytes, NULL, NULL, 0, bytes, kCMBlockBufferAssureMemoryNowFlag, &block)) return;
    CMBlockBufferGetDataPointer(block, 0, NULL, NULL, &data);
    AudioBufferList list = {1, {{BNMicrophoneFormat.mChannelsPerFrame, (UInt32)bytes, data}}};
    if (!AudioUnitRender(_unit, &flags, when, bus, frames, &list) &&
        !CMAudioFormatDescriptionCreate(NULL, &BNMicrophoneFormat, 0, NULL, 0, NULL, NULL, &format) &&
        !CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, format, frames, CMClockGetTime(CMClockGetHostTimeClock()), NULL, &samples)) {
        for (AVCaptureOutput *output in self.outputs) {
            AVCaptureConnection *connection = output._bn_connection;
            if (!connection.isActive) continue;
            [connection _bn_measure:samples];
            [output _bn_take:samples];
        }
        CFRelease(samples);
    }
    if (format) CFRelease(format);
    CFRelease(block);
}
- (void)_bn_silence {
    if (_unit) AudioComponentInstanceDispose(_unit); /* waits for the callback */
    _unit = NULL;
}
- (void)_bn_listen {
    const UInt32 on = 1, off = 0;
    const BNRender input = {record, (__bridge void *)self};
    AudioUnit unit = BNNewUnit();
    if (!unit) return;
    AudioUnitSetProperty(unit, BNEnableIO, BNOutputScope, 0, &off, sizeof off);
    AudioUnitSetProperty(unit, BNEnableIO, BNInputScope, 1, &on, sizeof on);
    AudioUnitSetProperty(unit, BNStreamFormat, BNOutputScope, 1, &BNMicrophoneFormat, sizeof BNMicrophoneFormat);
    AudioUnitSetProperty(unit, BNInputCallback, 0, 0, &input, sizeof input);
    _unit = unit;
    AudioUnitInitialize(unit);
    AudioOutputUnitStart(unit);
}

/* ---- what is connected ---- */

- (AVCaptureInput *)_bn_inputFor:(AVCaptureOutput *)output {
    for (AVCaptureInput *input in _inputs) if ([output _bn_takes:input._bn_mediaType]) return input;
    return nil;
}
/* Connects each output to an input that has what it takes, and records or
 * not. The recording thread takes this lock, so it is not waited for in it. */
- (void)_bn_connect {
    BOOL sound = NO, screen = NO, listening;
    @synchronized(self) {
        for (AVCaptureOutput *output in _outputs) {
            AVCaptureInput *input = [self _bn_inputFor:output];
            if (!input) output._bn_connection = nil;
            else if (!output._bn_connection) {
                BOOL audio = [input._bn_mediaType isEqualToString:AVMediaTypeAudio];
                AVCaptureConnection *connection = [[AVCaptureConnection alloc] initWithOutput:output channels:audio ? BNMicrophoneFormat.mChannelsPerFrame : 0];
                connection._bn_session = self;
                output._bn_connection = connection;
            }
            sound |= input && [input._bn_mediaType isEqualToString:AVMediaTypeAudio];
        }
        for (AVCaptureInput *input in _inputs) screen |= [input isKindOfClass:AVCaptureScreenInput.class];
        listening = _unit != NULL;
        sound = sound && _running;
        screen = screen && _running;
    }
    if (sound && !listening) [self _bn_listen];
    else if (!sound && listening) [self _bn_silence];
    if (screen) dispatch_async(dispatch_get_main_queue(), ^{ [self _bn_refuseScreen]; });
}
- (void)_bn_refuseScreen {
    if (!self.isRunning) return;
    [self stopRunning];
    [NSNotificationCenter.defaultCenter postNotificationName:AVCaptureSessionRuntimeErrorNotification object:self
                                                    userInfo:@{AVCaptureSessionErrorKey : BNError(AVErrorScreenCaptureFailed, @"Cannot Record Screen")}];
}
- (BOOL)canAddInput:(AVCaptureInput *)input {
    if (!input || input._bn_session) return NO;
    for (AVCaptureInput *other in self.inputs) /* one of a kind at a time feeds an output */
        if ([other._bn_mediaType isEqualToString:input._bn_mediaType]) return NO;
    return YES;
}
- (void)addInput:(AVCaptureInput *)input {
    if (![self canAddInput:input]) [NSException raise:NSInvalidArgumentException format:@"*** -[AVCaptureSession addInput:] cannot add this input"];
    @synchronized(self) { [_inputs addObject:input]; }
    input._bn_session = self;
    [self _bn_connect];
}
- (void)removeInput:(AVCaptureInput *)input {
    @synchronized(self) {
        if (![_inputs containsObject:input]) return;
        [_inputs removeObjectIdenticalTo:input];
    }
    input._bn_session = nil;
    [self _bn_connect];
}
- (BOOL)canAddOutput:(AVCaptureOutput *)output { return output && !output._bn_session; }
- (void)addOutput:(AVCaptureOutput *)output {
    if (![self canAddOutput:output]) [NSException raise:NSInvalidArgumentException format:@"*** -[AVCaptureSession addOutput:] cannot add this output"];
    @synchronized(self) { [_outputs addObject:output]; }
    output._bn_session = self;
    [self _bn_connect];
}
- (void)removeOutput:(AVCaptureOutput *)output {
    @synchronized(self) {
        if (![_outputs containsObject:output]) return;
        [_outputs removeObjectIdenticalTo:output];
    }
    output._bn_session = nil;
    output._bn_connection = nil;
    [self _bn_connect];
}
- (void)beginConfiguration {}
- (void)commitConfiguration {}
- (void)_bn_run:(BOOL)run {
    @synchronized(self) {
        if (_running == run) return;
    }
    [self willChangeValueForKey:@"running"];
    @synchronized(self) { _running = run; }
    [self didChangeValueForKey:@"running"];
    [self _bn_connect];
    [[NSNotificationCenter defaultCenter] postNotificationName:run ? AVCaptureSessionDidStartRunningNotification
                                                                   : AVCaptureSessionDidStopRunningNotification
                                                        object:self];
}
- (void)startRunning { [self _bn_run:YES]; }
- (void)stopRunning { [self _bn_run:NO]; }
@end
