/* NSSound and haptic feedback. */
#import <AppKit/AppKit.h>
#include <time.h>

@implementation NSSound {
    NSString *_name;
    NSURL *_url;
    float _volume;
    BOOL _loops, _playing;
    __weak id<NSSoundDelegate> _delegate;
}
+ (instancetype)soundNamed:(NSSoundName)name {
    NSSound *s = [[self alloc] init];
    s->_name = [name copy];
    s->_volume = 1;
    return s;
}
- (instancetype)initWithContentsOfURL:(NSURL *)url byReference:(BOOL)byRef {
    self = [super init];
    _url = url;
    _volume = 1;
    return self;
}
- (instancetype)initWithContentsOfFile:(NSString *)path byReference:(BOOL)byRef {
    return [self initWithContentsOfURL:[NSURL fileURLWithPath:path] byReference:byRef];
}
- (NSSoundName)name { return _name; }
- (BOOL)setName:(NSSoundName)name {
    _name = [name copy];
    return YES;
}
/* No audio output: playing finishes at once. */
- (BOOL)play {
    _playing = NO;
    id<NSSoundDelegate> d = _delegate;
    if ([d respondsToSelector:@selector(sound:didFinishPlaying:)])
        dispatch_async(dispatch_get_main_queue(), ^{ [d sound:self didFinishPlaying:YES]; });
    return YES;
}
- (BOOL)stop { return YES; }
- (BOOL)pause { return NO; }
- (BOOL)resume { return NO; }
- (BOOL)isPlaying { return _playing; }
- (float)volume { return _volume; }
- (void)setVolume:(float)v { _volume = v; }
- (BOOL)loops { return _loops; }
- (void)setLoops:(BOOL)b { _loops = b; }
- (NSTimeInterval)duration { return 0; }
- (NSTimeInterval)currentTime { return 0; }
- (void)setCurrentTime:(NSTimeInterval)t {}
- (id<NSSoundDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSSoundDelegate>)d { _delegate = d; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

@interface BNHapticPerformer : NSObject <NSHapticFeedbackPerformer>
@end
@implementation BNHapticPerformer
- (void)performFeedbackPattern:(NSHapticFeedbackPattern)pattern performanceTime:(NSHapticFeedbackPerformanceTime)time {}
@end
@implementation NSHapticFeedbackManager
+ (id<NSHapticFeedbackPerformer>)defaultPerformer {
    static BNHapticPerformer *p;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ p = [BNHapticPerformer new]; });
    return p;
}
@end
