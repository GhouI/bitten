/* AudioConverter from MPEG audio Layer III to PCM: streams of an encoder and
 * packets of random bits against what other decoders make of them, packets
 * that go on from others that are not there, and damaged ones. */
#include "darwin.h"
#include "mp3_samples.h"

struct format { double rate; uint32_t id, flags, packet_bytes, packet_frames, frame_bytes, channels, bits, reserved; };
struct buffer { uint32_t channels, bytes; void *data; };
struct list { uint32_t count; struct buffer buffer[1]; };
struct packet { int64_t start; uint32_t frames, bytes; };
typedef int (*input)(void *, uint32_t *, struct list *, struct packet **, void *);
int AudioConverterNew(const struct format *, const struct format *, void **), AudioConverterDispose(void *), AudioConverterReset(void *);
int AudioConverterFillComplexBuffer(void *, input, void *, uint32_t *, struct list *, struct packet *);
int AudioConverterSetProperty(void *, uint32_t, uint32_t, const void *), AudioConverterGetProperty(void *, uint32_t, uint32_t *, void *);
int AudioFormatGetProperty(uint32_t, uint32_t, const void *, uint32_t *, void *);

static struct format floats(double rate, uint32_t channels) { return (struct format){rate, 'lpcm', 1 | 8, 4 * channels, 1, 4 * channels, channels, 32, 0}; }
static struct format mp3(double rate, uint32_t channels) { return (struct format){.rate = rate, .id = '.mp3', .channels = channels}; }

/* The packets of a stream, whose headers say how long they are. */
struct stream { const uint8_t *data; struct packet packet[32]; uint32_t count; };
static struct stream packets_of(const uint8_t *data, uint32_t bytes) {
    static const uint16_t old[15] = {0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320}, lower[15] = {0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160};
    static const uint16_t rates[3] = {44100, 48000, 32000};
    struct stream s = {.data = data};
    for (uint32_t at = 0; at < bytes; at += s.packet[s.count++].bytes) {
        const uint8_t *h = data + at;
        const int first = (h[1] >> 3 & 3) == 3;
        CHECK(h[0] == 0xff && (h[1] & 6) == 2 && s.count < 32);
        s.packet[s.count] = (struct packet){at, 0, (first ? 144 : 72) * 1000 * (first ? old : lower)[h[2] >> 4] / (rates[h[2] >> 2 & 3] >> !first) + (h[2] >> 1 & 1)};
    }
    return s;
}
struct feed { const struct stream *from; uint32_t next, calls; struct packet packet[3]; int bare; };
static int supply(void *converter, uint32_t *packets, struct list *l, struct packet **descriptions, void *context) {
    struct feed *f = context;
    const struct packet *p = &f->from->packet[f->next];
    uint32_t n = 0, bytes = 0;
    if (++f->calls % 4 == 0) { *packets = 0; return 'wait'; }
    for (; n < *packets && n < (f->bare ? 1 : 3) && f->next < f->from->count; f->next++, bytes += p[n++].bytes) f->packet[n] = (struct packet){bytes, 0, p[n].bytes};
    l->buffer[0] = (struct buffer){0, bytes, (void *)(f->from->data + p->start)};
    if (!f->bare) *descriptions = f->packet;
    *packets = n;
    return 0;
}
static float pcm[1 << 16];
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
static void stream(const char *name, const uint8_t *data, uint32_t bytes, const short *samples, uint32_t count, double rate, uint32_t channels) {
    const struct stream s = packets_of(data, bytes);
    struct format in = mp3(rate, channels), out = floats(rate, channels), now;
    uint32_t size = sizeof now, each = rate < 32000 ? 576 : 1152, layout[8];
    void *c = 0;
    CHECK(!AudioConverterNew(&in, &out, &c) && !AudioConverterGetProperty(c, 'acid', &size, &now) && now.packet_frames == each && now.channels == channels);
    size = sizeof layout;
    CHECK(!AudioConverterGetProperty(c, 'ocl ', &size, layout) && layout[0] == ((channels == 1 ? 100u : 101u) << 16 | channels));
    size = sizeof *layout;
    CHECK(!AudioConverterGetProperty(c, 'xips', &size, layout) && layout[0] >= 1441);
    for (int pass = 0; pass < 2; pass++) {
        struct feed f = {.from = &s, .bare = pass};
        uint32_t frames = decode(c, &f, channels), wrong = 0;
        CHECK(frames == s.count * each && (frames * channels + STEP - 1) / STEP == count);
        for (uint32_t i = 0; i < count; i++) {
            float off = pcm[i * STEP] * 32768 - samples[i];
            wrong += off > 0.6f || off < -0.6f;
        }
        if (wrong) printf("%s: %u of %u samples are wrong\n", name, wrong, count);
        CHECK(!wrong && !AudioConverterReset(c));
    }
    AudioConverterDispose(c);
}

/* ---- packets that are not as they should be ---- */

static struct packet one;
static uint8_t bytes[1500];
static int once(void *converter, uint32_t *packets, struct list *l, struct packet **descriptions, void *context) {
    *packets = one.bytes > 0;
    l->buffer[0] = (struct buffer){0, one.bytes, bytes};
    one.bytes = 0;
    return 0;
}
/* Decodes a packet, of which `size` bytes are there. */
static int single(void *c, const struct stream *s, uint32_t packet, uint32_t size, float *to, uint32_t channels) {
    uint32_t n = 1152;
    struct list l = {1, {{channels, n * channels * 4, to}}};
    if (packet < s->count) memcpy(bytes, s->data + s->packet[packet].start, s->packet[packet].bytes);
    one.bytes = size;
    int status = AudioConverterFillComplexBuffer(c, once, 0, &n, &l, 0);
    CHECK(n == (status ? 0 : 1152));
    return status;
}
static float loudest(const float *samples, uint32_t count) {
    float most = 0;
    for (uint32_t i = 0; i < count; i++) most = samples[i] > most ? samples[i] : -samples[i] > most ? -samples[i] : most;
    return most;
}
static void damaged(void) {
    static float whole[12][2304], other[2304];
    const struct stream s = packets_of(noted_stream + NOTE, sizeof noted_stream - NOTE);
    struct format in = mp3(48000, 2), out = floats(48000, 2);
    void *c = 0;
    CHECK(!AudioConverterNew(&in, &out, &c) && s.count >= 12);
    for (uint32_t i = 0; i < 12; i++) CHECK(!single(c, &s, i, s.packet[i].bytes, whole[i], 2));

    /* Sound that starts in packets that were not given is silence, and all is as it was once they are. */
    int silent = 0, same = 0;
    for (uint32_t from = 1; from < 5; from++) {
        CHECK(!AudioConverterReset(c));
        for (uint32_t i = from; i < 12; i++) {
            CHECK(!single(c, &s, i, s.packet[i].bytes, other, 2));
            silent += i == from && loudest(other, 2304) == 0;
            if (i == 11) same += !memcmp(other, whole[11], sizeof other);
        }
    }
    CHECK(silent >= 1 && same == 4);

    /* Bits that make no sense are heard as something, and the packets after them are as before. */
    CHECK(!AudioConverterReset(c));
    for (uint32_t i = 0; i < 12; i++) {
        memcpy(bytes, s.data + s.packet[i].start, s.packet[i].bytes);
        if (i == 3) memset(bytes + 4, 0xff, s.packet[i].bytes - 4);
        CHECK(!single(c, &s, i == 3 ? s.count : i, s.packet[i].bytes, other, 2));
        if (i == 11) CHECK(!memcmp(other, whole[11], sizeof other));
    }

    /* A packet that is cut short, of another rate, or none at all, is an error; others are fine after it. */
    CHECK(single(c, &s, 5, s.packet[5].bytes - 1, other, 2) == 'bada' && single(c, &s, 5, 3, other, 2) == 'bada');
    memcpy(bytes, half_stream, 100);
    CHECK(single(c, &s, s.count, 100, other, 2) == 'bada');
    memset(bytes, 0, sizeof bytes);
    CHECK(single(c, &s, s.count, 400, other, 2) == 'bada');
    for (uint32_t i = 0; i < 12; i++) CHECK(!single(c, &s, i, s.packet[i].bytes, other, 2) && !memcmp(other, whole[i], sizeof other));
    AudioConverterDispose(c);

    /* Two channels where one was announced are its middle. */
    in = mp3(48000, 1), out = floats(48000, 1);
    CHECK(!AudioConverterNew(&in, &out, &c));
    for (uint32_t i = 0; i < 12; i++) {
        CHECK(!single(c, &s, i, s.packet[i].bytes, other, 1));
        for (uint32_t k = 0; k < 1152; k++) {
            const float off = other[k] - (whole[i][2 * k] + whole[i][2 * k + 1]) / 2;
            CHECK(off < 1e-6f && off > -1e-6f);
        }
    }
    AudioConverterDispose(c);
}

static void formats(void) {
    struct format f = {.rate = 44100, .id = '.mp3', .channels = 2}, in, out = floats(44100, 2);
    uint32_t size = sizeof f;
    void *c = 0;
    CHECK(!AudioFormatGetProperty('fmti', 0, 0, &size, &f) && f.packet_frames == 1152 && f.rate == 44100 && f.channels == 2);
    f = (struct format){.rate = 24000, .id = '.mp3', .channels = 1};
    CHECK(!AudioFormatGetProperty('fmti', 0, 0, &size, &f) && f.packet_frames == 576);
    static const struct { double rate; uint32_t channels; int good; } kinds[] = {{8000, 1, 1}, {11025, 2, 1}, {12000, 2, 1}, {16000, 1, 1}, {32000, 2, 1}, {44000, 2, 0}, {96000, 2, 0}, {44100, 3, 0}, {44100, 0, 0}};
    for (size_t i = 0; i < sizeof kinds / sizeof *kinds; i++) {
        in = mp3(kinds[i].rate, kinds[i].channels);
        CHECK(AudioConverterNew(&in, &out, &c) == (kinds[i].good ? 0 : 'fmt?') && !c == !kinds[i].good);
        if (c) AudioConverterDispose(c);
    }
    in = mp3(44100, 2);
    CHECK(AudioConverterNew(&out, &in, &c) == 'fmt?' && !c); /* there is no encoder */
}

#define STREAM(name, rate, channels, skip) stream(#name, name##_stream + (skip), sizeof name##_stream - (skip), name##_samples, sizeof name##_samples / sizeof *name##_samples, rate, channels)
int main(void) {
    STREAM(noted, 48000, 2, NOTE);
    STREAM(half, 22050, 1, 0);
    STREAM(whole, 48000, 2, 0);
    STREAM(lower, 24000, 2, 0);
    damaged();
    formats();
    puts("mp3 decoder: ok");
    return 0;
}
