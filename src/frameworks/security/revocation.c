/* What a trust evaluation asks the network: whether the certificates of a
 * chain have been revoked, by OCSP (RFC 6960) or a revocation list (RFC 5280),
 * and an issuer the server did not send. Answers are kept until they expire. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "revocation.h"

enum { PATIENCE = 5 /* seconds for one request */, LARGEST_ANSWER = 16 << 20 };
enum { NID_CRL_DISTRIBUTION_POINTS = 103, NID_INFO_ACCESS = 177, NID_CA_ISSUERS = 179, GEN_URI = 6 };

#define CALLS(X)                                                                                                     \
    X(void *, OSSL_HTTP_get, (const char *, const char *, const char *, void *, void *, void *, void *, int,         \
                              const void *, const char *, int, size_t, int))                                         \
    X(int, BIO_read, (void *, void *, int))                                                                          \
    X(int, BIO_free, (void *))                                                                                       \
    X(int, EVP_EncodeBlock, (unsigned char *, const unsigned char *, int))                                           \
    X(int, OPENSSL_sk_num, (const void *))                                                                           \
    X(void *, OPENSSL_sk_value, (const void *, int))                                                                 \
    X(void *, OPENSSL_sk_new_null, (void))                                                                           \
    X(int, OPENSSL_sk_push, (void *, const void *))                                                                  \
    X(void, OPENSSL_sk_free, (void *))                                                                               \
    X(void *, X509_get1_ocsp, (void *))                                                                              \
    X(void, X509_email_free, (void *))                                                                               \
    X(void *, X509_get_ext_d2i, (const void *, int, int *, int *))                                                   \
    X(void, CRL_DIST_POINTS_free, (void *))                                                                          \
    X(void, AUTHORITY_INFO_ACCESS_free, (void *))                                                                    \
    X(void *, GENERAL_NAME_get0_value, (const void *, int *))                                                        \
    X(int, OBJ_obj2nid, (const void *))                                                                              \
    X(int, ASN1_STRING_length, (const void *))                                                                       \
    X(const unsigned char *, ASN1_STRING_get0_data, (const void *))                                                  \
    X(int, ASN1_TIME_to_tm, (const void *, struct tm *))                                                             \
    X(void *, d2i_X509, (void **, const unsigned char **, long))                                                     \
    X(void *, d2i_X509_CRL, (void **, const unsigned char **, long))                                                 \
    X(void, X509_CRL_free, (void *))                                                                                 \
    X(const void *, X509_CRL_get0_nextUpdate, (const void *))                                                        \
    X(void *, X509_STORE_CTX_new, (void))                                                                            \
    X(void, X509_STORE_CTX_free, (void *))                                                                           \
    X(int, X509_STORE_CTX_init, (void *, void *, void *, void *))                                                    \
    X(void, X509_STORE_CTX_set0_crls, (void *, void *))                                                              \
    X(void *, X509_STORE_CTX_get0_param, (const void *))                                                             \
    X(int, X509_STORE_CTX_get_error, (const void *))                                                                 \
    X(int, X509_VERIFY_PARAM_set_flags, (void *, unsigned long))                                                     \
    X(int, X509_verify_cert, (void *))                                                                               \
    X(void *, OCSP_cert_to_id, (const void *, const void *, const void *))                                           \
    X(void *, OCSP_CERTID_dup, (const void *))                                                                       \
    X(void, OCSP_CERTID_free, (void *))                                                                              \
    X(void *, OCSP_REQUEST_new, (void))                                                                              \
    X(void, OCSP_REQUEST_free, (void *))                                                                             \
    X(void *, OCSP_request_add0_id, (void *, void *))                                                                \
    X(int, i2d_OCSP_REQUEST, (const void *, unsigned char **))                                                       \
    X(void *, d2i_OCSP_RESPONSE, (void **, const unsigned char **, long))                                            \
    X(void, OCSP_RESPONSE_free, (void *))                                                                            \
    X(int, OCSP_response_status, (void *))                                                                           \
    X(void *, OCSP_response_get1_basic, (void *))                                                                    \
    X(void, OCSP_BASICRESP_free, (void *))                                                                           \
    X(int, OCSP_basic_verify, (void *, void *, void *, unsigned long))                                               \
    X(int, OCSP_resp_find_status, (void *, void *, int *, int *, void **, void **, void **))                         \
    X(int, OCSP_check_validity, (void *, void *, long, long))                                                        \
    X(void, ERR_clear_error, (void))
static struct {
#define FIELD(result, name, arguments) result(*name) arguments;
    CALLS(FIELD)
} h;
static bool h_ok;
static void load(void) {
    void *crypto = dlopen("libcrypto.so.3", RTLD_NOW | RTLD_LOCAL);
    h_ok = crypto != NULL;
#define FIND(result, name, arguments) if (h_ok) h_ok = (h.name = (__typeof__(h.name))dlsym(crypto, #name)) != NULL;
    CALLS(FIND)
    if (!h_ok) dx_log(0, "security: no certificate's revocation can be checked with the OpenSSL on this machine");
}
static bool ready(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, load);
    return h_ok;
}

/* The DER that is at an address, to be freed. */
static unsigned char *fetch(const char *url, long *size) {
    if (strncasecmp(url, "http://", 7)) return NULL; /* what these are published at: the answers are signed */
    void *bio = h.OSSL_HTTP_get(url, NULL, NULL, NULL, NULL, NULL, NULL, 0, NULL, NULL, 1, LARGEST_ANSWER, PATIENCE);
    if (!bio) return NULL;
    unsigned char *data = NULL;
    size_t length = 0, room = 0;
    for (;;) {
        if (length == room) {
            unsigned char *more = realloc(data, room = room ? room * 2 : 8192);
            if (!more) { length = 0; break; }
            data = more;
        }
        int n = h.BIO_read(bio, data + length, (int)(room - length));
        if (n <= 0) break;
        length += (size_t)n;
    }
    h.BIO_free(bio);
    if (!length) { free(data); return NULL; }
    *size = (long)length;
    return data;
}
static double seconds(const void *when) {
    struct tm tm;
    return when && h.ASN1_TIME_to_tm(when, &tm) == 1 ? (double)timegm(&tm) - 978307200.0 : 0;
}
static bool uri(const void *general_name, char *out, size_t size) {
    int type = -1;
    const void *value = h.GENERAL_NAME_get0_value(general_name, &type);
    if (type != GEN_URI || !value) return false;
    int n = h.ASN1_STRING_length(value);
    if (n <= 0 || (size_t)n >= size || memchr(h.ASN1_STRING_get0_data(value), 0, (size_t)n)) return false;
    memcpy(out, h.ASN1_STRING_get0_data(value), (size_t)n);
    out[n] = 0;
    return true;
}

/* What was learned of a certificate, until when it is so. */
struct finding { enum revocation state; double until; };

/* ---- OCSP ---- */

static struct finding judge_ocsp(const unsigned char *der, long size, void *id, void *store, void *issuers) {
    struct finding found = {REVOCATION_UNKNOWN, 0};
    void *response = h.d2i_OCSP_RESPONSE(NULL, &der, size);
    void *basic = response && !h.OCSP_response_status(response) ? h.OCSP_response_get1_basic(response) : NULL;
    int status = 2;
    void *this_update = NULL, *next_update = NULL;
    if (basic && h.OCSP_basic_verify(basic, issuers, store, 0) == 1 &&
        h.OCSP_resp_find_status(basic, id, &status, NULL, NULL, &this_update, &next_update) == 1 &&
        h.OCSP_check_validity(this_update, next_update, 300, -1) == 1 && status != 2)
        found = (struct finding){status ? REVOCATION_REVOKED : REVOCATION_GOOD, seconds(next_update)};
    if (basic) h.OCSP_BASICRESP_free(basic);
    if (response) h.OCSP_RESPONSE_free(response);
    return found;
}
/* The request goes in the address: RFC 6960, A.1. */
static bool ocsp_address(const char *server, const unsigned char *request, int size, char *out, size_t room) {
    char *text = malloc((size_t)size * 4 / 3 + 8);
    size_t n = strlen(server);
    bool fits = text && n + 2 + (size_t)size * 4 < room;
    if (fits) {
        memcpy(out, server, n);
        if (!n || out[n - 1] != '/') out[n++] = '/';
        h.EVP_EncodeBlock((unsigned char *)text, request, size);
        for (const char *p = text; *p; p++) {
            const char *escaped = *p == '+' ? "%2B" : *p == '/' ? "%2F" : *p == '=' ? "%3D" : NULL;
            if (escaped) { memcpy(out + n, escaped, 3); n += 3; }
            else out[n++] = *p;
        }
        out[n] = 0;
    }
    free(text);
    return fits;
}
static struct finding ask_ocsp(void *cert, void *id, void *store, void *issuers) {
    struct finding found = {REVOCATION_UNKNOWN, 0};
    void *servers = h.X509_get1_ocsp(cert), *request = h.OCSP_REQUEST_new(), *asked = h.OCSP_CERTID_dup(id);
    unsigned char *der = NULL;
    if (request && asked && h.OCSP_request_add0_id(request, asked)) asked = NULL; /* the request's now */
    int size = request && !asked ? h.i2d_OCSP_REQUEST(request, NULL) : 0;
    if (size > 0 && (der = malloc((size_t)size))) {
        unsigned char *end = der;
        h.i2d_OCSP_REQUEST(request, &end);
    }
    for (int i = 0; der && servers && i < h.OPENSSL_sk_num(servers) && found.state == REVOCATION_UNKNOWN; i++) {
        char url[4096];
        long length = 0;
        unsigned char *answer = ocsp_address(h.OPENSSL_sk_value(servers, i), der, size, url, sizeof url) ? fetch(url, &length) : NULL;
        if (answer) found = judge_ocsp(answer, length, id, store, issuers);
        free(answer);
    }
    free(der);
    if (asked) h.OCSP_CERTID_free(asked);
    if (request) h.OCSP_REQUEST_free(request);
    if (servers) h.X509_email_free(servers);
    return found;
}

/* ---- revocation lists ---- */

/* OpenSSL's DIST_POINT and DIST_POINT_NAME, as far as they are read. */
struct point_name { int type; void *names; };
struct point { struct point_name *name; };

static struct finding judge_crl(void *crl, void *cert, void *store, void *issuers) {
    enum { FLAG_CRL_CHECK = 0x4, FLAG_EXTENDED_CRL = 0x1000, FLAG_TRUSTED_FIRST = 0x8000, FLAG_PARTIAL_CHAIN = 0x80000, REVOKED = 23 };
    struct finding found = {REVOCATION_UNKNOWN, 0};
    void *ctx = h.X509_STORE_CTX_new(), *crls = h.OPENSSL_sk_new_null();
    if (ctx && crls && h.OPENSSL_sk_push(crls, crl) > 0 && h.X509_STORE_CTX_init(ctx, store, cert, issuers) == 1) {
        h.X509_STORE_CTX_set0_crls(ctx, crls);
        /* The chain itself was judged before; a list covers its first certificate. */
        h.X509_VERIFY_PARAM_set_flags(h.X509_STORE_CTX_get0_param(ctx),
                                      FLAG_CRL_CHECK | FLAG_EXTENDED_CRL | FLAG_TRUSTED_FIRST | FLAG_PARTIAL_CHAIN);
        bool good = h.X509_verify_cert(ctx) == 1;
        if (good || h.X509_STORE_CTX_get_error(ctx) == REVOKED)
            found = (struct finding){good ? REVOCATION_GOOD : REVOCATION_REVOKED, seconds(h.X509_CRL_get0_nextUpdate(crl))};
    }
    if (ctx) h.X509_STORE_CTX_free(ctx);
    if (crls) h.OPENSSL_sk_free(crls);
    return found;
}
static struct finding ask_crl(void *cert, void *store, void *issuers) {
    struct finding found = {REVOCATION_UNKNOWN, 0};
    void *points = h.X509_get_ext_d2i(cert, NID_CRL_DISTRIBUTION_POINTS, NULL, NULL);
    for (int i = 0; points && i < h.OPENSSL_sk_num(points) && found.state == REVOCATION_UNKNOWN; i++) {
        struct point_name *name = ((struct point *)h.OPENSSL_sk_value(points, i))->name;
        for (int j = 0; name && !name->type && j < h.OPENSSL_sk_num(name->names) && found.state == REVOCATION_UNKNOWN; j++) {
            char url[2048];
            long length = 0;
            unsigned char *list = uri(h.OPENSSL_sk_value(name->names, j), url, sizeof url) ? fetch(url, &length) : NULL;
            const unsigned char *at = list;
            void *crl = list ? h.d2i_X509_CRL(NULL, &at, length) : NULL;
            if (crl) {
                found = judge_crl(crl, cert, store, issuers);
                h.X509_CRL_free(crl);
            }
            free(list);
        }
    }
    if (points) h.CRL_DIST_POINTS_free(points);
    return found;
}

/* ---- answers kept ---- */

enum { KEPT = 64, RETRY = 60 /* seconds before a server that did not answer is asked again */ };
static struct { struct cf_data *der; struct finding found; } kept[KEPT];
static int next_kept;
static pthread_mutex_t kept_lock = PTHREAD_MUTEX_INITIALIZER;

static double now(void) { return (double)time(NULL) - 978307200.0; }
static bool recall(const struct cf_data *der, struct finding *found) {
    bool is = false;
    pthread_mutex_lock(&kept_lock);
    for (int i = 0; i < KEPT && !is; i++)
        if (kept[i].der && kept[i].found.until > now() && d_CFEqual(kept[i].der, der)) { *found = kept[i].found; is = true; }
    pthread_mutex_unlock(&kept_lock);
    return is;
}
static void keep(struct cf_data *der, struct finding found) {
    if (found.state == REVOCATION_UNKNOWN) found.until = now() + RETRY;
    pthread_mutex_lock(&kept_lock);
    int at = -1;
    for (int i = 0; i < KEPT && at < 0; i++)
        if (kept[i].der && d_CFEqual(kept[i].der, der)) at = i;
    if (at < 0) {
        at = next_kept++ % KEPT;
        d_CFRelease(kept[at].der);
        kept[at].der = (struct cf_data *)d_CFRetain(der);
    }
    kept[at].found = found;
    pthread_mutex_unlock(&kept_lock);
}

/* ---- what trust.c asks ---- */

static struct finding find(void *cert, struct cf_data *der, void *store, void *issuers, const struct cf_array *responses, uint64_t flags) {
    struct finding found = {REVOCATION_UNKNOWN, 0};
    void *id = h.OCSP_cert_to_id(NULL, cert, h.OPENSSL_sk_value(issuers, 0));
    if (!id) return found;
    for (CFIndex i = 0; responses && i < d_CFArrayGetCount(responses) && found.state == REVOCATION_UNKNOWN; i++) {
        const struct cf_data *response = d_CFArrayGetValueAtIndex(responses, i);
        found = judge_ocsp(d_CFDataGetBytePtr(response), d_CFDataGetLength(response), id, store, issuers);
    }
    if (found.state == REVOCATION_UNKNOWN && (flags & (REVOCATION_OCSP | REVOCATION_CRL)) && !recall(der, &found) &&
        !(flags & REVOCATION_NO_NETWORK)) {
        bool crl_first = flags & REVOCATION_PREFER_CRL;
        for (int turn = 0; turn < 2 && found.state == REVOCATION_UNKNOWN; turn++) {
            if ((turn == 0) == crl_first) {
                if (flags & REVOCATION_CRL) found = ask_crl(cert, store, issuers);
            } else if (flags & REVOCATION_OCSP) found = ask_ocsp(cert, id, store, issuers);
        }
        /* One method's silence says nothing of the other's. */
        if (found.state != REVOCATION_UNKNOWN || (flags & REVOCATION_ANY) == REVOCATION_ANY) keep(der, found);
    }
    h.OCSP_CERTID_free(id);
    return found;
}
enum revocation sec_revocation(void *store, void *chain, const struct cf_array *certificates, const struct cf_array *responses,
                               uint64_t flags, double *until) {
    enum revocation state = REVOCATION_GOOD;
    *until = 0;
    if (!ready()) return REVOCATION_UNKNOWN;
    /* All but the anchor, which nobody can revoke. */
    for (int i = 0; i + 1 < h.OPENSSL_sk_num(chain) && state != REVOCATION_REVOKED; i++) {
        void *issuers = h.OPENSSL_sk_new_null();
        for (int j = i + 1; issuers && j < h.OPENSSL_sk_num(chain); j++) h.OPENSSL_sk_push(issuers, h.OPENSSL_sk_value(chain, j));
        const struct sec_certificate *certificate = d_CFArrayGetValueAtIndex(certificates, i);
        struct finding found = issuers ? find(h.OPENSSL_sk_value(chain, i), certificate->der, store, issuers, responses, flags)
                                       : (struct finding){REVOCATION_UNKNOWN, 0};
        if (issuers) h.OPENSSL_sk_free(issuers);
        if (found.state != REVOCATION_GOOD) state = found.state;
        else if (!*until || (found.until && found.until < *until)) *until = found.until;
    }
    h.ERR_clear_error();
    return state;
}

/* OpenSSL's ACCESS_DESCRIPTION. */
struct access { void *method, *location; };
void *sec_fetch_issuer(const void *cert) {
    if (!ready()) return NULL;
    void *found = NULL, *places = h.X509_get_ext_d2i(cert, NID_INFO_ACCESS, NULL, NULL);
    for (int i = 0; places && i < h.OPENSSL_sk_num(places) && !found; i++) {
        struct access *place = h.OPENSSL_sk_value(places, i);
        char url[2048];
        long length = 0;
        if (h.OBJ_obj2nid(place->method) != NID_CA_ISSUERS || !uri(place->location, url, sizeof url)) continue;
        unsigned char *der = fetch(url, &length);
        const unsigned char *at = der;
        if (der) found = h.d2i_X509(NULL, &at, length);
        free(der);
    }
    if (places) h.AUTHORITY_INFO_ACCESS_free(places);
    h.ERR_clear_error();
    return found;
}
