/* SCDynamicStore: a session with the machine's configuration that is told of
 * network changes. Keys are the ones macOS publishes for interfaces
 * ("State:/Network/Interface/en0/IPv4") and "State:/Network/Global/IPv4".
 * Their values are not provided. */
#include <pthread.h>
#include <regex.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>

#include "../corefoundation/cf.h"
#include "netwatch.h"

#define NAMES(X)                                                                                                       \
    X(kSCDynamicStoreDomainState, "State:") X(kSCDynamicStoreDomainSetup, "Setup:") X(kSCCompAnyRegex, "[^/]+")        \
    X(kSCCompNetwork, "Network") X(kSCCompInterface, "Interface") X(kSCCompService, "Service")                         \
    X(kSCCompGlobal, "Global") X(kSCEntNetIPv4, "IPv4") X(kSCEntNetIPv6, "IPv6") X(kSCEntNetDNS, "DNS")                \
    X(kSCEntNetLink, "Link") X(kSCEntNetProxies, "Proxies") X(kSCNetworkInterfaceTypeModem, "Modem")                   \
    X(kSCNetworkInterfaceTypePPP, "PPP")
#define DECLARE(name, text) static const struct cf_string *d_##name; DX_EXPORT("_" #name, &d_##name);
NAMES(DECLARE)
__attribute__((constructor)) static void init_names(void) {
#define INIT(name, text) d_##name = d___CFStringMakeConstantString(text);
    NAMES(INIT)
}

typedef void (*store_callback)(const void *store, const struct cf_array *changed, void *info);
struct store_context {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *);
    void (*release)(const void *);
    struct cf_string *(*describe)(const void *);
};
struct store {
    struct cf_object base;
    store_callback callback;
    struct store_context context;
    pthread_mutex_t lock;
    struct cf_array *keys, *patterns;
    void *queue;
    struct net_listener listener;
};
static void dispatch_object(const char *function, void *object) {
    void (*fn)(void *) = (void (*)(void *))dx_registry_lookup(function);
    if (object && fn) fn(object);
}
static void set_queue(struct store *s, void *queue) {
    if (s->queue) net_unlisten(&s->listener); /* none of its calls run from here on */
    dispatch_object("_dispatch_release", s->queue);
    dispatch_object("_dispatch_retain", queue);
    s->queue = queue;
    if (queue) net_listen(&s->listener);
}
static void store_destroy(void *object) {
    struct store *s = object;
    set_queue(s, NULL);
    if (s->context.release && s->context.info) s->context.release(s->context.info);
    if (s->keys) d_CFRelease(s->keys);
    if (s->patterns) d_CFRelease(s->patterns);
    pthread_mutex_destroy(&s->lock);
}
static const struct cf_ops store_ops = {.destroy = store_destroy};
CF_TYPE_ID(SCDynamicStore, CF_SC_STORE);

static bool wanted(const struct cf_array *list, const char *key, bool patterns) {
    for (CFIndex i = 0, n = list ? d_CFArrayGetCount(list) : 0; i < n; i++) {
        char text[512];
        const struct cf_string *item = CF_STR((const struct cf_string *)d_CFArrayGetValueAtIndex(list, i));
        if (!item || !d_CFStringGetCString(item, text, sizeof text, CF_UTF8)) continue;
        regex_t re;
        if (!patterns ? strcmp(text, key) : regcomp(&re, text, REG_EXTENDED)) continue;
        if (!patterns) return true;
        regmatch_t whole;
        bool match = !regexec(&re, key, 1, &whole, 0) && !whole.rm_so && !key[whole.rm_eo];
        regfree(&re);
        if (match) return true;
    }
    return false;
}
struct news {
    struct store *store;
    struct cf_array *keys;
};
static void tell(void *arg) {
    struct news *news = arg;
    if (news->store->queue) news->store->callback(news->store, news->keys, news->store->context.info);
    d_CFRelease(news->keys);
    d_CFRelease(news->store);
    free(news);
}
static void changed(void *context, const struct net_change *changes, int count) {
    struct store *s = context;
    const void *keys[128 + 2];
    CFIndex found = 0;
    bool global[2] = {false, false};
    pthread_mutex_lock(&s->lock);
    for (int i = 0; i < count + 2; i++) {
        char key[128];
        if (i < count) {
            int family = changes[i].family;
            if (family) global[family == AF_INET6] = true;
            if (!changes[i].interface[0]) continue;
            snprintf(key, sizeof key, "State:/Network/Interface/%s/%s", changes[i].interface,
                     !family ? "Link" : family == AF_INET6 ? "IPv6" : "IPv4");
        } else {
            if (!global[i - count]) continue;
            snprintf(key, sizeof key, "State:/Network/Global/%s", i - count ? "IPv6" : "IPv4");
        }
        if (found < 130 && (wanted(s->keys, key, false) || wanted(s->patterns, key, true)))
            keys[found++] = d_CFStringCreateWithCString(NULL, key, CF_UTF8);
    }
    pthread_mutex_unlock(&s->lock);
    if (!found) return;
    struct cf_array *list = d_CFArrayCreate(NULL, keys, found, &d_kCFTypeArrayCallBacks);
    while (found) d_CFRelease(keys[--found]);
    struct news *news = list ? malloc(sizeof *news) : NULL;
    if (!news) return;
    *news = (struct news){(struct store *)d_CFRetain(s), list};
    void (*async_f)(void *, void *, void (*)(void *)) =
        (void (*)(void *, void *, void (*)(void *)))dx_registry_lookup("_dispatch_async_f");
    async_f(s->queue, news, tell);
}

static struct store *d_SCDynamicStoreCreate(const void *allocator, const void *name, store_callback callback,
                                            const struct store_context *context) {
    (void)name;
    struct store *s = cf_alloc(allocator, sizeof *s, CF_SC_STORE, &store_ops);
    if (!s) return NULL;
    pthread_mutex_init(&s->lock, NULL);
    s->callback = callback;
    s->listener = (struct net_listener){.changed = changed, .context = s};
    if (context) {
        s->context = *context;
        if (context->retain && context->info) s->context.info = (void *)context->retain(context->info);
    }
    return s;
}
DX_FN(SCDynamicStoreCreate);
static Boolean d_SCDynamicStoreSetNotificationKeys(struct store *s, const struct cf_array *keys, const struct cf_array *patterns) {
    if (!s) return 0;
    struct cf_array *k = keys ? d_CFArrayCreateCopy(NULL, keys) : NULL, *p = patterns ? d_CFArrayCreateCopy(NULL, patterns) : NULL;
    pthread_mutex_lock(&s->lock);
    struct cf_array *old_keys = s->keys, *old_patterns = s->patterns;
    s->keys = k;
    s->patterns = p;
    pthread_mutex_unlock(&s->lock);
    if (old_keys) d_CFRelease(old_keys);
    if (old_patterns) d_CFRelease(old_patterns);
    return 1;
}
DX_FN(SCDynamicStoreSetNotificationKeys);
static Boolean d_SCDynamicStoreSetDispatchQueue(struct store *s, void *queue) {
    if (!s || !s->callback) return 0;
    set_queue(s, queue);
    return 1;
}
DX_FN(SCDynamicStoreSetDispatchQueue);
/* The callbacks come on the main queue, which the main run loop drains; the
 * source itself never fires. */
static const void *d_SCDynamicStoreCreateRunLoopSource(const void *allocator, struct store *s, CFIndex order) {
    const void *(*create)(const void *, CFIndex, void *) =
        (const void *(*)(const void *, CFIndex, void *))dx_global_lookup("_CFRunLoopSourceCreate");
    if (!create || !d_SCDynamicStoreSetDispatchQueue(s, dx_registry_lookup("__dispatch_main_q"))) return NULL;
    void *none[10] = {0};
    return create(allocator, order, none);
}
DX_FN(SCDynamicStoreCreateRunLoopSource);
static const void *d_SCDynamicStoreCopyValue(const void *store, const void *key) {
    (void)store; (void)key;
    return NULL;
}
DX_FN(SCDynamicStoreCopyValue);

static struct cf_string *joined(const struct cf_string *domain, const char *middle, const struct cf_string *name,
                                const struct cf_string *entity) {
    char d[64], n[128] = "", e[128] = "", key[400];
    domain = CF_STR(domain), name = CF_STR(name), entity = CF_STR(entity);
    if (!domain || !d_CFStringGetCString(domain, d, sizeof d, CF_UTF8)) return NULL;
    if (name && !d_CFStringGetCString(name, n, sizeof n, CF_UTF8)) return NULL;
    if (entity && !d_CFStringGetCString(entity, e, sizeof e, CF_UTF8)) return NULL;
    snprintf(key, sizeof key, "%s/Network/%s%s%s%s%s", d, middle, name ? "/" : "", n, entity ? "/" : "", e);
    return d_CFStringCreateWithCString(NULL, key, CF_UTF8);
}
#define KEY_CALL(name, middle)                                                                                         \
    static struct cf_string *d_##name(const void *allocator, const struct cf_string *domain,                           \
                                      const struct cf_string *item, const struct cf_string *entity) {                  \
        (void)allocator;                                                                                               \
        return joined(domain, middle, item, entity);                                                                   \
    }                                                                                                                  \
    DX_FN(name)
KEY_CALL(SCDynamicStoreKeyCreateNetworkInterfaceEntity, "Interface");
KEY_CALL(SCDynamicStoreKeyCreateNetworkServiceEntity, "Service");
static struct cf_string *d_SCDynamicStoreKeyCreateNetworkGlobalEntity(const void *allocator, const struct cf_string *domain,
                                                                      const struct cf_string *entity) {
    (void)allocator;
    return joined(domain, "Global", NULL, entity);
}
DX_FN(SCDynamicStoreKeyCreateNetworkGlobalEntity);
