/* AudioServices: system sounds, decoded whole by ExtAudioFile when they are
 * made, and played each through an output unit of its own. */
#define _GNU_SOURCE
#include <math.h>
#include <pthread.h>
#include <semaphore.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "coreaudio.h"
#include "dx_objc.h"

enum {
    ALERT = 0x1000, /* the one the user chose; those that programs make come after it */
    MOST_SECONDS = 30, MOST_PLAYING = 32,
    ParamError = -50, MemFull = -108, Unspecified = -1500, TooLong = -1502,
    UnsupportedProperty = FOURCC('p', 't', 'y', '?'), BadPropertySize = FOURCC('!', 's', 'i', 'z'), BadSpecifierSize = FOURCC('!', 's', 'p', 'c'),
};

/* ---- the alert ------------------------------------------------------------------------- */

/* A sound of our own, as a WAVE file: two notes that die away. */
enum { ALERT_RATE = 48000, ALERT_FRAMES = ALERT_RATE / 4 };
static struct {
    char riff[4]; uint32_t size;
    char wave[8]; uint32_t format_size; uint16_t format, channels; uint32_t rate, bytes_per_second; uint16_t bytes_per_frame, bits;
    char data[4]; uint32_t bytes;
    int16_t samples[ALERT_FRAMES];
} alert = {
    "RIFF", sizeof alert - 8, "WAVEfmt ", 16, 1, 1, ALERT_RATE, ALERT_RATE * 2, 2, 16, "data", sizeof alert.samples, {0},
};
static void make_alert(void) {
    for (int i = 0; i < ALERT_FRAMES; i++) {
        const double t = (double)i / ALERT_RATE, loud = 0.25 * fmin(1, t / 0.004) * exp(-t / 0.05) * (1 - (double)i / ALERT_FRAMES);
        alert.samples[i] = (int16_t)lrint(32767 * loud * (0.7 * sin(2 * M_PI * 620 * t) + 0.3 * sin(2 * M_PI * 930 * t)));
    }
}
static const void *alert_file(uint32_t *size) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, make_alert);
    *size = sizeof alert;
    return &alert;
}
DX_EXPORT("_bitten_alert_sound", alert_file);

/* ---- the sounds there are ---------------------------------------------------------------- */

struct sound {
    struct sound *next;
    uint32_t id, rate, frames;
    float (*samples)[2];
    uint32_t for_interface, outlives; /* its properties, which change nothing */
    uint32_t uses;                    /* the list's, and one for each time it plays */
    bool gone;                        /* disposed of: what still plays stops */
};
static struct sound *sounds;
static uint32_t playing;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static struct sound **find(uint32_t id) {
    struct sound **at = &sounds;
    while (*at && (*at)->id != id) at = &(*at)->next;
    return at;
}
static void add(struct sound *s) {
    s->uses = s->for_interface = 1;
    s->next = sounds;
    sounds = s;
}
static void let_go(struct sound *s) {
    if (--s->uses) return;
    free(s->samples);
    free(s);
}

/* ExtAudioFile's, by the names programs know. */
#define CALL(name, type) ((int32_t (*) type)dx_registry_lookup("_ExtAudioFile" #name))
static int32_t load(void *file, struct sound *s) {
    enum { FileFormat = FOURCC('f', 'f', 'm', 't'), Frames = FOURCC('#', 'f', 'r', 'm'), Layout = FOURCC('f', 'c', 'l', 'o'),
           ClientFormat = FOURCC('c', 'f', 'm', 't'), PIECE = 4096 };
    int32_t (*get)(void *, uint32_t, uint32_t *, void *) = (void *)CALL(GetProperty, (void));
    AudioStreamBasicDescription f;
    int64_t frames;
    uint8_t layout[32];
    uint32_t size = sizeof layout;
    get(file, FileFormat, &(uint32_t){sizeof f}, &f);
    get(file, Frames, &(uint32_t){sizeof frames}, &frames);
    const bool named = !get(file, Layout, &size, layout);
    if ((double)frames > MOST_SECONDS * f.mSampleRate) return TooLong;
    const uint32_t channels = f.mChannelsPerFrame;
    const AudioStreamBasicDescription floats = {f.mSampleRate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, channels * 4, 1, channels * 4, channels, 32, 0};
    int32_t status = CALL(SetProperty, (void *, uint32_t, uint32_t, const void *))(file, ClientFormat, sizeof floats, &floats);
    if (status) return status;
    s->rate = (uint32_t)f.mSampleRate;
    s->samples = calloc((size_t)frames + 1, sizeof *s->samples);
    float (*gains)[2] = calloc(channels, sizeof *gains), *piece = malloc(PIECE * channels * sizeof *piece);
    if (!s->samples || !gains || !piece) status = MemFull;
    else ca_stereo_gains(named ? layout : NULL, size, channels, gains);
    while (!status && s->frames < frames) {
        uint32_t n = PIECE;
        AudioBufferList list = {1, {{channels, PIECE * channels * 4, piece}}};
        status = CALL(Read, (void *, uint32_t *, AudioBufferList *))(file, &n, &list);
        if (n > frames - s->frames) n = (uint32_t)(frames - s->frames);
        if (status || !n) break;
        for (uint32_t i = 0; i < n * channels; i++)
            for (int side = 0; side < 2; side++) s->samples[s->frames + i / channels][side] += piece[i] * gains[i % channels][side];
        s->frames += n;
    }
    free(gains);
    free(piece);
    return s->frames ? 0 : status; /* what comes before damage is good */
}
static int32_t d_AudioServicesCreateSystemSoundID(const void *url, uint32_t *out) {
    static uint32_t last = ALERT;
    void *file = NULL;
    if (!url || !out) return ParamError;
    *out = 0;
    int32_t status = CALL(OpenURL, (const void *, void **))(url, &file);
    if (status) return status;
    struct sound *s = calloc(1, sizeof *s);
    status = s ? load(file, s) : MemFull;
    CALL(Dispose, (void *))(file);
    if (status) {
        if (s) free(s->samples);
        free(s);
        return status;
    }
    pthread_mutex_lock(&lock);
    *out = s->id = ++last;
    add(s);
    pthread_mutex_unlock(&lock);
    return 0;
}
DX_FN(AudioServicesCreateSystemSoundID);

/* The alert is made when it is first asked for. */
static struct sound *known(uint32_t id) {
    struct sound *s = *find(id);
    if (s || id != ALERT) return s;
    uint32_t size;
    alert_file(&size);
    s = calloc(1, sizeof *s);
    if (!s || !(s->samples = malloc(ALERT_FRAMES * sizeof *s->samples))) {
        free(s);
        return NULL;
    }
    s->id = ALERT;
    s->rate = ALERT_RATE;
    s->frames = ALERT_FRAMES;
    for (int i = 0; i < ALERT_FRAMES; i++) s->samples[i][0] = s->samples[i][1] = alert.samples[i] / 32768.0f;
    add(s);
    return s;
}

/* ---- what is called when one is over ------------------------------------------------------- */

typedef void (*sound_done)(uint32_t sound, void *context);
struct completion { uint32_t sound; sound_done done; void *context, *loop; const void *mode; };
static struct completion completions[32];
enum { COMPLETIONS = sizeof completions / sizeof *completions };
/* On the run loop and in the mode it was added for, unless it was removed meanwhile. */
static void run_completion(void *arg) {
    struct completion c = *(struct completion *)arg;
    bool there = false;
    free(arg);
    pthread_mutex_lock(&lock);
    for (size_t i = 0; i < COMPLETIONS; i++) there |= completions[i].sound == c.sound && completions[i].done == c.done && completions[i].context == c.context;
    pthread_mutex_unlock(&lock);
    if (c.loop) d_CFRelease(c.loop);
    if (c.mode) d_CFRelease(c.mode);
    if (there) c.done(c.sound, c.context);
}
static void tell(uint32_t id) {
    struct completion *run[COMPLETIONS];
    size_t n = 0;
    pthread_mutex_lock(&lock);
    for (size_t i = 0; i < COMPLETIONS; i++) {
        struct completion *c = completions[i].done && completions[i].sound == id ? malloc(sizeof *c) : NULL;
        if (!c) continue;
        *c = completions[i];
        if (c->loop) d_CFRetain(c->loop);
        if (c->mode) d_CFRetain(c->mode);
        run[n++] = c;
    }
    pthread_mutex_unlock(&lock);
    void (*on_loop)(void *, const void *, void (*)(void *), void *) = n ? cf_foundation_function("_bitten_call_on_loop") : NULL;
    for (size_t i = 0; i < n; i++) on_loop(run[i]->loop, run[i]->mode, run_completion, run[i]);
}
static void remove_completions(uint32_t id) {
    for (size_t i = 0; i < COMPLETIONS; i++)
        if (completions[i].done && completions[i].sound == id) {
            if (completions[i].loop) d_CFRelease(completions[i].loop);
            if (completions[i].mode) d_CFRelease(completions[i].mode);
            completions[i] = (struct completion){0};
        }
}
static int32_t d_AudioServicesAddSystemSoundCompletion(uint32_t id, void *loop, const void *mode, sound_done done, void *context) {
    if (!done) return ParamError;
    int32_t status = MemFull;
    pthread_mutex_lock(&lock);
    for (size_t i = 0; status && i < COMPLETIONS; i++)
        if (!completions[i].done) {
            completions[i] = (struct completion){id, done, context, loop ? (void *)d_CFRetain(loop) : NULL, mode ? d_CFRetain(mode) : NULL};
            status = 0;
        }
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(AudioServicesAddSystemSoundCompletion);
static void d_AudioServicesRemoveSystemSoundCompletion(uint32_t id) {
    pthread_mutex_lock(&lock);
    remove_completions(id);
    pthread_mutex_unlock(&lock);
}
DX_FN(AudioServicesRemoveSystemSoundCompletion);

/* ---- playing --------------------------------------------------------------------------------- */

struct play { uint32_t id; struct sound *sound; uint32_t at; bool over; sem_t ended; void *block; };
static void *queue; /* where blocks are called, one after the other */
static void make_queue(void) { queue = ((void *(*)(const char *, void *))dx_registry_lookup("_dispatch_queue_create"))("com.apple.audio.system-sounds", NULL); }
static void finish(struct play *p) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    tell(p->id);
    if (p->block) {
        pthread_once(&once, make_queue);
        ((void (*)(void *, void *))dx_registry_lookup("_dispatch_async"))(queue, p->block);
        dx_block_release(p->block);
    }
    free(p);
}
static int32_t render(void *context, uint32_t *flags, const AudioTimeStamp *when, uint32_t bus, uint32_t frames, AudioBufferList *out) {
    (void)flags; (void)when; (void)bus;
    struct play *p = context;
    struct sound *s = p->sound;
    const uint32_t left = p->over || __atomic_load_n(&s->gone, __ATOMIC_ACQUIRE) ? 0 : s->frames - p->at, n = frames < left ? frames : left;
    memcpy(out->mBuffers[0].mData, s->samples + p->at, n * sizeof *s->samples); /* the rest is silent already */
    p->at += n;
    if (n < frames && !p->over) {
        p->over = true;
        sem_post(&p->ended);
    }
    return 0;
}
static void *play_thread(void *arg) {
    struct play *p = arg;
    void *unit = NULL;
    const AudioComponentDescription system = {FOURCC('a', 'u', 'o', 'u'), FOURCC('s', 'y', 's', ' '), FOURCC('a', 'p', 'p', 'l'), 0, 0};
    sem_init(&p->ended, 0, 0);
    if (!d_AudioComponentInstanceNew(d_AudioComponentFindNext(NULL, &system), &unit)) {
        struct bitten_audio_unit *u = unit;
        u->format.mSampleRate = p->sound->rate;
        u->render_cb = (AURenderCallbackStruct){render, p};
        if (!d_AudioOutputUnitStart(u))
            while (sem_wait(&p->ended)) {}
        d_AudioComponentInstanceDispose(u); /* once the device has played it all */
    }
    sem_destroy(&p->ended);
    pthread_mutex_lock(&lock);
    let_go(p->sound);
    playing--;
    pthread_mutex_unlock(&lock);
    finish(p);
    return NULL;
}
/* What cannot be played is over at once. */
static void play(uint32_t id, const void *block) {
    struct play *p = calloc(1, sizeof *p);
    pthread_t thread;
    if (!p) return;
    p->id = id;
    p->block = block ? dx_block_copy(block) : NULL;
    pthread_mutex_lock(&lock);
    struct sound *s = known(id);
    /* an alert that is still heard says it already */
    if (s && playing < MOST_PLAYING && !(id == ALERT && s->uses > 1)) {
        p->sound = s;
        s->uses++;
        playing++;
        if (pthread_create(&thread, NULL, play_thread, p)) {
            s->uses--;
            playing--;
            p->sound = NULL;
        } else pthread_detach(thread);
    }
    const bool over = !p->sound;
    pthread_mutex_unlock(&lock);
    if (over) finish(p);
}
static void d_AudioServicesPlaySystemSound(uint32_t id) { play(id, NULL); }
DX_FN(AudioServicesPlaySystemSound);
DX_EXPORT("_AudioServicesPlayAlertSound", d_AudioServicesPlaySystemSound);
DX_EXPORT("_AudioServicesPlaySystemSoundWithCompletion", play);
DX_EXPORT("_AudioServicesPlayAlertSoundWithCompletion", play);

/* It stops, and the functions that were to be told are not: what they are
 * called with may be gone with the sound. */
static int32_t d_AudioServicesDisposeSystemSoundID(uint32_t id) {
    pthread_mutex_lock(&lock);
    struct sound **at = find(id), *s = id == ALERT ? NULL : *at;
    if (s) {
        *at = s->next;
        __atomic_store_n(&s->gone, true, __ATOMIC_RELEASE);
        let_go(s);
        remove_completions(id);
    }
    pthread_mutex_unlock(&lock);
    return s ? 0 : Unspecified;
}
DX_FN(AudioServicesDisposeSystemSoundID);

/* ---- properties --------------------------------------------------------------------------------- */

/* With the lock held; 0 when *at is the property's value. */
static int32_t property(uint32_t id, uint32_t specifier_size, const uint32_t *specifier, uint32_t **at) {
    const bool interface = id == FOURCC('i', 's', 'u', 'i');
    if (!interface && id != FOURCC('i', 'f', 'd', 'i')) return UnsupportedProperty;
    if (specifier_size != sizeof *specifier || !specifier) return BadSpecifierSize;
    struct sound *s = known(*specifier);
    if (!s) return Unspecified;
    *at = interface ? &s->for_interface : &s->outlives;
    return 0;
}
static int32_t d_AudioServicesGetPropertyInfo(uint32_t id, uint32_t specifier_size, const void *specifier, uint32_t *size, Boolean *writable) {
    uint32_t *at;
    pthread_mutex_lock(&lock);
    const int32_t status = property(id, specifier_size, specifier, &at);
    pthread_mutex_unlock(&lock);
    if (!status && size) *size = sizeof *at;
    if (!status && writable) *writable = 1;
    return status;
}
DX_FN(AudioServicesGetPropertyInfo);
static int32_t d_AudioServicesGetProperty(uint32_t id, uint32_t specifier_size, const void *specifier, uint32_t *size, void *out) {
    uint32_t *at;
    if (!size || !out) return ParamError;
    pthread_mutex_lock(&lock);
    int32_t status = property(id, specifier_size, specifier, &at);
    if (!status && *size < sizeof *at) status = BadPropertySize;
    if (!status) memcpy(out, at, *size = sizeof *at);
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(AudioServicesGetProperty);
static int32_t d_AudioServicesSetProperty(uint32_t id, uint32_t specifier_size, const void *specifier, uint32_t size, const void *value) {
    uint32_t *at;
    if (!value) return ParamError;
    pthread_mutex_lock(&lock);
    int32_t status = property(id, specifier_size, specifier, &at);
    if (!status && size != sizeof *at) status = BadPropertySize;
    if (!status) memcpy(at, value, sizeof *at);
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(AudioServicesSetProperty);
