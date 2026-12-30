/* NSCalendar beyond taking dates apart: arithmetic that keeps to the
 * calendar, ranges, weeks, searching, clocks that change, and weekends. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); return 1; } } while (0)
static NSCalendar *cal;
static NSDate *at(int y, int mo, int d, int h, int mi, int s) {
    return [cal dateWithEra:1 year:y month:mo day:d hour:h minute:mi second:s nanosecond:0];
}
static BOOL is(NSDate *date, int y, int mo, int d, int h, int mi, int s) {
    if ([date isEqualToDate:at(y, mo, d, h, mi, s)]) return YES;
    NSDateComponents *c = [cal components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour | NSCalendarUnitMinute |
                                          NSCalendarUnitSecond fromDate:date];
    printf("got %ld-%ld-%ld %ld:%ld:%ld\n", (long)c.year, (long)c.month, (long)c.day, (long)c.hour, (long)c.minute, (long)c.second);
    return NO;
}
static NSDateComponents *parts(void (^fill)(NSDateComponents *)) {
    NSDateComponents *c = [NSDateComponents new];
    fill(c);
    return c;
}
int main(void) {
    @autoreleasepool {
        cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
        cal.locale = [NSLocale localeWithLocaleIdentifier:@"en_US"];
        cal.timeZone = [NSTimeZone timeZoneWithName:@"America/New_York"];
        CHECK(cal.firstWeekday == 1 && cal.minimumDaysInFirstWeek == 1);
        NSCalendar *mine = [NSCalendar currentCalendar];
        mine.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:12345];
        CHECK([NSCalendar currentCalendar].timeZone.secondsFromGMT != 12345);

        /* adding keeps the day, or takes the month's last */
        CHECK(is([cal dateByAddingUnit:NSCalendarUnitMonth value:1 toDate:at(2023, 1, 31, 9, 30, 0) options:0], 2023, 2, 28, 9, 30, 0));
        CHECK(is([cal dateByAddingUnit:NSCalendarUnitYear value:-1 toDate:at(2024, 2, 29, 0, 0, 0) options:0], 2023, 2, 28, 0, 0, 0));
        CHECK(is([cal dateByAddingUnit:NSCalendarUnitWeekOfYear value:2 toDate:at(2023, 12, 25, 8, 0, 0) options:0], 2024, 1, 8, 8, 0, 0));
        CHECK(is([cal dateByAddingUnit:NSCalendarUnitQuarter value:1 toDate:at(2023, 11, 30, 8, 0, 0) options:0], 2024, 2, 29, 8, 0, 0));
        CHECK(is([cal dateByAddingUnit:NSCalendarUnitDay value:1 toDate:at(2023, 1, 31, 0, 0, 0) options:NSCalendarWrapComponents], 2023, 1, 1, 0, 0, 0));
        CHECK(is([cal dateByAddingUnit:NSCalendarUnitMonth value:3 toDate:at(2023, 11, 5, 0, 0, 0) options:NSCalendarWrapComponents], 2023, 2, 5, 0, 0, 0));
        /* a day over the change of the clocks is a day, 24 hours are not */
        NSDate *saturday = at(2023, 3, 11, 12, 0, 0);
        CHECK(is([cal dateByAddingUnit:NSCalendarUnitDay value:1 toDate:saturday options:0], 2023, 3, 12, 12, 0, 0));
        CHECK(is([cal dateByAddingUnit:NSCalendarUnitHour value:24 toDate:saturday options:0], 2023, 3, 12, 13, 0, 0));

        /* differences, both ways */
        NSCalendarUnit ymd = NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour;
        NSDateComponents *d = [cal components:ymd fromDate:at(2021, 11, 30, 22, 0, 0) toDate:at(2024, 2, 29, 21, 0, 0) options:0];
        CHECK(d.year == 2 && d.month == 2 && d.day == 29 && d.hour == 23);
        d = [cal components:ymd fromDate:at(2024, 2, 1, 0, 0, 0) toDate:at(2023, 1, 1, 0, 0, 0) options:0];
        CHECK(d.year == -1 && d.month == -1 && d.day == 0 && d.minute == NSDateComponentUndefined);
        d = [cal components:NSCalendarUnitDay fromDate:at(2023, 3, 11, 0, 0, 0) toDate:at(2023, 3, 13, 0, 0, 0) options:0];
        CHECK(d.day == 2);

        /* ranges */
        CHECK(NSEqualRanges([cal rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:at(2024, 2, 10, 0, 0, 0)], NSMakeRange(1, 29)));
        CHECK(NSEqualRanges([cal rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:at(2024, 2, 10, 0, 0, 0)], NSMakeRange(1, 366)));
        CHECK(NSEqualRanges([cal rangeOfUnit:NSCalendarUnitMonth inUnit:NSCalendarUnitQuarter forDate:at(2024, 5, 10, 0, 0, 0)], NSMakeRange(4, 3)));
        CHECK(NSEqualRanges([cal maximumRangeOfUnit:NSCalendarUnitDay], NSMakeRange(1, 31)) && NSEqualRanges([cal minimumRangeOfUnit:NSCalendarUnitDay], NSMakeRange(1, 28)));
        CHECK([cal rangeOfUnit:NSCalendarUnitMonth inUnit:NSCalendarUnitDay forDate:at(2024, 5, 10, 0, 0, 0)].location == NSNotFound);
        NSDate *start = nil;
        NSTimeInterval length = 0;
        CHECK([cal rangeOfUnit:NSCalendarUnitMonth startDate:&start interval:&length forDate:at(2023, 3, 20, 5, 0, 0)]);
        CHECK(is(start, 2023, 3, 1, 0, 0, 0) && length == 31 * 86400 - 3600);
        CHECK([cal rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&start interval:&length forDate:at(2024, 7, 4, 5, 0, 0)] && is(start, 2024, 6, 30, 0, 0, 0));

        /* weeks of the year, as ISO counts them */
        NSCalendar *iso = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierISO8601];
        iso.timeZone = cal.timeZone;
        NSDate *newYear = at(2021, 1, 1, 0, 0, 0);
        CHECK([iso component:NSCalendarUnitWeekOfYear fromDate:newYear] == 53 && [iso component:NSCalendarUnitYearForWeekOfYear fromDate:newYear] == 2020);
        CHECK(is([iso dateWithEra:1 yearForWeekOfYear:2024 weekOfYear:1 weekday:2 hour:0 minute:0 second:0 nanosecond:0], 2024, 1, 1, 0, 0, 0));

        /* made from weekdays: Thanksgiving, and the last Monday in May */
        CHECK(is([cal dateFromComponents:parts(^(NSDateComponents *c) { c.year = 2024, c.month = 11, c.weekday = 5, c.weekdayOrdinal = 4; })], 2024, 11, 28, 0, 0, 0));
        CHECK(is([cal dateFromComponents:parts(^(NSDateComponents *c) { c.year = 2024, c.month = 5, c.weekday = 2, c.weekdayOrdinal = -1; })], 2024, 5, 27, 0, 0, 0));
        NSDateComponents *thirtieth = parts(^(NSDateComponents *c) { c.year = 2024, c.month = 2, c.day = 30; });
        CHECK(![thirtieth isValidDateInCalendar:cal]);
        thirtieth.day = 29;
        CHECK([thirtieth isValidDateInCalendar:cal]);

        /* searching */
        NSCalendarOptions next = NSCalendarMatchNextTime;
        CHECK(is([cal nextDateAfterDate:at(2024, 1, 10, 9, 30, 0) matchingHour:9 minute:30 second:0 options:next], 2024, 1, 11, 9, 30, 0));
        CHECK(is([cal nextDateAfterDate:at(2024, 1, 10, 9, 30, 1) matchingUnit:NSCalendarUnitMinute value:15 options:next], 2024, 1, 10, 10, 15, 0));
        CHECK(is([cal nextDateAfterDate:at(2024, 1, 10, 9, 30, 0) matchingUnit:NSCalendarUnitWeekday value:4 options:next], 2024, 1, 17, 0, 0, 0));
        CHECK(is([cal nextDateAfterDate:at(2024, 1, 10, 9, 0, 0) matchingUnit:NSCalendarUnitWeekday value:4 options:next | NSCalendarSearchBackwards], 2024, 1, 10, 0, 0, 0));
        CHECK(is([cal nextDateAfterDate:at(2024, 1, 10, 9, 0, 0) matchingUnit:NSCalendarUnitMonth value:3 options:next], 2024, 3, 1, 0, 0, 0));
        NSDateComponents *leap = parts(^(NSDateComponents *c) { c.month = 2, c.day = 29; });
        CHECK(is([cal nextDateAfterDate:at(2024, 3, 1, 0, 0, 0) matchingComponents:leap options:next], 2028, 2, 29, 0, 0, 0));
        CHECK(![cal nextDateAfterDate:at(2024, 3, 1, 0, 0, 0) matchingComponents:parts(^(NSDateComponents *c) { c.year = 2020; }) options:next]);
        __block int found = 0;
        [cal enumerateDatesStartingAfterDate:at(2024, 1, 1, 0, 0, 0) matchingComponents:parts(^(NSDateComponents *c) { c.day = 13, c.weekday = 6; }) options:next
                                  usingBlock:^(NSDate *date, BOOL exact, BOOL *stop) {
            found += exact && (found ? is(date, 2024, 12, 13, 0, 0, 0) : is(date, 2024, 9, 13, 0, 0, 0));
            *stop = found == 2 || !exact;
        }];
        CHECK(found == 2);

        /* 2:30 on 12 March 2023 does not exist; 1:30 on 5 November comes twice */
        NSDate *spring = at(2023, 3, 12, 0, 0, 0), *autumn = at(2023, 11, 5, 0, 0, 0);
        CHECK(is([cal dateBySettingHour:2 minute:30 second:0 ofDate:spring options:next], 2023, 3, 12, 3, 0, 0));
        CHECK(is([cal dateBySettingHour:2 minute:30 second:0 ofDate:spring options:NSCalendarMatchNextTimePreservingSmallerUnits], 2023, 3, 12, 3, 30, 0));
        CHECK(is([cal dateBySettingHour:2 minute:30 second:0 ofDate:spring options:NSCalendarMatchPreviousTimePreservingSmallerUnits], 2023, 3, 12, 1, 30, 0));
        CHECK(![cal dateBySettingHour:2 minute:30 second:0 ofDate:spring options:NSCalendarMatchStrictly]);
        NSDate *first = [cal dateBySettingHour:1 minute:30 second:0 ofDate:autumn options:next];
        NSDate *last = [cal dateBySettingHour:1 minute:30 second:0 ofDate:autumn options:next | NSCalendarMatchLast];
        CHECK([first timeIntervalSinceDate:autumn] == 5400 && [last timeIntervalSinceDate:first] == 3600);

        /* comparing, today and the weekend */
        CHECK([cal compareDate:at(2024, 1, 10, 9, 0, 0) toDate:at(2024, 1, 10, 23, 0, 0) toUnitGranularity:NSCalendarUnitDay] == NSOrderedSame);
        CHECK([cal isDate:at(2024, 1, 10, 9, 0, 0) equalToDate:at(2024, 1, 31, 23, 0, 0) toUnitGranularity:NSCalendarUnitMonth]);
        NSDate *now = [NSDate date];
        CHECK([cal isDateInTomorrow:[cal dateByAddingUnit:NSCalendarUnitDay value:1 toDate:now options:0]] && ![cal isDateInTomorrow:now]);
        CHECK([cal isDateInWeekend:at(2024, 1, 13, 9, 0, 0)] && ![cal isDateInWeekend:at(2024, 1, 12, 9, 0, 0)]);
        CHECK([cal nextWeekendStartDate:&start interval:&length options:0 afterDate:at(2024, 1, 13, 9, 0, 0)] && is(start, 2024, 1, 20, 0, 0, 0) && length == 172800);
        cal.locale = [NSLocale localeWithLocaleIdentifier:@"ar_EG"];
        CHECK([cal isDateInWeekend:at(2024, 1, 12, 9, 0, 0)] && cal.firstWeekday == 7);
        cal.locale = [NSLocale localeWithLocaleIdentifier:@"en_US"];
        CHECK(cal.monthSymbols.count == 12 && [cal.weekdaySymbols[0] isEqualToString:@"Sunday"] && [cal.AMSymbol isEqualToString:@"AM"]);

        NSDictionary *names = NSTimeZone.abbreviationDictionary;
        CHECK([names[@"MSK"] isEqualToString:@"Europe/Moscow"] && NSTimeZone.timeZoneDataVersion);
        NSTimeZone *paris = [NSTimeZone timeZoneWithName:@"Europe/Paris"], *own = [NSTimeZone timeZoneWithName:@"My/Zone" data:paris.data];
        CHECK([own.name isEqualToString:@"My/Zone"] && [own secondsFromGMTForDate:spring] == 3600);
        NSTimeZone *fixed = [NSTimeZone timeZoneForSecondsFromGMT:-12600];
        CHECK([NSTimeZone timeZoneWithName:@"Fixed" data:fixed.data].secondsFromGMT == -12600);
    }
    puts("calendar_search ok");
    return 0;
}
