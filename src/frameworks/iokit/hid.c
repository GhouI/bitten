/* IOKit's HID manager and the ForceFeedback framework, on a machine with no
 * game controllers: a manager opens and finds nothing, so the calls that take
 * a device or an element have nothing to act on. */
#include <stdbool.h>
#include <stddef.h>

#include "../corefoundation/cf.h"

enum { NO_DEVICE = (int32_t)0xe00002c0, FF_NOT_REGISTERED = (int32_t)0x80040154 };

struct manager { struct cf_object base; };
static const struct cf_ops manager_ops = {NULL, NULL, NULL, NULL};

static struct manager *d_IOHIDManagerCreate(const void *allocator, uint32_t options) {
    (void)options;
    return cf_alloc(allocator, sizeof(struct manager), CF_CG_EVENT, &manager_ops);
}
DX_FN(IOHIDManagerCreate);
static void *d_IOHIDManagerCopyDevices(struct manager *m) {
    void *(*create)(const void *, const void **, CFIndex, const void *) = dx_registry_lookup("_CFSetCreate");
    return m && create ? create(NULL, NULL, 0, dx_registry_lookup("_kCFTypeSetCallBacks")) : NULL;
}
DX_FN(IOHIDManagerCopyDevices);

static long succeed(void) { return 0; }
static int32_t no_device(void) { return NO_DEVICE; }
static int32_t no_force_feedback(void) { return FF_NOT_REGISTERED; }
#define SUCCEED(name) DX_EXPORT("_" #name, succeed)
SUCCEED(IOHIDManagerOpen);
SUCCEED(IOHIDManagerClose);
SUCCEED(IOHIDManagerSetDeviceMatching);
SUCCEED(IOHIDManagerSetDeviceMatchingMultiple);
SUCCEED(IOHIDManagerSetInputValueMatching);
SUCCEED(IOHIDManagerSetInputValueMatchingMultiple);
SUCCEED(IOHIDManagerRegisterDeviceMatchingCallback);
SUCCEED(IOHIDManagerRegisterDeviceRemovalCallback);
SUCCEED(IOHIDManagerRegisterInputReportCallback);
SUCCEED(IOHIDManagerRegisterInputValueCallback);
SUCCEED(IOHIDManagerScheduleWithRunLoop);
SUCCEED(IOHIDManagerUnscheduleFromRunLoop);
SUCCEED(IOHIDManagerGetProperty);
SUCCEED(IOHIDManagerSetProperty);

/* Null, zero or nothing for a device, element or value that does not exist. */
SUCCEED(IOHIDDeviceCreate);
SUCCEED(IOHIDDeviceClose);
SUCCEED(IOHIDDeviceConformsTo);
SUCCEED(IOHIDDeviceCopyMatchingElements);
SUCCEED(IOHIDDeviceGetProperty);
SUCCEED(IOHIDDeviceSetProperty);
SUCCEED(IOHIDDeviceGetService);
SUCCEED(IOHIDDeviceRegisterInputReportCallback);
SUCCEED(IOHIDDeviceRegisterInputValueCallback);
SUCCEED(IOHIDDeviceRegisterRemovalCallback);
SUCCEED(IOHIDDeviceScheduleWithRunLoop);
SUCCEED(IOHIDDeviceUnscheduleFromRunLoop);
SUCCEED(IOHIDElementGetChildren);
SUCCEED(IOHIDElementGetCookie);
SUCCEED(IOHIDElementGetDevice);
SUCCEED(IOHIDElementGetLogicalMax);
SUCCEED(IOHIDElementGetLogicalMin);
SUCCEED(IOHIDElementGetName);
SUCCEED(IOHIDElementGetParent);
SUCCEED(IOHIDElementGetPhysicalMax);
SUCCEED(IOHIDElementGetPhysicalMin);
SUCCEED(IOHIDElementGetReportCount);
SUCCEED(IOHIDElementGetReportID);
SUCCEED(IOHIDElementGetReportSize);
SUCCEED(IOHIDElementGetType);
SUCCEED(IOHIDElementGetUsage);
SUCCEED(IOHIDElementGetUsagePage);
SUCCEED(IOHIDValueGetBytePtr);
SUCCEED(IOHIDValueGetElement);
SUCCEED(IOHIDValueGetIntegerValue);
SUCCEED(IOHIDValueGetLength);
SUCCEED(IOHIDValueGetTimeStamp);
#define NO_DEVICE_FOR(name) DX_EXPORT("_" #name, no_device)
NO_DEVICE_FOR(IOHIDDeviceOpen);
NO_DEVICE_FOR(IOHIDDeviceGetReport);
NO_DEVICE_FOR(IOHIDDeviceSetReport);
NO_DEVICE_FOR(IOHIDDeviceGetValue);
NO_DEVICE_FOR(IOHIDDeviceSetValue);

/* Types no object here has. */
enum { TYPE_DEVICE = 0x7f01, TYPE_ELEMENT, TYPE_VALUE };
static CFTypeID d_IOHIDManagerGetTypeID(void) { return CF_CG_EVENT; }
DX_FN(IOHIDManagerGetTypeID);
static CFTypeID d_IOHIDDeviceGetTypeID(void) { return TYPE_DEVICE; }
DX_FN(IOHIDDeviceGetTypeID);
static CFTypeID d_IOHIDElementGetTypeID(void) { return TYPE_ELEMENT; }
DX_FN(IOHIDElementGetTypeID);
static CFTypeID d_IOHIDValueGetTypeID(void) { return TYPE_VALUE; }
DX_FN(IOHIDValueGetTypeID);

/* Listening to keys everywhere is allowed: there is only this program's. */
SUCCEED(IOHIDCheckAccess);
static Boolean d_IOHIDRequestAccess(uint32_t kind) {
    (void)kind;
    return true;
}
DX_FN(IOHIDRequestAccess);

/* ---- ForceFeedback ---- */
#define NO_FORCE_FEEDBACK(name) DX_EXPORT("_" #name, no_force_feedback)
NO_FORCE_FEEDBACK(FFIsForceFeedback);
NO_FORCE_FEEDBACK(FFCreateDevice);
NO_FORCE_FEEDBACK(FFReleaseDevice);
NO_FORCE_FEEDBACK(FFDeviceCreateEffect);
NO_FORCE_FEEDBACK(FFDeviceReleaseEffect);
NO_FORCE_FEEDBACK(FFDeviceEscape);
NO_FORCE_FEEDBACK(FFDeviceGetForceFeedbackCapabilities);
NO_FORCE_FEEDBACK(FFDeviceGetForceFeedbackState);
NO_FORCE_FEEDBACK(FFDeviceGetForceFeedbackProperty);
NO_FORCE_FEEDBACK(FFDeviceSetForceFeedbackProperty);
NO_FORCE_FEEDBACK(FFDeviceSendForceFeedbackCommand);
NO_FORCE_FEEDBACK(FFDeviceSetCooperativeLevel);
NO_FORCE_FEEDBACK(FFEffectDownload);
NO_FORCE_FEEDBACK(FFEffectEscape);
NO_FORCE_FEEDBACK(FFEffectGetEffectStatus);
NO_FORCE_FEEDBACK(FFEffectGetParameters);
NO_FORCE_FEEDBACK(FFEffectSetParameters);
NO_FORCE_FEEDBACK(FFEffectStart);
NO_FORCE_FEEDBACK(FFEffectStop);
NO_FORCE_FEEDBACK(FFEffectUnload);
