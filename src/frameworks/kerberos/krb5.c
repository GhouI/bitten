/* Kerberos.framework's krb5 calls, by the host's MIT Kerberos: macOS's have
 * MIT's interface too. Its header packs structures to two bytes on a Mac,
 * so pointers after a lone int sit four bytes earlier than here, and what
 * holds them is copied over. Error codes are MIT's on both. Without the
 * library there is no context to be had, and nothing else can be called. */
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "../hostlib/hostlib.h"
#include "dx.h"

typedef int32_t krb5_error;
enum { KRB5_CONFIG_CANTOPEN = (int32_t)-1765328248 };

struct data { int32_t magic; uint32_t length; char *data; }; /* the same packed */
struct key { int32_t magic, enctype; uint32_t length; uint8_t *contents; };
struct creds {
    int32_t magic;
    void *client, *server;
    struct key key;
    int32_t times[4];
    uint32_t is_skey;
    int32_t flags;
    void *addresses;
    struct data ticket, second_ticket;
    void *authdata;
};
struct entry { int32_t magic; void *principal; int32_t timestamp; uint32_t version; struct key key; };
struct encrypted { int32_t magic, enctype; uint32_t version; struct data text; };

#pragma pack(push, 2)
struct d_key { int32_t magic, enctype; uint32_t length; uint8_t *contents; };
struct d_creds {
    int32_t magic;
    void *client, *server;
    struct d_key key;
    int32_t times[4];
    uint32_t is_skey;
    int32_t flags;
    void *addresses;
    struct data ticket, second_ticket;
    void *authdata;
};
struct d_entry { int32_t magic; void *principal; int32_t timestamp; uint32_t version; struct d_key key; };
struct d_encrypted { int32_t magic, enctype; uint32_t version; struct data text; };
#pragma pack(pop)
/* As Java's own Kerberos library reads them. */
_Static_assert(offsetof(struct d_creds, client) == 4 && offsetof(struct d_creds, server) == 12 &&
               offsetof(struct d_creds, key.enctype) == 24 && offsetof(struct d_creds, times[2]) == 48 &&
               offsetof(struct d_creds, ticket.length) == 76, "Darwin krb5_creds");

#define KEY(k) {(k).magic, (k).enctype, (k).length, (k).contents}
#define COPY_CREDS(type, c) \
    (type){(c)->magic, (c)->client, (c)->server, KEY((c)->key), {(c)->times[0], (c)->times[1], (c)->times[2], (c)->times[3]}, \
           (c)->is_skey, (c)->flags, (c)->addresses, (c)->ticket, (c)->second_ticket, (c)->authdata}
#define COPY_ENTRY(type, e) (type){(e)->magic, (e)->principal, (e)->timestamp, (e)->version, KEY((e)->key)}

static void *host(const char *name) { return dx_host_library_call("krb5", name); }

/* Calls that take handles and strings alone. */
#define CALL(name, parameters, arguments)                                                                              \
    static krb5_error d_##name parameters {                                                                            \
        krb5_error(*call) parameters = host(#name);                                                                    \
        return call ? call arguments : KRB5_CONFIG_CANTOPEN;                                                           \
    }                                                                                                                  \
    DX_FN(name)
#define FREE(name, parameters, arguments)                                                                              \
    static void d_##name parameters {                                                                                  \
        void(*call) parameters = host(#name);                                                                          \
        if (call) call arguments;                                                                                      \
    }                                                                                                                  \
    DX_FN(name)
static krb5_error d_krb5_init_context(void **context) {
    krb5_error (*call)(void **) = host("krb5_init_context");
    if (context) *context = NULL;
    return call ? call(context) : KRB5_CONFIG_CANTOPEN;
}
DX_FN(krb5_init_context);
FREE(krb5_free_context, (void *context), (context));
CALL(krb5_cc_default, (void *context, void **cache), (context, cache));
CALL(krb5_cc_close, (void *context, void *cache), (context, cache));
CALL(krb5_cc_set_flags, (void *context, void *cache, int32_t flags), (context, cache, flags));
CALL(krb5_cc_start_seq_get, (void *context, void *cache, void **cursor), (context, cache, cursor));
CALL(krb5_cc_end_seq_get, (void *context, void *cache, void **cursor), (context, cache, cursor));
CALL(krb5_unparse_name, (void *context, const void *principal, char **name), (context, principal, name));
FREE(krb5_free_unparsed_name, (void *context, char *name), (context, name));
CALL(krb5_kt_resolve, (void *context, const char *name, void **table), (context, name, table));
CALL(krb5_kt_close, (void *context, void *table), (context, table));
CALL(krb5_kt_start_seq_get, (void *context, void *table, void **cursor), (context, table, cursor));
CALL(krb5_kt_end_seq_get, (void *context, void *table, void **cursor), (context, table, cursor));

static krb5_error d_krb5_cc_next_cred(void *context, void *cache, void **cursor, struct d_creds *out) {
    krb5_error (*call)(void *, void *, void **, struct creds *) = host("krb5_cc_next_cred");
    struct creds c = {0};
    krb5_error error = call ? call(context, cache, cursor, &c) : KRB5_CONFIG_CANTOPEN;
    if (!error) *out = COPY_CREDS(struct d_creds, &c);
    return error;
}
DX_FN(krb5_cc_next_cred);
static void d_krb5_free_cred_contents(void *context, struct d_creds *d) {
    void (*call)(void *, struct creds *) = host("krb5_free_cred_contents");
    if (!call || !d) return;
    struct creds c = COPY_CREDS(struct creds, d);
    call(context, &c);
    *d = COPY_CREDS(struct d_creds, &c);
}
DX_FN(krb5_free_cred_contents);
static krb5_error d_krb5_kt_next_entry(void *context, void *table, struct d_entry *out, void **cursor) {
    krb5_error (*call)(void *, void *, struct entry *, void **) = host("krb5_kt_next_entry");
    struct entry e = {0};
    krb5_error error = call ? call(context, table, &e, cursor) : KRB5_CONFIG_CANTOPEN;
    if (!error) *out = COPY_ENTRY(struct d_entry, &e);
    return error;
}
DX_FN(krb5_kt_next_entry);
static krb5_error d_krb5_free_keytab_entry_contents(void *context, struct d_entry *d) {
    krb5_error (*call)(void *, struct entry *) = host("krb5_free_keytab_entry_contents");
    if (!call || !d) return KRB5_CONFIG_CANTOPEN;
    struct entry e = COPY_ENTRY(struct entry, d);
    krb5_error error = call(context, &e);
    *d = COPY_ENTRY(struct d_entry, &e);
    return error;
}
DX_FN(krb5_free_keytab_entry_contents);
static krb5_error d_krb5_c_decrypt(void *context, const struct d_key *key, int32_t usage, const struct data *state,
                                   const struct d_encrypted *in, struct data *out) {
    krb5_error (*call)(void *, const struct key *, int32_t, const struct data *, const struct encrypted *, struct data *) = host("krb5_c_decrypt");
    if (!call) return KRB5_CONFIG_CANTOPEN;
    struct key k = KEY(*key);
    struct encrypted e = {in->magic, in->enctype, in->version, in->text};
    return call(context, &k, usage, state, &e, out);
}
DX_FN(krb5_c_decrypt);

/* "program: what the code means the message", as com_err prints it. */
static const char *d_error_message(long code) {
    const char *(*call)(long) = dx_host_library_call("com_err", "error_message");
    return call ? call(code) : "Unknown error";
}
DX_FN(error_message);
static void d_com_err_va(const char *who, long code, const char *format, va_list arguments) {
    if (who) fprintf(stderr, "%s: ", who);
    if (code) fprintf(stderr, "%s ", d_error_message(code));
    if (format) vfprintf(stderr, format, arguments);
    fputs("\r\n", stderr);
}
DX_FN(com_err_va);
