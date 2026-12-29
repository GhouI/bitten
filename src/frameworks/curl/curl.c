/* libcurl bridge: forwards Darwin /usr/lib/libcurl.4.dylib calls directly to
 * the host Linux libcurl.so.4 via dlopen/dlsym. The C ABI and CURLoption /
 * CURLINFO / CURLMoption enum values are identical on x86-64 Linux and macOS. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

#include "dx.h"
#include "dx_stdio.h"

static void *curl_handle;
static pthread_mutex_t curl_lock = PTHREAD_MUTEX_INITIALIZER;

static void *curl_sym(const char *name) {
    pthread_mutex_lock(&curl_lock);
    if (!curl_handle) {
        curl_handle = dlopen("libcurl.so.4", RTLD_LAZY | RTLD_LOCAL);
        if (!curl_handle) curl_handle = dlopen("libcurl-gnutls.so.4", RTLD_LAZY | RTLD_LOCAL);
        if (!curl_handle) curl_handle = dlopen("libcurl.so", RTLD_LAZY | RTLD_LOCAL);
    }
    void *h = curl_handle;
    pthread_mutex_unlock(&curl_lock);
    return h ? dlsym(h, name) : NULL;
}

#define CURL_SYM(name, ret, params, args, fallback)                     \
    static ret d_##name params {                                        \
        static ret (*fn) params;                                        \
        if (!fn) fn = (ret (*) params)curl_sym(#name);                  \
        return fn ? fn args : (fallback);                               \
    }                                                                   \
    DX_FN(name)

#define CURL_SYM_VOID(name, params, args)                               \
    static void d_##name params {                                       \
        static void (*fn) params;                                       \
        if (!fn) fn = (void (*) params)curl_sym(#name);                 \
        if (fn) fn args;                                                \
    }                                                                   \
    DX_FN(name)

/* Global lifecycle & version */
CURL_SYM(curl_global_init, int, (long flags), (flags), 2);
CURL_SYM(curl_global_init_mem, int, (long flags, void *m, void *f, void *r, void *s, void *c), (flags, m, f, r, s, c), 2);
CURL_SYM_VOID(curl_global_cleanup, (void), ());
CURL_SYM(curl_global_sslset, int, (int id, const char *name, const void ***available), (id, name, available), 3 /* no back ends */);
CURL_SYM(curl_version, char *, (void), (), "libcurl/0.0.0");
CURL_SYM(curl_version_info, void *, (int age), (age), NULL);
CURL_SYM_VOID(curl_free, (void *p), (p));
CURL_SYM(curl_getdate, long, (const char *p, const long *unused), (p, unused), -1);

/* Easy interface */
CURL_SYM(curl_easy_duphandle, void *, (void *h), (h), NULL);
CURL_SYM_VOID(curl_easy_cleanup, (void *h), (h));
CURL_SYM(curl_easy_perform, int, (void *h), (h), 2);
CURL_SYM(curl_easy_pause, int, (void *h, int bitmask), (h, bitmask), 2);
CURL_SYM(curl_easy_strerror, const char *, (int code), (code), "curl error");
CURL_SYM(curl_easy_escape, char *, (void *h, const char *s, int len), (h, s, len), NULL);
CURL_SYM(curl_easy_unescape, char *, (void *h, const char *s, int len, int *outlen), (h, s, len, outlen), NULL);
CURL_SYM(curl_easy_recv, int, (void *h, void *buf, size_t buflen, size_t *n), (h, buf, buflen, n), 2);
CURL_SYM(curl_easy_send, int, (void *h, const void *buf, size_t buflen, size_t *n), (h, buf, buflen, n), 2);
CURL_SYM(curl_easy_upkeep, int, (void *h), (h), 0);

/* Variadic 3-argument setters/getters (single pointer or integer arg in %rdx).
 * Without callbacks curl uses the FILEs the program gave it as data, and
 * those are Darwin's: its default fread and fwrite are replaced to match. */
static int d_curl_easy_setopt(void *h, int opt, intptr_t arg) {
    static int (*fn)(void *, int, ...);
    enum { OPT_WRITEDATA = 10001, OPT_READDATA = 10009, OPT_STDERR = 10037, OPT_WRITEFUNCTION = 20011,
           OPT_READFUNCTION = 20012 };
    if (!fn) fn = (int (*)(void *, int, ...))curl_sym("curl_easy_setopt");
    if (!fn) return 2;
    if (opt == OPT_STDERR && arg) arg = (intptr_t)dx_file_host((d_FILE *)arg);
    if (opt == OPT_WRITEFUNCTION && !arg) arg = (intptr_t)dx_file_write;
    if (opt == OPT_READFUNCTION && !arg) arg = (intptr_t)dx_file_read;
    if (opt == OPT_WRITEDATA && !arg) arg = (intptr_t)dx_stdout;
    if (opt == OPT_READDATA && !arg) arg = (intptr_t)dx_stdin;
    return fn(h, opt, arg);
}
DX_FN(curl_easy_setopt);
static void *curl_defaults(void *h) {
    if (h) {
        d_curl_easy_setopt(h, 20011, 0);
        d_curl_easy_setopt(h, 20012, 0);
        d_curl_easy_setopt(h, 10001, 0);
        d_curl_easy_setopt(h, 10009, 0);
    }
    return h;
}
static void *d_curl_easy_init(void) {
    static void *(*fn)(void);
    if (!fn) fn = (void *(*)(void))curl_sym("curl_easy_init");
    return fn ? curl_defaults(fn()) : NULL;
}
DX_FN(curl_easy_init);
static void d_curl_easy_reset(void *h) {
    static void (*fn)(void *);
    if (!fn) fn = (void (*)(void *))curl_sym("curl_easy_reset");
    if (fn) { fn(h); curl_defaults(h); }
}
DX_FN(curl_easy_reset);

static int d_curl_easy_getinfo(void *h, int info, void *arg) {
    static int (*fn)(void *, int, ...);
    if (!fn) fn = (int (*)(void *, int, ...))curl_sym("curl_easy_getinfo");
    return fn ? fn(h, info, arg) : 2;
}
DX_FN(curl_easy_getinfo);

/* Multi interface */
CURL_SYM(curl_multi_init, void *, (void), (), NULL);
CURL_SYM(curl_multi_cleanup, int, (void *m), (m), 0);
CURL_SYM(curl_multi_add_handle, int, (void *m, void *h), (m, h), 1);
CURL_SYM(curl_multi_remove_handle, int, (void *m, void *h), (m, h), 1);
CURL_SYM(curl_multi_perform, int, (void *m, int *running), (m, running), 1);
CURL_SYM(curl_multi_wait, int, (void *m, void *extra_fds, unsigned extra_nfds, int timeout_ms, int *numfds),
         (m, extra_fds, extra_nfds, timeout_ms, numfds), 1);
CURL_SYM(curl_multi_poll, int, (void *m, void *extra_fds, unsigned extra_nfds, int timeout_ms, int *numfds),
         (m, extra_fds, extra_nfds, timeout_ms, numfds), 1);
CURL_SYM(curl_multi_wakeup, int, (void *m), (m), 0);
CURL_SYM(curl_multi_info_read, void *, (void *m, int *msgs_in_queue), (m, msgs_in_queue), NULL);
CURL_SYM(curl_multi_fdset, int, (void *m, void *r, void *w, void *e, int *maxfd), (m, r, w, e, maxfd), 1);
CURL_SYM(curl_multi_timeout, int, (void *m, long *ms), (m, ms), 1);
CURL_SYM(curl_multi_socket_action, int, (void *m, int sockfd, int ev_bitmask, int *running),
         (m, sockfd, ev_bitmask, running), 1);
CURL_SYM(curl_multi_assign, int, (void *m, int sockfd, void *sockp), (m, sockfd, sockp), 1);
CURL_SYM(curl_multi_strerror, const char *, (int code), (code), "curl multi error");

static int d_curl_multi_setopt(void *m, int opt, intptr_t arg) {
    static int (*fn)(void *, int, ...);
    if (!fn) fn = (int (*)(void *, int, ...))curl_sym("curl_multi_setopt");
    return fn ? fn(m, opt, arg) : 1;
}
DX_FN(curl_multi_setopt);

/* Share interface */
CURL_SYM(curl_share_init, void *, (void), (), NULL);
CURL_SYM(curl_share_cleanup, int, (void *sh), (sh), 0);
CURL_SYM(curl_share_strerror, const char *, (int code), (code), "curl share error");

static int d_curl_share_setopt(void *sh, int opt, intptr_t arg) {
    static int (*fn)(void *, int, ...);
    if (!fn) fn = (int (*)(void *, int, ...))curl_sym("curl_share_setopt");
    return fn ? fn(sh, opt, arg) : 1;
}
DX_FN(curl_share_setopt);

/* Linked lists, MIME, URL API */
CURL_SYM(curl_slist_append, void *, (void *list, const char *str), (list, str), NULL);
CURL_SYM_VOID(curl_slist_free_all, (void *list), (list));
CURL_SYM(curl_mime_init, void *, (void *easy), (easy), NULL);
CURL_SYM_VOID(curl_mime_free, (void *mime), (mime));
CURL_SYM(curl_mime_addpart, void *, (void *mime), (mime), NULL);
CURL_SYM(curl_mime_name, int, (void *part, const char *name), (part, name), 2);
CURL_SYM(curl_mime_data, int, (void *part, const char *data, size_t size), (part, data, size), 2);
CURL_SYM(curl_mime_filedata, int, (void *part, const char *filename), (part, filename), 2);
CURL_SYM(curl_mime_filename, int, (void *part, const char *filename), (part, filename), 2);
CURL_SYM(curl_mime_type, int, (void *part, const char *mimetype), (part, mimetype), 2);
CURL_SYM(curl_mime_encoder, int, (void *part, const char *encoding), (part, encoding), 2);
CURL_SYM(curl_mime_headers, int, (void *part, void *headers, int take_ownership), (part, headers, take_ownership), 2);
CURL_SYM(curl_mime_subparts, int, (void *part, void *subparts), (part, subparts), 2);
CURL_SYM(curl_mime_data_cb, int, (void *part, int64_t size, void *read, void *seek, void *free, void *arg),
         (part, size, read, seek, free, arg), 2);

/* The older way to build a form: options and their values up to
 * CURLFORM_END. They go on to the host as one array, which means the same to
 * curl as the list; an array in the list is copied into it, as curl refuses
 * one inside another. */
struct curl_form { int option; const char *value; };
static int d_curl_formadd(void **first, void **last, ...) {
    enum { FORM_ARRAY = 8, FORM_END = 17, FORMADD_MEMORY = 1, FORMADD_DISABLED = 7 };
    static int (*fn)(void **, void **, ...);
    if (!fn) fn = (int (*)(void **, void **, ...))curl_sym("curl_formadd");
    if (!fn) return FORMADD_DISABLED;
    struct curl_form *all = NULL;
    size_t count = 0, room = 0;
    va_list ap;
    va_start(ap, last);
    for (int more = 1; more;) {
        const struct curl_form *array = NULL;
        do {
            struct curl_form one = {0};
            if (array) one = *array++;
            else if ((one.option = va_arg(ap, int)) != FORM_END) one.value = va_arg(ap, const char *);
            if (one.option == FORM_ARRAY && !array) {
                array = (const struct curl_form *)one.value;
                if (array) continue;
            }
            if (count == room) {
                struct curl_form *bigger = realloc(all, (room = room ? room * 2 : 16) * sizeof *all);
                if (!bigger) {
                    free(all);
                    va_end(ap);
                    return FORMADD_MEMORY;
                }
                all = bigger;
            }
            if (one.option == FORM_END && array) break; /* of the array only */
            all[count++] = one;
            if (one.option == FORM_END) more = 0;
        } while (array);
    }
    va_end(ap);
    int result = fn(first, last, FORM_ARRAY, all, FORM_END);
    free(all);
    return result;
}
DX_FN(curl_formadd);
CURL_SYM_VOID(curl_formfree, (void *form), (form));
CURL_SYM(curl_formget, int, (void *form, void *arg, size_t (*append)(void *, const char *, size_t)), (form, arg, append), 2);

CURL_SYM(curl_url_strerror, const char *, (int code), (code), "curl URL error");
CURL_SYM(curl_url, void *, (void), (), NULL);
CURL_SYM_VOID(curl_url_cleanup, (void *u), (u));
CURL_SYM(curl_url_dup, void *, (void *u), (u), NULL);
CURL_SYM(curl_url_set, int, (void *u, int part, const char *content, unsigned flags), (u, part, content, flags), 1);
CURL_SYM(curl_url_get, int, (void *u, int part, char **content, unsigned flags), (u, part, content, flags), 1);
