/* AudioConverter from PCM to AAC-LC, checked by decoding what it makes. */
#include "darwin.h"
#include "../../src/frameworks/coreaudio/aac_tables.h"

struct format { double rate; uint32_t id, flags, packet_bytes, packet_frames, frame_bytes, channels, bits, reserved; };
struct buffer { uint32_t channels, bytes; void *data; };
struct list { uint32_t count; struct buffer buffer[1]; };
struct packet { int64_t start; uint32_t frames, bytes; };
typedef int (*input)(void *, uint32_t *, struct list *, void **, void *);
int AudioConverterNew(const struct format *, const struct format *, void **), AudioConverterDispose(void *), AudioConverterReset(void *);
int AudioConverterFillComplexBuffer(void *, input, void *, uint32_t *, struct list *, struct packet *);
int AudioConverterSetProperty(void *, uint32_t, uint32_t, const void *), AudioConverterGetProperty(void *, uint32_t, uint32_t *, void *);
int AudioConverterGetPropertyInfo(void *, uint32_t, uint32_t *, uint8_t *);
double sin(double), cos(double), pow(double, double), log10(double);

enum { FRAMES = 20000, PACKETS = FRAMES / 1024 + 2 };
#define PI 3.14159265358979323846

/* ---- a decoder of single long blocks ---- */

static const uint8_t *data;
static uint32_t at;
static uint32_t get(uint32_t n) {
    uint32_t v = 0;
    while (n--) { v = v << 1 | (data[at >> 3] >> (7 - (at & 7)) & 1); at++; }
    return v;
}
static int code16(const uint16_t *codes, const uint8_t *bits, int n) {
    uint32_t v = 0;
    for (uint32_t width = 1; width < 20; width++) {
        v = v << 1 | get(1);
        for (int i = 0; i < n; i++) if (bits[i] == width && codes[i] == v) return i;
    }
    CHECK(!"a codeword");
    return 0;
}
static int scale_step(void) {
    uint32_t v = 0;
    for (uint32_t width = 1; width < 20; width++) {
        v = v << 1 | get(1);
        for (int i = 0; i < 121; i++) if (scale_bits[i] == width && scale_codes[i] == v) return i - 60;
    }
    CHECK(!"a scale factor");
    return 0;
}
static uint32_t info(void) {
    CHECK(get(4) == 0);
    uint32_t bands = get(6);
    CHECK(get(1) == 0);
    return bands;
}
static uint32_t channel(const uint16_t *band, uint32_t bands, double *line) {
    static const int size[12] = {0, 81, 81, 81, 81, 81, 81, 64, 64, 169, 169, 289}, side[12] = {0, 3, 3, 3, 3, 9, 9, 8, 8, 13, 13, 17};
    int scale = (int)get(8), book[64], factor[64];
    if (!bands) bands = info();
    for (uint32_t b = 0; b < bands;) {
        int k = (int)get(4);
        uint32_t n = 0, more;
        do n += more = get(5); while (more == 31);
        CHECK(n && b + n <= bands && k < 12);
        while (n--) book[b++] = k;
    }
    for (uint32_t b = 0; b < bands; b++) {
        if (!book[b]) continue;
        factor[b] = scale += scale_step();
        CHECK(scale >= 0 && scale < 256);
    }
    CHECK(get(3) == 0);
    for (int i = 0; i < 1024; i++) line[i] = 0;
    for (uint32_t b = 0; b < bands; b++) {
        int k = book[b], n = k < 5 ? 4 : 2;
        for (int i = band[b]; k && i < band[b + 1]; i += n) {
            int c = code16(book_codes[k], book_bits[k], size[k]), v[4];
            for (int j = n - 1; j >= 0; j--) { v[j] = c % side[k]; c /= side[k]; }
            for (int j = 0; j < n; j++) {
                if (k <= 2) v[j] -= 1;
                else if (k == 5 || k == 6) v[j] -= 4;
                else if (v[j] && get(1)) v[j] = -v[j];
            }
            for (int j = 0; j < n; j++) {
                int m = v[j] < 0 ? -v[j] : v[j];
                if (k == 11 && m == 16) {
                    uint32_t width = 4;
                    while (get(1)) width++;
                    m = (int)(1u << width | get(width));
                }
                line[i + j] = (v[j] < 0 ? -1 : 1) * pow(m, 4 / 3.0) * pow(2, (factor[b] - 100) / 4.0);
            }
        }
    }
    return bands;
}
/* One packet of one or two channels, added into the sound from `frame` on. */
static void decode(const uint8_t *packet, uint32_t bytes, uint32_t channels, const uint16_t *band, double (*sound)[2], int frame) {
    static double line[2][1024], wave[8192];
    if (!wave[0]) for (int i = 0; i < 8192; i++) wave[i] = cos(2 * PI * i / 8192);
    data = packet;
    at = 0;
    CHECK(get(3) == channels - 1 && get(4) == 0);
    if (channels == 1) {
        channel(band, 0, line[0]);
    } else {
        CHECK(get(1) == 1);
        uint32_t bands = info(), some = get(2);
        uint8_t sum[64] = {0};
        for (uint32_t b = 0; some && b < bands; b++) sum[b] = (uint8_t)get(1);
        channel(band, bands, line[0]);
        channel(band, bands, line[1]);
        for (uint32_t b = 0; b < bands; b++)
            for (int i = band[b]; sum[b] && i < band[b + 1]; i++) {
                double m = line[0][i], s = line[1][i];
                line[0][i] = m + s;
                line[1][i] = m - s;
            }
    }
    CHECK(get(3) == 7 && (at + 7) / 8 == bytes);
    for (uint32_t ch = 0; ch < channels; ch++)
        for (int n = 0; n < 2048; n++) {
            double s = 0;
            for (int k = 0; k < 1024; k++) if (line[ch][k] != 0) s += line[ch][k] * wave[(2 * n + 1025) * (2 * k + 1) & 8191];
            sound[frame + n][ch] += s / 1024 / 32768 * sin(PI * (n + 0.5) / 2048);
        }
}

/* ---- */

struct feed { const float *from; uint32_t channels, frames, given, calls; int stall; };
static int supply(void *converter, uint32_t *packets, struct list *l, void **descriptions, void *context) {
    struct feed *f = context;
    f->calls++;
    if (f->stall && f->calls % 5 == 0) { *packets = 0; return 'wait'; }
    uint32_t n = f->frames - f->given;
    if (n > *packets) n = *packets;
    if (n > 700) n = 700;
    l->buffer[0] = (struct buffer){f->channels, n * f->channels * 4, (void *)(f->from + f->given * f->channels)};
    f->given += n;
    *packets = n;
    return 0;
}
static float pcm[FRAMES * 2];
static double sound[(PACKETS + 1) * 1024][2];
static uint8_t packets[PACKETS][1536];

static void round_trip(double rate, uint32_t channels, uint32_t bit_rate, int stall, double least) {
    for (int i = 0; i < FRAMES; i++) {
        double t = i / rate, l = 0.3 * sin(2 * PI * 440 * t) + 0.1 * sin(2 * PI * 3000 * t), r = 0.8 * l + 0.2 * sin(2 * PI * 700 * t);
        pcm[i * (int)channels] = (float)l;
        if (channels == 2) pcm[i * 2 + 1] = (float)r;
    }
    struct format in = {rate, 'lpcm', 1 | 8, 4 * channels, 1, 4 * channels, channels, 32, 0}, out = {.id = 'aac ', .channels = channels}, real;
    void *c = 0;
    CHECK(!AudioConverterNew(&in, &out, &c));
    uint32_t size = sizeof real, largest = 0, v = bit_rate;
    CHECK(!AudioConverterGetProperty(c, 'acod', &size, &real) && real.rate == rate && real.packet_frames == 1024 && real.channels == channels);
    CHECK(!AudioConverterSetProperty(c, 'brat', 4, &v));
    size = 4;
    CHECK(!AudioConverterGetProperty(c, 'xops', &size, &largest) && largest == 768 * channels);
    uint8_t cookie[64];
    size = 0;
    CHECK(!AudioConverterGetPropertyInfo(c, 'cmgc', &size, 0) && size && size < sizeof cookie && !AudioConverterGetProperty(c, 'cmgc', &size, cookie));
    CHECK(cookie[0] == 3 && cookie[26] == 5 && cookie[31] >> 3 == 2 && (cookie[32] >> 3 & 15) == channels);
    uint32_t index = (cookie[31] & 7u) << 1 | cookie[32] >> 7;
    CHECK(rates[index].rate == rate);

    struct list small = {1, {{channels, 100, packets[0]}}};
    struct feed f = {pcm, channels, FRAMES, 0, 0, stall};
    struct packet p;
    uint32_t n = 1, count = 0, bytes = 0;
    CHECK(AudioConverterFillComplexBuffer(c, supply, &f, &n, &small, &p) == 'otsz' && !f.calls);
    for (int i = 0; i < (PACKETS + 1) * 1024; i++) sound[i][0] = sound[i][1] = 0;
    for (;;) {
        struct list l = {1, {{channels, largest, packets[count < PACKETS ? count : 0]}}};
        n = 1;
        int status = AudioConverterFillComplexBuffer(c, supply, &f, &n, &l, &p);
        CHECK(!status || (stall && status == 'wait'));
        if (!n && !status) break;
        if (!n) continue;
        CHECK(count < PACKETS && p.start == 0 && p.bytes == l.buffer[0].bytes && p.bytes <= largest);
        decode(packets[count], p.bytes, channels, rates[index].bands, sound, (int)count * 1024);
        bytes += p.bytes;
        count++;
    }
    uint32_t prime[2];
    size = sizeof prime;
    CHECK(!AudioConverterGetProperty(c, 'prim', &size, prime) && prime[0] == 1024);
    CHECK(count * 1024 == prime[0] + FRAMES + prime[1] && prime[1] < 1024);
    CHECK(bytes * 8.0 * rate / 1024 / count < bit_rate * 1.35);
    for (uint32_t ch = 0; ch < channels; ch++) {
        double signal = 0, noise = 0;
        for (int i = 0; i < FRAMES; i++) {
            double s = pcm[i * (int)channels + (int)ch], e = sound[i + 1024][ch] - s;
            signal += s * s;
            noise += e * e;
        }
        if (!(10 * log10(signal / noise) > least)) printf("%g Hz, channel %u of %u: %g dB\n", rate, ch, channels, 10 * log10(signal / noise));
        CHECK(10 * log10(signal / noise) > least);
    }
    AudioConverterDispose(c);
}

int main(void) {
    round_trip(44100, 1, 128000, 0, 35);
    round_trip(48000, 2, 160000, 1, 30);
    round_trip(22050, 2, 48000, 0, 18);

    struct format in = {44100, 'lpcm', 1 | 8, 4, 1, 4, 1, 32, 0}, out = {.id = 'aach', .channels = 1};
    void *c = 0;
    CHECK(AudioConverterNew(&in, &out, &c) == 'fmt?' && !c);
    out = (struct format){.rate = 44000, .id = 'aac '};
    CHECK(AudioConverterNew(&in, &out, &c) == 'fmt?' && !c);
    out.rate = 0;
    CHECK(!AudioConverterNew(&in, &out, &c));
    double list[64];
    uint32_t size = sizeof list;
    CHECK(!AudioConverterGetProperty(c, 'aebr', &size, list) && size >= 32 && size % 16 == 0 && list[0] == 8000 && list[size / 8 - 1] == 256000);
    /* no input, no packets */
    static uint8_t room[768];
    struct list l = {1, {{1, sizeof room, room}}};
    struct feed f = {pcm, 1, 0, 0, 0, 0};
    struct packet p;
    uint32_t n = 1;
    CHECK(!AudioConverterFillComplexBuffer(c, supply, &f, &n, &l, &p) && n == 0);
    AudioConverterDispose(c);
    puts("aac encoder: ok");
    return 0;
}
