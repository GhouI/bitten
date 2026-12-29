/* What a certificate says of itself: its key, its names as DER, and the
 * attributes a keychain item for it carries. */
#include <ctype.h>
#include <string.h>

#include "crypto.h"
#include "keychain.h"

enum { TAG_SEQUENCE = 0x30, TAG_SET = 0x31, TAG_PRINTABLE = 0x13 };

void *sec_certificate_x509(const struct sec_certificate *certificate) {
    const struct crypto *h = crypto_host();
    if (!h || !sec_is(certificate, CF_SEC_CERTIFICATE)) return NULL;
    const uint8_t *der = d_CFDataGetBytePtr(certificate->der);
    void *x509 = h->d2i_X509(NULL, &der, d_CFDataGetLength(certificate->der));
    h->ERR_clear_error();
    return x509;
}
struct sec_key *d_SecCertificateCopyKey(const struct sec_certificate *certificate) {
    void *x509 = sec_certificate_x509(certificate);
    if (!x509) return NULL;
    struct sec_key *key = sec_key_new(crypto_host()->X509_get_pubkey(x509), false);
    crypto_host()->X509_free(x509);
    return key;
}
DX_FN(SecCertificateCopyKey);
static int32_t d_SecCertificateCopyPublicKey(const struct sec_certificate *certificate, struct sec_key **key) {
    if (!key || !sec_is(certificate, CF_SEC_CERTIFICATE)) return SEC_PARAM;
    *key = d_SecCertificateCopyKey(certificate);
    return *key ? 0 : -67712; /* errSecUnsupportedKeyFormat */
}
DX_FN(SecCertificateCopyPublicKey);

/* CSSM_DATA, over the certificate's own bytes. */
struct cssm_data { size_t length; const uint8_t *data; };
static int32_t d_SecCertificateGetData(const struct sec_certificate *certificate, struct cssm_data *out) {
    if (!out || !sec_is(certificate, CF_SEC_CERTIFICATE)) return SEC_PARAM;
    *out = (struct cssm_data){(size_t)d_CFDataGetLength(certificate->der), d_CFDataGetBytePtr(certificate->der)};
    return 0;
}
DX_FN(SecCertificateGetData);

/* ---- names in the form they are compared in ---- */

/* The element at `*at`, which is moved past it. */
static bool element(const uint8_t **at, const uint8_t *end, uint8_t *tag, const uint8_t **content, size_t *length) {
    const uint8_t *p = *at;
    if (end - p < 2) return false;
    *tag = *p++;
    size_t n = *p++;
    if (n & 0x80) {
        size_t count = n & 0x7f;
        if (!count || count > 4 || (size_t)(end - p) < count) return false;
        for (n = 0; count--;) n = n << 8 | *p++;
    }
    if ((size_t)(end - p) < n) return false;
    *content = p;
    *length = n;
    *at = p + n;
    return true;
}
/* Writes an element whose content begins 6 bytes into `out`. */
static size_t enclose(uint8_t *out, uint8_t tag, size_t length) {
    uint8_t head[6] = {tag};
    size_t n = 1;
    if (length > 0xffff) { head[n++] = 0x83; head[n++] = (uint8_t)(length >> 16); head[n++] = (uint8_t)(length >> 8); }
    else if (length > 0xff) { head[n++] = 0x82; head[n++] = (uint8_t)(length >> 8); }
    else if (length > 0x7f) head[n++] = 0x81;
    head[n++] = (uint8_t)length;
    memmove(out + n, out + 6, length);
    memcpy(out, head, n);
    return n + length;
}
/* RFC 5280's rule for comparing names (4.1.2.4 of its forerunner): printable
 * strings regardless of case, of spaces around them and of how many there
 * are between words. Everything else stays as it is. */
static size_t normalize(uint8_t *out, uint8_t tag, const uint8_t *content, size_t length, int depth) {
    size_t n = 0;
    if (depth < 3 && (tag == TAG_SEQUENCE || tag == TAG_SET)) { /* a name, its parts, a part's type and value */
        for (const uint8_t *at = content, *end = content + length, *inner; at < end;) {
            uint8_t kind;
            size_t size;
            if (!element(&at, end, &kind, &inner, &size)) return 0;
            size_t wrote = normalize(out + 6 + n, kind, inner, size, depth + 1);
            if (!wrote) return 0;
            n += wrote;
        }
    } else if (tag == TAG_PRINTABLE) {
        for (size_t i = 0; i < length; i++) {
            if (content[i] != ' ') out[6 + n++] = (uint8_t)toupper(content[i]);
            else if (n && out[5 + n] != ' ') out[6 + n++] = ' ';
        }
        if (n && out[5 + n] == ' ') n--;
    } else {
        memcpy(out + 6, content, length);
        n = length;
    }
    return enclose(out, tag, n);
}
static struct cf_data *normalized(const struct sec_certificate *certificate, bool issuer) {
    const struct crypto *h = crypto_host();
    void *x509 = sec_certificate_x509(certificate);
    if (!x509) return NULL;
    struct cf_data *name = crypto_der(h->i2d_X509_NAME, issuer ? h->X509_get_issuer_name(x509) : h->X509_get_subject_name(x509)), *result = NULL;
    h->X509_free(x509);
    const uint8_t *at = name ? d_CFDataGetBytePtr(name) : NULL, *content;
    size_t length = name ? (size_t)d_CFDataGetLength(name) : 0, size;
    uint8_t tag, *out = name ? malloc(length * 2 + 64) : NULL;
    if (out && element(&at, at + length, &tag, &content, &size)) {
        size_t n = normalize(out, tag, content, size, 0);
        if (n) result = d_CFDataCreate(NULL, out, (CFIndex)n);
    }
    free(out);
    d_CFRelease(name);
    return result;
}
static struct cf_data *d_SecCertificateCopyNormalizedIssuerSequence(const struct sec_certificate *certificate) { return normalized(certificate, true); }
DX_FN(SecCertificateCopyNormalizedIssuerSequence);
static struct cf_data *d_SecCertificateCopyNormalizedSubjectSequence(const struct sec_certificate *certificate) { return normalized(certificate, false); }
DX_FN(SecCertificateCopyNormalizedSubjectSequence);

/* ---- as a keychain item ---- */

static struct cf_data *serial(void *x509) {
    const struct crypto *h = crypto_host();
    const void *number = h->X509_get_serialNumber(x509);
    return d_CFDataCreate(NULL, h->ASN1_STRING_get0_data(number), h->ASN1_STRING_length(number));
}
static struct cf_data *d_SecCertificateCopySerialNumberData(const struct sec_certificate *certificate, struct cf_error **error) {
    if (error) *error = NULL;
    void *x509 = sec_certificate_x509(certificate);
    struct cf_data *number = x509 ? serial(x509) : NULL;
    if (x509) crypto_host()->X509_free(x509);
    else security_error(error, SEC_PARAM, "The certificate cannot be read.");
    return number;
}
DX_FN(SecCertificateCopySerialNumberData);
void sec_certificate_attributes(const struct sec_certificate *certificate, struct cf_dict *item) {
    struct cf_string *label = certificate->label ? (struct cf_string *)d_CFRetain(certificate->label) : d_SecCertificateCopySubjectSummary(certificate);
    struct cf_data *subject = normalized(certificate, false), *issuer = normalized(certificate, true),
                   *number = d_SecCertificateCopySerialNumberData(certificate, NULL);
    struct sec_key *key = d_SecCertificateCopyKey(certificate);
    struct cf_data *hash = key ? sec_key_hash(key->pkey) : NULL;
    sec_set(item, "class", d___CFStringMakeConstantString("cert"));
    if (!sec_get(item, "labl")) sec_set(item, "labl", label);
    sec_set(item, "subj", subject);
    sec_set(item, "issr", issuer);
    sec_set(item, "slnr", number);
    sec_set(item, "pkhh", hash);
    sec_set(item, "v_Data", certificate->der);
    d_CFRelease(label);
    d_CFRelease(subject);
    d_CFRelease(issuer);
    d_CFRelease(number);
    d_CFRelease(key);
    d_CFRelease(hash);
}
/* All of it as text, for SecurityInterface's panels. */
static struct cf_data *d_bitten_certificate_text(const struct sec_certificate *certificate) {
    const struct crypto *h = crypto_host();
    void *x509 = sec_certificate_x509(certificate);
    if (!x509) return NULL;
    void *bio = h->BIO_new(h->BIO_s_mem());
    h->X509_print(bio, x509);
    h->X509_free(x509);
    return crypto_drain(bio);
}
DX_FN(bitten_certificate_text);
