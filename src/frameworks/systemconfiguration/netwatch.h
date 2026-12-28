/* Network state shared by SystemConfiguration and Network. */
#ifndef DX_NETWATCH_H
#define DX_NETWATCH_H

#include <net/if.h>
#include <stdbool.h>

/* One change: an interface's addresses of a family, or (family 0) its link.
 * The name is empty when the interface was gone before it was known. */
struct net_change {
    char interface[IF_NAMESIZE];
    int family;
};
/* Calls `changed` on a watching thread after changes, holding a lock that
 * net_unlisten also takes: it must only pass the news on. */
struct net_listener {
    void (*changed)(void *context, const struct net_change *changes, int count);
    void *context;
    struct net_listener *next;
};
void net_listen(struct net_listener *listener);
void net_unlisten(struct net_listener *listener);

enum net_kind { NET_OTHER, NET_WIFI, NET_CELLULAR, NET_WIRED, NET_LOOPBACK };
struct net_interface {
    char name[IF_NAMESIZE];
    unsigned index;
    enum net_kind kind;
    bool ipv4, ipv6;
};
/* The interfaces that are up and have an address, without the loopback. */
int net_interfaces(struct net_interface *out, int max);

#endif
