/* Kerberos and GSS without a realm: a keytab read through Darwin's packed
 * structures, a cache that is not there, names, sets, and a security context
 * that cannot be had. A host without MIT Kerberos answers so throughout. */
#include "darwin.h"

#pragma pack(push, 2)
struct oid { uint32_t length; const void *elements; };
struct oid_set { size_t count; struct oid *elements; };
struct entry { int magic; void *principal; int timestamp; unsigned version; int key_magic, enctype; unsigned length; unsigned char *contents; };
#pragma pack(pop)
struct buffer { size_t length; void *value; };

int krb5_init_context(void **);
void krb5_free_context(void *);
int krb5_cc_default(void *, void **);
int krb5_cc_close(void *, void *);
int krb5_cc_start_seq_get(void *, void *, void **);
int krb5_kt_resolve(void *, const char *, void **);
int krb5_kt_start_seq_get(void *, void *, void **);
int krb5_kt_next_entry(void *, void *, struct entry *, void **);
int krb5_kt_end_seq_get(void *, void *, void **);
int krb5_kt_close(void *, void *);
int krb5_free_keytab_entry_contents(void *, struct entry *);
int krb5_unparse_name(void *, void *, char **);
void krb5_free_unparsed_name(void *, char *);

unsigned gss_create_empty_oid_set(unsigned *, struct oid_set **);
unsigned gss_add_oid_set_member(unsigned *, const struct oid *, struct oid_set **);
unsigned gss_test_oid_set_member(unsigned *, const struct oid *, struct oid_set *, int *);
unsigned gss_release_oid_set(unsigned *, struct oid_set **);
unsigned gss_indicate_mechs(unsigned *, struct oid_set **);
unsigned gss_import_name(unsigned *, struct buffer *, const struct oid *, void **);
unsigned gss_display_name(unsigned *, void *, struct buffer *, struct oid **);
unsigned gss_release_name(unsigned *, void **);
unsigned gss_release_buffer(unsigned *, struct buffer *);
unsigned gss_display_status(unsigned *, unsigned, int, const struct oid *, unsigned *, struct buffer *);
unsigned gss_init_sec_context(unsigned *, void *, void **, void *, const struct oid *, unsigned, unsigned, void *, struct buffer *, struct oid **,
                              struct buffer *, unsigned *, unsigned *);
extern const struct oid *GSS_C_NT_HOSTBASED_SERVICE;
extern const struct oid __gss_c_nt_hostbased_service_oid_desc;

int open(const char *, int, ...);
ssize_t write(int, const void *, size_t);
int close(int);
int unlink(const char *);
int getpid(void);
int setenv(const char *, const char *, int);

static const struct oid krb5 = {9, "\x2a\x86\x48\x86\xf7\x12\x01\x02\x02"};

static void keytab(void *context) {
    /* version 2: one entry, host/a@R, type 1, time 7, version 3, enctype 17, 16 bytes of key */
    static const unsigned char file[] = {
        5, 2, 0, 0, 0, 49, 0, 2, 0, 1, 'R', 0, 4, 'h', 'o', 's', 't', 0, 1, 'a', 0, 0, 0, 1, 0, 0, 0, 7, 3, 0, 17, 0, 16,
        1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 0, 0, 0, 3, 0, 0};
    char path[80], name[96], *text;
    snprintf(path, sizeof path, "/tmp/bitten-keytab-%d", getpid());
    snprintf(name, sizeof name, "FILE:%s", path);
    int fd = open(path, 0x601, 0600);
    unsigned char bytes[sizeof file];
    memcpy(bytes, file, sizeof file);
    int length = 6 - 6 + 2 + 3 + 6 + 3 + 4 + 4 + 1 + 2 + 2 + 16 + 4;
    bytes[5] = (unsigned char)length;
    CHECK(fd >= 0 && write(fd, bytes, 6 + length) == 6 + length);
    close(fd);
    void *table, *cursor;
    struct entry e;
    CHECK(krb5_kt_resolve(context, name, &table) == 0);
    CHECK(krb5_kt_start_seq_get(context, table, &cursor) == 0);
    CHECK(krb5_kt_next_entry(context, table, &e, &cursor) == 0);
    CHECK(e.timestamp == 7 && e.version == 3 && e.enctype == 17 && e.length == 16 && e.contents[15] == 16);
    CHECK(krb5_unparse_name(context, e.principal, &text) == 0 && !strcmp(text, "host/a@R"));
    krb5_free_unparsed_name(context, text);
    CHECK(krb5_free_keytab_entry_contents(context, &e) == 0);
    CHECK(krb5_kt_next_entry(context, table, &e, &cursor) == -1765328202); /* KRB5_KT_END */
    CHECK(krb5_kt_end_seq_get(context, table, &cursor) == 0 && krb5_kt_close(context, table) == 0);
    unlink(path);
}

int main(void) {
    unsigned minor;
    void *context, *cache, *cursor;
    int error = krb5_init_context(&context);
    if (error) {
        CHECK(!context && error == -1765328248);
    } else {
        keytab(context);
        CHECK(krb5_cc_default(context, &cache) == 0);
        krb5_cc_close(context, cache);
        krb5_free_context(context);
    }

    struct oid_set *set;
    int present;
    CHECK(gss_create_empty_oid_set(&minor, &set) == 0 && set->count == 0);
    CHECK(gss_add_oid_set_member(&minor, &krb5, &set) == 0 && gss_add_oid_set_member(&minor, &krb5, &set) == 0);
    CHECK(gss_add_oid_set_member(&minor, GSS_C_NT_HOSTBASED_SERVICE, &set) == 0 && set->count == 2);
    CHECK(set->elements[1].length == 10 && !memcmp(set->elements[1].elements, __gss_c_nt_hostbased_service_oid_desc.elements, 10));
    CHECK(gss_test_oid_set_member(&minor, &krb5, set, &present) == 0 && present);
    CHECK(gss_release_oid_set(&minor, &set) == 0 && !set);

    unsigned major = gss_indicate_mechs(&minor, &set);
    if (error) {
        CHECK(major == 16u << 16 && !set);
    } else {
        CHECK(major == 0 && gss_test_oid_set_member(&minor, &krb5, set, &present) == 0 && present);
        gss_release_oid_set(&minor, &set);
        void *name, *security = NULL;
        struct buffer text = {12, "HTTP@a.local"}, out;
        struct oid *type;
        CHECK(gss_import_name(&minor, &text, GSS_C_NT_HOSTBASED_SERVICE, &name) == 0 && name);
        CHECK(gss_display_name(&minor, name, &out, &type) == 0 && out.length == 12 && !memcmp(out.value, "HTTP@a.local", 12));
        CHECK(type->length == 10 && !memcmp(type->elements, GSS_C_NT_HOSTBASED_SERVICE->elements, 10));
        CHECK(gss_release_buffer(&minor, &out) == 0 && !out.value);
        major = gss_init_sec_context(&minor, NULL, &security, name, &krb5, 0, 0, NULL, NULL, NULL, &out, NULL, NULL);
        CHECK(major >> 16 && !security && !out.length); /* no ticket to begin with */
        CHECK(gss_release_name(&minor, &name) == 0 && !name);
    }
    unsigned more = 0;
    struct buffer say;
    CHECK(gss_display_status(&minor, 16u << 16, 1, NULL, &more, &say) == 0 && say.length > 10 && !more);
    gss_release_buffer(&minor, &say);
    printf("kerberos ok\n");
    return 0;
}
