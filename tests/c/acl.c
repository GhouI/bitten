/* Access control lists as objects, files that have none, and the UUIDs of
 * accounts. */
#include "darwin.h"

typedef void *acl_t, *acl_entry_t;
typedef uint64_t *set_t;
acl_t acl_init(int), acl_dup(acl_t), acl_get_file(const char *, int), acl_get_fd(int);
int acl_create_entry(acl_t *, acl_entry_t *), acl_get_entry(acl_t, int, acl_entry_t *), acl_delete_entry(acl_t, acl_entry_t);
int acl_set_tag_type(acl_entry_t, int), acl_get_tag_type(acl_entry_t, int *), acl_free(void *), acl_valid(acl_t);
int acl_set_qualifier(acl_entry_t, const void *), acl_get_permset(acl_entry_t, set_t *), acl_add_perm(set_t, unsigned);
int acl_get_perm_np(set_t, unsigned), acl_clear_perms(set_t), acl_get_flagset_np(void *, set_t *), acl_add_flag_np(set_t, unsigned);
int acl_get_flag_np(set_t, unsigned), acl_clear_flags_np(set_t), acl_set_fd(int, acl_t), acl_set_file(const char *, int, acl_t);
void *acl_get_qualifier(acl_entry_t);
int mbr_uid_to_uuid(unsigned, unsigned char *), mbr_gid_to_uuid(unsigned, unsigned char *), mbr_uuid_to_id(const unsigned char *, unsigned *, int *);
void uuid_unparse(const unsigned char *, char *);
enum { EXTENDED = 0x100, ALLOW = 1, DENY = 2, READ_DATA = 2, WRITE_DATA = 4, FILE_INHERIT = 0x20 };

int main(void) {
    unsigned char who[16], other[16] = {1};
    char text[37];
    unsigned id;
    int type;
    CHECK(!mbr_uid_to_uuid(501, who));
    uuid_unparse(who, text);
    CHECK(!strcmp(text, "FFFFEEEE-DDDD-CCCC-BBBB-AAAA000001F5"));
    CHECK(!mbr_uuid_to_id(who, &id, &type) && id == 501 && type == 0);
    CHECK(!mbr_gid_to_uuid(20, who));
    uuid_unparse(who, text);
    CHECK(!strcmp(text, "ABCDEFAB-CDEF-ABCD-EFAB-CDEF00000014"));
    CHECK(!mbr_uuid_to_id(who, &id, &type) && id == 20 && type == 1);
    CHECK(mbr_uuid_to_id(other, &id, &type) == 2);

    acl_t list = acl_init(2);
    acl_entry_t a, b, e;
    CHECK(list && acl_get_entry(list, 0, &e) == -1 && errno == 22);
    CHECK(!acl_create_entry(&list, &a) && !acl_create_entry(&list, &b));
    CHECK(acl_valid(list) == -1); /* no tags yet */
    CHECK(!acl_set_tag_type(a, ALLOW) && !acl_set_tag_type(b, DENY) && acl_set_tag_type(b, 7) == -1 && !acl_valid(list));
    CHECK(!acl_set_qualifier(b, who));
    set_t set;
    CHECK(!acl_get_permset(b, &set) && !acl_add_perm(set, READ_DATA) && acl_get_perm_np(set, READ_DATA) == 1 && acl_get_perm_np(set, WRITE_DATA) == 0);
    CHECK(acl_add_perm(set, 1u << 30) == -1);
    CHECK(!acl_get_flagset_np(b, &set) && !acl_add_flag_np(set, FILE_INHERIT) && acl_get_flag_np(set, FILE_INHERIT) == 1);
    CHECK(!acl_get_flagset_np(list, &set) && acl_get_flag_np(set, FILE_INHERIT) == 0);

    acl_t copy = acl_dup(list);
    CHECK(copy && copy != list && !acl_delete_entry(list, a) && !acl_free(list));
    CHECK(!acl_get_entry(copy, 0, &e) && !acl_get_tag_type(e, &type) && type == ALLOW);
    CHECK(!acl_get_entry(copy, -1, &e) && !acl_get_tag_type(e, &type) && type == DENY);
    void *qualifier = acl_get_qualifier(e);
    CHECK(qualifier && !memcmp(qualifier, who, 16) && !acl_free(qualifier));
    CHECK(!acl_get_permset(e, &set) && acl_get_perm_np(set, READ_DATA) == 1 && !acl_clear_perms(set) && !acl_get_perm_np(set, READ_DATA));
    CHECK(acl_get_entry(copy, -1, &e) == -1);

    CHECK(!acl_get_file("/tmp", EXTENDED) && errno == 2);
    CHECK(!acl_get_file("/tmp", 0) && errno == 22);
    CHECK(acl_set_file("/tmp", EXTENDED, copy) == -1 && errno == 45);
    CHECK(acl_set_fd(1, copy) == -1 && errno == 45 && acl_set_fd(-1, copy) == -1 && errno == 9);
    CHECK(!acl_free(copy) && acl_free(NULL) == -1);
    return 0;
}
