/* copyfile(3), clonefile(2), setattrlist(2), getfsstat(2) and glob(3) with
 * Darwin's flag values and layouts.
 *
 * Clones use the host's FICLONE and so succeed only where the file system
 * shares extents (Btrfs, XFS); elsewhere they fail with ENOTSUP, as they do
 * on a Mac volume that is not APFS, and COPYFILE_CLONE falls back to a copy.
 * Access control lists do not exist here, so COPYFILE_ACL copies nothing. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <fts.h>
#include <glob.h>
#include <limits.h>
#include <linux/fs.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/xattr.h>
#include <unistd.h>

#include "darwin_abi.h"
#include "dx.h"

static int fail(int host_errno) {
    dx_set_errno(dx_errno_to_darwin(host_errno));
    return -1;
}

/* ---- copyfile ------------------------------------------------------------- */

enum {
    COPY_STAT = 1 << 1, COPY_XATTR = 1 << 2, COPY_DATA = 1 << 3,
    COPY_RECURSIVE = 1 << 15, COPY_CHECK = 1 << 16, COPY_EXCL = 1 << 17,
    COPY_NOFOLLOW_SRC = 1 << 18, COPY_NOFOLLOW_DST = 1 << 19, COPY_MOVE = 1 << 20,
    COPY_UNLINK = 1 << 21, COPY_PACK = 1 << 22, COPY_UNPACK = 1 << 23,
    COPY_CLONE = 1 << 24, COPY_CLONE_FORCE = 1 << 25,
    COPY_ANYTHING = COPY_STAT | COPY_XATTR | COPY_DATA,
};
enum { STATE_SRC_FD = 1, STATE_SRC_NAME, STATE_DST_FD, STATE_DST_NAME, STATE_QUARANTINE,
       STATE_STATUS_CB, STATE_STATUS_CTX, STATE_COPIED, STATE_XATTR_NAME, STATE_WAS_CLONED,
       STATE_SRC_BSIZE, STATE_DST_BSIZE, STATE_BSIZE };
/* Callback: what, stage and the answer. */
enum { WHAT_ERROR, WHAT_FILE, WHAT_DIR, WHAT_DIR_CLEANUP, WHAT_DATA, WHAT_XATTR };
enum { STAGE_START = 1, STAGE_FINISH, STAGE_ERR, STAGE_PROGRESS };
enum { ANSWER_CONTINUE, ANSWER_SKIP, ANSWER_QUIT };

struct copy_state;
typedef int (*copy_callback)(int what, int stage, struct copy_state *, const char *src,
                             const char *dst, void *context);
struct copy_state {
    int src_fd, dst_fd;
    char *src_name, *dst_name, *xattr_name;
    copy_callback callback;
    void *context;
    off_t copied;
    uint32_t block, src_block, dst_block;
    bool was_cloned;
};

static struct copy_state *d_copyfile_state_alloc(void) {
    struct copy_state *s = calloc(1, sizeof *s);
    if (!s) {
        fail(ENOMEM);
        return NULL;
    }
    s->src_fd = s->dst_fd = -2;
    return s;
}
DX_FN(copyfile_state_alloc);

static int d_copyfile_state_free(struct copy_state *s) {
    if (!s) return 0;
    free(s->src_name);
    free(s->dst_name);
    free(s->xattr_name);
    free(s);
    return 0;
}
DX_FN(copyfile_state_free);

static int d_copyfile_state_get(struct copy_state *s, uint32_t what, void *out) {
    if (!s || !out) return fail(EFAULT);
    switch (what) {
    case STATE_SRC_FD: *(int *)out = s->src_fd; return 0;
    case STATE_DST_FD: *(int *)out = s->dst_fd; return 0;
    case STATE_SRC_NAME: *(char **)out = s->src_name; return 0;
    case STATE_DST_NAME: *(char **)out = s->dst_name; return 0;
    case STATE_XATTR_NAME: *(char **)out = s->xattr_name; return 0;
    case STATE_STATUS_CB: *(copy_callback *)out = s->callback; return 0;
    case STATE_STATUS_CTX: *(void **)out = s->context; return 0;
    case STATE_COPIED: *(off_t *)out = s->copied; return 0;
    case STATE_WAS_CLONED: *(bool *)out = s->was_cloned; return 0;
    case STATE_BSIZE: *(uint32_t *)out = s->block; return 0;
    case STATE_SRC_BSIZE: *(uint32_t *)out = s->src_block; return 0;
    case STATE_DST_BSIZE: *(uint32_t *)out = s->dst_block; return 0;
    default: return fail(EINVAL);
    }
}
DX_FN(copyfile_state_get);

static int set_name(char **slot, const char *name) {
    char *copy = name ? strdup(name) : NULL;
    if (name && !copy) return fail(ENOMEM);
    free(*slot);
    *slot = copy;
    return 0;
}

static int d_copyfile_state_set(struct copy_state *s, uint32_t what, const void *value) {
    if (!s) return fail(EFAULT);
    /* The callback and its context are passed themselves, not by address. */
    if (what == STATE_STATUS_CB) { s->callback = (copy_callback)value; return 0; }
    if (what == STATE_STATUS_CTX) { s->context = (void *)value; return 0; }
    if (!value) return fail(EFAULT);
    switch (what) {
    case STATE_SRC_FD: s->src_fd = *(const int *)value; return 0;
    case STATE_DST_FD: s->dst_fd = *(const int *)value; return 0;
    case STATE_SRC_NAME: return set_name(&s->src_name, value);
    case STATE_DST_NAME: return set_name(&s->dst_name, value);
    case STATE_BSIZE: s->block = *(const uint32_t *)value; return 0;
    case STATE_SRC_BSIZE: s->src_block = *(const uint32_t *)value; return 0;
    case STATE_DST_BSIZE: s->dst_block = *(const uint32_t *)value; return 0;
    default: return fail(EINVAL);
    }
}
DX_FN(copyfile_state_set);

static int tell(struct copy_state *s, int what, int stage) {
    return s->callback ? s->callback(what, stage, s, s->src_name, s->dst_name, s->context)
                       : ANSWER_CONTINUE;
}

static int copy_data(struct copy_state *s, int from, int to) {
    size_t block = s->block ? s->block : 1 << 20;
    char *buffer = malloc(block);
    if (!buffer) return fail(ENOMEM);
    int result = 0;
    s->copied = 0;
    for (;;) {
        ssize_t n = read(from, buffer, block);
        if (n < 0 && errno == EINTR) continue;
        if (n == 0) break;
        for (ssize_t done = 0; n > 0 && done < n;) {
            ssize_t w = write(to, buffer + done, (size_t)(n - done));
            if (w < 0 && errno == EINTR) continue;
            if (w < 0) n = -1;
            else done += w;
        }
        if (n < 0) {
            result = fail(errno);
            int answer = tell(s, WHAT_DATA, STAGE_ERR);
            if (s->callback && answer != ANSWER_QUIT) result = 0;
            break;
        }
        s->copied += n;
        if (tell(s, WHAT_DATA, STAGE_PROGRESS) == ANSWER_QUIT) {
            result = fail(ECANCELED);
            break;
        }
    }
    free(buffer);
    if (!result && ftruncate(to, lseek(to, 0, SEEK_CUR)) < 0 && errno != EINVAL) result = fail(errno);
    return result;
}

static int copy_xattrs(struct copy_state *s, int from, int to) {
    ssize_t size = flistxattr(from, NULL, 0);
    if (size < 0) return errno == EOPNOTSUPP ? 0 : fail(errno);
    if (!size) return 0;
    char *names = malloc((size_t)size), *value = NULL;
    size_t capacity = 0;
    int result = names ? 0 : fail(ENOMEM);
    if (names && (size = flistxattr(from, names, (size_t)size)) < 0) result = fail(errno);
    for (const char *name = names; !result && name < names + size; name += strlen(name) + 1) {
        if (strncmp(name, "user.", 5)) continue;
        if (set_name(&s->xattr_name, name + 5)) { result = -1; break; }
        int answer = tell(s, WHAT_XATTR, STAGE_START);
        if (answer == ANSWER_SKIP) continue;
        if (answer == ANSWER_QUIT) { result = fail(ECANCELED); break; }
        ssize_t n = fgetxattr(from, name, NULL, 0);
        if (n > (ssize_t)capacity) {
            char *grown = realloc(value, (size_t)n);
            if (!grown) { result = fail(ENOMEM); break; }
            value = grown;
            capacity = (size_t)n;
        }
        if (n >= 0) n = fgetxattr(from, name, value, capacity);
        if (n < 0 || fsetxattr(to, name, value, (size_t)n, 0) < 0) {
            if (errno == EOPNOTSUPP) break;
            result = fail(errno);
            if (s->callback && tell(s, WHAT_XATTR, STAGE_ERR) != ANSWER_QUIT) result = 0;
            continue;
        }
        if (tell(s, WHAT_XATTR, STAGE_FINISH) == ANSWER_QUIT) result = fail(ECANCELED);
    }
    free(names);
    free(value);
    set_name(&s->xattr_name, NULL);
    return result;
}

static int copy_stat(const struct stat *st, int to) {
    /* Like a copy by anyone but root, keep going when the owner cannot change. */
    if (fchown(to, st->st_uid, st->st_gid) < 0 && errno != EPERM) return fail(errno);
    if (fchmod(to, st->st_mode & 07777) < 0) return fail(errno);
    struct timespec times[2] = {st->st_atim, st->st_mtim};
    return futimens(to, times) < 0 ? fail(errno) : 0;
}

static bool same_file(const struct stat *a, const struct stat *b) {
    return a->st_dev == b->st_dev && a->st_ino == b->st_ino;
}

static int copy_open_files(struct copy_state *s, int from, int to, uint32_t flags) {
    struct stat st, target;
    if (fstat(from, &st) < 0 || fstat(to, &target) < 0) return fail(errno);
    if (same_file(&st, &target)) return fail(EINVAL); /* truncating it would lose the data */
    if ((flags & COPY_XATTR) && copy_xattrs(s, from, to)) return -1;
    if ((flags & COPY_DATA) && S_ISREG(st.st_mode) && copy_data(s, from, to)) return -1;
    return flags & COPY_STAT ? copy_stat(&st, to) : 0;
}

static int d_fcopyfile(int from, int to, struct copy_state *state, uint32_t flags) {
    if (flags & (COPY_PACK | COPY_UNPACK | COPY_CLONE_FORCE)) return fail(EOPNOTSUPP);
    struct copy_state local = {.src_fd = from, .dst_fd = to}, *s = state ? state : &local;
    if (flags & COPY_CHECK) return (int)(flags & COPY_XATTR) && flistxattr(from, NULL, 0) > 0 ? COPY_XATTR : 0;
    s->src_fd = from;
    s->dst_fd = to;
    int result = copy_open_files(s, from, to, flags);
    free(local.xattr_name);
    return result;
}
DX_FN(fcopyfile);

static int copy_link(const char *from, const char *to, uint32_t flags) {
    char target[PATH_MAX];
    ssize_t n = readlink(from, target, sizeof target - 1);
    if (n < 0) return fail(errno);
    target[n] = 0;
    if ((flags & COPY_UNLINK) && unlink(to) < 0 && errno != ENOENT) return fail(errno);
    if (symlink(target, to) < 0) return fail(errno);
    struct stat st;
    if ((flags & COPY_STAT) && lstat(from, &st) == 0) {
        struct timespec times[2] = {st.st_atim, st.st_mtim};
        utimensat(AT_FDCWD, to, times, AT_SYMLINK_NOFOLLOW);
    }
    return 0;
}

static int clone_file(int from, int todir, const char *to, const struct stat *st, bool owner) {
    int fd = openat(todir, to, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, st->st_mode & 07777);
    if (fd < 0) return fail(errno);
    int e = ioctl(fd, FICLONE, from) < 0 ? errno : 0;
    if (!e) {
        struct copy_state s = {0};
        copy_xattrs(&s, from, fd);
        free(s.xattr_name);
        if (owner && fchown(fd, st->st_uid, st->st_gid) < 0 && errno != EPERM) e = errno;
        fchmod(fd, st->st_mode & 07777);
        struct timespec times[2] = {st->st_atim, st->st_mtim};
        futimens(fd, times);
    }
    close(fd);
    if (!e) return 0;
    unlinkat(todir, to, 0);
    return fail(e == EINVAL || e == ENOTTY || e == EOPNOTSUPP ? EOPNOTSUPP : e);
}

static int copy_one(struct copy_state *s, const char *from, const char *to, uint32_t flags) {
    struct stat st, existing;
    if ((flags & COPY_NOFOLLOW_SRC ? lstat : stat)(from, &st) < 0) return fail(errno);
    if ((flags & COPY_NOFOLLOW_DST ? lstat : stat)(to, &existing) == 0 && same_file(&st, &existing))
        return fail(EINVAL);
    if (S_ISLNK(st.st_mode)) return copy_link(from, to, flags);
    if (!S_ISREG(st.st_mode) && !S_ISDIR(st.st_mode)) return fail(EOPNOTSUPP);
    if ((flags & COPY_UNLINK) && !S_ISDIR(st.st_mode) && unlink(to) < 0 && errno != ENOENT)
        return fail(errno);

    int in = open(from, O_RDONLY | O_CLOEXEC | (S_ISDIR(st.st_mode) ? O_DIRECTORY : 0));
    if (in < 0) return fail(errno);
    s->was_cloned = false;
    if ((flags & (COPY_CLONE | COPY_CLONE_FORCE)) && S_ISREG(st.st_mode)) {
        int cloned = clone_file(in, AT_FDCWD, to, &st, true);
        if (!cloned || (flags & COPY_CLONE_FORCE)) {
            s->was_cloned = !cloned;
            close(in);
            return cloned;
        }
    }
    int out;
    if (S_ISDIR(st.st_mode)) {
        if (mkdir(to, (st.st_mode & 0777) | 0700) < 0 && (errno != EEXIST || (flags & COPY_EXCL))) {
            fail(errno);
            close(in);
            return -1;
        }
        out = open(to, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    } else {
        /* Without COPY_DATA the destination keeps its contents. */
        out = open(to, O_WRONLY | O_CREAT | O_CLOEXEC | (flags & COPY_DATA ? O_TRUNC : 0) |
                           (flags & COPY_EXCL ? O_EXCL : 0) | (flags & COPY_NOFOLLOW_DST ? O_NOFOLLOW : 0),
                   (st.st_mode & 0666) | 0200);
    }
    if (out < 0) {
        fail(errno);
        close(in);
        return -1;
    }
    s->src_fd = in;
    s->dst_fd = out;
    int result = copy_open_files(s, in, out, flags);
    s->src_fd = s->dst_fd = -2;
    close(in);
    if (close(out) < 0 && !result) result = fail(errno);
    return result;
}

static int copy_tree(struct copy_state *s, const char *from, const char *to, uint32_t flags) {
    char *roots[] = {(char *)from, NULL};
    FTS *walk = fts_open(roots, FTS_NOCHDIR | (flags & COPY_NOFOLLOW_SRC ? FTS_PHYSICAL : FTS_PHYSICAL | FTS_COMFOLLOW), NULL);
    if (!walk) return fail(errno);
    size_t base = strlen(from);
    int result = 0;
    for (FTSENT *entry; !result && (errno = 0, entry = fts_read(walk));) {
        char dst[PATH_MAX];
        if (snprintf(dst, sizeof dst, "%s%s", to, entry->fts_path + base) >= (int)sizeof dst) {
            result = fail(ENAMETOOLONG);
            break;
        }
        if (set_name(&s->src_name, entry->fts_path) || set_name(&s->dst_name, dst)) { result = -1; break; }
        int what = entry->fts_info == FTS_D ? WHAT_DIR : entry->fts_info == FTS_DP ? WHAT_DIR_CLEANUP : WHAT_FILE;
        if (entry->fts_info == FTS_ERR || entry->fts_info == FTS_DNR || entry->fts_info == FTS_NS) {
            result = fail(entry->fts_errno);
            if (s->callback && tell(s, WHAT_ERROR, STAGE_ERR) != ANSWER_QUIT) result = 0;
            continue;
        }
        int answer = tell(s, what, STAGE_START);
        if (answer == ANSWER_QUIT) { result = fail(ECANCELED); break; }
        if (answer == ANSWER_SKIP) {
            if (what == WHAT_DIR) fts_set(walk, entry, FTS_SKIP);
            continue;
        }
        if (what == WHAT_DIR_CLEANUP) {
            /* Times and mode last: filling a directory changes them. */
            int fd = flags & COPY_STAT ? open(dst, O_RDONLY | O_DIRECTORY | O_CLOEXEC) : -1;
            if (fd >= 0) {
                result = copy_stat(entry->fts_statp, fd);
                close(fd);
            }
        } else {
            uint32_t one = flags | COPY_NOFOLLOW_SRC;
            if (entry->fts_level == 0 && !(flags & COPY_NOFOLLOW_SRC)) one &= ~(uint32_t)COPY_NOFOLLOW_SRC;
            result = copy_one(s, entry->fts_path, dst, what == WHAT_DIR ? one & ~(uint32_t)COPY_STAT : one);
        }
        answer = tell(s, what, result ? STAGE_ERR : STAGE_FINISH);
        if (answer == ANSWER_QUIT) result = result ? result : fail(ECANCELED);
        else if (result && s->callback) result = 0;
    }
    if (!result && errno) result = fail(errno);
    fts_close(walk);
    return result;
}

static int d_copyfile(const char *from, const char *to, struct copy_state *state, uint32_t flags) {
    if (!from || (!to && !(flags & COPY_CHECK))) return fail(EINVAL);
    if (flags & (COPY_PACK | COPY_UNPACK)) return fail(EOPNOTSUPP); /* AppleDouble */
    if (flags & (COPY_CLONE | COPY_CLONE_FORCE)) flags |= COPY_ANYTHING | COPY_EXCL | COPY_NOFOLLOW_SRC;
    char a[PATH_MAX], b[PATH_MAX];
    from = dx_path(from, a, sizeof a);
    if (flags & COPY_CHECK) {
        ssize_t n = flags & COPY_NOFOLLOW_SRC ? llistxattr(from, NULL, 0) : listxattr(from, NULL, 0);
        return (flags & COPY_XATTR) && n > 0 ? COPY_XATTR : 0;
    }
    to = dx_path(to, b, sizeof b);
    struct copy_state local = {.src_fd = -2, .dst_fd = -2}, *s = state ? state : &local;
    if (set_name(&s->src_name, from) || set_name(&s->dst_name, to)) return -1;
    struct stat st;
    int result;
    if (flags & COPY_RECURSIVE && stat(from, &st) == 0 && S_ISDIR(st.st_mode))
        result = copy_tree(s, from, to, flags);
    else
        result = copy_one(s, from, to, flags);
    if (!result && (flags & COPY_MOVE) && remove(from) < 0) result = fail(errno);
    if (!state) {
        free(local.src_name);
        free(local.dst_name);
        free(local.xattr_name);
    }
    return result;
}
DX_FN(copyfile);

/* ---- clonefile ------------------------------------------------------------ */

enum { CLONE_NOFOLLOW = 1, CLONE_NOOWNERCOPY = 2 };

static int d_fclonefileat(int from, int todir, const char *to, uint32_t flags) {
    if (!to) return fail(EFAULT);
    struct stat st;
    if (fstat(from, &st) < 0) return fail(errno);
    if (!S_ISREG(st.st_mode)) return fail(EINVAL);
    char b[PATH_MAX];
    return clone_file(from, dx_at_fd(todir), dx_path(to, b, sizeof b), &st, !(flags & CLONE_NOOWNERCOPY));
}
DX_FN(fclonefileat);

static int d_clonefileat(int fromdir, const char *from, int todir, const char *to, uint32_t flags) {
    if (!from || !to) return fail(EFAULT);
    char a[PATH_MAX], b[PATH_MAX];
    int fd = openat(dx_at_fd(fromdir), dx_path(from, a, sizeof a),
                    O_RDONLY | O_CLOEXEC | (flags & CLONE_NOFOLLOW ? O_NOFOLLOW : 0));
    struct stat st;
    if (fd < 0 || fstat(fd, &st) < 0) {
        int e = errno;
        if (fd >= 0) close(fd);
        return fail(e == ELOOP ? EOPNOTSUPP : e);
    }
    int result = S_ISREG(st.st_mode)
        ? clone_file(fd, dx_at_fd(todir), dx_path(to, b, sizeof b), &st, !(flags & CLONE_NOOWNERCOPY))
        : fail(EOPNOTSUPP);
    close(fd);
    return result;
}
DX_FN(clonefileat);

static int d_clonefile(const char *from, const char *to, uint32_t flags) {
    return d_clonefileat(D_AT_FDCWD, from, D_AT_FDCWD, to, flags);
}
DX_FN(clonefile);

/* ---- setattrlist ---------------------------------------------------------- */

struct d_attrlist {
    uint16_t bitmapcount, reserved;
    uint32_t common, volume, directory, file, fork;
};
enum {
    ATTR_SCRIPT = 0x100, ATTR_CRTIME = 0x200, ATTR_MODTIME = 0x400, ATTR_CHGTIME = 0x800,
    ATTR_ACCTIME = 0x1000, ATTR_BKUPTIME = 0x2000, ATTR_FNDRINFO = 0x4000, ATTR_OWNERID = 0x8000,
    ATTR_GRPID = 0x10000, ATTR_ACCESSMASK = 0x20000, ATTR_FLAGS = 0x40000,
    ATTR_SETTABLE = 0x7ff00,
};

/* `path` is used when fd is negative. */
static int set_attributes(int fd, const char *path, const struct d_attrlist *list, const void *buffer,
                          size_t size, uint32_t options) {
    if (!list || !buffer) return fail(EFAULT);
    if (list->bitmapcount != 5 || (list->common & ~ATTR_SETTABLE) || list->volume || list->directory ||
        list->file || list->fork)
        return fail(EINVAL);
    int nofollow = options & 1 ? AT_SYMLINK_NOFOLLOW : 0; /* FSOPT_NOFOLLOW */
    const uint8_t *p = buffer, *end = p + size;
    struct timespec times[2] = {{0, UTIME_OMIT}, {0, UTIME_OMIT}};
    uid_t uid = -1;
    gid_t gid = -1;
    uint32_t mode = 0;
    bool unsupported = false;
    /* Values follow each other in bit order. */
    for (uint32_t bit = ATTR_SCRIPT; bit <= ATTR_FLAGS; bit <<= 1) {
        if (!(list->common & bit)) continue;
        size_t n = bit >= ATTR_CRTIME && bit <= ATTR_BKUPTIME ? sizeof(struct timespec)
                 : bit == ATTR_FNDRINFO ? 32 : 4;
        if ((size_t)(end - p) < n) return fail(EINVAL);
        switch (bit) {
        case ATTR_MODTIME: memcpy(&times[1], p, n); break;
        case ATTR_ACCTIME: memcpy(&times[0], p, n); break;
        case ATTR_OWNERID: memcpy(&uid, p, n); break;
        case ATTR_GRPID: memcpy(&gid, p, n); break;
        case ATTR_ACCESSMASK: memcpy(&mode, p, n); break;
        case ATTR_CHGTIME: break; /* the kernel keeps it */
        default: unsupported = true; /* no birth time, backup time, Finder info or flags to set */
        }
        p += n;
    }
    if (list->common & (ATTR_OWNERID | ATTR_GRPID) &&
        (fd >= 0 ? fchown(fd, uid, gid) : fchownat(AT_FDCWD, path, uid, gid, nofollow)) < 0)
        return fail(errno);
    if (list->common & ATTR_ACCESSMASK &&
        (fd >= 0 ? fchmod(fd, mode & 07777) : fchmodat(AT_FDCWD, path, mode & 07777, nofollow)) < 0)
        return fail(errno);
    if (list->common & (ATTR_MODTIME | ATTR_ACCTIME) &&
        (fd >= 0 ? futimens(fd, times) : utimensat(AT_FDCWD, path, times, nofollow)) < 0)
        return fail(errno);
    if (fd < 0 && access(path, F_OK) < 0 && !nofollow) return fail(errno);
    return unsupported ? fail(EINVAL) : 0;
}

static int d_setattrlist(const char *path, const struct d_attrlist *list, const void *buffer,
                         size_t size, uint32_t options) {
    char mapped[PATH_MAX];
    if (!path) return fail(EFAULT);
    return set_attributes(-1, dx_path(path, mapped, sizeof mapped), list, buffer, size, options);
}
DX_FN(setattrlist);

static int d_fsetattrlist(int fd, const struct d_attrlist *list, const void *buffer, size_t size,
                          uint32_t options) {
    return fd < 0 ? fail(EBADF) : set_attributes(fd, NULL, list, buffer, size, options);
}
DX_FN(fsetattrlist);

/* ---- getfsstat ------------------------------------------------------------- */

struct mount_list {
    struct d_statfs *out;
    int capacity, count;
};
static int add_mount(const char *path, int hidden, int local, void *context) {
    struct mount_list *list = context;
    struct statfs st;
    if (hidden || statfs(path, &st) < 0) return 1;
    if (list->out) {
        if (list->count == list->capacity) return 0;
        dx_statfs_from_host(&st, path, &list->out[list->count]);
        if (local) list->out[list->count].f_flags |= 0x1000; /* MNT_LOCAL */
    }
    list->count++;
    return 1;
}

static int d_getfsstat(struct d_statfs *out, int size, int flags) {
    (void)flags; /* MNT_WAIT, MNT_NOWAIT: the numbers are always fresh */
    struct mount_list list = {out, size < 0 ? 0 : size / (int)sizeof *out, 0};
    return dx_visit_directory_mounts(add_mount, &list) < 0 ? fail(EIO) : list.count;
}
DX_EXPORT("_getfsstat$INODE64", d_getfsstat);
DX_EXPORT("_getfsstat64", d_getfsstat);

static int d_getmntinfo(struct d_statfs **out, int flags) {
    static __thread struct d_statfs *mounts; /* the caller must not free it */
    int count = d_getfsstat(NULL, 0, flags);
    if (count <= 0) return 0;
    struct d_statfs *grown = realloc(mounts, (size_t)count * sizeof *mounts);
    if (!grown) { fail(ENOMEM); return 0; }
    mounts = *out = grown;
    return d_getfsstat(mounts, count * (int)sizeof *mounts, flags);
}
DX_EXPORT("_getmntinfo$INODE64", d_getmntinfo);
DX_EXPORT("_getmntinfo64", d_getmntinfo);

/* ---- glob ------------------------------------------------------------------ */

struct d_glob {
    size_t gl_pathc;
    int gl_matchc;
    size_t gl_offs;
    int gl_flags;
    char **gl_pathv;
    int (*gl_errfunc)(const char *, int);
    void *gl_directory[5]; /* GLOB_ALTDIRFUNC */
};
enum {
    D_GLOB_APPEND = 0x1, D_GLOB_DOOFFS = 0x2, D_GLOB_ERR = 0x4, D_GLOB_MARK = 0x8, D_GLOB_NOCHECK = 0x10,
    D_GLOB_NOSORT = 0x20, D_GLOB_ALTDIRFUNC = 0x40, D_GLOB_BRACE = 0x80, D_GLOB_MAGCHAR = 0x100,
    D_GLOB_NOMAGIC = 0x200, D_GLOB_TILDE = 0x800, D_GLOB_LIMIT = 0x1000, D_GLOB_NOESCAPE = 0x2000,
    D_GLOB_NOSPACE = -1, D_GLOB_ABORTED = -2, D_GLOB_NOMATCH = -3, D_GLOB_NOSYS = -4,
};

static __thread int (*glob_error)(const char *, int);
static int glob_error_from_host(const char *path, int e) {
    return glob_error(path, dx_errno_to_darwin(e));
}

static int d_glob(const char *pattern, int flags, int (*errfunc)(const char *, int), struct d_glob *g) {
    static const struct { int darwin, host; } map[] = {
        {D_GLOB_ERR, GLOB_ERR}, {D_GLOB_MARK, GLOB_MARK}, {D_GLOB_NOCHECK, GLOB_NOCHECK},
        {D_GLOB_NOSORT, GLOB_NOSORT}, {D_GLOB_BRACE, GLOB_BRACE}, {D_GLOB_NOMAGIC, GLOB_NOMAGIC},
        {D_GLOB_TILDE, GLOB_TILDE}, {D_GLOB_NOESCAPE, GLOB_NOESCAPE},
    };
    if (!(flags & D_GLOB_APPEND)) {
        g->gl_pathc = 0;
        g->gl_pathv = NULL;
        if (!(flags & D_GLOB_DOOFFS)) g->gl_offs = 0;
    }
    g->gl_flags = flags & ~D_GLOB_MAGCHAR;
    g->gl_errfunc = errfunc;
    g->gl_matchc = 0;
    if (strpbrk(pattern, "*?[")) g->gl_flags |= D_GLOB_MAGCHAR;
    if (flags & D_GLOB_ALTDIRFUNC) return D_GLOB_NOSYS;
    int host_flags = 0;
    for (size_t i = 0; i < sizeof map / sizeof *map; i++)
        if (flags & map[i].darwin) host_flags |= map[i].host;

    glob_t found = {0};
    glob_error = errfunc;
    int r = glob(pattern, host_flags, errfunc ? glob_error_from_host : NULL, &found);
    size_t added = r ? 0 : found.gl_pathc, offset = g->gl_offs;
    if (r == 0 || r == GLOB_NOMATCH) {
        size_t total = offset + g->gl_pathc + added + 1;
        char **paths = realloc(g->gl_pathv, total * sizeof *paths);
        if (!paths) r = GLOB_NOSPACE;
        else {
            if (!g->gl_pathv) memset(paths, 0, (offset + 1) * sizeof *paths);
            g->gl_pathv = paths;
            for (size_t i = 0; i < added; i++) {
                char *copy = strdup(found.gl_pathv[i]);
                if (!copy) { r = GLOB_NOSPACE; break; }
                struct stat st;
                paths[offset + g->gl_pathc++] = copy;
                if (lstat(copy, &st) == 0) g->gl_matchc++;
            }
            paths[offset + g->gl_pathc] = NULL;
        }
    }
    globfree(&found);
    return r == 0 ? 0 : r == GLOB_NOMATCH ? D_GLOB_NOMATCH : r == GLOB_ABORTED ? D_GLOB_ABORTED : D_GLOB_NOSPACE;
}
DX_EXPORT("_glob", d_glob);
DX_EXPORT("_glob$INODE64", d_glob);

static void d_globfree(struct d_glob *g) {
    if (!g->gl_pathv) return;
    for (size_t i = 0; i < g->gl_pathc; i++) free(g->gl_pathv[g->gl_offs + i]);
    free(g->gl_pathv);
    g->gl_pathv = NULL;
    g->gl_pathc = 0;
}
DX_FN(globfree);
