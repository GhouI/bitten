/* CoreFoundation's number and date formatters, time zones and calendar,
 * which are Foundation's own objects: programs written against the C calls
 * get the same text as those that use NSNumberFormatter and NSDateFormatter. */
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

typedef const void *CFFormatterRef, *CFZoneRef, *CFCalRef;

/* A property's key names the formatter's own property. */
#define NUMBER_KEY(name, property) const CFStringRef kCFNumberFormatter##name = (__bridge CFStringRef)@#property
#define DATE_KEY(name, property) const CFStringRef kCFDateFormatter##name = (__bridge CFStringRef)@#property
NUMBER_KEY(CurrencyCode, currencyCode);
NUMBER_KEY(DecimalSeparator, decimalSeparator);
NUMBER_KEY(CurrencyDecimalSeparator, currencyDecimalSeparator);
NUMBER_KEY(AlwaysShowDecimalSeparator, alwaysShowsDecimalSeparator);
NUMBER_KEY(GroupingSeparator, groupingSeparator);
NUMBER_KEY(CurrencyGroupingSeparator, currencyGroupingSeparator);
NUMBER_KEY(UseGroupingSeparator, usesGroupingSeparator);
NUMBER_KEY(PercentSymbol, percentSymbol);
NUMBER_KEY(PerMillSymbol, perMillSymbol);
NUMBER_KEY(ZeroSymbol, zeroSymbol);
NUMBER_KEY(NaNSymbol, notANumberSymbol);
NUMBER_KEY(InfinitySymbol, infinitySymbol);
NUMBER_KEY(MinusSign, minusSign);
NUMBER_KEY(PlusSign, plusSign);
NUMBER_KEY(CurrencySymbol, currencySymbol);
NUMBER_KEY(InternationalCurrencySymbol, internationalCurrencySymbol);
NUMBER_KEY(ExponentSymbol, exponentSymbol);
NUMBER_KEY(MinIntegerDigits, minimumIntegerDigits);
NUMBER_KEY(MaxIntegerDigits, maximumIntegerDigits);
NUMBER_KEY(MinFractionDigits, minimumFractionDigits);
NUMBER_KEY(MaxFractionDigits, maximumFractionDigits);
NUMBER_KEY(MinSignificantDigits, minimumSignificantDigits);
NUMBER_KEY(MaxSignificantDigits, maximumSignificantDigits);
NUMBER_KEY(UseSignificantDigits, usesSignificantDigits);
NUMBER_KEY(GroupingSize, groupingSize);
NUMBER_KEY(SecondaryGroupingSize, secondaryGroupingSize);
NUMBER_KEY(RoundingMode, roundingMode);
NUMBER_KEY(RoundingIncrement, roundingIncrement);
NUMBER_KEY(FormatWidth, formatWidth);
NUMBER_KEY(PaddingCharacter, paddingCharacter);
NUMBER_KEY(Multiplier, multiplier);
NUMBER_KEY(PositivePrefix, positivePrefix);
NUMBER_KEY(PositiveSuffix, positiveSuffix);
NUMBER_KEY(NegativePrefix, negativePrefix);
NUMBER_KEY(NegativeSuffix, negativeSuffix);
NUMBER_KEY(IsLenient, lenient);
DATE_KEY(IsLenient, lenient);
DATE_KEY(TimeZone, timeZone);
DATE_KEY(Calendar, calendar);
DATE_KEY(DefaultDate, defaultDate);
DATE_KEY(TwoDigitStartDate, twoDigitStartDate);
DATE_KEY(DefaultFormat, dateFormat);
DATE_KEY(EraSymbols, eraSymbols);
DATE_KEY(LongEraSymbols, longEraSymbols);
DATE_KEY(MonthSymbols, monthSymbols);
DATE_KEY(ShortMonthSymbols, shortMonthSymbols);
DATE_KEY(VeryShortMonthSymbols, veryShortMonthSymbols);
DATE_KEY(StandaloneMonthSymbols, standaloneMonthSymbols);
DATE_KEY(ShortStandaloneMonthSymbols, shortStandaloneMonthSymbols);
DATE_KEY(VeryShortStandaloneMonthSymbols, veryShortStandaloneMonthSymbols);
DATE_KEY(WeekdaySymbols, weekdaySymbols);
DATE_KEY(ShortWeekdaySymbols, shortWeekdaySymbols);
DATE_KEY(VeryShortWeekdaySymbols, veryShortWeekdaySymbols);
DATE_KEY(StandaloneWeekdaySymbols, standaloneWeekdaySymbols);
DATE_KEY(ShortStandaloneWeekdaySymbols, shortStandaloneWeekdaySymbols);
DATE_KEY(VeryShortStandaloneWeekdaySymbols, veryShortStandaloneWeekdaySymbols);
DATE_KEY(QuarterSymbols, quarterSymbols);
DATE_KEY(ShortQuarterSymbols, shortQuarterSymbols);
DATE_KEY(StandaloneQuarterSymbols, standaloneQuarterSymbols);
DATE_KEY(ShortStandaloneQuarterSymbols, shortStandaloneQuarterSymbols);
DATE_KEY(AMSymbol, AMSymbol);
DATE_KEY(PMSymbol, PMSymbol);
DATE_KEY(DoesRelativeDateFormattingKey, doesRelativeDateFormatting);

static const char kept_key;
/* For the calls that return an object the formatter keeps. */
static CFTypeRef keep(id owner, id value) {
    objc_setAssociatedObject(owner, &kept_key, value, OBJC_ASSOCIATION_RETAIN);
    return (__bridge CFTypeRef)value;
}
static CFTypeRef copy_property(id formatter, CFStringRef key) {
    NSString *name = (__bridge NSString *)key;
    if ([name isEqualToString:@"infinitySymbol"]) return CFRetain((__bridge CFTypeRef)@"∞");
    return (__bridge_retained CFTypeRef)[formatter valueForKey:name];
}
static void set_property(id formatter, CFStringRef key, CFTypeRef value) {
    NSString *name = (__bridge NSString *)key;
    if ([name isEqualToString:@"infinitySymbol"]) name = @"positiveInfinitySymbol";
    if ([name isEqualToString:@"perMillSymbol"]) return;     /* no style writes one */
    [formatter setValue:(__bridge id)value forKey:name];
}
/* Reads the longest beginning of the range that is a whole number or date,
 * and tells how much that was; with no range, all of the string. */
static id parse(NSString *s, CFRange *range, id (^read)(NSString *)) {
    if (!range) return read(s);
    if (range->location < 0 || range->length < 0 || (NSUInteger)(range->location + range->length) > s.length) return nil;
    for (CFIndex n = range->length; n > 0; n--) {
        NSString *part = [s substringWithRange:NSMakeRange((NSUInteger)range->location, (NSUInteger)n)];
        id value = [NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[part characterAtIndex:(NSUInteger)n - 1]]
                       ? nil : read(part);
        if (!value) continue;
        range->length = n;
        return value;
    }
    range->length = 0;
    return nil;
}

enum { NUMBER_FORMATTER_TYPE = 200, DATE_FORMATTER_TYPE = 201, TIME_ZONE_TYPE = 202, CALENDAR_TYPE = 203 };
#define TYPE_ID(class, id)                                 \
    @implementation class (BittenCFTypeID)                 \
    - (CFTypeID)_cfTypeID { return id; }                   \
    @end
TYPE_ID(NSNumberFormatter, NUMBER_FORMATTER_TYPE)
TYPE_ID(NSDateFormatter, DATE_FORMATTER_TYPE)
TYPE_ID(NSTimeZone, TIME_ZONE_TYPE)
TYPE_ID(NSCalendar, CALENDAR_TYPE)

/* ---- numbers ---- */

CFFormatterRef CFNumberFormatterCreate(CFAllocatorRef allocator, CFLocaleRef locale, CFIndex style) {
    NSNumberFormatter *f = [[NSNumberFormatter alloc] init];
    f.locale = (__bridge NSLocale *)locale;
    f.numberStyle = (NSNumberFormatterStyle)style;
    return (__bridge_retained CFFormatterRef)f;
}
CFTypeID CFNumberFormatterGetTypeID(void) { return NUMBER_FORMATTER_TYPE; }
CFLocaleRef CFNumberFormatterGetLocale(CFFormatterRef f) {
    return (CFLocaleRef)keep((__bridge id)f, ((__bridge NSNumberFormatter *)f).locale);
}
CFIndex CFNumberFormatterGetStyle(CFFormatterRef f) { return (CFIndex)((__bridge NSNumberFormatter *)f).numberStyle; }
CFStringRef CFNumberFormatterGetFormat(CFFormatterRef formatter) {
    NSNumberFormatter *f = (__bridge NSNumberFormatter *)formatter;
    if (![f.positiveFormat isEqualToString:@"#"]) return (CFStringRef)keep(f, f.positiveFormat);
    NSMutableString *digits = [NSMutableString stringWithString:f.usesGroupingSeparator ? @"#,##0" : @"#0"];
    NSUInteger least = f.minimumFractionDigits, most = f.maximumFractionDigits;
    if (most) [digits appendString:@"."];
    for (NSUInteger i = 0; i < most && i < 40; i++) [digits appendString:i < least ? @"0" : @"#"];
    switch (f.numberStyle) {
    case NSNumberFormatterCurrencyStyle: return (CFStringRef)keep(f, [@"¤" stringByAppendingString:digits]);
    case NSNumberFormatterPercentStyle: return (CFStringRef)keep(f, [digits stringByAppendingString:@"%"]);
    case NSNumberFormatterScientificStyle: return (CFStringRef)keep(f, @"#E0");
    default: return (CFStringRef)keep(f, digits);
    }
}
void CFNumberFormatterSetFormat(CFFormatterRef f, CFStringRef format) {
    ((__bridge NSNumberFormatter *)f).positiveFormat = (__bridge NSString *)format;
}
CFStringRef CFNumberFormatterCreateStringWithNumber(CFAllocatorRef allocator, CFFormatterRef f, CFNumberRef number) {
    return (__bridge_retained CFStringRef)[(__bridge NSNumberFormatter *)f stringFromNumber:(__bridge NSNumber *)number];
}
CFStringRef CFNumberFormatterCreateStringWithValue(CFAllocatorRef allocator, CFFormatterRef f, CFNumberType type,
                                                   const void *value) {
    CFNumberRef number = CFNumberCreate(allocator, type, value);
    if (!number) return NULL;
    CFStringRef s = CFNumberFormatterCreateStringWithNumber(allocator, f, number);
    CFRelease(number);
    return s;
}
CFNumberRef CFNumberFormatterCreateNumberFromString(CFAllocatorRef allocator, CFFormatterRef f, CFStringRef string,
                                                    CFRange *range, CFOptionFlags options) {
    NSNumber *n = parse((__bridge NSString *)string, range, ^id(NSString *s) {
        return [(__bridge NSNumberFormatter *)f numberFromString:s];
    });
    if (n && (options & 1)) n = @(n.longLongValue);       /* kCFNumberFormatterParseIntegersOnly */
    return (__bridge_retained CFNumberRef)n;
}
Boolean CFNumberFormatterGetValueFromString(CFFormatterRef f, CFStringRef string, CFRange *range, CFNumberType type,
                                            void *value) {
    CFNumberRef number = CFNumberFormatterCreateNumberFromString(NULL, f, string, range, 0);
    if (!number) return false;
    Boolean ok = CFNumberGetValue(number, type, value);
    CFRelease(number);
    return ok;
}
void CFNumberFormatterSetProperty(CFFormatterRef f, CFStringRef key, CFTypeRef value) {
    set_property((__bridge id)f, key, value);
}
CFTypeRef CFNumberFormatterCopyProperty(CFFormatterRef f, CFStringRef key) {
    return copy_property((__bridge id)f, key);
}

/* ---- dates ---- */

CFFormatterRef CFDateFormatterCreate(CFAllocatorRef allocator, CFLocaleRef locale, CFIndex date_style, CFIndex time_style) {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.locale = (__bridge NSLocale *)locale;
    f.dateStyle = (NSDateFormatterStyle)date_style;
    f.timeStyle = (NSDateFormatterStyle)time_style;
    return (__bridge_retained CFFormatterRef)f;
}
CFTypeID CFDateFormatterGetTypeID(void) { return DATE_FORMATTER_TYPE; }
CFLocaleRef CFDateFormatterGetLocale(CFFormatterRef f) {
    return (CFLocaleRef)keep((__bridge id)f, ((__bridge NSDateFormatter *)f).locale);
}
CFIndex CFDateFormatterGetDateStyle(CFFormatterRef f) { return (CFIndex)((__bridge NSDateFormatter *)f).dateStyle; }
CFIndex CFDateFormatterGetTimeStyle(CFFormatterRef f) { return (CFIndex)((__bridge NSDateFormatter *)f).timeStyle; }
CFStringRef CFDateFormatterGetFormat(CFFormatterRef f) {
    return (CFStringRef)keep((__bridge id)f, ((__bridge NSDateFormatter *)f).dateFormat);
}
void CFDateFormatterSetFormat(CFFormatterRef f, CFStringRef format) {
    ((__bridge NSDateFormatter *)f).dateFormat = (__bridge NSString *)format;
}
CFStringRef CFDateFormatterCreateStringWithDate(CFAllocatorRef allocator, CFFormatterRef f, CFDateRef date) {
    return (__bridge_retained CFStringRef)[(__bridge NSDateFormatter *)f stringFromDate:(__bridge NSDate *)date];
}
CFStringRef CFDateFormatterCreateStringWithAbsoluteTime(CFAllocatorRef allocator, CFFormatterRef f, CFAbsoluteTime at) {
    NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate:at];
    return (__bridge_retained CFStringRef)[(__bridge NSDateFormatter *)f stringFromDate:date];
}
CFDateRef CFDateFormatterCreateDateFromString(CFAllocatorRef allocator, CFFormatterRef f, CFStringRef string,
                                              CFRange *range) {
    return (__bridge_retained CFDateRef)parse((__bridge NSString *)string, range, ^id(NSString *s) {
        return [(__bridge NSDateFormatter *)f dateFromString:s];
    });
}
Boolean CFDateFormatterGetAbsoluteTimeFromString(CFFormatterRef f, CFStringRef string, CFRange *range,
                                                 CFAbsoluteTime *at) {
    CFDateRef date = CFDateFormatterCreateDateFromString(NULL, f, string, range);
    if (!date) return false;
    if (at) *at = CFDateGetAbsoluteTime(date);
    CFRelease(date);
    return true;
}
CFStringRef CFDateFormatterCreateDateFormatFromTemplate(CFAllocatorRef allocator, CFStringRef template,
                                                        CFOptionFlags options, CFLocaleRef locale) {
    return (__bridge_retained CFStringRef)[NSDateFormatter dateFormatFromTemplate:(__bridge NSString *)template
                                                                          options:options
                                                                           locale:(__bridge NSLocale *)locale];
}
void CFDateFormatterSetProperty(CFFormatterRef f, CFStringRef key, CFTypeRef value) {
    set_property((__bridge id)f, key, value);
}
CFTypeRef CFDateFormatterCopyProperty(CFFormatterRef f, CFStringRef key) {
    return copy_property((__bridge id)f, key);
}

/* ---- time zones and the calendar ---- */

CFTypeID CFTimeZoneGetTypeID(void) { return TIME_ZONE_TYPE; }
CFTypeID CFCalendarGetTypeID(void) { return CALENDAR_TYPE; }
CFZoneRef CFTimeZoneCopySystem(void) { return (__bridge_retained CFZoneRef)NSTimeZone.systemTimeZone; }
CFZoneRef CFTimeZoneCopyDefault(void) { return (__bridge_retained CFZoneRef)NSTimeZone.defaultTimeZone; }
void CFTimeZoneSetDefault(CFZoneRef zone) { if (zone) NSTimeZone.defaultTimeZone = (__bridge NSTimeZone *)zone; }
void CFTimeZoneResetSystem(void) {}
CFZoneRef CFTimeZoneCreateWithName(CFAllocatorRef allocator, CFStringRef name, Boolean try_abbreviation) {
    NSString *s = (__bridge NSString *)name;
    NSTimeZone *zone = [NSTimeZone timeZoneWithName:s];
    if (!zone && try_abbreviation) zone = [NSTimeZone timeZoneWithAbbreviation:s];
    return (__bridge_retained CFZoneRef)zone;
}
CFZoneRef CFTimeZoneCreateWithTimeIntervalFromGMT(CFAllocatorRef allocator, CFTimeInterval seconds) {
    return (__bridge_retained CFZoneRef)[NSTimeZone timeZoneForSecondsFromGMT:(NSInteger)seconds];
}
CFStringRef CFTimeZoneGetName(CFZoneRef zone) {
    return (CFStringRef)keep((__bridge id)zone, ((__bridge NSTimeZone *)zone).name);
}
CFTimeInterval CFTimeZoneGetSecondsFromGMT(CFZoneRef zone, CFAbsoluteTime at) {
    return [(__bridge NSTimeZone *)zone secondsFromGMTForDate:[NSDate dateWithTimeIntervalSinceReferenceDate:at]];
}
Boolean CFTimeZoneIsDaylightSavingTime(CFZoneRef zone, CFAbsoluteTime at) {
    return [(__bridge NSTimeZone *)zone isDaylightSavingTimeForDate:[NSDate dateWithTimeIntervalSinceReferenceDate:at]];
}
CFStringRef CFTimeZoneCopyAbbreviation(CFZoneRef zone, CFAbsoluteTime at) {
    NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate:at];
    return (__bridge_retained CFStringRef)[(__bridge NSTimeZone *)zone abbreviationForDate:date];
}
/* style: standard, short standard, daylight saving, short daylight saving,
 * generic, short generic. */
CFStringRef CFTimeZoneCopyLocalizedName(CFZoneRef zone, CFIndex style, CFLocaleRef locale) {
    static NSString *const formats[] = {@"zzzz", @"z", @"zzzz", @"z", @"vvvv", @"v"};
    if (style < 0 || style > 5) return NULL;
    NSTimeZone *z = (__bridge NSTimeZone *)zone;
    NSDate *date = [NSDate date];
    /* A day when the wanted kind of time is in force, if the zone has one. */
    BOOL daylight = style == 2 || style == 3;
    for (int month = 0; month < 12 && style < 4 && [z isDaylightSavingTimeForDate:date] != daylight; month++)
        date = [date dateByAddingTimeInterval:30 * 86400];
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.locale = (__bridge NSLocale *)locale;
    f.timeZone = z;
    f.dateFormat = formats[style];
    return (__bridge_retained CFStringRef)[f stringFromDate:date];
}

CFCalRef CFCalendarCopyCurrent(void) { return (__bridge_retained CFCalRef)NSCalendar.currentCalendar; }
CFCalRef CFCalendarCreateWithIdentifier(CFAllocatorRef allocator, CFStringRef identifier) {
    return (__bridge_retained CFCalRef)[NSCalendar calendarWithIdentifier:(__bridge NSString *)identifier];
}
CFStringRef CFCalendarGetIdentifier(CFCalRef calendar) {
    return (CFStringRef)keep((__bridge id)calendar, ((__bridge NSCalendar *)calendar).calendarIdentifier);
}
CFIndex CFCalendarGetFirstWeekday(CFCalRef calendar) { return (CFIndex)((__bridge NSCalendar *)calendar).firstWeekday; }
CFIndex CFCalendarGetMinimumDaysInFirstWeek(CFCalRef calendar) {
    return (CFIndex)((__bridge NSCalendar *)calendar).minimumDaysInFirstWeek;
}
