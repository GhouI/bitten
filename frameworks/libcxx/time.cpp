/* The time_get, time_put and messages facets. Every locale uses the
 * English names and the C formats. */
#include "facets.h"
#include "scan.h"

namespace std {
inline namespace __1 {

/* ---- words and formats ---- */
static const char *const week_names[14] = {"Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday",
                                           "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"};
static const char *const month_names[24] = {"January", "February", "March", "April", "May", "June", "July", "August",
                                            "September", "October", "November", "December", "Jan", "Feb", "Mar", "Apr",
                                            "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"};
static const char *const am_pm_names[2] = {"AM", "PM"};

template <class C> static basic_string<C> widened(const char *s) {
    basic_string<C> r;
    for (; *s; s++) r.push_back((C)*s);
    return r;
}
/* Built once and kept: programs may format dates while exiting. */
template <class C> struct words {
    basic_string<C> weeks[14], months[24], am_pm[2], c, r, x, X;
    words() : c(widened<C>("%a %b %d %H:%M:%S %Y")), r(widened<C>("%I:%M:%S %p")), x(widened<C>("%m/%d/%y")),
              X(widened<C>("%H:%M:%S")) {
        for (int i = 0; i < 14; i++) weeks[i] = widened<C>(week_names[i]);
        for (int i = 0; i < 24; i++) months[i] = widened<C>(month_names[i]);
        for (int i = 0; i < 2; i++) am_pm[i] = widened<C>(am_pm_names[i]);
    }
    static const words &get() {
        static const words *w = new words;
        return *w;
    }
};
#define WORDS(C)                                                                                                   \
    template <> const basic_string<C> *__time_get_c_storage<C>::__weeks() const { return words<C>::get().weeks; }  \
    template <> const basic_string<C> *__time_get_c_storage<C>::__months() const { return words<C>::get().months; } \
    template <> const basic_string<C> *__time_get_c_storage<C>::__am_pm() const { return words<C>::get().am_pm; }  \
    template <> const basic_string<C> &__time_get_c_storage<C>::__c() const { return words<C>::get().c; }          \
    template <> const basic_string<C> &__time_get_c_storage<C>::__r() const { return words<C>::get().r; }          \
    template <> const basic_string<C> &__time_get_c_storage<C>::__x() const { return words<C>::get().x; }          \
    template <> const basic_string<C> &__time_get_c_storage<C>::__X() const { return words<C>::get().X; }
WORDS(char)
WORDS(wchar_t)

static void require(const char *facet, const char *name) {
    if (!__known_locale(name)) __unknown_locale(facet, name);
}
__time_get::__time_get(const char *name) : __loc_() { require("time_get_byname", name); }
__time_get::__time_get(const string &name) : __time_get(name.c_str()) {}
__time_get::~__time_get() {}
#define TIME template <class C>
TIME __time_get_storage<C>::__time_get_storage(const char *name) : __time_get(name) { init(use_facet<ctype<C>>(locale::classic())); }
TIME __time_get_storage<C>::__time_get_storage(const string &name) : __time_get(name) { init(use_facet<ctype<C>>(locale::classic())); }
TIME void __time_get_storage<C>::init(const ctype<C> &ct) {
    const words<C> &w = words<C>::get();
    for (int i = 0; i < 14; i++) __weeks_[i] = w.weeks[i];
    for (int i = 0; i < 24; i++) __months_[i] = w.months[i];
    for (int i = 0; i < 2; i++) __am_pm_[i] = w.am_pm[i];
    __c_ = __analyze('c', ct);
    __r_ = __analyze('r', ct);
    __x_ = __analyze('x', ct);
    __X_ = __analyze('X', ct);
}
TIME basic_string<C> __time_get_storage<C>::__analyze(char format, const ctype<C> &) {
    const words<C> &w = words<C>::get();
    return format == 'c' ? w.c : format == 'r' ? w.r : format == 'x' ? w.x : w.X;
}
TIME time_base::dateorder __time_get_storage<C>::__do_date_order() const { return time_base::mdy; }
template class __time_get_storage<char>;
template class __time_get_storage<wchar_t>;

/* ---- time_get ---- */
#define GET template <class C, class I>
#define TG time_get<C, I>
GET locale::id TG::id;
GET time_base::dateorder TG::do_date_order() const { return mdy; }

GET static int read_digits(I &b, I e, ios_base::iostate &err, const ctype<C> &ct, int most) {
    int v = 0, n = 0;
    for (; n < most && !(b == e); n++, ++b) {
        C c = *b;
        if (!ct.is(ctype_base::digit, c)) break;
        v = 10 * v + (ct.narrow(c, 0) - '0');
    }
    if (!n) err |= ios_base::failbit;
    if (b == e) err |= ios_base::eofbit;
    return v;
}
/* Every numeric field: its width, its range, and what tm stores for it. */
#define FIELD(name, width, low, high, stored)                                                          \
    GET void TG::name(int &v, I &b, I e, iostate &err, const ctype<C> &ct) const {                     \
        int t = read_digits<C, I>(b, e, err, ct, width);                                               \
        if (!(err & ios_base::failbit) && t >= low && t <= high) v = stored;                           \
        else err |= ios_base::failbit;                                                                 \
    }
FIELD(__get_day, 2, 1, 31, t)
FIELD(__get_month, 2, 1, 12, t - 1)
FIELD(__get_hour, 2, 0, 23, t)
FIELD(__get_12_hour, 2, 1, 12, t)
FIELD(__get_minute, 2, 0, 59, t)
FIELD(__get_second, 2, 0, 60, t)
FIELD(__get_weekday, 1, 0, 6, t)
FIELD(__get_day_year_num, 3, 1, 366, t - 1)
GET void TG::__get_year(int &v, I &b, I e, iostate &err, const ctype<C> &ct) const {
    int t = read_digits<C, I>(b, e, err, ct, 4);
    if (err & ios_base::failbit) return;
    if (t < 69) t += 2000;
    else if (t <= 99) t += 1900;
    v = t - 1900;
}
GET void TG::__get_year4(int &v, I &b, I e, iostate &err, const ctype<C> &ct) const {
    int t = read_digits<C, I>(b, e, err, ct, 4);
    if (!(err & ios_base::failbit)) v = t - 1900;
}
GET void TG::__get_white_space(I &b, I e, iostate &err, const ctype<C> &ct) const {
    while (!(b == e) && ct.is(ctype_base::space, *b)) ++b;
    if (b == e) err |= ios_base::eofbit;
}
GET void TG::__get_percent(I &b, I e, iostate &err, const ctype<C> &ct) const {
    if (b == e) {
        err |= ios_base::eofbit | ios_base::failbit;
        return;
    }
    if (ct.narrow(*b, 0) != '%') err |= ios_base::failbit;
    else {
        ++b;
        if (b == e) err |= ios_base::eofbit;
    }
}
GET void TG::__get_weekdayname(int &v, I &b, I e, iostate &err, const ctype<C> &ct) const {
    const string_type *w = this->__weeks();
    ptrdiff_t i = scan_word(b, e, w, w + 14, ct, err, true);
    if (i < 14) v = (int)(i % 7);
}
GET void TG::__get_monthname(int &v, I &b, I e, iostate &err, const ctype<C> &ct) const {
    const string_type *w = this->__months();
    ptrdiff_t i = scan_word(b, e, w, w + 24, ct, err, true);
    if (i < 24) v = (int)(i % 12);
}
GET void TG::__get_am_pm(int &hour, I &b, I e, iostate &err, const ctype<C> &ct) const {
    const string_type *w = this->__am_pm();
    if (w[0].empty() && w[1].empty()) {
        err |= ios_base::failbit;
        return;
    }
    ptrdiff_t i = scan_word(b, e, w, w + 2, ct, err, true);
    if (i == 0 && hour == 12) hour = 0;
    else if (i == 1 && hour < 12) hour += 12;
}
GET I TG::get(I b, I e, ios_base &s, iostate &err, tm *t, const C *f, const C *fe) const {
    const ctype<C> &ct = use_facet<ctype<C>>(s.getloc());
    err = ios_base::goodbit;
    while (f != fe && err == ios_base::goodbit) {
        if (b == e) {
            err = ios_base::failbit;
            break;
        }
        if (ct.narrow(*f, 0) == '%') {
            if (++f == fe) {
                err = ios_base::failbit;
                break;
            }
            char format = ct.narrow(*f, 0), modifier = 0;
            if (format == 'E' || format == '0') {
                if (++f == fe) {
                    err = ios_base::failbit;
                    break;
                }
                modifier = format;
                format = ct.narrow(*f, 0);
            }
            b = do_get(b, e, s, err, t, format, modifier);
            ++f;
        } else if (ct.is(ctype_base::space, *f)) {
            while (++f != fe && ct.is(ctype_base::space, *f)) {}
            while (!(b == e) && ct.is(ctype_base::space, *b)) ++b;
        } else if (ct.toupper(*b) == ct.toupper(*f)) {
            ++b;
            ++f;
        } else err = ios_base::failbit;
    }
    if (b == e) err |= ios_base::eofbit;
    return b;
}
GET static I get_format(const TG &g, I b, I e, ios_base &s, ios_base::iostate &err, tm *t, const char *f) {
    basic_string<C> w = widened<C>(f);
    return g.get(b, e, s, err, t, w.data(), w.data() + w.size());
}
GET I TG::do_get_time(I b, I e, ios_base &s, iostate &err, tm *t) const { return get_format<C, I>(*this, b, e, s, err, t, "%H:%M:%S"); }
GET I TG::do_get_date(I b, I e, ios_base &s, iostate &err, tm *t) const {
    const string_type &x = this->__x();
    return get(b, e, s, err, t, x.data(), x.data() + x.size());
}
GET I TG::do_get_weekday(I b, I e, ios_base &s, iostate &err, tm *t) const {
    __get_weekdayname(t->tm_wday, b, e, err, use_facet<ctype<C>>(s.getloc()));
    return b;
}
GET I TG::do_get_monthname(I b, I e, ios_base &s, iostate &err, tm *t) const {
    __get_monthname(t->tm_mon, b, e, err, use_facet<ctype<C>>(s.getloc()));
    return b;
}
GET I TG::do_get_year(I b, I e, ios_base &s, iostate &err, tm *t) const {
    __get_year(t->tm_year, b, e, err, use_facet<ctype<C>>(s.getloc()));
    return b;
}
GET I TG::do_get(I b, I e, ios_base &s, iostate &err, tm *t, char format, char) const {
    err = ios_base::goodbit;
    const ctype<C> &ct = use_facet<ctype<C>>(s.getloc());
    auto expand = [&](const string_type &f) { b = get(b, e, s, err, t, f.data(), f.data() + f.size()); };
    switch (format) {
    case 'a': case 'A': __get_weekdayname(t->tm_wday, b, e, err, ct); break;
    case 'b': case 'B': case 'h': __get_monthname(t->tm_mon, b, e, err, ct); break;
    case 'c': expand(this->__c()); break;
    case 'd': case 'e': __get_day(t->tm_mday, b, e, err, ct); break;
    case 'D': return get_format<C, I>(*this, b, e, s, err, t, "%m/%d/%y");
    case 'F': return get_format<C, I>(*this, b, e, s, err, t, "%Y-%m-%d");
    case 'H': __get_hour(t->tm_hour, b, e, err, ct); break;
    case 'I': __get_12_hour(t->tm_hour, b, e, err, ct); break;
    case 'j': __get_day_year_num(t->tm_yday, b, e, err, ct); break;
    case 'm': __get_month(t->tm_mon, b, e, err, ct); break;
    case 'M': __get_minute(t->tm_min, b, e, err, ct); break;
    case 'n': case 't': __get_white_space(b, e, err, ct); break;
    case 'p': __get_am_pm(t->tm_hour, b, e, err, ct); break;
    case 'r': return get_format<C, I>(*this, b, e, s, err, t, "%I:%M:%S %p");
    case 'R': return get_format<C, I>(*this, b, e, s, err, t, "%H:%M");
    case 'S': __get_second(t->tm_sec, b, e, err, ct); break;
    case 'T': return get_format<C, I>(*this, b, e, s, err, t, "%H:%M:%S");
    case 'w': __get_weekday(t->tm_wday, b, e, err, ct); break;
    case 'x': return do_get_date(b, e, s, err, t);
    case 'X': expand(this->__X()); break;
    case 'y': __get_year(t->tm_year, b, e, err, ct); break;
    case 'Y': __get_year4(t->tm_year, b, e, err, ct); break;
    case '%': __get_percent(b, e, err, ct); break;
    default: err |= ios_base::failbit;
    }
    return b;
}
template class time_get<char>;
template class time_get<wchar_t>;
template class time_get_byname<char>;
template class time_get_byname<wchar_t>;

/* ---- time_put ---- */
__time_put::__time_put(const char *name) : __loc_() { require("time_put_byname", name); }
__time_put::__time_put(const string &name) : __time_put(name.c_str()) {}
__time_put::~__time_put() {}
void __time_put::__do_put(char *nb, char *&ne, const tm *t, char format, char modifier) const {
    char f[4] = {'%', modifier ? modifier : format, modifier ? format : (char)0, 0};
    ne = nb + strftime(nb, (size_t)(ne - nb), f, t);
}
void __time_put::__do_put(wchar_t *wb, wchar_t *&we, const tm *t, char format, char modifier) const {
    char text[100], *end = text + sizeof text;
    __do_put(text, end, t, format, modifier);
    const char *next;
    mbstate_t state = mbstate_t();
    use_facet<codecvt<wchar_t, char, mbstate_t>>(locale::classic()).in(state, text, end, next, wb, we, we);
}
#define PUT template <class C, class O>
PUT locale::id time_put<C, O>::id;
PUT time_put<C, O>::~time_put() {}
PUT O time_put<C, O>::put(O o, ios_base &s, C fill, const tm *t, const C *f, const C *fe) const {
    const ctype<C> &ct = use_facet<ctype<C>>(s.getloc());
    for (; f != fe; ++f) {
        if (ct.narrow(*f, 0) != '%') {
            *o = *f;
            ++o;
            continue;
        }
        if (++f == fe) {
            *o = f[-1];
            break;
        }
        char format = ct.narrow(*f, 0), modifier = 0;
        if (format == 'E' || format == 'O') {
            if (++f == fe) {
                *o = f[-2];
                *o = f[-1];
                break;
            }
            modifier = format;
            format = ct.narrow(*f, 0);
        }
        o = do_put(o, s, fill, t, format, modifier);
    }
    return o;
}
PUT O time_put<C, O>::do_put(O o, ios_base &, C, const tm *t, char format, char modifier) const {
    C text[100], *end = text + 100;
    __do_put(text, end, t, format, modifier);
    return o.__write(text, end - text);
}
template class time_put<char>;
template class time_put<wchar_t>;
template class time_put_byname<char>;
template class time_put_byname<wchar_t>;

/* ---- messages: no catalogs exist, so every message is its fallback ---- */
TIME locale::id messages<C>::id;
TIME messages_base::catalog messages<C>::do_open(const string &, const locale &) const { return -1; }
TIME basic_string<C> messages<C>::do_get(catalog, int, int, const string_type &fallback) const { return fallback; }
TIME void messages<C>::do_close(catalog) const {}
template class messages<char>;
template class messages<wchar_t>;
template class messages_byname<char>;
template class messages_byname<wchar_t>;

} // namespace __1
} // namespace std
