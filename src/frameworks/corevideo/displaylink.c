/* CVDisplayLink: a thread that calls the program once per refresh of the one
 * display, which runs at 60 Hz. */
#include <errno.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "../../include/dx_objc.h"
#include "../corefoundation/cf.h"

enum { SUCCESS = 0, INVALID_ARGUMENT = -6661, ALREADY_RUNNING = -6671, NOT_RUNNING = -6672, CALLBACKS_NOT_SET = -6673 };
enum { SECOND = 1000000000, REFRESH = 60, VIDEO_TIME_SCALE = 600000, VIDEO_PERIOD = VIDEO_TIME_SCALE / REFRESH };
enum { VIDEO_TIME_VALID = 1, HOST_TIME_VALID = 2, REFRESH_PERIOD_VALID = 8, RATE_VALID = 16 };

struct timestamp {
    uint32_t version;
    int32_t scale;
    int64_t video_time;
    uint64_t host_time;
    double rate;
    int64_t period;
    char smpte[24];
    uint64_t flags, reserved;
};
_Static_assert(sizeof(struct timestamp) == 80, "CVTimeStamp");
struct link;
typedef int32_t output(struct link *, const struct timestamp *now, const struct timestamp *shown, uint64_t flags, uint64_t *flags_out, void *);
typedef int32_t handler(struct dx_block *, struct link *, const struct timestamp *now, const struct timestamp *shown, uint64_t flags, uint64_t *flags_out);

struct link {
    struct cf_object base;
    pthread_mutex_t lock;
    pthread_cond_t changed; /* a callback returned or a thread ended */
    output *callback;
    void *context;
    struct dx_block *block; /* called instead of the callback; the later set of the two counts */
    uint32_t display;
    bool running, calling;
    pthread_t thread; /* the one calling back, while calling */
    bool *gone;       /* its flag that the link went meanwhile */
    unsigned run;     /* counts starts, so that an earlier thread knows to end */
    int threads;
};
/* Releasing a running link stops it: programs count on that. */
static void destroy(void *object) {
    struct link *l = object;
    pthread_mutex_lock(&l->lock);
    l->running = false;
    bool within = l->calling && pthread_equal(l->thread, pthread_self());
    if (within) *l->gone = true;
    pthread_cond_broadcast(&l->changed);
    while (l->threads > within) pthread_cond_wait(&l->changed, &l->lock);
    pthread_mutex_unlock(&l->lock);
    if (l->block) dx_block_release(l->block);
    pthread_cond_destroy(&l->changed);
    pthread_mutex_destroy(&l->lock);
}
static const struct cf_ops link_ops = {destroy, NULL, NULL, NULL};

static uint64_t host_now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * SECOND + (uint64_t)ts.tv_nsec;
}
static struct timestamp stamp(uint64_t host_time) {
    return (struct timestamp){.scale = VIDEO_TIME_SCALE, .video_time = (int64_t)((__int128)host_time * VIDEO_TIME_SCALE / SECOND),
                              .host_time = host_time, .rate = 1, .period = VIDEO_PERIOD,
                              .flags = VIDEO_TIME_VALID | HOST_TIME_VALID | REFRESH_PERIOD_VALID | RATE_VALID};
}

/* ---- the host's clock: mach_absolute_time's ---- */
static uint64_t d_CVGetCurrentHostTime(void) { return host_now(); }
DX_FN(CVGetCurrentHostTime);
static double d_CVGetHostClockFrequency(void) { return SECOND; }
DX_FN(CVGetHostClockFrequency);
static uint32_t d_CVGetHostClockMinimumTimeDelta(void) { return 1; }
DX_FN(CVGetHostClockMinimumTimeDelta);

struct start { struct link *link; unsigned run; };
static void *tick(void *argument) {
    struct start s = *(struct start *)argument;
    struct link *l = s.link;
    bool gone = false;
    free(argument);
    pthread_mutex_lock(&l->lock);
    for (uint64_t next = host_now(); l->running && l->run == s.run; ) {
        pthread_mutex_unlock(&l->lock);
        next += SECOND / REFRESH;
        uint64_t now = host_now();
        if (next < now) next = now; /* fell behind: skip what was missed */
        struct timespec until = {(time_t)(next / SECOND), (long)(next % SECOND)};
        while (clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &until, NULL) == EINTR) {}
        pthread_mutex_lock(&l->lock);
        /* an earlier thread's last callback */
        while (l->calling && l->running && l->run == s.run) pthread_cond_wait(&l->changed, &l->lock);
        if (!l->running || l->run != s.run) break;
        struct timestamp current = stamp(host_now()), shown = stamp(next + SECOND / REFRESH);
        output *callback = l->callback;
        void *context = l->context;
        /* kept, as it may set another or release the link */
        struct dx_block *block = l->block ? dx_block_copy(l->block) : NULL;
        uint64_t flags = 0;
        l->calling = true;
        l->thread = pthread_self();
        l->gone = &gone;
        pthread_mutex_unlock(&l->lock);
        if (block) {
            ((handler *)(void *)block->invoke)(block, l, &current, &shown, 0, &flags);
            dx_block_release(block);
        } else callback(l, &current, &shown, 0, &flags, context);
        if (gone) return NULL;
        pthread_mutex_lock(&l->lock);
        l->calling = false;
        pthread_cond_broadcast(&l->changed);
    }
    l->threads--;
    pthread_cond_broadcast(&l->changed);
    pthread_mutex_unlock(&l->lock);
    return NULL;
}

static int32_t d_CVDisplayLinkCreateWithCGDisplay(uint32_t display, struct link **out) {
    if (!out) return INVALID_ARGUMENT;
    struct link *l = cf_alloc(NULL, sizeof *l, CF_CV_DISPLAY_LINK, &link_ops);
    *out = l;
    if (!l) return INVALID_ARGUMENT;
    pthread_mutex_init(&l->lock, NULL);
    pthread_cond_init(&l->changed, NULL);
    l->display = display;
    return SUCCESS;
}
DX_FN(CVDisplayLinkCreateWithCGDisplay);
static int32_t d_CVDisplayLinkCreateWithActiveCGDisplays(struct link **out) { return d_CVDisplayLinkCreateWithCGDisplay(1, out); }
DX_FN(CVDisplayLinkCreateWithActiveCGDisplays);
static int32_t d_CVDisplayLinkCreateWithCGDisplays(const uint32_t *displays, CFIndex n, struct link **out) {
    return n > 0 && displays ? d_CVDisplayLinkCreateWithCGDisplay(*displays, out) : INVALID_ARGUMENT;
}
DX_FN(CVDisplayLinkCreateWithCGDisplays);
static int32_t d_CVDisplayLinkCreateWithOpenGLDisplayMask(uint32_t mask, struct link **out) {
    (void)mask;
    return d_CVDisplayLinkCreateWithCGDisplay(1, out);
}
DX_FN(CVDisplayLinkCreateWithOpenGLDisplayMask);
static void set_output(struct link *l, output *callback, void *context, struct dx_block *block) {
    pthread_mutex_lock(&l->lock);
    struct dx_block *old = l->block;
    l->callback = callback;
    l->context = context;
    l->block = block;
    pthread_mutex_unlock(&l->lock);
    if (old) dx_block_release(old);
}
static int32_t d_CVDisplayLinkSetOutputCallback(struct link *l, output *callback, void *context) {
    if (!l || !callback) return INVALID_ARGUMENT;
    set_output(l, callback, context, NULL);
    return SUCCESS;
}
DX_FN(CVDisplayLinkSetOutputCallback);
static int32_t d_CVDisplayLinkSetOutputHandler(struct link *l, struct dx_block *block) {
    if (!l || !block) return INVALID_ARGUMENT;
    set_output(l, NULL, NULL, dx_block_copy(block));
    return SUCCESS;
}
DX_FN(CVDisplayLinkSetOutputHandler);

static int32_t d_CVDisplayLinkStart(struct link *l) {
    if (!l) return INVALID_ARGUMENT;
    pthread_mutex_lock(&l->lock);
    int32_t result = l->running ? ALREADY_RUNNING : !l->callback && !l->block ? CALLBACKS_NOT_SET : SUCCESS;
    if (!result) {
        struct start *s = malloc(sizeof *s);
        *s = (struct start){l, ++l->run};
        l->running = true;
        l->threads++;
        /* the program's own kind of thread, for its thread-local variables */
        int (*create)(void **, const void *, void *(*)(void *), void *) = dx_registry_lookup("_pthread_create");
        int (*detach)(void *) = dx_registry_lookup("_pthread_detach");
        void *thread;
        if (create(&thread, NULL, tick, s)) {
            free(s);
            l->threads--;
            l->running = false;
            result = INVALID_ARGUMENT;
        } else detach(thread);
    }
    pthread_mutex_unlock(&l->lock);
    return result;
}
DX_FN(CVDisplayLinkStart);
static int32_t d_CVDisplayLinkStop(struct link *l) {
    if (!l) return INVALID_ARGUMENT;
    pthread_mutex_lock(&l->lock);
    int32_t result = l->running ? SUCCESS : NOT_RUNNING;
    l->running = false;
    /* No callback runs once this returns, unless this is called from one. */
    while (l->calling && !pthread_equal(l->thread, pthread_self())) pthread_cond_wait(&l->changed, &l->lock);
    pthread_mutex_unlock(&l->lock);
    return result;
}
DX_FN(CVDisplayLinkStop);
static Boolean d_CVDisplayLinkIsRunning(struct link *l) { return l && l->running; }
DX_FN(CVDisplayLinkIsRunning);
static struct link *d_CVDisplayLinkRetain(struct link *l) { return l ? (struct link *)d_CFRetain(l) : NULL; }
DX_FN(CVDisplayLinkRetain);
static void d_CVDisplayLinkRelease(struct link *l) { if (l) d_CFRelease(l); }
DX_FN(CVDisplayLinkRelease);
CF_TYPE_ID(CVDisplayLink, CF_CV_DISPLAY_LINK);

static int32_t d_CVDisplayLinkSetCurrentCGDisplay(struct link *l, uint32_t display) {
    if (!l) return INVALID_ARGUMENT;
    l->display = display;
    return SUCCESS;
}
DX_FN(CVDisplayLinkSetCurrentCGDisplay);
static int32_t d_CVDisplayLinkSetCurrentCGDisplayFromOpenGLContext(struct link *l, void *context, void *format) {
    (void)context, (void)format;
    return d_CVDisplayLinkSetCurrentCGDisplay(l, 1);
}
DX_FN(CVDisplayLinkSetCurrentCGDisplayFromOpenGLContext);
static uint32_t d_CVDisplayLinkGetCurrentCGDisplay(struct link *l) { return l ? l->display : 0; }
DX_FN(CVDisplayLinkGetCurrentCGDisplay);

struct cv_time { int64_t value; int32_t scale, flags; };
static const struct cv_time zero_time = {0, 0, 0}, indefinite_time = {0, 0, 1};
DX_EXPORT("_kCVZeroTime", &zero_time);
DX_EXPORT("_kCVIndefiniteTime", &indefinite_time);
static struct cv_time d_CVDisplayLinkGetNominalOutputVideoRefreshPeriod(struct link *l) {
    return l ? (struct cv_time){VIDEO_PERIOD, VIDEO_TIME_SCALE, 0} : indefinite_time;
}
DX_FN(CVDisplayLinkGetNominalOutputVideoRefreshPeriod);
static struct cv_time d_CVDisplayLinkGetOutputVideoLatency(struct link *l) {
    return l ? (struct cv_time){0, VIDEO_TIME_SCALE, 0} : indefinite_time;
}
DX_FN(CVDisplayLinkGetOutputVideoLatency);
static double d_CVDisplayLinkGetActualOutputVideoRefreshPeriod(struct link *l) { return l && l->running ? 1.0 / REFRESH : 0; }
DX_FN(CVDisplayLinkGetActualOutputVideoRefreshPeriod);
static int32_t d_CVDisplayLinkGetCurrentTime(struct link *l, struct timestamp *out) {
    if (!l || !out) return INVALID_ARGUMENT;
    if (!l->running) return NOT_RUNNING;
    *out = stamp(host_now());
    return SUCCESS;
}
DX_FN(CVDisplayLinkGetCurrentTime);
static int32_t d_CVDisplayLinkTranslateTime(struct link *l, const struct timestamp *in, struct timestamp *out) {
    if (!l || !in || !out) return INVALID_ARGUMENT;
    if (in->flags & HOST_TIME_VALID) *out = stamp(in->host_time);
    else if (in->flags & VIDEO_TIME_VALID && in->scale > 0) *out = stamp((uint64_t)((__int128)in->video_time * SECOND / in->scale));
    else return INVALID_ARGUMENT;
    return SUCCESS;
}
DX_FN(CVDisplayLinkTranslateTime);
