/* The keys of audio settings dictionaries, and AVAudioApplication. */
#import <AVFAudio/AVFAudio.h>
#include <stdbool.h>
#include <string.h>

#define KEY(name) NSString *const name = @#name;
KEY(AVFormatIDKey) KEY(AVSampleRateKey) KEY(AVNumberOfChannelsKey) KEY(AVChannelLayoutKey) KEY(AVLinearPCMBitDepthKey)
KEY(AVAudioFileTypeKey) KEY(AVLinearPCMIsBigEndianKey) KEY(AVLinearPCMIsFloatKey) KEY(AVLinearPCMIsNonInterleaved) KEY(AVEncoderAudioQualityKey)
KEY(AVEncoderBitRateKey) KEY(AVEncoderBitDepthHintKey) KEY(AVEncoderBitRatePerChannelKey) KEY(AVEncoderBitRateStrategyKey) KEY(AVEncoderAudioQualityForVBRKey)
KEY(AVAudioBitRateStrategy_Constant) KEY(AVAudioBitRateStrategy_LongTermAverage) KEY(AVAudioBitRateStrategy_VariableConstrained) KEY(AVAudioBitRateStrategy_Variable)
KEY(AVSampleRateConverterAudioQualityKey) KEY(AVSampleRateConverterAlgorithmKey)
KEY(AVSampleRateConverterAlgorithm_Normal) KEY(AVSampleRateConverterAlgorithm_Mastering) KEY(AVSampleRateConverterAlgorithm_MinimumPhase)
KEY(AVAudioApplicationInputMuteStateChangeNotification) KEY(AVAudioApplicationMuteStateKey)

extern bool bitten_may_record(bool try);

/* Whether the program may record, which is the sound server's to say, and whether its user has it muted. On a Mac
 * the program itself stops what it sends; the state is only told around. */
@implementation AVAudioApplication {
    BOOL _muted;
    BOOL (^_handler)(BOOL);
}
+ (AVAudioApplication *)sharedInstance {
    static AVAudioApplication *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[self alloc] init]; });
    return shared;
}
- (AVAudioApplicationRecordPermission)recordPermission { return bitten_may_record(false) ? AVAudioApplicationRecordPermissionGranted : AVAudioApplicationRecordPermissionDenied; }
+ (void)requestRecordPermissionWithCompletionHandler:(void (^)(BOOL))handler {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ handler(bitten_may_record(true)); });
}
- (BOOL)isInputMuted {
    @synchronized(self) { return _muted; }
}
- (BOOL)setInputMuteStateChangeHandler:(BOOL (^)(BOOL))handler error:(NSError **)error {
    @synchronized(self) { _handler = [handler copy]; }
    return YES;
}
- (BOOL)setInputMuted:(BOOL)muted error:(NSError **)error {
    BOOL (^handler)(BOOL);
    @synchronized(self) {
        if (_muted == muted) return YES;
        handler = _handler;
    }
    if (handler && !handler(muted)) { /* the program could not */
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:-50 userInfo:nil];
        return NO;
    }
    @synchronized(self) { _muted = muted; }
    [NSNotificationCenter.defaultCenter postNotificationName:AVAudioApplicationInputMuteStateChangeNotification object:self
                                                    userInfo:@{AVAudioApplicationMuteStateKey : @(muted)}];
    return YES;
}
@end
