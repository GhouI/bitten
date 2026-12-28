/* IOKit's power side. The machine never sleeps under a program here, so a
 * connection to the root power domain is real but never hears of a change. */
#import <Foundation/Foundation.h>

typedef uint32_t io_object_t;
enum { kIOReturnSuccess = 0, kIOReturnNotFound = (int)0xe00002f0 };
#define ROOT_POWER 0x7ffffff0u
struct notify_port;
extern struct notify_port *IONotificationPortCreate(uint32_t main);

io_object_t IORegisterForSystemPower(void *context, struct notify_port **p,
                                     void (*callback)(void *, io_object_t, uint32_t, void *), io_object_t *notifier) {
    if (!p || !notifier) return 0;
    *notifier = 0;
    return (*p = IONotificationPortCreate(0)) ? ROOT_POWER : 0;
}
int IODeregisterForSystemPower(io_object_t *notifier) { return kIOReturnSuccess; }
int IOAllowPowerChange(io_object_t root, intptr_t change) { return kIOReturnSuccess; }
int IOCancelPowerChange(io_object_t root, intptr_t change) { return kIOReturnSuccess; }
/* Reported only while the processor is being held back. */
int IOPMCopyCPUPowerStatus(CFDictionaryRef *status) {
    if (status) *status = NULL;
    return kIOReturnNotFound;
}
