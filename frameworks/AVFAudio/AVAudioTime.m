/* AVAudioTime: a moment by the host's clock, by a count of samples, or both. */
#import <AVFAudio/AVFAudio.h>
#include <math.h>

@implementation AVAudioTime {
    AudioTimeStamp _stamp;
}
- (instancetype)initWithAudioTimeStamp:(const AudioTimeStamp *)stamp sampleRate:(double)rate {
    if ((self = [super init])) {
        _stamp = *stamp;
        _sampleRate = rate;
    }
    return self;
}
- (instancetype)initWithHostTime:(uint64_t)host {
    return [self initWithAudioTimeStamp:&(AudioTimeStamp){.mHostTime = host, .mFlags = kAudioTimeStampHostTimeValid} sampleRate:0];
}
- (instancetype)initWithSampleTime:(AVAudioFramePosition)sample atRate:(double)rate {
    return [self initWithAudioTimeStamp:&(AudioTimeStamp){.mSampleTime = (double)sample, .mFlags = kAudioTimeStampSampleTimeValid} sampleRate:rate];
}
- (instancetype)initWithHostTime:(uint64_t)host sampleTime:(AVAudioFramePosition)sample atRate:(double)rate {
    const AudioTimeStamp both = {.mSampleTime = (double)sample, .mHostTime = host, .mFlags = kAudioTimeStampSampleTimeValid | kAudioTimeStampHostTimeValid};
    return [self initWithAudioTimeStamp:&both sampleRate:rate];
}
+ (instancetype)timeWithAudioTimeStamp:(const AudioTimeStamp *)stamp sampleRate:(double)rate { return [[self alloc] initWithAudioTimeStamp:stamp sampleRate:rate]; }
+ (instancetype)timeWithHostTime:(uint64_t)host { return [[self alloc] initWithHostTime:host]; }
+ (instancetype)timeWithSampleTime:(AVAudioFramePosition)sample atRate:(double)rate { return [[self alloc] initWithSampleTime:sample atRate:rate]; }
+ (instancetype)timeWithHostTime:(uint64_t)host sampleTime:(AVAudioFramePosition)sample atRate:(double)rate {
    return [[self alloc] initWithHostTime:host sampleTime:sample atRate:rate];
}
/* The host's clock counts nanoseconds, as on every Intel Mac. */
+ (uint64_t)hostTimeForSeconds:(NSTimeInterval)seconds { return seconds > 0 ? (uint64_t)llrint(seconds * 1e9) : 0; }
+ (NSTimeInterval)secondsForHostTime:(uint64_t)host { return (double)host / 1e9; }

- (BOOL)isHostTimeValid { return (_stamp.mFlags & kAudioTimeStampHostTimeValid) != 0; }
- (BOOL)isSampleTimeValid { return (_stamp.mFlags & kAudioTimeStampSampleTimeValid) != 0; }
- (uint64_t)hostTime { return _stamp.mHostTime; }
- (AVAudioFramePosition)sampleTime { return (AVAudioFramePosition)_stamp.mSampleTime; }
- (AudioTimeStamp)audioTimeStamp { return _stamp; }
- (AVAudioTime *)extrapolateTimeFromAnchor:(AVAudioTime *)anchor {
    if (self.hostTimeValid && self.sampleTimeValid) return self;
    if (!anchor.hostTimeValid || !anchor.sampleTimeValid || !(anchor.sampleRate > 0)) return nil;
    if (self.hostTimeValid) {
        const double after = (double)(int64_t)(_stamp.mHostTime - anchor.hostTime) / 1e9 * anchor.sampleRate;
        return [AVAudioTime timeWithHostTime:_stamp.mHostTime sampleTime:anchor.sampleTime + llrint(after) atRate:anchor.sampleRate];
    }
    if (!self.sampleTimeValid || !(_sampleRate > 0)) return nil;
    const double after = _stamp.mSampleTime / _sampleRate - (double)anchor.sampleTime / anchor.sampleRate;
    return [AVAudioTime timeWithHostTime:anchor.hostTime + (uint64_t)llrint(after * 1e9) sampleTime:self.sampleTime atRate:_sampleRate];
}
- (NSString *)description {
    NSMutableString *all = [NSMutableString stringWithFormat:@"<AVAudioTime %p:", (void *)self];
    if (self.hostTimeValid) [all appendFormat:@" %f s", (double)_stamp.mHostTime / 1e9];
    if (self.sampleTimeValid) [all appendFormat:@" %lld/%g", (long long)self.sampleTime, _sampleRate];
    return [all stringByAppendingString:@">"];
}
@end
