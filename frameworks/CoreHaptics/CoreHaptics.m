/* CoreHaptics' patterns, which are data: events and parameters over time, and
 * the dictionary form that AHAP files have. */
#import <CoreHaptics/CoreHaptics.h>

CHHapticEventParameterID const CHHapticEventParameterIDHapticIntensity = @"HapticIntensity", CHHapticEventParameterIDHapticSharpness = @"HapticSharpness";
CHHapticDynamicParameterID const CHHapticDynamicParameterIDHapticIntensityControl = @"HapticIntensityControl",
                                 CHHapticDynamicParameterIDHapticSharpnessControl = @"HapticSharpnessControl";
CHHapticEventType const CHHapticEventTypeHapticTransient = @"HapticTransient", CHHapticEventTypeHapticContinuous = @"HapticContinuous";

@implementation CHHapticEventParameter
- (instancetype)initWithParameterID:(CHHapticEventParameterID)identifier value:(float)value {
    if ((self = [super init])) {
        _parameterID = [identifier copy];
        _value = value;
    }
    return self;
}
@end
@implementation CHHapticDynamicParameter
- (instancetype)initWithParameterID:(CHHapticDynamicParameterID)identifier value:(float)value relativeTime:(NSTimeInterval)time {
    if ((self = [super init])) {
        _parameterID = [identifier copy];
        _value = value;
        _relativeTime = time;
    }
    return self;
}
@end
@implementation CHHapticEvent
- (instancetype)initWithEventType:(CHHapticEventType)type parameters:(NSArray<CHHapticEventParameter *> *)parameters relativeTime:(NSTimeInterval)time {
    return [self initWithEventType:type parameters:parameters relativeTime:time duration:0];
}
- (instancetype)initWithEventType:(CHHapticEventType)type parameters:(NSArray<CHHapticEventParameter *> *)parameters relativeTime:(NSTimeInterval)time
                         duration:(NSTimeInterval)duration {
    if ((self = [super init])) {
        _type = [type copy];
        _eventParameters = [parameters copy] ?: @[];
        _relativeTime = time;
        _duration = duration;
    }
    return self;
}
@end
@implementation CHHapticPattern {
    NSArray<CHHapticEvent *> *_events;
    NSArray<CHHapticDynamicParameter *> *_parameters;
}
- (instancetype)initWithEvents:(NSArray<CHHapticEvent *> *)events parameters:(NSArray<CHHapticDynamicParameter *> *)parameters error:(NSError **)error {
    if ((self = [super init])) {
        _events = [events copy] ?: @[];
        _parameters = [parameters copy] ?: @[];
    }
    return self;
}
- (instancetype)initWithDictionary:(NSDictionary *)dictionary error:(NSError **)error {
    NSMutableArray *events = [NSMutableArray array], *dynamics = [NSMutableArray array];
    for (NSDictionary *item in dictionary[@"Pattern"]) {
        NSDictionary *e = item[@"Event"], *p = item[@"Parameter"];
        if (e) {
            NSMutableArray *parameters = [NSMutableArray array];
            for (NSDictionary *one in e[@"EventParameters"])
                [parameters addObject:[[CHHapticEventParameter alloc] initWithParameterID:one[@"ParameterID"] value:[one[@"ParameterValue"] floatValue]]];
            [events addObject:[[CHHapticEvent alloc] initWithEventType:e[@"EventType"] parameters:parameters relativeTime:[e[@"Time"] doubleValue]
                                                              duration:[e[@"EventDuration"] doubleValue]]];
        } else if (p) {
            [dynamics addObject:[[CHHapticDynamicParameter alloc] initWithParameterID:p[@"ParameterID"] value:[p[@"ParameterValue"] floatValue]
                                                                         relativeTime:[p[@"Time"] doubleValue]]];
        }
    }
    return [self initWithEvents:events parameters:dynamics error:error];
}
- (NSTimeInterval)duration {
    NSTimeInterval end = 0;
    for (CHHapticEvent *e in _events) end = MAX(end, e.relativeTime + e.duration);
    return end;
}
- (NSDictionary *)exportDictionaryAndReturnError:(NSError **)error {
    NSMutableArray *items = [NSMutableArray array];
    for (CHHapticEvent *e in _events) {
        NSMutableArray *parameters = [NSMutableArray array];
        for (CHHapticEventParameter *p in e.eventParameters) [parameters addObject:@{@"ParameterID" : p.parameterID, @"ParameterValue" : @(p.value)}];
        NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:@{
            @"EventType" : e.type, @"Time" : @(e.relativeTime), @"EventParameters" : parameters
        }];
        if (e.duration > 0) d[@"EventDuration"] = @(e.duration);
        [items addObject:@{@"Event" : d}];
    }
    for (CHHapticDynamicParameter *p in _parameters)
        [items addObject:@{@"Parameter" : @{@"ParameterID" : p.parameterID, @"ParameterValue" : @(p.value), @"Time" : @(p.relativeTime)}}];
    return @{@"Pattern" : items};
}
@end
