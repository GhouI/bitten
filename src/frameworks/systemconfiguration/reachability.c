/* SCNetworkReachability: whether packets for an address or a host can leave
 * this machine, which the kernel's routes say, and being told when that
 * changes. As on macOS, "reachable" promises nothing about the other end. A
 * host's name is not looked up: it is reachable when there is a way out. */
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <pthread.h>
#include <stdbool.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#include "../corefoundation/cf.h"
#include "darwin_abi.h"
#include "netwatch.h"
#include "sc.h"

enum { REACHABLE = 1 << 1, IS_LOCAL = 1 << 16, IS_DIRECT = 1 << 17 };

typedef void (*reach_callback)(const void *target, uint32_t flags, void *info);
struct target {
    struct cf_object base;
    struct sockaddr_storage local, remote; /* family 0: none given */
    char *name;
    pthread_mutex_t lock;
    reach_callback callback;
    struct sc_context context;
    void *queue;
    struct { void *loop; const void *mode; } loops[8];
    int loop_count;
    bool listening;
    uint32_t known; /* the flags last told */
    struct net_listener listener;
};

static socklen_t size_of(const struct sockaddr_storage *a) {
    return a->ss_family == AF_INET6 ? sizeof(struct sockaddr_in6) : sizeof(struct sockaddr_in);
}
static bool same_host(const struct sockaddr *a, const struct sockaddr_storage *b) {
    if (!a || a->sa_family != b->ss_family) return false;
    if (a->sa_family == AF_INET)
        return ((const struct sockaddr_in *)a)->sin_addr.s_addr == ((const struct sockaddr_in *)b)->sin_addr.s_addr;
    return a->sa_family == AF_INET6 &&
           !memcmp(&((const struct sockaddr_in6 *)a)->sin6_addr, &((const struct sockaddr_in6 *)b)->sin6_addr, 16);
}
/* Whether an address is one of this machine's, or on a network it is on. */
static uint32_t nearness(const struct sockaddr_storage *to) {
    struct ifaddrs *all;
    uint32_t flags = 0;
    if (getifaddrs(&all)) return 0;
    for (struct ifaddrs *a = all; a; a = a->ifa_next) {
        if (same_host(a->ifa_addr, to)) flags |= IS_LOCAL;
        if (!a->ifa_addr || !a->ifa_netmask || a->ifa_addr->sa_family != to->ss_family) continue;
        bool v6 = to->ss_family == AF_INET6;
        size_t n = v6 ? 16 : 4, at = v6 ? offsetof(struct sockaddr_in6, sin6_addr) : offsetof(struct sockaddr_in, sin_addr);
        const uint8_t *own = (const uint8_t *)a->ifa_addr + at, *mask = (const uint8_t *)a->ifa_netmask + at,
                      *want = (const uint8_t *)to + at;
        size_t i = 0;
        while (i < n && !((own[i] ^ want[i]) & mask[i])) i++;
        if (i == n) flags |= IS_DIRECT;
    }
    freeifaddrs(all);
    return flags;
}
/* Connecting a datagram socket sends nothing, and fails without a route. */
static uint32_t route_to(const struct sockaddr_storage *from, const struct sockaddr_storage *to) {
    struct sockaddr_storage where = *to;
    if (where.ss_family != AF_INET && where.ss_family != AF_INET6) return 0;
    if (!((struct sockaddr_in *)&where)->sin_port) ((struct sockaddr_in *)&where)->sin_port = htons(9);
    int fd = socket(where.ss_family, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return 0;
    struct sockaddr_storage source = *from;
    ((struct sockaddr_in *)&source)->sin_port = 0;
    bool ok = (from->ss_family != where.ss_family || !bind(fd, (struct sockaddr *)&source, size_of(&source))) &&
              !connect(fd, (struct sockaddr *)&where, size_of(&where));
    close(fd);
    return ok ? REACHABLE | nearness(to) : 0;
}
static bool any_address(const struct sockaddr_storage *a) {
    static const struct in6_addr zero;
    return a->ss_family == AF_INET6 ? !memcmp(&((const struct sockaddr_in6 *)a)->sin6_addr, &zero, 16)
                                    : !((const struct sockaddr_in *)a)->sin_addr.s_addr;
}
static uint32_t way_out(void) { return sc_has_default_route(false) || sc_has_default_route(true) ? REACHABLE : 0; }
static uint32_t flags_of(const struct target *t) {
    if (t->name) {
        struct sockaddr_storage a = {0};
        if (!strcasecmp(t->name, "localhost")) return REACHABLE | IS_LOCAL;
        if (inet_pton(AF_INET, t->name, &((struct sockaddr_in *)&a)->sin_addr) == 1) a.ss_family = AF_INET;
        else if (inet_pton(AF_INET6, t->name, &((struct sockaddr_in6 *)&a)->sin6_addr) == 1) a.ss_family = AF_INET6;
        return a.ss_family ? route_to(&t->local, &a) : way_out();
    }
    if (!t->remote.ss_family) return t->local.ss_family && nearness(&t->local) & IS_LOCAL ? REACHABLE | IS_LOCAL : 0;
    /* 0.0.0.0 stands for the network as a whole */
    if (any_address(&t->remote)) return sc_has_default_route(t->remote.ss_family == AF_INET6) ? REACHABLE : 0;
    return route_to(&t->local, &t->remote);
}

/* ---- telling of changes ---- */

static void call_back(void *arg) {
    struct target *t = arg;
    pthread_mutex_lock(&t->lock);
    reach_callback callback = t->queue || t->loop_count ? t->callback : NULL;
    void *info = t->context.info;
    uint32_t flags = t->known;
    pthread_mutex_unlock(&t->lock);
    if (callback) callback(t, flags, info);
    d_CFRelease(t);
}
static void changed(void *context, const struct net_change *changes, int count) {
    struct target *t = context;
    (void)changes, (void)count;
    uint32_t flags = flags_of(t);
    pthread_mutex_lock(&t->lock);
    if (flags != t->known) {
        t->known = flags;
        void (*on_loop)(void *, const void *, void (*)(void *), void *) = cf_foundation_function("_bitten_call_on_loop");
        void (*async_f)(void *, void *, void (*)(void *)) = (void (*)(void *, void *, void (*)(void *)))dx_registry_lookup("_dispatch_async_f");
        if (t->queue) async_f(t->queue, (void *)d_CFRetain(t), call_back);
        for (int i = 0; on_loop && i < t->loop_count; i++) on_loop(t->loops[i].loop, t->loops[i].mode, call_back, (void *)d_CFRetain(t));
    }
    pthread_mutex_unlock(&t->lock);
}
/* Listens while there is somewhere to call back on. */
static void settle(struct target *t) {
    bool want = t->queue || t->loop_count;
    if (want == t->listening) return;
    t->listening = want;
    if (want) {
        t->known = flags_of(t);
        net_listen(&t->listener);
    } else net_unlisten(&t->listener);
}
static void take_queue(struct target *t, void *queue) {
    void (*retain)(void *) = (void (*)(void *))dx_registry_lookup("_dispatch_retain");
    void (*release)(void *) = (void (*)(void *))dx_registry_lookup("_dispatch_release");
    if (queue) retain(queue);
    pthread_mutex_lock(&t->lock);
    void *old = t->queue;
    t->queue = queue;
    pthread_mutex_unlock(&t->lock);
    if (old) release(old);
}

static void target_destroy(void *object) {
    struct target *t = object;
    if (t->listening) net_unlisten(&t->listener);
    take_queue(t, NULL);
    for (int i = 0; i < t->loop_count; i++) d_CFRelease(t->loops[i].loop), d_CFRelease(t->loops[i].mode);
    if (t->context.release && t->context.info) t->context.release(t->context.info);
    pthread_mutex_destroy(&t->lock);
    free(t->name);
}
static const struct cf_ops target_ops = {.destroy = target_destroy};
CF_TYPE_ID(SCNetworkReachability, CF_SC_REACHABILITY);

static struct target *create(const void *allocator, const void *local, const void *remote, const char *name) {
    struct sockaddr_storage from = {0}, to = {0};
    /* a Darwin address says its own length first */
    if ((local && dx_sockaddr_to_host(local, *(const uint8_t *)local, (struct sockaddr *)&from) < 0) ||
        (remote && dx_sockaddr_to_host(remote, *(const uint8_t *)remote, (struct sockaddr *)&to) < 0) ||
        (!local && !remote && !(name && *name))) {
        sc_set_error(SC_INVALID_ARGUMENT);
        return NULL;
    }
    struct target *t = cf_alloc(allocator, sizeof *t, CF_SC_REACHABILITY, &target_ops);
    sc_set_error(t ? SC_OK : SC_FAILED);
    if (!t) return NULL;
    pthread_mutex_init(&t->lock, NULL);
    t->local = from;
    t->remote = to;
    t->name = name ? strdup(name) : NULL;
    t->listener = (struct net_listener){.changed = changed, .context = t};
    return t;
}
static struct target *d_SCNetworkReachabilityCreateWithAddress(const void *allocator, const void *address) {
    return create(allocator, NULL, address, NULL);
}
DX_FN(SCNetworkReachabilityCreateWithAddress);
static struct target *d_SCNetworkReachabilityCreateWithAddressPair(const void *allocator, const void *local, const void *remote) {
    return create(allocator, local, remote, NULL);
}
DX_FN(SCNetworkReachabilityCreateWithAddressPair);
static struct target *d_SCNetworkReachabilityCreateWithName(const void *allocator, const char *name) {
    return create(allocator, NULL, NULL, name);
}
DX_FN(SCNetworkReachabilityCreateWithName);

static Boolean d_SCNetworkReachabilityGetFlags(const struct target *t, uint32_t *flags) {
    sc_set_error(t ? SC_OK : SC_INVALID_ARGUMENT);
    if (!t) return 0;
    if (flags) *flags = flags_of(t);
    return 1;
}
DX_FN(SCNetworkReachabilityGetFlags);
static Boolean d_SCNetworkReachabilitySetCallback(struct target *t, reach_callback callback, const struct sc_context *context) {
    sc_set_error(t ? SC_OK : SC_INVALID_ARGUMENT);
    if (!t) return 0;
    struct sc_context next = {0};
    if (callback && context) {
        next = *context;
        if (next.retain && next.info) next.info = (void *)next.retain(next.info);
    }
    pthread_mutex_lock(&t->lock);
    struct sc_context old = t->context;
    t->callback = callback;
    t->context = next;
    pthread_mutex_unlock(&t->lock);
    if (old.release && old.info) old.release(old.info);
    return 1;
}
DX_FN(SCNetworkReachabilitySetCallback);
/* A target calls back on a queue or on run loops, not both. */
static Boolean d_SCNetworkReachabilitySetDispatchQueue(struct target *t, void *queue) {
    bool ok = t && !(queue && (t->queue || t->loop_count));
    sc_set_error(ok ? SC_OK : SC_INVALID_ARGUMENT);
    if (!ok) return 0;
    take_queue(t, queue);
    settle(t);
    return 1;
}
DX_FN(SCNetworkReachabilitySetDispatchQueue);
static Boolean d_SCNetworkReachabilityScheduleWithRunLoop(struct target *t, void *loop, const void *mode) {
    bool ok = t && loop && mode && !t->queue && t->loop_count < 8;
    sc_set_error(ok ? SC_OK : SC_INVALID_ARGUMENT);
    if (!ok) return 0;
    pthread_mutex_lock(&t->lock);
    t->loops[t->loop_count].loop = (void *)d_CFRetain(loop);
    t->loops[t->loop_count++].mode = d_CFRetain(mode);
    pthread_mutex_unlock(&t->lock);
    settle(t);
    return 1;
}
DX_FN(SCNetworkReachabilityScheduleWithRunLoop);
static Boolean d_SCNetworkReachabilityUnscheduleFromRunLoop(struct target *t, void *loop, const void *mode) {
    int i = 0;
    while (t && loop && mode && i < t->loop_count && !(t->loops[i].loop == loop && d_CFEqual(t->loops[i].mode, mode))) i++;
    bool ok = t && loop && mode && i < t->loop_count;
    sc_set_error(ok ? SC_OK : SC_INVALID_ARGUMENT);
    if (!ok) return 0;
    pthread_mutex_lock(&t->lock);
    void *old_loop = t->loops[i].loop;
    const void *old_mode = t->loops[i].mode;
    t->loops[i] = t->loops[--t->loop_count];
    pthread_mutex_unlock(&t->lock);
    d_CFRelease(old_loop);
    d_CFRelease(old_mode);
    settle(t);
    return 1;
}
DX_FN(SCNetworkReachabilityUnscheduleFromRunLoop);
