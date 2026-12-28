/* SecTrust: whether a certificate chain is to be trusted, decided by the
 * host's OpenSSL with the machine's roots or the program's own anchors.
 * Whatever goes wrong on the way, the answer is no. */
#include <arpa/inet.h>
#include <dlfcn.h>
#include <pthread.h>
#include <string.h>

#include "sec.h"

enum { RESULT_INVALID = 0, RESULT_UNSPECIFIED = 4, RESULT_RECOVERABLE_FAILURE = 5 };

struct sec_trust {
    struct cf_object base;
    struct cf_array *chain, *policies;
    const void *verify_date;
    struct cf_array *anchors;
    bool anchors_only;
    bool evaluated;
    int32_t status;             /* of the evaluation */
    struct cf_array *evaluated_chain; /* up to the root, when it was found */
};
static void trust_changed(struct sec_trust *trust) {
    trust->evaluated = false;
    d_CFRelease(trust->evaluated_chain);
    trust->evaluated_chain = NULL;
}
static void trust_destroy(void *object) {
    struct sec_trust *trust = object;
    d_CFRelease(trust->chain);
    d_CFRelease(trust->policies);
    d_CFRelease(trust->verify_date);
    d_CFRelease(trust->anchors);
    d_CFRelease(trust->evaluated_chain);
}
static const struct cf_ops trust_ops = {.destroy = trust_destroy};
CF_TYPE_ID(SecTrust, CF_SEC_TRUST);
static bool is_trust(const void *object) { return object && d_CFGetTypeID(object) == CF_SEC_TRUST; }

static int32_t trust_array(const void *input, CFTypeID type, struct cf_array **out) {
    if (d_CFGetTypeID(input) == type) {
        *out = d_CFArrayCreate(NULL, &input, 1, &d_kCFTypeArrayCallBacks);
        return *out ? 0 : SEC_ALLOCATE;
    }
    if (d_CFGetTypeID(input) != CF_ARRAY) return SEC_PARAM;
    CFIndex count = d_CFArrayGetCount(input);
    if (!count) return SEC_PARAM;
    if ((size_t)count > SIZE_MAX / sizeof(void *)) return SEC_ALLOCATE;
    const void **items = malloc((size_t)count * sizeof *items);
    if (!items) return SEC_ALLOCATE;
    for (CFIndex i = 0; i < count; i++) {
        items[i] = d_CFArrayGetValueAtIndex(input, i);
        if (d_CFGetTypeID(items[i]) != type) { free(items); return SEC_PARAM; }
    }
    *out = d_CFArrayCreate(NULL, items, count, &d_kCFTypeArrayCallBacks);
    free(items);
    return *out ? 0 : SEC_ALLOCATE;
}

static int32_t d_SecTrustCreateWithCertificates(const void *certs, const void *policies,
                                                struct sec_trust **out) {
    if (!out) return SEC_PARAM;
    *out = NULL;
    struct sec_trust *trust = cf_alloc(NULL, sizeof *trust, CF_SEC_TRUST, &trust_ops);
    if (!trust) return SEC_ALLOCATE;
    int32_t status = trust_array(certs, CF_SEC_CERTIFICATE, &trust->chain);
    if (!status && policies) status = trust_array(policies, CF_SEC_POLICY, &trust->policies);
    if (status) { d_CFRelease(trust); return status; }
    *out = trust;
    return 0;
}
DX_FN(SecTrustCreateWithCertificates);

/* ---- the host's OpenSSL 3, loaded when first needed; its types are opaque here ---- */

struct host_ssl {
    void *(*d2i_X509)(void **, const unsigned char **, long);
    int (*i2d_X509)(const void *, unsigned char **);
    void (*X509_free)(void *);
    void *(*OPENSSL_sk_new_null)(void);
    int (*OPENSSL_sk_push)(void *, const void *);
    int (*OPENSSL_sk_num)(const void *);
    void *(*OPENSSL_sk_value)(const void *, int);
    void (*OPENSSL_sk_free)(void *);
    void *(*X509_STORE_new)(void);
    void (*X509_STORE_free)(void *);
    int (*X509_STORE_set_default_paths)(void *);
    int (*X509_STORE_add_cert)(void *, void *);
    void *(*X509_STORE_CTX_new)(void);
    void (*X509_STORE_CTX_free)(void *);
    int (*X509_STORE_CTX_init)(void *, void *, void *, void *);
    int (*X509_STORE_CTX_set_default)(void *, const char *);
    void *(*X509_STORE_CTX_get0_param)(const void *);
    void *(*X509_STORE_CTX_get0_chain)(const void *);
    int (*X509_STORE_CTX_get_error)(const void *);
    int (*X509_verify_cert)(void *);
    int (*X509_VERIFY_PARAM_set1_host)(void *, const char *, size_t);
    void (*X509_VERIFY_PARAM_set_hostflags)(void *, unsigned);
    int (*X509_VERIFY_PARAM_set1_ip_asc)(void *, const char *);
    void (*X509_VERIFY_PARAM_set_time)(void *, time_t);
    int (*X509_VERIFY_PARAM_set_flags)(void *, unsigned long);
    void (*ERR_clear_error)(void);
    void *(*X509_get_subject_name)(const void *);
    int (*X509_NAME_get_index_by_NID)(const void *, int, int);
    void *(*X509_NAME_get_entry)(const void *, int);
    void *(*X509_NAME_ENTRY_get_data)(const void *);
    int (*ASN1_STRING_to_UTF8)(unsigned char **, const void *);
    void (*CRYPTO_free)(void *, const char *, int);
};
#define CALLS(X) \
    X(d2i_X509) X(i2d_X509) X(X509_free) X(OPENSSL_sk_new_null) X(OPENSSL_sk_push) X(OPENSSL_sk_num) \
    X(OPENSSL_sk_value) X(OPENSSL_sk_free) X(X509_STORE_new) X(X509_STORE_free) X(X509_STORE_set_default_paths) \
    X(X509_STORE_add_cert) X(X509_STORE_CTX_new) X(X509_STORE_CTX_free) X(X509_STORE_CTX_init) \
    X(X509_STORE_CTX_set_default) X(X509_STORE_CTX_get0_param) X(X509_STORE_CTX_get0_chain) \
    X(X509_STORE_CTX_get_error) X(X509_verify_cert) X(X509_VERIFY_PARAM_set1_host) \
    X(X509_VERIFY_PARAM_set_hostflags) X(X509_VERIFY_PARAM_set1_ip_asc) X(X509_VERIFY_PARAM_set_time) \
    X(X509_VERIFY_PARAM_set_flags) X(ERR_clear_error) X(X509_get_subject_name) X(X509_NAME_get_index_by_NID) \
    X(X509_NAME_get_entry) X(X509_NAME_ENTRY_get_data) X(ASN1_STRING_to_UTF8) X(CRYPTO_free)
static struct host_ssl host;
static bool host_ok;
static void *system_roots; /* the machine's, found and parsed once */

static void load_host(void) {
    void *crypto = dlopen("libcrypto.so.3", RTLD_NOW | RTLD_LOCAL);
    host_ok = crypto != NULL;
#define FIND(name) if (host_ok) host_ok = (host.name = (__typeof__(host.name))dlsym(crypto, #name)) != NULL;
    CALLS(FIND)
    if (!host_ok) {
        dx_log(0, "security: no certificate is trusted without OpenSSL 3 (libcrypto.so.3) on this machine");
        return;
    }
    system_roots = host.X509_STORE_new();
    if (system_roots) host.X509_STORE_set_default_paths(system_roots);
}
static const struct host_ssl *host_ssl(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, load_host);
    return host_ok ? &host : NULL;
}

/* ---- evaluation ---- */

static void *x509(const struct host_ssl *h, const struct sec_certificate *cert) {
    const unsigned char *der = d_CFDataGetBytePtr(cert->der);
    return h->d2i_X509(NULL, &der, d_CFDataGetLength(cert->der));
}
static void *stack_of(const struct host_ssl *h, const struct cf_array *certs, CFIndex from) {
    void *stack = h->OPENSSL_sk_new_null();
    for (CFIndex i = from; stack && certs && i < d_CFArrayGetCount(certs); i++) {
        void *cert = x509(h, d_CFArrayGetValueAtIndex(certs, i));
        if (cert && h->OPENSSL_sk_push(stack, cert) <= 0) h->X509_free(cert);
    }
    return stack;
}
static void free_stack(const struct host_ssl *h, void *stack) {
    for (int i = 0; stack && i < h->OPENSSL_sk_num(stack); i++) h->X509_free(h->OPENSSL_sk_value(stack, i));
    if (stack) h->OPENSSL_sk_free(stack);
}
static struct cf_array *certificates(const struct host_ssl *h, const void *stack) {
    const void *certs[32];
    int n = 0;
    for (int i = 0; stack && i < h->OPENSSL_sk_num(stack) && n < 32; i++) {
        unsigned char *der = NULL;
        int size = h->i2d_X509(h->OPENSSL_sk_value(stack, i), NULL);
        if (size <= 0 || !(der = malloc((size_t)size))) continue;
        unsigned char *end = der;
        h->i2d_X509(h->OPENSSL_sk_value(stack, i), &end);
        struct cf_data *data = d_CFDataCreate(NULL, der, size);
        const void *cert = data ? d_SecCertificateCreateWithData(NULL, data) : NULL;
        if (cert) certs[n++] = cert;
        d_CFRelease(data);
        free(der);
    }
    struct cf_array *array = n ? d_CFArrayCreate(NULL, certs, n, &d_kCFTypeArrayCallBacks) : NULL;
    while (n) d_CFRelease(certs[--n]);
    return array;
}
static int32_t status_of(int error) {
    switch (error) {
    case 9: case 13: return SEC_NOT_YET_VALID;    /* not yet valid, bad notBefore */
    case 10: case 14: return SEC_EXPIRED;         /* expired, bad notAfter */
    case 62: case 64: return SEC_HOST_MISMATCH;   /* name, address */
    default: return SEC_NOT_TRUSTED;
    }
}
/* Checks the chain by one policy. */
static int32_t check_policy(const struct host_ssl *h, struct sec_trust *trust, void *store, void *leaf, void *others,
                            const struct sec_policy *policy) {
    enum { FLAG_PARTIAL_CHAIN = 0x80000, FLAG_TRUSTED_FIRST = 0x8000 };
    int32_t status = SEC_NOT_TRUSTED;
    void *ctx = h->X509_STORE_CTX_new();
    if (!ctx || h->X509_STORE_CTX_init(ctx, store, leaf, others) != 1) goto done;
    if (!policy || !policy->basic) {
        if (h->X509_STORE_CTX_set_default(ctx, !policy || policy->server ? "ssl_server" : "ssl_client") != 1) goto done;
    }
    void *param = h->X509_STORE_CTX_get0_param(ctx);
    h->X509_VERIFY_PARAM_set_flags(param, FLAG_TRUSTED_FIRST | (trust->anchors ? FLAG_PARTIAL_CHAIN : 0));
    if (trust->verify_date)
        h->X509_VERIFY_PARAM_set_time(param, (time_t)(d_CFDateGetAbsoluteTime(trust->verify_date) + 978307200.0));
    if (policy && policy->hostname) {
        char name[512];
        unsigned char address[16];
        if (!d_CFStringGetCString(CF_STR(policy->hostname), name, sizeof name, CF_UTF8)) goto done;
        size_t n = strlen(name);
        if (n && name[n - 1] == '.') name[--n] = 0;
        if (!n) goto done;
        h->X509_VERIFY_PARAM_set_hostflags(param, 0x20 | 0x04); /* no common names, no partial wildcards */
        bool ip = inet_pton(AF_INET, name, address) == 1 || inet_pton(AF_INET6, name, address) == 1;
        if ((ip ? h->X509_VERIFY_PARAM_set1_ip_asc(param, name) : h->X509_VERIFY_PARAM_set1_host(param, name, n)) != 1) goto done;
    }
    if (h->X509_verify_cert(ctx) == 1) {
        status = 0;
        if (!trust->evaluated_chain) trust->evaluated_chain = certificates(h, h->X509_STORE_CTX_get0_chain(ctx));
    } else status = status_of(h->X509_STORE_CTX_get_error(ctx));
done:
    if (ctx) h->X509_STORE_CTX_free(ctx);
    return status;
}
static int32_t evaluate(struct sec_trust *trust) {
    const struct host_ssl *h = host_ssl();
    if (!h) return SEC_NOT_TRUSTED;
    void *store = system_roots, *own = NULL;
    if (trust->anchors) {
        store = own = h->X509_STORE_new();
        if (own && !trust->anchors_only) h->X509_STORE_set_default_paths(own);
        for (CFIndex i = 0; own && i < d_CFArrayGetCount(trust->anchors); i++) {
            void *cert = x509(h, d_CFArrayGetValueAtIndex(trust->anchors, i));
            if (cert) h->X509_STORE_add_cert(own, cert);
            h->X509_free(cert);
        }
    }
    void *leaf = x509(h, d_CFArrayGetValueAtIndex(trust->chain, 0)), *others = stack_of(h, trust->chain, 1);
    int32_t status = SEC_NOT_TRUSTED;
    if (store && leaf && others) {
        CFIndex n = trust->policies ? d_CFArrayGetCount(trust->policies) : 0;
        status = n ? 0 : check_policy(h, trust, store, leaf, others, NULL);
        for (CFIndex i = 0; i < n && !status; i++)
            status = check_policy(h, trust, store, leaf, others, d_CFArrayGetValueAtIndex(trust->policies, i));
    }
    h->ERR_clear_error();
    h->X509_free(leaf);
    free_stack(h, others);
    if (own) h->X509_STORE_free(own);
    return status;
}
static int32_t check(struct sec_trust *trust) {
    const char *insecure = getenv("BITTEN_INSECURE_TRUST");
    if (insecure && !strcmp(insecure, "1")) {
        static atomic_flag warned = ATOMIC_FLAG_INIT;
        if (!atomic_flag_test_and_set_explicit(&warned, memory_order_relaxed))
            dx_log(0, "WARNING: BITTEN_INSECURE_TRUST=1 accepts certificates without verification");
        return 0;
    }
    if (!trust->evaluated) {
        trust->status = evaluate(trust);
        trust->evaluated = true;
    }
    return trust->status;
}

static bool d_SecTrustEvaluateWithError(struct sec_trust *trust, struct cf_error **error) {
    if (error) *error = NULL;
    if (!is_trust(trust)) {
        security_error(error, SEC_PARAM, "Invalid certificate trust object.");
        return false;
    }
    int32_t status = check(trust);
    switch (status) {
    case 0: return true;
    case SEC_HOST_MISMATCH: security_error(error, status, "The certificate is for another host name."); break;
    case SEC_EXPIRED: security_error(error, status, "The certificate has expired."); break;
    case SEC_NOT_YET_VALID: security_error(error, status, "The certificate is not valid yet."); break;
    default: security_error(error, status, "The certificate is not trusted."); break;
    }
    return false;
}
DX_FN(SecTrustEvaluateWithError);
static int32_t d_SecTrustEvaluate(struct sec_trust *trust, uint32_t *result) {
    if (result) *result = RESULT_INVALID;
    if (!is_trust(trust)) return SEC_PARAM;
    int32_t status = check(trust);
    if (result) *result = status ? RESULT_RECOVERABLE_FAILURE : RESULT_UNSPECIFIED;
    return 0;
}
DX_FN(SecTrustEvaluate);
static int32_t d_SecTrustGetTrustResult(struct sec_trust *trust, uint32_t *result) {
    if (!is_trust(trust) || !result) return SEC_PARAM;
    *result = !trust->evaluated ? RESULT_INVALID : trust->status ? RESULT_RECOVERABLE_FAILURE : RESULT_UNSPECIFIED;
    return 0;
}
DX_FN(SecTrustGetTrustResult);
/* The older call, which also gave the chain and what is known of each
 * certificate in it; the latter is not. */
static const struct cf_array *d_SecTrustCopyCertificateChain(struct sec_trust *trust);
static int32_t d_SecTrustGetResult(struct sec_trust *trust, uint32_t *result, const struct cf_array **chain, const void **evidence) {
    if (evidence) *evidence = NULL;
    if (chain) *chain = NULL;
    int32_t status = d_SecTrustGetTrustResult(trust, result);
    if (!status && chain) *chain = d_SecTrustCopyCertificateChain(trust);
    return status;
}
DX_FN(SecTrustGetResult);

/* ---- what it is evaluated with ---- */

static int32_t set_array(struct sec_trust *trust, struct cf_array **slot, struct cf_array *value) {
    struct cf_array *old = *slot;
    *slot = value;
    d_CFRelease(old);
    trust_changed(trust);
    return 0;
}
static int32_t d_SecTrustSetVerifyDate(struct sec_trust *trust, const void *date) {
    if (!is_trust(trust) || d_CFGetTypeID(date) != CF_DATE) return SEC_PARAM;
    const void *old = trust->verify_date;
    trust->verify_date = d_CFRetain(date);
    d_CFRelease(old);
    trust_changed(trust);
    return 0;
}
DX_FN(SecTrustSetVerifyDate);
/* With anchors of the program's own only they are trusted, until it says
 * otherwise with SecTrustSetAnchorCertificatesOnly(trust, false). */
static int32_t d_SecTrustSetAnchorCertificates(struct sec_trust *trust, const struct cf_array *anchors) {
    if (!is_trust(trust)) return SEC_PARAM;
    struct cf_array *list = NULL;
    if (anchors && d_CFArrayGetCount(anchors)) {
        int32_t status = trust_array(anchors, CF_SEC_CERTIFICATE, &list);
        if (status) return status;
    } else if (anchors) list = d_CFArrayCreate(NULL, NULL, 0, &d_kCFTypeArrayCallBacks);
    trust->anchors_only = anchors != NULL;
    return set_array(trust, &trust->anchors, list);
}
DX_FN(SecTrustSetAnchorCertificates);
static int32_t d_SecTrustSetAnchorCertificatesOnly(struct sec_trust *trust, Boolean only) {
    if (!is_trust(trust)) return SEC_PARAM;
    trust->anchors_only = only;
    if (only && !trust->anchors) trust->anchors = d_CFArrayCreate(NULL, NULL, 0, &d_kCFTypeArrayCallBacks);
    trust_changed(trust);
    return 0;
}
DX_FN(SecTrustSetAnchorCertificatesOnly);
static int32_t d_SecTrustSetPolicies(struct sec_trust *trust, const void *policies) {
    struct cf_array *list = NULL;
    if (!is_trust(trust) || !policies) return SEC_PARAM;
    int32_t status = trust_array(policies, CF_SEC_POLICY, &list);
    return status ? status : set_array(trust, &trust->policies, list);
}
DX_FN(SecTrustSetPolicies);
static int32_t d_SecTrustCopyPolicies(const struct sec_trust *trust, const struct cf_array **out) {
    if (!is_trust(trust) || !out) return SEC_PARAM;
    *out = trust->policies ? d_CFRetain(trust->policies) : d_CFArrayCreate(NULL, NULL, 0, &d_kCFTypeArrayCallBacks);
    return 0;
}
DX_FN(SecTrustCopyPolicies);
/* Revocation is not looked up, so there is nothing to fetch. */
static int32_t d_SecTrustSetNetworkFetchAllowed(struct sec_trust *trust, Boolean allowed) { return is_trust(trust) ? 0 : SEC_PARAM; }
DX_FN(SecTrustSetNetworkFetchAllowed);
static int32_t d_SecTrustSetOCSPResponse(struct sec_trust *trust, const void *response) { return is_trust(trust) ? 0 : SEC_PARAM; }
DX_FN(SecTrustSetOCSPResponse);

/* ---- the chain ---- */

static struct cf_array *chain_of(struct sec_trust *trust) {
    check(trust);
    return trust->evaluated_chain ? trust->evaluated_chain : trust->chain;
}
static const struct cf_array *d_SecTrustCopyCertificateChain(struct sec_trust *trust) {
    return is_trust(trust) ? d_CFRetain(chain_of(trust)) : NULL;
}
DX_FN(SecTrustCopyCertificateChain);
static CFIndex d_SecTrustGetCertificateCount(struct sec_trust *trust) {
    return is_trust(trust) ? d_CFArrayGetCount(chain_of(trust)) : 0;
}
DX_FN(SecTrustGetCertificateCount);
static const void *d_SecTrustGetCertificateAtIndex(struct sec_trust *trust, CFIndex i) {
    if (!is_trust(trust) || i < 0 || i >= d_CFArrayGetCount(chain_of(trust))) return NULL;
    return d_CFArrayGetValueAtIndex(chain_of(trust), i);
}
DX_FN(SecTrustGetCertificateAtIndex);

/* ---- whose a certificate is ---- */

/* The first of the subject's fields there is, by OpenSSL's numbers. */
static struct cf_string *subject_field(const struct sec_certificate *cert, const int *fields, int count) {
    const struct host_ssl *h = host_ssl();
    void *parsed = h && cert && d_CFGetTypeID(cert) == CF_SEC_CERTIFICATE ? x509(h, cert) : NULL;
    if (!parsed) return NULL;
    struct cf_string *found = NULL;
    const void *name = h->X509_get_subject_name(parsed);
    for (int i = 0; i < count && !found; i++) {
        int at = name ? h->X509_NAME_get_index_by_NID(name, fields[i], -1) : -1;
        if (at < 0) continue;
        unsigned char *text = NULL;
        int size = h->ASN1_STRING_to_UTF8(&text, h->X509_NAME_ENTRY_get_data(h->X509_NAME_get_entry(name, at)));
        if (size >= 0) found = d_CFStringCreateWithBytes(NULL, text, size, CF_UTF8, false);
        if (text) h->CRYPTO_free(text, "", 0);
    }
    h->X509_free(parsed);
    h->ERR_clear_error();
    return found;
}
enum { COMMON_NAME = 13, ORGANIZATION = 17, UNIT = 18, EMAIL = 48 };
static int32_t d_SecCertificateCopyCommonName(const struct sec_certificate *cert, struct cf_string **out) {
    if (!cert || !out) return SEC_PARAM;
    *out = subject_field(cert, (const int[]){COMMON_NAME}, 1);
    return 0;
}
DX_FN(SecCertificateCopyCommonName);
struct cf_string *d_SecCertificateCopySubjectSummary(const struct sec_certificate *cert) {
    return subject_field(cert, (const int[]){COMMON_NAME, UNIT, ORGANIZATION, EMAIL}, 4);
}
DX_FN(SecCertificateCopySubjectSummary);
static struct cf_string *d_SecCertificateCopyLongDescription(const void *allocator, const struct sec_certificate *cert, struct cf_error **error) {
    struct cf_string *summary = d_SecCertificateCopySubjectSummary(cert);
    if (!summary) security_error(error, SEC_PARAM, "The certificate has no subject to describe");
    return summary;
}
DX_FN(SecCertificateCopyLongDescription);

/* ---- the key of the certificate that was judged ---- */

static struct sec_key *d_SecTrustCopyKey(struct sec_trust *trust) {
    return is_trust(trust) ? d_SecCertificateCopyKey(d_CFArrayGetValueAtIndex(trust->chain, 0)) : NULL;
}
DX_FN(SecTrustCopyKey);
DX_EXPORT("_SecTrustCopyPublicKey", d_SecTrustCopyKey);
