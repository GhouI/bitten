/* NSDateComponents and NSCalendar. Every calendar here counts as the
 * Gregorian one does. */
#import "FoundationInternal.h"
#include <math.h>

static const NSInteger BNDateComponentUndefined = NSIntegerMax;

static void bn_civil_from_days(int64_t z, NSInteger *y, NSInteger *m, NSInteger *d, NSInteger *wday) {
    /* 1970-01-01 was Thursday (5 in Sunday=1..Saturday=7). */
    int64_t wd = (z + 4) % 7;
    if (wd < 0) wd += 7;
    if (wday) *wday = (NSInteger)(wd + 1);
    z += 719468;
    int64_t era = (z >= 0 ? z : z - 146096) / 146097;
    uint64_t doe = (uint64_t)(z - era * 146097);
    uint64_t yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    int64_t yr = (int64_t)yoe + era * 400;
    uint64_t doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    uint64_t mp = (5 * doy + 2) / 153;
    uint64_t day = doy - (153 * mp + 2) / 5 + 1;
    uint64_t mon = mp < 10 ? mp + 3 : mp - 9;
    yr += (mon <= 2);
    if (y) *y = (NSInteger)yr;
    if (m) *m = (NSInteger)mon;
    if (d) *d = (NSInteger)day;
}

static int64_t bn_days_from_civil(int64_t y, int64_t m, int64_t d) {
    y -= (m <= 2);
    int64_t era = (y >= 0 ? y : y - 399) / 400;
    uint64_t yoe = (uint64_t)(y - era * 400);
    uint64_t doy = (153 * (uint64_t)(m + (m > 2 ? -3 : 9)) + 2) / 5 + (uint64_t)d - 1;
    uint64_t doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + (int64_t)doe - 719468;
}

static NSInteger bn_weekday_from_days(int64_t z) {
    /* 1970-01-01 was Thursday (5 in Sunday=1..Saturday=7). */
    int64_t wd = (z + 4) % 7;
    if (wd < 0) wd += 7;
    return (NSInteger)(wd + 1);
}

static BOOL bn_is_week_unit(NSCalendarUnit u) {
    return u == NSCalendarUnitWeekOfMonth || u == NSCalendarUnitWeekOfYear || u == (1UL << 8);
}

static NSUInteger bn_ordinality_in_days(NSCalendarUnit smaller, NSUInteger day1,
                                        NSInteger hr, NSInteger mn, NSInteger sc, NSInteger ns) {
    NSUInteger d0 = day1 - 1;
    switch (smaller) {
    case NSCalendarUnitDay: return day1;
    case NSCalendarUnitHour: return d0 * 24 + (NSUInteger)hr + 1;
    case NSCalendarUnitMinute: return (d0 * 24 + (NSUInteger)hr) * 60 + (NSUInteger)mn + 1;
    case NSCalendarUnitSecond: return ((d0 * 24 + (NSUInteger)hr) * 60 + (NSUInteger)mn) * 60 + (NSUInteger)sc + 1;
    case NSCalendarUnitNanosecond: {
        uint64_t secs = ((uint64_t)d0 * 24 + (uint64_t)hr) * 3600 + (uint64_t)mn * 60 + (uint64_t)sc;
        if (secs > (UINT64_MAX - 1 - (uint64_t)ns) / 1000000000ULL) return NSNotFound;
        return (NSUInteger)(secs * 1000000000ULL + (uint64_t)ns + 1);
    }
    default: return NSNotFound;
    }
}

@implementation NSDateComponents
- (instancetype)init {
    if ((self = [super init])) {
        _era = _year = _month = _day = _hour = _minute = _second = _nanosecond = BNDateComponentUndefined;
        _weekday = _weekdayOrdinal = _quarter = _weekOfMonth = _weekOfYear = _yearForWeekOfYear = _dayOfYear = BNDateComponentUndefined;
    }
    return self;
}
- (NSInteger)valueForComponent:(NSCalendarUnit)u {
    switch (u) {
    case NSCalendarUnitEra: return _era;
    case NSCalendarUnitYear: return _year;
    case NSCalendarUnitMonth: return _month;
    case NSCalendarUnitDay: return _day;
    case NSCalendarUnitHour: return _hour;
    case NSCalendarUnitMinute: return _minute;
    case NSCalendarUnitSecond: return _second;
    case NSCalendarUnitWeekday: return _weekday;
    case NSCalendarUnitWeekdayOrdinal: return _weekdayOrdinal;
    case NSCalendarUnitQuarter: return _quarter;
    case NSCalendarUnitWeekOfMonth: return _weekOfMonth;
    case NSCalendarUnitWeekOfYear: return _weekOfYear;
    case NSCalendarUnitYearForWeekOfYear: return _yearForWeekOfYear;
    case NSCalendarUnitNanosecond: return _nanosecond;
    case NSCalendarUnitDayOfYear: return _dayOfYear;
    default: return BNDateComponentUndefined;
    }
}
- (void)setValue:(NSInteger)v forComponent:(NSCalendarUnit)u {
    switch (u) {
    case NSCalendarUnitEra: _era = v; break;
    case NSCalendarUnitYear: _year = v; break;
    case NSCalendarUnitMonth: _month = v; break;
    case NSCalendarUnitDay: _day = v; break;
    case NSCalendarUnitHour: _hour = v; break;
    case NSCalendarUnitMinute: _minute = v; break;
    case NSCalendarUnitSecond: _second = v; break;
    case NSCalendarUnitWeekday: _weekday = v; break;
    case NSCalendarUnitWeekdayOrdinal: _weekdayOrdinal = v; break;
    case NSCalendarUnitQuarter: _quarter = v; break;
    case NSCalendarUnitWeekOfMonth: _weekOfMonth = v; break;
    case NSCalendarUnitWeekOfYear: _weekOfYear = v; break;
    case NSCalendarUnitYearForWeekOfYear: _yearForWeekOfYear = v; break;
    case NSCalendarUnitNanosecond: _nanosecond = v; break;
    case NSCalendarUnitDayOfYear: _dayOfYear = v; break;
    default: break;
    }
}
- (id)copyWithZone:(NSZone *)zone {
    NSDateComponents *c = [[NSDateComponents alloc] init];
    c.calendar = _calendar; c.timeZone = _timeZone;
    c.era = _era; c.year = _year; c.month = _month; c.day = _day;
    c.hour = _hour; c.minute = _minute; c.second = _second; c.nanosecond = _nanosecond;
    c.weekday = _weekday; c.weekdayOrdinal = _weekdayOrdinal; c.quarter = _quarter;
    c.weekOfMonth = _weekOfMonth; c.weekOfYear = _weekOfYear; c.yearForWeekOfYear = _yearForWeekOfYear;
    c.dayOfYear = _dayOfYear;
    c.leapMonth = _leapMonth;
    return c;
}
- (NSDate *)date {
    return [_calendar dateFromComponents:self];
}
/* The older name of the week of the year. */
- (NSInteger)week { return _weekOfYear; }
- (void)setWeek:(NSInteger)v { _weekOfYear = v; }
- (BOOL)isEqual:(id)other {
    if (self == other) return YES;
    if (![other isKindOfClass:[NSDateComponents class]]) return NO;
    NSDateComponents *o = other;
    for (NSCalendarUnit u = NSCalendarUnitEra; u <= NSCalendarUnitDayOfYear; u <<= 1)
        if ([self valueForComponent:u] != [o valueForComponent:u]) return NO;
    return _leapMonth == o.leapMonth && (_calendar == o.calendar || [_calendar isEqual:o.calendar]) &&
           (_timeZone == o.timeZone || [_timeZone isEqual:o.timeZone]);
}
- (NSUInteger)hash {
    NSUInteger h = 17;
    for (NSCalendarUnit u = NSCalendarUnitEra; u <= NSCalendarUnitDayOfYear; u <<= 1) h = h * 31 + (NSUInteger)[self valueForComponent:u];
    return h;
}
/* Whether they name a date that exists: made into one, it has them all. */
- (BOOL)isValidDateInCalendar:(NSCalendar *)calendar {
    NSDate *date = [calendar dateFromComponents:self];
    if (!date) return NO;
    calendar = [calendar copy];
    if (_timeZone) calendar.timeZone = _timeZone;
    for (NSCalendarUnit u = NSCalendarUnitEra; u <= NSCalendarUnitDayOfYear; u <<= 1) {
        NSInteger want = [self valueForComponent:u];
        if (want == BNDateComponentUndefined || (u == NSCalendarUnitNanosecond && want >= 0 && want < 1000000000)) continue;
        if ([calendar component:u fromDate:date] != want) return NO;
    }
    return YES;
}
- (BOOL)isValidDate { return [self isValidDateInCalendar:_calendar]; }
@end

NSCalendarIdentifier const NSCalendarIdentifierGregorian = @"gregorian";
NSCalendarIdentifier const NSCalendarIdentifierBuddhist = @"buddhist";
NSCalendarIdentifier const NSCalendarIdentifierChinese = @"chinese";
NSCalendarIdentifier const NSCalendarIdentifierCoptic = @"coptic";
NSCalendarIdentifier const NSCalendarIdentifierEthiopicAmeteMihret = @"ethiopic";
NSCalendarIdentifier const NSCalendarIdentifierEthiopicAmeteAlem = @"ethiopic-amete-alem";
NSCalendarIdentifier const NSCalendarIdentifierHebrew = @"hebrew";
NSCalendarIdentifier const NSCalendarIdentifierISO8601 = @"iso8601";
NSCalendarIdentifier const NSCalendarIdentifierIndian = @"indian";
NSCalendarIdentifier const NSCalendarIdentifierIslamic = @"islamic";
NSCalendarIdentifier const NSCalendarIdentifierIslamicCivil = @"islamic-civil";
NSCalendarIdentifier const NSCalendarIdentifierJapanese = @"japanese";
NSCalendarIdentifier const NSCalendarIdentifierPersian = @"persian";
NSCalendarIdentifier const NSCalendarIdentifierRepublicOfChina = @"roc";
NSCalendarIdentifier const NSCalendarIdentifierIslamicTabular = @"islamic-tbla";
NSCalendarIdentifier const NSCalendarIdentifierIslamicUmmAlQura = @"islamic-umalqura";

NSString *const NSGregorianCalendar = @"gregorian";
NSString *const NSBuddhistCalendar = @"buddhist";
NSString *const NSChineseCalendar = @"chinese";
NSString *const NSHebrewCalendar = @"hebrew";
NSString *const NSIslamicCalendar = @"islamic";
NSString *const NSIslamicCivilCalendar = @"islamic-civil";
NSString *const NSJapaneseCalendar = @"japanese";
NSString *const NSRepublicOfChinaCalendar = @"roc";
NSString *const NSPersianCalendar = @"persian";
NSString *const NSIndianCalendar = @"indian";
NSString *const NSISO8601Calendar = @"iso8601";

/* The first day of the week, and how many of a year's days its first week
 * needs, by region (CLDR's week data; Monday and 1 where it says nothing). */
static BOOL listed(NSString *region, const char *list) { return region.length == 2 && strstr(list, region.UTF8String) != NULL; }
static NSUInteger first_weekday(NSString *region) {
    if (!region.length || listed(region, "AG AS BD BR BS BT BW BZ CA CO DM DO ET GT GU HK HN ID IL IN JM JP KE KH KR LA MH MM MO MT MX MZ NI NP PA PE PH PK PR PT PY SA SG SV TH TT TW UM US VE VI WS YE ZA ZW")) return 1;
    if (listed(region, "AF BH DJ DZ EG IQ IR JO KW LY OM QA SD SY")) return 7;
    return region.length == 2 && [region isEqualToString:@"MV"] ? 6 : 2;
}
static NSUInteger minimum_days(NSString *region) {
    return listed(region, "AD AN AT AX BE BG CH CZ DE DK ES FI FJ FO FR GB GF GG GI GP GR HU IE IM IS IT JE LI LT LU MC MQ NL NO PL RE RU SE SJ SK SM VA") ? 4 : 1;
}
/* The first and last day of the weekend. */
static void weekend_of(NSString *region, NSInteger *first, NSInteger *last) {
    *first = 7, *last = 1;
    if (listed(region, "BH DZ EG IL IQ JO KW LY OM QA SA SD SY YE")) *first = 6, *last = 7;
    else if (listed(region, "AF")) *first = 5, *last = 6;
    else if (listed(region, "IR")) *first = *last = 6;
    else if (listed(region, "IN UG")) *first = *last = 1;
}

/* A date taken apart: a day counted from 1970, and the time in it. */
struct wall { int64_t day; int32_t second, nanosecond; };
struct civil { NSInteger year, month, day; };
static struct civil civil_of(int64_t day) {
    struct civil c;
    bn_civil_from_days(day, &c.year, &c.month, &c.day, NULL);
    return c;
}
static int64_t floor_div(int64_t a, int64_t b) { return a >= 0 ? a / b : -((-a + b - 1) / b); }
/* Any month number, counted on into other years. */
static int64_t month_start(int64_t year, int64_t month) {
    int64_t years = floor_div(month - 1, 12);
    return bn_days_from_civil(year + years, month - years * 12, 1);
}
static NSInteger month_length(int64_t year, int64_t month) { return (NSInteger)(month_start(year, month + 1) - month_start(year, month)); }

#define ALL_WEEKS (NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear | (1UL << 8))
#define DAY_UNITS (NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitWeekday | \
                   NSCalendarUnitWeekdayOrdinal | NSCalendarUnitQuarter | ALL_WEEKS | NSCalendarUnitYearForWeekOfYear | NSCalendarUnitDayOfYear)
static BOOL set(NSInteger v) { return v != BNDateComponentUndefined; }
static NSInteger or(NSInteger v, NSInteger otherwise) { return set(v) ? v : otherwise; }

@implementation NSCalendar {
    NSString *_identifier;
    NSLocale *_locale;
    NSTimeZone *_timeZone;
    NSUInteger _firstWeekday, _minimumDaysInFirstWeek;
}
/* Each caller gets one of its own, which it may change. */
+ (NSCalendar *)currentCalendar { return [[self alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian]; }
+ (NSCalendar *)autoupdatingCurrentCalendar { return [self currentCalendar]; }
+ (NSCalendar *)calendarWithIdentifier:(NSCalendarIdentifier)ident { return [[self alloc] initWithCalendarIdentifier:ident]; }
- (instancetype)initWithCalendarIdentifier:(NSCalendarIdentifier)ident {
    if ((self = [super init])) {
        _identifier = [ident copy] ?: NSCalendarIdentifierGregorian;
        _timeZone = [NSTimeZone defaultTimeZone];
        self.locale = [NSLocale currentLocale];
    }
    return self;
}
- (instancetype)init { return [self initWithCalendarIdentifier:NSCalendarIdentifierGregorian]; }
- (NSCalendarIdentifier)calendarIdentifier { return _identifier; }
- (NSLocale *)locale { return _locale; }
- (NSString *)_bn_region { return [_locale objectForKey:NSLocaleCountryCode]; }
- (void)setLocale:(NSLocale *)l {
    _locale = [l copy];
    BOOL iso = [_identifier isEqualToString:NSCalendarIdentifierISO8601];
    _firstWeekday = iso ? 2 : first_weekday([self _bn_region]);
    _minimumDaysInFirstWeek = iso ? 4 : minimum_days([self _bn_region]);
}
- (NSTimeZone *)timeZone { return _timeZone; }
- (void)setTimeZone:(NSTimeZone *)tz { _timeZone = [tz copy] ?: [NSTimeZone defaultTimeZone]; }
- (NSUInteger)firstWeekday { return _firstWeekday; }
- (void)setFirstWeekday:(NSUInteger)d { _firstWeekday = d; }
- (NSUInteger)minimumDaysInFirstWeek { return _minimumDaysInFirstWeek; }
- (void)setMinimumDaysInFirstWeek:(NSUInteger)d { _minimumDaysInFirstWeek = d; }
- (BOOL)isEqual:(id)other {
    if (self == other) return YES;
    if (![other isKindOfClass:[NSCalendar class]]) return NO;
    NSCalendar *o = other;
    return [_identifier isEqual:o->_identifier] && [_timeZone isEqual:o->_timeZone] && _firstWeekday == o->_firstWeekday &&
           _minimumDaysInFirstWeek == o->_minimumDaysInFirstWeek && (_locale == o->_locale || [_locale isEqual:o->_locale]);
}
- (NSUInteger)hash { return _identifier.hash ^ _firstWeekday; }

/* ---- between moments and wall-clock time ---- */

- (struct wall)_bn_wall:(NSDate *)date {
    double seconds = date.timeIntervalSince1970, whole = floor(seconds);
    int64_t local = (int64_t)whole + [_timeZone secondsFromGMTForDate:date];
    int64_t ns = (int64_t)((seconds - whole) * 1e9);
    struct wall w = {floor_div(local, 86400), 0, (int32_t)MIN(MAX(ns, 0), 999999999)};
    w.second = (int32_t)(local - w.day * 86400);
    return w;
}
/* The first moment with that wall-clock time. One that the clocks skip is
 * taken as far past the gap as it is into it. */
- (NSDate *)_bn_date:(struct wall)w zone:(NSTimeZone *)zone {
    double local = (double)w.day * 86400 + w.second;
    NSInteger before = [zone secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:local - 86400]];
    NSInteger after = [zone secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:local + 86400]];
    double at = local - before;
    if (before != after && [zone secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:at]] != before) {
        double other = local - after;
        if ([zone secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:other]] == after) at = other;
    }
    return [NSDate dateWithTimeIntervalSince1970:at + w.nanosecond * 1e-9];
}
- (NSDate *)_bn_date:(struct wall)w { return [self _bn_date:w zone:_timeZone]; }

/* ---- weeks ---- */

- (NSInteger)_bn_weekFirst { return _firstWeekday >= 1 && _firstWeekday <= 7 ? (NSInteger)_firstWeekday : 1; }
- (int64_t)_bn_weekStart:(int64_t)day { return day - (bn_weekday_from_days(day) - [self _bn_weekFirst] + 7) % 7; }
/* The start of the first week of what begins on `day`: a year or a month. */
- (int64_t)_bn_firstWeek:(int64_t)day {
    int64_t start = [self _bn_weekStart:day];
    return 7 - (day - start) >= (int64_t)_minimumDaysInFirstWeek ? start : start + 7;
}
- (NSInteger)_bn_weekYear:(int64_t)day {
    NSInteger year = civil_of(day).year;
    if (day < [self _bn_firstWeek:bn_days_from_civil(year, 1, 1)]) return year - 1;
    return day >= [self _bn_firstWeek:bn_days_from_civil(year + 1, 1, 1)] ? year + 1 : year;
}

/* ---- components ---- */

- (NSInteger)_bn_unit:(NSCalendarUnit)unit ofDay:(int64_t)day {
    struct civil c = civil_of(day);
    switch (unit) {
    case NSCalendarUnitEra: return c.year > 0;
    case NSCalendarUnitYear: return c.year > 0 ? c.year : 1 - c.year;
    case NSCalendarUnitMonth: return c.month;
    case NSCalendarUnitDay: return c.day;
    case NSCalendarUnitWeekday: return bn_weekday_from_days(day);
    case NSCalendarUnitWeekdayOrdinal: return (c.day - 1) / 7 + 1;
    case NSCalendarUnitQuarter: return (c.month - 1) / 3 + 1;
    case NSCalendarUnitDayOfYear: return (NSInteger)(day - bn_days_from_civil(c.year, 1, 1)) + 1;
    case NSCalendarUnitWeekOfMonth: return (NSInteger)floor_div(day - [self _bn_firstWeek:bn_days_from_civil(c.year, c.month, 1)], 7) + 1;
    case NSCalendarUnitYearForWeekOfYear: return [self _bn_weekYear:day];
    case 1UL << 8:
    case NSCalendarUnitWeekOfYear: return (NSInteger)(day - [self _bn_firstWeek:bn_days_from_civil([self _bn_weekYear:day], 1, 1)]) / 7 + 1;
    default: return BNDateComponentUndefined;
    }
}
- (NSDateComponents *)components:(NSCalendarUnit)units fromDate:(NSDate *)date {
    NSDateComponents *c = [NSDateComponents new];
    if (!date) return c;
    struct wall w = [self _bn_wall:date];
    for (NSCalendarUnit u = NSCalendarUnitEra; u <= NSCalendarUnitDayOfYear; u <<= 1)
        if ((units & u) && (u & DAY_UNITS)) [c setValue:[self _bn_unit:u ofDay:w.day] forComponent:u == 1UL << 8 ? NSCalendarUnitWeekOfYear : u];
    if (units & NSCalendarUnitHour) c.hour = w.second / 3600;
    if (units & NSCalendarUnitMinute) c.minute = w.second / 60 % 60;
    if (units & NSCalendarUnitSecond) c.second = w.second % 60;
    if (units & NSCalendarUnitNanosecond) c.nanosecond = w.nanosecond;
    if (units & NSCalendarUnitCalendar) c.calendar = self;
    if (units & NSCalendarUnitTimeZone) c.timeZone = _timeZone;
    return c;
}
- (NSInteger)component:(NSCalendarUnit)unit fromDate:(NSDate *)date {
    return [[self components:unit fromDate:date] valueForComponent:unit];
}
- (NSDateComponents *)componentsInTimeZone:(NSTimeZone *)zone fromDate:(NSDate *)date {
    NSCalendar *there = [self copy];
    there.timeZone = zone;
    NSCalendarUnit all = DAY_UNITS & ~(1UL << 8);
    return [there components:all | NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond | NSCalendarUnitNanosecond |
                             NSCalendarUnitCalendar | NSCalendarUnitTimeZone fromDate:date];
}
- (NSDate *)dateFromComponents:(NSDateComponents *)c {
    if (!c) return nil;
    int64_t day;
    NSInteger first = [self _bn_weekFirst];
#define IN_WEEK(weekday) (((weekday) - first + 7) % 7)
    if (set(c.weekOfYear) && (set(c.yearForWeekOfYear) || !set(c.month))) {
        int64_t year = or(c.yearForWeekOfYear, or(c.year, 1));
        day = [self _bn_firstWeek:bn_days_from_civil(year, 1, 1)] + (int64_t)(c.weekOfYear - 1) * 7 + IN_WEEK(or(c.weekday, first));
    } else {
        int64_t year = or(c.year, or(c.yearForWeekOfYear, 1)), month = or(c.month, set(c.quarter) ? c.quarter * 3 - 2 : 1);
        if (set(c.era) && c.era == 0) year = 1 - year;
        int64_t start = month_start(year, month);
        if (set(c.day)) day = start + c.day - 1;
        else if (set(c.dayOfYear) && !set(c.month)) day = bn_days_from_civil(year, 1, 1) + c.dayOfYear - 1;
        else if (set(c.weekday) && set(c.weekdayOrdinal)) {
            int64_t found = start + (c.weekday - bn_weekday_from_days(start) + 7) % 7 + (int64_t)(c.weekdayOrdinal - 1) * 7;
            /* counted back from the month's end */
            if (c.weekdayOrdinal < 0) {
                int64_t last = month_start(year, month + 1) - 1;
                found = last - (bn_weekday_from_days(last) - c.weekday + 7) % 7 + (int64_t)(c.weekdayOrdinal + 1) * 7;
            }
            day = found;
        } else if (set(c.weekOfMonth))
            day = [self _bn_firstWeek:start] + (int64_t)(c.weekOfMonth - 1) * 7 + IN_WEEK(or(c.weekday, first));
        else if (set(c.weekday)) day = start + (c.weekday - bn_weekday_from_days(start) + 7) % 7;
        else day = start;
    }
#undef IN_WEEK
    int64_t ns = or(c.nanosecond, 0), carry = floor_div(ns, 1000000000);
    int64_t second = (int64_t)or(c.hour, 0) * 3600 + (int64_t)or(c.minute, 0) * 60 + or(c.second, 0) + carry, days = floor_div(second, 86400);
    struct wall w = {day + days, (int32_t)(second - days * 86400), (int32_t)(ns - carry * 1000000000)};
    return [self _bn_date:w zone:c.timeZone ?: _timeZone];
}
- (NSDate *)dateWithEra:(NSInteger)era year:(NSInteger)year month:(NSInteger)month day:(NSInteger)day hour:(NSInteger)hour minute:(NSInteger)minute
                 second:(NSInteger)second nanosecond:(NSInteger)nanosecond {
    NSDateComponents *c = [NSDateComponents new];
    c.era = era, c.year = year, c.month = month, c.day = day, c.hour = hour, c.minute = minute, c.second = second, c.nanosecond = nanosecond;
    return [self dateFromComponents:c];
}
- (NSDate *)dateWithEra:(NSInteger)era yearForWeekOfYear:(NSInteger)year weekOfYear:(NSInteger)week weekday:(NSInteger)weekday hour:(NSInteger)hour
                 minute:(NSInteger)minute second:(NSInteger)second nanosecond:(NSInteger)nanosecond {
    NSDateComponents *c = [NSDateComponents new];
    c.yearForWeekOfYear = era == 0 ? 1 - year : year, c.weekOfYear = week, c.weekday = weekday;
    c.hour = hour, c.minute = minute, c.second = second, c.nanosecond = nanosecond;
    return [self dateFromComponents:c];
}
- (void)getEra:(NSInteger *)era year:(NSInteger *)year month:(NSInteger *)month day:(NSInteger *)day fromDate:(NSDate *)date {
    int64_t at = [self _bn_wall:date].day;
    if (era) *era = [self _bn_unit:NSCalendarUnitEra ofDay:at];
    if (year) *year = [self _bn_unit:NSCalendarUnitYear ofDay:at];
    if (month) *month = [self _bn_unit:NSCalendarUnitMonth ofDay:at];
    if (day) *day = [self _bn_unit:NSCalendarUnitDay ofDay:at];
}
- (void)getEra:(NSInteger *)era yearForWeekOfYear:(NSInteger *)year weekOfYear:(NSInteger *)week weekday:(NSInteger *)weekday fromDate:(NSDate *)date {
    int64_t at = [self _bn_wall:date].day;
    if (era) *era = [self _bn_unit:NSCalendarUnitEra ofDay:at];
    if (year) *year = [self _bn_unit:NSCalendarUnitYearForWeekOfYear ofDay:at];
    if (week) *week = [self _bn_unit:NSCalendarUnitWeekOfYear ofDay:at];
    if (weekday) *weekday = [self _bn_unit:NSCalendarUnitWeekday ofDay:at];
}
- (void)getHour:(NSInteger *)hour minute:(NSInteger *)minute second:(NSInteger *)second nanosecond:(NSInteger *)nanosecond fromDate:(NSDate *)date {
    struct wall w = [self _bn_wall:date];
    if (hour) *hour = w.second / 3600;
    if (minute) *minute = w.second / 60 % 60;
    if (second) *second = w.second % 60;
    if (nanosecond) *nanosecond = w.nanosecond;
}

/* ---- arithmetic ---- */

/* Years and months keep the day, or take the last the month has; weeks and
 * days keep the time of day; hours and less are time that passes. With
 * NSCalendarWrapComponents a unit goes round without moving the larger. */
- (NSDate *)dateByAddingComponents:(NSDateComponents *)c toDate:(NSDate *)date options:(NSCalendarOptions)options {
    if (!date || !c) return nil;
    BOOL wrap = options & NSCalendarWrapComponents;
    struct wall w = [self _bn_wall:date], old = w;
    int64_t years = or(c.year, 0), months = or(c.month, 0) + or(c.quarter, 0) * 3;
    if (set(c.era) && c.era) return nil;
    if (years || months) {
        struct civil at = civil_of(w.day);
        int64_t month = at.month + months, year = at.year + years;
        if (wrap) month -= floor_div(month - 1, 12) * 12;
        w.day = month_start(year, month) + MIN(at.day, month_length(year, month)) - 1;
    }
    if (set(c.yearForWeekOfYear) && c.yearForWeekOfYear) {
        NSInteger week = [self _bn_unit:NSCalendarUnitWeekOfYear ofDay:w.day], year = [self _bn_weekYear:w.day] + c.yearForWeekOfYear;
        int64_t first = [self _bn_firstWeek:bn_days_from_civil(year, 1, 1)], next = [self _bn_firstWeek:bn_days_from_civil(year + 1, 1, 1)];
        w.day = MIN(first + (week - 1) * 7, next - 7) + w.day - [self _bn_weekStart:w.day];
    }
    int64_t days = (or(c.weekOfYear, 0) + or(c.weekOfMonth, 0) + or(c.weekdayOrdinal, 0)) * (int64_t)7 +
                   or(c.day, 0) + or(c.weekday, 0) + or(c.dayOfYear, 0);
    if (wrap && days) {
        struct civil at = civil_of(w.day);
        int64_t start = bn_days_from_civil(at.year, at.month, 1), length = month_length(at.year, at.month), in = w.day - start + days;
        w.day = start + in - floor_div(in, length) * length;
    } else w.day += days;
    if (wrap) {
        int64_t second = w.second % 60 + or(c.second, 0), minute = w.second / 60 % 60 + or(c.minute, 0), hour = w.second / 3600 + or(c.hour, 0);
        w.second = (int32_t)((hour - floor_div(hour, 24) * 24) * 3600 + (minute - floor_div(minute, 60) * 60) * 60 + second - floor_div(second, 60) * 60);
        return [self _bn_date:w];
    }
    NSDate *moved = w.day == old.day ? date : [self _bn_date:w];
    double passed = (double)or(c.hour, 0) * 3600 + (double)or(c.minute, 0) * 60 + (double)or(c.second, 0) + (double)or(c.nanosecond, 0) * 1e-9;
    return passed ? [moved dateByAddingTimeInterval:passed] : moved;
}
- (NSDate *)dateByAddingUnit:(NSCalendarUnit)unit value:(NSInteger)value toDate:(NSDate *)date options:(NSCalendarOptions)options {
    NSDateComponents *c = [NSDateComponents new];
    [c setValue:value forComponent:unit];
    return [self dateByAddingComponents:c toDate:date options:options];
}
/* The largest unit first, each as often as it fits. */
- (NSDateComponents *)components:(NSCalendarUnit)units fromDate:(NSDate *)start toDate:(NSDate *)end options:(NSCalendarOptions)options {
    static const struct { NSCalendarUnit unit; double seconds; } sizes[] = {
        {NSCalendarUnitYear, 365.2425 * 86400}, {NSCalendarUnitYearForWeekOfYear, 365.2425 * 86400}, {NSCalendarUnitQuarter, 91.310625 * 86400},
        {NSCalendarUnitMonth, 30.436875 * 86400}, {NSCalendarUnitWeekOfYear, 7 * 86400}, {NSCalendarUnitWeekOfMonth, 7 * 86400},
        {NSCalendarUnitWeekdayOrdinal, 7 * 86400}, {NSCalendarUnitDay, 86400}, {NSCalendarUnitWeekday, 86400}, {NSCalendarUnitDayOfYear, 86400},
        {NSCalendarUnitHour, 3600}, {NSCalendarUnitMinute, 60}, {NSCalendarUnitSecond, 1}};
    NSDateComponents *c = [NSDateComponents new];
    if (!start || !end) return c;
    int sign = [end compare:start] == NSOrderedAscending ? -1 : 1;
    if (units & NSCalendarUnitEra) c.era = 0;
    for (size_t i = 0; i < sizeof sizes / sizeof *sizes; i++) {
        NSCalendarUnit unit = sizes[i].unit;
        if (!(units & unit)) continue;
        double left = fabs([end timeIntervalSinceDate:start]);
        /* Time that passes is counted; the calendar's units are tried, from
         * one more than there can be. */
        NSInteger n = (NSInteger)(left / sizes[i].seconds) + (unit & DAY_UNITS ? 2 : 0);
        NSDate *at = nil;
        for (; n > 0; n--) {
            at = [self dateByAddingUnit:unit value:sign * n toDate:start options:0];
            if ([end timeIntervalSinceDate:at] * sign >= 0) break;
        }
        [c setValue:sign * n forComponent:unit];
        if (n) start = at;
    }
    if (units & NSCalendarUnitNanosecond) c.nanosecond = (NSInteger)round([end timeIntervalSinceDate:start] * 1e9);
    return c;
}
- (NSDateComponents *)components:(NSCalendarUnit)units fromDateComponents:(NSDateComponents *)start toDateComponents:(NSDateComponents *)end
                         options:(NSCalendarOptions)options {
    return [self components:units fromDate:[self dateFromComponents:start] toDate:[self dateFromComponents:end] options:options];
}

/* ---- the stretch of time a unit is ---- */

- (BOOL)rangeOfUnit:(NSCalendarUnit)unit startDate:(NSDate **)out interval:(NSTimeInterval *)length forDate:(NSDate *)date {
    if (!date) return NO;
    struct wall w = [self _bn_wall:date];
    struct civil c = civil_of(w.day);
    NSDate *start, *end;
    int64_t from, to;
    switch (unit) {
    case NSCalendarUnitEra: from = bn_days_from_civil(1, 1, 1), to = bn_days_from_civil(144684, 1, 1); break;
    case NSCalendarUnitYear: from = bn_days_from_civil(c.year, 1, 1), to = bn_days_from_civil(c.year + 1, 1, 1); break;
    case NSCalendarUnitQuarter: from = month_start(c.year, (c.month - 1) / 3 * 3 + 1), to = month_start(c.year, (c.month - 1) / 3 * 3 + 4); break;
    case NSCalendarUnitMonth: from = month_start(c.year, c.month), to = month_start(c.year, c.month + 1); break;
    case NSCalendarUnitYearForWeekOfYear: {
        NSInteger year = [self _bn_weekYear:w.day];
        from = [self _bn_firstWeek:bn_days_from_civil(year, 1, 1)], to = [self _bn_firstWeek:bn_days_from_civil(year + 1, 1, 1)];
        break;
    }
    case NSCalendarUnitWeekOfYear: case NSCalendarUnitWeekOfMonth: case 1UL << 8: from = [self _bn_weekStart:w.day], to = from + 7; break;
    case NSCalendarUnitDay: case NSCalendarUnitWeekday: case NSCalendarUnitWeekdayOrdinal: case NSCalendarUnitDayOfYear: from = w.day, to = from + 1; break;
    case NSCalendarUnitHour: case NSCalendarUnitMinute: case NSCalendarUnitSecond: {
        double size = unit == NSCalendarUnitHour ? 3600 : unit == NSCalendarUnitMinute ? 60 : 1;
        double at = floor(date.timeIntervalSince1970) - w.second % (int)size;
        if (out) *out = [NSDate dateWithTimeIntervalSince1970:at];
        if (length) *length = size;
        return YES;
    }
    case NSCalendarUnitNanosecond:
        if (out) *out = date;
        if (length) *length = 1e-9;
        return YES;
    default: return NO;
    }
    start = [self _bn_date:(struct wall){from}], end = [self _bn_date:(struct wall){to}];
    if (unit == NSCalendarUnitEra && c.year <= 0) end = start, start = [NSDate distantPast];
    if (out) *out = start;
    if (length) *length = [end timeIntervalSinceDate:start];
    return YES;
}
- (NSRange)minimumRangeOfUnit:(NSCalendarUnit)unit {
    switch (unit) {
    case NSCalendarUnitYear: case NSCalendarUnitYearForWeekOfYear: return NSMakeRange(1, 140742);
    case NSCalendarUnitDay: return NSMakeRange(1, 28);
    case NSCalendarUnitDayOfYear: return NSMakeRange(1, 365);
    case NSCalendarUnitWeekdayOrdinal: return NSMakeRange(1, 4);
    case NSCalendarUnitWeekOfMonth: return NSMakeRange(1, 4);
    case NSCalendarUnitWeekOfYear: case 1UL << 8: return NSMakeRange(1, 52);
    default: return [self maximumRangeOfUnit:unit];
    }
}
- (NSRange)maximumRangeOfUnit:(NSCalendarUnit)unit {
    switch (unit) {
    case NSCalendarUnitEra: return NSMakeRange(0, 2);
    case NSCalendarUnitYear: case NSCalendarUnitYearForWeekOfYear: return NSMakeRange(1, 144683);
    case NSCalendarUnitQuarter: return NSMakeRange(1, 4);
    case NSCalendarUnitMonth: return NSMakeRange(1, 12);
    case NSCalendarUnitDay: return NSMakeRange(1, 31);
    case NSCalendarUnitDayOfYear: return NSMakeRange(1, 366);
    case NSCalendarUnitHour: return NSMakeRange(0, 24);
    case NSCalendarUnitMinute: case NSCalendarUnitSecond: return NSMakeRange(0, 60);
    case NSCalendarUnitNanosecond: return NSMakeRange(0, 1000000000);
    case NSCalendarUnitWeekday: return NSMakeRange(1, 7);
    case NSCalendarUnitWeekdayOrdinal: return NSMakeRange(1, 5);
    case NSCalendarUnitWeekOfMonth: return NSMakeRange(_minimumDaysInFirstWeek > 1 ? 0 : 1, 6);
    case NSCalendarUnitWeekOfYear: case 1UL << 8: return NSMakeRange(1, 53);
    default: return NSMakeRange(NSNotFound, NSNotFound);
    }
}
/* Which values the smaller unit takes in the larger one the date is in. */
- (NSRange)rangeOfUnit:(NSCalendarUnit)smaller inUnit:(NSCalendarUnit)larger forDate:(NSDate *)date {
    static const NSCalendarUnit order[] = {NSCalendarUnitEra, NSCalendarUnitYear | NSCalendarUnitYearForWeekOfYear, NSCalendarUnitQuarter, NSCalendarUnitMonth,
                                           ALL_WEEKS, NSCalendarUnitDay | NSCalendarUnitWeekday | NSCalendarUnitWeekdayOrdinal | NSCalendarUnitDayOfYear,
                                           NSCalendarUnitHour, NSCalendarUnitMinute, NSCalendarUnitSecond, NSCalendarUnitNanosecond};
    int small = -1, large = -1;
    for (int i = 0; i < 10; i++) {
        if (order[i] & smaller) small = i;
        if (order[i] & larger) large = i;
    }
    NSRange none = NSMakeRange(NSNotFound, NSNotFound);
    if (!date || small < 0 || large < 0 || small <= large) return none;
    if (small >= 6 || smaller == NSCalendarUnitWeekday || larger == NSCalendarUnitEra) return [self maximumRangeOfUnit:smaller];
    NSDate *start = nil;
    NSTimeInterval length = 0;
    [self rangeOfUnit:larger startDate:&start interval:&length forDate:date];
    int64_t first = [self _bn_wall:start].day, last = [self _bn_wall:[start dateByAddingTimeInterval:length - 1]].day;
    if (smaller == NSCalendarUnitDay && large < 4) return NSMakeRange(1, (NSUInteger)(last - first + 1));
    if (smaller == NSCalendarUnitWeekdayOrdinal) return NSMakeRange(1, (NSUInteger)(last - first) / 7 + 1);
    if (small == 4 && large < 3) {
        NSUInteger weeks = (NSUInteger)(([self _bn_weekStart:last] - [self _bn_weekStart:first]) / 7) + 1;
        return NSMakeRange(1, smaller == NSCalendarUnitWeekOfMonth ? 6 : weeks);
    }
    NSInteger low = [self _bn_unit:smaller ofDay:first], high = [self _bn_unit:smaller ofDay:last];
    return low <= high ? NSMakeRange((NSUInteger)low, (NSUInteger)(high - low) + 1) : [self maximumRangeOfUnit:smaller];
}
- (NSUInteger)ordinalityOfUnit:(NSCalendarUnit)smaller inUnit:(NSCalendarUnit)larger forDate:(NSDate *)date {
    if (!date || !smaller || !larger ||
        (smaller & (smaller - 1)) != 0 || (larger & (larger - 1)) != 0 ||
        smaller == larger || (bn_is_week_unit(smaller) && bn_is_week_unit(larger)))
        return NSNotFound;
    NSDateComponents *c = [self components:NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay |
        NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond |
        NSCalendarUnitWeekday | NSCalendarUnitNanosecond fromDate:date];
    NSInteger y = c.era ? c.year : 1 - c.year, m = c.month, d = c.day, wd = c.weekday;
    NSInteger hr = c.hour, mn = c.minute, sc = c.second, ns = c.nanosecond;
    int64_t days = bn_days_from_civil(y, m, d);
    int64_t jan1 = bn_days_from_civil(y, 1, 1);
    NSUInteger dayOfYear = (NSUInteger)(days - jan1 + 1);
    NSInteger quarter = (m - 1) / 3 + 1;
    NSInteger qStartMonth = (quarter - 1) * 3 + 1;
    int64_t qStart = bn_days_from_civil(y, qStartMonth, 1);
    NSUInteger dayOfQuarter = (NSUInteger)(days - qStart + 1);
    int64_t mon1 = bn_days_from_civil(y, m, 1);
    NSInteger fw = (_firstWeekday >= 1 && _firstWeekday <= 7) ? (NSInteger)_firstWeekday : 1;
    NSUInteger jan1Off = (NSUInteger)((bn_weekday_from_days(jan1) - fw + 7) % 7);
    NSUInteger qStartOff = (NSUInteger)((bn_weekday_from_days(qStart) - fw + 7) % 7);
    NSUInteger mon1Off = (NSUInteger)((bn_weekday_from_days(mon1) - fw + 7) % 7);
    NSUInteger weekdayInWeek = (NSUInteger)((wd - fw + 7) % 7 + 1);

    if (larger == NSCalendarUnitEra) {
        NSUInteger yearInEra = y > 0 ? (NSUInteger)y : (NSUInteger)(1 - y);
        if (smaller == NSCalendarUnitYear || smaller == NSCalendarUnitYearForWeekOfYear) return yearInEra;
        if (smaller == NSCalendarUnitQuarter) return (yearInEra - 1) * 4 + (NSUInteger)quarter;
        if (smaller == NSCalendarUnitMonth) return (yearInEra - 1) * 12 + (NSUInteger)m;
        if (y <= 0) return NSNotFound;
        int64_t eraStart = bn_days_from_civil(1, 1, 1);
        NSUInteger dayInEra = (NSUInteger)(days - eraStart + 1);
        if (bn_is_week_unit(smaller)) {
            NSUInteger eraOff = (NSUInteger)((bn_weekday_from_days(eraStart) - fw + 7) % 7);
            return ((dayInEra - 1) + eraOff) / 7 + 1;
        }
        if (smaller == NSCalendarUnitWeekday) return (dayInEra - 1) / 7 + 1;
        return bn_ordinality_in_days(smaller, dayInEra, hr, mn, sc, ns);
    }
    if (larger == NSCalendarUnitYear || larger == NSCalendarUnitYearForWeekOfYear) {
        if (smaller == NSCalendarUnitQuarter) return (NSUInteger)quarter;
        if (smaller == NSCalendarUnitMonth) return (NSUInteger)m;
        if (bn_is_week_unit(smaller)) return ((dayOfYear - 1) + jan1Off) / 7 + 1;
        if (smaller == NSCalendarUnitWeekday) return (dayOfYear - 1) / 7 + 1;
        return bn_ordinality_in_days(smaller, dayOfYear, hr, mn, sc, ns);
    }
    if (larger == NSCalendarUnitQuarter) {
        if (smaller == NSCalendarUnitMonth) return (NSUInteger)((m - 1) % 3 + 1);
        if (bn_is_week_unit(smaller)) return ((dayOfQuarter - 1) + qStartOff) / 7 + 1;
        if (smaller == NSCalendarUnitWeekday) return (dayOfQuarter - 1) / 7 + 1;
        return bn_ordinality_in_days(smaller, dayOfQuarter, hr, mn, sc, ns);
    }
    if (larger == NSCalendarUnitMonth) {
        if (bn_is_week_unit(smaller)) return ((NSUInteger)(d - 1) + mon1Off) / 7 + 1;
        if (smaller == NSCalendarUnitWeekday) return (NSUInteger)((d - 1) / 7 + 1);
        return bn_ordinality_in_days(smaller, (NSUInteger)d, hr, mn, sc, ns);
    }
    if (bn_is_week_unit(larger)) {
        if (smaller == NSCalendarUnitWeekday) return weekdayInWeek;
        return bn_ordinality_in_days(smaller, weekdayInWeek, hr, mn, sc, ns);
    }
    if (larger == NSCalendarUnitDay || larger == NSCalendarUnitWeekday) {
        if (smaller == NSCalendarUnitDay || smaller == NSCalendarUnitWeekday) return NSNotFound;
        return bn_ordinality_in_days(smaller, 1, hr, mn, sc, ns);
    }
    if (larger == NSCalendarUnitHour) {
        if (smaller == NSCalendarUnitMinute) return (NSUInteger)mn + 1;
        if (smaller == NSCalendarUnitSecond) return (NSUInteger)mn * 60 + (NSUInteger)sc + 1;
        if (smaller == NSCalendarUnitNanosecond)
            return ((NSUInteger)mn * 60 + (NSUInteger)sc) * 1000000000ULL + (NSUInteger)ns + 1;
        return NSNotFound;
    }
    if (larger == NSCalendarUnitMinute) {
        if (smaller == NSCalendarUnitSecond) return (NSUInteger)sc + 1;
        if (smaller == NSCalendarUnitNanosecond) return (NSUInteger)sc * 1000000000ULL + (NSUInteger)ns + 1;
        return NSNotFound;
    }
    if (larger == NSCalendarUnitSecond) {
        if (smaller == NSCalendarUnitNanosecond) return (NSUInteger)ns + 1;
        return NSNotFound;
    }
    return NSNotFound;
}

/* ---- comparing ---- */

- (NSComparisonResult)compareDate:(NSDate *)a toDate:(NSDate *)b toUnitGranularity:(NSCalendarUnit)unit {
    NSDate *first = a, *second = b;
    [self rangeOfUnit:unit startDate:&first interval:NULL forDate:a];
    [self rangeOfUnit:unit startDate:&second interval:NULL forDate:b];
    return [first compare:second];
}
- (BOOL)isDate:(NSDate *)a equalToDate:(NSDate *)b toUnitGranularity:(NSCalendarUnit)unit {
    return a && b && [self compareDate:a toDate:b toUnitGranularity:unit] == NSOrderedSame;
}
- (NSDate *)startOfDayForDate:(NSDate *)date { return date ? [self _bn_date:(struct wall){[self _bn_wall:date].day}] : nil; }
- (BOOL)isDate:(NSDate *)a inSameDayAsDate:(NSDate *)b { return a && b && [self _bn_wall:a].day == [self _bn_wall:b].day; }
- (BOOL)_bn_isDate:(NSDate *)date days:(int64_t)n { return date && [self _bn_wall:date].day == [self _bn_wall:[NSDate date]].day + n; }
- (BOOL)isDateInToday:(NSDate *)date { return [self _bn_isDate:date days:0]; }
- (BOOL)isDateInYesterday:(NSDate *)date { return [self _bn_isDate:date days:-1]; }
- (BOOL)isDateInTomorrow:(NSDate *)date { return [self _bn_isDate:date days:1]; }
- (BOOL)date:(NSDate *)date matchesComponents:(NSDateComponents *)c {
    for (NSCalendarUnit u = NSCalendarUnitEra; u <= NSCalendarUnitDayOfYear; u <<= 1) {
        NSInteger want = [c valueForComponent:u];
        if (set(want) && [self component:u fromDate:date] != want) return NO;
    }
    return YES;
}

/* ---- the weekend ---- */

- (BOOL)_bn_isWeekend:(int64_t)day {
    NSInteger first, last, at = bn_weekday_from_days(day);
    weekend_of([self _bn_region], &first, &last);
    return at == first || at == last;
}
- (BOOL)isDateInWeekend:(NSDate *)date { return date && [self _bn_isWeekend:[self _bn_wall:date].day]; }
- (BOOL)_bn_weekendAt:(int64_t)day start:(NSDate **)start interval:(NSTimeInterval *)length {
    int64_t from = day, to = day + 1;
    while ([self _bn_isWeekend:from - 1]) from--;
    while ([self _bn_isWeekend:to]) to++;
    NSDate *first = [self _bn_date:(struct wall){from}];
    if (start) *start = first;
    if (length) *length = [[self _bn_date:(struct wall){to}] timeIntervalSinceDate:first];
    return YES;
}
- (BOOL)rangeOfWeekendStartDate:(NSDate **)start interval:(NSTimeInterval *)length containingDate:(NSDate *)date {
    return [self isDateInWeekend:date] && [self _bn_weekendAt:[self _bn_wall:date].day start:start interval:length];
}
- (BOOL)nextWeekendStartDate:(NSDate **)start interval:(NSTimeInterval *)length options:(NSCalendarOptions)options afterDate:(NSDate *)date {
    if (!date) return NO;
    int step = options & NSCalendarSearchBackwards ? -1 : 1;
    int64_t day = [self _bn_wall:date].day;
    while ([self _bn_isWeekend:day]) day += step;       /* past the one it is in */
    while (![self _bn_isWeekend:day]) day += step;
    return [self _bn_weekendAt:day start:start interval:length];
}

/* ---- searching ---- */

/* The moment with that time on that day. Clocks that go forward skip some,
 * and the options say what stands for one of those; ones that go back have
 * some twice, of which the first is meant unless they say the last. */
- (NSDate *)_bn_find:(struct wall)w options:(NSCalendarOptions)options exact:(BOOL *)exact {
    NSDate *date = [self _bn_date:w];
    struct wall got = [self _bn_wall:date];
    *exact = got.day == w.day && got.second == w.second;
    if (*exact) {
        NSDate *change = options & NSCalendarMatchLast ? [_timeZone nextDaylightSavingTimeTransitionAfterDate:date] : nil;
        if (!change || [change timeIntervalSinceDate:date] > 86400) return date;
        NSTimeInterval back = [_timeZone secondsFromGMTForDate:date] - [_timeZone secondsFromGMTForDate:change];
        NSDate *again = [date dateByAddingTimeInterval:back];
        got = [self _bn_wall:again];
        return back > 0 && got.day == w.day && got.second == w.second ? again : date;
    }
    if (options & NSCalendarMatchStrictly) return nil;
    NSDate *change = [_timeZone nextDaylightSavingTimeTransitionAfterDate:[date dateByAddingTimeInterval:-86400]];
    if (!change) return date;
    if (options & NSCalendarMatchNextTimePreservingSmallerUnits) return date;
    if (options & NSCalendarMatchPreviousTimePreservingSmallerUnits)
        return [date dateByAddingTimeInterval:[_timeZone secondsFromGMTForDate:[change dateByAddingTimeInterval:-1]] - [_timeZone secondsFromGMTForDate:change]];
    return change;
}
- (NSDate *)_bn_after:(NSDate *)date matching:(NSDateComponents *)c options:(NSCalendarOptions)options exact:(BOOL *)exact {
    BOOL back = options & NSCalendarSearchBackwards;
    int step = back ? -1 : 1;
    NSComparisonResult wanted = back ? NSOrderedDescending : NSOrderedAscending;
    struct wall now = [self _bn_wall:date];
    NSCalendarUnit days[16], units = 0;
    int count = 0;
    for (NSCalendarUnit u = NSCalendarUnitEra; u <= NSCalendarUnitDayOfYear; u <<= 1) {
        if (!set([c valueForComponent:u])) continue;
        units |= u;
        if (u & DAY_UNITS) days[count++] = u;
    }
    NSInteger second = or(c.hour, 0) * 3600 + or(c.minute, 0) * 60 + or(c.second, 0);
    struct wall w = {now.day, (int32_t)second, (int32_t)or(c.nanosecond, 0)};
    if (!units || second < 0 || second >= 86400) return nil;
    if (count) {
        /* Of a larger unit alone its first day is meant. */
        BOOL whole = !(units & (NSCalendarUnitDay | NSCalendarUnitWeekday | NSCalendarUnitDayOfYear | NSCalendarUnitWeekdayOrdinal));
        NSCalendarUnit largest = units & ALL_WEEKS ? NSCalendarUnitWeekOfYear : units & NSCalendarUnitMonth ? NSCalendarUnitMonth :
                                 units & NSCalendarUnitQuarter ? NSCalendarUnitQuarter : units & NSCalendarUnitYearForWeekOfYear
                                 ? NSCalendarUnitYearForWeekOfYear : NSCalendarUnitYear;
        if (set(c.year)) {      /* no need to look at the years before it */
            int64_t year = set(c.era) && !c.era ? 1 - c.year : c.year;
            int64_t from = bn_days_from_civil(year, 1, 1), to = bn_days_from_civil(year + 1, 1, 1) - 1;
            if (back ? w.day < from : w.day > to) return nil;
            if (back ? w.day > to : w.day < from) w.day = back ? to : from;
        }
        for (int64_t tried = 0; tried < 366 * 60; tried++, w.day += step) {
            BOOL match = YES;
            for (int i = 0; match && i < count; i++) match = [self _bn_unit:days[i] ofDay:w.day] == [c valueForComponent:days[i]];
            if (match && whole) {
                NSDate *start = nil;
                [self rangeOfUnit:largest startDate:&start interval:NULL forDate:[self _bn_date:(struct wall){w.day, 43200}]];
                match = [self _bn_wall:start].day == w.day;
            }
            NSDate *found = match ? [self _bn_find:w options:options exact:exact] : nil;
            if (found && [date compare:found] == wanted) return found;
        }
        return nil;
    }
    if (set(c.hour)) {
        for (int tried = 0; tried < 800; tried++, w.day += step) {
            NSDate *found = [self _bn_find:w options:options exact:exact];
            if (found && [date compare:found] == wanted) return found;
        }
        return nil;
    }
    /* Minutes and less come round at the same moments whatever the hour. */
    double period = set(c.minute) ? 3600 : set(c.second) ? 60 : 1;
    double at = floor(date.timeIntervalSince1970) - now.second % (int)period + second + w.nanosecond * 1e-9 - period * step;
    NSDate *found;
    do found = [NSDate dateWithTimeIntervalSince1970:at += period * step]; while ([date compare:found] != wanted);
    *exact = YES;
    return found;
}
- (void)enumerateDatesStartingAfterDate:(NSDate *)start matchingComponents:(NSDateComponents *)c options:(NSCalendarOptions)options
                             usingBlock:(void (^)(NSDate *date, BOOL exactMatch, BOOL *stop))block {
    BOOL stop = NO, exact = YES;
    for (NSDate *date = start; !stop && (date = [self _bn_after:date matching:c options:options exact:&exact]);) block(date, exact, &stop);
}
- (NSDate *)nextDateAfterDate:(NSDate *)date matchingComponents:(NSDateComponents *)c options:(NSCalendarOptions)options {
    BOOL exact;
    return date && c ? [self _bn_after:date matching:c options:options exact:&exact] : nil;
}
- (NSDate *)nextDateAfterDate:(NSDate *)date matchingUnit:(NSCalendarUnit)unit value:(NSInteger)value options:(NSCalendarOptions)options {
    NSDateComponents *c = [NSDateComponents new];
    [c setValue:value forComponent:unit];
    return [self nextDateAfterDate:date matchingComponents:c options:options];
}
- (NSDate *)nextDateAfterDate:(NSDate *)date matchingHour:(NSInteger)hour minute:(NSInteger)minute second:(NSInteger)second options:(NSCalendarOptions)options {
    NSDateComponents *c = [NSDateComponents new];
    c.hour = hour, c.minute = minute, c.second = second;
    return [self nextDateAfterDate:date matchingComponents:c options:options];
}
- (NSDate *)dateBySettingUnit:(NSCalendarUnit)unit value:(NSInteger)value ofDate:(NSDate *)date options:(NSCalendarOptions)options {
    if (!date || [self component:unit fromDate:date] == value) return date;
    return [self nextDateAfterDate:date matchingUnit:unit value:value options:options];
}
- (NSDate *)dateBySettingHour:(NSInteger)hour minute:(NSInteger)minute second:(NSInteger)second ofDate:(NSDate *)date options:(NSCalendarOptions)options {
    if (!date || hour < 0 || hour > 23 || minute < 0 || minute > 59 || second < 0 || second > 59) return nil;
    BOOL exact;
    return [self _bn_find:(struct wall){[self _bn_wall:date].day, (int32_t)(hour * 3600 + minute * 60 + second)} options:options exact:&exact];
}

/* ---- names, which are the date formatter's ---- */

- (NSDateFormatter *)_bn_names {
    NSDateFormatter *f = [NSDateFormatter new];
    f.locale = _locale;
    return f;
}
#define NAMES(name) - (NSArray<NSString *> *)name { return [self _bn_names].name; }
NAMES(eraSymbols) NAMES(longEraSymbols) NAMES(monthSymbols) NAMES(shortMonthSymbols) NAMES(veryShortMonthSymbols) NAMES(standaloneMonthSymbols)
NAMES(shortStandaloneMonthSymbols) NAMES(veryShortStandaloneMonthSymbols) NAMES(weekdaySymbols) NAMES(shortWeekdaySymbols) NAMES(veryShortWeekdaySymbols)
NAMES(standaloneWeekdaySymbols) NAMES(shortStandaloneWeekdaySymbols) NAMES(veryShortStandaloneWeekdaySymbols) NAMES(quarterSymbols)
NAMES(shortQuarterSymbols) NAMES(standaloneQuarterSymbols) NAMES(shortStandaloneQuarterSymbols)
- (NSString *)AMSymbol { return [self _bn_names].AMSymbol; }
- (NSString *)PMSymbol { return [self _bn_names].PMSymbol; }

- (id)copyWithZone:(NSZone *)zone {
    NSCalendar *c = [[NSCalendar alloc] initWithCalendarIdentifier:_identifier];
    c->_locale = _locale;
    c->_timeZone = _timeZone;
    c->_firstWeekday = _firstWeekday;
    c->_minimumDaysInFirstWeek = _minimumDaysInFirstWeek;
    return c;
}
@end
