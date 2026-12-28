/* The hardware layer (AudioObject*, AudioDevice*): one virtual output device
 * and, when the host has a microphone, one input device. */
#define _GNU_SOURCE
#include <stdbool.h>
#include <string.h>

#include "coreaudio.h"

typedef struct {
    uint32_t mSelector;
    uint32_t mScope;
    uint32_t mElement;
} AudioObjectPropertyAddress;

/* ---- CoreAudio HAL (AudioObject*) ----------------------------------------- */

static float hal_volume = 1.0f;
uint32_t ca_hal_mute = 0;
static double hal_rate = 48000.0;

#define INPUT_UID "BittenDefaultInput"
enum { kBittenOutputStreamID = 3, kBittenInputStreamID = 5, UnknownProperty = FOURCC('w', 'h', 'o', '?'), BadObject = FOURCC('!', 'o', 'b', 'j') };
typedef struct { double mMinimum, mMaximum; } AudioValueRange;

const struct stereo_layout ca_stereo_layout = {.count = 2, .channels = {{.label = 1}, {.label = 2}}};

AudioStreamBasicDescription ca_hal_format(void) {
    return (AudioStreamBasicDescription){hal_rate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | 8 /* packed */, 8, 1, 8, 2, 32, 0};
}
/* The value of a property, and its size; -1 when the object does not have it.
 * Strings are CF constants, so a caller that releases one does no harm. */
static int hal_value(uint32_t obj, const AudioObjectPropertyAddress *addr, uint8_t out[64]) {
#define GIVE(type, ...) do { type v = __VA_ARGS__; memcpy(out, &v, sizeof v); return sizeof v; } while (0)
    const bool mic = obj == kBittenInputDeviceID || obj == kBittenInputStreamID;
    /* the side the device does not have */
    const bool other = addr->mScope == (mic ? FOURCC('o', 'u', 't', 'p') : FOURCC('i', 'n', 'p', 't'));
    if (mic && !ca_have_input()) return -1;
    if (obj == kAudioObjectSystemObject) {
        switch (addr->mSelector) {
        case FOURCC('d', 'O', 'u', 't'): case FOURCC('s', 'O', 'u', 't'): GIVE(uint32_t, kBittenOutputDeviceID);
        case FOURCC('d', 'I', 'n', ' '): GIVE(uint32_t, ca_have_input() ? kBittenInputDeviceID : 0);
        case FOURCC('d', 'e', 'v', '#'): {
            const uint32_t devices[] = {kBittenOutputDeviceID, kBittenInputDeviceID};
            memcpy(out, devices, sizeof devices);
            return ca_have_input() ? 8 : 4;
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
        case FOURCC('m', 'u', 't', 'e'): if (other || mic) return -1; GIVE(uint32_t, ca_hal_mute);
        case FOURCC('f', 's', 'i', 'z'): GIVE(uint32_t, 512);
        case FOURCC('f', 's', 'z', '#'): GIVE(AudioValueRange, {64, 4096});
        case FOURCC('t', 'r', 'a', 'n'): GIVE(uint32_t, FOURCC('v', 'i', 'r', 't'));
        case FOURCC('d', 'f', 'l', 't'): case FOURCC('s', 'f', 'l', 't'): GIVE(uint32_t, !other);
        case FOURCC('d', 'c', 'h', '2'): { /* the channels stereo goes to */
            const uint32_t stereo[] = {1, 2};
            memcpy(out, stereo, sizeof stereo);
            return sizeof stereo;
        }
        case FOURCC('s', 'r', 'n', 'd'): memcpy(out, &ca_stereo_layout, sizeof ca_stereo_layout); return sizeof ca_stereo_layout;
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
        case FOURCC('s', 'f', 'm', 't'): case FOURCC('p', 'f', 't', ' '): GIVE(AudioStreamBasicDescription, ca_hal_format());
        case FOURCC('s', 'f', 'm', 'a'): case FOURCC('p', 'f', 't', 'a'): { /* a format and its range of rates */
            struct { AudioStreamBasicDescription format; AudioValueRange rates; } one = {ca_hal_format(), {hal_rate, hal_rate}};
            memcpy(out, &one, sizeof one);
            return sizeof one;
        }
        }
    }
    return -1;
#undef GIVE
}
static bool hal_object(uint32_t obj) { return obj >= kAudioObjectSystemObject && obj <= (ca_have_input() ? kBittenInputStreamID : kBittenOutputStreamID); }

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
            memcpy(&ca_hal_mute, data, sizeof ca_hal_mute);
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
    p->unit->format = ca_hal_format();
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
