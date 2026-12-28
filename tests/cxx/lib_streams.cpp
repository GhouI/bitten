// The C++ library's streams: formatting, parsing, string, file and standard
// streams, state and exceptions.
#include "fstream.h"

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
using namespace std;
typedef ios_base B;

static_assert(sizeof(basic_ios<char>) == 152 && sizeof(basic_ostream<char>) == 160 && sizeof(basic_istream<char>) == 168);
static_assert(sizeof(basic_stringbuf<char>) == 104 && sizeof(basic_ofstream<char>) == 568 && sizeof(basic_ifstream<char>) == 576);

template <class T> static string shown(T v, B::fmtflags flags = B::dec, int width = 0, int precision = 6) {
    basic_ostringstream<char> o;
    o.flags(flags);
    o.width(width);
    o.precision(precision);
    o << v;
    CHECK(o.good() && o.width() == 0);
    return o.str();
}
template <class T> static T parsed(const char *text, B::iostate expected = B::goodbit, B::fmtflags flags = B::dec | B::skipws) {
    basic_istringstream<char> i{string(text)};
    i.flags(flags);
    T v = T(99);
    i >> v;
    if (i.rdstate() != expected) printf("%s: state %u, value %g\n", text, i.rdstate(), (double)v);
    CHECK(i.rdstate() == expected);
    return v;
}

static void formatting() {
    CHECK(shown(-17) == string("-17") && shown(-1, B::hex) == string("ffffffff"));
    CHECK(shown(255, B::hex | B::showbase | B::uppercase) == string("0XFF") && shown(8, B::oct | B::showbase) == string("010"));
    CHECK(shown(5, B::dec | B::showpos | B::internal, 5) == string("+   5") && shown(5, B::dec | B::left, 3) == string("5  "));
    CHECK(shown(0x1f, B::hex | B::showbase | B::internal, 8) == string("0x    1f"));
    CHECK(shown((short)-1, B::hex) == string("ffff") && shown(true) == string("1") && shown(false, B::boolalpha) == string("false"));
    CHECK(shown(3.14159265) == string("3.14159") && shown(1e10) == string("1e+10") && shown(100000.0) == string("100000"));
    CHECK(shown(2.5, B::fixed, 0, 2) == string("2.50") && shown(12345.678, B::scientific, 0, 3) == string("1.235e+04"));
    CHECK(shown(1.0, B::showpoint) == string("1.00000") && shown(1.0f, B::fixed | B::scientific) == string("0x1p+0"));
    CHECK(shown(2e200, B::fixed, 0, 1).size() == 203 && shown(-1.5L, B::dec | B::internal, 6) == string("-  1.5"));
    CHECK(shown((const void *)0x1234) == string("0x1234"));
    double zero = 0;
    CHECK(shown(1 / zero) == string("inf") && shown(-1 / zero, B::uppercase, 6) == string("  -INF"));

    basic_ostringstream<wchar_t> w;
    w << 42 << -1.5;
    w.put(L'\u03c0');
    CHECK(w.str() == wstring(L"42-1.5\u03c0"));
}

static void parsing() {
    CHECK(parsed<int>("  42 rest") == 42 && parsed<int>("-7", B::eofbit) == -7);
    CHECK(parsed<int>("x", B::failbit) == 0 && parsed<int>("", B::failbit | B::eofbit) == 99);
    CHECK(parsed<int>("2147483648 ", B::failbit) == 2147483647 && parsed<int>("-2147483649 ", B::failbit) == -2147483647 - 1);
    CHECK(parsed<unsigned>("-1 ") == 4294967295u && parsed<unsigned short>("70000 ", B::failbit) == 65535);
    CHECK(parsed<int>("ff ", B::goodbit, B::hex) == 255 && parsed<int>("0x1F ", B::goodbit, 0) == 31);
    CHECK(parsed<int>("017 ", B::goodbit, 0) == 15 && parsed<long long>("9223372036854775807 ") == 9223372036854775807);
    CHECK(parsed<double>("2.5e-3,") == 2.5e-3 && parsed<double>("1e", B::failbit | B::eofbit) == 0);
    CHECK(parsed<float>("1e60 ", B::failbit) > 3e38f && parsed<double>("-.5 ") == -.5 && parsed<double>("0x1p3 ") == 8);
    CHECK(parsed<bool>("1 ") && !parsed<bool>("false ", B::goodbit, B::boolalpha));

    basic_stringstream<char> s;
    s << 10 << ' ' << 2.5;
    int i;
    double d;
    s >> i >> d;
    CHECK(i == 10 && d == 2.5 && s.rdstate() == B::eofbit);
    basic_istringstream<wchar_t> w{wstring(L" 12 0.25")};
    w >> i >> d;
    CHECK(i == 12 && d == .25);
}

static void unformatted() {
    basic_istringstream<char> in{string("first line\nsecond\n\nlast")};
    char b[32];
    in.getline(b, sizeof b);
    CHECK(!strcmp(b, "first line") && in.gcount() == 11);
    CHECK(in.peek() == 's' && in.get() == 's' && in.tellg() == 12);
    in.unget();
    in.get(b, 4);
    CHECK(!strcmp(b, "sec") && in.good() && in.gcount() == 3);
    in.ignore(100, '\n');
    CHECK(in.gcount() == 4 && in.get() == '\n');
    in.read(b, 10);
    CHECK(in.gcount() == 4 && in.rdstate() == (B::eofbit | B::failbit) && !memcmp(b, "last", 4));
    in.clear();
    in.seekg(-4, B::end);
    CHECK(in.get() == 'l' && in.readsome(b, 9) == 3);
    in.seekg(0);
    in.getline(b, 4); // too long for the buffer
    CHECK(!strcmp(b, "fir") && in.fail());

    basic_ostringstream<char> out;
    out.write("0123456789", 10);
    out.seekp(3);
    out << 'x';
    CHECK(out.tellp() == 4 && out.str() == string("012x456789"));
    basic_istringstream<char> source{string("copied whole")};
    out << source.rdbuf();
    CHECK(out.str() == string("012xcopied whole"));

    basic_stringstream<char> moved(move(reinterpret_cast<basic_stringstream<char> &>(*new basic_stringstream<char>(string("a longer text than fits inline")))));
    CHECK(moved.str().size() == 30 && moved.get() == 'a');
}

static int events;
static void state() {
    basic_istringstream<char> in{string("x")};
    in.exceptions(B::failbit);
    int i = 5, thrown = 0;
    try {
        in >> i;
    } catch (B::failure &e) {
        thrown = e.code().value() == 1 && !strcmp(e.what(), "ios_base::clear: unspecified iostream_category error");
    }
    CHECK(thrown && i == 0 && in.fail());

    basic_ostringstream<char> a, b;
    a.width(7);
    int slot = B::xalloc();
    a.iword(slot) = 9;
    a.pword(slot) = &a;
    a.register_callback([](B::event e, B &, int) { events += e == B::copyfmt_event ? 1 : e == B::erase_event ? 10 : 100; }, 0);
    b.copyfmt(a);
    CHECK(b.width() == 7 && b.iword(slot) == 9 && b.pword(slot) == &a && events == 1);
    b.imbue(locale("de_DE.UTF-8"));
    CHECK(events == 101);
    b.width(0);
    b << 1234567 << ' ' << 2.5;
    CHECK(b.str() == string("1.234.567 2,5"));
    basic_istringstream<char> grouped{string("1.234,5 12.34 ")};
    grouped.imbue(locale("de_DE.UTF-8"));
    double d;
    grouped >> d;
    CHECK(d == 1234.5 && grouped.good());
    grouped >> i;
    CHECK(i == 1234 && grouped.fail()); // read, but the groups are wrong

    basic_ostream<char> nowhere(nullptr);
    nowhere << 1;
    CHECK(nowhere.rdstate() & B::badbit);
}

static void files() {
    char path[] = "/tmp/bitten-streams-XXXXXX";
    close(mkstemp(path));
    {
        basic_ofstream<char> out;
        out.open(path);
        for (int i = 0; i < 3000; i++) out << i << '\n';
        CHECK(out.good() && out.tellp() == 13890);
        out.seekp(2);
        out << 'X';
    }
    basic_ifstream<char> in;
    in.open(path);
    int v, n = 0;
    in >> v;
    CHECK(v == 0 && in.get() == '\n' && in.get() == 'X' && in.get() == '\n');
    for (n = 2; in >> v; n++) CHECK(v == n);
    CHECK(n == 3000 && in.rdstate() == (B::eofbit | B::failbit));
    in.clear();
    in.seekg(4);
    in >> v;
    CHECK(v == 2 && in.tellg() == 5);
    in.close();
    CHECK(in.good());
    in.close();
    CHECK(in.fail());
    in.clear();
    in.open("/nonexistent/file");
    CHECK(in.fail());

    // wide characters are UTF-8 in the file when the locale says so
    basic_filebuf<wchar_t> w;
    w.pubimbue(locale("en_US.UTF-8"));
    CHECK(w.open(path, B::out));
    CHECK(w.sputn(L"\u00e9\u20ac\U0001f600z", 4) == 4 && w.close() == &w);
    FILE *f = fopen(path, "r");
    char bytes[32];
    CHECK(fread(bytes, 1, 32, f) == 10 && !memcmp(bytes, "\xc3\xa9\xe2\x82\xac\xf0\x9f\x98\x80z", 10));
    fclose(f);
    CHECK(w.open(path, B::in));
    CHECK(w.sbumpc() == 0xe9 && w.sbumpc() == 0x20ac && w.sbumpc() == 0x1f600 && w.sbumpc() == 'z' && w.sbumpc() == -1);
    w.close();
    unlink(path);
}

extern "C" int main() {
    formatting();
    parsing();
    unformatted();
    state();
    files();
    basic_ostream<char> &out = reinterpret_cast<basic_ostream<char> &>(cout);
    out << 1 << ' ';
    printf("then ");
    out << 2.5 << '\n';
    out.flush();
    reinterpret_cast<basic_ostream<wchar_t> &>(wcout) << L'w' << 3 << L'\n';
    printf("lib streams ok\n");
    return 0;
}
