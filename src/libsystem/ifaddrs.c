/* getifaddrs in Darwin's layout, with AF_LINK entries that carry the hardware
 * address. */
#define _GNU_SOURCE
#include <errno.h>
#include <ifaddrs.h>
#include <linux/if_packet.h>
#include <net/if.h>
#include <netinet/in.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "darwin_abi.h"
#include "dx.h"

/* ---- getifaddrs ------------------------------------------------------------ */

struct d_ifaddrs {
    struct d_ifaddrs *next;
    char *name;
    unsigned int flags;
    void *addr, *netmask, *dstaddr;
    void *data;
};

/* Darwin's IFF_ bits (UP, BROADCAST, DEBUG, LOOPBACK, POINTOPOINT and
 * RUNNING agree with Linux; the rest move). */
static unsigned flags_from_host(unsigned h) {
    unsigned d = h & (IFF_UP | IFF_BROADCAST | IFF_DEBUG | IFF_LOOPBACK | IFF_POINTOPOINT | IFF_RUNNING);
    if (h & IFF_NOARP) d |= 0x80;
    if (h & IFF_PROMISC) d |= 0x100;
    if (h & IFF_ALLMULTI) d |= 0x200;
    if (h & IFF_MULTICAST) d |= 0x8000;
    return d;
}

/* struct sockaddr_dl: len, family (AF_LINK), index, type, name and
 * address lengths, then the name followed by the address. */
static void *link_addr(const char *name, const struct sockaddr_ll *ll) {
    size_t nlen = strlen(name), alen = ll ? ll->sll_halen : 0;
    if (nlen > 64) nlen = 64;
    size_t len = 8 + nlen + alen;
    if (len < 20) len = 20;
    uint8_t *d = calloc(1, len);
    if (!d) return NULL;
    d[0] = (uint8_t)len;
    d[1] = 18;                                          /* AF_LINK */
    uint16_t index = (uint16_t)(ll ? (unsigned)ll->sll_ifindex : if_nametoindex(name));
    memcpy(d + 2, &index, 2);
    d[4] = ll && ll->sll_hatype == 772 ? 24 : 6;        /* IFT_LOOP or IFT_ETHER */
    d[5] = (uint8_t)nlen;
    d[6] = (uint8_t)alen;
    memcpy(d + 8, name, nlen);
    if (alen) memcpy(d + 8 + nlen, ll->sll_addr, alen);
    return d;
}

static void *addr_copy(const struct sockaddr *h) {
    if (!h) return NULL;
    if (h->sa_family != AF_INET && h->sa_family != AF_INET6) return NULL;
    uint8_t *d = calloc(1, 128);
    uint32_t len = 128;
    if (!d) return NULL;
    dx_sockaddr_from_host(h, h->sa_family == AF_INET ? sizeof(struct sockaddr_in) : sizeof(struct sockaddr_in6), d, &len);
    return d;
}

static void d_freeifaddrs(struct d_ifaddrs *list) {
    while (list) {
        struct d_ifaddrs *next = list->next;
        free(list->name);
        free(list->addr);
        free(list->netmask);
        free(list->dstaddr);
        free(list);
        list = next;
    }
}
DX_FN(freeifaddrs);

static int d_getifaddrs(struct d_ifaddrs **out) {
    struct ifaddrs *host;
    if (getifaddrs(&host) < 0) return DX_RET(-1);
    struct d_ifaddrs *head = NULL, **tail = &head;
    for (struct ifaddrs *h = host; h; h = h->ifa_next) {
        bool packet = h->ifa_addr && h->ifa_addr->sa_family == AF_PACKET;
        if (h->ifa_addr && !packet && h->ifa_addr->sa_family != AF_INET && h->ifa_addr->sa_family != AF_INET6) continue;
        struct d_ifaddrs *d = calloc(1, sizeof *d);
        if (!d) break;
        d->name = strdup(h->ifa_name ? h->ifa_name : "");
        d->flags = flags_from_host(h->ifa_flags);
        if (packet) {
            d->addr = link_addr(d->name, (const struct sockaddr_ll *)h->ifa_addr);
        } else {
            d->addr = addr_copy(h->ifa_addr);
            d->netmask = addr_copy(h->ifa_netmask);
            d->dstaddr = addr_copy(h->ifa_ifu.ifu_dstaddr);
        }
        *tail = d;
        tail = &d->next;
    }
    freeifaddrs(host);
    *out = head;
    return 0;
}
DX_FN(getifaddrs);
