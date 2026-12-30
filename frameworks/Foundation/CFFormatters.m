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
NUMBER_KEY(DefaultFormat, defaultFormat);
NUMBER_KEY(PaddingPosition, paddingPosition);
NUMBER_KEY(MinGroupingDigits, minimumGroupingDigits);
DATE_KEY(IsLenient, lenient);
DATE_KEY(TimeZone, timeZone);
DATE_KEY(Calendar, calendar);
DATE_KEY(CalendarName, calendarName);
DATE_KEY(GregorianStartDate, gregorianStartDate);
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

CFStringRef CFNumberFormatterGetFormat(CFFormatterRef formatter);
static const char kept_key;
/* For the calls that return an object the formatter keeps. */
static CFTypeRef keep(id owner, id value) {
    objc_setAssociatedObject(owner, &kept_key, value, OBJC_ASSOCIATION_RETAIN);
    return (__bridge CFTypeRef)value;
}
static CFTypeRef copy_property(id formatter, CFStringRef key) {
    NSString *name = (__bridge NSString *)key;
    if ([name isEqualToString:@"infinitySymbol"]) return CFRetain((__bridge CFTypeRef)@"∞");
    if ([name isEqualToString:@"calendarName"]) return (__bridge_retained CFTypeRef)((NSCalendar *)((NSDateFormatter *)formatter).calendar).calendarIdentifier;
    if ([name isEqualToString:@"defaultFormat"]) return CFRetain(CFNumberFormatterGetFormat((__bridge CFFormatterRef)formatter));
    return (__bridge_retained CFTypeRef)[formatter valueForKey:name];
}
static void set_property(id formatter, CFStringRef key, CFTypeRef value) {
    NSString *name = (__bridge NSString *)key;
    if ([name isEqualToString:@"infinitySymbol"]) name = @"positiveInfinitySymbol";
    if ([name isEqualToString:@"perMillSymbol"]) return;     /* no style writes one */
    if ([name isEqualToString:@"calendarName"]) {
        [formatter setCalendar:[NSCalendar calendarWithIdentifier:(__bridge NSString *)value]];
        return;
    }
    if ([name isEqualToString:@"defaultFormat"]) return;     /* only to be read */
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

/* ---- the rest of the calendar ---- */

#define CAL(ref) ((__bridge NSCalendar *)(ref))
#define AT(time) ([NSDate dateWithTimeIntervalSinceReferenceDate:(time)])
void CFCalendarSetFirstWeekday(CFCalRef c, CFIndex day) { CAL(c).firstWeekday = (NSUInteger)day; }
void CFCalendarSetMinimumDaysInFirstWeek(CFCalRef c, CFIndex days) { CAL(c).minimumDaysInFirstWeek = (NSUInteger)days; }
CFLocaleRef CFCalendarCopyLocale(CFCalRef c) { return (__bridge_retained CFLocaleRef)(CAL(c).locale ?: NSLocale.systemLocale); }
void CFCalendarSetLocale(CFCalRef c, CFLocaleRef locale) { CAL(c).locale = (__bridge NSLocale *)locale; }
CFZoneRef CFCalendarCopyTimeZone(CFCalRef c) { return (__bridge_retained CFZoneRef)CAL(c).timeZone; }
void CFCalendarSetTimeZone(CFCalRef c, CFZoneRef zone) { CAL(c).timeZone = (__bridge NSTimeZone *)zone ?: NSTimeZone.defaultTimeZone; }
static CFRange cf_range(NSRange r) { return r.location == NSNotFound ? (CFRange){-1, -1} : (CFRange){(CFIndex)r.location, (CFIndex)r.length}; }
CFRange CFCalendarGetMinimumRangeOfUnit(CFCalRef c, CFOptionFlags unit) { return cf_range([CAL(c) minimumRangeOfUnit:unit]); }
CFRange CFCalendarGetMaximumRangeOfUnit(CFCalRef c, CFOptionFlags unit) { return cf_range([CAL(c) maximumRangeOfUnit:unit]); }
CFRange CFCalendarGetRangeOfUnit(CFCalRef c, CFOptionFlags smaller, CFOptionFlags bigger, CFAbsoluteTime at) {
    return cf_range([CAL(c) rangeOfUnit:smaller inUnit:bigger forDate:AT(at)]);
}
CFIndex CFCalendarGetOrdinalityOfUnit(CFCalRef c, CFOptionFlags smaller, CFOptionFlags bigger, CFAbsoluteTime at) {
    NSUInteger n = [CAL(c) ordinalityOfUnit:smaller inUnit:bigger forDate:AT(at)];
    return n == NSNotFound ? -1 : (CFIndex)n;
}
Boolean CFCalendarGetTimeRangeOfUnit(CFCalRef c, CFOptionFlags unit, CFAbsoluteTime at, CFAbsoluteTime *start, CFTimeInterval *length) {
    NSDate *first = nil;
    NSTimeInterval seconds = 0;
    if (![CAL(c) rangeOfUnit:unit startDate:&first interval:&seconds forDate:AT(at)]) return false;
    if (start) *start = first.timeIntervalSinceReferenceDate;
    if (length) *length = seconds;
    return true;
}
/* The letters that name a unit in the calls that take a list of them. */
static NSCalendarUnit unit_of(char letter) {
    switch (letter) {
    case 'G': return NSCalendarUnitEra;
    case 'y': return NSCalendarUnitYear;
    case 'M': return NSCalendarUnitMonth;
    case 'd': return NSCalendarUnitDay;
    case 'H': return NSCalendarUnitHour;
    case 'm': return NSCalendarUnitMinute;
    case 's': return NSCalendarUnitSecond;
    case 'S': return NSCalendarUnitNanosecond;
    case 'E': return NSCalendarUnitWeekday;
    case 'F': return NSCalendarUnitWeekdayOrdinal;
    case 'Q': return NSCalendarUnitQuarter;
    case 'W': return NSCalendarUnitWeekOfMonth;
    case 'w': return NSCalendarUnitWeekOfYear;
    case 'Y': return NSCalendarUnitYearForWeekOfYear;
    default: return 0;
    }
}
static NSDateComponents *read_components(const char *letters, va_list args) {
    NSDateComponents *c = [[NSDateComponents alloc] init];
    for (; *letters; letters++) {
        int value = va_arg(args, int);
        if (unit_of(*letters)) [c setValue:value forComponent:unit_of(*letters)];
    }
    return c;
}
static void write_components(const char *letters, NSDateComponents *c, va_list args) {
    for (; *letters; letters++) {
        int *out = va_arg(args, int *);
        if (out && unit_of(*letters)) *out = (int)[c valueForComponent:unit_of(*letters)];
    }
}
static NSCalendarUnit units_of(const char *letters) {
    NSCalendarUnit units = 0;
    while (*letters) units |= unit_of(*letters++);
    return units;
}
Boolean CFCalendarComposeAbsoluteTime(CFCalRef c, CFAbsoluteTime *at, const char *letters, ...) {
    va_list args;
    va_start(args, letters);
    NSDateComponents *parts = read_components(letters, args);
    va_end(args);
    NSDate *date = [CAL(c) dateFromComponents:parts];
    if (date && at) *at = date.timeIntervalSinceReferenceDate;
    return date != nil;
}
Boolean CFCalendarDecomposeAbsoluteTime(CFCalRef c, CFAbsoluteTime at, const char *letters, ...) {
    va_list args;
    va_start(args, letters);
    write_components(letters, [CAL(c) components:units_of(letters) fromDate:AT(at)], args);
    va_end(args);
    return true;
}
Boolean CFCalendarAddComponents(CFCalRef c, CFAbsoluteTime *at, CFOptionFlags options, const char *letters, ...) {
    va_list args;
    va_start(args, letters);
    NSDateComponents *parts = read_components(letters, args);
    va_end(args);
    NSDate *date = [CAL(c) dateByAddingComponents:parts toDate:AT(*at) options:options];
    if (date) *at = date.timeIntervalSinceReferenceDate;
    return date != nil;
}
Boolean CFCalendarGetComponentDifference(CFCalRef c, CFAbsoluteTime start, CFAbsoluteTime end, CFOptionFlags options, const char *letters, ...) {
    va_list args;
    va_start(args, letters);
    write_components(letters, [CAL(c) components:units_of(letters) fromDate:AT(start) toDate:AT(end) options:options], args);
    va_end(args);
    return true;
}

/* ---- the rest of time zones and the formatters ---- */

CFArrayRef CFTimeZoneCopyKnownNames(void) { return (__bridge_retained CFArrayRef)NSTimeZone.knownTimeZoneNames; }
CFDictionaryRef CFTimeZoneCopyAbbreviationDictionary(void) { return (__bridge_retained CFDictionaryRef)NSTimeZone.abbreviationDictionary; }
void CFTimeZoneSetAbbreviationDictionary(CFDictionaryRef names) { NSTimeZone.abbreviationDictionary = (__bridge NSDictionary *)names; }
CFZoneRef CFTimeZoneCreate(CFAllocatorRef a, CFStringRef name, CFDataRef data) {
    return (__bridge_retained CFZoneRef)[NSTimeZone timeZoneWithName:(__bridge NSString *)name data:(__bridge NSData *)data];
}
CFDataRef CFTimeZoneGetData(CFZoneRef zone) { return (CFDataRef)keep((__bridge id)zone, ((__bridge NSTimeZone *)zone).data); }
CFTimeInterval CFTimeZoneGetDaylightSavingTimeOffset(CFZoneRef zone, CFAbsoluteTime at) {
    return [(__bridge NSTimeZone *)zone daylightSavingTimeOffsetForDate:AT(at)];
}
CFAbsoluteTime CFTimeZoneGetNextDaylightSavingTimeTransition(CFZoneRef zone, CFAbsoluteTime at) {
    return [(__bridge NSTimeZone *)zone nextDaylightSavingTimeTransitionAfterDate:AT(at)].timeIntervalSinceReferenceDate;
}
CFFormatterRef CFDateFormatterCreateISO8601Formatter(CFAllocatorRef a, CFOptionFlags options) {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    f.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    BOOL week = options & NSISO8601DateFormatWithWeekOfYear, dash = options & NSISO8601DateFormatWithDashSeparatorInDate;
    NSMutableArray *date = [NSMutableArray array];
    if (options & NSISO8601DateFormatWithYear) [date addObject:week ? @"YYYY" : @"yyyy"];
    if (options & NSISO8601DateFormatWithMonth) [date addObject:@"MM"];
    if (week) [date addObject:@"'W'ww"];
    if (options & NSISO8601DateFormatWithDay) [date addObject:week ? @"ee" : options & NSISO8601DateFormatWithMonth ? @"dd" : @"DDD"];
    NSMutableString *format = [[date componentsJoinedByString:dash ? @"-" : @""] mutableCopy];
    if (options & NSISO8601DateFormatWithTime) {
        if (format.length) [format appendString:options & NSISO8601DateFormatWithSpaceBetweenDateAndTime ? @" " : @"'T'"];
        [format appendString:options & NSISO8601DateFormatWithColonSeparatorInTime ? @"HH:mm:ss" : @"HHmmss"];
        if (options & NSISO8601DateFormatWithFractionalSeconds) [format appendString:@".SSS"];
    }
    if (options & NSISO8601DateFormatWithTimeZone) [format appendString:options & NSISO8601DateFormatWithColonSeparatorInTimeZone ? @"XXXXX" : @"XXXX"];
    f.dateFormat = format;
    return (__bridge_retained CFFormatterRef)f;
}
/* How many digits a currency is written with, from its own formatter. */
Boolean CFNumberFormatterGetDecimalInfoForCurrencyCode(CFStringRef code, int32_t *digits, double *increment) {
    if (!code || CFStringGetLength(code) != 3) return false;
    NSNumberFormatter *f = [[NSNumberFormatter alloc] init];
    f.numberStyle = NSNumberFormatterCurrencyStyle;
    f.currencyCode = (__bridge NSString *)code;
    if (digits) *digits = (int32_t)f.maximumFractionDigits;
    if (increment) *increment = 0;
    return true;
}
