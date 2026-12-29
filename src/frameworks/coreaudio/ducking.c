/* AudioDeviceDuck fades what this process plays on a device to a level, and
 * back to 1; voice programs lower their other sounds with it. Taps on what
 * processes play would need a device that carries them, which is not here:
 * making one fails as an operation the hardware layer does not support. */
#include <math.h>
#include <pthread.h>
#include <stdbool.h>
#include <time.h>

#include "coreaudio.h"

enum { BadObject = FOURCC('!', 'o', 'b', 'j'), Unsupported = FOURCC('u', 'n', 'o', 'p'), HOST_TIME_VALID = 2 };
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static struct { double from, to, start, lasts; } fade = {1, 1, 0, 0}; /* in seconds of the host's clock */

static double level_at(double now) {
    double part = fade.lasts > 0 ? (now - fade.start) / fade.lasts : now >= fade.start;
    return fade.from + (fade.to - fade.from) * fmin(fmax(part, 0), 1);
}
static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
}
float ca_duck_level(void) {
    pthread_mutex_lock(&lock);
    double level = level_at(now());
    pthread_mutex_unlock(&lock);
    return (float)level;
}
static int32_t d_AudioDeviceDuck(uint32_t device, float level, const AudioTimeStamp *start, float lasts) {
    if (device != kBittenOutputDeviceID) return BadObject;
    if (!(level >= 0 && level <= 1) || !(lasts >= 0)) return -50;
    pthread_mutex_lock(&lock);
    double from = now();
    fade.from = level_at(from);
    fade.to = level;
    fade.start = start && start->mFlags & HOST_TIME_VALID ? (double)start->mHostTime / 1e9 : from;
    fade.lasts = lasts;
    pthread_mutex_unlock(&lock);
    return 0;
}
DX_FN(AudioDeviceDuck);

static int32_t d_AudioHardwareCreateProcessTap(const void *description, uint32_t *out) {
    if (out) *out = 0;
    return description && out ? Unsupported : -50;
}
DX_FN(AudioHardwareCreateProcessTap);
static int32_t d_AudioHardwareDestroyProcessTap(uint32_t tap) { return BadObject; }
DX_FN(AudioHardwareDestroyProcessTap);
