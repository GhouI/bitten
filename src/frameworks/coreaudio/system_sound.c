/* AudioServices: system sounds. */
#define _GNU_SOURCE
#include <pthread.h>
#include <stdbool.h>

#include "coreaudio.h"

/* System sounds are silent, so they are over at once: their completion runs
 * on the run loop and in the mode it was added for. */
typedef void (*sound_done)(uint32_t sound, void *context);
struct completion { uint32_t sound; sound_done done; void *context, *loop; const void *mode; };
static struct completion completions[32];
static pthread_mutex_t completions_lock = PTHREAD_MUTEX_INITIALIZER;
static void run_completion(void *arg) {
    struct completion c = *(struct completion *)arg;
    free(arg);
    if (c.loop) d_CFRelease(c.loop);
    if (c.mode) d_CFRelease(c.mode);
    c.done(c.sound, c.context);
}
static void d_AudioServicesPlaySystemSound(uint32_t sid) {
    struct completion *run[sizeof completions / sizeof *completions];
    size_t n = 0;
    pthread_mutex_lock(&completions_lock);
    for (size_t i = 0; i < sizeof completions / sizeof *completions; i++) {
        struct completion *c = completions[i].done && completions[i].sound == sid ? malloc(sizeof *c) : NULL;
        if (!c) continue;
        *c = completions[i];
        if (c->loop) d_CFRetain(c->loop);
        if (c->mode) d_CFRetain(c->mode);
        run[n++] = c;
    }
    pthread_mutex_unlock(&completions_lock);
    void (*on_loop)(void *, const void *, void (*)(void *), void *) = n ? cf_foundation_function("_bitten_call_on_loop") : NULL;
    for (size_t i = 0; i < n; i++) on_loop(run[i]->loop, run[i]->mode, run_completion, run[i]);
}
DX_FN(AudioServicesPlaySystemSound);
DX_EXPORT("_AudioServicesPlayAlertSound", d_AudioServicesPlaySystemSound);
static int32_t d_AudioServicesAddSystemSoundCompletion(uint32_t sid, void *loop, const void *mode, sound_done done, void *context) {
    if (!done) return -50;
    int32_t status = -108;
    pthread_mutex_lock(&completions_lock);
    for (size_t i = 0; status && i < sizeof completions / sizeof *completions; i++)
        if (!completions[i].done) {
            completions[i] = (struct completion){sid, done, context, loop ? (void *)d_CFRetain(loop) : NULL, mode ? d_CFRetain(mode) : NULL};
            status = 0;
        }
    pthread_mutex_unlock(&completions_lock);
    return status;
}
DX_FN(AudioServicesAddSystemSoundCompletion);
static void d_AudioServicesRemoveSystemSoundCompletion(uint32_t sid) {
    pthread_mutex_lock(&completions_lock);
    for (size_t i = 0; i < sizeof completions / sizeof *completions; i++)
        if (completions[i].done && completions[i].sound == sid) {
            if (completions[i].loop) d_CFRelease(completions[i].loop);
            if (completions[i].mode) d_CFRelease(completions[i].mode);
            completions[i] = (struct completion){0};
        }
    pthread_mutex_unlock(&completions_lock);
}
DX_FN(AudioServicesRemoveSystemSoundCompletion);

static int32_t d_AudioServicesCreateSystemSoundID(const void *url, uint32_t *out_sid) {
    (void)url;
    static uint32_t next_sid = 1000;
    if (out_sid) *out_sid = next_sid++;
    return 0;
}
DX_FN(AudioServicesCreateSystemSoundID);
static int32_t d_AudioServicesDisposeSystemSoundID(uint32_t sid) { (void)sid; return 0; }
DX_FN(AudioServicesDisposeSystemSoundID);
