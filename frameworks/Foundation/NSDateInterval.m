/* NSDateInterval: a start and a duration that is never negative. */
#import "FoundationInternal.h"

@implementation NSDateInterval {
    NSDate *_start;
    NSTimeInterval _duration;
}
- (instancetype)init { return [self initWithStartDate:[NSDate date] duration:0]; }
- (instancetype)initWithStartDate:(NSDate *)start duration:(NSTimeInterval)duration {
    if (!start || !(duration >= 0))
        BNRaise("NSInvalidArgumentException", "-[NSDateInterval initWithStartDate:duration:]: a start date and a duration of at least 0 are required");
    if ((self = [super init])) {
        _start = [start copy];
        _duration = duration;
    }
    return self;
}
- (instancetype)initWithStartDate:(NSDate *)start endDate:(NSDate *)end {
    if (!start || !end || [end compare:start] == NSOrderedAscending)
        BNRaise("NSInvalidArgumentException", "-[NSDateInterval initWithStartDate:endDate:]: the end date is before the start date");
    return [self initWithStartDate:start duration:[end timeIntervalSinceDate:start]];
}
- (NSDate *)startDate { return _start; }
- (NSDate *)endDate { return [_start dateByAddingTimeInterval:_duration]; }
- (NSTimeInterval)duration { return _duration; }
- (NSComparisonResult)compare:(NSDateInterval *)other {
    NSComparisonResult starts = [_start compare:other.startDate];
    if (starts) return starts;
    return _duration < other.duration ? NSOrderedAscending : _duration > other.duration ? NSOrderedDescending : NSOrderedSame;
}
- (BOOL)isEqualToDateInterval:(NSDateInterval *)other { return other && [self compare:other] == NSOrderedSame; }
- (BOOL)isEqual:(id)other { return [other isKindOfClass:[NSDateInterval class]] && [self isEqualToDateInterval:other]; }
- (NSUInteger)hash { return _start.hash ^ (NSUInteger)_duration; }
- (BOOL)intersectsDateInterval:(NSDateInterval *)other {
    return [_start compare:other.endDate] != NSOrderedDescending && [other.startDate compare:self.endDate] != NSOrderedDescending;
}
- (NSDateInterval *)intersectionWithDateInterval:(NSDateInterval *)other {
    if (![self intersectsDateInterval:other]) return nil;
    return [[NSDateInterval alloc] initWithStartDate:[_start laterDate:other.startDate] endDate:[self.endDate earlierDate:other.endDate]];
}
- (BOOL)containsDate:(NSDate *)date {
    return [_start compare:date] != NSOrderedDescending && [date compare:self.endDate] != NSOrderedDescending;
}
- (NSString *)description {
    return [NSString stringWithFormat:@"(Start Date) %@ + (Duration) %f seconds = (End Date) %@", _start, _duration, self.endDate];
}
- (id)copyWithZone:(NSZone *)zone { return self; }
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:_start forKey:@"NS.startDate"];
    [coder encodeObject:self.endDate forKey:@"NS.endDate"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSDate *start = [coder decodeObjectOfClass:[NSDate class] forKey:@"NS.startDate"], *end = [coder decodeObjectOfClass:[NSDate class] forKey:@"NS.endDate"];
    if (!start || !end || [end compare:start] == NSOrderedAscending) return nil;
    return [self initWithStartDate:start endDate:end];
}
@end
