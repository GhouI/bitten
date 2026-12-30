// Access lists of keychain items: who may read a password without being asked,
// kept with the item, and what comes of reading one as somebody else.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
#define K(c) ((__bridge NSString *)c)
#define D(d) ((__bridge CFDictionaryRef)(d))
#define A(a) ((__bridge CFArrayRef)(a))
typedef const void *Ref;
extern const CFStringRef kSecClass, kSecClassGenericPassword, kSecAttrAccount, kSecAttrService, kSecAttrAccess, kSecValueData, kSecReturnData,
    kSecReturnAttributes, kSecReturnRef, kSecMatchLimit, kSecMatchLimitAll, kSecUseAuthenticationUI, kSecUseAuthenticationUIFail,
    kSecUseAuthenticationUISkip, kSecACLAuthorizationAny, kSecACLAuthorizationDecrypt, kSecACLAuthorizationEncrypt, kSecACLAuthorizationChangeACL,
    kSecACLAuthorizationSign;
int SecItemAdd(CFDictionaryRef, CFTypeRef *), SecItemCopyMatching(CFDictionaryRef, CFTypeRef *);
int SecItemUpdate(CFDictionaryRef, CFDictionaryRef), SecItemDelete(CFDictionaryRef);
int SecTrustedApplicationCreateFromPath(const char *, Ref *), SecTrustedApplicationCopyData(Ref, CFDataRef *), SecTrustedApplicationSetData(Ref, CFDataRef);
int SecAccessCreate(CFStringRef, CFArrayRef, Ref *), SecAccessCopyACLList(Ref, CFArrayRef *);
int SecAccessCopyOwnerAndACL(Ref, uid_t *, gid_t *, uint32_t *, CFArrayRef *);
Ref SecAccessCreateWithOwnerAndACL(uid_t, gid_t, uint32_t, CFArrayRef, CFErrorRef *);
CFArrayRef SecAccessCopyMatchingACLList(Ref, CFTypeRef), SecACLCopyAuthorizations(Ref);
int SecACLCreateWithSimpleContents(Ref, CFArrayRef, CFStringRef, uint16_t, Ref *), SecACLRemove(Ref), SecACLUpdateAuthorizations(Ref, CFArrayRef);
int SecACLCopyContents(Ref, CFArrayRef *, CFStringRef *, uint16_t *), SecACLSetContents(Ref, CFArrayRef, CFStringRef, uint16_t);
int SecKeychainItemCopyAccess(Ref, Ref *), SecKeychainItemSetAccess(Ref, Ref), SecKeychainSetUserInteractionAllowed(Boolean);
int SecKeychainFindGenericPassword(Ref, uint32_t, const char *, uint32_t, const char *, uint32_t *, void **, Ref *);
CFTypeID SecAccessGetTypeID(void), SecACLGetTypeID(void), SecTrustedApplicationGetTypeID(void);

static NSArray *entries(Ref access, CFStringRef operation) {
    return (__bridge_transfer NSArray *)(operation ? SecAccessCopyMatchingACLList(access, operation) : ({ CFArrayRef all; CHECK(!SecAccessCopyACLList(access, &all)); all; }));
}
static NSArray *trusted(id entry) {
    CFArrayRef list = (CFArrayRef)1;
    CHECK(!SecACLCopyContents((__bridge Ref)entry, &list, NULL, NULL));
    return (__bridge_transfer NSArray *)list;
}
static NSMutableDictionary *item(NSString *account) {
    return [@{K(kSecClass) : K(kSecClassGenericPassword), K(kSecAttrService) : @"access lists", K(kSecAttrAccount) : account} mutableCopy];
}
static NSDictionary *with(NSString *account, NSDictionary *more) {
    NSMutableDictionary *all = item(account);
    [all addEntriesFromDictionary:more];
    return all;
}

int main(void) {
    @autoreleasepool {
        NSData *secret = [@"hunter2" dataUsingEncoding:NSUTF8StringEncoding];
        NSString *other = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
        CHECK([[@"another program" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:other atomically:YES]);

        // applications
        Ref me, again, them, altered, none = (Ref)1;
        CHECK(!SecTrustedApplicationCreateFromPath(NULL, &me) && !SecTrustedApplicationCreateFromPath(NSProcessInfo.processInfo.arguments[0].fileSystemRepresentation, &again));
        CHECK(!SecTrustedApplicationCreateFromPath(other.fileSystemRepresentation, &them));
        CHECK(CFGetTypeID(me) == SecTrustedApplicationGetTypeID() && CFEqual(me, again) && CFHash(me) == CFHash(again) && !CFEqual(me, them));
        CHECK(SecTrustedApplicationCreateFromPath("/no/such/program", &none) && !none);
        CHECK([[@"altered" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:other atomically:YES]);
        CHECK(!SecTrustedApplicationCreateFromPath(other.fileSystemRepresentation, &altered) && !CFEqual(altered, them));
        CFDataRef data;
        CHECK(!SecTrustedApplicationCopyData(them, &data) && !SecTrustedApplicationSetData(altered, data) && CFEqual(altered, them));

        // the three entries of a default list
        Ref access, theirs;
        CHECK(!SecAccessCreate(CFSTR("Server password"), NULL, &access) && CFGetTypeID(access) == SecAccessGetTypeID());
        NSArray *owner = entries(access, kSecACLAuthorizationChangeACL), *safe = entries(access, kSecACLAuthorizationEncrypt),
                *restricted = entries(access, kSecACLAuthorizationDecrypt);
        CHECK(entries(access, NULL).count == 3 && owner.count == 1 && safe.count == 1 && restricted.count == 1);
        CHECK([restricted isEqual:entries(access, kSecACLAuthorizationSign)] && CFGetTypeID((__bridge Ref)owner[0]) == SecACLGetTypeID());
        CHECK(trusted(owner[0]) && !trusted(owner[0]).count && !trusted(safe[0]) && [trusted(restricted[0]) isEqual:@[ (__bridge id)me ]]);
        CHECK(SecACLRemove((__bridge Ref)owner[0]) == -25244 && entries(access, NULL).count == 3);
        CHECK(SecACLUpdateAuthorizations((__bridge Ref)safe[0], A(@[ K(kSecACLAuthorizationChangeACL) ])) == -25244);

        // entries added, altered and removed
        Ref entry;
        CFStringRef text;
        uint16_t prompt = 0;
        CHECK(!SecACLCreateWithSimpleContents(access, NULL, CFSTR("more"), 1, &entry) && entries(access, NULL).count == 4);
        CHECK([(__bridge_transfer NSArray *)SecACLCopyAuthorizations(entry) isEqual:@[ K(kSecACLAuthorizationAny) ]]);
        CHECK(entries(access, kSecACLAuthorizationDecrypt).count == 2);
        CHECK(!SecACLSetContents(entry, A(@[ (__bridge id)them ]), CFSTR("renamed"), 0x10));
        CHECK(!SecACLCopyContents(entry, NULL, &text, &prompt) && CFEqual(text, CFSTR("renamed")) && prompt == 0x10);
        CHECK(!SecACLUpdateAuthorizations(entry, A(@[ K(kSecACLAuthorizationSign) ])) && entries(access, kSecACLAuthorizationSign).count == 2);
        CHECK(!SecACLRemove(entry) && entries(access, NULL).count == 3 && SecACLRemove(entry));
        CHECK(SecACLSetContents((__bridge Ref)safe[0], A(@[ @"text" ]), CFSTR("x"), 0) == -50);
        uid_t uid;
        uint32_t type;
        Ref made = SecAccessCreateWithOwnerAndACL(12, 34, 1, A(restricted), NULL);
        CHECK(made && !SecAccessCopyOwnerAndACL(made, &uid, NULL, &type, NULL) && uid == 12 && type == 1);
        CHECK(entries(made, NULL).count == 2 && entries(made, kSecACLAuthorizationChangeACL).count == 1);

        // an item that this program may read, and its list, kept with it
        SecItemDelete(D((@{K(kSecClass) : K(kSecClassGenericPassword), K(kSecAttrService) : @"access lists"})));
        CFTypeRef found = NULL;
        CHECK(!SecItemAdd(D(with(@"mine", @{K(kSecValueData) : secret, K(kSecAttrAccess) : (__bridge id)access})), NULL));
        CHECK(!SecItemCopyMatching(D(with(@"mine", @{K(kSecReturnData) : @YES})), &found) && [(__bridge id)found isEqual:secret]);
        CHECK(!SecItemCopyMatching(D(with(@"mine", @{K(kSecReturnAttributes) : @YES})), &found));
        Ref kept = (__bridge Ref)((__bridge NSDictionary *)found)[K(kSecAttrAccess)];
        CHECK(kept && CFGetTypeID(kept) == SecAccessGetTypeID() && [trusted(entries(kept, kSecACLAuthorizationDecrypt)[0]) isEqual:@[ (__bridge id)me ]]);
        CHECK(SecItemAdd(D(with(@"bad", @{K(kSecValueData) : secret, K(kSecAttrAccess) : @"text"})), NULL) == -50);

        // one that is another program's: known to be there, not read, and its list not changed
        CHECK(!SecAccessCreate(CFSTR("Theirs"), A(@[ (__bridge id)them ]), &theirs));
        CHECK(!SecItemAdd(D(with(@"theirs", @{K(kSecValueData) : secret, K(kSecAttrAccess) : (__bridge id)theirs})), NULL));
        NSDictionary *fail = @{K(kSecReturnData) : @YES, K(kSecUseAuthenticationUI) : K(kSecUseAuthenticationUIFail)};
        CHECK(SecItemCopyMatching(D(with(@"theirs", fail)), &found) == -25308 && !found);
        CHECK(SecItemCopyMatching(D(with(@"theirs", @{K(kSecReturnData) : @YES, K(kSecUseAuthenticationUI) : K(kSecUseAuthenticationUISkip)})), &found) == -25300);
        CHECK(!SecItemCopyMatching(D(with(@"theirs", @{K(kSecReturnAttributes) : @YES})), &found) && !((__bridge NSDictionary *)found)[K(kSecValueData)]);
        NSDictionary *all = @{K(kSecClass) : K(kSecClassGenericPassword), K(kSecAttrService) : @"access lists", K(kSecReturnData) : @YES, K(kSecReturnAttributes) : @YES,
                              K(kSecMatchLimit) : K(kSecMatchLimitAll), K(kSecUseAuthenticationUI) : K(kSecUseAuthenticationUISkip)};
        CHECK(!SecItemCopyMatching(D(all), &found) && CFArrayGetCount(found) == 1);
        CHECK(!SecKeychainSetUserInteractionAllowed(false));
        uint32_t length;
        void *bytes = NULL;
        Ref object;
        CHECK(SecKeychainFindGenericPassword(NULL, 12, "access lists", 6, "theirs", &length, &bytes, NULL) == -25308 && !bytes);
        CHECK(!SecKeychainFindGenericPassword(NULL, 12, "access lists", 6, "theirs", NULL, NULL, &object));
        CHECK(!SecKeychainItemCopyAccess(object, &kept) && [trusted(entries(kept, kSecACLAuthorizationDecrypt)[0]) isEqual:@[ (__bridge id)them ]]);
        CHECK(SecKeychainItemSetAccess(object, access) == -25308);
        CHECK(!SecItemUpdate(D(item(@"theirs")), D(@{K(kSecValueData) : [NSData data]})));

        // one without a list is anybody's, until it is given one
        CHECK(!SecItemAdd(D(with(@"open", @{K(kSecValueData) : secret})), NULL));
        CHECK(!SecKeychainFindGenericPassword(NULL, 12, "access lists", 4, "open", &length, &bytes, &object) && length == 7);
        CHECK(!SecKeychainItemCopyAccess(object, &kept) && !trusted(entries(kept, kSecACLAuthorizationDecrypt)[0]));
        CHECK(!SecKeychainItemSetAccess(object, theirs));
        CHECK(SecItemCopyMatching(D(with(@"open", fail)), &found) == -25308);
        CHECK(!SecItemDelete(D((@{K(kSecClass) : K(kSecClassGenericPassword), K(kSecAttrService) : @"access lists"}))));
        [NSFileManager.defaultManager removeItemAtPath:other error:NULL];
        puts("keychain access lists: ok");
    }
    return 0;
}
