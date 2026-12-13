/* OpenAL / ALC bridge to the host Linux libopenal.so.1 runtime via dlopen.
 *
 * OpenAL 1.1 C types (ALboolean/ALCboolean = char, ALenum/ALint/ALsizei = int,
 * ALuint = unsigned int, ALfloat = float, ALdouble = double, opaque ALCdevice*
 * and ALCcontext*) and enum constants are identical on macOS x86-64 and Linux
 * x86-64. When libopenal.so.1 is not installed on the host, every entry point
 * degrades gracefully without aborting so callers can fall back cleanly. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdatomic.h>
#include <string.h>

#include "dx.h"

struct alc_device;
struct alc_context;

enum {
    AL_INVALID_OPERATION_CODE = 0xA004,
    ALC_INVALID_DEVICE_CODE   = 0xA001,
};

static pthread_once_t openal_once = PTHREAD_ONCE_INIT;
static void *openal_lib;

static void init_openal(void) {
    openal_lib = dlopen("libopenal.so.1", RTLD_LAZY | RTLD_LOCAL);
    if (!openal_lib) openal_lib = dlopen("libopenal.so", RTLD_LAZY | RTLD_LOCAL);
    if (!openal_lib)
        dx_log(1, "OpenAL: host libopenal.so.1 not available; OpenAL calls will report unavailable");
}

static void *lookup_openal(const char *name) {
    pthread_once(&openal_once, init_openal);
    return openal_lib ? dlsym(openal_lib, name) : NULL;
}

#define OPENAL_RET(name, ret, params, args, fallback)                           \
    static ret d_##name params {                                                \
        typedef ret (*proc) params;                                             \
        static _Atomic(proc) cache;                                             \
        proc fn = atomic_load_explicit(&cache, memory_order_acquire);           \
        if (!fn) {                                                              \
            fn = (proc)lookup_openal(#name);                                    \
            if (fn) atomic_store_explicit(&cache, fn, memory_order_release);    \
        }                                                                       \
        return fn ? fn args : (fallback);                                       \
    }                                                                           \
    DX_FN(name)

#define OPENAL_VOID(name, params, args)                                         \
    static void d_##name params {                                               \
        typedef void (*proc) params;                                            \
        static _Atomic(proc) cache;                                             \
        proc fn = atomic_load_explicit(&cache, memory_order_acquire);           \
        if (!fn) {                                                              \
            fn = (proc)lookup_openal(#name);                                    \
            if (fn) atomic_store_explicit(&cache, fn, memory_order_release);    \
        }                                                                       \
        if (fn) fn args;                                                        \
    }                                                                           \
    DX_FN(name)

/* ---- AL state, capabilities, and errors --------------------------------- */

OPENAL_VOID(alEnable, (int capability), (capability));
OPENAL_VOID(alDisable, (int capability), (capability));
OPENAL_RET(alIsEnabled, char, (int capability), (capability), 0);
OPENAL_RET(alGetString, const char *, (int param), (param), NULL);
OPENAL_VOID(alGetBooleanv, (int param, char *values), (param, values));
OPENAL_VOID(alGetIntegerv, (int param, int *values), (param, values));
OPENAL_VOID(alGetFloatv, (int param, float *values), (param, values));
OPENAL_VOID(alGetDoublev, (int param, double *values), (param, values));
OPENAL_RET(alGetBoolean, char, (int param), (param), 0);
OPENAL_RET(alGetInteger, int, (int param), (param), 0);
OPENAL_RET(alGetFloat, float, (int param), (param), 0.0f);
OPENAL_RET(alGetDouble, double, (int param), (param), 0.0);
OPENAL_RET(alGetError, int, (void), (), AL_INVALID_OPERATION_CODE);
OPENAL_RET(alIsExtensionPresent, char, (const char *extname), (extname), 0);
OPENAL_RET(alGetProcAddress, void *, (const char *fname), (fname), NULL);
OPENAL_RET(alGetEnumValue, int, (const char *ename), (ename), 0);

OPENAL_VOID(alDopplerFactor, (float value), (value));
OPENAL_VOID(alDopplerVelocity, (float value), (value));
OPENAL_VOID(alSpeedOfSound, (float value), (value));
OPENAL_VOID(alDistanceModel, (int model), (model));

/* ---- AL listener -------------------------------------------------------- */

OPENAL_VOID(alListenerf, (int param, float value), (param, value));
OPENAL_VOID(alListener3f, (int param, float v1, float v2, float v3), (param, v1, v2, v3));
OPENAL_VOID(alListenerfv, (int param, const float *values), (param, values));
OPENAL_VOID(alListeneri, (int param, int value), (param, value));
OPENAL_VOID(alListener3i, (int param, int v1, int v2, int v3), (param, v1, v2, v3));
OPENAL_VOID(alListeneriv, (int param, const int *values), (param, values));
OPENAL_VOID(alGetListenerf, (int param, float *out), (param, out));
OPENAL_VOID(alGetListener3f, (int param, float *v1, float *v2, float *v3), (param, v1, v2, v3));
OPENAL_VOID(alGetListenerfv, (int param, float *out), (param, out));
OPENAL_VOID(alGetListeneri, (int param, int *out), (param, out));
OPENAL_VOID(alGetListener3i, (int param, int *v1, int *v2, int *v3), (param, v1, v2, v3));
OPENAL_VOID(alGetListeneriv, (int param, int *out), (param, out));

/* ---- AL sources --------------------------------------------------------- */

static void d_alGenSources(int n, unsigned *ids) {
    typedef void (*proc)(int, unsigned *);
    static _Atomic(proc) cache;
    proc fn = atomic_load_explicit(&cache, memory_order_acquire);
    if (!fn) {
        fn = (proc)lookup_openal("alGenSources");
        if (fn) atomic_store_explicit(&cache, fn, memory_order_release);
    }
    if (fn) {
        fn(n, ids);
    } else if (ids && n > 0) {
        memset(ids, 0, (size_t)n * sizeof *ids);
    }
}
DX_FN(alGenSources);

OPENAL_VOID(alDeleteSources, (int n, const unsigned *ids), (n, ids));
OPENAL_RET(alIsSource, char, (unsigned source), (source), 0);
OPENAL_VOID(alSourcef, (unsigned source, int param, float value), (source, param, value));
OPENAL_VOID(alSource3f, (unsigned source, int param, float v1, float v2, float v3), (source, param, v1, v2, v3));
OPENAL_VOID(alSourcefv, (unsigned source, int param, const float *values), (source, param, values));
OPENAL_VOID(alSourcei, (unsigned source, int param, int value), (source, param, value));
OPENAL_VOID(alSource3i, (unsigned source, int param, int v1, int v2, int v3), (source, param, v1, v2, v3));
OPENAL_VOID(alSourceiv, (unsigned source, int param, const int *values), (source, param, values));
OPENAL_VOID(alGetSourcef, (unsigned source, int param, float *out), (source, param, out));
OPENAL_VOID(alGetSource3f, (unsigned source, int param, float *v1, float *v2, float *v3), (source, param, v1, v2, v3));
OPENAL_VOID(alGetSourcefv, (unsigned source, int param, float *out), (source, param, out));
OPENAL_VOID(alGetSourcei, (unsigned source, int param, int *out), (source, param, out));
OPENAL_VOID(alGetSource3i, (unsigned source, int param, int *v1, int *v2, int *v3), (source, param, v1, v2, v3));
OPENAL_VOID(alGetSourceiv, (unsigned source, int param, int *out), (source, param, out));
OPENAL_VOID(alSourcePlayv, (int n, const unsigned *sources), (n, sources));
OPENAL_VOID(alSourceStopv, (int n, const unsigned *sources), (n, sources));
OPENAL_VOID(alSourceRewindv, (int n, const unsigned *sources), (n, sources));
OPENAL_VOID(alSourcePausev, (int n, const unsigned *sources), (n, sources));
OPENAL_VOID(alSourcePlay, (unsigned source), (source));
OPENAL_VOID(alSourceStop, (unsigned source), (source));
OPENAL_VOID(alSourceRewind, (unsigned source), (source));
OPENAL_VOID(alSourcePause, (unsigned source), (source));
OPENAL_VOID(alSourceQueueBuffers, (unsigned source, int n, const unsigned *buffers), (source, n, buffers));
OPENAL_VOID(alSourceUnqueueBuffers, (unsigned source, int n, unsigned *buffers), (source, n, buffers));

/* ---- AL buffers --------------------------------------------------------- */

static void d_alGenBuffers(int n, unsigned *ids) {
    typedef void (*proc)(int, unsigned *);
    static _Atomic(proc) cache;
    proc fn = atomic_load_explicit(&cache, memory_order_acquire);
    if (!fn) {
        fn = (proc)lookup_openal("alGenBuffers");
        if (fn) atomic_store_explicit(&cache, fn, memory_order_release);
    }
    if (fn) {
        fn(n, ids);
    } else if (ids && n > 0) {
        memset(ids, 0, (size_t)n * sizeof *ids);
    }
}
DX_FN(alGenBuffers);

OPENAL_VOID(alDeleteBuffers, (int n, const unsigned *ids), (n, ids));
OPENAL_RET(alIsBuffer, char, (unsigned buffer), (buffer), 0);
OPENAL_VOID(alBufferData, (unsigned buffer, int format, const void *data, int size, int freq),
            (buffer, format, data, size, freq));
OPENAL_VOID(alBufferf, (unsigned buffer, int param, float value), (buffer, param, value));
OPENAL_VOID(alBuffer3f, (unsigned buffer, int param, float v1, float v2, float v3), (buffer, param, v1, v2, v3));
OPENAL_VOID(alBufferfv, (unsigned buffer, int param, const float *values), (buffer, param, values));
OPENAL_VOID(alBufferi, (unsigned buffer, int param, int value), (buffer, param, value));
OPENAL_VOID(alBuffer3i, (unsigned buffer, int param, int v1, int v2, int v3), (buffer, param, v1, v2, v3));
OPENAL_VOID(alBufferiv, (unsigned buffer, int param, const int *values), (buffer, param, values));
OPENAL_VOID(alGetBufferf, (unsigned buffer, int param, float *out), (buffer, param, out));
OPENAL_VOID(alGetBuffer3f, (unsigned buffer, int param, float *v1, float *v2, float *v3), (buffer, param, v1, v2, v3));
OPENAL_VOID(alGetBufferfv, (unsigned buffer, int param, float *out), (buffer, param, out));
OPENAL_VOID(alGetBufferi, (unsigned buffer, int param, int *out), (buffer, param, out));
OPENAL_VOID(alGetBuffer3i, (unsigned buffer, int param, int *v1, int *v2, int *v3), (buffer, param, v1, v2, v3));
OPENAL_VOID(alGetBufferiv, (unsigned buffer, int param, int *out), (buffer, param, out));

/* ---- ALC devices, contexts, and capture --------------------------------- */

OPENAL_RET(alcCreateContext, struct alc_context *, (struct alc_device *device, const int *attrs), (device, attrs), NULL);
OPENAL_RET(alcMakeContextCurrent, char, (struct alc_context *ctx), (ctx), 0);
OPENAL_VOID(alcProcessContext, (struct alc_context *ctx), (ctx));
OPENAL_VOID(alcSuspendContext, (struct alc_context *ctx), (ctx));
OPENAL_VOID(alcDestroyContext, (struct alc_context *ctx), (ctx));
OPENAL_RET(alcGetCurrentContext, struct alc_context *, (void), (), NULL);
OPENAL_RET(alcGetContextsDevice, struct alc_device *, (struct alc_context *ctx), (ctx), NULL);
OPENAL_RET(alcOpenDevice, struct alc_device *, (const char *name), (name), NULL);
OPENAL_RET(alcCloseDevice, char, (struct alc_device *device), (device), 0);
OPENAL_RET(alcGetError, int, (struct alc_device *device), (device), ALC_INVALID_DEVICE_CODE);
OPENAL_RET(alcIsExtensionPresent, char, (struct alc_device *device, const char *name), (device, name), 0);
OPENAL_RET(alcGetProcAddress, void *, (struct alc_device *device, const char *fname), (device, fname), NULL);
OPENAL_RET(alcGetEnumValue, int, (struct alc_device *device, const char *name), (device, name), 0);
OPENAL_RET(alcGetString, const char *, (struct alc_device *device, int param), (device, param), NULL);

static void d_alcGetIntegerv(struct alc_device *device, int param, int n, int *out) {
    typedef void (*proc)(struct alc_device *, int, int, int *);
    static _Atomic(proc) cache;
    proc fn = atomic_load_explicit(&cache, memory_order_acquire);
    if (!fn) {
        fn = (proc)lookup_openal("alcGetIntegerv");
        if (fn) atomic_store_explicit(&cache, fn, memory_order_release);
    }
    if (fn) {
        fn(device, param, n, out);
    } else if (out && n > 0) {
        memset(out, 0, (size_t)n * sizeof *out);
    }
}
DX_FN(alcGetIntegerv);

OPENAL_RET(alcCaptureOpenDevice, struct alc_device *,
           (const char *name, unsigned freq, int format, int buffersize),
           (name, freq, format, buffersize), NULL);
OPENAL_RET(alcCaptureCloseDevice, char, (struct alc_device *device), (device), 0);
OPENAL_VOID(alcCaptureStart, (struct alc_device *device), (device));
OPENAL_VOID(alcCaptureStop, (struct alc_device *device), (device));
OPENAL_VOID(alcCaptureSamples, (struct alc_device *device, void *buffer, int samples), (device, buffer, samples));
