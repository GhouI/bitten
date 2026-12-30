/* CoreAudio's way to the host: playback and recording through PulseAudio or
 * PipeWire (libpulse, loaded when first needed). The thread that has the
 * samples waits for the server; whoever stops it wakes it. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <string.h>
#include <sys/time.h>

#include "coreaudio.h"

typedef struct { uint32_t maxlength, tlength, prebuf, minreq, fragsize; } pa_buffer_attr;
struct pa_server_info { const char *user, *host, *version, *name; pa_sample_spec spec; const char *sink, *source; };
typedef void (*notify_cb)(void *, void *);
typedef void (*request_cb)(void *, size_t, void *);
typedef void (*success_cb)(void *, int, void *);
typedef void (*timer_cb)(void *, void *, const struct timeval *, void *);
typedef void (*info_cb)(void *, const struct pa_server_info *, void *);

#define PULSE(F) \
    F(void *, threaded_mainloop_new, (void)) \
    F(void *, threaded_mainloop_get_api, (void *)) \
    F(int, threaded_mainloop_start, (void *)) \
    F(void, threaded_mainloop_stop, (void *)) \
    F(void, threaded_mainloop_free, (void *)) \
    F(void, threaded_mainloop_lock, (void *)) \
    F(void, threaded_mainloop_unlock, (void *)) \
    F(void, threaded_mainloop_wait, (void *)) \
    F(void, threaded_mainloop_signal, (void *, int)) \
    F(uint64_t, rtclock_now, (void)) \
    F(void *, context_rttime_new, (void *, uint64_t, timer_cb, void *)) \
    F(void, context_rttime_restart, (void *, void *, uint64_t)) \
    F(void *, context_new, (void *, const char *)) \
    F(int, context_connect, (void *, const char *, int, const void *)) \
    F(int, context_get_state, (void *)) \
    F(int, context_errno, (void *)) \
    F(void, context_set_state_callback, (void *, notify_cb, void *)) \
    F(void *, context_get_server_info, (void *, info_cb, void *)) \
    F(void, context_disconnect, (void *)) \
    F(void, context_unref, (void *)) \
    F(void *, stream_new, (void *, const char *, const pa_sample_spec *, const void *)) \
    F(int, stream_connect_playback, (void *, const char *, const pa_buffer_attr *, int, const void *, void *)) \
    F(int, stream_connect_record, (void *, const char *, const pa_buffer_attr *, int)) \
    F(int, stream_get_state, (void *)) \
    F(void, stream_set_state_callback, (void *, notify_cb, void *)) \
    F(void, stream_set_write_callback, (void *, request_cb, void *)) \
    F(void, stream_set_read_callback, (void *, request_cb, void *)) \
    F(size_t, stream_writable_size, (void *)) \
    F(int, stream_write, (void *, const void *, size_t, void (*)(void *), int64_t, int)) \
    F(int, stream_peek, (void *, const void **, size_t *)) \
    F(int, stream_drop, (void *)) \
    F(void *, stream_cork, (void *, int, success_cb, void *)) \
    F(void *, stream_drain, (void *, success_cb, void *)) \
    F(int, stream_disconnect, (void *)) \
    F(void, stream_unref, (void *)) \
    F(void, operation_cancel, (void *)) \
    F(void, operation_unref, (void *))

#define FIELD(result, name, arguments) result (*name) arguments;
static struct { PULSE(FIELD) } pa;
#undef FIELD
static bool loaded;
static void load(void) {
    void *lib = dlopen("libpulse.so.0", RTLD_LAZY | RTLD_LOCAL);
    if (!lib) return;
#define FIND(result, name, arguments) if (!(*(void **)&pa.name = dlsym(lib, "pa_" #name))) return;
    PULSE(FIND)
#undef FIND
    loaded = true;
}

pa_sample_spec ca_asbd_to_pa(const AudioStreamBasicDescription *asbd) {
    pa_sample_spec ss;
    ss.rate = asbd->mSampleRate > 0 ? (uint32_t)asbd->mSampleRate : 48000;
    ss.channels = asbd->mChannelsPerFrame > 0 && asbd->mChannelsPerFrame <= 8
                      ? (uint8_t)asbd->mChannelsPerFrame
                      : 2;
    if (asbd->mFormatFlags & kAudioFormatFlagIsFloat)
        ss.format = PA_SAMPLE_FLOAT32LE;
    else if (asbd->mBitsPerChannel == 32)
        ss.format = PA_SAMPLE_S32LE;
    else
        ss.format = PA_SAMPLE_S16LE;
    return ss;
}

size_t ca_pa_bytes_per_sample(int fmt) {
    return fmt == PA_SAMPLE_S16LE ? 2 : 4;
}

/* AS_SIMPLE: what libpulse-simple asks for, its latency for all of the way and its timing kept up to date. Without the
 * second, a real server was seen to take the first sound sooner, and AVPlayer to jump more often under load. */
enum { CONTEXT_READY = 4, STREAM_READY = 2, NO_AUTOSPAWN = 1, AS_SIMPLE = 0x200a, ACCESS_DENIED = 1, ENDING_US = 500000, ASKING_US = 5000000 };
struct ca_stream {
    void *loop, *context, *stream, *timer;
    bool paused, finishing, cancelled, expired, done;
    const uint8_t *fragment;
    size_t remaining;
};
static _Atomic bool refused;

static void wake(void *object, void *data) {
    struct ca_stream *s = data;
    pa.threaded_mainloop_signal(s->loop, 0);
}
static void requested(void *stream, size_t bytes, void *data) {
    wake(stream, data);
}
static void timeout(void *api, void *timer, const struct timeval *time, void *data) {
    struct ca_stream *s = data;
    s->expired = true;
    wake(timer, s);
}
/* What is to end has half a second from its last progress, but not while it is
 * paused. Else there is no limit: a device may need seconds to wake up, and
 * libpulse itself gives up on a server that does not answer. */
static void deadline(struct ca_stream *s) {
    pa.context_rttime_restart(s->context, s->timer, s->finishing && !s->paused ? pa.rtclock_now() + ENDING_US : UINT64_MAX);
}
static bool connected(struct ca_stream *s) {
    return !s->cancelled && !s->expired && pa.context_get_state(s->context) == CONTEXT_READY;
}
static bool ready(struct ca_stream *s) {
    return connected(s) && s->stream && pa.stream_get_state(s->stream) == STREAM_READY;
}

struct ca_stream *ca_stream_new(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (getenv("BITTEN_AUDIO_NULL")) return NULL;
    pthread_once(&once, load);
    if (!loaded) return NULL;
    struct ca_stream *s = calloc(1, sizeof *s);
    if (!s) return NULL;
    s->loop = pa.threaded_mainloop_new();
    if (s->loop && pa.threaded_mainloop_start(s->loop) >= 0) return s;
    if (s->loop) pa.threaded_mainloop_free(s->loop);
    free(s);
    return NULL;
}
void ca_close(struct ca_stream *s) {
    if (!s) return;
    pa.threaded_mainloop_lock(s->loop);
    if (s->stream) {
        pa.stream_set_state_callback(s->stream, NULL, NULL);
        pa.stream_set_write_callback(s->stream, NULL, NULL);
        pa.stream_set_read_callback(s->stream, NULL, NULL);
        pa.stream_disconnect(s->stream);
        pa.stream_unref(s->stream);
    }
    if (s->context) {
        pa.context_set_state_callback(s->context, NULL, NULL);
        pa.context_disconnect(s->context);
        pa.context_unref(s->context);
    }
    pa.threaded_mainloop_unlock(s->loop);
    pa.threaded_mainloop_stop(s->loop);
    pa.threaded_mainloop_free(s->loop);
    free(s);
}

static bool connect_server(struct ca_stream *s, bool asking) {
    if (s->cancelled) return false;
    s->context = pa.context_new(pa.threaded_mainloop_get_api(s->loop), "Bitten");
    if (!s->context) return false;
    pa.context_set_state_callback(s->context, wake, s);
    s->timer = pa.context_rttime_new(s->context, pa.rtclock_now() + ASKING_US, timeout, s);
    if (!s->timer) return false;
    if (!asking) deadline(s);
    if (pa.context_connect(s->context, NULL, asking ? NO_AUTOSPAWN : 0, NULL) < 0) return false;
    while (!s->cancelled && !s->expired && pa.context_get_state(s->context) < CONTEXT_READY)
        pa.threaded_mainloop_wait(s->loop);
    return connected(s);
}
static void cork(struct ca_stream *s) {
    void *op = pa.stream_cork(s->stream, s->paused, NULL, NULL);
    if (op) pa.operation_unref(op);
}
bool ca_connect(struct ca_stream *s, int direction, const char *name, const pa_sample_spec *ss, uint32_t frames) {
    if (!s) return false;
    const uint32_t frame = ss->channels * (uint32_t)ca_pa_bytes_per_sample(ss->format), any = UINT32_MAX;
    const pa_buffer_attr attr = {any, ss->rate * 9 / 100 * frame, any, any, frames * frame};
    const bool record = direction == PA_STREAM_RECORD;
    pa.threaded_mainloop_lock(s->loop);
    if (connect_server(s, false)) s->stream = pa.stream_new(s->context, name, ss, NULL);
    bool ok = false;
    if (s->stream) {
        pa.stream_set_state_callback(s->stream, wake, s);
        if (record) pa.stream_set_read_callback(s->stream, requested, s);
        else pa.stream_set_write_callback(s->stream, requested, s);
        int status = record ? pa.stream_connect_record(s->stream, NULL, &attr, AS_SIMPLE)
                            : pa.stream_connect_playback(s->stream, NULL, &attr, AS_SIMPLE, NULL, NULL);
        if (status >= 0) {
            while (connected(s) && pa.stream_get_state(s->stream) < STREAM_READY) pa.threaded_mainloop_wait(s->loop);
            ok = ready(s);
            if (ok && s->paused) cork(s);
        }
    }
    if (record && s->context && !s->cancelled) refused = !ok && pa.context_errno(s->context) == ACCESS_DENIED;
    pa.threaded_mainloop_unlock(s->loop);
    return ok;
}

void ca_pause(struct ca_stream *s, bool pause) {
    if (!s) return;
    pa.threaded_mainloop_lock(s->loop);
    s->paused = pause;
    if (s->stream && ready(s)) cork(s);
    if (s->timer) deadline(s);
    wake(NULL, s);
    pa.threaded_mainloop_unlock(s->loop);
}
void ca_finish(struct ca_stream *s, bool discard) {
    if (!s) return;
    pa.threaded_mainloop_lock(s->loop);
    if (discard) s->cancelled = true;
    else if (!s->finishing) {
        s->finishing = true;
        if (s->timer) deadline(s);
    }
    wake(NULL, s);
    pa.threaded_mainloop_unlock(s->loop);
}
bool ca_write(struct ca_stream *s, const void *samples, size_t bytes) {
    pa.threaded_mainloop_lock(s->loop);
    while (bytes && ready(s)) {
        size_t n = s->paused ? 0 : pa.stream_writable_size(s->stream);
        if (n == (size_t)-1) break;
        if (!n) {
            pa.threaded_mainloop_wait(s->loop);
            continue;
        }
        if (n > bytes) n = bytes;
        if (pa.stream_write(s->stream, samples, n, NULL, 0, 0) < 0) break;
        samples = (const uint8_t *)samples + n;
        bytes -= n;
        if (s->finishing) deadline(s);
    }
    pa.threaded_mainloop_unlock(s->loop);
    return !bytes;
}
static void drained(void *stream, int success, void *data) {
    struct ca_stream *s = data;
    s->done = true;
    wake(stream, s);
}
static void wait_for_operation(struct ca_stream *s, void *op) {
    if (!op) return;
    while (!s->done && (s->stream ? ready(s) : connected(s))) pa.threaded_mainloop_wait(s->loop);
    if (!s->done) pa.operation_cancel(op);
    pa.operation_unref(op);
}
void ca_drain(struct ca_stream *s) {
    pa.threaded_mainloop_lock(s->loop);
    if (ready(s)) {
        s->finishing = true;
        deadline(s);
        wait_for_operation(s, pa.stream_drain(s->stream, drained, s));
    }
    pa.threaded_mainloop_unlock(s->loop);
}
bool ca_read(struct ca_stream *s, void *samples, size_t bytes) {
    pa.threaded_mainloop_lock(s->loop);
    while (bytes && ready(s)) {
        if (!s->remaining) {
            const void *data;
            if (pa.stream_peek(s->stream, &data, &s->remaining) < 0) break;
            if (!s->remaining) {
                pa.threaded_mainloop_wait(s->loop);
                continue;
            }
            s->fragment = data;
        }
        size_t n = bytes < s->remaining ? bytes : s->remaining;
        if (s->fragment) {
            memcpy(samples, s->fragment, n);
            s->fragment += n;
        } else memset(samples, 0, n);
        samples = (uint8_t *)samples + n;
        bytes -= n;
        s->remaining -= n;
        if (!s->remaining && pa.stream_drop(s->stream) < 0) break;
    }
    pa.threaded_mainloop_unlock(s->loop);
    return !bytes;
}

static bool input_present;
static void got_server_info(void *context, const struct pa_server_info *info, void *data) {
    input_present = info && info->source && *info->source;
    drained(context, 1, data);
}
static void find_input(void) {
    const char *null = getenv("BITTEN_AUDIO_NULL");
    if (null) {
        input_present = !strcmp(null, "input");
        return;
    }
    struct ca_stream *s = ca_stream_new();
    if (!s) return;
    pa.threaded_mainloop_lock(s->loop);
    if (connect_server(s, true)) wait_for_operation(s, pa.context_get_server_info(s->context, got_server_info, s));
    pa.threaded_mainloop_unlock(s->loop);
    ca_close(s);
}
bool ca_have_input(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, find_input);
    return input_present;
}
static bool may_record(bool try) {
    if (try && ca_have_input()) {
        struct ca_stream *s = ca_stream_new();
        ca_connect(s, PA_STREAM_RECORD, "Permission", &(pa_sample_spec){PA_SAMPLE_S16LE, 48000, 1}, 512);
        ca_close(s);
    }
    return !refused;
}
DX_EXPORT("_bitten_may_record", may_record);
