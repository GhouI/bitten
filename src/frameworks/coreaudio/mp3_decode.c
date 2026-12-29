/* A decoder of MPEG audio Layer III (ISO/IEC 11172-3 and 13818-3), for
 * AudioConverter: MPEG-1, MPEG-2 and the quarter rates that are called
 * MPEG-2.5, with all block types, sum and difference and intensity stereo.
 *
 * A packet's sound may start in the packets before it, so the end of those is
 * kept. Checksums are not looked at, as in most decoders. */
#include "mp3.h"

#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "mp3_tables.h"

enum { LINES = 576, SUBBANDS = 32, SLOTS = 18, REACH = 511, LARGEST = 4096, MAX_BANDS = 39, MAX_VALUE = 15 + 8191, TABLES = 25 };
enum { NORMAL, START, SHORT, STOP }; /* block types */
enum { WHOLE = 3 };                  /* the window of a band that has not one of three */

struct mp3_decoder {
    uint32_t rate, channels;
    uint32_t have; /* bytes of the packets before, at the start of `main` */
    uint8_t main[REACH + LARGEST];
    float overlap[2][LINES];
    float phase[2][1024]; /* what the filter bank has of the last 16 slots, the newest at `at` */
    uint32_t at[2];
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

static float powers[MAX_VALUE + 1];
static float block_window[4][36], long_wave[SLOTS][SLOTS], short_wave[12][6];
static float lee[5][16]; /* by the level of the transform, whose size is 2 at 0 */
static float wide_window[512];
static float over[8], across[8]; /* the butterflies between subbands */
/* Codes as trees: a node's two ways lead to a node, or to a word's values,
 * below zero. */
static int16_t tree[TABLES][256][2];

static void plant(int which) {
    uint32_t code = 0;
    int nodes = 1;
    for (int i = 0; i < codes[which].count; i++) {
        const uint32_t word = words[codes[which].first + i], bits = word >> 8;
        int at = 0;
        for (uint32_t bit = 1; bit < bits; bit++) {
            int16_t *way = &tree[which][at][code >> (32 - bit) & 1];
            if (!*way) *way = (int16_t)nodes++;
            at = *way;
        }
        tree[which][at][code >> (32 - bits) & 1] = (int16_t)(-1 - (int)(word & 0xff));
        code += 1u << (32 - bits);
    }
}
static void prepare(void) {
    static const double mixing[8] = {-0.6, -0.535, -0.33, -0.185, -0.095, -0.041, -0.0142, -0.0037};
    for (int i = 0; i <= MAX_VALUE; i++) powers[i] = (float)pow(i, 4 / 3.0);
    for (int i = 0; i < TABLES; i++) plant(i);
    for (int i = 0; i < 36; i++) {
        const double slope = sin(M_PI / 36 * (i + 0.5));
        block_window[NORMAL][i] = (float)slope;
        block_window[START][i] = (float)(i < 18 ? slope : i < 24 ? 1 : i < 30 ? sin(M_PI / 12 * (i - 18 + 0.5)) : 0);
        block_window[STOP][35 - i] = block_window[START][i];
        if (i < 12) block_window[SHORT][i] = (float)sin(M_PI / 12 * (i + 0.5));
    }
    /* A quarter of what comes out of a transform is the quarter beside it, turned. */
    for (int i = 0; i < SLOTS; i++)
        for (int k = 0; k < SLOTS; k++) long_wave[i][k] = (float)cos(M_PI / 72 * (2 * (i < 9 ? i : i + 9) + 19) * (2 * k + 1));
    for (int i = 0; i < 12; i++)
        for (int k = 0; k < 6; k++) short_wave[i][k] = (float)cos(M_PI / 24 * (2 * i + 7) * (2 * k + 1));
    for (int n = 0; n < 5; n++)
        for (int k = 0; k < 1 << n; k++) lee[n][k] = (float)(0.5 / cos(M_PI / (4 << n) * (2 * k + 1)));
    for (int i = 0; i <= 256; i++) {
        wide_window[i] = (float)window[i] / 65536;
        if (i) wide_window[512 - i] = i % 64 ? -wide_window[i] : wide_window[i];
    }
    for (int i = 0; i < 8; i++) {
        over[i] = (float)(1 / sqrt(1 + mixing[i] * mixing[i]));
        across[i] = (float)(mixing[i] / sqrt(1 + mixing[i] * mixing[i]));
    }
}
static uint32_t codeword(struct bits *b, int which) {
    int at = 0;
    do {
        at = tree[which][at][get(b, 1)];
        if (b->over) return 0;
    } while (at > 0);
    return (uint32_t)(-1 - at);
}

/* ---- headers ---- */

static const uint16_t rates[3] = {44100, 48000, 32000};
bool mp3_read_header(const uint8_t bytes[MP3_HEADER], struct mp3_header *out) {
    static const uint16_t kbps[2][15] = {{0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320}, {0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160}};
    const uint32_t version = bytes[1] >> 3 & 3, kind = bytes[2] >> 4, rate = bytes[2] >> 2 & 3, mode = bytes[3] >> 6;
    if (bytes[0] != 0xff || (bytes[1] & 0xe6) != 0xe2 || version == 1 || kind == 15 || rate == 3) return false;
    const uint32_t halved = version == 3 ? 0 : version == 2 ? 1 : 2;
    *out = (struct mp3_header){.rate = rates[rate] >> halved, .channels = mode == 3 ? 1 : 2, .frames = halved ? MP3_FRAMES / 2 : MP3_FRAMES, .index = (uint8_t)(3 * halved + rate),
                               .old = !halved, .checked = !(bytes[1] & 1), .padded = bytes[2] >> 1 & 1, .sums = mode == 1 && bytes[3] >> 5 & 1, .places = mode == 1 && bytes[3] >> 4 & 1};
    out->start = MP3_HEADER + (out->checked ? 2 : 0) + (out->old ? (mode == 3 ? 17 : 32) : (mode == 3 ? 9 : 17));
    out->reach = out->old ? 511 : 255;
    if (kind) out->size = out->frames / 8 * kbps[!out->old][kind] * 1000 / out->rate + out->padded;
    return !kind || out->size >= out->start;
}
uint32_t mp3_frames(double rate) {
    for (uint32_t halved = 0; halved < 3; halved++)
        for (int i = 0; i < 3; i++) if (rate == rates[i] >> halved) return halved ? MP3_FRAMES / 2 : MP3_FRAMES;
    return 0;
}

/* ---- reading a granule ---- */

/* What a packet says of a channel's part of a granule, and what else is known
 * of its bands: the scale factors come in the same order. */
struct band { uint16_t first, count; uint8_t window; };
struct part {
    uint32_t bits, pairs, gain, compress, tables[3], quads;
    uint32_t ends[3]; /* the lines where the tables change */
    uint8_t type, lower[3];
    bool mixed, raised, coarse;
    int bands, scaled;               /* of which so many have factors */
    struct band band[MAX_BANDS];
    uint8_t factor[MAX_BANDS], none[MAX_BANDS]; /* the factor that is no place, for intensity */
};
static void lay_out(struct part *p, const struct mp3_header *h) {
    const uint16_t *whole = long_bands[h->index], *brief = short_bands[h->index];
    const int wide = p->type != SHORT ? 22 : !p->mixed ? 0 : h->old ? 8 : 6;
    p->bands = 0;
    for (int i = 0; i < wide; i++) p->band[p->bands++] = (struct band){whole[i], (uint16_t)(whole[i + 1] - whole[i]), WHOLE};
    for (int i = wide ? 3 : 0; p->type == SHORT && i < 13; i++)
        for (int w = 0; w < 3; w++) {
            const int count = brief[i + 1] - brief[i];
            p->band[p->bands++] = (struct band){(uint16_t)(3 * brief[i] + w * count), (uint16_t)count, (uint8_t)w};
        }
    p->scaled = p->bands - (p->type == SHORT ? 3 : 1);
}
static bool read_part(struct part *p, const struct mp3_header *h, struct bits *b) {
    const uint16_t *whole = long_bands[h->index];
    *p = (struct part){.bits = get(b, 12), .pairs = get(b, 9), .gain = get(b, 8), .compress = get(b, h->old ? 4 : 9)};
    if (get(b, 1)) {
        p->type = (uint8_t)get(b, 2);
        p->mixed = get(b, 1);
        for (int i = 0; i < 2; i++) p->tables[i] = get(b, 5);
        for (int i = 0; i < 3; i++) p->lower[i] = (uint8_t)get(b, 3);
        p->ends[0] = p->type == SHORT ? 3 * short_bands[h->index][3] : whole[8];
        p->ends[1] = p->ends[2] = LINES;
    } else {
        for (int i = 0; i < 3; i++) p->tables[i] = get(b, 5);
        const uint32_t first = get(b, 4) + 1, second = first + get(b, 3) + 1;
        p->ends[0] = whole[first];
        p->ends[1] = whole[second < 22 ? second : 22];
        p->ends[2] = LINES;
    }
    p->raised = h->old && get(b, 1);
    p->coarse = get(b, 1);
    p->quads = get(b, 1);
    lay_out(p, h);
    return p->pairs <= LINES / 2;
}
/* The scale factors, in four groups of one width each. `same` has a bit for
 * each group that is as in the granule before. */
static void read_factors(struct part *p, const struct part *before, uint32_t same, const struct mp3_header *h, bool place, struct bits *b) {
    static const uint8_t widths[16][2] = {{0, 0}, {0, 1}, {0, 2}, {0, 3}, {3, 0}, {1, 1}, {1, 2}, {1, 3}, {2, 1}, {2, 2}, {2, 3}, {3, 1}, {3, 2}, {3, 3}, {4, 2}, {4, 3}};
    /* By how the widths are packed, and whether the blocks are long, short or mixed. */
    static const uint8_t groups[6][3][4] = {
        {{6, 5, 5, 5}, {9, 9, 9, 9}, {6, 9, 9, 9}},    {{6, 5, 7, 3}, {9, 9, 12, 6}, {6, 9, 12, 6}},   {{11, 10, 0, 0}, {18, 18, 0, 0}, {15, 18, 0, 0}},
        {{7, 7, 7, 0}, {12, 12, 12, 0}, {6, 15, 12, 0}}, {{6, 6, 6, 3}, {12, 9, 9, 6}, {6, 12, 9, 6}}, {{8, 8, 5, 0}, {15, 12, 9, 0}, {6, 18, 9, 0}},
    };
    const int blocks = p->type != SHORT ? 0 : p->mixed ? 2 : 1;
    uint32_t c = p->compress, packing = 0, width[4];
    if (h->old) {
        width[0] = width[1] = widths[c][0];
        width[2] = width[3] = widths[c][1];
    } else if (place) {
        c >>= 1;
        packing = c < 180 ? 3 : c < 244 ? 4 : 5;
        c -= c < 180 ? 0 : c < 244 ? 180 : 244;
        const uint32_t each[3][4] = {{c / 36, c % 36 / 6, c % 6, 0}, {c >> 4, c >> 2 & 3, c & 3, 0}, {c / 3, c % 3, 0, 0}};
        memcpy(width, each[packing - 3], sizeof width);
    } else {
        packing = c < 400 ? 0 : c < 500 ? 1 : 2;
        c -= c < 400 ? 0 : c < 500 ? 400 : 500;
        const uint32_t each[3][4] = {{(c >> 4) / 5, (c >> 4) % 5, c >> 2 & 3, c & 3}, {(c >> 2) / 5, (c >> 2) % 5, c & 3, 0}, {c / 3, c % 3, 0, 0}};
        memcpy(width, each[packing], sizeof width);
        p->raised = packing == 2;
    }
    for (int g = 0, i = 0; g < 4; g++) {
        const int count = groups[packing][blocks][g] + (h->old && blocks == 2 && !g ? 2 : 0);
        for (int end = i + count; i < end; i++) {
            p->factor[i] = same >> (3 - g) & 1 ? before->factor[i] : (uint8_t)get(b, width[g]);
            p->none[i] = h->old ? 7 : width[g] ? (uint8_t)((1u << width[g]) - 1) : 0xff;
        }
    }
}
/* The lines as they are stored, scaled. What is left of the part's bits after
 * the pairs is quads; the last may go over the end, and is not one then. */
static bool read_lines(const struct part *p, float *line, struct bits *b) {
    static const uint8_t extra[32] = {[16] = 1, 2, 3, 4, 6, 8, 10, 13, 4, 5, 6, 7, 8, 9, 11, 13};
    static const uint8_t raise[22] = {[11] = 1, 1, 1, 1, 2, 2, 3, 3, 3, 2};
    const uint32_t end = 2 * p->pairs;
    uint32_t at = 0;
    memset(line, 0, LINES * sizeof *line);
    for (int r = 0; r < 3; r++) {
        const uint32_t table = p->tables[r], until = p->ends[r] < end ? p->ends[r] : end;
        const int which = table < 16 ? (int)table : table < 24 ? 16 : 24;
        if (!table) at = at > until ? at : until;
        if (at < until && !codes[which].count) return false;
        while (at < until) {
            const uint32_t two = codeword(b, which);
            for (int i = 4; i >= 0; i -= 4) {
                uint32_t v = two >> i & 15;
                if (v == 15) v += get(b, extra[table]);
                line[at++] = v && get(b, 1) ? -powers[v] : powers[v];
            }
            if (b->over) return false;
        }
    }
    while (at <= LINES - 4 && b->at < b->end) {
        const uint32_t four = p->quads ? get(b, 4) ^ 15 : codeword(b, 0);
        float v[4];
        for (int i = 0; i < 4; i++) v[i] = four >> (3 - i) & 1 ? (get(b, 1) ? -1 : 1) : 0;
        if (b->over) break;
        memcpy(line + at, v, sizeof v);
        at += 4;
    }
    for (int i = 0; i < p->bands && p->band[i].first < at; i++) {
        const struct band *is = &p->band[i];
        const int factor = p->factor[i] + (p->raised && is->window == WHOLE ? raise[i] : 0), lower = is->window == WHOLE ? 0 : p->lower[is->window];
        const float by = exp2f(0.25f * ((float)p->gain - 210) - (p->coarse ? 1 : 0.5f) * (float)factor - 2 * (float)lower);
        for (int j = is->first; j < is->first + is->count; j++) line[j] *= by;
    }
    return true;
}

/* ---- from what was read to lines ---- */

/* The left channel's lines are the sum of the two and the right one's the
 * difference; or, above all that the right one has, the left one's are both,
 * and the right one's factors say where between them. */
static void join(const struct mp3_header *h, const struct part *p, float *left, float *right) {
    bool heard[4] = {false};
    for (int i = p->bands - 1; i >= 0; i--) {
        const struct band *is = &p->band[i];
        float *l = left + is->first, *r = right + is->first, to_left = 1, to_right = 1;
        bool above = h->places && !heard[is->window] && !(is->window == WHOLE && (heard[0] || heard[1] || heard[2]));
        for (int j = 0; above && j < is->count; j++) above = !r[j];
        heard[is->window] |= !above;
        const int from = i < p->scaled ? i : i - (is->window == WHOLE ? 1 : 3); /* the last have none of their own */
        const uint8_t place = p->factor[from];
        if (above && (h->old ? place < 7 : place != p->none[from])) {
            if (h->old) {
                const double turn = place * M_PI / 12;
                to_left = (float)(sin(turn) / (sin(turn) + cos(turn)));
                to_right = (float)(cos(turn) / (sin(turn) + cos(turn)));
            } else *(place & 1 ? &to_left : &to_right) = exp2f((p->compress & 1 ? -0.5f : -0.25f) * (float)((place + 1) / 2));
            for (int j = 0; j < is->count; j++) {
                r[j] = l[j] * to_right;
                l[j] *= to_left;
            }
        } else if (h->sums) {
            for (int j = 0; j < is->count; j++) {
                const float sum = l[j], difference = r[j];
                l[j] = (sum + difference) * (float)M_SQRT1_2;
                r[j] = (sum - difference) * (float)M_SQRT1_2;
            }
        }
    }
}
/* The lines of three short windows next to each other. */
static void interleave(const struct part *p, float *line) {
    float apart[LINES];
    memcpy(apart, line, sizeof apart);
    for (int i = 0; i < p->bands; i++) {
        const struct band *is = &p->band[i];
        if (is->window == WHOLE) continue;
        const int start = is->first - is->window * is->count;
        for (int j = 0; j < is->count; j++) line[start + 3 * j + is->window] = apart[is->first + j];
    }
}
/* Takes back what subbands have of their neighbours. */
static void part_subbands(const struct part *p, float *line) {
    const int count = p->type != SHORT ? SUBBANDS - 1 : p->mixed ? 1 : 0;
    for (int band = 1; band <= count; band++)
        for (int i = 0; i < 8; i++) {
            float *low = &line[SLOTS * band - 1 - i], *high = &line[SLOTS * band + i], a = *low, b = *high;
            *low = a * over[i] - b * across[i];
            *high = b * over[i] + a * across[i];
        }
}

/* ---- from lines to samples ---- */

/* A subband's lines become its samples in 18 slots, and what the next granule
 * adds to its own. */
static void to_slots(const struct part *p, const float *line, float *overlap, float (*slot)[SUBBANDS]) {
    for (int band = 0; band < SUBBANDS; band++, line += SLOTS, overlap += SLOTS) {
        const int type = p->mixed && band < 2 ? NORMAL : p->type;
        float made[36] = {0};
        if (type == SHORT) {
            for (int w = 0; w < 3; w++)
                for (int i = 0; i < 12; i++) {
                    float sum = 0;
                    for (int k = 0; k < 6; k++) sum += line[3 * k + w] * short_wave[i][k];
                    made[6 + 6 * w + i] += sum * block_window[SHORT][i];
                }
        } else {
            for (int i = 0; i < 9; i++) {
                float early = 0, late = 0;
                for (int k = 0; k < SLOTS; k++) {
                    early += line[k] * long_wave[i][k];
                    late += line[k] * long_wave[9 + i][k];
                }
                made[i] = early * block_window[type][i];
                made[17 - i] = -early * block_window[type][17 - i];
                made[18 + i] = late * block_window[type][18 + i];
                made[35 - i] = late * block_window[type][35 - i];
            }
        }
        for (int i = 0; i < SLOTS; i++) {
            const float sum = made[i] + overlap[i];
            slot[i][band] = band & i & 1 ? -sum : sum;
            overlap[i] = made[SLOTS + i];
        }
    }
}
/* A cosine transform in place, by two of half the size, down to one sample. */
static void transform(float *v, int level) {
    float even[16], odd[17];
    if (level < 0) return;
    const int half = 1 << level, size = 2 * half;
    for (int i = 0; i < half; i++) {
        even[i] = v[i] + v[size - 1 - i];
        odd[i] = (v[i] - v[size - 1 - i]) * lee[level][i];
    }
    transform(even, level - 1);
    transform(odd, level - 1);
    odd[half] = 0;
    for (int i = 0; i < half; i++) {
        v[2 * i] = even[i];
        v[2 * i + 1] = odd[i] + odd[i + 1];
    }
}
static void to_samples(float *slot, float *phase, uint32_t *place, float *to) {
    const uint32_t at = *place = (*place - 64) & 1023;
    float *newest = phase + at;
    transform(slot, 4);
    for (int i = 0; i < 16; i++) {
        newest[i] = slot[16 + i];
        newest[48 + i] = -slot[i];
    }
    newest[16] = 0;
    for (int i = 17; i < 48; i++) newest[i] = -slot[48 - i];
    for (uint32_t i = 0; i < SUBBANDS; i++) {
        float sum = 0;
        for (uint32_t j = 0; j < 8; j++)
            sum += phase[(at + 128 * j + i) & 1023] * wide_window[64 * j + i] + phase[(at + 128 * j + 96 + i) & 1023] * wide_window[64 * j + 32 + i];
        to[i] = sum;
    }
}

struct mp3_decoder *mp3_decoder_new(double rate, uint32_t channels) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (!mp3_frames(rate) || !channels || channels > 2) return NULL;
    struct mp3_decoder *d = calloc(1, sizeof *d);
    if (!d) return NULL;
    pthread_once(&once, prepare);
    d->rate = (uint32_t)rate;
    d->channels = channels;
    return d;
}
void mp3_decoder_free(struct mp3_decoder *d) { free(d); }
void mp3_decoder_reset(struct mp3_decoder *d) { *d = (struct mp3_decoder){.rate = d->rate, .channels = d->channels}; }

bool mp3_decode(struct mp3_decoder *d, const uint8_t *packet, size_t size, float *samples) {
    struct mp3_header h;
    struct part parts[2][2];
    if (size < MP3_HEADER || !mp3_read_header(packet, &h) || h.rate != d->rate || size < (h.size ? h.size : h.start) || (!h.size && size - h.start > LARGEST)) {
        mp3_decoder_reset(d);
        return false;
    }
    if (h.size) size = h.size;
    struct bits side = {packet, 8 * (MP3_HEADER + (h.checked ? 2 : 0)), 8 * h.start, false};
    const uint32_t granules = h.old ? 2 : 1, more = (uint32_t)size - h.start, back = get(&side, h.old ? 9 : 8);
    uint32_t same[2] = {0};
    get(&side, h.old ? (h.channels == 1 ? 5 : 3) : h.channels);
    for (uint32_t c = 0; h.old && c < h.channels; c++) same[c] = get(&side, 4);
    bool good[2] = {back <= d->have, back <= d->have};
    for (uint32_t g = 0; g < granules; g++)
        for (uint32_t c = 0; c < h.channels; c++) good[g] &= read_part(&parts[g][c], &h, &side);
    memcpy(d->main + d->have, packet + h.start, more);
    struct bits b = {d->main, good[0] || good[1] ? 8 * (size_t)(d->have - back) : 0, 0, false};
    const size_t all = 8 * (size_t)(d->have + more);

    for (uint32_t g = 0; g < granules; g++) {
        float line[2][LINES], slot[SLOTS][SUBBANDS];
        for (uint32_t c = 0; c < h.channels; c++) {
            struct part *p = &parts[g][c];
            const size_t end = b.at + p->bits;
            b.end = end < all ? end : all;
            b.over = false;
            const uint32_t kept = g && p->type != SHORT ? same[c] : 0;
            good[g] = good[g] && end <= all && (!kept || good[0]);
            if (good[g]) {
                read_factors(p, &parts[0][c], kept, &h, c && h.places, &b);
                good[g] = !b.over && read_lines(p, line[c], &b);
            }
            b.at = b.end;
        }
        if (!good[g]) memset(line, 0, sizeof line);
        else if (h.sums || h.places) join(&h, &parts[g][1], line[0], line[1]);
        /* A packet of one channel is heard on both sides, and one of two is their middle where there is one. */
        const uint32_t count = d->channels > h.channels ? d->channels : h.channels;
        float *to = samples + (size_t)g * LINES * d->channels, sound[LINES];
        for (uint32_t c = 0; c < count; c++) {
            const uint32_t from = c < h.channels ? c : 0;
            if (from == c) {
                interleave(&parts[g][c], line[c]);
                part_subbands(&parts[g][c], line[c]);
            }
            to_slots(&parts[g][from], line[from], d->overlap[c], slot);
            for (int s = 0; s < SLOTS; s++) to_samples(slot[s], d->phase[c], &d->at[c], sound + s * SUBBANDS);
            for (uint32_t i = 0; i < LINES; i++) {
                if (d->channels == count) to[i * count + c] = sound[i];
                else to[i] = (c ? to[i] : 0) + sound[i] / 2;
            }
        }
    }
    const uint32_t whole = d->have + more, keep = whole < REACH ? whole : REACH;
    memmove(d->main, d->main + whole - keep, keep);
    d->have = keep;
    return true;
}
