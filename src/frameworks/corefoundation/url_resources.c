/* What CFURL knows of files: resource properties and mounted volumes. */
#define _GNU_SOURCE
#include <errno.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/statvfs.h>
#include <sys/sysmacros.h>
#include <sys/xattr.h>
#include <unistd.h>

#include "dx_objc.h"
#include "cf_internal.h"

struct cf_volume_enumerator {
    struct cf_object head;
    struct cf_url **urls;
    size_t count, index, capacity;
    int skip_hidden, failed;
};

static void volume_enum_destroy(void *object) {
    struct cf_volume_enumerator *e = object;
    for (size_t i = 0; i < e->count; i++) d_CFRelease(e->urls[i]);
    free(e->urls);
}
static const struct cf_ops volume_enum_ops = { .destroy = volume_enum_destroy };
CF_TYPE_ID(CFURLEnumerator, CF_URL_ENUMERATOR);

static int add_volume(const char *path, int hidden, int local, void *context) {
    (void)local;
    struct cf_volume_enumerator *e = context;
    if (hidden && e->skip_hidden) return 1;
    struct cf_url *url = cf_file_url(e->head.allocator, path, 1, NULL);
    if (!url) { e->failed = 1; return 0; }
    for (size_t i = 0; i < e->count; i++) {
        if (d_CFEqual(url, e->urls[i])) { d_CFRelease(url); return 1; }
    }
    if (e->count == e->capacity) {
        size_t cap = e->capacity ? 2 * e->capacity : 8;
        struct cf_url **new_urls = realloc(e->urls, cap * sizeof *new_urls);
        if (!new_urls) {
            d_CFRelease(url);
            e->failed = 1;
            return 0;
        }
        e->urls = new_urls;
        e->capacity = cap;
    }
    e->urls[e->count++] = url;
    return 1;
}

static struct cf_volume_enumerator *d_CFURLEnumeratorCreateForMountedVolumes(
    const void *allocator, unsigned long options, const struct cf_array *property_keys) {
    /* Metadata is queried on demand via CFURLCopyResourcePropertyForKey. */
    (void)property_keys;
    struct cf_volume_enumerator *e = cf_alloc(allocator, sizeof *e, CF_URL_ENUMERATOR, &volume_enum_ops);
    if (!e) return NULL;
    e->skip_hidden = (options & (1UL << 1)) != 0; /* kCFURLEnumeratorSkipInvisibles */
    if (dx_visit_directory_mounts(add_volume, e) < 0 || e->failed) {
        d_CFRelease(e);
        return NULL;
    }
    return e;
}
DX_FN(CFURLEnumeratorCreateForMountedVolumes);

static CFIndex d_CFURLEnumeratorGetNextURL(struct cf_volume_enumerator *e,
                                           const struct cf_url **url, const void **error) {
    enum { enum_success = 1, enum_end = 2 };
    if (error) *error = NULL;
    if (url) *url = NULL;
    if (!e || !cf_is_cf(e) || d_CFGetTypeID(e) != CF_URL_ENUMERATOR || e->index >= e->count)
        return enum_end;
    if (url) *url = e->urls[e->index];
    ++e->index;
    return enum_success;
}
DX_FN(CFURLEnumeratorGetNextURL);

struct found_volume {
    const char *url_path;
    char *root;
    size_t length;
    int local;
};

static int find_volume(const char *path, int hidden, int local, void *arg) {
    (void)hidden;
    struct found_volume *found = arg;
    size_t n = strlen(path);
    if (n <= found->length || strncmp(path, found->url_path, n) != 0 ||
        (n != 1 && found->url_path[n] != '/' && found->url_path[n] != '\0'))
        return 1;
    char *root = strdup(path);
    if (!root) return 0;
    free(found->root);
    found->root = root;
    found->length = n;
    found->local = local;
    return 1;
}

static Boolean path_is_package_ext(const char *name) {
    const char *dot = strrchr(name, '.');
    if (!dot || !dot[1]) return 0;
    const char *ext = dot + 1;
    static const char *const exts[] = {
        "app", "appex", "bundle", "framework", "kext", "plugin", "xpc"
    };
    for (size_t i = 0; i < sizeof exts / sizeof *exts; i++)
        if (!strcasecmp(ext, exts[i])) return 1;
    return 0;
}

static bool ignores_case(const char *host_path) {
    struct statfs fs;
    if (statfs(host_path, &fs)) return false;
    switch ((uint32_t)fs.f_type) {
    case 0x4d44:                                           /* FAT */
    case 0x2011bab0:                                       /* exFAT */
    case 0x517b: case 0xff534d42: case 0xfe534d42:         /* SMB */
    case 0x4244: case 0x482b:                              /* HFS, HFS+ */
        return true;
    }
    return false;
}

/* Whether the disk under a file is one with removable media: the kernel says
 * so of the whole disk, which a partition is a directory of. */
static bool on_removable_disk(dev_t device) {
    char path[96], answer = '0';
    for (int up = 0; up < 2; up++) {
        snprintf(path, sizeof path, "/sys/dev/block/%u:%u/%sremovable", major(device), minor(device), up ? "../" : "");
        FILE *f = fopen(path, "re");
        if (!f) continue;
        answer = (char)getc(f);
        fclose(f);
        break;
    }
    return answer == '1';
}

/* Whether that disk is inside the machine: 1, 0 when it is on USB, FireWire or
 * a card reader, -1 when there is no disk to ask about. */
static int on_internal_disk(dev_t device) {
    char path[64], where[PATH_MAX];
    snprintf(path, sizeof path, "/sys/dev/block/%u:%u", major(device), minor(device));
    if (!realpath(path, where) || strstr(where, "/devices/virtual/")) return -1;
    return !strstr(where, "/usb") && !strstr(where, "/firewire") && !strstr(where, "/mmc_host/");
}

/* Finder's flags of a file: hidden, and shown without its extension. */
enum { FINDER_EXTENSION_HIDDEN = 0x0010, FINDER_INVISIBLE = 0x4000 };
static unsigned finder_flags(const char *host_path) {
    uint8_t info[32];
    return getxattr(host_path, "user.com.apple.FinderInfo", info, sizeof info) < 10 ? 0 : (unsigned)info[8] << 8 | info[9];
}

static Boolean d_CFURLCopyResourcePropertyForKey(const struct cf_url *url,
                                                 const struct cf_string *key,
                                                 const void **value,
                                                 const void **error) {
    if (value) *value = NULL;
    if (error) *error = NULL;
    key = CF_STR(key);
    if (!url || !key || !cf_is_cf(url) || d_CFGetTypeID(url) != CF_URL) {
        if (error) *error = d_CFErrorCreate(NULL, d_kCFErrorDomainPOSIX, dx_errno_to_darwin(EINVAL), NULL);
        return 0;
    }

    char *path = cf_url_path(url, 1);
    if (!path || path[0] != '/') {
        free(path);
        if (error) *error = d_CFErrorCreate(NULL, d_kCFErrorDomainPOSIX, dx_errno_to_darwin(EINVAL), NULL);
        return 0;
    }
    size_t plen = strlen(path);
    while (plen > 1 && path[plen - 1] == '/') path[--plen] = '\0';

    char mapped[PATH_MAX];
    const char *host_path = dx_path(path, mapped, sizeof mapped);
    struct stat lst, st;
    if (lstat(host_path, &lst) != 0) {
        int err = errno;
        free(path);
        if (error) *error = d_CFErrorCreate(NULL, d_kCFErrorDomainPOSIX, dx_errno_to_darwin(err), NULL);
        return 0;
    }
    if (stat(host_path, &st) != 0) st = lst;

    const char *slash = strrchr(path, '/');
    const char *basename = (slash && slash[1]) ? slash + 1 : path;
    Boolean handled = 1;
    const void *result = NULL;

    if (d_CFEqual(key, d_kCFURLNameKey) || d_CFEqual(key, d_kCFURLLocalizedNameKey)) {
        const char *dot = strrchr(basename, '.');
        bool shorter = d_CFEqual(key, d_kCFURLLocalizedNameKey) && dot && dot != basename && finder_flags(host_path) & FINDER_EXTENSION_HIDDEN;
        result = d_CFStringCreateWithBytes(NULL, (const uint8_t *)basename, shorter ? dot - basename : (CFIndex)strlen(basename), CF_UTF8, 0);
    } else if (d_CFEqual(key, d_kCFURLIsDirectoryKey)) {
        result = d_CFRetain(S_ISDIR(st.st_mode) ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLIsRegularFileKey)) {
        result = d_CFRetain(S_ISREG(st.st_mode) ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLIsSymbolicLinkKey) || d_CFEqual(key, d_kCFURLIsAliasFileKey)) {
        result = d_CFRetain(S_ISLNK(lst.st_mode) ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLIsPackageKey)) {
        Boolean pkg = S_ISDIR(st.st_mode) && path_is_package_ext(basename);
        result = d_CFRetain(pkg ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLIsHiddenKey)) {
        result = d_CFRetain(basename[0] == '.' || finder_flags(host_path) & FINDER_INVISIBLE ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLVolumeLocalizedNameKey) || d_CFEqual(key, d_kCFURLVolumeNameKey) ||
               d_CFEqual(key, d_kCFURLVolumeIsLocalKey) || d_CFEqual(key, d_kCFURLVolumeIsEjectableKey) ||
               d_CFEqual(key, d_kCFURLVolumeIsReadOnlyKey) || d_CFEqual(key, d_kCFURLIsVolumeKey) ||
               d_CFEqual(key, d_kCFURLVolumeURLKey)) {
        char resolved[PATH_MAX];
        const char *mount_query = realpath(host_path, resolved) ? resolved : host_path;
        struct found_volume found = { .url_path = mount_query };
        dx_visit_directory_mounts(find_volume, &found);
        if (d_CFEqual(key, d_kCFURLVolumeIsReadOnlyKey)) {
            struct statvfs vfs;
            Boolean ro = statvfs(host_path, &vfs) == 0 && (vfs.f_flag & ST_RDONLY) != 0;
            result = d_CFRetain(ro ? d_kCFBooleanTrue : d_kCFBooleanFalse);
        } else if (d_CFEqual(key, d_kCFURLVolumeIsEjectableKey)) {
            result = d_CFRetain(d_kCFBooleanFalse);
        } else if (found.root) {
            if (d_CFEqual(key, d_kCFURLVolumeLocalizedNameKey) || d_CFEqual(key, d_kCFURLVolumeNameKey)) {
                const char *vname = strrchr(found.root, '/');
                if (!vname || !vname[1]) vname = found.root;
                else vname++;
                result = d_CFStringCreateWithCString(NULL, vname, CF_UTF8);
            } else if (d_CFEqual(key, d_kCFURLVolumeIsLocalKey)) {
                result = d_CFRetain(found.local ? d_kCFBooleanTrue : d_kCFBooleanFalse);
            } else if (d_CFEqual(key, d_kCFURLVolumeURLKey)) {
                result = d_CFURLCreateFromFileSystemRepresentation(NULL, (const uint8_t *)found.root,
                                                                   (CFIndex)strlen(found.root), 1);
            } else { /* kCFURLIsVolumeKey */
                Boolean is_vol = strcmp(mount_query, found.root) == 0;
                result = d_CFRetain(is_vol ? d_kCFBooleanTrue : d_kCFBooleanFalse);
            }
        }
        free(found.root);
    } else if (d_CFEqual(key, d_kCFURLVolumeTotalCapacityKey) || d_CFEqual(key, d_kCFURLVolumeAvailableCapacityKey)) {
        struct statvfs vfs;
        if (statvfs(host_path, &vfs) == 0) {
            Boolean total = d_CFEqual(key, d_kCFURLVolumeTotalCapacityKey);
            int64_t bytes = (int64_t)((total ? vfs.f_blocks : vfs.f_bavail) * vfs.f_frsize);
            result = d_CFNumberCreate(NULL, 4 /* kCFNumberSInt64Type */, &bytes);
        }
    } else if (d_CFEqual(key, d_kCFURLVolumeIsRemovableKey)) {
        result = d_CFRetain(on_removable_disk(st.st_dev) ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLVolumeIsInternalKey)) {
        int internal = on_internal_disk(st.st_dev);
        if (internal >= 0) result = d_CFRetain(internal ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLFileSecurityKey)) {
        result = cf_file_security(lst.st_uid, lst.st_gid, (uint16_t)lst.st_mode);
    } else if (d_CFEqual(key, d_kCFURLVolumeSupportsCaseSensitiveNamesKey)) {
        result = d_CFRetain(ignores_case(host_path) ? d_kCFBooleanFalse : d_kCFBooleanTrue);
    } else {
        handled = 0;
    }

    free(path);
    if (handled) {
        if (value) *value = result;
        else if (result) d_CFRelease(result);
        return 1;
    }

    /* Delegate any remaining NSURL resource keys to Foundation. */
    dx_class nsurl = cf_foundation_class("NSURL");
    Boolean (*responds)(dx_class, dx_sel) =
        (Boolean (*)(dx_class, dx_sel))dx_registry_lookup("_class_respondsToSelector");
    void (*msg)(void) = (void (*)(void))dx_registry_lookup("_objc_msgSend");
    dx_sel sel = dx_sel_register("getResourceValue:forKey:error:");
    if (nsurl && responds && msg && responds(nsurl, sel)) {
        void *ns_val = NULL, *ns_err = NULL;
        Boolean ok = ((Boolean (*)(void *, dx_sel, void **, void *, void **))msg)(
            (void *)url, sel, &ns_val, (void *)key, &ns_err);
        if (ok && value && ns_val) *value = d_CFRetain(ns_val);
        if (!ok && error && ns_err) *error = d_CFRetain(ns_err);
        return ok;
    }
    return 1;
}
DX_FN(CFURLCopyResourcePropertyForKey);

/* Keys that have no value for this file are left out. */
static struct cf_dict *d_CFURLCopyResourcePropertiesForKeys(const struct cf_url *url, const struct cf_array *keys,
                                                            const void **error) {
    if (error) *error = NULL;
    CFIndex wanted = keys ? d_CFArrayGetCount(keys) : 0, found = 0;
    const void **names = calloc((size_t)wanted * 2 + 1, sizeof *names), **values = names + wanted;
    if (!names) return NULL;
    Boolean ok = 1;
    for (CFIndex i = 0; ok && i < wanted; i++) {
        names[found] = d_CFArrayGetValueAtIndex(keys, i);
        ok = d_CFURLCopyResourcePropertyForKey(url, names[found], &values[found], error);
        if (ok && values[found]) found++;
    }
    struct cf_dict *result = ok ? d_CFDictionaryCreate(NULL, names, values, found, &d_kCFTypeDictionaryKeyCallBacks,
                                                       &d_kCFTypeDictionaryValueCallBacks) : NULL;
    while (found) d_CFRelease(values[--found]);
    free(names);
    return result;
}
DX_FN(CFURLCopyResourcePropertiesForKeys);

static Boolean d_CFURLResourceIsReachable(const struct cf_url *url, const void **error) {
    if (error) *error = NULL;
    char *path = cf_url_path(url, 0);
    if (!path) return 0;
    Boolean ok = access(path, F_OK) == 0;
    free(path);
    return ok;
}
DX_FN(CFURLResourceIsReachable);
