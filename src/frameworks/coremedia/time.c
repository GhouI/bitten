/* CMTime: rational times with infinities, an indefinite value and epochs.
 * Arithmetic keeps exact results where they fit and marks rounded ones. */
#include <math.h>
#include <stdio.h>

#include "cm.h"

enum { ROUND_HALF_AWAY = 1, ROUND_TOWARD_ZERO, ROUND_AWAY, ROUND_QUICKTIME, ROUND_UP, ROUND_DOWN };
#define MAX_TIMESCALE INT32_MAX

const cm_time d_kCMTimeInvalid = {0}, d_kCMTimeZero = {0, 1, TIME_VALID, 0};
static const cm_time d_kCMTimeIndefinite = {0, 0, TIME_VALID | TIME_INDEFINITE, 0},
    d_kCMTimePositiveInfinity = {0, 0, TIME_VALID | TIME_POSITIVE_INFINITY, 0},
    d_kCMTimeNegativeInfinity = {0, 0, TIME_VALID | TIME_NEGATIVE_INFINITY, 0};
DX_EXPORT("_kCMTimeInvalid", &d_kCMTimeInvalid);
DX_EXPORT("_kCMTimeZero", &d_kCMTimeZero);
DX_EXPORT("_kCMTimeIndefinite", &d_kCMTimeIndefinite);
DX_EXPORT("_kCMTimePositiveInfinity", &d_kCMTimePositiveInfinity);
DX_EXPORT("_kCMTimeNegativeInfinity", &d_kCMTimeNegativeInfinity);
static const cm_time_range d_kCMTimeRangeInvalid = {0},
    d_kCMTimeRangeZero = {{0, 1, TIME_VALID, 0}, {0, 1, TIME_VALID, 0}};
DX_EXPORT("_kCMTimeRangeInvalid", &d_kCMTimeRangeInvalid);
DX_EXPORT("_kCMTimeRangeZero", &d_kCMTimeRangeZero);
static const cm_timing d_kCMTimingInfoInvalid = {0};
DX_EXPORT("_kCMTimingInfoInvalid", &d_kCMTimingInfoInvalid);

#define TIME_TAGS(X) \
    X(kCMTimeValueKey, "value") X(kCMTimeScaleKey, "timescale") X(kCMTimeEpochKey, "epoch") \
    X(kCMTimeFlagsKey, "flags") X(kCMTimeRangeStartKey, "start") X(kCMTimeRangeDurationKey, "duration")
#define DECLARE(tag, value) static const void *d_##tag; DX_EXPORT("_" #tag, &d_##tag);
TIME_TAGS(DECLARE)
__attribute__((constructor)) static void time_tags(void) {
#define INITIALIZE(tag, value) d_##tag = d___CFStringMakeConstantString(value);
    TIME_TAGS(INITIALIZE)
}

static cm_time d_CMTimeMakeWithEpoch(int64_t value, int32_t timescale, int64_t epoch) {
    if (timescale <= 0) return d_kCMTimeInvalid;
    return (cm_time){value, timescale, TIME_VALID, epoch};
}
DX_FN(CMTimeMakeWithEpoch);
cm_time d_CMTimeMake(int64_t value, int32_t timescale) { return d_CMTimeMakeWithEpoch(value, timescale, 0); }
DX_FN(CMTimeMake);

/* n / d with one of the rounding methods; d is positive. */
static __int128 divide(__int128 n, __int128 d, uint32_t method, bool *inexact) {
    __int128 q = n / d, r = n % d;
    int away = n < 0 ? -1 : 1;
    if (!r) return q;
    *inexact = true;
    switch (method) {
    case ROUND_TOWARD_ZERO: return q;
    case ROUND_AWAY: return q + away;
    case ROUND_UP: return q + (n > 0);
    case ROUND_DOWN: return q - (n < 0);
    default: return (r < 0 ? -r : r) * 2 >= d ? q + away : q;
    }
}
/* The value n / d seconds, at the given scale or the largest that fits. */
static cm_time fit(__int128 n, __int128 d, int64_t scale, uint32_t method, uint32_t flags, int64_t epoch) {
    for (;; scale = scale / 2 ? scale / 2 : 1) {
        bool inexact = false;
        __int128 v = divide(n * scale, d, method, &inexact);
        if (v > INT64_MAX || v < INT64_MIN) {
            if (scale == 1) return v > 0 ? d_kCMTimePositiveInfinity : d_kCMTimeNegativeInfinity;
            continue;
        }
        return (cm_time){(int64_t)v, (int32_t)scale,
                         TIME_VALID | (flags & TIME_ROUNDED) | (inexact ? TIME_ROUNDED : 0), epoch};
    }
}

static cm_time d_CMTimeMakeWithSeconds(double seconds, int32_t scale) {
    if (isnan(seconds)) return d_kCMTimeInvalid;
    if (isinf(seconds)) return seconds > 0 ? d_kCMTimePositiveInfinity : d_kCMTimeNegativeInfinity;
    if (scale <= 0) return d_kCMTimeInvalid;
    while (fabs(seconds * scale) >= 0x1p63 && scale > 1) scale /= 2;
    if (fabs(seconds * scale) >= 0x1p63) return seconds > 0 ? d_kCMTimePositiveInfinity : d_kCMTimeNegativeInfinity;
    double exact = seconds * scale, value = round(exact);
    cm_time t = d_CMTimeMake((int64_t)value, scale);
    if (value != exact) t.flags |= TIME_ROUNDED;
    return t;
}
DX_FN(CMTimeMakeWithSeconds);

static double d_CMTimeGetSeconds(cm_time t) {
    if (!(t.flags & TIME_VALID) || (t.flags & TIME_INDEFINITE)) return NAN;
    if (t.flags & TIME_POSITIVE_INFINITY) return INFINITY;
    if (t.flags & TIME_NEGATIVE_INFINITY) return -INFINITY;
    return t.timescale ? (double)t.value / t.timescale : NAN;
}
DX_FN(CMTimeGetSeconds);

static cm_time d_CMTimeConvertScale(cm_time t, int32_t scale, uint32_t method) {
    if (!cm_numeric(t)) return t;
    if (scale <= 0) return d_kCMTimeInvalid;
    if (scale == t.timescale) return t;
    if (method == ROUND_QUICKTIME) {
        method = scale < t.timescale ? ROUND_TOWARD_ZERO : ROUND_AWAY;
        cm_time r = fit(t.value, t.timescale, scale, method, t.flags, t.epoch);
        if (!r.value && t.value) r.value = t.value < 0 ? -1 : 1; /* never lose a time altogether */
        return r;
    }
    return fit(t.value, t.timescale, scale, method, t.flags, t.epoch);
}
DX_FN(CMTimeConvertScale);

static int64_t common_scale(int64_t a, int64_t b) {
    int64_t x = a, y = b;
    while (y) { int64_t r = x % y; x = y; y = r; }
    int64_t scale = a / x * b;
    return scale > MAX_TIMESCALE ? MAX_TIMESCALE : scale;
}

static cm_time combine(cm_time a, cm_time b, int sign) {
    if (!(a.flags & b.flags & TIME_VALID)) return d_kCMTimeInvalid;
    uint32_t up = sign > 0 ? TIME_POSITIVE_INFINITY : TIME_NEGATIVE_INFINITY;
    uint32_t down = sign > 0 ? TIME_NEGATIVE_INFINITY : TIME_POSITIVE_INFINITY;
    bool more = (a.flags & TIME_POSITIVE_INFINITY) || (b.flags & up);
    bool less = (a.flags & TIME_NEGATIVE_INFINITY) || (b.flags & down);
    if (more && less) return d_kCMTimeInvalid;
    if (more) return d_kCMTimePositiveInfinity;
    if (less) return d_kCMTimeNegativeInfinity;
    if ((a.flags | b.flags) & TIME_INDEFINITE) return d_kCMTimeIndefinite;
    if (a.timescale <= 0 || b.timescale <= 0) return d_kCMTimeInvalid;
    int64_t epoch;
    if (sign < 0 && a.epoch == b.epoch) epoch = 0; /* a duration */
    else if (!b.epoch || a.epoch == b.epoch) epoch = a.epoch;
    else if (!a.epoch) epoch = b.epoch;
    else return d_kCMTimeInvalid;
    __int128 d = (__int128)a.timescale * b.timescale;
    __int128 n = (__int128)a.value * b.timescale + sign * (__int128)b.value * a.timescale;
    int64_t scale = common_scale(a.timescale, b.timescale);
    return fit(n, d, scale, ROUND_HALF_AWAY, a.flags | b.flags, epoch);
}
cm_time d_CMTimeAdd(cm_time a, cm_time b) { return combine(a, b, 1); }
DX_FN(CMTimeAdd);
static cm_time d_CMTimeSubtract(cm_time a, cm_time b) { return combine(a, b, -1); }
DX_FN(CMTimeSubtract);

static cm_time scaled(cm_time t, __int128 by, int64_t over) {
    if (!(t.flags & TIME_VALID) || !over) return d_kCMTimeInvalid;
    if (over < 0) { by = -by; over = -over; }
    if (t.flags & TIME_INDEFINITE) return t;
    if (t.flags & TIME_IMPLIED) {
        if (!by) return d_kCMTimeInvalid;
        bool positive = !!(t.flags & TIME_POSITIVE_INFINITY) == (by > 0);
        return positive ? d_kCMTimePositiveInfinity : d_kCMTimeNegativeInfinity;
    }
    return fit(t.value * by, (__int128)t.timescale * over, t.timescale, ROUND_HALF_AWAY, t.flags, t.epoch);
}
cm_time d_CMTimeMultiply(cm_time t, int32_t by) { return scaled(t, by, 1); }
DX_FN(CMTimeMultiply);
static cm_time d_CMTimeMultiplyByRatio(cm_time t, int32_t by, int32_t over) {
    if (!over || !cm_numeric(t)) return scaled(t, by, over);
    /* A finer scale keeps the result exact where there is room for one. */
    int64_t d = over < 0 ? -(int64_t)over : over, scale = common_scale(t.timescale, (int64_t)t.timescale * d);
    if ((__int128)t.value * by % d == 0) scale = t.timescale;
    __int128 n = (__int128)t.value * by * (over < 0 ? -1 : 1);
    return fit(n, (__int128)t.timescale * d, scale, ROUND_HALF_AWAY, t.flags, t.epoch);
}
DX_FN(CMTimeMultiplyByRatio);
static cm_time d_CMTimeMultiplyByFloat64(cm_time t, double by) {
    if (isnan(by) || !(t.flags & TIME_VALID)) return d_kCMTimeInvalid;
    if (!cm_numeric(t)) return scaled(t, by > 0 ? 1 : by < 0 ? -1 : 0, 1);
    int32_t scale = t.timescale < 65536 ? 65536 : t.timescale; /* room for a fraction */
    if (by == rint(by)) scale = t.timescale;
    cm_time r = d_CMTimeMakeWithSeconds((double)t.value / t.timescale * by, scale);
    r.epoch = t.epoch;
    r.flags |= t.flags & TIME_ROUNDED;
    return r;
}
DX_FN(CMTimeMultiplyByFloat64);

/* Negative infinity, numbers, indefinite, positive infinity, invalid. */
static int rank(cm_time t) {
    if (!(t.flags & TIME_VALID)) return 4;
    return t.flags & TIME_POSITIVE_INFINITY ? 3 : t.flags & TIME_INDEFINITE ? 2 : t.flags & TIME_NEGATIVE_INFINITY ? 0 : 1;
}
int32_t d_CMTimeCompare(cm_time a, cm_time b) {
    int x = rank(a), y = rank(b);
    if (x != y || x != 1) return (x > y) - (x < y);
    if (a.epoch != b.epoch) return a.epoch > b.epoch ? 1 : -1;
    __int128 l = (__int128)a.value * b.timescale, r = (__int128)b.value * a.timescale;
    return (l > r) - (l < r);
}
DX_FN(CMTimeCompare);
static cm_time d_CMTimeMinimum(cm_time a, cm_time b) { return d_CMTimeCompare(a, b) <= 0 ? a : b; }
DX_FN(CMTimeMinimum);
static cm_time d_CMTimeMaximum(cm_time a, cm_time b) { return d_CMTimeCompare(a, b) >= 0 ? a : b; }
DX_FN(CMTimeMaximum);
static cm_time d_CMTimeAbsoluteValue(cm_time t) {
    if (t.flags & TIME_NEGATIVE_INFINITY) return d_kCMTimePositiveInfinity;
    if (cm_numeric(t) && t.value < 0) t.value = t.value == INT64_MIN ? INT64_MAX : -t.value;
    return t;
}
DX_FN(CMTimeAbsoluteValue);

static struct cf_dict *d_CMTimeCopyAsDictionary(cm_time t, const void *allocator) {
    if (!(t.flags & TIME_VALID)) return NULL;
    struct cf_dict *dict = cv_mutable_dict();
    int64_t values[] = {t.value, t.timescale, t.epoch, t.flags};
    const void *keys[] = {d_kCMTimeValueKey, d_kCMTimeScaleKey, d_kCMTimeEpochKey, d_kCMTimeFlagsKey};
    for (int i = 0; i < 4; i++) {
        const void *n = d_CFNumberCreate(allocator, 4, &values[i]);
        cv_put(dict, keys[i], n);
        d_CFRelease(n);
    }
    return dict;
}
DX_FN(CMTimeCopyAsDictionary);
static cm_time d_CMTimeMakeFromDictionary(const struct cf_dict *dict) {
    int64_t values[4] = {0};
    const void *keys[] = {d_kCMTimeValueKey, d_kCMTimeScaleKey, d_kCMTimeEpochKey, d_kCMTimeFlagsKey};
    for (int i = 0; dict && i < 4; i++) {
        const void *n = d_CFDictionaryGetValue(dict, keys[i]);
        if (!n || d_CFGetTypeID(n) != CF_NUMBER || !d_CFNumberGetValue(n, 4, &values[i])) dict = NULL;
    }
    return dict ? (cm_time){values[0], (int32_t)values[1], (uint32_t)values[3], values[2]} : d_kCMTimeInvalid;
}
DX_FN(CMTimeMakeFromDictionary);

static void describe(cm_time t, char *out, size_t size) {
    if (!(t.flags & TIME_VALID)) snprintf(out, size, "{INVALID}");
    else if (t.flags & TIME_IMPLIED)
        snprintf(out, size, "{%s}", t.flags & TIME_INDEFINITE ? "INDEFINITE"
                 : t.flags & TIME_POSITIVE_INFINITY ? "+INFINITY" : "-INFINITY");
    else snprintf(out, size, "{%lld/%d = %.3f%s}", (long long)t.value, t.timescale, d_CMTimeGetSeconds(t),
                  t.flags & TIME_ROUNDED ? ", rounded" : "");
}
static struct cf_string *d_CMTimeCopyDescription(const void *allocator, cm_time t) {
    char text[96];
    describe(t, text, sizeof text);
    return d_CFStringCreateWithCString(allocator, text, CF_UTF8);
}
DX_FN(CMTimeCopyDescription);
static void d_CMTimeShow(cm_time t) {
    char text[96];
    describe(t, text, sizeof text);
    fprintf(stderr, "%s\n", text);
}
DX_FN(CMTimeShow);

/* ---- ranges ------------------------------------------------------------------- */

static bool range_valid(cm_time_range r) {
    return (r.start.flags & r.duration.flags & TIME_VALID) && !r.duration.epoch &&
           d_CMTimeCompare(r.duration, d_kCMTimeZero) >= 0;
}
static cm_time_range d_CMTimeRangeMake(cm_time start, cm_time duration) { return (cm_time_range){start, duration}; }
DX_FN(CMTimeRangeMake);
static cm_time d_CMTimeRangeGetEnd(cm_time_range r) {
    return range_valid(r) ? d_CMTimeAdd(r.start, r.duration) : d_kCMTimeInvalid;
}
DX_FN(CMTimeRangeGetEnd);
static cm_time_range d_CMTimeRangeFromTimeToTime(cm_time start, cm_time end) {
    return (cm_time_range){start, d_CMTimeSubtract(end, start)};
}
DX_FN(CMTimeRangeFromTimeToTime);
static cm_time_range d_CMTimeRangeGetIntersection(cm_time_range a, cm_time_range b) {
    if (!range_valid(a) || !range_valid(b)) return d_kCMTimeRangeInvalid;
    cm_time start = d_CMTimeMaximum(a.start, b.start);
    cm_time end = d_CMTimeMinimum(d_CMTimeRangeGetEnd(a), d_CMTimeRangeGetEnd(b));
    return d_CMTimeCompare(end, start) > 0 ? d_CMTimeRangeFromTimeToTime(start, end) : d_kCMTimeRangeZero;
}
DX_FN(CMTimeRangeGetIntersection);
static cm_time_range d_CMTimeRangeGetUnion(cm_time_range a, cm_time_range b) {
    if (!range_valid(a) || !range_valid(b)) return d_kCMTimeRangeInvalid;
    return d_CMTimeRangeFromTimeToTime(d_CMTimeMinimum(a.start, b.start),
                                       d_CMTimeMaximum(d_CMTimeRangeGetEnd(a), d_CMTimeRangeGetEnd(b)));
}
DX_FN(CMTimeRangeGetUnion);
static Boolean d_CMTimeRangeEqual(cm_time_range a, cm_time_range b) {
    return !d_CMTimeCompare(a.start, b.start) && !d_CMTimeCompare(a.duration, b.duration);
}
DX_FN(CMTimeRangeEqual);
static Boolean d_CMTimeRangeContainsTime(cm_time_range r, cm_time t) {
    return range_valid(r) && (t.flags & TIME_VALID) && d_CMTimeCompare(t, r.start) >= 0 &&
           d_CMTimeCompare(t, d_CMTimeRangeGetEnd(r)) < 0;
}
DX_FN(CMTimeRangeContainsTime);
static Boolean d_CMTimeRangeContainsTimeRange(cm_time_range a, cm_time_range b) {
    return range_valid(a) && range_valid(b) && d_CMTimeCompare(b.start, a.start) >= 0 &&
           d_CMTimeCompare(d_CMTimeRangeGetEnd(b), d_CMTimeRangeGetEnd(a)) <= 0;
}
DX_FN(CMTimeRangeContainsTimeRange);
static cm_time d_CMTimeClampToRange(cm_time t, cm_time_range r) {
    if (!range_valid(r) || !(t.flags & TIME_VALID)) return d_kCMTimeInvalid;
    return d_CMTimeMinimum(d_CMTimeMaximum(t, r.start), d_CMTimeRangeGetEnd(r));
}
DX_FN(CMTimeClampToRange);
static cm_time d_CMTimeMapDurationFromRangeToRange(cm_time t, cm_time_range from, cm_time_range to) {
    if (!cm_numeric(t) || !range_valid(from) || !range_valid(to) || !cm_numeric(from.duration) ||
        !cm_numeric(to.duration) || !from.duration.value)
        return d_kCMTimeInvalid;
    if (!d_CMTimeCompare(from.duration, to.duration)) return t;
    double ratio = d_CMTimeGetSeconds(to.duration) / d_CMTimeGetSeconds(from.duration);
    return d_CMTimeMultiplyByFloat64(t, ratio);
}
DX_FN(CMTimeMapDurationFromRangeToRange);
static cm_time d_CMTimeMapTimeFromRangeToRange(cm_time t, cm_time_range from, cm_time_range to) {
    if (!cm_numeric(t)) return t;
    return d_CMTimeAdd(to.start, d_CMTimeMapDurationFromRangeToRange(d_CMTimeSubtract(t, from.start), from, to));
}
DX_FN(CMTimeMapTimeFromRangeToRange);
static struct cf_dict *d_CMTimeRangeCopyAsDictionary(cm_time_range r, const void *allocator) {
    struct cf_dict *start = d_CMTimeCopyAsDictionary(r.start, allocator),
                   *duration = d_CMTimeCopyAsDictionary(r.duration, allocator), *dict = NULL;
    if (start && duration) {
        dict = cv_mutable_dict();
        cv_put(dict, d_kCMTimeRangeStartKey, start);
        cv_put(dict, d_kCMTimeRangeDurationKey, duration);
    }
    if (start) d_CFRelease(start);
    if (duration) d_CFRelease(duration);
    return dict;
}
DX_FN(CMTimeRangeCopyAsDictionary);
static cm_time_range d_CMTimeRangeMakeFromDictionary(const struct cf_dict *dict) {
    if (!dict) return d_kCMTimeRangeInvalid;
    return (cm_time_range){d_CMTimeMakeFromDictionary(d_CFDictionaryGetValue(dict, d_kCMTimeRangeStartKey)),
                           d_CMTimeMakeFromDictionary(d_CFDictionaryGetValue(dict, d_kCMTimeRangeDurationKey))};
}
DX_FN(CMTimeRangeMakeFromDictionary);

/* ---- the host clock ---------------------------------------------------------------- */

static cm_time d_CMClockMakeHostTimeFromSystemUnits(uint64_t t) { return d_CMTimeMake((int64_t)t, 1000000000); }
DX_FN(CMClockMakeHostTimeFromSystemUnits);
static uint64_t d_CMClockConvertHostTimeToSystemUnits(cm_time t) {
    t = d_CMTimeConvertScale(t, 1000000000, ROUND_HALF_AWAY);
    return cm_numeric(t) && t.value > 0 ? (uint64_t)t.value : 0;
}
DX_FN(CMClockConvertHostTimeToSystemUnits);
static struct cf_object *d_CMClockGetHostTimeClock(void) {
    static struct cf_object clock = CF_STATIC(CF_CM_CLOCK, NULL);
    return &clock;
}
DX_FN(CMClockGetHostTimeClock);
CF_TYPE_ID(CMClock, CF_CM_CLOCK);
static cm_time d_CMClockGetTime(const void *clock) {
    uint64_t (*now)(void) = (uint64_t (*)(void))dx_registry_lookup("_mach_absolute_time");
    return clock ? d_CMClockMakeHostTimeFromSystemUnits(now()) : d_kCMTimeInvalid;
}
DX_FN(CMClockGetTime);
