/* Wide character routines, Darwin errno translation, NULL locale_t, and mbstate_t. */
#include "darwin.h"

typedef __WCHAR_TYPE__ Wide;
typedef void *locale_t;
typedef union { char bytes[128]; long long align; } darwin_mbstate_t;

Wide *wcsncpy(Wide *, const Wide *, size_t);
Wide *wcscpy(Wide *, const Wide *);
Wide *wcsdup(const Wide *);
Wide *wcschr(const Wide *, Wide);
Wide *wcsrchr(const Wide *, Wide);
Wide *wcspbrk(const Wide *, const Wide *);
size_t wcsspn(const Wide *, const Wide *);
size_t wcscspn(const Wide *, const Wide *);
int wcscasecmp(const Wide *, const Wide *);
int wcscasecmp_l(const Wide *, const Wide *, locale_t);
int wcscoll(const Wide *, const Wide *);
double wcstod(const Wide *, Wide **);
double wcstod_l(const Wide *, Wide **, locale_t);
long wcstol(const Wide *, Wide **, int);
long wcstol_l(const Wide *, Wide **, int, locale_t);
long long wcstoll(const Wide *, Wide **, int);
unsigned long wcstoul(const Wide *, Wide **, int);
unsigned long wcstoul_l(const Wide *, Wide **, int, locale_t);
unsigned long long wcstoull(const Wide *, Wide **, int);
size_t mbrtowc(Wide *, const char *, size_t, darwin_mbstate_t *);
size_t wcrtomb(char *, Wide, darwin_mbstate_t *);
size_t wcsrtombs(char *, const Wide **, size_t, darwin_mbstate_t *);
int mbsinit(const darwin_mbstate_t *);
locale_t newlocale(int, const char *, locale_t);
void freelocale(locale_t);
char *setlocale(int, const char *);

int main(void) {
    CHECK(sizeof(Wide) == 4 && (Wide)-1 < 0);
    CHECK(sizeof(darwin_mbstate_t) == 128);

    Wide buffer[5] = {1, 2, 3, 4, 5};
    CHECK(wcsncpy(buffer, L"\u00c5x", 4) == buffer);
    CHECK(buffer[0] == 0xc5 && buffer[1] == 'x' && !buffer[2] && !buffer[3] && buffer[4] == 5);
    Wide *duplicate = wcsdup(buffer);
    CHECK(duplicate && wcschr(duplicate, L'x') == duplicate + 1);
    CHECK(wcsrchr(duplicate, L'x') == duplicate + 1);
    free(duplicate);

    CHECK(wcscasecmp(L"WAV", L"wav") == 0);
    CHECK(wcscasecmp_l(L"AbC", L"aBc", NULL) == 0);
    CHECK(wcscoll(L"abc", L"abd") < 0);
    CHECK(wcsspn(L"123abc", L"0123456789") == 3);
    CHECK(wcscspn(L"abc123", L"0123456789") == 3);
    CHECK(*wcspbrk(L"hello!", L"!?") == L'!');

    Wide *end;
    errno = 0;
    CHECK(wcstod(L"12.5x", &end) == 12.5 && *end == L'x' && errno == 0);
    CHECK(wcstol(L"-42y", &end, 10) == -42L && *end == L'y');
    CHECK(wcstoll(L"-9000000000", &end, 10) == -9000000000LL);
    CHECK(wcstoul(L"ff!", &end, 16) == 255UL && *end == L'!');
    CHECK(wcstoull(L"10000000000", &end, 10) == 10000000000ULL);

    /* Darwin allows NULL locale_t (current locale) on *_l variants. */
    CHECK(wcstod_l(L"3.25", &end, NULL) == 3.25);
    CHECK(wcstol_l(L"101", &end, 2, NULL) == 5L);
    CHECK(wcstoul_l(L"2a", &end, 16, NULL) == 42UL);
    locale_t cloc = newlocale(63, "C", NULL);
    CHECK(cloc != NULL);
    CHECK(wcstod_l(L"7.5", &end, cloc) == 7.5);
    CHECK(wcstol_l(L"-19", &end, 10, cloc) == -19L);
    CHECK(wcstoul_l(L"77", &end, 8, cloc) == 63UL);
    freelocale(cloc);

    /* Errno translation for overflow (ERANGE == 34) and invalid base (EINVAL == 22). */
    errno = 0;
    (void)wcstol(L"99999999999999999999999999999999", &end, 10);
    CHECK(errno == 34);
    errno = 0;
    (void)wcstol(L"10", &end, 99);
    CHECK(errno == 22);
    errno = 0;
    (void)wcstod(L"1e5000", &end);
    CHECK(errno == 34);

    /* 128-byte Darwin mbstate_t and EILSEQ (92 on Darwin vs 84 on Linux). */
    darwin_mbstate_t st;
    memset(&st, 0, sizeof st);
    CHECK(mbsinit(&st) != 0);
    Wide wc = 0;
    CHECK(mbrtowc(&wc, "Z", 1, &st) == 1 && wc == L'Z' && mbsinit(&st) != 0);
    char mb[8];
    CHECK(wcrtomb(mb, L'Q', &st) == 1 && mb[0] == 'Q');
    const Wide *wsrc = L"ok";
    CHECK(wcsrtombs(mb, &wsrc, sizeof mb, &st) == 2 && !strcmp(mb, "ok") && wsrc == NULL);

    if (setlocale(2 /* LC_CTYPE */, "C.UTF-8")) {
        memset(&st, 0, sizeof st);
        const char utf8_a_ring[] = "\xc3\x85";
        if (mbrtowc(&wc, utf8_a_ring, 2, &st) == 2 && wc == 0xc5) {
            memset(&st, 0, sizeof st);
            errno = 0;
            CHECK(mbrtowc(&wc, "\xff", 1, &st) == (size_t)-1);
            CHECK(errno == 92); /* Darwin EILSEQ */
        }
    }

    puts("wide libc routines ok");
    return 0;
}
