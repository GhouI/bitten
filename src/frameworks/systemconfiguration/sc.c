/* SystemConfiguration: the dynamic-store queries programs make for the
 * machine's names and the console user. The computer name is the host's
 * name (a container's hostname), the local host name the same up to the
 * first dot, and the console user the user the program runs as. Written
 * from Apple's public documentation. */
#include <pwd.h>
#include <stdbool.h>
#include <string.h>
#include <unistd.h>

#include "../corefoundation/cf.h"

enum { UTF8 = 0x08000100 };

static struct cf_string *hostname_string(bool local) {
    char name[256] = "localhost";
    if (gethostname(name, sizeof name - 1) != 0) strcpy(name, "localhost");
    name[sizeof name - 1] = 0;
    if (local) {
        char *dot = strchr(name, '.');
        if (dot) *dot = 0;
    }
    return d_CFStringCreateWithCString(NULL, name, UTF8);
}

static struct cf_string *d_SCDynamicStoreCopyComputerName(const void *store, uint32_t *encoding) {
    if (encoding) *encoding = UTF8;
    return hostname_string(false);
}
DX_FN(SCDynamicStoreCopyComputerName);

static struct cf_string *d_SCDynamicStoreCopyLocalHostName(const void *store) { return hostname_string(true); }
DX_FN(SCDynamicStoreCopyLocalHostName);

static struct cf_string *d_SCDynamicStoreCopyConsoleUser(const void *store, uint32_t *uid, uint32_t *gid) {
    uid_t u = getuid();
    struct passwd *pw = getpwuid(u);
    if (uid) *uid = u;
    if (gid) *gid = pw ? pw->pw_gid : getgid();
    return d_CFStringCreateWithCString(NULL, pw ? pw->pw_name : "mac", UTF8);
}
DX_FN(SCDynamicStoreCopyConsoleUser);

/* ---- SCNetworkReachability, SCNetworkInterface, SCNetworkService ---- */

#define SC_CONST(name)                                                           \
    static const struct cf_string *d_##name;                                     \
    DX_EXPORT("_" #name, &d_##name)

SC_CONST(kSCNetworkInterfaceTypeBluetooth);
SC_CONST(kSCNetworkInterfaceTypeEthernet);
SC_CONST(kSCNetworkInterfaceTypeIEEE80211);
SC_CONST(kSCNetworkInterfaceTypeWWAN);
SC_CONST(kSCPropNetEthernetMediaSubType);

__attribute__((constructor)) static void sc_init_constants(void) {
    d_kSCNetworkInterfaceTypeBluetooth = d___CFStringMakeConstantString("Bluetooth");
    d_kSCNetworkInterfaceTypeEthernet = d___CFStringMakeConstantString("Ethernet");
    d_kSCNetworkInterfaceTypeIEEE80211 = d___CFStringMakeConstantString("IEEE80211");
    d_kSCNetworkInterfaceTypeWWAN = d___CFStringMakeConstantString("WWAN");
    d_kSCPropNetEthernetMediaSubType = d___CFStringMakeConstantString("MediaSubType");
}

struct sc_reachability {
    struct cf_object base;
    uint32_t flags;
};
static const struct cf_ops sc_reach_ops = {NULL, NULL, NULL, NULL};

static struct sc_reachability *d_SCNetworkReachabilityCreateWithAddress(const void *alloc, const void *addr) {
    (void)addr;
    struct sc_reachability *r = cf_alloc(alloc, sizeof *r, CF_CG_EVENT, &sc_reach_ops);
    if (r) r->flags = 2; /* kSCNetworkReachabilityFlagsReachable */
    return r;
}
DX_FN(SCNetworkReachabilityCreateWithAddress);

static struct sc_reachability *d_SCNetworkReachabilityCreateWithName(const void *alloc, const char *name) {
    (void)name;
    struct sc_reachability *r = cf_alloc(alloc, sizeof *r, CF_CG_EVENT, &sc_reach_ops);
    if (r) r->flags = 2;
    return r;
}
DX_FN(SCNetworkReachabilityCreateWithName);

static Boolean d_SCNetworkReachabilityGetFlags(const struct sc_reachability *r, uint32_t *flags) {
    if (flags) *flags = r ? r->flags : 2;
    return 1;
}
DX_FN(SCNetworkReachabilityGetFlags);

static Boolean d_SCNetworkReachabilitySetCallback(struct sc_reachability *r, void *cb, void *ctx) {
    (void)r; (void)cb; (void)ctx;
    return 1;
}
DX_FN(SCNetworkReachabilitySetCallback);

static Boolean d_SCNetworkReachabilitySetDispatchQueue(struct sc_reachability *r, void *q) {
    (void)r; (void)q;
    return 1;
}
DX_FN(SCNetworkReachabilitySetDispatchQueue);

static Boolean d_SCNetworkReachabilityScheduleWithRunLoop(struct sc_reachability *r, void *rl, const void *mode) {
    (void)r; (void)rl; (void)mode;
    return 1;
}
DX_FN(SCNetworkReachabilityScheduleWithRunLoop);

static Boolean d_SCNetworkReachabilityUnscheduleFromRunLoop(struct sc_reachability *r, void *rl, const void *mode) {
    (void)r; (void)rl; (void)mode;
    return 1;
}
DX_FN(SCNetworkReachabilityUnscheduleFromRunLoop);

static struct cf_array *d_SCNetworkInterfaceCopyAll(void) {
    return d_CFArrayCreate(NULL, NULL, 0, &d_kCFTypeArrayCallBacks);
}
DX_FN(SCNetworkInterfaceCopyAll);

static const struct cf_string *d_SCNetworkInterfaceGetBSDName(const void *iface) { (void)iface; return NULL; }
DX_FN(SCNetworkInterfaceGetBSDName);
static const struct cf_string *d_SCNetworkInterfaceGetHardwareAddressString(const void *iface) { (void)iface; return NULL; }
DX_FN(SCNetworkInterfaceGetHardwareAddressString);
static const struct cf_string *d_SCNetworkInterfaceGetInterfaceType(const void *iface) { (void)iface; return NULL; }
DX_FN(SCNetworkInterfaceGetInterfaceType);
static const struct cf_string *d_SCNetworkInterfaceGetLocalizedDisplayName(const void *iface) { (void)iface; return NULL; }
DX_FN(SCNetworkInterfaceGetLocalizedDisplayName);
static Boolean d_SCNetworkInterfaceCopyMediaOptions(const void *iface, const void **cur, const void **active,
                                                    const void **avail, Boolean filter) {
    (void)iface; (void)filter;
    if (cur) *cur = NULL;
    if (active) *active = NULL;
    if (avail) *avail = NULL;
    return 0;
}
DX_FN(SCNetworkInterfaceCopyMediaOptions);

static struct cf_array *d_SCNetworkServiceCopyAll(const void *prefs) {
    (void)prefs;
    return d_CFArrayCreate(NULL, NULL, 0, &d_kCFTypeArrayCallBacks);
}
DX_FN(SCNetworkServiceCopyAll);
static const void *d_SCNetworkServiceGetInterface(const void *svc) { (void)svc; return NULL; }
DX_FN(SCNetworkServiceGetInterface);
static const struct cf_string *d_SCNetworkServiceGetServiceID(const void *svc) { (void)svc; return NULL; }
DX_FN(SCNetworkServiceGetServiceID);
static const void *d_SCPreferencesCreate(const void *alloc, const void *name, const void *prefsID) {
    (void)alloc; (void)name; (void)prefsID;
    return NULL;
}
DX_FN(SCPreferencesCreate);
static const void *d_SCDynamicStoreCreate(const void *alloc, const void *name, void *cb, void *ctx) {
    (void)alloc; (void)name; (void)cb; (void)ctx;
    return NULL;
}
DX_FN(SCDynamicStoreCreate);
static const void *d_SCDynamicStoreCopyValue(const void *store, const void *key) {
    (void)store; (void)key;
    return NULL;
}
DX_FN(SCDynamicStoreCopyValue);
