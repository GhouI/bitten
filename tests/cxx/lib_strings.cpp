// The C++ library's strings, number conversions, error categories, sorting and
// regular expression support.
#include "ios.h"

extern "C" {
void *__cxa_vec_new(size_t, size_t, size_t, void *(*)(void *), void (*)(void *));
void __cxa_vec_delete(void *, size_t, size_t, void (*)(void *));
}
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

namespace std {
inline namespace __1 {
int stoi(const string &, size_t *, int);
int stoi(const wstring &, size_t *, int);
unsigned long stoul(const string &, size_t *, int);
double stod(const string &, size_t *);
string to_string(double);
wstring to_wstring(int);
size_t __next_prime(size_t);
void *align(size_t, size_t, void *&, size_t &);
string __get_collation_name(const char *);
ctype_base::mask __get_classname(const char *, bool);
template <class, class> struct __less;
template <class Compare, class I> void __sort(I, I, Compare);
extern template void __sort<__less<int, int> &, int *>(int *, int *, __less<int, int> &);
template <class T, class U> struct __less {
    bool operator()(const T &a, const U &b) const { return a < b; }
};
}
}
using namespace std;

template <class E, class F> static string caught(F f) {
    try {
        f();
    } catch (E &e) {
        return e.what();
    }
    return "nothing";
}

static void strings() {
    static_assert(sizeof(string) == 24 && sizeof(wstring) == 24);
    string s("short");
    CHECK(s.size() == 5 && s.capacity() == 22);
    s.append(" but growing past the small buffer");
    CHECK(s.size() == 39 && s.capacity() >= 39 && s.c_str()[39] == 0);
    CHECK(s.find("growing", 0) == 10 && s.rfind('b', string::npos) == 33 && s.find('z', 0) == string::npos);
    CHECK(s.find_first_of("xyz", 0, 3) == string::npos && s.find_last_of("aeiou", string::npos, 5) == 37);
    s.erase(5);
    CHECK(s == string("short"));
    s.insert(0, "a ").replace(2, 5, "long", 4).insert(6, 3, '!');
    CHECK(s == string("a long!!!") && s.compare("a long!!!") == 0 && s.compare("a lonh") < 0);
    s.append(s.data() + 2, 4); // from itself
    CHECK(s == string("a long!!!long"));
    s.insert(1, s.c_str() + 2, 11);
    CHECK(s == string("along!!!long long!!!long"));
    for (int i = 0; i < 1000; i++) s.push_back((char)('a' + i % 26));
    CHECK(s.size() == 1024 && s[1023] == 'l');
    s.resize(3);
    s.shrink_to_fit();
    CHECK(s.capacity() == 22 && s == string("alo"));
    string copy(s), part(s, 1, 9);
    CHECK(copy == s && part == string("lo"));
    CHECK(caught<out_of_range>([&] { s.at(3); }) == string("basic_string"));
    CHECK(caught<out_of_range>([&] { s.erase(4); }) == string("basic_string"));
    CHECK(caught<length_error>([&] { s.reserve((size_t)-1); }) == string("basic_string"));

    wstring w(L"wide");
    w.append(L" and long enough to allocate");
    CHECK(w.size() == 32 && w.find(L'l', 0) == 9 && w.compare(L"wide") > 0);
    w.erase(4).insert(0, 2, L'\u00e9');
    CHECK(w == wstring(L"\u00e9\u00e9wide"));
}

static void numbers() {
    CHECK(to_string(-42) == string("-42") && to_string(18446744073709551615ull) == string("18446744073709551615"));
    CHECK(to_string(1.5) == string("1.500000") && to_wstring(7) == wstring(L"7"));
    size_t used = 0;
    CHECK(stoi(string("  -12xyz"), &used, 10) == -12 && used == 5);
    CHECK(stoi(string("0x1f"), nullptr, 0) == 31 && stoi(wstring(L"77"), nullptr, 8) == 63);
    CHECK(stod(string("2.5e3 "), &used) == 2500 && used == 5);
    CHECK(caught<invalid_argument>([] { stoi(string("none"), nullptr, 10); }) == string("stoi: no conversion"));
    CHECK(caught<out_of_range>([] { stoi(string("99999999999"), nullptr, 10); }) == string("stoi: out of range"));
    CHECK(caught<out_of_range>([] { stoul(string("99999999999999999999"), nullptr, 10); }) == string("stoul: out of range"));
}

static void errors() {
    error_code none, missing(ENOENT, generic_category()), busy(EBUSY, system_category());
    CHECK(!none && missing && missing.message() == string("No such file or directory"));
    CHECK(!strcmp(generic_category().name(), "generic") && !strcmp(system_category().name(), "system"));
    CHECK(!strcmp(iostream_category().name(), "iostream") && !strcmp(future_category().name(), "future"));
    CHECK(system_category().default_error_condition(EBUSY).category() == generic_category());
    CHECK(generic_category().equivalent(busy, EBUSY) == false && system_category().equivalent(busy, EBUSY));
    CHECK(caught<system_error>([&] { throw system_error(missing, "open"); }) == string("open: No such file or directory"));
    CHECK(caught<runtime_error>([&] { throw system_error(missing); }) == string("No such file or directory"));
    try {
        __throw_system_error(EPERM, "chown");
    } catch (system_error &e) {
        CHECK(e.code().value() == EPERM && e.code().category() == system_category());
    }
    CHECK(caught<system_error>([] { throw ios_base::failure("bad stream", error_code(1, iostream_category())); }) ==
          string("bad stream: unspecified iostream_category error"));
}

static int alive, made, limit;
static void sorting() {
    static int a[5000];
    __less<int, int> less;
    for (int shape = 0; shape < 4; shape++) {
        unsigned r = 1;
        long sum = 0, after = 0;
        for (int i = 0; i < 5000; i++) {
            r = r * 1103515245 + 12345;
            a[i] = shape == 0 ? (int)(r >> 8) : shape == 1 ? i : shape == 2 ? -i : i % 3;
            sum += a[i];
        }
        __sort<__less<int, int> &>(a, a + 5000, less);
        for (int i = 0; i < 5000; i++) after += a[i];
        for (int i = 1; i < 5000; i++) CHECK(a[i - 1] <= a[i]);
        CHECK(sum == after);
    }
    CHECK(__next_prime(0) == 0 && __next_prime(1) == 2 && __next_prime(90) == 97 && __next_prime(211) == 211);
    CHECK(__next_prime(1000000) == 1000003 && __next_prime(25) == 29);
    void *p = (void *)0x1001;
    size_t space = 64;
    CHECK(align(16, 32, p, space) == (void *)0x1010 && space == 49 && !align(16, 50, p, space));

    limit = 5;
    auto construct = [](void *e) -> void * {
        if (made == limit) throw 7;
        made++, alive++;
        return e;
    };
    auto destroy = [](void *) { alive--; };
    try {
        __cxa_vec_new(9, 8, 16, construct, destroy);
        CHECK(!"thrown");
    } catch (int i) {
        CHECK(i == 7 && made == 5 && alive == 0);
    }
    limit = 100;
    void *array = __cxa_vec_new(9, 8, 16, construct, destroy);
    CHECK(alive == 9);
    __cxa_vec_delete(array, 8, 16, destroy);
    CHECK(alive == 0);
}

static void regex_support() {
    CHECK(__get_classname("alpha", false) == ctype_base::alpha && __get_classname("nope", false) == 0);
    CHECK(__get_classname("lower", true) & ctype_base::alpha);
    CHECK((__get_classname("w", false) & ctype_base::__regex_word) && (__get_classname("w", false) & ctype_base::digit));
    CHECK(__get_collation_name("comma") == string(",") && __get_collation_name("tilde") == string("~"));
    CHECK(__get_collation_name("NUL") == string(1, 0) && __get_collation_name("Q") == string("Q"));
    CHECK(__get_collation_name("nine") == string("9") && __get_collation_name("at") == string());
}

extern "C" int main() {
    strings();
    numbers();
    errors();
    sorting();
    regex_support();
    printf("lib strings ok\n");
    return 0;
}
