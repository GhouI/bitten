/* NSTimeZone, NSFormatter, NSISO8601DateFormatter and NSListFormatter,
 * the Objective-C counterparts of TimeZone, ISO8601FormatStyle and
 * ListFormatStyle (swift/TimeZone.swift, swift/ISO8601FormatStyle.swift and
 * swift/ListFormatStyle.swift), with the same rules: named zones read their
 * transitions from /usr/share/zoneinfo (TZif), the current zone is TZ or
 * /etc/localtime's target; lists are joined the en_US way ("a, b, and c"). */
#import <Foundation/Foundation.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/fcntl.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

/* ---- time zones ---- */

CFStringRef CFTimeZoneCopyLocalizedName(const void *zone, CFIndex style, CFLocaleRef locale) CF_RETURNS_RETAINED; /* CFFormatters.m */

typedef struct { int32_t offset; uint8_t dst; uint8_t abbr; } TZType;

/* Told when the system's zone changes: /etc/localtime, a link to the zone's
 * file, is then replaced. Watched once something waits for it. */
NSNotificationName const NSSystemTimeZoneDidChangeNotification = @"NSSystemTimeZoneDidChangeNotification";
static void _bn_day_may_differ(void);
void _bn_watch_time_zone(void) {
    static dispatch_source_t watch;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        int fd = open("/etc", O_EVTONLY | O_CLOEXEC);
        if (fd < 0) return;
        __block NSString *zone = [NSTimeZone systemTimeZone].name;
        watch = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, (uintptr_t)fd, DISPATCH_VNODE_WRITE, dispatch_get_main_queue());
        dispatch_source_set_event_handler(watch, ^{
            NSString *now = [NSTimeZone systemTimeZone].name;
            if ([now isEqualToString:zone]) return;
            zone = now;
            _bn_day_may_differ();
            [[NSNotificationCenter defaultCenter] postNotificationName:NSSystemTimeZoneDidChangeNotification object:nil];
        });
        dispatch_resume(watch);
    });
}

/* The next midnight is waited for by the wall clock, and looked for anew when
 * the clock or the time zone changes. */
NSNotificationName const NSCalendarDayChangedNotification = @"NSCalendarDayChangedNotification";
NSNotificationName const NSSystemClockDidChangeNotification = @"NSSystemClockDidChangeNotification";
int bn_clock_watch(void); /* sys.c */

static void look_at_day(void) {
    static dispatch_source_t midnight;
    static NSDate *today;
    static NSTimeZone *zone;
    if (!midnight) {
        midnight = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(midnight, ^{ look_at_day(); });
        dispatch_resume(midnight);
    }
    NSCalendar *calendar = NSCalendar.currentCalendar;
    calendar.timeZone = NSTimeZone.defaultTimeZone;
    NSDate *start = [calendar startOfDayForDate:[NSDate date]];
    BOOL changed = today && [zone isEqual:calendar.timeZone] && ![today isEqualToDate:start];
    today = start;
    zone = calendar.timeZone;
    NSDateComponents *day = [NSDateComponents new];
    day.day = 1;
    NSDate *next = [calendar dateByAddingComponents:day toDate:start options:0];
    struct timespec at = {(time_t)ceil(next.timeIntervalSince1970), 0};
    dispatch_source_set_timer(midnight, dispatch_walltime(&at, 0), DISPATCH_TIME_FOREVER, NSEC_PER_MSEC);
    if (changed) [[NSNotificationCenter defaultCenter] postNotificationName:NSCalendarDayChangedNotification object:nil];
}
static BOOL watching_clock;
static void _bn_day_may_differ(void) { if (watching_clock) look_at_day(); }
void _bn_watch_clock(void) {
    static dispatch_source_t watch;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        _bn_watch_time_zone();
        watching_clock = YES;
        dispatch_async(dispatch_get_main_queue(), ^{ look_at_day(); });
        int fd = bn_clock_watch();
        if (fd < 0) return;
        watch = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(watch, ^{
            uint64_t fired;
            if (read(fd, &fired, sizeof fired) >= 0 || errno != ECANCELED) return;
            [[NSNotificationCenter defaultCenter] postNotificationName:NSSystemClockDidChangeNotification object:nil];
            look_at_day();
        });
        dispatch_resume(watch);
    });
}

@implementation NSTimeZone {
    NSString *_name;
    BOOL _fixed;
    NSInteger _offset;
    int64_t *_times;
    uint8_t *_idx;
    int _ntimes;
    TZType *_types;
    int _ntypes;
    char *_abbrs;
    int _nabbrs;
    NSData *_data;
}

static NSString *gmt_name(NSInteger off) {
    if (off == 0) return @"GMT";
    NSInteger a = off < 0 ? -off : off;
    return [NSString stringWithFormat:@"GMT%c%02ld%02ld", off < 0 ? '-' : '+', (long)(a / 3600), (long)(a % 3600 / 60)];
}

static BOOL parse_offset(NSString *s, NSInteger *out) {
    const char *p = s.UTF8String;
    if (!strncmp(p, "GMT", 3) || !strncmp(p, "UTC", 3)) p += 3;
    if (*p != '+' && *p != '-') return NO;
    int neg = *p++ == '-';
    char digits[8];
    int n = 0;
    for (; *p && n < 7; p++) {
        if (*p == ':') continue;
        if (!isdigit((unsigned char)*p)) return NO;
        digits[n++] = *p;
    }
    if (!n || n > 4 || *p) return NO;
    digits[n] = 0;
    int h, m = 0;
    if (n <= 2) h = atoi(digits);
    else {
        m = atoi(digits + n - 2);
        digits[n - 2] = 0;
        h = atoi(digits);
    }
    NSInteger total = h * 3600 + m * 60;
    *out = neg ? -total : total;
    return YES;
}

- (void)dealloc {
    free(_times);
    free(_idx);
    free(_types);
    free(_abbrs);
}

- (BOOL)_bn_load:(NSString *)name {
    if ([name containsString:@".."] || [name hasPrefix:@"/"]) return NO;
    return [self _bn_read:[NSData dataWithContentsOfFile:[@"/usr/share/zoneinfo/" stringByAppendingString:name]]];
}
/* A time zone file's contents. */
- (BOOL)_bn_read:(NSData *)data {
    const uint8_t *b = data.bytes;
    size_t n = data.length;
#define BE32(i) ((int32_t)((uint32_t)b[i] << 24 | (uint32_t)b[(i) + 1] << 16 | (uint32_t)b[(i) + 2] << 8 | b[(i) + 3]))
    if (n < 44 || memcmp(b, "TZif", 4)) return NO;
    int isutc = BE32(20), isstd = BE32(24), leap = BE32(28), timecnt = BE32(32), typecnt = BE32(36), charcnt = BE32(40);
    size_t need = 44 + (size_t)timecnt * 5 + (size_t)typecnt * 6 + (size_t)charcnt + (size_t)leap * 8 + isstd + isutc;
    if (n < need || typecnt <= 0) return NO;
    _data = [data copy];
    size_t p = 44;
    _ntimes = timecnt;
    _times = calloc(timecnt ? timecnt : 1, sizeof *_times);
    for (int i = 0; i < timecnt; i++) _times[i] = BE32(p + i * 4);
    p += timecnt * 4;
    _idx = malloc(timecnt ? timecnt : 1);
    memcpy(_idx, b + p, timecnt);
    p += timecnt;
    _ntypes = typecnt;
    _types = calloc(typecnt, sizeof *_types);
    for (int i = 0; i < typecnt; i++) {
        _types[i].offset = BE32(p + i * 6);
        _types[i].dst = b[p + i * 6 + 4];
        _types[i].abbr = b[p + i * 6 + 5];
    }
    p += typecnt * 6;
    _nabbrs = charcnt;
    _abbrs = malloc(charcnt + 1);
    memcpy(_abbrs, b + p, charcnt);
    _abbrs[charcnt] = 0;
#undef BE32
    return YES;
}

- (instancetype)initWithName:(NSString *)name {
    if (!name) return nil;
    if ((self = [super init])) {
        NSInteger off;
        if ([name isEqualToString:@"GMT"] || [name isEqualToString:@"UTC"] || [name isEqualToString:@"Etc/UTC"]) {
            _fixed = YES;
            _name = [name isEqualToString:@"UTC"] ? @"UTC" : @"GMT";
        } else if (parse_offset(name, &off)) {
            _fixed = YES;
            _offset = off;
            _name = gmt_name(off);
        } else if ([self _bn_load:name]) {
            _name = [name copy];
        } else {
            return nil;
        }
    }
    return self;
}
+ (instancetype)timeZoneWithName:(NSString *)name { return [[self alloc] initWithName:name]; }
+ (instancetype)timeZoneForSecondsFromGMT:(NSInteger)seconds {
    NSTimeZone *z = [self new];
    z->_fixed = YES;
    z->_offset = seconds;
    z->_name = gmt_name(seconds);
    return z;
}
- (instancetype)initWithName:(NSString *)name data:(NSData *)data {
    if (!data) return [self initWithName:name];
    if (!name || !(self = [super init]) || ![self _bn_read:data]) return nil;
    _name = [name copy];
    return self;
}
+ (instancetype)timeZoneWithName:(NSString *)name data:(NSData *)data { return [[self alloc] initWithName:name data:data]; }
/* A zone that is only an offset has a file of one kind of time. */
- (NSData *)data {
    if (_data) return _data;
    const char *text = [self abbreviationForDate:[NSDate date]].UTF8String;
    uint8_t file[44 + 6] = "TZif";
    uint32_t length = (uint32_t)strlen(text) + 1, offset = (uint32_t)_offset;
    file[39] = 1, file[43] = (uint8_t)length;
    for (int i = 0; i < 4; i++) file[44 + i] = (uint8_t)(offset >> (24 - 8 * i));
    NSMutableData *data = [NSMutableData dataWithBytes:file length:sizeof file];
    [data appendBytes:text length:length];
    return data;
}
- (BOOL)isEqualToTimeZone:(NSTimeZone *)other { return [_name isEqualToString:other.name] && (!_data || [_data isEqual:other.data]); }

static NSDictionary<NSString *, NSString *> *abbreviations;
+ (NSDictionary<NSString *, NSString *> *)abbreviationDictionary {
    @synchronized([NSTimeZone class]) {
        if (!abbreviations) abbreviations = @{
            @"ADT": @"America/Halifax", @"AKDT": @"America/Juneau", @"AKST": @"America/Juneau", @"ART": @"America/Argentina/Buenos_Aires",
            @"AST": @"America/Halifax", @"BDT": @"Asia/Dhaka", @"BRST": @"America/Sao_Paulo", @"BRT": @"America/Sao_Paulo", @"BST": @"Europe/London",
            @"CAT": @"Africa/Harare", @"CDT": @"America/Chicago", @"CEST": @"Europe/Paris", @"CET": @"Europe/Paris", @"CLST": @"America/Santiago",
            @"CLT": @"America/Santiago", @"COT": @"America/Bogota", @"CST": @"America/Chicago", @"EAT": @"Africa/Addis_Ababa", @"EDT": @"America/New_York",
            @"EEST": @"Europe/Athens", @"EET": @"Europe/Athens", @"EST": @"America/New_York", @"GMT": @"GMT", @"GST": @"Asia/Dubai",
            @"HKT": @"Asia/Hong_Kong", @"HST": @"Pacific/Honolulu", @"ICT": @"Asia/Bangkok", @"IRST": @"Asia/Tehran", @"IST": @"Asia/Kolkata",
            @"JST": @"Asia/Tokyo", @"KST": @"Asia/Seoul", @"MDT": @"America/Denver", @"MSD": @"Europe/Moscow", @"MSK": @"Europe/Moscow",
            @"MST": @"America/Denver", @"NDT": @"America/St_Johns", @"NST": @"America/St_Johns", @"NZDT": @"Pacific/Auckland", @"NZST": @"Pacific/Auckland",
            @"PDT": @"America/Los_Angeles", @"PET": @"America/Lima", @"PHT": @"Asia/Manila", @"PKT": @"Asia/Karachi", @"PST": @"America/Los_Angeles",
            @"SGT": @"Asia/Singapore", @"TRST": @"Europe/Istanbul", @"TRT": @"Europe/Istanbul", @"UTC": @"UTC", @"WAT": @"Africa/Lagos",
            @"WEST": @"Europe/Lisbon", @"WET": @"Europe/Lisbon", @"WIT": @"Asia/Jakarta"};
        return abbreviations;
    }
}
+ (void)setAbbreviationDictionary:(NSDictionary<NSString *, NSString *> *)names {
    @synchronized([NSTimeZone class]) { abbreviations = [names copy]; }
}
/* An abbreviation, or an offset written "GMT+3". */
+ (instancetype)timeZoneWithAbbreviation:(NSString *)a {
    NSString *name = [self abbreviationDictionary][a] ?: [self abbreviationDictionary][a.uppercaseString];
    NSInteger offset;
    return name ? [self timeZoneWithName:name] : a && parse_offset(a, &offset) ? [self timeZoneForSecondsFromGMT:offset] : nil;
}
/* The release of the zone files the host has. */
+ (NSString *)timeZoneDataVersion {
    NSString *text = [NSString stringWithContentsOfFile:@"/usr/share/zoneinfo/+VERSION" encoding:NSUTF8StringEncoding error:NULL];
    if (!text) text = [[NSString stringWithContentsOfFile:@"/usr/share/zoneinfo/tzdata.zi" encoding:NSUTF8StringEncoding error:NULL]
                          componentsSeparatedByString:@"\n"].firstObject;
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    return [[text stringByTrimmingCharactersInSet:space] componentsSeparatedByCharactersInSet:space].lastObject ?: @"";
}

static NSTimeZone *default_zone;
+ (NSTimeZone *)systemTimeZone {
    const char *tz = getenv("TZ");
    if (tz && *tz) {
        NSTimeZone *z = [self timeZoneWithName:@(tz[0] == ':' ? tz + 1 : tz)];
        if (z) return z;
    }
    char buf[1024];
    ssize_t n = readlink("/etc/localtime", buf, sizeof buf - 1);
    if (n > 0) {
        buf[n] = 0;
        const char *z = strstr(buf, "zoneinfo/");
        NSTimeZone *t = z ? [self timeZoneWithName:@(z + 9)] : nil;
        if (t) return t;
    }
    return [self timeZoneWithName:@"GMT"];
}
+ (NSTimeZone *)defaultTimeZone { return default_zone ?: [self systemTimeZone]; }
+ (void)setDefaultTimeZone:(NSTimeZone *)z { default_zone = [z copy]; }
+ (NSTimeZone *)localTimeZone { return [self defaultTimeZone]; }

- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)name { return _name; }

- (const TZType *)_bn_typeAt:(NSTimeInterval)t {
    if (_fixed || !_ntypes) return NULL;
    int64_t when = (int64_t)t;
    int lo = 0, hi = _ntimes;
    while (lo < hi) {
        int mid = (lo + hi) / 2;
        if (_times[mid] <= when) lo = mid + 1; else hi = mid;
    }
    if (lo == 0) {
        for (int i = 0; i < _ntypes; i++) if (!_types[i].dst) return &_types[i];
        return &_types[0];
    }
    int i = _idx[lo - 1];
    return i < _ntypes ? &_types[i] : &_types[0];
}
- (NSInteger)secondsFromGMTForDate:(NSDate *)d {
    const TZType *t = [self _bn_typeAt:d.timeIntervalSince1970];
    return t ? t->offset : _offset;
}
- (NSInteger)secondsFromGMT { return [self secondsFromGMTForDate:[NSDate date]]; }
- (NSString *)abbreviationForDate:(NSDate *)d {
    const TZType *t = [self _bn_typeAt:d.timeIntervalSince1970];
    if (!t) return gmt_name(_offset);
    return t->abbr < _nabbrs ? @(_abbrs + t->abbr) : nil;
}
- (NSString *)abbreviation { return [self abbreviationForDate:[NSDate date]]; }
- (BOOL)isDaylightSavingTimeForDate:(NSDate *)d {
    const TZType *t = [self _bn_typeAt:d.timeIntervalSince1970];
    return t ? t->dst != 0 : NO;
}
- (NSTimeInterval)daylightSavingTimeOffsetForDate:(NSDate *)d {
    const TZType *t = [self _bn_typeAt:d.timeIntervalSince1970];
    if (!t || !t->dst) return 0;
    for (NSDate *at = d; (at = [self nextDaylightSavingTimeTransitionAfterDate:at]);) {
        const TZType *standard = [self _bn_typeAt:at.timeIntervalSince1970];
        if (!standard->dst) return t->offset - standard->offset;
    }
    return 3600;
}
- (NSTimeInterval)daylightSavingTimeOffset { return [self daylightSavingTimeOffsetForDate:[NSDate date]]; }
- (BOOL)isDaylightSavingTime { return [self isDaylightSavingTimeForDate:[NSDate date]]; }
- (NSDate *)nextDaylightSavingTimeTransitionAfterDate:(NSDate *)d {
    int64_t when = (int64_t)__builtin_floor(d.timeIntervalSince1970);
    for (int i = 0; i < _ntimes; i++) {
        if (_times[i] <= when) continue;
        const TZType *before = [self _bn_typeAt:_times[i] - 1], *after = [self _bn_typeAt:_times[i]];
        if (before->dst != after->dst || before->offset != after->offset)
            return [NSDate dateWithTimeIntervalSince1970:_times[i]];
    }
    return nil;
}
- (NSDate *)nextDaylightSavingTimeTransition { return [self nextDaylightSavingTimeTransitionAfterDate:[NSDate date]]; }
- (NSString *)localizedName:(NSTimeZoneNameStyle)style locale:(NSLocale *)locale {
    return (__bridge_transfer id)CFTimeZoneCopyLocalizedName((__bridge const void *)self, style,
                                                             (__bridge CFLocaleRef)(locale ?: [NSLocale currentLocale]));
}
+ (void)resetSystemTimeZone {} /* the system's zone is read each time */
+ (NSArray<NSString *> *)knownTimeZoneNames {
    static NSArray *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *found = [NSMutableArray arrayWithObject:@"GMT"];
        NSString *table = [NSString stringWithContentsOfFile:@"/usr/share/zoneinfo/zone.tab" encoding:NSUTF8StringEncoding error:NULL];
        for (NSString *line in [table componentsSeparatedByString:@"\n"]) {
            NSArray *columns = [line componentsSeparatedByString:@"\t"];
            if (![line hasPrefix:@"#"] && columns.count > 2) [found addObject:columns[2]];
        }
        names = [found sortedArrayUsingSelector:@selector(compare:)];
    });
    return names;
}
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[NSTimeZone class]] && [((NSTimeZone *)o).name isEqualToString:_name]; }
- (NSUInteger)hash { return _name.hash; }
- (NSString *)description {
    return [NSString stringWithFormat:@"%@ (%@) offset %ld", _name, self.abbreviation, (long)self.secondsFromGMT];
}
@end

/* ---- formatters ---- */

@implementation NSFormatter
- (NSString *)stringForObjectValue:(id)obj { return nil; }
- (NSString *)editingStringForObjectValue:(id)obj { return [self stringForObjectValue:obj]; }
- (NSAttributedString *)attributedStringForObjectValue:(id)obj withDefaultAttributes:(NSDictionary *)attributes { return nil; }
- (BOOL)getObjectValue:(id *)obj forString:(NSString *)string errorDescription:(NSString **)error { return NO; }
- (BOOL)isPartialStringValid:(NSString *)partial newEditingString:(NSString **)replacement errorDescription:(NSString **)error { return YES; }
- (BOOL)isPartialStringValid:(NSString **)partial proposedSelectedRange:(NSRange *)selected originalString:(NSString *)original
       originalSelectedRange:(NSRange)originalRange errorDescription:(NSString **)error {
    __autoreleasing NSString *replacement = nil;
    if ([self isPartialStringValid:*partial newEditingString:&replacement errorDescription:error]) return YES;
    *partial = replacement;
    if (replacement && selected) *selected = NSMakeRange(replacement.length, 0);
    return NO;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (instancetype)initWithCoder:(NSCoder *)coder { return [self init]; }
@end

@implementation NSISO8601DateFormatter {
    NSTimeZone *_tz;
}
@synthesize formatOptions = _formatOptions;
- (instancetype)init {
    if ((self = [super init])) {
        _tz = [NSTimeZone timeZoneWithName:@"GMT"];
        _formatOptions = NSISO8601DateFormatWithInternetDateTime;
    }
    return self;
}
- (NSTimeZone *)timeZone { return _tz; }
- (void)setTimeZone:(NSTimeZone *)tz { _tz = tz ?: [NSTimeZone timeZoneWithName:@"GMT"]; }

+ (NSString *)stringFromDate:(NSDate *)date timeZone:(NSTimeZone *)tz formatOptions:(NSISO8601DateFormatOptions)o {
    NSISO8601DateFormatter *f = [self new];
    f.timeZone = tz;
    f.formatOptions = o;
    return [f stringFromDate:date];
}

- (NSString *)stringFromDate:(NSDate *)date {
    NSISO8601DateFormatOptions o = _formatOptions;
    NSTimeInterval t = date.timeIntervalSince1970;
    NSInteger off = [_tz secondsFromGMTForDate:date];
    double local = t + off;
    time_t secs = (time_t)floor(local);
    struct tm tmv;
    gmtime_r(&secs, &tmv);
    NSMutableString *s = [NSMutableString string];
    const char *ds = (o & NSISO8601DateFormatWithDashSeparatorInDate) ? "-" : "";
    const char *ts = (o & NSISO8601DateFormatWithColonSeparatorInTime) ? ":" : "";
    BOOL any = NO;
    if (o & NSISO8601DateFormatWithYear) { [s appendFormat:@"%04d", tmv.tm_year + 1900]; any = YES; }
    if (o & NSISO8601DateFormatWithMonth) { [s appendFormat:@"%s%02d", any ? ds : "", tmv.tm_mon + 1]; any = YES; }
    if (o & NSISO8601DateFormatWithDay) { [s appendFormat:@"%s%02d", any ? ds : "", tmv.tm_mday]; any = YES; }
    if (o & NSISO8601DateFormatWithTime) {
        if (any) [s appendString:(o & NSISO8601DateFormatWithSpaceBetweenDateAndTime) ? @" " : @"T"];
        [s appendFormat:@"%02d%s%02d%s%02d", tmv.tm_hour, ts, tmv.tm_min, ts, tmv.tm_sec];
        if (o & NSISO8601DateFormatWithFractionalSeconds)
            [s appendFormat:@".%03d", (int)lround((local - floor(local)) * 1000) % 1000];
    }
    if (o & NSISO8601DateFormatWithTimeZone) {
        if (off == 0) [s appendString:@"Z"];
        else {
            NSInteger a = off < 0 ? -off : off;
            [s appendFormat:@"%c%02ld%s%02ld", off < 0 ? '-' : '+', (long)(a / 3600),
                            (o & NSISO8601DateFormatWithColonSeparatorInTimeZone) ? ":" : "", (long)(a % 3600 / 60)];
        }
    }
    return s;
}

/* Dates in the shape the options describe, separators optional. */
- (NSDate *)dateFromString:(NSString *)string {
    const char *p = string.UTF8String;
    if (!p) return nil;
    int y = 1970, mo = 1, d = 1, h = 0, mi = 0, se = 0, n;
    double frac = 0;
    NSInteger off = -1;
#define NUM(width, var)                                                         \
    do {                                                                        \
        int v_ = 0;                                                             \
        for (n = 0; n < (width); n++) {                                         \
            if (!isdigit((unsigned char)p[n])) return nil;                      \
            v_ = v_ * 10 + p[n] - '0';                                          \
        }                                                                       \
        p += (width);                                                           \
        (var) = v_;                                                             \
    } while (0)
    NSISO8601DateFormatOptions o = _formatOptions;
    if (o & (NSISO8601DateFormatWithYear | NSISO8601DateFormatWithMonth | NSISO8601DateFormatWithDay)) {
        if (o & NSISO8601DateFormatWithYear) NUM(4, y);
        if (*p == '-') p++;
        if (o & NSISO8601DateFormatWithMonth) NUM(2, mo);
        if (*p == '-') p++;
        if (o & NSISO8601DateFormatWithDay) NUM(2, d);
    }
    if (o & NSISO8601DateFormatWithTime) {
        if (*p == 'T' || *p == 't' || *p == ' ') p++;
        NUM(2, h);
        if (*p == ':') p++;
        NUM(2, mi);
        if (*p == ':') p++;
        NUM(2, se);
        if (*p == '.' || *p == ',') {
            p++;
            double scale = 0.1;
            while (isdigit((unsigned char)*p)) { frac += (*p++ - '0') * scale; scale /= 10; }
        }
    }
    if (*p == 'Z' || *p == 'z') { off = 0; p++; }
    else if (*p == '+' || *p == '-') {
        int neg = *p++ == '-', oh, om = 0;
        NUM(2, oh);
        if (*p == ':') p++;
        if (isdigit((unsigned char)*p)) NUM(2, om);
        off = (oh * 3600 + om * 60) * (neg ? -1 : 1);
    }
#undef NUM
    if (*p || mo < 1 || mo > 12 || d < 1 || d > 31 || h > 24 || mi > 59 || se > 60) return nil;
    struct tm tmv = {0};
    tmv.tm_year = y - 1900;
    tmv.tm_mon = mo - 1;
    tmv.tm_mday = d;
    tmv.tm_hour = h;
    tmv.tm_min = mi;
    tmv.tm_sec = se;
    double utc = (double)timegm(&tmv);
    if (off < 0 && !(o & NSISO8601DateFormatWithTimeZone)) off = [_tz secondsFromGMT];
    if (off == -1) off = 0;
    return [NSDate dateWithTimeIntervalSince1970:utc - off + frac];
}
- (NSString *)stringForObjectValue:(id)obj {
    return [obj isKindOfClass:[NSDate class]] ? [self stringFromDate:obj] : nil;
}
@end

/* Each locale's list joins (CLDR's, generated): by identifier, then
 * language, then en_US. */
#include "NSListLocales.h"
static const ListLocaleRow *list_locale_row(NSLocale *locale) {
    NSString *ident = [locale.localeIdentifier stringByReplacingOccurrencesOfString:@"-" withString:@"_"] ?: @"";
    NSString *lang = [[[ident componentsSeparatedByString:@"@"].firstObject componentsSeparatedByString:@"_"] firstObject] ?: @"";
    NSRange at = [ident rangeOfString:@"@"];
    NSString *want = at.location == NSNotFound ? ident : [ident substringToIndex:at.location];
    size_t n = sizeof list_locale_rows / sizeof *list_locale_rows;
    for (size_t i = 0; i < n; i++)
        if (!strcmp(list_locale_rows[i].id, want.UTF8String)) return &list_locale_rows[i];
    NSString *prefix = [lang stringByAppendingString:@"_"];
    for (size_t i = 0; i < n; i++)
        if (lang.length && !strncmp(list_locale_rows[i].id, prefix.UTF8String, prefix.length)) return &list_locale_rows[i];
    return &list_locale_rows[0];
}

/* An item isolated (U+2068 ... U+2069) when it holds a letter written the
 * other way from the locale's language; the join before the last item
 * changed by it (Spanish "y"/"e", "o"/"u"; Hebrew "ו-"/"ו"), as ICU does
 * (the Swift list style's _listItem and _listJoin). */
static BOOL rtl_char(unichar c) { return (c >= 0x0590 && c <= 0x08FF) || (c >= 0xFB1D && c <= 0xFDFF) || (c >= 0xFE70 && c <= 0xFEFF); }
static NSString *list_item(NSString *item, NSString *lang) {
    BOOL rtlLocale = [@[ @"he", @"iw", @"ar", @"fa", @"ur", @"yi", @"ps", @"sd", @"ug", @"dv", @"ckb" ] containsObject:lang];
    NSCharacterSet *letters = [NSCharacterSet letterCharacterSet];
    for (NSUInteger i = 0; i < item.length; i++) {
        unichar c = [item characterAtIndex:i];
        BOOL r = rtl_char(c), l = !r && ([letters characterIsMember:c] || (c >= 0xE000 && c <= 0xF8FF));
        if (rtlLocale ? l : r) return [NSString stringWithFormat:@"\u2068%@\u2069", item];
    }
    return item;
}
static NSString *list_join(const char *join, NSString *item, NSString *lang) {
    NSString *j = @(join), *low = item.lowercaseString;
    if ([lang isEqualToString:@"es"] && [j isEqualToString:@" y "]) {
        BOOL e = [low hasPrefix:@"i"] ||
                 ([low hasPrefix:@"hi"] && (low.length == 2 || ([low characterAtIndex:2] != 'a' && [low characterAtIndex:2] != 'e')));
        return e ? @" e " : j;
    }
    if ([lang isEqualToString:@"es"] && [j isEqualToString:@" o "])
        return [low hasPrefix:@"o"] || [low hasPrefix:@"ho"] || [low hasPrefix:@"8"] || [low isEqualToString:@"11"] ? @" u " : j;
    if ([lang isEqualToString:@"he"] && [j hasSuffix:@"\u05D5-"] && item.length && [item characterAtIndex:0] >= 0x05D0 &&
        [item characterAtIndex:0] <= 0x05EA)
        return [j substringToIndex:j.length - 1];
    return j;
}

@implementation NSListFormatter {
    NSLocale *_locale;
}
@synthesize itemFormatter = _itemFormatter;
- (NSLocale *)locale { return _locale ?: [NSLocale currentLocale]; }
- (void)setLocale:(NSLocale *)locale { _locale = [locale copy]; }
+ (NSString *)localizedStringByJoiningStrings:(NSArray<NSString *> *)strings {
    return [[self new] stringFromItems:strings];
}
- (NSString *)stringFromItems:(NSArray *)items {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (id item in items) {
        NSString *s = _itemFormatter ? [_itemFormatter stringForObjectValue:item] : nil;
        [parts addObject:s ?: [item description]];
    }
    const ListLocaleRow *row = list_locale_row(self.locale);
    NSString *lang = [[[[self.locale.localeIdentifier stringByReplacingOccurrencesOfString:@"-" withString:@"_"]
        componentsSeparatedByString:@"@"].firstObject componentsSeparatedByString:@"_"] firstObject] ?: @"";
    NSArray<NSString *> *raw = [parts copy];
    for (NSUInteger i = 0; i < parts.count; i++) parts[i] = list_item(parts[i], lang);
    switch (parts.count) {
    case 0: return @"";
    case 1: return parts[0];
    case 2: return [NSString stringWithFormat:@"%@%@%@", parts[0], list_join(row->two, raw[1], lang), parts[1]];
    default: {
        NSMutableString *out = [NSMutableString stringWithFormat:@"%@%s%@", parts[0], row->start, parts[1]];
        for (NSUInteger i = 2; i < parts.count; i++)
            [out appendFormat:@"%@%@", i == parts.count - 1 ? list_join(row->end, raw[i], lang) : @(row->middle), parts[i]];
        return out;
    }
    }
}
- (NSString *)stringForObjectValue:(id)obj {
    return [obj isKindOfClass:[NSArray class]] ? [self stringFromItems:obj] : nil;
}
@end
