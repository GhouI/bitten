/* SecKeychain: the login keychain, and those a program makes for itself,
 * which are known by their path and are gone when the program ends. */
#include <pthread.h>
#include <string.h>
#include <unistd.h>

#include "keychain.h"

enum { BUFFER_TOO_SMALL = -25301, WRONG_VERSION = -25310 };

static struct sec_keychain *keychains;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static void keychain_destroy(void *object) { /* never: the list has one reference */
    struct sec_keychain *k = object;
    free(k->path);
    d_CFRelease(k->objects);
}
static const struct cf_ops keychain_ops = {.destroy = keychain_destroy};
CF_TYPE_ID(SecKeychain, CF_SEC_KEYCHAIN);

/* With the lock held. Names without a folder are in the user's. */
static struct sec_keychain *named(const char *path) {
    char whole[PATH_MAX];
    const char *home = getenv("HOME");
    if (*path == '/') snprintf(whole, sizeof whole, "%s", path);
    else snprintf(whole, sizeof whole, "%s/Library/Keychains/%s", home ? home : "", path);
    struct sec_keychain *k = keychains;
    while (k && strcmp(k->path, whole)) k = k->next;
    if (k || !(k = cf_alloc(NULL, sizeof *k, CF_SEC_KEYCHAIN, &keychain_ops))) return k;
    k->path = strdup(whole);
    k->objects = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    k->settings.version = 1;
    k->next = keychains;
    return keychains = k;
}
struct sec_keychain *sec_login_keychain(void) {
    static struct sec_keychain *login;
    pthread_mutex_lock(&lock);
    if (!login && (login = named("login.keychain-db"))) login->login = login->exists = true;
    pthread_mutex_unlock(&lock);
    return login;
}
struct sec_keychain *sec_target(const void *keychain) {
    return sec_is(keychain, CF_SEC_KEYCHAIN) ? (struct sec_keychain *)keychain : sec_login_keychain();
}

/* ---- the calls ---- */

static int32_t d_SecKeychainCopyDefault(struct sec_keychain **out) {
    if (!out) return SEC_PARAM;
    *out = (struct sec_keychain *)d_CFRetain(sec_login_keychain());
    return 0;
}
DX_FN(SecKeychainCopyDefault);
/* Whether it is there comes out when it is used. */
static int32_t d_SecKeychainOpen(const char *path, struct sec_keychain **out) {
    if (!path || !out) return SEC_PARAM;
    sec_login_keychain();
    pthread_mutex_lock(&lock);
    *out = (struct sec_keychain *)d_CFRetain(named(path));
    pthread_mutex_unlock(&lock);
    return *out ? 0 : SEC_ALLOCATE;
}
DX_FN(SecKeychainOpen);
/* The password would unlock it after a lock, which does not happen. */
static int32_t d_SecKeychainCreate(const char *path, uint32_t length, const void *password, Boolean prompt, const void *rights,
                                   struct sec_keychain **out) {
    if (out) *out = NULL;
    if (!path || (length && !password)) return SEC_PARAM;
    if (prompt) return INTERACTION_NOT_ALLOWED;
    sec_login_keychain();
    pthread_mutex_lock(&lock);
    struct sec_keychain *k = named(path);
    int32_t status = !k ? SEC_ALLOCATE : k->exists || !access(k->path, F_OK) ? DUPLICATE_KEYCHAIN : 0;
    if (!status) {
        k->exists = true;
        if (out) *out = (struct sec_keychain *)d_CFRetain(k);
    }
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(SecKeychainCreate);
static int32_t delete(const void *keychain) {
    if (!sec_is(keychain, CF_SEC_KEYCHAIN)) return INVALID_KEYCHAIN;
    struct sec_keychain *k = (struct sec_keychain *)keychain;
    if (k->login) return WRITE_PERMISSION; /* the store is every program's */
    pthread_mutex_lock(&lock);
    int32_t status = k->exists ? 0 : NO_SUCH_KEYCHAIN;
    k->exists = false;
    while (d_CFArrayGetCount(k->objects)) d_CFArrayRemoveValueAtIndex(k->objects, 0);
    pthread_mutex_unlock(&lock);
    return status;
}
static int32_t d_SecKeychainDelete(const void *which) {
    if (!sec_is(which, CF_ARRAY)) return delete(which);
    int32_t status = 0;
    for (CFIndex i = 0; !status && i < d_CFArrayGetCount(which); i++) status = delete(d_CFArrayGetValueAtIndex(which, i));
    return status;
}
DX_FN(SecKeychainDelete);
static int32_t d_SecKeychainSetSettings(const void *keychain, const void *settings) {
    struct sec_keychain *k = sec_target(keychain);
    if (!settings) return SEC_PARAM;
    if (!k->exists) return NO_SUCH_KEYCHAIN;
    if (*(const uint32_t *)settings != 1) return WRONG_VERSION;
    memcpy(&k->settings, settings, sizeof k->settings);
    return 0;
}
DX_FN(SecKeychainSetSettings);
static int32_t d_SecKeychainCopySettings(const void *keychain, void *settings) {
    struct sec_keychain *k = sec_target(keychain);
    if (!settings) return SEC_PARAM;
    if (!k->exists) return NO_SUCH_KEYCHAIN;
    memcpy(settings, &k->settings, sizeof k->settings);
    return 0;
}
DX_FN(SecKeychainCopySettings);
static int32_t d_SecKeychainGetStatus(const void *keychain, uint32_t *status) {
    if (!status) return SEC_PARAM;
    const struct sec_keychain *k = sec_target(keychain);
    if (!k->exists) return NO_SUCH_KEYCHAIN;
    *status = (k->login && sec_store_locked() ? 0 : 1) | 2 | 4; /* unlocked, readable, writable */
    return 0;
}
DX_FN(SecKeychainGetStatus);
static int32_t d_SecKeychainSetUserInteractionAllowed(Boolean allowed) {
    sec_interaction = allowed;
    return 0;
}
DX_FN(SecKeychainSetUserInteractionAllowed);
static int32_t d_SecKeychainGetUserInteractionAllowed(Boolean *allowed) {
    if (!allowed) return SEC_PARAM;
    *allowed = sec_interaction;
    return 0;
}
DX_FN(SecKeychainGetUserInteractionAllowed);
static int32_t d_SecKeychainGetPath(const void *keychain, uint32_t *length, char *path) {
    if (!length || !path) return SEC_PARAM;
    const char *from = sec_target(keychain)->path;
    if (*length <= strlen(from)) return BUFFER_TOO_SMALL;
    *length = (uint32_t)strlen(from);
    strcpy(path, from);
    return 0;
}
DX_FN(SecKeychainGetPath);

/* ---- what is in them ---- */

int32_t sec_keychain_put(struct sec_keychain *k, const void *object) {
    if (!k->exists) return NO_SUCH_KEYCHAIN;
    int32_t status = 0;
    pthread_mutex_lock(&lock);
    for (CFIndex i = 0; !status && i < d_CFArrayGetCount(k->objects); i++) {
        const void *other = d_CFArrayGetValueAtIndex(k->objects, i);
        if (d_CFEqual(other, object) || sec_same_password(other, object)) status = DUPLICATE_ITEM;
    }
    if (!status) d_CFArrayAppendValue(k->objects, object);
    pthread_mutex_unlock(&lock);
    return status;
}
bool sec_keychain_take(const void *object) {
    bool taken = false;
    pthread_mutex_lock(&lock);
    for (struct sec_keychain *k = keychains; k; k = k->next)
        for (CFIndex i = d_CFArrayGetCount(k->objects); i-- > 0;)
            if (d_CFEqual(d_CFArrayGetValueAtIndex(k->objects, i), object)) {
                d_CFArrayRemoveValueAtIndex(k->objects, i);
                taken = true;
            }
    pthread_mutex_unlock(&lock);
    return taken;
}
bool sec_keychain_holds(const void *object) {
    bool held = false;
    pthread_mutex_lock(&lock);
    for (struct sec_keychain *k = keychains; k && !held; k = k->next)
        for (CFIndex i = 0; !held && i < d_CFArrayGetCount(k->objects); i++) held = d_CFEqual(d_CFArrayGetValueAtIndex(k->objects, i), object);
    pthread_mutex_unlock(&lock);
    return held;
}
static bool includes(const void *where, const struct sec_keychain *k) {
    if (!where || where == k) return true;
    for (CFIndex i = 0; sec_is(where, CF_ARRAY) && i < d_CFArrayGetCount(where); i++)
        if (d_CFArrayGetValueAtIndex(where, i) == k) return true;
    return false;
}
bool sec_searches_login(const void *where) { return includes(where, sec_login_keychain()); }
struct cf_array *sec_keychain_objects(const void *where) {
    struct cf_array *all = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    pthread_mutex_lock(&lock);
    for (const struct sec_keychain *k = keychains; k; k = k->next)
        for (CFIndex i = 0; includes(where, k) && i < d_CFArrayGetCount(k->objects); i++)
            d_CFArrayAppendValue(all, d_CFArrayGetValueAtIndex(k->objects, i));
    pthread_mutex_unlock(&lock);
    return all;
}
