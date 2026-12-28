/* NSDateFormatter, NSByteCountFormatter, NSDateComponentsFormatter and
 * NSRelativeDateTimeFormatter, in the en_US way (the Gregorian calendar,
 * English names; NSDateFormatter also has other locales' names and style
 * formats, NSDateFormatterLocales.h), as documented for these classes and
 * for Unicode TR35 date patterns. Time zones are NSTimeZone's (NSFormatters.m). */
#import "FoundationInternal.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static NSString *const kMonths[] = {@"January", @"February", @"March", @"April", @"May", @"June", @"July",
                                    @"August", @"September", @"October", @"November", @"December"};
static NSString *const kShortMonths[] = {@"Jan", @"Feb", @"Mar", @"Apr", @"May", @"Jun",
                                         @"Jul", @"Aug", @"Sep", @"Oct", @"Nov", @"Dec"};
static NSString *const kWeekdays[] = {@"Sunday", @"Monday", @"Tuesday", @"Wednesday", @"Thursday", @"Friday", @"Saturday"};
static NSString *const kShortWeekdays[] = {@"Sun", @"Mon", @"Tue", @"Wed", @"Thu", @"Fri", @"Sat"};
static NSString *const kShorterWeekdays[] = {@"Su", @"Mo", @"Tu", @"We", @"Th", @"Fr", @"Sa"};

static NSArray *array_of(NSString *const *items, int n) { return [NSArray arrayWithObjects:items count:(NSUInteger)n]; }

/* Other locales' names and style formats (CLDR's, generated): looked up by
 * identifier, then by language; English without a row of its own keeps the
 * built-in en_US names above. */
#include "NSDateFormatterLocales.h"
static const DateLocaleRow *date_locale_row(NSLocale *locale) {
    NSString *ident = locale.localeIdentifier ?: @"";
    NSRange at = [ident rangeOfString:@"@"];
    NSString *region = nil;   /* an "rg" keyword's region ("rg=gbzzzz") */
    if (at.location != NSNotFound) {
        NSRange rg = [ident rangeOfString:@"rg=" options:0 range:NSMakeRange(at.location, ident.length - at.location)];
        if (rg.location != NSNotFound && NSMaxRange(rg) + 2 <= ident.length)
            region = [[ident substringWithRange:NSMakeRange(NSMaxRange(rg), 2)] uppercaseString];
        ident = [ident substringToIndex:at.location];
    }
    ident = [ident stringByReplacingOccurrencesOfString:@"-" withString:@"_"];
    if (region) ident = [NSString stringWithFormat:@"%@_%@", [ident componentsSeparatedByString:@"_"].firstObject, region];
    const char *want = ident.UTF8String;
    size_t n = sizeof date_locale_rows / sizeof *date_locale_rows;
    for (size_t i = 0; i < n; i++)
        if (!strcmp(date_locale_rows[i].id, want)) return &date_locale_rows[i];
    NSString *lang = [[ident componentsSeparatedByString:@"_"] firstObject];
    if (!lang.length || [lang isEqualToString:@"en"]) return NULL;
    for (size_t i = 0; i < n; i++) {
        const char *id = date_locale_rows[i].id;
        size_t l = strlen(lang.UTF8String);
        if (!strncmp(id, lang.UTF8String, l) && id[l] == '_') return &date_locale_rows[i];
    }
    return NULL;
}
/* English names of time zones (generated; sorted by identifier) */
#include "NSTimeZoneNames.h"
static int tz_row_cmp(const void *key, const void *row) { return strcmp(key, ((const TimeZoneNameRow *)row)->id); }
static const TimeZoneNameRow *tz_name_row(NSTimeZone *tz) {
    const char *name = tz.name.UTF8String;
    if (!name) return NULL;
    return bsearch(name, time_zone_name_rows, sizeof time_zone_name_rows / sizeof *time_zone_name_rows,
                   sizeof *time_zone_name_rows, tz_row_cmp);
}
/* For TimeZone.localizedName in English: the zone's name in a style (0-5:
 * standard, short standard, daylight, short daylight, generic, short
 * generic, as NSTimeZoneNameStyle numbers them), or NULL for a zone the
 * table lacks. */
const char *_bn_tz_english_name(const char *zone, long style) {
    const TimeZoneNameRow *r = bsearch(zone, time_zone_name_rows, sizeof time_zone_name_rows / sizeof *time_zone_name_rows,
                                       sizeof *time_zone_name_rows, tz_row_cmp);
    if (!r) return NULL;
    switch (style) {
    case 0: return r->longStandard;
    case 1: return r->shortStandard;
    case 2: return *r->longDaylight ? r->longDaylight : *r->longDaylightName ? r->longDaylightName : r->longStandard;
    case 3: return *r->shortDaylight ? r->shortDaylight : *r->shortDaylightName ? r->shortDaylightName : r->shortStandard;
    case 4: return r->longGeneric;
    case 5: return r->shortGeneric;
    }
    return NULL;
}
static BOOL english_locale(NSLocale *locale) {
    NSString *ident = locale.localeIdentifier ?: @"";
    return [ident isEqualToString:@"en"] || [ident hasPrefix:@"en_"] || [ident hasPrefix:@"en-"] || [ident hasPrefix:@"en@"] ||
           !ident.length;
}
static NSArray *c_names(const char *const *items, int n) {
    NSMutableArray *a = [NSMutableArray arrayWithCapacity:(NSUInteger)n];
    for (int i = 0; i < n; i++) [a addObject:@(items[i])];
    return a;
}

/* broken-down local time for a date in a zone */
typedef struct {
    int year, month, day, hour, minute, second, weekday, yday; /* month 1-12, weekday 0 = Sunday */
    double frac;
    NSInteger offset;
} Fields;

static Fields fields_for(NSDate *date, NSTimeZone *tz) {
    Fields f;
    NSTimeInterval t = date.timeIntervalSince1970;
    f.offset = [tz secondsFromGMTForDate:date];
    double local = t + (double)f.offset;
    double whole = floor(local);
    time_t secs = (time_t)whole;
    struct tm tmv;
    gmtime_r(&secs, &tmv);
    f.year = tmv.tm_year + 1900;
    f.month = tmv.tm_mon + 1;
    f.day = tmv.tm_mday;
    f.hour = tmv.tm_hour;
    f.minute = tmv.tm_min;
    f.second = tmv.tm_sec;
    f.weekday = tmv.tm_wday;
    f.yday = tmv.tm_yday;
    f.frac = local - whole;
    return f;
}

static NSString *pad(long v, int width) {
    char buf[32];
    if (v < 0) snprintf(buf, sizeof buf, "-%0*ld", width, -v);
    else snprintf(buf, sizeof buf, "%0*ld", width, v);
    return [NSString stringWithUTF8String:buf];
}

static NSString *gmt_offset(NSInteger off, BOOL colon, BOOL zulu, BOOL with_minutes_always, BOOL seconds) {
    if (off == 0 && zulu) return @"Z";
    NSInteger a = off < 0 ? -off : off;
    NSMutableString *s = [NSMutableString stringWithFormat:@"%c%02ld", off < 0 ? '-' : '+', (long)(a / 3600)];
    if (with_minutes_always || a % 3600) [s appendFormat:@"%s%02ld", colon ? ":" : "", (long)(a % 3600 / 60)];
    if (seconds && a % 60) [s appendFormat:@"%s%02ld", colon ? ":" : "", (long)(a % 60)];
    return s;
}

/* ---- patterns ----------------------------------------------------------------------- */

typedef void (^TokenBlock)(unichar letter, int count, NSString *literal);
static void each_token(NSString *format, TokenBlock block) {
    NSUInteger n = format.length, i = 0;
    while (i < n) {
        unichar c = [format characterAtIndex:i];
        if (c == '\'') {
            NSMutableString *lit = [NSMutableString string];
            if (i + 1 < n && [format characterAtIndex:i + 1] == '\'') {
                block(0, 0, @"'");
                i += 2;
                continue;
            }
            i++;
            while (i < n) {
                unichar d = [format characterAtIndex:i];
                if (d == '\'') {
                    if (i + 1 < n && [format characterAtIndex:i + 1] == '\'') {
                        [lit appendString:@"'"];
                        i += 2;
                        continue;
                    }
                    i++;
                    break;
                }
                [lit appendFormat:@"%C", d];
                i++;
            }
            block(0, 0, lit);
            continue;
        }
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) {
            int count = 0;
            while (i < n && [format characterAtIndex:i] == c) { count++; i++; }
            block(c, count, nil);
            continue;
        }
        block(0, 0, [NSString stringWithFormat:@"%C", c]);
        i++;
    }
}

static void set_symbols(NSMutableDictionary *__strong *all, NSString *name, NSArray *value) {
    if (!*all) *all = [NSMutableDictionary dictionary];
    (*all)[name] = [value copy];
}
@implementation NSDateFormatter {
    NSString *_format;     /* explicit, or nil for the styles' */
    NSDateFormatterStyle _dateStyle, _timeStyle;
    NSLocale *_locale;
    NSTimeZone *_timeZone;
    id _calendar;
    BOOL _lenient, _relative;
    NSDate *_defaultDate, *_twoDigitStartDate;
    NSString *_am, *_pm;
    NSMutableDictionary<NSString *, NSArray *> *_symbols;     /* set by the program */
    NSFormattingContext _context;
    NSDateFormatterBehavior _behavior;
}
- (instancetype)init {
    if ((self = [super init])) {
        _am = @"AM";
        _pm = @"PM";
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSDateFormatter *f = [[self class] new];
    f->_format = _format;
    f->_dateStyle = _dateStyle;
    f->_timeStyle = _timeStyle;
    f->_locale = _locale;
    f->_timeZone = _timeZone;
    f->_calendar = _calendar;
    f->_lenient = _lenient;
    f->_relative = _relative;
    f->_defaultDate = _defaultDate;
    f->_twoDigitStartDate = _twoDigitStartDate;
    f->_symbols = [_symbols mutableCopy];
    f->_am = _am;
    f->_pm = _pm;
    return f;
}

- (NSString *)_styleFormat {
    const DateLocaleRow *row = date_locale_row(self.locale);
    if (row && _dateStyle <= 4 && _timeStyle <= 4) return @(row->styles[_dateStyle * 5 + _timeStyle]);
    static NSString *const dates[] = {@"", @"M/d/yy", @"MMM d, y", @"MMMM d, y", @"EEEE, MMMM d, y"};
    static NSString *const times[] = {@"", @"h:mm a", @"h:mm:ss a", @"h:mm:ss a z", @"h:mm:ss a zzzz"};
    NSString *d = dates[_dateStyle <= 4 ? _dateStyle : 0], *t = times[_timeStyle <= 4 ? _timeStyle : 0];
    if (!d.length) return t;
    if (!t.length) return d;
    return [NSString stringWithFormat:_dateStyle >= NSDateFormatterMediumStyle ? @"%@ 'at' %@" : @"%@, %@", d, t];
}
- (NSString *)dateFormat { return _format ?: [self _styleFormat]; }
- (void)setDateFormat:(NSString *)format { _format = [format copy]; }
- (NSDateFormatterStyle)dateStyle { return _dateStyle; }
- (void)setDateStyle:(NSDateFormatterStyle)s { _dateStyle = s; _format = nil; }
- (NSDateFormatterStyle)timeStyle { return _timeStyle; }
- (void)setTimeStyle:(NSDateFormatterStyle)s { _timeStyle = s; _format = nil; }
- (NSLocale *)locale { return _locale ?: [NSLocale currentLocale]; }
- (void)setLocale:(NSLocale *)locale { _locale = locale; }
- (NSTimeZone *)timeZone { return _timeZone ?: [NSTimeZone defaultTimeZone]; }
- (void)setTimeZone:(NSTimeZone *)tz { _timeZone = tz; }
- (id)calendar { return _calendar; }
- (void)setCalendar:(id)calendar { _calendar = calendar; }
- (BOOL)isLenient { return _lenient; }
- (void)setLenient:(BOOL)v { _lenient = v; }
- (BOOL)doesRelativeDateFormatting { return _relative; }
- (void)setDoesRelativeDateFormatting:(BOOL)v { _relative = v; }
- (NSDate *)defaultDate { return _defaultDate; }
- (void)setDefaultDate:(NSDate *)d { _defaultDate = d; }
- (NSDate *)twoDigitStartDate { return _twoDigitStartDate ?: [NSDate dateWithTimeIntervalSinceNow:-80 * 365.2425 * 86400]; }
- (void)setTwoDigitStartDate:(NSDate *)d { _twoDigitStartDate = d; }
- (void)setMonthSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"monthSymbols", a); }
- (void)setShortMonthSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"shortMonthSymbols", a); }
- (void)setStandaloneMonthSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"standaloneMonthSymbols", a); }
- (void)setShortStandaloneMonthSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"shortStandaloneMonthSymbols", a); }
- (void)setVeryShortMonthSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"veryShortMonthSymbols", a); }
- (void)setVeryShortStandaloneMonthSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"veryShortStandaloneMonthSymbols", a); }
- (void)setWeekdaySymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"weekdaySymbols", a); }
- (void)setShortWeekdaySymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"shortWeekdaySymbols", a); }
- (void)setStandaloneWeekdaySymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"standaloneWeekdaySymbols", a); }
- (void)setShortStandaloneWeekdaySymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"shortStandaloneWeekdaySymbols", a); }
- (void)setVeryShortWeekdaySymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"veryShortWeekdaySymbols", a); }
- (void)setVeryShortStandaloneWeekdaySymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"veryShortStandaloneWeekdaySymbols", a); }
- (void)setEraSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"eraSymbols", a); }
- (void)setLongEraSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"longEraSymbols", a); }
- (void)setShortQuarterSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"shortQuarterSymbols", a); }
- (void)setQuarterSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"quarterSymbols", a); }
- (void)setShortStandaloneQuarterSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"shortStandaloneQuarterSymbols", a); }
- (void)setStandaloneQuarterSymbols:(NSArray<NSString *> *)a { set_symbols(&_symbols, @"standaloneQuarterSymbols", a); }
- (NSString *)AMSymbol { return [self _amSymbol]; }
/* the locale's AM and PM unless set */
- (NSString *)_amSymbol {
    const DateLocaleRow *row = date_locale_row(self.locale);
    return row && [_am isEqualToString:@"AM"] ? @(row->am) : _am;
}
- (NSString *)_pmSymbol {
    const DateLocaleRow *row = date_locale_row(self.locale);
    return row && [_pm isEqualToString:@"PM"] ? @(row->pm) : _pm;
}
- (void)setAMSymbol:(NSString *)s { _am = [s copy] ?: @"AM"; }
- (NSString *)PMSymbol { return [self _pmSymbol]; }
- (void)setPMSymbol:(NSString *)s { _pm = [s copy] ?: @"PM"; }
- (NSFormattingContext)formattingContext { return _context; }
- (void)setFormattingContext:(NSFormattingContext)c { _context = c; }
- (NSDateFormatterBehavior)formatterBehavior { return NSDateFormatterBehavior10_4; }
- (void)setFormatterBehavior:(NSDateFormatterBehavior)b { _behavior = b; }
- (BOOL)generatesCalendarDates { return NO; }
- (void)setGeneratesCalendarDates:(BOOL)v {}
- (NSArray<NSString *> *)monthSymbols { if (_symbols[@"monthSymbols"]) return _symbols[@"monthSymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->months, 12) : array_of(kMonths, 12); }
- (NSArray<NSString *> *)shortMonthSymbols { if (_symbols[@"shortMonthSymbols"]) return _symbols[@"shortMonthSymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->shortMonths, 12) : array_of(kShortMonths, 12); }
- (NSArray<NSString *> *)standaloneMonthSymbols { if (_symbols[@"standaloneMonthSymbols"]) return _symbols[@"standaloneMonthSymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->standaloneMonths, 12) : array_of(kMonths, 12); }
- (NSArray<NSString *> *)shortStandaloneMonthSymbols { if (_symbols[@"shortStandaloneMonthSymbols"]) return _symbols[@"shortStandaloneMonthSymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->shortStandaloneMonths, 12) : array_of(kShortMonths, 12); }
/* Narrow names, eras and quarters: the locale's row, else English. */
static NSString *const kNarrowMonths[12] = {@"J", @"F", @"M", @"A", @"M", @"J", @"J", @"A", @"S", @"O", @"N", @"D"};
static NSString *const kNarrowWeekdays[7] = {@"S", @"M", @"T", @"W", @"T", @"F", @"S"};
static NSString *const kEras[6] = {@"BC", @"AD", @"Before Christ", @"Anno Domini", @"B", @"A"};
static NSString *const kQuarters[24] = {@"Q1", @"Q2", @"Q3", @"Q4", @"1st quarter", @"2nd quarter", @"3rd quarter", @"4th quarter",
                                        @"1", @"2", @"3", @"4", @"Q1", @"Q2", @"Q3", @"Q4", @"1st quarter", @"2nd quarter",
                                        @"3rd quarter", @"4th quarter", @"1", @"2", @"3", @"4"};
- (NSArray<NSString *> *)veryShortMonthSymbols { if (_symbols[@"veryShortMonthSymbols"]) return _symbols[@"veryShortMonthSymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->narrowMonths, 12) : array_of(kNarrowMonths, 12); }
- (NSArray<NSString *> *)veryShortStandaloneMonthSymbols { if (_symbols[@"veryShortStandaloneMonthSymbols"]) return _symbols[@"veryShortStandaloneMonthSymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->narrowAloneMonths, 12) : array_of(kNarrowMonths, 12); }
- (NSArray<NSString *> *)weekdaySymbols { if (_symbols[@"weekdaySymbols"]) return _symbols[@"weekdaySymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->weekdays, 7) : array_of(kWeekdays, 7); }
- (NSArray<NSString *> *)shortWeekdaySymbols { if (_symbols[@"shortWeekdaySymbols"]) return _symbols[@"shortWeekdaySymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->shortWeekdays, 7) : array_of(kShortWeekdays, 7); }
- (NSArray<NSString *> *)standaloneWeekdaySymbols { if (_symbols[@"standaloneWeekdaySymbols"]) return _symbols[@"standaloneWeekdaySymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->standaloneWeekdays, 7) : array_of(kWeekdays, 7); }
- (NSArray<NSString *> *)shortStandaloneWeekdaySymbols { if (_symbols[@"shortStandaloneWeekdaySymbols"]) return _symbols[@"shortStandaloneWeekdaySymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->shortStandaloneWeekdays, 7) : array_of(kShortWeekdays, 7); }
- (NSArray<NSString *> *)veryShortWeekdaySymbols { if (_symbols[@"veryShortWeekdaySymbols"]) return _symbols[@"veryShortWeekdaySymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->narrowWeekdays, 7) : array_of(kNarrowWeekdays, 7); }
- (NSArray<NSString *> *)veryShortStandaloneWeekdaySymbols { if (_symbols[@"veryShortStandaloneWeekdaySymbols"]) return _symbols[@"veryShortStandaloneWeekdaySymbols"]; const DateLocaleRow *r = date_locale_row(self.locale); return r ? c_names(r->narrowAloneWeekdays, 7) : array_of(kNarrowWeekdays, 7); }
/* before and after the epoch, in the given width (0 short, 1 long, 2 narrow) */
- (NSArray<NSString *> *)_eras:(int)width {
    const DateLocaleRow *r = date_locale_row(self.locale);
    return r ? c_names(r->eras + 2 * width, 2) : array_of(kEras + 2 * width, 2);
}
- (NSArray<NSString *> *)eraSymbols { if (_symbols[@"eraSymbols"]) return _symbols[@"eraSymbols"]; return [self _eras:0]; }
- (NSArray<NSString *> *)longEraSymbols { if (_symbols[@"longEraSymbols"]) return _symbols[@"longEraSymbols"]; return [self _eras:1]; }
/* quarters: format then standalone, each short, wide, narrow */
- (NSArray<NSString *> *)_quarters:(int)set {
    const DateLocaleRow *r = date_locale_row(self.locale);
    return r ? c_names(r->quarters + 4 * set, 4) : array_of(kQuarters + 4 * set, 4);
}
- (NSArray<NSString *> *)shortQuarterSymbols { if (_symbols[@"shortQuarterSymbols"]) return _symbols[@"shortQuarterSymbols"]; return [self _quarters:0]; }
- (NSArray<NSString *> *)quarterSymbols { if (_symbols[@"quarterSymbols"]) return _symbols[@"quarterSymbols"]; return [self _quarters:1]; }
- (NSArray<NSString *> *)shortStandaloneQuarterSymbols { if (_symbols[@"shortStandaloneQuarterSymbols"]) return _symbols[@"shortStandaloneQuarterSymbols"]; return [self _quarters:3]; }
- (NSArray<NSString *> *)standaloneQuarterSymbols { if (_symbols[@"standaloneQuarterSymbols"]) return _symbols[@"standaloneQuarterSymbols"]; return [self _quarters:4]; }

+ (NSString *)localizedStringFromDate:(NSDate *)date dateStyle:(NSDateFormatterStyle)ds timeStyle:(NSDateFormatterStyle)ts {
    NSDateFormatter *f = [self new];
    f.dateStyle = ds;
    f.timeStyle = ts;
    return [f stringFromDate:date];
}
/* The generated pattern of a locale with a row for a template made of the
 * skeleton fields Date.FormatStyle uses (y, M to MMMM, d, E or EEEE, and an
 * hour-minute(-second) time); nil for any other template. */
static NSString *skeleton_pattern(const char *const *skeletons, NSDictionary<NSString *, NSNumber *> *have) {
    static NSString *const known = @"yMLdEjhmsa";
    for (NSString *k in have)
        if ([known rangeOfString:k].location == NSNotFound) return nil;
    int y = have[@"y"].intValue, M = have[@"M"].intValue ?: have[@"L"].intValue, d = have[@"d"].intValue,
        E = have[@"E"].intValue, h = have[@"j"].intValue ?: have[@"h"].intValue, m = have[@"m"].intValue,
        s = have[@"s"].intValue;
    if (y > 1 || M > 4 || d > 1 || h > 1 || (have[@"j"] && have[@"h"])) return nil;
    int weekday = E == 0 ? 0 : E <= 3 ? 1 : E == 4 ? 2 : -1;
    int time = !h && !m && !s ? 0 : h && m == 2 && !s ? 1 : h && m == 2 && s == 2 ? 2 : -1;
    if (weekday < 0 || time < 0 || (have[@"a"] && !time)) return nil;
    const char *p = skeletons[(((y * 5 + M) * 2 + d) * 3 + weekday) * 3 + time];
    return *p ? @(p) : nil;
}
/* A template's fields: the locale's own pattern where generated, else in
 * the en_US order and punctuation. */
+ (NSString *)dateFormatFromTemplate:(NSString *)tmpl options:(NSUInteger)opts locale:(NSLocale *)locale {
    __block NSMutableDictionary<NSString *, NSNumber *> *have = [NSMutableDictionary dictionary];
    __block BOOL quoted = NO;
    each_token(tmpl, ^(unichar l, int count, NSString *lit) {
        if (l) have[[NSString stringWithFormat:@"%C", l]] = @(count);
        else quoted = YES;
    });
    const DateLocaleRow *row = quoted ? NULL : date_locale_row(locale);
    NSString *localized = row ? skeleton_pattern(row->skeletons, have)
                              : !quoted && english_locale(locale) ? skeleton_pattern(en_us_skeletons, have) : nil;
    if (localized) return localized;
    int M = have[@"M"].intValue ?: have[@"L"].intValue, d = have[@"d"].intValue, y = have[@"y"].intValue,
        E = have[@"E"].intValue;
    int h = have[@"h"].intValue, H = have[@"H"].intValue ?: have[@"k"].intValue, j = have[@"j"].intValue,
        m = have[@"m"].intValue, s = have[@"s"].intValue, a = have[@"a"].intValue;
    if (j) h = j;
    (void)a;
    NSMutableString *date = [NSMutableString string];
    if (M >= 3) {
        if (E) [date appendString:E >= 4 ? @"EEEE, " : @"EEE, "];
        [date appendString:M >= 4 ? @"MMMM" : @"MMM"];
        if (d) [date appendString:d >= 2 ? @" dd" : @" d"];
        if (y) [date appendString:d ? @", y" : @" y"];
    } else if (M || d || y) {
        NSMutableArray *parts = [NSMutableArray array];
        if (M) [parts addObject:M == 2 ? @"MM" : @"M"];
        if (d) [parts addObject:d == 2 ? @"dd" : @"d"];
        if (y) [parts addObject:y == 2 ? @"yy" : @"y"];
        if (E) [date appendString:E >= 4 ? @"EEEE, " : @"EEE, "];
        [date appendString:[parts componentsJoinedByString:@"/"]];
    } else if (E) {
        [date appendString:E >= 4 ? @"EEEE" : @"EEE"];
    }
    NSMutableString *time = [NSMutableString string];
    if (h || H) {
        [time appendString:H ? (H >= 2 ? @"HH" : @"HH") : (h >= 2 ? @"hh" : @"h")];
        if (m) [time appendString:@":mm"];
        if (s) [time appendString:@":ss"];
        if (!H) [time appendString:@" a"];
    } else if (m) {
        [time appendString:s ? @"mm:ss" : @"mm"];
    } else if (s) {
        [time appendString:@"ss"];
    }
    if (date.length && time.length) return [NSString stringWithFormat:@"%@, %@", date, time];
    return date.length ? date : time;
}
- (void)setLocalizedDateFormatFromTemplate:(NSString *)tmpl {
    self.dateFormat = [NSDateFormatter dateFormatFromTemplate:tmpl options:0 locale:self.locale];
}

- (NSString *)stringFromDate:(NSDate *)date {
    if (!date) return nil;
    if (_relative && !_format && _dateStyle) {
        /* Today / Yesterday / Tomorrow in place of the date */
        Fields f = fields_for(date, self.timeZone), now = fields_for([NSDate date], self.timeZone);
        struct tm a = {0}, b = {0};
        a.tm_year = f.year - 1900; a.tm_mon = f.month - 1; a.tm_mday = f.day;
        b.tm_year = now.year - 1900; b.tm_mon = now.month - 1; b.tm_mday = now.day;
        long days = (long)((timegm(&a) - timegm(&b)) / 86400);
        NSString *word = days == 0 ? @"Today" : days == -1 ? @"Yesterday" : days == 1 ? @"Tomorrow" : nil;
        if (word) {
            if (!_timeStyle) return word;
            NSDateFormatter *t = [self copy];
            t.dateStyle = NSDateFormatterNoStyle;
            t.timeStyle = _timeStyle;
            t.doesRelativeDateFormatting = NO;
            return [NSString stringWithFormat:@"%@ at %@", word, [t stringFromDate:date]];
        }
    }
    NSTimeZone *tz = self.timeZone;
    Fields f = fields_for(date, tz);
    NSMutableString *out = [NSMutableString string];
    NSString *am = [self _amSymbol], *pm = [self _pmSymbol];
    NSArray *months = self.monthSymbols, *shortMonths = self.shortMonthSymbols;
    NSArray *aloneMonths = self.standaloneMonthSymbols, *shortAloneMonths = self.shortStandaloneMonthSymbols;
    NSArray *weekdays = self.weekdaySymbols, *shortWeekdays = self.shortWeekdaySymbols;
    NSArray *aloneWeekdays = self.standaloneWeekdaySymbols, *shortAloneWeekdays = self.shortStandaloneWeekdaySymbols;
    const DateLocaleRow *row = date_locale_row(self.locale);
    BOOL english = !row;
    /* English zone names (EST, Japan Standard Time, Eastern Time), as CLDR
     * prints them; other languages keep abbreviations and offsets */
    const TimeZoneNameRow *zoneNames = english_locale(self.locale) ? tz_name_row(tz) : NULL;
    BOOL daylight = zoneNames && [tz isDaylightSavingTimeForDate:date];
    each_token(self.dateFormat, ^(unichar l, int n, NSString *lit) {
        if (!l) {
            [out appendString:lit];
            return;
        }
        int hour12 = f.hour % 12 == 0 ? 12 : f.hour % 12;
        switch (l) {
        case 'G':
            if (row) { [out appendString:@(row->eras[(n == 4 ? 2 : n == 5 ? 4 : 0) + (f.year > 0)])]; break; }
            [out appendString:n == 4 ? (f.year > 0 ? @"Anno Domini" : @"Before Christ") : n == 5 ? (f.year > 0 ? @"A" : @"B") : (f.year > 0 ? @"AD" : @"BC")];
            break;
        case 'y': case 'Y': case 'u': case 'U': {
            /* Y: the year of the week ("w"): Wednesday 31 December 1969 is in week 1 of 1970 */
            long year = f.year;
            if (l == 'Y' && f.month == 12) {
                int len = (f.year % 4 == 0 && (f.year % 100 != 0 || f.year % 400 == 0)) ? 366 : 365;
                if (f.yday + (6 - f.weekday) >= len) year++;
            }
            [out appendString:n == 2 ? pad(year % 100, 2) : pad(year, n)];
            break;
        }
        case 'Q': case 'q': {
            int q = (f.month - 1) / 3 + 1;
            static NSString *const names[] = {@"1st quarter", @"2nd quarter", @"3rd quarter", @"4th quarter"};
            if (n <= 2) [out appendString:pad(q, n)];
            else if (row) [out appendString:@(row->quarters[((l == 'q' ? 3 : 0) + (n == 3 ? 0 : n == 4 ? 1 : 2)) * 4 + q - 1])];
            else if (n == 3) [out appendFormat:@"Q%d", q];
            else if (n == 4) [out appendString:names[q - 1]];
            else [out appendFormat:@"%d", q];
            break;
        }
        case 'M': case 'L':
            if (n <= 2) [out appendString:pad(f.month, n)];
            else if (n == 3) [out appendString:(l == 'L' ? shortAloneMonths : shortMonths)[f.month - 1]];
            else if (n == 4) [out appendString:(l == 'L' ? aloneMonths : months)[f.month - 1]];
            else if (row) [out appendString:@((l == 'L' ? row->narrowAloneMonths : row->narrowMonths)[f.month - 1])];
            else {
                NSString *m = aloneMonths[f.month - 1];
                [out appendString:[m substringToIndex:[m rangeOfComposedCharacterSequenceAtIndex:0].length]];
            }
            break;
        case 'd': [out appendString:pad(f.day, n)]; break;
        case 'D': [out appendString:pad(f.yday + 1, n)]; break;
        case 'F': [out appendString:pad((f.day - 1) / 7 + 1, n)]; break;
        case 'w': {
            struct tm jan = {0};
            jan.tm_year = f.year - 1900; jan.tm_mday = 1;
            time_t t0 = timegm(&jan);
            struct tm j1;
            gmtime_r(&t0, &j1);
            /* A week (Sunday to Saturday) that reaches into January is
             * the next year's week 1: Wednesday 31 December 1969 is in
             * week 1 of 1970. */
            int y = f.year, len = (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) ? 366 : 365;
            int week = f.yday + (6 - f.weekday) >= len ? 1 : (f.yday + j1.tm_wday) / 7 + 1;
            [out appendString:pad(week, n)];
            break;
        }
        case 'W': {
            int first_wday = (f.weekday - (f.day - 1) % 7 + 7) % 7;
            [out appendString:pad((f.day - 1 + first_wday) / 7 + 1, n)];
            break;
        }
        case 'e': case 'c':
            if (n <= 2) { [out appendString:pad(f.weekday + 1, n)]; break; }
            /* fall through: names */
        case 'E':
            {
                BOOL alone = l == 'c';
                NSString *wide = (alone ? aloneWeekdays : weekdays)[f.weekday];
                if (n <= 3) [out appendString:(alone ? shortAloneWeekdays : shortWeekdays)[f.weekday]];
                else if (n == 4) [out appendString:wide];
                else if (n == 5 && row) [out appendString:@((alone ? row->narrowAloneWeekdays : row->narrowWeekdays)[f.weekday])];
                else if (n == 5) [out appendString:[wide substringToIndex:[wide rangeOfComposedCharacterSequenceAtIndex:0].length]];
                else if (row) [out appendString:@((alone ? row->shorterAloneWeekdays : row->shorterWeekdays)[f.weekday])];
                else [out appendString:kShorterWeekdays[f.weekday]];
            }
            break;
        case 'a': case 'b': case 'B': [out appendString:f.hour < 12 ? am : pm]; break;
        case 'h': [out appendString:pad(hour12, n)]; break;
        case 'H': [out appendString:pad(f.hour, n)]; break;
        case 'K': [out appendString:pad(f.hour % 12, n)]; break;
        case 'k': [out appendString:pad(f.hour == 0 ? 24 : f.hour, n)]; break;
        case 'j': [out appendString:pad(hour12, n)]; break;
        case 'm': [out appendString:pad(f.minute, n)]; break;
        case 's': [out appendString:pad(f.second, n)]; break;
        case 'S': {
            long digits = (long)floor(f.frac * pow(10, n) + 1e-6);
            [out appendString:pad(digits, n)];
            break;
        }
        case 'A': [out appendString:pad(((f.hour * 60 + f.minute) * 60 + f.second) * 1000 + (long)(f.frac * 1000), n)]; break;
        case 'z':
            if (zoneNames) {
                const char *name = n <= 3 ? (daylight && *zoneNames->shortDaylight ? zoneNames->shortDaylight : zoneNames->shortStandard)
                                          : (daylight && *zoneNames->longDaylight ? zoneNames->longDaylight : zoneNames->longStandard);
                [out appendString:@(name)];
            } else if (n <= 3) {
                NSString *abbr = [tz abbreviationForDate:date];
                [out appendString:abbr.length ? abbr : [@"GMT" stringByAppendingString:gmt_offset(f.offset, YES, NO, NO, NO)]];
            } else {
                [out appendString:f.offset ? [@"GMT" stringByAppendingString:gmt_offset(f.offset, YES, NO, YES, NO)] : @"GMT"];
            }
            break;
        case 'Z':
            if (n <= 3) [out appendString:gmt_offset(f.offset, NO, NO, YES, NO)];
            else if (n == 4) [out appendString:f.offset ? [@"GMT" stringByAppendingString:gmt_offset(f.offset, YES, NO, YES, NO)] : @"GMT"];
            else [out appendString:gmt_offset(f.offset, YES, YES, YES, NO)];
            break;
        case 'O':
            if (!f.offset) [out appendString:@"GMT"];
            else if (n == 4) [out appendString:[@"GMT" stringByAppendingString:gmt_offset(f.offset, YES, NO, YES, NO)]];
            else {
                NSInteger a = f.offset < 0 ? -f.offset : f.offset;
                [out appendFormat:@"GMT%c%ld", f.offset < 0 ? '-' : '+', (long)(a / 3600)];
                if (a % 3600) [out appendFormat:@":%02ld", (long)(a % 3600 / 60)];
            }
            break;
        case 'X': case 'x': {
            BOOL zulu = l == 'X';
            if (n == 1) [out appendString:gmt_offset(f.offset, NO, zulu, NO, NO)];
            else if (n == 2 || n == 4) [out appendString:gmt_offset(f.offset, NO, zulu, YES, n == 4)];
            else [out appendString:gmt_offset(f.offset, YES, zulu, YES, n == 5)];
            break;
        }
        case 'V': case 'v':
            if (l == 'v' && zoneNames) [out appendString:@(n == 4 ? zoneNames->longGeneric : zoneNames->shortGeneric)];
            else [out appendString:n == 1 && l == 'V' ? @"unk" : tz.name];
            break;
        default: break; /* unknown pattern letters produce nothing */
        }
    });
    return out;
}
- (NSString *)stringForObjectValue:(id)obj {
    return [obj isKindOfClass:[NSDate class]] ? [self stringFromDate:obj] : nil;
}

/* ---- parsing ---- */

static BOOL match_word(NSString *s, NSUInteger *pos, NSArray<NSString *> *words, NSInteger *index) {
    NSInteger best = -1;
    NSUInteger bestLen = 0;
    for (NSUInteger i = 0; i < words.count; i++) {
        NSString *w = words[i];
        if (*pos + w.length <= s.length && w.length > bestLen &&
            [[s substringWithRange:NSMakeRange(*pos, w.length)] caseInsensitiveCompare:w] == NSOrderedSame) {
            best = (NSInteger)i;
            bestLen = w.length;
        }
    }
    if (best < 0) return NO;
    *pos += bestLen;
    *index = best;
    return YES;
}
/* separators a lenient parse takes for one another ("3-5-2024" for "M/d/y") */
static BOOL is_punct(unichar c) { return c == '/' || c == '-' || c == '.' || c == ',' || c == ':' || c == ' ' || c == 0xa0 || c == 0x202f; }
static BOOL read_number(NSString *s, NSUInteger *pos, int maxDigits, long *out, BOOL allowSign) {
    NSUInteger p = *pos, n = s.length;
    BOOL neg = NO;
    if (allowSign && p < n && ([s characterAtIndex:p] == '-' || [s characterAtIndex:p] == '+')) {
        neg = [s characterAtIndex:p] == '-';
        p++;
    }
    long v = 0;
    int digits = 0;
    while (p < n && digits < maxDigits) {
        unichar c = [s characterAtIndex:p];
        if (c < '0' || c > '9') break;
        v = v * 10 + (c - '0');
        p++;
        digits++;
    }
    if (!digits) return NO;
    *out = neg ? -v : v;
    *pos = p;
    return YES;
}
/* "Z", "+08", "+0800", "+08:00", "GMT", "GMT+8", "GMT+08:00", "UTC", or an abbreviation */
static BOOL read_zone(NSString *s, NSUInteger *pos, NSInteger *offset, NSTimeZone **zone) {
    NSUInteger p = *pos, n = s.length;
    if (p < n && ([s characterAtIndex:p] == 'Z' || [s characterAtIndex:p] == 'z')) {
        *offset = 0;
        *pos = p + 1;
        return YES;
    }
    BOOL prefixed = NO;
    for (NSString *pre in @[ @"GMT", @"UTC", @"UT" ]) {
        if (p + pre.length <= n && [[s substringWithRange:NSMakeRange(p, pre.length)] isEqualToString:pre]) {
            p += pre.length;
            prefixed = YES;
            break;
        }
    }
    if (p < n && ([s characterAtIndex:p] == '+' || [s characterAtIndex:p] == '-')) {
        int sign = [s characterAtIndex:p] == '-' ? -1 : 1;
        p++;
        NSUInteger start = p;
        long h = 0, m = 0;
        while (p < n && [s characterAtIndex:p] >= '0' && [s characterAtIndex:p] <= '9' && p - start < 4) p++;
        NSUInteger digits = p - start;
        if (!digits) return NO;
        NSString *num = [s substringWithRange:NSMakeRange(start, digits)];
        if (digits <= 2) {
            h = num.integerValue;
            if (p < n && [s characterAtIndex:p] == ':') {
                p++;
                NSUInteger ms = p;
                while (p < n && p - ms < 2 && [s characterAtIndex:p] >= '0' && [s characterAtIndex:p] <= '9') p++;
                if (p - ms != 2) return NO;
                m = [s substringWithRange:NSMakeRange(ms, 2)].integerValue;
            }
        } else if (digits == 3) {
            h = [num substringToIndex:1].integerValue;
            m = [num substringFromIndex:1].integerValue;
        } else {
            h = [num substringToIndex:2].integerValue;
            m = [num substringFromIndex:2].integerValue;
        }
        *offset = sign * (h * 3600 + m * 60);
        *pos = p;
        return YES;
    }
    if (prefixed) {
        *offset = 0;
        *pos = p;
        return YES;
    }
    /* an abbreviation (PST, CEST, ...) or a zone name */
    NSUInteger start = p;
    while (p < n) {
        unichar c = [s characterAtIndex:p];
        if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '/' || c == '_')) break;
        p++;
    }
    if (p == start) return NO;
    NSString *word = [s substringWithRange:NSMakeRange(start, p - start)];
    NSTimeZone *tz = [NSTimeZone timeZoneWithAbbreviation:word] ?: [NSTimeZone timeZoneWithName:word];
    if (!tz) return NO;
    *zone = tz;
    *offset = NSIntegerMin;
    *pos = p;
    return YES;
}

- (NSDate *)dateFromString:(NSString *)string {
    if (!string) return nil;
    __block NSUInteger pos = 0;
    __block BOOL ok = YES;
    __block long year = 2000, month = 1, day = 1, hour = 0, minute = 0, second = 0, yday = -1;
    __block double frac = 0;
    __block int pm = -1, twoDigitYear = 0;
    __block NSInteger offset = NSIntegerMin;
    __block NSTimeZone *zone = nil;
    BOOL lenient = _lenient;
    /* fields the text leaves out come from the default date (else 2000-01-01) */
    if (_defaultDate) {
        Fields dd = fields_for(_defaultDate, self.timeZone);
        year = dd.year; month = dd.month; day = dd.day; hour = dd.hour; minute = dd.minute; second = dd.second;
    }
    /* English names are also read in English locales only */
    BOOL englishWords = !date_locale_row(self.locale);
    NSString *am = [self _amSymbol], *pmSym = [self _pmSymbol];
    NSArray *monthWords = [[[self.monthSymbols arrayByAddingObjectsFromArray:self.standaloneMonthSymbols]
        arrayByAddingObjectsFromArray:self.shortMonthSymbols] arrayByAddingObjectsFromArray:self.shortStandaloneMonthSymbols];
    NSArray *weekdayWords = [[[self.weekdaySymbols arrayByAddingObjectsFromArray:self.standaloneWeekdaySymbols]
        arrayByAddingObjectsFromArray:self.shortWeekdaySymbols] arrayByAddingObjectsFromArray:self.shortStandaloneWeekdaySymbols];
    /* numeric fields followed directly by another numeric field take only their width */
    NSMutableArray *tokens = [NSMutableArray array];
    each_token(self.dateFormat, ^(unichar l, int n, NSString *lit) {
        [tokens addObject:@[ @(l), @(n), lit ?: @"" ]];
    });
    NSString *numeric = @"yYuMLdDhHkKmsSwWFeQqc";
    for (NSUInteger ti = 0; ti < tokens.count && ok; ti++) {
        unichar l = (unichar)[tokens[ti][0] intValue];
        int n = [tokens[ti][1] intValue];
        NSString *lit = tokens[ti][2];
        if (!l) {
            for (NSUInteger k = 0; k < lit.length && ok; k++) {
                unichar c = [lit characterAtIndex:k];
                BOOL space = c == ' ' || c == 0x202f || c == 0xa0;
                if (space) {
                    /* any run of spaces (or none, when lenient) */
                    NSUInteger before = pos;
                    while (pos < string.length && ([string characterAtIndex:pos] == ' ' || [string characterAtIndex:pos] == 0x202f ||
                                                   [string characterAtIndex:pos] == 0xa0))
                        pos++;
                    if (pos == before && !lenient) ok = NO;
                    continue;
                }
                if (pos < string.length && [string characterAtIndex:pos] == c) pos++;
                else if (lenient && pos < string.length && is_punct(c) && is_punct([string characterAtIndex:pos])) pos++;
                else if (!lenient) ok = NO;
            }
            continue;
        }
        BOOL nextNumeric = NO;
        if (ti + 1 < tokens.count) {
            unichar nl = (unichar)[tokens[ti + 1][0] intValue];
            int nn = [tokens[ti + 1][1] intValue];
            nextNumeric = nl && [numeric rangeOfString:[NSString stringWithFormat:@"%C", nl]].location != NSNotFound &&
                          !((nl == 'M' || nl == 'L') && nn >= 3);
        }
        int width = nextNumeric ? n : 9;
        if (nextNumeric && (l == 'y' || l == 'u') && n <= 2) width = n == 1 ? 4 : 2;
        long v;
        NSInteger idx;
        switch (l) {
        case 'y': case 'Y': case 'u': {
            NSUInteger start = pos;
            if (!read_number(string, &pos, width, &v, l == 'u')) { ok = NO; break; }
            year = v;
            /* "yy", or leniently any year written in two digits ("3/5/24") */
            twoDigitYear = (n == 2 && v < 100) || (lenient && l == 'y' && n == 1 && pos - start == 2);
            break;
        }
        case 'M': case 'L':
            if (n >= 3) {
                NSUInteger save = pos;
                if (match_word(string, &pos, monthWords, &idx)) month = idx % 12 + 1;
                else if (englishWords && (match_word(string, &pos, array_of(kMonths, 12), &idx) ||
                                          match_word(string, &pos, array_of(kShortMonths, 12), &idx)))
                    month = idx + 1;
                else { pos = save; ok = NO; }
                if (ok && n == 3 && pos < string.length && [string characterAtIndex:pos] == '.') pos++;
            } else if (read_number(string, &pos, width < 2 ? width : 2, &v, NO) && (lenient ? v >= 1 : v >= 1 && v <= 12))
                month = v;   /* leniently, month 13 is January of the next year */
            else ok = NO;
            break;
        case 'd':
            if (read_number(string, &pos, width < 2 ? width : 2, &v, NO) && v >= 1 && v <= 31) day = v;
            else ok = NO;
            break;
        case 'D':
            if (read_number(string, &pos, width < 3 ? width : 3, &v, NO)) yday = v - 1;
            else ok = NO;
            break;
        case 'E': case 'e': case 'c':
            if ((l != 'E' && n <= 2)) { if (!read_number(string, &pos, 1, &v, NO)) ok = NO; break; }
            if (!match_word(string, &pos, weekdayWords, &idx) &&
                !(englishWords && (match_word(string, &pos, array_of(kWeekdays, 7), &idx) ||
                                   match_word(string, &pos, array_of(kShortWeekdays, 7), &idx) ||
                                   match_word(string, &pos, array_of(kShorterWeekdays, 7), &idx))))
                ok = NO;
            break;
        case 'a': {
            if (match_word(string, &pos, @[ am, pmSym, @"a.m.", @"p.m.", @"am", @"pm" ], &idx)) pm = (idx == 1 || idx == 3 || idx == 5);
            else ok = NO;
            break;
        }
        case 'h': case 'K': case 'H': case 'k': case 'j':
            if (read_number(string, &pos, width < 2 ? width : 2, &v, NO) && v <= 24) hour = (l == 'k' && v == 24) ? 0 : v;
            else ok = NO;
            break;
        case 'm':
            if (read_number(string, &pos, width < 2 ? width : 2, &v, NO) && v < 60) minute = v;
            else ok = NO;
            break;
        case 's':
            if (read_number(string, &pos, width < 2 ? width : 2, &v, NO) && v <= 60) second = v;
            else ok = NO;
            break;
        case 'S': {
            NSUInteger start = pos;
            if (!read_number(string, &pos, nextNumeric ? n : 9, &v, NO)) { ok = NO; break; }
            frac = (double)v / pow(10, (double)(pos - start));
            break;
        }
        case 'z': case 'Z': case 'X': case 'x': case 'O': case 'V': case 'v': {
            NSInteger off;
            NSTimeZone *tz = nil;
            if (!read_zone(string, &pos, &off, &tz)) { ok = NO; break; }
            offset = off;
            zone = tz;
            break;
        }
        case 'G':
            if (!match_word(string, &pos, @[ @"AD", @"BC", @"Anno Domini", @"Before Christ" ], &idx)) ok = NO;
            break;
        case 'Q': case 'q':
            if (n <= 2) { if (!read_number(string, &pos, 1, &v, NO)) ok = NO; }
            else if (!match_word(string, &pos, @[ @"Q1", @"Q2", @"Q3", @"Q4", @"1st quarter", @"2nd quarter", @"3rd quarter", @"4th quarter" ], &idx))
                ok = NO;
            break;
        default:
            if (!read_number(string, &pos, width, &v, NO)) ok = NO;
            break;
        }
    }
    if (!ok) return nil;
    if (lenient) while (pos < string.length && [string characterAtIndex:pos] == ' ') pos++;
    if (pos != string.length) return nil;
    if (pm == 1 && hour < 12) hour += 12;
    if (pm == 0 && hour == 12) hour = 0;
    if (twoDigitYear) {
        long startYear = fields_for(self.twoDigitStartDate, [NSTimeZone timeZoneWithName:@"GMT"]).year;
        long century = startYear - startYear % 100;
        year += century;
        if (year < startYear) year += 100;
    }
    /* strictly, a date that does not exist (30 February) is not read */
    if (!lenient && yday < 0) {
        static const int days[] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
        BOOL leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
        if (day > days[month - 1] + (month == 2 && leap)) return nil;
    }
    struct tm tmv = {0};
    tmv.tm_year = (int)year - 1900;
    tmv.tm_mon = (int)month - 1;
    tmv.tm_mday = (int)day;
    if (yday >= 0) { tmv.tm_mon = 0; tmv.tm_mday = (int)yday + 1; }
    tmv.tm_hour = (int)hour;
    tmv.tm_min = (int)minute;
    tmv.tm_sec = (int)second;
    double local = (double)timegm(&tmv) + frac;
    if (offset != NSIntegerMin) return [NSDate dateWithTimeIntervalSince1970:local - (double)offset];
    NSTimeZone *tz = zone ?: self.timeZone;
    /* the zone's offset at that local time: guess, then correct once */
    NSInteger off = [tz secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:local]];
    off = [tz secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:local - (double)off]];
    return [NSDate dateWithTimeIntervalSince1970:local - (double)off];
}
- (BOOL)getObjectValue:(id _Nullable *)obj forString:(NSString *)string range:(NSRange *)rangep error:(NSError **)error {
    NSString *s = rangep ? [string substringWithRange:*rangep] : string;
    NSDate *d = [self dateFromString:s];
    if (obj) *obj = d;
    if (!d && error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:2048 userInfo:nil];
    return d != nil;
}
- (BOOL)getObjectValue:(id _Nullable *)obj forString:(NSString *)string errorDescription:(NSString **)error {
    NSDate *d = [self dateFromString:string];
    if (obj) *obj = d;
    if (!d && error) *error = @"Invalid date";
    return d != nil;
}
@end

/* ---- numbers in words, for the spell-out styles ---- */

static NSString *spell(long v) {
    static NSString *const ones[] = {@"zero", @"one", @"two", @"three", @"four", @"five", @"six", @"seven", @"eight",
                                     @"nine", @"ten", @"eleven", @"twelve", @"thirteen", @"fourteen", @"fifteen",
                                     @"sixteen", @"seventeen", @"eighteen", @"nineteen"};
    static NSString *const tens[] = {@"", @"", @"twenty", @"thirty", @"forty", @"fifty", @"sixty", @"seventy", @"eighty", @"ninety"};
    if (v < 0) return [@"minus " stringByAppendingString:spell(-v)];
    if (v < 20) return ones[v];
    if (v < 100) return v % 10 ? [NSString stringWithFormat:@"%@-%@", tens[v / 10], ones[v % 10]] : tens[v / 10];
    if (v < 1000)
        return v % 100 ? [NSString stringWithFormat:@"%@ hundred %@", ones[v / 100], spell(v % 100)]
                       : [NSString stringWithFormat:@"%@ hundred", ones[v / 100]];
    static const long scales[] = {1000000000000L, 1000000000L, 1000000L, 1000L};
    static NSString *const names[] = {@"trillion", @"billion", @"million", @"thousand"};
    for (int i = 0; i < 4; i++)
        if (v >= scales[i])
            return v % scales[i] ? [NSString stringWithFormat:@"%@ %@ %@", spell(v / scales[i]), names[i], spell(v % scales[i])]
                                 : [NSString stringWithFormat:@"%@ %@", spell(v / scales[i]), names[i]];
    return [NSString stringWithFormat:@"%ld", v];
}

static NSString *grouped(unsigned long long v) {
    char digits[32], out[48];
    snprintf(digits, sizeof digits, "%llu", v);
    size_t n = strlen(digits), k = 0;
    for (size_t i = 0; i < n; i++) {
        if (i && (n - i) % 3 == 0) out[k++] = ',';
        out[k++] = digits[i];
    }
    out[k] = 0;
    return [NSString stringWithUTF8String:out];
}

/* ---- NSByteCountFormatter ---------------------------------------------------------------- */

@implementation NSByteCountFormatter
@synthesize allowedUnits = _allowedUnits, countStyle = _countStyle, allowsNonnumericFormatting = _allowsNonnumericFormatting,
            includesUnit = _includesUnit, includesCount = _includesCount, includesActualByteCount = _includesActualByteCount,
            adaptive = _adaptive, zeroPadsFractionDigits = _zeroPadsFractionDigits, formattingContext = _formattingContext;
- (instancetype)init {
    if ((self = [super init])) {
        _allowsNonnumericFormatting = YES;
        _includesUnit = YES;
        _includesCount = YES;
        _adaptive = YES;
    }
    return self;
}
+ (NSString *)stringFromByteCount:(long long)count countStyle:(NSByteCountFormatterCountStyle)style {
    NSByteCountFormatter *f = [self new];
    f.countStyle = style;
    return [f stringFromByteCount:count];
}
- (NSString *)stringFromByteCount:(long long)count {
    static NSString *const units[] = {@"bytes", @"KB", @"MB", @"GB", @"TB", @"PB", @"EB", @"ZB", @"YB"};
    double base = (_countStyle == NSByteCountFormatterCountStyleMemory || _countStyle == NSByteCountFormatterCountStyleBinary) ? 1024 : 1000;
    NSByteCountFormatterUnits allowed = _allowedUnits ? _allowedUnits : NSByteCountFormatterUseAll;
    BOOL ok[9];
    for (int i = 0; i < 9; i++) ok[i] = i < 8 ? (allowed & (1u << i)) != 0 : (allowed & NSByteCountFormatterUseYBOrHigher) != 0;
    unsigned long long mag = count < 0 ? (unsigned long long)(-(count + 1)) + 1 : (unsigned long long)count;
    /* the largest allowed unit the count reaches, else the smallest allowed */
    int unit = -1;
    for (int i = 0; i < 9; i++)
        if (ok[i] && (double)mag >= pow(base, i)) unit = i;
    if (unit < 0)
        for (int i = 0; i < 9; i++)
            if (ok[i]) { unit = i; break; }
    if (unit < 0) unit = 0;
    if (count == 0 && _allowsNonnumericFormatting && _includesCount && _includesUnit) {
        int z = ok[1] ? 1 : unit;
        return [NSString stringWithFormat:@"Zero %@", z == 0 ? @"bytes" : units[z]];
    }
    static const int adaptiveDigits[] = {0, 0, 1, 2, 2, 2, 2, 2, 2};
    int digits = _adaptive ? adaptiveDigits[unit] : (unit == 0 ? 0 : 1);
    double value = (double)mag / pow(base, unit);
    double scale = pow(10, digits);
    double rounded = round(value * scale) / scale;
    /* 999.95 KB rounds up into the next unit */
    if (rounded >= base && unit < 8 && ok[unit + 1]) {
        unit++;
        digits = _adaptive ? adaptiveDigits[unit] : 1;
        value = (double)mag / pow(base, unit);
        scale = pow(10, digits);
        rounded = round(value * scale) / scale;
    }
    NSString *number;
    if (unit == 0) {
        number = grouped(mag);
    } else {
        char buf[64];
        snprintf(buf, sizeof buf, "%.*f", digits, rounded);
        if (!_zeroPadsFractionDigits && strchr(buf, '.')) {
            size_t l = strlen(buf);
            while (l && buf[l - 1] == '0') buf[--l] = 0;
            if (l && buf[l - 1] == '.') buf[--l] = 0;
        }
        char *dot = strchr(buf, '.');
        unsigned long long whole = strtoull(buf, NULL, 10);
        number = [grouped(whole) stringByAppendingString:dot ? [NSString stringWithUTF8String:dot] : @""];
    }
    if (count < 0) number = [@"-" stringByAppendingString:number];
    NSString *name = unit == 0 ? (mag == 1 ? @"byte" : @"bytes") : units[unit];
    NSString *s;
    if (_includesCount && _includesUnit) s = [NSString stringWithFormat:@"%@ %@", number, name];
    else if (_includesCount) s = number;
    else s = name;
    if (_includesActualByteCount && unit > 0)
        s = [s stringByAppendingFormat:@" (%@%@ bytes)", count < 0 ? @"-" : @"", grouped(mag)];
    return s;
}
- (NSString *)stringForObjectValue:(id)obj {
    return [obj respondsToSelector:@selector(longLongValue)] ? [self stringFromByteCount:[obj longLongValue]] : nil;
}
- (id)copyWithZone:(NSZone *)zone {
    NSByteCountFormatter *f = [[self class] new];
    f.allowedUnits = _allowedUnits;
    f.countStyle = _countStyle;
    f.allowsNonnumericFormatting = _allowsNonnumericFormatting;
    f.includesUnit = _includesUnit;
    f.includesCount = _includesCount;
    f.includesActualByteCount = _includesActualByteCount;
    f.adaptive = _adaptive;
    f.zeroPadsFractionDigits = _zeroPadsFractionDigits;
    return f;
}
@end

/* ---- NSDateComponentsFormatter -------------------------------------------------------------- */

/* units, largest first: years, months, weeks, days, hours, minutes, seconds */
static const NSCalendarUnit kUnitFlags[] = {NSCalendarUnitYear, NSCalendarUnitMonth, NSCalendarUnitWeekOfMonth,
                                            NSCalendarUnitDay, NSCalendarUnitHour, NSCalendarUnitMinute, NSCalendarUnitSecond};
static const double kUnitSeconds[] = {365 * 86400.0, 30 * 86400.0, 7 * 86400.0, 86400, 3600, 60, 1};

static NSString *unit_name(int u, long v, NSDateComponentsFormatterUnitsStyle style) {
    static NSString *const full[] = {@"year", @"month", @"week", @"day", @"hour", @"minute", @"second"};
    static NSString *const shortSingular[] = {@"yr", @"mth", @"wk", @"day", @"hr", @"min", @"sec"};
    static NSString *const shortPlural[] = {@"yrs", @"mths", @"wks", @"days", @"hr", @"min", @"sec"};
    static NSString *const abbrev[] = {@"y", @"mo", @"w", @"d", @"h", @"m", @"s"};
    static NSString *const brief[] = {@"yr", @"mth", @"wk", @"d", @"hr", @"min", @"sec"};
    BOOL one = v == 1 || v == -1;
    switch (style) {
    case NSDateComponentsFormatterUnitsStyleAbbreviated: return abbrev[u];
    case NSDateComponentsFormatterUnitsStyleBrief: return brief[u];
    case NSDateComponentsFormatterUnitsStyleShort: return one ? shortSingular[u] : shortPlural[u];
    default: return one ? full[u] : [full[u] stringByAppendingString:@"s"];
    }
}

@implementation NSDateComponentsFormatter
@synthesize unitsStyle = _unitsStyle, allowedUnits = _allowedUnits, zeroFormattingBehavior = _zeroFormattingBehavior,
            calendar = _calendar, referenceDate = _referenceDate, allowsFractionalUnits = _allowsFractionalUnits,
            maximumUnitCount = _maximumUnitCount, collapsesLargestUnit = _collapsesLargestUnit,
            includesApproximationPhrase = _includesApproximationPhrase,
            includesTimeRemainingPhrase = _includesTimeRemainingPhrase, formattingContext = _formattingContext;
- (instancetype)init {
    if ((self = [super init])) _zeroFormattingBehavior = NSDateComponentsFormatterZeroFormattingBehaviorDefault;
    return self;
}
- (NSString *)stringFromTimeInterval:(NSTimeInterval)ti {
    if (isnan(ti) || isinf(ti)) return nil;
    NSCalendarUnit allowed = _allowedUnits;
    if (!allowed)
        allowed = NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitWeekOfMonth | NSCalendarUnitDay |
                  NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond;
    int use[7], nuse = 0;
    for (int u = 0; u < 7; u++)
        if (allowed & kUnitFlags[u]) use[nuse++] = u;
    if (!nuse) return nil;
    BOOL neg = ti < 0;
    double rest = fabs(ti);
    /* round to the smallest allowed unit */
    double smallest = kUnitSeconds[use[nuse - 1]];
    rest = round(rest / smallest) * smallest;
    long values[7] = {0};
    for (int i = 0; i < nuse; i++) {
        double us = kUnitSeconds[use[i]];
        values[i] = (long)floor(rest / us + 1e-9);
        rest -= (double)values[i] * us;
    }
    NSDateComponentsFormatterUnitsStyle style = _unitsStyle;
    NSDateComponentsFormatterZeroFormattingBehavior z = _zeroFormattingBehavior;
    BOOL positional = style == NSDateComponentsFormatterUnitsStylePositional;
    if (z == NSDateComponentsFormatterZeroFormattingBehaviorDefault)
        z = positional ? NSDateComponentsFormatterZeroFormattingBehaviorDropLeading : NSDateComponentsFormatterZeroFormattingBehaviorDropAll;
    /* which units to show */
    BOOL show[7];
    int first = -1, last = -1;
    for (int i = 0; i < nuse; i++) {
        show[i] = YES;
        if (values[i]) {
            if (first < 0) first = i;
            last = i;
        }
    }
    if (!(z & NSDateComponentsFormatterZeroFormattingBehaviorPad)) {
        for (int i = 0; i < nuse; i++) {
            if (values[i]) continue;
            if ((z & NSDateComponentsFormatterZeroFormattingBehaviorDropLeading) && (first < 0 || i < first)) show[i] = NO;
            if ((z & NSDateComponentsFormatterZeroFormattingBehaviorDropTrailing) && last >= 0 && i > last) show[i] = NO;
            if ((z & NSDateComponentsFormatterZeroFormattingBehaviorDropMiddle) && first >= 0 && i > first && i < last) show[i] = NO;
        }
        if (positional) /* a clock keeps its minutes and seconds */
            for (int i = 0; i < nuse; i++)
                if ((use[i] == 5 || use[i] == 6) && use[nuse - 1] >= 5 && i >= nuse - 2) show[i] = YES;
    }
    int nshow = 0;
    for (int i = 0; i < nuse; i++) nshow += show[i];
    if (!nshow) show[nuse - 1] = YES; /* all zero: the smallest unit, as 0 */
    if (_maximumUnitCount > 0) {
        int kept = 0;
        for (int i = 0; i < nuse; i++)
            if (show[i] && (values[i] || positional)) {
                if (kept >= (int)_maximumUnitCount) show[i] = NO;
                else kept++;
            } else if (show[i] && !positional && kept >= (int)_maximumUnitCount) show[i] = NO;
    }
    NSMutableString *out = [NSMutableString string];
    if (positional) {
        BOOL firstShown = YES;
        for (int i = 0; i < nuse; i++) {
            if (!show[i]) continue;
            int u = use[i];
            if (u <= 3) { /* days and larger: "1d 2:03:04" */
                [out appendFormat:@"%ld%@ ", values[i], unit_name(u, values[i], NSDateComponentsFormatterUnitsStyleAbbreviated)];
                continue;
            }
            if (!firstShown || out.length) [out appendString:out.length && ![out hasSuffix:@" "] ? @":" : @""];
            BOOL padIt = !firstShown || (z & NSDateComponentsFormatterZeroFormattingBehaviorPad) || [out hasSuffix:@" "];
            [out appendString:padIt ? pad(values[i], 2) : [NSString stringWithFormat:@"%ld", values[i]]];
            firstShown = NO;
        }
        NSString *trimmed = [out stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        out = [trimmed mutableCopy];
    } else {
        NSString *sep = style == NSDateComponentsFormatterUnitsStyleAbbreviated || style == NSDateComponentsFormatterUnitsStyleBrief ? @" " : @", ";
        NSMutableArray *parts = [NSMutableArray array];
        for (int i = 0; i < nuse; i++) {
            if (!show[i]) continue;
            int u = use[i];
            long v = values[i];
            NSString *num = style == NSDateComponentsFormatterUnitsStyleSpellOut ? spell(v) : [NSString stringWithFormat:@"%ld", v];
            NSString *name = unit_name(u, v, style == NSDateComponentsFormatterUnitsStyleSpellOut ? NSDateComponentsFormatterUnitsStyleFull : style);
            if (style == NSDateComponentsFormatterUnitsStyleAbbreviated || style == NSDateComponentsFormatterUnitsStyleBrief)
                [parts addObject:[num stringByAppendingString:name]];
            else
                [parts addObject:[NSString stringWithFormat:@"%@ %@", num, name]];
        }
        [out appendString:[parts componentsJoinedByString:sep]];
    }
    if (neg && ti <= -smallest / 2) [out insertString:@"-" atIndex:0];
    if (_includesApproximationPhrase) [out insertString:@"About " atIndex:0];
    if (_includesTimeRemainingPhrase) [out appendString:@" remaining"];
    return out;
}
- (NSString *)stringFromDate:(NSDate *)start toDate:(NSDate *)end {
    return [self stringFromTimeInterval:[end timeIntervalSinceDate:start]];
}
- (NSString *)stringForObjectValue:(id)obj {
    if ([obj isKindOfClass:[NSNumber class]]) return [self stringFromTimeInterval:[obj doubleValue]];
    return nil;
}
+ (NSString *)localizedStringFromTimeInterval:(NSTimeInterval)ti unitsStyle:(NSDateComponentsFormatterUnitsStyle)style {
    NSDateComponentsFormatter *f = [self new];
    f.unitsStyle = style;
    return [f stringFromTimeInterval:ti];
}
- (id)copyWithZone:(NSZone *)zone {
    NSDateComponentsFormatter *f = [[self class] new];
    f.unitsStyle = _unitsStyle;
    f.allowedUnits = _allowedUnits;
    f.zeroFormattingBehavior = _zeroFormattingBehavior;
    f.maximumUnitCount = _maximumUnitCount;
    f.allowsFractionalUnits = _allowsFractionalUnits;
    f.collapsesLargestUnit = _collapsesLargestUnit;
    f.includesApproximationPhrase = _includesApproximationPhrase;
    f.includesTimeRemainingPhrase = _includesTimeRemainingPhrase;
    return f;
}
@end

/* ---- NSRelativeDateTimeFormatter ------------------------------------------------------------------ */

@implementation NSRelativeDateTimeFormatter
@synthesize dateTimeStyle = _dateTimeStyle, unitsStyle = _unitsStyle, formattingContext = _formattingContext,
            calendar = _calendar, locale = _locale;
- (NSString *)_phrase:(long)v unit:(int)u {
    /* u: 0 years .. 6 seconds */
    if (_dateTimeStyle == NSRelativeDateTimeFormatterStyleNamed) {
        static NSString *const last[] = {@"last year", @"last month", @"last week", @"yesterday", nil, nil, nil};
        static NSString *const next[] = {@"next year", @"next month", @"next week", @"tomorrow", nil, nil, nil};
        static NSString *const now[] = {@"this year", @"this month", @"this week", @"today", @"this hour", @"this minute", @"now"};
        if (v == -1 && last[u]) return last[u];
        if (v == 1 && next[u]) return next[u];
        if (v == 0) return now[u];
    }
    long a = v < 0 ? -v : v;
    NSString *num, *name;
    switch (_unitsStyle) {
    case NSRelativeDateTimeFormatterUnitsStyleAbbreviated: {
        static NSString *const ab[] = {@"y", @"mo", @"w", @"d", @"h", @"m", @"s"};
        num = [NSString stringWithFormat:@"%ld%@", a, ab[u]];
        return v < 0 ? [num stringByAppendingString:@" ago"] : [@"in " stringByAppendingString:num];
    }
    case NSRelativeDateTimeFormatterUnitsStyleShort: {
        static NSString *const sh[] = {@"yr.", @"mo.", @"wk.", @"day", @"hr.", @"min.", @"sec."};
        name = sh[u];
        if (u == 3 && a != 1) name = @"days";
        num = [NSString stringWithFormat:@"%ld", a];
        break;
    }
    case NSRelativeDateTimeFormatterUnitsStyleSpellOut: {
        static NSString *const fu[] = {@"year", @"month", @"week", @"day", @"hour", @"minute", @"second"};
        name = a == 1 ? fu[u] : [fu[u] stringByAppendingString:@"s"];
        num = spell(a);
        break;
    }
    default: {
        static NSString *const fu[] = {@"year", @"month", @"week", @"day", @"hour", @"minute", @"second"};
        name = a == 1 ? fu[u] : [fu[u] stringByAppendingString:@"s"];
        num = [NSString stringWithFormat:@"%ld", a];
        break;
    }
    }
    return v < 0 ? [NSString stringWithFormat:@"%@ %@ ago", num, name] : [NSString stringWithFormat:@"in %@ %@", num, name];
}
- (NSString *)localizedStringFromTimeInterval:(NSTimeInterval)ti {
    double a = fabs(ti);
    int u;
    if (a < 60) u = 6;
    else if (a < 3600) u = 5;
    else if (a < 86400) u = 4;
    else if (a < 7 * 86400) u = 3;
    else if (a < 30 * 86400) u = 2;
    else if (a < 365 * 86400) u = 1;
    else u = 0;
    long v = (long)(a / kUnitSeconds[u]);
    return [self _phrase:ti < 0 ? -v : v unit:u];
}
- (NSString *)localizedStringForDate:(NSDate *)date relativeToDate:(NSDate *)ref {
    NSTimeInterval ti = [date timeIntervalSinceDate:ref];
    if (fabs(ti) >= 86400 && fabs(ti) < 7 * 86400) {
        /* days count calendar days, as a calendar would */
        NSTimeZone *tz = [NSTimeZone defaultTimeZone];
        Fields a = fields_for(date, tz), b = fields_for(ref, tz);
        struct tm x = {0}, y = {0};
        x.tm_year = a.year - 1900; x.tm_mon = a.month - 1; x.tm_mday = a.day;
        y.tm_year = b.year - 1900; y.tm_mon = b.month - 1; y.tm_mday = b.day;
        long days = (long)((timegm(&x) - timegm(&y)) / 86400);
        return [self _phrase:days unit:3];
    }
    return [self localizedStringFromTimeInterval:ti];
}
- (NSString *)stringForObjectValue:(id)obj {
    return [obj isKindOfClass:[NSDate class]] ? [self localizedStringForDate:obj relativeToDate:[NSDate date]] : nil;
}
- (id)copyWithZone:(NSZone *)zone {
    NSRelativeDateTimeFormatter *f = [[self class] new];
    f.dateTimeStyle = _dateTimeStyle;
    f.unitsStyle = _unitsStyle;
    return f;
}
@end
