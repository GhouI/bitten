/* OpenAL and ALC have the same C ABI on these targets. Keep opaque device
 * and context handles in the host library, including real error states. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdatomic.h>

#include "dx.h"

struct alc_device;
struct alc_context;

static pthread_once_t openal_once = PTHREAD_ONCE_INIT;
static void *openal_lib;

static void init_openal(void) {
    openal_lib = dlopen("libopenal.so.1", RTLD_LAZY | RTLD_LOCAL);
    if (!openal_lib) dx_fatal("OpenAL: install the host libopenal.so.1 runtime");
}

static void *lookup_openal(const char *name) {
    pthread_once(&openal_once, init_openal);
    void *symbol = dlsym(openal_lib, name);
    if (!symbol) dx_fatal("OpenAL: missing host function %s", name);
    return symbol;
}

#define OPENAL(name, ret, params, args)                                         \
    static ret d_##name params {                                               \
        typedef ret (*proc) params;                                            \
        static _Atomic(proc) cache;                                            \
        proc fn = atomic_load_explicit(&cache, memory_order_acquire);            \
        if (!fn) {                                                             \
            fn = (proc)lookup_openal(#name);                                    \
            atomic_store_explicit(&cache, fn, memory_order_release);            \
        }                                                                       \
        return fn args;                                                        \
    }                                                                           \
    DX_FN(name)

OPENAL(alBufferData, void, (unsigned buffer, int format, const void *data, int size, int freq), (buffer, format, data, size, freq));
OPENAL(alDeleteBuffers, void, (int n, const unsigned *ids), (n, ids));
OPENAL(alDeleteSources, void, (int n, const unsigned *ids), (n, ids));
OPENAL(alDistanceModel, void, (int model), (model));
OPENAL(alDopplerFactor, void, (float factor), (factor));
OPENAL(alGenBuffers, void, (int n, unsigned *ids), (n, ids));
OPENAL(alGenSources, void, (int n, unsigned *ids), (n, ids));
OPENAL(alGetEnumValue, int, (const char *name), (name));
OPENAL(alGetError, int, (void), ());
OPENAL(alGetFloat, float, (int param), (param));
OPENAL(alGetInteger, int, (int param), (param));
OPENAL(alGetListenerf, void, (int param, float *out), (param, out));
OPENAL(alGetListenerfv, void, (int param, float *out), (param, out));
OPENAL(alGetSourcef, void, (unsigned source, int param, float *out), (source, param, out));
OPENAL(alGetSourcefv, void, (unsigned source, int param, float *out), (source, param, out));
OPENAL(alGetSourcei, void, (unsigned source, int param, int *out), (source, param, out));
OPENAL(alIsExtensionPresent, char, (const char *name), (name));
OPENAL(alListenerf, void, (int param, float value), (param, value));
OPENAL(alListenerfv, void, (int param, const float *values), (param, values));
OPENAL(alSourcePause, void, (unsigned source), (source));
OPENAL(alSourcePlay, void, (unsigned source), (source));
OPENAL(alSourceQueueBuffers, void, (unsigned source, int n, const unsigned *buffers), (source, n, buffers));
OPENAL(alSourceRewind, void, (unsigned source), (source));
OPENAL(alSourceStop, void, (unsigned source), (source));
OPENAL(alSourceUnqueueBuffers, void, (unsigned source, int n, unsigned *buffers), (source, n, buffers));
OPENAL(alSourcef, void, (unsigned source, int param, float value), (source, param, value));
OPENAL(alSourcefv, void, (unsigned source, int param, const float *values), (source, param, values));
OPENAL(alSourcei, void, (unsigned source, int param, int value), (source, param, value));
OPENAL(alSpeedOfSound, void, (float speed), (speed));

OPENAL(alcCloseDevice, char, (struct alc_device *device), (device));
OPENAL(alcCreateContext, struct alc_context *, (struct alc_device *device, const int *attrs), (device, attrs));
OPENAL(alcDestroyContext, void, (struct alc_context *ctx), (ctx));
OPENAL(alcGetEnumValue, int, (struct alc_device *device, const char *name), (device, name));
OPENAL(alcGetError, int, (struct alc_device *device), (device));
OPENAL(alcGetIntegerv, void, (struct alc_device *device, int param, int n, int *out), (device, param, n, out));
OPENAL(alcGetString, const char *, (struct alc_device *device, int param), (device, param));
OPENAL(alcIsExtensionPresent, char, (struct alc_device *device, const char *name), (device, name));
OPENAL(alcMakeContextCurrent, char, (struct alc_context *ctx), (ctx));
OPENAL(alcOpenDevice, struct alc_device *, (const char *name), (name));
OPENAL(alcProcessContext, void, (struct alc_context *ctx), (ctx));
OPENAL(alcSuspendContext, void, (struct alc_context *ctx), (ctx));
