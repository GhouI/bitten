/* Capturing from cameras: there are none. Sessions can be set up and run,
 * and nothing comes out of them. */
#import <AVFoundation/AVFoundation.h>

#define STRING(name) NSString *const name = @#name
STRING(AVCaptureDeviceTypeBuiltInWideAngleCamera);
STRING(AVCaptureDeviceTypeExternalUnknown);
STRING(AVCaptureDeviceTypeExternal);
STRING(AVCaptureDeviceTypeContinuityCamera);
STRING(AVCaptureDeviceTypeDeskViewCamera);
STRING(AVCaptureDeviceWasConnectedNotification);
STRING(AVCaptureDeviceWasDisconnectedNotification);
STRING(AVCaptureSessionRuntimeErrorNotification);
STRING(AVCaptureSessionDidStartRunningNotification);
STRING(AVCaptureSessionDidStopRunningNotification);
STRING(AVCaptureSessionErrorKey);
STRING(AVCaptureSessionPresetPhoto);
STRING(AVCaptureSessionPresetHigh);
STRING(AVCaptureSessionPresetMedium);
STRING(AVCaptureSessionPresetLow);
STRING(AVVideoCodecKey);
STRING(AVVideoWidthKey);
STRING(AVVideoHeightKey);
STRING(AVVideoScalingModeKey);
STRING(AVVideoScalingModeResizeAspectFill);
NSString *const AVVideoCodecTypeJPEG = @"jpeg";

@implementation AVCaptureDevice
+ (NSArray<AVCaptureDevice *> *)devices { return @[]; }
+ (NSArray<AVCaptureDevice *> *)devicesWithMediaType:(AVMediaType)type { return @[]; }
+ (AVCaptureDevice *)defaultDeviceWithMediaType:(AVMediaType)type { return nil; }
+ (AVCaptureDevice *)defaultDeviceWithDeviceType:(NSString *)deviceType
                                        mediaType:(AVMediaType)type
                                         position:(AVCaptureDevicePosition)position {
    return nil;
}
+ (AVCaptureDevice *)deviceWithUniqueID:(NSString *)uniqueID { return nil; }
+ (AVAuthorizationStatus)authorizationStatusForMediaType:(AVMediaType)type { return AVAuthorizationStatusAuthorized; }
+ (void)requestAccessForMediaType:(AVMediaType)type completionHandler:(void (^)(BOOL granted))handler {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ handler(YES); });
}
+ (AVCaptureMicrophoneMode)preferredMicrophoneMode { return AVCaptureMicrophoneModeStandard; }
+ (AVCaptureMicrophoneMode)activeMicrophoneMode { return AVCaptureMicrophoneModeStandard; }
+ (BOOL)isCenterStageEnabled { return NO; }
+ (void)setCenterStageEnabled:(BOOL)enabled {}
+ (BOOL)isPortraitEffectEnabled { return NO; }
+ (BOOL)isStudioLightEnabled { return NO; }
+ (BOOL)reactionEffectsEnabled { return NO; }
+ (void)showSystemUserInterface:(NSInteger)interface {}
@end

@implementation AVCaptureDeviceDiscoverySession
+ (instancetype)discoverySessionWithDeviceTypes:(NSArray<NSString *> *)types
                                      mediaType:(AVMediaType)type
                                       position:(AVCaptureDevicePosition)position {
    return [self new];
}
- (NSArray<AVCaptureDevice *> *)devices { return @[]; }
@end

@implementation AVCaptureInput
@end
@implementation AVCaptureDeviceInput
+ (instancetype)deviceInputWithDevice:(AVCaptureDevice *)device error:(NSError **)error {
    return [[self alloc] initWithDevice:device error:error];
}
- (instancetype)initWithDevice:(AVCaptureDevice *)device error:(NSError **)error {
    if (error) *error = [NSError errorWithDomain:AVFoundationErrorDomain code:AVErrorDeviceNotConnected userInfo:nil];
    return nil;
}
@end

@implementation AVCaptureOutput
- (NSArray *)connections { return @[]; }
- (id)connectionWithMediaType:(AVMediaType)type { return nil; }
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
- (void)setSampleBufferDelegate:(id)delegate queue:(dispatch_queue_t)queue {
    _delegate = delegate;
    _queue = queue;
}
- (id)sampleBufferDelegate { return _delegate; }
- (dispatch_queue_t)sampleBufferCallbackQueue { return _queue; }
- (NSArray<NSNumber *> *)availableVideoCVPixelFormatTypes { return @[ @('420v'), @('420f'), @('BGRA') ]; }
@end

@implementation AVCaptureSession {
    NSMutableArray<AVCaptureOutput *> *_outputs;
}
- (instancetype)init {
    if ((self = [super init])) {
        _outputs = [NSMutableArray array];
        _sessionPreset = AVCaptureSessionPresetHigh;
    }
    return self;
}
- (NSArray *)inputs { return @[]; }
- (NSArray<AVCaptureOutput *> *)outputs {
    @synchronized(self) { return [_outputs copy]; }
}
- (BOOL)canSetSessionPreset:(NSString *)preset { return YES; }
- (BOOL)canAddInput:(AVCaptureInput *)input { return NO; }
- (void)addInput:(AVCaptureInput *)input {}
- (void)removeInput:(AVCaptureInput *)input {}
- (BOOL)canAddOutput:(AVCaptureOutput *)output {
    @synchronized(self) { return output && ![_outputs containsObject:output]; }
}
- (void)addOutput:(AVCaptureOutput *)output {
    @synchronized(self) {
        if ([self canAddOutput:output]) [_outputs addObject:output];
    }
}
- (void)removeOutput:(AVCaptureOutput *)output {
    @synchronized(self) { [_outputs removeObjectIdenticalTo:output]; }
}
- (void)beginConfiguration {}
- (void)commitConfiguration {}
- (void)_bn_run:(BOOL)run {
    @synchronized(self) {
        if (_running == run) return;
        _running = run;
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:run ? AVCaptureSessionDidStartRunningNotification
                                                                   : AVCaptureSessionDidStopRunningNotification
                                                        object:self];
}
- (void)startRunning { [self _bn_run:YES]; }
- (void)stopRunning { [self _bn_run:NO]; }
@end
