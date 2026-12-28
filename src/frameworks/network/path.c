/* Network.framework's path monitor: whether the machine is on a network, and
 * over which interfaces. A path is satisfied while an interface other than
 * the loopback is up and has an address. */
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "../corefoundation/cf.h"
#include "../systemconfiguration/netwatch.h"
#include "dx_objc.h"

enum { SATISFIED = 1, UNSATISFIED = 2, MAX_INTERFACES = 16 };

struct interface {
    struct cf_object base;
    struct net_interface info;
};
struct path {
    struct cf_object base;
    int count;
    struct net_interface interfaces[MAX_INTERFACES];
};
struct monitor {
    struct cf_object base;
    pthread_mutex_t lock;
    void *queue, *update, *cancel; /* a dispatch queue and two blocks */
    int only;                      /* the one interface type to look at, or -1 */
    bool started, cancelled;
    struct path *told;
    struct net_listener listener;
};
static const struct cf_ops plain_ops = {0};

static void dispatch_object(const char *function, void *object) {
    void (*fn)(void *) = (void (*)(void *))dx_registry_lookup(function);
    if (object && fn) fn(object);
}
static void call_block(void *block, const void *argument) {
    if (block) ((void (*)(void *, const void *))((void **)block)[2])(block, argument);
}
static void on_queue(struct monitor *m, void (*work)(void *)) {
    void (*async_f)(void *, void *, void (*)(void *)) =
        (void (*)(void *, void *, void (*)(void *)))dx_registry_lookup("_dispatch_async_f");
    async_f(m->queue ? m->queue : dx_registry_lookup("__dispatch_main_q"), (void *)d_CFRetain(m), work);
}

static void *d_nw_retain(void *object) { return object ? (void *)d_CFRetain(object) : NULL; }
DX_FN(nw_retain);
static void d_nw_release(void *object) { if (object) d_CFRelease(object); }
DX_FN(nw_release);

static struct path *current_path(int only) {
    struct path *p = cf_alloc(NULL, sizeof *p, CF_NW_OBJECT, &plain_ops);
    if (!p) return NULL;
    int n = net_interfaces(p->interfaces, MAX_INTERFACES);
    for (int i = 0; i < n; i++)
        if (only < 0 || (int)p->interfaces[i].kind == only) p->interfaces[p->count++] = p->interfaces[i];
    return p;
}
static bool d_nw_path_is_equal(const struct path *a, const struct path *b) {
    return a == b || (a && b && a->count == b->count && !memcmp(a->interfaces, b->interfaces, (size_t)a->count * sizeof *a->interfaces));
}
DX_FN(nw_path_is_equal);
static int d_nw_path_get_status(const struct path *p) { return p && p->count ? SATISFIED : UNSATISFIED; }
DX_FN(nw_path_get_status);
static bool d_nw_path_uses_interface_type(const struct path *p, int type) {
    for (int i = 0; p && i < p->count; i++)
        if ((int)p->interfaces[i].kind == type) return true;
    return false;
}
DX_FN(nw_path_uses_interface_type);
static bool d_nw_path_has_ipv4(const struct path *p) {
    for (int i = 0; p && i < p->count; i++) if (p->interfaces[i].ipv4) return true;
    return false;
}
DX_FN(nw_path_has_ipv4);
static bool d_nw_path_has_ipv6(const struct path *p) {
    for (int i = 0; p && i < p->count; i++) if (p->interfaces[i].ipv6) return true;
    return false;
}
DX_FN(nw_path_has_ipv6);
static bool d_nw_path_has_dns(const struct path *p) { return p && p->count; }
DX_FN(nw_path_has_dns);
static bool d_nw_path_is_expensive(const struct path *p) { return d_nw_path_uses_interface_type(p, NET_CELLULAR); }
DX_FN(nw_path_is_expensive);
static bool d_nw_path_is_constrained(const struct path *p) { (void)p; return false; }
DX_FN(nw_path_is_constrained);
static void d_nw_path_enumerate_interfaces(const struct path *p, void *block) {
    for (int i = 0; p && block && i < p->count; i++) {
        struct interface *one = cf_alloc(NULL, sizeof *one, CF_NW_OBJECT, &plain_ops);
        if (!one) return;
        one->info = p->interfaces[i];
        bool more = ((bool (*)(void *, void *))((void **)block)[2])(block, one);
        d_CFRelease(one);
        if (!more) return;
    }
}
DX_FN(nw_path_enumerate_interfaces);
static int d_nw_interface_get_type(const struct interface *i) { return i ? (int)i->info.kind : NET_OTHER; }
DX_FN(nw_interface_get_type);
static const char *d_nw_interface_get_name(const struct interface *i) { return i ? i->info.name : ""; }
DX_FN(nw_interface_get_name);
static uint32_t d_nw_interface_get_index(const struct interface *i) { return i ? i->info.index : 0; }
DX_FN(nw_interface_get_index);

static void look(void *arg) {
    struct monitor *m = arg;
    struct path *now = current_path(m->only), *told = NULL;
    pthread_mutex_lock(&m->lock);
    bool news = now && !m->cancelled && !(m->told && d_nw_path_is_equal(m->told, now));
    void *update = news && m->update ? dx_block_copy(m->update) : NULL;
    if (news) {
        told = m->told;
        m->told = (struct path *)d_CFRetain(now);
    }
    pthread_mutex_unlock(&m->lock);
    if (update) {
        call_block(update, now);
        dx_block_release(update);
    }
    if (told) d_CFRelease(told);
    if (now) d_CFRelease(now);
    d_CFRelease(m);
}
static void changed(void *context, const struct net_change *changes, int count) {
    (void)changes; (void)count;
    on_queue(context, look);
}
static void monitor_destroy(void *object) {
    struct monitor *m = object; /* a started monitor holds itself until it is cancelled */
    if (m->update) dx_block_release(m->update);
    if (m->cancel) dx_block_release(m->cancel);
    if (m->told) d_CFRelease(m->told);
    dispatch_object("_dispatch_release", m->queue);
    pthread_mutex_destroy(&m->lock);
}
static const struct cf_ops monitor_ops = {.destroy = monitor_destroy};
static struct monitor *monitor_for(int type) {
    struct monitor *m = cf_alloc(NULL, sizeof *m, CF_NW_OBJECT, &monitor_ops);
    if (!m) return NULL;
    pthread_mutex_init(&m->lock, NULL);
    m->only = type;
    m->listener = (struct net_listener){.changed = changed, .context = m};
    return m;
}
static struct monitor *d_nw_path_monitor_create(void) { return monitor_for(-1); }
DX_FN(nw_path_monitor_create);
static struct monitor *d_nw_path_monitor_create_with_type(int type) { return monitor_for(type); }
DX_FN(nw_path_monitor_create_with_type);
static void d_nw_path_monitor_set_queue(struct monitor *m, void *queue) {
    if (!m || m->started) return;
    dispatch_object("_dispatch_retain", queue);
    dispatch_object("_dispatch_release", m->queue);
    m->queue = queue;
}
DX_FN(nw_path_monitor_set_queue);
static void set_block(struct monitor *m, void **slot, void *block) {
    void *copy = block ? dx_block_copy(block) : NULL;
    pthread_mutex_lock(&m->lock);
    void *old = *slot;
    *slot = copy;
    pthread_mutex_unlock(&m->lock);
    if (old) dx_block_release(old);
}
static void d_nw_path_monitor_set_update_handler(struct monitor *m, void *block) { if (m) set_block(m, &m->update, block); }
DX_FN(nw_path_monitor_set_update_handler);
static void d_nw_path_monitor_set_cancel_handler(struct monitor *m, void *block) { if (m) set_block(m, &m->cancel, block); }
DX_FN(nw_path_monitor_set_cancel_handler);
static void d_nw_path_monitor_start(struct monitor *m) {
    if (!m || m->started || m->cancelled) return;
    m->started = true;
    d_CFRetain(m);
    net_listen(&m->listener);
    on_queue(m, look);
}
DX_FN(nw_path_monitor_start);
static void cancelled(void *arg) {
    struct monitor *m = arg;
    call_block(m->cancel, NULL);
    d_CFRelease(m);
}
static void d_nw_path_monitor_cancel(struct monitor *m) {
    if (!m) return;
    pthread_mutex_lock(&m->lock);
    bool first = !m->cancelled;
    m->cancelled = true;
    pthread_mutex_unlock(&m->lock);
    if (!first) return;
    if (m->started) net_unlisten(&m->listener);
    on_queue(m, cancelled);
    if (m->started) d_CFRelease(m);
}
DX_FN(nw_path_monitor_cancel);
