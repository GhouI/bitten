// What a data detector finds beyond links, and text checking results of every kind.
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)

static NSTextCheckingResult *first(NSString *s, NSTextCheckingTypes types) {
    return [[NSDataDetector dataDetectorWithTypes:types error:NULL] firstMatchInString:s options:0 range:NSMakeRange(0, s.length)];
}

int main(void) {
    @autoreleasepool {
        NSString *s = @"Write to 1 Infinite Loop, Cupertino, CA 95014, USA today.";
        NSTextCheckingResult *r = first(s, NSTextCheckingTypeAddress);
        CHECK(r.resultType == NSTextCheckingTypeAddress);
        SAME([s substringWithRange:r.range], @"1 Infinite Loop, Cupertino, CA 95014, USA");
        SAME(r.addressComponents, @{NSTextCheckingStreetKey : @"1 Infinite Loop", NSTextCheckingCityKey : @"Cupertino",
                                    NSTextCheckingStateKey : @"CA", NSTextCheckingZIPKey : @"95014", NSTextCheckingCountryKey : @"USA"});
        r = first(@"350 Fifth Ave Suite 3300\nNew York, NY 10118-3300", NSTextCheckingTypeAddress);
        SAME(r.addressComponents[NSTextCheckingStreetKey], @"350 Fifth Ave Suite 3300");
        SAME(r.addressComponents[NSTextCheckingCityKey], @"New York");
        SAME(r.addressComponents[NSTextCheckingZIPKey], @"10118-3300");
        r = first(@"221B Baker Street, London NW1 6XE", NSTextCheckingTypeAddress);
        SAME(r.addressComponents, @{NSTextCheckingStreetKey : @"221B Baker Street", NSTextCheckingCityKey : @"London",
                                    NSTextCheckingZIPKey : @"NW1 6XE"});
        SAME(first(@"He walked 3 miles down Main Street, whistling.", NSTextCheckingTypeAddress), nil);
        SAME(first(s, NSTextCheckingTypeLink), nil);

        r = first(@"Arriving on United 1234 at noon", NSTextCheckingTypeTransitInformation);
        CHECK(r.resultType == NSTextCheckingTypeTransitInformation);
        SAME(r.components, @{NSTextCheckingAirlineKey : @"United", NSTextCheckingFlightKey : @"1234"});
        SAME(r.addressComponents, nil);
        SAME(first(@"flight BA 117 is late", NSTextCheckingTypeTransitInformation).components,
             @{NSTextCheckingAirlineKey : @"British Airways", NSTextCheckingFlightKey : @"117"});
        SAME(first(@"the year 1984", NSTextCheckingTypeTransitInformation), nil);

        // results a program makes itself
        NSRange range = NSMakeRange(2, 3);
        r = [NSTextCheckingResult correctionCheckingResultWithRange:range replacementString:@"the" alternativeStrings:@[ @"tea" ]];
        CHECK(r.resultType == NSTextCheckingTypeCorrection);
        SAME(r.replacementString, @"the");
        SAME(r.alternativeStrings, @[ @"tea" ]);
        r = [r resultByAdjustingRangesWithOffset:4];
        CHECK(r.range.location == 6 && r.range.length == 3 && r.resultType == NSTextCheckingTypeCorrection);
        SAME(r.alternativeStrings, @[ @"tea" ]);
        CHECK([NSTextCheckingResult spellCheckingResultWithRange:range].resultType == NSTextCheckingTypeSpelling);
        SAME([NSTextCheckingResult quoteCheckingResultWithRange:range replacementString:@"\u201c"].replacementString, @"\u201c");
        CHECK([NSTextCheckingResult dashCheckingResultWithRange:range replacementString:@"-"].resultType == NSTextCheckingTypeDash);
        CHECK([NSTextCheckingResult replacementCheckingResultWithRange:range replacementString:@"x"].resultType == NSTextCheckingTypeReplacement);
        NSOrthography *o = [NSOrthography defaultOrthographyForLanguage:@"en"];
        SAME([NSTextCheckingResult orthographyCheckingResultWithRange:range orthography:o].orthography, o);
        SAME([NSTextCheckingResult grammarCheckingResultWithRange:range details:@[ @{@"a" : @1} ]].grammarDetails, @[ @{@"a" : @1} ]);
        NSTimeZone *zone = [NSTimeZone timeZoneWithName:@"Europe/Paris"];
        r = [NSTextCheckingResult dateCheckingResultWithRange:range date:[NSDate dateWithTimeIntervalSince1970:5] timeZone:zone duration:60];
        SAME(r.timeZone, zone);
        CHECK(r.duration == 60 && r.date.timeIntervalSince1970 == 5);
        if (!failures) printf("detected_text ok\n");
    }
    return failures != 0;
}
