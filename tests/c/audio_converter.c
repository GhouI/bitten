/* AudioConverter between PCM formats, and the default output device and unit. */
#include "darwin.h"

struct format { double rate; uint32_t id, flags, packet_bytes, packet_frames, frame_bytes, channels, bits, reserved; };
struct buffer { uint32_t channels, bytes; void *data; };
struct list2 { uint32_t count; struct buffer buffer[2]; };
struct address { uint32_t selector, scope, element; };
struct description { uint32_t type, subtype, maker, flags, mask; };
struct stamp { double sample; uint64_t host; double rate; uint64_t word; uint32_t smpte[6], flags, reserved; };
typedef int (*input)(void *, uint32_t *, struct list2 *, void **, void *);
typedef int (*render)(void *, uint32_t *, const struct stamp *, uint32_t, uint32_t, struct list2 *);
int AudioConverterNew(const struct format *, const struct format *, void **), AudioConverterDispose(void *);
int AudioConverterFillComplexBuffer(void *, input, void *, uint32_t *, struct list2 *, void *);
int AudioConverterConvertBuffer(void *, uint32_t, const void *, uint32_t *, void *);
int AudioConverterSetProperty(void *, uint32_t, uint32_t, const void *);
int AudioObjectGetPropertyData(uint32_t, const struct address *, uint32_t, const void *, uint32_t *, void *);
void *AudioComponentFindNext(void *, const struct description *);
int AudioComponentInstanceNew(void *, void **), AudioComponentInstanceDispose(void *), AudioUnitInitialize(void *);
int AudioUnitSetProperty(void *, uint32_t, uint32_t, uint32_t, const void *, uint32_t), AudioUnitGetPropertyInfo(void *, uint32_t, uint32_t, uint32_t, uint32_t *, uint8_t *);
int AudioUnitSetParameter(void *, uint32_t, uint32_t, uint32_t, float, uint32_t), AudioUnitGetParameter(void *, uint32_t, uint32_t, uint32_t, float *);
int AudioUnitAddPropertyListener(void *, uint32_t, void (*)(void *, void *, uint32_t, uint32_t, uint32_t), void *);
int AudioOutputUnitStart(void *), AudioOutputUnitStop(void *);
int usleep(unsigned);

static struct format pcm(double rate, uint32_t flags, uint32_t channels, uint32_t bits) {
    uint32_t frame = bits / 8 * (flags & 32 ? 1 : channels);
    return (struct format){rate, 'lpcm', flags, frame, 1, frame, channels, bits, 0};
}
struct feed { const uint8_t *at; uint32_t frames, frame_bytes, calls; };
static int supply(void *converter, uint32_t *packets, struct list2 *l, void **descriptions, void *context) {
    struct feed *f = context;
    uint32_t n = *packets < 7 ? *packets : 7; /* in dribs */
    if (n > f->frames) n = f->frames;
    l->buffer[0].data = (void *)f->at;
    l->buffer[0].bytes = n * f->frame_bytes;
    f->at += n * f->frame_bytes;
    f->frames -= n;
    f->calls++;
    *packets = n;
    return 0;
}
static int changes, renders;
static uint64_t stamped;
static void changed(void *context, void *unit, uint32_t property, uint32_t scope, uint32_t element) { changes++; }
static uint32_t most_frames;
static int silence(void *context, uint32_t *flags, const struct stamp *t, uint32_t bus, uint32_t frames, struct list2 *l) {
    if (frames > most_frames) most_frames = frames;
    stamped = t->host;
    __atomic_add_fetch(&renders, 1, __ATOMIC_SEQ_CST);
    return 0;
}

void AudioServicesPlaySystemSound(uint32_t), AudioServicesRemoveSystemSoundCompletion(uint32_t);
int AudioServicesAddSystemSoundCompletion(uint32_t, const void *, const void *, void (*)(uint32_t, void *), void *);
void *dlopen(const char *, int), *dlsym(void *, const char *);
static int sounds;
static void *main_thread;
void *pthread_self(void);
int pthread_create(void **, void *, void *(*)(void *), void *), pthread_join(void *, void **);
static void sounded(uint32_t sound, void *context) {
    CHECK(sound == 7 && context == &sounds);
    CHECK(pthread_self() != main_thread); /* it asked for the worker's loop */
    __atomic_store_n(&sounds, 1, __ATOMIC_SEQ_CST);
}
static void *sound_worker(void *arg) {
    void *lib = dlopen("/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation", 2); /* it has the run loops */
    const void *(*current)(void) = dlsym(lib, "CFRunLoopGetCurrent"), *mode = *(const void **)dlsym(lib, "kCFRunLoopDefaultMode");
    int (*run)(const void *, double, unsigned char) = dlsym(lib, "CFRunLoopRunInMode");
    CHECK(!AudioServicesAddSystemSoundCompletion(7, current(), mode, sounded, &sounds));
    AudioServicesPlaySystemSound(7);
    for (int i = 0; i < 40 && !__atomic_load_n(&sounds, __ATOMIC_SEQ_CST); i++) run(mode, 0.05, 1);
    AudioServicesRemoveSystemSoundCompletion(7);
    return sounds ? arg : NULL;
}

int main(void) {
    void *c = 0;
    /* 16-bit stereo to planar float */
    struct format in = pcm(44100, 4 | 8, 2, 16), out = pcm(44100, 1 | 8 | 32, 2, 32);
    CHECK(!AudioConverterNew(&in, &out, &c));
    short stereo[40];
    for (int i = 0; i < 20; i++) { stereo[2 * i] = (short)(i * 1000); stereo[2 * i + 1] = (short)(-i * 1000); }
    float left[32], right[32];
    struct list2 to = {2, {{1, sizeof left, left}, {1, sizeof right, right}}};
    struct feed f = {(const uint8_t *)stereo, 20, 4, 0};
    uint32_t n = 32;
    CHECK(!AudioConverterFillComplexBuffer(c, supply, &f, &n, &to, 0) && n == 20 && to.buffer[0].bytes == 80 && f.calls > 2);
    CHECK(left[8] == 8000 / 32768.0f && right[19] == -19000 / 32768.0f);
    AudioConverterDispose(c);

    /* float to big-endian 24-bit, with clipping */
    in = pcm(48000, 1 | 8, 1, 32);
    out = pcm(48000, 2 | 4 | 8, 1, 24);
    CHECK(!AudioConverterNew(&in, &out, &c));
    float loud[3] = {0.5f, 2.0f, -2.0f};
    uint8_t bytes[9];
    n = sizeof bytes;
    CHECK(!AudioConverterConvertBuffer(c, sizeof loud, loud, &n, bytes) && n == 9);
    CHECK(!memcmp(bytes, "\x40\x00\x00\x7f\xff\xff\x80\x00\x00", 9));
    AudioConverterDispose(c);

    /* half the rate, mono to both channels */
    in = pcm(48000, 1 | 8, 1, 32);
    out = pcm(24000, 1 | 8, 2, 32);
    CHECK(!AudioConverterNew(&in, &out, &c));
    float ramp[64], halved[64];
    for (int i = 0; i < 64; i++) ramp[i] = (float)i;
    n = sizeof halved;
    CHECK(!AudioConverterConvertBuffer(c, sizeof ramp, ramp, &n, halved) && n == 32 * 8);
    CHECK(halved[0] == 0 && halved[2] == 2 && halved[3] == 2 && halved[62] == 62);
    int silent[2] = {-1, 0};
    CHECK(!AudioConverterSetProperty(c, 'chmp', sizeof silent, silent));
    AudioConverterDispose(c);
    struct format coded = {.rate = 44100, .id = 'alac', .channels = 2};
    CHECK(AudioConverterNew(&coded, &out, &c) == 'fmt?');

    /* the output device: two channels out, none in */
    uint32_t device = 0, size = 4;
    CHECK(!AudioObjectGetPropertyData(1, &(struct address){'dOut', 'glob', 0}, 0, 0, &size, &device) && device);
    struct list2 l;
    size = sizeof l;
    CHECK(!AudioObjectGetPropertyData(device, &(struct address){'slay', 'outp', 0}, 0, 0, &size, &l) && l.count == 1 && l.buffer[0].channels == 2);
    size = sizeof l;
    CHECK(!AudioObjectGetPropertyData(device, &(struct address){'slay', 'inpt', 0}, 0, 0, &size, &l) && l.count == 0);
    CHECK(AudioObjectGetPropertyData(device, &(struct address){'zzzz', 'glob', 0}, 0, 0, &size, &l) == 'who?');

    /* no effects to find, one default output */
    CHECK(!AudioComponentFindNext(0, &(struct description){.type = 'aufx'}));
    struct description want = {.type = 'auou', .subtype = 'def '};
    void *component = AudioComponentFindNext(0, &want), *unit = 0;
    CHECK(component && !AudioComponentFindNext(component, &want) && !AudioComponentInstanceNew(component, &unit));
    uint8_t writable = 0;
    CHECK(!AudioUnitGetPropertyInfo(unit, 8, 1, 0, &size, &writable) && size == 40 && writable);
    float volume = 0;
    CHECK(!AudioUnitGetParameter(unit, 14, 0, 0, &volume) && volume == 1);
    CHECK(!AudioUnitSetParameter(unit, 14, 0, 0, 0.5f, 0) && !AudioUnitGetParameter(unit, 14, 0, 0, &volume) && volume == 0.5f);
    struct { render call; void *context; } callback = {silence, 0};
    CHECK(!AudioUnitSetProperty(unit, 23, 1, 0, &callback, sizeof callback) && !AudioUnitInitialize(unit));
    uint32_t limit = 64;
    CHECK(!AudioUnitSetProperty(unit, 14, 0, 0, &limit, 4));
    CHECK(!AudioUnitAddPropertyListener(unit, 2001, changed, 0));
    CHECK(!AudioOutputUnitStart(unit));
    for (int i = 0; i < 200 && !__atomic_load_n(&renders, __ATOMIC_SEQ_CST); i++) usleep(10000);
    CHECK(!AudioOutputUnitStop(unit) && renders && stamped && changes == 2);
    CHECK(most_frames == 64);
    AudioComponentInstanceDispose(unit);

    void *thread, *result = NULL;
    main_thread = pthread_self();
    CHECK(!pthread_create(&thread, NULL, sound_worker, &thread) && !pthread_join(thread, &result) && result == &thread);
    puts("audio converter: ok");
    return 0;
}
