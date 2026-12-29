/* CoreMediaIO without cameras, CoreAudio's older property calls, ducking and
 * process taps. */
#include "darwin.h"

typedef const void *Ref;
struct address { uint32_t selector, scope, element; };
int32_t CMIOObjectGetPropertyData(uint32_t, const struct address *, uint32_t, Ref, uint32_t, uint32_t *, void *);
int32_t CMIOObjectGetPropertyDataSize(uint32_t, const struct address *, uint32_t, Ref, uint32_t *);
int32_t CMIOObjectSetPropertyData(uint32_t, const struct address *, uint32_t, Ref, uint32_t, Ref);
int32_t AudioHardwareGetProperty(uint32_t, uint32_t *, void *), AudioHardwareGetPropertyInfo(uint32_t, uint32_t *, unsigned char *);
int32_t AudioDeviceGetProperty(uint32_t, uint32_t, unsigned char, uint32_t, uint32_t *, void *);
int32_t AudioDeviceGetPropertyInfo(uint32_t, uint32_t, unsigned char, uint32_t, uint32_t *, unsigned char *);
int32_t AudioDeviceSetProperty(uint32_t, Ref, uint32_t, unsigned char, uint32_t, uint32_t, Ref);
int32_t AudioDeviceDuck(uint32_t, float, Ref, float);
int32_t AudioHardwareCreateProcessTap(Ref, uint32_t *), AudioHardwareDestroyProcessTap(uint32_t);

int main(void) {
    struct address devices = {'dev#', 'glob', 0}, allow = {'yes ', 'glob', 0}, unknown = {'zzzz', 'glob', 0};
    uint32_t size = 9, value = 1, used;
    CHECK(CMIOObjectGetPropertyDataSize(1, &devices, 0, NULL, &size) == 0 && size == 0);
    CHECK(CMIOObjectGetPropertyData(1, &devices, 0, NULL, 0, &used, NULL) == 0 && used == 0);
    CHECK(CMIOObjectSetPropertyData(1, &allow, 0, NULL, 4, &value) == 0 && CMIOObjectSetPropertyData(1, &devices, 0, NULL, 4, &value) == 'nope');
    value = 0;
    CHECK(CMIOObjectGetPropertyData(1, &allow, 0, NULL, 4, &used, &value) == 0 && used == 4 && value == 1);
    CHECK(CMIOObjectGetPropertyData(1, &allow, 0, NULL, 2, &used, &value) == '!siz');
    CHECK(CMIOObjectGetPropertyData(1, &unknown, 0, NULL, 4, &used, &value) == 'who?' && CMIOObjectGetPropertyData(7, &allow, 0, NULL, 4, &used, &value) == '!obj');

    uint32_t device = 0;
    size = 4;
    CHECK(AudioHardwareGetProperty('dOut', &size, &device) == 0 && device && AudioHardwareGetPropertyInfo('dOut', &size, NULL) == 0 && size == 4);
    double rate = 0;
    size = 8;
    CHECK(AudioDeviceGetProperty(device, 0, 0, 'nsrt', &size, &rate) == 0 && rate >= 8000);
    unsigned char writable = 0;
    float volume = 0.25f;
    CHECK(AudioDeviceGetPropertyInfo(device, 0, 0, 'volm', &size, &writable) == 0 && size == 4 && writable);
    CHECK(AudioDeviceSetProperty(device, NULL, 0, 0, 'volm', 4, &volume) == 0);
    volume = 0;
    CHECK(AudioDeviceGetProperty(device, 0, 0, 'volm', &size, &volume) == 0 && volume == 0.25f);
    CHECK(AudioDeviceGetProperty(device, 0, 1, 'volm', &size, &volume) == 'who?'); /* it does not record */

    CHECK(AudioDeviceDuck(device, 0.5f, NULL, 0) == 0 && AudioDeviceDuck(device, 1, NULL, 0.5f) == 0);
    CHECK(AudioDeviceDuck(99, 1, NULL, 0) == '!obj' && AudioDeviceDuck(device, 2, NULL, 0) == -50);
    uint32_t tap = 5;
    CHECK(AudioHardwareCreateProcessTap(&tap, &tap) == 'unop' && !tap && AudioHardwareDestroyProcessTap(5) == '!obj');
    puts("media devices ok");
    return 0;
}
