/* The host's OpenSSL 3 as Security's keys, certificates and PKCS#12 files
 * use it: found when first needed, its types opaque here. */
#ifndef DX_SEC_CRYPTO_H
#define DX_SEC_CRYPTO_H

#include <stddef.h>
#include <stdint.h>

typedef int (*crypto_password)(char *buffer, int size, int writing, void *context);
#define CRYPTO_CALLS(X)                                                                                              \
    X(void *, EVP_PKEY_Q_keygen, (void *, const char *, const char *, ...))                                          \
    X(void, EVP_PKEY_free, (void *))                                                                                 \
    X(int, EVP_PKEY_up_ref, (void *))                                                                                \
    X(int, EVP_PKEY_get_bits, (const void *))                                                                        \
    X(int, EVP_PKEY_get_size, (const void *))                                                                        \
    X(int, EVP_PKEY_get_base_id, (const void *))                                                                     \
    X(int, EVP_PKEY_get_bn_param, (const void *, const char *, void **))                                             \
    X(int, EVP_PKEY_eq, (const void *, const void *))                                                                \
    X(void *, EVP_PKEY_CTX_new_from_pkey, (void *, void *, const char *))                                            \
    X(void, EVP_PKEY_CTX_free, (void *))                                                                             \
    X(int, EVP_PKEY_sign_init, (void *))                                                                             \
    X(int, EVP_PKEY_sign, (void *, uint8_t *, size_t *, const uint8_t *, size_t))                                    \
    X(int, EVP_PKEY_verify_init, (void *))                                                                           \
    X(int, EVP_PKEY_verify, (void *, const uint8_t *, size_t, const uint8_t *, size_t))                              \
    X(int, EVP_PKEY_CTX_set_signature_md, (void *, const void *))                                                    \
    X(int, EVP_PKEY_CTX_set_rsa_padding, (void *, int))                                                              \
    X(int, EVP_PKEY_CTX_set_rsa_pss_saltlen, (void *, int))                                                          \
    X(const void *, EVP_get_digestbyname, (const char *))                                                            \
    X(const void *, EVP_aes_256_cbc, (void))                                                                         \
    X(int, EVP_Digest, (const void *, size_t, uint8_t *, unsigned *, const void *, void *))                          \
    X(int, BN_bn2binpad, (const void *, uint8_t *, int))                                                             \
    X(void, BN_clear_free, (void *))                                                                                 \
    X(void *, d2i_AutoPrivateKey, (void **, const uint8_t **, long))                                                 \
    X(void *, d2i_PublicKey, (int, void **, const uint8_t **, long))                                                 \
    X(void *, d2i_PUBKEY, (void **, const uint8_t **, long))                                                         \
    X(int, i2d_PublicKey, (const void *, uint8_t **))                                                                \
    X(int, i2d_PUBKEY, (const void *, uint8_t **))                                                                   \
    X(int, i2d_PrivateKey, (const void *, uint8_t **))                                                               \
    X(void *, d2i_PKCS8PrivateKey_bio, (void *, void **, crypto_password, void *))                                   \
    X(int, i2d_PKCS8PrivateKey_bio, (void *, const void *, const void *, const char *, int, crypto_password, void *)) \
    X(void *, d2i_X509, (void **, const uint8_t **, long))                                                           \
    X(int, i2d_X509, (const void *, uint8_t **))                                                                     \
    X(void, X509_free, (void *))                                                                                     \
    X(void *, X509_get_pubkey, (void *))                                                                             \
    X(void *, X509_get_subject_name, (const void *))                                                                 \
    X(void *, X509_get_issuer_name, (const void *))                                                                  \
    X(int, i2d_X509_NAME, (const void *, uint8_t **))                                                                \
    X(void *, X509_get_serialNumber, (void *))                                                                       \
    X(int, ASN1_STRING_length, (const void *))                                                                       \
    X(const uint8_t *, ASN1_STRING_get0_data, (const void *))                                                        \
    X(void *, d2i_PKCS12, (void **, const uint8_t **, long))                                                         \
    X(int, i2d_PKCS12, (const void *, uint8_t **))                                                                   \
    X(void, PKCS12_free, (void *))                                                                                   \
    X(int, PKCS12_verify_mac, (void *, const char *, int))                                                           \
    X(int, PKCS12_parse, (void *, const char *, void **, void **, void **))                                          \
    X(void *, PKCS12_create, (const char *, const char *, void *, void *, void *, int, int, int, int, int))          \
    X(int, X509_print, (void *, void *))                                                                             \
    X(const char *, X509_alias_get0, (const void *, int *))                                                          \
    X(void *, BIO_new_mem_buf, (const void *, int))                                                                  \
    X(void *, BIO_new, (const void *))                                                                               \
    X(const void *, BIO_s_mem, (void))                                                                               \
    X(int, BIO_read, (void *, void *, int))                                                                          \
    X(size_t, BIO_ctrl_pending, (void *))                                                                            \
    X(int, BIO_free, (void *))                                                                                       \
    X(int, PEM_read_bio, (void *, char **, char **, uint8_t **, long *))                                             \
    X(int, PEM_write_bio, (void *, const char *, const char *, const uint8_t *, long))                               \
    X(void *, PEM_read_bio_PrivateKey, (void *, void **, crypto_password, void *))                                   \
    X(void *, OPENSSL_sk_new_null, (void))                                                                           \
    X(int, OPENSSL_sk_push, (void *, const void *))                                                                  \
    X(int, OPENSSL_sk_num, (const void *))                                                                           \
    X(void *, OPENSSL_sk_value, (const void *, int))                                                                 \
    X(void, OPENSSL_sk_free, (void *))                                                                               \
    X(void, CRYPTO_free, (void *, const char *, int))                                                                \
    X(void *, OSSL_PROVIDER_try_load, (void *, const char *, int))                                                   \
    X(void, ERR_clear_error, (void))
struct crypto {
#define CRYPTO_FIELD(result, name, arguments) result (*name) arguments;
    CRYPTO_CALLS(CRYPTO_FIELD)
#undef CRYPTO_FIELD
};
enum { CRYPTO_RSA = 6, CRYPTO_DSA = 116, CRYPTO_EC = 408 }; /* its numbers for kinds of key */

const struct crypto *crypto_host(void); /* NULL without OpenSSL 3 */
struct cf_data *crypto_drain(void *bio); /* what was written to a memory BIO, which is freed */
struct cf_data *crypto_der(int (*encode)(const void *, uint8_t **), const void *object);

#endif
