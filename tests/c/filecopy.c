/* copyfile, clonefile, setattrlist, extended attributes, getfsstat, glob, backup exclusion. */
#include "darwin.h"

typedef struct copy_state *copyfile_state_t;
typedef int (*callback_t)(int, int, copyfile_state_t, const char *, const char *, void *);
int copyfile(const char *, const char *, copyfile_state_t, uint32_t);
int fcopyfile(int, int, copyfile_state_t, uint32_t);
copyfile_state_t copyfile_state_alloc(void);
int copyfile_state_free(copyfile_state_t);
int copyfile_state_get(copyfile_state_t, uint32_t, void *);
int copyfile_state_set(copyfile_state_t, uint32_t, const void *);
int fclonefileat(int, int, const char *, uint32_t);
int clonefile(const char *, const char *, uint32_t);
struct attrlist { uint16_t bitmapcount, reserved; uint32_t common, vol, dir, file, fork; };
struct timespec { long tv_sec, tv_nsec; };
int setattrlist(const char *, struct attrlist *, void *, size_t, uint32_t);
int fsetattrlist(int, struct attrlist *, void *, size_t, uint32_t);
int setxattr(const char *, const char *, const void *, size_t, uint32_t, int);
ssize_t getxattr(const char *, const char *, void *, size_t, uint32_t, int);
ssize_t listxattr(const char *, char *, size_t, int);
int removexattr(const char *, const char *, int);
struct statfs64 {
    uint32_t f_bsize; int32_t f_iosize; uint64_t f_blocks, f_bfree, f_bavail, f_files, f_ffree;
    int32_t f_fsid[2]; uint32_t f_owner, f_type, f_flags, f_fssubtype;
    char f_fstypename[16], f_mntonname[1024], f_mntfromname[1024]; uint32_t f_flags_ext, f_reserved[7];
};
int getfsstat(struct statfs64 *, int, int) __asm__("_getfsstat$INODE64");
int getmntinfo(struct statfs64 **, int) __asm__("_getmntinfo$INODE64");
typedef struct {
    size_t gl_pathc; int gl_matchc; size_t gl_offs; int gl_flags; char **gl_pathv;
    int (*gl_errfunc)(const char *, int); void *fns[5];
} glob_t;
int glob(const char *, int, int (*)(const char *, int), glob_t *) __asm__("_glob$INODE64");
void globfree(glob_t *);
int open(const char *, int, ...);
int close(int);
ssize_t read(int, void *, size_t);
ssize_t write(int, const void *, size_t);
int mkdir(const char *, int);
int rmdir(const char *);
int unlink(const char *);
int symlink(const char *, const char *);
ssize_t readlink(const char *, char *, size_t);
int access(const char *, int);
int chmod(const char *, int);
struct stat { int32_t dev; uint16_t mode, nlink; uint64_t ino; uint32_t uid, gid; int32_t rdev, pad;
              struct timespec atime, mtime, ctime, birthtime; off_t size; int64_t blocks; char rest[32]; };
int stat(const char *, struct stat *) __asm__("_stat$INODE64");
char *mkdtemp(char *);
int chdir(const char *);
void *CFURLCreateFromFileSystemRepresentation(void *, const char *, long, unsigned char);
int32_t CSBackupSetItemExcluded(void *, unsigned char, unsigned char);
unsigned char CSBackupIsItemExcluded(void *, unsigned char *);
void CFRelease(const void *);

enum { CREAT = 0x200, TRUNC = 0x400, WRONLY = 1, RDWR = 2 };

static void put(const char *path, const char *text) {
    int fd = open(path, WRONLY | CREAT | TRUNC, 0644);
    CHECK(fd >= 0 && write(fd, text, strlen(text)) == (ssize_t)strlen(text) && close(fd) == 0);
}
static int holds(const char *path, const char *text) {
    char b[64] = {0};
    int fd = open(path, 0);
    if (fd < 0) return 0;
    ssize_t n = read(fd, b, sizeof b - 1);
    close(fd);
    return n == (ssize_t)strlen(text) && !strcmp(b, text);
}

static int files, folders, cleanups, skipped;
static int watch(int what, int stage, copyfile_state_t s, const char *src, const char *dst, void *ctx) {
    CHECK(ctx == &files && s);
    if (stage != 1) return 0;
    if (what == 1) files++;
    if (what == 2) folders++;
    if (what == 3) cleanups++;
    if (what == 1 && strlen(src) > 4 && !strcmp(src + strlen(src) - 4, "skip")) { skipped++; return 1; }
    return 0;
}

static void test_copy(int xattrs) {
    put("a", "hello");
    put("b", "something longer");
    copyfile_state_t s = copyfile_state_alloc();
    int in = open("a", 0), out = open("b", RDWR);
    CHECK(fcopyfile(in, out, s, 1 << 3) == 0);
    off_t copied = 0;
    CHECK(copyfile_state_get(s, 8, &copied) == 0 && copied == 5);
    CHECK(copyfile_state_get(s, 99, &copied) == -1 && errno == 22);
    close(in); close(out);
    CHECK(copyfile_state_free(s) == 0 && copyfile_state_free(NULL) == 0);
    CHECK(holds("b", "hello"));

    CHECK(chmod("a", 0600) == 0);
    struct attrlist l = {5, 0, 0x400 | 0x1000, 0, 0, 0, 0};
    struct timespec t[2] = {{1000000000, 5}, {1100000000, 7}}; /* modified, then accessed */
    CHECK(setattrlist("a", &l, t, sizeof t, 0) == 0);
    struct stat st;
    CHECK(stat("a", &st) == 0 && st.mtime.tv_sec == 1000000000 && st.atime.tv_sec == 1100000000);
    l.common = 0x400;
    CHECK(setattrlist("a", &l, t, 4, 0) == -1 && errno == 22);
    CHECK(setattrlist("none", &l, t, 16, 0) == -1 && errno == 2);
    l.common = 0x200; /* no file system here lets the creation time be set */
    in = open("a", 0);
    CHECK(fsetattrlist(in, &l, t, 16, 0) == -1 && errno == 22);
    close(in);

    if (xattrs) CHECK(setxattr("a", "com.apple.test", "value", 5, 0, 0) == 0);
    CHECK(copyfile("a", "c", NULL, 0xf | 1 << 17) == 0 && holds("c", "hello"));
    CHECK(stat("c", &st) == 0 && (st.mode & 0777) == 0600 && st.mtime.tv_sec == 1000000000);
    char value[8] = {0};
    if (xattrs) CHECK(getxattr("c", "com.apple.test", value, 8, 0, 0) == 5 && !strcmp(value, "value"));
    CHECK(copyfile("a", "c", NULL, 0xf | 1 << 17) == -1 && errno == 17);
    CHECK(copyfile("none", "c", NULL, 0xf) == -1 && errno == 2);

    /* A clone either shares the blocks or says the volume cannot. */
    in = open("a", 0);
    int r = fclonefileat(in, -2, "clone", 0);
    close(in);
    if (r == 0) CHECK(holds("clone", "hello") && unlink("clone") == 0);
    else CHECK(errno == 45 && access("clone", 0) == -1);
    CHECK(clonefile("a", "c", 0) == -1 && errno == 17);
    CHECK(copyfile("a", "clone", NULL, 1 << 24) == 0 && holds("clone", "hello"));
    unlink("clone");
}

static void test_tree(void) {
    char target[16] = {0};
    CHECK(mkdir("t", 0755) == 0 && mkdir("t/sub", 0500 | 0200) == 0);
    put("t/one", "1");
    put("t/sub/two", "2");
    put("t/sub/skip", "3");
    CHECK(symlink("one", "t/link") == 0);
    copyfile_state_t s = copyfile_state_alloc();
    CHECK(copyfile_state_set(s, 6, (void *)watch) == 0 && copyfile_state_set(s, 7, &files) == 0);
    CHECK(copyfile("t", "u", s, 0xf | 1 << 15) == 0);
    copyfile_state_free(s);
    CHECK(files == 4 && folders == 2 && cleanups == 2 && skipped == 1);
    CHECK(holds("u/one", "1") && holds("u/sub/two", "2") && access("u/sub/skip", 0) == -1);
    CHECK(readlink("u/link", target, sizeof target) == 3 && !strcmp(target, "one"));
}

static void test_glob(void) {
    glob_t g;
    CHECK(glob("t/*", 0, NULL, &g) == 0 && g.gl_pathc == 3 && g.gl_matchc == 3 && (g.gl_flags & 0x100));
    CHECK(!strcmp(g.gl_pathv[0], "t/link") && !strcmp(g.gl_pathv[2], "t/sub") && !g.gl_pathv[3]);
    CHECK(glob("t/s*", 1 | 8, NULL, &g) == 0 && g.gl_pathc == 4 && g.gl_matchc == 1);
    CHECK(!strcmp(g.gl_pathv[3], "t/sub/") && !g.gl_pathv[4]);
    globfree(&g);
    CHECK(glob("t/x*", 0, NULL, &g) == -3 && g.gl_pathc == 0);
    globfree(&g);
    CHECK(glob("t/x*", 0x10, NULL, &g) == 0 && g.gl_pathc == 1 && g.gl_matchc == 0);
    globfree(&g);
    g.gl_offs = 2;
    CHECK(glob("t/{one,link}", 0x80 | 2, NULL, &g) == 0 && g.gl_pathc == 2 && !g.gl_pathv[0] && !g.gl_pathv[1]);
    CHECK(!strcmp(g.gl_pathv[2], "t/one") && !strcmp(g.gl_pathv[3], "t/link"));
    globfree(&g);
}

static void test_mounts(void) {
    int n = getfsstat(NULL, 0, 2), root = 0;
    CHECK(n > 0);
    struct statfs64 *list = malloc(n * sizeof *list), *info = NULL;
    CHECK(getfsstat(list, n * (int)sizeof *list, 2) == n);
    for (int i = 0; i < n; i++) root |= !strcmp(list[i].f_mntonname, "/") && list[i].f_blocks > 0;
    CHECK(root && getfsstat(list, sizeof *list, 2) == 1);
    free(list);
    CHECK(getmntinfo(&info, 2) == n && info[0].f_bsize > 0);
}

int main(void) {
    char dir[] = "/tmp/bitten-filecopy.XXXXXX", names[256];
    CHECK(mkdtemp(dir) && chdir(dir) == 0);
    put("x", "");
    int xattrs = setxattr("x", "com.apple.test", "value", 5, 0, 0) == 0;
    if (xattrs) {
        CHECK(setxattr("x", "com.apple.test", "v", 1, 0, 2) == -1 && errno == 17);
        CHECK(listxattr("x", NULL, 0, 0) == 15 && listxattr("x", names, sizeof names, 0) == 15);
        CHECK(!strcmp(names, "com.apple.test") && listxattr("x", names, 3, 0) == -1 && errno == 34);
        CHECK(getxattr("x", "com.apple.none", NULL, 0, 0, 0) == -1 && errno == 93);
        CHECK(removexattr("x", "com.apple.test", 0) == 0 && listxattr("x", names, sizeof names, 0) == 0);
    } else CHECK(errno == 45);

    void *url = CFURLCreateFromFileSystemRepresentation(NULL, "x", 1, 0);
    unsigned char by_path = 1;
    CHECK(!CSBackupIsItemExcluded(url, &by_path) && !by_path);
    int32_t status = CSBackupSetItemExcluded(url, 1, 0);
    CHECK(status == (xattrs ? 0 : 100045));
    CHECK(CSBackupIsItemExcluded(url, NULL) == xattrs);
    if (xattrs) CHECK(getxattr("x", "com.apple.metadata:com_apple_backup_excludeItem", NULL, 0, 0, 0) == 61);
    CHECK(!xattrs || (CSBackupSetItemExcluded(url, 0, 0) == 0 && CSBackupSetItemExcluded(url, 0, 0) == 0));
    CHECK(!CSBackupIsItemExcluded(url, NULL) && CSBackupSetItemExcluded(url, 1, 1) == -5000);
    CFRelease(url);

    test_copy(xattrs);
    test_tree();
    test_glob();
    test_mounts();
    copyfile_state_t s = copyfile_state_alloc();
    copyfile_state_free(s);
    static const char *const made[] = {"a", "b", "c", "x", "t/one", "t/link", "t/sub/two", "t/sub/skip", "u/one", "u/link", "u/sub/two"};
    for (unsigned i = 0; i < sizeof made / sizeof *made; i++) CHECK(unlink(made[i]) == 0);
    CHECK(rmdir("t/sub") == 0 && rmdir("t") == 0 && rmdir("u/sub") == 0 && rmdir("u") == 0 && rmdir(dir) == 0);
    puts("filecopy ok");
    return 0;
}
