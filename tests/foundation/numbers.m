// Decimal numbers and how they round and fail, number formats old and new,
// copies of a formatter, reading numbers, scanners and date intervals.
#import <Foundation/Foundation.h>
#include <limits.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, b) do { id a_ = (a), b_ = (b); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)

static NSDecimalNumber *N(NSString *s) { return [NSDecimalNumber decimalNumberWithString:s]; }

static void decimals(void) {
    NSDecimalNumberHandler *cents = [NSDecimalNumberHandler decimalNumberHandlerWithRoundingMode:NSRoundBankers scale:2 raiseOnExactness:NO
                                                                                 raiseOnOverflow:NO raiseOnUnderflow:NO raiseOnDivideByZero:NO];
    SAME([N(@"1.125") decimalNumberByRoundingAccordingToBehavior:cents].stringValue, @"1.12");
    SAME([N(@"1.135") decimalNumberByRoundingAccordingToBehavior:cents].stringValue, @"1.14");
    SAME([N(@"10") decimalNumberByDividingBy:N(@"3") withBehavior:cents].stringValue, @"3.33");
    SAME([N(@"1.05") decimalNumberByMultiplyingBy:N(@"1.05") withBehavior:cents].stringValue, @"1.1");
    SAME([N(@"1.5") decimalNumberByMultiplyingByPowerOf10:3].stringValue, @"1500");
    SAME([N(@"1") decimalNumberByDividingBy:N(@"0") withBehavior:cents], NSDecimalNumber.notANumber);
    RAISES(NSDecimalNumberDivideByZeroException, [N(@"1") decimalNumberByDividingBy:N(@"0")]);
    RAISES(NSDecimalNumberOverflowException, [NSDecimalNumber.maximumDecimalNumber decimalNumberByMultiplyingBy:N(@"10")]);
    NSDecimalNumberHandler *exact = [[NSDecimalNumberHandler alloc] initWithRoundingMode:NSRoundPlain scale:NSDecimalNoScale raiseOnExactness:YES
                                                                         raiseOnOverflow:YES raiseOnUnderflow:YES raiseOnDivideByZero:YES];
    RAISES(NSDecimalNumberExactnessException, [N(@"1") decimalNumberByDividingBy:N(@"3") withBehavior:exact]);
    RAISES(nil, [N(@"1") decimalNumberByDividingBy:N(@"8") withBehavior:exact]);
    RAISES(nil, [N(@"0.1") decimalNumberByAdding:N(@"1e20") withBehavior:exact]);
    RAISES(NSDecimalNumberExactnessException, [N(@"1e-60") decimalNumberByAdding:N(@"1e20") withBehavior:exact]);
    NSDecimalNumberHandler *down = [NSDecimalNumberHandler decimalNumberHandlerWithRoundingMode:NSRoundDown scale:0 raiseOnExactness:NO
                                                                                raiseOnOverflow:NO raiseOnUnderflow:NO raiseOnDivideByZero:NO];
    SAME([N(@"-1.5") decimalNumberByRoundingAccordingToBehavior:down].stringValue, @"-2");
    NSDecimalNumber.defaultBehavior = down;
    SAME([N(@"7") decimalNumberByDividingBy:N(@"2")].stringValue, @"3");
    NSDecimalNumber.defaultBehavior = NSDecimalNumberHandler.defaultDecimalNumberHandler;

    CHECK(N(@"9007199254740993").longLongValue == 9007199254740993LL);
    CHECK(N(@"-9223372036854775807.9").longLongValue == -9223372036854775807LL);
    CHECK(N(@"18446744073709551615").unsignedLongLongValue == 18446744073709551615ULL);
    CHECK(N(@"1e3").intValue == 1000 && N(@"0.9").intValue == 0);
    NSLocale *german = [NSLocale localeWithLocaleIdentifier:@"de_DE"];
    SAME([NSDecimalNumber decimalNumberWithString:@"1,5" locale:german].stringValue, @"1.5");
    SAME([N(@"1.5") descriptionWithLocale:german], @"1,5");
    SAME([@1.5 descriptionWithLocale:german], @"1,5");
    SAME([NSDecimalNumber decimalNumberWithDecimal:@(9007199254740993LL).decimalValue].stringValue, @"9007199254740993");
}

static NSNumberFormatter *made(NSNumberFormatterStyle style, NSString *locale) {
    NSNumberFormatter *f = [NSNumberFormatter new];
    f.locale = [NSLocale localeWithLocaleIdentifier:locale];
    f.numberStyle = style;
    return f;
}
static NSString *with(NSString *format, NSNumber *n) {
    NSNumberFormatter *f = made(NSNumberFormatterNoStyle, @"en_US");
    f.positiveFormat = format;
    return [f stringFromNumber:n];
}
static void formats(void) {
    SAME(with(@"#,##0.00", @1234567.891), @"1,234,567.89");
    SAME(with(@"#,##,##0", @123456789), @"12,34,56,789");
    SAME(with(@"0000.0", @3.14159), @"0003.1");
    SAME(with(@"#.##", @0.5), @".5");
    SAME(with(@"0.0%", @0.125), @"12.5%");
    SAME(with(@"0‰", @0.125), @"125‰");
    SAME(with(@"0 'o''clock'", @3), @"3 o'clock");
    SAME(with(@"0.05", @1.23), @"1.25");
    SAME(with(@"@@#", @1234.5), @"1230");
    SAME(with(@"0.00E00", @12345), @"1.23E04");
    SAME(with(@"0.0E+0", @0.00012), @"1.2E-4");
    SAME(with(@"*x#,##0", @42), @"xxx42");
    SAME(with(@"¤#,##0.00", @1.5), @"$1.50");
    SAME(with(@"¤¤ 0", @2), @"USD 2");
    SAME(with(@"0.00", @-2), @"-2.00");

    NSNumberFormatter *f = made(NSNumberFormatterNoStyle, @"en_US");
    [f setFormat:@"#,##0.00;0.00;(#,##0.00)"];
    SAME([f stringFromNumber:@1234.5], @"1,234.50");
    SAME([f stringFromNumber:@0], @"0.00");
    SAME([f stringFromNumber:@-1234.5], @"(1,234.50)");
    SAME([f numberFromString:@"(1,234.50)"], @-1234.5);
    SAME(f.format, @"#,##0.00;0.00;(#,##0.00)");
    [f setFormat:@"0.0;-0.0 below"];
    SAME([f stringFromNumber:@-2], @"-2.0 below");
    [f setFormat:@"#,##0.000"];
    SAME([f stringFromNumber:@-1000], @"-1,000.000");
    SAME([f stringFromNumber:@0], @"0.000");
    CHECK(f.hasThousandSeparators);
    f.thousandSeparator = @"'";
    SAME([f stringFromNumber:@1000], @"1'000.000");
    // a style takes the format's place
    f.thousandSeparator = nil;
    f.numberStyle = NSNumberFormatterPercentStyle;
    SAME([f stringFromNumber:@0.5], @"50%");

    SAME(made(NSNumberFormatterDecimalStyle, @"en_US").positiveFormat, @"#,##0.###");
    SAME(made(NSNumberFormatterCurrencyStyle, @"en_US").positiveFormat, @"¤#,##0.00");
    SAME(made(NSNumberFormatterPercentStyle, @"en_US").negativeFormat, @"-#,##0%");

    f = made(NSNumberFormatterDecimalStyle, @"en_US");
    f.secondaryGroupingSize = 2;
    SAME([f stringFromNumber:@12345678], @"1,23,45,678");
    f.roundingIncrement = @0.25;
    SAME([f stringFromNumber:@1.4], @"1.5");
    f.roundingMode = NSNumberFormatterRoundDown;
    SAME([f stringFromNumber:@-1.4], @"-1.25");
    f = made(NSNumberFormatterDecimalStyle, @"en_US");
    f.minimumGroupingDigits = 2;
    SAME([f stringFromNumber:@1234], @"1234");
    SAME([f stringFromNumber:@12345], @"12,345");
    SAME([f stringFromNumber:@9007199254740993LL], @"9,007,199,254,740,993");
    f = made(NSNumberFormatterCurrencyStyle, @"en_US");
    f.currencyDecimalSeparator = @"·";
    SAME([f stringFromNumber:@1.5], @"$1·50");
    f = made(NSNumberFormatterNoStyle, @"en_US");
    f.formatWidth = 6;
    f.paddingCharacter = @"*";
    f.positivePrefix = @"+";
    f.paddingPosition = NSNumberFormatterPadAfterPrefix;
    SAME([f stringFromNumber:@42], @"+***42");
}

static void copies_and_reading(void) {
    NSNumberFormatter *f = made(NSNumberFormatterDecimalStyle, @"en_US");
    f.minusSign = @"~";
    f.plusSign = @"p";
    f.nilSymbol = @"none";
    f.secondaryGroupingSize = 2;
    f.textAttributesForNegativeValues = @{@"Colour" : @"red"};
    NSNumberFormatter *c = [f copy];
    CHECK(c != f);
    f.minusSign = @"-";
    SAME([c stringFromNumber:@-1234567], @"~12,34,567");
    SAME(c.nilSymbol, @"none");
    SAME(c.plusSign, @"p");
    NSAttributedString *red = [c attributedStringForObjectValue:@-1 withDefaultAttributes:@{@"Size" : @9}];
    SAME(red.string, @"~1");
    SAME([red attributesAtIndex:0 effectiveRange:NULL], (@{@"Colour" : @"red", @"Size" : @9}));
    CHECK([[c attributedStringForObjectValue:@1 withDefaultAttributes:nil] attributesAtIndex:0 effectiveRange:NULL].count == 0);
    SAME([c attributedStringForObjectValue:nil withDefaultAttributes:nil].string, @"none");

    f = made(NSNumberFormatterDecimalStyle, @"en_US");
    f.generatesDecimalNumbers = YES;
    NSNumber *n = [f numberFromString:@"0.1"];
    CHECK([n isKindOfClass:[NSDecimalNumber class]]);
    SAME(n.stringValue, @"0.1");
    SAME([f numberFromString:@"-12,345,678,901,234,567,890.12"].stringValue, @"-12345678901234567890.12");
    f.generatesDecimalNumbers = NO;
    CHECK([f numberFromString:@"9,007,199,254,740,993"].longLongValue == 9007199254740993LL);
    CHECK([made(NSNumberFormatterNoStyle, @"en_US") numberFromString:@"1,234"] == nil);
    NSNumberFormatter *percent = made(NSNumberFormatterPercentStyle, @"en_US");
    percent.generatesDecimalNumbers = YES;
    SAME([percent numberFromString:@"7%"].stringValue, @"0.07");

    NSRange r = NSMakeRange(2, 8);
    id value = nil;
    NSError *error = nil;
    CHECK([f getObjectValue:&value forString:@"= 1,250 kg" range:&r error:&error]);
    SAME(value, @1250);
    CHECK(NSEqualRanges(r, NSMakeRange(2, 5)));
    CHECK(![f getObjectValue:&value forString:@"12 kg" range:NULL error:&error] && error.code == NSFormattingError);

    NSString *out = @"kept", *why = nil;
    CHECK([f isPartialStringValid:@"12a" newEditingString:&out errorDescription:&why]);
    f.partialStringValidationEnabled = YES;
    CHECK([f isPartialStringValid:@"-1,2." newEditingString:&out errorDescription:&why]);
    CHECK(![f isPartialStringValid:@"12a" newEditingString:&out errorDescription:&why] && out == nil && why.length);
}

static void the_rest(void) {
    double d = 0;
    float half = 0;
    CHECK([[NSScanner scannerWithString:@"0x1.8p3 x"] scanHexDouble:&d] && d == 12);
    NSScanner *s = [NSScanner scannerWithString:@"ff z"];
    CHECK([s scanHexFloat:&half] && half == 255 && s.scanLocation == 2);
    CHECK(![[NSScanner scannerWithString:@"zz"] scanHexDouble:&d]);
    NSDecimal dec;
    CHECK([[NSScanner scannerWithString:@"1234567890.123456789012345"] scanDecimal:&dec]);
    SAME(NSDecimalString(&dec, nil), @"1234567890.123456789012345");
    s = [NSScanner scannerWithString:@"1,5"];
    s.locale = [NSLocale localeWithLocaleIdentifier:@"de_DE"];
    CHECK([s scanDouble:&d] && d == 1.5 && s.atEnd);

    NSDate *start = [NSDate dateWithTimeIntervalSinceReferenceDate:0];
    NSDateInterval *a = [[NSDateInterval alloc] initWithStartDate:start duration:100];
    NSDateInterval *b = [[NSDateInterval alloc] initWithStartDate:[start dateByAddingTimeInterval:60] endDate:[start dateByAddingTimeInterval:200]];
    CHECK([a intersectsDateInterval:b] && [a intersectionWithDateInterval:b].duration == 40);
    CHECK([a containsDate:a.endDate] && ![a containsDate:b.endDate] && [a compare:b] == NSOrderedAscending);
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:a requiringSecureCoding:YES error:NULL];
    SAME([NSKeyedUnarchiver unarchivedObjectOfClass:[NSDateInterval class] fromData:archive error:NULL], a);
    RAISES(NSInvalidArgumentException, [[NSDateInterval alloc] initWithStartDate:start duration:-1]);
    id spans = [NSClassFromString(@"NSDateIntervalFormatter") new];
    [spans setValue:[NSTimeZone timeZoneWithName:@"GMT"] forKey:@"timeZone"];
    [spans setValue:[NSLocale localeWithLocaleIdentifier:@"en_US"] forKey:@"locale"];
    [spans setValue:@1 forKey:@"dateStyle"];
    SAME([spans stringForObjectValue:[[NSDateInterval alloc] initWithStartDate:start duration:86400]], @"1/1/01\u2009–\u20091/2/01");
}

static id again(id list, NSPropertyListFormat format) {
    NSData *d = [NSPropertyListSerialization dataWithPropertyList:list format:format options:0 error:NULL];
    return [NSPropertyListSerialization propertyListWithData:d options:0 format:NULL error:NULL];
}
static void large(void) {
    NSNumber *most = @(ULLONG_MAX), *one = [NSNumber numberWithChar:1];
    SAME(most.stringValue, @"18446744073709551615");
    CHECK(most.unsignedLongLongValue == ULLONG_MAX && most.longLongValue == -1 && *most.objCType == 'Q');
    CHECK(most.doubleValue == 18446744073709551616.0);
    CHECK([most compare:@-1] == NSOrderedDescending && [@1 compare:most] == NSOrderedAscending && ![most isEqual:@-1]);
    CHECK([most isEqual:[NSNumber numberWithUnsignedLong:ULONG_MAX]] && [most compare:@(ULLONG_MAX - 1)] == NSOrderedDescending);
    CHECK(*@(7ULL).objCType == 'q' && [@(7ULL) isEqual:@7]);
    SAME(([NSString stringWithFormat:@"%@", most]), @"18446744073709551615");
    NSArray *list = @[ most, @(LLONG_MIN), one, @YES ];
    for (NSNumber *format in @[ @(NSPropertyListXMLFormat_v1_0), @(NSPropertyListBinaryFormat_v1_0) ]) {
        NSArray *back = again(list, format.unsignedIntegerValue);
        SAME(back, list);
        SAME([back[0] stringValue], @"18446744073709551615");
        CHECK(back[2] != (id)kCFBooleanTrue && back[3] == (id)kCFBooleanTrue);
    }
    NSString *json = @"[1234567890123456789,18446744073709551615,-9223372036854775808,18446744073709551616]";
    NSArray *read = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    CHECK([read[0] longLongValue] == 1234567890123456789LL);
    SAME(read[1], most);
    CHECK([read[2] longLongValue] == LLONG_MIN && [read[3] doubleValue] == 18446744073709551616.0);
    NSData *written = [NSJSONSerialization dataWithJSONObject:@[ most ] options:0 error:NULL];
    SAME([[NSString alloc] initWithData:written encoding:NSUTF8StringEncoding], @"[18446744073709551615]");
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:most requiringSecureCoding:YES error:NULL];
    SAME([NSKeyedUnarchiver unarchivedObjectOfClass:[NSNumber class] fromData:archive error:NULL], most);
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        decimals();
        formats();
        copies_and_reading();
        the_rest();
        large();
    }
    if (failures) return 1;
    printf("numbers: ok\n");
    return 0;
}
