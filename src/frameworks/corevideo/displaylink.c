/* CVDisplayLink: a thread that calls back at the display's rate, 60 times a
 * second. */
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "cv.h"

enum { RATE = 60, SUCCESS = 0, INVALID_ARGUMENT = -6661, ALREADY_RUNNING = -6671, NOT_RUNNING = -6672,
       NO_CALLBACK = -6673 };

struct smpte { int16_t subframes, divisor; uint32_t counter, type, flags; int16_t hours, minutes, seconds, frames; };
struct time_stamp {
    uint32_t version;
    int32_t videoTimeScale;
    int64_t videoTime;
    uint64_t hostTime;
    double rateScalar;
    int64_t videoRefreshPeriod;
    struct smpte smpte;
    uint64_t flags, reserved;
};
_Static_assert(sizeof(struct time_stamp) == 80, "CVTimeStamp");
struct cv_time { int64_t value; int32_t scale, flags; };

struct display_link;
typedef int (*output)(struct display_link *, const struct time_stamp *now, const struct time_stamp *out,
                      uint64_t flags_in, uint64_t *flags_out, void *context);
struct display_link {
    struct cf_object base;
    pthread_mutex_t lock;
    pthread_cond_t wake;
    pthread_t thread;
    bool running, started;
    uint32_t display;
    output callback;
    void *context;
    struct time_stamp last;
};

static uint64_t host_now(void) { /* mach_absolute_time counts nanoseconds here */
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000 + (uint64_t)ts.tv_nsec;
}
static struct time_stamp stamp(uint64_t host) {
    struct time_stamp t = {.videoTimeScale = RATE * 1000, .rateScalar = 1, .videoRefreshPeriod = 1000, .hostTime = host,
                           .flags = 1 | 2 | 8 | 16}; /* video and host time, refresh period, rate scalar */
    t.videoTime = (int64_t)((__int128)host * (RATE * 1000) / 1000000000);
    return t;
}

static void *run(void *argument) {
    struct display_link *l = argument;
    uint64_t period = 1000000000 / RATE;
    pthread_mutex_lock(&l->lock);
    while (l->running) {
        uint64_t now = host_now(), next = (now / period + 1) * period;
        struct timespec until = {(time_t)(next / 1000000000), (long)(next % 1000000000)};
        if (pthread_cond_clockwait(&l->wake, &l->lock, CLOCK_MONOTONIC, &until) == 0) continue;
        struct time_stamp at = stamp(next), out = stamp(next + period);
        l->last = at;
        output callback = l->callback;
        void *context = l->context;
        pthread_mutex_unlock(&l->lock);
        uint64_t flags = 0;
        if (callback) callback(l, &at, &out, 0, &flags, context);
        pthread_mutex_lock(&l->lock);
    }
    pthread_mutex_unlock(&l->lock);
    return NULL;
}

static int d_CVDisplayLinkStop(struct display_link *l) {
    if (!l) return INVALID_ARGUMENT;
    pthread_mutex_lock(&l->lock);
    bool was = l->running, join = l->started && !pthread_equal(l->thread, pthread_self());
    pthread_t thread = l->thread;
    l->running = false;
    if (was) {
        pthread_cond_broadcast(&l->wake);
        l->started = false;
    }
    pthread_mutex_unlock(&l->lock);
    if (!was) return NOT_RUNNING;
    /* No callback runs once this returns, except to the callback itself. */
    if (join) pthread_join(thread, NULL);
    else pthread_detach(thread);
    return SUCCESS;
}
DX_FN(CVDisplayLinkStop);
static void destroy(void *object) {
    struct display_link *l = object;
    d_CVDisplayLinkStop(l);
    pthread_cond_destroy(&l->wake);
    pthread_mutex_destroy(&l->lock);
}
static const struct cf_ops ops = {.destroy = destroy};
CF_TYPE_ID(CVDisplayLink, CF_CV_DISPLAY_LINK);

static int d_CVDisplayLinkCreateWithCGDisplay(uint32_t display, struct display_link **out) {
    if (!out) return INVALID_ARGUMENT;
    struct display_link *l = cf_alloc(NULL, sizeof *l, CF_CV_DISPLAY_LINK, &ops);
    *out = l;
    if (!l) return INVALID_ARGUMENT;
    l->display = display;
    pthread_mutex_init(&l->lock, NULL);
    pthread_cond_init(&l->wake, NULL);
    return SUCCESS;
}
DX_FN(CVDisplayLinkCreateWithCGDisplay);
static int d_CVDisplayLinkCreateWithActiveCGDisplays(struct display_link **out) {
    return d_CVDisplayLinkCreateWithCGDisplay(1, out);
}
DX_FN(CVDisplayLinkCreateWithActiveCGDisplays);
static int d_CVDisplayLinkCreateWithCGDisplays(const uint32_t *displays, CFIndex count, struct display_link **out) {
    return displays && count > 0 ? d_CVDisplayLinkCreateWithCGDisplay(displays[0], out) : INVALID_ARGUMENT;
}
DX_FN(CVDisplayLinkCreateWithCGDisplays);
static int d_CVDisplayLinkStart(struct display_link *l) {
    if (!l) return INVALID_ARGUMENT;
    int result = SUCCESS;
    pthread_mutex_lock(&l->lock);
    if (l->running) result = ALREADY_RUNNING;
    else if (!l->callback) result = NO_CALLBACK;
    else {
        l->running = l->started = true;
        if (pthread_create(&l->thread, NULL, run, l)) {
            l->running = l->started = false;
            result = INVALID_ARGUMENT;
        }
    }
    pthread_mutex_unlock(&l->lock);
    return result;
}
DX_FN(CVDisplayLinkStart);
static Boolean d_CVDisplayLinkIsRunning(struct display_link *l) { return l && l->running; }
DX_FN(CVDisplayLinkIsRunning);
static int d_CVDisplayLinkSetOutputCallback(struct display_link *l, output callback, void *context) {
    if (!l) return INVALID_ARGUMENT;
    pthread_mutex_lock(&l->lock);
    l->callback = callback;
    l->context = context;
    pthread_mutex_unlock(&l->lock);
    return SUCCESS;
}
DX_FN(CVDisplayLinkSetOutputCallback);
static int d_CVDisplayLinkSetCurrentCGDisplay(struct display_link *l, uint32_t display) {
    if (!l) return INVALID_ARGUMENT;
    l->display = display;
    return SUCCESS;
}
DX_FN(CVDisplayLinkSetCurrentCGDisplay);
static uint32_t d_CVDisplayLinkGetCurrentCGDisplay(struct display_link *l) { return l ? l->display : 0; }
DX_FN(CVDisplayLinkGetCurrentCGDisplay);
static int d_CVDisplayLinkGetCurrentTime(struct display_link *l, struct time_stamp *out) {
    if (!l || !out) return INVALID_ARGUMENT;
    if (!l->running) return NOT_RUNNING;
    pthread_mutex_lock(&l->lock);
    *out = l->last.flags ? l->last : stamp(host_now());
    pthread_mutex_unlock(&l->lock);
    return SUCCESS;
}
DX_FN(CVDisplayLinkGetCurrentTime);
static struct cv_time d_CVDisplayLinkGetNominalOutputVideoRefreshPeriod(struct display_link *l) {
    return (struct cv_time){1000, RATE * 1000, 0};
}
DX_FN(CVDisplayLinkGetNominalOutputVideoRefreshPeriod);
static double d_CVDisplayLinkGetActualOutputVideoRefreshPeriod(struct display_link *l) {
    return l && l->running ? 1.0 / RATE : 0;
}
DX_FN(CVDisplayLinkGetActualOutputVideoRefreshPeriod);
static struct display_link *d_CVDisplayLinkRetain(struct display_link *l) { return l ? (void *)d_CFRetain(l) : NULL; }
DX_FN(CVDisplayLinkRetain);
static void d_CVDisplayLinkRelease(struct display_link *l) { if (l) d_CFRelease(l); }
DX_FN(CVDisplayLinkRelease);
