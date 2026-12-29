/* IOKit: a registry of one service and the power sources Linux reports.
 *   - IOPlatformExpertDevice, the service programs ask for the machine's
 *     identity: IOPlatformUUID from /etc/machine-id (as a UUID string) and
 *     a serial number derived from it;
 *   - matching by IOProviderClass or IONameMatch; iterators over the
 *     matches; no children;
 *   - power sources (IOPS*) from /sys/class/power_supply: each battery as
 *     an "InternalBattery" with its capacity and charging state;
 *   - power assertions are counted and released, and prevent nothing.
 * io_object_t handles are small integers: services are fixed, iterators
 * come from a table and go back on IOObjectRelease. */
#include <ctype.h>
#include <dirent.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../corefoundation/cf.h"

typedef uint32_t io_object_t;
typedef int32_t kern_return_t;
enum { KERN_SUCCESS = 0, KERN_INVALID_ARGUMENT = 4, KERN_NO_SPACE = 3, KERN_RESOURCE_SHORTAGE = 6 };
enum { IO_NOT_FOUND = (int32_t)0xe00002f0 };   /* kIOReturnNotFound */

static const uint32_t d_kIOMainPortDefault = 0, d_kIOMasterPortDefault = 0;
DX_EXPORT("_kIOMainPortDefault", &d_kIOMainPortDefault);
DX_EXPORT("_kIOMasterPortDefault", &d_kIOMasterPortDefault);

/* CoreFoundation's mutable collections, from the registry. */
#define CF_CALL(name, type) ((type)dx_registry_lookup("_" #name))
typedef struct cf_dict *(*dict_create_mutable)(const void *, CFIndex, const void *, const void *);
typedef void (*dict_set)(struct cf_dict *, const void *, const void *);
typedef struct cf_array *(*array_create_mutable)(const void *, CFIndex, const void *);
typedef void (*array_append)(struct cf_array *, const void *);
typedef Boolean (*string_get_cstring)(const struct cf_string *, char *, CFIndex, CFStringEncoding);

static struct cf_string *str(const char *s) { return d_CFStringCreateWithCString(NULL, s, CF_UTF8); }
static struct cf_dict *mutable_dict(void) {
    return CF_CALL(CFDictionaryCreateMutable, dict_create_mutable)(NULL, 0, &d_kCFTypeDictionaryKeyCallBacks,
                                                                  &d_kCFTypeDictionaryValueCallBacks);
}
static void put(struct cf_dict *d, const char *key, const void *value) {
    struct cf_string *k = str(key);
    CF_CALL(CFDictionarySetValue, dict_set)(d, k, value);
    d_CFRelease(k);
    d_CFRelease(value);
}
static void put_int(struct cf_dict *d, const char *key, int v) { put(d, key, d_CFNumberCreate(NULL, 3, &v)); }
static void put_str(struct cf_dict *d, const char *key, const char *v) { put(d, key, str(v)); }
static void put_bool(struct cf_dict *d, const char *key, bool v) {
    const void **slot = dx_registry_lookup(v ? "_kCFBooleanTrue" : "_kCFBooleanFalse");
    put(d, key, d_CFRetain(*slot));
}
static bool cstring(const void *s, char *buf, size_t n) {
    if (!s || d_CFGetTypeID(s) != CF_STRING) return false;
    return CF_CALL(CFStringGetCString, string_get_cstring)(s, buf, (CFIndex)n, CF_UTF8);
}

/* ---- the registry ---- */

enum { SERVICE_PLATFORM = 1, NSERVICES };
static const char *const service_class[NSERVICES] = {[SERVICE_PLATFORM] = "IOPlatformExpertDevice"};
static const char *const service_name[NSERVICES] = {[SERVICE_PLATFORM] = "Bitten1,1"};

static void machine_uuid(char out[37]) {
    char id[64] = {0};
    FILE *f = fopen("/etc/machine-id", "r");
    if (!f) f = fopen("/var/lib/dbus/machine-id", "r");
    if (f) {
        if (!fgets(id, sizeof id, f)) id[0] = 0;
        fclose(f);
    }
    char hex[33];
    size_t n = 0;
    for (char *p = id; *p && n < 32; p++) if (isxdigit((unsigned char)*p)) hex[n++] = (char)toupper((unsigned char)*p);
    while (n < 32) hex[n++] = '0';
    hex[32] = 0;
    snprintf(out, 37, "%.8s-%.4s-%.4s-%.4s-%.12s", hex, hex + 8, hex + 12, hex + 16, hex + 20);
}

static const void *service_property(io_object_t s, const char *key) {
    if (s != SERVICE_PLATFORM) return NULL;
    char uuid[37];
    machine_uuid(uuid);
    if (!strcmp(key, "IOPlatformUUID")) return str(uuid);
    if (!strcmp(key, "IOPlatformSerialNumber")) {
        char serial[16];
        snprintf(serial, sizeof serial, "BN%.8s", uuid);
        return str(serial);
    }
    if (!strcmp(key, "model") || !strcmp(key, "IOPlatformModel")) return d_CFDataCreate(NULL, (const uint8_t *)"Bitten1,1", 10);
    if (!strcmp(key, "manufacturer")) return d_CFDataCreate(NULL, (const uint8_t *)"bitten", 7);
    return NULL;
}

/* Iterators: handles from 0x100 up. */
#define FIRST_ITERATOR 0x100
#define MAX_ITERATORS 256
static struct iterator { bool used; io_object_t items[NSERVICES]; int count, pos; } iterators[MAX_ITERATORS];
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static struct iterator *iterator_of(io_object_t h) {
    if (h < FIRST_ITERATOR || h >= FIRST_ITERATOR + MAX_ITERATORS) return NULL;
    struct iterator *it = &iterators[h - FIRST_ITERATOR];
    return it->used ? it : NULL;
}
static io_object_t new_iterator(const io_object_t *items, int count) {
    pthread_mutex_lock(&lock);
    for (int i = 0; i < MAX_ITERATORS; i++) {
        if (iterators[i].used) continue;
        iterators[i] = (struct iterator){.used = true, .count = count};
        memcpy(iterators[i].items, items, (size_t)count * sizeof *items);
        pthread_mutex_unlock(&lock);
        return FIRST_ITERATOR + (io_object_t)i;
    }
    pthread_mutex_unlock(&lock);
    return 0;
}

static struct cf_dict *matching(const char *key, const char *name) {
    if (!name) return NULL;
    struct cf_dict *d = mutable_dict();
    put_str(d, key, name);
    return d;
}
static struct cf_dict *d_IOServiceMatching(const char *name) { return matching("IOProviderClass", name); }
DX_FN(IOServiceMatching);
static struct cf_dict *d_IOServiceNameMatching(const char *name) { return matching("IONameMatch", name); }
DX_FN(IOServiceNameMatching);
static struct cf_dict *d_IOBSDNameMatching(uint32_t port, uint32_t options, const char *bsdName) {
    (void)port; (void)options;
    return matching("IOBSDName", bsdName);
}
DX_FN(IOBSDNameMatching);
static struct cf_dict *d_IORegistryEntryIDMatching(uint64_t entry) {
    struct cf_dict *m = mutable_dict();
    put(m, "IORegistryEntryID", d_CFNumberCreate(NULL, 4, &entry));
    return m;
}
DX_FN(IORegistryEntryIDMatching);

static int match(const struct cf_dict *m, io_object_t *out) {
    char cls[128] = "", name[128] = "";
    if (m) {
        const void *k = str("IOProviderClass"), *n = str("IONameMatch");
        cstring(d_CFDictionaryGetValue(m, k), cls, sizeof cls);
        cstring(d_CFDictionaryGetValue(m, n), name, sizeof name);
        d_CFRelease(k);
        d_CFRelease(n);
    }
    int count = 0;
    int64_t id = 0;
    if (m) {
        const void *k = str("IORegistryEntryID"), *v = d_CFDictionaryGetValue(m, k);
        if (v) d_CFNumberGetValue(v, 4, &id);
        d_CFRelease(k);
    }
    for (io_object_t s = 1; s < NSERVICES; s++) {
        bool ok = (id && id == s) || (cls[0] && (!strcmp(cls, service_class[s]) || !strcmp(cls, "IOService"))) ||
                  (name[0] && !strcmp(name, service_name[s]));
        if (ok) out[count++] = s;
    }
    return count;
}

/* Both consume one reference to the matching dictionary. */
static kern_return_t d_IOServiceGetMatchingServices(uint32_t port, struct cf_dict *m, io_object_t *iter) {
    io_object_t found[NSERVICES];
    int n = match(m, found);
    if (m) d_CFRelease(m);
    if (!iter) return KERN_INVALID_ARGUMENT;
    *iter = new_iterator(found, n);
    return *iter ? KERN_SUCCESS : KERN_NO_SPACE;
}
DX_FN(IOServiceGetMatchingServices);
static io_object_t d_IOServiceGetMatchingService(uint32_t port, struct cf_dict *m) {
    io_object_t found[NSERVICES];
    int n = match(m, found);
    if (m) d_CFRelease(m);
    return n ? found[0] : 0;
}
DX_FN(IOServiceGetMatchingService);

static io_object_t d_IOIteratorNext(io_object_t h) {
    pthread_mutex_lock(&lock);
    struct iterator *it = iterator_of(h);
    io_object_t r = it && it->pos < it->count ? it->items[it->pos++] : 0;
    pthread_mutex_unlock(&lock);
    return r;
}
DX_FN(IOIteratorNext);
static void d_IOIteratorReset(io_object_t h) {
    pthread_mutex_lock(&lock);
    struct iterator *it = iterator_of(h);
    if (it) it->pos = 0;
    pthread_mutex_unlock(&lock);
}
DX_FN(IOIteratorReset);
static Boolean d_IOIteratorIsValid(io_object_t h) { return iterator_of(h) != NULL; }
DX_FN(IOIteratorIsValid);

static kern_return_t d_IORegistryEntryGetChildIterator(io_object_t entry, const char *plane, io_object_t *iter) {
    if (!iter) return KERN_INVALID_ARGUMENT;
    *iter = new_iterator(NULL, 0);
    return *iter ? KERN_SUCCESS : KERN_NO_SPACE;
}
DX_FN(IORegistryEntryGetChildIterator);
/* The registry holds one entry with nothing above or below it, so there is
 * nothing to walk in either direction. */
static kern_return_t d_IORegistryEntryCreateIterator(io_object_t entry, const char *plane, uint32_t options,
                                                     io_object_t *iter) {
    if (!iter || !plane || !entry || entry >= NSERVICES) return KERN_INVALID_ARGUMENT;
    *iter = new_iterator(NULL, 0);
    return *iter ? KERN_SUCCESS : KERN_NO_SPACE;
}
DX_FN(IORegistryEntryCreateIterator);
static kern_return_t d_IORegistryEntryGetParentEntry(io_object_t entry, const char *plane, io_object_t *parent) {
    if (parent) *parent = 0;
    return IO_NOT_FOUND;
}
DX_FN(IORegistryEntryGetParentEntry);

/* "IOService:/" is the platform expert, as on a Mac. */
static io_object_t d_IORegistryEntryFromPath(uint32_t port, const char *path) {
    return path && (!strcmp(path, "IOService:/") || !strcmp(path, "IODeviceTree:/")) ? SERVICE_PLATFORM : 0;
}
DX_FN(IORegistryEntryFromPath);
static io_object_t d_IORegistryGetRootEntry(uint32_t port) { return SERVICE_PLATFORM; }
DX_FN(IORegistryGetRootEntry);

static const void *d_IORegistryEntryCreateCFProperty(io_object_t entry, const struct cf_string *key,
                                                     const void *allocator, uint32_t options) {
    char k[128];
    return cstring(key, k, sizeof k) ? service_property(entry, k) : NULL;
}
DX_FN(IORegistryEntryCreateCFProperty);
static const void *d_IORegistryEntrySearchCFProperty(io_object_t entry, const char *plane, const struct cf_string *key,
                                                     const void *allocator, uint32_t options) {
    return d_IORegistryEntryCreateCFProperty(entry, key, allocator, options);
}
DX_FN(IORegistryEntrySearchCFProperty);

static kern_return_t d_IORegistryEntryGetName(io_object_t entry, char name[128]) {
    if (entry <= 0 || entry >= NSERVICES || !name) return KERN_INVALID_ARGUMENT;
    snprintf(name, 128, "%s", service_name[entry]);
    return KERN_SUCCESS;
}
DX_FN(IORegistryEntryGetName);
static Boolean d_IOObjectConformsTo(io_object_t o, const char *cls) {
    return o > 0 && o < NSERVICES && cls && (!strcmp(cls, service_class[o]) || !strcmp(cls, "IOService"));
}
DX_FN(IOObjectConformsTo);
static kern_return_t d_IOObjectGetClass(io_object_t o, char name[128]) {
    if (o <= 0 || o >= NSERVICES || !name) return KERN_INVALID_ARGUMENT;
    snprintf(name, 128, "%s", service_class[o]);
    return KERN_SUCCESS;
}
DX_FN(IOObjectGetClass);
/* The port is only passed back to the calls here, which do not look at it. */
static kern_return_t d_IOMasterPort(uint32_t bootstrap, uint32_t *port) {
    if (port) *port = 0;
    return KERN_SUCCESS;
}
DX_FN(IOMasterPort);
DX_EXPORT("_IOMainPort", d_IOMasterPort);
static kern_return_t d_IORegistryEntryGetParentIterator(io_object_t entry, const char *plane, io_object_t *parents) {
    if (parents) *parents = 0;
    return IO_NOT_FOUND;
}
DX_FN(IORegistryEntryGetParentIterator);
/* No service here has a driver plug-in to load. */
static kern_return_t d_IOCreatePlugInInterfaceForService(io_object_t service, const void *plugin, const void *interface, void ***out,
                                                         int32_t *score) {
    if (out) *out = NULL;
    return IO_NOT_FOUND;
}
DX_FN(IOCreatePlugInInterfaceForService);

static kern_return_t d_IOObjectRelease(io_object_t o) {
    pthread_mutex_lock(&lock);
    struct iterator *it = iterator_of(o);
    if (it) it->used = false;
    pthread_mutex_unlock(&lock);
    return KERN_SUCCESS;
}
DX_FN(IOObjectRelease);
static kern_return_t d_IOObjectRetain(io_object_t o) { return KERN_SUCCESS; }
DX_FN(IOObjectRetain);
static Boolean d_IOObjectIsEqualTo(io_object_t a, io_object_t b) { return a == b; }
DX_FN(IOObjectIsEqualTo);

/* ---- notifications ----
 * Services neither come nor go, so a notification port never has a message:
 * what a program gets is the services that are there when it asks. */
struct notification_port { uint32_t port; void *source; };

static struct notification_port *d_IONotificationPortCreate(uint32_t main_port) {
    struct notification_port *p = calloc(1, sizeof *p);
    if (p) p->port = CF_CALL(mach_reply_port, uint32_t (*)(void))();
    return p;
}
DX_FN(IONotificationPortCreate);
static void d_IONotificationPortDestroy(struct notification_port *p) {
    if (!p) return;
    if (p->source) d_CFRelease(p->source);
    CF_CALL(mach_port_mod_refs, int (*)(uint32_t, uint32_t, uint32_t, int))
    (*(uint32_t *)dx_registry_lookup("_mach_task_self_"), p->port, 1 /* the receive right */, -1);
    free(p);
}
DX_FN(IONotificationPortDestroy);
static uint32_t d_IONotificationPortGetMachPort(struct notification_port *p) { return p ? p->port : 0; }
DX_FN(IONotificationPortGetMachPort);
static void *d_IONotificationPortGetRunLoopSource(struct notification_port *p) {
    if (p && !p->source)
    {
        void *(*create)(const void *, CFIndex, void *) = dx_global_lookup("_CFRunLoopSourceCreate");
        p->source = create ? create(NULL, 0, NULL) : NULL;
    }
    return p ? p->source : NULL;
}
DX_FN(IONotificationPortGetRunLoopSource);
static void d_IONotificationPortSetDispatchQueue(struct notification_port *p, void *queue) {}
DX_FN(IONotificationPortSetDispatchQueue);
static void d_IODispatchCalloutFromMessage(void *unused, void *message, void *reference) {}
DX_FN(IODispatchCalloutFromMessage);

static kern_return_t d_IOServiceAddMatchingNotification(struct notification_port *p, const char *type, struct cf_dict *m,
                                                        void *callback, void *context, io_object_t *iter) {
    if (type && strcmp(type, "IOServiceTerminate")) return d_IOServiceGetMatchingServices(0, m, iter);
    if (m) d_CFRelease(m);
    if (!type || !iter) return KERN_INVALID_ARGUMENT;
    *iter = new_iterator(NULL, 0);
    return *iter ? KERN_SUCCESS : KERN_NO_SPACE;
}
DX_FN(IOServiceAddMatchingNotification);
static kern_return_t d_IOServiceAddInterestNotification(struct notification_port *p, io_object_t service, const char *type,
                                                        void *callback, void *context, io_object_t *notification) {
    if (!notification) return KERN_INVALID_ARGUMENT;
    *notification = new_iterator(NULL, 0);
    return *notification ? KERN_SUCCESS : KERN_NO_SPACE;
}
DX_FN(IOServiceAddInterestNotification);

/* ---- displays ---- */
static struct cf_dict *d_IODisplayCreateInfoDictionary(uint32_t framebuffer, uint32_t options) {
    struct cf_dict *d = mutable_dict(), *names = mutable_dict();
    put_str(names, "en_US", "Bitten Display");
    put(d, "DisplayProductName", names);
    put_int(d, "DisplayVendorID", (int)CF_CALL(CGDisplayVendorNumber, uint32_t (*)(uint32_t))(1));
    put_int(d, "DisplayProductID", (int)CF_CALL(CGDisplayModelNumber, uint32_t (*)(uint32_t))(1));
    return d;
}
DX_FN(IODisplayCreateInfoDictionary);

/* ---- power sources ---- */

static bool read_line(const char *dir, const char *file, char *out, size_t n) {
    char path[512];
    snprintf(path, sizeof path, "%s/%s", dir, file);
    FILE *f = fopen(path, "r");
    if (!f) return false;
    bool ok = fgets(out, (int)n, f) != NULL;
    fclose(f);
    if (ok) out[strcspn(out, "\n")] = 0;
    return ok;
}

static const char *power_root(void) {
    const char *r = getenv("BITTEN_POWER_SUPPLY_PATH");
    return r && *r ? r : "/sys/class/power_supply";
}

/* On AC power unless a battery says it is discharging. */
static bool on_ac(void) {
    DIR *d = opendir(power_root());
    if (!d) return true;
    bool ac = true, any_ac = false, ac_online = false;
    struct dirent *e;
    while ((e = readdir(d))) {
        if (e->d_name[0] == '.') continue;
        char dir[512], type[32] = "", v[32] = "";
        snprintf(dir, sizeof dir, "%s/%s", power_root(), e->d_name);
        read_line(dir, "type", type, sizeof type);
        if (!strcmp(type, "Mains")) {
            any_ac = true;
            if (read_line(dir, "online", v, sizeof v) && atoi(v)) ac_online = true;
        } else if (!strcmp(type, "Battery") && read_line(dir, "status", v, sizeof v) && !strcmp(v, "Discharging")) {
            ac = false;
        }
    }
    closedir(d);
    return any_ac ? ac_online : ac;
}

/* An array of one dictionary per battery. */
static struct cf_array *d_IOPSCopyPowerSourcesInfo(void) {
    struct cf_array *list = CF_CALL(CFArrayCreateMutable, array_create_mutable)(NULL, 0, &d_kCFTypeArrayCallBacks);
    DIR *d = opendir(power_root());
    if (!d) return list;
    struct dirent *e;
    int index = 0;
    bool ac = on_ac();
    while ((e = readdir(d))) {
        if (e->d_name[0] == '.') continue;
        char dir[512], type[32] = "", v[64] = "";
        snprintf(dir, sizeof dir, "%s/%s", power_root(), e->d_name);
        if (!read_line(dir, "type", type, sizeof type) || strcmp(type, "Battery")) continue;
        struct cf_dict *ps = mutable_dict();
        char name[48];
        snprintf(name, sizeof name, "InternalBattery-%d", index++);
        put_str(ps, "Name", name);
        put_str(ps, "Type", "InternalBattery");
        put_str(ps, "Transport Type", "Internal");
        put_bool(ps, "Is Present", !read_line(dir, "present", v, sizeof v) || atoi(v));
        int capacity = read_line(dir, "capacity", v, sizeof v) ? atoi(v) : 100;
        put_int(ps, "Current Capacity", capacity);
        put_int(ps, "Max Capacity", 100);
        char status[32] = "";
        read_line(dir, "status", status, sizeof status);
        put_bool(ps, "Is Charging", !strcmp(status, "Charging"));
        put_bool(ps, "Is Charged", !strcmp(status, "Full") || capacity >= 100);
        put_str(ps, "Power Source State", ac ? "AC Power" : "Battery Power");
        put_int(ps, "Time to Empty", -1);
        put_int(ps, "Time to Full Charge", -1);
        CF_CALL(CFArrayAppendValue, array_append)(list, ps);
        d_CFRelease(ps);
    }
    closedir(d);
    return list;
}
DX_FN(IOPSCopyPowerSourcesInfo);

static const void *d_IOPSCopyPowerSourcesList(const void *blob) {
    return blob && d_CFGetTypeID(blob) == CF_ARRAY ? d_CFArrayCreateCopy(NULL, blob) : NULL;
}
DX_FN(IOPSCopyPowerSourcesList);
/* The source is its own description (not retained: a Get function). */
static const void *d_IOPSGetPowerSourceDescription(const void *blob, const void *ps) {
    return ps && d_CFGetTypeID(ps) == CF_DICTIONARY ? ps : NULL;
}
DX_FN(IOPSGetPowerSourceDescription);
static const void *d_IOPSGetProvidingPowerSourceType(const void *blob) {
    static const struct cf_string *ac, *battery;
    if (!ac) {
        ac = d___CFStringMakeConstantString("AC Power");
        battery = d___CFStringMakeConstantString("Battery Power");
    }
    return on_ac() ? ac : battery;
}
DX_FN(IOPSGetProvidingPowerSourceType);
static double d_IOPSGetTimeRemainingEstimate(void) { return on_ac() ? -2.0 : -1.0; } /* unlimited / unknown */
DX_FN(IOPSGetTimeRemainingEstimate);

static uint64_t fnv1a_mix(uint64_t h, const void *data, size_t n) {
    const unsigned char *p = data;
    for (size_t i = 0; i < n; i++) h = (h ^ p[i]) * 1099511628211ULL;
    return h;
}

static uint64_t limited_power_state(void) { return on_ac() ? 1u : 0u; }

static uint64_t power_sources_fingerprint(void) {
    uint64_t acc = on_ac() ? 14695981039346656037ULL : (14695981039346656037ULL ^ 1ULL);
    DIR *d = opendir(power_root());
    if (!d) return acc;
    struct dirent *e;
    while ((e = readdir(d))) {
        if (e->d_name[0] == '.') continue;
        char dir[512], type[32] = "", v[64] = "";
        snprintf(dir, sizeof dir, "%s/%s", power_root(), e->d_name);
        if (!read_line(dir, "type", type, sizeof type)) continue;
        uint64_t entry = 14695981039346656037ULL;
        entry = fnv1a_mix(entry, e->d_name, strlen(e->d_name));
        entry = fnv1a_mix(entry, type, strlen(type));
        if (!strcmp(type, "Mains")) {
            if (read_line(dir, "online", v, sizeof v)) entry = fnv1a_mix(entry, v, strlen(v));
        } else if (!strcmp(type, "Battery")) {
            if (read_line(dir, "present", v, sizeof v)) entry = fnv1a_mix(entry, v, strlen(v));
            if (read_line(dir, "capacity", v, sizeof v)) entry = fnv1a_mix(entry, v, strlen(v));
            if (read_line(dir, "status", v, sizeof v)) entry = fnv1a_mix(entry, v, strlen(v));
        }
        acc ^= entry;
    }
    closedir(d);
    return acc;
}

static void *iops_create_notification(uint64_t (*probe)(void), void (*callback)(void *), void *context) {
    if (!callback) return NULL;
    typedef void *(*create_source_fn)(uint64_t (*)(void), void (*)(void *), void *);
    create_source_fn create = (create_source_fn)dx_global_lookup("__bn_runloop_source_on_change");
    return create ? create(probe, callback, context) : NULL;
}

static void *d_IOPSNotificationCreateRunLoopSource(void (*callback)(void *), void *context) {
    return iops_create_notification(power_sources_fingerprint, callback, context);
}
DX_FN(IOPSNotificationCreateRunLoopSource);

static void *d_IOPSCreateLimitedPowerNotification(void (*callback)(void *), void *context) {
    return iops_create_notification(limited_power_state, callback, context);
}
DX_FN(IOPSCreateLimitedPowerNotification);

/* ---- power management assertions ---- */

static uint32_t next_assertion = 1;
static kern_return_t d_IOPMAssertionCreateWithName(const void *type, uint32_t level, const void *name, uint32_t *id) {
    if (!id) return KERN_INVALID_ARGUMENT;
    *id = __atomic_fetch_add(&next_assertion, 1, __ATOMIC_RELAXED);
    return KERN_SUCCESS;
}
DX_FN(IOPMAssertionCreateWithName);
static kern_return_t d_IOPMAssertionCreateWithDescription(const void *type, const void *name, const void *details,
                                                          const void *reason, const void *bundle, double timeout,
                                                          const void *action, uint32_t *id) {
    return d_IOPMAssertionCreateWithName(type, 255, name, id);
}
DX_FN(IOPMAssertionCreateWithDescription);
static kern_return_t d_IOPMAssertionRelease(uint32_t id) { return KERN_SUCCESS; }
DX_FN(IOPMAssertionRelease);
static kern_return_t d_IOPMAssertionDeclareUserActivity(const void *name, int type, uint32_t *id) {
    return d_IOPMAssertionCreateWithName(NULL, 255, name, id);
}
DX_FN(IOPMAssertionDeclareUserActivity);
/* By process: no assertions anywhere. */
static kern_return_t d_IOPMCopyAssertionsByProcess(struct cf_dict **out) {
    if (!out) return KERN_INVALID_ARGUMENT;
    *out = mutable_dict();
    return KERN_SUCCESS;
}
DX_FN(IOPMCopyAssertionsByProcess);
static kern_return_t d_IOPMCopyAssertionsStatus(struct cf_dict **out) { return d_IOPMCopyAssertionsByProcess(out); }
DX_FN(IOPMCopyAssertionsStatus);

static kern_return_t d_IOServiceOpen(io_object_t service, uint32_t owning_task, uint32_t type, io_object_t *connect) {
    (void)service; (void)owning_task; (void)type;
    if (connect) *connect = 0;
    return IO_NOT_FOUND;
}
DX_FN(IOServiceOpen);

static kern_return_t d_IOServiceClose(io_object_t connect) {
    (void)connect;
    return KERN_SUCCESS;
}
DX_FN(IOServiceClose);

static kern_return_t d_IORegistryEntryGetRegistryEntryID(io_object_t entry, uint64_t *entry_id) {
    if (entry_id) *entry_id = (uint64_t)entry;
    return entry ? KERN_SUCCESS : KERN_INVALID_ARGUMENT;
}
DX_FN(IORegistryEntryGetRegistryEntryID);

static kern_return_t d_IORegistryEntryCreateCFProperties(io_object_t entry, struct cf_dict **props,
                                                         const void *allocator, uint32_t options) {
    (void)entry; (void)allocator; (void)options;
    if (!props) return KERN_INVALID_ARGUMENT;
    *props = mutable_dict();
    return KERN_SUCCESS;
}
DX_FN(IORegistryEntryCreateCFProperties);

static kern_return_t d_IOConnectCallStructMethod(io_object_t conn, uint32_t selector,
                                                 const void *in_buf, size_t in_sz,
                                                 void *out_buf, size_t *out_sz) {
    (void)conn; (void)selector; (void)in_buf; (void)in_sz; (void)out_buf;
    if (out_sz) *out_sz = 0;
    return IO_NOT_FOUND;
}
DX_FN(IOConnectCallStructMethod);

static kern_return_t d_IOConnectCallScalarMethod(io_object_t conn, uint32_t selector,
                                                 const uint64_t *in_v, uint32_t in_cnt,
                                                 uint64_t *out_v, uint32_t *out_cnt) {
    (void)conn; (void)selector; (void)in_v; (void)in_cnt; (void)out_v;
    if (out_cnt) *out_cnt = 0;
    return IO_NOT_FOUND;
}
DX_FN(IOConnectCallScalarMethod);

static kern_return_t d_IOConnectCallMethod(io_object_t conn, uint32_t selector,
                                           const uint64_t *in_v, uint32_t in_cnt,
                                           const void *in_s, size_t in_ssz,
                                           uint64_t *out_v, uint32_t *out_cnt,
                                           void *out_s, size_t *out_ssz) {
    (void)conn; (void)selector; (void)in_v; (void)in_cnt; (void)in_s; (void)in_ssz;
    (void)out_v; (void)out_s;
    if (out_cnt) *out_cnt = 0;
    if (out_ssz) *out_ssz = 0;
    return IO_NOT_FOUND;
}
DX_FN(IOConnectCallMethod);

static struct cf_dict *d_IOPSCopyExternalPowerAdapterDetails(void) { return NULL; }
DX_FN(IOPSCopyExternalPowerAdapterDetails);

static void *d_IOHIDEventSystemClientCreate(const void *alloc) { (void)alloc; return NULL; }
DX_FN(IOHIDEventSystemClientCreate);
static void d_IOHIDEventSystemClientSetMatching(void *client, const void *match) { (void)client; (void)match; }
DX_FN(IOHIDEventSystemClientSetMatching);
static const void *d_IOHIDEventSystemClientCopyServices(void *client) { (void)client; return NULL; }
DX_FN(IOHIDEventSystemClientCopyServices);
static void *d_IOHIDServiceClientCopyEvent(void *svc, int64_t type, int32_t opts, int64_t ts) {
    (void)svc; (void)type; (void)opts; (void)ts; return NULL;
}
DX_FN(IOHIDServiceClientCopyEvent);
static const void *d_IOHIDServiceClientCopyProperty(void *svc, const void *key) {
    (void)svc; (void)key; return NULL;
}
DX_FN(IOHIDServiceClientCopyProperty);
static double d_IOHIDEventGetFloatValue(void *ev, uint32_t field) {
    (void)ev; (void)field; return 0.0;
}
DX_FN(IOHIDEventGetFloatValue);

/* Swift IOKit overlay getter for kIOReturnNotFound */
static int32_t d_swift_kIOReturnNotFound(void) { return IO_NOT_FOUND; }
DX_EXPORT("_$s5IOKit17kIOReturnNotFounds5Int32Vvg", d_swift_kIOReturnNotFound);

/* IOReport (Apple Silicon / power-telemetry private library) */
static const void *d_IOReportCopyChannelsInGroup(const void *g, const void *sg, uint64_t a, uint64_t b, uint64_t c) {
    (void)g; (void)sg; (void)a; (void)b; (void)c; return NULL;
}
DX_FN(IOReportCopyChannelsInGroup);
static void d_IOReportMergeChannels(void *a, void *b, void *c) { (void)a; (void)b; (void)c; }
DX_FN(IOReportMergeChannels);
static void *d_IOReportCreateSubscription(void *a, void *b, void **c, uint64_t d, void *e) {
    (void)a; (void)b; (void)d; (void)e;
    if (c) *c = NULL;
    return NULL;
}
DX_FN(IOReportCreateSubscription);
static const void *d_IOReportCreateSamples(void *sub, void *ch, void *u) { (void)sub; (void)ch; (void)u; return NULL; }
DX_FN(IOReportCreateSamples);
static const void *d_IOReportCreateSamplesDelta(const void *a, const void *b, void *u) { (void)a; (void)b; (void)u; return NULL; }
DX_FN(IOReportCreateSamplesDelta);
static void d_IOReportIterate(const void *samples, void *block) { (void)samples; (void)block; }
DX_FN(IOReportIterate);
static const void *d_IOReportChannelGetChannelName(const void *ch) { (void)ch; return NULL; }
DX_FN(IOReportChannelGetChannelName);
static const void *d_IOReportChannelGetGroup(const void *ch) { (void)ch; return NULL; }
DX_FN(IOReportChannelGetGroup);
static const void *d_IOReportChannelGetSubGroup(const void *ch) { (void)ch; return NULL; }
DX_FN(IOReportChannelGetSubGroup);
static int64_t d_IOReportSimpleGetIntegerValue(const void *ch, int32_t idx) { (void)ch; (void)idx; return 0; }
DX_FN(IOReportSimpleGetIntegerValue);
static int32_t d_IOReportStateGetCount(const void *ch) { (void)ch; return 0; }
DX_FN(IOReportStateGetCount);
static const void *d_IOReportStateGetNameForIndex(const void *ch, int32_t idx) { (void)ch; (void)idx; return NULL; }
DX_FN(IOReportStateGetNameForIndex);
static int64_t d_IOReportStateGetResidency(const void *ch, int32_t idx) { (void)ch; (void)idx; return 0; }
DX_FN(IOReportStateGetResidency);

/* ---- DiskArbitration ---------------------------------------------------- */

#define DA_KEY(name)                                                             \
    static const struct cf_string *d_##name;                                     \
    DX_EXPORT("_" #name, &d_##name)

DA_KEY(kDADiskDescriptionDeviceModelKey);
DA_KEY(kDADiskDescriptionDeviceProtocolKey);
DA_KEY(kDADiskDescriptionMediaEncryptedKey);
DA_KEY(kDADiskDescriptionMediaNameKey);
DA_KEY(kDADiskDescriptionMediaRemovableKey);
DA_KEY(kDADiskDescriptionMediaUUIDKey);
DA_KEY(kDADiskDescriptionMediaWritableKey);
DA_KEY(kDADiskDescriptionVolumeKindKey);
DA_KEY(kDADiskDescriptionVolumeNameKey);
DA_KEY(kDADiskDescriptionVolumePathKey);

__attribute__((constructor)) static void da_init_keys(void) {
    d_kDADiskDescriptionDeviceModelKey = d___CFStringMakeConstantString("DADeviceModel");
    d_kDADiskDescriptionDeviceProtocolKey = d___CFStringMakeConstantString("DADeviceProtocol");
    d_kDADiskDescriptionMediaEncryptedKey = d___CFStringMakeConstantString("DAMediaEncrypted");
    d_kDADiskDescriptionMediaNameKey = d___CFStringMakeConstantString("DAMediaName");
    d_kDADiskDescriptionMediaRemovableKey = d___CFStringMakeConstantString("DAMediaRemovable");
    d_kDADiskDescriptionMediaUUIDKey = d___CFStringMakeConstantString("DAMediaUUID");
    d_kDADiskDescriptionMediaWritableKey = d___CFStringMakeConstantString("DAMediaWritable");
    d_kDADiskDescriptionVolumeKindKey = d___CFStringMakeConstantString("DAVolumeKind");
    d_kDADiskDescriptionVolumeNameKey = d___CFStringMakeConstantString("DAVolumeName");
    d_kDADiskDescriptionVolumePathKey = d___CFStringMakeConstantString("DAVolumePath");
}

struct da_session {
    struct cf_object base;
};
struct da_disk {
    struct cf_object base;
    char bsd[64];
    char path[512];
};
static const struct cf_ops da_ops = {NULL, NULL, NULL, NULL};

static struct da_session *d_DASessionCreate(const void *alloc) {
    return cf_alloc(alloc, sizeof(struct da_session), CF_CG_EVENT, &da_ops);
}
DX_FN(DASessionCreate);

static struct da_disk *d_DADiskCreateFromVolumePath(const void *alloc, const void *session, const void *url) {
    (void)session;
    struct da_disk *d = cf_alloc(alloc, sizeof *d, CF_CG_EVENT, &da_ops);
    if (!d) return NULL;
    snprintf(d->bsd, sizeof d->bsd, "disk0s1");
    snprintf(d->path, sizeof d->path, "/");
    typedef Boolean (*url_fs_fn)(const void *, Boolean, uint8_t *, CFIndex);
    url_fs_fn fn = (url_fs_fn)dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    if (url && fn) {
        uint8_t buf[512] = {0};
        if (fn(url, 1, buf, sizeof buf - 1) && buf[0]) snprintf(d->path, sizeof d->path, "%s", (const char *)buf);
    }
    return d;
}
DX_FN(DADiskCreateFromVolumePath);

static struct da_disk *d_DADiskCreateFromBSDName(const void *alloc, const void *session, const char *name) {
    (void)session;
    struct da_disk *d = cf_alloc(alloc, sizeof *d, CF_CG_EVENT, &da_ops);
    if (!d) return NULL;
    snprintf(d->bsd, sizeof d->bsd, "%s", name ? name : "disk0s1");
    snprintf(d->path, sizeof d->path, "/");
    return d;
}
DX_FN(DADiskCreateFromBSDName);

static const char *d_DADiskGetBSDName(const struct da_disk *d) {
    return d ? d->bsd : "disk0s1";
}
DX_FN(DADiskGetBSDName);

static io_object_t d_DADiskCopyIOMedia(const struct da_disk *d) {
    (void)d;
    return 0;
}
DX_FN(DADiskCopyIOMedia);

static struct cf_dict *d_DADiskCopyDescription(const struct da_disk *d) {
    struct cf_dict *dict = mutable_dict();
    const char *path = d ? d->path : "/";
    const char *vname = !strcmp(path, "/") ? "Macintosh HD" : (strrchr(path, '/') ? strrchr(path, '/') + 1 : path);
    if (!vname[0]) vname = "Macintosh HD";
    put_str(dict, "DAVolumeName", vname);
    put_str(dict, "DAVolumeKind", "apfs");
    put_str(dict, "DAMediaName", d ? d->bsd : "disk0s1");
    put_str(dict, "DADeviceModel", "Linux Virtual Disk");
    put_str(dict, "DADeviceProtocol", "NVMe");
    put_bool(dict, "DAMediaWritable", true);
    put_bool(dict, "DAMediaRemovable", false);
    put_bool(dict, "DAMediaEncrypted", false);
    struct cf_string *ps = str(path);
    typedef const void *(*url_create_fn)(const void *, const void *, int, Boolean);
    url_create_fn ufn = (url_create_fn)dx_registry_lookup("_CFURLCreateWithFileSystemPath");
    if (ufn) {
        const void *u = ufn(NULL, ps, 0, 1);
        if (u) put(dict, "DAVolumePath", u);
    }
    d_CFRelease(ps);
    return dict;
}
DX_FN(DADiskCopyDescription);

/* CoreServices / CacheDelete */
static uint64_t d_CSDiskSpaceGetRecoveryEstimate(const void *url) {
    (void)url;
    return 0;
}
DX_FN(CSDiskSpaceGetRecoveryEstimate);
