/* std::basic_filebuf and the standard streams. */
#include "fstream.h"

namespace std {
inline namespace __1 {

#define FILES template <class C, class T>
#define FB basic_filebuf<C, T>
FILES FB::basic_filebuf()
    : __extbuf_(), __extbufnext_(), __extbufend_(), __ebs_(0), __intbuf_(), __ibs_(0), __file_(), __cv_(), __st_(), __st_last_(),
      __om_(0), __cm_(0), __owns_eb_(false), __owns_ib_(false), __always_noconv_(false) {
    if (this->getloc().has_facet(converter::id)) {
        __cv_ = &use_facet<converter>(this->getloc());
        __always_noconv_ = __cv_->always_noconv();
    }
    setbuf(nullptr, 4096);
}
FILES FB::basic_filebuf(basic_filebuf &&r) : basic_filebuf() { swap(r); }
FILES FB::~basic_filebuf() {
    try {
        close();
    } catch (...) {
    }
    if (__owns_eb_) delete[] __extbuf_;
    if (__owns_ib_) delete[] __intbuf_;
}
FILES void FB::swap(basic_filebuf &r) {
    basic_streambuf<C, T>::swap(r);
    char *mine = __extbuf_min_, *theirs = r.__extbuf_min_;
    /* the smallest buffer is inside the object, so its users must follow */
    auto follow = [](basic_filebuf &b, char *from, char *to) {
        if (b.__extbuf_ != from) return;
        b.__extbuf_ = to;
        if (b.__extbufnext_) b.__extbufnext_ = to + (b.__extbufnext_ - from);
        if (b.__extbufend_) b.__extbufend_ = to + (b.__extbufend_ - from);
    };
    for (int i = 0; i < 8; i++) __1::swap(__extbuf_min_[i], r.__extbuf_min_[i]);
    __1::swap(__extbuf_, r.__extbuf_);
    __1::swap(__extbufnext_, r.__extbufnext_);
    __1::swap(__extbufend_, r.__extbufend_);
    follow(*this, theirs, mine);
    follow(r, mine, theirs);
    __1::swap(__ebs_, r.__ebs_);
    __1::swap(__intbuf_, r.__intbuf_);
    __1::swap(__ibs_, r.__ibs_);
    __1::swap(__file_, r.__file_);
    __1::swap(__cv_, r.__cv_);
    __1::swap(__st_, r.__st_);
    __1::swap(__st_last_, r.__st_last_);
    __1::swap(__om_, r.__om_);
    __1::swap(__cm_, r.__cm_);
    __1::swap(__owns_eb_, r.__owns_eb_);
    __1::swap(__owns_ib_, r.__owns_ib_);
    __1::swap(__always_noconv_, r.__always_noconv_);
    auto move_area = [&](basic_filebuf &b, char *from, char *to) {
        if ((char *)b.eback() == from) {
            ptrdiff_t n = b.gptr() - b.eback(), e = b.egptr() - b.eback();
            b.setg((C *)to, (C *)to + n, (C *)to + e);
        } else if ((char *)b.pbase() == from) {
            ptrdiff_t n = b.pptr() - b.pbase(), e = b.epptr() - b.pbase();
            b.setp((C *)to, (C *)to + e);
            b.pbump((int)n);
        }
    };
    move_area(*this, theirs, mine);
    move_area(r, mine, theirs);
}

static const char *file_mode(ios_base::openmode m) {
    switch (m & ~ios_base::ate) {
    case ios_base::out:
    case ios_base::out | ios_base::trunc: return "w";
    case ios_base::out | ios_base::app:
    case ios_base::app: return "a";
    case ios_base::in: return "r";
    case ios_base::in | ios_base::out: return "r+";
    case ios_base::in | ios_base::out | ios_base::trunc: return "w+";
    case ios_base::in | ios_base::out | ios_base::app:
    case ios_base::in | ios_base::app: return "a+";
    case ios_base::out | ios_base::binary:
    case ios_base::out | ios_base::trunc | ios_base::binary: return "wb";
    case ios_base::out | ios_base::app | ios_base::binary:
    case ios_base::app | ios_base::binary: return "ab";
    case ios_base::in | ios_base::binary: return "rb";
    case ios_base::in | ios_base::out | ios_base::binary: return "r+b";
    case ios_base::in | ios_base::out | ios_base::trunc | ios_base::binary: return "w+b";
    case ios_base::in | ios_base::out | ios_base::app | ios_base::binary:
    case ios_base::in | ios_base::app | ios_base::binary: return "a+b";
    }
    return nullptr;
}
FILES FB *FB::open(const char *path, ios_base::openmode m) {
    const char *mode = file_mode(m);
    if (__file_ || !mode || !(__file_ = fopen(path, mode))) return nullptr;
    __om_ = m;
    if ((m & ios_base::ate) && fseek(__file_, 0, SEEK_END)) {
        fclose(__file_);
        __file_ = nullptr;
        return nullptr;
    }
    return this;
}
FILES FB *FB::close() {
    if (!__file_) return nullptr;
    basic_filebuf *r = this;
    FILE *f = __file_;
    if (sync()) r = nullptr;
    __file_ = nullptr;
    if (fclose(f)) r = nullptr;
    setbuf(nullptr, 0);
    return r;
}
/* Switches the buffer to reading; false when it already was. */
FILES bool FB::__read_mode() {
    if (__cm_ & ios_base::in) return false;
    this->setp(nullptr, nullptr);
    C *b = __always_noconv_ ? (C *)__extbuf_ : __intbuf_;
    size_t n = __always_noconv_ ? __ebs_ : __ibs_;
    this->setg(b, b + n, b + n);
    __cm_ = ios_base::in;
    return true;
}
FILES void FB::__write_mode() {
    if (__cm_ & ios_base::out) return;
    sync(); /* write where the reader is, not where the buffer ends */
    this->setg(nullptr, nullptr, nullptr);
    if (__ebs_ <= sizeof __extbuf_min_) this->setp(nullptr, nullptr);
    else if (__always_noconv_) this->setp((C *)__extbuf_, (C *)__extbuf_ + (__ebs_ - 1));
    else this->setp(__intbuf_, __intbuf_ + (__ibs_ - 1));
    __cm_ = ios_base::out;
}
FILES typename FB::int_type FB::underflow() {
    if (!__file_) return T::eof();
    bool first = __read_mode();
    C one;
    if (!this->gptr()) this->setg(&one, &one + 1, &one + 1);
    /* keep the tail of what was read, for putback */
    size_t keep = first ? 0 : min<size_t>((size_t)(this->egptr() - this->eback()) / 2, 4);
    int_type c = T::eof();
    if (this->gptr() == this->egptr()) {
        memmove(this->eback(), this->egptr() - keep, keep * sizeof(C));
        C *start = this->eback() + keep;
        if (__always_noconv_) {
            size_t n = fread(start, 1, (size_t)(this->egptr() - start), __file_);
            if (n) {
                this->setg(this->eback(), start, start + n);
                c = T::to_int_type(*this->gptr());
            }
        } else {
            if (!__cv_) __throw_bad_cast();
            size_t left = (size_t)(__extbufend_ - __extbufnext_);
            if (left && __extbufend_ != __extbufnext_) memmove(__extbuf_, __extbufnext_, left);
            __extbufnext_ = __extbuf_ + left;
            __extbufend_ = __extbuf_ + (__extbuf_ == __extbuf_min_ ? sizeof __extbuf_min_ : __ebs_);
            size_t want = min(__ibs_ - keep, (size_t)(__extbufend_ - __extbufnext_));
            __st_last_ = __st_;
            size_t n = fread((void *)__extbufnext_, 1, want, __file_);
            if (n) {
                __extbufend_ = __extbufnext_ + n;
                C *next;
                codecvt_base::result r = __cv_->in(__st_, __extbuf_, __extbufend_, __extbufnext_, start, this->eback() + __ibs_, next);
                if (r == codecvt_base::noconv) {
                    this->setg((C *)__extbuf_, (C *)__extbuf_, (C *)__extbufend_);
                    c = T::to_int_type(*this->gptr());
                } else if (next != start) {
                    this->setg(this->eback(), start, next);
                    c = T::to_int_type(*this->gptr());
                }
            } else __extbufend_ = __extbufnext_;
        }
    } else c = T::to_int_type(*this->gptr());
    if (this->eback() == &one) this->setg(nullptr, nullptr, nullptr);
    return c;
}
FILES typename FB::int_type FB::pbackfail(int_type c) {
    if (!__file_ || this->eback() >= this->gptr()) return T::eof();
    if (is_eof<T>(c)) {
        this->gbump(-1);
        return 0;
    }
    if (!(__om_ & ios_base::out) && (C)c != this->gptr()[-1]) return T::eof();
    this->gbump(-1);
    *this->gptr() = (C)c;
    return c;
}
FILES typename FB::int_type FB::overflow(int_type c) {
    if (!__file_) return T::eof();
    __write_mode();
    C one, *base = this->pbase(), *limit = this->epptr();
    if (!is_eof<T>(c)) {
        if (!this->pptr()) this->setp(&one, &one + 1);
        *this->pptr() = (C)c;
        this->pbump(1);
    }
    if (this->pptr() != this->pbase()) {
        size_t n = (size_t)(this->pptr() - this->pbase());
        if (__always_noconv_) {
            if (fwrite(this->pbase(), sizeof(C), n, __file_) != n) return T::eof();
        } else {
            char *end = __extbuf_;
            codecvt_base::result r;
            do {
                if (!__cv_) __throw_bad_cast();
                const C *next;
                r = __cv_->out(__st_, this->pbase(), this->pptr(), next, __extbuf_, __extbuf_ + __ebs_, end);
                if (next == this->pbase() && r != codecvt_base::noconv) return T::eof();
                if (r == codecvt_base::noconv) {
                    if (fwrite(this->pbase(), 1, n, __file_) != n) return T::eof();
                } else if (r == codecvt_base::ok || r == codecvt_base::partial) {
                    size_t bytes = (size_t)(end - __extbuf_);
                    if (fwrite(__extbuf_, 1, bytes, __file_) != bytes) return T::eof();
                    if (r == codecvt_base::partial) {
                        C *stop = this->pptr();
                        this->setp((C *)next, stop);
                        this->pbump((int)(stop - next));
                    }
                } else return T::eof();
            } while (r == codecvt_base::partial);
        }
        this->setp(base, limit);
    }
    return is_eof<T>(c) ? 0 : c;
}
FILES basic_streambuf<C, T> *FB::setbuf(C *s, streamsize n) {
    this->setg(nullptr, nullptr, nullptr);
    this->setp(nullptr, nullptr);
    if (__owns_eb_) delete[] __extbuf_;
    if (__owns_ib_) delete[] __intbuf_;
    __owns_eb_ = __owns_ib_ = false;
    __extbufnext_ = __extbufend_ = nullptr;
    __ebs_ = (size_t)n;
    __cm_ = 0;
    if (__ebs_ > sizeof __extbuf_min_) {
        if (__always_noconv_ && s) __extbuf_ = (char *)s;
        else {
            __extbuf_ = new char[__ebs_];
            __owns_eb_ = true;
        }
    } else {
        __extbuf_ = __extbuf_min_;
        __ebs_ = sizeof __extbuf_min_;
    }
    __ibs_ = 0;
    __intbuf_ = nullptr;
    if (!__always_noconv_) {
        __ibs_ = max<size_t>((size_t)n, sizeof __extbuf_min_);
        if (s && __ibs_ > sizeof __extbuf_min_) __intbuf_ = s;
        else {
            __intbuf_ = new C[__ibs_];
            __owns_ib_ = true;
        }
    }
    return this;
}
FILES streampos FB::seekoff(streamoff off, ios_base::seekdir way, ios_base::openmode) {
    if (!__cv_) __throw_bad_cast();
    int width = __cv_->encoding();
    if (!__file_ || (width <= 0 && off) || sync()) return streampos(-1);
    int whence = way == ios_base::beg ? SEEK_SET : way == ios_base::cur ? SEEK_CUR : SEEK_END;
    if (way > ios_base::end || fseeko(__file_, width > 0 ? width * off : 0, whence)) return streampos(-1);
    streampos r = ftello(__file_);
    r.state(__st_);
    return r;
}
FILES streampos FB::seekpos(streampos p, ios_base::openmode) {
    if (!__file_ || sync() || fseeko(__file_, p, SEEK_SET)) return streampos(-1);
    __st_ = p.state();
    return p;
}
FILES int FB::sync() {
    if (!__file_) return 0;
    if (!__cv_) __throw_bad_cast();
    if (__cm_ & ios_base::out) {
        if (this->pptr() != this->pbase() && is_eof<T>(overflow())) return -1;
        return fflush(__file_) ? -1 : 0;
    }
    if (__cm_ & ios_base::in) {
        /* put the file back to where the reader is */
        off_t back;
        if (__always_noconv_) back = this->egptr() - this->gptr();
        else {
            int width = __cv_->encoding();
            back = __extbufend_ - __extbufnext_;
            if (width > 0) back += width * (this->egptr() - this->gptr());
            else if (this->gptr() != this->egptr()) {
                mbstate_t state = __st_last_;
                back += __extbufnext_ - __extbuf_;
                back -= __cv_->length(state, __extbuf_, __extbufnext_, (size_t)(this->gptr() - this->eback()));
            }
        }
        if (fseeko(__file_, -back, SEEK_CUR)) return -1;
        __extbufnext_ = __extbufend_ = __extbuf_;
        this->setg(nullptr, nullptr, nullptr);
        __cm_ = 0;
    }
    return 0;
}
FILES void FB::imbue(const locale &l) {
    sync();
    __cv_ = &use_facet<converter>(l);
    bool was = __always_noconv_;
    __always_noconv_ = __cv_->always_noconv();
    if (was == __always_noconv_) return;
    size_t n = __ebs_;
    setbuf(nullptr, (streamsize)n);
}

template class basic_filebuf<char>;
template class basic_filebuf<wchar_t>;
template class basic_ifstream<char>;
template class basic_ofstream<char>;

/* ---- cin, cout, cerr, clog and the wide ones ----
 * They share C stdio's streams without buffering of their own, so output
 * from printf and from cout comes out in order. */
template <class C> class stdio_buf : public basic_streambuf<C> {
    typedef char_traits<C> T;
    FILE *__file;
    bool __wide_ready = false;
    C __ahead; /* the character underflow() showed but nobody took */
    bool __has_ahead = false, __has_last = false;
    C __last;
    int read_one() {
        if constexpr (sizeof(C) == 1) return getc(__file);
        char bytes[4];
        for (int n = 0; n < 4; n++) {
            int b = getc(__file);
            if (b == EOF) return T::eof();
            bytes[n] = (char)b;
            const char *next;
            wchar_t w, *end;
            mbstate_t state = mbstate_t();
            auto &cv = use_facet<codecvt<wchar_t, char, mbstate_t>>(this->getloc());
            if (cv.in(state, bytes, bytes + n + 1, next, &w, &w + 1, end) == codecvt_base::ok) return (int)w;
        }
        return T::eof();
    }
public:
    explicit stdio_buf(FILE *f) : __file(f) {}
protected:
    int underflow() override {
        if (!__has_ahead) {
            int c = read_one();
            if (is_eof<T>(c)) return c;
            __ahead = (C)c;
            __has_ahead = true;
        }
        return T::to_int_type(__ahead);
    }
    int uflow() override {
        int c = underflow();
        if (is_eof<T>(c)) return c;
        __has_ahead = false;
        __last = (C)c;
        __has_last = true;
        return c;
    }
    int pbackfail(int c = T::eof()) override {
        if (__has_ahead) {
            if constexpr (sizeof(C) == 1) ungetc((unsigned char)__ahead, __file);
            else return T::eof();
        }
        if (is_eof<T>(c)) {
            if (!__has_last) return c;
            c = T::to_int_type(__last);
        }
        __ahead = (C)c;
        __has_ahead = true;
        __has_last = false;
        return c;
    }
    int overflow(int c = T::eof()) override {
        if (is_eof<T>(c)) return 0;
        C one = (C)c;
        return xsputn(&one, 1) == 1 ? c : T::eof();
    }
    streamsize xsputn(const C *s, streamsize n) override {
        if constexpr (sizeof(C) == 1) return (streamsize)fwrite(s, 1, (size_t)n, __file);
        for (streamsize i = 0; i < n; i++) {
            char bytes[8], *end;
            const wchar_t *next, *w = (const wchar_t *)s + i;
            mbstate_t state = mbstate_t();
            auto &cv = use_facet<codecvt<wchar_t, char, mbstate_t>>(this->getloc());
            if (cv.out(state, w, w + 1, next, bytes, bytes + 8, end) != codecvt_base::ok) return i;
            if (fwrite(bytes, 1, (size_t)(end - bytes), __file) != (size_t)(end - bytes)) return i;
        }
        return n;
    }
    int sync() override { return fflush(__file); }
};
#define STORAGE(type, name) alignas(type) char name[sizeof(type)]
STORAGE(basic_istream<char>, cin);
STORAGE(basic_ostream<char>, cout);
STORAGE(basic_ostream<char>, cerr);
STORAGE(basic_ostream<char>, clog);
STORAGE(basic_istream<wchar_t>, wcin);
STORAGE(basic_ostream<wchar_t>, wcout);
STORAGE(basic_ostream<wchar_t>, wcerr);
STORAGE(basic_ostream<wchar_t>, wclog);

template <class C> static void open_standard(char *in, char *out, char *err, char *log) {
    basic_istream<C> *i = new (in) basic_istream<C>(new stdio_buf<C>(stdin));
    basic_ostream<C> *o = new (out) basic_ostream<C>(new stdio_buf<C>(stdout));
    basic_streambuf<C> *errors = new stdio_buf<C>(stderr);
    basic_ostream<C> *e = new (err) basic_ostream<C>(errors);
    new (log) basic_ostream<C>(errors);
    i->tie(o);
    e->tie(o);
    e->setf(ios_base::unitbuf);
}
static void flush_standard() {
    reinterpret_cast<basic_ostream<char> *>(cout)->flush();
    reinterpret_cast<basic_ostream<char> *>(clog)->flush();
    reinterpret_cast<basic_ostream<wchar_t> *>(wcout)->flush();
    reinterpret_cast<basic_ostream<wchar_t> *>(wclog)->flush();
}
/* Before any other initialiser, since programs print from theirs. */
__attribute__((constructor(102))) static void open_all() {
    open_standard<char>(cin, cout, cerr, clog);
    open_standard<wchar_t>(wcin, wcout, wcerr, wclog);
}
ios_base::Init::Init() {}
ios_base::Init::~Init() { flush_standard(); }
bool ios_base::sync_with_stdio(bool) { return true; }
FILE *__get_ostream_file(basic_ostream<char> &o) {
    void *p = &o;
    return p == cout ? stdout : p == cerr || p == clog ? stderr : nullptr;
}
bool __is_posix_terminal(FILE *f) { return isatty(fileno(f)); }

} // namespace __1
} // namespace std
