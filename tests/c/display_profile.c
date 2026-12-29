/* A display's UUID stays the same, and ColorSync knows its profile's file. */
#include "darwin.h"

typedef const void *Ref;
int open(const char *, int, ...);
long read(int, void *, unsigned long);
Ref CGDisplayCreateUUIDFromDisplayID(uint32_t), ColorSyncDeviceCopyDeviceInfo(Ref, Ref), CFDictionaryGetValue(Ref, Ref), CFUUIDCreate(Ref);
uint32_t CGMainDisplayID(void), CGDisplayGetDisplayIDFromUUID(Ref);
unsigned char CFEqual(Ref, Ref), CFURLGetFileSystemRepresentation(Ref, unsigned char, char *, long);
extern Ref kColorSyncDisplayDeviceClass, kColorSyncFactoryProfiles, kColorSyncCustomProfiles, kColorSyncDeviceDefaultProfileID, kColorSyncDeviceProfileURL;

int main(void) {
    Ref uuid = CGDisplayCreateUUIDFromDisplayID(CGMainDisplayID());
    CHECK(uuid && CFEqual(uuid, CGDisplayCreateUUIDFromDisplayID(CGMainDisplayID())) && CGDisplayGetDisplayIDFromUUID(uuid) == CGMainDisplayID());
    CHECK(!CGDisplayCreateUUIDFromDisplayID(77) && !CGDisplayGetDisplayIDFromUUID(CFUUIDCreate(NULL)));

    Ref info = ColorSyncDeviceCopyDeviceInfo(kColorSyncDisplayDeviceClass, uuid);
    CHECK(info && !CFDictionaryGetValue(info, kColorSyncCustomProfiles)); /* nobody chose another */
    Ref profiles = CFDictionaryGetValue(info, kColorSyncFactoryProfiles);
    Ref profile = CFDictionaryGetValue(profiles, CFDictionaryGetValue(profiles, kColorSyncDeviceDefaultProfileID));
    char path[1024], head[40];
    CHECK(CFURLGetFileSystemRepresentation(CFDictionaryGetValue(profile, kColorSyncDeviceProfileURL), 1, path, sizeof path));
    int fd = open(path, 0);
    CHECK(fd >= 0 && read(fd, head, 40) == 40 && !memcmp(head + 12, "mntrRGB XYZ ", 12) && !memcmp(head + 36, "acsp", 4));
    CHECK(!ColorSyncDeviceCopyDeviceInfo(kColorSyncDisplayDeviceClass, CFUUIDCreate(NULL)) && !ColorSyncDeviceCopyDeviceInfo(kColorSyncFactoryProfiles, uuid));
    puts("display profile ok");
    return 0;
}
