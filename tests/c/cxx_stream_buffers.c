#include "darwin.h"
int unlink(const char *);
int getpid(void);
int snprintf(char *, size_t, const char *, ...);

typedef struct {
    void **vptr;
    void *loc;
    char *gbase, *gptr, *gend, *pbase, *pptr, *pend;
} Streambuf;
typedef union {
    struct { uint64_t capacity, size; char *data; } l;
    struct { uint8_t tag; char data[23]; } s;
} String;
typedef struct {
    Streambuf base;
    String text;
    char *highmark;
    unsigned mode;
} Stringbuf;
typedef struct { uint64_t state[16]; long off; } Position;
extern void *stringbuf_vtable[] __asm__("__ZTVNSt3__115basic_stringbufIcNS_11char_traitsIcEENS_9allocatorIcEEEE");
extern void **stringstream_vtt[] __asm__("__ZTTNSt3__118basic_stringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEEE");
extern void **ostringstream_vtt[] __asm__("__ZTTNSt3__119basic_ostringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEEE");
extern void **istringstream_vtt[] __asm__("__ZTTNSt3__119basic_istringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEEE");
extern void **ofstream_vtt[] __asm__("__ZTTNSt3__114basic_ofstreamIcNS_11char_traitsIcEEEE");
String stringbuf_str(const Stringbuf *) __asm__("__ZNKSt3__115basic_stringbufIcNS_11char_traitsIcEENS_9allocatorIcEEE3strEv");
void string_destroy(String *) __asm__("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev");
void filebuf_ctor(void *) __asm__("__ZNSt3__113basic_filebufIcNS_11char_traitsIcEEEC1Ev");
void filebuf_destroy(void *) __asm__("__ZNSt3__113basic_filebufIcNS_11char_traitsIcEEED1Ev");
void *filebuf_open(void *, const char *, unsigned) __asm__("__ZNSt3__113basic_filebufIcNS_11char_traitsIcEEE4openEPKcj");
void *filebuf_close(void *) __asm__("__ZNSt3__113basic_filebufIcNS_11char_traitsIcEEE5closeEv");

#define CALL(b, slot, ret, ...) ((ret (*)(void *, ##__VA_ARGS__))(b)->vptr[slot])
#define IN 8
#define OUT 16
int main(void) {
    Stringbuf s = {0};
    s.base.vptr = &stringbuf_vtable[2];
    s.mode = IN | OUT;
    Streambuf *sb = &s.base;
    const char *phrase = "abcdefghijklmnopqrstuvwxyz0123456789";
    char out[48] = {0};
    CHECK((long)ostringstream_vtt[1][-3] == 0x70);
    CHECK((long)istringstream_vtt[1][-3] == 0x78);
    CHECK((long)stringstream_vtt[2][-3] == 0x80);
    CHECK((long)stringstream_vtt[4][-3] == 0x70);
    CHECK(CALL(sb, 12, long, const char *, long)(sb, phrase, 36) == 36);
    CHECK(CALL(sb, 9, int)(sb) == 'a');
    CHECK(CALL(sb, 10, int)(sb) == 'a');
    CHECK(CALL(sb, 5, Position, Position, int)(sb, (Position){{0}, 1}, OUT).off == 1);
    CHECK(CALL(sb, 13, int, int)(sb, 'X') == 'X');
    CHECK(CALL(sb, 10, int)(sb) == 'X');
    CHECK(CALL(sb, 4, Position, long, int, int)(sb, -1, 2, IN).off == 35);
    CHECK(CALL(sb, 8, long, char *, long)(sb, out, 8) == 1 && out[0] == '9');
    CHECK(CALL(sb, 9, int)(sb) == -1);
    String text = stringbuf_str(&s);
    CHECK((text.l.capacity & 1) && text.l.size == 36);
    CHECK(!strcmp(text.l.data, "aXcdefghijklmnopqrstuvwxyz0123456789"));
    string_destroy(&text);
    CALL(sb, 0, void)(sb);

    CHECK((long)ofstream_vtt[1][-3] == 0x1a0);
    union { unsigned char space[0x198]; Streambuf sb; } storage;
    sb = &storage.sb;
    char path[128];
    snprintf(path, sizeof path, "/tmp/bitten-cxx-stream-buffers-%d.tmp", getpid());
    unlink(path);
    filebuf_ctor(sb);
    CHECK(!filebuf_open(sb, path, IN));
    CHECK(filebuf_open(sb, path, OUT) == sb);
    CHECK(CALL(sb, 12, long, const char *, long)(sb, phrase, 36) == 36);
    CHECK(CALL(sb, 6, int)(sb) == 0);
    CHECK(filebuf_close(sb) == sb && !filebuf_close(sb));
    CHECK(filebuf_open(sb, path, IN) == sb);
    CHECK(CALL(sb, 9, int)(sb) == 'a');
    CHECK(CALL(sb, 4, Position, long, int, int)(sb, 35, 1, IN).off == 35);
    CHECK(CALL(sb, 10, int)(sb) == '9');
    CHECK(CALL(sb, 9, int)(sb) == -1);
    CHECK(CALL(sb, 4, Position, long, int, int)(sb, 0, 0, IN).off == 0);
    CHECK(CALL(sb, 8, long, char *, long)(sb, out, 39) == 36);
    CHECK(!memcmp(out, phrase, 36));
    filebuf_destroy(sb);
    filebuf_ctor(sb);
    CHECK(filebuf_open(sb, path, OUT | 1) == sb);
    CHECK(CALL(sb, 13, int, int)(sb, '!') == '!');
    CHECK(filebuf_close(sb) == sb);
    CHECK(filebuf_open(sb, path, IN) == sb);
    CHECK(CALL(sb, 4, Position, long, int, int)(sb, -1, 2, IN).off == 36);
    CHECK(CALL(sb, 10, int)(sb) == '!');
    filebuf_destroy(sb);
    CHECK(unlink(path) == 0);
    puts("Darwin libc++ string/file streaming ok");
    return 0;
}
