/* The hardware layer's calls from before AudioObject: a device's properties
 * by channel and direction instead of by scope and element. */
#include <pthread.h>
#include <stdbool.h>

#include "coreaudio.h"

struct address { uint32_t selector, scope, element; };
static int32_t get(uint32_t object, struct address a, uint32_t *size, void *data) {
    int32_t (*f)(uint32_t, const struct address *, uint32_t, const void *, uint32_t *, void *) = dx_registry_lookup("_AudioObjectGetPropertyData");
    return f(object, &a, 0, NULL, size, data);
}
static int32_t info(uint32_t object, struct address a, uint32_t *size, uint8_t *writable) {
    int32_t (*size_of)(uint32_t, const struct address *, uint32_t, const void *, uint32_t *) = dx_registry_lookup("_AudioObjectGetPropertyDataSize");
    int32_t (*settable)(uint32_t, const struct address *, uint8_t *) = dx_registry_lookup("_AudioObjectIsPropertySettable");
    uint32_t bytes;
    int32_t status = size_of(object, &a, 0, NULL, &bytes);
    if (status) return status;
    if (size) *size = bytes;
    return writable ? settable(object, &a, writable) : 0;
}
static int32_t set(uint32_t object, struct address a, uint32_t size, const void *data) {
    int32_t (*f)(uint32_t, const struct address *, uint32_t, const void *, uint32_t, const void *) = dx_registry_lookup("_AudioObjectSetPropertyData");
    return f(object, &a, 0, NULL, size, data);
}
static struct address global(uint32_t selector) { return (struct address){selector, FOURCC('g', 'l', 'o', 'b'), 0}; }
static struct address side(uint32_t selector, uint32_t channel, uint8_t input) {
    return (struct address){selector, input ? FOURCC('i', 'n', 'p', 't') : FOURCC('o', 'u', 't', 'p'), channel};
}

static int32_t d_AudioHardwareGetProperty(uint32_t selector, uint32_t *size, void *data) {
    return get(kAudioObjectSystemObject, global(selector), size, data);
}
DX_FN(AudioHardwareGetProperty);
static int32_t d_AudioHardwareGetPropertyInfo(uint32_t selector, uint32_t *size, uint8_t *writable) {
    return info(kAudioObjectSystemObject, global(selector), size, writable);
}
DX_FN(AudioHardwareGetPropertyInfo);
static int32_t d_AudioDeviceGetProperty(uint32_t device, uint32_t channel, uint8_t input, uint32_t selector, uint32_t *size, void *data) {
    return get(device, side(selector, channel, input), size, data);
}
DX_FN(AudioDeviceGetProperty);
static int32_t d_AudioDeviceGetPropertyInfo(uint32_t device, uint32_t channel, uint8_t input, uint32_t selector, uint32_t *size, uint8_t *writable) {
    return info(device, side(selector, channel, input), size, writable);
}
DX_FN(AudioDeviceGetPropertyInfo);
static int32_t d_AudioDeviceSetProperty(uint32_t device, const AudioTimeStamp *when, uint32_t channel, uint8_t input, uint32_t selector,
                                        uint32_t size, const void *data) {
    return set(device, side(selector, channel, input), size, data);
}
DX_FN(AudioDeviceSetProperty);
static int32_t d_AudioStreamGetProperty(uint32_t stream, uint32_t channel, uint32_t selector, uint32_t *size, void *data) {
    struct address a = global(selector);
    a.element = channel;
    return get(stream, a, size, data);
}
DX_FN(AudioStreamGetProperty);
static int32_t d_AudioStreamGetPropertyInfo(uint32_t stream, uint32_t channel, uint32_t selector, uint32_t *size, uint8_t *writable) {
    struct address a = global(selector);
    a.element = channel;
    return info(stream, a, size, writable);
}
DX_FN(AudioStreamGetPropertyInfo);
