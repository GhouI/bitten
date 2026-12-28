/* NSCalendarDate, the date with a time zone from before NSCalendar. */
#import <AppKit/AppKit.h>

@interface NSCalendarDate : NSDate
@end

/* A date with its calendar fields in a time zone. */
@implementation NSCalendarDate {
    NSTimeInterval _at;
    NSTimeZone *_zone;
}
+ (instancetype)calendarDate { return [[self alloc] initWithTimeIntervalSinceReferenceDate:[NSDate timeIntervalSinceReferenceDate]]; }
+ (instancetype)dateWithYear:(NSInteger)y month:(NSUInteger)mo day:(NSUInteger)d hour:(NSUInteger)h minute:(NSUInteger)mi
                      second:(NSUInteger)s timeZone:(NSTimeZone *)zone {
    NSDateComponents *c = [[NSDateComponents alloc] init];
    c.year = y;
    c.month = (NSInteger)mo;
    c.day = (NSInteger)d;
    c.hour = (NSInteger)h;
    c.minute = (NSInteger)mi;
    c.second = (NSInteger)s;
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = zone ?: [NSTimeZone defaultTimeZone];
    NSCalendarDate *date =
        [[self alloc] initWithTimeIntervalSinceReferenceDate:[calendar dateFromComponents:c].timeIntervalSinceReferenceDate];
    date->_zone = calendar.timeZone;
    return date;
}
- (instancetype)initWithTimeIntervalSinceReferenceDate:(NSTimeInterval)t {
    if ((self = [super initWithTimeIntervalSinceReferenceDate:t])) {
        _at = t;
        _zone = [NSTimeZone defaultTimeZone];
    }
    return self;
}
- (NSTimeInterval)timeIntervalSinceReferenceDate { return _at; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSTimeZone *)timeZone { return _zone; }
- (void)setTimeZone:(NSTimeZone *)zone { _zone = zone ?: [NSTimeZone defaultTimeZone]; }
- (NSInteger)_bn_unit:(NSCalendarUnit)unit {
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = _zone;
    return [calendar component:unit fromDate:[NSDate dateWithTimeIntervalSinceReferenceDate:_at]];
}
- (NSInteger)yearOfCommonEra { return [self _bn_unit:NSCalendarUnitYear]; }
- (NSInteger)monthOfYear { return [self _bn_unit:NSCalendarUnitMonth]; }
- (NSInteger)dayOfMonth { return [self _bn_unit:NSCalendarUnitDay]; }
- (NSInteger)dayOfWeek { return [self _bn_unit:NSCalendarUnitWeekday] - 1; }
- (NSInteger)hourOfDay { return [self _bn_unit:NSCalendarUnitHour]; }
- (NSInteger)minuteOfHour { return [self _bn_unit:NSCalendarUnitMinute]; }
- (NSInteger)secondOfMinute { return [self _bn_unit:NSCalendarUnitSecond]; }
@end

@implementation NSDate (BittenCalendarDate)
- (NSCalendarDate *)dateWithCalendarFormat:(NSString *)format timeZone:(NSTimeZone *)zone {
    NSCalendarDate *d = [[NSCalendarDate alloc] initWithTimeIntervalSinceReferenceDate:self.timeIntervalSinceReferenceDate];
    if (zone) d.timeZone = zone;
    return d;
}
@end
