/* CFUserNotification. */
#define _GNU_SOURCE

#include "cf_internal.h"

/* The alert is AppKit's (frameworks/AppKit/HITheme.m), which a program that
 * only asks for one has not loaded. */
static int32_t d_CFUserNotificationDisplayAlert(double timeout, unsigned long flags, const void *icon, const void *sound, const void *strings,
                                                const void *header, const void *message, const void *button, const void *alternate,
                                                const void *other, unsigned long *response) {
    void *(*open)(const char *, int) = (void *(*)(const char *, int))dx_registry_lookup("_dlopen");
    void *(*find)(void *, const char *) = (void *(*)(void *, const char *))dx_registry_lookup("_dlsym");
    void *appkit = open("/System/Library/Frameworks/AppKit.framework/AppKit", 1);
    __typeof__(&d_CFUserNotificationDisplayAlert) show =
        appkit ? (__typeof__(show))find(appkit, "CFUserNotificationDisplayAlert") : NULL;
    if (!show || show == d_CFUserNotificationDisplayAlert) return -1;
    return show(timeout, flags, icon, sound, strings, header, message, button, alternate, other, response);
}
DX_FN(CFUserNotificationDisplayAlert);
