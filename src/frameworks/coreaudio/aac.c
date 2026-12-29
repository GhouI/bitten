/* An AAC-LC encoder (ISO/IEC 14496-3), for AudioConverter.
 *
 * Each frame is one long block: a sine-windowed MDCT of 2048 samples, whose
 * 1024 lines are quantized in scale factor bands. Every band starts from the
 * noise its own and its neighbours' energy hides; the whole frame is then
 * made coarser or finer until it fits the bit rate, with bits a quiet frame
 * leaves over saved for a loud one. Channel pairs code sum and difference in
 * the bands where that is cheaper. There are no short blocks, noise shaping
 * in time or prediction, which the format leaves to the encoder. */
#include "aac.h"

#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "aac_tables.h"

enum { LINES = AAC_FRAMES, HALF = LINES / 2, MAX_BANDS = 51, MAX_CHANNELS = 8, FRAME_BITS = 8 * AAC_PACKET_PER_CHANNEL };
enum { SINGLE, PAIR, LOW = 3, END = 7 }; /* syntactic elements */

struct channel {
    float before[LINES];                 /* the samples of the last frame */
    float line[LINES], power[LINES];     /* the spectrum, and its magnitude to the 3/4 */
    float allowed[MAX_BANDS];            /* noise */
    int16_t value[LINES];                /* quantized */
    int fit[MAX_BANDS], least[MAX_BANDS]; /* scale factors: for the allowed noise, for values in range */
    int scale[MAX_BANDS];
    uint8_t book[MAX_BANDS];
};
struct aac {
    uint32_t rate, index, channels, bit_rate;
    const uint16_t *band;
    int bands, used;                     /* how many bands, and how many below the cutoff */
    float bark[MAX_BANDS];
    int32_t saved;                       /* bits */
    struct channel channel[MAX_CHANNELS];
};

/* ---- bits ---- */

struct bits { uint8_t *out; size_t at; };
static void put(struct bits *b, uint32_t v, uint32_t n) {
    while (n--) {
        if (!(b->at & 7)) b->out[b->at >> 3] = 0;
        b->out[b->at >> 3] |= (uint8_t)((v >> n & 1) << (7 - (b->at & 7)));
        b->at++;
    }
}

/* ---- the transform ---- */

struct complex { float re, im; };
static float window[2 * LINES];
static struct complex twist[HALF], turn[HALF / 2];
static uint16_t reversed[HALF];
static void prepare(void) {
    for (int i = 0; i < 2 * LINES; i++) window[i] = (float)sin(M_PI * (i + 0.5) / (2 * LINES));
    for (int i = 0; i < HALF; i++) {
        double a = -M_PI * (8 * i + 1) / (8 * LINES);
        twist[i] = (struct complex){(float)cos(a), (float)sin(a)};
        for (int bit = 1, to = HALF / 2; bit < HALF; bit <<= 1, to >>= 1)
            if (i & bit) reversed[i] |= (uint16_t)to;
    }
    for (int i = 0; i < HALF / 2; i++) turn[i] = (struct complex){(float)cos(2 * M_PI * i / HALF), (float)-sin(2 * M_PI * i / HALF)};
}
static struct complex times(struct complex a, struct complex b) {
    return (struct complex){a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re};
}
/* A DCT-IV of the folded block, by a complex FFT of half its size. */
static void transform(const float *before, const float *now, float *line) {
    float fold[LINES];
    for (int i = 0; i < HALF; i++) {
        fold[i] = -now[HALF - 1 - i] * window[3 * HALF - 1 - i] - now[HALF + i] * window[3 * HALF + i];
        fold[HALF + i] = before[i] * window[i] - before[LINES - 1 - i] * window[LINES - 1 - i];
    }
    struct complex t[HALF];
    for (int i = 0; i < HALF; i++) t[reversed[i]] = times((struct complex){fold[2 * i], fold[LINES - 1 - 2 * i]}, twist[i]);
    for (int size = 2; size <= HALF; size *= 2)
        for (int from = 0; from < HALF; from += size)
            for (int i = 0; i < size / 2; i++) {
                struct complex *a = &t[from + i], *b = a + size / 2, c = times(*b, turn[i * (HALF / size)]);
                *b = (struct complex){a->re - c.re, a->im - c.im};
                *a = (struct complex){a->re + c.re, a->im + c.im};
            }
    for (int i = 0; i < HALF; i++) {
        struct complex y = times(t[i], twist[i]);
        line[2 * i] = 2 * 32768 * y.re;
        line[LINES - 1 - 2 * i] = -2 * 32768 * y.im;
    }
}

/* ---- what may be lost ---- */

static void energies(const struct aac *a, const float *line, float *energy) {
    for (int b = 0; b < a->used; b++) {
        energy[b] = 0;
        for (int i = a->band[b]; i < a->band[b + 1]; i++) energy[b] += line[i] * line[i];
    }
}
static void mask(const struct aac *a, const float *line, const float *energy, float *allowed) {
    /* 29 dB below a tone, 15 below noise, told apart by how evenly the
     * band's lines share its energy. */
    for (int b = 0; b < a->used; b++) {
        int n = a->band[b + 1] - a->band[b];
        float roots = 0;
        for (int i = a->band[b]; i < a->band[b + 1]; i++) roots += sqrtf(fabsf(line[i]));
        float even = energy[b] > 0 ? roots / ((float)n * powf(energy[b] / (float)n, 0.25f)) : 1;
        float noisy = fmaxf(0, fminf(1, (even - 0.5f) / 0.3f));
        allowed[b] = energy[b] * powf(10, -2.9f + 1.4f * noisy);
    }
    /* A band hides noise above it, falling 15 dB a Bark, and less below. */
    for (int b = 1; b < a->used; b++) allowed[b] = fmaxf(allowed[b], allowed[b - 1] * powf(10, -1.5f * (a->bark[b] - a->bark[b - 1])));
    for (int b = a->used - 2; b >= 0; b--) allowed[b] = fmaxf(allowed[b], allowed[b + 1] * powf(10, -3 * (a->bark[b + 1] - a->bark[b])));
}
/* The scale factor that makes about this much noise in a band whose lines'
 * square roots add up to `roots`. */
static int scale_for(float noise, float roots) { return 100 + (int)lrintf(log2f(noise / (roots * 4 / 27)) * 8 / 3); }
static void fit(const struct aac *a, struct channel *c) {
    for (int b = 0; b < a->used; b++) {
        float roots = 0, top = 0;
        for (int i = a->band[b]; i < a->band[b + 1]; i++) {
            float m = fabsf(c->line[i]), r = sqrtf(m);
            c->power[i] = r * sqrtf(r);
            roots += r;
            if (m > top) top = m;
        }
        c->fit[b] = 255;
        c->least[b] = 0;
        if (!(top > 0)) continue;
        c->fit[b] = scale_for(fmaxf(c->allowed[b], 1e-9f), roots);
        /* Values reach 8191, and nothing finer than 16-bit sound is worth coding. */
        int range = 100 + (int)ceilf(4 * log2f(top / 165000)), quiet = scale_for(400.0f * (float)(a->band[b + 1] - a->band[b]), roots);
        c->least[b] = range > quiet ? range : quiet;
        if (c->least[b] < 1) c->least[b] = 1;
    }
}
static bool pair_bands(const struct aac *a, struct channel *l, struct channel *r, uint8_t *sum) {
    float e[4][MAX_BANDS];
    bool any = false;
    float mid[LINES], side[LINES];
    for (int i = 0; i < LINES; i++) {
        mid[i] = (l->line[i] + r->line[i]) / 2;
        side[i] = (l->line[i] - r->line[i]) / 2;
    }
    energies(a, l->line, e[0]);
    energies(a, r->line, e[1]);
    energies(a, mid, e[2]);
    energies(a, side, e[3]);
    for (int b = 0; b < a->used; b++) {
        float least = fminf(l->allowed[b], r->allowed[b]) / 2;
        float apart = log2f(1 + e[0][b] / (l->allowed[b] + 1)) + log2f(1 + e[1][b] / (r->allowed[b] + 1));
        sum[b] = log2f(1 + e[2][b] / (least + 1)) + log2f(1 + e[3][b] / (least + 1)) < apart;
        if (!sum[b]) continue;
        any = true;
        l->allowed[b] = r->allowed[b] = least;
        size_t from = a->band[b], n = a->band[b + 1] - from;
        memcpy(l->line + from, mid + from, n * sizeof *mid);
        memcpy(r->line + from, side + from, n * sizeof *side);
    }
    return any;
}

/* ---- coding ---- */

static const uint8_t book_top[12] = {0, 1, 1, 2, 2, 4, 4, 7, 7, 12, 12, 16};
static bool is_signed(int book) { return book <= 2 || book == 5 || book == 6; }
/* A codeword's place in its book for the values at v. */
static int place(int book, const int16_t *v) {
    int n = book < 5 ? 4 : 2, top = book_top[book], base = is_signed(book) ? 2 * top + 1 : top + 1, at = 0;
    for (int i = 0; i < n; i++) {
        int x = is_signed(book) ? v[i] + top : abs(v[i]);
        at = at * base + (x > top && book == 11 ? 16 : x);
    }
    return at;
}
static uint32_t escape_width(int v) { return 31 - (uint32_t)__builtin_clz((unsigned)v); }
static uint32_t band_bits(const struct aac *a, const int16_t *value, int band, int book) {
    uint32_t n = 0;
    for (int i = a->band[band]; i < a->band[band + 1]; i += book < 5 ? 4 : 2) n += book_bits[book][place(book, value + i)];
    if (!is_signed(book)) for (int i = a->band[band]; i < a->band[band + 1]; i++) n += value[i] != 0;
    if (book == 11) for (int i = a->band[band]; i < a->band[band + 1]; i++) if (abs(value[i]) > 15) n += 2 * escape_width(abs(value[i])) - 3;
    return n;
}
/* Quantize with every scale factor moved by `offset`, pick the codebooks, and
 * count the bits. */
static uint32_t quantize(const struct aac *a, struct channel *c, int offset) {
    int top = 0;
    for (int b = 0; b < a->used; b++) {
        int s = c->fit[b] + offset;
        c->scale[b] = s < c->least[b] ? c->least[b] : s > 255 ? 255 : s;
        if (c->scale[b] < 0) c->scale[b] = 0;
        if (c->scale[b] > top && c->least[b]) top = c->scale[b];
    }
    /* Neighbours can differ by 60. */
    for (int b = 0; b < a->used; b++) if (c->scale[b] < top - 60) c->scale[b] = top - 60;

    enum { NEVER = 1 << 24 };
    uint32_t cost[12];
    uint8_t from[MAX_BANDS][12];
    for (int k = 0; k < 12; k++) cost[k] = k ? NEVER : 0;
    uint32_t total = 0;
    int last = -1;
    for (int b = 0; b < a->used; b++) {
        float step = exp2f(-0.1875f * (float)(c->scale[b] - 100));
        int most = 0;
        for (int i = a->band[b]; i < a->band[b + 1]; i++) {
            int q = (int)(c->power[i] * step + 0.4054f);
            if (q > 8191) q = 8191;
            if (q > most) most = q;
            c->value[i] = (int16_t)(c->line[i] < 0 ? -q : q);
        }
        if (most) {
            if (last >= 0) total += scale_bits[c->scale[b] - c->scale[last] + 60];
            else total += scale_bits[60];
            last = b;
        }
        int best = 0;
        for (int k = 1; k < 12; k++) if (cost[k] < cost[best]) best = k;
        uint32_t fresh = cost[best] + (b ? 9 : 0);
        uint32_t next[12];
        for (int k = 0; k < 12; k++) {
            next[k] = NEVER;
            if (k ? most > book_top[k] && k != 11 : most != 0) continue;
            from[b][k] = cost[k] <= fresh ? (uint8_t)k : (uint8_t)best;
            next[k] = (cost[k] <= fresh ? cost[k] : fresh) + (k ? band_bits(a, c->value, b, k) : 0);
        }
        /* The first section may use any book. */
        if (!b) for (int k = 0; k < 12; k++) if (next[k] != NEVER) next[k] = 9 + (k ? band_bits(a, c->value, 0, k) : 0);
        memcpy(cost, next, sizeof cost);
    }
    int k = 0;
    for (int i = 1; i < 12; i++) if (cost[i] < cost[k]) k = i;
    total += cost[k];
    for (int b = a->used - 1; b >= 0; b--) {
        c->book[b] = (uint8_t)k;
        k = from[b][k];
    }
    return total + 8 + 3;
}

static void put_info(const struct aac *a, struct bits *o) {
    put(o, 0, 4); /* reserved, only long blocks, sine window */
    put(o, (uint32_t)a->used, 6);
    put(o, 0, 1); /* no prediction */
}
static void put_channel(const struct aac *a, const struct channel *c, bool shared, struct bits *o) {
    int first = 0;
    while (first < a->used && !c->book[first]) first++;
    int scale = first < a->used ? c->scale[first] : 100;
    put(o, (uint32_t)scale, 8);
    if (!shared) put_info(a, o);
    for (int b = 0; b < a->used;) {
        int n = 1;
        while (b + n < a->used && c->book[b + n] == c->book[b]) n++;
        put(o, c->book[b], 4);
        b += n;
        for (; n >= 31; n -= 31) put(o, 31, 5);
        put(o, (uint32_t)n, 5);
    }
    for (int b = 0; b < a->used; b++) {
        if (!c->book[b]) continue;
        int step = c->scale[b] - scale + 60;
        put(o, scale_codes[step], scale_bits[step]);
        scale = c->scale[b];
    }
    put(o, 0, 3); /* no pulses, noise shaping or gain control */
    for (int b = 0; b < a->used; b++) {
        int k = c->book[b], n = k < 5 ? 4 : 2;
        if (!k) continue;
        for (int i = a->band[b]; i < a->band[b + 1]; i += n) {
            const int16_t *v = c->value + i;
            int at = place(k, v);
            put(o, book_codes[k][at], book_bits[k][at]);
            if (!is_signed(k)) for (int j = 0; j < n; j++) if (v[j]) put(o, v[j] < 0, 1);
            if (k == 11) for (int j = 0; j < n; j++) {
                int m = abs(v[j]);
                if (m < 16) continue;
                uint32_t width = escape_width(m);
                put(o, (1u << (width - 3)) - 2, width - 3); /* ones, then a zero */
                put(o, (uint32_t)m & ((1u << width) - 1), width);
            }
        }
    }
}

/* The elements of a frame: which channels they take, in AAC's order. */
static int elements(uint32_t channels, int kinds[5]) {
    static const int8_t of[9][5] = {{0}, {SINGLE}, {PAIR}, {SINGLE, PAIR}, {SINGLE, PAIR, SINGLE}, {SINGLE, PAIR, PAIR},
                                    {SINGLE, PAIR, PAIR, LOW}, {0}, {SINGLE, PAIR, PAIR, PAIR, LOW}};
    static const int8_t count[9] = {0, 1, 1, 2, 3, 3, 4, 0, 5};
    for (int i = 0; i < count[channels]; i++) kinds[i] = of[channels][i];
    return count[channels];
}

size_t aac_encode(struct aac *a, const float *samples, uint8_t *packet) {
    bool silent = true;
    for (uint32_t ch = 0; ch < a->channels; ch++) {
        struct channel *c = &a->channel[ch];
        float now[LINES], energy[MAX_BANDS];
        bool nothing = true;
        for (int i = 0; i < LINES; i++) {
            float s = samples[(size_t)i * a->channels + ch];
            now[i] = isfinite(s) ? s < -4 ? -4 : s > 4 ? 4 : s : 0;
            nothing &= now[i] == 0 && c->before[i] == 0;
        }
        if (nothing) { /* what follows would come to the same, slowly */
            memset(c->line, 0, sizeof c->line);
            memset(c->allowed, 0, sizeof c->allowed);
            continue;
        }
        silent = false;
        transform(c->before, now, c->line);
        memcpy(c->before, now, sizeof now);
        energies(a, c->line, energy);
        mask(a, c->line, energy, c->allowed);
    }

    int kinds[5], count = elements(a->channels, kinds), at = 0;
    uint8_t sum[5][MAX_BANDS] = {{0}};
    bool any[5] = {false};
    uint32_t overhead = 3 + 7;
    for (int e = 0; e < count; e++) {
        if (kinds[e] == PAIR) {
            any[e] = !silent && pair_bands(a, &a->channel[at], &a->channel[at + 1], sum[e]);
            overhead += 3 + 4 + 1 + 11 + 2 + (any[e] ? (uint32_t)a->used : 0);
            at += 2;
        } else {
            overhead += 3 + 4 + 11;
            at++;
        }
    }
    for (uint32_t ch = 0; ch < a->channels && !silent; ch++) fit(a, &a->channel[ch]);

    int32_t share = (int32_t)((double)a->bit_rate * LINES / a->rate), limit = FRAME_BITS * (int32_t)a->channels;
    int32_t room = share + a->saved / 2;
    if (room > limit) room = limit;
    int low = -24, high = silent ? low : 255; /* finer than any ear, all silent */
    while (low < high) {
        int middle = low + (high - low) / 2;
        uint32_t n = overhead;
        bool fits = true;
        for (uint32_t ch = 0; ch < a->channels; ch++) n += quantize(a, &a->channel[ch], middle);
        fits = (int32_t)n <= room;
        if (fits) high = middle;
        else low = middle + 1;
    }
    for (uint32_t ch = 0; ch < a->channels; ch++) {
        if (silent) memset(a->channel[ch].book, 0, sizeof a->channel[ch].book);
        else quantize(a, &a->channel[ch], high);
    }

    struct bits o = {packet, 0};
    int tags[8] = {0};
    at = 0;
    for (int e = 0; e < count; e++) {
        put(&o, (uint32_t)kinds[e], 3);
        put(&o, (uint32_t)tags[kinds[e]]++, 4);
        if (kinds[e] == PAIR) {
            put(&o, 1, 1);
            put_info(a, &o);
            put(&o, any[e], 2);
            for (int b = 0; any[e] && b < a->used; b++) put(&o, sum[e][b], 1);
            put_channel(a, &a->channel[at++], true, &o);
            put_channel(a, &a->channel[at++], true, &o);
        } else {
            put_channel(a, &a->channel[at++], false, &o);
        }
    }
    put(&o, END, 3);
    while (o.at & 7) put(&o, 0, 1);
    a->saved += share - (int32_t)o.at;
    if (a->saved > limit) a->saved = limit;
    if (a->saved < 0) a->saved = 0;
    return o.at / 8;
}

/* ---- making one ---- */

uint32_t aac_set_bit_rate(struct aac *a, uint32_t bits_per_second) {
    uint32_t most = (uint32_t)((uint64_t)FRAME_BITS * a->rate / LINES), each = bits_per_second / a->channels;
    if (each < 8000) each = 8000;
    if (each > most) each = most;
    a->bit_rate = each * a->channels;
    float cutoff = fminf(4000 + (float)each * 0.2f, 20000);
    a->used = 1;
    while (a->used < a->bands && a->band[a->used] * (float)a->rate / (2 * LINES) < cutoff) a->used++;
    return a->bit_rate;
}
void aac_reset(struct aac *a) {
    a->saved = FRAME_BITS * (int32_t)a->channels;
    for (uint32_t ch = 0; ch < a->channels; ch++) memset(a->channel[ch].before, 0, sizeof a->channel[ch].before);
}
enum { NONE = sizeof rates / sizeof *rates };
static uint32_t index_of(double rate, uint32_t channels) {
    uint32_t index = 0;
    if (!channels || channels == 7 || channels > MAX_CHANNELS) return NONE;
    while (index < NONE && rates[index].rate != rate) index++;
    return index;
}
struct aac *aac_new(double rate, uint32_t channels, uint32_t bits_per_second) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    const uint32_t index = index_of(rate, channels);
    if (index == NONE) return NULL;
    struct aac *a = calloc(1, sizeof *a);
    if (!a) return NULL;
    pthread_once(&once, prepare);
    a->rate = rates[index].rate;
    a->index = index;
    a->channels = channels;
    a->band = rates[index].bands;
    a->bands = rates[index].count;
    for (int b = 0; b < a->bands; b++) {
        float f = (float)(a->band[b] + a->band[b + 1]) / 2 * (float)a->rate / (2 * LINES);
        a->bark[b] = 13 * atanf(0.00076f * f) + 3.5f * atanf(f / 7500 * (f / 7500));
    }
    aac_set_bit_rate(a, bits_per_second);
    aac_reset(a);
    return a;
}
void aac_free(struct aac *a) { free(a); }
bool aac_config(double rate, uint32_t channels, uint8_t config[2]) {
    const uint32_t index = index_of(rate, channels), v = 2u << 11 | index << 7 | (channels == 8 ? 7 : channels) << 3;
    config[0] = (uint8_t)(v >> 8);
    config[1] = (uint8_t)v;
    return index != NONE;
}
uint32_t aac_cookie(const uint8_t *config, uint32_t size, uint32_t largest, uint32_t r, uint8_t *cookie) {
    const uint8_t before[] = {
        3, 0x80, 0x80, 0x80, (uint8_t)(32 + size), 0, 0, 0,
        4, 0x80, 0x80, 0x80, (uint8_t)(18 + size), 0x40, 0x15, (uint8_t)(largest >> 16), (uint8_t)(largest >> 8), (uint8_t)largest,
        (uint8_t)(r >> 24), (uint8_t)(r >> 16), (uint8_t)(r >> 8), (uint8_t)r, (uint8_t)(r >> 24), (uint8_t)(r >> 16), (uint8_t)(r >> 8), (uint8_t)r,
        5, 0x80, 0x80, 0x80, (uint8_t)size,
    }, after[] = {6, 0x80, 0x80, 0x80, 1, 2};
    memcpy(cookie, before, sizeof before);
    memcpy(cookie + sizeof before, config, size);
    memcpy(cookie + sizeof before + size, after, sizeof after);
    return (uint32_t)(sizeof before + size + sizeof after);
}
