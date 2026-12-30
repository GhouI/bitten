/* Certificates, keys and identities to and from files: PEM, DER, PKCS#8
 * and PKCS#12, read and written by the host's OpenSSL. */
#include <string.h>

#include "access.h"
#include "crypto.h"
#include "keychain.h"

enum {
    UNKNOWN_FORMAT = -25257, UNSUPPORTED_FORMAT = -25256, PASSPHRASE_REQUIRED = -25260, MAC_VERIFY_FAILED = -25264, AUTH_FAILED = -25293,
    DECODE = -26275,
};
enum format { FORMAT_UNKNOWN, FORMAT_OPENSSL, FORMAT_BSAFE = 3, FORMAT_WRAPPED_PKCS8 = 5, FORMAT_X509 = 9, FORMAT_PEM_SEQUENCE = 10, FORMAT_PKCS12 = 12 };
enum type { TYPE_UNKNOWN, TYPE_PRIVATE_KEY, TYPE_PUBLIC_KEY, TYPE_CERTIFICATE = 4, TYPE_AGGREGATE = 5 };
enum { PEM_ARMOUR = 1 };

/* The start of both kinds of key parameters. */
struct parameters { uint32_t version, flags; const void *passphrase; };

/* A passphrase is text or its bytes; one that is not given is NULL. */
static char *passphrase(const void *given) {
    if (sec_is(given, CF_DATA)) return strndup((const char *)d_CFDataGetBytePtr(given), (size_t)d_CFDataGetLength(given));
    if (!sec_is(given, CF_STRING)) return NULL;
    CFIndex most = d_CFStringGetMaximumSizeForEncoding(d_CFStringGetLength(CF_STR(given)), CF_UTF8) + 1;
    char *text = malloc((size_t)most);
    if (text && d_CFStringGetCString(CF_STR(given), text, most, CF_UTF8)) return text;
    free(text);
    return NULL;
}
static void forget(char *text) {
    if (text) explicit_bzero(text, strlen(text));
    free(text);
}
struct secret { const char *text; bool asked; };
static int give(char *buffer, int size, int writing, void *context) {
    struct secret *s = context;
    s->asked = true;
    size_t n = s->text ? strlen(s->text) : 0;
    if (!n || n > (size_t)size) return -1;
    memcpy(buffer, s->text, n);
    return (int)n;
}

static struct sec_certificate *certificate(const struct crypto *h, const void *x509) {
    struct cf_data *der = x509 ? crypto_der(h->i2d_X509, x509) : NULL;
    struct sec_certificate *c = der ? d_SecCertificateCreateWithData(NULL, der) : NULL;
    d_CFRelease(der);
    return c;
}
static void collect(struct cf_array *into, const void *object) {
    if (object) d_CFArrayAppendValue(into, object);
    d_CFRelease(object);
}

/* ---- PKCS#12 ---- */

struct bundle { struct sec_identity *identity; struct cf_array *others; struct cf_string *name; };
static int32_t open_bundle(const struct cf_data *data, const char *password, struct bundle *out) {
    const struct crypto *h = crypto_host();
    *out = (struct bundle){0};
    if (!h) return SEC_UNIMPLEMENTED;
    const uint8_t *der = d_CFDataGetBytePtr(data);
    void *p12 = h->d2i_PKCS12(NULL, &der, d_CFDataGetLength(data)), *pkey = NULL, *x509 = NULL, *more = NULL;
    if (!p12) { h->ERR_clear_error(); return UNKNOWN_FORMAT; }
    if (!password) password = "";
    int32_t status = h->PKCS12_verify_mac(p12, password, -1) == 1 ? 0 : *password ? AUTH_FAILED : PASSPHRASE_REQUIRED;
    /* Files of before 2023 are often under ciphers that OpenSSL keeps apart. */
    if (!status && h->PKCS12_parse(p12, password, &pkey, &x509, &more) != 1 &&
        (!h->OSSL_PROVIDER_try_load(NULL, "legacy", 1) || h->PKCS12_parse(p12, password, &pkey, &x509, &more) != 1)) status = DECODE;
    if (!status) {
        out->others = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
        struct sec_certificate *leaf = certificate(h, x509);
        int length = 0;
        const char *alias = x509 ? h->X509_alias_get0(x509, &length) : NULL;
        if (alias) out->name = d_CFStringCreateWithBytes(NULL, (const uint8_t *)alias, length, CF_UTF8, false);
        struct sec_key *key = sec_key_new(pkey, true);
        if (leaf && out->name) leaf->label = (struct cf_string *)d_CFRetain(out->name);
        if (key && out->name) key->label = (struct cf_string *)d_CFRetain(out->name);
        if (leaf && key) out->identity = d_SecIdentityCreate(NULL, leaf, key);
        d_CFRelease(leaf);
        d_CFRelease(key);
        for (int i = 0; more && i < h->OPENSSL_sk_num(more); i++) collect(out->others, certificate(h, h->OPENSSL_sk_value(more, i)));
    }
    h->X509_free(x509);
    for (int i = 0; more && i < h->OPENSSL_sk_num(more); i++) h->X509_free(h->OPENSSL_sk_value(more, i));
    if (more) h->OPENSSL_sk_free(more);
    h->PKCS12_free(p12);
    h->ERR_clear_error();
    return status;
}
static void close_bundle(struct bundle *b) {
    d_CFRelease(b->identity);
    d_CFRelease(b->others);
    d_CFRelease(b->name);
}
static int32_t store(const void *keychain, const void *object) {
    struct cf_dict *item = sec_dict();
    sec_set(item, "v_Ref", object);
    sec_set(item, "u_Keychain", keychain);
    int32_t status = d_SecItemAdd(item, NULL);
    d_CFRelease(item);
    return status;
}

/* What is in the file goes to a keychain, the login one unless another is
 * named, or stays with the program if it says so. */
static int32_t d_SecPKCS12Import(const struct cf_data *data, const struct cf_dict *options, struct cf_array **out) {
    if (out) *out = NULL;
    if (!out || !sec_is(data, CF_DATA)) return SEC_PARAM;
    const void *given = sec_get(options, "passphrase"), *keychain = sec_get(options, "keychain");
    char *password = passphrase(given);
    struct bundle b;
    int32_t status = open_bundle(data, password, &b);
    forget(password);
    if (status) return status == UNKNOWN_FORMAT ? DECODE : status;
    struct cf_array *items = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    if (b.identity && !sec_yes(options, "memory")) {
        status = store(keychain, b.identity);
        if (status == DUPLICATE_ITEM) status = 0; /* the one that is there is this one */
    }
    if (b.identity && !status) {
        struct cf_array *chain = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
        d_CFArrayAppendValue(chain, b.identity->certificate);
        for (CFIndex i = 0; i < d_CFArrayGetCount(b.others); i++) d_CFArrayAppendValue(chain, d_CFArrayGetValueAtIndex(b.others, i));
        int32_t (*make)(const void *, const void *, const void **) = dx_registry_lookup("_SecTrustCreateWithCertificates");
        const void *(*basic)(void) = dx_registry_lookup("_SecPolicyCreateBasicX509"), *policy = basic(), *trust = NULL;
        make(chain, policy, &trust);
        struct cf_dict *item = sec_dict();
        struct cf_data *hash = sec_key_hash(b.identity->key->pkey);
        sec_set(item, "identity", b.identity);
        sec_set(item, "chain", chain);
        sec_set(item, "trust", trust);
        sec_set(item, "label", b.name);
        sec_set(item, "keyid", hash);
        d_CFArrayAppendValue(items, item);
        d_CFRelease(hash);
        d_CFRelease(item);
        d_CFRelease(trust);
        d_CFRelease(policy);
        d_CFRelease(chain);
    }
    close_bundle(&b);
    if (status) d_CFRelease(items);
    else *out = items;
    return status;
}
DX_FN(SecPKCS12Import);

/* ---- importing ---- */

static struct sec_key *private_key(const struct crypto *h, const void *text, size_t length, struct secret *secret) {
    void *bio = h->BIO_new_mem_buf(text, (int)length), *pkey = bio ? h->PEM_read_bio_PrivateKey(bio, NULL, give, secret) : NULL;
    h->BIO_free(bio);
    return sec_key_new(pkey, true);
}
/* Each block between BEGIN and END lines. */
static int32_t import_pem(const struct crypto *h, const char *text, size_t length, struct secret *secret, struct cf_array *found) {
    const char *end = text + length;
    int32_t status = 0;
    for (const char *at = text; !status && (at = memmem(at, (size_t)(end - at), "-----BEGIN ", 11));) {
        const char *stop = memmem(at, (size_t)(end - at), "-----END ", 9);
        const char *line = stop ? memchr(stop, '\n', (size_t)(end - stop)) : NULL;
        size_t size = (size_t)((line ? line + 1 : end) - at);
        char *name = NULL, *header = NULL;
        uint8_t *der = NULL;
        long n = 0;
        void *bio = h->BIO_new_mem_buf(at, (int)size);
        if (h->PEM_read_bio(bio, &name, &header, &der, &n) != 1) status = UNKNOWN_FORMAT;
        else {
            const uint8_t *p = der;
            const void *object = NULL;
            if (strstr(name, "PRIVATE KEY")) object = private_key(h, at, size, secret);
            else if (!strcmp(name, "PUBLIC KEY")) object = sec_key_new(h->d2i_PUBKEY(NULL, &p, n), false);
            else if (!strcmp(name, "RSA PUBLIC KEY")) object = sec_key_new(h->d2i_PublicKey(CRYPTO_RSA, NULL, &p, n), false);
            else if (!strcmp(name, "CERTIFICATE") || !strcmp(name, "X509 CERTIFICATE")) {
                struct cf_data *data = d_CFDataCreate(NULL, der, n);
                object = d_SecCertificateCreateWithData(NULL, data);
                d_CFRelease(data);
            }
            if (!object) status = secret->asked ? secret->text ? AUTH_FAILED : PASSPHRASE_REQUIRED : UNKNOWN_FORMAT;
            collect(found, object);
        }
        h->BIO_free(bio);
        if (name) h->CRYPTO_free(name, "", 0);
        if (header) h->CRYPTO_free(header, "", 0);
        if (der) h->CRYPTO_free(der, "", 0);
        at += size;
    }
    return status ? status : d_CFArrayGetCount(found) ? 0 : UNKNOWN_FORMAT;
}
static int32_t import_der(const struct crypto *h, const struct cf_data *data, struct secret *secret, int *format, struct cf_array *found) {
    const uint8_t *bytes = d_CFDataGetBytePtr(data), *p = bytes;
    long n = d_CFDataGetLength(data);
    void *x509 = h->d2i_X509(NULL, &p, n), *pkey = NULL;
    if (x509) {
        h->X509_free(x509);
        *format = FORMAT_X509;
        collect(found, d_SecCertificateCreateWithData(NULL, data));
        return d_CFArrayGetCount(found) ? 0 : UNKNOWN_FORMAT;
    }
    struct bundle b;
    int32_t status = open_bundle(data, secret->text, &b);
    if (status != UNKNOWN_FORMAT) {
        *format = FORMAT_PKCS12;
        if (!status && b.identity) d_CFArrayAppendValue(found, b.identity);
        for (CFIndex i = 0; !status && i < d_CFArrayGetCount(b.others); i++) d_CFArrayAppendValue(found, d_CFArrayGetValueAtIndex(b.others, i));
        close_bundle(&b);
        return status;
    }
    *format = FORMAT_OPENSSL;
    p = bytes;
    if ((pkey = h->d2i_PUBKEY(NULL, &p, n))) { collect(found, sec_key_new(pkey, false)); return 0; }
    p = bytes;
    if ((pkey = h->d2i_PublicKey(CRYPTO_RSA, NULL, &p, n))) { *format = FORMAT_BSAFE; collect(found, sec_key_new(pkey, false)); return 0; }
    p = bytes;
    if ((pkey = h->d2i_AutoPrivateKey(NULL, &p, n))) { collect(found, sec_key_new(pkey, true)); return 0; }
    void *bio = h->BIO_new_mem_buf(bytes, (int)n);
    pkey = h->d2i_PKCS8PrivateKey_bio(bio, NULL, give, secret);
    h->BIO_free(bio);
    *format = FORMAT_WRAPPED_PKCS8;
    if (!pkey) return secret->asked ? secret->text ? AUTH_FAILED : PASSPHRASE_REQUIRED : UNKNOWN_FORMAT;
    collect(found, sec_key_new(pkey, true));
    return 0;
}
/* The format and type are what the program expects, and then what was found. */
static int32_t d_SecItemImport(const struct cf_data *data, const void *filename, int *format, int *type, uint32_t flags,
                               const struct parameters *parameters, const void *keychain, struct cf_array **out) {
    if (out) *out = NULL;
    const struct crypto *h = crypto_host();
    if (!sec_is(data, CF_DATA) || d_CFDataGetLength(data) > INT_MAX) return SEC_PARAM;
    if (!h) return SEC_UNIMPLEMENTED;
    char *password = parameters ? passphrase(parameters->passphrase) : NULL;
    struct secret secret = {password, false};
    struct cf_array *found = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    const char *text = (const char *)d_CFDataGetBytePtr(data);
    size_t length = (size_t)d_CFDataGetLength(data);
    int got = FORMAT_PEM_SEQUENCE;
    int32_t status = length && memmem(text, length, "-----BEGIN ", 11) ? import_pem(h, text, length, &secret, found)
                                                                      : import_der(h, data, &secret, &got, found);
    h->ERR_clear_error();
    forget(password);
    CFIndex n = d_CFArrayGetCount(found);
    const void *first = n ? d_CFArrayGetValueAtIndex(found, 0) : NULL;
    int kind = n != 1 || sec_is(first, CF_SEC_IDENTITY) ? TYPE_AGGREGATE
             : sec_is(first, CF_SEC_CERTIFICATE) ? TYPE_CERTIFICATE : ((const struct sec_key *)first)->private ? TYPE_PRIVATE_KEY : TYPE_PUBLIC_KEY;
    if (got == FORMAT_PEM_SEQUENCE && n == 1) got = kind == TYPE_CERTIFICATE ? FORMAT_X509 : FORMAT_OPENSSL;
    if (!status && type && *type != TYPE_UNKNOWN && *type != kind) status = UNKNOWN_FORMAT;
    bool any = false, known = false;
    for (CFIndex i = 0; !status && keychain && i < n; i++) {
        int32_t one = store(keychain, d_CFArrayGetValueAtIndex(found, i));
        if (one == DUPLICATE_ITEM) known = true;
        else if (one) status = one;
        else any = true;
    }
    if (!status && known && !any) status = DUPLICATE_ITEM;
    if (!status) {
        if (format) *format = got;
        if (type) *type = kind;
        if (out) *out = (struct cf_array *)d_CFRetain(found);
    }
    d_CFRelease(found);
    return status;
}
DX_FN(SecItemImport);
DX_EXPORT("_SecKeychainItemImport", d_SecItemImport);

/* ---- exporting ---- */

static struct cf_data *wrapped(const struct crypto *h, const struct sec_key *key, const char *password) {
    void *bio = h->BIO_new(h->BIO_s_mem());
    bool ok = h->i2d_PKCS8PrivateKey_bio(bio, key->pkey, h->EVP_aes_256_cbc(), password, (int)strlen(password), NULL, NULL) == 1;
    struct cf_data *data = crypto_drain(bio);
    if (ok) return data;
    d_CFRelease(data);
    return NULL;
}
/* One certificate or key, and what its PEM block is called. */
static int32_t encode(const struct crypto *h, const void *object, int format, const char *password, struct cf_data **data, const char **name) {
    if (sec_is(object, CF_SEC_CERTIFICATE)) {
        if (format != FORMAT_UNKNOWN && format != FORMAT_X509 && format != FORMAT_PEM_SEQUENCE) return UNSUPPORTED_FORMAT;
        *data = (struct cf_data *)d_CFRetain(((const struct sec_certificate *)object)->der);
        *name = "CERTIFICATE";
        return 0;
    }
    if (!sec_is(object, CF_SEC_KEY)) return SEC_PARAM;
    const struct sec_key *key = object;
    bool rsa = h->EVP_PKEY_get_base_id(key->pkey) == CRYPTO_RSA;
    int32_t refused = sec_key_allows(key, format == FORMAT_WRAPPED_PKCS8 ? "ACLAuthorizationExportWrapped" : "ACLAuthorizationExportClear");
    if (refused) return refused;
    if (format == FORMAT_WRAPPED_PKCS8) {
        if (!key->private) return UNSUPPORTED_FORMAT;
        if (!password || !*password) return PASSPHRASE_REQUIRED;
        *data = wrapped(h, key, password);
        *name = "ENCRYPTED PRIVATE KEY";
    } else if (format == FORMAT_BSAFE && !key->private && rsa) {
        *data = crypto_der(h->i2d_PublicKey, key->pkey);
        *name = "RSA PUBLIC KEY";
    } else if (format == FORMAT_UNKNOWN || format == FORMAT_OPENSSL || format == FORMAT_PEM_SEQUENCE) {
        *data = crypto_der(key->private ? h->i2d_PrivateKey : h->i2d_PUBKEY, key->pkey);
        *name = !key->private ? "PUBLIC KEY" : rsa ? "RSA PRIVATE KEY" : h->EVP_PKEY_get_base_id(key->pkey) == CRYPTO_EC ? "EC PRIVATE KEY" : "DSA PRIVATE KEY";
    } else return UNSUPPORTED_FORMAT;
    return *data ? 0 : UNSUPPORTED_FORMAT;
}
/* One identity, and any certificates given with it. */
static int32_t make_bundle(const struct crypto *h, const struct cf_array *items, const char *password, struct cf_data **data) {
    const struct sec_identity *identity = NULL;
    void *others = h->OPENSSL_sk_new_null();
    int32_t status = password && *password ? 0 : PASSPHRASE_REQUIRED;
    for (CFIndex i = 0; !status && i < d_CFArrayGetCount(items); i++) {
        const void *item = d_CFArrayGetValueAtIndex(items, i);
        if (sec_is(item, CF_SEC_IDENTITY) && !identity) identity = item;
        else if (sec_is(item, CF_SEC_CERTIFICATE)) h->OPENSSL_sk_push(others, sec_certificate_x509(item));
        else status = UNSUPPORTED_FORMAT; /* OpenSSL writes one key to a file */
    }
    if (!status && !identity && !h->OPENSSL_sk_num(others)) status = SEC_PARAM;
    if (!status && identity) status = sec_key_allows(identity->key, "ACLAuthorizationExportWrapped");
    if (!status) {
        char name[256] = "";
        struct cf_string *label = !identity ? NULL : identity->certificate->label ? (struct cf_string *)d_CFRetain(identity->certificate->label)
                                                                                  : d_SecCertificateCopySubjectSummary(identity->certificate);
        if (label) d_CFStringGetCString(CF_STR(label), name, sizeof name, CF_UTF8);
        d_CFRelease(label);
        void *x509 = identity ? sec_certificate_x509(identity->certificate) : NULL;
        void *p12 = h->PKCS12_create(password, *name ? name : NULL, identity ? identity->key->pkey : NULL, x509, others, 0, 0, 0, 0, 0);
        *data = p12 ? crypto_der(h->i2d_PKCS12, p12) : NULL;
        if (!*data) status = UNSUPPORTED_FORMAT;
        h->PKCS12_free(p12);
        h->X509_free(x509);
    }
    for (int i = 0; i < h->OPENSSL_sk_num(others); i++) h->X509_free(h->OPENSSL_sk_value(others, i));
    h->OPENSSL_sk_free(others);
    return status;
}
static int32_t d_SecItemExport(const void *what, int format, uint32_t flags, const struct parameters *parameters, struct cf_data **out) {
    if (out) *out = NULL;
    const struct crypto *h = crypto_host();
    if (!out || !what) return SEC_PARAM;
    if (!h) return SEC_UNIMPLEMENTED;
    struct cf_array *items = sec_is(what, CF_ARRAY) ? (struct cf_array *)d_CFRetain(what) : d_CFArrayCreate(NULL, &what, 1, &d_kCFTypeArrayCallBacks);
    CFIndex n = d_CFArrayGetCount(items);
    char *password = parameters ? passphrase(parameters->passphrase) : NULL;
    int32_t status = n ? 0 : SEC_PARAM;
    bool pem = (flags & PEM_ARMOUR) || format == FORMAT_PEM_SEQUENCE || (format == FORMAT_UNKNOWN && n > 1);
    if (status) goto done;
    if (format == FORMAT_PKCS12) {
        status = make_bundle(h, items, password, out);
        if (!status && (flags & PEM_ARMOUR)) {
            void *bio = h->BIO_new(h->BIO_s_mem());
            h->PEM_write_bio(bio, "PKCS12", "", d_CFDataGetBytePtr(*out), d_CFDataGetLength(*out));
            d_CFRelease(*out);
            *out = crypto_drain(bio);
        }
        goto done;
    }
    if (!pem && n > 1) { status = SEC_PARAM; goto done; }
    void *bio = pem ? h->BIO_new(h->BIO_s_mem()) : NULL;
    for (CFIndex i = 0; !status && i < n; i++) {
        const void *item = d_CFArrayGetValueAtIndex(items, i);
        const struct sec_identity *identity = sec_is(item, CF_SEC_IDENTITY) ? item : NULL;
        if (identity && !pem) { status = UNSUPPORTED_FORMAT; break; }
        const void *parts[] = {identity ? (const void *)identity->certificate : item, identity ? identity->key : NULL};
        for (int k = 0; !status && k < 2 && parts[k]; k++) {
            struct cf_data *data = NULL;
            const char *name = NULL;
            if ((status = encode(h, parts[k], format, password, &data, &name))) break;
            if (!pem) { *out = data; break; }
            h->PEM_write_bio(bio, name, "", d_CFDataGetBytePtr(data), d_CFDataGetLength(data));
            d_CFRelease(data);
        }
    }
    if (bio && !status) *out = crypto_drain(bio);
    else if (bio) h->BIO_free(bio);
done:
    h->ERR_clear_error();
    forget(password);
    d_CFRelease(items);
    return status;
}
DX_FN(SecItemExport);
DX_EXPORT("_SecKeychainItemExport", d_SecItemExport);
