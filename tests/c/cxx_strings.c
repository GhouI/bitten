/* Darwin libc++ ABI v1 string, wide-string, numeric conversion, to_string, and __sort tests. */
#include "darwin.h"

typedef union {
    struct { uint64_t cap, size; char *data; } l;
    struct { uint8_t tag; char data[23]; } s;
} CxxString;

typedef __WCHAR_TYPE__ Wide;
typedef union {
    struct { uint64_t cap, size; Wide *data; } l;
    struct { uint8_t tag; Wide data[5]; } s;
} CxxWString;

#define STR "__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE"
#define CSTR "__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE"
#define WSTR "__ZNSt3__112basic_stringIwNS_11char_traitsIwEENS_9allocatorIwEEE"
#define NUM_ARG "ERKNS_12basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEEPm"

extern void str_init(CxxString *, const char *, size_t) __asm__(STR "6__initEPKcm");
extern void str_dtor(CxxString *) __asm__(STR "D1Ev");
extern const char *str_at_c(const CxxString *, size_t) __asm__(CSTR "2atEm");
extern char *str_at(CxxString *, size_t) __asm__(STR "2atEm");
extern CxxString *str_append_fill(CxxString *, size_t, char) __asm__(STR "6appendEmc");
extern CxxString *str_insert_cstr(CxxString *, size_t, const char *) __asm__(STR "6insertEmPKc");
extern CxxString *str_insert_n(CxxString *, size_t, const char *, size_t) __asm__(STR "6insertEmPKcm");
extern size_t str_find_ch(const CxxString *, char, size_t) __asm__(CSTR "4findEcm");
extern size_t str_find_n(const CxxString *, const char *, size_t, size_t) __asm__(CSTR "4findEPKcmm");
extern size_t str_find_cstr(const CxxString *, const char *, size_t) __asm__(CSTR "4findEPKcm");
extern size_t str_rfind_ch(const CxxString *, char, size_t) __asm__(CSTR "5rfindEcm");
extern size_t str_rfind_n(const CxxString *, const char *, size_t, size_t) __asm__(CSTR "5rfindEPKcmm");
extern size_t str_rfind_cstr(const CxxString *, const char *, size_t) __asm__(CSTR "5rfindEPKcm");
extern int str_cmp_cstr(const CxxString *, const char *) __asm__(CSTR "7compareEPKc");
extern int str_cmp_sub(const CxxString *, size_t, size_t, const char *) __asm__(CSTR "7compareEmmPKc");
extern int str_cmp_sub_n(const CxxString *, size_t, size_t, const char *, size_t) __asm__(CSTR "7compareEmmPKcm");

extern int cxx_stoi(const CxxString *, size_t *, int) __asm__("__ZNSt3__14stoi" NUM_ARG "i");
extern long cxx_stol(const CxxString *, size_t *, int) __asm__("__ZNSt3__14stol" NUM_ARG "i");
extern long long cxx_stoll(const CxxString *, size_t *, int) __asm__("__ZNSt3__15stoll" NUM_ARG "i");
extern unsigned long cxx_stoul(const CxxString *, size_t *, int) __asm__("__ZNSt3__15stoul" NUM_ARG "i");
extern unsigned long long cxx_stoull(const CxxString *, size_t *, int) __asm__("__ZNSt3__16stoull" NUM_ARG "i");
extern float cxx_stof(const CxxString *, size_t *) __asm__("__ZNSt3__14stof" NUM_ARG);
extern double cxx_stod(const CxxString *, size_t *) __asm__("__ZNSt3__14stod" NUM_ARG);
extern long double cxx_stold(const CxxString *, size_t *) __asm__("__ZNSt3__15stold" NUM_ARG);

extern CxxString to_str_i(int) __asm__("__ZNSt3__19to_stringEi");
extern CxxString to_str_u(unsigned) __asm__("__ZNSt3__19to_stringEj");
extern CxxString to_str_l(long) __asm__("__ZNSt3__19to_stringEl");
extern CxxString to_str_ul(unsigned long) __asm__("__ZNSt3__19to_stringEm");
extern CxxString to_str_ll(long long) __asm__("__ZNSt3__19to_stringEx");
extern CxxString to_str_ull(unsigned long long) __asm__("__ZNSt3__19to_stringEy");
extern CxxString to_str_d(double) __asm__("__ZNSt3__19to_stringEd");

extern void wstr_init_n(CxxWString *, const Wide *, size_t) __asm__(WSTR "6__initEPKwm");
extern CxxWString *wstr_assign_cstr(CxxWString *, const Wide *) __asm__(WSTR "6assignEPKw");
extern CxxWString *wstr_assign_n(CxxWString *, const Wide *, size_t) __asm__(WSTR "6assignEPKwm");
extern CxxWString *wstr_assign_str(CxxWString *, const CxxWString *) __asm__(WSTR "aSERKS5_");
extern void wstr_copy(CxxWString *, const CxxWString *) __asm__(WSTR "C1ERKS5_");
extern void wstr_dtor(CxxWString *) __asm__(WSTR "D1Ev");
extern CxxWString *wstr_append_cstr(CxxWString *, const Wide *) __asm__(WSTR "6appendEPKw");
extern CxxWString *wstr_append_n(CxxWString *, const Wide *, size_t) __asm__(WSTR "6appendEPKwm");
extern CxxWString *wstr_append_fill(CxxWString *, size_t, Wide) __asm__(WSTR "6appendEmw");
extern void wstr_push_back(CxxWString *, Wide) __asm__(WSTR "9push_backEw");
extern void wstr_resize(CxxWString *, size_t, Wide) __asm__(WSTR "6resizeEmw");
extern CxxWString *wstr_erase(CxxWString *, size_t, size_t) __asm__(WSTR "5eraseEmm");

extern void sort_int(int *, int *, void *) __asm__("__ZNSt3__16__sortIRNS_6__lessIiiEEPiEEvT0_S5_T_");
extern void sort_long(long *, long *, void *) __asm__("__ZNSt3__16__sortIRNS_6__lessIllEEPlEEvT0_S5_T_");
extern void sort_dbl(double *, double *, void *) __asm__("__ZNSt3__16__sortIRNS_6__lessIddEEPdEEvT0_S5_T_");

static const char *s_cstr(const CxxString *s) {
    return (s->s.tag & 1) ? s->l.data : s->s.data;
}
static size_t s_len(const CxxString *s) {
    return (s->s.tag & 1) ? (size_t)s->l.size : (size_t)(s->s.tag >> 1);
}
static int check_to_string(CxxString got, const char *expected) {
    int ok = s_len(&got) == strlen(expected) && !strcmp(s_cstr(&got), expected);
    str_dtor(&got);
    return ok;
}

int main(void) {
    const size_t npos = (size_t)-1;
    CxxString s;

    /* basic_string::at (short & long, const & mutable) */
    str_init(&s, "abc", 3);
    CHECK(*str_at_c(&s, 1) == 'b');
    *str_at(&s, 1) = 'x';
    CHECK(*str_at_c(&s, 1) == 'x');
    str_dtor(&s);

    const char long_data[] = "012345678901234567890123456789";
    str_init(&s, long_data, sizeof long_data - 1);
    CHECK(*str_at_c(&s, 24) == '4');
    *str_at(&s, 29) = 'y';
    CHECK(*str_at_c(&s, 29) == 'y');
    str_dtor(&s);

    /* basic_string::append(size_t, char): SSO -> long transition + NULs */
    str_init(&s, "abc", 3);
    CHECK(str_append_fill(&s, 0, 'z') == &s && s.s.tag == 6);
    CHECK(str_append_fill(&s, 2, 'x') == &s);
    CHECK(s.s.tag == 10 && !memcmp(s.s.data, "abcxx", 6));
    CHECK(str_append_fill(&s, 30, '\0') == &s);
    CHECK((s.l.cap & 1) == 1 && s.l.size == 35);
    CHECK(!memcmp(s.l.data, "abcxx", 5));
    for (unsigned i = 5; i <= 35; i++) CHECK(s.l.data[i] == 0);
    CHECK(str_append_fill(&s, 1, 'y') == &s);
    CHECK(s.l.size == 36 && s.l.data[35] == 'y' && s.l.data[36] == 0);
    str_dtor(&s);

    /* basic_string::find & rfind (char, C-str, ptr+len, embedded NUL, empty) */
    str_init(&s, "A\0BA", 4);
    CHECK(str_find_ch(&s, 'A', 0) == 0);
    CHECK(str_find_ch(&s, 'A', 1) == 3);
    CHECK(str_find_ch(&s, '\0', 0) == 1);
    CHECK(str_find_ch(&s, '\0', 2) == npos);
    CHECK(str_find_ch(&s, 'A', 4) == npos);
    CHECK(str_find_ch(&s, 'A', npos) == npos);
    CHECK(str_find_n(&s, "\0B", 0, 2) == 1);
    CHECK(str_find_n(&s, "", 4, 0) == 4 && str_find_n(&s, "", 5, 0) == npos);
    CHECK(str_find_cstr(&s, "BA", 0) == 2);
    str_dtor(&s);

    str_init(&s, "abcab\0a", 7);
    CHECK(str_rfind_ch(&s, 'a', npos) == 6);
    CHECK(str_rfind_ch(&s, 'a', 5) == 3);
    CHECK(str_rfind_ch(&s, 'a', 0) == 0);
    CHECK(str_rfind_ch(&s, 'b', 0) == npos);
    CHECK(str_rfind_ch(&s, '\0', npos) == 5);
    CHECK(str_rfind_ch(&s, 'q', npos) == npos);
    CHECK(str_rfind_cstr(&s, "ab", npos) == 3);
    CHECK(str_rfind_cstr(&s, "ab", 2) == 0);
    CHECK(str_rfind_n(&s, "b\0a", npos, 3) == 4);
    CHECK(str_rfind_n(&s, "", 3, 0) == 3 && str_rfind_n(&s, "", npos, 0) == 7);
    str_dtor(&s);

    str_init(&s, "", 0);
    CHECK(str_rfind_ch(&s, '\0', npos) == npos);
    CHECK(str_rfind_n(&s, "", npos, 0) == 0);
    str_dtor(&s);

    /* basic_string::compare */
    str_init(&s, "cat", 3);
    CHECK(str_cmp_cstr(&s, "cat") == 0);
    CHECK(str_cmp_cstr(&s, "ca") > 0 && str_cmp_cstr(&s, "dog") < 0);
    CHECK(str_cmp_sub(&s, 1, 9, "at") == 0 && str_cmp_sub(&s, 3, 9, "") == 0);
    str_dtor(&s);
    str_init(&s, "abcdefghijklmnopqrstuvwxy\0z", 27);
    CHECK(str_cmp_sub_n(&s, 24, 91, "y\0z", 3) == 0);
    CHECK(str_cmp_sub_n(&s, 24, 91, "y\0a", 3) > 0);
    str_dtor(&s);

    /* basic_string::insert with self-aliasing and SSO->long growth */
    str_init(&s, "ac", 2);
    CHECK(str_insert_cstr(&s, 1, "b") == &s && !strcmp(s.s.data, "abc"));
    CHECK(str_insert_cstr(&s, 3, s.s.data) == &s && !strcmp(s.s.data, "abcabc"));
    CHECK(str_insert_cstr(&s, 0, "01234567890123456789") == &s);
    CHECK((s.s.tag & 1) && s.l.size == 26 && !strcmp(s.l.data, "01234567890123456789abcabc"));
    /* Self-insert on long string forcing reallocation */
    CHECK(str_insert_n(&s, 10, s.l.data, s.l.size) == &s);
    CHECK(s.l.size == 52 && !memcmp(s.l.data + 10, "01234567890123456789abcabc", 26));
    str_dtor(&s);

    /* Numeric conversions: stoi, stol, stoll, stoul, stoull, stof, stod, stold */
    CxxString na, nb, nc, nd;
    str_init(&na, "  -0xFFwav", 10);
    str_init(&nb, "1234567890123", 13);
    str_init(&nc, "18446744073709551615!", 21);
    str_init(&nd, "42.5Hz", 6);
    size_t used = 0;
    CHECK(cxx_stoi(&na, &used, 0) == -255 && used == 7);
    CHECK(cxx_stol(&na, NULL, 0) == -255L);
    CHECK(cxx_stoll(&nb, &used, 10) == 1234567890123LL && used == 13);
    CHECK(cxx_stoul(&nb, NULL, 10) == 1234567890123UL);
    CHECK(cxx_stoull(&nc, &used, 10) == 18446744073709551615ULL && used == 20);
    CHECK(cxx_stof(&nd, &used) == 42.5f && used == 4);
    CHECK(cxx_stod(&nd, &used) == 42.5 && used == 4);
    CHECK(cxx_stold(&nd, &used) == 42.5L && used == 4);
    str_dtor(&na); str_dtor(&nb); str_dtor(&nc); str_dtor(&nd);

    /* to_string (24-byte sret ABI) */
    CHECK(check_to_string(to_str_i(-2147483647 - 1), "-2147483648"));
    CHECK(check_to_string(to_str_u(4294967295U), "4294967295"));
    CHECK(check_to_string(to_str_l(-9223372036854775807L - 1), "-9223372036854775808"));
    CHECK(check_to_string(to_str_ul(18446744073709551615UL), "18446744073709551615"));
    CHECK(check_to_string(to_str_ll(-1LL), "-1"));
    CHECK(check_to_string(to_str_ull(0ULL), "0"));
    CHECK(check_to_string(to_str_d(1.5), "1.500000"));

    /* basic_string<wchar_t> ABI v1 */
    CxxWString orig = {{0}}, clone;
    CHECK(wstr_assign_cstr(&orig, L"chat") == &orig);
    CHECK(orig.s.tag == 8 && orig.s.data[4] == 0);
    CHECK(wstr_assign_cstr(&orig, L"albatross") == &orig);
    CHECK((orig.l.cap & 1) && orig.l.size == 9 && orig.l.data[9] == 0);
    CHECK(!memcmp(orig.l.data, L"albatross", sizeof L"albatross"));
    wstr_copy(&clone, &orig);
    CHECK(clone.l.data != orig.l.data && clone.l.size == 9);
    CHECK(!memcmp(orig.l.data, clone.l.data, sizeof L"albatross"));
    CHECK(wstr_assign_n(&orig, orig.l.data + 4, 5) == &orig);
    CHECK(orig.l.size == 5 && !memcmp(orig.l.data, L"tross", sizeof L"tross"));
    CHECK(wstr_assign_str(&clone, &clone) == &clone && clone.l.size == 9);
    wstr_assign_str(&clone, &orig);
    CHECK(clone.l.size == 5 && !memcmp(clone.l.data, L"tross", sizeof L"tross"));
    CHECK(wstr_append_cstr(&clone, L" 4") == &clone && clone.l.size == 7);
    CHECK(wstr_append_n(&clone, clone.l.data, 7) == &clone && clone.l.size == 14);
    CHECK(!memcmp(clone.l.data, L"tross 4tross 4", sizeof L"tross 4tross 4"));
    CHECK(wstr_append_fill(&clone, 2, L'!') == &clone && clone.l.size == 16);
    wstr_push_back(&clone, L'?');
    CHECK(clone.l.size == 17 && clone.l.data[16] == L'?' && clone.l.data[17] == 0);
    wstr_erase(&clone, 5, 10);
    CHECK(clone.l.size == 7 && !memcmp(clone.l.data, L"tross!?", sizeof L"tross!?"));
    wstr_resize(&clone, 4, L'x');
    CHECK(clone.l.size == 4 && !memcmp(clone.l.data, L"tros", sizeof L"tros"));
    wstr_dtor(&clone);
    wstr_dtor(&orig);
    wstr_init_n(&orig, L"wide", 4);
    CHECK(!(orig.s.tag & 1) && orig.s.tag == 8 && !memcmp(orig.s.data, L"wide", sizeof L"wide"));
    wstr_dtor(&orig);

    /* __sort specializations */
    int ia[] = { 2147483647, 42, 0, -3, -2147483647 - 1, 42 };
    const int iexp[] = { -2147483647 - 1, -3, 0, 42, 42, 2147483647 };
    sort_int(ia, ia + 6, NULL);
    CHECK(!memcmp(ia, iexp, sizeof ia));
    sort_int(ia, ia, NULL);
    CHECK(!memcmp(ia, iexp, sizeof ia));
    long la[] = { 10L, -5L, 0L };
    const long lexp[] = { -5L, 0L, 10L };
    sort_long(la, la + 3, NULL);
    CHECK(!memcmp(la, lexp, sizeof la));
    double da[] = { 3.5, -1.25, 0.0, 2.0 };
    const double dexp[] = { -1.25, 0.0, 2.0, 3.5 };
    sort_dbl(da, da + 4, NULL);
    CHECK(!memcmp(da, dexp, sizeof da));

    puts("cxx strings ok");
    return 0;
}
