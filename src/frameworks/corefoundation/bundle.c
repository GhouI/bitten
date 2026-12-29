/* CoreFoundation's bundle, preference and character-set entry points
 * that sit on Foundation's classes, plus string-encoding names.
 *   - CFBundleCopyInfoDictionaryInDirectory reads Contents/Info.plist (or
 *     Info.plist, or Resources/Info.plist) with NSPropertyListSerialization;
 *   - CFBundleCopyExecutableArchitecturesForURL reads the executable's
 *     Mach-O header (thin or fat) and lists its CPU types;
 *   - CFPreferencesCopyAppValue asks NSUserDefaults (the standard ones, or
 *     a suite for another application id);
 *   - CFCharacterSetCreateWithCharactersInRange is NSCharacterSet's.
 * Foundation's objects are CF objects here (toll-free bridging). */
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#include "cf.h"
#include "dx_objc.h"

typedef void *id;

/* objc_msgSend, cast at each call to the message's signature. */
static void (*msgp)(void);
#define MSGF(ret, ...) ((ret (*)(__VA_ARGS__))msgp)
static bool have_msg(void) {
    if (!msgp) msgp = (void (*)(void))dx_registry_lookup("_objc_msgSend");
    return msgp != NULL;
}

static id send0(id target, const char *sel) {
    return target && have_msg() ? MSGF(id, id, dx_sel)(target, dx_sel_register(sel)) : NULL;
}
static id cls(const char *name) { return (id)dx_objc_lookup_class(name); }

typedef Boolean (*url_path_fn)(const void *, Boolean, uint8_t *, CFIndex);
static bool url_path(const void *url, char *buf, size_t n) {
    url_path_fn f = (url_path_fn)dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    return url && f && f(url, 1, (uint8_t *)buf, (CFIndex)n);
}

static uint8_t *read_file(const char *path, size_t *len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *b = n > 0 && n < (64 << 20) ? malloc((size_t)n) : NULL;
    if (b && fread(b, 1, (size_t)n, f) != (size_t)n) { free(b); b = NULL; }
    fclose(f);
    if (b) *len = (size_t)n;
    return b;
}

/* The first bytes of a file (a Mach-O header and its fat table). */
static uint8_t *read_head(const char *path, size_t *len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    uint8_t *b = malloc(4096);
    size_t n = fread(b, 1, 4096, f);
    fclose(f);
    if (!n) { free(b); return NULL; }
    *len = n;
    return b;
}

/* ---- bundles ---- */

static const void *plist_at(const char *path) {
    size_t n;
    uint8_t *bytes = read_file(path, &n);
    if (!bytes) return NULL;
    struct cf_data *data = d_CFDataCreate(NULL, bytes, (CFIndex)n);
    free(bytes);
    id ser = cls("NSPropertyListSerialization");
    id plist = ser && have_msg() ? MSGF(id, id, dx_sel, id, unsigned long, void *, void *)(
                                       ser, dx_sel_register("propertyListWithData:options:format:error:"), (id)data, 0,
                                       NULL, NULL)
                                 : NULL;
    d_CFRelease(data);
    return plist ? dx_objc_retain(plist) : NULL;
}

static const void *d_CFBundleCopyInfoDictionaryInDirectory(const void *bundleURL) {
    char dir[4096], path[4200];
    if (!url_path(bundleURL, dir, sizeof dir)) return NULL;
    static const char *const places[] = {"Contents/Info.plist", "Info.plist", "Resources/Info.plist", NULL};
    for (int i = 0; places[i]; i++) {
        snprintf(path, sizeof path, "%s/%s", dir, places[i]);
        const void *d = plist_at(path);
        if (d) return d;
    }
    return NULL;
}
DX_FN(CFBundleCopyInfoDictionaryInDirectory);

/* The four-character type and creator; false for a directory without any. */
static Boolean d_CFBundleGetPackageInfoInDirectory(const void *url, uint32_t *type, uint32_t *creator) {
    const struct cf_dict *info = d_CFBundleCopyInfoDictionaryInDirectory(url);
    uint32_t codes[2] = {0x424e444c /* BNDL */, 0x3f3f3f3f};
    static const char *const keys[2] = {"CFBundlePackageType", "CFBundleSignature"};
    for (int i = 0; info && i < 2; i++) {
        char text[16];
        const struct cf_string *v = d_CFDictionaryGetValue(info, d___CFStringMakeConstantString(keys[i]));
        if (!v || d_CFGetTypeID(v) != CF_STRING || !d_CFStringGetCString(CF_STR(v), text, sizeof text, CF_UTF8) || strlen(text) != 4)
            continue;
        codes[i] = 0;
        for (int k = 0; k < 4; k++) codes[i] = codes[i] << 8 | (uint8_t)text[k];
    }
    if (type) *type = info ? codes[0] : 0;
    if (creator) *creator = info ? codes[1] : 0;
    if (!info) return 0;
    d_CFRelease(info);
    return 1;
}
DX_FN(CFBundleGetPackageInfoInDirectory);

static const void *d_CFBundleCopyInfoDictionaryForURL(const void *url) {
    char path[4096];
    if (!url_path(url, path, sizeof path)) return NULL;
    size_t n = strlen(path);
    if (n > 6 && !strcmp(path + n - 6, ".plist")) return plist_at(path);
    return d_CFBundleCopyInfoDictionaryInDirectory(url);
}
DX_FN(CFBundleCopyInfoDictionaryForURL);

static uint32_t be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]; }
static uint32_t le32(const uint8_t *p) { return (uint32_t)p[3] << 24 | (uint32_t)p[2] << 16 | (uint32_t)p[1] << 8 | p[0]; }

/* The CPU types of a Mach-O file, thin or fat; a bundle's executable is
 * named by CFBundleExecutable, else the bundle's own name. */
static const void *d_CFBundleCopyExecutableArchitecturesForURL(const void *url) {
    char path[4096], exe[4400];
    if (!url_path(url, path, sizeof path)) return NULL;
    snprintf(exe, sizeof exe, "%s", path);
    size_t n = 0;
    uint8_t *b = read_head(exe, &n);
    if (!b) {
        const char *name = strrchr(path, '/');
        name = name ? name + 1 : path;
        char base[256];
        snprintf(base, sizeof base, "%.255s", name);
        char *dot = strrchr(base, '.');
        if (dot) *dot = 0;
        snprintf(exe, sizeof exe, "%s/Contents/MacOS/%s", path, base);
        b = read_head(exe, &n);
    }
    if (!b || n < 8) { free(b); return NULL; }
    int32_t types[16];
    int count = 0;
    uint32_t magic = be32(b);
    if (magic == 0xcafebabe && n >= 8) {
        uint32_t nfat = be32(b + 4);
        for (uint32_t i = 0; i < nfat && i < 16 && 8 + (i + 1) * 20 <= n; i++) types[count++] = (int32_t)be32(b + 8 + i * 20);
    } else if (le32(b) == 0xfeedfacf || le32(b) == 0xfeedface) {
        types[count++] = (int32_t)le32(b + 4);
    }
    free(b);
    if (!count) return NULL;
    const void *nums[16];
    for (int i = 0; i < count; i++) nums[i] = d_CFNumberCreate(NULL, 3, &types[i]);
    struct cf_array *a = d_CFArrayCreate(NULL, nums, count, &d_kCFTypeArrayCallBacks);
    for (int i = 0; i < count; i++) d_CFRelease(nums[i]);
    return a;
}
DX_FN(CFBundleCopyExecutableArchitecturesForURL);

/* ---- preferences ---- */

static const struct cf_string *d_kCFPreferencesCurrentApplication, *d_kCFPreferencesAnyApplication,
    *d_kCFPreferencesCurrentUser, *d_kCFPreferencesAnyUser, *d_kCFPreferencesCurrentHost, *d_kCFPreferencesAnyHost;
DX_EXPORT("_kCFPreferencesCurrentApplication", &d_kCFPreferencesCurrentApplication);
DX_EXPORT("_kCFPreferencesAnyApplication", &d_kCFPreferencesAnyApplication);
DX_EXPORT("_kCFPreferencesCurrentUser", &d_kCFPreferencesCurrentUser);
DX_EXPORT("_kCFPreferencesAnyUser", &d_kCFPreferencesAnyUser);
DX_EXPORT("_kCFPreferencesCurrentHost", &d_kCFPreferencesCurrentHost);
DX_EXPORT("_kCFPreferencesAnyHost", &d_kCFPreferencesAnyHost);
__attribute__((constructor)) static void prefs_init(void) {
    d_kCFPreferencesCurrentApplication = d___CFStringMakeConstantString("kCFPreferencesCurrentApplication");
    d_kCFPreferencesAnyApplication = d___CFStringMakeConstantString("kCFPreferencesAnyApplication");
    d_kCFPreferencesCurrentUser = d___CFStringMakeConstantString("kCFPreferencesCurrentUser");
    d_kCFPreferencesAnyUser = d___CFStringMakeConstantString("kCFPreferencesAnyUser");
    d_kCFPreferencesCurrentHost = d___CFStringMakeConstantString("kCFPreferencesCurrentHost");
    d_kCFPreferencesAnyHost = d___CFStringMakeConstantString("kCFPreferencesAnyHost");
}

static id defaults_for(const struct cf_string *app) {
    id cls_defaults = cls("NSUserDefaults");
    if (!cls_defaults) return NULL;
    if (!app || d_CFEqual(app, d_kCFPreferencesCurrentApplication) || d_CFEqual(app, d_kCFPreferencesAnyApplication))
        return send0(cls_defaults, "standardUserDefaults");
    id alloc = send0(cls_defaults, "alloc");
    id d = alloc ? MSGF(id, id, dx_sel, id)(alloc, dx_sel_register("initWithSuiteName:"), (id)app) : NULL;
    return d ? dx_objc_autorelease(d) : NULL;
}

static const void *d_CFPreferencesCopyAppValue(const struct cf_string *key, const struct cf_string *app) {
    if (!key) return NULL;
    id d = defaults_for(app);
    id v = d ? MSGF(id, id, dx_sel, id)(d, dx_sel_register("objectForKey:"), (id)key) : NULL;
    return v ? dx_objc_retain(v) : NULL;
}
DX_FN(CFPreferencesCopyAppValue);

static void d_CFPreferencesSetAppValue(const struct cf_string *key, const void *value, const struct cf_string *app) {
    id d = key ? defaults_for(app) : NULL;
    if (!d) return;
    if (value) MSGF(void, id, dx_sel, id, id)(d, dx_sel_register("setObject:forKey:"), (id)value, (id)key);
    else MSGF(void, id, dx_sel, id)(d, dx_sel_register("removeObjectForKey:"), (id)key);
}
DX_FN(CFPreferencesSetAppValue);

static Boolean d_CFPreferencesGetAppBooleanValue(const struct cf_string *key, const struct cf_string *app, Boolean *valid) {
    const void *v = d_CFPreferencesCopyAppValue(key, app);
    if (valid) *valid = v != NULL;
    if (!v) return 0;
    Boolean b = MSGF(Boolean, id, dx_sel)((id)v, dx_sel_register("boolValue"));
    d_CFRelease(v);
    return b;
}
DX_FN(CFPreferencesGetAppBooleanValue);
static CFIndex d_CFPreferencesGetAppIntegerValue(const struct cf_string *key, const struct cf_string *app, Boolean *valid) {
    const void *v = d_CFPreferencesCopyAppValue(key, app);
    Boolean number = v && MSGF(Boolean, id, dx_sel, dx_sel)((id)v, dx_sel_register("respondsToSelector:"),
                                                            dx_sel_register("integerValue"));
    CFIndex i = number ? MSGF(CFIndex, id, dx_sel)((id)v, dx_sel_register("integerValue")) : 0;
    if (valid) *valid = number;
    if (v) d_CFRelease(v);
    return i;
}
DX_FN(CFPreferencesGetAppIntegerValue);

static Boolean d_CFPreferencesAppSynchronize(const struct cf_string *app) {
    id d = defaults_for(app);
    return d ? MSGF(Boolean, id, dx_sel)(d, dx_sel_register("synchronize")) : 0;
}
DX_FN(CFPreferencesAppSynchronize);

static void d_CFPreferencesSetValue(const struct cf_string *key, const void *value, const struct cf_string *app,
                                    const struct cf_string *user, const struct cf_string *host) {
    (void)user; (void)host;
    d_CFPreferencesSetAppValue(key, value, app);
}
DX_FN(CFPreferencesSetValue);
static const void *d_CFPreferencesCopyValue(const struct cf_string *key, const struct cf_string *app,
                                            const struct cf_string *user, const struct cf_string *host) {
    (void)user; (void)host;
    return d_CFPreferencesCopyAppValue(key, app);
}
DX_FN(CFPreferencesCopyValue);

static Boolean d_CFPreferencesSynchronize(const struct cf_string *app, const struct cf_string *user,
                                          const struct cf_string *host) {
    (void)user; (void)host;
    return d_CFPreferencesAppSynchronize(app);
}
DX_FN(CFPreferencesSynchronize);

static const void *d_CFBundleGetMainBundle(void) {
    if (!have_msg()) return NULL;
    id bcls = cls("NSBundle");
    return bcls ? send0(bcls, "mainBundle") : NULL;
}
DX_FN(CFBundleGetMainBundle);

static const void *d_CFBundleCreate(const void *allocator, const void *bundleURL) {
    (void)allocator;
    if (!bundleURL || !have_msg()) return NULL;
    id bcls = cls("NSBundle");
    if (!bcls) return NULL;
    id b = MSGF(id, id, dx_sel, id)(bcls, dx_sel_register("bundleWithURL:"), (id)bundleURL);
    return b ? d_CFRetain(b) : NULL;
}
DX_FN(CFBundleCreate);

static const void *d_CFBundleCopyBundleURL(const void *bundle) {
    id u = send0((id)bundle, "bundleURL");
    return u ? d_CFRetain(u) : NULL;
}
DX_FN(CFBundleCopyBundleURL);

static const void *d_CFBundleCopyResourcesDirectoryURL(const void *bundle) {
    id u = send0((id)bundle, "resourceURL");
    return u ? d_CFRetain(u) : NULL;
}
DX_FN(CFBundleCopyResourcesDirectoryURL);
static const void *d_CFBundleCopyBundleLocalizations(const void *bundle) {
    id list = send0((id)bundle, "localizations");
    return list ? d_CFRetain(list) : NULL;
}
DX_FN(CFBundleCopyBundleLocalizations);

static const void *d_CFBundleCopyResourceURL(const void *bundle, const struct cf_string *name,
                                             const struct cf_string *type, const struct cf_string *subdir) {
    if (!bundle || !have_msg()) return NULL;
    id url = MSGF(id, id, dx_sel, id, id, id)((id)bundle,
        dx_sel_register("URLForResource:withExtension:subdirectory:"), (id)name, (id)type, (id)subdir);
    return url ? d_CFRetain(url) : NULL;
}
DX_FN(CFBundleCopyResourceURL);

static const void *d_CFBundleCopyResourceURLForLocalization(const void *bundle, const struct cf_string *name,
                                                            const struct cf_string *type,
                                                            const struct cf_string *subdir,
                                                            const struct cf_string *localization) {
    if (!bundle || !have_msg()) return NULL;
    id url = MSGF(id, id, dx_sel, id, id, id, id)((id)bundle,
        dx_sel_register("URLForResource:withExtension:subdirectory:localization:"),
        (id)name, (id)type, (id)subdir, (id)localization);
    return url ? d_CFRetain(url) : NULL;
}
DX_FN(CFBundleCopyResourceURLForLocalization);

static const void *d_CFBundleCopyResourceURLsOfType(const void *bundle, const struct cf_string *type,
                                                    const struct cf_string *subdir) {
    if (!bundle || !have_msg()) return NULL;
    id urls = MSGF(id, id, dx_sel, id, id)((id)bundle,
        dx_sel_register("URLsForResourcesWithExtension:subdirectory:"), (id)type, (id)subdir);
    return urls ? d_CFRetain(urls) : NULL;
}
DX_FN(CFBundleCopyResourceURLsOfType);

static const void *d_CFBundleCopyResourceURLsOfTypeForLocalization(const void *bundle,
                                                                   const struct cf_string *type,
                                                                   const struct cf_string *subdir,
                                                                   const struct cf_string *localization) {
    if (!bundle || !have_msg()) return NULL;
    id urls = MSGF(id, id, dx_sel, id, id, id)((id)bundle,
        dx_sel_register("URLsForResourcesWithExtension:subdirectory:localization:"),
        (id)type, (id)subdir, (id)localization);
    return urls ? d_CFRetain(urls) : NULL;
}
DX_FN(CFBundleCopyResourceURLsOfTypeForLocalization);

static const void *d_CFBundleCopyBuiltInPlugInsURL(const void *bundle) {
    id url = send0((id)bundle, "builtInPlugInsURL");
    return url ? d_CFRetain(url) : NULL;
}
DX_FN(CFBundleCopyBuiltInPlugInsURL);

static const void *d_CFBundleCopyPrivateFrameworksURL(const void *bundle) {
    id url = send0((id)bundle, "privateFrameworksURL");
    return url ? d_CFRetain(url) : NULL;
}
DX_FN(CFBundleCopyPrivateFrameworksURL);

static const void *d_CFBundleCopyAuxiliaryExecutableURL(const void *bundle, const struct cf_string *name) {
    if (!bundle || !name || !have_msg()) return NULL;
    id url = MSGF(id, id, dx_sel, id)((id)bundle,
        dx_sel_register("URLForAuxiliaryExecutable:"), (id)name);
    return url ? d_CFRetain(url) : NULL;
}
DX_FN(CFBundleCopyAuxiliaryExecutableURL);

static const void *d_CFBundleCopyExecutableURL(const void *bundle) {
    id u = send0((id)bundle, "executableURL");
    return u ? d_CFRetain(u) : NULL;
}
DX_FN(CFBundleCopyExecutableURL);

static const void *d_CFBundleGetIdentifier(const void *bundle) {
    return send0((id)bundle, "bundleIdentifier");
}
DX_FN(CFBundleGetIdentifier);

static const void *d_CFBundleGetInfoDictionary(const void *bundle) {
    return send0((id)bundle, "infoDictionary");
}
DX_FN(CFBundleGetInfoDictionary);

static const void *d_CFBundleGetValueForInfoDictionaryKey(const void *bundle, const struct cf_string *key) {
    if (!bundle || !key || !have_msg()) return NULL;
    return MSGF(id, id, dx_sel, id)((id)bundle, dx_sel_register("objectForInfoDictionaryKey:"), (id)key);
}
DX_FN(CFBundleGetValueForInfoDictionaryKey);

static void *d_CFBundleGetDataPointerForName(const void *bundle, const struct cf_string *name) {
    char buf[256];
    if (!name || !d_CFStringGetCString(CF_STR(name), buf, sizeof buf, CF_UTF8)) return NULL;
    void *(*find)(void *, const char *) = dx_registry_lookup("_dlsym");
    return find ? find((void *)-2 /* RTLD_DEFAULT */, buf) : NULL;
}
DX_FN(CFBundleGetDataPointerForName);

/* CFBundleVersion, "1", "1.2" or "1.2.3" with an optional stage "d4", "a4",
 * "b4" or "f4", in the layout of a 'vers' resource; 0 when it does not fit. */
static uint32_t d_CFBundleGetVersionNumber(const void *bundle) {
    const void *v = d_CFBundleGetValueForInfoDictionaryKey(bundle, d___CFStringMakeConstantString("CFBundleVersion"));
    char s[64];
    if (!v || d_CFGetTypeID(v) != CF_STRING || !d_CFStringGetCString(v, s, sizeof s, 0x08000100)) return 0;
    char *p;
    unsigned long major = strtoul(s, &p, 10), minor = 0, fix = 0, build = 0xff;
    if (p == s) return 0;
    if (*p == '.') minor = strtoul(p + 1, &p, 10);
    if (*p == '.') fix = strtoul(p + 1, &p, 10);
    unsigned stage = 0x80;
    if (*p) {
        stage = *p == 'd' ? 0x20 : *p == 'a' ? 0x40 : *p == 'b' ? 0x60 : *p == 'f' ? 0x80 : 0;
        if (!stage) return 0;
        build = strtoul(p + 1, NULL, 10);
    }
    if (major > 99 || minor > 9 || fix > 9 || build > 0xff) return 0;
    return (uint32_t)((major / 10) << 28 | (major % 10) << 24 | minor << 20 | fix << 16 | stage << 8 | build);
}
DX_FN(CFBundleGetVersionNumber);

static const void *d_CFBundleGetBundleWithIdentifier(const struct cf_string *bundleID) {
    if (!bundleID || !have_msg()) return NULL;
    id bcls = cls("NSBundle");
    if (!bcls) return NULL;
    return MSGF(id, id, dx_sel, id)(bcls, dx_sel_register("bundleWithIdentifier:"), (id)bundleID);
}
DX_FN(CFBundleGetBundleWithIdentifier);

static const void *d_CFBundleGetAllBundles(void) {
    id bcls = cls("NSBundle"), list = bcls && have_msg() ? send0(bcls, "allBundles") : NULL;
    return list ? MSGF(id, id, dx_sel, id)(list, dx_sel_register("arrayByAddingObjectsFromArray:"), send0(bcls, "allFrameworks")) : NULL;
}
DX_FN(CFBundleGetAllBundles);
/* A plug-in is unloaded when the last instance its factories made is gone.
 * None is ever unloaded here, so there is nothing to count. */
static void d_CFPlugInAddInstanceForFactory(const void *factory) { (void)factory; }
DX_FN(CFPlugInAddInstanceForFactory);
static void d_CFPlugInRemoveInstanceForFactory(const void *factory) { (void)factory; }
DX_FN(CFPlugInRemoveInstanceForFactory);

static void *d_CFBundleGetFunctionPointerForName(const void *bundle, const struct cf_string *name) {
    (void)bundle;
    if (!name) return NULL;
    char buf[256] = {0};
    if (!d_CFStringGetCString(CF_STR(name), buf + 1, sizeof buf - 1, CF_UTF8)) return NULL;
    buf[0] = '_';
    return dx_registry_lookup(buf);
}
DX_FN(CFBundleGetFunctionPointerForName);

/* The four-character type and creator, from Info.plist or PkgInfo's defaults. */
static uint32_t four_chars(const void *bundle, const char *key, uint32_t none) {
    char text[16];
    const void *v = d_CFBundleGetValueForInfoDictionaryKey(bundle, d___CFStringMakeConstantString(key));
    if (!v || d_CFGetTypeID(v) != CF_STRING || !d_CFStringGetCString(CF_STR(v), text, sizeof text, CF_UTF8) || strlen(text) != 4)
        return none;
    return (uint32_t)(uint8_t)text[0] << 24 | (uint32_t)(uint8_t)text[1] << 16 | (uint32_t)(uint8_t)text[2] << 8 | (uint8_t)text[3];
}
static void d_CFBundleGetPackageInfo(const void *bundle, uint32_t *type, uint32_t *creator) {
    if (type) *type = four_chars(bundle, "CFBundlePackageType", 0x424e444c /* BNDL */);
    if (creator) *creator = four_chars(bundle, "CFBundleSignature", 0x3f3f3f3f /* unknown */);
}
DX_FN(CFBundleGetPackageInfo);
static Boolean d_CFBundleLoadExecutableAndReturnError(const void *bundle, struct cf_error **error) {
    if (error) *error = NULL;
    if (!bundle || !have_msg()) return 0;
    return MSGF(Boolean, id, dx_sel, void *)((id)bundle, dx_sel_register("loadAndReturnError:"), error);
}
DX_FN(CFBundleLoadExecutableAndReturnError);
static Boolean d_CFBundleLoadExecutable(const void *bundle) { return d_CFBundleLoadExecutableAndReturnError(bundle, NULL); }
DX_FN(CFBundleLoadExecutable);
/* There is no Resource Manager, so a bundle has no resource map to open. */
static int32_t d_CFBundleOpenBundleResourceMap(const void *bundle) { (void)bundle; return -1; }
DX_FN(CFBundleOpenBundleResourceMap);
static void d_CFBundleCloseBundleResourceMap(const void *bundle, int32_t map) { (void)bundle; (void)map; }
DX_FN(CFBundleCloseBundleResourceMap);

const void *cf_locale_value(const struct cf_string *identifier, const struct cf_string *key) {
    id lcls = cls("NSLocale");
    if (!lcls || !have_msg()) return NULL;
    id locale = MSGF(id, id, dx_sel, id)(lcls, dx_sel_register("localeWithLocaleIdentifier:"), (id)identifier);
    id value = MSGF(id, id, dx_sel, id)(locale, dx_sel_register("objectForKey:"), (id)key);
    char text[64];
    if (!value || d_CFGetTypeID(value) != CF_STRING) return value;
    return d_CFStringGetCString(CF_STR(value), text, sizeof text, CF_UTF8) ? d___CFStringMakeConstantString(text) : value;
}

/* SystemVersion.plist, as its private reader gives it. */
#define CF_STRING_CONSTANT(name) \
    static const struct cf_string *d_##name; \
    DX_EXPORT("_" #name, &d_##name)
CF_STRING_CONSTANT(_kCFSystemVersionProductNameKey);
CF_STRING_CONSTANT(_kCFSystemVersionProductVersionKey);
CF_STRING_CONSTANT(_kCFSystemVersionProductVersionExtraKey);
CF_STRING_CONSTANT(_kCFSystemVersionBuildVersionKey);
__attribute__((constructor)) static void system_version_keys(void) {
    d__kCFSystemVersionProductNameKey = d___CFStringMakeConstantString("ProductName");
    d__kCFSystemVersionProductVersionKey = d___CFStringMakeConstantString("ProductVersion");
    d__kCFSystemVersionProductVersionExtraKey = d___CFStringMakeConstantString("ProductVersionExtra");
    d__kCFSystemVersionBuildVersionKey = d___CFStringMakeConstantString("ProductBuildVersion");
}
static const void *d__CFCopySystemVersionDictionary(void) {
    int (*get)(const char *, void *, size_t *, void *, size_t) = (int (*)(const char *, void *, size_t *, void *, size_t))dx_registry_lookup("_sysctlbyname");
    char version[32] = "", build[32] = "";
    size_t nv = sizeof version, nb = sizeof build;
    if (!get || get("kern.osproductversion", version, &nv, NULL, 0) || get("kern.osversion", build, &nb, NULL, 0)) return NULL;
    const void *keys[] = {d__kCFSystemVersionProductNameKey, d__kCFSystemVersionProductVersionKey, d__kCFSystemVersionBuildVersionKey};
    const void *values[] = {d___CFStringMakeConstantString("macOS"), d___CFStringMakeConstantString(version), d___CFStringMakeConstantString(build)};
    return d_CFDictionaryCreate(NULL, keys, values, 3, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
}
DX_FN(_CFCopySystemVersionDictionary);
/* Only macOS Server had one. */
static const void *d__CFCopyServerVersionDictionary(void) { return NULL; }
DX_FN(_CFCopyServerVersionDictionary);

/* ---- character sets ---- */

typedef struct { unsigned long location, length; } NSRange;

static const void *d_CFCharacterSetCreateWithCharactersInRange(const void *allocator, CFRange r) {
    id set = cls("NSCharacterSet");
    if (!set) return NULL;
    if (!have_msg()) return NULL;
    NSRange nr = {(unsigned long)r.location, (unsigned long)r.length};
    id s = MSGF(id, id, dx_sel, NSRange)(set, dx_sel_register("characterSetWithRange:"), nr);
    return s ? dx_objc_retain(s) : NULL;
}
DX_FN(CFCharacterSetCreateWithCharactersInRange);

/* ---- encodings ---- */

static const struct { const char *name; uint32_t cf, ns; } encodings[] = {
    {"utf-8", 0x08000100, 4},       {"utf8", 0x08000100, 4},       {"us-ascii", 0x0600, 1},
    {"ascii", 0x0600, 1},           {"iso-8859-1", 0x0201, 5},     {"latin1", 0x0201, 5},
    {"utf-16", 0x0100, 10},         {"utf-16be", 0x10000100, 0x90000100}, {"utf-16le", 0x14000100, 0x94000100},
    {"utf-32", 0x0c000100, 0x8c000100}, {"utf-32be", 0x18000100, 0x98000100}, {"utf-32le", 0x1c000100, 0x9c000100},
    {"macintosh", 0, 30},           {"x-mac-roman", 0, 30},        {"windows-1252", 0x0500, 12},
    {"cp1252", 0x0500, 12},         {"windows-1251", 0x0502, 11},  {"windows-1250", 0x0501, 15},
    {"iso-8859-2", 0x0202, 9},      {"shift_jis", 0x0a01, 8},      {"euc-jp", 0x0920, 3},
    {"iso-2022-jp", 0x0820, 21},    {NULL, 0, 0},
};

static uint32_t d_CFStringConvertIANACharSetNameToEncoding(const struct cf_string *name) {
    char buf[64];
    typedef Boolean (*get_cstring)(const struct cf_string *, char *, CFIndex, uint32_t);
    get_cstring g = (get_cstring)dx_registry_lookup("_CFStringGetCString");
    if (!name || !g || !g(name, buf, sizeof buf, CF_UTF8)) return 0xffffffff;
    for (int i = 0; encodings[i].name; i++)
        if (!strcasecmp(buf, encodings[i].name)) return encodings[i].cf;
    return 0xffffffff;                                          /* kCFStringEncodingInvalidId */
}
DX_FN(CFStringConvertIANACharSetNameToEncoding);

static const struct cf_string *d_CFStringConvertEncodingToIANACharSetName(uint32_t enc) {
    for (int i = 0; encodings[i].name; i++)
        if (encodings[i].cf == enc) return d___CFStringMakeConstantString(encodings[i].name);
    return NULL;
}
DX_FN(CFStringConvertEncodingToIANACharSetName);

/* NSStringEncoding: the ones Foundation names, else the CF value with the
 * high bit set, as Apple maps them. */
static unsigned long d_CFStringConvertEncodingToNSStringEncoding(uint32_t enc) {
    for (int i = 0; encodings[i].name; i++)
        if (encodings[i].cf == enc) return encodings[i].ns;
    return 0x80000000ul | enc;
}
DX_FN(CFStringConvertEncodingToNSStringEncoding);

static uint32_t d_CFStringConvertNSStringEncodingToEncoding(unsigned long ns) {
    for (int i = 0; encodings[i].name; i++)
        if (encodings[i].ns == ns) return encodings[i].cf;
    return ns & 0x80000000ul ? (uint32_t)(ns & 0x7fffffff) : 0xffffffff;
}
DX_FN(CFStringConvertNSStringEncodingToEncoding);
