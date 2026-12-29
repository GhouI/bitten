#define _GNU_SOURCE
#include <errno.h>
#include <netdb.h>
#include <pthread.h>
#include <resolv.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

#include "darwin_abi.h"
#include "dx.h"

struct resolver_cookie {
    res_state host;
    uintptr_t magic;
};

struct darwin_sockaddr_in {
    uint8_t len, family;
    uint16_t port;
    uint32_t addr;
    uint8_t zero[8];
};

/* <resolv.h>'s struct __res_9_state, whose fields programs read and set. The
 * union at its end is the library's own, and holds which host state this is. */
struct darwin_res_state {
    int retrans, retry;
    unsigned long options;
    int nscount;
    struct darwin_sockaddr_in nsaddr_list[MAXNS];
    uint16_t id;
    char *dnsrch[MAXDNSRCH + 1];
    char defdname[256];
    unsigned long pfcode;
    unsigned ndots : 4, nsort : 4, unused : 24;
    struct { uint32_t addr, mask; } sort_list[MAXRESOLVSORT];
    void *qhook, *rhook;
    int res_h_errno, vcsock;
    unsigned flags, pad;
    union {
        struct resolver_cookie cookie;
        char space[40];
    } u;
};
_Static_assert(offsetof(struct darwin_res_state, dnsrch) == 72 && offsetof(struct darwin_res_state, defdname) == 128 &&
               offsetof(struct darwin_res_state, pfcode) == 384 && offsetof(struct darwin_res_state, sort_list) == 396 &&
               offsetof(struct darwin_res_state, u) == 512 && sizeof(struct darwin_res_state) == 552, "Darwin resolver state");

union darwin_res_sockaddr {
    struct darwin_sockaddr_in sin;
    char space[128];
};

/* The state res_9_init fills and the calls without a state use. */
static struct darwin_res_state d_res;
DX_EXPORT("__res", &d_res);

struct resolver {
    struct __res_state host;
    struct darwin_res_state seen; /* as last written to the program's state */
    const void *owner;
    struct resolver *next;
    pthread_mutex_t lock;
    int refs;
};

enum { RESOLVER_BUCKETS = 16 };
static struct resolver *resolvers[RESOLVER_BUCKETS];
static pthread_mutex_t resolver_locks[RESOLVER_BUCKETS] = {
    [0 ... RESOLVER_BUCKETS - 1] = PTHREAD_MUTEX_INITIALIZER,
};
static int d_h_errno;
DX_EXPORT("_h_errno", &d_h_errno);

static int resolver_result(int result, int error, int dns_error) {
    __atomic_store_n(&d_h_errno, result < 0 ? dns_error : 0, __ATOMIC_RELAXED);
    if (result < 0) {
        if (!error) {
            switch (dns_error) {
            case HOST_NOT_FOUND: case NO_DATA: error = ENOENT; break;
            case TRY_AGAIN: error = EAGAIN; break;
            default: error = EIO; break;
            }
        }
        dx_set_errno(dx_errno_to_darwin(error));
    }
    return result;
}

static size_t resolver_bucket(const void *state) {
    uintptr_t address = (uintptr_t)state;
    return ((address >> 4) ^ (address >> 12)) % RESOLVER_BUCKETS;
}

static uintptr_t resolver_magic(const void *state) {
    return UINT64_C(0x5245533942495454) ^ (uintptr_t)state;
}

static struct resolver **resolver_find(size_t bucket, const void *state) {
    struct resolver **entry = &resolvers[bucket];
    while (*entry && (*entry)->owner != state) entry = &(*entry)->next;
    return entry;
}

static int resolver_valid(const struct resolver *entry, const void *state) {
    if (!entry) return 0;
    struct resolver_cookie cookie = ((const struct darwin_res_state *)state)->u.cookie;
    return cookie.magic == resolver_magic(state) && cookie.host == &entry->host;
}

static void resolver_release(struct resolver *r) {
    if (!r) return;
    if (__atomic_sub_fetch(&r->refs, 1, __ATOMIC_ACQ_REL) != 0) return;
    res_nclose(&r->host);
    pthread_mutex_destroy(&r->lock);
    free(r);
}

static void resolver_unlink(struct resolver **entry) {
    struct resolver *old = *entry;
    *entry = old->next;
    resolver_release(old);
}

/* The options BIND 9 and glibc number alike, and those they do not. */
enum { SAME_OPTIONS = RES_INIT | RES_DEBUG | RES_USEVC | RES_IGNTC | RES_RECURSE | RES_DEFNAMES | RES_STAYOPEN |
                      RES_DNSRCH | RES_ROTATE };
static const struct { unsigned long darwin, host; } other_options[] = {
    {0x00100000, RES_NOTLDQUERY}, {0x00200000, RES_USE_DNSSEC}, {0x40000000, RES_USE_EDNS0},
};

static const struct sockaddr *resolver_server(res_state host, int i) {
    if (!host->nsaddr_list[i].sin_family && host->_u._ext.nsaddrs[i]) return (const struct sockaddr *)host->_u._ext.nsaddrs[i];
    return (const struct sockaddr *)&host->nsaddr_list[i];
}

/* Fills the program's state from the host's. */
static void resolver_show(struct resolver *r, struct darwin_res_state *d) {
    res_state h = &r->host;
    *d = (struct darwin_res_state){
        .retrans = h->retrans, .retry = h->retry, .options = h->options & SAME_OPTIONS, .nscount = h->nscount,
        .id = h->id, .pfcode = h->pfcode, .ndots = h->ndots, .nsort = h->nsort, .res_h_errno = h->res_h_errno,
        .vcsock = -1, .u.cookie = {h, resolver_magic(d)},
    };
    for (size_t i = 0; i < sizeof other_options / sizeof *other_options; i++)
        if (h->options & other_options[i].host) d->options |= other_options[i].darwin;
    for (int i = 0; i < h->nscount && i < MAXNS; i++) {
        const struct sockaddr_in *in = (const struct sockaddr_in *)resolver_server(h, i);
        /* An IPv6 server is only in res_9_getservers: here its family is 0. */
        if (in->sin_family == AF_INET)
            d->nsaddr_list[i] = (struct darwin_sockaddr_in){16, AF_INET, in->sin_port, in->sin_addr.s_addr, {0}};
    }
    memcpy(d->defdname, h->defdname, sizeof d->defdname);
    for (int i = 0, n = 0; i < MAXDNSRCH && h->dnsrch[i]; i++) {
        uintptr_t at = (uintptr_t)h->dnsrch[i] - (uintptr_t)h->defdname;
        if (at < sizeof d->defdname) d->dnsrch[n++] = d->defdname + at;
    }
    for (unsigned i = 0; i < h->nsort && i < MAXRESOLVSORT; i++) {
        d->sort_list[i].addr = h->sort_list[i].addr.s_addr;
        d->sort_list[i].mask = h->sort_list[i].mask;
    }
    r->seen = *d;
}

/* Uses what the program changed in its state since. */
static void resolver_take(struct resolver *r, const struct darwin_res_state *d) {
    res_state h = &r->host;
    if (d->retrans != r->seen.retrans) h->retrans = d->retrans;
    if (d->retry != r->seen.retry) h->retry = d->retry;
    if (d->ndots != r->seen.ndots) h->ndots = d->ndots;
    if (d->options != r->seen.options) {
        h->options = (h->options & ~(unsigned long)SAME_OPTIONS) | (d->options & SAME_OPTIONS) | RES_INIT;
        for (size_t i = 0; i < sizeof other_options / sizeof *other_options; i++) {
            h->options &= ~other_options[i].host;
            if (d->options & other_options[i].darwin) h->options |= other_options[i].host;
        }
    }
    if (d->nscount != r->seen.nscount || memcmp(d->nsaddr_list, r->seen.nsaddr_list, sizeof d->nsaddr_list)) {
        h->nscount = d->nscount < 0 ? 0 : d->nscount < MAXNS ? d->nscount : MAXNS;
        for (int i = 0; i < h->nscount; i++)
            if (d->nsaddr_list[i].family == AF_INET)
                h->nsaddr_list[i] = (struct sockaddr_in){.sin_family = AF_INET, .sin_port = d->nsaddr_list[i].port,
                                                         .sin_addr.s_addr = d->nsaddr_list[i].addr};
    }
    r->seen = *d;
}

static int d_res_9_ninit(void *state) {
    if (!state) return resolver_result(-1, EINVAL, NETDB_INTERNAL);
    size_t bucket = resolver_bucket(state);
    pthread_mutex_lock(&resolver_locks[bucket]);
    struct resolver **old = resolver_find(bucket, state);
    if (*old) resolver_unlink(old);

    struct resolver *entry = calloc(1, sizeof *entry);
    int result = -1, error = ENOMEM, dns_error = NETDB_INTERNAL;
    if (entry) {
        errno = 0;
        result = res_ninit(&entry->host);
        error = errno;
        if (entry->host.res_h_errno) dns_error = entry->host.res_h_errno;
        if (result < 0) {
            res_nclose(&entry->host);
            free(entry);
        } else {
            pthread_mutex_init(&entry->lock, NULL);
            entry->refs = 1;
            entry->owner = state;
            entry->next = resolvers[bucket];
            resolvers[bucket] = entry;
            resolver_show(entry, state);
        }
    }
    if (result < 0) ((struct darwin_res_state *)state)->u.cookie = (struct resolver_cookie){0};
    pthread_mutex_unlock(&resolver_locks[bucket]);
    return resolver_result(result, error, dns_error);
}
DX_FN(res_9_ninit);

static void d_res_9_nclose(void *state) {
    if (!state) return;
    size_t bucket = resolver_bucket(state);
    pthread_mutex_lock(&resolver_locks[bucket]);
    struct resolver **entry = resolver_find(bucket, state);
    if (resolver_valid(*entry, state)) {
        resolver_unlink(entry);
        ((struct darwin_res_state *)state)->u.cookie = (struct resolver_cookie){0};
    }
    pthread_mutex_unlock(&resolver_locks[bucket]);
}
DX_FN(res_9_nclose);
DX_EXPORT("_res_9_ndestroy", d_res_9_nclose); /* a state owns nothing beyond what closing it frees */

/* The host's state behind the program's, locked for a call; NULL if none. */
static struct resolver *resolver_enter(struct darwin_res_state *state) {
    if (!state) return NULL;
    size_t bucket = resolver_bucket(state);
    pthread_mutex_lock(&resolver_locks[bucket]);
    struct resolver *entry = *resolver_find(bucket, state);
    if (!resolver_valid(entry, state)) entry = NULL;
    else __atomic_add_fetch(&entry->refs, 1, __ATOMIC_RELAXED);
    pthread_mutex_unlock(&resolver_locks[bucket]);
    if (!entry) return NULL;
    pthread_mutex_lock(&entry->lock);
    resolver_take(entry, state);
    errno = 0;
    return entry;
}

static int resolver_leave(struct resolver *entry, struct darwin_res_state *state, int result) {
    int error = errno, dns_error = entry->host.res_h_errno;
    state->res_h_errno = entry->seen.res_h_errno = dns_error;
    pthread_mutex_unlock(&entry->lock);
    resolver_release(entry);
    return resolver_result(result, error, dns_error);
}

static int resolver_query(struct darwin_res_state *state, const char *name, int cls, int type,
                          unsigned char *answer, int length, int search) {
    struct resolver *entry = name && answer && length >= NS_HFIXEDSZ ? resolver_enter(state) : NULL;
    if (!entry) return resolver_result(-1, EINVAL, NETDB_INTERNAL);
    return resolver_leave(entry, state, search ? res_nsearch(&entry->host, name, cls, type, answer, length)
                                               : res_nquery(&entry->host, name, cls, type, answer, length));
}

static int d_res_9_nsearch(void *state, const char *name, int cls, int type,
                           unsigned char *answer, int length) {
    return resolver_query(state, name, cls, type, answer, length, 1);
}
DX_FN(res_9_nsearch);

static int d_res_9_nquery(void *state, const char *name, int cls, int type,
                          unsigned char *answer, int length) {
    return resolver_query(state, name, cls, type, answer, length, 0);
}
DX_FN(res_9_nquery);

static int d_res_9_nmkquery(void *state, int op, const char *name, int cls, int type, const unsigned char *data,
                            int data_length, const unsigned char *new_record, unsigned char *buffer, int length) {
    struct resolver *entry = name && buffer && length >= NS_HFIXEDSZ ? resolver_enter(state) : NULL;
    if (!entry) return resolver_result(-1, EINVAL, NETDB_INTERNAL);
    return resolver_leave(entry, state, res_nmkquery(&entry->host, op, name, cls, type, data, data_length, new_record,
                                                     buffer, length));
}
DX_FN(res_9_nmkquery);

static int d_res_9_nsend(void *state, const unsigned char *message, int message_length, unsigned char *answer, int length) {
    struct resolver *entry = message && answer && message_length >= NS_HFIXEDSZ && length >= NS_HFIXEDSZ
                                 ? resolver_enter(state) : NULL;
    if (!entry) return resolver_result(-1, EINVAL, NETDB_INTERNAL);
    return resolver_leave(entry, state, res_nsend(&entry->host, message, message_length, answer, length));
}
DX_FN(res_9_nsend);

/* How many servers there are, however few fit. */
static int d_res_9_getservers(void *state, union darwin_res_sockaddr *set, int count) {
    struct resolver *entry = resolver_enter(state);
    if (!entry) return 0;
    int total = entry->host.nscount;
    for (int i = 0; i < total && i < count; i++) {
        const struct sockaddr *server = resolver_server(&entry->host, i);
        uint32_t length = sizeof set[i];
        dx_sockaddr_from_host(server, server->sa_family == AF_INET6 ? sizeof(struct sockaddr_in6) : sizeof(struct sockaddr_in),
                              &set[i], &length);
    }
    pthread_mutex_unlock(&entry->lock);
    resolver_release(entry);
    return total;
}
DX_FN(res_9_getservers);

static void d_res_9_setservers(void *state, const union darwin_res_sockaddr *set, int count) {
    struct resolver *entry = resolver_enter(state);
    if (!entry) return;
    res_state host = &entry->host;
    int n = 0;
    for (int i = 0; i < count && n < MAXNS; i++) {
        struct sockaddr_storage server = {0};
        if (dx_sockaddr_to_host(&set[i], set[i].sin.len, (struct sockaddr *)&server) < 0) continue;
        if (server.ss_family == AF_INET) {
            memcpy(&host->nsaddr_list[n++], &server, sizeof(struct sockaddr_in));
        } else if (server.ss_family == AF_INET6) {
            /* glibc keeps these apart, and frees them with the state. */
            if (!host->_u._ext.nsaddrs[n]) host->_u._ext.nsaddrs[n] = malloc(sizeof(struct sockaddr_in6));
            if (!host->_u._ext.nsaddrs[n]) break;
            memcpy(host->_u._ext.nsaddrs[n], &server, sizeof(struct sockaddr_in6));
            host->nsaddr_list[n++].sin_family = 0;
        }
    }
    host->nscount = n;
    resolver_show(entry, state);
    pthread_mutex_unlock(&entry->lock);
    resolver_release(entry);
}
DX_FN(res_9_setservers);

/* What a program set in _res before the first call stays. */
static int d_res_9_init(void) {
    struct darwin_res_state before = d_res;
    int result = d_res_9_ninit(&d_res);
    if (result < 0) return result;
    if (before.retrans) d_res.retrans = before.retrans;
    if (before.retry) d_res.retry = before.retry;
    if (before.options & RES_INIT) d_res.options = before.options;
    return result;
}
DX_FN(res_9_init);

static int resolver_ready(void) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    int ok = (d_res.options & RES_INIT && d_res.u.cookie.host) || d_res_9_init() == 0;
    pthread_mutex_unlock(&lock);
    return ok;
}

static int d_res_9_search(const char *name, int cls, int type, unsigned char *answer, int length) {
    return resolver_ready() ? resolver_query(&d_res, name, cls, type, answer, length, 1) : -1;
}
DX_FN(res_9_search);

static int d_res_9_query(const char *name, int cls, int type, unsigned char *answer, int length) {
    return resolver_ready() ? resolver_query(&d_res, name, cls, type, answer, length, 0) : -1;
}
DX_FN(res_9_query);

static int d_dn_expand(const unsigned char *start, const unsigned char *end,
                       const unsigned char *src, char *dst, int length) {
    if (!start || !end || !src || !dst || length <= 0 ||
        (uintptr_t)src < (uintptr_t)start || (uintptr_t)src >= (uintptr_t)end)
        return resolver_result(-1, EINVAL, NO_RECOVERY);
    errno = 0;
    int result = dn_expand(start, end, src, dst, length);
    return resolver_result(result, errno, NO_RECOVERY);
}
DX_FN(dn_expand);
DX_EXPORT("_res_9_dn_expand", d_dn_expand);
