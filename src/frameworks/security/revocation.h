#ifndef DX_SEC_REVOCATION_H
#define DX_SEC_REVOCATION_H
#include "sec.h"

/* kSecRevocation...: the flags of SecPolicyCreateRevocation */
enum {
    REVOCATION_OCSP = 1, REVOCATION_CRL = 2, REVOCATION_ANY = 3, REVOCATION_PREFER_CRL = 4,
    REVOCATION_REQUIRED = 8, REVOCATION_NO_NETWORK = 16,
};
enum revocation { REVOCATION_GOOD, REVOCATION_UNKNOWN, REVOCATION_REVOKED };

/* Of a chain that has been found valid: OpenSSL's certificates from the first
 * to the anchor, the same as Security's, and the OCSP responses at hand. */
enum revocation sec_revocation(void *store, void *chain, const struct cf_array *certificates, const struct cf_array *responses,
                               uint64_t flags, double *until);
/* The issuer a certificate names the address of, as OpenSSL's, or NULL. */
void *sec_fetch_issuer(const void *cert);
#endif
