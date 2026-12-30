/* NSDateComponentsFormatter and NSRelativeDateTimeFormatter, in the en_US
 * way. */
#import "NSDateFormatterInternal.h"
#include <math.h>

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
/* Which units there are: `use` their places in kUnitFlags. */
- (int)_units:(int[7])use {
    int count = 0;
    for (int u = 0; u < 7; u++)
        if (!_allowedUnits || (_allowedUnits & kUnitFlags[u]) || (u == 2 && (_allowedUnits & NSCalendarUnitWeekOfYear))) use[count++] = u;
    return count;
}
/* A stretch of time counts from the reference date, 1 January 2001 unless set. */
- (NSString *)stringFromTimeInterval:(NSTimeInterval)ti {
    if (isnan(ti) || isinf(ti)) return nil;
    NSCalendar *calendar = [_calendar copy] ?: [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    if (!_referenceDate) calendar.timeZone = [NSTimeZone timeZoneWithName:@"GMT"];
    NSDate *start = _referenceDate ?: [NSDate dateWithTimeIntervalSinceReferenceDate:0];
    return [self _from:start to:[start dateByAddingTimeInterval:ti] calendar:calendar];
}
- (NSString *)stringFromDate:(NSDate *)start toDate:(NSDate *)end {
    return start && end ? [self _from:start to:end calendar:_calendar ?: NSCalendar.currentCalendar] : nil;
}
- (NSString *)stringFromDateComponents:(NSDateComponents *)components {
    NSCalendar *calendar = components.calendar ?: _calendar ?: NSCalendar.currentCalendar;
    NSDate *start = _referenceDate ?: [NSDate dateWithTimeIntervalSinceReferenceDate:0];
    NSDate *end = [calendar dateByAddingComponents:components toDate:start options:0];
    return end ? [self _from:start to:end calendar:calendar] : nil;
}
+ (NSString *)localizedStringFromDateComponents:(NSDateComponents *)components unitsStyle:(NSDateComponentsFormatterUnitsStyle)style {
    NSDateComponentsFormatter *f = [self new];
    f.unitsStyle = style;
    return [f stringFromDateComponents:components];
}
- (NSString *)_from:(NSDate *)start to:(NSDate *)end calendar:(NSCalendar *)calendar {
    int use[7], nuse = [self _units:use];
    if (!nuse) return nil;
    NSTimeInterval ti = [end timeIntervalSinceDate:start];
    BOOL neg = ti < 0;
    /* round to the smallest allowed unit, if all of them are as long */
    double smallest = kUnitSeconds[use[nuse - 1]];
    if (use[nuse - 1] >= 2) end = [start dateByAddingTimeInterval:round(ti / smallest) * smallest];
    NSCalendarUnit units = 0;
    for (int i = 0; i < nuse; i++) units |= kUnitFlags[use[i]];
    NSDateComponents *between = [calendar components:units fromDate:start toDate:end options:0];
    long values[7] = {0};
    for (int i = 0; i < nuse; i++) values[i] = labs((long)[between valueForComponent:kUnitFlags[use[i]]]);
    if (_collapsesLargestUnit) /* "70 minutes" for an hour and ten */
        for (int i = 0; i + 1 < nuse; i++) {
            if (!values[i]) continue;
            if (values[i] == 1 && values[i + 1]) {
                values[i + 1] += lround(kUnitSeconds[use[i]] / kUnitSeconds[use[i + 1]]);
                values[i] = 0;
            }
            break;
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
            [out appendString:padIt ? BNPadNumber(values[i], 2) : [NSString stringWithFormat:@"%ld", values[i]]];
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
- (NSString *)stringForObjectValue:(id)obj {
    if ([obj isKindOfClass:[NSNumber class]]) return [self stringFromTimeInterval:[obj doubleValue]];
    if ([obj isKindOfClass:[NSDateComponents class]]) return [self stringFromDateComponents:obj];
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
    f.calendar = _calendar;
    f.referenceDate = _referenceDate;
    f.formattingContext = _formattingContext;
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
/* By the largest unit that is not zero. */
- (NSString *)localizedStringFromDateComponents:(NSDateComponents *)components {
    int unit = 6;
    long value = 0;
    for (int u = 6; u >= 0; u--) {
        NSInteger v = [components valueForComponent:kUnitFlags[u]];
        if (u == 2 && v == NSDateComponentUndefined) v = components.weekOfYear;
        if (v == NSDateComponentUndefined || (!v && value)) continue;
        unit = u;
        value = (long)v;
    }
    return [self _phrase:value unit:unit];
}
- (NSString *)localizedStringForDate:(NSDate *)date relativeToDate:(NSDate *)ref {
    NSTimeInterval ti = [date timeIntervalSinceDate:ref];
    if (fabs(ti) >= 86400 && fabs(ti) < 7 * 86400) {
        /* days count calendar days, as a calendar would */
        NSTimeZone *tz = [NSTimeZone defaultTimeZone];
        BNDateFields a = BNDateFieldsFor(date, tz), b = BNDateFieldsFor(ref, tz);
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
    f.formattingContext = _formattingContext;
    if (_calendar) f.calendar = _calendar;
    if (_locale) f.locale = _locale;
    return f;
}
@end
