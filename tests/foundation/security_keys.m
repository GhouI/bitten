/* Keys, certificates, identities and the keychains they are found in, and
 * TLS between two ends of this program that show each other certificates. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, #x); return 1; } } while (0)
typedef const void *Ref;
#define CONSTANT(name) extern CFStringRef name
CONSTANT(kSecClass); CONSTANT(kSecClassIdentity); CONSTANT(kSecClassKey); CONSTANT(kSecClassCertificate); CONSTANT(kSecClassInternetPassword);
CONSTANT(kSecAttrKeyType); CONSTANT(kSecAttrKeyTypeRSA); CONSTANT(kSecAttrKeyTypeECSECPrimeRandom); CONSTANT(kSecAttrKeySizeInBits);
CONSTANT(kSecAttrKeyClass); CONSTANT(kSecAttrKeyClassPrivate); CONSTANT(kSecAttrKeyClassPublic); CONSTANT(kSecPrivateKeyAttrs);
CONSTANT(kSecAttrIsPermanent); CONSTANT(kSecAttrLabel); CONSTANT(kSecAttrApplicationTag); CONSTANT(kSecAttrApplicationLabel);
CONSTANT(kSecAttrTokenID); CONSTANT(kSecAttrTokenIDSecureEnclave); CONSTANT(kSecAttrPublicKeyHash); CONSTANT(kSecAttrSubject);
CONSTANT(kSecReturnRef); CONSTANT(kSecReturnData); CONSTANT(kSecReturnAttributes); CONSTANT(kSecMatchLimit); CONSTANT(kSecMatchLimitAll);
CONSTANT(kSecMatchTrustedOnly); CONSTANT(kSecMatchSearchList); CONSTANT(kSecValueRef); CONSTANT(kSecValueData); CONSTANT(kSecAttrServer);
CONSTANT(kSecAttrAccount); CONSTANT(kSecAttrPort); CONSTANT(kSecAttrProtocol); CONSTANT(kSecPolicyClient); CONSTANT(kSecPolicyOid);
CONSTANT(kSecImportExportPassphrase); CONSTANT(kSecImportExportKeychain); CONSTANT(kSecImportToMemoryOnly);
CONSTANT(kSecImportItemIdentity); CONSTANT(kSecImportItemCertChain); CONSTANT(kSecImportItemTrust); CONSTANT(kSecImportItemLabel);
CONSTANT(kSecKeyAlgorithmECDSASignatureMessageX962SHA256); CONSTANT(kSecKeyAlgorithmECDSASignatureDigestX962SHA256);
CONSTANT(kSecKeyAlgorithmRSASignatureDigestPKCS1v15SHA256); CONSTANT(kSecKeyAlgorithmRSASignatureDigestPSSSHA256); CONSTANT(kSecKeyAlgorithmRSASignatureRaw);
#define K(name) ((__bridge NSString *)name)
#define D(x) ((__bridge CFDictionaryRef)(x))
Ref SecKeyCreateRandomKey(CFDictionaryRef, CFErrorRef *), SecKeyCreateWithData(CFDataRef, CFDictionaryRef, CFErrorRef *), SecKeyCopyPublicKey(Ref);
CFDataRef SecKeyCopyExternalRepresentation(Ref, CFErrorRef *), SecKeyCreateSignature(Ref, CFStringRef, CFDataRef, CFErrorRef *);
CFDictionaryRef SecKeyCopyAttributes(Ref);
Boolean SecKeyIsAlgorithmSupported(Ref, long, CFStringRef), SecKeyVerifySignature(Ref, CFStringRef, CFDataRef, CFDataRef, CFErrorRef *);
size_t SecKeyGetBlockSize(Ref);
CFTypeID SecKeyGetTypeID(void), SecIdentityGetTypeID(void), SecCertificateGetTypeID(void);
Ref SecCertificateCreateWithData(Ref, CFDataRef), SecIdentityCreate(Ref, Ref, Ref);
CFDataRef SecCertificateCopyData(Ref), SecCertificateCopyNormalizedIssuerSequence(Ref);
struct cssm { size_t length; const uint8_t *data; };
extern const struct cssm CSSMOID_APPLE_X509_BASIC;
int SecCertificateGetData(Ref, struct cssm *), SecCertificateCopyPublicKey(Ref, Ref *);
int SecIdentityCopyCertificate(Ref, Ref *), SecIdentityCopyPrivateKey(Ref, Ref *), SecIdentityCreateWithCertificate(Ref, Ref, Ref *);
int SecPKCS12Import(CFDataRef, CFDictionaryRef, CFArrayRef *);
struct parameters { uint32_t version, flags; Ref passphrase, title, prompt, access, usage, attributes; };
int SecItemImport(CFDataRef, CFStringRef, int *, int *, uint32_t, const struct parameters *, Ref, CFArrayRef *);
int SecItemExport(Ref, int, uint32_t, const struct parameters *, CFDataRef *);
int SecItemAdd(CFDictionaryRef, CFTypeRef *), SecItemCopyMatching(CFDictionaryRef, CFTypeRef *), SecItemDelete(CFDictionaryRef);
struct attribute { uint32_t tag, length; const void *data; };
struct attributes { uint32_t count; struct attribute *list; };
int SecKeychainCreate(const char *, uint32_t, const char *, Boolean, Ref, Ref *), SecKeychainOpen(const char *, Ref *), SecKeychainDelete(Ref);
int SecKeychainCopyDefault(Ref *), SecKeychainSetSettings(Ref, const void *), SecKeychainGetStatus(Ref, uint32_t *);
int SecKeychainSearchCreateFromAttributes(Ref, uint32_t, const struct attributes *, Ref *), SecKeychainSearchCopyNext(Ref, Ref *);
int SecIdentitySearchCreate(Ref, uint32_t, Ref *), SecIdentitySearchCopyNext(Ref, Ref *);
int SecPolicySearchCreate(int, const struct cssm *, Ref, Ref *), SecPolicySearchCopyNext(Ref, Ref *);
CFDictionaryRef SecPolicyCopyProperties(Ref);
Ref SecPolicyCreateSSL(Boolean, CFStringRef);
int SecKeychainItemModifyContent(Ref, const struct attributes *, uint32_t, const void *), SecKeychainItemDelete(Ref);
int SecKeychainItemCopyContent(Ref, uint32_t *, struct attributes *, uint32_t *, void **), SecKeychainItemFreeContent(struct attributes *, void *);
int SecKeychainFindInternetPassword(Ref, uint32_t, const char *, uint32_t, const char *, uint32_t, const char *, uint32_t, const char *, uint16_t,
                                    uint32_t, uint32_t, uint32_t *, void **, Ref *);
int SecTrustCreateWithCertificates(Ref, Ref, Ref *);
Ref SecTrustCopyPublicKey(Ref);
int AuthorizationCreate(Ref, Ref, uint32_t, Ref *), AuthorizationExecuteWithPrivileges(Ref, const char *, uint32_t, char *const *, void **);

/* CN=client.test, O=" Bitten  tests ", C=GB, for the P-256 key with it, made
 * for this test; the passphrase is "secret", under the ciphers of old files. */
static const char bundle[] =
    "MIID4wIBAzCCA6kGCSqGSIb3DQEHAaCCA5oEggOWMIIDkjCCAmcGCSqGSIb3DQEHBqCCAlgwggJUAgEAMIICTQYJKoZIhvcNAQcBMBwGCiqGSI"
    "b3DQEMAQYwDgQITVY4EHXbvo8CAggAgIICIMaWxeTxS1fY7urtznKWZi7hvsGuU8qlug1vaktizaMBvT+7jnBEHIXb60miGmaGBv+8hpMG0YTy"
    "ZYnBgw6nwp/m895lIaM7iZ5m1td5hu15yfvFM8nYfRKH4fTDGI0itWxHRqoA+TIjIgxgFR2akfM8EwTV8T7PDI3Y6LS4vJHHHQCimSn0/PV6Au"
    "z44hLfWms4B+h/yWSA6W6IqL375Cc20hgxuJoSI+wDUWnZc1lfFs5dS9j7TlyVeyxuTINZo0afWlgh62o6j1iMcYbca7DRJCJD4qtyDZovhzG5"
    "TjbPblD3ahxsTc5UwnK0GbKVxtslgTOmkV3eSOKi6lRdqu0OXbeV5XEG1ABe87HHInXeZ8YUEv4n2vNSsTzLWLW/ZBfmHULvfgl9FcAjGi0K52"
    "xgTSsIA+2XOiasZ6ULHDSWmHLWh0/FeuazNmgLuCHQ3C4m8lJh75BuChjnVnmRSkBqg9rez+rhB8KKyIK+iTRv3w9C7buU2dpHAt+QBO1k94Pp"
    "R3m1EPZ2Gv2+J95gNpP7vjmmRHjGTuc+Ys+7B5Hch79726vegj7uMDPCIgc6gtFshsOuKtsetn+ahWswv7xzipQ7K7TODGHSt+1eS4bmPPaO3g"
    "8lmx7hAuDW9K4nfE8G+iklqz5GJCzZrzSE54K/N9qNC1fjIWt6RfbDdaEZq2S6HOHR7rgessxsa2zKH6Dvq1lFVcEyUoyGW4BIxUkwggEjBgkq"
    "hkiG9w0BBwGgggEUBIIBEDCCAQwwggEIBgsqhkiG9w0BDAoBAqCBtDCBsTAcBgoqhkiG9w0BDAEDMA4ECK4mZxyignC5AgIIAASBkP347aEtoa"
    "A+3le4vSg1ngQNRS/IQd/FWawkeaVSGCoUADqZR+pO+WMj54RTIMWALgEXUAFSSqnUqlyJ/N4FyLibvjqUsPOXSsfdatMWmFJXVcdzTda4I+fE"
    "uUmHsq9ULqfOzlN2ousIt9djQfR1DgZyW8KCia1pMn+M+P6TM0BMDM0GwK6qCTfjR0KEtc9fJjFCMBsGCSqGSIb3DQEJFDEOHgwAQwBsAGkAZQ"
    "BuAHQwIwYJKoZIhvcNAQkVMRYEFGDkfb+cGNUpbBl19EDE7nImekI9MDEwITAJBgUrDgMCGgUABBTYnkjgE+FOWEf45vmLz5vzUuDWBgQI12qv"
    "zh7k44oCAggA";

/* ---- TLS over two buffers ---- */

typedef int (*io)(Ref, void *, size_t *);
Ref SSLCreateContext(Ref, int, int);
int SSLSetIOFuncs(Ref, io, io), SSLSetConnection(Ref, Ref), SSLHandshake(Ref), SSLRead(Ref, void *, size_t, size_t *), SSLWrite(Ref, const void *, size_t, size_t *);
int SSLSetCertificate(Ref, CFArrayRef), SSLSetClientSideAuthenticate(Ref, int), SSLSetPeerDomainName(Ref, const char *, size_t), SSLCopyPeerCertificates(Ref, CFArrayRef *);
int SSLSetAllowsAnyRoot(Ref, Boolean), SSLSetAllowsExpiredCerts(Ref, Boolean), SSLSetAllowsExpiredRoots(Ref, Boolean), SSLSetSessionTicketsEnabled(Ref, Boolean);
int SSLSetProtocolVersionEnabled(Ref, int, Boolean), SSLGetNegotiatedProtocolVersion(Ref, int *), SSLSetSessionOption(Ref, int, Boolean);
int SSLSetDiffieHellmanParams(Ref, const void *, size_t);
struct pipe { char bytes[1 << 16]; size_t from, to; };
struct end { struct pipe *in, *out; };
static int take(Ref connection, void *data, size_t *length) {
    struct pipe *p = ((const struct end *)connection)->in;
    size_t have = p->to - p->from, n = *length < have ? *length : have, asked = *length;
    memcpy(data, p->bytes + p->from, n);
    p->from += n;
    *length = n;
    return n == asked ? 0 : -9803;
}
static int put(Ref connection, void *data, size_t *length) {
    struct pipe *p = ((const struct end *)connection)->out;
    memcpy(p->bytes + p->to, data, *length);
    p->to += *length;
    return 0;
}
/* Shakes hands until both ends have an answer that is not "wait". */
static void shake(Ref client, Ref server, int *c, int *s) {
    *c = *s = -9803;
    for (int i = 0; i < 20 && (*c == -9803 || *s == -9803); i++) {
        if (*c == -9803) *c = SSLHandshake(client);
        if (*s == -9803) *s = SSLHandshake(server);
    }
}
static int tls(Ref identity, bool lenient, bool with_certificate, int want_client, int want_server) {
    struct pipe *pipes = calloc(2, sizeof *pipes);
    struct end ends[] = {{&pipes[0], &pipes[1]}, {&pipes[1], &pipes[0]}};
    Ref client = SSLCreateContext(NULL, 1, 0), server = SSLCreateContext(NULL, 0, 0), both[] = {client, server};
    NSArray *own = @[(__bridge id)identity];
    CHECK(client && server);
    for (int i = 0; i < 2; i++) CHECK(!SSLSetIOFuncs(both[i], take, put) && !SSLSetConnection(both[i], &ends[i]) && !SSLSetSessionTicketsEnabled(both[i], false));
    CHECK(!SSLSetCertificate(server, (__bridge CFArrayRef)own) && !SSLSetClientSideAuthenticate(server, 1) && SSLSetClientSideAuthenticate(client, 1) == -50);
    if (with_certificate) CHECK(!SSLSetCertificate(client, (__bridge CFArrayRef)own));
    CHECK(!SSLSetPeerDomainName(client, "client.test", 11) && !SSLSetAllowsAnyRoot(client, lenient));
    CHECK(!SSLSetAllowsExpiredCerts(client, true) && !SSLSetAllowsExpiredRoots(client, false));
    CHECK(!SSLSetSessionOption(server, 2, true)); /* the server looks at the client's certificate itself */
    /* Only TLS 1.2. */
    CHECK(!SSLSetProtocolVersionEnabled(client, 6, false) && !SSLSetProtocolVersionEnabled(client, 8, true) && SSLSetProtocolVersionEnabled(client, 2, true) == -50);
    CHECK(SSLSetDiffieHellmanParams(server, "junk", 4) == -50);
    int c, s, version = 0;
    shake(client, server, &c, &s);
    if (c != want_client || s != want_server) { fprintf(stderr, "tls: client %d, server %d\n", c, s); return 1; }
    if (s == -9841) {
        CFArrayRef shown = NULL;
        CHECK(!SSLCopyPeerCertificates(server, &shown) && CFArrayGetCount(shown) == 1);
        Ref certificate = NULL;
        SecIdentityCopyCertificate(identity, &certificate);
        CHECK(CFEqual(CFArrayGetValueAtIndex(shown, 0), certificate));
        CFRelease(certificate);
        CFRelease(shown);
        CHECK(!SSLHandshake(server) && !SSLGetNegotiatedProtocolVersion(client, &version) && version == 8);
        char back[6] = "";
        size_t n = 0;
        CHECK(!SSLWrite(client, "hello", 5, &n) && n == 5 && !SSLRead(server, back, 5, &n) && !strcmp(back, "hello"));
    }
    CFRelease(client);
    CFRelease(server);
    free(pipes);
    return 0;
}

/* ---- keys ---- */

static NSData *hex(const char *digits) {
    NSMutableData *data = [NSMutableData data];
    for (unsigned byte; sscanf(digits, "%2x", &byte) == 1; digits += 2) [data appendBytes:&(uint8_t){(uint8_t)byte} length:1];
    return data;
}
static int keys(void) {
    CFErrorRef error = NULL;
    /* RFC 6979's P-256 key, whose public half is published with it. */
    NSData *whole = hex("0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29fb67903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299"
                        "c9afa9d845ba75166b5c215767b1d6934e50c3db36e89b127b8a622b120f6721"),
           *signature = hex("3046022100efd48b2aacb6a8fd1140dd9cd45e81d69d2c877b56aaf991c34d0ea84eaf3716022100f7cb1c942d657c41d436c7a1b6e29f65f3e900dbb9aff4064dc4ab2f843acda8"),
           *message = [@"sample" dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *private = @{K(kSecAttrKeyType) : K(kSecAttrKeyTypeECSECPrimeRandom), K(kSecAttrKeyClass) : K(kSecAttrKeyClassPrivate)};
    Ref key = SecKeyCreateWithData((__bridge CFDataRef)whole, D(private), &error);
    CHECK(key && !error && CFGetTypeID(key) == SecKeyGetTypeID() && SecKeyGetBlockSize(key) == 32);
    CHECK([(__bridge_transfer NSData *)SecKeyCopyExternalRepresentation(key, NULL) isEqual:whole]);
    Ref public = SecKeyCopyPublicKey(key);
    CHECK([(__bridge_transfer NSData *)SecKeyCopyExternalRepresentation(public, NULL) isEqual:[whole subdataWithRange:NSMakeRange(0, 65)]]);
    CFStringRef ecdsa = kSecKeyAlgorithmECDSASignatureMessageX962SHA256;
    CHECK(SecKeyVerifySignature(public, ecdsa, (__bridge CFDataRef)message, (__bridge CFDataRef)signature, &error) && !error);
    CHECK(!SecKeyVerifySignature(public, ecdsa, (__bridge CFDataRef)whole, (__bridge CFDataRef)signature, &error) && CFErrorGetCode(error) == -67808);
    CFRelease(error);
    CHECK(SecKeyIsAlgorithmSupported(key, 0, ecdsa) && !SecKeyIsAlgorithmSupported(key, 1, ecdsa) && SecKeyIsAlgorithmSupported(public, 1, ecdsa));
    CHECK(!SecKeyIsAlgorithmSupported(key, 0, kSecKeyAlgorithmRSASignatureRaw) && !SecKeyIsAlgorithmSupported(key, 4, ecdsa));
    CHECK(!SecKeyCreateSignature(public, ecdsa, (__bridge CFDataRef)message, &error) && CFErrorGetCode(error) == -50);
    CFRelease(error);
    CFRelease(public);
    CFRelease(key);

    key = SecKeyCreateRandomKey(D((@{K(kSecAttrKeyType) : K(kSecAttrKeyTypeRSA), K(kSecAttrKeySizeInBits) : @2048,
                                     K(kSecPrivateKeyAttrs) : @{K(kSecAttrLabel) : @"mine"}})), &error);
    CHECK(key && !error && SecKeyGetBlockSize(key) == 256);
    public = SecKeyCopyPublicKey(key);
    NSDictionary *is = (__bridge_transfer NSDictionary *)SecKeyCopyAttributes(key), *half = (__bridge_transfer NSDictionary *)SecKeyCopyAttributes(public);
    CHECK([is[K(kSecAttrKeySizeInBits)] intValue] == 2048 && [is[K(kSecAttrLabel)] isEqual:@"mine"] && [is[K(kSecAttrKeyClass)] isEqual:K(kSecAttrKeyClassPrivate)]);
    CHECK([is[K(kSecAttrApplicationLabel)] length] == 20 && [is[K(kSecAttrApplicationLabel)] isEqual:half[K(kSecAttrApplicationLabel)]]);
    CHECK([half[K(kSecAttrKeyClass)] isEqual:K(kSecAttrKeyClassPublic)]);
    NSMutableData *digest = [NSMutableData dataWithLength:32];
    memset(digest.mutableBytes, 7, 32);
    CFStringRef both[] = {kSecKeyAlgorithmRSASignatureDigestPKCS1v15SHA256, kSecKeyAlgorithmRSASignatureDigestPSSSHA256, kSecKeyAlgorithmRSASignatureRaw};
    for (int i = 0; i < 3; i++) {
        CFDataRef made = SecKeyCreateSignature(key, both[i], (__bridge CFDataRef)digest, &error);
        CHECK(made && CFDataGetLength(made) == 256 && SecKeyVerifySignature(public, both[i], (__bridge CFDataRef)digest, made, NULL));
        CFRelease(made);
    }
    CHECK(!SecKeyCreateSignature(key, both[0], (__bridge CFDataRef)message, &error) && CFErrorGetCode(error) == -50); /* not a digest's length */
    CFRelease(error);
    CFRelease(public);
    CFRelease(key);
    CHECK(!SecKeyCreateRandomKey(D((@{K(kSecAttrKeyType) : K(kSecAttrKeyTypeECSECPrimeRandom), K(kSecAttrKeySizeInBits) : @256,
                                      K(kSecAttrTokenID) : K(kSecAttrTokenIDSecureEnclave)})), &error) && CFErrorGetCode(error) == -4);
    CFRelease(error);
    return 0;
}

/* ---- certificates and identities ---- */

static int files(Ref identity) {
    CFDataRef data = NULL;
    CFArrayRef items = NULL;
    int format = 0, type = 0;
    struct parameters with = {.passphrase = (__bridge CFStringRef)@"secret"}, wrong = {.passphrase = (__bridge CFStringRef)@"other"};
    CHECK(!SecItemExport(identity, 10, 0, NULL, &data));
    CHECK(!SecItemImport(data, NULL, &format, &type, 0, NULL, NULL, &items) && format == 10 && type == 5 && CFArrayGetCount(items) == 2);
    Ref certificate = NULL, key = NULL;
    SecIdentityCopyCertificate(identity, &certificate);
    SecIdentityCopyPrivateKey(identity, &key);
    CHECK(CFEqual(CFArrayGetValueAtIndex(items, 0), certificate) && CFEqual(CFArrayGetValueAtIndex(items, 1), key));
    CFRelease(items);
    CFRelease(data);
    CHECK(SecItemExport(key, 5, 1, NULL, &data) == -25260 && !SecItemExport(key, 5, 1, &with, &data)); /* PKCS#8 under a passphrase, as PEM */
    CHECK(!memcmp(CFDataGetBytePtr(data), "-----BEGIN ENCRYPTED PRIVATE KEY-----", 37));
    CHECK(SecItemImport(data, NULL, NULL, NULL, 0, NULL, NULL, &items) == -25260 && SecItemImport(data, NULL, NULL, NULL, 0, &wrong, NULL, &items) == -25293);
    CHECK(!SecItemImport(data, NULL, NULL, NULL, 0, &with, NULL, &items) && CFEqual(CFArrayGetValueAtIndex(items, 0), key));
    CFRelease(items);
    CFRelease(data);
    CHECK(!SecItemExport(identity, 12, 0, &with, &data));
    format = type = 0;
    CHECK(!SecItemImport(data, NULL, &format, &type, 0, &with, NULL, &items) && format == 12 && type == 5 && CFEqual(CFArrayGetValueAtIndex(items, 0), identity));
    CFRelease(items);
    CFRelease(data);
    CHECK(SecItemImport((__bridge CFDataRef)[@"nothing" dataUsingEncoding:NSUTF8StringEncoding], NULL, NULL, NULL, 0, NULL, NULL, &items) == -25257);
    CFRelease(certificate);
    CFRelease(key);
    return 0;
}
static long count(Ref where, bool identities) {
    Ref search = NULL, one = NULL;
    long n = 0;
    if (identities ? SecIdentitySearchCreate(where, 0, &search) : SecKeychainSearchCreateFromAttributes(where, 0x80001000, NULL, &search)) return -1;
    int status;
    while (!(status = identities ? SecIdentitySearchCopyNext(search, &one) : SecKeychainSearchCopyNext(search, &one))) {
        if (CFGetTypeID(one) != (identities ? SecIdentityGetTypeID() : SecCertificateGetTypeID())) return -2;
        n++;
        CFRelease(one);
    }
    CFRelease(search);
    return status == -25300 ? n : -3;
}
static int keychains(Ref identity, CFDataRef p12) {
    Ref certificate = NULL, key = NULL, own = NULL, login = NULL, found = NULL;
    SecIdentityCopyCertificate(identity, &certificate);
    SecIdentityCopyPrivateKey(identity, &key);
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"own.keychain"];
    uint32_t status = 0;
    CHECK(!SecKeychainOpen(path.fileSystemRepresentation, &own) && SecKeychainGetStatus(own, &status) == -25294);
    CFRelease(own);
    CHECK(!SecKeychainCreate(path.fileSystemRepresentation, 2, "pw", false, NULL, &own) && !SecKeychainGetStatus(own, &status) && status == 7);
    CHECK(SecKeychainCreate(path.fileSystemRepresentation, 2, "pw", false, NULL, NULL) == -25296 && !SecKeychainCopyDefault(&login) && !CFEqual(login, own));
    struct { uint32_t version; Boolean sleep, use; uint32_t interval; } settings = {1, true, false, 10};
    CHECK(!SecKeychainSetSettings(own, &settings) && (settings.version = 2) && SecKeychainSetSettings(own, &settings) == -25310);

    /* Into one of the program's own, and only there. */
    CFArrayRef items = NULL;
    NSDictionary *options = @{K(kSecImportExportPassphrase) : @"secret", K(kSecImportExportKeychain) : (__bridge id)own};
    CHECK(!SecPKCS12Import(p12, D(options), &items) && !SecPKCS12Import(p12, D(options), &items));
    CHECK(count(own, true) == 1 && count(own, false) == 1 && count(login, true) == 0 && count(NULL, true) == 1);
    CHECK(!SecIdentityCreateWithCertificate(own, certificate, &found) && CFEqual(found, identity));
    CFRelease(found);
    CHECK(SecIdentityCreateWithCertificate(login, certificate, &found) == -25300);
    CHECK(!SecKeychainDelete(own) && SecKeychainDelete(own) == -25294 && count(NULL, true) == 0 && SecKeychainDelete(NULL) == -25295);

    /* Into the store that SecItem calls share. */
    NSDictionary *all = @{K(kSecClass) : K(kSecClassCertificate), K(kSecReturnRef) : @YES, K(kSecReturnAttributes) : @YES, K(kSecMatchLimit) : K(kSecMatchLimitAll)};
    CFIndex before = SecItemCopyMatching(D(all), &found) ? 0 : CFArrayGetCount(found); /* those the machine's administrator added */
    CHECK(!SecItemAdd(D((@{K(kSecValueRef) : (__bridge id)identity})), NULL) && SecItemAdd(D((@{K(kSecValueRef) : (__bridge id)identity})), NULL) == -25299);
    CHECK(count(login, true) == 1 && !SecItemCopyMatching(D((@{K(kSecClass) : K(kSecClassIdentity), K(kSecReturnRef) : @YES})), &found) && CFEqual(found, identity));
    CFRelease(found);
    CHECK(!SecItemCopyMatching(D(all), &found) && CFArrayGetCount(found) == before + 1);
    NSDictionary *one = (__bridge id)CFArrayGetValueAtIndex(found, 0);
    CHECK([one[K(kSecAttrLabel)] isEqual:@"Client"] && [one[K(kSecAttrPublicKeyHash)] length] == 20 && CFEqual((__bridge CFTypeRef)one[K(kSecValueRef)], certificate));
    CFRelease(found);
    CHECK(SecItemCopyMatching(D((@{K(kSecClass) : K(kSecClassIdentity), K(kSecReturnRef) : @YES, K(kSecMatchTrustedOnly) : @YES})), &found) == -25300);

    /* A certificate is an item of the older calls too. */
    struct attribute label = {'labl', 7, "Renamed"}, wanted = {'labl', 0, NULL};
    CHECK(!SecKeychainItemModifyContent(certificate, &(struct attributes){1, &label}, 0, NULL));
    Ref search = NULL;
    CHECK(!SecKeychainSearchCreateFromAttributes(NULL, 0x80001000, &(struct attributes){1, &label}, &search) && !SecKeychainSearchCopyNext(search, &found));
    uint32_t class = 0, length = 0;
    void *bytes = NULL;
    struct attributes list = {1, &wanted};
    CHECK(!SecKeychainItemCopyContent(found, &class, &list, &length, &bytes) && class == 0x80001000 && wanted.length == 7 && !memcmp(wanted.data, "Renamed", 7));
    struct cssm der;
    CHECK(!SecCertificateGetData(found, &der) && der.length == length && !memcmp(der.data, bytes, length));
    SecKeychainItemFreeContent(&list, bytes);
    CHECK(!SecKeychainItemDelete(found) && SecKeychainItemDelete(found) == -25300 && count(NULL, true) == 0);
    CFRelease(found);
    CFRelease(search);
    CHECK(!SecItemCopyMatching(D((@{K(kSecClass) : K(kSecClassKey), K(kSecReturnRef) : @YES})), &found) && CFEqual(found, key) && !SecKeychainItemDelete(found));
    CFRelease(found);

    /* A password that SecItemAdd stored, by the older call. */
    CHECK(!SecItemAdd(D((@{K(kSecClass) : K(kSecClassInternetPassword), K(kSecAttrServer) : @"proxy.test", K(kSecAttrAccount) : @"me", K(kSecAttrPort) : @8080,
                           K(kSecAttrProtocol) : @"htpx", K(kSecValueData) : [@"word" dataUsingEncoding:NSUTF8StringEncoding]})), NULL));
    CHECK(!SecKeychainFindInternetPassword(NULL, 10, "proxy.test", 0, NULL, 0, NULL, 0, NULL, 8080, 'htpx', 0, &length, &bytes, &found) && length == 4 && !memcmp(bytes, "word", 4));
    SecKeychainItemFreeContent(NULL, bytes);
    CHECK(SecKeychainFindInternetPassword(NULL, 10, "proxy.test", 0, NULL, 0, NULL, 0, NULL, 80, 0, 0, &length, &bytes, NULL) == -25300);
    CHECK(!SecKeychainItemModifyContent(found, NULL, 5, "newer"));
    CFTypeRef data = NULL;
    CHECK(!SecItemCopyMatching(D((@{K(kSecClass) : K(kSecClassInternetPassword), K(kSecReturnData) : @YES})), &data) && CFDataGetLength(data) == 5);
    CHECK(!SecKeychainItemDelete(found) && SecItemCopyMatching(D((@{K(kSecClass) : K(kSecClassInternetPassword)})), NULL) == -25300);
    CFRelease(data);
    CFRelease(found);
    CFRelease(certificate);
    CFRelease(key);
    return 0;
}

int main(void) {
    @autoreleasepool {
        char home[] = "/tmp/bitten-keys-XXXXXX";
        CHECK(mkdtemp(home));
        setenv("HOME", home, 1);
        setenv("CFFIXED_USER_HOME", home, 1);
        if (keys()) return 1;
        NSData *p12 = [[NSData alloc] initWithBase64EncodedString:@(bundle) options:0];
        CFArrayRef items = NULL;
        NSDictionary *memory = @{K(kSecImportExportPassphrase) : @"secret", K(kSecImportToMemoryOnly) : @YES};
        CHECK(SecPKCS12Import((__bridge CFDataRef)p12, D(@{K(kSecImportExportPassphrase) : @"no"}), &items) == -25293 && !items);
        CHECK(!SecPKCS12Import((__bridge CFDataRef)p12, D(memory), &items) && CFArrayGetCount(items) == 1);
        NSDictionary *item = (__bridge id)CFArrayGetValueAtIndex(items, 0);
        Ref identity = (__bridge Ref)item[K(kSecImportItemIdentity)], certificate = NULL, key = NULL, trust = NULL, same = NULL;
        CHECK(identity && [item[K(kSecImportItemLabel)] isEqual:@"Client"] && [item[K(kSecImportItemCertChain)] count] == 1 && item[K(kSecImportItemTrust)]);
        CHECK(count(NULL, true) == 0);
        CHECK(!SecIdentityCopyCertificate(identity, &certificate) && !SecIdentityCopyPrivateKey(identity, &key));
        CHECK((same = SecIdentityCreate(NULL, certificate, key)) && CFEqual(same, identity));
        CFRelease(same);
        Ref public = SecKeyCopyPublicKey(key);
        CHECK(!SecTrustCreateWithCertificates(certificate, NULL, &trust) && (same = SecTrustCopyPublicKey(trust)) && CFEqual(same, public));
        CFRelease(same);
        NSData *issuer = (__bridge_transfer NSData *)SecCertificateCopyNormalizedIssuerSequence(certificate);
        CHECK([issuer isEqual:hex("303a310b300906035504061302474231153013060355040a130c42495454454e205445535453311430120603550403130b434c49454e542e54455354")]);
        if (files(identity) || keychains(identity, (__bridge CFDataRef)p12)) return 1;
        if (tls(identity, true, true, 0, -9841) || tls(identity, false, true, -9813, -9831) || tls(identity, true, false, -9824, -9800)) return 1;

        /* Policies, by their object identifiers. */
        Ref search = NULL, policy = NULL;
        CHECK(!SecPolicySearchCreate(3, &CSSMOID_APPLE_X509_BASIC, NULL, &search) && !SecPolicySearchCopyNext(search, &policy) && SecPolicySearchCopyNext(search, &same) == -25241);
        CHECK([((__bridge_transfer NSDictionary *)SecPolicyCopyProperties(policy))[K(kSecPolicyOid)] isEqual:@"1.2.840.113635.100.1.2"]);
        policy = SecPolicyCreateSSL(false, (__bridge CFStringRef)@"x");
        CHECK([((__bridge_transfer NSDictionary *)SecPolicyCopyProperties(policy))[K(kSecPolicyClient)] isEqual:@YES]);

        Ref authorization = NULL;
        void *pipe = &pipe;
        CHECK(!AuthorizationCreate(NULL, NULL, 0, &authorization));
        CHECK(AuthorizationExecuteWithPrivileges(authorization, "/usr/bin/true", 0, (char *const[]){NULL}, &pipe) == -60005 && !pipe);
        [[NSFileManager defaultManager] removeItemAtPath:@(home) error:NULL];
        puts("security keys: ok");
    }
    return 0;
}
