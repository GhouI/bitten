/* CFError. */
#define _GNU_SOURCE
#include <string.h>

#include "cf_internal.h"

struct cf_error {
    struct cf_object base;
    struct cf_string *domain;
    CFIndex code;
    struct cf_dict *info;
};

static struct cf_string *d_CFErrorCopyDescription(const struct cf_error *error);
static struct cf_string *error_desc(const void *object) { return d_CFErrorCopyDescription(object); }
static void error_destroy(void *object) {
    struct cf_error *e = object;
    d_CFRelease(e->domain);
    d_CFRelease(e->info);
}
static Boolean error_equal(const void *left, const void *right) {
    const struct cf_error *a = left, *b = right;
    return a->code == b->code && d_CFEqual(a->domain, b->domain) && d_CFEqual(a->info, b->info);
}
static CFHashCode error_hash(const void *object) {
    const struct cf_error *e = object;
    return d_CFHash(e->domain) ^ (CFHashCode)e->code;
}
static const struct cf_ops error_ops = {
    .destroy = error_destroy, .equal = error_equal, .hash = error_hash, .describe = error_desc,
};
CF_TYPE_ID(CFError, CF_ERROR);

struct cf_error *d_CFErrorCreate(const void *allocator, const struct cf_string *domain,
                               CFIndex code, const struct cf_dict *info) {
    domain = CF_STR(domain);
    if (d_CFGetTypeID(domain) != CF_STRING || (info && d_CFGetTypeID(info) != CF_DICTIONARY))
        return NULL;
    struct cf_error *e = cf_alloc(allocator, sizeof *e, CF_ERROR, &error_ops);
    if (!e) return NULL;
    e->domain = d_CFStringCreateCopy(allocator, domain);
    e->info = info ? d_CFDictionaryCreateCopy(allocator, info)
                   : d_CFDictionaryCreate(allocator, NULL, NULL, 0, &d_kCFTypeDictionaryKeyCallBacks,
                                          &d_kCFTypeDictionaryValueCallBacks);
    if (!e->domain || !e->info) { d_CFRelease(e); return NULL; }
    e->code = code;
    return e;
}
DX_FN(CFErrorCreate);

static CFIndex d_CFErrorGetCode(const struct cf_error *e) { return e ? e->code : 0; }
DX_FN(CFErrorGetCode);

static const struct cf_string *d_CFErrorGetDomain(const struct cf_error *e) { return e ? e->domain : NULL; }
DX_FN(CFErrorGetDomain);

static const struct cf_dict *d_CFErrorCopyUserInfo(const struct cf_error *e) {
    return e ? d_CFRetain(e->info) : NULL;
}
DX_FN(CFErrorCopyUserInfo);

static struct cf_string *d_CFErrorCopyDescription(const struct cf_error *e) {
    if (!e) return NULL;
    const void *message = d_CFDictionaryGetValue(e->info, d_kCFErrorLocalizedDescriptionKey);
    if (d_CFGetTypeID(message) == CF_STRING) return d_CFStringCreateCopy(NULL, message);
    message = d_CFDictionaryGetValue(e->info, d_kCFErrorLocalizedFailureReasonKey);
    if (d_CFGetTypeID(message) != CF_STRING)
        message = d_CFDictionaryGetValue(e->info, d_kCFErrorDescriptionKey);
    const char *detail = d_CFGetTypeID(message) == CF_STRING ? d_CFStringGetCStringPtr(message, CF_UTF8) : NULL;
    if (!detail && d_CFEqual(e->domain, d_kCFErrorDomainPOSIX) && e->code > 0 && e->code <= INT_MAX)
        detail = strerror(dx_errno_from_darwin(e->code));
    const char *domain = d_CFStringGetCStringPtr(e->domain, CF_UTF8);
    char *text = NULL;
    if (asprintf(&text, "The operation couldn’t be completed. (%s error %ld%s%s)",
                 domain ? domain : "CFError", e->code, detail ? " - " : "", detail ? detail : "") < 0)
        return NULL;
    struct cf_string *description = d_CFStringCreateWithCString(NULL, text, CF_UTF8);
    free(text);
    return description;
}
DX_FN(CFErrorCopyDescription);
static const void *d_CFErrorCopyFailureReason(const struct cf_error *e) {
    const void *reason = e ? d_CFDictionaryGetValue(e->info, d_kCFErrorLocalizedFailureReasonKey) : NULL;
    return reason ? d_CFRetain(reason) : NULL;
}
DX_FN(CFErrorCopyFailureReason);
static const void *d_CFErrorCopyRecoverySuggestion(const struct cf_error *e) {
    const void *text = e ? d_CFDictionaryGetValue(e->info, d_kCFErrorLocalizedRecoverySuggestionKey) : NULL;
    return text ? d_CFRetain(text) : NULL;
}
DX_FN(CFErrorCopyRecoverySuggestion);
static struct cf_error *d_CFErrorCreateWithUserInfoKeysAndValues(const void *allocator, const struct cf_string *domain, CFIndex code,
                                                                 const void **keys, const void **values, CFIndex count) {
    struct cf_dict *info = d_CFDictionaryCreate(allocator, keys, values, count, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    struct cf_error *e = d_CFErrorCreate(allocator, domain, code, info);
    d_CFRelease(info);
    return e;
}
DX_FN(CFErrorCreateWithUserInfoKeysAndValues);
