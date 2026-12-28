/* std::locale and the facets that classify characters, compare strings and
 * punctuate numbers.
 *
 * Text is UTF-8 in every named locale, as on macOS; "C" is ASCII. What a
 * name changes is punctuation. */
#include "ios.h"
#include "facets.h"

extern "C" {
#include <locale.h>
int __maskrune(int, unsigned long);
int __toupper(int);
int __tolower(int);
extern struct {
    char magic[8], encoding[32];
    void *functions[2];
    int invalid;
    uint32_t runetype[256];
} _DefaultRuneLocale;
}

namespace std {
inline namespace __1 {

/* ---- names ---- */
static const char *effective_name(const char *name) {
    if (*name) return name;
    static const char *const variables[] = {"LC_ALL", "LC_CTYPE", "LANG"};
    for (const char *variable : variables)
        if (const char *v = getenv(variable); v && *v) return v;
    return "C";
}
static bool is_upper(char c) { return c >= 'A' && c <= 'Z'; }
static bool is_lower(char c) { return c >= 'a' && c <= 'z'; }
bool __is_c_locale(const char *name) {
    name = effective_name(name);
    return !strcmp(name, "C") || !strcmp(name, "POSIX") || !strncmp(name, "C.", 2);
}
/* "", "C", "POSIX", or language_REGION with an optional encoding */
bool __known_locale(const char *name) {
    if (!*name || __is_c_locale(name)) return true;
    if (!is_lower(name[0]) || !is_lower(name[1]) || name[2] != '_') return false;
    if (!is_upper(name[3]) || !is_upper(name[4])) return false;
    return !name[5] || (name[5] == '.' && name[6]);
}
__punctuation __punctuation_of(const char *name) {
    name = effective_name(name);
    if (__is_c_locale(name)) return {'.', 0, ""};
    auto language_is = [&](const char *list) {
        for (; *list; list += 3) if (!strncmp(list, name, 2)) return true;
        return false;
    };
    if (language_is("en,ja,zh,ko,he,th,hi,")) return {'.', ',', "\3\3"};
    if (language_is("de,it,es,nl,da,id,tr,el,ro,is,hr,sl,")) return {',', '.', "\3\3"};
    return {',', 0, ""}; /* separators that are not one char, as in French */
}
void __unknown_locale(const char *facet, const char *name) {
    __throw_runtime_error((string(facet) + " failed to construct for " + name).c_str());
}
static void require(const char *facet, const char *name) {
    if (!__known_locale(name)) __unknown_locale(facet, name);
}

/* ---- facet, id ---- */
locale::facet::~facet() {}
void locale::facet::__on_zero_shared() noexcept { delete this; }

int32_t locale::id::__next_id;
long locale::id::__get() {
    static pthread_mutex_t lock = {_PTHREAD_MUTEX_SIG_init, {}};
    if (!__atomic_load_n(&__id_, __ATOMIC_ACQUIRE)) {
        pthread_mutex_lock(&lock);
        if (!__id_) __atomic_store_n(&__id_, ++__next_id, __ATOMIC_RELEASE);
        pthread_mutex_unlock(&lock);
    }
    return __id_ - 1;
}
const locale::category locale::none, locale::collate, locale::ctype, locale::monetary, locale::numeric, locale::time,
    locale::messages, locale::all;

/* ---- the implementation: facets indexed by id ---- */
class locale::__imp : public locale::facet {
    facet **__facets;
    size_t __n;
public:
    string __name;

    explicit __imp(size_t refs) : facet(refs), __facets(), __n(0), __name("C") {}
    __imp(const __imp &o) : facet(1), __facets(), __n(0), __name(o.__name) {
        for (size_t i = 0; i < o.__n; i++)
            if (o.__facets[i]) install(o.__facets[i], (long)i);
    }
    ~__imp() {
        for (size_t i = 0; i < __n; i++)
            if (__facets[i]) __facets[i]->__release_shared();
        free(__facets);
    }
    void install(facet *f, long id) {
        f->__add_shared();
        if ((size_t)id >= __n) {
            size_t n = (size_t)id + 16;
            facet **p = static_cast<facet **>(realloc(__facets, n * sizeof *p));
            if (!p) {
                f->__release_shared();
                throw bad_alloc();
            }
            memset(static_cast<void *>(p + __n), 0, (n - __n) * sizeof *p);
            __facets = p;
            __n = n;
        }
        if (__facets[id]) __facets[id]->__release_shared();
        __facets[id] = f;
    }
    template <class F> void install(F *f) { install(f, F::id.__get()); }
    template <class F> void take(const __imp &from) {
        long i = F::id.__get();
        if (from.has(i)) install(from.__facets[i], i);
    }
    bool has(long i) const { return (size_t)i < __n && __facets[i]; }
    const facet *get(long i) const {
        if (!has(i)) __throw_bad_cast();
        return __facets[i];
    }
    static __imp *classic();
    void take_category(const __imp &from, category);
    void name_category(const char *name, category);
};

/* Which facets make up each category. */
#define COLLATE(X)  X(collate<char>) X(collate<wchar_t>)
#define CTYPE(X)                                                                                               \
    X(ctype<char>) X(ctype<wchar_t>) X(codecvt<char, char, mbstate_t>) X(codecvt<wchar_t, char, mbstate_t>)    \
    X(codecvt<char16_t, char, mbstate_t>) X(codecvt<char32_t, char, mbstate_t>)                                \
    X(codecvt<char16_t, char8_t, mbstate_t>) X(codecvt<char32_t, char8_t, mbstate_t>)
#define MONETARY(X)                                                                                            \
    X(moneypunct<char, false>) X(moneypunct<char, true>) X(moneypunct<wchar_t, false>) X(moneypunct<wchar_t, true>) \
    X(money_get<char>) X(money_get<wchar_t>) X(money_put<char>) X(money_put<wchar_t>)
#define NUMERIC(X)                                                                                             \
    X(numpunct<char>) X(numpunct<wchar_t>) X(num_get<char>) X(num_get<wchar_t>) X(num_put<char>) X(num_put<wchar_t>)
#define TIME(X) X(time_get<char>) X(time_get<wchar_t>) X(time_put<char>) X(time_put<wchar_t>)
#define MESSAGES(X) X(messages<char>) X(messages<wchar_t>)

/* Never destroyed: streams are used until the very end of the process. */
locale::__imp *locale::__imp::classic() {
    static __imp *instance = [] {
        __imp *i = new __imp(1);
#define INSTALL(...) i->install(new __1::__VA_ARGS__(1));
        COLLATE(INSTALL)
        i->install(new __1::ctype<char>(nullptr, false, 1));
        i->install(new __1::ctype<wchar_t>(1));
        INSTALL(codecvt<char, char, mbstate_t>)
        INSTALL(codecvt<wchar_t, char, mbstate_t>)
        INSTALL(codecvt<char16_t, char, mbstate_t>)
        INSTALL(codecvt<char32_t, char, mbstate_t>)
        INSTALL(codecvt<char16_t, char8_t, mbstate_t>)
        INSTALL(codecvt<char32_t, char8_t, mbstate_t>)
        MONETARY(INSTALL)
        NUMERIC(INSTALL)
        TIME(INSTALL)
        MESSAGES(INSTALL)
#undef INSTALL
        return i;
    }();
    return instance;
}
void locale::__imp::take_category(const __imp &from, category c) {
#define TAKE(...) take<__1::__VA_ARGS__>(from);
    if (c & locale::collate) { COLLATE(TAKE) }
    if (c & locale::ctype) { CTYPE(TAKE) }
    if (c & locale::monetary) { MONETARY(TAKE) }
    if (c & locale::numeric) { NUMERIC(TAKE) }
    if (c & locale::time) { TIME(TAKE) }
    if (c & locale::messages) { MESSAGES(TAKE) }
#undef TAKE
}
void locale::__imp::name_category(const char *name, category c) {
    if (__is_c_locale(name)) {
        take_category(*classic(), c);
        return;
    }
    if (c & locale::collate) {
        install(new collate_byname<char>(name));
        install(new collate_byname<wchar_t>(name));
    }
    if (c & locale::ctype) {
        install(new ctype_byname<char>(name));
        install(new ctype_byname<wchar_t>(name));
        install(new codecvt_byname<wchar_t, char, mbstate_t>(name));
    }
    if (c & locale::monetary) {
        install(new moneypunct_byname<char, false>(name));
        install(new moneypunct_byname<char, true>(name));
        install(new moneypunct_byname<wchar_t, false>(name));
        install(new moneypunct_byname<wchar_t, true>(name));
    }
    if (c & locale::numeric) {
        install(new numpunct_byname<char>(name));
        install(new numpunct_byname<wchar_t>(name));
    }
    if (c & locale::time) {
        install(new time_get_byname<char>(name));
        install(new time_get_byname<wchar_t>(name));
        install(new time_put_byname<char>(name));
        install(new time_put_byname<wchar_t>(name));
    }
    if (c & locale::messages) {
        install(new messages_byname<char>(name));
        install(new messages_byname<wchar_t>(name));
    }
}

/* ---- locale ---- */
const locale &locale::classic() {
    static __imp *classic = __imp::classic();
    return reinterpret_cast<const locale &>(classic);
}
static pthread_mutex_t global_lock = {_PTHREAD_MUTEX_SIG_init, {}};
locale &locale::__global() {
    static __imp *global = [] {
        __imp *i = __imp::classic();
        i->__add_shared();
        return i;
    }();
    return reinterpret_cast<locale &>(global);
}
locale::locale() noexcept {
    pthread_mutex_lock(&global_lock);
    __locale_ = __global().__locale_;
    __locale_->__add_shared();
    pthread_mutex_unlock(&global_lock);
}
locale locale::global(const locale &l) {
    pthread_mutex_lock(&global_lock);
    locale old = __global();
    __global() = l;
    pthread_mutex_unlock(&global_lock);
    if (l.name() != "*") setlocale(LC_ALL, l.name().c_str());
    return old;
}
locale::locale(const locale &l) noexcept : __locale_(l.__locale_) { __locale_->__add_shared(); }
locale::~locale() { __locale_->__release_shared(); }
const locale &locale::operator=(const locale &l) noexcept {
    l.__locale_->__add_shared();
    __locale_->__release_shared();
    __locale_ = l.__locale_;
    return *this;
}
/* A new one is born with a single owner. */
locale::locale(const char *name) : __locale_() {
    if (!name) __throw_runtime_error("locale constructed with null");
    require("locale::locale", name);
    if (__is_c_locale(name)) {
        __locale_ = __imp::classic();
        __locale_->__add_shared();
        return;
    }
    __imp *i = new __imp(*__imp::classic());
    try {
        i->__name = effective_name(name);
        i->name_category(name, all);
    } catch (...) {
        i->__release_shared();
        throw;
    }
    __locale_ = i;
}
locale::locale(const string &name) : locale(name.c_str()) {}
locale::locale(const locale &other, const char *name, category c) : __locale_() {
    if (!name) __throw_runtime_error("locale constructed with null");
    require("locale::locale", name);
    __imp *i = new __imp(*other.__locale_);
    try {
        i->__name = "*";
        i->name_category(name, c);
    } catch (...) {
        i->__release_shared();
        throw;
    }
    __locale_ = i;
}
locale::locale(const locale &other, const string &name, category c) : locale(other, name.c_str(), c) {}
locale::locale(const locale &other, const locale &one, category c) : __locale_(new __imp(*other.__locale_)) {
    __locale_->__name = "*";
    __locale_->take_category(*one.__locale_, c);
}
/* The body of the constructor template locale(other, facet *). */
void locale::__install_ctor(const locale &other, facet *f, long id) {
    if (!f) {
        __locale_ = other.__locale_;
        __locale_->__add_shared();
        return;
    }
    __locale_ = new __imp(*other.__locale_);
    __locale_->__name = "*";
    __locale_->install(f, id);
}
string locale::name() const { return __locale_->__name; }
bool locale::operator==(const locale &o) const {
    return __locale_ == o.__locale_ || (__locale_->__name != "*" && __locale_->__name == o.__locale_->__name);
}
bool locale::has_facet(id &i) const { return __locale_->has(i.__get()); }
const locale::facet *locale::use_facet(id &i) const { return __locale_->get(i.__get()); }

/* ---- ctype ---- */
const ctype_base::mask ctype_base::space, ctype_base::print, ctype_base::cntrl, ctype_base::upper, ctype_base::lower,
    ctype_base::alpha, ctype_base::digit, ctype_base::punct, ctype_base::xdigit, ctype_base::blank, ctype_base::alnum,
    ctype_base::graph;

static bool ascii(int c) { return (unsigned)c < 128; }
static char ascii_upper(char c) { return is_lower(c) ? (char)(c - 32) : c; }
static char ascii_lower(char c) { return is_upper(c) ? (char)(c + 32) : c; }
static bool classic_is(ctype_base::mask m, wchar_t c) { return ascii(c) && (_DefaultRuneLocale.runetype[c] & m); }
static bool unicode_is(ctype_base::mask m, wchar_t c) { return ascii(c) ? classic_is(m, c) : __maskrune(c, m) != 0; }
static wchar_t classic_upper(wchar_t c) { return ascii(c) ? ascii_upper((char)c) : c; }
static wchar_t classic_lower(wchar_t c) { return ascii(c) ? ascii_lower((char)c) : c; }
static wchar_t unicode_upper(wchar_t c) { return ascii(c) ? ascii_upper((char)c) : __toupper(c); }
static wchar_t unicode_lower(wchar_t c) { return ascii(c) ? ascii_lower((char)c) : __tolower(c); }
template <class C, class F> static const C *change(C *b, const C *e, F f) {
    for (; b != e; b++) *b = f(*b);
    return e;
}

locale::id ctype<char>::id;
locale::id ctype<wchar_t>::id;
const size_t ctype<char>::table_size;
const ctype_base::mask *ctype<char>::classic_table() noexcept { return _DefaultRuneLocale.runetype; }
ctype<char>::ctype(const mask *tab, bool del, size_t refs)
    : locale::facet(refs), __tab_(tab ? tab : classic_table()), __del_(tab && del) {}
ctype<char>::~ctype() { if (__del_) delete[] __tab_; }
char ctype<char>::do_toupper(char c) const { return ascii_upper(c); }
const char *ctype<char>::do_toupper(char *b, const char *e) const { return change(b, e, ascii_upper); }
char ctype<char>::do_tolower(char c) const { return ascii_lower(c); }
const char *ctype<char>::do_tolower(char *b, const char *e) const { return change(b, e, ascii_lower); }
char ctype<char>::do_widen(char c) const { return c; }
const char *ctype<char>::do_widen(const char *b, const char *e, char *to) const {
    copy(b, e, to);
    return e;
}
char ctype<char>::do_narrow(char c, char other) const { return ascii(c) ? c : other; }
const char *ctype<char>::do_narrow(const char *b, const char *e, char other, char *to) const {
    for (; b != e; b++) *to++ = ascii(*b) ? *b : other;
    return e;
}
ctype_byname<char>::ctype_byname(const char *name, size_t refs) : ctype<char>(nullptr, false, refs), __l_() {
    require("ctype_byname<char>::ctype_byname", name);
}
ctype_byname<char>::ctype_byname(const string &name, size_t refs) : ctype_byname(name.c_str(), refs) {}
ctype_byname<char>::~ctype_byname() {}
char ctype_byname<char>::do_toupper(char c) const { return ascii_upper(c); }
const char *ctype_byname<char>::do_toupper(char *b, const char *e) const { return change(b, e, ascii_upper); }
char ctype_byname<char>::do_tolower(char c) const { return ascii_lower(c); }
const char *ctype_byname<char>::do_tolower(char *b, const char *e) const { return change(b, e, ascii_lower); }

/* The two wide versions differ only in how far past ASCII they know. */
#define WIDE_CTYPE(cls, is, upper_of, lower_of, widenable)                                        \
    bool cls::do_is(mask m, wchar_t c) const { return is(m, c); }                                 \
    const wchar_t *cls::do_is(const wchar_t *b, const wchar_t *e, mask *to) const {               \
        static const mask each[] = {space, print, cntrl, upper, lower, alpha, digit, punct, xdigit, blank}; \
        for (; b != e; b++) {                                                                     \
            *to = 0;                                                                              \
            for (mask m : each) if (is(m, *b)) *to |= m;                                          \
            to++;                                                                                 \
        }                                                                                         \
        return e;                                                                                 \
    }                                                                                             \
    const wchar_t *cls::do_scan_is(mask m, const wchar_t *b, const wchar_t *e) const {            \
        while (b != e && !is(m, *b)) b++;                                                         \
        return b;                                                                                 \
    }                                                                                             \
    const wchar_t *cls::do_scan_not(mask m, const wchar_t *b, const wchar_t *e) const {           \
        while (b != e && is(m, *b)) b++;                                                          \
        return b;                                                                                 \
    }                                                                                             \
    wchar_t cls::do_toupper(wchar_t c) const { return upper_of(c); }                              \
    const wchar_t *cls::do_toupper(wchar_t *b, const wchar_t *e) const { return change(b, e, upper_of); } \
    wchar_t cls::do_tolower(wchar_t c) const { return lower_of(c); }                              \
    const wchar_t *cls::do_tolower(wchar_t *b, const wchar_t *e) const { return change(b, e, lower_of); } \
    wchar_t cls::do_widen(char c) const { return widenable; }                                     \
    const char *cls::do_widen(const char *b, const char *e, wchar_t *to) const {                  \
        for (; b != e; b++) *to++ = cls::do_widen(*b);                                            \
        return e;                                                                                 \
    }                                                                                             \
    char cls::do_narrow(wchar_t c, char other) const { return ascii(c) ? (char)c : other; }       \
    const wchar_t *cls::do_narrow(const wchar_t *b, const wchar_t *e, char other, char *to) const { \
        for (; b != e; b++) *to++ = ascii(*b) ? (char)*b : other;                                 \
        return e;                                                                                 \
    }
WIDE_CTYPE(ctype<wchar_t>, classic_is, classic_upper, classic_lower, c)
WIDE_CTYPE(ctype_byname<wchar_t>, unicode_is, unicode_upper, unicode_lower, ascii(c) ? (wchar_t)c : (wchar_t)-1)
ctype<wchar_t>::~ctype() {}
ctype_byname<wchar_t>::ctype_byname(const char *name, size_t refs) : ctype<wchar_t>(refs), __l_() {
    require("ctype_byname<wchar_t>::ctype_byname", name);
}
ctype_byname<wchar_t>::ctype_byname(const string &name, size_t refs) : ctype_byname(name.c_str(), refs) {}
ctype_byname<wchar_t>::~ctype_byname() {}

/* ---- collate: code point order in every locale ---- */
#define FACET template <class C>
FACET locale::id collate<C>::id;
FACET collate<C>::~collate() {}
FACET int collate<C>::do_compare(const C *b1, const C *e1, const C *b2, const C *e2) const {
    for (; b2 != e2; b1++, b2++) {
        if (b1 == e1 || char_traits<C>::lt(*b1, *b2)) return -1;
        if (char_traits<C>::lt(*b2, *b1)) return 1;
    }
    return b1 != e1;
}
FACET basic_string<C> collate<C>::do_transform(const C *b, const C *e) const { return basic_string<C>(b, e); }
FACET long collate<C>::do_hash(const C *b, const C *e) const {
    unsigned long h = 0;
    for (; b != e; b++) {
        h = (h << 4) + (unsigned long)char_traits<C>::to_int_type(*b);
        unsigned long high = h & 0xf000000000000000ul;
        h ^= high | (high >> 56);
    }
    return (long)h;
}
/* One specialisation each, as the ABI has it. */
#define COLLATE_BYNAME(C)                                                                                    \
    collate_byname<C>::collate_byname(const char *name, size_t refs) : collate<C>(refs), __l_() {            \
        require("collate_byname<" #C ">::collate_byname", name);                                             \
    }                                                                                                        \
    collate_byname<C>::collate_byname(const string &name, size_t refs) : collate_byname(name.c_str(), refs) {} \
    collate_byname<C>::~collate_byname() {}                                                                  \
    int collate_byname<C>::do_compare(const C *b1, const C *e1, const C *b2, const C *e2) const {            \
        return collate<C>::do_compare(b1, e1, b2, e2);                                                       \
    }                                                                                                        \
    basic_string<C> collate_byname<C>::do_transform(const C *b, const C *e) const {                          \
        return collate<C>::do_transform(b, e);                                                               \
    }
template class collate<char>;
template class collate<wchar_t>;
COLLATE_BYNAME(char)
COLLATE_BYNAME(wchar_t)

/* ---- numpunct ---- */
template <class C> static basic_string<C> widened(const char *s) {
    basic_string<C> r;
    for (; *s; s++) r.push_back((C)*s);
    return r;
}
FACET locale::id numpunct<C>::id;
FACET numpunct<C>::numpunct(size_t refs) : locale::facet(refs), __decimal_point_('.'), __thousands_sep_(',') {}
FACET numpunct<C>::~numpunct() {}
FACET C numpunct<C>::do_decimal_point() const { return __decimal_point_; }
FACET C numpunct<C>::do_thousands_sep() const { return __thousands_sep_; }
FACET string numpunct<C>::do_grouping() const { return __grouping_; }
FACET basic_string<C> numpunct<C>::do_truename() const { return widened<C>("true"); }
FACET basic_string<C> numpunct<C>::do_falsename() const { return widened<C>("false"); }
template class numpunct<char>;
template class numpunct<wchar_t>;

FACET numpunct_byname<C>::numpunct_byname(const char *name, size_t refs) : numpunct<C>(refs) { __init(name); }
FACET numpunct_byname<C>::numpunct_byname(const string &name, size_t refs) : numpunct<C>(refs) { __init(name.c_str()); }
FACET numpunct_byname<C>::~numpunct_byname() {}
FACET void numpunct_byname<C>::__init(const char *name) {
    require("numpunct_byname::numpunct_byname", name);
    __punctuation p = __punctuation_of(name);
    this->__decimal_point_ = (C)p.decimal;
    if (!p.thousands) return;
    this->__thousands_sep_ = (C)p.thousands;
    this->__grouping_ = p.grouping;
}
template class numpunct_byname<char>;
template class numpunct_byname<wchar_t>;

} // namespace __1
} // namespace std
