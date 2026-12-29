/* CFFileSecurity: a file's owner, group and mode, each of which may be
 * absent. NSURLFileSecurityKey reads one from a file and applies one to it. */
#include "cf_internal.h"

enum { OWNER = 1, GROUP = 2, MODE = 4 };
struct cf_file_security {
    struct cf_object base;
    unsigned has;
    uint32_t owner, group;
    uint16_t mode;
};
CF_TYPE_ID(CFFileSecurity, CF_FILE_SECURITY);

static Boolean security_equal(const void *left, const void *right) {
    const struct cf_file_security *a = left, *b = right;
    return a->has == b->has && a->owner == b->owner && a->group == b->group && a->mode == b->mode;
}
static CFHashCode security_hash(const void *object) {
    const struct cf_file_security *s = object;
    return s->owner * 31u + s->group * 7u + s->mode;
}
static const struct cf_ops security_ops = {.equal = security_equal, .hash = security_hash};

static struct cf_file_security *d_CFFileSecurityCreate(const void *allocator) {
    return cf_alloc(allocator, sizeof(struct cf_file_security), CF_FILE_SECURITY, &security_ops);
}
DX_FN(CFFileSecurityCreate);
static struct cf_file_security *d_CFFileSecurityCreateCopy(const void *allocator, const struct cf_file_security *from) {
    struct cf_file_security *s = from ? d_CFFileSecurityCreate(allocator) : NULL;
    if (s) { s->has = from->has; s->owner = from->owner; s->group = from->group; s->mode = from->mode; }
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

const void *cf_file_security(uint32_t owner, uint32_t group, uint16_t mode) {
    struct cf_file_security *s = d_CFFileSecurityCreate(NULL);
    if (s) { s->has = OWNER | GROUP | MODE; s->owner = owner; s->group = group; s->mode = mode; }
    return s;
}
