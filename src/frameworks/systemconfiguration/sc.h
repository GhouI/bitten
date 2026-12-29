/* Shared by the parts of SystemConfiguration. */
#ifndef DX_SC_H
#define DX_SC_H

#include <stdbool.h>

#include "../corefoundation/cf.h"

enum { SC_OK = 0, SC_FAILED = 1001, SC_INVALID_ARGUMENT = 1002, SC_NO_KEY = 1004 };
void sc_set_error(int code); /* what SCError answers on this thread */

/* SCDynamicStoreContext and SCNetworkReachabilityContext */
struct sc_context {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *);
    void (*release)(const void *);
    struct cf_string *(*describe)(const void *);
};

struct cf_dict *sc_proxy_settings(void); /* proxies.c */
bool sc_has_default_route(bool v6);      /* store.c */

#endif
