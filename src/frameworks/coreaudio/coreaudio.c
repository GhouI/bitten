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
#include <unistd.h>

#include "dx.h"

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

static void *pa_open_playback(const char *stream_name, const pa_sample_spec *ss) {
    if (getenv("BITTEN_AUDIO_NULL")) return NULL;
    if (!pa_load()) return NULL;
    int err = 0;
    return p_pa_simple_new(NULL, "Bitten", PA_STREAM_PLAYBACK, NULL, stream_name, ss, NULL, NULL, &err);
}

/* ---- CoreAudio HAL (AudioObject*) ----------------------------------------- */

static float hal_volume = 1.0f;
static uint32_t hal_mute = 0;

static int32_t d_AudioObjectHasProperty(uint32_t obj, const AudioObjectPropertyAddress *addr) {
    if (!addr) return 0;
    if (obj == kAudioObjectSystemObject) {
        return addr->mSelector == FOURCC('d', 'O', 'u', 't') ||
               addr->mSelector == FOURCC('d', 'e', 'v', '#') ||
               addr->mSelector == FOURCC('s', 'O', 'u', 't');
    }
    if (obj == kBittenOutputDeviceID) {
        return addr->mSelector == FOURCC('n', 's', 'r', 't') ||
               addr->mSelector == FOURCC('l', 'i', 'v', 'n') ||
               addr->mSelector == FOURCC('v', 'o', 'l', 'm') ||
               addr->mSelector == FOURCC('m', 'u', 't', 'e') ||
               addr->mSelector == FOURCC('s', 'l', 'a', 'y');
    }
    return 0;
}
DX_FN(AudioObjectHasProperty);

static int32_t d_AudioObjectGetPropertyDataSize(uint32_t obj, const AudioObjectPropertyAddress *addr, uint32_t qsz,
                                                const void *qdata, uint32_t *out_sz) {
    (void)qsz; (void)qdata;
    if (!out_sz) return -50;
    *out_sz = 0;
    if (!addr) return 0;
    if (obj == kAudioObjectSystemObject) {
        if (addr->mSelector == FOURCC('d', 'O', 'u', 't') ||
            addr->mSelector == FOURCC('s', 'O', 'u', 't') ||
            addr->mSelector == FOURCC('d', 'e', 'v', '#')) {
            *out_sz = sizeof(uint32_t);
            return 0;
        }
    } else if (obj == kBittenOutputDeviceID) {
        if (addr->mSelector == FOURCC('n', 's', 'r', 't')) { *out_sz = sizeof(double); return 0; }
        if (addr->mSelector == FOURCC('l', 'i', 'v', 'n') ||
            addr->mSelector == FOURCC('m', 'u', 't', 'e')) { *out_sz = sizeof(uint32_t); return 0; }
        if (addr->mSelector == FOURCC('v', 'o', 'l', 'm')) { *out_sz = sizeof(float); return 0; }
        if (addr->mSelector == FOURCC('s', 'l', 'a', 'y')) { *out_sz = sizeof(AudioBufferList); return 0; }
    }
    return 0;
}
DX_FN(AudioObjectGetPropertyDataSize);

static int32_t d_AudioObjectGetPropertyData(uint32_t obj, const AudioObjectPropertyAddress *addr, uint32_t qsz,
                                            const void *qdata, uint32_t *io_sz, void *out_data) {
    (void)qsz; (void)qdata;
    if (!io_sz || !out_data) return -50;
    if (addr && obj == kAudioObjectSystemObject) {
        if ((addr->mSelector == FOURCC('d', 'O', 'u', 't') ||
             addr->mSelector == FOURCC('s', 'O', 'u', 't') ||
             addr->mSelector == FOURCC('d', 'e', 'v', '#')) && *io_sz >= sizeof(uint32_t)) {
            uint32_t id = kBittenOutputDeviceID;
            memcpy(out_data, &id, sizeof id);
            *io_sz = sizeof id;
            return 0;
        }
    } else if (addr && obj == kBittenOutputDeviceID) {
        if (addr->mSelector == FOURCC('n', 's', 'r', 't') && *io_sz >= sizeof(double)) {
            double rate = 48000.0;
            memcpy(out_data, &rate, sizeof rate);
            *io_sz = sizeof rate;
            return 0;
        }
        if (addr->mSelector == FOURCC('l', 'i', 'v', 'n') && *io_sz >= sizeof(uint32_t)) {
            uint32_t alive = 1;
            memcpy(out_data, &alive, sizeof alive);
            *io_sz = sizeof alive;
            return 0;
        }
        if (addr->mSelector == FOURCC('v', 'o', 'l', 'm') && *io_sz >= sizeof(float)) {
            memcpy(out_data, &hal_volume, sizeof hal_volume);
            *io_sz = sizeof hal_volume;
            return 0;
        }
        if (addr->mSelector == FOURCC('m', 'u', 't', 'e') && *io_sz >= sizeof(uint32_t)) {
            memcpy(out_data, &hal_mute, sizeof hal_mute);
            *io_sz = sizeof hal_mute;
            return 0;
        }
        if (addr->mSelector == FOURCC('s', 'l', 'a', 'y') && *io_sz >= sizeof(AudioBufferList)) {
            AudioBufferList abl = {.mNumberBuffers = 1, .mBuffers = {{.mNumberChannels = 2, .mDataByteSize = 0, .mData = NULL}}};
            memcpy(out_data, &abl, sizeof abl);
            *io_sz = sizeof abl;
            return 0;
        }
    }
    memset(out_data, 0, *io_sz);
    *io_sz = 0;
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

/* ---- AudioComponent & AudioUnit (OutputUnit -> PulseAudio/PipeWire) ------- */

struct bitten_audio_unit {
    AudioStreamBasicDescription format;
    AURenderCallbackStruct render_cb;
    bool initialized;
    volatile bool running;
    pthread_t thread;
    bool thread_started;
};

static int default_output_component_tag;

static void *d_AudioComponentFindNext(void *inComp, const AudioComponentDescription *desc) {
    (void)desc;
    if (inComp != NULL) return NULL;
    return &default_output_component_tag;
}
DX_FN(AudioComponentFindNext);

static int32_t d_AudioComponentInstanceNew(void *comp, void **outInst) {
    (void)comp;
    if (!outInst) return -50;
    struct bitten_audio_unit *u = calloc(1, sizeof *u);
    if (!u) return -108;
    u->format.mSampleRate = 48000.0;
    u->format.mFormatID = kAudioFormatLinearPCM;
    u->format.mFormatFlags = kAudioFormatFlagIsFloat;
    u->format.mChannelsPerFrame = 2;
    u->format.mBitsPerChannel = 32;
    u->format.mFramesPerPacket = 1;
    u->format.mBytesPerFrame = 8;
    u->format.mBytesPerPacket = 8;
    *outInst = u;
    return 0;
}
DX_FN(AudioComponentInstanceNew);

static int32_t d_AudioOutputUnitStop(void *inst);

static int32_t d_AudioComponentInstanceDispose(void *inst) {
    if (!inst) return 0;
    d_AudioOutputUnitStop(inst);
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

static int32_t d_AudioUnitSetProperty(void *inst, uint32_t prop_id, uint32_t scope, uint32_t elem,
                                      const void *data, uint32_t sz) {
    (void)scope; (void)elem;
    struct bitten_audio_unit *u = inst;
    if (!u || !data) return -50;
    if (prop_id == kAudioUnitProperty_StreamFormat && sz >= sizeof(AudioStreamBasicDescription)) {
        memcpy(&u->format, data, sizeof u->format);
    } else if (prop_id == kAudioUnitProperty_SetRenderCallback && sz >= sizeof(AURenderCallbackStruct)) {
        memcpy(&u->render_cb, data, sizeof u->render_cb);
    }
    return 0;
}
DX_FN(AudioUnitSetProperty);

static int32_t d_AudioUnitGetProperty(void *inst, uint32_t prop_id, uint32_t scope, uint32_t elem,
                                      void *data, uint32_t *io_sz) {
    (void)scope; (void)elem;
    struct bitten_audio_unit *u = inst;
    if (!u || !data || !io_sz) return -50;
    if (prop_id == kAudioUnitProperty_StreamFormat && *io_sz >= sizeof(AudioStreamBasicDescription)) {
        memcpy(data, &u->format, sizeof u->format);
        *io_sz = sizeof u->format;
    } else if (prop_id == kAudioUnitProperty_SampleRate && *io_sz >= sizeof(double)) {
        memcpy(data, &u->format.mSampleRate, sizeof(double));
        *io_sz = sizeof(double);
    }
    return 0;
}
DX_FN(AudioUnitGetProperty);

static void *audio_unit_thread(void *arg) {
    struct bitten_audio_unit *u = arg;
    pa_sample_spec ss = asbd_to_pa(&u->format);
    void *pa = pa_open_playback("AudioUnit", &ss);
    const uint32_t frames = 512;
    const uint32_t ch = ss.channels;
    const size_t bps = pa_bytes_per_sample(ss.format);
    const bool planar = (u->format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0;
    const uint32_t nbufs = planar ? ch : 1;
    const size_t per_buf_bytes = (size_t)frames * (planar ? 1 : ch) * bps;
    const size_t out_bytes = (size_t)frames * ch * bps;

    AudioBufferList *abl = calloc(1, sizeof(AudioBufferList) + (nbufs > 1 ? (nbufs - 1) * sizeof(AudioBuffer) : 0));
    uint8_t *raw = calloc(nbufs, per_buf_bytes);
    uint8_t *interleaved = planar ? calloc(1, out_bytes) : NULL;
    if (!abl || !raw || (planar && !interleaved)) {
        free(abl); free(raw); free(interleaved);
        if (pa) p_pa_simple_free(pa);
        return NULL;
    }

    double sample_time = 0.0;
    useconds_t chunk_us = (useconds_t)((uint64_t)frames * 1000000ULL / (ss.rate ? ss.rate : 48000));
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
        AudioTimeStamp ts = {.mSampleTime = sample_time, .mFlags = 1};
        if (u->render_cb.inputProc) {
            u->render_cb.inputProc(u->render_cb.inputProcRefCon, &flags, &ts, 0, frames, abl);
        }
        sample_time += frames;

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
    free(abl);
    free(raw);
    free(interleaved);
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
    return 0;
}
DX_FN(AudioOutputUnitStart);

static int32_t d_AudioOutputUnitStop(void *inst) {
    struct bitten_audio_unit *u = inst;
    if (!u) return 0;
    if (u->running || u->thread_started) {
        u->running = false;
        if (u->thread_started) {
            pthread_join(u->thread, NULL);
            u->thread_started = false;
        }
    }
    return 0;
}
DX_FN(AudioOutputUnitStop);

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
    if (!q->thread_started) {
        q->running = true;
        if (pthread_create(&q->thread, NULL, audio_queue_thread, q) == 0)
            q->thread_started = true;
    }
    pthread_cond_signal(&q->cond);
    pthread_mutex_unlock(&q->lock);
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

/* ---- AudioServices -------------------------------------------------------- */

static void d_AudioServicesPlayAlertSound(uint32_t sid) { (void)sid; }
DX_FN(AudioServicesPlayAlertSound);
static void d_AudioServicesPlaySystemSound(uint32_t sid) { (void)sid; }
DX_FN(AudioServicesPlaySystemSound);
static int32_t d_AudioServicesCreateSystemSoundID(const void *url, uint32_t *out_sid) {
    (void)url;
    static uint32_t next_sid = 1000;
    if (out_sid) *out_sid = next_sid++;
    return 0;
}
DX_FN(AudioServicesCreateSystemSoundID);
static int32_t d_AudioServicesDisposeSystemSoundID(uint32_t sid) { (void)sid; return 0; }
DX_FN(AudioServicesDisposeSystemSoundID);
