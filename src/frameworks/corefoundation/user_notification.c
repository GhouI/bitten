/* CFUserNotification. The alerts are AppKit's (frameworks/AppKit/
 * CFUserNotification.m), which a program that only asks for one has not
 * loaded. */
#define _GNU_SOURCE

#include "cf_internal.h"

static void *in_appkit(const char *name, const void *mine) {
    void *(*open)(const char *, int) = (void *(*)(const char *, int))dx_registry_lookup("_dlopen");
    void *(*find)(void *, const char *) = (void *(*)(void *, const char *))dx_registry_lookup("_dlsym");
    void *appkit = open("/System/Library/Frameworks/AppKit.framework/AppKit", 1);
    void *f = appkit ? find(appkit, name) : NULL;
    return f == mine ? NULL : f;
}
#define FORWARD(result, name, missing, params, ...)                             \
    static result d_##name params {                                             \
        result(*f) params = (result(*) params)in_appkit(#name, (void *)d_##name); \
        return f ? f(__VA_ARGS__) : (result)(missing);                          \
    }                                                                           \
    DX_FN(name)
typedef const void *Ref;

FORWARD(CFTypeID, CFUserNotificationGetTypeID, 0, (void));
FORWARD(void *, CFUserNotificationCreate, 0, (Ref allocator, double timeout, unsigned long flags, int32_t *error, Ref description),
        allocator, timeout, flags, error, description);
FORWARD(int32_t, CFUserNotificationReceiveResponse, -1, (Ref n, double timeout, unsigned long *response), n, timeout, response);
FORWARD(Ref, CFUserNotificationGetResponseValue, 0, (Ref n, Ref key, CFIndex index), n, key, index);
FORWARD(Ref, CFUserNotificationGetResponseDictionary, 0, (Ref n), n);
FORWARD(int32_t, CFUserNotificationUpdate, -1, (Ref n, double timeout, unsigned long flags, Ref description), n, timeout, flags, description);
FORWARD(int32_t, CFUserNotificationCancel, -1, (Ref n), n);
FORWARD(void *, CFUserNotificationCreateRunLoopSource, 0, (Ref allocator, Ref n, void *callback, CFIndex order), allocator, n, callback, order);
FORWARD(int32_t, CFUserNotificationDisplayNotice, -1,
        (double timeout, unsigned long flags, Ref icon, Ref sound, Ref strings, Ref header, Ref message, Ref button),
        timeout, flags, icon, sound, strings, header, message, button);
FORWARD(int32_t, CFUserNotificationDisplayAlert, -1,
        (double timeout, unsigned long flags, Ref icon, Ref sound, Ref strings, Ref header, Ref message, Ref button, Ref alternate, Ref other,
         unsigned long *response),
        timeout, flags, icon, sound, strings, header, message, button, alternate, other, response);
