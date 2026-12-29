/* ColorSync's record of a display: its class and UUID, and where the file with
 * its profile is. The one display shows sRGB; the profile is written when it
 * is first asked for, into the user's caches. */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

#include <string.h>
#include "cg.h"

#define KEYS(X) \
    X(kColorSyncDisplayDeviceClass, "mntr") X(kColorSyncDeviceClass, "DeviceClass") X(kColorSyncDeviceID, "DeviceID") \
    X(kColorSyncDeviceDescription, "DeviceDescription") X(kColorSyncFactoryProfiles, "FactoryProfiles") X(kColorSyncCustomProfiles, "CustomProfiles") \
    X(kColorSyncDeviceDefaultProfileID, "DeviceDefaultProfileID") X(kColorSyncDeviceProfileURL, "DeviceProfileURL")
#define DECLARE(name, value) static const void *d_##name; DX_EXPORT("_" #name, &d_##name);
KEYS(DECLARE)
__attribute__((constructor)) static void keys(void) {
#define INITIALIZE(name, value) d_##name = d___CFStringMakeConstantString(value);
    KEYS(INITIALIZE)
}

/* The profile's file, there from now on; NULL when it cannot be written. */
static const void *profile_url(void) {
    const char *home = getenv("HOME");
    char path[1024], fresh[1056];
    if (!home || snprintf(path, sizeof path, "%s/Library/Caches/com.apple.colorsync/display.icc", home) >= (int)sizeof path) return NULL;
    if (access(path, R_OK)) {
        for (char *p = path + strlen(home) + 1; (p = strchr(p, '/')); *p++ = '/') {
            *p = 0;
            int failed = mkdir(path, 0755) && errno != EEXIST;
            if (failed) return NULL;
        }
        const struct cf_data *(*icc)(const void *) = dx_registry_lookup("_CGColorSpaceCopyICCData");
        const void *(*named)(const void *) = dx_registry_lookup("_CGColorSpaceCreateWithName");
        const void **srgb = dx_registry_lookup("_kCGColorSpaceSRGB");
        const void *space = named(*srgb);
        const struct cf_data *data = icc(space);
        d_CFRelease(space);
        snprintf(fresh, sizeof fresh, "%s.%d", path, (int)getpid());
        FILE *f = data ? fopen(fresh, "wb") : NULL;
        size_t size = data ? (size_t)d_CFDataGetLength(data) : 0;
        int written = f && fwrite(d_CFDataGetBytePtr(data), 1, size, f) == size;
        written = f && !fclose(f) && written && !rename(fresh, path);
        if (data) d_CFRelease(data);
        if (!written) return NULL;
    }
    const void *(*url)(const void *, const uint8_t *, CFIndex, Boolean) = dx_registry_lookup("_CFURLCreateFromFileSystemRepresentation");
    return url(NULL, (const uint8_t *)path, (CFIndex)strlen(path), 0);
}

static struct cf_dict *dictionary(void) {
    struct cf_dict *(*make)(const void *, CFIndex, const void *, const void *) = dx_registry_lookup("_CFDictionaryCreateMutable");
    return make(NULL, 0, dx_registry_lookup("_kCFTypeDictionaryKeyCallBacks"), dx_registry_lookup("_kCFTypeDictionaryValueCallBacks"));
}
static void set(struct cf_dict *d, const void *key, const void *value) {
    void (*put)(struct cf_dict *, const void *, const void *) = dx_registry_lookup("_CFDictionarySetValue");
    put(d, key, value);
}
static const void *d_ColorSyncDeviceCopyDeviceInfo(const void *class, const void *id) {
    uint32_t (*display)(const void *) = dx_registry_lookup("_CGDisplayGetDisplayIDFromUUID");
    if (!class || !d_CFEqual(class, d_kColorSyncDisplayDeviceClass) || !id || !display(id)) return NULL;
    struct cf_dict *info = dictionary(), *profiles = dictionary(), *profile = dictionary();
    set(info, d_kColorSyncDeviceClass, class);
    set(info, d_kColorSyncDeviceID, id);
    set(info, d_kColorSyncDeviceDescription, d___CFStringMakeConstantString("Display"));
    const void *url = profile_url(), *one = d___CFStringMakeConstantString("1");
    if (url) {
        set(profile, d_kColorSyncDeviceProfileURL, url);
        set(profiles, d_kColorSyncDeviceDefaultProfileID, one);
        set(profiles, one, profile);
        d_CFRelease(url);
    }
    set(info, d_kColorSyncFactoryProfiles, profiles);
    d_CFRelease(profile);
    d_CFRelease(profiles);
    return info;
}
DX_FN(ColorSyncDeviceCopyDeviceInfo);
