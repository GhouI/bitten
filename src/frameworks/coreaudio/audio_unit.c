/* AudioComponent and AudioUnit: output units play through PulseAudio, paced
 * in real time when there is no sound server. */
#define _GNU_SOURCE
#include <pthread.h>
#include <stdbool.h>
#include <string.h>
#include <unistd.h>

#include "coreaudio.h"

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
void *d_AudioComponentFindNext(void *after, const AudioComponentDescription *desc) { return (void *)(uintptr_t)next_component(after, desc); }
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

int32_t d_AudioComponentInstanceNew(void *comp, void **outInst) {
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

int32_t d_AudioComponentInstanceDispose(void *inst) {
    if (!inst) return 0;
    if (!unit_exists(inst)) return BadInstance;
    d_AudioOutputUnitStop(inst);
    pthread_mutex_lock(&units_lock);
    struct bitten_audio_unit **at = &units;
    while (*at && *at != inst) at = &(*at)->next;
    struct bitten_audio_unit *u = *at;
    const bool later = u && u->thread_started && pthread_equal(u->thread, pthread_self());
    if (u) {
        *at = u->next;
        u->disposed = later;
    }
    pthread_mutex_unlock(&units_lock);
    if (!u) return BadInstance;
    if (!later) free(inst);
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

/* The one parameter of an output unit, its volume. */
enum { VOLUME = 14, LINEAR_GAIN = 13, ParameterList = 3, ParameterInfo = 4 };
struct parameter_info {
    char name[52];
    const void *unit_name;
    uint32_t clump;
    const void *long_name;
    uint32_t unit;
    float least, most, initial;
    uint32_t flags; /* readable, writable */
};
static struct parameter_info volume_info = {"volume", NULL, 0, NULL, LINEAR_GAIN, 0, 1, 1, 3u << 30};
static uint32_t parameters[] = {VOLUME};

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
    case ParameterList: *writable = false; return parameters;
    case ParameterInfo: *writable = false; *size = sizeof volume_info; return element == VOLUME ? &volume_info : NULL;
    case 14: return &u->max_frames;
    case 2003: return element ? &u->input_enabled : &u->output_disabled; /* EnableIO; the output's is kept inverted */
    case 11: *writable = false; return &elements;
    case 12: *writable = false; *size = sizeof latency; return &latency;
    case 2000: return &u->device;
    case 2005: *size = sizeof u->input_cb; return &u->input_cb; /* called when there is something recorded */
    case ChannelLayout: *size = sizeof ca_stereo_layout; return (void *)(uintptr_t)&ca_stereo_layout; /* never written to */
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
        if (device != kBittenOutputDeviceID && !(device == kBittenInputDeviceID && ca_have_input())) return -50;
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
    return ca_hal_mute ? 0 : v * ca_duck_level();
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
/* With units_lock, which it gives up. A callback may dispose of the unit meanwhile. */
static void tell_running(struct bitten_audio_unit *u) {
    __typeof__(u->listeners) listeners;
    const uint32_t count = u->listener_count;
    memcpy(listeners, u->listeners, sizeof listeners);
    pthread_mutex_unlock(&units_lock);
    for (uint32_t i = 0; i < count; i++)
        if (listeners[i].property == IsRunning) listeners[i].call(listeners[i].context, u, IsRunning, 0, 0);
}

/* Hands over what was recorded for the input callback that is running. */
static int32_t give_recorded(struct bitten_audio_unit *u, uint32_t frames, AudioBufferList *data) {
    if (!u->recorded) return NoConnection;
    if (frames > u->recorded_frames) return -10874; /* too many frames */
    const pa_sample_spec ss = ca_asbd_to_pa(&u->input_format);
    const size_t sample = ca_pa_bytes_per_sample(ss.format), frame = sample * ss.channels;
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

void ca_scale(void *samples, size_t count, int format, float volume) {
    for (size_t i = 0; volume != 1 && i < count; i++) scale_sample((uint8_t *)samples + i * ca_pa_bytes_per_sample(format), format, volume);
}

static void run_unit(struct bitten_audio_unit *u) {
    pa_sample_spec ss = ca_asbd_to_pa(&u->format);
    const bool plays = !u->output_disabled, records = u->input_enabled && ca_have_input();
    const uint32_t frames = u->max_frames && u->max_frames < 512 ? u->max_frames : 512; /* no more than was agreed */
    const uint32_t ch = ss.channels;
    const size_t bps = ca_pa_bytes_per_sample(ss.format);
    const bool planar = (u->format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0;
    const uint32_t nbufs = planar ? ch : 1;
    const size_t per_buf_bytes = (size_t)frames * (planar ? 1 : ch) * bps;
    const size_t out_bytes = (size_t)frames * ch * bps;

    AudioBufferList *abl = calloc(1, sizeof(AudioBufferList) + (nbufs > 1 ? (nbufs - 1) * sizeof(AudioBuffer) : 0));
    uint8_t *raw = calloc(nbufs, per_buf_bytes);
    uint8_t *interleaved = planar ? calloc(1, out_bytes) : NULL;
    const pa_sample_spec in = ca_asbd_to_pa(&u->input_format);
    const size_t in_bytes = (size_t)frames * in.channels * ca_pa_bytes_per_sample(in.format);
    u->recorded_frames = frames;
    u->recorded = records ? calloc(2, in_bytes) : NULL;
    if (!abl || !raw || (planar && !interleaved) || (records && !u->recorded)) {
        free(abl); free(raw); free(interleaved); free(u->recorded);
        u->recorded = NULL;
        return;
    }

    struct ca_stream *speaker = plays ? ca_stream_new() : NULL;
    struct ca_stream *microphone = records ? ca_stream_new() : NULL;
    pthread_mutex_lock(&units_lock);
    u->speaker = speaker;
    u->microphone = microphone;
    pthread_mutex_unlock(&units_lock);
    bool output = u->running && ca_connect(speaker, PA_STREAM_PLAYBACK, "AudioUnit", &ss, frames);
    bool input = u->running && ca_connect(microphone, PA_STREAM_RECORD, "AudioUnit input", &in, frames);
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
        if (input && !ca_read(microphone, u->recorded, in_bytes)) {
            input = false;
            memset(u->recorded, 0, in_bytes); /* silence from here on */
        }
        if (!u->running) break;
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        AudioTimeStamp ts = {.mSampleTime = sample_time, .mRateScalar = 1, .mFlags = 1 | 2 | 4, /* sample time, host time, rate */
                             .mHostTime = (uint64_t)now.tv_sec * 1000000000u + (uint64_t)now.tv_nsec};
        if (records && u->input_cb.inputProc) {
            AudioTimeStamp then = ts; /* when its first frame came in */
            then.mHostTime -= (uint64_t)(frames * 1e9 / in.rate);
            u->input_cb.inputProc(u->input_cb.inputProcRefCon, &flags, &then, 1, frames, NULL);
            if (!u->running) break;
        }
        if (plays && u->render_cb.inputProc) {
            u->render_cb.inputProc(u->render_cb.inputProcRefCon, &flags, &ts, 0, frames, abl);
            if (!u->running) ca_finish(speaker, false);
        }
        sample_time += frames;
        if (!plays) {
            if (!input) usleep(chunk_us);
            continue;
        }
        ca_scale(raw, nbufs * per_buf_bytes / bps, ss.format, unit_volume(u));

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

        if (output) output = ca_write(speaker, write_ptr, out_bytes);
        else usleep(chunk_us);
    }

    if (output) ca_drain(speaker);
    pthread_mutex_lock(&units_lock);
    u->speaker = u->microphone = NULL;
    pthread_mutex_unlock(&units_lock);
    ca_close(speaker);
    ca_close(microphone);
    free(abl);
    free(raw);
    free(interleaved);
    free(u->recorded);
    u->recorded = NULL;
}
static void *audio_unit_thread(void *arg) {
    struct bitten_audio_unit *u = arg;
    run_unit(u);
    pthread_mutex_lock(&units_lock);
    const bool disposed = u->disposed;
    if (u->thread_started) {
        u->thread_started = false;
        u->running = false;
        pthread_detach(pthread_self());
    }
    pthread_mutex_unlock(&units_lock);
    if (disposed) free(u);
    return NULL;
}

static void join_unit(struct bitten_audio_unit *u) {
    if (!u->thread_started || pthread_equal(u->thread, pthread_self())) return;
    pthread_t thread = u->thread;
    u->thread_started = false;
    pthread_mutex_unlock(&units_lock);
    pthread_join(thread, NULL);
    pthread_mutex_lock(&units_lock);
}

int32_t d_AudioOutputUnitStart(void *inst) {
    struct bitten_audio_unit *u = inst;
    if (!u) return -50;
    pthread_mutex_lock(&units_lock);
    if (u->running) {
        pthread_mutex_unlock(&units_lock);
        return 0;
    }
    join_unit(u);
    u->running = true;
    if (!u->thread_started && pthread_create(&u->thread, NULL, audio_unit_thread, u) != 0) {
        u->running = false;
        pthread_mutex_unlock(&units_lock);
        return -108;
    }
    u->thread_started = true;
    tell_running(u);
    return 0;
}
DX_FN(AudioOutputUnitStart);

int32_t d_AudioOutputUnitStop(void *inst) {
    struct bitten_audio_unit *u = inst;
    if (!u) return 0;
    if (!unit_exists(u)) return BadInstance;
    pthread_mutex_lock(&units_lock);
    const bool was = u->running;
    u->running = false;
    if (u->thread_started && !pthread_equal(u->thread, pthread_self())) { /* its own callback may start it once more */
        ca_finish(u->speaker, false);
        ca_finish(u->microphone, true);
    }
    join_unit(u);
    if (was) tell_running(u);
    else pthread_mutex_unlock(&units_lock);
    return 0;
}
DX_FN(AudioOutputUnitStop);
