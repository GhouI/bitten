#include <assert.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

typedef void (*notify)(void *, void *);
typedef void (*request)(void *, size_t, void *);
typedef void (*timer)(void *, void *, const struct timeval *, void *);
struct spec { int format; uint32_t rate; uint8_t channels; };
struct info { const char *user, *host, *version, *name; struct spec spec; const char *sink, *source; };
struct loop {
    pthread_mutex_t lock;
    pthread_cond_t cond;
    uint64_t deadline, began, bytes, rate;
    timer timeout;
    notify state, stream_state;
    request read, write;
    void *data;
    FILE *file;
    int small, error, gone, stopped;
    uint64_t answers;
    float fragment[960];
};
static const char *way(void) { return getenv("MICROPHONE") ? getenv("MICROPHONE") : ""; }
uint64_t pa_rtclock_now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000000ull + t.tv_nsec / 1000;
}
struct loop *pa_threaded_mainloop_new(void) {
    struct loop *l = calloc(1, sizeof *l);
    pthread_mutex_init(&l->lock, NULL);
    pthread_condattr_t attr;
    pthread_condattr_init(&attr);
    pthread_condattr_setclock(&attr, CLOCK_MONOTONIC);
    pthread_cond_init(&l->cond, &attr);
    pthread_condattr_destroy(&attr);
    return l;
}
int pa_threaded_mainloop_start(struct loop *l) { return 0; }
void *pa_threaded_mainloop_get_api(struct loop *l) { return l; }
/* There is no thread behind the loop: what it would have done by now is done when someone looks. */
static int due(struct loop *l) {
    if (!l->deadline || pa_rtclock_now() < l->deadline) return 0;
    l->deadline = UINT64_MAX;
    l->timeout(l, l, NULL, l->data);
    return 1;
}
void pa_threaded_mainloop_lock(struct loop *l) {
    pthread_mutex_lock(&l->lock);
    due(l);
}
void pa_threaded_mainloop_unlock(struct loop *l) { pthread_mutex_unlock(&l->lock); }
void pa_threaded_mainloop_signal(struct loop *l, int accept) { pthread_cond_signal(&l->cond); }
void pa_threaded_mainloop_wait(struct loop *l) {
    uint64_t until = pa_rtclock_now() + 1000;
    if (l->deadline < until) until = l->deadline;
    if (!pthread_cond_timedwait(&l->cond, &l->lock, &(struct timespec){until / 1000000, until % 1000000 * 1000})) return;
    if (due(l)) return;
    if (l->write) l->write(l, 0, l->data);
    else if (l->read) l->read(l, 0, l->data);
}
void pa_threaded_mainloop_stop(struct loop *l) {
    assert(!l->file && !l->state && !l->stream_state && !l->read && !l->write);
    assert(!pthread_mutex_trylock(&l->lock));
    pthread_mutex_unlock(&l->lock);
    l->stopped = 1;
}
void pa_threaded_mainloop_free(struct loop *l) {
    assert(l->stopped);
    pthread_cond_destroy(&l->cond);
    pthread_mutex_destroy(&l->lock);
    free(l);
}
void *pa_context_new(void *api, const char *name) { return api; }
void *pa_context_rttime_new(struct loop *l, uint64_t at, timer timeout, void *data) {
    l->deadline = at;
    l->timeout = timeout;
    l->data = data;
    return l;
}
void pa_context_rttime_restart(struct loop *l, void *event, uint64_t at) { l->deadline = at; }
int pa_context_connect(struct loop *l, const char *server, int flags, const void *spawn) {
    l->answers = getenv("NO_REPLY") ? UINT64_MAX : pa_rtclock_now() + (getenv("SLOW") ? atoi(getenv("SLOW")) * 1000 : 0);
    return 0;
}
int pa_context_get_state(struct loop *l) { return pa_rtclock_now() < l->answers ? 1 : l->gone ? 5 : 4; }
int pa_context_errno(struct loop *l) { return l->error; }
void pa_context_set_state_callback(struct loop *l, notify cb, void *data) { l->state = cb; }
void *pa_context_get_server_info(void *context, void (*got)(void *, const struct info *, void *), void *data) {
    got(context, &(struct info){.sink = "speaker", .source = *way() ? "microphone" : NULL}, data);
    return calloc(1, 1);
}
void pa_operation_cancel(void *operation) {}
void pa_operation_unref(void *operation) { free(operation); }
void pa_context_disconnect(struct loop *l) { assert(!l->state && !l->file); }
void pa_context_unref(void *context) {}
void *pa_stream_new(struct loop *l, const char *name, const struct spec *spec, const void *map) {
    l->small = spec->format == 3;
    l->rate = spec->rate * spec->channels * (l->small ? 2 : 4);
    l->began = pa_rtclock_now();
    return l;
}
int pa_stream_connect_playback(struct loop *l, const char *dev, const void *attr, int flags, void *volume, void *sync) {
    l->file = fopen(getenv("HEARD"), "ab");
    return 0;
}
int pa_stream_connect_record(struct loop *l, const char *dev, const void *attr, int flags) {
    if (strcmp(way(), "refused")) return 0;
    l->error = 1;
    return -1;
}
int pa_stream_get_state(struct loop *l) { return l->gone ? 3 : 2; }
void pa_stream_set_state_callback(struct loop *l, notify cb, void *data) { l->stream_state = cb; }
void pa_stream_set_write_callback(struct loop *l, request cb, void *data) { l->write = cb; }
void pa_stream_set_read_callback(struct loop *l, request cb, void *data) { l->read = cb; }
static int stuck(void) { return getenv("STUCK") && (!getenv("RESUME") || access(getenv("RESUME"), F_OK)); }
size_t pa_stream_writable_size(struct loop *l) {
    uint64_t pieces = stuck() ? 0 : (pa_rtclock_now() - l->began) / 40000;
    uint64_t total = (90 + 40 * pieces) * l->rate / 1000;
    if (getenv("GONE") && l->bytes >= 90 * l->rate / 1000) {
        l->gone = 1;
        l->state(l, l->data);
        return (size_t)-1;
    }
    return total - l->bytes;
}
int pa_stream_write(struct loop *l, const void *data, size_t size, void (*release)(void *), int64_t offset, int seek) {
    assert(size <= pa_stream_writable_size(l));
    l->bytes += size;
    if (stuck()) return 0;
    for (size_t i = 0; l->small && i < size / 2; i++) fwrite(&(float){((const int16_t *)data)[i] / 32768.0f}, 4, 1, l->file);
    if (!l->small) fwrite(data, 1, size, l->file);
    return 0;
}
int pa_stream_peek(struct loop *l, const void **data, size_t *size) {
    *size = 0;
    if (l->bytes >= l->rate && !strcmp(way(), "gone")) return -1;
    if (l->bytes >= l->rate / 5 && !strcmp(way(), "stuck")) return 0;
    if (l->bytes + sizeof l->fragment > (pa_rtclock_now() - l->began) / 10000 * l->rate / 100) return 0;
    for (size_t i = 0; i < 960; i++) l->fragment[i] = (float)((l->bytes / 8 + i / 2 + 1) * (i & 1 ? -1.0 : 1.0) / (1 << 24));
    *data = l->fragment;
    *size = sizeof l->fragment;
    return 0;
}
int pa_stream_drop(struct loop *l) { l->bytes += sizeof l->fragment; return 0; }
void *pa_stream_cork(struct loop *l, int pause, void (*done)(void *, int, void *), void *data) { return calloc(1, 1); }
void *pa_stream_drain(struct loop *l, void (*done)(void *, int, void *), void *data) {
    if (!getenv("NO_DRAIN")) done(l, 1, data);
    return calloc(1, 1);
}
int pa_stream_disconnect(struct loop *l) {
    assert(!l->read && !l->write && !l->stream_state);
    if (l->file) fclose(l->file);
    l->file = NULL;
    return 0;
}
void pa_stream_unref(struct loop *l) {}
