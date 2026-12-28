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
    puts("systemconfiguration ok");
    return 0;
}
