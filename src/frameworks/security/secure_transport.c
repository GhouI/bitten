/* SecureTransport, Security.framework's TLS, as programs that carry their
 * own network library use it (libcurl's macOS build): a connection, of
 * either side, whose bytes go through the program's own read and write
 * functions. The
 * protocol is the host's OpenSSL, loaded when first needed, working on
 * memory. Servers are checked against the host's certificates and for their
 * name unless the program asks to do that itself. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "access.h"
#include "crypto.h"
#include "sec.h"

typedef int32_t OSStatus;
enum {
    noErr = 0, UNIMPLEMENTED = -4, PARAM = -50, ALLOCATE = -108, BAD_CERTIFICATE = -9808, PROTOCOL = -9800, NEGOTIATION = -9801, FATAL_ALERT = -9802,
    WOULD_BLOCK = -9803, CLOSED_GRACEFUL = -9805, CLOSED_ABORT = -9806, CHAIN_INVALID = -9807, NO_ROOT = -9813,
    EXPIRED = -9814, NOT_YET_VALID = -9815, CLOSED_NO_NOTIFY = -9816, PEER_AUTH_COMPLETED = -9841, HOST_NAME_MISMATCH = -9843,
};
enum { kCFStringEncodingUTF8 = 0x08000100 };
enum state { IDLE, HANDSHAKE, CONNECTED, CLOSED, ABORTED };
enum { CLIENT_SIDE = 1, STREAM = 0, BREAK_ON_SERVER_AUTH = 0, BREAK_ON_CLIENT_AUTH = 2 };
enum { NEVER_AUTHENTICATE, ALWAYS_AUTHENTICATE, TRY_AUTHENTICATE };

/* ---- OpenSSL: the few functions, by name, and their stable numbers ---- */

enum { WANT_READ = 2, WANT_WRITE = 3, ZERO_RETURN = 6, SET_HOST_NAME = 55, ADD_CHAIN_CERT = 89, SET_DH_AUTO = 118, SET_MIN_PROTO = 123,
       SET_MAX_PROTO = 124 };
enum { VERIFY_PEER = 1, FAIL_WITHOUT_CERT = 2, DH = 28 };
#define NO_TICKET (1ull << 14)
#define OPENSSL(X)                                                                  \
    X(void *, SSL_CTX_new, (const void *))                                          \
    X(void, SSL_CTX_free, (void *))                                                 \
    X(int, SSL_CTX_set_default_verify_paths, (void *))                              \
    X(const void *, TLS_method, (void))                                             \
    X(void, SSL_set_accept_state, (void *))                                         \
    X(uint64_t, SSL_set_options, (void *, uint64_t))                                \
    X(uint64_t, SSL_clear_options, (void *, uint64_t))                              \
    X(int, SSL_use_certificate, (void *, void *))                                   \
    X(int, SSL_use_PrivateKey, (void *, void *))                                    \
    X(int, SSL_set_ex_data, (void *, int, void *))                                  \
    X(void *, SSL_get_ex_data, (const void *, int))                                 \
    X(int, SSL_get_ex_data_X509_STORE_CTX_idx, (void))                              \
    X(int, SSL_set_session_id_context, (void *, const uint8_t *, unsigned))         \
    X(void *, X509_STORE_CTX_get_ex_data, (const void *, int))                      \
    X(int, X509_STORE_CTX_get_error, (const void *))                                \
    X(void, X509_STORE_CTX_set_error, (void *, int))                                \
    X(void *, X509_STORE_CTX_get_current_cert, (const void *))                      \
    X(int, X509_check_issued, (void *, void *))                                     \
    X(void *, SSL_get1_peer_certificate, (const void *))                            \
    X(int, SSL_set0_tmp_dh_pkey, (void *, void *))                                  \
    X(void *, d2i_KeyParams, (int, void **, const uint8_t **, long))                \
    X(void, EVP_PKEY_free, (void *))                                                \
    X(void, X509_free, (void *))                                                    \
    X(void *, SSL_new, (void *))                                                    \
    X(void, SSL_free, (void *))                                                     \
    X(long, SSL_ctrl, (void *, int, long, void *))                                  \
    X(void, SSL_set_bio, (void *, void *, void *))                                  \
    X(void, SSL_set_connect_state, (void *))                                        \
    X(void, SSL_set_verify, (void *, int, void *))                                  \
    X(long, SSL_get_verify_result, (const void *))                                  \
    X(void *, SSL_get0_param, (void *))                                             \
    X(int, SSL_do_handshake, (void *))                                              \
    X(int, SSL_read, (void *, void *, int))                                         \
    X(int, SSL_write, (void *, const void *, int))                                  \
    X(int, SSL_pending, (const void *))                                             \
    X(int, SSL_shutdown, (void *))                                                  \
    X(int, SSL_get_error, (const void *, int))                                      \
    X(int, SSL_version, (const void *))                                             \
    X(int, SSL_set_alpn_protos, (void *, const uint8_t *, unsigned))                \
    X(void, SSL_get0_alpn_selected, (const void *, const uint8_t **, unsigned *))   \
    X(void *, SSL_get_ciphers, (const void *))                                      \
    X(const void *, SSL_get_current_cipher, (const void *))                         \
    X(uint16_t, SSL_CIPHER_get_protocol_id, (const void *))                         \
    X(const char *, SSL_CIPHER_get_name, (const void *))                            \
    X(int, SSL_set_cipher_list, (void *, const char *))                             \
    X(int, SSL_set_ciphersuites, (void *, const char *))                            \
    X(void *, SSL_get_peer_cert_chain, (const void *))                              \
    X(int, X509_VERIFY_PARAM_set1_host, (void *, const char *, size_t))             \
    X(int, X509_VERIFY_PARAM_set1_ip_asc, (void *, const char *))                   \
    X(int, i2d_X509, (const void *, uint8_t **))                                    \
    X(int, OPENSSL_sk_num, (const void *))                                          \
    X(void *, OPENSSL_sk_value, (const void *, int))                                \
    X(void *, BIO_new, (const void *))                                              \
    X(const void *, BIO_s_mem, (void))                                              \
    X(int, BIO_read, (void *, void *, int))                                         \
    X(int, BIO_write, (void *, const void *, int))                                  \
    X(unsigned long, ERR_peek_error, (void))                                        \
    X(const char *, ERR_reason_error_string, (unsigned long))                       \
    X(void, ERR_clear_error, (void))
#define DECLARE(ret, name, args) ret (*name) args;
static struct { OPENSSL(DECLARE) } o;
static void *shared_context;
static pthread_once_t once = PTHREAD_ONCE_INIT;
static void open_host(void) {
    void *lib = dlopen("libssl.so.3", RTLD_NOW | RTLD_LOCAL);
    bool all = lib;
    /* libcrypto's are found through libssl, which depends on it. */
#define FIND(ret, name, args) if (all) all = (*(void **)&o.name = dlsym(lib, #name)) != NULL;
    OPENSSL(FIND)
    if (all) shared_context = o.SSL_CTX_new(o.TLS_method());
    if (shared_context) o.SSL_CTX_set_default_verify_paths(shared_context);
    else dx_log(0, "TLS needs OpenSSL 3 (libssl), which is not installed on this system");
}

/* ---- contexts ---- */

enum { HEADER = 5, MOST = HEADER + 16384 + 2048 };
typedef OSStatus (*io_proc)(const void *connection, void *data, size_t *length);
struct ssl_context {
    struct cf_object base;
    void *ssl, *in, *out; /* what came from the peer; what goes to it */
    io_proc read, write;
    const void *connection;
    enum state state;
    bool server, break_on_auth, told_auth, unchecked;
    bool any_root, expired_certs, expired_roots; /* what a certificate may be all the same */
    int client_authentication;
    char *name;
    uint8_t record[MOST]; /* the one being read */
    size_t have;
    char *pending; /* taken from `out`, not yet written */
    size_t pending_length, pending_at;
};
static void context_destroy(void *object) {
    struct ssl_context *c = object;
    if (c->ssl) o.SSL_free(c->ssl);
    free(c->name);
    free(c->pending);
}
static const struct cf_ops context_ops = {.destroy = context_destroy};
CF_TYPE_ID(SSLContext, CF_SSL_CONTEXT);

static struct ssl_context *d_SSLCreateContext(const void *allocator, int side, int type) {
    pthread_once(&once, open_host);
    if (!shared_context || type != STREAM) return NULL;
    struct ssl_context *c = cf_alloc(allocator, sizeof *c, CF_SSL_CONTEXT, &context_ops);
    if (!c) return NULL;
    void *ssl = c->ssl = o.SSL_new(shared_context), *in = o.BIO_new(o.BIO_s_mem()), *out = o.BIO_new(o.BIO_s_mem());
    if (!ssl || !in || !out) {
        d_CFRelease(c);
        return NULL;
    }
    o.SSL_set_bio(ssl, c->in = in, c->out = out);
    c->server = side != CLIENT_SIDE;
    if (c->server) {
        o.SSL_set_accept_state(ssl);
        o.SSL_ctrl(ssl, SET_DH_AUTO, 1, NULL);
        o.SSL_set_session_id_context(ssl, (const uint8_t *)"bitten", 6);
    } else o.SSL_set_connect_state(ssl);
    o.SSL_set_ex_data(ssl, 0, c);
    return c;
}
DX_FN(SSLCreateContext);
static OSStatus d_SSLSetIOFuncs(struct ssl_context *c, io_proc read, io_proc write) {
    if (!c || c->state != IDLE) return PARAM;
    c->read = read;
    c->write = write;
    return noErr;
}
DX_FN(SSLSetIOFuncs);
static OSStatus d_SSLSetConnection(struct ssl_context *c, const void *connection) {
    if (!c) return PARAM;
    c->connection = connection;
    return noErr;
}
DX_FN(SSLSetConnection);
static OSStatus d_SSLGetConnection(struct ssl_context *c, const void **connection) {
    if (!c || !connection) return PARAM;
    *connection = c->connection;
    return noErr;
}
DX_FN(SSLGetConnection);
static OSStatus d_SSLSetPeerDomainName(struct ssl_context *c, const char *name, size_t length) {
    if (!c || (length && !name)) return PARAM;
    free(c->name);
    c->name = length ? strndup(name, length) : NULL;
    return length && !c->name ? ALLOCATE : noErr;
}
DX_FN(SSLSetPeerDomainName);
/* Sessions are not resumed. */
static OSStatus d_SSLSetPeerID(struct ssl_context *c, const void *id, size_t length) { (void)id; (void)length; return c ? noErr : PARAM; }
DX_FN(SSLSetPeerID);
static OSStatus d_SSLSetSessionOption(struct ssl_context *c, int option, Boolean value) {
    if (!c) return PARAM;
    if (option == (c->server ? BREAK_ON_CLIENT_AUTH : BREAK_ON_SERVER_AUTH)) c->break_on_auth = value;
    return noErr;
}
DX_FN(SSLSetSessionOption);
/* The older way to leave the server's certificates to the program. */
static OSStatus d_SSLSetEnableCertVerify(struct ssl_context *c, Boolean on) {
    if (!c) return PARAM;
    c->unchecked = !on;
    return noErr;
}
DX_FN(SSLSetEnableCertVerify);
static OSStatus d_SSLNewContext(Boolean server, struct ssl_context **out) {
    if (!out) return PARAM;
    *out = d_SSLCreateContext(NULL, server ? 0 : CLIENT_SIDE, STREAM);
    return *out ? noErr : ALLOCATE;
}
DX_FN(SSLNewContext);
static OSStatus d_SSLDisposeContext(struct ssl_context *c) {
    if (!c) return PARAM;
    d_CFRelease(c);
    return noErr;
}
DX_FN(SSLDisposeContext);
/* An identity first, then the certificates that lead from it to a root. */
static OSStatus d_SSLSetCertificate(struct ssl_context *c, const struct cf_array *certificates) {
    if (!c) return PARAM;
    CFIndex n = certificates ? d_CFArrayGetCount(certificates) : 0;
    if (!n) return noErr;
    const struct sec_identity *identity = d_CFArrayGetValueAtIndex(certificates, 0);
    if (!sec_is(identity, CF_SEC_IDENTITY)) return PARAM;
    int32_t refused = sec_key_allows(identity->key, "ACLAuthorizationSign"); /* which it does at each handshake */
    if (refused) return refused;
    void *x509 = sec_certificate_x509(identity->certificate);
    bool ok = x509 && o.SSL_use_certificate(c->ssl, x509) == 1 && o.SSL_use_PrivateKey(c->ssl, identity->key->pkey) == 1;
    o.X509_free(x509);
    for (CFIndex i = 1; ok && i < n; i++) {
        x509 = sec_certificate_x509(d_CFArrayGetValueAtIndex(certificates, i));
        ok = x509 && o.SSL_ctrl(c->ssl, ADD_CHAIN_CERT, 1, x509) == 1;
        o.X509_free(x509);
    }
    o.ERR_clear_error();
    return ok ? noErr : BAD_CERTIFICATE;
}
DX_FN(SSLSetCertificate);
/* Whether a server asks its clients for a certificate. */
static OSStatus d_SSLSetClientSideAuthenticate(struct ssl_context *c, int how) {
    if (!c || !c->server || how < NEVER_AUTHENTICATE || how > TRY_AUTHENTICATE) return PARAM;
    c->client_authentication = how;
    return noErr;
}
DX_FN(SSLSetClientSideAuthenticate);
static OSStatus d_SSLSetDiffieHellmanParams(struct ssl_context *c, const uint8_t *parameters, size_t length) {
    if (!c || !parameters || c->state != IDLE) return PARAM;
    void *dh = o.d2i_KeyParams(DH, NULL, &parameters, (long)length);
    if (dh && o.SSL_set0_tmp_dh_pkey(c->ssl, dh) == 1) return noErr;
    o.EVP_PKEY_free(dh);
    o.ERR_clear_error();
    return PARAM;
}
DX_FN(SSLSetDiffieHellmanParams);

/* ---- certificates that are taken with something wrong ---- */

static int verdict(int fine, void *store) {
    enum { NOT_YET = 9, HAS_EXPIRED = 10, LONE = 18, OWN_ROOT = 19, NO_ISSUER = 20, UNVERIFIED = 21, UNTRUSTED = 27 };
    const struct ssl_context *c = o.SSL_get_ex_data(o.X509_STORE_CTX_get_ex_data(store, o.SSL_get_ex_data_X509_STORE_CTX_idx()), 0);
    int error = o.X509_STORE_CTX_get_error(store);
    if (fine || !c) return fine;
    if (error == HAS_EXPIRED) {
        void *certificate = o.X509_STORE_CTX_get_current_cert(store);
        bool root = certificate && o.X509_check_issued(certificate, certificate) == 0;
        fine = root ? c->expired_roots : c->expired_certs;
    } else if (error == LONE || error == OWN_ROOT || error == NO_ISSUER || error == UNVERIFIED || error == UNTRUSTED) fine = c->any_root;
    if (fine) o.X509_STORE_CTX_set_error(store, 0);
    return fine;
}
#define SETTING(call, field)                                               \
    static OSStatus d_SSLSet##call(struct ssl_context *c, Boolean allow) { \
        if (!c || c->state != IDLE) return PARAM;                          \
        c->field = allow;                                                  \
        return noErr;                                                      \
    }                                                                      \
    DX_FN(SSLSet##call)
SETTING(AllowsAnyRoot, any_root);
SETTING(AllowsExpiredCerts, expired_certs);
SETTING(AllowsExpiredRoots, expired_roots);
static OSStatus d_SSLSetSessionTicketsEnabled(struct ssl_context *c, Boolean enabled) {
    if (!c) return PARAM;
    (enabled ? o.SSL_clear_options : o.SSL_set_options)(c->ssl, NO_TICKET);
    return noErr;
}
DX_FN(SSLSetSessionTicketsEnabled);
static OSStatus d_SSLGetSessionState(struct ssl_context *c, int *state) {
    if (!c || !state) return PARAM;
    *state = (int)c->state;
    return noErr;
}
DX_FN(SSLGetSessionState);

/* Apple's numbers for versions, and the protocol's own. */
static const struct { int apple; long wire; } versions[] = {{4, 0x301}, {7, 0x302}, {8, 0x303}, {10, 0x304}};
static OSStatus limit(struct ssl_context *c, int which, int version) {
    for (size_t i = 0; c && i < sizeof versions / sizeof *versions; i++)
        if (versions[i].apple == version) return o.SSL_ctrl(c->ssl, which, versions[i].wire, NULL) ? noErr : PARAM;
    return PARAM;
}
static OSStatus d_SSLSetProtocolVersionMin(struct ssl_context *c, int version) { return limit(c, SET_MIN_PROTO, version); }
DX_FN(SSLSetProtocolVersionMin);
static OSStatus d_SSLSetProtocolVersionMax(struct ssl_context *c, int version) { return limit(c, SET_MAX_PROTO, version); }
DX_FN(SSLSetProtocolVersionMax);
/* The older way, one version at a time or all: SSL 2 and 3 are not spoken. */
static OSStatus d_SSLSetProtocolVersionEnabled(struct ssl_context *c, int version, Boolean enable) {
    enum { SSL2 = 1, SSL3 = 2, ALL = 6 };
    static const uint64_t off[] = {1ull << 26, 1ull << 28, 1ull << 27, 1ull << 29}; /* as in versions[] */
    if (!c || c->state != IDLE) return PARAM;
    if (version == SSL2 || version == SSL3) return enable ? PARAM : noErr;
    uint64_t which = 0;
    for (size_t i = 0; i < sizeof versions / sizeof *versions; i++)
        if (version == ALL || versions[i].apple == version) which |= off[i];
    if (!which) return PARAM;
    if (enable) o.SSL_ctrl(c->ssl, SET_MIN_PROTO, 0, NULL); /* down to the oldest that is on */
    (enable ? o.SSL_clear_options : o.SSL_set_options)(c->ssl, which);
    return noErr;
}
DX_FN(SSLSetProtocolVersionEnabled);
static OSStatus d_SSLGetNegotiatedProtocolVersion(struct ssl_context *c, int *version) {
    if (!c || !version) return PARAM;
    *version = 0;
    for (size_t i = 0; c->state == CONNECTED && i < sizeof versions / sizeof *versions; i++)
        if (versions[i].wire == o.SSL_version(c->ssl)) *version = versions[i].apple;
    return noErr;
}
DX_FN(SSLGetNegotiatedProtocolVersion);

/* ---- ciphers: the numbers are the protocol's, 32 bits wide on x86-64 ---- */

static OSStatus d_SSLGetNumberSupportedCiphers(struct ssl_context *c, size_t *count) {
    if (!c || !count) return PARAM;
    int n = o.OPENSSL_sk_num(o.SSL_get_ciphers(c->ssl));
    *count = n > 0 ? (size_t)n : 0;
    return noErr;
}
DX_FN(SSLGetNumberSupportedCiphers);
static OSStatus d_SSLGetSupportedCiphers(struct ssl_context *c, uint32_t *ciphers, size_t *count) {
    size_t n = 0;
    if (!ciphers || !count || d_SSLGetNumberSupportedCiphers(c, &n)) return PARAM;
    if (*count < n) return -9809; /* errSSLBufferOverflow */
    for (size_t i = 0; i < n; i++) ciphers[i] = o.SSL_CIPHER_get_protocol_id(o.OPENSSL_sk_value(o.SSL_get_ciphers(c->ssl), (int)i));
    *count = n;
    return noErr;
}
DX_FN(SSLGetSupportedCiphers);
/* The host's list is of those that are enabled. */
DX_EXPORT("_SSLGetNumberEnabledCiphers", d_SSLGetNumberSupportedCiphers);
DX_EXPORT("_SSLGetEnabledCiphers", d_SSLGetSupportedCiphers);
static OSStatus d_SSLSetEnabledCiphers(struct ssl_context *c, const uint32_t *ciphers, size_t count) {
    if (!c || !ciphers || !count) return PARAM;
    /* TLS 1.3's (0x13..) are set apart from the others. */
    const void *all = o.SSL_get_ciphers(c->ssl);
    int known = o.OPENSSL_sk_num(all);
    char *names[2] = {calloc(count, 64), calloc(count, 64)};
    bool ok = names[0] && names[1];
    for (size_t i = 0; ok && i < count; i++)
        for (int k = 0; k < known; k++) {
            const void *cipher = o.OPENSSL_sk_value(all, k);
            if (o.SSL_CIPHER_get_protocol_id(cipher) != ciphers[i]) continue;
            const char *name = o.SSL_CIPHER_get_name(cipher);
            char *list = names[ciphers[i] >> 8 == 0x13];
            if (strlen(name) < 63) strcat(strcat(list, *list ? ":" : ""), name);
        }
    OSStatus status = !ok ? ALLOCATE : *names[0] || *names[1] ? noErr : -9830 /* errSSLBadCipherSuite */;
    if (!status && *names[0]) status = o.SSL_set_cipher_list(c->ssl, names[0]) ? noErr : -9830;
    if (!status) status = o.SSL_set_ciphersuites(c->ssl, names[1]) ? noErr : -9830;
    free(names[0]);
    free(names[1]);
    return status;
}
DX_FN(SSLSetEnabledCiphers);
static OSStatus d_SSLGetNegotiatedCipher(struct ssl_context *c, uint32_t *cipher) {
    const void *now = c && cipher ? o.SSL_get_current_cipher(c->ssl) : NULL;
    if (!now) return PARAM;
    *cipher = o.SSL_CIPHER_get_protocol_id(now);
    return noErr;
}
DX_FN(SSLGetNegotiatedCipher);

/* ---- application protocols ---- */

static OSStatus d_SSLSetALPNProtocols(struct ssl_context *c, const struct cf_array *protocols) {
    if (!c || !protocols) return PARAM;
    uint8_t wire[1024];
    unsigned n = 0;
    for (CFIndex i = 0; i < d_CFArrayGetCount(protocols); i++) {
        char name[256];
        if (!d_CFStringGetCString(d_CFArrayGetValueAtIndex(protocols, i), name, sizeof name, kCFStringEncodingUTF8)) return PARAM;
        size_t length = strlen(name);
        if (!length || n + 1 + length > sizeof wire) return PARAM;
        wire[n++] = (uint8_t)length;
        memcpy(wire + n, name, length);
        n += (unsigned)length;
    }
    return o.SSL_set_alpn_protos(c->ssl, wire, n) ? ALLOCATE : noErr; /* 0 is success */
}
DX_FN(SSLSetALPNProtocols);
static OSStatus d_SSLCopyALPNProtocols(struct ssl_context *c, struct cf_array **protocols) {
    if (!c || !protocols) return PARAM;
    const uint8_t *name = NULL;
    unsigned length = 0;
    *protocols = NULL;
    o.SSL_get0_alpn_selected(c->ssl, &name, &length);
    if (!length) return noErr;
    const void *s = d_CFStringCreateWithBytes(NULL, name, (CFIndex)length, kCFStringEncodingUTF8, false);
    *protocols = d_CFArrayCreate(NULL, &s, s ? 1 : 0, &d_kCFTypeArrayCallBacks);
    d_CFRelease(s);
    return noErr;
}
DX_FN(SSLCopyALPNProtocols);

/* ---- the connection's bytes ---- */

/* Everything waiting to go out, through the program's function. */
static OSStatus flush(struct ssl_context *c) {
    for (;;) {
        while (c->pending_at < c->pending_length) {
            size_t n = c->pending_length - c->pending_at;
            OSStatus status = c->write(c->connection, c->pending + c->pending_at, &n);
            c->pending_at += n;
            if (status) return status;
            if (!n) return WOULD_BLOCK;
        }
        c->pending_at = c->pending_length = 0;
        if (!c->pending && !(c->pending = malloc(MOST))) return ALLOCATE;
        int n = o.BIO_read(c->out, c->pending, MOST);
        if (n <= 0) return noErr;
        c->pending_length = (size_t)n;
    }
}
/* One whole record, asked for exactly: a program's function may wait until
 * it has all that it was asked for. */
static OSStatus fill(struct ssl_context *c) {
    for (;;) {
        size_t want = c->have < HEADER ? HEADER : HEADER + ((size_t)c->record[3] << 8 | c->record[4]);
        if (want > MOST) return PROTOCOL;
        if (c->have >= HEADER && c->have == want) break;
        size_t n = want - c->have;
        OSStatus status = c->read(c->connection, c->record + c->have, &n);
        c->have += n;
        if (c->have < want) {
            if (status) return status;
            if (!n) return WOULD_BLOCK;
        }
    }
    int whole = (int)c->have;
    c->have = 0;
    return o.BIO_write(c->in, c->record, whole) == whole ? noErr : ALLOCATE;
}

/* What the peer's alert, which OpenSSL has as 1000 and its number, is called. */
static OSStatus alert(unsigned long error) {
    static const uint8_t alerts[] = {10, 20, 21, 22, 30, 40, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 60, 70, 71, 80, 90, 100};
    unsigned long reason = error & 0x7fffff;
    for (size_t i = 0; i < sizeof alerts; i++)
        if (reason == 1000u + alerts[i]) return -9819 - (OSStatus)i; /* from errSSLPeerUnexpectedMsg on */
    return PROTOCOL;
}
static OSStatus failure(struct ssl_context *c) {
    unsigned long error = o.ERR_peek_error();
    const char *why = o.ERR_reason_error_string(error);
    dx_log(1, "TLS: %s handshake failed: %s", c->server ? "server" : "client", why ? why : "unknown");
    c->state = ABORTED;
    flush(c); /* the alert that says why */
    switch (o.SSL_get_verify_result(c->ssl)) {
    case 0: return alert(error);
    case 9: return NOT_YET_VALID;
    case 10: return EXPIRED;
    case 2: case 18: case 19: case 20: case 21: return NO_ROOT;
    case 62: case 64: return HOST_NAME_MISMATCH;
    default: return CHAIN_INVALID;
    }
}
/* The program looks at the client's certificates itself. */
static int accept_any(int fine, void *store) {
    o.X509_STORE_CTX_set_error(store, 0);
    return 1;
}
static OSStatus d_SSLHandshake(struct ssl_context *c) {
    if (!c || !c->read || !c->write) return PARAM;
    if (c->state == CLOSED || c->state == ABORTED) return CLOSED_ABORT;
    if (c->state == IDLE) {
        bool judge = !c->break_on_auth && !c->unchecked;
        if (!c->server) o.SSL_set_verify(c->ssl, judge ? VERIFY_PEER : 0, verdict);
        else if (c->client_authentication != NEVER_AUTHENTICATE)
            o.SSL_set_verify(c->ssl, VERIFY_PEER | (c->client_authentication == ALWAYS_AUTHENTICATE ? FAIL_WITHOUT_CERT : 0), judge ? verdict : accept_any);
        if (c->name && !c->server) {
            void *param = o.SSL_get0_param(c->ssl);
            if (!o.X509_VERIFY_PARAM_set1_ip_asc(param, c->name)) { /* a name, then */
                o.SSL_ctrl(c->ssl, SET_HOST_NAME, 0, c->name);
                if (!o.X509_VERIFY_PARAM_set1_host(param, c->name, 0)) return ALLOCATE;
            }
        }
        c->state = HANDSHAKE;
    }
    while (c->state == HANDSHAKE) {
        o.ERR_clear_error();
        int r = o.SSL_do_handshake(c->ssl), why = r == 1 ? 0 : o.SSL_get_error(c->ssl, r);
        if (why && why != WANT_READ && why != WANT_WRITE) return failure(c);
        OSStatus status = flush(c);
        if (status) return status;
        if (!why) c->state = CONNECTED;
        else if ((status = fill(c))) {
            if (status != WOULD_BLOCK) c->state = ABORTED;
            return status;
        }
    }
    if (!c->break_on_auth || c->told_auth || (c->server && c->client_authentication == NEVER_AUTHENTICATE)) return noErr;
    c->told_auth = true; /* the program looks at the certificates, then calls again */
    return PEER_AUTH_COMPLETED;
}
DX_FN(SSLHandshake);

static OSStatus d_SSLRead(struct ssl_context *c, void *data, size_t length, size_t *processed) {
    if (!c || !processed || (length && !data)) return PARAM;
    *processed = 0;
    if (c->state == CLOSED) return CLOSED_GRACEFUL;
    if (c->state != CONNECTED) return CLOSED_ABORT;
    while (*processed < length) {
        size_t want = length - *processed;
        o.ERR_clear_error();
        int n = o.SSL_read(c->ssl, (char *)data + *processed, want > INT32_MAX ? INT32_MAX : (int)want);
        if (n > 0) {
            *processed += (size_t)n;
            continue;
        }
        int why = o.SSL_get_error(c->ssl, n);
        if (why == ZERO_RETURN) {
            c->state = CLOSED;
            return CLOSED_GRACEFUL;
        }
        if (why != WANT_READ && why != WANT_WRITE) {
            c->state = ABORTED;
            flush(c);
            return FATAL_ALERT;
        }
        /* What reading made us say (new keys) goes out with the next write
         * if it cannot now. */
        OSStatus status = flush(c);
        if (status && status != WOULD_BLOCK) return status;
        if ((status = fill(c))) return status;
    }
    return noErr;
}
DX_FN(SSLRead);
/* Data is taken whole: when it cannot all leave at once the answer is
 * errSSLWouldBlock, and calls without data send the rest. */
static OSStatus d_SSLWrite(struct ssl_context *c, const void *data, size_t length, size_t *processed) {
    if (!c || !processed || (length && !data)) return PARAM;
    *processed = 0;
    if (c->state != CONNECTED) return c->state == CLOSED ? CLOSED_GRACEFUL : CLOSED_ABORT;
    OSStatus status = flush(c);
    if (status) return status;
    for (size_t at = 0; at < length;) {
        size_t n = length - at > 1 << 20 ? 1 << 20 : length - at;
        o.ERR_clear_error();
        int wrote = o.SSL_write(c->ssl, (const char *)data + at, (int)n);
        if (wrote <= 0) return FATAL_ALERT;
        at += (size_t)wrote;
    }
    status = flush(c);
    if (!status) *processed = length;
    return status;
}
DX_FN(SSLWrite);
static OSStatus d_SSLGetBufferedReadSize(struct ssl_context *c, size_t *size) {
    if (!c || !size) return PARAM;
    *size = (size_t)o.SSL_pending(c->ssl);
    return noErr;
}
DX_FN(SSLGetBufferedReadSize);
static OSStatus d_SSLClose(struct ssl_context *c) {
    if (!c) return PARAM;
    if (c->state == CONNECTED) {
        o.SSL_shutdown(c->ssl);
        flush(c);
    }
    c->state = CLOSED;
    return noErr;
}
DX_FN(SSLClose);

/* The server's certificates, for programs that judge them themselves. */
static OSStatus d_SSLCopyPeerTrust(struct ssl_context *c, const void **trust) {
    if (!c || !trust) return PARAM;
    *trust = NULL;
    /* A server's list of its client's certificates is without the first. */
    const void *chain = o.SSL_get_peer_cert_chain(c->ssl);
    void *first = c->server ? o.SSL_get1_peer_certificate(c->ssl) : NULL;
    int lead = first != NULL, n = lead + (chain ? o.OPENSSL_sk_num(chain) : 0);
    if (n <= 0) return noErr;
    const void *(*certificate)(const void *, const void *) = dx_registry_lookup("_SecCertificateCreateWithData");
    const void *(*policy)(Boolean, const void *) = dx_registry_lookup("_SecPolicyCreateSSL");
    OSStatus (*create)(const void *, const void *, const void **) = dx_registry_lookup("_SecTrustCreateWithCertificates");
    const void **all = calloc((size_t)n, sizeof *all);
    CFIndex made = 0;
    for (int i = 0; all && i < n; i++) {
        const void *x509 = i < lead ? first : o.OPENSSL_sk_value(chain, i - lead);
        uint8_t *der = NULL;
        int length = o.i2d_X509(x509, NULL);
        uint8_t *at = der = length > 0 ? malloc((size_t)length) : NULL;
        if (!der) break;
        o.i2d_X509(x509, &at);
        const void *data = d_CFDataCreate(NULL, der, length);
        if ((all[made] = certificate(NULL, data))) made++;
        d_CFRelease(data);
        free(der);
    }
    if (first) o.X509_free(first);
    const void *list = made == n ? d_CFArrayCreate(NULL, all, made, &d_kCFTypeArrayCallBacks) : NULL;
    const void *name = c->name ? d_CFStringCreateWithBytes(NULL, (const uint8_t *)c->name, (CFIndex)strlen(c->name), kCFStringEncodingUTF8, false) : NULL;
    const void *rule = policy(!c->server, name);
    OSStatus status = list ? create(list, rule, trust) : ALLOCATE;
    for (CFIndex i = 0; i < made; i++) d_CFRelease(all[i]);
    free(all);
    if (list) d_CFRelease(list);
    if (name) d_CFRelease(name);
    if (rule) d_CFRelease(rule);
    return status;
}
DX_FN(SSLCopyPeerTrust);
static OSStatus d_SSLCopyPeerCertificates(struct ssl_context *c, const struct cf_array **certificates) {
    const void *trust = NULL;
    if (!certificates) return PARAM;
    *certificates = NULL;
    OSStatus status = d_SSLCopyPeerTrust(c, &trust);
    if (status || !trust) return status;
    CFIndex (*count)(const void *) = dx_registry_lookup("_SecTrustGetCertificateCount");
    const void *(*at)(const void *, CFIndex) = dx_registry_lookup("_SecTrustGetCertificateAtIndex");
    CFIndex n = count(trust);
    const void **all = calloc((size_t)n + 1, sizeof *all);
    for (CFIndex i = 0; all && i < n; i++) all[i] = at(trust, i);
    if (all) *certificates = d_CFArrayCreate(NULL, all, n, &d_kCFTypeArrayCallBacks);
    free(all);
    d_CFRelease(trust);
    return *certificates ? noErr : ALLOCATE;
}
DX_FN(SSLCopyPeerCertificates);
