/* AudioConverter between linear PCM formats: sample type and size, byte
 * order, interleaving, channel count and sample rate. Everything passes
 * through 64-bit float, which every sample fits; rates change by linear
 * interpolation, or through a filter if the program asks for quality. PCM also
 * becomes AAC-LC (aac.c), and AAC-LC (aac_decode.c) and MPEG audio Layer III
 * (mp3_decode.c) become PCM; other
 * compressed formats are refused when the converter is made. Host-time
 * helpers are here too. */
#include <math.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "aac.h"
#include "audio_file.h"
#include "coreaudio.h"
#include "dx.h"
#include "mp3.h"

typedef int32_t OSStatus;
#define CODE(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))
enum {
    noErr = 0, paramErr = -50, memFullErr = -108,
    FormatNotSupported = CODE('f', 'm', 't', '?'), NeedsDescriptions = CODE('!', 'p', 'k', 'd'), BadData = CODE('b', 'a', 'd', 'a'), PropertyNotSupported = CODE('p', 'r', 'o', 'p'), OutputTooSmall = CODE('o', 't', 's', 'z'), BadPropertySize = CODE('!', 's', 'i', 'z'),
    IsFloat = 1, IsBigEndian = 2, IsSigned = 4, IsPacked = 8, IsAlignedHigh = 16, IsPlanar = 32,
    MAX_CHANNELS = 64, LARGEST_LAYOUT = 12 + 8 * 20,
};
struct format { double rate; uint32_t id, flags, packet_bytes, packet_frames, frame_bytes, channels, bits, reserved; };
struct buffer { uint32_t channels, bytes; void *data; };
struct buffer_list { uint32_t count; struct buffer buffer[1]; };
struct converter;
struct packet { int64_t start; uint32_t frames, bytes; };
typedef OSStatus (*input_proc)(struct converter *, uint32_t *packets, struct buffer_list *data, struct packet **descriptions, void *context);
struct converter {
    struct format in, out;
    double at;           /* where the next output frame falls, in input frames from held[0] */
    double *held;        /* input frames not yet used, interleaved, in the input's channels */
    size_t frames, room;
    double cut;          /* where the filter for the rate ends, of the input's band; 0 without one */
    size_t reach;        /* input frames on either side that it needs */
    uint32_t phases;     /* places between two input frames that output frames fall on, if they are few */
    double *weights;     /* of 2 * reach input frames for each of them, and for one that is none of them */
    size_t skip;         /* of the input frames still to come, not to be used */
    int32_t map[MAX_CHANNELS];
    bool mapped;
    struct converter *outer; /* the converter to AAC this one feeds, which the app knows */
    struct encoder *encoder;
    struct aac_decoder *aac; /* for input that is AAC, */
    struct mp3_decoder *mp3; /* or Layer III */
    uint8_t layout[LARGEST_LAYOUT]; /* of a decoder's output, if it was told one */
    uint32_t layout_size;
};
/* What a converter to AAC has besides: its input goes through a converter to
 * interleaved float first. */
struct encoder {
    struct aac *aac;
    struct converter *pcm;
    uint32_t bit_rate;
    uint64_t taken, sent;    /* frames in, packets out */
    size_t waiting;
    bool ended;
    float frames[];
};

static bool decodes(const struct converter *c) { return c->aac || c->mp3; }
static bool pcm(const struct format *f) {
    uint32_t wide = f->flags & IsPlanar ? 1 : f->channels;
    if (f->id != CODE('l', 'p', 'c', 'm') || !f->channels || f->channels > MAX_CHANNELS || f->frame_bytes % wide) return false;
    uint32_t size = f->frame_bytes / wide;
    return f->flags & IsFloat ? (f->bits == 32 && size == 4) || (f->bits == 64 && size == 8)
                              : f->bits >= 8 && f->bits <= 32 && size >= (f->bits + 7) / 8 && size <= 4;
}
static uint32_t sample_size(const struct format *f) { return f->frame_bytes / (f->flags & IsPlanar ? 1 : f->channels); }

static double get(const uint8_t *p, const struct format *f, uint32_t size) {
    uint64_t v = 0;
    for (uint32_t i = 0; i < size; i++) v |= (uint64_t)p[f->flags & IsBigEndian ? size - 1 - i : i] << 8 * i;
    if (f->flags & IsFloat) {
        if (size == 8) { double d; memcpy(&d, &v, 8); return d; }
        uint32_t w = (uint32_t)v;
        float r;
        memcpy(&r, &w, 4);
        return r;
    }
    /* Move the sample to the top of 32 bits. */
    uint32_t w = (uint32_t)v << (f->flags & IsAlignedHigh ? 32 - 8 * size : 32 - f->bits);
    if (!(f->flags & IsSigned)) w ^= 0x80000000u;
    return (int32_t)w / 2147483648.0;
}
static void put(uint8_t *p, const struct format *f, uint32_t size, double s) {
    uint64_t v = 0;
    if (f->flags & IsFloat && size == 8) {
        memcpy(&v, &s, 8);
    } else if (f->flags & IsFloat) {
        const float r = (float)s;
        memcpy(&v, &r, 4);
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

static OSStatus d_AudioConverterDispose(struct converter *c);
static OSStatus d_AudioConverterNew(const struct format *in, const struct format *out, struct converter **made);
static uint32_t packet_bytes(const struct converter *c) { return AAC_PACKET_PER_CHANNEL * c->out.channels; }
static OSStatus new_encoder(const struct format *in, const struct format *out, struct converter **made) {
    if (!pcm(in) || !(in->rate > 0)) return FormatNotSupported;
    uint32_t channels = out->channels ? out->channels : in->channels;
    double rate = out->rate > 0 ? out->rate : in->rate;
    uint32_t bit_rate = 64000 * channels;
    struct aac *aac = aac_new(rate, channels, bit_rate);
    if (!aac) return FormatNotSupported;
    struct converter *c = calloc(1, sizeof *c);
    struct encoder *e = calloc(1, sizeof *e + AAC_FRAMES * channels * sizeof(float));
    if (!c || !e) {
        aac_free(aac);
        free(c);
        free(e);
        return memFullErr;
    }
    c->in = *in;
    c->out = (struct format){rate, out->id, 0, 0, AAC_FRAMES, 0, channels, 0, 0};
    c->encoder = e;
    e->aac = aac;
    e->bit_rate = bit_rate;
    struct format samples = {rate, CODE('l', 'p', 'c', 'm'), IsFloat | IsPacked, 4 * channels, 1, 4 * channels, channels, 32, 0};
    OSStatus status = d_AudioConverterNew(in, &samples, &e->pcm);
    if (status) {
        d_AudioConverterDispose(c);
        return status;
    }
    e->pcm->outer = c;
    *made = c;
    return noErr;
}
static OSStatus d_AudioConverterNew(const struct format *in, const struct format *out, struct converter **made) {
    if (!in || !out || !made) return paramErr;
    *made = NULL;
    if (out->id == CODE('a', 'a', 'c', ' ')) return new_encoder(in, out, made);
    const bool aac = in->id == CODE('a', 'a', 'c', ' '), mp3 = in->id == CODE('.', 'm', 'p', '3');
    if ((!aac && !mp3 && !pcm(in)) || !pcm(out) || !(in->rate > 0) || !(out->rate > 0)) return FormatNotSupported;
    struct converter *c = calloc(1, sizeof *c);
    if (!c) return memFullErr;
    if (aac) c->aac = aac_decoder_new(in->rate, in->channels);
    if (mp3) c->mp3 = mp3_decoder_new(in->rate, in->channels);
    if ((aac || mp3) && !decodes(c)) {
        free(c);
        return FormatNotSupported;
    }
    c->in = decodes(c) ? (struct format){in->rate, in->id, 0, 0, mp3 ? mp3_frames(in->rate) : AAC_FRAMES, 0, in->channels, 0, 0} : *in;
    c->out = *out;
    *made = c;
    return noErr;
}
DX_FN(AudioConverterNew);
static OSStatus d_AudioConverterDispose(struct converter *c) {
    if (!c) return paramErr;
    if (c->encoder) {
        d_AudioConverterDispose(c->encoder->pcm);
        aac_free(c->encoder->aac);
        free(c->encoder);
    }
    aac_decoder_free(c->aac);
    mp3_decoder_free(c->mp3);
    free(c->held);
    free(c->weights);
    free(c);
    return noErr;
}
DX_FN(AudioConverterDispose);
static OSStatus d_AudioConverterReset(struct converter *c) {
    if (!c) return paramErr;
    c->at = 0;
    c->frames = c->skip = 0;
    if (c->aac) aac_decoder_reset(c->aac);
    if (c->mp3) mp3_decoder_reset(c->mp3);
    if (c->encoder) {
        struct encoder *e = c->encoder;
        d_AudioConverterReset(e->pcm);
        aac_reset(e->aac);
        e->taken = e->sent = 0;
        e->waiting = 0;
        e->ended = false;
    }
    return noErr;
}
DX_FN(AudioConverterReset);

/* The filter: a sinc under a Kaiser window, which lets through what is below
 * 91% of the narrower band and leaves less than -100 dB of what is above it. */
enum { ZEROS = 64, STEPS = 1024 }; /* on each side, and values from one to the next */
static double filter[ZEROS * STEPS + 2];
static double bessel(double x) {
    double sum = 1, term = 1;
    for (int k = 1; term > sum * 1e-17; k++) sum += term *= x * x / (4.0 * k * k);
    return sum;
}
static void make_filter(void) {
    const double beta = 10;
    for (int i = 0; i < ZEROS * STEPS; i++) {
        const double x = (double)i / STEPS, off = x / ZEROS;
        filter[i] = (i ? sin(M_PI * x) / (M_PI * x) : 1) * bessel(beta * sqrt(1 - off * off)) / bessel(beta);
    }
}
/* What the input frames count for in a frame that is `part` of the way to the next. */
static void weigh(const struct converter *c, double part, double *weights) {
    double all = 0;
    for (size_t k = 0; k < 2 * c->reach; k++) {
        const double x = fabs(part + (double)c->reach - 1 - (double)k) * c->cut * STEPS;
        const size_t n = (size_t)x;
        weights[k] = n < ZEROS * STEPS ? filter[n] + (filter[n + 1] - filter[n]) * (x - (double)n) : 0;
        all += weights[k];
    }
    for (size_t k = 0; k < 2 * c->reach; k++) weights[k] /= all;
}
static bool set_quality(struct converter *c, bool good) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    enum { MOST_PHASES = 640 };
    c->cut = 0;
    c->reach = c->phases = 0;
    free(c->weights);
    c->weights = NULL;
    if (!good || c->in.rate == c->out.rate) return true;
    pthread_once(&once, make_filter);
    const double cut = 0.955 * (c->out.rate < c->in.rate ? c->out.rate / c->in.rate : 1);
    c->reach = (size_t)ceil(ZEROS / cut);
    for (uint32_t n = 1; n <= MOST_PHASES && !c->phases; n++)
        if (fmod(n * c->in.rate, c->out.rate) == 0) c->phases = n;
    if (!(c->weights = malloc((c->phases + 1) * 2 * c->reach * sizeof *c->weights))) {
        c->reach = 0;
        return false;
    }
    c->cut = cut;
    for (uint32_t n = 0; n < c->phases; n++) weigh(c, (double)n / c->phases, c->weights + n * 2 * c->reach);
    return true;
}
static bool make_room(struct converter *c, size_t frames) {
    size_t need = c->frames + frames;
    if (need > c->room) {
        double *more = realloc(c->held, need * c->in.channels * sizeof *more);
        if (!more) return false;
        c->held = more;
        c->room = need;
    }
    return true;
}
/* Packets, decoded at once: their memory is only lent. */
static OSStatus decode(struct converter *c, const struct buffer_list *l, uint32_t packets, const struct packet *descriptions) {
    const uint8_t *data = l->buffer[0].data;
    const uint32_t bytes = l->buffer[0].bytes, frames = c->in.packet_frames;
    if (!data) return paramErr;
    if (!descriptions && packets > 1) return NeedsDescriptions;
    if (!make_room(c, (size_t)packets * frames)) return memFullErr;
    for (uint32_t i = 0; i < packets; i++) {
        struct packet p = descriptions ? descriptions[i] : (struct packet){0, 0, bytes};
        if (p.start < 0 || p.start > bytes || p.bytes > bytes - p.start) return paramErr;
        double *to = c->held + c->frames * c->in.channels;
        float *floats = (float *)to; /* which grow where they are, the last one first */
        if (!(c->aac ? aac_decode(c->aac, data + p.start, p.bytes, floats) : mp3_decode(c->mp3, data + p.start, p.bytes, floats))) return BadData;
        for (size_t s = (size_t)frames * c->in.channels; s--;) to[s] = floats[s];
        c->frames += frames;
    }
    return noErr;
}
static bool hold(struct converter *c, const struct buffer_list *l, size_t frames) {
    if (!make_room(c, frames)) return false;
    uint32_t size = sample_size(&c->in);
    for (size_t f = 0; f < frames; f++)
        for (uint32_t ch = 0; ch < c->in.channels; ch++) {
            const uint8_t *p = place(l, &c->in, size, f, ch);
            c->held[(c->frames + f) * c->in.channels + ch] = p ? get(p, &c->in, size) : 0;
        }
    c->frames += frames;
    return true;
}
/* Input channel for an output channel; -1 is silence. Mono feeds every output. */
static int32_t source_of(const struct converter *c, uint32_t channel) {
    if (c->mapped) return c->map[channel] < (int32_t)c->in.channels ? c->map[channel] : -1;
    return c->in.channels == 1 ? 0 : channel < c->in.channels ? (int32_t)channel : -1;
}
static void produce(struct converter *c, struct buffer_list *l, size_t frame, double at) {
    size_t i = (size_t)at;
    const double t = at - (double)i;
    const double *a = c->held + i * c->in.channels, *b = i + 1 < c->frames ? a + c->in.channels : a;
    uint32_t size = sample_size(&c->out);
    for (uint32_t ch = 0; ch < c->out.channels; ch++) {
        uint8_t *p = place(l, &c->out, size, frame, ch);
        int32_t from = source_of(c, ch);
        if (p) put(p, &c->out, size, from < 0 ? 0 : t == 0 ? a[from] : a[from] + (b[from] - a[from]) * t);
    }
}
/* The same through the filter. Before the first frame and after the last there is silence.
 * What rounding has added to the place over the frames before is taken away again. */
static void produce_filtered(struct converter *c, struct buffer_list *l, size_t frame) {
    const double at = c->at;
    size_t i = (size_t)at;
    const uint32_t size = sample_size(&c->out), channels = c->in.channels;
    const double part = at - (double)i, near = rint(part * c->phases);
    double sums[MAX_CHANNELS], *weights = c->weights + c->phases * 2 * c->reach;
    if (c->phases && fabs(part * c->phases - near) < 1e-6) {
        i += near == c->phases;
        weights = c->weights + (near == c->phases ? 0 : (size_t)near) * 2 * c->reach;
        c->at = (double)(size_t)at + near / c->phases;
    } else weigh(c, part, weights);
    const size_t first = i + 1 < c->reach ? c->reach - 1 - i : 0, last = c->frames + c->reach - 1 - i, end = last < 2 * c->reach ? last : 2 * c->reach; /* of the weights */
    for (uint32_t ch = 0; ch < channels; ch++) {
        const double *from = c->held + (i + first + 1 - c->reach) * channels + ch;
        double a = 0, b = 0; /* two sums, which do not wait for each other */
        size_t k = first;
        for (; k + 2 <= end; k += 2, from += 2 * channels) {
            a += weights[k] * from[0];
            b += weights[k + 1] * from[channels];
        }
        if (k < end) a += weights[k] * *from;
        sums[ch] = a + b;
    }
    for (uint32_t ch = 0; ch < c->out.channels; ch++) {
        uint8_t *p = place(l, &c->out, size, frame, ch);
        const int32_t source = source_of(c, ch);
        if (p) put(p, &c->out, size, source < 0 ? 0 : sums[source]);
    }
}
static void drop_used(struct converter *c) {
    size_t used = (size_t)c->at < c->frames ? (size_t)c->at : c->frames;
    used = used > c->reach ? used - c->reach : 0;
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

void ca_converter_skip(struct converter *c, uint32_t frames) { c->skip = frames; }
static void leave_out(struct converter *c, size_t held) {
    size_t n = c->frames - held < c->skip ? c->frames - held : c->skip;
    memmove(c->held + held * c->in.channels, c->held + (held + n) * c->in.channels, (c->frames - held - n) * c->in.channels * sizeof *c->held);
    c->frames -= n;
    c->skip -= n;
}

static OSStatus encode(struct converter *c, input_proc more, void *context, uint32_t *packets, struct buffer_list *l, struct packet *descriptions);
static OSStatus d_AudioConverterFillComplexBuffer(struct converter *c, input_proc more, void *context, uint32_t *packets, struct buffer_list *l,
                                                  void *descriptions) {
    if (!c || !more || !packets || !l) return paramErr;
    if (c->encoder) return encode(c, more, context, packets, l, descriptions); /* PCM packets are all one size */
    size_t want = *packets, room = capacity(l, &c->out), done = 0;
    if (want > room) want = room;
    double step = c->in.rate / c->out.rate;
    OSStatus status = noErr;
    bool ended = false, waits = false; /* there is no more, or none for now */
    struct buffer_list *in = calloc(1, sizeof *in + MAX_CHANNELS * sizeof(struct buffer));
    if (!in) return memFullErr;
    while (done < want) {
        /* A frame between two input frames needs both, until the input ends. */
        bool between = c->at != floor(c->at);
        if ((size_t)c->at + (ended ? 0 : c->cut ? c->reach : between) < c->frames) {
            if (c->cut) produce_filtered(c, l, done++);
            else produce(c, l, done++, c->at);
            c->at += step;
            continue;
        }
        if (ended || waits) break;
        drop_used(c);
        in->count = c->in.flags & IsPlanar ? c->in.channels : 1;
        for (uint32_t i = 0; i < in->count; i++) in->buffer[i] = (struct buffer){c->in.flags & IsPlanar ? 1 : c->in.channels, 0, NULL};
        double ask = ceil(c->at + (double)(want - done) * step + (double)c->reach - (double)c->frames);
        uint32_t got = ask < 1 ? 1 : ask > 65536 ? 65536 : (uint32_t)ask;
        const size_t held = c->frames;
        if (decodes(c)) {
            struct packet *descriptions = NULL;
            got = (got + c->in.packet_frames - 1) / c->in.packet_frames;
            status = more(c, &got, in, &descriptions, context);
            OSStatus decoded = got ? decode(c, in, got, descriptions) : noErr;
            if (decoded) status = decoded;
        } else {
            status = more(c->outer ? c->outer : c, &got, in, NULL, context);
            size_t given = capacity(in, &c->in);
            if (got > given) got = (uint32_t)given;
            if (got && !hold(c, in, got)) status = memFullErr;
        }
        if (c->skip) leave_out(c, held);
        waits = status;
        ended = !status && !got;
    }
    free(in);
    drop_used(c);
    *packets = (uint32_t)done;
    set_sizes(l, &c->out, done);
    return status;
}
DX_FN(AudioConverterFillComplexBuffer);

/* Whole packets, as many as fit. A packet needs a frame's worth of input;
 * what there is waits for the next call when the app has no more yet. */
static OSStatus encode(struct converter *c, input_proc more, void *context, uint32_t *packets, struct buffer_list *l, struct packet *descriptions) {
    struct encoder *e = c->encoder;
    uint32_t channels = c->out.channels, done = 0, used = 0;
    OSStatus status = noErr;
    if (!l->count || !l->buffer[0].data) return paramErr;
    if (l->buffer[0].bytes < packet_bytes(c)) return OutputTooSmall;
    while (done < *packets && l->buffer[0].bytes - used >= packet_bytes(c)) {
        while (e->waiting < AAC_FRAMES && !e->ended && !status) {
            uint32_t frames = AAC_FRAMES - (uint32_t)e->waiting;
            struct buffer_list into = {1, {{channels, frames * channels * 4, e->frames + e->waiting * channels}}};
            status = d_AudioConverterFillComplexBuffer(e->pcm, more, context, &frames, &into, NULL);
            e->waiting += frames;
            e->taken += frames;
            if (!status && e->waiting < AAC_FRAMES) e->ended = true;
        }
        if (e->waiting < AAC_FRAMES && !e->ended) break;
        /* The last frame comes out of the packet after its own. */
        if (e->ended && (!e->taken || e->sent * AAC_FRAMES >= e->taken + AAC_FRAMES)) break;
        memset(e->frames + e->waiting * channels, 0, (AAC_FRAMES - e->waiting) * channels * sizeof *e->frames);
        e->waiting = 0;
        size_t size = aac_encode(e->aac, e->frames, (uint8_t *)l->buffer[0].data + used);
        if (descriptions) descriptions[done] = (struct packet){used, 0, (uint32_t)size};
        used += (uint32_t)size;
        e->sent++;
        done++;
        if (status) break;
    }
    l->buffer[0].bytes = used;
    *packets = done;
    return status;
}

struct one_shot { const void *bytes; uint32_t size, frame; bool given; };
static OSStatus give_once(struct converter *c, uint32_t *packets, struct buffer_list *l, struct packet **descriptions, void *context) {
    struct one_shot *once = context;
    (void)c; (void)descriptions;
    *packets = once->given ? 0 : once->size / once->frame;
    l->buffer[0].data = (void *)(uintptr_t)once->bytes;
    l->buffer[0].bytes = once->given ? 0 : once->size;
    once->given = true;
    return noErr;
}
static OSStatus d_AudioConverterConvertBuffer(struct converter *c, uint32_t in_size, const void *in, uint32_t *out_size, void *out) {
    if (!c || !in || !out_size || !out || c->encoder || decodes(c) || (c->in.flags | c->out.flags) & IsPlanar) return paramErr;
    struct one_shot once = {in, in_size, c->in.frame_bytes, false};
    struct buffer_list l = {1, {{c->out.channels, *out_size, out}}};
    uint32_t frames = *out_size / c->out.frame_bytes;
    OSStatus status = d_AudioConverterFillComplexBuffer(c, give_once, &once, &frames, &l, NULL);
    *out_size = frames * c->out.frame_bytes;
    return status;
}
DX_FN(AudioConverterConvertBuffer);

/* Where AAC's channels are in the input, for a layout with another order. */
static void order_channels(struct converter *c, uint32_t tag) {
    static const struct { uint32_t tag; int8_t from[6]; } orders[] = {
        {113u << 16 | 3, {2, 0, 1}}, {117u << 16 | 5, {2, 0, 1, 3, 4}}, {121u << 16 | 6, {2, 0, 1, 4, 5, 3}}, /* MPEG_3_0_A, 5_0_A, 5_1_A */
    };
    c->mapped = false;
    for (size_t i = 0; i < sizeof orders / sizeof *orders; i++)
        if (orders[i].tag == tag && (tag & 0xffff) == c->out.channels) {
            for (uint32_t ch = 0; ch < c->out.channels; ch++) c->map[ch] = orders[i].from[ch];
            c->mapped = true;
        }
}
/* Puts a decoder's channels where a layout wants them. */
static OSStatus set_layout(struct converter *c, uint32_t size, const void *layout) {
    uint32_t have[8], want[8];
    const uint32_t from[3] = {ca_aac_layout(c->in.channels), 0, 0};
    int n = ca_layout_labels(from, sizeof from, have, 8);
    if (size > sizeof c->layout) return BadPropertySize;
    if (ca_layout_labels(layout, size, want, 8) != (int)c->out.channels) return FormatNotSupported;
    memcpy(c->layout, layout, c->layout_size = size);
    if (c->in.channels == 1) return noErr; /* it goes everywhere */
    c->mapped = true;
    for (uint32_t ch = 0; ch < c->out.channels; ch++) {
        c->map[ch] = -1;
        for (int i = 0; i < n; i++) if (have[i] == want[ch]) c->map[ch] = i;
    }
    return noErr;
}
/* The stream as its magic cookie describes it. */
static OSStatus set_cookie(struct converter *c, uint32_t size, const void *data) {
    struct aac_stream stream;
    if (!aac_read_cookie(data, size, &stream)) return FormatNotSupported;
    if (stream.rate == c->in.rate && stream.channels == c->in.channels) return noErr;
    struct aac_decoder *decoder = aac_decoder_new(stream.rate, stream.channels);
    if (!decoder) return FormatNotSupported;
    aac_decoder_free(c->aac);
    c->aac = decoder;
    c->in.rate = stream.rate;
    c->in.channels = stream.channels;
    free(c->held);
    c->held = NULL;
    c->room = c->frames = 0;
    c->at = 0;
    if (c->cut && !set_quality(c, true)) return memFullErr;
    return c->layout_size ? set_layout(c, c->layout_size, c->layout) : noErr;
}
static OSStatus d_AudioConverterSetProperty(struct converter *c, uint32_t property, uint32_t size, const void *data) {
    if (!c || !data) return paramErr;
    struct encoder *e = c->encoder;
    uint32_t v = 0;
    memcpy(&v, data, size < 4 ? size : 4);
    switch (property) {
    case CODE('c', 'h', 'm', 'p'): /* channel map */
        if (size != c->out.channels * sizeof *c->map) return BadPropertySize;
        if (e) c = e->pcm;
        memcpy(c->map, data, size);
        c->mapped = true;
        return noErr;
    case CODE('d', 'm', 'g', 'c'):
        if (!c->aac) break;
        return set_cookie(c, size, data);
    case CODE('o', 'c', 'l', ' '):
        return decodes(c) ? set_layout(c, size, data) : noErr;
    case CODE('i', 'c', 'l', ' '):
        if (e && size >= 4) order_channels(e->pcm, v);
        return noErr;
    case CODE('b', 'r', 'a', 't'):
        if (!e) break;
        if (size != 4) return BadPropertySize;
        aac_set_bit_rate(e->aac, e->bit_rate = v);
        return noErr;
    case CODE('v', 'b', 'r', 'q'): /* quality for a variable rate, up to 127 */
        if (!e) break;
        if (size != 4) return BadPropertySize;
        aac_set_bit_rate(e->aac, e->bit_rate = (16000 + (v > 127 ? 127 : v) * 1100) * c->out.channels);
        return noErr;
    case CODE('c', 'd', 'q', 'u'): case CODE('a', 'c', 'b', 'f'): /* the encoder's effort, and how the rate may vary */
        if (!e) break;
        return noErr;
    case CODE('s', 'r', 'c', 'q'): /* quality, up to 127 */
        if (size != 4) return BadPropertySize;
        return set_quality(e ? e->pcm : c, v >= 96) ? noErr : memFullErr;
    case CODE('s', 'r', 'c', 'a'):
        if (size != 4) return BadPropertySize;
        return set_quality(e ? e->pcm : c, v != CODE('l', 'i', 'n', 'e')) ? noErr : memFullErr;
    case CODE('p', 'r', 'i', 'm'): case CODE('p', 'r', 'm', 'm'): case CODE('d', 'i', 't', 'h'):
        return noErr; /* priming and dither: hints this converter has one answer for */
    }
    return PropertyNotSupported;
}
DX_FN(AudioConverterSetProperty);

static uint32_t cookie(const struct converter *c, uint8_t *to) {
    uint8_t config[2];
    aac_config(c->out.rate, c->out.channels, config);
    return aac_cookie(config, sizeof config, packet_bytes(c), c->encoder->bit_rate, to);
}
/* The rates an encoder takes, as ranges of one. */
static uint32_t bit_rates(const struct converter *c, double *to) {
    static const uint16_t kbps[] = {8, 12, 16, 20, 24, 28, 32, 40, 48, 56, 64, 72, 80, 96, 112, 128, 144, 160, 192, 224, 256, 288, 320, 384, 448, 512, 576, 640, 768, 960};
    uint32_t n = 0;
    double most = c->out.rate / AAC_FRAMES * packet_bytes(c) * 8;
    for (size_t i = 0; i < sizeof kbps / sizeof *kbps; i++) {
        double rate = kbps[i] * 1000.0;
        if (rate < 8000.0 * c->out.channels || rate > most) continue;
        to[n++] = rate;
        to[n++] = rate;
    }
    return n * (uint32_t)sizeof *to;
}

/* A property's value in `value`, and its size; `given` is what the caller passed in. */
enum { LARGEST_PROPERTY = 512 };
static OSStatus property_value(const struct converter *c, uint32_t property, const uint32_t *given, uint8_t *value, uint32_t *size) {
    const struct encoder *e = c->encoder;
    uint32_t v = 0;
    switch (property) {
    case CODE('a', 'c', 'i', 'd'): memcpy(value, &c->in, *size = sizeof c->in); return noErr;
    case CODE('a', 'c', 'o', 'd'): memcpy(value, &c->out, *size = sizeof c->out); return noErr;
    case CODE('m', 'i', 'b', 's'): case CODE('x', 'i', 'p', 's'): v = c->aac ? AAC_PACKET_PER_CHANNEL * c->in.channels : c->mp3 ? MP3_LARGEST : c->in.frame_bytes; break;
    case CODE('m', 'o', 'b', 's'): case CODE('x', 'o', 'p', 's'): v = e ? packet_bytes(c) : c->out.frame_bytes; break;
    case CODE('c', 'o', 'b', 's'): /* output bytes for this many input bytes */
        if (decodes(c)) return PropertyNotSupported; /* packets of any size are as long */
        v = given ? *given : 0;
        v = (uint32_t)ceil(v / c->in.frame_bytes * c->out.rate / c->in.rate);
        v = e ? (v / AAC_FRAMES + 2) * packet_bytes(c) : v * c->out.frame_bytes;
        break;
    case CODE('p', 'r', 'i', 'm'): { /* frames of silence before the sound, and after it */
        uint32_t prime[2] = {e ? AAC_FRAMES : 0, 0};
        if (e && e->ended && e->sent * AAC_FRAMES > e->taken + AAC_FRAMES) prime[1] = (uint32_t)((e->sent - 1) * AAC_FRAMES - e->taken);
        memcpy(value, prime, *size = sizeof prime);
        return noErr;
    }
    case CODE('c', 'm', 'g', 'c'):
        if (!e) return PropertyNotSupported;
        *size = cookie(c, value);
        return noErr;
    case CODE('i', 'c', 'l', ' '): case CODE('o', 'c', 'l', ' '):
        if (!decodes(c)) return PropertyNotSupported;
        if (property == CODE('o', 'c', 'l', ' ') && c->layout_size) {
            memcpy(value, c->layout, *size = c->layout_size);
            return noErr;
        }
        if (property == CODE('o', 'c', 'l', ' ') && c->out.channels != c->in.channels) return PropertyNotSupported;
        memset(value, 0, *size = 32); /* one description, unused */
        v = ca_aac_layout(c->in.channels);
        memcpy(value, &v, sizeof v);
        return noErr;
    case CODE('b', 'r', 'a', 't'):
        if (!e) return PropertyNotSupported;
        v = e->bit_rate;
        break;
    case CODE('a', 'e', 'b', 'r'): case CODE('v', 'e', 'b', 'r'):
        if (!e) return PropertyNotSupported;
        *size = bit_rates(c, (double *)(void *)value);
        return noErr;
    default: return PropertyNotSupported;
    }
    memcpy(value, &v, *size = sizeof v);
    return noErr;
}
static OSStatus d_AudioConverterGetProperty(struct converter *c, uint32_t property, uint32_t *size, void *data) {
    if (!c || !size || !data) return paramErr;
    _Alignas(8) uint8_t value[LARGEST_PROPERTY];
    uint32_t n = 0, given = 0;
    if (*size >= 4) memcpy(&given, data, 4);
    OSStatus status = property_value(c, property, &given, value, &n);
    if (status) return status;
    if (*size < n) return BadPropertySize;
    memcpy(data, value, n);
    *size = n;
    return noErr;
}
DX_FN(AudioConverterGetProperty);
static OSStatus d_AudioConverterGetPropertyInfo(struct converter *c, uint32_t property, uint32_t *size, uint8_t *writable) {
    if (!c) return paramErr;
    _Alignas(8) uint8_t value[LARGEST_PROPERTY];
    uint32_t n = 0;
    OSStatus status = property_value(c, property, NULL, value, &n);
    if (status) return status;
    if (size) *size = n;
    if (writable) *writable = property == CODE('b', 'r', 'a', 't') || property == CODE('p', 'r', 'i', 'm');
    return noErr;
}
DX_FN(AudioConverterGetPropertyInfo);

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
