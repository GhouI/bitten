/* SecAccess, SecACL and SecTrustedApplication: an item's access list has
 * entries, each of some operations and of the applications trusted with
 * them. An application is known by its executable's digest, as unsigned
 * code is on a Mac: one that was altered is no longer trusted. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#include "access.h"
#include "crypto.h"
#include "keychain.h"

struct cf_url *d_CFURLCreateFromFileSystemRepresentation(const void *, const uint8_t *, CFIndex, Boolean);
Boolean d_CFURLGetFileSystemRepresentation(const struct cf_url *, Boolean, uint8_t *, CFIndex);

enum { INVALID_OWNER_EDIT = -25244, NO_ACCESS_FOR_ITEM = -25243, ERRNO_BASE = 100000, DIGEST = 32 };

#define AUTHORIZATIONS(X)                                                                                                      \
    X(Any) X(Login) X(GenKey) X(Delete) X(ExportWrapped) X(ExportClear) X(ImportWrapped) X(ImportClear) X(Sign) X(Encrypt)     \
    X(Decrypt) X(MAC) X(Derive) X(KeychainCreate) X(KeychainDelete) X(KeychainItemRead) X(KeychainItemInsert)                  \
    X(KeychainItemModify) X(KeychainItemDelete) X(ChangeACL) X(ChangeOwner) X(Integrity) X(PartitionID)
#define DECLARE(name)                                      \
    static const struct cf_string *d_kSecACLAuthorization##name; \
    DX_EXPORT("_kSecACLAuthorization" #name, &d_kSecACLAuthorization##name);
AUTHORIZATIONS(DECLARE)
__attribute__((constructor)) static void authorizations_init(void) {
#define INIT(name) d_kSecACLAuthorization##name = d___CFStringMakeConstantString("ACLAuthorization" #name);
    AUTHORIZATIONS(INIT)
}

/* ---- trusted applications ---- */

struct trusted {
    struct cf_object base;
    struct cf_data *data; /* the digest, then the path it was made from */
};
static void trusted_destroy(void *object) { d_CFRelease(((struct trusted *)object)->data); }
static bool same_program(const struct cf_data *a, const struct cf_data *b) {
    return d_CFDataGetLength(a) >= DIGEST && d_CFDataGetLength(b) >= DIGEST && !memcmp(d_CFDataGetBytePtr(a), d_CFDataGetBytePtr(b), DIGEST);
}
static Boolean trusted_equal(const void *a, const void *b) {
    const struct cf_data *x = ((const struct trusted *)a)->data, *y = ((const struct trusted *)b)->data;
    return same_program(x, y) || d_CFEqual(x, y);
}
static CFHashCode trusted_hash(const void *object) {
    const struct cf_data *data = ((const struct trusted *)object)->data;
    CFHashCode hash = 0;
    if (d_CFDataGetLength(data) >= DIGEST) memcpy(&hash, d_CFDataGetBytePtr(data), sizeof hash);
    return hash;
}
static const struct cf_ops trusted_ops = {.destroy = trusted_destroy, .equal = trusted_equal, .hash = trusted_hash};
CF_TYPE_ID(SecTrustedApplication, CF_SEC_TRUSTED_APPLICATION);

static struct trusted *trusted_new(const struct cf_data *data) {
    struct trusted *t = cf_alloc(NULL, sizeof *t, CF_SEC_TRUSTED_APPLICATION, &trusted_ops);
    if (t) t->data = (struct cf_data *)d_CFRetain(data);
    return t;
}
/* The executable of the bundle at `path`, or `path` itself. */
static void executable(char path[PATH_MAX]) {
    const void *(*create)(const void *, const void *) = dx_registry_lookup("_CFBundleCreate");
    const void *(*copy)(const void *) = dx_registry_lookup("_CFBundleCopyExecutableURL");
    struct stat s;
    if (stat(path, &s) || !S_ISDIR(s.st_mode)) return;
    struct cf_url *url = d_CFURLCreateFromFileSystemRepresentation(NULL, (const uint8_t *)path, (CFIndex)strlen(path), true);
    const void *bundle = url ? create(NULL, url) : NULL;
    const struct cf_url *program = bundle ? copy(bundle) : NULL;
    if (program) d_CFURLGetFileSystemRepresentation(program, true, (uint8_t *)path, PATH_MAX);
    d_CFRelease(program);
    d_CFRelease(bundle);
    d_CFRelease(url);
}
static struct trusted *trusted_at(const char *given) {
    char path[PATH_MAX];
    snprintf(path, sizeof path, "%s", given ? given : dx_main_path());
    executable(path);
    const struct crypto *c = crypto_host();
    int file = open(path, O_RDONLY | O_CLOEXEC);
    struct stat s;
    if (file < 0) return NULL;
    errno = EISDIR;
    void *bytes = c && !fstat(file, &s) && S_ISREG(s.st_mode) && s.st_size ? mmap(NULL, (size_t)s.st_size, PROT_READ, MAP_PRIVATE, file, 0) : MAP_FAILED;
    int error = errno;
    close(file);
    errno = error;
    if (bytes == MAP_FAILED) return NULL;
    uint8_t whole[DIGEST + PATH_MAX];
    size_t length = strlen(path);
    memcpy(whole + DIGEST, path, length);
    bool ok = c->EVP_Digest(bytes, (size_t)s.st_size, whole, NULL, c->EVP_get_digestbyname("SHA256"), NULL) == 1;
    munmap(bytes, (size_t)s.st_size);
    struct cf_data *data = ok ? d_CFDataCreate(NULL, whole, (CFIndex)(DIGEST + length)) : NULL;
    struct trusted *t = data ? trusted_new(data) : NULL;
    d_CFRelease(data);
    return t;
}
static struct trusted *this_program(void) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static struct trusted *own;
    pthread_mutex_lock(&lock);
    if (!own) own = trusted_at(NULL);
    pthread_mutex_unlock(&lock);
    return own;
}
static int32_t d_SecTrustedApplicationCreateFromPath(const char *path, struct trusted **out) {
    if (!out) return SEC_PARAM;
    errno = 0;
    *out = path ? trusted_at(path) : (struct trusted *)d_CFRetain(this_program());
    return *out ? 0 : ERRNO_BASE + (errno ? errno : ENOENT);
}
DX_FN(SecTrustedApplicationCreateFromPath);
static int32_t d_SecTrustedApplicationCopyData(const struct trusted *t, struct cf_data **out) {
    if (!sec_is(t, CF_SEC_TRUSTED_APPLICATION) || !out) return SEC_PARAM;
    *out = (struct cf_data *)d_CFRetain(t->data);
    return 0;
}
DX_FN(SecTrustedApplicationCopyData);
static int32_t d_SecTrustedApplicationSetData(struct trusted *t, const struct cf_data *data) {
    if (!sec_is(t, CF_SEC_TRUSTED_APPLICATION) || !sec_is(data, CF_DATA)) return SEC_PARAM;
    struct cf_data *old = t->data;
    t->data = d_CFDataCreate(NULL, d_CFDataGetBytePtr(data), d_CFDataGetLength(data));
    d_CFRelease(old);
    return 0;
}
DX_FN(SecTrustedApplicationSetData);

/* ---- entries ---- */

struct sec_access {
    struct cf_object base;
    uint32_t user, group, owner_type;
    struct cf_array *entries;
};
struct acl {
    struct cf_object base;
    struct sec_access *access;             /* that it is in; it holds its entries */
    struct cf_array *operations;
    struct cf_array *applications;         /* NULL: any */
    struct cf_string *description;
    uint16_t prompt;
};
static void acl_destroy(void *object) {
    struct acl *a = object;
    d_CFRelease(a->operations);
    d_CFRelease(a->applications);
    d_CFRelease(a->description);
}
static const struct cf_ops acl_ops = {.destroy = acl_destroy};
CF_TYPE_ID(SecACL, CF_SEC_ACL);
static void access_destroy(void *object) {
    struct sec_access *access = object;
    for (CFIndex i = 0; access->entries && i < d_CFArrayGetCount(access->entries); i++)
        ((struct acl *)d_CFArrayGetValueAtIndex(access->entries, i))->access = NULL;
    d_CFRelease(access->entries);
}
static const struct cf_ops access_ops = {.destroy = access_destroy};
CF_TYPE_ID(SecAccess, CF_SEC_ACCESS);

static bool all_are(const struct cf_array *list, CFTypeID type) {
    if (!sec_is(list, CF_ARRAY)) return false;
    for (CFIndex i = 0; i < d_CFArrayGetCount(list); i++)
        if (!sec_is(d_CFArrayGetValueAtIndex(list, i), type)) return false;
    return true;
}
static bool has(const struct cf_array *list, const void *value) {
    for (CFIndex i = 0; list && i < d_CFArrayGetCount(list); i++)
        if (d_CFEqual(d_CFArrayGetValueAtIndex(list, i), value)) return true;
    return false;
}
static bool is_owner(const struct acl *a) { return has(a->operations, d_kSecACLAuthorizationChangeACL); }
static struct sec_access *access_new(void) {
    struct sec_access *access = cf_alloc(NULL, sizeof *access, CF_SEC_ACCESS, &access_ops);
    if (!access) return NULL;
    access->user = getuid();
    access->group = getgid();
    access->entries = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    return access;
}
static void set_contents(struct acl *a, const struct cf_array *applications, const struct cf_string *description, uint16_t prompt) {
    struct cf_array *old = a->applications;
    struct cf_string *text = a->description;
    a->applications = applications ? d_CFArrayCreateCopy(NULL, applications) : NULL;
    a->description = d_CFStringCreateCopy(NULL, description ? description : d___CFStringMakeConstantString(""));
    a->prompt = prompt;
    d_CFRelease(old);
    d_CFRelease(text);
}
/* An entry added to `access`, which holds it. */
static struct acl *entry(struct sec_access *access, const struct cf_array *operations, const struct cf_array *applications,
                         const struct cf_string *description, uint16_t prompt) {
    struct acl *a = cf_alloc(NULL, sizeof *a, CF_SEC_ACL, &acl_ops);
    if (!a) return NULL;
    a->access = access;
    a->operations = d_CFArrayCreateCopy(NULL, operations);
    set_contents(a, applications, description, prompt);
    d_CFArrayAppendValue(access->entries, a);
    d_CFRelease(a);
    return a;
}
static struct cf_array *list_of(size_t count, const void *const *values) {
    struct cf_array *list = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    for (size_t i = 0; i < count; i++) d_CFArrayAppendValue(list, values[i]);
    return list;
}
#define LIST(...) list_of(sizeof((const void *[]){__VA_ARGS__}) / sizeof(void *), (const void *[]){__VA_ARGS__})
/* The entry that says who changes the list: nobody without asking. */
static void add_owner(struct sec_access *access, const struct cf_string *description) {
    struct cf_array *change = LIST(d_kSecACLAuthorizationChangeACL), *nobody = list_of(0, NULL);
    entry(access, change, nobody, description, 0);
    d_CFRelease(change);
    d_CFRelease(nobody);
}

static int32_t d_SecAccessCreate(const struct cf_string *description, const struct cf_array *applications, struct sec_access **out) {
    if (!out || !sec_is(description, CF_STRING) || (applications && !all_are(applications, CF_SEC_TRUSTED_APPLICATION))) return SEC_PARAM;
    struct trusted *own = applications ? NULL : this_program();
    struct sec_access *access = *out = access_new();
    if (!access) return SEC_ALLOCATE;
    struct cf_array *only = applications ? (struct cf_array *)d_CFRetain(applications) : list_of(own ? 1 : 0, (const void *[]){own});
    struct cf_array *safe = LIST(d_kSecACLAuthorizationEncrypt);
    struct cf_array *restricted = LIST(d_kSecACLAuthorizationDecrypt, d_kSecACLAuthorizationSign, d_kSecACLAuthorizationMAC,
                                       d_kSecACLAuthorizationDerive, d_kSecACLAuthorizationExportClear, d_kSecACLAuthorizationExportWrapped);
    add_owner(access, description);
    entry(access, safe, NULL, description, 0);
    entry(access, restricted, only, description, 0);
    d_CFRelease(only);
    d_CFRelease(safe);
    d_CFRelease(restricted);
    return 0;
}
DX_FN(SecAccessCreate);
static struct sec_access *d_SecAccessCreateWithOwnerAndACL(uint32_t user, uint32_t group, uint32_t type, const struct cf_array *entries,
                                                           struct cf_error **error) {
    if (error) *error = NULL;
    int owners = 0;
    bool valid = !entries || all_are(entries, CF_SEC_ACL);
    for (CFIndex i = 0; valid && entries && i < d_CFArrayGetCount(entries); i++) owners += is_owner(d_CFArrayGetValueAtIndex(entries, i));
    if (!valid || owners > 1) {
        security_error(error, valid ? INVALID_OWNER_EDIT : SEC_PARAM, "An access list has one owner entry, and entries only.");
        return NULL;
    }
    struct sec_access *access = access_new();
    if (!access) return NULL;
    access->user = user;
    access->group = group;
    access->owner_type = type;
    if (!owners) add_owner(access, NULL);
    for (CFIndex i = 0; entries && i < d_CFArrayGetCount(entries); i++) {
        const struct acl *a = d_CFArrayGetValueAtIndex(entries, i);
        entry(access, a->operations, a->applications, a->description, a->prompt);
    }
    return access;
}
DX_FN(SecAccessCreateWithOwnerAndACL);

static int32_t d_SecAccessCopyACLList(const struct sec_access *access, struct cf_array **out) {
    if (!sec_is(access, CF_SEC_ACCESS) || !out) return SEC_PARAM;
    *out = d_CFArrayCreateCopy(NULL, access->entries);
    return 0;
}
DX_FN(SecAccessCopyACLList);
static int32_t d_SecAccessCopyOwnerAndACL(const struct sec_access *access, uint32_t *user, uint32_t *group, uint32_t *type, struct cf_array **out) {
    if (!sec_is(access, CF_SEC_ACCESS)) return SEC_PARAM;
    if (user) *user = access->user;
    if (group) *group = access->group;
    if (type) *type = access->owner_type;
    if (out) *out = d_CFArrayCreateCopy(NULL, access->entries);
    return 0;
}
DX_FN(SecAccessCopyOwnerAndACL);
static struct cf_array *d_SecAccessCopyMatchingACLList(const struct sec_access *access, const void *operation) {
    if (!sec_is(access, CF_SEC_ACCESS) || !operation) return NULL;
    struct cf_array *found = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    for (CFIndex i = 0; i < d_CFArrayGetCount(access->entries); i++) {
        const struct acl *a = d_CFArrayGetValueAtIndex(access->entries, i);
        if (has(a->operations, operation) || has(a->operations, d_kSecACLAuthorizationAny)) d_CFArrayAppendValue(found, a);
    }
    return found;
}
DX_FN(SecAccessCopyMatchingACLList);

static int32_t d_SecACLCreateWithSimpleContents(struct sec_access *access, const struct cf_array *applications, const struct cf_string *description,
                                                uint16_t prompt, struct acl **out) {
    if (!sec_is(access, CF_SEC_ACCESS) || !sec_is(description, CF_STRING) || !out ||
        (applications && !all_are(applications, CF_SEC_TRUSTED_APPLICATION)))
        return SEC_PARAM;
    struct cf_array *any = LIST(d_kSecACLAuthorizationAny);
    struct acl *a = entry(access, any, applications, description, prompt);
    d_CFRelease(any);
    *out = a ? (struct acl *)d_CFRetain(a) : NULL;
    return a ? 0 : SEC_ALLOCATE;
}
DX_FN(SecACLCreateWithSimpleContents);
static int32_t d_SecACLRemove(struct acl *a) {
    if (!sec_is(a, CF_SEC_ACL) || !a->access) return SEC_PARAM;
    if (is_owner(a)) return INVALID_OWNER_EDIT;
    struct cf_array *entries = a->access->entries;
    a->access = NULL;
    for (CFIndex i = d_CFArrayGetCount(entries); i-- > 0;)
        if (d_CFArrayGetValueAtIndex(entries, i) == a) {
            d_CFArrayRemoveValueAtIndex(entries, i);
            break;
        }
    return 0;
}
DX_FN(SecACLRemove);
static int32_t d_SecACLCopyContents(const struct acl *a, struct cf_array **applications, struct cf_string **description, uint16_t *prompt) {
    if (!sec_is(a, CF_SEC_ACL)) return SEC_PARAM;
    if (applications) *applications = a->applications ? (struct cf_array *)d_CFRetain(a->applications) : NULL;
    if (description) *description = (struct cf_string *)d_CFRetain(a->description);
    if (prompt) *prompt = a->prompt;
    return 0;
}
DX_FN(SecACLCopyContents);
static int32_t d_SecACLSetContents(struct acl *a, const struct cf_array *applications, const struct cf_string *description, uint16_t prompt) {
    if (!sec_is(a, CF_SEC_ACL) || !sec_is(description, CF_STRING) || (applications && !all_are(applications, CF_SEC_TRUSTED_APPLICATION)))
        return SEC_PARAM;
    set_contents(a, applications, description, prompt);
    return 0;
}
DX_FN(SecACLSetContents);
static struct cf_array *d_SecACLCopyAuthorizations(const struct acl *a) {
    return sec_is(a, CF_SEC_ACL) ? (struct cf_array *)d_CFRetain(a->operations) : NULL;
}
DX_FN(SecACLCopyAuthorizations);
/* The one owner entry stays the one. */
static int32_t d_SecACLUpdateAuthorizations(struct acl *a, const struct cf_array *operations) {
    if (!sec_is(a, CF_SEC_ACL) || !all_are(operations, CF_STRING)) return SEC_PARAM;
    if (is_owner(a) != has(operations, d_kSecACLAuthorizationChangeACL)) return INVALID_OWNER_EDIT;
    struct cf_array *old = a->operations;
    a->operations = d_CFArrayCreateCopy(NULL, operations);
    d_CFRelease(old);
    return 0;
}
DX_FN(SecACLUpdateAuthorizations);

/* ---- as an item keeps it: numbers, and lengths before bytes ---- */

enum { FORMAT = 0x314c4341 /* ACL1 */, ANY = UINT32_MAX };
struct reader { const uint8_t *at; size_t left; bool bad; };

static void put_number(struct cf_data *to, uint32_t n) { d_CFDataAppendBytes(to, (const uint8_t *)&n, sizeof n); }
static void put_bytes(struct cf_data *to, const struct cf_data *from) {
    put_number(to, (uint32_t)d_CFDataGetLength(from));
    d_CFDataAppendBytes(to, d_CFDataGetBytePtr(from), d_CFDataGetLength(from));
}
static void put_text(struct cf_data *to, const struct cf_string *text) {
    struct cf_data *bytes = d_CFStringCreateExternalRepresentation(NULL, text, CF_UTF8, '?');
    put_bytes(to, bytes);
    d_CFRelease(bytes);
}
static uint32_t get_number(struct reader *r) {
    uint32_t n = 0;
    if (r->left < sizeof n) {
        r->bad = true;
        return 0;
    }
    memcpy(&n, r->at, sizeof n);
    r->at += sizeof n;
    r->left -= sizeof n;
    return n;
}
static const void *get(struct reader *r, bool text) {
    uint32_t n = get_number(r);
    if (r->bad || n > r->left) {
        r->bad = true;
        return NULL;
    }
    const void *value = text ? (const void *)d_CFStringCreateWithBytes(NULL, r->at, n, CF_UTF8, false) : d_CFDataCreate(NULL, r->at, n);
    r->at += n;
    r->left -= n;
    if (!value) r->bad = true;
    return value;
}
struct cf_data *sec_access_data(const struct sec_access *access) {
    struct cf_data *to = d_CFDataCreateMutable(NULL, 0);
    CFIndex count = d_CFArrayGetCount(access->entries);
    const uint32_t head[] = {FORMAT, access->user, access->group, access->owner_type, (uint32_t)count};
    for (size_t i = 0; i < sizeof head / sizeof *head; i++) put_number(to, head[i]);
    for (CFIndex i = 0; i < count; i++) {
        const struct acl *a = d_CFArrayGetValueAtIndex(access->entries, i);
        put_number(to, a->prompt);
        put_text(to, a->description);
        put_number(to, (uint32_t)d_CFArrayGetCount(a->operations));
        for (CFIndex k = 0; k < d_CFArrayGetCount(a->operations); k++) put_text(to, d_CFArrayGetValueAtIndex(a->operations, k));
        put_number(to, a->applications ? (uint32_t)d_CFArrayGetCount(a->applications) : ANY);
        for (CFIndex k = 0; a->applications && k < d_CFArrayGetCount(a->applications); k++)
            put_bytes(to, ((const struct trusted *)d_CFArrayGetValueAtIndex(a->applications, k))->data);
    }
    return to;
}
struct sec_access *sec_access_from(const struct cf_data *data) {
    if (!sec_is(data, CF_DATA)) return NULL;
    struct reader r = {d_CFDataGetBytePtr(data), (size_t)d_CFDataGetLength(data), false};
    struct sec_access *access = get_number(&r) == FORMAT ? access_new() : NULL;
    if (!access) return NULL;
    access->user = get_number(&r);
    access->group = get_number(&r);
    access->owner_type = get_number(&r);
    for (uint32_t left = get_number(&r); left && !r.bad; left--) {
        uint16_t prompt = (uint16_t)get_number(&r);
        const void *description = get(&r, true);
        struct cf_array *operations = list_of(0, NULL), *applications = NULL;
        for (uint32_t n = get_number(&r); n && !r.bad; n--) {
            const void *operation = get(&r, true);
            if (operation) d_CFArrayAppendValue(operations, operation);
            d_CFRelease(operation);
        }
        uint32_t n = get_number(&r);
        if (n != ANY) applications = list_of(0, NULL);
        for (; applications && n && !r.bad; n--) {
            const void *bytes = get(&r, false);
            struct trusted *t = bytes ? trusted_new(bytes) : NULL;
            if (t) d_CFArrayAppendValue(applications, t);
            d_CFRelease(t);
            d_CFRelease(bytes);
        }
        if (!r.bad) entry(access, operations, applications, description, prompt);
        d_CFRelease(operations);
        d_CFRelease(applications);
        d_CFRelease(description);
    }
    if (!r.bad) return access;
    d_CFRelease(access);
    return NULL;
}

/* ---- asking ---- */

enum { ALLOW, DENY, ALWAYS };
/* An alert, for a program that has a display to show it on and a main
 * thread that will. */
static int ask(const struct acl *a, bool change) {
    typedef int32_t alert(double, unsigned long, const void *, const void *, const void *, const void *, const void *, const void *, const void *,
                          const void *, unsigned long *);
    const char *x = getenv("DISPLAY"), *wayland = getenv("WAYLAND_DISPLAY");
    if (!((x && *x) || (wayland && *wayland)) || (gettid() != getpid() && !dx_global_lookup("_NSApp"))) return -1;
    const char *path = dx_main_path(), *name = strrchr(path, '/');
    char description[512] = "", header[1200];
    d_CFStringGetCString(a->description, description, sizeof description, CF_UTF8);
    snprintf(header, sizeof header, "“%.255s” wants to %s “%s” in your keychain.", name ? name + 1 : path,
             change ? "change who may use" : "use the confidential information stored in", description);
    struct cf_string *title = d_CFStringCreateWithCString(NULL, header, CF_UTF8);
    const void *(*text)(const char *) = (const void *(*)(const char *))d___CFStringMakeConstantString;
    unsigned long answer = 3;
    alert *show = dx_registry_lookup("_CFUserNotificationDisplayAlert");
    int32_t failed = show(0, 1, NULL, NULL, NULL, title, text("The item's access list does not name this program."), text("Allow"), text("Deny"),
                          change ? NULL : text("Always Allow"), &answer);
    d_CFRelease(title);
    return failed ? -1 : answer == 0 ? ALLOW : answer == 2 ? ALWAYS : DENY;
}
int32_t sec_access_allows(const struct cf_data *list, const char *operation, bool interact, struct cf_data **changed) {
    *changed = NULL;
    const struct cf_string *wanted = d___CFStringMakeConstantString(operation);
    struct sec_access *access = sec_access_from(list);
    if (!access) return AUTHENTICATION_FAILED;
    struct cf_array *entries = d_SecAccessCopyMatchingACLList(access, wanted);
    struct trusted *own = this_program();
    bool allowed = false;
    for (CFIndex i = 0; !allowed && i < d_CFArrayGetCount(entries); i++) {
        const struct acl *a = d_CFArrayGetValueAtIndex(entries, i);
        allowed = !a->applications || (own && has(a->applications, own));
    }
    int32_t status = allowed ? 0 : AUTHENTICATION_FAILED;
    if (!allowed && d_CFArrayGetCount(entries)) {
        struct acl *a = (struct acl *)d_CFArrayGetValueAtIndex(entries, 0);
        int answer = interact && sec_interaction ? ask(a, d_CFEqual(wanted, d_kSecACLAuthorizationChangeACL)) : -1;
        status = answer < 0 ? INTERACTION_NOT_ALLOWED : answer == DENY ? AUTHENTICATION_FAILED : 0;
        if (answer == ALWAYS && own) {
            struct cf_array *more = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
            for (CFIndex i = 0; i < d_CFArrayGetCount(a->applications); i++) d_CFArrayAppendValue(more, d_CFArrayGetValueAtIndex(a->applications, i));
            d_CFArrayAppendValue(more, own);
            d_CFRelease(a->applications);
            a->applications = more;
            *changed = sec_access_data(access);
        }
    }
    d_CFRelease(entries);
    d_CFRelease(access);
    return status;
}

/* ---- an item's ---- */

static bool is_item(const void *object) {
    return sec_is(object, CF_SEC_KEYCHAIN_ITEM) || sec_is(object, CF_SEC_KEY) || sec_is(object, CF_SEC_CERTIFICATE);
}
/* An item made without a list is any program's here, and says so. */
static int32_t d_SecKeychainItemCopyAccess(const void *object, struct sec_access **out) {
    if (!out) return SEC_PARAM;
    *out = NULL;
    if (!is_item(object)) return INVALID_ITEM;
    if (sec_is(object, CF_SEC_CERTIFICATE)) return NO_ACCESS_FOR_ITEM;
    struct cf_dict *item;
    int32_t status = sec_item_now(object, &item);
    if (status) return status;
    *out = sec_access_from(sec_get(item, "acls"));
    if (!*out) {
        const void *label = sec_get(item, "labl");
        struct cf_array *none = list_of(0, NULL);
        status = d_SecAccessCreate(sec_is(label, CF_STRING) ? label : d___CFStringMakeConstantString(""), none, out);
        for (CFIndex i = 0; !status && i < d_CFArrayGetCount((*out)->entries); i++) {
            struct acl *a = (struct acl *)d_CFArrayGetValueAtIndex((*out)->entries, i);
            d_CFRelease(a->applications);
            a->applications = NULL;
        }
        d_CFRelease(none);
    }
    d_CFRelease(item);
    return status;
}
DX_FN(SecKeychainItemCopyAccess);
static int32_t d_SecKeychainItemSetAccess(const void *object, const struct sec_access *access) {
    if (!is_item(object)) return INVALID_ITEM;
    if (!sec_is(access, CF_SEC_ACCESS)) return SEC_PARAM;
    if (sec_is(object, CF_SEC_CERTIFICATE)) return NO_ACCESS_FOR_ITEM;
    struct cf_dict *change = sec_dict();
    sec_set(change, "acls", access);
    int32_t status = sec_item_change(object, change);
    d_CFRelease(change);
    return status;
}
DX_FN(SecKeychainItemSetAccess);
