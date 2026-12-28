/* NSBackgroundActivityScheduler, which never runs its block. */
#import "FoundationInternal.h"

@interface NSBackgroundActivityScheduler : NSObject {
    NSString *_identifier;
    NSQualityOfService _qos;
    BOOL _repeats;
    NSTimeInterval _interval;
    NSTimeInterval _tolerance;
}
- (instancetype)initWithIdentifier:(NSString *)identifier;
@property (readonly, copy) NSString *identifier;
@property NSQualityOfService qualityOfService;
@property BOOL repeats;
@property NSTimeInterval interval;
@property NSTimeInterval tolerance;
@property (readonly) BOOL shouldDefer;
- (void)scheduleWithBlock:(void (^)(void (^completionHandler)(NSInteger result)))block;
- (void)invalidate;
@end

@implementation NSBackgroundActivityScheduler
- (instancetype)initWithIdentifier:(NSString *)identifier {
    self = [super init];
    if (self) _identifier = [identifier copy];
    return self;
}
- (NSString *)identifier { return _identifier; }
- (NSQualityOfService)qualityOfService { return _qos; }
- (void)setQualityOfService:(NSQualityOfService)q { _qos = q; }
- (BOOL)repeats { return _repeats; }
- (void)setRepeats:(BOOL)r { _repeats = r; }
- (NSTimeInterval)interval { return _interval; }
- (void)setInterval:(NSTimeInterval)i { _interval = i; }
- (NSTimeInterval)tolerance { return _tolerance; }
- (void)setTolerance:(NSTimeInterval)t { _tolerance = t; }
- (BOOL)shouldDefer { return NO; }
- (void)scheduleWithBlock:(void (^)(void (^completionHandler)(NSInteger result)))block {}
- (void)invalidate {}
@end
