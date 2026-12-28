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
int usleep(unsigned int);
struct ca_addr { uint32_t sel, scope, elem; };
struct ca_asbd {
    double rate;
    uint32_t fmt, flags, bpp, fpp, bpf, ch, bpc, res;
};
struct ca_buf { uint32_t ch, sz; void *data; };
struct ca_abl { uint32_t n; struct ca_buf bufs[1]; };
struct ca_rcb { int32_t (*fn)(void *, uint32_t *, const void *, uint32_t, uint32_t, struct ca_abl *); void *ctx; };
struct ca_aqb { uint32_t cap; void *data; uint32_t sz; void *ud; uint32_t pcap; void *pd; uint32_t pcnt; };
int32_t AudioObjectGetPropertyData(uint32_t, const struct ca_addr *, uint32_t, const void *, uint32_t *, void *);
void *AudioComponentFindNext(void *, const void *);
int32_t AudioComponentInstanceNew(void *, void **);
int32_t AudioComponentInstanceDispose(void *);
int32_t AudioUnitInitialize(void *);
int32_t AudioUnitSetProperty(void *, uint32_t, uint32_t, uint32_t, const void *, uint32_t);
int32_t AudioOutputUnitStart(void *);
int32_t AudioOutputUnitStop(void *);
int32_t AudioQueueNewOutput(const struct ca_asbd *, void (*)(void *, void *, struct ca_aqb *), void *, void *, void *, uint32_t, void **);
int32_t AudioQueueAllocateBuffer(void *, uint32_t, struct ca_aqb **);
int32_t AudioQueueEnqueueBuffer(void *, struct ca_aqb *, uint32_t, const void *);
int32_t AudioQueueStart(void *, const void *);
int32_t AudioQueueDispose(void *, uint8_t);
int32_t AudioQueueFreeBuffer(void *, struct ca_aqb *);
int32_t AudioQueueStop(void *, uint8_t);
int32_t AudioQueueSetProperty(void *, uint32_t, const void *, uint32_t);
int32_t AudioQueueGetProperty(void *, uint32_t, void *, uint32_t *);
int32_t AudioQueueAddPropertyListener(void *, uint32_t, void (*)(void *, void *, uint32_t), void *);
int32_t AudioQueueNewInput(const struct ca_asbd *, void *, void *, void *, void *, uint32_t, void **);
static void aq_running_changed(void *ud, void *q, uint32_t property) {
    uint32_t running = 2, size = sizeof running;
    if (AudioQueueGetProperty(q, property, &running, &size) == 0) *(int *)ud = *(int *)ud * 10 + (int)running + 1;
}

static volatile int au_callbacks;
static int32_t au_render_cb(void *ctx, uint32_t *flags, const void *ts, uint32_t bus, uint32_t nframes, struct ca_abl *abl) {
    (void)flags; (void)ts; (void)bus;
    if (abl && abl->n >= 1 && abl->bufs[0].data && nframes > 0) {
        float *s = (float *)abl->bufs[0].data;
        s[0] = 0.25f;
        au_callbacks++;
    }
    *(int *)ctx = 1;
    return 0;
}

static volatile int aq_callbacks;
static void aq_out_cb(void *ud, void *q, struct ca_aqb *buf) {
    (void)q; (void)buf;
    if (ud) *(int *)ud = 1;
    aq_callbacks++;
}

typedef struct { unsigned char b[24]; } cxx_str_t;
typedef struct { void *imp; } cxx_loc_t;
void cxx_loc_ctor_name(cxx_loc_t *, const char *) __asm__("__ZNSt3__16localeC1EPKc");
_Bool cxx_loc_eq(const cxx_loc_t *, const cxx_loc_t *) __asm__("__ZNKSt3__16localeeqERKS0_");
_Bool cxx_loc_has_facet(const cxx_loc_t *, const void *) __asm__("__ZNKSt3__16locale9has_facetERNS0_2idE");
extern int cxx_ctype_id __asm__("__ZNSt3__15ctypeIcE2idE");
unsigned long cxx_next_prime(unsigned long) __asm__("__ZNSt3__112__next_primeEm");
cxx_str_t *cxx_str_assign_ch(cxx_str_t *, unsigned long, char) __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6assignEmc");
cxx_str_t *cxx_str_insert_n(cxx_str_t *, unsigned long, const char *, unsigned long) __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6insertEmPKcm");
cxx_str_t *cxx_str_replace_n(cxx_str_t *, unsigned long, unsigned long, const char *, unsigned long) __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7replaceEmmPKcm");
void cxx_str_dtor(cxx_str_t *) __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev");
unsigned int cxx_rd_call(void *) __asm__("__ZNSt3__113random_deviceclEv");
extern void *cxx_std_cout __asm__("__ZNSt3__14coutE");
extern void *cxx_std_cerr __asm__("__ZNSt3__14cerrE");
void cxx_ios_getloc(cxx_loc_t *ret, const void *ios) __asm__("__ZNKSt3__18ios_base6getlocEv");
void cxx_ios_imbue(cxx_loc_t *ret, void *ios, const cxx_loc_t *loc) __asm__("__ZNSt3__18ios_base5imbueERKNS_6localeE");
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

    /* 9. CoreAudio HAL default output device, AudioUnit render loop, and AudioQueue. */
    struct ca_addr def_out = { 0x644f7574u /* 'dOut' */, 0x676c6f62u, 0 };
    uint32_t dev_id = 0, dev_sz = sizeof dev_id;
    CHECK(AudioObjectGetPropertyData(1, &def_out, 0, 0, &dev_sz, &dev_id) == 0);
    CHECK(dev_id == 2 && dev_sz == sizeof dev_id);

    void *comp = AudioComponentFindNext(0, 0);
    CHECK(comp != 0);
    void *au = 0;
    CHECK(AudioComponentInstanceNew(comp, &au) == 0 && au != 0);
    struct ca_asbd asbd = { 48000.0, 0x6c70636du, 1, 8, 1, 8, 2, 32, 0 };
    CHECK(AudioUnitSetProperty(au, 8, 0, 0, &asbd, sizeof asbd) == 0);
    int au_ctx = 0;
    struct ca_rcb rcb = { au_render_cb, &au_ctx };
    CHECK(AudioUnitSetProperty(au, 23, 0, 0, &rcb, sizeof rcb) == 0);
    CHECK(AudioUnitInitialize(au) == 0);
    CHECK(AudioOutputUnitStart(au) == 0);
    for (int i = 0; i < 50 && au_callbacks < 2; i++) usleep(5000);
    CHECK(AudioOutputUnitStop(au) == 0);
    CHECK(AudioComponentInstanceDispose(au) == 0);
    CHECK(au_ctx == 1 && au_callbacks >= 1);

    void *aq = 0;
    int aq_ctx = 0;
    CHECK(AudioQueueNewOutput(&asbd, aq_out_cb, &aq_ctx, 0, 0, 0, &aq) == 0 && aq != 0);
    struct ca_aqb *aqb = 0;
    CHECK(AudioQueueAllocateBuffer(aq, 2048, &aqb) == 0 && aqb != 0);
    aqb->sz = 2048;
    CHECK(AudioQueueEnqueueBuffer(aq, aqb, 0, 0) == 0);
    /* SDL names the device by its UID before it starts the queue. */
    struct ca_addr dev_uid = { 0x75696420u /* 'uid ' */, 0x676c6f62u, 0 };
    const void *uid = 0;
    uint32_t uid_sz = sizeof uid;
    CHECK(AudioObjectGetPropertyData(dev_id, &dev_uid, 0, 0, &uid_sz, &uid) == 0 && uid != 0);
    CHECK(AudioQueueSetProperty(aq, 0x61716364u /* 'aqcd' */, &uid, sizeof uid) == 0);
    CHECK(AudioQueueSetProperty(aq, 0x61716364u, &uid, 4) == -66683);
    CHECK(AudioQueueSetProperty(aq, 0x3f3f3f3fu, &uid, sizeof uid) == -66684);
    uint32_t stereo[3] = { (101u << 16) | 2, 0, 0 }, layout[3] = {0}, layout_sz = sizeof layout;
    CHECK(AudioQueueSetProperty(aq, 0x6171636cu /* 'aqcl' */, stereo, sizeof stereo) == 0);
    CHECK(AudioQueueGetProperty(aq, 0x6171636cu, layout, &layout_sz) == 0 && layout[0] == stereo[0] && layout_sz == 12);
    int aq_runs = 0;
    CHECK(AudioQueueAddPropertyListener(aq, 0x6171726eu /* 'aqrn' */, aq_running_changed, &aq_runs) == 0);
    void *aq_in = 0;
    CHECK(AudioQueueNewInput(&asbd, 0, 0, 0, 0, 0, &aq_in) == -66680 && !aq_in);
    CHECK(AudioQueueStart(aq, 0) == 0);
    for (int i = 0; i < 50 && aq_callbacks < 1; i++) usleep(5000);
    CHECK(AudioQueueStop(aq, 1) == 0 && aq_runs == 21); /* running, then not */
    CHECK(AudioQueueDispose(aq, 1) == 0);
    CHECK(AudioQueueFreeBuffer(aq, aqb) == 0);
    CHECK(aq_ctx == 1 && aq_callbacks >= 1);

    /* 10. libc++ locale, __next_prime, basic_string extras, random_device. */
    cxx_loc_t l1 = { (void *)1 }, l2 = { (void *)2 }, l3 = { (void *)3 };
    cxx_loc_ctor_name(&l1, "C");
    cxx_loc_ctor_name(&l2, "en_US.UTF-8");
    cxx_loc_ctor_name(&l3, "en_US.UTF-8");
    CHECK(cxx_loc_eq(&l2, &l3) && !cxx_loc_eq(&l1, &l2)); /* equal by name */
    CHECK(cxx_loc_has_facet(&l1, &cxx_ctype_id));
    CHECK(cxx_next_prime(1) == 2 && cxx_next_prime(10) == 11 && cxx_next_prime(100) == 101);
    cxx_str_t cs = {{0}};
    cxx_str_assign_ch(&cs, 4, 'a');
    CHECK((cs.b[0] >> 1) == 4 && cs.b[1] == 'a' && cs.b[4] == 'a');
    cxx_str_insert_n(&cs, 2, "XY", 2);
    CHECK((cs.b[0] >> 1) == 6 && cs.b[1] == 'a' && cs.b[3] == 'X' && cs.b[4] == 'Y' && cs.b[5] == 'a');
    cxx_str_replace_n(&cs, 1, 4, "Z", 1);
    CHECK((cs.b[0] >> 1) == 3 && cs.b[1] == 'a' && cs.b[2] == 'Z' && cs.b[3] == 'a');
    cxx_str_dtor(&cs);
    unsigned int r1 = cxx_rd_call(0), r2 = cxx_rd_call(0);
    CHECK(r1 != 0 || r2 != 0);

    /* 11. std::__1::cout/cerr vbase layout & ios_base getloc/imbue sret ABI. */
    void **cout_vptr = *(void ***)((void *)&cxx_std_cout);
    CHECK(cout_vptr != 0 && (long)cout_vptr[-3] == 8);
    void *cout_ios = (char *)&cxx_std_cout + (long)cout_vptr[-3];
    cxx_loc_t got_loc = { (void *)0xdead }, prev_loc = { (void *)0xbeef }, first_loc = { (void *)0xf00d };
    cxx_ios_getloc(&first_loc, cout_ios);
    CHECK(first_loc.imp && first_loc.imp != (void *)0xf00d);
    cxx_ios_imbue(&prev_loc, cout_ios, &l2);
    CHECK(prev_loc.imp == first_loc.imp);
    cxx_ios_getloc(&got_loc, cout_ios);
    CHECK(got_loc.imp == l2.imp && l2.imp != first_loc.imp);
    cxx_ios_imbue(&prev_loc, cout_ios, &first_loc);
    CHECK(prev_loc.imp == l2.imp);
    CHECK(&cxx_std_cerr != 0);

    puts("c regressions ok");
    return 0;
}
