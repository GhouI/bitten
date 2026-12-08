/* VLC computes the Gregorian day of year for its seasonal cone. */
#import <Foundation/Foundation.h>

@interface NSCalendar : NSObject
- (instancetype)initWithCalendarIdentifier:(NSString *)identifier;
@property (copy) NSTimeZone *timeZone;
- (NSUInteger)ordinalityOfUnit:(NSCalendarUnit)smaller inUnit:(NSCalendarUnit)larger forDate:(NSDate *)date;
@end

int main(void) {
    @autoreleasepool {
        NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:@"gregorian"];
        cal.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        NSDate *leap = [NSDate dateWithTimeIntervalSince1970:1709251200]; /* 2024-03-01 */
        if ([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:leap] != 61)
            return 1;
        if ([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:leap] != 1)
            return 2;
        NSDate *endOfYear = [NSDate dateWithTimeIntervalSince1970:1735686000]; /* 2024-12-31 23:00 UTC */
        if ([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:endOfYear] != 366)
            return 3;
        cal.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:7200];
        if ([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:endOfYear] != 1)
            return 4;
        if ([cal ordinalityOfUnit:NSCalendarUnitYear inUnit:NSCalendarUnitDay forDate:leap] != NSNotFound)
            return 5;
    }
    return 0;
}
