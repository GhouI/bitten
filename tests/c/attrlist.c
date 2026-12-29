/* getattrlist, fgetattrlist, getattrlistat and getattrlistbulk: the layout of
 * their replies, buffers that are too small, volumes, whole directories. */
#include "darwin.h"

struct attrs { uint32_t common, vol, dir, file, fork; };
struct attrlist { uint16_t count, reserved; struct attrs a; };
struct timespec { long tv_sec, tv_nsec; };
struct ref { int32_t offset; uint32_t length; };
int getattrlist(const char *, void *, void *, size_t, uint32_t);
int fgetattrlist(int, void *, void *, size_t, uint32_t);
int getattrlistat(int, const char *, void *, void *, size_t, unsigned long);
int getattrlistbulk(int, void *, void *, size_t, uint64_t);
struct stat { int32_t dev; uint16_t mode, nlink; uint64_t ino; uint32_t uid, gid; int32_t rdev, pad;
              struct timespec atime, mtime, ctime, birthtime; off_t size; int64_t blocks; char rest[32]; };
int stat(const char *, struct stat *) __asm__("_stat$INODE64");
int lstat(const char *, struct stat *) __asm__("_lstat$INODE64");
char *mkdtemp(char *);
char *realpath(const char *, char *) __asm__("_realpath$DARWIN_EXTSN");
int chdir(const char *);
int open(const char *, int, ...);
int close(int);
ssize_t write(int, const void *, size_t);
int mkdir(const char *, int);
int rmdir(const char *);
int unlink(const char *);
int symlink(const char *, const char *);
int chmod(const char *, int);
enum { NOFOLLOW = 1, FULLSIZE = 4, PACK_INVALID = 8, NAME = 1, TYPE = 8, MODTIME = 0x400, FILEID = 0x2000000, PARENTID = 0x4000000,
       FULLPATH = 0x8000000, ADDEDTIME = 0x10000000 };
#define RETURNED 0x80000000u

static const char *text(const void *at) { return (const char *)at + ((const struct ref *)at)->offset; }

int main(void) {
    char dir[] = "/tmp/attrlist-XXXXXX", root[1024], want[1100];
    CHECK(mkdtemp(dir) && chdir(dir) == 0 && realpath(".", root));
    int fd = open("Some File", 0x201, 0640);
    CHECK(fd >= 0 && write(fd, "hello", 5) == 5 && chmod("Some File", 0640) == 0);
    CHECK(symlink("Some File", "link") == 0 && mkdir("folder", 0755) == 0);
    struct stat st, up;
    CHECK(stat("Some File", &st) == 0 && stat(".", &up) == 0);
    _Alignas(8) uint8_t b[4096];

    /* length, reference to the name, name */
    struct attrlist l = {5, 0, {NAME, 0, 0, 0, 0}};
    CHECK(getattrlist("Some File", &l, b, sizeof b, 0) == 0);
    struct ref *name = (struct ref *)(b + 4);
    CHECK(*(uint32_t *)b == 24 && name->offset == 8 && name->length == 10 && !strcmp(text(name), "Some File"));
    CHECK(getattrlist("link", &l, b, sizeof b, 0) == 0 && !strcmp(text(b + 4), "Some File"));
    CHECK(getattrlist("link", &l, b, sizeof b, NOFOLLOW) == 0 && !strcmp(text(b + 4), "link"));

    /* a buffer too small gets the beginning, and says how much */
    memset(b, 0x55, sizeof b);
    CHECK(getattrlist("Some File", &l, b, 14, 0) == 0 && *(uint32_t *)b == 14 && !memcmp(b + 12, "So\x55", 3));
    CHECK(getattrlist("Some File", &l, b, 14, FULLSIZE) == 0 && *(uint32_t *)b == 24);
    CHECK(getattrlist("Some File", &l, b, 3, 0) == -1 && errno == 34);

    /* values in the order of their bits, common ones before the file's */
    l.a = (struct attrs){TYPE | MODTIME | 0x20000 | FILEID | PARENTID | FULLPATH, 0, 0, 1 | 0x200, 0};
    CHECK(fgetattrlist(fd, &l, b, sizeof b, 0) == 0);
    struct __attribute__((packed)) { uint32_t length, type; struct timespec modified; uint32_t mode; uint64_t id, parent; struct ref path;
        uint32_t links; int64_t size; } *v = (void *)b;
    CHECK(v->type == 1 && v->modified.tv_sec == st.mtime.tv_sec && v->modified.tv_nsec == st.mtime.tv_nsec);
    CHECK((v->mode & 0777) == 0640 && v->id == st.ino && v->parent == up.ino && v->links == 1 && v->size == 5);
    snprintf(want, sizeof want, "%s/Some File", root);
    CHECK(!strcmp(text(&v->path), want) && v->path.length == strlen(want) + 1);
    CHECK(*(uint32_t *)b == sizeof *v + ((v->path.length + 3) & ~3u));

    /* a directory has directory attributes, not a file's */
    int here = open(".", 0);
    l.a = (struct attrs){RETURNED | TYPE, 0, 2 | 4, 1, 0};
    CHECK(getattrlistat(here, "folder", &l, b, sizeof b, 0) == 0);
    struct attrs *set = (struct attrs *)(b + 4);
    uint32_t *after = (uint32_t *)(b + 24);
    CHECK(set->common == (RETURNED | TYPE) && set->dir == 6 && !set->file && after[0] == 2 && after[1] == 0 && after[2] == 0);
    CHECK(getattrlistat(here, ".", &l, b, sizeof b, 0) == 0 && after[1] == 3);

    /* what no file system here keeps: refused, left out, or zero */
    l.a = (struct attrs){ADDEDTIME, 0, 0, 0, 0};
    CHECK(getattrlist("Some File", &l, b, sizeof b, 0) == -1 && errno == 22);
    l.a.common |= RETURNED | TYPE;
    CHECK(getattrlist("Some File", &l, b, sizeof b, 0) == 0 && *(uint32_t *)b == 28 && set->common == (RETURNED | TYPE));
    CHECK(getattrlist("Some File", &l, b, sizeof b, PACK_INVALID) == 0 && *(uint32_t *)b == 44 && set->common == (RETURNED | TYPE));

    /* requests that are wrong */
    l.a = (struct attrs){NAME, 0, 0, 0, 0};
    CHECK(getattrlist("none", &l, b, sizeof b, 0) == -1 && errno == 2);
    CHECK(fgetattrlist(-1, &l, b, sizeof b, 0) == -1 && errno == 9);
    l.count = 4;
    CHECK(getattrlist("Some File", &l, b, sizeof b, 0) == -1 && errno == 22);
    l.count = 5;
    l.a = (struct attrs){0, 0x20000, 0, 0, 0}; /* without ATTR_VOL_INFO */
    CHECK(getattrlist("/", &l, b, sizeof b, 0) == -1 && errno == 22);

    /* a volume: sizes, where it is, what it can do; only its root answers */
    l.a.vol = RETURNED | 4 | 8 | 0x1000 | 0x20000;
    CHECK(getattrlist("folder", &l, b, sizeof b, 0) == -1 && errno == 22);
    CHECK(getattrlist("/", &l, b, sizeof b, 0) == 0);
    struct __attribute__((packed)) { uint32_t length; int64_t size, unused; struct ref at; uint32_t can[4], known[4]; } *vol = (void *)b;
    CHECK(vol->size > 0 && vol->unused >= 0 && vol->unused <= vol->size && !strcmp(text(&vol->at), "/"));
    CHECK((vol->can[0] & 0x306) == 0x306 && (vol->known[0] & 0x306) == 0x306); /* case, links */
    CHECK((vol->can[1] & 2) && !(vol->can[1] & 1) && (vol->known[1] & 3) == 3); /* attribute lists, no searchfs */

    /* everything in a directory, in as many calls as the buffer needs */
    l.a = (struct attrs){RETURNED | NAME | TYPE, 0, 0, 0x200, 0};
    int seen = 0, calls = 0, n;
    while ((n = getattrlistbulk(here, &l, b, 64, 0)) > 0) {
        uint8_t *p = b;
        for (int i = 0; i < n; i++, p += *(uint32_t *)p) {
            const char *is = text(p + 24);
            uint32_t type = *(uint32_t *)(p + 32), file = ((struct attrs *)(p + 4))->file;
            CHECK(*(uint32_t *)p % 8 == 0);
            if (!strcmp(is, "Some File")) { seen |= 1; CHECK(type == 1 && file == 0x200 && *(int64_t *)(p + 36) == 5); }
            else if (!strcmp(is, "link")) { seen |= 2; CHECK(type == 5); }
            else if (!strcmp(is, "folder")) { seen |= 4; CHECK(type == 2 && !file); }
            else CHECK(!"another name");
        }
        calls++;
    }
    CHECK(n == 0 && seen == 7 && calls == 3);
    close(here);
    here = open(".", 0);
    CHECK(getattrlistbulk(here, &l, b, 16, 0) == -1 && errno == 34);
    CHECK(getattrlistbulk(here, &l, b, sizeof b, 0) == 3 && getattrlistbulk(here, &l, b, sizeof b, 0) == 0);
    CHECK(getattrlistbulk(fd, &l, b, sizeof b, 0) == -1 && errno == 20);
    l.a.common = NAME;
    CHECK(getattrlistbulk(here, &l, b, sizeof b, 0) == -1 && errno == 22);

    close(here); close(fd);
    CHECK(unlink("link") == 0 && unlink("Some File") == 0 && rmdir("folder") == 0 && chdir("/") == 0 && rmdir(dir) == 0);
    puts("ok");
    return 0;
}
