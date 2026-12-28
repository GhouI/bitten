/* AudioToolbox: CAClock, a clock that runs with the host's, and AUGraph,
 * which has no units to connect here. */
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "dx.h"

#define CODE(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))
enum {
    HOST = CODE('h', 'o', 's', 't'), SAMPLES = CODE('s', 'a', 'm', 'p'), BEATS = CODE('b', 'e', 'a', 't'),
    SECONDS = CODE('s', 'e', 'c', 's'), BAD_FORMAT = -66811, BAD_PROPERTY = -66816, BAD_CLOCK = -50,
};
struct clock_time {
    uint32_t format, reserved;
    union { uint64_t host; double number; char smpte[24]; } time;
};
struct clock {
    bool running;
    double at, rate;  /* seconds on the clock when it last started, stopped or was set */
    uint64_t since;
    double start;     /* the same two when it last started */
    uint64_t start_host;
};
static uint64_t host_now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000 + (uint64_t)ts.tv_nsec;
}
static double seconds_of(const struct clock *c, uint64_t now) {
    return c->running ? c->at + (double)(now - c->since) / 1e9 * c->rate : c->at;
}
enum { SAMPLE_RATE = 44100, BEATS_PER_SECOND = 2 };
static int32_t express(double seconds, uint32_t format, struct clock_time *out) {
    memset(out, 0, sizeof *out);
    out->format = format;
    switch (format) {
    case SECONDS: out->time.number = seconds; return 0;
    case SAMPLES: out->time.number = seconds * SAMPLE_RATE; return 0;
    case BEATS: out->time.number = seconds * BEATS_PER_SECOND; return 0;
    }
    return BAD_FORMAT;
}
static int32_t d_CAClockNew(uint32_t flags, struct clock **out) {
    (void)flags;
    if (!out || !(*out = calloc(1, sizeof **out))) return BAD_CLOCK;
    (*out)->rate = 1;
    (*out)->since = host_now();
    return 0;
}
DX_FN(CAClockNew);
static int32_t d_CAClockDispose(struct clock *c) {
    free(c);
    return 0;
}
DX_FN(CAClockDispose);
static int32_t d_CAClockStart(struct clock *c) {
    if (!c) return BAD_CLOCK;
    if (c->running) return 0;
    c->since = c->start_host = host_now();
    c->start = c->at;
    c->running = true;
    return 0;
}
DX_FN(CAClockStart);
static int32_t d_CAClockStop(struct clock *c) {
    if (!c) return BAD_CLOCK;
    uint64_t now = host_now();
    c->at = seconds_of(c, now);
    c->since = now;
    c->running = false;
    return 0;
}
DX_FN(CAClockStop);
static int32_t d_CAClockGetCurrentTime(struct clock *c, uint32_t format, struct clock_time *out) {
    if (!c || !out) return BAD_CLOCK;
    uint64_t now = host_now();
    if (format == HOST) {
        *out = (struct clock_time){.format = HOST, .time.host = now};
        return 0;
    }
    return express(seconds_of(c, now), format, out);
}
DX_FN(CAClockGetCurrentTime);
static int32_t d_CAClockGetCurrentTempo(struct clock *c, double *tempo, struct clock_time *when) {
    if (!c || !tempo) return BAD_CLOCK;
    *tempo = BEATS_PER_SECOND * 60;
    return when ? d_CAClockGetCurrentTime(c, SECONDS, when) : 0;
}
DX_FN(CAClockGetCurrentTempo);
static int32_t d_CAClockGetStartTime(struct clock *c, uint32_t format, struct clock_time *out) {
    if (!c || !out) return BAD_CLOCK;
    if (format != HOST) return express(c->start, format, out);
    *out = (struct clock_time){.format = HOST, .time.host = c->start_host};
    return 0;
}
DX_FN(CAClockGetStartTime);
static int32_t d_CAClockSetCurrentTime(struct clock *c, const struct clock_time *t) {
    if (!c || !t) return BAD_CLOCK;
    double seconds;
    switch (t->format) {
    case SECONDS: seconds = t->time.number; break;
    case SAMPLES: seconds = t->time.number / SAMPLE_RATE; break;
    case BEATS: seconds = t->time.number / BEATS_PER_SECOND; break;
    default: return BAD_FORMAT;
    }
    c->at = seconds;
    c->since = host_now();
    return 0;
}
DX_FN(CAClockSetCurrentTime);
static int32_t d_CAClockSetPlayRate(struct clock *c, double rate) {
    if (!c || rate <= 0) return BAD_CLOCK;
    uint64_t now = host_now();
    c->at = seconds_of(c, now);
    c->since = now;
    c->rate = rate;
    return 0;
}
DX_FN(CAClockSetPlayRate);
static int32_t d_CAClockGetPlayRate(struct clock *c, double *rate) {
    if (!c || !rate) return BAD_CLOCK;
    *rate = c->rate;
    return 0;
}
DX_FN(CAClockGetPlayRate);
/* The timebase is always the host's; what else a program sets is kept by
 * nobody. */
static int32_t succeed(void) { return 0; }
DX_EXPORT("_CAClockSetProperty", succeed);
DX_EXPORT("_CAClockAddListener", succeed);
DX_EXPORT("_CAClockRemoveListener", succeed);
DX_EXPORT("_CAClockArm", succeed);
DX_EXPORT("_CAClockDisarm", succeed);
static int32_t bad_property(void) { return BAD_PROPERTY; }
DX_EXPORT("_CAClockGetProperty", bad_property);
DX_EXPORT("_CAClockGetPropertyInfo", bad_property);

/* ---- AUGraph ----
 * Programs build one to play notes through macOS's software synthesiser,
 * which bitten does not have; they then choose another way to make music. */
static int32_t no_graph(void) { return -10875; /* kAudioUnitErr_FailedInitialization */ }
#define NO_GRAPH(name) DX_EXPORT("_" #name, no_graph)
NO_GRAPH(NewAUGraph);
NO_GRAPH(DisposeAUGraph);
NO_GRAPH(AUGraphAddNode);
NO_GRAPH(AUGraphRemoveNode);
NO_GRAPH(AUGraphConnectNodeInput);
NO_GRAPH(AUGraphNodeInfo);
NO_GRAPH(AUGraphOpen);
NO_GRAPH(AUGraphClose);
NO_GRAPH(AUGraphInitialize);
NO_GRAPH(AUGraphUninitialize);
NO_GRAPH(AUGraphStart);
NO_GRAPH(AUGraphStop);
NO_GRAPH(AUGraphUpdate);
NO_GRAPH(AUGraphIsRunning);
NO_GRAPH(AUGraphSetNodeInputCallback);
NO_GRAPH(MusicDeviceMIDIEvent);
NO_GRAPH(MusicDeviceSysEx);
