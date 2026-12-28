/* Wide string formatting, printf in a given locale, and wide-character classes. */
#include "darwin.h"

typedef __WCHAR_TYPE__ Wide;
typedef __builtin_va_list va_list;
typedef void *locale_t;
struct tm { int sec, min, hour, mday, mon, year, wday, yday, isdst; long gmtoff; char *zone; };

int swprintf(Wide *, size_t, const Wide *, ...);
int swscanf(const Wide *, const Wide *, ...);
Wide *wcstok(Wide *, const Wide *, Wide **);
size_t wcsftime(Wide *, size_t, const Wide *, const struct tm *);
int wcscmp(const Wide *, const Wide *);
int snprintf_l(char *, size_t, locale_t, const char *, ...);
int sscanf_l(const char *, locale_t, const char *, ...);
int asprintf_l(char **, locale_t, const char *, ...);
int vsprintf_l(char *, locale_t, const char *, va_list);
double strtod_l(const char *, char **, locale_t);
locale_t newlocale(int, const char *, locale_t);
char *setlocale(int, const char *);
uint32_t wctype(const char *);
int iswctype(int, uint32_t);
int __maskrune(int, unsigned long);
int __toupper(int);
int ___mb_cur_max(void);
int ___mb_cur_max_l(locale_t);
int towupper_l(int, locale_t);
size_t wcstombs_l(char *, const Wide *, size_t, locale_t);

static int format_v(char *out, const char *fmt, ...) {
    va_list ap;
    __builtin_va_start(ap, fmt);
    int r = vsprintf_l(out, NULL, fmt, ap);
    __builtin_va_end(ap);
    return r;
}

int main(void) {
    Wide w[64], word[16];
    CHECK(swprintf(w, 64, L"%ls=%d %s", L"key", 42, "text") == 11 && !wcscmp(w, L"key=42 text"));
    errno = 0;
    CHECK(swprintf(w, 4, L"%d", 123456) == -1 && errno == 84); /* EOVERFLOW */
    int n = 0;
    double d = 0;
    CHECK(swscanf(L"17 2.5 word", L"%d %lf %15ls", &n, &d, word) == 3);
    CHECK(n == 17 && d == 2.5 && !wcscmp(word, L"word"));

    Wide list[] = L"a,b,,c", *state;
    CHECK(!wcscmp(wcstok(list, L",", &state), L"a") && !wcscmp(wcstok(NULL, L",", &state), L"b"));
    CHECK(!wcscmp(wcstok(NULL, L",", &state), L"c") && !wcstok(NULL, L",", &state));
    struct tm tm = {.sec = 5, .min = 4, .hour = 3, .mday = 2, .mon = 0, .year = 126};
    CHECK(wcsftime(w, 64, L"%Y-%m-%d %H:%M:%S", &tm) == 19 && !wcscmp(w, L"2026-01-02 03:04:05"));

    char buf[64], *made;
    CHECK(snprintf_l(buf, sizeof buf, NULL, "%.2f", 1.5) == 4 && !strcmp(buf, "1.50"));
    CHECK(format_v(buf, "%d-%s", 7, "x") == 3 && !strcmp(buf, "7-x"));
    CHECK(asprintf_l(&made, NULL, "%05d", 42) == 5 && !strcmp(made, "00042"));
    free(made);
    CHECK(sscanf_l("8:9", NULL, "%d:%lf", &n, &d) == 2 && n == 8 && d == 9);
    CHECK(strtod_l("3.25", NULL, NULL) == 3.25);

    /* Past ASCII, classes and case need a UTF-8 locale. */
    CHECK(___mb_cur_max() == 1 && !__maskrune(0xe9, 0x100) && __toupper(0xe9) == 0xe9);
    locale_t utf8 = newlocale(63, "C.UTF-8", NULL);
    CHECK(utf8 && ___mb_cur_max_l(utf8) > 1 && ___mb_cur_max_l(NULL) == 1);
    CHECK(towupper_l(0xe9, utf8) == 0xc9 && towupper_l(0xe9, NULL) == 0xe9);
    CHECK(wcstombs_l(buf, L"\u00e9", sizeof buf, utf8) == 2 && !strcmp(buf, "\xc3\xa9"));
    CHECK(setlocale(0, "C.UTF-8"));
    CHECK(__maskrune(0xe9, 0x100) && __maskrune(0x3b1, 0x1000) && !__maskrune(0x3b1, 0x8000));
    CHECK(__toupper(0x3b1) == 0x391);
    CHECK(wctype("alpha") == 0x100 && wctype("alnum") == 0x500 && !wctype("nonsense"));
    CHECK(iswctype(L'7', wctype("alnum")) && !iswctype(L'7', wctype("alpha")) && iswctype(0x3b1, wctype("lower")));
    puts("ok");
    return 0;
}
