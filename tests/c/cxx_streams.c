/* Darwin libc++ ios_base (xalloc, iword/pword, iostate), basic_streambuf,
 * basic_stringbuf, basic_filebuf, stream VTTs, and formatted ostream insertion tests. */
#include "darwin.h"

extern int unlink(const char *);
extern int getpid(void);

typedef struct {
    void **vptr;
    void *loc;
    char *gbase, *gptr, *gend, *pbase, *pptr, *pend;
} Streambuf;

typedef union {
    struct { uint64_t cap, size; char *data; } l;
    struct { uint8_t tag; char data[23]; } s;
} String;

typedef struct {
    Streambuf base;
    String text;
    char *highmark;
    unsigned mode;
} Stringbuf;

typedef struct {
    uint64_t state[16];
    int64_t off;
} Position;

typedef struct {
    void *vtable;
    uint32_t flags, pad0;
    int64_t precision, width;
    uint32_t state, exceptions;
    Streambuf *rdbuf;
    void *locale;
    void *ios_tail[10];
    void *tie;
    int32_t fill;
    uint32_t pad1;
} BasicIos;

typedef struct {
    const unsigned long *vtable;
    BasicIos ios;
} TestOstream;

extern int ios_xalloc(void) __asm__("__ZNSt3__18ios_base6xallocEv");
extern void ios_init(void *, void *) __asm__("__ZNSt3__18ios_base4initEPv");
extern void ios_clear(void *, uint32_t) __asm__("__ZNSt3__18ios_base5clearEj");
extern long *ios_iword(void *, int) __asm__("__ZNSt3__18ios_base5iwordEi");
extern void **ios_pword(void *, int) __asm__("__ZNSt3__18ios_base5pwordEi");
extern void ios_dtor(void *) __asm__("__ZNSt3__18ios_baseD2Ev");

extern void sb_ctor(Streambuf *) __asm__("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEEC2Ev");
extern void sb_dtor(Streambuf *) __asm__("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEED2Ev");
extern const void *sb_vtable[] __asm__("__ZTVNSt3__115basic_streambufIcNS_11char_traitsIcEEEE");

extern void *stringbuf_vtable[] __asm__("__ZTVNSt3__115basic_stringbufIcNS_11char_traitsIcEENS_9allocatorIcEEEE");
extern void **stringstream_vtt[] __asm__("__ZTTNSt3__118basic_stringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEEE");
extern void **ostringstream_vtt[] __asm__("__ZTTNSt3__119basic_ostringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEEE");
extern void **istringstream_vtt[] __asm__("__ZTTNSt3__119basic_istringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEEE");
extern void **ofstream_vtt[] __asm__("__ZTTNSt3__114basic_ofstreamIcNS_11char_traitsIcEEEE");
extern void **ifstream_vtt[] __asm__("__ZTTNSt3__114basic_ifstreamIcNS_11char_traitsIcEEEE");
extern String stringbuf_str(const Stringbuf *) __asm__("__ZNKSt3__115basic_stringbufIcNS_11char_traitsIcEENS_9allocatorIcEEE3strEv");
extern void string_destroy(String *) __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev");

extern void filebuf_ctor(void *) __asm__("__ZNSt3__113basic_filebufIcNS_11char_traitsIcEEEC1Ev");
extern void filebuf_destroy(void *) __asm__("__ZNSt3__113basic_filebufIcNS_11char_traitsIcEEED1Ev");
extern void *filebuf_open(void *, const char *, unsigned) __asm__("__ZNSt3__113basic_filebufIcNS_11char_traitsIcEEE4openEPKcj");
extern void *filebuf_close(void *) __asm__("__ZNSt3__113basic_filebufIcNS_11char_traitsIcEEE5closeEv");
extern void ifs_open_cstr(void *, const char *, unsigned) __asm__("__ZNSt3__114basic_ifstreamIcNS_11char_traitsIcEEE4openEPKcj");

extern void *insert_double(void *, double) __asm__("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEd");
extern void *insert_float(void *, float) __asm__("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEf");
extern void *insert_ldouble(void *, long double) __asm__("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEe");
extern void *insert_bool(void *, _Bool) __asm__("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEb");
extern void *insert_int(void *, int) __asm__("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEi");
extern void *insert_short(void *, short) __asm__("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEs");
extern void *insert_ptr(void *, const void *) __asm__("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEPKv");
extern void *ostream_put(void *, char) __asm__("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE3putEc");
extern void istream_sentry(void *, void *, _Bool) __asm__("__ZNSt3__113basic_istreamIcNS_11char_traitsIcEEE6sentryC1ERS3_b");
extern const char *use_facet(const void *, const void *) __asm__("__ZNKSt3__16locale9use_facetERNS0_2idE");
extern char ctype_id[] __asm__("__ZNSt3__15ctypeIcE2idE");
extern char std_cin[] __asm__("__ZNSt3__13cinE");
extern void *std_streambuf_vt[] __asm__("__ZTVNSt3__115basic_streambufIcNS_11char_traitsIcEEEE");
extern char std_cout[] __asm__("__ZNSt3__14coutE");

#define CALL(b, slot, ret, ...) ((ret (*)(void *, ##__VA_ARGS__))(b)->vptr[slot])
#define MODE_APP 1u
#define MODE_IN  8u
#define MODE_OUT 16u

void *classic_locale(void) __asm__("__ZNSt3__16locale7classicEv");
static char capture[128];
static size_t capture_len;
static int fail_writes;

static long emit_capture(void *sb, const char *data, long n) {
    (void)sb;
    if (fail_writes || capture_len + (size_t)n >= sizeof capture) return 0;
    memcpy(capture + capture_len, data, (size_t)n);
    capture_len += (size_t)n;
    capture[capture_len] = 0;
    return n;
}

/* A stream buffer overriding only underflow(), as custom sources do. */
static char source_text[] = " \t\nword";
static int source_underflow(void *raw) {
    char **sb = raw;
    if (sb[3] == source_text + sizeof source_text - 1) return -1;
    if (!sb[3]) sb[2] = sb[3] = source_text;
    sb[4] = sb[3] + 1;
    return (unsigned char)*sb[3];
}

int main(void) {
    /* 1. ios_base::xalloc */
    int first = ios_xalloc();
    CHECK(first >= 0);
    for (int i = 1; i < 64; i++) CHECK(ios_xalloc() == first + i);

    /* 2. ios_base::iword / pword, guard after 136-byte ios_base, badbit=1 on negative index */
    uint64_t a[18] = {0}, b[18] = {0};
    a[17] = 0x1234;
    b[17] = 0x5678;
    ios_init(a, a);
    ios_init(b, b);
    CHECK(*(uint32_t *)((char *)a + 0x20) == 0);
    CHECK(*ios_iword(a, 5) == 0 && *ios_pword(a, 5) == NULL);
    *ios_iword(a, 5) = 42;
    *ios_pword(a, 5) = b;
    CHECK(*ios_iword(a, 40) == 0 && *ios_pword(a, 40) == NULL);
    CHECK(*ios_iword(a, 5) == 42 && *ios_pword(a, 5) == b);
    CHECK(*ios_iword(b, 5) == 0 && *ios_pword(b, 5) == NULL);
    /* Negative index sets badbit (0x1) and returns zeroed word */
    long *err_i = ios_iword(b, -1);
    CHECK(*err_i == 0 && (*(uint32_t *)((char *)b + 0x20) & 1u) == 1u);
    ios_dtor(a);
    ios_dtor(b);
    ios_init(a, NULL);
    CHECK(*(uint32_t *)((char *)a + 0x20) == 1u); /* badbit = 0x1 when rdbuf == NULL */
    CHECK(*ios_iword(a, 5) == 0 && *ios_pword(a, 5) == NULL);
    ios_dtor(a);
    CHECK(a[17] == 0x1234 && b[17] == 0x5678);

    /* 3. basic_streambuf lifecycle & 136-byte fpos seekoff/seekpos */
    Streambuf base_sb;
    memset(&base_sb, 0xff, sizeof base_sb);
    sb_ctor(&base_sb);
    CHECK((const void **)base_sb.vptr == sb_vtable + 2);
    CHECK(base_sb.loc && !base_sb.gbase && !base_sb.gptr && !base_sb.gend &&
          !base_sb.pbase && !base_sb.pptr && !base_sb.pend);
    char tmp[4];
    CHECK(CALL(&base_sb, 8, long, char *, long)(&base_sb, tmp, 4) == 0);
    CHECK(CALL(&base_sb, 4, Position, long, int, int)(&base_sb, 0, 0, MODE_IN).off == -1);
    CHECK(CALL(&base_sb, 5, Position, Position, int)(&base_sb, (Position){{0}, 0}, MODE_IN).off == -1);
    sb_dtor(&base_sb);

    /* 4. basic_stringbuf & stream VTTs */
    Stringbuf sbuf = {0};
    sb_ctor(&sbuf.base);
    sbuf.base.vptr = &stringbuf_vtable[2];
    sbuf.mode = MODE_IN | MODE_OUT;
    Streambuf *sb = &sbuf.base;
    const char *phrase = "abcdefghijklmnopqrstuvwxyz0123456789";
    char out[48] = {0};
    CHECK((long)ostringstream_vtt[1][-3] == 0x70);
    CHECK((long)istringstream_vtt[1][-3] == 0x78);
    CHECK((long)stringstream_vtt[2][-3] == 0x80);
    CHECK((long)stringstream_vtt[4][-3] == 0x70);
    CHECK(CALL(sb, 12, long, const char *, long)(sb, phrase, 36) == 36);
    CHECK(CALL(sb, 9, int)(sb) == 'a');
    CHECK(CALL(sb, 10, int)(sb) == 'a');
    CHECK(CALL(sb, 5, Position, Position, int)(sb, (Position){{0}, 1}, MODE_OUT).off == 1);
    CHECK(CALL(sb, 13, int, int)(sb, 'X') == 'X');
    CHECK(CALL(sb, 10, int)(sb) == 'X');
    CHECK(CALL(sb, 4, Position, long, int, int)(sb, -1, 2, MODE_IN).off == 35);
    CHECK(CALL(sb, 8, long, char *, long)(sb, out, 8) == 1 && out[0] == '9');
    CHECK(CALL(sb, 9, int)(sb) == -1);
    String text = stringbuf_str(&sbuf);
    CHECK((text.l.cap & 1) && text.l.size == 36);
    CHECK(!strcmp(text.l.data, "aXcdefghijklmnopqrstuvwxyz0123456789"));
    string_destroy(&text);
    CALL(sb, 0, void)(sb);

    /* 5. basic_filebuf & ifstream failbit=0x4 on missing file */
    CHECK((long)ofstream_vtt[1][-3] == 0x1a0);
    CHECK((long)ifstream_vtt[1][-3] == 0x1a8);
    union { unsigned char space[0x198]; Streambuf sb; } fstorage;
    sb = &fstorage.sb;
    char path[128];
    snprintf(path, sizeof path, "/tmp/bitten-cxx-streams-%d.tmp", getpid());
    unlink(path);
    filebuf_ctor(sb);
    CHECK(!filebuf_open(sb, path, MODE_IN));
    CHECK(filebuf_open(sb, path, MODE_OUT) == sb);
    CHECK(CALL(sb, 12, long, const char *, long)(sb, phrase, 36) == 36);
    CHECK(CALL(sb, 6, int)(sb) == 0);
    CHECK(filebuf_close(sb) == sb && !filebuf_close(sb));
    CHECK(filebuf_open(sb, path, MODE_IN) == sb);
    CHECK(CALL(sb, 9, int)(sb) == 'a');
    CHECK(CALL(sb, 4, Position, long, int, int)(sb, 35, 1, MODE_IN).off == 35);
    CHECK(CALL(sb, 10, int)(sb) == '9');
    CHECK(CALL(sb, 9, int)(sb) == -1);
    CHECK(CALL(sb, 4, Position, long, int, int)(sb, 0, 0, MODE_IN).off == 0);
    CHECK(CALL(sb, 8, long, char *, long)(sb, out, 39) == 36);
    CHECK(!memcmp(out, phrase, 36));
    filebuf_destroy(sb);

    /* Append + read/write switching on filebuf */
    filebuf_ctor(sb);
    CHECK(filebuf_open(sb, path, MODE_OUT | MODE_APP) == sb);
    CHECK(CALL(sb, 13, int, int)(sb, '!') == '!');
    CHECK(filebuf_close(sb) == sb);
    CHECK(filebuf_open(sb, path, MODE_IN | MODE_OUT) == sb);
    CHECK(CALL(sb, 10, int)(sb) == 'a');
    CHECK(CALL(sb, 13, int, int)(sb, 'Z') == 'Z');
    CHECK(CALL(sb, 4, Position, long, int, int)(sb, 0, 0, MODE_IN).off == 0);
    CHECK(CALL(sb, 8, long, char *, long)(sb, out, 3) == 3 && !memcmp(out, "aZc", 3));
    filebuf_destroy(sb);

    /* ifstream::open sets failbit (0x4) on nonexistent file */
    struct {
        void **vptr;
        int64_t gc;
        unsigned char fbuf[0x198];
        BasicIos ios;
    } fake_ifs;
    memset(&fake_ifs, 0, sizeof fake_ifs);
    fake_ifs.vptr = ifstream_vtt[0];
    filebuf_ctor(fake_ifs.fbuf);
    ios_init(&fake_ifs.ios, fake_ifs.fbuf);
    ifs_open_cstr(&fake_ifs, "/tmp/bitten-nonexistent-file-xyz", MODE_IN);
    CHECK((fake_ifs.ios.state & 4u) == 4u); /* failbit == 0x4 */
    ifs_open_cstr(&fake_ifs, path, MODE_IN);
    CHECK(fake_ifs.ios.state == 0u);
    filebuf_destroy(fake_ifs.fbuf);
    ios_dtor(&fake_ifs.ios);
    CHECK(unlink(path) == 0);

    /* 6. basic_ostream::operator<<(double/float/long double/bool) & flags */
    static const unsigned long stream_vt[4] = { 8 };
    void *cap_vt[13] = { 0 };
    cap_vt[12] = (void *)emit_capture;
    Streambuf cap_sb = { .vptr = cap_vt };
    TestOstream os = { stream_vt + 3, { .rdbuf = &cap_sb } };
    ios_init(&os.ios, &cap_sb);
    os.ios.fill = -1;

    capture_len = 0;
    CHECK(insert_double(&os, 123.125) == &os && !strcmp(capture, "123.125"));

    os.ios.flags = 0x814; /* showpos | internal | fixed */
    os.ios.precision = 2;
    os.ios.width = 9;
    os.ios.fill = '.';
    capture_len = 0;
    insert_float(&os, 1.25f);
    CHECK(!strcmp(capture, "+....1.25") && os.ios.width == 0);

    os.ios.flags = 0x4100; /* uppercase | scientific */
    capture_len = 0;
    insert_double(&os, 1.25);
    CHECK(!strcmp(capture, "1.25E+00"));

    /* long double precision + left alignment */
    os.ios.flags = 0x24; /* left | fixed */
    os.ios.precision = 12;
    os.ios.width = 16;
    os.ios.fill = '_';
    capture_len = 0;
    insert_ldouble(&os, 1.25L);
    CHECK(!strcmp(capture, "1.250000000000__") && os.ios.width == 0);

    /* boolalpha */
    os.ios.flags = 0x1; /* boolalpha */
    capture_len = 0;
    insert_bool(&os, 1);
    CHECK(!strcmp(capture, "true"));

    /* Integers honor base, sign, showbase, width, and fill */
    os.ios.flags = 0x0008; /* hex */
    os.ios.width = 4;
    os.ios.fill = '0';
    capture_len = 0;
    insert_int(&os, 255);
    CHECK(!strcmp(capture, "00ff") && os.ios.width == 0);
    capture_len = 0;
    insert_int(&os, -1);
    CHECK(!strcmp(capture, "ffffffff"));
    capture_len = 0;
    insert_short(&os, -1);
    CHECK(!strcmp(capture, "ffff"));
    os.ios.flags = 0x4208; /* uppercase | showbase | hex */
    capture_len = 0;
    insert_int(&os, 255);
    CHECK(!strcmp(capture, "0XFF"));
    os.ios.flags = 0x0802; /* showpos | dec */
    capture_len = 0;
    insert_int(&os, 7);
    ostream_put(&os, '!');
    CHECK(!strcmp(capture, "+7!"));
    capture_len = 0;
    insert_ptr(&os, NULL);
    CHECK(!strcmp(capture, "0x0"));

    /* Failed write sets badbit (0x1), subsequent insert sets failbit (0x4) */
    fail_writes = 1;
    capture_len = 0;
    insert_double(&os, 1.0);
    CHECK((os.ios.state & 1u) == 1u);
    fail_writes = 0;
    insert_double(&os, 2.0);
    CHECK((os.ios.state & 4u) == 4u && capture_len == 0);
    ios_clear(&os.ios, 0);

    /* std::cout has full basic_ios storage (iword/pword and width/fill safe) */
    void **cout_vptr = *(void ***)std_cout;
    void *cout_ios = std_cout + (long)cout_vptr[-3];
    *ios_iword(cout_ios, 2) = 777;
    CHECK(*ios_iword(cout_ios, 2) == 777);

    /* The input sentry skips whitespace; base uflow() and xsgetn() refill
     * through the overridden underflow() */
    void *src_vt[16];
    memcpy(src_vt, std_streambuf_vt, sizeof src_vt);
    src_vt[11] = (void *)source_underflow;
    void *src[8] = { &src_vt[2] };
    char *cin_ios = std_cin + (long)(*(void ***)std_cin)[-3];
    void *saved_buf = *(void **)(cin_ios + 0x28);
    *(void **)(cin_ios + 0x28) = src;
    void *sentry[2] = {0};
    istream_sentry(sentry, std_cin, 0);
    CHECK(*(_Bool *)sentry && *((char **)src)[3] == 'w');
    char word[8] = {0};
    CHECK(((long (*)(void *, char *, long))src_vt[10])(src, word, 7) == 4 && !strcmp(word, "word"));
    istream_sentry(sentry, std_cin, 0);
    CHECK(!*(_Bool *)sentry && (*(uint32_t *)(cin_ios + 0x20) & 2u));
    ios_clear(cin_ios, 0);
    *(void **)(cin_ios + 0x28) = saved_buf;

    /* The inline ctype<char>::is() reads __tab_ at offset 16 */
    const uint32_t *table = *(const uint32_t **)(use_facet(classic_locale(), ctype_id) + 16);
    CHECK((table[' '] & 0x4000u) && !(table['w'] & 0x4000u) && (table['7'] & 0x400u));

    puts("cxx streams ok");
    return 0;
}
