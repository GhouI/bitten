/* SecTrust: whether a certificate chain is to be trusted, decided by the
 * host's OpenSSL with the machine's roots or the program's own anchors.
 * Whatever goes wrong on the way, the answer is no. */
#include <arpa/inet.h>
#include <dirent.h>
#include <dlfcn.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../include/dx_objc.h"
#include "revocation.h"

enum { RESULT_INVALID = 0, RESULT_PROCEED = 1, RESULT_UNSPECIFIED = 4, RESULT_RECOVERABLE_FAILURE = 5, RESULT_FATAL_FAILURE = 6 };
enum fetching { FETCH_DEFAULT, FETCH_NEVER, FETCH_ALLOWED };

struct sec_trust {
    struct cf_object base;
    struct cf_array *chain, *policies;
    const void *verify_date;
    struct cf_array *anchors;
    bool anchors_only;
    struct cf_array *responses; /* OCSP */
    struct cf_data *exceptions;
    enum fetching fetching;
    bool evaluated;
    int32_t status;             /* of the evaluation */
    struct cf_array *evaluated_chain; /* up to the root, when it was found */
    double evaluated_at;
    bool revocation_asked;
    enum revocation revocation;
    double revocation_until;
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
    d_CFRelease(trust->responses);
    d_CFRelease(trust->exceptions);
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
    int (*X509_STORE_load_file)(void *, const char *);
    void *(*X509_STORE_get0_objects)(void *);
    void *(*X509_OBJECT_get0_X509)(const void *);
    const char *(*X509_get_default_cert_file)(void);
    void *(*X509_STORE_CTX_get_current_cert)(const void *);
    int (*X509_up_ref)(void *);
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
    X(X509_STORE_add_cert) X(X509_STORE_load_file) X(X509_STORE_get0_objects) X(X509_OBJECT_get0_X509) \
    X(X509_get_default_cert_file) X(X509_STORE_CTX_get_current_cert) X(X509_up_ref) X(X509_STORE_CTX_new) X(X509_STORE_CTX_free) X(X509_STORE_CTX_init) \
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
static const void *security_certificate(const struct host_ssl *h, const void *x509) {
    unsigned char *der = NULL;
    int size = x509 ? h->i2d_X509(x509, NULL) : 0;
    if (size <= 0 || !(der = malloc((size_t)size))) return NULL;
    unsigned char *end = der;
    h->i2d_X509(x509, &end);
    struct cf_data *data = d_CFDataCreate(NULL, der, size);
    const void *cert = data ? d_SecCertificateCreateWithData(NULL, data) : NULL;
    d_CFRelease(data);
    free(der);
    return cert;
}
static struct cf_array *certificates(const struct host_ssl *h, const void *stack) {
    const void *certs[32];
    int n = 0;
    for (int i = 0; stack && i < h->OPENSSL_sk_num(stack) && n < 32; i++) {
        const void *cert = security_certificate(h, h->OPENSSL_sk_value(stack, i));
        if (cert) certs[n++] = cert;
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
                            const struct sec_policy *policy, void **without_issuer) {
    enum { FLAG_PARTIAL_CHAIN = 0x80000, FLAG_TRUSTED_FIRST = 0x8000 };
    *without_issuer = NULL;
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
    } else {
        int error = h->X509_STORE_CTX_get_error(ctx);
        status = status_of(error);
        if (error == 20 || error == 21) { /* no issuer here, for one of the chain or for the only one */
            *without_issuer = h->X509_STORE_CTX_get_current_cert(ctx);
            if (*without_issuer) h->X509_up_ref(*without_issuer);
        }
    }
done:
    if (ctx) h->X509_STORE_CTX_free(ctx);
    return status;
}
static bool may_fetch(const struct sec_trust *trust) {
    if (trust->fetching != FETCH_DEFAULT) return trust->fetching == FETCH_ALLOWED;
    for (CFIndex i = 0; trust->policies && i < d_CFArrayGetCount(trust->policies); i++) {
        const struct sec_policy *policy = d_CFArrayGetValueAtIndex(trust->policies, i);
        if (!policy->basic) return true; /* the SSL policy */
    }
    return false;
}
/* The same, with the issuers that the server left out. */
static int32_t check_fetching(const struct host_ssl *h, struct sec_trust *trust, void *store, void *leaf, void *others,
                              const struct sec_policy *policy) {
    int32_t status = SEC_NOT_TRUSTED;
    for (int missing = 0; missing < 4; missing++) {
        void *orphan = NULL, *issuer = NULL;
        status = check_policy(h, trust, store, leaf, others, policy, &orphan);
        if (orphan && may_fetch(trust)) issuer = sec_fetch_issuer(orphan);
        h->X509_free(orphan);
        if (!issuer) break;
        if (h->OPENSSL_sk_push(others, issuer) <= 0) { h->X509_free(issuer); break; }
    }
    return status;
}
static int32_t check_revocation(const struct host_ssl *h, struct sec_trust *trust, void *store) {
    uint64_t flags = 0;
    bool asked = trust->responses != NULL;
    for (CFIndex i = 0; trust->policies && i < d_CFArrayGetCount(trust->policies); i++) {
        const struct sec_policy *policy = d_CFArrayGetValueAtIndex(trust->policies, i);
        asked |= policy->revocation;
        flags |= policy->revocation_flags;
    }
    if (!asked) return 0;
    void *chain = stack_of(h, trust->evaluated_chain, 0);
    trust->revocation = REVOCATION_UNKNOWN;
    if (chain && h->OPENSSL_sk_num(chain) == d_CFArrayGetCount(trust->evaluated_chain))
        trust->revocation = sec_revocation(store, chain, trust->evaluated_chain, trust->responses, flags, &trust->revocation_until);
    free_stack(h, chain);
    trust->revocation_asked = true;
    return trust->revocation == REVOCATION_REVOKED                                       ? SEC_REVOKED
           : trust->revocation == REVOCATION_UNKNOWN && (flags & REVOCATION_REQUIRED) ? SEC_REVOCATION_INCOMPLETE
                                                                                       : 0;
}
static int32_t evaluate(struct sec_trust *trust) {
    trust->revocation_asked = false;
    trust->evaluated_at = (double)time(NULL) - 978307200.0;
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
        status = n ? 0 : check_fetching(h, trust, store, leaf, others, NULL);
        for (CFIndex i = 0; i < n && !status; i++)
            status = check_fetching(h, trust, store, leaf, others, d_CFArrayGetValueAtIndex(trust->policies, i));
        if (!status) status = check_revocation(h, trust, store);
    }
    h->ERR_clear_error();
    h->X509_free(leaf);
    free_stack(h, others);
    if (own) h->X509_STORE_free(own);
    return status;
}
/* An exception is what was wrong with a certificate, and the certificate. A
 * revoked one has none. */
static bool excepted(const struct sec_trust *trust) {
    if (!trust->exceptions || !trust->evaluated || !trust->status || trust->status == SEC_REVOKED) return false;
    int32_t status;
    memcpy(&status, d_CFDataGetBytePtr(trust->exceptions), sizeof status);
    return status == trust->status;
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
    return excepted(trust) ? 0 : trust->status;
}
static uint32_t result_of(struct sec_trust *trust) {
    int32_t status = check(trust);
    return !status ? (excepted(trust) ? RESULT_PROCEED : RESULT_UNSPECIFIED)
           : status == SEC_REVOKED ? RESULT_FATAL_FAILURE
                                   : RESULT_RECOVERABLE_FAILURE;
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
    case SEC_REVOKED: security_error(error, status, "The certificate was revoked."); break;
    case SEC_REVOCATION_INCOMPLETE: security_error(error, status, "Whether the certificate was revoked is not known."); break;
    default: security_error(error, status, "The certificate is not trusted."); break;
    }
    return false;
}
DX_FN(SecTrustEvaluateWithError);
static int32_t d_SecTrustEvaluate(struct sec_trust *trust, uint32_t *result) {
    if (result) *result = RESULT_INVALID;
    if (!is_trust(trust)) return SEC_PARAM;
    uint32_t found = result_of(trust);
    if (result) *result = found;
    return 0;
}
DX_FN(SecTrustEvaluate);
static int32_t d_SecTrustGetTrustResult(struct sec_trust *trust, uint32_t *result) {
    if (!is_trust(trust) || !result) return SEC_PARAM;
    *result = trust->evaluated ? result_of(trust) : RESULT_INVALID;
    return 0;
}
DX_FN(SecTrustGetTrustResult);

/* The two that answer on a queue. */
struct later {
    struct sec_trust *trust;
    struct dx_block *block;
    bool with_error;
};
static void answer_later(void *context) {
    struct later *l = context;
    if (l->with_error) {
        struct cf_error *error = NULL;
        bool trusted = d_SecTrustEvaluateWithError(l->trust, &error);
        ((void (*)(void *, const void *, bool, const void *))l->block->invoke)(l->block, l->trust, trusted, error);
        d_CFRelease(error);
    } else {
        uint32_t result = RESULT_INVALID;
        d_SecTrustEvaluate(l->trust, &result);
        ((void (*)(void *, const void *, uint32_t))l->block->invoke)(l->block, l->trust, result);
    }
    dx_block_release(l->block);
    d_CFRelease(l->trust);
    free(l);
}
static int32_t evaluate_later(struct sec_trust *trust, void *queue, const void *block, bool with_error) {
    void (*async)(void *, void *, void (*)(void *)) = dx_registry_lookup("_dispatch_async_f");
    struct later *l = is_trust(trust) && queue && block && async ? malloc(sizeof *l) : NULL;
    if (!l) return SEC_PARAM;
    *l = (struct later){(struct sec_trust *)d_CFRetain(trust), dx_block_copy(block), with_error};
    async(queue, l, answer_later);
    return 0;
}
static int32_t d_SecTrustEvaluateAsyncWithError(struct sec_trust *trust, void *queue, const void *block) {
    return evaluate_later(trust, queue, block, true);
}
DX_FN(SecTrustEvaluateAsyncWithError);
static int32_t d_SecTrustEvaluateAsync(struct sec_trust *trust, void *queue, const void *block) {
    return evaluate_later(trust, queue, block, false);
}
DX_FN(SecTrustEvaluateAsync);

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
static int32_t d_SecTrustSetNetworkFetchAllowed(struct sec_trust *trust, Boolean allowed) {
    if (!is_trust(trust)) return SEC_PARAM;
    trust->fetching = allowed ? FETCH_ALLOWED : FETCH_NEVER;
    trust_changed(trust);
    return 0;
}
DX_FN(SecTrustSetNetworkFetchAllowed);
static int32_t d_SecTrustGetNetworkFetchAllowed(struct sec_trust *trust, Boolean *allowed) {
    if (!is_trust(trust) || !allowed) return SEC_PARAM;
    *allowed = may_fetch(trust);
    return 0;
}
DX_FN(SecTrustGetNetworkFetchAllowed);
/* One response or a list of them, as they came with a handshake. */
static int32_t d_SecTrustSetOCSPResponse(struct sec_trust *trust, const void *response) {
    struct cf_array *list = NULL;
    if (!is_trust(trust)) return SEC_PARAM;
    int32_t status = response ? trust_array(response, CF_DATA, &list) : 0;
    return status ? status : set_array(trust, &trust->responses, list);
}
DX_FN(SecTrustSetOCSPResponse);

static const struct cf_data *d_SecTrustCopyExceptions(struct sec_trust *trust) {
    if (!is_trust(trust)) return NULL;
    check(trust);
    struct cf_data *der = ((const struct sec_certificate *)d_CFArrayGetValueAtIndex(trust->chain, 0))->der;
    size_t size = (size_t)d_CFDataGetLength(der);
    uint8_t *bytes = malloc(sizeof trust->status + size);
    if (!bytes) return NULL;
    memcpy(bytes, &trust->status, sizeof trust->status);
    memcpy(bytes + sizeof trust->status, d_CFDataGetBytePtr(der), size);
    struct cf_data *data = d_CFDataCreate(NULL, bytes, (CFIndex)(sizeof trust->status + size));
    free(bytes);
    return data;
}
DX_FN(SecTrustCopyExceptions);
static bool d_SecTrustSetExceptions(struct sec_trust *trust, const struct cf_data *exceptions) {
    if (!is_trust(trust)) return false;
    d_CFRelease(trust->exceptions);
    trust->exceptions = NULL;
    if (!exceptions) return true;
    if (d_CFGetTypeID(exceptions) != CF_DATA) return false;
    struct cf_data *der = ((const struct sec_certificate *)d_CFArrayGetValueAtIndex(trust->chain, 0))->der;
    size_t size = (size_t)d_CFDataGetLength(der), header = sizeof trust->status;
    if ((size_t)d_CFDataGetLength(exceptions) != header + size ||
        memcmp(d_CFDataGetBytePtr(exceptions) + header, d_CFDataGetBytePtr(der), size)) return false;
    trust->exceptions = d_CFDataCreate(NULL, d_CFDataGetBytePtr(exceptions), (CFIndex)(header + size));
    return trust->exceptions != NULL;
}
DX_FN(SecTrustSetExceptions);

/* ---- what came of it ---- */

#define RESULT_KEYS(X)                                                             \
    X(kSecTrustEvaluationDate, "TrustEvaluationDate")                              \
    X(kSecTrustResultValue, "TrustResultValue")                                    \
    X(kSecTrustOrganizationName, "Organization")                                   \
    X(kSecTrustExtendedValidation, "TrustExtendedValidation")                      \
    X(kSecTrustRevocationChecked, "TrustRevocationChecked")                        \
    X(kSecTrustRevocationValidUntilDate, "TrustExpirationDate")                    \
    X(kSecTrustCertificateTransparency, "TrustCertificateTransparency")            \
    X(kSecTrustCertificateTransparencyWhiteList, "TrustCertificateTransparencyWhiteList")
#define KEY(name, text) static const struct cf_string *d_##name; DX_EXPORT("_" #name, &d_##name);
RESULT_KEYS(KEY)
__attribute__((constructor)) static void result_keys(void) {
#define TEXT(name, text) d_##name = d___CFStringMakeConstantString(text);
    RESULT_KEYS(TEXT)
}
static void set_date(struct cf_dict *result, const struct cf_string *key, double at) {
    const void *(*create)(const void *, double) = dx_registry_lookup("_CFDateCreate");
    const void *date = create(NULL, at);
    d_CFDictionarySetValue(result, key, date);
    d_CFRelease(date);
}
/* Extended validation and certificate transparency are not looked at here,
 * so nothing is said of them. */
static struct cf_dict *d_SecTrustCopyResult(struct sec_trust *trust) {
    if (!is_trust(trust) || !trust->evaluated) return NULL;
    struct cf_dict *result = sec_dict();
    int32_t value = (int32_t)result_of(trust);
    const void *number = d_CFNumberCreate(NULL, 3 /* kCFNumberSInt32Type */, &value);
    d_CFDictionarySetValue(result, d_kSecTrustResultValue, number);
    d_CFRelease(number);
    set_date(result, d_kSecTrustEvaluationDate, trust->evaluated_at);
    if (trust->revocation_asked && trust->revocation != REVOCATION_REVOKED) {
        bool good = trust->revocation == REVOCATION_GOOD;
        d_CFDictionarySetValue(result, d_kSecTrustRevocationChecked, good ? d_kCFBooleanTrue : d_kCFBooleanFalse);
        if (good && trust->revocation_until) set_date(result, d_kSecTrustRevocationValidUntilDate, trust->revocation_until);
    }
    return result;
}
DX_FN(SecTrustCopyResult);

/* ---- whose word is taken for what ---- */

static bool holds(const struct cf_array *list, const struct sec_certificate *cert) {
    for (CFIndex i = 0; i < d_CFArrayGetCount(list); i++)
        if (d_CFEqual(((const struct sec_certificate *)d_CFArrayGetValueAtIndex(list, i))->der, cert->der)) return true;
    return false;
}
/* Adds the certificates in a PEM file that are not in `list` or `but`. */
static bool add_from(const char *path, struct cf_array *list, const struct cf_array *but) {
    const struct host_ssl *h = path && *path ? host_ssl() : NULL;
    void *store = h ? h->X509_STORE_new() : NULL;
    if (!store) return false;
    bool read = h->X509_STORE_load_file(store, path) == 1;
    void *objects = h->X509_STORE_get0_objects(store);
    for (int i = 0; read && i < h->OPENSSL_sk_num(objects); i++) {
        const void *found = h->X509_OBJECT_get0_X509(h->OPENSSL_sk_value(objects, i)), *cert = found ? security_certificate(h, found) : NULL;
        if (!cert) continue;
        if (!holds(list, cert) && !(but && holds(but, cert))) d_CFArrayAppendValue(list, cert);
        d_CFRelease(cert);
    }
    h->ERR_clear_error();
    h->X509_STORE_free(store);
    return read;
}
static struct cf_array *new_list(void) { return d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks); }
/* The machine's roots, from the file that holds them all. */
static void add_machine(struct cf_array *list, const struct cf_array *but) {
    const struct host_ssl *h = host_ssl();
    const char *files[] = {h ? h->X509_get_default_cert_file() : NULL, "/etc/ssl/certs/ca-certificates.crt", "/etc/pki/tls/certs/ca-bundle.crt",
                           "/etc/ssl/ca-bundle.pem"};
    for (size_t i = 0; i < sizeof files / sizeof *files; i++)
        if (add_from(files[i], list, but)) return;
}
/* What a machine's administrator had it trust, where Debian, Fedora and Arch
 * have that put; the file of all roots repeats them. */
static void add_administrators(struct cf_array *list) {
    static const char *const places[] = {"/usr/local/share/ca-certificates", "/etc/pki/ca-trust/source/anchors", "/etc/ca-certificates/trust-source/anchors"};
    for (size_t i = 0; i < sizeof places / sizeof *places; i++) {
        DIR *d = opendir(places[i]);
        for (struct dirent *e; d && (e = readdir(d));) {
            char path[PATH_MAX];
            if (e->d_name[0] != '.' && (size_t)snprintf(path, sizeof path, "%s/%s", places[i], e->d_name) < sizeof path) add_from(path, list, NULL);
        }
        if (d) closedir(d);
    }
}
/* The certificates with settings in a domain: the user's are those of the
 * file SSL_CERT_FILE names that the machine does not trust by itself. */
struct cf_array *sec_trusted_in(uint32_t domain) {
    struct cf_array *list = new_list(), *administrators = new_list(), *machine = new_list();
    add_administrators(administrators);
    if (domain == TRUST_USER) {
        add_machine(machine, NULL);
        for (CFIndex i = 0; i < d_CFArrayGetCount(administrators); i++) d_CFArrayAppendValue(machine, d_CFArrayGetValueAtIndex(administrators, i));
        add_from(getenv("SSL_CERT_FILE"), list, machine);
    } else if (domain == TRUST_ADMIN) {
        d_CFRelease(list);
        list = (struct cf_array *)d_CFRetain(administrators);
    } else if (domain == TRUST_SYSTEM) add_machine(list, administrators);
    d_CFRelease(administrators);
    d_CFRelease(machine);
    return list;
}
enum { SEC_NO_TRUST_SETTINGS = -25263 };
static int32_t d_SecTrustSettingsCopyCertificates(uint32_t domain, struct cf_array **out) {
    if (!out || domain > TRUST_SYSTEM) return SEC_PARAM;
    *out = sec_trusted_in(domain);
    if (d_CFArrayGetCount(*out)) return 0;
    d_CFRelease(*out);
    *out = NULL;
    return SEC_NO_TRUST_SETTINGS;
}
DX_FN(SecTrustSettingsCopyCertificates);
/* No constraints: trusted as a root, for everything. */
static int32_t d_SecTrustSettingsCopyTrustSettings(const void *certificate, uint32_t domain, struct cf_array **out) {
    if (!out || domain > TRUST_SYSTEM) return SEC_PARAM;
    *out = NULL;
    struct cf_array *all = certificate && d_CFGetTypeID(certificate) == CF_SEC_CERTIFICATE ? sec_trusted_in(domain) : NULL;
    if (all && holds(all, certificate)) *out = new_list();
    d_CFRelease(all);
    return *out ? 0 : SEC_ITEM_NOT_FOUND;
}
DX_FN(SecTrustSettingsCopyTrustSettings);
static int32_t d_SecTrustCopyAnchorCertificates(struct cf_array **out) {
    if (!out) return SEC_PARAM;
    *out = new_list();
    if (!add_from(getenv("SSL_CERT_FILE"), *out, NULL)) add_machine(*out, NULL);
    return 0;
}
DX_FN(SecTrustCopyAnchorCertificates);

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
