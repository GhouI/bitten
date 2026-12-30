/* Recording: the input device's properties, and an output unit whose input
 * side calls back with what was recorded (silence, from a silent device). */
#include "darwin.h"
extern int setenv(const char *, const char *, int);
extern int usleep(unsigned);
typedef struct { unsigned selector, scope, element; } Address;
typedef struct { unsigned type, subtype, maker, flags, mask; } Description;
typedef struct { double rate; unsigned id, flags, packet_bytes, packet_frames, frame_bytes, channels, bits, reserved; } Format;
typedef struct { unsigned count; struct { unsigned channels, bytes; void *data; } buffers[2]; } List;
typedef struct { int (*call)(void *, unsigned *, const void *, unsigned, unsigned, List *); void *context; } Callback;
extern int AudioObjectGetPropertyData(unsigned, const Address *, unsigned, const void *, unsigned *, void *);
extern void *AudioComponentFindNext(void *, const Description *);
extern int AudioComponentInstanceNew(void *, void **), AudioComponentInstanceDispose(void *);
extern int AudioUnitSetProperty(void *, unsigned, unsigned, unsigned, const void *, unsigned);
extern int AudioUnitGetProperty(void *, unsigned, unsigned, unsigned, void *, unsigned *), AudioUnitUninitialize(void *);
extern int AudioUnitInitialize(void *), AudioOutputUnitStart(void *), AudioOutputUnitStop(void *);
extern int AudioUnitRender(void *, unsigned *, const void *, unsigned, unsigned, List *);
#define CHECK(x) do { if (!(x)) { printf("FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

static volatile int calls, bad;
static _Atomic int disposed;
static int dispose_inside(void *unit, unsigned *flags, const void *time, unsigned bus, unsigned frames, List *none) {
    disposed = AudioComponentInstanceDispose(unit) ? -1 : 1;
    return 0;
}
static int recorded(void *unit, unsigned *flags, const void *time, unsigned bus, unsigned frames, List *none) {
    static short left[4096], right[4096];
    for (unsigned i = 0; i < 4096; i++) left[i] = right[i] = 0x5555;
    List list = {2, {{1, sizeof left, left}, {1, sizeof right, right}}};
    if (none || bus != 1 || frames > 4096 || AudioUnitRender(unit, flags, time, 1, frames, &list)) bad = 1;
    if (list.buffers[0].bytes != frames * 2 || left[0] || right[frames - 1] || left[frames] != 0x5555) bad = 2;
    calls++;
    return 0;
}

int main(void) {
    setenv("BITTEN_AUDIO_NULL", "input", 1);
    unsigned device = 0, devices[4], size = sizeof device;
    Address a = {'dIn ', 'glob', 0};
    CHECK(!AudioObjectGetPropertyData(1, &a, 0, 0, &size, &device) && device);
    a.selector = 'dev#';
    size = sizeof devices;
    CHECK(!AudioObjectGetPropertyData(1, &a, 0, 0, &size, devices) && size == 8 && devices[1] == device);
    a = (Address){'slay', 'inpt', 0};
    List layout = {0};
    size = sizeof layout;
    CHECK(!AudioObjectGetPropertyData(device, &a, 0, 0, &size, &layout) && layout.count == 1 && layout.buffers[0].channels == 2);
    a.scope = 'outp';
    size = sizeof layout;
    CHECK(!AudioObjectGetPropertyData(device, &a, 0, 0, &size, &layout) && layout.count == 0);

    Description hal = {'auou', 'ahal', 'appl', 0, 0};
    void *unit = 0;
    CHECK(!AudioComponentInstanceNew(AudioComponentFindNext(0, &hal), &unit));
    unsigned on = 1, off = 0;
    CHECK(!AudioUnitSetProperty(unit, 2003, 1, 1, &on, 4) && !AudioUnitSetProperty(unit, 2003, 2, 0, &off, 4));
    CHECK(!AudioUnitSetProperty(unit, 2000, 0, 0, &device, 4));
    Format f = {44100, 'lpcm', 4 | 8 | 32, 2, 1, 2, 2, 16, 0}; /* 16-bit, a buffer for each channel */
    CHECK(!AudioUnitSetProperty(unit, 8, 2, 1, &f, sizeof f));
    Callback c = {recorded, unit};
    CHECK(!AudioUnitSetProperty(unit, 2005, 0, 0, &c, sizeof c));
    CHECK(!AudioUnitInitialize(unit) && !AudioOutputUnitStart(unit));
    for (int i = 0; i < 200 && calls < 3; i++) usleep(10000);
    CHECK(!AudioOutputUnitStop(unit));
    CHECK(calls >= 3 && !bad);
    /* which channels are left and right, of the unit and of its device */
    struct { unsigned tag, bitmap, count; struct { unsigned label, flags; float at[3]; } channels[8]; } speakers = {0};
    size = sizeof speakers;
    CHECK(!AudioUnitGetProperty(unit, 19, 2, 0, &speakers, &size));
    CHECK(!speakers.tag && speakers.count == 2 && speakers.channels[0].label == 1 && speakers.channels[1].label == 2);
    unsigned stereo[2] = {0};
    a = (Address){'dOut', 'glob', 0};
    size = sizeof device;
    CHECK(!AudioObjectGetPropertyData(1, &a, 0, 0, &size, &device));
    a = (Address){'dch2', 'outp', 0};
    size = sizeof stereo;
    CHECK(!AudioObjectGetPropertyData(device, &a, 0, 0, &size, stereo) && stereo[0] == 1 && stereo[1] == 2);

    /* a unit that is gone gives errors */
    CHECK(!AudioComponentInstanceDispose(unit));
    CHECK(AudioOutputUnitStop(unit) && AudioUnitUninitialize(unit) && AudioComponentInstanceDispose(unit));
    CHECK(!AudioComponentInstanceNew(AudioComponentFindNext(0, &hal), &unit));
    c = (Callback){dispose_inside, unit};
    CHECK(!AudioUnitSetProperty(unit, 2003, 1, 1, &on, 4) && !AudioUnitSetProperty(unit, 2003, 2, 0, &off, 4));
    CHECK(!AudioUnitSetProperty(unit, 2005, 0, 0, &c, sizeof c));
    CHECK(!AudioUnitInitialize(unit) && !AudioOutputUnitStart(unit));
    for (int i = 0; i < 200 && !disposed; i++) usleep(10000);
    CHECK(disposed == 1 && AudioOutputUnitStop(unit));
    puts("audio input: ok");
    return 0;
}
