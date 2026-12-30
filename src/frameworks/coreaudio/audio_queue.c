/* AudioQueue: playback of queued buffers, of linear PCM or of what an
 * AudioConverter decodes. */
#define _GNU_SOURCE
#include <pthread.h>
#include <stdbool.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "audio_file.h"
#include "coreaudio.h"
#include "mp3.h"

typedef struct {
    uint32_t mAudioDataBytesCapacity;
    void *mAudioData;
    uint32_t mAudioDataByteSize;
    void *mUserData;
    uint32_t mPacketDescriptionCapacity;
    struct ca_packet *mPacketDescriptions;
    uint32_t mPacketDescriptionCount;
} AudioQueueBuffer;

typedef void (*AudioQueueOutputCallback)(void *inUserData, void *inAQ, AudioQueueBuffer *inBuffer);

/* A buffer, or without one the end of a sequence, after which a decoder starts anew. */
struct aq_node {
    struct aq_node *next;
    AudioQueueBuffer *buf;
    uint32_t trim_start, trim_end, count; /* frames; packets */
    struct ca_packet packets[];
};

typedef void (*aq_property_changed)(void *user_data, void *aq, uint32_t property);
struct bitten_audio_queue {
    AudioStreamBasicDescription format;
    AudioStreamBasicDescription played; /* what the device is given */
    struct converter *converter;        /* NULL while that is the same */
    AudioQueueOutputCallback cb;
    void *user_data;
    float volume;
    pthread_mutex_t lock;
    pthread_cond_t cond;
    struct ca_stream *speaker;
    struct aq_node *head, *tail;
    bool running, paused;
    bool stopping; /* now */
    bool draining; /* once all that is queued was played */
    bool disposed; /* the thread frees the queue */
    uint32_t resetting, turn; /* buffers of an earlier turn are not played on */
    uint64_t frames;          /* given to the device since the start */
    pthread_t thread;
    bool thread_started;      /* whoever clears it joins or detaches the thread */
    uint32_t metering, layout_size, converter_error;
    void *layout;
    struct aq_listener { uint32_t property; aq_property_changed changed; void *user_data; } listeners[8];
};

enum {
    kAudioQueueErr_InvalidDevice = -66680,
    kAudioQueueErr_BufferEmpty = -66686,
    kAudioQueueErr_InvalidRunState = -66678,
    kAudioQueueErr_EnqueueDuringReset = -66632,
    UnsupportedFormat = FOURCC('f', 'm', 't', '?'),
    kAudioQueueErr_InvalidPropertySize = -66683,
    kAudioQueueErr_InvalidProperty = -66684,
    kAudioQueueProperty_IsRunning = FOURCC('a', 'q', 'r', 'n'),
    kAudioQueueProperty_MagicCookie = FOURCC('a', 'q', 'm', 'c'),
    kAudioQueueProperty_ConverterError = FOURCC('q', 'c', 'v', 'e'),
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

/* ---- from the program's format to the device's ------------------------------------- */

#define CALL(name, type) ((int32_t (*) type)dx_registry_lookup("_" #name))
typedef int32_t (*input_proc)(struct converter *, uint32_t *packets, AudioBufferList *data, struct ca_packet **descriptions, void *context);
struct supply { const struct aq_node *node; uint32_t next, frame_bytes; struct ca_packet one; };
/* PCM all at once, and packets one by one, so that a damaged one is the only one lost. */
static int32_t supply(struct converter *c, uint32_t *packets, AudioBufferList *list, struct ca_packet **descriptions, void *context) {
    struct supply *s = context;
    const AudioQueueBuffer *buf = s->node->buf;
    AudioBuffer *to = &list->mBuffers[0];
    (void)c;
    if (s->next >= (descriptions ? s->node->count : 1)) {
        *packets = 0;
        return 0;
    }
    if (descriptions) {
        const struct ca_packet *p = &s->node->packets[s->next];
        *packets = 1;
        s->one = (struct ca_packet){0, 0, p->bytes};
        *descriptions = &s->one;
        to->mData = (uint8_t *)buf->mAudioData + p->start;
        to->mDataByteSize = p->bytes;
    } else {
        to->mData = buf->mAudioData;
        to->mDataByteSize = buf->mAudioDataByteSize;
        *packets = to->mDataByteSize / s->frame_bytes;
    }
    s->next++;
    return 0;
}
/* A buffer's frames for the device, in memory of their own; the lock is held. */
static uint8_t *render(struct bitten_audio_queue *q, const struct aq_node *n, uint32_t *frames, int32_t *error) {
    const uint32_t frame = q->played.mBytesPerFrame, each = q->format.mFramesPerPacket, size = n->buf->mAudioDataByteSize;
    const uint64_t most = n->count ? (uint64_t)n->count * each : size / (q->format.mBytesPerFrame ? q->format.mBytesPerFrame : 1);
    uint8_t *made = most && most <= UINT32_MAX / frame ? malloc(most * frame) : NULL;
    uint32_t done = 0;
    *frames = 0;
    if (!made) return NULL;
    if (!q->converter) memcpy(made, n->buf->mAudioData, (done = (uint32_t)most) * frame);
    for (struct supply s = {.node = n, .frame_bytes = q->format.mBytesPerFrame}; q->converter && done < most;) {
        uint32_t some = (uint32_t)most - done;
        AudioBufferList list = {1, {{q->played.mChannelsPerFrame, some * frame, made + (size_t)done * frame}}};
        int32_t status = CALL(AudioConverterFillComplexBuffer, (struct converter *, input_proc, void *, uint32_t *, AudioBufferList *, void *))(
            q->converter, supply, &s, &some, &list, NULL);
        done += some;
        if (!status) break;
        *error = status;
        if (!n->count) break;
        /* silence in the place of the damaged packet */
        some = most - done < each ? (uint32_t)most - done : each;
        memset(made + (size_t)done * frame, 0, (size_t)some * frame);
        done += some;
    }
    const uint32_t early = n->trim_start < done ? n->trim_start : done, late = n->trim_end < done - early ? n->trim_end : done - early;
    *frames = done - early - late;
    memmove(made, made + (size_t)early * frame, (size_t)*frames * frame);
    return made;
}
/* What the sound server takes as it is; the rest is made into floats. */
static int32_t choose_format(struct bitten_audio_queue *q, const AudioStreamBasicDescription *f) {
    const bool pcm = f->mFormatID == kAudioFormatLinearPCM, real = f->mFormatFlags & kAudioFormatFlagIsFloat, apart = f->mFormatFlags & kAudioFormatFlagIsNonInterleaved;
    const uint32_t bits = f->mBitsPerChannel;
    q->format = *f;
    if (!f->mChannelsPerFrame || (pcm && apart && f->mChannelsPerFrame > 1)) return UnsupportedFormat;
    q->format.mFormatFlags &= ~(uint32_t)kAudioFormatFlagIsNonInterleaved;
    if (!q->format.mFramesPerPacket) q->format.mFramesPerPacket = pcm ? 1 : f->mFormatID == FOURCC('.', 'm', 'p', '3') ? mp3_frames(f->mSampleRate) : 1024;
    q->played = q->format;
    if (pcm && !(f->mFormatFlags & 2 /* big-endian */) && f->mChannelsPerFrame <= 8 && f->mBytesPerFrame == f->mChannelsPerFrame * bits / 8 &&
        (real ? bits == 32 : (bits == 16 || bits == 32) && f->mFormatFlags & kAudioFormatFlagIsSignedInt)) return 0;
    /* left and right of what is decoded, as elsewhere here */
    const uint32_t channels = !pcm && f->mChannelsPerFrame > 2 ? 2 : f->mChannelsPerFrame, stereo[8] = {101u << 16 | 2};
    if (channels > 8) return UnsupportedFormat;
    q->played = (AudioStreamBasicDescription){f->mSampleRate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, channels * 4, 1, channels * 4, channels, 32, 0};
    if (CALL(AudioConverterNew, (const void *, const void *, struct converter **))(&q->format, &q->played, &q->converter)) return UnsupportedFormat;
    if (channels < f->mChannelsPerFrame)
        CALL(AudioConverterSetProperty, (struct converter *, uint32_t, uint32_t, const void *))(q->converter, FOURCC('o', 'c', 'l', ' '), sizeof stereo, stereo);
    return 0;
}
static void reset_converter(struct bitten_audio_queue *q) {
    if (q->converter) CALL(AudioConverterReset, (struct converter *))(q->converter);
}

/* ---- playing -------------------------------------------------------------------------- */

static void free_queue(struct bitten_audio_queue *q) {
    if (q->converter) CALL(AudioConverterDispose, (struct converter *))(q->converter);
    pthread_mutex_destroy(&q->lock);
    pthread_cond_destroy(&q->cond);
    free(q->layout);
    free(q);
}
/* Gives the program its buffers back without playing them. What it queues
 * while that lasts is refused. */
static void give_back(struct bitten_audio_queue *q, bool reset) {
    pthread_mutex_lock(&q->lock);
    if (reset) {
        q->turn++;
        ca_finish(q->speaker, true);
        reset_converter(q);
        pthread_cond_broadcast(&q->cond);
    }
    struct aq_node *n = q->head;
    q->head = q->tail = NULL;
    q->resetting++;
    pthread_mutex_unlock(&q->lock);
    while (n) {
        struct aq_node *next = n->next;
        if (n->buf && q->cb) q->cb(q->user_data, q, n->buf);
        free(n);
        n = next;
    }
    pthread_mutex_lock(&q->lock);
    q->resetting--;
    pthread_mutex_unlock(&q->lock);
}
/* Plays frames in pieces of 10 ms, until something else is asked for. */
static bool put_out(struct bitten_audio_queue *q, bool *output, const pa_sample_spec *ss, uint8_t *samples, uint32_t frames, uint32_t turn) {
    const uint32_t frame = q->played.mBytesPerFrame, piece = ss->rate / 100 ? ss->rate / 100 : 1;
    for (uint32_t at = 0, n; at < frames; at += n) {
        n = frames - at < piece ? frames - at : piece;
        pthread_mutex_lock(&q->lock);
        while (q->paused && !q->stopping && q->turn == turn) pthread_cond_wait(&q->cond, &q->lock);
        const bool on = !q->stopping && q->turn == turn;
        const float volume = ca_hal_mute ? 0 : q->volume * ca_duck_level();
        pthread_mutex_unlock(&q->lock);
        if (!on) break;
        ca_scale(samples + (size_t)at * frame, (size_t)n * ss->channels, ss->format, volume);
        const bool failed = *output && !ca_write(q->speaker, samples + (size_t)at * frame, (size_t)n * frame);
        if (failed) *output = false;
        if (!*output && !failed) usleep((useconds_t)(n * 1000000ull / ss->rate));
        pthread_mutex_lock(&q->lock);
        const bool stalled = failed && q->draining;
        if (!failed && q->turn == turn) q->frames += n;
        pthread_mutex_unlock(&q->lock);
        if (stalled) return false;
    }
    return true;
}
/* Plays what is queued until the queue is stopped. */
static void play(struct bitten_audio_queue *q) {
    const pa_sample_spec ss = ca_asbd_to_pa(&q->played);
    pthread_mutex_lock(&q->lock);
    bool output = false, opened = false;
    uint32_t turn = q->turn;
    for (;;) {
        if (turn != q->turn) {
            struct ca_stream *old = q->speaker;
            q->speaker = NULL;
            pthread_mutex_unlock(&q->lock);
            ca_close(old);
            pthread_mutex_lock(&q->lock);
            turn = q->turn;
            opened = output = false;
        }
        if (q->stopping) break;
        if (q->paused || (!q->head && !q->draining)) {
            pthread_cond_wait(&q->cond, &q->lock);
            continue;
        }
        struct aq_node *n = q->head;
        if (!n) break;
        if (!opened) {
            q->speaker = ca_stream_new();
            if (q->draining) ca_finish(q->speaker, false);
            pthread_mutex_unlock(&q->lock);
            output = ca_connect(q->speaker, PA_STREAM_PLAYBACK, "AudioQueue", &ss, 512);
            opened = true;
            pthread_mutex_lock(&q->lock);
            continue;
        }
        q->head = n->next;
        if (!q->head) q->tail = NULL;
        if (!n->buf) {
            reset_converter(q);
            free(n);
            continue;
        }
        uint32_t frames;
        int32_t error = 0;
        uint8_t *samples = render(q, n, &frames, &error);
        if (error) q->converter_error = (uint32_t)error;
        pthread_mutex_unlock(&q->lock);
        if (error) aq_changed(q, kAudioQueueProperty_ConverterError);
        const bool more = put_out(q, &output, &ss, samples, frames, turn);
        free(samples);
        if (q->cb) q->cb(q->user_data, q, n->buf);
        free(n);
        pthread_mutex_lock(&q->lock);
        if (!more) break;
    }
    struct ca_stream *speaker = q->speaker;
    const bool drain = output && !q->stopping;
    pthread_mutex_unlock(&q->lock);
    if (drain) ca_drain(speaker);
    pthread_mutex_lock(&q->lock);
    q->speaker = NULL;
    pthread_mutex_unlock(&q->lock);
    ca_close(speaker);
}
static void *audio_queue_thread(void *arg) {
    struct bitten_audio_queue *q = arg;
    for (bool again = true; again;) {
        play(q);
        give_back(q, false);
        /* Who stops it at once says so; the end of what was queued is told
         * here, while the queue cannot go away yet. */
        pthread_mutex_lock(&q->lock);
        const bool ended = q->draining && !q->stopping && q->running;
        if (ended) q->running = false;
        reset_converter(q);
        pthread_mutex_unlock(&q->lock);
        if (ended) aq_changed(q, kAudioQueueProperty_IsRunning);
        pthread_mutex_lock(&q->lock);
        const bool alone = q->thread_started, disposed = q->disposed; /* nobody waits for this thread */
        again = alone && !disposed && q->running; /* a callback started it once more */
        if (alone && !again) {
            q->thread_started = false;
            pthread_detach(pthread_self());
        }
        if (alone) q->stopping = q->draining = false;
        pthread_mutex_unlock(&q->lock);
        if (alone && disposed) free_queue(q);
    }
    return NULL;
}

static int32_t d_AudioQueueNewOutput(const AudioStreamBasicDescription *fmt, AudioQueueOutputCallback cb,
                                     void *user_data, void *rl, void *rl_mode, uint32_t flags, void **out_q) {
    (void)rl; (void)rl_mode; (void)flags;
    if (!fmt || !out_q) return -50;
    *out_q = NULL;
    struct bitten_audio_queue *q = calloc(1, sizeof *q);
    if (!q) return -108;
    int32_t status = choose_format(q, fmt);
    if (status) {
        free(q);
        return status;
    }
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

static int32_t d_AudioQueueAllocateBufferWithPacketDescriptions(void *aq, uint32_t bytes, uint32_t packets, AudioQueueBuffer **out_buf) {
    (void)aq;
    if (!out_buf) return -50;
    AudioQueueBuffer *b = calloc(1, sizeof *b);
    if (!b) return -108;
    b->mAudioData = calloc(1, bytes ? bytes : 1);
    b->mPacketDescriptions = packets ? calloc(packets, sizeof *b->mPacketDescriptions) : NULL;
    if (!b->mAudioData || (packets && !b->mPacketDescriptions)) {
        free(b->mAudioData);
        free(b);
        return -108;
    }
    b->mAudioDataBytesCapacity = bytes;
    b->mPacketDescriptionCapacity = packets;
    *out_buf = b;
    return 0;
}
DX_FN(AudioQueueAllocateBufferWithPacketDescriptions);
static int32_t d_AudioQueueAllocateBuffer(void *aq, uint32_t bytes, AudioQueueBuffer **out_buf) {
    return d_AudioQueueAllocateBufferWithPacketDescriptions(aq, bytes, 0, out_buf);
}
DX_FN(AudioQueueAllocateBuffer);

static int32_t d_AudioQueueFreeBuffer(void *aq, AudioQueueBuffer *buf) {
    (void)aq;
    if (buf) {
        free(buf->mAudioData);
        free(buf->mPacketDescriptions);
        free(buf);
    }
    return 0;
}
DX_FN(AudioQueueFreeBuffer);

static int32_t enqueue(struct bitten_audio_queue *q, struct aq_node *n) {
    pthread_mutex_lock(&q->lock);
    const bool refused = q->stopping || q->draining || q->resetting;
    if (!refused) {
        if (q->tail) q->tail->next = n;
        else q->head = n;
        q->tail = n;
        pthread_cond_signal(&q->cond);
    }
    pthread_mutex_unlock(&q->lock);
    if (refused) free(n);
    return refused ? kAudioQueueErr_EnqueueDuringReset : 0;
}
static int32_t d_AudioQueueEnqueueBufferWithParameters(void *aq, AudioQueueBuffer *buf, uint32_t count, const struct ca_packet *packets, uint32_t trim_start,
                                                       uint32_t trim_end, uint32_t parameters, const void *values, const AudioTimeStamp *start, AudioTimeStamp *starts) {
    (void)start;
    struct bitten_audio_queue *q = aq;
    if (!q || !buf || !buf->mAudioData) return -50;
    if (parameters && !values) return -50;
    if (!buf->mAudioDataByteSize) return kAudioQueueErr_BufferEmpty;
    if (buf->mPacketDescriptions && !packets) {
        packets = buf->mPacketDescriptions;
        count = buf->mPacketDescriptionCount;
    }
    if (q->format.mFormatID == kAudioFormatLinearPCM) count = 0; /* its packets are frames */
    else if (!packets || !count) return -50;
    for (uint32_t i = 0; i < count; i++)
        if (packets[i].start < 0 || packets[i].start > buf->mAudioDataByteSize || packets[i].bytes > buf->mAudioDataByteSize - packets[i].start) return -50;
    struct aq_node *n = calloc(1, sizeof *n + count * sizeof *n->packets);
    if (!n) return -108;
    n->buf = buf;
    n->trim_start = trim_start;
    n->trim_end = trim_end;
    n->count = count;
    if (count) memcpy(n->packets, packets, count * sizeof *packets);
    if (starts) memset(starts, 0, sizeof *starts); /* which has no valid time in it */
    return enqueue(q, n);
}
DX_FN(AudioQueueEnqueueBufferWithParameters);
static int32_t d_AudioQueueEnqueueBuffer(void *aq, AudioQueueBuffer *buf, uint32_t num_pkts, const void *pkts) {
    return d_AudioQueueEnqueueBufferWithParameters(aq, buf, num_pkts, pkts, 0, 0, 0, NULL, NULL, NULL);
}
DX_FN(AudioQueueEnqueueBuffer);

/* Waits for a thread that is on its way out, unless this is it. */
static void join(struct bitten_audio_queue *q) {
    pthread_mutex_lock(&q->lock);
    const bool mine = q->thread_started && !pthread_equal(q->thread, pthread_self());
    const pthread_t thread = q->thread;
    if (mine) {
        q->thread_started = false;
        if (q->paused) {
            q->paused = false;
            ca_pause(q->speaker, false);
            pthread_cond_signal(&q->cond);
        }
    }
    pthread_mutex_unlock(&q->lock);
    if (!mine) return;
    pthread_join(thread, NULL);
    pthread_mutex_lock(&q->lock);
    q->stopping = q->draining = false;
    pthread_mutex_unlock(&q->lock);
}
static int32_t d_AudioQueueStart(void *aq, const void *start_time) {
    (void)start_time;
    struct bitten_audio_queue *q = aq;
    if (!q) return -50;
    pthread_mutex_lock(&q->lock);
    const bool ending = q->draining && !q->paused;
    pthread_mutex_unlock(&q->lock);
    if (ending) join(q);
    pthread_mutex_lock(&q->lock);
    if (q->paused) ca_pause(q->speaker, false);
    q->paused = false;
    const bool started = !q->running;
    if (started) q->frames = 0;
    q->running = true;
    if (started) q->stopping = q->draining = false; /* in one of its own callbacks */
    if (!q->thread_started) q->thread_started = !pthread_create(&q->thread, NULL, audio_queue_thread, q);
    pthread_cond_signal(&q->cond);
    pthread_mutex_unlock(&q->lock);
    if (started) aq_changed(q, kAudioQueueProperty_IsRunning);
    return 0;
}
DX_FN(AudioQueueStart);

/* Buffers are decoded as they are played: what is there is ready. */
static int32_t d_AudioQueuePrime(void *aq, uint32_t frames, uint32_t *prepared) {
    (void)frames;
    struct bitten_audio_queue *q = aq;
    uint64_t all = 0;
    if (!q) return -50;
    pthread_mutex_lock(&q->lock);
    for (const struct aq_node *n = q->head; n; n = n->next)
        if (n->buf) all += n->count ? (uint64_t)n->count * q->format.mFramesPerPacket : n->buf->mAudioDataByteSize / (q->format.mBytesPerFrame ? q->format.mBytesPerFrame : 1);
    pthread_mutex_unlock(&q->lock);
    if (prepared) *prepared = all > UINT32_MAX ? UINT32_MAX : (uint32_t)all;
    return 0;
}
DX_FN(AudioQueuePrime);

static int32_t d_AudioQueuePause(void *aq) {
    struct bitten_audio_queue *q = aq;
    if (!q) return -50;
    pthread_mutex_lock(&q->lock);
    if (q->thread_started) {
        q->paused = true;
        ca_pause(q->speaker, true);
    }
    pthread_mutex_unlock(&q->lock);
    return 0;
}
DX_FN(AudioQueuePause);

static int32_t d_AudioQueueStop(void *aq, uint8_t immediate) {
    struct bitten_audio_queue *q = aq;
    if (!q) return 0;
    pthread_mutex_lock(&q->lock);
    const bool now = immediate || (q->paused && q->running);
    bool stopped = false;
    /* The thread says when it is done. Before the start there is nothing to
     * stop, and what is queued then is played later. */
    if (!now) q->draining = q->thread_started;
    else {
        stopped = q->running;
        if (q->thread_started) q->stopping = true;
        q->running = q->paused = false;
        q->turn++; /* a callback may start it once more, with a stream of its own */
    }
    ca_finish(q->speaker, now);
    pthread_cond_broadcast(&q->cond);
    pthread_mutex_unlock(&q->lock);
    if (now) {
        join(q);
        give_back(q, false);
    }
    if (stopped) aq_changed(q, kAudioQueueProperty_IsRunning);
    return 0;
}
DX_FN(AudioQueueStop);

static int32_t d_AudioQueueFlush(void *aq) {
    if (!aq) return -50;
    struct aq_node *n = calloc(1, sizeof *n);
    if (!n) return -108;
    enqueue(aq, n); /* refused, the queue is being flushed already */
    return 0;
}
DX_FN(AudioQueueFlush);
/* It runs on, with nothing to play. */
static int32_t d_AudioQueueReset(void *aq) {
    struct bitten_audio_queue *q = aq;
    if (!q) return -50;
    give_back(q, true);
    return 0;
}
DX_FN(AudioQueueReset);

/* Its callbacks are not called after this returns, so it waits for the rest of
 * what is queued, unless one of them asks. */
static int32_t d_AudioQueueDispose(void *aq, uint8_t immediate) {
    struct bitten_audio_queue *q = aq;
    if (!q) return 0;
    d_AudioQueueStop(q, immediate);
    join(q);
    pthread_mutex_lock(&q->lock);
    const bool later = q->disposed = q->thread_started;
    pthread_mutex_unlock(&q->lock);
    if (!later) {
        give_back(q, false);
        free_queue(q);
    }
    return 0;
}
DX_FN(AudioQueueDispose);

/* The frames given to the device since the start. */
static int32_t d_AudioQueueGetCurrentTime(void *aq, void *timeline, AudioTimeStamp *out, uint8_t *discontinuity) {
    struct bitten_audio_queue *q = aq;
    struct timespec now;
    if (!q) return -50;
    clock_gettime(CLOCK_MONOTONIC, &now);
    pthread_mutex_lock(&q->lock);
    const bool running = q->running;
    const uint64_t frames = q->frames;
    pthread_mutex_unlock(&q->lock);
    if (!running) return kAudioQueueErr_InvalidRunState;
    if (out) *out = (AudioTimeStamp){.mSampleTime = (double)frames, .mHostTime = (uint64_t)now.tv_sec * 1000000000u + (uint64_t)now.tv_nsec, .mRateScalar = 1, .mFlags = 1 | 2 | 4};
    if (discontinuity && timeline) *discontinuity = 0;
    return 0;
}
DX_FN(AudioQueueGetCurrentTime);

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
    case kAudioQueueProperty_IsRunning: case kAudioQueueProperty_EnableLevelMetering: case kAudioQueueProperty_ConverterError:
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
    case kAudioQueueProperty_ConverterError: *(uint32_t *)out = q->converter_error; break;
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
    if (property == kAudioQueueProperty_MagicCookie) {
        if (q->format.mFormatID == kAudioFormatLinearPCM) return kAudioQueueErr_InvalidProperty;
        pthread_mutex_lock(&q->lock);
        const int32_t status = CALL(AudioConverterSetProperty, (struct converter *, uint32_t, uint32_t, const void *))(q->converter, FOURCC('d', 'm', 'g', 'c'), size, value);
        pthread_mutex_unlock(&q->lock);
        return status;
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
