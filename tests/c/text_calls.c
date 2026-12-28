/* Message catalogs, vis, and formats and patterns in a locale. */
#include "darwin.h"

char *vis(char *, int, int, int), *strcpy(char *, const char *);
int strvis(char *, const char *, int), strunvis(char *, const char *), strvisx(char *, const char *, size_t, int);
void *catopen(const char *, int);
char *catgets(void *, int, int, const char *);
int catclose(void *), open(const char *, int, ...), close(int), unlink(const char *), mkstemp(char *), setenv(const char *, const char *, int);
ssize_t write(int, const void *, size_t);
extern const char _c_locale[];
void *newlocale(int, const char *, void *), *duplocale(void *);
int freelocale(void *);
int snprintf_l(char *, size_t, void *, const char *, ...);
double strtod_l(const char *, char **, void *);
ssize_t strfmon_l(char *, size_t, void *, const char *, ...);
int regcomp_l(void *, const char *, int, void *), regexec(const void *, const char *, size_t, void *, int);
void regfree(void *);
int fprintf_l(void *, void *, const char *, ...);
void *fopen(const char *, const char *), *fmemopen(void *, size_t, const char *);
int fclose(void *);

#define BE(n) (unsigned char)((unsigned)(n) >> 24), (unsigned char)((n) >> 16), (unsigned char)((n) >> 8), (unsigned char)(n)
static const unsigned char catalog[] = {
    BE(0xff88ff89), BE(2), BE(0), BE(24), BE(24 + 36),
    BE(1), BE(2), BE(0), BE(4), BE(1), BE(2),              /* sets 1 (two messages) and 4 (one) */
    BE(1), BE(6), BE(0), BE(7), BE(4), BE(6), BE(1), BE(5), BE(10),
    'h', 'e', 'l', 'l', 'o', 0, 't', 'w', 'o', 0, 'f', 'o', 'u', 'r', 0,
};

int main(void) {
    char path[] = "/tmp/catalog.XXXXXX", out[128];
    int fd = mkstemp(path);
    CHECK(write(fd, catalog, sizeof catalog) == sizeof catalog && !close(fd));
    void *c = catopen(path, 0);
    CHECK(c != (void *)-1);
    CHECK(!strcmp(catgets(c, 1, 1, "x"), "hello") && !strcmp(catgets(c, 1, 7, "x"), "two") && !strcmp(catgets(c, 4, 1, "x"), "four"));
    CHECK(!strcmp(catgets(c, 1, 2, "x"), "x") && errno == 91 && !strcmp(catgets(c, 2, 1, "x"), "x"));
    CHECK(!catclose(c));
    /* found by name: %N in the first of two places that has it */
    setenv("NLSPATH", "/tmp/none/%L/%N.cat:/tmp/%N", 1);
    c = catopen(path + 5, 0);
    CHECK(c != (void *)-1 && !strcmp(catgets(c, 4, 1, "x"), "four") && !catclose(c));
    CHECK(!unlink(path) && catopen(path, 0) == (void *)-1 && errno == 2);
    CHECK(!strcmp(catgets((void *)-1, 1, 1, "x"), "x") && catclose((void *)-1) == -1);

    enum { OCTAL = 1, CSTYLE = 2, WHITE = 0x1c, NOSLASH = 0x40 };
    CHECK(strvis(out, "a\\b\001\x7f\xe9 \n", 0) == 16 && !strcmp(out, "a\\\\b\\^A\\^?\\M-i \n"));
    CHECK(strvis(out, "a b\n\t", CSTYLE | WHITE) == 8 && !strcmp(out, "a\\sb\\n\\t"));
    CHECK(strvis(out, "\x81 \xa0", OCTAL) == 9 && !strcmp(out, "\\201 \\240"));
    CHECK(strvisx(out, "\0001\0", 3, CSTYLE) == 7 && !strcmp(out, "\\0001\\0"));
    CHECK(*vis(out, 'x', 0, 0) == 0 && !strcmp(out, "x"));
    char all[256], coded[1100], back[1100];
    for (int i = 0; i < 255; i++) all[i] = (char)(i + 1);
    all[255] = 0;
    static const int flags[] = {0, OCTAL, CSTYLE, WHITE, CSTYLE | WHITE, 0x100};
    for (int i = 0; i < 6; i++) CHECK(strvis(coded, all, flags[i]) > 255 && strunvis(back, coded) == 255 && !strcmp(back, all));
    CHECK(strunvis(back, "\\q") == -1);

    /* The C locale as an object of its own, whatever the program's is. */
    void *l = (void *)_c_locale;
    CHECK(snprintf_l(out, sizeof out, l, "%.2f", 1.5) == 4 && !strcmp(out, "1.50") && strtod_l("2.25", NULL, l) == 2.25);
    void *copy = duplocale(l);
    CHECK(copy && !freelocale(copy));
    CHECK(strfmon_l(out, sizeof out, l, "[%!.2n|%!.1n]", 1234.5, 2.25) > 0 && !strcmp(out, "[1234.50|2.2]"));
    char regex[32];
    CHECK(!regcomp_l(regex, "^[a-c]+$", 1, l) && !regexec(regex, "abc", 0, NULL, 0) && regexec(regex, "abd", 0, NULL, 0) == 1);
    regfree(regex);
    void *f = fmemopen(out, sizeof out, "w");
    CHECK(fprintf_l(f, l, "%s %.1f", "n", 0.5) == 5 && !fclose(f) && !strcmp(out, "n 0.5"));
    return 0;
}
