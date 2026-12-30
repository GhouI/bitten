/* CFDate, CFAbsoluteTime and Gregorian units. */
#define _GNU_SOURCE
#include <math.h>
#include <stdlib.h>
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

/* ---- a moment as a Gregorian date in a time zone ---- */

struct cf_gregorian_date { int32_t year; int8_t month, day, hour, minute; double second; };
static int days_in_month(long year, int month) {
    static const int lengths[] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
    return lengths[month - 1] + (month == 2 && year % 4 == 0 && (year % 100 || year % 400 == 0));
}
static struct tm wall_clock(double at, const void *zone, double *fraction) {
    double local = at + zone_offset(zone, at), whole = floor(local);
    time_t t = (time_t)whole + 978307200;
    struct tm tm;
    gmtime_r(&t, &tm);
    if (fraction) *fraction = local - whole;
    return tm;
}
static struct cf_gregorian_date d_CFAbsoluteTimeGetGregorianDate(double at, const void *zone) {
    double fraction;
    struct tm tm = wall_clock(at, zone, &fraction);
    return (struct cf_gregorian_date){tm.tm_year + 1900, (int8_t)(tm.tm_mon + 1), (int8_t)tm.tm_mday, (int8_t)tm.tm_hour, (int8_t)tm.tm_min,
                                      tm.tm_sec + fraction};
}
DX_FN(CFAbsoluteTimeGetGregorianDate);
static double d_CFGregorianDateGetAbsoluteTime(struct cf_gregorian_date d, const void *zone) {
    struct tm tm = {.tm_year = d.year - 1900, .tm_mon = d.month - 1, .tm_mday = d.day, .tm_hour = d.hour, .tm_min = d.minute};
    double local = (double)(timegm(&tm) - 978307200) + d.second, guess = local - zone_offset(zone, local);
    return local - zone_offset(zone, guess);
}
DX_FN(CFGregorianDateGetAbsoluteTime);
/* Which parts to look at: years 1, months 2, days 4, hours 8, minutes 16,
 * seconds 32. */
static Boolean d_CFGregorianDateIsValid(struct cf_gregorian_date d, unsigned long parts) {
    if ((parts & 1) && d.year <= 0) return 0;
    if ((parts & 2) && (d.month < 1 || d.month > 12)) return 0;
    if ((parts & 4) && (d.day < 1 || d.day > ((parts & 3) == 3 ? days_in_month(d.year, d.month) : 31))) return 0;
    if ((parts & 8) && (d.hour < 0 || d.hour > 23)) return 0;
    if ((parts & 16) && (d.minute < 0 || d.minute > 59)) return 0;
    return !(parts & 32) || (d.second >= 0 && d.second < 60);
}
DX_FN(CFGregorianDateIsValid);
static int32_t d_CFAbsoluteTimeGetDayOfWeek(double at, const void *zone) {     /* Monday is 1, Sunday 7 */
    int day = wall_clock(at, zone, NULL).tm_wday;
    return day ? day : 7;
}
DX_FN(CFAbsoluteTimeGetDayOfWeek);
static int32_t d_CFAbsoluteTimeGetDayOfYear(double at, const void *zone) { return wall_clock(at, zone, NULL).tm_yday + 1; }
DX_FN(CFAbsoluteTimeGetDayOfYear);
static int32_t d_CFAbsoluteTimeGetWeekOfYear(double at, const void *zone) {    /* ISO 8601 */
    struct tm tm = wall_clock(at, zone, NULL);
    char week[8];
    strftime(week, sizeof week, "%V", &tm);
    return atoi(week);
}
DX_FN(CFAbsoluteTimeGetWeekOfYear);
/* The asked-for units from `at2` to `at1`, the largest first; all have the
 * sign of the difference. */
static struct cf_gregorian_units d_CFAbsoluteTimeGetDifferenceAsGregorianUnits(double at1, double at2, const void *zone, unsigned long parts) {
    struct cf_gregorian_units total = {0};
    int sign = at1 < at2 ? -1 : 1;
    int32_t *const whole[] = {&total.years, &total.months, &total.days, &total.hours, &total.minutes};
    static const double lengths[] = {365.2425 * 86400, 30.436875 * 86400, 86400, 3600, 60};
    for (int i = 0; i < 5; i++) {
        if (!(parts >> i & 1)) continue;
        double left = fabs(at1 - d_CFAbsoluteTimeAddGregorianUnits(at2, zone, total));
        *whole[i] = sign * ((int32_t)(left / lengths[i]) + 1);
        while (*whole[i] && (at1 - d_CFAbsoluteTimeAddGregorianUnits(at2, zone, total)) * sign < 0) *whole[i] -= sign;
    }
    if (parts & 32) total.seconds = at1 - d_CFAbsoluteTimeAddGregorianUnits(at2, zone, total);
    return total;
}
DX_FN(CFAbsoluteTimeGetDifferenceAsGregorianUnits);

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
