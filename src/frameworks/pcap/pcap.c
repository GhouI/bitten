/* /usr/lib/libpcap.A.dylib: calls go to the host's libpcap when it is
 * installed. Its handles, filter programs and packet headers have the same
 * layout as Apple's; interface addresses are Linux sockaddrs and are
 * converted. Without a host libpcap the calls fail with a message, and the
 * interface list is empty, as on a Mac whose user may not capture. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>

#include "darwin_abi.h"
#include "dx.h"

enum { PCAP_ERROR = -1, PCAP_ERRBUF_SIZE = 256 };
static const char absent[] = "packet capture needs libpcap, which is not installed on this system";

static void *pcap_handle;
static pthread_once_t pcap_once = PTHREAD_ONCE_INIT;
static void pcap_open_host(void) {
    static const char *const names[] = {"libpcap.so.0.8", "libpcap.so.1", "libpcap.so"};
    for (size_t i = 0; i < sizeof names / sizeof *names && !pcap_handle; i++)
        pcap_handle = dlopen(names[i], RTLD_LAZY | RTLD_LOCAL);
}
static void *host(const char *name) {
    pthread_once(&pcap_once, pcap_open_host);
    return pcap_handle ? dlsym(pcap_handle, name) : NULL;
}
static void explain(char *errbuf) {
    if (errbuf) snprintf(errbuf, PCAP_ERRBUF_SIZE, "%s", absent);
}

#define PCAP(ret, name, params, args, fallback)                        \
    static ret d_##name params {                                       \
        ret (*fn) params = host(#name);                                \
        return fn ? fn args : (fallback);                              \
    }                                                                  \
    DX_FN(name)
#define PCAP_VOID(name, params, args)                                  \
    static void d_##name params {                                      \
        void (*fn) params = host(#name);                               \
        if (fn) fn args;                                               \
    }                                                                  \
    DX_FN(name)

typedef void (*handler)(uint8_t *user, const void *header, const uint8_t *bytes);

PCAP(const char *, pcap_lib_version, (void), (), "libpcap (not installed)");
PCAP(void *, pcap_open_dead, (int link, int snaplen), (link, snaplen), NULL);
PCAP(void *, pcap_open_dead_with_tstamp_precision, (int link, int snaplen, unsigned precision),
     (link, snaplen, precision), NULL);
#define OPENS(name, params, args)                                      \
    static void *d_##name params {                                     \
        void *(*fn) params = host(#name);                              \
        if (fn) return fn args;                                        \
        explain(errbuf);                                               \
        return NULL;                                                   \
    }                                                                  \
    DX_FN(name)
OPENS(pcap_create, (const char *source, char *errbuf), (source, errbuf));
OPENS(pcap_open_live, (const char *device, int snaplen, int promisc, int ms, char *errbuf),
      (device, snaplen, promisc, ms, errbuf));
OPENS(pcap_open_offline, (const char *path, char *errbuf), (path, errbuf));
static int d_pcap_lookupnet(const char *device, uint32_t *net, uint32_t *mask, char *errbuf) {
    int (*fn)(const char *, uint32_t *, uint32_t *, char *) = host("pcap_lookupnet");
    if (fn) return fn(device, net, mask, errbuf);
    explain(errbuf);
    return PCAP_ERROR;
}
DX_FN(pcap_lookupnet);

PCAP_VOID(pcap_close, (void *p), (p));
PCAP_VOID(pcap_breakloop, (void *p), (p));
PCAP_VOID(pcap_freecode, (void *program), (program));
PCAP_VOID(pcap_free_datalinks, (int *list), (list));
PCAP_VOID(pcap_free_tstamp_types, (int *list), (list));
PCAP_VOID(pcap_perror, (void *p, const char *prefix), (p, prefix));
PCAP(int, pcap_activate, (void *p), (p), PCAP_ERROR);
PCAP(int, pcap_can_set_rfmon, (void *p), (p), 0);
PCAP(int, pcap_compile, (void *p, void *program, const char *text, int optimize, uint32_t mask),
     (p, program, text, optimize, mask), PCAP_ERROR);
PCAP(int, pcap_setfilter, (void *p, void *program), (p, program), PCAP_ERROR);
PCAP(int, pcap_datalink, (void *p), (p), PCAP_ERROR);
PCAP(int, pcap_set_datalink, (void *p, int link), (p, link), PCAP_ERROR);
PCAP(int, pcap_list_datalinks, (void *p, int **list), (p, list), PCAP_ERROR);
PCAP(int, pcap_datalink_name_to_val, (const char *name), (name), PCAP_ERROR);
PCAP(const char *, pcap_datalink_val_to_name, (int link), (link), NULL);
PCAP(const char *, pcap_datalink_val_to_description, (int link), (link), NULL);
PCAP(int, pcap_list_tstamp_types, (void *p, int **list), (p, list), PCAP_ERROR);
PCAP(int, pcap_set_tstamp_type, (void *p, int type), (p, type), PCAP_ERROR);
PCAP(int, pcap_set_tstamp_precision, (void *p, int precision), (p, precision), PCAP_ERROR);
PCAP(int, pcap_get_tstamp_precision, (void *p), (p), 0);
PCAP(int, pcap_tstamp_type_name_to_val, (const char *name), (name), PCAP_ERROR);
PCAP(const char *, pcap_tstamp_type_val_to_name, (int type), (type), NULL);
PCAP(const char *, pcap_tstamp_type_val_to_description, (int type), (type), NULL);
PCAP(int, pcap_set_snaplen, (void *p, int n), (p, n), PCAP_ERROR);
PCAP(int, pcap_set_promisc, (void *p, int on), (p, on), PCAP_ERROR);
PCAP(int, pcap_set_rfmon, (void *p, int on), (p, on), PCAP_ERROR);
PCAP(int, pcap_set_timeout, (void *p, int ms), (p, ms), PCAP_ERROR);
PCAP(int, pcap_set_immediate_mode, (void *p, int on), (p, on), PCAP_ERROR);
PCAP(int, pcap_set_buffer_size, (void *p, int n), (p, n), PCAP_ERROR);
PCAP(int, pcap_setnonblock, (void *p, int on, char *errbuf), (p, on, errbuf), PCAP_ERROR);
PCAP(int, pcap_getnonblock, (void *p, char *errbuf), (p, errbuf), PCAP_ERROR);
PCAP(int, pcap_setdirection, (void *p, int direction), (p, direction), PCAP_ERROR);
PCAP(int, pcap_snapshot, (void *p), (p), 0);
PCAP(int, pcap_fileno, (void *p), (p), PCAP_ERROR);
PCAP(int, pcap_get_selectable_fd, (void *p), (p), PCAP_ERROR);
PCAP(int, pcap_dispatch, (void *p, int n, handler fn_, uint8_t *user), (p, n, fn_, user), PCAP_ERROR);
PCAP(int, pcap_loop, (void *p, int n, handler fn_, uint8_t *user), (p, n, fn_, user), PCAP_ERROR);
PCAP(const uint8_t *, pcap_next, (void *p, void *header), (p, header), NULL);
PCAP(int, pcap_next_ex, (void *p, void **header, const uint8_t **bytes), (p, header, bytes), PCAP_ERROR);
PCAP(int, pcap_sendpacket, (void *p, const uint8_t *bytes, int n), (p, bytes, n), PCAP_ERROR);
PCAP(int, pcap_inject, (void *p, const void *bytes, size_t n), (p, bytes, n), PCAP_ERROR);
PCAP(char *, pcap_geterr, (void *p), (p), (char *)absent);
PCAP(const char *, pcap_statustostr, (int status), (status), absent);
PCAP(char *, bpf_image, (const void *instruction, int n), (instruction, n), (char *)"");
PCAP(int, bpf_validate, (const void *program, int n), (program, n), 0);
PCAP(unsigned, bpf_filter, (const void *program, const uint8_t *packet, unsigned wire, unsigned n),
     (program, packet, wire, n), 0);

/* received and dropped; what the interface dropped */
static int d_pcap_stats(void *p, unsigned out[3]) {
    int (*fn)(void *, unsigned *) = host("pcap_stats");
    unsigned all[8] = {0};
    int r = fn ? fn(p, all) : PCAP_ERROR;
    memcpy(out, all, 3 * sizeof *out);
    return r;
}
DX_FN(pcap_stats);

/* ---- the interface list ---- */

struct addresses {
    struct addresses *next;
    struct sockaddr *address, *netmask, *broadcast, *destination;
};
struct interface {
    struct interface *next;
    char *name, *description;
    struct addresses *addresses;
    uint32_t flags;
};

static struct sockaddr *converted(const struct sockaddr *h) {
    if (!h || (h->sa_family != AF_INET && h->sa_family != AF_INET6)) return NULL;
    uint32_t length = 128;
    struct sockaddr *d = calloc(1, length);
    if (d) dx_sockaddr_from_host(h, h->sa_family == AF_INET ? 16 : 28, d, &length);
    return d;
}
static void d_pcap_freealldevs(struct interface *list) {
    while (list) {
        struct interface *next = list->next;
        while (list->addresses) {
            struct addresses *a = list->addresses;
            list->addresses = a->next;
            free(a->address);
            free(a->netmask);
            free(a->broadcast);
            free(a->destination);
            free(a);
        }
        free(list->name);
        free(list->description);
        free(list);
        list = next;
    }
}
DX_FN(pcap_freealldevs);
static int d_pcap_findalldevs(struct interface **out, char *errbuf) {
    int (*find)(struct interface **, char *) = host("pcap_findalldevs");
    void (*release)(struct interface *) = host("pcap_freealldevs");
    *out = NULL;
    if (errbuf) *errbuf = 0;
    if (!find || !release) return 0;
    struct interface *list = NULL, **tail = out;
    int r = find(&list, errbuf);
    for (struct interface *i = list; i; i = i->next) {
        struct interface *c = calloc(1, sizeof *c);
        if (!c) break;
        c->name = i->name ? strdup(i->name) : NULL;
        c->description = i->description ? strdup(i->description) : NULL;
        c->flags = i->flags;
        struct addresses **last = &c->addresses;
        for (struct addresses *a = i->addresses; a; a = a->next) {
            struct sockaddr *address = converted(a->address);
            if (!address) continue; /* link-layer addresses are laid out differently */
            struct addresses *n = calloc(1, sizeof *n);
            if (!n) {
                free(address);
                break;
            }
            n->address = address;
            n->netmask = converted(a->netmask);
            n->broadcast = converted(a->broadcast);
            n->destination = converted(a->destination);
            *last = n;
            last = &n->next;
        }
        *tail = c;
        tail = &c->next;
    }
    if (list) release(list);
    return r;
}
DX_FN(pcap_findalldevs);
