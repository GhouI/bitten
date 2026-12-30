// Passwords by SecItem and by the older calls: one store, seen from both sides.
// With arguments it does one thing and says what came of it, for
// tests/loader/keychain_store.py, which restarts it and stops the keyring.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define K(c) ((__bridge NSString *)c)
#define D(d) ((__bridge CFDictionaryRef)(d))
#define DATA(s) [NSData dataWithBytes:(s) length:strlen(s)]
typedef const void *Ref;
struct attribute { uint32_t tag, length; void *data; };
struct attributes { uint32_t count; struct attribute *list; };
extern const CFStringRef kSecClass, kSecClassGenericPassword, kSecClassInternetPassword, kSecAttrAccount, kSecAttrService, kSecAttrServer, kSecAttrLabel,
    kSecAttrAccessGroup, kSecAttrPort, kSecAttrSynchronizable, kSecValueData, kSecReturnData, kSecReturnAttributes, kSecReturnRef, kSecMatchLimit,
    kSecMatchLimitAll, kSecMatchSearchList, kSecUseKeychain, kSecUseAuthenticationUI, kSecUseAuthenticationUIFail, kSecUseAuthenticationUISkip;
int SecItemAdd(CFDictionaryRef, CFTypeRef *), SecItemCopyMatching(CFDictionaryRef, CFTypeRef *);
int SecItemUpdate(CFDictionaryRef, CFDictionaryRef), SecItemDelete(CFDictionaryRef);
int SecKeychainCreate(const char *, uint32_t, const char *, Boolean, Ref, Ref *), SecKeychainDelete(Ref), SecKeychainCopyDefault(Ref *);
int SecKeychainGetStatus(Ref, uint32_t *), SecKeychainSetUserInteractionAllowed(Boolean), SecKeychainGetUserInteractionAllowed(Boolean *);
int SecKeychainAddGenericPassword(Ref, uint32_t, const char *, uint32_t, const char *, uint32_t, const void *, Ref *);
int SecKeychainFindGenericPassword(Ref, uint32_t, const char *, uint32_t, const char *, uint32_t *, void **, Ref *);
int SecKeychainAddInternetPassword(Ref, uint32_t, const char *, uint32_t, const char *, uint32_t, const char *, uint32_t, const char *, uint16_t,
                                   uint32_t, uint32_t, uint32_t, const void *, Ref *);
int SecKeychainFindInternetPassword(Ref, uint32_t, const char *, uint32_t, const char *, uint32_t, const char *, uint32_t, const char *, uint16_t,
                                    uint32_t, uint32_t, uint32_t *, void **, Ref *);
int SecKeychainItemModifyContent(Ref, const struct attributes *, uint32_t, const void *), SecKeychainItemDelete(Ref);
int SecKeychainItemCopyContent(Ref, uint32_t *, struct attributes *, uint32_t *, void **), SecKeychainItemFreeContent(struct attributes *, void *);

/* ---- one step at a time ---- */

static NSMutableDictionary *query(const char *service, const char *account) {
    return [@{K(kSecClass) : K(kSecClassGenericPassword), K(kSecAttrService) : @(service), K(kSecAttrAccount) : @(account)} mutableCopy];
}
static int say(int status, const void *secret, size_t length) {
    printf("%d", status);
    if (secret) printf(" %.*s", (int)length, (const char *)secret);
    printf("\n");
    return 0;
}
static int item(const char *verb, char **a, int n) {
    NSMutableDictionary *q = query(a[0], a[1]);
    if (!strcmp(verb, "delete")) return say(SecItemDelete(D(q)), NULL, 0);
    if (!strcmp(verb, "update")) return say(SecItemUpdate(D(q), D(@{K(kSecValueData) : DATA(a[2])})), NULL, 0);
    if (!strcmp(verb, "add")) {
        q[K(kSecValueData)] = DATA(a[2]);
        return say(SecItemAdd(D(q), NULL), NULL, 0);
    }
    q[K(kSecReturnData)] = @YES;
    if (n > 2) q[K(kSecUseAuthenticationUI)] = K((!strcmp(a[2], "skip") ? kSecUseAuthenticationUISkip : kSecUseAuthenticationUIFail));
    CFTypeRef out = NULL;
    int status = SecItemCopyMatching(D(q), &out);
    NSData *data = (__bridge_transfer NSData *)out;
    return say(status, data.bytes, data.length);
}
static int old(const char *verb, char **a) {
    uint32_t s = (uint32_t)strlen(a[0]), c = (uint32_t)strlen(a[1]), length = 0;
    void *data = NULL;
    Ref found = NULL;
    if (!strcmp(verb, "add")) return say(SecKeychainAddGenericPassword(NULL, s, a[0], c, a[1], (uint32_t)strlen(a[2]), a[2], NULL), NULL, 0);
    int status = SecKeychainFindGenericPassword(NULL, s, a[0], c, a[1], &length, &data, &found);
    if (!status && !strcmp(verb, "update")) return say(SecKeychainItemModifyContent(found, NULL, (uint32_t)strlen(a[2]), a[2]), NULL, 0);
    if (!status && !strcmp(verb, "delete")) return say(SecKeychainItemDelete(found), NULL, 0);
    return say(status, data, length);
}
static int step(int argc, char **argv) {
    if (!strcmp(argv[1], "quiet")) {
        SecKeychainSetUserInteractionAllowed(false);
        argv++, argc--;
    }
    if (!strcmp(argv[1], "item")) return item(argv[2], argv + 3, argc - 3);
    if (!strcmp(argv[1], "old")) return old(argv[2], argv + 3);
    if (!strcmp(argv[1], "status")) {
        uint32_t state = 0;
        int status = SecKeychainGetStatus(NULL, &state);
        printf("%d %u\n", status, state);
        return 0;
    }
    if (!strcmp(argv[1], "count")) {
        CFTypeRef out = NULL;
        NSDictionary *all = @{K(kSecClass) : K(kSecClassGenericPassword), K(kSecMatchLimit) : K(kSecMatchLimitAll), K(kSecReturnAttributes) : @YES};
        int status = SecItemCopyMatching(D(all), &out);
        printf("%d %lu\n", status, (unsigned long)((__bridge_transfer NSArray *)out).count);
        return 0;
    }
    if (!strcmp(argv[1], "many")) /* until it is stopped, or so many */
        for (int i = 0, n = atoi(argv[3]); i < n; i++) {
            char account[64];
            snprintf(account, sizeof account, "%s-%d", argv[2], i);
            int status = i % 2 ? SecKeychainAddGenericPassword(NULL, 4, "many", (uint32_t)strlen(account), account, 5, "dummy", NULL)
                               : ({ NSMutableDictionary *q = query("many", account); q[K(kSecValueData)] = DATA("dummy"); SecItemAdd(D(q), NULL); });
            printf("%d %s\n", status, account);
            fflush(stdout);
        }
    return 0;
}

/* ---- all in one ---- */

static BOOL secret_is(Ref item, const char *want) {
    uint32_t length = 0;
    void *data = NULL;
    int status = SecKeychainItemCopyContent(item, NULL, NULL, &length, &data);
    BOOL same = !status && length == strlen(want) && !memcmp(data, want, length);
    SecKeychainItemFreeContent(NULL, data);
    return same;
}
static void both_ways(void) {
    Ref made = NULL, found = NULL;
    uint32_t length = 0;
    void *data = NULL;
    CFTypeRef out = NULL;
    /* Added by one, found, changed and deleted by the other. */
    CHECK(!SecKeychainAddGenericPassword(NULL, 3, "app", 2, "me", 3, "one", &made) && made);
    NSMutableDictionary *q = query("app", "me"), *add = query("app", "me");
    q[K(kSecReturnData)] = @YES;
    add[K(kSecValueData)] = DATA("x");
    CHECK(SecItemAdd(D(add), NULL) == -25299 && !SecItemCopyMatching(D(q), &out) && [(__bridge_transfer NSData *)out isEqual:DATA("one")]);
    CHECK(!SecItemUpdate(D(query("app", "me")), D(@{K(kSecValueData) : DATA("two")})) && secret_is(made, "two"));
    /* One item is one object, whichever call it comes from. */
    q[K(kSecReturnData)] = nil;
    q[K(kSecReturnRef)] = @YES;
    CHECK(!SecItemCopyMatching(D(q), &out) && out == made);
    CFRelease(out);
    CHECK(!SecItemDelete(D(query("app", "me"))) && SecKeychainItemCopyContent(made, NULL, NULL, &length, &data) == -25300);
    CHECK(SecKeychainItemModifyContent(made, NULL, 1, "x") == -25300);
    CFRelease(made);

    /* Attributes, also those that are not text or not UTF-8. */
    struct attribute change[] = {{'icmt', 4, "note"}, {'crtr', 4, &(uint32_t){'abcd'}}, {'acct', 3, "a\xff" "b"}};
    CHECK(!SecKeychainAddGenericPassword(NULL, 3, "app", 2, "me", 0, NULL, &made) && !SecKeychainItemModifyContent(made, &(struct attributes){3, change}, 3, "new"));
    CHECK(!SecKeychainFindGenericPassword(NULL, 3, "app", 3, "a\xff" "b", &length, &data, &found) && found == made && length == 3 && !memcmp(data, "new", 3));
    SecKeychainItemFreeContent(NULL, data);
    struct attribute got[] = {{'icmt', 0, NULL}, {'crtr', 0, NULL}, {'acct', 0, NULL}, {'svce', 0, NULL}};
    CHECK(!SecKeychainItemCopyContent(found, NULL, &(struct attributes){4, got}, NULL, NULL));
    CHECK(got[0].length == 4 && !memcmp(got[0].data, "note", 4) && got[1].length == 4 && *(uint32_t *)got[1].data == 'abcd');
    CHECK(got[2].length == 3 && !memcmp(got[2].data, "a\xff" "b", 3) && got[3].length == 3);
    SecKeychainItemFreeContent(&(struct attributes){4, got}, NULL);
    CFRelease(found);
    CHECK(!SecKeychainItemDelete(made) && SecKeychainItemDelete(made) == -25300);
    CFRelease(made);

    /* A server's other port is another item. */
    CHECK(!SecKeychainAddInternetPassword(NULL, 4, "host", 0, NULL, 2, "me", 0, NULL, 0, 'htps', 0, 1, "a", NULL));
    CHECK(!SecKeychainAddInternetPassword(NULL, 4, "host", 0, NULL, 2, "me", 0, NULL, 8443, 'htps', 0, 1, "b", NULL));
    CHECK(SecKeychainAddInternetPassword(NULL, 4, "host", 0, NULL, 2, "me", 0, NULL, 8443, 'htps', 0, 1, "c", NULL) == -25299);
    CHECK(!SecKeychainFindInternetPassword(NULL, 4, "host", 0, NULL, 0, NULL, 0, NULL, 8443, 0, 0, &length, &data, NULL) && length == 1 && *(char *)data == 'b');
    SecKeychainItemFreeContent(NULL, data);
    NSDictionary *host = @{K(kSecClass) : K(kSecClassInternetPassword), K(kSecAttrServer) : @"host"};
    CHECK(!SecItemDelete(D(host)) && SecItemDelete(D(host)) == -25300);
}
static void apart(void) {
    /* An access group's item is not another's. */
    NSMutableDictionary *one = query("shared", "me"), *two = query("shared", "me");
    one[K(kSecAttrAccessGroup)] = @"TEAM.one";
    two[K(kSecAttrAccessGroup)] = @"TEAM.two";
    NSMutableDictionary *a = [one mutableCopy], *b = [two mutableCopy], *get = [one mutableCopy];
    a[K(kSecValueData)] = DATA("1");
    b[K(kSecValueData)] = DATA("2");
    get[K(kSecReturnData)] = @YES;
    CFTypeRef out = NULL;
    CHECK(!SecItemAdd(D(a), NULL) && SecItemCopyMatching(D(two), NULL) == -25300 && !SecItemAdd(D(b), NULL) && SecItemAdd(D(b), NULL) == -25299);
    CHECK(!SecItemCopyMatching(D(get), &out) && [(__bridge_transfer NSData *)out isEqual:DATA("1")]);
    /* An update cannot make two of one, and then changes nothing. */
    CHECK(SecItemUpdate(D(one), D((@{K(kSecAttrAccessGroup) : @"TEAM.two", K(kSecValueData) : DATA("3")}))) == -25299);
    CHECK(!SecItemCopyMatching(D(get), &out) && [(__bridge_transfer NSData *)out isEqual:DATA("1")]);
    CHECK(!SecItemDelete(D(one)) && SecItemDelete(D(one)) == -25300 && !SecItemDelete(D(two)));
    /* Not synchronized is what an item is when nothing is said. */
    a[K(kSecAttrSynchronizable)] = @NO;
    CHECK(!SecItemAdd(D(a), NULL));
    a[K(kSecAttrSynchronizable)] = nil;
    CHECK(SecItemAdd(D(a), NULL) == -25299 && !SecItemDelete(D(one)));

    /* What goes into a keychain of the program's own stays out of the login one. */
    Ref own = NULL, login = NULL, item = NULL, same = NULL;
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"own.keychain"];
    CHECK(!SecKeychainCopyDefault(&login) && !SecKeychainCreate(path.fileSystemRepresentation, 2, "pw", false, NULL, &own));
    CHECK(!SecKeychainAddGenericPassword(own, 3, "app", 2, "me", 1, "o", &item) && SecKeychainAddGenericPassword(own, 3, "app", 2, "me", 1, "p", NULL) == -25299);
    CHECK(SecKeychainFindGenericPassword(login, 3, "app", 2, "me", NULL, NULL, NULL) == -25300);
    CHECK(!SecKeychainAddGenericPassword(login, 3, "app", 2, "me", 1, "l", NULL));
    CHECK(!SecKeychainFindGenericPassword(own, 3, "app", 2, "me", NULL, NULL, &same) && same == item && secret_is(item, "o"));
    CFRelease(same);
    CHECK(!SecKeychainFindGenericPassword(login, 3, "app", 2, "me", NULL, NULL, &same) && same != item && secret_is(same, "l"));
    CHECK(!SecKeychainItemModifyContent(item, NULL, 2, "oo") && secret_is(item, "oo") && secret_is(same, "l"));
    NSMutableDictionary *q = query("app", "me"), *q2 = query("mine", "me");
    q[K(kSecMatchSearchList)] = @[ (__bridge id)own ];
    CHECK(!SecItemUpdate(D(q), D(@{K(kSecValueData) : DATA("ooo")})) && secret_is(item, "ooo") && secret_is(same, "l"));
    CHECK(!SecItemDelete(D(q)) && SecKeychainItemDelete(item) == -25300 && !SecKeychainItemDelete(same));
    q2[K(kSecUseKeychain)] = (__bridge id)own;
    q2[K(kSecValueData)] = DATA("m");
    CHECK(!SecItemAdd(D(q2), NULL) && SecItemAdd(D(q2), NULL) == -25299 && SecKeychainFindGenericPassword(login, 4, "mine", 2, "me", NULL, NULL, NULL) == -25300);
    CFRelease(same);
    CFRelease(item);
    CHECK(!SecKeychainDelete(own) && SecKeychainFindGenericPassword(NULL, 4, "mine", 2, "me", NULL, NULL, NULL) == -25300);
    CHECK(SecKeychainAddGenericPassword(own, 3, "app", 2, "me", 1, "o", NULL) == -25294);
    CFRelease(own);
    CFRelease(login);
    Boolean allowed = false;
    CHECK(!SecKeychainGetUserInteractionAllowed(&allowed) && allowed && !SecKeychainSetUserInteractionAllowed(false));
    CHECK(!SecKeychainGetUserInteractionAllowed(&allowed) && !allowed);
}
/* A file that cannot be read is not taken for an empty one. */
static void damaged(void) {
    NSString *file = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Keychains/bitten.plist"];
    NSData *junk = DATA("junk");
    CHECK([junk writeToFile:file atomically:YES]);
    CHECK(SecItemCopyMatching(D(query("a", "b")), NULL) == -26275 && SecKeychainAddGenericPassword(NULL, 1, "a", 1, "b", 1, "c", NULL) == -26275);
    CHECK([[NSData dataWithContentsOfFile:file] isEqual:junk]);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1) return step(argc, argv);
        char home[] = "/tmp/keychain-XXXXXX";
        CHECK(mkdtemp(home));
        setenv("HOME", home, 1);
        setenv("CFFIXED_USER_HOME", home, 1);
        setenv("DBUS_SESSION_BUS_ADDRESS", "", 1);
        both_ways();
        apart();
        damaged();
        [[NSFileManager defaultManager] removeItemAtPath:@(home) error:NULL];
        printf("keychain items: ok\n");
    }
    return 0;
}
