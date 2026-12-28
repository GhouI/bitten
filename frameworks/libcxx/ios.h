/* Streams and locale: declarations shared by the sources that implement
 * them. Class layouts and virtual orders are ABI (see std.h). */
#ifndef BITTEN_LIBCXX_IOS_H
#define BITTEN_LIBCXX_IOS_H
#include "std.h"

namespace std {
inline namespace __1 {

/* ---- <locale>: the handle, facets and their ids ---- */
class ios_base;
class locale {
public:
    class facet : public __shared_count {
    protected:
        explicit facet(size_t refs = 0) : __shared_count((long)refs - 1) {}
        virtual ~facet();
    private:
        virtual void __on_zero_shared() noexcept;
    };
    /* A facet class's index, handed out on first use. */
    class id {
        unsigned long __flag_;
        int32_t __id_;
        static int32_t __next_id;
    public:
        constexpr id() : __flag_(0), __id_(0) {}
        long __get();
    };
    typedef int category;
    static const category none = 0, collate = 1, ctype = 2, monetary = 4, numeric = 8, time = 16, messages = 32,
                          all = collate | ctype | monetary | numeric | time | messages;

    locale() noexcept;
    locale(const locale &) noexcept;
    explicit locale(const char *);
    explicit locale(const string &);
    locale(const locale &, const char *, category);
    locale(const locale &, const string &, category);
    locale(const locale &, const locale &, category);
    ~locale();
    const locale &operator=(const locale &) noexcept;
    string name() const;
    bool operator==(const locale &) const;
    static locale global(const locale &);
    static const locale &classic();
    static locale &__global();
    void __install_ctor(const locale &, facet *, long);
    bool has_facet(id &) const;
    const facet *use_facet(id &) const;

    class __imp;
private:
    __imp *__locale_;
};
template <class F> const F &use_facet(const locale &l) { return static_cast<const F &>(*l.use_facet(F::id)); }

class ctype_base {
public:
    typedef uint32_t mask; /* Darwin's <_ctype.h> bits */
    static const mask space = 0x4000, print = 0x40000, cntrl = 0x200, upper = 0x8000, lower = 0x1000, alpha = 0x100,
                      digit = 0x400, punct = 0x2000, xdigit = 0x10000, blank = 0x20000, __regex_word = 0x80,
                      alnum = alpha | digit, graph = alnum | punct;
};
template <class C> class ctype;
template <> class ctype<wchar_t> : public locale::facet, public ctype_base {
public:
    typedef wchar_t char_type;
    explicit ctype(size_t refs = 0) : locale::facet(refs) {}
    bool is(mask m, char_type c) const { return do_is(m, c); }
    char_type widen(char c) const { return do_widen(c); }
    const char *widen(const char *b, const char *e, char_type *to) const { return do_widen(b, e, to); }
    char narrow(char_type c, char d) const { return do_narrow(c, d); }
    char_type toupper(char_type c) const { return do_toupper(c); }
    char_type tolower(char_type c) const { return do_tolower(c); }
    static locale::id id;
protected:
    ~ctype();
    virtual bool do_is(mask, char_type) const;
    virtual const char_type *do_is(const char_type *, const char_type *, mask *) const;
    virtual const char_type *do_scan_is(mask, const char_type *, const char_type *) const;
    virtual const char_type *do_scan_not(mask, const char_type *, const char_type *) const;
    virtual char_type do_toupper(char_type) const;
    virtual const char_type *do_toupper(char_type *, const char_type *) const;
    virtual char_type do_tolower(char_type) const;
    virtual const char_type *do_tolower(char_type *, const char_type *) const;
    virtual char_type do_widen(char) const;
    virtual const char *do_widen(const char *, const char *, char_type *) const;
    virtual char do_narrow(char_type, char) const;
    virtual const char_type *do_narrow(const char_type *, const char_type *, char, char *) const;
};
template <> class ctype<char> : public locale::facet, public ctype_base {
    const mask *__tab_;
    bool __del_;
public:
    typedef char char_type;
    explicit ctype(const mask *tab = nullptr, bool del = false, size_t refs = 0);
    bool is(mask m, char_type c) const { return (signed char)c >= 0 && (__tab_[(int)c] & m); }
    char_type widen(char c) const { return do_widen(c); }
    const char *widen(const char *b, const char *e, char_type *to) const { return do_widen(b, e, to); }
    char narrow(char_type c, char d) const { return do_narrow(c, d); }
    char_type toupper(char_type c) const { return do_toupper(c); }
    char_type tolower(char_type c) const { return do_tolower(c); }
    static locale::id id;
    static const size_t table_size = 256;
    static const mask *classic_table() noexcept;
protected:
    ~ctype();
    virtual char_type do_toupper(char_type) const;
    virtual const char_type *do_toupper(char_type *, const char_type *) const;
    virtual char_type do_tolower(char_type) const;
    virtual const char_type *do_tolower(char_type *, const char_type *) const;
    virtual char_type do_widen(char) const;
    virtual const char *do_widen(const char *, const char *, char_type *) const;
    virtual char do_narrow(char_type, char) const;
    virtual const char_type *do_narrow(const char_type *, const char_type *, char, char *) const;
};
template <class C> class ctype_byname;
template <> class ctype_byname<char> : public ctype<char> {
    void *__l_;
public:
    explicit ctype_byname(const char *, size_t = 0);
    explicit ctype_byname(const string &, size_t = 0);
protected:
    ~ctype_byname();
    char_type do_toupper(char_type) const override;
    const char_type *do_toupper(char_type *, const char_type *) const override;
    char_type do_tolower(char_type) const override;
    const char_type *do_tolower(char_type *, const char_type *) const override;
};
template <> class ctype_byname<wchar_t> : public ctype<wchar_t> {
    void *__l_;
public:
    explicit ctype_byname(const char *, size_t = 0);
    explicit ctype_byname(const string &, size_t = 0);
protected:
    ~ctype_byname();
    bool do_is(mask, char_type) const override;
    const char_type *do_is(const char_type *, const char_type *, mask *) const override;
    const char_type *do_scan_is(mask, const char_type *, const char_type *) const override;
    const char_type *do_scan_not(mask, const char_type *, const char_type *) const override;
    char_type do_toupper(char_type) const override;
    const char_type *do_toupper(char_type *, const char_type *) const override;
    char_type do_tolower(char_type) const override;
    const char_type *do_tolower(char_type *, const char_type *) const override;
    char_type do_widen(char) const override;
    const char *do_widen(const char *, const char *, char_type *) const override;
    char do_narrow(char_type, char) const override;
    const char_type *do_narrow(const char_type *, const char_type *, char, char *) const override;
};

template <class C> class numpunct : public locale::facet {
public:
    typedef C char_type;
    typedef basic_string<C> string_type;
    explicit numpunct(size_t refs = 0);
    C decimal_point() const { return do_decimal_point(); }
    C thousands_sep() const { return do_thousands_sep(); }
    string grouping() const { return do_grouping(); }
    string_type truename() const { return do_truename(); }
    string_type falsename() const { return do_falsename(); }
    static locale::id id;
protected:
    ~numpunct();
    virtual char_type do_decimal_point() const;
    virtual char_type do_thousands_sep() const;
    virtual string do_grouping() const;
    virtual string_type do_truename() const;
    virtual string_type do_falsename() const;
    char_type __decimal_point_, __thousands_sep_;
    string __grouping_;
};
template <class C> class numpunct_byname : public numpunct<C> {
public:
    explicit numpunct_byname(const char *, size_t = 0);
    explicit numpunct_byname(const string &, size_t = 0);
protected:
    ~numpunct_byname();
private:
    void __init(const char *);
};

/* ---- <ios> ---- */
class ios_base {
public:
    class failure : public system_error {
    public:
        explicit failure(const string &, const error_code &);
        explicit failure(const char *, const error_code &);
        failure(const failure &) = default;
        ~failure() noexcept override;
    };
    typedef unsigned int fmtflags, iostate, openmode;
    static const fmtflags boolalpha = 0x1, dec = 0x2, fixed = 0x4, hex = 0x8, internal = 0x10, left = 0x20, oct = 0x40,
                          right = 0x80, scientific = 0x100, showbase = 0x200, showpoint = 0x400, showpos = 0x800,
                          skipws = 0x1000, unitbuf = 0x2000, uppercase = 0x4000, adjustfield = left | right | internal,
                          basefield = dec | oct | hex, floatfield = scientific | fixed;
    static const iostate badbit = 1, eofbit = 2, failbit = 4, goodbit = 0;
    static const openmode app = 1, ate = 2, binary = 4, in = 8, out = 0x10, trunc = 0x20;
    enum seekdir { beg, cur, end };
    class Init {
    public:
        Init();
        ~Init();
    };

    fmtflags flags() const { return __fmtflags_; }
    fmtflags flags(fmtflags f) { fmtflags r = __fmtflags_; __fmtflags_ = f; return r; }
    fmtflags setf(fmtflags f) { fmtflags r = __fmtflags_; __fmtflags_ |= f; return r; }
    streamsize precision() const { return __precision_; }
    streamsize precision(streamsize p) { streamsize r = __precision_; __precision_ = p; return r; }
    streamsize width() const { return __width_; }
    streamsize width(streamsize w) { streamsize r = __width_; __width_ = w; return r; }

    locale imbue(const locale &);
    locale getloc() const;
    static int xalloc();
    long &iword(int);
    void *&pword(int);
    virtual ~ios_base();
    enum event { erase_event, imbue_event, copyfmt_event };
    typedef void (*event_callback)(event, ios_base &, int);
    void register_callback(event_callback, int);
    ios_base(const ios_base &) = delete;
    static bool sync_with_stdio(bool = true);

    iostate rdstate() const { return __rdstate_; }
    void clear(iostate = goodbit);
    void setstate(iostate s) { clear(__rdstate_ | s); }
    bool good() const { return !__rdstate_; }
    bool fail() const { return __rdstate_ & (failbit | badbit); }
    iostate exceptions() const { return __exceptions_; }
    void exceptions(iostate e) { __exceptions_ = e; clear(__rdstate_); }
    void __set_badbit_and_consider_rethrow();
    void __set_failbit_and_consider_rethrow();
protected:
    ios_base() {} /* init() sets every member */
    void init(void *);
    void *rdbuf() const { return __rdbuf_; }
    void rdbuf(void *b) { __rdbuf_ = b; clear(); }
    void __call_callbacks(event);
    void copyfmt(const ios_base &);
    void move(ios_base &);
    void swap(ios_base &) noexcept;
    void set_rdbuf(void *b) { __rdbuf_ = b; }
private:
    fmtflags __fmtflags_;
    streamsize __precision_, __width_;
    iostate __rdstate_, __exceptions_;
    void *__rdbuf_;
    void *__loc_;
    event_callback *__fn_;
    int *__index_;
    size_t __event_size_, __event_cap_;
    static int __xindex_;
    long *__iarray_;
    size_t __iarray_size_, __iarray_cap_;
    void **__parray_;
    size_t __parray_size_, __parray_cap_;
};
static_assert(sizeof(ios_base) == 136, "ios_base layout");

template <class C, class T = char_traits<C>> class basic_streambuf {
public:
    typedef C char_type;
    typedef typename T::int_type int_type;
    typedef streampos pos_type;
    typedef streamoff off_type;
    virtual ~basic_streambuf();
    locale pubimbue(const locale &);
    locale getloc() const;
    basic_streambuf *pubsetbuf(C *, streamsize);
    pos_type pubseekoff(off_type, ios_base::seekdir, ios_base::openmode = ios_base::in | ios_base::out);
    pos_type pubseekpos(pos_type, ios_base::openmode = ios_base::in | ios_base::out);
    int pubsync();
    streamsize in_avail();
    int_type snextc();
    int_type sbumpc();
    int_type sgetc();
    streamsize sgetn(C *, streamsize);
    int_type sputbackc(C);
    int_type sungetc();
    int_type sputc(C);
    streamsize sputn(const C *, streamsize);
protected:
    basic_streambuf();
    basic_streambuf(const basic_streambuf &);
    basic_streambuf &operator=(const basic_streambuf &);
    void swap(basic_streambuf &);
    C *eback() const { return __binp_; }
    C *gptr() const { return __ninp_; }
    C *egptr() const { return __einp_; }
    void gbump(int);
    void setg(C *, C *, C *);
    C *pbase() const { return __bout_; }
    C *pptr() const { return __nout_; }
    C *epptr() const { return __eout_; }
    void pbump(int);
    void setp(C *, C *);
    virtual void imbue(const locale &);
    virtual basic_streambuf *setbuf(C *, streamsize);
    virtual pos_type seekoff(off_type, ios_base::seekdir, ios_base::openmode = ios_base::in | ios_base::out);
    virtual pos_type seekpos(pos_type, ios_base::openmode = ios_base::in | ios_base::out);
    virtual int sync();
    virtual streamsize showmanyc();
    virtual streamsize xsgetn(C *, streamsize);
    virtual int_type underflow();
    virtual int_type uflow();
    virtual int_type pbackfail(int_type = T::eof());
    virtual streamsize xsputn(const C *, streamsize);
    virtual int_type overflow(int_type = T::eof());
private:
    locale __loc_;
    C *__binp_, *__ninp_, *__einp_, *__bout_, *__nout_, *__eout_;
};

template <class C, class T = char_traits<C>> class istreambuf_iterator {
public:
    typedef basic_streambuf<C, T> streambuf_type;
private:
    mutable streambuf_type *__sbuf_;
    bool __at_end() const {
        if (__sbuf_ && is_eof<T>(__sbuf_->sgetc())) __sbuf_ = nullptr;
        return !__sbuf_;
    }
public:
    istreambuf_iterator() noexcept : __sbuf_() {}
    istreambuf_iterator(streambuf_type *b) noexcept : __sbuf_(b) {}
    C operator*() const { return (C)__sbuf_->sgetc(); }
    istreambuf_iterator &operator++() { __sbuf_->sbumpc(); return *this; }
    friend bool operator==(const istreambuf_iterator &a, const istreambuf_iterator &b) { return a.__at_end() == b.__at_end(); }
};
template <class C, class T = char_traits<C>> class ostreambuf_iterator {
public:
    typedef basic_streambuf<C, T> streambuf_type;
private:
    streambuf_type *__sbuf_;
public:
    ostreambuf_iterator(streambuf_type *b) noexcept : __sbuf_(b) {}
    ostreambuf_iterator &operator=(C c) {
        if (__sbuf_ && is_eof<T>(__sbuf_->sputc(c))) __sbuf_ = nullptr;
        return *this;
    }
    ostreambuf_iterator &operator*() { return *this; }
    ostreambuf_iterator &operator++() { return *this; }
    bool failed() const noexcept { return !__sbuf_; }
    ostreambuf_iterator __write(const C *s, streamsize n) const {
        ostreambuf_iterator r = *this;
        if (r.__sbuf_ && n && r.__sbuf_->sputn(s, n) != n) r.__sbuf_ = nullptr;
        return r;
    }
};
/* Writes [b, m), then fill up to the stream's width, then [m, e). */
template <class C, class O> O pad_and_output(O out, const C *b, const C *m, const C *e, ios_base &s, C fill) {
    streamsize n = e - b, pad = s.width() > n ? s.width() - n : 0;
    out = out.__write(b, m - b);
    if (pad) {
        basic_string<C> filler((size_t)pad, fill);
        out = out.__write(filler.data(), pad);
    }
    out = out.__write(m, e - m);
    s.width(0);
    return out;
}

template <class C, class I = istreambuf_iterator<C>> class num_get : public locale::facet {
public:
    explicit num_get(size_t refs = 0) : locale::facet(refs) {}
    template <class V> I get(I b, I e, ios_base &s, ios_base::iostate &err, V &v) const { return do_get(b, e, s, err, v); }
    static locale::id id;
protected:
    ~num_get() {}
    virtual I do_get(I, I, ios_base &, ios_base::iostate &, bool &) const;
    virtual I do_get(I, I, ios_base &, ios_base::iostate &, long &) const;
    virtual I do_get(I, I, ios_base &, ios_base::iostate &, long long &) const;
    virtual I do_get(I, I, ios_base &, ios_base::iostate &, unsigned short &) const;
    virtual I do_get(I, I, ios_base &, ios_base::iostate &, unsigned int &) const;
    virtual I do_get(I, I, ios_base &, ios_base::iostate &, unsigned long &) const;
    virtual I do_get(I, I, ios_base &, ios_base::iostate &, unsigned long long &) const;
    virtual I do_get(I, I, ios_base &, ios_base::iostate &, float &) const;
    virtual I do_get(I, I, ios_base &, ios_base::iostate &, double &) const;
    virtual I do_get(I, I, ios_base &, ios_base::iostate &, long double &) const;
    virtual I do_get(I, I, ios_base &, ios_base::iostate &, void *&) const;
};
template <class C, class O = ostreambuf_iterator<C>> class num_put : public locale::facet {
public:
    explicit num_put(size_t refs = 0) : locale::facet(refs) {}
    template <class V> O put(O o, ios_base &s, C fill, V v) const { return do_put(o, s, fill, v); }
    static locale::id id;
protected:
    ~num_put() {}
    virtual O do_put(O, ios_base &, C, bool) const;
    virtual O do_put(O, ios_base &, C, long) const;
    virtual O do_put(O, ios_base &, C, long long) const;
    virtual O do_put(O, ios_base &, C, unsigned long) const;
    virtual O do_put(O, ios_base &, C, unsigned long long) const;
    virtual O do_put(O, ios_base &, C, double) const;
    virtual O do_put(O, ios_base &, C, long double) const;
    virtual O do_put(O, ios_base &, C, const void *) const;
};

template <class C, class T = char_traits<C>> class basic_ostream;
template <class C, class T = char_traits<C>> class basic_ios : public ios_base {
public:
    typedef typename T::int_type int_type;
    explicit operator bool() const { return !fail(); }
    basic_ostream<C, T> *tie() const { return __tie_; }
    basic_ostream<C, T> *tie(basic_ostream<C, T> *t) { basic_ostream<C, T> *r = __tie_; __tie_ = t; return r; }
    basic_streambuf<C, T> *rdbuf() const { return static_cast<basic_streambuf<C, T> *>(ios_base::rdbuf()); }
    basic_ios &copyfmt(const basic_ios &);
    C fill() const {
        if (is_eof<T>(__fill_)) __fill_ = widen(' ');
        return (C)__fill_;
    }
    C widen(char c) const { return use_facet<ctype<C>>(getloc()).widen(c); }
    virtual ~basic_ios();
protected:
    basic_ios() {}
    void init(basic_streambuf<C, T> *b) {
        ios_base::init(b);
        __tie_ = nullptr;
        __fill_ = T::eof();
    }
    void move(basic_ios &r) {
        ios_base::move(r);
        __tie_ = r.__tie_;
        r.__tie_ = nullptr;
        __fill_ = r.__fill_;
    }
    void swap(basic_ios &r) noexcept {
        ios_base::swap(r);
        __1::swap(__tie_, r.__tie_);
        __1::swap(__fill_, r.__fill_);
    }
    void set_rdbuf(basic_streambuf<C, T> *b) { ios_base::set_rdbuf(b); }
private:
    basic_ostream<C, T> *__tie_;
    mutable int_type __fill_;
};

template <class C, class T> class basic_ostream : virtual public basic_ios<C, T> {
public:
    explicit basic_ostream(basic_streambuf<C, T> *b) { this->init(b); }
    virtual ~basic_ostream();
    class sentry {
        bool __ok_;
        basic_ostream &__os_;
    public:
        explicit sentry(basic_ostream &);
        ~sentry();
        explicit operator bool() const { return __ok_; }
    };
    basic_ostream &operator<<(basic_ostream &(*f)(basic_ostream &)) { return f(*this); }
    basic_ostream &operator<<(basic_ios<C, T> &(*f)(basic_ios<C, T> &)) { f(*this); return *this; }
    basic_ostream &operator<<(ios_base &(*f)(ios_base &)) { f(*this); return *this; }
    basic_ostream &operator<<(bool);
    basic_ostream &operator<<(short);
    basic_ostream &operator<<(unsigned short);
    basic_ostream &operator<<(int);
    basic_ostream &operator<<(unsigned int);
    basic_ostream &operator<<(long);
    basic_ostream &operator<<(unsigned long);
    basic_ostream &operator<<(long long);
    basic_ostream &operator<<(unsigned long long);
    basic_ostream &operator<<(float);
    basic_ostream &operator<<(double);
    basic_ostream &operator<<(long double);
    basic_ostream &operator<<(const void *);
    basic_ostream &operator<<(basic_streambuf<C, T> *);
    basic_ostream &put(C);
    basic_ostream &write(const C *, streamsize);
    basic_ostream &flush();
    streampos tellp();
    basic_ostream &seekp(streampos);
    basic_ostream &seekp(streamoff, ios_base::seekdir);
protected:
    basic_ostream(basic_ostream &&r) { this->move(r); }
    basic_ostream &operator=(basic_ostream &&r) { swap(r); return *this; }
    void swap(basic_ostream &r) { basic_ios<C, T>::swap(r); }
    basic_ostream() {}
private:
    template <class V> basic_ostream &__put_number(V);
};

template <class C, class T> basic_ostream<C, T> &operator<<(basic_ostream<C, T> &o, C c) { return o.put(c); }

template <class C, class T = char_traits<C>> class basic_istream : virtual public basic_ios<C, T> {
    streamsize __gc_;
public:
    typedef typename T::int_type int_type;
    explicit basic_istream(basic_streambuf<C, T> *b) : __gc_(0) { this->init(b); }
    virtual ~basic_istream();
    class sentry {
        bool __ok_;
    public:
        explicit sentry(basic_istream &, bool noskipws = false);
        explicit operator bool() const { return __ok_; }
    };
    basic_istream &operator>>(basic_istream &(*f)(basic_istream &)) { return f(*this); }
    basic_istream &operator>>(basic_ios<C, T> &(*f)(basic_ios<C, T> &)) { f(*this); return *this; }
    basic_istream &operator>>(ios_base &(*f)(ios_base &)) { f(*this); return *this; }
    basic_istream &operator>>(basic_streambuf<C, T> *);
    basic_istream &operator>>(bool &);
    basic_istream &operator>>(short &);
    basic_istream &operator>>(unsigned short &);
    basic_istream &operator>>(int &);
    basic_istream &operator>>(unsigned int &);
    basic_istream &operator>>(long &);
    basic_istream &operator>>(unsigned long &);
    basic_istream &operator>>(long long &);
    basic_istream &operator>>(unsigned long long &);
    basic_istream &operator>>(float &);
    basic_istream &operator>>(double &);
    basic_istream &operator>>(long double &);
    basic_istream &operator>>(void *&);
    streamsize gcount() const { return __gc_; }
    int_type get();
    basic_istream &get(C &);
    basic_istream &get(C *, streamsize);
    basic_istream &get(C *, streamsize, C);
    basic_istream &get(basic_streambuf<C, T> &);
    basic_istream &get(basic_streambuf<C, T> &, C);
    basic_istream &getline(C *, streamsize);
    basic_istream &getline(C *, streamsize, C);
    basic_istream &ignore(streamsize = 1, int_type = T::eof());
    int_type peek();
    basic_istream &read(C *, streamsize);
    streamsize readsome(C *, streamsize);
    basic_istream &putback(C);
    basic_istream &unget();
    int sync();
    streampos tellg();
    basic_istream &seekg(streampos);
    basic_istream &seekg(streamoff, ios_base::seekdir);
protected:
    basic_istream(basic_istream &&r) : __gc_(r.__gc_) { r.__gc_ = 0; this->move(r); }
    basic_istream &operator=(basic_istream &&r) { swap(r); return *this; }
    void swap(basic_istream &r) { __1::swap(__gc_, r.__gc_); basic_ios<C, T>::swap(r); }
private:
    template <class V> ios_base::iostate __get_number(V &);
    template <class F> basic_istream &__unformatted(bool keep_eof, bool keep_count, F);
};

template <class C, class T = char_traits<C>> class basic_iostream : public basic_istream<C, T>, public basic_ostream<C, T> {
public:
    explicit basic_iostream(basic_streambuf<C, T> *b) : basic_istream<C, T>(b) {}
    virtual ~basic_iostream();
protected:
    basic_iostream(basic_iostream &&r) : basic_istream<C, T>(__1::move(r)) {}
    basic_iostream &operator=(basic_iostream &&r) { swap(r); return *this; }
    void swap(basic_iostream &r) { basic_istream<C, T>::swap(r); }
};

/* ---- <sstream> ---- */
template <class C, class T = char_traits<C>, class A = allocator<C>> class basic_stringbuf : public basic_streambuf<C, T> {
public:
    typedef typename T::int_type int_type;
    typedef basic_string<C, T, A> string_type;
    explicit basic_stringbuf(ios_base::openmode m = ios_base::in | ios_base::out) : __hm_(nullptr), __mode_(m) { str(string_type()); }
    explicit basic_stringbuf(const string_type &s, ios_base::openmode m = ios_base::in | ios_base::out)
        : __hm_(nullptr), __mode_(m) { str(s); }
    basic_stringbuf(basic_stringbuf &&);
    basic_stringbuf &operator=(basic_stringbuf &&);
    ~basic_stringbuf() override {}
    void swap(basic_stringbuf &);
    string_type str() const;
    void str(const string_type &);
protected:
    int_type underflow() override;
    int_type pbackfail(int_type = T::eof()) override;
    int_type overflow(int_type = T::eof()) override;
    streampos seekoff(streamoff, ios_base::seekdir, ios_base::openmode = ios_base::in | ios_base::out) override;
    streampos seekpos(streampos p, ios_base::openmode m = ios_base::in | ios_base::out) override {
        return seekoff(p, ios_base::beg, m);
    }
private:
    string_type __str_;
    mutable C *__hm_; /* the furthest character written */
    ios_base::openmode __mode_;
    struct positions { ptrdiff_t in = -1, in_next, in_end, out = -1, out_next, out_end, high = -1; };
    positions __save() const;
    void __restore(const positions &);
};
#define STRING_STREAM(name, base, mode, extra)                                                                   \
    template <class C, class T = char_traits<C>, class A = allocator<C>> class name : public base<C, T> {         \
        basic_stringbuf<C, T, A> __sb_;                                                                           \
    public:                                                                                                       \
        explicit name(ios_base::openmode m = mode) : base<C, T>(&__sb_), __sb_(m extra) {}                        \
        explicit name(const basic_string<C, T, A> &s, ios_base::openmode m = mode)                                \
            : base<C, T>(&__sb_), __sb_(s, m extra) {}                                                            \
        name(name &&r) : base<C, T>(__1::move(r)), __sb_(__1::move(r.__sb_)) { this->set_rdbuf(&__sb_); }         \
        name &operator=(name &&r) {                                                                               \
            base<C, T>::operator=(__1::move(r));                                                                  \
            __sb_ = __1::move(r.__sb_);                                                                           \
            return *this;                                                                                         \
        }                                                                                                         \
        ~name() override {}                                                                                       \
        void swap(name &r) { base<C, T>::swap(r); __sb_.swap(r.__sb_); }                                          \
        basic_string<C, T, A> str() const { return __sb_.str(); }                                                 \
        void str(const basic_string<C, T, A> &s) { __sb_.str(s); }                                                \
    }
STRING_STREAM(basic_istringstream, basic_istream, ios_base::in, | ios_base::in);
STRING_STREAM(basic_ostringstream, basic_ostream, ios_base::out, | ios_base::out);
STRING_STREAM(basic_stringstream, basic_iostream, ios_base::in | ios_base::out, );
#undef STRING_STREAM

/* ---- <codecvt>-style facets that <fstream> needs ---- */
class codecvt_base {
public:
    enum result { ok, partial, error, noconv };
};
template <class I, class E, class S> class codecvt : public locale::facet, public codecvt_base {
public:
    typedef I intern_type;
    typedef E extern_type;
    typedef S state_type;
    explicit codecvt(size_t refs = 0);
    result out(S &st, const I *f, const I *fe, const I *&fn, E *t, E *te, E *&tn) const { return do_out(st, f, fe, fn, t, te, tn); }
    result unshift(S &st, E *t, E *te, E *&tn) const { return do_unshift(st, t, te, tn); }
    result in(S &st, const E *f, const E *fe, const E *&fn, I *t, I *te, I *&tn) const { return do_in(st, f, fe, fn, t, te, tn); }
    int encoding() const { return do_encoding(); }
    bool always_noconv() const { return do_always_noconv(); }
    int length(S &st, const E *f, const E *fe, size_t n) const { return do_length(st, f, fe, n); }
    static locale::id id;
protected:
    ~codecvt();
    virtual result do_out(S &, const I *, const I *, const I *&, E *, E *, E *&) const;
    virtual result do_in(S &, const E *, const E *, const E *&, I *, I *, I *&) const;
    virtual result do_unshift(S &, E *, E *, E *&) const;
    virtual int do_encoding() const noexcept;
    virtual bool do_always_noconv() const noexcept;
    virtual int do_length(S &, const E *, const E *, size_t) const;
    virtual int do_max_length() const noexcept;
};
/* Only the wchar_t one names a locale. */
template <> class codecvt<wchar_t, char, mbstate_t> : public locale::facet, public codecvt_base {
    void *__l_;
public:
    typedef wchar_t intern_type;
    typedef char extern_type;
    typedef mbstate_t state_type;
    explicit codecvt(size_t refs = 0);
    explicit codecvt(const char *, size_t refs = 0);
    result out(mbstate_t &st, const wchar_t *f, const wchar_t *fe, const wchar_t *&fn, char *t, char *te, char *&tn) const {
        return do_out(st, f, fe, fn, t, te, tn);
    }
    result in(mbstate_t &st, const char *f, const char *fe, const char *&fn, wchar_t *t, wchar_t *te, wchar_t *&tn) const {
        return do_in(st, f, fe, fn, t, te, tn);
    }
    int encoding() const { return do_encoding(); }
    bool always_noconv() const { return do_always_noconv(); }
    int length(mbstate_t &st, const char *f, const char *fe, size_t n) const { return do_length(st, f, fe, n); }
    static locale::id id;
protected:
    ~codecvt();
    virtual result do_out(mbstate_t &, const wchar_t *, const wchar_t *, const wchar_t *&, char *, char *, char *&) const;
    virtual result do_in(mbstate_t &, const char *, const char *, const char *&, wchar_t *, wchar_t *, wchar_t *&) const;
    virtual result do_unshift(mbstate_t &, char *, char *, char *&) const;
    virtual int do_encoding() const noexcept;
    virtual bool do_always_noconv() const noexcept;
    virtual int do_length(mbstate_t &, const char *, const char *, size_t) const;
    virtual int do_max_length() const noexcept;
};

/* ---- the parsing and formatting under num_get and num_put ----
 * Programs that instantiate those facets over other iterators import these. */
struct __num_get_base {
    static const int __num_get_buf_sz = 40;
    static int __get_base(ios_base &);
    static const char __src[33];
};
void __check_grouping(const string &grouping, unsigned *g, unsigned *g_end, ios_base::iostate &err);
template <class C> struct __num_get : __num_get_base {
    static string __stage2_float_prep(ios_base &, C *atoms, C &decimal_point, C &thousands_sep);
    static int __stage2_float_loop(C, bool &in_units, char &exp, char *a, char *&a_end, C decimal_point, C thousands_sep,
                                   const string &grouping, unsigned *g, unsigned *&g_end, unsigned &dc, C *atoms);
    static string __stage2_int_prep(ios_base &, C *atoms, C &thousands_sep);
    static int __stage2_int_loop(C, int base, char *a, char *&a_end, unsigned &dc, C thousands_sep,
                                 const string &grouping, unsigned *g, unsigned *&g_end, C *atoms);
};
struct __num_put_base {
    static void __format_int(char *fmt, const char *len, bool is_signed, ios_base::fmtflags);
    static bool __format_float(char *fmt, const char *len, ios_base::fmtflags);
    static char *__identify_padding(char *nb, char *ne, const ios_base &);
};
template <class C> struct __num_put : __num_put_base {
    static void __widen_and_group_int(char *nb, char *np, char *ne, C *ob, C *&op, C *&oe, const locale &);
    static void __widen_and_group_float(char *nb, char *np, char *ne, C *ob, C *&op, C *&oe, const locale &);
};
/* ---- locale's own data, for the sources that fill it ---- */
bool __known_locale(const char *name);         /* a name macOS would accept */
bool __is_c_locale(const char *name);          /* "C", "POSIX", or "" when the environment says so */
struct __punctuation { char decimal, thousands; const char *grouping; };
__punctuation __punctuation_of(const char *name);
[[noreturn]] void __unknown_locale(const char *facet, const char *name);

} // namespace __1
} // namespace std
#endif
