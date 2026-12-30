// Dates in text of several kinds, formats of before Mac OS X 10.4, stretches
// of time by the calendar, and the notification of a new day.
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, b) do { id a_ = (a), b_ = (b); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)

static NSString *words(NSString *text) {
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"y-MM-dd HH:mm:ss";
    return [f stringFromDate:[NSDate dateWithNaturalLanguageString:text]];
}
static NSDate *day(NSInteger from_today, NSInteger hour) {
    NSDateComponents *c = [NSDateComponents new];
    c.day = from_today;
    NSDate *d = [NSCalendar.currentCalendar dateByAddingComponents:c toDate:[NSCalendar.currentCalendar startOfDayForDate:NSDate.now] options:0];
    return [d dateByAddingTimeInterval:hour * 3600];
}

static void dates(void) {
    CHECK(fabs(NSDate.now.timeIntervalSinceNow) < 5);
    NSDate *d = [NSDate dateWithString:@"2001-03-24 10:45:32 +0630"];
    SAME(d.description, @"2001-03-24 04:15:32 +0000");
    SAME([NSDate dateWithString:@"2001-03-24"], nil);
    SAME([NSDate dateWithTimeInterval:60 sinceDate:d].description, @"2001-03-24 04:16:32 +0000");
    NSTimeZone *gmt = [NSTimeZone timeZoneWithName:@"GMT"];
    SAME([d descriptionWithCalendarFormat:@"%A, %B %e %Y at %H:%M %%" timeZone:gmt locale:nil], @"Saturday, March 24 2001 at 04:15 %");
    NSDateFormatter *f = [[NSDateFormatter alloc] initWithDateFormat:@"%m/%d/%y %1H:%M" allowNaturalLanguage:YES];
    f.timeZone = gmt;
    SAME([f stringFromDate:d], @"03/24/01 4:15");
    SAME([f dateFromString:@"03/24/01 4:15"].description, @"2001-03-24 04:15:00 +0000");
    SAME(f.dateFormat, @"%m/%d/%y %1H:%M");
    id value = nil;
    CHECK([f getObjectValue:&value forString:@"tomorrow" errorDescription:NULL]);
    SAME(value, day(1, 12));
    CHECK([[f copy] allowsNaturalLanguage]);
    CHECK(NSDateFormatter.defaultFormatterBehavior == NSDateFormatterBehavior10_4 && [NSDateFormatter new].formatterBehavior == NSDateFormatterBehavior10_4);

    SAME(words(@"March 3, 2024 2:30 pm"), @"2024-03-03 14:30:00");
    SAME(words(@"3rd of Sept 2023"), @"2023-09-03 12:00:00");
    SAME(words(@"due 2024-02-29T08:05:09."), @"2024-02-29 08:05:09");
    SAME(words(@"12/31/99 at midnight"), @"1999-12-31 00:00:00");
    SAME(words(@"2023-02-29"), nil);
    SAME(words(@"nothing to see in version 1.2"), nil);
    SAME([NSDate dateWithNaturalLanguageString:@"see you tomorrow at 5pm"], day(1, 17));
    NSDate *friday = [NSDate dateWithNaturalLanguageString:@"next friday"];
    CHECK([NSCalendar.currentCalendar component:NSCalendarUnitWeekday fromDate:friday] == 6);
    CHECK(friday.timeIntervalSinceNow > 0 && friday.timeIntervalSinceNow < 8 * 86400);
    NSDate *leap = [NSDate dateWithNaturalLanguageString:@"February 29"];
    CHECK([NSCalendar.currentCalendar component:NSCalendarUnitDay fromDate:leap] == 29 && [leap compare:day(0, 0)] != NSOrderedAscending);
    NSString *text = @"From 2024-01-02 to January 5, 2024, www.example.com";
    NSDataDetector *detector = [NSDataDetector dataDetectorWithTypes:NSTextCheckingTypeDate | NSTextCheckingTypeLink error:NULL];
    NSArray<NSTextCheckingResult *> *found = [detector matchesInString:text options:0 range:NSMakeRange(0, text.length)];
    CHECK(found.count == 3);
    SAME([text substringWithRange:found[1].range], @"January 5, 2024");
    CHECK(found[1].resultType == NSTextCheckingTypeDate && found[2].resultType == NSTextCheckingTypeLink);
}

static void stretches(void) {
    NSDateComponentsFormatter *f = [NSDateComponentsFormatter new];
    f.unitsStyle = NSDateComponentsFormatterUnitsStyleFull;
    NSDateComponents *c = [NSDateComponents new];
    c.hour = 1;
    c.minute = 10;
    SAME([f stringFromDateComponents:c], @"1 hour, 10 minutes");
    SAME([f stringForObjectValue:c], @"1 hour, 10 minutes");
    f.allowedUnits = NSCalendarUnitHour | NSCalendarUnitMinute;
    f.collapsesLargestUnit = YES;
    SAME([f stringFromTimeInterval:4200], @"70 minutes");
    SAME([f stringFromTimeInterval:7800], @"2 hours, 10 minutes");
    SAME([NSDateComponentsFormatter localizedStringFromDateComponents:c unitsStyle:NSDateComponentsFormatterUnitsStyleAbbreviated], @"1h 10m");
    f = [NSDateComponentsFormatter new];
    f.unitsStyle = NSDateComponentsFormatterUnitsStyleFull;
    f.allowedUnits = NSCalendarUnitMonth | NSCalendarUnitDay;
    NSCalendar *gregorian = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    gregorian.timeZone = [NSTimeZone timeZoneWithName:@"GMT"];
    f.calendar = gregorian;
    // February has 28 days in 2001
    SAME([f stringFromDate:[NSDate dateWithString:@"2001-02-01 00:00:00 +0000"] toDate:[NSDate dateWithString:@"2001-03-02 00:00:00 +0000"]],
         @"1 month, 1 day");
    f.referenceDate = [NSDate dateWithString:@"2001-02-01 00:00:00 +0000"];
    SAME([f stringFromTimeInterval:28 * 86400], @"1 month");

    NSRelativeDateTimeFormatter *r = [NSRelativeDateTimeFormatter new];
    c = [NSDateComponents new];
    c.day = -3;
    c.hour = -5;
    SAME([r localizedStringFromDateComponents:c], @"3 days ago");
    c = [NSDateComponents new];
    c.day = 1;
    r.dateTimeStyle = NSRelativeDateTimeFormatterStyleNamed;
    SAME([[r copy] localizedStringFromDateComponents:c], @"tomorrow");
}

// A time zone in which midnight is a second or two away.
static void new_day(void) {
    NSTimeZone *before = NSTimeZone.defaultTimeZone;
    long now = time(NULL), east = 86400 - now % 86400 - 2;
    if (east > 43200) east -= 86400;
    NSTimeZone.defaultTimeZone = [NSTimeZone timeZoneForSecondsFromGMT:east];
    __block int told = 0;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:NSCalendarDayChangedNotification object:nil queue:nil
                                                           usingBlock:^(NSNotification *n) { told++; }];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:6];
    while (!told && limit.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.1]];
    CHECK(told == 1 && [NSDate date].timeIntervalSince1970 >= now + 2);
    [NSNotificationCenter.defaultCenter removeObserver:token];
    NSTimeZone.defaultTimeZone = before;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        dates();
        stretches();
        new_day();
        __block int calls = 0;
        [[NSData dataWithBytes:"abc" length:3] enumerateByteRangesUsingBlock:^(const void *b, NSRange r, BOOL *stop) {
            calls += !memcmp(b, "abc", 3) && NSEqualRanges(r, NSMakeRange(0, 3));
        }];
        CHECK(calls == 1);
    }
    if (failures) return 1;
    printf("dates: ok\n");
    return 0;
}
