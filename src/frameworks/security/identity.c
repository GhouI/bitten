/* SecIdentity, a certificate with its private key, and the older calls
 * that look through keychains one item at a time. */
#include <string.h>

#include "crypto.h"
#include "keychain.h"

/* ---- identities ---- */

static void identity_destroy(void *object) {
    struct sec_identity *i = object;
    d_CFRelease(i->certificate);
    d_CFRelease(i->key);
}
static Boolean identity_equal(const void *left, const void *right) {
    const struct sec_identity *a = left, *b = right;
    return d_CFEqual(a->certificate, b->certificate) && d_CFEqual(a->key, b->key);
}
static CFHashCode identity_hash(const void *object) { return d_CFHash(((const struct sec_identity *)object)->certificate); }
static const struct cf_ops identity_ops = {.destroy = identity_destroy, .equal = identity_equal, .hash = identity_hash};
CF_TYPE_ID(SecIdentity, CF_SEC_IDENTITY);

struct sec_identity *d_SecIdentityCreate(const void *allocator, struct sec_certificate *certificate, struct sec_key *key) {
    if (!sec_is(certificate, CF_SEC_CERTIFICATE) || !sec_is(key, CF_SEC_KEY)) return NULL;
    struct sec_identity *i = cf_alloc(allocator, sizeof *i, CF_SEC_IDENTITY, &identity_ops);
    if (!i) return NULL;
    i->certificate = (struct sec_certificate *)d_CFRetain(certificate);
    i->key = (struct sec_key *)d_CFRetain(key);
    return i;
}
DX_FN(SecIdentityCreate);
int32_t d_SecIdentityCopyCertificate(const struct sec_identity *identity, struct sec_certificate **out) {
    if (out) *out = NULL;
    if (!out || !sec_is(identity, CF_SEC_IDENTITY)) return SEC_PARAM;
    *out = (struct sec_certificate *)d_CFRetain(identity->certificate);
    return 0;
}
DX_FN(SecIdentityCopyCertificate);
static int32_t d_SecIdentityCopyPrivateKey(const struct sec_identity *identity, struct sec_key **out) {
    if (out) *out = NULL;
    if (!out || !sec_is(identity, CF_SEC_IDENTITY)) return SEC_PARAM;
    *out = (struct sec_key *)d_CFRetain(identity->key);
    return 0;
}
DX_FN(SecIdentityCopyPrivateKey);

static struct cf_array *objects(const char *class, const void *where) {
    struct cf_dict *query = sec_dict();
    sec_set(query, "class", d___CFStringMakeConstantString(class));
    sec_set(query, "r_Ref", d_kCFBooleanTrue);
    sec_set(query, "m_Limit", d___CFStringMakeConstantString("m_LimitAll"));
    sec_set(query, "m_SearchList", where);
    int32_t (*find)(const void *, const struct cf_array **) = dx_registry_lookup("_SecItemCopyMatching");
    const struct cf_array *found = NULL;
    find(query, &found);
    d_CFRelease(query);
    return found ? (struct cf_array *)found : d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
}
/* The certificate's private key is looked for; the certificate itself need
 * not be in a keychain. */
static int32_t d_SecIdentityCreateWithCertificate(const void *where, struct sec_certificate *certificate, struct sec_identity **out) {
    if (out) *out = NULL;
    if (!out || !sec_is(certificate, CF_SEC_CERTIFICATE)) return SEC_PARAM;
    struct sec_key *public = d_SecCertificateCopyKey(certificate);
    struct cf_array *keys = public ? objects("keys", where) : NULL;
    for (CFIndex i = 0; keys && !*out && i < d_CFArrayGetCount(keys); i++) {
        struct sec_key *key = (struct sec_key *)d_CFArrayGetValueAtIndex(keys, i);
        if (key->private && crypto_host()->EVP_PKEY_eq(key->pkey, public->pkey) == 1) *out = d_SecIdentityCreate(NULL, certificate, key);
    }
    d_CFRelease(keys);
    d_CFRelease(public);
    return *out ? 0 : SEC_ITEM_NOT_FOUND;
}
DX_FN(SecIdentityCreateWithCertificate);

/* ---- searches: what was there when they began, handed out in turn ---- */

struct search {
    struct cf_object base;
    struct cf_array *found;
    CFIndex next;
};
static void search_destroy(void *object) { d_CFRelease(((struct search *)object)->found); }
static const struct cf_ops search_ops = {.destroy = search_destroy};
CF_TYPE_ID(SecKeychainSearch, CF_SEC_KEYCHAIN_SEARCH);
CF_TYPE_ID(SecIdentitySearch, CF_SEC_IDENTITY_SEARCH);
CF_TYPE_ID(SecPolicySearch, CF_SEC_POLICY_SEARCH);
static int32_t begin(CFTypeID type, struct cf_array *found, struct search **out) {
    struct search *s = cf_alloc(NULL, sizeof *s, type, &search_ops);
    if (s) s->found = found;
    else d_CFRelease(found);
    *out = s;
    return s ? 0 : SEC_ALLOCATE;
}
static int32_t next(struct search *s, CFTypeID type, int32_t end, const void **out) {
    if (out) *out = NULL;
    if (!out || !sec_is(s, type)) return SEC_PARAM;
    if (s->next >= d_CFArrayGetCount(s->found)) return end;
    *out = d_CFRetain(d_CFArrayGetValueAtIndex(s->found, s->next++));
    return 0;
}

static int32_t d_SecKeychainSearchCreateFromAttributes(const void *where, uint32_t class, const struct attributes *wanted, struct search **out) {
    if (!out) return SEC_PARAM;
    if (class == CLASS_GENERIC || class == CLASS_INTERNET) return begin(CF_SEC_KEYCHAIN_SEARCH, sec_passwords(class, wanted), out);
    struct cf_dict *query = sec_attribute_query(class, wanted);
    sec_set(query, "m_SearchList", where);
    struct cf_array *items = sec_items(query, true), *found = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    for (CFIndex i = 0; i < d_CFArrayGetCount(items); i++) d_CFArrayAppendValue(found, sec_get(d_CFArrayGetValueAtIndex(items, i), "v_Ref"));
    d_CFRelease(items);
    d_CFRelease(query);
    return begin(CF_SEC_KEYCHAIN_SEARCH, found, out);
}
DX_FN(SecKeychainSearchCreateFromAttributes);
static int32_t d_SecKeychainSearchCopyNext(struct search *s, const void **item) { return next(s, CF_SEC_KEYCHAIN_SEARCH, SEC_ITEM_NOT_FOUND, item); }
DX_FN(SecKeychainSearchCopyNext);

/* `usage` is CSSM's set of uses; a private key here has them all. */
static int32_t d_SecIdentitySearchCreate(const void *where, uint32_t usage, struct search **out) {
    return out ? begin(CF_SEC_IDENTITY_SEARCH, objects("idnt", where), out) : SEC_PARAM;
}
DX_FN(SecIdentitySearchCreate);
static int32_t d_SecIdentitySearchCopyNext(struct search *s, const void **identity) { return next(s, CF_SEC_IDENTITY_SEARCH, SEC_ITEM_NOT_FOUND, identity); }
DX_FN(SecIdentitySearchCopyNext);

/* ---- policies by their object identifiers ---- */

struct cssm_data { size_t length; const uint8_t *data; };
#define APPLE_TRUST_POLICY 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x63, 0x64, 0x01 /* 1.2.840.113635.100.1 */
static const uint8_t basic_oid[] = {APPLE_TRUST_POLICY, 2}, ssl_oid[] = {APPLE_TRUST_POLICY, 3};
static const struct cssm_data d_CSSMOID_APPLE_X509_BASIC = {sizeof basic_oid, basic_oid}, d_CSSMOID_APPLE_TP_SSL = {sizeof ssl_oid, ssl_oid};
DX_EXPORT("_CSSMOID_APPLE_X509_BASIC", &d_CSSMOID_APPLE_X509_BASIC);
DX_EXPORT("_CSSMOID_APPLE_TP_SSL", &d_CSSMOID_APPLE_TP_SSL);

static bool asked(const struct cssm_data *oid, const struct cssm_data *policy) {
    return !oid || (oid->length == policy->length && !memcmp(oid->data, policy->data, oid->length));
}
static int32_t d_SecPolicySearchCreate(int certificate_type, const struct cssm_data *oid, const void *value, struct search **out) {
    enum { X509V3 = 3, POLICY_NOT_FOUND = -25241 };
    if (!out) return SEC_PARAM;
    *out = NULL;
    if (certificate_type != X509V3) return POLICY_NOT_FOUND;
    struct cf_array *found = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    const void *(*basic)(void) = dx_registry_lookup("_SecPolicyCreateBasicX509");
    const void *policies[] = {asked(oid, &d_CSSMOID_APPLE_X509_BASIC) ? basic() : NULL,
                              asked(oid, &d_CSSMOID_APPLE_TP_SSL) ? d_SecPolicyCreateSSL(true, NULL) : NULL};
    for (int i = 0; i < 2; i++) {
        if (policies[i]) d_CFArrayAppendValue(found, policies[i]);
        d_CFRelease(policies[i]);
    }
    return begin(CF_SEC_POLICY_SEARCH, found, out);
}
DX_FN(SecPolicySearchCreate);
static int32_t d_SecPolicySearchCopyNext(struct search *s, const void **policy) { return next(s, CF_SEC_POLICY_SEARCH, -25241 /* errSecPolicyNotFound */, policy); }
DX_FN(SecPolicySearchCopyNext);

/* ---- odds of the same age ---- */

/* CSSM's perror: "how: what went wrong" on standard error. */
static void d_cssmPerror(const char *how, int32_t error) {
    struct cf_string *(*describe)(int32_t, void *) = dx_registry_lookup("_SecCopyErrorMessageString");
    struct cf_string *text = describe(error, NULL);
    char message[256] = "";
    d_CFStringGetCString(text, message, sizeof message, CF_UTF8);
    d_CFRelease(text);
    if (how && *how) fprintf(stderr, "%s: %s\n", how, message);
    else fprintf(stderr, "%s\n", message);
}
DX_FN(cssmPerror);
/* The types of access lists' parts; keychains here have no access lists. */
CF_TYPE_ID(SecACL, CF_SEC_ACL);
CF_TYPE_ID(SecTrustedApplication, CF_SEC_TRUSTED_APPLICATION);
