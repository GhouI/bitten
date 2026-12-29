/* Launch Services' shared file lists: login items, favourites, recent things.
 * Each is a property list under the user's Library, so what one program puts
 * in, another finds. Nothing here reads the login items at login. */
#include <errno.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "carbon.h"

typedef const void *CFTypeRef;
/* The lists' names are what macOS files them under; the other values their
 * constants' own names. */
#define CONSTANTS(X) \
    X(kLSSharedFileListSessionLoginItems, "com.apple.LSSharedFileList.SessionLoginItems") X(kLSSharedFileListGlobalLoginItems, "com.apple.LSSharedFileList.GlobalLoginItems") \
    X(kLSSharedFileListFavoriteItems, "com.apple.LSSharedFileList.FavoriteItems") X(kLSSharedFileListFavoriteVolumes, "com.apple.LSSharedFileList.FavoriteVolumes") \
    X(kLSSharedFileListRecentApplicationItems, "com.apple.LSSharedFileList.RecentApplications") X(kLSSharedFileListRecentDocumentItems, "com.apple.LSSharedFileList.RecentDocuments") \
    X(kLSSharedFileListLoginItemHidden, "com.apple.loginitem.HideOnLaunch") \
    X(kLSSharedFileListItemLast, "kLSSharedFileListItemLast") X(kLSSharedFileListItemBeforeFirst, "kLSSharedFileListItemBeforeFirst")
#define X(name, value) static CFTypeRef d_##name; DX_EXPORT("_" #name, &d_##name);
CONSTANTS(X)
#undef X
__attribute__((constructor)) static void constants(void) {
#define X(name, value) d_##name = d___CFStringMakeConstantString(value);
    CONSTANTS(X)
#undef X
}
#define KEY(s) ((CFTypeRef)d___CFStringMakeConstantString(s))

/* A list and an item are dictionaries: {type}, and {id, name, url, properties}. */
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static uint32_t seed = 1;                             /* goes up with every change this program makes */

static struct cf_dict *new_dict(void) { return d_CFDictionaryCreateMutable(NULL, 0, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks); }
static bool list_file(CFTypeRef list, char out[PATH_MAX], bool make) {
    char type[256];
    const char *home = getenv("HOME");
    CFTypeRef name = list && d_CFGetTypeID(list) == CF_DICTIONARY ? d_CFDictionaryGetValue(list, KEY("type")) : NULL;
    if (!name || !d_CFStringGetCString(name, type, sizeof type, CF_UTF8) || strchr(type, '/') || !home || !*home) return false;
    if (snprintf(out, PATH_MAX, "%s/Library/Application Support/com.apple.sharedfilelist/%s.plist", home, type) >= PATH_MAX) return false;
    for (char *p = out + strlen(home) + 1; make && (p = strchr(p, '/')); p++) *p = 0, mkdir(out, 0700), *p = '/';
    return true;
}
/* The items there are now, to be released. */
static struct cf_array *load(CFTypeRef list) {
    void *(*parse)(const void *, const void *, unsigned long, CFIndex *, void *) = cf_foundation_function("_CFPropertyListCreateWithData");
    char path[PATH_MAX];
    void *items = NULL;
    FILE *f = list_file(list, path, false) ? fopen(path, "re") : NULL;
    if (f) {
        struct stat st;
        char *bytes = !fstat(fileno(f), &st) && st.st_size < 1 << 24 ? malloc((size_t)st.st_size + 1) : NULL;
        size_t n = bytes ? fread(bytes, 1, (size_t)st.st_size, f) : 0;
        struct cf_data *data = n ? d_CFDataCreate(NULL, (uint8_t *)bytes, (CFIndex)n) : NULL;
        if (data && parse) items = parse(NULL, data, 2 /* all of it mutable */, NULL, NULL);
        if (data) d_CFRelease(data);
        free(bytes);
        fclose(f);
    }
    if (items && d_CFGetTypeID(items) == CF_ARRAY) return items;
    if (items) d_CFRelease(items);
    return d_CFArrayCreate(NULL, NULL, 0, &d_kCFTypeArrayCallBacks);
}
static bool store(CFTypeRef list, const void **items, CFIndex n) {
    struct cf_data *(*write_out)(const void *, const void *, CFIndex, unsigned long, void *) = cf_foundation_function("_CFPropertyListCreateData");
    char path[PATH_MAX], fresh[PATH_MAX + 32];
    if (!write_out || !list_file(list, path, true)) return false;
    struct cf_array *all = d_CFArrayCreate(NULL, items, n, &d_kCFTypeArrayCallBacks);
    struct cf_data *data = all ? write_out(NULL, all, 100 /* kCFPropertyListXMLFormat_v1_0 */, 0, NULL) : NULL;
    d_CFRelease(all);
    if (!data) return false;
    snprintf(fresh, sizeof fresh, "%s.%d", path, getpid());
    FILE *f = fopen(fresh, "we");
    size_t size = (size_t)d_CFDataGetLength(data);
    bool ok = f && fwrite(d_CFDataGetBytePtr(data), 1, size, f) == size;
    if (f && fclose(f)) ok = false;
    ok = ok && !rename(fresh, path);
    if (!ok) unlink(fresh);
    d_CFRelease(data);
    if (ok) seed++;
    return ok;
}

static CFTypeRef d_LSSharedFileListCreate(const void *allocator, CFTypeRef type, CFTypeRef options) {
    if (!type) return NULL;
    struct cf_dict *list = new_dict();
    d_CFDictionarySetValue(list, KEY("type"), type);
    return list;
}
DX_FN(LSSharedFileListCreate);
static CFTypeRef d_LSSharedFileListCopySnapshot(CFTypeRef list, uint32_t *at) {
    if (!list) return NULL;
    pthread_mutex_lock(&lock);
    struct cf_array *items = load(list);
    if (at) *at = seed;
    pthread_mutex_unlock(&lock);
    return items;
}
DX_FN(LSSharedFileListCopySnapshot);
static uint32_t d_LSSharedFileListGetSeedValue(CFTypeRef list) { return list ? seed : 0; }
DX_FN(LSSharedFileListGetSeedValue);

static int64_t item_id(CFTypeRef item) {
    int64_t id = 0;
    CFTypeRef n = item && d_CFGetTypeID(item) == CF_DICTIONARY ? d_CFDictionaryGetValue(item, KEY("id")) : NULL;
    if (n) d_CFNumberGetValue(n, 4 /* kCFNumberSInt64Type */, &id);
    return id;
}
static uint32_t d_LSSharedFileListItemGetID(CFTypeRef item) { return (uint32_t)item_id(item); }
DX_FN(LSSharedFileListItemGetID);

struct change { struct cf_dict *into; bool remove; };
static void change_property(const void *key, const void *value, void *context) {
    struct change *c = context;
    void (*take)(struct cf_dict *, const void *) = dx_registry_lookup("_CFDictionaryRemoveValue");
    if (c->remove) take(c->into, key);
    else d_CFDictionarySetValue(c->into, key, value);
}
/* Puts an item after another, at the end or at the start. One with the same
 * URL is moved there, and keeps its number and its properties. */
static CFTypeRef d_LSSharedFileListInsertItemURL(CFTypeRef list, CFTypeRef after, const struct cf_string *name, void *icon, CFTypeRef url,
                                                 CFTypeRef set, const void *const *clear) {
    CFTypeRef (*text_of)(CFTypeRef) = dx_registry_lookup("_CFURLGetString");
    struct cf_string *(*last_part)(CFTypeRef) = dx_registry_lookup("_CFURLCopyLastPathComponent");
    void (*each)(CFTypeRef, void (*)(const void *, const void *, void *), void *) = dx_registry_lookup("_CFDictionaryApplyFunction");
    CFTypeRef text = url ? text_of(url) : NULL;
    if (!list || !text) return NULL;
    struct cf_dict *item = new_dict(), *properties = new_dict();
    int64_t id = 0, highest = 0, after_id = after && after != d_kLSSharedFileListItemLast && after != d_kLSSharedFileListItemBeforeFirst ? item_id(after) : 0;
    pthread_mutex_lock(&lock);
    struct cf_array *old = load(list);
    CFIndex n = d_CFArrayGetCount(old), kept = 0;
    const void **items = calloc((size_t)n + 1, sizeof *items);
    for (CFIndex i = 0; items && i < n; i++) {
        CFTypeRef one = d_CFArrayGetValueAtIndex(old, i), its = d_CFGetTypeID(one) == CF_DICTIONARY ? d_CFDictionaryGetValue(one, KEY("url")) : NULL;
        if (!its) continue;
        if (item_id(one) > highest) highest = item_id(one);
        if (!d_CFEqual(its, text)) { items[kept++] = one; continue; }
        id = item_id(one);
        CFTypeRef had = d_CFDictionaryGetValue(one, KEY("properties"));
        if (had) each(had, change_property, &(struct change){properties, false});
    }
    if (set) each(set, change_property, &(struct change){properties, false});
    for (CFIndex i = 0; clear && i < d_CFArrayGetCount((const void *)clear); i++) change_property(d_CFArrayGetValueAtIndex((const void *)clear, i), NULL, &(struct change){properties, true});
    if (!id) id = highest + 1;
    struct cf_number *number = d_CFNumberCreate(NULL, 4, &id);
    struct cf_string *own_name = name ? NULL : last_part(url);
    d_CFDictionarySetValue(item, KEY("id"), number);
    if (name || own_name) d_CFDictionarySetValue(item, KEY("name"), name ? name : own_name);
    d_CFDictionarySetValue(item, KEY("url"), text);
    d_CFDictionarySetValue(item, KEY("properties"), properties);
    CFIndex at = after == d_kLSSharedFileListItemBeforeFirst ? 0 : kept;
    for (CFIndex i = 0; after_id && i < kept; i++) if (item_id(items[i]) == after_id) at = i + 1;
    if (items) {
        memmove(items + at + 1, items + at, (size_t)(kept - at) * sizeof *items);
        items[at] = item;
    }
    bool ok = items && store(list, items, kept + 1);
    pthread_mutex_unlock(&lock);
    free(items);
    d_CFRelease(old);
    d_CFRelease(number);
    d_CFRelease(properties);
    if (own_name) d_CFRelease(own_name);
    if (ok) return item;
    d_CFRelease(item);
    return NULL;
}
DX_FN(LSSharedFileListInsertItemURL);
static OSStatus d_LSSharedFileListItemRemove(CFTypeRef list, CFTypeRef item) {
    if (!list || !item) return paramErr;
    int64_t id = item_id(item);
    pthread_mutex_lock(&lock);
    struct cf_array *old = load(list);
    CFIndex n = d_CFArrayGetCount(old), kept = 0;
    const void **items = calloc((size_t)n + 1, sizeof *items);
    for (CFIndex i = 0; items && i < n; i++) if (item_id(items[kept] = d_CFArrayGetValueAtIndex(old, i)) != id) kept++;
    OSStatus status = !items ? memFullErr : kept == n ? paramErr : store(list, items, kept) ? noErr : -36 /* ioErr */;
    pthread_mutex_unlock(&lock);
    free(items);
    d_CFRelease(old);
    return status;
}
DX_FN(LSSharedFileListItemRemove);
static OSStatus d_LSSharedFileListRemoveAllItems(CFTypeRef list) {
    if (!list) return paramErr;
    pthread_mutex_lock(&lock);
    bool ok = store(list, NULL, 0);
    pthread_mutex_unlock(&lock);
    return ok ? noErr : -36;
}
DX_FN(LSSharedFileListRemoveAllItems);

static CFTypeRef field(CFTypeRef item, const char *name) { return item && d_CFGetTypeID(item) == CF_DICTIONARY ? d_CFDictionaryGetValue(item, KEY(name)) : NULL; }
static CFTypeRef d_LSSharedFileListItemCopyDisplayName(CFTypeRef item) {
    CFTypeRef name = field(item, "name");
    return name ? d_CFRetain(name) : NULL;
}
DX_FN(LSSharedFileListItemCopyDisplayName);
static CFTypeRef d_LSSharedFileListItemCopyProperty(CFTypeRef item, CFTypeRef name) {
    CFTypeRef all = field(item, "properties"), value = all && name ? d_CFDictionaryGetValue(all, name) : NULL;
    return value ? d_CFRetain(value) : NULL;
}
DX_FN(LSSharedFileListItemCopyProperty);
/* Where it is, which must be there still when it is a file. */
static OSStatus d_LSSharedFileListItemResolve(CFTypeRef item, uint32_t flags, CFTypeRef *out, struct fs_ref *ref) {
    CFTypeRef (*make)(const void *, CFTypeRef, CFTypeRef) = dx_registry_lookup("_CFURLCreateWithString");
    Boolean (*path_of)(CFTypeRef, Boolean, uint8_t *, CFIndex) = dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    Boolean (*make_ref)(CFTypeRef, struct fs_ref *) = dx_registry_lookup("_CFURLGetFSRef");
    char path[PATH_MAX], text[4096];
    if (out) *out = NULL;
    CFTypeRef string = field(item, "url"), url = string ? make(NULL, string, NULL) : NULL;
    if (!url) return paramErr;
    bool file = d_CFStringGetCString(string, text, sizeof text, CF_UTF8) && !strncmp(text, "file:", 5);
    OSStatus status = noErr;
    if (path_of(url, 1, (uint8_t *)path, sizeof path) && file && access(path, F_OK)) status = fnfErr;
    if (!status && ref && !make_ref(url, ref)) status = fnfErr;
    if (!status && out) *out = url;
    else d_CFRelease(url);
    return status;
}
DX_FN(LSSharedFileListItemResolve);
static CFTypeRef d_LSSharedFileListItemCopyResolvedURL(CFTypeRef item, uint32_t flags, struct cf_error **error) {
    CFTypeRef url = NULL;
    if (error) *error = NULL;
    OSStatus status = d_LSSharedFileListItemResolve(item, flags, &url, NULL);
    if (status && error) *error = d_CFErrorCreate(NULL, d_kCFErrorDomainOSStatus, status, NULL);
    return url;
}
DX_FN(LSSharedFileListItemCopyResolvedURL);
