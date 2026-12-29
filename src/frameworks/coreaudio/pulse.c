/* CoreAudio's way to the host: playback and recording through PulseAudio or
 * PipeWire (libpulse-simple, loaded when first needed). */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdbool.h>
#include <string.h>
#include <time.h>

#include "coreaudio.h"

/* ---- PulseAudio simple API (ABI-stable since PulseAudio 0.9) -------------- */

static void *pa_lib;
static pthread_mutex_t pa_lock = PTHREAD_MUTEX_INITIALIZER;
static void *(*p_pa_simple_new)(const char *, const char *, int, const char *, const char *,
                                const pa_sample_spec *, const void *, const void *, int *);
int (*ca_p_pa_simple_write)(void *, const void *, size_t, int *);
int (*ca_p_pa_simple_drain)(void *, int *);
void (*ca_p_pa_simple_free)(void *);
int (*ca_p_pa_simple_read)(void *, void *, size_t, int *);

static bool pa_load(void) {
    pthread_mutex_lock(&pa_lock);
    if (!pa_lib) {
        pa_lib = dlopen("libpulse-simple.so.0", RTLD_LAZY | RTLD_LOCAL);
        if (!pa_lib) pa_lib = dlopen("libpulse-simple.so", RTLD_LAZY | RTLD_LOCAL);
        if (pa_lib) {
            p_pa_simple_new = dlsym(pa_lib, "pa_simple_new");
            ca_p_pa_simple_write = dlsym(pa_lib, "pa_simple_write");
            ca_p_pa_simple_drain = dlsym(pa_lib, "pa_simple_drain");
            ca_p_pa_simple_free = dlsym(pa_lib, "pa_simple_free");
            ca_p_pa_simple_read = dlsym(pa_lib, "pa_simple_read");
        }
    }
    bool ok = p_pa_simple_new && ca_p_pa_simple_write && ca_p_pa_simple_drain && ca_p_pa_simple_free;
    pthread_mutex_unlock(&pa_lock);
    return ok;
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

/* Whether the sound server refused when it was last asked to let us record. */
static _Atomic bool refused;

/* Buffers of about 90 ms: PulseAudio's own default is 2 s. */
typedef struct { uint32_t maxlength, tlength, prebuf, minreq, fragsize; } pa_buffer_attr;
void *ca_pa_open(int direction, const char *stream_name, const pa_sample_spec *ss, uint32_t frames) {
    if (getenv("BITTEN_AUDIO_NULL")) return NULL;
    if (!pa_load()) return NULL;
    const uint32_t frame = ss->channels * (uint32_t)ca_pa_bytes_per_sample(ss->format), any = UINT32_MAX;
    const pa_buffer_attr attr = {any, ss->rate * 9 / 100 * frame, any, any, frames * frame};
    int err = 0;
    void *made = p_pa_simple_new(NULL, "Bitten", direction, NULL, stream_name, ss, NULL, &attr, &err);
    if (direction == PA_STREAM_RECORD) refused = !made && err == 1; /* PA_ERR_ACCESS */
    return made;
}
void *ca_pa_open_playback(const char *stream_name, const pa_sample_spec *ss) {
    return ca_pa_open(PA_STREAM_PLAYBACK, stream_name, ss, 512);
}

/* Whether the sound server has something to record from. It is asked once,
 * without opening a stream. BITTEN_AUDIO_NULL=input gives a silent device. */
struct pa_server_info { const char *user, *host, *version, *name; pa_sample_spec spec; const char *sink, *source; };
static bool input_present;
static void got_server_info(void *context, const struct pa_server_info *info, void *done) {
    (void)context;
    input_present = info && info->source && *info->source;
    *(bool *)done = true;
}
static void find_input(void) {
    const char *null = getenv("BITTEN_AUDIO_NULL");
    if (null) {
        input_present = !strcmp(null, "input");
        return;
    }
    if (!pa_load() || !ca_p_pa_simple_read) return;
    void *lib = dlopen("libpulse.so.0", RTLD_LAZY | RTLD_LOCAL);
    if (!lib) return;
    void *(*loop_new)(void) = dlsym(lib, "pa_mainloop_new"), *(*loop_api)(void *) = dlsym(lib, "pa_mainloop_get_api");
    int (*iterate)(void *, int, int *) = dlsym(lib, "pa_mainloop_iterate");
    void (*loop_free)(void *) = dlsym(lib, "pa_mainloop_free"), (*disconnect)(void *) = dlsym(lib, "pa_context_disconnect");
    void (*unref)(void *) = dlsym(lib, "pa_context_unref"), (*op_unref)(void *) = dlsym(lib, "pa_operation_unref");
    void *(*context_new)(void *, const char *) = dlsym(lib, "pa_context_new");
    int (*connect)(void *, const char *, int, const void *) = dlsym(lib, "pa_context_connect"), (*state)(void *) = dlsym(lib, "pa_context_get_state");
    void *(*server_info)(void *, void *, void *) = dlsym(lib, "pa_context_get_server_info");
    if (!loop_new || !loop_api || !iterate || !loop_free || !disconnect || !unref || !op_unref || !context_new || !connect || !state || !server_info) return;
    void *loop = loop_new(), *context = loop ? context_new(loop_api(loop), "Bitten") : NULL;
    if (context && connect(context, NULL, 1 /* do not start a server */, NULL) >= 0) {
        enum { READY = 4, FAILED = 5 };
        bool done = false;
        int at;
        while ((at = state(context)) < READY && iterate(loop, 1, NULL) >= 0) {}
        void *op = at == READY ? server_info(context, got_server_info, &done) : NULL;
        while (op && !done && state(context) < FAILED && iterate(loop, 1, NULL) >= 0) {}
        if (op) op_unref(op);
        disconnect(context);
    }
    if (context) unref(context);
    if (loop) loop_free(loop);
}
bool ca_have_input(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, find_input);
    return input_present;
}
/* Whether the program may record, as far as is known, or by trying it. */
static bool may_record(bool try) {
    if (try && ca_have_input()) {
        void *stream = ca_pa_open(PA_STREAM_RECORD, "Permission", &(pa_sample_spec){PA_SAMPLE_S16LE, 48000, 1}, 512);
        if (stream) ca_p_pa_simple_free(stream);
    }
    return !refused;
}
DX_EXPORT("_bitten_may_record", may_record);

/* ---- recording ---- */

/* Nothing ends a read while the source gives nothing, as one does that was
 * unplugged. So a thread of its own reads, and whoever stops recording leaves
 * it behind; it ends with the next block. */
enum { BLOCKS = 16 };
struct recorder {
    pthread_mutex_t lock;
    pthread_cond_t cond;
    const char *name;
    pa_sample_spec spec;
    uint32_t frames;
    size_t size;           /* of a block */
    uint32_t read, taken;  /* blocks */
    int users;
    bool ended, failed;    /* by whoever takes them; by the server */
    uint8_t blocks[];
};
/* With the lock, which it gives up. */
static void leave(struct recorder *r) {
    const bool last = !--r->users;
    pthread_mutex_unlock(&r->lock);
    if (!last) return;
    pthread_mutex_destroy(&r->lock);
    pthread_cond_destroy(&r->cond);
    free(r);
}
static void *record(void *arg) {
    struct recorder *r = arg;
    void *stream = ca_pa_open(PA_STREAM_RECORD, r->name, &r->spec, r->frames);
    pthread_mutex_lock(&r->lock);
    while (stream && !r->ended && !r->failed) {
        if (r->read - r->taken == BLOCKS) {
            pthread_cond_wait(&r->cond, &r->lock);
            continue;
        }
        uint8_t *to = r->blocks + r->read % BLOCKS * r->size;
        int error = 0;
        pthread_mutex_unlock(&r->lock);
        const bool good = ca_p_pa_simple_read(stream, to, r->size, &error) >= 0;
        pthread_mutex_lock(&r->lock);
        if (good) r->read++;
        else r->failed = true;
        pthread_cond_broadcast(&r->cond);
    }
    r->failed = true;
    pthread_cond_broadcast(&r->cond);
    pthread_mutex_unlock(&r->lock);
    if (stream) ca_p_pa_simple_free(stream);
    pthread_mutex_lock(&r->lock);
    leave(r);
    return NULL;
}
struct recorder *ca_record(const char *name, const pa_sample_spec *ss, uint32_t frames) {
    const size_t size = (size_t)frames * ss->channels * ca_pa_bytes_per_sample(ss->format);
    struct recorder *r = calloc(1, sizeof *r + BLOCKS * size);
    pthread_t thread;
    if (!r) return NULL;
    pthread_condattr_t clock;
    pthread_condattr_init(&clock);
    pthread_condattr_setclock(&clock, CLOCK_MONOTONIC);
    pthread_cond_init(&r->cond, &clock);
    pthread_condattr_destroy(&clock);
    pthread_mutex_init(&r->lock, NULL);
    r->name = name;
    r->spec = *ss;
    r->frames = frames;
    r->size = size;
    r->users = 2;
    if (pthread_create(&thread, NULL, record, r)) {
        free(r);
        return NULL;
    }
    pthread_detach(thread);
    return r;
}
int ca_record_read(struct recorder *r, void *block, int milliseconds) {
    struct timespec until;
    clock_gettime(CLOCK_MONOTONIC, &until);
    until.tv_nsec += milliseconds * 1000000L;
    until.tv_sec += until.tv_nsec / 1000000000;
    until.tv_nsec %= 1000000000;
    pthread_mutex_lock(&r->lock);
    while (r->read == r->taken && !r->failed && !pthread_cond_timedwait(&r->cond, &r->lock, &until)) {}
    const bool some = r->read != r->taken, failed = r->failed;
    if (some) {
        memcpy(block, r->blocks + r->taken++ % BLOCKS * r->size, r->size);
        pthread_cond_broadcast(&r->cond);
    }
    pthread_mutex_unlock(&r->lock);
    return some ? 1 : failed ? -1 : 0;
}
void ca_record_end(struct recorder *r) {
    pthread_mutex_lock(&r->lock);
    r->ended = true;
    pthread_cond_broadcast(&r->cond);
    leave(r);
}
