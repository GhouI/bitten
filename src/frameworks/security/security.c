#include <stdbool.h>
#include <string.h>

#include "revocation.h"
#include "store.h"

#define SECURITY_CONSTANTS(X) \
    X(kSecClass, "class") \
    X(kSecClassIdentity, "idnt") \
    X(kSecClassGenericPassword, "genp") \
    X(kSecClassInternetPassword, "inet") \
    X(kSecClassCertificate, "cert") \
    X(kSecClassKey, "keys") \
    X(kSecAttrAccessControl, "accc") \
    X(kSecAttrApplicationLabel, "klbl") \
    X(kSecAttrCanSign, "sign") \
    X(kSecAttrCanEncrypt, "encr") \
    X(kSecAttrCanDecrypt, "decr") \
    X(kSecAttrCanWrap, "wrap") \
    X(kSecAttrCanUnwrap, "unwp") \
    X(kSecAttrCreationDate, "cdat") \
    X(kSecAttrModificationDate, "mdat") \
    X(kSecAttrDescription, "desc") \
    X(kSecAttrComment, "icmt") \
    X(kSecAttrGeneric, "gena") \
    X(kSecAttrServer, "srvr") \
    X(kSecAttrPath, "path") \
    X(kSecAttrPort, "port") \
    X(kSecAttrProtocol, "ptcl") \
    X(kSecAttrAuthenticationType, "atyp") \
    X(kSecAttrSecurityDomain, "sdmn") \
    X(kSecAttrIsPermanent, "perm") \
    X(kSecAttrKeySizeInBits, "bsiz") \
    X(kSecAttrKeyType, "type") \
    X(kSecAttrKeyTypeRSA, "42") \
    X(kSecAttrKeyTypeEC, "73") \
    X(kSecAttrKeyTypeECSECPrimeRandom, "73") \
    X(kSecAttrKeyClass, "kcls") \
    X(kSecAttrKeyClassPublic, "0") \
    X(kSecAttrKeyClassPrivate, "1") \
    X(kSecAttrSynchronizable, "sync") \
    X(kSecAttrSynchronizableAny, "syna") \
    X(kSecAttrTokenID, "tkid") \
    X(kSecAttrTokenIDSecureEnclave, "com.apple.setoken") \
    X(kSecGuestAttributeAudit, "audit") \
    X(kSecGuestAttributeDynamicCode, "dynamicCode") \
    X(kSecGuestAttributeDynamicCodeInfoPlist, "dynamicCodeInfoPlist") \
    X(kSecGuestAttributePid, "pid") \
    X(kSecKeyAlgorithmECDSASignatureDigestX962SHA1, "algid:sign:ECDSA:digest-X962:SHA1") \
    X(kSecKeyAlgorithmECDSASignatureMessageX962SHA256, "algid:sign:ECDSA:message-X962:SHA256") \
    X(kSecKeyAlgorithmRSASignatureDigestPKCS1v15SHA1, "algid:sign:RSA:digest-PKCS1v15:SHA1") \
    X(kSecKeyAlgorithmRSASignatureRaw, "algid:sign:RSA:raw") \
    X(kSecMatchSearchList, "m_SearchList") \
    X(kSecMatchCaseInsensitive, "m_CaseInsensitive") \
    X(kSecPolicyAppleSSL, "1.2.840.113635.100.1.3") \
    X(kSecPolicyAppleX509Basic, "1.2.840.113635.100.1.2") \
    X(kSecPolicyAppleRevocation, "1.2.840.113635.100.1.21") \
    X(kSecPolicyOid, "SecPolicyOid") \
    X(kSecPolicyRevocationFlags, "SecPolicyRevocationFlags") \
    X(kSecPolicyName, "SecPolicyName") \
    X(kSecPrivateKeyAttrs, "private") \
    X(kSecPublicKeyAttrs, "public") \
    X(kSecReturnPersistentRef, "r_PersistentRef") \
    X(kSecUseAuthenticationUI, "u_AuthUI") \
    X(kSecUseAuthenticationUIFail, "u_AuthUIF") \
    X(kSecUseAuthenticationUISkip, "u_AuthUIS") \
    X(kSecUseDataProtectionKeychain, "nleg") \
    X(kSecUseKeychain, "u_Keychain") \
    X(kSecValueRef, "v_Ref") \
    X(kSecValuePersistentRef, "v_PersistentRef") \
    X(kSecAttrSubject, "subj") \
    X(kSecAttrIssuer, "issr") \
    X(kSecAttrSerialNumber, "slnr") \
    X(kSecAttrSubjectKeyID, "skid") \
    X(kSecAttrPublicKeyHash, "pkhh") \
    X(kSecAttrEffectiveKeySize, "esiz") \
    X(kSecAttrCanDerive, "drve") \
    X(kSecAttrCanVerify, "vrfy") \
    X(kSecMatchPolicy, "m_Policy") \
    X(kSecMatchTrustedOnly, "m_TrustedOnly") \
    X(kSecUseAuthenticationContext, "u_AuthCtx") \
    X(kSecUseAuthenticationUIAllow, "u_AuthUIA") \
    X(kSecUseOperationPrompt, "u_OpPrompt") \
    X(kSecPolicyClient, "SecPolicyClient") \
    X(kSecImportExportKeychain, "keychain") \
    X(kSecImportToMemoryOnly, "memory") \
    X(kSecImportItemLabel, "label") \
    X(kSecImportItemKeyID, "keyid") \
    X(kSecImportItemTrust, "trust") \
    X(kSecImportItemCertChain, "chain") \
    X(kSecImportItemIdentity, "identity") \
    X(kSecAttrProtocolFTPProxy, "ftpx") \
    X(kSecAttrProtocolHTTPProxy, "htpx") \
    X(kSecAttrProtocolHTTPSProxy, "htsx") \
    X(kSecAttrAccount, "acct") \
    X(kSecAttrService, "svce") \
    X(kSecAttrLabel, "labl") \
    X(kSecAttrAccessGroup, "agrp") \
    X(kSecAttrApplicationTag, "atag") \
    X(kSecValueData, "v_Data") \
    X(kSecImportExportPassphrase, "passphrase") \
    X(kSecMatchItemList, "m_ItemList") \
    X(kSecMatchLimit, "m_Limit") \
    X(kSecMatchLimitAll, "m_LimitAll") \
    X(kSecMatchLimitOne, "m_LimitOne") \
    X(kSecReturnRef, "r_Ref") \
    X(kSecReturnData, "r_Data") \
    X(kSecReturnAttributes, "r_Attributes") \
    X(kSecKeyAlgorithmECDSASignatureDigestX962SHA256, "algid:sign:ECDSA:digest-X962:SHA256") \
    X(kSecKeyAlgorithmECDSASignatureDigestX962SHA384, "algid:sign:ECDSA:digest-X962:SHA384") \
    X(kSecKeyAlgorithmECDSASignatureDigestX962SHA512, "algid:sign:ECDSA:digest-X962:SHA512") \
    X(kSecKeyAlgorithmRSASignatureDigestPKCS1v15SHA256, "algid:sign:RSA:digest-PKCS1v15:SHA256") \
    X(kSecKeyAlgorithmRSASignatureDigestPKCS1v15SHA384, "algid:sign:RSA:digest-PKCS1v15:SHA384") \
    X(kSecKeyAlgorithmRSASignatureDigestPKCS1v15SHA512, "algid:sign:RSA:digest-PKCS1v15:SHA512") \
    X(kSecKeyAlgorithmRSASignatureDigestPSSSHA256, "algid:sign:RSA:digest-PSS:SHA256") \
    X(kSecKeyAlgorithmRSASignatureDigestPSSSHA384, "algid:sign:RSA:digest-PSS:SHA384") \
    X(kSecKeyAlgorithmRSASignatureDigestPSSSHA512, "algid:sign:RSA:digest-PSS:SHA512")

#define SEC_DECLARE(name, value) static const struct cf_string *d_##name; DX_EXPORT("_" #name, &d_##name);
SECURITY_CONSTANTS(SEC_DECLARE)
#undef SEC_DECLARE

__attribute__((constructor)) static void security_constants_init(void) {
#define SEC_INIT(name, value) d_##name = d___CFStringMakeConstantString(value);
    SECURITY_CONSTANTS(SEC_INIT)
#undef SEC_INIT
}

static void certificate_destroy(void *object) {
    struct sec_certificate *cert = object;
    d_CFRelease(cert->der);
    d_CFRelease(cert->label);
}
static Boolean certificate_equal(const void *left, const void *right) {
    const struct sec_certificate *a = left, *b = right;
    return d_CFEqual(a->der, b->der);
}
static CFHashCode certificate_hash(const void *object) {
    const struct sec_certificate *cert = object;
    return d_CFHash(cert->der);
}
static const struct cf_ops certificate_ops = {
    .destroy = certificate_destroy, .equal = certificate_equal, .hash = certificate_hash,
};
CF_TYPE_ID(SecCertificate, CF_SEC_CERTIFICATE);

static bool der_sequence(const uint8_t *bytes, size_t n) {
    if (n < 2 || bytes[0] != 0x30) return false;
    size_t len = bytes[1], header = 2;
    if (len & 0x80) {
        size_t count = len & 0x7f;
        if (!count || count > sizeof len || count > n - header || bytes[header] == 0) return false;
        len = 0;
        for (size_t i = 0; i < count; i++) len = (len << 8) | bytes[header++];
        if (len < 128) return false;
    }
    return len && len == n - header;
}

struct sec_certificate *d_SecCertificateCreateWithData(const void *allocator,
                                                              const struct cf_data *data) {
    if (d_CFGetTypeID(data) != CF_DATA) return NULL;
    const uint8_t *bytes = d_CFDataGetBytePtr(data);
    CFIndex size = d_CFDataGetLength(data);
    if (!der_sequence(bytes, size)) return NULL;
    struct sec_certificate *cert = cf_alloc(allocator, sizeof *cert, CF_SEC_CERTIFICATE, &certificate_ops);
    if (!cert) return NULL;
    cert->der = d_CFDataCreate(allocator, bytes, size);
    if (!cert->der) { d_CFRelease(cert); return NULL; }
    return cert;
}
DX_FN(SecCertificateCreateWithData);

static const struct cf_data *d_SecCertificateCopyData(const struct sec_certificate *cert) {
    return d_CFGetTypeID(cert) == CF_SEC_CERTIFICATE ? d_CFRetain(cert->der) : NULL;
}
DX_FN(SecCertificateCopyData);

static void policy_destroy(void *object) {
    struct sec_policy *policy = object;
    d_CFRelease(policy->hostname);
}
static Boolean policy_equal(const void *left, const void *right) {
    const struct sec_policy *a = left, *b = right;
    return a->server == b->server && a->basic == b->basic && a->revocation == b->revocation &&
           a->revocation_flags == b->revocation_flags && d_CFEqual(a->hostname, b->hostname);
}
static CFHashCode policy_hash(const void *object) {
    const struct sec_policy *policy = object;
    return d_CFHash(policy->hostname) ^ policy->server;
}
static const struct cf_ops policy_ops = {.destroy = policy_destroy, .equal = policy_equal, .hash = policy_hash};
CF_TYPE_ID(SecPolicy, CF_SEC_POLICY);

struct sec_policy *d_SecPolicyCreateSSL(Boolean server, const struct cf_string *hostname) {
    hostname = CF_STR(hostname);
    if (hostname && d_CFGetTypeID(hostname) != CF_STRING) return NULL;
    struct sec_policy *policy = cf_alloc(NULL, sizeof *policy, CF_SEC_POLICY, &policy_ops);
    if (!policy) return NULL;
    policy->server = !!server;
    if (hostname) {
        policy->hostname = d_CFStringCreateCopy(NULL, hostname);
        if (!policy->hostname) { d_CFRelease(policy); return NULL; }
    }
    return policy;
}
DX_FN(SecPolicyCreateSSL);
static struct sec_policy *d_SecPolicyCreateBasicX509(void) {
    struct sec_policy *policy = d_SecPolicyCreateSSL(true, NULL);
    if (policy) policy->basic = true;
    return policy;
}
DX_FN(SecPolicyCreateBasicX509);
static struct sec_policy *d_SecPolicyCreateRevocation(uint64_t flags) {
    if (!flags) return NULL;
    struct sec_policy *policy = d_SecPolicyCreateBasicX509();
    if (policy) {
        policy->revocation = true;
        policy->revocation_flags = flags;
    }
    return policy;
}
DX_FN(SecPolicyCreateRevocation);
/* The policies there are here, by identifier. */
static struct sec_policy *d_SecPolicyCreateWithProperties(const void *identifier, const struct cf_dict *properties) {
    if (!identifier) return NULL;
    if (d_CFEqual(identifier, d_kSecPolicyAppleSSL)) {
        const void *client = properties ? d_CFDictionaryGetValue(properties, d_kSecPolicyClient) : NULL;
        return d_SecPolicyCreateSSL(client != d_kCFBooleanTrue, properties ? d_CFDictionaryGetValue(properties, d_kSecPolicyName) : NULL);
    }
    if (d_CFEqual(identifier, d_kSecPolicyAppleX509Basic)) return d_SecPolicyCreateBasicX509();
    if (d_CFEqual(identifier, d_kSecPolicyAppleRevocation)) {
        const void *number = properties ? d_CFDictionaryGetValue(properties, d_kSecPolicyRevocationFlags) : NULL;
        int64_t flags = REVOCATION_ANY;
        if (number) d_CFNumberGetValue(number, 4 /* kCFNumberSInt64Type */, &flags);
        return d_SecPolicyCreateRevocation((uint64_t)flags);
    }
    return NULL;
}
DX_FN(SecPolicyCreateWithProperties);
static struct cf_dict *d_SecPolicyCopyProperties(const struct sec_policy *policy) {
    if (!policy) return NULL;
    struct cf_dict *properties = sec_dict();
    d_CFDictionarySetValue(properties, d_kSecPolicyOid, policy->revocation ? d_kSecPolicyAppleRevocation
                                                        : policy->basic    ? d_kSecPolicyAppleX509Basic
                                                                           : d_kSecPolicyAppleSSL);
    if (policy->revocation) {
        const void *flags = d_CFNumberCreate(NULL, 4 /* kCFNumberSInt64Type */, &policy->revocation_flags);
        d_CFDictionarySetValue(properties, d_kSecPolicyRevocationFlags, flags);
        d_CFRelease(flags);
    }
    if (policy->hostname) d_CFDictionarySetValue(properties, d_kSecPolicyName, policy->hostname);
    if (!policy->basic && !policy->server) d_CFDictionarySetValue(properties, d_kSecPolicyClient, d_kCFBooleanTrue);
    return properties;
}
DX_FN(SecPolicyCopyProperties);

/* Nobody has changed the trust of any certificate. */
enum { SEC_NO_TRUST_SETTINGS = -25263 };
static int32_t d_SecTrustSettingsCopyCertificates(uint32_t domain, struct cf_array **out) {
    if (out) *out = NULL;
    return SEC_NO_TRUST_SETTINGS;
}
DX_FN(SecTrustSettingsCopyCertificates);
static int32_t d_SecTrustSettingsCopyTrustSettings(const void *certificate, uint32_t domain, struct cf_array **out) {
    if (out) *out = NULL;
    return SEC_ITEM_NOT_FOUND;
}
DX_FN(SecTrustSettingsCopyTrustSettings);
/* The keychain changes only through this process's own calls. */
static int32_t d_SecKeychainAddCallback(void *callback, uint32_t events, void *context) { return 0; }
DX_FN(SecKeychainAddCallback);
static int32_t d_SecKeychainRemoveCallback(void *callback) { return 0; }
DX_FN(SecKeychainRemoveCallback);
static void *d_SecIdentityCopyPreferred(const void *name, const void *usage, const void *issuers) { return NULL; }
DX_FN(SecIdentityCopyPreferred);

void security_error(struct cf_error **out, CFIndex code, const char *message) {
    if (!out) return;
    const void *key = d_kCFErrorLocalizedDescriptionKey;
    const void *value = d___CFStringMakeConstantString(message);
    struct cf_dict *info = value ? d_CFDictionaryCreate(NULL, &key, &value, 1,
                    &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks) : NULL;
    *out = d_CFErrorCreate(NULL, d_kCFErrorDomainOSStatus, code, info);
    d_CFRelease(info);
}

static int32_t d_SecRequirementCopyString(const void *req, uint32_t flags, const struct cf_string **text) {
    (void)req; (void)flags;
    if (text) *text = d___CFStringMakeConstantString("");
    return 0;
}
DX_FN(SecRequirementCopyString);

static struct cf_string *d_SecCopyErrorMessageString(int32_t status, void *reserved) {
    const char *message;
    char unknown[48];
    switch (status) {
    case 0: message = "No error."; break;
    case SEC_UNIMPLEMENTED: message = "The operation is not implemented."; break;
    case SEC_PARAM: message = "An invalid parameter was passed."; break;
    case SEC_ALLOCATE: message = "Unable to allocate memory."; break;
    case SEC_ITEM_NOT_FOUND: message = "The item could not be found."; break;
    case SEC_NOT_TRUSTED: message = "The certificate was not trusted."; break;
    case INTERACTION_NOT_ALLOWED: message = "User interaction is not allowed."; break;
    case USER_CANCELED: message = "User canceled the operation."; break;
    case NOT_AVAILABLE: message = "No keychain is available. You may need to restart your computer."; break;
    case AUTHENTICATION_FAILED: message = "The user name or passphrase you entered is not correct."; break;
    case SEC_REVOKED: message = "The certificate was revoked."; break;
    case SEC_REVOCATION_INCOMPLETE: message = "An incomplete certificate revocation check occurred."; break;
    case DECODE_FAILED: message = "Unable to decode the provided data."; break;
    case -25299: message = "The specified item already exists in the keychain."; break;
    default:
        snprintf(unknown, sizeof unknown, "Security error %d.", status);
        message = unknown;
        break;
    }
    return d_CFStringCreateWithCString(NULL, message, CF_UTF8);
}
DX_FN(SecCopyErrorMessageString);

/* The one login session there is: it has a display and may have a terminal. */
static int32_t d_SessionGetInfo(uint32_t session, uint32_t *id, uint32_t *attributes) {
    if (id) *id = 100000;
    if (attributes) *attributes = 0x10 /* sessionHasGraphicAccess */ | 0x20 /* sessionHasTTY */;
    return 0;
}
DX_FN(SessionGetInfo);

/* There is one keychain, the user's: a choice between the user's, the
 * system's and the common ones changes nothing. */
static int32_t d_SecKeychainSetPreferenceDomain(int32_t domain) { return domain >= 0 && domain <= 3 ? 0 : -50 /* errSecParam */; }
DX_FN(SecKeychainSetPreferenceDomain);
static int32_t d_SecKeychainGetPreferenceDomain(int32_t *domain) {
    if (!domain) return -50;
    *domain = 0; /* kSecPreferencesDomainUser */
    return 0;
}
DX_FN(SecKeychainGetPreferenceDomain);
