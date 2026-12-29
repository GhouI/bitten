/* CMTimebase: a time line that a program starts, stops, moves and runs at any
 * rate, over the host's clock or another timebase. */
#include "cm.h"

struct cm_timebase {
    struct cf_object base;
    pthread_mutex_t lock;
    const void *source;
    cm_time anchor, source_anchor; /* times that fall together */
    double rate;
};
static void timebase_destroy(void *object) {
    struct cm_timebase *t = object;
    d_CFRelease(t->source);
    pthread_mutex_destroy(&t->lock);
}
static const struct cf_ops timebase_ops = {.destroy = timebase_destroy};
CF_TYPE_ID(CMTimebase, CF_CM_TIMEBASE);
enum { MissingParameter = -12748, InvalidParameter = -12749, AllocationFailed = -12750 };

static struct cm_timebase *timebase(const void *object) {
    return object && cf_is_cf(object) && d_CFGetTypeID(object) == CF_CM_TIMEBASE ? (void *)object : NULL;
}
static cm_time d_CMSyncGetTime(const void *clock);
static cm_time difference(cm_time a, cm_time b) {
    cm_time (*minus)(cm_time, cm_time) = dx_registry_lookup("_CMTimeSubtract");
    return minus(a, b);
}
/* The time at one of the source's; the lock is held. */
static cm_time time_at(const struct cm_timebase *t, cm_time source) {
    cm_time (*times)(cm_time, double) = dx_registry_lookup("_CMTimeMultiplyByFloat64");
    if (t->rate == 0) return t->anchor;
    cm_time passed = difference(source, t->source_anchor);
    return d_CMTimeAdd(t->anchor, t->rate == 1 ? passed : times(passed, t->rate));
}
static cm_time d_CMTimebaseGetTime(const void *object) {
    struct cm_timebase *t = timebase(object);
    if (!t) return d_kCMTimeInvalid;
    pthread_mutex_lock(&t->lock);
    cm_time now = time_at(t, d_CMSyncGetTime(t->source));
    pthread_mutex_unlock(&t->lock);
    return now;
}
DX_FN(CMTimebaseGetTime);
/* Either a clock or a timebase. */
static cm_time d_CMSyncGetTime(const void *clock) {
    cm_time (*clock_time)(const void *) = dx_registry_lookup("_CMClockGetTime");
    return timebase(clock) ? d_CMTimebaseGetTime(clock) : clock_time(clock);
}
DX_FN(CMSyncGetTime);
static cm_time d_CMTimebaseGetTimeWithTimeScale(const void *object, int32_t scale, uint32_t method) {
    cm_time (*convert)(cm_time, int32_t, uint32_t) = dx_registry_lookup("_CMTimeConvertScale");
    return convert(d_CMTimebaseGetTime(object), scale, method);
}
DX_FN(CMTimebaseGetTimeWithTimeScale);

static int32_t d_CMTimebaseCreateWithSourceClock(const void *allocator, const void *source, struct cm_timebase **out) {
    if (!out) return MissingParameter;
    *out = NULL;
    if (!source) return MissingParameter;
    struct cm_timebase *t = cf_alloc(allocator, sizeof *t, CF_CM_TIMEBASE, &timebase_ops);
    if (!t) return AllocationFailed;
    pthread_mutex_init(&t->lock, NULL);
    t->source = d_CFRetain(source);
    t->anchor = d_kCMTimeZero;
    t->source_anchor = d_CMSyncGetTime(source);
    *out = t;
    return 0;
}
DX_FN(CMTimebaseCreateWithSourceClock);
DX_EXPORT("_CMTimebaseCreateWithMasterClock", d_CMTimebaseCreateWithSourceClock); /* the older names */
DX_EXPORT("_CMTimebaseCreateWithSourceTimebase", d_CMTimebaseCreateWithSourceClock);
DX_EXPORT("_CMTimebaseCreateWithMasterTimebase", d_CMTimebaseCreateWithSourceClock);

static double d_CMTimebaseGetRate(const void *object) {
    struct cm_timebase *t = timebase(object);
    if (!t) return 0;
    pthread_mutex_lock(&t->lock);
    double rate = t->rate;
    pthread_mutex_unlock(&t->lock);
    return rate;
}
DX_FN(CMTimebaseGetRate);
/* The rate against the host's clock, through every timebase between. */
static double d_CMTimebaseGetEffectiveRate(const void *object) {
    double rate = 1;
    for (const struct cm_timebase *t = timebase(object); t; t = timebase(t->source)) rate *= d_CMTimebaseGetRate(t);
    return timebase(object) ? rate : 0;
}
DX_FN(CMTimebaseGetEffectiveRate);
static int32_t d_CMTimebaseSetRateAndAnchorTime(const void *object, double rate, cm_time time, cm_time source) {
    struct cm_timebase *t = timebase(object);
    if (!t) return MissingParameter;
    if (!cm_numeric(time) || !cm_numeric(source) || rate != rate) return InvalidParameter;
    pthread_mutex_lock(&t->lock);
    t->rate = rate;
    t->anchor = time;
    t->source_anchor = source;
    pthread_mutex_unlock(&t->lock);
    return 0;
}
DX_FN(CMTimebaseSetRateAndAnchorTime);
static int32_t d_CMTimebaseSetAnchorTime(const void *object, cm_time time, cm_time source) {
    return d_CMTimebaseSetRateAndAnchorTime(object, d_CMTimebaseGetRate(object), time, source);
}
DX_FN(CMTimebaseSetAnchorTime);
static int32_t d_CMTimebaseSetTime(const void *object, cm_time time) {
    struct cm_timebase *t = timebase(object);
    return t ? d_CMTimebaseSetAnchorTime(t, time, d_CMSyncGetTime(t->source)) : MissingParameter;
}
DX_FN(CMTimebaseSetTime);
static int32_t d_CMTimebaseSetRate(const void *object, double rate) {
    struct cm_timebase *t = timebase(object);
    if (!t) return MissingParameter;
    cm_time source = d_CMSyncGetTime(t->source);
    pthread_mutex_lock(&t->lock);
    cm_time now = time_at(t, source);
    pthread_mutex_unlock(&t->lock);
    return d_CMTimebaseSetRateAndAnchorTime(t, rate, now, source);
}
DX_FN(CMTimebaseSetRate);
static const void *d_CMTimebaseCopySource(const void *object) {
    struct cm_timebase *t = timebase(object);
    return t ? d_CFRetain(t->source) : NULL;
}
DX_FN(CMTimebaseCopySource);
static const void *d_CMTimebaseCopySourceClock(const void *object) {
    struct cm_timebase *t = timebase(object);
    return t && !timebase(t->source) ? d_CFRetain(t->source) : NULL;
}
DX_FN(CMTimebaseCopySourceClock);
