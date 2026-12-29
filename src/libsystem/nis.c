/* The network information service (yp_match and the rest) for a computer that
 * is bound to no server: Linux runs no ypbind a program's calls could ask. */
#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#include "dx.h"

enum { BAD_ARGUMENTS = 1, NO_YPBIND = 10, NO_DOMAIN = 12 };

static int d_yp_get_default_domain(char **domain) {
    static char name[65];
    *domain = NULL;
    if (getdomainname(name, sizeof name) || !*name || !strcmp(name, "(none)")) return NO_DOMAIN; /* what Linux says for none */
    *domain = name;
    return 0;
}
DX_FN(yp_get_default_domain);
static int unbound(const char *domain, const char *map) { return domain && *domain && map && *map ? NO_YPBIND : BAD_ARGUMENTS; }
static int d_yp_match(const char *domain, const char *map, const char *key, int length, char **value, int *size) {
    *value = NULL;
    *size = 0;
    return key && length > 0 ? unbound(domain, map) : BAD_ARGUMENTS;
}
DX_FN(yp_match);
static int d_yp_all(const char *domain, const char *map, void *callback) { return unbound(domain, map); }
DX_FN(yp_all);
static int d_yp_master(const char *domain, const char *map, char **name) { return unbound(domain, map); }
DX_FN(yp_master);

static const char *d_yperr_string(int code) {
    static const char *const text[] = {
        "Success", "Request arguments bad", "RPC failure", "Can't bind to server which serves this domain",
        "No such map in server's domain", "No such key in map", "YP server error", "Local resource allocation failure",
        "No more records in map database", "Can't communicate with portmapper", "Can't communicate with ypbind",
        "Can't communicate with ypserv", "Local domain name not set", "Server data base is bad",
        "YP server version mismatch - server can't supply service.", "Access violation", "Database is busy",
    };
    static char other[40];
    if (code >= 0 && code < (int)(sizeof text / sizeof *text)) return text[code];
    snprintf(other, sizeof other, "YP unknown error %d\n", code);
    return other;
}
DX_FN(yperr_string);
