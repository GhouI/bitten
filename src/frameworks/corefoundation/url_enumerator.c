/* CFURLEnumerator: the files of a directory, or of all below it, and the
 * mounted volumes. */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>

#include "cf_internal.h"

extern const struct cf_string *d_kCFErrorDomainCocoa, *d_kCFErrorUnderlyingErrorKey, *d_kCFErrorURLKey, *d_kCFErrorFilePathKey;

enum {
    DESCEND = 1 << 0, SKIP_INVISIBLES = 1 << 1, SKIP_PACKAGES = 1 << 3, PRE_ORDER = 1 << 4, POST_ORDER = 1 << 5,
    RELATIVE = 1 << 6
};
enum { NEXT_SUCCESS = 1, NEXT_END = 2, NEXT_ERROR = 3, NEXT_POST_ORDER = 4 };

/* A directory being read. */
struct level {
    struct level *up;
    DIR *entries;
    char *path;
};
struct cf_url_enumerator {
    struct cf_object head;
    unsigned long options;
    /* volumes */
    struct cf_url **urls;
    size_t count, index, capacity;
    int failed;
    /* a directory */
    struct cf_url *root, *current;
    size_t root_length;
    struct level *in;
    CFIndex depth;
    char *enter; /* to be read next: the root at first, then a directory just returned */
};

static void leave(struct cf_url_enumerator *e) {
    struct level *l = e->in;
    e->in = l->up;
    e->depth--;
    closedir(l->entries);
    free(l->path);
    free(l);
}
static void enumerator_destroy(void *object) {
    struct cf_url_enumerator *e = object;
    for (size_t i = 0; i < e->count; i++) d_CFRelease(e->urls[i]);
    free(e->urls);
    while (e->in) leave(e);
    if (e->root) d_CFRelease(e->root);
    if (e->current) d_CFRelease(e->current);
    free(e->enter);
}
static const struct cf_ops enumerator_ops = { .destroy = enumerator_destroy };
CF_TYPE_ID(CFURLEnumerator, CF_URL_ENUMERATOR);

static bool is_enumerator(const struct cf_url_enumerator *e) {
    return e && cf_is_cf(e) && d_CFGetTypeID(e) == CF_URL_ENUMERATOR;
}

/* ---- volumes ---- */

static int add_volume(const char *path, int hidden, int local, void *context) {
    (void)local;
    struct cf_url_enumerator *e = context;
    if (hidden && e->options & SKIP_INVISIBLES) return 1;
    struct cf_url *url = cf_file_url(e->head.allocator, path, 1, NULL);
    if (!url) { e->failed = 1; return 0; }
    for (size_t i = 0; i < e->count; i++) {
        if (d_CFEqual(url, e->urls[i])) { d_CFRelease(url); return 1; }
    }
    if (e->count == e->capacity) {
        size_t cap = e->capacity ? 2 * e->capacity : 8;
        struct cf_url **new_urls = realloc(e->urls, cap * sizeof *new_urls);
        if (!new_urls) {
            d_CFRelease(url);
            e->failed = 1;
            return 0;
        }
        e->urls = new_urls;
        e->capacity = cap;
    }
    e->urls[e->count++] = url;
    return 1;
}
static struct cf_url_enumerator *d_CFURLEnumeratorCreateForMountedVolumes(const void *allocator, unsigned long options,
                                                                          const struct cf_array *property_keys) {
    /* Properties are looked up when they are asked for, here and below. */
    (void)property_keys;
    struct cf_url_enumerator *e = cf_alloc(allocator, sizeof *e, CF_URL_ENUMERATOR, &enumerator_ops);
    if (!e) return NULL;
    e->options = options;
    if (dx_visit_directory_mounts(add_volume, e) < 0 || e->failed) {
        d_CFRelease(e);
        return NULL;
    }
    return e;
}
DX_FN(CFURLEnumeratorCreateForMountedVolumes);

/* ---- a directory ---- */

static struct cf_url_enumerator *d_CFURLEnumeratorCreateForDirectoryURL(const void *allocator, const struct cf_url *directory,
                                                                        unsigned long options, const struct cf_array *keys) {
    (void)keys;
    char *path = directory ? cf_url_path(directory, 1) : NULL;
    if (!path || path[0] != '/') {
        free(path);
        return NULL;
    }
    struct cf_url_enumerator *e = cf_alloc(allocator, sizeof *e, CF_URL_ENUMERATOR, &enumerator_ops);
    if (!e) {
        free(path);
        return NULL;
    }
    size_t n = strlen(path);
    while (n > 1 && path[n - 1] == '/') path[--n] = '\0';
    e->options = options;
    e->root = (struct cf_url *)d_CFRetain(directory);
    e->root_length = n;
    e->enter = path;
    return e;
}
DX_FN(CFURLEnumeratorCreateForDirectoryURL);

static struct cf_url *url_of(struct cf_url_enumerator *e, const char *path, bool directory) {
    if (!(e->options & RELATIVE)) return cf_file_url(e->head.allocator, path, directory, NULL);
    path += e->root_length;
    while (*path == '/') path++;
    return cf_file_url(e->head.allocator, path, directory, e->root);
}
static const struct cf_error *read_error(struct cf_url_enumerator *e, const char *path, int error) {
    enum { READ_UNKNOWN = 256, READ_NO_PERMISSION = 257, READ_NO_SUCH_FILE = 260 };
    struct cf_error *cause = d_CFErrorCreate(NULL, d_kCFErrorDomainPOSIX, dx_errno_to_darwin(error), NULL);
    struct cf_url *url = url_of(e, path, true);
    struct cf_string *text = d_CFStringCreateWithCString(NULL, path, 0x08000100);
    const void *names[] = {d_kCFErrorUnderlyingErrorKey, d_kCFErrorURLKey, d_kCFErrorFilePathKey};
    const void *values[] = {cause, url, text};
    struct cf_dict *info = d_CFDictionaryCreate(NULL, names, values, 3, &d_kCFTypeDictionaryKeyCallBacks,
                                                &d_kCFTypeDictionaryValueCallBacks);
    struct cf_error *result = d_CFErrorCreate(NULL, d_kCFErrorDomainCocoa,
                                              error == ENOENT ? READ_NO_SUCH_FILE : error == EACCES || error == EPERM ? READ_NO_PERMISSION
                                                                                                                     : READ_UNKNOWN, info);
    d_CFRelease(info);
    d_CFRelease(text);
    d_CFRelease(url);
    d_CFRelease(cause);
    return result;
}
/* Starts reading the directory that is to be entered. */
static int enter(struct cf_url_enumerator *e) {
    char mapped[PATH_MAX], *path = e->enter;
    e->enter = NULL;
    DIR *entries = opendir(dx_path(path, mapped, sizeof mapped));
    struct level *l = entries ? calloc(1, sizeof *l) : NULL;
    if (!l) {
        int error = entries ? ENOMEM : errno;
        if (entries) closedir(entries);
        e->failed = error;
        free(l);
        e->enter = path; /* for the message */
        return 0;
    }
    l->up = e->in;
    l->entries = entries;
    l->path = path;
    e->in = l;
    e->depth++;
    return 1;
}
/* The caller owns no reference to the URL: the enumerator holds it until it moves on. */
static CFIndex give(struct cf_url_enumerator *e, const struct cf_url **url, const char *path, bool directory, CFIndex result) {
    e->current = url_of(e, path, directory);
    if (url) *url = e->current;
    return result;
}
static CFIndex d_CFURLEnumeratorGetNextURL(struct cf_url_enumerator *e, const struct cf_url **url, const void **error) {
    if (error) *error = NULL;
    if (url) *url = NULL;
    if (!is_enumerator(e)) return NEXT_END;
    if (!e->root) {
        if (e->index >= e->count) return NEXT_END;
        if (url) *url = e->urls[e->index];
        ++e->index;
        return NEXT_SUCCESS;
    }
    if (e->current) d_CFRelease(e->current);
    e->current = NULL;
    /* directories come before what is in them unless only the other is asked for */
    bool before = e->options & PRE_ORDER || !(e->options & POST_ORDER);
    for (;;) {
        if (e->enter && !enter(e)) {
            if (error) *error = read_error(e, e->enter, e->failed);
            free(e->enter);
            e->enter = NULL;
            return NEXT_ERROR;
        }
        if (!e->in) return NEXT_END;
        struct dirent *d = readdir(e->in->entries);
        if (!d) {
            char *done = strdup(e->in->path);
            leave(e);
            if (e->in && e->options & POST_ORDER && done) {
                CFIndex result = give(e, url, done, true, NEXT_POST_ORDER);
                free(done);
                return result;
            }
            free(done);
            continue;
        }
        if (!strcmp(d->d_name, ".") || !strcmp(d->d_name, "..")) continue;
        if (e->options & SKIP_INVISIBLES && d->d_name[0] == '.') continue;
        char *path = NULL, mapped[PATH_MAX];
        if (asprintf(&path, "%s/%s", strcmp(e->in->path, "/") ? e->in->path : "", d->d_name) < 0) return NEXT_END;
        const char *host = dx_path(path, mapped, sizeof mapped);
        struct stat st;
        if ((e->options & SKIP_INVISIBLES && cf_finder_flags(host) & FINDER_INVISIBLE) || lstat(host, &st)) {
            free(path);
            continue;
        }
        bool directory = S_ISDIR(st.st_mode);
        if (directory && e->options & DESCEND && !(e->options & SKIP_PACKAGES && cf_is_package_name(d->d_name))) {
            e->enter = path;
            if (before) return give(e, url, path, true, NEXT_SUCCESS);
            continue;
        }
        CFIndex result = give(e, url, path, directory, NEXT_SUCCESS);
        free(path);
        return result;
    }
}
DX_FN(CFURLEnumeratorGetNextURL);

static void d_CFURLEnumeratorSkipDescendents(struct cf_url_enumerator *e) {
    if (!is_enumerator(e) || !e->current) return;
    free(e->enter);
    e->enter = NULL;
}
DX_FN(CFURLEnumeratorSkipDescendents);
static CFIndex d_CFURLEnumeratorGetDescendentLevel(const struct cf_url_enumerator *e) { return is_enumerator(e) ? e->depth : 0; }
DX_FN(CFURLEnumeratorGetDescendentLevel);
static Boolean d_CFURLEnumeratorGetSourceDidChange(const struct cf_url_enumerator *e) { return 0; }
DX_FN(CFURLEnumeratorGetSourceDidChange);
