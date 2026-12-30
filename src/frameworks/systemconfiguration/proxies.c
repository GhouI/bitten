/* The system's proxy settings, for SystemConfiguration and CFNetwork. On
 * Linux they are the environment variables programs agree on: http_proxy,
 * https_proxy, ftp_proxy, all_proxy and no_proxy. */
#include <ctype.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>

#include "../corefoundation/cf.h"

#define KEY(symbol, text)                          \
    static const struct cf_string *d_##symbol;     \
    DX_EXPORT("_" #symbol, &d_##symbol);           \
    __attribute__((constructor)) static void init_##symbol(void) { d_##symbol = d___CFStringMakeConstantString(text); }
/* CFNetwork's names for the settings are the same strings. */
#define SETTING(name) KEY(kSCPropNetProxies##name, #name) KEY(kCFNetworkProxies##name, #name)
SETTING(HTTPEnable)
SETTING(HTTPProxy)
SETTING(HTTPPort)
SETTING(HTTPSEnable)
SETTING(HTTPSProxy)
SETTING(HTTPSPort)
SETTING(FTPEnable)
SETTING(FTPProxy)
SETTING(FTPPort)
SETTING(FTPPassive)
SETTING(GopherEnable)
SETTING(GopherProxy)
SETTING(GopherPort)
SETTING(SOCKSEnable)
SETTING(SOCKSProxy)
SETTING(SOCKSPort)
SETTING(ExceptionsList)
SETTING(ExcludeSimpleHostnames)
SETTING(ProxyAutoConfigEnable)
SETTING(ProxyAutoConfigURLString)
SETTING(ProxyAutoDiscoveryEnable)
KEY(kCFProxyTypeKey, "kCFProxyTypeKey")
KEY(kCFProxyHostNameKey, "kCFProxyHostNameKey")
KEY(kCFProxyPortNumberKey, "kCFProxyPortNumberKey")
KEY(kCFProxyUsernameKey, "kCFProxyUsernameKey")
KEY(kCFProxyPasswordKey, "kCFProxyPasswordKey")
KEY(kCFProxyAutoConfigurationURLKey, "kCFProxyAutoConfigurationURLKey")
KEY(kCFProxyAutoConfigurationJavaScriptKey, "kCFProxyAutoConfigurationJavaScriptKey")
KEY(kCFProxyTypeNone, "kCFProxyTypeNone")
KEY(kCFProxyTypeHTTP, "kCFProxyTypeHTTP")
KEY(kCFProxyTypeHTTPS, "kCFProxyTypeHTTPS")
KEY(kCFProxyTypeSOCKS, "kCFProxyTypeSOCKS")
KEY(kCFProxyTypeFTP, "kCFProxyTypeFTP")
KEY(kCFProxyTypeAutoConfigurationURL, "kCFProxyTypeAutoConfigurationURL")
KEY(kCFProxyTypeAutoConfigurationJavaScript, "kCFProxyTypeAutoConfigurationJavaScript")

struct table {
    const void *keys[32], *values[32];
    int n;
};
static void put(struct table *t, const char *key, const void *value) {
    t->keys[t->n] = d___CFStringMakeConstantString(key);
    t->values[t->n++] = value;
}
static void put_constant(struct table *t, const struct cf_string *key, const struct cf_string *value) {
    t->keys[t->n] = key;
    t->values[t->n++] = d_CFRetain(value);
}
static const void *number(int n) { return d_CFNumberCreate(NULL, 9 /* kCFNumberIntType */, &n); }
static const void *string(const char *s) { return d_CFStringCreateWithCString(NULL, s, CF_UTF8); }
static struct cf_dict *finish(struct table *t) {
    struct cf_dict *d = d_CFDictionaryCreate(NULL, t->keys, t->values, t->n, &d_kCFTypeDictionaryKeyCallBacks,
                                             &d_kCFTypeDictionaryValueCallBacks);
    for (int i = 0; i < t->n; i++) d_CFRelease(t->values[i]);
    return d;
}

struct proxy { char host[256], user[128], password[128]; int port; bool socks; };

static void decode(char *out, size_t size, const char *s, size_t n) {
    size_t at = 0;
    for (size_t i = 0; i < n && at < size - 1; i++) {
        unsigned c;
        if (s[i] == '%' && i + 2 < n && isxdigit((unsigned char)s[i + 1]) && isxdigit((unsigned char)s[i + 2])) {
            sscanf(s + i + 1, "%2x", &c);
            out[at++] = (char)c;
            i += 2;
        } else out[at++] = s[i];
    }
    out[at] = 0;
}

static const char *variable(const char *lower) {
    char upper[32];
    const char *v = getenv(lower);
    if (v && *v) return v;
    /* Not HTTP_PROXY: a web server's CGI programs get it from the client. */
    if (!strcmp(lower, "http_proxy")) return NULL;
    size_t i = 0;
    for (; lower[i] && i < sizeof upper - 1; i++) upper[i] = (char)toupper((unsigned char)lower[i]);
    upper[i] = 0;
    v = getenv(upper);
    return v && *v ? v : NULL;
}
/* scheme://user:password@host:port/ */
static bool proxy_from(const char *name, struct proxy *p) {
    const char *v = variable(name);
    if (!v) return false;
    const char *scheme = strstr(v, "://");
    p->socks = !strncasecmp(v, "socks", 5);
    p->port = p->socks ? 1080 : !strncasecmp(v, "https:", 6) ? 443 : 80;
    if (scheme) v = scheme + 3;
    p->user[0] = p->password[0] = 0;
    size_t n = strcspn(v, "/");
    for (size_t i = n; i-- > 0;)
        if (v[i] == '@') {
            const char *colon = memchr(v, ':', i);
            size_t user = colon ? (size_t)(colon - v) : i;
            decode(p->user, sizeof p->user, v, user);
            if (colon) decode(p->password, sizeof p->password, colon + 1, i - user - 1);
            v += i + 1;
            n -= i + 1;
            break;
        }
    const char *end = v + n, *host_end = end;
    if (*v == '[') {
        const char *close = memchr(v, ']', n);
        if (!close) return false;
        v++;
        host_end = close;
        if (close + 1 < end && close[1] == ':') p->port = atoi(close + 2);
    } else {
        const char *colon = memchr(v, ':', n);
        if (colon) {
            host_end = colon;
            p->port = atoi(colon + 1);
        }
    }
    if (host_end == v || host_end - v >= (long)sizeof p->host || p->port <= 0 || p->port > 65535) return false;
    memcpy(p->host, v, (size_t)(host_end - v));
    p->host[host_end - v] = 0;
    return true;
}

static void put_proxy(struct table *t, const char *prefix, const struct proxy *p) {
    char key[32];
    snprintf(key, sizeof key, "%sEnable", prefix);
    put(t, key, number(1));
    snprintf(key, sizeof key, "%sProxy", prefix);
    put(t, key, string(p->host));
    snprintf(key, sizeof key, "%sPort", prefix);
    put(t, key, number(p->port));
    if (!p->user[0]) return;
    snprintf(key, sizeof key, "%sUser", prefix);
    put(t, key, string(p->user));
    snprintf(key, sizeof key, "%sPassword", prefix);
    put(t, key, string(p->password));
}
struct cf_dict *sc_proxy_settings(void) {
    static const struct { const char *variable, *prefix; } kinds[] = {
        {"http_proxy", "HTTP"}, {"https_proxy", "HTTPS"}, {"ftp_proxy", "FTP"}};
    struct table t = {.n = 0};
    struct proxy all, p, socks = {.port = 0};
    bool have_all = proxy_from("all_proxy", &all);
    if (have_all && all.socks) socks = all;
    for (int i = 0; i < 3; i++) {
        if (!proxy_from(kinds[i].variable, &p)) {
            if (!have_all || all.socks) continue;
            p = all;
        }
        if (!p.socks) put_proxy(&t, kinds[i].prefix, &p);
        else if (!socks.port) socks = p;
    }
    if (socks.port) put_proxy(&t, "SOCKS", &socks);
    const void *hosts[64];
    int count = 0;
    const char *none = variable("no_proxy");
    while (none && *none && count < 64) {
        none += strspn(none, ", ");
        size_t n = strcspn(none, ", ");
        char host[256];
        if (n) {
            /* ".example.com" is written "*.example.com" on a Mac. */
            snprintf(host, sizeof host, "%s%.*s", *none == '.' ? "*" : "", (int)n, none);
            hosts[count++] = string(host);
        }
        none += n;
    }
    if (count) put(&t, "ExceptionsList", d_CFArrayCreate(NULL, hosts, count, &d_kCFTypeArrayCallBacks));
    for (int i = 0; i < count; i++) d_CFRelease(hosts[i]);
    put(&t, "FTPPassive", number(1));
    return finish(&t);
}

static struct cf_dict *d_SCDynamicStoreCopyProxies(const void *store) { return sc_proxy_settings(); }
DX_FN(SCDynamicStoreCopyProxies);
static struct cf_dict *d_CFNetworkCopySystemProxySettings(void) { return sc_proxy_settings(); }
DX_FN(CFNetworkCopySystemProxySettings);

static bool matches(const char *pattern, const char *host) {
    if (!strcmp(pattern, "*")) return true;
    if (!strncmp(pattern, "*.", 2)) pattern += 2;
    size_t p = strlen(pattern), h = strlen(host);
    return p <= h && !strcasecmp(host + h - p, pattern) && (p == h || host[h - p - 1] == '.');
}

struct cf_url;
const struct cf_string *d_CFURLGetString(const struct cf_url *url);
struct cf_url *d_CFURLCopyAbsoluteURL(const struct cf_url *url);
static struct cf_array *d_CFNetworkCopyProxiesForURL(const struct cf_url *url, const struct cf_dict *set) {
    char text[1024] = "", host[256] = "";
    struct cf_url *absolute = d_CFURLCopyAbsoluteURL(url);
    if (absolute) {
        d_CFStringGetCString(CF_STR(d_CFURLGetString(absolute)), text, sizeof text, CF_UTF8);
        d_CFRelease(absolute);
    }
    char *after = strstr(text, "://");
    if (after) {
        char *start = after + 3, *at = strpbrk(start, "@/");
        if (at && *at == '@') start = at + 1;
        snprintf(host, sizeof host, "%.*s", (int)strcspn(start, ":/"), start);
        *after = 0;
    }
    bool direct = !set || !after;
    const struct cf_array *none = set ? d_CFDictionaryGetValue(set, d_kSCPropNetProxiesExceptionsList) : NULL;
    for (CFIndex i = 0; none && !direct && i < d_CFArrayGetCount(none); i++) {
        char pattern[256];
        const struct cf_string *item = CF_STR((const struct cf_string *)d_CFArrayGetValueAtIndex(none, i));
        direct = d_CFStringGetCString(item, pattern, sizeof pattern, CF_UTF8) && matches(pattern, host);
    }
    const struct {
        bool wanted;
        const struct cf_string *enable, *name, *port, *type;
        const char *user, *password;
    } kinds[] = {
        {!strcasecmp(text, "http"), d_kSCPropNetProxiesHTTPEnable, d_kSCPropNetProxiesHTTPProxy,
         d_kSCPropNetProxiesHTTPPort, d_kCFProxyTypeHTTP, "HTTPUser", "HTTPPassword"},
        {!strcasecmp(text, "https"), d_kSCPropNetProxiesHTTPSEnable, d_kSCPropNetProxiesHTTPSProxy,
         d_kSCPropNetProxiesHTTPSPort, d_kCFProxyTypeHTTPS, "HTTPSUser", "HTTPSPassword"},
        {!strcasecmp(text, "ftp"), d_kSCPropNetProxiesFTPEnable, d_kSCPropNetProxiesFTPProxy,
         d_kSCPropNetProxiesFTPPort, d_kCFProxyTypeFTP, "FTPUser", "FTPPassword"},
        {true, d_kSCPropNetProxiesSOCKSEnable, d_kSCPropNetProxiesSOCKSProxy, d_kSCPropNetProxiesSOCKSPort,
         d_kCFProxyTypeSOCKS, "SOCKSUser", "SOCKSPassword"},
    };
    const void *found[4];
    int n = 0;
    for (int i = 0; i < 4 && !direct; i++) {
        const void *enable = kinds[i].wanted ? d_CFDictionaryGetValue(set, kinds[i].enable) : NULL;
        const void *name = d_CFDictionaryGetValue(set, kinds[i].name), *port = d_CFDictionaryGetValue(set, kinds[i].port);
        int on = 0;
        if (!enable || !name || !d_CFNumberGetValue(enable, 9, &on) || !on) continue;
        struct table t = {.n = 0};
        put_constant(&t, d_kCFProxyTypeKey, kinds[i].type);
        put_constant(&t, d_kCFProxyHostNameKey, name);
        if (port) put_constant(&t, d_kCFProxyPortNumberKey, port);
        const void *user = d_CFDictionaryGetValue(set, d___CFStringMakeConstantString(kinds[i].user));
        const void *password = d_CFDictionaryGetValue(set, d___CFStringMakeConstantString(kinds[i].password));
        if (user) put_constant(&t, d_kCFProxyUsernameKey, user);
        if (password) put_constant(&t, d_kCFProxyPasswordKey, password);
        found[n++] = finish(&t);
    }
    if (!n) {
        struct table t = {.n = 0};
        put_constant(&t, d_kCFProxyTypeKey, d_kCFProxyTypeNone);
        found[n++] = finish(&t);
    }
    struct cf_array *result = d_CFArrayCreate(NULL, found, n, &d_kCFTypeArrayCallBacks);
    for (int i = 0; i < n; i++) d_CFRelease(found[i]);
    return result;
}
DX_FN(CFNetworkCopyProxiesForURL);

/* Only for a proxy configuration script, which these settings never name. */
static void *d_CFNetworkExecuteProxyAutoConfigurationURL(const void *script, const void *url, void *done, void *context) {
    return NULL;
}
DX_FN(CFNetworkExecuteProxyAutoConfigurationURL);
