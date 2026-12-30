// The access list of a private key: a program that is not on it, here a copy of this
// one with another digest, gets neither the key nor a signature, whichever way it asks,
// and nothing it puts in a query lets it past a password's list.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
#define K(c) ((__bridge NSString *)c)
#define D(d) ((__bridge CFDictionaryRef)(d))
#define A(a) ((__bridge CFArrayRef)(a))
typedef const void *Ref;
enum { REFUSED = -25308, NOT_FOUND = -25300, PEM = 0, WRAPPED = 5 };
struct parameters { uint32_t version, flags; const void *passphrase, *title, *prompt, *access; uint32_t usage, attributes; };
extern const CFStringRef kSecClass, kSecClassKey, kSecClassGenericPassword, kSecAttrApplicationTag, kSecAttrService, kSecAttrLabel, kSecAttrAccess, kSecValueRef,
    kSecValueData, kSecReturnData, kSecReturnRef, kSecReturnAttributes, kSecReturnPersistentRef, kSecValuePersistentRef, kSecAttrKeyType,
    kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits, kSecAttrIsPermanent, kSecPrivateKeyAttrs, kSecUseKeychain, kSecMatchLimit, kSecMatchLimitAll,
    kSecACLAuthorizationSign, kSecKeyAlgorithmRSASignatureDigestPKCS1v15SHA256;
int SecItemAdd(CFDictionaryRef, CFTypeRef *), SecItemCopyMatching(CFDictionaryRef, CFTypeRef *);
int SecItemUpdate(CFDictionaryRef, CFDictionaryRef), SecItemDelete(CFDictionaryRef);
int SecItemExport(Ref, uint32_t, uint32_t, const struct parameters *, CFDataRef *);
int SecTrustedApplicationCreateFromPath(const char *, Ref *), SecAccessCreate(CFStringRef, CFArrayRef, Ref *);
int SecACLCopyContents(Ref, CFArrayRef *, CFStringRef *, uint16_t *);
CFArrayRef SecAccessCopyMatchingACLList(Ref, CFTypeRef);
int SecKeychainItemCopyAccess(Ref, Ref *), SecKeychainItemSetAccess(Ref, Ref), SecKeychainSetUserInteractionAllowed(Boolean);
int SecKeychainCreate(const char *, uint32_t, const char *, Boolean, Ref, Ref *), SecKeychainDelete(Ref);
Ref SecKeyCreateRandomKey(CFDictionaryRef, CFErrorRef *), SecKeyCopyPublicKey(Ref);
CFDataRef SecKeyCopyExternalRepresentation(Ref, CFErrorRef *), SecKeyCreateSignature(Ref, CFStringRef, CFDataRef, CFErrorRef *);
Boolean SecKeyVerifySignature(Ref, CFStringRef, CFDataRef, CFDataRef, CFErrorRef *);

static NSDictionary *key(NSString *tag, NSDictionary *more) {
    NSMutableDictionary *all = [@{K(kSecClass) : K(kSecClassKey), K(kSecAttrApplicationTag) : [tag dataUsingEncoding:NSUTF8StringEncoding]} mutableCopy];
    [all addEntriesFromDictionary:more];
    return all;
}
static Ref found(NSDictionary *query) {
    CFTypeRef one = NULL;
    CHECK(!SecItemCopyMatching(D(query), &one) && one);
    return one;
}
/* What export, data and signing come to: all of them, or none. */
static void uses(Ref k, int expected) {
    CFErrorRef error = NULL;
    CFDataRef data = SecKeyCopyExternalRepresentation(k, &error);
    CHECK(!data == !!expected && (error ? CFErrorGetCode(error) : 0) == expected);
    CHECK(SecItemExport(k, 0, PEM, NULL, &data) == expected && !data == !!expected);
    struct parameters secret = {.passphrase = CFSTR("secret")};
    CHECK(SecItemExport(k, WRAPPED, PEM, &secret, &data) == expected && !data == !!expected);
    uint8_t digest[32] = {1, 2, 3};
    NSData *text = [NSData dataWithBytes:digest length:sizeof digest];
    error = NULL;
    data = SecKeyCreateSignature(k, kSecKeyAlgorithmRSASignatureDigestPKCS1v15SHA256, (__bridge CFDataRef)text, &error);
    CHECK(!data == !!expected && (error ? CFErrorGetCode(error) : 0) == expected);
    Ref public = SecKeyCopyPublicKey(k);
    CHECK(public && SecKeyCopyExternalRepresentation(public, NULL));
    CHECK(expected || SecKeyVerifySignature(public, kSecKeyAlgorithmRSASignatureDigestPKCS1v15SHA256, (__bridge CFDataRef)text, data, NULL));
}
static NSUInteger trusted(Ref item) {
    Ref access;
    CFArrayRef list;
    CHECK(!SecKeychainItemCopyAccess(item, &access));
    NSArray *entries = (__bridge_transfer NSArray *)SecAccessCopyMatchingACLList(access, kSecACLAuthorizationSign);
    CHECK(entries.count == 1 && !SecACLCopyContents((__bridge Ref)entries[0], &list, NULL, NULL));
    return list ? CFArrayGetCount(list) : NSNotFound;
}

/* The program that is not on the lists. */
static int stranger(void) {
    CFTypeRef out = NULL;
    Ref mine, open, nobody;
    CHECK(!SecAccessCreate(CFSTR("Mine now"), NULL, &open));
    NSDictionary *data = @{K(kSecReturnData) : @YES};
    CHECK(SecItemCopyMatching(D(key(@"guarded", data)), &out) == REFUSED && !out);
    CHECK(SecItemCopyMatching(D(key(@"guarded", (@{K(kSecReturnData) : @YES, @"u_Inside" : @YES}))), &out) == REFUSED && !out);
    NSData *name = (__bridge NSData *)found(key(@"guarded", @{K(kSecReturnPersistentRef) : @YES}));
    CHECK(SecItemCopyMatching(D((@{K(kSecValuePersistentRef) : name, K(kSecReturnData) : @YES})), &out) == REFUSED && !out);
    NSDictionary *about = (__bridge NSDictionary *)found(key(@"guarded", @{K(kSecReturnAttributes) : @YES}));
    CHECK(about[K(kSecAttrAccess)] && !about[K(kSecValueData)]);
    mine = found(key(@"guarded", @{K(kSecReturnRef) : @YES}));
    CHECK(trusted(mine) == 1);
    uses(mine, REFUSED);

    /* nor by giving the key another list, or a place elsewhere */
    NSDictionary *change = @{K(kSecAttrAccess) : (__bridge id)open};
    CHECK(SecItemUpdate(D(key(@"guarded", @{})), D(change)) == REFUSED && SecKeychainItemSetAccess(mine, open) == REFUSED);
    NSDictionary *again = @{K(kSecValueRef) : (__bridge id)mine, K(kSecAttrAccess) : (__bridge id)open};
    CHECK(SecItemAdd(D(again), NULL) == REFUSED);
    CHECK(SecItemAdd(D((@{K(kSecValueRef) : (__bridge id)mine, K(kSecReturnData) : @YES})), &out) == REFUSED && !out);
    CHECK(!SecKeychainCreate([NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString].fileSystemRepresentation, 1, "p", false, NULL, &nobody));
    CHECK(SecItemAdd(D((@{K(kSecValueRef) : (__bridge id)mine, K(kSecAttrAccess) : (__bridge id)open, K(kSecUseKeychain) : (__bridge id)nobody})), NULL) == REFUSED);
    CHECK(!SecItemAdd(D((@{K(kSecValueRef) : (__bridge id)mine, K(kSecUseKeychain) : (__bridge id)nobody})), NULL));
    CHECK(trusted(mine) == 1);
    uses(found(@{K(kSecClass) : K(kSecClassKey), K(kSecUseKeychain) : (__bridge id)nobody, K(kSecReturnRef) : @YES}), REFUSED);
    CHECK(!SecKeychainDelete(nobody));
    CHECK(!SecItemDelete(D(key(@"guarded", @{}))) && !SecItemAdd(D(@{K(kSecValueRef) : (__bridge id)mine}), NULL));
    uses(found(key(@"guarded", @{K(kSecReturnRef) : @YES})), REFUSED);

    /* the password, with what bitten's own search once said to itself */
    NSMutableDictionary *password = [@{K(kSecClass) : K(kSecClassGenericPassword), K(kSecAttrService) : @"key access", K(kSecReturnData) : @YES, @"u_Inside" : @YES} mutableCopy];
    CHECK(SecItemCopyMatching(D(password), &out) == REFUSED && !out);
    password[K(kSecReturnRef)] = @YES;
    CHECK(SecItemCopyMatching(D(password), &out) == REFUSED && !out);

    /* a key without a list is any program's */
    uses(found(key(@"open", @{K(kSecReturnRef) : @YES})), 0);
    CHECK([(__bridge NSData *)found(key(@"open", data)) length]);
    puts("stranger: ok");
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        CHECK(!SecKeychainSetUserInteractionAllowed(false));
        if (argc > 1) return stranger();
        Ref mine, everyone;
        CHECK(!SecAccessCreate(CFSTR("A key"), NULL, &mine));
        SecItemDelete(D(key(@"guarded", @{})));
        SecItemDelete(D(key(@"open", @{})));
        NSDictionary *password = @{K(kSecClass) : K(kSecClassGenericPassword), K(kSecAttrService) : @"key access"};
        SecItemDelete(D(password));

        NSDictionary *rsa = @{K(kSecAttrKeyType) : K(kSecAttrKeyTypeRSA), K(kSecAttrKeySizeInBits) : @2048};
        Ref k = SecKeyCreateRandomKey(D(rsa), NULL), open = SecKeyCreateRandomKey(D(rsa), NULL);
        CHECK(k && open);
        CHECK(!SecItemAdd(D(key(@"guarded", (@{K(kSecValueRef) : (__bridge id)k, K(kSecAttrAccess) : (__bridge id)mine}))), NULL));
        CHECK(!SecItemAdd(D(key(@"open", @{K(kSecValueRef) : (__bridge id)open})), NULL));
        NSMutableDictionary *kept = [password mutableCopy];
        kept[K(kSecValueData)] = [@"hunter2" dataUsingEncoding:NSUTF8StringEncoding];
        kept[K(kSecAttrAccess)] = (__bridge id)mine;
        CHECK(!SecItemAdd(D(kept), NULL));
        CHECK(SecItemAdd(D(key(@"bad", (@{K(kSecValueRef) : (__bridge id)open, K(kSecAttrAccess) : @"text"}))), NULL) == -50);

        /* the program that is on the list */
        Ref again = found(key(@"guarded", @{K(kSecReturnRef) : @YES}));
        CHECK(trusted(again) == 1 && trusted(open) == NSNotFound);
        uses(again, 0);
        CHECK([(__bridge NSData *)found(key(@"guarded", @{K(kSecReturnData) : @YES})) length]);

        /* another program */
        NSString *program = NSProcessInfo.processInfo.arguments[0], *copy = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        CHECK([NSFileManager.defaultManager copyItemAtPath:program toPath:copy error:NULL]);
        NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:copy];
        [file seekToEndOfFile];
        [file writeData:[@"other" dataUsingEncoding:NSUTF8StringEncoding]];
        [file closeFile];
        NSTask *task = [NSTask new];
        task.launchPath = copy;
        task.arguments = @[ @"stranger" ];
        [task launch];
        [task waitUntilExit];
        [NSFileManager.defaultManager removeItemAtPath:copy error:NULL];
        CHECK(task.terminationReason == NSTaskTerminationReasonExit && task.terminationStatus == 0);

        /* a list for a key that had none, and one that is made with a list that trusts nobody */
        CHECK(!SecAccessCreate(CFSTR("Nobody"), A(@[]), &everyone));
        Ref theirs = found(key(@"open", @{K(kSecReturnRef) : @YES}));
        uses(theirs, 0);
        CHECK(!SecKeychainItemSetAccess(theirs, everyone) && trusted(theirs) == 0);
        uses(theirs, REFUSED);
        uses(found(key(@"open", @{K(kSecReturnRef) : @YES})), REFUSED);
        NSMutableDictionary *made = [rsa mutableCopy];
        made[K(kSecPrivateKeyAttrs)] = @{K(kSecAttrAccess) : (__bridge id)everyone};
        uses(SecKeyCreateRandomKey(D(made), NULL), REFUSED);

        CHECK(!SecItemDelete(D(key(@"guarded", @{}))) && !SecItemDelete(D(key(@"open", @{}))) && !SecItemDelete(D(password)));
        puts("key access lists: ok");
    }
    return 0;
}
