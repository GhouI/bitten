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

/* ---- SCNetworkInterface, SCNetworkService ---- */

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
