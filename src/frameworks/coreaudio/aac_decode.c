/* An AAC-LC decoder (ISO/IEC 14496-3), for AudioConverter.
 *
 * All that the Low Complexity profile has: long and short blocks with both
 * window shapes, sum and difference and intensity stereo, noise substitution,
 * pulses and temporal noise shaping. Not here, and refused: the other object
 * types, frames of 960 samples, coupling channels, and channels described by
 * a program config element. What HE-AAC adds to an LC stream is skipped, as
 * the standard has an LC decoder do. */
#include "aac.h"

#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "aac_tables.h"

enum { LINES = AAC_FRAMES, SHORT = LINES / 8, MAX_BANDS = 51, MAX_CHANNELS = 8, MAX_VALUE = 8191 };
enum { SINGLE, PAIR, COUPLING, LOW, DATA, CONFIG, FILL, END }; /* syntactic elements */
enum { ONLY_LONG, START, EIGHT_SHORT, STOP };                  /* window sequences */
enum { NOISE = 13, OPPOSITE = 14, IN_PHASE = 15 };             /* codebooks that are not for values */

static const uint16_t short_96[13] = {0, 4, 8, 12, 16, 20, 24, 32, 40, 48, 64, 92, 128};
static const uint16_t short_48[15] = {0, 4, 8, 12, 16, 20, 28, 36, 44, 56, 68, 80, 96, 112, 128};
static const uint16_t short_24[16] = {0, 4, 8, 12, 16, 20, 24, 28, 36, 44, 52, 64, 76, 92, 108, 128};
static const uint16_t short_16[16] = {0, 4, 8, 12, 16, 20, 24, 28, 32, 40, 48, 60, 72, 88, 108, 128};
static const uint16_t short_8[16] = {0, 4, 8, 12, 16, 20, 24, 28, 36, 44, 52, 60, 72, 88, 108, 128};
/* By sampling frequency index: the bands of short blocks, and how many bands
 * noise shaping reaches in long and short ones. */
static const struct { const uint16_t *bands; uint8_t count, shaped_long, shaped_short; } shorts[13] = {
    {short_96, 12, 31, 9}, {short_96, 12, 31, 9}, {short_96, 12, 34, 10}, {short_48, 14, 40, 14}, {short_48, 14, 42, 14},
    {short_48, 14, 51, 14}, {short_24, 15, 46, 14}, {short_24, 15, 46, 14}, {short_16, 15, 42, 14}, {short_16, 15, 42, 14},
    {short_16, 15, 42, 14}, {short_8, 15, 39, 14}, {short_8, 15, 39, 14},
};

struct info {
    uint8_t sequence, shape, bands, groups, length[8]; /* windows in each group */
};
struct channel {
    struct info info;
    uint8_t before;                  /* the window shape of the last frame */
    uint8_t book[8][MAX_BANDS];
    int16_t scale[8][MAX_BANDS];     /* or the noise's energy, or the intensity's place */
    struct { uint8_t filters; struct { uint8_t length, order, backwards; float reflected[12]; } filter[3]; } shaping[8];
    float line[LINES];
    float overlap[LINES];
};
struct aac_decoder {
    uint32_t index, channels, seed;
    struct channel channel[MAX_CHANNELS];
};

/* ---- bits ---- */

struct bits { const uint8_t *data; size_t at, end; bool over; };
static uint32_t get(struct bits *b, uint32_t n) {
    if (n > b->end - b->at) {
        b->over = true;
        b->at = b->end;
        return 0;
    }
    uint32_t v = 0;
    for (; n; n--, b->at++) v = v << 1 | (b->data[b->at >> 3] >> (7 - (b->at & 7)) & 1);
    return v;
}

/* ---- tables made once ---- */

struct complex { float re, im; };
struct transform { int size; struct complex twist[LINES / 2], turn[LINES / 4]; uint16_t reversed[LINES / 2]; };
static struct transform long_transform, short_transform;
static float long_slope[2][LINES], short_slope[2][SHORT]; /* the rise of a sine and a Kaiser-Bessel window */
static float powers[MAX_VALUE + 1];
/* Codes as trees: a node's two ways lead to a node, or to the place of a
 * codeword in its book, below zero. The last is the scale factors'. */
static int16_t tree[13][320][2];

static void prepare_transform(struct transform *t, int size) {
    int half = size / 2;
    t->size = size;
    for (int i = 0; i < half; i++) {
        double a = -M_PI * (8 * i + 1) / (8 * size);
        t->twist[i] = (struct complex){(float)cos(a), (float)sin(a)};
        for (int bit = 1, to = half / 2; bit < half; bit <<= 1, to >>= 1)
            if (i & bit) t->reversed[i] |= (uint16_t)to;
    }
    for (int i = 0; i < half / 2; i++) t->turn[i] = (struct complex){(float)cos(2 * M_PI * i / half), (float)-sin(2 * M_PI * i / half)};
}
static double bessel(double x) {
    double sum = 1, term = 1;
    for (int k = 1; term > sum * 1e-17; k++) {
        term *= x / 2 / k * (x / 2 / k);
        sum += term;
    }
    return sum;
}
static void prepare_slopes(float *sine, float *kaiser, int size, double alpha) {
    double total = 0, sum = 0;
    for (int pass = 0; pass < 2; pass++)
        for (int i = 0; i <= size; i++) {
            double place = 2.0 * i / size - 1, w = bessel(M_PI * alpha * sqrt(1 - place * place));
            if (!pass) total += w;
            else if (i < size) {
                sum += w;
                kaiser[i] = (float)sqrt(sum / total);
                sine[i] = (float)sin(M_PI * (i + 0.5) / (2 * size));
            }
        }
}
static void plant(int which, uint32_t code, uint32_t bits, int leaf, int *nodes) {
    int at = 0;
    while (--bits) {
        int16_t *way = &tree[which][at][code >> bits & 1];
        if (!*way) *way = (int16_t)(*nodes)++;
        at = *way;
    }
    tree[which][at][code & 1] = (int16_t)(-1 - leaf);
}
static void prepare(void) {
    static const uint16_t words[12] = {0, 81, 81, 81, 81, 81, 81, 64, 64, 169, 169, 289};
    prepare_transform(&long_transform, LINES);
    prepare_transform(&short_transform, SHORT);
    prepare_slopes(long_slope[0], long_slope[1], LINES, 4);
    prepare_slopes(short_slope[0], short_slope[1], SHORT, 6);
    for (int i = 0; i <= MAX_VALUE; i++) powers[i] = (float)pow(i, 4 / 3.0);
    for (int k = 1; k < 12; k++) {
        int nodes = 1;
        for (int i = 0; i < words[k]; i++) plant(k, book_codes[k][i], book_bits[k][i], i, &nodes);
    }
    int nodes = 1;
    for (int i = 0; i < 121; i++) plant(12, scale_codes[i], scale_bits[i], i, &nodes);
}
static int codeword(struct bits *b, int which) {
    int at = 0;
    do {
        at = tree[which][at][get(b, 1)];
        if (b->over) return 0;
    } while (at > 0);
    return -1 - at;
}

/* ---- reading a channel ---- */

static bool read_info(const struct aac_decoder *d, struct info *info, struct bits *b) {
    *info = (struct info){0};
    get(b, 1);
    info->sequence = (uint8_t)get(b, 2);
    info->shape = (uint8_t)get(b, 1);
    if (info->sequence == EIGHT_SHORT) {
        info->bands = (uint8_t)get(b, 4);
        uint32_t together = get(b, 7);
        info->length[info->groups++] = 1;
        for (int i = 6; i >= 0; i--) {
            if (together >> i & 1) info->length[info->groups - 1]++;
            else info->length[info->groups++] = 1;
        }
        return info->bands <= shorts[d->index].count;
    }
    info->bands = (uint8_t)get(b, 6);
    info->length[info->groups++] = 1;
    return !get(b, 1) && info->bands <= rates[d->index].count; /* no prediction in this profile */
}
static bool read_books(struct channel *c, struct bits *b) {
    uint32_t width = c->info.sequence == EIGHT_SHORT ? 3 : 5, last = (1u << width) - 1;
    for (int g = 0; g < c->info.groups; g++)
        for (uint32_t band = 0; band < c->info.bands;) {
            uint32_t book = get(b, 4), length = 0, more;
            do length += more = get(b, width);
            while (more == last);
            if (b->over || book == 12 || !length || length > c->info.bands - band) return false;
            while (length--) c->book[g][band++] = (uint8_t)book;
        }
    return true;
}
static bool read_scales(struct channel *c, int gain, struct bits *b) {
    int scale = gain, noise = gain - 90, place = 0;
    bool first = true;
    for (int g = 0; g < c->info.groups; g++)
        for (int band = 0; band < c->info.bands; band++) {
            int book = c->book[g][band], *of = book == NOISE ? &noise : book > NOISE ? &place : &scale;
            if (!book) continue;
            if (book == NOISE && first) {
                noise += (int)get(b, 9) - 256;
                first = false;
            } else *of += codeword(b, 12) - 60;
            if (*of < (of == &scale ? 0 : -400) || *of > (of == &scale ? 255 : 400)) return false;
            c->scale[g][band] = (int16_t)*of;
        }
    return !b->over;
}
static bool read_shaping(struct channel *c, struct bits *b) {
    bool brief = c->info.sequence == EIGHT_SHORT;
    for (int w = 0; w < (brief ? 8 : 1); w++) {
        uint32_t filters = get(b, brief ? 1 : 2), fine = filters ? get(b, 1) : 0;
        c->shaping[w].filters = (uint8_t)filters;
        for (uint32_t f = 0; f < filters; f++) {
            uint32_t length = get(b, brief ? 4 : 6), order = get(b, brief ? 3 : 5);
            if (order > 12) return false;
            c->shaping[w].filter[f].length = (uint8_t)length;
            c->shaping[w].filter[f].order = (uint8_t)order;
            if (!order) continue;
            c->shaping[w].filter[f].backwards = (uint8_t)get(b, 1);
            uint32_t width = 3 + fine - get(b, 1);
            for (uint32_t i = 0; i < order; i++) {
                int v = (int)get(b, width);
                if (v >> (width - 1)) v -= 1 << width;
                double steps = (1 << (2 + fine)) + (v < 0 ? 0.5 : -0.5);
                c->shaping[w].filter[f].reflected[i] = (float)sin(v * M_PI / 2 / steps);
            }
        }
    }
    return !b->over;
}
/* The four or two values of a codeword. */
static bool read_values(struct bits *b, int book, int *v) {
    static const uint8_t side[12] = {0, 3, 3, 3, 3, 9, 9, 8, 8, 13, 13, 17};
    int n = book < 5 ? 4 : 2, at = codeword(b, book), middle = book <= 2 ? 1 : book == 5 || book == 6 ? 4 : 0;
    for (int i = n - 1; i >= 0; i--) {
        v[i] = at % side[book] - middle;
        at /= side[book];
    }
    for (int i = 0; !middle && i < n; i++) if (v[i] && get(b, 1)) v[i] = -v[i];
    for (int i = 0; book == 11 && i < n; i++) {
        if (abs(v[i]) != 16) continue;
        uint32_t width = 4;
        while (get(b, 1)) if (++width > 12) return false;
        int m = (int)(1u << width | get(b, width));
        v[i] = v[i] < 0 ? -m : m;
    }
    return true;
}
static const uint16_t *bands_of(const struct aac_decoder *d, const struct channel *c) {
    return c->info.sequence == EIGHT_SHORT ? shorts[d->index].bands : rates[d->index].bands;
}
static bool read_lines(const struct aac_decoder *d, struct channel *c, const int *pulse, struct bits *b) {
    const uint16_t *bands = bands_of(d, c);
    memset(c->line, 0, sizeof c->line);
    for (int g = 0, window = 0; g < c->info.groups; window += c->info.length[g++])
        for (int band = 0; band < c->info.bands; band++) {
            int book = c->book[g][band];
            if (!book || book >= NOISE) continue;
            int n = book < 5 ? 4 : 2;
            float step = exp2f(0.25f * (float)(c->scale[g][band] - 100));
            for (int w = window; w < window + c->info.length[g]; w++)
                for (int i = bands[band]; i < bands[band + 1]; i += n) {
                    int v[4];
                    if (!read_values(b, book, v) || b->over) return false;
                    for (int j = 0; j < n; j++) {
                        int m = abs(v[j]) + (pulse ? pulse[i + j] : 0);
                        if (m > MAX_VALUE) return false;
                        c->line[w * SHORT + i + j] = (v[j] < 0 || (!v[j] && pulse) ? -1 : 1) * powers[m] * step;
                    }
                }
        }
    return !b->over;
}
static bool read_channel(struct aac_decoder *d, struct channel *c, bool shared, struct bits *b) {
    int pulse[LINES + 64] = {0};
    bool pulses;
    int gain = (int)get(b, 8);
    memset(c->book, 0, sizeof c->book);
    memset(c->shaping, 0, sizeof c->shaping);
    if ((!shared && !read_info(d, &c->info, b)) || !read_books(c, b) || !read_scales(c, gain, b)) return false;
    if ((pulses = get(b, 1))) {
        if (c->info.sequence == EIGHT_SHORT) return false;
        uint32_t n = get(b, 2) + 1, band = get(b, 6);
        if (band >= rates[d->index].count) return false;
        for (uint32_t at = rates[d->index].bands[band]; n; n--) {
            at += get(b, 5);
            uint32_t height = get(b, 4);
            if (at >= LINES) return false;
            pulse[at] += (int)height;
        }
    }
    if (get(b, 1) && !read_shaping(c, b)) return false;
    return !get(b, 1) && read_lines(d, c, pulses ? pulse : NULL, b); /* no gain control either */
}

/* ---- from what was read to lines ---- */

/* Noise of a band's energy. The second channel of a pair may ask for the
 * first one's, which the seed repeats. */
static void make_noise(struct aac_decoder *d, struct channel *c, const struct channel *same, const uint8_t (*sum)[MAX_BANDS], uint32_t (*seeds)[MAX_BANDS]) {
    const uint16_t *bands = bands_of(d, c);
    for (int g = 0, window = 0; g < c->info.groups; window += c->info.length[g++])
        for (int band = 0; band < c->info.bands; band++) {
            if (c->book[g][band] != NOISE) continue;
            bool again = same && sum[g][band] && same->book[g][band] == NOISE;
            uint32_t seed = again ? seeds[g][band] : d->seed;
            if (!same) seeds[g][band] = seed;
            for (int w = window; w < window + c->info.length[g]; w++) {
                float *line = c->line + w * SHORT, energy = 0;
                for (int i = bands[band]; i < bands[band + 1]; i++) {
                    seed = seed * 1664525 + 1013904223;
                    line[i] = (float)(int32_t)seed / 2147483648.0f;
                    energy += line[i] * line[i];
                }
                float by = exp2f(0.25f * (float)c->scale[g][band]) / sqrtf(energy > 0 ? energy : 1);
                for (int i = bands[band]; i < bands[band + 1]; i++) line[i] *= by;
            }
            if (!again) d->seed = seed;
        }
}
/* The left channel's lines stand for the right one's too, or the two are sum
 * and difference. */
static void join(const struct aac_decoder *d, struct channel *l, struct channel *r, const uint8_t (*sum)[MAX_BANDS], bool all) {
    const uint16_t *bands = bands_of(d, r);
    for (int g = 0, window = 0; g < r->info.groups; window += r->info.length[g++])
        for (int band = 0; band < r->info.bands; band++) {
            int book = r->book[g][band], left = l->book[g][band];
            bool intensity = book > NOISE;
            if (!intensity && (!sum[g][band] || book == NOISE || left >= NOISE)) continue;
            float by = exp2f(-0.25f * (float)r->scale[g][band]) * (book == OPPOSITE ? -1 : 1) * (sum[g][band] && !all ? -1 : 1);
            for (int w = window; w < window + r->info.length[g]; w++)
                for (int i = w * SHORT + bands[band]; i < w * SHORT + bands[band + 1]; i++) {
                    float a = l->line[i], b = r->line[i];
                    if (intensity) r->line[i] = a * by;
                    else {
                        l->line[i] = a + b;
                        r->line[i] = a - b;
                    }
                }
        }
}
static void shape(const struct aac_decoder *d, struct channel *c) {
    bool brief = c->info.sequence == EIGHT_SHORT;
    const uint16_t *bands = bands_of(d, c);
    int count = brief ? shorts[d->index].count : rates[d->index].count;
    int most = brief ? shorts[d->index].shaped_short : shorts[d->index].shaped_long;
    if (most > c->info.bands) most = c->info.bands;
    for (int w = 0; w < (brief ? 8 : 1); w++)
        for (int f = 0, top = count, bottom; f < c->shaping[w].filters; f++, top = bottom) {
            int length = c->shaping[w].filter[f].length, order = c->shaping[w].filter[f].order;
            bottom = top > length ? top - length : 0;
            int from = bands[bottom < most ? bottom : most], to = bands[top < most ? top : most];
            if (!order || from >= to) continue;
            float a[13] = {1};
            for (int m = 1; m <= order; m++) {
                float k = c->shaping[w].filter[f].reflected[m - 1], was[13];
                memcpy(was, a, sizeof was);
                for (int i = 1; i < m; i++) a[i] = was[i] + k * was[m - i];
                a[m] = k;
            }
            int step = c->shaping[w].filter[f].backwards ? -1 : 1;
            float *line = c->line + w * SHORT + (step < 0 ? to - 1 : from);
            for (int n = 0; n < to - from; n++, line += step)
                for (int i = 1; i <= order && i <= n; i++) *line -= a[i] * line[-i * step];
        }
}

/* ---- from lines to samples ---- */

static struct complex times(struct complex a, struct complex b) {
    return (struct complex){a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re};
}
/* The inverse MDCT: a DCT-IV, by a complex FFT of half its size, unfolded to
 * twice as many samples. */
static void inverse(const struct transform *tables, const float *line, float *out) {
    int size = tables->size, half = size / 2;
    struct complex t[LINES / 2];
    float dct[LINES];
    for (int i = 0; i < half; i++) t[tables->reversed[i]] = times((struct complex){line[2 * i], line[size - 1 - 2 * i]}, tables->twist[i]);
    for (int width = 2; width <= half; width *= 2)
        for (int from = 0; from < half; from += width)
            for (int i = 0; i < width / 2; i++) {
                struct complex *a = &t[from + i], *b = a + width / 2, c = times(*b, tables->turn[i * (half / width)]);
                *b = (struct complex){a->re - c.re, a->im - c.im};
                *a = (struct complex){a->re + c.re, a->im + c.im};
            }
    float by = 1.0f / (float)size / 32768;
    for (int i = 0; i < half; i++) {
        struct complex y = times(t[i], tables->twist[i]);
        dct[2 * i] = y.re * by;
        dct[size - 1 - 2 * i] = -y.im * by;
    }
    for (int i = 0; i < half; i++) {
        out[i] = dct[half + i];
        out[half + i] = -dct[size - 1 - i];
        out[size + i] = -dct[half - 1 - i];
        out[size + half + i] = -dct[i];
    }
}
static void play(struct channel *c, float *out, uint32_t stride) {
    enum { FLAT = (LINES - SHORT) / 2 };
    float wave[2 * LINES] = {0};
    const float *rise = short_slope[c->before], *fall = short_slope[c->info.shape];
    if (c->info.sequence == EIGHT_SHORT) {
        for (int w = 0; w < 8; w++) {
            float piece[2 * SHORT];
            inverse(&short_transform, c->line + w * SHORT, piece);
            for (int i = 0; i < SHORT; i++) {
                wave[FLAT + w * SHORT + i] += piece[i] * (w ? fall : rise)[i];
                wave[FLAT + (w + 1) * SHORT + i] += piece[SHORT + i] * fall[SHORT - 1 - i];
            }
        }
    } else {
        inverse(&long_transform, c->line, wave);
        for (int i = 0; i < LINES; i++) {
            wave[i] *= c->info.sequence != STOP ? long_slope[c->before][i] : i < FLAT ? 0 : i < FLAT + SHORT ? rise[i - FLAT] : 1;
            wave[2 * LINES - 1 - i] *= c->info.sequence != START ? long_slope[c->info.shape][i] : i < FLAT ? 0 : i < FLAT + SHORT ? fall[i - FLAT] : 1;
        }
    }
    for (int i = 0; i < LINES; i++) out[(size_t)i * stride] = c->overlap[i] + wave[i];
    memcpy(c->overlap, wave + LINES, sizeof c->overlap);
    c->before = c->info.shape;
}

/* ---- a packet ---- */

static bool read_pair(struct aac_decoder *d, struct channel *l, struct channel *r, struct bits *b) {
    uint8_t sum[8][MAX_BANDS] = {{0}};
    uint32_t seeds[8][MAX_BANDS], some = 0;
    bool shared = get(b, 1);
    if (shared) {
        if (!read_info(d, &l->info, b)) return false;
        r->info = l->info;
        if ((some = get(b, 2)) == 3) return false;
        for (int g = 0; some && g < l->info.groups; g++)
            for (int band = 0; band < l->info.bands; band++) sum[g][band] = some == 2 || get(b, 1);
    }
    if (!read_channel(d, l, shared, b) || !read_channel(d, r, shared, b)) return false;
    make_noise(d, l, NULL, sum, seeds);
    make_noise(d, r, l, sum, seeds);
    if (shared) join(d, l, r, sum, some == 2);
    return true;
}
/* The elements of a frame, in AAC's order of channels. */
static int elements(uint32_t channels, const uint8_t **kinds) {
    static const uint8_t of[9][5] = {{0}, {SINGLE}, {PAIR}, {SINGLE, PAIR}, {SINGLE, PAIR, SINGLE}, {SINGLE, PAIR, PAIR},
                                     {SINGLE, PAIR, PAIR, LOW}, {0}, {SINGLE, PAIR, PAIR, PAIR, LOW}};
    static const uint8_t count[9] = {0, 1, 1, 2, 3, 3, 4, 0, 5};
    *kinds = of[channels];
    return count[channels];
}
bool aac_decode(struct aac_decoder *d, const uint8_t *packet, size_t size, float *samples) {
    struct bits b = {packet, 0, size * 8, false};
    const uint8_t *kinds;
    int count = elements(d->channels, &kinds), done = 0;
    uint32_t at = 0;
    for (;;) {
        uint32_t kind = get(&b, 3);
        if (b.over || kind == COUPLING || kind == CONFIG) goto bad;
        if (kind == END) break;
        if (kind == FILL) {
            uint32_t n = get(&b, 4);
            if (n == 15) n += get(&b, 8) - 1;
            if (n > (b.end - b.at) / 8) goto bad;
            b.at += (size_t)n * 8;
            continue;
        }
        get(&b, 4);
        if (kind == DATA) {
            bool aligned = get(&b, 1);
            uint32_t n = get(&b, 8);
            if (n == 255) n += get(&b, 8);
            if (aligned) b.at = (b.at + 7) & ~(size_t)7;
            if (b.at > b.end || n > (b.end - b.at) / 8) goto bad;
            b.at += (size_t)n * 8;
            continue;
        }
        if (done == count || kinds[done++] != kind) goto bad;
        struct channel *c = &d->channel[at];
        if (kind == PAIR) {
            if (!read_pair(d, c, c + 1, &b)) goto bad;
            at += 2;
        } else {
            uint32_t seeds[8][MAX_BANDS];
            if (!read_channel(d, c, false, &b)) goto bad;
            make_noise(d, c, NULL, NULL, seeds);
            at++;
        }
    }
    if (done != count) goto bad;
    for (uint32_t ch = 0; ch < d->channels; ch++) {
        shape(d, &d->channel[ch]);
        play(&d->channel[ch], samples + ch, d->channels);
    }
    return true;
bad:
    aac_decoder_reset(d);
    return false;
}

/* ---- making one ---- */

void aac_decoder_reset(struct aac_decoder *d) {
    d->seed = 1;
    for (uint32_t ch = 0; ch < d->channels; ch++) {
        d->channel[ch].before = 0;
        memset(d->channel[ch].overlap, 0, sizeof d->channel[ch].overlap);
    }
}
struct aac_decoder *aac_decoder_new(double rate, uint32_t channels) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    uint32_t index = 0;
    while (index < sizeof rates / sizeof *rates && rates[index].rate != rate) index++;
    if (!channels || channels == 7 || channels > MAX_CHANNELS || index == sizeof rates / sizeof *rates) return NULL;
    struct aac_decoder *d = calloc(1, sizeof *d);
    if (!d) return NULL;
    pthread_once(&once, prepare);
    d->index = index;
    d->channels = channels;
    aac_decoder_reset(d);
    return d;
}
void aac_decoder_free(struct aac_decoder *d) { free(d); }

/* ---- what a stream says of itself ---- */

static uint32_t read_rate(struct bits *b) {
    uint32_t index = get(b, 4);
    return index == 15 ? get(b, 24) : index < sizeof rates / sizeof *rates ? rates[index].rate : 0;
}
static uint32_t read_kind(struct bits *b) {
    uint32_t kind = get(b, 5);
    return kind == 31 ? 32 + get(b, 6) : kind;
}
static bool read_config(const uint8_t *config, size_t size, struct aac_stream *out) {
    enum { LC = 2, BANDS_REPLICATED = 5, PARAMETRIC_STEREO = 29, REPLICATION_FOLLOWS = 0x2b7, PARAMETRIC_FOLLOWS = 0x548 };
    struct bits b = {config, 0, size * 8, false};
    uint32_t kind = read_kind(&b), full = 0, rate = read_rate(&b), channels = get(&b, 4);
    if (kind == BANDS_REPLICATED || kind == PARAMETRIC_STEREO) {
        out->parametric = kind == PARAMETRIC_STEREO;
        full = read_rate(&b);
        kind = read_kind(&b);
    }
    bool brief = get(&b, 1); /* frames of 960 */
    if (get(&b, 1)) get(&b, 14);
    if (b.over || kind != LC || brief || get(&b, 1) || !channels || channels > 7) return false;
    if (!full && b.end - b.at >= 16 && get(&b, 11) == REPLICATION_FOLLOWS && read_kind(&b) == BANDS_REPLICATED && get(&b, 1)) {
        full = read_rate(&b);
        if (b.end - b.at >= 12 && get(&b, 11) == PARAMETRIC_FOLLOWS) out->parametric = get(&b, 1);
    }
    out->rate = rate;
    out->channels = channels == 7 ? 8 : channels;
    out->full_rate = full;
    return rate && !b.over;
}
/* An MPEG-4 descriptor's contents, and what follows it. */
static const uint8_t *descriptor(const uint8_t **at, const uint8_t *end, uint32_t tag, size_t *size) {
    const uint8_t *p = *at;
    if (p >= end || *p++ != tag) return NULL;
    size_t n = 0;
    for (int i = 0; i < 4; i++) {
        if (p >= end) return NULL;
        n = n << 7 | (*p & 0x7f);
        if (!(*p++ & 0x80)) break;
    }
    if (n > (size_t)(end - p)) return NULL;
    *size = n;
    *at = p + n;
    return p;
}
bool aac_read_cookie(const uint8_t *cookie, size_t size, struct aac_stream *out) {
    enum { STREAM = 3, DECODER = 4, CONFIGURATION = 5, MPEG4_AUDIO = 0x40, MPEG2_LC = 0x67 };
    *out = (struct aac_stream){0};
    if (!size || *cookie != STREAM) return read_config(cookie, size, out);
    const uint8_t *end = cookie + size, *p = descriptor(&cookie, end, STREAM, &size);
    if (!p || size < 3) return false;
    end = p + size;
    uint8_t flags = p[2];
    p += 3;
    if (flags & 0x80) p += 2;                          /* depends on another stream */
    if (flags & 0x40) p += p < end ? 1 + (size_t)*p : 1; /* has an address */
    if (flags & 0x20) p += 2;                          /* has a clock */
    if (p > end || !(p = descriptor(&p, end, DECODER, &size)) || size < 13 || (*p != MPEG4_AUDIO && *p != MPEG2_LC)) return false;
    end = p + size;
    p += 13;
    return (p = descriptor(&p, end, CONFIGURATION, &size)) && read_config(p, size, out);
}
