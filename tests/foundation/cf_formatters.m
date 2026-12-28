// CoreFoundation's formatters, time zones and locale values, en_US and de_DE.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
#define EQ(a, b) do { NSString *a_ = (__bridge NSString *)(a), *b_ = (b); if (![a_ isEqual:b_]) { printf("FAIL %s:%d: \"%s\" != \"%s\"\n", __FILE__, __LINE__, a_.UTF8String, b_.UTF8String); exit(1); } } while (0)

typedef const void *Ref;
Ref CFNumberFormatterCreate(CFAllocatorRef, CFLocaleRef, CFIndex), CFDateFormatterCreate(CFAllocatorRef, CFLocaleRef, CFIndex, CFIndex);
CFStringRef CFNumberFormatterCreateStringWithValue(CFAllocatorRef, Ref, CFNumberType, const void *);
CFStringRef CFNumberFormatterGetFormat(Ref), CFDateFormatterGetFormat(Ref), CFTimeZoneGetName(Ref);
CFNumberRef CFNumberFormatterCreateNumberFromString(CFAllocatorRef, Ref, CFStringRef, CFRange *, CFOptionFlags);
void CFNumberFormatterSetProperty(Ref, CFStringRef, CFTypeRef), CFDateFormatterSetFormat(Ref, CFStringRef);
void CFDateFormatterSetProperty(Ref, CFStringRef, CFTypeRef);
CFTypeRef CFNumberFormatterCopyProperty(Ref, CFStringRef), CFDateFormatterCopyProperty(Ref, CFStringRef);
CFStringRef CFDateFormatterCreateStringWithAbsoluteTime(CFAllocatorRef, Ref, CFAbsoluteTime);
Ref CFTimeZoneCreateWithName(CFAllocatorRef, CFStringRef, Boolean), CFCalendarCopyCurrent(void);
CFTimeInterval CFTimeZoneGetSecondsFromGMT(Ref, CFAbsoluteTime);
CFIndex CFCalendarGetFirstWeekday(Ref);
CFTypeRef CFLocaleGetValue(CFLocaleRef, CFStringRef);
CFTypeID CFGetTypeID(CFTypeRef), CFDateFormatterGetTypeID(void), CFNumberFormatterGetTypeID(void);
void CFNumberFormatterSetFormat(Ref, CFStringRef);
CFDateRef CFDateFormatterCreateDateFromString(CFAllocatorRef, Ref, CFStringRef, CFRange *);
extern const CFStringRef kCFNumberFormatterPerMillSymbol, kCFNumberFormatterMaxFractionDigits, kCFNumberFormatterGroupingSeparator,
    kCFNumberFormatterInfinitySymbol, kCFDateFormatterTimeZone, kCFDateFormatterMonthSymbols, kCFDateFormatterAMSymbol,
    kCFLocaleDecimalSeparator, kCFLocaleGroupingSeparator, kCFLocaleMeasurementSystem;

int main(void) {
    CFLocaleRef us = CFLocaleCreate(NULL, (__bridge CFStringRef)@"en_US"), de = CFLocaleCreate(NULL, (__bridge CFStringRef)@"de_DE");
    double v = 1234567.891;
    Ref n = CFNumberFormatterCreate(NULL, us, 1);
    EQ(CFNumberFormatterCreateStringWithValue(NULL, n, kCFNumberDoubleType, &v), @"1,234,567.891");
    EQ(CFNumberFormatterGetFormat(n), @"#,##0.###");
    CFNumberFormatterSetProperty(n, kCFNumberFormatterMaxFractionDigits, (__bridge CFTypeRef)@1);
    EQ(CFNumberFormatterCreateStringWithValue(NULL, n, kCFNumberDoubleType, &v), @"1,234,567.9");
    EQ(CFNumberFormatterCopyProperty(n, kCFNumberFormatterGroupingSeparator), @",");
    EQ(CFNumberFormatterCopyProperty(n, kCFNumberFormatterInfinitySymbol), @"∞");
    CHECK([(__bridge NSNumber *)CFNumberFormatterCreateNumberFromString(NULL, n, (__bridge CFStringRef)@"2,500.5", NULL, 0) doubleValue] == 2500.5);
    EQ(CFNumberFormatterCreateStringWithValue(NULL, CFNumberFormatterCreate(NULL, de, 1), kCFNumberDoubleType, &v), @"1.234.567,891");

    EQ(CFLocaleGetValue(us, kCFLocaleDecimalSeparator), @".");
    EQ(CFLocaleGetValue(de, kCFLocaleDecimalSeparator), @",");
    EQ(CFLocaleGetValue(de, kCFLocaleGroupingSeparator), @".");
    EQ(CFLocaleGetValue(us, kCFLocaleMeasurementSystem), @"U.S.");
    EQ(CFLocaleGetValue(de, kCFLocaleMeasurementSystem), @"Metric");

    Ref zone = CFTimeZoneCreateWithName(NULL, (__bridge CFStringRef)@"Europe/Berlin", false);
    CFAbsoluteTime when = 1772719629 - kCFAbsoluteTimeIntervalSince1970; /* 2026-03-05 14:07:09 UTC */
    EQ(CFTimeZoneGetName(zone), @"Europe/Berlin");
    CHECK(CFTimeZoneGetSecondsFromGMT(zone, when) == 3600);
    CHECK(!CFTimeZoneCreateWithName(NULL, (__bridge CFStringRef)@"Nowhere/Land", false));
    Ref d = CFDateFormatterCreate(NULL, us, 1, 0);
    CFDateFormatterSetProperty(d, kCFDateFormatterTimeZone, zone);
    EQ(CFDateFormatterCreateStringWithAbsoluteTime(NULL, d, when), @"3/5/26");
    EQ(CFDateFormatterGetFormat(d), @"M/d/yy");
    CFDateFormatterSetFormat(d, (__bridge CFStringRef)@"yyyy-MM-dd HH:mm");
    EQ(CFDateFormatterCreateStringWithAbsoluteTime(NULL, d, when), @"2026-03-05 15:07");
    CHECK(CFGetTypeID(d) == CFDateFormatterGetTypeID() && CFGetTypeID(n) == CFNumberFormatterGetTypeID());
    CHECK(CFGetTypeID(d) != CFGetTypeID(n));
    CFRange range = {1, 6};
    CHECK([(__bridge NSNumber *)CFNumberFormatterCreateNumberFromString(NULL, n, (__bridge CFStringRef)@"x12 kg", &(CFRange){1, 5}, 0) intValue] == 12);
    CHECK(CFNumberFormatterCreateNumberFromString(NULL, n, (__bridge CFStringRef)@"x12.5kg", &range, 0) && range.location == 1 && range.length == 4);
    range = (CFRange){0, 3};
    CHECK(!CFNumberFormatterCreateNumberFromString(NULL, n, (__bridge CFStringRef)@"abc", &range, 0));
    CFDateFormatterSetFormat(d, (__bridge CFStringRef)@"yyyy-MM-dd");
    range = (CFRange){0, 14};
    CHECK(CFDateFormatterCreateDateFromString(NULL, d, (__bridge CFStringRef)@"2026-03-05 and", &range) && range.length == 10);
    CFNumberFormatterSetFormat(n, (__bridge CFStringRef)@"0000.00");
    v = 12;
    EQ(CFNumberFormatterCreateStringWithValue(NULL, n, kCFNumberDoubleType, &v), @"0012.00");
    CFNumberFormatterSetFormat(n, (__bridge CFStringRef)@"#,##0.# kg");
    v = -4321.25;
    EQ(CFNumberFormatterCreateStringWithValue(NULL, n, kCFNumberDoubleType, &v), @"-4,321.2 kg");
    CFNumberFormatterSetFormat(n, (__bridge CFStringRef)@"#%");
    v = 0.5;
    EQ(CFNumberFormatterCreateStringWithValue(NULL, n, kCFNumberDoubleType, &v), @"50%");
    CFNumberFormatterSetFormat(n, (__bridge CFStringRef)@"0.00;(0.00)");
    EQ(CFNumberFormatterCreateStringWithValue(NULL, n, kCFNumberDoubleType, &v), @"0.50");
    v = -1.5;
    EQ(CFNumberFormatterCreateStringWithValue(NULL, n, kCFNumberDoubleType, &v), @"(1.50)");
    CFNumberFormatterSetProperty(n, kCFNumberFormatterPerMillSymbol, (__bridge CFTypeRef)@"o/oo");
    CFDateFormatterSetProperty(d, kCFDateFormatterMonthSymbols, (__bridge CFTypeRef)[@"a b M d e f g h i j k l" componentsSeparatedByString:@" "]);
    CFDateFormatterSetFormat(d, (__bridge CFStringRef)@"MMMM");
    EQ(CFDateFormatterCreateStringWithAbsoluteTime(NULL, d, when), @"M");
    CFDateFormatterSetProperty(d, kCFDateFormatterMonthSymbols, NULL);
    NSArray *months = (__bridge_transfer NSArray *)CFDateFormatterCopyProperty(d, kCFDateFormatterMonthSymbols);
    CHECK(months.count == 12 && [months[2] isEqual:@"March"]);
    EQ(CFDateFormatterCopyProperty(d, kCFDateFormatterAMSymbol), @"AM");
    CFIndex first = CFCalendarGetFirstWeekday(CFCalendarCopyCurrent());
    CHECK(first >= 1 && first <= 7);

    NSError *error = nil;
    NSURL *here = [NSURL fileURLWithPath:@"/tmp"];
    CHECK([NSURL URLByResolvingAliasFileAtURL:here options:0 error:&error].isFileURL);
    CHECK(![NSURL URLByResolvingAliasFileAtURL:[NSURL fileURLWithPath:@"/no/such"] options:0 error:&error] && error);
    puts("cf formatters ok");
    return 0;
}
