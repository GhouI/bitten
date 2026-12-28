/* The rest of the standard facets: collation, money, time, messages and
 * character set conversion. */
#ifndef BITTEN_LIBCXX_FACETS_H
#define BITTEN_LIBCXX_FACETS_H
#include "ios.h"

namespace std {
inline namespace __1 {

/* ---- collate ---- */
template <class C> class collate : public locale::facet {
public:
    typedef C char_type;
    typedef basic_string<C> string_type;
    explicit collate(size_t refs = 0) : locale::facet(refs) {}
    static locale::id id;
protected:
    ~collate();
    virtual int do_compare(const C *, const C *, const C *, const C *) const;
    virtual string_type do_transform(const C *, const C *) const;
    virtual long do_hash(const C *, const C *) const;
};
template <class C> class collate_byname;
#define COLLATE_BYNAME_CLASS(C)                                                               \
    template <> class collate_byname<C> : public collate<C> {                                 \
        void *__l_;                                                                           \
    public:                                                                                   \
        explicit collate_byname(const char *, size_t refs = 0);                               \
        explicit collate_byname(const string &, size_t refs = 0);                             \
    protected:                                                                                \
        ~collate_byname();                                                                    \
        int do_compare(const C *, const C *, const C *, const C *) const override;            \
        basic_string<C> do_transform(const C *, const C *) const override;                    \
    }
COLLATE_BYNAME_CLASS(char);
COLLATE_BYNAME_CLASS(wchar_t);
#undef COLLATE_BYNAME_CLASS

/* ---- codecvt ---- */
template <class I, class E, class S> class codecvt_byname : public codecvt<I, E, S> {
public:
    explicit codecvt_byname(const char *, size_t refs = 0) : codecvt<I, E, S>(refs) {}
    explicit codecvt_byname(const string &, size_t refs = 0) : codecvt<I, E, S>(refs) {}
protected:
    ~codecvt_byname();
};
template <> class codecvt_byname<wchar_t, char, mbstate_t> : public codecvt<wchar_t, char, mbstate_t> {
public:
    explicit codecvt_byname(const char *name, size_t refs = 0) : codecvt(name, refs) {}
    explicit codecvt_byname(const string &name, size_t refs = 0) : codecvt(name.c_str(), refs) {}
protected:
    ~codecvt_byname();
};

/* The <codecvt> header's facets, on the base classes programs derive from. */
enum codecvt_mode { consume_header = 4, generate_header = 2, little_endian = 1 };
#define CODECVT_MEMBERS(I)                                                                                       \
    typedef codecvt_base::result result;                                                                         \
    result do_out(mbstate_t &, const I *, const I *, const I *&, char *, char *, char *&) const override;        \
    result do_in(mbstate_t &, const char *, const char *, const char *&, I *, I *, I *&) const override;         \
    result do_unshift(mbstate_t &, char *, char *, char *&) const override;                                      \
    int do_encoding() const noexcept override;                                                                   \
    bool do_always_noconv() const noexcept override;                                                             \
    int do_length(mbstate_t &, const char *, const char *, size_t) const override;                               \
    int do_max_length() const noexcept override
template <class I> class __codecvt_utf8 : public codecvt<I, char, mbstate_t> {
    unsigned long __maxcode_;
    codecvt_mode __mode_;
protected:
    CODECVT_MEMBERS(I);
};
template <class I, bool LittleEndian> class __codecvt_utf16 : public codecvt<I, char, mbstate_t> {
    unsigned long __maxcode_;
    codecvt_mode __mode_;
protected:
    CODECVT_MEMBERS(I);
};
template <class I> class __codecvt_utf8_utf16 : public codecvt<I, char, mbstate_t> {
    unsigned long __maxcode_;
    codecvt_mode __mode_;
protected:
    CODECVT_MEMBERS(I);
};
#undef CODECVT_MEMBERS

/* ---- money ---- */
class money_base {
public:
    enum part { none, space, symbol, sign, value };
    struct pattern { char field[4]; };
};
template <class C, bool International = false> class moneypunct : public locale::facet, public money_base {
public:
    typedef basic_string<C> string_type;
    explicit moneypunct(size_t refs = 0) : locale::facet(refs) {}
    C decimal_point() const { return do_decimal_point(); }
    C thousands_sep() const { return do_thousands_sep(); }
    string grouping() const { return do_grouping(); }
    string_type curr_symbol() const { return do_curr_symbol(); }
    string_type positive_sign() const { return do_positive_sign(); }
    string_type negative_sign() const { return do_negative_sign(); }
    int frac_digits() const { return do_frac_digits(); }
    pattern pos_format() const { return do_pos_format(); }
    pattern neg_format() const { return do_neg_format(); }
    static locale::id id;
    static const bool intl = International;
protected:
    ~moneypunct() {}
    virtual C do_decimal_point() const;
    virtual C do_thousands_sep() const;
    virtual string do_grouping() const;
    virtual string_type do_curr_symbol() const;
    virtual string_type do_positive_sign() const;
    virtual string_type do_negative_sign() const;
    virtual int do_frac_digits() const;
    virtual pattern do_pos_format() const;
    virtual pattern do_neg_format() const;
};
template <class C, bool International = false> class moneypunct_byname : public moneypunct<C, International> {
public:
    typedef money_base::pattern pattern;
    typedef basic_string<C> string_type;
    explicit moneypunct_byname(const char *name, size_t refs = 0) : moneypunct<C, International>(refs) { init(name); }
    explicit moneypunct_byname(const string &name, size_t refs = 0) : moneypunct<C, International>(refs) { init(name.c_str()); }
protected:
    ~moneypunct_byname() {}
    C do_decimal_point() const override;
    C do_thousands_sep() const override;
    string do_grouping() const override;
    string_type do_curr_symbol() const override;
    string_type do_positive_sign() const override;
    string_type do_negative_sign() const override;
    int do_frac_digits() const override;
    pattern do_pos_format() const override;
    pattern do_neg_format() const override;
private:
    C __decimal_point_, __thousands_sep_;
    string __grouping_;
    string_type __curr_symbol_, __positive_sign_, __negative_sign_;
    int __frac_digits_;
    pattern __pos_format_, __neg_format_;
    void init(const char *);
};

template <class T, class D> class unique_ptr {
    T *__p;
    D __d;
public:
    unique_ptr(T *p, D d) : __p(p), __d(d) {}
    unique_ptr(const unique_ptr &) = delete;
    ~unique_ptr() { reset(); }
    T *get() const { return __p; }
    T *release() { T *p = __p; __p = nullptr; return p; }
    void reset(T *p = nullptr) { T *old = __p; __p = p; if (old) __d(old); }
    void set_deleter(D d) { __d = d; }
};
template <class C> struct __money_get {
    static void __gather_info(bool intl, const locale &, money_base::pattern &, C &point, C &sep, string &grouping,
                              basic_string<C> &symbol, basic_string<C> &plus, basic_string<C> &minus, int &frac);
};
template <class C, class I = istreambuf_iterator<C>> class money_get : public locale::facet, private __money_get<C> {
public:
    typedef basic_string<C> string_type;
    explicit money_get(size_t refs = 0) : locale::facet(refs) {}
    static locale::id id;
protected:
    ~money_get() {}
    virtual I do_get(I, I, bool, ios_base &, ios_base::iostate &, long double &) const;
    virtual I do_get(I, I, bool, ios_base &, ios_base::iostate &, string_type &) const;
private:
    static bool __do_get(I &b, I e, bool intl, const locale &, ios_base::fmtflags, ios_base::iostate &err, bool &negative,
                         const ctype<C> &, unique_ptr<C, void (*)(void *)> &wb, C *&wn, C *we);
};
template <class C> struct __money_put {
    static void __gather_info(bool intl, bool negative, const locale &, money_base::pattern &, C &point, C &sep,
                              string &grouping, basic_string<C> &symbol, basic_string<C> &sign, int &frac);
    static void __format(C *mb, C *&mi, C *&me, ios_base::fmtflags, const C *db, const C *de, const ctype<C> &,
                         bool negative, const money_base::pattern &, C point, C sep, const string &grouping,
                         const basic_string<C> &symbol, const basic_string<C> &sign, int frac);
};
template <class C, class O = ostreambuf_iterator<C>> class money_put : public locale::facet, private __money_put<C> {
public:
    typedef basic_string<C> string_type;
    explicit money_put(size_t refs = 0) : locale::facet(refs) {}
    static locale::id id;
protected:
    ~money_put() {}
    virtual O do_put(O, bool intl, ios_base &, C, long double) const;
    virtual O do_put(O, bool intl, ios_base &, C, const string_type &) const;
};

/* ---- time ---- */
class time_base {
public:
    enum dateorder { no_order, dmy, mdy, ymd, ydm };
};
class __time_get {
protected:
    void *__loc_;
    explicit __time_get(const char *);
    explicit __time_get(const string &);
    ~__time_get();
};
/* The words and formats of a language: the C ones, or a named locale's. */
template <class C> class __time_get_c_storage {
protected:
    typedef basic_string<C> string_type;
    virtual const string_type *__weeks() const;
    virtual const string_type *__months() const;
    virtual const string_type *__am_pm() const;
    virtual const string_type &__c() const;
    virtual const string_type &__r() const;
    virtual const string_type &__x() const;
    virtual const string_type &__X() const;
    ~__time_get_c_storage() {}
};
template <class C> class __time_get_storage : public __time_get {
protected:
    typedef basic_string<C> string_type;
    string_type __weeks_[14], __months_[24], __am_pm_[2], __c_, __r_, __x_, __X_;
    explicit __time_get_storage(const char *);
    explicit __time_get_storage(const string &);
    ~__time_get_storage() {}
    time_base::dateorder __do_date_order() const;
private:
    void init(const ctype<C> &);
    string_type __analyze(char, const ctype<C> &);
};
template <class C, class I = istreambuf_iterator<C>>
class time_get : public locale::facet, public time_base, private __time_get_c_storage<C> {
public:
    typedef basic_string<C> string_type;
    typedef ios_base::iostate iostate;
    explicit time_get(size_t refs = 0) : locale::facet(refs) {}
    I get(I, I, ios_base &, iostate &, tm *, const C *, const C *) const;
    static locale::id id;
protected:
    ~time_get() {}
    virtual dateorder do_date_order() const;
    virtual I do_get_time(I, I, ios_base &, iostate &, tm *) const;
    virtual I do_get_date(I, I, ios_base &, iostate &, tm *) const;
    virtual I do_get_weekday(I, I, ios_base &, iostate &, tm *) const;
    virtual I do_get_monthname(I, I, ios_base &, iostate &, tm *) const;
    virtual I do_get_year(I, I, ios_base &, iostate &, tm *) const;
    virtual I do_get(I, I, ios_base &, iostate &, tm *, char format, char modifier) const;
private:
    void __get_white_space(I &, I, iostate &, const ctype<C> &) const;
    void __get_percent(I &, I, iostate &, const ctype<C> &) const;
    void __get_weekdayname(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_monthname(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_day(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_month(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_year(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_year4(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_hour(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_12_hour(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_am_pm(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_minute(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_second(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_weekday(int &, I &, I, iostate &, const ctype<C> &) const;
    void __get_day_year_num(int &, I &, I, iostate &, const ctype<C> &) const;
};
template <class C, class I = istreambuf_iterator<C>>
class time_get_byname : public time_get<C, I>, private __time_get_storage<C> {
public:
    typedef basic_string<C> string_type;
    explicit time_get_byname(const char *name, size_t refs = 0) : time_get<C, I>(refs), __time_get_storage<C>(name) {}
    explicit time_get_byname(const string &name, size_t refs = 0) : time_get<C, I>(refs), __time_get_storage<C>(name) {}
protected:
    ~time_get_byname() {}
    time_base::dateorder do_date_order() const override { return this->__do_date_order(); }
private:
    const string_type *__weeks() const override { return this->__weeks_; }
    const string_type *__months() const override { return this->__months_; }
    const string_type *__am_pm() const override { return this->__am_pm_; }
    const string_type &__c() const override { return this->__c_; }
    const string_type &__r() const override { return this->__r_; }
    const string_type &__x() const override { return this->__x_; }
    const string_type &__X() const override { return this->__X_; }
};
class __time_put {
    void *__loc_;
protected:
    __time_put() : __loc_() {}
    explicit __time_put(const char *);
    explicit __time_put(const string &);
    ~__time_put();
    void __do_put(char *nb, char *&ne, const tm *, char format, char modifier) const;
    void __do_put(wchar_t *wb, wchar_t *&we, const tm *, char format, char modifier) const;
};
template <class C, class O = ostreambuf_iterator<C>> class time_put : public locale::facet, private __time_put {
public:
    explicit time_put(size_t refs = 0) : locale::facet(refs) {}
    O put(O, ios_base &, C, const tm *, const C *, const C *) const;
    static locale::id id;
protected:
    ~time_put();
    virtual O do_put(O, ios_base &, C, const tm *, char format, char modifier) const;
    explicit time_put(const char *name, size_t refs) : locale::facet(refs), __time_put(name) {}
    explicit time_put(const string &name, size_t refs) : locale::facet(refs), __time_put(name) {}
};
template <class C, class O = ostreambuf_iterator<C>> class time_put_byname : public time_put<C, O> {
public:
    explicit time_put_byname(const char *name, size_t refs = 0) : time_put<C, O>(name, refs) {}
    explicit time_put_byname(const string &name, size_t refs = 0) : time_put<C, O>(name, refs) {}
protected:
    ~time_put_byname() {}
};

/* ---- messages ---- */
class messages_base {
public:
    typedef ptrdiff_t catalog;
};
template <class C> class messages : public locale::facet, public messages_base {
public:
    typedef basic_string<C> string_type;
    explicit messages(size_t refs = 0) : locale::facet(refs) {}
    static locale::id id;
protected:
    ~messages() {}
    virtual catalog do_open(const string &, const locale &) const;
    virtual string_type do_get(catalog, int set, int message, const string_type &fallback) const;
    virtual void do_close(catalog) const;
};
template <class C> class messages_byname : public messages<C> {
public:
    explicit messages_byname(const char *, size_t refs = 0) : messages<C>(refs) {}
    explicit messages_byname(const string &, size_t refs = 0) : messages<C>(refs) {}
protected:
    ~messages_byname() {}
};

} // namespace __1
} // namespace std
#endif
