/* Access control lists. macOS keeps its own kind on files
 * (ACL_TYPE_EXTENDED): ordered entries that allow or deny rights to a user
 * or group named by UUID. Lists are complete objects here, but no file has
 * one and none can be stored: ENOENT and ENOTSUP, as on a volume without
 * them. The POSIX kinds were never supported on macOS. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "dx.h"

enum { ACL_TYPE_EXTENDED = 0x100, ACL_MAX_ENTRIES = 128, D_ENOENT = 2, D_ENOMEM = 12, D_EINVAL = 22, D_ENOTSUP = 45 };
enum { ACL_UNDEFINED_TAG = 0, ACL_EXTENDED_ALLOW = 1, ACL_EXTENDED_DENY = 2 };
enum { ACL_FIRST_ENTRY = 0, ACL_NEXT_ENTRY = -1, ACL_LAST_ENTRY = -2 };
enum { PERMS = 0x1ffffe, ENTRY_FLAGS = 0x1f0, LIST_FLAGS = 0x20001 }; /* every ACL_READ_DATA...; inheritance; DEFER_INHERIT, NO_INHERIT */

enum { LIST_MAGIC = 0x6c6c6361, ENTRY_MAGIC = 0x65, QUALIFIER_MAGIC = 0x71 };
struct acl_entry { uint32_t magic, tag, permissions, flags; uint8_t who[16]; };
struct acl { uint32_t magic, flags; int count, capacity, next; struct acl_entry *entries; };
/* What acl_get_qualifier gives: a UUID, which acl_free tells from a list by what is before it. */
struct qualifier { uint64_t magic, pad; uint8_t who[16]; };

static int fail(int error) { dx_set_errno(error); return -1; }
static bool is_list(const struct acl *a) { return a && a->magic == LIST_MAGIC; }
static bool is_entry(const struct acl_entry *e) { return e && e->magic == ENTRY_MAGIC; }

/* ---- lists and entries ---- */

static struct acl *d_acl_init(int count) {
    if (count < 0 || count > ACL_MAX_ENTRIES) { fail(count < 0 ? D_EINVAL : D_ENOMEM); return NULL; }
    /* Room for the most there can be: programs keep pointers to entries. */
    struct acl *a = calloc(1, sizeof *a);
    if (a) a->entries = calloc(ACL_MAX_ENTRIES, sizeof *a->entries);
    if (!a || !a->entries) { free(a); fail(D_ENOMEM); return NULL; }
    a->magic = LIST_MAGIC;
    return a;
}
DX_FN(acl_init);
static struct acl *d_acl_dup(const struct acl *a) {
    if (!is_list(a)) { fail(D_EINVAL); return NULL; }
    struct acl *copy = d_acl_init(0);
    if (!copy) return NULL;
    memcpy(copy->entries, a->entries, ACL_MAX_ENTRIES * sizeof *a->entries);
    copy->count = a->count;
    copy->flags = a->flags;
    return copy;
}
DX_FN(acl_dup);
static int d_acl_free(void *object) {
    if (!object) return fail(D_EINVAL);
    struct acl *a = object;
    if (is_list(a)) {
        free(a->entries);
        a->magic = 0;
        free(a);
        return 0;
    }
    struct qualifier *q = (void *)((char *)object - offsetof(struct qualifier, who));
    if (q->magic != QUALIFIER_MAGIC) return fail(D_EINVAL);
    q->magic = 0;
    free(q);
    return 0;
}
DX_FN(acl_free);
static int d_acl_valid(const struct acl *a) {
    if (!is_list(a)) return fail(D_EINVAL);
    for (int i = 0; i < a->count; i++)
        if (a->entries[i].tag != ACL_EXTENDED_ALLOW && a->entries[i].tag != ACL_EXTENDED_DENY) return fail(D_EINVAL);
    return 0;
}
DX_FN(acl_valid);

static int d_acl_create_entry_np(struct acl **list, struct acl_entry **out, int at) {
    if (!list || !is_list(*list) || !out) return fail(D_EINVAL);
    struct acl *a = *list;
    if (a->count == ACL_MAX_ENTRIES) return fail(D_ENOMEM);
    if (at == ACL_LAST_ENTRY) at = a->count;
    if (at < 0 || at > a->count) return fail(D_EINVAL);
    memmove(a->entries + at + 1, a->entries + at, (size_t)(a->count - at) * sizeof *a->entries);
    a->entries[at] = (struct acl_entry){.magic = ENTRY_MAGIC};
    a->count++;
    *out = &a->entries[at];
    return 0;
}
DX_FN(acl_create_entry_np);
static int d_acl_create_entry(struct acl **list, struct acl_entry **out) { return d_acl_create_entry_np(list, out, ACL_LAST_ENTRY); }
DX_FN(acl_create_entry);
static int d_acl_delete_entry(struct acl *a, struct acl_entry *e) {
    if (!is_list(a) || !is_entry(e) || e < a->entries || e >= a->entries + a->count) return fail(D_EINVAL);
    int at = (int)(e - a->entries);
    memmove(e, e + 1, (size_t)(--a->count - at) * sizeof *e);
    a->entries[a->count].magic = 0;
    if (a->next > at) a->next--;
    return 0;
}
DX_FN(acl_delete_entry);
/* 0 for an entry and -1 past the last, unlike POSIX.1e's 1 and 0. */
static int d_acl_get_entry(struct acl *a, int which, struct acl_entry **out) {
    if (!is_list(a) || !out || which < ACL_LAST_ENTRY || which >= ACL_MAX_ENTRIES) return fail(D_EINVAL);
    int at = which == ACL_NEXT_ENTRY ? a->next : which == ACL_LAST_ENTRY ? a->count - 1 : which;
    if (at < 0 || at >= a->count) return fail(D_EINVAL);
    a->next = at + 1;
    *out = &a->entries[at];
    return 0;
}
DX_FN(acl_get_entry);
static int d_acl_copy_entry(struct acl_entry *to, const struct acl_entry *from) {
    if (!is_entry(to) || !is_entry(from)) return fail(D_EINVAL);
    *to = *from;
    return 0;
}
DX_FN(acl_copy_entry);

/* ---- what an entry says ---- */

static int d_acl_get_tag_type(const struct acl_entry *e, int *tag) {
    if (!is_entry(e) || !tag) return fail(D_EINVAL);
    *tag = (int)e->tag;
    return 0;
}
DX_FN(acl_get_tag_type);
static int d_acl_set_tag_type(struct acl_entry *e, int tag) {
    if (!is_entry(e) || (tag != ACL_EXTENDED_ALLOW && tag != ACL_EXTENDED_DENY)) return fail(D_EINVAL);
    e->tag = (uint32_t)tag;
    return 0;
}
DX_FN(acl_set_tag_type);
static void *d_acl_get_qualifier(const struct acl_entry *e) {
    if (!is_entry(e) || (e->tag != ACL_EXTENDED_ALLOW && e->tag != ACL_EXTENDED_DENY)) { fail(D_EINVAL); return NULL; }
    struct qualifier *q = malloc(sizeof *q);
    if (!q) { fail(D_ENOMEM); return NULL; }
    q->magic = QUALIFIER_MAGIC;
    memcpy(q->who, e->who, sizeof q->who);
    return q->who;
}
DX_FN(acl_get_qualifier);
static int d_acl_set_qualifier(struct acl_entry *e, const void *who) {
    if (!is_entry(e) || !who || (e->tag != ACL_EXTENDED_ALLOW && e->tag != ACL_EXTENDED_DENY)) return fail(D_EINVAL);
    memcpy(e->who, who, sizeof e->who);
    return 0;
}
DX_FN(acl_set_qualifier);

/* An acl_permset_t points at an entry's rights. */
static int d_acl_get_permset(struct acl_entry *e, uint32_t **set) {
    if (!is_entry(e) || !set) return fail(D_EINVAL);
    *set = &e->permissions;
    return 0;
}
DX_FN(acl_get_permset);
static int d_acl_set_permset(struct acl_entry *e, const uint32_t *set) {
    if (!is_entry(e) || !set) return fail(D_EINVAL);
    e->permissions = *set;
    return 0;
}
DX_FN(acl_set_permset);
static int d_acl_add_perm(uint32_t *set, uint32_t permission) {
    if (!set || !permission || (permission & ~(uint32_t)PERMS)) return fail(D_EINVAL);
    *set |= permission;
    return 0;
}
DX_FN(acl_add_perm);
static int d_acl_delete_perm(uint32_t *set, uint32_t permission) {
    if (!set || !permission || (permission & ~(uint32_t)PERMS)) return fail(D_EINVAL);
    *set &= ~permission;
    return 0;
}
DX_FN(acl_delete_perm);
static int d_acl_clear_perms(uint32_t *set) {
    if (!set) return fail(D_EINVAL);
    *set = 0;
    return 0;
}
DX_FN(acl_clear_perms);
static int d_acl_get_perm_np(const uint32_t *set, uint32_t permission) {
    if (!set || (permission & ~(uint32_t)PERMS)) return fail(D_EINVAL);
    return (*set & permission) != 0;
}
DX_FN(acl_get_perm_np);

/* An acl_flagset_t points at the flags of a list or of an entry. */
static int d_acl_get_flagset_np(void *object, uint32_t **set) {
    if (!set || !object) return fail(D_EINVAL);
    if (is_list(object)) *set = &((struct acl *)object)->flags;
    else if (is_entry(object)) *set = &((struct acl_entry *)object)->flags;
    else return fail(D_EINVAL);
    return 0;
}
DX_FN(acl_get_flagset_np);
static int d_acl_set_flagset_np(void *object, const uint32_t *from) {
    uint32_t *set;
    if (!from || d_acl_get_flagset_np(object, &set)) return fail(D_EINVAL);
    *set = *from;
    return 0;
}
DX_FN(acl_set_flagset_np);
static int d_acl_add_flag_np(uint32_t *set, uint32_t flag) {
    if (!set || !flag || (flag & ~(uint32_t)(ENTRY_FLAGS | LIST_FLAGS))) return fail(D_EINVAL);
    *set |= flag;
    return 0;
}
DX_FN(acl_add_flag_np);
static int d_acl_delete_flag_np(uint32_t *set, uint32_t flag) {
    if (!set || !flag || (flag & ~(uint32_t)(ENTRY_FLAGS | LIST_FLAGS))) return fail(D_EINVAL);
    *set &= ~flag;
    return 0;
}
DX_FN(acl_delete_flag_np);
static int d_acl_clear_flags_np(uint32_t *set) {
    if (!set) return fail(D_EINVAL);
    *set = 0;
    return 0;
}
DX_FN(acl_clear_flags_np);
static int d_acl_get_flag_np(const uint32_t *set, uint32_t flag) {
    if (!set || (flag & ~(uint32_t)(ENTRY_FLAGS | LIST_FLAGS))) return fail(D_EINVAL);
    return (*set & flag) != 0;
}
DX_FN(acl_get_flag_np);

/* ---- files ---- */

static struct acl *none(int type, bool found) {
    if (type != ACL_TYPE_EXTENDED) fail(D_EINVAL);
    else if (found) fail(D_ENOENT);
    else DX_RET(-1);
    return NULL;
}
static struct acl *d_acl_get_file(const char *path, int type) {
    char buf[PATH_MAX];
    return none(type, access(dx_path(path, buf, sizeof buf), F_OK) == 0);
}
DX_FN(acl_get_file);
static struct acl *d_acl_get_link_np(const char *path, int type) {
    struct stat st;
    return none(type, lstat(path, &st) == 0);
}
DX_FN(acl_get_link_np);
static struct acl *d_acl_get_fd_np(int fd, int type) { return none(type, fcntl(fd, F_GETFD) >= 0); }
DX_FN(acl_get_fd_np);
static struct acl *d_acl_get_fd(int fd) { return d_acl_get_fd_np(fd, ACL_TYPE_EXTENDED); }
DX_FN(acl_get_fd);

static int store(int type, const struct acl *a, bool found) {
    if (type != ACL_TYPE_EXTENDED || (a && !is_list(a))) return fail(D_EINVAL);
    return found ? fail(D_ENOTSUP) : DX_RET(-1);
}
static int d_acl_set_file(const char *path, int type, const struct acl *a) {
    char buf[PATH_MAX];
    return store(type, a, access(dx_path(path, buf, sizeof buf), F_OK) == 0);
}
DX_FN(acl_set_file);
static int d_acl_set_link_np(const char *path, int type, const struct acl *a) {
    struct stat st;
    return store(type, a, lstat(path, &st) == 0);
}
DX_FN(acl_set_link_np);
static int d_acl_set_fd_np(int fd, const struct acl *a, int type) { return store(type, a, fcntl(fd, F_GETFD) >= 0); }
DX_FN(acl_set_fd_np);
static int d_acl_set_fd(int fd, const struct acl *a) { return d_acl_set_fd_np(fd, a, ACL_TYPE_EXTENDED); }
DX_FN(acl_set_fd);

/* ---- the UUIDs of users and groups ----
 * An account that no directory gave a UUID has one made of its number. */
enum { ID_TYPE_UID = 0, ID_TYPE_GID = 1 };
static const uint8_t user_prefix[12] = {0xff, 0xff, 0xee, 0xee, 0xdd, 0xdd, 0xcc, 0xcc, 0xbb, 0xbb, 0xaa, 0xaa};
static const uint8_t group_prefix[12] = {0xab, 0xcd, 0xef, 0xab, 0xcd, 0xef, 0xab, 0xcd, 0xef, 0xab, 0xcd, 0xef};
static int compose(const uint8_t *prefix, uint32_t id, uint8_t *uuid) {
    memcpy(uuid, prefix, 12);
    for (int i = 0; i < 4; i++) uuid[12 + i] = (uint8_t)(id >> (24 - 8 * i));
    return 0;
}
static int d_mbr_uid_to_uuid(uint32_t uid, uint8_t *uuid) { return compose(user_prefix, uid, uuid); }
DX_FN(mbr_uid_to_uuid);
static int d_mbr_gid_to_uuid(uint32_t gid, uint8_t *uuid) { return compose(group_prefix, gid, uuid); }
DX_FN(mbr_gid_to_uuid);
static int d_mbr_uuid_to_id(const uint8_t *uuid, uint32_t *id, int *type) {
    if (!uuid || !id || !type) return 5; /* EIO */
    bool user = !memcmp(uuid, user_prefix, 12);
    if (!user && memcmp(uuid, group_prefix, 12)) return D_ENOENT;
    *id = (uint32_t)uuid[12] << 24 | (uint32_t)uuid[13] << 16 | (uint32_t)uuid[14] << 8 | uuid[15];
    *type = user ? ID_TYPE_UID : ID_TYPE_GID;
    return 0;
}
DX_FN(mbr_uuid_to_id);
