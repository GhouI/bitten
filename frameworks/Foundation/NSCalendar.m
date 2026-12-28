/* NSDateComponents and NSCalendar: the Gregorian calendar. */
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
        _weekday = _weekdayOrdinal = _quarter = _weekOfMonth = _weekOfYear = _yearForWeekOfYear = BNDateComponentUndefined;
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
    c.leapMonth = _leapMonth;
    return c;
}
- (NSDate *)date {
    NSCalendar *cal = _calendar ?: [NSCalendar currentCalendar];
    return [cal dateFromComponents:self];
}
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

@implementation NSCalendar {
    NSString *_identifier;
    NSLocale *_locale;
    NSTimeZone *_timeZone;
    NSUInteger _firstWeekday, _minimumDaysInFirstWeek;
}
+ (NSCalendar *)currentCalendar {
    static NSCalendar *c;
    if (!c) c = [[self alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    return c;
}
+ (NSCalendar *)autoupdatingCurrentCalendar { return [self currentCalendar]; }
+ (NSCalendar *)calendarWithIdentifier:(NSCalendarIdentifier)ident { return [[self alloc] initWithCalendarIdentifier:ident]; }
- (instancetype)initWithCalendarIdentifier:(NSCalendarIdentifier)ident {
    if ((self = [super init])) {
        _identifier = [ident copy] ?: NSCalendarIdentifierGregorian;
        _locale = [NSLocale currentLocale];
        _timeZone = [NSTimeZone defaultTimeZone];
        BOOL iso = [_identifier isEqualToString:NSCalendarIdentifierISO8601];
        _firstWeekday = iso ? 2 : 1;
        _minimumDaysInFirstWeek = iso ? 4 : 1;
    }
    return self;
}
- (instancetype)init { return [self initWithCalendarIdentifier:NSCalendarIdentifierGregorian]; }
- (NSCalendarIdentifier)calendarIdentifier { return _identifier; }
- (NSLocale *)locale { return _locale; }
- (void)setLocale:(NSLocale *)l { _locale = [l copy]; }
- (NSTimeZone *)timeZone { return _timeZone; }
- (void)setTimeZone:(NSTimeZone *)tz { _timeZone = [tz copy]; }
- (NSUInteger)firstWeekday { return _firstWeekday; }
- (void)setFirstWeekday:(NSUInteger)d { _firstWeekday = d; }
- (NSUInteger)minimumDaysInFirstWeek { return _minimumDaysInFirstWeek; }
- (void)setMinimumDaysInFirstWeek:(NSUInteger)d { _minimumDaysInFirstWeek = d; }
- (NSDateComponents *)components:(NSCalendarUnit)unitFlags fromDate:(NSDate *)date {
    NSDateComponents *c = [NSDateComponents new];
    if (!date) return c;
    NSTimeZone *tz = _timeZone ?: [NSTimeZone defaultTimeZone];
    NSInteger off = tz ? [tz secondsFromGMTForDate:date] : 0;
    double unixSec = date.timeIntervalSince1970 + (double)off;
    int64_t whole = (int64_t)floor(unixSec);
    NSInteger nsec = (NSInteger)((unixSec - (double)whole) * 1e9);
    if (nsec < 0) nsec = 0;
    if (nsec >= 1000000000) nsec = 999999999;
    int64_t days = whole >= 0 ? whole / 86400 : (whole - 86399) / 86400;
    int64_t rem = whole - days * 86400;
    NSInteger y = 0, m = 0, d = 0, wd = 0;
    bn_civil_from_days(days, &y, &m, &d, &wd);
    if (unitFlags & NSCalendarUnitEra) c.era = y > 0 ? 1 : 0;
    if (unitFlags & NSCalendarUnitYear) c.year = y;
    if (unitFlags & NSCalendarUnitMonth) c.month = m;
    if (unitFlags & NSCalendarUnitDay) c.day = d;
    if (unitFlags & NSCalendarUnitHour) c.hour = (NSInteger)(rem / 3600);
    if (unitFlags & NSCalendarUnitMinute) c.minute = (NSInteger)((rem % 3600) / 60);
    if (unitFlags & NSCalendarUnitSecond) c.second = (NSInteger)(rem % 60);
    if (unitFlags & NSCalendarUnitWeekday) c.weekday = wd;
    if (unitFlags & NSCalendarUnitWeekdayOrdinal) c.weekdayOrdinal = (d - 1) / 7 + 1;
    if (unitFlags & NSCalendarUnitQuarter) c.quarter = (m - 1) / 3 + 1;
    if (unitFlags & NSCalendarUnitWeekOfMonth) {
        NSInteger fw = (_firstWeekday >= 1 && _firstWeekday <= 7) ? (NSInteger)_firstWeekday : 1;
        NSInteger mon1Off = (bn_weekday_from_days(bn_days_from_civil(y, m, 1)) - fw + 7) % 7;
        c.weekOfMonth = (d - 1 + mon1Off) / 7 + 1;
    }
    if (unitFlags & NSCalendarUnitWeekOfYear) {
        NSInteger fw = (_firstWeekday >= 1 && _firstWeekday <= 7) ? (NSInteger)_firstWeekday : 1;
        int64_t jan1 = bn_days_from_civil(y, 1, 1);
        NSInteger jan1Off = (bn_weekday_from_days(jan1) - fw + 7) % 7;
        c.weekOfYear = (NSInteger)(((days - jan1) + jan1Off) / 7 + 1);
    }
    if (unitFlags & NSCalendarUnitYearForWeekOfYear) c.yearForWeekOfYear = y;
    if (unitFlags & NSCalendarUnitNanosecond) c.nanosecond = nsec;
    if (unitFlags & NSCalendarUnitCalendar) c.calendar = self;
    if (unitFlags & NSCalendarUnitTimeZone) c.timeZone = tz;
    return c;
}
- (NSInteger)component:(NSCalendarUnit)unit fromDate:(NSDate *)date {
    return [[self components:unit fromDate:date] valueForComponent:unit];
}
- (NSUInteger)ordinalityOfUnit:(NSCalendarUnit)smaller inUnit:(NSCalendarUnit)larger forDate:(NSDate *)date {
    if (!date || !smaller || !larger ||
        (smaller & (smaller - 1)) != 0 || (larger & (larger - 1)) != 0 ||
        smaller == larger || (bn_is_week_unit(smaller) && bn_is_week_unit(larger)))
        return NSNotFound;
    NSDateComponents *c = [self components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay |
        NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond |
        NSCalendarUnitWeekday | NSCalendarUnitNanosecond fromDate:date];
    NSInteger y = c.year, m = c.month, d = c.day, wd = c.weekday;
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
- (NSDate *)dateFromComponents:(NSDateComponents *)comps {
    if (!comps) return nil;
    NSInteger y = comps.year == BNDateComponentUndefined ? 1970 : comps.year;
    NSInteger m = comps.month == BNDateComponentUndefined ? 1 : comps.month;
    NSInteger d = comps.day == BNDateComponentUndefined ? 1 : comps.day;
    NSInteger hr = comps.hour == BNDateComponentUndefined ? 0 : comps.hour;
    NSInteger mn = comps.minute == BNDateComponentUndefined ? 0 : comps.minute;
    NSInteger sc = comps.second == BNDateComponentUndefined ? 0 : comps.second;
    NSInteger ns = comps.nanosecond == BNDateComponentUndefined ? 0 : comps.nanosecond;
    while (m > 12) { m -= 12; y++; }
    while (m < 1) { m += 12; y--; }
    int64_t days = bn_days_from_civil(y, m, d);
    double localSec = (double)days * 86400.0 + (double)hr * 3600.0 + (double)mn * 60.0 + (double)sc + (double)ns * 1e-9;
    NSTimeZone *tz = comps.timeZone ?: _timeZone ?: [NSTimeZone defaultTimeZone];
    NSDate *approx = [NSDate dateWithTimeIntervalSince1970:localSec];
    NSInteger off = tz ? [tz secondsFromGMTForDate:approx] : 0;
    return [NSDate dateWithTimeIntervalSince1970:localSec - (double)off];
}
- (NSDateComponents *)components:(NSCalendarUnit)unitFlags fromDate:(NSDate *)startDate toDate:(NSDate *)endDate options:(NSUInteger)opts {
    (void)opts;
    NSDateComponents *c = [NSDateComponents new];
    if (!startDate || !endDate) return c;
    int64_t diff = (int64_t)(endDate.timeIntervalSince1970 - startDate.timeIntervalSince1970);
    if (unitFlags & NSCalendarUnitDay) { c.day = (NSInteger)(diff / 86400); diff %= 86400; }
    if (unitFlags & NSCalendarUnitHour) { c.hour = (NSInteger)(diff / 3600); diff %= 3600; }
    if (unitFlags & NSCalendarUnitMinute) { c.minute = (NSInteger)(diff / 60); diff %= 60; }
    if (unitFlags & NSCalendarUnitSecond) c.second = (NSInteger)diff;
    return c;
}
- (NSDate *)dateByAddingComponents:(NSDateComponents *)comps toDate:(NSDate *)date options:(NSUInteger)opts {
    (void)opts;
    if (!date || !comps) return date;
    NSDateComponents *base = [self components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay |
        NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond) fromDate:date];
    if (comps.year != BNDateComponentUndefined) base.year += comps.year;
    if (comps.month != BNDateComponentUndefined) base.month += comps.month;
    if (comps.day != BNDateComponentUndefined) base.day += comps.day;
    if (comps.hour != BNDateComponentUndefined) base.hour += comps.hour;
    if (comps.minute != BNDateComponentUndefined) base.minute += comps.minute;
    if (comps.second != BNDateComponentUndefined) base.second += comps.second;
    return [self dateFromComponents:base];
}
- (NSDate *)startOfDayForDate:(NSDate *)date {
    NSDateComponents *c = [self components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:date];
    return [self dateFromComponents:c];
}
- (BOOL)isDate:(NSDate *)date1 inSameDayAsDate:(NSDate *)date2 {
    if (!date1 || !date2) return NO;
    NSDateComponents *a = [self components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:date1];
    NSDateComponents *b = [self components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:date2];
    return a.year == b.year && a.month == b.month && a.day == b.day;
}
- (BOOL)isDateInToday:(NSDate *)date {
    return [self isDate:date inSameDayAsDate:[NSDate date]];
}
- (id)copyWithZone:(NSZone *)zone {
    NSCalendar *c = [[NSCalendar alloc] initWithCalendarIdentifier:_identifier];
    c->_locale = [_locale copy];
    c->_timeZone = [_timeZone copy];
    c->_firstWeekday = _firstWeekday;
    c->_minimumDaysInFirstWeek = _minimumDaysInFirstWeek;
    return c;
}
@end
