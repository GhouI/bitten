/* What <regex>, a header otherwise, leaves to the library. */
#include "ios.h"

namespace std {
inline namespace __1 {

/* ---- errors ---- */
namespace regex_constants {
enum error_type {
    error_collate = 1, error_ctype, error_escape, error_backref, error_brack, error_paren, error_brace, error_badbrace,
    error_range, error_space, error_badrepeat, error_complexity, error_stack, __re_err_grammar, __re_err_empty,
    __re_err_unknown, __re_err_parse
};
enum match_flag_type { match_default = 0 };
}
class regex_error : public runtime_error {
    regex_constants::error_type __code_;
public:
    explicit regex_error(regex_constants::error_type);
    ~regex_error() noexcept override;
};
static const char *describe(regex_constants::error_type e) {
    static const char *const text[] = {
        "Unknown error type",
        "The expression contained an invalid collating element name.",
        "The expression contained an invalid character class name.",
        "The expression contained an invalid escaped character, or a trailing escape.",
        "The expression contained an invalid back reference.",
        "The expression contained mismatched [ and ].",
        "The expression contained mismatched ( and ).",
        "The expression contained mismatched { and }.",
        "The expression contained an invalid range in a {} expression.",
        "The expression contained an invalid character range, such as [b-a] in most encodings.",
        "There was insufficient memory to convert the expression into a finite state machine.",
        "One of *?+{ was not preceded by a valid regular expression.",
        "The complexity of an attempted match against a regular expression exceeded a pre-set level.",
        "There was insufficient memory to determine whether the regular expression could match the specified character sequence.",
        "An invalid regex grammar has been requested.",
        "An empty regex is not allowed in the POSIX grammar.",
        "The parser did not consume the entire regular expression.",
    };
    return (unsigned)e < sizeof text / sizeof *text ? text[e] : text[0];
}
regex_error::regex_error(regex_constants::error_type e) : runtime_error(describe(e)), __code_(e) {}
regex_error::~regex_error() noexcept {}

/* ---- "." ----
 * One node of the compiled expression, called by the program's own copy of
 * the matcher: these layouts and codes are the header's. */
template <class C> struct __node;
template <class C> struct __state {
    enum { __accept_and_consume = -995, __reject = -993 };
    int __do_;
    const C *__first_, *__current_, *__last_;
    void *__sub_matches_[3], *__loop_data_[3]; /* vectors */
    const __node<C> *__node_;
    regex_constants::match_flag_type __flags_;
    bool __at_first_;
};
template <class C> struct __node {
    virtual ~__node() {}
    virtual void __exec(__state<C> &) const {}
    virtual void __exec_split(bool, __state<C> &) const {}
};
template <class C> struct __owns_one_state : __node<C> {
    __node<C> *__first_;
    ~__owns_one_state() override { delete __first_; }
};
template <class C> struct __match_any_but_newline : __owns_one_state<C> {
    void __exec(__state<C> &) const override;
};
template <class C> static bool ends_line(C c) {
    return c == '\n' || c == '\r' || (sizeof(C) > 1 && ((uint32_t)c == 0x2028 || (uint32_t)c == 0x2029));
}
template <class C> static void match_any_but_newline(const __owns_one_state<C> &node, __state<C> &s) {
    if (s.__current_ == s.__last_ || ends_line(*s.__current_)) {
        s.__do_ = __state<C>::__reject;
        s.__node_ = nullptr;
        return;
    }
    s.__do_ = __state<C>::__accept_and_consume;
    s.__current_++;
    s.__node_ = node.__first_;
}
template <> void __match_any_but_newline<char>::__exec(__state<char> &s) const { match_any_but_newline(*this, s); }
template <> void __match_any_but_newline<wchar_t>::__exec(__state<wchar_t> &s) const { match_any_but_newline(*this, s); }

/* ---- [[:class:]] and [[.name.]] ---- */
ctype_base::mask __get_classname(const char *name, bool ignore_case) {
    static const struct { const char *name; ctype_base::mask mask; } classes[] = {
        {"alnum", ctype_base::alnum}, {"alpha", ctype_base::alpha}, {"blank", ctype_base::blank},
        {"cntrl", ctype_base::cntrl}, {"d", ctype_base::digit},     {"digit", ctype_base::digit},
        {"graph", ctype_base::graph}, {"lower", ctype_base::lower}, {"print", ctype_base::print},
        {"punct", ctype_base::punct}, {"s", ctype_base::space},     {"space", ctype_base::space},
        {"upper", ctype_base::upper}, {"w", ctype_base::__regex_word}, {"xdigit", ctype_base::xdigit},
    };
    for (auto &c : classes) {
        if (strcmp(c.name, name)) continue;
        if (c.mask == ctype_base::__regex_word) return c.mask | ctype_base::alnum | ctype_base::upper | ctype_base::lower;
        return ignore_case && (c.mask & (ctype_base::lower | ctype_base::upper)) ? c.mask | ctype_base::alpha : c.mask;
    }
    return 0;
}
/* POSIX's names for the characters of the portable character set. */
string __get_collation_name(const char *name) {
    static const char *const control[] = {
        "NUL", "SOH", "STX", "ETX", "EOT", "ENQ", "ACK", "alert", "backspace", "tab", "newline", "vertical-tab",
        "form-feed", "carriage-return", "SO", "SI", "DLE", "DC1", "DC2", "DC3", "DC4", "NAK", "SYN", "ETB", "CAN", "EM",
        "SUB", "ESC", "IS4", "IS3", "IS2", "IS1", "space", "exclamation-mark", "quotation-mark", "number-sign",
        "dollar-sign", "percent-sign", "ampersand", "apostrophe", "left-parenthesis", "right-parenthesis", "asterisk",
        "plus-sign", "comma", "hyphen", "period", "slash", "zero", "one", "two", "three", "four", "five", "six", "seven",
        "eight", "nine", "colon", "semicolon", "less-than-sign", "equals-sign", "greater-than-sign", "question-mark",
        "commercial-at",
    };
    static const struct { const char *name; char c; } others[] = {
        {"left-square-bracket", '['}, {"backslash", '\\'}, {"reverse-solidus", '\\'}, {"right-square-bracket", ']'},
        {"circumflex", '^'}, {"circumflex-accent", '^'}, {"underscore", '_'}, {"low-line", '_'}, {"grave-accent", '`'},
        {"left-brace", '{'}, {"left-curly-bracket", '{'}, {"vertical-line", '|'}, {"right-brace", '}'},
        {"right-curly-bracket", '}'}, {"tilde", '~'}, {"DEL", 0x7f}, {"hyphen-minus", '-'}, {"full-stop", '.'},
        {"solidus", '/'},
    };
    if ((name[0] | 32) >= 'a' && (name[0] | 32) <= 'z' && !name[1]) return string(1, name[0]);
    for (size_t c = 0; c < sizeof control / sizeof *control; c++)
        if (!strcmp(control[c], name)) return string(1, (char)c);
    for (auto &o : others)
        if (!strcmp(o.name, name)) return string(1, o.c);
    return string();
}

} // namespace __1
} // namespace std
