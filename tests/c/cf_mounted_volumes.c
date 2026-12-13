/* CoreFoundation mounted volume enumeration and CFURL resource properties. */
#include "darwin.h"

typedef const void *Ref;

Ref CFStringCreateWithCString(Ref, const char *, unsigned);
Ref CFURLCreateWithFileSystemPath(Ref, Ref, long, uint8_t);
Ref CFURLEnumeratorCreateForMountedVolumes(Ref, unsigned long, Ref);
long CFURLEnumeratorGetNextURL(Ref, Ref *, Ref *);
unsigned long CFURLEnumeratorGetTypeID(void);
uint8_t CFURLGetFileSystemRepresentation(Ref, uint8_t, uint8_t *, long);
uint8_t CFURLCopyResourcePropertyForKey(Ref, Ref, void *, Ref *);
unsigned long CFGetTypeID(Ref), CFBooleanGetTypeID(void), CFStringGetTypeID(void);
uint8_t CFBooleanGetValue(Ref);
const char *CFStringGetCStringPtr(Ref, unsigned);
void CFRelease(Ref);
extern const Ref kCFURLNameKey, kCFURLIsDirectoryKey, kCFURLIsVolumeKey, kCFURLIsPackageKey;
extern const Ref kCFURLVolumeLocalizedNameKey, kCFURLVolumeNameKey, kCFURLVolumeIsLocalKey;
extern const Ref kCFURLVolumeIsEjectableKey, kCFURLVolumeIsReadOnlyKey;

int main(void) {
    Ref e = CFURLEnumeratorCreateForMountedVolumes(NULL, 2 /* SkipInvisibles */, NULL);
    CHECK(e != NULL && CFGetTypeID(e) == CFURLEnumeratorGetTypeID());
    CHECK(kCFURLVolumeLocalizedNameKey && kCFURLVolumeIsLocalKey &&
          kCFURLVolumeLocalizedNameKey != kCFURLVolumeIsLocalKey);

    Ref url = NULL;
    int found_root = 0;
    long result;
    while ((result = CFURLEnumeratorGetNextURL(e, &url, NULL)) == 1) {
        uint8_t path[4096];
        CHECK(CFURLGetFileSystemRepresentation(url, 0, path, sizeof path));
        /* Hidden virtual filesystems should be skipped when SkipInvisibles is set. */
        CHECK(strcmp((char *)path, "/proc") != 0 && strcmp((char *)path, "/sys") != 0 &&
              strcmp((char *)path, "/dev") != 0);
        if (!strcmp((char *)path, "/")) {
            Ref name = NULL, vname = NULL, local = NULL, eject = NULL, is_vol = NULL, is_dir = NULL;
            CHECK(CFURLCopyResourcePropertyForKey(url, kCFURLVolumeLocalizedNameKey, &name, NULL));
            CHECK(name && CFGetTypeID(name) == CFStringGetTypeID());
            CHECK(!strcmp(CFStringGetCStringPtr(name, 0x08000100), "/"));
            CHECK(CFURLCopyResourcePropertyForKey(url, kCFURLVolumeNameKey, &vname, NULL) && vname);
            CHECK(CFURLCopyResourcePropertyForKey(url, kCFURLVolumeIsLocalKey, &local, NULL));
            CHECK(local && CFGetTypeID(local) == CFBooleanGetTypeID());
            CHECK(CFURLCopyResourcePropertyForKey(url, kCFURLVolumeIsEjectableKey, &eject, NULL));
            CHECK(eject && CFGetTypeID(eject) == CFBooleanGetTypeID() && !CFBooleanGetValue(eject));
            CHECK(CFURLCopyResourcePropertyForKey(url, kCFURLIsVolumeKey, &is_vol, NULL));
            CHECK(is_vol && CFBooleanGetValue(is_vol));
            CHECK(CFURLCopyResourcePropertyForKey(url, kCFURLIsDirectoryKey, &is_dir, NULL));
            CHECK(is_dir && CFBooleanGetValue(is_dir));
            /* Passing NULL value out-pointer succeeds without leaking. */
            CHECK(CFURLCopyResourcePropertyForKey(url, kCFURLVolumeIsReadOnlyKey, NULL, NULL));
            CFRelease(name);
            CFRelease(vname);
            CFRelease(local);
            CFRelease(eject);
            CFRelease(is_vol);
            CFRelease(is_dir);
            found_root = 1;
        }
    }
    CFRelease(e);
    CHECK(result == 2 && found_root);

    /* Non-existent path returns false and populates CFErrorRef. */
    Ref missing_s = CFStringCreateWithCString(NULL, "/nonexistent-bitten-volume-check", 0x08000100);
    Ref missing_url = CFURLCreateWithFileSystemPath(NULL, missing_s, 0, 0);
    CFRelease(missing_s);
    Ref out = NULL, err = NULL;
    CHECK(!CFURLCopyResourcePropertyForKey(missing_url, kCFURLNameKey, &out, &err));
    CHECK(out == NULL && err != NULL);
    CFRelease(err);
    CFRelease(missing_url);

    puts("CF mounted volumes ok");
    return 0;
}
