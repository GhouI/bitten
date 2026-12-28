/* CoreAudio / AudioToolbox native Linux audio backend:
 * Routes AudioUnit (AudioOutputUnitStart) and AudioQueue (AudioQueueStart)
 * PCM playback to PipeWire / PulseAudio via dlopen("libpulse-simple.so.0"),
 * with paced real-time fallback on headless hosts without a sound daemon.
 * Also exposes a virtual default CoreAudio HAL output device (ID 1). */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "../corefoundation/cf.h"

/* ---- PulseAudio simple API (ABI-stable since PulseAudio 0.9) -------------- */

enum {
    PA_SAMPLE_S16LE     = 3,
    PA_SAMPLE_FLOAT32LE = 5,
    PA_SAMPLE_S32LE     = 7,
    PA_STREAM_PLAYBACK  = 1,
};

typedef struct {
    int format;
    uint32_t rate;
    uint8_t channels;
} pa_sample_spec;

static void *pa_lib;
static pthread_mutex_t pa_lock = PTHREAD_MUTEX_INITIALIZER;
static void *(*p_pa_simple_new)(const char *, const char *, int, const char *, const char *,
                                const pa_sample_spec *, const void *, const void *, int *);
static int (*p_pa_simple_write)(void *, const void *, size_t, int *);
static int (*p_pa_simple_drain)(void *, int *);
static void (*p_pa_simple_free)(void *);
static int (*p_pa_simple_read)(void *, void *, size_t, int *);

static bool pa_load(void) {
    pthread_mutex_lock(&pa_lock);
    if (!pa_lib) {
        pa_lib = dlopen("libpulse-simple.so.0", RTLD_LAZY | RTLD_LOCAL);
        if (!pa_lib) pa_lib = dlopen("libpulse-simple.so", RTLD_LAZY | RTLD_LOCAL);
        if (pa_lib) {
            p_pa_simple_new = dlsym(pa_lib, "pa_simple_new");
            p_pa_simple_write = dlsym(pa_lib, "pa_simple_write");
            p_pa_simple_drain = dlsym(pa_lib, "pa_simple_drain");
            p_pa_simple_free = dlsym(pa_lib, "pa_simple_free");
            p_pa_simple_read = dlsym(pa_lib, "pa_simple_read");
        }
    }
    bool ok = p_pa_simple_new && p_pa_simple_write && p_pa_simple_drain && p_pa_simple_free;
    pthread_mutex_unlock(&pa_lock);
    return ok;
}

/* ---- CoreAudio ABI structs ------------------------------------------------ */

#define FOURCC(a, b, c, d) (((uint32_t)(a) << 24) | ((uint32_t)(b) << 16) | ((uint32_t)(c) << 8) | (uint32_t)(d))

enum {
    kAudioFormatLinearPCM       = FOURCC('l', 'p', 'c', 'm'),
    kAudioFormatFlagIsFloat     = 1u << 0,
    kAudioFormatFlagIsSignedInt = 1u << 2,
    kAudioFormatFlagIsNonInterleaved = 1u << 5,

    kAudioUnitProperty_StreamFormat      = 8,
    kAudioUnitProperty_SampleRate        = 2,
    kAudioUnitProperty_SetRenderCallback = 23,

    kAudioObjectSystemObject = 1,
    kBittenOutputDeviceID    = 2,
    kBittenInputDeviceID     = 4,
};

typedef struct {
    uint32_t mSelector;
    uint32_t mScope;
    uint32_t mElement;
} AudioObjectPropertyAddress;

typedef struct {
    double mSampleRate;
    uint32_t mFormatID;
    uint32_t mFormatFlags;
    uint32_t mBytesPerPacket;
    uint32_t mFramesPerPacket;
    uint32_t mBytesPerFrame;
    uint32_t mChannelsPerFrame;
    uint32_t mBitsPerChannel;
    uint32_t mReserved;
} AudioStreamBasicDescription;

typedef struct {
    uint32_t mNumberChannels;
    uint32_t mDataByteSize;
    void *mData;
} AudioBuffer;

typedef struct {
    uint32_t mNumberBuffers;
    AudioBuffer mBuffers[1];
} AudioBufferList;

typedef struct {
    double mSampleTime;
    uint64_t mHostTime;
    double mRateScalar;
    uint64_t mWordClockTime;
    uint32_t mSMPTETime[6];
    uint32_t mFlags;
    uint32_t mReserved;
} AudioTimeStamp;

typedef int32_t (*AURenderCallback)(void *inRefCon, uint32_t *ioActionFlags,
                                    const AudioTimeStamp *inTimeStamp, uint32_t inBusNumber,
                                    uint32_t inNumberFrames, AudioBufferList *ioData);

typedef struct {
    AURenderCallback inputProc;
    void *inputProcRefCon;
} AURenderCallbackStruct;

typedef struct {
    uint32_t componentType;
    uint32_t componentSubType;
    uint32_t componentManufacturer;
    uint32_t componentFlags;
    uint32_t componentFlagsMask;
} AudioComponentDescription;

static pa_sample_spec asbd_to_pa(const AudioStreamBasicDescription *asbd) {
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

static size_t pa_bytes_per_sample(int fmt) {
    return fmt == PA_SAMPLE_S16LE ? 2 : 4;
}

/* Buffers of about 90 ms: PulseAudio's own default is 2 s. */
typedef struct { uint32_t maxlength, tlength, prebuf, minreq, fragsize; } pa_buffer_attr;
static void *pa_open(int direction, const char *stream_name, const pa_sample_spec *ss, uint32_t frames) {
    if (getenv("BITTEN_AUDIO_NULL")) return NULL;
    if (!pa_load()) return NULL;
    const uint32_t frame = ss->channels * (uint32_t)pa_bytes_per_sample(ss->format), any = UINT32_MAX;
    const pa_buffer_attr attr = {any, ss->rate * 9 / 100 * frame, any, any, frames * frame};
    int err = 0;
    return p_pa_simple_new(NULL, "Bitten", direction, NULL, stream_name, ss, NULL, &attr, &err);
}
static void *pa_open_playback(const char *stream_name, const pa_sample_spec *ss) {
    return pa_open(PA_STREAM_PLAYBACK, stream_name, ss, 512);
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
    if (!pa_load() || !p_pa_simple_read) return;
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
static bool have_input(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, find_input);
    return input_present;
}

/* ---- CoreAudio HAL (AudioObject*) ----------------------------------------- */

static float hal_volume = 1.0f;
static uint32_t hal_mute = 0;
static double hal_rate = 48000.0;

#define OUTPUT_UID "BittenDefaultOutput"
#define INPUT_UID "BittenDefaultInput"
enum { kBittenOutputStreamID = 3, kBittenInputStreamID = 5, UnknownProperty = FOURCC('w', 'h', 'o', '?'), BadObject = FOURCC('!', 'o', 'b', 'j') };
typedef struct { double mMinimum, mMaximum; } AudioValueRange;

/* An AudioChannelLayout that describes its channels: left and right. */
static const struct {
    uint32_t tag, bitmap, count;
    struct { uint32_t label, flags; float coordinates[3]; } channels[2];
} stereo_layout = {.count = 2, .channels = {{.label = 1}, {.label = 2}}};

static AudioStreamBasicDescription hal_format(void) {
    return (AudioStreamBasicDescription){hal_rate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | 8 /* packed */, 8, 1, 8, 2, 32, 0};
}
/* The value of a property, and its size; -1 when the object does not have it.
 * Strings are CF constants, so a caller that releases one does no harm. */
static int hal_value(uint32_t obj, const AudioObjectPropertyAddress *addr, uint8_t out[64]) {
#define GIVE(type, ...) do { type v = __VA_ARGS__; memcpy(out, &v, sizeof v); return sizeof v; } while (0)
    const bool mic = obj == kBittenInputDeviceID || obj == kBittenInputStreamID;
    /* the side the device does not have */
    const bool other = addr->mScope == (mic ? FOURCC('o', 'u', 't', 'p') : FOURCC('i', 'n', 'p', 't'));
    if (mic && !have_input()) return -1;
    if (obj == kAudioObjectSystemObject) {
        switch (addr->mSelector) {
        case FOURCC('d', 'O', 'u', 't'): case FOURCC('s', 'O', 'u', 't'): GIVE(uint32_t, kBittenOutputDeviceID);
        case FOURCC('d', 'I', 'n', ' '): GIVE(uint32_t, have_input() ? kBittenInputDeviceID : 0);
        case FOURCC('d', 'e', 'v', '#'): {
            const uint32_t devices[] = {kBittenOutputDeviceID, kBittenInputDeviceID};
            memcpy(out, devices, sizeof devices);
            return have_input() ? 8 : 4;
        }
        }
    } else if (obj == kBittenOutputDeviceID || obj == kBittenInputDeviceID) {
        switch (addr->mSelector) {
        case FOURCC('n', 's', 'r', 't'): GIVE(double, hal_rate);
        case FOURCC('n', 's', 'r', '#'): {
            AudioValueRange rates[] = {{44100, 44100}, {48000, 48000}, {96000, 96000}};
            memcpy(out, rates, sizeof rates);
            return sizeof rates;
        }
        case FOURCC('l', 'i', 'v', 'n'): GIVE(uint32_t, 1);
        case FOURCC('g', 'o', 'i', 'n'): case FOURCC('g', 'o', 'n', 'e'): case FOURCC('l', 't', 'n', 'c'): case FOURCC('s', 'a', 'f', 't'): GIVE(uint32_t, 0);
        case FOURCC('v', 'o', 'l', 'm'): if (other || mic) return -1; GIVE(float, hal_volume);
        case FOURCC('m', 'u', 't', 'e'): if (other || mic) return -1; GIVE(uint32_t, hal_mute);
        case FOURCC('f', 's', 'i', 'z'): GIVE(uint32_t, 512);
        case FOURCC('f', 's', 'z', '#'): GIVE(AudioValueRange, {64, 4096});
        case FOURCC('t', 'r', 'a', 'n'): GIVE(uint32_t, FOURCC('v', 'i', 'r', 't'));
        case FOURCC('d', 'f', 'l', 't'): case FOURCC('s', 'f', 'l', 't'): GIVE(uint32_t, !other);
        case FOURCC('d', 'c', 'h', '2'): { /* the channels stereo goes to */
            const uint32_t stereo[] = {1, 2};
            memcpy(out, stereo, sizeof stereo);
            return sizeof stereo;
        }
        case FOURCC('s', 'r', 'n', 'd'): memcpy(out, &stereo_layout, sizeof stereo_layout); return sizeof stereo_layout;
        case FOURCC('s', 't', 'm', '#'): if (other) return 0; GIVE(uint32_t, mic ? kBittenInputStreamID : kBittenOutputStreamID);
        case FOURCC('s', 'l', 'a', 'y'):
            if (other) { memset(out, 0, 8); return 8; }
            GIVE(AudioBufferList, {.mNumberBuffers = 1, .mBuffers = {{.mNumberChannels = 2}}});
        case FOURCC('l', 'n', 'a', 'm'): GIVE(const void *, mic ? d___CFStringMakeConstantString("Default Input") : d___CFStringMakeConstantString("Default Output"));
        case FOURCC('l', 'm', 'a', 'k'): GIVE(const void *, d___CFStringMakeConstantString("bitten"));
        case FOURCC('u', 'i', 'd', ' '): case FOURCC('m', 'u', 'i', 'd'): GIVE(const void *, mic ? d___CFStringMakeConstantString(INPUT_UID) : d___CFStringMakeConstantString(OUTPUT_UID));
        case FOURCC('n', 'a', 'm', 'e'): return 1 + sprintf((char *)out, mic ? "Default Input" : "Default Output");
        }
    } else if (obj == kBittenOutputStreamID || obj == kBittenInputStreamID) {
        switch (addr->mSelector) {
        case FOURCC('s', 'd', 'i', 'r'): GIVE(uint32_t, mic); /* 1 records */
        case FOURCC('l', 't', 'n', 'c'): GIVE(uint32_t, 0);
        case FOURCC('s', 'c', 'h', 'n'): GIVE(uint32_t, 1);
        case FOURCC('s', 'f', 'm', 't'): case FOURCC('p', 'f', 't', ' '): GIVE(AudioStreamBasicDescription, hal_format());
        case FOURCC('s', 'f', 'm', 'a'): case FOURCC('p', 'f', 't', 'a'): { /* a format and its range of rates */
            struct { AudioStreamBasicDescription format; AudioValueRange rates; } one = {hal_format(), {hal_rate, hal_rate}};
            memcpy(out, &one, sizeof one);
            return sizeof one;
        }
        }
    }
    return -1;
#undef GIVE
}
static bool hal_object(uint32_t obj) { return obj >= kAudioObjectSystemObject && obj <= (have_input() ? kBittenInputStreamID : kBittenOutputStreamID); }

static uint8_t d_AudioObjectHasProperty(uint32_t obj, const AudioObjectPropertyAddress *addr) {
    uint8_t value[64];
    return addr && hal_value(obj, addr, value) >= 0;
}
DX_FN(AudioObjectHasProperty);

static int32_t d_AudioObjectGetPropertyDataSize(uint32_t obj, const AudioObjectPropertyAddress *addr, uint32_t qsz,
                                                const void *qdata, uint32_t *out_sz) {
    (void)qsz; (void)qdata;
    if (!addr || !out_sz) return -50;
    uint8_t value[64];
    int n = hal_value(obj, addr, value);
    *out_sz = n > 0 ? (uint32_t)n : 0;
    return n >= 0 ? 0 : hal_object(obj) ? UnknownProperty : BadObject;
}
DX_FN(AudioObjectGetPropertyDataSize);

static int32_t d_AudioObjectGetPropertyData(uint32_t obj, const AudioObjectPropertyAddress *addr, uint32_t qsz,
                                            const void *qdata, uint32_t *io_sz, void *out_data) {
    (void)qsz; (void)qdata;
    if (!addr || !io_sz || !out_data) return -50;
    uint8_t value[64];
    int n = hal_value(obj, addr, value);
    if (n < 0) return hal_object(obj) ? UnknownProperty : BadObject;
    /* Lists and names may be cut short; a single value may not. */
    if (*io_sz < (uint32_t)n && addr->mSelector != FOURCC('n', 's', 'r', '#') &&
        addr->mSelector != FOURCC('d', 'e', 'v', '#') && addr->mSelector != FOURCC('n', 'a', 'm', 'e'))
        return FOURCC('!', 's', 'i', 'z');
    if (*io_sz > (uint32_t)n) *io_sz = (uint32_t)n;
    memcpy(out_data, value, *io_sz);
    return 0;
}
DX_FN(AudioObjectGetPropertyData);

static int32_t d_AudioObjectSetPropertyData(uint32_t obj, const AudioObjectPropertyAddress *addr, uint32_t qsz,
                                            const void *qdata, uint32_t sz, const void *data) {
    (void)qsz; (void)qdata;
    if (addr && obj == kBittenOutputDeviceID && data) {
        if (addr->mSelector == FOURCC('v', 'o', 'l', 'm') && sz >= sizeof(float))
            memcpy(&hal_volume, data, sizeof hal_volume);
        else if (addr->mSelector == FOURCC('m', 'u', 't', 'e') && sz >= sizeof(uint32_t))
            memcpy(&hal_mute, data, sizeof hal_mute);
    }
    if (addr && (obj == kBittenOutputDeviceID || obj == kBittenInputDeviceID) && data && addr->mSelector == FOURCC('n', 's', 'r', 't') && sz >= sizeof(double))
        memcpy(&hal_rate, data, sizeof hal_rate);
    return 0;
}
DX_FN(AudioObjectSetPropertyData);

static int32_t d_AudioObjectAddPropertyListener(uint32_t obj, const void *addr, void *cb, void *ctx) {
    (void)obj; (void)addr; (void)cb; (void)ctx;
    return 0;
}
DX_FN(AudioObjectAddPropertyListener);

static int32_t d_AudioObjectRemovePropertyListener(uint32_t obj, const void *addr, void *cb, void *ctx) {
    (void)obj; (void)addr; (void)cb; (void)ctx;
    return 0;
}
DX_FN(AudioObjectRemovePropertyListener);
/* The devices never change. */
static int32_t d_AudioObjectAddPropertyListenerBlock(uint32_t obj, const AudioObjectPropertyAddress *addr, void *queue, const void *block) {
    return !hal_object(obj) ? BadObject : addr && block ? 0 : -50;
}
DX_FN(AudioObjectAddPropertyListenerBlock);
DX_EXPORT("_AudioObjectRemovePropertyListenerBlock", d_AudioObjectAddPropertyListenerBlock);

static int32_t d_AudioObjectIsPropertySettable(uint32_t obj, const AudioObjectPropertyAddress *addr, uint8_t *out) {
    if (out) {
        *out = (obj == kBittenOutputDeviceID && addr &&
                (addr->mSelector == FOURCC('v', 'o', 'l', 'm') || addr->mSelector == FOURCC('m', 'u', 't', 'e')))
                   ? 1
                   : 0;
    }
    return 0;
}
DX_FN(AudioObjectIsPropertySettable);

static int32_t d_AudioHardwareCreateAggregateDevice(const void *desc, uint32_t *out_dev) {
    (void)desc;
    if (out_dev) *out_dev = 0;
    return -50;
}
DX_FN(AudioHardwareCreateAggregateDevice);

static int32_t d_AudioHardwareDestroyAggregateDevice(uint32_t dev) { (void)dev; return 0; }
DX_FN(AudioHardwareDestroyAggregateDevice);

/* ---- AudioFormat: channel layouts and what is known of a format ---- */

enum { UseDescriptions = 0, FormatUnsupportedProperty = FOURCC('p', 'r', 'o', 'p'),
       FormatBadSize = FOURCC('!', 's', 'i', 'z'), FormatUnknown = FOURCC('!', 'f', 'm', 't') };
struct channel { uint32_t label, flags; float place[3]; };
struct channel_layout { uint32_t tag, bitmap, count; struct channel channels[]; };
/* The labels of a layout tag's channels, in order; -1 for a tag not listed. */
static int layout_labels(uint32_t tag, uint8_t labels[32]) {
    enum { L = 1, R, C, LFE, Ls, Rs, Lc, Rc, Cs, Rls = 33, Rrs, Mono = 42 };
    static const struct { uint32_t tag; uint8_t labels[8]; } known[] = {
        {100u << 16 | 1, {Mono}}, {101u << 16 | 2, {L, R}}, {102u << 16 | 2, {L, R}}, {103u << 16 | 2, {L, R}},
        {108u << 16 | 4, {L, R, Ls, Rs}}, {113u << 16 | 3, {L, R, C}}, {114u << 16 | 3, {C, L, R}},
        {115u << 16 | 4, {L, R, C, Cs}}, {116u << 16 | 4, {C, L, R, Cs}}, {117u << 16 | 5, {L, R, C, Ls, Rs}},
        {118u << 16 | 5, {L, R, Ls, Rs, C}}, {119u << 16 | 5, {L, C, R, Ls, Rs}}, {120u << 16 | 5, {C, L, R, Ls, Rs}},
        {121u << 16 | 6, {L, R, C, LFE, Ls, Rs}}, {122u << 16 | 6, {L, R, Ls, Rs, C, LFE}},
        {123u << 16 | 6, {L, C, R, Ls, Rs, LFE}}, {124u << 16 | 6, {C, L, R, Ls, Rs, LFE}},
        {125u << 16 | 7, {L, R, C, LFE, Ls, Rs, Cs}}, {126u << 16 | 8, {L, R, C, LFE, Ls, Rs, Lc, Rc}},
        {127u << 16 | 8, {C, Lc, Rc, L, R, Ls, Rs, LFE}}, {128u << 16 | 8, {L, R, C, LFE, Ls, Rs, Rls, Rrs}}};
    for (size_t i = 0; i < sizeof known / sizeof *known; i++)
        if (known[i].tag == tag) {
            memcpy(labels, known[i].labels, 8);
            return (int)(tag & 0xffff);
        }
    return -1;
}
/* The value's size, written to `out` when there is room for it; an error is
 * left in *error. */
static uint32_t format_value(uint32_t property, uint32_t spec_size, const void *spec, uint32_t room, void *out, int32_t *error) {
    *error = 0;
    if (property == FOURCC('c', 'm', 'p', 'l') || property == FOURCC('c', 'm', 'p', 'b')) {
        uint32_t wanted;
        uint8_t labels[32];
        int count = 0;
        if (!spec || spec_size < sizeof wanted) { *error = FormatBadSize; return 0; }
        memcpy(&wanted, spec, sizeof wanted);
        if (property == FOURCC('c', 'm', 'p', 'l')) count = layout_labels(wanted, labels);
        else for (int bit = 0; bit < 32; bit++) if (wanted >> bit & 1) labels[count++] = (uint8_t)(bit + 1);
        if (count < 0) { *error = FormatUnknown; return 0; }
        /* the type ends in at least one description */
        uint32_t size = (uint32_t)(sizeof(struct channel_layout) + (count ? (size_t)count : 1) * sizeof(struct channel));
        if (!out) return size;
        if (room < size) { *error = FormatBadSize; return 0; }
        struct channel_layout *layout = out;
        memset(layout, 0, size);
        layout->tag = UseDescriptions;
        layout->count = (uint32_t)count;
        for (int i = 0; i < count; i++) layout->channels[i].label = labels[i];
        return size;
    }
    if (property == FOURCC('f', 'm', 't', 'i')) {
        AudioStreamBasicDescription f;
        if (!out) return sizeof f;
        if (room < sizeof f) { *error = FormatBadSize; return 0; }
        memcpy(&f, out, sizeof f);
        if (f.mFormatID != kAudioFormatLinearPCM) { *error = FormatUnknown; return 0; }
        f.mFramesPerPacket = 1;
        if (!f.mBytesPerFrame)
            f.mBytesPerFrame = f.mBitsPerChannel / 8 * (f.mFormatFlags & kAudioFormatFlagIsNonInterleaved ? 1 : f.mChannelsPerFrame);
        f.mBytesPerPacket = f.mBytesPerFrame;
        memcpy(out, &f, sizeof f);
        return sizeof f;
    }
    *error = FormatUnsupportedProperty;
    return 0;
}
static int32_t d_AudioFormatGetPropertyInfo(uint32_t property, uint32_t spec_size, const void *spec, uint32_t *size) {
    int32_t error;
    uint32_t n = format_value(property, spec_size, spec, 0, NULL, &error);
    if (size) *size = n;
    return error;
}
DX_FN(AudioFormatGetPropertyInfo);
static int32_t d_AudioFormatGetProperty(uint32_t property, uint32_t spec_size, const void *spec, uint32_t *size, void *out) {
    int32_t error;
    if (!size || !out) return -50;
    uint32_t n = format_value(property, spec_size, spec, *size, out, &error);
    if (!error) *size = n;
    return error;
}
DX_FN(AudioFormatGetProperty);

/* ---- AudioComponent & AudioUnit (OutputUnit -> PulseAudio/PipeWire) ------- */

typedef void (*au_listener)(void *context, void *unit, uint32_t property, uint32_t scope, uint32_t element);
struct bitten_audio_unit {
    const struct component *component;
    AudioStreamBasicDescription format;
    AURenderCallbackStruct render_cb;
    AudioStreamBasicDescription input_format; /* element 1: what is recorded */
    AURenderCallbackStruct input_cb;
    uint8_t *recorded; /* interleaved, for AudioUnitRender during input_cb */
    uint32_t recorded_frames;
    uint32_t device;
    uint32_t max_frames;
    uint32_t input_enabled;
    uint32_t output_disabled;
    struct { uint32_t id, scope, element; float value; } params[16];
    uint32_t param_count;
    struct { uint32_t property; au_listener call; void *context; } listeners[8];
    uint32_t listener_count;
    bool initialized;
    volatile bool running;
    pthread_t thread;
    bool thread_started;
    struct bitten_audio_unit *next;
};
/* The units there are. Using one that was disposed of is an error, not a
 * crash; mpv disposes of a unit twice when it cannot set it up. */
static struct bitten_audio_unit *units;
static pthread_mutex_t units_lock = PTHREAD_MUTEX_INITIALIZER;
enum { BadInstance = (int32_t)0x80008001 };
static bool unit_exists(const void *inst) {
    pthread_mutex_lock(&units_lock);
    const struct bitten_audio_unit *u = units;
    while (u && u != inst) u = u->next;
    pthread_mutex_unlock(&units_lock);
    return u != NULL;
}

/* The output units are the only components: there are no effects,
 * instruments or converters to load. */
static const struct component { uint32_t type, subtype, maker; const char *name; } components[] = {
    {FOURCC('a', 'u', 'o', 'u'), FOURCC('d', 'e', 'f', ' '), FOURCC('a', 'p', 'p', 'l'), "Apple: DefaultOutputUnit"},
    {FOURCC('a', 'u', 'o', 'u'), FOURCC('a', 'h', 'a', 'l'), FOURCC('a', 'p', 'p', 'l'), "Apple: AUHAL"},
    {FOURCC('a', 'u', 'o', 'u'), FOURCC('s', 'y', 's', ' '), FOURCC('a', 'p', 'p', 'l'), "Apple: SystemOutputUnit"},
};
static const struct component *next_component(const struct component *c, const AudioComponentDescription *d) {
    const struct component *end = components + sizeof components / sizeof *components;
    for (c = c ? c + 1 : components; c < end; c++)
        if (!d || ((!d->componentType || d->componentType == c->type) && (!d->componentSubType || d->componentSubType == c->subtype) &&
                   (!d->componentManufacturer || d->componentManufacturer == c->maker))) return c;
    return NULL;
}
static void *d_AudioComponentFindNext(void *after, const AudioComponentDescription *desc) { return (void *)(uintptr_t)next_component(after, desc); }
DX_FN(AudioComponentFindNext);
static uint32_t d_AudioComponentCount(const AudioComponentDescription *desc) {
    uint32_t n = 0;
    for (const struct component *c = NULL; (c = next_component(c, desc));) n++;
    return n;
}
DX_FN(AudioComponentCount);
static int32_t d_AudioComponentCopyName(const struct component *c, const void **out) {
    if (!c || !out) return -50;
    *out = d_CFStringCreateWithCString(NULL, c->name, CF_UTF8);
    return 0;
}
DX_FN(AudioComponentCopyName);
static int32_t d_AudioComponentGetDescription(const struct component *c, AudioComponentDescription *out) {
    if (!c || !out) return -50;
    *out = (AudioComponentDescription){c->type, c->subtype, c->maker, 0, 0};
    return 0;
}
DX_FN(AudioComponentGetDescription);
static int32_t d_AudioComponentGetVersion(const struct component *c, uint32_t *out) {
    if (!c || !out) return -50;
    *out = 0x00010000;
    return 0;
}
DX_FN(AudioComponentGetVersion);
static const void *d_AudioComponentInstanceGetComponent(const struct bitten_audio_unit *u) { return u ? u->component : NULL; }
DX_FN(AudioComponentInstanceGetComponent);

static int32_t d_AudioComponentInstanceNew(void *comp, void **outInst) {
    if (!comp || !outInst) return -50;
    struct bitten_audio_unit *u = calloc(1, sizeof *u);
    if (!u) return -108;
    u->component = comp;
    u->max_frames = 512;
    u->format.mSampleRate = 48000.0;
    u->format.mFormatID = kAudioFormatLinearPCM;
    u->format.mFormatFlags = kAudioFormatFlagIsFloat;
    u->format.mChannelsPerFrame = 2;
    u->format.mBitsPerChannel = 32;
    u->format.mFramesPerPacket = 1;
    u->format.mBytesPerFrame = 8;
    u->format.mBytesPerPacket = 8;
    u->input_format = u->format;
    u->device = kBittenOutputDeviceID;
    pthread_mutex_lock(&units_lock);
    u->next = units;
    units = u;
    pthread_mutex_unlock(&units_lock);
    *outInst = u;
    return 0;
}
DX_FN(AudioComponentInstanceNew);

static int32_t d_AudioOutputUnitStop(void *inst);

static int32_t d_AudioComponentInstanceDispose(void *inst) {
    if (!inst) return 0;
    if (!unit_exists(inst)) return BadInstance;
    d_AudioOutputUnitStop(inst);
    pthread_mutex_lock(&units_lock);
    struct bitten_audio_unit **at = &units;
    while (*at && *at != inst) at = &(*at)->next;
    const bool found = *at;
    if (found) *at = (*at)->next;
    pthread_mutex_unlock(&units_lock);
    if (!found) return BadInstance;
    free(inst);
    return 0;
}
DX_FN(AudioComponentInstanceDispose);

static int32_t d_AudioUnitInitialize(void *inst) {
    struct bitten_audio_unit *u = inst;
    if (!u) return -50;
    u->initialized = true;
    return 0;
}
DX_FN(AudioUnitInitialize);

static int32_t d_AudioUnitUninitialize(void *inst) {
    struct bitten_audio_unit *u = inst;
    if (!u) return -50;
    if (!unit_exists(u)) return BadInstance;
    d_AudioOutputUnitStop(inst);
    u->initialized = false;
    return 0;
}
DX_FN(AudioUnitUninitialize);

static int32_t d_AudioUnitReset(void *inst, uint32_t scope, uint32_t elem) {
    (void)inst; (void)scope; (void)elem;
    return 0;
}
DX_FN(AudioUnitReset);

enum { InvalidProperty = -10879, NoConnection = -10876, ReadOnly = -10865, ChannelLayout = 19, IsRunning = 2001 };
/* Where a unit keeps a property, and its size; NULL when it has no such property. */
static void *au_property(struct bitten_audio_unit *u, uint32_t id, uint32_t element, uint32_t *size, bool *writable) {
    static uint32_t running, elements = 1;
    static double latency;
    *writable = true;
    *size = sizeof(uint32_t);
    switch (id) {
    case kAudioUnitProperty_StreamFormat: *size = sizeof u->format; return element ? &u->input_format : &u->format;
    case kAudioUnitProperty_SampleRate: *size = sizeof(double); return element ? &u->input_format.mSampleRate : &u->format.mSampleRate;
    case kAudioUnitProperty_SetRenderCallback: *size = sizeof u->render_cb; return &u->render_cb;
    case 14: return &u->max_frames;
    case 2003: return element ? &u->input_enabled : &u->output_disabled; /* EnableIO; the output's is kept inverted */
    case 11: *writable = false; return &elements;
    case 12: *writable = false; *size = sizeof latency; return &latency;
    case 2000: return &u->device;
    case 2005: *size = sizeof u->input_cb; return &u->input_cb; /* called when there is something recorded */
    case ChannelLayout: *size = sizeof stereo_layout; return (void *)(uintptr_t)&stereo_layout; /* never written to */
    case IsRunning: *writable = false; running = u->running; return &running;
    }
    return NULL;
}
static int32_t d_AudioUnitGetPropertyInfo(void *inst, uint32_t id, uint32_t scope, uint32_t element, uint32_t *size, uint8_t *writable) {
    (void)scope;
    uint32_t n;
    bool w;
    if (!inst) return -50;
    if (!au_property(inst, id, element, &n, &w)) return InvalidProperty;
    if (size) *size = n;
    if (writable) *writable = w;
    return 0;
}
DX_FN(AudioUnitGetPropertyInfo);

static int32_t d_AudioUnitSetProperty(void *inst, uint32_t prop_id, uint32_t scope, uint32_t elem,
                                      const void *data, uint32_t sz) {
    (void)scope;
    if (!inst) return -50;
    uint32_t n;
    bool writable;
    void *at = au_property(inst, prop_id, elem, &n, &writable);
    if (!at || prop_id == ChannelLayout) return 0; /* a setting this unit has no use for */
    if (!writable) return ReadOnly;
    if ((prop_id == kAudioUnitProperty_SetRenderCallback || prop_id == 2005) && !data) {
        memset(at, 0, n);
        return 0;
    }
    if (!data || sz < n) return -50;
    if (prop_id == 2003 && !elem) {
        uint32_t on;
        memcpy(&on, data, sizeof on);
        *(uint32_t *)at = !on;
        return 0;
    }
    if (prop_id == 2000) {
        uint32_t device;
        memcpy(&device, data, sizeof device);
        if (!device) device = kBittenOutputDeviceID;
        if (device != kBittenOutputDeviceID && !(device == kBittenInputDeviceID && have_input())) return -50;
        *(uint32_t *)at = device;
        return 0;
    }
    memcpy(at, data, n);
    return 0;
}
DX_FN(AudioUnitSetProperty);

static int32_t d_AudioUnitGetProperty(void *inst, uint32_t prop_id, uint32_t scope, uint32_t elem,
                                      void *data, uint32_t *io_sz) {
    (void)scope;
    if (!inst || !data || !io_sz) return -50;
    uint32_t n;
    bool writable;
    const void *at = au_property(inst, prop_id, elem, &n, &writable);
    if (!at) return InvalidProperty;
    if (*io_sz < n) return -50;
    *io_sz = n;
    memcpy(data, at, n);
    if (prop_id == 2003 && !elem) *(uint32_t *)data = !*(const uint32_t *)at;
    return 0;
}
DX_FN(AudioUnitGetProperty);

static int32_t d_AudioUnitSetParameter(void *inst, uint32_t id, uint32_t scope, uint32_t element, float value, uint32_t offset) {
    (void)offset;
    struct bitten_audio_unit *u = inst;
    if (!u) return -50;
    uint32_t i = 0;
    while (i < u->param_count && (u->params[i].id != id || u->params[i].scope != scope || u->params[i].element != element)) i++;
    if (i == sizeof u->params / sizeof *u->params) return -10878; /* no such parameter */
    u->params[i].id = id;
    u->params[i].scope = scope;
    u->params[i].element = element;
    u->params[i].value = value;
    if (i == u->param_count) u->param_count++;
    return 0;
}
DX_FN(AudioUnitSetParameter);
static int32_t d_AudioUnitGetParameter(void *inst, uint32_t id, uint32_t scope, uint32_t element, float *out) {
    struct bitten_audio_unit *u = inst;
    if (!u || !out) return -50;
    for (uint32_t i = 0; i < u->param_count; i++)
        if (u->params[i].id == id && u->params[i].scope == scope && u->params[i].element == element) {
            *out = u->params[i].value;
            return 0;
        }
    if (id != 14) return -10878;
    *out = 1; /* the output volume, never set */
    return 0;
}
DX_FN(AudioUnitGetParameter);
static float unit_volume(struct bitten_audio_unit *u) {
    float v = 1;
    for (uint32_t i = 0; i < u->param_count; i++) if (u->params[i].id == 14) v = u->params[i].value;
    return hal_mute ? 0 : v;
}

static int32_t d_AudioUnitAddPropertyListener(void *inst, uint32_t property, au_listener call, void *context) {
    struct bitten_audio_unit *u = inst;
    if (!u || !call) return -50;
    if (u->listener_count == sizeof u->listeners / sizeof *u->listeners) return -108;
    u->listeners[u->listener_count].property = property;
    u->listeners[u->listener_count].call = call;
    u->listeners[u->listener_count++].context = context;
    return 0;
}
DX_FN(AudioUnitAddPropertyListener);
static int32_t d_AudioUnitRemovePropertyListenerWithUserData(void *inst, uint32_t property, au_listener call, void *context) {
    struct bitten_audio_unit *u = inst;
    if (!u) return -50;
    for (uint32_t i = 0; i < u->listener_count;)
        if (u->listeners[i].property == property && u->listeners[i].call == call && u->listeners[i].context == context)
            u->listeners[i] = u->listeners[--u->listener_count];
        else i++;
    return 0;
}
DX_FN(AudioUnitRemovePropertyListenerWithUserData);
static void tell_running(struct bitten_audio_unit *u) {
    for (uint32_t i = 0; i < u->listener_count; i++)
        if (u->listeners[i].property == IsRunning) u->listeners[i].call(u->listeners[i].context, u, IsRunning, 0, 0);
}

/* Hands over what was recorded for the input callback that is running. */
static int32_t give_recorded(struct bitten_audio_unit *u, uint32_t frames, AudioBufferList *data) {
    if (!u->recorded) return NoConnection;
    if (frames > u->recorded_frames) return -10874; /* too many frames */
    const pa_sample_spec ss = asbd_to_pa(&u->input_format);
    const size_t sample = pa_bytes_per_sample(ss.format), frame = sample * ss.channels;
    if (!(u->input_format.mFormatFlags & kAudioFormatFlagIsNonInterleaved)) {
        if (data->mNumberBuffers != 1) return -50;
        if (!data->mBuffers[0].mData) data->mBuffers[0].mData = u->recorded;
        else if (data->mBuffers[0].mDataByteSize < frames * frame) return -50;
        else memcpy(data->mBuffers[0].mData, u->recorded, frames * frame);
        data->mBuffers[0].mDataByteSize = (uint32_t)(frames * frame);
        return 0;
    }
    if (data->mNumberBuffers != ss.channels) return -50;
    for (uint32_t c = 0; c < ss.channels; c++) {
        AudioBuffer *b = &data->mBuffers[c];
        /* a unit's own buffers come after the interleaved ones */
        if (!b->mData) b->mData = u->recorded + u->recorded_frames * (frame + c * sample);
        else if (b->mDataByteSize < frames * sample) return -50;
        for (uint32_t f = 0; f < frames; f++) memcpy((uint8_t *)b->mData + f * sample, u->recorded + f * frame + c * sample, sample);
        b->mDataByteSize = (uint32_t)(frames * sample);
    }
    return 0;
}
/* Pulls what the unit would play, or (element 1) what it has recorded. */
static int32_t d_AudioUnitRender(void *inst, uint32_t *flags, const AudioTimeStamp *time, uint32_t bus, uint32_t frames, AudioBufferList *data) {
    struct bitten_audio_unit *u = inst;
    uint32_t none = 0;
    if (!u || !time || !data) return -50;
    if (bus) return give_recorded(u, frames, data);
    if (!u->render_cb.inputProc) return NoConnection;
    return u->render_cb.inputProc(u->render_cb.inputProcRefCon, flags ? flags : &none, time, bus, frames, data);
}
DX_FN(AudioUnitRender);

/* Parameter listeners serve plug-in views; an output unit has no parameters to watch. */
static int32_t new_listener(void **out) {
    if (!out) return -50;
    return (*out = calloc(1, 16)) ? 0 : -108;
}
static int32_t d_AUListenerCreate(void *proc, void *context, void *loop, const void *mode, float interval, void **out) {
    (void)proc; (void)context; (void)loop; (void)mode; (void)interval;
    return new_listener(out);
}
DX_FN(AUListenerCreate);
static int32_t d_AUEventListenerCreate(void *proc, void *context, void *loop, const void *mode, float interval, float granularity, void **out) {
    (void)proc; (void)context; (void)loop; (void)mode; (void)interval; (void)granularity;
    return new_listener(out);
}
DX_FN(AUEventListenerCreate);
static int32_t d_AUListenerDispose(void *listener) { free(listener); return 0; }
DX_FN(AUListenerDispose);
static int32_t watch(void *listener, void *object, const void *what) { (void)object; return listener && what ? 0 : -50; }
DX_EXPORT("_AUEventListenerAddEventType", watch);
DX_EXPORT("_AUEventListenerRemoveEventType", watch);
DX_EXPORT("_AUListenerAddParameter", watch);
DX_EXPORT("_AUListenerRemoveParameter", watch);
static int32_t announce(void *listener, void *object, const void *what) { (void)listener; (void)object; return what ? 0 : -50; }
DX_EXPORT("_AUParameterListenerNotify", announce);
DX_EXPORT("_AUEventListenerNotify", announce);

static void scale_sample(void *sample, int format, float volume) {
    if (format == PA_SAMPLE_FLOAT32LE) {
        *(float *)sample *= volume;
        return;
    }
    double most = format == PA_SAMPLE_S16LE ? INT16_MAX : INT32_MAX;
    double v = (format == PA_SAMPLE_S16LE ? *(int16_t *)sample : *(int32_t *)sample) * (double)volume;
    v = v > most ? most : v < -most - 1 ? -most - 1 : v;
    if (format == PA_SAMPLE_S16LE) *(int16_t *)sample = (int16_t)v;
    else *(int32_t *)sample = (int32_t)v;
}

static void *audio_unit_thread(void *arg) {
    struct bitten_audio_unit *u = arg;
    pa_sample_spec ss = asbd_to_pa(&u->format);
    const bool plays = !u->output_disabled, records = u->input_enabled && have_input();
    void *pa = plays ? pa_open_playback("AudioUnit", &ss) : NULL;
    const uint32_t frames = u->max_frames && u->max_frames < 512 ? u->max_frames : 512; /* no more than was agreed */
    const uint32_t ch = ss.channels;
    const size_t bps = pa_bytes_per_sample(ss.format);
    const bool planar = (u->format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0;
    const uint32_t nbufs = planar ? ch : 1;
    const size_t per_buf_bytes = (size_t)frames * (planar ? 1 : ch) * bps;
    const size_t out_bytes = (size_t)frames * ch * bps;

    AudioBufferList *abl = calloc(1, sizeof(AudioBufferList) + (nbufs > 1 ? (nbufs - 1) * sizeof(AudioBuffer) : 0));
    uint8_t *raw = calloc(nbufs, per_buf_bytes);
    uint8_t *interleaved = planar ? calloc(1, out_bytes) : NULL;
    const pa_sample_spec in = asbd_to_pa(&u->input_format);
    const size_t in_bytes = (size_t)frames * in.channels * pa_bytes_per_sample(in.format);
    void *mic = records ? pa_open(2 /* record */, "AudioUnit input", &in, frames) : NULL;
    u->recorded_frames = frames;
    u->recorded = records ? calloc(2, in_bytes) : NULL;
    if (!abl || !raw || (planar && !interleaved) || (records && !u->recorded)) {
        free(abl); free(raw); free(interleaved); free(u->recorded);
        u->recorded = NULL;
        if (mic) p_pa_simple_free(mic);
        if (pa) p_pa_simple_free(pa);
        return NULL;
    }

    double sample_time = 0.0;
    useconds_t chunk_us = (useconds_t)((uint64_t)frames * 1000000ULL / (plays ? ss.rate : in.rate));
    if (chunk_us < 1000) chunk_us = 1000;

    while (u->running) {
        abl->mNumberBuffers = nbufs;
        for (uint32_t b = 0; b < nbufs; b++) {
            abl->mBuffers[b].mNumberChannels = planar ? 1 : ch;
            abl->mBuffers[b].mDataByteSize = (uint32_t)per_buf_bytes;
            abl->mBuffers[b].mData = raw + b * per_buf_bytes;
            memset(abl->mBuffers[b].mData, 0, per_buf_bytes);
        }
        uint32_t flags = 0;
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        AudioTimeStamp ts = {.mSampleTime = sample_time, .mRateScalar = 1, .mFlags = 1 | 2 | 4, /* sample time, host time, rate */
                             .mHostTime = (uint64_t)now.tv_sec * 1000000000u + (uint64_t)now.tv_nsec};
        if (records) {
            int err = 0;
            if (mic && p_pa_simple_read(mic, u->recorded, in_bytes, &err) < 0) {
                p_pa_simple_free(mic);
                mic = NULL;
                memset(u->recorded, 0, in_bytes); /* silence from here on */
            }
            if (u->input_cb.inputProc) u->input_cb.inputProc(u->input_cb.inputProcRefCon, &flags, &ts, 1, frames, NULL);
        }
        if (plays && u->render_cb.inputProc) {
            u->render_cb.inputProc(u->render_cb.inputProcRefCon, &flags, &ts, 0, frames, abl);
        }
        sample_time += frames;
        if (!plays) {
            if (!mic) usleep(chunk_us);
            continue;
        }
        float volume = unit_volume(u);
        for (size_t i = 0; volume != 1 && i < nbufs * per_buf_bytes / bps; i++) scale_sample(raw + i * bps, ss.format, volume);

        const void *write_ptr = raw;
        if (planar) {
            for (uint32_t f = 0; f < frames; f++) {
                for (uint32_t c = 0; c < ch; c++) {
                    memcpy(interleaved + ((size_t)f * ch + c) * bps,
                           raw + c * per_buf_bytes + (size_t)f * bps, bps);
                }
            }
            write_ptr = interleaved;
        }

        if (pa) {
            int err = 0;
            if (p_pa_simple_write(pa, write_ptr, out_bytes, &err) < 0) {
                p_pa_simple_free(pa);
                pa = NULL;
            }
        } else {
            usleep(chunk_us);
        }
    }

    if (pa) {
        int err = 0;
        p_pa_simple_drain(pa, &err);
        p_pa_simple_free(pa);
    }
    if (mic) p_pa_simple_free(mic);
    free(abl);
    free(raw);
    free(interleaved);
    free(u->recorded);
    u->recorded = NULL;
    return NULL;
}

static int32_t d_AudioOutputUnitStart(void *inst) {
    struct bitten_audio_unit *u = inst;
    if (!u) return -50;
    if (u->running) return 0;
    u->running = true;
    if (pthread_create(&u->thread, NULL, audio_unit_thread, u) != 0) {
        u->running = false;
        return -108;
    }
    u->thread_started = true;
    tell_running(u);
    return 0;
}
DX_FN(AudioOutputUnitStart);

static int32_t d_AudioOutputUnitStop(void *inst) {
    struct bitten_audio_unit *u = inst;
    if (!u) return 0;
    if (!unit_exists(u)) return BadInstance;
    if (u->running || u->thread_started) {
        u->running = false;
        if (u->thread_started) {
            if (pthread_equal(u->thread, pthread_self())) pthread_detach(u->thread); /* stopped from its own render callback */
            else pthread_join(u->thread, NULL);
            u->thread_started = false;
        }
        tell_running(u);
    }
    return 0;
}
DX_FN(AudioOutputUnitStop);

/* ---- IO procedures: a device calling the program directly ----------------- */

typedef int32_t (*io_proc)(uint32_t device, const AudioTimeStamp *now, const AudioBufferList *input, const AudioTimeStamp *input_time,
                           AudioBufferList *output, const AudioTimeStamp *output_time, void *client);
struct io_procedure {
    io_proc proc;
    void *client;
    struct bitten_audio_unit *unit; /* what plays it */
};
static int32_t render_io(void *context, uint32_t *flags, const AudioTimeStamp *time, uint32_t bus, uint32_t frames, AudioBufferList *data) {
    const struct io_procedure *p = context;
    const AudioBufferList none = {0};
    return p->proc(kBittenOutputDeviceID, time, &none, time, data, time, p->client);
}
static int32_t d_AudioDeviceCreateIOProcID(uint32_t device, io_proc proc, void *client, struct io_procedure **out) {
    if (!proc || !out) return -50;
    *out = NULL;
    if (device != kBittenOutputDeviceID) return BadObject;
    struct io_procedure *p = calloc(1, sizeof *p);
    void *unit = NULL;
    if (!p || d_AudioComponentInstanceNew(d_AudioComponentFindNext(NULL, &(AudioComponentDescription){0}), &unit) || !unit) {
        free(p);
        return -108;
    }
    *p = (struct io_procedure){proc, client, unit};
    p->unit->format = hal_format();
    p->unit->render_cb = (AURenderCallbackStruct){render_io, p};
    *out = p;
    return 0;
}
DX_FN(AudioDeviceCreateIOProcID);
static int32_t d_AudioDeviceDestroyIOProcID(uint32_t device, struct io_procedure *p) {
    if (device != kBittenOutputDeviceID) return BadObject;
    if (!p) return -50;
    d_AudioComponentInstanceDispose(p->unit);
    free(p);
    return 0;
}
DX_FN(AudioDeviceDestroyIOProcID);
/* Without a procedure the device just runs, which it always does. */
static int32_t d_AudioDeviceStart(uint32_t device, struct io_procedure *p) {
    return device != kBittenOutputDeviceID ? BadObject : p ? d_AudioOutputUnitStart(p->unit) : 0;
}
DX_FN(AudioDeviceStart);
static int32_t d_AudioDeviceStop(uint32_t device, struct io_procedure *p) {
    return device != kBittenOutputDeviceID ? BadObject : p ? d_AudioOutputUnitStop(p->unit) : 0;
}
DX_FN(AudioDeviceStop);
/* The server is not of this process: there is nothing to unload. */
static int32_t d_AudioHardwareUnload(void) { return 0; }
DX_FN(AudioHardwareUnload);

/* ---- AudioQueue (AudioQueueNewOutput -> PulseAudio/PipeWire) -------------- */

typedef struct {
    uint32_t mAudioDataBytesCapacity;
    void *mAudioData;
    uint32_t mAudioDataByteSize;
    void *mUserData;
    uint32_t mPacketDescriptionCapacity;
    void *mPacketDescriptions;
    uint32_t mPacketDescriptionCount;
} AudioQueueBuffer;

typedef void (*AudioQueueOutputCallback)(void *inUserData, void *inAQ, AudioQueueBuffer *inBuffer);

struct aq_node {
    AudioQueueBuffer *buf;
    struct aq_node *next;
};

typedef void (*aq_property_changed)(void *user_data, void *aq, uint32_t property);
struct bitten_audio_queue {
    AudioStreamBasicDescription format;
    AudioQueueOutputCallback cb;
    void *user_data;
    float volume;
    pthread_mutex_t lock;
    pthread_cond_t cond;
    struct aq_node *head, *tail;
    bool running, paused, stopping;
    pthread_t thread;
    bool thread_started;
    uint32_t metering, layout_size;
    void *layout;
    struct aq_listener { uint32_t property; aq_property_changed changed; void *user_data; } listeners[8];
};

static void *audio_queue_thread(void *arg) {
    struct bitten_audio_queue *q = arg;
    pa_sample_spec ss = asbd_to_pa(&q->format);
    void *pa = pa_open_playback("AudioQueue", &ss);
    const size_t frame_bytes = (size_t)ss.channels * pa_bytes_per_sample(ss.format);

    for (;;) {
        pthread_mutex_lock(&q->lock);
        while (!q->stopping && (q->paused || !q->head))
            pthread_cond_wait(&q->cond, &q->lock);
        if (q->stopping) {
            pthread_mutex_unlock(&q->lock);
            break;
        }
        struct aq_node *n = q->head;
        q->head = n->next;
        if (!q->head) q->tail = NULL;
        pthread_mutex_unlock(&q->lock);

        AudioQueueBuffer *buf = n->buf;
        free(n);
        if (buf && buf->mAudioData && buf->mAudioDataByteSize > 0) {
            if (pa) {
                int err = 0;
                if (p_pa_simple_write(pa, buf->mAudioData, buf->mAudioDataByteSize, &err) < 0) {
                    p_pa_simple_free(pa);
                    pa = NULL;
                }
            } else {
                uint64_t frames = frame_bytes ? buf->mAudioDataByteSize / frame_bytes : 256;
                useconds_t us = (useconds_t)(frames * 1000000ULL / (ss.rate ? ss.rate : 48000));
                if (us > 0) usleep(us > 200000 ? 200000 : us);
            }
        }
        if (q->cb && buf) q->cb(q->user_data, q, buf);
    }

    if (pa) {
        int err = 0;
        p_pa_simple_drain(pa, &err);
        p_pa_simple_free(pa);
    }
    return NULL;
}

enum {
    kAudioQueueErr_InvalidDevice = -66680,
    kAudioQueueErr_InvalidPropertySize = -66683,
    kAudioQueueErr_InvalidProperty = -66684,
    kAudioQueueProperty_IsRunning = FOURCC('a', 'q', 'r', 'n'),
    kAudioQueueProperty_CurrentDevice = FOURCC('a', 'q', 'c', 'd'),
    kAudioQueueProperty_ChannelLayout = FOURCC('a', 'q', 'c', 'l'),
    kAudioQueueProperty_StreamDescription = FOURCC('a', 'q', 'f', 't'),
    kAudioQueueProperty_EnableLevelMetering = FOURCC('a', 'q', 'm', 'e'),
    kAudioQueueDeviceProperty_SampleRate = FOURCC('a', 'q', 's', 'r'),
    kAudioQueueDeviceProperty_NumberChannels = FOURCC('a', 'q', 'd', 'c'),
};

static void aq_changed(struct bitten_audio_queue *q, uint32_t property) {
    struct aq_listener now[sizeof q->listeners / sizeof *q->listeners];
    pthread_mutex_lock(&q->lock);
    memcpy(now, q->listeners, sizeof now);
    pthread_mutex_unlock(&q->lock);
    for (size_t i = 0; i < sizeof now / sizeof *now; i++)
        if (now[i].changed && now[i].property == property) now[i].changed(now[i].user_data, q, property);
}

static int32_t d_AudioQueueNewOutput(const AudioStreamBasicDescription *fmt, AudioQueueOutputCallback cb,
                                     void *user_data, void *rl, void *rl_mode, uint32_t flags, void **out_q) {
    (void)rl; (void)rl_mode; (void)flags;
    if (!fmt || !out_q) return -50;
    struct bitten_audio_queue *q = calloc(1, sizeof *q);
    if (!q) return -108;
    q->format = *fmt;
    q->cb = cb;
    q->user_data = user_data;
    q->volume = 1.0f;
    pthread_mutex_init(&q->lock, NULL);
    pthread_cond_init(&q->cond, NULL);
    *out_q = q;
    return 0;
}
DX_FN(AudioQueueNewOutput);

/* Queues do not record yet; audio units do. */
static int32_t d_AudioQueueNewInput(const AudioStreamBasicDescription *fmt, void *cb, void *user_data, void *rl,
                                    void *rl_mode, uint32_t flags, void **out_q) {
    (void)cb; (void)user_data; (void)rl; (void)rl_mode; (void)flags;
    if (out_q) *out_q = NULL;
    return fmt && out_q ? kAudioQueueErr_InvalidDevice : -50;
}
DX_FN(AudioQueueNewInput);

static int32_t d_AudioQueueAllocateBuffer(void *aq, uint32_t bytes, AudioQueueBuffer **out_buf) {
    (void)aq;
    if (!out_buf) return -50;
    AudioQueueBuffer *b = calloc(1, sizeof *b);
    if (!b) return -108;
    b->mAudioData = calloc(1, bytes ? bytes : 1);
    if (!b->mAudioData) { free(b); return -108; }
    b->mAudioDataBytesCapacity = bytes;
    *out_buf = b;
    return 0;
}
DX_FN(AudioQueueAllocateBuffer);

static int32_t d_AudioQueueFreeBuffer(void *aq, AudioQueueBuffer *buf) {
    (void)aq;
    if (buf) {
        free(buf->mAudioData);
        free(buf);
    }
    return 0;
}
DX_FN(AudioQueueFreeBuffer);

static int32_t d_AudioQueueEnqueueBuffer(void *aq, AudioQueueBuffer *buf, uint32_t num_pkts, const void *pkts) {
    (void)num_pkts; (void)pkts;
    struct bitten_audio_queue *q = aq;
    if (!q || !buf) return -50;
    struct aq_node *n = calloc(1, sizeof *n);
    if (!n) return -108;
    n->buf = buf;
    pthread_mutex_lock(&q->lock);
    if (q->tail) q->tail->next = n;
    else q->head = n;
    q->tail = n;
    pthread_cond_signal(&q->cond);
    pthread_mutex_unlock(&q->lock);
    return 0;
}
DX_FN(AudioQueueEnqueueBuffer);

static int32_t d_AudioQueueStart(void *aq, const void *start_time) {
    (void)start_time;
    struct bitten_audio_queue *q = aq;
    if (!q) return -50;
    pthread_mutex_lock(&q->lock);
    q->paused = false;
    q->stopping = false;
    const bool started = !q->running;
    if (!q->thread_started) {
        q->running = true;
        if (pthread_create(&q->thread, NULL, audio_queue_thread, q) == 0)
            q->thread_started = true;
    }
    pthread_cond_signal(&q->cond);
    pthread_mutex_unlock(&q->lock);
    if (started) aq_changed(q, kAudioQueueProperty_IsRunning);
    return 0;
}
DX_FN(AudioQueueStart);

static int32_t d_AudioQueuePause(void *aq) {
    struct bitten_audio_queue *q = aq;
    if (!q) return -50;
    pthread_mutex_lock(&q->lock);
    q->paused = true;
    pthread_mutex_unlock(&q->lock);
    return 0;
}
DX_FN(AudioQueuePause);

static int32_t d_AudioQueueStop(void *aq, uint8_t immediate) {
    (void)immediate;
    struct bitten_audio_queue *q = aq;
    if (!q) return 0;
    pthread_mutex_lock(&q->lock);
    const bool stopped = q->running;
    q->stopping = true;
    q->running = false;
    pthread_cond_broadcast(&q->cond);
    bool joined = q->thread_started;
    q->thread_started = false;
    pthread_mutex_unlock(&q->lock);
    if (joined) pthread_join(q->thread, NULL);
    pthread_mutex_lock(&q->lock);
    while (q->head) {
        struct aq_node *n = q->head;
        q->head = n->next;
        free(n);
    }
    q->tail = NULL;
    pthread_mutex_unlock(&q->lock);
    if (stopped) aq_changed(q, kAudioQueueProperty_IsRunning);
    return 0;
}
DX_FN(AudioQueueStop);

static int32_t d_AudioQueueFlush(void *aq) { (void)aq; return 0; }
DX_FN(AudioQueueFlush);
static int32_t d_AudioQueueReset(void *aq) { return d_AudioQueueStop(aq, 1); }
DX_FN(AudioQueueReset);

static int32_t d_AudioQueueDispose(void *aq, uint8_t immediate) {
    struct bitten_audio_queue *q = aq;
    if (!q) return 0;
    d_AudioQueueStop(q, immediate);
    pthread_mutex_destroy(&q->lock);
    pthread_cond_destroy(&q->cond);
    free(q->layout);
    free(q);
    return 0;
}
DX_FN(AudioQueueDispose);

static int32_t d_AudioQueueSetParameter(void *aq, uint32_t param_id, float value) {
    struct bitten_audio_queue *q = aq;
    if (q && param_id == 1) q->volume = value;
    return 0;
}
DX_FN(AudioQueueSetParameter);

static int32_t d_AudioQueueGetParameter(void *aq, uint32_t param_id, float *out_val) {
    struct bitten_audio_queue *q = aq;
    if (q && out_val) *out_val = (param_id == 1) ? q->volume : 0.0f;
    return 0;
}
DX_FN(AudioQueueGetParameter);

static int32_t aq_property_size(const struct bitten_audio_queue *q, uint32_t property) {
    switch (property) {
    case kAudioQueueProperty_IsRunning: case kAudioQueueProperty_EnableLevelMetering:
    case kAudioQueueDeviceProperty_NumberChannels: return sizeof(uint32_t);
    case kAudioQueueProperty_CurrentDevice: return sizeof(void *);
    case kAudioQueueProperty_ChannelLayout: return (int32_t)q->layout_size;
    case kAudioQueueDeviceProperty_SampleRate: return sizeof(double);
    case kAudioQueueProperty_StreamDescription: return sizeof(AudioStreamBasicDescription);
    }
    return 0;
}
static int32_t d_AudioQueueGetPropertySize(void *aq, uint32_t property, uint32_t *size) {
    if (!aq || !size) return -50;
    *size = (uint32_t)aq_property_size(aq, property);
    return *size ? 0 : kAudioQueueErr_InvalidProperty;
}
DX_FN(AudioQueueGetPropertySize);

static int32_t d_AudioQueueGetProperty(void *aq, uint32_t property, void *out, uint32_t *size) {
    struct bitten_audio_queue *q = aq;
    if (!q || !out || !size) return -50;
    const uint32_t need = (uint32_t)aq_property_size(q, property);
    if (!need) return kAudioQueueErr_InvalidProperty;
    if (*size < need) return kAudioQueueErr_InvalidPropertySize;
    *size = need;
    const AudioStreamBasicDescription device = hal_format();
    pthread_mutex_lock(&q->lock);
    switch (property) {
    case kAudioQueueProperty_IsRunning: *(uint32_t *)out = q->running; break;
    case kAudioQueueProperty_EnableLevelMetering: *(uint32_t *)out = q->metering; break;
    case kAudioQueueProperty_CurrentDevice: *(const void **)out = d___CFStringMakeConstantString(OUTPUT_UID); break;
    case kAudioQueueProperty_ChannelLayout: memcpy(out, q->layout, need); break;
    case kAudioQueueProperty_StreamDescription: *(AudioStreamBasicDescription *)out = q->format; break;
    case kAudioQueueDeviceProperty_NumberChannels: *(uint32_t *)out = device.mChannelsPerFrame; break;
    case kAudioQueueDeviceProperty_SampleRate: *(double *)out = device.mSampleRate; break;
    }
    pthread_mutex_unlock(&q->lock);
    return 0;
}
DX_FN(AudioQueueGetProperty);

static int32_t d_AudioQueueSetProperty(void *aq, uint32_t property, const void *value, uint32_t size) {
    struct bitten_audio_queue *q = aq;
    if (!q || !value) return -50;
    if (property == kAudioQueueProperty_ChannelLayout) {
        void *layout = size >= 12 ? malloc(size) : NULL; /* an AudioChannelLayout's tag, bitmap and count */
        if (!layout) return size < 12 ? kAudioQueueErr_InvalidPropertySize : -108;
        memcpy(layout, value, size);
        pthread_mutex_lock(&q->lock);
        free(q->layout);
        q->layout = layout;
        q->layout_size = size;
        pthread_mutex_unlock(&q->lock);
        return 0;
    }
    if (property != kAudioQueueProperty_CurrentDevice && property != kAudioQueueProperty_EnableLevelMetering)
        return kAudioQueueErr_InvalidProperty;
    if (size != (uint32_t)aq_property_size(q, property)) return kAudioQueueErr_InvalidPropertySize;
    if (property == kAudioQueueProperty_CurrentDevice) {
        const void *uid = *(const void *const *)value; /* NULL is the default device */
        return !uid || d_CFEqual(uid, d___CFStringMakeConstantString(OUTPUT_UID)) ? 0 : kAudioQueueErr_InvalidDevice;
    }
    pthread_mutex_lock(&q->lock);
    q->metering = *(const uint32_t *)value;
    pthread_mutex_unlock(&q->lock);
    return 0;
}
DX_FN(AudioQueueSetProperty);

static int32_t d_AudioQueueAddPropertyListener(void *aq, uint32_t property, aq_property_changed changed, void *user_data) {
    struct bitten_audio_queue *q = aq;
    if (!q || !changed) return -50;
    int32_t status = -108;
    pthread_mutex_lock(&q->lock);
    for (size_t i = 0; status && i < sizeof q->listeners / sizeof *q->listeners; i++)
        if (!q->listeners[i].changed) {
            q->listeners[i] = (struct aq_listener){property, changed, user_data};
            status = 0;
        }
    pthread_mutex_unlock(&q->lock);
    return status;
}
DX_FN(AudioQueueAddPropertyListener);

static int32_t d_AudioQueueRemovePropertyListener(void *aq, uint32_t property, aq_property_changed changed, void *user_data) {
    struct bitten_audio_queue *q = aq;
    if (!q) return -50;
    pthread_mutex_lock(&q->lock);
    for (size_t i = 0; i < sizeof q->listeners / sizeof *q->listeners; i++) {
        struct aq_listener *l = &q->listeners[i];
        if (l->property == property && l->changed == changed && l->user_data == user_data) *l = (struct aq_listener){0};
    }
    pthread_mutex_unlock(&q->lock);
    return 0;
}
DX_FN(AudioQueueRemovePropertyListener);

/* ---- AudioServices -------------------------------------------------------- */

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
