/* What the parts of Security share. */
#ifndef DX_SEC_H
#define DX_SEC_H

#include <stdbool.h>

#include "../corefoundation/cf.h"

enum {
    SEC_UNIMPLEMENTED = -4, SEC_PARAM = -50, SEC_ALLOCATE = -108,
    SEC_ITEM_NOT_FOUND = -25300, SEC_NOT_TRUSTED = -67843,
    SEC_HOST_MISMATCH = -67602, SEC_EXPIRED = -67818, SEC_NOT_YET_VALID = -67819,
};

struct sec_certificate {
    struct cf_object base;
    struct cf_data *der;
};
struct sec_policy {
    struct cf_object base;
    struct cf_string *hostname;
    Boolean server, basic; /* basic: X.509 rules only, no name check */
};
struct sec_certificate *d_SecCertificateCreateWithData(const void *allocator, const struct cf_data *data);
struct sec_policy *d_SecPolicyCreateSSL(Boolean server, const struct cf_string *hostname);
struct cf_date;
double d_CFDateGetAbsoluteTime(const struct cf_date *date);
void security_error(struct cf_error **out, CFIndex code, const char *message); /* security.c */

#endif
