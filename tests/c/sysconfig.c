/* SystemConfiguration: the machine's names and the console user. */
#include "darwin.h"

typedef const void *CFRef;
CFRef SCDynamicStoreCopyComputerName(CFRef store, unsigned int *encoding);
CFRef SCDynamicStoreCopyLocalHostName(CFRef store);
CFRef SCDynamicStoreCopyConsoleUser(CFRef store, unsigned int *uid, unsigned int *gid);
unsigned char CFStringGetCString(CFRef, char *, long, unsigned int);
long CFStringGetLength(CFRef);
void CFRelease(CFRef);
int gethostname(char *, unsigned long);
unsigned int getuid(void);

CFRef SCDynamicStoreCreate(CFRef, CFRef, void *, void *);
CFRef SCDynamicStoreCopyValue(CFRef, CFRef);
CFRef SCDynamicStoreKeyCreateNetworkGlobalEntity(CFRef, CFRef, CFRef);
CFRef SCDynamicStoreKeyCreateProxies(CFRef);
CFRef SCDynamicStoreCreateRunLoopSource(CFRef, CFRef, long);
unsigned char SCDynamicStoreSetNotificationKeys(CFRef, CFRef, CFRef);
extern const CFRef kSCDynamicStoreDomainState, kSCEntNetIPv4, kSCEntNetInterface;
int SCError(void);
const char *SCErrorString(int);
CFRef SCNetworkReachabilityCreateWithAddress(CFRef, const void *);
CFRef SCNetworkReachabilityCreateWithAddressPair(CFRef, const void *, const void *);
CFRef SCNetworkReachabilityCreateWithName(CFRef, const char *);
unsigned char SCNetworkReachabilityGetFlags(CFRef, unsigned int *);
unsigned char SCNetworkReachabilitySetCallback(CFRef, void (*)(CFRef, unsigned int, void *), void *);
unsigned char SCNetworkReachabilitySetDispatchQueue(CFRef, void *);
void *dispatch_get_global_queue(long, unsigned long);
extern const CFRef kSCPropNetProxiesGopherEnable;

struct in { unsigned char len, family; unsigned short port; unsigned int addr; unsigned char zero[8]; };
static void changed(CFRef target, unsigned int flags, void *info) {}
/* What holds with a network and without one. */
static void reachability(void) {
    struct in loopback = {16, 2, 0, 0x0100007f, {0}}, none = {16, 2, 0, 0, {0}}, foreign = {16, 2, 0, 0x070200c0, {0}};
    unsigned int flags = 0, all = 0;
    CFRef t = SCNetworkReachabilityCreateWithAddress(NULL, &loopback);
    CHECK(t && SCNetworkReachabilityGetFlags(t, &flags));
    CHECK((flags & 0x10002) == 0x10002); /* reachable, a local address */
    CHECK(SCNetworkReachabilitySetCallback(t, changed, NULL));
    CHECK(SCNetworkReachabilitySetDispatchQueue(t, dispatch_get_global_queue(0, 0)));
    CHECK(!SCNetworkReachabilitySetDispatchQueue(t, dispatch_get_global_queue(0, 0)) && SCError() == 1002);
    CHECK(SCNetworkReachabilitySetDispatchQueue(t, NULL));
    CFRelease(t);
    t = SCNetworkReachabilityCreateWithName(NULL, "localhost");
    CHECK(t && SCNetworkReachabilityGetFlags(t, &flags) && (flags & 0x10002) == 0x10002);
    CFRelease(t);
    t = SCNetworkReachabilityCreateWithAddress(NULL, &none);
    CHECK(t && SCNetworkReachabilityGetFlags(t, &all) && !(all & ~2u));
    CFRelease(t);
    t = SCNetworkReachabilityCreateWithName(NULL, "host.example");
    CHECK(t && SCNetworkReachabilityGetFlags(t, &flags) && (!all || flags == 2));
    CFRelease(t);
    /* an address that is not this machine's cannot be a source */
    t = SCNetworkReachabilityCreateWithAddressPair(NULL, &foreign, &loopback);
    CHECK(t && SCNetworkReachabilityGetFlags(t, &flags) && flags == 0);
    CFRelease(t);
    t = SCNetworkReachabilityCreateWithAddressPair(NULL, &loopback, &loopback);
    CHECK(t && SCNetworkReachabilityGetFlags(t, &flags) && flags & 2);
    CFRelease(t);
    CHECK(!SCNetworkReachabilityCreateWithAddressPair(NULL, NULL, NULL) && SCError() == 1002);
    CHECK(!SCNetworkReachabilityCreateWithName(NULL, NULL) && SCError() == 1002);
    char text[64];
    CHECK(CFStringGetCString(kSCPropNetProxiesGopherEnable, text, sizeof text, 0x08000100) && !strcmp(text, "GopherEnable"));
}

int main(void) {
    char host[256], got[256];
    unsigned int enc = 0, uid = 99, gid = 99;
    CHECK(gethostname(host, sizeof host) == 0);
    CFRef name = SCDynamicStoreCopyComputerName(NULL, &enc);
    CHECK(name && enc == 0x08000100 && CFStringGetCString(name, got, sizeof got, 0x08000100));
    CHECK(strcmp(got, host) == 0);
    CFRelease(name);
    CFRef local = SCDynamicStoreCopyLocalHostName(NULL);
    CHECK(local && CFStringGetLength(local) > 0);
    CFRelease(local);
    CFRef user = SCDynamicStoreCopyConsoleUser(NULL, &uid, &gid);
    CHECK(user && CFStringGetLength(user) > 0 && uid == getuid());
    CFRelease(user);

    CFRef store = SCDynamicStoreCreate(NULL, NULL, NULL, NULL);
    CHECK(store && SCError() == 0 && strcmp(SCErrorString(SCError()), "Success!") == 0);
    CFRef key = SCDynamicStoreKeyCreateNetworkGlobalEntity(NULL, kSCDynamicStoreDomainState, kSCEntNetIPv4);
    CHECK(CFStringGetCString(key, got, sizeof got, 0x08000100) && strcmp(got, "State:/Network/Global/IPv4") == 0);
    CHECK(SCDynamicStoreSetNotificationKeys(store, NULL, NULL));
    CFRef route = SCDynamicStoreCopyValue(store, key); /* none without a network */
    CHECK(SCError() == (route ? 0 : 1004));
    if (route) CFRelease(route);
    CFRelease(key);
    key = SCDynamicStoreKeyCreateProxies(NULL);
    CFRef proxies = SCDynamicStoreCopyValue(store, key);
    CHECK(proxies && SCError() == 0);
    CFRelease(proxies);
    CFRelease(key);
    key = SCDynamicStoreKeyCreateNetworkGlobalEntity(NULL, kSCDynamicStoreDomainState, kSCEntNetInterface);
    CHECK(!SCDynamicStoreCopyValue(store, key) && strcmp(SCErrorString(SCError()), "No such key") == 0);
    CFRelease(key);
    CHECK(!SCDynamicStoreCreateRunLoopSource(NULL, NULL, 0) && SCError() == 1002);
    CFRelease(store);
    reachability();
    puts("systemconfiguration ok");
    return 0;
}
