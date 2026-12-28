/* Watches the machine's interfaces and addresses over netlink. */
#include "netwatch.h"

#include <errno.h>
#include <ifaddrs.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static struct net_listener *listeners;
static bool started;

/* The interfaces' names, which the news of a removed one still needs. */
static struct known { unsigned index; char name[IF_NAMESIZE]; } *known;
static int known_count;
static void learn_name(unsigned index, const char *name) {
    int i = 0;
    while (i < known_count && known[i].index != index) i++;
    if (i == known_count) {
        struct known *grown = realloc(known, (size_t)(i + 1) * sizeof *known);
        if (!grown) return;
        known = grown;
        known[known_count++].index = index;
    }
    snprintf(known[i].name, sizeof known[i].name, "%s", name);
}
static int add_change(struct net_change *changes, int count, int max, unsigned index, int family) {
    struct net_change c = {.family = family};
    if (count == max) return count;
    int k = 0;
    while (k < known_count && known[k].index != index) k++;
    if (k < known_count) memcpy(c.interface, known[k].name, sizeof c.interface);
    else if (!if_indextoname(index, c.interface)) c.interface[0] = 0;
    for (int i = 0; i < count; i++)
        if (changes[i].family == family && !strcmp(changes[i].interface, c.interface)) return count;
    changes[count] = c;
    return count + 1;
}
static void *watch_main(void *arg) {
    int fd = (int)(long)arg;
    _Alignas(struct nlmsghdr) char buffer[16384];
    struct net_change changes[64];
    int count = 0;
    struct if_nameindex *present = if_nameindex();
    for (struct if_nameindex *i = present; i && i->if_index; i++) learn_name(i->if_index, i->if_name);
    if (present) if_freenameindex(present);
    for (;;) {
        /* news come in bursts: pass them on once it is quiet */
        struct pollfd p = {.fd = fd, .events = POLLIN};
        int ready = poll(&p, 1, count ? 200 : -1);
        if (ready < 0 && errno != EINTR) break;
        if (ready == 0) {
            pthread_mutex_lock(&lock);
            for (struct net_listener *l = listeners; l; l = l->next) l->changed(l->context, changes, count);
            pthread_mutex_unlock(&lock);
            count = 0;
        }
        if (ready <= 0) continue;
        int n = (int)recv(fd, buffer, sizeof buffer, 0);
        for (struct nlmsghdr *h = (void *)buffer; n > 0 && NLMSG_OK(h, (unsigned)n); h = NLMSG_NEXT(h, n)) {
            if (h->nlmsg_type == RTM_NEWADDR || h->nlmsg_type == RTM_DELADDR) {
                struct ifaddrmsg *a = NLMSG_DATA(h);
                count = add_change(changes, count, 64, a->ifa_index, a->ifa_family);
            } else if (h->nlmsg_type == RTM_NEWLINK || h->nlmsg_type == RTM_DELLINK) {
                struct ifinfomsg *link = NLMSG_DATA(h);
                int left = (int)IFLA_PAYLOAD(h);
                for (struct rtattr *a = IFLA_RTA(link); RTA_OK(a, left); a = RTA_NEXT(a, left))
                    if (a->rta_type == IFLA_IFNAME) learn_name((unsigned)link->ifi_index, RTA_DATA(a));
                count = add_change(changes, count, 64, (unsigned)link->ifi_index, 0);
            }
        }
    }
    close(fd);
    return NULL;
}
void net_listen(struct net_listener *listener) {
    pthread_mutex_lock(&lock);
    listener->next = listeners;
    listeners = listener;
    if (!started) {
        struct sockaddr_nl address = {.nl_family = AF_NETLINK, .nl_groups = RTMGRP_LINK | RTMGRP_IPV4_IFADDR | RTMGRP_IPV6_IFADDR};
        int fd = socket(AF_NETLINK, SOCK_RAW | SOCK_CLOEXEC, NETLINK_ROUTE);
        pthread_t thread;
        started = fd >= 0 && !bind(fd, (struct sockaddr *)&address, sizeof address) &&
                  !pthread_create(&thread, NULL, watch_main, (void *)(long)fd);
        if (started) pthread_detach(thread);
        else if (fd >= 0) close(fd);
    }
    pthread_mutex_unlock(&lock);
}
void net_unlisten(struct net_listener *listener) {
    pthread_mutex_lock(&lock);
    for (struct net_listener **p = &listeners; *p; p = &(*p)->next)
        if (*p == listener) {
            *p = listener->next;
            break;
        }
    pthread_mutex_unlock(&lock);
}

static enum net_kind kind_of(const char *name) {
    char path[96];
    snprintf(path, sizeof path, "/sys/class/net/%s/wireless", name);
    if (!access(path, F_OK)) return NET_WIFI;
    if (!strncmp(name, "ww", 2)) return NET_CELLULAR;
    if (!strncmp(name, "tun", 3) || !strncmp(name, "tap", 3) || !strncmp(name, "wg", 2) || !strncmp(name, "ppp", 3))
        return NET_OTHER;
    return NET_WIRED;
}
int net_interfaces(struct net_interface *out, int max) {
    struct ifaddrs *all;
    int count = 0;
    if (getifaddrs(&all)) return 0;
    for (struct ifaddrs *a = all; a; a = a->ifa_next) {
        int family = a->ifa_addr ? a->ifa_addr->sa_family : 0, i = 0;
        if ((family != AF_INET && family != AF_INET6) || a->ifa_flags & IFF_LOOPBACK ||
            (a->ifa_flags & (IFF_UP | IFF_RUNNING)) != (IFF_UP | IFF_RUNNING)) continue;
        while (i < count && strcmp(out[i].name, a->ifa_name)) i++;
        if (i == count) {
            if (count == max) continue;
            memset(&out[i], 0, sizeof out[i]);
            snprintf(out[i].name, sizeof out[i].name, "%s", a->ifa_name);
            out[i].index = if_nametoindex(a->ifa_name);
            out[i].kind = kind_of(a->ifa_name);
            count++;
        }
        if (family == AF_INET) out[i].ipv4 = true;
        else out[i].ipv6 = true;
    }
    freeifaddrs(all);
    return count;
}
