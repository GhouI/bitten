/* The GSS-API of GSS.framework and Kerberos.framework, by the host's MIT
 * Kerberos. The interface is RFC 2744's on both; what differs is that a
 * Mac's header packs structures to two bytes, so an object identifier is 12
 * bytes with its pointer at 4, and an array of them has that stride.
 * Identifiers, sets of them and channel bindings are therefore copied each
 * way. A host without the library has no mechanism to offer. */
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "../hostlib/hostlib.h"
#include "dx.h"

enum { COMPLETE = 0, BAD_MECH = 1 << 16, FAILURE = 13 << 16, UNAVAILABLE = 16 << 16 };

struct buffer { size_t length; void *value; };
struct oid { uint32_t length; void *elements; };
struct oid_set { size_t count; struct oid *elements; };
struct bindings { uint32_t from_type; struct buffer from; uint32_t to_type; struct buffer to, data; };
#pragma pack(push, 2)
struct d_oid { uint32_t length; void *elements; };
struct d_oid_set { size_t count; struct d_oid *elements; };
struct d_bindings { uint32_t from_type; struct buffer from; uint32_t to_type; struct buffer to, data; };
#pragma pack(pop)
_Static_assert(sizeof(struct d_oid) == 12 && sizeof(struct d_bindings) == 56, "Darwin GSS structures");

static struct d_oid user_name = {10, "\x2a\x86\x48\x86\xf7\x12\x01\x02\x01\x01"},
                    hostbased_service = {10, "\x2a\x86\x48\x86\xf7\x12\x01\x02\x01\x04"};
static struct d_oid *const d_GSS_C_NT_USER_NAME = &user_name, *const d_GSS_C_NT_HOSTBASED_SERVICE = &hostbased_service;
DX_EXPORT("_GSS_C_NT_USER_NAME", &d_GSS_C_NT_USER_NAME);
DX_EXPORT("_GSS_C_NT_HOSTBASED_SERVICE", &d_GSS_C_NT_HOSTBASED_SERVICE);
DX_EXPORT("___gss_c_nt_user_name_oid_desc", &user_name);
DX_EXPORT("___gss_c_nt_hostbased_service_oid_desc", &hostbased_service);

static void *host(const char *name) { return dx_host_library_call("gssapi_krb5", name); }
static uint32_t none(uint32_t *minor) {
    if (minor) *minor = 0;
    return UNAVAILABLE;
}

/* ---- identifiers ---- */

static struct oid *to_host(const struct d_oid *d, struct oid *out) {
    if (!d) return NULL;
    *out = (struct oid){d->length, d->elements};
    return out;
}
/* The mechanism's own, which a program never frees: kept for good, once each. */
static struct d_oid *from_host(const struct oid *h) {
    static struct known { struct d_oid oid; struct known *next; } *all;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    if (!h) return NULL;
    pthread_mutex_lock(&lock);
    struct known *k = all;
    while (k && (k->oid.length != h->length || memcmp(k->oid.elements, h->elements, h->length))) k = k->next;
    if (!k && (k = malloc(sizeof *k + h->length))) {
        memcpy(k + 1, h->elements, h->length);
        *k = (struct known){{h->length, k + 1}, all};
        all = k;
    }
    pthread_mutex_unlock(&lock);
    return k ? &k->oid : NULL;
}

/* Sets are made and freed here, whoever they are for. */
static uint32_t d_gss_create_empty_oid_set(uint32_t *minor, struct d_oid_set **set) {
    if (minor) *minor = 0;
    *set = calloc(1, sizeof **set);
    return *set ? COMPLETE : FAILURE;
}
DX_FN(gss_create_empty_oid_set);
static uint32_t d_gss_test_oid_set_member(uint32_t *minor, const struct d_oid *member, const struct d_oid_set *set, int *present) {
    if (minor) *minor = 0;
    *present = 0;
    for (size_t i = 0; set && member && i < set->count; i++)
        if (set->elements[i].length == member->length && !memcmp(set->elements[i].elements, member->elements, member->length)) *present = 1;
    return COMPLETE;
}
DX_FN(gss_test_oid_set_member);
static uint32_t d_gss_add_oid_set_member(uint32_t *minor, const struct d_oid *member, struct d_oid_set **set) {
    int present;
    d_gss_test_oid_set_member(minor, member, *set, &present);
    if (present) return COMPLETE;
    struct d_oid *more = realloc((*set)->elements, ((*set)->count + 1) * sizeof *more);
    void *bytes = malloc(member->length ? member->length : 1);
    if (more) (*set)->elements = more;
    if (!more || !bytes) {
        free(bytes);
        return FAILURE;
    }
    memcpy(bytes, member->elements, member->length);
    more[(*set)->count++] = (struct d_oid){member->length, bytes};
    return COMPLETE;
}
DX_FN(gss_add_oid_set_member);
static uint32_t d_gss_release_oid_set(uint32_t *minor, struct d_oid_set **set) {
    if (minor) *minor = 0;
    if (!set || !*set) return COMPLETE;
    for (size_t i = 0; i < (*set)->count; i++) free((*set)->elements[i].elements);
    free((*set)->elements);
    free(*set);
    *set = NULL;
    return COMPLETE;
}
DX_FN(gss_release_oid_set);
static uint32_t d_gss_release_oid(uint32_t *minor, struct d_oid **oid) {
    if (minor) *minor = 0;
    if (oid) *oid = NULL;
    return COMPLETE;
}
DX_FN(gss_release_oid);
/* Takes over a set of the host's. */
static struct d_oid_set *set_from_host(struct oid_set *h) {
    uint32_t minor, (*release)(uint32_t *, struct oid_set **) = host("gss_release_oid_set");
    struct d_oid_set *d = NULL;
    if (!h) return NULL;
    d_gss_create_empty_oid_set(&minor, &d);
    for (size_t i = 0; d && i < h->count; i++) d_gss_add_oid_set_member(&minor, &(struct d_oid){h->elements[i].length, h->elements[i].elements}, &d);
    release(&minor, &h);
    return d;
}
static struct bindings *bindings_to_host(const struct d_bindings *d, struct bindings *out) {
    if (!d) return NULL;
    *out = (struct bindings){d->from_type, d->from, d->to_type, d->to, d->data};
    return out;
}

/* ---- the calls ---- */

/* The host's function of the same name and type, or an answer that there is no mechanism. */
#define HOST(name, ...)                                                                                                \
    uint32_t (*call)(uint32_t *, __VA_ARGS__) = host(#name);                                                           \
    if (!call) return none(minor)

static uint32_t d_gss_indicate_mechs(uint32_t *minor, struct d_oid_set **mechanisms) {
    *mechanisms = NULL;
    HOST(gss_indicate_mechs, struct oid_set **);
    struct oid_set *set = NULL;
    uint32_t major = call(minor, &set);
    *mechanisms = set_from_host(set);
    return major;
}
DX_FN(gss_indicate_mechs);
static uint32_t d_gss_import_name(uint32_t *minor, const struct buffer *text, const struct d_oid *type, void **name) {
    if (name) *name = NULL;
    HOST(gss_import_name, const struct buffer *, struct oid *, void **);
    struct oid t;
    return call(minor, text, to_host(type, &t), name);
}
DX_FN(gss_import_name);
static uint32_t d_gss_display_name(uint32_t *minor, void *name, struct buffer *text, struct d_oid **type) {
    HOST(gss_display_name, void *, struct buffer *, struct oid **);
    struct oid *t = NULL;
    uint32_t major = call(minor, name, text, type ? &t : NULL);
    if (type) *type = from_host(t);
    return major;
}
DX_FN(gss_display_name);
static uint32_t d_gss_release_name(uint32_t *minor, void **name) {
    HOST(gss_release_name, void **);
    return call(minor, name);
}
DX_FN(gss_release_name);
static uint32_t d_gss_release_buffer(uint32_t *minor, struct buffer *buffer) {
    if (minor) *minor = 0;
    if (!buffer) return COMPLETE;
    if (buffer->length) free(buffer->value);
    *buffer = (struct buffer){0, NULL};
    return COMPLETE;
}
DX_FN(gss_release_buffer);
static uint32_t d_gss_display_status(uint32_t *minor, uint32_t status, int kind, const struct d_oid *mechanism, uint32_t *more, struct buffer *text) {
    uint32_t (*call)(uint32_t *, uint32_t, int, struct oid *, uint32_t *, struct buffer *) = host("gss_display_status");
    struct oid m;
    if (call) return call(minor, status, kind, to_host(mechanism, &m), more, text);
    const char *say = kind == 1 && status == UNAVAILABLE ? "The operation or option is not available or unsupported" : "Unknown error";
    if (minor) *minor = 0;
    if (more) *more = 0;
    *text = (struct buffer){strlen(say), strdup(say)};
    return COMPLETE;
}
DX_FN(gss_display_status);

static uint32_t d_gss_acquire_cred(uint32_t *minor, void *name, uint32_t lifetime, const struct d_oid_set *wanted, int usage, void **credential,
                                   struct d_oid_set **actual, uint32_t *lasts) {
    if (credential) *credential = NULL;
    if (actual) *actual = NULL;
    HOST(gss_acquire_cred, void *, uint32_t, struct oid_set *, int, void **, struct oid_set **, uint32_t *);
    struct oid_set set = {wanted ? wanted->count : 0, NULL}, *got = NULL;
    if (set.count && !(set.elements = calloc(set.count, sizeof *set.elements))) return FAILURE;
    for (size_t i = 0; i < set.count; i++) to_host(&wanted->elements[i], &set.elements[i]);
    uint32_t major = call(minor, name, lifetime, wanted ? &set : NULL, usage, credential, actual ? &got : NULL, lasts);
    if (actual) *actual = set_from_host(got);
    free(set.elements);
    return major;
}
DX_FN(gss_acquire_cred);
static uint32_t d_gss_release_cred(uint32_t *minor, void **credential) {
    HOST(gss_release_cred, void **);
    return call(minor, credential);
}
DX_FN(gss_release_cred);
static uint32_t d_gss_inquire_cred(uint32_t *minor, void *credential, void **name, uint32_t *lifetime, int *usage, struct d_oid_set **mechanisms) {
    if (name) *name = NULL;
    if (mechanisms) *mechanisms = NULL;
    HOST(gss_inquire_cred, void *, void **, uint32_t *, int *, struct oid_set **);
    struct oid_set *set = NULL;
    uint32_t major = call(minor, credential, name, lifetime, usage, mechanisms ? &set : NULL);
    if (mechanisms) *mechanisms = set_from_host(set);
    return major;
}
DX_FN(gss_inquire_cred);
static uint32_t d_gss_inquire_cred_by_mech(uint32_t *minor, void *credential, const struct d_oid *mechanism, void **name, uint32_t *initiates,
                                           uint32_t *accepts, int *usage) {
    if (name) *name = NULL;
    HOST(gss_inquire_cred_by_mech, void *, struct oid *, void **, uint32_t *, uint32_t *, int *);
    struct oid m;
    return call(minor, credential, to_host(mechanism, &m), name, initiates, accepts, usage);
}
DX_FN(gss_inquire_cred_by_mech);

static uint32_t d_gss_init_sec_context(uint32_t *minor, void *credential, void **context, void *target, const struct d_oid *mechanism, uint32_t wanted,
                                       uint32_t lifetime, const struct d_bindings *bindings, const struct buffer *in, struct d_oid **actual,
                                       struct buffer *out, uint32_t *flags, uint32_t *lasts) {
    if (actual) *actual = NULL;
    if (out) *out = (struct buffer){0, NULL};
    HOST(gss_init_sec_context, void *, void **, void *, struct oid *, uint32_t, uint32_t, struct bindings *, const struct buffer *, struct oid **,
         struct buffer *, uint32_t *, uint32_t *);
    struct oid m, *used = NULL;
    struct bindings b;
    uint32_t major = call(minor, credential, context, target, to_host(mechanism, &m), wanted, lifetime, bindings_to_host(bindings, &b), in,
                          actual ? &used : NULL, out, flags, lasts);
    if (actual) *actual = from_host(used);
    return major;
}
DX_FN(gss_init_sec_context);
static uint32_t d_gss_accept_sec_context(uint32_t *minor, void **context, void *credential, const struct buffer *in, const struct d_bindings *bindings,
                                         void **source, struct d_oid **mechanism, struct buffer *out, uint32_t *flags, uint32_t *lasts,
                                         void **delegated) {
    if (source) *source = NULL;
    if (mechanism) *mechanism = NULL;
    if (delegated) *delegated = NULL;
    if (out) *out = (struct buffer){0, NULL};
    HOST(gss_accept_sec_context, void **, void *, const struct buffer *, struct bindings *, void **, struct oid **, struct buffer *, uint32_t *,
         uint32_t *, void **);
    struct oid *used = NULL;
    struct bindings b;
    uint32_t major = call(minor, context, credential, in, bindings_to_host(bindings, &b), source, mechanism ? &used : NULL, out, flags, lasts, delegated);
    if (mechanism) *mechanism = from_host(used);
    return major;
}
DX_FN(gss_accept_sec_context);
static uint32_t d_gss_delete_sec_context(uint32_t *minor, void **context, struct buffer *out) {
    if (out) *out = (struct buffer){0, NULL};
    HOST(gss_delete_sec_context, void **, struct buffer *);
    return call(minor, context, out);
}
DX_FN(gss_delete_sec_context);
static uint32_t d_gss_get_mic(uint32_t *minor, void *context, uint32_t quality, const struct buffer *message, struct buffer *token) {
    HOST(gss_get_mic, void *, uint32_t, const struct buffer *, struct buffer *);
    return call(minor, context, quality, message, token);
}
DX_FN(gss_get_mic);
static uint32_t d_gss_verify_mic(uint32_t *minor, void *context, const struct buffer *message, const struct buffer *token, uint32_t *quality) {
    HOST(gss_verify_mic, void *, const struct buffer *, const struct buffer *, uint32_t *);
    return call(minor, context, message, token, quality);
}
DX_FN(gss_verify_mic);
