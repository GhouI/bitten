/* fts: a tree walked in order, by the fields of Darwin's FTSENT. */
#include "darwin.h"

typedef struct entry {
    struct entry *cycle, *parent, *link;
    long number;
    void *pointer;
    char *accpath, *path;
    int error, symfd;
    unsigned short pathlen, namelen;
    uint64_t ino;
    int dev;
    unsigned short nlink;
    short level;
    unsigned short info, flags, instr;
    struct { int dev; unsigned short mode, nlink; uint64_t ino; unsigned uid, gid; int rdev, pad; long times[8]; long size; } *stat;
    char name[1];
} entry;
void *fts_open(char *const *, int, int (*)(const entry **, const entry **)) __asm("_fts_open$INODE64");
void *fts_open_b(char *const *, int, int (^)(const entry **, const entry **)) __asm("_fts_open_b$INODE64");
entry *fts_read(void *) __asm("_fts_read$INODE64"), *fts_children(void *, int) __asm("_fts_children$INODE64");
int fts_set(void *, entry *, int) __asm("_fts_set$INODE64"), fts_close(void *) __asm("_fts_close$INODE64");
char *mkdtemp(char *), *strcat(char *, const char *), *strcpy(char *, const char *);
int mkdir(const char *, unsigned short), chdir(const char *), open(const char *, int, ...), write(int, const void *, size_t), close(int);
int symlink(const char *, const char *), unlink(const char *), rmdir(const char *), chmod(const char *, unsigned short);
unsigned getuid(void);
enum { PHYSICAL = 0x10, LOGICAL = 2, NOCHDIR = 4, NOSTAT = 8, SEEDOT = 0x20 };
enum { D = 1, DC, DEFAULT, DNR, DOT, DP, ERR, F, INIT, NS, NSOK, SL, SLNONE };

static int by_name(const entry **a, const entry **b) { return strcmp((*a)->name, (*b)->name); }
static char *trace(char *out, void *walk) {
    out[0] = 0;
    for (entry *e; (e = fts_read(walk));) {
        char one[128];
        snprintf(one, sizeof one, "%d%s:%d ", e->info, e->name, e->level);
        strcat(out, one);
    }
    CHECK(errno == 0);
    CHECK(fts_close(walk) == 0);
    return out;
}
#define EXPECT(walk, text)                                                                    \
    do {                                                                                      \
        char got[1024];                                                                       \
        if (strcmp(trace(got, walk), text)) { printf("got %s\nnot %s\n", got, text); exit(1); } \
    } while (0)

int main(void) {
    char top[] = "/tmp/fts.XXXXXX";
    CHECK(mkdtemp(top) && !chdir(top));
    CHECK(!mkdir("t", 0755) && !mkdir("t/a", 0755) && !mkdir("t/b", 0755) && !mkdir("t/b/c", 0755));
    int f = open("t/b/file", 0x201, 0644);
    CHECK(f >= 0 && write(f, "12345", 5) == 5 && !close(f));
    CHECK(!symlink("b", "t/link") && !symlink("nowhere", "t/bad") && !symlink("..", "t/b/up"));

    char *roots[] = {"t", NULL};
    EXPECT(fts_open(roots, PHYSICAL, by_name), "1t:0 1a:1 6a:1 1b:1 1c:2 6c:2 8file:2 12up:2 6b:1 12bad:1 12link:1 6t:0 ");
    EXPECT(fts_open_b(roots, PHYSICAL | NOSTAT, ^(const entry **a, const entry **b) { return -by_name(a, b); }),
           "1t:0 11link:1 11bad:1 1b:1 11up:2 11file:2 1c:2 6c:2 6b:1 1a:1 6a:1 6t:0 ");
    /* Links followed: one leads back up, one nowhere. */
    EXPECT(fts_open(roots, LOGICAL, by_name),
           "1t:0 1a:1 6a:1 1b:1 1c:2 6c:2 8file:2 2up:2 6b:1 13bad:1 1link:1 1c:2 6c:2 8file:2 2up:2 6link:1 6t:0 ");

    /* What one directory holds, ahead of the walk; fields; skipping. */
    char *two[] = {"t/b/", "missing", NULL};
    void *walk = fts_open(two, PHYSICAL | NOCHDIR, NULL);
    entry *e = fts_read(walk);
    CHECK(e->info == D && !strcmp(e->name, "b") && !strcmp(e->path, "t/b/") && e->level == 0 && e->parent->level == -1);
    int n = 0;
    for (entry *c = fts_children(walk, 0); c; c = c->link, n++) {
        CHECK(c->parent == e && c->level == 1);
        if (strcmp(c->name, "file")) fts_set(walk, c, 4 /* FTS_SKIP */);
        else CHECK(c->info == F && c->stat->size == 5 && c->stat->ino == c->ino && !strcmp(c->accpath, "t/b/file") && c->pathlen == 8);
    }
    CHECK(n == 3);
    e = fts_read(walk);
    CHECK(!strcmp(e->name, "file") && e->namelen == 4);
    CHECK(fts_read(walk)->info == DP);
    e = fts_read(walk);
    CHECK(e->info == NS && e->error == 2 && !strcmp(e->name, "missing"));
    CHECK(!fts_read(walk) && !fts_read(walk) && !fts_close(walk));

    walk = fts_open(roots, PHYSICAL, by_name);
    CHECK(fts_read(walk)->info == D && fts_set(walk, fts_read(walk), 4) == 0); /* t, then a without its contents */
    e = fts_read(walk);
    CHECK(e->info == DP && !strcmp(e->name, "a"));
    CHECK(!fts_close(walk));
    CHECK(!fts_open(roots, 0, NULL) && errno == 22);

    if (getuid()) {
        CHECK(!chmod("t/a", 0));
        walk = fts_open(roots, PHYSICAL, by_name);
        fts_read(walk), fts_read(walk);
        e = fts_read(walk);
        CHECK(e->info == DNR && e->error == 13);
        fts_close(walk);
    }
    const char *files[] = {"t/b/up", "t/b/file", "t/link", "t/bad"}, *folders[] = {"t/b/c", "t/b", "t/a", "t", top};
    for (int i = 0; i < 4; i++) unlink(files[i]);
    for (int i = 0; i < 5; i++) CHECK(!rmdir(folders[i]));
    return 0;
}
