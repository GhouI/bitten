/* AudioConverter from AAC-LC to PCM: streams of other encoders against what
 * ffmpeg makes of them, pulses, our own encoder's 5.1, and what a stream's
 * cookie says. */
#include "darwin.h"
#include "../../src/frameworks/coreaudio/aac_tables.h"
#include "aac_samples.h"

struct format { double rate; uint32_t id, flags, packet_bytes, packet_frames, frame_bytes, channels, bits, reserved; };
struct buffer { uint32_t channels, bytes; void *data; };
struct list { uint32_t count; struct buffer buffer[1]; };
struct packet { int64_t start; uint32_t frames, bytes; };
typedef int (*input)(void *, uint32_t *, struct list *, struct packet **, void *);
int AudioConverterNew(const struct format *, const struct format *, void **), AudioConverterDispose(void *), AudioConverterReset(void *);
int AudioConverterFillComplexBuffer(void *, input, void *, uint32_t *, struct list *, struct packet *);
int AudioConverterSetProperty(void *, uint32_t, uint32_t, const void *), AudioConverterGetProperty(void *, uint32_t, uint32_t *, void *);
int AudioFormatGetProperty(uint32_t, uint32_t, const void *, uint32_t *, void *), AudioFormatGetPropertyInfo(uint32_t, uint32_t, const void *, uint32_t *);
double sin(double), sqrt(double);
#define PI 3.14159265358979323846

static struct format floats(double rate, uint32_t channels) { return (struct format){rate, 'lpcm', 1 | 8, 4 * channels, 1, 4 * channels, channels, 32, 0}; }
static struct format aac(double rate, uint32_t channels) { return (struct format){.rate = rate, .id = 'aac ', .packet_frames = 1024, .channels = channels}; }

/* ---- packets out of ADTS ---- */

struct feed { const uint8_t *data; uint32_t bytes, at, calls; struct packet packet[3]; int bare; };
static int supply(void *converter, uint32_t *packets, struct list *l, struct packet **descriptions, void *context) {
    struct feed *f = context;
    const uint8_t *from = f->data + f->at;
    uint32_t n = 0, bytes = 0;
    if (++f->calls % 4 == 0) { *packets = 0; return 'wait'; }
    while (n < *packets && n < (f->bare ? 1 : 3) && f->at < f->bytes) {
        const uint8_t *h = f->data + f->at;
        uint32_t size = (h[3] & 3u) << 11 | h[4] << 3 | h[5] >> 5, head = h[1] & 1 ? 7 : 9;
        CHECK(h[0] == 0xff && f->at + size <= f->bytes);
        f->packet[n++] = (struct packet){bytes + head, 0, size - head};
        bytes += size;
        f->at += size;
    }
    if (f->bare && n) l->buffer[0] = (struct buffer){0, f->packet[0].bytes, (void *)(from + f->packet[0].start)};
    else l->buffer[0] = (struct buffer){0, bytes, (void *)from};
    if (!f->bare) *descriptions = f->packet;
    *packets = n;
    return 0;
}
static float pcm[1 << 17];
static uint32_t decode(void *c, struct feed *f, uint32_t channels) {
    uint32_t frames = 0;
    for (;;) {
        uint32_t n = 700;
        struct list l = {1, {{channels, n * channels * 4, pcm + frames * channels}}};
        CHECK((frames + n) * channels <= sizeof pcm / sizeof *pcm);
        int status = AudioConverterFillComplexBuffer(c, supply, f, &n, &l, 0);
        CHECK((!status || status == 'wait') && l.buffer[0].bytes == n * channels * 4);
        frames += n;
        if (!status && n < 700) return frames;
    }
}
static void stream(const uint8_t *data, uint32_t bytes, const short *samples, uint32_t count, double rate, uint32_t channels) {
    struct format in = aac(rate, channels), out = floats(rate, channels);
    void *c = 0;
    CHECK(!AudioConverterNew(&in, &out, &c));
    for (int pass = 0; pass < 2; pass++) {
        struct feed f = {.data = data, .bytes = bytes, .bare = pass};
        uint32_t frames = decode(c, &f, channels), wrong = 0;
        CHECK(frames % 1024 == 0 && (frames * channels + STEP - 1) / STEP == count);
        for (uint32_t i = 0; i < count; i++) {
            float off = pcm[i * STEP] * 32768 - samples[i];
            wrong += off > 0.6f || off < -0.6f;
        }
        if (wrong) printf("%u of %u samples of %g Hz are wrong\n", wrong, count, rate);
        CHECK(!wrong && !AudioConverterReset(c));
    }
    AudioConverterDispose(c);
}

/* ---- pulses, which few encoders make ---- */

static uint8_t made[64];
static uint32_t made_bits;
static void put(uint32_t v, uint32_t n) {
    while (n--) {
        if (v >> n & 1) made[made_bits >> 3] |= (uint8_t)(0x80 >> (made_bits & 7));
        made_bits++;
    }
}
/* One band of four lines, 6, 0, 0 and -1, as they are or with a pulse of 5 on the first. */
static uint32_t lines(int pulse) {
    memset(made, 0, sizeof made);
    made_bits = 0;
    put(0, 3), put(0, 4), put(180, 8);         /* one channel, and its first scale factor */
    put(0, 4), put(1, 6), put(0, 1);           /* a long block with one band */
    put(pulse ? 1 : 7, 4), put(1, 5);          /* its codebook */
    put(scale_codes[60], scale_bits[60]);
    put(pulse != 0, 1);
    if (pulse) put(0, 2), put(0, 6), put(0, 5), put(5, 4);
    put(0, 2);
    if (pulse) {
        int at = (((1 + 1) * 3 + 1) * 3 + 1) * 3 + 0; /* 1, 0, 0, -1 */
        put(codes1[at], bits1[at]);
    } else {
        put(codes7[6 * 8], bits7[6 * 8]), put(0, 1);
        put(codes7[1], bits7[1]), put(1, 1);
    }
    put(7, 3);
    return (made_bits + 7) / 8;
}
static int once(void *converter, uint32_t *packets, struct list *l, struct packet **descriptions, void *context) {
    uint32_t *bytes = context;
    *packets = *bytes > 0;
    l->buffer[0] = (struct buffer){0, *bytes, made};
    *bytes = 0;
    return 0;
}
static void pulses(void) {
    struct format in = aac(48000, 1), out = floats(48000, 1);
    void *c = 0;
    static float result[2][1024];
    float loudest = 0;
    for (int pulse = 0; pulse < 2; pulse++) {
        uint32_t bytes = lines(pulse), n = 1024;
        struct list l = {1, {{1, sizeof result[0], result[pulse]}}};
        CHECK(!AudioConverterNew(&in, &out, &c) && !AudioConverterFillComplexBuffer(c, once, &bytes, &n, &l, 0) && n == 1024);
        AudioConverterDispose(c);
    }
    for (int i = 0; i < 1024; i++) {
        if (result[0][i] > loudest) loudest = result[0][i];
        CHECK(result[0][i] == result[1][i]);
    }
    CHECK(loudest > 0.01f);
}

/* ---- six channels, there and back ---- */

enum { FRAMES = 8192 };
static uint8_t packets[16][768 * 6];
static struct packet sizes[16];
static int tones(void *converter, uint32_t *packets, struct list *l, struct packet **descriptions, void *context) {
    static float some[1024 * 6];
    uint32_t *at = context, n = 0;
    for (; n < *packets && n < 1024 && *at < FRAMES; n++, ++*at)
        for (uint32_t ch = 0; ch < 6; ch++) some[n * 6 + ch] = (float)(0.3 * sin(2 * PI * (ch == 5 ? 60 : 400 + 300 * ch) * *at / 48000));
    l->buffer[0] = (struct buffer){6, n * 24, some};
    *packets = n;
    return 0;
}
static int coded(void *converter, uint32_t *count, struct list *l, struct packet **descriptions, void *context) {
    uint32_t *at = context;
    *count = sizes[*at].bytes > 0;
    l->buffer[0] = (struct buffer){0, sizes[*at].bytes, packets[*at]};
    ++*at;
    return 0;
}
static void surround(void) {
    static const uint8_t moved[6] = {1, 2, 0, 5, 3, 4}; /* left, right, centre, low, and those behind, of AAC's order */
    struct format plain = floats(48000, 6), in = aac(48000, 6), out = {.id = 'aac ', .channels = 6};
    void *c = 0;
    uint32_t at = 0;
    CHECK(!AudioConverterNew(&plain, &out, &c));
    for (uint32_t i = 0, n = 1; i < 15; i++, n = 1) {
        struct list l = {1, {{6, sizeof packets[i], packets[i]}}};
        CHECK(!AudioConverterFillComplexBuffer(c, tones, &at, &n, &l, &sizes[i]));
        if (!n) break;
    }
    AudioConverterDispose(c);
    for (int order = 0; order < 2; order++) {
        uint32_t layout[8] = {121u << 16 | 6}, size = sizeof layout, n = FRAMES;
        CHECK(!AudioConverterNew(&in, &plain, &c));
        if (order) CHECK(!AudioConverterSetProperty(c, 'ocl ', 12, layout));
        CHECK(!AudioConverterGetProperty(c, 'ocl ', &size, layout) && layout[0] == ((order ? 121u : 124u) << 16 | 6));
        size = sizeof layout;
        CHECK(!AudioConverterGetProperty(c, 'icl ', &size, layout) && layout[0] == (124u << 16 | 6));
        struct list l = {1, {{6, FRAMES * 24, pcm}}};
        at = 0;
        CHECK(!AudioConverterFillComplexBuffer(c, coded, &at, &n, &l, 0) && n == FRAMES);
        AudioConverterDispose(c);
        for (uint32_t ch = 0; ch < 6; ch++) {
            uint32_t of = order ? moved[ch] : ch;
            double noise = 0;
            for (uint32_t i = 2048; i < FRAMES; i++) {
                double e = pcm[i * 6 + ch] - 0.3 * sin(2 * PI * (of == 5 ? 60 : 400 + 300 * of) * (i - 1024) / 48000);
                noise += e * e;
            }
            CHECK(noise / (FRAMES - 2048) < 0.045 / 300); /* 25 dB below */
        }
    }
}

/* ---- what a cookie says ---- */

struct item { struct format format; uint32_t layout, pad; };
static uint32_t formats(const uint8_t *cookie, uint32_t size, struct item *items) {
    struct { struct format format; const void *cookie; uint32_t size; } info = {aac(0, 0), cookie, size};
    uint32_t bytes = 3 * sizeof *items, needed = 0;
    if (AudioFormatGetProperty('flst', sizeof info, &info, &bytes, items)) return 0;
    CHECK(!AudioFormatGetPropertyInfo('flst', sizeof info, &info, &needed) && needed == bytes);
    return bytes / sizeof *items;
}
static void cookies(void) {
    static const uint8_t low[] = {0x11, 0x90}; /* 48000 Hz, two channels */
    static const uint8_t efficient[] = {0x2b, 0x11, 0x88, 0}, follows[] = {0x13, 0x10, 0x56, 0xe5, 0x98};
    static const uint8_t stereo[] = {0xeb, 0x09, 0x88, 0};
    static const uint8_t main[] = {0x09, 0x90}, brief[] = {0x11, 0x94}, described[] = {0x11, 0x80}, nothing[] = {3, 200, 0};
    struct item items[3];
    CHECK(formats(low, sizeof low, items) == 1 && items[0].format.id == 'aac ' && items[0].format.rate == 48000);
    CHECK(items[0].format.channels == 2 && items[0].format.packet_frames == 1024 && items[0].layout == (101u << 16 | 2));
    CHECK(formats(efficient, sizeof efficient, items) == 2 && items[0].format.id == 'aach' && items[0].format.rate == 48000);
    CHECK(items[0].format.packet_frames == 2048 && items[1].format.id == 'aac ' && items[1].format.rate == 24000);
    CHECK(formats(follows, sizeof follows, items) == 2 && items[0].format.id == 'aach' && items[1].format.rate == 24000);
    CHECK(formats(stereo, sizeof stereo, items) == 3 && items[0].format.id == 'aacp' && items[0].format.channels == 2 && items[2].format.channels == 1);
    CHECK(!formats(main, sizeof main, items) && !formats(brief, sizeof brief, items) && !formats(described, sizeof described, items));
    CHECK(!formats(nothing, sizeof nothing, items) && !formats(low, 1, items));

    struct format f = {.id = 'aac '};
    uint32_t size = sizeof f;
    CHECK(!AudioFormatGetProperty('fmti', sizeof low, low, &size, &f) && f.rate == 48000 && f.channels == 2 && f.packet_frames == 1024);
    f = (struct format){.id = '.mp3'};
    CHECK(AudioFormatGetProperty('fmti', 0, 0, &size, &f));

    /* The stream knows better than the format it was given with. */
    struct format in = aac(44100, 1), out = floats(48000, 2), now;
    void *c = 0;
    CHECK(!AudioConverterNew(&in, &out, &c) && !AudioConverterSetProperty(c, 'dmgc', sizeof low, low));
    size = sizeof now;
    CHECK(!AudioConverterGetProperty(c, 'acid', &size, &now) && now.rate == 48000 && now.channels == 2);
    CHECK(AudioConverterSetProperty(c, 'dmgc', sizeof main, main) == 'fmt?');

    /* Packets need telling apart, and a bad one is an error, after which others are fine. */
    memset(made, 0xff, sizeof made);
    uint32_t bytes = sizeof made, n = 1024;
    struct list l = {1, {{2, sizeof pcm, pcm}}};
    CHECK(AudioConverterFillComplexBuffer(c, once, &bytes, &n, &l, 0) == 'bada' && n == 0);
    AudioConverterDispose(c);
    in = aac(44100, 1), in.id = 'aach';
    CHECK(AudioConverterNew(&in, &out, &c) == 'fmt?' && !c);
    in = aac(44000, 1);
    CHECK(AudioConverterNew(&in, &out, &c) == 'fmt?' && !c);
    in = aac(44100, 7);
    CHECK(AudioConverterNew(&in, &out, &c) == 'fmt?' && !c);
}

int main(void) {
    stream(pair_stream, sizeof pair_stream, pair_samples, sizeof pair_samples / sizeof *pair_samples, 44100, 2);
    stream(shaped_stream, sizeof shaped_stream, shaped_samples, sizeof shaped_samples / sizeof *shaped_samples, 16000, 1);

    /* Noise that a decoder makes up has the loudness that was asked for. */
    struct format in = aac(44100, 1), out = floats(44100, 1);
    struct feed f = {.data = noise_stream, .bytes = sizeof noise_stream};
    void *c = 0;
    double sum = 0;
    CHECK(!AudioConverterNew(&in, &out, &c));
    uint32_t frames = decode(c, &f, 1);
    AudioConverterDispose(c);
    for (uint32_t i = 0; i < frames; i++) sum += pcm[i] * pcm[i];
    CHECK(frames == 10240 && sqrt(sum / frames) > 0.1008 && sqrt(sum / frames) < 0.1048);

    pulses();
    surround();
    cookies();
    puts("aac decoder: ok");
    return 0;
}
