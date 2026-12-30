/* A compiler keeps a protocol only where something names it. Programs look
 * these up by name, so they are named here. */
#import <AVFoundation/AVFoundation.h>

#define KEPT(name) __attribute__((used)) static Protocol *keep_##name(void) { return @protocol(name); }
KEPT(AVCaptureVideoDataOutputSampleBufferDelegate)
KEPT(AVCaptureAudioDataOutputSampleBufferDelegate)
