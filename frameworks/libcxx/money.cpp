/* The money facets: moneypunct, money_get and money_put. */
#include "facets.h"

namespace std {
inline namespace __1 {

template <class C> static basic_string<C> widened(const char *s) {
    basic_string<C> r;
    for (; *s; s++) r.push_back((C)*s);
    return r;
}

/* ---- moneypunct: "C" has no currency ---- */
static const money_base::pattern plain = {{money_base::symbol, money_base::sign, money_base::none, money_base::value}};
#define PUNCT template <class C, bool I>
#define MP moneypunct<C, I>
PUNCT locale::id MP::id;
PUNCT C MP::do_decimal_point() const { return (C)CHAR_MAX; }
PUNCT C MP::do_thousands_sep() const { return (C)CHAR_MAX; }
PUNCT string MP::do_grouping() const { return string(); }
PUNCT basic_string<C> MP::do_curr_symbol() const { return string_type(); }
PUNCT basic_string<C> MP::do_positive_sign() const { return string_type(); }
PUNCT basic_string<C> MP::do_negative_sign() const { return string_type(1, (C)'-'); }
PUNCT int MP::do_frac_digits() const { return 0; }
PUNCT money_base::pattern MP::do_pos_format() const { return plain; }
PUNCT money_base::pattern MP::do_neg_format() const { return plain; }
template <class C, bool I> const bool MP::intl;
template class moneypunct<char, false>;
template class moneypunct<char, true>;
template class moneypunct<wchar_t, false>;
template class moneypunct<wchar_t, true>;

struct currency { const char *region, *code, *symbol; int frac; };
static const currency currencies[] = {
    {"US", "USD ", "$", 2}, {"GB", "GBP ", "\302\243", 2}, {"JP", "JPY ", "\302\245", 0}, {"CN", "CNY ", "\302\245", 2},
    {"CA", "CAD ", "$", 2}, {"AU", "AUD ", "$", 2},        {"CH", "CHF ", "Fr.", 2},      {"KR", "KRW ", "\342\202\251", 0},
    {"IN", "INR ", "\342\202\271", 2},
};
static const currency euro = {"", "EUR ", "Eu", 2};
template <class C> static basic_string<C> decoded(const char *s);
template <> string decoded<char>(const char *s) { return s; }
template <> wstring decoded<wchar_t>(const char *s) {
    wstring r;
    for (const unsigned char *p = (const unsigned char *)s; *p;) {
        if (*p < 0x80) r.push_back(*p++);
        else if (*p < 0xe0) r.push_back((*p & 0x1f) << 6 | (p[1] & 0x3f)), p += 2;
        else r.push_back((*p & 0xf) << 12 | (p[1] & 0x3f) << 6 | (p[2] & 0x3f)), p += 3;
    }
    return r;
}
#define NAMED moneypunct_byname<C, I>
PUNCT C NAMED::do_decimal_point() const { return __decimal_point_; }
PUNCT C NAMED::do_thousands_sep() const { return __thousands_sep_; }
PUNCT string NAMED::do_grouping() const { return __grouping_; }
PUNCT basic_string<C> NAMED::do_curr_symbol() const { return __curr_symbol_; }
PUNCT basic_string<C> NAMED::do_positive_sign() const { return __positive_sign_; }
PUNCT basic_string<C> NAMED::do_negative_sign() const { return __negative_sign_; }
PUNCT int NAMED::do_frac_digits() const { return __frac_digits_; }
PUNCT money_base::pattern NAMED::do_pos_format() const { return __pos_format_; }
PUNCT money_base::pattern NAMED::do_neg_format() const { return __neg_format_; }
PUNCT void NAMED::init(const char *name) {
    if (!__known_locale(name)) __unknown_locale("moneypunct_byname", name);
    __pos_format_ = __neg_format_ = plain;
    __negative_sign_ = widened<C>("-");
    __punctuation p = __punctuation_of(name);
    if (__is_c_locale(name)) {
        __decimal_point_ = __thousands_sep_ = (C)CHAR_MAX;
        __frac_digits_ = 0;
        return;
    }
    const currency *c = &euro;
    for (const currency &each : currencies)
        if (name[0] && !strncmp(name + 3, each.region, 2)) c = &each;
    __decimal_point_ = (C)p.decimal;
    __thousands_sep_ = p.thousands ? (C)p.thousands : (C)CHAR_MAX;
    __grouping_ = p.grouping;
    __curr_symbol_ = decoded<C>(I ? c->code : c->symbol);
    __frac_digits_ = c->frac;
    __pos_format_ = __neg_format_ = {{money_base::sign, money_base::symbol, money_base::none, money_base::value}};
}
template class moneypunct_byname<char, false>;
template class moneypunct_byname<char, true>;
template class moneypunct_byname<wchar_t, false>;
template class moneypunct_byname<wchar_t, true>;

/* ---- what both directions need to know ---- */
template <class C, class P>
static void gather(const P &p, C &point, C &sep, string &grouping, basic_string<C> &symbol, int &frac) {
    point = p.decimal_point();
    sep = p.thousands_sep();
    grouping = p.grouping();
    symbol = p.curr_symbol();
    frac = p.frac_digits();
}
template <class C>
void __money_get<C>::__gather_info(bool intl, const locale &l, money_base::pattern &pattern, C &point, C &sep, string &grouping,
                                   basic_string<C> &symbol, basic_string<C> &plus, basic_string<C> &minus, int &frac) {
    auto from = [&](const auto &p) {
        gather(p, point, sep, grouping, symbol, frac);
        pattern = p.neg_format();
        plus = p.positive_sign();
        minus = p.negative_sign();
    };
    if (intl) from(use_facet<moneypunct<C, true>>(l));
    else from(use_facet<moneypunct<C, false>>(l));
}
template <class C>
void __money_put<C>::__gather_info(bool intl, bool negative, const locale &l, money_base::pattern &pattern, C &point, C &sep,
                                   string &grouping, basic_string<C> &symbol, basic_string<C> &sign, int &frac) {
    auto from = [&](const auto &p) {
        gather(p, point, sep, grouping, symbol, frac);
        pattern = negative ? p.neg_format() : p.pos_format();
        sign = negative ? p.negative_sign() : p.positive_sign();
    };
    if (intl) from(use_facet<moneypunct<C, true>>(l));
    else from(use_facet<moneypunct<C, false>>(l));
}
template struct __money_get<char>;
template struct __money_get<wchar_t>;

/* ---- money_get ---- */
static void nothing(void *) {}
/* Collects the digits, without punctuation, into [wb, wn), which moves to
 * the heap when the caller's buffer (ending at we) is too small. */
template <class C, class I>
bool money_get<C, I>::__do_get(I &b, I e, bool intl, const locale &l, ios_base::fmtflags flags, ios_base::iostate &err,
                               bool &negative, const ctype<C> &ct, unique_ptr<C, void (*)(void *)> &wb, C *&wn, C *we) {
    auto fail = [&] {
        err |= ios_base::failbit;
        return false;
    };
    if (b == e) return fail();
    money_base::pattern pattern;
    C point, sep;
    string grouping;
    string_type symbol, plus, minus, trailing_sign;
    int frac;
    __money_get<C>::__gather_info(intl, l, pattern, point, sep, grouping, symbol, plus, minus, frac);
    wn = wb.get();
    auto store = [&](C c) {
        if (wn == we) {
            size_t n = (size_t)(wn - wb.get()), cap = n ? 2 * n : 16;
            C *p = static_cast<C *>(malloc(cap * sizeof(C)));
            if (!p) throw bad_alloc();
            if (n) memcpy(p, wb.get(), n * sizeof(C));
            wb.reset(p);
            wb.set_deleter(free);
            wn = p + n;
            we = p + cap;
        }
        *wn++ = c;
    };
    auto skip_spaces = [&] { while (!(b == e) && ct.is(ctype_base::space, *b)) ++b; };
    for (int i = 0; i < 4 && !(b == e); i++) {
        switch (pattern.field[i]) {
        case money_base::space:
            if (i == 3) break;
            if (!ct.is(ctype_base::space, *b)) return fail();
            ++b;
            skip_spaces();
            break;
        case money_base::none:
            if (i != 3) skip_spaces();
            break;
        case money_base::sign: {
            const string_type *taken = nullptr;
            if (!plus.empty() && *b == plus[0]) taken = &plus;
            else if (!minus.empty() && *b == minus[0]) taken = &minus;
            if (taken) {
                negative = taken == &minus;
                if (taken->size() > 1) trailing_sign = *taken;
                ++b;
            } else if (plus.empty()) negative = false;
            else if (minus.empty()) negative = true;
            else return fail();
            break;
        }
        case money_base::symbol: {
            bool required = flags & ios_base::showbase;
            const C *s = symbol.begin(), *se = symbol.end();
            while (s != se && !(b == e) && *b == *s) {
                ++b;
                ++s;
            }
            if (required && s != se) return fail();
            break;
        }
        case money_base::value: {
            unsigned groups[64], *g = groups, in_group = 0;
            size_t digits = 0;
            for (; !(b == e); ++b) {
                C c = *b;
                if (ct.is(ctype_base::digit, c)) {
                    store(c);
                    digits++;
                    in_group++;
                } else if (!grouping.empty() && in_group && c == sep) {
                    if (g < groups + 64) *g++ = in_group;
                    in_group = 0;
                } else break;
            }
            if (g != groups && g < groups + 64) *g++ = in_group;
            if (frac > 0) {
                if (b == e || *b != point) return fail();
                ++b;
                for (int f = frac; f > 0; f--, ++b) {
                    if (b == e || !ct.is(ctype_base::digit, *b)) return fail();
                    store(*b);
                    digits++;
                }
            }
            if (!digits) return fail();
            ios_base::iostate grouped = ios_base::goodbit;
            __check_grouping(grouping, groups, g, grouped);
            if (grouped) return fail();
            break;
        }
        }
    }
    for (size_t i = 1; i < trailing_sign.size(); i++, ++b)
        if (b == e || *b != trailing_sign[i]) return fail();
    if (wn == wb.get()) return fail();
    return true;
}
#define MONEY_GET template <class C, class I> I money_get<C, I>
template <class C, class I> locale::id money_get<C, I>::id;
MONEY_GET::do_get(I b, I e, bool intl, ios_base &s, ios_base::iostate &err, long double &v) const {
    C small[100], *end;
    unique_ptr<C, void (*)(void *)> digits(small, nothing);
    bool negative = false;
    locale l = s.getloc();
    const ctype<C> &ct = use_facet<ctype<C>>(l);
    if (__do_get(b, e, intl, l, s.flags(), err, negative, ct, digits, end, small + 100)) {
        string text(negative ? "-" : "");
        for (const C *p = digits.get(); p != end; p++) text.push_back(ct.narrow(*p, '0'));
        v = strtold(text.c_str(), nullptr);
    }
    if (b == e) err |= ios_base::eofbit;
    return b;
}
MONEY_GET::do_get(I b, I e, bool intl, ios_base &s, ios_base::iostate &err, string_type &v) const {
    C small[100], *end;
    unique_ptr<C, void (*)(void *)> digits(small, nothing);
    bool negative = false;
    locale l = s.getloc();
    const ctype<C> &ct = use_facet<ctype<C>>(l);
    if (__do_get(b, e, intl, l, s.flags(), err, negative, ct, digits, end, small + 100)) {
        v.clear();
        if (negative) v.push_back(ct.widen('-'));
        const C *p = digits.get();
        while (p < end - 1 && *p == ct.widen('0')) p++;
        v.append(p, (const C *)end);
    }
    if (b == e) err |= ios_base::eofbit;
    return b;
}
template class money_get<char>;
template class money_get<wchar_t>;

/* ---- money_put ---- */
template <class C>
void __money_put<C>::__format(C *mb, C *&mi, C *&me, ios_base::fmtflags flags, const C *db, const C *de, const ctype<C> &ct,
                              bool negative, const money_base::pattern &pattern, C point, C sep, const string &grouping,
                              const basic_string<C> &symbol, const basic_string<C> &sign, int frac) {
    me = mb;
    for (char part : pattern.field) {
        switch (part) {
        case money_base::none: mi = me; break;
        case money_base::space:
            mi = me;
            *me++ = ct.widen(' ');
            break;
        case money_base::sign: if (!sign.empty()) *me++ = sign[0]; break;
        case money_base::symbol: if (flags & ios_base::showbase) me = copy(symbol.begin(), symbol.end(), me); break;
        case money_base::value: {
            if (negative) db++;
            const C *d = db;
            while (d < de && ct.is(ctype_base::digit, *d)) d++;
            C *start = me; /* built backwards, then turned round */
            if (int f = frac; f > 0) {
                for (; d > db && f > 0; f--) *me++ = *--d;
                for (; f > 0; f--) *me++ = ct.widen('0');
                *me++ = point;
            }
            if (d == db) *me++ = ct.widen('0');
            size_t group = 0;
            for (int n = 0; d != db; n++) {
                char size = grouping.empty() ? CHAR_MAX : grouping[group];
                if (size > 0 && size < CHAR_MAX && n == size) {
                    *me++ = sep;
                    n = 0;
                    if (group + 1 < grouping.size()) group++;
                }
                *me++ = *--d;
            }
            reverse(start, me);
            break;
        }
        }
    }
    if (sign.size() > 1) me = copy(sign.begin() + 1, sign.end(), me);
    ios_base::fmtflags adjust = flags & ios_base::adjustfield;
    if (adjust == ios_base::left) mi = me;
    else if (adjust != ios_base::internal) mi = mb;
}
template struct __money_put<char>;
template struct __money_put<wchar_t>;
template <class C, class O> locale::id money_put<C, O>::id;
template <class C, class O> O money_put<C, O>::do_put(O o, bool intl, ios_base &s, C fill, long double v) const {
    char small[64];
    int n = snprintf(small, sizeof small, "%.0Lf", v);
    string text((size_t)n + 1, 0);
    snprintf(text.data(), (size_t)n + 1, "%.0Lf", v);
    string_type digits((size_t)n, C());
    use_facet<ctype<C>>(s.getloc()).widen(text.data(), text.data() + n, digits.data());
    return do_put(o, intl, s, fill, digits);
}
template <class C, class O> O money_put<C, O>::do_put(O o, bool intl, ios_base &s, C fill, const string_type &digits) const {
    locale l = s.getloc();
    const ctype<C> &ct = use_facet<ctype<C>>(l);
    bool negative = !digits.empty() && digits[0] == ct.widen('-');
    money_base::pattern pattern;
    C point, sep;
    string grouping;
    string_type symbol, sign;
    int frac;
    __money_put<C>::__gather_info(intl, negative, l, pattern, point, sep, grouping, symbol, sign, frac);
    string_type out(2 * digits.size() + (size_t)max(frac, 0) + symbol.size() + sign.size() + 8, C());
    C *mi, *me;
    __money_put<C>::__format(out.data(), mi, me, s.flags(), digits.data(), digits.data() + digits.size(), ct, negative, pattern,
                             point, sep, grouping, symbol, sign, frac);
    return pad_and_output(o, (const C *)out.data(), (const C *)mi, (const C *)me, s, fill);
}
template class money_put<char>;
template class money_put<wchar_t>;

} // namespace __1
} // namespace std
