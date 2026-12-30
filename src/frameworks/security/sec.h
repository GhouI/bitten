/* What the parts of Security share. */
#ifndef DX_SEC_H
#define DX_SEC_H

#include <stdbool.h>

#include "../corefoundation/cf.h"

enum {
    SEC_UNIMPLEMENTED = -4, SEC_PARAM = -50, SEC_ALLOCATE = -108,
    SEC_ITEM_NOT_FOUND = -25300, SEC_NOT_TRUSTED = -67843,
    SEC_HOST_MISMATCH = -67602, SEC_EXPIRED = -67818, SEC_NOT_YET_VALID = -67819,
    SEC_REVOKED = -67820, SEC_REVOCATION_INCOMPLETE = -67635,
};

struct sec_certificate {
    struct cf_object base;
    struct cf_data *der;
    struct cf_string *label; /* in the keychain it came from */
};
struct sec_policy {
    struct cf_object base;
    struct cf_string *hostname;
    Boolean server, basic; /* basic: X.509 rules only, no name check */
    Boolean revocation;    /* basic, and what revocation.h's flags ask */
    uint64_t revocation_flags;
};
struct sec_certificate *d_SecCertificateCreateWithData(const void *allocator, const struct cf_data *data);
enum { TRUST_USER, TRUST_ADMIN, TRUST_SYSTEM };
struct cf_array *sec_trusted_in(uint32_t domain); /* trust.c */
struct sec_policy *d_SecPolicyCreateSSL(Boolean server, const struct cf_string *hostname);
struct sec_key {
    struct cf_object base;
    void *pkey; /* OpenSSL's */
    bool private, permanent;
    struct cf_string *label;
    struct cf_data *tag;
    struct cf_data *access, *reference; /* the item's access list as it is kept, and its name in the store */
};
struct sec_identity {
    struct cf_object base;
    struct sec_certificate *certificate;
    struct sec_key *key;
};
/* key.c: takes over `pkey`; a key's representation, and SHA-1 of the public one. */
struct sec_key *sec_key_new(void *pkey, bool private);
struct sec_key *sec_key_with_data(const struct cf_data *data, int kind, bool private);
struct cf_data *sec_key_data(const struct sec_key *key);
struct cf_data *sec_key_hash(const void *pkey);
const struct cf_string *sec_key_type(const struct sec_key *key);
void *sec_certificate_x509(const struct sec_certificate *certificate);
struct sec_key *d_SecCertificateCopyKey(const struct sec_certificate *certificate);
struct cf_string *d_SecCertificateCopySubjectSummary(const struct sec_certificate *cert);
struct sec_identity *d_SecIdentityCreate(const void *allocator, struct sec_certificate *certificate, struct sec_key *key);
static inline bool sec_is(const void *object, CFTypeID type) { return object && d_CFGetTypeID(object) == type; }
static inline void sec_set(struct cf_dict *d, const char *key, const void *value) {
    if (value) d_CFDictionarySetValue(d, d___CFStringMakeConstantString(key), value);
}
static inline const void *sec_get(const struct cf_dict *d, const char *key) {
    return d ? d_CFDictionaryGetValue(d, d___CFStringMakeConstantString(key)) : NULL;
}
static inline bool sec_yes(const struct cf_dict *d, const char *key) { return sec_get(d, key) == d_kCFBooleanTrue; }
static inline struct cf_dict *sec_dict(void) {
    return d_CFDictionaryCreateMutable(NULL, 0, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
}

struct cf_date;
double d_CFDateGetAbsoluteTime(const struct cf_date *date);
void security_error(struct cf_error **out, CFIndex code, const char *message); /* security.c */

#endif
