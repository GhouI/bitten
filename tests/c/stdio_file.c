/* Darwin's FILE as macOS's <stdio.h> uses it: getc_unlocked and friends are
 * inlined there and work on the structure's fields. */
#include "darwin.h"

typedef struct __sFILE {
    unsigned char *_p;
    int _r, _w;
    short _flags, _file;
    struct { unsigned char *base; int size; } _bf;
    int _lbfsize;
} FILE;
int __srget(FILE *), __swbuf(int, FILE *);
FILE *fopen(const char *, const char *);
FILE *funopen(const void *, int (*)(void *, char *, int), int (*)(void *, const char *, int),
              long (*)(void *, long, int), int (*)(void *));
FILE *popen(const char *, const char *);
int pclose(FILE *), fclose(FILE *), fflush(FILE *), fprintf(FILE *, const char *, ...), fscanf(FILE *, const char *, ...);
int feof(FILE *), ungetc(int, FILE *), fgetc(FILE *), fgetpos(FILE *, long *), fsetpos(FILE *, const long *);
char *fgetln(FILE *, size_t *);
void rewind(FILE *);
int unlink(const char *), getpid(void);
extern FILE *__stdoutp;

static int inline_getc(FILE *f) { return --f->_r < 0 ? __srget(f) : *f->_p++; }
static int inline_putc(int c, FILE *f) {
    if (--f->_w >= 0 || (f->_w >= f->_lbfsize && (char)c != '\n')) return *f->_p++ = (unsigned char)c;
    return __swbuf(c, f);
}
#define inline_feof(f) (((f)->_flags & 0x20) != 0)
#define inline_ferror(f) (((f)->_flags & 0x40) != 0)

static char sink[64];
static int sunk, closed;
static int sink_write(void *cookie, const char *p, int n) {
    CHECK(cookie == sink);
    memcpy(sink + sunk, p, (size_t)n);
    sunk += n;
    return n;
}
static int sink_close(void *cookie) { closed = cookie == sink; return 0; }

int main(void) {
    char path[64];
    snprintf(path, sizeof path, "/tmp/bitten-stdio-%d", getpid());
    FILE *f = fopen(path, "w+");
    CHECK(f && f->_file > 2 && !inline_feof(f));
    for (const char *p = "one\ntwo 7\n"; *p; p++) CHECK(inline_putc(*p, f) == *p);
    CHECK(fprintf(f, "%s", "end") == 3);
    rewind(f);
    CHECK(inline_getc(f) == 'o' && fgetc(f) == 'n' && inline_getc(f) == 'e' && inline_getc(f) == '\n');
    long at;
    CHECK(fgetpos(f, &at) == 0 && at == 4);
    size_t n;
    char *line = fgetln(f, &n);
    CHECK(line && n == 6 && !memcmp(line, "two 7\n", 6));
    CHECK(fsetpos(f, &at) == 0);
    char word[8];
    int number = 0;
    CHECK(fscanf(f, "%7s %d", word, &number) == 2 && !strcmp(word, "two") && number == 7);
    CHECK(inline_getc(f) == '\n' && inline_getc(f) == 'e' && ungetc('E', f) == 'E' && inline_getc(f) == 'E');
    CHECK(inline_getc(f) == 'n' && inline_getc(f) == 'd' && !inline_feof(f));
    CHECK(inline_getc(f) == -1 && inline_feof(f) && feof(f) && !inline_ferror(f));
    f->_flags &= ~0x60; /* clearerr_unlocked */
    CHECK(!feof(f) && inline_getc(f) == -1 && feof(f));
    CHECK(fclose(f) == 0);
    f = fopen(path, "r");
    CHECK(f && inline_putc('x', f) == -1 && inline_ferror(f) && errno == 9);
    CHECK(fclose(f) == 0 && unlink(path) == 0);
    CHECK(!fopen(path, "r") && errno == 2);

    f = funopen(sink, NULL, sink_write, NULL, sink_close);
    CHECK(f && fprintf(f, "n=%d", 5) == 3 && fflush(f) == 0 && sunk == 3 && !memcmp(sink, "n=5", 3));
    CHECK(fclose(f) == 0 && closed);
    f = popen("printf hi; exit 3", "r");
    CHECK(f && inline_getc(f) == 'h' && inline_getc(f) == 'i' && inline_getc(f) == -1);
    CHECK(pclose(f) == 3 << 8);
    CHECK(__stdoutp->_file == 1 && inline_putc('o', __stdoutp) == 'o');
    puts("k stdio_file");
    return 0;
}
