/* Regression tests for libSystem and CoreFoundation fixes:
 * - Darwin 80-byte jmp_buf bounds in setjmp/longjmp
 * - SO_NOSIGPIPE tracking across close/reuse and getsockopt
 * - Reentrancy-safe CFDictionaryRemoveAllValues */
#include "darwin.h"

int setjmp(void *);
void longjmp(void *, int) __attribute__((noreturn));
int socket(int, int, int);
int setsockopt(int, int, int, const void *, unsigned);
int getsockopt(int, int, int, void *, unsigned *);
int close(int);

typedef const void *Ref;
typedef struct {
    long version;
    const void *(*retain)(Ref, const void *);
    void (*release)(Ref, const void *);
    Ref (*copyDescription)(const void *);
    unsigned char (*equal)(const void *, const void *);
    unsigned long (*hash)(const void *);
} DictKeyCB;
typedef struct {
    long version;
    const void *(*retain)(Ref, const void *);
    void (*release)(Ref, const void *);
    Ref (*copyDescription)(const void *);
    unsigned char (*equal)(const void *, const void *);
} DictValCB;

void *CFDictionaryCreateMutable(Ref, long, const DictKeyCB *, const DictValCB *);
void CFDictionarySetValue(void *, const void *, const void *);
void CFDictionaryRemoveAllValues(void *);
long CFDictionaryGetCount(const void *);
void CFRelease(Ref);
Ref CFAutorelease(Ref);
void *IOBSDNameMatching(unsigned int, unsigned int, const char *);
void _os_activity_initiate_f(void *, const char *, unsigned int, void *, void (*)(void *));
struct d_utimbuf { int64_t actime; int64_t modtime; };
int utime(const char *, const struct d_utimbuf *);
int open(const char *, int, ...);
int unlink(const char *);
int sqlite3_open_v2(const char *, void **, int, const char *);
int sqlite3_close(void *);
int sqlite3_exec(void *, const char *, int (*)(void *, int, char **, char **), void *, char **);
int sqlite3_prepare_v2(void *, const char *, int, void **, const char **);
int sqlite3_step(void *);
int sqlite3_column_int(void *, int);
const unsigned char *sqlite3_column_text(void *, int);
int sqlite3_finalize(void *);
int curl_global_init(long);
void curl_global_cleanup(void);
void *curl_easy_init(void);
int curl_easy_setopt(void *, int, ...);
void curl_easy_cleanup(void *);
char *curl_version(void);
void *curl_slist_append(void *, const char *);
void curl_slist_free_all(void *);
int BZ2_bzBuffToBuffCompress(char *, unsigned *, char *, unsigned, int, int, int);
int BZ2_bzBuffToBuffDecompress(char *, unsigned *, char *, unsigned, int, int);
const char *BZ2_bzlibVersion(void);
void *xmlReadMemory(const char *, int, const char *, const char *, int);
void *xmlDocGetRootElement(const void *);
unsigned char *xmlNodeGetContent(const void *);
void xmlFreeDoc(void *);
extern void (*xmlFree)(void *);

static void act_cb(void *ctx) { *(int *)ctx = 77; }

static void *reentrant_dict;
static int reentrant_releases;

static void reentrant_release_cb(Ref alloc, const void *val) {
    (void)alloc;
    (void)val;
    reentrant_releases++;
    if (reentrant_releases == 1 && reentrant_dict) {
        /* Mutate the dictionary from inside its release callback. */
        CFDictionarySetValue(reentrant_dict, (const void *)0x999, (const void *)0x1);
    }
}

int main(void) {
    /* 1. Darwin x86-64 jmp_buf is 80 bytes (10 * 8). Verify setjmp/longjmp
     *    never writes past 80 bytes into neighboring stack canaries. */
    struct {
        uint64_t guard_before[2];
        uint64_t env[10];
        uint64_t guard_after[2];
    } frame;
    frame.guard_before[0] = 0xCAFEBABE11112222ULL;
    frame.guard_before[1] = 0xDEADBEEF33334444ULL;
    frame.guard_after[0] = 0xFEEDFACE55556666ULL;
    frame.guard_after[1] = 0x0123456789ABCDEFULL;

    volatile int jumped = 0;
    int r = setjmp(frame.env);
    if (r == 0) {
        jumped = 1;
        longjmp(frame.env, 42);
    }
    CHECK(r == 42 && jumped == 1);
    CHECK(frame.guard_before[0] == 0xCAFEBABE11112222ULL);
    CHECK(frame.guard_before[1] == 0xDEADBEEF33334444ULL);
    CHECK(frame.guard_after[0] == 0xFEEDFACE55556666ULL);
    CHECK(frame.guard_after[1] == 0x0123456789ABCDEFULL);

    /* 2. SO_NOSIGPIPE (0x1022) persists on getsockopt and clears on fd reuse. */
    int fd1 = socket(2 /* AF_INET */, 1 /* SOCK_STREAM */, 0);
    CHECK(fd1 >= 0);
    int on = 1, got = 0;
    unsigned len = sizeof got;
    CHECK(setsockopt(fd1, 0xFFFF /* SOL_SOCKET */, 0x1022 /* SO_NOSIGPIPE */, &on, sizeof on) == 0);
    CHECK(getsockopt(fd1, 0xFFFF, 0x1022, &got, &len) == 0 && got == 1);
    close(fd1);

    int fd2 = socket(2, 1, 0);
    CHECK(fd2 >= 0);
    got = 99;
    len = sizeof got;
    CHECK(getsockopt(fd2, 0xFFFF, 0x1022, &got, &len) == 0 && got == 0);
    close(fd2);

    /* 3. CFDictionaryRemoveAllValues tolerates reentrant mutation during release. */
    DictValCB vcb = {0, 0, reentrant_release_cb, 0, 0};
    reentrant_dict = CFDictionaryCreateMutable(0, 0, 0, &vcb);
    CHECK(reentrant_dict != 0);
    CFDictionarySetValue(reentrant_dict, (const void *)1, (const void *)10);
    CFDictionarySetValue(reentrant_dict, (const void *)2, (const void *)20);
    CFDictionarySetValue(reentrant_dict, (const void *)3, (const void *)30);
    CFDictionaryRemoveAllValues(reentrant_dict);
    CHECK(reentrant_releases == 3);
    CHECK(CFDictionaryGetCount(reentrant_dict) == 1);
    void *d = reentrant_dict;
    reentrant_dict = 0;
    CFRelease(d);

    /* 4. SQLite3 bridge works end-to-end on an in-memory database. */
    void *db = 0;
    CHECK(sqlite3_open_v2(":memory:", &db, 6 /* READWRITE|CREATE */, 0) == 0 && db != 0);
    CHECK(sqlite3_exec(db, "CREATE TABLE kv(k INT, v TEXT); INSERT INTO kv VALUES(7, 'bitten');", 0, 0, 0) == 0);
    void *stmt = 0;
    CHECK(sqlite3_prepare_v2(db, "SELECT k, v FROM kv;", -1, &stmt, 0) == 0 && stmt != 0);
    CHECK(sqlite3_step(stmt) == 100 /* SQLITE_ROW */);
    CHECK(sqlite3_column_int(stmt, 0) == 7);
    const unsigned char *txt = sqlite3_column_text(stmt, 1);
    CHECK(txt != 0 && txt[0] == 'b' && txt[5] == 'n' && txt[6] == 0);
    CHECK(sqlite3_finalize(stmt) == 0);
    CHECK(sqlite3_close(db) == 0);

    /* 5. utime, IOBSDNameMatching, and _os_activity_initiate_f. */
    const char *tmp = "/tmp/bitten_reg_utime.tmp";
    int ufd = open(tmp, 0x0602 /* O_RDWR|O_CREAT|O_TRUNC */, 0644);
    CHECK(ufd >= 0);
    close(ufd);
    struct d_utimbuf tb = { 1700000000LL, 1700000100LL };
    CHECK(utime(tmp, &tb) == 0);
    unlink(tmp);

    void *m = IOBSDNameMatching(0, 0, "disk0s1");
    CHECK(m != 0);
    CFRelease(m);

    int act_ran = 0;
    _os_activity_initiate_f(0, "test", 0, &act_ran, act_cb);
    CHECK(act_ran == 77);

    /* 6. libcurl bridge: global init, version, easy handle + setopt + slist. */
    CHECK(curl_global_init(3 /* CURL_GLOBAL_DEFAULT */) == 0);
    char *cver = curl_version();
    CHECK(cver != 0 && cver[0] == 'l' && cver[1] == 'i' && cver[2] == 'b');
    void *ch = curl_easy_init();
    CHECK(ch != 0);
    CHECK(curl_easy_setopt(ch, 10002 /* CURLOPT_URL */, "https://example.com") == 0);
    void *sl = curl_slist_append(0, "X-Bitten: 1");
    CHECK(sl != 0);
    curl_slist_free_all(sl);
    curl_easy_cleanup(ch);
    curl_global_cleanup();

    /* 7. libbz2 bridge: buffer-to-buffer compress + decompress round-trip. */
    CHECK(BZ2_bzlibVersion() != 0);
    char src_buf[128];
    for (int i = 0; i < 120; i++) src_buf[i] = (char)('A' + (i % 13));
    src_buf[120] = 0;
    char comp_buf[512], decomp_buf[256];
    unsigned comp_len = sizeof comp_buf, decomp_len = sizeof decomp_buf;
    CHECK(BZ2_bzBuffToBuffCompress(comp_buf, &comp_len, src_buf, 120, 1, 0, 0) == 0);
    CHECK(comp_len > 0 && comp_len < sizeof comp_buf);
    CHECK(BZ2_bzBuffToBuffDecompress(decomp_buf, &decomp_len, comp_buf, comp_len, 0, 0) == 0);
    CHECK(decomp_len == 120);
    for (int i = 0; i < 120; i++) CHECK(decomp_buf[i] == src_buf[i]);

    /* 8. libxml2 bridge: parse XML from memory and read element content. */
    const char *xml = "<root><msg>hello-bitten</msg></root>";
    void *xdoc = xmlReadMemory(xml, 36, "test.xml", 0, 0);
    CHECK(xdoc != 0);
    void *xroot = xmlDocGetRootElement(xdoc);
    CHECK(xroot != 0);
    unsigned char *xcontent = xmlNodeGetContent(xroot);
    CHECK(xcontent != 0 && xcontent[0] == 'h' && xcontent[6] == 'b' && xcontent[12] == 0);
    xmlFree(xcontent);
    xmlFreeDoc(xdoc);

    puts("c regressions ok");
    return 0;
}
