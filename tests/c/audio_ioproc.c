/* A device's IO procedure is called with a buffer to fill until it is stopped. */
#include "darwin.h"

typedef struct { uint32_t selector, scope, element; } address;
typedef struct { uint32_t channels, size; void *data; } buffer;
typedef struct { uint32_t count; buffer buffers[1]; } buffer_list;
typedef int (*io_proc)(uint32_t, const void *, const buffer_list *, const void *, buffer_list *, const void *, void *);
int AudioObjectGetPropertyData(uint32_t, const address *, uint32_t, const void *, uint32_t *, void *);
int AudioDeviceCreateIOProcID(uint32_t, io_proc, void *, void **), AudioDeviceDestroyIOProcID(uint32_t, void *);
int AudioDeviceStart(uint32_t, void *), AudioDeviceStop(uint32_t, void *);
int setenv(const char *, const char *, int), usleep(unsigned);

static uint32_t device;
static int fill(uint32_t id, const void *now, const buffer_list *in, const void *in_time, buffer_list *out, const void *out_time, void *client) {
    if (id == device && now && in && !in->count && out->count == 1 && out->buffers[0].channels == 2 && out->buffers[0].size)
        __atomic_add_fetch((int *)client, 1, __ATOMIC_RELAXED);
    memset(out->buffers[0].data, 0, out->buffers[0].size);
    return 0;
}

int main(void) {
    const address output = {'dOut', 'glob', 0};
    uint32_t size = sizeof device;
    int calls = 0;
    void *id = NULL;
    setenv("BITTEN_AUDIO_NULL", "1", 1);
    CHECK(!AudioObjectGetPropertyData(1, &output, 0, NULL, &size, &device) && device);
    CHECK(AudioDeviceCreateIOProcID(0, fill, &calls, &id) && !id);
    CHECK(!AudioDeviceCreateIOProcID(device, fill, &calls, &id) && id && !calls);
    CHECK(!AudioDeviceStart(device, id));
    for (int i = 0; i < 500 && __atomic_load_n(&calls, __ATOMIC_RELAXED) < 3; i++) usleep(10000);
    CHECK(!AudioDeviceStop(device, id));
    int stopped = __atomic_load_n(&calls, __ATOMIC_RELAXED);
    CHECK(stopped >= 3);
    usleep(50000);
    CHECK(__atomic_load_n(&calls, __ATOMIC_RELAXED) == stopped && !AudioDeviceDestroyIOProcID(device, id));
    printf("audio ioproc ok\n");
    return 0;
}
