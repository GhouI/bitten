/* Capture devices: the default sound input, if the host has one. */
#import "AVCaptureHost.h"

#define STRING(name) NSString *const name = @#name
STRING(AVCaptureDeviceTypeBuiltInWideAngleCamera);
STRING(AVCaptureDeviceTypeExternalUnknown);
STRING(AVCaptureDeviceTypeExternal);
STRING(AVCaptureDeviceTypeContinuityCamera);
STRING(AVCaptureDeviceTypeDeskViewCamera);
STRING(AVCaptureDeviceTypeMicrophone);
STRING(AVCaptureDeviceTypeBuiltInMicrophone);
STRING(AVCaptureDeviceWasConnectedNotification);
STRING(AVCaptureDeviceWasDisconnectedNotification);

const AudioStreamBasicDescription BNMicrophoneFormat = {48000, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0};

@implementation AVCaptureDeviceFormat
- (instancetype)initWithSound:(const AudioStreamBasicDescription *)sound {
    if ((self = [super init])) CMAudioFormatDescriptionCreate(NULL, sound, 0, NULL, 0, NULL, NULL, &_formatDescription);
    return self;
}
- (void)dealloc {
    if (_formatDescription) CFRelease(_formatDescription);
}
- (NSString *)mediaType { return AVMediaTypeAudio; }
- (NSArray *)videoSupportedFrameRateRanges { return @[]; }
@end

static BOOL device_property(UInt32 object, UInt32 selector, void *out, UInt32 size) {
    const BNAddress address = {selector, 'glob', 0};
    return !AudioObjectGetPropertyData(object, &address, 0, NULL, &size, out);
}
@implementation AVCaptureDevice {
    NSArray<AVCaptureDeviceFormat *> *_formats;
}
+ (AVCaptureDevice *)_bn_microphone {
    static AVCaptureDevice *microphone;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UInt32 device = 0;
        if (device_property(1, 'dIn ', &device, sizeof device) && device) microphone = [[self alloc] initWithSound:device];
    });
    return microphone;
}
- (instancetype)initWithSound:(UInt32)device {
    if (!(self = [super init])) return nil;
    CFStringRef uid = NULL, name = NULL, maker = NULL, model = NULL;
    UInt32 transport = 0;
    device_property(device, 'uid ', &uid, sizeof uid);
    device_property(device, 'lnam', &name, sizeof name);
    device_property(device, 'lmak', &maker, sizeof maker);
    device_property(device, 'muid', &model, sizeof model);
    device_property(device, 'tran', &transport, sizeof transport);
    _uniqueID = (__bridge_transfer NSString *)uid;
    _localizedName = (__bridge_transfer NSString *)name;
    _manufacturer = (__bridge_transfer NSString *)maker;
    _modelID = (__bridge_transfer NSString *)model;
    _transportType = (int32_t)transport;
    _formats = @[ [[AVCaptureDeviceFormat alloc] initWithSound:&BNMicrophoneFormat] ];
    _activeFormat = _formats.firstObject;
    return self;
}
+ (NSArray<AVCaptureDevice *> *)devices { return self._bn_microphone ? @[ self._bn_microphone ] : @[]; }
+ (NSArray<AVCaptureDevice *> *)devicesWithMediaType:(NSString *)type { return [type isEqualToString:AVMediaTypeAudio] ? self.devices : @[]; }
+ (AVCaptureDevice *)defaultDeviceWithMediaType:(NSString *)type { return [self devicesWithMediaType:type].firstObject; }
+ (AVCaptureDevice *)defaultDeviceWithDeviceType:(NSString *)deviceType
                                        mediaType:(NSString *)type
                                         position:(AVCaptureDevicePosition)position {
    return [AVCaptureDeviceDiscoverySession discoverySessionWithDeviceTypes:@[ deviceType ] mediaType:type position:position].devices.firstObject;
}
+ (AVCaptureDevice *)deviceWithUniqueID:(NSString *)uniqueID {
    return [self._bn_microphone.uniqueID isEqualToString:uniqueID] ? self._bn_microphone : nil;
}
extern bool bitten_may_record(bool try);
+ (AVAuthorizationStatus)authorizationStatusForMediaType:(NSString *)type {
    return [type isEqualToString:AVMediaTypeAudio] && !bitten_may_record(false) ? AVAuthorizationStatusDenied : AVAuthorizationStatusAuthorized;
}
+ (void)requestAccessForMediaType:(NSString *)type completionHandler:(void (^)(BOOL granted))handler {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ handler(![type isEqualToString:AVMediaTypeAudio] || bitten_may_record(true)); });
}
- (NSString *)deviceType { return AVCaptureDeviceTypeMicrophone; }
- (AVCaptureDevicePosition)position { return AVCaptureDevicePositionUnspecified; }
- (BOOL)isConnected { return YES; }
- (BOOL)isSuspended { return NO; }
- (BOOL)isInUseByAnotherApplication { return NO; }
- (NSArray *)formats { return _formats; }
- (BOOL)hasMediaType:(NSString *)type { return [type isEqualToString:AVMediaTypeAudio]; }
- (BOOL)supportsAVCaptureSessionPreset:(NSString *)preset { return YES; } /* they are about pictures */
- (BOOL)lockForConfiguration:(NSError **)error { return YES; }
- (void)unlockForConfiguration {}
- (NSString *)description { return [NSString stringWithFormat:@"<%@: %p [%@][%@]>", self.class, self, _localizedName, _uniqueID]; }
+ (AVCaptureMicrophoneMode)preferredMicrophoneMode { return AVCaptureMicrophoneModeStandard; }
+ (AVCaptureMicrophoneMode)activeMicrophoneMode { return AVCaptureMicrophoneModeStandard; }
+ (BOOL)isCenterStageEnabled { return NO; }
+ (void)setCenterStageEnabled:(BOOL)enabled {}
+ (BOOL)isPortraitEffectEnabled { return NO; }
+ (BOOL)isStudioLightEnabled { return NO; }
+ (BOOL)reactionEffectsEnabled { return NO; }
+ (void)showSystemUserInterface:(NSInteger)interface {}
@end

@implementation AVCaptureDeviceDiscoverySession {
    NSArray<AVCaptureDevice *> *_devices;
}
+ (instancetype)discoverySessionWithDeviceTypes:(NSArray<NSString *> *)types
                                      mediaType:(NSString *)type
                                       position:(AVCaptureDevicePosition)position {
    AVCaptureDeviceDiscoverySession *session = [self new];
    BOOL sound = [types containsObject:AVCaptureDeviceTypeMicrophone] || [types containsObject:AVCaptureDeviceTypeBuiltInMicrophone];
    if (sound && position == AVCaptureDevicePositionUnspecified)
        session->_devices = type ? [AVCaptureDevice devicesWithMediaType:type] : AVCaptureDevice.devices;
    return session;
}
- (NSArray<AVCaptureDevice *> *)devices { return _devices ?: @[]; }
@end

/* Devices do not turn here, so their pictures are upright as they are. */
@implementation AVCaptureDeviceRotationCoordinator
- (instancetype)initWithDevice:(AVCaptureDevice *)device previewLayer:(CALayer *)layer {
    if ((self = [super init])) {
        _device = device;
        _previewLayer = layer;
    }
    return self;
}
- (CGFloat)videoRotationAngleForHorizonLevelPreview { return 0; }
- (CGFloat)videoRotationAngleForHorizonLevelCapture { return 0; }
@end
