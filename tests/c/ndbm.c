/* ndbm's databases, small pairs and ones over many pages, and what NIS says
 * on a computer that is bound to no server. */
#include "darwin.h"

typedef struct { void *dptr; size_t dsize; } datum;
void *dbm_open(const char *, int, unsigned short), dbm_close(void *);
datum dbm_fetch(void *, datum), dbm_firstkey(void *), dbm_nextkey(void *);
int dbm_store(void *, datum, datum, int), dbm_delete(void *, datum), dbm_error(void *), dbm_clearerr(void *);
int open(const char *, int, ...), close(int), unlink(const char *);
ssize_t read(int, void *, size_t), write(int, const void *, size_t);
char *mktemp(char *);
int yp_match(const char *, const char *, const char *, int, char **, int *), yp_master(const char *, const char *, char **);
const char *yperr_string(int);
enum { D_O_RDONLY = 0, D_O_RDWR = 2, D_O_CREAT = 0x200, D_O_EXCL = 0x800, D_EPERM = 1, D_ENOENT = 2, D_EEXIST = 17, D_EFTYPE = 79, INSERT = 0, REPLACE = 1, PAIRS = 2000 };

static char room[70000];
static datum text(const char *s) { return (datum){(void *)s, strlen(s)}; }
static datum numbered(int i) {
    static char key[32];
    return (datum){key, (size_t)snprintf(key, sizeof key, "key %d", i)};
}
/* Values of every length up to one of many pages, and one that fills a page. */
static datum value_of(int i) {
    size_t n = i % 50 == 7 ? (size_t)i * 30 : i == 1000 ? 4082 : (size_t)i % 90;
    memset(room, 'a' + i % 26, n);
    return (datum){room, n};
}

int main(void) {
    char name[] = "/tmp/bitten-ndbm.XXXXXX", file[64];
    CHECK(mktemp(name) && *name);
    snprintf(file, sizeof file, "%s.db", name);
    CHECK(!dbm_open(name, D_O_RDWR, 0600) && errno == D_ENOENT);
    void *db = dbm_open(name, D_O_RDWR | D_O_CREAT | D_O_EXCL, 0600);
    CHECK(db && !dbm_firstkey(db).dptr);
    for (int i = 0; i < PAIRS; i++) CHECK(!dbm_store(db, numbered(i), value_of(i), INSERT));
    CHECK(dbm_store(db, numbered(3), text("new"), INSERT) == 1 && dbm_fetch(db, numbered(3)).dsize == 3);
    CHECK(!dbm_store(db, numbered(3), text("other"), REPLACE) && dbm_fetch(db, numbered(3)).dsize == 5);
    CHECK(!dbm_delete(db, numbered(4)) && dbm_delete(db, numbered(4)) == -1 && !dbm_fetch(db, numbered(4)).dptr);
    memset(room, 'k', 9000);
    CHECK(!dbm_store(db, (datum){room, 9000}, text("a long name"), INSERT) && !dbm_store(db, (datum){room, 8999}, (datum){room, 0}, INSERT));
    dbm_close(db);

    unsigned char head[16];
    int fd = open(file, D_O_RDONLY);
    CHECK(fd >= 0 && read(fd, head, 16) == 16 && !memcmp(head, "\0\6\x15\x61\0\0\0\2\0\0\4\xd2\0\0\x10", 16)); /* as on macOS */
    close(fd);

    CHECK(!dbm_open(name, D_O_RDWR | D_O_CREAT | D_O_EXCL, 0600) && errno == D_EEXIST);
    CHECK((db = dbm_open(name, D_O_RDONLY, 0)));
    for (int i = 0; i < PAIRS; i++) {
        datum there = dbm_fetch(db, numbered(i)), wanted = i == 3 ? text("other") : value_of(i);
        CHECK(i == 4 ? !there.dptr : there.dptr && there.dsize == wanted.dsize && !memcmp(there.dptr, wanted.dptr, wanted.dsize));
    }
    memset(room, 'k', 9000);
    CHECK(dbm_fetch(db, (datum){room, 9000}).dsize == 11 && dbm_fetch(db, (datum){room, 8999}).dptr && !dbm_fetch(db, (datum){room, 8999}).dsize);
    int seen = 0;
    for (datum key = dbm_firstkey(db); key.dptr; key = dbm_nextkey(db)) seen++;
    CHECK(seen == PAIRS + 1);
    CHECK(dbm_store(db, text("a"), text("b"), INSERT) == -1 && errno == D_EPERM && dbm_error(db) == D_EPERM);
    CHECK(!dbm_clearerr(db) && !dbm_error(db));
    dbm_close(db);

    CHECK((fd = open(file, D_O_RDWR)) >= 0 && write(fd, "text", 4) == 4);
    close(fd);
    CHECK(!dbm_open(name, D_O_RDONLY, 0) && errno == D_EFTYPE);
    unlink(file);

    char *value = room;
    int size = 1;
    CHECK(yp_match("example.org", "hosts.byname", "a", 1, &value, &size) == 10 && !value && !size && yp_master("", "hosts.byname", &value) == 1);
    CHECK(!strcmp(yperr_string(12), "Local domain name not set"));
    puts("ndbm ok");
    return 0;
}
