/* CFDate, CFAbsoluteTime and Gregorian units. */
#define _GNU_SOURCE
#include <math.h>
#include <time.h>

#include "dx_objc.h"
#include "cf_internal.h"

struct cf_date {
    struct cf_object base;
    double time;
};

static Boolean date_equal(const void *left, const void *right) {
    const struct cf_date *a = left, *b = right;
    return a->time == b->time;
}
static CFHashCode date_hash(const void *object) {
    const struct cf_date *d = object;
    double time = d->time == 0 ? 0 : d->time;
    return cf_hash_bytes(&time, sizeof time);
}
static const struct cf_ops date_ops = {.equal = date_equal, .hash = date_hash};
CF_TYPE_ID(CFDate, CF_DATE);

static struct cf_date *d_CFDateCreate(const void *allocator, double time) {
    struct cf_date *d = cf_alloc(allocator, sizeof *d, CF_DATE, &date_ops);
    if (d) d->time = time;
    return d;
}
DX_FN(CFDateCreate);

static const double d_since_1970 = 978307200.0, d_since_1904 = 3061152000.0;
DX_EXPORT("_kCFAbsoluteTimeIntervalSince1970", &d_since_1970);
DX_EXPORT("_kCFAbsoluteTimeIntervalSince1904", &d_since_1904);

static double d_CFAbsoluteTimeGetCurrent(void) {
    struct timespec now;
    if (clock_gettime(CLOCK_REALTIME, &now)) return 0;
    return (double)now.tv_sec - 978307200.0 + now.tv_nsec / 1e9;
}
DX_FN(CFAbsoluteTimeGetCurrent);

/* Calendar arithmetic. Years and months move by the calendar, and a day past
 * the end of the month they land in stops at its last. The rest is seconds. */
struct cf_gregorian_units { int32_t years, months, days, hours, minutes; double seconds; };
/* A CFTimeZone is an NSTimeZone. */
static double zone_offset(const void *zone, double at) {
    long (*send)(const void *, dx_sel, const void *) = dx_registry_lookup("_objc_msgSend");
    if (!zone || !send) return 0;
    struct cf_date *date = d_CFDateCreate(NULL, at);
    double offset = (double)send(zone, dx_sel_register("secondsFromGMTForDate:"), date);
    d_CFRelease(date);
    return offset;
}
static double d_CFAbsoluteTimeAddGregorianUnits(double at, const void *zone, struct cf_gregorian_units u) {
    double local = at + zone_offset(zone, at), whole = floor(local), fraction = local - whole;
    if (u.years || u.months || u.days) {
        time_t t = (time_t)whole + 978307200;
        struct tm tm;
        gmtime_r(&t, &tm);
        static const int lengths[] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
        long month = (tm.tm_year + 1900L + u.years) * 12 + tm.tm_mon + u.months, year = month / 12;
        month %= 12;
        int last = lengths[month] + (month == 1 && year % 4 == 0 && (year % 100 || year % 400 == 0));
        tm.tm_year = (int)(year - 1900);
        tm.tm_mon = (int)month;
        if (tm.tm_mday > last) tm.tm_mday = last;
        tm.tm_mday += u.days;
        local = (double)(timegm(&tm) - 978307200) + fraction;
        /* The offset that holds at the wall-clock time arrived at. */
        double guess = local - zone_offset(zone, at);
        at = local - zone_offset(zone, guess);
    }
    return at + u.hours * 3600.0 + u.minutes * 60.0 + u.seconds;
}
DX_FN(CFAbsoluteTimeAddGregorianUnits);

double d_CFDateGetAbsoluteTime(const struct cf_date *d) { return d ? d->time : 0; }
DX_FN(CFDateGetAbsoluteTime);

static CFIndex d_CFDateCompare(const struct cf_date *a, const struct cf_date *b, void *context) {
    double left = d_CFDateGetAbsoluteTime(a), right = d_CFDateGetAbsoluteTime(b);
    return (left > right) - (left < right);
}
DX_FN(CFDateCompare);
static double d_CFDateGetTimeIntervalSinceDate(const struct cf_date *a, const struct cf_date *b) {
    return a->time - b->time;
}
DX_FN(CFDateGetTimeIntervalSinceDate);
