/* The older keychain calls, for generic passwords: a service, an account
 * and a secret. Items last as long as the program: nothing here writes a
 * password to disk, so an app asks again (or signs in again) next time. */
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "../corefoundation/cf.h"

typedef int32_t OSStatus;
enum { PARAM = -50, ALLOCATE = -108, DUPLICATE_ITEM = -25299, ITEM_NOT_FOUND = -25300, INVALID_ITEM = -25304 };
enum { ACCOUNT = 'acct', SERVICE = 'svce', LABEL = 'labl', GENERIC = 'genp' };

struct bytes { uint32_t length; char *data; };
struct item {
    struct cf_object base;
    struct bytes service, account, secret;
    struct item *next;
    bool listed;
};
struct attribute { uint32_t tag, length; void *data; };
struct attributes { uint32_t count; struct attribute *list; };
struct wanted { uint32_t count, *tags, *formats; };

static struct item *items;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static bool set(struct bytes *b, uint32_t length, const void *data) {
    char *copy = malloc((size_t)length + 1);
    if (!copy) return false;
    if (length) memcpy(copy, data, length);
    copy[length] = 0;
    if (b->data) explicit_bzero(b->data, b->length);
    free(b->data);
    *b = (struct bytes){length, copy};
    return true;
}
static bool same(const struct bytes *b, uint32_t length, const void *data) { return b->length == length && !memcmp(b->data, data, length); }
static void item_destroy(void *o) {
    struct item *i = o;
    struct bytes *all[] = {&i->service, &i->account, &i->secret};
    for (int k = 0; k < 3; k++) {
        if (all[k]->data) explicit_bzero(all[k]->data, all[k]->length);
        free(all[k]->data);
    }
}
static const struct cf_ops item_ops = {.destroy = item_destroy};
CF_TYPE_ID(SecKeychainItem, CF_SEC_KEYCHAIN_ITEM);

/* With the lock held. No service or account given matches any. */
static struct item *find(uint32_t service_length, const char *service, uint32_t account_length, const char *account) {
    struct item *i = items;
    while (i && ((service && !same(&i->service, service_length, service)) || (account && !same(&i->account, account_length, account)))) i = i->next;
    return i;
}
static OSStatus hand_out(const struct bytes *secret, uint32_t *length, void **data) {
    if (length) *length = secret->length;
    if (!data) return 0;
    struct bytes copy = {0, NULL};
    if (!set(&copy, secret->length, secret->data)) return ALLOCATE;
    *data = copy.data;
    return 0;
}

static OSStatus d_SecKeychainFindGenericPassword(const void *keychains, uint32_t service_length, const char *service, uint32_t account_length,
                                                 const char *account, uint32_t *length, void **data, struct item **found) {
    (void)keychains;
    if (length) *length = 0;
    if (data) *data = NULL;
    if (found) *found = NULL;
    pthread_mutex_lock(&lock);
    struct item *i = find(service_length, service, account_length, account);
    OSStatus status = i ? hand_out(&i->secret, length, data) : ITEM_NOT_FOUND;
    if (!status && found) *found = (struct item *)d_CFRetain(i);
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(SecKeychainFindGenericPassword);

static OSStatus d_SecKeychainAddGenericPassword(const void *keychain, uint32_t service_length, const char *service, uint32_t account_length,
                                                const char *account, uint32_t length, const void *data, struct item **added) {
    (void)keychain;
    if (added) *added = NULL;
    if ((service_length && !service) || (account_length && !account) || (length && !data)) return PARAM;
    pthread_mutex_lock(&lock);
    OSStatus status = 0;
    if (find(service_length, service ? service : "", account_length, account ? account : "")) {
        status = DUPLICATE_ITEM;
    } else {
        struct item *i = cf_alloc(NULL, sizeof *i, CF_SEC_KEYCHAIN_ITEM, &item_ops);
        if (!i || !set(&i->service, service_length, service) || !set(&i->account, account_length, account) || !set(&i->secret, length, data)) {
            if (i) d_CFRelease(i);
            status = ALLOCATE;
        } else {
            i->next = items;
            i->listed = true;
            items = i;
            if (added) *added = (struct item *)d_CFRetain(i);
        }
    }
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(SecKeychainAddGenericPassword);

static OSStatus d_SecKeychainItemModifyContent(struct item *i, const struct attributes *attributes, uint32_t length, const void *data) {
    if (!i || (length && !data)) return i ? PARAM : INVALID_ITEM;
    pthread_mutex_lock(&lock);
    bool done = i->listed;
    for (uint32_t k = 0; done && attributes && k < attributes->count; k++) {
        const struct attribute *a = &attributes->list[k];
        if (a->tag == ACCOUNT) done = set(&i->account, a->length, a->data);
        else if (a->tag == SERVICE) done = set(&i->service, a->length, a->data);
    }
    if (done && data) done = set(&i->secret, length, data);
    OSStatus status = done ? 0 : i->listed ? ALLOCATE : ITEM_NOT_FOUND;
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(SecKeychainItemModifyContent);
DX_EXPORT("_SecKeychainItemModifyAttributesAndData", d_SecKeychainItemModifyContent);

static OSStatus d_SecKeychainItemDelete(struct item *i) {
    if (!i) return INVALID_ITEM;
    pthread_mutex_lock(&lock);
    struct item **at = &items;
    while (*at && *at != i) at = &(*at)->next;
    bool listed = *at;
    if (listed) *at = i->next;
    i->listed = false;
    pthread_mutex_unlock(&lock);
    if (listed) d_CFRelease(i);
    return listed ? 0 : ITEM_NOT_FOUND;
}
DX_FN(SecKeychainItemDelete);

static OSStatus d_SecKeychainItemFreeAttributesAndData(struct attributes *attributes, void *data) {
    for (uint32_t k = 0; attributes && k < attributes->count; k++) free(attributes->list[k].data);
    if (attributes) free(attributes->list);
    free(attributes);
    free(data);
    return 0;
}
DX_FN(SecKeychainItemFreeAttributesAndData);
/* This list's own memory is the caller's. */
static OSStatus d_SecKeychainItemFreeContent(struct attributes *attributes, void *data) {
    for (uint32_t k = 0; attributes && k < attributes->count; k++) {
        free(attributes->list[k].data);
        attributes->list[k].data = NULL;
    }
    free(data);
    return 0;
}
DX_FN(SecKeychainItemFreeContent);

/* A copy of an attribute; one the item lacks is empty. */
static void copy_attribute(const struct item *i, struct attribute *a) {
    const struct bytes *from = a->tag == ACCOUNT ? &i->account : a->tag == SERVICE || a->tag == LABEL ? &i->service : NULL;
    struct bytes copy = {0, NULL};
    if (from) set(&copy, from->length, from->data);
    a->length = copy.length;
    a->data = copy.data;
}
static OSStatus d_SecKeychainItemCopyContent(struct item *i, uint32_t *class, struct attributes *attributes, uint32_t *length, void **data) {
    if (!i) return INVALID_ITEM;
    if (class) *class = GENERIC;
    pthread_mutex_lock(&lock);
    for (uint32_t k = 0; attributes && k < attributes->count; k++) copy_attribute(i, &attributes->list[k]);
    OSStatus status = length || data ? hand_out(&i->secret, length, data) : 0;
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(SecKeychainItemCopyContent);
static OSStatus d_SecKeychainItemCopyAttributesAndData(struct item *i, const struct wanted *wanted, uint32_t *class, struct attributes **out,
                                                       uint32_t *length, void **data) {
    if (out) *out = NULL;
    struct attributes *a = out && wanted ? calloc(1, sizeof *a) : NULL;
    if (a) {
        a->list = calloc(wanted->count, sizeof *a->list);
        a->count = a->list ? wanted->count : 0;
        for (uint32_t k = 0; k < a->count; k++) a->list[k].tag = wanted->tags[k];
    }
    OSStatus status = d_SecKeychainItemCopyContent(i, class, a, length, data);
    if (status) d_SecKeychainItemFreeAttributesAndData(a, NULL);
    else if (out) *out = a;
    return status;
}
DX_FN(SecKeychainItemCopyAttributesAndData);
