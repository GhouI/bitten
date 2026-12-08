#include "darwin.h"

extern void *CFURLEnumeratorCreateForMountedVolumes(void *, unsigned long, void *);
extern unsigned long CFURLEnumeratorGetNextURL(void *, const void **, void **);
extern int CFURLGetFileSystemRepresentation(const void *, int, unsigned char *, long);
extern int CFURLCopyResourcePropertyForKey(const void *, const void *, const void **, void **);
extern unsigned long CFGetTypeID(const void *);
extern unsigned long CFBooleanGetTypeID(void);
extern void CFRelease(const void *);
extern const void *kCFURLVolumeLocalizedNameKey, *kCFURLVolumeIsLocalKey;

int main(void) {
    void *e = CFURLEnumeratorCreateForMountedVolumes(NULL, 2, NULL);
    if (!e || !kCFURLVolumeLocalizedNameKey || !kCFURLVolumeIsLocalKey ||
        kCFURLVolumeLocalizedNameKey == kCFURLVolumeIsLocalKey) return 1;
    const void *url;
    int found_root = 0;
    unsigned long result;
    while ((result = CFURLEnumeratorGetNextURL(e, &url, NULL)) == 1) {
        unsigned char path[4096];
        if (!CFURLGetFileSystemRepresentation(url, 0, path, sizeof(path))) return 2;
        if (!strcmp((char *)path, "/")) {
            const void *name, *local;
            if (!CFURLCopyResourcePropertyForKey(url, kCFURLVolumeLocalizedNameKey, &name, NULL) ||
                !CFURLCopyResourcePropertyForKey(url, kCFURLVolumeIsLocalKey, &local, NULL) ||
                CFGetTypeID(local) != CFBooleanGetTypeID()) return 3;
            CFRelease(name);
            CFRelease(local);
            found_root = 1;
        }
    }
    CFRelease(e);
    return result != 2 || !found_root;
}
