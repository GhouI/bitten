/* CFFileSecurity: a file's owner, group and mode, the UUIDs of the first two
 * and an access control list, each of which may be absent.
 * NSURLFileSecurityKey reads one from a file and applies one to it. */
#include <string.h>

#include "cf_internal.h"

enum { OWNER = 1, GROUP = 2, MODE = 4, OWNER_UUID = 8, GROUP_UUID = 16, ACCESS_LIST = 32 }; /* kCFFileSecurityClear... */
typedef struct { uint8_t bytes[16]; } UUIDBytes;
UUIDBytes d_CFUUIDGetUUIDBytes(const void *uuid);
const void *d_CFUUIDCreateFromUUIDBytes(const void *allocator, UUIDBytes bytes);
#define REMOVE_ACL ((void *)1) /* kCFFileSecurityRemoveACL: take the file's list away */
struct cf_file_security {
    struct cf_object base;
    unsigned has;
    uint32_t owner, group;
    uint16_t mode;
    UUIDBytes owner_uuid, group_uuid;
    void *acl; /* a list of our own, or REMOVE_ACL */
};
CF_TYPE_ID(CFFileSecurity, CF_FILE_SECURITY);

static Boolean security_equal(const void *left, const void *right) {
    const struct cf_file_security *a = left, *b = right;
    return a->has == b->has && a->owner == b->owner && a->group == b->group && a->mode == b->mode && a->acl == b->acl &&
           !memcmp(&a->owner_uuid, &b->owner_uuid, 16) && !memcmp(&a->group_uuid, &b->group_uuid, 16);
}
static CFHashCode security_hash(const void *object) {
    const struct cf_file_security *s = object;
    return s->owner * 31u + s->group * 7u + s->mode;
}
static void *copy_acl(void *acl) {
    void *(*dup)(void *) = (void *(*)(void *))dx_registry_lookup("_acl_dup");
    return acl == REMOVE_ACL || !acl ? acl : dup(acl);
}
static void drop_acl(struct cf_file_security *s) {
    int (*drop)(void *) = (int (*)(void *))dx_registry_lookup("_acl_free");
    if (s->acl && s->acl != REMOVE_ACL) drop(s->acl);
    s->acl = NULL;
}
static void security_destroy(void *object) { drop_acl(object); }
static const struct cf_ops security_ops = {.destroy = security_destroy, .equal = security_equal, .hash = security_hash};

static struct cf_file_security *d_CFFileSecurityCreate(const void *allocator) {
    return cf_alloc(allocator, sizeof(struct cf_file_security), CF_FILE_SECURITY, &security_ops);
}
DX_FN(CFFileSecurityCreate);
static struct cf_file_security *d_CFFileSecurityCreateCopy(const void *allocator, const struct cf_file_security *from) {
    struct cf_file_security *s = from ? d_CFFileSecurityCreate(allocator) : NULL;
    if (s) {
        s->has = from->has;
        s->owner = from->owner;
        s->group = from->group;
        s->mode = from->mode;
        s->owner_uuid = from->owner_uuid;
        s->group_uuid = from->group_uuid;
        s->acl = copy_acl(from->acl);
    }
    return s;
}
DX_FN(CFFileSecurityCreateCopy);

#define PART(Name, type, member, bit)                                                          \
    static Boolean d_CFFileSecurityGet##Name(const struct cf_file_security *s, type *out) {    \
        if (!s || !(s->has & bit)) return 0;                                                   \
        if (out) *out = s->member;                                                             \
        return 1;                                                                              \
    }                                                                                          \
    DX_FN(CFFileSecurityGet##Name);                                                            \
    static Boolean d_CFFileSecuritySet##Name(struct cf_file_security *s, type value) {         \
        if (!s) return 0;                                                                      \
        s->member = value;                                                                     \
        s->has |= bit;                                                                         \
        return 1;                                                                              \
    }                                                                                          \
    DX_FN(CFFileSecuritySet##Name)
PART(Owner, uint32_t, owner, OWNER);
PART(Group, uint32_t, group, GROUP);
PART(Mode, uint16_t, mode, MODE);

#define UUID(Name, member, bit)                                                                 \
    static Boolean d_CFFileSecurityCopy##Name(const struct cf_file_security *s, const void **out) { \
        if (!s || !(s->has & bit)) return 0;                                                    \
        if (out) *out = d_CFUUIDCreateFromUUIDBytes(NULL, s->member);                           \
        return 1;                                                                               \
    }                                                                                           \
    DX_FN(CFFileSecurityCopy##Name);                                                            \
    static Boolean d_CFFileSecuritySet##Name(struct cf_file_security *s, const void *uuid) {    \
        if (!s || !uuid) return 0;                                                              \
        s->member = d_CFUUIDGetUUIDBytes(uuid);                                                 \
        s->has |= bit;                                                                          \
        return 1;                                                                               \
    }                                                                                           \
    DX_FN(CFFileSecuritySet##Name)
UUID(OwnerUUID, owner_uuid, OWNER_UUID);
UUID(GroupUUID, group_uuid, GROUP_UUID);

/* The caller's to acl_free. */
static Boolean d_CFFileSecurityCopyAccessControlList(const struct cf_file_security *s, void **out) {
    if (!s || !(s->has & ACCESS_LIST)) return 0;
    if (out) *out = copy_acl(s->acl);
    return 1;
}
DX_FN(CFFileSecurityCopyAccessControlList);
static Boolean d_CFFileSecuritySetAccessControlList(struct cf_file_security *s, void *acl) {
    if (!s || !acl) return 0;
    void *copy = copy_acl(acl);
    if (!copy) return 0;
    drop_acl(s);
    s->acl = copy;
    s->has |= ACCESS_LIST;
    return 1;
}
DX_FN(CFFileSecuritySetAccessControlList);
static Boolean d_CFFileSecurityClearProperties(struct cf_file_security *s, unsigned long which) {
    if (!s) return 0;
    if (which & OWNER) s->owner = 0;
    if (which & GROUP) s->group = 0;
    if (which & MODE) s->mode = 0;
    if (which & OWNER_UUID) memset(&s->owner_uuid, 0, sizeof s->owner_uuid);
    if (which & GROUP_UUID) memset(&s->group_uuid, 0, sizeof s->group_uuid);
    if (which & ACCESS_LIST) drop_acl(s);
    s->has &= ~(unsigned)which;
    return 1;
}
DX_FN(CFFileSecurityClearProperties);

const void *cf_file_security(uint32_t owner, uint32_t group, uint16_t mode) {
    struct cf_file_security *s = d_CFFileSecurityCreate(NULL);
    if (s) { s->has = OWNER | GROUP | MODE; s->owner = owner; s->group = group; s->mode = mode; }
    return s;
}
