// The C++ library's locale: composition, names, facets for characters,
// collation, encodings, money, time and messages.
#include "facets.h"

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
using namespace std;
typedef ios_base B;

static locale *english; // facets live as long as a locale that has them
static bool refused(const char *name) {
    try {
        locale l(name);
    } catch (runtime_error &) {
        return true;
    }
    return false;
}
struct quotes : numpunct<char> { // a facet of a program's own
    quotes() : numpunct<char>(0) {}
protected:
    char do_thousands_sep() const override { return '\''; }
    string do_grouping() const override { return "\3"; }
};
static int destroyed;
struct counted : locale::facet {
    static locale::id id;
    ~counted() { destroyed++; }
};
locale::id counted::id;

static void locales() {
    locale c, us("en_US.UTF-8"), de("de_DE.UTF-8");
    CHECK(c == locale::classic() && c.name() == string("C") && us.name() == string("en_US.UTF-8"));
    CHECK(us == locale("en_US.UTF-8") && !(us == de) && refused("nowhere") && refused("xx"));
    locale mixed(us, de, locale::numeric);
    CHECK(use_facet<numpunct<char>>(mixed).decimal_point() == ',' && use_facet<numpunct<char>>(us).decimal_point() == '.');
    CHECK(use_facet<numpunct<wchar_t>>(mixed).thousands_sep() == L'.' && use_facet<numpunct<char>>(us).grouping() == string("\3\3"));
    CHECK(use_facet<numpunct<char>>(c).grouping().empty() && use_facet<numpunct<char>>(de).truename() == string("true"));

    basic_ostringstream<char> o;
    locale own(c);
    own.__install_ctor(c, new quotes, numpunct<char>::id.__get());
    o.imbue(own);
    o << 1234567 << ' ' << 1234.5;
    CHECK(o.str() == string("1'234'567 1'234.5") && own.name() == string("*"));
    CHECK(!c.has_facet(counted::id));
    {
        locale with(c);
        with.__install_ctor(c, new counted, counted::id.__get());
        locale again(with);
        CHECK(again.has_facet(counted::id) && again == with && destroyed == 0);
    }
    CHECK(destroyed == 1);

    locale before = locale::global(us);
    CHECK(before == c && locale() == us && basic_ostringstream<char>().getloc() == us);
    locale::global(before);
}

static void characters() {
    const ctype<char> &narrow = use_facet<ctype<char>>(locale());
    const ctype<wchar_t> &wide = use_facet<ctype<wchar_t>>(*english);
    CHECK(narrow.is(ctype_base::alpha, 'q') && narrow.is(ctype_base::space, '\t') && !narrow.is(ctype_base::digit, 'a'));
    CHECK(narrow.is(ctype_base::xdigit, 'f') && narrow.is(ctype_base::punct, '!') && !narrow.is(ctype_base::alpha, '\xe9'));
    CHECK(narrow.toupper('z') == 'Z' && narrow.tolower('Z') == 'z' && narrow.toupper('1') == '1');
    CHECK(wide.is(ctype_base::alpha, L'q') && wide.is(ctype_base::digit, L'7') && wide.toupper(L'q') == L'Q');
    CHECK(wide.widen('a') == L'a' && wide.narrow(L'b', '?') == 'b' && wide.narrow(L'\u20ac', '?') == '?');
    struct wild : ctype<wchar_t> { using ctype<wchar_t>::do_scan_is; using ctype<wchar_t>::do_scan_not; };
    const wild &scan = static_cast<const wild &>(wide);
    const wchar_t *text = L"abc 12";
    CHECK(scan.do_scan_is(ctype_base::digit, text, text + 6) == text + 4 && scan.do_scan_not(ctype_base::alpha, text, text + 6) == text + 3);

    struct order : collate<char> { using collate<char>::do_compare; using collate<char>::do_hash; };
    const order &by = static_cast<const order &>(use_facet<collate<char>>(locale()));
    const char *a = "apple", *b = "apricot";
    CHECK(by.do_compare(a, a + 5, b, b + 7) == -1 && by.do_compare(b, b + 7, a, a + 5) == 1 && by.do_compare(a, a + 2, b, b + 2) == 0);
    CHECK(by.do_hash(a, a + 5) != by.do_hash(b, b + 7) && by.do_hash(a, a + 2) == by.do_hash(b, b + 2));
}

static void encodings() {
    mbstate_t state = mbstate_t();
    const char *from = "a\xc3\xa9\xf0\x9f\x98\x80", *next, *end = from + 7;
    {
        const auto &cv = use_facet<codecvt<char16_t, char, mbstate_t>>(locale());
        char16_t to[8], *stop;
        CHECK(cv.in(state, from, end, next, to, to + 8, stop) == codecvt_base::ok && next == end && stop == to + 4);
        CHECK(to[0] == 'a' && to[1] == 0xe9 && to[2] == 0xd83d && to[3] == 0xde00);
        char back[8], *bstop;
        const char16_t *tnext;
        CHECK(cv.out(state, to, to + 4, tnext, back, back + 8, bstop) == codecvt_base::ok && bstop == back + 7 && !memcmp(back, from, 7));
        CHECK(cv.out(state, to, to + 4, tnext, back, back + 5, bstop) == codecvt_base::partial && tnext == to + 2 && bstop == back + 3);
        CHECK(cv.in(state, from, from + 5, next, to, to + 8, stop) == codecvt_base::partial && next == from + 3);
        CHECK(cv.length(state, from, end, 2) == 3 && cv.encoding() == 0 && !cv.always_noconv());
    }
    const auto &wide = use_facet<codecvt<wchar_t, char, mbstate_t>>(*english);
    wchar_t to[8], *stop;
    CHECK(wide.in(state, from, end, next, to, to + 8, stop) == codecvt_base::ok && stop == to + 3 && to[2] == 0x1f600);
    const char *bad[] = {"\xc0\x80", "\xed\xa0\x80", "\xf5\x80\x80\x80", "\x80"}; // overlong, surrogate, too high, stray
    for (const char *s : bad) CHECK(wide.in(state, s, s + strlen(s), next, to, to + 8, stop) == codecvt_base::error && next == s);
    CHECK(use_facet<codecvt<char, char, mbstate_t>>(locale()).always_noconv());
}

template <class V> static string money(const char *name, bool intl, V v, B::fmtflags flags = B::showbase, int width = 0) {
    struct writer : money_put<char> {
        writer() : money_put<char>(1) {}
        using money_put<char>::do_put;
    } put;
    basic_ostringstream<char> o;
    o.imbue(locale(name));
    o.flags(flags);
    o.width(width);
    put.do_put(ostreambuf_iterator<char>(o.rdbuf()), intl, o, '*', v);
    return o.str();
}
static string paid(const char *name, const char *text, B::iostate expected, B::fmtflags flags = 0) {
    struct reader : money_get<char> {
        reader() : money_get<char>(1) {}
        using money_get<char>::do_get;
    } get;
    basic_istringstream<char> i{string(text)};
    i.imbue(locale(name));
    i.flags(flags);
    string digits("untouched");
    B::iostate err = B::goodbit;
    get.do_get(istreambuf_iterator<char>(i.rdbuf()), istreambuf_iterator<char>(), false, i, err, digits);
    if (err != expected) printf("%s: state %u, digits %s\n", text, err, digits.c_str());
    CHECK(err == expected);
    return digits;
}
static void amounts() {
    CHECK(money("en_US.UTF-8", false, 123456.0L) == string("$1,234.56"));
    CHECK(money("en_US.UTF-8", false, string("-5")) == string("-$0.05"));
    CHECK(money("en_US.UTF-8", true, string("100")).find("USD", 0) != string::npos);
    CHECK(money("en_US.UTF-8", false, string("100"), 0, 8) == string("****1.00"));
    CHECK(money("C", false, string("1234")) == string("1234"));
    CHECK(paid("en_US.UTF-8", "$1,234.56", B::eofbit) == string("123456"));
    CHECK(paid("en_US.UTF-8", "-$0.05 ", B::goodbit) == string("-5"));
    CHECK(paid("en_US.UTF-8", "$1,23.56 ", B::failbit) != string("123456"));
    CHECK(paid("en_US.UTF-8", "x", B::failbit) == string("untouched"));
}

static tm read_time(const char *text, const char *format, B::iostate expected) {
    basic_istringstream<char> i{string(text)};
    const auto &get = use_facet<time_get<char>>(locale());
    tm t;
    memset(&t, 0, sizeof t);
    B::iostate err = B::goodbit;
    get.get(istreambuf_iterator<char>(i.rdbuf()), istreambuf_iterator<char>(), i, err, &t, format, format + strlen(format));
    if (err != expected) printf("%s: state %u\n", text, err);
    CHECK(err == expected);
    return t;
}
static void times() {
    tm t = read_time("2021-03-04 05:06:07", "%Y-%m-%d %H:%M:%S", B::eofbit);
    CHECK(t.tm_year == 121 && t.tm_mon == 2 && t.tm_mday == 4 && t.tm_hour == 5 && t.tm_min == 6 && t.tm_sec == 7);
    t = read_time("Tuesday, sep 9 11:30 PM", "%a, %b %e %I:%M %p", B::eofbit);
    CHECK(t.tm_wday == 2 && t.tm_mon == 8 && t.tm_mday == 9 && t.tm_hour == 23 && t.tm_min == 30);
    read_time("2021-13", "%Y-%m", B::failbit | B::eofbit);
    read_time("12-", "%H:%M", B::failbit);

    basic_ostringstream<char> o;
    const auto &put = use_facet<time_put<char>>(locale());
    const char *format = "%Y/%m/%d %A%%";
    t.tm_year = 99, t.tm_mon = 11, t.tm_mday = 31, t.tm_wday = 5;
    put.put(ostreambuf_iterator<char>(o.rdbuf()), o, ' ', &t, format, format + strlen(format));
    CHECK(o.str() == string("1999/12/31 Friday%"));

    struct catalog : messages<char> { using messages<char>::do_open; using messages<char>::do_get; };
    const catalog &m = static_cast<const catalog &>(use_facet<messages<char>>(locale()));
    CHECK(m.do_open("no such catalog", locale()) < 0 && m.do_get(-1, 1, 1, "fallback") == string("fallback"));
}

extern "C" int main() {
    english = new locale("en_US.UTF-8");
    locales();
    characters();
    encodings();
    amounts();
    times();
    printf("lib locale ok\n");
    return 0;
}
