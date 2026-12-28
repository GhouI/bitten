/* NSCalendar identifier constants and ordinalityOfUnit:inUnit:forDate:. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        /* Modern and legacy calendar identifier constants. */
        CHECK([NSCalendarIdentifierGregorian isEqualToString:@"gregorian"]);
        CHECK([NSGregorianCalendar isEqualToString:NSCalendarIdentifierGregorian]);
        CHECK([NSCalendarIdentifierBuddhist isEqualToString:@"buddhist"] && [NSBuddhistCalendar isEqualToString:NSCalendarIdentifierBuddhist]);
        CHECK([NSCalendarIdentifierChinese isEqualToString:@"chinese"] && [NSChineseCalendar isEqualToString:NSCalendarIdentifierChinese]);
        CHECK([NSCalendarIdentifierCoptic isEqualToString:@"coptic"]);
        CHECK([NSCalendarIdentifierEthiopicAmeteMihret isEqualToString:@"ethiopic"]);
        CHECK([NSCalendarIdentifierEthiopicAmeteAlem isEqualToString:@"ethiopic-amete-alem"]);
        CHECK([NSCalendarIdentifierHebrew isEqualToString:@"hebrew"] && [NSHebrewCalendar isEqualToString:NSCalendarIdentifierHebrew]);
        CHECK([NSCalendarIdentifierISO8601 isEqualToString:@"iso8601"] && [NSISO8601Calendar isEqualToString:NSCalendarIdentifierISO8601]);
        CHECK([NSCalendarIdentifierIndian isEqualToString:@"indian"] && [NSIndianCalendar isEqualToString:NSCalendarIdentifierIndian]);
        CHECK([NSCalendarIdentifierIslamic isEqualToString:@"islamic"] && [NSIslamicCalendar isEqualToString:NSCalendarIdentifierIslamic]);
        CHECK([NSCalendarIdentifierIslamicCivil isEqualToString:@"islamic-civil"] && [NSIslamicCivilCalendar isEqualToString:NSCalendarIdentifierIslamicCivil]);
        CHECK([NSCalendarIdentifierJapanese isEqualToString:@"japanese"] && [NSJapaneseCalendar isEqualToString:NSCalendarIdentifierJapanese]);
        CHECK([NSCalendarIdentifierPersian isEqualToString:@"persian"] && [NSPersianCalendar isEqualToString:NSCalendarIdentifierPersian]);
        CHECK([NSCalendarIdentifierRepublicOfChina isEqualToString:@"roc"] && [NSRepublicOfChinaCalendar isEqualToString:NSCalendarIdentifierRepublicOfChina]);
        CHECK([NSCalendarIdentifierIslamicTabular isEqualToString:@"islamic-tbla"]);
        CHECK([NSCalendarIdentifierIslamicUmmAlQura isEqualToString:@"islamic-umalqura"]);

        NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
        CHECK([cal.calendarIdentifier isEqualToString:NSCalendarIdentifierGregorian]);
        CHECK(cal.firstWeekday == 1 && cal.minimumDaysInFirstWeek == 1);

        NSCalendar *iso = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierISO8601];
        CHECK([iso.calendarIdentifier isEqualToString:NSCalendarIdentifierISO8601]);
        CHECK(iso.firstWeekday == 2 && iso.minimumDaysInFirstWeek == 4);

        cal.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];

        /* 2024-03-01 00:00:00 UTC (leap year, Friday). */
        NSDate *leapMar1 = [NSDate dateWithTimeIntervalSince1970:1709251200];
        CHECK([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:leapMar1] == 61);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:leapMar1] == 1);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitQuarter forDate:leapMar1] == 61);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitMonth inUnit:NSCalendarUnitYear forDate:leapMar1] == 3);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitMonth inUnit:NSCalendarUnitQuarter forDate:leapMar1] == 3);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitQuarter inUnit:NSCalendarUnitYear forDate:leapMar1] == 1);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitYear inUnit:NSCalendarUnitEra forDate:leapMar1] == 2024);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitHour inUnit:NSCalendarUnitDay forDate:leapMar1] == 1);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitMinute inUnit:NSCalendarUnitHour forDate:leapMar1] == 1);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitMinute inUnit:NSCalendarUnitDay forDate:leapMar1] == 1);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitSecond inUnit:NSCalendarUnitMinute forDate:leapMar1] == 1);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitSecond inUnit:NSCalendarUnitHour forDate:leapMar1] == 1);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitSecond inUnit:NSCalendarUnitDay forDate:leapMar1] == 1);
        /* Friday: 6th day of Sun-starting week, 5th day of Mon-starting week. */
        CHECK([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitWeekOfYear forDate:leapMar1] == 6);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitWeekday inUnit:NSCalendarUnitWeekOfMonth forDate:leapMar1] == 6);
        iso.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        CHECK([iso ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitWeekOfYear forDate:leapMar1] == 5);

        /* 2023-03-01 23:59:59 UTC (non-leap year). */
        NSDate *nonLeapMar1End = [NSDate dateWithTimeIntervalSince1970:1677715199];
        CHECK([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:nonLeapMar1End] == 60);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitHour inUnit:NSCalendarUnitDay forDate:nonLeapMar1End] == 24);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitMinute inUnit:NSCalendarUnitHour forDate:nonLeapMar1End] == 60);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitMinute inUnit:NSCalendarUnitDay forDate:nonLeapMar1End] == 1440);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitSecond inUnit:NSCalendarUnitMinute forDate:nonLeapMar1End] == 60);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitSecond inUnit:NSCalendarUnitHour forDate:nonLeapMar1End] == 3600);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitSecond inUnit:NSCalendarUnitDay forDate:nonLeapMar1End] == 86400);

        /* 2024-04-01 00:00:00 UTC (Q2 start, Monday). */
        NSDate *q2Start = [NSDate dateWithTimeIntervalSince1970:1711929600];
        CHECK([cal ordinalityOfUnit:NSCalendarUnitQuarter inUnit:NSCalendarUnitYear forDate:q2Start] == 2);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitMonth inUnit:NSCalendarUnitQuarter forDate:q2Start] == 1);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitQuarter forDate:q2Start] == 1);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:q2Start] == 92);

        /* 2024-12-31 23:00:00 UTC: day 366 in UTC, day 1 of 2025 in UTC+2. */
        NSDate *endOfYear = [NSDate dateWithTimeIntervalSince1970:1735686000];
        CHECK([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:endOfYear] == 366);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitWeekOfYear inUnit:NSCalendarUnitYear forDate:endOfYear] == 53);
        cal.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:7200];
        CHECK([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:endOfYear] == 1);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitMonth inUnit:NSCalendarUnitYear forDate:endOfYear] == 1);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitHour inUnit:NSCalendarUnitDay forDate:endOfYear] == 2);

        /* Invalid unit combinations and nil date return NSNotFound. */
        NSDate *nilDate = nil;
        CHECK([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitYear forDate:nilDate] == NSNotFound);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitYear inUnit:NSCalendarUnitDay forDate:leapMar1] == NSNotFound);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitDay forDate:leapMar1] == NSNotFound);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitMonth inUnit:NSCalendarUnitMonth forDate:leapMar1] == NSNotFound);
        CHECK([cal ordinalityOfUnit:NSCalendarUnitWeekOfYear inUnit:NSCalendarUnitWeekOfMonth forDate:leapMar1] == NSNotFound);
        CHECK([cal ordinalityOfUnit:0 inUnit:NSCalendarUnitYear forDate:leapMar1] == NSNotFound);
        CHECK([cal ordinalityOfUnit:(NSCalendarUnitDay | NSCalendarUnitMonth) inUnit:NSCalendarUnitYear forDate:leapMar1] == NSNotFound);
    }
        NSTimeZone *paris = [NSTimeZone timeZoneWithName:@"Europe/Paris"];
        NSDate *summer = [NSDate dateWithTimeIntervalSince1970:1688169600], *winter = [NSDate dateWithTimeIntervalSince1970:1704067200];
        CHECK([paris daylightSavingTimeOffsetForDate:summer] == 3600 && [paris daylightSavingTimeOffsetForDate:winter] == 0);
        CHECK([paris nextDaylightSavingTimeTransitionAfterDate:summer].timeIntervalSince1970 == 1698541200); /* 29 October, 1:00 UTC */
        CHECK(![[NSTimeZone timeZoneForSecondsFromGMT:0] nextDaylightSavingTimeTransitionAfterDate:summer]);
        CHECK([[NSTimeZone knownTimeZoneNames] containsObject:@"Europe/Paris"]);
        CHECK([paris localizedName:NSTimeZoneNameStyleStandard locale:[NSLocale localeWithLocaleIdentifier:@"en_US"]].length);

    puts("calendar ok");
    return 0;
}
