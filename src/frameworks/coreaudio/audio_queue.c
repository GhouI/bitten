/* AudioQueue: playback and recording of queued buffers. */
#define _GNU_SOURCE
#include <pthread.h>
#include <stdbool.h>
#include <string.h>
#include <unistd.h>

#include "coreaudio.h"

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
    pa_sample_spec ss = ca_asbd_to_pa(&q->format);
    void *pa = ca_pa_open_playback("AudioQueue", &ss);
    const size_t frame_bytes = (size_t)ss.channels * ca_pa_bytes_per_sample(ss.format);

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
                /* The program's buffer stays as it is. */
                const float volume = ca_hal_mute ? 0 : q->volume * ca_duck_level();
                void *quieter = volume != 1 ? malloc(buf->mAudioDataByteSize) : NULL;
                if (quieter) {
                    memcpy(quieter, buf->mAudioData, buf->mAudioDataByteSize);
                    ca_scale(quieter, buf->mAudioDataByteSize / ca_pa_bytes_per_sample(ss.format), ss.format, volume);
                }
                const int wrote = ca_p_pa_simple_write(pa, quieter ? quieter : buf->mAudioData, buf->mAudioDataByteSize, &err);
                free(quieter);
                if (wrote < 0) {
                    ca_p_pa_simple_free(pa);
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
        ca_p_pa_simple_drain(pa, &err);
        ca_p_pa_simple_free(pa);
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
    const AudioStreamBasicDescription device = ca_hal_format();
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
