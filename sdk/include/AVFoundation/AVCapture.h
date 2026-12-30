/* Capture. There are no cameras; the host's microphone, if it has one, is a
 * device, and recording the screen is refused (AVCapture.m). */
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>

#pragma clang assume_nonnull begin

extern NSString *const AVCaptureDeviceTypeBuiltInWideAngleCamera, *const AVCaptureDeviceTypeExternalUnknown,
    *const AVCaptureDeviceTypeExternal, *const AVCaptureDeviceTypeContinuityCamera, *const AVCaptureDeviceTypeDeskViewCamera,
    *const AVCaptureDeviceTypeMicrophone, *const AVCaptureDeviceTypeBuiltInMicrophone;
extern NSNotificationName const AVCaptureDeviceWasConnectedNotification, AVCaptureDeviceWasDisconnectedNotification,
    AVCaptureSessionRuntimeErrorNotification, AVCaptureSessionDidStartRunningNotification,
    AVCaptureSessionDidStopRunningNotification;
extern NSString *const AVCaptureSessionErrorKey, *const AVCaptureSessionPresetPhoto, *const AVCaptureSessionPresetHigh,
    *const AVCaptureSessionPresetMedium, *const AVCaptureSessionPresetLow, *const AVCaptureSessionPreset320x240,
    *const AVCaptureSessionPreset352x288, *const AVCaptureSessionPreset640x480, *const AVCaptureSessionPreset960x540,
    *const AVCaptureSessionPreset1280x720, *const AVCaptureSessionPreset1920x1080,
    *const AVCaptureSessionPreset3840x2160, *const AVCaptureSessionPresetiFrame960x540,
    *const AVCaptureSessionPresetiFrame1280x720;
extern NSString *const AVVideoCodecKey, *const AVVideoWidthKey, *const AVVideoHeightKey, *const AVVideoScalingModeKey,
    *const AVVideoScalingModeResizeAspectFill, *const AVVideoCodecTypeJPEG;
enum { AVErrorDeviceNotConnected = -11814, AVErrorScreenCaptureFailed = -11844 };
typedef NS_ENUM(NSInteger, AVAuthorizationStatus) {
    AVAuthorizationStatusNotDetermined, AVAuthorizationStatusRestricted, AVAuthorizationStatusDenied, AVAuthorizationStatusAuthorized,
};
typedef NS_ENUM(NSInteger, AVCaptureDevicePosition) {
    AVCaptureDevicePositionUnspecified, AVCaptureDevicePositionBack, AVCaptureDevicePositionFront,
};
typedef NS_ENUM(NSInteger, AVCaptureMicrophoneMode) {
    AVCaptureMicrophoneModeStandard, AVCaptureMicrophoneModeWideSpectrum, AVCaptureMicrophoneModeVoiceIsolation,
};

@interface AVCaptureDeviceFormat : NSObject
@property (readonly) NSString *mediaType;
@property (readonly) CMFormatDescriptionRef formatDescription;
@property (readonly) NSArray *videoSupportedFrameRateRanges;
@end
@interface AVCaptureDevice : NSObject
+ (NSArray<AVCaptureDevice *> *)devices;
+ (NSArray<AVCaptureDevice *> *)devicesWithMediaType:(NSString *)type;
+ (nullable AVCaptureDevice *)defaultDeviceWithMediaType:(NSString *)type;
+ (nullable AVCaptureDevice *)defaultDeviceWithDeviceType:(NSString *)deviceType
                                                 mediaType:(nullable NSString *)type
                                                  position:(AVCaptureDevicePosition)position;
+ (nullable AVCaptureDevice *)deviceWithUniqueID:(NSString *)uniqueID;
+ (AVAuthorizationStatus)authorizationStatusForMediaType:(NSString *)type;
+ (void)requestAccessForMediaType:(NSString *)type completionHandler:(void (^)(BOOL granted))handler;
@property (readonly) NSString *uniqueID, *modelID, *localizedName, *manufacturer, *deviceType;
@property (readonly) int32_t transportType;
@property (readonly) AVCaptureDevicePosition position;
@property (readonly, getter=isConnected) BOOL connected;
@property (readonly, getter=isSuspended) BOOL suspended;
@property (readonly, getter=isInUseByAnotherApplication) BOOL inUseByAnotherApplication;
@property (readonly) NSArray<AVCaptureDeviceFormat *> *formats;
@property (retain) AVCaptureDeviceFormat *activeFormat;
- (BOOL)hasMediaType:(NSString *)type;
- (BOOL)supportsAVCaptureSessionPreset:(NSString *)preset;
- (BOOL)lockForConfiguration:(NSError *_Nullable *_Nullable)error;
- (void)unlockForConfiguration;
/* The effects of Control Center: none is on. */
@property (class, readonly) AVCaptureMicrophoneMode preferredMicrophoneMode, activeMicrophoneMode;
@property (class, getter=isCenterStageEnabled) BOOL centerStageEnabled;
@property (class, readonly, getter=isPortraitEffectEnabled) BOOL portraitEffectEnabled;
@property (class, readonly, getter=isStudioLightEnabled) BOOL studioLightEnabled;
@property (class, readonly) BOOL reactionEffectsEnabled;
+ (void)showSystemUserInterface:(NSInteger)interface;
@end
@interface AVCaptureDeviceDiscoverySession : NSObject
+ (instancetype)discoverySessionWithDeviceTypes:(NSArray<NSString *> *)types
                                      mediaType:(nullable NSString *)type
                                       position:(AVCaptureDevicePosition)position;
@property (readonly) NSArray<AVCaptureDevice *> *devices;
@end
@interface AVCaptureDeviceRotationCoordinator : NSObject
- (instancetype)initWithDevice:(AVCaptureDevice *)device previewLayer:(nullable CALayer *)layer;
@property (nullable, readonly, weak) AVCaptureDevice *device;
@property (nullable, readonly, weak) CALayer *previewLayer;
@property (readonly) CGFloat videoRotationAngleForHorizonLevelPreview, videoRotationAngleForHorizonLevelCapture;
@end

@interface AVCaptureInput : NSObject
@end
@interface AVCaptureDeviceInput : AVCaptureInput
+ (nullable instancetype)deviceInputWithDevice:(AVCaptureDevice *)device error:(NSError *_Nullable *_Nullable)error;
- (nullable instancetype)initWithDevice:(AVCaptureDevice *)device error:(NSError *_Nullable *_Nullable)error;
@property (readonly) AVCaptureDevice *device;
@end
@interface AVCaptureScreenInput : AVCaptureInput
- (nullable instancetype)initWithDisplayID:(uint32_t)display;
@property CMTime minFrameDuration;
@property CGRect cropRect;
@property CGFloat scaleFactor;
@property BOOL capturesMouseClicks, capturesCursor, removesDuplicateFrames;
@end

@class AVCaptureOutput;
@interface AVCaptureAudioChannel : NSObject
@property (readonly) float averagePowerLevel, peakHoldLevel;
@property float volume;
@property (getter=isEnabled) BOOL enabled;
@end
@interface AVCaptureConnection : NSObject
@property (nullable, readonly, weak) AVCaptureOutput *output;
@property (readonly, getter=isActive) BOOL active;
@property (getter=isEnabled) BOOL enabled;
@property (readonly) NSArray<AVCaptureAudioChannel *> *audioChannels;
@property (readonly, getter=isVideoMirroringSupported) BOOL supportsVideoMirroring;
@property (readonly, getter=isVideoOrientationSupported) BOOL supportsVideoOrientation;
@end
@interface AVCaptureOutput : NSObject
@property (readonly) NSArray<AVCaptureConnection *> *connections;
- (nullable AVCaptureConnection *)connectionWithMediaType:(NSString *)type;
@end
@interface AVCaptureVideoDataOutput : AVCaptureOutput
- (void)setSampleBufferDelegate:(nullable id)delegate queue:(nullable dispatch_queue_t)queue;
@property (nullable, readonly) id sampleBufferDelegate;
@property (nullable, readonly) dispatch_queue_t sampleBufferCallbackQueue;
@property (nullable, copy) NSDictionary<NSString *, id> *videoSettings;
@property BOOL alwaysDiscardsLateVideoFrames;
@property (readonly) NSArray<NSNumber *> *availableVideoCVPixelFormatTypes;
@end
@protocol AVCaptureVideoDataOutputSampleBufferDelegate <NSObject>
@optional
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer fromConnection:(AVCaptureConnection *)connection;
- (void)captureOutput:(AVCaptureOutput *)output didDropSampleBuffer:(CMSampleBufferRef)sampleBuffer fromConnection:(AVCaptureConnection *)connection;
@end
@protocol AVCaptureAudioDataOutputSampleBufferDelegate <NSObject>
@optional
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)buffer fromConnection:(AVCaptureConnection *)connection;
@end
@interface AVCaptureAudioDataOutput : AVCaptureOutput
- (void)setSampleBufferDelegate:(nullable id<AVCaptureAudioDataOutputSampleBufferDelegate>)delegate queue:(nullable dispatch_queue_t)queue;
@property (nullable, readonly) id<AVCaptureAudioDataOutputSampleBufferDelegate> sampleBufferDelegate;
@property (nullable, readonly) dispatch_queue_t sampleBufferCallbackQueue;
@property (null_resettable, copy) NSDictionary<NSString *, id> *audioSettings; /* linear PCM */
@end

/* Still pictures, which take a camera. */
@interface AVCaptureStillImageOutput : AVCaptureOutput
@property (copy) NSDictionary<NSString *, id> *outputSettings;
@property (readonly) NSArray<NSNumber *> *availableImageDataCVPixelFormatTypes;
@property (readonly) NSArray<NSString *> *availableImageDataCodecTypes;
@property (readonly, getter=isCapturingStillImage) BOOL capturingStillImage;
- (void)captureStillImageAsynchronouslyFromConnection:(AVCaptureConnection *)connection
                                    completionHandler:(void (^)(CMSampleBufferRef _Nullable buffer, NSError *_Nullable error))handler;
+ (nullable NSData *)jpegStillImageNSDataRepresentation:(CMSampleBufferRef)buffer;
@end
@interface AVCapturePhotoSettings : NSObject <NSCopying>
+ (instancetype)photoSettings;
+ (instancetype)photoSettingsWithFormat:(nullable NSDictionary<NSString *, id> *)format;
+ (instancetype)photoSettingsFromPhotoSettings:(AVCapturePhotoSettings *)settings;
@property (readonly) int64_t uniqueID;
@property (nullable, readonly, copy) NSDictionary<NSString *, id> *format;
@end
@protocol AVCapturePhotoCaptureDelegate;
@interface AVCapturePhotoOutput : AVCaptureOutput
@property (readonly) NSArray<NSNumber *> *availablePhotoPixelFormatTypes;
@property (readonly) NSArray<NSString *> *availablePhotoCodecTypes;
- (void)capturePhotoWithSettings:(AVCapturePhotoSettings *)settings delegate:(id<AVCapturePhotoCaptureDelegate>)delegate;
@end

@interface AVCaptureSession : NSObject
@property (copy) NSString *sessionPreset;
@property (readonly) NSArray<AVCaptureInput *> *inputs;
@property (readonly) NSArray<AVCaptureOutput *> *outputs;
@property (readonly) NSArray<AVCaptureConnection *> *connections;
@property (readonly, getter=isRunning) BOOL running;
- (BOOL)canSetSessionPreset:(NSString *)preset;
- (BOOL)canAddInput:(AVCaptureInput *)input;
- (void)addInput:(AVCaptureInput *)input;
- (void)removeInput:(AVCaptureInput *)input;
- (BOOL)canAddOutput:(AVCaptureOutput *)output;
- (void)addOutput:(AVCaptureOutput *)output;
- (void)removeOutput:(AVCaptureOutput *)output;
- (void)beginConfiguration;
- (void)commitConfiguration;
- (void)startRunning;
- (void)stopRunning;
@end

#pragma clang assume_nonnull end
