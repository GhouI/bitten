/* SCDynamicStore: a session with the machine's configuration that is told of
 * network changes. Keys are the ones macOS publishes for interfaces
 * ("State:/Network/Interface/en0/IPv4") and "State:/Network/Global/IPv4".
 * Global keys have values, read when asked for from the kernel's routing
 * tables and /etc/resolv.conf. */
#include <arpa/inet.h>
#include <pthread.h>
#include <regex.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>

#include "../corefoundation/cf.h"
#include "netwatch.h"

struct cf_dict *sc_proxy_settings(void); /* proxies.c */

#define NAMES(X)                                                                                                       \
    X(kSCDynamicStoreDomainState, "State:") X(kSCDynamicStoreDomainSetup, "Setup:") X(kSCCompAnyRegex, "[^/]+")        \
    X(kSCCompNetwork, "Network") X(kSCCompInterface, "Interface") X(kSCCompService, "Service")                         \
    X(kSCCompGlobal, "Global") X(kSCEntNetIPv4, "IPv4") X(kSCEntNetIPv6, "IPv6") X(kSCEntNetDNS, "DNS")                \
    X(kSCEntNetLink, "Link") X(kSCEntNetProxies, "Proxies") X(kSCNetworkInterfaceTypeModem, "Modem")                   \
    X(kSCNetworkInterfaceTypePPP, "PPP") X(kSCEntNetInterface, "Interface")                                            \
    X(kSCDynamicStorePropNetPrimaryInterface, "PrimaryInterface")                                                      \
    X(kSCDynamicStorePropNetPrimaryService, "PrimaryService") X(kSCDynamicStorePropNetInterfaces, "Interfaces")        \
    X(kSCPropNetIPv4Router, "Router") X(kSCPropNetIPv6Router, "Router")                                                \
    X(kSCPropNetDNSServerAddresses, "ServerAddresses") X(kSCPropNetDNSSearchDomains, "SearchDomains")                  \
    X(kSCPropNetDNSDomainName, "DomainName") X(kSCDynamicStoreUseSessionKeys, "UseSessionKeys")
#define DECLARE(name, text) static const struct cf_string *d_##name; DX_EXPORT("_" #name, &d_##name);
NAMES(DECLARE)
__attribute__((constructor)) static void init_names(void) {
#define INIT(name, text) d_##name = d___CFStringMakeConstantString(text);
    NAMES(INIT)
}

enum { SC_OK = 0, SC_FAILED = 1001, SC_INVALID_ARGUMENT = 1002, SC_NO_KEY = 1004 };
static __thread int last_error;
static int d_SCError(void) { return last_error; }
DX_FN(SCError);
static const char *d_SCErrorString(int code) {
    switch (code) {
    case SC_OK: return "Success!";
    case SC_FAILED: return "Failed!";
    case SC_INVALID_ARGUMENT: return "Invalid argument";
    case 1003: return "Permission denied";
    case SC_NO_KEY: return "No such key";
    case 1005: return "Data associated with key already defined";
    case 1006: return "Preference session not active";
    case 2001: return "Configuration daemon not (no longer) available";
    default: return "Unknown error";
    }
}
DX_FN(SCErrorString);
static const void *result(const void *value) {
    last_error = value ? SC_OK : SC_NO_KEY;
    return value;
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
    void *source;             /* its run loop source, while there is one */
    struct news *undelivered; /* for the source to deliver, oldest first */
    struct net_listener listener;
};
struct news {
    struct store *store;
    struct cf_array *keys;
    struct news *next;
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
static void tell(void *arg) {
    struct news *news = arg;
    if (news->store->callback) news->store->callback(news->store, news->keys, news->store->context.info);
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
    *news = (struct news){(struct store *)d_CFRetain(s), list, NULL};
    pthread_mutex_lock(&s->lock);
    void *source = s->source ? (void *)d_CFRetain(s->source) : NULL;
    if (source) {
        struct news **last = &s->undelivered;
        while (*last) last = &(*last)->next;
        *last = news;
    }
    pthread_mutex_unlock(&s->lock);
    if (source) {
        ((void (*)(void *))dx_registry_lookup("_CFRunLoopSourceSignal"))(source);
        d_CFRelease(source);
        return;
    }
    void (*async_f)(void *, void *, void (*)(void *)) =
        (void (*)(void *, void *, void (*)(void *)))dx_registry_lookup("_dispatch_async_f");
    async_f(s->queue, news, tell);
}

static struct store *d_SCDynamicStoreCreate(const void *allocator, const void *name, store_callback callback,
                                            const struct store_context *context) {
    (void)name;
    struct store *s = cf_alloc(allocator, sizeof *s, CF_SC_STORE, &store_ops);
    last_error = s ? SC_OK : SC_FAILED;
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
/* The one option is about keys a session adds, and none can be added. */
static struct store *d_SCDynamicStoreCreateWithOptions(const void *allocator, const void *name, const void *options,
                                                       store_callback callback, const struct store_context *context) {
    (void)options;
    return d_SCDynamicStoreCreate(allocator, name, callback, context);
}
DX_FN(SCDynamicStoreCreateWithOptions);
static Boolean d_SCDynamicStoreSetNotificationKeys(struct store *s, const struct cf_array *keys, const struct cf_array *patterns) {
    last_error = s ? SC_OK : SC_INVALID_ARGUMENT;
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
    last_error = s && s->callback ? SC_OK : SC_INVALID_ARGUMENT;
    if (last_error) return 0;
    set_queue(s, queue);
    return 1;
}
DX_FN(SCDynamicStoreSetDispatchQueue);
/* The source belongs to whatever run loop the program adds it to, and calls
 * back there. */
static void source_perform(void *info) {
    struct store *s = info;
    pthread_mutex_lock(&s->lock);
    struct news *news = s->undelivered;
    s->undelivered = NULL;
    pthread_mutex_unlock(&s->lock);
    while (news) {
        struct news *next = news->next;
        tell(news);
        news = next;
    }
}
static void source_gone(const void *info) {
    struct store *s = (struct store *)info;
    net_unlisten(&s->listener);
    pthread_mutex_lock(&s->lock);
    s->source = NULL;
    pthread_mutex_unlock(&s->lock);
    d_CFRelease(s);
}
static const void *d_SCDynamicStoreCreateRunLoopSource(const void *allocator, struct store *s, CFIndex order) {
    const void *(*create)(const void *, CFIndex, void *) =
        (const void *(*)(const void *, CFIndex, void *))dx_global_lookup("_CFRunLoopSourceCreate");
    last_error = s && create && !s->queue && !s->source ? SC_OK : SC_INVALID_ARGUMENT;
    if (last_error) return NULL;
    void *context[10] = {0, s, NULL, (void *)source_gone, [9] = (void *)source_perform};
    void *source = (void *)create(allocator, order, context);
    if (!source) return NULL;
    d_CFRetain(s);
    s->source = source;
    net_listen(&s->listener);
    return source;
}
DX_FN(SCDynamicStoreCreateRunLoopSource);
static const void *string(const char *s) { return d_CFStringCreateWithCString(NULL, s, CF_UTF8); }
static struct cf_dict *dictionary(const struct cf_string **keys, const void **values, int n) {
    struct cf_dict *d = n ? d_CFDictionaryCreate(NULL, (const void **)keys, values, n, &d_kCFTypeDictionaryKeyCallBacks,
                                                 &d_kCFTypeDictionaryValueCallBacks) : NULL;
    for (int i = 0; i < n; i++) d_CFRelease(values[i]);
    return d;
}
/* The interface and router of the default route with the lowest metric. */
static struct cf_dict *default_route(bool v6) {
    char line[512], name[64], best[64] = "", router[INET6_ADDRSTRLEN] = "";
    unsigned lowest = ~0u;
    FILE *f = fopen(v6 ? "/proc/net/ipv6_route" : "/proc/net/route", "re");
    while (f && fgets(line, sizeof line, f)) {
        unsigned flags, metric;
        char text[INET6_ADDRSTRLEN] = "";
        if (v6) {
            char to[33], via[33];
            unsigned bits;
            unsigned char address[16] = {0};
            if (sscanf(line, "%32s %x %*s %*s %32s %x %*s %*s %x %63s", to, &bits, via, &metric, &flags, name) != 6) continue;
            if (bits || strspn(to, "0") != 32 || !strcmp(name, "lo")) continue;
            for (int i = 0; i < 16; i++) sscanf(via + 2 * i, "%2hhx", &address[i]);
            inet_ntop(AF_INET6, address, text, sizeof text);
        } else {
            unsigned to, mask;
            struct in_addr via;
            if (sscanf(line, "%63s %x %x %x %*d %*d %u %x", name, &to, &via.s_addr, &flags, &metric, &mask) != 6) continue;
            if (to || mask) continue;
            inet_ntop(AF_INET, &via, text, sizeof text);
        }
        if (!(flags & 1) || metric >= lowest) continue; /* RTF_UP */
        lowest = metric;
        strcpy(best, name);
        strcpy(router, flags & 2 ? text : ""); /* RTF_GATEWAY */
    }
    if (f) fclose(f);
    if (!*best) return NULL;
    const struct cf_string *keys[] = {d_kSCDynamicStorePropNetPrimaryInterface, d_kSCPropNetIPv4Router};
    const void *values[] = {string(best), *router ? string(router) : NULL};
    return dictionary(keys, values, *router ? 2 : 1);
}
static struct cf_dict *name_servers(void) {
    char line[1024], *save;
    const void *servers[16], *domains[16], *values[2];
    const struct cf_string *keys[2];
    int ns = 0, nd = 0, n = 0;
    FILE *f = fopen("/etc/resolv.conf", "re");
    while (f && fgets(line, sizeof line, f)) {
        char *word = strtok_r(line, " \t\r\n", &save), *value;
        if (!word || (strcmp(word, "nameserver") && strcmp(word, "search"))) continue;
        while ((value = strtok_r(NULL, " \t\r\n", &save)) && *value != '#') {
            if (*word == 'n' && ns < 16) servers[ns++] = string(value);
            else if (*word == 's' && nd < 16) domains[nd++] = string(value);
        }
    }
    if (f) fclose(f);
    if (ns) {
        keys[n] = d_kSCPropNetDNSServerAddresses;
        values[n++] = d_CFArrayCreate(NULL, servers, ns, &d_kCFTypeArrayCallBacks);
    }
    if (nd) {
        keys[n] = d_kSCPropNetDNSSearchDomains;
        values[n++] = d_CFArrayCreate(NULL, domains, nd, &d_kCFTypeArrayCallBacks);
    }
    for (int i = 0; i < ns; i++) d_CFRelease(servers[i]);
    for (int i = 0; i < nd; i++) d_CFRelease(domains[i]);
    return dictionary(keys, values, n);
}

static const void *d_SCDynamicStoreCopyValue(const struct store *s, const struct cf_string *key) {
    static const char global[] = "State:/Network/Global/";
    char text[256];
    if (!key) {
        last_error = SC_INVALID_ARGUMENT;
        return NULL;
    }
    if (!d_CFStringGetCString(CF_STR(key), text, sizeof text, CF_UTF8) || strncmp(text, global, sizeof global - 1))
        return result(NULL);
    const char *entity = text + sizeof global - 1;
    return result(!strcmp(entity, "IPv4") ? default_route(false) : !strcmp(entity, "IPv6") ? default_route(true) :
                  !strcmp(entity, "DNS") ? name_servers() : !strcmp(entity, "Proxies") ? sc_proxy_settings() : NULL);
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
static struct cf_string *d_SCDynamicStoreKeyCreateProxies(const void *allocator) {
    return d_CFStringCreateWithCString(allocator, "State:/Network/Global/Proxies", CF_UTF8);
}
DX_FN(SCDynamicStoreKeyCreateProxies);
