/* AudioConverter between linear PCM formats: sample type and size, byte
 * order, interleaving, channel count and sample rate. Everything passes
 * through 32-bit float; rates change by linear interpolation. Compressed
 * formats are refused when the converter is made. Host-time helpers are
 * here too. */
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"

typedef int32_t OSStatus;
#define CODE(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))
enum {
    noErr = 0, paramErr = -50, memFullErr = -108,
    FormatNotSupported = CODE('f', 'm', 't', '?'), PropertyNotSupported = CODE('p', 'r', 'o', 'p'), BadPropertySize = CODE('!', 's', 'i', 'z'),
    IsFloat = 1, IsBigEndian = 2, IsSigned = 4, IsPacked = 8, IsAlignedHigh = 16, IsPlanar = 32,
    MAX_CHANNELS = 64,
};
struct format { double rate; uint32_t id, flags, packet_bytes, packet_frames, frame_bytes, channels, bits, reserved; };
struct buffer { uint32_t channels, bytes; void *data; };
struct buffer_list { uint32_t count; struct buffer buffer[1]; };
struct converter;
typedef OSStatus (*input_proc)(struct converter *, uint32_t *packets, struct buffer_list *data, void **descriptions, void *context);
struct converter {
    struct format in, out;
    double at;           /* where the next output frame falls, in input frames from held[0] */
    float *held;         /* input frames not yet used, interleaved, in the input's channels */
    size_t frames, room;
    int32_t map[MAX_CHANNELS];
    bool mapped;
};

static bool pcm(const struct format *f) {
    uint32_t wide = f->flags & IsPlanar ? 1 : f->channels;
    if (f->id != CODE('l', 'p', 'c', 'm') || !f->channels || f->channels > MAX_CHANNELS || f->frame_bytes % wide) return false;
    uint32_t size = f->frame_bytes / wide;
    return f->flags & IsFloat ? (f->bits == 32 && size == 4) || (f->bits == 64 && size == 8)
                              : f->bits >= 8 && f->bits <= 32 && size >= (f->bits + 7) / 8 && size <= 4;
}
static uint32_t sample_size(const struct format *f) { return f->frame_bytes / (f->flags & IsPlanar ? 1 : f->channels); }

static float get(const uint8_t *p, const struct format *f, uint32_t size) {
    uint64_t v = 0;
    for (uint32_t i = 0; i < size; i++) v |= (uint64_t)p[f->flags & IsBigEndian ? size - 1 - i : i] << 8 * i;
    if (f->flags & IsFloat) {
        if (size == 8) { double d; memcpy(&d, &v, 8); return (float)d; }
        uint32_t w = (uint32_t)v;
        float r;
        memcpy(&r, &w, 4);
        return r;
    }
    /* Move the sample to the top of 32 bits. */
    uint32_t w = (uint32_t)v << (f->flags & IsAlignedHigh ? 32 - 8 * size : 32 - f->bits);
    if (!(f->flags & IsSigned)) w ^= 0x80000000u;
    return (float)((double)(int32_t)w / 2147483648.0);
}
static void put(uint8_t *p, const struct format *f, uint32_t size, float s) {
    uint64_t v = 0;
    if (f->flags & IsFloat && size == 8) {
        double d = s;
        memcpy(&v, &d, 8);
    } else if (f->flags & IsFloat) {
        memcpy(&v, &s, 4);
    } else {
        double top = ldexp(1, (int)f->bits - 1), scaled = isnan(s) ? 0 : rint(s * top);
        int64_t n = scaled >= top ? (int64_t)top - 1 : scaled < -top ? -(int64_t)top : (int64_t)scaled;
        uint32_t w = (uint32_t)n << (32 - f->bits);
        if (!(f->flags & IsSigned)) w ^= 0x80000000u;
        if (f->flags & IsAlignedHigh) v = w >> (32 - 8 * size);
        else v = f->flags & IsSigned ? (uint32_t)((int32_t)w >> (32 - f->bits)) : w >> (32 - f->bits);
    }
    for (uint32_t i = 0; i < size; i++) p[f->flags & IsBigEndian ? size - 1 - i : i] = (uint8_t)(v >> 8 * i);
}
static uint8_t *place(const struct buffer_list *l, const struct format *f, uint32_t size, size_t frame, uint32_t channel) {
    if (f->flags & IsPlanar) return channel < l->count && l->buffer[channel].data ? (uint8_t *)l->buffer[channel].data + frame * size : NULL;
    return l->buffer[0].data ? (uint8_t *)l->buffer[0].data + (frame * f->channels + channel) * size : NULL;
}

static OSStatus d_AudioConverterNew(const struct format *in, const struct format *out, struct converter **made) {
    if (!in || !out || !made) return paramErr;
    *made = NULL;
    if (!pcm(in) || !pcm(out) || !(in->rate > 0) || !(out->rate > 0)) return FormatNotSupported;
    struct converter *c = calloc(1, sizeof *c);
    if (!c) return memFullErr;
    c->in = *in;
    c->out = *out;
    *made = c;
    return noErr;
}
DX_FN(AudioConverterNew);
static OSStatus d_AudioConverterDispose(struct converter *c) {
    if (!c) return paramErr;
    free(c->held);
    free(c);
    return noErr;
}
DX_FN(AudioConverterDispose);
static OSStatus d_AudioConverterReset(struct converter *c) {
    if (!c) return paramErr;
    c->at = 0;
    c->frames = 0;
    return noErr;
}
DX_FN(AudioConverterReset);

static bool hold(struct converter *c, const struct buffer_list *l, size_t frames) {
    size_t need = c->frames + frames;
    if (need > c->room) {
        float *more = realloc(c->held, need * c->in.channels * sizeof *more);
        if (!more) return false;
        c->held = more;
        c->room = need;
    }
    uint32_t size = sample_size(&c->in);
    for (size_t f = 0; f < frames; f++)
        for (uint32_t ch = 0; ch < c->in.channels; ch++) {
            const uint8_t *p = place(l, &c->in, size, f, ch);
            c->held[(c->frames + f) * c->in.channels + ch] = p ? get(p, &c->in, size) : 0;
        }
    c->frames = need;
    return true;
}
/* Input channel for an output channel; -1 is silence. Mono feeds every output. */
static int32_t source_of(const struct converter *c, uint32_t channel) {
    if (c->mapped) return c->map[channel] < (int32_t)c->in.channels ? c->map[channel] : -1;
    return c->in.channels == 1 ? 0 : channel < c->in.channels ? (int32_t)channel : -1;
}
static void produce(struct converter *c, struct buffer_list *l, size_t frame, double at) {
    size_t i = (size_t)at;
    float t = (float)(at - (double)i);
    const float *a = c->held + i * c->in.channels, *b = i + 1 < c->frames ? a + c->in.channels : a;
    uint32_t size = sample_size(&c->out);
    for (uint32_t ch = 0; ch < c->out.channels; ch++) {
        uint8_t *p = place(l, &c->out, size, frame, ch);
        int32_t from = source_of(c, ch);
        if (p) put(p, &c->out, size, from < 0 ? 0 : t == 0 ? a[from] : a[from] + (b[from] - a[from]) * t);
    }
}
static void drop_used(struct converter *c) {
    size_t used = (size_t)c->at < c->frames ? (size_t)c->at : c->frames;
    memmove(c->held, c->held + used * c->in.channels, (c->frames - used) * c->in.channels * sizeof *c->held);
    c->frames -= used;
    c->at -= (double)used;
}
static size_t capacity(const struct buffer_list *l, const struct format *f) {
    size_t least = SIZE_MAX;
    uint32_t n = f->flags & IsPlanar ? f->channels : 1;
    if (l->count < n) return 0;
    for (uint32_t i = 0; i < n; i++)
        if (l->buffer[i].bytes / f->frame_bytes < least) least = l->buffer[i].bytes / f->frame_bytes;
    return least;
}
static void set_sizes(struct buffer_list *l, const struct format *f, size_t frames) {
    for (uint32_t i = 0; i < l->count; i++) l->buffer[i].bytes = (uint32_t)(frames * f->frame_bytes);
}

static OSStatus d_AudioConverterFillComplexBuffer(struct converter *c, input_proc more, void *context, uint32_t *packets, struct buffer_list *l,
                                                  void *descriptions) {
    (void)descriptions; /* PCM packets are all one size */
    if (!c || !more || !packets || !l) return paramErr;
    size_t want = *packets, room = capacity(l, &c->out), done = 0;
    if (want > room) want = room;
    double step = c->in.rate / c->out.rate;
    OSStatus status = noErr;
    bool ended = false;
    struct buffer_list *in = calloc(1, sizeof *in + MAX_CHANNELS * sizeof(struct buffer));
    if (!in) return memFullErr;
    while (done < want) {
        /* A frame between two input frames needs both, until the input ends. */
        bool between = c->at != floor(c->at);
        if ((size_t)c->at + (between && !ended) < c->frames) {
            produce(c, l, done++, c->at);
            c->at += step;
            continue;
        }
        if (ended) break;
        drop_used(c);
        in->count = c->in.flags & IsPlanar ? c->in.channels : 1;
        for (uint32_t i = 0; i < in->count; i++) in->buffer[i] = (struct buffer){c->in.flags & IsPlanar ? 1 : c->in.channels, 0, NULL};
        double ask = ceil(c->at + (double)(want - done) * step - (double)c->frames);
        uint32_t got = ask < 1 ? 1 : ask > 65536 ? 65536 : (uint32_t)ask;
        status = more(c, &got, in, NULL, context);
        size_t given = capacity(in, &c->in);
        if (got > given) got = (uint32_t)given;
        if (got && !hold(c, in, got)) status = memFullErr;
        if (status || !got) ended = true;
    }
    free(in);
    drop_used(c);
    *packets = (uint32_t)done;
    set_sizes(l, &c->out, done);
    return status;
}
DX_FN(AudioConverterFillComplexBuffer);

struct one_shot { const void *bytes; uint32_t size, frame; bool given; };
static OSStatus give_once(struct converter *c, uint32_t *packets, struct buffer_list *l, void **descriptions, void *context) {
    struct one_shot *once = context;
    (void)c; (void)descriptions;
    *packets = once->given ? 0 : once->size / once->frame;
    l->buffer[0].data = (void *)(uintptr_t)once->bytes;
    l->buffer[0].bytes = once->given ? 0 : once->size;
    once->given = true;
    return noErr;
}
static OSStatus d_AudioConverterConvertBuffer(struct converter *c, uint32_t in_size, const void *in, uint32_t *out_size, void *out) {
    if (!c || !in || !out_size || !out || (c->in.flags | c->out.flags) & IsPlanar) return paramErr;
    struct one_shot once = {in, in_size, c->in.frame_bytes, false};
    struct buffer_list l = {1, {{c->out.channels, *out_size, out}}};
    uint32_t frames = *out_size / c->out.frame_bytes;
    OSStatus status = d_AudioConverterFillComplexBuffer(c, give_once, &once, &frames, &l, NULL);
    *out_size = frames * c->out.frame_bytes;
    return status;
}
DX_FN(AudioConverterConvertBuffer);

static OSStatus d_AudioConverterSetProperty(struct converter *c, uint32_t property, uint32_t size, const void *data) {
    if (!c || !data) return paramErr;
    switch (property) {
    case CODE('c', 'h', 'm', 'p'): /* channel map */
        if (size != c->out.channels * sizeof *c->map) return BadPropertySize;
        memcpy(c->map, data, size);
        c->mapped = true;
        return noErr;
    case CODE('s', 'r', 'c', 'q'): case CODE('s', 'r', 'c', 'a'): case CODE('p', 'r', 'i', 'm'): case CODE('p', 'r', 'm', 'm'):
    case CODE('d', 'i', 't', 'h'): case CODE('i', 'c', 'l', ' '): case CODE('o', 'c', 'l', ' '):
        return noErr; /* quality, priming, dither and layouts: hints this converter has one answer for */
    }
    return PropertyNotSupported;
}
DX_FN(AudioConverterSetProperty);
static OSStatus d_AudioConverterGetProperty(struct converter *c, uint32_t property, uint32_t *size, void *data) {
    if (!c || !size || !data) return paramErr;
    const void *from = NULL;
    uint32_t n = 4, v = 0;
    switch (property) {
    case CODE('a', 'c', 'i', 'd'): from = &c->in; n = sizeof c->in; break;
    case CODE('a', 'c', 'o', 'd'): from = &c->out; n = sizeof c->out; break;
    case CODE('m', 'i', 'b', 's'): v = c->in.frame_bytes; from = &v; break;
    case CODE('m', 'o', 'b', 's'): v = c->out.frame_bytes; from = &v; break;
    case CODE('x', 'o', 'p', 's'): v = c->out.frame_bytes; from = &v; break;
    case CODE('c', 'o', 'b', 's'): { /* output bytes for this many input bytes */
        if (*size < 4) return BadPropertySize;
        memcpy(&v, data, 4);
        v = (uint32_t)ceil(v / c->in.frame_bytes * c->out.rate / c->in.rate) * c->out.frame_bytes;
        from = &v;
        break;
    }
    default: return PropertyNotSupported;
    }
    if (*size < n) return BadPropertySize;
    memcpy(data, from, n);
    *size = n;
    return noErr;
}
DX_FN(AudioConverterGetProperty);

/* ---- host time: nanoseconds, as on every Intel Mac ---- */

static uint64_t d_AudioGetCurrentHostTime(void) {
    static uint64_t (*now)(void);
    if (!now) now = (uint64_t (*)(void))dx_registry_lookup("_mach_absolute_time");
    return now();
}
DX_FN(AudioGetCurrentHostTime);
static double d_AudioGetHostClockFrequency(void) { return 1e9; }
DX_FN(AudioGetHostClockFrequency);
static uint32_t d_AudioGetHostClockMinimumTimeDelta(void) { return 1; }
DX_FN(AudioGetHostClockMinimumTimeDelta);
static uint64_t same_time(uint64_t t) { return t; }
DX_EXPORT("_AudioConvertHostTimeToNanos", same_time);
DX_EXPORT("_AudioConvertNanosToHostTime", same_time);
