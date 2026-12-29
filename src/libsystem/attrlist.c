/* getattrlist(2) and getattrlistbulk(2): several attributes of a file, of a
 * volume, or of everything in a directory in one call.
 *
 * A reply is a length, the values in the order of their bits, and then the
 * strings those values refer to. What no file system here keeps (when a file
 * was added to its folder, document identifiers, generation counts) is left
 * out of the set of attributes returned, or EINVAL when the caller did not
 * ask for that set, as on a Mac volume without them. */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/syscall.h>
#include <sys/sysmacros.h>
#include <sys/xattr.h>
#include <unistd.h>

#include "darwin_abi.h"
#include "dx.h"

struct attributes { uint32_t common, volume, directory, file, fork; };
struct d_attrlist {
    uint16_t bitmapcount, reserved;
    struct attributes set;
};
enum { NOFOLLOW = 1, REPORT_FULLSIZE = 4, PACK_INVALID = 8 };
enum { CMN_NAME = 1, CMN_ERROR = 0x20000000 };
#define CMN_RETURNED 0x80000000u
#define VOL_INFO 0x80000000u
#define VOL_KNOWN 0xf087ffffu
enum { DIR_KNOWN = 0x3f, FILE_KNOWN = 0x37ff };

static int fail(int host_errno) {
    dx_set_errno(dx_errno_to_darwin(host_errno));
    return -1;
}

struct reply {
    uint8_t fixed[1024], *strings;
    size_t used, strings_size;
    struct { size_t at, offset; } refs[8];
    int nrefs;
    struct attributes returned;
    bool wants_set, pack_invalid, incomplete, out_of_memory;
};
static void put(struct reply *r, const void *value, size_t size) {
    if (value) memcpy(r->fixed + r->used, value, size);
    else memset(r->fixed + r->used, 0, size);
    r->used += size;
}
static void put32(struct reply *r, uint32_t v) { put(r, &v, sizeof v); }
static void put64(struct reply *r, uint64_t v) { put(r, &v, sizeof v); }
static void put_string(struct reply *r, const char *s) {
    size_t size = s ? strlen(s) + 1 : 0, room = (size + 3) & ~(size_t)3;
    uint8_t *grown = realloc(r->strings, r->strings_size + room + 1);
    if (!grown) { r->out_of_memory = true; size = room = 0; }
    else {
        r->strings = grown;
        memset(grown + r->strings_size, 0, room);
        if (size) memcpy(grown + r->strings_size, s, size);
    }
    r->refs[r->nrefs].at = r->used;
    r->refs[r->nrefs++].offset = r->strings_size;
    put32(r, 0);
    put32(r, (uint32_t)size);
    r->strings_size += room;
}
/* An attribute nothing here can answer: false when it takes no place. */
static bool absent(struct reply *r, size_t size) {
    r->incomplete = true;
    if (r->pack_invalid) put(r, NULL, size);
    return false;
}
/* The whole reply, in memory the caller frees. */
static uint8_t *finish(struct reply *r, size_t *size) {
    for (int i = 0; i < r->nrefs; i++) {
        int32_t offset = (int32_t)(r->used + r->refs[i].offset - r->refs[i].at);
        memcpy(r->fixed + r->refs[i].at, &offset, sizeof offset);
    }
    if (r->wants_set) memcpy(r->fixed + 4, &r->returned, sizeof r->returned);
    *size = r->used + r->strings_size;
    uint32_t length = (uint32_t)*size;
    memcpy(r->fixed, &length, sizeof length);
    uint8_t *all = r->out_of_memory ? NULL : malloc(*size + 8);
    if (all) {
        memcpy(all, r->fixed, r->used);
        if (r->strings_size) memcpy(all + r->used, r->strings, r->strings_size);
    }
    free(r->strings);
    return all;
}

/* A file held open for its attributes only. */
struct subject {
    int fd;
    char link[32];       /* its name under /proc */
    char path[PATH_MAX]; /* where it is */
    struct statx st;
};
static int look_at(struct subject *s, int fd, const char *shown) {
    s->fd = fd;
    if (statx(fd, "", AT_EMPTY_PATH | AT_NO_AUTOMOUNT, STATX_BASIC_STATS | STATX_BTIME, &s->st) < 0) return -1;
    snprintf(s->link, sizeof s->link, "/proc/self/fd/%d", fd);
    ssize_t n = readlink(s->link, s->path, sizeof s->path - 1);
    s->path[n < 0 ? 0 : n] = 0;
    if (shown && *shown == '/') snprintf(s->path, sizeof s->path, "%s", shown);
    return 0;
}
static const char *name_of(const struct subject *s) {
    const char *slash = strrchr(s->path, '/');
    return !strcmp(s->path, "/") ? "Macintosh HD" : slash ? slash + 1 : s->path;
}
static uint64_t parent_of(const struct subject *s) {
    struct stat up;
    if (S_ISDIR(s->st.stx_mode)) return fstatat(s->fd, "..", &up, 0) ? 0 : up.st_ino;
    char path[PATH_MAX];
    ssize_t n = readlink(s->link, path, sizeof path - 1);
    path[n < 0 ? 0 : n] = 0;
    char *slash = strrchr(path, '/');
    if (!slash) return 0;
    slash[slash == path] = 0;
    return stat(path, &up) ? 0 : up.st_ino;
}
static uint32_t kind_of(mode_t mode) {
    switch (mode & S_IFMT) {
    case S_IFREG: return 1;
    case S_IFDIR: return 2;
    case S_IFBLK: return 3;
    case S_IFCHR: return 4;
    case S_IFLNK: return 5;
    case S_IFSOCK: return 6;
    case S_IFIFO: return 7;
    default: return 0;
    }
}
static void put_time(struct reply *r, struct statx_timestamp t) {
    put(r, &(struct timespec){t.tv_sec, t.tv_nsec}, sizeof(struct timespec));
}
static dev_t device_of(const struct statx *st) { return makedev(st->stx_dev_major, st->stx_dev_minor); }

static bool put_common(struct reply *r, const struct subject *s, uint32_t bit) {
    const struct statx *st = &s->st;
    uint8_t bytes[32] = {0};
    struct statfs fs;
    switch (bit) {
    case 1: put_string(r, name_of(s)); break;
    case 2: put32(r, (uint32_t)device_of(st)); break;
    case 4:
        if (!fstatfs(s->fd, &fs)) memcpy(bytes, &fs.f_fsid, 8);
        put(r, bytes, 8);
        break;
    case 8: put32(r, kind_of(st->stx_mode)); break;
    case 0x10: put32(r, 25); break; /* VT_APFS, as statfs has it */
    case 0x20: case 0x40: put64(r, (uint32_t)st->stx_ino); break; /* a number and a generation */
    case 0x80: put64(r, (uint32_t)parent_of(s)); break;
    case 0x100: put32(r, 0); break; /* the text encoding of its name */
    case 0x200: put_time(r, st->stx_mask & STATX_BTIME ? st->stx_btime : st->stx_ctime); break;
    case 0x400: put_time(r, st->stx_mtime); break;
    case 0x800: put_time(r, st->stx_ctime); break;
    case 0x1000: put_time(r, st->stx_atime); break;
    case 0x2000: put(r, NULL, 16); break; /* never backed up */
    case 0x4000:
        if (getxattr(s->link, "user.com.apple.FinderInfo", bytes, sizeof bytes) < 0) memset(bytes, 0, sizeof bytes);
        put(r, bytes, sizeof bytes);
        break;
    case 0x8000: put32(r, st->stx_uid); break;
    case 0x10000: put32(r, st->stx_gid); break;
    case 0x20000: put32(r, st->stx_mode & 07777); break;
    case 0x40000: put32(r, 0); break;
    case 0x200000:
        put32(r, (uint32_t)((faccessat(AT_FDCWD, s->link, R_OK, AT_EACCESS) ? 0 : R_OK) |
                            (faccessat(AT_FDCWD, s->link, W_OK, AT_EACCESS) ? 0 : W_OK) |
                            (faccessat(AT_FDCWD, s->link, X_OK, AT_EACCESS) ? 0 : X_OK)));
        break;
    case 0x400000: put_string(r, NULL); break; /* no access control list */
    case 0x800000: d_mbr_uid_to_uuid(st->stx_uid, bytes); put(r, bytes, 16); break;
    case 0x1000000: d_mbr_gid_to_uuid(st->stx_gid, bytes); put(r, bytes, 16); break;
    case 0x2000000: put64(r, st->stx_ino); break;
    case 0x4000000: put64(r, parent_of(s)); break;
    case 0x8000000: put_string(r, s->path); break;
    case 0x40000000: put32(r, 0); break; /* no data protection class */
    case 0x10000000: return absent(r, 16);
    case CMN_ERROR: return false;
    default: return absent(r, 4);
    }
    return true;
}

static uint32_t entries_in(const struct subject *s) {
    DIR *d = opendir(s->link);
    uint32_t n = 0;
    if (!d) return 0;
    for (struct dirent *e; (e = readdir(d));) n += strcmp(e->d_name, ".") && strcmp(e->d_name, "..");
    closedir(d);
    return n;
}
static bool put_directory(struct reply *r, const struct subject *s, uint32_t bit) {
    switch (bit) {
    case 1: put32(r, 1); break; /* directories have no hard links */
    case 2: put32(r, entries_in(s)); break;
    case 4: put32(r, s->st.stx_attributes & STATX_ATTR_MOUNT_ROOT ? 1 : 0); break;
    case 8: put64(r, s->st.stx_blocks * 512); break;
    case 0x10: put32(r, s->st.stx_blksize); break;
    case 0x20: put64(r, s->st.stx_size); break;
    }
    return true;
}
static bool put_file(struct reply *r, const struct subject *s, uint32_t bit) {
    ssize_t resource = getxattr(s->link, "user.com.apple.ResourceFork", NULL, 0);
    uint64_t second = resource < 0 ? 0 : (uint64_t)resource, second_blocks = (second + 4095) & ~4095ull;
    switch (bit) {
    case 1: put32(r, s->st.stx_nlink); break;
    case 2: put64(r, s->st.stx_size + second); break;
    case 4: put64(r, s->st.stx_blocks * 512 + second_blocks); break;
    case 8: case 0x10: put32(r, s->st.stx_blksize); break;
    case 0x20: put32(r, (uint32_t)makedev(s->st.stx_rdev_major, s->st.stx_rdev_minor)); break;
    case 0x40: put32(r, 0); break;
    case 0x80: return absent(r, 4);
    case 0x100: return absent(r, 8);
    case 0x200: put64(r, s->st.stx_size); break;
    case 0x400: put64(r, s->st.stx_blocks * 512); break;
    case 0x1000: put64(r, second); break;
    case 0x2000: put64(r, second_blocks); break;
    }
    return true;
}

static bool put_volume(struct reply *r, const struct subject *s, const struct statfs *h, uint32_t bit) {
    struct d_statfs d;
    dx_statfs_from_host(h, s->path, &d);
    uint64_t block = h->f_frsize ? (uint64_t)h->f_frsize : (uint64_t)h->f_bsize;
    bool shares = h->f_type == 0x9123683e || h->f_type == 0x58465342; /* Btrfs, XFS */
    bool folds = h->f_type == 0x4d44 || h->f_type == 0x2011bab0;      /* FAT, exFAT */
    switch (bit) {
    case 1: put32(r, d.f_type); break;
    case 2: put32(r, 0x4244); break;
    case 4: put64(r, h->f_blocks * block); break;
    case 8: put64(r, h->f_bfree * block); break;
    case 0x10: put64(r, h->f_bavail * block); break;
    case 0x20: case 0x40: put64(r, block); break;
    case 0x80: put32(r, (uint32_t)h->f_bsize); break;
    case 0x100: put32(r, (uint32_t)(h->f_files - h->f_ffree)); break;
    case 0x800: put32(r, h->f_files > UINT32_MAX ? UINT32_MAX : (uint32_t)h->f_files); break;
    case 0x1000: put_string(r, s->path); break;
    case 0x2000: put_string(r, name_of(s)); break;
    case 0x4000: put32(r, d.f_flags); break;
    case 0x8000: put_string(r, d.f_mntfromname); break;
    case 0x20000: {
        /* What the format keeps and which calls work, then which of those
         * answers are known. */
        enum { PERSISTENT_IDS = 1, SYMLINKS = 2, HARDLINKS = 4, SPARSE = 0x40, CASE_SENSITIVE = 0x100, CASE_PRESERVING = 0x200,
               FAST_STATFS = 0x400, BIG_FILES = 0x800 };
        enum { SEARCH = 1, ATTRLIST = 2, NFS = 4, READDIRATTR = 8, EXCHANGE = 0x10, COPY = 0x20, ALLOCATE = 0x40, VOL_RENAME = 0x80,
               ADVLOCK = 0x100, FLOCK = 0x200, SECURITY = 0x400, USERACCESS = 0x800, MANLOCK = 0x1000, STREAMS = 0x2000,
               XATTR = 0x4000, CLONE = 0x10000, SNAPSHOT = 0x20000, SWAP = 0x40000, EXCL = 0x80000 };
        uint32_t format = folds ? CASE_PRESERVING | FAST_STATFS
                                : PERSISTENT_IDS | SYMLINKS | HARDLINKS | SPARSE | CASE_SENSITIVE | CASE_PRESERVING | FAST_STATFS | BIG_FILES;
        uint32_t calls = ATTRLIST | ADVLOCK | FLOCK | USERACCESS | EXCL | (folds ? 0 : XATTR | SWAP) | (shares ? CLONE : 0);
        uint32_t known[8] = {format, calls, 0, 0,
                             PERSISTENT_IDS | SYMLINKS | HARDLINKS | SPARSE | CASE_SENSITIVE | CASE_PRESERVING | FAST_STATFS | BIG_FILES,
                             SEARCH | ATTRLIST | NFS | READDIRATTR | EXCHANGE | COPY | ALLOCATE | VOL_RENAME | ADVLOCK | FLOCK | SECURITY |
                                 USERACCESS | MANLOCK | STREAMS | XATTR | CLONE | SNAPSHOT | SWAP | EXCL, 0, 0};
        put(r, known, sizeof known);
        break;
    }
    case 0x800000: put64(r, (h->f_blocks - h->f_bfree) * block); break;
    case 0x40000000: {
        /* Every one asked about here except those `absent` answers. */
        struct attributes known = {0xcfe7ffff, 0xc082f9ff, DIR_KNOWN, 0x367f, 0}, both[2] = {known, known};
        put(r, both, sizeof both);
        break;
    }
    case 0x10000: case 0x10000000: case 0x20000000: return absent(r, 8);
    case 0x40000: return absent(r, 16); /* the host does not tell a volume's UUID */
    default: return absent(r, 4);
    }
    return true;
}

static int check_request(const struct d_attrlist *list, bool bulk) {
    if (list->bitmapcount != 5) return EINVAL;
    const struct attributes *a = &list->set;
    if (a->fork || (a->directory & ~(uint32_t)DIR_KNOWN) || (a->file & ~(uint32_t)FILE_KNOWN) || (a->volume & ~VOL_KNOWN)) return EINVAL;
    if (a->volume && (!(a->volume & VOL_INFO) || a->directory || a->file || bulk)) return EINVAL;
    return bulk && (a->common & (CMN_RETURNED | CMN_NAME)) != (CMN_RETURNED | CMN_NAME) ? EINVAL : 0;
}

static void begin(struct reply *r, const struct attributes *want, uint64_t options) {
    *r = (struct reply){.wants_set = want->common & CMN_RETURNED, .pack_invalid = options & PACK_INVALID};
    r->used = 4;
    if (r->wants_set) {
        put(r, NULL, sizeof r->returned);
        r->returned.common = CMN_RETURNED;
    }
}
/* The reply about one file, or NULL and errno. */
static uint8_t *describe(const struct subject *s, const struct attributes *want, uint64_t options, size_t *size) {
    struct reply r;
    begin(&r, want, options);
    for (uint32_t bit = 1; bit < CMN_RETURNED; bit <<= 1)
        if (want->common & bit && put_common(&r, s, bit)) r.returned.common |= bit;
    if (want->volume) {
        struct statfs h;
        if (!(s->st.stx_attributes & STATX_ATTR_MOUNT_ROOT)) errno = EINVAL;
        if (!(s->st.stx_attributes & STATX_ATTR_MOUNT_ROOT) || fstatfs(s->fd, &h) < 0) {
            free(r.strings);
            return NULL;
        }
        r.returned.volume = VOL_INFO;
        for (uint32_t bit = 1; bit < VOL_INFO; bit <<= 1)
            if (want->volume & bit && put_volume(&r, s, &h, bit)) r.returned.volume |= bit;
    }
    bool directory = S_ISDIR(s->st.stx_mode);
    for (uint32_t bit = 1; bit <= 0x2000; bit <<= 1) {
        if (directory && want->directory & bit && put_directory(&r, s, bit)) r.returned.directory |= bit;
        if (!directory && want->file & bit && put_file(&r, s, bit)) r.returned.file |= bit;
    }
    if (r.incomplete && !r.wants_set && !r.pack_invalid) {
        free(r.strings);
        errno = EINVAL;
        return NULL;
    }
    uint8_t *all = finish(&r, size);
    if (!all) errno = ENOMEM;
    return all;
}

/* Takes fd, which is negative when opening it failed. */
static int answer(int fd, const char *shown, const struct d_attrlist *list, void *buffer, size_t size, uint64_t options) {
    if (fd < 0) return fail(errno);
    struct subject s;
    size_t needed = 0;
    uint8_t *reply = NULL;
    int error = !list || !buffer ? EFAULT : check_request(list, false);
    if (!error && size < 4) error = ERANGE;
    if (!error && (look_at(&s, fd, shown) < 0 || !(reply = describe(&s, &list->set, options, &needed)))) error = errno;
    close(fd);
    if (error) return fail(error);
    size_t copied = needed < size ? needed : size;
    if (!(options & REPORT_FULLSIZE)) memcpy(reply, &(uint32_t){(uint32_t)copied}, 4);
    memcpy(buffer, reply, copied);
    free(reply);
    return 0;
}

static int d_getattrlistat(int dir, const char *path, const struct d_attrlist *list, void *buffer, size_t size, unsigned long options) {
    char mapped[PATH_MAX];
    if (!path) return fail(EFAULT);
    const char *real = dx_path(path, mapped, sizeof mapped);
    int fd = openat(dx_at_fd(dir), real, O_PATH | O_CLOEXEC | (options & NOFOLLOW ? O_NOFOLLOW : 0));
    return answer(fd, strcmp(real, path) ? path : NULL, list, buffer, size, options);
}
DX_FN(getattrlistat);
static int d_getattrlist(const char *path, const struct d_attrlist *list, void *buffer, size_t size, unsigned long options) {
    return d_getattrlistat(D_AT_FDCWD, path, list, buffer, size, options);
}
DX_FN(getattrlist);
static int d_fgetattrlist(int fd, const struct d_attrlist *list, void *buffer, size_t size, unsigned long options) {
    return answer(fcntl(fd, F_DUPFD_CLOEXEC, 0), NULL, list, buffer, size, options);
}
DX_FN(fgetattrlist);

/* An entry that could not be looked at: its name and why. */
static uint8_t *describe_failure(const char *name, int error, const struct attributes *want, size_t *size) {
    struct reply r;
    begin(&r, want, 0);
    r.returned.common |= CMN_ERROR | CMN_NAME;
    put32(&r, (uint32_t)dx_errno_to_darwin(error));
    put_string(&r, name);
    return finish(&r, size);
}

/* As many of a directory's next entries as fit. The directory's own position
 * says which are next, so one that did not fit is left for the next call. */
static int d_getattrlistbulk(int dir, const struct d_attrlist *list, void *buffer, size_t size, uint64_t options) {
    struct entry { uint64_t ino; int64_t next; uint16_t size; uint8_t type; char name[]; };
    if (!list || !buffer) return fail(EFAULT);
    int error = check_request(list, true);
    if (error) return fail(error);
    off_t position = lseek(dir, 0, SEEK_CUR);
    if (position < 0) return fail(errno);
    uint8_t *out = buffer;
    int count = 0;
    _Alignas(8) char entries[4096];
    for (;;) {
        long got = syscall(SYS_getdents64, dir, entries, sizeof entries);
        if (got < 0) return count ? count : fail(errno);
        if (!got) return count;
        for (long at = 0; at < got;) {
            const struct entry *e = (const void *)(entries + at);
            at += e->size;
            if (!strcmp(e->name, ".") || !strcmp(e->name, "..")) { position = e->next; continue; }
            struct subject s;
            size_t needed = 0;
            int fd = openat(dir, e->name, O_PATH | O_NOFOLLOW | O_CLOEXEC);
            uint8_t *reply = fd >= 0 && !look_at(&s, fd, NULL) ? describe(&s, &list->set, options, &needed) : NULL;
            int why = errno;
            if (fd >= 0) close(fd);
            if (!reply && why == ENOMEM) return fail(why);
            if (!reply && why != ENOENT && list->set.common & CMN_ERROR) reply = describe_failure(e->name, why, &list->set, &needed);
            if (!reply) { position = e->next; continue; } /* removed meanwhile */
            size_t padded = (needed + 7) & ~(size_t)7;
            if (padded > size) {
                free(reply);
                lseek(dir, position, SEEK_SET);
                return count ? count : fail(ERANGE);
            }
            memset(reply + needed, 0, padded - needed);
            memcpy(reply, &(uint32_t){(uint32_t)padded}, 4);
            memcpy(out, reply, padded);
            free(reply);
            out += padded;
            size -= padded;
            count++;
            position = e->next;
        }
    }
}
DX_FN(getattrlistbulk);
