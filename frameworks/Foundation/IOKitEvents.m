/* IOKit's event side: notification ports, power changes and HID devices.
 * The registry is fixed and the machine never sleeps under a program here,
 * so ports are real but stay silent, matching reports the services that
 * exist already, and the HID manager finds no devices. */
#import <Foundation/Foundation.h>
#include <stdlib.h>

typedef uint32_t io_object_t;
enum { kIOReturnSuccess = 0, kIOReturnBadArgument = (int)0xe00002c2, kIOReturnNotFound = (int)0xe00002f0 };
extern int IOServiceGetMatchingServices(uint32_t main, CFDictionaryRef matching, io_object_t *iterator);
extern int mach_port_allocate(uint32_t task, uint32_t right, uint32_t *name);
extern int mach_port_mod_refs(uint32_t task, uint32_t name, uint32_t right, int delta);
extern uint32_t mach_task_self_;

struct notify_port { CFRunLoopSourceRef source; uint32_t port; };
static void nothing(void *info) {}
static struct notify_port *new_port(void) {
    struct notify_port *p = calloc(1, sizeof *p);
    CFRunLoopSourceContext context = {.perform = nothing};
    p->source = CFRunLoopSourceCreate(NULL, 0, &context);
    mach_port_allocate(mach_task_self_, 1, &p->port);
    return p;
}
struct notify_port *IONotificationPortCreate(uint32_t main) { return new_port(); }
void IONotificationPortDestroy(struct notify_port *p) {
    if (!p) return;
    CFRunLoopSourceInvalidate(p->source);
    CFRelease(p->source);
    mach_port_mod_refs(mach_task_self_, p->port, 1, -1);
    free(p);
}
CFRunLoopSourceRef IONotificationPortGetRunLoopSource(struct notify_port *p) { return p ? p->source : NULL; }
uint32_t IONotificationPortGetMachPort(struct notify_port *p) { return p ? p->port : 0; }
void IONotificationPortSetDispatchQueue(struct notify_port *p, dispatch_queue_t queue) {}

int IOServiceAddMatchingNotification(struct notify_port *p, const char *type, CFDictionaryRef matching,
                                     void (*callback)(void *, io_object_t), void *context, io_object_t *iterator) {
    if (!p || !iterator) return kIOReturnBadArgument;
    *iterator = 0;
    int r = IOServiceGetMatchingServices(0, matching, iterator); /* consumes the dictionary, as this call does */
    return r == kIOReturnNotFound ? kIOReturnSuccess : r;
}
int IOServiceAddInterestNotification(struct notify_port *p, io_object_t service, const char *type,
                                     void (*callback)(void *, io_object_t, uint32_t, void *), void *context,
                                     io_object_t *notification) {
    if (!p || !service || !notification) return kIOReturnBadArgument;
    *notification = 0;
    return kIOReturnSuccess;
}

/* The root power domain: a connection that never hears of a change. */
#define ROOT_POWER 0x7ffffff0u
io_object_t IORegisterForSystemPower(void *context, struct notify_port **p,
                                     void (*callback)(void *, io_object_t, uint32_t, void *), io_object_t *notifier) {
    if (!p || !notifier) return 0;
    *p = new_port();
    *notifier = 0;
    return ROOT_POWER;
}
int IODeregisterForSystemPower(io_object_t *notifier) { return kIOReturnSuccess; }
int IOAllowPowerChange(io_object_t root, intptr_t change) { return kIOReturnSuccess; }
int IOCancelPowerChange(io_object_t root, intptr_t change) { return kIOReturnSuccess; }
/* Reported only while the processor is being held back. */
int IOPMCopyCPUPowerStatus(CFDictionaryRef *status) {
    if (status) *status = NULL;
    return kIOReturnNotFound;
}

@interface BNHIDManager : NSObject
@end
@implementation BNHIDManager
@end
void *IOHIDManagerCreate(CFAllocatorRef allocator, uint32_t options) {
    return (__bridge_retained void *)[BNHIDManager new];
}
CFTypeID IOHIDManagerGetTypeID(void) {
    static void *any;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ any = IOHIDManagerCreate(NULL, 0); });
    return CFGetTypeID(any);
}
int IOHIDManagerOpen(void *m, uint32_t options) { return kIOReturnSuccess; }
int IOHIDManagerClose(void *m, uint32_t options) { return kIOReturnSuccess; }
void IOHIDManagerSetDeviceMatching(void *m, CFDictionaryRef matching) {}
void IOHIDManagerSetDeviceMatchingMultiple(void *m, CFArrayRef matching) {}
CFSetRef IOHIDManagerCopyDevices(void *m) { return NULL; }
void IOHIDManagerRegisterDeviceMatchingCallback(void *m, void *callback, void *context) {}
void IOHIDManagerRegisterDeviceRemovalCallback(void *m, void *callback, void *context) {}
void IOHIDManagerRegisterInputValueCallback(void *m, void *callback, void *context) {}
void IOHIDManagerRegisterInputReportCallback(void *m, void *callback, void *context) {}
void IOHIDManagerScheduleWithRunLoop(void *m, CFRunLoopRef loop, CFStringRef mode) {}
void IOHIDManagerUnscheduleFromRunLoop(void *m, CFRunLoopRef loop, CFStringRef mode) {}
/* Nobody is asked: listening to devices that do not exist is granted. */
int IOHIDCheckAccess(int request) { return 0; }
Boolean IOHIDRequestAccess(int request) { return true; }
void *IOHIDDeviceCreate(CFAllocatorRef allocator, io_object_t service) { return NULL; }
