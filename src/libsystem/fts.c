/* fts(3), walking a file hierarchy, with Darwin's FTS and FTSENT layouts:
 * programs read the entries' fields.
 *
 * The working directory is never changed, so fts_accpath is always the path
 * from where the program stands. That is what FTS_NOCHDIR promises, and
 * without it a program is only told to use fts_accpath. */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <limits.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "darwin_abi.h"
#include "dx.h"
#include "dx_objc.h"

enum {
    FTS_COMFOLLOW = 1, FTS_LOGICAL = 2, FTS_NOCHDIR = 4, FTS_NOSTAT = 8, FTS_PHYSICAL = 0x10, FTS_SEEDOT = 0x20,
    FTS_XDEV = 0x40, FTS_COMFOLLOWDIR = 0x400, FTS_OPTIONS = 0xcff, FTS_NAMEONLY = 0x100, FTS_STOP = 0x200,
    FTS_BLOCK = 0x10000, /* ours: the comparison is a block */
};
enum { FTS_D = 1, FTS_DC, FTS_DEFAULT, FTS_DNR, FTS_DOT, FTS_DP, FTS_ERR, FTS_F, FTS_INIT, FTS_NS, FTS_NSOK, FTS_SL, FTS_SLNONE };
enum { FTS_AGAIN = 1, FTS_FOLLOW, FTS_NOINSTR, FTS_SKIP };
enum { FTS_ROOTPARENTLEVEL = -1, FTS_ROOTLEVEL = 0 };

typedef struct entry {
    struct entry *cycle, *parent, *link;
    long number;
    void *pointer;
    char *accpath, *path;
    int error, symfd;
    uint16_t pathlen, namelen;
    uint64_t ino;
    int32_t dev;
    uint16_t nlink;
    int16_t level;
    uint16_t info, flags, instr;
    struct d_stat *statp;
    char name[1];
} entry;
_Static_assert(offsetof(entry, ino) == 72 && offsetof(entry, info) == 88 && offsetof(entry, statp) == 96 &&
               offsetof(entry, name) == 104, "Darwin FTSENT");

typedef int (*comparison)(const entry **, const entry **);
typedef struct {
    entry *cur, *child, **array;
    int32_t dev;
    char *path;
    int rfd, pathlen, nitems;
    void *compare;
    int options;
    /* ours */
    entry *parent, *done; /* the roots' parent; the entry returned last, if it is to be freed */
} walk;
_Static_assert(offsetof(walk, path) == 32 && offsetof(walk, compare) == 56 && offsetof(walk, options) == 64, "Darwin FTS");

static entry *new_entry(entry *parent, const char *name, size_t length) {
    size_t prefix = 0;
    bool slash = false;
    if (parent && parent->level >= FTS_ROOTLEVEL) {
        prefix = parent->pathlen;
        slash = !prefix || parent->path[prefix - 1] != '/';
    }
    if (prefix + slash + length >= PATH_MAX) { errno = ENAMETOOLONG; return NULL; }
    entry *e = calloc(1, offsetof(entry, name) + length + 1);
    if (!e) return NULL;
    e->path = malloc(prefix + slash + length + 1);
    e->statp = calloc(1, sizeof *e->statp);
    if (!e->path || !e->statp) { free(e->path); free(e->statp); free(e); return NULL; }
    if (prefix) memcpy(e->path, parent->path, prefix);
    if (slash) e->path[prefix] = '/';
    memcpy(e->path + prefix + slash, name, length);
    e->path[prefix + slash + length] = 0;
    e->pathlen = (uint16_t)(prefix + slash + length);
    memcpy(e->name, name, length);
    e->namelen = (uint16_t)length;
    e->accpath = e->path;
    e->parent = parent;
    e->level = parent ? parent->level + 1 : FTS_ROOTPARENTLEVEL;
    e->instr = FTS_NOINSTR;
    e->symfd = -1;
    return e;
}
static void free_entry(entry *e) {
    if (!e) return;
    free(e->path);
    free(e->statp);
    free(e);
}
static void free_list(entry *e) {
    for (entry *next; e; e = next) {
        next = e->link;
        free_entry(e);
    }
}

static bool dot(const char *name) { return name[0] == '.' && (!name[1] || (name[1] == '.' && !name[2])); }

/* Looks at the file and says what it is. The calls are bitten's own, for
 * Darwin's struct stat, path rules and errno. */
static uint16_t classify(walk *w, entry *e, bool follow) {
    static int (*stat_d)(const char *, struct d_stat *), (*lstat_d)(const char *, struct d_stat *);
    if (!lstat_d) {
        stat_d = dx_registry_lookup("_stat$INODE64");
        lstat_d = dx_registry_lookup("_lstat$INODE64");
    }
    struct d_stat *st = e->statp;
    int saved = dx_thread_self()->d_errno;
    if (follow || (w->options & FTS_LOGICAL)) {
        if (stat_d(e->accpath, st)) {
            int error = dx_thread_self()->d_errno;
            if (!lstat_d(e->accpath, st)) {
                dx_set_errno(saved);
                e->ino = st->st_ino, e->dev = st->st_dev, e->nlink = st->st_nlink;
                return FTS_SLNONE;
            }
            e->error = error;
            memset(st, 0, sizeof *st);
            return FTS_NS;
        }
    } else if (lstat_d(e->accpath, st)) {
        e->error = dx_thread_self()->d_errno;
        memset(st, 0, sizeof *st);
        return FTS_NS;
    }
    e->ino = st->st_ino, e->dev = st->st_dev, e->nlink = st->st_nlink;
    if (S_ISDIR(st->st_mode)) {
        if (e->level > FTS_ROOTLEVEL && dot(e->name)) return FTS_DOT;
        for (entry *up = e->parent; up && up->level >= FTS_ROOTLEVEL; up = up->parent)
            if (up->ino == e->ino && up->dev == e->dev) {
                e->cycle = up;
                return FTS_DC;
            }
        return FTS_D;
    }
    return S_ISLNK(st->st_mode) ? FTS_SL : S_ISREG(st->st_mode) ? FTS_F : FTS_DEFAULT;
}

static int by_program(const void *a, const void *b, void *context) {
    walk *w = context;
    if (w->options & FTS_BLOCK) {
        struct dx_block *block = w->compare;
        return ((int (*)(void *, const entry **, const entry **))(void *)block->invoke)(block, (const entry **)a, (const entry **)b);
    }
    return ((comparison)w->compare)((const entry **)a, (const entry **)b);
}
static entry *sorted(walk *w, entry *head, int count) {
    if (!w->compare || count < 2) return head;
    entry **all = malloc((size_t)count * sizeof *all);
    if (!all) return head;
    int n = 0;
    for (entry *e = head; e; e = e->link) all[n++] = e;
    qsort_r(all, (size_t)n, sizeof *all, by_program, w);
    for (int i = 0; i < n; i++) all[i]->link = i + 1 < n ? all[i + 1] : NULL;
    head = all[0];
    free(all);
    return head;
}

/* What is in the directory at hand. NULL with e->info set to FTS_DNR when
 * it cannot be read, NULL alone when it is empty. */
static entry *read_directory(walk *w, entry *e, bool names_only) {
    char buf[PATH_MAX];
    DIR *d = opendir(dx_path(e->accpath, buf, sizeof buf));
    if (!d) {
        e->info = FTS_DNR;
        e->error = dx_errno_to_darwin(errno);
        return NULL;
    }
    entry *head = NULL, **tail = &head;
    int count = 0;
    /* Without needing each file's status, its type is enough to go on. */
    bool light = (w->options & FTS_NOSTAT) && (w->options & FTS_PHYSICAL);
    for (struct dirent *item; (item = readdir(d));) {
        if (dot(item->d_name) && !(w->options & FTS_SEEDOT)) continue;
        entry *c = new_entry(e, item->d_name, strlen(item->d_name));
        if (!c) {
            e->error = dx_errno_to_darwin(errno);
            break;
        }
        c->ino = item->d_ino;
        if (names_only || (light && item->d_type != DT_DIR && item->d_type != DT_UNKNOWN)) c->info = FTS_NSOK;
        else c->info = classify(w, c, false);
        *tail = c;
        tail = &c->link;
        count++;
    }
    closedir(d);
    return sorted(w, head, count);
}

static walk *open_walk(char *const *paths, int options, void *compare, bool block) {
    if ((options & ~FTS_OPTIONS) || !(options & (FTS_LOGICAL | FTS_PHYSICAL)) || !paths) {
        dx_set_errno(22);
        return NULL;
    }
    walk *w = calloc(1, sizeof *w);
    if (!w) { dx_set_errno(12); return NULL; }
    w->options = options | (options & FTS_LOGICAL ? FTS_NOCHDIR : 0) | (block ? FTS_BLOCK : 0);
    w->compare = block && compare ? dx_block_copy(compare) : compare;
    w->rfd = -1;
    w->pathlen = PATH_MAX;
    w->parent = new_entry(NULL, "", 0);
    entry *head = NULL, **tail = &head;
    int count = 0;
    for (; w->parent && *paths; paths++) {
        size_t length = strlen(*paths);
        if (!length) { errno = ENOENT; goto fail; }
        entry *e = new_entry(w->parent, *paths, length);
        if (!e) goto fail;
        e->info = classify(w, e, options & FTS_COMFOLLOW);
        if (e->info == FTS_SL && (options & FTS_COMFOLLOWDIR)) {
            struct d_stat link = *e->statp;
            if (classify(w, e, true) == FTS_D) e->info = FTS_D;
            else *e->statp = link, e->ino = link.st_ino, e->dev = link.st_dev, e->nlink = link.st_nlink;
        }
        if (e->info == FTS_DOT) e->info = FTS_D;
        /* the last component, without the trailing slashes */
        char *slash = e->name + length;
        while (slash > e->name + 1 && slash[-1] == '/') *--slash = 0;
        char *base = strrchr(e->name, '/');
        if (base && base[1]) memmove(e->name, base + 1, strlen(base + 1) + 1);
        e->namelen = (uint16_t)strlen(e->name);
        *tail = e;
        tail = &e->link;
        count++;
    }
    if (!w->parent) goto fail;
    head = sorted(w, head, count);
    /* a first entry to step from */
    if (!(w->cur = new_entry(w->parent, "", 0))) goto fail;
    w->cur->info = FTS_INIT;
    w->cur->link = head;
    return w;
fail:
    dx_set_errno(dx_errno_to_darwin(errno));
    free_list(head);
    free_entry(w->parent);
    if (block && w->compare) dx_block_release(w->compare);
    free(w);
    return NULL;
}
static walk *d_fts_open(char *const *paths, int options, comparison compare) { return open_walk(paths, options, (void *)compare, false); }
DX_EXPORT("_fts_open$INODE64", d_fts_open);
DX_FN(fts_open);
static walk *d_fts_open_b(char *const *paths, int options, void *compare) { return open_walk(paths, options, compare, true); }
DX_EXPORT("_fts_open_b$INODE64", d_fts_open_b);
DX_FN(fts_open_b);

/* The next entry stays valid until the call after the one that returned
 * it; a directory's until it has been returned a second time, after its
 * contents. */
static entry *visit(walk *w, entry *e) {
    w->cur = e;
    w->path = e->path;
    if (e->level == FTS_ROOTLEVEL) w->dev = e->dev;
    return e;
}
static entry *d_fts_read(walk *w) {
    entry *e = w->cur;
    if (!e || (w->options & FTS_STOP)) return NULL;
    int instruction = e->instr;
    e->instr = FTS_NOINSTR;
    if (instruction == FTS_AGAIN) {
        e->info = classify(w, e, false);
        return e;
    }
    if (instruction == FTS_FOLLOW && (e->info == FTS_SL || e->info == FTS_SLNONE)) {
        e->info = classify(w, e, true);
        return e;
    }
    if (e->info == FTS_D) {
        if (instruction == FTS_SKIP || ((w->options & FTS_XDEV) && e->dev != w->dev)) {
            free_list(w->child);
            w->child = NULL;
            e->info = FTS_DP;
            return e;
        }
        if (w->child && (w->options & FTS_NAMEONLY)) {
            free_list(w->child);
            w->child = NULL;
        }
        w->options &= ~FTS_NAMEONLY;
        entry *inside = w->child ? w->child : read_directory(w, e, false);
        w->child = NULL;
        if (inside) {
            e = inside;
            goto arrived;
        }
        if (e->info == FTS_D) e->info = FTS_DP;
        return e;
    }
    /* on to the next one here, or back to the directory all these are in */
    for (;;) {
        entry *following = e->link, *up = e->parent;
        free_entry(e);
        if (!following && up->level == FTS_ROOTPARENTLEVEL) {
            free_entry(up);
            w->parent = w->cur = NULL;
            dx_set_errno(0);
            return NULL;
        }
        if (!following) {
            up->info = up->error ? FTS_ERR : FTS_DP;
            return visit(w, up);
        }
        e = following;
    arrived:
        if (e->instr != FTS_SKIP) break; /* fts_set on what fts_children gave */
    }
    if (e->instr == FTS_FOLLOW) {
        e->info = classify(w, e, true);
        e->instr = FTS_NOINSTR;
    }
    return visit(w, e);
}
DX_EXPORT("_fts_read$INODE64", d_fts_read);
DX_FN(fts_read);

static entry *d_fts_children(walk *w, int options) {
    if (options && options != FTS_NAMEONLY) { dx_set_errno(22); return NULL; }
    dx_set_errno(0);
    entry *e = w->cur;
    if (!e || (w->options & FTS_STOP)) return NULL;
    if (e->info == FTS_INIT) return e->link;
    if (e->info != FTS_D) return NULL;
    free_list(w->child);
    w->options = (w->options & ~FTS_NAMEONLY) | options;
    w->child = read_directory(w, e, options);
    if (e->info == FTS_DNR) {
        dx_set_errno(e->error);
        e->info = FTS_D; /* fts_read finds out for itself */
        e->error = 0;
    }
    return w->child;
}
DX_EXPORT("_fts_children$INODE64", d_fts_children);
DX_FN(fts_children);

static int d_fts_set(walk *w, entry *e, int instruction) {
    (void)w;
    if (instruction < 0 || instruction > FTS_SKIP) { dx_set_errno(22); return 1; }
    e->instr = (uint16_t)instruction;
    return 0;
}
DX_EXPORT("_fts_set$INODE64", d_fts_set);
DX_FN(fts_set);

static int d_fts_close(walk *w) {
    for (entry *e = w->cur; e;) {
        entry *up = e->parent;
        free_list(e);
        e = up;
    }
    if (!w->cur) free_entry(w->parent);
    free_list(w->child);
    if ((w->options & FTS_BLOCK) && w->compare) dx_block_release(w->compare);
    free(w);
    return 0;
}
DX_EXPORT("_fts_close$INODE64", d_fts_close);
DX_FN(fts_close);
