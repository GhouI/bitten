/* SecKey: RSA and elliptic curve keys, held by the host's OpenSSL. Their
 * external representation is Apple's documented one: PKCS#1 for RSA, and for
 * a curve the point 04 || X || Y, followed by K when private. There is no
 * Secure Enclave, so a key asked to live in one cannot be made. */
#include <pthread.h>
#include <string.h>

#include "access.h"
#include "crypto.h"
#include "keychain.h"

enum { NUMBER_INT = 9, VERIFY_FAILED = -67808 };

/* ---- the object ---- */

static void key_destroy(void *object) {
    struct sec_key *key = object;
    crypto_host()->EVP_PKEY_free(key->pkey);
    d_CFRelease(key->label);
    d_CFRelease(key->tag);
    d_CFRelease(key->access);
    d_CFRelease(key->reference);
}
static Boolean key_equal(const void *left, const void *right) {
    const struct sec_key *a = left, *b = right;
    return a->private == b->private && crypto_host()->EVP_PKEY_eq(a->pkey, b->pkey) == 1;
}
static CFHashCode key_hash(const void *object) {
    const struct sec_key *key = object;
    struct cf_data *hash = sec_key_hash(key->pkey);
    CFHashCode code = d_CFHash(hash);
    d_CFRelease(hash);
    return code;
}
static const struct cf_ops key_ops = {.destroy = key_destroy, .equal = key_equal, .hash = key_hash};
CF_TYPE_ID(SecKey, CF_SEC_KEY);

struct sec_key *sec_key_new(void *pkey, bool private) {
    if (!pkey) return NULL;
    struct sec_key *key = cf_alloc(NULL, sizeof *key, CF_SEC_KEY, &key_ops);
    if (!key) { crypto_host()->EVP_PKEY_free(pkey); return NULL; }
    key->pkey = pkey;
    key->private = private;
    return key;
}
static pthread_mutex_t access_lock = PTHREAD_MUTEX_INITIALIZER;
struct cf_data *sec_key_access(const struct sec_key *key) {
    pthread_mutex_lock(&access_lock);
    struct cf_data *access = key->access ? (struct cf_data *)d_CFRetain(key->access) : NULL;
    pthread_mutex_unlock(&access_lock);
    return access;
}
void sec_key_set_access(const struct sec_key *key, const struct cf_data *access) {
    pthread_mutex_lock(&access_lock);
    struct cf_data *old = key->access;
    ((struct sec_key *)key)->access = access ? (struct cf_data *)d_CFRetain(access) : NULL;
    pthread_mutex_unlock(&access_lock);
    d_CFRelease(old);
}
const struct cf_string *sec_key_type(const struct sec_key *key) {
    int kind = crypto_host()->EVP_PKEY_get_base_id(key->pkey);
    return d___CFStringMakeConstantString(kind == CRYPTO_RSA ? "42" : kind == CRYPTO_EC ? "73" : "43" /* DSA */);
}

/* ---- representations ---- */

static size_t der(uint8_t *out, uint8_t tag, const void *content, size_t length) {
    size_t n = 0;
    out[n++] = tag;
    if (length > 0xff) { out[n++] = 0x82; out[n++] = (uint8_t)(length >> 8); }
    else if (length > 0x7f) out[n++] = 0x81;
    out[n++] = (uint8_t)length;
    memmove(out + n, content, length);
    return n + length;
}
static const struct curve { size_t field, oid_length; uint8_t oid[10]; const char *name; } curves[] = {
    {32, 10, {0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07}, "P-256"},
    {48, 7, {0x06, 0x05, 0x2b, 0x81, 0x04, 0x00, 0x22}, "P-384"},
    {66, 7, {0x06, 0x05, 0x2b, 0x81, 0x04, 0x00, 0x23}, "P-521"},
};
/* Puts what the point (and K) say in the encodings OpenSSL reads. */
static void *curve_key(const struct crypto *h, const uint8_t *bytes, size_t length, bool private) {
    const struct curve *c = curves;
    while (c < curves + 3 && length != 1 + c->field * (private ? 3 : 2)) c++;
    if (c == curves + 3 || bytes[0] != 4) return NULL;
    uint8_t point[136], body[400], whole[400], part[160];
    size_t point_length = 1 + 2 * c->field, n = 0;
    point[0] = 0; /* no unused bits */
    memcpy(point + 1, bytes, point_length);
    const uint8_t *at = whole;
    if (private) {
        static const uint8_t version[] = {0x02, 0x01, 0x01};
        memcpy(body, version, 3);
        n = 3 + der(body + 3, 0x04, bytes + point_length, c->field);
        n += der(body + n, 0xa0, c->oid, c->oid_length);
        size_t bits = der(part, 0x03, point, point_length + 1);
        n += der(body + n, 0xa1, part, bits);
        void *pkey = h->d2i_AutoPrivateKey(NULL, &at, (long)der(whole, 0x30, body, n));
        explicit_bzero(body, sizeof body);
        explicit_bzero(whole, sizeof whole);
        return pkey;
    }
    static const uint8_t ec_public_key[] = {0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01};
    memcpy(part, ec_public_key, sizeof ec_public_key);
    memcpy(part + sizeof ec_public_key, c->oid, c->oid_length);
    n = der(body, 0x30, part, sizeof ec_public_key + c->oid_length);
    n += der(body + n, 0x03, point, point_length + 1);
    return h->d2i_PUBKEY(NULL, &at, (long)der(whole, 0x30, body, n));
}
struct sec_key *sec_key_with_data(const struct cf_data *data, int kind, bool private) {
    const struct crypto *h = crypto_host();
    if (!h) return NULL;
    const uint8_t *bytes = d_CFDataGetBytePtr(data);
    long length = d_CFDataGetLength(data);
    void *pkey = NULL;
    if (kind == CRYPTO_EC) pkey = length > 0 ? curve_key(h, bytes, (size_t)length, private) : NULL;
    else pkey = private ? h->d2i_AutoPrivateKey(NULL, &bytes, length) : h->d2i_PublicKey(CRYPTO_RSA, NULL, &bytes, length);
    h->ERR_clear_error();
    if (pkey && h->EVP_PKEY_get_base_id(pkey) != kind) { h->EVP_PKEY_free(pkey); pkey = NULL; }
    return sec_key_new(pkey, private);
}
struct cf_data *sec_key_data(const struct sec_key *key) {
    const struct crypto *h = crypto_host();
    int kind = h->EVP_PKEY_get_base_id(key->pkey);
    if (kind != CRYPTO_RSA && kind != CRYPTO_EC) return NULL;
    if (kind == CRYPTO_RSA && key->private) return crypto_der(h->i2d_PrivateKey, key->pkey);
    struct cf_data *public = crypto_der(h->i2d_PublicKey, key->pkey);
    if (!key->private || !public) return public;
    size_t length = (size_t)d_CFDataGetLength(public), field = (length - 1) / 2;
    uint8_t bytes[200];
    void *secret = NULL;
    struct cf_data *data = NULL;
    if (length + field <= sizeof bytes && h->EVP_PKEY_get_bn_param(key->pkey, "priv", &secret) == 1) {
        memcpy(bytes, d_CFDataGetBytePtr(public), length);
        if (h->BN_bn2binpad(secret, bytes + length, (int)field) == (int)field) data = d_CFDataCreate(NULL, bytes, (CFIndex)(length + field));
        explicit_bzero(bytes, sizeof bytes);
    }
    h->BN_clear_free(secret);
    d_CFRelease(public);
    return data;
}
struct cf_data *sec_key_hash(const void *pkey) {
    const struct crypto *h = crypto_host();
    struct cf_data *public = crypto_der(h->i2d_PublicKey, pkey), *hash = NULL;
    uint8_t digest[64];
    unsigned length = 0;
    if (public && h->EVP_Digest(d_CFDataGetBytePtr(public), (size_t)d_CFDataGetLength(public), digest, &length, h->EVP_get_digestbyname("SHA1"), NULL))
        hash = d_CFDataCreate(NULL, digest, length);
    d_CFRelease(public);
    return hash;
}
static struct cf_data *d_SecKeyCopyExternalRepresentation(const struct sec_key *key, struct cf_error **error) {
    if (error) *error = NULL;
    int32_t refused = sec_is(key, CF_SEC_KEY) ? sec_key_allows(key, "ACLAuthorizationExportClear") : 0;
    if (refused) {
        security_error(error, refused, "The key's access list does not let this program export it.");
        return NULL;
    }
    struct cf_data *data = sec_is(key, CF_SEC_KEY) ? sec_key_data(key) : NULL;
    if (!data) security_error(error, SEC_PARAM, "The key has no external representation.");
    return data;
}
DX_FN(SecKeyCopyExternalRepresentation);

/* ---- making keys ---- */

/* Sizes and types may be numbers or their digits. */
static int integer(const void *value) {
    int n = 0;
    char digits[16];
    if (!value) return 0;
    if (d_CFGetTypeID(value) == CF_NUMBER) d_CFNumberGetValue(value, NUMBER_INT, &n);
    else if (d_CFGetTypeID(value) == CF_STRING && d_CFStringGetCString(CF_STR(value), digits, sizeof digits, CF_UTF8)) n = atoi(digits);
    return n;
}
static int kind_of(const struct cf_dict *attributes) {
    int type = integer(sec_get(attributes, "type"));
    return type == 42 ? CRYPTO_RSA : type == 73 ? CRYPTO_EC : 0;
}
/* False when what is given for an access list is not one. */
static bool name(struct sec_key *key, const struct cf_dict *all, const char *part) {
    const struct cf_dict *own = sec_get(all, part);
    const void *label = sec_get(own, "labl"), *tag = sec_get(own, "atag");
    if (!label) label = sec_get(all, "labl");
    if (!tag) tag = sec_get(all, "atag");
    key->label = label ? (struct cf_string *)d_CFRetain(label) : NULL;
    key->tag = tag ? (struct cf_data *)d_CFRetain(tag) : NULL;
    key->permanent = sec_get(own, "perm") ? sec_yes(own, "perm") : sec_yes(all, "perm");
    const void *access = sec_get(own, "acls") ? sec_get(own, "acls") : sec_get(all, "acls");
    if (sec_is(access, CF_SEC_ACCESS)) key->access = sec_access_data(access);
    return !access || key->access;
}
static struct sec_key *d_SecKeyCreateRandomKey(const struct cf_dict *attributes, struct cf_error **error) {
    if (error) *error = NULL;
    const struct crypto *h = crypto_host();
    int kind = attributes ? kind_of(attributes) : 0, bits = integer(sec_get(attributes, "bsiz"));
    if (sec_get(attributes, "tkid") || !h) {
        security_error(error, SEC_UNIMPLEMENTED, h ? "This machine has no Secure Enclave or token to make the key in." : "Keys need OpenSSL 3.");
        return NULL;
    }
    void *pkey = NULL;
    if (kind == CRYPTO_RSA && bits >= 1024 && bits <= 8192) pkey = h->EVP_PKEY_Q_keygen(NULL, NULL, "RSA", (size_t)bits);
    else if (kind == CRYPTO_EC && (bits == 256 || bits == 384 || bits == 521))
        pkey = h->EVP_PKEY_Q_keygen(NULL, NULL, "EC", curves[bits == 256 ? 0 : bits == 384 ? 1 : 2].name);
    h->ERR_clear_error();
    struct sec_key *key = sec_key_new(pkey, true);
    if (!key) {
        security_error(error, SEC_PARAM, "Keys of this type and size cannot be made.");
        return NULL;
    }
    if (!name(key, attributes, "private")) {
        security_error(error, SEC_PARAM, "The access list is not one.");
        d_CFRelease(key);
        return NULL;
    }
    if (key->permanent) {
        struct cf_dict *item = sec_dict();
        sec_set(item, "class", d___CFStringMakeConstantString("keys"));
        sec_set(item, "v_Ref", key);
        int32_t status = d_SecItemAdd(item, NULL);
        d_CFRelease(item);
        if (status) {
            security_error(error, status, "The key could not be stored.");
            d_CFRelease(key);
            return NULL;
        }
    }
    return key;
}
DX_FN(SecKeyCreateRandomKey);
static struct sec_key *d_SecKeyCreateWithData(const struct cf_data *data, const struct cf_dict *attributes, struct cf_error **error) {
    if (error) *error = NULL;
    int kind = attributes ? kind_of(attributes) : 0, class = sec_get(attributes, "kcls") ? integer(sec_get(attributes, "kcls")) : -1;
    struct sec_key *key = kind && data && (class == 0 || class == 1) ? sec_key_with_data(data, kind, class == 1) : NULL;
    if (key && !name(key, attributes, "none")) {
        d_CFRelease(key);
        key = NULL;
    }
    if (!key) security_error(error, SEC_PARAM, "The data is not a key of this type, or the access list is not one.");
    return key;
}
DX_FN(SecKeyCreateWithData);
static struct sec_key *d_SecKeyCopyPublicKey(const struct sec_key *key) {
    const struct crypto *h = crypto_host();
    if (!sec_is(key, CF_SEC_KEY)) return NULL;
    if (!key->private) return (struct sec_key *)d_CFRetain(key);
    struct cf_data *data = crypto_der(h->i2d_PUBKEY, key->pkey);
    if (!data) return NULL;
    const uint8_t *at = d_CFDataGetBytePtr(data);
    struct sec_key *public = sec_key_new(h->d2i_PUBKEY(NULL, &at, d_CFDataGetLength(data)), false);
    d_CFRelease(data);
    return public;
}
DX_FN(SecKeyCopyPublicKey);
static size_t d_SecKeyGetBlockSize(const struct sec_key *key) {
    if (!sec_is(key, CF_SEC_KEY)) return 0;
    const struct crypto *h = crypto_host();
    return h->EVP_PKEY_get_base_id(key->pkey) == CRYPTO_RSA ? (size_t)h->EVP_PKEY_get_size(key->pkey) : ((size_t)h->EVP_PKEY_get_bits(key->pkey) + 7) / 8;
}
DX_FN(SecKeyGetBlockSize);

static const void *boolean(bool yes) { return yes ? d_kCFBooleanTrue : d_kCFBooleanFalse; }
struct cf_dict *d_SecKeyCopyAttributes(const struct sec_key *key) {
    if (!sec_is(key, CF_SEC_KEY)) return NULL;
    const struct crypto *h = crypto_host();
    struct cf_dict *all = sec_dict();
    int bits = h->EVP_PKEY_get_bits(key->pkey);
    bool rsa = h->EVP_PKEY_get_base_id(key->pkey) == CRYPTO_RSA;
    struct cf_number *size = d_CFNumberCreate(NULL, NUMBER_INT, &bits);
    struct cf_data *hash = sec_key_hash(key->pkey);
    sec_set(all, "class", d___CFStringMakeConstantString("keys"));
    sec_set(all, "kcls", d___CFStringMakeConstantString(key->private ? "1" : "0"));
    sec_set(all, "type", sec_key_type(key));
    sec_set(all, "bsiz", size);
    sec_set(all, "esiz", size);
    sec_set(all, "klbl", hash);
    sec_set(all, "labl", key->label);
    sec_set(all, "atag", key->tag);
    sec_set(all, "perm", boolean(key->permanent));
    sec_set(all, "encr", boolean(rsa && !key->private));
    sec_set(all, "decr", boolean(rsa && key->private));
    sec_set(all, "drve", boolean(!rsa && key->private));
    sec_set(all, "sign", boolean(key->private));
    sec_set(all, "vrfy", boolean(!key->private));
    sec_set(all, "wrap", boolean(rsa && !key->private));
    sec_set(all, "unwp", boolean(rsa && key->private));
    d_CFRelease(size);
    d_CFRelease(hash);
    return all;
}
DX_FN(SecKeyCopyAttributes);

/* ---- signatures ---- */

/* What an algorithm's name asks for, as in
 * "algid:sign:RSA:digest-PSS:SHA256" and "algid:sign:RSA:raw". */
struct algorithm { bool rsa, message; int padding; const void *digest; };
enum { PKCS1 = 1, NO_PADDING = 3, PSS = 6, SALT_AS_DIGEST = -1 };
static bool parse(const struct cf_string *text, struct algorithm *a) {
    char name[96], type[8], how[24], digest[16] = "";
    *a = (struct algorithm){0};
    if (!text || !d_CFStringGetCString(CF_STR(text), name, sizeof name, CF_UTF8)) return false;
    if (sscanf(name, "algid:sign:%7[^:]:%23[^:]:%15[^:]", type, how, digest) < 2) return false;
    a->rsa = !strcmp(type, "RSA");
    if (!a->rsa && strcmp(type, "ECDSA")) return false;
    if (a->rsa && !strcmp(how, "raw")) { a->padding = NO_PADDING; return true; }
    a->message = !strncmp(how, "message-", 8);
    const char *scheme = strchr(how, '-');
    if (!scheme || !*digest || (!a->message && strncmp(how, "digest-", 7))) return false;
    if (a->rsa) a->padding = !strcmp(scheme, "-PKCS1v15") ? PKCS1 : !strcmp(scheme, "-PSS") ? PSS : 0;
    else if (strcmp(scheme, "-X962")) return false;
    a->digest = crypto_host()->EVP_get_digestbyname(digest);
    return a->digest && (!a->rsa || a->padding);
}
enum { SIGN = 0, VERIFY = 1 };
static bool suits(const struct sec_key *key, int operation, const struct cf_string *name, struct algorithm *a) {
    return sec_is(key, CF_SEC_KEY) && (operation == SIGN || operation == VERIFY) && key->private == (operation == SIGN) && parse(name, a) &&
           crypto_host()->EVP_PKEY_get_base_id(key->pkey) == (a->rsa ? CRYPTO_RSA : CRYPTO_EC);
}
/* Encryption and key exchange are not implemented, and so not supported. */
static Boolean d_SecKeyIsAlgorithmSupported(const struct sec_key *key, CFIndex operation, const struct cf_string *algorithm) {
    struct algorithm a;
    return suits(key, (int)operation, algorithm, &a);
}
DX_FN(SecKeyIsAlgorithmSupported);

/* A context ready for `operation`, and what it is to work on. */
static void *prepare(const struct sec_key *key, const struct algorithm *a, bool verify, const struct cf_data *data, uint8_t *work, size_t *length) {
    const struct crypto *h = crypto_host();
    size_t size = (size_t)h->EVP_PKEY_get_size(key->pkey), n = (size_t)d_CFDataGetLength(data);
    const uint8_t *bytes = d_CFDataGetBytePtr(data);
    if (a->message) {
        unsigned digest = 0;
        if (h->EVP_Digest(bytes, n, work, &digest, a->digest, NULL) != 1) return NULL;
        *length = digest;
    } else {
        if (n > size) return NULL;
        size_t lead = a->padding == NO_PADDING ? size - n : 0; /* raw numbers are as long as the key */
        memset(work, 0, lead);
        memcpy(work + lead, bytes, n);
        *length = lead + n;
    }
    void *ctx = h->EVP_PKEY_CTX_new_from_pkey(NULL, key->pkey, NULL);
    bool ok = ctx && (verify ? h->EVP_PKEY_verify_init(ctx) : h->EVP_PKEY_sign_init(ctx)) == 1;
    if (ok && a->rsa) ok = h->EVP_PKEY_CTX_set_rsa_padding(ctx, a->padding) == 1;
    if (ok && a->digest) ok = h->EVP_PKEY_CTX_set_signature_md(ctx, a->digest) == 1;
    if (ok && a->padding == PSS) ok = h->EVP_PKEY_CTX_set_rsa_pss_saltlen(ctx, SALT_AS_DIGEST) == 1;
    if (ok) return ctx;
    h->EVP_PKEY_CTX_free(ctx);
    return NULL;
}
static struct cf_data *d_SecKeyCreateSignature(const struct sec_key *key, const struct cf_string *algorithm, const struct cf_data *data,
                                               struct cf_error **error) {
    if (error) *error = NULL;
    struct algorithm a;
    if (!suits(key, SIGN, algorithm, &a) || !data) {
        security_error(error, SEC_PARAM, "The key does not support signing with this algorithm.");
        return NULL;
    }
    int32_t refused = sec_key_allows(key, "ACLAuthorizationSign");
    if (refused) {
        security_error(error, refused, "The key's access list does not let this program sign with it.");
        return NULL;
    }
    const struct crypto *h = crypto_host();
    size_t size = (size_t)h->EVP_PKEY_get_size(key->pkey), length = 0;
    uint8_t work[1100], out[1100];
    struct cf_data *signature = NULL;
    void *ctx = size + 64 <= sizeof work ? prepare(key, &a, false, data, work, &length) : NULL;
    if (ctx && (size = sizeof out) && h->EVP_PKEY_sign(ctx, out, &size, work, length) == 1) signature = d_CFDataCreate(NULL, out, (CFIndex)size);
    h->EVP_PKEY_CTX_free(ctx);
    h->ERR_clear_error();
    if (!signature) security_error(error, SEC_PARAM, "The data cannot be signed with this key.");
    return signature;
}
DX_FN(SecKeyCreateSignature);
static Boolean d_SecKeyVerifySignature(const struct sec_key *key, const struct cf_string *algorithm, const struct cf_data *data,
                                       const struct cf_data *signature, struct cf_error **error) {
    if (error) *error = NULL;
    struct algorithm a;
    if (!suits(key, VERIFY, algorithm, &a) || !data || !signature) {
        security_error(error, SEC_PARAM, "The key does not support verifying with this algorithm.");
        return false;
    }
    const struct crypto *h = crypto_host();
    size_t length = 0;
    uint8_t work[1100];
    void *ctx = (size_t)h->EVP_PKEY_get_size(key->pkey) + 64 <= sizeof work ? prepare(key, &a, true, data, work, &length) : NULL;
    bool good = ctx && h->EVP_PKEY_verify(ctx, d_CFDataGetBytePtr(signature), (size_t)d_CFDataGetLength(signature), work, length) == 1;
    h->EVP_PKEY_CTX_free(ctx);
    h->ERR_clear_error();
    if (!good) security_error(error, VERIFY_FAILED, "The signature does not match.");
    return good;
}
DX_FN(SecKeyVerifySignature);
