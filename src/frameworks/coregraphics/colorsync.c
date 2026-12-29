/* ColorSync: the devices that have profiles, of which there are none here:
 * the display is taken to be sRGB, and no profile is installed for it. */
#include "cg.h"

/* The values are those the public header gives beside each name. */
#define KEYS(X)                                                                                             \
    X(kColorSyncDisplayDeviceClass, "mntr") X(kColorSyncDeviceDefaultProfileID, "DeviceDefaultProfileID")   \
    X(kColorSyncDeviceProfileURL, "DeviceProfileURL") X(kColorSyncFactoryProfiles, "FactoryProfiles")       \
    X(kColorSyncCustomProfiles, "CustomProfiles")
#define DECLARE(name, value) static const void *d_##name; DX_EXPORT("_" #name, &d_##name);
KEYS(DECLARE)
__attribute__((constructor)) static void colorsync_keys(void) {
#define MAKE(name, value) d_##name = d___CFStringMakeConstantString(value);
    KEYS(MAKE)
}

static void d_ColorSyncIterateDeviceProfiles(void *callback, void *context) {}
DX_FN(ColorSyncIterateDeviceProfiles);
/* NULL for a device that is not registered. */
static const void *d_ColorSyncDeviceCopyDeviceInfo(const void *device_class, const void *device) { return NULL; }
DX_FN(ColorSyncDeviceCopyDeviceInfo);
