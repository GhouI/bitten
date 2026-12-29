/* What the capture files use of each other. */
#import "AVHost.h"

#pragma clang assume_nonnull begin

@interface AVCaptureDeviceFormat ()
- (instancetype)initWithSound:(const AudioStreamBasicDescription *)sound;
@end
@interface AVCaptureInput ()
@property (weak) AVCaptureSession *_bn_session;
@property (readonly) NSString *_bn_mediaType;
@end
@interface AVCaptureConnection ()
- (instancetype)initWithOutput:(AVCaptureOutput *)output channels:(UInt32)channels;
@property (weak) AVCaptureSession *_bn_session;
- (void)_bn_measure:(CMSampleBufferRef)samples;
@end
@interface AVCaptureOutput ()
@property (weak) AVCaptureSession *_bn_session;
@property (nullable) AVCaptureConnection *_bn_connection;
- (BOOL)_bn_takes:(NSString *)mediaType;
- (void)_bn_take:(CMSampleBufferRef)samples;
@end

/* Linear PCM as the microphone gives it to AVCaptureSession. */
extern const AudioStreamBasicDescription BNMicrophoneFormat;

#pragma clang assume_nonnull end
